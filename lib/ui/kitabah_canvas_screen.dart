import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../audio/quran_audio_service.dart';
import '../core/app_state.dart';
import '../core/highlighting_controller.dart';

class _KitabahStroke {
  final List<Offset> points;
  final Color color;
  final double width;

  _KitabahStroke({
    required this.points,
    required this.color,
    required this.width,
  });
}

enum _PaperTheme {
  white,
  parchment,
  dark,
}

/// Full-screen distraction-free **Kitabah (Tulis Ayat)** paper canvas inspired by
/// Mode Prayer and Kanji handwriting apps:
/// - Huge clean writing sheet (White / Parchment / Dark)
/// - Faint `HafsSmart` Quran ghost text (adjustable 35% / 18% / 6% / 0% memory mode)
/// - 3 calligraphic ink pens (Emerald, Gold for harakat, Black for dots)
/// - Offscreen `dart:ui` pixel-mask accuracy checker + Qori audio playback
class KitabahCanvasScreen extends StatefulWidget {
  final HighlightingController controller;
  final int initialSurah;
  final int initialAyah;

  const KitabahCanvasScreen({
    super.key,
    required this.controller,
    this.initialSurah = 1,
    this.initialAyah = 1,
  });

  static Future<void> show(
    BuildContext context, {
    required HighlightingController controller,
    int? initialSurah,
    int? initialAyah,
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
        ),
      ),
    );
  }

  @override
  State<KitabahCanvasScreen> createState() => _KitabahCanvasScreenState();
}

class _KitabahCanvasScreenState extends State<KitabahCanvasScreen> {
  final QuranAudioService _audio = QuranAudioService.instance;
  final GlobalKey _canvasKey = GlobalKey();

  late int _surah;
  late int _ayah;
  bool _wordByWordMode = false; // false = Full Ayah, true = Per-Kata (huge!)
  int _wordIndex = 0;

  // Paper & ghost guide settings
  _PaperTheme _paper = _PaperTheme.white;
  double _ghostOpacity = 0.20; // 0.35, 0.20, 0.07, 0.0

  // Pen state (Emerald, Gold, Black — matching calligraphy & harakat)
  Color _penColor = const Color(0xFF064E3B);
  double _penWidth = 7.5;
  final List<_KitabahStroke> _strokes = [];
  _KitabahStroke? _activeStroke;

  // Evaluation feedback
  bool _checking = false;
  int? _lastScore;
  String? _lastFeedback;

  @override
  void initState() {
    super.initState();
    _surah = QuranMetadata.isValidSurah(widget.initialSurah)
        ? widget.initialSurah
        : 1;
    final maxA = QuranMetadata.getAyahCount(_surah).clamp(1, 286);
    _ayah = widget.initialAyah.clamp(1, maxA);
  }

  @override
  void dispose() {
    unawaited(_audio.stop());
    super.dispose();
  }

  bool get _isId => AppState.instance.isIndonesian;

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

  String get _displayArabicText {
    final words = _currentWords;
    if (words.isEmpty) return '';
    if (_wordByWordMode) {
      final idx = _wordIndex.clamp(0, words.length - 1);
      return words[idx];
    }
    return words.join(' ');
  }

  void _clearCanvas() {
    setState(() {
      _strokes.clear();
      _activeStroke = null;
      _lastScore = null;
      _lastFeedback = null;
    });
  }

  void _undoStroke() {
    if (_strokes.isEmpty) return;
    HapticFeedback.selectionClick();
    setState(() {
      _strokes.removeLast();
      _lastScore = null;
      _lastFeedback = null;
    });
  }

  void _stepPosition(int delta) {
    HapticFeedback.selectionClick();
    final words = _currentWords;
    if (_wordByWordMode && words.isNotEmpty) {
      final nextW = _wordIndex + delta;
      if (nextW >= 0 && nextW < words.length) {
        setState(() {
          _wordIndex = nextW;
          _strokes.clear();
          _lastScore = null;
          _lastFeedback = null;
        });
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
      _surah = nextS;
      _ayah = nextA;
      _wordIndex = 0;
      _strokes.clear();
      _lastScore = null;
      _lastFeedback = null;
    });
  }

