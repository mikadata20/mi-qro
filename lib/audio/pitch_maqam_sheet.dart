import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:record/record.dart';
import '../core/app_state.dart';
import '../maglis/maglis_controller.dart';
import '../ui/widgets/dialogs/dialog_base.dart';
import 'mad_duration_meter.dart';
import 'maqam_tone_synthesizer.dart';
import 'pitch_maqam_analyzer.dart';
import 'quran_audio_service.dart';

enum _NaghamPracticeMode { talqin, liveMirror, sullam }

/// Interactive Tarannum & Nagham Studio:
/// - Real-time YIN/CMNDF F0 live ribbon (~31 Hz smooth cursor)
/// - 7 Arab Tilawah Maqamat with true quarter-tone scale guides
/// - 1.5s personal Qarar (tonic Hz) voice calibration & auto-key transposition
/// - Pure-Dart Nay/Hum guide synthesizer + Talqin (Listen -> Auto-Imitate)
/// - 3-Dimensional scoring (Interval, DTW Contour, Stability/Vibrato) & Majlis sharing
class PitchMaqamSheet extends StatefulWidget {
  final int? initialSurah;
  final int? initialAyah;
  final TilawahMaqam? initialMaqam;

  const PitchMaqamSheet({
    super.key,
    this.initialSurah,
    this.initialAyah,
    this.initialMaqam,
  });

  static Future<void> show(
    BuildContext context, {
    int? initialSurah,
    int? initialAyah,
    TilawahMaqam? initialMaqam,
  }) {
    return showAdaptiveModalSheet<void>(
      context: context,
      clipRadius: 26,
      builder: (_) => PitchMaqamSheet(
        initialSurah: initialSurah,
        initialAyah: initialAyah,
        initialMaqam: initialMaqam,
      ),
    );
  }

  @override
  State<PitchMaqamSheet> createState() => _PitchMaqamSheetState();
}

class _PitchMaqamSheetState extends State<PitchMaqamSheet> {
  static const int _studioSampleRate = 16000;
  static const int _studioSliceSamples = 512; // 32ms low-latency slices
  static const int _studioSliceBytes = _studioSliceSamples * 2;

  late TilawahMaqam _selectedMaqam;
  MaqamLevel _selectedLevel = MaqamLevel.nawa;
  _NaghamPracticeMode _practiceMode = _NaghamPracticeMode.talqin;
  MaqamPhrasePreset? _activeRemotePreset;
  double _synthSpeed = 1.0;

  AudioRecorder? _studioRecorder;
  StreamSubscription<Uint8List>? _micSub;
  Uint8List _pcmCarry = Uint8List(0);
  bool _studioMicActive = false;
  bool _micStarting = false;
  String? _micError;

  // Calibration & Talqin workflow timers
  Timer? _calibrationTimer;
  double _calibrationProgress = 0.0;
  bool _talqinAwaitingUserAfterAudio = false;
  Timer? _talqinPostAudioDelay;
  Timer? _talqinCaptureWindowTimer;
  double _talqinUserProgress = 0.0;

  @override
  void initState() {
    super.initState();
    _selectedMaqam = widget.initialMaqam ?? TilawahMaqam.nahawand;
    final analyzer = PitchMaqamAnalyzer.instance;
    if (analyzer.incomingRemoteGuideNotifier.value != null) {
      _activeRemotePreset = analyzer.incomingRemoteGuideNotifier.value;
      _selectedMaqam = _activeRemotePreset!.maqam;
      _selectedLevel = _activeRemotePreset!.level;
    }
    unawaited(analyzer.loadPreferences());
  }

  @override
  void dispose() {
    _calibrationTimer?.cancel();
    _talqinPostAudioDelay?.cancel();
    _talqinCaptureWindowTimer?.cancel();
    PitchMaqamAnalyzer.instance.isCalibratingNotifier.value = false;
    unawaited(_stopStudioMic());
    unawaited(MaqamToneSynthesizer.instance.stop());
    super.dispose();
  }

  MaqamPhrasePreset get _currentPreset {
    if (_activeRemotePreset != null) return _activeRemotePreset!;
    if (_practiceMode == _NaghamPracticeMode.sullam) {
      return PitchMaqamAnalyzer.sullamExerciseFor(_selectedMaqam);
    }
    return PitchMaqamAnalyzer.defaultPresetFor(
      _selectedMaqam,
      level: _selectedLevel,
    );
  }

  bool get _isAnyMicCapturing =>
      _studioMicActive || AppState.instance.isRecordingNotifier.value;

  Future<void> _startStudioMic({bool resetExisting = false}) async {
    if (_micStarting) return;
    if (AppState.instance.isRecordingNotifier.value) {
      // MainScreen AI tracking is already streaming 16kHz PCM into PitchMaqamAnalyzer!
      if (resetExisting) PitchMaqamAnalyzer.instance.reset();
      return;
    }
    if (_studioMicActive) {
      if (resetExisting) PitchMaqamAnalyzer.instance.reset();
      return;
    }

    _micStarting = true;
    _micError = null;
    if (resetExisting) {
      PitchMaqamAnalyzer.instance.reset();
    }
    if (mounted) setState(() {});

    try {
      final rec = AudioRecorder();
      final bool granted = await rec.hasPermission();
      if (!granted) {
        await rec.dispose();
        if (mounted) {
          setState(() {
            _micError = 'Izin mikrofon belum diberikan';
            _micStarting = false;
          });
        }
        return;
      }

      final configs = <RecordConfig>[
        const RecordConfig(
          encoder: AudioEncoder.pcm16bits,
          sampleRate: _studioSampleRate,
          numChannels: 1,
          autoGain: false,
          echoCancel: false,
          noiseSuppress: false,
          audioInterruption: AudioInterruptionMode.none,
          androidConfig: AndroidRecordConfig(
            audioSource: AndroidAudioSource.mic,
            audioManagerMode: AudioManagerMode.modeNormal,
            manageBluetooth: false,
          ),
        ),
        const RecordConfig(
          encoder: AudioEncoder.pcm16bits,
          sampleRate: _studioSampleRate,
          numChannels: 1,
        ),
      ];

      Stream<Uint8List>? stream;
      for (int i = 0; i < configs.length; i++) {
        try {
          stream = await rec.startStream(configs[i]);
          break;
        } catch (e) {
          if (i == configs.length - 1) {
            rethrow;
          }
        }
      }

      if (stream == null) {
        await rec.dispose();
        if (mounted) {
          setState(() {
            _micError = 'Stream mikrofon tidak tersedia';
            _micStarting = false;
          });
        }
        return;
      }

      _studioRecorder = rec;
      _pcmCarry = Uint8List(0);
      _studioMicActive = true;
      _micStarting = false;

      _micSub = stream.listen(
        (Uint8List rawData) {
          if (!_studioMicActive || rawData.isEmpty) return;
          // Mute while synth guide is sounding unless MainScreen isn't echoing
          if (MaqamToneSynthesizer.instance.isPlaying) return;
          _ingestStudioPcmBytes(rawData);
        },
        onError: (_) {
          if (mounted) {
            setState(() => _studioMicActive = false);
          }
        },
        onDone: () {
          if (mounted) {
            setState(() => _studioMicActive = false);
          }
        },
        cancelOnError: true,
      );

      if (mounted) setState(() {});
    } catch (e) {
      _micStarting = false;
      _studioMicActive = false;
      if (mounted) {
        setState(() => _micError = 'Gagal membuka mic: $e');
      }
    }
  }

