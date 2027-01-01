import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../audio/hafiz_celebration_sound.dart';
import '../../audio/maqam_tone_synthesizer.dart';
import '../../audio/quran_audio_service.dart';
import '../../core/app_audio_processor.dart';
import '../../core/app_state.dart';
import '../../core/hafiz_guided_session_store.dart';
import '../../core/hafiz_program_service.dart';
import '../../core/hafiz_srs_service.dart';
import '../../core/highlighting_controller.dart';
import '../../core/prayer_ring_remote_service.dart';
import 'dialogs/quran_tafsir_chat_sheet.dart';
import 'hafiz_celebration_widgets.dart';
import 'hafiz_kids_ui.dart';

/// **Step 3: Uji Setoran per Ayat + Hasil Uji AI & Bandingkan Suara (Kamu vs Qari)**.
///
/// Uses a **single-mic 16kHz PCM pipeline** that simultaneously:
/// 1. Feeds mi-qro's existing on-device Sherpa-ONNX Arabic ASR (`HighlightingController`)
///    for REAL word-level memorization accuracy scoring (not just duration guessing!).
/// 2. Records the user's exact vocal clip per ayah into lightweight mono WAV bytes
///    so the Results screen lets the user (or parent/teacher) compare **Kamu vs Qari**
///    audio side-by-side per ayah!
class HafizGuidedExamScreen extends StatefulWidget {
  final HighlightingController controller;
  final int surah;
  final int startAyah;
  final int endAyah;
  final VoidCallback? onOpenMhqExam;

  const HafizGuidedExamScreen({
    super.key,
    required this.controller,
    required this.surah,
    required this.startAyah,
    required this.endAyah,
    this.onOpenMhqExam,
  });

  static Future<void> show(
    BuildContext context, {
    required HighlightingController controller,
    required int surah,
    required int startAyah,
    required int endAyah,
    VoidCallback? onOpenMhqExam,
  }) {
    return Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => HafizGuidedExamScreen(
          controller: controller,
          surah: surah,
          startAyah: startAyah,
          endAyah: endAyah,
          onOpenMhqExam: onOpenMhqExam,
        ),
      ),
    );
  }

  @override
  State<HafizGuidedExamScreen> createState() => _HafizGuidedExamScreenState();
}

