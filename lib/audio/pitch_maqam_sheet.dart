import 'dart:async';
import 'dart:io' as io;
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:record/record.dart';
import 'package:share_plus/share_plus.dart';
import '../core/app_state.dart';
import '../maglis/maglis_controller.dart';
import '../ui/widgets/dialogs/dialog_base.dart';
import 'mad_duration_meter.dart';
import 'maqam_tone_synthesizer.dart';
import 'nagham_audio_import.dart';
import 'pitch_maqam_analyzer.dart';
import 'practice_studio_screen.dart';
import 'quran_audio_service.dart';

enum NaghamStudioTab { library, talqin, liveMirror, sullam, tunerDrill, history }

/// Interactive Tarannum & Nagham Studio:
/// - Perpustakaan 8 Maqamat (Bayyati, Hijaz, Nahawand, Rast, Saba, Sika, Ajam, Kurd)
///   with interactive tappable scale notes, mood/usage metadata, speed 0.5x–1.5x & Qari A–B Loop
/// - Real-time YIN/CMNDF F0 live ribbon (~31 Hz smooth cursor) + Microtonal Tuner (±cents) & Note Drill
/// - 1-tap Qarar & 3-Step Vocal Range Finder + Kunci Asli/Pribadi + Headphone Mode
/// - Pure-Dart Nay/Hum guide synthesizer, Talqin (Listen -> Auto-Imitate) & Ustadz curve capture
class PitchMaqamSheet extends StatefulWidget {
  final int? initialSurah;
  final int? initialAyah;
  final TilawahMaqam? initialMaqam;
  final NaghamStudioTab? initialTab;

  const PitchMaqamSheet({
    super.key,
    this.initialSurah,
    this.initialAyah,
    this.initialMaqam,
    this.initialTab,
  });

  static Future<void> show(
    BuildContext context, {
    int? initialSurah,
    int? initialAyah,
    TilawahMaqam? initialMaqam,
    NaghamStudioTab? initialTab,
  }) {
    final audio = QuranAudioService.instance;
    final int? playingSurah =
        audio.isPlaying && audio.activeSurah != null ? audio.activeSurah : null;
    final int? playingAyah =
        playingSurah != null ? (audio.activeAyah ?? 1) : null;
    final int resolvedSurah =
        initialSurah ?? playingSurah ?? AppState.instance.lastSurah;
    final int resolvedAyah = initialSurah != null
        ? (initialAyah ?? 1)
        : (playingAyah ?? AppState.instance.lastAyah);
    return Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (_) => PracticeStudioScreen(
          initialSurah: resolvedSurah,
          initialAyah: resolvedAyah,
          initialMaqam: initialMaqam,
          initialTab: initialTab,
        ),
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
  static const List<double> _speedOptions = [0.5, 0.75, 1.0, 1.25, 1.5];

  late TilawahMaqam _selectedMaqam;
  late TilawahMaqam _expandedLibraryMaqam;
  MaqamLevel _selectedLevel = MaqamLevel.nawa;
  late NaghamStudioTab _practiceMode;
  MaqamPhrasePreset? _activeRemotePreset;
  double _synthSpeed = 1.0;
  int? _customTargetSurah;
  int? _customTargetAyah;

  AudioRecorder? _studioRecorder;
  StreamSubscription<Uint8List>? _micSub;
  Uint8List _pcmCarry = Uint8List(0);
  bool _studioMicActive = false;
  bool _micStarting = false;
  String? _micError;

  // Calibration, 3-Step Vocal Range Finder & Manual Set-By-Ear
  Timer? _calibrationTimer;
  double _calibrationProgress = 0.0;
  int? _rangeWizardStep; // null | 1 (Qarar) | 2 (Lowest) | 3 (Highest)
  double? _pendingRangeMinHz;
  bool _manualRangeOpen = false;
  double _manualMinHz = 110.0;
  double _manualMaxHz = 330.0;

  // Talqin auto-handover & Teacher Audio Reference Capture workflow timers
  bool _talqinAwaitingUserAfterAudio = false;
  bool _capturingTeacherRef = false;
  Timer? _talqinPostAudioDelay;
  Timer? _talqinCaptureWindowTimer;
  double _talqinUserProgress = 0.0;

  // Library interactive note tap state & Tuner/Drill state
  TilawahMaqam? _tappedDegreeMaqam;
  int? _tappedDegreeIndex;
  double? _capturedTunerTargetHz;
  bool _tunerPlayingScale = false;
  bool _drillPhraseMode = false;
  int _drillStepIndex = 0;
  double _drillHoldProgress = 0.0;
  final Set<int> _drillPassedSteps = <int>{};
  bool _drillCompleted = false;
  DateTime? _lastDrillFrameAt;

  @override
  void initState() {
    super.initState();
    _selectedMaqam = widget.initialMaqam ?? TilawahMaqam.nahawand;
    _expandedLibraryMaqam = _selectedMaqam;
    _practiceMode = widget.initialTab ?? NaghamStudioTab.talqin;
    final analyzer = PitchMaqamAnalyzer.instance;
    if (analyzer.incomingRemoteGuideNotifier.value != null &&
        widget.initialTab == null) {
      _activeRemotePreset = analyzer.incomingRemoteGuideNotifier.value;
      _selectedMaqam = _activeRemotePreset!.maqam;
      _expandedLibraryMaqam = _selectedMaqam;
      _selectedLevel = _activeRemotePreset!.level;
    }
    _manualMinHz = analyzer.vocalMinHz ?? 110.0;
    _manualMaxHz = analyzer.vocalMaxHz ?? 330.0;
    analyzer.revision.addListener(_onAnalyzerTick);
    unawaited(analyzer.loadPreferences().then((_) {
      if (!mounted) return;
      setState(() {
        _manualMinHz = analyzer.vocalMinHz ?? _manualMinHz;
        _manualMaxHz = analyzer.vocalMaxHz ?? _manualMaxHz;
      });
    }));
  }

  @override
  void dispose() {
    PitchMaqamAnalyzer.instance.revision.removeListener(_onAnalyzerTick);
    _calibrationTimer?.cancel();
    _talqinPostAudioDelay?.cancel();
    _talqinCaptureWindowTimer?.cancel();
    PitchMaqamAnalyzer.instance.isCalibratingNotifier.value = false;
    unawaited(_stopStudioMic());
    unawaited(MaqamToneSynthesizer.instance.stop());
    super.dispose();
  }

  List<MaqamDrillNote> get _activeDrillNotes =>
      PitchMaqamAnalyzer.buildDrillNotesForPreset(
        _currentPreset,
        scaleMode: !_drillPhraseMode,
      );

  void _onAnalyzerTick() {
    if (!mounted || _practiceMode != NaghamStudioTab.tunerDrill) return;
    final analyzer = PitchMaqamAnalyzer.instance;
    if (analyzer.isCalibrating || _drillCompleted) return;
    if (!analyzer.headphoneMode && MaqamToneSynthesizer.instance.isPlaying) {
      return;
    }
    final sample = analyzer.latestSampleNotifier.value;
    final now = DateTime.now();
    final int dtMs = _lastDrillFrameAt == null
        ? 32
        : now.difference(_lastDrillFrameAt!).inMilliseconds.clamp(16, 250);
    _lastDrillFrameAt = now;

    if (sample == null || !sample.isVoiced) {
      if (_drillHoldProgress > 0.0) {
        setState(() {
          _drillHoldProgress = math.max(0.0, _drillHoldProgress - dtMs / 2000.0);
        });
      }
      return;
    }

    final notes = _activeDrillNotes;
    if (notes.isEmpty) return;
    final int safeStep = _drillStepIndex.clamp(0, notes.length - 1);
    final double targetSt = notes[safeStep].semitone;
    final double tonic = analyzer.effectiveGuideTonicHz(_selectedMaqam);
    final double singerSt = 12.0 * (math.log(sample.hz / tonic) / math.ln2);
    double bestErr = double.infinity;
    for (int oct = -1; oct <= 1; oct++) {
      final err = (singerSt - (targetSt + oct * 12.0)).abs();
      if (err < bestErr) bestErr = err;
    }
    final bool onTarget = bestErr <= 0.38;

    if (onTarget) {
      final double nextProg = (_drillHoldProgress + dtMs / 900.0).clamp(0.0, 1.0);
      if (nextProg >= 1.0) {
        setState(() {
          _drillPassedSteps.add(safeStep);
          _drillHoldProgress = 0.0;
          if (safeStep + 1 < notes.length) {
            _drillStepIndex = safeStep + 1;
          } else {
            _drillCompleted = true;
          }
        });
      } else {
        setState(() => _drillHoldProgress = nextProg);
      }
    } else if (_drillHoldProgress > 0.0) {
      setState(() {
        _drillHoldProgress = math.max(0.0, _drillHoldProgress - dtMs / 1700.0);
      });
    }
  }

  MaqamPhrasePreset get _currentPreset {
    if (_activeRemotePreset != null) return _activeRemotePreset!;
    if (_practiceMode == NaghamStudioTab.sullam) {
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
          // Mute while speaker guide sounds unless Mode Headphone is enabled
          if (!PitchMaqamAnalyzer.instance.headphoneMode &&
              MaqamToneSynthesizer.instance.isPlaying) {
            return;
          }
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

  Future<void> _runVocalCalibration({int? wizardStep}) async {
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
        unawaited(_finishVocalCalibration(wizardStep: wizardStep));
      }
    });
  }

