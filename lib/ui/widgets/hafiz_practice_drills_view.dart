import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../audio/hafiz_celebration_sound.dart';
import '../../audio/quran_audio_service.dart';
import '../../core/app_audio_processor.dart';
import '../../core/app_state.dart';
import '../../core/hafiz_program_service.dart';
import '../../core/hafiz_srs_service.dart';
import '../../core/highlighting_controller.dart';
import '../../core/prayer_ring_remote_service.dart';
import 'hafiz_celebration_widgets.dart';
import 'hafiz_kids_ui.dart';

/// Colorful Active-Recall Practice Tools:
/// 1. **Tebak Ayat / Isi Kata Rumpang** (`isRabtMode: false`) — hides words in the
///    active block and tests active recall via 4 Arabic word choices.
/// 2. **Sambung Ayat / Rabt Awal–Akhir** (`isRabtMode: true`) — trains transitioning
///    from the closing words of Ayah N to Ayah N+1, featuring:
///    - **🎙️ Mode Suara AI (Default)**: Hands-free real-time Sherpa-ONNX Arabic voice
///      recognition (`HighlightingController`) + word bounce sparkles + Auto-Talqin whisper
///      + Auto-Advance to the next ayah transition!
///    - **🔘 Mode Pilihan Ganda**: Tap-based 4-choice fallback for quiet environments.
class HafizPracticeDrillsView extends StatefulWidget {
  final HighlightingController controller;
  final int surah;
  final int startAyah;
  final int endAyah;
  final bool isRabtMode; // false = Tebak Ayat (Cloze), true = Sambung Ayat (Rabt)
  final bool forceDark;
  final VoidCallback? onDrillCompleted;

  const HafizPracticeDrillsView({
    super.key,
    required this.controller,
    required this.surah,
    required this.startAyah,
    required this.endAyah,
    required this.isRabtMode,
    this.forceDark = false,
    this.onDrillCompleted,
  });

  @override
  State<HafizPracticeDrillsView> createState() =>
      _HafizPracticeDrillsViewState();
}

class _ClozeStep {
  final int ayah;
  final List<String> words;
  final Set<int> hiddenIndices;
  final int targetHiddenIndex;
  final List<String> choices;

  const _ClozeStep({
    required this.ayah,
    required this.words,
    required this.hiddenIndices,
    required this.targetHiddenIndex,
    required this.choices,
  });
}

class _RabtStep {
  final int promptAyah;
  final int nextAyah;
  final String promptEnding;
  final String correctOpening;
  final List<String> nextWords;
  final List<String> choices;

  const _RabtStep({
    required this.promptAyah,
    required this.nextAyah,
    required this.promptEnding,
    required this.correctOpening,
    required this.nextWords,
    required this.choices,
  });
}

class _HafizPracticeDrillsViewState extends State<HafizPracticeDrillsView> {
  final QuranAudioService _audio = QuranAudioService.instance;
  final math.Random _rng = math.Random();

  // Cloze (Tebak Ayat) state
  int _clozeLevel = 1; // 0=35%, 1=55%, 2=Awa'il & Awakhir
  List<_ClozeStep> _clozeSteps = [];
  int _clozeIndex = 0;
  String? _selectedClozeChoice;
  bool? _clozeWasCorrect;
  int _clozeCorrectCount = 0;
  bool _clozeFinished = false;

  // Rabt (Sambung Ayat) state
  List<_RabtStep> _rabtSteps = [];
  int _rabtIndex = 0;
  String? _selectedRabtChoice;
  bool? _rabtWasCorrect;
  int _rabtCorrectCount = 0;
  final List<int> _weakRabtAyahs = [];
  bool _rabtFinished = false;

  // Rabt AI Voice Continuation state
  bool _rabtVoiceMode = true; // Default ON: AI Voice Sambung Ayat
  bool _rabtFullAyahTarget = false; // false = 3 kata awal, true = 1 ayat penuh
  // Default OFF: Auto-Talqin only activates when user presses the Talqin button
  bool _autoTalqin = false;
  bool _autoPancingQari = false;
  final Set<int> _voiceMatchedWords = <int>{};
  final Set<int> _voiceHintedWords = <int>{};
  final Set<int> _voiceWrongWords = <int>{};
  bool _voiceStepUsedHint = false;
  bool _voiceStepCompleted = false;

  // Real-time Mushaf Sherpa-ONNX ASR pipeline (AppAudioProcessor 480ms Float32)
  final AppAudioProcessor _audioProc = AppAudioProcessor();
  bool _listening = false;
  bool _startingMic = false;
  bool _ctrlListenerAttached = false;
  double _liveMicLevel = 0.0;
  String? _voiceStatusMsg;
  String? _talqinHintArabic;
  Timer? _stallTimer;
  Timer? _autoNextTimer;
  bool _wasAudioSpeaking = false;
  DateTime _micEchoMuteUntil = DateTime.fromMillisecondsSinceEpoch(0);
  DateTime _lastProgressAt = DateTime.now();
  DateTime _lastWhisperAt = DateTime.fromMillisecondsSinceEpoch(0);

  bool get _isId => AppState.instance.isIndonesian;
  bool get _dark => widget.forceDark || AppState.instance.isDarkMode;