class _HafizGuidedExamScreenState extends State<HafizGuidedExamScreen>
    with TickerProviderStateMixin {
  final QuranAudioService _audio = QuranAudioService.instance;
  final MaqamToneSynthesizer _synth = MaqamToneSynthesizer.instance;
  final HafizSrsService _srs = HafizSrsService.instance;
  final HafizGuidedSessionStore _store = HafizGuidedSessionStore.instance;

  late int _surah;
  late int _startAyah;
  late int _endAyah;
  late int _activeAyah;

  bool _showingResults = false;
  int? _playingUserResultAyah;
  int? _celebrationAyahNum;
  int? _celebrationAyahScore;
  bool _playedResultsFanfare = false;

  // Auto-Talqin defaults to OFF so it never interrupts live voice detection unless toggled ON
  bool _autoTalqin = false;

  // Per-ayah hints used during current ayah
  // 0 = hidden, 1 = opening (2 words), 2 = full ayah
  int _revealedTextMode = 0;
  bool _peekedFull = false;
  bool _peekedOpening = false;
  bool _playedFull = false;
  bool _playedOpening = false;

  // Collected results keyed by ayah number
  final Map<int, GuidedAyahTestResult> _resultsByAyah = {};

  // Live Mushaf AI pipeline state (real-time word reveal + klink points + red dong-dong)
  final AppAudioProcessor _audioProc = AppAudioProcessor();
  final List<int> _recordedPcm = <int>[];
  final Set<int> _liveAiMatchedWords = <int>{};
  final Set<int> _liveAiYellowWords = <int>{};
  final Set<int> _liveAiWrongWords = <int>{};
  final Set<int> _talqinHintedWords = <int>{};
  bool _isRecording = false;
  bool _isStartingMic = false;
  bool _aiEngineActive = false;
  bool _ctrlListenerAttached = false;
  bool _asrTextListenerAttached = false;
  bool _ayahCompletedInLive = false;
  double _liveLevel = 0.0;
  DateTime? _recStartedAt;
  Timer? _talqinWatchdog;
  Timer? _autoAdvanceTimer;
  Timer? _celebrationDelayTimer;
  Timer? _mistakeFlashTimer;
  DateTime _lastWordProgressAt = DateTime.now();
  DateTime _lastTalqinWhisperAt = DateTime.fromMillisecondsSinceEpoch(0);
  DateTime _lastMismatchBeepAt = DateTime.fromMillisecondsSinceEpoch(0);
  bool _wasAudioSpeaking = false;
  DateTime _micEchoMuteUntil = DateTime.fromMillisecondsSinceEpoch(0);
  String _lastCheckedAsrText = '';
  int _sessionPoints = 0;
  int _ayahMistakeCount = 0;
  int _totalMistakeCount = 0;
  String _floatingPointLabel = '+5 ★';
  bool _floatingPointIsPenalty = false;
  bool _mistakeFlashActive = false;
  String? _bannerNotice;
  String? _talqinHintArabic;

  late final AnimationController _pointPopCtrl;
  late final AnimationController _mistakeShakeCtrl;

  /// Live projected Ayah score (starts at 100%, deducts 5% per mistake & hint penalties).
  int get _liveAyahScorePercent {
    int score =
        100 - (_ayahMistakeCount * GuidedAyahTestResult.penaltyPerMistakePercent);
    if (_peekedFull) score -= 15;
    if (_peekedOpening) score -= 6;
    if (_playedFull) score -= 10;
    if (_playedOpening) score -= 4;
    return score.clamp(0, 100);
  }

  @override
  void initState() {
    super.initState();
    _surah = widget.surah;
    final maxA = QuranMetadata.getAyahCount(_surah).clamp(1, 286);
    _startAyah = widget.startAyah.clamp(1, maxA);
    _endAyah = widget.endAyah.clamp(_startAyah, maxA);
    _activeAyah = _startAyah;
    _pointPopCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 780),
    );
    _mistakeShakeCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 420),
    );
    unawaited(HafizCelebrationSound.instance.ensureLoaded());
    unawaited(
      _store.recordActivity(
        surah: _surah,
        startAyah: _startAyah,
        endAyah: _endAyah,
        stepMode: 'uji',
      ),
    );
    // Real-time instant AI listening on entry — no "Rekam" button required!
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        unawaited(_startLiveAi(autoStart: true));
      }
    });
    unawaited(_initRingRemote());
  }

  Future<void> _initRingRemote() async {
    final ring = PrayerRingRemoteService.instance;
    await ring.ensureLoaded();
    if (!mounted) return;
    await ring.registerConsumer(
      'hafiz_exam',
      onAction: _handleRingAction,
    );
  }

  void _handleRingAction(PrayerRingAction action, RingSignalEvent event) {
    if (!mounted) return;
    final app = AppState.instance;
    switch (action) {
      case PrayerRingAction.nextAyah:
        if (_activeAyah < _endAyah) {
          unawaited(_selectAyah(_activeAyah + 1));
        }
        break;
      case PrayerRingAction.prevAyah:
        if (_activeAyah > _startAyah) {
          unawaited(_selectAyah(_activeAyah - 1));
        }
        break;
      case PrayerRingAction.nextRakaat:
        final next = _activeAyah < _endAyah ? _activeAyah + 1 : _startAyah;
        unawaited(_selectAyah(next));
        break;
      case PrayerRingAction.toggleMic:
        if (!_isStartingMic) {
          unawaited(_toggleRecordAyah());
        }
        break;
      case PrayerRingAction.toggleTalqin:
        _toggleAutoTalqin();
        break;
      case PrayerRingAction.toggleSambungAyat:
        HapticFeedback.selectionClick();
        setState(() {
          _revealedTextMode = _revealedTextMode == 1 ? 0 : 1;
          if (_revealedTextMode == 1) _peekedOpening = true;
        });
        break;
      case PrayerRingAction.toggleTajwid:
        final nextTajwid = app.currentMode != AppMode.tajweed;
        app.setMode(nextTajwid ? AppMode.tajweed : AppMode.wordChecker);
        widget.controller.setTajweedMode(nextTajwid);
        break;
      case PrayerRingAction.toggleHideAyat:
        HapticFeedback.selectionClick();
        setState(() {
          _revealedTextMode = _revealedTextMode == 0 ? 2 : 0;
          if (_revealedTextMode == 2) _peekedFull = true;
        });
        break;
      case PrayerRingAction.toggleTranslation:
        unawaited(app.toggleInlineTranslation());
        break;
      case PrayerRingAction.togglePlayerMode:
        HapticFeedback.selectionClick();
        if (_audio.isPlaying) {
          unawaited(_audio.stop());
        } else {
          setState(() => _playedFull = true);
          unawaited(_audio.play(
            surah: _surah,
            ayah: _activeAyah,
            continuous: false,
          ));
        }
        break;
      case PrayerRingAction.none:
        break;
    }
  }

  @override
  void dispose() {
    unawaited(
      PrayerRingRemoteService.instance.unregisterConsumer('hafiz_exam'),
    );
    _celebrationDelayTimer?.cancel();
    _autoAdvanceTimer?.cancel();
    _mistakeFlashTimer?.cancel();
    _talqinWatchdog?.cancel();
    _pointPopCtrl.dispose();
    _mistakeShakeCtrl.dispose();
    unawaited(_stopRecording(saveResult: false, disposeAudio: true));
    unawaited(_audio.stop());
    unawaited(_synth.stop());
    super.dispose();
  }

  bool get _isId => AppState.instance.isIndonesian;

  int get _totalAyahs => (_endAyah - _startAyah + 1).clamp(1, 286);

  String _surahName(int s) {
    final meta = widget.controller.repository.surahMetadata;
    if (s >= 1 && s <= meta.length) return meta[s - 1].surahNameEn;
    return QuranMetadata.getSurahNameEnglish(s);
  }

  List<String> _wordsFor(int surah, int ayah) {
    return widget.controller.repository.getVerse(surah, ayah)?.uthmaniWords ??
        const <String>[];
  }

  double _estimateQariDurationSec(List<String> words) {
    // Average Murattal recitation cadence ~0.95s/word (minimum 3.0s)
    return math.max(3.0, words.length * 0.95);
  }

  Future<void> _bindControllerToActiveAyah({bool fullSurahInit = false}) async {
    final ctrl = widget.controller;
    ctrl.clearAudio();
    ctrl.setRemoteReciting(false);
    if (fullSurahInit ||
        ctrl.targetSurah != _surah ||
        !ctrl.isEngineSyncedToSurah(_surah)) {
      await ctrl.setTargetSurah(
        _surah,
        preserveOtherSurahStates: false,
        clearTargetSurah: true,
      );
    }
    if (!mounted) return;
    ctrl.setManualAyah(_surah, _activeAyah);
    ctrl.clearHighlightsForwardFrom(_surah, _activeAyah);
    ctrl.startRecordingSession();
    _lastCheckedAsrText = ctrl.debugRecognizedText.value;
    if (!_ctrlListenerAttached) {
      ctrl.addListener(_onAsrWordTick);
      _ctrlListenerAttached = true;
    }
    if (!_asrTextListenerAttached) {
      ctrl.debugRecognizedText.addListener(_onAsrTranscriptCheck);
      _asrTextListenerAttached = true;
    }
    _audioProc.clearBuffer();
  }

  Future<void> _selectAyah(int ayah) async {
    final clamped = ayah.clamp(_startAyah, _endAyah);
    if (clamped == _activeAyah && !_isRecording) return;
    HapticFeedback.selectionClick();
    _celebrationDelayTimer?.cancel();
    _autoAdvanceTimer?.cancel();
    final bool wasListening = _isRecording;
    if (wasListening &&
        _liveAiMatchedWords.isNotEmpty &&
        !_ayahCompletedInLive) {
      _saveCurrentAyahResult(celebrateNow: false);
    }
    unawaited(_audio.stop());
    if (!mounted) return;
    setState(() {
      _activeAyah = clamped;
      _revealedTextMode = 0;
      _peekedFull = false;
      _peekedOpening = false;
      _playedFull = false;
      _playedOpening = false;
      _recordedPcm.clear();
      _liveAiMatchedWords.clear();
      _liveAiYellowWords.clear();
      _liveAiWrongWords.clear();
      _talqinHintedWords.clear();
      _ayahMistakeCount = 0;
      _ayahCompletedInLive = false;
      _mistakeFlashActive = false;
      _talqinHintArabic = null;
      _recStartedAt = DateTime.now();
      _lastWordProgressAt = DateTime.now();
      _lastCheckedAsrText = widget.controller.debugRecognizedText.value;
      _bannerNotice = wasListening
          ? (_isId
              ? '🎙️ AI Aktif • Bacakan Ayat $clamped langsung! Kata benar otomatis terbuka.'
              : '🎙️ Live AI active • Recite Ayah $clamped now!')
          : null;
    });
    if (wasListening && _aiEngineActive) {
      // Seamless real-time ayah switch without tearing down hardware mic!
      await _bindControllerToActiveAyah(fullSurahInit: false);
    } else if (!wasListening) {
      unawaited(_startLiveAi(autoStart: true));
    }
  }

  Future<void> _toggleRecordAyah() async {
    if (_isRecording) {
      await _stopRecording(saveResult: _liveAiMatchedWords.isNotEmpty);
      return;
    }
    await _startLiveAi(autoStart: false);
  }

  Future<void> _startLiveAi({required bool autoStart}) async {
    if (_isRecording || _isStartingMic) return;

    if (!autoStart) HapticFeedback.mediumImpact();
    _celebrationDelayTimer?.cancel();
    _autoAdvanceTimer?.cancel();
    await _audio.stop();
    await _synth.stop();
    if (!mounted) return;
    setState(() {
      _isStartingMic = true;
      _bannerNotice = _isId
          ? 'Menyiapkan Deteksi Suara AI Real-Time...'
          : 'Starting real-time AI voice detection...';
      _talqinHintArabic = null;
      _revealedTextMode = 0; // Hide text until AI detects spoken words!
      _liveAiMatchedWords.clear();
      _liveAiYellowWords.clear();
      _liveAiWrongWords.clear();
      _talqinHintedWords.clear();
      _ayahMistakeCount = 0;
      _ayahCompletedInLive = false;
      _mistakeFlashActive = false;
    });

    try {
      // 1. Ensure existing Mushaf Sherpa-ONNX Arabic AI pipeline is ready
      bool aiReady = false;
      final ensureAi = AppState.instance.onPracticeStudioEnsureAiReady;
      if (ensureAi != null) {
        try {
          aiReady = await ensureAi(autoStart ? null : context);
        } catch (_) {
          aiReady = false;
        }
      }
      if (!mounted) return;
      if (!aiReady) {
        setState(() {
          _isStartingMic = false;
          _bannerNotice = _isId
              ? 'Ketuk tombol di bawah untuk mengaktifkan Model AI Suara.'
              : 'Tap below to activate the AI voice model.';
        });
        return;
      }

      // 2. Check mic permission via Mushaf's AppAudioProcessor (exact 16kHz 480ms pipeline)
      final allowed = await _audioProc.hasPermission();
      if (!allowed) {
        if (mounted) {
          setState(() {
            _isStartingMic = false;
            _bannerNotice = autoStart
                ? (_isId
                    ? 'Ketuk tombol "Aktifkan Deteksi AI" di bawah untuk mulai baca langsung.'
                    : 'Tap "Enable Live AI" below to start live recitation.')
                : (_isId
                    ? 'Izin mikrofon ditolak. Aktifkan izin mikrofon untuk membaca ayat.'
                    : 'Microphone permission denied.');
          });
        }
        return;
      }

      // 3. Bind Mushaf HighlightingController pipeline (exact same tracker as Mushaf!)
      _aiEngineActive = true;
      await _bindControllerToActiveAyah(fullSurahInit: true);
      if (!mounted) return;

      _recordedPcm.clear();
      _isRecording = true;
      _isStartingMic = false;
      _wasAudioSpeaking = false;
      _micEchoMuteUntil = DateTime.fromMillisecondsSinceEpoch(0);
      _recStartedAt = DateTime.now();
      _lastWordProgressAt = DateTime.now();

      // 4. Start Mushaf's AppAudioProcessor stream (exact 480ms Float32 16kHz chunks)
      await _audioProc.start(
        onChunk: (Float32List chunk, bool isFinal) {
          if (!mounted || !_isRecording || chunk.isEmpty) return;
          // Software mute while Qari / Auto-Talqin is buffering or speaking, plus
          // a 520ms post-playback acoustic echo guard so speaker audio never leaks into AI!
          final bool audioBusy =
              _audio.isPlaying || _audio.isBuffering || _synth.isPlaying;
          if (audioBusy) {
            _wasAudioSpeaking = true;
            return;
          }
          final DateTime now = DateTime.now();
          if (_wasAudioSpeaking) {
            _wasAudioSpeaking = false;
            _micEchoMuteUntil = now.add(const Duration(milliseconds: 520));
            _audioProc.clearBuffer();
            _lastCheckedAsrText = widget.controller.debugRecognizedText.value;
            _lastWordProgressAt = now;
            return;
          }
          if (now.isBefore(_micEchoMuteUntil)) {
            _audioProc.clearBuffer();
            _lastCheckedAsrText = widget.controller.debugRecognizedText.value;
            return;
          }
          if (widget.controller.isAudioActive) {
            widget.controller.clearAudio();
          }
          if (_aiEngineActive) {
            widget.controller.feed(chunk, isFinal: isFinal);
          }

          double sumSq = 0.0;
          final bool keepRecording = _recordedPcm.length < 16000 * 90;
          for (int i = 0; i < chunk.length; i++) {
            final double s = chunk[i];
            sumSq += s * s;
            if (keepRecording) {
              _recordedPcm.add((s * 32767.0).round().clamp(-32768, 32767));
            }
          }
          final rms = math.sqrt(sumSq / math.max(1, chunk.length));
          final lvl = (rms * 5.0).clamp(0.0, 1.0);
          if ((lvl - _liveLevel).abs() > 0.06) {
            setState(() => _liveLevel = lvl);
          }
        },
      );

      if (!mounted) {
        await _audioProc.stop();
        return;
      }

      // 5. Auto-Talqin watchdog: whispers next 1-2 words if stalled or after mistake
      _talqinWatchdog?.cancel();
      _talqinWatchdog = Timer.periodic(
        const Duration(milliseconds: 850),
        (_) => _checkAutoTalqin(),
      );

      if (mounted) {
        setState(() {
          _bannerNotice = _isId
              ? '🎙️ AI Aktif • Bacakan Ayat $_activeAyah langsung! Kata benar otomatis terbuka.'
              : '🎙️ Live AI active • Recite Ayah $_activeAyah! Correct words reveal automatically.';
        });
      }
    } catch (e) {
      await _stopRecording(saveResult: false);
      if (mounted) {
        setState(() {
          _isStartingMic = false;
          _bannerNotice = autoStart
              ? (_isId
                  ? 'Ketuk "Aktifkan Deteksi AI" di bawah untuk mulai baca langsung.'
                  : 'Tap "Enable Live AI" below to start live detection.')
              : 'Mic error: $e';
        });
      }
    }
  }

  void _toggleAutoTalqin() {
    HapticFeedback.selectionClick();
    final bool next = !_autoTalqin;
    setState(() {
      _autoTalqin = next;
      if (!next) {
        _talqinHintArabic = null;
      } else {
        _lastWordProgressAt = DateTime.now();
      }
    });
    if (!next) {
      unawaited(_audio.stop());
    }
  }

  void _checkAutoTalqin() {
    if (!mounted || !_isRecording || !_autoTalqin || _ayahCompletedInLive) {
      return;
    }
    if (_audio.isPlaying || _audio.isBuffering || _synth.isPlaying) return;
    final words = _wordsFor(_surah, _activeAyah);
    if (words.isEmpty || _liveAiMatchedWords.length >= words.length) return;

    final now = DateTime.now();
    // Trigger faster (2.8s) if a mistake just happened, otherwise 4.2s stall
    final int stallThresholdMs = _liveAiWrongWords.isNotEmpty ? 2800 : 4200;
    if (now.difference(_lastWordProgressAt).inMilliseconds < stallThresholdMs) {
      return;
    }
    if (now.difference(_lastTalqinWhisperAt).inMilliseconds < 5800) return;

    int nextIdx = -1;
    for (int i = 0; i < words.length; i++) {
      if (!_liveAiMatchedWords.contains(i)) {
        nextIdx = i;
        break;
      }
    }
    if (nextIdx < 0) return;

    _lastTalqinWhisperAt = now;
    final int endIdx = math.min(words.length - 1, nextIdx + 1);
    setState(() {
      _talqinHintedWords.add(nextIdx);
      _talqinHintArabic = words.sublist(nextIdx, endIdx + 1).join(' ');
      _bannerNotice = _isId ? '💡 Auto-Talqin:' : '💡 Auto-Talqin:';
    });
    unawaited(
      _audio.playWord(
        surah: _surah,
        ayah: _activeAyah,
        wordIndex: nextIdx,
        endWordIndex: endIdx,
      ),
    );
  }

  void _triggerMistakeFeedback(int wordIdx) {
    HapticFeedback.heavyImpact();
    unawaited(HafizCelebrationSound.instance.playWrongBeep());
    _ayahMistakeCount++;
    _totalMistakeCount++;
    _liveAiWrongWords.add(wordIdx);
    _sessionPoints = math.max(
      0,
      _sessionPoints - GuidedAyahTestResult.penaltyPerMistakePoints,
    );
    if (AppState.instance.isKidsMode) {
      unawaited(AppState.instance.awardKidsProgress(heartDelta: -1));
    }
    _floatingPointIsPenalty = true;
    _floatingPointLabel =
        '-${GuidedAyahTestResult.penaltyPerMistakePercent}% • -${GuidedAyahTestResult.penaltyPerMistakePoints} ★';
    _pointPopCtrl.forward(from: 0.0);
    _mistakeShakeCtrl.forward(from: 0.0);
    _mistakeFlashTimer?.cancel();
    _mistakeFlashTimer = Timer(const Duration(milliseconds: 1200), () {
      if (mounted) setState(() => _mistakeFlashActive = false);
    });
    final int liveScore = _liveAyahScorePercent;
    setState(() {
      _mistakeFlashActive = true;
      _talqinHintArabic = null;
      _bannerNotice = _isId
          ? (_autoTalqin
              ? '🔴 Beep! Bacaan salah di kata ke-${wordIdx + 1} (Skor -${GuidedAyahTestResult.penaltyPerMistakePercent}% → $liveScore%) — ulangi atau dengar Auto-Talqin.'
              : '🔴 Beep! Bacaan salah di kata ke-${wordIdx + 1} (Skor -${GuidedAyahTestResult.penaltyPerMistakePercent}% → $liveScore%) — ulangi bacaan.')
          : (_autoTalqin
              ? '🔴 Beep! Mistake on word ${wordIdx + 1} (Score -${GuidedAyahTestResult.penaltyPerMistakePercent}% → $liveScore%) — retry or listen to Auto-Talqin.'
              : '🔴 Beep! Mistake on word ${wordIdx + 1} (Score -${GuidedAyahTestResult.penaltyPerMistakePercent}% → $liveScore%) — try again.');
    });
  }

  /// Secondary live voice mismatch guard: detects clearly wrong spoken Arabic words
  /// from Sherpa-ONNX transcript even before the Mushaf tracker marks `st == 3`.
  void _onAsrTranscriptCheck() {
    if (!mounted || !_isRecording || !_aiEngineActive || _ayahCompletedInLive) {
      return;
    }
    if (_audio.isPlaying ||
        _audio.isBuffering ||
        _synth.isPlaying ||
        _wasAudioSpeaking ||
        DateTime.now().isBefore(_micEchoMuteUntil)) {
      return;
    }

    final String current = widget.controller.debugRecognizedText.value;
    if (current.isEmpty || current == _lastCheckedAsrText) return;

    final String suffix = current.startsWith(_lastCheckedAsrText)
        ? current.substring(_lastCheckedAsrText.length).trim()
        : current.trim();
    if (suffix.length < 3) return;

    final now = DateTime.now();
    // Respect natural streaming cadence after a valid match & prevent beep spam
    if (now.difference(_lastWordProgressAt).inMilliseconds < 1300) return;
    if (now.difference(_lastMismatchBeepAt).inMilliseconds < 1800) return;

    final words = _wordsFor(_surah, _activeAyah);
    if (words.isEmpty) return;
    int nextIdx = -1;
    for (int i = 0; i < words.length; i++) {
      if (!_liveAiMatchedWords.contains(i)) {
        nextIdx = i;
        break;
      }
    }
    if (nextIdx < 0) return;

    final acceptable = <String>[
      words[nextIdx],
      if (nextIdx > 0) words[nextIdx - 1],
      if (nextIdx + 1 < words.length) words[nextIdx + 1],
    ];

    if (HafizVoiceMistakeHelper.isClearWrongSpokenWord(
      spokenSuffix: suffix,
      acceptableTargetWords: acceptable,
    )) {
      _lastMismatchBeepAt = now;
      _lastCheckedAsrText = current;
      _triggerMistakeFeedback(nextIdx);
    }
  }

  void _onAsrWordTick() {
    if (!mounted || !_isRecording || !_aiEngineActive) return;
    final words = _wordsFor(_surah, _activeAyah);
    if (words.isEmpty) return;

    int newlyMatched = 0;
    int? newlyWrongIdx;

    for (int i = 0; i < words.length; i++) {
      final int? st =
          widget.controller.getWordStatus(_activeAyah, i, surah: _surah);
      if (st == 3) {
        // Red mistake detected by Mushaf AI pipeline!
        if (_liveAiWrongWords.add(i)) {
          newlyWrongIdx = i;
        }
      } else if (st == 1 || st == 2 || st == 4) {
        // Correct / passed word detected by Mushaf AI pipeline!
        _liveAiWrongWords.remove(i);
        if (st == 2) {
          _liveAiYellowWords.add(i);
        }
        if (_liveAiMatchedWords.add(i)) {
          newlyMatched++;
          _lastWordProgressAt = DateTime.now();
        }
      }
    }

    if (newlyWrongIdx != null) {
      _lastMismatchBeepAt = DateTime.now();
      _lastCheckedAsrText = widget.controller.debugRecognizedText.value;
      _triggerMistakeFeedback(newlyWrongIdx);
    }

    if (newlyMatched > 0) {
      _lastCheckedAsrText = widget.controller.debugRecognizedText.value;
      final int earned = newlyMatched * 5;
      _sessionPoints += earned;
      if (AppState.instance.isKidsMode) {
        unawaited(AppState.instance.awardKidsProgress(xp: newlyMatched * 10));
      }
      _floatingPointIsPenalty = false;
      _floatingPointLabel = '+$earned ★';
      _pointPopCtrl.forward(from: 0.0);

      final bool ayahDone = _liveAiMatchedWords.length >= words.length ||
          widget.controller
              .completedAyahsFor(_surah)
              .contains(_activeAyah);

      if (ayahDone && !_ayahCompletedInLive) {
        _ayahCompletedInLive = true;
        _sessionPoints += 20;
        if (AppState.instance.isKidsMode) {
          unawaited(
            AppState.instance.awardKidsProgress(
              xp: 50,
              coins: 10,
              streakDelta: 1,
            ),
          );
        }
        _floatingPointIsPenalty = false;
        _floatingPointLabel = '+${earned + 20} ★';
        _pointPopCtrl.forward(from: 0.0);
        // Mark all words revealed on full ayah completion so user can read
        // the complete ayah clearly before the celebration dialog appears.
        for (int i = 0; i < words.length; i++) {
          _liveAiMatchedWords.add(i);
        }
        final int? nextAyah = _activeAyah < _endAyah ? _activeAyah + 1 : null;
        _saveCurrentAyahResult(
          celebrateNow: true,
          autoAdvanceNextAyah: nextAyah,
        );
        if (nextAyah == null) {
          unawaited(_stopRecording(saveResult: false));
        }
      } else {
        HapticFeedback.lightImpact();
        unawaited(
          HafizCelebrationSound.instance.playWordPop(
            comboIndex: _liveAiMatchedWords.length - 1,
          ),
        );
        setState(() {});
      }
    }
  }

  void _saveCurrentAyahResult({
    required bool celebrateNow,
    int? autoAdvanceNextAyah,
  }) {
    final words = _wordsFor(_surah, _activeAyah);
    Uint8List? wavBytes;
    double durSec = _recStartedAt != null
        ? DateTime.now().difference(_recStartedAt!).inMilliseconds / 1000.0
        : 0.0;
    if (_recordedPcm.length >= 1600) {
      final pcm = Int16List.fromList(_recordedPcm);
      wavBytes = MaqamToneSynthesizer.encodeWavMono16(pcm, sampleRate: 16000);
      durSec = pcm.length / 16000.0;
    }

    final hinted = <int>{..._talqinHintedWords};
    if (_peekedFull) {
      for (int i = 0; i < words.length; i++) {
        hinted.add(i);
      }
    } else if (_peekedOpening) {
      for (int i = 0; i < math.min(2, words.length); i++) {
        hinted.add(i);
      }
    }

    final result = GuidedAyahTestResult(
      surah: _surah,
      ayah: _activeAyah,
      words: words,
      aiMatchedWordIndices: Set<int>.from(_liveAiMatchedWords),
      hintedWordIndices: hinted,
      mistakeCount: _ayahMistakeCount,
      usedAiScoring: _aiEngineActive,
      peekedFullAyah: _peekedFull,
      peekedOpening: _peekedOpening,
      playedFullAudio: _playedFull,
      playedOpeningAudio: _playedOpening,
      userDurationSec: durSec,
      estimatedQariSec: _estimateQariDurationSec(words),
      recordedWavBytes: wavBytes,
    );

    _resultsByAyah[_activeAyah] = result;
    if (!mounted) return;

    final int completedAyah = _activeAyah;
    final bool celebrate = celebrateNow && result.accuracyPercent >= 75;
    if (celebrate) {
      HapticFeedback.heavyImpact();
      unawaited(HafizCelebrationSound.instance.playAyahCompleteChime());
    } else {
      HapticFeedback.mediumImpact();
    }

    _celebrationDelayTimer?.cancel();
    _autoAdvanceTimer?.cancel();

    setState(() {
      _talqinHintArabic = null;
      if (_activeAyah < _endAyah) {
        _bannerNotice = _isId
            ? '✨ MasyaAllah! Ayat $_activeAyah lulus AI (${result.accuracyPercent}%). Lanjut ke Ayat ${_activeAyah + 1}...'
            : '✨ Ayah $_activeAyah passed (${result.accuracyPercent}%). Moving to Ayah ${_activeAyah + 1}...';
      } else {
        _bannerNotice = _isId
            ? '🎉 Semua ayat lulus deteksi AI! Tekan "Lihat Hasil Uji" di bawah.'
            : '🎉 Block passed! Tap "View Results" below.';
      }
    });

    // Give the user 1.6s to see the complete revealed ayah before showing the
    // Mumtaz celebration dialog (or advancing to the next ayah).
    if (celebrate) {
      _celebrationDelayTimer = Timer(const Duration(milliseconds: 1600), () {
        if (!mounted || _showingResults || _activeAyah != completedAyah) return;
        setState(() {
          _celebrationAyahNum = completedAyah;
          _celebrationAyahScore = result.accuracyPercent;
        });
        if (autoAdvanceNextAyah != null) {
          _autoAdvanceTimer?.cancel();
          _autoAdvanceTimer = Timer(const Duration(milliseconds: 2400), () {
            if (!mounted || _showingResults) return;
            setState(() {
              _celebrationAyahNum = null;
              _celebrationAyahScore = null;
            });
            unawaited(_selectAyah(autoAdvanceNextAyah));
          });
        }
      });
    } else if (autoAdvanceNextAyah != null) {
      _autoAdvanceTimer = Timer(const Duration(milliseconds: 1600), () {
        if (!mounted || _showingResults || _activeAyah != completedAyah) return;
        unawaited(_selectAyah(autoAdvanceNextAyah));
      });
    }
  }

  Future<void> _stopRecording({
    required bool saveResult,
    bool disposeAudio = false,
  }) async {
    final wasRecording = _isRecording;
    _isRecording = false;
    _isStartingMic = false;
    _wasAudioSpeaking = false;
    _micEchoMuteUntil = DateTime.fromMillisecondsSinceEpoch(0);
    _liveLevel = 0.0;
    _talqinWatchdog?.cancel();
    _talqinWatchdog = null;

    if (_ctrlListenerAttached) {
      widget.controller.removeListener(_onAsrWordTick);
      _ctrlListenerAttached = false;
    }
    if (_asrTextListenerAttached) {
      widget.controller.debugRecognizedText.removeListener(_onAsrTranscriptCheck);
      _asrTextListenerAttached = false;
    }

    if (_aiEngineActive && wasRecording) {
      try {
        widget.controller.finalize();
      } catch (_) {}
    }

    try {
      if (disposeAudio) {
        await _audioProc.dispose();
      } else {
        await _audioProc.stop();
      }
    } catch (_) {}

    if (!saveResult || !wasRecording || _ayahCompletedInLive) {
      if (mounted) setState(() {});
      return;
    }

    final words = _wordsFor(_surah, _activeAyah);
    if (_aiEngineActive) {
      for (int i = 0; i < words.length; i++) {
        final st =
            widget.controller.getWordStatus(_activeAyah, i, surah: _surah);
        if (st == 1 || st == 2 || st == 4) {
          _liveAiMatchedWords.add(i);
        }
      }
    }
    _saveCurrentAyahResult(celebrateNow: true);
  }

  void _openResultsView() {
    HapticFeedback.selectionClick();
    _celebrationDelayTimer?.cancel();
    _autoAdvanceTimer?.cancel();
    unawaited(_stopRecording(saveResult: false));
    unawaited(_audio.stop());
    final results = _orderedResults;
    final avgScore = results.isEmpty
        ? 0
        : (results.fold<int>(0, (s, r) => s + r.accuracyPercent) /
                results.length)
            .round()
            .clamp(0, 100);
    if (avgScore >= 70 && !_playedResultsFanfare) {
      _playedResultsFanfare = true;
      HapticFeedback.heavyImpact();
      unawaited(HafizCelebrationSound.instance.playBlockTriumphFanfare());
    }
    setState(() {
      _celebrationAyahNum = null;
      _celebrationAyahScore = null;
      _showingResults = true;
    });
  }

  Future<void> _showQariPicker() async {
    final c = AppState.instance.colors;
    final isDark = AppState.instance.isDarkMode;
    final picked = await showModalBottomSheet<QariReciter>(
      context: context,
      backgroundColor: c.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) {
        final cur = _audio.selectedQariNotifier.value;
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  _isId ? 'Pilih Qari Pembanding' : 'Select Reference Qari',
                  style: TextStyle(
                    color: c.text,
                    fontSize: 15.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 10),
                for (final q in QariCatalog.all)
                  ListTile(
                    dense: true,
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12)),
                    tileColor: q.id == cur.id
                        ? const Color(0xFF10B981)
                            .withValues(alpha: isDark ? 0.2 : 0.12)
                        : null,
                    leading: Icon(
                      q.id == cur.id
                          ? Icons.check_circle_rounded
                          : Icons.headphones_rounded,
                      color:
                          q.id == cur.id ? const Color(0xFF10B981) : c.muted,
                    ),
                    title: Text(q.name,
                        style: TextStyle(
                            color: c.text, fontWeight: FontWeight.w700)),
                    onTap: () => Navigator.of(ctx).pop(q),
                  ),
              ],
            ),
          ),
        );
      },
    );
    if (picked != null) {
      await _audio.setQari(picked);
      if (mounted) setState(() {});
    }
  }

  Future<void> _playUserRecording(GuidedAyahTestResult res) async {
    final wav = res.recordedWavBytes;
    if (wav == null || wav.isEmpty) return;
    HapticFeedback.selectionClick();
    await _audio.stop();
    if (_synth.isPlaying && _playingUserResultAyah == res.ayah) {
      await _synth.stop();
      setState(() => _playingUserResultAyah = null);
      return;
    }
    setState(() => _playingUserResultAyah = res.ayah);
    await _synth.playWavBytes(
      wav,
      onCompleted: () {
        if (mounted) setState(() => _playingUserResultAyah = null);
      },
    );
  }

  Future<void> _saveResultsAndFinish() async {
    HapticFeedback.mediumImpact();
    await _audio.stop();
    await _synth.stop();

    final results = _orderedResults;
    if (results.isEmpty) {
      if (mounted) Navigator.of(context).pop();
      return;
    }

    final avgScore = (results.fold<int>(0, (s, r) => s + r.accuracyPercent) /
            results.length)
        .round()
        .clamp(0, 100);
    final totalStars = results.fold<int>(0, (s, r) => s + r.starsEarned);

    // 1. Register / update 3-Track SRS unit with real score
    await _srs.ensureLoaded();
    final unitId = 'u_${_surah}_${_startAyah}_$_endAyah';
    if (!_srs.units.any((u) => u.id == unitId)) {
      await _srs.addUnit(
        surah: _surah,
        startAyah: _startAyah,
        endAyah: _endAyah,
        initialStrength: avgScore,
      );
    }
    await _srs.recordReview(unitId, avgScore);

    // 2. Log AI-detected missed words to weak-spot heatmap
    for (final r in results) {
      for (final wIdx in r.missedWordIndices.take(4)) {
        if (wIdx >= 0 && wIdx < r.words.length) {
          await _srs.recordWordMistake(
            r.surah,
            r.ayah,
            wIdx,
            wordText: r.words[wIdx],
          );
        }
      }
    }

    // 3. Update HafizProgramService if matching today's mission
    final prog = HafizProgramService.instance;
    String? programMsg;
    if (prog.isEnrolled) {
      final m = prog.todayMission;
      if (m.surah == _surah &&
          m.startAyah <= _endAyah &&
          m.endAyah >= _startAyah) {
        programMsg = await prog.recordTodayTasmiResult(avgScore, isId: _isId);
      }
    }

    // 4. Save stars & block completion to Guided Session Store
    await _store.recordActivity(
      surah: _surah,
      startAyah: _startAyah,
      endAyah: _endAyah,
      stepMode: 'uji',
      addStars: math.max(2, totalStars),
      markBlockCompleted: avgScore >= 75,
    );

    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          programMsg ??
              (_isId
                  ? '✅ Tersimpan! Skor $avgScore% • +${math.max(2, totalStars)} ⭐ masuk jadwal SRS'
                  : '✅ Saved! Score $avgScore% • +${math.max(2, totalStars)} ⭐ synced to SRS'),
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
        backgroundColor: const Color(0xFF059669),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 3),
      ),
    );
    Navigator.of(context).pop();
  }

  List<GuidedAyahTestResult> get _orderedResults {
    final list = _resultsByAyah.values.toList()
      ..sort((a, b) => a.ayah.compareTo(b.ayah));
    return list;
  }

  String _fmtSec(double sec) {
    final total = math.max(0, sec.round());
    final m = (total ~/ 60).toString().padLeft(2, '0');
    final s = (total % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    final c = AppState.instance.colors;
    final isDark = AppState.instance.isDarkMode;
    return ValueListenableBuilder<bool>(
      valueListenable: AppState.instance.tahfizKidsModeNotifier,
      builder: (_, isKids, __) {
        final Widget content = Stack(
          children: [
            SafeArea(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 680),
                  child: _showingResults
                      ? _buildResultsView(c, isDark)
                      : (isKids
                          ? _buildKidsExamRecordingView(c)
                          : _buildExamRecordingView(c, isDark)),
                ),
              ),
            ),
            if (_celebrationAyahNum != null && !_showingResults)
              Positioned.fill(
                child: HafizAyahCelebrationOverlay(
                  ayahNumber: _celebrationAyahNum!,
                  accuracyPercent: _celebrationAyahScore,
                  starsEarned: (_celebrationAyahScore ?? 0) >= 90 ? 2 : 1,
                  isId: _isId,
                  hasNextAyah: _activeAyah < _endAyah,
                  onContinue: () {
                    _autoAdvanceTimer?.cancel();
                    setState(() {
                      _celebrationAyahNum = null;
                      _celebrationAyahScore = null;
                    });
                    if (_activeAyah < _endAyah) {
                      unawaited(_selectAyah(_activeAyah + 1));
                    } else {
                      _openResultsView();
                    }
                  },
                  onDismiss: () {
                    _autoAdvanceTimer?.cancel();
                    setState(() {
                      _celebrationAyahNum = null;
                      _celebrationAyahScore = null;
                    });
                  },
                ),
              ),
          ],
        );

        return Scaffold(
          backgroundColor: isKids
              ? KidsToyboxTheme.skyMid
              : (isDark ? const Color(0xFF081418) : const Color(0xFFF3F8FC)),
          body: isKids ? KidsToyboxBackdrop(child: content) : content,
        );
      },
    );
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // KIDS TOYBOX GLOSSY PHASE 1: HAFALAN AI RODA AYAT (MOCKUP 1)
  // ═══════════════════════════════════════════════════════════════════════════

  Widget _buildKidsExamRecordingView(ThemeColors c) {
    final words = _wordsFor(_surah, _activeAyah);
    final recordedCount = _resultsByAyah.length;
    final currentRecorded = _resultsByAyah.containsKey(_activeAyah);
    final List<int> ayahNums = [
      for (int a = _startAyah; a <= _endAyah; a++) a,
    ];
    final int activeIdx = (_activeAyah - _startAyah).clamp(
      0,
      math.max(0, ayahNums.length - 1),
    );
    final double wordProgress = words.isEmpty
        ? 0.0
        : (_liveAiMatchedWords.length / words.length).clamp(0.0, 1.0);
    final KidsMascotMood botMood = _mistakeFlashActive
        ? KidsMascotMood.oops
        : (_ayahCompletedInLive
            ? KidsMascotMood.happy
            : (_isRecording ? KidsMascotMood.listening : KidsMascotMood.idle));

    return Column(
      key: const ValueKey('kids_exam_toybox_view'),
      children: [
        // ── Kids Top Header Bar ─────────────────────────────────────────
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
          child: Row(
            children: [
              Kids3DCircleButton(
                icon: Icons.chevron_left_rounded,
                palette: KidsToyboxTheme.sky,
                size: 40,
                iconSize: 24,
                onTap: () => Navigator.of(context).pop(),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            '${_surahName(_surah)} ${QuranMetadata.getSurahNameArabic(_surah)}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: KidsToyboxTheme.inkDark,
                              fontSize: 16,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ),
                        const SizedBox(width: 4),
                        const Icon(
                          Icons.star_rounded,
                          size: 16,
                          color: Color(0xFFF59E0B),
                        ),
                      ],
                    ),
                    Text(
                      _isId
                          ? 'Hafalan • Baca langsung dari ingatan'
                          : 'Memorization • Live AI recall',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: KidsToyboxTheme.inkMuted,
                        fontSize: 11.2,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              ValueListenableBuilder<bool>(
                valueListenable: HafizCelebrationSound.instance.sfxEnabledNotifier,
                builder: (_, sfxOn, __) {
                  return Kids3DCircleButton(
                    icon: sfxOn
                        ? Icons.volume_up_rounded
                        : Icons.volume_off_rounded,
                    palette: KidsToyboxTheme.white,
                    iconColor: sfxOn
                        ? const Color(0xFF2563EB)
                        : KidsToyboxTheme.inkMuted,
                    size: 36,
                    iconSize: 18,
                    onTap: () {
                      HapticFeedback.selectionClick();
                      unawaited(HafizCelebrationSound.instance.toggleSfx());
                    },
                  );
                },
              ),
            ],
          ),
        ),

        // ── Talqin + Ayah Count + Kids Top Stats Strip ──────────────────
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 2, 12, 6),
          child: Wrap(
            spacing: 6,
            runSpacing: 6,
            alignment: WrapAlignment.center,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Kids3DButton(
                key: const ValueKey('kids_exam_talqin_btn'),
                palette: _autoTalqin
                    ? KidsToyboxTheme.purple
                    : KidsToyboxTheme.white,
                borderRadius: 999,
                depth: 2.5,
                padding:
                    const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                onTap: _toggleAutoTalqin,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.headphones_rounded,
                      size: 13,
                      color:
                          _autoTalqin ? Colors.white : KidsToyboxTheme.inkMuted,
                    ),
                    const SizedBox(width: 3),
                    Text(
                      'Talqin',
                      style: TextStyle(
                        color: _autoTalqin
                            ? Colors.white
                            : KidsToyboxTheme.inkMuted,
                        fontSize: 11,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [Color(0xFFFEF08A), Color(0xFFFDE047)],
                  ),
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: const Color(0xFFF59E0B)),
                ),
                child: Text(
                  '🏆 $_totalAyahs ${_isId ? "Ayat" : "Ayah"}',
                  style: const TextStyle(
                    color: Color(0xFF78350F),
                    fontSize: 11,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
              KidsTopStatsRow(isId: _isId),
            ],
          ),
        ),

        // ── Scrollable Kids Game Body ───────────────────────────────────
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(12, 2, 12, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // 1. QoriBot Mascot + Speech Bubble
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    KidsMascot(
                      type: KidsMascotType.qoriBot,
                      mood: botMood,
                      size: 62,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 9),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.96),
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                            color: const Color(0xFF93C5FD),
                            width: 1.5,
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: const Color(0xFF0284C7)
                                  .withValues(alpha: 0.10),
                              blurRadius: 10,
                              offset: const Offset(0, 3),
                            ),
                          ],
                        ),
                        child: Text(
                          _isId
                              ? (_autoTalqin
                                  ? 'Bacakan langsung dari ingatan! Kata benar otomatis terbuka (klink + poin), salah berwarna merah & bunyi. Auto-Talqin aktif membantu.'
                                  : 'Bacakan langsung dari ingatan! Kata benar otomatis terbuka (klink + poin), salah berwarna merah & bunyi. Tekan tombol Talqin jika butuh bantuan.')
                              : (_autoTalqin
                                  ? 'Recite from memory! Correct words pop open (+XP), mistakes beep & flash red. Auto-Talqin is active.'
                                  : 'Recite from memory! Correct words pop open (+XP), mistakes beep & flash red. Tap Talqin if you need a hint.'),
                          style: const TextStyle(
                            color: KidsToyboxTheme.inkDark,
                            fontSize: 11.8,
                            fontWeight: FontWeight.w700,
                            height: 1.35,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),

                // 2. Status Header & Kids Legend (`Belum`, `⭐ Sekarang`, `💎 Lulus AI`)
                Row(
                  children: [
                    Text(
                      _isId ? 'NOMOR AYAT' : 'AYAH NUMBER',
                      style: const TextStyle(
                        color: KidsToyboxTheme.inkDark,
                        fontSize: 12,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    const Spacer(),
                    Text(
                      '🎯 $recordedCount/$_totalAyahs ${_isId ? "Lulus AI" : "AI Passed"}',
                      style: const TextStyle(
                        color: KidsToyboxTheme.inkDark,
                        fontSize: 12,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Wrap(
                  spacing: 12,
                  runSpacing: 4,
                  children: [
                    Text(
                      '⚪ ${_isId ? "Belum" : "Pending"}',
                      style: const TextStyle(
                        color: KidsToyboxTheme.inkMuted,
                        fontSize: 11.2,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      '⭐ ${_isId ? "Sekarang" : "Current"}',
                      style: const TextStyle(
                        color: Color(0xFFD97706),
                        fontSize: 11.2,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(
                      '💎 ${_isId ? "Lulus AI" : "Passed"}',
                      style: const TextStyle(
                        color: Color(0xFF0284C7),
                        fontSize: 11.2,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),

                // 3. Puzzle-Ticket Word Slots Card (with Mistake Shake + Score Pill)
                AnimatedBuilder(
                  animation: Listenable.merge([
                    _mistakeShakeCtrl,
                    _pointPopCtrl,
                  ]),
                  builder: (_, __) {
                    final double shakeDx = _mistakeShakeCtrl.isAnimating
                        ? math.sin(_mistakeShakeCtrl.value * math.pi * 5) *
                            9.0 *
                            (1.0 - _mistakeShakeCtrl.value)
                        : 0.0;
                    int nextUnmatched = -1;
                    for (int i = 0; i < words.length; i++) {
                      if (!_liveAiMatchedWords.contains(i)) {
                        nextUnmatched = i;
                        break;
                      }
                    }

                    return Transform.translate(
                      offset: Offset(shakeDx, 0),
                      child: Stack(
                        clipBehavior: Clip.none,
                        children: [
                          Container(
                            padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                            decoration: BoxDecoration(
                              color: _mistakeFlashActive
                                  ? const Color(0xFFFEF2F2)
                                  : Colors.white.withValues(alpha: 0.96),
                              borderRadius: BorderRadius.circular(22),
                              border: Border.all(
                                color: _mistakeFlashActive
                                    ? const Color(0xFFEF4444)
                                    : const Color(0xFF2DD4BF),
                                width: 2.5,
                              ),
                              boxShadow: [
                                BoxShadow(
                                  color: (_mistakeFlashActive
                                          ? const Color(0xFFEF4444)
                                          : const Color(0xFF14B8A6))
                                      .withValues(alpha: 0.18),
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
                                    Expanded(
                                      child: Text(
                                        '${_isId ? "TEKS AYAT" : "AYAH"} $_activeAyah',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          color: _mistakeFlashActive
                                              ? const Color(0xFFDC2626)
                                              : KidsToyboxTheme.inkDark,
                                          fontSize: 12.2,
                                          fontWeight: FontWeight.w900,
                                        ),
                                      ),
                                    ),
                                    Container(
                                      key: const ValueKey(
                                          'exam_live_score_pill'),
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 8, vertical: 3),
                                      decoration: BoxDecoration(
                                        color: _mistakeFlashActive ||
                                                _liveAyahScorePercent < 70
                                            ? const Color(0xFFFEE2E2)
                                            : const Color(0xFFDCFCE7),
                                        borderRadius:
                                            BorderRadius.circular(999),
                                      ),
                                      child: Text(
                                        '${_isId ? "Skor" : "Score"} $_liveAyahScorePercent%',
                                        style: TextStyle(
                                          color: _mistakeFlashActive ||
                                                  _liveAyahScorePercent < 70
                                              ? const Color(0xFFDC2626)
                                              : const Color(0xFF15803D),
                                          fontSize: 11,
                                          fontWeight: FontWeight.w900,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 5),
                                    if (_sessionPoints > 0 ||
                                        _totalMistakeCount > 0) ...[
                                      Container(
                                        key: const ValueKey(
                                            'exam_session_points_pill'),
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 7, vertical: 3),
                                        decoration: BoxDecoration(
                                          color: const Color(0xFFFEF3C7),
                                          borderRadius:
                                              BorderRadius.circular(999),
                                        ),
                                        child: Text(
                                          '★ $_sessionPoints',
                                          style: const TextStyle(
                                            color: Color(0xFFB45309),
                                            fontSize: 11,
                                            fontWeight: FontWeight.w900,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 5),
                                    ],
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 8, vertical: 3),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFFCCFBF1),
                                        borderRadius:
                                            BorderRadius.circular(999),
                                      ),
                                      child: Text(
                                        '🤖 AI ${_liveAiMatchedWords.length}/${words.length}',
                                        style: const TextStyle(
                                          color: Color(0xFF0F766E),
                                          fontSize: 11,
                                          fontWeight: FontWeight.w900,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 12),
                                if (_revealedTextMode == 2) ...[
                                  Directionality(
                                    textDirection: TextDirection.rtl,
                                    child: Text(
                                      words.join(' '),
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        fontFamily:
                                            QuranTypography.quranWordsFont,
                                        fontFamilyFallback: const [
                                          'AmiriQuran',
                                          'Amiri'
                                        ],
                                        color: KidsToyboxTheme.inkDark,
                                        fontSize: 27,
                                        height: 1.8,
                                      ),
                                    ),
                                  ),
                                ] else if (_revealedTextMode == 1) ...[
                                  Directionality(
                                    textDirection: TextDirection.rtl,
                                    child: Text(
                                      '${words.take(2).join(' ')}  ...',
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        fontFamily:
                                            QuranTypography.quranWordsFont,
                                        fontFamilyFallback: const [
                                          'AmiriQuran',
                                          'Amiri'
                                        ],
                                        color: KidsToyboxTheme.inkDark,
                                        fontSize: 27,
                                        height: 1.8,
                                      ),
                                    ),
                                  ),
                                ] else ...[
                                  Directionality(
                                    textDirection: TextDirection.rtl,
                                    child: Wrap(
                                      alignment: WrapAlignment.center,
                                      spacing: 8,
                                      runSpacing: 9,
                                      children:
                                          List.generate(words.length, (i) {
                                        final bool matched =
                                            _liveAiMatchedWords.contains(i);
                                        final bool wrong =
                                            _liveAiWrongWords.contains(i);
                                        final bool hinted =
                                            _talqinHintedWords.contains(i);
                                        final bool visible =
                                            matched || wrong || hinted;
                                        return KidsPuzzleWordTile(
                                          index: i,
                                          revealedArabic:
                                              visible ? words[i] : null,
                                          isCurrent: i == nextUnmatched,
                                          isWrong: wrong,
                                          onTap: () {
                                            HapticFeedback.selectionClick();
                                            unawaited(
                                              _audio.playWord(
                                                surah: _surah,
                                                ayah: _activeAyah,
                                                wordIndex: i,
                                                endWordIndex: i,
                                              ),
                                            );
                                          },
                                        );
                                      }),
                                    ),
                                  ),
                                ],
                                const SizedBox(height: 10),
                                KidsStarProgressBar(
                                  progress: wordProgress,
                                  colors: _mistakeFlashActive
                                      ? const [
                                          Color(0xFFF87171),
                                          Color(0xFFEF4444)
                                        ]
                                      : const [
                                          Color(0xFF22C55E),
                                          Color(0xFF84CC16),
                                          Color(0xFFFACC15)
                                        ],
                                  height: 8,
                                ),
                              ],
                            ),
                          ),
                          if (_pointPopCtrl.isAnimating)
                            Positioned(
                              top: 4 - (_pointPopCtrl.value * 32),
                              left: 0,
                              right: 0,
                              child: IgnorePointer(
                                child: Center(
                                  child: Opacity(
                                    opacity: (1.0 - _pointPopCtrl.value)
                                        .clamp(0.0, 1.0),
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 12, vertical: 5),
                                      decoration: BoxDecoration(
                                        gradient: LinearGradient(
                                          colors: _floatingPointIsPenalty
                                              ? const [
                                                  Color(0xFFEF4444),
                                                  Color(0xFFB91C1C)
                                                ]
                                              : const [
                                                  Color(0xFFFDE047),
                                                  Color(0xFFF59E0B)
                                                ],
                                        ),
                                        borderRadius:
                                            BorderRadius.circular(999),
                                      ),
                                      child: Text(
                                        _floatingPointIsPenalty
                                            ? '✕ $_floatingPointLabel'
                                            : '✨ $_floatingPointLabel',
                                        style: TextStyle(
                                          color: _floatingPointIsPenalty
                                              ? Colors.white
                                              : const Color(0xFF451A03),
                                          fontSize: 13,
                                          fontWeight: FontWeight.w900,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    );
                  },
                ),

                const SizedBox(height: 8),

                // 4. Live Status Pill / Auto-Talqin Whisper
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: _mistakeFlashActive
                        ? const Color(0xFFFEE2E2)
                        : Colors.white.withValues(alpha: 0.94),
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(
                      color: _mistakeFlashActive
                          ? const Color(0xFFEF4444)
                          : const Color(0xFFBAE6FD),
                    ),
                  ),
                  child: _talqinHintArabic != null
                      ? Wrap(
                          alignment: WrapAlignment.center,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: 8,
                          children: [
                            Text(
                              _bannerNotice ?? '💡 Auto-Talqin:',
                              style: const TextStyle(
                                color: KidsToyboxTheme.inkDark,
                                fontSize: 11.8,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            Directionality(
                              textDirection: TextDirection.rtl,
                              child: Text(
                                _talqinHintArabic!,
                                style: TextStyle(
                                  fontFamily: QuranTypography.quranWordsFont,
                                  fontFamilyFallback: const [
                                    'AmiriQuran',
                                    'Amiri'
                                  ],
                                  color: const Color(0xFF0F766E),
                                  fontSize: 20,
                                  height: 1.4,
                                ),
                              ),
                            ),
                          ],
                        )
                      : Text(
                          _bannerNotice ??
                              (_isId
                                  ? '🎙️ AI Aktif • Bacakan Ayat $_activeAyah langsung! Kata benar otomatis terbuka.'
                                  : '🎙️ Live AI • Recite Ayah $_activeAyah! Correct words pop open.'),
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: _mistakeFlashActive
                                ? const Color(0xFFB91C1C)
                                : KidsToyboxTheme.inkDark,
                            fontSize: 11.6,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                ),

                const SizedBox(height: 12),

                // 5. Rainbow Spin Wheel + 3D Orange Prev & Blue Next Buttons
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Kids3DButton(
                        palette: KidsToyboxTheme.orange,
                        borderRadius: 14,
                        depth: 3,
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 8),
                        onTap: _activeAyah > _startAyah
                            ? () => unawaited(_selectAyah(_activeAyah - 1))
                            : null,
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.fast_rewind_rounded,
                                color: Colors.white, size: 15),
                            SizedBox(width: 3),
                            Text(
                              'Prev',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 11.5,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),
                      KidsAyahSpinWheel(
                        key: const ValueKey('kids_ayah_spin_wheel'),
                        ayahNumbers: ayahNums,
                        activeIndex: activeIdx,
                        passedAyahs: _resultsByAyah.keys.toSet(),
                        size: 176,
                        onSelectIndex: (idx) {
                          if (idx >= 0 && idx < ayahNums.length) {
                            unawaited(_selectAyah(ayahNums[idx]));
                          }
                        },
                      ),
                      const SizedBox(width: 10),
                      Kids3DButton(
                        palette: KidsToyboxTheme.blue,
                        borderRadius: 14,
                        depth: 3,
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 8),
                        onTap: _activeAyah < _endAyah
                            ? () => unawaited(_selectAyah(_activeAyah + 1))
                            : null,
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              'Next',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 11.5,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                            SizedBox(width: 3),
                            Icon(Icons.fast_forward_rounded,
                                color: Colors.white, size: 15),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 12),

                // 6. BANTUAN Header + 4 Candy 3D Help Buttons (Mockup 1)
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      _isId ? 'BANTUAN:' : 'HELP:',
                      style: const TextStyle(
                        color: KidsToyboxTheme.inkDark,
                        fontSize: 12,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 9, vertical: 3),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFEF3C7),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        '${_isId ? "Ayat" : "Ayah"} $_activeAyah',
                        style: const TextStyle(
                          color: Color(0xFFB45309),
                          fontSize: 11.5,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                    ValueListenableBuilder<QariReciter>(
                      valueListenable: _audio.selectedQariNotifier,
                      builder: (_, qari, __) {
                        return GestureDetector(
                          onTap: _showQariPicker,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 4),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.96),
                              borderRadius: BorderRadius.circular(999),
                              border:
                                  Border.all(color: const Color(0xFFBAE6FD)),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(Icons.headphones_rounded,
                                    size: 13.5, color: Color(0xFF0284C7)),
                                const SizedBox(width: 4),
                                Text(
                                  '${qari.shortName} ›',
                                  style: const TextStyle(
                                    color: KidsToyboxTheme.inkDark,
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  alignment: WrapAlignment.center,
                  children: [
                    Kids3DButton(
                      palette: KidsToyboxTheme.green,
                      borderRadius: 14,
                      depth: 3,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 8),
                      onTap: () {
                        HapticFeedback.selectionClick();
                        setState(() => _playedFull = true);
                        unawaited(_audio.play(
                            surah: _surah,
                            ayah: _activeAyah,
                            continuous: false));
                      },
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.play_arrow_rounded,
                              color: Colors.white, size: 15),
                          const SizedBox(width: 3),
                          Text(
                            _isId ? 'Putar ayat' : 'Play ayah',
                            style: const TextStyle(
                                color: Colors.white,
                                fontSize: 11.2,
                                fontWeight: FontWeight.w900),
                          ),
                        ],
                      ),
                    ),
                    Kids3DButton(
                      palette: KidsToyboxTheme.blue,
                      borderRadius: 14,
                      depth: 3,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 8),
                      onTap: () {
                        HapticFeedback.selectionClick();
                        setState(() => _playedOpening = true);
                        final endW =
                            math.min(1, math.max(0, words.length - 1));
                        unawaited(_audio.playWord(
                            surah: _surah,
                            ayah: _activeAyah,
                            wordIndex: 0,
                            endWordIndex: endW));
                      },
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.fast_forward_rounded,
                              color: Colors.white, size: 15),
                          const SizedBox(width: 3),
                          Text(
                            _isId ? 'Putar awalan' : 'Play start',
                            style: const TextStyle(
                                color: Colors.white,
                                fontSize: 11.2,
                                fontWeight: FontWeight.w900),
                          ),
                        ],
                      ),
                    ),
                    Kids3DButton(
                      palette: KidsToyboxTheme.gold,
                      borderRadius: 14,
                      depth: 3,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 8),
                      onTap: () {
                        HapticFeedback.selectionClick();
                        setState(() {
                          if (_revealedTextMode == 2) {
                            _revealedTextMode = 0;
                          } else {
                            _revealedTextMode = 2;
                            _peekedFull = true;
                          }
                        });
                      },
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.visibility_outlined,
                              color: Color(0xFF78350F), size: 15),
                          const SizedBox(width: 3),
                          Text(
                            _isId ? 'Lihat ayat' : 'Show ayah',
                            style: const TextStyle(
                                color: Color(0xFF78350F),
                                fontSize: 11.2,
                                fontWeight: FontWeight.w900),
                          ),
                        ],
                      ),
                    ),
                    Kids3DButton(
                      palette: KidsToyboxTheme.purple,
                      borderRadius: 14,
                      depth: 3,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 8),
                      onTap: () {
                        HapticFeedback.selectionClick();
                        setState(() {
                          if (_revealedTextMode == 1) {
                            _revealedTextMode = 0;
                          } else {
                            _revealedTextMode = 1;
                            _peekedOpening = true;
                          }
                        });
                      },
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.remove_red_eye_outlined,
                              color: Colors.white, size: 15),
                          const SizedBox(width: 3),
                          Text(
                            _isId ? 'Lihat awalan' : 'Show start',
                            style: const TextStyle(
                                color: Colors.white,
                                fontSize: 11.2,
                                fontWeight: FontWeight.w900),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),

        // ── Bottom Glossy 3D Green Mic Bar (Mockup 1) ──────────────────
        Container(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.90),
            border: const Border(
              top: BorderSide(color: Color(0xFFBAE6FD), width: 1.2),
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Kids3DButton(
                      key: const ValueKey('kids_exam_mic_btn'),
                      palette: _isRecording
                          ? KidsToyboxTheme.green
                          : KidsToyboxTheme.teal,
                      borderRadius: 18,
                      depth: 4,
                      showSparkle: true,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 13),
                      onTap: _isStartingMic ? null : _toggleRecordAyah,
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            _isRecording
                                ? Icons.graphic_eq_rounded
                                : Icons.mic_rounded,
                            color: Colors.white,
                            size: 21,
                          ),
                          const SizedBox(width: 8),
                          Flexible(
                            child: Text(
                              _isStartingMic
                                  ? (_isId
                                      ? 'Menyiapkan AI...'
                                      : 'Starting AI...')
                                  : _isRecording
                                      ? (_isId
                                          ? 'AI Aktif • Baca Ayat $_activeAyah (Jeda)'
                                          : 'Live AI • Recite Ayah $_activeAyah (Pause)')
                                      : (_isId
                                          ? 'Aktifkan Deteksi AI'
                                          : 'Enable Live AI Detection'),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w900,
                                fontSize: 14,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (currentRecorded && _activeAyah < _endAyah) ...[
                    const SizedBox(width: 8),
                    Kids3DButton(
                      palette: KidsToyboxTheme.blue,
                      borderRadius: 16,
                      depth: 4,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 13),
                      onTap: () => unawaited(_selectAyah(_activeAyah + 1)),
                      child: Text(
                        _isId ? 'Lanjut →' : 'Next →',
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w900,
                          fontSize: 13.5,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
              if (recordedCount > 0) ...[
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: Kids3DButton(
                    palette: KidsToyboxTheme.white,
                    borderRadius: 14,
                    depth: 2.5,
                    padding: const EdgeInsets.symmetric(vertical: 9),
                    onTap: _openResultsView,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const Icon(Icons.assessment_rounded,
                            size: 18, color: Color(0xFF0F766E)),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            _isId
                                ? 'Lihat Hasil Uji ($recordedCount/$_totalAyahs ayat) →'
                                : 'View Results ($recordedCount/$_totalAyahs ayahs) →',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Color(0xFF0F766E),
                              fontWeight: FontWeight.w900,
                              fontSize: 12.8,
                            ),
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
      ],
    );
  }

  Widget _sfxToggleBtn(ThemeColors c, bool isDark) {
    return ValueListenableBuilder<bool>(
      valueListenable: HafizCelebrationSound.instance.sfxEnabledNotifier,
      builder: (_, sfxOn, __) {
        return InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () {
            HapticFeedback.selectionClick();
            unawaited(HafizCelebrationSound.instance.toggleSfx());
          },
          child: Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: isDark
                  ? Colors.white.withValues(alpha: 0.08)
                  : Colors.white,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: isDark
                    ? Colors.white.withValues(alpha: 0.14)
                    : const Color(0xFFE2E8F0),
              ),
              boxShadow: isDark
                  ? null
                  : [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.04),
                        blurRadius: 6,
                        offset: const Offset(0, 2),
                      ),
                    ],
            ),
            child: Icon(
              sfxOn ? Icons.volume_up_rounded : Icons.volume_off_rounded,
              size: 19,
              color: sfxOn
                  ? (isDark ? const Color(0xFF94A3B8) : const Color(0xFF475569))
                  : c.muted.withValues(alpha: 0.55),
            ),
          ),
        );
      },
    );
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // PHASE 1: PER-AYAH MEMORIZATION TEST (ROTARY DIAL + 4 HINTS + RECORD AI)
  // ═══════════════════════════════════════════════════════════════════════════

  Widget _buildExamRecordingView(ThemeColors c, bool isDark) {
    final words = _wordsFor(_surah, _activeAyah);
    final recordedCount = _resultsByAyah.length;
    final currentRecorded = _resultsByAyah.containsKey(_activeAyah);
    const Color teal = Color(0xFF0F9488);
    const Color tealBright = Color(0xFF14B8A6);
    const Color recordedBlue = Color(0xFF0284C7);
    const Color amberNow = Color(0xFFF59E0B);

    return Column(
      children: [
        // ── Top Header ──────────────────────────────────────────────────
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
          child: Row(
            children: [
              _roundBackBtn(
                isDark: isDark,
                c: c,
                onTap: () => Navigator.of(context).pop(),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            _surahName(_surah),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: isDark
                                  ? Colors.white
                                  : const Color(0xFF0F172A),
                              fontSize: 16.5,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        const SizedBox(width: 7),
                        Text(
                          QuranMetadata.getSurahNameArabic(_surah),
                          style: TextStyle(
                            fontFamily: QuranTypography.quranWordsFont,
                            fontFamilyFallback: const ['AmiriQuran', 'Amiri'],
                            color: isDark
                                ? Colors.white
                                : const Color(0xFF0F172A),
                            fontSize: 17.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 1),
                    Text(
                      _isId
                          ? 'Hafalan · baca langsung AI, tanpa teks'
                          : 'Test · live AI word detection, no text',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: isDark
                            ? Colors.white60
                            : const Color(0xFF64748B),
                        fontSize: 11.8,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
              if (widget.onOpenMhqExam != null) ...[
                InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () {
                    HapticFeedback.selectionClick();
                    final cb = widget.onOpenMhqExam!;
                    Navigator.of(context).pop();
                    WidgetsBinding.instance.addPostFrameCallback((_) => cb());
                  },
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
                    decoration: BoxDecoration(
                      color: const Color(0xFF6366F1)
                          .withValues(alpha: isDark ? 0.24 : 0.11),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: const Color(0xFF6366F1)
                            .withValues(alpha: isDark ? 0.55 : 0.30),
                      ),
                    ),
                    child: Icon(
                      Icons.emoji_events_rounded,
                      size: 16,
                      color: isDark
                          ? const Color(0xFFA5B4FC)
                          : const Color(0xFF4F46E5),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
              ],
              _sfxToggleBtn(c, isDark),
              const SizedBox(width: 6),
              // Optional Auto-Talqin Toggle Pill (OFF by default)
              InkWell(
                key: const ValueKey('pro_exam_talqin_btn'),
                borderRadius: BorderRadius.circular(16),
                onTap: _toggleAutoTalqin,
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 160),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                  decoration: BoxDecoration(
                    color: _autoTalqin
                        ? (isDark
                            ? const Color(0xFF7C3AED).withValues(alpha: 0.28)
                            : const Color(0xFFF3E8FF))
                        : (isDark
                            ? Colors.white.withValues(alpha: 0.06)
                            : Colors.white),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: _autoTalqin
                          ? const Color(0xFF7C3AED).withValues(alpha: 0.65)
                          : (isDark
                              ? Colors.white.withValues(alpha: 0.14)
                              : const Color(0xFFCBD5E1)),
                      width: _autoTalqin ? 1.35 : 1.0,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.record_voice_over_rounded,
                        size: 15,
                        color: _autoTalqin
                            ? (isDark
                                ? const Color(0xFFC4B5FD)
                                : const Color(0xFF7C3AED))
                            : c.muted,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        'Talqin',
                        style: TextStyle(
                          color: _autoTalqin
                              ? (isDark
                                  ? const Color(0xFFE9D5FF)
                                  : const Color(0xFF6D28D9))
                              : c.muted,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                decoration: BoxDecoration(
                  color: isDark
                      ? teal.withValues(alpha: 0.24)
                      : const Color(0xFFE5F4F2),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: isDark
                        ? teal.withValues(alpha: 0.45)
                        : const Color(0xFFC8EAE6),
                  ),
                ),
                child: Text(
                  '$_totalAyahs ${_isId ? "ayat" : "ayahs"}',
                  style: TextStyle(
                    color: isDark
                        ? const Color(0xFF5EEAD4)
                        : const Color(0xFF0F766E),
                    fontSize: 11.8,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
        ),
        Divider(
          height: 1,
          color: isDark
              ? Colors.white.withValues(alpha: 0.08)
              : const Color(0xFFE5EFF4),
        ),

        // ── Scrollable Body ─────────────────────────────────────────────
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // 1. Instruction Banner
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
                  decoration: BoxDecoration(
                    color: isDark
                        ? teal.withValues(alpha: 0.16)
                        : const Color(0xFFEAF7FA),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: isDark
                          ? teal.withValues(alpha: 0.35)
                          : const Color(0xFFB8E2EC),
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.visibility_off_outlined,
                        size: 20,
                        color: isDark ? const Color(0xFF5EEAD4) : teal,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          _isId
                              ? 'Bacakan langsung dari ingatan! Kata benar otomatis terbuka (klink + poin), salah berwarna merah, bunyi beep & mengurangi skor.'
                              : 'Recite live from memory! Correct words auto-reveal (+points), mistakes flash red with beep & deduct score.',
                          style: TextStyle(
                            color: isDark
                                ? const Color(0xFFCCFBF1)
                                : const Color(0xFF1E293B),
                            fontSize: 12.2,
                            fontWeight: FontWeight.w500,
                            height: 1.38,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 13),

                // 2. Status Header + Circular Legend Dots
                Row(
                  children: [
                    Text(
                      _isId ? 'NOMOR AYAT' : 'AYAH NUMBER',
                      style: TextStyle(
                        color: isDark
                            ? Colors.white70
                            : const Color(0xFF1E293B),
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.4,
                      ),
                    ),
                    const Spacer(),
                    Text(
                      '$recordedCount/$_totalAyahs ${_isId ? "lulus AI" : "AI passed"}',
                      style: TextStyle(
                        color: isDark
                            ? Colors.white
                            : const Color(0xFF0F172A),
                        fontSize: 12.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    _legendDot(
                      isDark
                          ? Colors.white24
                          : const Color(0xFFCBD5E1),
                      _isId ? 'Belum' : 'Pending',
                      c,
                    ),
                    const SizedBox(width: 14),
                    _legendDot(
                      amberNow,
                      _isId ? 'Sekarang' : 'Current',
                      c,
                    ),
                    const SizedBox(width: 14),
                    _legendDot(
                      recordedBlue,
                      _isId ? 'Lulus AI' : 'Passed',
                      c,
                    ),
                  ],
                ),
                const SizedBox(height: 10),

                // 3. Prominent Teal-Bordered White Card (`TEKS AYAT N`) with Live Reveal,
                //    Klink Floating Points Animation, & Red Shake on Mistake!
                AnimatedBuilder(
                  animation: Listenable.merge([
                    _mistakeShakeCtrl,
                    _pointPopCtrl,
                  ]),
                  builder: (_, __) {
                    final double shakeDx = _mistakeShakeCtrl.isAnimating
                        ? math.sin(_mistakeShakeCtrl.value * math.pi * 5) *
                            9.0 *
                            (1.0 - _mistakeShakeCtrl.value)
                        : 0.0;
                    final bool showLiveWordGrid = _isRecording ||
                        _liveAiMatchedWords.isNotEmpty ||
                        _liveAiWrongWords.isNotEmpty ||
                        _talqinHintedWords.isNotEmpty;

                    return Transform.translate(
                      offset: Offset(shakeDx, 0),
                      child: Stack(
                        clipBehavior: Clip.none,
                        children: [
                          AnimatedContainer(
                            duration: const Duration(milliseconds: 180),
                            constraints: const BoxConstraints(minHeight: 192),
                            padding: const EdgeInsets.all(16),
                            decoration: BoxDecoration(
                              color: _mistakeFlashActive
                                  ? (isDark
                                      ? const Color(0xFF2D1216)
                                      : const Color(0xFFFEF2F2))
                                  : (isDark
                                      ? const Color(0xFF102029)
                                      : Colors.white),
                              borderRadius: BorderRadius.circular(20),
                              border: Border.all(
                                color: _mistakeFlashActive
                                    ? const Color(0xFFEF4444)
                                    : _isRecording
                                        ? const Color(0xFF10B981)
                                        : _revealedTextMode > 0
                                            ? amberNow
                                            : tealBright,
                                width: _mistakeFlashActive ? 2.6 : 2.0,
                              ),
                              boxShadow: [
                                BoxShadow(
                                  color: (_mistakeFlashActive
                                          ? const Color(0xFFEF4444)
                                          : (_isRecording
                                              ? const Color(0xFF10B981)
                                              : tealBright))
                                      .withValues(alpha: isDark ? 0.20 : 0.14),
                                  blurRadius: 16,
                                  offset: const Offset(0, 5),
                                ),
                              ],
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Row(
                                  children: [
                                    Text(
                                      _revealedTextMode == 1
                                          ? '${_isId ? "AWALAN AYAT" : "OPENING AYAH"} $_activeAyah'
                                          : '${_isId ? "TEKS AYAT" : "AYAH"} $_activeAyah',
                                      style: TextStyle(
                                        color: _mistakeFlashActive
                                            ? const Color(0xFFEF4444)
                                            : (_revealedTextMode > 0
                                                ? const Color(0xFFD97706)
                                                : (isDark
                                                    ? Colors.white70
                                                    : const Color(0xFF1E293B))),
                                        fontSize: 12,
                                        fontWeight: FontWeight.w800,
                                        letterSpacing: 0.4,
                                      ),
                                    ),
                                    const Spacer(),
                                    // Live Score Pill (starts 100%, visibly drops -5% on each mistake!)
                                    Container(
                                      key: const ValueKey('exam_live_score_pill'),
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 8, vertical: 3),
                                      decoration: BoxDecoration(
                                        color: _mistakeFlashActive ||
                                                _liveAyahScorePercent < 70
                                            ? const Color(0xFFEF4444)
                                                .withValues(alpha: 0.16)
                                            : (_liveAyahScorePercent < 90
                                                ? const Color(0xFFFEF3C7)
                                                : const Color(0xFF10B981)
                                                    .withValues(alpha: 0.14)),
                                        borderRadius: BorderRadius.circular(10),
                                        border: Border.all(
                                          color: (_mistakeFlashActive ||
                                                  _liveAyahScorePercent < 70
                                              ? const Color(0xFFEF4444)
                                              : (_liveAyahScorePercent < 90
                                                  ? const Color(0xFFF59E0B)
                                                  : const Color(0xFF10B981)))
                                              .withValues(alpha: 0.5),
                                        ),
                                      ),
                                      child: Text(
                                        '${_isId ? "Skor" : "Score"} $_liveAyahScorePercent%',
                                        style: TextStyle(
                                          color: _mistakeFlashActive ||
                                                  _liveAyahScorePercent < 70
                                              ? const Color(0xFFDC2626)
                                              : (_liveAyahScorePercent < 90
                                                  ? const Color(0xFFB45309)
                                                  : const Color(0xFF059669)),
                                          fontSize: 11,
                                          fontWeight: FontWeight.w900,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 5),
                                    if (_sessionPoints > 0 ||
                                        _totalMistakeCount > 0) ...[
                                      Container(
                                        key: const ValueKey(
                                            'exam_session_points_pill'),
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 7, vertical: 3),
                                        decoration: BoxDecoration(
                                          color: const Color(0xFFFEF3C7),
                                          borderRadius:
                                              BorderRadius.circular(10),
                                          border: Border.all(
                                            color: const Color(0xFFF59E0B)
                                                .withValues(alpha: 0.55),
                                          ),
                                        ),
                                        child: Text(
                                          '★ $_sessionPoints',
                                          style: const TextStyle(
                                            color: Color(0xFFB45309),
                                            fontSize: 11,
                                            fontWeight: FontWeight.w900,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 5),
                                    ],
                                    if (_revealedTextMode > 0)
                                      InkWell(
                                        borderRadius:
                                            BorderRadius.circular(10),
                                        onTap: () => setState(
                                            () => _revealedTextMode = 0),
                                        child: Padding(
                                          padding: const EdgeInsets.all(2),
                                          child: Icon(
                                            Icons.close_rounded,
                                            size: 18,
                                            color: c.muted,
                                          ),
                                        ),
                                      )
                                    else if (_mistakeFlashActive)
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 8, vertical: 3),
                                        decoration: BoxDecoration(
                                          color: const Color(0xFFEF4444)
                                              .withValues(alpha: 0.16),
                                          borderRadius:
                                              BorderRadius.circular(10),
                                        ),
                                        child: Text(
                                          _isId
                                              ? '✕ -${GuidedAyahTestResult.penaltyPerMistakePercent}%'
                                              : '✕ -${GuidedAyahTestResult.penaltyPerMistakePercent}%',
                                          style: const TextStyle(
                                            color: Color(0xFFEF4444),
                                            fontSize: 11.2,
                                            fontWeight: FontWeight.w900,
                                          ),
                                        ),
                                      )
                                    else if (_isRecording)
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 8, vertical: 3),
                                        decoration: BoxDecoration(
                                          color: const Color(0xFF10B981)
                                              .withValues(alpha: 0.14),
                                          borderRadius:
                                              BorderRadius.circular(10),
                                        ),
                                        child: Text(
                                          '● AI ${_liveAiMatchedWords.length}/${words.length}',
                                          style: const TextStyle(
                                            color: Color(0xFF059669),
                                            fontSize: 11.2,
                                            fontWeight: FontWeight.w900,
                                          ),
                                        ),
                                      )
                                    else if (currentRecorded)
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 8, vertical: 3),
                                        decoration: BoxDecoration(
                                          color: recordedBlue
                                              .withValues(alpha: 0.14),
                                          borderRadius:
                                              BorderRadius.circular(10),
                                        ),
                                        child: Text(
                                          '✓ ${_resultsByAyah[_activeAyah]!.accuracyPercent}%',
                                          style: const TextStyle(
                                            color: recordedBlue,
                                            fontSize: 11.5,
                                            fontWeight: FontWeight.w900,
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                                const SizedBox(height: 12),
                                if (_revealedTextMode == 2) ...[
                                  Padding(
                                    padding: const EdgeInsets.symmetric(
                                        vertical: 10),
                                    child: Directionality(
                                      textDirection: TextDirection.rtl,
                                      child: Text(
                                        words.join(' '),
                                        textAlign: TextAlign.center,
                                        style: TextStyle(
                                          fontFamily:
                                              QuranTypography.quranWordsFont,
                                          fontFamilyFallback: const [
                                            'AmiriQuran',
                                            'Amiri'
                                          ],
                                          color: c.text,
                                          fontSize: 28,
                                          height: 1.9,
                                        ),
                                      ),
                                    ),
                                  ),
                                ] else if (_revealedTextMode == 1) ...[
                                  Padding(
                                    padding: const EdgeInsets.symmetric(
                                        vertical: 14),
                                    child: Directionality(
                                      textDirection: TextDirection.rtl,
                                      child: Text(
                                        '${words.take(2).join(' ')}  ...',
                                        textAlign: TextAlign.center,
                                        style: TextStyle(
                                          fontFamily:
                                              QuranTypography.quranWordsFont,
                                          fontFamilyFallback: const [
                                            'AmiriQuran',
                                            'Amiri'
                                          ],
                                          color: c.text,
                                          fontSize: 28,
                                          height: 1.9,
                                        ),
                                      ),
                                    ),
                                  ),
                                ] else if (showLiveWordGrid &&
                                    words.isNotEmpty) ...[
                                  Padding(
                                    padding: const EdgeInsets.symmetric(
                                        vertical: 6),
                                    child: Directionality(
                                      textDirection: TextDirection.rtl,
                                      child: Wrap(
                                        alignment: WrapAlignment.center,
                                        spacing: 8,
                                        runSpacing: 9,
                                        children: List.generate(words.length,
                                            (i) {
                                          final bool matched =
                                              _liveAiMatchedWords.contains(i);
                                          final bool wrong =
                                              _liveAiWrongWords.contains(i);
                                          final bool yellow =
                                              _liveAiYellowWords.contains(i);
                                          final bool hinted =
                                              _talqinHintedWords.contains(i);
                                          final bool visible =
                                              matched || wrong || hinted;

                                          if (!visible) {
                                            // Hidden masked pill (`••••`) until AI detects correctly!
                                            return Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                      horizontal: 14,
                                                      vertical: 10),
                                              decoration: BoxDecoration(
                                                color: isDark
                                                    ? Colors.white
                                                        .withValues(alpha: 0.08)
                                                    : const Color(0xFFE6ECF3),
                                                borderRadius:
                                                    BorderRadius.circular(13),
                                                border: Border.all(
                                                  color: isDark
                                                      ? Colors.white12
                                                      : const Color(0xFFD5DFEA),
                                                ),
                                              ),
                                              child: Text(
                                                '••••',
                                                style: TextStyle(
                                                  color: isDark
                                                      ? Colors.white38
                                                      : const Color(0xFF94A3B8),
                                                  fontSize: 15,
                                                  letterSpacing: 2.0,
                                                  fontWeight: FontWeight.w900,
                                                ),
                                              ),
                                            );
                                          }

                                          final Color chipBg = wrong
                                              ? const Color(0xFFEF4444)
                                                  .withValues(
                                                      alpha:
                                                          isDark ? 0.28 : 0.14)
                                              : yellow
                                                  ? const Color(0xFFF59E0B)
                                                      .withValues(
                                                          alpha: isDark
                                                              ? 0.26
                                                              : 0.16)
                                                  : matched
                                                      ? const Color(0xFF10B981)
                                                          .withValues(
                                                              alpha: isDark
                                                                  ? 0.24
                                                                  : 0.14)
                                                      : const Color(0xFF7C3AED)
                                                          .withValues(
                                                              alpha: isDark
                                                                  ? 0.24
                                                                  : 0.11);

                                          final Color chipBorder = wrong
                                              ? const Color(0xFFEF4444)
                                              : yellow
                                                  ? const Color(0xFFF59E0B)
                                                  : matched
                                                      ? const Color(0xFF10B981)
                                                      : const Color(0xFF7C3AED);

                                          final Color textColor = wrong
                                              ? (isDark
                                                  ? const Color(0xFFFCA5A5)
                                                  : const Color(0xFFB91C1C))
                                              : (isDark
                                                  ? Colors.white
                                                  : const Color(0xFF0F172A));

                                          return HafizWordBounceChip(
                                            matched: matched && !wrong,
                                            child: Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                      horizontal: 10,
                                                      vertical: 4),
                                              decoration: BoxDecoration(
                                                color: chipBg,
                                                borderRadius:
                                                    BorderRadius.circular(13),
                                                border: Border.all(
                                                  color: chipBorder,
                                                  width: wrong ? 1.8 : 1.3,
                                                ),
                                              ),
                                              child: Text(
                                                words[i],
                                                style: TextStyle(
                                                  fontFamily: QuranTypography
                                                      .quranWordsFont,
                                                  fontFamilyFallback: const [
                                                    'AmiriQuran',
                                                    'Amiri'
                                                  ],
                                                  color: textColor,
                                                  fontSize: 27,
                                                  height: 1.65,
                                                ),
                                              ),
                                            ),
                                          );
                                        }),
                                      ),
                                    ),
                                  ),
                                  if (_isRecording) ...[
                                    const SizedBox(height: 10),
                                    ClipRRect(
                                      borderRadius: BorderRadius.circular(6),
                                      child: LinearProgressIndicator(
                                        value: _liveLevel.clamp(0.06, 1.0),
                                        minHeight: 5,
                                        backgroundColor:
                                            c.border.withValues(alpha: 0.22),
                                        valueColor: AlwaysStoppedAnimation<Color>(
                                          _mistakeFlashActive
                                              ? const Color(0xFFEF4444)
                                              : const Color(0xFF10B981),
                                        ),
                                      ),
                                    ),
                                  ],
                                ] else ...[
                                  Padding(
                                    padding: const EdgeInsets.symmetric(
                                        vertical: 28),
                                    child: Column(
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      children: [
                                        Container(
                                          width: 52,
                                          height: 52,
                                          decoration: BoxDecoration(
                                            color: currentRecorded
                                                ? recordedBlue
                                                    .withValues(alpha: 0.12)
                                                : (isDark
                                                    ? Colors.white.withValues(
                                                        alpha: 0.06)
                                                    : const Color(0xFFF1F5F9)),
                                            shape: BoxShape.circle,
                                          ),
                                          child: Icon(
                                            currentRecorded
                                                ? Icons.check_circle_rounded
                                                : Icons.lock_outline_rounded,
                                            size: 30,
                                            color: currentRecorded
                                                ? recordedBlue
                                                : (isDark
                                                    ? Colors.white60
                                                    : const Color(0xFF64748B)),
                                          ),
                                        ),
                                        const SizedBox(height: 10),
                                        Text(
                                          currentRecorded
                                              ? (_isId
                                                  ? 'Ayat $_activeAyah lulus AI! Ulangi atau putar dial.'
                                                  : 'Ayah $_activeAyah passed! Retry or spin dial.')
                                              : (_isId
                                                  ? 'Teks disembunyikan untuk uji hafalan'
                                                  : 'Text hidden for memory recall'),
                                          textAlign: TextAlign.center,
                                          style: TextStyle(
                                            color: isDark
                                                ? Colors.white70
                                                : const Color(0xFF1E293B),
                                            fontSize: 13.2,
                                            fontWeight: FontWeight.w500,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                          // Floating "+5 ★" or "-5% • -5 ★" Penalty Animation
                          if (_pointPopCtrl.isAnimating)
                            Positioned(
                              top: 6 - (_pointPopCtrl.value * 36),
                              left: 0,
                              right: 0,
                              child: IgnorePointer(
                                child: Center(
                                  child: Opacity(
                                    opacity: (1.0 - _pointPopCtrl.value)
                                        .clamp(0.0, 1.0),
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 12, vertical: 5),
                                      decoration: BoxDecoration(
                                        gradient: LinearGradient(
                                          colors: _floatingPointIsPenalty
                                              ? const [
                                                  Color(0xFFEF4444),
                                                  Color(0xFFB91C1C),
                                                ]
                                              : const [
                                                  Color(0xFFFDE047),
                                                  Color(0xFFF59E0B),
                                                ],
                                        ),
                                        borderRadius:
                                            BorderRadius.circular(999),
                                        boxShadow: [
                                          BoxShadow(
                                            color: (_floatingPointIsPenalty
                                                    ? const Color(0xFFEF4444)
                                                    : const Color(0xFFF59E0B))
                                                .withValues(alpha: 0.45),
                                            blurRadius: 10,
                                            offset: const Offset(0, 3),
                                          ),
                                        ],
                                      ),
                                      child: Text(
                                        _floatingPointIsPenalty
                                            ? '✕ $_floatingPointLabel'
                                            : '✨ $_floatingPointLabel',
                                        style: TextStyle(
                                          color: _floatingPointIsPenalty
                                              ? Colors.white
                                              : const Color(0xFF451A03),
                                          fontSize: 13,
                                          fontWeight: FontWeight.w900,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    );
                  },
                ),

                if (_bannerNotice != null || _talqinHintArabic != null) ...[
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 12, vertical: 8),
                    decoration: BoxDecoration(
                      color: _mistakeFlashActive
                          ? const Color(0xFFEF4444)
                              .withValues(alpha: isDark ? 0.24 : 0.12)
                          : teal.withValues(alpha: isDark ? 0.18 : 0.10),
                      borderRadius: BorderRadius.circular(12),
                      border: _mistakeFlashActive
                          ? Border.all(
                              color: const Color(0xFFEF4444)
                                  .withValues(alpha: 0.5))
                          : null,
                    ),
                    child: _talqinHintArabic != null
                        ? Wrap(
                            alignment: WrapAlignment.center,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            spacing: 8,
                            runSpacing: 4,
                            children: [
                              Text(
                                _bannerNotice ?? '💡 Auto-Talqin:',
                                style: TextStyle(
                                  color: c.text,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              Directionality(
                                textDirection: TextDirection.rtl,
                                child: Text(
                                  _talqinHintArabic!,
                                  style: TextStyle(
                                    fontFamily: QuranTypography.quranWordsFont,
                                    fontFamilyFallback: const [
                                      'AmiriQuran',
                                      'Amiri',
                                    ],
                                    color: isDark
                                        ? const Color(0xFF5EEAD4)
                                        : const Color(0xFF0F766E),
                                    fontSize: 21,
                                    height: 1.5,
                                  ),
                                ),
                              ),
                            ],
                          )
                        : Text(
                            _bannerNotice!,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: _mistakeFlashActive
                                  ? (isDark
                                      ? const Color(0xFFFCA5A5)
                                      : const Color(0xFFB91C1C))
                                  : c.text,
                              fontSize: 11.6,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                  ),
                ],

                const SizedBox(height: 14),

                // 4. SIGNATURE CENTERPIECE: Interactive Metallic Rotary Ayah Dial
                _AyahRotaryDial(
                  startAyah: _startAyah,
                  endAyah: _endAyah,
                  activeAyah: _activeAyah,
                  recordedAyahs: _resultsByAyah.keys.toSet(),
                  isDark: isDark,
                  isIndonesian: _isId,
                  disabled: false,
                  onSelectAyah: (a) => unawaited(_selectAyah(a)),
                ),

                const SizedBox(height: 14),

                // 5. BANTUAN Header Row (`BANTUAN: [Ayat 1] • [🎧 Al-Husary ›]`)
                Row(
                  children: [
                    Text(
                      _isId ? 'BANTUAN:' : 'HELP:',
                      style: TextStyle(
                        color: isDark
                            ? Colors.white70
                            : const Color(0xFF334155),
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.4,
                      ),
                    ),
                    const SizedBox(width: 7),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 9, vertical: 3),
                      decoration: BoxDecoration(
                        color: isDark
                            ? amberNow.withValues(alpha: 0.20)
                            : const Color(0xFFFEF1DF),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        '${_isId ? "Ayat" : "Ayah"} $_activeAyah',
                        style: TextStyle(
                          color: isDark
                              ? const Color(0xFFFCD34D)
                              : const Color(0xFFC26B24),
                          fontSize: 11.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      child: Text(
                        '•',
                        style: TextStyle(
                          color: c.muted,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                    ValueListenableBuilder<QariReciter>(
                      valueListenable: _audio.selectedQariNotifier,
                      builder: (_, qari, __) {
                        return InkWell(
                          borderRadius: BorderRadius.circular(14),
                          onTap: _showQariPicker,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 4),
                            decoration: BoxDecoration(
                              color: isDark
                                  ? Colors.white.withValues(alpha: 0.08)
                                  : Colors.white,
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                color: isDark
                                    ? Colors.white.withValues(alpha: 0.14)
                                    : const Color(0xFFCBD5E1),
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.headphones_rounded,
                                    size: 13.5, color: teal),
                                const SizedBox(width: 5),
                                Text(
                                  '${qari.shortName} ›',
                                  style: TextStyle(
                                    color: isDark
                                        ? Colors.white
                                        : const Color(0xFF0F172A),
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 9),

                // 6. Single-Row 4 Colorful Tinted Outline Help Buttons (always enabled — software mute protects mic!)
                Row(
                  children: [
                    Expanded(
                      child: _assistBtn(
                        icon: Icons.play_arrow_rounded,
                        label: _isId ? 'Putar ayat' : 'Play ayah',
                        active: _playedFull,
                        tintColor: const Color(0xFF0F9488),
                        lightBg: const Color(0xFFECFAF7),
                        isDark: isDark,
                        onTap: () {
                          HapticFeedback.selectionClick();
                          setState(() => _playedFull = true);
                          unawaited(
                            _audio.play(
                              surah: _surah,
                              ayah: _activeAyah,
                              continuous: false,
                            ),
                          );
                        },
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: _assistBtn(
                        icon: Icons.fast_forward_rounded,
                        label: _isId ? 'Putar awalan' : 'Play start',
                        active: _playedOpening,
                        tintColor: const Color(0xFF0284C7),
                        lightBg: const Color(0xFFEFF8FF),
                        isDark: isDark,
                        onTap: () {
                          HapticFeedback.selectionClick();
                          setState(() => _playedOpening = true);
                          final endW =
                              math.min(1, math.max(0, words.length - 1));
                          unawaited(
                            _audio.playWord(
                              surah: _surah,
                              ayah: _activeAyah,
                              wordIndex: 0,
                              endWordIndex: endW,
                            ),
                          );
                        },
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: _assistBtn(
                        icon: Icons.visibility_outlined,
                        label: _isId ? 'Lihat ayat' : 'Show ayah',
                        active: _revealedTextMode == 2,
                        filledWhenActive: true,
                        tintColor: const Color(0xFFD97706),
                        lightBg: const Color(0xFFFFF7ED),
                        isDark: isDark,
                        onTap: () {
                          HapticFeedback.selectionClick();
                          setState(() {
                            if (_revealedTextMode == 2) {
                              _revealedTextMode = 0;
                            } else {
                              _revealedTextMode = 2;
                              _peekedFull = true;
                            }
                          });
                        },
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: _assistBtn(
                        icon: Icons.remove_red_eye_outlined,
                        label: _isId ? 'Lihat awalan' : 'Show start',
                        active: _revealedTextMode == 1,
                        filledWhenActive: true,
                        tintColor: const Color(0xFF7C3AED),
                        lightBg: const Color(0xFFF5F3FF),
                        isDark: isDark,
                        onTap: () {
                          HapticFeedback.selectionClick();
                          setState(() {
                            if (_revealedTextMode == 1) {
                              _revealedTextMode = 0;
                            } else {
                              _revealedTextMode = 1;
                              _peekedOpening = true;
                            }
                          });
                        },
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),

        // ── Bottom Real-Time Live AI Status & Control Bar ───────────────
        Container(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 14),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF0D1C24) : Colors.white,
            border: Border(
              top: BorderSide(
                color: isDark
                    ? Colors.white.withValues(alpha: 0.08)
                    : const Color(0xFFE5EFF4),
              ),
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Expanded(
                    child: SizedBox(
                      height: 50,
                      child: FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: _isRecording
                              ? const Color(0xFF059669)
                              : teal,
                          foregroundColor: Colors.white,
                          elevation: 0,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        onPressed: _isStartingMic ? null : _toggleRecordAyah,
                        icon: Icon(
                          _isRecording
                              ? Icons.graphic_eq_rounded
                              : Icons.mic_rounded,
                          size: 21,
                        ),
                        label: Text(
                          _isStartingMic
                              ? (_isId ? 'Menyiapkan AI...' : 'Starting AI...')
                              : _isRecording
                                  ? (_isId
                                      ? 'AI Aktif • Baca Ayat $_activeAyah (Jeda)'
                                      : 'Live AI • Recite Ayah $_activeAyah (Pause)')
                                  : (_isId
                                      ? 'Aktifkan Deteksi AI'
                                      : 'Enable Live AI Detection'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 14.2,
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (currentRecorded && _activeAyah < _endAyah) ...[
                    const SizedBox(width: 8),
                    SizedBox(
                      height: 50,
                      child: FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: recordedBlue,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(horizontal: 14),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        onPressed: () => unawaited(_selectAyah(_activeAyah + 1)),
                        child: Text(
                          _isId ? 'Lanjut →' : 'Next →',
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
              if (recordedCount > 0) ...[
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: teal,
                      side: BorderSide(color: teal.withValues(alpha: 0.6)),
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(13),
                      ),
                    ),
                    onPressed: _openResultsView,
                    icon: const Icon(Icons.assessment_rounded, size: 18),
                    label: Text(
                      _isId
                          ? 'Lihat Hasil Uji ($recordedCount/$_totalAyahs ayat) →'
                          : 'View Results ($recordedCount/$_totalAyahs ayahs) →',
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // PHASE 2: HASIL UJI AI & PERBANDINGAN SUARA PER AYAT (KAMU VS QARI)
  // ═══════════════════════════════════════════════════════════════════════════

  Widget _buildResultsView(ThemeColors c, bool isDark) {
    final results = _orderedResults;
    final teal = const Color(0xFF0D9488);
    final avgScore = results.isEmpty
        ? 0
        : (results.fold<int>(0, (s, r) => s + r.accuracyPercent) /
                results.length)
            .round()
            .clamp(0, 100);
    final totalUserSec =
        results.fold<double>(0.0, (s, r) => s + r.userDurationSec);
    final totalQariSec =
        results.fold<double>(0.0, (s, r) => s + r.estimatedQariSec);
    final anyAi = results.any((r) => r.usedAiScoring);

    final String feedbackTitle;
    if (avgScore >= 90) {
      feedbackTitle = _isId
          ? 'MasyaAllah, bacaanmu sudah sangat lancar! ✨'
          : 'MashaAllah, your recitation is fluent! ✨';
    } else if (avgScore >= 70) {
      feedbackTitle = _isId
          ? 'Bagus! Tinggal poles sedikit bagian yang bertanda merah.'
          : 'Great job! Polish the highlighted words below.';
    } else {
      feedbackTitle = _isId
          ? 'Semangat! Dengarkan Qari di bawah lalu ulangi lagi.'
          : 'Keep going! Compare with the Qari below and retry.';
    }

    return Column(
      children: [
        // Header
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
          child: Row(
            children: [
              _roundBackBtn(
                isDark: isDark,
                c: c,
                onTap: () {
                  unawaited(_audio.stop());
                  unawaited(_synth.stop());
                  setState(() => _showingResults = false);
                },
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _isId ? 'Hasil Uji' : 'Test Results',
                      style: TextStyle(
                        color: c.text,
                        fontSize: 16,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    Text(
                      '${_surahName(_surah)} · ${_isId ? "koreksi bacaan per ayat" : "per-ayah review"}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: c.muted,
                        fontSize: 11.4,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              _sfxToggleBtn(c, isDark),
              const SizedBox(width: 6),
              ValueListenableBuilder<QariReciter>(
                valueListenable: _audio.selectedQariNotifier,
                builder: (_, qari, __) {
                  return InkWell(
                    borderRadius: BorderRadius.circular(18),
                    onTap: _showQariPicker,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(
                        color: teal.withValues(alpha: isDark ? 0.22 : 0.12),
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(color: teal.withValues(alpha: 0.4)),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.headphones_rounded,
                              size: 14, color: teal),
                          const SizedBox(width: 4),
                          Text(
                            '${qari.shortName} ›',
                            style: TextStyle(
                              color: isDark ? const Color(0xFF5EEAD4) : teal,
                              fontSize: 11.2,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ],
          ),
        ),

        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(14, 8, 14, 20),
            children: [
              // Overall Score Card
              Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: isDark ? const Color(0xFF102029) : Colors.white,
                  borderRadius: BorderRadius.circular(22),
                  border: Border.all(color: c.border.withValues(alpha: 0.25)),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black
                          .withValues(alpha: isDark ? 0.22 : 0.05),
                      blurRadius: 14,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: Column(
                  children: [
                    if (avgScore >= 45) ...[
                      HafizResultsCelebrationBanner(
                        scorePercent: avgScore,
                        isId: _isId,
                      ),
                      const SizedBox(height: 6),
                    ],
                    Text(
                      anyAi
                          ? (_isId
                              ? 'Akurasi Bacaan AI (Sherpa-ONNX)'
                              : 'AI Word Accuracy (Sherpa-ONNX)')
                          : (_isId ? 'Cakupan Bacaan' : 'Recitation Coverage'),
                      style: TextStyle(
                        color: c.muted,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '$avgScore%',
                      style: TextStyle(
                        color: avgScore >= 80
                            ? teal
                            : (avgScore >= 60
                                ? const Color(0xFFF59E0B)
                                : const Color(0xFFEF4444)),
                        fontSize: 44,
                        fontWeight: FontWeight.w900,
                        letterSpacing: -1.0,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 6),
                      decoration: BoxDecoration(
                        color: teal.withValues(alpha: isDark ? 0.2 : 0.11),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: teal.withValues(alpha: 0.35)),
                      ),
                      child: Text(
                        '✓ ${_isId ? "Bacaanmu" : "Yours"} ${_fmtSec(totalUserSec)} · Qari ${_fmtSec(totalQariSec)}',
                        style: TextStyle(
                          color: isDark ? const Color(0xFF5EEAD4) : teal,
                          fontSize: 12.2,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      feedbackTitle,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: c.text,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      anyAi
                          ? (_isId
                              ? 'Hijau = terbaca tepat AI · Kuning = bantuan · Merah = perlu diulang. Bandingkan rekamanmu vs Qari di bawah untuk koreksi tajwid.'
                              : 'Green = AI matched · Amber = hinted · Red = review. Compare your voice vs Qari below for tajweed check.')
                          : (_isId
                              ? 'Mode offline tanpa model AI: skor dihitung dari cakupan durasi. Putar rekamanmu vs Qari di bawah untuk koreksi bersama orang tua/guru.'
                              : 'Offline fallback without AI model: compare your recording vs Qari below.'),
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: c.muted,
                        fontSize: 11,
                        height: 1.4,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),

              Text(
                _isId ? 'KOREKSI PER AYAT' : 'PER-AYAH REVIEW',
                style: TextStyle(
                  color: c.muted,
                  fontSize: 11.2,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1.0,
                ),
              ),
              const SizedBox(height: 10),

              for (final res in results) ...[
                _buildPerAyahResultCard(res, teal, c, isDark),
                const SizedBox(height: 12),
              ],
            ],
          ),
        ),

        // Bottom Sticky Bar: Rekam ulang | Simpan & selesai →
        Container(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 14),
          decoration: BoxDecoration(
            color: c.surface,
            border: Border(
              top: BorderSide(color: c.border.withValues(alpha: 0.22)),
            ),
          ),
          child: Row(
            children: [
              Expanded(
                flex: 4,
                child: OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: c.text,
                    side: BorderSide(color: c.border.withValues(alpha: 0.4)),
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16)),
                  ),
                  onPressed: () {
                    HapticFeedback.selectionClick();
                    unawaited(_audio.stop());
                    unawaited(_synth.stop());
                    setState(() => _showingResults = false);
                  },
                  child: Text(
                    _isId ? 'Rekam ulang' : 'Retry',
                    style: const TextStyle(
                        fontWeight: FontWeight.w800, fontSize: 13.5),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                flex: 6,
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: teal,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16)),
                  ),
                  onPressed: _saveResultsAndFinish,
                  child: Text(
                    _isId ? 'Simpan & selesai →' : 'Save & finish →',
                    style: const TextStyle(
                        fontWeight: FontWeight.w800, fontSize: 14),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildPerAyahResultCard(
    GuidedAyahTestResult res,
    Color teal,
    ThemeColors c,
    bool isDark,
  ) {
    final pct = res.accuracyPercent;
    final badgeColor = pct >= 80
        ? teal
        : (pct >= 60 ? const Color(0xFFF59E0B) : const Color(0xFFEF4444));
    final hasUserWav = res.recordedWavBytes != null &&
        res.recordedWavBytes!.isNotEmpty;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF102029) : Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: c.border.withValues(alpha: 0.25)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Ayah Number Badge + Score Pill
          Row(
            children: [
              Container(
                width: 28,
                height: 28,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: teal,
                  borderRadius: BorderRadius.circular(9),
                ),
                child: Text(
                  '${res.ayah}',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Text(
                  '${_isId ? "Ayat" : "Ayah"} ${res.ayah}',
                  style: TextStyle(
                    color: c.text,
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              if (res.mistakeCount > 0) ...[
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: const Color(0xFFEF4444)
                        .withValues(alpha: isDark ? 0.20 : 0.11),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: const Color(0xFFEF4444).withValues(alpha: 0.4),
                    ),
                  ),
                  child: Text(
                    '✕ ${res.mistakeCount} (-${res.mistakePenaltyPercent}%)',
                    style: const TextStyle(
                      color: Color(0xFFEF4444),
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
              ],
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                decoration: BoxDecoration(
                  color: badgeColor.withValues(alpha: isDark ? 0.22 : 0.12),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: badgeColor.withValues(alpha: 0.4)),
                ),
                child: Text(
                  '✓ $pct%',
                  style: TextStyle(
                    color: badgeColor,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),

          // Arabic Text Card with Per-Word AI Accuracy Coloring
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
            decoration: BoxDecoration(
              color: teal.withValues(alpha: isDark ? 0.14 : 0.08),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: teal.withValues(alpha: 0.28)),
            ),
            child: Directionality(
              textDirection: TextDirection.rtl,
              child: Wrap(
                alignment: WrapAlignment.center,
                spacing: 6,
                runSpacing: 6,
                children: List.generate(res.words.length, (i) {
                  final matched = res.aiMatchedWordIndices.contains(i);
                  final hinted = res.hintedWordIndices.contains(i);
                  Color? wordBg;
                  Color wordColor = c.text;
                  if (res.usedAiScoring) {
                    if (matched && !hinted) {
                      wordBg = const Color(0xFF10B981)
                          .withValues(alpha: isDark ? 0.24 : 0.16);
                    } else if (hinted) {
                      wordBg = const Color(0xFFF59E0B)
                          .withValues(alpha: isDark ? 0.24 : 0.18);
                    } else {
                      wordBg = const Color(0xFFEF4444)
                          .withValues(alpha: isDark ? 0.22 : 0.14);
                      wordColor = isDark
                          ? const Color(0xFFFCA5A5)
                          : const Color(0xFFB91C1C);
                    }
                  }
                  return Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: wordBg,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      res.words[i],
                      style: TextStyle(
                        fontFamily: QuranTypography.quranWordsFont,
                        fontFamilyFallback: const ['AmiriQuran', 'Amiri'],
                        color: wordColor,
                        fontSize: 25,
                        height: 1.8,
                      ),
                    ),
                  );
                }),
              ),
            ),
          ),
          const SizedBox(height: 12),

          // Player 1: "Kamu" (User Recorded Audio)
          if (hasUserWav)
            ValueListenableBuilder<bool>(
              valueListenable: _synth.isPlayingNotifier,
              builder: (_, playingAny, __) {
                final playingThis =
                    playingAny && _playingUserResultAyah == res.ayah;
                return ValueListenableBuilder<double>(
                  valueListenable: _synth.playbackProgressNotifier,
                  builder: (_, prog, __) {
                    final barVal = playingThis ? prog.clamp(0.0, 1.0) : 0.0;
                    return Row(
                      children: [
                        SizedBox(
                          width: 44,
                          child: Text(
                            _isId ? 'Kamu' : 'You',
                            style: TextStyle(
                              color: c.textSecondary,
                              fontSize: 11.8,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        Expanded(
                          child: InkWell(
                            borderRadius: BorderRadius.circular(14),
                            onTap: () => _playUserRecording(res),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 12, vertical: 9),
                              decoration: BoxDecoration(
                                color: isDark
                                    ? const Color(0xFF273540)
                                    : const Color(0xFF78716C),
                                borderRadius: BorderRadius.circular(14),
                              ),
                              child: Row(
                                children: [
                                  Icon(
                                    playingThis
                                        ? Icons.pause_rounded
                                        : Icons.play_arrow_rounded,
                                    color: Colors.white,
                                    size: 20,
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: ClipRRect(
                                      borderRadius: BorderRadius.circular(6),
                                      child: LinearProgressIndicator(
                                        value: barVal,
                                        minHeight: 5,
                                        backgroundColor:
                                            Colors.white.withValues(alpha: 0.28),
                                        valueColor:
                                            const AlwaysStoppedAnimation<Color>(
                                                Colors.white),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Text(
                                    _fmtSec(res.userDurationSec),
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                    );
                  },
                );
              },
            ),
          if (hasUserWav) const SizedBox(height: 8),

          // Player 2: "Qari" (Reference Murottal Audio)
          ValueListenableBuilder<int>(
            valueListenable: _audio.audioEventRevisionNotifier,
            builder: (_, __, ___) {
              final qariPlayingThis = _audio.isPlaying &&
                  _audio.activeSurah == res.surah &&
                  _audio.activeAyah == res.ayah;
              return Row(
                children: [
                  SizedBox(
                    width: 44,
                    child: Text(
                      'Qari',
                      style: TextStyle(
                        color: c.textSecondary,
                        fontSize: 11.8,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  Expanded(
                    child: InkWell(
                      borderRadius: BorderRadius.circular(14),
                      onTap: () {
                        HapticFeedback.selectionClick();
                        unawaited(_synth.stop());
                        if (qariPlayingThis) {
                          unawaited(_audio.stop());
                        } else {
                          unawaited(
                            _audio.play(
                              surah: res.surah,
                              ayah: res.ayah,
                              continuous: false,
                            ),
                          );
                        }
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 10),
                        decoration: BoxDecoration(
                          color: isDark
                              ? Colors.white.withValues(alpha: 0.06)
                              : const Color(0xFFF8FAFC),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: qariPlayingThis
                                ? teal
                                : c.border.withValues(alpha: 0.35),
                          ),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              qariPlayingThis
                                  ? Icons.stop_rounded
                                  : Icons.play_arrow_rounded,
                              color: teal,
                              size: 19,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                qariPlayingThis
                                    ? (_isId
                                        ? 'Memutar Qari...'
                                        : 'Playing Qari...')
                                    : (_isId
                                        ? 'Dengar qari ayat ini'
                                        : 'Listen to Qari for this ayah'),
                                style: TextStyle(
                                  color: c.text,
                                  fontSize: 12.2,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              );
            },
          ),

          // Optional 1-tap AI Ustadz Tajweed/Tafsir Help for this Ayah
          const SizedBox(height: 6),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              style: TextButton.styleFrom(
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              onPressed: () {
                unawaited(
                  QuranTafsirChatSheet.show(
                    context,
                    contextSurah: res.surah,
                    contextAyah: res.ayah,
                    initialQuestion: _isId
                        ? 'Jelaskan hukum tajwid penting & makna singkat ${_surahName(res.surah)} ayat ${res.ayah} agar mudah dihafal'
                        : 'Explain key tajweed and brief meaning of ${_surahName(res.surah)} ayah ${res.ayah} to help memorize',
                  ),
                );
              },
              icon: const Icon(Icons.auto_awesome_rounded,
                  size: 14, color: Color(0xFF10B981)),
              label: Text(
                _isId ? 'Tanya Tajwid & Makna AI' : 'Ask AI Tajweed & Meaning',
                style: const TextStyle(
                  color: Color(0xFF10B981),
                  fontSize: 11.2,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _assistBtn({
    required IconData icon,
    required String label,
    required bool active,
    bool filledWhenActive = false,
    required Color tintColor,
    required Color lightBg,
    required bool isDark,
    required VoidCallback? onTap,
  }) {
    final bool filled = active && filledWhenActive;
    final Color fg = filled
        ? Colors.white
        : (isDark ? tintColor.withValues(alpha: 0.95) : tintColor);
    final Color bg = filled
        ? tintColor
        : (isDark
            ? tintColor.withValues(alpha: active ? 0.24 : 0.14)
            : (active ? tintColor.withValues(alpha: 0.16) : lightBg));
    return InkWell(
      borderRadius: BorderRadius.circular(11),
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 9),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(11),
          border: Border.all(
            color: tintColor.withValues(alpha: filled ? 1.0 : 0.72),
            width: active ? 1.5 : 1.1,
          ),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 14, color: fg),
            const SizedBox(width: 3),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: fg,
                  fontSize: 10.6,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _legendDot(Color color, String label, ThemeColors c) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 9,
          height: 9,
          decoration: BoxDecoration(
            color: color,
            shape: BoxShape.circle,
          ),
        ),
        const SizedBox(width: 5),
        Text(
          label,
          style: TextStyle(
            color: c.textSecondary,
            fontSize: 11.5,
            fontWeight: FontWeight.w500,
          ),
        ),
      ],
    );
  }

  Widget _roundBackBtn({
    required bool isDark,
    required ThemeColors c,
    required VoidCallback onTap,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: Container(
        width: 38,
        height: 38,
        decoration: BoxDecoration(
          color: isDark ? Colors.white.withValues(alpha: 0.08) : Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: isDark
                ? Colors.white.withValues(alpha: 0.14)
                : const Color(0xFFE2E8F0),
          ),
          boxShadow: isDark
              ? null
              : [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.04),
                    blurRadius: 6,
                    offset: const Offset(0, 2),
                  ),
                ],
        ),
        child: Icon(Icons.chevron_left_rounded, color: c.text, size: 22),
      ),
    );
  }
}

/// Interactive metallic rotary dial for choosing ayahs in Uji Setoran AI.
/// Supports tapping any numbered segment, dragging clockwise/counter-clockwise
/// around the dial, or using the flanking `⏪` / `⏩` capsule steppers.
class _AyahRotaryDial extends StatefulWidget {
  final int startAyah;
  final int endAyah;
  final int activeAyah;
  final Set<int> recordedAyahs;
  final bool isDark;
  final bool isIndonesian;
  final bool disabled;
  final ValueChanged<int> onSelectAyah;

  const _AyahRotaryDial({
    required this.startAyah,
    required this.endAyah,
    required this.activeAyah,
    required this.recordedAyahs,
    required this.isDark,
    required this.isIndonesian,
    required this.disabled,
    required this.onSelectAyah,
  });

  @override
  State<_AyahRotaryDial> createState() => _AyahRotaryDialState();
}

class _AyahRotaryDialState extends State<_AyahRotaryDial> {
  static const double _dialSize = 212.0;
  static const double _startAngle = 3 * math.pi / 4; // 135 deg (7:30 o'clock)
  static const double _totalSweep = 3 * math.pi / 2; // 270 deg clockwise

  double? _lastDragAngle;
  double _accumulatedAngle = 0.0;

  List<int> get _visibleAyahs {
    final total = (widget.endAyah - widget.startAyah + 1).clamp(1, 286);
    if (total <= 10) {
      return [for (int a = widget.startAyah; a <= widget.endAyah; a++) a];
    }
    const int window = 9;
    int winStart = widget.activeAyah - (window ~/ 2);
    winStart = winStart.clamp(widget.startAyah, widget.endAyah - window + 1);
    return [for (int i = 0; i < window; i++) winStart + i];
  }

  void _handleTap(TapUpDetails details) {
    if (widget.disabled) return;
    final ayahs = _visibleAyahs;
    if (ayahs.isEmpty) return;

    final Offset center = const Offset(_dialSize / 2, _dialSize / 2);
    final Offset d = details.localPosition - center;
    final double r = d.distance;
    const double outerR = _dialSize * 0.48;
    const double innerR = _dialSize * 0.22;
    if (r < innerR || r > outerR + 8) return;

    double angle = math.atan2(d.dy, d.dx);
    if (angle < 0) angle += 2 * math.pi;

    double rel = angle - _startAngle;
    while (rel < 0) {
      rel += 2 * math.pi;
    }
    while (rel >= 2 * math.pi) {
      rel -= 2 * math.pi;
    }
    if (rel > _totalSweep) return;

    final double segSweep = _totalSweep / ayahs.length;
    final int idx = (rel / segSweep).floor().clamp(0, ayahs.length - 1);
    widget.onSelectAyah(ayahs[idx]);
  }

  void _handlePanStart(DragStartDetails details) {
    if (widget.disabled) return;
    const Offset center = Offset(_dialSize / 2, _dialSize / 2);
    final Offset d = details.localPosition - center;
    _lastDragAngle = math.atan2(d.dy, d.dx);
    _accumulatedAngle = 0.0;
  }

  void _handlePanUpdate(DragUpdateDetails details) {
    if (widget.disabled || _lastDragAngle == null) return;
    const Offset center = Offset(_dialSize / 2, _dialSize / 2);
    final Offset d = details.localPosition - center;
    if (d.distance < 16) return;

    final double angle = math.atan2(d.dy, d.dx);
    double delta = angle - _lastDragAngle!;
    if (delta > math.pi) delta -= 2 * math.pi;
    if (delta < -math.pi) delta += 2 * math.pi;
    _lastDragAngle = angle;
    _accumulatedAngle += delta;

    final double stepRad = (_totalSweep / math.max(5, _visibleAyahs.length)) * 0.85;
    if (_accumulatedAngle >= stepRad) {
      _accumulatedAngle = 0.0;
      if (widget.activeAyah < widget.endAyah) {
        widget.onSelectAyah(widget.activeAyah + 1);
      }
    } else if (_accumulatedAngle <= -stepRad) {
      _accumulatedAngle = 0.0;
      if (widget.activeAyah > widget.startAyah) {
        widget.onSelectAyah(widget.activeAyah - 1);
      }
    }
  }

  void _handlePanEnd(DragEndDetails _) {
    _lastDragAngle = null;
    _accumulatedAngle = 0.0;
  }

  @override
  Widget build(BuildContext context) {
    final ayahs = _visibleAyahs;
    final bool canPrev = !widget.disabled && widget.activeAyah > widget.startAyah;
    final bool canNext = !widget.disabled && widget.activeAyah < widget.endAyah;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        // Top center dot indicator
        Container(
          width: 6,
          height: 6,
          decoration: BoxDecoration(
            color: widget.isDark
                ? Colors.white54
                : const Color(0xFF64748B),
            shape: BoxShape.circle,
          ),
        ),
        const SizedBox(height: 6),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
            // Left Rewind Pill Stepper
            _capsuleStepper(
              icon: Icons.fast_rewind_rounded,
              enabled: canPrev,
              alignLeft: false,
              onTap: canPrev
                  ? () => widget.onSelectAyah(widget.activeAyah - 1)
                  : null,
            ),
            const SizedBox(width: 4),
            // Center Rotary Wheel + Flanking Curved Guide Arrows
            SizedBox(
              width: _dialSize + 36,
              height: _dialSize + 10,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  IgnorePointer(
                    child: CustomPaint(
                      size: const Size(_dialSize + 36, _dialSize + 10),
                      painter: _DialSideArrowsPainter(isDark: widget.isDark),
                    ),
                  ),
                  GestureDetector(
                    onTapUp: _handleTap,
                    onPanStart: _handlePanStart,
                    onPanUpdate: _handlePanUpdate,
                    onPanEnd: _handlePanEnd,
                    child: SizedBox(
                      width: _dialSize,
                      height: _dialSize,
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          CustomPaint(
                            size: const Size(_dialSize, _dialSize),
                            painter: _AyahRotaryDialPainter(
                              ayahs: ayahs,
                              activeAyah: widget.activeAyah,
                              recordedAyahs: widget.recordedAyahs,
                              isDark: widget.isDark,
                              startAngle: _startAngle,
                              totalSweep: _totalSweep,
                            ),
                          ),
                          // Center Hub Text (`AYAT 1` / `1`)
                          IgnorePointer(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  '${widget.isIndonesian ? "AYAT" : "AYAH"} ${widget.activeAyah}',
                                  style: TextStyle(
                                    color: widget.isDark
                                        ? Colors.white60
                                        : const Color(0xFF475569),
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: 0.6,
                                  ),
                                ),
                                const SizedBox(height: 1),
                                AnimatedSwitcher(
                                  duration: const Duration(milliseconds: 170),
                                  transitionBuilder: (child, anim) =>
                                      ScaleTransition(
                                    scale: anim,
                                    child: FadeTransition(
                                      opacity: anim,
                                      child: child,
                                    ),
                                  ),
                                  child: Text(
                                    '${widget.activeAyah}',
                                    key: ValueKey<int>(widget.activeAyah),
                                    style: TextStyle(
                                      color: widget.isDark
                                          ? Colors.white
                                          : const Color(0xFF0F172A),
                                      fontSize: 28,
                                      fontWeight: FontWeight.w900,
                                      height: 1.05,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 4),
            // Right Fast-Forward Pill Stepper
            _capsuleStepper(
              icon: Icons.fast_forward_rounded,
              enabled: canNext,
              alignLeft: true,
              onTap: canNext
                  ? () => widget.onSelectAyah(widget.activeAyah + 1)
                  : null,
            ),
          ],
        ),
        ),
      ],
    );
  }

  Widget _capsuleStepper({
    required IconData icon,
    required bool enabled,
    required bool alignLeft,
    required VoidCallback? onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 54,
        height: 28,
        padding: const EdgeInsets.all(2.5),
        decoration: BoxDecoration(
          color: widget.isDark
              ? Colors.white.withValues(alpha: 0.08)
              : const Color(0xFFE6EDF3),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: widget.isDark
                ? Colors.white.withValues(alpha: 0.14)
                : const Color(0xFFD0DCE6),
          ),
        ),
        child: Row(
          mainAxisAlignment:
              alignLeft ? MainAxisAlignment.start : MainAxisAlignment.end,
          children: [
            if (!alignLeft)
              Expanded(
                child: Center(
                  child: Container(
                    width: 10,
                    height: 3.5,
                    decoration: BoxDecoration(
                      color: widget.isDark
                          ? Colors.white24
                          : const Color(0xFFBCC8D4),
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                ),
              ),
            Container(
              width: 26,
              height: 22,
              decoration: BoxDecoration(
                color: widget.isDark ? const Color(0xFF1E323D) : Colors.white,
                borderRadius: BorderRadius.circular(14),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black
                        .withValues(alpha: widget.isDark ? 0.25 : 0.10),
                    blurRadius: 4,
                    offset: const Offset(0, 1.5),
                  ),
                ],
              ),
              child: Icon(
                icon,
                size: 15,
                color: enabled
                    ? (widget.isDark
                        ? Colors.white
                        : const Color(0xFF334155))
                    : (widget.isDark
                        ? Colors.white24
                        : const Color(0xFF94A3B8)),
              ),
            ),
            if (alignLeft)
              Expanded(
                child: Center(
                  child: Container(
                    width: 10,
                    height: 3.5,
                    decoration: BoxDecoration(
                      color: widget.isDark
                          ? Colors.white24
                          : const Color(0xFFBCC8D4),
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _AyahRotaryDialPainter extends CustomPainter {
  final List<int> ayahs;
  final int activeAyah;
  final Set<int> recordedAyahs;
  final bool isDark;
  final double startAngle;
  final double totalSweep;

  const _AyahRotaryDialPainter({
    required this.ayahs,
    required this.activeAyah,
    required this.recordedAyahs,
    required this.isDark,
    required this.startAngle,
    required this.totalSweep,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final Offset c = Offset(size.width / 2, size.height / 2);
    final double outerR = size.width * 0.48;
    final double innerR = size.width * 0.285;
    final double hubOuterR = size.width * 0.27;
    final double hubRingR = size.width * 0.22;

    // 1. Soft Outer Drop Shadow
    canvas.drawCircle(
      c.translate(0, 4),
      outerR,
      Paint()
        ..color = Colors.black.withValues(alpha: isDark ? 0.35 : 0.12)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 12),
    );

    // 2. Metallic Base Disc
    final Rect outerRect = Rect.fromCircle(center: c, radius: outerR);
    canvas.drawCircle(
      c,
      outerR,
      Paint()
        ..shader = LinearGradient(
          colors: isDark
              ? const [Color(0xFF1D313C), Color(0xFF101D24)]
              : const [Color(0xFFFFFFFF), Color(0xFFDFE6EE)],
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
        ).createShader(outerRect),
    );

    // 3. Draw Numbered Segments
    final int n = ayahs.length;
    if (n > 0) {
      final double segSweep = totalSweep / n;
      final Rect innerRect = Rect.fromCircle(center: c, radius: innerR);

      for (int i = 0; i < n; i++) {
        final int ayahNum = ayahs[i];
        final bool isCurrent = ayahNum == activeAyah;
        final bool isRecorded = recordedAyahs.contains(ayahNum);
        final double a0 = startAngle + i * segSweep;
        final double a1 = a0 + segSweep;

        final Path segPath = Path()
          ..arcTo(outerRect, a0, segSweep, true)
          ..arcTo(innerRect, a1, -segSweep, false)
          ..close();

        final Paint segPaint = Paint()..style = PaintingStyle.fill;
        if (isCurrent) {
          segPaint.shader = const LinearGradient(
            colors: [Color(0xFFFCD34D), Color(0xFFF59E0B)],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ).createShader(outerRect);
        } else if (isRecorded) {
          segPaint.shader = const LinearGradient(
            colors: [Color(0xFF38BDF8), Color(0xFF0284C7)],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ).createShader(outerRect);
        } else {
          segPaint.shader = LinearGradient(
            colors: isDark
                ? const [Color(0xFF1D313C), Color(0xFF15252E)]
                : const [Color(0xFFFAFCFE), Color(0xFFE7EEF5)],
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
          ).createShader(outerRect);
        }
        canvas.drawPath(segPath, segPaint);

        // Segment divider spoke
        final Offset pStart = Offset(
          c.dx + innerR * math.cos(a0),
          c.dy + innerR * math.sin(a0),
        );
        final Offset pEnd = Offset(
          c.dx + outerR * math.cos(a0),
          c.dy + outerR * math.sin(a0),
        );
        canvas.drawLine(
          pStart,
          pEnd,
          Paint()
            ..color = isDark
                ? Colors.white.withValues(alpha: 0.16)
                : const Color(0xFFCBD5E1)
            ..strokeWidth = 1.2,
        );

        // Closing spoke for final segment
        if (i == n - 1) {
          final Offset pLastStart = Offset(
            c.dx + innerR * math.cos(a1),
            c.dy + innerR * math.sin(a1),
          );
          final Offset pLastEnd = Offset(
            c.dx + outerR * math.cos(a1),
            c.dy + outerR * math.sin(a1),
          );
          canvas.drawLine(
            pLastStart,
            pLastEnd,
            Paint()
              ..color = isDark
                  ? Colors.white.withValues(alpha: 0.16)
                  : const Color(0xFFCBD5E1)
              ..strokeWidth = 1.2,
          );
        }

        // Segment Number Label (tangentially aligned like a rotary dial)
        final double midAngle = a0 + segSweep / 2;
        final double labelR = (innerR + outerR) / 2;
        final Offset labelPos = Offset(
          c.dx + labelR * math.cos(midAngle),
          c.dy + labelR * math.sin(midAngle),
        );

        final TextPainter tp = TextPainter(
          text: TextSpan(
            text: '$ayahNum',
            style: TextStyle(
              color: (isCurrent || isRecorded)
                  ? Colors.white
                  : (isDark
                      ? const Color(0xFFE2E8F0)
                      : const Color(0xFF334155)),
              fontSize: n <= 7 ? 17 : 14,
              fontWeight: FontWeight.w800,
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();

        canvas.save();
        canvas.translate(labelPos.dx, labelPos.dy);
        canvas.rotate(midAngle + math.pi / 2);
        tp.paint(canvas, Offset(-tp.width / 2, -tp.height / 2));
        canvas.restore();
      }
    }

    // 4. Outer Crisp Bevel Rim
    canvas.drawCircle(
      c,
      outerR,
      Paint()
        ..color = isDark
            ? Colors.white.withValues(alpha: 0.22)
            : const Color(0xFFB8C7D6)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6,
    );

    // 5. Recessed Inner Ring Groove
    canvas.drawCircle(
      c,
      innerR,
      Paint()
        ..color = isDark
            ? Colors.black.withValues(alpha: 0.55)
            : const Color(0xFFB0BEC5)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.6,
    );

    // 6. Metallic Center Hub Disc
    final Rect hubRect = Rect.fromCircle(center: c, radius: hubOuterR);
    canvas.drawCircle(
      c,
      hubOuterR,
      Paint()
        ..shader = LinearGradient(
          colors: isDark
              ? const [Color(0xFF223743), Color(0xFF122129)]
              : const [Color(0xFFFFFFFF), Color(0xFFE5ECF2)],
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
        ).createShader(hubRect),
    );
    canvas.drawCircle(
      c,
      hubOuterR,
      Paint()
        ..color = isDark
            ? Colors.white.withValues(alpha: 0.16)
            : const Color(0xFFCBD5E1)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2,
    );

    // 7. Signature Warm Amber Progress Ring + Top 12-o'clock Notch & Dot
    canvas.drawCircle(
      c,
      hubRingR,
      Paint()
        ..color = const Color(0xFFF59E0B)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.6,
    );
    canvas.drawCircle(
      Offset(c.dx, c.dy - hubRingR - 5.5),
      2.0,
      Paint()..color = const Color(0xFFF59E0B),
    );
    canvas.drawLine(
      Offset(c.dx, c.dy - hubRingR + 2),
      Offset(c.dx, c.dy - hubRingR + 11),
      Paint()
        ..color = const Color(0xFFF59E0B)
        ..strokeWidth = 3.2
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(covariant _AyahRotaryDialPainter oldDelegate) {
    return oldDelegate.activeAyah != activeAyah ||
        oldDelegate.isDark != isDark ||
        oldDelegate.ayahs.length != ayahs.length ||
        oldDelegate.recordedAyahs.length != recordedAyahs.length ||
        !oldDelegate.recordedAyahs.containsAll(recordedAyahs);
  }
}

class _DialSideArrowsPainter extends CustomPainter {
  final bool isDark;
  const _DialSideArrowsPainter({required this.isDark});

  @override
  void paint(Canvas canvas, Size size) {
    final Offset c = Offset(size.width / 2, size.height / 2);
    final double arcR = size.height * 0.50 + 8;
    final Color arrowColor =
        isDark ? Colors.white38 : const Color(0xFF64748B);

    final Paint arcPaint = Paint()
      ..color = arrowColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..strokeCap = StrokeCap.round;

    final Rect rect = Rect.fromCircle(center: c, radius: arcR);

    // Left upward clockwise arc
    const double leftStart = 2.48;
    const double leftSweep = 1.18;
    canvas.drawArc(rect, leftStart, leftSweep, false, arcPaint);
    _drawArrowHead(canvas, c, arcR, leftStart + leftSweep, arrowColor);

    // Right downward clockwise arc
    const double rightStart = -0.62;
    const double rightSweep = 1.18;
    canvas.drawArc(rect, rightStart, rightSweep, false, arcPaint);
    _drawArrowHead(canvas, c, arcR, rightStart + rightSweep, arrowColor);
  }

  void _drawArrowHead(
    Canvas canvas,
    Offset center,
    double radius,
    double endAngle,
    Color color,
  ) {
    final Offset tip = Offset(
      center.dx + radius * math.cos(endAngle),
      center.dy + radius * math.sin(endAngle),
    );
    final double tangent = endAngle + math.pi / 2;
    const double len = 7.0;
    const double spread = 0.52;
    final Offset p1 = Offset(
      tip.dx - len * math.cos(tangent - spread),
      tip.dy - len * math.sin(tangent - spread),
    );
    final Offset p2 = Offset(
      tip.dx - len * math.cos(tangent + spread),
      tip.dy - len * math.sin(tangent + spread),
    );
    final Path head = Path()
      ..moveTo(tip.dx, tip.dy)
      ..lineTo(p1.dx, p1.dy)
      ..lineTo(p2.dx, p2.dy)
      ..close();
    canvas.drawPath(head, Paint()..color = color);
  }

  @override
  bool shouldRepaint(covariant _DialSideArrowsPainter oldDelegate) =>
      oldDelegate.isDark != isDark;
}
