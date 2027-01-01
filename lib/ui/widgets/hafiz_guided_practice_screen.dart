import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../audio/hafiz_celebration_sound.dart';
import '../../audio/quran_audio_service.dart';
import '../../core/app_audio_processor.dart';
import '../../core/app_state.dart';
import '../../core/hafiz_guided_session_store.dart';
import '../../core/hafiz_program_service.dart';
import '../../core/hafiz_srs_service.dart';
import '../../core/highlighting_controller.dart';
import '../../core/prayer_ring_remote_service.dart';
import '../kitabah_canvas_screen.dart';
import 'hafiz_celebration_widgets.dart';
import 'hafiz_guided_exam_screen.dart';
import 'hafiz_guided_listen_screen.dart';
import 'hafiz_kids_ui.dart';
import 'hafiz_practice_hub_art.dart';

/// **Step 2: Latihan Hafalan — Colorful Hub + AI Progressive Word Reveal**.
///
/// Phase A: Vibrant Mode & Method Hub (Ziyadah, Murojaah, Kitabah, Tasmi', Talqin,
///          Sambung Ayat, Tebak Ayat, Hafalan Acak, Statistik Hafalan, & Quick Resume).
/// Phase B: Interactive Voice-Driven Progressive Reveal powered by mi-qro's existing
///          on-device Sherpa-ONNX Arabic ASR (`HighlightingController`) + Auto-Talqin 2-word whisper.
class HafizGuidedPracticeScreen extends StatefulWidget {
  final HighlightingController controller;
  final int initialSurah;
  final int initialStartAyah;
  final int initialEndAyah;
  final String initialMode; // 'ziyadah' | 'murojaah'
  final bool autoEnterDrill;
  final VoidCallback? onOpenRandomExam;
  final VoidCallback? onOpenKhatamMap;
  final VoidCallback? onOpenProDrills;
  final VoidCallback? onOpenMoreHafalanTools;

  const HafizGuidedPracticeScreen({
    super.key,
    required this.controller,
    required this.initialSurah,
    required this.initialStartAyah,
    required this.initialEndAyah,
    this.initialMode = 'ziyadah',
    this.autoEnterDrill = false,
    this.onOpenRandomExam,
    this.onOpenKhatamMap,
    this.onOpenProDrills,
    this.onOpenMoreHafalanTools,
  });

  static Future<void> show(
    BuildContext context, {
    required HighlightingController controller,
    required int surah,
    required int startAyah,
    required int endAyah,
    String mode = 'ziyadah',
    bool autoEnterDrill = false,
    VoidCallback? onOpenRandomExam,
    VoidCallback? onOpenKhatamMap,
    VoidCallback? onOpenProDrills,
    VoidCallback? onOpenMoreHafalanTools,
  }) {
    return Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => HafizGuidedPracticeScreen(
          controller: controller,
          initialSurah: surah,
          initialStartAyah: startAyah,
          initialEndAyah: endAyah,
          initialMode: mode,
          autoEnterDrill: autoEnterDrill,
          onOpenRandomExam: onOpenRandomExam,
          onOpenKhatamMap: onOpenKhatamMap,
          onOpenProDrills: onOpenProDrills,
          onOpenMoreHafalanTools: onOpenMoreHafalanTools,
        ),
      ),
    );
  }

  @override
  State<HafizGuidedPracticeScreen> createState() =>
      _HafizGuidedPracticeScreenState();
}

class _HafizGuidedPracticeScreenState extends State<HafizGuidedPracticeScreen> {
  final HafizSrsService _srs = HafizSrsService.instance;
  final HafizGuidedSessionStore _store = HafizGuidedSessionStore.instance;
  final QuranAudioService _audio = QuranAudioService.instance;

  bool _inDrill = false;
  late String _mode; // 'ziyadah' | 'murojaah'
  late int _surah;
  late int _startAyah;
  late int _endAyah;
  late int _activeAyah;

  // Mask level: 0 = full mask (words reveal as spoken), 1 = first word visible, 2 = full text
  int _maskLevel = 0;
  // Default OFF: Auto-Talqin only activates when user presses the Talqin button
  bool _autoTalqin = false;
  final bool _autoAdvance = true;
  bool _showAyahCelebration = false;
  String? _celebratedAyahKey;
  Timer? _autoAdvanceTimer;
  Timer? _celebrationDelayTimer;
  final Set<int> _manualRevealedWords = <int>{};
  final Set<int> _aiMatchedWords = <int>{};
  final Set<int> _aiWrongWords = <int>{};

  // Real-time Mushaf Sherpa-ONNX ASR state (AppAudioProcessor 480ms Float32 pipeline)
  final AppAudioProcessor _audioProc = AppAudioProcessor();
  bool _listening = false;
  bool _startingMic = false;
  bool _ctrlListenerAttached = false;
  bool _asrTextListenerAttached = false;
  double _liveMicLevel = 0.0;
  String? _statusMsg;
  String? _talqinHintArabic;
  Timer? _stallTimer;
  Timer? _mistakeFlashTimer;
  bool _mistakeFlashActive = false;
  int _ayahMistakeCount = 0;
  String _lastCheckedAsrText = '';
  bool _wasAudioSpeaking = false;
  DateTime _micEchoMuteUntil = DateTime.fromMillisecondsSinceEpoch(0);
  DateTime _lastProgressAt = DateTime.now();
  DateTime _lastWhisperAt = DateTime.fromMillisecondsSinceEpoch(0);
  DateTime _lastMismatchBeepAt = DateTime.fromMillisecondsSinceEpoch(0);

  int get _liveDrillScorePercent =>
      (100 - (_ayahMistakeCount * GuidedAyahTestResult.penaltyPerMistakePercent))
          .clamp(0, 100);

