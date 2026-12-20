import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:just_audio/just_audio.dart';
import 'package:qvp_flutter/qvp_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../audio/quran_audio_service.dart';
import '../core/app_state.dart';
import '../core/highlighting_controller.dart';
import '../core/quran_translation_service.dart';

enum MushafTraceNib {
  qalam,
  pen,
  eraser,
}

enum MushafTraceLevel {
  trace, // 22% grey guide (My Traceable Quran)
  faint, // 10% faint guide (semi-hafalan)
  imla,  // 0% blank ruled lines (hafalan penuh, hold Intip to peek)
}

enum MushafTraceSoundMode {
  ayahQari,  // Gentle chime + Qari recites completed ayah + translation
  wordQari,  // Word-by-word Qari as each word completes + chime & ayah
  chimeOnly, // Gentle chime only on ayah completion
  silent,    // Visual + haptic celebration only
}

class MushafTraceStroke {
  final List<Offset> points;
  final int colorValue;
  final double width;
  final MushafTraceNib nib;

  MushafTraceStroke({
    required this.points,
    required this.colorValue,
    required this.width,
    required this.nib,
  });

  Color get color => Color(colorValue);

  Map<String, dynamic> toJson() => {
        'c': colorValue,
        'w': double.parse(width.toStringAsFixed(2)),
        'n': nib.index,
        'p': [
          for (final pt in points)
            [
              double.parse(pt.dx.toStringAsFixed(1)),
              double.parse(pt.dy.toStringAsFixed(1)),
            ],
        ],
      };

  static MushafTraceStroke? fromJson(Map<String, dynamic> json) {
    final rawPts = json['p'];
    if (rawPts is! List || rawPts.isEmpty) return null;
    final pts = <Offset>[];
    for (final item in rawPts) {
      if (item is List && item.length >= 2) {
        final x = (item[0] as num?)?.toDouble();
        final y = (item[1] as num?)?.toDouble();
        if (x != null && y != null) {
          pts.add(Offset(x, y));
        }
      }
    }
    if (pts.isEmpty) return null;
    final nibIdx = ((json['n'] as num?)?.toInt() ?? 0)
        .clamp(0, MushafTraceNib.values.length - 1);
    return MushafTraceStroke(
      points: pts,
      colorValue: (json['c'] as num?)?.toInt() ?? 0xFF1D4ED8,
      width: (json['w'] as num?)?.toDouble() ?? 2.1,
      nib: MushafTraceNib.values[nibIdx],
    );
  }
}

class MushafTraceCompletionEvent {
  final int page;
  final int surah;
  final int ayah;
  final String? translation;
  final DateTime timestamp;

  const MushafTraceCompletionEvent({
    required this.page,
    required this.surah,
    required this.ayah,
    this.translation,
    required this.timestamp,
  });

  MushafTraceCompletionEvent copyWith({String? translation}) =>
      MushafTraceCompletionEvent(
        page: page,
        surah: surah,
        ayah: ayah,
        translation: translation ?? this.translation,
        timestamp: timestamp,
      );
}

class _WordHitBox {
  final int wordIndex;
  final int surah;
  final int ayah;
  final int wordIndex0;
  final Rect rect;

  const _WordHitBox({
    required this.wordIndex,
    required this.surah,
    required this.ayah,
    required this.wordIndex0,
    required this.rect,
  });
}

/// Manages strokes, calligraphy pen settings, persistent storage per page,
/// smart word/ayah trace detection, and completion chime + Qari audio playback
/// for the **Mushaf Tulis (Traceable Mushaf)** feature across all 604 pages.
class MushafTraceService extends ChangeNotifier {
  MushafTraceService._();
  static final MushafTraceService instance = MushafTraceService._();

  static const String _prefsCompletedKey = 'mushaf_trace_completed_ayahs_v1';
  static const String _prefsPagePrefix = 'mushaf_trace_p_';
  static const String _prefsColorKey = 'mushaf_trace_color_v1';
  static const String _prefsNibKey = 'mushaf_trace_nib_v1';
  static const String _prefsWidthKey = 'mushaf_trace_width_v1';
  static const String _prefsLevelKey = 'mushaf_trace_level_v1';
  static const String _prefsSoundKey = 'mushaf_trace_sound_v1';

  static const List<Color> inkPaletteLight = [
    Color(0xFF111827), // Hitam Tinta
    Color(0xFF1D4ED8), // Biru Royal (MTQ style)
    Color(0xFF059669), // Hijau Zamrud
    Color(0xFF92400E), // Coklat Sepia
    Color(0xFFD97706), // Emas Kaligrafi
  ];

  static const List<Color> inkPaletteDark = [
    Color(0xFFF8FAFC), // Putih Cerah
    Color(0xFF38BDF8), // Biru Langit
    Color(0xFF34D399), // Zamrud Terang
    Color(0xFFFBBF24), // Emas Terang
    Color(0xFFF472B6), // Mawar Lembut
  ];

  static const List<double> widthPresets = [1.4, 2.2, 3.2];
  static const List<double> loupeZoomPresets = [2.4, 3.2, 4.2];

  bool _initialized = false;
  SharedPreferences? _prefs;
  AudioPlayer? _chimePlayer;

  MushafTraceNib _nib = MushafTraceNib.qalam;
  Color _penColor = const Color(0xFF1D4ED8);
  double _strokeWidth = 2.2;
  MushafTraceLevel _level = MushafTraceLevel.trace;
  MushafTraceSoundMode _soundMode = MushafTraceSoundMode.ayahQari;
  bool _stylusOnly = false;
  bool _guideLinesEnabled = true;
  bool _isPeeking = false;

  // ── Smart RTL Loupe (Kotak Lup Ayat) state ─────────────────────────────────
  bool _loupeActive = false;
  double _loupeZoom = 3.2;
  bool _loupeAutoAdvance = true;

