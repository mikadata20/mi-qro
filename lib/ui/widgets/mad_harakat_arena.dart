import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:record/record.dart';

import '../../audio/quran_audio_service.dart';
import '../../audio/quran_timing_service.dart';
import '../../core/app_state.dart';
import '../../core/tv_cast_service.dart';

/// Recitation speed tier (Martabah al-Qira'ah) controlling duration per harakat.
enum QiraahTempo {
  tahqiq(
    label: 'Tahqiq',
    subId: 'Lambat • Belajar',
    subEn: 'Slow • Learning',
    msPerHarakat: 310.0,
  ),
  tadwir(
    label: 'Tadwir',
    subId: 'Sedang • Standar',
    subEn: 'Medium • Standard',
    msPerHarakat: 230.0,
  ),
  hadr(
    label: 'Hadr',
    subId: 'Cepat • Muraja\'ah',
    subEn: 'Fast • Review',
    msPerHarakat: 165.0,
  );

  final String label;
  final String subId;
  final String subEn;
  final double msPerHarakat;

  const QiraahTempo({
    required this.label,
    required this.subId,
    required this.subEn,
    required this.msPerHarakat,
  });
}

enum _MadSessionPhase {
  idle,
  standby,
  active,
  completed,
}

class MadDrill {
  final String id;
  final String titleId;
  final String titleEn;
  final String exampleAr;
  final String ref;
  final double targetMin;
  final double targetMax;
  final int surah;
  final int ayah;
  final int startWord;
  final int endWord;
  final Color color;
  final bool isGhunnah;

  const MadDrill({
    required this.id,
    required this.titleId,
    required this.titleEn,
    required this.exampleAr,
    required this.ref,
    required this.targetMin,
    required this.targetMax,
    required this.surah,
    required this.ayah,
    required this.startWord,
    required this.endWord,
    required this.color,
    this.isGhunnah = false,
  });

  double get targetCenter => (targetMin + targetMax) / 2.0;
}

class _EnvelopePoint {
  final double harakat;
  final double amp;
  final bool voiced;
  final bool isBreak;

  const _EnvelopePoint({
    required this.harakat,
    required this.amp,
    this.voiced = true,
    this.isBreak = false,
  });
}

enum _DiagnosisVerdict {
  perfect,
  inRange,
  tooShort,
  tooLong,
  interrupted,
}

class _MadDiagnosis {
  final double measuredHarakat;
  final int precisionScore;
  final int stabilityPct;
  final int breakCount;
  final _DiagnosisVerdict verdict;
  final String headline;
  final String tip;

  const _MadDiagnosis({
    required this.measuredHarakat,
    required this.precisionScore,
    required this.stabilityPct,
    required this.breakCount,
    required this.verdict,
    required this.headline,
    required this.tip,
  });
}

/// Interactive real-time Mad & Ghunnah Harakat training arena featuring:
/// - Scrolling real-time audio envelope visualizer with green Target Zone band
/// - Qori Ghost Curve overlay synced with Qori audio playback
/// - Continuous left-to-right fill-animation on beat boxes (1–6) with target glow
/// - Auto-Trigger Voice Activity Detection (Standby -> Active -> Auto-Stop)
/// - Martabah tempo selector (Tahqiq / Tadwir / Hadr)
/// - Instant post-recitation precision & stability diagnosis
/// - Haptic metronome pulse on each harakat beat boundary
class MadHarakatArena extends StatefulWidget {
  const MadHarakatArena({super.key});

  static const List<MadDrill> drills = [
    MadDrill(
      id: 'ghunnah2',
      titleId: 'Ghunnah • 2 Harakat',
      titleEn: 'Ghunnah • 2 Counts',
      exampleAr: 'إِنَّ ٱلْإِنسَٰنَ',
      ref: 'Al-Asr 103:2',
      targetMin: 1.7,
      targetMax: 2.3,
      surah: 103,
      ayah: 2,
      startWord: 0,
      endWord: 1,
      color: Color(0xFF10B981),
      isGhunnah: true,
    ),
    MadDrill(
      id: 'mad2',
      titleId: "Mad Thabi'i • 2 Harakat",
      titleEn: "Madd Tabi'i • 2 Counts",
      exampleAr: 'مَٰلِكِ يَوْمِ ٱلدِّينِ',
      ref: 'Al-Fatihah 1:4',
      targetMin: 1.7,
      targetMax: 2.4,
      surah: 1,
      ayah: 4,
      startWord: 0,
      endWord: 2,
      color: Color(0xFFF59E0B),
    ),
    MadDrill(
      id: 'mad45',
      titleId: 'Mad Wajib/Jaiz • 4–5 Harakat',
      titleEn: 'Madd Wajib/Jaiz • 4–5 Counts',
      exampleAr: 'إِنَّآ أَعْطَيْنَٰكَ',
      ref: 'Al-Kautsar 108:1',
      targetMin: 3.8,
      targetMax: 5.3,
      surah: 108,
      ayah: 1,
      startWord: 0,
      endWord: 1,
      color: Color(0xFFEF4444),
    ),
    MadDrill(
      id: 'mad6',
      titleId: 'Mad Lazim • 6 Harakat',
      titleEn: 'Madd Lazim • 6 Counts',
      exampleAr: 'وَلَا ٱلضَّآلِّينَ',
      ref: 'Al-Fatihah 1:7',
      targetMin: 5.5,
      targetMax: 6.5,
      surah: 1,
      ayah: 7,
      startWord: 7,
      endWord: 8,
      color: Color(0xFFDC2626),
    ),
  ];

  @override
  State<MadHarakatArena> createState() => _MadHarakatArenaState();
}

class _MadHarakatArenaState extends State<MadHarakatArena> {
  static const double _maxAxisWindow = 7.0;
  static const double _maxCapHarakat = 9.5;

  final QuranAudioService _quranAudio = QuranAudioService.instance;

  int _drillIdx = 0;
  QiraahTempo _tempo = QiraahTempo.tadwir;
  bool _hapticEnabled = true;
  bool _showGhostCurve = true;

  // Mic & VAD state
  _MadSessionPhase _phase = _MadSessionPhase.idle;
  AudioRecorder? _recorder;
  StreamSubscription<Uint8List>? _audioSub;
  Timer? _uiTickTimer;
  final Stopwatch _activeStopwatch = Stopwatch();
  final Stopwatch _standbyStopwatch = Stopwatch();

  double _liveRms = 0.0;
  double _smoothedAmp = 0.0;
  double _noiseFloor = 0.004;
  int _activeSampleRate = 16000;
  int _pcmChunksReceived = 0;
  bool _triedResumeOnSilence = false;

  int _onsetHoldMs = 0;
  int _voicedTotalMs = 0;
  int _currentSilenceMs = 0;
  int _breakCount = 0;
  bool _inGap = false;
  int _gapStartIdx = -1;

  double _currentHarakat = 0.0;
  double _lastVoicedHarakat = 0.0;
  int _lastHapticBeat = 0;
  double _standbyPulsePhase = 0.0;

  final List<_EnvelopePoint> _userPoints = [];
  final List<double> _voicedRmsHistory = [];
  _MadDiagnosis? _diagnosis;

  // Qori Ghost Curve state
  final Map<String, List<_EnvelopePoint>> _ghostCurveCache = {};
  bool _isPlayingQori = false;
  bool _qoriWaitingForAudio = false;
  double _qoriPlayProgress = 0.0; // 0.0 .. 1.0
  double _qoriPlayHarakat = 0.0;
  Timer? _qoriAnimTimer;
  Timer? _qoriFallbackTimer;
  final Stopwatch _qoriStopwatch = Stopwatch();
  int _qoriClipDurationMs = 1200;

  bool get _isId => AppState.instance.isIndonesian;
  MadDrill get _drill => MadHarakatArena.drills[_drillIdx];

  @override
  void initState() {
    super.initState();
    _quranAudio.isPlayingNotifier.addListener(_onQuranPlayingChanged);
    _broadcastTajweedToTv(
      harakat: 0.0,
      status: _isId
          ? 'Siap latihan • Tempo ${_tempo.label}'
          : 'Ready • ${_tempo.label} tempo',
      immediate: true,
    );
  }

  List<List<double>> _downsampleCurve(
    List<_EnvelopePoint> src,
    int maxPoints,
  ) {
    if (src.isEmpty) return const [];
    final int n = src.length;
    if (n <= maxPoints) {
      return [
        for (final p in src)
          [
            double.parse(p.harakat.toStringAsFixed(2)),
            double.parse(p.amp.toStringAsFixed(2)),
          ],
      ];
    }
    final List<List<double>> out = [];
    final double step = (n - 1) / (maxPoints - 1);
    for (int i = 0; i < maxPoints; i++) {
      final p = src[(i * step).round().clamp(0, n - 1)];
      out.add([
        double.parse(p.harakat.toStringAsFixed(2)),
        double.parse(p.amp.toStringAsFixed(2)),
      ]);
    }
    return out;
  }