  Future<void> _finishVocalCalibration({int? wizardStep}) async {
    final analyzer = PitchMaqamAnalyzer.instance;
    if (wizardStep == null || wizardStep == 1) {
      final hz = await analyzer.finishCalibration();
      if (!mounted) return;
      setState(() => _calibrationProgress = 0.0);
      if (hz != null && wizardStep == 1) {
        setState(() => _rangeWizardStep = 2);
        return;
      }
      final msg = hz != null
          ? 'Nada dasar (Qarar) tersimpan di ${hz.round()} Hz (${_hzToNoteName(hz)})'
          : 'Suara belum terdeteksi saat kalibrasi — coba dekatkan ke mikrofon.';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(msg, style: const TextStyle(fontFamily: 'cairo')),
          duration: const Duration(seconds: 3),
        ),
      );
      return;
    }

    if (wizardStep == 2) {
      final low = analyzer.finishCalibrationSample(quantile: 0.15);
      if (!mounted) return;
      setState(() => _calibrationProgress = 0.0);
      if (low == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Nada rendah belum terdeteksi — ulangi Tahap 2.',
              style: TextStyle(fontFamily: 'cairo'),
            ),
          ),
        );
        return;
      }
      setState(() {
        _pendingRangeMinHz = low;
        _rangeWizardStep = 3;
      });
      return;
    }

    if (wizardStep == 3) {
      final high = analyzer.finishCalibrationSample(quantile: 0.85);
      if (!mounted) return;
      setState(() => _calibrationProgress = 0.0);
      if (high == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Nada tinggi belum terdeteksi — ulangi Tahap 3.',
              style: TextStyle(fontFamily: 'cairo'),
            ),
          ),
        );
        return;
      }
      final double rawMin = _pendingRangeMinHz ?? analyzer.userTonicHz;
      final double low = math.min(rawMin, high);
      final double top = math.max(rawMin, high);
      await analyzer.setVocalRange(minHz: low, maxHz: top);
      if (!mounted) return;
      setState(() {
        _rangeWizardStep = null;
        _pendingRangeMinHz = null;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Rentang Vokal tersimpan: ${low.round()} Hz (${_hzToNoteName(low)}) – ${top.round()} Hz (${_hzToNoteName(top)})',
            style: const TextStyle(fontFamily: 'cairo'),
          ),
          duration: const Duration(seconds: 3),
        ),
      );
    }
  }

  void _cancelTalqinWorkflow() {
    _talqinAwaitingUserAfterAudio = false;
    _capturingTeacherRef = false;
    _talqinPostAudioDelay?.cancel();
    _talqinCaptureWindowTimer?.cancel();
    _talqinUserProgress = 0.0;
  }

  /// Plays synth guide (or authentic custom recorded/uploaded WAV if attached) and
  /// (in Talqin mode) hands over cleanly to the live microphone without speaker echo!
  Future<void> _playGuide({required bool handOverToMic}) async {
    _cancelTalqinWorkflow();
    final synth = MaqamToneSynthesizer.instance;
    if (synth.isPlaying) {
      _tunerPlayingScale = false;
      await synth.stop();
      if (mounted) setState(() {});
      return;
    }

    await QuranAudioService.instance.stop();
    if (!PitchMaqamAnalyzer.instance.headphoneMode && _studioMicActive) {
      await _stopStudioMic();
    }

    final preset = _currentPreset;
    final analyzer = PitchMaqamAnalyzer.instance;
    if (handOverToMic) {
      analyzer.reset();
    }
    final bool isSullam = _practiceMode == NaghamStudioTab.sullam;
    final Uint8List? customWav =
        !isSullam ? analyzer.referenceWavFor(preset.customWavKey) : null;
    _tunerPlayingScale = isSullam;

    void onFinishPlayback() {
      if (!mounted) return;
      _tunerPlayingScale = false;
      if (!handOverToMic) return;
      _talqinAwaitingUserAfterAudio = true;
      setState(() => _talqinUserProgress = 0.0);
      final int delayMs = analyzer.headphoneMode ? 60 : 220;
      _talqinPostAudioDelay?.cancel();
      _talqinPostAudioDelay = Timer(Duration(milliseconds: delayMs), () {
        if (!mounted || !_talqinAwaitingUserAfterAudio) return;
        unawaited(_beginTalqinImitationWindow(preset));
      });
    }

    if (customWav != null) {
      await synth.playWavBytes(
        customWav,
        speed: _synthSpeed,
        onCompleted: onFinishPlayback,
      );
    } else {
      await synth.playPreset(
        preset,
        tonicHz: analyzer.effectiveGuideTonicHz(_selectedMaqam),
        speed: _synthSpeed,
        asScaleSteps: isSullam,
        onCompleted: onFinishPlayback,
      );
    }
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
        if (_practiceMode == NaghamStudioTab.talqin && _studioMicActive) {
          unawaited(_stopStudioMic());
        }
        // Auto-save real voice take cleanly when imitation capture completes
        if (PitchMaqamAnalyzer.instance.samples.length >= 10) {
          unawaited(_saveActiveTakeToHistory(silent: true));
        }
      }
    });
  }

  Future<void> _saveActiveTakeToHistory({bool silent = false}) async {
    final analyzer = PitchMaqamAnalyzer.instance;
    final preset = _currentPreset;
    final result = analyzer.analyzeAgainst(_selectedMaqam, preset: preset);
    if (result.userCurve.length < 4 && !analyzer.hasRecordedTakeAudio) {
      if (!silent && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Belum ada suara terekam untuk disimpan.',
              style: TextStyle(fontFamily: 'cairo'),
            ),
          ),
        );
      }
      return;
    }
    final pcm16 = analyzer.exportRecordedPcm16();
    final Uint8List? wavBytes = pcm16 == null
        ? null
        : MaqamToneSynthesizer.encodeWavMono16(
            pcm16,
            sampleRate: PitchMaqamAnalyzer.sampleRate,
          );
    final saved = await analyzer.saveCurrentTake(
      maqam: _selectedMaqam,
      level: _selectedLevel,
      preset: preset,
      result: result,
      wavBytes: wavBytes,
    );
    if (!mounted || saved == null) return;
    if (!silent) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Take tersimpan ke Riwayat (Skor ${saved.overallScorePct}%)!',
            style: const TextStyle(fontFamily: 'cairo'),
          ),
          duration: const Duration(seconds: 2),
        ),
      );
    }
  }

  Future<void> _replayOriginalVoiceTake() async {
    final analyzer = PitchMaqamAnalyzer.instance;
    final pcm16 = analyzer.exportRecordedPcm16();
    if (pcm16 == null) {
      await _replayUserMelody();
      return;
    }
    _cancelTalqinWorkflow();
    await QuranAudioService.instance.stop();
    final wav = MaqamToneSynthesizer.encodeWavMono16(
      pcm16,
      sampleRate: PitchMaqamAnalyzer.sampleRate,
    );
    await MaqamToneSynthesizer.instance.playWavBytes(wav, speed: _synthSpeed);
  }

  Future<void> _playHistoryTake(NaghamTakeRecord take) async {
    _cancelTalqinWorkflow();
    await QuranAudioService.instance.stop();
    final analyzer = PitchMaqamAnalyzer.instance;
    final wav = await analyzer.loadTakeWavBytes(take);
    if (wav != null) {
      await MaqamToneSynthesizer.instance.playWavBytes(wav, speed: _synthSpeed);
      return;
    }
    if (take.curveSemitones.length >= 3) {
      await MaqamToneSynthesizer.instance.playCurve(
        curveSemitones: take.curveSemitones,
        tonicHz: take.tonicHz,
        durationSeconds: take.durationSec.clamp(1.8, 8.0),
        speed: _synthSpeed,
      );
    }
  }

  Future<void> _shareHistoryTake(NaghamTakeRecord take) async {
    final text =
        'Latihan Maqam ${PitchMaqamAnalyzer.maqamName(take.maqam)} — ${take.presetTitle}\n'
        'Skor Total: ${take.overallScorePct}% (Interval ${take.intervalAccuracyPct}% | Cengkok ${take.similarityPct}% | Napas ${take.stabilityVibratoPct}%)';
    try {
      if (!kIsWeb &&
          take.wavFilePath != null &&
          await io.File(take.wavFilePath!).exists()) {
        await SharePlus.instance.share(
          ShareParams(
            files: [XFile(take.wavFilePath!, mimeType: 'audio/wav')],
            text: text,
          ),
        );
        return;
      }
      await SharePlus.instance.share(ShareParams(text: text));
    } catch (_) {}
  }

  Future<void> _startTeacherReferenceCapture() async {
    _cancelTalqinWorkflow();
    await MaqamToneSynthesizer.instance.stop();
    await QuranAudioService.instance.stop();
    final analyzer = PitchMaqamAnalyzer.instance;
    analyzer.reset();
    await _startStudioMic(resetExisting: true);
    if (!mounted || !_isAnyMicCapturing) return;

    setState(() {
      _capturingTeacherRef = true;
      _talqinUserProgress = 0.0;
    });
    const double totalMs = 8000.0;
    final sw = Stopwatch()..start();
    _talqinCaptureWindowTimer?.cancel();
    _talqinCaptureWindowTimer =
        Timer.periodic(const Duration(milliseconds: 40), (t) {
      if (!mounted || !_capturingTeacherRef) {
        t.cancel();
        return;
      }
      final p = (sw.elapsedMilliseconds / totalMs).clamp(0.0, 1.0);
      setState(() => _talqinUserProgress = p);
      if (p >= 1.0) {
        t.cancel();
        unawaited(_finishTeacherReferenceCapture());
      }
    });
  }

  Future<void> _finishTeacherReferenceCapture() async {
    _talqinCaptureWindowTimer?.cancel();
    _capturingTeacherRef = false;
    if (_studioMicActive) {
      await _stopStudioMic();
    }
    final analyzer = PitchMaqamAnalyzer.instance;
    final pcm16 = analyzer.exportRecordedPcm16();
    Uint8List? wavBytes;
    MaqamPhrasePreset? custom;
    if (pcm16 != null) {
      wavBytes = MaqamToneSynthesizer.encodeWavMono16(
        pcm16,
        sampleRate: PitchMaqamAnalyzer.sampleRate,
      );
      final floats = Float32List(pcm16.length);
      for (int i = 0; i < pcm16.length; i++) {
        floats[i] = pcm16[i] / 32768.0;
      }
      custom = analyzer.extractCustomPresetFrom16kHz(
        samples16kHz: floats,
        maqam: _selectedMaqam,
        level: _selectedLevel,
        title: 'Contoh Audio Guru (${PitchMaqamAnalyzer.maqamName(_selectedMaqam)})',
        backingWavBytes: wavBytes,
      );
    }
    custom ??= analyzer.buildCustomPresetFromSession(
      maqam: _selectedMaqam,
      level: _selectedLevel,
    );

    if (!mounted) return;
    if (custom == null) {
      setState(() => _talqinUserProgress = 0.0);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Suara belum cukup panjang untuk dijadikan referensi — coba rekam 2–8 detik.',
            style: TextStyle(fontFamily: 'cairo'),
          ),
        ),
      );
      return;
    }
    analyzer.reset();
    setState(() {
      _talqinUserProgress = 0.0;
      _activeRemotePreset = custom;
      _practiceMode = NaghamStudioTab.talqin;
    });
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text(
          'Audio & kurva guru berhasil dimuat! Ketuk "Putar & Tiru" untuk berlatih.',
          style: TextStyle(fontFamily: 'cairo'),
        ),
        duration: Duration(seconds: 3),
      ),
    );
  }

  Future<void> _openAddNoteDialog(
    MaqamPhrasePreset preset,
    double? activeProgress,
  ) async {
    final c = AppState.instance.colors;
    final double prog = (activeProgress ?? 0.5).clamp(0.0, 1.0);
    final double timeSec = prog * preset.durationSeconds;
    final ctrl = TextEditingController();
    final quickTags = [
      'Ambil napas',
      'Cengkok -¼ nada',
      'Nada tinggi (Jawab)',
      'Tahan lembut (Mad)',
    ];
    final String? resultText = await showDialog<String>(
      context: context,
      builder: (dlgCtx) => AlertDialog(
        backgroundColor: c.surface,
        title: Text(
          'Catat di Detik ${timeSec.toStringAsFixed(1)}d',
          style: TextStyle(
            fontFamily: 'cairo',
            fontSize: 15,
            fontWeight: FontWeight.w800,
            color: c.text,
          ),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final tag in quickTags)
                  ActionChip(
                    label: Text(tag, style: const TextStyle(fontSize: 11)),
                    onPressed: () {
                      ctrl.text = tag;
                    },
                  ),
              ],
            ),
            const SizedBox(height: 10),
            TextField(
              controller: ctrl,
              autofocus: true,
              decoration: const InputDecoration(
                hintText: 'Tulis catatan teknik / titik napas...',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dlgCtx).pop(),
            child: const Text('Batal'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(dlgCtx).pop(ctrl.text.trim()),
            child: const Text('Simpan Catatan'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (resultText != null && resultText.isNotEmpty) {
      await PitchMaqamAnalyzer.instance.addClipNote(
        presetId: preset.id,
        progress: prog,
        timeSec: timeSec,
        text: resultText,
      );
    }
  }

  Future<void> _openCustomAudioSourceDialog() async {
    final c = AppState.instance.colors;
    int pickSurah = _customTargetSurah ??
        widget.initialSurah ??
        _currentPreset.linkedSurah ??
        1;
    int pickAyah = _customTargetAyah ??
        widget.initialAyah ??
        _currentPreset.linkedAyah ??
        1;
    QariReciter pickQari = QuranAudioService.instance.selectedQari;
    final pathCtrl = TextEditingController();

    await showDialog<void>(
      context: context,
      builder: (dlgCtx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          backgroundColor: c.surface,
          title: Text(
            'Gunakan Audio Sendiri / Qari Lain',
            style: TextStyle(
              fontFamily: 'cairo',
              fontSize: 15,
              fontWeight: FontWeight.w800,
              color: c.text,
            ),
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // 1. Impor file audio (Web Audio API MP3/WAV/M4A or native .wav)
                if (supportsBrowserAudioImport)
                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF0EA5E9),
                      foregroundColor: Colors.white,
                    ),
                    onPressed: () async {
                      final imported = await pickAndDecodeAudioFile16kHz();
                      if (imported == null || !mounted) return;
                      final int len = imported.samples16kHz.length;
                      final pcm16 = Int16List(len);
                      for (int i = 0; i < len; i++) {
                        pcm16[i] = (imported.samples16kHz[i] * 32767.0)
                            .round()
                            .clamp(-32767, 32767);
                      }
                      final wav = MaqamToneSynthesizer.encodeWavMono16(
                        pcm16,
                        sampleRate: PitchMaqamAnalyzer.sampleRate,
                      );
                      final preset = PitchMaqamAnalyzer.instance
                          .extractCustomPresetFrom16kHz(
                        samples16kHz: imported.samples16kHz,
                        maqam: _selectedMaqam,
                        level: _selectedLevel,
                        title: 'Audio: ${imported.fileName}',
                        backingWavBytes: wav,
                      );
                      if (!dlgCtx.mounted) return;
                      Navigator.of(dlgCtx).pop();
                      if (preset == null) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text(
                              'Vokal tidak terdeteksi jelas di file audio tersebut.',
                              style: TextStyle(fontFamily: 'cairo'),
                            ),
                          ),
                        );
                        return;
                      }
                      PitchMaqamAnalyzer.instance.reset();
                      setState(() {
                        _activeRemotePreset = preset;
                        _practiceMode = NaghamStudioTab.talqin;
                      });
                    },
                    icon: const Icon(Icons.upload_file_rounded, size: 18),
                    label: const Text(
                      'Impor File Audio (MP3 / WAV / M4A)',
                      style: TextStyle(fontFamily: 'cairo', fontSize: 12),
                    ),
                  )
                else ...[
                  Text(
                    'Muat File .WAV Lokal:',
                    style: TextStyle(
                      fontFamily: 'cairo',
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: c.text,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: pathCtrl,
                          decoration: const InputDecoration(
                            hintText: '/storage/.../contoh.wav',
                            isDense: true,
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      ElevatedButton(
                        onPressed: () async {
                          final rawPath = pathCtrl.text.trim();
                          if (rawPath.isEmpty) return;
                          try {
                            final f = io.File(rawPath);
                            if (!await f.exists()) return;
                            final rawBytes = await f.readAsBytes();
                            final samples = PitchMaqamAnalyzer
                                .decodeWavTo16kHzMono(rawBytes);
                            if (samples == null) return;
                            final preset = PitchMaqamAnalyzer.instance
                                .extractCustomPresetFrom16kHz(
                              samples16kHz: samples,
                              maqam: _selectedMaqam,
                              level: _selectedLevel,
                              title:
                                  'WAV: ${rawPath.split(RegExp(r"[/\\]")).last}',
                              backingWavBytes: rawBytes,
                            );
                            if (preset != null && mounted && dlgCtx.mounted) {
                              Navigator.of(dlgCtx).pop();
                              PitchMaqamAnalyzer.instance.reset();
                              setState(() {
                                _activeRemotePreset = preset;
                                _practiceMode = NaghamStudioTab.talqin;
                              });
                            }
                          } catch (_) {}
                        },
                        child: const Text('Muat'),
                      ),
                    ],
                  ),
                ],
                const SizedBox(height: 8),
                // 2. Rekam langsung dari mic / speaker (kaset / guru / YouTube)
                OutlinedButton.icon(
                  onPressed: () {
                    Navigator.of(dlgCtx).pop();
                    unawaited(_startTeacherReferenceCapture());
                  },
                  icon: const Icon(Icons.mic_rounded, size: 17),
                  label: const Text(
                    'Rekam Suara Guru / Speaker (maks 8d)',
                    style: TextStyle(fontFamily: 'cairo', fontSize: 11.5),
                  ),
                ),
                const Divider(height: 20),
                // 3. Pilih Ayat & Qari EveryAyah bebas
                Text(
                  'Atau Pilih Ayat & Qari Referensi (EveryAyah):',
                  style: TextStyle(
                    fontFamily: 'cairo',
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                    color: c.text,
                  ),
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Expanded(
                      child: DropdownButtonFormField<int>(
                        initialValue: pickSurah,
                        isDense: true,
                        decoration: const InputDecoration(
                          labelText: 'Surah',
                          border: OutlineInputBorder(),
                        ),
                        items: [
                          for (int s = 1; s <= 114; s++)
                            DropdownMenuItem(value: s, child: Text('QS $s')),
                        ],
                        onChanged: (v) {
                          if (v != null) setDlg(() => pickSurah = v);
                        },
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: DropdownButtonFormField<int>(
                        initialValue: pickAyah.clamp(1, 286),
                        isDense: true,
                        decoration: const InputDecoration(
                          labelText: 'Ayat',
                          border: OutlineInputBorder(),
                        ),
                        items: [
                          for (int a = 1; a <= 286; a++)
                            DropdownMenuItem(value: a, child: Text('Ayat $a')),
                        ],
                        onChanged: (v) {
                          if (v != null) setDlg(() => pickAyah = v);
                        },
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                DropdownButtonFormField<String>(
                  initialValue: pickQari.id,
                  isDense: true,
                  decoration: const InputDecoration(
                    labelText: 'Qari',
                    border: OutlineInputBorder(),
                  ),
                  items: [
                    for (final q in QariCatalog.all)
                      DropdownMenuItem(value: q.id, child: Text(q.shortName)),
                  ],
                  onChanged: (id) {
                    if (id != null) setDlg(() => pickQari = QariCatalog.byId(id));
                  },
                ),
                const SizedBox(height: 8),
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF10B981),
                    foregroundColor: Colors.white,
                  ),
                  onPressed: () {
                    Navigator.of(dlgCtx).pop();
                    setState(() {
                      _customTargetSurah = pickSurah;
                      _customTargetAyah = pickAyah;
                    });
                    unawaited(QuranAudioService.instance.setQari(pickQari));
                    unawaited(
                      QuranAudioService.instance.play(
                        surah: pickSurah,
                        ayah: pickAyah,
                        continuous: false,
                      ),
                    );
                  },
                  icon: const Icon(Icons.record_voice_over_rounded, size: 17),
                  label: Text('Terapkan QS $pickSurah:$pickAyah & Putar'),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dlgCtx).pop(),
              child: const Text('Tutup'),
            ),
          ],
        ),
      ),
    );
    pathCtrl.dispose();
  }

  Future<void> _playDegreeTap(TilawahMaqam maqam, int degreeIdx) async {
    _cancelTalqinWorkflow();
    await QuranAudioService.instance.stop();
    if (!PitchMaqamAnalyzer.instance.headphoneMode && _studioMicActive) {
      await _stopStudioMic();
    }
    final degrees = PitchMaqamAnalyzer.maqamScaleDegrees[maqam] ??
        const [0.0, 2.0, 3.0, 5.0, 7.0];
    if (degreeIdx < 0 || degreeIdx >= degrees.length) return;
    setState(() {
      _tappedDegreeMaqam = maqam;
      _tappedDegreeIndex = degreeIdx;
    });
    await MaqamToneSynthesizer.instance.playSingleNote(
      semitone: degrees[degreeIdx],
      tonicHz: PitchMaqamAnalyzer.instance.effectiveGuideTonicHz(maqam),
      onCompleted: () {
        if (!mounted) return;
        if (_tappedDegreeMaqam == maqam && _tappedDegreeIndex == degreeIdx) {
          setState(() {
            _tappedDegreeMaqam = null;
            _tappedDegreeIndex = null;
          });
        }
      },
    );
  }

  Future<void> _playQariExample(
    MaqamQariClip clip, {
    required bool abLoop,
  }) async {
    _cancelTalqinWorkflow();
    await MaqamToneSynthesizer.instance.stop();
    if (!PitchMaqamAnalyzer.instance.headphoneMode && _studioMicActive) {
      await _stopStudioMic();
    }
    final audio = QuranAudioService.instance;
    await audio.setQari(QariCatalog.byId(clip.qariId));
    await audio.setPlaybackSpeed(_synthSpeed);
    if (abLoop && clip.endAyah >= clip.startAyah) {
      await audio.playLoopRange(
        surah: clip.surah,
        startAyah: clip.startAyah,
        endAyah: clip.endAyah,
        repeatTotal: 3,
      );
    } else {
      audio.clearLoop();
      await audio.play(
        surah: clip.surah,
        ayah: clip.startAyah,
        continuous: true,
      );
    }
  }

  Future<void> _playOfflineMaqamClip(
    MaqamReferenceClip clip, {
    required bool loop,
  }) async {
    _cancelTalqinWorkflow();
    await QuranAudioService.instance.stop();
    if (!PitchMaqamAnalyzer.instance.headphoneMode && _studioMicActive) {
      await _stopStudioMic();
    }
    final synth = MaqamToneSynthesizer.instance;
    if (synth.isPlaying &&
        synth.activeAssetIdNotifier.value == clip.id &&
        synth.activeAssetLoopingNotifier.value == loop) {
      await synth.stop();
      return;
    }
    await synth.playAsset(
      clip.assetPath,
      clipId: clip.id,
      speed: _synthSpeed,
      loop: loop,
    );
  }

  String _formatMmSs(Duration d) {
    final totalSec = d.inSeconds.clamp(0, 3599);
    final m = totalSec ~/ 60;
    final s = (totalSec % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  void _cycleSpeed() {
    final idx = _speedOptions.indexWhere((s) => (s - _synthSpeed).abs() < 0.02);
    final next = _speedOptions[(idx + 1) % _speedOptions.length];
    setState(() => _synthSpeed = next);
  }

  String _formatSpeed(double spd) =>
      spd == spd.roundToDouble() ? '${spd.toStringAsFixed(0)}.0x' : '${spd}x';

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
            analyzer.vocalMinHzNotifier,
            analyzer.vocalMaxHzNotifier,
            analyzer.headphoneModeNotifier,
            analyzer.useOriginalKeyNotifier,
            analyzer.incomingRemoteGuideNotifier,
            analyzer.historyNotifier,
            analyzer.notesNotifier,
            analyzer.streakDaysNotifier,
            synth.isPlayingNotifier,
            synth.playbackProgressNotifier,
            synth.activeAssetIdNotifier,
            synth.activeAssetLoopingNotifier,
            synth.playbackPositionNotifier,
            synth.playbackDurationNotifier,
            QuranAudioService.instance.isPlayingNotifier,
            QuranAudioService.instance.loopConfigNotifier,
            QuranAudioService.instance.selectedQariNotifier,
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

                  // Recording Teacher Reference Banner when active
                  if (_capturingTeacherRef)
                    Container(
                      margin: const EdgeInsets.only(bottom: 8),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 8),
                      decoration: BoxDecoration(
                        color: const Color(0xFFEF4444)
                            .withValues(alpha: isDark ? 0.2 : 0.1),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: const Color(0xFFEF4444)),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.fiber_manual_record_rounded,
                              color: Color(0xFFEF4444), size: 16),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'Merekam Audio Referensi Guru / Speaker...',
                                  style: TextStyle(
                                    fontFamily: 'cairo',
                                    fontSize: 11,
                                    fontWeight: FontWeight.w800,
                                    color: Color(0xFFEF4444),
                                  ),
                                ),
                                const SizedBox(height: 3),
                                LinearProgressIndicator(
                                  value: _talqinUserProgress,
                                  minHeight: 4,
                                  color: const Color(0xFFEF4444),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          ElevatedButton(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFFEF4444),
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 10, vertical: 4),
                              minimumSize: Size.zero,
                            ),
                            onPressed: () =>
                                unawaited(_finishTeacherReferenceCapture()),
                            child: const Text('Selesai',
                                style: TextStyle(
                                    fontSize: 11, fontWeight: FontWeight.w800)),
                          ),
                        ],
                      ),
                    ),

                  // 2. Mode Switcher (Perpustakaan | Talqin | Live Mirror | Sullam | Tuner & Drill | Riwayat)
                  _buildPracticeModeBar(c, isDark, isId),
                  const SizedBox(height: 10),

                  // 3. Dedicated views for Maqam Library, Microtonal Tuner/Drill & History
                  if (_practiceMode == NaghamStudioTab.library) ...[
                    _buildCalibrationStrip(c, isDark, isId, analyzer),
                    const SizedBox(height: 10),
                    _buildLibraryView(c, isDark, isId, analyzer),
                  ] else if (_practiceMode == NaghamStudioTab.tunerDrill) ...[
                    _buildMaqamSelector(c, isDark),
                    const SizedBox(height: 8),
                    _buildCalibrationStrip(c, isDark, isId, analyzer),
                    const SizedBox(height: 10),
                    _buildTunerDrillView(c, isDark, isId, analyzer, latestSample),
                  ] else if (_practiceMode == NaghamStudioTab.history) ...[
                    _buildHistoryView(c, isDark, isId, analyzer),
                  ] else ...[
                    // Standard Pitch Ribbon Studio (Talqin | Live Mirror | Sullam)
                    _buildMaqamSelector(c, isDark),
                    if (_practiceMode != NaghamStudioTab.sullam &&
                        _activeRemotePreset == null) ...[
                      const SizedBox(height: 8),
                      _buildLevelSelector(c, isDark),
                    ],
                    const SizedBox(height: 8),
                    _buildCalibrationStrip(c, isDark, isId, analyzer),
                    const SizedBox(height: 10),
                    _buildPhraseHeader(
                      c,
                      isDark,
                      preset,
                      result,
                      latestSample,
                      madState,
                    ),
                    const SizedBox(height: 8),
                    _buildPitchRibbonCanvas(
                      c,
                      isDark,
                      preset,
                      result,
                      latestSample,
                      activeProgress,
                    ),
                    const SizedBox(height: 10),
                    _buildActionControls(
                        c, isDark, isId, result, preset, activeProgress),
                    const SizedBox(height: 10),
                    _buildEvaluationCard(c, isDark, result),
                  ],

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
                'YIN Microtonal • 8 Maqamat • Qarar ${analyzer.userTonicHz.round()} Hz${analyzer.autoTonicEnabled ? " (Auto)" : ""}',
                style: TextStyle(
                  fontFamily: 'cairo',
                  fontSize: 11,
                  color: c.textSecondary,
                ),
              ),
            ],
          ),
        ),
        // Streak badge when active
        if (analyzer.streakDays > 0)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
            margin: const EdgeInsets.only(right: 6),
            decoration: BoxDecoration(
              color: const Color(0xFFF59E0B)
                  .withValues(alpha: isDark ? 0.25 : 0.14),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                  color: const Color(0xFFF59E0B).withValues(alpha: 0.6)),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.local_fire_department_rounded,
                    size: 13.5, color: Color(0xFFF59E0B)),
                const SizedBox(width: 2),
                Text(
                  '${analyzer.streakDays}h',
                  style: const TextStyle(
                    fontFamily: 'cairo',
                    fontSize: 10.5,
                    fontWeight: FontWeight.w800,
                    color: Color(0xFFF59E0B),
                  ),
                ),
              ],
            ),
          ),
        // Headphone monitor toggle (disables speaker mute lock & softens RMS gate)
        Tooltip(
          message: analyzer.headphoneMode
              ? 'Mode Headphone Aktif (mic tetap merekam saat panduan bunyi)'
              : 'Aktifkan Mode Headphone / Earphone',
          child: InkWell(
            onTap: () => analyzer.setHeadphoneMode(!analyzer.headphoneMode),
            borderRadius: BorderRadius.circular(10),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
              margin: const EdgeInsets.only(right: 6),
              decoration: BoxDecoration(
                color: analyzer.headphoneMode
                    ? const Color(0xFF0EA5E9)
                        .withValues(alpha: isDark ? 0.28 : 0.14)
                    : c.border.withValues(alpha: 0.25),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: analyzer.headphoneMode
                      ? const Color(0xFF0EA5E9)
                      : c.border.withValues(alpha: 0.5),
                ),
              ),
              child: Icon(
                Icons.headphones_rounded,
                size: 16,
                color: analyzer.headphoneMode
                    ? const Color(0xFF0EA5E9)
                    : c.textSecondary,
              ),
            ),
          ),
        ),
        // Speed pill cycling 0.5x -> 0.75x -> 1.0x -> 1.5x
        InkWell(
          onTap: _cycleSpeed,
          borderRadius: BorderRadius.circular(10),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
            decoration: BoxDecoration(
              color: _synthSpeed != 1.0
                  ? const Color(0xFFF59E0B)
                      .withValues(alpha: isDark ? 0.25 : 0.14)
                  : c.border.withValues(alpha: 0.25),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: _synthSpeed != 1.0
                    ? const Color(0xFFF59E0B)
                    : c.border.withValues(alpha: 0.5),
              ),
            ),
            child: Text(
              '${_formatSpeed(_synthSpeed)} Tempo',
              style: TextStyle(
                fontFamily: 'cairo',
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: _synthSpeed != 1.0 ? const Color(0xFFF59E0B) : c.text,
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
      (NaghamStudioTab.library, 'Perpustakaan', Icons.library_music_rounded),
      (NaghamStudioTab.talqin, 'Talqin', Icons.hearing_rounded),
      (NaghamStudioTab.liveMirror, 'Live Mirror', Icons.waves_rounded),
      (NaghamStudioTab.sullam, 'Sullam', Icons.stairs_rounded),
      (NaghamStudioTab.tunerDrill, 'Tuner & Drill', Icons.speed_rounded),
      (NaghamStudioTab.history, 'Riwayat', Icons.history_rounded),
    ];
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: c.bg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: c.border.withValues(alpha: 0.5)),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            for (final entry in modes)
              GestureDetector(
                onTap: () {
                  _cancelTalqinWorkflow();
                  setState(() {
                    _practiceMode = entry.$1;
                    _activeRemotePreset = null;
                    _lastDrillFrameAt = null;
                  });
                },
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  margin: const EdgeInsets.only(right: 4),
                  padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 10),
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
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        entry.$3,
                        size: 13.5,
                        color: _practiceMode == entry.$1
                            ? const Color(0xFF10B981)
                            : c.textSecondary,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        entry.$2,
                        maxLines: 1,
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
                    ],
                  ),
                ),
              ),
          ],
        ),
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
                        _expandedLibraryMaqam = m;
                        _activeRemotePreset = null;
                        _drillStepIndex = 0;
                        _drillHoldProgress = 0.0;
                        _drillPassedSteps.clear();
                        _drillCompleted = false;
                        _lastDrillFrameAt = null;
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
    final double? minHz = analyzer.vocalMinHz;
    final double? maxHz = analyzer.vocalMaxHz;
    final double canonicalHz = PitchMaqamAnalyzer.canonicalTonicHzFor(_selectedMaqam);
    final double activeHz = analyzer.effectiveGuideTonicHz(_selectedMaqam);

    final String rangePrompt = switch (_rangeWizardStep) {
      1 => 'Tahap 1/3 • Senandungkan "Aaa..." di nada bicara ternyaman',
      2 => 'Tahap 2/3 • Turun ke nada TERENDAH yang masih jernih',
      3 => 'Tahap 3/3 • Naik ke nada TERTINGGI tanpa memaksa leher',
      _ => 'Senandungkan "Aaa..." dengan suara santai Anda...',
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: c.bg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: (isCal || _rangeWizardStep != null)
              ? const Color(0xFF10B981)
              : c.border.withValues(alpha: 0.45),
        ),
      ),
      child: _rangeWizardStep != null && !isCal
          ? Row(
              children: [
                const Icon(Icons.height_rounded,
                    size: 17, color: Color(0xFF10B981)),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    rangePrompt,
                    style: const TextStyle(
                      fontFamily: 'cairo',
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF10B981),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                if ((_rangeWizardStep ?? 0) > 1)
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    tooltip: 'Ulangi Tahap Sebelumnya',
                    onPressed: () => setState(() {
                      _rangeWizardStep = (_rangeWizardStep! - 1).clamp(1, 3);
                    }),
                    icon: const Icon(Icons.undo_rounded,
                        size: 16, color: Color(0xFFF59E0B)),
                  ),
                TextButton(
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 10, vertical: 5),
                    minimumSize: Size.zero,
                    backgroundColor: const Color(0xFF10B981),
                    foregroundColor: Colors.white,
                  ),
                  onPressed: () =>
                      _runVocalCalibration(wizardStep: _rangeWizardStep),
                  child: Text(
                    'Rekam Tahap $_rangeWizardStep',
                    style: const TextStyle(
                      fontFamily: 'cairo',
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  tooltip: 'Batal Ukur Rentang',
                  onPressed: () => setState(() {
                    _rangeWizardStep = null;
                    _pendingRangeMinHz = null;
                  }),
                  icon: Icon(Icons.close_rounded,
                      size: 16, color: c.textSecondary),
                ),
              ],
            )
          : isCal
              ? Row(
                  children: [
                    const Icon(Icons.mic_rounded,
                        size: 16, color: Color(0xFF10B981)),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            rangePrompt,
                            style: const TextStyle(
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
                      ),
                    ),
                  ],
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Icon(Icons.tune_rounded,
                            size: 15, color: Color(0xFF0EA5E9)),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Wrap(
                            spacing: 6,
                            runSpacing: 4,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text(
                                'Panduan: ${activeHz.round()} Hz (${_hzToNoteName(activeHz)})',
                                style: TextStyle(
                                  fontFamily: 'cairo',
                                  fontSize: 11,
                                  fontWeight: FontWeight.w800,
                                  color: c.text,
                                ),
                              ),
                              _TonicPresetChip(
                                label: analyzer.useOriginalKey
                                    ? 'Kunci Asli (${canonicalHz.round()} Hz)'
                                    : 'Kunci Anda',
                                active: analyzer.useOriginalKey,
                                c: c,
                                onTap: () => analyzer
                                    .setUseOriginalKey(!analyzer.useOriginalKey),
                              ),
                              if (minHz != null && maxHz != null)
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 6, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFF10B981)
                                        .withValues(alpha: 0.14),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Text(
                                    'Rentang: ${_hzToNoteName(minHz)}–${_hzToNoteName(maxHz)}',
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
                        ),
                        TextButton(
                          style: TextButton.styleFrom(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 4),
                            minimumSize: Size.zero,
                            backgroundColor: const Color(0xFF0EA5E9)
                                .withValues(alpha: isDark ? 0.25 : 0.14),
                          ),
                          onPressed: () => _runVocalCalibration(),
                          child: const Text(
                            'Kalibrasi',
                            style: TextStyle(
                              fontFamily: 'cairo',
                              fontSize: 10.5,
                              fontWeight: FontWeight.w800,
                              color: Color(0xFF0EA5E9),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 5,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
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
                        _TonicPresetChip(
                          label: 'Ukur Rentang 3-Tahap',
                          active: _rangeWizardStep != null,
                          c: c,
                          onTap: () => setState(() {
                            _rangeWizardStep = 1;
                            _pendingRangeMinHz = null;
                            _manualRangeOpen = false;
                          }),
                        ),
                        _TonicPresetChip(
                          label: 'Atur Manual (Dengan Telinga)',
                          active: _manualRangeOpen,
                          c: c,
                          onTap: () => setState(() {
                            _manualRangeOpen = !_manualRangeOpen;
                            _rangeWizardStep = null;
                          }),
                        ),
                      ],
                    ),
                    if (_manualRangeOpen) ...[
                      const SizedBox(height: 8),
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: c.surface,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                              color: c.border.withValues(alpha: 0.45)),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _buildManualRangeStepperRow(
                              label: 'Nada Terendah',
                              hz: _manualMinHz,
                              c: c,
                              onStep: (dir) {
                                final next = (_manualMinHz *
                                        math.pow(2.0, dir / 12.0))
                                    .clamp(68.0, 295.0);
                                setState(() {
                                  _manualMinHz = next;
                                  if (_manualMaxHz < next * 1.15) {
                                    _manualMaxHz =
                                        (next * 1.5).clamp(110.0, 560.0);
                                  }
                                });
                              },
                              onPlay: () => unawaited(
                                MaqamToneSynthesizer.instance.playSingleNote(
                                  semitone: 0.0,
                                  tonicHz: _manualMinHz,
                                ),
                              ),
                            ),
                            const SizedBox(height: 5),
                            _buildManualRangeStepperRow(
                              label: 'Nada Tertinggi',
                              hz: _manualMaxHz,
                              c: c,
                              onStep: (dir) {
                                final double next = (_manualMaxHz *
                                        math.pow(2.0, dir / 12.0))
                                    .clamp(math.max(110.0, _manualMinHz * 1.1),
                                        560.0)
                                    .toDouble();
                                setState(() => _manualMaxHz = next);
                              },
                              onPlay: () => unawaited(
                                MaqamToneSynthesizer.instance.playSingleNote(
                                  semitone: 0.0,
                                  tonicHz: _manualMaxHz,
                                ),
                              ),
                            ),
                            const SizedBox(height: 6),
                            ElevatedButton(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: const Color(0xFF10B981),
                                foregroundColor: Colors.white,
                                padding:
                                    const EdgeInsets.symmetric(vertical: 6),
                                minimumSize: Size.zero,
                              ),
                              onPressed: () async {
                                await analyzer.setVocalRange(
                                  minHz: _manualMinHz,
                                  maxHz: _manualMaxHz,
                                );
                                if (!mounted) return;
                                setState(() => _manualRangeOpen = false);
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text(
                                      'Rentang manual disimpan: ${_hzToNoteName(_manualMinHz)} (${_manualMinHz.round()} Hz) – ${_hzToNoteName(_manualMaxHz)} (${_manualMaxHz.round()} Hz)',
                                      style:
                                          const TextStyle(fontFamily: 'cairo'),
                                    ),
                                  ),
                                );
                              },
                              child: const Text(
                                'Simpan Rentang Manual',
                                style: TextStyle(
                                  fontFamily: 'cairo',
                                  fontSize: 11,
                                  fontWeight: FontWeight.w800,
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

  Widget _buildManualRangeStepperRow({
    required String label,
    required double hz,
    required ThemeColors c,
    required ValueChanged<int> onStep,
    required VoidCallback onPlay,
  }) {
    return Row(
      children: [
        Expanded(
          child: Text(
            '$label: ${_hzToNoteName(hz)} (${hz.round()} Hz)',
            style: TextStyle(
              fontFamily: 'cairo',
              fontSize: 10.5,
              fontWeight: FontWeight.w700,
              color: c.text,
            ),
          ),
        ),
        IconButton(
          visualDensity: VisualDensity.compact,
          onPressed: () => onStep(-1),
          icon: const Icon(Icons.chevron_left_rounded, size: 18),
        ),
        IconButton(
          visualDensity: VisualDensity.compact,
          onPressed: () => onStep(1),
          icon: const Icon(Icons.chevron_right_rounded, size: 18),
        ),
        IconButton(
          visualDensity: VisualDensity.compact,
          tooltip: 'Dengar Nada',
          onPressed: onPlay,
          icon: const Icon(Icons.play_arrow_rounded,
              size: 18, color: Color(0xFF0EA5E9)),
        ),
      ],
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
    final notes = PitchMaqamAnalyzer.instance.notesForPreset(preset.id);
    final double curTimeSec = (activeProgress ?? 0.5) * preset.durationSeconds;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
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
                    label:
                        'Koridor Target ${PitchMaqamAnalyzer.maqamName(_selectedMaqam)}',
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
                      padding:
                          const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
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
                          _practiceMode == NaghamStudioTab.liveMirror,
                      playbackProgress: activeProgress,
                      phraseSpeed: _synthSpeed,
                      isDark: isDark,
                      textColor: c.textSecondary,
                      clipNotes: notes,
                      comfortMinSemitone:
                          PitchMaqamAnalyzer.instance.vocalMinHz != null
                              ? (12.0 *
                                  (math.log(PitchMaqamAnalyzer
                                          .instance.vocalMinHz! /
                                      PitchMaqamAnalyzer.instance
                                          .effectiveGuideTonicHz(
                                              _selectedMaqam)) /
                                      math.ln2))
                              : null,
                      comfortMaxSemitone:
                          PitchMaqamAnalyzer.instance.vocalMaxHz != null
                              ? (12.0 *
                                  (math.log(PitchMaqamAnalyzer
                                          .instance.vocalMaxHz! /
                                      PitchMaqamAnalyzer.instance
                                          .effectiveGuideTonicHz(
                                              _selectedMaqam)) /
                                      math.ln2))
                              : null,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 6),
        // Timestamped Notes on Clip strip ("+ Add note at playhead")
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              GestureDetector(
                onTap: () =>
                    unawaited(_openAddNoteDialog(preset, activeProgress)),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: const Color(0xFF0EA5E9)
                        .withValues(alpha: isDark ? 0.22 : 0.12),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                        color: const Color(0xFF0EA5E9).withValues(alpha: 0.6)),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.bookmark_add_rounded,
                          size: 13, color: Color(0xFF0EA5E9)),
                      const SizedBox(width: 4),
                      Text(
                        '+ Catat (${curTimeSec.toStringAsFixed(1)}d)',
                        style: const TextStyle(
                          fontFamily: 'cairo',
                          fontSize: 10,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF0EA5E9),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              for (final note in notes) ...[
                const SizedBox(width: 5),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                  decoration: BoxDecoration(
                    color: c.bg,
                    borderRadius: BorderRadius.circular(8),
                    border:
                        Border.all(color: const Color(0xFFF59E0B).withValues(alpha: 0.5)),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      GestureDetector(
                        onTap: () {
                          final st = preset.targetAtProgress(note.progress);
                          unawaited(
                            MaqamToneSynthesizer.instance.playSingleNote(
                              semitone: st,
                              tonicHz: PitchMaqamAnalyzer.instance
                                  .effectiveGuideTonicHz(_selectedMaqam),
                            ),
                          );
                        },
                        child: Text(
                          '${note.timeSec.toStringAsFixed(1)}d: ${note.text}',
                          style: TextStyle(
                            fontFamily: 'cairo',
                            fontSize: 10,
                            fontWeight: FontWeight.w600,
                            color: c.text,
                          ),
                        ),
                      ),
                      const SizedBox(width: 4),
                      GestureDetector(
                        onTap: () => unawaited(
                            PitchMaqamAnalyzer.instance.deleteClipNote(note.id)),
                        child: Icon(Icons.close_rounded,
                            size: 12.5, color: c.textSecondary),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildActionControls(
    ThemeColors c,
    bool isDark,
    bool isId,
    MaqamAnalysisResult result,
    MaqamPhrasePreset preset,
    double? activeProgress,
  ) {
    final bool isSynthPlaying = MaqamToneSynthesizer.instance.isPlaying;
    final bool mainMicRunning = AppState.instance.isRecordingNotifier.value;
    final int targetSurah = _customTargetSurah ??
        widget.initialSurah ??
        preset.linkedSurah ??
        AppState.instance.lastSurah;
    final int targetAyah = _customTargetAyah ??
        widget.initialAyah ??
        preset.linkedAyah ??
        AppState.instance.lastAyah;
    final bool hasOwnAudio = PitchMaqamAnalyzer.instance.hasRecordedTakeAudio;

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
                      _practiceMode == NaghamStudioTab.talqin ||
                          _practiceMode == NaghamStudioTab.sullam,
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
                      : (_practiceMode == NaghamStudioTab.sullam
                          ? 'Putar Sullam & Tiru'
                          : (_practiceMode == NaghamStudioTab.talqin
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
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 5),
            Expanded(
              child: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(11),
                  ),
                ),
                onPressed: hasOwnAudio
                    ? () => unawaited(_replayOriginalVoiceTake())
                    : (result.userCurve.length >= 4
                        ? _replayUserMelody
                        : null),
                icon: const Icon(Icons.replay_circle_filled_rounded, size: 16),
                label: Text(
                  hasOwnAudio ? 'Suara Asli' : 'Dengar Tiruan',
                  style: const TextStyle(
                    fontFamily: 'cairo',
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 5),
            IconButton.outlined(
              tooltip: 'Audio Sendiri / Pilih Qari Lain',
              onPressed: () => unawaited(_openCustomAudioSourceDialog()),
              icon: const Icon(Icons.library_add_rounded, size: 18),
            ),
            const SizedBox(width: 4),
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
        if (result.userCurve.length >= 6) ...[
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF0EA5E9),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 7),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(11),
                    ),
                  ),
                  onPressed: () =>
                      unawaited(_saveActiveTakeToHistory(silent: false)),
                  icon: const Icon(Icons.save_rounded, size: 15),
                  label: const Text(
                    'Simpan Take',
                    style: TextStyle(
                      fontFamily: 'cairo',
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ),
              if (result.userCurve.length >= 12) ...[
                const SizedBox(width: 6),
                Expanded(
                  flex: 2,
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFF8B5CF6),
                      side: BorderSide(
                        color: const Color(0xFF8B5CF6).withValues(alpha: 0.6),
                      ),
                      padding: const EdgeInsets.symmetric(vertical: 7),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(11),
                      ),
                    ),
                    onPressed: () {
                      final pcm16 =
                          PitchMaqamAnalyzer.instance.exportRecordedPcm16();
                      String? wavKey;
                      if (pcm16 != null) {
                        wavKey = 'take_ref_${DateTime.now().millisecondsSinceEpoch}';
                        PitchMaqamAnalyzer.instance.cacheReferenceWav(
                          wavKey,
                          MaqamToneSynthesizer.encodeWavMono16(
                            pcm16,
                            sampleRate: PitchMaqamAnalyzer.sampleRate,
                          ),
                        );
                      }
                      final custom = PitchMaqamAnalyzer.instance
                          .buildCustomPresetFromSession(
                        maqam: _selectedMaqam,
                        level: _selectedLevel,
                        customWavKey: wavKey,
                      );
                      if (custom == null) return;
                      PitchMaqamAnalyzer.instance.reset();
                      setState(() {
                        _activeRemotePreset = custom;
                        _practiceMode = NaghamStudioTab.talqin;
                      });
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text(
                            'Rekaman suara Anda aktif sebagai Referensi Panduan!',
                            style: TextStyle(fontFamily: 'cairo'),
                          ),
                          duration: Duration(seconds: 2),
                        ),
                      );
                    },
                    icon: const Icon(Icons.auto_fix_high_rounded, size: 15),
                    label: const Text(
                      'Jadikan Panduan Ustadz',
                      style: TextStyle(
                        fontFamily: 'cairo',
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ],
              if (_activeRemotePreset != null) ...[
                const SizedBox(width: 6),
                IconButton.outlined(
                  tooltip: 'Kembali ke Preset Bawaan',
                  onPressed: () => setState(() => _activeRemotePreset = null),
                  icon: const Icon(Icons.undo_rounded, size: 18),
                ),
              ],
            ],
          ),
        ] else if (_activeRemotePreset != null) ...[
          const SizedBox(height: 6),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              onPressed: () => setState(() => _activeRemotePreset = null),
              icon: const Icon(Icons.undo_rounded, size: 16),
              label: const Text(
                'Kembali ke Preset Bawaan',
                style: TextStyle(fontFamily: 'cairo', fontSize: 11),
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildLibraryView(
    ThemeColors c,
    bool isDark,
    bool isId,
    PitchMaqamAnalyzer analyzer,
  ) {
    final audio = QuranAudioService.instance;
    final bool isQariPlaying = audio.isPlayingNotifier.value;
    final loop = audio.loopConfigNotifier.value;
    final synth = MaqamToneSynthesizer.instance;
    final bool isOfflineClipPlaying =
        synth.isPlaying && synth.activeAssetIdNotifier.value != null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            color: c.bg,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: c.border.withValues(alpha: 0.45)),
          ),
          child: Row(
            children: [
              const Icon(Icons.piano_rounded,
                  size: 16, color: Color(0xFF0EA5E9)),
              const SizedBox(width: 6),
              const Expanded(
                child: Text(
                  'Ketuk not ¼ nada, putar 32 klip offline Maqam-478, atau contoh Qari A–B',
                  style: TextStyle(
                    fontFamily: 'cairo',
                    fontSize: 10.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              if (isQariPlaying || isOfflineClipPlaying)
                TextButton.icon(
                  style: TextButton.styleFrom(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    minimumSize: Size.zero,
                    backgroundColor: const Color(0xFFEF4444)
                        .withValues(alpha: isDark ? 0.25 : 0.12),
                    foregroundColor: const Color(0xFFEF4444),
                  ),
                  onPressed: () {
                    unawaited(audio.stop());
                    unawaited(synth.stop());
                  },
                  icon: const Icon(Icons.stop_rounded, size: 15),
                  label: Text(
                    isOfflineClipPlaying
                        ? 'Stop Klip'
                        : (loop.enabled ? 'Stop Loop' : 'Stop Qari'),
                    style: const TextStyle(
                      fontFamily: 'cairo',
                      fontSize: 10.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        // Speed strip for rapid scale/reciter auditioning
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              Text(
                'Kecepatan:',
                style: TextStyle(
                  fontFamily: 'cairo',
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: c.textSecondary,
                ),
              ),
              const SizedBox(width: 6),
              for (final spd in _speedOptions)
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: _TonicPresetChip(
                    label: _formatSpeed(spd),
                    active: (_synthSpeed - spd).abs() < 0.02,
                    c: c,
                    onTap: () {
                      setState(() => _synthSpeed = spd);
                      if (QuranAudioService.instance.isPlaying) {
                        unawaited(
                            QuranAudioService.instance.setPlaybackSpeed(spd));
                      }
                      if (synth.isPlaying &&
                          synth.activeAssetIdNotifier.value != null) {
                        unawaited(synth.setSpeed(spd));
                      }
                    },
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        for (final m in TilawahMaqam.values) ...[
          _buildMaqamLibraryCard(c, isDark, m, analyzer),
          const SizedBox(height: 8),
        ],
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            color: c.bg,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: c.border.withValues(alpha: 0.35)),
          ),
          child: Text(
            'Audio contoh offline: Dataset terbuka Maqam-478 (Shahriar & Tariq, 2021 — Figshare, Apache-2.0 / CC-BY).',
            style: TextStyle(
              fontFamily: 'cairo',
              fontSize: 9.8,
              color: c.textSecondary,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildMaqamLibraryCard(
    ThemeColors c,
    bool isDark,
    TilawahMaqam m,
    PitchMaqamAnalyzer analyzer,
  ) {
    final entry = PitchMaqamAnalyzer.libraryEntryFor(m);
    final degrees =
        PitchMaqamAnalyzer.maqamScaleDegrees[m] ?? const [0.0, 2.0, 3.0, 5.0];
    final Color accent = Color(entry.accentColorHex);
    final bool expanded = _expandedLibraryMaqam == m;

    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: expanded
            ? accent.withValues(alpha: isDark ? 0.11 : 0.06)
            : c.bg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: expanded
              ? accent.withValues(alpha: 0.7)
              : c.border.withValues(alpha: 0.45),
          width: expanded ? 1.3 : 1.0,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: () => setState(() => _expandedLibraryMaqam = m),
            child: Row(
              children: [
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: isDark ? 0.25 : 0.14),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    PitchMaqamAnalyzer.maqamName(m),
                    style: TextStyle(
                      fontFamily: 'cairo',
                      fontSize: 12.5,
                      fontWeight: FontWeight.w800,
                      color: accent,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  PitchMaqamAnalyzer.maqamArabicName(m),
                  textDirection: TextDirection.rtl,
                  style: TextStyle(
                    fontFamily: 'HafsSmart',
                    fontSize: 15,
                    color: c.text,
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Wrap(
                    alignment: WrapAlignment.end,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 4,
                    runSpacing: 4,
                    children: [
                      if (entry.offlineClips.isNotEmpty)
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: const Color(0xFF10B981)
                                .withValues(alpha: isDark ? 0.2 : 0.12),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            '${entry.offlineClips.length} Klip',
                            style: const TextStyle(
                              fontFamily: 'cairo',
                              fontSize: 9.2,
                              fontWeight: FontWeight.w800,
                              color: Color(0xFF10B981),
                            ),
                          ),
                        ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 7, vertical: 2),
                        decoration: BoxDecoration(
                          color: c.surface,
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(
                              color: c.border.withValues(alpha: 0.4)),
                        ),
                        child: Text(
                          entry.moodId.split('•').first.trim(),
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: 'cairo',
                            fontSize: 9.5,
                            fontWeight: FontWeight.w700,
                            color: c.textSecondary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 4),
                Icon(
                  expanded
                      ? Icons.keyboard_arrow_up_rounded
                      : Icons.keyboard_arrow_down_rounded,
                  size: 18,
                  color: c.textSecondary,
                ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          Text(
            '${entry.moodId} — ${entry.quranicUsageId}',
            style: TextStyle(
              fontFamily: 'cairo',
              fontSize: 10.5,
              color: c.textSecondary,
            ),
          ),
          const SizedBox(height: 8),
          // Interactive Tappable Scale Notes Strip
          Wrap(
            spacing: 5,
            runSpacing: 5,
            children: [
              for (int i = 0; i < degrees.length; i++)
                Builder(
                  builder: (_) {
                    final double deg = degrees[i];
                    final bool isQt = ((deg * 2).round() % 2 != 0);
                    final bool isTapped =
                        _tappedDegreeMaqam == m && _tappedDegreeIndex == i;
                    final String noteLbl = i < entry.degreeLabels.length
                        ? entry.degreeLabels[i]
                        : '+${deg.toStringAsFixed(1)}';
                    final String stTag = deg == 0.0
                        ? '0'
                        : (isQt ? '+${deg.toStringAsFixed(1)}¼' : '+${deg.round()}');
                    return GestureDetector(
                      onTap: () => unawaited(_playDegreeTap(m, i)),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 140),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 7, vertical: 4),
                        decoration: BoxDecoration(
                          color: isTapped
                              ? accent
                              : (isQt
                                  ? const Color(0xFF0EA5E9)
                                      .withValues(alpha: isDark ? 0.24 : 0.12)
                                  : c.surface),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: isTapped
                                ? accent
                                : (isQt
                                    ? const Color(0xFF0EA5E9)
                                    : c.border.withValues(alpha: 0.5)),
                          ),
                        ),
                        child: Text(
                          '$noteLbl ($stTag)',
                          style: TextStyle(
                            fontFamily: 'cairo',
                            fontSize: 9.8,
                            fontWeight: FontWeight.w700,
                            color: isTapped
                                ? Colors.white
                                : (isQt ? const Color(0xFF0EA5E9) : c.text),
                          ),
                        ),
                      ),
                    );
                  },
                ),
            ],
          ),
          if (expanded) ...[
            const SizedBox(height: 9),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      foregroundColor: accent,
                      side: BorderSide(color: accent.withValues(alpha: 0.6)),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    onPressed: () {
                      setState(() => _selectedMaqam = m);
                      unawaited(
                        MaqamToneSynthesizer.instance.playCurve(
                          curveSemitones: const [],
                          tonicHz: analyzer.effectiveGuideTonicHz(m),
                          durationSeconds: 3.5,
                          speed: _synthSpeed,
                          asScaleSteps: true,
                          scaleMaqam: m,
                        ),
                      );
                    },
                    icon: const Icon(Icons.volume_up_rounded, size: 15),
                    label: Text(
                      'Putar Sullam (${_formatSpeed(_synthSpeed)})',
                      style: const TextStyle(
                        fontFamily: 'cairo',
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      backgroundColor: accent,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    onPressed: () {
                      _cancelTalqinWorkflow();
                      PitchMaqamAnalyzer.instance.reset();
                      setState(() {
                        _selectedMaqam = m;
                        _activeRemotePreset = null;
                        _practiceMode = NaghamStudioTab.talqin;
                      });
                    },
                    icon: const Icon(Icons.graphic_eq_rounded, size: 15),
                    label: const Text(
                      'Latih di Studio',
                      style: TextStyle(
                        fontFamily: 'cairo',
                        fontSize: 10.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                IconButton.outlined(
                  tooltip: 'Bidik Nada (Tuner & Drill)',
                  onPressed: () {
                    setState(() {
                      _selectedMaqam = m;
                      _practiceMode = NaghamStudioTab.tunerDrill;
                      _drillStepIndex = 0;
                      _drillHoldProgress = 0.0;
                      _drillPassedSteps.clear();
                      _drillCompleted = false;
                    });
                  },
                  icon: const Icon(Icons.speed_rounded, size: 17),
                ),
              ],
            ),
            const SizedBox(height: 8),
            // Offline Maqam-478 curated audio clips (100% works without internet)
            if (entry.offlineClips.isNotEmpty) ...[
              Builder(builder: (_) {
                final synth = MaqamToneSynthesizer.instance;
                final isId = AppState.instance.isIndonesian;
                final activeId = synth.activeAssetIdNotifier.value;
                final isLooping = synth.activeAssetLoopingNotifier.value;
                final pos = synth.playbackPositionNotifier.value;
                final dur = synth.playbackDurationNotifier.value;
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Icon(Icons.library_music_rounded,
                            size: 13.5, color: accent),
                        const SizedBox(width: 5),
                        Expanded(
                          child: Text(
                            'Contoh Tilawah Offline (Maqam-478 • ${entry.offlineClips.length} Klip)',
                            style: TextStyle(
                              fontFamily: 'cairo',
                              fontSize: 10.2,
                              fontWeight: FontWeight.w800,
                              color: c.text,
                            ),
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 6, vertical: 1.5),
                          decoration: BoxDecoration(
                            color: const Color(0xFF10B981)
                                .withValues(alpha: isDark ? 0.22 : 0.12),
                            borderRadius: BorderRadius.circular(5),
                          ),
                          child: const Text(
                            'OFFLINE',
                            style: TextStyle(
                              fontFamily: 'cairo',
                              fontSize: 8.5,
                              fontWeight: FontWeight.w900,
                              color: Color(0xFF10B981),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 5),
                    for (final clip in entry.offlineClips) ...[
                      Builder(builder: (_) {
                        final bool isClipActive =
                            synth.isPlaying && activeId == clip.id;
                        final bool isClipLoop = isClipActive && isLooping;
                        final double prog = synth.playbackProgressNotifier.value
                            .clamp(0.0, 1.0);
                        return Container(
                          margin: const EdgeInsets.only(bottom: 5),
                          padding: const EdgeInsets.fromLTRB(8, 6, 6, 6),
                          decoration: BoxDecoration(
                            color: isClipActive
                                ? accent.withValues(alpha: isDark ? 0.14 : 0.08)
                                : c.surface,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: isClipActive
                                  ? accent.withValues(alpha: 0.7)
                                  : c.border.withValues(alpha: 0.4),
                            ),
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Row(
                                children: [
                                  Icon(
                                    isClipActive
                                        ? Icons.graphic_eq_rounded
                                        : Icons.audiotrack_rounded,
                                    size: 14,
                                    color: accent,
                                  ),
                                  const SizedBox(width: 6),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          isId ? clip.labelId : clip.labelEn,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontFamily: 'cairo',
                                            fontSize: 10.5,
                                            fontWeight: FontWeight.w800,
                                            color: c.text,
                                          ),
                                        ),
                                        Text(
                                          isId
                                              ? clip.styleTagId
                                              : clip.styleTagEn,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontFamily: 'cairo',
                                            fontSize: 9.5,
                                            color: c.textSecondary,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  IconButton(
                                    visualDensity: VisualDensity.compact,
                                    constraints: const BoxConstraints(
                                        minWidth: 32, minHeight: 32),
                                    padding: EdgeInsets.zero,
                                    tooltip: isClipActive && !isClipLoop
                                        ? 'Hentikan Klip'
                                        : 'Putar Klip Offline',
                                    onPressed: () => unawaited(
                                      _playOfflineMaqamClip(clip, loop: false),
                                    ),
                                    icon: Icon(
                                      isClipActive && !isClipLoop
                                          ? Icons.stop_circle_rounded
                                          : Icons.play_circle_fill_rounded,
                                      size: 21,
                                      color: accent,
                                    ),
                                  ),
                                  IconButton(
                                    visualDensity: VisualDensity.compact,
                                    constraints: const BoxConstraints(
                                        minWidth: 32, minHeight: 32),
                                    padding: EdgeInsets.zero,
                                    tooltip: 'Ulang Terus (Loop)',
                                    onPressed: () => unawaited(
                                      _playOfflineMaqamClip(clip, loop: true),
                                    ),
                                    icon: Icon(
                                      Icons.repeat_one_rounded,
                                      size: 18,
                                      color: isClipLoop
                                          ? accent
                                          : const Color(0xFF0EA5E9),
                                    ),
                                  ),
                                  IconButton(
                                    visualDensity: VisualDensity.compact,
                                    constraints: const BoxConstraints(
                                        minWidth: 32, minHeight: 32),
                                    padding: EdgeInsets.zero,
                                    tooltip: 'Latih di Studio',
                                    onPressed: () {
                                      _cancelTalqinWorkflow();
                                      PitchMaqamAnalyzer.instance.reset();
                                      setState(() {
                                        _selectedMaqam = m;
                                        _activeRemotePreset = null;
                                        _practiceMode = NaghamStudioTab.talqin;
                                      });
                                    },
                                    icon: Icon(
                                      Icons.mic_rounded,
                                      size: 17,
                                      color: c.textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                              if (isClipActive) ...[
                                const SizedBox(height: 2),
                                Row(
                                  children: [
                                    Expanded(
                                      child: SliderTheme(
                                        data: SliderTheme.of(context).copyWith(
                                          trackHeight: 2.5,
                                          thumbShape:
                                              const RoundSliderThumbShape(
                                            enabledThumbRadius: 5.5,
                                          ),
                                          overlayShape:
                                              const RoundSliderOverlayShape(
                                            overlayRadius: 11,
                                          ),
                                        ),
                                        child: Slider(
                                          value: prog,
                                          activeColor: accent,
                                          inactiveColor: accent.withValues(
                                              alpha: 0.22),
                                          onChanged: (v) =>
                                              unawaited(synth.seekFraction(v)),
                                        ),
                                      ),
                                    ),
                                    Text(
                                      '${_formatMmSs(pos)} / ${_formatMmSs(dur)}',
                                      style: TextStyle(
                                        fontFamily: 'cairo',
                                        fontSize: 9.2,
                                        fontWeight: FontWeight.w700,
                                        color: c.textSecondary,
                                      ),
                                    ),
                                    const SizedBox(width: 4),
                                  ],
                                ),
                              ],
                            ],
                          ),
                        );
                      }),
                    ],
                    const SizedBox(height: 6),
                    Text(
                      'Contoh Qari Online (EveryAyah)',
                      style: TextStyle(
                        fontFamily: 'cairo',
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                        color: c.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 4),
                  ],
                );
              }),
            ],
            // Authentic EveryAyah Qari verse examples + Loop A-B
            for (final clip in entry.qariClips) ...[
              Container(
                margin: const EdgeInsets.only(bottom: 5),
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                decoration: BoxDecoration(
                  color: c.surface,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: c.border.withValues(alpha: 0.4)),
                ),
                child: Row(
                  children: [
                    Icon(Icons.record_voice_over_rounded,
                        size: 14, color: accent),
                    const SizedBox(width: 7),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${QariCatalog.byId(clip.qariId).shortName} • QS ${clip.surah}:${clip.startAyah}${clip.endAyah > clip.startAyah ? "-${clip.endAyah}" : ""}',
                            style: TextStyle(
                              fontFamily: 'cairo',
                              fontSize: 10.5,
                              fontWeight: FontWeight.w800,
                              color: c.text,
                            ),
                          ),
                          Text(
                            clip.noteId,
                            style: TextStyle(
                              fontFamily: 'cairo',
                              fontSize: 9.8,
                              color: c.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      tooltip: 'Putar Contoh Qari',
                      onPressed: () =>
                          unawaited(_playQariExample(clip, abLoop: false)),
                      icon: Icon(Icons.play_circle_fill_rounded,
                          size: 21, color: accent),
                    ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      tooltip: 'Loop A–B (3x Ulang)',
                      onPressed: () =>
                          unawaited(_playQariExample(clip, abLoop: true)),
                      icon: const Icon(Icons.repeat_rounded,
                          size: 18, color: Color(0xFF0EA5E9)),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ],
      ),
    );
  }

  Widget _buildTunerDrillView(
    ThemeColors c,
    bool isDark,
    bool isId,
    PitchMaqamAnalyzer analyzer,
    PitchSample? latestSample,
  ) {
    final preset = _currentPreset;
    final drillNotes = _activeDrillNotes;
    final double guideTonic = analyzer.effectiveGuideTonicHz(_selectedMaqam);
    final double activeRefTonic = _capturedTunerTargetHz ?? guideTonic;

    MicrotonalTunerReading? reading;
    if (latestSample != null && latestSample.isVoiced) {
      if (_capturedTunerTargetHz != null) {
        final double cents = (1200.0 *
                (math.log(latestSample.hz / _capturedTunerTargetHz!) /
                    math.ln2))
            .clamp(-50.0, 50.0);
        reading = MicrotonalTunerReading(
          hz: latestSample.hz,
          semitonesFromTonic:
              12.0 * (math.log(latestSample.hz / guideTonic) / math.ln2),
          nearestDegreeIndex: 0,
          nearestDegreeSemitone: 0.0,
          degreeLabel: 'Target ${_hzToNoteName(_capturedTunerTargetHz!)}',
          centsDelta: cents,
          isQuarterTone: false,
          isInTune: cents.abs() <= 25.0,
        );
      } else {
        reading = analyzer.computeTunerReading(
          hz: latestSample.hz,
          maqam: _selectedMaqam,
          referenceTonicHz: activeRefTonic,
        );
      }
    }

    final bool mainMicRunning = AppState.instance.isRecordingNotifier.value;
    final int targetIdx = _drillStepIndex.clamp(0, math.max(0, drillNotes.length - 1));
    final MaqamDrillNote? currentDrill =
        drillNotes.isNotEmpty ? drillNotes[targetIdx] : null;
    final String targetLabel = currentDrill?.label ?? 'Qarar';
    final double targetSt = currentDrill?.semitone ?? 0.0;
    final double targetHz = guideTonic * math.pow(2.0, targetSt / 12.0);
    final double normCentPos = reading == null
        ? 0.5
        : ((reading.centsDelta + 50.0) / 100.0).clamp(0.0, 1.0);

    // Gold Ghost Marker while reference playback is active
    final synth = MaqamToneSynthesizer.instance;
    double? goldGhostNorm;
    double? ghostSemitone;
    if (synth.isPlaying) {
      final p = synth.playbackProgressNotifier.value.clamp(0.0, 1.0);
      if (_tunerPlayingScale) {
        final degrees = PitchMaqamAnalyzer.maqamScaleDegrees[_selectedMaqam] ??
            const [0.0, 2.0, 3.0, 5.0, 7.0];
        final seq = [...degrees, ...degrees.reversed.skip(1)];
        final idx = (p * (seq.length - 1)).round().clamp(0, seq.length - 1);
        ghostSemitone = seq[idx];
      } else {
        ghostSemitone = preset.targetAtProgress(p);
      }
      final double anchorSt = reading?.nearestDegreeSemitone ?? targetSt;
      final double ghostCents = ((ghostSemitone - anchorSt) * 100.0).clamp(-50.0, 50.0);
      goldGhostNorm = ((ghostCents + 50.0) / 100.0).clamp(0.0, 1.0);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 1. Live Microtonal Cents Tuner Card + Gold Ghost + Capture Target
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: c.bg,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: reading == null
                  ? c.border.withValues(alpha: 0.5)
                  : (reading.isInTune
                      ? const Color(0xFF10B981)
                      : const Color(0xFFF59E0B)),
              width: reading != null ? 1.4 : 1.0,
            ),
          ),
          child: Column(
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    _capturedTunerTargetHz != null
                        ? 'Target Terkunci: ${_capturedTunerTargetHz!.round()} Hz (${_hzToNoteName(_capturedTunerTargetHz!)})'
                        : 'Microtonal Tuner • ${PitchMaqamAnalyzer.maqamName(_selectedMaqam)}',
                    style: TextStyle(
                      fontFamily: 'cairo',
                      fontSize: 11.5,
                      fontWeight: FontWeight.w800,
                      color: _capturedTunerTargetHz != null
                          ? const Color(0xFFF59E0B)
                          : c.textSecondary,
                    ),
                  ),
                  if (reading != null)
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 7, vertical: 2),
                      decoration: BoxDecoration(
                        color: (reading.isQuarterTone
                                ? const Color(0xFF0EA5E9)
                                : const Color(0xFF10B981))
                            .withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        reading.isQuarterTone
                            ? 'Mikrotonal -¼ Nada'
                            : 'Interval Standar',
                        style: TextStyle(
                          fontFamily: 'cairo',
                          fontSize: 9.5,
                          fontWeight: FontWeight.w800,
                          color: reading.isQuarterTone
                              ? const Color(0xFF0EA5E9)
                              : const Color(0xFF10B981),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                reading == null
                    ? '— Hz'
                    : '${reading.degreeLabel}  (${reading.hz.round()} Hz • ${_hzToNoteName(reading.hz)})',
                style: TextStyle(
                  fontFamily: 'cairo',
                  fontSize: 18,
                  fontWeight: FontWeight.w900,
                  color: reading == null
                      ? c.textSecondary
                      : (reading.isInTune
                          ? const Color(0xFF10B981)
                          : const Color(0xFFF59E0B)),
                ),
              ),
              const SizedBox(height: 2),
              Text(
                ghostSemitone != null
                    ? 'Gold Ghost Referensi: ${(guideTonic * math.pow(2.0, ghostSemitone / 12.0)).round()} Hz (${_hzToNoteName(guideTonic * math.pow(2.0, ghostSemitone / 12.0))})'
                    : (reading == null
                        ? 'Nyalakan Mic Tuner atau Putar Referensi untuk melihat Gold Ghost'
                        : '${reading.centsDelta >= 0 ? "+" : ""}${reading.centsDelta.round()} cents (${reading.isInTune ? "Pas di jalur target!" : (reading.centsDelta > 0 ? "Sedikit ketinggian" : "Sedikit kerendahan")})'),
                style: TextStyle(
                  fontFamily: 'cairo',
                  fontSize: 11,
                  color: ghostSemitone != null
                      ? const Color(0xFFF59E0B)
                      : c.textSecondary,
                ),
              ),
              const SizedBox(height: 10),
              // Needle Cent Gauge Bar (-50c .. 0 .. +50c) + Gold Ghost diamond
              LayoutBuilder(
                builder: (context, constraints) {
                  final w = constraints.maxWidth;
                  return SizedBox(
                    height: 26,
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        Container(
                          height: 8,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(4),
                            gradient: const LinearGradient(
                              colors: [
                                Color(0xFFEF4444),
                                Color(0xFFF59E0B),
                                Color(0xFF10B981),
                                Color(0xFFF59E0B),
                                Color(0xFFEF4444),
                              ],
                              stops: [0.0, 0.25, 0.5, 0.75, 1.0],
                            ),
                          ),
                        ),
                        // Center 0c tick
                        Container(
                          width: 2,
                          height: 18,
                          color: Colors.white.withValues(alpha: 0.9),
                        ),
                        // Gold Ghost Reference tracker when playing guide
                        if (goldGhostNorm != null)
                          Positioned(
                            left: (goldGhostNorm * (w - 14)).clamp(0.0, w - 14),
                            child: Transform.rotate(
                              angle: math.pi / 4,
                              child: Container(
                                width: 12,
                                height: 12,
                                decoration: BoxDecoration(
                                  color: const Color(0xFFFBBF24),
                                  border: Border.all(
                                    color: Colors.black.withValues(alpha: 0.45),
                                    width: 1.2,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        // Live moving user pitch needle thumb
                        Positioned(
                          left: (normCentPos * (w - 14)).clamp(0.0, w - 14),
                          child: Container(
                            width: 14,
                            height: 20,
                            decoration: BoxDecoration(
                              color: reading == null
                                  ? c.textSecondary
                                  : (reading.isInTune
                                      ? const Color(0xFF10B981)
                                      : Colors.white),
                              borderRadius: BorderRadius.circular(5),
                              border: Border.all(
                                color: Colors.black.withValues(alpha: 0.35),
                                width: 1.5,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
              const SizedBox(height: 4),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text('-50¢ Rendah',
                      style: TextStyle(fontSize: 9, color: c.textSecondary)),
                  const Text('0¢ Tepat • ◆ Gold Ghost',
                      style: TextStyle(
                          fontSize: 9.5,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF10B981))),
                  Text('+50¢ Tinggi',
                      style: TextStyle(fontSize: 9, color: c.textSecondary)),
                ],
              ),
              const SizedBox(height: 8),
              // Tuner actions: Capture Target / Clear Target / Play Reference
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                      onPressed: () {
                        if (synth.isPlaying) {
                          unawaited(synth.stop());
                        } else {
                          _tunerPlayingScale = false;
                          unawaited(_playGuide(handOverToMic: false));
                        }
                      },
                      icon: Icon(
                        synth.isPlaying
                            ? Icons.stop_rounded
                            : Icons.play_arrow_rounded,
                        size: 16,
                      ),
                      label: Text(
                        synth.isPlaying ? 'Stop Ref' : 'Putar Referensi',
                        style: const TextStyle(
                          fontFamily: 'cairo',
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: const Color(0xFFF59E0B),
                        side: BorderSide(
                          color: const Color(0xFFF59E0B).withValues(alpha: 0.6),
                        ),
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                      onPressed: (latestSample != null && latestSample.isVoiced)
                          ? () => setState(
                                () => _capturedTunerTargetHz = latestSample.hz,
                              )
                          : null,
                      icon: const Icon(Icons.lock_rounded, size: 15),
                      label: const Text(
                        'Kunci Nada Ini',
                        style: TextStyle(
                          fontFamily: 'cairo',
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                  if (_capturedTunerTargetHz != null) ...[
                    const SizedBox(width: 5),
                    IconButton.outlined(
                      tooltip: 'Lepas Target Terkunci',
                      onPressed: () =>
                          setState(() => _capturedTunerTargetHz = null),
                      icon: const Icon(Icons.lock_open_rounded, size: 16),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),

        // 2. Step-by-Step "Bidik Nada Ini" Note Drill Card (Tangga Nada OR Not Frasa Ayat)
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: c.bg,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: c.border.withValues(alpha: 0.45)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Icon(Icons.track_changes_rounded,
                      size: 16, color: Color(0xFF0EA5E9)),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      _drillCompleted
                          ? 'Alhamdulillah! Semua ${drillNotes.length} Target Lulus'
                          : 'Bidik ${targetIdx + 1}/${drillNotes.length}: $targetLabel (${targetHz.round()} Hz • ${_hzToNoteName(targetHz)})',
                      style: TextStyle(
                        fontFamily: 'cairo',
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: _drillCompleted
                            ? const Color(0xFF10B981)
                            : c.text,
                      ),
                    ),
                  ),
                  if (!_drillCompleted && drillNotes.length > 1)
                    TextButton(
                      style: TextButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 7, vertical: 2),
                        minimumSize: Size.zero,
                      ),
                      onPressed: () => setState(() {
                        _drillHoldProgress = 0.0;
                        if (targetIdx + 1 < drillNotes.length) {
                          _drillStepIndex = targetIdx + 1;
                        } else {
                          _drillCompleted = true;
                        }
                      }),
                      child: const Text(
                        'Lewati →',
                        style: TextStyle(
                          fontFamily: 'cairo',
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    tooltip: 'Reset Drill',
                    onPressed: () => setState(() {
                      _drillStepIndex = 0;
                      _drillHoldProgress = 0.0;
                      _drillPassedSteps.clear();
                      _drillCompleted = false;
                    }),
                    icon: const Icon(Icons.refresh_rounded, size: 17),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              // Switch between 8 Scale Degrees vs Phrase-Broken Notes
              Row(
                children: [
                  _TonicPresetChip(
                    label: 'Tangga Nada (8)',
                    active: !_drillPhraseMode,
                    c: c,
                    onTap: () => setState(() {
                      _drillPhraseMode = false;
                      _drillStepIndex = 0;
                      _drillHoldProgress = 0.0;
                      _drillPassedSteps.clear();
                      _drillCompleted = false;
                    }),
                  ),
                  const SizedBox(width: 6),
                  _TonicPresetChip(
                    label: 'Not Frasa (${preset.linkedSurah != null ? "QS ${preset.linkedSurah}:${preset.linkedAyah}" : "Melodi"})',
                    active: _drillPhraseMode,
                    c: c,
                    onTap: () => setState(() {
                      _drillPhraseMode = true;
                      _drillStepIndex = 0;
                      _drillHoldProgress = 0.0;
                      _drillPassedSteps.clear();
                      _drillCompleted = false;
                    }),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 5,
                runSpacing: 5,
                children: [
                  for (int i = 0; i < drillNotes.length; i++)
                    Builder(
                      builder: (_) {
                        final note = drillNotes[i];
                        final passed = _drillPassedSteps.contains(i);
                        final current = !_drillCompleted && i == targetIdx;
                        return GestureDetector(
                          onTap: () {
                            setState(() {
                              _drillStepIndex = i;
                              _drillHoldProgress = 0.0;
                              _drillCompleted = false;
                            });
                            unawaited(
                              MaqamToneSynthesizer.instance.playSingleNote(
                                semitone: note.semitone,
                                tonicHz: guideTonic,
                              ),
                            );
                          },
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 7, vertical: 4),
                            decoration: BoxDecoration(
                              color: passed
                                  ? const Color(0xFF10B981)
                                      .withValues(alpha: 0.2)
                                  : (current
                                      ? const Color(0xFF0EA5E9)
                                          .withValues(alpha: 0.2)
                                      : c.surface),
                              borderRadius: BorderRadius.circular(7),
                              border: Border.all(
                                color: passed
                                    ? const Color(0xFF10B981)
                                    : (current
                                        ? const Color(0xFF0EA5E9)
                                        : c.border.withValues(alpha: 0.45)),
                              ),
                            ),
                            child: Text(
                              passed ? '✓ ${note.label}' : note.label,
                              style: TextStyle(
                                fontFamily: 'cairo',
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                                color: passed
                                    ? const Color(0xFF10B981)
                                    : (current
                                        ? const Color(0xFF0EA5E9)
                                        : c.textSecondary),
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                ],
              ),
              const SizedBox(height: 8),
              ClipRRect(
                borderRadius: BorderRadius.circular(5),
                child: LinearProgressIndicator(
                  value: _drillCompleted ? 1.0 : _drillHoldProgress,
                  minHeight: 7,
                  backgroundColor: c.border.withValues(alpha: 0.3),
                  color: const Color(0xFF10B981),
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 9),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(11),
                        ),
                      ),
                      onPressed: () => unawaited(
                        MaqamToneSynthesizer.instance.playSingleNote(
                          semitone: targetSt,
                          tonicHz: guideTonic,
                        ),
                      ),
                      icon: const Icon(Icons.volume_up_rounded, size: 17),
                      label: const Text(
                        'Dengar Target Nada',
                        style: TextStyle(
                          fontFamily: 'cairo',
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: _isAnyMicCapturing
                            ? const Color(0xFFEF4444)
                            : const Color(0xFF10B981),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 9),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(11),
                        ),
                      ),
                      onPressed: mainMicRunning ? null : _toggleStudioMic,
                      icon: Icon(
                        _studioMicActive
                            ? Icons.mic_off_rounded
                            : Icons.mic_rounded,
                        size: 17,
                      ),
                      label: Text(
                        mainMicRunning
                            ? 'Mic Utama Aktif'
                            : (_studioMicActive
                                ? 'Stop Tuner Mic'
                                : 'Mulai Tuner Mic'),
                        style: const TextStyle(
                          fontFamily: 'cairo',
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildHistoryView(
    ThemeColors c,
    bool isDark,
    bool isId,
    PitchMaqamAnalyzer analyzer,
  ) {
    final takes = analyzer.practiceHistory;
    final int avgScore = takes.isEmpty
        ? 0
        : (takes.map((t) => t.overallScorePct).reduce((a, b) => a + b) /
                takes.length)
            .round();
    final recentTrend = takes.take(12).toList().reversed.toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 1. Streak + Avg Score Summary Strip
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: c.bg,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: c.border.withValues(alpha: 0.45)),
          ),
          child: Row(
            children: [
              _ScoreMetricTile(
                label: 'Streak Latihan',
                value: '${analyzer.streakDays} Hari',
                color: const Color(0xFFF59E0B),
                c: c,
              ),
              const SizedBox(width: 6),
              _ScoreMetricTile(
                label: 'Total Take',
                value: '${takes.length}',
                color: const Color(0xFF0EA5E9),
                c: c,
              ),
              const SizedBox(width: 6),
              _ScoreMetricTile(
                label: 'Rata-rata Skor',
                value: takes.isEmpty ? '--' : '$avgScore%',
                color: const Color(0xFF10B981),
                c: c,
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),

        // 2. Score Progress Trend Chart
        if (recentTrend.length >= 2) ...[
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: c.bg,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: c.border.withValues(alpha: 0.45)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Grafik Tren Skor (${recentTrend.length} Latihan Terakhir)',
                  style: TextStyle(
                    fontFamily: 'cairo',
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                    color: c.text,
                  ),
                ),
                const SizedBox(height: 10),
                SizedBox(
                  height: 76,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      for (final item in recentTrend) ...[
                        Expanded(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.end,
                            children: [
                              Text(
                                '${item.overallScorePct}',
                                style: TextStyle(
                                  fontSize: 8.5,
                                  fontWeight: FontWeight.w700,
                                  color: c.textSecondary,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Container(
                                height:
                                    ((item.overallScorePct / 100.0) * 48.0)
                                        .clamp(4.0, 48.0),
                                margin:
                                    const EdgeInsets.symmetric(horizontal: 2),
                                decoration: BoxDecoration(
                                  color: item.overallScorePct >= 80
                                      ? const Color(0xFF10B981)
                                      : (item.overallScorePct >= 60
                                          ? const Color(0xFFF59E0B)
                                          : const Color(0xFFEF4444)),
                                  borderRadius: BorderRadius.circular(4),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
        ],

        // 3. Saved Takes List with Audio Playback & Share
        if (takes.isEmpty)
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: c.bg,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: c.border.withValues(alpha: 0.4)),
            ),
            child: Column(
              children: [
                Icon(Icons.mic_none_rounded,
                    size: 30, color: c.textSecondary.withValues(alpha: 0.6)),
                const SizedBox(height: 6),
                Text(
                  'Belum ada riwayat rekaman latihan Maqam.',
                  style: TextStyle(
                    fontFamily: 'cairo',
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: c.text,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'Selesaikan latihan di tab Talqin atau ketuk "Simpan Take" untuk merekam skor dan audio suara asli Anda.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontFamily: 'cairo',
                    fontSize: 10.5,
                    color: c.textSecondary,
                  ),
                ),
              ],
            ),
          )
        else
          for (final take in takes) ...[
            Container(
              margin: const EdgeInsets.only(bottom: 7),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: c.bg,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: c.border.withValues(alpha: 0.45)),
              ),
              child: Row(
                children: [
                  Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      color: (take.overallScorePct >= 80
                              ? const Color(0xFF10B981)
                              : const Color(0xFFF59E0B))
                          .withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      '${take.overallScorePct}%',
                      style: TextStyle(
                        fontFamily: 'cairo',
                        fontSize: 12,
                        fontWeight: FontWeight.w900,
                        color: take.overallScorePct >= 80
                            ? const Color(0xFF10B981)
                            : const Color(0xFFF59E0B),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${PitchMaqamAnalyzer.maqamName(take.maqam)} • ${take.presetTitle}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: 'cairo',
                            fontSize: 11.5,
                            fontWeight: FontWeight.w800,
                            color: c.text,
                          ),
                        ),
                        Text(
                          'Int ${take.intervalAccuracyPct}% • Lekuk ${take.similarityPct}% • Napas ${take.stabilityVibratoPct}% • ${take.durationSec.toStringAsFixed(1)}d',
                          style: TextStyle(
                            fontFamily: 'cairo',
                            fontSize: 10,
                            color: c.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    tooltip: 'Putar Rekaman Take',
                    onPressed: () => unawaited(_playHistoryTake(take)),
                    icon: const Icon(Icons.play_circle_fill_rounded,
                        size: 22, color: Color(0xFF10B981)),
                  ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    tooltip: 'Bagikan ke Ustadz / WhatsApp',
                    onPressed: () => unawaited(_shareHistoryTake(take)),
                    icon: const Icon(Icons.share_rounded,
                        size: 18, color: Color(0xFF0EA5E9)),
                  ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    tooltip: 'Hapus Take',
                    onPressed: () => unawaited(analyzer.deleteTake(take.id)),
                    icon: Icon(Icons.delete_outline_rounded,
                        size: 18, color: c.textSecondary),
                  ),
                ],
              ),
            ),
          ],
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
  final List<NaghamClipNote> clipNotes;
  final double? comfortMinSemitone;
  final double? comfortMaxSemitone;

  _LivePitchRibbonPainter({
    required this.preset,
    required this.scaleDegrees,
    required this.timelineSemitones,
    required this.isLiveRollingMode,
    required this.playbackProgress,
    required this.phraseSpeed,
    required this.isDark,
    required this.textColor,
    this.clipNotes = const [],
    this.comfortMinSemitone,
    this.comfortMaxSemitone,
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

    // Draw subtle green vocal comfort boundaries when 3-Step Range Finder was calibrated
    for (final bound in [comfortMinSemitone, comfortMaxSemitone]) {
      if (bound == null || bound < yMin || bound > yMax) continue;
      final by = _yForSemitone(bound, size, yMin, yMax);
      final bp = Paint()
        ..color = const Color(0xFF10B981).withValues(alpha: 0.35)
        ..strokeWidth = 1.0;
      for (double x = _leftAxisPad; x < size.width; x += 10) {
        canvas.drawLine(
          Offset(x, by),
          Offset(math.min(x + 5, size.width), by),
          bp,
        );
      }
    }

    // Draw user timestamped note pins along the curve timeline
    for (final note in clipNotes) {
      final nx = _leftAxisPad + note.progress.clamp(0.02, 0.98) * plotWidth;
      canvas.drawLine(
        Offset(nx, size.height - 16),
        Offset(nx, size.height - 2),
        Paint()
          ..color = const Color(0xFF0EA5E9).withValues(alpha: 0.7)
          ..strokeWidth = 1.4,
      );
      canvas.drawCircle(
        Offset(nx, size.height - 16),
        3.5,
        Paint()..color = const Color(0xFF0EA5E9),
      );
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