  /// Active Kotak Bidik Lup rectangle in `QvpPage` layout coordinate space.
  final ValueNotifier<Rect?> loupeRectNotifier = ValueNotifier<Rect?>(null);

  /// Current Surah:Ayah focused inside the Kotak Lup.
  final ValueNotifier<({int surah, int ayah})?> loupeAyahNotifier =
      ValueNotifier<({int surah, int ayah})?>(null);

  /// Saved strokes per Mushaf page (1..604) in QvpPage layout coordinate space.
  final Map<int, List<MushafTraceStroke>> _pageStrokes = {};
  final Map<int, List<MushafTraceStroke>> _redoStacks = {};
  final Set<int> _loadedPages = {};

  /// Live stroke currently being drawn on [_activeStrokePage].
  int? _activeStrokePage;
  MushafTraceStroke? _activeStroke;

  /// Persistent set of completed ayahs across all 604 pages ("surah:ayah").
  final Set<String> _completedAyahs = {};

  /// Per-page live traced word bitmasks (3 horizontal zones: bits 0,1,2 -> traced when >= 2 zones hit).
  final Map<int, Map<int, int>> _pageWordCoverage = {};

  /// Ayahs already celebrated during the current page session so we don't spam chime/Qari.
  final Map<int, Set<String>> _sessionCelebratedAyahs = {};

  /// Words already spoken in wordQari mode during current page session.
  final Map<int, Set<int>> _sessionSpokenWords = {};

  /// Cached word hit boxes per loaded QvpPage.
  final Expando<List<_WordHitBox>> _wordBoxCache = Expando<List<_WordHitBox>>();

  final Map<int, Timer> _saveTimers = {};
  Timer? _toastHideTimer;
  Timer? _qariDelayTimer;

  /// Emits revision bumps for zero-overhead canvas repaints.
  final ValueNotifier<int> canvasRevision = ValueNotifier<int>(0);

  /// Emits when an ayah finishes being traced (triggers floating celebration + translation card).
  final ValueNotifier<MushafTraceCompletionEvent?> lastCompletedAyahNotifier =
      ValueNotifier<MushafTraceCompletionEvent?>(null);

  // ── Getters ────────────────────────────────────────────────────────────────
  MushafTraceNib get nib => _nib;
  Color get penColor => _penColor;
  double get strokeWidth => _strokeWidth;
  MushafTraceLevel get level => _level;
  MushafTraceSoundMode get soundMode => _soundMode;
  bool get stylusOnly => _stylusOnly;
  bool get guideLinesEnabled => _guideLinesEnabled;
  bool get isPeeking => _isPeeking;
  int get totalCompletedAyahs => _completedAyahs.length;

  bool get isLoupeActive => _loupeActive;
  double get loupeZoom => _loupeZoom;
  bool get loupeAutoAdvance => _loupeAutoAdvance;

  void setLoupeActive(bool active) {
    if (_loupeActive == active) return;
    _loupeActive = active;
    if (!active) {
      loupeRectNotifier.value = null;
      loupeAyahNotifier.value = null;
    }
    notifyListeners();
  }

  void toggleLoupe() {
    HapticFeedback.selectionClick();
    setLoupeActive(!_loupeActive);
  }

  void setLoupeZoom(double zoom) {
    final clamped = zoom.clamp(2.0, 5.0);
    if ((clamped - _loupeZoom).abs() < 0.01) return;
    _loupeZoom = clamped;
    notifyListeners();
  }

  void cycleLoupeZoom() {
    HapticFeedback.selectionClick();
    int bestIdx = 0;
    double bestDist = double.infinity;
    for (int i = 0; i < loupeZoomPresets.length; i++) {
      final d = (loupeZoomPresets[i] - _loupeZoom).abs();
      if (d < bestDist) {
        bestDist = d;
        bestIdx = i;
      }
    }
    _loupeZoom = loupeZoomPresets[(bestIdx + 1) % loupeZoomPresets.length];
    notifyListeners();
  }

  void toggleLoupeAutoAdvance() {
    HapticFeedback.selectionClick();
    _loupeAutoAdvance = !_loupeAutoAdvance;
    notifyListeners();
  }

  void updateLoupeRect(Rect? rect, {QvpPage? page}) {
    loupeRectNotifier.value = rect;
    if (rect != null && page != null && !page.isDisposed) {
      final hit = findAyahAtPoint(page, rect.center);
      if (hit != null) {
        loupeAyahNotifier.value = hit;
      }
    }
  }

  /// Effective ink opacity for the underlying vector Mushaf text in Trace Mode.
  double get mushafInkOpacity {
    if (_isPeeking) return 0.72;
    return switch (_level) {
      MushafTraceLevel.trace => 0.22,
      MushafTraceLevel.faint => 0.10,
      MushafTraceLevel.imla => 0.0,
    };
  }

  List<Color> paletteForTheme(bool isDark) =>
      isDark ? inkPaletteDark : inkPaletteLight;

  Color effectivePenColor(bool isDark) {
    // Ensure high contrast when switching between light and dark themes
    if (isDark && _penColor.computeLuminance() < 0.12) {
      return inkPaletteDark.first;
    }
    if (!isDark && _penColor.computeLuminance() > 0.85) {
      return inkPaletteLight.first;
    }
    return _penColor;
  }