  void _broadcastTajweedToTv({
    required double harakat,
    required String status,
    bool immediate = false,
  }) {
    if (!TvCastService.instance.isConnected) return;
    final d = _drill;
    final ghost = _ghostCurveCache.putIfAbsent(
      d.id,
      () => _buildQoriGhostCurve(d),
    );
    TvCastService.instance.broadcastTajweedDrill(
      title: _isId ? d.titleId : d.titleEn,
      arabic: d.exampleAr,
      ref: d.ref,
      targetMin: d.targetMin,
      targetMax: d.targetMax,
      harakat: harakat,
      status: status,
      userPoints: _downsampleCurve(_userPoints, 42),
      ghostPoints: _downsampleCurve(ghost, 28),
      precisionScore: _diagnosis?.precisionScore,
      stabilityPct: _diagnosis?.stabilityPct,
      tempoLabel: _tempo.label,
      immediate: immediate,
    );
  }

  @override
  void dispose() {
    _quranAudio.isPlayingNotifier.removeListener(_onQuranPlayingChanged);
    _qoriAnimTimer?.cancel();
    _qoriFallbackTimer?.cancel();
    _uiTickTimer?.cancel();
    unawaited(_stopMicSession(finalize: false));
    super.dispose();
  }

  void _onQuranPlayingChanged() {
    if (!mounted) return;
    if (_quranAudio.isPlaying && _isPlayingQori && _qoriWaitingForAudio) {
      _startQoriSweepAnimation();
    } else if (!_quranAudio.isPlaying &&
        _isPlayingQori &&
        !_qoriWaitingForAudio &&
        _qoriStopwatch.elapsedMilliseconds > 250) {
      _finishQoriAnimation();
    }
  }

  void _startQoriSweepAnimation() {
    if (!_isPlayingQori || !_qoriWaitingForAudio) return;
    _qoriWaitingForAudio = false;
    _qoriFallbackTimer?.cancel();
    _qoriFallbackTimer = null;
    _qoriAnimTimer?.cancel();
    _qoriStopwatch
      ..reset()
      ..start();

    final ghost = _ghostCurveCache[_drill.id] ?? const [];
    final double ghostEndHarakat =
        ghost.isNotEmpty ? ghost.last.harakat : _drill.targetCenter;

    _qoriAnimTimer = Timer.periodic(const Duration(milliseconds: 16), (_) {
      if (!mounted) return;
      final double t =
          (_qoriStopwatch.elapsedMilliseconds / _qoriClipDurationMs)
              .clamp(0.0, 1.0);
      setState(() {
        _qoriPlayProgress = t;
        _qoriPlayHarakat = t * ghostEndHarakat;
      });
      _broadcastTajweedToTv(
        harakat: _qoriPlayHarakat,
        status: _isId ? 'Memutar Contoh Qori...' : 'Playing Qori Example...',
      );
      if (t >= 1.0) {
        _finishQoriAnimation();
      }
    });
  }

  void _finishQoriAnimation() {
    _qoriWaitingForAudio = false;
    _qoriAnimTimer?.cancel();
    _qoriAnimTimer = null;
    _qoriFallbackTimer?.cancel();
    _qoriFallbackTimer = null;
    _qoriStopwatch.stop();
    if (!mounted) return;
    setState(() {
      _isPlayingQori = false;
      _qoriPlayProgress = 1.0;
      _qoriPlayHarakat = 0.0;
    });
  }

  /// Generates a realistic acoustic amplitude silhouette for the Qori's recitation
  /// aligned to the drill's harakat target so the user can visually shadow both
  /// length and breath steadiness.
  List<_EnvelopePoint> _buildQoriGhostCurve(MadDrill drill) {
    final double targetEnd = drill.targetCenter;
    const int steps = 72;
    final List<_EnvelopePoint> pts = [];

    // Slight deterministic micro-modulation seed per drill so each drill's
    // ghost curve reflects its syllable contour (Ghunnah vs Mad 2/4-5/6).
    final double seed = drill.id.hashCode.abs() % 17 * 0.37;

    for (int i = 0; i <= steps; i++) {
      final double u = i / steps; // 0.0 .. 1.0 across Qori sustain
      final double h = u * targetEnd;

      double amp;
      if (u < 0.08) {
        // Crisp consonant attack ramp
        amp = Curves.easeOut.transform(u / 0.08) * 0.78;
      } else if (u > 0.88) {
        // Gentle release taper right inside the green zone
        final double releaseU = (u - 0.88) / 0.12;
        amp = (1.0 - Curves.easeIn.transform(releaseU)) * 0.72;
      } else {
        // Sustained plateau with authentic breath/nasal micro-contour
        final double plateauU = (u - 0.08) / 0.80;
        final double breathArc = 0.76 + 0.10 * math.sin(plateauU * math.pi);
        final double vibrato = (drill.isGhunnah ? 0.035 : 0.045) *
            math.sin(plateauU * math.pi * (drill.targetMax > 4 ? 7.0 : 4.0) + seed);
        amp = (breathArc + vibrato).clamp(0.45, 0.92);
      }

      pts.add(_EnvelopePoint(harakat: h, amp: amp));
    }
    return pts;
  }

  Future<void> _playQoriExample() async {
    HapticFeedback.selectionClick();
    if (_phase == _MadSessionPhase.standby || _phase == _MadSessionPhase.active) {
      await _stopMicSession(finalize: false);
    }

    final drill = _drill;
    _ghostCurveCache.putIfAbsent(
      drill.id,
      () => _buildQoriGhostCurve(drill),
    );

    // Resolve authentic Husary clip duration from QuranTimingService if available
    int clipMs = (drill.targetCenter * _tempo.msPerHarakat).round().clamp(650, 3600);
    try {
      final surahTiming =
          await QuranTimingService.instance.ensureSurahLoaded(drill.surah);
      final ayahTiming = surahTiming?.getAyah(drill.ayah);
      if (ayahTiming != null && ayahTiming.words.isNotEmpty) {
        WordTiming? startW;
        WordTiming? endW;
        for (final w in ayahTiming.words) {
          if (w.wordIndex == drill.startWord) startW = w;
          if (w.wordIndex == drill.endWord) endW = w;
        }
        if (startW != null) {
          final int rawMs = (endW?.endMs ?? startW.endMs) - startW.startMs;
          if (rawMs >= 350 && rawMs <= 8000) {
            clipMs = rawMs;
          }
        }
      }
    } catch (_) {}

    if (!mounted) return;
    _qoriClipDurationMs = clipMs;
    _qoriAnimTimer?.cancel();
    _qoriFallbackTimer?.cancel();
    _qoriWaitingForAudio = true;

    setState(() {
      _showGhostCurve = true;
      _isPlayingQori = true;
      _qoriPlayProgress = 0.0;
      _qoriPlayHarakat = 0.0;
    });

    // Fallback in case audio playback starts immediately or is offline/unavailable
    _qoriFallbackTimer = Timer(const Duration(milliseconds: 550), () {
      if (mounted && _isPlayingQori && _qoriWaitingForAudio) {
        _startQoriSweepAnimation();
      }
    });

    unawaited(_quranAudio.playWord(
      surah: drill.surah,
      ayah: drill.ayah,
      wordIndex: drill.startWord,
      endWordIndex: drill.endWord,
    ));
  }

  double get _onsetThreshold =>
      math.max(0.009, _noiseFloor * 2.1).clamp(0.009, 0.022);

  double get _sustainThreshold =>
      math.max(0.005, _onsetThreshold * 0.55).clamp(0.005, 0.013);

  int get _autoStopSilenceMs => _drill.targetMax >= 4.0 ? 540 : 440;

  Future<void> _onMicButtonPressed() async {
    if (_phase == _MadSessionPhase.standby || _phase == _MadSessionPhase.active) {
      await _stopMicSession(finalize: _phase == _MadSessionPhase.active);
      return;
    }
    await _startMicStandby();
  }