  void _cycleGhostOpacity() {
    HapticFeedback.selectionClick();
    setState(() {
      if (_ghostOpacity >= 0.30) {
        _ghostOpacity = 0.18;
      } else if (_ghostOpacity >= 0.14) {
        _ghostOpacity = 0.07;
      } else if (_ghostOpacity > 0.0) {
        _ghostOpacity = 0.0;
      } else {
        _ghostOpacity = 0.34;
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
      // Ensure pen contrasts cleanly on dark paper
      if (_paper == _PaperTheme.dark && _penColor == const Color(0xFF111827)) {
        _penColor = const Color(0xFF34D399);
      } else if (_paper != _PaperTheme.dark &&
          _penColor == const Color(0xFF34D399)) {
        _penColor = const Color(0xFF064E3B);
      }
    });
  }

  double _computeFontSize(Size canvasSize, String text) {
    if (_wordByWordMode) {
      return (math.min(canvasSize.width, canvasSize.height) * 0.28)
          .clamp(68.0, 148.0);
    }
    final len = text.length;
    final base = math.min(canvasSize.width * 0.11, canvasSize.height * 0.13);
    if (len <= 35) return base.clamp(44.0, 74.0);
    if (len <= 85) return (base * 0.82).clamp(34.0, 56.0);
    if (len <= 160) return (base * 0.66).clamp(26.0, 44.0);
    return (base * 0.54).clamp(22.0, 34.0);
  }

  /// Kanji-style offscreen pixel-mask accuracy scoring (100% offline, 0 MB APK bloat).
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
    final text = _displayArabicText;
    if (text.isEmpty) return;

    setState(() => _checking = true);
    try {
      // Downscale to fast 240px evaluation grid for instant <25ms scoring on Web & Android
      const double evalMax = 240.0;
      final double scale = math.min(
        evalMax / math.max(1.0, canvasSize.width),
        evalMax / math.max(1.0, canvasSize.height),
      );
      final int ew = (canvasSize.width * scale).round().clamp(64, 240);
      final int eh = (canvasSize.height * scale).round().clamp(64, 240);

      // 1. Render target Arabic text mask (dilated slightly via stroke for forgiving handwriting tolerance)
      final targetRec = ui.PictureRecorder();
      final targetCanvas = Canvas(
        targetRec,
        Rect.fromLTWH(0, 0, ew.toDouble(), eh.toDouble()),
      );
      targetCanvas.scale(scale, scale);
      final fontSize = _computeFontSize(canvasSize, text);
      final tp = TextPainter(
        text: TextSpan(
          text: text,
          style: TextStyle(
            fontFamily: 'HafsSmart',
            fontSize: fontSize,
            height: 1.75,
            color: Colors.white,
          ),
        ),
        textDirection: TextDirection.rtl,
        textAlign: TextAlign.center,
      )..layout(maxWidth: canvasSize.width - 48);
      final dx = (canvasSize.width - tp.width) / 2;
      final dy = (canvasSize.height - tp.height) / 2;
      tp.paint(targetCanvas, Offset(dx, dy));
      final targetImg = await targetRec.endRecording().toImage(ew, eh);
      final targetBytes =
          await targetImg.toByteData(format: ui.ImageByteFormat.rawRgba);
      targetImg.dispose();

      // 2. Render user strokes mask (slightly dilated for natural finger/stylus tolerance)
      final userRec = ui.PictureRecorder();
      final userCanvas = Canvas(
        userRec,
        Rect.fromLTWH(0, 0, ew.toDouble(), eh.toDouble()),
      );
      userCanvas.scale(scale, scale);
      for (final st in _strokes) {
        final p = Paint()
          ..color = Colors.white
          ..strokeWidth = (st.width * 2.2).clamp(14.0, 28.0)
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
      int targetPx = 0;
      int userPx = 0;
      int overlapPx = 0;

      for (int i = 3; i < tList.length; i += 4) {
        final bool isT = tList[i] > 35;
        final bool isU = uList[i] > 35;
        if (isT) targetPx++;
        if (isU) userPx++;
        if (isT && isU) overlapPx++;
      }

      final double coverage = targetPx > 0 ? (overlapPx / targetPx) : 0.0;
      final double precision = userPx > 0 ? (overlapPx / userPx) : 0.0;
      // Weighted blend favoring glyph coverage + clean stroke placement
      final int score = ((coverage * 0.72 + math.min(1.0, precision * 1.8) * 0.28) * 100)
          .round()
          .clamp(5, 100);

      HapticFeedback.mediumImpact();
      final String fb = score >= 82
          ? (_isId ? '🌟 Mumtaz! Tulisan sangat rapi & presisi!' : '🌟 Excellent precision!')
          : (score >= 62
              ? (_isId ? '👍 Bagus! Lanjutkan ke berikutnya.' : '👍 Good job! Continue.')
              : (_isId
                  ? '✍️ Tebalkan lebih lengkap mengikuti bayangan huruf.'
                  : '✍️ Trace more of the faint letters.'));

      if (mounted) {
        setState(() {
          _checking = false;
          _lastScore = score;
          _lastFeedback = fb;
        });
      }

      if (score >= 62) {
        unawaited(_audio.play(
          surah: _surah,
          ayah: _ayah,
          continuous: false,
        ));
      }
    } catch (_) {
      if (mounted) setState(() => _checking = false);
    }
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
                  _isId ? 'Pilih Surat & Ayat untuk Ditulis' : 'Choose Surah & Ayah',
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
                      _surah = tempS;
                      _ayah = tempA;
                      _wordIndex = 0;
                      _strokes.clear();
                      _lastScore = null;
                      _lastFeedback = null;
                    });
                    Navigator.pop(ctx);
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
        : const Color(0xFFF1F5F9);
    final Color uiFg = isDarkPaper ? Colors.white : const Color(0xFF0F172A);
    final Color ghostColor = isDarkPaper
        ? Colors.white.withValues(alpha: _ghostOpacity)
        : const Color(0xFF0F172A).withValues(alpha: _ghostOpacity);