  void _ingestStudioPcmBytes(Uint8List incoming) {
    final Uint8List raw = incoming.offsetInBytes % 2 != 0
        ? Uint8List.fromList(incoming)
        : incoming;

    final Uint8List combined;
    if (_pcmCarry.isEmpty) {
      combined = raw;
    } else {
      combined = Uint8List(_pcmCarry.length + raw.length)
        ..setAll(0, _pcmCarry)
        ..setAll(_pcmCarry.length, raw);
    }

    int offset = 0;
    while (combined.length - offset >= _studioSliceBytes) {
      final slice = Uint8List.view(
        combined.buffer,
        combined.offsetInBytes + offset,
        _studioSliceBytes,
      );
      offset += _studioSliceBytes;

      final alignedSlice = slice.offsetInBytes % 2 != 0
          ? Uint8List.fromList(slice)
          : slice;
      final int16 = Int16List.view(
        alignedSlice.buffer,
        alignedSlice.offsetInBytes,
        _studioSliceSamples,
      );
      final floatChunk = Float32List(_studioSliceSamples);
      for (int i = 0; i < _studioSliceSamples; i++) {
        floatChunk[i] = int16[i] / 32768.0;
      }
      PitchMaqamAnalyzer.instance.onAudioChunk(floatChunk);
    }

    _pcmCarry = offset < combined.length
        ? Uint8List.fromList(
            Uint8List.view(combined.buffer, combined.offsetInBytes + offset),
          )
        : Uint8List(0);
  }

  Future<void> _stopStudioMic() async {
    _studioMicActive = false;
    _micStarting = false;
    final sub = _micSub;
    _micSub = null;
    try {
      await sub?.cancel();
    } catch (_) {}
    final rec = _studioRecorder;
    _studioRecorder = null;
    if (rec != null) {
      try {
        await rec.stop();
      } catch (_) {}
      try {
        await rec.dispose();
      } catch (_) {}
    }
    _pcmCarry = Uint8List(0);
    if (mounted) setState(() {});
  }

  Future<void> _toggleStudioMic() async {
    _cancelTalqinWorkflow();
    if (_studioMicActive) {
      await _stopStudioMic();
    } else {
      await MaqamToneSynthesizer.instance.stop();
      await _startStudioMic(resetExisting: false);
    }
  }

  Future<void> _runVocalCalibration() async {
    _cancelTalqinWorkflow();
    await MaqamToneSynthesizer.instance.stop();
    await QuranAudioService.instance.stop();

    final analyzer = PitchMaqamAnalyzer.instance;
    if (analyzer.isCalibrating) return;

    analyzer.startCalibration();
    await _startStudioMic(resetExisting: false);
    if (!mounted) return;
    if (!_isAnyMicCapturing) {
      analyzer.isCalibratingNotifier.value = false;
      return;
    }

    setState(() => _calibrationProgress = 0.0);
    const int totalMs = 1650;
    final sw = Stopwatch()..start();
    _calibrationTimer?.cancel();
    _calibrationTimer = Timer.periodic(const Duration(milliseconds: 50), (t) {
      if (!mounted) {
        t.cancel();
        return;
      }
      final p = (sw.elapsedMilliseconds / totalMs).clamp(0.0, 1.0);
      setState(() => _calibrationProgress = p);
      if (p >= 1.0) {
        t.cancel();
        unawaited(_finishVocalCalibration());
      }
    });
  }