  Future<void> _startMicStandby() async {
    HapticFeedback.selectionClick();
    if (_isPlayingQori) {
      _finishQoriAnimation();
    }
    if (_quranAudio.isPlaying) {
      try {
        await _quranAudio.stop();
      } catch (_) {}
    }

    try {
      final rec = AudioRecorder();
      // On Web, startStream invokes getUserMedia directly inside the user
      // gesture stack (avoiding a double getUserMedia call and keeping
      // AudioContext unlocked in Chrome/Safari). On native, check permission first.
      if (!kIsWeb) {
        final ok = await rec.hasPermission();
        if (!ok) {
          await rec.dispose();
          _showSnack(_isId ? 'Izin mikrofon diperlukan.' : 'Mic permission needed.');
          return;
        }
      }

      const configs = [
        (
          rate: 16000,
          cfg: RecordConfig(
            encoder: AudioEncoder.pcm16bits,
            sampleRate: 16000,
            numChannels: 1,
            autoGain: true,
            echoCancel: true,
            noiseSuppress: true,
            streamBufferSize: 1024,
          ),
        ),
        (
          rate: 44100,
          cfg: RecordConfig(
            encoder: AudioEncoder.pcm16bits,
            sampleRate: 44100,
            numChannels: 1,
            autoGain: true,
            echoCancel: true,
            noiseSuppress: true,
          ),
        ),
        (
          rate: 16000,
          cfg: RecordConfig(
            encoder: AudioEncoder.pcm16bits,
            sampleRate: 16000,
            numChannels: 1,
          ),
        ),
      ];

      Stream<Uint8List>? stream;
      int activeRate = 16000;
      for (int i = 0; i < configs.length; i++) {
        try {
          stream = await rec.startStream(configs[i].cfg);
          activeRate = configs[i].rate;
          break;
        } catch (_) {
          if (i == configs.length - 1) rethrow;
        }
      }

      if (stream == null) {
        await rec.dispose();
        _showSnack(_isId ? 'Stream mikrofon tidak tersedia.' : 'Mic stream unavailable.');
        return;
      }

      // On Web browsers (Chrome Mobile / Safari), AudioContext can initialize
      // suspended after async awaits; resuming wakes up AudioWorkletNode immediately.
      try {
        if (await rec.isPaused()) {
          await rec.resume();
        }
      } catch (_) {}

      _recorder = rec;
      _activeSampleRate = activeRate;
      _pcmChunksReceived = 0;
      _triedResumeOnSilence = false;
      _phase = _MadSessionPhase.standby;
      _liveRms = 0.0;
      _smoothedAmp = 0.0;
      _noiseFloor = 0.004;
      _onsetHoldMs = 0;
      _voicedTotalMs = 0;
      _currentSilenceMs = 0;
      _breakCount = 0;
      _inGap = false;
      _gapStartIdx = -1;
      _currentHarakat = 0.0;
      _lastVoicedHarakat = 0.0;
      _lastHapticBeat = 0;
      _standbyPulsePhase = 0.0;
      _userPoints.clear();
      _voicedRmsHistory.clear();
      _diagnosis = null;

      _activeStopwatch.reset();
      _standbyStopwatch
        ..reset()
        ..start();

      _audioSub = stream.listen(
        _onPcmChunk,
        onError: (Object err) {
          if (!mounted) return;
          _showSnack('Mic stream error: $err');
          unawaited(_stopMicSession(finalize: false));
        },
        onDone: () {
          if (!mounted) return;
          if (_phase == _MadSessionPhase.active) {
            unawaited(_stopMicSession(finalize: true));
          } else if (_phase == _MadSessionPhase.standby) {
            unawaited(_stopMicSession(finalize: false));
          }
        },
      );

      // 60fps UI ticker for silky beat-box fill animation, haptic metronome, and standby pulse
      _uiTickTimer?.cancel();
      _uiTickTimer = Timer.periodic(const Duration(milliseconds: 16), _onUiTick);

      _broadcastTajweedToTv(
        harakat: 0.0,
        status: _isId ? 'Standby • Mulai baca kapan saja...' : 'Standby • Start reciting...',
        immediate: true,
      );

      if (mounted) setState(() {});
    } catch (e) {
      _phase = _MadSessionPhase.idle;
      _showSnack(_isId ? 'Gagal membuka mic: $e' : 'Mic error: $e');
    }
  }

  void _onUiTick(Timer timer) {
    if (!mounted) return;
    if (_phase == _MadSessionPhase.standby) {
      // Auto-retry resuming a suspended Web AudioContext if no chunks arrived yet
      if (!_triedResumeOnSilence &&
          _pcmChunksReceived == 0 &&
          _standbyStopwatch.elapsedMilliseconds > 700) {
        _triedResumeOnSilence = true;
        final rec = _recorder;
        if (rec != null) {
          unawaited(rec.resume().catchError((_) {}));
        }
      }
      setState(() {
        _standbyPulsePhase =
            (_standbyStopwatch.elapsedMilliseconds % 1600) / 1600.0;
      });
      return;
    }

    if (_phase == _MadSessionPhase.active) {
      final double elapsedHarakat =
          (_activeStopwatch.elapsedMilliseconds / _tempo.msPerHarakat)
              .clamp(0.0, _maxCapHarakat);

      // Smoothly bridge the live curve tip at 60 FPS between incoming PCM frames
      if (_userPoints.isNotEmpty &&
          elapsedHarakat - _userPoints.last.harakat >= 0.045) {
        final bool currentlyVoiced = _currentSilenceMs < 140;
        _userPoints.add(_EnvelopePoint(
          harakat: elapsedHarakat,
          amp: currentlyVoiced
              ? _smoothedAmp.clamp(0.10, 1.0)
              : (_smoothedAmp * 0.45).clamp(0.03, 0.22),
          voiced: currentlyVoiced,
        ));
      }

      // Haptic metronome on every whole harakat beat crossing while voice is active
      if (_hapticEnabled && _currentSilenceMs < 180) {
        final int beatCrossed = elapsedHarakat.floor();
        if (beatCrossed > _lastHapticBeat && beatCrossed >= 1 && beatCrossed <= 7) {
          _lastHapticBeat = beatCrossed;
          if (beatCrossed >= _drill.targetMin.floor() &&
              beatCrossed <= _drill.targetMax.ceil()) {
            HapticFeedback.mediumImpact();
          } else if (beatCrossed > _drill.targetMax.ceil()) {
            HapticFeedback.heavyImpact();
          } else {
            HapticFeedback.selectionClick();
          }
        }
      }

      if (elapsedHarakat >= _maxCapHarakat) {
        unawaited(_stopMicSession(finalize: true));
        return;
      }

      setState(() {
        _currentHarakat = elapsedHarakat;
      });
      _broadcastTajweedToTv(
        harakat: elapsedHarakat,
        status: _isId
            ? 'Merekam • ${elapsedHarakat.toStringAsFixed(2)} Harakat'
            : 'Recording • ${elapsedHarakat.toStringAsFixed(2)} Counts',
      );
    }
  }

  void _onPcmChunk(Uint8List bytes) {
    if ((_phase != _MadSessionPhase.standby && _phase != _MadSessionPhase.active) ||
        bytes.length < 4) {
      return;
    }

    _pcmChunksReceived++;

    // Endian-safe & alignment-safe PCM16 little-endian decoding across Web/Android/iOS/Desktop
    final int totalSamples = bytes.length ~/ 2;
    if (totalSamples <= 0) return;
    final ByteData bd = ByteData.sublistView(bytes);
    final int stride = totalSamples > 512 ? 2 : 1;

    double sumSq = 0.0;
    double peak = 0.0;
    int count = 0;
    for (int i = 0; i < totalSamples; i += stride) {
      final double s = bd.getInt16(i * 2, Endian.little) / 32768.0;
      final double absS = s.abs();
      if (absS > peak) peak = absS;
      sumSq += s * s;
      count++;
    }
    final double rms = count > 0 ? math.sqrt(sumSq / count) : 0.0;
    final double energy = math.max(rms, peak * 0.45);
    final int chunkMs =
        ((totalSamples * 1000) / _activeSampleRate).round().clamp(1, 250);

    // Vivid perceptual envelope [0..1] so soft Ghunnah & normal tilawah draw clearly
    final double rawAmp =
        math.pow((energy * 7.5).clamp(0.0, 1.0), 0.58).toDouble();
    _smoothedAmp = _smoothedAmp * 0.35 + rawAmp * 0.65;
    _liveRms = energy;

    if (_phase == _MadSessionPhase.standby) {
      // Only adapt noise floor on genuinely quiet frames so immediate speech
      // never raises the threshold and blocks auto-trigger.
      if (energy < 0.011) {
        _noiseFloor = (_noiseFloor * 0.88 + energy * 0.12).clamp(0.003, 0.010);
      }

      // Ultra-responsive VAD voice onset detection
      if (energy >= _onsetThreshold) {
        _onsetHoldMs += chunkMs;
        if (_onsetHoldMs >= 20) {
          _triggerVoiceOnset(energy);
        }
      } else {
        _onsetHoldMs = math.max(0, _onsetHoldMs - chunkMs);
      }
      return;
    }

    // Active recording phase
    final double h = (_activeStopwatch.elapsedMilliseconds / _tempo.msPerHarakat)
        .clamp(0.0, _maxCapHarakat);
    final bool isVoiced = energy >= _sustainThreshold;

    if (isVoiced) {
      // If returning from a noticeable silence drop mid-utterance, flag it as a break
      if (_inGap && _currentSilenceMs >= 85 && _voicedTotalMs >= 100) {
        _breakCount++;
        if (_gapStartIdx >= 0 && _gapStartIdx < _userPoints.length) {
          for (int k = _gapStartIdx; k < _userPoints.length; k++) {
            final p = _userPoints[k];
            _userPoints[k] = _EnvelopePoint(
              harakat: p.harakat,
              amp: p.amp,
              voiced: false,
              isBreak: true,
            );
          }
        }
      }
      _inGap = false;
      _gapStartIdx = -1;
      _currentSilenceMs = 0;
      _voicedTotalMs += chunkMs;
      _lastVoicedHarakat = h;
      _voicedRmsHistory.add(energy);
      _userPoints.add(_EnvelopePoint(
        harakat: h,
        amp: _smoothedAmp.clamp(0.10, 1.0),
        voiced: true,
      ));
    } else {
      if (!_inGap) {
        _inGap = true;
        _gapStartIdx = _userPoints.length;
      }
      _currentSilenceMs += chunkMs;
      _userPoints.add(_EnvelopePoint(
        harakat: h,
        amp: (_smoothedAmp * 0.45).clamp(0.02, 0.24),
        voiced: false,
      ));

      // VAD auto-stop once trailing silence exceeds threshold after meaningful speech
      if (_voicedTotalMs >= 160 && _currentSilenceMs >= _autoStopSilenceMs) {
        unawaited(_stopMicSession(finalize: true));
      }
    }
  }