  @override
  void initState() {
    super.initState();
    unawaited(HafizCelebrationSound.instance.ensureLoaded());
    _rebuildDrills();
    if (widget.isRabtMode && _rabtVoiceMode) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && widget.isRabtMode && _rabtVoiceMode && _rabtSteps.isNotEmpty) {
          unawaited(_startVoiceRabt(autoStart: true));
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
      'hafiz_drills',
      onAction: _handleRingAction,
    );
  }

  void _handleRingAction(PrayerRingAction action, RingSignalEvent event) {
    if (!mounted) return;
    final app = AppState.instance;
    switch (action) {
      case PrayerRingAction.nextAyah:
      case PrayerRingAction.nextRakaat:
        if (widget.isRabtMode) {
          if (_rabtSteps.isNotEmpty && !_rabtFinished) {
            unawaited(_advanceRabtStep());
          }
        } else {
          if (_clozeSteps.isNotEmpty && !_clozeFinished) {
            _nextClozeStep();
          }
        }
        break;
      case PrayerRingAction.prevAyah:
        if (widget.isRabtMode) {
          if (_rabtIndex > 0) {
            HapticFeedback.selectionClick();
            setState(() {
              _rabtIndex--;
              _selectedRabtChoice = null;
              _rabtWasCorrect = null;
              _voiceMatchedWords.clear();
              _voiceHintedWords.clear();
              _voiceWrongWords.clear();
              _talqinHintArabic = null;
              _voiceStepUsedHint = false;
              _voiceStepCompleted = false;
            });
          }
        } else if (_clozeIndex > 0) {
          HapticFeedback.selectionClick();
          setState(() {
            _clozeIndex--;
            _selectedClozeChoice = null;
            _clozeWasCorrect = null;
          });
        }
        break;
      case PrayerRingAction.toggleMic:
        if (widget.isRabtMode && !_startingMic) {
          unawaited(_toggleVoiceRabt());
        }
        break;
      case PrayerRingAction.toggleTalqin:
        _toggleAutoTalqin();
        break;
      case PrayerRingAction.toggleSambungAyat:
        if (widget.isRabtMode) {
          HapticFeedback.selectionClick();
          final nextVoice = !_rabtVoiceMode;
          setState(() => _rabtVoiceMode = nextVoice);
          if (nextVoice) {
            unawaited(_startVoiceRabt(autoStart: false));
          } else {
            unawaited(_stopVoiceRabt());
          }
        }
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
          final int targetAyah = widget.isRabtMode && _rabtIndex < _rabtSteps.length
              ? _rabtSteps[_rabtIndex].promptAyah
              : (!widget.isRabtMode && _clozeIndex < _clozeSteps.length
                  ? _clozeSteps[_clozeIndex].ayah
                  : widget.startAyah);
          unawaited(_audio.play(
            surah: widget.surah,
            ayah: targetAyah,
            continuous: false,
          ));
        }
        break;
      case PrayerRingAction.none:
        break;
    }
  }

  @override
  void didUpdateWidget(covariant HafizPracticeDrillsView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.surah != widget.surah ||
        oldWidget.startAyah != widget.startAyah ||
        oldWidget.endAyah != widget.endAyah ||
        oldWidget.isRabtMode != widget.isRabtMode) {
      unawaited(_stopVoiceRabt());
      _rebuildDrills();
      if (widget.isRabtMode && _rabtVoiceMode) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && widget.isRabtMode && _rabtVoiceMode && _rabtSteps.isNotEmpty) {
            unawaited(_startVoiceRabt(autoStart: true));
          }
        });
      }
    }
  }

  @override
  void dispose() {
    unawaited(
      PrayerRingRemoteService.instance.unregisterConsumer('hafiz_drills'),
    );
    _autoNextTimer?.cancel();
    _stallTimer?.cancel();
    unawaited(_stopVoiceRabt(disposeAudio: true));
    unawaited(_audio.stop());
    super.dispose();
  }

  List<String> _words(int surah, int ayah) {
    final v = widget.controller.repository.getVerse(surah, ayah);
    if (v == null || v.uthmaniWords.isEmpty) return const [];
    return v.uthmaniWords;
  }

  String _surahLatin(int surah) {
    final meta = widget.controller.repository.surahMetadata;
    if (surah >= 1 && surah <= meta.length) {
      return meta[surah - 1].surahNameEn;
    }
    return QuranMetadata.getSurahNameEnglish(surah);
  }

  void _rebuildDrills() {
    _buildClozeSteps();
    _buildRabtSteps();
  }

  void _buildClozeSteps() {
    final maxA = QuranMetadata.getAyahCount(widget.surah).clamp(1, 286);
    final sA = widget.startAyah.clamp(1, maxA);
    final eA = widget.endAyah.clamp(sA, maxA);

    final pool = <String>{};
    final poolStart = math.max(1, sA - 4);
    final poolEnd = math.min(maxA, eA + 6);
    for (int a = poolStart; a <= poolEnd; a++) {
      for (final w in _words(widget.surah, a)) {
        if (w.trim().length >= 2) pool.add(w);
      }
    }
    final poolList = pool.toList();

    final steps = <_ClozeStep>[];
    for (int a = sA; a <= eA; a++) {
      final w = _words(widget.surah, a);
      if (w.length < 2) continue;

      final hidden = <int>{};
      if (_clozeLevel == 2 && w.length >= 3) {
        for (int i = 1; i < w.length - 1; i++) {
          hidden.add(i);
        }
      } else {
        final ratio = _clozeLevel == 0 ? 0.35 : 0.55;
        final targetCount = math.max(1, (w.length * ratio).round());
        final idxs = List<int>.generate(w.length, (i) => i)..shuffle(_rng);
        for (int i = 0; i < targetCount && i < idxs.length; i++) {
          hidden.add(idxs[i]);
        }
      }
      final sortedHidden = hidden.toList()..sort();
      final targetIdx = sortedHidden[_rng.nextInt(sortedHidden.length)];
      final correctWord = w[targetIdx];

      final choices = <String>[correctWord];
      final shuffledPool = List<String>.from(poolList)..shuffle(_rng);
      for (final cand in shuffledPool) {
        if (choices.length >= 4) break;
        if (cand != correctWord && !choices.contains(cand)) {
          choices.add(cand);
        }
      }
      choices.shuffle(_rng);

      steps.add(
        _ClozeStep(
          ayah: a,
          words: w,
          hiddenIndices: hidden,
          targetHiddenIndex: targetIdx,
          choices: choices,
        ),
      );
    }

    setState(() {
      _clozeSteps = steps;
      _clozeIndex = 0;
      _selectedClozeChoice = null;
      _clozeWasCorrect = null;
      _clozeCorrectCount = 0;
      _clozeFinished = false;
    });
  }

  void _buildRabtSteps() {
    _autoNextTimer?.cancel();
    final maxA = QuranMetadata.getAyahCount(widget.surah).clamp(1, 286);
    final sA = widget.startAyah.clamp(1, maxA);
    final eA = math.min(maxA, math.max(widget.endAyah, sA + 1));

    final openingsPool = <String>[];
    final poolStart = math.max(1, sA - 3);
    final poolEnd = math.min(maxA, eA + 8);
    for (int a = poolStart; a <= poolEnd; a++) {
      final w = _words(widget.surah, a);
      if (w.isEmpty) continue;
      final open = w.take(math.min(3, w.length)).join(' ');
      if (open.isNotEmpty && !openingsPool.contains(open)) {
        openingsPool.add(open);
      }
    }

    final steps = <_RabtStep>[];
    for (int a = sA; a < eA; a++) {
      final currW = _words(widget.surah, a);
      final nextW = _words(widget.surah, a + 1);
      if (currW.isEmpty || nextW.isEmpty) continue;

      final endCount = math.min(3, currW.length);
      final ending = currW.sublist(currW.length - endCount).join(' ');
      final openCount = math.min(3, nextW.length);
      final correctOpen = nextW.take(openCount).join(' ');

      final choices = <String>[correctOpen];
      final shuffled = List<String>.from(openingsPool)..shuffle(_rng);
      for (final cand in shuffled) {
        if (choices.length >= 4) break;
        if (cand != correctOpen && !choices.contains(cand)) {
          choices.add(cand);
        }
      }
      choices.shuffle(_rng);

      steps.add(
        _RabtStep(
          promptAyah: a,
          nextAyah: a + 1,
          promptEnding: ending,
          correctOpening: correctOpen,
          nextWords: nextW,
          choices: choices,
        ),
      );
    }

    setState(() {
      _rabtSteps = steps;
      _rabtIndex = 0;
      _selectedRabtChoice = null;
      _rabtWasCorrect = null;
      _rabtCorrectCount = 0;
      _weakRabtAyahs.clear();
      _rabtFinished = false;
      _voiceMatchedWords.clear();
      _voiceHintedWords.clear();
      _voiceStepUsedHint = false;
      _voiceStepCompleted = false;
      _voiceStatusMsg = null;
    });
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // AI VOICE SAMBUNG AYAT ENGINE (SHERPA-ONNX VIA HIGHLIGHTING CONTROLLER)
  // ═══════════════════════════════════════════════════════════════════════════

  int _targetWordCountFor(_RabtStep step) {
    if (step.nextWords.isEmpty) return 0;
    return _rabtFullAyahTarget
        ? step.nextWords.length
        : math.min(3, step.nextWords.length);
  }

  Future<void> _toggleVoiceRabt() async {
    if (_listening || _startingMic) {
      await _stopVoiceRabt();
    } else {
      await _startVoiceRabt(autoStart: false);
    }
  }

  Future<void> _bindControllerToCurrentRabtAyah({bool fullSurahInit = false}) async {
    if (_rabtIndex >= _rabtSteps.length) return;
    final step = _rabtSteps[_rabtIndex];
    final ctrl = widget.controller;
    ctrl.clearAudio();
    ctrl.setRemoteReciting(false);
    if (fullSurahInit ||
        ctrl.targetSurah != widget.surah ||
        !ctrl.isEngineSyncedToSurah(widget.surah)) {
      await ctrl.setTargetSurah(
        widget.surah,
        preserveOtherSurahStates: false,
        clearTargetSurah: true,
      );
    }
    if (!mounted) return;
    ctrl.setManualAyah(widget.surah, step.nextAyah);
    ctrl.clearHighlightsForwardFrom(widget.surah, step.nextAyah);
    ctrl.startRecordingSession();
    _audioProc.clearBuffer();
    _lastProgressAt = DateTime.now();
  }

  Future<void> _startVoiceRabt({bool autoStart = false}) async {
    if (_startingMic || _listening || _rabtIndex >= _rabtSteps.length) return;
    if (!autoStart) HapticFeedback.mediumImpact();
    await _audio.stop();
    if (!mounted) return;
    setState(() {
      _startingMic = true;
      _talqinHintArabic = null;
      _voiceStatusMsg = _isId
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
            _voiceStatusMsg = _isId
                ? 'Model AI belum aktif. Ketuk tombol di bawah atau pindah ke Pilihan Ganda.'
                : 'AI model not active yet. Tap below or switch to Multiple Choice.';
          });
          return;
        }
      }

      // 2. Check mic permission via Mushaf's AppAudioProcessor
      final allowed = await _audioProc.hasPermission();
      if (!allowed) {
        if (mounted) {
          setState(() {
            _startingMic = false;
            _voiceStatusMsg = autoStart
                ? (_isId
                    ? 'Ketuk "Aktifkan AI Sambung Ayat" di bawah untuk mulai baca langsung.'
                    : 'Tap "Enable Voice AI" below to start reciting.')
                : (_isId
                    ? 'Izin mikrofon ditolak. Aktifkan izin mic untuk Sambung Ayat AI.'
                    : 'Microphone permission denied.');
          });
        }
        return;
      }

      // 3. Optional Qari prompt cue before listening
      final step = _rabtSteps[_rabtIndex];
      if (_autoPancingQari) {
        unawaited(
          _audio.play(
            surah: widget.surah,
            ayah: step.promptAyah,
            continuous: false,
          ),
        );
      }

      // 4. Bind HighlightingController to nextAyah (the continuation target!)
      await _bindControllerToCurrentRabtAyah(fullSurahInit: true);
      if (!mounted) return;
      if (!_ctrlListenerAttached) {
        widget.controller.addListener(_onRabtAsrTick);
        _ctrlListenerAttached = true;
      }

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
            _lastProgressAt = now;
            return;
          }
          if (now.isBefore(_micEchoMuteUntil)) {
            _audioProc.clearBuffer();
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

      // 5. Auto-Talqin whisper watchdog when stalled > 4.5s
      _stallTimer?.cancel();
      _stallTimer = Timer.periodic(
        const Duration(seconds: 1),
        (_) => _checkRabtAutoTalqin(),
      );

      if (mounted) {
        setState(() {
          _voiceStatusMsg = _isId
              ? '🎙️ AI Aktif • Sambung langsung Ayat ${step.nextAyah}!'
              : '🎙️ Live AI active • Recite Ayah ${step.nextAyah} now!';
        });
      }
    } catch (e) {
      await _stopVoiceRabt();
      if (mounted) {
        setState(() {
          _startingMic = false;
          _voiceStatusMsg = autoStart
              ? (_isId
                  ? 'Ketuk "Aktifkan AI Sambung Ayat" di bawah untuk mulai baca langsung.'
                  : 'Tap "Enable Voice AI" below to start.')
              : 'Mic error: $e';
        });
      }
    }
  }

  void _onRabtAsrTick() {
    if (!mounted ||
        !_listening ||
        _voiceStepCompleted ||
        _rabtIndex >= _rabtSteps.length) {
      return;
    }
    final step = _rabtSteps[_rabtIndex];
    final targetCount = _targetWordCountFor(step);
    if (targetCount <= 0) return;

    int newlyMatched = 0;
    int? newlyWrongIdx;
    for (int i = 0; i < targetCount; i++) {
      final st = widget.controller.getWordStatus(
        step.nextAyah,
        i,
        surah: widget.surah,
      );
      if (st == 3) {
        if (_voiceWrongWords.add(i)) {
          newlyWrongIdx = i;
        }
      } else if (st == 1 || st == 2 || st == 4) {
        _voiceWrongWords.remove(i);
        if (_voiceMatchedWords.add(i)) {
          newlyMatched++;
          _lastProgressAt = DateTime.now();
        }
      }
    }

    if (newlyWrongIdx != null) {
      HapticFeedback.heavyImpact();
      unawaited(HafizCelebrationSound.instance.playWrongDongDong());
      setState(() {
        _talqinHintArabic = null;
        _voiceStatusMsg = _isId
            ? '🔴 Dong-dong! Keliru pada kata ke-${newlyWrongIdx! + 1} — coba ulangi.'
            : '🔴 Mistake on word ${newlyWrongIdx! + 1} — try again.';
      });
    }

    if (newlyMatched > 0) {
      _talqinHintArabic = null;
      final isDone = _voiceMatchedWords.length >= targetCount;
      if (isDone) {
        _completeCurrentVoiceRabtStep(step);
      } else {
        HapticFeedback.lightImpact();
        unawaited(
          HafizCelebrationSound.instance.playWordPop(
            comboIndex: _voiceMatchedWords.length - 1,
          ),
        );
        setState(() {});
      }
    }
  }

  void _completeCurrentVoiceRabtStep(_RabtStep step) {
    _voiceStepCompleted = true;
    _rabtWasCorrect = true;
    if (_voiceStepUsedHint) {
      _weakRabtAyahs.add(step.nextAyah);
      unawaited(
        HafizSrsService.instance.recordWordMistake(
          widget.surah,
          step.nextAyah,
          0,
          wordText: step.nextWords.isNotEmpty ? step.nextWords.first : '',
        ),
      );
    } else {
      _rabtCorrectCount++;
    }

    HapticFeedback.heavyImpact();
    unawaited(HafizCelebrationSound.instance.playAyahCompleteChime());

    setState(() {
      _talqinHintArabic = null;
      _voiceStatusMsg = _isId
          ? '✅ MasyaAllah! Sambungan Ayat ${step.nextAyah} tepat!'
          : '✅ MashaAllah! Ayah ${step.nextAyah} connected!';
    });

    // Hands-free auto-advance after 1.9s!
    _autoNextTimer?.cancel();
    _autoNextTimer = Timer(const Duration(milliseconds: 1900), () {
      if (!mounted || !_voiceStepCompleted) return;
      unawaited(_advanceRabtStep());
    });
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

  void _checkRabtAutoTalqin() {
    if (!mounted ||
        !_listening ||
        !_autoTalqin ||
        _voiceStepCompleted ||
        _rabtIndex >= _rabtSteps.length) {
      return;
    }
    if (_audio.isPlaying || _audio.isBuffering) return;
    final step = _rabtSteps[_rabtIndex];
    final targetCount = _targetWordCountFor(step);
    if (targetCount == 0 || _voiceMatchedWords.length >= targetCount) return;

    final now = DateTime.now();
    if (now.difference(_lastProgressAt).inMilliseconds < 4500) return;
    if (now.difference(_lastWhisperAt).inMilliseconds < 6500) return;

    int nextIdx = -1;
    for (int i = 0; i < targetCount; i++) {
      if (!_voiceMatchedWords.contains(i) && !_voiceHintedWords.contains(i)) {
        nextIdx = i;
        break;
      }
    }
    if (nextIdx < 0) return;
    _lastWhisperAt = now;
    _voiceStepUsedHint = true;
    final endIdx = math.min(targetCount - 1, nextIdx + 1);
    setState(() {
      _voiceHintedWords.add(nextIdx);
      _talqinHintArabic = step.nextWords.sublist(nextIdx, endIdx + 1).join(' ');
      _voiceStatusMsg = _isId ? '💡 Bisikan Talqin:' : '💡 Whisper hint:';
    });
    unawaited(
      _audio.playWord(
        surah: widget.surah,
        ayah: step.nextAyah,
        wordIndex: nextIdx,
        endWordIndex: endIdx,
      ),
    );
  }

  void _peekNextVoiceRabtWord() {
    if (_rabtIndex >= _rabtSteps.length) return;
    final step = _rabtSteps[_rabtIndex];
    final targetCount = _targetWordCountFor(step);
    for (int i = 0; i < targetCount; i++) {
      if (!_voiceMatchedWords.contains(i) && !_voiceHintedWords.contains(i)) {
        HapticFeedback.selectionClick();
        setState(() {
          _voiceStepUsedHint = true;
          _voiceHintedWords.add(i);
        });
        unawaited(
          _audio.playWord(
            surah: widget.surah,
            ayah: step.nextAyah,
            wordIndex: i,
            endWordIndex: i,
          ),
        );
        return;
      }
    }
  }

  Future<void> _skipCurrentVoiceRabtStep() async {
    if (_rabtIndex >= _rabtSteps.length) return;
    final step = _rabtSteps[_rabtIndex];
    _weakRabtAyahs.add(step.nextAyah);
    await _advanceRabtStep();
  }

  Future<void> _stopVoiceRabt({bool disposeAudio = false}) async {
    _listening = false;
    _startingMic = false;
    _wasAudioSpeaking = false;
    _micEchoMuteUntil = DateTime.fromMillisecondsSinceEpoch(0);
    _liveMicLevel = 0.0;
    _stallTimer?.cancel();
    _stallTimer = null;
    if (_ctrlListenerAttached) {
      widget.controller.removeListener(_onRabtAsrTick);
      _ctrlListenerAttached = false;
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

  // ═══════════════════════════════════════════════════════════════════════════
  // STEP ADVANCEMENT (BOTH CLOZE & RABT)
  // ═══════════════════════════════════════════════════════════════════════════

  void _pickClozeChoice(String choice) {
    if (_clozeWasCorrect != null || _clozeIndex >= _clozeSteps.length) return;
    final step = _clozeSteps[_clozeIndex];
    final correct = choice == step.words[step.targetHiddenIndex];
    HapticFeedback.selectionClick();
    if (correct) {
      unawaited(
        HafizCelebrationSound.instance.playWordPop(comboIndex: _clozeCorrectCount),
      );
      if (AppState.instance.isKidsMode) {
        unawaited(AppState.instance.awardKidsProgress(xp: 15, coins: 3));
      }
    } else {
      unawaited(HafizCelebrationSound.instance.playWrongBeep());
      if (AppState.instance.isKidsMode) {
        unawaited(AppState.instance.awardKidsProgress(heartDelta: -1));
      }
    }
    setState(() {
      _selectedClozeChoice = choice;
      _clozeWasCorrect = correct;
      if (correct) _clozeCorrectCount++;
    });
  }

  void _nextClozeStep() {
    if (_clozeIndex + 1 < _clozeSteps.length) {
      setState(() {
        _clozeIndex++;
        _selectedClozeChoice = null;
        _clozeWasCorrect = null;
      });
    } else {
      final pct = _clozeSteps.isEmpty
          ? 0
          : ((_clozeCorrectCount / _clozeSteps.length) * 100)
              .round()
              .clamp(0, 100);
      if (pct >= 70) {
        unawaited(HafizCelebrationSound.instance.playBlockTriumphFanfare());
      }
      setState(() => _clozeFinished = true);
      unawaited(HafizProgramService.instance.setStepDone(tikrar: true));
      widget.onDrillCompleted?.call();
    }
  }

  void _pickRabtChoice(String choice) {
    if (_rabtWasCorrect != null || _rabtIndex >= _rabtSteps.length) return;
    final step = _rabtSteps[_rabtIndex];
    final correct = choice == step.correctOpening;
    HapticFeedback.selectionClick();
    if (correct) {
      unawaited(
        HafizCelebrationSound.instance.playWordPop(comboIndex: _rabtCorrectCount),
      );
      if (AppState.instance.isKidsMode) {
        unawaited(AppState.instance.awardKidsProgress(xp: 15, coins: 3));
      }
    } else {
      unawaited(HafizCelebrationSound.instance.playWrongBeep());
      if (AppState.instance.isKidsMode) {
        unawaited(AppState.instance.awardKidsProgress(heartDelta: -1));
      }
    }
    setState(() {
      _selectedRabtChoice = choice;
      _rabtWasCorrect = correct;
      if (correct) {
        _rabtCorrectCount++;
      } else {
        _weakRabtAyahs.add(step.nextAyah);
      }
    });
  }

  Future<void> _advanceRabtStep() async {
    _autoNextTimer?.cancel();
    if (_rabtIndex + 1 < _rabtSteps.length) {
      setState(() {
        _rabtIndex++;
        _selectedRabtChoice = null;
        _rabtWasCorrect = null;
        _voiceMatchedWords.clear();
        _voiceHintedWords.clear();
        _voiceWrongWords.clear();
        _talqinHintArabic = null;
        _voiceStepUsedHint = false;
        _voiceStepCompleted = false;
      });
      if (_listening) {
        final nextStep = _rabtSteps[_rabtIndex];
        await _bindControllerToCurrentRabtAyah();
        if (_autoPancingQari) {
          unawaited(
            _audio.play(
              surah: widget.surah,
              ayah: nextStep.promptAyah,
              continuous: false,
            ),
          );
        }
        if (mounted) {
          setState(() {
            _voiceStatusMsg = _isId
                ? 'Mendengarkan... sambung langsung Ayat ${nextStep.nextAyah}!'
                : 'Listening... recite the continuation of Ayah ${nextStep.nextAyah}!';
          });
        }
      } else {
        setState(() => _voiceStatusMsg = null);
      }
    } else {
      await _stopVoiceRabt();
      final pct = _rabtSteps.isEmpty
          ? 0
          : ((_rabtCorrectCount / _rabtSteps.length) * 100)
              .round()
              .clamp(0, 100);
      if (pct >= 70) {
        unawaited(HafizCelebrationSound.instance.playBlockTriumphFanfare());
      }
      setState(() => _rabtFinished = true);
      unawaited(HafizProgramService.instance.setStepDone(tikrar: true));
      widget.onDrillCompleted?.call();
    }
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // COLORFUL LIGHT / DARK ADAPTIVE PALETTE HELPERS
  // ═══════════════════════════════════════════════════════════════════════════

  Color get _cardSurface =>
      _dark ? const Color(0xFF102029) : Colors.white;
  Color get _inkPrimary =>
      _dark ? Colors.white : const Color(0xFF0F2942);
  Color get _inkSecondary =>
      _dark ? const Color(0xFFCBD5E1) : const Color(0xFF475569);
  Color get _inkMuted =>
      _dark ? const Color(0xFF94A3B8) : const Color(0xFF64748B);
  Color get _subtleBorder => _dark
      ? Colors.white.withValues(alpha: 0.14)
      : const Color(0xFFCBD5E1).withValues(alpha: 0.55);

  @override
  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: AppState.instance.tahfizKidsModeNotifier,
      builder: (_, isKids, __) {
        if (isKids) {
          return widget.isRabtMode
              ? _buildKidsRabtView()
              : _buildKidsClozeView();
        }
        return widget.isRabtMode ? _buildRabtView() : _buildClozeView();
      },
    );
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // KIDS TOYBOX GLOSSY: TEBAK AYAT (MOCKUP 4)
  // ═══════════════════════════════════════════════════════════════════════════

  Widget _buildKidsClozeView() {
    const rose = Color(0xFFDB2777);
    if (_clozeSteps.isEmpty) {
      return _emptyBox(
        _isId
            ? 'Teks ayat belum siap untuk latihan tebak ayat.'
            : 'Verse words are not ready for cloze drill.',
      );
    }

    if (_clozeFinished) {
      final pct =
          ((_clozeCorrectCount / _clozeSteps.length) * 100).round().clamp(0, 100);
      return _finishCard(
        title: _isId
            ? 'Latihan Tebak Ayat Selesai! 🎉'
            : 'Cloze Recall Drill Complete! 🎉',
        scorePct: pct,
        accent: rose,
        detail: _isId
            ? 'Benar $_clozeCorrectCount dari ${_clozeSteps.length} ayat (${_surahLatin(widget.surah)} ${widget.startAyah}–${widget.endAyah}).'
            : '$_clozeCorrectCount / ${_clozeSteps.length} correct (${_surahLatin(widget.surah)} ${widget.startAyah}–${widget.endAyah}).',
        onRetry: _buildClozeSteps,
      );
    }

    final step = _clozeSteps[_clozeIndex];
    final correctWord = step.words[step.targetHiddenIndex];
    const tilePalettes = [
      KidsToyboxTheme.blue,
      KidsToyboxTheme.green,
      KidsToyboxTheme.gold,
      KidsToyboxTheme.purple,
    ];

    return Column(
      key: const ValueKey('kids_cloze_toybox_view'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 1. Difficulty Candy Pills
        Wrap(
          spacing: 6,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              _isId ? 'Tingkat Uji:' : 'Difficulty:',
              style: const TextStyle(
                color: KidsToyboxTheme.inkDark,
                fontSize: 12,
                fontWeight: FontWeight.w900,
              ),
            ),
            _kidsClozeLevelPill(0, _isId ? '35% Rumpang' : '35% Blank'),
            _kidsClozeLevelPill(1, _isId ? '55% Rumpang' : '55% Blank'),
            _kidsClozeLevelPill(2, _isId ? 'Awa\'il–Awakhir' : 'First & Last'),
          ],
        ),
        const SizedBox(height: 12),

        // 2. Cream Dashed Parchment Mystery Card (with golden `?` box)
        KidsDashedCard(
          backgroundColor: KidsToyboxTheme.parchment,
          borderColor: KidsToyboxTheme.parchmentBorder,
          outerBorderColor: const Color(0xFFE7CE9B),
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFCE7F3),
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(color: const Color(0xFFF9A8D4)),
                    ),
                    child: Text(
                      '${_surahLatin(widget.surah)} : ${step.ayah} • ${_clozeIndex + 1}/${_clozeSteps.length}',
                      style: const TextStyle(
                        color: Color(0xFFBE185D),
                        fontSize: 11.5,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                  const Spacer(),
                  Kids3DButton(
                    palette: KidsToyboxTheme.gold,
                    borderRadius: 999,
                    depth: 2.5,
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    onTap: () => unawaited(
                      _audio.play(
                        surah: widget.surah,
                        ayah: step.ayah,
                        continuous: false,
                      ),
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.volume_up_rounded,
                            size: 14, color: Color(0xFF78350F)),
                        SizedBox(width: 4),
                        Text(
                          'Qari',
                          style: TextStyle(
                            color: Color(0xFF78350F),
                            fontSize: 11.5,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Directionality(
                textDirection: TextDirection.rtl,
                child: Wrap(
                  alignment: WrapAlignment.center,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    for (int i = 0; i < step.words.length; i++)
                      if (i == step.targetHiddenIndex &&
                          _clozeWasCorrect == null)
                        Container(
                          width: 48,
                          height: 48,
                          decoration: BoxDecoration(
                            gradient: const LinearGradient(
                              colors: [Color(0xFFFDE047), Color(0xFFF59E0B)],
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                            ),
                            borderRadius: BorderRadius.circular(14),
                            border:
                                Border.all(color: Colors.white, width: 2.0),
                            boxShadow: [
                              const BoxShadow(
                                color: Color(0xFFD97706),
                                offset: Offset(0, 3),
                              ),
                              BoxShadow(
                                color: const Color(0xFFF59E0B)
                                    .withValues(alpha: 0.40),
                                blurRadius: 12,
                              ),
                            ],
                          ),
                          alignment: Alignment.center,
                          child: const Text(
                            '?',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 24,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        )
                      else if (step.hiddenIndices.contains(i) &&
                          _clozeWasCorrect == null)
                        Container(
                          width: 54,
                          height: 36,
                          decoration: BoxDecoration(
                            color: const Color(0xFFE2E8F0),
                            borderRadius: BorderRadius.circular(11),
                          ),
                        )
                      else
                        Text(
                          step.words[i],
                          style: TextStyle(
                            color: i == step.targetHiddenIndex
                                ? (_clozeWasCorrect == true
                                    ? const Color(0xFF15803D)
                                    : const Color(0xFFB91C1C))
                                : KidsToyboxTheme.inkDark,
                            fontSize: 28,
                            height: 1.5,
                            fontFamily: 'HafsSmart',
                          ),
                        ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
            ],
          ),
        ),

        const SizedBox(height: 12),

        // 3. Instruction Row + Thinking Hufi Bird
        Row(
          children: [
            Expanded(
              child: Text(
                _isId
                    ? 'Pilih kata yang tepat untuk kotak kuning (?):'
                    : 'Pick the missing word for the yellow box (?):',
                style: const TextStyle(
                  color: KidsToyboxTheme.inkDark,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ),
            const SizedBox(width: 6),
            KidsMascot(
              type: KidsMascotType.hufiThinking,
              mood: _clozeWasCorrect == true
                  ? KidsMascotMood.happy
                  : (_clozeWasCorrect == false
                      ? KidsMascotMood.oops
                      : KidsMascotMood.idle),
              size: 46,
            ),
          ],
        ),
        const SizedBox(height: 8),

        // 4. 2x2 Glossy 3D Candy Answer Buttons
        GridView.count(
          crossAxisCount: 2,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 10,
          crossAxisSpacing: 10,
          childAspectRatio: 2.15,
          children: List.generate(step.choices.length, (idx) {
            final choice = step.choices[idx];
            final answered = _clozeWasCorrect != null;
            final isRight = choice == correctWord;
            final isPicked = choice == _selectedClozeChoice;
            final basePalette = tilePalettes[idx % tilePalettes.length];
            final palette = answered
                ? (isRight
                    ? KidsToyboxTheme.green
                    : (isPicked ? KidsToyboxTheme.pink : KidsToyboxTheme.white))
                : basePalette;
            final bool darkText = palette == KidsToyboxTheme.gold ||
                palette == KidsToyboxTheme.white;

            return Kids3DButton(
              palette: palette,
              borderRadius: 18,
              depth: 4,
              showSparkle: answered && isRight,
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              onTap: answered ? null : () => _pickClozeChoice(choice),
              child: Center(
                child: Directionality(
                  textDirection: TextDirection.rtl,
                  child: Text(
                    choice,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: darkText
                          ? KidsToyboxTheme.inkDark
                          : Colors.white,
                      fontSize: 24,
                      fontWeight: FontWeight.w800,
                      fontFamily: 'HafsSmart',
                    ),
                  ),
                ),
              ),
            );
          }),
        ),

        const SizedBox(height: 14),
        Kids3DButton(
          key: const ValueKey('kids_cloze_next_btn'),
          palette: _clozeWasCorrect == null
              ? KidsToyboxTheme.white
              : (_clozeWasCorrect!
                  ? KidsToyboxTheme.green
                  : KidsToyboxTheme.orange),
          borderRadius: 18,
          depth: 4,
          showSparkle: _clozeWasCorrect == true,
          padding: const EdgeInsets.symmetric(vertical: 13),
          onTap: _clozeWasCorrect == null ? null : _nextClozeStep,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                _clozeWasCorrect == null
                    ? Icons.touch_app_rounded
                    : (_clozeIndex + 1 < _clozeSteps.length
                        ? Icons.check_rounded
                        : Icons.emoji_events_rounded),
                color: _clozeWasCorrect == null
                    ? KidsToyboxTheme.inkMuted
                    : Colors.white,
                size: 20,
              ),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  _clozeWasCorrect == null
                      ? (_isId ? 'Ketuk Jawaban di Atas' : 'Tap an Answer Above')
                      : (_clozeIndex + 1 < _clozeSteps.length
                          ? (_isId ? 'Ayat Berikutnya!' : 'Next Ayah!')
                          : (_isId ? 'Lihat Hasil!' : 'See Results!')),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: _clozeWasCorrect == null
                        ? KidsToyboxTheme.inkMuted
                        : Colors.white,
                    fontSize: 14.5,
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

  Widget _kidsClozeLevelPill(int lvl, String label) {
    final active = _clozeLevel == lvl;
    return Kids3DButton(
      palette: active ? KidsToyboxTheme.pink : KidsToyboxTheme.white,
      borderRadius: 999,
      depth: 2.5,
      showSparkle: active,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      onTap: () {
        if (_clozeLevel == lvl) return;
        HapticFeedback.selectionClick();
        setState(() => _clozeLevel = lvl);
        _buildClozeSteps();
      },
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (active) ...[
            const Icon(Icons.check_rounded, size: 13, color: Colors.white),
            const SizedBox(width: 3),
          ],
          Text(
            label,
            style: TextStyle(
              color: active ? Colors.white : const Color(0xFF1D4ED8),
              fontSize: 11.2,
              fontWeight: FontWeight.w900,
            ),
          ),
        ],
      ),
    );
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // KIDS TOYBOX GLOSSY: SAMBUNG AYAT (MOCKUP 3)
  // ═══════════════════════════════════════════════════════════════════════════

  Widget _buildKidsRabtView() {
    const orange = Color(0xFFEA580C);
    if (_rabtSteps.isEmpty) {
      return _emptyBox(
        _isId
            ? 'Pilih minimal 2 ayat berurutan untuk melatih Sambung Ayat.'
            : 'Select at least 2 consecutive ayahs for transition drill.',
      );
    }

    if (_rabtFinished) {
      final pct =
          ((_rabtCorrectCount / _rabtSteps.length) * 100).round().clamp(0, 100);
      return _finishCard(
        title: _isId
            ? 'Latihan Sambung Ayat Selesai! 🎉'
            : 'Sambung Ayat Drill Complete! 🎉',
        scorePct: pct,
        accent: orange,
        detail: _isId
            ? 'Sambungan lancar $_rabtCorrectCount dari ${_rabtSteps.length} transisi ayat.'
            : '$_rabtCorrectCount / ${_rabtSteps.length} verse transitions mastered.',
        onRetry: _buildRabtSteps,
      );
    }

    final step = _rabtSteps[_rabtIndex];
    final targetCount = _targetWordCountFor(step);
    final double wordProgress = targetCount <= 0
        ? 0.0
        : (_voiceMatchedWords.length / targetCount).clamp(0.0, 1.0);
    int nextUnmatched = -1;
    for (int i = 0; i < targetCount; i++) {
      if (!_voiceMatchedWords.contains(i)) {
        nextUnmatched = i;
        break;
      }
    }

    return Column(
      key: const ValueKey('kids_rabt_toybox_view'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 1. Mode Switch (`🎙️ Suara AI ✨` | `Pilihan Ganda`) + Gold Speaker
        Row(
          children: [
            Expanded(
              child: Container(
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.94),
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: const Color(0xFFBAE6FD)),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Kids3DButton(
                        palette: _rabtVoiceMode
                            ? KidsToyboxTheme.orange
                            : KidsToyboxTheme.white,
                        borderRadius: 14,
                        depth: _rabtVoiceMode ? 3 : 0,
                        showSparkle: _rabtVoiceMode,
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        onTap: () {
                          if (_rabtVoiceMode) return;
                          HapticFeedback.selectionClick();
                          setState(() => _rabtVoiceMode = true);
                          unawaited(_startVoiceRabt(autoStart: true));
                        },
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              Icons.mic_rounded,
                              size: 15,
                              color: _rabtVoiceMode
                                  ? Colors.white
                                  : KidsToyboxTheme.inkMuted,
                            ),
                            const SizedBox(width: 4),
                            Flexible(
                              child: Text(
                                _isId ? 'Suara AI' : 'AI Voice',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: _rabtVoiceMode
                                      ? Colors.white
                                      : KidsToyboxTheme.inkMuted,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Kids3DButton(
                        palette: !_rabtVoiceMode
                            ? KidsToyboxTheme.purple
                            : KidsToyboxTheme.white,
                        borderRadius: 14,
                        depth: !_rabtVoiceMode ? 3 : 0,
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        onTap: () {
                          if (!_rabtVoiceMode) return;
                          HapticFeedback.selectionClick();
                          unawaited(_stopVoiceRabt());
                          setState(() => _rabtVoiceMode = false);
                        },
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              Icons.touch_app_rounded,
                              size: 15,
                              color: !_rabtVoiceMode
                                  ? Colors.white
                                  : KidsToyboxTheme.inkMuted,
                            ),
                            const SizedBox(width: 4),
                            Flexible(
                              child: Text(
                                _isId ? 'Pilihan Ganda' : 'Choices',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: !_rabtVoiceMode
                                      ? Colors.white
                                      : KidsToyboxTheme.inkMuted,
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
            ),
            const SizedBox(width: 8),
            ValueListenableBuilder<bool>(
              valueListenable: HafizCelebrationSound.instance.sfxEnabledNotifier,
              builder: (_, sfxOn, __) {
                return Kids3DCircleButton(
                  icon: sfxOn
                      ? Icons.volume_up_rounded
                      : Icons.volume_off_rounded,
                  palette: sfxOn ? KidsToyboxTheme.gold : KidsToyboxTheme.white,
                  iconColor: sfxOn
                      ? const Color(0xFF78350F)
                      : KidsToyboxTheme.inkMuted,
                  size: 40,
                  iconSize: 20,
                  onTap: () {
                    HapticFeedback.selectionClick();
                    unawaited(HafizCelebrationSound.instance.toggleSfx());
                  },
                );
              },
            ),
          ],
        ),
        const SizedBox(height: 10),

        // 2. Candy Options Strip (Mockup 3)
        if (_rabtVoiceMode) ...[
          Wrap(
            spacing: 6,
            runSpacing: 6,
            alignment: WrapAlignment.center,
            children: [
              _kidsRabtOptionBtn(
                active: !_rabtFullAyahTarget,
                palette: KidsToyboxTheme.orange,
                icon: Icons.bolt_rounded,
                label: _isId ? 'Cepat (3 Kata)' : 'Fast (3 Words)',
                onTap: () {
                  HapticFeedback.selectionClick();
                  setState(() {
                    _rabtFullAyahTarget = false;
                    _voiceMatchedWords.clear();
                    _voiceHintedWords.clear();
                  });
                },
              ),
              _kidsRabtOptionBtn(
                active: _rabtFullAyahTarget,
                palette: KidsToyboxTheme.blue,
                icon: Icons.auto_stories_rounded,
                label: _isId ? 'Penuh (1 Ayat)' : 'Full Ayah',
                onTap: () {
                  HapticFeedback.selectionClick();
                  setState(() {
                    _rabtFullAyahTarget = true;
                    _voiceMatchedWords.clear();
                    _voiceHintedWords.clear();
                  });
                },
              ),
              _kidsRabtOptionBtn(
                active: _autoTalqin,
                palette: KidsToyboxTheme.teal,
                icon: Icons.record_voice_over_rounded,
                label: 'Talqin',
                onTap: _toggleAutoTalqin,
              ),
              _kidsRabtOptionBtn(
                active: _autoPancingQari,
                palette: KidsToyboxTheme.purple,
                icon: Icons.headphones_rounded,
                label: _isId ? 'Auto Pancing' : 'Auto Cue',
                onTap: () {
                  HapticFeedback.selectionClick();
                  setState(() => _autoPancingQari = !_autoPancingQari);
                },
              ),
            ],
          ),
          const SizedBox(height: 10),
        ],

        // 3. Cream Dashed Prompt Card (`Akhir Ayat 1 → 2 • 1/6` + `Pancing Qari`)
        KidsDashedCard(
          backgroundColor: KidsToyboxTheme.parchment,
          borderColor: KidsToyboxTheme.parchmentBorder,
          outerBorderColor: const Color(0xFFE7CE9B),
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: [Color(0xFFF87171), Color(0xFFEF4444)],
                      ),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      '${_isId ? "Akhir Ayat" : "End Ayah"} ${step.promptAyah} → ${step.nextAyah} • ${_rabtIndex + 1}/${_rabtSteps.length}',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 11.2,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                  const Spacer(),
                  Kids3DButton(
                    palette: KidsToyboxTheme.gold,
                    borderRadius: 999,
                    depth: 2.5,
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    onTap: () => unawaited(
                      _audio.play(
                        surah: widget.surah,
                        ayah: step.promptAyah,
                        continuous: false,
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.volume_up_rounded,
                            size: 14, color: Color(0xFF78350F)),
                        const SizedBox(width: 4),
                        Text(
                          _isId ? 'Pancing Qari' : 'Qari Cue',
                          style: const TextStyle(
                            color: Color(0xFF78350F),
                            fontSize: 11.2,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Directionality(
                textDirection: TextDirection.rtl,
                child: Text(
                  '... ${step.promptEnding} ﴿${step.promptAyah}﴾',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: KidsToyboxTheme.inkDark,
                    fontSize: 27,
                    height: 1.6,
                    fontFamily: 'HafsSmart',
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),

        // 4A. Kids Voice Puzzle Panel
        if (_rabtVoiceMode) ...[
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.96),
              borderRadius: BorderRadius.circular(22),
              border: Border.all(
                color: _voiceStepCompleted
                    ? const Color(0xFF22C55E)
                    : const Color(0xFFFB923C),
                width: 2.4,
              ),
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFFEA580C).withValues(alpha: 0.14),
                  blurRadius: 14,
                  offset: const Offset(0, 5),
                ),
              ],
            ),
            child: Column(
              children: [
                Row(
                  children: [
                    Icon(
                      _voiceStepCompleted
                          ? Icons.verified_rounded
                          : Icons.record_voice_over_rounded,
                      size: 18,
                      color: _voiceStepCompleted
                          ? const Color(0xFF16A34A)
                          : orange,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        _isId
                            ? 'Ucapkan sambungan Ayat ${step.nextAyah} (${_voiceMatchedWords.length}/$targetCount kata)'
                            : 'Recite Ayah ${step.nextAyah} (${_voiceMatchedWords.length}/$targetCount words)',
                        style: const TextStyle(
                          color: KidsToyboxTheme.inkDark,
                          fontSize: 12.2,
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
                    children: List.generate(targetCount, (i) {
                      final matched = _voiceMatchedWords.contains(i);
                      final wrong = _voiceWrongWords.contains(i);
                      final hinted = _voiceHintedWords.contains(i);
                      final revealed =
                          matched || wrong || hinted || _voiceStepCompleted;
                      return KidsPuzzleWordTile(
                        index: i,
                        revealedArabic: revealed ? step.nextWords[i] : null,
                        isCurrent: i == nextUnmatched,
                        isWrong: wrong,
                        onTap: () {
                          HapticFeedback.selectionClick();
                          setState(() {
                            _voiceStepUsedHint = true;
                            _voiceHintedWords.add(i);
                          });
                          unawaited(
                            _audio.playWord(
                              surah: widget.surah,
                              ayah: step.nextAyah,
                              wordIndex: i,
                              endWordIndex: i,
                            ),
                          );
                        },
                      );
                    }),
                  ),
                ),
                if (!_rabtFullAyahTarget &&
                    step.nextWords.length > targetCount) ...[
                  const SizedBox(height: 8),
                  Text(
                    _isId
                        ? '... (cukup 3 kata pembuka Ayat ${step.nextAyah})'
                        : '... (first 3 opening words of Ayah ${step.nextAyah})',
                    style: const TextStyle(
                      color: KidsToyboxTheme.inkMuted,
                      fontSize: 11.2,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
                const SizedBox(height: 10),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFFF1E6),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: const Color(0xFFFDBA74)),
                  ),
                  child: Text(
                    _voiceStatusMsg ??
                        (_isId
                            ? '🎙️ AI Aktif • Sambung langsung Ayat ${step.nextAyah}!'
                            : '🎙️ Live AI • Continue Ayah ${step.nextAyah}!'),
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: Color(0xFF9A3412),
                      fontSize: 11.8,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                KidsStarProgressBar(
                  progress: wordProgress,
                  colors: const [Color(0xFFFB923C), Color(0xFFFACC15)],
                  height: 8,
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: Kids3DButton(
                  palette: KidsToyboxTheme.white,
                  borderRadius: 15,
                  depth: 3,
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  onTap: _peekNextVoiceRabtWord,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Icon(Icons.visibility_outlined,
                          size: 16, color: KidsToyboxTheme.inkDark),
                      const SizedBox(width: 5),
                      Flexible(
                        child: Text(
                          _isId ? 'Intip 1 Kata' : 'Hint Word',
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
                    setState(() => _voiceStepUsedHint = true);
                    unawaited(
                      _audio.play(
                        surah: widget.surah,
                        ayah: step.nextAyah,
                        continuous: false,
                      ),
                    );
                  },
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Icon(Icons.volume_up_rounded,
                          size: 16, color: Colors.white),
                      const SizedBox(width: 5),
                      Flexible(
                        child: Text(
                          _isId ? 'Dengar Ayat' : 'Play Ayah',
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
              const SizedBox(width: 8),
              Kids3DCircleButton(
                icon: Icons.skip_next_rounded,
                palette: KidsToyboxTheme.teal,
                size: 40,
                iconSize: 22,
                onTap: () => unawaited(_skipCurrentVoiceRabtStep()),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: Kids3DButton(
                  key: const ValueKey('kids_rabt_mic_btn'),
                  palette: _listening
                      ? KidsToyboxTheme.green
                      : KidsToyboxTheme.orange,
                  borderRadius: 18,
                  depth: 4,
                  showSparkle: true,
                  padding: const EdgeInsets.symmetric(vertical: 13),
                  onTap: _startingMic ? null : _toggleVoiceRabt,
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
                                      ? 'AI Aktif • Sambung Langsung (Jeda)'
                                      : 'Live AI • Recite Now (Pause)')
                                  : (_isId
                                      ? 'Aktifkan AI Sambung Ayat'
                                      : 'Enable Voice Sambung (AI)'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w900,
                            fontSize: 13.8,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              if (_voiceStepCompleted) ...[
                const SizedBox(width: 8),
                Kids3DButton(
                  palette: KidsToyboxTheme.green,
                  borderRadius: 16,
                  depth: 4,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
                  onTap: () => unawaited(_advanceRabtStep()),
                  child: Text(
                    _isId ? 'Lanjut →' : 'Next →',
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ] else ...[
          // 4B. Kids Candy Multiple Choice Panel
          Text(
            _isId
                ? 'Pilih sambungan awal Ayat ${step.nextAyah}:'
                : 'Pick the opening of Ayah ${step.nextAyah}:',
            style: const TextStyle(
              color: KidsToyboxTheme.inkDark,
              fontSize: 12.5,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 8),
          for (int i = 0; i < step.choices.length; i++) ...[
            Builder(
              builder: (_) {
                final choice = step.choices[i];
                final answered = _rabtWasCorrect != null;
                final isRight = choice == step.correctOpening;
                final isPicked = choice == _selectedRabtChoice;
                const pals = [
                  KidsToyboxTheme.blue,
                  KidsToyboxTheme.green,
                  KidsToyboxTheme.gold,
                  KidsToyboxTheme.purple,
                ];
                final pal = answered
                    ? (isRight
                        ? KidsToyboxTheme.green
                        : (isPicked
                            ? KidsToyboxTheme.pink
                            : KidsToyboxTheme.white))
                    : pals[i % pals.length];
                final darkTxt =
                    pal == KidsToyboxTheme.gold || pal == KidsToyboxTheme.white;
                return Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Kids3DButton(
                    palette: pal,
                    borderRadius: 16,
                    depth: 3.5,
                    padding: const EdgeInsets.symmetric(
                        horizontal: 14, vertical: 10),
                    onTap: answered ? null : () => _pickRabtChoice(choice),
                    child: Directionality(
                      textDirection: TextDirection.rtl,
                      child: Text(
                        choice,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color:
                              darkTxt ? KidsToyboxTheme.inkDark : Colors.white,
                          fontSize: 21,
                          fontWeight: FontWeight.w800,
                          fontFamily: 'HafsSmart',
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ],
          if (_rabtWasCorrect != null) ...[
            const SizedBox(height: 6),
            Kids3DButton(
              palette: _rabtWasCorrect!
                  ? KidsToyboxTheme.green
                  : KidsToyboxTheme.orange,
              borderRadius: 16,
              depth: 4,
              padding: const EdgeInsets.symmetric(vertical: 13),
              onTap: () => unawaited(_advanceRabtStep()),
              child: Text(
                _rabtIndex + 1 < _rabtSteps.length
                    ? (_isId ? 'Sambungan Berikutnya →' : 'Next Transition →')
                    : (_isId ? 'Lihat Hasil!' : 'See Results!'),
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w900,
                  fontSize: 14,
                ),
              ),
            ),
          ],
        ],
      ],
    );
  }

  Widget _kidsRabtOptionBtn({
    required bool active,
    required (Color, Color, Color) palette,
    required IconData icon,
    required String label,
    required VoidCallback onTap,
  }) {
    return Kids3DButton(
      palette: active ? palette : KidsToyboxTheme.white,
      borderRadius: 999,
      depth: 2.5,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      onTap: onTap,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            icon,
            size: 13.5,
            color: active ? Colors.white : KidsToyboxTheme.inkMuted,
          ),
          const SizedBox(width: 4),
          Text(
            label,
            style: TextStyle(
              color: active ? Colors.white : KidsToyboxTheme.inkDark,
              fontSize: 11,
              fontWeight: FontWeight.w900,
            ),
          ),
        ],
      ),
    );
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // TEBAK AYAT (CLOZE) — COLORFUL ROSE/PINK THEME
  // ═══════════════════════════════════════════════════════════════════════════

  Widget _buildClozeView() {
    const rose = Color(0xFFDB2777);
    if (_clozeSteps.isEmpty) {
      return _emptyBox(
        _isId
            ? 'Teks ayat belum siap untuk latihan tebak ayat.'
            : 'Verse words are not ready for cloze drill.',
      );
    }

    if (_clozeFinished) {
      final pct =
          ((_clozeCorrectCount / _clozeSteps.length) * 100).round().clamp(0, 100);
      return _finishCard(
        title: _isId
            ? 'Latihan Tebak Ayat Selesai!'
            : 'Cloze Recall Drill Complete!',
        scorePct: pct,
        accent: rose,
        detail: _isId
            ? 'Benar $_clozeCorrectCount dari ${_clozeSteps.length} ayat (${_surahLatin(widget.surah)} ${widget.startAyah}–${widget.endAyah}).'
            : '$_clozeCorrectCount / ${_clozeSteps.length} correct (${_surahLatin(widget.surah)} ${widget.startAyah}–${widget.endAyah}).',
        onRetry: _buildClozeSteps,
      );
    }

    final step = _clozeSteps[_clozeIndex];
    final correctWord = step.words[step.targetHiddenIndex];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Difficulty Selector
        Row(
          children: [
            Text(
              _isId ? 'Tingkat Uji:' : 'Difficulty:',
              style: TextStyle(
                color: _inkMuted,
                fontSize: 11.5,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    _levelChip(0, _isId ? '35% Rumpang' : '35% Blank', rose),
                    const SizedBox(width: 6),
                    _levelChip(1, _isId ? '55% Rumpang' : '55% Blank', rose),
                    const SizedBox(width: 6),
                    _levelChip(2, _isId ? 'Awa\'il–Awakhir' : 'First & Last', rose),
                  ],
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),

        // Colorful Rose-Pastel Verse Box
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: _dark
                  ? [
                      rose.withValues(alpha: 0.22),
                      const Color(0xFF102029),
                    ]
                  : const [Color(0xFFFDF2F8), Color(0xFFFFFFFF)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(22),
            border: Border.all(
              color: rose.withValues(alpha: _dark ? 0.40 : 0.28),
              width: 1.3,
            ),
            boxShadow: [
              BoxShadow(
                color: rose.withValues(alpha: _dark ? 0.14 : 0.08),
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
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: rose.withValues(alpha: _dark ? 0.28 : 0.14),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      '${_surahLatin(widget.surah)} : ${step.ayah}  •  ${_clozeIndex + 1}/${_clozeSteps.length}',
                      style: TextStyle(
                        color: _dark ? const Color(0xFFF9A8D4) : rose,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                  const Spacer(),
                  _qariCuePill(
                    onTap: () => unawaited(
                      _audio.play(
                        surah: widget.surah,
                        ayah: step.ayah,
                        continuous: false,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Directionality(
                textDirection: TextDirection.rtl,
                child: Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 8,
                  runSpacing: 9,
                  children: [
                    for (int i = 0; i < step.words.length; i++)
                      _buildClozeWordChip(
                        word: step.words[i],
                        isTarget: i == step.targetHiddenIndex,
                        isHidden: step.hiddenIndices.contains(i),
                        revealed: _clozeWasCorrect != null,
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),

        const SizedBox(height: 14),
        Text(
          _isId
              ? 'Pilih kata yang tepat untuk kotak kuning (?):'
              : 'Select the missing word for the amber box (?):',
          style: TextStyle(
            color: _inkSecondary,
            fontSize: 12.2,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 9),

        // 2x2 Colorful Arabic Choice Grid
        GridView.count(
          crossAxisCount: 2,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 9,
          crossAxisSpacing: 9,
          childAspectRatio: 2.35,
          children: step.choices.map((c) {
            final answered = _clozeWasCorrect != null;
            final isRight = c == correctWord;
            final isPicked = c == _selectedClozeChoice;
            Color bg = _cardSurface;
            Color border = _subtleBorder;
            if (answered) {
              if (isRight) {
                bg = const Color(0xFF10B981)
                    .withValues(alpha: _dark ? 0.28 : 0.16);
                border = const Color(0xFF10B981);
              } else if (isPicked) {
                bg = const Color(0xFFEF4444)
                    .withValues(alpha: _dark ? 0.28 : 0.14);
                border = const Color(0xFFEF4444);
              }
            }
            return InkWell(
              borderRadius: BorderRadius.circular(16),
              onTap: answered ? null : () => _pickClozeChoice(c),
              child: Container(
                alignment: Alignment.center,
                padding: const EdgeInsets.symmetric(horizontal: 8),
                decoration: BoxDecoration(
                  color: bg,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: border, width: 1.4),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: _dark ? 0.16 : 0.04),
                      blurRadius: 8,
                      offset: const Offset(0, 3),
                    ),
                  ],
                ),
                child: Directionality(
                  textDirection: TextDirection.rtl,
                  child: Text(
                    c,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: _inkPrimary,
                      fontSize: 22,
                      fontFamily: 'HafsSmart',
                    ),
                  ),
                ),
              ),
            );
          }).toList(),
        ),

        if (_clozeWasCorrect != null) ...[
          const SizedBox(height: 14),
          FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: _clozeWasCorrect!
                  ? const Color(0xFF10B981)
                  : const Color(0xFFF59E0B),
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(vertical: 14),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
            ),
            onPressed: _nextClozeStep,
            icon: Icon(
              _clozeIndex + 1 < _clozeSteps.length
                  ? Icons.arrow_forward_rounded
                  : Icons.check_circle_rounded,
              size: 19,
            ),
            label: Text(
              _clozeIndex + 1 < _clozeSteps.length
                  ? (_isId ? 'Ayat Berikutnya' : 'Next Ayah')
                  : (_isId ? 'Lihat Hasil Latihan' : 'See Results'),
              style: const TextStyle(fontWeight: FontWeight.w900),
            ),
          ),
        ],
      ],
    );
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // SAMBUNG AYAT (RABT) — COLORFUL ORANGE/PEACH THEME + AI VOICE MODE
  // ═══════════════════════════════════════════════════════════════════════════

  Widget _buildRabtView() {
    const orange = Color(0xFFEA580C);
    const emerald = Color(0xFF10B981);

    if (_rabtSteps.isEmpty) {
      return _emptyBox(
        _isId
            ? 'Pilih minimal 2 ayat berurutan untuk melatih Sambung Ayat.'
            : 'Select at least 2 consecutive ayahs for transition drill.',
      );
    }

    if (_rabtFinished) {
      final pct =
          ((_rabtCorrectCount / _rabtSteps.length) * 100).round().clamp(0, 100);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _finishCard(
            title: _isId
                ? 'Latihan Sambung Ayat Selesai!'
                : 'Sambung Ayat Drill Complete!',
            scorePct: pct,
            accent: orange,
            detail: _isId
                ? 'Sambungan lancar $_rabtCorrectCount dari ${_rabtSteps.length} transisi ayat.'
                : '$_rabtCorrectCount / ${_rabtSteps.length} verse transitions mastered.',
            onRetry: _buildRabtSteps,
          ),
          if (_weakRabtAyahs.isNotEmpty) ...[
            const SizedBox(height: 12),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                foregroundColor: _dark ? const Color(0xFFFBBF24) : orange,
                side: BorderSide(color: orange.withValues(alpha: 0.55)),
                padding: const EdgeInsets.symmetric(vertical: 13),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
              ),
              onPressed: () async {
                for (final a in _weakRabtAyahs.toSet()) {
                  await HafizSrsService.instance
                      .queueWeakAyahForTomorrow(widget.surah, a);
                }
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(
                        _isId
                            ? '✅ ${_weakRabtAyahs.toSet().length} titik sambungan ragu dimasukkan ke Murojaah SRS!'
                            : '✅ Queued ${_weakRabtAyahs.toSet().length} weak transitions to SRS!',
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      backgroundColor: const Color(0xFF059669),
                      behavior: SnackBarBehavior.floating,
                    ),
                  );
                }
              },
              icon: const Icon(Icons.event_repeat_rounded, size: 18),
              label: Text(
                _isId
                    ? 'Masukkan ${_weakRabtAyahs.toSet().length} Transisi Ragu ke Murojaah'
                    : 'Queue ${_weakRabtAyahs.toSet().length} Weak Transitions to SRS',
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
            ),
          ],
        ],
      );
    }

    final step = _rabtSteps[_rabtIndex];
    final targetCount = _targetWordCountFor(step);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // ── 1. Mode Switcher (🎙️ Suara AI | 🔘 Pilihan Ganda) + SFX Mute ──
        Row(
          children: [
            Expanded(
              child: Container(
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  color: _dark
                      ? Colors.white.withValues(alpha: 0.07)
                      : Colors.white,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: _subtleBorder),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: _modeSwitchTab(
                        selected: _rabtVoiceMode,
                        icon: Icons.mic_rounded,
                        label: _isId ? 'Suara AI' : 'AI Voice',
                        activeColor: orange,
                        onTap: () {
                          if (_rabtVoiceMode) return;
                          HapticFeedback.selectionClick();
                          setState(() => _rabtVoiceMode = true);
                          unawaited(_startVoiceRabt(autoStart: true));
                        },
                      ),
                    ),
                    Expanded(
                      child: _modeSwitchTab(
                        selected: !_rabtVoiceMode,
                        icon: Icons.touch_app_rounded,
                        label: _isId ? 'Pilihan Ganda' : 'Choices',
                        activeColor: const Color(0xFF7C3AED),
                        onTap: () {
                          if (!_rabtVoiceMode) return;
                          HapticFeedback.selectionClick();
                          unawaited(_stopVoiceRabt());
                          setState(() => _rabtVoiceMode = false);
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 8),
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
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: sfxOn
                          ? const Color(0xFFF59E0B)
                              .withValues(alpha: _dark ? 0.22 : 0.16)
                          : _cardSurface,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: sfxOn
                            ? const Color(0xFFF59E0B).withValues(alpha: 0.55)
                            : _subtleBorder,
                      ),
                    ),
                    child: Icon(
                      sfxOn ? Icons.volume_up_rounded : Icons.volume_off_rounded,
                      size: 18,
                      color: sfxOn ? const Color(0xFFD97706) : _inkMuted,
                    ),
                  ),
                );
              },
            ),
          ],
        ),
        const SizedBox(height: 10),

        // ── 2. Voice Challenge Options Strip (only in AI Voice Mode) ──
        if (_rabtVoiceMode) ...[
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _miniPill(
                  active: !_rabtFullAyahTarget,
                  icon: Icons.bolt_rounded,
                  label: _isId ? 'Cepat (3 Kata)' : 'Fast (3 Words)',
                  color: orange,
                  onTap: () {
                    HapticFeedback.selectionClick();
                    setState(() {
                      _rabtFullAyahTarget = false;
                      _voiceMatchedWords.clear();
                      _voiceHintedWords.clear();
                    });
                  },
                ),
                const SizedBox(width: 6),
                _miniPill(
                  active: _rabtFullAyahTarget,
                  icon: Icons.auto_stories_rounded,
                  label: _isId ? 'Penuh (1 Ayat)' : 'Full Ayah',
                  color: const Color(0xFF7C3AED),
                  onTap: () {
                    HapticFeedback.selectionClick();
                    setState(() {
                      _rabtFullAyahTarget = true;
                      _voiceMatchedWords.clear();
                      _voiceHintedWords.clear();
                    });
                  },
                ),
                const SizedBox(width: 6),
                _miniPill(
                  active: _autoTalqin,
                  icon: Icons.record_voice_over_rounded,
                  label: 'Talqin',
                  color: emerald,
                  onTap: _toggleAutoTalqin,
                ),
                const SizedBox(width: 6),
                _miniPill(
                  active: _autoPancingQari,
                  icon: Icons.headphones_rounded,
                  label: _isId ? 'Auto Pancing' : 'Auto Cue',
                  color: const Color(0xFF0284C7),
                  onTap: () {
                    HapticFeedback.selectionClick();
                    setState(() => _autoPancingQari = !_autoPancingQari);
                  },
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
        ],

        // ── 3. Vibrant Orange-Peach Prompt Card (Akhir Ayat N) ──
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: _dark
                  ? [
                      const Color(0xFF9A3412).withValues(alpha: 0.42),
                      const Color(0xFF7C2D12).withValues(alpha: 0.24),
                    ]
                  : const [Color(0xFFFFF4E6), Color(0xFFFFE5CC)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(22),
            border: Border.all(
              color: orange.withValues(alpha: _dark ? 0.45 : 0.35),
              width: 1.4,
            ),
            boxShadow: [
              BoxShadow(
                color: orange.withValues(alpha: _dark ? 0.16 : 0.10),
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
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: orange.withValues(alpha: _dark ? 0.35 : 0.16),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      '${_isId ? "Akhir Ayat" : "End Ayah"} ${step.promptAyah} → ${step.nextAyah}  •  ${_rabtIndex + 1}/${_rabtSteps.length}',
                      style: TextStyle(
                        color: _dark ? const Color(0xFFFDBA74) : orange,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                  const Spacer(),
                  _qariCuePill(
                    label: _isId ? 'Pancing Qari' : 'Qari Cue',
                    onTap: () => unawaited(
                      _audio.play(
                        surah: widget.surah,
                        ayah: step.promptAyah,
                        continuous: false,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Directionality(
                textDirection: TextDirection.rtl,
                child: Text(
                  '... ${step.promptEnding} ﴿${step.promptAyah}﴾',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: _inkPrimary,
                    fontSize: 27,
                    height: 1.65,
                    fontFamily: 'HafsSmart',
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),

        // ── 4A. AI VOICE CONTINUATION PANEL ──
        if (_rabtVoiceMode) ...[
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: _cardSurface,
              borderRadius: BorderRadius.circular(22),
              border: Border.all(
                color: _voiceStepCompleted
                    ? emerald
                    : _listening
                        ? orange.withValues(alpha: 0.7)
                        : _subtleBorder,
                width: (_voiceStepCompleted || _listening) ? 1.8 : 1.1,
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: _dark ? 0.20 : 0.05),
                  blurRadius: 14,
                  offset: const Offset(0, 5),
                ),
              ],
            ),
            child: Column(
              children: [
                Row(
                  children: [
                    Icon(
                      _voiceStepCompleted
                          ? Icons.verified_rounded
                          : Icons.record_voice_over_rounded,
                      size: 16,
                      color: _voiceStepCompleted ? emerald : orange,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        _isId
                            ? 'Ucapkan sambungan Ayat ${step.nextAyah} (${_voiceMatchedWords.length}/$targetCount kata)'
                            : 'Recite Ayah ${step.nextAyah} (${_voiceMatchedWords.length}/$targetCount words)',
                        style: TextStyle(
                          color: _voiceStepCompleted ? emerald : _inkSecondary,
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Directionality(
                  textDirection: TextDirection.rtl,
                  child: Wrap(
                    alignment: WrapAlignment.center,
                    spacing: 8,
                    runSpacing: 10,
                    children: List.generate(targetCount, (i) {
                      final matched = _voiceMatchedWords.contains(i);
                      final wrong = _voiceWrongWords.contains(i);
                      final hinted = _voiceHintedWords.contains(i);
                      final revealed =
                          matched || wrong || hinted || _voiceStepCompleted;
                      return HafizWordBounceChip(
                        matched: matched && !wrong,
                        child: GestureDetector(
                          onTap: () {
                            HapticFeedback.selectionClick();
                            setState(() {
                              _voiceStepUsedHint = true;
                              _voiceHintedWords.add(i);
                            });
                            unawaited(
                              _audio.playWord(
                                surah: widget.surah,
                                ayah: step.nextAyah,
                                wordIndex: i,
                                endWordIndex: i,
                              ),
                            );
                          },
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 180),
                            padding: const EdgeInsets.symmetric(
                                horizontal: 11, vertical: 6),
                            decoration: BoxDecoration(
                              color: wrong
                                  ? const Color(0xFFEF4444).withValues(
                                      alpha: _dark ? 0.28 : 0.16)
                                  : matched
                                      ? emerald.withValues(
                                          alpha: _dark ? 0.28 : 0.16)
                                      : hinted
                                          ? const Color(0xFFF59E0B).withValues(
                                              alpha: _dark ? 0.22 : 0.15)
                                          : (_dark
                                              ? Colors.white
                                                  .withValues(alpha: 0.08)
                                              : const Color(0xFFF1F5F9)),
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                color: wrong
                                    ? const Color(0xFFEF4444)
                                    : matched
                                        ? emerald
                                        : hinted
                                            ? const Color(0xFFF59E0B)
                                            : _subtleBorder,
                                width: (wrong || matched) ? 1.5 : 1.0,
                              ),
                            ),
                            child: Text(
                              revealed ? step.nextWords[i] : '••••',
                              style: TextStyle(
                                fontFamily: revealed ? 'HafsSmart' : null,
                                fontFamilyFallback: const [
                                  'AmiriQuran',
                                  'Amiri',
                                ],
                                color: revealed
                                    ? (wrong
                                        ? (_dark
                                            ? const Color(0xFFFCA5A5)
                                            : const Color(0xFFB91C1C))
                                        : matched
                                            ? (_dark
                                                ? const Color(0xFF6EE7B7)
                                                : const Color(0xFF065F46))
                                            : _inkPrimary)
                                    : _inkMuted.withValues(alpha: 0.6),
                                fontSize: revealed ? 27 : 18,
                                height: revealed ? 1.7 : 1.35,
                              ),
                            ),
                          ),
                        ),
                      );
                    }),
                  ),
                ),
                if (!_rabtFullAyahTarget &&
                    step.nextWords.length > targetCount) ...[
                  const SizedBox(height: 8),
                  Text(
                    _isId
                        ? '... (cukup 3 kata pembuka Ayat ${step.nextAyah})'
                        : '... (first 3 opening words of Ayah ${step.nextAyah})',
                    style: TextStyle(
                      color: _inkMuted,
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
                if (_voiceStatusMsg != null || _talqinHintArabic != null) ...[
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 12, vertical: 8),
                    decoration: BoxDecoration(
                      color: (_voiceStepCompleted ? emerald : orange)
                          .withValues(alpha: _dark ? 0.20 : 0.10),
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
                                _voiceStatusMsg ?? '💡 Bisikan Talqin:',
                                style: TextStyle(
                                  color: _inkPrimary,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              Directionality(
                                textDirection: TextDirection.rtl,
                                child: Text(
                                  _talqinHintArabic!,
                                  style: TextStyle(
                                    fontFamily: 'HafsSmart',
                                    fontFamilyFallback: const [
                                      'AmiriQuran',
                                      'Amiri',
                                    ],
                                    color: _dark
                                        ? const Color(0xFFFDBA74)
                                        : orange,
                                    fontSize: 21,
                                    height: 1.5,
                                  ),
                                ),
                              ),
                            ],
                          )
                        : Text(
                            _voiceStatusMsg!,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: _inkPrimary,
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                  ),
                ],
                if (_listening) ...[
                  const SizedBox(height: 10),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: LinearProgressIndicator(
                      value: _liveMicLevel.clamp(0.06, 1.0),
                      minHeight: 5,
                      backgroundColor: _subtleBorder.withValues(alpha: 0.35),
                      valueColor: AlwaysStoppedAnimation<Color>(
                        _voiceStepCompleted ? emerald : orange,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 12),

          // Helper Buttons: Intip 1 Kata | Dengar Sambungan | Lewati
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: _inkPrimary,
                    backgroundColor: _cardSurface,
                    side: BorderSide(color: _subtleBorder),
                    padding: const EdgeInsets.symmetric(vertical: 11),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  onPressed: _peekNextVoiceRabtWord,
                  icon: const Icon(Icons.visibility_outlined, size: 17),
                  label: Text(
                    _isId ? 'Intip 1 Kata' : 'Hint Word',
                    style: const TextStyle(
                        fontSize: 11.8, fontWeight: FontWeight.w800),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: _inkPrimary,
                    backgroundColor: _cardSurface,
                    side: BorderSide(color: _subtleBorder),
                    padding: const EdgeInsets.symmetric(vertical: 11),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  onPressed: () {
                    HapticFeedback.selectionClick();
                    setState(() => _voiceStepUsedHint = true);
                    unawaited(
                      _audio.play(
                        surah: widget.surah,
                        ayah: step.nextAyah,
                        continuous: false,
                      ),
                    );
                  },
                  icon: const Icon(Icons.volume_up_rounded, size: 17),
                  label: Text(
                    _isId ? 'Dengar Ayat' : 'Play Ayah',
                    style: const TextStyle(
                        fontSize: 11.8, fontWeight: FontWeight.w800),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              IconButton.filledTonal(
                tooltip: _isId ? 'Lewati sambungan ini' : 'Skip transition',
                onPressed: () => unawaited(_skipCurrentVoiceRabtStep()),
                icon: const Icon(Icons.skip_next_rounded),
              ),
            ],
          ),
          const SizedBox(height: 10),

          // Primary Real-Time AI Status Action Button (or Next if completed)
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: _listening ? emerald : orange,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 15),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(18),
                    ),
                  ),
                  onPressed: _startingMic ? null : _toggleVoiceRabt,
                  icon: Icon(
                    _listening ? Icons.graphic_eq_rounded : Icons.mic_rounded,
                    size: 22,
                  ),
                  label: Text(
                    _startingMic
                        ? (_isId ? 'Menyiapkan AI...' : 'Starting AI...')
                        : _listening
                            ? (_isId
                                ? 'AI Aktif • Sambung Langsung (Jeda)'
                                : 'Live AI • Recite Now (Pause)')
                            : (_isId
                                ? 'Aktifkan AI Sambung Ayat'
                                : 'Enable Voice Sambung (AI)'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontWeight: FontWeight.w900,
                      fontSize: 14,
                    ),
                  ),
                ),
              ),
              if (_voiceStepCompleted) ...[
                const SizedBox(width: 8),
                FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: emerald,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(
                        horizontal: 16, vertical: 15),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(18),
                    ),
                  ),
                  onPressed: () => unawaited(_advanceRabtStep()),
                  child: Text(
                    _isId ? 'Lanjut →' : 'Next →',
                    style: const TextStyle(fontWeight: FontWeight.w900),
                  ),
                ),
              ],
            ],
          ),
        ] else ...[
          // ── 4B. MULTIPLE CHOICE FALLBACK PANEL ──
          Text(
            _isId
                ? 'Pilih sambungan awal Ayat ${step.nextAyah}:'
                : 'Pick the opening of Ayah ${step.nextAyah}:',
            style: TextStyle(
              color: _inkSecondary,
              fontSize: 12.2,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 9),

          for (final choice in step.choices) ...[
            Builder(
              builder: (_) {
                final answered = _rabtWasCorrect != null;
                final isRight = choice == step.correctOpening;
                final isPicked = choice == _selectedRabtChoice;
                Color bg = _cardSurface;
                Color border = _subtleBorder;
                if (answered) {
                  if (isRight) {
                    bg = emerald.withValues(alpha: _dark ? 0.28 : 0.16);
                    border = emerald;
                  } else if (isPicked) {
                    bg = const Color(0xFFEF4444)
                        .withValues(alpha: _dark ? 0.28 : 0.14);
                    border = const Color(0xFFEF4444);
                  }
                }
                return Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(16),
                    onTap: answered ? null : () => _pickRabtChoice(choice),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                      decoration: BoxDecoration(
                        color: bg,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: border, width: 1.4),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black
                                .withValues(alpha: _dark ? 0.16 : 0.04),
                            blurRadius: 8,
                            offset: const Offset(0, 3),
                          ),
                        ],
                      ),
                      child: Directionality(
                        textDirection: TextDirection.rtl,
                        child: Text(
                          '$choice ...',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: _inkPrimary,
                            fontSize: 23,
                            height: 1.5,
                            fontFamily: 'HafsSmart',
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ],

          if (_rabtWasCorrect != null) ...[
            const SizedBox(height: 6),
            FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor:
                    _rabtWasCorrect! ? emerald : const Color(0xFFF59E0B),
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
              ),
              onPressed: () => unawaited(_advanceRabtStep()),
              icon: Icon(
                _rabtIndex + 1 < _rabtSteps.length
                    ? Icons.arrow_forward_rounded
                    : Icons.check_circle_rounded,
                size: 19,
              ),
              label: Text(
                _rabtIndex + 1 < _rabtSteps.length
                    ? (_isId ? 'Sambungan Berikutnya' : 'Next Transition')
                    : (_isId ? 'Selesai Latihan Sambung' : 'Finish Drill'),
                style: const TextStyle(fontWeight: FontWeight.w900),
              ),
            ),
          ],
        ],
      ],
    );
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // REUSABLE COLORFUL UI PARTS
  // ═══════════════════════════════════════════════════════════════════════════

  Widget _modeSwitchTab({
    required bool selected,
    required IconData icon,
    required String label,
    required Color activeColor,
    required VoidCallback onTap,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 170),
        padding: const EdgeInsets.symmetric(vertical: 9),
        decoration: BoxDecoration(
          color: selected ? activeColor : Colors.transparent,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 16, color: selected ? Colors.white : _inkMuted),
            const SizedBox(width: 5),
            Text(
              label,
              style: TextStyle(
                color: selected ? Colors.white : _inkSecondary,
                fontSize: 12.2,
                fontWeight: FontWeight.w800,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _miniPill({
    required bool active,
    required IconData icon,
    required String label,
    required Color color,
    required VoidCallback onTap,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6.5),
        decoration: BoxDecoration(
          color: active
              ? color.withValues(alpha: _dark ? 0.25 : 0.15)
              : _cardSurface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: active ? color : _subtleBorder,
            width: active ? 1.3 : 1.0,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 14, color: active ? color : _inkMuted),
            const SizedBox(width: 4),
            Text(
              label,
              style: TextStyle(
                color: active ? (_dark ? Colors.white : color) : _inkSecondary,
                fontSize: 11.2,
                fontWeight: FontWeight.w800,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _qariCuePill({
    String label = 'Qori',
    required VoidCallback onTap,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
        decoration: BoxDecoration(
          color: const Color(0xFFF59E0B)
              .withValues(alpha: _dark ? 0.22 : 0.16),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.volume_up_rounded,
              color: Color(0xFFD97706),
              size: 15,
            ),
            const SizedBox(width: 4),
            Text(
              label,
              style: TextStyle(
                color: _dark
                    ? const Color(0xFFFDE68A)
                    : const Color(0xFFB45309),
                fontSize: 11.2,
                fontWeight: FontWeight.w800,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _levelChip(int level, String label, Color accent) {
    final sel = _clozeLevel == level;
    return ChoiceChip(
      label: Text(
        label,
        style: TextStyle(
          color: sel ? Colors.white : _inkSecondary,
          fontSize: 11.2,
          fontWeight: FontWeight.w800,
        ),
      ),
      selected: sel,
      selectedColor: accent,
      backgroundColor: _cardSurface,
      side: BorderSide(color: sel ? accent : _subtleBorder),
      onSelected: (_) {
        setState(() => _clozeLevel = level);
        _buildClozeSteps();
      },
    );
  }

  Widget _buildClozeWordChip({
    required String word,
    required bool isTarget,
    required bool isHidden,
    required bool revealed,
  }) {
    if (!isHidden || (revealed && isTarget)) {
      return Container(
        padding: isTarget
            ? const EdgeInsets.symmetric(horizontal: 8, vertical: 2)
            : EdgeInsets.zero,
        decoration: isTarget
            ? BoxDecoration(
                color: const Color(0xFF10B981)
                    .withValues(alpha: _dark ? 0.26 : 0.16),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xFF10B981)),
              )
            : null,
        child: Text(
          word,
          style: TextStyle(
            color: _inkPrimary,
            fontSize: 25,
            height: 1.55,
            fontFamily: 'HafsSmart',
          ),
        ),
      );
    }

    if (isTarget) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 5),
        decoration: BoxDecoration(
          color: const Color(0xFFF59E0B)
              .withValues(alpha: _dark ? 0.25 : 0.18),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: const Color(0xFFF59E0B), width: 1.6),
        ),
        child: const Text(
          '؟',
          style: TextStyle(
            color: Color(0xFFD97706),
            fontSize: 22,
            fontWeight: FontWeight.w900,
          ),
        ),
      );
    }

    return Container(
      width: 44,
      height: 28,
      margin: const EdgeInsets.symmetric(vertical: 5),
      decoration: BoxDecoration(
        color: _dark
            ? Colors.white.withValues(alpha: 0.10)
            : const Color(0xFFE2E8F0),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: _subtleBorder),
      ),
    );
  }

  Widget _emptyBox(String msg) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: _cardSurface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: _subtleBorder),
      ),
      child: Text(
        msg,
        textAlign: TextAlign.center,
        style: TextStyle(color: _inkMuted, fontSize: 13),
      ),
    );
  }

  Widget _finishCard({
    required String title,
    required int scorePct,
    required Color accent,
    required String detail,
    required VoidCallback onRetry,
  }) {
    final col = scorePct >= 80
        ? const Color(0xFF10B981)
        : (scorePct >= 60 ? const Color(0xFFF59E0B) : accent);
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: _cardSurface,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: col.withValues(alpha: 0.45), width: 1.5),
        boxShadow: [
          BoxShadow(
            color: col.withValues(alpha: _dark ? 0.20 : 0.12),
            blurRadius: 18,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        children: [
          if (scorePct >= 45)
            HafizResultsCelebrationBanner(
              scorePercent: scorePct,
              isId: _isId,
            )
          else
            Icon(Icons.emoji_events_rounded, color: col, size: 42),
          const SizedBox(height: 8),
          Text(
            title,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: _inkPrimary,
              fontSize: 16.5,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            '$scorePct%',
            style: TextStyle(
              color: col,
              fontSize: 40,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            detail,
            textAlign: TextAlign.center,
            style: TextStyle(color: _inkSecondary, fontSize: 12.5),
          ),
          const SizedBox(height: 16),
          FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFF10B981),
              foregroundColor: Colors.white,
              padding:
                  const EdgeInsets.symmetric(horizontal: 20, vertical: 13),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
            ),
            onPressed: onRetry,
            icon: const Icon(Icons.refresh_rounded, size: 18),
            label: Text(
              _isId ? 'Ulangi Latihan' : 'Practice Again',
              style: const TextStyle(fontWeight: FontWeight.w900),
            ),
          ),
        ],
      ),
    );
  }
}