    final String ghostLabel = _ghostOpacity <= 0.0
        ? (_isId ? 'Kosong' : 'Blank')
        : '${(_ghostOpacity * 100).round()}%';

    final String arabicText = _displayArabicText;
    final int totalWords = _currentWords.length;

    return Scaffold(
      backgroundColor: bgColor,
      body: SafeArea(
        child: Column(
          children: [
            // ── Compact Mode-Prayer-style Top Bar ──
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 6, 10, 4),
              child: Row(
                children: [
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    onPressed: () => Navigator.of(context).pop(),
                    icon: Icon(Icons.arrow_back_rounded, color: uiFg),
                  ),
                  InkWell(
                    borderRadius: BorderRadius.circular(999),
                    onTap: _showSurahAyahPicker,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 6),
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
                          Text(
                            '${_surahLatin(_surah)} $_surah:$_ayah',
                            style: TextStyle(
                              color: uiFg,
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          if (_wordByWordMode && totalWords > 0)
                            Text(
                              ' (${_wordIndex + 1}/$totalWords)',
                              style: const TextStyle(
                                color: Color(0xFF10B981),
                                fontSize: 11,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          const SizedBox(width: 2),
                          Icon(Icons.keyboard_arrow_down_rounded,
                              size: 16, color: uiFg),
                        ],
                      ),
                    ),
                  ),
                  const Spacer(),
                  // Toggle Full Ayah vs Per-Kata (huge)
                  _topMiniChip(
                    label: _wordByWordMode
                        ? (_isId ? 'Kata' : 'Word')
                        : (_isId ? 'Ayat' : 'Ayah'),
                    icon: _wordByWordMode
                        ? Icons.format_size_rounded
                        : Icons.subject_rounded,
                    bg: uiBg,
                    fg: uiFg,
                    onTap: () => setState(() {
                      _wordByWordMode = !_wordByWordMode;
                      _wordIndex = 0;
                      _strokes.clear();
                      _lastScore = null;
                      _lastFeedback = null;
                    }),
                  ),
                  const SizedBox(width: 5),
                  // Ghost opacity cycle
                  _topMiniChip(
                    label: ghostLabel,
                    icon: Icons.opacity_rounded,
                    bg: uiBg,
                    fg: uiFg,
                    onTap: _cycleGhostOpacity,
                  ),
                  const SizedBox(width: 5),
                  // Paper theme cycle
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    tooltip: _isId ? 'Warna Kertas' : 'Paper Theme',
                    onPressed: _cyclePaperTheme,
                    icon: Icon(
                      isDarkPaper
                          ? Icons.light_mode_rounded
                          : Icons.palette_outlined,
                      size: 20,
                      color: uiFg,
                    ),
                  ),
                  // Play Qori audio
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    tooltip: _isId ? 'Putar Suara Qori' : 'Play Qori Audio',
                    onPressed: () {
                      unawaited(_audio.play(
                        surah: _surah,
                        ayah: _ayah,
                        continuous: false,
                      ));
                    },
                    icon: const Icon(Icons.volume_up_rounded,
                        size: 21, color: Color(0xFF10B981)),
                  ),
                ],
              ),
            ),

            // ── HUGE Full-Screen Writing Paper Canvas ──
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(10, 4, 10, 4),
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final size =
                        Size(constraints.maxWidth, constraints.maxHeight);
                    final fontSize = _computeFontSize(size, arabicText);

                    return Stack(
                      children: [
                        Positioned.fill(
                          child: Container(
                            key: _canvasKey,
                            decoration: BoxDecoration(
                              color: bgColor,
                              borderRadius: BorderRadius.circular(20),
                              border: Border.all(
                                color: isDarkPaper
                                    ? Colors.white.withValues(alpha: 0.10)
                                    : Colors.black.withValues(alpha: 0.08),
                              ),
                            ),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(20),
                              child: GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                onPanStart: (d) {
                                  final st = _KitabahStroke(
                                    points: [d.localPosition],
                                    color: _penColor,
                                    width: _penWidth,
                                  );
                                  setState(() {
                                    _activeStroke = st;
                                    _strokes.add(st);
                                    _lastScore = null;
                                    _lastFeedback = null;
                                  });
                                },
                                onPanUpdate: (d) {
                                  if (_activeStroke == null) return;
                                  setState(() {
                                    _activeStroke!.points.add(d.localPosition);
                                  });
                                },
                                onPanEnd: (_) => _activeStroke = null,
                                child: CustomPaint(
                                  size: size,
                                  painter: _KitabahPaperPainter(
                                    arabicText: arabicText,
                                    fontSize: fontSize,
                                    ghostColor: ghostColor,
                                    isDarkPaper: isDarkPaper,
                                    strokes: _strokes,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                        // Floating Score Feedback Banner (non-blocking at top of canvas)
                        if (_lastScore != null)
                          Positioned(
                            top: 12,
                            left: 16,
                            right: 16,
                            child: Center(
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 14, vertical: 8),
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
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    );
                  },
                ),
              ),
            ),

            // ── Compact Bottom Calligraphy Dock ──
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
              child: Row(
                children: [
                  _circleToolBtn(
                    icon: Icons.chevron_left_rounded,
                    tooltip: 'Prev',
                    bg: uiBg,
                    fg: uiFg,
                    onTap: () => _stepPosition(-1),
                  ),
                  const SizedBox(width: 6),
                  _circleToolBtn(
                    icon: Icons.undo_rounded,
                    tooltip: 'Undo',
                    bg: uiBg,
                    fg: uiFg,
                    onTap: _undoStroke,
                  ),
                  const SizedBox(width: 6),
                  _circleToolBtn(
                    icon: Icons.delete_outline_rounded,
                    tooltip: _isId ? 'Hapus' : 'Clear',
                    bg: uiBg,
                    fg: const Color(0xFFEF4444),
                    onTap: _clearCanvas,
                  ),
                  const Spacer(),
                  // 3 Calligraphic Pen Colors (Emerald, Gold Harakat, Black Dot)
                  _penDot(isDarkPaper
                      ? const Color(0xFF34D399)
                      : const Color(0xFF064E3B)),
                  const SizedBox(width: 8),
                  _penDot(const Color(0xFFD4A017)),
                  const SizedBox(width: 8),
                  _penDot(isDarkPaper
                      ? const Color(0xFFE2E8F0)
                      : const Color(0xFF111827)),
                  const Spacer(),
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFF10B981),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 10),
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
                        : const Icon(Icons.check_rounded, size: 17),
                    label: Text(
                      _isId ? 'Cek' : 'Check',
                      style: const TextStyle(
                          fontSize: 12.5, fontWeight: FontWeight.w900),
                    ),
                  ),
                  const SizedBox(width: 6),
                  _circleToolBtn(
                    icon: Icons.chevron_right_rounded,
                    tooltip: 'Next',
                    bg: uiBg,
                    fg: uiFg,
                    onTap: () => _stepPosition(1),
                  ),
                ],
              ),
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
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(999),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 14, color: fg),
            const SizedBox(width: 4),
            Text(
              label,
              style: TextStyle(
                color: fg,
                fontSize: 11,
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
    final bool selected = _penColor.toARGB32() == color.toARGB32();
    return GestureDetector(
      onTap: () {
        HapticFeedback.selectionClick();
        setState(() {
          _penColor = color;
          // Gold harakat pen is slightly finer, main emerald pen is bold calligraphy
          _penWidth = (color.toARGB32() == const Color(0xFFD4A017).toARGB32())
              ? 6.0
              : 8.0;
        });
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 140),
        width: selected ? 30 : 24,
        height: selected ? 30 : 24,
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
  final double fontSize;
  final Color ghostColor;
  final bool isDarkPaper;
  final List<_KitabahStroke> strokes;

  _KitabahPaperPainter({
    required this.arabicText,
    required this.fontSize,
    required this.ghostColor,
    required this.isDarkPaper,
    required this.strokes,
  });

  @override
  void paint(Canvas canvas, Size size) {
    // 1. Subtle notebook baseline guides (clean calligraphy paper feel)
    final linePaint = Paint()
      ..color = (isDarkPaper ? Colors.white : Colors.black)
          .withValues(alpha: 0.045)
      ..strokeWidth = 1.0;
    const double step = 64.0;
    for (double y = step; y < size.height; y += step) {
      canvas.drawLine(Offset(20, y), Offset(size.width - 20, y), linePaint);
    }

    // 2. Faint Quran Ghost Text (`HafsSmart`) centered huge on the paper
    if (arabicText.isNotEmpty && ghostColor.a > 0.001) {
      final tp = TextPainter(
        text: TextSpan(
          text: arabicText,
          style: TextStyle(
            fontFamily: 'HafsSmart',
            fontSize: fontSize,
            height: 1.75,
            color: ghostColor,
          ),
        ),
        textDirection: TextDirection.rtl,
        textAlign: TextAlign.center,
      )..layout(maxWidth: size.width - 48);

      final dx = (size.width - tp.width) / 2;
      final dy = (size.height - tp.height) / 2;
      tp.paint(canvas, Offset(dx, dy));
    }

    // 3. Smooth Calligraphic User Strokes (quadratic Bezier smoothing)
    for (final stroke in strokes) {
      if (stroke.points.isEmpty) continue;
      final paint = Paint()
        ..color = stroke.color
        ..strokeWidth = stroke.width
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..style = PaintingStyle.stroke;

      if (stroke.points.length == 1) {
        canvas.drawCircle(
          stroke.points.first,
          stroke.width * 0.55,
          Paint()..color = stroke.color,
        );
        continue;
      }

      final path = Path()
        ..moveTo(stroke.points.first.dx, stroke.points.first.dy);
      for (int i = 1; i < stroke.points.length - 1; i++) {
        final p0 = stroke.points[i];
        final p1 = stroke.points[i + 1];
        final mid = Offset((p0.dx + p1.dx) / 2, (p0.dy + p1.dy) / 2);
        path.quadraticBezierTo(p0.dx, p0.dy, mid.dx, mid.dy);
      }
      path.lineTo(stroke.points.last.dx, stroke.points.last.dy);
      canvas.drawPath(path, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _KitabahPaperPainter oldDelegate) => true;
}