  // ── Initialization & Persistence ───────────────────────────────────────────
  Future<void> ensureInitialized() async {
    if (_initialized) return;
    _initialized = true;
    try {
      _prefs = await SharedPreferences.getInstance();
      final savedCompleted = _prefs?.getStringList(_prefsCompletedKey);
      if (savedCompleted != null) {
        _completedAyahs.addAll(savedCompleted);
      }
      final savedColor = _prefs?.getInt(_prefsColorKey);
      if (savedColor != null) _penColor = Color(savedColor);

      final savedNib = _prefs?.getInt(_prefsNibKey);
      if (savedNib != null &&
          savedNib >= 0 &&
          savedNib < MushafTraceNib.values.length) {
        _nib = MushafTraceNib.values[savedNib];
        if (_nib == MushafTraceNib.eraser) _nib = MushafTraceNib.qalam;
      }

      final savedWidth = _prefs?.getDouble(_prefsWidthKey);
      if (savedWidth != null && savedWidth >= 0.8 && savedWidth <= 6.0) {
        _strokeWidth = savedWidth;
      }

      final savedLevel = _prefs?.getInt(_prefsLevelKey);
      if (savedLevel != null &&
          savedLevel >= 0 &&
          savedLevel < MushafTraceLevel.values.length) {
        _level = MushafTraceLevel.values[savedLevel];
      }

      final savedSound = _prefs?.getInt(_prefsSoundKey);
      if (savedSound != null &&
          savedSound >= 0 &&
          savedSound < MushafTraceSoundMode.values.length) {
        _soundMode = MushafTraceSoundMode.values[savedSound];
      }
      notifyListeners();
    } catch (_) {}
  }