  void _triggerVoiceOnset(double rms) {
    _phase = _MadSessionPhase.active;
    _activeStopwatch
      ..reset()
      ..start();
    _voicedTotalMs = 40;
    _currentSilenceMs = 0;
    _lastHapticBeat = 0;
    _currentHarakat = 0.0;
    _lastVoicedHarakat = 0.05;
    _voicedRmsHistory
      ..clear()
      ..add(rms);
    _userPoints
      ..clear()
      ..add(const _EnvelopePoint(harakat: 0.0, amp: 0.12, voiced: true))
      ..add(_EnvelopePoint(
        harakat: 0.05,
        amp: _smoothedAmp.clamp(0.15, 1.0),
        voiced: true,
      ));

    if (_hapticEnabled) {
      HapticFeedback.lightImpact();
    }
    if (mounted) setState(() {});
  }

  Future<void> _stopMicSession({required bool finalize}) async {
    final bool wasActive = _phase == _MadSessionPhase.active;
    _uiTickTimer?.cancel();
    _uiTickTimer = null;
    _activeStopwatch.stop();
    _standbyStopwatch.stop();

    try {
      await _audioSub?.cancel();
    } catch (_) {}
    _audioSub = null;

    final rec = _recorder;
    _recorder = null;
    if (rec != null) {
      try {
        await rec.stop();
        await rec.dispose();
      } catch (_) {}
    }

    if (finalize && wasActive && _voicedTotalMs >= 120) {
      // Trim trailing silence points after the last voiced sample so the graph
      // ends crisply where the user's voice actually stopped.
      while (_userPoints.isNotEmpty && !_userPoints.last.voiced) {
        _userPoints.removeLast();
      }
      final double finalHarakat = _lastVoicedHarakat.clamp(0.1, _maxCapHarakat);
      _currentHarakat = finalHarakat;
      _diagnosis = _computeDiagnosis(finalHarakat);
      _phase = _MadSessionPhase.completed;
      _broadcastTajweedToTv(
        harakat: finalHarakat,
        status: _diagnosis!.headline,
        immediate: true,
      );
      if (_hapticEnabled) {
        if (_diagnosis!.verdict == _DiagnosisVerdict.perfect ||
            _diagnosis!.verdict == _DiagnosisVerdict.inRange) {
          HapticFeedback.mediumImpact();
        } else {
          HapticFeedback.lightImpact();
        }
      }
    } else {
      _phase = _MadSessionPhase.idle;
      _currentHarakat = 0.0;
    }

    _liveRms = 0.0;
    _smoothedAmp = 0.0;
    if (mounted) setState(() {});
  }

  _MadDiagnosis _computeDiagnosis(double measured) {
    final drill = _drill;
    final bool inRange =
        measured >= drill.targetMin && measured <= drill.targetMax;
    final double center = drill.targetCenter;
    final double halfSpan = math.max(0.15, (drill.targetMax - drill.targetMin) / 2.0);

    // 1. Breath stability from voiced RMS coefficient of variation
    double stability = 88.0;
    if (_voicedRmsHistory.length >= 6) {
      final int trim = (_voicedRmsHistory.length * 0.12).floor();
      final core = _voicedRmsHistory.sublist(
        trim,
        math.max(trim + 1, _voicedRmsHistory.length - trim),
      );
      final double mean = core.reduce((a, b) => a + b) / core.length;
      if (mean > 0.001) {
        double varSum = 0.0;
        for (final v in core) {
          final d = v - mean;
          varSum += d * d;
        }
        final double std = math.sqrt(varSum / core.length);
        final double cv = std / mean;
        stability = ((1.0 - cv * 1.1) * 100.0).clamp(35.0, 99.0);
      }
    }
    stability = (stability - (_breakCount * 18.0)).clamp(25.0, 99.0);

    // 2. Precision score (0..100)
    double score;
    if (inRange) {
      final double normDist = ((measured - center).abs() / halfSpan).clamp(0.0, 1.0);
      score = 100.0 - (normDist * 12.0);
    } else {
      final double outsideDist = measured < drill.targetMin
          ? (drill.targetMin - measured)
          : (measured - drill.targetMax);
      score = (84.0 - (outsideDist * 28.0)).clamp(15.0, 84.0);
    }
    score = (score - (_breakCount * 15.0)).clamp(10.0, 100.0);

    final String hStr = measured.toStringAsFixed(2);
    final String soundNounId = drill.isGhunnah ? 'dengung' : 'aliran mad';
    final String soundNounEn = drill.isGhunnah ? 'nasal ghunnah' : 'madd sustain';

    _DiagnosisVerdict verdict;
    String headline;
    String tip;

    if (inRange && _breakCount > 0) {
      verdict = _DiagnosisVerdict.interrupted;
      headline = _isId
          ? '$hStr Harakat — Durasi pas, tapi sempat terputus'
          : '$hStr Counts — Good length, but voice broke mid-way';
      tip = _isId
          ? 'Terdeteksi jeda di tengah — pastikan $soundNounId mengalir stabil tanpa putus.'
          : 'Mid-recitation pause detected — keep your $soundNounEn steady without breaking.';
    } else if (inRange) {
      final bool nearPerfect = score >= 94;
      verdict =
          nearPerfect ? _DiagnosisVerdict.perfect : _DiagnosisVerdict.inRange;
      headline = nearPerfect
          ? (_isId
              ? '$hStr Harakat — Sangat Pas!'
              : '$hStr Counts — Spot On!')
          : (_isId
              ? '$hStr Harakat — Tepat Sasaran!'
              : '$hStr Counts — Right in Target Zone!');
      tip = _isId
          ? 'Presisi ${score.round()}% dengan kestabilan napas ${stability.round()}% pada tempo ${_tempo.label}.'
          : '${score.round()}% precision & ${stability.round()}% breath stability at ${_tempo.label} tempo.';
    } else if (measured < drill.targetMin) {
      verdict = _DiagnosisVerdict.tooShort;
      final double deficit = (center - measured).clamp(0.5, 6.0);
      final int beatsNeeded = math.max(1, deficit.round());
      headline = _isId
          ? '$hStr Harakat — Kurang panjang, tahan $beatsNeeded ketukan lagi.'
          : '$hStr Counts — Too short, hold ~$beatsNeeded more beat${beatsNeeded > 1 ? "s" : ""}.';
      tip = _breakCount > 0
          ? (_isId
              ? 'Terdeteksi jeda di tengah — pastikan $soundNounId tidak terputus lalu tahan hingga pita hijau.'
              : 'Mid-pause detected — keep $soundNounEn unbroken until entering the green target band.')
          : (_isId
              ? 'Target ${drill.targetMin.toStringAsFixed(1)}–${drill.targetMax.toStringAsFixed(1)} Harakat. Putar Contoh Qori untuk melihat bayangan panjangnya.'
              : 'Target is ${drill.targetMin.toStringAsFixed(1)}–${drill.targetMax.toStringAsFixed(1)} counts. Play Qori to shadow the ghost curve.');
    } else {
      verdict = _DiagnosisVerdict.tooLong;
      final double excess = (measured - center).clamp(0.5, 6.0);
      final int beatsOver = math.max(1, excess.round());
      headline = _isId
          ? '$hStr Harakat — Sedikit bablas (~$beatsOver ketukan lebih).'
          : '$hStr Counts — Slightly too long (~$beatsOver beat${beatsOver > 1 ? "s" : ""} over).';
      tip = _breakCount > 0
          ? (_isId
              ? 'Terdeteksi jeda di tengah dan durasi melewati target — ikuti getaran ketukan agar lebih presisi.'
              : 'Break detected and duration overshot target — follow the haptic pulse for tighter control.')
          : (_isId
              ? 'Lepaskan bacaan tepat saat grafik berada di dalam pita hijau (${drill.targetMin.toStringAsFixed(1)}–${drill.targetMax.toStringAsFixed(1)} Harakat).'
              : 'Release smoothly inside the green band (${drill.targetMin.toStringAsFixed(1)}–${drill.targetMax.toStringAsFixed(1)} counts).');
    }

    return _MadDiagnosis(
      measuredHarakat: measured,
      precisionScore: score.round(),
      stabilityPct: stability.round(),
      breakCount: _breakCount,
      verdict: verdict,
      headline: headline,
      tip: tip,
    );
  }

  void _selectDrill(int index) {
    if (_drillIdx == index) return;
    HapticFeedback.selectionClick();
    if (_isPlayingQori) {
      _finishQoriAnimation();
      unawaited(_quranAudio.stop());
    }
    unawaited(_stopMicSession(finalize: false));
    setState(() {
      _drillIdx = index;
      _userPoints.clear();
      _diagnosis = null;
      _currentHarakat = 0.0;
      _lastVoicedHarakat = 0.0;
      _breakCount = 0;
    });
    _broadcastTajweedToTv(
      harakat: 0.0,
      status: _isId
          ? 'Target ${_drill.targetMin.toStringAsFixed(1)}–${_drill.targetMax.toStringAsFixed(1)} Harakat'
          : 'Target ${_drill.targetMin.toStringAsFixed(1)}–${_drill.targetMax.toStringAsFixed(1)} Counts',
      immediate: true,
    );
  }