  @override
  void initState() {
    super.initState();
    _mode = widget.initialMode;
    _surah = widget.initialSurah;
    final maxA = QuranMetadata.getAyahCount(_surah).clamp(1, 286);
    _startAyah = widget.initialStartAyah.clamp(1, maxA);
    _endAyah = widget.initialEndAyah.clamp(_startAyah, maxA);
    _activeAyah = _startAyah;
    _inDrill = widget.autoEnterDrill;
    unawaited(_srs.ensureLoaded());
    unawaited(_store.ensureLoaded());
    unawaited(HafizCelebrationSound.instance.ensureLoaded());
    if (_inDrill) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _inDrill) {
          unawaited(_startVoiceDrill(autoStart: true));
        }
      });
    }
    unawaited(_initRingRemote());
  }

  Future<void> _initRingRemote() async {
    final ring = PrayerRingRemoteService.instance;
    await ring.ensureLoaded();
    if (!mounted) return;
    await ring.registerConsumer(
      'hafiz_practice',
      onAction: _handleRingAction,
    );
  }

  void _handleRingAction(PrayerRingAction action, RingSignalEvent event) {
    if (!mounted) return;
    final app = AppState.instance;
    switch (action) {
      case PrayerRingAction.nextAyah:
        if (_activeAyah < _endAyah) {
          unawaited(_switchAyah(_activeAyah + 1));
        }
        break;
      case PrayerRingAction.prevAyah:
        if (_activeAyah > _startAyah) {
          unawaited(_switchAyah(_activeAyah - 1));
        }
        break;
      case PrayerRingAction.nextRakaat:
        final next = _activeAyah < _endAyah ? _activeAyah + 1 : _startAyah;
        unawaited(_switchAyah(next));
        break;
      case PrayerRingAction.toggleMic:
        if (!_startingMic) {
          unawaited(_toggleVoiceDrill());
        }
        break;
      case PrayerRingAction.toggleTalqin:
        _toggleAutoTalqin();
        break;
      case PrayerRingAction.toggleSambungAyat:
        _peekNextWord();
        break;
      case PrayerRingAction.toggleTajwid:
        final nextTajwid = app.currentMode != AppMode.tajweed;
        app.setMode(nextTajwid ? AppMode.tajweed : AppMode.wordChecker);
        widget.controller.setTajweedMode(nextTajwid);
        break;
      case PrayerRingAction.toggleHideAyat:
        app.toggleBlurMode();
        break;
      case PrayerRingAction.toggleTranslation:
        unawaited(app.toggleInlineTranslation());
        break;
      case PrayerRingAction.togglePlayerMode:
        HapticFeedback.selectionClick();
        if (_audio.isPlaying) {
          unawaited(_audio.stop());
        } else {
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
      PrayerRingRemoteService.instance.unregisterConsumer('hafiz_practice'),
    );
    _celebrationDelayTimer?.cancel();
    _autoAdvanceTimer?.cancel();
    _mistakeFlashTimer?.cancel();
    unawaited(_stopVoiceDrill(disposeAudio: true));
    unawaited(_audio.stop());
    super.dispose();
  }

  bool get _isId => AppState.instance.isIndonesian;

  String _surahName(int s) {
    final meta = widget.controller.repository.surahMetadata;
    if (s >= 1 && s <= meta.length) return meta[s - 1].surahNameEn;
    return QuranMetadata.getSurahNameEnglish(s);
  }

  List<String> _wordsFor(int surah, int ayah) {
    return widget.controller.repository.getVerse(surah, ayah)?.uthmaniWords ??
        const <String>[];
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
      ctrl.addListener(_onAsrTick);
      _ctrlListenerAttached = true;
    }
    if (!_asrTextListenerAttached) {
      ctrl.debugRecognizedText.addListener(_onAsrTranscriptCheck);
      _asrTextListenerAttached = true;
    }
    _audioProc.clearBuffer();
  }

  void _enterDrill({
    required String mode,
    required int surah,
    required int startAyah,
    required int endAyah,
  }) {
    HapticFeedback.selectionClick();
    final maxA = QuranMetadata.getAyahCount(surah).clamp(1, 286);
    final sA = startAyah.clamp(1, maxA);
    final eA = endAyah.clamp(sA, maxA);
    setState(() {
      _mode = mode;
      _surah = surah;
      _startAyah = sA;
      _endAyah = eA;
      _activeAyah = sA;
      _maskLevel = mode == 'murojaah' ? 0 : 1;
      _manualRevealedWords.clear();
      _aiMatchedWords.clear();
      _aiWrongWords.clear();
      _ayahMistakeCount = 0;
      _mistakeFlashActive = false;
      _showAyahCelebration = false;
      _celebratedAyahKey = null;
      _celebrationDelayTimer?.cancel();
      _autoAdvanceTimer?.cancel();
      _statusMsg = null;
      _talqinHintArabic = null;
      _inDrill = true;
    });
    unawaited(
      _store.recordActivity(
        surah: surah,
        startAyah: sA,
        endAyah: eA,
        stepMode: mode,
      ),
    );
    // Real-time instant AI listening immediately upon entering drill!
    unawaited(_startVoiceDrill(autoStart: true));
  }

  Future<void> _toggleVoiceDrill() async {
    if (_listening || _startingMic) {
      await _stopVoiceDrill();
    } else {
      await _startVoiceDrill(autoStart: false);
    }
  }

  Future<void> _startVoiceDrill({bool autoStart = false}) async {
    if (_startingMic || _listening) return;
    if (!autoStart) HapticFeedback.mediumImpact();
    await _audio.stop();
    if (!mounted) return;
    setState(() {
      _startingMic = true;
      _talqinHintArabic = null;
      _statusMsg = _isId
          ? 'Menyiapkan AI Deteksi Suara Real-Time...'
          : 'Starting real-time AI voice detection...';
    });

    try {
      // 1. Ensure existing Sherpa-ONNX model is ready
      final ensureAi = AppState.instance.onPracticeStudioEnsureAiReady;
      if (ensureAi != null) {
        final ok = await ensureAi(autoStart ? null : context);
        if (!mounted) return;
        if (!ok) {
          setState(() {
            _startingMic = false;
            _statusMsg = _isId
                ? 'Model AI belum aktif. Ketuk tombol di bawah atau ketuk kata untuk membuka manual.'
                : 'AI model not active yet. Tap below or tap words to reveal manually.';
          });
          return;
        }
      }

      // 2. Check mic permission via Mushaf's AppAudioProcessor (exact 16kHz 480ms pipeline)
      final allowed = await _audioProc.hasPermission();
      if (!allowed) {
        if (mounted) {
          setState(() {
            _startingMic = false;
            _statusMsg = autoStart
                ? (_isId
                    ? 'Ketuk "Aktifkan AI Real-Time" di bawah untuk mulai baca langsung.'
                    : 'Tap "Enable Real-Time AI" below to recite live.')
                : (_isId
                    ? 'Izin mikrofon ditolak. Aktifkan izin mic di pengaturan.'
                    : 'Microphone permission denied.');
          });
        }
        return;
      }

      // 3. Bind existing Mushaf HighlightingController pipeline to active Surah & Ayah
      await _bindControllerToActiveAyah(fullSurahInit: true);
      if (!mounted) return;

      _listening = true;
      _startingMic = false;
      _wasAudioSpeaking = false;
      _micEchoMuteUntil = DateTime.fromMillisecondsSinceEpoch(0);
      _lastProgressAt = DateTime.now();

      await _audioProc.start(
        onChunk: (Float32List chunk, bool isFinal) {
          if (!mounted || !_listening || chunk.isEmpty) return;
          final bool audioBusy = _audio.isPlaying || _audio.isBuffering;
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
            _lastProgressAt = now;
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
          widget.controller.feed(chunk, isFinal: isFinal);

          double sumSq = 0.0;
          for (int i = 0; i < chunk.length; i++) {
            final double s = chunk[i];
            sumSq += s * s;
          }
          final rms = math.sqrt(sumSq / math.max(1, chunk.length));
          final lvl = (rms * 5.0).clamp(0.0, 1.0);
          if ((lvl - _liveMicLevel).abs() > 0.06) {
            setState(() => _liveMicLevel = lvl);
          }
        },
      );

      if (!mounted) {
        await _audioProc.stop();
        return;
      }

      // 4. Auto-Talqin 2-word whisper watchdog when stalled > 4.5s
      _stallTimer?.cancel();
      _stallTimer = Timer.periodic(
        const Duration(seconds: 1),
        (_) => _checkAutoTalqin(),
      );

      if (mounted) {
        setState(() {
          _statusMsg = _isId
              ? '🎙️ AI Aktif • Bacakan Ayat $_activeAyah langsung!'
              : '🎙️ Live AI active • Recite Ayah $_activeAyah clearly!';
        });
      }
    } catch (e) {
      await _stopVoiceDrill();
      if (mounted) {
        setState(() {
          _startingMic = false;
          _statusMsg = autoStart
              ? (_isId
                  ? 'Ketuk "Aktifkan AI Real-Time" di bawah untuk mulai baca langsung.'
                  : 'Tap "Enable Real-Time AI" below to start.')
              : 'Mic error: $e';
        });
      }
    }
  }

  void _triggerPracticeMistake(int wordIdx) {
    HapticFeedback.heavyImpact();
    unawaited(HafizCelebrationSound.instance.playWrongBeep());
    _ayahMistakeCount++;
    _aiWrongWords.add(wordIdx);
    if (AppState.instance.isKidsMode) {
      unawaited(AppState.instance.awardKidsProgress(heartDelta: -1));
    }
    _mistakeFlashTimer?.cancel();
    _mistakeFlashTimer = Timer(const Duration(milliseconds: 1100), () {
      if (mounted) setState(() => _mistakeFlashActive = false);
    });
    setState(() {
      _mistakeFlashActive = true;
      _talqinHintArabic = null;
      _statusMsg = _isId
          ? '🔴 Beep! Salah pada kata ke-${wordIdx + 1} (Skor -${GuidedAyahTestResult.penaltyPerMistakePercent}% → $_liveDrillScorePercent%) — ulangi.'
          : '🔴 Beep! Mistake on word ${wordIdx + 1} (Score -${GuidedAyahTestResult.penaltyPerMistakePercent}% → $_liveDrillScorePercent%) — try again.';
    });
  }

  void _onAsrTranscriptCheck() {
    if (!mounted ||
        !_listening ||
        _audio.isPlaying ||
        _audio.isBuffering ||
        _wasAudioSpeaking ||
        DateTime.now().isBefore(_micEchoMuteUntil)) {
      return;
    }
    final current = widget.controller.debugRecognizedText.value;
    if (current.isEmpty || current == _lastCheckedAsrText) return;
    final suffix = current.startsWith(_lastCheckedAsrText)
        ? current.substring(_lastCheckedAsrText.length).trim()
        : current.trim();
    if (suffix.length < 3) return;

    final now = DateTime.now();
    if (now.difference(_lastProgressAt).inMilliseconds < 1300) return;
    if (now.difference(_lastMismatchBeepAt).inMilliseconds < 1800) return;

    final words = _wordsFor(_surah, _activeAyah);
    if (words.isEmpty) return;
    int nextIdx = -1;
    for (int i = 0; i < words.length; i++) {
      if (!_aiMatchedWords.contains(i)) {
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
      _triggerPracticeMistake(nextIdx);
    }
  }

  void _onAsrTick() {
    if (!mounted || !_listening) return;
    final words = _wordsFor(_surah, _activeAyah);
    int newlyMatched = 0;
    int? newlyWrongIdx;
    for (int i = 0; i < words.length; i++) {
      final st = widget.controller.getWordStatus(_activeAyah, i, surah: _surah);
      if (st == 3) {
        if (_aiWrongWords.add(i)) {
          newlyWrongIdx = i;
        }
      } else if (st == 1 || st == 2 || st == 4) {
        _aiWrongWords.remove(i);
        if (_aiMatchedWords.add(i)) {
          newlyMatched++;
          _lastProgressAt = DateTime.now();
        }
      }
    }
    if (newlyWrongIdx != null) {
      _lastMismatchBeepAt = DateTime.now();
      _lastCheckedAsrText = widget.controller.debugRecognizedText.value;
      _triggerPracticeMistake(newlyWrongIdx);
    }
    if (newlyMatched > 0) {
      _lastCheckedAsrText = widget.controller.debugRecognizedText.value;
      _talqinHintArabic = null;
      if (AppState.instance.isKidsMode) {
        unawaited(AppState.instance.awardKidsProgress(xp: newlyMatched * 10));
      }
      final isAyahComplete =
          words.isNotEmpty && _aiMatchedWords.length >= words.length;
      if (isAyahComplete) {
        final ayahKey = '${_surah}_$_activeAyah';
        final firstTimeCelebrating = _celebratedAyahKey != ayahKey;
        if (firstTimeCelebrating) {
          _celebratedAyahKey = ayahKey;
          HapticFeedback.heavyImpact();
          unawaited(HafizCelebrationSound.instance.playAyahCompleteChime());
          if (AppState.instance.isKidsMode) {
            unawaited(
              AppState.instance.awardKidsProgress(
                xp: 40,
                coins: 8,
                streakDelta: 1,
              ),
            );
          }
          unawaited(
            _store.recordActivity(
              surah: _surah,
              startAyah: _startAyah,
              endAyah: _endAyah,
              stepMode: _mode,
              addStars: 1,
            ),
          );
          _celebrationDelayTimer?.cancel();
          _autoAdvanceTimer?.cancel();
          final int completedAyah = _activeAyah;
          final int? nextAyah =
              (_autoAdvance && _activeAyah < _endAyah) ? _activeAyah + 1 : null;
          // Give the user 1.6s to see the complete revealed ayah before
          // showing the Mumtaz celebration dialog.
          _celebrationDelayTimer =
              Timer(const Duration(milliseconds: 1600), () {
            if (!mounted || !_inDrill || _activeAyah != completedAyah) return;
            setState(() => _showAyahCelebration = true);
            if (nextAyah != null) {
              _autoAdvanceTimer?.cancel();
              _autoAdvanceTimer =
                  Timer(const Duration(milliseconds: 2400), () {
                if (!mounted || !_showAyahCelebration) return;
                setState(() => _showAyahCelebration = false);
                unawaited(_switchAyah(nextAyah));
              });
            }
          });
        }
        setState(() {
          _statusMsg = _isId
              ? '✅ MasyaAllah! Ayat $_activeAyah terbaca lengkap!'
              : '✅ Awesome! Ayah $_activeAyah completed!';
        });
      } else {
        HapticFeedback.lightImpact();
        unawaited(
          HafizCelebrationSound.instance.playWordPop(
            comboIndex: _aiMatchedWords.length - 1,
          ),
        );
        setState(() {});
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
        _lastProgressAt = DateTime.now();
      }
    });
    if (!next) {
      unawaited(_audio.stop());
    }
  }

  void _checkAutoTalqin() {
    if (!mounted || !_listening || !_autoTalqin) return;
    if (_audio.isPlaying || _audio.isBuffering) return;
    final words = _wordsFor(_surah, _activeAyah);
    if (words.isEmpty || _aiMatchedWords.length >= words.length) return;
    final now = DateTime.now();
    if (now.difference(_lastProgressAt).inMilliseconds < 4500) return;
    if (now.difference(_lastWhisperAt).inMilliseconds < 6500) return;

    int nextIdx = -1;
    for (int i = 0; i < words.length; i++) {
      if (!_aiMatchedWords.contains(i) && !_manualRevealedWords.contains(i)) {
        nextIdx = i;
        break;
      }
    }
    if (nextIdx < 0) return;
    _lastWhisperAt = now;
    final endIdx = math.min(words.length - 1, nextIdx + 1);
    setState(() {
      _manualRevealedWords.add(nextIdx);
      _talqinHintArabic = words.sublist(nextIdx, endIdx + 1).join(' ');
      _statusMsg = _isId ? '💡 Bisikan Talqin:' : '💡 Whisper hint:';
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

  Future<void> _stopVoiceDrill({bool disposeAudio = false}) async {
    _listening = false;
    _startingMic = false;
    _wasAudioSpeaking = false;
    _micEchoMuteUntil = DateTime.fromMillisecondsSinceEpoch(0);
    _liveMicLevel = 0.0;
    _stallTimer?.cancel();
    _stallTimer = null;
    if (_ctrlListenerAttached) {
      widget.controller.removeListener(_onAsrTick);
      _ctrlListenerAttached = false;
    }
    if (_asrTextListenerAttached) {
      widget.controller.debugRecognizedText.removeListener(_onAsrTranscriptCheck);
      _asrTextListenerAttached = false;
    }
    try {
      widget.controller.finalize();
    } catch (_) {}
    try {
      if (disposeAudio) {
        await _audioProc.dispose();
      } else {
        await _audioProc.stop();
      }
    } catch (_) {}
    if (mounted) setState(() {});
  }

  Future<void> _switchAyah(int targetAyah) async {
    final clamped = targetAyah.clamp(_startAyah, _endAyah);
    if (clamped == _activeAyah) return;
    HapticFeedback.selectionClick();
    _celebrationDelayTimer?.cancel();
    _autoAdvanceTimer?.cancel();
    final wasListening = _listening;
    await _audio.stop();
    if (!mounted) return;
    setState(() {
      _activeAyah = clamped;
      _manualRevealedWords.clear();
      _aiMatchedWords.clear();
      _aiWrongWords.clear();
      _ayahMistakeCount = 0;
      _mistakeFlashActive = false;
      _showAyahCelebration = false;
      _celebratedAyahKey = null;
      _talqinHintArabic = null;
      _lastProgressAt = DateTime.now();
      _lastCheckedAsrText = widget.controller.debugRecognizedText.value;
      _statusMsg = wasListening
          ? (_isId
              ? '🎙️ AI Aktif • Bacakan Ayat $clamped langsung!'
              : '🎙️ Live AI active • Recite Ayah $clamped clearly!')
          : null;
    });
    if (wasListening) {
      // Seamless ayah switch without stopping/restarting hardware mic!
      await _bindControllerToActiveAyah(fullSurahInit: false);
    } else {
      unawaited(_startVoiceDrill(autoStart: true));
    }
  }

  void _peekNextWord() {
    final words = _wordsFor(_surah, _activeAyah);
    for (int i = 0; i < words.length; i++) {
      if (!_aiMatchedWords.contains(i) && !_manualRevealedWords.contains(i)) {
        HapticFeedback.selectionClick();
        setState(() => _manualRevealedWords.add(i));
        unawaited(
          _audio.playWord(
            surah: _surah,
            ayah: _activeAyah,
            wordIndex: i,
            endWordIndex: i,
          ),
        );
        return;
      }
    }
  }

  Future<void> _goToStep3Exam() async {
    _celebrationDelayTimer?.cancel();
    _autoAdvanceTimer?.cancel();
    await _stopVoiceDrill();
    await _audio.stop();
    final prog = HafizProgramService.instance;
    if (prog.isEnrolled) {
      final m = prog.todayMission;
      if (m.surah == _surah &&
          m.startAyah <= _endAyah &&
          m.endAyah >= _startAyah) {
        await prog.setStepDone(tikrar: true);
      }
    }
    await _store.recordActivity(
      surah: _surah,
      startAyah: _startAyah,
      endAyah: _endAyah,
      stepMode: _mode,
      addStars: 3,
    );
    if (!mounted) return;
    await Navigator.of(context).pushReplacement<void, void>(
      MaterialPageRoute<void>(
        builder: (_) => HafizGuidedExamScreen(
          controller: widget.controller,
          surah: _surah,
          startAyah: _startAyah,
          endAyah: _endAyah,
        ),
      ),
    );
  }

  Future<void> _showPickUnitSheet({required bool isMurojaah}) async {
    final c = AppState.instance.colors;
    final isDark = AppState.instance.isDarkMode;
    final units = isMurojaah
        ? [
            ..._srs.unitsByStage(HafizTrackStage.sabqi),
            ..._srs.unitsByStage(HafizTrackStage.manzil),
          ]
        : _srs.unitsByStage(HafizTrackStage.sabaq);

    if (units.isEmpty) {
      _enterDrill(
        mode: isMurojaah ? 'murojaah' : 'ziyadah',
        surah: _surah,
        startAyah: _startAyah,
        endAyah: _endAyah,
      );
      return;
    }

    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: c.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 38,
                    height: 4,
                    decoration: BoxDecoration(
                      color: c.muted.withValues(alpha: 0.4),
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  isMurojaah
                      ? (_isId
                          ? 'Pilih Blok Murojaah'
                          : 'Select Murojaah Block')
                      : (_isId
                          ? 'Pilih Blok Ziyadah (Hafalan Baru)'
                          : 'Select Ziyadah Block'),
                  style: TextStyle(
                    color: c.text,
                    fontSize: 16,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 10),
                Flexible(
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: units.length + 1,
                    separatorBuilder: (_, __) => const SizedBox(height: 7),
                    itemBuilder: (_, i) {
                      if (i == 0) {
                        return ListTile(
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                            side: BorderSide(
                              color: const Color(0xFF10B981)
                                  .withValues(alpha: 0.4),
                            ),
                          ),
                          tileColor: const Color(0xFF10B981)
                              .withValues(alpha: isDark ? 0.14 : 0.08),
                          leading: const Icon(Icons.play_circle_fill_rounded,
                              color: Color(0xFF10B981)),
                          title: Text(
                            '${_surahName(_surah)} (${_isId ? "Ayat" : "Ayah"} $_startAyah–$_endAyah)',
                            style: TextStyle(
                                color: c.text, fontWeight: FontWeight.w800),
                          ),
                          subtitle: Text(
                            _isId ? 'Blok aktif saat ini' : 'Current active block',
                            style: TextStyle(color: c.muted, fontSize: 11.5),
                          ),
                          onTap: () {
                            Navigator.of(ctx).pop();
                            _enterDrill(
                              mode: isMurojaah ? 'murojaah' : 'ziyadah',
                              surah: _surah,
                              startAyah: _startAyah,
                              endAyah: _endAyah,
                            );
                          },
                        );
                      }
                      final u = units[i - 1];
                      return ListTile(
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                          side: BorderSide(
                            color: c.border.withValues(alpha: 0.25),
                          ),
                        ),
                        leading: CircleAvatar(
                          backgroundColor: (isMurojaah
                                  ? const Color(0xFF8B5CF6)
                                  : const Color(0xFF22C55E))
                              .withValues(alpha: 0.18),
                          child: Text(
                            '${u.effectiveStrength}%',
                            style: TextStyle(
                              color: isMurojaah
                                  ? const Color(0xFF7C3AED)
                                  : const Color(0xFF16A34A),
                              fontSize: 10.5,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ),
                        title: Text(
                          '${_surahName(u.surah)} (${u.startAyah}–${u.endAyah})',
                          style: TextStyle(
                              color: c.text, fontWeight: FontWeight.w800),
                        ),
                        subtitle: Text(
                          u.isDueToday
                              ? (_isId
                                  ? 'Jatuh tempo hari ini'
                                  : 'Due today')
                              : (_isId
                                  ? 'Mutqin ${u.effectiveStrength}%'
                                  : 'Mastery ${u.effectiveStrength}%'),
                          style: TextStyle(color: c.muted, fontSize: 11.5),
                        ),
                        trailing:
                            Icon(Icons.chevron_right_rounded, color: c.muted),
                        onTap: () {
                          Navigator.of(ctx).pop();
                          _enterDrill(
                            mode: isMurojaah ? 'murojaah' : 'ziyadah',
                            surah: u.surah,
                            startAyah: u.startAyah,
                            endAyah: u.endAyah,
                          );
                        },
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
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
                  child: _inDrill
                      ? (isKids
                          ? _buildKidsVoiceRevealDrill(c)
                          : _buildVoiceRevealDrill(c, isDark))
                      : _buildModeChooser(c, isDark, isKids: isKids),
                ),
              ),
            ),
            if (_showAyahCelebration)
              Positioned.fill(
                child: HafizAyahCelebrationOverlay(
                  ayahNumber: _activeAyah,
                  accuracyPercent: 100,
                  starsEarned: 1,
                  isId: _isId,
                  hasNextAyah: _activeAyah < _endAyah,
                  onContinue: () {
                    _autoAdvanceTimer?.cancel();
                    setState(() => _showAyahCelebration = false);
                    if (_activeAyah < _endAyah) {
                      unawaited(_switchAyah(_activeAyah + 1));
                    } else {
                      unawaited(_goToStep3Exam());
                    }
                  },
                  onDismiss: () {
                    _autoAdvanceTimer?.cancel();
                    setState(() => _showAyahCelebration = false);
                  },
                ),
              ),
          ],
        );

        return Scaffold(
          backgroundColor: isKids
              ? KidsToyboxTheme.skyMid
              : (isDark ? const Color(0xFF0A1419) : const Color(0xFFF3F8FC)),
          body: isKids ? KidsToyboxBackdrop(child: content) : content,
        );
      },
    );
  }

  // ── Phase A: Colorful Latihan Hafalan Hub (Ziyadah, Murojaah, 6 Metode & Statistik) ──
  Widget _buildModeChooser(ThemeColors c, bool isDark, {bool isKids = false}) {
    return AnimatedBuilder(
      animation: Listenable.merge([_srs, _store]),
      builder: (_, __) {
        final sabaqCount = _srs.unitsByStage(HafizTrackStage.sabaq).length;
        final murojaahCount =
            _srs.unitsByStage(HafizTrackStage.sabqi).length +
                _srs.unitsByStage(HafizTrackStage.manzil).length;
        final dueCount = _srs.dueTodayCount;

        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (isKids) ...[
                Align(
                  alignment: Alignment.centerRight,
                  child: KidsTopStatsRow(isId: _isId),
                ),
                const SizedBox(height: 8),
                KidsDashedCard(
                  key: const ValueKey('kids_practice_hub_hero'),
                  backgroundColor: const Color(0xFFEFF9FF),
                  borderColor: const Color(0xFF38BDF8),
                  outerBorderColor: const Color(0xFF7DD3FC),
                  padding: const EdgeInsets.all(14),
                  child: Row(
                    children: [
                      Kids3DCircleButton(
                        icon: Icons.chevron_left_rounded,
                        palette: KidsToyboxTheme.sky,
                        size: 38,
                        iconSize: 22,
                        onTap: () => Navigator.of(context).pop(),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _isId ? 'Latihan Hafalan ✨' : 'Practice Hub ✨',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: KidsToyboxTheme.inkDark,
                                fontSize: 18,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              _isId
                                  ? 'Pilih permainan hafalan seru bersama QoriBot!'
                                  : 'Pick a fun memorization game with QoriBot!',
                              style: const TextStyle(
                                color: KidsToyboxTheme.inkMuted,
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      const KidsMascot(
                        type: KidsMascotType.qoriBot,
                        mood: KidsMascotMood.happy,
                        size: 62,
                      ),
                    ],
                  ),
                ),
              ] else
              // ── 1. Colorful Hero Header + Custom Vector Al-Qur'an & Mosque Artwork ──
              Container(
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: isDark
                        ? const [Color(0xFF0F2636), Color(0xFF0A1721)]
                        : const [Color(0xFFE7F3FE), Color(0xFFF6FBFF)],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(
                    color: isDark
                        ? const Color(0xFF38BDF8).withValues(alpha: 0.18)
                        : const Color(0xFFBFDBFE).withValues(alpha: 0.55),
                  ),
                ),
                child: Stack(
                  children: [
                    Positioned(
                      right: -4,
                      bottom: -4,
                      child: IgnorePointer(
                        child: HafizPracticeHeroIllustration(isDark: isDark),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(14, 14, 152, 16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              _roundBackBtn(
                                isDark: isDark,
                                c: c,
                                onTap: () => Navigator.of(context).pop(),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  _isId ? 'Latihan Hafalan' : 'Practice Hub',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: isDark
                                        ? Colors.white
                                        : const Color(0xFF0F2942),
                                    fontSize: 19,
                                    fontWeight: FontWeight.w900,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          Text(
                            _isId
                                ? "Latih hafalan Al-Qur'an dengan metode terbaik bersama mi-qro"
                                : 'Master your Quran memorization with mi-qro smart drills',
                            style: TextStyle(
                              color: isDark
                                  ? Colors.white.withValues(alpha: 0.78)
                                  : const Color(0xFF334E68),
                              fontSize: 12.2,
                              fontWeight: FontWeight.w600,
                              height: 1.38,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),

              // ── 2. Warm Voice Prompt Banner (Tap for instant AI voice drill!) ──
              InkWell(
                borderRadius: BorderRadius.circular(20),
                onTap: () => _enterDrill(
                  mode: _store.lastStepMode == 'murojaah'
                      ? 'murojaah'
                      : 'ziyadah',
                  surah: _surah,
                  startAyah: _startAyah,
                  endAyah: _endAyah,
                ),
                child: Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: isDark
                          ? [
                              const Color(0xFF7C2D12).withValues(alpha: 0.34),
                              const Color(0xFF9A3412).withValues(alpha: 0.22),
                            ]
                          : const [Color(0xFFFFF4EC), Color(0xFFFFE9DB)],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: const Color(0xFFFB923C).withValues(alpha: 0.45),
                    ),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          color: isDark
                              ? const Color(0xFFF59E0B).withValues(alpha: 0.22)
                              : const Color(0xFFFDE6C4),
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: const Icon(
                          Icons.star_rounded,
                          color: Color(0xFFE58E0B),
                          size: 27,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _isId
                                  ? 'Ucapkan hafalanmu!'
                                  : 'Recite your memorization!',
                              style: TextStyle(
                                color: isDark
                                    ? const Color(0xFFFDBA74)
                                    : const Color(0xFF9A3412),
                                fontSize: 15,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              _isId
                                  ? 'Baca dengan suara, teks terbuka kata demi kata mengikuti AI'
                                  : 'Recite aloud — words reveal step-by-step via on-device AI',
                              style: TextStyle(
                                color: c.textSecondary,
                                fontSize: 11.9,
                                height: 1.35,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 6),
                      const Icon(Icons.mic_rounded,
                          color: Color(0xFFEA580C), size: 23),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 14),

              // ── 3. Ziyadah Vibrant Gradient Card ──
              _modeGradientCard(
                gradient: const [Color(0xFF65CC1B), Color(0xFF16B948)],
                icon: Icons.eco_rounded,
                iconBgColor: Colors.white,
                iconColor: const Color(0xFF15803D),
                title: 'Ziyadah',
                subtitle: _isId ? 'Latih hafalan baru' : 'Practice new blocks',
                badgeItems: [
                  (
                    Icons.calendar_today_rounded,
                    _isId
                        ? '${math.max(1, sabaqCount)} sedang dihafal'
                        : '${math.max(1, sabaqCount)} in progress',
                  ),
                  (
                    Icons.add_rounded,
                    _isId ? 'Mulai di sini' : 'Start here',
                  ),
                ],
                onTap: () => _showPickUnitSheet(isMurojaah: false),
              ),
              const SizedBox(height: 12),

              // ── 4. Murojaah Vibrant Gradient Card ──
              _modeGradientCard(
                gradient: const [Color(0xFFA78BFA), Color(0xFF7C3AED)],
                icon: Icons.history_rounded,
                iconBgColor: Colors.white,
                iconColor: const Color(0xFF6D28D9),
                title: 'Murojaah',
                subtitle:
                    _isId ? 'Latih hafalan lama' : 'Strengthen past blocks',
                badgeItems: [
                  (
                    Icons.schedule_rounded,
                    _isId
                        ? '$murojaahCount sudah hafal'
                        : '$murojaahCount memorized',
                  ),
                  (
                    Icons.event_note_rounded,
                    _isId
                        ? '$dueCount jatuh tempo'
                        : '$dueCount due today',
                  ),
                ],
                onTap: () => _showPickUnitSheet(isMurojaah: true),
              ),
              const SizedBox(height: 20),

              // ── 5. Section Divider: METODE LATIHAN LAINNYA ──
              Row(
                children: [
                  Expanded(
                    child: Divider(
                      color: c.border.withValues(alpha: 0.35),
                      thickness: 1,
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Text(
                      _isId
                          ? 'METODE LATIHAN LAINNYA'
                          : 'OTHER PRACTICE METHODS',
                      style: TextStyle(
                        color: c.textSecondary,
                        fontSize: 11.2,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 1.0,
                      ),
                    ),
                  ),
                  Expanded(
                    child: Divider(
                      color: c.border.withValues(alpha: 0.35),
                      thickness: 1,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),

              // ── 6. Colorful 2x3 Practice Method Pastel Grid ──
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      child: _colorfulMethodCard(
                        icon: Icons.edit_rounded,
                        title: 'Kitabah',
                        subtitle:
                            _isId ? 'Menulis hafalan' : 'Write from memory',
                        badgeText: _isId
                            ? 'Sangat direkomendasikan'
                            : 'Highly recommended',
                        lightGradient: const [
                          Color(0xFFF3E8FF),
                          Color(0xFFEDE9FE),
                        ],
                        accent: const Color(0xFF7C3AED),
                        isDark: isDark,
                        c: c,
                        onTap: () {
                          HapticFeedback.selectionClick();
                          unawaited(
                            KitabahCanvasScreen.show(
                              context,
                              controller: widget.controller,
                              initialSurah: _surah,
                              initialAyah: _startAyah,
                            ),
                          );
                        },
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _colorfulMethodCard(
                        icon: Icons.mic_rounded,
                        title: "Tasmi'",
                        subtitle: _isId ? 'Setoran suara' : 'Voice recitation',
                        lightGradient: const [
                          Color(0xFFDCFCE7),
                          Color(0xFFE6FAF0),
                        ],
                        accent: const Color(0xFF059669),
                        isDark: isDark,
                        c: c,
                        onTap: () {
                          HapticFeedback.selectionClick();
                          unawaited(
                            HafizGuidedExamScreen.show(
                              context,
                              controller: widget.controller,
                              surah: _surah,
                              startAyah: _startAyah,
                              endAyah: _endAyah,
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      child: _colorfulMethodCard(
                        icon: Icons.headphones_rounded,
                        title: 'Talqin',
                        subtitle: _isId ? 'Dengar dan ikuti' : 'Listen & follow',
                        lightGradient: const [
                          Color(0xFFDBEAFE),
                          Color(0xFFEFF6FF),
                        ],
                        accent: const Color(0xFF2563EB),
                        isDark: isDark,
                        c: c,
                        onTap: () {
                          HapticFeedback.selectionClick();
                          unawaited(
                            HafizGuidedListenScreen.show(
                              context,
                              controller: widget.controller,
                              surah: _surah,
                              startAyah: _startAyah,
                              endAyah: _endAyah,
                            ),
                          );
                        },
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _colorfulMethodCard(
                        icon: Icons.extension_rounded,
                        title: _isId ? 'Sambung Ayat' : 'Connect Ayah',
                        subtitle:
                            _isId ? 'Melanjutkan ayat' : 'Continue next ayah',
                        lightGradient: const [
                          Color(0xFFFFEDD5),
                          Color(0xFFFFF4E6),
                        ],
                        accent: const Color(0xFFEA580C),
                        isDark: isDark,
                        c: c,
                        onTap: () {
                          HapticFeedback.selectionClick();
                          unawaited(
                            HafizDrillRouteScreen.show(
                              context,
                              controller: widget.controller,
                              surah: _surah,
                              startAyah: _startAyah,
                              endAyah: _endAyah,
                              isRabtMode: true,
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      child: _colorfulMethodCard(
                        icon: Icons.psychology_rounded,
                        title: _isId ? 'Tebak Ayat' : 'Guess Ayah',
                        subtitle: _isId ? 'Uji ingatan' : 'Memory cloze drill',
                        lightGradient: const [
                          Color(0xFFFCE7F3),
                          Color(0xFFFDF2F8),
                        ],
                        accent: const Color(0xFFDB2777),
                        isDark: isDark,
                        c: c,
                        onTap: () {
                          HapticFeedback.selectionClick();
                          unawaited(
                            HafizDrillRouteScreen.show(
                              context,
                              controller: widget.controller,
                              surah: _surah,
                              startAyah: _startAyah,
                              endAyah: _endAyah,
                              isRabtMode: false,
                            ),
                          );
                        },
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _colorfulMethodCard(
                        icon: Icons.shuffle_rounded,
                        title: _isId ? 'Hafalan Acak' : 'Random Test',
                        subtitle: _isId ? 'Tes hafalan' : 'Randomized exam',
                        lightGradient: const [
                          Color(0xFFFEF3C7),
                          Color(0xFFFFFBEB),
                        ],
                        accent: const Color(0xFFD97706),
                        isDark: isDark,
                        c: c,
                        onTap: () {
                          HapticFeedback.selectionClick();
                          if (widget.onOpenRandomExam != null) {
                            final cb = widget.onOpenRandomExam!;
                            Navigator.of(context).pop();
                            WidgetsBinding.instance
                                .addPostFrameCallback((_) => cb());
                          } else {
                            unawaited(
                              HafizGuidedExamScreen.show(
                                context,
                                controller: widget.controller,
                                surah: _surah,
                                startAyah: _startAyah,
                                endAyah: _endAyah,
                              ),
                            );
                          }
                        },
                      ),
                    ),
                  ],
                ),
              ),
              if (widget.onOpenProDrills != null ||
                  widget.onOpenMoreHafalanTools != null) ...[
                const SizedBox(height: 10),
                IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (widget.onOpenProDrills != null)
                        Expanded(
                          child: _colorfulMethodCard(
                            icon: Icons.repeat_rounded,
                            title: _isId ? '8 Teknik Latihan' : '8 Smart Drills',
                            subtitle: _isId
                                ? 'Tikrar, Rabt & Drill AI'
                                : 'Tikrar, Rabt & AI drills',
                            lightGradient: const [
                              Color(0xFFE0F2FE),
                              Color(0xFFF0F9FF),
                            ],
                            accent: const Color(0xFF0284C7),
                            isDark: isDark,
                            c: c,
                            onTap: () {
                              HapticFeedback.selectionClick();
                              final cb = widget.onOpenProDrills!;
                              Navigator.of(context).pop();
                              WidgetsBinding.instance
                                  .addPostFrameCallback((_) => cb());
                            },
                          ),
                        ),
                      if (widget.onOpenProDrills != null &&
                          widget.onOpenMoreHafalanTools != null)
                        const SizedBox(width: 10),
                      if (widget.onOpenMoreHafalanTools != null)
                        Expanded(
                          child: _colorfulMethodCard(
                            icon: Icons.visibility_off_rounded,
                            title: _isId ? 'Blur & Alat Lain' : 'Blur & Tools',
                            subtitle: _isId
                                ? 'Mushaf Blur & Auto-Talqin'
                                : 'Blur Mushaf & Auto-Talqin',
                            lightGradient: const [
                              Color(0xFFCCFBF1),
                              Color(0xFFF0FDFA),
                            ],
                            accent: const Color(0xFF0D9488),
                            isDark: isDark,
                            c: c,
                            onTap: () {
                              HapticFeedback.selectionClick();
                              final cb = widget.onOpenMoreHafalanTools!;
                              Navigator.of(context).pop();
                              WidgetsBinding.instance
                                  .addPostFrameCallback((_) => cb());
                            },
                          ),
                        ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 14),

              // ── 7. Statistik Hafalan Card ──
              InkWell(
                borderRadius: BorderRadius.circular(20),
                onTap: () {
                  HapticFeedback.selectionClick();
                  unawaited(
                    HafizStatsDetailSheet.show(
                      context,
                      controller: widget.controller,
                      onOpenKhatamMap: widget.onOpenKhatamMap == null
                          ? null
                          : () {
                              final cb = widget.onOpenKhatamMap!;
                              Navigator.of(context).pop();
                              WidgetsBinding.instance
                                  .addPostFrameCallback((_) => cb());
                            },
                    ),
                  );
                },
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
                  decoration: BoxDecoration(
                    color: isDark ? const Color(0xFF102029) : Colors.white,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: const Color(0xFF10B981)
                          .withValues(alpha: isDark ? 0.28 : 0.22),
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black
                            .withValues(alpha: isDark ? 0.2 : 0.04),
                        blurRadius: 12,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          color: const Color(0xFF10B981)
                              .withValues(alpha: isDark ? 0.22 : 0.14),
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: const Icon(
                          Icons.bar_chart_rounded,
                          color: Color(0xFF16A34A),
                          size: 26,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _isId ? 'Statistik Hafalan' : 'Memorization Stats',
                              style: TextStyle(
                                color: c.text,
                                fontSize: 14.5,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              _isId
                                  ? 'Progress, capaian (${_store.totalStars} ⭐) dan riwayat latihan Anda'
                                  : 'Progress, rewards (${_store.totalStars} ⭐) & practice history',
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: c.muted,
                                fontSize: 11.4,
                                height: 1.3,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 11, vertical: 7),
                        decoration: BoxDecoration(
                          color: const Color(0xFF10B981)
                              .withValues(alpha: isDark ? 0.22 : 0.14),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              _isId ? 'Lihat Detail' : 'Details',
                              style: TextStyle(
                                color: isDark
                                    ? const Color(0xFF6EE7B7)
                                    : const Color(0xFF059669),
                                fontSize: 11.5,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(width: 2),
                            Icon(
                              Icons.chevron_right_rounded,
                              size: 16,
                              color: isDark
                                  ? const Color(0xFF6EE7B7)
                                  : const Color(0xFF059669),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 18),

              // ── 8. Compact "Terakhir Kamu Latih" Resume Card ──
              Text(
                _isId ? 'TERAKHIR KAMU LATIH' : 'RECENTLY PRACTICED',
                style: TextStyle(
                  color: c.muted,
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1.0,
                ),
              ),
              const SizedBox(height: 8),
              InkWell(
                borderRadius: BorderRadius.circular(18),
                onTap: () => _enterDrill(
                  mode: _store.lastStepMode == 'murojaah'
                      ? 'murojaah'
                      : 'ziyadah',
                  surah: _store.lastSurah,
                  startAyah: _store.lastStartAyah,
                  endAyah: _store.lastEndAyah,
                ),
                child: Container(
                  padding: const EdgeInsets.all(13),
                  decoration: BoxDecoration(
                    color: isDark ? const Color(0xFF112028) : Colors.white,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: c.border.withValues(alpha: 0.26)),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          color: const Color(0xFF22C55E).withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: const Icon(Icons.eco_rounded,
                            color: Color(0xFF16A34A), size: 21),
                      ),
                      const SizedBox(width: 11),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${_surahName(_store.lastSurah)} · ${_store.modeLabel(isId: _isId)}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: c.text,
                                fontSize: 13.8,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '${_isId ? "Ayat" : "Ayah"} ${_store.lastStartAyah}–${_store.lastEndAyah} · ${_store.lastUpdatedLabel(isId: _isId)}',
                              style: TextStyle(
                                color: c.muted,
                                fontSize: 11.4,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 6),
                        decoration: BoxDecoration(
                          color: const Color(0xFF10B981).withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.mic_rounded,
                                size: 15, color: Color(0xFF10B981)),
                            const SizedBox(width: 4),
                            Text(
                              _isId ? 'Lanjut' : 'Resume',
                              style: const TextStyle(
                                color: Color(0xFF10B981),
                                fontSize: 11.5,
                                fontWeight: FontWeight.w800,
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
        );
      },
    );
  }

  Widget _colorfulMethodCard({
    required IconData icon,
    required String title,
    required String subtitle,
    String? badgeText,
    required List<Color> lightGradient,
    required Color accent,
    required bool isDark,
    required ThemeColors c,
    required VoidCallback onTap,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(20),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 13, 10, 12),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: isDark
                ? [
                    accent.withValues(alpha: 0.22),
                    accent.withValues(alpha: 0.11),
                  ]
                : lightGradient,
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: accent.withValues(alpha: isDark ? 0.34 : 0.22),
          ),
          boxShadow: [
            BoxShadow(
              color: accent.withValues(alpha: isDark ? 0.14 : 0.08),
              blurRadius: 10,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, color: accent, size: 28),
                const SizedBox(width: 9),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: isDark ? Colors.white : const Color(0xFF1E293B),
                          fontSize: 13.8,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                      const SizedBox(height: 1),
                      Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: isDark
                              ? Colors.white.withValues(alpha: 0.72)
                              : const Color(0xFF475569),
                          fontSize: 11.1,
                          fontWeight: FontWeight.w600,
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
                    color: isDark
                        ? Colors.white.withValues(alpha: 0.14)
                        : Colors.white,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    Icons.chevron_right_rounded,
                    color: isDark ? Colors.white : accent,
                    size: 16,
                  ),
                ),
              ],
            ),
            if (badgeText != null) ...[
              const SizedBox(height: 9),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 3.5),
                decoration: BoxDecoration(
                  color: isDark
                      ? const Color(0xFF16A34A).withValues(alpha: 0.28)
                      : const Color(0xFFDCFCE7),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: const Color(0xFF22C55E).withValues(alpha: 0.45),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.star_rounded,
                      size: 12,
                      color: Color(0xFF16A34A),
                    ),
                    const SizedBox(width: 4),
                    Flexible(
                      child: Text(
                        badgeText,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: isDark
                              ? const Color(0xFF86EFAC)
                              : const Color(0xFF15803D),
                          fontSize: 9.8,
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
      ),
    );
  }

  Widget _modeGradientCard({
    required List<Color> gradient,
    required IconData icon,
    required Color iconBgColor,
    required Color iconColor,
    required String title,
    required String subtitle,
    required List<(IconData, String)> badgeItems,
    required VoidCallback onTap,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(22),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: gradient,
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          borderRadius: BorderRadius.circular(22),
          boxShadow: [
            BoxShadow(
              color: gradient.last.withValues(alpha: 0.28),
              blurRadius: 14,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: Row(
          children: [
            Container(
              width: 52,
              height: 52,
              decoration: BoxDecoration(
                color: iconBgColor,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Icon(icon, color: iconColor, size: 28),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 18.5,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  Text(
                    subtitle,
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.92),
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 5,
                    children: badgeItems.map((b) {
                      return Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 9, vertical: 4),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.94),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(b.$1, size: 11.5, color: iconColor),
                            const SizedBox(width: 4),
                            Text(
                              b.$2,
                              style: TextStyle(
                                color: iconColor,
                                fontSize: 10.8,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ],
                        ),
                      );
                    }).toList(),
                  ),
                ],
              ),
            ),
            Container(
              width: 34,
              height: 34,
              decoration: const BoxDecoration(
                color: Colors.white,
                shape: BoxShape.circle,
              ),
              child: Icon(Icons.chevron_right_rounded,
                  color: iconColor, size: 22),
            ),
          ],
        ),
      ),
    );
  }

  // ── Phase B (Kids Toybox Glossy): Voice-Reveal Puzzle Drill ──
  Widget _buildKidsVoiceRevealDrill(ThemeColors c) {
    final words = _wordsFor(_surah, _activeAyah);
    final totalInBlock = (_endAyah - _startAyah + 1).clamp(1, 286);
    final ayahPos = (_activeAyah - _startAyah) + 1;
    final matchedCount = _aiMatchedWords.length;
    final double wordProgress =
        words.isEmpty ? 0.0 : (matchedCount / words.length).clamp(0.0, 1.0);
    final KidsMascotMood botMood = _mistakeFlashActive
        ? KidsMascotMood.oops
        : (_listening ? KidsMascotMood.listening : KidsMascotMood.idle);
    int nextUnmatched = -1;
    for (int i = 0; i < words.length; i++) {
      if (!_aiMatchedWords.contains(i)) {
        nextUnmatched = i;
        break;
      }
    }

    return Column(
      key: const ValueKey('kids_practice_drill_view'),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
          child: Row(
            children: [
              Kids3DCircleButton(
                icon: Icons.chevron_left_rounded,
                palette: KidsToyboxTheme.sky,
                size: 40,
                iconSize: 24,
                onTap: () {
                  _celebrationDelayTimer?.cancel();
                  _autoAdvanceTimer?.cancel();
                  unawaited(_stopVoiceDrill());
                  if (widget.autoEnterDrill) {
                    Navigator.of(context).pop();
                  } else {
                    setState(() {
                      _showAyahCelebration = false;
                      _inDrill = false;
                    });
                  }
                },
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${_surahName(_surah)} • ${_mode == "murojaah" ? "Murojaah" : "Ziyadah"} ⭐',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: KidsToyboxTheme.inkDark,
                        fontSize: 15.5,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    Text(
                      '${_isId ? "Ayat" : "Ayah"} $_activeAyah ($ayahPos/$totalInBlock) • AI ${(wordProgress * 100).round()}%',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: KidsToyboxTheme.inkMuted,
                        fontSize: 11.4,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              Kids3DButton(
                key: const ValueKey('kids_practice_talqin_btn'),
                palette: _autoTalqin
                    ? KidsToyboxTheme.purple
                    : KidsToyboxTheme.white,
                borderRadius: 999,
                depth: 2.5,
                padding:
                    const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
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
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 2, 12, 6),
          child: Align(
            alignment: Alignment.centerRight,
            child: KidsTopStatsRow(isId: _isId),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
          child: Wrap(
            spacing: 6,
            runSpacing: 6,
            alignment: WrapAlignment.center,
            children: [
              _kidsMaskBtn(0, _isId ? 'Tutup Semua' : 'Hide All'),
              _kidsMaskBtn(1, _isId ? 'Awalan 1 Kata' : '1st Word'),
              _kidsMaskBtn(2, _isId ? 'Tampil Penuh' : 'Full Text'),
            ],
          ),
        ),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Container(
              width: double.infinity,
              decoration: BoxDecoration(
                color: _mistakeFlashActive
                    ? const Color(0xFFFEF2F2)
                    : Colors.white.withValues(alpha: 0.96),
                borderRadius: BorderRadius.circular(24),
                border: Border.all(
                  color: _mistakeFlashActive
                      ? const Color(0xFFEF4444)
                      : const Color(0xFF2DD4BF),
                  width: 2.4,
                ),
              ),
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(14, 14, 14, 16),
                child: Column(
                  children: [
                    Row(
                      children: [
                        KidsMascot(
                          type: KidsMascotType.qoriBot,
                          mood: botMood,
                          size: 48,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            '${_isId ? "AYAT" : "AYAH"} $_activeAyah',
                            style: TextStyle(
                              color: _mistakeFlashActive
                                  ? const Color(0xFFDC2626)
                                  : KidsToyboxTheme.inkDark,
                              fontSize: 13,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ),
                        Container(
                          key: const ValueKey('practice_live_score_pill'),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 9, vertical: 3),
                          decoration: BoxDecoration(
                            color: _mistakeFlashActive ||
                                    _liveDrillScorePercent < 70
                                ? const Color(0xFFFEE2E2)
                                : const Color(0xFFDCFCE7),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            _mistakeFlashActive
                                ? '${_isId ? "Skor" : "Score"} $_liveDrillScorePercent% (-${GuidedAyahTestResult.penaltyPerMistakePercent}%)'
                                : '${_isId ? "Skor" : "Score"} $_liveDrillScorePercent%',
                            style: TextStyle(
                              color: _mistakeFlashActive ||
                                      _liveDrillScorePercent < 70
                                  ? const Color(0xFFDC2626)
                                  : const Color(0xFF15803D),
                              fontSize: 11,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Directionality(
                      textDirection: TextDirection.rtl,
                      child: Wrap(
                        alignment: WrapAlignment.center,
                        spacing: 8,
                        runSpacing: 9,
                        children: List.generate(words.length, (i) {
                          final matched = _aiMatchedWords.contains(i);
                          final wrong = _aiWrongWords.contains(i);
                          final revealed = _maskLevel == 2 ||
                              (_maskLevel == 1 && i == 0) ||
                              matched ||
                              wrong ||
                              _manualRevealedWords.contains(i);
                          return KidsPuzzleWordTile(
                            index: i,
                            revealedArabic: revealed ? words[i] : null,
                            isCurrent: i == nextUnmatched,
                            isWrong: wrong,
                            onTap: () {
                              HapticFeedback.selectionClick();
                              setState(() => _manualRevealedWords.add(i));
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
                    const SizedBox(height: 12),
                    KidsStarProgressBar(progress: wordProgress, height: 8),
                    if (_statusMsg != null || _talqinHintArabic != null) ...[
                      const SizedBox(height: 10),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 8),
                        decoration: BoxDecoration(
                          color: _mistakeFlashActive
                              ? const Color(0xFFFEE2E2)
                              : const Color(0xFFE0F2FE),
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Text(
                          _statusMsg ?? '💡 $_talqinHintArabic',
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: KidsToyboxTheme.inkDark,
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
          child: Row(
            children: [
              Expanded(
                child: Kids3DButton(
                  palette: KidsToyboxTheme.white,
                  borderRadius: 15,
                  depth: 3,
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  onTap: _peekNextWord,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Icon(Icons.visibility_outlined,
                          size: 17, color: KidsToyboxTheme.inkDark),
                      const SizedBox(width: 5),
                      Flexible(
                        child: Text(
                          _isId ? 'Intip 1 Kata' : 'Hint 1 Word',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: KidsToyboxTheme.inkDark,
                            fontSize: 12,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Kids3DButton(
                  palette: KidsToyboxTheme.blue,
                  borderRadius: 15,
                  depth: 3,
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  onTap: () {
                    HapticFeedback.selectionClick();
                    unawaited(
                      _audio.play(
                          surah: _surah, ayah: _activeAyah, continuous: false),
                    );
                  },
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Icon(Icons.volume_up_rounded,
                          size: 17, color: Colors.white),
                      const SizedBox(width: 5),
                      Flexible(
                        child: Text(
                          _isId ? 'Dengar Qari' : 'Play Qari',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 12,
                            fontWeight: FontWeight.w900,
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
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
          child: Row(
            children: [
              Kids3DCircleButton(
                icon: Icons.chevron_left_rounded,
                palette: KidsToyboxTheme.orange,
                size: 44,
                iconSize: 24,
                onTap: _activeAyah > _startAyah
                    ? () => unawaited(_switchAyah(_activeAyah - 1))
                    : null,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Kids3DButton(
                  palette: _listening
                      ? KidsToyboxTheme.green
                      : KidsToyboxTheme.teal,
                  borderRadius: 18,
                  depth: 4,
                  showSparkle: true,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 13),
                  onTap: _startingMic ? null : _toggleVoiceDrill,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        _listening
                            ? Icons.graphic_eq_rounded
                            : Icons.mic_rounded,
                        color: Colors.white,
                        size: 20,
                      ),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          _startingMic
                              ? (_isId ? 'Menyiapkan AI...' : 'Starting AI...')
                              : _listening
                                  ? (_isId
                                      ? 'AI Aktif • Baca Langsung (Jeda)'
                                      : 'Live AI • Recite Now (Pause)')
                                  : (_isId
                                      ? 'Aktifkan AI Real-Time'
                                      : 'Enable Real-Time AI'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w900,
                            fontSize: 13.2,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 8),
              _activeAyah < _endAyah
                  ? Kids3DCircleButton(
                      icon: Icons.chevron_right_rounded,
                      palette: KidsToyboxTheme.blue,
                      size: 44,
                      iconSize: 24,
                      onTap: () => unawaited(_switchAyah(_activeAyah + 1)),
                    )
                  : Kids3DButton(
                      palette: KidsToyboxTheme.sky,
                      borderRadius: 16,
                      depth: 4,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 13),
                      onTap: _goToStep3Exam,
                      child: Text(
                        _isId ? 'Uji →' : 'Test →',
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _kidsMaskBtn(int level, String label) {
    final active = _maskLevel == level;
    return Kids3DButton(
      palette: active ? KidsToyboxTheme.teal : KidsToyboxTheme.white,
      borderRadius: 999,
      depth: 2.5,
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
      onTap: () {
        HapticFeedback.selectionClick();
        setState(() => _maskLevel = level);
      },
      child: Text(
        label,
        style: TextStyle(
          color: active ? Colors.white : KidsToyboxTheme.inkDark,
          fontSize: 11.2,
          fontWeight: FontWeight.w900,
        ),
      ),
    );
  }

  // ── Phase B: Progressive Voice-Reveal Practice Drill ──
  Widget _buildVoiceRevealDrill(ThemeColors c, bool isDark) {
    final words = _wordsFor(_surah, _activeAyah);
    final totalInBlock = (_endAyah - _startAyah + 1).clamp(1, 286);
    final ayahPos = (_activeAyah - _startAyah) + 1;
    final matchedCount = _aiMatchedWords.length;
    final accent = _mode == 'murojaah'
        ? const Color(0xFF7C3AED)
        : const Color(0xFF10B981);

    return Column(
      children: [
        // Top Header
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
          child: Row(
            children: [
              _roundBackBtn(
                isDark: isDark,
                c: c,
                onTap: () {
                  _celebrationDelayTimer?.cancel();
                  _autoAdvanceTimer?.cancel();
                  unawaited(_stopVoiceDrill());
                  if (widget.autoEnterDrill) {
                    Navigator.of(context).pop();
                  } else {
                    setState(() {
                      _showAyahCelebration = false;
                      _inDrill = false;
                    });
                  }
                },
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${_surahName(_surah)} · ${_mode == "murojaah" ? "Murojaah" : "Ziyadah"}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: c.text,
                        fontSize: 15.5,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    Text(
                      '${_isId ? "Ayat" : "Ayah"} $_activeAyah ($ayahPos/$totalInBlock) · AI ${words.isEmpty ? 0 : ((matchedCount / words.length) * 100).round()}%',
                      style: TextStyle(
                        color: c.muted,
                        fontSize: 11.4,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              // Sound Effect Toggle (Quiet Mosque Mode)
              ValueListenableBuilder<bool>(
                valueListenable: HafizCelebrationSound.instance.sfxEnabledNotifier,
                builder: (_, sfxOn, __) {
                  return InkWell(
                    borderRadius: BorderRadius.circular(14),
                    onTap: () {
                      HapticFeedback.selectionClick();
                      unawaited(HafizCelebrationSound.instance.toggleSfx());
                    },
                    child: Container(
                      padding: const EdgeInsets.all(7),
                      decoration: BoxDecoration(
                        color: sfxOn
                            ? const Color(0xFFF59E0B).withValues(alpha: 0.16)
                            : (isDark
                                ? Colors.white.withValues(alpha: 0.06)
                                : Colors.white),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: sfxOn
                              ? const Color(0xFFF59E0B).withValues(alpha: 0.6)
                              : c.border.withValues(alpha: 0.35),
                        ),
                      ),
                      child: Icon(
                        sfxOn
                            ? Icons.volume_up_rounded
                            : Icons.volume_off_rounded,
                        size: 16,
                        color: sfxOn ? const Color(0xFFD97706) : c.muted,
                      ),
                    ),
                  );
                },
              ),
              const SizedBox(width: 6),
              // Auto-Talqin Toggle Chip (OFF by default)
              InkWell(
                key: const ValueKey('pro_practice_talqin_btn'),
                borderRadius: BorderRadius.circular(14),
                onTap: _toggleAutoTalqin,
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
                  decoration: BoxDecoration(
                    color: _autoTalqin
                        ? accent.withValues(alpha: 0.16)
                        : (isDark
                            ? Colors.white.withValues(alpha: 0.06)
                            : Colors.white),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: _autoTalqin
                          ? accent
                          : c.border.withValues(alpha: 0.35),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.record_voice_over_rounded,
                          size: 14, color: _autoTalqin ? accent : c.muted),
                      const SizedBox(width: 4),
                      Text(
                        'Talqin',
                        style: TextStyle(
                          color: _autoTalqin ? accent : c.muted,
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),

        // Mask Mode Pills
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 2, 14, 10),
          child: Row(
            children: [
              _maskChip(0, _isId ? 'Tutup Semua' : 'Hide All', accent, c, isDark),
              const SizedBox(width: 6),
              _maskChip(1, _isId ? 'Awalan 1 Kata' : '1st Word', accent, c, isDark),
              const SizedBox(width: 6),
              _maskChip(2, _isId ? 'Tampil Penuh' : 'Full Text', accent, c, isDark),
            ],
          ),
        ),

        // Ayah Word Reveal Card
        Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Container(
              width: double.infinity,
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF102029) : Colors.white,
                borderRadius: BorderRadius.circular(24),
                border: Border.all(
                  color: _listening
                      ? accent.withValues(alpha: 0.65)
                      : c.border.withValues(alpha: 0.25),
                  width: _listening ? 1.6 : 1.0,
                ),
              ),
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 18, 16, 20),
                child: Column(
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          '${_isId ? "AYAT" : "AYAH"} $_activeAyah',
                          style: TextStyle(
                            color: _mistakeFlashActive
                                ? const Color(0xFFEF4444)
                                : c.muted,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 1.0,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          key: const ValueKey('practice_live_score_pill'),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 2.5),
                          decoration: BoxDecoration(
                            color: (_mistakeFlashActive ||
                                        _liveDrillScorePercent < 70
                                    ? const Color(0xFFEF4444)
                                    : (_liveDrillScorePercent < 90
                                        ? const Color(0xFFF59E0B)
                                        : const Color(0xFF10B981)))
                                .withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(
                              color: (_mistakeFlashActive ||
                                          _liveDrillScorePercent < 70
                                      ? const Color(0xFFEF4444)
                                      : (_liveDrillScorePercent < 90
                                          ? const Color(0xFFF59E0B)
                                          : const Color(0xFF10B981)))
                                  .withValues(alpha: 0.45),
                            ),
                          ),
                          child: Text(
                            _mistakeFlashActive
                                ? '${_isId ? "Skor" : "Score"} $_liveDrillScorePercent% (-${GuidedAyahTestResult.penaltyPerMistakePercent}%)'
                                : '${_isId ? "Skor" : "Score"} $_liveDrillScorePercent%',
                            style: TextStyle(
                              color: _mistakeFlashActive ||
                                      _liveDrillScorePercent < 70
                                  ? const Color(0xFFDC2626)
                                  : (_liveDrillScorePercent < 90
                                      ? const Color(0xFFB45309)
                                      : const Color(0xFF059669)),
                              fontSize: 10.8,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    Directionality(
                      textDirection: TextDirection.rtl,
                      child: Wrap(
                        alignment: WrapAlignment.center,
                        spacing: 8,
                        runSpacing: 10,
                        children: List.generate(words.length, (i) {
                          final matched = _aiMatchedWords.contains(i);
                          final wrong = _aiWrongWords.contains(i);
                          final revealed = _maskLevel == 2 ||
                              (_maskLevel == 1 && i == 0) ||
                              matched ||
                              wrong ||
                              _manualRevealedWords.contains(i);
                          return HafizWordBounceChip(
                            matched: matched && !wrong,
                            child: GestureDetector(
                              onTap: () {
                                HapticFeedback.selectionClick();
                                setState(() => _manualRevealedWords.add(i));
                                unawaited(
                                  _audio.playWord(
                                    surah: _surah,
                                    ayah: _activeAyah,
                                    wordIndex: i,
                                    endWordIndex: i,
                                  ),
                                );
                              },
                              child: AnimatedContainer(
                                duration: const Duration(milliseconds: 180),
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 10, vertical: 5),
                                decoration: BoxDecoration(
                                  color: wrong
                                      ? const Color(0xFFEF4444)
                                          .withValues(alpha: isDark ? 0.28 : 0.16)
                                      : matched
                                          ? const Color(0xFF10B981).withValues(
                                              alpha: isDark ? 0.28 : 0.16)
                                          : revealed
                                              ? (isDark
                                                  ? Colors.white
                                                      .withValues(alpha: 0.06)
                                                  : const Color(0xFFF8FAFC))
                                              : (isDark
                                                  ? Colors.white
                                                      .withValues(alpha: 0.09)
                                                  : const Color(0xFFE2E8F0)),
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(
                                    color: wrong
                                        ? const Color(0xFFEF4444)
                                        : matched
                                            ? const Color(0xFF10B981)
                                            : Colors.transparent,
                                    width: wrong ? 1.6 : 1.0,
                                  ),
                                ),
                                child: Text(
                                  revealed ? words[i] : '••••',
                                  style: TextStyle(
                                    fontFamily: revealed
                                        ? QuranTypography.quranWordsFont
                                        : null,
                                    fontFamilyFallback: const [
                                      'AmiriQuran',
                                      'Amiri',
                                    ],
                                    color: revealed
                                        ? (wrong
                                            ? (isDark
                                                ? const Color(0xFFFCA5A5)
                                                : const Color(0xFFB91C1C))
                                            : matched
                                                ? (isDark
                                                    ? const Color(0xFF6EE7B7)
                                                    : const Color(0xFF065F46))
                                                : c.text)
                                        : c.muted.withValues(alpha: 0.55),
                                    fontSize: revealed ? 29 : 19,
                                    height: revealed ? 1.8 : 1.4,
                                  ),
                                ),
                              ),
                            ),
                          );
                        }),
                      ),
                    ),
                    if (_statusMsg != null || _talqinHintArabic != null) ...[
                      const SizedBox(height: 16),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 8),
                        decoration: BoxDecoration(
                          color: accent.withValues(alpha: isDark ? 0.18 : 0.10),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: _talqinHintArabic != null
                            ? Wrap(
                                alignment: WrapAlignment.center,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                spacing: 8,
                                runSpacing: 4,
                                children: [
                                  Text(
                                    _statusMsg ?? '💡 Bisikan Talqin:',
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
                                        fontFamily:
                                            QuranTypography.quranWordsFont,
                                        fontFamilyFallback: const [
                                          'AmiriQuran',
                                          'Amiri',
                                        ],
                                        color: isDark
                                            ? const Color(0xFF6EE7B7)
                                            : const Color(0xFF065F46),
                                        fontSize: 22,
                                        height: 1.5,
                                      ),
                                    ),
                                  ),
                                ],
                              )
                            : Text(
                                _statusMsg!,
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  color: c.text,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                      ),
                    ],
                    if (_listening) ...[
                      const SizedBox(height: 12),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(6),
                        child: LinearProgressIndicator(
                          value: _liveMicLevel.clamp(0.06, 1.0),
                          minHeight: 5,
                          backgroundColor: c.border.withValues(alpha: 0.22),
                          valueColor: AlwaysStoppedAnimation<Color>(accent),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),

        // Quick Assist & Ayah Nav Bar
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 6),
          child: Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: c.text,
                    side: BorderSide(color: c.border.withValues(alpha: 0.35)),
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14)),
                  ),
                  onPressed: _peekNextWord,
                  icon: const Icon(Icons.visibility_outlined, size: 17),
                  label: Text(
                    _isId ? 'Intip 1 Kata' : 'Hint 1 Word',
                    style: const TextStyle(
                        fontSize: 12, fontWeight: FontWeight.w700),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: c.text,
                    side: BorderSide(color: c.border.withValues(alpha: 0.35)),
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14)),
                  ),
                  onPressed: () {
                    HapticFeedback.selectionClick();
                    unawaited(
                      _audio.play(
                        surah: _surah,
                        ayah: _activeAyah,
                        continuous: false,
                      ),
                    );
                  },
                  icon: const Icon(Icons.volume_up_rounded, size: 17),
                  label: Text(
                    _isId ? 'Dengar Qari' : 'Play Qari',
                    style: const TextStyle(
                        fontSize: 12, fontWeight: FontWeight.w700),
                  ),
                ),
              ),
            ],
          ),
        ),

        // Bottom Controls: Prev | Live AI Pill | Next or Exam
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 4, 14, 14),
          child: Row(
            children: [
              IconButton.filledTonal(
                onPressed: _activeAyah > _startAyah
                    ? () => unawaited(_switchAyah(_activeAyah - 1))
                    : null,
                icon: const Icon(Icons.chevron_left_rounded),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor:
                        _listening ? const Color(0xFF059669) : accent,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                  ),
                  onPressed: _startingMic ? null : _toggleVoiceDrill,
                  icon: Icon(
                    _listening ? Icons.graphic_eq_rounded : Icons.mic_rounded,
                    size: 21,
                  ),
                  label: Text(
                    _startingMic
                        ? (_isId ? 'Menyiapkan AI...' : 'Starting AI...')
                        : _listening
                            ? (_isId
                                ? 'AI Aktif • Baca Langsung (Jeda)'
                                : 'Live AI • Recite Now (Pause)')
                            : (_isId
                                ? 'Aktifkan AI Real-Time'
                                : 'Enable Real-Time AI'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        fontWeight: FontWeight.w800, fontSize: 13.5),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              _activeAyah < _endAyah
                  ? IconButton.filledTonal(
                      onPressed: () => unawaited(_switchAyah(_activeAyah + 1)),
                      icon: const Icon(Icons.chevron_right_rounded),
                    )
                  : FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFF0EA5E9),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(
                            horizontal: 14, vertical: 14),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16)),
                      ),
                      onPressed: _goToStep3Exam,
                      child: Text(
                        _isId ? 'Uji →' : 'Test →',
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                    ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _maskChip(
    int level,
    String label,
    Color accent,
    ThemeColors c,
    bool isDark,
  ) {
    final active = _maskLevel == level;
    return Expanded(
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () {
          HapticFeedback.selectionClick();
          setState(() => _maskLevel = level);
        },
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 7),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: active
                ? accent
                : (isDark
                    ? Colors.white.withValues(alpha: 0.06)
                    : Colors.white),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: active ? accent : c.border.withValues(alpha: 0.3),
            ),
          ),
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: active ? Colors.white : c.textSecondary,
              fontSize: 11.2,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
      ),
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
          border: Border.all(color: c.border.withValues(alpha: 0.3)),
        ),
        child: Icon(Icons.chevron_left_rounded, color: c.text, size: 22),
      ),
    );
  }
}