  Future<void> _finishVocalCalibration() async {
    final hz = await PitchMaqamAnalyzer.instance.finishCalibration();
    if (!mounted) return;
    setState(() => _calibrationProgress = 0.0);
    final msg = hz != null
        ? 'Nada dasar (Qarar) tersimpan di ${hz.round()} Hz (${_hzToNoteName(hz)})'
        : 'Suara belum terdeteksi saat kalibrasi — coba dekatkan ke mikrofon.';
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg, style: const TextStyle(fontFamily: 'cairo')),
        duration: const Duration(seconds: 3),
      ),
    );
  }

  void _cancelTalqinWorkflow() {
    _talqinAwaitingUserAfterAudio = false;
    _talqinPostAudioDelay?.cancel();
    _talqinCaptureWindowTimer?.cancel();
    _talqinUserProgress = 0.0;
  }

  /// Plays synth guide and (in Talqin mode) hands over cleanly to the live microphone
  /// right after audio finishes so the user traces the contour onto the graph without speaker echo!
  Future<void> _playGuide({required bool handOverToMic}) async {
    _cancelTalqinWorkflow();
    final synth = MaqamToneSynthesizer.instance;
    if (synth.isPlaying) {
      await synth.stop();
      if (mounted) setState(() {});
      return;
    }

    await QuranAudioService.instance.stop();
    if (_studioMicActive) {
      await _stopStudioMic();
    }

    final preset = _currentPreset;
    final analyzer = PitchMaqamAnalyzer.instance;
    if (handOverToMic) {
      analyzer.reset();
    }
    final bool isSullam = _practiceMode == _NaghamPracticeMode.sullam;

    await synth.playPreset(
      preset,
      tonicHz: analyzer.userTonicHz,
      speed: _synthSpeed,
      asScaleSteps: isSullam,
      onCompleted: () {
        if (!mounted || !handOverToMic) return;
        _talqinAwaitingUserAfterAudio = true;
        setState(() => _talqinUserProgress = 0.0);
        // 220ms room echo fade guard before opening mic automatically
        _talqinPostAudioDelay?.cancel();
        _talqinPostAudioDelay = Timer(const Duration(milliseconds: 220), () {
          if (!mounted || !_talqinAwaitingUserAfterAudio) return;
          unawaited(_beginTalqinImitationWindow(preset));
        });
      },
    );
    if (mounted) setState(() {});
  }

  Future<void> _beginTalqinImitationWindow(MaqamPhrasePreset preset) async {
    await _startStudioMic(resetExisting: true);
    if (!mounted || !_isAnyMicCapturing) {
      _talqinAwaitingUserAfterAudio = false;
      return;
    }
    final double durMs =
        ((preset.durationSeconds / _synthSpeed) * 1000.0).clamp(2500, 12000);
    final sw = Stopwatch()..start();
    _talqinCaptureWindowTimer?.cancel();
    _talqinCaptureWindowTimer =
        Timer.periodic(const Duration(milliseconds: 35), (t) {
      if (!mounted || !_talqinAwaitingUserAfterAudio) {
        t.cancel();
        return;
      }
      final p = (sw.elapsedMilliseconds / durMs).clamp(0.0, 1.0);
      setState(() => _talqinUserProgress = p);
      if (p >= 1.0) {
        t.cancel();
        _talqinAwaitingUserAfterAudio = false;
        // Keep mic open for Bebas tweaks or stop cleanly if standalone
        if (_practiceMode == _NaghamPracticeMode.talqin && _studioMicActive) {
          unawaited(_stopStudioMic());
        }
      }
    });
  }

  Future<void> _replayUserMelody() async {
    final analyzer = PitchMaqamAnalyzer.instance;
    final result = analyzer.analyzeAgainst(
      _selectedMaqam,
      preset: _currentPreset,
    );
    if (result.userCurve.length < 3) return;
    _cancelTalqinWorkflow();
    await QuranAudioService.instance.stop();
    await MaqamToneSynthesizer.instance.playCurve(
      curveSemitones: result.userCurve,
      tonicHz: analyzer.userTonicHz,
      durationSeconds: (result.userCurve.length * 0.045).clamp(1.8, 6.5),
      speed: 1.0,
    );
  }

  void _shareGuideToMaglis() {
    final maglis = MaglisController.instance;
    if (!maglis.inSession) return;
    final analyzer = PitchMaqamAnalyzer.instance;
    final currentResult = analyzer.analyzeAgainst(
      _selectedMaqam,
      preset: _currentPreset,
    );

    final MaqamPhrasePreset toSend;
    if (currentResult.userCurve.length >= 16) {
      toSend = MaqamPhrasePreset(
        id: 'live_${DateTime.now().millisecondsSinceEpoch}',
        maqam: _selectedMaqam,
        level: _selectedLevel,
        titleId: 'Contoh ${PitchMaqamAnalyzer.maqamName(_selectedMaqam)} (${PitchMaqamAnalyzer.levelName(_selectedLevel)})',
        titleEn: '${PitchMaqamAnalyzer.maqamName(_selectedMaqam)} Guide',
        arabicText: _currentPreset.arabicText,
        durationSeconds: _currentPreset.durationSeconds,
        curveSemitones: _downsampleForWire(currentResult.userCurve, 36),
        remoteTonicHz: analyzer.userTonicHz,
      );
    } else {
      toSend = _currentPreset;
    }

    maglis.broadcastNaghamGuide(toSend, tonicHz: analyzer.userTonicHz);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          currentResult.userCurve.length >= 16
              ? 'Rekaman gelombang suara Anda terkirim ke seluruh peserta Majlis!'
              : 'Pola ${PitchMaqamAnalyzer.maqamName(_selectedMaqam)} terkirim ke ruang Majlis!',
          style: const TextStyle(fontFamily: 'cairo'),
        ),
        duration: const Duration(seconds: 3),
      ),
    );
  }

  static List<double> _downsampleForWire(List<double> src, int count) {
    if (src.length <= count) return src;
    final out = <double>[];
    for (int i = 0; i < count; i++) {
      final pos = (i / (count - 1)) * (src.length - 1);
      out.add(src[pos.round().clamp(0, src.length - 1)]);
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final app = AppState.instance;
    final c = app.colors;
    final isDark = app.isDarkMode;
    final isId = app.isIndonesian;
    final analyzer = PitchMaqamAnalyzer.instance;
    final synth = MaqamToneSynthesizer.instance;
    final maglis = MaglisController.instance;

    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.92,
      ),
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 18),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: DialogTokens.modalBorderRadius(context, 26),
        border: Border.all(color: c.border.withValues(alpha: 0.5)),
      ),
      child: SafeArea(
        top: false,
        child: ListenableBuilder(
          listenable: Listenable.merge([
            analyzer.revision,
            analyzer.userTonicHzNotifier,
            analyzer.autoTonicEnabledNotifier,
            analyzer.isCalibratingNotifier,
            analyzer.incomingRemoteGuideNotifier,
            synth.isPlayingNotifier,
            synth.playbackProgressNotifier,
            AppState.instance.isRecordingNotifier,
            MadDurationMeter.instance.stateNotifier,
          ]),
          builder: (context, _) {
            final preset = _currentPreset;
            final double? activeProgress = synth.isPlaying
                ? synth.playbackProgressNotifier.value
                : (_talqinAwaitingUserAfterAudio ? _talqinUserProgress : null);

            final result = analyzer.analyzeAgainst(
              _selectedMaqam,
              preset: preset,
              livePlaybackProgress: activeProgress,
            );
            final latestSample = analyzer.latestSampleNotifier.value;
            final incomingRemote = analyzer.incomingRemoteGuideNotifier.value;
            final madState = MadDurationMeter.instance.stateNotifier.value;

            return SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: Container(
                      width: 40,
                      height: 4,
                      decoration: BoxDecoration(
                        color: c.textSecondary.withValues(alpha: 0.3),
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),

                  // 1. Studio Header
                  _buildHeader(c, isDark, isId, analyzer),
                  const SizedBox(height: 10),

                  // Incoming Majlis host Nagham guide notification banner
                  if (incomingRemote != null &&
                      _activeRemotePreset?.id != incomingRemote.id)
                    _buildIncomingRemoteBanner(
                      c,
                      isDark,
                      incomingRemote,
                    ),

                  // 2. Mode Switcher (Talqin | Live Mirror | Sullam)
                  _buildPracticeModeBar(c, isDark, isId),
                  const SizedBox(height: 10),

                  // 3. 7-Maqam Selector + Register Levels (Qarar/Nawa/Jawab/Qafalah)
                  _buildMaqamSelector(c, isDark),
                  if (_practiceMode != _NaghamPracticeMode.sullam &&
                      _activeRemotePreset == null) ...[
                    const SizedBox(height: 8),
                    _buildLevelSelector(c, isDark),
                  ],
                  const SizedBox(height: 8),

                  // 4. Vocal Key Calibration Strip (Qarar Hz)
                  _buildCalibrationStrip(c, isDark, isId, analyzer),
                  const SizedBox(height: 10),

                  // 5. Arabic Phrase & Live Feedback Pill Row
                  _buildPhraseHeader(
                    c,
                    isDark,
                    preset,
                    result,
                    latestSample,
                    madState,
                  ),
                  const SizedBox(height: 8),

                  // 6. Hero Live Scrolling Pitch Ribbon Canvas
                  _buildPitchRibbonCanvas(
                    c,
                    isDark,
                    preset,
                    result,
                    latestSample,
                    activeProgress,
                  ),

                  if (_micError != null) ...[
                    const SizedBox(height: 6),
                    Text(
                      _micError!,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontFamily: 'cairo',
                        fontSize: 11.5,
                        color: Color(0xFFEF4444),
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                  const SizedBox(height: 10),

                  // 7. Transport & Practice Action Buttons
                  _buildActionControls(c, isDark, isId, result, preset),
                  const SizedBox(height: 10),

                  // 8. 3-Dimensional Coaching Card (Interval + DTW + Stability)
                  _buildEvaluationCard(c, isDark, result),

                  // 9. Majlis Share Bar (when connected to a Majlis session)
                  if (maglis.inSession) ...[
                    const SizedBox(height: 10),
                    _buildMajlisShareBar(c, isDark, result),
                  ],
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildHeader(
    ThemeColors c,
    bool isDark,
    bool isId,
    PitchMaqamAnalyzer analyzer,
  ) {
    return Row(
      children: [
        Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [Color(0xFF0EA5E9), Color(0xFF10B981)],
            ),
            borderRadius: BorderRadius.circular(12),
          ),
          child: const Icon(
            Icons.graphic_eq_rounded,
            color: Colors.white,
            size: 21,
          ),
        ),
        const SizedBox(width: 11),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                isId
                    ? 'Tarannum & Nagham Studio'
                    : 'Tarannum & Maqam Studio',
                style: TextStyle(
                  fontFamily: 'cairo',
                  fontSize: 15.5,
                  fontWeight: FontWeight.w800,
                  color: c.text,
                ),
              ),
              Text(
                'YIN Microtonal • 7 Maqamat • Qarar ${analyzer.userTonicHz.round()} Hz${analyzer.autoTonicEnabled ? " (Auto)" : ""}',
                style: TextStyle(
                  fontFamily: 'cairo',
                  fontSize: 11,
                  color: c.textSecondary,
                ),
              ),
            ],
          ),
        ),
        // Speed pill (0.75x vs 1.0x)
        InkWell(
          onTap: () =>
              setState(() => _synthSpeed = _synthSpeed == 1.0 ? 0.75 : 1.0),
          borderRadius: BorderRadius.circular(10),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
            decoration: BoxDecoration(
              color: _synthSpeed < 1.0
                  ? const Color(0xFFF59E0B)
                      .withValues(alpha: isDark ? 0.25 : 0.14)
                  : c.border.withValues(alpha: 0.25),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: _synthSpeed < 1.0
                    ? const Color(0xFFF59E0B)
                    : c.border.withValues(alpha: 0.5),
              ),
            ),
            child: Text(
              '${_synthSpeed == 0.75 ? "0.75x" : "1.0x"} Tempo',
              style: TextStyle(
                fontFamily: 'cairo',
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: _synthSpeed < 1.0 ? const Color(0xFFF59E0B) : c.text,
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildIncomingRemoteBanner(
    ThemeColors c,
    bool isDark,
    MaqamPhrasePreset remote,
  ) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: const Color(0xFF0EA5E9).withValues(alpha: isDark ? 0.2 : 0.12),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFF0EA5E9).withValues(alpha: 0.5)),
      ),
      child: Row(
        children: [
          const Icon(Icons.campaign_rounded, color: Color(0xFF0EA5E9), size: 18),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              '${remote.remoteSenderName ?? "Majlis"} mengirim pola ${PitchMaqamAnalyzer.maqamName(remote.maqam)}',
              style: TextStyle(
                fontFamily: 'cairo',
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                color: c.text,
              ),
            ),
          ),
          TextButton(
            style: TextButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              backgroundColor: const Color(0xFF0EA5E9),
              foregroundColor: Colors.white,
            ),
            onPressed: () {
              setState(() {
                _activeRemotePreset = remote;
                _selectedMaqam = remote.maqam;
                _selectedLevel = remote.level;
              });
              unawaited(_playGuide(handOverToMic: true));
            },
            child: const Text(
              'Muat & Tiru',
              style: TextStyle(fontFamily: 'cairo', fontSize: 11, fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPracticeModeBar(ThemeColors c, bool isDark, bool isId) {
    final modes = [
      (_NaghamPracticeMode.talqin, 'Talqin (Dengar → Tiru)', Icons.hearing_rounded),
      (_NaghamPracticeMode.liveMirror, 'Live Mirror', Icons.waves_rounded),
      (_NaghamPracticeMode.sullam, 'Tangga Nada (Sullam)', Icons.stairs_rounded),
    ];
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: c.bg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: c.border.withValues(alpha: 0.5)),
      ),
      child: Row(
        children: [
          for (final entry in modes)
            Expanded(
              child: GestureDetector(
                onTap: () {
                  _cancelTalqinWorkflow();
                  setState(() {
                    _practiceMode = entry.$1;
                    _activeRemotePreset = null;
                  });
                },
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 4),
                  decoration: BoxDecoration(
                    color: _practiceMode == entry.$1
                        ? const Color(0xFF10B981)
                            .withValues(alpha: isDark ? 0.28 : 0.16)
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(10),
                    border: _practiceMode == entry.$1
                        ? Border.all(
                            color: const Color(0xFF10B981).withValues(alpha: 0.55),
                          )
                        : null,
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        entry.$3,
                        size: 13.5,
                        color: _practiceMode == entry.$1
                            ? const Color(0xFF10B981)
                            : c.textSecondary,
                      ),
                      const SizedBox(width: 4),
                      Flexible(
                        child: Text(
                          entry.$2,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: 'cairo',
                            fontSize: 10.5,
                            fontWeight: _practiceMode == entry.$1
                                ? FontWeight.w800
                                : FontWeight.w600,
                            color: _practiceMode == entry.$1
                                ? (isDark
                                    ? const Color(0xFF34D399)
                                    : const Color(0xFF047857))
                                : c.textSecondary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildMaqamSelector(ThemeColors c, bool isDark) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final m in TilawahMaqam.values)
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ChoiceChip(
                    visualDensity: VisualDensity.compact,
                    label: Text(
                      '${PitchMaqamAnalyzer.maqamName(m)} • ${PitchMaqamAnalyzer.maqamArabicName(m)}',
                      style: TextStyle(
                        fontFamily: 'cairo',
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: _selectedMaqam == m ? const Color(0xFF0EA5E9) : c.text,
                      ),
                    ),
                    selected: _selectedMaqam == m && _activeRemotePreset == null,
                    onSelected: (_) {
                      _cancelTalqinWorkflow();
                      setState(() {
                        _selectedMaqam = m;
                        _activeRemotePreset = null;
                      });
                    },
                    selectedColor:
                        const Color(0xFF0EA5E9).withValues(alpha: 0.2),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 4),
        Text(
          PitchMaqamAnalyzer.maqamDescription(_selectedMaqam),
          style: TextStyle(
            fontFamily: 'cairo',
            fontSize: 11,
            color: c.textSecondary,
          ),
        ),
      ],
    );
  }

  Widget _buildLevelSelector(ThemeColors c, bool isDark) {
    return Row(
      children: [
        Text(
          'Tingkatan:',
          style: TextStyle(
            fontFamily: 'cairo',
            fontSize: 11,
            fontWeight: FontWeight.w700,
            color: c.textSecondary,
          ),
        ),
        const SizedBox(width: 8),
        for (final lvl in MaqamLevel.values)
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(right: 4),
              child: InkWell(
                borderRadius: BorderRadius.circular(9),
                onTap: () {
                  _cancelTalqinWorkflow();
                  setState(() {
                    _selectedLevel = lvl;
                    _activeRemotePreset = null;
                  });
                },
                child: Container(
                  padding: const EdgeInsets.symmetric(vertical: 5),
                  decoration: BoxDecoration(
                    color: _selectedLevel == lvl
                        ? const Color(0xFFF59E0B)
                            .withValues(alpha: isDark ? 0.24 : 0.14)
                        : c.bg,
                    borderRadius: BorderRadius.circular(9),
                    border: Border.all(
                      color: _selectedLevel == lvl
                          ? const Color(0xFFF59E0B)
                          : c.border.withValues(alpha: 0.45),
                    ),
                  ),
                  child: Text(
                    PitchMaqamAnalyzer.levelName(lvl),
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontFamily: 'cairo',
                      fontSize: 11,
                      fontWeight: _selectedLevel == lvl
                          ? FontWeight.w800
                          : FontWeight.w600,
                      color: _selectedLevel == lvl
                          ? (isDark
                              ? const Color(0xFFFBBF24)
                              : const Color(0xFFB45309))
                          : c.textSecondary,
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildCalibrationStrip(
    ThemeColors c,
    bool isDark,
    bool isId,
    PitchMaqamAnalyzer analyzer,
  ) {
    final bool isCal = analyzer.isCalibrating;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: c.bg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isCal
              ? const Color(0xFF10B981)
              : c.border.withValues(alpha: 0.45),
        ),
      ),
      child: Row(
        children: [
          Icon(
            isCal ? Icons.mic_rounded : Icons.tune_rounded,
            size: 16,
            color: isCal ? const Color(0xFF10B981) : const Color(0xFF0EA5E9),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: isCal
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Senandungkan "Aaa..." dengan suara santai Anda...',
                        style: TextStyle(
                          fontFamily: 'cairo',
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF10B981),
                        ),
                      ),
                      const SizedBox(height: 3),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(4),
                        child: LinearProgressIndicator(
                          value: _calibrationProgress,
                          minHeight: 4,
                          backgroundColor: c.border.withValues(alpha: 0.3),
                          color: const Color(0xFF10B981),
                        ),
                      ),
                    ],
                  )
                : Wrap(
                    spacing: 5,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        'Kunci Qarar: ${analyzer.userTonicHz.round()} Hz (${_hzToNoteName(analyzer.userTonicHz)})',
                        style: TextStyle(
                          fontFamily: 'cairo',
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: c.text,
                        ),
                      ),
                      _TonicPresetChip(
                        label: 'Auto',
                        active: analyzer.autoTonicEnabled,
                        c: c,
                        onTap: () => analyzer.setAutoTonicEnabled(true),
                      ),
                      _TonicPresetChip(
                        label: 'Bas 110',
                        active: !analyzer.autoTonicEnabled &&
                            (analyzer.userTonicHz - 110).abs() < 12,
                        c: c,
                        onTap: () => analyzer.setUserTonicHz(
                          110.0,
                          disableAutoLock: true,
                        ),
                      ),
                      _TonicPresetChip(
                        label: 'Tenor 147',
                        active: !analyzer.autoTonicEnabled &&
                            (analyzer.userTonicHz - 146.8).abs() < 12,
                        c: c,
                        onTap: () => analyzer.setUserTonicHz(
                          146.8,
                          disableAutoLock: true,
                        ),
                      ),
                      _TonicPresetChip(
                        label: 'Wanita 220',
                        active: !analyzer.autoTonicEnabled &&
                            (analyzer.userTonicHz - 220).abs() < 16,
                        c: c,
                        onTap: () => analyzer.setUserTonicHz(
                          220.0,
                          disableAutoLock: true,
                        ),
                      ),
                    ],
                  ),
          ),
          const SizedBox(width: 6),
          TextButton(
            style: TextButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              minimumSize: Size.zero,
              backgroundColor: const Color(0xFF0EA5E9)
                  .withValues(alpha: isDark ? 0.25 : 0.14),
            ),
            onPressed: isCal ? null : _runVocalCalibration,
            child: Text(
              isCal ? 'Merekam...' : 'Kalibrasi',
              style: const TextStyle(
                fontFamily: 'cairo',
                fontSize: 11,
                fontWeight: FontWeight.w800,
                color: Color(0xFF0EA5E9),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPhraseHeader(
    ThemeColors c,
    bool isDark,
    MaqamPhrasePreset preset,
    MaqamAnalysisResult result,
    PitchSample? latestSample,
    MadMeterState? madState,
  ) {
    final String directionText = result.userCurve.isEmpty
        ? 'Tekan Putar & Tiru atau Nyalakan Mic'
        : switch (result.pitchDirectionHint) {
            1 => '↑ Naikkan nada (+${result.liveDeltaSemitones.toStringAsFixed(1)} st)',
            -1 => '↓ Turunkan nada (${result.liveDeltaSemitones.toStringAsFixed(1)} st)',
            _ => '✓ Pas di jalur Maqam',
          };
    final Color dirColor = result.userCurve.isEmpty
        ? c.textSecondary
        : switch (result.pitchDirectionHint) {
            0 => const Color(0xFF10B981),
            _ => const Color(0xFFF59E0B),
          };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
        color: isDark
            ? Colors.white.withValues(alpha: 0.04)
            : Colors.black.withValues(alpha: 0.025),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: c.border.withValues(alpha: 0.4)),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      preset.titleId,
                      style: TextStyle(
                        fontFamily: 'cairo',
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: c.text,
                      ),
                    ),
                    if (preset.referenceDesc.isNotEmpty)
                      Text(
                        preset.referenceDesc,
                        style: TextStyle(
                          fontFamily: 'cairo',
                          fontSize: 10.5,
                          color: c.textSecondary,
                        ),
                      ),
                  ],
                ),
              ),
              if (madState != null)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  margin: const EdgeInsets.only(right: 6),
                  decoration: BoxDecoration(
                    color: madState.isInRange
                        ? const Color(0xFF10B981).withValues(alpha: 0.16)
                        : const Color(0xFF0EA5E9).withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    'Mad ${madState.currentHarakat.toStringAsFixed(1)}/${madState.maxTarget.round()}h',
                    style: const TextStyle(
                      fontFamily: 'cairo',
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF10B981),
                    ),
                  ),
                ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: dirColor.withValues(alpha: isDark ? 0.2 : 0.12),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  latestSample != null && _isAnyMicCapturing
                      ? '${latestSample.hz.round()} Hz • $directionText'
                      : directionText,
                  style: TextStyle(
                    fontFamily: 'cairo',
                    fontSize: 10.5,
                    fontWeight: FontWeight.w800,
                    color: dirColor,
                  ),
                ),
              ),
            ],
          ),
          if (preset.arabicText.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              preset.arabicText,
              textAlign: TextAlign.center,
              textDirection: TextDirection.rtl,
              style: TextStyle(
                fontFamily: 'HafsSmart',
                fontSize: 20,
                height: 1.4,
                color: c.text,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildPitchRibbonCanvas(
    ThemeColors c,
    bool isDark,
    MaqamPhrasePreset preset,
    MaqamAnalysisResult result,
    PitchSample? latestSample,
    double? activeProgress,
  ) {
    final scaleDegrees =
        PitchMaqamAnalyzer.maqamScaleDegrees[_selectedMaqam] ??
            const [0.0, 2.0, 3.0, 5.0, 7.0];

    return Container(
      height: 220,
      padding: const EdgeInsets.fromLTRB(10, 10, 10, 8),
      decoration: BoxDecoration(
        color: c.bg,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: _isAnyMicCapturing
              ? const Color(0xFF10B981).withValues(alpha: 0.65)
              : c.border.withValues(alpha: 0.55),
          width: _isAnyMicCapturing ? 1.4 : 1.0,
        ),
      ),
      child: Column(
        children: [
          Row(
            children: [
              _LegendDot(
                color: const Color(0xFFF59E0B),
                label: 'Koridor Target ${PitchMaqamAnalyzer.maqamName(_selectedMaqam)}',
                c: c,
              ),
              const SizedBox(width: 10),
              _LegendDot(
                color: const Color(0xFF10B981),
                label: 'Tepat (±½ st)',
                c: c,
              ),
              const SizedBox(width: 10),
              _LegendDot(
                color: const Color(0xFFEF4444),
                label: 'Meleset',
                c: c,
              ),
              const Spacer(),
              if (_isAnyMicCapturing)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                  decoration: BoxDecoration(
                    color: const Color(0xFF10B981).withValues(alpha: 0.18),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    AppState.instance.isRecordingNotifier.value
                        ? 'LIVE MIC UTAMA'
                        : 'STUDIO MIC ON',
                    style: const TextStyle(
                      fontFamily: 'cairo',
                      fontSize: 9.5,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFF10B981),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: CustomPaint(
                size: Size.infinite,
                painter: _LivePitchRibbonPainter(
                  preset: preset,
                  scaleDegrees: scaleDegrees,
                  timelineSemitones: result.timelineSemitones,
                  isLiveRollingMode:
                      _practiceMode == _NaghamPracticeMode.liveMirror,
                  playbackProgress: activeProgress,
                  phraseSpeed: _synthSpeed,
                  isDark: isDark,
                  textColor: c.textSecondary,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildActionControls(
    ThemeColors c,
    bool isDark,
    bool isId,
    MaqamAnalysisResult result,
    MaqamPhrasePreset preset,
  ) {
    final bool isSynthPlaying = MaqamToneSynthesizer.instance.isPlaying;
    final bool mainMicRunning = AppState.instance.isRecordingNotifier.value;
    final int targetSurah =
        widget.initialSurah ?? preset.linkedSurah ?? AppState.instance.lastSurah;
    final int targetAyah =
        widget.initialAyah ?? preset.linkedAyah ?? AppState.instance.lastAyah;

    return Column(
      children: [
        Row(
          children: [
            // Primary Talqin / Guide Playback button
            Expanded(
              flex: 2,
              child: ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: isSynthPlaying
                      ? const Color(0xFFF59E0B)
                      : const Color(0xFF10B981),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 11),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(13),
                  ),
                ),
                onPressed: () => _playGuide(
                  handOverToMic:
                      _practiceMode == _NaghamPracticeMode.talqin ||
                          _practiceMode == _NaghamPracticeMode.sullam,
                ),
                icon: Icon(
                  isSynthPlaying
                      ? Icons.stop_rounded
                      : Icons.play_arrow_rounded,
                  size: 20,
                ),
                label: Text(
                  isSynthPlaying
                      ? 'Hentikan Panduan'
                      : (_practiceMode == _NaghamPracticeMode.sullam
                          ? 'Putar Sullam & Tiru'
                          : (_practiceMode == _NaghamPracticeMode.talqin
                              ? 'Putar & Tiru'
                              : 'Putar Panduan')),
                  style: const TextStyle(
                    fontFamily: 'cairo',
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            // Live Studio Mic Toggle
            Expanded(
              child: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: _isAnyMicCapturing
                      ? const Color(0xFFEF4444)
                      : const Color(0xFF0EA5E9),
                  side: BorderSide(
                    color: _isAnyMicCapturing
                        ? const Color(0xFFEF4444)
                        : const Color(0xFF0EA5E9),
                  ),
                  padding: const EdgeInsets.symmetric(vertical: 11),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(13),
                  ),
                ),
                onPressed: mainMicRunning ? null : _toggleStudioMic,
                icon: Icon(
                  _studioMicActive ? Icons.mic_off_rounded : Icons.mic_rounded,
                  size: 18,
                ),
                label: Text(
                  mainMicRunning
                      ? 'Mic Utama'
                      : (_studioMicActive ? 'Stop Mic' : 'Mic Live'),
                  style: const TextStyle(
                    fontFamily: 'cairo',
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(11),
                  ),
                ),
                onPressed: () {
                  unawaited(MaqamToneSynthesizer.instance.stop());
                  unawaited(
                    QuranAudioService.instance.play(
                      surah: targetSurah,
                      ayah: targetAyah,
                      continuous: false,
                    ),
                  );
                },
                icon: const Icon(Icons.record_voice_over_rounded, size: 16),
                label: Text(
                  'Qari QS $targetSurah:$targetAyah',
                  style: const TextStyle(
                    fontFamily: 'cairo',
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(11),
                  ),
                ),
                onPressed: result.userCurve.length >= 4 ? _replayUserMelody : null,
                icon: const Icon(Icons.replay_circle_filled_rounded, size: 16),
                label: const Text(
                  'Dengar Tiruan',
                  style: TextStyle(
                    fontFamily: 'cairo',
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 6),
            IconButton.outlined(
              tooltip: 'Reset Kurva',
              onPressed: () {
                _cancelTalqinWorkflow();
                PitchMaqamAnalyzer.instance.reset();
                setState(() {});
              },
              icon: const Icon(Icons.refresh_rounded, size: 18),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildEvaluationCard(
    ThemeColors c,
    bool isDark,
    MaqamAnalysisResult result,
  ) {
    final bool hasData = result.userCurve.length >= 3;
    return Container(
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: isDark
            ? Colors.white.withValues(alpha: 0.04)
            : Colors.black.withValues(alpha: 0.025),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: c.border.withValues(alpha: 0.45)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                'Rapor Irama 3 Dimensi',
                style: TextStyle(
                  fontFamily: 'cairo',
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                  color: c.text,
                ),
              ),
              const Spacer(),
              if (hasData)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(
                    color: const Color(0xFF10B981).withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    'Skor Total: ${result.overallScorePct}%',
                    style: const TextStyle(
                      fontFamily: 'cairo',
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFF10B981),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              _ScoreMetricTile(
                label: 'Interval Skala',
                value: hasData ? '${result.intervalAccuracyPct}%' : '--',
                color: const Color(0xFF0EA5E9),
                c: c,
              ),
              const SizedBox(width: 6),
              _ScoreMetricTile(
                label: 'Lekukan Cengkok',
                value: hasData ? '${result.similarityPct}%' : '--',
                color: const Color(0xFF10B981),
                c: c,
              ),
              const SizedBox(width: 6),
              _ScoreMetricTile(
                label: 'Napas & Vibrato',
                value: hasData ? '${result.stabilityVibratoPct}%' : '--',
                color: const Color(0xFFF59E0B),
                c: c,
              ),
            ],
          ),
          if (hasData && result.coachingHints.isNotEmpty) ...[
            const SizedBox(height: 8),
            for (final hint in result.coachingHints)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Padding(
                      padding: EdgeInsets.only(top: 4),
                      child: Icon(
                        Icons.tips_and_updates_rounded,
                        size: 13,
                        color: Color(0xFFF59E0B),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        hint,
                        style: TextStyle(
                          fontFamily: 'cairo',
                          fontSize: 11,
                          color: c.textSecondary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ],
      ),
    );
  }

  Widget _buildMajlisShareBar(
    ThemeColors c,
    bool isDark,
    MaqamAnalysisResult result,
  ) {
    final bool hasOwnCurve = result.userCurve.length >= 16;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: const Color(0xFF10B981).withValues(alpha: isDark ? 0.14 : 0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: const Color(0xFF10B981).withValues(alpha: 0.4),
        ),
      ),
      child: Row(
        children: [
          const Icon(Icons.groups_rounded, color: Color(0xFF10B981), size: 18),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              hasOwnCurve
                  ? 'Kirim rekaman gelombang Anda ke peserta Majlis agar bisa ditiru.'
                  : 'Bagikan pola gelombang ${PitchMaqamAnalyzer.maqamName(_selectedMaqam)} ke ruang Majlis.',
              style: TextStyle(
                fontFamily: 'cairo',
                fontSize: 11,
                color: c.text,
              ),
            ),
          ),
          const SizedBox(width: 8),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF10B981),
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              minimumSize: Size.zero,
            ),
            onPressed: _shareGuideToMaglis,
            child: const Text(
              'Kirim',
              style: TextStyle(
                fontFamily: 'cairo',
                fontSize: 11,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ],
      ),
    );
  }

  static String _hzToNoteName(double hz) {
    if (hz <= 0) return '--';
    const names = [
      'C', 'C#', 'D', 'D#', 'E', 'F', 'F#', 'G', 'G#', 'A', 'A#', 'B'
    ];
    final double midi = 69.0 + 12.0 * (math.log(hz / 440.0) / math.ln2);
    final int nearest = midi.round();
    final int octave = (nearest ~/ 12) - 1;
    final String name = names[((nearest % 12) + 12) % 12];
    return '$name$octave';
  }
}

class _TonicPresetChip extends StatelessWidget {
  final String label;
  final bool active;
  final ThemeColors c;
  final VoidCallback onTap;

  const _TonicPresetChip({
    required this.label,
    required this.active,
    required this.c,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: BoxDecoration(
          color: active
              ? const Color(0xFF0EA5E9).withValues(alpha: 0.18)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(6),
          border: Border.all(
            color: active
                ? const Color(0xFF0EA5E9)
                : c.border.withValues(alpha: 0.45),
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontFamily: 'cairo',
            fontSize: 9.5,
            fontWeight: FontWeight.w700,
            color: active ? const Color(0xFF0EA5E9) : c.textSecondary,
          ),
        ),
      ),
    );
  }
}

class _ScoreMetricTile extends StatelessWidget {
  final String label;
  final String value;
  final Color color;
  final ThemeColors c;

  const _ScoreMetricTile({
    required this.label,
    required this.value,
    required this.color,
    required this.c,
  });

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: color.withValues(alpha: 0.25)),
        ),
        child: Column(
          children: [
            Text(
              value,
              style: TextStyle(
                fontFamily: 'cairo',
                fontSize: 15,
                fontWeight: FontWeight.w900,
                color: color,
              ),
            ),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontFamily: 'cairo',
                fontSize: 10,
                fontWeight: FontWeight.w600,
                color: c.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _LegendDot extends StatelessWidget {
  final Color color;
  final String label;
  final ThemeColors c;

  const _LegendDot({
    required this.color,
    required this.label,
    required this.c,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 4),
        Text(
          label,
          style: TextStyle(
            fontFamily: 'cairo',
            fontSize: 10,
            fontWeight: FontWeight.w700,
            color: c.text,
          ),
        ),
      ],
    );
  }
}

/// CustomPainter rendering microtonal gridlines (highlighting Arab quarter-tones),
/// the translucent target pitch corridor, Arabic phrase cues, color-graded user voice
/// ribbon, and glowing live cursor playhead.
class _LivePitchRibbonPainter extends CustomPainter {
  final MaqamPhrasePreset preset;
  final List<double> scaleDegrees;
  final List<double?> timelineSemitones;
  final bool isLiveRollingMode;
  final double? playbackProgress;
  final double phraseSpeed;
  final bool isDark;
  final Color textColor;

  _LivePitchRibbonPainter({
    required this.preset,
    required this.scaleDegrees,
    required this.timelineSemitones,
    required this.isLiveRollingMode,
    required this.playbackProgress,
    required this.phraseSpeed,
    required this.isDark,
    required this.textColor,
  });

  static const double _leftAxisPad = 32.0;

  (double, double) _computeAdaptiveYRange() {
    double yMin = -2.2;
    double yMax = 12.2;
    for (final v in preset.curveSemitones) {
      if (v - 1.2 < yMin) yMin = v - 1.2;
      if (v + 1.2 > yMax) yMax = v + 1.2;
    }
    for (final v in timelineSemitones) {
      if (v == null) continue;
      if (v - 1.2 < yMin) yMin = v - 1.2;
      if (v + 1.2 > yMax) yMax = v + 1.2;
    }
    return (yMin.clamp(-14.5, -2.0), yMax.clamp(11.5, 16.0));
  }

  double _yForSemitone(double st, Size size, double yMin, double yMax) {
    final span = math.max(1.0, yMax - yMin);
    final norm = ((st.clamp(yMin, yMax) - yMin) / span);
    return size.height - 14.0 - norm * (size.height - 30.0);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final plotWidth = math.max(10.0, size.width - _leftAxisPad);
    final bounds = _computeAdaptiveYRange();
    final double yMin = bounds.$1;
    final double yMax = bounds.$2;

    // 1. Draw Maqam scale degree gridlines (highlighting 1/4 tone degrees with ¼ badge)
    final gridPaint = Paint()..strokeWidth = 0.8;
    for (final deg in scaleDegrees) {
      if (deg < yMin || deg > yMax) continue;
      final y = _yForSemitone(deg, size, yMin, yMax);
      final bool isQuarterTone = ((deg * 2).round() % 2 != 0);
      final bool isTonic = deg == 0.0;

      gridPaint.color = isTonic
          ? const Color(0xFFF59E0B).withValues(alpha: 0.45)
          : isQuarterTone
              ? const Color(0xFF0EA5E9).withValues(alpha: 0.35)
              : textColor.withValues(alpha: 0.14);

      if (isQuarterTone) {
        for (double x = _leftAxisPad; x < size.width; x += 8) {
          canvas.drawLine(
            Offset(x, y),
            Offset(math.min(x + 4, size.width), y),
            gridPaint,
          );
        }
      } else {
        canvas.drawLine(Offset(_leftAxisPad, y), Offset(size.width, y), gridPaint);
      }

      final String label = isTonic
          ? 'Qarar'
          : isQuarterTone
              ? '${deg.toStringAsFixed(1)}¼'
              : '+${deg.round()}';
      final tp = TextPainter(
        text: TextSpan(
          text: label,
          style: TextStyle(
            fontSize: 8.5,
            fontWeight: (isTonic || isQuarterTone) ? FontWeight.w800 : FontWeight.w500,
            color: isQuarterTone
                ? const Color(0xFF0EA5E9)
                : (isTonic ? const Color(0xFFF59E0B) : textColor.withValues(alpha: 0.7)),
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(2, y - tp.height * 0.5));
    }

    // 2. Draw Golden Target Corridor (±0.55 st translucent ribbon + center spine)
    final ref = preset.curveSemitones;
    if (ref.length >= 2) {
      final upperPts = <Offset>[];
      final lowerPts = <Offset>[];
      final centerPath = Path();

      for (int i = 0; i < ref.length; i++) {
        final x = _leftAxisPad + (i / (ref.length - 1)) * plotWidth;
        final y = _yForSemitone(ref[i], size, yMin, yMax);
        upperPts.add(Offset(x, _yForSemitone(ref[i] + 0.55, size, yMin, yMax)));
        lowerPts.add(Offset(x, _yForSemitone(ref[i] - 0.55, size, yMin, yMax)));
        if (i == 0) {
          centerPath.moveTo(x, y);
        } else {
          centerPath.lineTo(x, y);
        }
      }

      final corridorPath = Path()..moveTo(upperPts.first.dx, upperPts.first.dy);
      for (int i = 1; i < upperPts.length; i++) {
        corridorPath.lineTo(upperPts[i].dx, upperPts[i].dy);
      }
      for (int i = lowerPts.length - 1; i >= 0; i--) {
        corridorPath.lineTo(lowerPts[i].dx, lowerPts[i].dy);
      }
      corridorPath.close();

      canvas.drawPath(
        corridorPath,
        Paint()
          ..color = const Color(0xFFF59E0B).withValues(alpha: isDark ? 0.16 : 0.13)
          ..style = PaintingStyle.fill,
      );

      canvas.drawPath(
        centerPath,
        Paint()
          ..color = const Color(0xFFF59E0B)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.2
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round,
      );

      // Pinned Arabic word/syllable cues cleanly along the curve
      for (final cue in preset.cues) {
        final double cx = _leftAxisPad + cue.progress.clamp(0.05, 0.94) * plotWidth;
        final double cy =
            (_yForSemitone(preset.targetAtProgress(cue.progress), size, yMin, yMax) -
                    16.0)
                .clamp(2.0, size.height - 22.0);
        final tp = TextPainter(
          text: TextSpan(
            text: cue.arabicLabel,
            style: TextStyle(
              fontFamily: 'HafsSmart',
              fontSize: 12.5,
              color: isDark ? const Color(0xFFFDE68A) : const Color(0xFF92400E),
            ),
          ),
          textDirection: TextDirection.rtl,
        )..layout();
        tp.paint(canvas, Offset(cx - tp.width * 0.5, cy));
      }
    }

    // 3. Draw animated synth / Talqin playhead line & target dot
    if (playbackProgress != null) {
      final px = _leftAxisPad + playbackProgress!.clamp(0.0, 1.0) * plotWidth;
      final py = _yForSemitone(
        preset.targetAtProgress(playbackProgress!),
        size,
        yMin,
        yMax,
      );

      canvas.drawLine(
        Offset(px, 4),
        Offset(px, size.height - 4),
        Paint()
          ..color = const Color(0xFF0EA5E9).withValues(alpha: 0.6)
          ..strokeWidth = 1.6,
      );
      canvas.drawCircle(
        Offset(px, py),
        6.5,
        Paint()..color = const Color(0xFFF59E0B).withValues(alpha: 0.3),
      );
      canvas.drawCircle(
        Offset(px, py),
        3.8,
        Paint()..color = const Color(0xFFF59E0B),
      );
    }

    // 4. Draw time-aligned User Voice Pitch Trail with clean silence breaks (null)
    if (timelineSemitones.isNotEmpty) {
      final int expectedPhraseTicks =
          ((preset.durationSeconds / phraseSpeed.clamp(0.5, 2.0)) / 0.032)
              .round()
              .clamp(60, 220);

      final List<double?> visible = isLiveRollingMode
          ? (timelineSemitones.length > 140
              ? timelineSemitones.sublist(timelineSemitones.length - 140)
              : timelineSemitones)
          : timelineSemitones;
      final int denom = isLiveRollingMode
          ? 139
          : math.max(expectedPhraseTicks - 1, visible.length - 1);

      Offset? lastVoicedPt;
      double lastVoicedProg = 0.0;
      double lastVoicedVal = 0.0;

      for (int i = 0; i < visible.length; i++) {
        final cur = visible[i];
        if (cur == null) continue;
        final double p1 = (i / denom).clamp(0.0, 1.0);
        final x1 = _leftAxisPad + p1 * plotWidth;
        final y1 = _yForSemitone(cur, size, yMin, yMax);
        final curPt = Offset(x1, y1);

        final double? prev = i > 0 ? visible[i - 1] : null;
        if (prev != null) {
          final double p0 = ((i - 1) / denom).clamp(0.0, 1.0);
          final x0 = _leftAxisPad + p0 * plotWidth;
          final y0 = _yForSemitone(prev, size, yMin, yMax);
          final double targetAtPoint = preset.targetAtProgress(p1);
          final double err = (cur - targetAtPoint).abs();
          final Color segColor = err <= 0.65
              ? const Color(0xFF10B981)
              : (err <= 1.35 ? const Color(0xFFF59E0B) : const Color(0xFFEF4444));
          canvas.drawLine(
            Offset(x0, y0),
            curPt,
            Paint()
              ..color = segColor
              ..strokeWidth = 3.0
              ..strokeCap = StrokeCap.round,
          );
        }
        lastVoicedPt = curPt;
        lastVoicedProg = p1;
        lastVoicedVal = cur;
      }

      if (lastVoicedPt != null) {
        final double lastErr =
            (lastVoicedVal - preset.targetAtProgress(lastVoicedProg)).abs();
        final Color headColor = lastErr <= 0.65
            ? const Color(0xFF10B981)
            : (lastErr <= 1.35 ? const Color(0xFFF59E0B) : const Color(0xFFEF4444));
        canvas.drawCircle(
          lastVoicedPt,
          7.0,
          Paint()..color = headColor.withValues(alpha: 0.28),
        );
        canvas.drawCircle(
          lastVoicedPt,
          4.0,
          Paint()..color = headColor,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _LivePitchRibbonPainter oldDelegate) => true;
}
