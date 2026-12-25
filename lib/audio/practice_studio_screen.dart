import 'dart:async';
import 'dart:io' as io;
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:recite_quran/recite_quran.dart' as rq;
import 'package:record/record.dart';
import 'package:share_plus/share_plus.dart';
import '../core/app_state.dart';
import '../core/highlighting_controller.dart';
import '../maglis/maglis_controller.dart';
import '../ui/murottal_video_studio_screen.dart';
import 'maqam_extra_pack_service.dart';
import 'maqam_tone_synthesizer.dart';
import 'nagham_audio_import.dart';
import 'pitch_maqam_analyzer.dart';
import 'pitch_maqam_sheet.dart';
import 'practice_studio_painters.dart';
import 'quran_audio_service.dart';
import 'quran_timing_service.dart';
import 'svrc_studio_view.dart';
import 'youtube_web_capture.dart';

enum PracticeStudioTab { studio, svrc, analyze, library, history }

/// Full-screen Dark DAW Practice Studio ("Ngabar PitchLab PRO"):
/// - Responsive Desktop/Web 2-column workstation (`>= 760px`) & Mobile DAW interface (`< 760px`)
/// - Real-time 16 kHz YIN F0 piano-roll visualizer + synchronized waveform + live stereo LED VU meter
/// - Offline 32-clip Maqam-478 library + EveryAyah Qari + custom audio import + Teacher voice capture
/// - Post-take `/10` Score & 3D Pitch Comparison graph + timestamped notes
/// - Microtonal ±50¢ Tuner, step-by-step Note Drill, 3-step Vocal Range Finder & Studio Metronome
class PracticeStudioScreen extends StatefulWidget {
  final int? initialSurah;
  final int? initialAyah;
  final TilawahMaqam? initialMaqam;
  final NaghamStudioTab? initialTab;

  const PracticeStudioScreen({
    super.key,
    this.initialSurah,
    this.initialAyah,
    this.initialMaqam,
    this.initialTab,
  });

  @override
  State<PracticeStudioScreen> createState() => _PracticeStudioScreenState();
}

