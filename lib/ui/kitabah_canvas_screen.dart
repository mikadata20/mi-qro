import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import '../audio/hafiz_celebration_sound.dart';
import '../audio/quran_audio_service.dart';
import '../core/app_flavor.dart';
import '../core/app_state.dart';
import '../core/hafiz_srs_service.dart';
import '../core/highlighting_controller.dart';
import '../core/platform_utils.dart';
import '../core/quran_translation_service.dart';
import 'kitabah/kitabah_a4_renderer.dart';
import 'kitabah/kitabah_kids_widgets.dart';
import 'kitabah/kitabah_pedagogy_helper.dart';
import 'kitabah/kitabah_print_platform.dart';
import 'kitabah/kitabah_sheets.dart';
import 'kitabah/kitabah_storage_service.dart';
import 'murottal_video_export.dart';

enum _PenNibStyle {
  qalam,
  round,
}

class _KitabahStroke {
  final List<Offset> points;
  final List<double> timestamps;
  final List<double> pressures;
  final Color color;
  final double width;
  final _PenNibStyle nibStyle;

  _KitabahStroke({
    required this.points,
    required this.timestamps,
    List<double>? pressures,
    required this.color,
    required this.width,
    required this.nibStyle,
  }) : pressures = pressures ??
            List<double>.filled(points.length, 1.0, growable: true);

  double get startTime => timestamps.isEmpty ? 0.0 : timestamps.first;
  double get endTime => timestamps.isEmpty ? 0.0 : timestamps.last;
}

enum _PaperTheme {
  white,
  parchment,
  dark,
}

enum _KitabahMode {
  tracing,
  imla,
  lauh,
  hijaiyah,
}

enum _TextChunkMode {
  ayah,
  phrase,
  word,
}

enum _FadingLevel {
  full,
  firstLetters,
  cloze,
  blank,
}

enum _KhatStyle {
  hafs,
  amiriQuran,
  ruqaa,
  rakkas,
  kufi,
}

extension _KhatStyleX on _KhatStyle {
  String get fontFamily => switch (this) {
        _KhatStyle.hafs => 'HafsSmart',
        _KhatStyle.amiriQuran => 'AmiriQuran',
        _KhatStyle.ruqaa => 'ArefRuqaa',
        _KhatStyle.rakkas => 'Rakkas',
        _KhatStyle.kufi => 'ReemKufi',
      };

  String label(bool isId) => switch (this) {
        _KhatStyle.hafs => 'Mushaf Hafs',
        _KhatStyle.amiriQuran => 'Amiri Naskh',
        _KhatStyle.ruqaa => "Khat Riq'ah",
        _KhatStyle.rakkas => 'Kaligrafi Tebal',
        _KhatStyle.kufi => 'Khat Kufi',
      };

  String get shortLabel => switch (this) {
        _KhatStyle.hafs => 'Hafs',
        _KhatStyle.amiriQuran => 'Naskh',
        _KhatStyle.ruqaa => "Riq'ah",
        _KhatStyle.rakkas => 'Rakkas',
        _KhatStyle.kufi => 'Kufi',
      };
}

/// Full-screen distraction-free **Kitabah (Tulis Ayat)** calligraphy studio with
/// **Canvas Drawing Mode Player**:
/// 1. 3 quick modes (`1. Tracing`, `2. Imla'`, `3. Papan Lauh`) + **Fading Kitabah** (Penuh / Awal Kata / Kosong)
/// 2. **Imla' Guru Virtual**: audio-synced per-chunk dictation via `QuranAudioService.playWord` + `HafizSrsService` sync
/// 3. **Magic Reveal**: golden calligraphy reveal under traced strokes + haptic feedback
/// 4. **Koreksi Visual Diff**: red/green pixel comparison overlay + localized feedback
/// 5. **Garis Bantu Proporsi Khat** (Kursi / Ascender / Descender) + **2-Finger Pinch Zoom & Pan** + **Stylus Palm Rejection**
/// 6. **Ekspor Poster Kaligrafi HD (PNG)** & **Cinema Time-Lapse Video Replay**
class KitabahCanvasScreen extends StatefulWidget {
  final HighlightingController controller;
  final int initialSurah;
  final int initialAyah;
  final bool? initialKidsMode;

  const KitabahCanvasScreen({
    super.key,
    required this.controller,
    this.initialSurah = 1,
    this.initialAyah = 1,
    this.initialKidsMode,
  });

  static Future<void> show(
    BuildContext context, {
    required HighlightingController controller,
    int? initialSurah,
    int? initialAyah,
    bool? initialKidsMode,
  }) {
    final app = AppState.instance;
    final s = initialSurah ?? app.lastSurah;
    final a = initialAyah ?? app.lastAyah;
    return Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => KitabahCanvasScreen(
          controller: controller,
          initialSurah: QuranMetadata.isValidSurah(s) ? s : 1,
          initialAyah: a > 0 ? a : 1,
          initialKidsMode: initialKidsMode,
        ),
      ),
    );
  }

  @override
  State<KitabahCanvasScreen> createState() => _KitabahCanvasScreenState();
}