  void _selectTempo(QiraahTempo tempo) {
    if (_tempo == tempo) return;
    HapticFeedback.selectionClick();
    if (_phase == _MadSessionPhase.active) {
      unawaited(_stopMicSession(finalize: false));
    }
    setState(() {
      _tempo = tempo;
      _diagnosis = null;
      _userPoints.clear();
      _currentHarakat = 0.0;
    });
  }

  void _showSnack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  @override
  Widget build(BuildContext context) {
    final isDark = AppState.instance.isDarkMode;
    final card = isDark ? const Color(0xFF0E1F19) : Colors.white;
    final fg = isDark ? Colors.white : const Color(0xFF0F172A);
    final sub = isDark ? const Color(0xFF94A3B8) : const Color(0xFF475569);

    final drill = _drill;
    final double displayHarakat =
        _isPlayingQori ? _qoriPlayHarakat : _currentHarakat;
    final bool inRange = displayHarakat >= drill.targetMin &&
        displayHarakat <= drill.targetMax;
    final bool overRange = displayHarakat > drill.targetMax;
    final List<_EnvelopePoint> ghostPoints =
        _ghostCurveCache[drill.id] ?? const [];

    final Color borderAccent = _isPlayingQori
        ? const Color(0xFF38BDF8)
        : (inRange
            ? const Color(0xFF10B981)
            : (overRange ? const Color(0xFFF97316) : drill.color));

    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 28),
      children: [
        // 1. Drill Selector Chips
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (int i = 0; i < MadHarakatArena.drills.length; i++)
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ChoiceChip(
                    selected: _drillIdx == i,
                    label: Text(
                      _isId
                          ? MadHarakatArena.drills[i].titleId
                          : MadHarakatArena.drills[i].titleEn,
                    ),
                    selectedColor: MadHarakatArena.drills[i].color,
                    labelStyle: TextStyle(
                      color: _drillIdx == i ? Colors.white : fg,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w800,
                    ),
                    onSelected: (_) => _selectDrill(i),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 10),

        // 2. Martabah Tempo Selector + Haptic Metronome Toggle
        _buildTempoAndHapticBar(isDark: isDark, card: card, fg: fg, sub: sub),
        const SizedBox(height: 12),

        // 3. Main Interactive Arena Card
        Container(
          padding: const EdgeInsets.fromLTRB(16, 18, 16, 16),
          decoration: BoxDecoration(
            color: card,
            borderRadius: BorderRadius.circular(22),
            border: Border.all(
              color: borderAccent.withValues(alpha: 0.45),
              width: 1.5,
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: isDark ? 0.25 : 0.06),
                blurRadius: 16,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: Column(
            children: [
              // Arabic prompt with clean vertical clearance above the reference label
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: Text(
                  drill.exampleAr,
                  textDirection: TextDirection.rtl,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontFamily: 'AmiriQuran',
                    fontFamilyFallback: const ['HafsSmart'],
                    color: fg,
                    fontSize: 36,
                    height: 1.55,
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                decoration: BoxDecoration(
                  color: fg.withValues(alpha: isDark ? 0.07 : 0.045),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  '${drill.ref}  •  Target: ${drill.targetMin.toStringAsFixed(1)}–${drill.targetMax.toStringAsFixed(1)} Harakat',
                  style: TextStyle(
                    color: sub,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              const SizedBox(height: 16),

              // 4. Fill-Animated Harakat Beat Boxes (1–6) with target glow
              _buildAnimatedBeatBoxes(
                drill: drill,
                displayHarakat: displayHarakat,
                inRange: inRange,
                isQoriPreview: _isPlayingQori,
                isDark: isDark,
                fg: fg,
              ),
              const SizedBox(height: 14),

              // 5. Real-Time Scrolling Envelope + Green Target Zone + Qori Ghost Curve
              _buildEnvelopeVisualizerCard(
                drill: drill,
                ghostPoints: ghostPoints,
                displayHarakat: displayHarakat,
                inRange: inRange,
                isDark: isDark,
                fg: fg,
                sub: sub,
              ),
              const SizedBox(height: 12),

              // 6. Live Phase / Standby / Instant Diagnosis Panel
              _buildStatusOrDiagnosisPanel(
                drill: drill,
                displayHarakat: displayHarakat,
                inRange: inRange,
                isDark: isDark,
                fg: fg,
                sub: sub,
              ),
              const SizedBox(height: 16),

              // 7. Action Buttons: Contoh Qori & Auto-VAD Mic Test
              Row(
                children: [
                  Expanded(
                    flex: 10,
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        side: BorderSide(
                          color: _isPlayingQori
                              ? const Color(0xFF38BDF8)
                              : fg.withValues(alpha: 0.22),
                        ),
                        foregroundColor:
                            _isPlayingQori ? const Color(0xFF38BDF8) : fg,
                      ),
                      onPressed: _playQoriExample,
                      icon: Icon(
                        _isPlayingQori
                            ? Icons.graphic_eq_rounded
                            : Icons.volume_up_rounded,
                        size: 19,
                      ),
                      label: Text(
                        _isPlayingQori
                            ? (_isId ? 'Qori...' : 'Qori...')
                            : (_isId ? 'Contoh Qori' : 'Play Qori'),
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 12,
                    child: _buildPrimaryMicButton(),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildTempoAndHapticBar({
    required bool isDark,
    required Color card,
    required Color fg,
    required Color sub,
  }) {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: card,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: fg.withValues(alpha: 0.10)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.speed_rounded, size: 15, color: sub),
              const SizedBox(width: 6),
              Text(
                _isId ? 'Tempo Bacaan (Martabah)' : 'Recitation Tempo (Martabah)',
                style: TextStyle(
                  color: sub,
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const Spacer(),
              InkWell(
                borderRadius: BorderRadius.circular(999),
                onTap: () {
                  setState(() => _hapticEnabled = !_hapticEnabled);
                  if (_hapticEnabled) HapticFeedback.selectionClick();
                },
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                  decoration: BoxDecoration(
                    color: _hapticEnabled
                        ? const Color(0xFF10B981).withValues(alpha: 0.15)
                        : fg.withValues(alpha: 0.06),
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(
                      color: _hapticEnabled
                          ? const Color(0xFF10B981).withValues(alpha: 0.45)
                          : Colors.transparent,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        _hapticEnabled
                            ? Icons.vibration_rounded
                            : Icons.smartphone_rounded,
                        size: 13,
                        color: _hapticEnabled ? const Color(0xFF10B981) : sub,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        _isId
                            ? (_hapticEnabled ? 'Metronom Getar' : 'Getar Off')
                            : (_hapticEnabled ? 'Haptic On' : 'Haptic Off'),
                        style: TextStyle(
                          color: _hapticEnabled ? const Color(0xFF10B981) : sub,
                          fontSize: 10.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              for (int i = 0; i < QiraahTempo.values.length; i++) ...[
                if (i > 0) const SizedBox(width: 6),
                Expanded(
                  child: _buildTempoPill(
                    tempo: QiraahTempo.values[i],
                    selected: _tempo == QiraahTempo.values[i],
                    isDark: isDark,
                    fg: fg,
                    sub: sub,
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildTempoPill({
    required QiraahTempo tempo,
    required bool selected,
    required bool isDark,
    required Color fg,
    required Color sub,
  }) {
    const Color accent = Color(0xFF10B981);
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: () => _selectTempo(tempo),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 7),
        decoration: BoxDecoration(
          color: selected
              ? accent.withValues(alpha: isDark ? 0.22 : 0.14)
              : fg.withValues(alpha: 0.04),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: selected ? accent : fg.withValues(alpha: 0.08),
            width: selected ? 1.3 : 1.0,
          ),
        ),
        child: Column(
          children: [
            Text(
              tempo.label,
              style: TextStyle(
                color: selected ? accent : fg,
                fontSize: 12,
                fontWeight: FontWeight.w900,
              ),
            ),
            const SizedBox(height: 1),
            Text(
              _isId ? tempo.subId : tempo.subEn,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: selected ? accent.withValues(alpha: 0.9) : sub,
                fontSize: 9.5,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildAnimatedBeatBoxes({
    required MadDrill drill,
    required double displayHarakat,
    required bool inRange,
    required bool isQoriPreview,
    required bool isDark,
    required Color fg,
  }) {
    final int targetEndBeat = drill.targetMax.ceil().clamp(1, 6);
    final int targetStartBeat = drill.targetMin.floor().clamp(1, 6);

    return Row(
      children: List.generate(6, (idx) {
        final int beat = idx + 1;
        final double fill = (displayHarakat - idx).clamp(0.0, 1.0);
        final bool isTargetBeat = beat <= targetEndBeat;
        final bool isGoalZoneBeat =
            beat >= targetStartBeat && beat <= targetEndBeat;
        final bool isActiveFilling = fill > 0.02 && fill < 0.99;
        final bool isOvershoot = !isQoriPreview &&
            displayHarakat > drill.targetMax &&
            beat > targetEndBeat &&
            fill > 0;
        final bool shouldGlow = !isQoriPreview &&
            inRange &&
            fill > 0.05 &&
            (isGoalZoneBeat || isActiveFilling);

        final Color fillPrimary = isQoriPreview
            ? const Color(0xFF0EA5E9)
            : (isOvershoot
                ? const Color(0xFFF97316)
                : (inRange ? const Color(0xFF10B981) : drill.color));
        final Color fillSecondary = isQoriPreview
            ? const Color(0xFF38BDF8)
            : (isOvershoot
                ? const Color(0xFFEF4444)
                : (inRange
                    ? const Color(0xFF34D399)
                    : drill.color.withValues(alpha: 0.80)));

        final Color trackBg = isTargetBeat
            ? drill.color.withValues(alpha: isDark ? 0.14 : 0.10)
            : fg.withValues(alpha: isDark ? 0.07 : 0.05);

        final Color borderColor = shouldGlow
            ? const Color(0xFF10B981)
            : (isOvershoot
                ? const Color(0xFFF97316)
                : (isActiveFilling
                    ? fillPrimary
                    : (isTargetBeat
                        ? drill.color.withValues(alpha: 0.50)
                        : fg.withValues(alpha: 0.10))));

        return Expanded(
          child: Padding(
            padding: EdgeInsets.only(left: idx == 0 ? 0 : 6),
            child: AnimatedScale(
              scale: (isActiveFilling || shouldGlow) ? 1.04 : 1.0,
              duration: const Duration(milliseconds: 110),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 140),
                height: 50,
                decoration: BoxDecoration(
                  color: trackBg,
                  borderRadius: BorderRadius.circular(13),
                  border: Border.all(
                    color: borderColor,
                    width: (shouldGlow || isActiveFilling) ? 1.8 : 1.1,
                  ),
                  boxShadow: shouldGlow
                      ? [
                          BoxShadow(
                            color: const Color(0xFF10B981)
                                .withValues(alpha: 0.45),
                            blurRadius: 12,
                            spreadRadius: 0.5,
                          ),
                        ]
                      : null,
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(11.5),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      // Continuous left-to-right progress fill inside the beat box
                      if (fill > 0.001)
                        Align(
                          alignment: Alignment.centerLeft,
                          child: FractionallySizedBox(
                            widthFactor: fill,
                            heightFactor: 1.0,
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  begin: Alignment.centerLeft,
                                  end: Alignment.centerRight,
                                  colors: [fillPrimary, fillSecondary],
                                ),
                              ),
                            ),
                          ),
                        ),
                      // Subtle target zone indicator dot at top-right of target beats
                      if (isGoalZoneBeat)
                        Positioned(
                          top: 4,
                          right: 5,
                          child: Container(
                            width: 5,
                            height: 5,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: fill > 0.6
                                  ? Colors.white.withValues(alpha: 0.9)
                                  : const Color(0xFF10B981)
                                      .withValues(alpha: 0.85),
                            ),
                          ),
                        ),
                      Center(
                        child: Text(
                          '$beat',
                          style: TextStyle(
                            color: fill > 0.52 ? Colors.white : fg,
                            fontSize: 16,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      }),
    );
  }

  Widget _buildEnvelopeVisualizerCard({
    required MadDrill drill,
    required List<_EnvelopePoint> ghostPoints,
    required double displayHarakat,
    required bool inRange,
    required bool isDark,
    required Color fg,
    required Color sub,
  }) {
    final bool hasGhost = ghostPoints.isNotEmpty;
    final String liveReadout =
        '${displayHarakat.toStringAsFixed(2)} ${_isId ? "Harakat" : "Counts"}';

    return Container(
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF07130F) : const Color(0xFFF1F5F9),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: inRange
              ? const Color(0xFF10B981).withValues(alpha: 0.55)
              : fg.withValues(alpha: 0.10),
        ),
      ),
      child: Column(
        children: [
          // Top compact legend & live readout header
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 8, 10, 4),
            child: Row(
              children: [
                _legendDot(
                  color: const Color(0xFF10B981),
                  label: _isId ? 'Zona Target' : 'Target Zone',
                  textColor: sub,
                ),
                const SizedBox(width: 10),
                if (hasGhost)
                  InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: () =>
                        setState(() => _showGhostCurve = !_showGhostCurve),
                    child: Opacity(
                      opacity: _showGhostCurve ? 1.0 : 0.45,
                      child: _legendDot(
                        color: const Color(0xFF38BDF8),
                        label: _isId ? 'Bayangan Qori' : 'Qori Ghost',
                        textColor: sub,
                        dashed: true,
                      ),
                    ),
                  )
                else
                  Text(
                    _isId
                        ? 'Putar Qori utk bayangan'
                        : 'Play Qori for ghost curve',
                    style: TextStyle(
                      color: sub.withValues(alpha: 0.7),
                      fontSize: 10,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                const Spacer(),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(
                    color: (inRange ? const Color(0xFF10B981) : drill.color)
                        .withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    liveReadout,
                    style: TextStyle(
                      color: inRange ? const Color(0xFF10B981) : drill.color,
                      fontSize: 11,
                      fontWeight: FontWeight.w900,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ],
            ),
          ),

          // Real-Time Scrolling Envelope + Target Zone + Qori Ghost Curve Canvas
          SizedBox(
            height: 122,
            width: double.infinity,
            child: ClipRRect(
              borderRadius: const BorderRadius.vertical(
                bottom: Radius.circular(15),
              ),
              child: CustomPaint(
                painter: _MadEnvelopePainter(
                  isDark: isDark,
                  drill: drill,
                  userPoints: _userPoints,
                  ghostPoints: _showGhostCurve ? ghostPoints : const [],
                  qoriPlayProgress: _isPlayingQori ? _qoriPlayProgress : 1.0,
                  isPlayingQori: _isPlayingQori,
                  currentHarakat: displayHarakat,
                  phase: _phase,
                  liveRms: _liveRms,
                  standbyPulse: _standbyPulsePhase,
                  maxWindowHarakat: _maxAxisWindow,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _legendDot({
    required Color color,
    required String label,
    required Color textColor,
    bool dashed = false,
  }) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: dashed ? 12 : 8,
          height: dashed ? 2.5 : 8,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(99),
          ),
        ),
        const SizedBox(width: 4),
        Text(
          label,
          style: TextStyle(
            color: textColor,
            fontSize: 10,
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    );
  }

  Widget _buildStatusOrDiagnosisPanel({
    required MadDrill drill,
    required double displayHarakat,
    required bool inRange,
    required bool isDark,
    required Color fg,
    required Color sub,
  }) {
    // Completed -> Show Rich Instant Diagnosis Card
    if (_phase == _MadSessionPhase.completed && _diagnosis != null) {
      final diag = _diagnosis!;
      final Color accent;
      final IconData icon;
      switch (diag.verdict) {
        case _DiagnosisVerdict.perfect:
        case _DiagnosisVerdict.inRange:
          accent = const Color(0xFF10B981);
          icon = Icons.verified_rounded;
          break;
        case _DiagnosisVerdict.interrupted:
          accent = const Color(0xFFF59E0B);
          icon = Icons.graphic_eq_rounded;
          break;
        case _DiagnosisVerdict.tooShort:
          accent = const Color(0xFFF59E0B);
          icon = Icons.hourglass_bottom_rounded;
          break;
        case _DiagnosisVerdict.tooLong:
          accent = const Color(0xFFF97316);
          icon = Icons.warning_amber_rounded;
          break;
      }

      return Container(
        width: double.infinity,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: accent.withValues(alpha: isDark ? 0.14 : 0.10),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: accent.withValues(alpha: 0.45)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, color: accent, size: 19),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    diag.headline,
                    style: TextStyle(
                      color: fg,
                      fontSize: 13,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: accent,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    '${diag.precisionScore}%',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 11,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              diag.tip,
              style: TextStyle(
                color: sub,
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                height: 1.35,
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                _metricChip(
                  icon: Icons.air_rounded,
                  label: _isId
                      ? 'Stabilitas ${diag.stabilityPct}%'
                      : 'Stability ${diag.stabilityPct}%',
                  color: diag.stabilityPct >= 75
                      ? const Color(0xFF10B981)
                      : const Color(0xFFF59E0B),
                  fg: fg,
                ),
                _metricChip(
                  icon: diag.breakCount == 0
                      ? Icons.link_rounded
                      : Icons.link_off_rounded,
                  label: diag.breakCount == 0
                      ? (_isId ? 'Napas Utuh' : 'Unbroken')
                      : (_isId
                          ? '${diag.breakCount}x Jeda Tengah'
                          : '${diag.breakCount}x Mid Break'),
                  color: diag.breakCount == 0
                      ? const Color(0xFF10B981)
                      : const Color(0xFFEF4444),
                  fg: fg,
                ),
                _metricChip(
                  icon: Icons.speed_rounded,
                  label: _tempo.label,
                  color: const Color(0xFF38BDF8),
                  fg: fg,
                ),
              ],
            ),
          ],
        ),
      );
    }

    // Standby -> Auto-Trigger VAD Waiting Banner with live mic signal meter
    if (_phase == _MadSessionPhase.standby) {
      final bool noSignalYet =
          _pcmChunksReceived == 0 && _standbyStopwatch.elapsedMilliseconds > 2200;
      final double levelPct = _smoothedAmp.clamp(0.0, 1.0);
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: (noSignalYet
                  ? const Color(0xFFF59E0B)
                  : const Color(0xFF38BDF8))
              .withValues(alpha: isDark ? 0.14 : 0.10),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: (noSignalYet
                    ? const Color(0xFFF59E0B)
                    : const Color(0xFF38BDF8))
                .withValues(alpha: 0.45),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  noSignalYet ? Icons.mic_off_rounded : Icons.hearing_rounded,
                  color: noSignalYet
                      ? const Color(0xFFF59E0B)
                      : const Color(0xFF38BDF8),
                  size: 19,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    noSignalYet
                        ? (_isId
                            ? 'Sinyal mic belum masuk — pastikan izin & perangkat mic browser aktif.'
                            : 'No mic signal yet — verify browser microphone permission & input.')
                        : (_isId
                            ? 'Standby • Mulai baca kapan saja — timer otomatis jalan saat suara terdeteksi.'
                            : 'Standby • Start reciting anytime — timer auto-triggers on your voice.'),
                    style: TextStyle(
                      color: fg,
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(999),
                    child: LinearProgressIndicator(
                      value: levelPct,
                      minHeight: 5,
                      backgroundColor: fg.withValues(alpha: 0.10),
                      valueColor: const AlwaysStoppedAnimation<Color>(
                        Color(0xFF38BDF8),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                InkWell(
                  borderRadius: BorderRadius.circular(999),
                  onTap: () => _triggerVoiceOnset(math.max(_liveRms, 0.03)),
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: const Color(0xFF38BDF8).withValues(alpha: 0.18),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      _isId ? 'Mulai Sekarang' : 'Start Now',
                      style: const TextStyle(
                        color: Color(0xFF38BDF8),
                        fontSize: 10.5,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      );
    }

    // Active -> Live Coaching Feedback
    if (_phase == _MadSessionPhase.active) {
      final Color liveColor = inRange
          ? const Color(0xFF10B981)
          : (displayHarakat > drill.targetMax
              ? const Color(0xFFF97316)
              : drill.color);
      final String liveText = inRange
          ? (_isId
              ? 'Zona Hijau! Lepaskan saat ketukan pas'
              : 'Inside Green Zone! Release cleanly on target')
          : (displayHarakat < drill.targetMin
              ? (_isId
                  ? 'Tahan suara stabil menuju pita hijau...'
                  : 'Sustain smoothly toward the green band...')
              : (_isId
                  ? 'Sudah melewati target — hentikan bacaan'
                  : 'Past target range — release now'));

      return Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        decoration: BoxDecoration(
          color: liveColor.withValues(alpha: isDark ? 0.15 : 0.10),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: liveColor.withValues(alpha: 0.45)),
        ),
        child: Row(
          children: [
            Icon(
              inRange ? Icons.check_circle_rounded : Icons.mic_rounded,
              color: liveColor,
              size: 18,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                liveText,
                style: TextStyle(
                  color: fg,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ],
        ),
      );
    }

    // Qori previewing or Idle
    return Text(
      _isPlayingQori
          ? (_isId
              ? 'Memutar Contoh Qori — amati garis bayangan & ketukan target'
              : 'Playing Qori sample — watch the ghost curve & target beats')
          : (_isId
              ? 'Tekan Mulai Tes Mic lalu mulai baca kapan saja — timer jalan & berhenti otomatis.'
              : 'Tap Start Mic Test and recite anytime — auto-starts & stops with your voice.'),
      textAlign: TextAlign.center,
      style: TextStyle(
        color: sub,
        fontSize: 12,
        fontWeight: FontWeight.w700,
      ),
    );
  }

  Widget _metricChip({
    required IconData icon,
    required String label,
    required Color color,
    required Color fg,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 12.5, color: color),
          const SizedBox(width: 4),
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
    );
  }

  Widget _buildPrimaryMicButton() {
    final bool isRunning =
        _phase == _MadSessionPhase.standby || _phase == _MadSessionPhase.active;
    final Color bg = isRunning
        ? const Color(0xFFEF4444)
        : const Color(0xFF10B981);
    final IconData icon = isRunning
        ? Icons.stop_rounded
        : (_phase == _MadSessionPhase.completed
            ? Icons.replay_rounded
            : Icons.mic_rounded);
    final String label = isRunning
        ? (_phase == _MadSessionPhase.standby
            ? (_isId ? 'Batal Standby' : 'Cancel')
            : (_isId ? 'Berhenti' : 'Stop'))
        : (_phase == _MadSessionPhase.completed
            ? (_isId ? 'Ulangi Tes Mic' : 'Try Again')
            : (_isId ? 'Mulai Tes Mic' : 'Start Mic Test'));

    return FilledButton.icon(
      style: FilledButton.styleFrom(
        backgroundColor: bg,
        padding: const EdgeInsets.symmetric(vertical: 12),
      ),
      onPressed: _onMicButtonPressed,
      icon: Icon(icon, size: 19),
      label: Text(
        label,
        style: const TextStyle(fontWeight: FontWeight.w900),
      ),
    );
  }
}

/// CustomPainter rendering the scrolling real-time audio envelope, emerald
/// Target Zone ribbon, Qori Ghost Curve overlay, mid-utterance break markers,
/// and beat gridlines (1–6).
class _MadEnvelopePainter extends CustomPainter {
  final bool isDark;
  final MadDrill drill;
  final List<_EnvelopePoint> userPoints;
  final List<_EnvelopePoint> ghostPoints;
  final double qoriPlayProgress;
  final bool isPlayingQori;
  final double currentHarakat;
  final _MadSessionPhase phase;
  final double liveRms;
  final double standbyPulse;
  final double maxWindowHarakat;

  const _MadEnvelopePainter({
    required this.isDark,
    required this.drill,
    required this.userPoints,
    required this.ghostPoints,
    required this.qoriPlayProgress,
    required this.isPlayingQori,
    required this.currentHarakat,
    required this.phase,
    required this.liveRms,
    required this.standbyPulse,
    required this.maxWindowHarakat,
  });

  @override
  void paint(Canvas canvas, Size size) {
    const double padLeft = 10.0;
    const double padRight = 10.0;
    const double padTop = 10.0;
    const double padBottom = 22.0;

    final double plotW = math.max(1.0, size.width - padLeft - padRight);
    final double plotH = math.max(1.0, size.height - padTop - padBottom);
    final double baselineY = padTop + plotH;

    // Scrolling viewport: fixed [0 .. 7.0] while under 6.5 harakat, then scrolls smoothly left
    final double windowStart = currentHarakat > (maxWindowHarakat - 0.6)
        ? (currentHarakat - (maxWindowHarakat - 0.6))
        : 0.0;

    double xForHarakat(double h) {
      return padLeft + ((h - windowStart) / maxWindowHarakat) * plotW;
    }

    double yForAmp(double amp) {
      return baselineY - (amp.clamp(0.0, 1.0) * (plotH - 6.0));
    }

    final bool inTargetNow =
        currentHarakat >= drill.targetMin && currentHarakat <= drill.targetMax;

    // 1. Subtle horizontal baseline & reference level lines
    final Paint gridPaint = Paint()
      ..color = (isDark ? Colors.white : const Color(0xFF0F172A))
          .withValues(alpha: isDark ? 0.07 : 0.06)
      ..strokeWidth = 1.0;

    canvas.drawLine(
      Offset(padLeft, baselineY),
      Offset(size.width - padRight, baselineY),
      gridPaint,
    );
    canvas.drawLine(
      Offset(padLeft, padTop + plotH * 0.5),
      Offset(size.width - padRight, padTop + plotH * 0.5),
      gridPaint,
    );

    // 2. Vertical Harakat Beat Gridlines (1, 2, 3, 4, 5, 6, ...)
    final int firstBeat = math.max(1, windowStart.ceil());
    final int lastBeat = (windowStart + maxWindowHarakat).floor();
    for (int beat = firstBeat; beat <= lastBeat; beat++) {
      final double bx = xForHarakat(beat.toDouble());
      if (bx < padLeft || bx > size.width - padRight) continue;
      canvas.drawLine(
        Offset(bx, padTop),
        Offset(bx, baselineY),
        gridPaint,
      );

      final tp = TextPainter(
        text: TextSpan(
          text: '$beat',
          style: TextStyle(
            color: (isDark ? Colors.white : const Color(0xFF334155))
                .withValues(alpha: 0.55),
            fontSize: 9.5,
            fontWeight: FontWeight.w800,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(bx - tp.width / 2, baselineY + 4));
    }

    // 3. Green Target Zone Ribbon [targetMin .. targetMax]
    final double tzLeft = xForHarakat(drill.targetMin).clamp(padLeft, size.width - padRight);
    final double tzRight = xForHarakat(drill.targetMax).clamp(padLeft, size.width - padRight);
    if (tzRight > tzLeft) {
      final Rect tzRect = Rect.fromLTRB(tzLeft, padTop, tzRight, baselineY);
      const Color emerald = Color(0xFF10B981);

      canvas.drawRect(
        tzRect,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              emerald.withValues(alpha: inTargetNow ? 0.30 : 0.18),
              emerald.withValues(alpha: inTargetNow ? 0.14 : 0.06),
            ],
          ).createShader(tzRect),
      );

      // Dashed vertical edges for the Target Zone
      final Paint edgePaint = Paint()
        ..color = emerald.withValues(alpha: inTargetNow ? 0.85 : 0.50)
        ..strokeWidth = 1.2;
      _drawDashedVertical(canvas, tzLeft, padTop, baselineY, edgePaint);
      _drawDashedVertical(canvas, tzRight, padTop, baselineY, edgePaint);

      // Target badge centered at top of the green ribbon
      if (tzRight - tzLeft >= 24) {
        final targetLabel = TextPainter(
          text: TextSpan(
            text: 'TARGET',
            style: TextStyle(
              color: emerald.withValues(alpha: isDark ? 0.95 : 0.85),
              fontSize: 8.5,
              fontWeight: FontWeight.w900,
              letterSpacing: 0.5,
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        targetLabel.paint(
          canvas,
          Offset((tzLeft + tzRight) / 2 - targetLabel.width / 2, padTop + 2),
        );
      }
    }

    // 4. Qori Ghost Curve (Bayangan Audio Qori)
    if (ghostPoints.length >= 2) {
      final int visibleCount = isPlayingQori
          ? math.max(2, (ghostPoints.length * qoriPlayProgress).round())
          : ghostPoints.length;
      final Path ghostLine = Path();
      final Path ghostFill = Path();

      bool started = false;
      double lastGx = padLeft;
      double lastGy = baselineY;

      for (int i = 0; i < visibleCount; i++) {
        final p = ghostPoints[i];
        final double x = xForHarakat(p.harakat);
        if (x < padLeft - 4 || x > size.width - padRight + 4) continue;
        final double y = yForAmp(p.amp);
        if (!started) {
          ghostLine.moveTo(x, y);
          ghostFill.moveTo(x, baselineY);
          ghostFill.lineTo(x, y);
          started = true;
        } else {
          ghostLine.lineTo(x, y);
          ghostFill.lineTo(x, y);
        }
        lastGx = x;
        lastGy = y;
      }

      if (started) {
        ghostFill.lineTo(lastGx, baselineY);
        ghostFill.close();

        const Color sky = Color(0xFF38BDF8);
        canvas.drawPath(
          ghostFill,
          Paint()
            ..shader = LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                sky.withValues(alpha: isPlayingQori ? 0.24 : 0.13),
                sky.withValues(alpha: 0.01),
              ],
            ).createShader(Rect.fromLTWH(padLeft, padTop, plotW, plotH)),
        );

        _drawDashedPath(
          canvas,
          ghostLine,
          Paint()
            ..color = sky.withValues(alpha: isPlayingQori ? 0.92 : 0.65)
            ..style = PaintingStyle.stroke
            ..strokeWidth = isPlayingQori ? 2.2 : 1.7
            ..strokeCap = StrokeCap.round,
          dashLength: 5.5,
          gapLength: 3.5,
        );

        // Animated Qori cursor dot while Qori is playing
        if (isPlayingQori) {
          canvas.drawCircle(
            Offset(lastGx, lastGy),
            7.0,
            Paint()..color = sky.withValues(alpha: 0.28),
          );
          canvas.drawCircle(
            Offset(lastGx, lastGy),
            3.8,
            Paint()..color = sky,
          );
        }
      }
    }

    // 5. Standby Radar Pulse at x = 0 while waiting for VAD auto-trigger
    if (phase == _MadSessionPhase.standby) {
      final double startX = xForHarakat(0.0);
      final double midY = baselineY - plotH * 0.42;
      final double pulseR = 6.0 + standbyPulse * 18.0;
      final double pulseAlpha = (1.0 - standbyPulse).clamp(0.0, 1.0) * 0.45;
      const Color sky = Color(0xFF38BDF8);

      canvas.drawCircle(
        Offset(startX + 10, midY),
        pulseR,
        Paint()..color = sky.withValues(alpha: pulseAlpha),
      );
      canvas.drawCircle(
        Offset(startX + 10, midY),
        4.5,
        Paint()..color = sky,
      );

      // Vivid live mic input bar at left edge during Standby so user sees mic reactivity
      final double ambientH =
          (math.pow((liveRms * 7.5).clamp(0.0, 1.0), 0.58).toDouble() *
                  (plotH - 10.0))
              .clamp(4.0, plotH - 8.0);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(startX + 1, baselineY - ambientH, 5.5, ambientH),
          const Radius.circular(3),
        ),
        Paint()..color = sky.withValues(alpha: 0.85),
      );
    }

    // 6. User Real-Time Voice Envelope overlaid on top of Ghost Curve
    if (userPoints.length >= 2) {
      final Path userLine = Path();
      final Path userFill = Path();
      bool started = false;
      double lastUx = padLeft;
      double lastUy = baselineY;

      for (int i = 0; i < userPoints.length; i++) {
        final p = userPoints[i];
        final double x = xForHarakat(p.harakat);
        if (x < padLeft - 8 || x > size.width - padRight + 8) continue;
        final double y = yForAmp(p.amp);
        if (!started) {
          userLine.moveTo(x, y);
          userFill.moveTo(x, baselineY);
          userFill.lineTo(x, y);
          started = true;
        } else {
          final prev = userPoints[i - 1];
          final double px = xForHarakat(prev.harakat);
          final double py = yForAmp(prev.amp);
          final double midX = (px + x) / 2.0;
          userLine.quadraticBezierTo(px, py, midX, (py + y) / 2.0);
          userFill.quadraticBezierTo(px, py, midX, (py + y) / 2.0);
        }
        lastUx = x;
        lastUy = y;
      }

      if (started) {
        userLine.lineTo(lastUx, lastUy);
        userFill.lineTo(lastUx, lastUy);
        userFill.lineTo(lastUx, baselineY);
        userFill.close();

        final Color userColor = currentHarakat > drill.targetMax
            ? const Color(0xFFF97316)
            : (inTargetNow ? const Color(0xFF10B981) : drill.color);

        canvas.drawPath(
          userFill,
          Paint()
            ..shader = LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                userColor.withValues(alpha: 0.36),
                userColor.withValues(alpha: 0.03),
              ],
            ).createShader(Rect.fromLTWH(padLeft, padTop, plotW, plotH)),
        );

        // Glow under-stroke
        canvas.drawPath(
          userLine,
          Paint()
            ..color = userColor.withValues(alpha: 0.35)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 5.0
            ..strokeCap = StrokeCap.round
            ..strokeJoin = StrokeJoin.round,
        );

        // Crisp foreground stroke
        canvas.drawPath(
          userLine,
          Paint()
            ..color = userColor
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.4
            ..strokeCap = StrokeCap.round
            ..strokeJoin = StrokeJoin.round,
        );

        // Highlight any mid-utterance voice breaks along the baseline in red
        final Paint breakPaint = Paint()
          ..color = const Color(0xFFEF4444).withValues(alpha: 0.85)
          ..strokeWidth = 3.0
          ..strokeCap = StrokeCap.round;
        for (int i = 1; i < userPoints.length; i++) {
          if (userPoints[i].isBreak && userPoints[i - 1].isBreak) {
            final double x1 = xForHarakat(userPoints[i - 1].harakat);
            final double x2 = xForHarakat(userPoints[i].harakat);
            if (x2 >= padLeft && x1 <= size.width - padRight) {
              canvas.drawLine(
                Offset(x1.clamp(padLeft, size.width - padRight), baselineY - 2),
                Offset(x2.clamp(padLeft, size.width - padRight), baselineY - 2),
                breakPaint,
              );
            }
          }
        }

        // Playhead line + glowing tip dot
        canvas.drawLine(
          Offset(lastUx, padTop),
          Offset(lastUx, baselineY),
          Paint()
            ..color = userColor.withValues(alpha: 0.40)
            ..strokeWidth = 1.2,
        );
        canvas.drawCircle(
          Offset(lastUx, lastUy),
          7.5,
          Paint()..color = userColor.withValues(alpha: 0.28),
        );
        canvas.drawCircle(
          Offset(lastUx, lastUy),
          4.0,
          Paint()..color = Colors.white,
        );
        canvas.drawCircle(
          Offset(lastUx, lastUy),
          2.6,
          Paint()..color = userColor,
        );
      }
    }
  }

  void _drawDashedVertical(
    Canvas canvas,
    double x,
    double y1,
    double y2,
    Paint paint,
  ) {
    const double dash = 4.0;
    const double gap = 3.0;
    double y = y1;
    while (y < y2) {
      canvas.drawLine(Offset(x, y), Offset(x, math.min(y + dash, y2)), paint);
      y += dash + gap;
    }
  }

  void _drawDashedPath(
    Canvas canvas,
    Path path,
    Paint paint, {
    required double dashLength,
    required double gapLength,
  }) {
    for (final metric in path.computeMetrics()) {
      double distance = 0.0;
      while (distance < metric.length) {
        final double next = math.min(distance + dashLength, metric.length);
        canvas.drawPath(metric.extractPath(distance, next), paint);
        distance = next + gapLength;
      }
    }
  }

  @override
  bool shouldRepaint(covariant _MadEnvelopePainter oldDelegate) => true;
}
