import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import '../audio/quran_audio_service.dart';
import '../core/app_state.dart';
import '../core/highlighting_controller.dart';

class _KitabahStroke {
  final List<Offset> points;
  final List<double> timestamps;
  final Color color;
  final double width;

  _KitabahStroke({
    required this.points,
    required this.timestamps,
    required this.color,
    required this.width,
  });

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
}

/// Full-screen distraction-free **Kitabah (Tulis Ayat)** paper canvas with
/// **Canvas Drawing Mode Player**:
/// - 3 quick modes: 1. Tracing, 2. Imla', 3. Papan Lauh
/// - Built-in calligraphy replay & user-stroke recording with Play/Pause,
///   Timeline Scrubber (per second), Step Back/Forward between strokes,
///   and playback speed (0.5x – 2x)
/// - Faint `HafsSmart` Quran ghost text + 3 calligraphic inks (Emerald, Gold, Black)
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

class _KitabahCanvasScreenState extends State<KitabahCanvasScreen>
    with SingleTickerProviderStateMixin {
  static const List<double> _speedOptions = [0.5, 1.0, 1.5, 2.0];

  final QuranAudioService _audio = QuranAudioService.instance;
  final GlobalKey _canvasKey = GlobalKey();

  late int _surah;
  late int _ayah;
  _KitabahMode _mode = _KitabahMode.tracing;
  bool _wordByWordMode = false; // false = Full Ayah, true = Per-Kata (huge!)
  int _wordIndex = 0;

  // Paper & ghost guide settings
  _PaperTheme _paper = _PaperTheme.white;
  double _tracingGhostOpacity = 0.20; // 0.34, 0.18, 0.07, 0.0
  bool _imlaPeek = false;

  // Pen state (Emerald, Gold, Black — matching calligraphy & harakat)
  Color _penColor = const Color(0xFF064E3B);
  double _penWidth = 7.5;
  final List<_KitabahStroke> _strokes = [];
  _KitabahStroke? _activeStroke;
  DateTime? _strokeStartWall;
  double _strokeBaseTime = 0.0;

  // Canvas Drawing Mode Player state
  late final Ticker _ticker;
  Duration _lastTickElapsed = Duration.zero;
  bool _isPlaying = false;
  bool _isReplayActive = false; // true when playing or scrubbed to a timestamp
  double _playbackTime = 0.0;
  double _playbackSpeed = 1.0;
  Size _lastCanvasSize = const Size(360, 420);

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
    _ticker = createTicker(_onTick);
  }

  @override
  void dispose() {
    _ticker.dispose();
    unawaited(_audio.stop());
    super.dispose();
  }

  bool get _isId => AppState.instance.isIndonesian;

  double get _effectiveGhostOpacity {
    switch (_mode) {
      case _KitabahMode.tracing:
        return _tracingGhostOpacity;
      case _KitabahMode.imla:
        return _imlaPeek ? 0.22 : 0.0;
      case _KitabahMode.lauh:
        return 0.0;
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

  String get _displayArabicText {
    final words = _currentWords;
    if (words.isEmpty) return '';
    if (_wordByWordMode) {
      final idx = _wordIndex.clamp(0, words.length - 1);
      return words[idx];
    }
    return words.join(' ');
  }

  /// Built-in graceful Arabic calligraphy sample strokes (normalized to canvas size)
  /// so pressing Play (▶) immediately replays smooth strokes even before drawing.
  List<_KitabahStroke> _buildDemoStrokes(Size size) {
    final bool isDark = _paper == _PaperTheme.dark;
    final Color emerald =
        isDark ? const Color(0xFF34D399) : const Color(0xFF064E3B);
    const Color gold = Color(0xFFD4A017);
    final Color inkDot =
        isDark ? const Color(0xFFE2E8F0) : const Color(0xFF111827);

    // Center a balanced calligraphy bounding box inside the canvas
    final double boxW = math.min(size.width * 0.72, 340.0);
    final double boxH = math.min(size.height * 0.44, 210.0);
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
          // Catmull-Rom spline for silky calligraphy curvature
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
      );
    }

    // 5 calligraphic strokes (RTL order):
    // 1. Alif vertical downward stroke on the right
    // 2. Flowing calligraphic wave / nun-ba ligature sweeping right-to-left
    // 3. Secondary crescent tail on the left
    // 4. Crisp black nuqta dot above
    // 5. Golden slanted fathah harakat stroke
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
        width: 9.0,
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
        width: 8.5,
      ),
      makeCubicStroke(
        anchors: [
          pt(0.31, 0.31),
        ],
        startSec: 2.60,
        durationSec: 0.15,
        color: inkDot,
        width: 9.5,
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
        width: 7.0,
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
        width: 6.5,
      ),
    ];
  }

  /// Active stroke list used by the player (user strokes if drawn, otherwise built-in demo).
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

    // Build discrete stroke boundary timestamps: [0.0, s0.endTime, s1.endTime, ...]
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
    setState(() {
      _mode = nextMode;
      _imlaPeek = false;
      _lastScore = null;
      _lastFeedback = null;
      if (nextMode == _KitabahMode.lauh && _paper == _PaperTheme.white) {
        _paper = _PaperTheme.parchment;
      } else if (nextMode == _KitabahMode.tracing &&
          _paper == _PaperTheme.parchment) {
        _paper = _PaperTheme.white;
      }
    });
  }

  void _clearCanvas() {
    HapticFeedback.selectionClick();
    setState(() {
      _stopReplayToLive();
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
      _stopReplayToLive();
      _strokes.removeLast();
      _playbackTime = _strokes.isEmpty ? 0.0 : _totalDuration(_strokes);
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
          _stopReplayToLive();
          _wordIndex = nextW;
          _strokes.clear();
          _imlaPeek = false;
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
      _stopReplayToLive();
      _surah = nextS;
      _ayah = nextA;
      _wordIndex = 0;
      _strokes.clear();
      _imlaPeek = false;
      _lastScore = null;
      _lastFeedback = null;
    });
  }

  void _cycleGhostOpacity() {
    HapticFeedback.selectionClick();
    setState(() {
      if (_mode == _KitabahMode.imla) {
        _imlaPeek = !_imlaPeek;
        return;
      }
      if (_tracingGhostOpacity >= 0.30) {
        _tracingGhostOpacity = 0.18;
      } else if (_tracingGhostOpacity >= 0.14) {
        _tracingGhostOpacity = 0.07;
      } else if (_tracingGhostOpacity > 0.0) {
        _tracingGhostOpacity = 0.0;
      } else {
        _tracingGhostOpacity = 0.34;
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

    _pausePlayback();
    setState(() {
      _checking = true;
      _isReplayActive = false;
    });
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
      final int score =
          ((coverage * 0.72 + math.min(1.0, precision * 1.8) * 0.28) * 100)
              .round()
              .clamp(5, 100);

      HapticFeedback.mediumImpact();
      final String fb = score >= 82
          ? (_isId
              ? '🌟 Mumtaz! Tulisan sangat rapi & presisi!'
              : '🌟 Excellent precision!')
          : (score >= 62
              ? (_isId
                  ? '👍 Bagus! Lanjutkan ke berikutnya.'
                  : '👍 Good job! Continue.')
              : (_isId
                  ? '✍️ Tebalkan lebih lengkap mengikuti bayangan huruf.'
                  : '✍️ Trace more of the faint letters.'));

      if (mounted) {
        setState(() {
          _checking = false;
          _lastScore = score;
          _lastFeedback = fb;
          if (_mode == _KitabahMode.imla) {
            _imlaPeek = true; // Reveal comparison overlay after checking Imla'
          }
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
                      _wordIndex = 0;
                      _strokes.clear();
                      _imlaPeek = false;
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
        : (_paper == _PaperTheme.parchment
            ? const Color(0xFFF3E9CE)
            : const Color(0xFFF1F5F9));
    final Color uiFg = isDarkPaper ? Colors.white : const Color(0xFF0F172A);
    final double ghostOp = _effectiveGhostOpacity;
    final Color ghostColor = isDarkPaper
        ? Colors.white.withValues(alpha: ghostOp)
        : const Color(0xFF0F172A).withValues(alpha: ghostOp);

    final String ghostLabel = _mode == _KitabahMode.imla
        ? (_imlaPeek
            ? (_isId ? 'Sembunyi' : 'Hide')
            : (_isId ? 'Intip' : 'Peek'))
        : (_tracingGhostOpacity <= 0.0
            ? (_isId ? 'Kosong' : 'Blank')
            : '${(_tracingGhostOpacity * 100).round()}%');

    final String arabicText = _displayArabicText;
    final int totalWords = _currentWords.length;

    return Scaffold(
      backgroundColor: bgColor,
      body: SafeArea(
        child: Column(
          children: [
            // ── Compact Mode-Prayer-style Top Bar ──
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 6, 10, 2),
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
                          color:
                              const Color(0xFF10B981).withValues(alpha: 0.4),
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
                  if (_mode != _KitabahMode.lauh) ...[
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
                        _stopReplayToLive();
                        _wordByWordMode = !_wordByWordMode;
                        _wordIndex = 0;
                        _strokes.clear();
                        _imlaPeek = false;
                        _lastScore = null;
                        _lastFeedback = null;
                      }),
                    ),
                    const SizedBox(width: 5),
                    // Ghost opacity cycle / Imla' Peek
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
                  ],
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

            // ── 3 Quick Mode Tabs (1. Tracing, 2. Imla', 3. Papan Lauh) ──
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 2, 12, 6),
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
                      isDarkPaper: isDarkPaper,
                      uiFg: uiFg,
                    ),
                    _modeTab(
                      mode: _KitabahMode.imla,
                      label: "2. Imla'",
                      icon: Icons.hearing_rounded,
                      isDarkPaper: isDarkPaper,
                      uiFg: uiFg,
                    ),
                    _modeTab(
                      mode: _KitabahMode.lauh,
                      label: '3. Papan Lauh',
                      icon: Icons.dashboard_customize_rounded,
                      isDarkPaper: isDarkPaper,
                      uiFg: uiFg,
                    ),
                  ],
                ),
              ),
            ),

            // ── HUGE Full-Screen Writing Paper Canvas ──
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(10, 0, 10, 4),
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final size =
                        Size(constraints.maxWidth, constraints.maxHeight);
                    _lastCanvasSize = size;
                    final fontSize = _computeFontSize(size, arabicText);

                    final List<_KitabahStroke> strokesToPaint =
                        _strokes.isNotEmpty
                            ? _strokes
                            : (_isReplayActive
                                ? _buildDemoStrokes(size)
                                : const []);

                    final double? replayCutoff =
                        _isReplayActive ? _playbackTime : null;

                    return Stack(
                      children: [
                        Positioned.fill(
                          child: Container(
                            key: _canvasKey,
                            decoration: BoxDecoration(
                              color: bgColor,
                              borderRadius: BorderRadius.circular(20),
                              border: Border.all(
                                color: _mode == _KitabahMode.lauh
                                    ? const Color(0xFFD4A017)
                                        .withValues(alpha: 0.45)
                                    : (isDarkPaper
                                        ? Colors.white.withValues(alpha: 0.10)
                                        : Colors.black.withValues(alpha: 0.08)),
                                width: _mode == _KitabahMode.lauh ? 2.0 : 1.0,
                              ),
                            ),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(20),
                              child: GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                onPanStart: (d) {
                                  if (_isPlaying || _isReplayActive) {
                                    _stopReplayToLive();
                                  }
                                  _strokeStartWall = DateTime.now();
                                  // Compress idle gaps between strokes to 0.28s for crisp replay
                                  _strokeBaseTime = _strokes.isEmpty
                                      ? 0.0
                                      : _strokes.last.endTime + 0.28;
                                  final st = _KitabahStroke(
                                    points: [d.localPosition],
                                    timestamps: [_strokeBaseTime],
                                    color: _penColor,
                                    width: _penWidth,
                                  );
                                  setState(() {
                                    _activeStroke = st;
                                    _strokes.add(st);
                                    _playbackTime = _strokeBaseTime;
                                    _lastScore = null;
                                    _lastFeedback = null;
                                  });
                                },
                                onPanUpdate: (d) {
                                  if (_activeStroke == null) return;
                                  final double dt = _strokeStartWall == null
                                      ? 0.0
                                      : DateTime.now()
                                              .difference(_strokeStartWall!)
                                              .inMicroseconds /
                                          1e6;
                                  final double t = _strokeBaseTime + dt;
                                  setState(() {
                                    _activeStroke!.points.add(d.localPosition);
                                    _activeStroke!.timestamps.add(t);
                                    _playbackTime = t;
                                  });
                                },
                                onPanEnd: (_) {
                                  if (_activeStroke != null &&
                                      _activeStroke!.points.length == 1) {
                                    // Give single-tap dots a tiny duration so they appear cleanly on timeline
                                    _activeStroke!.timestamps[0] =
                                        _strokeBaseTime + 0.08;
                                  }
                                  _activeStroke = null;
                                  _strokeStartWall = null;
                                },
                                child: CustomPaint(
                                  size: size,
                                  painter: _KitabahPaperPainter(
                                    arabicText: arabicText,
                                    fontSize: fontSize,
                                    ghostColor: ghostColor,
                                    isDarkPaper: isDarkPaper,
                                    isLauhMode: _mode == _KitabahMode.lauh,
                                    strokes: strokesToPaint,
                                    replayTime: replayCutoff,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                        // Subtle Mode Hint Pill when canvas is empty & not replaying
                        if (_strokes.isEmpty && !_isReplayActive)
                          Positioned(
                            bottom: 12,
                            left: 16,
                            right: 16,
                            child: IgnorePointer(
                              child: Center(
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 12, vertical: 6),
                                  decoration: BoxDecoration(
                                    color: uiBg.withValues(alpha: 0.90),
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                  child: Text(
                                    switch (_mode) {
                                      _KitabahMode.tracing => _isId
                                          ? 'Tulis mengikuti bayangan, atau tekan ▶ untuk replay kaligrafi bawaan'
                                          : 'Trace the faint letters, or press ▶ to replay built-in calligraphy',
                                      _KitabahMode.imla => _isId
                                          ? 'Mode Imla\': Dengarkan suara Qori lalu tulis dari hafalan'
                                          : 'Imla\' Mode: Listen to the Qori and write from memory',
                                      _KitabahMode.lauh => _isId
                                          ? 'Papan Lauh: Tulis bebas atau tekan ▶ untuk lihat animasi goresan'
                                          : 'Lauh Board: Write freely or press ▶ to watch stroke replay',
                                    },
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      color: uiFg.withValues(alpha: 0.72),
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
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

            // ── Canvas Drawing Mode Player Bar (Play/Pause, Scrubber, Step Back/Forward, Speed 0.5x–2x) ──
            _buildPlayerBar(isDarkPaper: isDarkPaper, uiBg: uiBg, uiFg: uiFg),

            // ── Compact Bottom Calligraphy Dock ──
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 2, 12, 8),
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
                  if (_mode != _KitabahMode.lauh) ...[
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
            ),
          ],
        ),
      ),
    );
  }

  Widget _modeTab({
    required _KitabahMode mode,
    required String label,
    required IconData icon,
    required bool isDarkPaper,
    required Color uiFg,
  }) {
    final bool selected = _mode == mode;
    return Expanded(
      child: GestureDetector(
        onTap: () => _switchMode(mode),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 6),
          decoration: BoxDecoration(
            color: selected
                ? const Color(0xFF10B981)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(11),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                size: 14,
                color: selected ? Colors.white : uiFg.withValues(alpha: 0.72),
              ),
              const SizedBox(width: 4),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: selected ? Colors.white : uiFg.withValues(alpha: 0.80),
                    fontSize: 11.5,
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
      padding: const EdgeInsets.fromLTRB(10, 2, 10, 4),
      child: Container(
        padding: const EdgeInsets.fromLTRB(10, 6, 10, 6),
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
            // Row 1: Source badge + Stroke counter + Timestamp
            Row(
              children: [
                Container(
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
                    style: const TextStyle(
                      color: Color(0xFF10B981),
                      fontSize: 10,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  _isId
                      ? 'Goresan $strokeIdx/${strokes.length}'
                      : 'Stroke $strokeIdx/${strokes.length}',
                  style: TextStyle(
                    color: uiFg.withValues(alpha: 0.72),
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const Spacer(),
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
            const SizedBox(height: 2),
            // Row 2: Play/Pause, Step Back/Forward, Timeline Scrubber, Speed (0.5x – 2x)
            Row(
              children: [
                // Play / Pause button
                InkWell(
                  borderRadius: BorderRadius.circular(999),
                  onTap: _togglePlayPause,
                  child: Container(
                    width: 34,
                    height: 34,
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
                      size: 20,
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                // Step Back
                IconButton(
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints:
                      const BoxConstraints(minWidth: 30, minHeight: 30),
                  tooltip: _isId ? 'Goresan Sebelumnya' : 'Step Back',
                  onPressed: () => _stepStroke(-1),
                  icon: Icon(Icons.skip_previous_rounded,
                      size: 20, color: uiFg),
                ),
                // Step Forward
                IconButton(
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints:
                      const BoxConstraints(minWidth: 30, minHeight: 30),
                  tooltip: _isId ? 'Goresan Berikutnya' : 'Step Forward',
                  onPressed: () => _stepStroke(1),
                  icon: Icon(Icons.skip_next_rounded, size: 20, color: uiFg),
                ),
                // Timeline Scrubber
                Expanded(
                  child: SliderTheme(
                    data: SliderTheme.of(context).copyWith(
                      trackHeight: 3.5,
                      thumbShape:
                          const RoundSliderThumbShape(enabledThumbRadius: 6.5),
                      overlayShape:
                          const RoundSliderOverlayShape(overlayRadius: 13),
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
                // Speed selector (0.5x – 2x)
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
  final bool isLauhMode;
  final List<_KitabahStroke> strokes;
  final double? replayTime;

  _KitabahPaperPainter({
    required this.arabicText,
    required this.fontSize,
    required this.ghostColor,
    required this.isDarkPaper,
    required this.isLauhMode,
    required this.strokes,
    required this.replayTime,
  });

  @override
  void paint(Canvas canvas, Size size) {
    // 1. Subtle notebook baseline guides (or decorative Lauh frame)
    final linePaint = Paint()
      ..color = (isDarkPaper ? Colors.white : Colors.black)
          .withValues(alpha: isLauhMode ? 0.06 : 0.045)
      ..strokeWidth = 1.0;
    final double step = isLauhMode ? 76.0 : 64.0;
    for (double y = step; y < size.height; y += step) {
      canvas.drawLine(Offset(20, y), Offset(size.width - 20, y), linePaint);
    }

    if (isLauhMode) {
      final framePaint = Paint()
        ..color = const Color(0xFFD4A017).withValues(alpha: 0.25)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(10, 10, size.width - 20, size.height - 20),
          const Radius.circular(14),
        ),
        framePaint,
      );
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

    // 3. Smooth Calligraphic Strokes (full or interpolated up to replayTime)
    Offset? activePenTip;
    Color? activePenColor;

    for (final stroke in strokes) {
      if (stroke.points.isEmpty) continue;

      List<Offset> visiblePoints = stroke.points;
      if (replayTime != null) {
        final double cutoff = replayTime!;
        if (cutoff < stroke.startTime) {
          continue;
        }
        if (cutoff < stroke.endTime) {
          final List<Offset> partial = [];
          for (int i = 0; i < stroke.points.length; i++) {
            final double ti = stroke.timestamps[i];
            if (ti <= cutoff) {
              partial.add(stroke.points[i]);
            } else {
              if (i > 0) {
                final double prevT = stroke.timestamps[i - 1];
                final double span = math.max(0.0001, ti - prevT);
                final double frac = ((cutoff - prevT) / span).clamp(0.0, 1.0);
                final Offset interp = Offset.lerp(
                  stroke.points[i - 1],
                  stroke.points[i],
                  frac,
                )!;
                partial.add(interp);
              }
              break;
            }
          }
          if (partial.isEmpty) continue;
          visiblePoints = partial;
          activePenTip = partial.last;
          activePenColor = stroke.color;
        }
      }

      final paint = Paint()
        ..color = stroke.color
        ..strokeWidth = stroke.width
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..style = PaintingStyle.stroke;

      if (visiblePoints.length == 1) {
        canvas.drawCircle(
          visiblePoints.first,
          stroke.width * 0.55,
          Paint()..color = stroke.color,
        );
        continue;
      }

      final path = Path()
        ..moveTo(visiblePoints.first.dx, visiblePoints.first.dy);
      for (int i = 1; i < visiblePoints.length - 1; i++) {
        final p0 = visiblePoints[i];
        final p1 = visiblePoints[i + 1];
        final mid = Offset((p0.dx + p1.dx) / 2, (p0.dy + p1.dy) / 2);
        path.quadraticBezierTo(p0.dx, p0.dy, mid.dx, mid.dy);
      }
      path.lineTo(visiblePoints.last.dx, visiblePoints.last.dy);
      canvas.drawPath(path, paint);
    }

    // 4. Subtle glowing calligraphy nib indicator while replaying / scrubbing
    if (activePenTip != null && activePenColor != null) {
      canvas.drawCircle(
        activePenTip,
        12.0,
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
  }

  @override
  bool shouldRepaint(covariant _KitabahPaperPainter oldDelegate) => true;
}