class _KitabahCanvasScreenState extends State<KitabahCanvasScreen>
    with SingleTickerProviderStateMixin {
  static const List<double> _speedOptions = [0.5, 1.0, 1.5, 2.0];
  static const int _wordsPerPhrase = 3;

  final QuranAudioService _audio = QuranAudioService.instance;
  final GlobalKey _canvasKey = GlobalKey();

  late int _surah;
  late int _ayah;
  _KitabahMode _mode = _KitabahMode.tracing;
  _TextChunkMode _chunkMode = _TextChunkMode.ayah;
  int _chunkIndex = 0;

  // Calligraphy Khat font & size
  _KhatStyle _khatStyle = _KhatStyle.amiriQuran;
  double _fontScale = 1.0; // 0.75 .. 1.85
  bool _forceRotatedLandscape = false;

  // Paper, ghost guide, Fading Kitabah, Magic Reveal & Khat proportion guides
  _PaperTheme _paper = _PaperTheme.white;
  double _tracingGhostOpacity = 0.24;
  _FadingLevel _fadingLevel = _FadingLevel.full;
  bool _imlaPeek = false;
  bool _magicReveal = true;
  bool _showKhatGuides = true;

  // Imla' Guru Virtual state
  bool _autoImlaDictation = true;

  // Stylus Palm-Rejection & 2-Finger Pinch-Zoom / Pan state
  bool _stylusOnlyMode = false;
  double _zoomScale = 1.0;
  Offset _panOffset = Offset.zero;
  final Map<int, Offset> _activePointers = {};
  int? _drawingPointerId;
  Offset? _pendingDownLocal;
  bool _strokeCommitted = false;
  double _pinchStartScale = 1.0;
  Offset _pinchStartPan = Offset.zero;
  double _pinchStartDist = 1.0;
  Offset _pinchStartFocal = Offset.zero;

  // Pen state (Emerald, Gold, Black) + Redo, Eraser, Stylus Pressure, Auto Taper
  _PenNibStyle _nibStyle = _PenNibStyle.qalam;
  Color _penColor = const Color(0xFF064E3B);
  double _penWidth = 10.5;
  bool _eraserMode = false;
  bool _pressureSensitive = true;
  bool _autoTaper = true;
  bool _tajweedGuideColors = false;
  int _hijaiyahIndex = 0;
  bool _hijaiyahShowForms = false;
  String _studentName = '';

  final List<_KitabahStroke> _strokes = [];
  final List<_KitabahStroke> _redoStack = [];
  List<_KitabahStroke>? _preEraseSnapshot;
  bool _erasedInGesture = false;
  _KitabahStroke? _activeStroke;
  DateTime? _strokeStartWall;
  double _strokeBaseTime = 0.0;

  // Multi-Ayah Imla' Exam state
  bool _examActive = false;
  int _examSurah = 1;
  int _examStartAyah = 1;
  int _examTargetCount = 3;
  final List<KitabahExamEntry> _examEntries = [];

  // Canvas Drawing Mode Player state
  late final Ticker _ticker;
  Duration _lastTickElapsed = Duration.zero;
  bool _isPlaying = false;
  bool _isReplayActive = false;
  double _playbackTime = 0.0;
  double _playbackSpeed = 1.0;
  Size _lastCanvasSize = const Size(360, 420);

  // Evaluation + Visual Diff overlay + Hafiz SRS note
  bool _checking = false;
  int? _lastScore;
  String? _lastFeedback;
  String? _srsSyncNote;
  ui.Image? _diffOverlayImage;

  // Export & Cinema Time-Lapse state
  bool _exporting = false;
  bool _cinemaMode = false;
  WebVideoCaptureHandle? _videoRecorder;

  // Gamified Kids Mode state
  bool _kidsMode = false;
  KitabahKidsProfile _kidsProfile = const KitabahKidsProfile();
  int? _lastKidsEarnedPoints;
  int _lastKidsEarnedStars = 0;

  @override
  void initState() {
    super.initState();
    _surah = QuranMetadata.isValidSurah(widget.initialSurah)
        ? widget.initialSurah
        : 1;
    final maxA = QuranMetadata.getAyahCount(_surah).clamp(1, 286);
    _ayah = widget.initialAyah.clamp(1, maxA);
    if (widget.initialKidsMode != null) {
      _kidsMode = widget.initialKidsMode!;
    }
    _ticker = createTicker(_onTick);
    unawaited(_initStorageAndRestore());

    if (!PlatformCapabilities.isWeb && !PlatformCapabilities.isDesktop) {
      unawaited(SystemChrome.setPreferredOrientations([
        DeviceOrientation.portraitUp,
        DeviceOrientation.landscapeLeft,
        DeviceOrientation.landscapeRight,
      ]));
    }
  }

  Future<void> _initStorageAndRestore() async {
    await KitabahStorageService.instance.ensureLoaded();
    if (!mounted) return;
    final savedKids = KitabahStorageService.instance.kidsProfile;
    setState(() {
      _kidsProfile = savedKids;
      if (widget.initialKidsMode == null) {
        _kidsMode = AppState.instance.isKidsMode || savedKids.enabled;
      }
    });
    _restoreWorkForCurrentAyah();
  }

  Future<void> _setKidsMode(bool enabled) async {
    HapticFeedback.selectionClick();
    final updated = _kidsProfile.copyWith(enabled: enabled);
    setState(() {
      _kidsMode = enabled;
      _kidsProfile = updated;
      if (enabled) {
        _showKhatGuides = true;
        _magicReveal = true;
      }
    });
    await KitabahStorageService.instance.saveKidsProfile(updated);
  }

  void _cycleKidsZoom() {
    HapticFeedback.selectionClick();
    setState(() {
      if (_zoomScale < 1.2) {
        _zoomScale = 1.45;
      } else if (_zoomScale < 1.65) {
        _zoomScale = 1.85;
      } else {
        _resetZoom();
      }
    });
  }

  Future<void> _showKidsColorSheet() async {
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (_) => KitabahKidsColorSheet(
        currentColor: _penColor,
        isId: _isId,
        onPick: (c) => setState(() {
          _penColor = c;
          _eraserMode = false;
        }),
      ),
    );
  }

  Future<void> _showKidsTrophySheet() async {
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (_) => KitabahKidsTrophySheet(
        profile: _kidsProfile,
        isId: _isId,
        onRefillHearts: () {
          final updated = _kidsProfile.copyWith(hearts: 3);
          setState(() => _kidsProfile = updated);
          unawaited(KitabahStorageService.instance.saveKidsProfile(updated));
        },
        onSwitchToStandard: () => unawaited(_setKidsMode(false)),
      ),
    );
  }

  void _restoreWorkForCurrentAyah() {
    if (_mode == _KitabahMode.hijaiyah || _examActive) return;
    if (_chunkMode != _TextChunkMode.ayah) return;
    final saved = KitabahStorageService.instance.getWork(_surah, _ayah);
    if (saved == null || saved.strokes.isEmpty) return;
    setState(() {
      _strokes
        ..clear()
        ..addAll(saved.strokes.map(
          (s) => _KitabahStroke(
            points: List<Offset>.from(s.points),
            timestamps: List<double>.from(s.timestamps),
            pressures: List<double>.from(s.pressures),
            color: Color(s.colorArgb),
            width: s.width,
            nibStyle: s.isQalam ? _PenNibStyle.qalam : _PenNibStyle.round,
          ),
        ));
      _redoStack.clear();
      _preEraseSnapshot = null;
      _playbackTime = _totalDuration(_strokes);
    });
  }

  List<KitabahStrokeData> _toStrokeDataList() {
    return _strokes
        .where((s) => s.points.isNotEmpty)
        .map(
          (s) => KitabahStrokeData(
            points: List<Offset>.from(s.points),
            timestamps: List<double>.from(s.timestamps),
            pressures: List<double>.from(s.pressures),
            colorArgb: s.color.toARGB32(),
            width: s.width,
            isQalam: s.nibStyle == _PenNibStyle.qalam,
          ),
        )
        .toList(growable: false);
  }

  Future<void> _autoSaveCurrentWork({
    int? evaluatedScore,
    bool imlaPassed = false,
  }) async {
    if (_mode == _KitabahMode.hijaiyah) return;
    if (_strokes.isEmpty && evaluatedScore == null) return;
    final work = KitabahSavedWork(
      surah: _surah,
      ayah: _ayah,
      khatStyleIndex: _khatStyle.index,
      modeName: _mode.name,
      bestScore: evaluatedScore,
      imlaPassed: imlaPassed,
      canvasWidth: _lastCanvasSize.width,
      canvasHeight: _lastCanvasSize.height,
      updatedAt: DateTime.now(),
      strokes: _toStrokeDataList(),
    );
    await KitabahStorageService.instance.saveWork(work);
  }

  HijaiyahLetterItem get _currentHijaiyah =>
      KitabahPedagogyHelper.hijaiyahCatalog[
          _hijaiyahIndex.clamp(0, KitabahPedagogyHelper.hijaiyahCatalog.length - 1)];

  @override
  void dispose() {
    _ticker.dispose();
    _disposeDiffOverlay();
    _videoRecorder?.dispose();
    unawaited(_audio.stop());
    unawaited(PlatformCapabilities.restoreDefaultAppOrientations());
    super.dispose();
  }

  void _disposeDiffOverlay() {
    _diffOverlayImage?.dispose();
    _diffOverlayImage = null;
  }

  bool get _isId => AppState.instance.isIndonesian;

  double get _effectiveGhostOpacity {
    switch (_mode) {
      case _KitabahMode.tracing:
        if (_fadingLevel == _FadingLevel.blank) return 0.0;
        return _tracingGhostOpacity;
      case _KitabahMode.imla:
        if (_imlaPeek) return 0.24;
        if (_fadingLevel == _FadingLevel.firstLetters ||
            _fadingLevel == _FadingLevel.cloze) {
          return 0.22;
        }
        return 0.0;
      case _KitabahMode.lauh:
        return 0.0;
      case _KitabahMode.hijaiyah:
        return _tracingGhostOpacity.clamp(0.18, 0.42);
    }
  }

  String _surahLatin(int s) {
    final meta = widget.controller.repository.surahMetadata;
    if (s >= 1 && s <= meta.length) return meta[s - 1].surahNameEn;
    return QuranMetadata.getSurahNameArabic(s);
  }

  List<String> get _currentWords {
    final v = widget.controller.repository.getVerse(_surah, _ayah);
    if (v == null || v.uthmaniWords.isEmpty) return const [];
    return v.uthmaniWords;
  }

  int get _totalChunks {
    final words = _currentWords;
    if (words.isEmpty) return 0;
    return switch (_chunkMode) {
      _TextChunkMode.ayah => 1,
      _TextChunkMode.phrase => (words.length / _wordsPerPhrase).ceil(),
      _TextChunkMode.word => words.length,
    };
  }

  (int start, int endInclusive) get _currentWordRange {
    final words = _currentWords;
    if (words.isEmpty) return (0, 0);
    switch (_chunkMode) {
      case _TextChunkMode.ayah:
        return (0, words.length - 1);
      case _TextChunkMode.phrase:
        final int total = _totalChunks;
        final int maxIdx = total > 0 ? total - 1 : 0;
        final int idx = _chunkIndex.clamp(0, maxIdx);
        final int start = idx * _wordsPerPhrase;
        final int end = math.min(words.length - 1, start + _wordsPerPhrase - 1);
        return (start, end);
      case _TextChunkMode.word:
        final int idx = _chunkIndex.clamp(0, words.length - 1);
        return (idx, idx);
    }
  }

  String get _fullChunkArabicText {
    if (_mode == _KitabahMode.hijaiyah) {
      final h = _currentHijaiyah;
      return _hijaiyahShowForms ? h.formsPracticeText : h.isolated;
    }
    final words = _currentWords;
    if (words.isEmpty) return '';
    final (start, end) = _currentWordRange;
    return words.sublist(start, end + 1).join(' ');
  }

  /// Extracts first Arabic letter + attached diacritics for Fading Level 2 ("Awal Kata").
  String _firstArabicCluster(String word) {
    final runes = word.runes.toList();
    if (runes.isEmpty) return '';
    final buf = StringBuffer();
    bool gotBase = false;
    for (int i = 0; i < runes.length; i++) {
      final int r = runes[i];
      final bool isMark =
          (r >= 0x064B && r <= 0x065F) || r == 0x0670 || (r >= 0x06D6 && r <= 0x06ED);
      if (!gotBase) {
        buf.writeCharCode(r);
        if (!isMark) {
          gotBase = true;
        }
      } else if (isMark) {
        buf.writeCharCode(r);
      } else {
        break;
      }
    }
    return '${buf.toString()}ـ';
  }

  String _buildFirstLettersHint(String fullText) {
    final words = fullText.trim().split(RegExp(r'\s+'));
    if (words.isEmpty) return '';
    if (words.length == 1) return _firstArabicCluster(words.first);
    final List<String> hinted = [words.first];
    for (int i = 1; i < words.length; i++) {
      hinted.add(_firstArabicCluster(words[i]));
    }
    return hinted.join('  ');
  }

  String get _displayArabicText {
    final full = _fullChunkArabicText;
    if (full.isEmpty) return '';
    if (_mode == _KitabahMode.hijaiyah) return full;
    if (_mode == _KitabahMode.imla && _imlaPeek) return full;
    if (_fadingLevel == _FadingLevel.firstLetters && _mode != _KitabahMode.lauh) {
      return _buildFirstLettersHint(full);
    }
    if (_fadingLevel == _FadingLevel.cloze && _mode != _KitabahMode.lauh) {
      return KitabahPedagogyHelper.buildClozeFadingText(
        full,
        surah: _surah,
        ayah: _ayah,
      );
    }
    return full;
  }

  Future<void> _playDictationPrompt() async {
    HapticFeedback.selectionClick();
    final words = _currentWords;
    if (words.isEmpty) return;
    if (_chunkMode == _TextChunkMode.ayah) {
      await _audio.play(
        surah: _surah,
        ayah: _ayah,
        continuous: false,
      );
    } else {
      final (start, end) = _currentWordRange;
      await _audio.playWord(
        surah: _surah,
        ayah: _ayah,
        wordIndex: start,
        endWordIndex: end,
      );
    }
  }

  /// Built-in graceful Arabic calligraphy sample strokes (normalized to canvas size).
  List<_KitabahStroke> _buildDemoStrokes(Size size) {
    final bool isDark = _paper == _PaperTheme.dark;
    final Color emerald =
        isDark ? const Color(0xFF34D399) : const Color(0xFF064E3B);
    const Color gold = Color(0xFFD4A017);
    final Color inkDot =
        isDark ? const Color(0xFFE2E8F0) : const Color(0xFF111827);

    final double boxW = math.min(size.width * 0.72, 380.0);
    final double boxH = math.min(size.height * 0.56, 230.0);
    final double left = (size.width - boxW) / 2;
    final double top = (size.height - boxH) / 2;

    Offset pt(double nx, double ny) => Offset(left + nx * boxW, top + ny * boxH);

    _KitabahStroke makeCubicStroke({
      required List<Offset> anchors,
      required double startSec,
      required double durationSec,
      required Color color,
      required double width,
      int samplesPerSegment = 18,
    }) {
      if (anchors.length == 1) {
        return _KitabahStroke(
          points: anchors,
          timestamps: [startSec],
          color: color,
          width: width,
          nibStyle: _PenNibStyle.qalam,
        );
      }
      final List<Offset> pts = [];
      for (int i = 0; i < anchors.length - 1; i++) {
        final p0 = anchors[math.max(0, i - 1)];
        final p1 = anchors[i];
        final p2 = anchors[i + 1];
        final p3 = anchors[math.min(anchors.length - 1, i + 2)];
        final int steps = samplesPerSegment;
        for (int s = 0; s < steps; s++) {
          final double t = s / steps;
          final double t2 = t * t;
          final double t3 = t2 * t;
          final double x = 0.5 *
              ((2 * p1.dx) +
                  (-p0.dx + p2.dx) * t +
                  (2 * p0.dx - 5 * p1.dx + 4 * p2.dx - p3.dx) * t2 +
                  (-p0.dx + 3 * p1.dx - 3 * p2.dx + p3.dx) * t3);
          final double y = 0.5 *
              ((2 * p1.dy) +
                  (-p0.dy + p2.dy) * t +
                  (2 * p0.dy - 5 * p1.dy + 4 * p2.dy - p3.dy) * t2 +
                  (-p0.dy + 3 * p1.dy - 3 * p2.dy + p3.dy) * t3);
          pts.add(Offset(x, y));
        }
      }
      pts.add(anchors.last);
      final int n = pts.length;
      final List<double> ts = List<double>.generate(
        n,
        (i) => startSec + (n <= 1 ? 0.0 : (i / (n - 1)) * durationSec),
      );
      return _KitabahStroke(
        points: pts,
        timestamps: ts,
        color: color,
        width: width,
        nibStyle: _PenNibStyle.qalam,
      );
    }

    return [
      makeCubicStroke(
        anchors: [
          pt(0.86, 0.16),
          pt(0.85, 0.36),
          pt(0.84, 0.58),
          pt(0.84, 0.74),
        ],
        startSec: 0.0,
        durationSec: 0.75,
        color: emerald,
        width: 11.5,
      ),
      makeCubicStroke(
        anchors: [
          pt(0.73, 0.66),
          pt(0.67, 0.50),
          pt(0.61, 0.46),
          pt(0.54, 0.58),
          pt(0.46, 0.76),
          pt(0.39, 0.78),
          pt(0.33, 0.60),
        ],
        startSec: 0.95,
        durationSec: 1.45,
        color: emerald,
        width: 11.0,
      ),
      makeCubicStroke(
        anchors: [
          pt(0.31, 0.31),
        ],
        startSec: 2.60,
        durationSec: 0.15,
        color: inkDot,
        width: 11.0,
      ),
      makeCubicStroke(
        anchors: [
          pt(0.28, 0.39),
          pt(0.19, 0.44),
          pt(0.10, 0.49),
        ],
        startSec: 2.95,
        durationSec: 0.65,
        color: gold,
        width: 8.5,
      ),
      makeCubicStroke(
        anchors: [
          pt(0.66, 0.25),
          pt(0.58, 0.29),
          pt(0.51, 0.33),
        ],
        startSec: 3.78,
        durationSec: 0.52,
        color: gold,
        width: 8.0,
      ),
    ];
  }

  List<_KitabahStroke> _playerStrokes(Size canvasSize) {
    if (_strokes.isNotEmpty) return _strokes;
    return _buildDemoStrokes(canvasSize);
  }

  bool get _usingDemoStrokes => _strokes.isEmpty;

  double _totalDuration(List<_KitabahStroke> list) {
    if (list.isEmpty) return 0.0;
    double maxT = 0.0;
    for (final s in list) {
      if (s.endTime > maxT) maxT = s.endTime;
    }
    return math.max(maxT, 0.2);
  }

  int _currentStrokeIndex(List<_KitabahStroke> list) {
    if (list.isEmpty) return 0;
    if (!_isReplayActive) return list.length;
    int count = 0;
    for (final s in list) {
      if (s.startTime <= _playbackTime + 0.0001) {
        count++;
      }
    }
    return count.clamp(0, list.length);
  }

  void _onTick(Duration elapsed) {
    final strokes = _playerStrokes(_lastCanvasSize);
    final double total = _totalDuration(strokes);
    if (total <= 0) {
      _pausePlayback();
      return;
    }
    final double dt = (elapsed - _lastTickElapsed).inMicroseconds / 1e6;
    _lastTickElapsed = elapsed;
    if (dt <= 0) return;

    final double nextTime = _playbackTime + dt * _playbackSpeed;
    if (nextTime >= total) {
      _ticker.stop();
      setState(() {
        _playbackTime = total;
        _isPlaying = false;
        _isReplayActive = true;
      });
      if (_videoRecorder != null) {
        unawaited(_finishTimeLapseWebRecording());
      }
    } else {
      setState(() {
        _playbackTime = nextTime;
      });
    }
  }

  void _togglePlayPause() {
    HapticFeedback.selectionClick();
    final strokes = _playerStrokes(_lastCanvasSize);
    final double total = _totalDuration(strokes);
    if (strokes.isEmpty || total <= 0) return;

    if (_isPlaying) {
      _pausePlayback();
    } else {
      setState(() {
        if (!_isReplayActive || _playbackTime >= total - 0.02) {
          _playbackTime = 0.0;
        }
        _isReplayActive = true;
        _isPlaying = true;
      });
      _lastTickElapsed = Duration.zero;
      if (!_ticker.isActive) {
        _ticker.start();
      }
    }
  }

  void _pausePlayback() {
    if (_ticker.isActive) {
      _ticker.stop();
    }
    if (_isPlaying) {
      setState(() {
        _isPlaying = false;
      });
    }
  }

  void _stopReplayToLive() {
    if (_ticker.isActive) {
      _ticker.stop();
    }
    _isPlaying = false;
    _isReplayActive = false;
    _playbackTime = _strokes.isEmpty ? 0.0 : _totalDuration(_strokes);
  }

  void _seekTo(double seconds) {
    final strokes = _playerStrokes(_lastCanvasSize);
    final double total = _totalDuration(strokes);
    setState(() {
      _isReplayActive = true;
      _playbackTime = seconds.clamp(0.0, total);
    });
  }

  void _stepStroke(int delta) {
    HapticFeedback.selectionClick();
    _pausePlayback();
    final strokes = _playerStrokes(_lastCanvasSize);
    if (strokes.isEmpty) return;

    final List<double> stops = [0.0, ...strokes.map((s) => s.endTime)];
    final double current = _isReplayActive ? _playbackTime : stops.last;

    double target = current;
    if (delta > 0) {
      target = stops.last;
      for (final t in stops) {
        if (t > current + 0.02) {
          target = t;
          break;
        }
      }
    } else {
      target = 0.0;
      for (int i = stops.length - 1; i >= 0; i--) {
        if (stops[i] < current - 0.02) {
          target = stops[i];
          break;
        }
      }
    }

    setState(() {
      _isReplayActive = true;
      _playbackTime = target;
    });
  }

  void _cyclePlaybackSpeed() {
    HapticFeedback.selectionClick();
    final idx = _speedOptions.indexOf(_playbackSpeed);
    final nextIdx = (idx + 1) % _speedOptions.length;
    setState(() {
      _playbackSpeed = _speedOptions[nextIdx];
    });
  }

  String _formatSeconds(double sec) {
    final double clamped = math.max(0.0, sec);
    final int mins = clamped ~/ 60;
    final double rem = clamped - mins * 60;
    final String remStr = rem.toStringAsFixed(1).padLeft(4, '0');
    return '$mins:$remStr';
  }

  void _switchMode(_KitabahMode nextMode) {
    if (_mode == nextMode) return;
    HapticFeedback.selectionClick();
    _pausePlayback();
    final bool wasHijaiyah = _mode == _KitabahMode.hijaiyah;
    setState(() {
      _mode = nextMode;
      _imlaPeek = false;
      _lastScore = null;
      _lastFeedback = null;
      _srsSyncNote = null;
      _disposeDiffOverlay();
      if (nextMode == _KitabahMode.hijaiyah) {
        _strokes.clear();
        _redoStack.clear();
        _preEraseSnapshot = null;
        _resetZoom();
      } else if (wasHijaiyah) {
        _strokes.clear();
        _redoStack.clear();
        _preEraseSnapshot = null;
      }
      if (nextMode == _KitabahMode.lauh && _paper == _PaperTheme.white) {
        _paper = _PaperTheme.parchment;
      } else if ((nextMode == _KitabahMode.tracing ||
              nextMode == _KitabahMode.hijaiyah) &&
          _paper == _PaperTheme.parchment) {
        _paper = _PaperTheme.white;
      }
    });
    if (wasHijaiyah && nextMode != _KitabahMode.hijaiyah) {
      _restoreWorkForCurrentAyah();
    }
    if (nextMode == _KitabahMode.imla && _autoImlaDictation) {
      unawaited(_playDictationPrompt());
    }
  }

  void _cycleChunkMode() {
    HapticFeedback.selectionClick();
    setState(() {
      _stopReplayToLive();
      _chunkMode = switch (_chunkMode) {
        _TextChunkMode.ayah => _TextChunkMode.phrase,
        _TextChunkMode.phrase => _TextChunkMode.word,
        _TextChunkMode.word => _TextChunkMode.ayah,
      };
      _chunkIndex = 0;
      _strokes.clear();
      _redoStack.clear();
      _preEraseSnapshot = null;
      _imlaPeek = false;
      _lastScore = null;
      _lastFeedback = null;
      _srsSyncNote = null;
      _disposeDiffOverlay();
      _resetZoom();
    });
  }

  void _cycleFadingLevel() {
    HapticFeedback.selectionClick();
    setState(() {
      _fadingLevel = switch (_fadingLevel) {
        _FadingLevel.full => _FadingLevel.firstLetters,
        _FadingLevel.firstLetters => _FadingLevel.cloze,
        _FadingLevel.cloze => _FadingLevel.blank,
        _FadingLevel.blank => _FadingLevel.full,
      };
    });
  }

  void _adjustFontScale(double delta) {
    HapticFeedback.selectionClick();
    setState(() {
      _fontScale = (_fontScale + delta).clamp(0.75, 1.85);
    });
  }

  void _resetZoom() {
    _zoomScale = 1.0;
    _panOffset = Offset.zero;
  }

  Offset _clampPan(Offset pan, double scale, Size size) {
    if (scale <= 1.001) return Offset.zero;
    final double minX = size.width * (1.0 - scale);
    final double minY = size.height * (1.0 - scale);
    return Offset(
      pan.dx.clamp(minX - 24, 24.0),
      pan.dy.clamp(minY - 24, 24.0),
    );
  }

  Offset _toPaperCoords(Offset localPos) {
    return (localPos - _panOffset) / _zoomScale;
  }

  void _toggleLandscapeRotation(bool currentlyLandscape) {
    HapticFeedback.selectionClick();
    if (!PlatformCapabilities.isWeb && !PlatformCapabilities.isDesktop) {
      if (currentlyLandscape && !_forceRotatedLandscape) {
        unawaited(SystemChrome.setPreferredOrientations([
          DeviceOrientation.portraitUp,
        ]));
      } else {
        unawaited(SystemChrome.setPreferredOrientations([
          DeviceOrientation.landscapeLeft,
          DeviceOrientation.landscapeRight,
        ]));
      }
      return;
    }
    setState(() {
      _forceRotatedLandscape = !_forceRotatedLandscape;
      _resetZoom();
    });
  }

  void _clearCanvas() {
    HapticFeedback.selectionClick();
    setState(() {
      _stopReplayToLive();
      if (_strokes.isNotEmpty) {
        _preEraseSnapshot = List<_KitabahStroke>.from(_strokes);
      }
      _strokes.clear();
      _redoStack.clear();
      _activeStroke = null;
      _lastScore = null;
      _lastFeedback = null;
      _srsSyncNote = null;
      _disposeDiffOverlay();
    });
  }

  void _undoStroke() {
    if (_preEraseSnapshot != null && _preEraseSnapshot!.isNotEmpty) {
      HapticFeedback.selectionClick();
      setState(() {
        _stopReplayToLive();
        _strokes
          ..clear()
          ..addAll(_preEraseSnapshot!);
        _preEraseSnapshot = null;
        _playbackTime = _strokes.isEmpty ? 0.0 : _totalDuration(_strokes);
        _lastScore = null;
        _lastFeedback = null;
        _srsSyncNote = null;
        _disposeDiffOverlay();
      });
      unawaited(_autoSaveCurrentWork());
      return;
    }
    if (_strokes.isEmpty) return;
    HapticFeedback.selectionClick();
    setState(() {
      _stopReplayToLive();
      final removed = _strokes.removeLast();
      _redoStack.add(removed);
      _playbackTime = _strokes.isEmpty ? 0.0 : _totalDuration(_strokes);
      _lastScore = null;
      _lastFeedback = null;
      _srsSyncNote = null;
      _disposeDiffOverlay();
    });
    unawaited(_autoSaveCurrentWork());
  }

  void _redoStroke() {
    if (_redoStack.isEmpty) return;
    HapticFeedback.selectionClick();
    setState(() {
      _stopReplayToLive();
      final restored = _redoStack.removeLast();
      _strokes.add(restored);
      _playbackTime = _totalDuration(_strokes);
      _lastScore = null;
      _lastFeedback = null;
      _srsSyncNote = null;
      _disposeDiffOverlay();
    });
    unawaited(_autoSaveCurrentWork());
  }

  void _stepPosition(int delta) {
    HapticFeedback.selectionClick();
    if (_mode == _KitabahMode.hijaiyah) {
      final total = KitabahPedagogyHelper.hijaiyahCatalog.length;
      setState(() {
        _stopReplayToLive();
        _hijaiyahIndex = (_hijaiyahIndex + delta) % total;
        if (_hijaiyahIndex < 0) _hijaiyahIndex += total;
        _strokes.clear();
        _redoStack.clear();
        _preEraseSnapshot = null;
        _lastScore = null;
        _lastFeedback = null;
        _srsSyncNote = null;
        _disposeDiffOverlay();
        _resetZoom();
      });
      return;
    }
    final totalChunks = _totalChunks;
    if (_chunkMode != _TextChunkMode.ayah && totalChunks > 0) {
      final nextC = _chunkIndex + delta;
      if (nextC >= 0 && nextC < totalChunks) {
        setState(() {
          _stopReplayToLive();
          _chunkIndex = nextC;
          _strokes.clear();
          _redoStack.clear();
          _preEraseSnapshot = null;
          _imlaPeek = false;
          _lastScore = null;
          _lastFeedback = null;
          _srsSyncNote = null;
          _disposeDiffOverlay();
          _resetZoom();
        });
        if (_mode == _KitabahMode.imla && _autoImlaDictation) {
          unawaited(_playDictationPrompt());
        }
        return;
      }
    }
    final maxA = QuranMetadata.getAyahCount(_surah).clamp(1, 286);
    int nextS = _surah;
    int nextA = _ayah + delta;
    if (nextA > maxA) {
      if (nextS < 114) {
        nextS++;
        nextA = 1;
      } else {
        nextA = maxA;
      }
    } else if (nextA < 1) {
      if (nextS > 1) {
        nextS--;
        nextA = QuranMetadata.getAyahCount(nextS).clamp(1, 286);
      } else {
        nextA = 1;
      }
    }
    setState(() {
      _stopReplayToLive();
      _surah = nextS;
      _ayah = nextA;
      _chunkIndex = 0;
      _strokes.clear();
      _redoStack.clear();
      _preEraseSnapshot = null;
      _imlaPeek = false;
      _lastScore = null;
      _lastFeedback = null;
      _srsSyncNote = null;
      _disposeDiffOverlay();
      _resetZoom();
    });
    _restoreWorkForCurrentAyah();
    if (_mode == _KitabahMode.imla && _autoImlaDictation) {
      unawaited(_playDictationPrompt());
    }
  }

  void _cycleGhostOpacity() {
    HapticFeedback.selectionClick();
    setState(() {
      if (_mode == _KitabahMode.imla) {
        _imlaPeek = !_imlaPeek;
        return;
      }
      if (_tracingGhostOpacity >= 0.32) {
        _tracingGhostOpacity = 0.24;
      } else if (_tracingGhostOpacity >= 0.20) {
        _tracingGhostOpacity = 0.10;
      } else if (_tracingGhostOpacity > 0.0) {
        _tracingGhostOpacity = 0.0;
      } else {
        _tracingGhostOpacity = 0.38;
      }
    });
  }

  void _cyclePaperTheme() {
    HapticFeedback.selectionClick();
    setState(() {
      _paper = switch (_paper) {
        _PaperTheme.white => _PaperTheme.parchment,
        _PaperTheme.parchment => _PaperTheme.dark,
        _PaperTheme.dark => _PaperTheme.white,
      };
      if (_paper == _PaperTheme.dark && _penColor == const Color(0xFF111827)) {
        _penColor = const Color(0xFF34D399);
      } else if (_paper != _PaperTheme.dark &&
          _penColor == const Color(0xFF34D399)) {
        _penColor = const Color(0xFF064E3B);
      }
    });
  }

  /// Auto-fit the Arabic text to comfortably fill ~78% of the available writing sheet.
  double _computeFontSize(Size canvasSize, String text) {
    if (text.isEmpty || canvasSize.width < 40 || canvasSize.height < 40) {
      return 56.0;
    }
    final double maxW = math.max(80.0, canvasSize.width - 34.0);
    final double maxH = math.max(80.0, canvasSize.height * 0.78);

    final double ceiling = switch (_chunkMode) {
      _TextChunkMode.word => math.min(180.0, canvasSize.height * 0.56),
      _TextChunkMode.phrase => math.min(140.0, canvasSize.height * 0.44),
      _TextChunkMode.ayah => math.min(115.0, canvasSize.height * 0.36),
    };

    double low = 28.0;
    double high = math.max(low + 4.0, ceiling);
    double best = low;

    final double lineHeight = _khatStyle == _KhatStyle.ruqaa ? 1.85 : 1.72;
    for (int i = 0; i < 10; i++) {
      final double mid = (low + high) / 2;
      final tp = TextPainter(
        text: TextSpan(
          text: text,
          style: TextStyle(
            fontFamily: _khatStyle.fontFamily,
            fontFamilyFallback: const ['HafsSmart', 'AmiriQuran'],
            fontSize: mid,
            height: lineHeight,
          ),
        ),
        textDirection: TextDirection.rtl,
        textAlign: TextAlign.center,
      )..layout(maxWidth: maxW);

      if (tp.height <= maxH && tp.width <= maxW) {
        best = mid;
        low = mid;
      } else {
        high = mid;
      }
    }

    return (best * _fontScale).clamp(30.0, 210.0);
  }

  Future<ui.Image> _decodeRgbaImage(
      Uint8List bytes, int width, int height) {
    final completer = Completer<ui.Image>();
    ui.decodeImageFromPixels(
      bytes,
      width,
      height,
      ui.PixelFormat.rgba8888,
      (img) => completer.complete(img),
    );
    return completer.future;
  }

  /// Kanji-style offscreen pixel-mask accuracy scoring + Visual Diff (Green/Red) + Hafiz SRS sync.
  Future<void> _evaluateWriting() async {
    if (_checking) return;
    if (_strokes.isEmpty) {
      setState(() {
        _lastScore = 0;
        _lastFeedback = _isId
            ? 'Tulis dulu di kertas sebelum mengecek.'
            : 'Write on the canvas first before checking.';
      });
      return;
    }
    final box = _canvasKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return;
    final canvasSize = box.size;
    // Always evaluate against the full target text (even in Fading Level 2/3!)
    final text = _fullChunkArabicText;
    if (text.isEmpty) return;

    _pausePlayback();
    setState(() {
      _checking = true;
      _isReplayActive = false;
      _srsSyncNote = null;
    });
    try {
      const double evalMax = 240.0;
      final double scale = math.min(
        evalMax / math.max(1.0, canvasSize.width),
        evalMax / math.max(1.0, canvasSize.height),
      );
      final int ew = (canvasSize.width * scale).round().clamp(64, 240);
      final int eh = (canvasSize.height * scale).round().clamp(64, 240);

      final targetRec = ui.PictureRecorder();
      final targetCanvas = Canvas(
        targetRec,
        Rect.fromLTWH(0, 0, ew.toDouble(), eh.toDouble()),
      );
      targetCanvas.scale(scale, scale);
      final fontSize = _computeFontSize(canvasSize, text);
      final double lineHeight = _khatStyle == _KhatStyle.ruqaa ? 1.85 : 1.72;
      final tp = TextPainter(
        text: TextSpan(
          text: text,
          style: TextStyle(
            fontFamily: _khatStyle.fontFamily,
            fontFamilyFallback: const ['HafsSmart', 'AmiriQuran'],
            fontSize: fontSize,
            height: lineHeight,
            color: Colors.white,
          ),
        ),
        textDirection: TextDirection.rtl,
        textAlign: TextAlign.center,
      )..layout(maxWidth: canvasSize.width - 34.0);
      final dx = (canvasSize.width - tp.width) / 2;
      final dy = (canvasSize.height - tp.height) / 2;
      tp.paint(targetCanvas, Offset(dx, dy));
      final targetImg = await targetRec.endRecording().toImage(ew, eh);
      final targetBytes =
          await targetImg.toByteData(format: ui.ImageByteFormat.rawRgba);
      targetImg.dispose();

      final userRec = ui.PictureRecorder();
      final userCanvas = Canvas(
        userRec,
        Rect.fromLTWH(0, 0, ew.toDouble(), eh.toDouble()),
      );
      userCanvas.scale(scale, scale);
      for (final st in _strokes) {
        final p = Paint()
          ..color = Colors.white
          ..strokeWidth = (st.width * 2.2).clamp(16.0, 32.0)
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..style = PaintingStyle.stroke;
        if (st.points.length == 1) {
          userCanvas.drawCircle(
            st.points.first,
            p.strokeWidth / 2,
            Paint()..color = Colors.white,
          );
        } else if (st.points.length > 1) {
          final path = Path()
            ..moveTo(st.points.first.dx, st.points.first.dy);
          for (int i = 1; i < st.points.length; i++) {
            path.lineTo(st.points[i].dx, st.points[i].dy);
          }
          userCanvas.drawPath(path, p);
        }
      }
      final userImg = await userRec.endRecording().toImage(ew, eh);
      final userBytes =
          await userImg.toByteData(format: ui.ImageByteFormat.rawRgba);
      userImg.dispose();

      if (targetBytes == null || userBytes == null) {
        setState(() => _checking = false);
        return;
      }

      final tList = targetBytes.buffer.asUint8List();
      final uList = userBytes.buffer.asUint8List();
      final diffRgba = Uint8List(ew * eh * 4);
      int targetPx = 0;
      int userPx = 0;
      int overlapPx = 0;
      int rightTarget = 0;
      int rightOverlap = 0;
      int leftTarget = 0;
      int leftOverlap = 0;
      final int midX = ew ~/ 2;

      for (int y = 0; y < eh; y++) {
        for (int x = 0; x < ew; x++) {
          final int idx = (y * ew + x) * 4;
          final bool isT = tList[idx + 3] > 35;
          final bool isU = uList[idx + 3] > 35;
          if (isT) {
            targetPx++;
            if (x >= midX) {
              rightTarget++;
            } else {
              leftTarget++;
            }
          }
          if (isU) userPx++;
          if (isT && isU) {
            overlapPx++;
            if (x >= midX) {
              rightOverlap++;
            } else {
              leftOverlap++;
            }
            // Emerald green match
            diffRgba[idx] = 16;
            diffRgba[idx + 1] = 185;
            diffRgba[idx + 2] = 129;
            diffRgba[idx + 3] = 145;
          } else if (isT && !isU) {
            // Red highlight for missed letters/harakat
            diffRgba[idx] = 239;
            diffRgba[idx + 1] = 68;
            diffRgba[idx + 2] = 68;
            diffRgba[idx + 3] = 165;
          }
        }
      }

      final ui.Image diffImage = await _decodeRgbaImage(diffRgba, ew, eh);

      final double coverage = targetPx > 0 ? (overlapPx / targetPx) : 0.0;
      final double precision = userPx > 0 ? (overlapPx / userPx) : 0.0;
      final int score =
          ((coverage * 0.72 + math.min(1.0, precision * 1.8) * 0.28) * 100)
              .round()
              .clamp(5, 100);

      final double rightCov =
          rightTarget > 0 ? (rightOverlap / rightTarget) : 1.0;
      final double leftCov = leftTarget > 0 ? (leftOverlap / leftTarget) : 1.0;

      HapticFeedback.mediumImpact();
      String fb;
      if (score >= 82) {
        fb = _isId
            ? '🌟 Mumtaz! Tulisan sangat rapi & presisi!'
            : '🌟 Excellent precision!';
      } else if (rightCov > 0.52 && leftCov < 0.34) {
        fb = _isId
            ? '✍️ Bagian akhir (kiri) kurang lengkap — lihat tanda merah.'
            : '✍️ Ending (left side) incomplete — check red highlights.';
      } else if (leftCov > 0.52 && rightCov < 0.34) {
        fb = _isId
            ? '✍️ Bagian awal (kanan) terlewat — lihat tanda merah.'
            : '✍️ Beginning (right side) missed — check red highlights.';
      } else if (score >= 62) {
        fb = _isId
            ? '👍 Bagus! Perbaiki sedikit bagian merah atau lanjut.'
            : '👍 Good job! Refine red marks or continue.';
      } else {
        fb = _isId
            ? '✍️ Lengkapi huruf & harakat yang bertanda merah.'
            : '✍️ Complete the letters & marks highlighted in red.';
      }

      // Sync result to Hafiz SRS Service
      String? srsNote;
      try {
        final srs = HafizSrsService.instance;
        await srs.ensureLoaded();
        bool matchedUnit = false;
        for (final unit in srs.units) {
          if (unit.surah == _surah &&
              _ayah >= unit.startAyah &&
              _ayah <= unit.endAyah) {
            await srs.recordReview(unit.id, score);
            matchedUnit = true;
            break;
          }
        }
        if (_mode == _KitabahMode.imla && score < 62) {
          await srs.queueWeakAyahForTomorrow(_surah, _ayah);
          srsNote = _isId
              ? 'Dijadwalkan murajaah besok di Hafiz Studio'
              : 'Queued for tomorrow\'s review in Hafiz Studio';
        } else if (matchedUnit && score >= 70) {
          srsNote = _isId
              ? 'Skor Mutqin diperbarui di Hafiz Studio'
              : 'Mutqin score updated in Hafiz Studio';
        }
      } catch (_) {}

      if (!mounted) {
        diffImage.dispose();
        return;
      }

      KitabahKidsProfile? nextKidsProfile;
      int? earnedKidsPts;
      int earnedKidsStars = 0;
      if (_kidsMode) {
        final reward = _kidsProfile.applyScore(score);
        nextKidsProfile = reward.profile;
        earnedKidsPts = reward.earnedXp;
        earnedKidsStars = reward.stars;
        unawaited(KitabahStorageService.instance.saveKidsProfile(reward.profile));
        if (score >= 82) {
          unawaited(HafizCelebrationSound.instance.playBlockTriumphFanfare());
        } else if (score >= 62) {
          unawaited(HafizCelebrationSound.instance.playAyahCompleteChime());
        } else if (score < 40) {
          unawaited(HafizCelebrationSound.instance.playWrongBeep());
        }
      }

      setState(() {
        _checking = false;
        _disposeDiffOverlay();
        _diffOverlayImage = diffImage;
        _lastScore = score;
        _lastFeedback = fb;
        _srsSyncNote = srsNote;
        if (nextKidsProfile != null) {
          _kidsProfile = nextKidsProfile;
          _lastKidsEarnedPoints = earnedKidsPts;
          _lastKidsEarnedStars = earnedKidsStars;
        }
        if (_mode == _KitabahMode.imla) {
          _imlaPeek = true;
        }
        if (_examActive) {
          _examEntries.removeWhere((e) => e.surah == _surah && e.ayah == _ayah);
          _examEntries.add(
            KitabahExamEntry(
              surah: _surah,
              ayah: _ayah,
              score: score,
              passed: score >= 62,
            ),
          );
        }
      });

      unawaited(_autoSaveCurrentWork(
        evaluatedScore: score,
        imlaPassed: _mode == _KitabahMode.imla && score >= 62,
      ));

      if (score >= 62 && _mode != _KitabahMode.hijaiyah) {
        unawaited(_playDictationPrompt());
      }
    } catch (_) {
      if (mounted) setState(() => _checking = false);
    }
  }

  /// Exports a high-resolution (1080x1350) calligraphic Lauh poster PNG.
  Future<void> _exportCalligraphyPoster() async {
    if (_exporting) return;
    setState(() => _exporting = true);
    try {
      const double pw = 1080.0;
      const double ph = 1350.0;
      final rec = ui.PictureRecorder();
      final canvas = Canvas(rec, const Rect.fromLTWH(0, 0, pw, ph));

      final bool isDark = _paper == _PaperTheme.dark;
      final Color bgTop = isDark
          ? const Color(0xFF07130F)
          : (_paper == _PaperTheme.parchment
              ? const Color(0xFFFDF6E2)
              : const Color(0xFFFAFDFB));
      final Color bgBot = isDark
          ? const Color(0xFF0D261D)
          : (_paper == _PaperTheme.parchment
              ? const Color(0xFFF5E6C4)
              : const Color(0xFFECFDF5));
      final Color inkPrimary = isDark ? Colors.white : const Color(0xFF064E3B);

      // Background gradient
      canvas.drawRect(
        const Rect.fromLTWH(0, 0, pw, ph),
        Paint()
          ..shader = ui.Gradient.linear(
            const Offset(0, 0),
            const Offset(0, ph),
            [bgTop, bgBot],
          ),
      );

      // Double golden ornamental Lauh frame
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          const Rect.fromLTWH(34, 34, pw - 68, ph - 68),
          const Radius.circular(36),
        ),
        Paint()
          ..color = const Color(0xFFD4A017).withValues(alpha: 0.65)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 4.0,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          const Rect.fromLTWH(50, 50, pw - 100, ph - 100),
          const Radius.circular(28),
        ),
        Paint()
          ..color = const Color(0xFF10B981).withValues(alpha: 0.35)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.0,
      );

      // Header badge (flavor-aware for MI-QRO & MI-Hafiz)
      final headerTp = TextPainter(
        text: TextSpan(
          text:
              '${KitabahA4Renderer.flavorBrandTitle}  •  ${_surahLatin(_surah).toUpperCase()} $_surah:$_ayah',
          style: TextStyle(
            color: KitabahA4Renderer.flavorAccent,
            fontSize: 24,
            fontWeight: FontWeight.w900,
            letterSpacing: 1.6,
          ),
        ),
        textDirection: TextDirection.ltr,
        textAlign: TextAlign.center,
      )..layout(maxWidth: pw - 140);
      headerTp.paint(canvas, Offset((pw - headerTp.width) / 2, 84));

      // Center artwork box
      const Rect artRect = Rect.fromLTWH(90, 170, pw - 180, 820);
      final List<_KitabahStroke> strokes = _strokes.isNotEmpty
          ? _strokes
          : _buildDemoStrokes(_lastCanvasSize);

      // Optional faint guide underlay
      final String fullText = _fullChunkArabicText;
      if (fullText.isNotEmpty && _mode != _KitabahMode.lauh) {
        final double posterFontSize =
            (_computeFontSize(_lastCanvasSize, fullText) *
                    (artRect.width / math.max(1.0, _lastCanvasSize.width)))
                .clamp(46.0, 150.0);
        final tp = TextPainter(
          text: TextSpan(
            text: fullText,
            style: TextStyle(
              fontFamily: _khatStyle.fontFamily,
              fontFamilyFallback: const ['HafsSmart', 'AmiriQuran'],
              fontSize: posterFontSize,
              height: _khatStyle == _KhatStyle.ruqaa ? 1.85 : 1.72,
              color: inkPrimary.withValues(alpha: 0.16),
            ),
          ),
          textDirection: TextDirection.rtl,
          textAlign: TextAlign.center,
        )..layout(maxWidth: artRect.width - 20);
        tp.paint(
          canvas,
          Offset(
            artRect.left + (artRect.width - tp.width) / 2,
            artRect.top + (artRect.height - tp.height) / 2,
          ),
        );
      }

      // Scale and paint user/demo calligraphic strokes proportionally into artRect
      final double sx = artRect.width / math.max(1.0, _lastCanvasSize.width);
      final double sy = artRect.height / math.max(1.0, _lastCanvasSize.height);
      final double sFit = math.min(sx, sy);
      final double offX =
          artRect.left + (artRect.width - _lastCanvasSize.width * sFit) / 2;
      final double offY =
          artRect.top + (artRect.height - _lastCanvasSize.height * sFit) / 2;

      canvas.save();
      canvas.translate(offX, offY);
      canvas.scale(sFit);
      for (final st in strokes) {
        if (st.nibStyle == _PenNibStyle.qalam) {
          KitabahA4Renderer.paintQalamStroke(
            canvas,
            st.points,
            st.color,
            st.width,
            pressures: st.pressures,
          );
        } else {
          KitabahA4Renderer.paintRoundStroke(
            canvas,
            st.points,
            st.color,
            st.width,
            pressures: st.pressures,
          );
        }
      }
      canvas.restore();

      // Translation & score footer
      String? trans = QuranTranslationService.instance
          .getCachedTranslation(_surah, _ayah);
      trans ??= await QuranTranslationService.instance
          .getTranslation(_surah, _ayah)
          .timeout(const Duration(seconds: 2), onTimeout: () => null);
      if (trans != null && trans.isNotEmpty) {
        final clean = QuranTranslationService.instance.cleanText(trans);
        final transTp = TextPainter(
          text: TextSpan(
            text: '"$clean"',
            style: TextStyle(
              color: inkPrimary.withValues(alpha: 0.78),
              fontSize: 25,
              height: 1.45,
              fontStyle: FontStyle.italic,
            ),
          ),
          textDirection: TextDirection.ltr,
          textAlign: TextAlign.center,
          maxLines: 4,
          ellipsis: '...',
        )..layout(maxWidth: pw - 160);
        transTp.paint(canvas, Offset((pw - transTp.width) / 2, 1035));
      }

      final String footerText = _lastScore != null
          ? '${_khatStyle.label(_isId)}  •  Skor $_lastScore%  •  ${KitabahA4Renderer.flavorDomain}'
          : '${_khatStyle.label(_isId)}  •  ${KitabahA4Renderer.flavorDomain}';
      final footTp = TextPainter(
        text: TextSpan(
          text: footerText,
          style: TextStyle(
            color: const Color(0xFFD4A017),
            fontSize: 22,
            fontWeight: FontWeight.w800,
          ),
        ),
        textDirection: TextDirection.ltr,
        textAlign: TextAlign.center,
      )..layout(maxWidth: pw - 140);
      footTp.paint(canvas, Offset((pw - footTp.width) / 2, ph - 115));

      final img = await rec.endRecording().toImage(pw.toInt(), ph.toInt());
      final byteData = await img.toByteData(format: ui.ImageByteFormat.png);
      img.dispose();

      if (byteData == null) return;
      final pngBytes = byteData.buffer.asUint8List();
      final slug = AppFlavorConfig.current.flavor.name;
      final fileName = '${slug}_kitabah_${_surah}_$_ayah.png';

      if (PlatformCapabilities.isWeb) {
        downloadMediaBytesInBrowser(pngBytes, fileName, mimeType: 'image/png');
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(_isId
                  ? 'Poster kaligrafi diunduh ($fileName)'
                  : 'Calligraphy poster downloaded ($fileName)'),
            ),
          );
        }
      } else {
        await SharePlus.instance.share(
          ShareParams(
            files: [
              XFile.fromData(pngBytes, name: fileName, mimeType: 'image/png'),
            ],
            text:
                'Kaligrafi ${_surahLatin(_surah)} $_surah:$_ayah • ${KitabahA4Renderer.flavorBrandTitle}',
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Export error: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  Future<void> _startTimeLapseReplay({required bool recordWebTab}) async {
    if (recordWebTab && supportsWebMurottalExport) {
      final handle = createWebVideoCaptureHandle();
      final started = await handle.start();
      if (!started) {
        handle.dispose();
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                handle.lastError ??
                    (_isId
                        ? 'Browser tidak mendukung rekam tab; masuk ke Cinema Preview.'
                        : 'Tab capture unavailable; opening Cinema Preview.'),
              ),
            ),
          );
        }
      } else {
        _videoRecorder = handle;
      }
    }

    setState(() {
      _cinemaMode = true;
      _playbackSpeed = 1.5;
      _playbackTime = 0.0;
      _isReplayActive = true;
      _isPlaying = true;
      _resetZoom();
    });
    _lastTickElapsed = Duration.zero;
    if (!_ticker.isActive) {
      _ticker.start();
    }
    unawaited(_playDictationPrompt());
  }

  Future<void> _finishTimeLapseWebRecording() async {
    final handle = _videoRecorder;
    _videoRecorder = null;
    if (handle == null) return;
    final bytes = await handle.stop();
    if (bytes != null && bytes.isNotEmpty) {
      final fileName =
          'miqro_kitabah_timelapse_${_surah}_$_ayah.${handle.fileExtension}';
      downloadMediaBytesInBrowser(bytes, fileName, mimeType: handle.mimeType);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(_isId
                ? 'Video Time-Lapse disimpan ($fileName)'
                : 'Time-Lapse video saved ($fileName)'),
          ),
        );
      }
    }
  }

  Future<String?> _loadTranslationForPrint() async {
    if (_mode == _KitabahMode.hijaiyah) return _currentHijaiyah.tip(_isId);
    String? trans =
        QuranTranslationService.instance.getCachedTranslation(_surah, _ayah);
    trans ??= await QuranTranslationService.instance
        .getTranslation(_surah, _ayah)
        .timeout(const Duration(seconds: 2), onTimeout: () => null);
    if (trans == null || trans.isEmpty) return null;
    return QuranTranslationService.instance.cleanText(trans);
  }

  Future<void> _printArtworkA4(String studentName) async {
    if (_exporting) return;
    _studentName = studentName;
    setState(() => _exporting = true);
    try {
      final trans = await _loadTranslationForPrint();
      final strokesToPrint = _strokes.isNotEmpty
          ? _toStrokeDataList()
          : _buildDemoStrokes(_lastCanvasSize)
              .map(
                (s) => KitabahStrokeData(
                  points: s.points,
                  timestamps: s.timestamps,
                  pressures: s.pressures,
                  colorArgb: s.color.toARGB32(),
                  width: s.width,
                  isQalam: s.nibStyle == _PenNibStyle.qalam,
                ),
              )
              .toList(growable: false);

      final png = await KitabahA4Renderer.renderA4ArtworkPng(
        surahName: _mode == _KitabahMode.hijaiyah
            ? 'Hijaiyah ${_currentHijaiyah.name}'
            : _surahLatin(_surah),
        surah: _surah,
        ayah: _ayah,
        arabicText: _fullChunkArabicText,
        fontFamily: _khatStyle.fontFamily,
        lineHeight: _khatStyle == _KhatStyle.ruqaa ? 1.85 : 1.72,
        khatLabel: _khatStyle.label(_isId),
        sourceCanvasSize: _lastCanvasSize,
        strokes: strokesToPrint,
        includeGuideUnderlay: _mode != _KitabahMode.lauh,
        translationText: trans,
        score: _lastScore,
        studentName: studentName,
        isId: _isId,
      );
      if (png == null) return;
      final slug = AppFlavorConfig.current.flavor.name;
      await printA4PngBytes(
        pngBytes: png,
        jobTitle: '${KitabahA4Renderer.flavorBrandTitle} $_surah:$_ayah',
        fileName: '${slug}_kitabah_a4_${_surah}_$_ayah.png',
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              _isId
                  ? 'Lembar hasil tulisan A4 siap dicetak / disimpan PDF!'
                  : 'A4 handwriting sheet sent to Print / Save PDF!',
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Print error: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  Future<void> _printWorksheetA4(
    KitabahWorksheetGuideMode guideMode,
    String studentName,
  ) async {
    if (_exporting) return;
    _studentName = studentName;
    setState(() => _exporting = true);
    try {
      final trans = await _loadTranslationForPrint();
      final fullText = _fullChunkArabicText;
      final png = await KitabahA4Renderer.renderA4WorksheetPng(
        surahName: _mode == _KitabahMode.hijaiyah
            ? 'Hijaiyah ${_currentHijaiyah.name}'
            : _surahLatin(_surah),
        surah: _surah,
        ayah: _ayah,
        arabicText: fullText,
        firstLettersText: _buildFirstLettersHint(fullText),
        fontFamily: _khatStyle.fontFamily,
        khatLabel: _khatStyle.label(_isId),
        guideMode: guideMode,
        translationText: trans,
        isId: _isId,
      );
      if (png == null) return;
      final slug = AppFlavorConfig.current.flavor.name;
      await printA4PngBytes(
        pngBytes: png,
        jobTitle: '${KitabahA4Renderer.flavorBrandTitle} Worksheet $_surah:$_ayah',
        fileName: '${slug}_worksheet_a4_${_surah}_$_ayah.png',
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              _isId
                  ? 'Lembar latihan Kitabah A4 (5 baris) siap dicetak!'
                  : 'A4 practice worksheet (5 rows) sent to print!',
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Print error: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  Future<void> _printPortfolioA4() async {
    if (_exporting) return;
    setState(() => _exporting = true);
    try {
      await KitabahStorageService.instance.ensureLoaded();
      final store = KitabahStorageService.instance;
      final summary = store.computeMushafSummary();
      final works = store.allWorksSorted;
      final entries = works
          .take(15)
          .map(
            (w) => KitabahExamEntry(
              surah: w.surah,
              ayah: w.ayah,
              score: w.bestScore ?? 80,
              passed: w.imlaPassed || (w.bestScore ?? 0) >= 62,
            ),
          )
          .toList(growable: false);

      final avg = summary.averageScore > 0
          ? summary.averageScore
          : (_lastScore ?? 0);
      final grade = avg >= 85
          ? (_isId ? 'Mumtaz' : 'Mumtaz')
          : (avg >= 72
              ? 'Jayyid Jiddan'
              : (avg >= 60 ? 'Jayyid' : (_isId ? 'Latihan' : 'Practice')));

      final png = await KitabahA4Renderer.renderA4ReportCardPng(
        reportTitle: _isId ? 'Portofolio Mushaf Kitabah' : 'Kitabah Mushaf Portfolio',
        surahName: _surahLatin(_surah),
        entries: entries,
        totalWrittenAyahs: summary.totalWrittenAyahs,
        totalImlaPassed: summary.totalImlaPassedAyahs,
        averageScore: avg,
        gradeLabel: grade,
        isId: _isId,
      );
      if (png == null) return;
      final slug = AppFlavorConfig.current.flavor.name;
      await printA4PngBytes(
        pngBytes: png,
        jobTitle: '${KitabahA4Renderer.flavorBrandTitle} Portfolio',
        fileName: '${slug}_kitabah_portfolio_a4.png',
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Print error: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  Future<void> _printExamReportA4(KitabahExamReport report) async {
    if (_exporting) return;
    setState(() => _exporting = true);
    try {
      await KitabahStorageService.instance.ensureLoaded();
      final summary = KitabahStorageService.instance.computeMushafSummary();
      final png = await KitabahA4Renderer.renderA4ReportCardPng(
        reportTitle: _isId
            ? "Rapor Ujian Imla' (${report.startAyah}-${report.endAyah})"
            : "Imla' Exam Report (${report.startAyah}-${report.endAyah})",
        surahName: _surahLatin(report.surah),
        entries: report.entries,
        totalWrittenAyahs: summary.totalWrittenAyahs,
        totalImlaPassed: summary.totalImlaPassedAyahs,
        averageScore: report.averageScore,
        gradeLabel: report.gradeLabel(isId: _isId),
        isId: _isId,
      );
      if (png == null) return;
      final slug = AppFlavorConfig.current.flavor.name;
      await printA4PngBytes(
        pngBytes: png,
        jobTitle:
            '${KitabahA4Renderer.flavorBrandTitle} Rapor ${report.surah}:${report.startAyah}-${report.endAyah}',
        fileName:
            '${slug}_rapor_imla_${report.surah}_${report.startAyah}_${report.endAyah}.png',
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Print error: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  void _openSavedWork(int surah, int ayah) {
    setState(() {
      _stopReplayToLive();
      _examActive = false;
      if (_mode == _KitabahMode.hijaiyah) {
        _mode = _KitabahMode.tracing;
      }
      _surah = surah;
      _ayah = ayah;
      _chunkMode = _TextChunkMode.ayah;
      _chunkIndex = 0;
      _strokes.clear();
      _redoStack.clear();
      _preEraseSnapshot = null;
      _imlaPeek = false;
      _lastScore = null;
      _lastFeedback = null;
      _srsSyncNote = null;
      _disposeDiffOverlay();
      _resetZoom();
    });
    _restoreWorkForCurrentAyah();
  }

  void _startMultiAyahExam(int surah, int startAyah, int count) {
    final maxA = QuranMetadata.getAyahCount(surah).clamp(1, 286);
    final actualCount = math.min(count, maxA - startAyah + 1).clamp(1, 7);
    setState(() {
      _stopReplayToLive();
      _examActive = true;
      _examSurah = surah;
      _examStartAyah = startAyah;
      _examTargetCount = actualCount;
      _examEntries.clear();
      _mode = _KitabahMode.imla;
      _chunkMode = _TextChunkMode.ayah;
      _chunkIndex = 0;
      _fadingLevel = _FadingLevel.blank;
      _surah = surah;
      _ayah = startAyah;
      _strokes.clear();
      _redoStack.clear();
      _preEraseSnapshot = null;
      _imlaPeek = false;
      _lastScore = null;
      _lastFeedback = null;
      _srsSyncNote = null;
      _disposeDiffOverlay();
      _resetZoom();
    });
    unawaited(_playDictationPrompt());
  }

  Future<void> _advanceOrFinishExam() async {
    if (!_examActive) return;
    // Ensure current ayah has an entry even if user skips checking
    final alreadyScored =
        _examEntries.any((e) => e.surah == _surah && e.ayah == _ayah);
    if (!alreadyScored) {
      _examEntries.add(
        KitabahExamEntry(
          surah: _surah,
          ayah: _ayah,
          score: _lastScore ?? 0,
          passed: (_lastScore ?? 0) >= 62,
        ),
      );
    }

    final int lastExamAyah = _examStartAyah + _examTargetCount - 1;
    if (_ayah < lastExamAyah) {
      setState(() {
        _stopReplayToLive();
        _ayah = _ayah + 1;
        _strokes.clear();
        _redoStack.clear();
        _preEraseSnapshot = null;
        _imlaPeek = false;
        _lastScore = null;
        _lastFeedback = null;
        _srsSyncNote = null;
        _disposeDiffOverlay();
        _resetZoom();
      });
      unawaited(_playDictationPrompt());
      return;
    }

    // Finish exam, save report, show summary dialog with 1-tap A4 Print
    final report = KitabahExamReport(
      surah: _examSurah,
      startAyah: _examStartAyah,
      endAyah: lastExamAyah,
      entries: List<KitabahExamEntry>.from(_examEntries),
      completedAt: DateTime.now(),
    );
    await KitabahStorageService.instance.saveExamReport(report);
    if (!mounted) return;
    setState(() {
      _examActive = false;
    });
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF0E1B16),
        title: Text(
          _isId ? "Rapor Ujian Imla' Selesai!" : "Imla' Exam Completed!",
          style: const TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.w900,
          ),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${_surahLatin(report.surah)} ${report.surah}:${report.startAyah}-${report.endAyah}',
              style: const TextStyle(
                color: Color(0xFF6EE7B7),
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              '${_isId ? "Rata-Rata" : "Average"}: ${report.averageScore}% • ${report.gradeLabel(isId: _isId)}',
              style: const TextStyle(
                color: Colors.white,
                fontSize: 15,
                fontWeight: FontWeight.w900,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              '${_isId ? "Lulus" : "Passed"}: ${report.passedCount}/${report.entries.length} ${_isId ? "ayat" : "ayahs"}',
              style: const TextStyle(color: Colors.white70, fontSize: 13),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(_isId ? 'Tutup' : 'Close'),
          ),
          FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: AppFlavorConfig.current.primaryColor,
            ),
            onPressed: () {
              Navigator.pop(ctx);
              unawaited(_printExamReportA4(report));
            },
            icon: const Icon(Icons.print_rounded, size: 17),
            label: Text(_isId ? 'Cetak Rapor A4' : 'Print A4 Report'),
          ),
        ],
      ),
    );
  }

  Future<void> _showPenSettingsSheet() async {
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (_) => KitabahPenSettingsSheet(
        penWidth: _penWidth,
        isQalam: _nibStyle == _PenNibStyle.qalam,
        eraserMode: _eraserMode,
        pressureEnabled: _pressureSensitive,
        autoTaperEnabled: _autoTaper,
        penColor: _penColor,
        isId: _isId,
        isDark: _kidsMode ? false : (_paper == _PaperTheme.dark),
        onPenWidthChanged: (w) => setState(() => _penWidth = w),
        onNibQalamChanged: (q) => setState(
          () => _nibStyle = q ? _PenNibStyle.qalam : _PenNibStyle.round,
        ),
        onEraserChanged: (e) => setState(() => _eraserMode = e),
        onPressureChanged: (p) => setState(() => _pressureSensitive = p),
        onAutoTaperChanged: (t) => setState(() => _autoTaper = t),
      ),
    );
  }

  Future<void> _showPortfolioAndExamSheet() async {
    await KitabahStorageService.instance.ensureLoaded();
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xFF0E1B16),
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => KitabahPortfolioAndExamSheet(
        currentSurah: _surah,
        currentAyah: _ayah,
        isId: _isId,
        onOpenWork: _openSavedWork,
        onStartMultiAyahExam: _startMultiAyahExam,
        onPrintExamReport: (r) => unawaited(_printExamReportA4(r)),
        onPrintPortfolio: () => unawaited(_printPortfolioA4()),
      ),
    );
  }

  Future<void> _showExportSheet() async {
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xFF0E1B16),
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => KitabahExportPrintSheet(
        isId: _isId,
        isWeb: PlatformCapabilities.isWeb,
        initialStudentName: _studentName,
        onPrintArtworkA4: (name) => unawaited(_printArtworkA4(name)),
        onPrintWorksheetA4: (mode, name) =>
            unawaited(_printWorksheetA4(mode, name)),
        onPrintPortfolioA4: () => unawaited(_printPortfolioA4()),
        onExportPosterPng: () => unawaited(_exportCalligraphyPoster()),
        onStartTimeLapse: () => unawaited(
          _startTimeLapseReplay(recordWebTab: PlatformCapabilities.isWeb),
        ),
      ),
    );
  }

  Future<void> _showKhatPicker() async {
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xFF0E1B16),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(18, 16, 18, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              _isId ? 'Pilih Gaya Khat Kaligrafi' : 'Choose Calligraphy Khat',
              style: const TextStyle(
                color: Colors.white,
                fontSize: 15,
                fontWeight: FontWeight.w900,
              ),
            ),
            const SizedBox(height: 10),
            for (final khat in _KhatStyle.values)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: () {
                    HapticFeedback.selectionClick();
                    setState(() => _khatStyle = khat);
                    Navigator.pop(ctx);
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 14, vertical: 10),
                    decoration: BoxDecoration(
                      color: _khatStyle == khat
                          ? const Color(0xFF10B981).withValues(alpha: 0.22)
                          : const Color(0xFF13261F),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: _khatStyle == khat
                            ? const Color(0xFF10B981)
                            : Colors.white12,
                      ),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                khat.label(_isId),
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                khat == _KhatStyle.hafs
                                    ? (_isId
                                        ? 'Rasm Utsmani standar Mushaf'
                                        : 'Standard Uthmani Mushaf')
                                    : khat == _KhatStyle.amiriQuran
                                        ? (_isId
                                            ? 'Naskhi klasik Kairo (Direkomendasikan)'
                                            : 'Classic Cairo Naskh (Recommended)')
                                        : khat == _KhatStyle.ruqaa
                                            ? (_isId
                                                ? 'Gaya tulisan tangan Arab'
                                                : 'Natural Arabic handwriting')
                                            : khat == _KhatStyle.rakkas
                                                ? (_isId
                                                    ? 'Kaligrafi tebal artistik Ottoman'
                                                    : 'Expressive bold calligraphy')
                                                : (_isId
                                                    ? 'Kaligrafi geometris Kufi'
                                                    : 'Architectural geometric Kufi'),
                                style: const TextStyle(
                                  color: Color(0xFF94A3B8),
                                  fontSize: 11,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 12),
                        Text(
                          'بِسْمِ ٱللَّهِ',
                          textDirection: TextDirection.rtl,
                          style: TextStyle(
                            fontFamily: khat.fontFamily,
                            fontFamilyFallback: const [
                              'HafsSmart',
                              'AmiriQuran'
                            ],
                            color: const Color(0xFFFDE68A),
                            fontSize: 22,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _showSurahAyahPicker() async {
    int tempS = _surah;
    int tempA = _ayah;
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xFF0E1B16),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) {
          final maxA = QuranMetadata.getAyahCount(tempS).clamp(1, 286);
          if (tempA > maxA) tempA = 1;
          return Padding(
            padding: const EdgeInsets.fromLTRB(18, 16, 18, 22),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  _isId
                      ? 'Pilih Surat & Ayat untuk Ditulis'
                      : 'Choose Surah & Ayah',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 15,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<int>(
                  initialValue: tempS,
                  dropdownColor: const Color(0xFF13261F),
                  style: const TextStyle(color: Colors.white, fontSize: 13),
                  decoration: InputDecoration(
                    filled: true,
                    fillColor: const Color(0xFF13261F),
                    border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12)),
                  ),
                  items: List.generate(114, (i) {
                    final s = i + 1;
                    return DropdownMenuItem(
                      value: s,
                      child: Text(
                          '$s. ${_surahLatin(s)} (${QuranMetadata.getSurahNameArabic(s)})'),
                    );
                  }),
                  onChanged: (v) {
                    if (v != null) {
                      setLocal(() {
                        tempS = v;
                        tempA = 1;
                      });
                    }
                  },
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<int>(
                  initialValue: tempA,
                  dropdownColor: const Color(0xFF13261F),
                  style: const TextStyle(color: Colors.white, fontSize: 13),
                  decoration: InputDecoration(
                    labelText: 'Ayat',
                    labelStyle: const TextStyle(color: Color(0xFF94A3B8)),
                    filled: true,
                    fillColor: const Color(0xFF13261F),
                    border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12)),
                  ),
                  items: List.generate(maxA, (i) => i + 1)
                      .map((a) =>
                          DropdownMenuItem(value: a, child: Text('Ayat $a')))
                      .toList(),
                  onChanged: (v) {
                    if (v != null) setLocal(() => tempA = v);
                  },
                ),
                const SizedBox(height: 14),
                FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFF10B981),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                  ),
                  onPressed: () {
                    setState(() {
                      _stopReplayToLive();
                      _surah = tempS;
                      _ayah = tempA;
                      _chunkIndex = 0;
                      _strokes.clear();
                      _redoStack.clear();
                      _preEraseSnapshot = null;
                      _imlaPeek = false;
                      _lastScore = null;
                      _lastFeedback = null;
                      _srsSyncNote = null;
                      _disposeDiffOverlay();
                      _resetZoom();
                    });
                    Navigator.pop(ctx);
                    _restoreWorkForCurrentAyah();
                    if (_mode == _KitabahMode.imla && _autoImlaDictation) {
                      unawaited(_playDictationPrompt());
                    }
                  },
                  child: Text(
                    _isId ? 'Mulai Menulis' : 'Start Writing',
                    style: const TextStyle(fontWeight: FontWeight.w900),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  double _extractNormalizedPressure(PointerEvent e) {
    if (!_pressureSensitive) return 1.0;
    final bool isStylus = e.kind == PointerDeviceKind.stylus ||
        e.kind == PointerDeviceKind.invertedStylus;
    if (!isStylus && e.pressureMax <= e.pressureMin) return 1.0;
    if (e.pressureMax > e.pressureMin) {
      final norm =
          ((e.pressure - e.pressureMin) / (e.pressureMax - e.pressureMin))
              .clamp(0.0, 1.0);
      if (isStylus || (norm > 0.01 && norm < 0.99)) {
        return (0.55 + norm * 0.85).clamp(0.55, 1.40);
      }
    }
    return 1.0;
  }

  void _eraseNearPaperPoint(Offset paperPt) {
    if (_strokes.isEmpty) return;
    final double radius = (_penWidth + 14.0) / math.max(1.0, _zoomScale);
    final double radiusSq = radius * radius;
    final int before = _strokes.length;
    _strokes.removeWhere((st) {
      for (final p in st.points) {
        if ((p - paperPt).distanceSquared <= radiusSq) {
          return true;
        }
      }
      return false;
    });
    if (_strokes.length != before) {
      _erasedInGesture = true;
      setState(() {
        _playbackTime = _strokes.isEmpty ? 0.0 : _totalDuration(_strokes);
        _lastScore = null;
        _lastFeedback = null;
        _srsSyncNote = null;
        _disposeDiffOverlay();
      });
    }
  }

  void _handlePointerDown(PointerDownEvent e) {
    _activePointers[e.pointer] = e.localPosition;
    if (_activePointers.length == 1) {
      final bool isStylus = e.kind == PointerDeviceKind.stylus ||
          e.kind == PointerDeviceKind.invertedStylus;
      if (_stylusOnlyMode && !isStylus) {
        _drawingPointerId = null;
        _pendingDownLocal = e.localPosition;
        _pinchStartPan = _panOffset;
        return;
      }
      _drawingPointerId = e.pointer;
      _pendingDownLocal = e.localPosition;
      _strokeCommitted = false;
      if (_eraserMode || e.kind == PointerDeviceKind.invertedStylus) {
        _preEraseSnapshot = List<_KitabahStroke>.from(_strokes);
        _erasedInGesture = false;
        _eraseNearPaperPoint(_toPaperCoords(e.localPosition));
        return;
      }
      if (isStylus) {
        _commitPendingStroke(
          e.localPosition,
          initialPressure: _extractNormalizedPressure(e),
        );
      }
    } else if (_activePointers.length == 2) {
      // Cancel uncommitted tap & enter 2-finger pinch zoom/pan
      _drawingPointerId = null;
      _pendingDownLocal = null;
      _strokeCommitted = false;
      _activeStroke = null;
      final pts = _activePointers.values.take(2).toList();
      _pinchStartDist = math.max(10.0, (pts[0] - pts[1]).distance);
      _pinchStartFocal = (pts[0] + pts[1]) / 2;
      _pinchStartScale = _zoomScale;
      _pinchStartPan = _panOffset;
    }
  }

  void _commitPendingStroke(
    Offset initialLocal, {
    double initialPressure = 1.0,
  }) {
    if (_strokeCommitted) return;
    _strokeCommitted = true;
    if (_isPlaying || _isReplayActive) {
      _stopReplayToLive();
    }
    _strokeStartWall = DateTime.now();
    _strokeBaseTime =
        _strokes.isEmpty ? 0.0 : _strokes.last.endTime + 0.28;
    final st = _KitabahStroke(
      points: [_toPaperCoords(initialLocal)],
      timestamps: [_strokeBaseTime],
      pressures: [initialPressure],
      color: _penColor,
      width: _penWidth,
      nibStyle: _nibStyle,
    );
    setState(() {
      _activeStroke = st;
      _strokes.add(st);
      _redoStack.clear();
      _preEraseSnapshot = null;
      _playbackTime = _strokeBaseTime;
      _lastScore = null;
      _lastFeedback = null;
      _srsSyncNote = null;
      _disposeDiffOverlay();
    });
  }

  void _handlePointerMove(PointerMoveEvent e) {
    if (!_activePointers.containsKey(e.pointer)) return;
    _activePointers[e.pointer] = e.localPosition;

    if (_activePointers.length >= 2) {
      final pts = _activePointers.values.take(2).toList();
      final double dist = math.max(10.0, (pts[0] - pts[1]).distance);
      final Offset focal = (pts[0] + pts[1]) / 2;
      final double nextScale =
          (_pinchStartScale * (dist / _pinchStartDist)).clamp(1.0, 3.0);
      final Offset focalPaper =
          (_pinchStartFocal - _pinchStartPan) / _pinchStartScale;
      final Offset rawPan = focal - focalPaper * nextScale;
      setState(() {
        _zoomScale = nextScale;
        _panOffset = _clampPan(rawPan, nextScale, _lastCanvasSize);
      });
      return;
    }

    if (_activePointers.length == 1) {
      final bool isStylus = e.kind == PointerDeviceKind.stylus ||
          e.kind == PointerDeviceKind.invertedStylus;
      if (_stylusOnlyMode && !isStylus) {
        if (_pendingDownLocal != null) {
          final delta = e.localPosition - _pendingDownLocal!;
          setState(() {
            _panOffset =
                _clampPan(_pinchStartPan + delta, _zoomScale, _lastCanvasSize);
          });
        }
        return;
      }

      if (_drawingPointerId == e.pointer) {
        if (_eraserMode || e.kind == PointerDeviceKind.invertedStylus) {
          _eraseNearPaperPoint(_toPaperCoords(e.localPosition));
          return;
        }
        final double pressure = _extractNormalizedPressure(e);
        if (!_strokeCommitted) {
          if (_pendingDownLocal != null &&
              (e.localPosition - _pendingDownLocal!).distance >= 3.5) {
            _commitPendingStroke(
              _pendingDownLocal!,
              initialPressure: pressure,
            );
          } else {
            return;
          }
        }
        if (_activeStroke == null) return;
        final double dt = _strokeStartWall == null
            ? 0.0
            : DateTime.now().difference(_strokeStartWall!).inMicroseconds /
                1e6;
        final double t = _strokeBaseTime + dt;
        final Offset paperPt = _toPaperCoords(e.localPosition);
        double effectivePressure = pressure;
        if (_autoTaper && _activeStroke!.points.isNotEmpty) {
          final Offset prevPt = _activeStroke!.points.last;
          final double prevT = _activeStroke!.timestamps.last;
          final double stepDt = math.max(0.004, t - prevT);
          final double speed = (paperPt - prevPt).distance / stepDt;
          // Slower strokes get slightly fuller ink; faster strokes taper thinner
          final double velFactor =
              (1.16 - (speed / 1200.0).clamp(0.0, 0.56)).clamp(0.58, 1.16);
          final double prevP = _activeStroke!.pressures.last;
          effectivePressure =
              (prevP * 0.45 + (pressure * velFactor) * 0.55).clamp(0.45, 1.45);
        }
        setState(() {
          _activeStroke!.points.add(paperPt);
          _activeStroke!.timestamps.add(t);
          _activeStroke!.pressures.add(effectivePressure);
          _playbackTime = t;
        });
      }
    }
  }

  void _handlePointerUpOrCancel(PointerEvent e, {required bool isCancel}) {
    _activePointers.remove(e.pointer);
    if (_drawingPointerId == e.pointer) {
      if (_eraserMode || e.kind == PointerDeviceKind.invertedStylus) {
        if (_erasedInGesture) {
          unawaited(_autoSaveCurrentWork());
        }
        _erasedInGesture = false;
        _drawingPointerId = null;
        _pendingDownLocal = null;
        return;
      }
      if (!isCancel && !_strokeCommitted && _pendingDownLocal != null) {
        // Intentional tap creates a crisp nuqta dot
        _commitPendingStroke(
          _pendingDownLocal!,
          initialPressure: _extractNormalizedPressure(e),
        );
      }
      if (_activeStroke != null) {
        if (_activeStroke!.points.length == 1) {
          _activeStroke!.timestamps[0] = _strokeBaseTime + 0.08;
        } else if (_autoTaper && _activeStroke!.pressures.length >= 4) {
          // Gentle calligraphic entry & exit taper
          final prs = _activeStroke!.pressures;
          prs[0] = (prs[0] * 0.62).clamp(0.45, 1.45);
          prs[1] = (prs[1] * 0.82).clamp(0.45, 1.45);
          prs[prs.length - 1] =
              (prs[prs.length - 1] * 0.56).clamp(0.45, 1.45);
          prs[prs.length - 2] =
              (prs[prs.length - 2] * 0.78).clamp(0.45, 1.45);
        }
        if (_magicReveal && _mode == _KitabahMode.tracing) {
          HapticFeedback.lightImpact();
        }
        if (_kidsMode) {
          unawaited(
            HafizCelebrationSound.instance.playWordPop(
              comboIndex: _strokes.length,
            ),
          );
        }
        unawaited(_autoSaveCurrentWork());
      }
      _drawingPointerId = null;
      _pendingDownLocal = null;
      _strokeCommitted = false;
      _activeStroke = null;
      _strokeStartWall = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final bool isDarkPaper = _paper == _PaperTheme.dark;
    final Color bgColor = switch (_paper) {
      _PaperTheme.white => const Color(0xFFFFFFFF),
      _PaperTheme.parchment => const Color(0xFFFDF7E7),
      _PaperTheme.dark => const Color(0xFF07130F),
    };
    final Color uiBg = isDarkPaper
        ? const Color(0xFF0E1F19)
        : (_paper == _PaperTheme.parchment
            ? const Color(0xFFF3E9CE)
            : const Color(0xFFF1F5F9));
    final Color uiFg = isDarkPaper ? Colors.white : const Color(0xFF0F172A);
    final double ghostOp = _effectiveGhostOpacity;

    final String ghostLabel = _mode == _KitabahMode.imla
        ? (_imlaPeek
            ? (_isId ? 'Sembunyi' : 'Hide')
            : (_isId ? 'Intip' : 'Peek'))
        : (_tracingGhostOpacity <= 0.0
            ? (_isId ? 'Kosong' : 'Blank')
            : '${(_tracingGhostOpacity * 100).round()}%');

    final String arabicText = _displayArabicText;
    final int totalChunks = _totalChunks;
    final String chunkLabel = switch (_chunkMode) {
      _TextChunkMode.ayah => _isId ? 'Ayat' : 'Ayah',
      _TextChunkMode.phrase => _isId ? 'Penggalan' : 'Phrase',
      _TextChunkMode.word => _isId ? 'Kata' : 'Word',
    };
    final String fadingLabel = switch (_fadingLevel) {
      _FadingLevel.full => _isId ? 'Penuh' : 'Full',
      _FadingLevel.firstLetters => _isId ? 'Awal' : 'Clue',
      _FadingLevel.cloze => _isId ? 'Acak' : 'Cloze',
      _FadingLevel.blank => _isId ? 'Buta' : 'Blind',
    };

    final mqSize = MediaQuery.sizeOf(context);
    final bool naturalLandscape = mqSize.width > mqSize.height;
    final bool isLandscape = naturalLandscape || _forceRotatedLandscape;
    final bool kidsUi = _kidsMode && !isLandscape && !_cinemaMode;
    final bool canvasDarkPaper = kidsUi ? false : isDarkPaper;
    final Color canvasGhostColor = canvasDarkPaper
        ? Colors.white.withValues(alpha: ghostOp)
        : const Color(0xFF0F172A).withValues(alpha: ghostOp);

    final String kidsGameModeLabel = switch (_mode) {
      _KitabahMode.tracing =>
        _isId ? 'Mode: Tracing Game' : 'Mode: Tracing Game',
      _KitabahMode.imla =>
        _isId ? "Mode: Imla' Game" : "Mode: Imla' Game",
      _KitabahMode.lauh =>
        _isId ? 'Mode: Lauh Game' : 'Mode: Lauh Game',
      _KitabahMode.hijaiyah =>
        _isId ? 'Mode: Hijaiyah Game' : 'Mode: Hijaiyah Game',
    };

    final Widget studioBody = Column(
      children: [
        if (!_cinemaMode && kidsUi) ...[
          KitabahKidsTopBar(
            surahLabel: '${_surahLatin(_surah)} $_surah:$_ayah',
            coins: _kidsProfile.coins,
            isPlaying: _isPlaying,
            isExporting: _exporting,
            isId: _isId,
            onBack: () => Navigator.of(context).pop(),
            onPickSurah: _showSurahAyahPicker,
            onTapCrown: () => unawaited(_showKidsTrophySheet()),
            onTapAudio: _playDictationPrompt,
            onTapPrint: _showExportSheet,
            onTapPlayPause: _togglePlayPause,
          ),
          KitabahKidsStatsBar(
            profile: _kidsProfile,
            gameModeLabel: kidsGameModeLabel,
            isId: _isId,
            onTapStats: () => unawaited(_showKidsTrophySheet()),
            onTapSwitchMode: () => unawaited(_showKidsTrophySheet()),
          ),
          KitabahKidsModeTabs(
            activeIndex: _mode.index,
            onSelect: (idx) => _switchMode(_KitabahMode.values[idx]),
          ),
          if (_mode == _KitabahMode.hijaiyah)
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 0, 10, 5),
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: const Color(0xFF10B981).withValues(alpha: 0.35),
                  ),
                ),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: const Color(0xFFD5F7EC),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        '${_hijaiyahIndex + 1}/28 ${_currentHijaiyah.name} (${_currentHijaiyah.isolated})',
                        style: const TextStyle(
                          color: Color(0xFF059669),
                          fontSize: 11.5,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _currentHijaiyah.tip(_isId),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: KitabahKidsTheme.inkMuted,
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          KitabahKidsQuickChips(
            hintActive: _mode == _KitabahMode.imla
                ? _imlaPeek
                : _tracingGhostOpacity > 0.30,
            zoomActive: _zoomScale > 1.05,
            guidesActive: _showKhatGuides,
            activeInkColor: _penColor,
            isId: _isId,
            onTapHint: _cycleGhostOpacity,
            onTapZoom: _cycleKidsZoom,
            onTapGuides: () =>
                setState(() => _showKhatGuides = !_showKhatGuides),
            onTapColor: () => unawaited(_showKidsColorSheet()),
          ),
        ] else if (!_cinemaMode) ...[
          _buildTopBar(
            isLandscape: isLandscape,
            isDarkPaper: isDarkPaper,
            uiBg: uiBg,
            uiFg: uiFg,
            chunkLabel: chunkLabel,
            totalChunks: totalChunks,
            ghostLabel: ghostLabel,
            fadingLabel: fadingLabel,
          ),
          if (!isLandscape) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 2, 10, 4),
              child: Container(
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(
                  color: uiBg,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: isDarkPaper
                        ? Colors.white.withValues(alpha: 0.08)
                        : Colors.black.withValues(alpha: 0.06),
                  ),
                ),
                child: Row(
                  children: [
                    _modeTab(
                      mode: _KitabahMode.tracing,
                      label: '1. Tracing',
                      icon: Icons.draw_rounded,
                      uiFg: uiFg,
                    ),
                    _modeTab(
                      mode: _KitabahMode.imla,
                      label: "2. Imla'",
                      icon: Icons.hearing_rounded,
                      uiFg: uiFg,
                    ),
                    _modeTab(
                      mode: _KitabahMode.lauh,
                      label: '3. Lauh',
                      icon: Icons.dashboard_customize_rounded,
                      uiFg: uiFg,
                    ),
                    _modeTab(
                      mode: _KitabahMode.hijaiyah,
                      label: '4. Hijaiyah',
                      icon: Icons.abc_rounded,
                      uiFg: uiFg,
                    ),
                  ],
                ),
              ),
            ),
            // Active Multi-Ayah Imla' Exam progress banner
            if (_examActive)
              Padding(
                padding: const EdgeInsets.fromLTRB(10, 0, 10, 4),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: AppFlavorConfig.current.primaryColor
                        .withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: AppFlavorConfig.current.primaryColor
                          .withValues(alpha: 0.45),
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.school_rounded,
                        size: 16,
                        color: AppFlavorConfig.current.primaryColor,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          _isId
                              ? "Ujian Imla' ${_ayah - _examStartAyah + 1}/$_examTargetCount • QS $_surah:$_ayah"
                              : "Imla' Exam ${_ayah - _examStartAyah + 1}/$_examTargetCount • QS $_surah:$_ayah",
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: uiFg,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: AppFlavorConfig.current.primaryColor,
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 4),
                          minimumSize: const Size(0, 28),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(999),
                          ),
                        ),
                        onPressed: () => unawaited(_advanceOrFinishExam()),
                        child: Text(
                          _ayah < _examStartAyah + _examTargetCount - 1
                              ? (_isId ? 'Ayat Berikutnya' : 'Next Ayah')
                              : (_isId ? 'Selesai & Rapor' : 'Finish & Report'),
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            // Hijaiyah Stroke-Order & Connected-Forms strip
            if (_mode == _KitabahMode.hijaiyah)
              Padding(
                padding: const EdgeInsets.fromLTRB(10, 0, 10, 4),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: uiBg,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: const Color(0xFF10B981).withValues(alpha: 0.30),
                    ),
                  ),
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: const Color(0xFF10B981).withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          '${_hijaiyahIndex + 1}/28 ${_currentHijaiyah.name} (${_currentHijaiyah.isolated})',
                          style: const TextStyle(
                            color: Color(0xFF10B981),
                            fontSize: 11.5,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          _currentHijaiyah.tip(_isId),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: uiFg.withValues(alpha: 0.8),
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      _topMiniChip(
                        label: _hijaiyahShowForms
                            ? (_isId ? 'Tunggal' : 'Single')
                            : (_isId ? 'Sambung' : 'Forms'),
                        icon: Icons.link_rounded,
                        bg: _hijaiyahShowForms
                            ? const Color(0xFF10B981).withValues(alpha: 0.18)
                            : Colors.transparent,
                        fg: _hijaiyahShowForms
                            ? const Color(0xFF10B981)
                            : uiFg,
                        onTap: () => setState(
                          () => _hijaiyahShowForms = !_hijaiyahShowForms,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            // Scrollable quick customization strip (Mode Kids, Ghost, Khat, A-/A+, Chunk, Fading, Tajwid, Reveal, Guides, Stylus, Qalam)
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 0, 10, 4),
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    _topMiniChip(
                      label: _isId ? 'Mode Kids' : 'Kids Mode',
                      icon: Icons.sports_esports_rounded,
                      bg: const Color(0xFFFEF3C7),
                      fg: const Color(0xFFB45309),
                      onTap: () => unawaited(_setKidsMode(true)),
                    ),
                    const SizedBox(width: 4),
                    if (_mode != _KitabahMode.lauh) ...[
                      _topMiniChip(
                        label: ghostLabel,
                        icon: _mode == _KitabahMode.imla
                            ? (_imlaPeek
                                ? Icons.visibility_off_rounded
                                : Icons.visibility_rounded)
                            : Icons.opacity_rounded,
                        bg: uiBg,
                        fg: uiFg,
                        onTap: _cycleGhostOpacity,
                      ),
                      const SizedBox(width: 4),
                      _topMiniChip(
                        label: _khatStyle.shortLabel,
                        icon: Icons.auto_awesome_rounded,
                        bg: uiBg,
                        fg: uiFg,
                        onTap: _showKhatPicker,
                      ),
                      const SizedBox(width: 4),
                      _topMiniChip(
                        label: 'A-',
                        icon: Icons.zoom_out_rounded,
                        bg: uiBg,
                        fg: uiFg,
                        onTap: () => _adjustFontScale(-0.15),
                      ),
                      const SizedBox(width: 4),
                      _topMiniChip(
                        label: 'A+',
                        icon: Icons.zoom_in_rounded,
                        bg: uiBg,
                        fg: uiFg,
                        onTap: () => _adjustFontScale(0.15),
                      ),
                      const SizedBox(width: 4),
                    ],
                    if (_mode != _KitabahMode.lauh &&
                        _mode != _KitabahMode.hijaiyah) ...[
                      _topMiniChip(
                        label: chunkLabel,
                        icon: _chunkMode == _TextChunkMode.word
                            ? Icons.format_size_rounded
                            : (_chunkMode == _TextChunkMode.phrase
                                ? Icons.view_column_rounded
                                : Icons.subject_rounded),
                        bg: uiBg,
                        fg: uiFg,
                        onTap: _cycleChunkMode,
                      ),
                      const SizedBox(width: 4),
                      _topMiniChip(
                        label: fadingLabel,
                        icon: Icons.layers_outlined,
                        bg: _fadingLevel != _FadingLevel.full
                            ? const Color(0xFFD4A017).withValues(alpha: 0.18)
                            : uiBg,
                        fg: _fadingLevel != _FadingLevel.full
                            ? const Color(0xFFD4A017)
                            : uiFg,
                        onTap: _cycleFadingLevel,
                      ),
                      const SizedBox(width: 4),
                    ],
                    if (_mode == _KitabahMode.tracing) ...[
                      _topMiniChip(
                        label: 'Tajwid',
                        icon: Icons.color_lens_rounded,
                        bg: _tajweedGuideColors
                            ? const Color(0xFFEC4899).withValues(alpha: 0.18)
                            : uiBg,
                        fg: _tajweedGuideColors
                            ? const Color(0xFFDB2777)
                            : uiFg,
                        onTap: () => setState(
                          () => _tajweedGuideColors = !_tajweedGuideColors,
                        ),
                      ),
                      const SizedBox(width: 4),
                      _topMiniChip(
                        label: 'Reveal',
                        icon: Icons.auto_fix_high_rounded,
                        bg: _magicReveal
                            ? const Color(0xFFD4A017).withValues(alpha: 0.20)
                            : uiBg,
                        fg: _magicReveal ? const Color(0xFFD97706) : uiFg,
                        onTap: () =>
                            setState(() => _magicReveal = !_magicReveal),
                      ),
                      const SizedBox(width: 4),
                    ],
                    if (_mode == _KitabahMode.imla) ...[
                      _topMiniChip(
                        label: _isId ? "Auto Imla'" : "Auto Dictate",
                        icon: Icons.record_voice_over_rounded,
                        bg: _autoImlaDictation
                            ? const Color(0xFF10B981).withValues(alpha: 0.18)
                            : uiBg,
                        fg: _autoImlaDictation ? const Color(0xFF10B981) : uiFg,
                        onTap: () => setState(
                            () => _autoImlaDictation = !_autoImlaDictation),
                      ),
                      const SizedBox(width: 4),
                    ],
                    _topMiniChip(
                      label: _isId ? 'Garis' : 'Guides',
                      icon: Icons.straighten_rounded,
                      bg: _showKhatGuides
                          ? const Color(0xFF10B981).withValues(alpha: 0.14)
                          : uiBg,
                      fg: _showKhatGuides ? const Color(0xFF10B981) : uiFg,
                      onTap: () =>
                          setState(() => _showKhatGuides = !_showKhatGuides),
                    ),
                    const SizedBox(width: 4),
                    _topMiniChip(
                      label: _stylusOnlyMode ? 'Stylus' : (_isId ? 'Jari' : 'Touch'),
                      icon: _stylusOnlyMode
                          ? Icons.create_rounded
                          : Icons.touch_app_rounded,
                      bg: _stylusOnlyMode
                          ? const Color(0xFF3B82F6).withValues(alpha: 0.18)
                          : uiBg,
                      fg: _stylusOnlyMode ? const Color(0xFF2563EB) : uiFg,
                      onTap: () =>
                          setState(() => _stylusOnlyMode = !_stylusOnlyMode),
                    ),
                    const SizedBox(width: 4),
                    _topMiniChip(
                      label: _nibStyle == _PenNibStyle.qalam
                          ? 'Qalam'
                          : (_isId ? 'Bulat' : 'Round'),
                      icon: _nibStyle == _PenNibStyle.qalam
                          ? Icons.brush_rounded
                          : Icons.edit_rounded,
                      bg: _nibStyle == _PenNibStyle.qalam
                          ? const Color(0xFF10B981).withValues(alpha: 0.16)
                          : uiBg,
                      fg: _nibStyle == _PenNibStyle.qalam
                          ? const Color(0xFF10B981)
                          : uiFg,
                      onTap: () {
                        HapticFeedback.selectionClick();
                        setState(() {
                          _eraserMode = false;
                          _nibStyle = _nibStyle == _PenNibStyle.qalam
                              ? _PenNibStyle.round
                              : _PenNibStyle.qalam;
                        });
                      },
                    ),
                  ],
                ),
              ),
            ),
            // Compact Tajwid Legend strip when Tajwid Guide Colors is enabled
            if (_tajweedGuideColors && _mode == _KitabahMode.tracing)
              Builder(
                builder: (_) {
                  final rules =
                      KitabahPedagogyHelper.detectRulesInText(arabicText);
                  if (rules.isEmpty) return const SizedBox.shrink();
                  return Padding(
                    padding: const EdgeInsets.fromLTRB(10, 0, 10, 4),
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          for (final r in rules) ...[
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 8, vertical: 3),
                              decoration: BoxDecoration(
                                color: Color(r.badgeColorValue)
                                    .withValues(alpha: 0.16),
                                borderRadius: BorderRadius.circular(999),
                                border: Border.all(
                                  color: Color(r.badgeColorValue)
                                      .withValues(alpha: 0.45),
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Container(
                                    width: 7,
                                    height: 7,
                                    decoration: BoxDecoration(
                                      color: Color(r.badgeColorValue),
                                      shape: BoxShape.circle,
                                    ),
                                  ),
                                  const SizedBox(width: 5),
                                  Text(
                                    r.nameId,
                                    style: TextStyle(
                                      color: Color(r.badgeColorValue),
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 5),
                          ],
                        ],
                      ),
                    ),
                  );
                },
              ),
          ],
        ],

        // ── HUGE Full-Screen Writing Paper Canvas ──
        Expanded(
          child: Padding(
            padding: EdgeInsets.fromLTRB(
                isLandscape ? 8 : 10, _cinemaMode ? 8 : 0, isLandscape ? 8 : 10, 3),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final size = Size(constraints.maxWidth, constraints.maxHeight);
                _lastCanvasSize = size;
                final fontSize = _computeFontSize(size, arabicText);

                final List<_KitabahStroke> strokesToPaint = _strokes.isNotEmpty
                    ? _strokes
                    : (_isReplayActive ? _buildDemoStrokes(size) : const []);

                final double? replayCutoff =
                    _isReplayActive ? _playbackTime : null;

                final Widget interactiveCanvas = Listener(
                  behavior: HitTestBehavior.opaque,
                  onPointerDown: _handlePointerDown,
                  onPointerMove: _handlePointerMove,
                  onPointerUp: (e) =>
                      _handlePointerUpOrCancel(e, isCancel: false),
                  onPointerCancel: (e) =>
                      _handlePointerUpOrCancel(e, isCancel: true),
                  child: CustomPaint(
                    size: size,
                    painter: _KitabahPaperPainter(
                      arabicText: arabicText,
                      fontFamily: _khatStyle.fontFamily,
                      lineHeight:
                          _khatStyle == _KhatStyle.ruqaa ? 1.85 : 1.72,
                      fontSize: fontSize,
                      ghostColor: canvasGhostColor,
                      ghostOpacity: ghostOp,
                      tajweedGuideColors: _tajweedGuideColors &&
                          _mode == _KitabahMode.tracing,
                      hijaiyahArrows: (_mode == _KitabahMode.hijaiyah &&
                              !_hijaiyahShowForms)
                          ? _currentHijaiyah.arrows
                          : const [],
                      isDarkPaper: canvasDarkPaper,
                      isLauhMode:
                          !kidsUi && (_mode == _KitabahMode.lauh || _cinemaMode),
                      showKhatGuides: _showKhatGuides,
                      magicReveal: _magicReveal &&
                          (_mode == _KitabahMode.tracing ||
                              _mode == _KitabahMode.hijaiyah),
                      zoomScale: _zoomScale,
                      panOffset: _panOffset,
                      diffOverlayImage: _diffOverlayImage,
                      strokes: strokesToPaint,
                      replayTime: replayCutoff,
                    ),
                  ),
                );

                return Stack(
                  children: [
                    Positioned.fill(
                      child: kidsUi
                          ? KitabahKidsParchmentFrame(
                              lastScore: _lastScore,
                              lastEarnedPoints: _lastScore != null
                                  ? _lastKidsEarnedPoints
                                  : null,
                              isId: _isId,
                              child: SizedBox.expand(
                                key: _canvasKey,
                                child: interactiveCanvas,
                              ),
                            )
                          : Container(
                              key: _canvasKey,
                              decoration: BoxDecoration(
                                color: bgColor,
                                borderRadius: BorderRadius.circular(20),
                                border: Border.all(
                                  color: _mode == _KitabahMode.lauh ||
                                          _cinemaMode
                                      ? const Color(0xFFD4A017)
                                          .withValues(alpha: 0.55)
                                      : (isDarkPaper
                                          ? Colors.white.withValues(alpha: 0.10)
                                          : Colors.black
                                              .withValues(alpha: 0.08)),
                                  width:
                                      _mode == _KitabahMode.lauh || _cinemaMode
                                          ? 2.0
                                          : 1.0,
                                ),
                              ),
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(20),
                                child: interactiveCanvas,
                              ),
                            ),
                    ),

                    // Cinema Time-Lapse header & exit pill
                    if (_cinemaMode)
                      Positioned(
                        top: 12,
                        left: 14,
                        right: 14,
                        child: Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 12, vertical: 6),
                              decoration: BoxDecoration(
                                color: Colors.black.withValues(alpha: 0.65),
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Text(
                                '${_surahLatin(_surah)} $_surah:$_ayah • ${_khatStyle.shortLabel}',
                                style: const TextStyle(
                                  color: Color(0xFFFDE68A),
                                  fontSize: 12,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                            const Spacer(),
                            FilledButton.icon(
                              style: FilledButton.styleFrom(
                                backgroundColor: Colors.black.withValues(alpha: 0.7),
                                foregroundColor: Colors.white,
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 12, vertical: 6),
                                minimumSize: const Size(0, 32),
                              ),
                              onPressed: () {
                                _pausePlayback();
                                unawaited(_finishTimeLapseWebRecording());
                                setState(() => _cinemaMode = false);
                              },
                              icon: const Icon(Icons.close_rounded, size: 16),
                              label: Text(_isId ? 'Selesai' : 'Exit'),
                            ),
                          ],
                        ),
                      ),

                    // Floating Zoom Reset Pill
                    if (!_cinemaMode &&
                        (_zoomScale > 1.03 || _panOffset.distance > 4.0))
                      Positioned(
                        top: 10,
                        right: 12,
                        child: InkWell(
                          borderRadius: BorderRadius.circular(999),
                          onTap: () => setState(_resetZoom),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 5),
                            decoration: BoxDecoration(
                              color: const Color(0xFF065F46).withValues(alpha: 0.9),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              '${_zoomScale.toStringAsFixed(1)}x • Reset',
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 11,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ),
                      ),

                    // Imla' Guru Dictation quick pill or subtle Mode Hint when empty
                    if (!_cinemaMode &&
                        _strokes.isEmpty &&
                        !_isReplayActive)
                      Positioned(
                        bottom: 10,
                        left: 16,
                        right: 16,
                        child: Center(
                          child: _mode == _KitabahMode.imla
                              ? FilledButton.icon(
                                  style: FilledButton.styleFrom(
                                    backgroundColor: const Color(0xFF10B981),
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 14, vertical: 7),
                                    minimumSize: const Size(0, 34),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(999),
                                    ),
                                  ),
                                  onPressed: _playDictationPrompt,
                                  icon: const Icon(Icons.hearing_rounded,
                                      size: 16),
                                  label: Text(
                                    _isId
                                        ? "Putar Suara Guru Imla' ($chunkLabel)"
                                        : "Listen to Imla' ($chunkLabel)",
                                    style: const TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                )
                              : IgnorePointer(
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 12, vertical: 5),
                                    decoration: BoxDecoration(
                                      color: uiBg.withValues(alpha: 0.90),
                                      borderRadius: BorderRadius.circular(999),
                                    ),
                                    child: Text(
                                      _mode == _KitabahMode.tracing
                                          ? (_isId
                                              ? 'Tulis dengan pena Qalam (2 jari untuk zoom) atau tekan ▶ replay'
                                              : 'Trace with Qalam (pinch 2 fingers to zoom) or press ▶ replay')
                                          : _mode == _KitabahMode.hijaiyah
                                              ? (_isId
                                                  ? 'Ikuti panah bernomor 1→2 untuk urutan tarikan huruf ${_currentHijaiyah.name}'
                                                  : 'Follow numbered arrows 1→2 to trace ${_currentHijaiyah.name}')
                                              : (_isId
                                                  ? 'Papan Lauh: Tulis bebas atau tekan ▶ animasi goresan'
                                                  : 'Lauh Board: Write freely or press ▶ stroke replay'),
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        color: uiFg.withValues(alpha: 0.72),
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                ),
                        ),
                      ),

                    // Floating Score + Diff Legend + Hafiz SRS Sync Banner (Pro Mode)
                    if (!_cinemaMode && !kidsUi && _lastScore != null)
                      Positioned(
                        top: 10,
                        left: 16,
                        right: 16,
                        child: Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 14, vertical: 7),
                                decoration: BoxDecoration(
                                  color: (_lastScore! >= 62
                                          ? const Color(0xFF065F46)
                                          : const Color(0xFF92400E))
                                      .withValues(alpha: 0.94),
                                  borderRadius: BorderRadius.circular(999),
                                  boxShadow: [
                                    BoxShadow(
                                      color:
                                          Colors.black.withValues(alpha: 0.2),
                                      blurRadius: 10,
                                    ),
                                  ],
                                ),
                                child: Text(
                                  '${_lastScore!}% • ${_lastFeedback ?? ""}',
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                              if (_srsSyncNote != null) ...[
                                const SizedBox(height: 4),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 10, vertical: 3),
                                  decoration: BoxDecoration(
                                    color: Colors.black.withValues(alpha: 0.65),
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                  child: Text(
                                    _srsSyncNote!,
                                    style: const TextStyle(
                                      color: Color(0xFFFDE68A),
                                      fontSize: 10,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
        ),

        if (!_cinemaMode) ...[
          if (isLandscape)
            _buildLandscapeBottomStrip(
              isDarkPaper: isDarkPaper,
              uiBg: uiBg,
              uiFg: uiFg,
            )
          else if (kidsUi) ...[
            Builder(
              builder: (_) {
                final strokes = _playerStrokes(_lastCanvasSize);
                final double total = _totalDuration(strokes);
                final double current = _isReplayActive
                    ? _playbackTime.clamp(0.0, total)
                    : (_strokes.isEmpty ? 0.0 : total);
                final int strokeIdx = _currentStrokeIndex(strokes);
                final String speedLabel =
                    _playbackSpeed == _playbackSpeed.roundToDouble()
                        ? '${_playbackSpeed.toInt()}x'
                        : '${_playbackSpeed}x';
                return KitabahKidsStarPlayerBar(
                  usingDemo: _usingDemoStrokes,
                  strokeIdx: strokeIdx,
                  totalStrokes: strokes.length,
                  currentSec: current,
                  totalSec: total,
                  isPlaying: _isPlaying,
                  speedLabel: speedLabel,
                  earnedStars: _lastScore != null ? _lastKidsEarnedStars : 0,
                  isId: _isId,
                  onTogglePlay: _togglePlayPause,
                  onStepBack: () => _stepStroke(-1),
                  onStepForward: () => _stepStroke(1),
                  onSeek: (v) {
                    _pausePlayback();
                    _seekTo(v);
                  },
                  onCycleSpeed: _cyclePlaybackSpeed,
                );
              },
            ),
            KitabahKidsBottomDock(
              penWidth: _penWidth,
              penColor: _penColor,
              eraserMode: _eraserMode,
              canRedo: _redoStack.isNotEmpty,
              showCheckButton: _mode != _KitabahMode.lauh,
              checking: _checking,
              isId: _isId,
              onPrev: () => _stepPosition(-1),
              onNext: () => _stepPosition(1),
              onOpenPenSettings: _showPenSettingsSheet,
              onUndo: _undoStroke,
              onRedo: _redoStroke,
              onToggleEraser: () => setState(() => _eraserMode = !_eraserMode),
              onClear: _clearCanvas,
              onPickColor: () => unawaited(_showKidsColorSheet()),
              onCheck: _evaluateWriting,
            ),
          ] else ...[
            _buildPlayerBar(isDarkPaper: isDarkPaper, uiBg: uiBg, uiFg: uiFg),
            _buildInkDock(isDarkPaper: isDarkPaper, uiBg: uiBg, uiFg: uiFg),
          ],
        ],
      ],
    );

    final Widget wrappedBody = kidsUi
        ? Container(
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                colors: [
                  KitabahKidsTheme.bgTop,
                  KitabahKidsTheme.bgMid,
                  KitabahKidsTheme.bgBottom,
                ],
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
              ),
            ),
            child: SafeArea(child: studioBody),
          )
        : SafeArea(
            child: _forceRotatedLandscape
                ? RotatedBox(quarterTurns: 1, child: studioBody)
                : studioBody,
          );

    return Scaffold(
      backgroundColor: kidsUi ? KitabahKidsTheme.bgTop : bgColor,
      body: wrappedBody,
    );
  }

  Widget _buildTopBar({
    required bool isLandscape,
    required bool isDarkPaper,
    required Color uiBg,
    required Color uiFg,
    required String chunkLabel,
    required int totalChunks,
    required String ghostLabel,
    required String fadingLabel,
  }) {
    final surahButton = InkWell(
      borderRadius: BorderRadius.circular(999),
      onTap: _showSurahAyahPicker,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
        decoration: BoxDecoration(
          color: uiBg,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: const Color(0xFF10B981).withValues(alpha: 0.4),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Text(
                '${_surahLatin(_surah)} $_surah:$_ayah',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: uiFg,
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            if (_chunkMode != _TextChunkMode.ayah && totalChunks > 0)
              Text(
                ' (${_chunkIndex + 1}/$totalChunks)',
                style: const TextStyle(
                  color: Color(0xFF10B981),
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                ),
              ),
            const SizedBox(width: 2),
            Icon(Icons.keyboard_arrow_down_rounded, size: 15, color: uiFg),
          ],
        ),
      ),
    );

    return Padding(
      padding: EdgeInsets.fromLTRB(6, isLandscape ? 4 : 6, 6, 2),
      child: Row(
        children: [
          IconButton(
            visualDensity: VisualDensity.compact,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
            onPressed: () => Navigator.of(context).pop(),
            icon: Icon(Icons.arrow_back_rounded, size: 20, color: uiFg),
          ),
          if (isLandscape)
            surahButton
          else
            Expanded(
              child: Align(
                alignment: Alignment.centerLeft,
                child: surahButton,
              ),
            ),
          if (isLandscape) ...[
            const SizedBox(width: 6),
            Expanded(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(2),
                      decoration: BoxDecoration(
                        color: uiBg,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _compactLandscapeModePill(
                              _KitabahMode.tracing, '1.Tracing', uiFg),
                          _compactLandscapeModePill(
                              _KitabahMode.imla, "2.Imla'", uiFg),
                          _compactLandscapeModePill(
                              _KitabahMode.lauh, '3.Lauh', uiFg),
                          _compactLandscapeModePill(
                              _KitabahMode.hijaiyah, '4.Hijaiyah', uiFg),
                        ],
                      ),
                    ),
                    const SizedBox(width: 5),
                    if (_mode != _KitabahMode.lauh) ...[
                      _topMiniChip(
                        label: ghostLabel,
                        icon: _mode == _KitabahMode.imla
                            ? (_imlaPeek
                                ? Icons.visibility_off_rounded
                                : Icons.visibility_rounded)
                            : Icons.opacity_rounded,
                        bg: uiBg,
                        fg: uiFg,
                        onTap: _cycleGhostOpacity,
                      ),
                      const SizedBox(width: 4),
                      _topMiniChip(
                        label: _khatStyle.shortLabel,
                        icon: Icons.auto_awesome_rounded,
                        bg: uiBg,
                        fg: uiFg,
                        onTap: _showKhatPicker,
                      ),
                      const SizedBox(width: 4),
                      _topMiniChip(
                        label: 'A-',
                        icon: Icons.zoom_out_rounded,
                        bg: uiBg,
                        fg: uiFg,
                        onTap: () => _adjustFontScale(-0.15),
                      ),
                      const SizedBox(width: 3),
                      _topMiniChip(
                        label: 'A+',
                        icon: Icons.zoom_in_rounded,
                        bg: uiBg,
                        fg: uiFg,
                        onTap: () => _adjustFontScale(0.15),
                      ),
                      const SizedBox(width: 4),
                      if (_mode != _KitabahMode.hijaiyah) ...[
                        _topMiniChip(
                          label: chunkLabel,
                          icon: Icons.subject_rounded,
                          bg: uiBg,
                          fg: uiFg,
                          onTap: _cycleChunkMode,
                        ),
                        const SizedBox(width: 4),
                        _topMiniChip(
                          label: fadingLabel,
                          icon: Icons.layers_outlined,
                          bg: uiBg,
                          fg: uiFg,
                          onTap: _cycleFadingLevel,
                        ),
                        const SizedBox(width: 4),
                      ],
                    ],
                    if (_mode == _KitabahMode.tracing) ...[
                      _topMiniChip(
                        label: 'Tajwid',
                        icon: Icons.color_lens_rounded,
                        bg: _tajweedGuideColors
                            ? const Color(0xFFEC4899).withValues(alpha: 0.18)
                            : uiBg,
                        fg: _tajweedGuideColors
                            ? const Color(0xFFDB2777)
                            : uiFg,
                        onTap: () => setState(
                          () => _tajweedGuideColors = !_tajweedGuideColors,
                        ),
                      ),
                      const SizedBox(width: 4),
                      _topMiniChip(
                        label: 'Reveal',
                        icon: Icons.auto_fix_high_rounded,
                        bg: _magicReveal
                            ? const Color(0xFFD4A017).withValues(alpha: 0.2)
                            : uiBg,
                        fg: _magicReveal ? const Color(0xFFD97706) : uiFg,
                        onTap: () =>
                            setState(() => _magicReveal = !_magicReveal),
                      ),
                      const SizedBox(width: 4),
                    ],
                    _topMiniChip(
                      label: _stylusOnlyMode ? 'Stylus' : 'Touch',
                      icon: _stylusOnlyMode
                          ? Icons.create_rounded
                          : Icons.touch_app_rounded,
                      bg: _stylusOnlyMode
                          ? const Color(0xFF3B82F6).withValues(alpha: 0.18)
                          : uiBg,
                      fg: _stylusOnlyMode ? const Color(0xFF2563EB) : uiFg,
                      onTap: () =>
                          setState(() => _stylusOnlyMode = !_stylusOnlyMode),
                    ),
                    const SizedBox(width: 4),
                  ],
                ),
              ),
            ),
          ],
          // Kitabah Gallery, Mushaf Progress Map & Multi-Ayah Exam
          IconButton(
            visualDensity: VisualDensity.compact,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
            tooltip: _isId
                ? "Buku Kitabah, Mushaf & Ujian Imla'"
                : "Kitabah Book, Mushaf & Exam",
            onPressed: _showPortfolioAndExamSheet,
            icon: Icon(
              Icons.menu_book_rounded,
              size: 19,
              color: _examActive
                  ? AppFlavorConfig.current.primaryColor
                  : uiFg,
            ),
          ),
          // Print A4 / PDF & Export Poster / Time-Lapse
          IconButton(
            visualDensity: VisualDensity.compact,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
            tooltip: _isId ? 'Cetak A4 & Ekspor Karya' : 'Print A4 & Export',
            onPressed: _exporting ? null : _showExportSheet,
            icon: _exporting
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Icon(Icons.print_rounded, size: 19, color: uiFg),
          ),
          // Rotate / Landscape Canvas button
          IconButton(
            visualDensity: VisualDensity.compact,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
            tooltip: _isId ? 'Mode Landscape / Putar' : 'Landscape / Rotate',
            onPressed: () => _toggleLandscapeRotation(isLandscape),
            icon: Icon(
              _forceRotatedLandscape
                  ? Icons.screen_lock_portrait_rounded
                  : Icons.screen_rotation_rounded,
              size: 19,
              color: _forceRotatedLandscape ? const Color(0xFF10B981) : uiFg,
            ),
          ),
          // Paper theme cycle
          IconButton(
            visualDensity: VisualDensity.compact,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
            tooltip: _isId ? 'Warna Kertas' : 'Paper Theme',
            onPressed: _cyclePaperTheme,
            icon: Icon(
              isDarkPaper ? Icons.light_mode_rounded : Icons.palette_outlined,
              size: 19,
              color: uiFg,
            ),
          ),
          // Play Qori audio
          IconButton(
            visualDensity: VisualDensity.compact,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
            tooltip: _isId ? 'Putar Suara Qori' : 'Play Qori Audio',
            onPressed: _playDictationPrompt,
            icon: const Icon(Icons.volume_up_rounded,
                size: 20, color: Color(0xFF10B981)),
          ),
        ],
      ),
    );
  }

  Widget _compactLandscapeModePill(
      _KitabahMode mode, String label, Color uiFg) {
    final bool selected = _mode == mode;
    return GestureDetector(
      onTap: () => _switchMode(mode),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: selected ? const Color(0xFF10B981) : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: selected ? Colors.white : uiFg.withValues(alpha: 0.78),
            fontSize: 10.5,
            fontWeight: selected ? FontWeight.w900 : FontWeight.w700,
          ),
        ),
      ),
    );
  }

  Widget _buildLandscapeBottomStrip({
    required bool isDarkPaper,
    required Color uiBg,
    required Color uiFg,
  }) {
    final strokes = _playerStrokes(_lastCanvasSize);
    final double total = _totalDuration(strokes);
    final double current = _isReplayActive
        ? _playbackTime.clamp(0.0, total)
        : (_strokes.isEmpty ? 0.0 : total);
    final String speedLabel = _playbackSpeed == _playbackSpeed.roundToDouble()
        ? '${_playbackSpeed.toInt()}x'
        : '${_playbackSpeed}x';

    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 2, 8, 6),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: uiBg,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Row(
          children: [
            InkWell(
              borderRadius: BorderRadius.circular(999),
              onTap: _togglePlayPause,
              child: Container(
                width: 30,
                height: 30,
                decoration: const BoxDecoration(
                  color: Color(0xFF10B981),
                  shape: BoxShape.circle,
                ),
                alignment: Alignment.center,
                child: Icon(
                  _isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
                  color: Colors.white,
                  size: 18,
                ),
              ),
            ),
            IconButton(
              visualDensity: VisualDensity.compact,
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(minWidth: 26, minHeight: 26),
              onPressed: () => _stepStroke(-1),
              icon: Icon(Icons.skip_previous_rounded, size: 18, color: uiFg),
            ),
            IconButton(
              visualDensity: VisualDensity.compact,
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(minWidth: 26, minHeight: 26),
              onPressed: () => _stepStroke(1),
              icon: Icon(Icons.skip_next_rounded, size: 18, color: uiFg),
            ),
            Expanded(
              child: SliderTheme(
                data: SliderTheme.of(context).copyWith(
                  trackHeight: 3,
                  thumbShape:
                      const RoundSliderThumbShape(enabledThumbRadius: 5.5),
                  overlayShape:
                      const RoundSliderOverlayShape(overlayRadius: 11),
                  activeTrackColor: const Color(0xFF10B981),
                  inactiveTrackColor: uiFg.withValues(alpha: 0.16),
                  thumbColor: const Color(0xFF10B981),
                ),
                child: Slider(
                  value: current.clamp(0.0, math.max(total, 0.1)),
                  min: 0.0,
                  max: math.max(total, 0.1),
                  onChangeStart: (_) => _pausePlayback(),
                  onChanged: _seekTo,
                ),
              ),
            ),
            InkWell(
              borderRadius: BorderRadius.circular(999),
              onTap: _cyclePlaybackSpeed,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 3),
                child: Text(
                  speedLabel,
                  style: TextStyle(
                    color: uiFg,
                    fontSize: 10.5,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 4),
            Container(width: 1, height: 20, color: uiFg.withValues(alpha: 0.14)),
            const SizedBox(width: 4),
            IconButton(
              visualDensity: VisualDensity.compact,
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(minWidth: 26, minHeight: 26),
              onPressed: () => _stepPosition(-1),
              icon: Icon(Icons.chevron_left_rounded, size: 19, color: uiFg),
            ),
            IconButton(
              visualDensity: VisualDensity.compact,
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(minWidth: 26, minHeight: 26),
              onPressed: _undoStroke,
              icon: Icon(Icons.undo_rounded, size: 17, color: uiFg),
            ),
            IconButton(
              visualDensity: VisualDensity.compact,
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(minWidth: 26, minHeight: 26),
              onPressed: _redoStack.isEmpty ? null : _redoStroke,
              icon: Icon(
                Icons.redo_rounded,
                size: 17,
                color: _redoStack.isEmpty
                    ? uiFg.withValues(alpha: 0.30)
                    : uiFg,
              ),
            ),
            IconButton(
              visualDensity: VisualDensity.compact,
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(minWidth: 26, minHeight: 26),
              tooltip: _isId ? 'Penghapus Goresan' : 'Stroke Eraser',
              onPressed: () => setState(() => _eraserMode = !_eraserMode),
              icon: Icon(
                Icons.auto_fix_normal_rounded,
                size: 17,
                color: _eraserMode ? const Color(0xFFEF4444) : uiFg,
              ),
            ),
            IconButton(
              visualDensity: VisualDensity.compact,
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(minWidth: 26, minHeight: 26),
              onPressed: _clearCanvas,
              icon: const Icon(Icons.delete_outline_rounded,
                  size: 17, color: Color(0xFFEF4444)),
            ),
            const SizedBox(width: 4),
            _topMiniChip(
              label: '${_penWidth.toStringAsFixed(0)}px',
              icon: Icons.line_weight_rounded,
              bg: const Color(0xFF10B981).withValues(alpha: 0.16),
              fg: const Color(0xFF10B981),
              onTap: _showPenSettingsSheet,
            ),
            const SizedBox(width: 4),
            _topMiniChip(
              label: _nibStyle == _PenNibStyle.qalam ? 'Qalam' : 'Bulat',
              icon: _nibStyle == _PenNibStyle.qalam
                  ? Icons.brush_rounded
                  : Icons.edit_rounded,
              bg: _nibStyle == _PenNibStyle.qalam
                  ? const Color(0xFF10B981).withValues(alpha: 0.16)
                  : Colors.transparent,
              fg: _nibStyle == _PenNibStyle.qalam
                  ? const Color(0xFF10B981)
                  : uiFg,
              onTap: () => setState(() {
                _eraserMode = false;
                _nibStyle = _nibStyle == _PenNibStyle.qalam
                    ? _PenNibStyle.round
                    : _PenNibStyle.qalam;
              }),
            ),
            const SizedBox(width: 6),
            _penDot(isDarkPaper
                ? const Color(0xFF34D399)
                : const Color(0xFF064E3B)),
            const SizedBox(width: 6),
            _penDot(const Color(0xFFD4A017)),
            const SizedBox(width: 6),
            _penDot(isDarkPaper
                ? const Color(0xFFE2E8F0)
                : const Color(0xFF111827)),
            const SizedBox(width: 8),
            if (_mode != _KitabahMode.lauh) ...[
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFF10B981),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  minimumSize: const Size(0, 30),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(999)),
                ),
                onPressed: _checking ? null : _evaluateWriting,
                icon: const Icon(Icons.check_rounded, size: 15),
                label: Text(
                  _isId ? 'Cek' : 'Check',
                  style: const TextStyle(
                      fontSize: 11.5, fontWeight: FontWeight.w900),
                ),
              ),
              const SizedBox(width: 4),
            ],
            IconButton(
              visualDensity: VisualDensity.compact,
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(minWidth: 26, minHeight: 26),
              onPressed: () => _stepPosition(1),
              icon: Icon(Icons.chevron_right_rounded, size: 19, color: uiFg),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildInkDock({
    required bool isDarkPaper,
    required Color uiBg,
    required Color uiFg,
  }) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 2, 10, 8),
      child: Row(
        children: [
          _circleToolBtn(
            icon: Icons.chevron_left_rounded,
            tooltip: 'Prev',
            bg: uiBg,
            fg: uiFg,
            onTap: () => _stepPosition(-1),
          ),
          const SizedBox(width: 4),
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  InkWell(
                    borderRadius: BorderRadius.circular(999),
                    onTap: _showPenSettingsSheet,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 9, vertical: 6),
                      decoration: BoxDecoration(
                        color: const Color(0xFF10B981).withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                          color: const Color(0xFF10B981).withValues(alpha: 0.4),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: (_penWidth * 0.65).clamp(5.0, 14.0),
                            height: (_penWidth * 0.65).clamp(5.0, 14.0),
                            decoration: BoxDecoration(
                              color: _eraserMode
                                  ? const Color(0xFFEF4444)
                                  : _penColor,
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 5),
                          Text(
                            '${_penWidth.toStringAsFixed(0)}px',
                            style: TextStyle(
                              color: uiFg,
                              fontSize: 11,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 5),
                  _circleToolBtn(
                    icon: Icons.undo_rounded,
                    tooltip: 'Undo',
                    bg: uiBg,
                    fg: uiFg,
                    onTap: _undoStroke,
                  ),
                  const SizedBox(width: 4),
                  _circleToolBtn(
                    icon: Icons.redo_rounded,
                    tooltip: 'Redo',
                    bg: uiBg,
                    fg: _redoStack.isEmpty
                        ? uiFg.withValues(alpha: 0.32)
                        : uiFg,
                    onTap: _redoStroke,
                  ),
                  const SizedBox(width: 4),
                  _circleToolBtn(
                    icon: Icons.auto_fix_normal_rounded,
                    tooltip: _isId ? 'Penghapus Goresan' : 'Stroke Eraser',
                    bg: _eraserMode
                        ? const Color(0xFFEF4444).withValues(alpha: 0.22)
                        : uiBg,
                    fg: _eraserMode ? const Color(0xFFEF4444) : uiFg,
                    onTap: () => setState(() => _eraserMode = !_eraserMode),
                  ),
                  const SizedBox(width: 4),
                  _circleToolBtn(
                    icon: Icons.delete_outline_rounded,
                    tooltip: _isId ? 'Hapus Semua' : 'Clear All',
                    bg: uiBg,
                    fg: const Color(0xFFEF4444),
                    onTap: _clearCanvas,
                  ),
                  const SizedBox(width: 6),
                  _penDot(isDarkPaper
                      ? const Color(0xFF34D399)
                      : const Color(0xFF064E3B)),
                  const SizedBox(width: 6),
                  _penDot(const Color(0xFFD4A017)),
                  const SizedBox(width: 6),
                  _penDot(isDarkPaper
                      ? const Color(0xFFE2E8F0)
                      : const Color(0xFF111827)),
                ],
              ),
            ),
          ),
          const SizedBox(width: 6),
          if (_mode != _KitabahMode.lauh) ...[
            FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFF10B981),
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(999)),
              ),
              onPressed: _checking ? null : _evaluateWriting,
              icon: _checking
                  ? const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Icon(Icons.check_rounded, size: 16),
              label: Text(
                _isId ? 'Cek' : 'Check',
                style: const TextStyle(
                    fontSize: 12, fontWeight: FontWeight.w900),
              ),
            ),
            const SizedBox(width: 4),
          ],
          _circleToolBtn(
            icon: Icons.chevron_right_rounded,
            tooltip: 'Next',
            bg: uiBg,
            fg: uiFg,
            onTap: () => _stepPosition(1),
          ),
        ],
      ),
    );
  }

  Widget _modeTab({
    required _KitabahMode mode,
    required String label,
    required IconData icon,
    required Color uiFg,
  }) {
    final bool selected = _mode == mode;
    return Expanded(
      child: GestureDetector(
        onTap: () => _switchMode(mode),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
          decoration: BoxDecoration(
            color: selected ? const Color(0xFF10B981) : Colors.transparent,
            borderRadius: BorderRadius.circular(11),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                size: 13,
                color: selected ? Colors.white : uiFg.withValues(alpha: 0.72),
              ),
              const SizedBox(width: 3),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color:
                        selected ? Colors.white : uiFg.withValues(alpha: 0.80),
                    fontSize: 10.5,
                    fontWeight: selected ? FontWeight.w900 : FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPlayerBar({
    required bool isDarkPaper,
    required Color uiBg,
    required Color uiFg,
  }) {
    final strokes = _playerStrokes(_lastCanvasSize);
    final double total = _totalDuration(strokes);
    final double current = _isReplayActive
        ? _playbackTime.clamp(0.0, total)
        : (_strokes.isEmpty ? 0.0 : total);
    final int strokeIdx = _currentStrokeIndex(strokes);
    final String speedLabel = _playbackSpeed == _playbackSpeed.roundToDouble()
        ? '${_playbackSpeed.toInt()}x'
        : '${_playbackSpeed}x';

    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 2, 10, 3),
      child: Container(
        padding: const EdgeInsets.fromLTRB(10, 5, 10, 5),
        decoration: BoxDecoration(
          color: uiBg,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: isDarkPaper
                ? Colors.white.withValues(alpha: 0.08)
                : Colors.black.withValues(alpha: 0.06),
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Flexible(
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                    decoration: BoxDecoration(
                      color: const Color(0xFF10B981).withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      _usingDemoStrokes
                          ? (_isId ? 'Kaligrafi Bawaan' : 'Built-in Demo')
                          : (_isId ? 'Goresan Anda' : 'Your Strokes'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Color(0xFF10B981),
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    _isId
                        ? 'Goresan $strokeIdx/${strokes.length}'
                        : 'Stroke $strokeIdx/${strokes.length}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: uiFg.withValues(alpha: 0.72),
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Text(
                  '${_formatSeconds(current)} / ${_formatSeconds(total)}',
                  style: TextStyle(
                    color: uiFg.withValues(alpha: 0.78),
                    fontSize: 10.5,
                    fontWeight: FontWeight.w800,
                    fontFeatures: const [ui.FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
            Row(
              children: [
                InkWell(
                  borderRadius: BorderRadius.circular(999),
                  onTap: _togglePlayPause,
                  child: Container(
                    width: 32,
                    height: 32,
                    decoration: const BoxDecoration(
                      color: Color(0xFF10B981),
                      shape: BoxShape.circle,
                    ),
                    alignment: Alignment.center,
                    child: Icon(
                      _isPlaying
                          ? Icons.pause_rounded
                          : Icons.play_arrow_rounded,
                      color: Colors.white,
                      size: 19,
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints:
                      const BoxConstraints(minWidth: 28, minHeight: 28),
                  tooltip: _isId ? 'Goresan Sebelumnya' : 'Step Back',
                  onPressed: () => _stepStroke(-1),
                  icon: Icon(Icons.skip_previous_rounded,
                      size: 20, color: uiFg),
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints:
                      const BoxConstraints(minWidth: 28, minHeight: 28),
                  tooltip: _isId ? 'Goresan Berikutnya' : 'Step Forward',
                  onPressed: () => _stepStroke(1),
                  icon: Icon(Icons.skip_next_rounded, size: 20, color: uiFg),
                ),
                Expanded(
                  child: SliderTheme(
                    data: SliderTheme.of(context).copyWith(
                      trackHeight: 3.5,
                      thumbShape:
                          const RoundSliderThumbShape(enabledThumbRadius: 6.5),
                      overlayShape:
                          const RoundSliderOverlayShape(overlayRadius: 12),
                      activeTrackColor: const Color(0xFF10B981),
                      inactiveTrackColor: uiFg.withValues(alpha: 0.16),
                      thumbColor: const Color(0xFF10B981),
                    ),
                    child: Slider(
                      value: current.clamp(0.0, math.max(total, 0.1)),
                      min: 0.0,
                      max: math.max(total, 0.1),
                      onChangeStart: (_) => _pausePlayback(),
                      onChanged: _seekTo,
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                InkWell(
                  borderRadius: BorderRadius.circular(999),
                  onTap: _cyclePlaybackSpeed,
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                    decoration: BoxDecoration(
                      color: isDarkPaper
                          ? Colors.white.withValues(alpha: 0.10)
                          : Colors.black.withValues(alpha: 0.07),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      speedLabel,
                      style: TextStyle(
                        color: uiFg,
                        fontSize: 11,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _topMiniChip({
    required String label,
    required IconData icon,
    required Color bg,
    required Color fg,
    required VoidCallback onTap,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(999),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(999),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 13.5, color: fg),
            const SizedBox(width: 3),
            Text(
              label,
              style: TextStyle(
                color: fg,
                fontSize: 10.5,
                fontWeight: FontWeight.w800,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _circleToolBtn({
    required IconData icon,
    required String tooltip,
    required Color bg,
    required Color fg,
    required VoidCallback onTap,
  }) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        borderRadius: BorderRadius.circular(999),
        onTap: onTap,
        child: Container(
          width: 38,
          height: 38,
          decoration: BoxDecoration(
            color: bg,
            shape: BoxShape.circle,
          ),
          alignment: Alignment.center,
          child: Icon(icon, size: 20, color: fg),
        ),
      ),
    );
  }

  Widget _penDot(Color color) {
    final bool selected =
        !_eraserMode && _penColor.toARGB32() == color.toARGB32();
    return GestureDetector(
      onTap: () {
        HapticFeedback.selectionClick();
        setState(() {
          _eraserMode = false;
          _penColor = color;
        });
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 140),
        width: selected ? 28 : 22,
        height: selected ? 28 : 22,
        decoration: BoxDecoration(
          color: color,
          shape: BoxShape.circle,
          border: Border.all(
            color: selected ? const Color(0xFF10B981) : Colors.black26,
            width: selected ? 3 : 1.2,
          ),
        ),
      ),
    );
  }
}

class _KitabahPaperPainter extends CustomPainter {
  final String arabicText;
  final String fontFamily;
  final double lineHeight;
  final double fontSize;
  final Color ghostColor;
  final double ghostOpacity;
  final bool tajweedGuideColors;
  final List<HijaiyahStrokeArrow> hijaiyahArrows;
  final bool isDarkPaper;
  final bool isLauhMode;
  final bool showKhatGuides;
  final bool magicReveal;
  final double zoomScale;
  final Offset panOffset;
  final ui.Image? diffOverlayImage;
  final List<_KitabahStroke> strokes;
  final double? replayTime;

  _KitabahPaperPainter({
    required this.arabicText,
    required this.fontFamily,
    required this.lineHeight,
    required this.fontSize,
    required this.ghostColor,
    this.ghostOpacity = 0.24,
    this.tajweedGuideColors = false,
    this.hijaiyahArrows = const [],
    required this.isDarkPaper,
    required this.isLauhMode,
    required this.showKhatGuides,
    required this.magicReveal,
    required this.zoomScale,
    required this.panOffset,
    required this.diffOverlayImage,
    required this.strokes,
    required this.replayTime,
  });

  List<(List<Offset> points, List<double> pressures, _KitabahStroke stroke)>
      _collectVisibleStrokes() {
    final result = <(List<Offset>, List<double>, _KitabahStroke)>[];
    for (final stroke in strokes) {
      if (stroke.points.isEmpty) continue;
      List<Offset> visiblePoints = stroke.points;
      List<double> visiblePressures = stroke.pressures;
      if (replayTime != null) {
        final double cutoff = replayTime!;
        if (cutoff < stroke.startTime) {
          continue;
        }
        if (cutoff < stroke.endTime) {
          final List<Offset> partial = [];
          final List<double> partialPr = [];
          for (int i = 0; i < stroke.points.length; i++) {
            final double ti = stroke.timestamps[i];
            final double pr =
                i < stroke.pressures.length ? stroke.pressures[i] : 1.0;
            if (ti <= cutoff) {
              partial.add(stroke.points[i]);
              partialPr.add(pr);
            } else {
              if (i > 0) {
                final double prevT = stroke.timestamps[i - 1];
                final double span = math.max(0.0001, ti - prevT);
                final double frac = ((cutoff - prevT) / span).clamp(0.0, 1.0);
                partial.add(Offset.lerp(
                  stroke.points[i - 1],
                  stroke.points[i],
                  frac,
                )!);
                partialPr.add(pr);
              }
              break;
            }
          }
          if (partial.isEmpty) continue;
          visiblePoints = partial;
          visiblePressures = partialPr;
        }
      }
      result.add((visiblePoints, visiblePressures, stroke));
    }
    return result;
  }

  void _paintHijaiyahArrows(Canvas canvas, Size size) {
    if (hijaiyahArrows.isEmpty) return;
    final double boxSide = math.min(size.width * 0.72, size.height * 0.72);
    final Rect box = Rect.fromCenter(
      center: Offset(size.width / 2, size.height / 2),
      width: boxSide,
      height: boxSide,
    );
    const List<Color> stepColors = [
      Color(0xFF10B981),
      Color(0xFF3B82F6),
      Color(0xFFF59E0B),
    ];

    for (int i = 0; i < hijaiyahArrows.length; i++) {
      final arrow = hijaiyahArrows[i];
      final color = stepColors[i % stepColors.length];
      final start = Offset(
        box.left + arrow.start.dx * box.width,
        box.top + arrow.start.dy * box.height,
      );
      final ctrl = Offset(
        box.left + arrow.control.dx * box.width,
        box.top + arrow.control.dy * box.height,
      );
      final end = Offset(
        box.left + arrow.end.dx * box.width,
        box.top + arrow.end.dy * box.height,
      );

      final path = Path()
        ..moveTo(start.dx, start.dy)
        ..quadraticBezierTo(ctrl.dx, ctrl.dy, end.dx, end.dy);
      canvas.drawPath(
        path,
        Paint()
          ..color = color.withValues(alpha: 0.78)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3.0
          ..strokeCap = StrokeCap.round,
      );

      // Arrowhead at end tangent
      final tangent = end - ctrl;
      final angle = math.atan2(tangent.dy, tangent.dx);
      const double headLen = 11.0;
      final head = Path()
        ..moveTo(end.dx, end.dy)
        ..lineTo(
          end.dx - headLen * math.cos(angle - 0.55),
          end.dy - headLen * math.sin(angle - 0.55),
        )
        ..moveTo(end.dx, end.dy)
        ..lineTo(
          end.dx - headLen * math.cos(angle + 0.55),
          end.dy - headLen * math.sin(angle + 0.55),
        );
      canvas.drawPath(
        head,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3.0
          ..strokeCap = StrokeCap.round,
      );

      // Numbered circle badge at start point
      canvas.drawCircle(start, 11.0, Paint()..color = color);
      final numTp = TextPainter(
        text: TextSpan(
          text: '${i + 1}',
          style: const TextStyle(
            color: Colors.white,
            fontSize: 11,
            fontWeight: FontWeight.w900,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      numTp.paint(
        canvas,
        Offset(start.dx - numTp.width / 2, start.dy - numTp.height / 2),
      );
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.translate(panOffset.dx, panOffset.dy);
    canvas.scale(zoomScale);

    // 1. Subtle notebook baseline & Calligraphy Kursi / Alif / Tail proportion guides
    final linePaint = Paint()
      ..color = (isDarkPaper ? Colors.white : Colors.black)
          .withValues(alpha: isLauhMode ? 0.06 : 0.04)
      ..strokeWidth = 1.0;
    final double step = isLauhMode ? 76.0 : 64.0;
    for (double y = step; y < size.height; y += step) {
      canvas.drawLine(Offset(20, y), Offset(size.width - 20, y), linePaint);
    }

    if (showKhatGuides) {
      final double midY = size.height / 2;
      final double band = math.min(size.height * 0.24, fontSize * 0.72);
      // Kursi (main Arabic baseline)
      canvas.drawLine(
        Offset(18, midY + band * 0.22),
        Offset(size.width - 18, midY + band * 0.22),
        Paint()
          ..color = const Color(0xFF10B981).withValues(alpha: 0.16)
          ..strokeWidth = 1.2,
      );
      // Dashed Alif ascender & Nun descender guides
      final dashPaint = Paint()
        ..color = const Color(0xFFD4A017).withValues(alpha: 0.22)
        ..strokeWidth = 1.0;
      for (final double y in [midY - band * 0.75, midY + band * 0.78]) {
        for (double x = 22; x < size.width - 26; x += 14) {
          canvas.drawLine(Offset(x, y), Offset(x + 7, y), dashPaint);
        }
      }
    }

    if (isLauhMode) {
      final framePaint = Paint()
        ..color = const Color(0xFFD4A017).withValues(alpha: 0.28)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.3;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(10, 10, size.width - 20, size.height - 20),
          const Radius.circular(14),
        ),
        framePaint,
      );
    }

    // 2. Faint Calligraphic Ghost Text (Standard or Tajwid-Colorized)
    TextPainter? ghostTp;
    Offset? ghostOrigin;
    if (arabicText.isNotEmpty && ghostColor.a > 0.001) {
      final baseStyle = TextStyle(
        fontFamily: fontFamily,
        fontFamilyFallback: const ['HafsSmart', 'AmiriQuran'],
        fontSize: fontSize,
        height: lineHeight,
        color: ghostColor,
      );
      final TextSpan span = tajweedGuideColors
          ? KitabahPedagogyHelper.buildTajweedGuideSpan(
              arabicText: arabicText,
              baseStyle: baseStyle,
              opacity: ghostOpacity,
            )
          : TextSpan(text: arabicText, style: baseStyle);

      ghostTp = TextPainter(
        text: span,
        textDirection: TextDirection.rtl,
        textAlign: TextAlign.center,
      )..layout(maxWidth: size.width - 34.0);

      final dx = (size.width - ghostTp.width) / 2;
      final dy = (size.height - ghostTp.height) / 2;
      ghostOrigin = Offset(dx, dy);
      ghostTp.paint(canvas, ghostOrigin);
    }

    // 2b. Hijaiyah Stroke-Order Directional Arrows
    if (hijaiyahArrows.isNotEmpty) {
      _paintHijaiyahArrows(canvas, size);
    }

    final visibleStrokes = _collectVisibleStrokes();

    // 3. Magic Reveal Golden Underlay where user strokes cross target letters
    if (magicReveal &&
        arabicText.isNotEmpty &&
        visibleStrokes.isNotEmpty &&
        ghostOrigin != null) {
      final Rect bounds = Offset.zero & size;
      canvas.saveLayer(bounds, Paint());
      for (final (pts, _, st) in visibleStrokes) {
        KitabahA4Renderer.paintRoundStroke(canvas, pts, Colors.white, st.width * 1.9);
      }
      canvas.saveLayer(bounds, Paint()..blendMode = BlendMode.srcIn);
      final revealColor = isDarkPaper
          ? const Color(0xFFFBBF24)
          : const Color(0xFFB45309);
      final revealTp = TextPainter(
        text: TextSpan(
          text: arabicText,
          style: TextStyle(
            fontFamily: fontFamily,
            fontFamilyFallback: const ['HafsSmart', 'AmiriQuran'],
            fontSize: fontSize,
            height: lineHeight,
            color: revealColor,
          ),
        ),
        textDirection: TextDirection.rtl,
        textAlign: TextAlign.center,
      )..layout(maxWidth: size.width - 34.0);
      revealTp.paint(canvas, ghostOrigin);
      canvas.restore();
      canvas.restore();
    }

    // 4. Visual Diff Evaluation Overlay (Emerald Match / Red Missed)
    if (diffOverlayImage != null) {
      canvas.drawImageRect(
        diffOverlayImage!,
        Rect.fromLTWH(
          0,
          0,
          diffOverlayImage!.width.toDouble(),
          diffOverlayImage!.height.toDouble(),
        ),
        Offset.zero & size,
        Paint()..filterQuality = FilterQuality.medium,
      );
    }

    // 5. Calligraphic Strokes (Qalam angled nib or smooth Round nib + Stylus Pressure)
    Offset? activePenTip;
    Color? activePenColor;
    for (final (pts, prs, stroke) in visibleStrokes) {
      final Color inkColor =
          (magicReveal && diffOverlayImage == null && replayTime == null)
              ? stroke.color.withValues(alpha: 0.72)
              : stroke.color;
      if (stroke.nibStyle == _PenNibStyle.qalam) {
        KitabahA4Renderer.paintQalamStroke(
          canvas,
          pts,
          inkColor,
          stroke.width,
          pressures: prs,
        );
      } else {
        KitabahA4Renderer.paintRoundStroke(
          canvas,
          pts,
          inkColor,
          stroke.width,
          pressures: prs,
        );
      }
      if (replayTime != null &&
          replayTime! >= stroke.startTime &&
          replayTime! < stroke.endTime) {
        activePenTip = pts.last;
        activePenColor = stroke.color;
      }
    }

    // 6. Glowing calligraphy nib indicator while replaying / scrubbing
    if (activePenTip != null && activePenColor != null) {
      canvas.drawCircle(
        activePenTip,
        13.0,
        Paint()..color = activePenColor.withValues(alpha: 0.22),
      );
      canvas.drawCircle(
        activePenTip,
        5.0,
        Paint()..color = activePenColor,
      );
      canvas.drawCircle(
        activePenTip,
        2.0,
        Paint()..color = Colors.white,
      );
    }

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _KitabahPaperPainter oldDelegate) => true;
}
