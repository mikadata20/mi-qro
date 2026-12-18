import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import '../audio/quran_audio_service.dart';
import '../core/app_state.dart';
import '../core/highlighting_controller.dart';
import '../core/platform_utils.dart';

enum _PenNibStyle {
  qalam,
  round,
}

class _KitabahStroke {
  final List<Offset> points;
  final List<double> timestamps;
  final Color color;
  final double width;
  final _PenNibStyle nibStyle;

  _KitabahStroke({
    required this.points,
    required this.timestamps,
    required this.color,
    required this.width,
    required this.nibStyle,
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

enum _TextChunkMode {
  ayah,
  phrase,
  word,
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
/// - 3 quick modes: 1. Tracing, 2. Imla', 3. Papan Lauh
/// - Auto-fit large Arabic guide text + A-/A+ scale + Ayah / Penggalan (phrase) / Kata
/// - 5 calligraphic Khat fonts (`HafsSmart`, `AmiriQuran`, `ArefRuqaa`, `Rakkas`, `ReemKufi`)
/// - True angled **Qalam** reed-pen chisel nib + Round pen option
/// - Full **Landscape** support (native orientation unlock + 90° rotate toggle for Safari/Rotation-Lock)
/// - Built-in calligraphy replay & user-stroke recording with Play/Pause,
///   Timeline Scrubber (per second), Step Back/Forward, and speed (0.5x – 2x)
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
  double _fontScale = 1.0; // 0.70 .. 1.80
  bool _forceRotatedLandscape = false;

  // Paper & ghost guide settings
  _PaperTheme _paper = _PaperTheme.white;
  double _tracingGhostOpacity = 0.24; // 0.36, 0.24, 0.10, 0.0
  bool _imlaPeek = false;

  // Pen state (Emerald, Gold, Black — matching calligraphy & harakat)
  _PenNibStyle _nibStyle = _PenNibStyle.qalam;
  Color _penColor = const Color(0xFF064E3B);
  double _penWidth = 10.0;
  final List<_KitabahStroke> _strokes = [];
  _KitabahStroke? _activeStroke;
  DateTime? _strokeStartWall;
  double _strokeBaseTime = 0.0;

  // Canvas Drawing Mode Player state
  late final Ticker _ticker;
  Duration _lastTickElapsed = Duration.zero;
  bool _isPlaying = false;
  bool _isReplayActive = false;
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

    if (!PlatformCapabilities.isWeb && !PlatformCapabilities.isDesktop) {
      unawaited(SystemChrome.setPreferredOrientations([
        DeviceOrientation.portraitUp,
        DeviceOrientation.landscapeLeft,
        DeviceOrientation.landscapeRight,
      ]));
    }
  }

  @override
  void dispose() {
    _ticker.dispose();
    unawaited(_audio.stop());
    unawaited(PlatformCapabilities.restoreDefaultAppOrientations());
    super.dispose();
  }

  bool get _isId => AppState.instance.isIndonesian;

  double get _effectiveGhostOpacity {
    switch (_mode) {
      case _KitabahMode.tracing:
        return _tracingGhostOpacity;
      case _KitabahMode.imla:
        return _imlaPeek ? 0.24 : 0.0;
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

  int get _totalChunks {
    final words = _currentWords;
    if (words.isEmpty) return 0;
    return switch (_chunkMode) {
      _TextChunkMode.ayah => 1,
      _TextChunkMode.phrase => (words.length / _wordsPerPhrase).ceil(),
      _TextChunkMode.word => words.length,
    };
  }

  String get _displayArabicText {
    final words = _currentWords;
    if (words.isEmpty) return '';
    switch (_chunkMode) {
      case _TextChunkMode.ayah:
        return words.join(' ');
      case _TextChunkMode.phrase:
        final total = _totalChunks;
        final int maxIdx = total > 0 ? total - 1 : 0;
        final int idx = _chunkIndex.clamp(0, maxIdx);
        final start = idx * _wordsPerPhrase;
        final end = math.min(words.length, start + _wordsPerPhrase);
        return words.sublist(start, end).join(' ');
      case _TextChunkMode.word:
        final idx = _chunkIndex.clamp(0, words.length - 1);
        return words[idx];
    }
  }

  /// Built-in graceful Arabic calligraphy sample strokes (normalized to canvas size)
  /// so pressing Play (▶) immediately replays smooth Qalam strokes even before drawing.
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
      _imlaPeek = false;
      _lastScore = null;
      _lastFeedback = null;
    });
  }

  void _adjustFontScale(double delta) {
    HapticFeedback.selectionClick();
    setState(() {
      _fontScale = (_fontScale + delta).clamp(0.75, 1.85);
    });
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
    // Web / Mobile Safari (works even when iOS Portrait Orientation Lock is active)
    setState(() {
      _forceRotatedLandscape = !_forceRotatedLandscape;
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
    final totalChunks = _totalChunks;
    if (_chunkMode != _TextChunkMode.ayah && totalChunks > 0) {
      final nextC = _chunkIndex + delta;
      if (nextC >= 0 && nextC < totalChunks) {
        setState(() {
          _stopReplayToLive();
          _chunkIndex = nextC;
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
      _chunkIndex = 0;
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

  /// Auto-fit the Arabic text to comfortably fill ~78% of the available writing sheet
  /// so fingers & styluses can trace large, clear calligraphic strokes.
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
            _imlaPeek = true;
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
                      _chunkIndex = 0;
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
    final int totalChunks = _totalChunks;
    final String chunkLabel = switch (_chunkMode) {
      _TextChunkMode.ayah => _isId ? 'Ayat' : 'Ayah',
      _TextChunkMode.phrase => _isId ? 'Penggalan' : 'Phrase',
      _TextChunkMode.word => _isId ? 'Kata' : 'Word',
    };

    final mqSize = MediaQuery.sizeOf(context);
    final bool naturalLandscape = mqSize.width > mqSize.height;
    final bool isLandscape = naturalLandscape || _forceRotatedLandscape;

    final Widget studioBody = Column(
      children: [
        // ── Top Bar ──
        _buildTopBar(
          isLandscape: isLandscape,
          isDarkPaper: isDarkPaper,
          uiBg: uiBg,
          uiFg: uiFg,
          chunkLabel: chunkLabel,
          totalChunks: totalChunks,
          ghostLabel: ghostLabel,
        ),

        // ── Portrait Mode Row: 3 Quick Tabs + Khat & Font-Size Strip ──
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
                    label: '3. Papan Lauh',
                    icon: Icons.dashboard_customize_rounded,
                    uiFg: uiFg,
                  ),
                ],
              ),
            ),
          ),
          // Khat style + Font size (A- / A+) + Nib (Qalam / Round) strip
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 0, 10, 4),
            child: Row(
              children: [
                if (_mode != _KitabahMode.lauh) ...[
                  _topMiniChip(
                    label: _khatStyle.shortLabel,
                    icon: Icons.auto_awesome_rounded,
                    bg: uiBg,
                    fg: uiFg,
                    onTap: _showKhatPicker,
                  ),
                  const SizedBox(width: 5),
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
                  const SizedBox(width: 5),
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
                ] else
                  const Spacer(),
                const Spacer(),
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
                      _nibStyle = _nibStyle == _PenNibStyle.qalam
                          ? _PenNibStyle.round
                          : _PenNibStyle.qalam;
                    });
                  },
                ),
              ],
            ),
          ),
        ],

        // ── HUGE Full-Screen Writing Paper Canvas ──
        Expanded(
          child: Padding(
            padding: EdgeInsets.fromLTRB(
                isLandscape ? 8 : 10, 0, isLandscape ? 8 : 10, 3),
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
                                ? const Color(0xFFD4A017).withValues(alpha: 0.45)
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
                              _strokeBaseTime = _strokes.isEmpty
                                  ? 0.0
                                  : _strokes.last.endTime + 0.28;
                              final st = _KitabahStroke(
                                points: [d.localPosition],
                                timestamps: [_strokeBaseTime],
                                color: _penColor,
                                width: _penWidth,
                                nibStyle: _nibStyle,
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
                                fontFamily: _khatStyle.fontFamily,
                                lineHeight:
                                    _khatStyle == _KhatStyle.ruqaa ? 1.85 : 1.72,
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
                        bottom: 10,
                        left: 16,
                        right: 16,
                        child: IgnorePointer(
                          child: Center(
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 12, vertical: 5),
                              decoration: BoxDecoration(
                                color: uiBg.withValues(alpha: 0.90),
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Text(
                                switch (_mode) {
                                  _KitabahMode.tracing => _isId
                                      ? 'Tulis dengan pena Qalam mengikuti bayangan, atau tekan ▶ untuk replay'
                                      : 'Trace with Qalam pen, or press ▶ for calligraphy replay',
                                  _KitabahMode.imla => _isId
                                      ? 'Mode Imla\': Dengarkan suara Qori lalu tulis dari hafalan'
                                      : 'Imla\' Mode: Listen to the Qori and write from memory',
                                  _KitabahMode.lauh => _isId
                                      ? 'Papan Lauh: Tulis bebas atau tekan ▶ untuk animasi goresan'
                                      : 'Lauh Board: Write freely or press ▶ for stroke replay',
                                },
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
                    // Floating Score Feedback Banner
                    if (_lastScore != null)
                      Positioned(
                        top: 10,
                        left: 16,
                        right: 16,
                        child: Center(
                          child: Container(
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
                                  color: Colors.black.withValues(alpha: 0.2),
                                  blurRadius: 10,
                                ),
                              ],
                            ),
                            child: Text(
                              '${_lastScore!}% • ${_lastFeedback ?? ""}',
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 12,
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

        // ── Bottom Player + Ink Controls (split into 2 rows in Portrait, 1 compact row in Landscape) ──
        if (isLandscape)
          _buildLandscapeBottomStrip(
            isDarkPaper: isDarkPaper,
            uiBg: uiBg,
            uiFg: uiFg,
          )
        else ...[
          _buildPlayerBar(isDarkPaper: isDarkPaper, uiBg: uiBg, uiFg: uiFg),
          _buildInkDock(isDarkPaper: isDarkPaper, uiBg: uiBg, uiFg: uiFg),
        ],
      ],
    );

    return Scaffold(
      backgroundColor: bgColor,
      body: SafeArea(
        child: _forceRotatedLandscape
            ? RotatedBox(quarterTurns: 1, child: studioBody)
            : studioBody,
      ),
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
  }) {
    return Padding(
      padding: EdgeInsets.fromLTRB(8, isLandscape ? 4 : 6, 8, 2),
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
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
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
                  Icon(Icons.keyboard_arrow_down_rounded,
                      size: 16, color: uiFg),
                ],
              ),
            ),
          ),
          if (isLandscape) ...[
            const SizedBox(width: 6),
            Expanded(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    // Inline mode tabs in Landscape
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
                        ],
                      ),
                    ),
                    const SizedBox(width: 6),
                    if (_mode != _KitabahMode.lauh) ...[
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
                      _topMiniChip(
                        label: chunkLabel,
                        icon: Icons.subject_rounded,
                        bg: uiBg,
                        fg: uiFg,
                        onTap: _cycleChunkMode,
                      ),
                      const SizedBox(width: 4),
                    ],
                  ],
                ),
              ),
            ),
          ] else
            const Spacer(),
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
          ],
          // Rotate / Landscape Canvas button
          IconButton(
            visualDensity: VisualDensity.compact,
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
            tooltip: _isId ? 'Putar Suara Qori' : 'Play Qori Audio',
            onPressed: () {
              unawaited(_audio.play(
                surah: _surah,
                ayah: _ayah,
                continuous: false,
              ));
            },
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
            // Player controls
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
            // Calligraphy tools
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
              onPressed: _clearCanvas,
              icon: const Icon(Icons.delete_outline_rounded,
                  size: 17, color: Color(0xFFEF4444)),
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
              constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
              onPressed: () => _stepPosition(1),
              icon: Icon(Icons.chevron_right_rounded, size: 20, color: uiFg),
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
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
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
          padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 6),
          decoration: BoxDecoration(
            color: selected ? const Color(0xFF10B981) : Colors.transparent,
            borderRadius: BorderRadius.circular(11),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                size: 13.5,
                color: selected ? Colors.white : uiFg.withValues(alpha: 0.72),
              ),
              const SizedBox(width: 4),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color:
                        selected ? Colors.white : uiFg.withValues(alpha: 0.80),
                    fontSize: 11,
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
    final bool selected = _penColor.toARGB32() == color.toARGB32();
    return GestureDetector(
      onTap: () {
        HapticFeedback.selectionClick();
        setState(() {
          _penColor = color;
          _penWidth =
              (color.toARGB32() == const Color(0xFFD4A017).toARGB32())
                  ? 7.5
                  : 10.5;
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
  // Traditional ~42-degree Arabic Qalam reed-pen chisel nib vector
  static final Offset _qalamUnit = Offset(math.cos(-0.73), math.sin(-0.73));

  final String arabicText;
  final String fontFamily;
  final double lineHeight;
  final double fontSize;
  final Color ghostColor;
  final bool isDarkPaper;
  final bool isLauhMode;
  final List<_KitabahStroke> strokes;
  final double? replayTime;

  _KitabahPaperPainter({
    required this.arabicText,
    required this.fontFamily,
    required this.lineHeight,
    required this.fontSize,
    required this.ghostColor,
    required this.isDarkPaper,
    required this.isLauhMode,
    required this.strokes,
    required this.replayTime,
  });

  @override
  void paint(Canvas canvas, Size size) {
    // 1. Subtle notebook baseline guides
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

    // 2. Large Calligraphic Ghost Text centered on the paper
    if (arabicText.isNotEmpty && ghostColor.a > 0.001) {
      final tp = TextPainter(
        text: TextSpan(
          text: arabicText,
          style: TextStyle(
            fontFamily: fontFamily,
            fontFamilyFallback: const ['HafsSmart', 'AmiriQuran'],
            fontSize: fontSize,
            height: lineHeight,
            color: ghostColor,
          ),
        ),
        textDirection: TextDirection.rtl,
        textAlign: TextAlign.center,
      )..layout(maxWidth: size.width - 34.0);

      final dx = (size.width - tp.width) / 2;
      final dy = (size.height - tp.height) / 2;
      tp.paint(canvas, Offset(dx, dy));
    }

    // 3. Calligraphic Strokes (Qalam angled nib or smooth Round nib)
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
                partial.add(Offset.lerp(
                  stroke.points[i - 1],
                  stroke.points[i],
                  frac,
                )!);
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

      if (stroke.nibStyle == _PenNibStyle.qalam) {
        _paintQalamStroke(canvas, visiblePoints, stroke.color, stroke.width);
      } else {
        _paintRoundStroke(canvas, visiblePoints, stroke.color, stroke.width);
      }
    }

    // 4. Subtle glowing calligraphy nib indicator while replaying / scrubbing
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
  }

  void _paintRoundStroke(
    Canvas canvas,
    List<Offset> points,
    Color color,
    double width,
  ) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = width
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;

    if (points.length == 1) {
      canvas.drawCircle(points.first, width * 0.55, Paint()..color = color);
      return;
    }

    final path = Path()..moveTo(points.first.dx, points.first.dy);
    for (int i = 1; i < points.length - 1; i++) {
      final p0 = points[i];
      final p1 = points[i + 1];
      final mid = Offset((p0.dx + p1.dx) / 2, (p0.dy + p1.dy) / 2);
      path.quadraticBezierTo(p0.dx, p0.dy, mid.dx, mid.dy);
    }
    path.lineTo(points.last.dx, points.last.dy);
    canvas.drawPath(path, paint);
  }

  void _paintQalamStroke(
    Canvas canvas,
    List<Offset> rawPoints,
    Color color,
    double nibWidth,
  ) {
    final fillPaint = Paint()
      ..color = color
      ..style = PaintingStyle.fill
      ..isAntiAlias = true;

    final Offset u = _qalamUnit * (nibWidth * 0.56);

    if (rawPoints.length == 1) {
      // Classic diamond Qalam dot (nuqta)
      final c = rawPoints.first;
      final perp = Offset(-u.dy, u.dx) * 0.62;
      final dot = Path()
        ..moveTo(c.dx + u.dx, c.dy + u.dy)
        ..lineTo(c.dx + perp.dx, c.dy + perp.dy)
        ..lineTo(c.dx - u.dx, c.dy - u.dy)
        ..lineTo(c.dx - perp.dx, c.dy - perp.dy)
        ..close();
      canvas.drawPath(dot, fillPaint);
      return;
    }

    // Smooth points via midpoint quadratic subdivision so the chisel ribbon curves cleanly
    final List<Offset> pts = [rawPoints.first];
    for (int i = 1; i < rawPoints.length - 1; i++) {
      final p0 = rawPoints[i];
      final p1 = rawPoints[i + 1];
      final mid = Offset((p0.dx + p1.dx) / 2, (p0.dy + p1.dy) / 2);
      final Offset q = Offset.lerp(pts.last, p0, 0.55)!;
      pts.add(q);
      pts.add(mid);
    }
    pts.add(rawPoints.last);

    // Thin razor core so strokes moving strictly parallel to the 42° nib never vanish
    final corePaint = Paint()
      ..color = color
      ..strokeWidth = math.max(1.8, nibWidth * 0.24)
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;

    final corePath = Path()..moveTo(pts.first.dx, pts.first.dy);
    final ribbon = Path();
    for (int i = 0; i < pts.length - 1; i++) {
      final a = pts[i];
      final b = pts[i + 1];
      corePath.lineTo(b.dx, b.dy);
      ribbon.moveTo(a.dx - u.dx, a.dy - u.dy);
      ribbon.lineTo(a.dx + u.dx, a.dy + u.dy);
      ribbon.lineTo(b.dx + u.dx, b.dy + u.dy);
      ribbon.lineTo(b.dx - u.dx, b.dy - u.dy);
      ribbon.close();
    }
    canvas.drawPath(corePath, corePaint);
    canvas.drawPath(ribbon, fillPaint);
  }

  @override
  bool shouldRepaint(covariant _KitabahPaperPainter oldDelegate) => true;
}