class _PracticeStudioScreenState extends State<PracticeStudioScreen>
    with TickerProviderStateMixin {
  static const int _studioSampleRate = 16000;
  static const int _studioSliceSamples = 512;
  static const int _studioSliceBytes = _studioSliceSamples * 2;
  static const List<double> _speedOptions = [0.5, 0.75, 1.0, 1.25, 1.5, 2.0];

  late PracticeStudioTab _activeTab;
  late TilawahMaqam _selectedMaqam;
  late TilawahMaqam _expandedLibraryMaqam;
  MaqamLevel _selectedLevel = MaqamLevel.nawa;

  MaqamPhrasePreset? _activeRemotePreset;
  MaqamReferenceClip? _selectedOfflineClip;
  MaqamCatalogItem? _selectedExtraClip;
  bool _hasActiveReference = true;
  bool _useSelectedSurahAudio = false;
  QariReciter _studioQari = QuranAudioService.instance.selectedQari;
  int? _studioLoopEndAyah;
  int? _customTargetSurah;
  int? _customTargetAyah;

  // Running Ayah Strip with Voice-Synced Backlight
  late final rq.QuranRepository _quranRepo =
      rq.QuranRepository(rq.QuranMetadataService());
  final ScrollController _ayahStripScrollCtrl = ScrollController();
  int _ayahStripSurah = 44;
  int _ayahStripStartAyah = 16;
  int _ayahStripEndAyah = 21;
  bool _ayahStripVisible = true;
  List<({int surah, int ayah, int wordIndex, String text, String normPh})>
      _ayahStripWords = const [];
  List<double> _ayahStripWordWeights = const [];
  final List<GlobalKey> _ayahWordKeys = [];
  double _voiceWordProgress = 0.0;
  int _lastAsrAnchorWordIdx = 0;
  DateTime? _lastVoiceWordTickAt;
  DateTime? _lastPlaybackBridgeTickAt;
  int _lastScrolledAyahWordIdx = -1;
  double _prevVoiceDb = -60.0;
  double _prevVoiceHz = 0.0;
  DateTime? _lastSyllableOnsetAt;
  final Float32List _studioAsrAccum = Float32List(4096);
  int _studioAsrSampleFill = 0;
  int _asrConsumedCompactLen = 0;
  DateTime? _lastAsrMatchAt;
  bool _autoAyahDetectEnabled = true;
  bool _aiDetectedLock = false;
  bool _extendingAyahStrip = false;
  String? _liveAsrSnippet;
  bool _aiDetectInFlight = false;
  DateTime? _lastAiDetectAt;
  String _lastAiDetectQuery = '';
  Float32List? _playingPlaybackPcm16k;
  int _playbackAsrCursorSample = 0;
  bool _startingPlayback = false;
  bool _customAudioNeedsAyahSelection = false;
  final Map<String, Float32List> _uploadedPcm16kByPresetId = {};
  late final rq.DictationSequencer _studioSequencer =
      rq.DictationSequencer(_onStudioSequencerEvent);
  final rq.AsrTokenProcessor _studioTokenProcessor = rq.AsrTokenProcessor();
  List<rq.ContinuousQuranWord> _sequencerSurahWords = const [];
  int _sequencerConfiguredSurah = 0;
  int _sequencerBasmalahWordCount = 0;
  bool _sequencerExpectingNewSegment = true;
  String _sequencerLastAsrText = '';
  int _sequencerPrefixSkipChars = 0;
  rq.TranscriptionResult? _lastStudioAsrResult;
  int _prayerEngineBoundSurah = 0;

  Future<void> _startPrayerEngineTracking(int surah, int ayah) async {
    final ctrl = AppState.instance.highlightingController;
    if (ctrl == null) return;
    await ctrl.setTargetSurah(
      surah,
      preserveOtherSurahStates: false,
      clearTargetSurah: true,
    );
    if (!mounted) return;
    AppState.instance.onPracticeStudioAsrReset?.call();
    ctrl.setManualAyah(surah, ayah);
    ctrl.startRecordingSession();
    _prayerEngineBoundSurah = surah;
    _playheadFrameNotifier.value++;
  }

  void _stopPrayerEngineTracking() {
    final ctrl = AppState.instance.highlightingController;
    if (ctrl == null || _prayerEngineBoundSurah == 0) return;
    try {
      ctrl.finalize();
    } catch (_) {}
    _prayerEngineBoundSurah = 0;
  }

  bool get _isSequencerPrecisionActive =>
      _sequencerSurahWords.isNotEmpty &&
      _sequencerConfiguredSurah == _ayahStripSurah &&
      (_aiDetectedLock || !_autoAyahDetectEnabled) &&
      AppState.instance.isPracticeStudioAiReadyNotifier.value;

  // DAW canvas & transport settings
  bool _showSemitoneGrid = true;
  bool _snapToMaqamScale = true;
  double _verticalZoom = 1.0;
  double _horizontalZoom = 1.0;
  double _playbackSpeed = 1.0;
  double _volume = 0.92;
  bool _muted = false;
  bool _loopClip = false;
  bool _talqinAutoHandover = false;

  // Live microphone & recording session
  AudioRecorder? _studioRecorder;
  StreamSubscription<Uint8List>? _micSub;
  Uint8List _pcmCarry = Uint8List(0);
  bool _micActive = false;
  bool _micStarting = false;
  String? _micError;
  int _recSeconds = 0;
  Timer? _recTimer;
  double _peakHoldDb = -60.0;
  DateTime? _peakUpdatedAt;
  String? _sessionStatusText;

  // Talqin handover & Teacher voice capture
  bool _talqinAwaitingUserAfterAudio = false;
  bool _capturingTeacherRef = false;
  Timer? _talqinPostAudioDelay;
  Timer? _talqinCaptureWindowTimer;
  double _talqinProgress = 0.0;

  // Vocal calibration & 3-Step Range Wizard
  Timer? _calibrationTimer;
  double _calibrationProgress = 0.0;
  int? _rangeWizardStep;
  double? _pendingRangeMinHz;
  double _manualMinHz = 110.0;
  double _manualMaxHz = 330.0;

  // Studio Metronome
  bool _metronomeOn = false;
  int _metronomeBpm = 72;
  int _metronomeBeat = 0;
  Timer? _metronomeTimer;

  // Tuner, Drill & Library interactive states
  double? _capturedTunerTargetHz;
  bool _drillPhraseMode = false;
  int _drillStepIndex = 0;
  double _drillHoldProgress = 0.0;
  final Set<int> _drillPassedSteps = <int>{};
  bool _drillCompleted = false;
  DateTime? _lastDrillFrameAt;
  TilawahMaqam? _tappedDegreeMaqam;
  int? _tappedDegreeIndex;
  NaghamTakeRecord? _inspectedTake;
  double _liveLevelCacheDb = -60.0;
  bool _practiceRunMode = false;
  double? _scrubPreviewFrac;

  // 60fps scrolling playhead clock (Listen interpolation + Record Stopwatch)
  Ticker? _playheadTicker;
  final ValueNotifier<int> _playheadFrameNotifier = ValueNotifier<int>(0);
  final Stopwatch _recStopwatch = Stopwatch();
  double _lastAudioPosSec = 0.0;
  DateTime _lastAudioPosAt = DateTime.now();

  // Real-time Qari vocal pitch extraction cache (keyed by qariId_surah_ayah)
  final Map<String, MaqamPhrasePreset> _qariPresetCache = {};
  final Set<String> _qariExtractingKeys = {};
  bool _isExtractingQariPitch = false;
  double _lastQariPosSec = 0.0;
  DateTime _lastQariPosAt = DateTime.now();
  int _lastRawQariPosMs = -1;
  int _lastQariTrackSurah = -1;
  int _lastQariTrackAyah = -1;

  @override
  void initState() {
    super.initState();
    _selectedMaqam = widget.initialMaqam ?? TilawahMaqam.nahawand;
    _expandedLibraryMaqam = _selectedMaqam;
    _activeTab = switch (widget.initialTab) {
      NaghamStudioTab.library => PracticeStudioTab.library,
      NaghamStudioTab.history => PracticeStudioTab.history,
      _ => PracticeStudioTab.studio,
    };

    final analyzer = PitchMaqamAnalyzer.instance;
    if (widget.initialSurah != null) {
      final int safeSurah = QuranMetadata.clampSurah(widget.initialSurah!);
      final int maxAyah = QuranMetadata.getAyahCount(safeSurah);
      final int safeAyah =
          (widget.initialAyah ?? 1).clamp(1, maxAyah > 0 ? maxAyah : 1);
      _ayahStripSurah = safeSurah;
      _ayahStripStartAyah = safeAyah;
      _ayahStripEndAyah = math.min(maxAyah, safeAyah + 2);
      _customTargetSurah = safeSurah;
      _customTargetAyah = safeAyah;
      _useSelectedSurahAudio = true;
      _selectedOfflineClip = null;
      _selectedExtraClip = null;
      _autoAyahDetectEnabled = false;
      _aiDetectedLock = true;
      unawaited(_ensureQariPitchExtracted(
        qari: _studioQari,
        surah: safeSurah,
        ayah: safeAyah,
      ));
    } else if (analyzer.incomingRemoteGuideNotifier.value != null &&
        widget.initialTab == null) {
      _activeRemotePreset = analyzer.incomingRemoteGuideNotifier.value;
      _selectedMaqam = _activeRemotePreset!.maqam;
      _expandedLibraryMaqam = _selectedMaqam;
      _selectedLevel = _activeRemotePreset!.level;
    } else if (_selectedOfflineClip == null && _selectedExtraClip == null) {
      _selectedOfflineClip = PitchMaqamAnalyzer.defaultStudioClip;
      _selectedMaqam = PitchMaqamAnalyzer.defaultStudioClip.maqam;
      _expandedLibraryMaqam = _selectedMaqam;
    }
    unawaited(analyzer.loadOfflineClipPitchData().then((_) {
      if (mounted) setState(() {});
    }));
    _manualMinHz = analyzer.vocalMinHz ?? 110.0;
    _manualMaxHz = analyzer.vocalMaxHz ?? 330.0;

    analyzer.liveLevelDbNotifier.addListener(_onLevelTick);
    analyzer.revision.addListener(_onAnalyzerTick);
    MaqamToneSynthesizer.instance.playbackPositionNotifier
        .addListener(_onSynthPositionTick);
    QuranAudioService.instance.isPlayingNotifier.addListener(_onQariAudioTick);
    QuranAudioService.instance.audioEventRevisionNotifier
        .addListener(_onQariAudioTick);
    _playheadTicker = createTicker((_) {
      if (!mounted) return;
      final synth = MaqamToneSynthesizer.instance;
      if (synth.isPlaying || _isQariAudioActive || _micActive) {
        if (_micActive && _ayahStripWords.isNotEmpty) {
          if (!_isSequencerPrecisionActive) {
            final now = DateTime.now();
            final dtSec = _lastVoiceWordTickAt == null
                ? 0.016
                : (now.difference(_lastVoiceWordTickAt!).inMilliseconds /
                        1000.0)
                    .clamp(0.0, 0.25);
            _lastVoiceWordTickAt = now;
            final sample =
                PitchMaqamAnalyzer.instance.latestSampleNotifier.value;
            _advanceVoiceWordSync(dtSec, now, sample);
          } else {
            _lastVoiceWordTickAt = null;
          }
        } else {
          _lastVoiceWordTickAt = null;
          if (synth.isPlaying &&
              _playingPlaybackPcm16k != null &&
              _playingPlaybackPcm16k!.length >= 1600) {
            final pcm = _playingPlaybackPcm16k!;
            final double p =
                synth.playbackProgressNotifier.value.clamp(0.0, 1.0);
            final int targetSample = (p * pcm.length).round().clamp(0, pcm.length);
            // Only reset ASR buffer when user explicitly scrubs backward (>1s)
            if (targetSample + 16000 < _playbackAsrCursorSample) {
              _playbackAsrCursorSample = targetSample;
              _asrConsumedCompactLen = 0;
              _lastAsrAnchorWordIdx = 0;
              _voiceWordProgress = 0.0;
              _studioTokenProcessor.reset();
              _sequencerExpectingNewSegment = true;
              _sequencerLastAsrText = '';
              _sequencerPrefixSkipChars = 0;
              final ctrl = AppState.instance.highlightingController;
              if (ctrl != null && _prayerEngineBoundSurah == _ayahStripSurah) {
                ctrl.clearHighlightsForSurah(_ayahStripSurah);
                ctrl.setManualAyah(_ayahStripSurah, _ayahStripStartAyah);
                ctrl.startRecordingSession();
              }
              AppState.instance.onPracticeStudioAsrReset?.call();
            }
            const int feedChunkLen = 1600; // 100ms @ 16kHz — identical to Mode Prayer
            int fedCount = 0;
            final int maxFeedPerFrame = kIsWeb ? 3 : 4;
            while (_playbackAsrCursorSample + feedChunkLen <= targetSample &&
                fedCount < maxFeedPerFrame) {
              // Feed clean raw 16kHz PCM directly — 100% identical to Mode Prayer
              // (no per-chunk gain pumping that distorts soft syllables/silence).
              final slice = Float32List.fromList(
                Float32List.sublistView(
                  pcm,
                  _playbackAsrCursorSample,
                  _playbackAsrCursorSample + feedChunkLen,
                ),
              );
              final bool accepted =
                  AppState.instance.onPracticeStudioAsrFeedChunk?.call(slice) ??
                      false;
              if (!accepted) break;
              _playbackAsrCursorSample += feedChunkLen;
              fedCount++;
            }
            if (synth.isPlaying &&
                _playingPlaybackPcm16k != null &&
                !_isSequencerPrecisionActive &&
                (_aiDetectedLock || !_autoAyahDetectEnabled)) {
              _advancePlaybackWordBridge(
                pcm,
                targetSample: targetSample,
              );
            }
          }
        }
        _playheadFrameNotifier.value++;
      } else if (!_startingPlayback) {
        _lastVoiceWordTickAt = null;
        _lastPlaybackBridgeTickAt = null;
        if (_playingPlaybackPcm16k != null) {
          final int rem = _playingPlaybackPcm16k!.length - _playbackAsrCursorSample;
          if (rem > 1600 && rem < _playingPlaybackPcm16k!.length) {
            AppState.instance.onPracticeStudioAsrFeedChunk?.call(
              Float32List.sublistView(
                  _playingPlaybackPcm16k!, _playbackAsrCursorSample),
              isFinal: true,
            );
          }
          _playingPlaybackPcm16k = null;
          _stopPrayerEngineTracking();
          AppState.instance.isPracticeStudioAsrListening = false;
          AppState.instance.onPracticeStudioAsrTranscript = null;
          AppState.instance.onPracticeStudioAsrResult = null;
        }
        _playheadTicker?.stop();
      }
    });
    unawaited(_loadAyahStripVerses());
    unawaited(MaqamExtraPackService.instance.init());

    unawaited(analyzer.loadPreferences().then((_) {
      if (!mounted) return;
      setState(() {
        _manualMinHz = analyzer.vocalMinHz ?? _manualMinHz;
        _manualMaxHz = analyzer.vocalMaxHz ?? _manualMaxHz;
        if (_inspectedTake == null && analyzer.practiceHistory.isNotEmpty) {
          _inspectedTake = analyzer.practiceHistory.first;
        }
      });
    }));

    if (widget.initialTab == NaghamStudioTab.tunerDrill) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          unawaited(_openToolsModal(initialToolTab: 0));
        }
      });
    }
  }

  @override
  void dispose() {
    _playheadTicker?.dispose();
    _playheadFrameNotifier.dispose();
    _ayahStripScrollCtrl.dispose();
    _stopPrayerEngineTracking();
    AppState.instance.isPracticeStudioAsrListening = false;
    AppState.instance.onPracticeStudioAsrTranscript = null;
    AppState.instance.onPracticeStudioAsrResult = null;
    _recStopwatch.stop();
    MaqamToneSynthesizer.instance.playbackPositionNotifier
        .removeListener(_onSynthPositionTick);
    QuranAudioService.instance.isPlayingNotifier
        .removeListener(_onQariAudioTick);
    QuranAudioService.instance.audioEventRevisionNotifier
        .removeListener(_onQariAudioTick);
    PitchMaqamAnalyzer.instance.liveLevelDbNotifier.removeListener(_onLevelTick);
    PitchMaqamAnalyzer.instance.revision.removeListener(_onAnalyzerTick);
    PitchMaqamAnalyzer.instance.isCalibratingNotifier.value = false;
    _recTimer?.cancel();
    _metronomeTimer?.cancel();
    _calibrationTimer?.cancel();
    _talqinPostAudioDelay?.cancel();
    _talqinCaptureWindowTimer?.cancel();
    unawaited(_stopStudioMic(saveTake: false));
    unawaited(MaqamToneSynthesizer.instance.stop());
    if (_useSelectedSurahAudio && _isQariAudioActive) {
      unawaited(QuranAudioService.instance.stop());
    }
    super.dispose();
  }

  bool get _isId => AppState.instance.isIndonesian;

  bool get _isAnyMicCapturing =>
      _micActive || AppState.instance.isRecordingNotifier.value;

  bool get _isQariAudioActive {
    final audio = QuranAudioService.instance;
    return audio.isPlaying || audio.isBuffering;
  }

  bool get _isAnyReferencePlaying =>
      MaqamToneSynthesizer.instance.isPlaying || _isQariAudioActive;

  void _onQariAudioTick() {
    if (!mounted) return;
    final audio = QuranAudioService.instance;
    if (_isQariAudioActive) {
      _ensurePlayheadTicker();
      final int? s = audio.activeSurah;
      final int? a = audio.activeAyah;
      if (s != null && a != null) {
        if (s != _lastQariTrackSurah || a != _lastQariTrackAyah) {
          _lastQariTrackSurah = s;
          _lastQariTrackAyah = a;
          _lastRawQariPosMs = -1;
          _lastQariPosSec = audio.currentPositionMs / 1000.0;
          _lastQariPosAt = DateTime.now();
          unawaited(_ensureQariPitchExtracted(
            qari: audio.selectedQari,
            surah: s,
            ayah: a,
          ));
        }
        if (s != _ayahStripSurah || a < _ayahStripStartAyah) {
          unawaited(
            _loadAyahStripVerses(surahOverride: s, startAyahOverride: a),
          );
        } else if (a >= _ayahStripEndAyah) {
          unawaited(_appendNextAyahsToStrip());
        }
      }
    }
    _playheadFrameNotifier.value++;
    setState(() {});
  }

  String _qariCacheKey(QariReciter qari, int surah, int ayah) =>
      '${qari.id}_${surah}_$ayah';

  Future<void> _ensureQariPitchExtracted({
    required QariReciter qari,
    required int surah,
    required int ayah,
    bool prefetchNext = true,
  }) async {
    final int safeSurah = QuranMetadata.clampSurah(surah);
    final int maxAyah = QuranMetadata.getAyahCount(safeSurah);
    final int safeAyah = ayah.clamp(1, maxAyah > 0 ? maxAyah : 1);
    final String key = _qariCacheKey(qari, safeSurah, safeAyah);

    void maybePrefetchNext() {
      if (prefetchNext && safeAyah < maxAyah) {
        unawaited(_ensureQariPitchExtracted(
          qari: qari,
          surah: safeSurah,
          ayah: safeAyah + 1,
          prefetchNext: false,
        ));
      }
    }

    if (_qariPresetCache.containsKey(key)) {
      if (mounted && _isExtractingQariPitch) {
        setState(() => _isExtractingQariPitch = false);
      }
      maybePrefetchNext();
      return;
    }
    if (_qariExtractingKeys.contains(key)) return;
    _qariExtractingKeys.add(key);

    final bool isCurrentTarget =
        (QuranAudioService.instance.activeSurah ?? _ayahStripSurah) == safeSurah &&
            (QuranAudioService.instance.activeAyah ?? _ayahStripStartAyah) ==
                safeAyah;
    if (mounted && isCurrentTarget) {
      setState(() => _isExtractingQariPitch = true);
    }

    try {
      ImportedAudioPcm? decoded;
      final String url =
          VerseAudioPlayer.getAyahAudioUrl(safeSurah, safeAyah, qari: qari);
      if (kIsWeb) {
        decoded = await fetchAndDecodeDirectAudioUrl16kHz(url);
      } else if (supportsBrowserAudioImport) {
        final String localPath = await VerseAudioPlayer.ensureAyahDownloaded(
          safeSurah,
          safeAyah,
          qari: qari,
        );
        if (localPath.isNotEmpty) {
          decoded = await decodeLocalAudioFile16kHz(localPath);
        }
      }
      if (!mounted) return;
      if (decoded != null && decoded.samples16kHz.length >= 1600) {
        final surahName = QuranMetadata.getSurahNameEnglish(safeSurah);
        final preset =
            PitchMaqamAnalyzer.instance.extractTimeAlignedPresetFrom16kHz(
          samples16kHz: decoded.samples16kHz,
          maqam: _selectedMaqam,
          level: _selectedLevel,
          title: '${qari.shortName} • QS $safeSurah. $surahName:$safeAyah',
          idOverride: 'qari_$key',
          linkedSurah: safeSurah,
          linkedAyah: safeAyah,
        );
        if (preset != null) {
          _qariPresetCache[key] = preset;
          if (_qariPresetCache.length > 24) {
            _qariPresetCache.remove(_qariPresetCache.keys.first);
          }
        }
      }
    } catch (_) {
      // Fall back gracefully to synthetic preset if network/decoder is unavailable
    } finally {
      _qariExtractingKeys.remove(key);
      if (mounted) {
        final activeS =
            QuranAudioService.instance.activeSurah ?? _ayahStripSurah;
        final activeA =
            QuranAudioService.instance.activeAyah ?? _ayahStripStartAyah;
        final activeQ = _isQariAudioActive
            ? QuranAudioService.instance.selectedQari
            : _studioQari;
        final activeKey = _qariCacheKey(activeQ, activeS, activeA);
        setState(() {
          _isExtractingQariPitch = _qariExtractingKeys.contains(activeKey);
        });
        _playheadFrameNotifier.value++;
      }
      maybePrefetchNext();
    }
  }

  Future<void> _selectSurahAyahReference({
    required int surah,
    required int ayah,
    QariReciter? qari,
    int? loopEndAyah,
    bool autoPlay = false,
    bool switchToStudioTab = false,
  }) async {
    final int safeSurah = QuranMetadata.clampSurah(surah);
    final int maxAyah = QuranMetadata.getAyahCount(safeSurah);
    final int safeAyah = ayah.clamp(1, maxAyah > 0 ? maxAyah : 1);
    final bool keepCustomWav = _activeRemotePreset?.customWavKey != null &&
        !autoPlay &&
        qari == null &&
        loopEndAyah == null;
    final bool wasPlayingBeforeSwitch = _isAnyReferencePlaying;

    if (!keepCustomWav) {
      _cancelTalqinWorkflow();
      await MaqamToneSynthesizer.instance.stop();
      await QuranAudioService.instance.stop();
    }

    if (!mounted) return;
    setState(() {
      _autoAyahDetectEnabled = false;
      _aiDetectedLock = true;
      _customAudioNeedsAyahSelection = false;
      _customTargetSurah = safeSurah;
      _customTargetAyah = safeAyah;
      _ayahStripVisible = true;
      _hasActiveReference = true;
      if (!keepCustomWav) {
        _selectedOfflineClip = null;
        _selectedExtraClip = null;
        _activeRemotePreset = null;
        _useSelectedSurahAudio = true;
        _studioLoopEndAyah = loopEndAyah != null
            ? loopEndAyah.clamp(safeAyah, maxAyah > 0 ? maxAyah : safeAyah)
            : null;
        if (qari != null) {
          _studioQari = qari;
        }
      }
      if (switchToStudioTab) {
        _activeTab = PracticeStudioTab.studio;
      }
    });

    AppState.instance.onPracticeStudioAsrReset?.call();
    await _loadAyahStripVerses(
      surahOverride: safeSurah,
      startAyahOverride: safeAyah,
    );
    if (!mounted) return;
    if (!keepCustomWav) {
      unawaited(_ensureQariPitchExtracted(
        qari: _studioQari,
        surah: safeSurah,
        ayah: safeAyah,
      ));
    }

    if (!keepCustomWav && (autoPlay || wasPlayingBeforeSwitch)) {
      await _playSelectedSurahAudio();
    } else if (MaqamToneSynthesizer.instance.isPlaying || _micActive) {
      unawaited(_startPrayerEngineTracking(safeSurah, safeAyah));
    }
    unawaited(AppState.instance.onPracticeStudioEnsureAiReady?.call(context));
  }

  Future<void> _playSelectedSurahAudio() async {
    _cancelTalqinWorkflow();
    await MaqamToneSynthesizer.instance.stop();
    if (!PitchMaqamAnalyzer.instance.headphoneMode && _micActive) {
      await _stopStudioMic(saveTake: false);
    }
    final audio = QuranAudioService.instance;
    await audio.setQari(_studioQari);
    await audio.setPlaybackSpeed(_playbackSpeed);
    await audio.setVolume(_muted ? 0.0 : _volume);
    final int targetSurah = QuranMetadata.clampSurah(_ayahStripSurah);
    final int maxAyah = QuranMetadata.getAyahCount(targetSurah);
    final int startAyah =
        _ayahStripStartAyah.clamp(1, maxAyah > 0 ? maxAyah : 1);
    final int? endAyah = _studioLoopEndAyah;

    _lastQariTrackSurah = targetSurah;
    _lastQariTrackAyah = startAyah;
    _lastRawQariPosMs = -1;
    _lastQariPosSec = 0.0;
    _lastQariPosAt = DateTime.now();
    unawaited(_ensureQariPitchExtracted(
      qari: _studioQari,
      surah: targetSurah,
      ayah: startAyah,
    ));

    if (endAyah != null && endAyah >= startAyah) {
      await audio.playLoopRange(
        surah: targetSurah,
        startAyah: startAyah,
        endAyah: endAyah.clamp(startAyah, maxAyah > 0 ? maxAyah : startAyah),
        repeatTotal: _loopClip ? 99 : 3,
      );
    } else if (_loopClip) {
      await audio.playLoopRange(
        surah: targetSurah,
        startAyah: startAyah,
        endAyah: startAyah,
        repeatTotal: 99,
      );
    } else {
      audio.clearLoop();
      await audio.play(
        surah: targetSurah,
        ayah: startAyah,
        continuous: true,
      );
    }
    _ensurePlayheadTicker();
  }

  MaqamPhrasePreset get _currentPreset {
    if (_activeRemotePreset != null) return _activeRemotePreset!;
    if (_selectedOfflineClip != null) {
      return PitchMaqamAnalyzer.instance.presetForOfflineClip(
        _selectedOfflineClip!,
        isIndonesian: _isId,
      );
    }
    if (_useSelectedSurahAudio && _selectedExtraClip == null) {
      final audio = QuranAudioService.instance;
      final int s = audio.activeSurah ?? _ayahStripSurah;
      final int a = audio.activeAyah ?? _ayahStripStartAyah;
      final QariReciter q = _isQariAudioActive ? audio.selectedQari : _studioQari;
      final cached = _qariPresetCache[_qariCacheKey(q, s, a)];
      if (cached != null) return cached;
    }
    return PitchMaqamAnalyzer.defaultPresetFor(
      _selectedMaqam,
      level: _selectedLevel,
    );
  }

  String get _activeReferenceTitle {
    if (_selectedExtraClip != null) {
      return '${PitchMaqamAnalyzer.maqamName(_selectedExtraClip!.maqam)} #${_selectedExtraClip!.indexNum.toString().padLeft(2, "0")} (Ekstra)';
    }
    if (_selectedOfflineClip != null) {
      return _isId
          ? _selectedOfflineClip!.labelId
          : _selectedOfflineClip!.labelEn;
    }
    if (_activeRemotePreset != null) {
      return _activeRemotePreset!.title(_isId);
    }
    if (_useSelectedSurahAudio) {
      final surahName = QuranMetadata.getSurahNameEnglish(_ayahStripSurah);
      return '${_studioQari.shortName} • QS $_ayahStripSurah. $surahName:$_ayahStripStartAyah';
    }
    return _currentPreset.title(_isId);
  }

  void _onSynthPositionTick() {
    final synth = MaqamToneSynthesizer.instance;
    _lastAudioPosSec = synth.playbackPositionNotifier.value.inMilliseconds / 1000.0;
    _lastAudioPosAt = DateTime.now();
    if (synth.isPlaying) {
      _ensurePlayheadTicker();
    }
  }

  void _ensurePlayheadTicker() {
    final ticker = _playheadTicker;
    if (ticker == null) return;
    if (!ticker.isActive &&
        (MaqamToneSynthesizer.instance.isPlaying ||
            _isQariAudioActive ||
            _micActive)) {
      ticker.start();
    }
  }

  double? _smoothActiveProgress(double totalDurSec) {
    final synth = MaqamToneSynthesizer.instance;
    final dur = math.max(1.0, totalDurSec);
    if (synth.isPlaying) {
      final elapsedSinceTick =
          DateTime.now().difference(_lastAudioPosAt).inMilliseconds / 1000.0;
      final interpSec =
          _lastAudioPosSec + elapsedSinceTick.clamp(0.0, 0.35) * _playbackSpeed;
      return (interpSec / dur).clamp(0.0, 1.0);
    }
    if (_isQariAudioActive) {
      final audio = QuranAudioService.instance;
      final int qDurMs = audio.currentDurationMs;
      final double qDur = qDurMs > 0 ? qDurMs / 1000.0 : dur;
      final int rawMs = audio.currentPositionMs;
      if (rawMs != _lastRawQariPosMs) {
        _lastRawQariPosMs = rawMs;
        _lastQariPosSec = rawMs / 1000.0;
        _lastQariPosAt = DateTime.now();
      }
      final double elapsedSinceTick = audio.isPlaying
          ? (DateTime.now().difference(_lastQariPosAt).inMilliseconds / 1000.0)
              .clamp(0.0, 0.25)
          : 0.0;
      final double interpSec =
          _lastQariPosSec + elapsedSinceTick * _playbackSpeed;
      return (interpSec / math.max(1.0, qDur)).clamp(0.0, 1.0);
    }
    if (_micActive) {
      final recSec = _recStopwatch.elapsedMilliseconds / 1000.0;
      return (recSec / math.max(dur, recSec)).clamp(0.0, 1.0);
    }
    if (_talqinAwaitingUserAfterAudio) return _talqinProgress;
    return _scrubPreviewFrac;
  }

  void _onLevelTick() {
    final db = PitchMaqamAnalyzer.instance.liveLevelDbNotifier.value;
    _liveLevelCacheDb = db;
    final now = DateTime.now();
    if (db >= _peakHoldDb ||
        _peakUpdatedAt == null ||
        now.difference(_peakUpdatedAt!).inMilliseconds > 1400) {
      _peakHoldDb = db;
      _peakUpdatedAt = now;
    }
  }

  void _onAnalyzerTick() {
    if (!mounted) return;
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
        _drillHoldProgress = math.max(0.0, _drillHoldProgress - dtMs / 2000.0);
      }
      return;
    }

    final notes = PitchMaqamAnalyzer.buildDrillNotesForPreset(
      _currentPreset,
      scaleMode: !_drillPhraseMode,
    );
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
    if (bestErr <= 0.38) {
      final next = (_drillHoldProgress + dtMs / 900.0).clamp(0.0, 1.0);
      if (next >= 1.0) {
        _drillPassedSteps.add(safeStep);
        _drillHoldProgress = 0.0;
        if (safeStep + 1 < notes.length) {
          _drillStepIndex = safeStep + 1;
        } else {
          _drillCompleted = true;
        }
      } else {
        _drillHoldProgress = next;
      }
    } else if (_drillHoldProgress > 0.0) {
      _drillHoldProgress = math.max(0.0, _drillHoldProgress - dtMs / 1700.0);
    }
  }

  void _cancelTalqinWorkflow() {
    _talqinAwaitingUserAfterAudio = false;
    _capturingTeacherRef = false;
    _talqinPostAudioDelay?.cancel();
    _talqinCaptureWindowTimer?.cancel();
    _talqinProgress = 0.0;
  }

  Future<void> _startStudioMic({bool resetExisting = false}) async {
    if (_micStarting) return;
    if (AppState.instance.isRecordingNotifier.value) {
      if (resetExisting) PitchMaqamAnalyzer.instance.reset();
      return;
    }
    if (_micActive) {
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
            _micError = _isId
                ? 'Izin mikrofon belum diberikan'
                : 'Microphone permission denied';
            _micStarting = false;
          });
        }
        return;
      }

      const configs = kIsWeb
          ? <RecordConfig>[
              RecordConfig(
                encoder: AudioEncoder.pcm16bits,
                sampleRate: _studioSampleRate,
                numChannels: 1,
              ),
            ]
          : <RecordConfig>[
              RecordConfig(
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
              RecordConfig(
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
        } catch (_) {
          if (i == configs.length - 1) rethrow;
        }
      }

      if (stream == null) {
        await rec.dispose();
        if (mounted) {
          setState(() {
            _micError = _isId
                ? 'Stream mikrofon tidak tersedia'
                : 'Microphone stream unavailable';
            _micStarting = false;
          });
        }
        return;
      }

      _studioRecorder = rec;
      _pcmCarry = Uint8List(0);
      _micActive = true;
      _micStarting = false;
      _recSeconds = 0;
      _voiceWordProgress = 0.0;
      _lastAsrAnchorWordIdx = 0;
      _lastVoiceWordTickAt = null;
      _lastPlaybackBridgeTickAt = null;
      _lastScrolledAyahWordIdx = -1;
      _studioAsrSampleFill = 0;
      _asrConsumedCompactLen = 0;
      _lastAsrMatchAt = null;
      _playingPlaybackPcm16k = null;
      _playbackAsrCursorSample = 0;
      _lastAiDetectQuery = '';
      if (_autoAyahDetectEnabled) {
        _aiDetectedLock = false;
        _liveAsrSnippet = null;
      }
      AppState.instance.onPracticeStudioAsrReset?.call();
      AppState.instance.onPracticeStudioAsrTranscript = _onStudioAsrTranscript;
      AppState.instance.onPracticeStudioAsrResult = _onStudioAsrResult;
      AppState.instance.isPracticeStudioAsrListening = true;
      _studioTokenProcessor.reset();
      _sequencerExpectingNewSegment = true;
      _sequencerLastAsrText = '';
      if (!_autoAyahDetectEnabled || _aiDetectedLock) {
        _configureStudioSequencer(
          _ayahStripSurah,
          _ayahStripStartAyah,
          forceClear: true,
        );
        unawaited(_startPrayerEngineTracking(
          _ayahStripSurah,
          _ayahStripStartAyah,
        ));
      }
      unawaited(AppState.instance.onPracticeStudioEnsureAiReady
          ?.call(context)
          .then((ok) {
        if (ok && mounted && _micActive && (!_autoAyahDetectEnabled || _aiDetectedLock)) {
          unawaited(_startPrayerEngineTracking(
            _ayahStripSurah,
            _ayahStripStartAyah,
          ));
        }
      }));
      _recStopwatch
        ..reset()
        ..start();
      _ensurePlayheadTicker();
      _recTimer?.cancel();
      _recTimer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (!mounted || !_micActive) return;
        setState(() => _recSeconds++);
      });

      _micSub = stream.listen(
        (Uint8List rawData) {
          if (!_micActive || rawData.isEmpty) return;
          if (!PitchMaqamAnalyzer.instance.headphoneMode &&
              MaqamToneSynthesizer.instance.isPlaying) {
            return;
          }
          _ingestStudioPcmBytes(rawData);
        },
        onError: (_) {
          if (mounted) setState(() => _micActive = false);
        },
        onDone: () {
          if (mounted) setState(() => _micActive = false);
        },
        cancelOnError: true,
      );

      if (mounted) setState(() {});
    } catch (e) {
      _micStarting = false;
      _micActive = false;
      _recTimer?.cancel();
      if (mounted) {
        setState(() => _micError = '${_isId ? "Gagal membuka mic" : "Mic error"}: $e');
      }
    }
  }

  void _ingestStudioPcmBytes(Uint8List incoming) {
    final Uint8List raw = incoming.offsetInBytes % 2 != 0
        ? Uint8List.fromList(incoming)
        : incoming;
    final Uint8List combined = _pcmCarry.isEmpty
        ? raw
        : (Uint8List(_pcmCarry.length + raw.length)
          ..setAll(0, _pcmCarry)
          ..setAll(_pcmCarry.length, raw));

    int offset = 0;
    while (combined.length - offset >= _studioSliceBytes) {
      final slice = Uint8List.view(
        combined.buffer,
        combined.offsetInBytes + offset,
        _studioSliceBytes,
      );
      offset += _studioSliceBytes;
      final aligned =
          slice.offsetInBytes % 2 != 0 ? Uint8List.fromList(slice) : slice;
      final int16 = Int16List.view(
        aligned.buffer,
        aligned.offsetInBytes,
        _studioSliceSamples,
      );
      final floats = Float32List(_studioSliceSamples);
      for (int i = 0; i < _studioSliceSamples; i++) {
        floats[i] = int16[i] / 32768.0;
      }
      PitchMaqamAnalyzer.instance.onAudioChunk(floats);
      int srcPos = 0;
      while (srcPos < floats.length) {
        final int space = _studioAsrAccum.length - _studioAsrSampleFill;
        final int take = math.min(space, floats.length - srcPos);
        _studioAsrAccum.setRange(
          _studioAsrSampleFill,
          _studioAsrSampleFill + take,
          floats,
          srcPos,
        );
        _studioAsrSampleFill += take;
        srcPos += take;
        if (_studioAsrSampleFill >= _studioAsrAccum.length) {
          AppState.instance.onPracticeStudioAsrFeedChunk?.call(
            Float32List.fromList(_studioAsrAccum),
          );
          _studioAsrSampleFill = 0;
        }
      }
    }

    _pcmCarry = offset < combined.length
        ? Uint8List.fromList(
            Uint8List.view(combined.buffer, combined.offsetInBytes + offset),
          )
        : Uint8List(0);
  }

  Future<void> _stopStudioMic({bool saveTake = true}) async {
    final wasActive = _micActive;
    _micActive = false;
    _micStarting = false;
    if (_studioAsrSampleFill > 0) {
      AppState.instance.onPracticeStudioAsrFeedChunk?.call(
        Float32List.sublistView(_studioAsrAccum, 0, _studioAsrSampleFill),
        isFinal: true,
      );
      _studioAsrSampleFill = 0;
    }
    _stopPrayerEngineTracking();
    AppState.instance.isPracticeStudioAsrListening = false;
    AppState.instance.onPracticeStudioAsrTranscript = null;
    AppState.instance.onPracticeStudioAsrResult = null;
    _recStopwatch.stop();
    _recTimer?.cancel();
    _recTimer = null;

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
    PitchMaqamAnalyzer.instance.liveLevelDbNotifier.value = -60.0;

    if (wasActive &&
        !_capturingTeacherRef &&
        !PitchMaqamAnalyzer.instance.isCalibrating &&
        PitchMaqamAnalyzer.instance.samples.length >= 10) {
      if (_practiceRunMode || !saveTake) {
        final wasPracticeRun = _practiceRunMode;
        _practiceRunMode = false;
        if (wasPracticeRun && mounted) {
          final liveRes = PitchMaqamAnalyzer.instance
              .analyzeAgainst(_selectedMaqam, preset: _currentPreset);
          final score10 = (liveRes.overallScorePct / 10.0).toStringAsFixed(1);
          setState(() {
            _sessionStatusText = _isId
                ? 'Practice run • Skor $score10 / 10 (tidak disimpan)'
                : 'Practice run • Score $score10 / 10 (not saved)';
          });
          return;
        }
      } else {
        final saved = await _saveActiveTakeToHistory(silent: true);
        if (saved != null && mounted) {
          final score10 = (saved.overallScorePct / 10.0).toStringAsFixed(1);
          setState(() {
            _inspectedTake = saved;
            _sessionStatusText = _isId
                ? 'Take tersimpan • Skor $score10 / 10'
                : 'Take saved • Score $score10 / 10';
          });
          unawaited(_openTakeResultSheet(saved));
          return;
        }
      }
    }
    _practiceRunMode = false;
    if (mounted) setState(() {});
  }

  Future<void> _togglePracticeRun() async {
    _cancelTalqinWorkflow();
    if (_micActive) {
      await _stopStudioMic(saveTake: false);
      return;
    }
    _practiceRunMode = true;
    if (!PitchMaqamAnalyzer.instance.headphoneMode) {
      await MaqamToneSynthesizer.instance.stop();
    }
    await QuranAudioService.instance.stop();
    await _startStudioMic(resetExisting: true);
  }

  Future<void> _toggleRecordTake() async {
    _cancelTalqinWorkflow();
    if (_micActive) {
      await _stopStudioMic(saveTake: !_practiceRunMode);
    } else {
      _practiceRunMode = false;
      if (!PitchMaqamAnalyzer.instance.headphoneMode) {
        await MaqamToneSynthesizer.instance.stop();
      }
      await QuranAudioService.instance.stop();
      await _startStudioMic(resetExisting: true);
    }
  }

  Future<void> _toggleListenReference() async {
    _cancelTalqinWorkflow();
    final synth = MaqamToneSynthesizer.instance;
    if (_isAnyReferencePlaying) {
      await synth.stop();
      await QuranAudioService.instance.stop();
      if (mounted) setState(() {});
      return;
    }

    if (_selectedOfflineClip == null &&
        _selectedExtraClip == null &&
        !_useSelectedSurahAudio &&
        _customAudioNeedsAyahSelection) {
      _showToast(_isId
          ? 'Pilih Nama Surah & Ayat terlebih dahulu sebelum memutar.'
          : 'Please select Surah & Ayah first before playing.');
      await _openAyahStripPicker();
      if (!mounted || _customAudioNeedsAyahSelection) return;
    }

    await QuranAudioService.instance.stop();
    if (!PitchMaqamAnalyzer.instance.headphoneMode && _micActive) {
      await _stopStudioMic(saveTake: false);
    }

    final analyzer = PitchMaqamAnalyzer.instance;
    final double vol = _muted ? 0.0 : _volume;

    void onDone() {
      if (!mounted) return;
      if (_talqinAutoHandover) {
        _talqinAwaitingUserAfterAudio = true;
        final delayMs = analyzer.headphoneMode ? 60 : 220;
        _talqinPostAudioDelay?.cancel();
        _talqinPostAudioDelay = Timer(Duration(milliseconds: delayMs), () {
          if (!mounted || !_talqinAwaitingUserAfterAudio) return;
          unawaited(_startStudioMic(resetExisting: true));
        });
      }
      setState(() {});
    }

    if (_selectedExtraClip != null) {
      await _playExtraMaqamClip(_selectedExtraClip!, loop: _loopClip);
    } else if (_selectedOfflineClip != null) {
      await synth.playAsset(
        _selectedOfflineClip!.assetPath,
        clipId: _selectedOfflineClip!.id,
        speed: _playbackSpeed,
        volume: vol,
        loop: _loopClip,
        onCompleted: onDone,
      );
    } else if (_useSelectedSurahAudio && _activeRemotePreset == null) {
      await _playSelectedSurahAudio();
    } else {
      final preset = _currentPreset;
      final Uint8List? customWav = analyzer.referenceWavFor(preset.customWavKey);
      if (customWav != null) {
        final pcm = _uploadedPcm16kByPresetId[preset.id] ??
            PitchMaqamAnalyzer.decodeWavTo16kHzMono(
              customWav,
              maxSeconds: 600,
            );
        if (pcm != null && pcm.isNotEmpty) {
          _startingPlayback = true;
          _playingPlaybackPcm16k = pcm;
          _playbackAsrCursorSample = 0;
          _asrConsumedCompactLen = 0;
          _lastAsrAnchorWordIdx = 0;
          _voiceWordProgress = 0.0;
          _lastAsrMatchAt = null;
          _lastPlaybackBridgeTickAt = null;
          _lastAiDetectQuery = '';
          _aiDetectedLock = !_autoAyahDetectEnabled;
          _liveAsrSnippet = null;
          AppState.instance.onPracticeStudioAsrReset?.call();
          AppState.instance.onPracticeStudioAsrTranscript =
              _onStudioAsrTranscript;
          AppState.instance.onPracticeStudioAsrResult = _onStudioAsrResult;
          AppState.instance.isPracticeStudioAsrListening = true;
          _studioTokenProcessor.reset();
          _sequencerExpectingNewSegment = true;
          _sequencerLastAsrText = '';
          if (!_autoAyahDetectEnabled || _aiDetectedLock) {
            _configureStudioSequencer(
              _ayahStripSurah,
              _ayahStripStartAyah,
              forceClear: true,
            );
            await _startPrayerEngineTracking(
              _ayahStripSurah,
              _ayahStripStartAyah,
            );
          }
          unawaited(AppState.instance.onPracticeStudioEnsureAiReady
              ?.call(context)
              .then((ok) {
            if (ok &&
                mounted &&
                MaqamToneSynthesizer.instance.isPlaying &&
                (!_autoAyahDetectEnabled || _aiDetectedLock)) {
              unawaited(_startPrayerEngineTracking(
                _ayahStripSurah,
                _ayahStripStartAyah,
              ));
            }
          }));
        }
        try {
          await synth.playWavBytes(
            customWav,
            speed: _playbackSpeed,
            volume: vol,
            onCompleted: onDone,
          );
        } finally {
          _startingPlayback = false;
        }
      } else {
        await synth.playPreset(
          preset,
          tonicHz: analyzer.effectiveGuideTonicHz(_selectedMaqam),
          speed: _playbackSpeed,
          onCompleted: onDone,
        );
      }
    }
    if (mounted) setState(() {});
  }

  Future<void> _playOfflineMaqamClip(
    MaqamReferenceClip clip, {
    required bool loop,
  }) async {
    _cancelTalqinWorkflow();
    await QuranAudioService.instance.stop();
    if (!PitchMaqamAnalyzer.instance.headphoneMode && _micActive) {
      await _stopStudioMic(saveTake: false);
    }
    final synth = MaqamToneSynthesizer.instance;
    if (synth.isPlaying &&
        synth.activeAssetIdNotifier.value == clip.id &&
        synth.activeAssetLoopingNotifier.value == loop) {
      await synth.stop();
      return;
    }
    setState(() {
      _selectedOfflineClip = clip;
      _selectedExtraClip = null;
      _activeRemotePreset = null;
      _useSelectedSurahAudio = false;
      _studioLoopEndAyah = null;
      _selectedMaqam = clip.maqam;
      _hasActiveReference = true;
    });
    if (clip.id == PitchMaqamAnalyzer.defaultStudioClip.id) {
      await _loadAyahStripVerses(surahOverride: 44, startAyahOverride: 16);
    }
    await synth.playAsset(
      clip.assetPath,
      clipId: clip.id,
      speed: _playbackSpeed,
      volume: _muted ? 0.0 : _volume,
      loop: loop,
    );
  }

  Future<void> _playExtraMaqamClip(
    MaqamCatalogItem item, {
    required bool loop,
  }) async {
    _cancelTalqinWorkflow();
    await QuranAudioService.instance.stop();
    if (!PitchMaqamAnalyzer.instance.headphoneMode && _micActive) {
      await _stopStudioMic(saveTake: false);
    }
    final synth = MaqamToneSynthesizer.instance;
    if (synth.isPlaying &&
        synth.activeAssetIdNotifier.value == item.id &&
        synth.activeAssetLoopingNotifier.value == loop) {
      await synth.stop();
      return;
    }
    final pack = MaqamExtraPackService.instance;
    final localPath = await pack.localFilePathFor(item);
    final url = pack.streamUrlFor(item);
    if (localPath == null && url == null) {
      _showToast('Atur URL CDN Anda di Paket Ekstra 478 Klip terlebih dahulu.');
      return;
    }
    setState(() {
      _selectedExtraClip = item;
      _selectedOfflineClip = null;
      _activeRemotePreset = null;
      _useSelectedSurahAudio = false;
      _studioLoopEndAyah = null;
      _selectedMaqam = item.maqam;
      _hasActiveReference = true;
    });
    await synth.playFileOrUrl(
      localPath ?? url!,
      clipId: item.id,
      isLocalFile: localPath != null,
      speed: _playbackSpeed,
      volume: _muted ? 0.0 : _volume,
      loop: loop,
    );
  }

  Future<void> _playQariExample(
    MaqamQariClip clip, {
    required bool abLoop,
  }) async {
    await _selectSurahAyahReference(
      surah: clip.surah,
      ayah: clip.startAyah,
      qari: QariCatalog.byId(clip.qariId),
      loopEndAyah: abLoop && clip.endAyah >= clip.startAyah
          ? clip.endAyah
          : null,
      autoPlay: true,
    );
  }

  void _toggleMetronome() {
    if (_metronomeOn) {
      _metronomeTimer?.cancel();
      _metronomeTimer = null;
      setState(() {
        _metronomeOn = false;
        _metronomeBeat = 0;
      });
      return;
    }
    setState(() {
      _metronomeOn = true;
      _metronomeBeat = 0;
    });
    unawaited(MaqamToneSynthesizer.instance.playMetronomeClick(accent: true));
    final intervalMs = (60000 / _metronomeBpm.clamp(40, 160)).round();
    _metronomeTimer?.cancel();
    _metronomeTimer = Timer.periodic(Duration(milliseconds: intervalMs), (_) {
      if (!mounted || !_metronomeOn) return;
      final nextBeat = (_metronomeBeat + 1) % 4;
      setState(() => _metronomeBeat = nextBeat);
      unawaited(
        MaqamToneSynthesizer.instance.playMetronomeClick(accent: nextBeat == 0),
      );
    });
  }

  void _updateMetronomeBpm(int nextBpm) {
    final clamped = nextBpm.clamp(40, 160);
    setState(() => _metronomeBpm = clamped);
    if (_metronomeOn) {
      _metronomeTimer?.cancel();
      final intervalMs = (60000 / clamped).round();
      _metronomeTimer = Timer.periodic(Duration(milliseconds: intervalMs), (_) {
        if (!mounted || !_metronomeOn) return;
        final nextBeat = (_metronomeBeat + 1) % 4;
        setState(() => _metronomeBeat = nextBeat);
        unawaited(
          MaqamToneSynthesizer.instance
              .playMetronomeClick(accent: nextBeat == 0),
        );
      });
    }
  }

  Future<NaghamTakeRecord?> _saveActiveTakeToHistory({bool silent = false}) async {
    final analyzer = PitchMaqamAnalyzer.instance;
    final preset = _currentPreset;
    final result = analyzer.analyzeAgainst(_selectedMaqam, preset: preset);
    if (result.userCurve.length < 4 && !analyzer.hasRecordedTakeAudio) {
      if (!silent && mounted) {
        _showToast(_isId
            ? 'Belum ada suara terekam untuk disimpan.'
            : 'No vocal recording captured yet.');
      }
      return null;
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
    if (saved != null && mounted && !silent) {
      _showToast(_isId
          ? 'Take tersimpan (Skor ${(saved.overallScorePct / 10.0).toStringAsFixed(1)}/10)!'
          : 'Take saved (Score ${(saved.overallScorePct / 10.0).toStringAsFixed(1)}/10)!');
    }
    return saved;
  }

  Future<void> _replayActiveOrTakeAudio({NaghamTakeRecord? take}) async {
    final analyzer = PitchMaqamAnalyzer.instance;
    final synth = MaqamToneSynthesizer.instance;
    if (synth.isPlaying) {
      await synth.stop();
      return;
    }
    await QuranAudioService.instance.stop();

    if (take != null) {
      final wav = await analyzer.loadTakeWavBytes(take);
      if (wav != null) {
        await synth.playWavBytes(
          wav,
          speed: _playbackSpeed,
          volume: _muted ? 0.0 : _volume,
        );
        return;
      }
      if (take.curveSemitones.length >= 3) {
        await synth.playCurve(
          curveSemitones: take.curveSemitones,
          tonicHz: take.tonicHz,
          durationSeconds: take.durationSec.clamp(1.8, 8.0),
          speed: _playbackSpeed,
        );
        return;
      }
    }

    final pcm16 = analyzer.exportRecordedPcm16();
    if (pcm16 != null) {
      final wav = MaqamToneSynthesizer.encodeWavMono16(
        pcm16,
        sampleRate: PitchMaqamAnalyzer.sampleRate,
      );
      await synth.playWavBytes(
        wav,
        speed: _playbackSpeed,
        volume: _muted ? 0.0 : _volume,
      );
      return;
    }

    final result = analyzer.analyzeAgainst(_selectedMaqam, preset: _currentPreset);
    if (result.userCurve.length >= 3) {
      await synth.playCurve(
        curveSemitones: result.userCurve,
        tonicHz: analyzer.userTonicHz,
        durationSeconds: (result.userCurve.length * 0.045).clamp(1.8, 6.5),
        speed: _playbackSpeed,
      );
    }
  }

  Future<void> _shareHistoryTake(NaghamTakeRecord take) async {
    final text =
        'MI-QRO PitchLab PRO • Maqam ${PitchMaqamAnalyzer.maqamName(take.maqam)} — ${take.presetTitle}\n'
        'Skor: ${(take.overallScorePct / 10.0).toStringAsFixed(1)}/10 (${take.overallScorePct}%)';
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
      _showToast(hz != null
          ? 'Qarar tersimpan: ${hz.round()} Hz (${StudioPalette.hzToNoteLabel(hz)})'
          : 'Suara belum terdeteksi — dekatkan ke mikrofon.');
      return;
    }
    if (wizardStep == 2) {
      final low = analyzer.finishCalibrationSample(quantile: 0.15);
      if (!mounted) return;
      setState(() => _calibrationProgress = 0.0);
      if (low == null) {
        _showToast('Nada rendah belum terdeteksi — ulangi Tahap 2.');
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
        _showToast('Nada tinggi belum terdeteksi — ulangi Tahap 3.');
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
        _manualMinHz = low;
        _manualMaxHz = top;
      });
      _showToast(
        'Rentang Vokal: ${low.round()} Hz (${StudioPalette.hzToNoteLabel(low)}) – ${top.round()} Hz (${StudioPalette.hzToNoteLabel(top)})',
      );
    }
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
      _talqinProgress = 0.0;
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
      setState(() => _talqinProgress = p);
      if (p >= 1.0) {
        t.cancel();
        unawaited(_finishTeacherReferenceCapture());
      }
    });
  }

  Future<void> _finishTeacherReferenceCapture() async {
    _talqinCaptureWindowTimer?.cancel();
    _capturingTeacherRef = false;
    if (_micActive) {
      await _stopStudioMic(saveTake: false);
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
        title: 'Audio Guru (${PitchMaqamAnalyzer.maqamName(_selectedMaqam)})',
        backingWavBytes: wavBytes,
      );
    }
    custom ??= analyzer.buildCustomPresetFromSession(
      maqam: _selectedMaqam,
      level: _selectedLevel,
    );
    if (!mounted) return;
    if (custom == null) {
      setState(() => _talqinProgress = 0.0);
      _showToast('Suara belum cukup panjang — rekam 2–8 detik.');
      return;
    }
    analyzer.reset();
    setState(() {
      _talqinProgress = 0.0;
      _activeRemotePreset = custom;
      _selectedOfflineClip = null;
      _selectedExtraClip = null;
      _useSelectedSurahAudio = false;
      _studioLoopEndAyah = null;
      _hasActiveReference = true;
      _activeTab = PracticeStudioTab.studio;
    });
    _showToast('Audio & kurva guru berhasil dimuat ke Studio!');
  }

  Future<void> _playDegreeTap(TilawahMaqam maqam, int degreeIdx) async {
    _cancelTalqinWorkflow();
    await QuranAudioService.instance.stop();
    if (!PitchMaqamAnalyzer.instance.headphoneMode && _micActive) {
      await _stopStudioMic(saveTake: false);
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

  void _showToast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        backgroundColor: StudioPalette.surfaceElevated,
        content: Text(
          msg,
          style: const TextStyle(
            fontFamily: 'cairo',
            color: StudioPalette.textPrimary,
          ),
        ),
        duration: const Duration(seconds: 3),
      ),
    );
  }

  String _formatMmSs(Duration d) {
    final total = d.inSeconds.clamp(0, 3599);
    final m = total ~/ 60;
    final s = (total % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  String _formatSpeed(double spd) =>
      spd == spd.roundToDouble() ? '${spd.toStringAsFixed(0)}.0x' : '${spd}x';

  @override
  Widget build(BuildContext context) {
    final analyzer = PitchMaqamAnalyzer.instance;
    final synth = MaqamToneSynthesizer.instance;

    return Theme(
      data: ThemeData.light(useMaterial3: true).copyWith(
        scaffoldBackgroundColor: StudioPalette.bgDeep,
        colorScheme: const ColorScheme.light(
          primary: StudioPalette.proBlue,
          secondary: StudioPalette.violet,
          surface: StudioPalette.surface,
        ),
      ),
      child: Scaffold(
        backgroundColor: StudioPalette.bgDeep,
        body: SafeArea(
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
              analyzer.liveLevelDbNotifier,
              synth.isPlayingNotifier,
              synth.playbackProgressNotifier,
              synth.activeAssetIdNotifier,
              synth.activeAssetLoopingNotifier,
              synth.playbackPositionNotifier,
              synth.playbackDurationNotifier,
              synth.loopStartFracNotifier,
              synth.loopEndFracNotifier,
              QuranAudioService.instance.isPlayingNotifier,
              QuranAudioService.instance.audioEventRevisionNotifier,
              QuranAudioService.instance.loopConfigNotifier,
              AppState.instance.isRecordingNotifier,
            ]),
            builder: (context, _) {
              return LayoutBuilder(
                builder: (context, constraints) {
                  final bool isDesktop = constraints.maxWidth >= 760;
                  if (isDesktop) {
                    return _buildDesktopScaffold(constraints.maxWidth);
                  }
                  return _buildMobileScaffold(constraints.maxWidth);
                },
              );
            },
          ),
        ),
      ),
    );
  }

  // ===========================================================================
  // DESKTOP / WEB DAW WORKSTATION LAYOUT (>= 760px)
  // ===========================================================================

  Widget _buildDesktopScaffold(double width) {
    return Column(
      children: [
        _buildDesktopTopBar(),
        _buildDesktopToolbar(width),
        if (_capturingTeacherRef) _buildTeacherCaptureBanner(),
        Expanded(
          child: Row(
            children: [
              _buildDesktopSidebar(),
              Expanded(
                child: Container(
                  color: StudioPalette.bgDeep,
                  child: _buildActiveTabBody(isDesktop: true),
                ),
              ),
            ],
          ),
        ),
        _buildDesktopFooter(width),
      ],
    );
  }

  Widget _buildDesktopTopBar() {
    return Container(
      height: 56,
      padding: const EdgeInsets.symmetric(horizontal: 14),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF0EA5E9), Color(0xFF4F46E5), Color(0xFF7C3AED)],
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
        ),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF4F46E5).withValues(alpha: 0.24),
            blurRadius: 12,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Row(
        children: [
          IconButton(
            tooltip: _isId ? 'Kembali' : 'Back',
            onPressed: () => Navigator.of(context).maybePop(),
            icon: const Icon(Icons.arrow_back_ios_new_rounded,
                size: 17, color: Colors.white),
          ),
          Container(
            padding: const EdgeInsets.all(2),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.22),
              borderRadius: BorderRadius.circular(10),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: Image.asset(
                'assets/icon/app_icon.png',
                width: 28,
                height: 28,
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => Container(
                  width: 28,
                  height: 28,
                  color: Colors.white,
                  child: const Icon(Icons.graphic_eq_rounded,
                      size: 17, color: Color(0xFF4F46E5)),
                ),
              ),
            ),
          ),
          const SizedBox(width: 9),
          const Text(
            'MI-QRO PITCHLAB',
            style: TextStyle(
              fontFamily: 'cairo',
              fontSize: 14,
              fontWeight: FontWeight.w900,
              letterSpacing: 0.7,
              color: Colors.white,
            ),
          ),
          const SizedBox(width: 7),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [Color(0xFFFBBF24), Color(0xFFF59E0B)],
              ),
              borderRadius: BorderRadius.circular(8),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.16),
                  blurRadius: 4,
                  offset: const Offset(0, 1),
                ),
              ],
            ),
            child: const Text(
              'PRO',
              style: TextStyle(
                fontFamily: 'cairo',
                fontSize: 9.5,
                fontWeight: FontWeight.w900,
                color: Color(0xFF1E1B4B),
                letterSpacing: 0.6,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Center(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _desktopNavTab(
                      PracticeStudioTab.studio,
                      Icons.tune_rounded,
                      'Studio',
                    ),
                    _desktopNavTab(
                      PracticeStudioTab.svrc,
                      Icons.auto_awesome_rounded,
                      'SVRC',
                    ),
                    _desktopNavTab(
                      PracticeStudioTab.analyze,
                      Icons.bar_chart_rounded,
                      'Analyze',
                    ),
                    _desktopNavTab(
                      PracticeStudioTab.library,
                      Icons.library_music_rounded,
                      'Library',
                    ),
                    _desktopNavTab(
                      PracticeStudioTab.history,
                      Icons.history_rounded,
                      'History',
                    ),
                    const SizedBox(width: 6),
                    InkWell(
                      borderRadius: BorderRadius.circular(10),
                      onTap: () {
                        final wav = PitchMaqamAnalyzer.instance
                            .referenceWavFor(_currentPreset.customWavKey);
                        unawaited(
                          MurottalVideoStudioScreen.show(
                            context,
                            initialSurah: _ayahStripSurah,
                            initialAyah: _ayahStripStartAyah,
                            initialStudioWav: wav,
                            initialStudioTitle: _currentPreset.title(_isId),
                          ),
                        );
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 9, vertical: 6),
                        decoration: BoxDecoration(
                          color: const Color(0xFFEC4899).withValues(alpha: 0.18),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: const Color(0xFFEC4899).withValues(alpha: 0.6),
                          ),
                        ),
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.movie_creation_rounded,
                                size: 14, color: Color(0xFFF472B6)),
                            SizedBox(width: 4),
                            Text(
                              'Video 9:16',
                              style: TextStyle(
                                fontFamily: 'cairo',
                                fontSize: 11,
                                fontWeight: FontWeight.w800,
                                color: Color(0xFFF472B6),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    if (_currentPreset.customWavKey != null &&
                        supportsWebYouTubeCapture) ...[
                      const SizedBox(width: 6),
                      InkWell(
                        borderRadius: BorderRadius.circular(10),
                        onTap: () {
                          final wav = PitchMaqamAnalyzer.instance
                              .referenceWavFor(_currentPreset.customWavKey);
                          if (wav == null || wav.isEmpty) return;
                          final safe = _currentPreset
                              .title(_isId)
                              .replaceAll(RegExp(r'[^A-Za-z0-9_\-.]'), '_');
                          downloadAudioBytesInBrowser(wav, '$safe.wav');
                          _showToast(_isId
                              ? 'Mengunduh "$safe.wav"...'
                              : 'Downloading "$safe.wav"...');
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 9, vertical: 6),
                          decoration: BoxDecoration(
                            color: StudioPalette.cyan.withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: StudioPalette.cyan.withValues(alpha: 0.55),
                            ),
                          ),
                          child: const Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.download_rounded,
                                  size: 14, color: StudioPalette.cyan),
                              SizedBox(width: 4),
                              Text(
                                'WAV',
                                style: TextStyle(
                                  fontFamily: 'cairo',
                                  fontSize: 11,
                                  fontWeight: FontWeight.w800,
                                  color: StudioPalette.cyan,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          TextButton.icon(
            style: TextButton.styleFrom(
              foregroundColor: Colors.white,
              backgroundColor: Colors.white.withValues(alpha: 0.16),
              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            onPressed: () => unawaited(_openToolsModal(initialToolTab: 3)),
            icon: const Icon(Icons.settings_rounded, size: 17),
            label: const Text(
              'Settings',
              style: TextStyle(
                fontFamily: 'cairo',
                fontSize: 12,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _desktopNavTab(PracticeStudioTab tab, IconData icon, String label) {
    final active = _activeTab == tab;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 3),
      child: InkWell(
        onTap: () => setState(() => _activeTab = tab),
        borderRadius: BorderRadius.circular(18),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 7),
          decoration: BoxDecoration(
            color: active
                ? Colors.white
                : Colors.white.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: active
                  ? Colors.white
                  : Colors.white.withValues(alpha: 0.22),
            ),
            boxShadow: active
                ? [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.14),
                      blurRadius: 6,
                      offset: const Offset(0, 2),
                    ),
                  ]
                : null,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                icon,
                size: 16,
                color: active ? _tabAccentStart(tab) : Colors.white,
              ),
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(
                  fontFamily: 'cairo',
                  fontSize: 12,
                  fontWeight: active ? FontWeight.w900 : FontWeight.w700,
                  color: active ? const Color(0xFF1E1B4B) : Colors.white,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildDesktopToolbar(double width) {
    final analyzer = PitchMaqamAnalyzer.instance;
    final bool liveMic = _isAnyMicCapturing;
    return Container(
      height: 46,
      padding: const EdgeInsets.symmetric(horizontal: 14),
      decoration: const BoxDecoration(
        color: StudioPalette.bgDeep,
        border: Border(bottom: BorderSide(color: StudioPalette.border)),
      ),
      child: Row(
        children: [
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _dawPillButton(
                    icon: Icons.mic_rounded,
                    iconColor: liveMic ? StudioPalette.recordRed : StudioPalette.sky,
                    label: liveMic
                        ? 'Input: LIVE 16kHz'
                        : 'Input: Mic 16kHz (${PitchMaqamAnalyzer.maqamName(_selectedMaqam)})',
                    onTap: _toggleRecordTake,
                  ),
                  const SizedBox(width: 8),
                  _dawPillButton(
                    icon: Icons.music_note_rounded,
                    iconColor: StudioPalette.sky,
                    label: 'Choose Reference Audio',
                    onTap: () => unawaited(_openChooseReferenceSheet()),
                  ),
                  const SizedBox(width: 8),
                  _dawPillButton(
                    icon: Icons.upload_rounded,
                    iconColor: StudioPalette.textPrimary,
                    label: 'Upload Custom Audio',
                    onTap: () => unawaited(_openUploadCustomAudioDialog()),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 8),
          if (width >= 920) ...[
            _statusTag(
              Icons.local_fire_department_rounded,
              StudioPalette.gold,
              '${analyzer.streakDays} Day Streak',
            ),
            const SizedBox(width: 8),
            InkWell(
              onTap: () => unawaited(_openToolsModal(initialToolTab: 2)),
              borderRadius: BorderRadius.circular(8),
              child: _statusTag(
                Icons.graphic_eq_rounded,
                StudioPalette.cyan,
                'Qarar ${analyzer.effectiveGuideTonicHz(_selectedMaqam).round()} Hz',
              ),
            ),
            const SizedBox(width: 8),
          ],
          _dawPillButton(
            icon: Icons.help_outline_rounded,
            iconColor: StudioPalette.textSecondary,
            label: 'Help',
            onTap: () => unawaited(_openHelpDialog()),
          ),
        ],
      ),
    );
  }

  Widget _buildDesktopSidebar() {
    final analyzer = PitchMaqamAnalyzer.instance;
    final takes = analyzer.practiceHistory;
    return Container(
      width: 236,
      decoration: const BoxDecoration(
        color: StudioPalette.surface,
        border: Border(right: BorderSide(color: StudioPalette.border)),
      ),
      child: Column(
        children: [
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
              children: [
                Row(
                  children: [
                    const Text(
                      'SESSION TAKES',
                      style: TextStyle(
                        fontFamily: 'cairo',
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.9,
                        color: StudioPalette.textMuted,
                      ),
                    ),
                    const Spacer(),
                    InkWell(
                      borderRadius: BorderRadius.circular(6),
                      onTap: () {
                        PitchMaqamAnalyzer.instance.reset();
                        setState(() => _sessionStatusText = null);
                      },
                      child: const Padding(
                        padding: EdgeInsets.all(3),
                        child: Icon(Icons.add_rounded,
                            size: 16, color: StudioPalette.textSecondary),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                _sidebarSessionTile(
                  active: _inspectedTake == null,
                  title: _micActive ? 'Recording Live Take…' : 'Session Take',
                  subtitle: analyzer.samples.isEmpty
                      ? 'Ready to capture'
                      : '${analyzer.samples.length} pitch frames',
                  trailing: _micActive
                      ? _formatMmSs(Duration(seconds: _recSeconds))
                      : null,
                  onTap: () => setState(() {
                    _inspectedTake = null;
                    _activeTab = PracticeStudioTab.studio;
                  }),
                ),
                for (final take in takes.take(4))
                  _sidebarSessionTile(
                    active: _inspectedTake?.id == take.id,
                    title: PitchMaqamAnalyzer.maqamName(take.maqam),
                    subtitle: '${take.durationSec.toStringAsFixed(1)}s',
                    trailing: '${(take.overallScorePct / 10.0).toStringAsFixed(1)}',
                    onTap: () => setState(() {
                      _inspectedTake = take;
                      _selectedMaqam = take.maqam;
                      _activeTab = PracticeStudioTab.analyze;
                    }),
                  ),
                const SizedBox(height: 14),
                const Text(
                  'REFERENCES',
                  style: TextStyle(
                    fontFamily: 'cairo',
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.9,
                    color: StudioPalette.textMuted,
                  ),
                ),
                const SizedBox(height: 6),
                _sidebarActionRow(
                  icon: Icons.library_music_rounded,
                  label: 'Reference library',
                  onTap: () =>
                      setState(() => _activeTab = PracticeStudioTab.library),
                ),
                _sidebarActionRow(
                  icon: Icons.add_rounded,
                  label: 'Add Custom Audio',
                  onTap: () => unawaited(_openUploadCustomAudioDialog()),
                ),
                const SizedBox(height: 10),
                const Text(
                  'MAQAM SCALE',
                  style: TextStyle(
                    fontFamily: 'cairo',
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.9,
                    color: StudioPalette.textMuted,
                  ),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 5,
                  runSpacing: 5,
                  children: [
                    for (final m in TilawahMaqam.values)
                      InkWell(
                        borderRadius: BorderRadius.circular(6),
                        onTap: () {
                          unawaited(QuranAudioService.instance.stop());
                          setState(() {
                            _selectedMaqam = m;
                            _expandedLibraryMaqam = m;
                            _activeRemotePreset = null;
                            _selectedOfflineClip = null;
                            _selectedExtraClip = null;
                            _useSelectedSurahAudio = false;
                            _studioLoopEndAyah = null;
                            _hasActiveReference = true;
                          });
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 4),
                          decoration: BoxDecoration(
                            color: _selectedMaqam == m
                                ? StudioPalette.cyan.withValues(alpha: 0.16)
                                : StudioPalette.surface,
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(
                              color: _selectedMaqam == m
                                  ? StudioPalette.cyan
                                  : StudioPalette.border,
                            ),
                          ),
                          child: Text(
                            PitchMaqamAnalyzer.maqamName(m),
                            style: TextStyle(
                              fontFamily: 'cairo',
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                              color: _selectedMaqam == m
                                  ? StudioPalette.cyan
                                  : StudioPalette.textSecondary,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
          // Pinned Metronome & Pitch Tuner card (bottom-left matching mockup)
          Container(
            margin: const EdgeInsets.fromLTRB(10, 4, 10, 10),
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: StudioPalette.surface,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: StudioPalette.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    const Icon(Icons.timer_outlined,
                        size: 14, color: StudioPalette.sky),
                    const SizedBox(width: 6),
                    const Expanded(
                      child: Text(
                        'Metronome',
                        style: TextStyle(
                          fontFamily: 'cairo',
                          fontSize: 11.5,
                          fontWeight: FontWeight.w800,
                          color: StudioPalette.textPrimary,
                        ),
                      ),
                    ),
                    Text(
                      '$_metronomeBpm BPM',
                      style: const TextStyle(
                        fontFamily: 'cairo',
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        color: StudioPalette.cyan,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                const Text(
                  'Metronome & Pitch Tuner',
                  style: TextStyle(
                    fontFamily: 'cairo',
                    fontSize: 10,
                    color: StudioPalette.textMuted,
                  ),
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    for (int b = 0; b < 4; b++)
                      Container(
                        width: 7,
                        height: 7,
                        margin: const EdgeInsets.only(right: 5),
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: _metronomeOn && _metronomeBeat == b
                              ? (b == 0
                                  ? StudioPalette.gold
                                  : StudioPalette.cyan)
                              : StudioPalette.border,
                        ),
                      ),
                    const Spacer(),
                    _miniStepBtn(
                      '-',
                      () => _updateMetronomeBpm(_metronomeBpm - 4),
                    ),
                    const SizedBox(width: 4),
                    _miniStepBtn(
                      '+',
                      () => _updateMetronomeBpm(_metronomeBpm + 4),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: _sidebarMiniIconBtn(
                        icon: Icons.av_timer_rounded,
                        active: _metronomeOn,
                        tooltip: 'Toggle Metronome',
                        onTap: _toggleMetronome,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: _sidebarMiniIconBtn(
                        icon: Icons.graphic_eq_rounded,
                        active: false,
                        tooltip: 'Open Pitch Tuner',
                        onTap: () => unawaited(_openToolsModal(initialToolTab: 0)),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDesktopFooter(double width) {
    final synth = MaqamToneSynthesizer.instance;
    final bool isListening = _isAnyReferencePlaying;
    final bool compactFooter = width < 960;

    return Container(
      height: 82,
      padding: const EdgeInsets.symmetric(horizontal: 14),
      decoration: BoxDecoration(
        color: StudioPalette.surface,
        border: const Border(top: BorderSide(color: StudioPalette.border)),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF0F172A).withValues(alpha: 0.05),
            blurRadius: 10,
            offset: const Offset(0, -3),
          ),
        ],
      ),
      child: Row(
        children: [
          // Left: TOOLS & FX 2x2 grid
          SizedBox(
            width: compactFooter ? 198 : 232,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'TOOLS & FX',
                  style: TextStyle(
                    fontFamily: 'cairo',
                    fontSize: 9.5,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.8,
                    color: StudioPalette.textMuted,
                  ),
                ),
                const SizedBox(height: 5),
                Row(
                  children: [
                    Expanded(
                      child: _fxToggleChip(
                        icon: Icons.auto_fix_high_rounded,
                        label: 'Talqin Auto',
                        active: _talqinAutoHandover,
                        onTap: () => setState(
                            () => _talqinAutoHandover = !_talqinAutoHandover),
                      ),
                    ),
                    const SizedBox(width: 5),
                    Expanded(
                      child: _fxToggleChip(
                        icon: Icons.track_changes_rounded,
                        label: 'Tuner',
                        active: false,
                        onTap: () =>
                            unawaited(_openToolsModal(initialToolTab: 0)),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    Expanded(
                      child: _fxToggleChip(
                        icon: Icons.av_timer_rounded,
                        label: 'Metronome',
                        active: _metronomeOn,
                        onTap: _toggleMetronome,
                      ),
                    ),
                    const SizedBox(width: 5),
                    Expanded(
                      child: _fxToggleChip(
                        icon: Icons.headphones_rounded,
                        label: 'Monitoring',
                        active: PitchMaqamAnalyzer.instance.headphoneMode,
                        onTap: () => unawaited(
                          PitchMaqamAnalyzer.instance.setHeadphoneMode(
                            !PitchMaqamAnalyzer.instance.headphoneMode,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),

          const Spacer(),

          // Center: LISTEN / PLAY + crimson RECORD TAKE + TOOLS & FX
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _transportRoundButton(
                icon: isListening
                    ? Icons.pause_rounded
                    : Icons.play_arrow_rounded,
                label: 'LISTEN / PLAY',
                active: isListening,
                onTap: () => unawaited(_toggleListenReference()),
              ),
              const SizedBox(width: 18),
              _recordHeroButton(isCompact: false),
              const SizedBox(width: 12),
              InkWell(
                onTap: () => unawaited(_togglePracticeRun()),
                borderRadius: BorderRadius.circular(18),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: _practiceRunMode && _micActive
                        ? StudioPalette.gold.withValues(alpha: 0.2)
                        : StudioPalette.surface,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(
                      color: _practiceRunMode && _micActive
                          ? StudioPalette.gold
                          : StudioPalette.border,
                    ),
                  ),
                  child: Text(
                    'Practice run',
                    style: TextStyle(
                      fontFamily: 'cairo',
                      fontSize: 10.2,
                      fontWeight: FontWeight.w800,
                      color: _practiceRunMode && _micActive
                          ? StudioPalette.goldGlow
                          : StudioPalette.textSecondary,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 14),
              _transportRoundButton(
                icon: Icons.graphic_eq_rounded,
                label: 'TOOLS & FX',
                iconColor: StudioPalette.sky,
                active: false,
                onTap: () => unawaited(_openToolsModal(initialToolTab: 1)),
              ),
            ],
          ),

          const Spacer(),

          // Right: Live LED VU meter + Volume + Loop + Speed selector
          SizedBox(
            width: compactFooter ? 200 : 250,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                SizedBox(
                  width: compactFooter ? 170 : 206,
                  height: 26,
                  child: CustomPaint(
                    painter: DawVuMeterPainter(
                      levelDb: _liveLevelCacheDb,
                      peakHoldDb: _peakHoldDb,
                      showScale: true,
                    ),
                  ),
                ),
                const SizedBox(height: 5),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    InkWell(
                      onTap: () {
                        setState(() => _muted = !_muted);
                        unawaited(
                          synth.setVolume(_muted ? 0.0 : _volume),
                        );
                      },
                      child: Icon(
                        _muted
                            ? Icons.volume_off_rounded
                            : Icons.volume_up_rounded,
                        size: 16,
                        color: StudioPalette.textSecondary,
                      ),
                    ),
                    SizedBox(
                      width: compactFooter ? 68 : 94,
                      height: 20,
                      child: SliderTheme(
                        data: SliderTheme.of(context).copyWith(
                          trackHeight: 2.5,
                          thumbShape: const RoundSliderThumbShape(
                              enabledThumbRadius: 5),
                          overlayShape:
                              const RoundSliderOverlayShape(overlayRadius: 10),
                        ),
                        child: Slider(
                          value: _muted ? 0.0 : _volume,
                          activeColor: StudioPalette.sky,
                          inactiveColor: StudioPalette.border,
                          onChanged: (v) {
                            setState(() {
                              _volume = v;
                              _muted = v <= 0.01;
                            });
                            unawaited(synth.setVolume(v));
                          },
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    InkWell(
                      onTap: () => setState(() => _loopClip = !_loopClip),
                      borderRadius: BorderRadius.circular(5),
                      child: Padding(
                        padding: const EdgeInsets.all(3),
                        child: Icon(
                          Icons.repeat_rounded,
                          size: 15,
                          color: _loopClip
                              ? StudioPalette.cyan
                              : StudioPalette.textMuted,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    _speedMenuChip(),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ===========================================================================
  // MOBILE DAW INTERFACE (< 760px)
  // ===========================================================================

  Widget _buildMobileScaffold(double width) {
    return Column(
      children: [
        _buildMobileTopBar(),
        _buildMobileTabBar(),
        if (_capturingTeacherRef) _buildTeacherCaptureBanner(),
        Expanded(
          child: _buildActiveTabBody(isDesktop: false),
        ),
        if (_activeTab == PracticeStudioTab.studio) _buildMobileTransportDock(),
      ],
    );
  }

  Color _tabAccentStart(PracticeStudioTab tab) {
    switch (tab) {
      case PracticeStudioTab.studio:
        return const Color(0xFF0EA5E9);
      case PracticeStudioTab.svrc:
        return const Color(0xFF8B5CF6);
      case PracticeStudioTab.analyze:
        return const Color(0xFF10B981);
      case PracticeStudioTab.library:
        return const Color(0xFFF59E0B);
      case PracticeStudioTab.history:
        return const Color(0xFFEC4899);
    }
  }

  Color _tabAccentEnd(PracticeStudioTab tab) {
    switch (tab) {
      case PracticeStudioTab.studio:
        return const Color(0xFF2563EB);
      case PracticeStudioTab.svrc:
        return const Color(0xFF6D28D9);
      case PracticeStudioTab.analyze:
        return const Color(0xFF0D9488);
      case PracticeStudioTab.library:
        return const Color(0xFFEA580C);
      case PracticeStudioTab.history:
        return const Color(0xFFE11D48);
    }
  }

  Widget _buildMobileTopBar() {
    return Container(
      height: 54,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF0EA5E9), Color(0xFF4F46E5), Color(0xFF7C3AED)],
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
        ),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF4F46E5).withValues(alpha: 0.24),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Row(
        children: [
          IconButton(
            visualDensity: VisualDensity.compact,
            constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
            padding: EdgeInsets.zero,
            tooltip: _isId ? 'Kembali' : 'Back',
            onPressed: () => Navigator.of(context).maybePop(),
            icon: const Icon(Icons.arrow_back_ios_new_rounded,
                size: 17, color: Colors.white),
          ),
          Expanded(
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Container(
                  padding: const EdgeInsets.all(2),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.24),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: Image.asset(
                      'assets/icon/app_icon.png',
                      width: 24,
                      height: 24,
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) => const Icon(
                          Icons.graphic_eq_rounded,
                          size: 16,
                          color: Colors.white),
                    ),
                  ),
                ),
                const SizedBox(width: 7),
                const Flexible(
                  child: Text(
                    'MI-QRO PitchLab',
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: 'cairo',
                      fontSize: 14,
                      fontWeight: FontWeight.w900,
                      color: Colors.white,
                    ),
                  ),
                ),
                const SizedBox(width: 5),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [Color(0xFFFBBF24), Color(0xFFF59E0B)],
                    ),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: const Text(
                    'PRO',
                    style: TextStyle(
                      fontFamily: 'cairo',
                      fontSize: 8.5,
                      fontWeight: FontWeight.w900,
                      color: Color(0xFF1E1B4B),
                    ),
                  ),
                ),
              ],
            ),
          ),
          _mobileHeaderAction(
            tooltip: _isId
                ? 'Unduh Audio Ekstrak (.WAV)'
                : 'Download Extracted Audio (.WAV)',
            icon: Icons.download_rounded,
            onPressed: () {
              final wav = PitchMaqamAnalyzer.instance
                  .referenceWavFor(_currentPreset.customWavKey);
              if (wav == null || wav.isEmpty) {
                _showToast(_isId
                    ? 'Belum ada audio ekstrak/impor aktif untuk diunduh.'
                    : 'No extracted/imported audio loaded yet.');
                return;
              }
              final safe = _currentPreset
                  .title(_isId)
                  .replaceAll(RegExp(r'[^A-Za-z0-9_\-.]'), '_');
              final ok = downloadAudioBytesInBrowser(wav, '$safe.wav');
              _showToast(ok
                  ? (_isId
                      ? 'Mengunduh "$safe.wav"...'
                      : 'Downloading "$safe.wav"...')
                  : (_isId
                      ? 'Unduh langsung hanya tersedia di versi Web.'
                      : 'Direct download is available on Web.'));
            },
          ),
          const SizedBox(width: 4),
          _mobileHeaderAction(
            tooltip: _isId ? 'Panduan' : 'Help',
            icon: Icons.help_outline_rounded,
            onPressed: () => unawaited(_openHelpDialog()),
          ),
          const SizedBox(width: 4),
          _mobileHeaderAction(
            tooltip: 'Settings',
            icon: Icons.tune_rounded,
            onPressed: () => unawaited(_openToolsModal(initialToolTab: 3)),
          ),
        ],
      ),
    );
  }

  Widget _mobileHeaderAction({
    required String tooltip,
    required IconData icon,
    required VoidCallback onPressed,
  }) {
    return Container(
      width: 32,
      height: 32,
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.18),
        borderRadius: BorderRadius.circular(10),
      ),
      child: IconButton(
        visualDensity: VisualDensity.compact,
        constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
        padding: EdgeInsets.zero,
        tooltip: tooltip,
        onPressed: onPressed,
        icon: Icon(icon, size: 17, color: Colors.white),
      ),
    );
  }

  Widget _buildMobileTabBar() {
    return Container(
      padding: const EdgeInsets.fromLTRB(8, 7, 8, 7),
      decoration: BoxDecoration(
        color: Colors.white,
        border: const Border(bottom: BorderSide(color: StudioPalette.border)),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF0F172A).withValues(alpha: 0.04),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Row(
        children: [
          _mobileNavTab(
            PracticeStudioTab.studio,
            Icons.graphic_eq_rounded,
            'Studio',
          ),
          _mobileNavTab(
            PracticeStudioTab.svrc,
            Icons.auto_awesome_rounded,
            'SVRC',
          ),
          _mobileNavTab(
            PracticeStudioTab.analyze,
            Icons.insights_rounded,
            'Analyze',
          ),
          _mobileNavTab(
            PracticeStudioTab.library,
            Icons.library_music_rounded,
            'Library',
          ),
          _mobileNavTab(
            PracticeStudioTab.history,
            Icons.history_rounded,
            'History',
          ),
        ],
      ),
    );
  }

  Widget _mobileNavTab(PracticeStudioTab tab, IconData icon, String label) {
    final active = _activeTab == tab;
    final cStart = _tabAccentStart(tab);
    final cEnd = _tabAccentEnd(tab);
    return Expanded(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 2.5),
        child: InkWell(
          borderRadius: BorderRadius.circular(13),
          onTap: () => setState(() => _activeTab = tab),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 190),
            curve: Curves.easeOutCubic,
            padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 6),
            decoration: BoxDecoration(
              gradient: active
                  ? LinearGradient(
                      colors: [cStart, cEnd],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    )
                  : null,
              color: active ? null : cStart.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(13),
              border: Border.all(
                color: active
                    ? Colors.transparent
                    : cStart.withValues(alpha: 0.18),
              ),
              boxShadow: active
                  ? [
                      BoxShadow(
                        color: cEnd.withValues(alpha: 0.30),
                        blurRadius: 8,
                        offset: const Offset(0, 3),
                      ),
                    ]
                  : null,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  icon,
                  size: 17,
                  color: active ? Colors.white : cStart,
                ),
                const SizedBox(height: 2),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: 'cairo',
                    fontSize: 9.8,
                    fontWeight: active ? FontWeight.w900 : FontWeight.w700,
                    color: active ? Colors.white : StudioPalette.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildMobileTransportDock() {
    final bool isListening = _isAnyReferencePlaying;
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
      decoration: BoxDecoration(
        color: StudioPalette.surface,
        border: const Border(top: BorderSide(color: StudioPalette.border)),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF0F172A).withValues(alpha: 0.06),
            blurRadius: 12,
            offset: const Offset(0, -3),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(
                child: _transportRoundButton(
                  icon: isListening
                      ? Icons.pause_rounded
                      : Icons.play_arrow_rounded,
                  label: 'LISTEN',
                  active: isListening,
                  gradientStart: const Color(0xFF0EA5E9),
                  gradientEnd: const Color(0xFF2563EB),
                  onTap: () => unawaited(_toggleListenReference()),
                ),
              ),
              Expanded(
                child: _recordHeroButton(isCompact: true),
              ),
              Expanded(
                child: _transportRoundButton(
                  icon: Icons.tune_rounded,
                  label: 'TOOLS',
                  active: _metronomeOn,
                  gradientStart: const Color(0xFF8B5CF6),
                  gradientEnd: const Color(0xFF6D28D9),
                  onTap: () => unawaited(_openToolsModal(initialToolTab: 0)),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          InkWell(
            onTap: () => unawaited(_togglePracticeRun()),
            borderRadius: BorderRadius.circular(12),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
              child: Text(
                _practiceRunMode && _micActive
                    ? '● Practice run aktif (tidak disimpan)'
                    : 'Practice run • Feedback live tanpa simpan',
                style: TextStyle(
                  fontFamily: 'cairo',
                  fontSize: 10.2,
                  fontWeight: FontWeight.w700,
                  color: _practiceRunMode && _micActive
                      ? StudioPalette.goldGlow
                      : StudioPalette.textSecondary,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ===========================================================================
  // TAB ROUTER & SHARED STUDIO WORKSPACE
  // ===========================================================================

  static bool _isAyahMarkerToken(String text) =>
      text.startsWith('﴿') && text.endsWith('﴾');

  static int _arabicBaseLetterCount(String text) {
    int count = 0;
    for (final rune in text.runes) {
      if (rune >= 0x0621 && rune <= 0x064A) count++;
    }
    return count < 2 ? 2 : count;
  }

  static String _canonicalPhoneme(String raw) {
    if (raw.isEmpty) return '';
    // First apply recite_quran's official phonetic normalizer if it matches core tokens
    final String ph = rq.PhoneticSearch.normalizeQuery(raw);
    final String src = ph.isNotEmpty ? ph : raw;
    final buf = StringBuffer();
    int prev = -1;
    for (final rune in src.runes) {
      // Strip harakat, tatweel, waqf marks & zero-cost markers (qalqalah, sakt, etc.)
      if ((rune >= 0x064B && rune <= 0x065F) ||
          rune == 0x0670 ||
          (rune >= 0x06D6 && rune <= 0x06ED && rune != 0x06E5 && rune != 0x06E6) ||
          rune == 0x0640 ||
          rune == 0x0686 ||
          rune == 0x0619) {
        continue;
      }
      int mapped = rune;
      if (rune == 0x0621 ||
          rune == 0x0622 ||
          rune == 0x0623 ||
          rune == 0x0625 ||
          rune == 0x0671 ||
          rune == 0x0672 ||
          rune == 0x0673) {
        mapped = 0x0627; // ا
      } else if (rune == 0x0649 || rune == 0x06E6 || rune == 0x0626) {
        mapped = 0x064A; // ي
      } else if (rune == 0x06E5 || rune == 0x0624) {
        mapped = 0x0648; // و
      } else if (rune == 0x06BA) {
        mapped = 0x0646; // ن
      } else if (rune == 0x06FE) {
        mapped = 0x0645; // م
      } else if (rune == 0x0629) {
        mapped = 0x0647; // ه
      } else if (rune < 0x0621 || rune > 0x064A) {
        continue;
      }
      if (mapped != prev) {
        buf.writeCharCode(mapped);
        prev = mapped;
      }
    }
    return buf.toString();
  }

  static int _editDistance(String a, String b) {
    final int m = a.length;
    final int n = b.length;
    if (m == 0) return n;
    if (n == 0) return m;
    var prev = List<int>.generate(n + 1, (j) => j);
    var curr = List<int>.filled(n + 1, 0);
    for (int i = 1; i <= m; i++) {
      curr[0] = i;
      final int ac = a.codeUnitAt(i - 1);
      for (int j = 1; j <= n; j++) {
        final int cost = ac == b.codeUnitAt(j - 1) ? 0 : 1;
        final int del = prev[j] + 1;
        final int ins = curr[j - 1] + 1;
        final int sub = prev[j - 1] + cost;
        curr[j] = del < ins ? (del < sub ? del : sub) : (ins < sub ? ins : sub);
      }
      final tmp = prev;
      prev = curr;
      curr = tmp;
    }
    return prev[n];
  }

  /// Fuzzy phonetic match returning `(startPosInDelta, consumedEndInDelta)` or `null`.
  static ({int start, int end})? _findWordInDelta(
    String target,
    String delta, {
    required int maxStartOffset,
  }) {
    if (target.isEmpty || delta.isEmpty) return null;
    final int tLen = target.length;

    // 1. Fast exact full-word or >=3-char prefix match
    final int exactPos = delta.indexOf(target);
    if (exactPos >= 0 && exactPos <= maxStartOffset) {
      return (start: exactPos, end: exactPos + tLen);
    }
    if (tLen >= 3) {
      final String pref = target.substring(0, math.min(tLen, 3));
      final int prefPos = delta.indexOf(pref);
      if (prefPos >= 0 && prefPos <= maxStartOffset) {
        return (
          start: prefPos,
          end: math.min(delta.length, prefPos + tLen),
        );
      }
    }

    // 2. Bounded edit-distance window for >= 3-char phonetic words (handles minor
    //    hamza/alif/idgham/madd differences between Uthmani & Zipformer ASR)
    if (tLen >= 3 && delta.length >= tLen - 1) {
      final int maxEdits = tLen >= 6 ? 2 : 1;
      final int limitStart = math.min(delta.length - 1, maxStartOffset);
      int bestDist = 999;
      int bestStart = -1;
      int bestEnd = -1;
      for (int s = 0; s <= limitStart; s++) {
        for (int wLen in [tLen, tLen - 1, tLen + 1]) {
          if (wLen < 2 || s + wLen > delta.length) continue;
          final sub = delta.substring(s, s + wLen);
          final d = _editDistance(target, sub);
          if (d <= maxEdits && d < bestDist) {
            bestDist = d;
            bestStart = s;
            bestEnd = s + wLen;
            if (d == 0) break;
          }
        }
        if (bestDist == 0) break;
      }
      if (bestStart >= 0) {
        return (start: bestStart, end: bestEnd);
      }
    }
    return null;
  }

  bool _matchWordsInCurrentStrip(String compact, {bool resetCursor = false}) {
    if (compact.isEmpty || _ayahStripWords.isEmpty) return false;

    // Never rewind consumed cursor blindly when buffer is shorter ONLY after true reset.
    if (resetCursor) {
      _asrConsumedCompactLen = 0;
    } else if (_asrConsumedCompactLen > compact.length) {
      // Underlying recognizer buffer actually reset on a new utterance; keep curIdx!
      _asrConsumedCompactLen = 0;
    }

    String delta = _asrConsumedCompactLen > 0
        ? compact.substring(_asrConsumedCompactLen)
        : compact;
    if (delta.isEmpty) return false;

    int curIdx = resetCursor
        ? 0
        : math.max(
            _lastAsrAnchorWordIdx,
            _voiceWordProgress.floor(),
          ).clamp(0, _ayahStripWords.length - 1);
    bool advanced = false;

    while (delta.isNotEmpty && curIdx < _ayahStripWords.length) {
      if (_isAyahMarkerToken(_ayahStripWords[curIdx].text)) {
        curIdx++;
        continue;
      }
      int matchedIdx = -1;
      int consumedChars = 0;
      int looked = 0;
      for (int probe = curIdx;
          probe < _ayahStripWords.length && looked < 10;
          probe++) {
        if (_isAyahMarkerToken(_ayahStripWords[probe].text)) continue;
        looked++;
        final target = _ayahStripWords[probe].normPh;
        if (target.isEmpty) continue;
        // Require tighter start offset for very short 2-char particles so they don't false-hit ahead
        final int maxOffset = target.length <= 2
            ? (looked <= 2 ? 4 : 2)
            : (looked == 1 ? 8 : 14);
        final hit = _findWordInDelta(
          target,
          delta,
          maxStartOffset: maxOffset,
        );
        if (hit != null) {
          matchedIdx = probe;
          consumedChars = hit.end.clamp(1, delta.length);
          break;
        }
      }

      if (matchedIdx >= 0) {
        curIdx = matchedIdx;
        _lastAsrAnchorWordIdx = curIdx;
        _voiceWordProgress = curIdx.toDouble();
        _lastAsrMatchAt = DateTime.now();
        advanced = true;
        delta = delta.substring(consumedChars);
        _asrConsumedCompactLen = compact.length - delta.length;
        if (curIdx + 1 < _ayahStripWords.length && delta.length >= 2) {
          curIdx++;
        } else {
          break;
        }
      } else {
        break;
      }
    }

    // Check if we need to auto-append subsequent ayahs as recitation progresses
    if (advanced) {
      final int activeWordIdx = _lastAsrAnchorWordIdx.clamp(0, _ayahStripWords.length - 1);
      if (_ayahStripWords[activeWordIdx].ayah >= _ayahStripEndAyah) {
        unawaited(_appendNextAyahsToStrip());
      }
    }
    return advanced;
  }

  void _advancePlaybackWordBridge(
    Float32List pcm, {
    required int targetSample,
  }) {
    if (_ayahStripWords.isEmpty || pcm.isEmpty) return;
    final now = DateTime.now();
    final double dtSec = _lastPlaybackBridgeTickAt == null
        ? 0.016
        : (now.difference(_lastPlaybackBridgeTickAt!).inMilliseconds / 1000.0)
            .clamp(0.0, 0.25);
    _lastPlaybackBridgeTickAt = now;

    // Sample local RMS around playback cursor so silence/breaths freeze the highlight
    final int center = targetSample.clamp(0, pcm.length - 1);
    final int s0 = math.max(0, center - 640);
    final int s1 = math.min(pcm.length, center + 640);
    double sumSq = 0.0;
    for (int i = s0; i < s1; i++) {
      final v = pcm[i];
      sumSq += v * v;
    }
    final double rms = s1 > s0 ? math.sqrt(sumSq / (s1 - s0)) : 0.0;
    if (rms < 0.014) return;

    // Bridge smoothly: when AI is ready, stay bounded (+2 words past anchor);
    // when AI is not downloaded yet (e.g. Incognito), allow acoustic progression
    // across the full locked Ayah so the user isn't frozen on Word 0.
    final bool aiReady =
        AppState.instance.isPracticeStudioAiReadyNotifier.value;
    final int maxAllowed = aiReady
        ? math.min(
            _ayahStripWords.length - 1,
            _lastAsrAnchorWordIdx + 2,
          )
        : _ayahStripWords.length - 1;
    if (_voiceWordProgress >= maxAllowed.toDouble()) return;

    int curIdx = _voiceWordProgress.floor().clamp(0, _ayahStripWords.length - 1);
    final double expectedWordSec =
        (_ayahStripWordWeights.length == _ayahStripWords.length &&
                _ayahStripWordWeights[curIdx] > 0.1)
            ? _ayahStripWordWeights[curIdx]
            : (_arabicBaseLetterCount(_ayahStripWords[curIdx].text) * 0.34)
                .clamp(0.75, 2.8);
    double next = (_voiceWordProgress + (dtSec / expectedWordSec) * 0.85)
        .clamp(0.0, maxAllowed.toDouble());
    final int nextIdx = next.floor().clamp(0, _ayahStripWords.length - 1);
    if (_isAyahMarkerToken(_ayahStripWords[nextIdx].text) &&
        nextIdx + 1 <= maxAllowed) {
      next = (nextIdx + 1).toDouble();
    }
    _voiceWordProgress = next;
  }

  Future<void> _detectAyahWithAi(
    String rawText,
    String compact, {
    required bool isFinal,
  }) async {
    final detector = AppState.instance.onPracticeStudioDetectAyah;
    if (detector == null || _aiDetectInFlight) return;
    _aiDetectInFlight = true;
    _lastAiDetectAt = DateTime.now();
    _lastAiDetectQuery = compact;
    try {
      final res = await detector(rawText, isFinal: isFinal);
      if (!mounted || res == null) return;
      final bool isPlaybackStreaming =
          MaqamToneSynthesizer.instance.isPlaying &&
              _playingPlaybackPcm16k != null;
      if (!_micActive && !isPlaybackStreaming) return;
      if (!_autoAyahDetectEnabled) return;

      final bool alreadyDisplayed = res.surah == _ayahStripSurah &&
          res.ayah >= _ayahStripStartAyah &&
          res.ayah <= _ayahStripEndAyah;

      final bool isIncomingBasmalah = res.surah == 1 && res.ayah == 1;

      // Phase 1 (Skip Basmalah): Never lock onto Al-Fatihah 1:1 on Basmalah.
      // Flush Basmalah from Sherpa buffer and wait cleanly for the actual Surah's ayah!
      if (isIncomingBasmalah && !_aiDetectedLock) {
        _liveAsrSnippet = _isId
            ? 'Basmalah terdeteksi — menunggu bacaan ayat...'
            : 'Basmalah detected — waiting for Surah ayah...';
        _lastAiDetectQuery = '';
        AppState.instance.onPracticeStudioAsrReset?.call();
        _playheadFrameNotifier.value++;
        return;
      }

      if (alreadyDisplayed) {
        if (!_aiDetectedLock && !isIncomingBasmalah) {
          setState(() => _aiDetectedLock = true);
          unawaited(_startPrayerEngineTracking(res.surah, res.ayah));
        }
        return;
      }

      if (!_aiDetectedLock && !isIncomingBasmalah) {
        await _loadAyahStripVerses(
          surahOverride: res.surah,
          startAyahOverride: res.ayah,
          fromAiDetection: true,
        );
        if (!mounted) return;
        _lastAsrMatchAt = DateTime.now();
        unawaited(_startPrayerEngineTracking(res.surah, res.ayah));
        // Immediately replay latest TranscriptionResult so DictationSequencer
        // locks onto the exact word currently being recited and tracks ayah-by-ayah!
        if (_lastStudioAsrResult != null) {
          _onStudioAsrResult(_lastStudioAsrResult!);
        }
      }
    } finally {
      _aiDetectInFlight = false;
    }
  }

  void _configureStudioSequencer(
    int surah,
    int startAyah, {
    bool forceClear = true,
  }) {
    final words = _quranRepo.getSurahWords(surah);
    if (words.isEmpty) {
      _sequencerSurahWords = const [];
      _sequencerConfiguredSurah = 0;
      _sequencerBasmalahWordCount = 0;
      return;
    }
    _sequencerSurahWords = words;
    _sequencerConfiguredSurah = surah;

    // When starting at Ayah 1 of any Surah (except Al-Fatihah & At-Tawbah),
    // prepend the 4 authentic Basmalah phoneme words (1:1) so DictationSequencer
    // natively absorbs Basmalah and transitions seamlessly onto Word 0 of Ayah 1!
    List<rq.ContinuousQuranWord> basmalahWords = const [];
    if (startAyah == 1 && surah != 1 && surah != 9) {
      final s1 = _quranRepo.getSurahWords(1);
      if (s1.isNotEmpty) {
        basmalahWords = s1.where((w) => w.ayah == 1).toList(growable: false);
      }
    }
    _sequencerBasmalahWordCount = basmalahWords.length;

    final allWords = _sequencerBasmalahWordCount > 0
        ? <rq.ContinuousQuranWord>[...basmalahWords, ...words]
        : words;

    final phonemeWords = allWords.map((w) => w.phoneme).toList(growable: false);
    final wordRules = allWords.map((w) => w.rules).toList(growable: false);
    final boundaries = <int>[0];
    int acc = 0;
    for (final ph in phonemeWords) {
      acc += ph.length;
      boundaries.add(acc);
    }
    final int startGlobalWord = startAyah == 1 && _sequencerBasmalahWordCount > 0
        ? 0
        : (_sequencerBasmalahWordCount +
            _quranRepo.getAyahStartGlobalIndex(surah, startAyah));

    final baseCfg = AppState.instance.trackerConfigNotifier.value;
    _studioSequencer.updateConfig(
      rq.TrackerConfig(
        recitationSpeed: baseCfg.recitationSpeed,
        matchingStrictness: baseCfg.matchingStrictness,
        enableEarlyMatching: true,
        enableAutoReanchor: true,
        reanchorStallThreshold: 14,
      ),
    );
    _studioSequencer.setSurahReference(
      rq.SetSurahReferenceCommand(
        fullPhonemes: phonemeWords.join(''),
        boundaries: boundaries,
        surahNumber: surah,
        isTajweed: false,
        forceClear: forceClear,
        startGlobalWord: startGlobalWord,
        wordRules: wordRules,
      ),
    );
    _studioTokenProcessor.reset();
    _sequencerExpectingNewSegment = true;
    _sequencerLastAsrText = '';
    _sequencerPrefixSkipChars = 0;
  }

  int _findStripIndexForContinuousWord(rq.ContinuousQuranWord cw) {
    final verse = _quranRepo.getVerse(_ayahStripSurah, cw.ayah);
    int targetUthmaniIdx = cw.wordInAyah;
    if (verse != null && verse.wordMap.isNotEmpty) {
      for (int i = 0; i < verse.wordMap.length; i++) {
        if (verse.wordMap[i] == cw.wordInAyah) {
          targetUthmaniIdx = i;
          break;
        }
      }
    }
    for (int i = 0; i < _ayahStripWords.length; i++) {
      final item = _ayahStripWords[i];
      if (item.ayah == cw.ayah &&
          item.wordIndex == targetUthmaniIdx &&
          !_isAyahMarkerToken(item.text)) {
        return i;
      }
    }
    if (cw.ayah > _ayahStripEndAyah) {
      unawaited(_appendNextAyahsToStrip());
    }
    return -1;
  }

  void _jumpSequencerToStripIndex(int stripIdx) {
    if (stripIdx < 0 || stripIdx >= _ayahStripWords.length) return;
    if (_sequencerSurahWords.isEmpty ||
        _sequencerConfiguredSurah != _ayahStripSurah) {
      return;
    }
    final item = _ayahStripWords[stripIdx];
    if (_isAyahMarkerToken(item.text)) return;
    final verse = _quranRepo.getVerse(_ayahStripSurah, item.ayah);
    final int targetPhWord = (verse != null &&
            item.wordIndex < verse.wordMap.length)
        ? verse.wordMap[item.wordIndex]
        : item.wordIndex;
    int globalIdx = -1;
    for (int g = 0; g < _sequencerSurahWords.length; g++) {
      final cw = _sequencerSurahWords[g];
      if (cw.ayah == item.ayah && cw.wordInAyah == targetPhWord) {
        globalIdx = g;
        break;
      }
    }
    if (globalIdx >= 0) {
      _studioSequencer.jumpToWord(
        rq.JumpToWordCommand(
          globalWordIndex: globalIdx + _sequencerBasmalahWordCount,
        ),
      );
      _studioTokenProcessor.reset();
      _sequencerExpectingNewSegment = true;
      _sequencerLastAsrText = '';
      _sequencerPrefixSkipChars = 0;
      AppState.instance.onPracticeStudioAsrReset?.call();
    }
  }

  void _onStudioSequencerEvent(Map<String, dynamic> raw) {
    if (!mounted || raw['event'] != 'highlight') return;
    final int wordId = raw['word_id'] as int? ?? -1;
    final bool isRed = raw['is_red'] as bool? ?? false;
    final bool isNeutral = raw['is_neutral'] as bool? ?? false;
    if (isRed || isNeutral || wordId < 0) {
      return;
    }
    // Absorbed Basmalah word before Ayah 1: keep highlight ready on Word 0
    if (wordId < _sequencerBasmalahWordCount) {
      _lastAsrMatchAt = DateTime.now();
      return;
    }
    final int surahWordIdx = wordId - _sequencerBasmalahWordCount;
    if (surahWordIdx < 0 || surahWordIdx >= _sequencerSurahWords.length) {
      return;
    }
    final cw = _sequencerSurahWords[surahWordIdx];
    final int stripIdx = _findStripIndexForContinuousWord(cw);
    if (stripIdx < 0) return;

    _lastAsrAnchorWordIdx = stripIdx;
    _voiceWordProgress = stripIdx.toDouble();
    _lastAsrMatchAt = DateTime.now();

    if (_ayahStripWords[stripIdx].ayah >= _ayahStripEndAyah - 1) {
      unawaited(_appendNextAyahsToStrip());
    }
    _playheadFrameNotifier.value++;
  }

  void _onStudioAsrResult(rq.TranscriptionResult result) {
    _lastStudioAsrResult = result;
    final bool isPlaybackStreaming =
        MaqamToneSynthesizer.instance.isPlaying &&
            _playingPlaybackPcm16k != null;
    if (!mounted || (!_micActive && !isPlaybackStreaming)) return;

    final bool lockedMode = _aiDetectedLock || !_autoAyahDetectEnabled;
    if (!lockedMode) return;

    if (_sequencerConfiguredSurah != _ayahStripSurah ||
        _sequencerSurahWords.isEmpty) {
      _configureStudioSequencer(
        _ayahStripSurah,
        _ayahStripStartAyah,
        forceClear: true,
      );
    }
    if (_sequencerSurahWords.isEmpty) return;

    final stream = _studioTokenProcessor.process(result);
    if (stream.tokens.length > 8000) {
      AppState.instance.onPracticeStudioAsrReset?.call();
      _studioTokenProcessor.reset();
      _sequencerLastAsrText = '';
      _sequencerExpectingNewSegment = true;
      return;
    }

    String asrText = stream.tokens.join('');
    List<double> charDurations = stream.charDurations;
    // Web WASM fallback if tokens list is empty but text is present
    if (asrText.isEmpty && result.text.trim().isNotEmpty) {
      asrText = result.text.replaceAll(RegExp(r'\s+'), '');
      charDurations = List<double>.filled(asrText.length, 0.06);
    }
    if (asrText.isEmpty) return;

    // Smart Start Anchor: whether the audio begins with Ta'awwudz, Basmalah,
    // intro silence, OR jumps straight into Ayah 1 without Basmalah, anchor
    // DictationSequencer cleanly on the very first recognizable word!
    bool forceNewSegForPrefix = false;
    if (_lastAsrMatchAt == null &&
        _sequencerPrefixSkipChars == 0 &&
        _sequencerSurahWords.isNotEmpty) {
      final int targetSurahWordIdx =
          (_studioSequencer.targetWordCursor - _sequencerBasmalahWordCount)
              .clamp(0, _sequencerSurahWords.length - 1);
      final String firstSurahWordPh =
          _sequencerSurahWords[targetSurahWordIdx].phoneme.replaceAll(' ', '');

      // 1) Check if the target Surah's first word (e.g. الْحَمْدُ) already appeared
      // in ASR text (handles audio without Basmalah, or after Ta'awwudz/Basmalah!).
      if (firstSurahWordPh.length >= 3 &&
          asrText.length >= firstSurahWordPh.length) {
        final int maxDist = (firstSurahWordPh.length * 0.35).ceil().clamp(1, 3);
        final matches = rq.findNearMatches(firstSurahWordPh, asrText, maxDist);
        if (matches.isNotEmpty) {
          matches.sort((a, b) {
            final cmp = a.dist.compareTo(b.dist);
            return cmp != 0 ? cmp : a.start.compareTo(b.start);
          });
          final bestStart = matches.first.start;
          if (_sequencerBasmalahWordCount > 0 &&
              _studioSequencer.targetWordCursor < _sequencerBasmalahWordCount) {
            _studioSequencer.jumpToWord(
              rq.JumpToWordCommand(
                globalWordIndex: _sequencerBasmalahWordCount,
              ),
            );
            forceNewSegForPrefix = true;
          }
          if (bestStart > 0 && bestStart < asrText.length) {
            _sequencerPrefixSkipChars = bestStart;
            forceNewSegForPrefix = true;
          }
        }
      }

      // 2) If still before Basmalah (e.g. Ta'awwudz / intro before بِسْمِ), skip
      // everything prior to Basmalah so DictationSequencer absorbs Basmalah cleanly.
      if (!forceNewSegForPrefix &&
          _sequencerBasmalahWordCount > 0 &&
          _studioSequencer.targetWordCursor == 0) {
        final s1 = _quranRepo.getSurahWords(1);
        if (s1.isNotEmpty) {
          final String bismPh = s1.first.phoneme.replaceAll(' ', '');
          if (bismPh.length >= 3 && asrText.length >= bismPh.length + 3) {
            final int maxDist = (bismPh.length * 0.35).ceil().clamp(1, 2);
            final bMatches = rq.findNearMatches(bismPh, asrText, maxDist);
            if (bMatches.isNotEmpty) {
              bMatches.sort((a, b) {
                final cmp = a.dist.compareTo(b.dist);
                return cmp != 0 ? cmp : a.start.compareTo(b.start);
              });
              final bStart = bMatches.first.start;
              if (bStart > 0 && bStart < asrText.length) {
                _sequencerPrefixSkipChars = bStart;
                forceNewSegForPrefix = true;
              }
            }
          }
        }
      }
    }

    if (_sequencerPrefixSkipChars > 0) {
      if (_sequencerPrefixSkipChars >= asrText.length) {
        _sequencerPrefixSkipChars = 0;
      } else {
        asrText = asrText.substring(_sequencerPrefixSkipChars);
        final int tsCut =
            math.min(_sequencerPrefixSkipChars, charDurations.length);
        charDurations = charDurations.sublist(tsCut);
      }
    }

    final bool isNewSeg = _sequencerExpectingNewSegment || forceNewSegForPrefix;
    if (_sequencerExpectingNewSegment) {
      _sequencerExpectingNewSegment = false;
    }
    if (!isNewSeg && asrText == _sequencerLastAsrText) return;
    _sequencerLastAsrText = asrText;

    final int curAyah = (_lastAsrAnchorWordIdx >= 0 &&
            _lastAsrAnchorWordIdx < _ayahStripWords.length)
        ? _ayahStripWords[_lastAsrAnchorWordIdx].ayah
        : _ayahStripStartAyah;

    _studioSequencer.syncStream(
      rq.SyncStreamCommand(
        asrText: asrText,
        timestamps: charDurations,
        isNewSegment: isNewSeg,
        ayahNumber: curAyah,
      ),
    );
  }

  void _onStudioAsrTranscript(String text, bool isFinal) {
    final bool isPlaybackStreaming =
        MaqamToneSynthesizer.instance.isPlaying &&
            _playingPlaybackPcm16k != null;
    if (!mounted || (!_micActive && !isPlaybackStreaming)) return;

    final String trimmed = text.trim();
    if (trimmed.isNotEmpty) {
      _liveAsrSnippet = trimmed.length > 34
          ? trimmed.substring(trimmed.length - 34)
          : trimmed;
      _playheadFrameNotifier.value++;
    }

    final String compact = _canonicalPhoneme(text);
    if (compact.isEmpty) return;

    // Phase 3 (Locked & Tracking): Once locked on a real Surah (either via
    // Lock Ayah or Auto-AI detection), STOP surah-switching completely and let
    // DictationSequencer track word-by-word & ayah-by-ayah smoothly!
    if (_isSequencerPrecisionActive) {
      return;
    }

    final bool canMatchCurrent = _aiDetectedLock ||
        !_autoAyahDetectEnabled ||
        (_selectedOfflineClip?.id == 'default_studio_maqam' && _micActive);
    bool advanced = false;
    if (canMatchCurrent && _ayahStripWords.isNotEmpty) {
      advanced = _matchWordsInCurrentStrip(compact);
    }

    if (advanced) {
      if (!_aiDetectedLock && _autoAyahDetectEnabled) {
        setState(() => _aiDetectedLock = true);
      }
      _playheadFrameNotifier.value++;
      return;
    }

    // Auto-Ayah Detection across all 6,236 Quran verses (like Voice Search),
    // or switch surah/ayah if user jumped elsewhere after silence.
    if (_autoAyahDetectEnabled && compact.length >= 4) {
      final int sinceDetectMs = _lastAiDetectAt == null
          ? 9999
          : DateTime.now().difference(_lastAiDetectAt!).inMilliseconds;
      final String recentTail = compact.length > 26
          ? compact.substring(compact.length - 26)
          : compact;
      final String rawTail = trimmed.length > 42
          ? trimmed.substring(trimmed.length - 42).trim()
          : trimmed;
      if (!_aiDetectInFlight &&
          (isFinal ||
              (recentTail != _lastAiDetectQuery && sinceDetectMs >= 360))) {
        unawaited(_detectAyahWithAi(
          rawTail,
          recentTail,
          isFinal: isFinal,
        ));
      }
    }
  }

  /// Acoustically valley-snapped millisecond word timings for `default_studio_maqam.mp3`
  /// (`69056 ms`, Surah Ad-Dukhan 44:16–21), including the Qori's exact waqf & ibtida'
  /// repetition of `أَنْ أَدُّوا إِلَيَّ عِبَادَ اللَّهِ` in Ayah 18 (`31820..37760 ms`).
  static const List<(int, int, int, int)> _defaultStudioAdDukhanTimings = [
    (320, 1580, 16, 0),
    (1580, 2700, 16, 1),
    (2700, 4290, 16, 2),
    (4290, 6820, 16, 3),
    (7060, 8510, 16, 4),
    (8510, 11320, 16, 5),
    (11560, 12970, 17, 0),
    (12970, 14800, 17, 1),
    (14800, 15710, 17, 2),
    (15710, 16680, 17, 3),
    (16680, 17720, 17, 4),
    (17720, 19940, 17, 5),
    (19940, 21490, 17, 6),
    (21490, 23660, 17, 7),
    (24400, 25360, 18, 0),
    (25360, 27220, 18, 1),
    (27220, 28260, 18, 2),
    (28260, 29110, 18, 3),
    (29110, 30880, 18, 4),
    (31820, 32740, 18, 0),
    (32740, 34470, 18, 1),
    (34470, 35370, 18, 2),
    (35370, 36240, 18, 3),
    (36240, 37760, 18, 4),
    (37860, 39600, 18, 5),
    (39600, 39970, 18, 6),
    (39970, 41020, 18, 7),
    (41020, 42140, 18, 8),
    (42920, 43390, 19, 0),
    (43390, 43830, 19, 1),
    (43830, 44840, 19, 2),
    (44840, 45150, 19, 3),
    (45150, 46280, 19, 4),
    (47000, 49990, 19, 5),
    (49990, 51140, 19, 6),
    (51140, 53290, 19, 7),
    (53290, 54420, 19, 8),
    (54920, 56630, 20, 0),
    (56630, 57280, 20, 1),
    (57280, 58940, 20, 2),
    (58940, 60270, 20, 3),
    (60270, 61110, 20, 4),
    (61110, 63240, 20, 5),
    (64040, 64660, 21, 0),
    (64660, 65350, 21, 1),
    (65350, 66530, 21, 2),
    (66530, 66740, 21, 3),
    (66740, 68950, 21, 4),
  ];

  int _resolveDefaultStudioStripIndex(int posMs) {
    int targetAyah = 16;
    int targetWord = 0;
    for (final (startMs, endMs, ayah, wordIdx)
        in _defaultStudioAdDukhanTimings) {
      if (posMs >= startMs) {
        targetAyah = ayah;
        targetWord = wordIdx;
        if (posMs < endMs) break;
      } else {
        break;
      }
    }
    for (int i = 0; i < _ayahStripWords.length; i++) {
      final item = _ayahStripWords[i];
      if (item.ayah == targetAyah &&
          item.wordIndex == targetWord &&
          !_isAyahMarkerToken(item.text)) {
        return i;
      }
    }
    return 0;
  }

  int _resolveWeightedStripIndex(double weightedProgress) {
    if (_ayahStripWords.isEmpty) return 0;
    if (_ayahStripWordWeights.length != _ayahStripWords.length) {
      int idx = (weightedProgress * _ayahStripWords.length)
          .floor()
          .clamp(0, _ayahStripWords.length - 1);
      if (_isAyahMarkerToken(_ayahStripWords[idx].text) &&
          idx + 1 < _ayahStripWords.length) {
        idx++;
      }
      return idx;
    }
    double total = 0.0;
    for (final w in _ayahStripWordWeights) {
      total += w;
    }
    if (total <= 0.0) return 0;
    final double target = weightedProgress.clamp(0.0, 1.0) * total;
    double acc = 0.0;
    for (int i = 0; i < _ayahStripWordWeights.length; i++) {
      acc += _ayahStripWordWeights[i];
      if (target <= acc && _ayahStripWordWeights[i] > 0.0) {
        return i;
      }
    }
    for (int i = _ayahStripWords.length - 1; i >= 0; i--) {
      if (!_isAyahMarkerToken(_ayahStripWords[i].text)) return i;
    }
    return 0;
  }

  void _advanceVoiceWordSync(
      double dtSec, DateTime now, PitchSample? sample) {
    if (_ayahStripWords.isEmpty) return;
    final bool isVoicedNow =
        sample != null && sample.isVoiced && _liveLevelCacheDb > -42.0;
    if (!isVoicedNow) {
      _prevVoiceDb = _liveLevelCacheDb;
      _prevVoiceHz = 0.0;
      return;
    }

    // When Sherpa-ONNX Arabic ASR matched recently (<1400ms), allow only smooth
    // bounded acoustic bridge (+1.6 words ahead of ASR anchor); freeze if silent.
    if (_lastAsrMatchAt != null &&
        now.difference(_lastAsrMatchAt!).inMilliseconds < 1400) {
      final int maxAllowed = math.min(
        _ayahStripWords.length - 1,
        _lastAsrAnchorWordIdx + 2,
      );
      if (_voiceWordProgress >= maxAllowed.toDouble()) {
        _prevVoiceDb = _liveLevelCacheDb;
        _prevVoiceHz = sample.hz;
        return;
      }
    }

    int curIdx =
        _voiceWordProgress.floor().clamp(0, _ayahStripWords.length - 1);
    if (_isAyahMarkerToken(_ayahStripWords[curIdx].text) &&
        curIdx + 1 < _ayahStripWords.length) {
      curIdx++;
      _voiceWordProgress = curIdx.toDouble();
    }

    final bool hasRecentAsr = _lastAsrMatchAt != null &&
        now.difference(_lastAsrMatchAt!).inMilliseconds < 1400;
    final int maxCap = hasRecentAsr
        ? math.min(_ayahStripWords.length - 1, _lastAsrAnchorWordIdx + 2)
        : _ayahStripWords.length - 1;

    // Use canonical Al-Husary word duration (in seconds) when available, else Arabic letter count
    final double expectedWordSec =
        (_ayahStripWordWeights.length == _ayahStripWords.length &&
                _ayahStripWordWeights[curIdx] > 0.1)
            ? _ayahStripWordWeights[curIdx]
            : (_arabicBaseLetterCount(_ayahStripWords[curIdx].text) * 0.34)
                .clamp(0.75, 2.8);

    final double dbDelta = _liveLevelCacheDb - _prevVoiceDb;
    final double hzRelDelta = _prevVoiceHz > 0
        ? (sample.hz - _prevVoiceHz).abs() / _prevVoiceHz
        : 0.0;
    final bool steadySustain = dbDelta.abs() < 1.2 && hzRelDelta < 0.03;
    final double maddFactor = steadySustain ? 0.62 : 1.0;

    double step = (dtSec / expectedWordSec) * maddFactor;

    final int sinceOnsetMs = _lastSyllableOnsetAt == null
        ? 999
        : now.difference(_lastSyllableOnsetAt!).inMilliseconds;
    if ((dbDelta > 2.8 || hzRelDelta > 0.07) && sinceOnsetMs >= 180) {
      _lastSyllableOnsetAt = now;
      step += (0.16 / expectedWordSec).clamp(0.05, 0.22);
    }

    _prevVoiceDb = _liveLevelCacheDb;
    _prevVoiceHz = sample.hz;

    double next = (_voiceWordProgress + step).clamp(0.0, maxCap.toDouble());
    final int nextIdx = next.floor().clamp(0, _ayahStripWords.length - 1);
    if (_isAyahMarkerToken(_ayahStripWords[nextIdx].text) &&
        nextIdx + 1 <= maxCap) {
      next = (nextIdx + 1).toDouble();
    }
    _voiceWordProgress = next;
    if (_ayahStripWords[next.floor().clamp(0, _ayahStripWords.length - 1)]
            .ayah >=
        _ayahStripEndAyah) {
      unawaited(_appendNextAyahsToStrip());
    }
  }

  double _energyWeightedProgress(
      MaqamPhrasePreset preset, double rawProgress) {
    final bars = preset.waveformBars;
    if (bars.isEmpty) return rawProgress.clamp(0.0, 1.0);
    final int n = bars.length;
    final double clamped = rawProgress.clamp(0.0, 1.0);
    final double exactPos = clamped * n;
    double totalVoiced = 0.0;
    double elapsedVoiced = 0.0;
    for (int i = 0; i < n; i++) {
      final double w = bars[i] >= 0.08 ? bars[i] : 0.02;
      totalVoiced += w;
      if (i + 1 <= exactPos) {
        elapsedVoiced += w;
      } else if (i < exactPos) {
        elapsedVoiced += w * (exactPos - i);
      }
    }
    if (totalVoiced <= 0.0) return clamped;
    return (elapsedVoiced / totalVoiced).clamp(0.0, 1.0);
  }

  static const List<List<String>> _fallbackAdDukhan16To21 = [
    ['يَوْمَ', 'نَبْطِشُ', 'الْبَطْشَةَ', 'الْكُبْرَىٰ', 'إِنَّا', 'مُنتَقِمُونَ', '﴿16﴾'],
    ['وَلَقَدْ', 'فَتَنَّا', 'قَبْلَهُمْ', 'قَوْمَ', 'فِرْعَوْنَ', 'وَجَاءَهُمْ', 'رَسُولٌ', 'كَرِيمٌ', '﴿17﴾'],
    ['أَنْ', 'أَدُّوا', 'إِلَيَّ', 'عِبَادَ', 'اللَّهِ', 'إِنِّي', 'لَكُمْ', 'رَسُولٌ', 'أَمِينٌ', '﴿18﴾'],
    ['وَأَن', 'لَّا', 'تَعْلُوا', 'عَلَى', 'اللَّهِ', 'إِنِّي', 'آتِيكُم', 'بِسُلْطَانٍ', 'مُّبِينٍ', '﴿19﴾'],
    ['وَإِنِّي', 'عُذْتُ', 'بِرَبِّي', 'وَرَبِّكُمْ', 'أَن', 'تَرْجُمُونِ', '﴿20﴾'],
    ['وَإِن', 'لَّمْ', 'تُؤْمِنُوا', 'لِي', 'فَاعْتَزِلُونِ', '﴿21﴾'],
  ];

  Future<void> _loadAyahStripVerses({
    int? surahOverride,
    int? startAyahOverride,
    bool fromAiDetection = false,
  }) async {
    final int surah = surahOverride ?? _customTargetSurah ?? _ayahStripSurah;
    final int start = startAyahOverride ??
        (_customTargetSurah != null
            ? (_customTargetAyah ?? 1)
            : _ayahStripStartAyah);
    final int maxAyah = QuranMetadata.getAyahCount(surah);
    final int end = (surahOverride != null || _customTargetSurah != null)
        ? math.min(maxAyah, start + 4)
        : math.min(maxAyah, _ayahStripEndAyah);

    final words =
        <({int surah, int ayah, int wordIndex, String text, String normPh})>[];
    try {
      await Future.wait([
        _quranRepo.loadSurahAsync(surah),
        if (surah != 1 && surah != 9 && start == 1)
          _quranRepo.loadSurahAsync(1),
        QuranTimingService.instance.ensureSurahLoaded(surah),
      ]);
      for (int a = start; a <= end; a++) {
        final v = _quranRepo.getVerse(surah, a);
        if (v != null && v.uthmaniWords.isNotEmpty) {
          for (int i = 0; i < v.uthmaniWords.length; i++) {
            final int phIdx = v.phonemeWords.isNotEmpty
                ? ((i < v.wordMap.length)
                    ? v.wordMap[i].clamp(0, v.phonemeWords.length - 1)
                    : i.clamp(0, v.phonemeWords.length - 1))
                : 0;
            final String rawPh = v.phonemeWords.isNotEmpty
                ? v.phonemeWords[phIdx]
                : v.uthmaniWords[i];
            words.add((
              surah: surah,
              ayah: a,
              wordIndex: i,
              text: v.uthmaniWords[i],
              normPh: _canonicalPhoneme(rawPh.isNotEmpty ? rawPh : v.uthmaniWords[i]),
            ));
          }
          words.add((
            surah: surah,
            ayah: a,
            wordIndex: v.uthmaniWords.length,
            text: '﴿$a﴾',
            normPh: '',
          ));
        }
      }
    } catch (_) {
      // Fallback handled below when asset bundle isn't loaded (e.g. unit tests)
    }

    if (words.isEmpty && surah == 44 && start == 16) {
      for (int idx = 0; idx < _fallbackAdDukhan16To21.length; idx++) {
        final ayahNum = 16 + idx;
        final wList = _fallbackAdDukhan16To21[idx];
        for (int i = 0; i < wList.length; i++) {
          final w = wList[i];
          words.add((
            surah: 44,
            ayah: ayahNum,
            wordIndex: i,
            text: w,
            normPh: _isAyahMarkerToken(w) ? '' : _canonicalPhoneme(w),
          ));
        }
      }
    }

    // Build canonical per-word duration weights (seconds) from QuranTimingService
    final weights = <double>[];
    for (final item in words) {
      if (_isAyahMarkerToken(item.text)) {
        weights.add(0.0);
        continue;
      }
      double sec = (_arabicBaseLetterCount(item.text) * 0.34).clamp(0.7, 2.8);
      final timing =
          QuranTimingService.instance.getCachedAyahTiming(item.surah, item.ayah);
      if (timing != null && item.wordIndex < timing.words.length) {
        final wt = timing.words[item.wordIndex];
        final durMs = wt.endMs - wt.startMs;
        if (durMs > 120) {
          sec = (durMs / 1000.0).clamp(0.35, 5.5);
        }
      }
      weights.add(sec);
    }

    if (!mounted) return;
    setState(() {
      _ayahStripSurah = surah;
      _ayahStripStartAyah = start;
      _ayahStripEndAyah = end;
      _ayahStripWords = words;
      _ayahStripWordWeights = weights;
      _ayahWordKeys
        ..clear()
        ..addAll(List.generate(words.length, (_) => GlobalKey()));
      _voiceWordProgress = 0.0;
      _lastAsrAnchorWordIdx = 0;
      _lastScrolledAyahWordIdx = -1;
      if (fromAiDetection) {
        // Never hard-lock on Basmalah (1:1) since nearly every Surah begins with it
        _aiDetectedLock = !(surah == 1 && start == 1);
      }
    });
    _configureStudioSequencer(surah, start, forceClear: true);
  }

  Future<void> _appendNextAyahsToStrip() async {
    if (_extendingAyahStrip) return;
    final int maxAyah = QuranMetadata.getAyahCount(_ayahStripSurah);
    if (_ayahStripEndAyah >= maxAyah) return;
    _extendingAyahStrip = true;
    try {
      final int nextStart = _ayahStripEndAyah + 1;
      final int nextEnd = math.min(maxAyah, nextStart + 2);
      await _quranRepo.loadSurahAsync(_ayahStripSurah);
      final addedWords =
          <({int surah, int ayah, int wordIndex, String text, String normPh})>[];
      final addedWeights = <double>[];
      for (int a = nextStart; a <= nextEnd; a++) {
        final v = _quranRepo.getVerse(_ayahStripSurah, a);
        if (v != null && v.uthmaniWords.isNotEmpty) {
          final timing = QuranTimingService.instance
              .getCachedAyahTiming(_ayahStripSurah, a);
          for (int i = 0; i < v.uthmaniWords.length; i++) {
            final int phIdx = v.phonemeWords.isNotEmpty
                ? ((i < v.wordMap.length)
                    ? v.wordMap[i].clamp(0, v.phonemeWords.length - 1)
                    : i.clamp(0, v.phonemeWords.length - 1))
                : 0;
            final String rawPh = v.phonemeWords.isNotEmpty
                ? v.phonemeWords[phIdx]
                : v.uthmaniWords[i];
            addedWords.add((
              surah: _ayahStripSurah,
              ayah: a,
              wordIndex: i,
              text: v.uthmaniWords[i],
              normPh:
                  _canonicalPhoneme(rawPh.isNotEmpty ? rawPh : v.uthmaniWords[i]),
            ));
            double sec =
                (_arabicBaseLetterCount(v.uthmaniWords[i]) * 0.34).clamp(0.7, 2.8);
            if (timing != null && i < timing.words.length) {
              final durMs = timing.words[i].endMs - timing.words[i].startMs;
              if (durMs > 120) sec = (durMs / 1000.0).clamp(0.35, 5.5);
            }
            addedWeights.add(sec);
          }
          addedWords.add((
            surah: _ayahStripSurah,
            ayah: a,
            wordIndex: v.uthmaniWords.length,
            text: '﴿$a﴾',
            normPh: '',
          ));
          addedWeights.add(0.0);
        }
      }
      if (addedWords.isNotEmpty && mounted) {
        setState(() {
          _ayahStripEndAyah = nextEnd;
          _ayahStripWords = [..._ayahStripWords, ...addedWords];
          _ayahStripWordWeights = [..._ayahStripWordWeights, ...addedWeights];
          _ayahWordKeys
              .addAll(List.generate(addedWords.length, (_) => GlobalKey()));
        });
      }
    } finally {
      _extendingAyahStrip = false;
    }
  }

  Future<void> _openAyahStripPicker() async {
    int tempSurah = _ayahStripSurah;
    int tempAyah = _ayahStripStartAyah;
    QariReciter tempQari = _studioQari;
    final bool hasUploadedCustomWav =
        _activeRemotePreset?.customWavKey != null;

    final picked =
        await showDialog<({int surah, int ayah, QariReciter? qari})>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) {
          final maxAyah = QuranMetadata.getAyahCount(tempSurah);
          if (tempAyah > maxAyah) tempAyah = 1;
          return AlertDialog(
            backgroundColor: StudioPalette.surface,
            title: Text(
              _isId ? 'Pilih Surah & Ayat Latihan' : 'Select Practice Surah & Ayah',
              style: const TextStyle(
                fontFamily: 'cairo',
                fontSize: 15,
                fontWeight: FontWeight.w800,
                color: StudioPalette.textPrimary,
              ),
            ),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<int>(
                  initialValue: tempSurah,
                  isExpanded: true,
                  dropdownColor: StudioPalette.surfaceElevated,
                  style: const TextStyle(
                    fontFamily: 'cairo',
                    fontSize: 13,
                    color: StudioPalette.textPrimary,
                  ),
                  decoration: InputDecoration(
                    labelText: 'Surah',
                    labelStyle: const TextStyle(color: StudioPalette.textMuted),
                    enabledBorder: OutlineInputBorder(
                      borderSide: const BorderSide(color: StudioPalette.border),
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                  items: List.generate(114, (i) {
                    final s = i + 1;
                    final en = QuranMetadata.getSurahNameEnglish(s);
                    final ar = QuranMetadata.getSurahNameArabic(s);
                    return DropdownMenuItem(
                      value: s,
                      child: Text(
                        '$s. $en ($ar)',
                        overflow: TextOverflow.ellipsis,
                      ),
                    );
                  }),
                  onChanged: (v) {
                    if (v != null) {
                      setLocal(() {
                        tempSurah = v;
                        tempAyah = 1;
                      });
                    }
                  },
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<int>(
                  initialValue: tempAyah,
                  isExpanded: true,
                  dropdownColor: StudioPalette.surfaceElevated,
                  style: const TextStyle(
                    fontFamily: 'cairo',
                    fontSize: 13,
                    color: StudioPalette.textPrimary,
                  ),
                  decoration: InputDecoration(
                    labelText: _isId ? 'Ayat Awal' : 'Start Ayah',
                    labelStyle: const TextStyle(color: StudioPalette.textMuted),
                    enabledBorder: OutlineInputBorder(
                      borderSide: const BorderSide(color: StudioPalette.border),
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                  items: List.generate(maxAyah, (i) {
                    final a = i + 1;
                    return DropdownMenuItem(
                      value: a,
                      child: Text('Ayat $a'),
                    );
                  }),
                  onChanged: (v) {
                    if (v != null) setLocal(() => tempAyah = v);
                  },
                ),
                if (!hasUploadedCustomWav) ...[
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String>(
                    initialValue: tempQari.id,
                    isExpanded: true,
                    dropdownColor: StudioPalette.surfaceElevated,
                    style: const TextStyle(
                      fontFamily: 'cairo',
                      fontSize: 13,
                      color: StudioPalette.textPrimary,
                    ),
                    decoration: InputDecoration(
                      labelText: _isId ? 'Qari Murottal' : 'Reciter (Qari)',
                      labelStyle:
                          const TextStyle(color: StudioPalette.textMuted),
                      enabledBorder: OutlineInputBorder(
                        borderSide:
                            const BorderSide(color: StudioPalette.border),
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                    items: [
                      for (final q in QariCatalog.all)
                        DropdownMenuItem(
                          value: q.id,
                          child: Text(q.name, overflow: TextOverflow.ellipsis),
                        ),
                    ],
                    onChanged: (id) {
                      if (id != null) {
                        setLocal(() => tempQari = QariCatalog.byId(id));
                      }
                    },
                  ),
                ],
              ],
            ),
            actions: [
              TextButton(
                onPressed: () {
                  setState(() {
                    _autoAyahDetectEnabled = true;
                    _aiDetectedLock = false;
                    _customAudioNeedsAyahSelection = false;
                    _customTargetSurah = null;
                    _customTargetAyah = null;
                    _liveAsrSnippet = null;
                  });
                  Navigator.pop(ctx);
                  unawaited(AppState.instance.onPracticeStudioEnsureAiReady
                      ?.call(context));
                },
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.auto_awesome_rounded,
                        size: 14, color: StudioPalette.cyan),
                    const SizedBox(width: 4),
                    Text(
                      _isId ? 'Mode Auto AI' : 'Auto AI Mode',
                      style: const TextStyle(color: StudioPalette.cyan),
                    ),
                  ],
                ),
              ),
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: Text(_isId ? 'Batal' : 'Cancel'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(
                  ctx,
                  (
                    surah: tempSurah,
                    ayah: tempAyah,
                    qari: hasUploadedCustomWav ? null : tempQari,
                  ),
                ),
                style: FilledButton.styleFrom(
                  backgroundColor: StudioPalette.cyan,
                  foregroundColor: StudioPalette.bgDeep,
                ),
                child: Text(_isId ? 'Gunakan Ayat' : 'Use Ayah'),
              ),
            ],
          );
        },
      ),
    );
    if (picked != null && mounted) {
      await _selectSurahAyahReference(
        surah: picked.surah,
        ayah: picked.ayah,
        qari: picked.qari,
      );
    }
  }

  Widget _buildRunningAyahStrip({
    required MaqamPhrasePreset preset,
    required double? activeProgress,
    required bool isPlaying,
  }) {
    if (_ayahStripWords.isEmpty) return const SizedBox.shrink();
    final analyzer = PitchMaqamAnalyzer.instance;

    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: ValueListenableBuilder<int>(
        valueListenable: _playheadFrameNotifier,
        builder: (_, __, ___) {
          final prayerCtrl = AppState.instance.highlightingController;
          return ListenableBuilder(
            listenable: Listenable.merge([
              AppState.instance.isPracticeStudioAiReadyNotifier,
              AppState.instance.modelDownloadNotifier,
              QuranAudioService.instance.isPlayingNotifier,
              QuranAudioService.instance.audioEventRevisionNotifier,
              if (prayerCtrl != null) prayerCtrl.globalRevision,
              if (prayerCtrl != null) prayerCtrl.activeAyah,
              if (prayerCtrl != null) prayerCtrl.debugRecognizedText,
            ]),
            builder: (_, __) {
              final bool aiReady =
                  AppState.instance.isPracticeStudioAiReadyNotifier.value;
              final dl = AppState.instance.modelDownloadNotifier.value;
              final synth = MaqamToneSynthesizer.instance;
              final audio = QuranAudioService.instance;
              final bool qariPlaying = _isQariAudioActive;
              final bool liveIsPlaying = synth.isPlaying || qariPlaying;
              final bool usePrayerEngineView = prayerCtrl != null &&
                  _prayerEngineBoundSurah == _ayahStripSurah &&
                  prayerCtrl.targetSurah == _ayahStripSurah &&
                  (_aiDetectedLock || !_autoAyahDetectEnabled) &&
                  (synth.isPlaying || _micActive) &&
                  aiReady;
              final int prayerActiveAyah =
                  prayerCtrl?.activeAyah.value ?? _ayahStripStartAyah;
              final rq.QuranVerse? prayerVerse = usePrayerEngineView
                  ? prayerCtrl.repository
                      .getVerse(_ayahStripSurah, prayerActiveAyah)
                  : null;
              int prayerLastMatchedWord = -1;
              if (usePrayerEngineView && prayerVerse != null) {
                for (int w = 0; w < prayerVerse.uthmaniWords.length; w++) {
                  if (prayerCtrl.isWordGreen(prayerActiveAyah, w,
                          surah: _ayahStripSurah) ||
                      prayerCtrl.isWordYellow(prayerActiveAyah, w,
                          surah: _ayahStripSurah)) {
                    prayerLastMatchedWord = w;
                  }
                }
              }
          final double durSec = synth.isPlaying &&
                  synth.playbackDurationNotifier.value.inMilliseconds > 0
              ? synth.playbackDurationNotifier.value.inMilliseconds / 1000.0
              : (qariPlaying && audio.currentDurationMs > 0
                  ? audio.currentDurationMs / 1000.0
                  : preset.durationSeconds);
          final double? liveProgress = _smoothActiveProgress(durSec) ??
              (synth.isPlaying
                  ? synth.playbackProgressNotifier.value
                  : activeProgress);

          int activeIdx = -1;
          Color backlightColor = StudioPalette.goldGlow;
          bool voiceActiveNow = false;

          final bool isScanningCustomAudio =
              synth.isPlaying && _playingPlaybackPcm16k != null;
          final bool showAiScanningHint = _autoAyahDetectEnabled &&
              !_aiDetectedLock &&
              (_micActive || isScanningCustomAudio);

          if (_micActive) {
            activeIdx = _voiceWordProgress
                .floor()
                .clamp(0, _ayahStripWords.length - 1);
            if (_isAyahMarkerToken(_ayahStripWords[activeIdx].text) &&
                activeIdx + 1 < _ayahStripWords.length) {
              activeIdx++;
            }
            final sample = analyzer.latestSampleNotifier.value;
            voiceActiveNow =
                sample != null && sample.isVoiced && _liveLevelCacheDb > -42.0;
            if (sample != null && sample.isVoiced) {
              final tonic = analyzer.effectiveGuideTonicHz(_selectedMaqam);
              final singerSt = 12.0 * (math.log(sample.hz / tonic) / math.ln2);
              final progress = (liveProgress ?? 0.0).clamp(0.0, 1.0);
              final targetSt = preset.targetAtProgress(progress);
              double bestErr = double.infinity;
              for (int oct = -1; oct <= 1; oct++) {
                final err = (singerSt - (targetSt + oct * 12.0)).abs();
                if (err < bestErr) bestErr = err;
              }
              backlightColor =
                  StudioPalette.accuracyColorForSemitones(bestErr);
            } else {
              backlightColor = StudioPalette.textMuted;
            }
          } else if (qariPlaying) {
            final int? qSurah = audio.activeSurah;
            final int? qAyah = audio.activeAyah;
            final int? qWord = audio.activeWordIndex;
            if (qSurah == _ayahStripSurah && qAyah != null) {
              if (qWord != null) {
                for (int i = 0; i < _ayahStripWords.length; i++) {
                  final item = _ayahStripWords[i];
                  if (item.ayah == qAyah &&
                      item.wordIndex == qWord &&
                      !_isAyahMarkerToken(item.text)) {
                    activeIdx = i;
                    break;
                  }
                }
              }
              if (activeIdx < 0) {
                final int? timedWord =
                    QuranTimingService.instance.getActiveWordIndexAtMs(
                  surah: qSurah!,
                  ayah: qAyah,
                  positionMs: audio.currentPositionMs,
                );
                if (timedWord != null) {
                  for (int i = 0; i < _ayahStripWords.length; i++) {
                    final item = _ayahStripWords[i];
                    if (item.ayah == qAyah &&
                        item.wordIndex == timedWord &&
                        !_isAyahMarkerToken(item.text)) {
                      activeIdx = i;
                      break;
                    }
                  }
                }
              }
              if (activeIdx < 0) {
                for (int i = 0; i < _ayahStripWords.length; i++) {
                  final item = _ayahStripWords[i];
                  if (item.ayah == qAyah && !_isAyahMarkerToken(item.text)) {
                    activeIdx = i;
                    break;
                  }
                }
              }
            }
            backlightColor = StudioPalette.goldGlow;
            voiceActiveNow = true;
          } else if ((synth.isPlaying || _scrubPreviewFrac != null) &&
              liveProgress != null) {
            if (_playingPlaybackPcm16k != null &&
                (_aiDetectedLock || !_autoAyahDetectEnabled)) {
              activeIdx = _voiceWordProgress
                  .floor()
                  .clamp(0, _ayahStripWords.length - 1);
              if (_isAyahMarkerToken(_ayahStripWords[activeIdx].text) &&
                  activeIdx + 1 < _ayahStripWords.length) {
                activeIdx++;
              }
            } else {
              final bool isDefaultAdDukhan =
                  _selectedOfflineClip?.id == 'default_studio_maqam' &&
                      _ayahStripSurah == 44 &&
                      _ayahStripStartAyah == 16;
              if (isDefaultAdDukhan) {
                final int posMs =
                    (liveProgress.clamp(0.0, 1.0) * 69056.0).round();
                activeIdx = _resolveDefaultStudioStripIndex(posMs);
              } else {
                final weighted = _energyWeightedProgress(preset, liveProgress);
                activeIdx = _resolveWeightedStripIndex(weighted);
              }
            }
            backlightColor = StudioPalette.goldGlow;
            voiceActiveNow = synth.isPlaying;
          }

          if (activeIdx >= 0 &&
              activeIdx != _lastScrolledAyahWordIdx &&
              activeIdx < _ayahWordKeys.length) {
            _lastScrolledAyahWordIdx = activeIdx;
            final targetKey = _ayahWordKeys[activeIdx];
            WidgetsBinding.instance.addPostFrameCallback((_) {
              final ctx = targetKey.currentContext;
              if (ctx != null) {
                Scrollable.ensureVisible(
                  ctx,
                  alignment: 0.5,
                  duration: const Duration(milliseconds: 220),
                  curve: Curves.easeOutCubic,
                );
              }
            });
          }

          final int activeAyahNum = (activeIdx >= 0 &&
                  activeIdx < _ayahStripWords.length)
              ? _ayahStripWords[activeIdx].ayah
              : _ayahStripWords.first.ayah;
          final currentAyahItems = <int>[];
          for (int i = 0; i < _ayahStripWords.length; i++) {
            if (_ayahStripWords[i].ayah == activeAyahNum) {
              currentAyahItems.add(i);
            }
          }

          return Container(
            constraints: const BoxConstraints(minHeight: 88, maxHeight: 126),
            padding: const EdgeInsets.fromLTRB(12, 6, 12, 8),
            decoration: BoxDecoration(
              color: StudioPalette.surface,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: (_micActive || liveIsPlaying) && voiceActiveNow
                    ? backlightColor.withValues(alpha: 0.72)
                    : StudioPalette.border,
              ),
            ),
            child: Stack(
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 22),
                  child: Center(
                  child: showAiScanningHint
                      ? (!aiReady
                          ? InkWell(
                              onTap: dl.isDownloading
                                  ? null
                                  : () => unawaited(AppState.instance
                                      .onPracticeStudioEnsureAiReady
                                      ?.call(context)),
                              child: Text(
                                dl.isDownloading
                                    ? (_isId
                                        ? 'Mengunduh Model AI (${(dl.progress * 100).round()}%)...'
                                        : 'Downloading AI Model (${(dl.progress * 100).round()}%)...')
                                    : (_isId
                                        ? 'Ketuk di sini untuk aktifkan AI Deteksi Ayat (72MB)'
                                        : 'Tap here to activate AI Ayah Detection (72MB)'),
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  fontFamily: 'cairo',
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w700,
                                  color: StudioPalette.goldGlow,
                                ),
                              ),
                            )
                          : Directionality(
                              textDirection: TextDirection.rtl,
                              child: Text(
                                _liveAsrSnippet != null &&
                                        _liveAsrSnippet!.isNotEmpty
                                    ? _liveAsrSnippet!
                                    : (_isId
                                        ? 'AI siap — dengarkan / baca ayat...'
                                        : 'AI ready — listening for ayah...'),
                                maxLines: 2,
                                textAlign: TextAlign.center,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontFamily: _liveAsrSnippet != null
                                      ? 'HafsSmart'
                                      : 'cairo',
                                  fontFamilyFallback: const [
                                    'cairo',
                                    'sans-serif',
                                  ],
                                  fontSize:
                                      _liveAsrSnippet != null ? 20.0 : 12.5,
                                  color: StudioPalette.cyan,
                                ),
                              ),
                            ))
                      : usePrayerEngineView && prayerVerse != null
                          ? SingleChildScrollView(
                              controller: _ayahStripScrollCtrl,
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 18),
                              child: Directionality(
                                textDirection: TextDirection.rtl,
                                child: Center(
                                  child: Wrap(
                                    alignment: WrapAlignment.center,
                                    crossAxisAlignment:
                                        WrapCrossAlignment.center,
                                    spacing: 5,
                                    runSpacing: 4,
                                    children: [
                                      for (int w = 0;
                                          w < prayerVerse.uthmaniWords.length;
                                          w++)
                                        Builder(builder: (_) {
                                          final bool isGreen =
                                              prayerCtrl.isWordGreen(
                                            prayerActiveAyah,
                                            w,
                                            surah: _ayahStripSurah,
                                          );
                                          final bool isYellow =
                                              prayerCtrl.isWordYellow(
                                            prayerActiveAyah,
                                            w,
                                            surah: _ayahStripSurah,
                                          );
                                          final bool isRed =
                                              prayerCtrl.isWordRed(
                                            prayerActiveAyah,
                                            w,
                                            surah: _ayahStripSurah,
                                          );
                                          final int focusIdx =
                                              prayerLastMatchedWord >= 0
                                                  ? prayerLastMatchedWord
                                                  : 0;
                                          final bool isActive = w == focusIdx;
                                          final bool isPassed =
                                              (isGreen || isYellow) &&
                                                  w < focusIdx;
                                          final Color wordBacklight = isRed
                                              ? const Color(0xFFFF6B6B)
                                              : backlightColor;
                                          return GestureDetector(
                                            onTap: () {
                                              prayerCtrl.setManualAyah(
                                                _ayahStripSurah,
                                                prayerActiveAyah,
                                              );
                                              prayerCtrl
                                                  .startRecordingSession();
                                            },
                                            child: AnimatedContainer(
                                              duration: const Duration(
                                                  milliseconds: 140),
                                              padding: EdgeInsets.symmetric(
                                                horizontal: isActive ? 11 : 4,
                                                vertical: 5,
                                              ),
                                              decoration: isActive
                                                  ? BoxDecoration(
                                                      color: wordBacklight
                                                          .withValues(
                                                              alpha: 0.28),
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                              10),
                                                      border: Border.all(
                                                        color: wordBacklight
                                                            .withValues(
                                                                alpha: 0.92),
                                                        width: 1.4,
                                                      ),
                                                      boxShadow: [
                                                        BoxShadow(
                                                          color: wordBacklight
                                                              .withValues(
                                                                  alpha: 0.42),
                                                          blurRadius: 12,
                                                          spreadRadius: 1,
                                                        ),
                                                      ],
                                                    )
                                                  : const BoxDecoration(
                                                      color: Colors.transparent,
                                                    ),
                                              child: Text(
                                                prayerVerse.uthmaniWords[w],
                                                style: TextStyle(
                                                  fontFamily: 'HafsSmart',
                                                  fontFamilyFallback: const [
                                                    'cairo',
                                                    'sans-serif',
                                                  ],
                                                  fontSize:
                                                      isActive ? 22.5 : 21.0,
                                                  height: 1.4,
                                                  color: isActive
                                                      ? StudioPalette
                                                          .textPrimary
                                                      : isPassed
                                                          ? StudioPalette
                                                              .accEmerald
                                                              .withValues(
                                                                  alpha: 0.85)
                                                          : isRed
                                                              ? const Color(
                                                                  0xFFFF8A80)
                                                              : StudioPalette
                                                                  .textPrimary
                                                                  .withValues(
                                                                      alpha:
                                                                          0.88),
                                                ),
                                              ),
                                            ),
                                          );
                                        }),
                                      Padding(
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 4, vertical: 5),
                                        child: Text(
                                          '﴿$prayerActiveAyah﴾',
                                          style: TextStyle(
                                            fontFamily: 'HafsSmart',
                                            fontFamilyFallback: const [
                                              'cairo',
                                              'sans-serif',
                                            ],
                                            fontSize: 20.0,
                                            height: 1.4,
                                            color: StudioPalette.goldGlow
                                                .withValues(alpha: 0.85),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            )
                          : SingleChildScrollView(
                          controller: _ayahStripScrollCtrl,
                          padding: const EdgeInsets.symmetric(horizontal: 18),
                          child: Directionality(
                            textDirection: TextDirection.rtl,
                            child: Center(
                              child: Wrap(
                                alignment: WrapAlignment.center,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                spacing: 5,
                                runSpacing: 4,
                                children: currentAyahItems.map((i) {
                                  final item = _ayahStripWords[i];
                                  final bool isActive = i == activeIdx;
                                  final bool isPassed =
                                      activeIdx >= 0 && i < activeIdx;
                                  return GestureDetector(
                                    onTap: () {
                                      setState(() {
                                        _lastAsrAnchorWordIdx = i;
                                        _voiceWordProgress = i.toDouble();
                                        _lastScrolledAyahWordIdx = -1;
                                      });
                                      _jumpSequencerToStripIndex(i);
                                    },
                                    child: AnimatedContainer(
                                      key: i < _ayahWordKeys.length
                                          ? _ayahWordKeys[i]
                                          : null,
                                      duration:
                                          const Duration(milliseconds: 140),
                                      padding: EdgeInsets.symmetric(
                                        horizontal: isActive ? 11 : 4,
                                        vertical: 5,
                                      ),
                                      decoration: isActive
                                          ? BoxDecoration(
                                              color: backlightColor
                                                  .withValues(alpha: 0.28),
                                              borderRadius:
                                                  BorderRadius.circular(10),
                                              border: Border.all(
                                                color: backlightColor
                                                    .withValues(alpha: 0.92),
                                                width: 1.4,
                                              ),
                                              boxShadow: [
                                                BoxShadow(
                                                  color: backlightColor
                                                      .withValues(alpha: 0.42),
                                                  blurRadius: 12,
                                                  spreadRadius: 1,
                                                ),
                                              ],
                                            )
                                          : const BoxDecoration(
                                              color: Colors.transparent,
                                            ),
                                      child: Text(
                                        item.text,
                                        style: TextStyle(
                                          fontFamily: 'HafsSmart',
                                          fontFamilyFallback: const [
                                            'cairo',
                                            'sans-serif',
                                          ],
                                          fontSize: isActive ? 22.5 : 21.0,
                                          height: 1.4,
                                          color: isActive
                                              ? StudioPalette.textPrimary
                                              : isPassed
                                                  ? StudioPalette.accEmerald
                                                      .withValues(alpha: 0.72)
                                                  : StudioPalette.textPrimary
                                                      .withValues(alpha: 0.88),
                                        ),
                                      ),
                                    ),
                                  );
                                }).toList(),
                              ),
                            ),
                          ),
                        ),
                  ),
                ),
                Positioned(
                  top: 0,
                  left: 0,
                  child: Tooltip(
                    message: _isId
                        ? 'Ketuk untuk ganti Surah, Ayat & Qari'
                        : 'Tap to change Surah, Ayah & Qari',
                    child: InkWell(
                      onTap: () => unawaited(_openAyahStripPicker()),
                      borderRadius: BorderRadius.circular(8),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 7, vertical: 2.5),
                        decoration: BoxDecoration(
                          color: StudioPalette.surfaceElevated
                              .withValues(alpha: 0.90),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: (_useSelectedSurahAudio
                                    ? StudioPalette.accEmerald
                                    : StudioPalette.border)
                                .withValues(alpha: 0.8),
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              _autoAyahDetectEnabled
                                  ? Icons.auto_awesome_rounded
                                  : Icons.menu_book_rounded,
                              size: 12,
                              color: showAiScanningHint
                                  ? StudioPalette.cyan
                                  : (_micActive && voiceActiveNow
                                      ? backlightColor
                                      : (_useSelectedSurahAudio ||
                                              _aiDetectedLock
                                          ? StudioPalette.accEmerald
                                          : StudioPalette.goldGlow)),
                            ),
                            const SizedBox(width: 4),
                            Text(
                              'QS $_ayahStripSurah. ${QuranMetadata.getSurahNameEnglish(_ayahStripSurah)}:$activeAyahNum',
                              style: const TextStyle(
                                fontFamily: 'cairo',
                                fontSize: 10,
                                fontWeight: FontWeight.w800,
                                color: StudioPalette.textPrimary,
                              ),
                            ),
                            const SizedBox(width: 2),
                            const Icon(
                              Icons.arrow_drop_down_rounded,
                              size: 14,
                              color: StudioPalette.textSecondary,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                if (!showAiScanningHint && !aiReady)
                  Positioned(
                    bottom: 0,
                    right: 0,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(6),
                      onTap: dl.isDownloading
                          ? null
                          : () => unawaited(AppState.instance
                              .onPracticeStudioEnsureAiReady
                              ?.call(context)),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 7, vertical: 2),
                        decoration: BoxDecoration(
                          color: StudioPalette.goldGlow.withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(
                            color:
                                StudioPalette.goldGlow.withValues(alpha: 0.55),
                          ),
                        ),
                        child: Text(
                          dl.isDownloading
                              ? 'AI ${(dl.progress * 100).round()}%...'
                              : (_isId
                                  ? 'Aktifkan AI (72MB)'
                                  : 'Enable AI (72MB)'),
                          style: const TextStyle(
                            fontFamily: 'cairo',
                            fontSize: 10,
                            fontWeight: FontWeight.w800,
                            color: StudioPalette.goldGlow,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          );
            },
          );
        },
      ),
    );
  }

  Widget _buildActiveTabBody({required bool isDesktop}) {
    return switch (_activeTab) {
      PracticeStudioTab.studio => _buildStudioTab(isDesktop: isDesktop),
      PracticeStudioTab.svrc => SvrcStudioView(isDesktop: isDesktop),
      PracticeStudioTab.analyze => _buildAnalyzeTab(isDesktop: isDesktop),
      PracticeStudioTab.library => _buildLibraryTab(isDesktop: isDesktop),
      PracticeStudioTab.history => _buildHistoryTab(isDesktop: isDesktop),
    };
  }

  Widget _buildStudioTab({required bool isDesktop}) {
    final analyzer = PitchMaqamAnalyzer.instance;
    final synth = MaqamToneSynthesizer.instance;
    final audio = QuranAudioService.instance;
    final preset = _currentPreset;

    final bool qariPlaying = _isQariAudioActive;
    final int qariDurMs = audio.currentDurationMs;
    final Duration qariDur = qariDurMs > 0
        ? Duration(milliseconds: qariDurMs)
        : Duration(milliseconds: (preset.durationSeconds * 1000).round());
    final Duration qariPos = Duration(milliseconds: audio.currentPositionMs);
    final double qariFrac = qariDur.inMilliseconds > 0
        ? (qariPos.inMilliseconds / qariDur.inMilliseconds).clamp(0.0, 1.0)
        : 0.0;

    final double? activeProgress = synth.isPlaying
        ? synth.playbackProgressNotifier.value
        : (qariPlaying
            ? qariFrac
            : (_talqinAwaitingUserAfterAudio
                ? _talqinProgress
                : _scrubPreviewFrac));
    final result = analyzer.analyzeAgainst(
      _selectedMaqam,
      preset: preset,
      livePlaybackProgress: activeProgress,
    );
    final latestSample = analyzer.latestSampleNotifier.value;
    final recordedBars = analyzer.computeWaveformBars(barCount: isDesktop ? 92 : 64);
    final offlineBars = preset.waveformBars.isNotEmpty
        ? preset.waveformBars
        : (_selectedOfflineClip == null
            ? const <double>[]
            : (analyzer.pitchProfileForClip(_selectedOfflineClip!.id)?.waveformBars ??
                const <double>[]));
    final waveformBars = recordedBars.isNotEmpty ? recordedBars : offlineBars;

    final Duration curPos = synth.isPlaying
        ? synth.playbackPositionNotifier.value
        : (qariPlaying
            ? qariPos
            : (_micActive ? Duration(seconds: _recSeconds) : Duration.zero));
    final Duration totalDur = synth.isPlaying &&
            synth.playbackDurationNotifier.value.inMilliseconds > 0
        ? synth.playbackDurationNotifier.value
        : (qariPlaying && qariDur.inMilliseconds > 0
            ? qariDur
            : Duration(milliseconds: (preset.durationSeconds * 1000).round()));

    final bool showIdleOverlay = result.userCurve.isEmpty &&
        !_isAnyReferencePlaying &&
        !_micActive &&
        _sessionStatusText == null &&
        !(_hasActiveReference &&
            (_selectedOfflineClip != null || _useSelectedSurahAudio));

    return Padding(
      padding: EdgeInsets.all(isDesktop ? 12 : 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!isDesktop) ...[
            Row(
              children: [
                _compactIconChip(
                  icon: Icons.music_note_rounded,
                  iconColor: StudioPalette.sky,
                  tooltip: 'Choose Reference',
                  onTap: () => unawaited(_openChooseReferenceSheet()),
                ),
                const SizedBox(width: 6),
                _compactIconChip(
                  icon: Icons.add_rounded,
                  iconColor: StudioPalette.textPrimary,
                  tooltip: 'Use Your Audio',
                  onTap: () => unawaited(_openUploadCustomAudioDialog()),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: _dawPillButton(
                    icon: Icons.mic_rounded,
                    iconColor: _isAnyMicCapturing
                        ? StudioPalette.recordRed
                        : StudioPalette.cyan,
                    label: (_selectedOfflineClip != null ||
                            _useSelectedSurahAudio)
                        ? '${PitchMaqamAnalyzer.maqamName(_selectedMaqam)} • ${analyzer.effectiveGuideTonicHz(_selectedMaqam).round()}Hz • $_activeReferenceTitle'
                        : '${PitchMaqamAnalyzer.maqamName(_selectedMaqam)} • ${analyzer.effectiveGuideTonicHz(_selectedMaqam).round()}Hz',
                    onTap: () => unawaited(_openChooseReferenceSheet()),
                  ),
                ),
                const SizedBox(width: 6),
                Tooltip(
                  message: '${analyzer.streakDays} Days',
                  child: _statusTag(
                    Icons.local_fire_department_rounded,
                    StudioPalette.gold,
                    '${analyzer.streakDays}',
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
          ],

          // Mic / Session feedback status strip (only when active error or status)
          if (_sessionStatusText != null || _micError != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                children: [
                  Expanded(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 5),
                      decoration: BoxDecoration(
                        color: (_micError != null
                                ? StudioPalette.recordRed
                                : StudioPalette.surface)
                            .withValues(alpha: _micError != null ? 0.18 : 1.0),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: _micError != null
                              ? StudioPalette.recordRed
                              : StudioPalette.border,
                        ),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            _micError != null
                                ? Icons.error_outline_rounded
                                : Icons.graphic_eq_rounded,
                            size: 14,
                            color: _micError != null
                                ? StudioPalette.recordRed
                                : StudioPalette.cyan,
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              _micError ??
                                  _sessionStatusText ??
                                  'Ref: $_activeReferenceTitle',
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontFamily: 'cairo',
                                fontSize: 10.5,
                                fontWeight: FontWeight.w700,
                                color: StudioPalette.textPrimary,
                              ),
                            ),
                          ),
                          if (_sessionStatusText != null)
                            InkWell(
                              onTap: () => setState(
                                  () => _activeTab = PracticeStudioTab.analyze),
                              child: const Text(
                                'Analyze →',
                                style: TextStyle(
                                  fontFamily: 'cairo',
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w800,
                                  color: StudioPalette.cyan,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),

          // Running Ayah Strip with Voice-Synced Backlight
          if (_ayahStripVisible && _ayahStripWords.isNotEmpty)
            _buildRunningAyahStrip(
              preset: preset,
              activeProgress: activeProgress,
              isPlaying: synth.isPlaying || qariPlaying,
            ),

          // Main Piano-Roll Pitch Canvas
          Expanded(
            child: Container(
              decoration: BoxDecoration(
                color: StudioPalette.bgCanvas,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: _isAnyMicCapturing
                      ? StudioPalette.recordRed.withValues(alpha: 0.75)
                      : StudioPalette.border,
                  width: _isAnyMicCapturing ? 1.4 : 1.0,
                ),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(9),
                child: Stack(
                  children: [
                    Positioned.fill(
                      child: ValueListenableBuilder<int>(
                        valueListenable: _playheadFrameNotifier,
                        builder: (_, __, ___) {
                          final int liveQariDurMs = audio.currentDurationMs;
                          final double durSec = qariPlaying && liveQariDurMs > 0
                              ? liveQariDurMs / 1000.0
                              : (totalDur.inMilliseconds > 0
                                  ? totalDur.inMilliseconds / 1000.0
                                  : preset.durationSeconds);
                          final bool scrolling =
                              synth.isPlaying || qariPlaying || _micActive;
                          final double? smoothProgress =
                              _smoothActiveProgress(durSec) ?? activeProgress;
                          final double effectiveTonicHz = preset.remoteTonicHz ??
                              analyzer.effectiveGuideTonicHz(_selectedMaqam);
                          return CustomPaint(
                            painter: DawPitchCanvasPainter(
                              preset: preset,
                              maqam: _selectedMaqam,
                              tonicHz: effectiveTonicHz,
                              timelineSemitones: result.timelineSemitones,
                              playbackProgress: smoothProgress,
                              showSemitoneGrid: _showSemitoneGrid,
                              snapToMaqamScale: _snapToMaqamScale,
                              verticalZoom: _verticalZoom,
                              horizontalZoom: _horizontalZoom,
                              isCompact: !isDesktop,
                              hasActiveReference: _hasActiveReference,
                              comfortMinSemitone: analyzer.vocalMinHz != null
                                  ? 12.0 *
                                      (math.log(analyzer.vocalMinHz! /
                                              effectiveTonicHz) /
                                          math.ln2)
                                  : null,
                              comfortMaxSemitone: analyzer.vocalMaxHz != null
                                  ? 12.0 *
                                      (math.log(analyzer.vocalMaxHz! /
                                              effectiveTonicHz) /
                                          math.ln2)
                                  : null,
                              clipNotes: analyzer.notesForPreset(preset.id),
                              abLoopStart: synth.loopStartFracNotifier.value,
                              abLoopEnd: synth.loopEndFracNotifier.value,
                              totalDurationSec: durSec,
                              isScrollingActive: scrolling,
                            ),
                          );
                        },
                      ),
                    ),

                    // Top canvas toolbar (# Semitone Gridlines, -, +, zoom, # Snap)
                    Positioned(
                      top: 8,
                      left: isDesktop ? 46 : 40,
                      right: isDesktop ? 60 : 48,
                      child: SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: [
                            _canvasOverlayChip(
                              label: isDesktop
                                  ? '# Semitone Gridlines'
                                  : '# Grid',
                              active: _showSemitoneGrid,
                              onTap: () => setState(
                                  () => _showSemitoneGrid = !_showSemitoneGrid),
                            ),
                            const SizedBox(width: 8),
                            _canvasOverlayChip(
                              label: '−',
                              active: false,
                              onTap: () => setState(() => _verticalZoom =
                                  (_verticalZoom - 0.15).clamp(0.7, 1.8)),
                            ),
                            const SizedBox(width: 4),
                            _canvasOverlayChip(
                              label: '+',
                              active: false,
                              onTap: () => setState(() => _verticalZoom =
                                  (_verticalZoom + 0.15).clamp(0.7, 1.8)),
                            ),
                            const SizedBox(width: 6),
                            _canvasOverlayChip(
                              icon: Icons.zoom_out_rounded,
                              active: false,
                              onTap: () => setState(() => _horizontalZoom =
                                  (_horizontalZoom - 0.15).clamp(0.7, 2.0)),
                            ),
                            const SizedBox(width: 4),
                            _canvasOverlayChip(
                              icon: Icons.zoom_in_rounded,
                              active: false,
                              onTap: () => setState(() => _horizontalZoom =
                                  (_horizontalZoom + 0.15).clamp(0.7, 2.0)),
                            ),
                            const SizedBox(width: 6),
                            _canvasOverlayChip(
                              label: '# Snap',
                              active: _snapToMaqamScale,
                              onTap: () => setState(
                                  () => _snapToMaqamScale = !_snapToMaqamScale),
                            ),
                          ],
                        ),
                      ),
                    ),

                    // Live Qari pitch readout or extracting indicator during Qari playback
                    if (!_isAnyMicCapturing &&
                        qariPlaying &&
                        (_isExtractingQariPitch ||
                            preset.timedSemitones.isNotEmpty))
                      Positioned(
                        bottom: 10,
                        right: isDesktop ? 64 : 50,
                        child: ValueListenableBuilder<int>(
                          valueListenable: _playheadFrameNotifier,
                          builder: (_, __, ___) {
                            if (_isExtractingQariPitch) {
                              return Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 9, vertical: 4),
                                decoration: BoxDecoration(
                                  color: const Color(0xFF0F172A)
                                      .withValues(alpha: 0.88),
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(
                                    color: StudioPalette.sky
                                        .withValues(alpha: 0.7),
                                  ),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const SizedBox(
                                      width: 10,
                                      height: 10,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 1.8,
                                        color: Color(0xFF38BDF8),
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    Text(
                                      _isId
                                          ? 'Menganalisis suara Qari...'
                                          : 'Analyzing Qari voice...',
                                      style: const TextStyle(
                                        fontFamily: 'cairo',
                                        fontSize: 10,
                                        fontWeight: FontWeight.w700,
                                        color: Color(0xFFE0F2FE),
                                      ),
                                    ),
                                  ],
                                ),
                              );
                            }
                            final int liveQDurMs = audio.currentDurationMs;
                            final double dSec = liveQDurMs > 0
                                ? liveQDurMs / 1000.0
                                : preset.durationSeconds;
                            final double p =
                                (_smoothActiveProgress(dSec) ?? 0.0)
                                    .clamp(0.0, 1.0);
                            final double? st = preset.timedTargetAtProgress(p);
                            final double tonic = preset.remoteTonicHz ??
                                analyzer.effectiveGuideTonicHz(_selectedMaqam);
                            final String label = st != null
                                ? '${audio.selectedQari.shortName} • ${(tonic * math.pow(2.0, st / 12.0)).round()} Hz (${StudioPalette.hzToNoteLabel(tonic * math.pow(2.0, st / 12.0))})'
                                : '${audio.selectedQari.shortName} • ${_isId ? "Jeda napas" : "Pause"}';
                            return Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 9, vertical: 4),
                              decoration: BoxDecoration(
                                color: const Color(0xFF0F172A)
                                    .withValues(alpha: 0.88),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                  color: st != null
                                      ? const Color(0xFF34D399)
                                      : const Color(0xFF475569),
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    st != null
                                        ? Icons.graphic_eq_rounded
                                        : Icons.pause_circle_outline_rounded,
                                    size: 12,
                                    color: st != null
                                        ? const Color(0xFF34D399)
                                        : const Color(0xFF94A3B8),
                                  ),
                                  const SizedBox(width: 5),
                                  Text(
                                    label,
                                    style: TextStyle(
                                      fontFamily: 'cairo',
                                      fontSize: 10,
                                      fontWeight: FontWeight.w800,
                                      color: st != null
                                          ? const Color(0xFF6EE7B7)
                                          : const Color(0xFFCBD5E1),
                                    ),
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
                      ),

                    // Live pitch readout chip (top-right inside plot when singing)
                    if (latestSample != null && _isAnyMicCapturing)
                      Positioned(
                        bottom: 10,
                        right: isDesktop ? 64 : 50,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 9, vertical: 4),
                          decoration: BoxDecoration(
                            color: StudioPalette.surface.withValues(alpha: 0.9),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: result.pitchDirectionHint == 0
                                  ? StudioPalette.emerald
                                  : StudioPalette.gold,
                            ),
                          ),
                          child: Text(
                            '${latestSample.hz.round()} Hz (${StudioPalette.hzToNoteLabel(latestSample.hz)}) • ${result.pitchDirectionHint == 0 ? "Pas ✓" : (result.pitchDirectionHint > 0 ? "↑ Naikkan" : "↓ Turunkan")}',
                            style: TextStyle(
                              fontFamily: 'cairo',
                              fontSize: 10.5,
                              fontWeight: FontWeight.w800,
                              color: result.pitchDirectionHint == 0
                                  ? StudioPalette.emerald
                                  : StudioPalette.gold,
                            ),
                          ),
                        ),
                      ),

                    // Center prompt pill when idle (matching mockup)
                    if (showIdleOverlay)
                      Center(
                        child: Container(
                          margin: const EdgeInsets.symmetric(horizontal: 24),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 14, vertical: 8),
                          decoration: BoxDecoration(
                            color:
                                StudioPalette.surfaceElevated.withValues(alpha: 0.9),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: StudioPalette.border),
                          ),
                          child: Text(
                            _isId
                                ? 'Pilih referensi atau tekan Rekam untuk melihat pitch live'
                                : 'Choose a reference track or record audio to visualize pitch',
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontFamily: 'cairo',
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              color: StudioPalette.textSecondary,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),

          const SizedBox(height: 8),

          // Waveform bar + scrub transport slider + VU meter (60fps synchronized)
          Container(
            padding: const EdgeInsets.fromLTRB(8, 8, 8, 6),
            decoration: BoxDecoration(
              color: StudioPalette.surface,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: StudioPalette.border),
            ),
            child: ValueListenableBuilder<int>(
              valueListenable: _playheadFrameNotifier,
              builder: (_, __, ___) {
                final int liveQDurMs = audio.currentDurationMs;
                final Duration liveTotalDur = synth.isPlaying &&
                        synth.playbackDurationNotifier.value.inMilliseconds > 0
                    ? synth.playbackDurationNotifier.value
                    : (qariPlaying && liveQDurMs > 0
                        ? Duration(milliseconds: liveQDurMs)
                        : totalDur);
                final double liveDurSec = liveTotalDur.inMilliseconds > 0
                    ? liveTotalDur.inMilliseconds / 1000.0
                    : preset.durationSeconds;
                final double liveFrac =
                    (_smoothActiveProgress(liveDurSec) ?? activeProgress ?? 0.0)
                        .clamp(0.0, 1.0);
                final Duration liveCurPos = synth.isPlaying
                    ? synth.playbackPositionNotifier.value
                    : (qariPlaying
                        ? Duration(
                            milliseconds:
                                (liveFrac * liveTotalDur.inMilliseconds)
                                    .round())
                        : curPos);
                final double vuDb = _isAnyMicCapturing
                    ? _liveLevelCacheDb
                    : ((qariPlaying || synth.isPlaying) &&
                            preset.rmsEnvelopeDb.isNotEmpty
                        ? preset.rmsDbAtProgress(liveFrac)
                        : _liveLevelCacheDb);
                final double vuPeakDb = _isAnyMicCapturing
                    ? _peakHoldDb
                    : math.max(vuDb, -60.0);

                return Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox(
                      height: isDesktop ? 46 : 38,
                      width: double.infinity,
                      child: CustomPaint(
                        painter: DawWaveformStripPainter(
                          bars: waveformBars,
                          progress: liveFrac,
                          referenceCurve: preset.curveSemitones,
                          hasActiveReference: _hasActiveReference,
                          seedKey: _selectedOfflineClip?.id ??
                              '${preset.id}_${_selectedMaqam.name}',
                          abLoopStart: synth.loopStartFracNotifier.value,
                          abLoopEnd: synth.loopEndFracNotifier.value,
                        ),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        InkWell(
                          onTap: () => unawaited(_toggleListenReference()),
                          borderRadius: BorderRadius.circular(6),
                          child: Padding(
                            padding: const EdgeInsets.all(4),
                            child: Icon(
                              _isAnyReferencePlaying
                                  ? Icons.pause_rounded
                                  : Icons.play_arrow_rounded,
                              size: 18,
                              color: StudioPalette.textPrimary,
                            ),
                          ),
                        ),
                        Expanded(
                          child: SliderTheme(
                            data: SliderTheme.of(context).copyWith(
                              trackHeight: 2.5,
                              thumbShape: const RoundSliderThumbShape(
                                  enabledThumbRadius: 5.5),
                              overlayShape: const RoundSliderOverlayShape(
                                  overlayRadius: 11),
                            ),
                            child: Slider(
                              value: liveFrac,
                              activeColor: StudioPalette.goldGlow,
                              inactiveColor: StudioPalette.border,
                              onChanged: (v) {
                                setState(() => _scrubPreviewFrac = v);
                                if (synth.isPlaying) {
                                  unawaited(synth.seekFraction(v));
                                } else if (_isQariAudioActive &&
                                    liveTotalDur.inMilliseconds > 0) {
                                  final targetMs =
                                      (v * liveTotalDur.inMilliseconds).round();
                                  _lastRawQariPosMs = targetMs;
                                  _lastQariPosSec = targetMs / 1000.0;
                                  _lastQariPosAt = DateTime.now();
                                  unawaited(
                                    QuranAudioService.instance
                                        .seek(Duration(milliseconds: targetMs)),
                                  );
                                }
                              },
                            ),
                          ),
                        ),
                        Text(
                          '${_formatMmSs(liveCurPos)} / ${_formatMmSs(liveTotalDur)}',
                          style: const TextStyle(
                            fontFamily: 'cairo',
                            fontSize: 10.2,
                            fontWeight: FontWeight.w700,
                            color: StudioPalette.textSecondary,
                          ),
                        ),
                        const SizedBox(width: 5),
                        _abLoopChip(),
                        if (!isDesktop) ...[
                          const SizedBox(width: 4),
                          _speedMenuChip(),
                        ],
                      ],
                    ),
                    if (!isDesktop) ...[
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          const Text(
                            'VU',
                            style: TextStyle(
                              fontFamily: 'cairo',
                              fontSize: 9,
                              fontWeight: FontWeight.w800,
                              color: StudioPalette.textMuted,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: SizedBox(
                              height: 14,
                              child: CustomPaint(
                                painter: DawVuMeterPainter(
                                  levelDb: vuDb,
                                  peakHoldDb: vuPeakDb,
                                  showScale: false,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  // ===========================================================================
  // ANALYZE TAB (SCORE /10, COMPARISON GRAPH, REPLAY & TIMESTAMPED NOTES)
  // ===========================================================================

  Widget _buildAnalyzeTab({required bool isDesktop}) {
    final analyzer = PitchMaqamAnalyzer.instance;
    final synth = MaqamToneSynthesizer.instance;
    final preset = _currentPreset;
    final liveResult = analyzer.analyzeAgainst(_selectedMaqam, preset: preset);
    final take = _inspectedTake;

    final bool usingSavedTake = liveResult.userCurve.length < 4 && take != null;
    final int overallPct =
        usingSavedTake ? take.overallScorePct : liveResult.overallScorePct;
    final int intervalPct =
        usingSavedTake ? take.intervalAccuracyPct : liveResult.intervalAccuracyPct;
    final int shapePct =
        usingSavedTake ? take.similarityPct : liveResult.similarityPct;
    final int breathPct =
        usingSavedTake ? take.stabilityVibratoPct : liveResult.stabilityVibratoPct;
    final List<double> userCurve =
        usingSavedTake ? take.curveSemitones : liveResult.userCurve;
    final String score10 = (overallPct / 10.0).toStringAsFixed(1);
    final notes = analyzer.notesForPreset(preset.id);

    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          colors: [Color(0xFFECFDF5), Color(0xFFF0F9FF), Color(0xFFF8FAFC)],
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
        ),
      ),
      child: ListView(
        padding: EdgeInsets.all(isDesktop ? 16 : 12),
        children: [
          // 1. Score / 10 Colorful Hero Card
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [
                  Color(0xFF10B981),
                  Color(0xFF0D9488),
                  Color(0xFF0284C7),
                ],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(20),
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFF0D9488).withValues(alpha: 0.28),
                  blurRadius: 16,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 15, vertical: 10),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(16),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.14),
                            blurRadius: 10,
                            offset: const Offset(0, 4),
                          ),
                        ],
                      ),
                      child: Column(
                        children: [
                          Text(
                            score10,
                            style: const TextStyle(
                              fontFamily: 'cairo',
                              fontSize: 28,
                              fontWeight: FontWeight.w900,
                              color: Color(0xFF0D9488),
                              height: 1.0,
                            ),
                          ),
                          const Text(
                            '/ 10',
                            style: TextStyle(
                              fontFamily: 'cairo',
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                              color: StudioPalette.textMuted,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            usingSavedTake
                                ? 'Take: ${take.presetTitle}'
                                : 'Live Session: ${preset.title(_isId)}',
                            style: const TextStyle(
                              fontFamily: 'cairo',
                              fontSize: 13.5,
                              fontWeight: FontWeight.w900,
                              color: Colors.white,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              _metricBadge(
                                  'Interval $intervalPct%', Colors.white),
                              _metricBadge(
                                  'Cengkok $shapePct%', const Color(0xFFFDE047)),
                              _metricBadge(
                                  'Napas $breathPct%', const Color(0xFFA7F3D0)),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                if (liveResult.coachingHints.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.28),
                      ),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(Icons.tips_and_updates_rounded,
                            size: 16, color: Color(0xFFFDE047)),
                        const SizedBox(width: 7),
                        Expanded(
                          child: Text(
                            liveResult.coachingHints.first,
                            style: const TextStyle(
                              fontFamily: 'cairo',
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        const SizedBox(height: 12),

        // 2. Pitch Comparison Overlay Graph + Replay Transport
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: const Color(0xFF0EA5E9).withValues(alpha: 0.24),
            ),
            boxShadow: [
              BoxShadow(
                color: const Color(0xFF0284C7).withValues(alpha: 0.08),
                blurRadius: 14,
                offset: const Offset(0, 5),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                runSpacing: 6,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 32,
                        height: 32,
                        decoration: BoxDecoration(
                          gradient: const LinearGradient(
                            colors: [Color(0xFF0EA5E9), Color(0xFF2563EB)],
                          ),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: const Icon(Icons.show_chart_rounded,
                            size: 18, color: Colors.white),
                      ),
                      const SizedBox(width: 8),
                      const Text(
                        'Pitch Comparison',
                        style: TextStyle(
                          fontFamily: 'cairo',
                          fontSize: 13,
                          fontWeight: FontWeight.w900,
                          color: StudioPalette.textPrimary,
                        ),
                      ),
                    ],
                  ),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _legendPill('Reference', StudioPalette.gold),
                      const SizedBox(width: 8),
                      _legendPill('Your Voice', StudioPalette.cyan),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 10),
              ClipRRect(
                borderRadius: BorderRadius.circular(14),
                child: SizedBox(
                  height: isDesktop ? 210 : 170,
                  child: CustomPaint(
                    painter: DawComparePitchPainter(
                      referenceCurve: preset.curveSemitones,
                      userCurve: userCurve,
                      playbackProgress: synth.isPlaying
                          ? synth.playbackProgressNotifier.value
                          : null,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF2563EB),
                        foregroundColor: Colors.white,
                        elevation: 0,
                        padding: const EdgeInsets.symmetric(vertical: 11),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      onPressed: (userCurve.length >= 3 ||
                              analyzer.hasRecordedTakeAudio)
                          ? () => unawaited(
                                _replayActiveOrTakeAudio(
                                    take: usingSavedTake ? take : null),
                              )
                          : null,
                      icon: Icon(
                        synth.isPlaying
                            ? Icons.stop_rounded
                            : Icons.play_arrow_rounded,
                        size: 18,
                      ),
                      label: Text(
                        synth.isPlaying ? 'Stop Replay' : 'Play My Voice',
                        style: const TextStyle(
                          fontFamily: 'cairo',
                          fontSize: 12,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFF0D9488),
                      backgroundColor: const Color(0xFFECFDF5),
                      side: const BorderSide(color: Color(0xFF6EE7B7)),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 11),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    onPressed: () {
                      PitchMaqamAnalyzer.instance.reset();
                      setState(() {
                        _inspectedTake = null;
                        _sessionStatusText = null;
                        _activeTab = PracticeStudioTab.studio;
                      });
                    },
                    icon: const Icon(Icons.refresh_rounded, size: 17),
                    label: const Text(
                      'Try Again',
                      style: TextStyle(
                        fontFamily: 'cairo',
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),

        // 3. Timestamped Notes on this clip
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: const Color(0xFFF59E0B).withValues(alpha: 0.28),
            ),
            boxShadow: [
              BoxShadow(
                color: const Color(0xFFD97706).withValues(alpha: 0.08),
                blurRadius: 14,
                offset: const Offset(0, 5),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Container(
                    width: 32,
                    height: 32,
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: [Color(0xFFF59E0B), Color(0xFFEA580C)],
                      ),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(Icons.bookmark_rounded,
                        size: 17, color: Colors.white),
                  ),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Text(
                      'Notes on this clip',
                      style: TextStyle(
                        fontFamily: 'cairo',
                        fontSize: 13,
                        fontWeight: FontWeight.w900,
                        color: StudioPalette.textPrimary,
                      ),
                    ),
                  ),
                  FilledButton.tonalIcon(
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFFFFFBEB),
                      foregroundColor: const Color(0xFFB45309),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 11, vertical: 6),
                      minimumSize: Size.zero,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    onPressed: () => unawaited(
                      _openAddNoteDialog(
                        preset,
                        synth.isPlaying
                            ? synth.playbackProgressNotifier.value
                            : 0.5,
                      ),
                    ),
                    icon: const Icon(Icons.add_rounded, size: 16),
                    label: const Text(
                      '+ Add note',
                      style: TextStyle(
                        fontFamily: 'cairo',
                        fontSize: 11.5,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                ],
              ),
              if (notes.isEmpty)
                const Padding(
                  padding: EdgeInsets.only(top: 8),
                  child: Text(
                    'Belum ada catatan. Tambahkan tanda napas atau cengkok pada momen sulit.',
                    style: TextStyle(
                      fontFamily: 'cairo',
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: StudioPalette.textSecondary,
                    ),
                  ),
                )
              else
                for (final n in notes)
                  Container(
                    margin: const EdgeInsets.only(top: 6),
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                    decoration: BoxDecoration(
                      color: StudioPalette.bgCanvas,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: StudioPalette.border),
                    ),
                    child: Row(
                      children: [
                        Text(
                          '${n.timeSec.toStringAsFixed(1)}s',
                          style: const TextStyle(
                            fontFamily: 'cairo',
                            fontSize: 10.5,
                            fontWeight: FontWeight.w800,
                            color: StudioPalette.gold,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            n.text,
                            style: const TextStyle(
                              fontFamily: 'cairo',
                              fontSize: 11.5,
                              color: StudioPalette.textPrimary,
                            ),
                          ),
                        ),
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          onPressed: () => unawaited(analyzer.deleteClipNote(n.id)),
                          icon: const Icon(Icons.close_rounded,
                              size: 15, color: StudioPalette.textMuted),
                        ),
                      ],
                    ),
                  ),
            ],
          ),
        ),
      ],
      ),
    );
  }

  // ===========================================================================
  // LIBRARY TAB (8 MAQAMS + 32 OFFLINE MAQAM-478 CLIPS + QARI + PRACTICE BTN)
  // ===========================================================================

  Widget _buildLibraryTab({required bool isDesktop}) {
    final analyzer = PitchMaqamAnalyzer.instance;
    final synth = MaqamToneSynthesizer.instance;
    final audio = QuranAudioService.instance;
    final bool isOfflinePlaying =
        synth.isPlaying && synth.activeAssetIdNotifier.value != null;
    final bool isQariPlaying = audio.isPlayingNotifier.value;

    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          colors: [Color(0xFFFFFBEB), Color(0xFFF0F9FF), Color(0xFFECFDF5)],
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
        ),
      ),
      child: ListView(
        padding: EdgeInsets.fromLTRB(
          isDesktop ? 18 : 13,
          13,
          isDesktop ? 18 : 13,
          24,
        ),
        children: [
          // Colorful Library Hero Banner
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [
                  Color(0xFFF59E0B),
                  Color(0xFFEA580C),
                  Color(0xFFEC4899),
                ],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(20),
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFFEA580C).withValues(alpha: 0.26),
                  blurRadius: 15,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
            child: Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(14),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.12),
                        blurRadius: 8,
                        offset: const Offset(0, 3),
                      ),
                    ],
                  ),
                  child: const Icon(
                    Icons.library_music_rounded,
                    size: 24,
                    color: Color(0xFFEA580C),
                  ),
                ),
                const SizedBox(width: 11),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Pustaka 7 Maqam Tilawah',
                        style: TextStyle(
                          fontFamily: 'cairo',
                          fontSize: 14,
                          fontWeight: FontWeight.w900,
                          color: Colors.white,
                        ),
                      ),
                      Text(
                        'Ketuk not ¼ nada, putar 32 klip offline Maqam-478, atau langsung Latih di Studio',
                        style: TextStyle(
                          fontFamily: 'cairo',
                          fontSize: 10.8,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFFFFF7ED),
                          height: 1.3,
                        ),
                      ),
                    ],
                  ),
                ),
                if (isOfflinePlaying || isQariPlaying) ...[
                  const SizedBox(width: 6),
                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.white,
                      foregroundColor: StudioPalette.recordRed,
                      elevation: 0,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 6),
                      minimumSize: Size.zero,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    onPressed: () {
                      unawaited(synth.stop());
                      unawaited(audio.stop());
                    },
                    icon: const Icon(Icons.stop_rounded, size: 16),
                    label: const Text(
                      'Stop',
                      style: TextStyle(
                          fontFamily: 'cairo', fontWeight: FontWeight.w900),
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 10),
          // Optional Extra Pack (478 clips via user's own CDN — zero AAB bloat)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [Color(0xFFECFDF5), Color(0xFFE0F2FE)],
              ),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: const Color(0xFF10B981).withValues(alpha: 0.35),
              ),
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFF0D9488).withValues(alpha: 0.08),
                  blurRadius: 10,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: Row(
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [Color(0xFF10B981), Color(0xFF0EA5E9)],
                    ),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(
                    Icons.cloud_download_rounded,
                    size: 20,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(width: 10),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Paket Ekstra 478 Klip (Opsional • CDN Sendiri)',
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: 'cairo',
                          fontSize: 11.5,
                          fontWeight: FontWeight.w900,
                          color: StudioPalette.textPrimary,
                        ),
                      ),
                      Text(
                        '32 klip aktif offline di AAB • 478 katalog penuh via CDN Anda',
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: 'cairo',
                          fontSize: 10,
                          fontWeight: FontWeight.w600,
                          color: StudioPalette.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF0D9488),
                    foregroundColor: Colors.white,
                    elevation: 0,
                    padding: const EdgeInsets.symmetric(
                        horizontal: 13, vertical: 8),
                    minimumSize: Size.zero,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  onPressed: () => unawaited(_openExtraPackSheet()),
                  child: const Text(
                    'Buka',
                    style: TextStyle(
                      fontFamily: 'cairo',
                      fontSize: 11.5,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          for (final m in TilawahMaqam.values) ...[
            _buildDarkMaqamCard(m, analyzer),
            const SizedBox(height: 10),
          ],
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: StudioPalette.border),
            ),
            child: const Text(
              'Audio contoh offline: Dataset terbuka Maqam-478 (Shahriar & Tariq, 2021 — Figshare, Apache-2.0 / CC-BY).',
              style: TextStyle(
                fontFamily: 'cairo',
                fontSize: 10,
                color: StudioPalette.textSecondary,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDarkMaqamCard(TilawahMaqam m, PitchMaqamAnalyzer analyzer) {
    final entry = PitchMaqamAnalyzer.libraryEntryFor(m);
    final degrees =
        PitchMaqamAnalyzer.maqamScaleDegrees[m] ?? const [0.0, 2.0, 3.0, 5.0];
    final accent = Color(entry.accentColorHex);
    final expanded = _expandedLibraryMaqam == m;
    final synth = MaqamToneSynthesizer.instance;
    final activeId = synth.activeAssetIdNotifier.value;
    final isLooping = synth.activeAssetLoopingNotifier.value;
    final pos = synth.playbackPositionNotifier.value;
    final dur = synth.playbackDurationNotifier.value;

    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: expanded
              ? accent.withValues(alpha: 0.75)
              : accent.withValues(alpha: 0.24),
          width: expanded ? 1.6 : 1.1,
        ),
        boxShadow: [
          BoxShadow(
            color: accent.withValues(alpha: expanded ? 0.16 : 0.07),
            blurRadius: expanded ? 18 : 12,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: () => setState(() => _expandedLibraryMaqam = m),
            child: Row(
              children: [
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [accent, accent.withValues(alpha: 0.78)],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    borderRadius: BorderRadius.circular(11),
                    boxShadow: [
                      BoxShadow(
                        color: accent.withValues(alpha: 0.28),
                        blurRadius: 7,
                        offset: const Offset(0, 3),
                      ),
                    ],
                  ),
                  child: const Icon(
                    Icons.music_note_rounded,
                    color: Colors.white,
                    size: 18,
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(9),
                  ),
                  child: Text(
                    PitchMaqamAnalyzer.maqamName(m),
                    style: TextStyle(
                      fontFamily: 'cairo',
                      fontSize: 12.2,
                      fontWeight: FontWeight.w900,
                      color: accent,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    PitchMaqamAnalyzer.maqamArabicName(m),
                    textDirection: TextDirection.rtl,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontFamily: 'HafsSmart',
                      fontSize: 15,
                      color: StudioPalette.textPrimary,
                    ),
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
                            color: const Color(0xFFECFDF5),
                            borderRadius: BorderRadius.circular(7),
                            border: Border.all(
                              color: const Color(0xFF6EE7B7),
                            ),
                          ),
                          child: Text(
                            '${entry.offlineClips.length} Klip',
                            style: const TextStyle(
                              fontFamily: 'cairo',
                              fontSize: 9.2,
                              fontWeight: FontWeight.w900,
                              color: Color(0xFF047857),
                            ),
                          ),
                        ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF1F5F9),
                          borderRadius: BorderRadius.circular(7),
                        ),
                        child: Text(
                          entry.moodId.split('•').first.trim(),
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontFamily: 'cairo',
                            fontSize: 9.2,
                            fontWeight: FontWeight.w800,
                            color: StudioPalette.textSecondary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 4),
                Container(
                  width: 24,
                  height: 24,
                  decoration: BoxDecoration(
                    color: expanded
                        ? accent.withValues(alpha: 0.14)
                        : const Color(0xFFF1F5F9),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    expanded
                        ? Icons.keyboard_arrow_up_rounded
                        : Icons.keyboard_arrow_down_rounded,
                    size: 16,
                    color: expanded ? accent : StudioPalette.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Text(
            '${entry.moodId} — ${entry.quranicUsageId}',
            style: const TextStyle(
              fontFamily: 'cairo',
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: StudioPalette.textSecondary,
              height: 1.35,
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (int i = 0; i < degrees.length; i++)
                Builder(builder: (_) {
                  final deg = degrees[i];
                  final isQt = (deg * 2).round() % 2 != 0;
                  final tapped =
                      _tappedDegreeMaqam == m && _tappedDegreeIndex == i;
                  final lbl = i < entry.degreeLabels.length
                      ? entry.degreeLabels[i]
                      : '+${deg.toStringAsFixed(1)}';
                  return GestureDetector(
                    onTap: () => unawaited(_playDegreeTap(m, i)),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 140),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 9, vertical: 4.5),
                      decoration: BoxDecoration(
                        color: tapped
                            ? accent
                            : (isQt
                                ? const Color(0xFFE0F2FE)
                                : const Color(0xFFF8FAFC)),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: tapped
                              ? accent
                              : (isQt
                                  ? const Color(0xFF38BDF8)
                                  : StudioPalette.border),
                        ),
                      ),
                      child: Text(
                        '$lbl (${deg == 0 ? "0" : (isQt ? "+${deg.toStringAsFixed(1)}¼" : "+${deg.round()}")})',
                        style: TextStyle(
                          fontFamily: 'cairo',
                          fontSize: 10.2,
                          fontWeight: FontWeight.w800,
                          color: tapped
                              ? Colors.white
                              : (isQt
                                  ? const Color(0xFF0369A1)
                                  : StudioPalette.textPrimary),
                        ),
                      ),
                    ),
                  );
                }),
            ],
          ),
          if (expanded) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: accent,
                      backgroundColor: accent.withValues(alpha: 0.08),
                      side: BorderSide(color: accent.withValues(alpha: 0.45)),
                      padding: const EdgeInsets.symmetric(vertical: 11),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    onPressed: () {
                      setState(() => _selectedMaqam = m);
                      unawaited(
                        synth.playCurve(
                          curveSemitones: const [],
                          tonicHz: analyzer.effectiveGuideTonicHz(m),
                          durationSeconds: 3.5,
                          speed: _playbackSpeed,
                          asScaleSteps: true,
                          scaleMaqam: m,
                        ),
                      );
                    },
                    icon: const Icon(Icons.volume_up_rounded, size: 17),
                    label: Text(
                      'Sullam (${_formatSpeed(_playbackSpeed)})',
                      style: const TextStyle(
                        fontFamily: 'cairo',
                        fontSize: 11.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: accent,
                      foregroundColor: Colors.white,
                      elevation: 0,
                      padding: const EdgeInsets.symmetric(vertical: 11),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    onPressed: () {
                      PitchMaqamAnalyzer.instance.reset();
                      unawaited(QuranAudioService.instance.stop());
                      setState(() {
                        _selectedMaqam = m;
                        _activeRemotePreset = null;
                        _selectedOfflineClip = null;
                        _selectedExtraClip = null;
                        _useSelectedSurahAudio = false;
                        _studioLoopEndAyah = null;
                        _hasActiveReference = true;
                        _activeTab = PracticeStudioTab.studio;
                      });
                    },
                    icon: const Icon(Icons.graphic_eq_rounded, size: 17),
                    label: const Text(
                      'Latih di Studio',
                      style: TextStyle(
                        fontFamily: 'cairo',
                        fontSize: 11.5,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            if (entry.offlineClips.isNotEmpty) ...[
              Row(
                children: [
                  Icon(Icons.library_music_rounded, size: 15, color: accent),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'Contoh Tilawah Offline (Maqam-478 • ${entry.offlineClips.length} Klip)',
                      style: const TextStyle(
                        fontFamily: 'cairo',
                        fontSize: 11,
                        fontWeight: FontWeight.w900,
                        color: StudioPalette.textPrimary,
                      ),
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 7, vertical: 2),
                    decoration: BoxDecoration(
                      color: const Color(0xFFECFDF5),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: const Color(0xFF6EE7B7)),
                    ),
                    child: const Text(
                      'OFFLINE',
                      style: TextStyle(
                        fontFamily: 'cairo',
                        fontSize: 8.8,
                        fontWeight: FontWeight.w900,
                        color: Color(0xFF047857),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 7),
              for (final clip in entry.offlineClips)
                Builder(builder: (_) {
                  final active = synth.isPlaying && activeId == clip.id;
                  final looping = active && isLooping;
                  final prog =
                      synth.playbackProgressNotifier.value.clamp(0.0, 1.0);
                  return Container(
                    margin: const EdgeInsets.only(bottom: 7),
                    padding: const EdgeInsets.fromLTRB(10, 8, 8, 8),
                    decoration: BoxDecoration(
                      color: active
                          ? accent.withValues(alpha: 0.12)
                          : const Color(0xFFF8FAFC),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: active ? accent : StudioPalette.border,
                      ),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Row(
                          children: [
                            Container(
                              width: 30,
                              height: 30,
                              decoration: BoxDecoration(
                                color: accent.withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(9),
                              ),
                              child: Icon(
                                active
                                    ? Icons.graphic_eq_rounded
                                    : Icons.audiotrack_rounded,
                                size: 16,
                                color: accent,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    _isId ? clip.labelId : clip.labelEn,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontFamily: 'cairo',
                                      fontSize: 11.2,
                                      fontWeight: FontWeight.w900,
                                      color: StudioPalette.textPrimary,
                                    ),
                                  ),
                                  Text(
                                    _isId ? clip.styleTagId : clip.styleTagEn,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontFamily: 'cairo',
                                      fontSize: 9.8,
                                      fontWeight: FontWeight.w600,
                                      color: StudioPalette.textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            IconButton(
                              visualDensity: VisualDensity.compact,
                              constraints: const BoxConstraints(
                                  minWidth: 34, minHeight: 34),
                              padding: EdgeInsets.zero,
                              onPressed: () => unawaited(
                                _playOfflineMaqamClip(clip, loop: false),
                              ),
                              icon: Icon(
                                active && !looping
                                    ? Icons.stop_circle_rounded
                                    : Icons.play_circle_fill_rounded,
                                size: 24,
                                color: accent,
                              ),
                            ),
                            IconButton(
                              visualDensity: VisualDensity.compact,
                              constraints: const BoxConstraints(
                                  minWidth: 32, minHeight: 32),
                              padding: EdgeInsets.zero,
                              onPressed: () => unawaited(
                                _playOfflineMaqamClip(clip, loop: true),
                              ),
                              icon: Icon(
                                Icons.repeat_one_rounded,
                                size: 19,
                                color: looping ? accent : StudioPalette.sky,
                              ),
                            ),
                            IconButton(
                              visualDensity: VisualDensity.compact,
                              constraints: const BoxConstraints(
                                  minWidth: 32, minHeight: 32),
                              padding: EdgeInsets.zero,
                              tooltip: 'Pakai di Studio',
                              onPressed: () {
                                PitchMaqamAnalyzer.instance.reset();
                                unawaited(QuranAudioService.instance.stop());
                                setState(() {
                                  _selectedMaqam = m;
                                  _selectedOfflineClip = clip;
                                  _selectedExtraClip = null;
                                  _activeRemotePreset = null;
                                  _useSelectedSurahAudio = false;
                                  _studioLoopEndAyah = null;
                                  _hasActiveReference = true;
                                  _activeTab = PracticeStudioTab.studio;
                                });
                                if (clip.id ==
                                    PitchMaqamAnalyzer.defaultStudioClip.id) {
                                  unawaited(_loadAyahStripVerses(
                                      surahOverride: 44,
                                      startAyahOverride: 16));
                                }
                              },
                              icon: const Icon(
                                Icons.mic_rounded,
                                size: 17,
                                color: StudioPalette.textSecondary,
                              ),
                            ),
                          ],
                        ),
                        if (active)
                          Row(
                            children: [
                              Expanded(
                                child: SliderTheme(
                                  data: SliderTheme.of(context).copyWith(
                                    trackHeight: 2.5,
                                    thumbShape: const RoundSliderThumbShape(
                                        enabledThumbRadius: 5),
                                    overlayShape:
                                        const RoundSliderOverlayShape(
                                            overlayRadius: 10),
                                  ),
                                  child: Slider(
                                    value: prog,
                                    activeColor: accent,
                                    inactiveColor:
                                        accent.withValues(alpha: 0.25),
                                    onChanged: (v) =>
                                        unawaited(synth.seekFraction(v)),
                                  ),
                                ),
                              ),
                              Text(
                                '${_formatMmSs(pos)} / ${_formatMmSs(dur)}',
                                style: const TextStyle(
                                  fontFamily: 'cairo',
                                  fontSize: 9.2,
                                  color: StudioPalette.textSecondary,
                                ),
                              ),
                            ],
                          ),
                      ],
                    ),
                  );
                }),
            ],
            const SizedBox(height: 4),
            const Text(
              'Contoh Qari Online (EveryAyah)',
              style: TextStyle(
                fontFamily: 'cairo',
                fontSize: 10,
                fontWeight: FontWeight.w700,
                color: StudioPalette.textSecondary,
              ),
            ),
            const SizedBox(height: 4),
            for (final clip in entry.qariClips)
              Container(
                margin: const EdgeInsets.only(bottom: 5),
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                decoration: BoxDecoration(
                  color: StudioPalette.bgCanvas,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: StudioPalette.border),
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
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontFamily: 'cairo',
                              fontSize: 10.5,
                              fontWeight: FontWeight.w800,
                              color: StudioPalette.textPrimary,
                            ),
                          ),
                          Text(
                            clip.noteId,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontFamily: 'cairo',
                              fontSize: 9.5,
                              color: StudioPalette.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      onPressed: () =>
                          unawaited(_playQariExample(clip, abLoop: false)),
                      icon: Icon(Icons.play_circle_fill_rounded,
                          size: 20, color: accent),
                    ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      onPressed: () =>
                          unawaited(_playQariExample(clip, abLoop: true)),
                      icon: const Icon(Icons.repeat_rounded,
                          size: 18, color: StudioPalette.sky),
                    ),
                  ],
                ),
              ),
          ],
        ],
      ),
    );
  }

  // ===========================================================================
  // HISTORY TAB (SAVED TAKES REPLAY, ANALYZE, SHARE & DELETE)
  // ===========================================================================

  Widget _buildHistoryTab({required bool isDesktop}) {
    final analyzer = PitchMaqamAnalyzer.instance;
    final takes = analyzer.practiceHistory;

    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          colors: [Color(0xFFFDF2F8), Color(0xFFF5F3FF), Color(0xFFF0F9FF)],
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
        ),
      ),
      child: ListView(
        padding: EdgeInsets.all(isDesktop ? 16 : 13),
        children: [
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [Color(0xFFEC4899), Color(0xFFE11D48), Color(0xFF7C3AED)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(20),
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFFEC4899).withValues(alpha: 0.25),
                  blurRadius: 15,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
            child: Row(
              children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(13),
                  ),
                  child: const Icon(Icons.history_rounded,
                      size: 22, color: Color(0xFFE11D48)),
                ),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Practice History (${takes.length})',
                        style: const TextStyle(
                          fontFamily: 'cairo',
                          fontSize: 14.5,
                          fontWeight: FontWeight.w900,
                          color: Colors.white,
                        ),
                      ),
                      const Text(
                        'Riwayat skor tilawah & progres latihan Maqam Anda',
                        style: TextStyle(
                          fontFamily: 'cairo',
                          fontSize: 10.8,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFFFCE7F3),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          if (takes.isEmpty)
            Container(
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: StudioPalette.border),
                boxShadow: [
                  BoxShadow(
                    color: const Color(0xFF0F172A).withValues(alpha: 0.05),
                    blurRadius: 14,
                    offset: const Offset(0, 5),
                  ),
                ],
              ),
              child: Column(
                children: [
                  Container(
                    width: 60,
                    height: 60,
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: [Color(0xFF0EA5E9), Color(0xFF6366F1)],
                      ),
                      borderRadius: BorderRadius.circular(20),
                      boxShadow: [
                        BoxShadow(
                          color: const Color(0xFF6366F1).withValues(alpha: 0.28),
                          blurRadius: 12,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: const Icon(Icons.mic_rounded,
                        size: 30, color: Colors.white),
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Belum ada rekaman latihan tersimpan. Tekan RECORD TAKE di tab Studio untuk mulai.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontFamily: 'cairo',
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: StudioPalette.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 14),
                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF2563EB),
                      foregroundColor: Colors.white,
                      elevation: 0,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 20, vertical: 11),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    onPressed: () =>
                        setState(() => _activeTab = PracticeStudioTab.studio),
                    icon: const Icon(Icons.graphic_eq_rounded, size: 17),
                    label: const Text(
                      'Buka Studio',
                      style: TextStyle(
                          fontFamily: 'cairo', fontWeight: FontWeight.w900),
                    ),
                  ),
                ],
              ),
            )
          else
            for (final take in takes)
              Container(
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: StudioPalette.border),
                  boxShadow: [
                    BoxShadow(
                      color: const Color(0xFF0F172A).withValues(alpha: 0.05),
                      blurRadius: 10,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 7),
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          colors: [Color(0xFF10B981), Color(0xFF0D9488)],
                        ),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        '${(take.overallScorePct / 10.0).toStringAsFixed(1)}/10',
                        style: const TextStyle(
                          fontFamily: 'cairo',
                          fontSize: 12.5,
                          fontWeight: FontWeight.w900,
                          color: Colors.white,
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
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontFamily: 'cairo',
                            fontSize: 11.5,
                            fontWeight: FontWeight.w800,
                            color: StudioPalette.textPrimary,
                          ),
                        ),
                        Text(
                          '${take.durationSec.toStringAsFixed(1)}s • Qarar ${take.tonicHz.round()} Hz',
                          style: const TextStyle(
                            fontFamily: 'cairo',
                            fontSize: 10,
                            color: StudioPalette.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    tooltip: 'Putar Rekaman',
                    onPressed: () =>
                        unawaited(_replayActiveOrTakeAudio(take: take)),
                    icon: const Icon(Icons.play_arrow_rounded,
                        size: 20, color: StudioPalette.cyan),
                  ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    tooltip: 'Analyze',
                    onPressed: () => setState(() {
                      _inspectedTake = take;
                      _selectedMaqam = take.maqam;
                      _activeTab = PracticeStudioTab.analyze;
                    }),
                    icon: const Icon(Icons.bar_chart_rounded,
                        size: 18, color: StudioPalette.sky),
                  ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    tooltip: 'Bagikan',
                    onPressed: () => unawaited(_shareHistoryTake(take)),
                    icon: const Icon(Icons.share_rounded,
                        size: 17, color: StudioPalette.textSecondary),
                  ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    tooltip: 'Hapus',
                    onPressed: () => unawaited(analyzer.deleteTake(take.id)),
                    icon: const Icon(Icons.delete_outline_rounded,
                        size: 17, color: StudioPalette.recordRed),
                  ),
                ],
              ),
            ),
      ],
      ),
    );
  }

  // ===========================================================================
  // MODALS & TOOLS SHEET (CHOOSE REFERENCE, UPLOAD AUDIO, TUNER/DRILL/RANGE, HELP)
  // ===========================================================================

  Future<void> _openTakeResultSheet(
    NaghamTakeRecord take, {
    int initialTab = 0,
  }) async {
    if (!mounted) return;
    final analyzer = PitchMaqamAnalyzer.instance;
    final preset = _currentPreset;
    final liveResult = analyzer.analyzeAgainst(_selectedMaqam, preset: preset);
    int activeSubTab = initialTab;

    final double score10Num = take.overallScorePct / 10.0;
    final String score10 = score10Num.toStringAsFixed(1);
    final Color scoreColor = score10Num >= 8.0
        ? StudioPalette.accEmerald
        : (score10Num >= 6.0 ? StudioPalette.accAmber : StudioPalette.accCoral);

    final List<double> trendScores = analyzer.historyNotifier.value
        .where((t) => t.presetId == take.presetId)
        .take(10)
        .map((t) => t.overallScorePct / 10.0)
        .toList()
        .reversed
        .toList();

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: StudioPalette.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (dlgCtx) => StatefulBuilder(
        builder: (ctx, setSheet) {
          final notes = analyzer.notesForPreset(preset.id);
          return SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: Container(
                      width: 38,
                      height: 4,
                      decoration: BoxDecoration(
                        color: StudioPalette.border,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      const Icon(Icons.emoji_events_rounded,
                          size: 18, color: StudioPalette.goldGlow),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          take.presetTitle,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontFamily: 'cairo',
                            fontSize: 13.5,
                            fontWeight: FontWeight.w800,
                            color: StudioPalette.textPrimary,
                          ),
                        ),
                      ),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        onPressed: () => Navigator.of(dlgCtx).pop(),
                        icon: const Icon(Icons.close_rounded,
                            color: StudioPalette.textSecondary),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  // 3 sub-tabs matching practice-studio.html: Score / Compare / Notes
                  Row(
                    children: [
                      for (final item in const [
                        (0, 'Score', Icons.workspace_premium_rounded),
                        (1, 'Compare', Icons.show_chart_rounded),
                        (2, 'Notes', Icons.note_alt_outlined),
                      ])
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 3),
                            child: InkWell(
                              onTap: () => setSheet(() => activeSubTab = item.$1),
                              borderRadius: BorderRadius.circular(8),
                              child: Container(
                                padding:
                                    const EdgeInsets.symmetric(vertical: 7),
                                decoration: BoxDecoration(
                                  color: activeSubTab == item.$1
                                      ? StudioPalette.surfaceElevated
                                      : StudioPalette.bgCanvas,
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(
                                    color: activeSubTab == item.$1
                                        ? StudioPalette.goldGlow
                                        : StudioPalette.border,
                                  ),
                                ),
                                child: Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Icon(
                                      item.$3,
                                      size: 14,
                                      color: activeSubTab == item.$1
                                          ? StudioPalette.goldGlow
                                          : StudioPalette.textSecondary,
                                    ),
                                    const SizedBox(width: 5),
                                    Text(
                                      item.$2,
                                      style: TextStyle(
                                        fontFamily: 'cairo',
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w800,
                                        color: activeSubTab == item.$1
                                            ? StudioPalette.goldGlow
                                            : StudioPalette.textSecondary,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),

                  if (activeSubTab == 0) ...[
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: StudioPalette.bgCanvas,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: StudioPalette.border),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    _isId ? 'Skor Anda' : 'Your Score',
                                    style: const TextStyle(
                                      fontFamily: 'cairo',
                                      fontSize: 11,
                                      color: StudioPalette.textSecondary,
                                    ),
                                  ),
                                  Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.baseline,
                                    textBaseline: TextBaseline.alphabetic,
                                    children: [
                                      Text(
                                        score10,
                                        style: TextStyle(
                                          fontFamily: 'cairo',
                                          fontSize: 34,
                                          fontWeight: FontWeight.w900,
                                          color: scoreColor,
                                          height: 1.0,
                                        ),
                                      ),
                                      const SizedBox(width: 4),
                                      const Text(
                                        '/ 10',
                                        style: TextStyle(
                                          fontFamily: 'cairo',
                                          fontSize: 14,
                                          fontWeight: FontWeight.w700,
                                          color: StudioPalette.textSecondary,
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                              const Spacer(),
                              if (trendScores.isNotEmpty)
                                Column(
                                  crossAxisAlignment: CrossAxisAlignment.end,
                                  children: [
                                    Text(
                                      _isId
                                          ? 'Tren Skor (${trendScores.length} take)'
                                          : 'Recent attempts (${trendScores.length})',
                                      style: const TextStyle(
                                        fontFamily: 'cairo',
                                        fontSize: 10,
                                        color: StudioPalette.textMuted,
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    SizedBox(
                                      width: 116,
                                      height: 34,
                                      child: CustomPaint(
                                        painter: DawScoreTrendPainter(
                                          scoresOutOf10: trendScores,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          Wrap(
                            spacing: 8,
                            runSpacing: 6,
                            children: [
                              _metricBadge(
                                'Interval ${take.intervalAccuracyPct}%',
                                StudioPalette.accEmerald,
                              ),
                              _metricBadge(
                                'Cengkok ${take.similarityPct}%',
                                StudioPalette.goldGlow,
                              ),
                              _metricBadge(
                                'Napas ${take.stabilityVibratoPct}%',
                                StudioPalette.sky,
                              ),
                            ],
                          ),
                          if (liveResult.coachingHints.isNotEmpty) ...[
                            const SizedBox(height: 10),
                            Text(
                              liveResult.coachingHints.first,
                              style: const TextStyle(
                                fontFamily: 'cairo',
                                fontSize: 11.2,
                                color: StudioPalette.textSecondary,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ] else if (activeSubTab == 1) ...[
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: StudioPalette.bgCanvas,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: StudioPalette.border),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          SizedBox(
                            height: 155,
                            child: CustomPaint(
                              painter: DawComparePitchPainter(
                                referenceCurve: preset.curveSemitones,
                                userCurve: take.curveSemitones,
                                playbackProgress: _scrubPreviewFrac,
                              ),
                            ),
                          ),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 10,
                            runSpacing: 4,
                            children: const [
                              _LegendDot(
                                  color: StudioPalette.gold, label: 'Referensi'),
                              _LegendDot(
                                  color: StudioPalette.accEmerald,
                                  label: '≤ 50¢ Pas'),
                              _LegendDot(
                                  color: StudioPalette.accAmber,
                                  label: '≤ 100¢ Dekat'),
                              _LegendDot(
                                  color: StudioPalette.accCoral,
                                  label: '> 100¢ Meleset'),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ] else ...[
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: StudioPalette.bgCanvas,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: StudioPalette.border),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  _isId
                                      ? 'Catatan Klip (${notes.length})'
                                      : 'Notes on this clip (${notes.length})',
                                  style: const TextStyle(
                                    fontFamily: 'cairo',
                                    fontSize: 12,
                                    fontWeight: FontWeight.w800,
                                    color: StudioPalette.textPrimary,
                                  ),
                                ),
                              ),
                              TextButton.icon(
                                onPressed: () async {
                                  await _openAddNoteDialog(
                                    preset,
                                    _scrubPreviewFrac ??
                                        MaqamToneSynthesizer
                                            .instance.playbackProgressNotifier.value,
                                  );
                                  setSheet(() {});
                                },
                                icon: const Icon(Icons.add_rounded, size: 15),
                                label: const Text(
                                  '+ Catatan di playhead',
                                  style: TextStyle(
                                      fontFamily: 'cairo', fontSize: 11),
                                ),
                              ),
                            ],
                          ),
                          if (notes.isEmpty)
                            const Text(
                              'Belum ada catatan. Tambahkan catatan pada bagian napas atau nada tinggi.',
                              style: TextStyle(
                                fontFamily: 'cairo',
                                fontSize: 11,
                                color: StudioPalette.textMuted,
                              ),
                            )
                          else
                            for (final n in notes.take(4))
                              ListTile(
                                dense: true,
                                contentPadding: EdgeInsets.zero,
                                leading: Text(
                                  _formatMmSs(
                                      Duration(seconds: n.timeSec.round())),
                                  style: const TextStyle(
                                    fontFamily: 'cairo',
                                    fontSize: 11,
                                    fontWeight: FontWeight.w800,
                                    color: StudioPalette.goldGlow,
                                  ),
                                ),
                                title: Text(
                                  n.text,
                                  style: const TextStyle(
                                    fontFamily: 'cairo',
                                    fontSize: 11.5,
                                    color: StudioPalette.textPrimary,
                                  ),
                                ),
                                trailing: IconButton(
                                  icon: const Icon(Icons.delete_outline,
                                      size: 16, color: StudioPalette.textMuted),
                                  onPressed: () async {
                                    await analyzer.deleteClipNote(n.id);
                                    setSheet(() {});
                                  },
                                ),
                              ),
                        ],
                      ),
                    ),
                  ],

                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          style: OutlinedButton.styleFrom(
                            foregroundColor: StudioPalette.textPrimary,
                            side: const BorderSide(color: StudioPalette.border),
                          ),
                          onPressed: () {
                            Navigator.of(dlgCtx).pop();
                            setState(
                                () => _activeTab = PracticeStudioTab.analyze);
                          },
                          child: const Text(
                            'Buka Analyze',
                            style: TextStyle(
                                fontFamily: 'cairo',
                                fontWeight: FontWeight.w700),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: StudioPalette.goldGlow,
                            foregroundColor: Colors.black,
                          ),
                          onPressed: () {
                            Navigator.of(dlgCtx).pop();
                            unawaited(_toggleRecordTake());
                          },
                          icon: const Icon(Icons.replay_rounded, size: 16),
                          label: const Text(
                            'Try Again',
                            style: TextStyle(
                                fontFamily: 'cairo',
                                fontWeight: FontWeight.w800),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Future<void> _openExtraPackSheet() async {
    final pack = MaqamExtraPackService.instance;
    unawaited(pack.init());
    if (!mounted) return;
    TilawahMaqam filterMaqam = _selectedMaqam;
    final urlCtrl = TextEditingController(text: pack.cdnBaseUrl);

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: StudioPalette.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (dlgCtx) => StatefulBuilder(
        builder: (ctx, setSheet) {
          return ListenableBuilder(
            listenable: Listenable.merge([
              pack.cdnBaseUrlNotifier,
              pack.catalogNotifier,
              pack.downloadedFilesNotifier,
              pack.isDownloadingNotifier,
              pack.downloadProgressNotifier,
              MaqamToneSynthesizer.instance.isPlayingNotifier,
              MaqamToneSynthesizer.instance.activeAssetIdNotifier,
            ]),
            builder: (ctx, _) {
              final items = pack.itemsForMaqam(filterMaqam);
              final downloadedCount =
                  items.where(pack.isClipDownloaded).length;
              final synth = MaqamToneSynthesizer.instance;
              final activeId = synth.activeAssetIdNotifier.value;

              return SizedBox(
                height: MediaQuery.of(ctx).size.height * 0.78,
                child: Column(
                  children: [
                    const SizedBox(height: 8),
                    Container(
                      width: 38,
                      height: 4,
                      decoration: BoxDecoration(
                        color: StudioPalette.border,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 10, 10, 6),
                      child: Row(
                        children: [
                          const Icon(Icons.cloud_download_outlined,
                              size: 18, color: StudioPalette.cyan),
                          const SizedBox(width: 8),
                          const Expanded(
                            child: Text(
                              'Paket Ekstra 478 Klip Maqam-478',
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontFamily: 'cairo',
                                fontSize: 14.5,
                                fontWeight: FontWeight.w800,
                                color: StudioPalette.textPrimary,
                              ),
                            ),
                          ),
                          IconButton(
                            onPressed: () => Navigator.of(dlgCtx).pop(),
                            icon: const Icon(Icons.close_rounded,
                                color: StudioPalette.textSecondary),
                          ),
                        ],
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      child: Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: StudioPalette.bgCanvas,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: StudioPalette.border),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            const Text(
                              'URL CDN / Storage Sendiri (opsional):',
                              style: TextStyle(
                                fontFamily: 'cairo',
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: StudioPalette.textPrimary,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Row(
                              children: [
                                Expanded(
                                  child: TextField(
                                    controller: urlCtrl,
                                    style: const TextStyle(fontSize: 11.5),
                                    decoration: const InputDecoration(
                                      hintText:
                                          'https://cdn.domainanda.com/maqam-clips',
                                      isDense: true,
                                      border: OutlineInputBorder(),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 6),
                                ElevatedButton(
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: StudioPalette.proBlue,
                                    foregroundColor: Colors.white,
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 10, vertical: 10),
                                  ),
                                  onPressed: () async {
                                    await pack.setCdnBaseUrl(urlCtrl.text);
                                    setSheet(() {});
                                    _showToast(pack.hasCdnUrl
                                        ? 'URL CDN disimpan!'
                                        : 'URL CDN dikosongkan.');
                                  },
                                  child: const Text('Simpan',
                                      style: TextStyle(fontSize: 11)),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      child: Row(
                        children: [
                          for (final m in TilawahMaqam.values)
                            Padding(
                              padding: const EdgeInsets.only(right: 6),
                              child: ChoiceChip(
                                label: Text(
                                  '${PitchMaqamAnalyzer.maqamName(m)} (${pack.itemsForMaqam(m).length})',
                                ),
                                selected: filterMaqam == m,
                                selectedColor:
                                    StudioPalette.cyan.withValues(alpha: 0.25),
                                backgroundColor: StudioPalette.bgCanvas,
                                labelStyle: TextStyle(
                                  fontFamily: 'cairo',
                                  fontSize: 10.5,
                                  color: filterMaqam == m
                                      ? StudioPalette.cyan
                                      : StudioPalette.textSecondary,
                                ),
                                onSelected: (_) =>
                                    setSheet(() => filterMaqam = m),
                              ),
                            ),
                        ],
                      ),
                    ),
                    if (!kIsWeb && pack.hasCdnUrl) ...[
                      Padding(
                        padding: const EdgeInsets.fromLTRB(14, 6, 14, 2),
                        child: Row(
                          children: [
                            Expanded(
                              child: ElevatedButton.icon(
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: StudioPalette.emerald,
                                  foregroundColor: Colors.white,
                                ),
                                onPressed: pack.isDownloadingNotifier.value
                                    ? pack.cancelBatchDownload
                                    : () => unawaited(
                                        pack.downloadMaqamPack(filterMaqam)),
                                icon: Icon(
                                  pack.isDownloadingNotifier.value
                                      ? Icons.close_rounded
                                      : Icons.download_for_offline_rounded,
                                  size: 16,
                                ),
                                label: Text(
                                  pack.isDownloadingNotifier.value
                                      ? 'Batal (${(pack.downloadProgressNotifier.value * 100).round()}%)'
                                      : 'Unduh ${items.length} Klip ${PitchMaqamAnalyzer.maqamName(filterMaqam)} ($downloadedCount offline)',
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontSize: 11),
                                ),
                              ),
                            ),
                            if (downloadedCount > 0) ...[
                              const SizedBox(width: 6),
                              IconButton(
                                tooltip: 'Hapus Cache Offline',
                                onPressed: () =>
                                    unawaited(pack.deleteMaqamPack(filterMaqam)),
                                icon: const Icon(Icons.delete_outline_rounded,
                                    color: StudioPalette.recordRed),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                    const SizedBox(height: 4),
                    Expanded(
                      child: ListView.builder(
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        itemCount: items.length,
                        itemBuilder: (_, idx) {
                          final item = items[idx];
                          final isOffline = pack.isClipDownloaded(item);
                          final isActive =
                              synth.isPlaying && activeId == item.id;
                          return Container(
                            margin: const EdgeInsets.only(bottom: 5),
                            padding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 7),
                            decoration: BoxDecoration(
                              color: StudioPalette.bgCanvas,
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                color: isActive
                                    ? StudioPalette.cyan
                                    : StudioPalette.border,
                              ),
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  isActive
                                      ? Icons.graphic_eq_rounded
                                      : Icons.audiotrack_rounded,
                                  size: 15,
                                  color: StudioPalette.cyan,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    '${PitchMaqamAnalyzer.maqamName(item.maqam)} #${item.indexNum.toString().padLeft(2, "0")}',
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontFamily: 'cairo',
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w700,
                                      color: StudioPalette.textPrimary,
                                    ),
                                  ),
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 6, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: (isOffline
                                            ? StudioPalette.emerald
                                            : StudioPalette.sky)
                                        .withValues(alpha: 0.16),
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                  child: Text(
                                    isOffline ? 'OFFLINE' : 'CDN',
                                    style: TextStyle(
                                      fontFamily: 'cairo',
                                      fontSize: 8.5,
                                      fontWeight: FontWeight.w800,
                                      color: isOffline
                                          ? StudioPalette.emerald
                                          : StudioPalette.sky,
                                    ),
                                  ),
                                ),
                                IconButton(
                                  visualDensity: VisualDensity.compact,
                                  constraints: const BoxConstraints(
                                      minWidth: 32, minHeight: 32),
                                  padding: EdgeInsets.zero,
                                  onPressed: (isOffline || pack.hasCdnUrl)
                                      ? () => unawaited(_playExtraMaqamClip(
                                          item,
                                          loop: false))
                                      : null,
                                  icon: Icon(
                                    isActive
                                        ? Icons.stop_circle_rounded
                                        : Icons.play_circle_fill_rounded,
                                    size: 20,
                                    color: (isOffline || pack.hasCdnUrl)
                                        ? StudioPalette.cyan
                                        : StudioPalette.textMuted,
                                  ),
                                ),
                                IconButton(
                                  visualDensity: VisualDensity.compact,
                                  constraints: const BoxConstraints(
                                      minWidth: 32, minHeight: 32),
                                  padding: EdgeInsets.zero,
                                  tooltip: 'Pakai di Studio',
                                  onPressed: () {
                                    Navigator.of(dlgCtx).pop();
                                    unawaited(QuranAudioService.instance.stop());
                                    setState(() {
                                      _selectedExtraClip = item;
                                      _selectedOfflineClip = null;
                                      _activeRemotePreset = null;
                                      _useSelectedSurahAudio = false;
                                      _studioLoopEndAyah = null;
                                      _selectedMaqam = item.maqam;
                                      _hasActiveReference = true;
                                      _activeTab = PracticeStudioTab.studio;
                                    });
                                  },
                                  icon: const Icon(
                                    Icons.mic_rounded,
                                    size: 17,
                                    color: StudioPalette.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                ),
              );
            },
          );
        },
      ),
    );
    urlCtrl.dispose();
  }

  Future<void> _openChooseReferenceSheet() async {
    int tabIdx = 0;
    TilawahMaqam filterMaqam = _selectedMaqam;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: StudioPalette.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (dlgCtx) => StatefulBuilder(
        builder: (ctx, setSheet) {
          final entry = PitchMaqamAnalyzer.libraryEntryFor(filterMaqam);
          return SizedBox(
            height: MediaQuery.of(ctx).size.height * 0.72,
            child: Column(
              children: [
                const SizedBox(height: 8),
                Container(
                  width: 38,
                  height: 4,
                  decoration: BoxDecoration(
                    color: StudioPalette.border,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 10, 6),
                  child: Row(
                    children: [
                      const Expanded(
                        child: Text(
                          'Choose Reference Audio',
                          style: TextStyle(
                            fontFamily: 'cairo',
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                            color: StudioPalette.textPrimary,
                          ),
                        ),
                      ),
                      IconButton(
                        onPressed: () => Navigator.of(dlgCtx).pop(),
                        icon: const Icon(Icons.close_rounded,
                            color: StudioPalette.textSecondary),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  child: Row(
                    children: [
                      Expanded(
                        child: _modalTabChip(
                          'Klip Offline Maqam-478',
                          tabIdx == 0,
                          () => setSheet(() => tabIdx = 0),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _modalTabChip(
                          'Frasa 8 Maqam & Qari',
                          tabIdx == 1,
                          () => setSheet(() => tabIdx = 1),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  child: Row(
                    children: [
                      for (final m in TilawahMaqam.values)
                        Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: ChoiceChip(
                            label: Text(PitchMaqamAnalyzer.maqamName(m)),
                            selected: filterMaqam == m,
                            selectedColor:
                                StudioPalette.cyan.withValues(alpha: 0.25),
                            backgroundColor: StudioPalette.bgCanvas,
                            labelStyle: TextStyle(
                              fontFamily: 'cairo',
                              fontSize: 11,
                              color: filterMaqam == m
                                  ? StudioPalette.cyan
                                  : StudioPalette.textSecondary,
                            ),
                            onSelected: (_) =>
                                setSheet(() => filterMaqam = m),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    children: [
                      if (tabIdx == 0)
                        for (final clip in entry.offlineClips)
                          Container(
                            margin: const EdgeInsets.only(bottom: 7),
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: StudioPalette.bgCanvas,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: StudioPalette.border),
                            ),
                            child: Row(
                              children: [
                                IconButton(
                                  visualDensity: VisualDensity.compact,
                                  onPressed: () => unawaited(
                                      _playOfflineMaqamClip(clip, loop: false)),
                                  icon: const Icon(
                                    Icons.play_circle_fill_rounded,
                                    color: StudioPalette.cyan,
                                  ),
                                ),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        _isId ? clip.labelId : clip.labelEn,
                                        style: const TextStyle(
                                          fontFamily: 'cairo',
                                          fontSize: 12,
                                          fontWeight: FontWeight.w800,
                                          color: StudioPalette.textPrimary,
                                        ),
                                      ),
                                      Text(
                                        _isId
                                            ? clip.styleTagId
                                            : clip.styleTagEn,
                                        style: const TextStyle(
                                          fontFamily: 'cairo',
                                          fontSize: 10,
                                          color: StudioPalette.textSecondary,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                ElevatedButton(
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: StudioPalette.proBlue,
                                    foregroundColor: Colors.white,
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 10, vertical: 6),
                                  ),
                                  onPressed: () {
                                    Navigator.of(dlgCtx).pop();
                                    unawaited(QuranAudioService.instance.stop());
                                    setState(() {
                                      _selectedMaqam = clip.maqam;
                                      _selectedOfflineClip = clip;
                                      _selectedExtraClip = null;
                                      _activeRemotePreset = null;
                                      _useSelectedSurahAudio = false;
                                      _studioLoopEndAyah = null;
                                      _hasActiveReference = true;
                                      _activeTab = PracticeStudioTab.studio;
                                    });
                                    if (clip.id ==
                                        PitchMaqamAnalyzer
                                            .defaultStudioClip.id) {
                                      unawaited(_loadAyahStripVerses(
                                          surahOverride: 44,
                                          startAyahOverride: 16));
                                    }
                                  },
                                  child: const Text(
                                    'Pakai',
                                    style: TextStyle(
                                        fontFamily: 'cairo',
                                        fontSize: 11,
                                        fontWeight: FontWeight.w800),
                                  ),
                                ),
                              ],
                            ),
                          )
                      else ...[
                        for (final lvl in MaqamLevel.values)
                          Builder(builder: (_) {
                            final p = PitchMaqamAnalyzer.defaultPresetFor(
                              filterMaqam,
                              level: lvl,
                            );
                            return Container(
                              margin: const EdgeInsets.only(bottom: 7),
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                color: StudioPalette.bgCanvas,
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(color: StudioPalette.border),
                              ),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          p.title(_isId),
                                          style: const TextStyle(
                                            fontFamily: 'cairo',
                                            fontSize: 12,
                                            fontWeight: FontWeight.w800,
                                            color: StudioPalette.textPrimary,
                                          ),
                                        ),
                                        Text(
                                          p.arabicText,
                                          textDirection: TextDirection.rtl,
                                          style: const TextStyle(
                                            fontFamily: 'HafsSmart',
                                            fontSize: 15,
                                            color: StudioPalette.gold,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  ElevatedButton(
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: StudioPalette.cyan,
                                      foregroundColor: Colors.black,
                                    ),
                                    onPressed: () {
                                      Navigator.of(dlgCtx).pop();
                                      unawaited(
                                          QuranAudioService.instance.stop());
                                      setState(() {
                                        _selectedMaqam = filterMaqam;
                                        _selectedLevel = lvl;
                                        _selectedOfflineClip = null;
                                        _selectedExtraClip = null;
                                        _activeRemotePreset = null;
                                        _useSelectedSurahAudio = false;
                                        _studioLoopEndAyah = null;
                                        _hasActiveReference = true;
                                        _activeTab = PracticeStudioTab.studio;
                                      });
                                    },
                                    child: const Text('Pilih'),
                                  ),
                                ],
                              ),
                            );
                          }),
                        for (final qClip in entry.qariClips)
                          Container(
                            margin: const EdgeInsets.only(bottom: 7),
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: StudioPalette.bgCanvas,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: StudioPalette.border),
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    '${QariCatalog.byId(qClip.qariId).shortName} • QS ${qClip.surah}:${qClip.startAyah} (${qClip.noteId})',
                                    style: const TextStyle(
                                      fontFamily: 'cairo',
                                      fontSize: 11,
                                      color: StudioPalette.textPrimary,
                                    ),
                                  ),
                                ),
                                IconButton(
                                  onPressed: () {
                                    Navigator.of(dlgCtx).pop();
                                    unawaited(
                                        _playQariExample(qClip, abLoop: false));
                                  },
                                  icon: const Icon(
                                    Icons.play_arrow_rounded,
                                    color: StudioPalette.sky,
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
          );
        },
      ),
    );
  }

  Future<void> _openUploadCustomAudioDialog() async {
    final pathCtrl = TextEditingController();
    final urlCtrl = TextEditingController();
    int pickSurah = _customTargetSurah ?? widget.initialSurah ?? 1;
    int pickAyah = _customTargetAyah ?? widget.initialAyah ?? 1;
    QariReciter pickQari = QuranAudioService.instance.selectedQari;
    bool isImporting = false;
    double importProgress = 0.0;
    String importStatus = '';
    String? ytVideoId;
    bool isCapturingTab = false;
    int captureSec = 0;
    int captureTicks = 0;
    double captureVuLevel = 0.0;
    bool captureHasSignal = false;
    String? captureError;
    Timer? captureTimer;
    WebTabAudioCaptureHandle? tabCapture;
    int sourceTab = supportsWebYouTubeCapture ? 0 : 1;
    bool alsoDownloadWav = false;

    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dlgCtx) => StatefulBuilder(
        builder: (ctx, setDlg) {
          Future<void> ingestImportedPcm(
            ImportedAudioPcm imported, {
            bool downloadWav = false,
          }) async {
            if (!mounted) return;
            if (dlgCtx.mounted) {
              setDlg(() {
                importProgress = 0.84;
                importStatus = _isId
                    ? 'Menganalisis kurva pitch F0 & waveform...'
                    : 'Extracting F0 pitch curve & waveform...';
              });
            }
            await Future<void>.delayed(const Duration(milliseconds: 24));
            final len = imported.samples16kHz.length;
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
            if (downloadWav) {
              final safeName = imported.fileName
                  .replaceAll(RegExp(r'[^A-Za-z0-9_\-.]'), '_');
              final wavName = safeName.toLowerCase().endsWith('.wav')
                  ? safeName
                  : '$safeName.wav';
              downloadAudioBytesInBrowser(wav, wavName);
            }
            final preset =
                PitchMaqamAnalyzer.instance.extractCustomPresetFrom16kHz(
              samples16kHz: imported.samples16kHz,
              maqam: _selectedMaqam,
              level: _selectedLevel,
              title: 'Audio: ${imported.fileName}',
              backingWavBytes: wav,
            );
            if (preset == null) {
              if (dlgCtx.mounted) {
                Navigator.of(dlgCtx).pop();
              }
              _showToast('Vokal tidak terdeteksi di file audio/video.');
              return;
            }
            if (dlgCtx.mounted) {
              setDlg(() {
                importProgress = 1.0;
                importStatus = _isId
                    ? 'Berhasil masuk ke Studio!'
                    : 'Ready in Practice Studio!';
              });
              await Future<void>.delayed(const Duration(milliseconds: 140));
            }
            if (!dlgCtx.mounted) return;
            Navigator.of(dlgCtx).pop();
            PitchMaqamAnalyzer.instance.reset();
            _uploadedPcm16kByPresetId[preset.id] = imported.samples16kHz;
            unawaited(QuranAudioService.instance.stop());
            setState(() {
              _activeRemotePreset = preset;
              _selectedOfflineClip = null;
              _selectedExtraClip = null;
              _useSelectedSurahAudio = false;
              _studioLoopEndAyah = null;
              _customTargetSurah = null;
              _customTargetAyah = null;
              _customAudioNeedsAyahSelection = true;
              _aiDetectedLock = false;
              _liveAsrSnippet = null;
              _autoAyahDetectEnabled = true;
              _hasActiveReference = true;
              _activeTab = PracticeStudioTab.studio;
            });
            unawaited(
              AppState.instance.onPracticeStudioEnsureAiReady?.call(context),
            );
            // Prompt user to confirm Surah & Start Ayah (or choose Auto AI)
            // right after audio enters Studio for 100% surgical precision!
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted) {
                unawaited(_openAyahStripPicker());
              }
            });
          }

          Widget buildSourceTabBtn(int idx, IconData icon, String label) {
            final bool active = sourceTab == idx;
            return Expanded(
              child: InkWell(
                borderRadius: BorderRadius.circular(9),
                onTap: isImporting || isCapturingTab
                    ? null
                    : () => setDlg(() => sourceTab = idx),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 140),
                  padding: const EdgeInsets.symmetric(vertical: 7),
                  decoration: BoxDecoration(
                    color: active
                        ? StudioPalette.cyan.withValues(alpha: 0.18)
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(9),
                    border: Border.all(
                      color: active
                          ? StudioPalette.cyan.withValues(alpha: 0.7)
                          : Colors.transparent,
                    ),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        icon,
                        size: 14,
                        color: active
                            ? StudioPalette.cyan
                            : StudioPalette.textMuted,
                      ),
                      const SizedBox(width: 5),
                      Flexible(
                        child: Text(
                          label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: 'cairo',
                            fontSize: 11.5,
                            fontWeight: FontWeight.w800,
                            color: active
                                ? StudioPalette.textPrimary
                                : StudioPalette.textMuted,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          }

          return AlertDialog(
            backgroundColor: StudioPalette.surface,
            insetPadding:
                const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
            titlePadding: const EdgeInsets.fromLTRB(18, 16, 12, 8),
            contentPadding: const EdgeInsets.fromLTRB(18, 6, 18, 14),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(18),
              side: const BorderSide(color: StudioPalette.border),
            ),
            title: Row(
              children: [
                const Icon(Icons.library_music_rounded,
                    size: 18, color: StudioPalette.cyan),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    _isId ? 'Import Audio ke Studio' : 'Import Audio to Studio',
                    style: const TextStyle(
                      fontFamily: 'cairo',
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                      color: StudioPalette.textPrimary,
                    ),
                  ),
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  tooltip: _isId ? 'Tutup' : 'Close',
                  onPressed: isImporting
                      ? null
                      : () {
                          captureTimer?.cancel();
                          tabCapture?.dispose();
                          Navigator.of(dlgCtx).pop();
                        },
                  icon: const Icon(Icons.close_rounded,
                      size: 19, color: StudioPalette.textMuted),
                ),
              ],
            ),
            content: SizedBox(
              width: 420,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Clean PRO Segmented Source Switcher
                    Container(
                      padding: const EdgeInsets.all(3),
                      margin: const EdgeInsets.only(bottom: 12),
                      decoration: BoxDecoration(
                        color: StudioPalette.bgCanvas,
                        borderRadius: BorderRadius.circular(11),
                        border: Border.all(color: StudioPalette.border),
                      ),
                      child: Row(
                        children: [
                          if (supportsWebYouTubeCapture)
                            buildSourceTabBtn(
                                0, Icons.play_circle_fill_rounded, 'YouTube'),
                          buildSourceTabBtn(
                              1, Icons.upload_file_rounded, 'File / Mic'),
                          buildSourceTabBtn(
                              2, Icons.record_voice_over_rounded, 'Qari'),
                        ],
                      ),
                    ),
                  if (isImporting) ...[
                    Container(
                      padding: const EdgeInsets.all(12),
                      margin: const EdgeInsets.only(bottom: 12),
                      decoration: BoxDecoration(
                        color: StudioPalette.bgCanvas,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: StudioPalette.cyan.withValues(alpha: 0.55),
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              const SizedBox(
                                width: 14,
                                height: 14,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: StudioPalette.cyan,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  importStatus.isNotEmpty
                                      ? importStatus
                                      : (_isId
                                          ? 'Memproses media ke Studio...'
                                          : 'Processing media into Studio...'),
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontFamily: 'cairo',
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w700,
                                    color: StudioPalette.cyan,
                                  ),
                                ),
                              ),
                              Text(
                                '${(importProgress * 100).round()}%',
                                style: const TextStyle(
                                  fontFamily: 'cairo',
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w800,
                                  color: StudioPalette.goldGlow,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(6),
                            child: LinearProgressIndicator(
                              value:
                                  importProgress > 0.0 ? importProgress : null,
                              minHeight: 7,
                              backgroundColor: StudioPalette.surfaceElevated,
                              valueColor: const AlwaysStoppedAnimation<Color>(
                                StudioPalette.cyan,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  if (supportsWebYouTubeCapture && sourceTab == 0) ...[
                    Container(
                      padding: const EdgeInsets.all(10),
                      margin: const EdgeInsets.only(bottom: 12),
                      decoration: BoxDecoration(
                        color: StudioPalette.bgCanvas,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: const Color(0xFFEF4444).withValues(alpha: 0.45),
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              const Icon(Icons.play_circle_fill_rounded,
                                  size: 16, color: Color(0xFFEF4444)),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  _isId
                                      ? 'Dari Link YouTube / URL Audio (Web)'
                                      : 'From YouTube Link / Audio URL (Web)',
                                  style: const TextStyle(
                                    fontFamily: 'cairo',
                                    fontSize: 12,
                                    fontWeight: FontWeight.w800,
                                    color: StudioPalette.textPrimary,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          TextField(
                            controller: urlCtrl,
                            enabled: !isImporting && !isCapturingTab,
                            style: const TextStyle(
                              fontFamily: 'cairo',
                              fontSize: 12,
                              color: StudioPalette.textPrimary,
                            ),
                            decoration: InputDecoration(
                              hintText:
                                  'https://youtu.be/... atau link .mp3/.wav',
                              hintStyle: const TextStyle(
                                color: StudioPalette.textMuted,
                                fontSize: 11.5,
                              ),
                              isDense: true,
                              contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 10, vertical: 9),
                              enabledBorder: OutlineInputBorder(
                                borderSide: const BorderSide(
                                    color: StudioPalette.border),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              focusedBorder: OutlineInputBorder(
                                borderSide:
                                    const BorderSide(color: StudioPalette.cyan),
                                borderRadius: BorderRadius.circular(8),
                              ),
                            ),
                            onChanged: (val) {
                              final id = extractYouTubeVideoId(val);
                              if (id != ytVideoId) {
                                setDlg(() => ytVideoId = id);
                              }
                            },
                          ),
                          if (ytVideoId != null) ...[
                            const SizedBox(height: 8),
                            ConstrainedBox(
                              constraints: BoxConstraints(
                                maxHeight: isCapturingTab ? 145 : 185,
                              ),
                              child: buildYouTubeWebPlayer(ytVideoId!),
                            ),
                            const SizedBox(height: 8),
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    isCapturingTab
                                        ? (_isId
                                            ? '🔴 Menangkap audio ($captureSec dtk) — putar video lalu klik Selesai!'
                                            : '🔴 Capturing audio (${captureSec}s) — play video then Finish!')
                                        : (_isId
                                            ? 'Klik "Tangkap Audio" → pilih tab YouTube & centang "Share tab audio".'
                                            : 'Click "Capture Audio" → pick YouTube tab & check "Share tab audio".'),
                                    style: TextStyle(
                                      fontFamily: 'cairo',
                                      fontSize: 10.5,
                                      color: isCapturingTab
                                          ? const Color(0xFFF87171)
                                          : StudioPalette.textMuted,
                                    ),
                                  ),
                                ),
                                TextButton.icon(
                                  onPressed: () =>
                                      openYouTubeInNewTab(ytVideoId!),
                                  style: TextButton.styleFrom(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 8, vertical: 4),
                                    minimumSize: Size.zero,
                                    tapTargetSize:
                                        MaterialTapTargetSize.shrinkWrap,
                                  ),
                                  icon: const Icon(Icons.open_in_new_rounded,
                                      size: 13, color: StudioPalette.cyan),
                                  label: Text(
                                    _isId ? 'Tab YT' : 'YT Tab',
                                    style: const TextStyle(
                                      fontFamily: 'cairo',
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w700,
                                      color: StudioPalette.cyan,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Row(
                              children: [
                                SizedBox(
                                  width: 20,
                                  height: 20,
                                  child: Checkbox(
                                    value: alsoDownloadWav,
                                    activeColor: StudioPalette.cyan,
                                    onChanged: isImporting
                                        ? null
                                        : (v) => setDlg(
                                            () => alsoDownloadWav = v ?? false),
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Text(
                                    _isId
                                        ? 'Sekalian unduh file .WAV ke perangkat'
                                        : 'Also download .WAV file to device',
                                    style: const TextStyle(
                                      fontFamily: 'cairo',
                                      fontSize: 10.5,
                                      color: StudioPalette.textSecondary,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            if (isCapturingTab) ...[
                              Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 10, vertical: 8),
                                margin: const EdgeInsets.only(bottom: 8),
                                decoration: BoxDecoration(
                                  color: StudioPalette.surfaceElevated,
                                  borderRadius: BorderRadius.circular(9),
                                  border: Border.all(
                                    color: captureHasSignal
                                        ? StudioPalette.accEmerald
                                            .withValues(alpha: 0.65)
                                        : StudioPalette.border,
                                  ),
                                ),
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    Row(
                                      children: [
                                        Icon(
                                          captureVuLevel > 0.03
                                              ? Icons.graphic_eq_rounded
                                              : Icons.hearing_rounded,
                                          size: 14,
                                          color: captureVuLevel > 0.03
                                              ? StudioPalette.accEmerald
                                              : StudioPalette.goldGlow,
                                        ),
                                        const SizedBox(width: 6),
                                        Expanded(
                                          child: Text(
                                            captureVuLevel > 0.03
                                                ? (_isId
                                                    ? 'Audio YouTube tertangkap! ($captureSec dtk)'
                                                    : 'YouTube audio detected! (${captureSec}s)')
                                                : (_isId
                                                    ? 'Menunggu suara — klik Play ▶ pada video YouTube...'
                                                    : 'Waiting for sound — click Play ▶ on YouTube...'),
                                            style: TextStyle(
                                              fontFamily: 'cairo',
                                              fontSize: 10.5,
                                              fontWeight: FontWeight.w700,
                                              color: captureVuLevel > 0.03
                                                  ? StudioPalette.accEmerald
                                                  : StudioPalette.goldGlow,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 6),
                                    ClipRRect(
                                      borderRadius: BorderRadius.circular(4),
                                      child: LinearProgressIndicator(
                                        value: captureVuLevel.clamp(0.03, 1.0),
                                        minHeight: 6,
                                        backgroundColor: StudioPalette.bgDeep,
                                        valueColor:
                                            AlwaysStoppedAnimation<Color>(
                                          captureVuLevel > 0.03
                                              ? StudioPalette.accEmerald
                                              : StudioPalette.textMuted,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                            if (captureError != null && !isCapturingTab) ...[
                              Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 10, vertical: 7),
                                margin: const EdgeInsets.only(bottom: 8),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFEF4444)
                                      .withValues(alpha: 0.14),
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(
                                    color: const Color(0xFFEF4444)
                                        .withValues(alpha: 0.55),
                                  ),
                                ),
                                child: Text(
                                  captureError!,
                                  style: const TextStyle(
                                    fontFamily: 'cairo',
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w700,
                                    color: Color(0xFFFCA5A5),
                                  ),
                                ),
                              ),
                            ],
                            FilledButton.icon(
                              style: FilledButton.styleFrom(
                                backgroundColor: isCapturingTab
                                    ? StudioPalette.accEmerald
                                    : const Color(0xFFEF4444),
                                foregroundColor: Colors.white,
                              ),
                              onPressed: isImporting
                                  ? null
                                  : () async {
                                      if (!isCapturingTab) {
                                        setDlg(() => captureError = null);
                                        tabCapture?.dispose();
                                        tabCapture = createWebTabAudioCapture();
                                        final ok = await tabCapture!.start();
                                        if (!ok) {
                                          if (dlgCtx.mounted) {
                                            setDlg(() {
                                              captureError = tabCapture
                                                      ?.lastError ??
                                                  (_isId
                                                      ? 'Pastikan memilih tab ini & centang "Bagikan audio tab".'
                                                      : 'Please select this tab and check "Share tab audio".');
                                            });
                                          }
                                          return;
                                        }
                                        captureTimer?.cancel();
                                        captureSec = 0;
                                        captureTicks = 0;
                                        captureVuLevel = 0.0;
                                        captureHasSignal = false;
                                        captureTimer = Timer.periodic(
                                          const Duration(milliseconds: 120),
                                          (_) {
                                            if (dlgCtx.mounted) {
                                              captureTicks++;
                                              setDlg(() {
                                                captureSec =
                                                    (captureTicks * 120) ~/
                                                        1000;
                                                captureVuLevel =
                                                    tabCapture?.liveLevel ??
                                                        0.0;
                                                captureHasSignal =
                                                    tabCapture?.hasSignal ??
                                                        false;
                                              });
                                            }
                                          },
                                        );
                                        if (dlgCtx.mounted) {
                                          setDlg(() => isCapturingTab = true);
                                        }
                                      } else {
                                        captureTimer?.cancel();
                                        setDlg(() {
                                          isCapturingTab = false;
                                          isImporting = true;
                                          importProgress = 0.14;
                                          importStatus = _isId
                                              ? 'Memproses audio YouTube...'
                                              : 'Processing YouTube audio...';
                                        });
                                        final imported =
                                            await tabCapture?.stopAndDecode(
                                          title: 'YouTube ($ytVideoId)',
                                          onProgress: (p, idT, enT) {
                                            if (!dlgCtx.mounted) return;
                                            setDlg(() {
                                              importProgress =
                                                  p.clamp(0.05, 0.99);
                                              importStatus = _isId ? idT : enT;
                                            });
                                          },
                                        );
                                        if (imported == null) {
                                          if (dlgCtx.mounted) {
                                            setDlg(() {
                                              isImporting = false;
                                              importProgress = 0.0;
                                              importStatus = '';
                                              captureError = _isId
                                                  ? 'Audio tidak tertangkap — pastikan video YouTube diputar (tidak mute) saat merekam.'
                                                  : 'No audio captured — make sure the YouTube video is playing (unmuted).';
                                            });
                                          }
                                          return;
                                        }
                                        await ingestImportedPcm(
                                          imported,
                                          downloadWav: alsoDownloadWav,
                                        );
                                      }
                                    },
                              icon: Icon(
                                isCapturingTab
                                    ? Icons.check_circle_rounded
                                    : Icons.fiber_manual_record_rounded,
                                size: 17,
                              ),
                              label: Text(
                                isCapturingTab
                                    ? (_isId
                                        ? 'Selesai & Ekstrak Kurva F0 ($captureSec dtk)'
                                        : 'Finish & Extract F0 (${captureSec}s)')
                                    : (_isId
                                        ? 'Tangkap Audio Tab YouTube → Studio'
                                        : 'Capture YouTube Tab Audio → Studio'),
                                style: const TextStyle(
                                  fontFamily: 'cairo',
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                          ] else if (urlCtrl.text.trim().startsWith('http')) ...[
                            const SizedBox(height: 8),
                            FilledButton.icon(
                              style: FilledButton.styleFrom(
                                backgroundColor: StudioPalette.cyan,
                                foregroundColor: StudioPalette.bgDeep,
                              ),
                              onPressed: isImporting
                                  ? null
                                  : () async {
                                      setDlg(() {
                                        isImporting = true;
                                        importProgress = 0.10;
                                        importStatus = _isId
                                            ? 'Mengambil audio dari URL...'
                                            : 'Fetching audio from URL...';
                                      });
                                      final imported =
                                          await fetchAndDecodeDirectAudioUrl16kHz(
                                        urlCtrl.text.trim(),
                                        onProgress: (p, idT, enT) {
                                          if (!dlgCtx.mounted) return;
                                          setDlg(() {
                                            importProgress =
                                                p.clamp(0.05, 0.99);
                                            importStatus = _isId ? idT : enT;
                                          });
                                        },
                                      );
                                      if (imported == null) {
                                        if (dlgCtx.mounted) {
                                          setDlg(() {
                                            isImporting = false;
                                            importProgress = 0.0;
                                            importStatus = '';
                                          });
                                        }
                                        _showToast(_isId
                                            ? 'Gagal mengambil URL audio — pastikan link langsung ke file .mp3/.wav.'
                                            : 'Failed to fetch audio URL — ensure direct .mp3/.wav link.');
                                        return;
                                      }
                                      await ingestImportedPcm(imported);
                                    },
                              icon: const Icon(Icons.cloud_download_rounded,
                                  size: 17),
                              label: Text(
                                _isId
                                    ? 'Ambil URL Audio & Ekstrak Kurva F0'
                                    : 'Fetch Audio URL & Extract F0',
                                style: const TextStyle(
                                  fontFamily: 'cairo',
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                  if (sourceTab == 1) ...[
                    if (supportsBrowserAudioImport)
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: StudioPalette.proBlue,
                        foregroundColor: Colors.white,
                      ),
                      onPressed: isImporting || isCapturingTab
                          ? null
                          : () async {
                              setDlg(() {
                                isImporting = true;
                                importProgress = 0.08;
                                importStatus = _isId
                                    ? 'Memilih file audio / video...'
                                    : 'Selecting audio / video file...';
                              });
                              final imported =
                                  await pickAndDecodeAudioFile16kHz(
                                onProgress: (p, idText, enText) {
                                  if (!dlgCtx.mounted) return;
                                  setDlg(() {
                                    importProgress = p.clamp(0.05, 0.99);
                                    importStatus = _isId ? idText : enText;
                                  });
                                },
                              );
                              if (imported == null || !mounted) {
                                if (dlgCtx.mounted) {
                                  setDlg(() {
                                    isImporting = false;
                                    importProgress = 0.0;
                                    importStatus = '';
                                  });
                                }
                                return;
                              }
                              await ingestImportedPcm(imported);
                            },
                      icon: const Icon(Icons.upload_file_rounded, size: 18),
                    label: Text(
                      _isId
                          ? 'Impor Audio / Video (MP3, WAV, M4A, MP4)'
                          : 'Import Audio / Video (MP3, WAV, M4A, MP4)',
                    ),
                  )
                else ...[
                  const Text(
                    'Muat File .WAV Lokal:',
                    style: TextStyle(
                      fontFamily: 'cairo',
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: StudioPalette.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 6),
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
                        onPressed: isImporting
                            ? null
                            : () async {
                                final rawPath = pathCtrl.text.trim();
                                if (rawPath.isEmpty) return;
                                setDlg(() {
                                  isImporting = true;
                                  importProgress = 0.25;
                                  importStatus = _isId
                                      ? 'Membaca file .WAV...'
                                      : 'Reading .WAV file...';
                                });
                                await Future<void>.delayed(
                                    const Duration(milliseconds: 24));
                                try {
                                  final f = io.File(rawPath);
                                  if (!await f.exists()) {
                                    if (dlgCtx.mounted) {
                                      setDlg(() => isImporting = false);
                                    }
                                    return;
                                  }
                                  final rawBytes = await f.readAsBytes();
                                  if (dlgCtx.mounted) {
                                    setDlg(() {
                                      importProgress = 0.55;
                                      importStatus = _isId
                                          ? 'Mendekode PCM 16 kHz & pitch F0...'
                                          : 'Decoding 16 kHz PCM & F0 pitch...';
                                    });
                                  }
                                  await Future<void>.delayed(
                                      const Duration(milliseconds: 20));
                                  final samples = PitchMaqamAnalyzer
                                      .decodeWavTo16kHzMono(rawBytes,
                                          maxSeconds: 180);
                                  if (samples == null) {
                                    if (dlgCtx.mounted) {
                                      setDlg(() => isImporting = false);
                                    }
                                    return;
                                  }
                                  final preset = PitchMaqamAnalyzer.instance
                                      .extractCustomPresetFrom16kHz(
                                    samples16kHz: samples,
                                    maqam: _selectedMaqam,
                                    level: _selectedLevel,
                                    title:
                                        'WAV: ${rawPath.split(RegExp(r"[/\\]")).last}',
                                    backingWavBytes: rawBytes,
                                  );
                                  if (preset != null &&
                                      mounted &&
                                      dlgCtx.mounted) {
                                    setDlg(() {
                                      importProgress = 1.0;
                                      importStatus = _isId
                                          ? 'Berhasil masuk ke Studio!'
                                          : 'Ready in Practice Studio!';
                                    });
                                    await Future<void>.delayed(
                                        const Duration(milliseconds: 120));
                                    if (!dlgCtx.mounted) return;
                                    Navigator.of(dlgCtx).pop();
                                    PitchMaqamAnalyzer.instance.reset();
                                    _uploadedPcm16kByPresetId[preset.id] =
                                        samples;
                                    unawaited(
                                        QuranAudioService.instance.stop());
                                    setState(() {
                                      _activeRemotePreset = preset;
                                      _selectedOfflineClip = null;
                                      _selectedExtraClip = null;
                                      _useSelectedSurahAudio = false;
                                      _studioLoopEndAyah = null;
                                      _customTargetSurah = null;
                                      _customTargetAyah = null;
                                      _aiDetectedLock = false;
                                      _liveAsrSnippet = null;
                                      _autoAyahDetectEnabled = true;
                                      _hasActiveReference = true;
                                      _activeTab = PracticeStudioTab.studio;
                                    });
                                    unawaited(AppState
                                        .instance.onPracticeStudioEnsureAiReady
                                        ?.call(context));
                                  }
                                } catch (_) {
                                  if (dlgCtx.mounted) {
                                    setDlg(() => isImporting = false);
                                  }
                                }
                              },
                        child: const Text('Muat'),
                      ),
                    ],
                  ),
                ],
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: () {
                    Navigator.of(dlgCtx).pop();
                    unawaited(_startTeacherReferenceCapture());
                  },
                  icon: const Icon(Icons.mic_rounded, size: 17),
                  label: const Text('Rekam Suara Guru / Speaker (8d)'),
                ),
                ],
                if (sourceTab == 2) ...[
                const Text(
                  'Pilih Ayat & Qari (EveryAyah):',
                  style: TextStyle(
                    fontFamily: 'cairo',
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                    color: StudioPalette.textPrimary,
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      flex: 3,
                      child: DropdownButtonFormField<int>(
                        initialValue: pickSurah,
                        isExpanded: true,
                        isDense: true,
                        decoration: const InputDecoration(
                          labelText: 'Surah',
                          border: OutlineInputBorder(),
                        ),
                        items: [
                          for (int s = 1; s <= 114; s++)
                            DropdownMenuItem(
                              value: s,
                              child: Text(
                                '$s. ${QuranMetadata.getSurahNameEnglish(s)}',
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                        ],
                        onChanged: (v) {
                          if (v != null) {
                            setDlg(() {
                              pickSurah = v;
                              final maxA = QuranMetadata.getAyahCount(v);
                              if (pickAyah > maxA) pickAyah = 1;
                            });
                          }
                        },
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      flex: 2,
                      child: DropdownButtonFormField<int>(
                        initialValue: pickAyah.clamp(
                          1,
                          math.max(1, QuranMetadata.getAyahCount(pickSurah)),
                        ),
                        isExpanded: true,
                        isDense: true,
                        decoration: const InputDecoration(
                          labelText: 'Ayat',
                          border: OutlineInputBorder(),
                        ),
                        items: [
                          for (int a = 1;
                              a <=
                                  math.max(
                                      1, QuranMetadata.getAyahCount(pickSurah));
                              a++)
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
                    if (id != null) {
                      setDlg(() => pickQari = QariCatalog.byId(id));
                    }
                  },
                ),
                const SizedBox(height: 10),
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: StudioPalette.emerald,
                    foregroundColor: Colors.white,
                  ),
                  onPressed: () {
                    Navigator.of(dlgCtx).pop();
                    unawaited(
                      _selectSurahAyahReference(
                        surah: pickSurah,
                        ayah: pickAyah,
                        qari: pickQari,
                        autoPlay: true,
                        switchToStudioTab: true,
                      ),
                    );
                  },
                  icon: const Icon(Icons.record_voice_over_rounded, size: 17),
                  label: Text(
                    'Putar QS $pickSurah. ${QuranMetadata.getSurahNameEnglish(pickSurah)}:$pickAyah',
                  ),
                ),
                ],
              ],
            ),
          ),
        ),
        );
        },
      ),
    );
    captureTimer?.cancel();
    tabCapture?.dispose();
    urlCtrl.dispose();
    pathCtrl.dispose();
  }

  Future<void> _openToolsModal({int initialToolTab = 0}) async {
    int toolTab = initialToolTab;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: StudioPalette.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (dlgCtx) => StatefulBuilder(
        builder: (ctx, setSheet) {
          return ListenableBuilder(
            listenable: Listenable.merge([
              PitchMaqamAnalyzer.instance.revision,
              PitchMaqamAnalyzer.instance.headphoneModeNotifier,
              PitchMaqamAnalyzer.instance.useOriginalKeyNotifier,
              PitchMaqamAnalyzer.instance.autoTonicEnabledNotifier,
              PitchMaqamAnalyzer.instance.isCalibratingNotifier,
              MaqamToneSynthesizer.instance.isPlayingNotifier,
            ]),
            builder: (ctx, _) => SizedBox(
              height: MediaQuery.of(ctx).size.height * 0.72,
              child: Column(
                children: [
                  const SizedBox(height: 8),
                  Container(
                    width: 38,
                    height: 4,
                    decoration: BoxDecoration(
                      color: StudioPalette.border,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 10, 10, 6),
                    child: Row(
                      children: [
                        const Icon(Icons.tune_rounded,
                            size: 18, color: StudioPalette.cyan),
                        const SizedBox(width: 8),
                        const Expanded(
                          child: Text(
                            'Studio Tools & FX',
                            style: TextStyle(
                              fontFamily: 'cairo',
                              fontSize: 15,
                              fontWeight: FontWeight.w800,
                              color: StudioPalette.textPrimary,
                            ),
                          ),
                        ),
                        IconButton(
                          onPressed: () => Navigator.of(dlgCtx).pop(),
                          icon: const Icon(Icons.close_rounded,
                              color: StudioPalette.textSecondary),
                        ),
                      ],
                    ),
                  ),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    child: Row(
                      children: [
                        _modalTabChip('Tuner ±50¢', toolTab == 0,
                            () => setSheet(() => toolTab = 0)),
                        const SizedBox(width: 6),
                        _modalTabChip('Note Drill', toolTab == 1,
                            () => setSheet(() => toolTab = 1)),
                        const SizedBox(width: 6),
                        _modalTabChip('Vocal Range', toolTab == 2,
                            () => setSheet(() => toolTab = 2)),
                        const SizedBox(width: 6),
                        _modalTabChip('Metronome & Audio', toolTab == 3,
                            () => setSheet(() => toolTab = 3)),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                  Expanded(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.all(14),
                      child: switch (toolTab) {
                        0 => _buildToolsTunerPanel(setSheet),
                        1 => _buildToolsDrillPanel(setSheet),
                        2 => _buildToolsRangePanel(setSheet),
                        _ => _buildToolsAudioPanel(setSheet),
                      },
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildToolsTunerPanel(StateSetter setSheet) {
    final analyzer = PitchMaqamAnalyzer.instance;
    final sample = analyzer.latestSampleNotifier.value;
    final double guideTonic = analyzer.effectiveGuideTonicHz(_selectedMaqam);
    MicrotonalTunerReading? reading;
    if (sample != null && sample.isVoiced) {
      if (_capturedTunerTargetHz != null) {
        final cents = (1200.0 *
                (math.log(sample.hz / _capturedTunerTargetHz!) / math.ln2))
            .clamp(-50.0, 50.0);
        reading = MicrotonalTunerReading(
          hz: sample.hz,
          semitonesFromTonic:
              12.0 * (math.log(sample.hz / guideTonic) / math.ln2),
          nearestDegreeIndex: 0,
          nearestDegreeSemitone: 0.0,
          degreeLabel:
              'Target ${StudioPalette.hzToNoteLabel(_capturedTunerTargetHz!)}',
          centsDelta: cents,
          isQuarterTone: false,
          isInTune: cents.abs() <= 25.0,
        );
      } else {
        reading = analyzer.computeTunerReading(
          hz: sample.hz,
          maqam: _selectedMaqam,
          referenceTonicHz: guideTonic,
        );
      }
    }
    final double normPos =
        reading == null ? 0.5 : ((reading.centsDelta + 50.0) / 100.0).clamp(0.0, 1.0);

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: StudioPalette.bgCanvas,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: StudioPalette.border),
      ),
      child: Column(
        children: [
          Text(
            reading == null
                ? '— Hz'
                : '${reading.degreeLabel} (${reading.hz.round()} Hz • ${StudioPalette.hzToNoteLabel(reading.hz)})',
            style: TextStyle(
              fontFamily: 'cairo',
              fontSize: 18,
              fontWeight: FontWeight.w900,
              color: reading == null
                  ? StudioPalette.textSecondary
                  : (reading.isInTune
                      ? StudioPalette.emerald
                      : StudioPalette.gold),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            reading == null
                ? 'Nyalakan Mic atau Putar Referensi'
                : '${reading.centsDelta >= 0 ? "+" : ""}${reading.centsDelta.round()} cents',
            style: const TextStyle(
              fontFamily: 'cairo',
              fontSize: 11.5,
              color: StudioPalette.textSecondary,
            ),
          ),
          const SizedBox(height: 12),
          LayoutBuilder(
            builder: (_, c) => SizedBox(
              height: 24,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  Container(
                    height: 8,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(4),
                      gradient: const LinearGradient(
                        colors: [
                          StudioPalette.recordRed,
                          StudioPalette.gold,
                          StudioPalette.emerald,
                          StudioPalette.gold,
                          StudioPalette.recordRed,
                        ],
                      ),
                    ),
                  ),
                  Positioned(
                    left: (normPos * (c.maxWidth - 14)).clamp(0.0, c.maxWidth - 14),
                    child: Container(
                      width: 14,
                      height: 20,
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: _micActive
                        ? StudioPalette.recordRed
                        : StudioPalette.proBlue,
                    foregroundColor: Colors.white,
                  ),
                  onPressed: () async {
                    await _toggleRecordTake();
                    setSheet(() {});
                  },
                  icon: Icon(_micActive ? Icons.stop_rounded : Icons.mic_rounded,
                      size: 17),
                  label: Text(_micActive ? 'Stop Tuner' : 'Start Tuner'),
                ),
              ),
              const SizedBox(width: 8),
              OutlinedButton(
                onPressed: (sample != null && sample.isVoiced)
                    ? () {
                        setState(() => _capturedTunerTargetHz = sample.hz);
                        setSheet(() {});
                      }
                    : null,
                child: const Text('Kunci Nada'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildToolsDrillPanel(StateSetter setSheet) {
    final drillNotes = PitchMaqamAnalyzer.buildDrillNotesForPreset(
      _currentPreset,
      scaleMode: !_drillPhraseMode,
    );
    final int idx =
        _drillStepIndex.clamp(0, math.max<int>(0, drillNotes.length - 1));
    final cur = drillNotes.isNotEmpty ? drillNotes[idx] : null;
    final tonic =
        PitchMaqamAnalyzer.instance.effectiveGuideTonicHz(_selectedMaqam);
    final targetHz = tonic * math.pow(2.0, (cur?.semitone ?? 0.0) / 12.0);

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: StudioPalette.bgCanvas,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: StudioPalette.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            _drillCompleted
                ? 'Alhamdulillah! Semua ${drillNotes.length} target lulus!'
                : 'Bidik ${idx + 1}/${drillNotes.length}: ${cur?.label ?? "Qarar"} (${targetHz.round()} Hz)',
            style: const TextStyle(
              fontFamily: 'cairo',
              fontSize: 13,
              fontWeight: FontWeight.w800,
              color: StudioPalette.textPrimary,
            ),
          ),
          const SizedBox(height: 8),
          LinearProgressIndicator(
            value: _drillCompleted ? 1.0 : _drillHoldProgress,
            backgroundColor: StudioPalette.border,
            color: StudioPalette.cyan,
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: _micActive
                        ? StudioPalette.recordRed
                        : StudioPalette.proBlue,
                    foregroundColor: Colors.white,
                  ),
                  onPressed: () async {
                    await _toggleRecordTake();
                    setSheet(() {});
                  },
                  icon: Icon(_micActive ? Icons.stop_rounded : Icons.mic_rounded,
                      size: 17),
                  label: Text(_micActive ? 'Stop Drill' : 'Start Drill'),
                ),
              ),
              const SizedBox(width: 8),
              OutlinedButton(
                onPressed: () {
                  setState(() {
                    _drillHoldProgress = 0.0;
                    if (idx + 1 < drillNotes.length) {
                      _drillStepIndex = idx + 1;
                    } else {
                      _drillCompleted = true;
                    }
                  });
                  setSheet(() {});
                },
                child: const Text('Skip →'),
              ),
              const SizedBox(width: 6),
              IconButton(
                onPressed: () {
                  setState(() {
                    _drillStepIndex = 0;
                    _drillHoldProgress = 0.0;
                    _drillPassedSteps.clear();
                    _drillCompleted = false;
                  });
                  setSheet(() {});
                },
                icon: const Icon(Icons.refresh_rounded),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildToolsRangePanel(StateSetter setSheet) {
    final analyzer = PitchMaqamAnalyzer.instance;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: StudioPalette.bgCanvas,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: StudioPalette.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Qarar Aktif: ${analyzer.userTonicHz.round()} Hz (${StudioPalette.hzToNoteLabel(analyzer.userTonicHz)})',
            style: const TextStyle(
              fontFamily: 'cairo',
              fontSize: 13,
              fontWeight: FontWeight.w800,
              color: StudioPalette.cyan,
            ),
          ),
          if (analyzer.vocalMinHz != null && analyzer.vocalMaxHz != null) ...[
            const SizedBox(height: 4),
            Text(
              'Rentang Nyaman: ${analyzer.vocalMinHz!.round()} Hz (${StudioPalette.hzToNoteLabel(analyzer.vocalMinHz!)}) – ${analyzer.vocalMaxHz!.round()} Hz (${StudioPalette.hzToNoteLabel(analyzer.vocalMaxHz!)})',
              style: const TextStyle(
                fontFamily: 'cairo',
                fontSize: 11.5,
                color: StudioPalette.textSecondary,
              ),
            ),
          ],
          const SizedBox(height: 10),
          if (analyzer.isCalibrating)
            LinearProgressIndicator(
              value: _calibrationProgress,
              color: StudioPalette.cyan,
              backgroundColor: StudioPalette.border,
            ),
          Row(
            children: [
              Expanded(
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: StudioPalette.proBlue,
                    foregroundColor: Colors.white,
                  ),
                  onPressed: () => unawaited(_runVocalCalibration()),
                  icon: const Icon(Icons.tune_rounded, size: 17),
                  label: const Text('Kalibrasi Qarar (1.6d)'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton(
                  onPressed: () {
                    setState(() => _rangeWizardStep = 1);
                    unawaited(_runVocalCalibration(wizardStep: 1));
                  },
                  child: Text(_rangeWizardStep == null
                      ? 'Ukur Rentang 3-Tahap'
                      : 'Tahap $_rangeWizardStep/3'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          const Text(
            'Atur Manual Range Terendah / Tertinggi:',
            style: TextStyle(
              fontFamily: 'cairo',
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: StudioPalette.textSecondary,
            ),
          ),
          Row(
            children: [
              Text(
                'Low: ${_manualMinHz.round()} Hz',
                style: const TextStyle(fontSize: 11),
              ),
              Expanded(
                child: Slider(
                  min: 75,
                  max: 240,
                  value: _manualMinHz.clamp(75.0, 240.0),
                  onChanged: (v) => setSheet(() => _manualMinHz = v),
                ),
              ),
            ],
          ),
          Row(
            children: [
              Text(
                'High: ${_manualMaxHz.round()} Hz',
                style: const TextStyle(fontSize: 11),
              ),
              Expanded(
                child: Slider(
                  min: 180,
                  max: 520,
                  value: _manualMaxHz.clamp(180.0, 520.0),
                  onChanged: (v) => setSheet(() => _manualMaxHz = v),
                ),
              ),
            ],
          ),
          ElevatedButton(
            onPressed: () async {
              await analyzer.setVocalRange(
                minHz: math.min(_manualMinHz, _manualMaxHz),
                maxHz: math.max(_manualMinHz, _manualMaxHz),
              );
              setSheet(() {});
              _showToast('Rentang vokal manual disimpan.');
            },
            child: const Text('Simpan Rentang Manual'),
          ),
        ],
      ),
    );
  }

  Widget _buildToolsAudioPanel(StateSetter setSheet) {
    final analyzer = PitchMaqamAnalyzer.instance;
    final maglis = MaglisController.instance;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: StudioPalette.bgCanvas,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: StudioPalette.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Text(
                'Metronome BPM',
                style: TextStyle(
                  fontFamily: 'cairo',
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                  color: StudioPalette.textPrimary,
                ),
              ),
              const Spacer(),
              Text(
                '$_metronomeBpm BPM',
                style: const TextStyle(
                  fontFamily: 'cairo',
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                  color: StudioPalette.cyan,
                ),
              ),
            ],
          ),
          Slider(
            min: 40,
            max: 160,
            value: _metronomeBpm.toDouble(),
            activeColor: StudioPalette.cyan,
            onChanged: (v) {
              _updateMetronomeBpm(v.round());
              setSheet(() {});
            },
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Aktifkan Metronome',
                style: TextStyle(fontFamily: 'cairo', fontSize: 12)),
            value: _metronomeOn,
            onChanged: (_) {
              _toggleMetronome();
              setSheet(() {});
            },
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Mode Headphone / Monitoring',
                style: TextStyle(fontFamily: 'cairo', fontSize: 12)),
            value: analyzer.headphoneMode,
            onChanged: (v) async {
              await analyzer.setHeadphoneMode(v);
              setSheet(() {});
            },
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Kunci Asli Maqam (Non-Transposisi)',
                style: TextStyle(fontFamily: 'cairo', fontSize: 12)),
            value: analyzer.useOriginalKey,
            onChanged: (v) async {
              await analyzer.setUseOriginalKey(v);
              setSheet(() {});
            },
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Auto-Qarar Otomatis',
                style: TextStyle(fontFamily: 'cairo', fontSize: 12)),
            value: analyzer.autoTonicEnabled,
            onChanged: (v) async {
              await analyzer.setAutoTonicEnabled(v);
              setSheet(() {});
            },
          ),
          if (maglis.inSession) ...[
            const SizedBox(height: 8),
            ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: StudioPalette.cyan,
                foregroundColor: Colors.black,
              ),
              onPressed: () {
                maglis.broadcastNaghamGuide(
                  _currentPreset,
                  tonicHz: analyzer.userTonicHz,
                );
                _showToast('Pola Maqam terkirim ke seluruh peserta Majlis!');
              },
              icon: const Icon(Icons.cast_connected_rounded, size: 17),
              label: const Text('Kirim Referensi ke Ruang Majlis'),
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _openHelpDialog() async {
    await showDialog<void>(
      context: context,
      builder: (dlgCtx) => AlertDialog(
        backgroundColor: StudioPalette.surface,
        title: const Text(
          'Panduan Cepat PitchLab PRO',
          style: TextStyle(
            fontFamily: 'cairo',
            fontSize: 15,
            fontWeight: FontWeight.w800,
            color: StudioPalette.textPrimary,
          ),
        ),
        content: const Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '1. Pilih Referensi: Ketuk Choose Reference untuk memilih salah satu dari 32 klip offline Maqam-478 atau frasa 8 Maqam.',
              style: TextStyle(
                  fontFamily: 'cairo',
                  fontSize: 12,
                  color: StudioPalette.textPrimary),
            ),
            SizedBox(height: 8),
            Text(
              '2. Rekam & Ikuti Garis Pitch: Tekan RECORD TAKE dan tirukan melodi. Garis hijau menandakan nada pas di koridor Maqam.',
              style: TextStyle(
                  fontFamily: 'cairo',
                  fontSize: 12,
                  color: StudioPalette.textPrimary),
            ),
            SizedBox(height: 8),
            Text(
              '3. Analisis & Perbaiki: Buka tab Analyze untuk skor /10 & grafik perbandingan, atau gunakan Tuner ±50¢, Drill & Metronome di Tools.',
              style: TextStyle(
                  fontFamily: 'cairo',
                  fontSize: 12,
                  color: StudioPalette.textPrimary),
            ),
          ],
        ),
        actions: [
          ElevatedButton(
            onPressed: () => Navigator.of(dlgCtx).pop(),
            child: const Text('Mengerti'),
          ),
        ],
      ),
    );
  }

  Future<void> _openAddNoteDialog(
    MaqamPhrasePreset preset,
    double activeProgress,
  ) async {
    final ctrl = TextEditingController();
    final timeSec = activeProgress.clamp(0.0, 1.0) * preset.durationSeconds;
    final res = await showDialog<String>(
      context: context,
      builder: (dlgCtx) => AlertDialog(
        backgroundColor: StudioPalette.surface,
        title: Text(
          'Catatan Detik ${timeSec.toStringAsFixed(1)}s',
          style: const TextStyle(
            fontFamily: 'cairo',
            fontSize: 14,
            color: StudioPalette.textPrimary,
          ),
        ),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(
            hintText: 'Mis. Ambil napas / cengkok ¼ nada',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dlgCtx).pop(),
            child: const Text('Batal'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(dlgCtx).pop(ctrl.text.trim()),
            child: const Text('Simpan'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (res != null && res.isNotEmpty) {
      await PitchMaqamAnalyzer.instance.addClipNote(
        presetId: preset.id,
        progress: activeProgress,
        timeSec: timeSec,
        text: res,
      );
    }
  }

  // ===========================================================================
  // SMALL REUSABLE DAW CHIPS & BUTTONS
  // ===========================================================================

  Widget _buildTeacherCaptureBanner() {
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 6, 12, 0),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: StudioPalette.recordRed.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: StudioPalette.recordRed),
      ),
      child: Row(
        children: [
          const Icon(Icons.fiber_manual_record_rounded,
              size: 16, color: StudioPalette.recordRed),
          const SizedBox(width: 8),
          Expanded(
            child: LinearProgressIndicator(
              value: _talqinProgress,
              color: StudioPalette.recordRed,
              backgroundColor: StudioPalette.border,
            ),
          ),
          const SizedBox(width: 10),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: StudioPalette.recordRed,
              foregroundColor: Colors.white,
            ),
            onPressed: () => unawaited(_finishTeacherReferenceCapture()),
            child: const Text('Selesai'),
          ),
        ],
      ),
    );
  }

  Widget _recordHeroButton({required bool isCompact}) {
    final bool rec = _micActive;
    final double outer = isCompact ? 58 : 60;
    final double inner = isCompact ? 46 : 48;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        GestureDetector(
          onTap: () => unawaited(_toggleRecordTake()),
          child: Container(
            width: outer,
            height: outer,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: StudioPalette.recordRed.withValues(alpha: rec ? 0.3 : 0.18),
              border: Border.all(
                color: StudioPalette.recordRed.withValues(alpha: 0.75),
                width: 2,
              ),
              boxShadow: [
                BoxShadow(
                  color: StudioPalette.recordRed.withValues(alpha: 0.32),
                  blurRadius: 14,
                  spreadRadius: 1,
                ),
              ],
            ),
            alignment: Alignment.center,
            child: Container(
              width: inner,
              height: inner,
              decoration: const BoxDecoration(
                shape: BoxShape.circle,
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [Color(0xFFF87171), Color(0xFFDC2626)],
                ),
              ),
              alignment: Alignment.center,
              child: Icon(
                rec ? Icons.stop_rounded : Icons.graphic_eq_rounded,
                color: Colors.white,
                size: isCompact ? 22 : 24,
              ),
            ),
          ),
        ),
        const SizedBox(height: 3),
        Text(
          rec
              ? 'STOP (${_formatMmSs(Duration(seconds: _recSeconds))})'
              : 'RECORD TAKE',
          style: TextStyle(
            fontFamily: 'cairo',
            fontSize: 9.2,
            fontWeight: FontWeight.w800,
            letterSpacing: 0.5,
            color: rec ? StudioPalette.recordRed : StudioPalette.textSecondary,
          ),
        ),
      ],
    );
  }

  Widget _transportRoundButton({
    required IconData icon,
    required String label,
    required bool active,
    required VoidCallback onTap,
    Color iconColor = StudioPalette.textPrimary,
    Color gradientStart = const Color(0xFF0EA5E9),
    Color gradientEnd = const Color(0xFF2563EB),
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: LinearGradient(
                  colors: active
                      ? [const Color(0xFF10B981), const Color(0xFF0D9488)]
                      : [gradientStart, gradientEnd],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                boxShadow: [
                  BoxShadow(
                    color: (active ? const Color(0xFF0D9488) : gradientEnd)
                        .withValues(alpha: 0.30),
                    blurRadius: 10,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: Icon(
                icon,
                size: 22,
                color: Colors.white,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              label,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontFamily: 'cairo',
                fontSize: 9.2,
                fontWeight: FontWeight.w900,
                color: active ? const Color(0xFF0D9488) : gradientEnd,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _compactIconChip({
    required IconData icon,
    required Color iconColor,
    required String tooltip,
    required VoidCallback onTap,
  }) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: iconColor.withValues(alpha: 0.28)),
            boxShadow: [
              BoxShadow(
                color: iconColor.withValues(alpha: 0.12),
                blurRadius: 6,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          child: Icon(icon, size: 16, color: iconColor),
        ),
      ),
    );
  }

  Widget _dawPillButton({
    required IconData icon,
    required Color iconColor,
    required String label,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: StudioPalette.border),
          boxShadow: [
            BoxShadow(
              color: const Color(0xFF0F172A).withValues(alpha: 0.04),
              blurRadius: 6,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 15, color: iconColor),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                label,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontFamily: 'cairo',
                  fontSize: 11.2,
                  fontWeight: FontWeight.w800,
                  color: StudioPalette.textPrimary,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _statusTag(IconData icon, Color color, String label) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 15, color: color),
          const SizedBox(width: 4),
          Text(
            label,
            style: TextStyle(
              fontFamily: 'cairo',
              fontSize: 11,
              fontWeight: FontWeight.w900,
              color: color,
            ),
          ),
        ],
      ),
    );
  }

  Widget _canvasOverlayChip({
    String? label,
    IconData? icon,
    required bool active,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(9),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4.5),
        decoration: BoxDecoration(
          color: active
              ? const Color(0xFF10B981)
              : const Color(0xFF1E293B).withValues(alpha: 0.84),
          borderRadius: BorderRadius.circular(9),
          border: Border.all(
            color: active
                ? const Color(0xFF6EE7B7)
                : Colors.white.withValues(alpha: 0.22),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null)
              Icon(
                icon,
                size: 13.5,
                color: Colors.white,
              ),
            if (label != null)
              Text(
                label,
                style: const TextStyle(
                  fontFamily: 'cairo',
                  fontSize: 10.2,
                  fontWeight: FontWeight.w800,
                  color: Colors.white,
                ),
              ),
          ],
        ),
      ),
    );
  }

  void _cycleAbLoopPoint() {
    final synth = MaqamToneSynthesizer.instance;
    final double curFrac = synth.isPlaying
        ? synth.playbackProgressNotifier.value.clamp(0.0, 0.96)
        : 0.15;
    final a = synth.loopStartFracNotifier.value;
    final b = synth.loopEndFracNotifier.value;

    if (a == null) {
      synth.setAbLoopRange(startFrac: curFrac, endFrac: null);
    } else if (b == null) {
      final double targetB = curFrac > a + 0.04
          ? curFrac.clamp(0.06, 1.0)
          : (a + 0.25).clamp(0.08, 1.0);
      synth.setAbLoopRange(startFrac: a, endFrac: targetB);
      if (synth.isPlaying) {
        unawaited(synth.seekFraction(a));
      }
    } else {
      synth.clearAbLoop();
    }
  }

  Widget _abLoopChip() {
    final synth = MaqamToneSynthesizer.instance;
    final a = synth.loopStartFracNotifier.value;
    final b = synth.loopEndFracNotifier.value;
    final String label = a == null
        ? 'Loop A'
        : (b == null ? 'Loop B' : 'A–B ×');
    final bool active = a != null;
    final bool ready = a != null && b != null;

    return Tooltip(
      message: a == null
          ? 'Tandai titik A untuk ulang cengkok'
          : (b == null ? 'Tandai titik B untuk mulai loop' : 'Hapus Loop A–B'),
      child: InkWell(
        onTap: _cycleAbLoopPoint,
        borderRadius: BorderRadius.circular(6),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
          decoration: BoxDecoration(
            color: ready
                ? StudioPalette.cyan.withValues(alpha: 0.2)
                : (active
                    ? StudioPalette.gold.withValues(alpha: 0.2)
                    : StudioPalette.surfaceElevated),
            borderRadius: BorderRadius.circular(6),
            border: Border.all(
              color: ready
                  ? StudioPalette.cyan
                  : (active ? StudioPalette.gold : StudioPalette.border),
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontFamily: 'cairo',
              fontSize: 9.5,
              fontWeight: FontWeight.w800,
              color: ready
                  ? StudioPalette.cyan
                  : (active
                      ? StudioPalette.gold
                      : StudioPalette.textSecondary),
            ),
          ),
        ),
      ),
    );
  }

  Widget _speedMenuChip() {
    return PopupMenuButton<double>(
      tooltip: 'Speed',
      color: StudioPalette.surfaceElevated,
      onSelected: (spd) {
        setState(() => _playbackSpeed = spd);
        unawaited(MaqamToneSynthesizer.instance.setSpeed(spd));
        if (QuranAudioService.instance.isPlaying) {
          unawaited(QuranAudioService.instance.setPlaybackSpeed(spd));
        }
      },
      itemBuilder: (_) => [
        for (final spd in _speedOptions)
          PopupMenuItem(
            value: spd,
            child: Text(
              _formatSpeed(spd),
              style: const TextStyle(fontFamily: 'cairo', fontSize: 12),
            ),
          ),
      ],
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
        decoration: BoxDecoration(
          color: StudioPalette.surfaceElevated,
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: StudioPalette.border),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              _formatSpeed(_playbackSpeed),
              style: const TextStyle(
                fontFamily: 'cairo',
                fontSize: 10.5,
                fontWeight: FontWeight.w800,
                color: StudioPalette.textPrimary,
              ),
            ),
            const Icon(Icons.arrow_drop_down_rounded,
                size: 14, color: StudioPalette.textSecondary),
          ],
        ),
      ),
    );
  }

  Widget _fxToggleChip({
    required IconData icon,
    required String label,
    required bool active,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(6),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        decoration: BoxDecoration(
          color: active
              ? StudioPalette.cyan.withValues(alpha: 0.16)
              : StudioPalette.surface,
          borderRadius: BorderRadius.circular(6),
          border: Border.all(
            color: active ? StudioPalette.cyan : StudioPalette.border,
          ),
        ),
        child: Row(
          children: [
            Icon(
              icon,
              size: 12,
              color:
                  active ? StudioPalette.cyan : StudioPalette.textSecondary,
            ),
            const SizedBox(width: 4),
            Expanded(
              child: Text(
                label,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: 'cairo',
                  fontSize: 9.8,
                  fontWeight: FontWeight.w700,
                  color: active
                      ? StudioPalette.cyan
                      : StudioPalette.textSecondary,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _sidebarSessionTile({
    required bool active,
    required String title,
    required String subtitle,
    String? trailing,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(7),
      child: Container(
        margin: const EdgeInsets.only(bottom: 4),
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
        decoration: BoxDecoration(
          color: active ? StudioPalette.surfaceElevated : Colors.transparent,
          borderRadius: BorderRadius.circular(7),
          border: Border.all(
            color: active
                ? StudioPalette.sky.withValues(alpha: 0.45)
                : Colors.transparent,
          ),
        ),
        child: Row(
          children: [
            Icon(
              Icons.play_arrow_rounded,
              size: 15,
              color: active ? StudioPalette.sky : StudioPalette.textMuted,
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: 'cairo',
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: active
                          ? StudioPalette.textPrimary
                          : StudioPalette.textSecondary,
                    ),
                  ),
                  Text(
                    subtitle,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontFamily: 'cairo',
                      fontSize: 9.2,
                      color: StudioPalette.textMuted,
                    ),
                  ),
                ],
              ),
            ),
            if (trailing != null)
              Text(
                trailing,
                style: const TextStyle(
                  fontFamily: 'cairo',
                  fontSize: 10,
                  fontWeight: FontWeight.w800,
                  color: StudioPalette.cyan,
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _sidebarActionRow({
    required IconData icon,
    required String label,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(7),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
        child: Row(
          children: [
            Icon(icon, size: 15, color: StudioPalette.textSecondary),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                label,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontFamily: 'cairo',
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: StudioPalette.textSecondary,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _miniStepBtn(String label, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(5),
      child: Container(
        width: 22,
        height: 20,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: StudioPalette.bgCanvas,
          borderRadius: BorderRadius.circular(5),
          border: Border.all(color: StudioPalette.border),
        ),
        child: Text(
          label,
          style: const TextStyle(
            fontFamily: 'cairo',
            fontSize: 11,
            fontWeight: FontWeight.w800,
            color: StudioPalette.textPrimary,
          ),
        ),
      ),
    );
  }

  Widget _sidebarMiniIconBtn({
    required IconData icon,
    required bool active,
    required String tooltip,
    required VoidCallback onTap,
  }) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(7),
        child: Container(
          height: 30,
          decoration: BoxDecoration(
            color: active
                ? StudioPalette.cyan.withValues(alpha: 0.2)
                : StudioPalette.bgCanvas,
            borderRadius: BorderRadius.circular(7),
            border: Border.all(
              color: active ? StudioPalette.cyan : StudioPalette.border,
            ),
          ),
          child: Icon(
            icon,
            size: 16,
            color: active ? StudioPalette.cyan : StudioPalette.textSecondary,
          ),
        ),
      ),
    );
  }

  Widget _modalTabChip(String label, bool active, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          color: active
              ? StudioPalette.cyan.withValues(alpha: 0.16)
              : StudioPalette.bgCanvas,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: active ? StudioPalette.cyan : StudioPalette.border,
          ),
        ),
        child: Text(
          label,
          textAlign: TextAlign.center,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontFamily: 'cairo',
            fontSize: 11,
            fontWeight: FontWeight.w700,
            color: active ? StudioPalette.cyan : StudioPalette.textSecondary,
          ),
        ),
      ),
    );
  }

  Widget _metricBadge(String text, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(5),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontFamily: 'cairo',
          fontSize: 10,
          fontWeight: FontWeight.w800,
          color: color,
        ),
      ),
    );
  }

  Widget _legendPill(String label, Color color) {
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
          style: const TextStyle(
            fontFamily: 'cairo',
            fontSize: 10,
            color: StudioPalette.textSecondary,
          ),
        ),
      ],
    );
  }
}

class _LegendDot extends StatelessWidget {
  final Color color;
  final String label;

  const _LegendDot({required this.color, required this.label});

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
          style: const TextStyle(
            fontFamily: 'cairo',
            fontSize: 10,
            color: StudioPalette.textSecondary,
          ),
        ),
      ],
    );
  }
}