  Future<void> ensurePageLoaded(int pageNum, {QvpPage? qvpPage}) async {
    await ensureInitialized();
    if (_loadedPages.contains(pageNum)) {
      if (qvpPage != null && !_pageWordCoverage.containsKey(pageNum)) {
        _recomputePageCoverage(pageNum, qvpPage);
      }
      return;
    }
    _loadedPages.add(pageNum);
    try {
      final raw = _prefs?.getString('$_prefsPagePrefix$pageNum');
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is List) {
          final loaded = <MushafTraceStroke>[];
          for (final item in decoded) {
            if (item is Map<String, dynamic>) {
              final s = MushafTraceStroke.fromJson(item);
              if (s != null) loaded.add(s);
            }
          }
          _pageStrokes[pageNum] = loaded;
        }
      }
    } catch (_) {}

    if (qvpPage != null && !qvpPage.isDisposed) {
      _recomputePageCoverage(pageNum, qvpPage);
    }
    _bumpCanvas();
    notifyListeners();
  }

  void _scheduleSavePage(int pageNum) {
    _saveTimers[pageNum]?.cancel();
    _saveTimers[pageNum] = Timer(const Duration(milliseconds: 500), () async {
      final prefs = _prefs ?? await SharedPreferences.getInstance();
      _prefs = prefs;
      final strokes = _pageStrokes[pageNum];
      if (strokes == null || strokes.isEmpty) {
        await prefs.remove('$_prefsPagePrefix$pageNum');
      } else {
        final encoded = jsonEncode([for (final s in strokes) s.toJson()]);
        await prefs.setString('$_prefsPagePrefix$pageNum', encoded);
      }
    });
  }

  void _saveCompletedAyahs() {
    unawaited(() async {
      final prefs = _prefs ?? await SharedPreferences.getInstance();
      _prefs = prefs;
      await prefs.setStringList(_prefsCompletedKey, _completedAyahs.toList());
    }());
  }

  // ── Settings Mutators ──────────────────────────────────────────────────────
  void setNib(MushafTraceNib next) {
    if (_nib == next) return;
    _nib = next;
    HapticFeedback.selectionClick();
    notifyListeners();
    if (next != MushafTraceNib.eraser) {
      unawaited(_prefs?.setInt(_prefsNibKey, next.index));
    }
  }

  void setPenColor(Color color) {
    _penColor = color;
    if (_nib == MushafTraceNib.eraser) {
      _nib = MushafTraceNib.qalam;
    }
    HapticFeedback.selectionClick();
    notifyListeners();
    unawaited(_prefs?.setInt(_prefsColorKey, color.toARGB32()));
  }

  void cycleStrokeWidth() {
    final idx = widthPresets.indexWhere((w) => (w - _strokeWidth).abs() < 0.25);
    final next = widthPresets[(idx + 1) % widthPresets.length];
    _strokeWidth = next;
    HapticFeedback.selectionClick();
    notifyListeners();
    unawaited(_prefs?.setDouble(_prefsWidthKey, next));
  }

  String get strokeWidthLabel {
    if (_strokeWidth <= 1.6) return 'S';
    if (_strokeWidth <= 2.6) return 'M';
    return 'L';
  }

  void cycleLevel() {
    final nextIdx = (_level.index + 1) % MushafTraceLevel.values.length;
    _level = MushafTraceLevel.values[nextIdx];
    _isPeeking = false;
    HapticFeedback.selectionClick();
    _bumpCanvas();
    notifyListeners();
    unawaited(_prefs?.setInt(_prefsLevelKey, _level.index));
  }

  void setPeeking(bool value) {
    if (_isPeeking == value) return;
    _isPeeking = value;
    _bumpCanvas();
    notifyListeners();
  }

  void cycleSoundMode() {
    final nextIdx = (_soundMode.index + 1) % MushafTraceSoundMode.values.length;
    _soundMode = MushafTraceSoundMode.values[nextIdx];
    HapticFeedback.selectionClick();
    notifyListeners();
    unawaited(_prefs?.setInt(_prefsSoundKey, _soundMode.index));
  }

  void toggleStylusOnly() {
    _stylusOnly = !_stylusOnly;
    HapticFeedback.selectionClick();
    notifyListeners();
  }

  void toggleGuideLines() {
    _guideLinesEnabled = !_guideLinesEnabled;
    HapticFeedback.selectionClick();
    _bumpCanvas();
    notifyListeners();
  }

  void dismissCompletionToast() {
    _toastHideTimer?.cancel();
    lastCompletedAyahNotifier.value = null;
  }

  // ── Stroke Accessors ───────────────────────────────────────────────────────
  List<MushafTraceStroke> strokesForPage(int pageNum) =>
      _pageStrokes[pageNum] ?? const [];

  MushafTraceStroke? activeStrokeForPage(int pageNum) =>
      _activeStrokePage == pageNum ? _activeStroke : null;

  bool canUndo(int pageNum) => (_pageStrokes[pageNum]?.isNotEmpty ?? false);
  bool canRedo(int pageNum) => (_redoStacks[pageNum]?.isNotEmpty ?? false);

  bool isAyahCompleted(int surah, int ayah) =>
      _completedAyahs.contains('$surah:$ayah');

  bool isWordTraced(int pageNum, int wordIndex) {
    final mask = _pageWordCoverage[pageNum]?[wordIndex] ?? 0;
    return _zoneCount(mask) >= 2;
  }

  static int _zoneCount(int mask) {
    int c = 0;
    if ((mask & 1) != 0) c++;
    if ((mask & 2) != 0) c++;
    if ((mask & 4) != 0) c++;
    return c;
  }

  // ── Drawing Lifecycle ──────────────────────────────────────────────────────
  void beginStroke({
    required int pageNum,
    required Offset layoutPoint,
    required bool isDark,
    QvpPage? qvpPage,
  }) {
    if (_nib == MushafTraceNib.eraser) {
      eraseAt(pageNum: pageNum, layoutPoint: layoutPoint, qvpPage: qvpPage);
      return;
    }
    _activeStrokePage = pageNum;
    _activeStroke = MushafTraceStroke(
      points: [layoutPoint],
      colorValue: effectivePenColor(isDark).toARGB32(),
      width: _strokeWidth,
      nib: _nib,
    );
    _recordPointCoverage(pageNum, layoutPoint, qvpPage, triggerFeedback: true);
    _bumpCanvas();
  }

  void appendStrokePoint({
    required int pageNum,
    required Offset layoutPoint,
    QvpPage? qvpPage,
  }) {
    if (_nib == MushafTraceNib.eraser) {
      eraseAt(pageNum: pageNum, layoutPoint: layoutPoint, qvpPage: qvpPage);
      return;
    }
    final active = _activeStroke;
    if (active == null || _activeStrokePage != pageNum) return;
    if (active.points.isNotEmpty) {
      final last = active.points.last;
      final dx = layoutPoint.dx - last.dx;
      final dy = layoutPoint.dy - last.dy;
      if (dx * dx + dy * dy < 0.35) return;
    }
    active.points.add(layoutPoint);
    _recordPointCoverage(pageNum, layoutPoint, qvpPage, triggerFeedback: true);
    _bumpCanvas();
  }

  void cancelActiveStroke() {
    if (_activeStroke == null) return;
    _activeStroke = null;
    _activeStrokePage = null;
    _bumpCanvas();
  }

  void endStroke({required int pageNum, QvpPage? qvpPage}) {
    final active = _activeStroke;
    if (active == null || _activeStrokePage != pageNum) return;
    _activeStroke = null;
    _activeStrokePage = null;

    if (active.points.isEmpty) {
      _bumpCanvas();
      return;
    }

    (_pageStrokes[pageNum] ??= []).add(active);
    _redoStacks[pageNum]?.clear();
    _scheduleSavePage(pageNum);
    if (qvpPage != null && !qvpPage.isDisposed) {
      _checkNewlyCompletedAyahs(pageNum, qvpPage);
    }
    _bumpCanvas();
    notifyListeners();
  }

  /// Erases any stroke intersecting [layoutPoint] within an ergonomic touch radius.
  void eraseAt({
    required int pageNum,
    required Offset layoutPoint,
    QvpPage? qvpPage,
  }) {
    final list = _pageStrokes[pageNum];
    if (list == null || list.isEmpty) return;

    const double hitRadiusSq = 12.0 * 12.0;
    final removed = <MushafTraceStroke>[];
    list.removeWhere((stroke) {
      for (final pt in stroke.points) {
        final dx = pt.dx - layoutPoint.dx;
        final dy = pt.dy - layoutPoint.dy;
        if (dx * dx + dy * dy <= hitRadiusSq) {
          removed.add(stroke);
          return true;
        }
      }
      return false;
    });

    if (removed.isNotEmpty) {
      (_redoStacks[pageNum] ??= []).addAll(removed);
      HapticFeedback.selectionClick();
      if (qvpPage != null && !qvpPage.isDisposed) {
        _recomputePageCoverage(pageNum, qvpPage);
      }
      _scheduleSavePage(pageNum);
      _bumpCanvas();
      notifyListeners();
    }
  }

  void undo(int pageNum, {QvpPage? qvpPage}) {
    final list = _pageStrokes[pageNum];
    if (list == null || list.isEmpty) return;
    final popped = list.removeLast();
    (_redoStacks[pageNum] ??= []).add(popped);
    HapticFeedback.selectionClick();
    if (qvpPage != null && !qvpPage.isDisposed) {
      _recomputePageCoverage(pageNum, qvpPage);
    }
    _scheduleSavePage(pageNum);
    _bumpCanvas();
    notifyListeners();
  }

  void redo(int pageNum, {QvpPage? qvpPage}) {
    final redoList = _redoStacks[pageNum];
    if (redoList == null || redoList.isEmpty) return;
    final restored = redoList.removeLast();
    (_pageStrokes[pageNum] ??= []).add(restored);
    HapticFeedback.selectionClick();
    if (qvpPage != null && !qvpPage.isDisposed) {
      _recomputePageCoverage(pageNum, qvpPage);
    }
    _scheduleSavePage(pageNum);
    _bumpCanvas();
    notifyListeners();
  }

  void clearPage(int pageNum, {QvpPage? qvpPage}) {
    final list = _pageStrokes[pageNum];
    if (list == null || list.isEmpty) return;
    _redoStacks[pageNum] = List<MushafTraceStroke>.from(list);
    list.clear();
    _pageWordCoverage[pageNum]?.clear();
    _sessionCelebratedAyahs[pageNum]?.clear();
    _sessionSpokenWords[pageNum]?.clear();
    HapticFeedback.mediumImpact();
    _scheduleSavePage(pageNum);
    _bumpCanvas();
    notifyListeners();
  }

  // ── Smart Word & Ayah Completion Detection ─────────────────────────────────
  List<_WordHitBox> _getWordBoxes(QvpPage page) {
    final cached = _wordBoxCache[page];
    if (cached != null) return cached;
    if (page.isDisposed) return const [];

    final layout = page.currentLayout ?? page.readLayout();
    final boxes = <_WordHitBox>[];
    for (final w in page.words) {
      try {
        final b = page.wordBoxView(w.index, layout: layout);
        if (b.x1 > b.x0 && b.y1 > b.y0) {
          boxes.add(_WordHitBox(
            wordIndex: w.index,
            surah: w.surah,
            ayah: w.ayah,
            wordIndex0: (w.word - 1).clamp(0, 9999),
            rect: Rect.fromLTRB(b.x0, b.y0, b.x1, b.y1),
          ));
        }
      } catch (_) {}
    }
    _wordBoxCache[page] = boxes;
    return boxes;
  }

  void _recomputePageCoverage(int pageNum, QvpPage page) {
    final coverage = <int, int>{};
    _pageWordCoverage[pageNum] = coverage;
    final strokes = _pageStrokes[pageNum];
    if (strokes == null || strokes.isEmpty) return;

    final boxes = _getWordBoxes(page);
    if (boxes.isEmpty) return;

    for (final s in strokes) {
      for (final pt in s.points) {
        _markPointInBoxes(pt, boxes, coverage);
      }
    }

    // Pre-populate session celebrated set with ayahs already completed on load
    // so reopening a page doesn't unexpectedly replay chimes.
    final celebrated = (_sessionCelebratedAyahs[pageNum] ??= <String>{});
    final byAyah = <String, List<_WordHitBox>>{};
    for (final b in boxes) {
      (byAyah['${b.surah}:${b.ayah}'] ??= []).add(b);
    }
    for (final entry in byAyah.entries) {
      if (_isAyahSatisfied(entry.value, coverage)) {
        celebrated.add(entry.key);
      }
    }
  }

  void _recordPointCoverage(
    int pageNum,
    Offset pt,
    QvpPage? page, {
    required bool triggerFeedback,
  }) {
    if (page == null || page.isDisposed) return;
    final boxes = _getWordBoxes(page);
    if (boxes.isEmpty) return;

    final coverage = (_pageWordCoverage[pageNum] ??= <int, int>{});
    final completedWord = _markPointInBoxes(pt, boxes, coverage);

    if (triggerFeedback && completedWord != null) {
      // Check if this point just finished an entire ayah first!
      final bool ayahFinished = _checkAyahIfCompleted(
        pageNum: pageNum,
        page: page,
        surah: completedWord.surah,
        ayah: completedWord.ayah,
      );
      if (!ayahFinished && _soundMode == MushafTraceSoundMode.wordQari) {
        final spoken = (_sessionSpokenWords[pageNum] ??= <int>{});
        if (spoken.add(completedWord.wordIndex)) {
          HapticFeedback.selectionClick();
          unawaited(
            QuranAudioService.instance.playWord(
              surah: completedWord.surah,
              ayah: completedWord.ayah,
              wordIndex: completedWord.wordIndex0,
            ),
          );
        }
      }
    }
  }

  /// Marks horizontal zone hit on any matching word box.
  /// Returns the [_WordHitBox] ONLY on the exact instant that word crosses
  /// from untraced -> traced (>= 2 of 3 horizontal zones hit).
  _WordHitBox? _markPointInBoxes(
    Offset pt,
    List<_WordHitBox> boxes,
    Map<int, int> coverage,
  ) {
    const double padX = 2.5;
    const double padY = 5.0; // Generous vertical cushion for harakat/diacritics
    for (final box in boxes) {
      final r = box.rect;
      if (pt.dx < r.left - padX ||
          pt.dx > r.right + padX ||
          pt.dy < r.top - padY ||
          pt.dy > r.bottom + padY) {
        continue;
      }
      final prevMask = coverage[box.wordIndex] ?? 0;
      final wasTraced = _zoneCount(prevMask) >= 2;
      final w = math.max(1.0, r.width);
      final frac = ((pt.dx - r.left) / w).clamp(0.0, 0.999);
      final zoneBit = 1 << (frac * 3).floor(); // bit 0, 1, or 2
      final nextMask = prevMask | zoneBit;
      coverage[box.wordIndex] = nextMask;

      if (!wasTraced && _zoneCount(nextMask) >= 2) {
        return box;
      }
      return null;
    }
    return null;
  }

  bool _isAyahSatisfied(List<_WordHitBox> ayahBoxes, Map<int, int> coverage) {
    if (ayahBoxes.isEmpty) return false;
    int traced = 0;
    for (final b in ayahBoxes) {
      if (_zoneCount(coverage[b.wordIndex] ?? 0) >= 2) {
        traced++;
      }
    }
    if (ayahBoxes.length <= 2) {
      return traced == ayahBoxes.length;
    }
    return traced >= (ayahBoxes.length * 0.72).ceil();
  }

  void _checkNewlyCompletedAyahs(int pageNum, QvpPage page) {
    final boxes = _getWordBoxes(page);
    if (boxes.isEmpty) return;
    final seen = <(int, int)>{};
    for (final b in boxes) {
      if (seen.add((b.surah, b.ayah))) {
        _checkAyahIfCompleted(
          pageNum: pageNum,
          page: page,
          surah: b.surah,
          ayah: b.ayah,
        );
      }
    }
  }

  bool _checkAyahIfCompleted({
    required int pageNum,
    required QvpPage page,
    required int surah,
    required int ayah,
  }) {
    final key = '$surah:$ayah';
    final celebrated = (_sessionCelebratedAyahs[pageNum] ??= <String>{});
    if (celebrated.contains(key)) return false;

    final coverage = _pageWordCoverage[pageNum];
    if (coverage == null) return false;

    final ayahBoxes = _getWordBoxes(page)
        .where((b) => b.surah == surah && b.ayah == ayah)
        .toList();
    if (!_isAyahSatisfied(ayahBoxes, coverage)) return false;

    celebrated.add(key);
    final isNewGlobal = _completedAyahs.add(key);
    if (isNewGlobal) {
      _saveCompletedAyahs();
    }

    _triggerAyahCelebration(pageNum: pageNum, surah: surah, ayah: ayah);
    notifyListeners();
    return true;
  }

  void _triggerAyahCelebration({
    required int pageNum,
    required int surah,
    required int ayah,
  }) {
    HapticFeedback.mediumImpact();

    final event = MushafTraceCompletionEvent(
      page: pageNum,
      surah: surah,
      ayah: ayah,
      translation: QuranTranslationService.instance
          .getCachedTranslation(surah, ayah),
      timestamp: DateTime.now(),
    );
    lastCompletedAyahNotifier.value = event;

    _toastHideTimer?.cancel();
    _toastHideTimer = Timer(const Duration(seconds: 7), () {
      if (lastCompletedAyahNotifier.value?.timestamp == event.timestamp) {
        lastCompletedAyahNotifier.value = null;
      }
    });

    // Fetch translation asynchronously if not cached yet
    if (event.translation == null || event.translation!.isEmpty) {
      unawaited(() async {
        try {
          final tr = await QuranTranslationService.instance
              .getTranslation(surah, ayah);
          if (tr != null &&
              tr.isNotEmpty &&
              lastCompletedAyahNotifier.value?.timestamp == event.timestamp) {
            lastCompletedAyahNotifier.value = event.copyWith(translation: tr);
          }
        } catch (_) {}
      }());
    }

    if (_soundMode == MushafTraceSoundMode.silent) return;

    // 1. Play gentle crystal completion chime immediately
    unawaited(_playChime());

    // 2. Auto-recite completed ayah via authentic Qari audio
    if (_soundMode == MushafTraceSoundMode.ayahQari ||
        _soundMode == MushafTraceSoundMode.wordQari) {
      _qariDelayTimer?.cancel();
      _qariDelayTimer = Timer(const Duration(milliseconds: 360), () {
        if (!AppState.instance.isMushafTraceMode) return;
        unawaited(
          QuranAudioService.instance.play(
            surah: surah,
            ayah: ayah,
            continuous: false,
          ),
        );
      });
    }
  }

  Future<void> _playChime() async {
    try {
      final player = _chimePlayer ??= AudioPlayer();
      await player.stop();
      await player.setAsset('assets/audio/ayah_complete_chime.wav');
      await player.setVolume(0.85);
      await player.play();
    } catch (e) {
      debugPrint('[MushafTraceService] Chime error: $e');
    }
  }

  /// Computes progress on [page] and returns the bounding rect of the next
  /// uncompleted ayah (in page layout coordinates) for 1-tap Focus Zoom!
  ({
    int completed,
    int total,
    ({int surah, int ayah, Rect bounds})? nextAyah,
    Set<String> completedKeysOnPage,
  }) pageProgress(QvpPage? page) {
    if (page == null || page.isDisposed) {
      return (
        completed: 0,
        total: 0,
        nextAyah: null,
        completedKeysOnPage: const {},
      );
    }

    final boxes = _getWordBoxes(page);
    if (boxes.isEmpty) {
      return (
        completed: 0,
        total: 0,
        nextAyah: null,
        completedKeysOnPage: const {},
      );
    }

    final coverage = _pageWordCoverage[page.page] ?? const <int, int>{};
    final orderedKeys = <(int, int)>[];
    final grouped = <(int, int), List<_WordHitBox>>{};
    for (final b in boxes) {
      final k = (b.surah, b.ayah);
      if (!grouped.containsKey(k)) {
        orderedKeys.add(k);
        grouped[k] = [];
      }
      grouped[k]!.add(b);
    }

    int completedCount = 0;
    final completedKeys = <String>{};
    ({int surah, int ayah, Rect bounds})? nextAyah;

    for (final k in orderedKeys) {
      final keyStr = '${k.$1}:${k.$2}';
      final list = grouped[k]!;
      final done = _isAyahSatisfied(list, coverage) ||
          (_sessionCelebratedAyahs[page.page]?.contains(keyStr) ?? false);
      if (done) {
        completedCount++;
        completedKeys.add(keyStr);
      } else if (nextAyah == null) {
        double minX = double.infinity;
        double minY = double.infinity;
        double maxX = double.negativeInfinity;
        double maxY = double.negativeInfinity;
        for (final b in list) {
          minX = math.min(minX, b.rect.left);
          minY = math.min(minY, b.rect.top);
          maxX = math.max(maxX, b.rect.right);
          maxY = math.max(maxY, b.rect.bottom);
        }
        if (maxX > minX && maxY > minY) {
          nextAyah = (
            surah: k.$1,
            ayah: k.$2,
            bounds: Rect.fromLTRB(minX, minY, maxX, maxY),
          );
        }
      }
    }

    return (
      completed: completedCount,
      total: orderedKeys.length,
      nextAyah: nextAyah,
      completedKeysOnPage: completedKeys,
    );
  }

  // ── Smart RTL Loupe Geometry Helpers (QvpPage layout space) ───────────────

  /// Groups every ayah on [page] into ordered printed lines (top-to-bottom),
  /// including its end-of-ayah medallion bounds when present.
  List<({int surah, int ayah, List<Rect> lineRects, Rect bounds})>
      pageAyahLineGroups(QvpPage? page) {
    if (page == null || page.isDisposed) return const [];
    final l = page.currentLayout ?? page.readLayout();
    if (l == null) return const [];

    final orderedKeys = <(int, int)>[];
    final perAyahLineRects = <(int, int), Map<int, Rect>>{};

    for (final w in page.words) {
      try {
        final b = page.wordBoxView(w.index, layout: l);
        if (b.x1 <= b.x0 || b.y1 <= b.y0) continue;
        final rect = Rect.fromLTRB(b.x0, b.y0, b.x1, b.y1);
        final key = (w.surah, w.ayah);
        if (!perAyahLineRects.containsKey(key)) {
          orderedKeys.add(key);
          perAyahLineRects[key] = {};
        }
        final map = perAyahLineRects[key]!;
        final prev = map[w.line];
        map[w.line] = prev == null ? rect : prev.expandToInclude(rect);
      } catch (_) {}
    }

    // Include ayah medallions so the Loupe covers the end marker cleanly too
    try {
      for (final m in page.ayahMarksView()) {
        final key = (m.surah, m.ayah);
        final map = perAyahLineRects[key];
        if (map == null || map.isEmpty) continue;
        final markRect = Rect.fromCircle(
          center: Offset(m.cx, m.cy),
          radius: math.max(m.r, 5.5),
        );
        // Attach medallion to the line closest vertically to m.cy
        int? bestLine;
        double bestDy = double.infinity;
        for (final entry in map.entries) {
          final dy = (entry.value.center.dy - m.cy).abs();
          if (dy < bestDy) {
            bestDy = dy;
            bestLine = entry.key;
          }
        }
        if (bestLine != null) {
          map[bestLine] = map[bestLine]!.expandToInclude(markRect);
        }
      }
    } catch (_) {}

    final result =
        <({int surah, int ayah, List<Rect> lineRects, Rect bounds})>[];
    for (final key in orderedKeys) {
      final map = perAyahLineRects[key]!;
      if (map.isEmpty) continue;
      final sortedLines = map.keys.toList()..sort();
      final lineRects = [for (final ln in sortedLines) map[ln]!];
      var union = lineRects.first;
      for (int i = 1; i < lineRects.length; i++) {
        union = union.expandToInclude(lineRects[i]);
      }
      result.add((
        surah: key.$1,
        ayah: key.$2,
        lineRects: lineRects,
        bounds: union,
      ));
    }
    return result;
  }

  /// Resolves the Surah:Ayah closest to [layoutPt] on [page].
  ({int surah, int ayah})? findAyahAtPoint(QvpPage page, Offset layoutPt) {
    final boxes = _getWordBoxes(page);
    if (boxes.isEmpty) return null;
    _WordHitBox? best;
    double bestDistSq = double.infinity;
    for (final b in boxes) {
      if (b.rect.inflate(4.0).contains(layoutPt)) {
        return (surah: b.surah, ayah: b.ayah);
      }
      final dx = (b.rect.center.dx - layoutPt.dx);
      final dy = (b.rect.center.dy - layoutPt.dy) * 2.2; // prefer same row
      final dSq = dx * dx + dy * dy;
      if (dSq < bestDistSq) {
        bestDistSq = dSq;
        best = b;
      }
    }
    if (best == null) return null;
    return (surah: best.surah, ayah: best.ayah);
  }

  /// Computes a clamped layout-space Loupe rectangle centered at [center]
  /// for a Loupe viewport of [loupeViewportSize] and [mushafScale].
  Rect computeLoupeRectForCenter(
    QvpPage page,
    Offset center, {
    required Size loupeViewportSize,
    required double mushafScale,
    double? zoomOverride,
  }) {
    final l = page.currentLayout ?? page.readLayout();
    final double contentW = l?.contentW ?? page.width;
    final double contentH = l?.contentH ?? page.height;
    final double effScale = math.max(0.25, mushafScale) * (zoomOverride ?? _loupeZoom);

    final double viewW = (loupeViewportSize.width / effScale)
        .clamp(28.0, math.max(40.0, contentW));
    final double viewH = (loupeViewportSize.height / effScale)
        .clamp(22.0, math.max(30.0, contentH));

    // Allow generous horizontal & vertical margin so edge letters stay comfortable
    final double padX = viewW * 0.14;
    final double padY = viewH * 0.16;

    final double minLeft = -padX;
    final double maxLeft = math.max(minLeft, contentW - viewW + padX);
    final double minTop = -padY;
    final double maxTop = math.max(minTop, contentH - viewH + padY);

    final double left = (center.dx - viewW * 0.5).clamp(minLeft, maxLeft);
    final double top = (center.dy - viewH * 0.5).clamp(minTop, maxTop);
    return Rect.fromLTWH(left, top, viewW, viewH);
  }

  /// Computes the ideal RTL starting Loupe rectangle for the target ayah
  /// (aligning the RIGHT edge of the Loupe with the rightmost start of that ayah).
  Rect? computeAyahStartRect(
    QvpPage page, {
    required Size loupeViewportSize,
    required double mushafScale,
    int? targetSurah,
    int? targetAyah,
    bool pickNextAfterTarget = false,
  }) {
    final groups = pageAyahLineGroups(page);
    if (groups.isEmpty) return null;

    ({int surah, int ayah, List<Rect> lineRects, Rect bounds})? chosen;

    if (targetSurah != null && targetAyah != null) {
      final idx = groups.indexWhere(
        (g) => g.surah == targetSurah && g.ayah == targetAyah,
      );
      if (idx >= 0) {
        if (pickNextAfterTarget) {
          chosen = groups[(idx + 1) % groups.length];
        } else {
          chosen = groups[idx];
        }
      }
    }

    if (chosen == null) {
      final prog = pageProgress(page);
      if (prog.nextAyah != null) {
        final idx = groups.indexWhere(
          (g) =>
              g.surah == prog.nextAyah!.surah && g.ayah == prog.nextAyah!.ayah,
        );
        if (idx >= 0) chosen = groups[idx];
      }
    }
    chosen ??= groups.first;

    final firstLine = chosen.lineRects.first;
    final l = page.currentLayout ?? page.readLayout();
    final double contentW = l?.contentW ?? page.width;
    final double effScale = math.max(0.25, mushafScale) * _loupeZoom;
    final double viewW = (loupeViewportSize.width / effScale)
        .clamp(28.0, math.max(40.0, contentW));

    // If the entire first line of the ayah fits inside the Loupe, center it cleanly;
    // otherwise align its RIGHT start near the right side (10% breathing margin).
    final double centerX = firstLine.width <= viewW * 0.86
        ? firstLine.center.dx
        : (firstLine.right + viewW * 0.08 - viewW * 0.5);
    final double centerY = firstLine.center.dy;

    loupeAyahNotifier.value = (surah: chosen.surah, ayah: chosen.ayah);
    return computeLoupeRectForCenter(
      page,
      Offset(centerX, centerY),
      loupeViewportSize: loupeViewportSize,
      mushafScale: mushafScale,
    );
  }

  /// Glides the Kotak Lup in RTL reading order:
  /// - [direction] == +1: advance LEFT along the current printed line, and
  ///   when reaching the left margin, wrap cleanly to the RIGHT start of the next line down!
  /// - [direction] == -1: step RIGHT (backwards), wrapping to the LEFT end of the previous line up.
  Rect computeRtlStepRect(
    QvpPage page,
    Rect currentRect, {
    required int direction,
    required Size loupeViewportSize,
    required double mushafScale,
  }) {
    final l = page.currentLayout ?? page.readLayout();
    final double contentW = l?.contentW ?? page.width;
    final double stepX = currentRect.width * 0.62;

    // Collect all printed row vertical bands on the page for smart line wrapping
    final rowRects = <int, Rect>{};
    if (l != null) {
      for (final w in page.words) {
        try {
          final b = page.wordBoxView(w.index, layout: l);
          if (b.x1 <= b.x0 || b.y1 <= b.y0) continue;
          final r = Rect.fromLTRB(b.x0, b.y0, b.x1, b.y1);
          final prev = rowRects[w.line];
          rowRects[w.line] = prev == null ? r : prev.expandToInclude(r);
        } catch (_) {}
      }
    }
    final sortedLineNums = rowRects.keys.toList()..sort();

    int curRowIdx = -1;
    double bestDy = double.infinity;
    for (int i = 0; i < sortedLineNums.length; i++) {
      final dy = (rowRects[sortedLineNums[i]]!.center.dy - currentRect.center.dy)
          .abs();
      if (dy < bestDy) {
        bestDy = dy;
        curRowIdx = i;
      }
    }

    final Rect? curRow = curRowIdx >= 0 ? rowRects[sortedLineNums[curRowIdx]] : null;
    final double rowLeft = curRow?.left ?? 0.0;
    final double rowRight = curRow?.right ?? contentW;

    if (direction > 0) {
      // RTL Forward -> move LEFT
      final bool nearLeftEdge = currentRect.left <= rowLeft + currentRect.width * 0.10;
      if (nearLeftEdge && curRowIdx >= 0 && curRowIdx + 1 < sortedLineNums.length) {
        // Wrap smoothly to the RIGHT start of the next printed line!
        final nextRow = rowRects[sortedLineNums[curRowIdx + 1]]!;
        final double nextCenterX = nextRow.width <= currentRect.width * 0.88
            ? nextRow.center.dx
            : (nextRow.right + currentRect.width * 0.08 - currentRect.width * 0.5);
        return computeLoupeRectForCenter(
          page,
          Offset(nextCenterX, nextRow.center.dy),
          loupeViewportSize: loupeViewportSize,
          mushafScale: mushafScale,
        );
      }
      final double nextCenterX =
          math.max(rowLeft + currentRect.width * 0.42, currentRect.center.dx - stepX);
      return computeLoupeRectForCenter(
        page,
        Offset(nextCenterX, curRow?.center.dy ?? currentRect.center.dy),
        loupeViewportSize: loupeViewportSize,
        mushafScale: mushafScale,
      );
    } else {
      // RTL Back -> move RIGHT
      final bool nearRightEdge = currentRect.right >= rowRight - currentRect.width * 0.10;
      if (nearRightEdge && curRowIdx > 0) {
        final prevRow = rowRects[sortedLineNums[curRowIdx - 1]]!;
        final double prevCenterX = prevRow.width <= currentRect.width * 0.88
            ? prevRow.center.dx
            : (prevRow.left - currentRect.width * 0.08 + currentRect.width * 0.5);
        return computeLoupeRectForCenter(
          page,
          Offset(prevCenterX, prevRow.center.dy),
          loupeViewportSize: loupeViewportSize,
          mushafScale: mushafScale,
        );
      }
      final double nextCenterX =
          math.min(rowRight - currentRect.width * 0.42, currentRect.center.dx + stepX);
      return computeLoupeRectForCenter(
        page,
        Offset(nextCenterX, curRow?.center.dy ?? currentRect.center.dy),
        loupeViewportSize: loupeViewportSize,
        mushafScale: mushafScale,
      );
    }
  }

  /// Helper title string for an ayah completion toast.
  static String formatAyahRef(int surah, int ayah, bool isId) {
    final name = QuranMetadata.getSurahNameEnglish(surah);
    return isId ? 'QS. $name : $ayah' : 'Surah $name : $ayah';
  }

  void _bumpCanvas() {
    canvasRevision.value = canvasRevision.value + 1;
  }
}
