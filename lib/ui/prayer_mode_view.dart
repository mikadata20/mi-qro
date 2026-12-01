import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/app_state.dart';
import '../core/highlighting_controller.dart';
import '../core/platform_utils.dart';
import '../core/prayer_flow_models.dart';
import 'prayer_flow_setup_sheet.dart';

enum _PrayerPhase {
  fatihah,
  aminPause,
  surah,
  ayahPause,
  rakaatPause,
  finished,
}

enum _PrayerOrientationPref {
  auto,
  portrait,
  landscape,
}

/// Portrait & Landscape Prayer / Sholat Mode for Imam Sholat.
///
/// Displays one ayah at a time with word-by-word backlight tracking,
/// dynamic font scaling + auto-scroll for long ayahs, OLED anti-glare dark mode,
/// configurable inter-ayah countdown pauses with auto-sambung across ayahs and
/// surahs, and an optional Rakaat Flow state machine (Al-Fatihah -> Chosen Surah
/// range -> Inter-rakaat pause with ASR gate / Auto-Wake -> Next Rakaat).
class PrayerModeView extends StatefulWidget {
  final HighlightingController controller;
  final bool isRecording;
  final VoidCallback onToggleRecord;
  final VoidCallback onSelectSurahTap;
  final VoidCallback onExit;

  const PrayerModeView({
    super.key,
    required this.controller,
    required this.isRecording,
    required this.onToggleRecord,
    required this.onSelectSurahTap,
    required this.onExit,
  });

  @override
  State<PrayerModeView> createState() => _PrayerModeViewState();
}

class _PrayerModeViewState extends State<PrayerModeView>
    with SingleTickerProviderStateMixin {
  final ScrollController _scrollController = ScrollController();
  late final AnimationController _waveController;
  Timer? _recTimer;
  int _recSeconds = 0;

  // Local dark/light toggle (defaults to true = OLED black for anti-glare)
  bool _localDark = true;
  // Subtle / dimmed controls mode during recitation
  bool _subtleControls = false;

  // Locked surah/ayah when Auto Next is OFF (or while Flow targets a verse)
  int _lockedSurah = 1;
  int _lockedAyah = 1;
  int _lastWordScrollKey = -1;

  // ── Rakaat Flow & Inter-Ayah Countdown State Machine ────────────────────────
  _PrayerOrientationPref _orientationPref = _PrayerOrientationPref.auto;
  int _currentRakaatIndex = 0;
  _PrayerPhase _phase = _PrayerPhase.fatihah;
  _PrayerPhase _phaseBeforeAyahPause = _PrayerPhase.surah;
  int _pendingNextSurah = 1;
  int _pendingNextAyah = 1;
  bool _pendingIsSurahTransition = false;
  Timer? _pauseTimer;
  int _pauseRemainingSeconds = 0;
  int _pauseElapsedSeconds = 0;
  int _pauseTotalSeconds = 0;
  bool _autoWakeListeningActive = false;
  bool _isTransitioningPhase = false;
  int _transitionGuardEpoch = 0;

  // Brief DND tip banner on entering Prayer Mode
  bool _showDndTip = true;
  Timer? _dndTipTimer;

  PrayerFlowConfig get _flow => AppState.instance.prayerFlowConfig;
  bool get _flowActive => _flow.enabled;

  RakaatConfig _rakaatAt(int index) {
    final list = _flow.rakaats;
    if (list.isEmpty) return const RakaatConfig();
    return list[index.clamp(0, list.length - 1)];
  }

  RakaatConfig get _currentRakaat => _rakaatAt(_currentRakaatIndex);

  void _applyOrientationPref(_PrayerOrientationPref pref) {
    _orientationPref = pref;
    if (PlatformCapabilities.isWeb || PlatformCapabilities.isDesktop) return;
    switch (pref) {
      case _PrayerOrientationPref.auto:
        SystemChrome.setPreferredOrientations([
          DeviceOrientation.portraitUp,
          DeviceOrientation.landscapeLeft,
          DeviceOrientation.landscapeRight,
        ]);
        break;
      case _PrayerOrientationPref.portrait:
        SystemChrome.setPreferredOrientations([
          DeviceOrientation.portraitUp,
        ]);
        break;
      case _PrayerOrientationPref.landscape:
        SystemChrome.setPreferredOrientations([
          DeviceOrientation.landscapeLeft,
          DeviceOrientation.landscapeRight,
        ]);
        break;
    }
  }

  @override
  void initState() {
    super.initState();
    _lockedSurah = widget.controller.targetSurah > 0
        ? widget.controller.targetSurah
        : AppState.instance.lastSurah;
    _lockedAyah =
        widget.controller.activeAyah.value ?? AppState.instance.lastAyah;

    _waveController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    );
    if (widget.isRecording) {
      _waveController.repeat();
      _startRecTimer();
    }

    if (!PlatformCapabilities.isWeb && !PlatformCapabilities.isDesktop) {
      _applyOrientationPref(_PrayerOrientationPref.auto);
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    }

    AppState.instance.onPrayerAutoWakeTranscript = _handleAutoWakeTranscript;
    AppState.instance.prayerFlowConfigNotifier
        .addListener(_onFlowConfigChanged);
    widget.controller.addListener(_onControllerChanged);
    widget.controller.activeAyah.addListener(_onControllerChanged);

    _dndTipTimer = Timer(const Duration(seconds: 6), () {
      if (mounted && _showDndTip) {
        setState(() => _showDndTip = false);
      }
    });

    if (_flowActive) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _flowActive) {
          _restartFlowFromBeginning();
        }
      });
    } else {
      _phase = _PrayerPhase.surah;
      AppState.instance.setPrayerAsrGate(paused: false);
    }
  }

  @override
  void didUpdateWidget(PrayerModeView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isRecording && !oldWidget.isRecording) {
      _recSeconds = 0;
      _waveController.repeat();
      _startRecTimer();
      if (_flowActive && _phase == _PrayerPhase.finished) {
        _restartFlowFromBeginning();
      } else if (_flowActive && _phase == _PrayerPhase.rakaatPause) {
        AppState.instance.setPrayerAsrGate(
          paused: !_autoWakeListeningActive,
          autoWakeListening: _autoWakeListeningActive,
        );
      } else if (_phase == _PrayerPhase.aminPause ||
          _phase == _PrayerPhase.ayahPause) {
        AppState.instance.setPrayerAsrGate(paused: true);
      }
    } else if (!widget.isRecording && oldWidget.isRecording) {
      _waveController.stop();
      _recTimer?.cancel();
      _recTimer = null;
      if (_subtleControls) {
        setState(() => _subtleControls = false);
      }
    }
  }

  void _onFlowConfigChanged() {
    if (!mounted) return;
    if (!_flowActive && _phase != _PrayerPhase.ayahPause) {
      _pauseTimer?.cancel();
      _pauseTimer = null;
      _autoWakeListeningActive = false;
      _phase = _PrayerPhase.surah;
      AppState.instance.setPrayerAsrGate(paused: false);
    }
    setState(() {});
  }

  void _startRecTimer() {
    _recTimer?.cancel();
    _recTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted && widget.isRecording) {
        setState(() => _recSeconds++);
      }
    });
  }

  // ── Rakaat Flow State Machine Actions ─────────────────────────────────────

  void _restartFlowFromBeginning() {
    final r0 = _rakaatAt(0);
    final initialPhase =
        r0.includeFatihah ? _PrayerPhase.fatihah : _PrayerPhase.surah;
    _enterReadingPhase(0, initialPhase);
  }

  /// Retargets the ASR controller reliably across both same-surah and cross-surah
  /// transitions so Auto-Sambung never races with async surah loading.
  Future<void> _switchToVerse(
    int targetSurah,
    int targetAyah, {
    required bool clearSurah,
  }) async {
    _lockedSurah = targetSurah;
    _lockedAyah = targetAyah;
    _lastWordScrollKey = -1;

    _isTransitioningPhase = true;
    final int epoch = ++_transitionGuardEpoch;

    final bool switchingSurah = widget.controller.targetSurah != targetSurah;
    if (switchingSurah) {
      AppState.instance.setPrayerAsrGate(paused: true, autoWakeListening: false);
      await widget.controller.setTargetSurah(
        targetSurah,
        preserveOtherSurahStates: false,
        clearTargetSurah: clearSurah,
      );
      if (!mounted || _transitionGuardEpoch != epoch) return;
    } else if (clearSurah) {
      widget.controller.clearHighlightsForSurah(targetSurah);
    }

    widget.controller.setManualAyah(targetSurah, targetAyah);
    AppState.instance.setPrayerAsrGate(paused: false, autoWakeListening: false);
    AppState.instance.requestPrayerAsrReset();
    if (widget.isRecording) {
      widget.controller.startRecordingSession();
    }

    if (_scrollController.hasClients) {
      _scrollController.jumpTo(0);
    }
    if (mounted) {
      setState(() {});
    }

    Future<void>.delayed(const Duration(milliseconds: 450), () {
      if (mounted && _transitionGuardEpoch == epoch) {
        _isTransitioningPhase = false;
      }
    });
  }

  void _enterReadingPhase(int rakaatIndex, _PrayerPhase phase) {
    _pauseTimer?.cancel();
    _pauseTimer = null;
    _autoWakeListeningActive = false;

    final int clampedIdx = rakaatIndex.clamp(0, _flow.rakaatCount - 1);
    final RakaatConfig r = _rakaatAt(clampedIdx);
    final int targetSurah =
        phase == _PrayerPhase.fatihah ? 1 : r.surahNumber;
    final int targetAyah =
        phase == _PrayerPhase.fatihah ? 1 : r.startAyah;

    _currentRakaatIndex = clampedIdx;
    _phase = phase;

    // Clean highlights (critical when re-reading Al-Fatihah in Rakaat 2/3/4
    // or switching to a new surah) and await cross-surah retargeting.
    unawaited(
      _switchToVerse(
        targetSurah,
        targetAyah,
        clearSurah: true,
      ),
    );
  }

  void _startAyahPause({
    required int nextSurah,
    required int nextAyah,
    required bool isSurahTransition,
    required int delaySeconds,
    required _PrayerPhase returnPhase,
  }) {
    if (delaySeconds <= 0) {
      _phase = returnPhase;
      unawaited(
        _switchToVerse(
          nextSurah,
          nextAyah,
          clearSurah: isSurahTransition,
        ),
      );
      return;
    }

    _pauseTimer?.cancel();
    _autoWakeListeningActive = false;
    _phaseBeforeAyahPause = returnPhase;
    _pendingNextSurah = nextSurah;
    _pendingNextAyah = nextAyah;
    _pendingIsSurahTransition = isSurahTransition;
    _phase = _PrayerPhase.ayahPause;
    _pauseTotalSeconds = delaySeconds;
    _pauseRemainingSeconds = delaySeconds;
    _pauseElapsedSeconds = 0;

    // Pause ASR during countdown so trailing breath/echo doesn't misfire
    AppState.instance.setPrayerAsrGate(paused: true, autoWakeListening: false);
    AppState.instance.requestPrayerAsrReset();

    _pauseTimer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted || _phase != _PrayerPhase.ayahPause) {
        t.cancel();
        return;
      }
      _pauseElapsedSeconds++;
      _pauseRemainingSeconds = (_pauseRemainingSeconds - 1).clamp(0, 999);
      if (_pauseRemainingSeconds <= 0) {
        t.cancel();
        _completeAyahPause();
      } else {
        setState(() {});
      }
    });

    if (mounted) setState(() {});
  }

  void _completeAyahPause() {
    _pauseTimer?.cancel();
    _pauseTimer = null;
    _autoWakeListeningActive = false;
    _phase = _flowActive ? _phaseBeforeAyahPause : _PrayerPhase.surah;
    unawaited(
      _switchToVerse(
        _pendingNextSurah,
        _pendingNextAyah,
        clearSurah: _pendingIsSurahTransition,
      ),
    );
  }

  void _startAminPause() {
    final int delay = _flow.aminDelaySeconds;
    if (delay <= 0) {
      _enterReadingPhase(_currentRakaatIndex, _PrayerPhase.surah);
      return;
    }

    _pauseTimer?.cancel();
    _autoWakeListeningActive = false;
    _phase = _PrayerPhase.aminPause;
    _pauseTotalSeconds = delay;
    _pauseRemainingSeconds = delay;
    _pauseElapsedSeconds = 0;

    // Pause ASR during "Aamiin" so makmum/imam voices don't misfire Surah words
    AppState.instance.setPrayerAsrGate(paused: true, autoWakeListening: false);
    AppState.instance.requestPrayerAsrReset();

    _pauseTimer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted || _phase != _PrayerPhase.aminPause) {
        t.cancel();
        return;
      }
      _pauseElapsedSeconds++;
      _pauseRemainingSeconds = (_pauseRemainingSeconds - 1).clamp(0, 999);
      if (_pauseRemainingSeconds <= 0) {
        t.cancel();
        _enterReadingPhase(_currentRakaatIndex, _PrayerPhase.surah);
      } else {
        setState(() {});
      }
    });

    if (mounted) setState(() {});
  }

  void _onRakaatReadingCompleted() {
    if (_currentRakaatIndex + 1 >= _flow.rakaatCount) {
      _enterFinishedPhase();
    } else {
      _startRakaatPause();
    }
  }

  void _startRakaatPause() {
    _pauseTimer?.cancel();
    _autoWakeListeningActive = false;
    _phase = _PrayerPhase.rakaatPause;

    final int total = _flow.delayAfterRakaat(_currentRakaatIndex);
    _pauseTotalSeconds = total;
    _pauseRemainingSeconds = total;
    _pauseElapsedSeconds = 0;

    // Immediately pause ASR so Takbir / Tasbih / Sami'allahu never corrupt state
    AppState.instance.setPrayerAsrGate(paused: true, autoWakeListening: false);
    AppState.instance.requestPrayerAsrReset();

    if (_flow.transitionMode != PrayerTransitionMode.manual) {
      _pauseTimer = Timer.periodic(const Duration(seconds: 1), (t) {
        if (!mounted || _phase != _PrayerPhase.rakaatPause) {
          t.cancel();
          return;
        }
        _pauseElapsedSeconds++;
        _pauseRemainingSeconds = (_pauseRemainingSeconds - 1).clamp(0, 9999);

        // In Auto-Wake mode, once silent guard has elapsed, open voice wake listener
        if (_flow.transitionMode == PrayerTransitionMode.autoWake &&
            !_autoWakeListeningActive &&
            _pauseElapsedSeconds >= _flow.autoWakeGuardSeconds) {
          _autoWakeListeningActive = true;
          AppState.instance.requestPrayerAsrReset();
          AppState.instance.setPrayerAsrGate(
            paused: false,
            autoWakeListening: true,
          );
        }

        if (_pauseRemainingSeconds <= 0) {
          t.cancel();
          _advanceToNextRakaat();
        } else {
          setState(() {});
        }
      });
    }

    if (mounted) setState(() {});
  }

  void _handleAutoWakeTranscript(String rawText) {
    if (!mounted ||
        !_flowActive ||
        _phase != _PrayerPhase.rakaatPause ||
        !_autoWakeListeningActive) {
      return;
    }
    if (PrayerFlowHelper.matchesFatihahOpening(rawText)) {
      _advanceToNextRakaat();
    }
  }

  void _addPauseSeconds(int extra) {
    if (_phase != _PrayerPhase.rakaatPause &&
        _phase != _PrayerPhase.aminPause &&
        _phase != _PrayerPhase.ayahPause) {
      return;
    }
    setState(() {
      _pauseRemainingSeconds += extra;
      _pauseTotalSeconds += extra;
    });
  }

  void _advanceToNextRakaat() {
    final int nextIndex = _currentRakaatIndex + 1;
    if (nextIndex >= _flow.rakaatCount) {
      _enterFinishedPhase();
      return;
    }
    final RakaatConfig nextR = _rakaatAt(nextIndex);
    final nextPhase =
        nextR.includeFatihah ? _PrayerPhase.fatihah : _PrayerPhase.surah;
    _enterReadingPhase(nextIndex, nextPhase);
  }

  void _enterFinishedPhase() {
    _pauseTimer?.cancel();
    _pauseTimer = null;
    _autoWakeListeningActive = false;
    _phase = _PrayerPhase.finished;
    AppState.instance.setPrayerAsrGate(paused: true, autoWakeListening: false);
    AppState.instance.requestPrayerAsrReset();
    if (mounted) setState(() {});
  }

  bool _isAyahFinishedInController(int surah, int ayah) {
    if (widget.controller.completedAyahsFor(surah).contains(ayah)) {
      return true;
    }
    final verse = widget.controller.repository.getVerse(surah, ayah);
    if (verse != null && verse.uthmaniWords.isNotEmpty) {
      final int lastIdx = verse.uthmaniWords.length - 1;
      if (widget.controller.isWordRead(ayah, lastIdx, surah: surah)) {
        return true;
      }
    }
    return false;
  }

  void _onControllerChanged() {
    if (!mounted) return;

    if (_flowActive) {
      // Ignore controller ticks while paused or finished
      if (_phase == _PrayerPhase.aminPause ||
          _phase == _PrayerPhase.ayahPause ||
          _phase == _PrayerPhase.rakaatPause ||
          _phase == _PrayerPhase.finished) {
        return;
      }

      if (_isTransitioningPhase) {
        // Release guard early once controller catches up to our target
        if (widget.controller.targetSurah == _lockedSurah &&
            widget.controller.activeAyah.value == _lockedAyah) {
          _isTransitioningPhase = false;
        } else {
          return;
        }
      }

      final RakaatConfig r = _currentRakaat;
      final int expectedSurah =
          _phase == _PrayerPhase.fatihah ? 1 : r.surahNumber;
      final int startAyah =
          _phase == _PrayerPhase.fatihah ? 1 : r.startAyah;
      final int endAyah =
          _phase == _PrayerPhase.fatihah ? 7 : r.endAyah;

      if (AppState.instance.prayerAutoNext &&
          widget.controller.targetSurah == expectedSurah) {
        final int? ctrlAyah = widget.controller.activeAyah.value;

        // Check if current section reached or crossed its configured endAyah
        final bool crossedEnd = ctrlAyah != null && ctrlAyah > endAyah;
        final bool finishedEnd = _lockedAyah >= endAyah &&
            _isAyahFinishedInController(expectedSurah, endAyah);

        if (crossedEnd || finishedEnd) {
          if (_phase == _PrayerPhase.fatihah) {
            if (r.hasSurah) {
              _startAminPause();
            } else {
              _onRakaatReadingCompleted();
            }
          } else {
            _onRakaatReadingCompleted();
          }
          return;
        }

        // Check inter-ayah completion for smooth Auto-Sambung & optional countdown
        if (_lockedAyah < endAyah) {
          final bool finishedCurrent =
              _isAyahFinishedInController(expectedSurah, _lockedAyah) ||
                  (ctrlAyah != null && ctrlAyah > _lockedAyah);
          if (finishedCurrent) {
            final int nextAyah = (ctrlAyah != null && ctrlAyah > _lockedAyah
                    ? ctrlAyah
                    : _lockedAyah + 1)
                .clamp(startAyah, endAyah);
            if (_flow.interAyahDelaySeconds > 0) {
              _startAyahPause(
                nextSurah: expectedSurah,
                nextAyah: nextAyah,
                isSurahTransition: false,
                delaySeconds: _flow.interAyahDelaySeconds,
                returnPhase: _phase,
              );
              return;
            } else {
              _lockedSurah = expectedSurah;
              _lockedAyah = nextAyah;
              if (ctrlAyah != nextAyah) {
                widget.controller.setManualAyah(expectedSurah, nextAyah);
              }
            }
          } else if (ctrlAyah != null) {
            _lockedSurah = expectedSurah;
            _lockedAyah = ctrlAyah.clamp(startAyah, endAyah);
          }
        }
      }

      setState(() {});
      return;
    }

    // ── Free Prayer Mode ────────────────────────────────────────────────────
    if (_phase == _PrayerPhase.ayahPause) {
      return;
    }

    if (_isTransitioningPhase) {
      if (widget.controller.targetSurah == _lockedSurah &&
          widget.controller.activeAyah.value == _lockedAyah) {
        _isTransitioningPhase = false;
      } else {
        return;
      }
    }

    final int ctrlSurah = widget.controller.targetSurah;
    final int? ctrlAyah = widget.controller.activeAyah.value;

    // Adopt external surah picks (e.g., user picked a surah via Surah selector)
    if (ctrlSurah > 0 && ctrlSurah != _lockedSurah) {
      _lockedSurah = ctrlSurah;
      _lockedAyah = (ctrlAyah ?? 1).clamp(1, QuranMetadata.getAyahCount(ctrlSurah));
      setState(() {});
      return;
    }

    if (AppState.instance.prayerAutoNext) {
      final int s = _lockedSurah;
      final int maxAyah = QuranMetadata.getAyahCount(s);
      final bool onLastAyah = _lockedAyah >= maxAyah;

      // Auto-Sambung across Surah boundary: show countdown then open next Surah!
      final bool reachedSurahEnd =
          (onLastAyah && _isAyahFinishedInController(s, maxAyah)) ||
              (ctrlAyah != null && ctrlAyah > maxAyah);
      if (reachedSurahEnd && s < QuranMetadata.maxSurah) {
        final int delay = _flow.interAyahDelaySeconds > 0
            ? _flow.interAyahDelaySeconds
            : (_flow.aminDelaySeconds > 0 ? _flow.aminDelaySeconds : 3);
        _startAyahPause(
          nextSurah: s + 1,
          nextAyah: 1,
          isSurahTransition: true,
          delaySeconds: delay,
          returnPhase: _PrayerPhase.surah,
        );
        return;
      }

      // Auto-Sambung between Ayahs within Surah (with optional countdown)
      if (!onLastAyah) {
        final bool finishedCurrent =
            _isAyahFinishedInController(s, _lockedAyah) ||
                (ctrlAyah != null && ctrlAyah > _lockedAyah);
        if (finishedCurrent) {
          final int nextAyah = (ctrlAyah != null && ctrlAyah > _lockedAyah
                  ? ctrlAyah
                  : _lockedAyah + 1)
              .clamp(1, maxAyah);
          if (_flow.interAyahDelaySeconds > 0) {
            _startAyahPause(
              nextSurah: s,
              nextAyah: nextAyah,
              isSurahTransition: false,
              delaySeconds: _flow.interAyahDelaySeconds,
              returnPhase: _PrayerPhase.surah,
            );
            return;
          } else {
            _lockedAyah = nextAyah;
            if (ctrlAyah != nextAyah) {
              widget.controller.setManualAyah(s, nextAyah);
            }
          }
        } else if (ctrlAyah != null) {
          _lockedAyah = ctrlAyah.clamp(1, maxAyah);
        }
      }
    }
    setState(() {});
  }

  @override
  void dispose() {
    AppState.instance.prayerFlowConfigNotifier
        .removeListener(_onFlowConfigChanged);
    AppState.instance.onPrayerAutoWakeTranscript = null;
    AppState.instance.setPrayerAsrGate(paused: false, autoWakeListening: false);
    widget.controller.removeListener(_onControllerChanged);
    widget.controller.activeAyah.removeListener(_onControllerChanged);
    _pauseTimer?.cancel();
    _dndTipTimer?.cancel();
    _recTimer?.cancel();
    _waveController.dispose();
    _scrollController.dispose();
    if (!PlatformCapabilities.isWeb && !PlatformCapabilities.isDesktop) {
      SystemChrome.setPreferredOrientations([
        DeviceOrientation.portraitUp,
      ]);
    }
    super.dispose();
  }

  (int surah, int ayah) _currentTarget() {
    if (_flowActive) {
      final RakaatConfig r = _currentRakaat;
      final int expectedSurah =
          _phase == _PrayerPhase.fatihah ? 1 : r.surahNumber;
      final int startAyah = _phase == _PrayerPhase.fatihah ? 1 : r.startAyah;
      final int endAyah = _phase == _PrayerPhase.fatihah ? 7 : r.endAyah;
      return (expectedSurah, _lockedAyah.clamp(startAyah, endAyah));
    }

    final int maxA = QuranMetadata.getAyahCount(_lockedSurah);
    return (_lockedSurah, _lockedAyah.clamp(1, maxA));
  }

  void _stepAyah(int delta) {
    if (_flowActive) {
      _stepInFlow(delta);
      return;
    }

    if (_phase == _PrayerPhase.ayahPause) {
      if (delta > 0) {
        _completeAyahPause();
      } else {
        _pauseTimer?.cancel();
        _pauseTimer = null;
        _phase = _PrayerPhase.surah;
        AppState.instance.setPrayerAsrGate(paused: false);
        setState(() {});
      }
      return;
    }

    final (s, a) = _currentTarget();
    final int maxAyahs = QuranMetadata.getAyahCount(s);
    int nextS = s;
    int nextA = a + delta;
    if (nextA < 1) {
      if (s > 1) {
        nextS = s - 1;
        nextA = QuranMetadata.getAyahCount(nextS);
      } else {
        nextA = 1;
      }
    } else if (nextA > maxAyahs) {
      if (s < 114) {
        nextS = s + 1;
        nextA = 1;
      } else {
        nextA = maxAyahs;
      }
    }
    unawaited(
      _switchToVerse(
        nextS,
        nextA,
        clearSurah: nextS != s,
      ),
    );
  }

  void _stepInFlow(int delta) {
    final RakaatConfig r = _currentRakaat;

    if (delta > 0) {
      if (_phase == _PrayerPhase.ayahPause) {
        _completeAyahPause();
        return;
      }
      if (_phase == _PrayerPhase.aminPause) {
        _enterReadingPhase(_currentRakaatIndex, _PrayerPhase.surah);
        return;
      }
      if (_phase == _PrayerPhase.rakaatPause) {
        _advanceToNextRakaat();
        return;
      }
      if (_phase == _PrayerPhase.finished) {
        return;
      }

      final (s, a) = _currentTarget();
      final int endAyah = _phase == _PrayerPhase.fatihah ? 7 : r.endAyah;
      if (a < endAyah) {
        _lockedSurah = s;
        _lockedAyah = a + 1;
        _lastWordScrollKey = -1;
        widget.controller.setManualAyah(s, a + 1);
        if (_scrollController.hasClients) _scrollController.jumpTo(0);
        setState(() {});
      } else {
        if (_phase == _PrayerPhase.fatihah) {
          if (r.hasSurah) {
            _startAminPause();
          } else {
            _onRakaatReadingCompleted();
          }
        } else {
          _onRakaatReadingCompleted();
        }
      }
      return;
    }

    // delta < 0 (Prev)
    if (_phase == _PrayerPhase.ayahPause) {
      _pauseTimer?.cancel();
      _pauseTimer = null;
      _phase = _phaseBeforeAyahPause;
      AppState.instance.setPrayerAsrGate(paused: false);
      setState(() {});
      return;
    }
    if (_phase == _PrayerPhase.aminPause) {
      _pauseTimer?.cancel();
      _phase = _PrayerPhase.fatihah;
      unawaited(_switchToVerse(1, 7, clearSurah: false));
      return;
    }
    if (_phase == _PrayerPhase.rakaatPause || _phase == _PrayerPhase.finished) {
      _pauseTimer?.cancel();
      _autoWakeListeningActive = false;
      final targetIdx = _phase == _PrayerPhase.finished
          ? _flow.rakaatCount - 1
          : _currentRakaatIndex;
      final targetR = _rakaatAt(targetIdx);
      final backPhase =
          targetR.hasSurah ? _PrayerPhase.surah : _PrayerPhase.fatihah;
      final backSurah = backPhase == _PrayerPhase.fatihah ? 1 : targetR.surahNumber;
      final backAyah = backPhase == _PrayerPhase.fatihah ? 7 : targetR.endAyah;
      _currentRakaatIndex = targetIdx;
      _phase = backPhase;
      unawaited(_switchToVerse(backSurah, backAyah, clearSurah: false));
      return;
    }

    final (s, a) = _currentTarget();
    final int startAyah = _phase == _PrayerPhase.fatihah ? 1 : r.startAyah;
    if (a > startAyah) {
      _lockedSurah = s;
      _lockedAyah = a - 1;
      _lastWordScrollKey = -1;
      widget.controller.setManualAyah(s, a - 1);
      if (_scrollController.hasClients) _scrollController.jumpTo(0);
      setState(() {});
    } else if (_phase == _PrayerPhase.surah && r.includeFatihah) {
      _phase = _PrayerPhase.fatihah;
      unawaited(_switchToVerse(1, 7, clearSurah: false));
    } else if (_currentRakaatIndex > 0) {
      final prevIdx = _currentRakaatIndex - 1;
      final prevR = _rakaatAt(prevIdx);
      final prevPhase =
          prevR.hasSurah ? _PrayerPhase.surah : _PrayerPhase.fatihah;
      final prevSurah = prevPhase == _PrayerPhase.fatihah ? 1 : prevR.surahNumber;
      final prevAyah = prevPhase == _PrayerPhase.fatihah ? 7 : prevR.endAyah;
      _currentRakaatIndex = prevIdx;
      _phase = prevPhase;
      unawaited(_switchToVerse(prevSurah, prevAyah, clearSurah: false));
    }
  }

  Future<void> _openFlowSetup() async {
    final PrayerFlowConfig? updated = await showPrayerFlowSetupDialog(
      context: context,
      controller: widget.controller,
      isDark: _localDark,
    );
    if (updated == null || !mounted) return;
    await AppState.instance.setPrayerFlowConfig(updated);
    if (!mounted) return;
    if (updated.enabled) {
      _restartFlowFromBeginning();
    } else {
      _pauseTimer?.cancel();
      _autoWakeListeningActive = false;
      AppState.instance.setPrayerAsrGate(paused: false);
      setState(() {});
    }
  }

  String _surahNameEn(int surah) {
    final meta = widget.controller.repository.surahMetadata;
    if (surah >= 1 && surah <= meta.length) {
      return meta[surah - 1].surahNameEn;
    }
    return widget.controller.repository.getVerse(surah, 1)?.surahNameEn ??
        'Surah $surah';
  }

  String _nextRakaatSummary(bool isId) {
    final int nextIdx = _currentRakaatIndex + 1;
    if (nextIdx >= _flow.rakaatCount) {
      return isId ? 'Tasyahud Akhir & Salam' : 'Final Tashahhud & Salam';
    }
    final nextR = _rakaatAt(nextIdx);
    final parts = <String>[];
    if (nextR.includeFatihah) parts.add('Al-Fatihah');
    if (nextR.hasSurah) {
      parts.add(
        '${_surahNameEn(nextR.surahNumber)} (${nextR.startAyah}–${nextR.endAyah})',
      );
    }
    return 'Rakaat ${nextIdx + 1}/${_flow.rakaatCount} • ${parts.join(' → ')}';
  }

  int _findActiveWordIndex(int surah, int ayah, int wordCount) {
    if (widget.controller.isAudioActive) {
      return widget.controller.audioWordIndex ?? 0;
    }
    for (int i = 0; i < wordCount; i++) {
      if (!widget.controller.isWordRead(ayah, i, surah: surah)) {
        return i;
      }
    }
    return wordCount > 0 ? wordCount - 1 : 0;
  }

  String _formatTimer(int seconds) {
    final m = (seconds ~/ 60).toString().padLeft(2, '0');
    final s = (seconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  double _computeDynamicFontSize(
    int wordCount,
    int charCount,
    double width,
    double height,
  ) {
    final bool isPortrait = height > width || width < 560;
    final double base = isPortrait
        ? (width * 0.095).clamp(28.0, 42.0)
        : (height * 0.14).clamp(36.0, 58.0);
    if (wordCount <= 6 && charCount <= 45) return base;
    if (wordCount <= 14 && charCount <= 110) {
      return (base * 0.84).clamp(26.0, isPortrait ? 36.0 : 46.0);
    }
    if (wordCount <= 28 && charCount <= 220) {
      return (base * 0.72).clamp(23.0, isPortrait ? 31.0 : 36.0);
    }
    return (base * 0.62).clamp(20.0, isPortrait ? 27.0 : 30.0);
  }

  @override
  Widget build(BuildContext context) {
    final app = AppState.instance;
    final bool isId = app.isIndonesian;

    final bool isAyahPause = _phase == _PrayerPhase.ayahPause;
    final bool isPauseOrFinished = isAyahPause ||
        (_flowActive &&
            (_phase == _PrayerPhase.aminPause ||
                _phase == _PrayerPhase.rakaatPause ||
                _phase == _PrayerPhase.finished));
    final bool useUltraDimBg = _flowActive &&
        (_phase == _PrayerPhase.rakaatPause ||
            _phase == _PrayerPhase.finished) &&
        _flow.dimScreenDuringPause;

    final (surah, ayah) = _currentTarget();
    final verse = widget.controller.repository.getVerse(surah, ayah);
    final words = verse?.uthmaniWords ?? const <String>[];
    final String surahAr =
        verse?.surahName ?? QuranMetadata.getSurahNameArabic(surah);
    final String surahEn = verse?.surahNameEn ?? _surahNameEn(surah);
    final int activeWordIdx = _findActiveWordIndex(surah, ayah, words.length);

    final Color bg = useUltraDimBg
        ? const Color(0xFF000000)
        : (_localDark ? const Color(0xFF000000) : const Color(0xFFFDFBF7));
    final bool effectiveDark = useUltraDimBg || _localDark;
    final Color primaryText =
        effectiveDark ? const Color(0xFFF3EFE6) : const Color(0xFF1A1F24);
    final Color readText =
        effectiveDark ? const Color(0xFF6EE7B7) : const Color(0xFF059669);
    final Color unreadText = effectiveDark
        ? const Color(0xFFF3EFE6).withValues(alpha: 0.72)
        : const Color(0xFF1A1F24).withValues(alpha: 0.72);
    final Color activeBacklight = effectiveDark
        ? const Color(0xFFF59E0B).withValues(alpha: 0.22)
        : const Color(0xFF10B981).withValues(alpha: 0.16);
    final Color activeWordColor =
        effectiveDark ? const Color(0xFFFDE68A) : const Color(0xFF047857);
    final Color mutedText =
        effectiveDark ? Colors.white54 : Colors.black54;
    final Color pillBg =
        effectiveDark ? const Color(0xFF111417) : const Color(0xFFEFECE6);
    final Color pillBorder =
        effectiveDark ? Colors.white12 : Colors.black12;

    // Gentle auto-scroll for long ayahs when active word advances
    if (!isPauseOrFinished) {
      final int scrollKey = surah * 100000 + ayah * 1000 + activeWordIdx;
      if (scrollKey != _lastWordScrollKey && words.length > 16) {
        _lastWordScrollKey = scrollKey;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (_scrollController.hasClients &&
              _scrollController.position.maxScrollExtent > 0) {
            final double progress =
                (activeWordIdx / (words.length - 1).clamp(1, 999))
                    .clamp(0.0, 1.0);
            final double targetOffset =
                progress * _scrollController.position.maxScrollExtent;
            _scrollController.animateTo(
              targetOffset,
              duration: const Duration(milliseconds: 350),
              curve: Curves.easeOutCubic,
            );
          }
        });
      }
    }

    // Build compact Rakaat Flow status pill label
    final String flowPillLabel = _flowActive
        ? (_phase == _PrayerPhase.finished
            ? (isId ? 'Selesai (${_flow.rakaatCount}R)' : 'Done (${_flow.rakaatCount}R)')
            : _phase == _PrayerPhase.rakaatPause
                ? 'R${_currentRakaatIndex + 1}/${_flow.rakaatCount} • ${isId ? "Jeda" : "Pause"}'
                : _phase == _PrayerPhase.aminPause
                    ? 'R${_currentRakaatIndex + 1}/${_flow.rakaatCount} • Aamiin'
                    : _phase == _PrayerPhase.fatihah
                        ? 'R${_currentRakaatIndex + 1}/${_flow.rakaatCount} • Al-Fatihah'
                        : 'R${_currentRakaatIndex + 1}/${_flow.rakaatCount} • ${_currentRakaat.startAyah}–${_currentRakaat.endAyah}')
        : (isId ? 'Rakaat' : 'Rakaat');

    final bool showBasmalahBanner = _flowActive &&
        _phase == _PrayerPhase.surah &&
        ayah == _currentRakaat.startAyah &&
        _currentRakaat.shouldShowBasmalahHeader;

    final bool showSajdahBadge = _flow.showSajdahReminder &&
        !isPauseOrFinished &&
        PrayerFlowHelper.isSajdahAyah(surah, ayah);

    return Scaffold(
      backgroundColor: bg,
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final bool isPortrait = constraints.maxHeight > constraints.maxWidth ||
                constraints.maxWidth < 560;
            final int charCount =
                words.fold<int>(0, (sum, w) => sum + w.length);
            final double fontSize = _computeDynamicFontSize(
              words.length,
              charCount,
              constraints.maxWidth,
              constraints.maxHeight,
            );

            final Widget sholatMenuPill = _TopPill(
              compact: isPortrait,
              onTap: () => _showModeMenu(context),
              bg: const Color(0xFF064E3B).withValues(alpha: 0.45),
              border: const Color(0xFF10B981).withValues(alpha: 0.45),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.mosque_rounded,
                      size: 14, color: Color(0xFF10B981)),
                  const SizedBox(width: 4),
                  Text(
                    isId ? 'Sholat' : 'Prayer',
                    style: TextStyle(
                      color: effectiveDark
                          ? Colors.white
                          : const Color(0xFF065F46),
                      fontSize: isPortrait ? 11.5 : 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(width: 1),
                  Icon(Icons.keyboard_arrow_down_rounded,
                      size: 14,
                      color: effectiveDark
                          ? Colors.white70
                          : const Color(0xFF065F46)),
                ],
              ),
            );

            final Widget rakaatFlowPill = _TopPill(
              compact: isPortrait,
              onTap: _openFlowSetup,
              bg: _flowActive
                  ? const Color(0xFFD4AF37).withValues(alpha: 0.16)
                  : pillBg,
              border: _flowActive
                  ? const Color(0xFFD4AF37).withValues(alpha: 0.55)
                  : pillBorder,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    _flowActive
                        ? Icons.format_list_numbered_rounded
                        : Icons.tune_rounded,
                    size: 13.5,
                    color: _flowActive ? const Color(0xFFD4AF37) : mutedText,
                  ),
                  const SizedBox(width: 4),
                  Flexible(
                    child: Text(
                      flowPillLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: _flowActive
                            ? (effectiveDark
                                ? const Color(0xFFFDE68A)
                                : const Color(0xFF92400E))
                            : primaryText,
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
            );

            final bool hasInterAyahDelay = _flow.interAyahDelaySeconds > 0;
            final Widget interAyahPill = _TopPill(
              compact: isPortrait,
              onTap: () => _showInterAyahDelaySheet(context),
              bg: hasInterAyahDelay
                  ? const Color(0xFFD4AF37).withValues(alpha: 0.16)
                  : pillBg,
              border: hasInterAyahDelay
                  ? const Color(0xFFD4AF37).withValues(alpha: 0.55)
                  : pillBorder,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.timer_outlined,
                    size: 13.5,
                    color: hasInterAyahDelay
                        ? const Color(0xFFD4AF37)
                        : mutedText,
                  ),
                  const SizedBox(width: 3),
                  Text(
                    hasInterAyahDelay
                        ? '${_flow.interAyahDelaySeconds}${isId ? "d" : "s"}'
                        : (isPortrait
                            ? (isId ? 'Jeda' : '0s')
                            : (isId ? 'Jeda: Off' : 'Pause: Off')),
                    style: TextStyle(
                      color: hasInterAyahDelay
                          ? (effectiveDark
                              ? const Color(0xFFFDE68A)
                              : const Color(0xFF92400E))
                          : primaryText,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            );

            final Widget darkTogglePill = _TopPill(
              compact: isPortrait,
              onTap: () => setState(() => _localDark = !_localDark),
              bg: pillBg,
              border: pillBorder,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    _localDark
                        ? Icons.dark_mode_rounded
                        : Icons.light_mode_rounded,
                    size: 14,
                    color: _localDark ? Colors.white : Colors.amber.shade800,
                  ),
                  if (!isPortrait) ...[
                    const SizedBox(width: 4),
                    Text(
                      _localDark ? 'Dark' : 'Light',
                      style: TextStyle(
                        color: primaryText,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ],
              ),
            );

            final Widget autoNextPill = ValueListenableBuilder<bool>(
              valueListenable: app.prayerAutoNextNotifier,
              builder: (context, autoNext, _) {
                return _TopPill(
                  compact: isPortrait,
                  onTap: () => app.setPrayerAutoNext(!autoNext),
                  bg: autoNext
                      ? const Color(0xFF064E3B).withValues(alpha: 0.45)
                      : pillBg,
                  border: autoNext
                      ? const Color(0xFF10B981).withValues(alpha: 0.5)
                      : pillBorder,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.play_arrow_rounded,
                        size: 14,
                        color:
                            autoNext ? const Color(0xFF10B981) : mutedText,
                      ),
                      const SizedBox(width: 2),
                      Text(
                        isPortrait ? 'Auto' : 'Auto Next',
                        style: TextStyle(
                          color: autoNext
                              ? const Color(0xFF34D399)
                              : mutedText,
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                );
              },
            );

            final Widget surahTitleBanner = GestureDetector(
              onTap: _flowActive ? _openFlowSetup : widget.onSelectSurahTap,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: isPortrait ? 44 : 36,
                        height: 1,
                        color:
                            const Color(0xFFD4AF37).withValues(alpha: 0.5),
                      ),
                      const Padding(
                        padding: EdgeInsets.symmetric(horizontal: 6),
                        child: Icon(Icons.auto_awesome,
                            size: 13, color: Color(0xFFD4AF37)),
                      ),
                      Container(
                        width: isPortrait ? 44 : 36,
                        height: 1,
                        color:
                            const Color(0xFFD4AF37).withValues(alpha: 0.5),
                      ),
                    ],
                  ),
                  const SizedBox(height: 1),
                  Text(
                    'سورة $surahAr',
                    textDirection: TextDirection.rtl,
                    style: TextStyle(
                      fontFamily: QuranTypography.quranWordsFont,
                      fontSize: isPortrait ? 19 : 17,
                      color: primaryText,
                    ),
                  ),
                ],
              ),
            );

            return Column(
              children: [
                // ── Top Bar (Portrait 2-row & Landscape 1-row Adaptive) ────
                AnimatedOpacity(
                  duration: const Duration(milliseconds: 250),
                  opacity: useUltraDimBg
                      ? 0.45
                      : (_subtleControls ? 0.35 : 1.0),
                  child: Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: isPortrait ? 10 : 14,
                      vertical: isPortrait ? 6 : 7,
                    ),
                    child: isPortrait
                        ? Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Row(
                                children: [
                                  sholatMenuPill,
                                  const SizedBox(width: 5),
                                  Flexible(child: rakaatFlowPill),
                                  const SizedBox(width: 5),
                                  interAyahPill,
                                  const Spacer(),
                                  darkTogglePill,
                                  const SizedBox(width: 5),
                                  autoNextPill,
                                ],
                              ),
                              if (!isPauseOrFinished) ...[
                                const SizedBox(height: 6),
                                surahTitleBanner,
                              ],
                            ],
                          )
                        : Row(
                            children: [
                              sholatMenuPill,
                              const SizedBox(width: 6),
                              rakaatFlowPill,
                              const SizedBox(width: 6),
                              interAyahPill,
                              const Spacer(),
                              if (!isPauseOrFinished) surahTitleBanner,
                              const Spacer(),
                              darkTogglePill,
                              const SizedBox(width: 6),
                              autoNextPill,
                            ],
                          ),
                  ),
                ),

                // Subtle dismissible DND reminder chip (portrait-safe wrap)
                if (_showDndTip && !isPauseOrFinished)
                  GestureDetector(
                    onTap: () => setState(() => _showDndTip = false),
                    child: Container(
                      margin: const EdgeInsets.fromLTRB(12, 0, 12, 4),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 4),
                      decoration: BoxDecoration(
                        color: const Color(0xFFD4AF37).withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: const Color(0xFFD4AF37).withValues(alpha: 0.35),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.do_not_disturb_on_rounded,
                              size: 13, color: Color(0xFFD4AF37)),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              isId
                                  ? 'Aktifkan Mode Hening / DND agar tidak terganggu notifikasi • Layar tetap menyala'
                                  : 'Tip: Enable Do Not Disturb (DND) during prayer • Screen stays awake',
                              maxLines: 2,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: primaryText.withValues(alpha: 0.8),
                                fontSize: 10.5,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),

                // ── Center Stage: Countdown / Pause / Finished OR Ayah ─────
                Expanded(
                  child: isAyahPause
                      ? _buildAyahPauseView(
                          isId: isId,
                          primaryText: primaryText,
                          mutedText: mutedText,
                          isPortrait: isPortrait,
                        )
                      : _flowActive && _phase == _PrayerPhase.aminPause
                          ? _buildAminPauseView(
                              isId: isId,
                              primaryText: primaryText,
                              mutedText: mutedText,
                            )
                          : _flowActive && _phase == _PrayerPhase.rakaatPause
                              ? _buildRakaatPauseView(
                                  isId: isId,
                                  primaryText: primaryText,
                                  mutedText: mutedText,
                                  useUltraDim: useUltraDimBg,
                                )
                              : _flowActive && _phase == _PrayerPhase.finished
                                  ? _buildFinishedView(
                                      isId: isId,
                                      primaryText: primaryText,
                                      mutedText: mutedText,
                                    )
                                  : _buildAyahDisplay(
                                      surah: surah,
                                      ayah: ayah,
                                      surahEn: surahEn,
                                      words: words,
                                      activeWordIdx: activeWordIdx,
                                      fontSize: fontSize,
                                      readText: readText,
                                      unreadText: unreadText,
                                      activeBacklight: activeBacklight,
                                      activeWordColor: activeWordColor,
                                      mutedText: mutedText,
                                      showBasmalahBanner: showBasmalahBanner,
                                      showSajdahBadge: showSajdahBadge,
                                      isId: isId,
                                      isPortrait: isPortrait,
                                    ),
                ),

                // ── Bottom Control Bar (Portrait & Landscape Adaptive) ─────
                AnimatedOpacity(
                  duration: const Duration(milliseconds: 280),
                  opacity: useUltraDimBg
                      ? 0.30
                      : (_subtleControls ? 0.28 : 1.0),
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(
                      isPortrait ? 12 : 20,
                      4,
                      isPortrait ? 12 : 20,
                      isPortrait ? 10 : 12,
                    ),
                    child: Row(
                      children: [
                        _NavButton(
                          compact: isPortrait,
                          icon: Icons.fast_rewind_rounded,
                          label: 'Prev',
                          bg: pillBg,
                          border: pillBorder,
                          fg: primaryText,
                          onTap: () => _stepAyah(-1),
                        ),
                        const Spacer(),
                        // Subtle Timer
                        Text(
                          _formatTimer(_recSeconds),
                          style: TextStyle(
                            color: mutedText,
                            fontSize: isPortrait ? 15 : 18,
                            fontWeight: FontWeight.w500,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                        SizedBox(width: isPortrait ? 12 : 20),
                        // Central Mic Button
                        GestureDetector(
                          onTap: widget.onToggleRecord,
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 220),
                            width: isPortrait ? 56 : 62,
                            height: isPortrait ? 56 : 62,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: widget.isRecording
                                  ? (AppState.instance.isPrayerAsrPaused
                                      ? Colors.white10
                                      : const Color(0xFFD4AF37)
                                          .withValues(alpha: 0.18))
                                  : pillBg,
                              border: Border.all(
                                color: widget.isRecording
                                    ? (AppState.instance.isPrayerAsrPaused
                                        ? Colors.white38
                                        : (_autoWakeListeningActive
                                            ? const Color(0xFF10B981)
                                            : const Color(0xFFF59E0B)))
                                    : const Color(0xFFD4AF37)
                                        .withValues(alpha: 0.75),
                                width: 2.2,
                              ),
                              boxShadow: (widget.isRecording &&
                                      !AppState.instance.isPrayerAsrPaused)
                                  ? [
                                      BoxShadow(
                                        color: (_autoWakeListeningActive
                                                ? const Color(0xFF10B981)
                                                : const Color(0xFFF59E0B))
                                            .withValues(alpha: 0.30),
                                        blurRadius: 16,
                                        spreadRadius: 1,
                                      ),
                                    ]
                                  : null,
                            ),
                            child: Icon(
                              widget.isRecording
                                  ? (AppState.instance.isPrayerAsrPaused
                                      ? Icons.mic_off_rounded
                                      : Icons.mic_rounded)
                                  : Icons.mic_none_rounded,
                              size: isPortrait ? 25 : 28,
                              color: widget.isRecording
                                  ? (AppState.instance.isPrayerAsrPaused
                                      ? Colors.white54
                                      : (_autoWakeListeningActive
                                          ? const Color(0xFF34D399)
                                          : const Color(0xFFFBBF24)))
                                  : primaryText,
                            ),
                          ),
                        ),
                        SizedBox(width: isPortrait ? 12 : 20),
                        // Subtle Waveform (6 bars in portrait, 12 in landscape)
                        AnimatedBuilder(
                          animation: _waveController,
                          builder: (context, _) {
                            final bool activeWave = widget.isRecording &&
                                !AppState.instance.isPrayerAsrPaused;
                            final int barCount = isPortrait ? 6 : 12;
                            return Row(
                              mainAxisSize: MainAxisSize.min,
                              children: List.generate(barCount, (idx) {
                                final double phase =
                                    (_waveController.value * 2 * math.pi) +
                                        (idx * 0.55);
                                final double h = activeWave
                                    ? 8.0 + (math.sin(phase).abs() * 16.0)
                                    : (idx < 4 ? 10.0 - idx * 1.1 : 4.0);
                                return Container(
                                  width: isPortrait ? 3.0 : 3.5,
                                  height: h,
                                  margin: EdgeInsets.symmetric(
                                      horizontal: isPortrait ? 1.5 : 2),
                                  decoration: BoxDecoration(
                                    color: activeWave
                                        ? (_autoWakeListeningActive
                                            ? const Color(0xFF10B981)
                                                .withValues(alpha: 0.70)
                                            : const Color(0xFFF59E0B)
                                                .withValues(alpha: 0.65))
                                        : (idx < 4
                                            ? const Color(0xFFD4AF37)
                                                .withValues(alpha: 0.35)
                                            : mutedText.withValues(alpha: 0.25)),
                                    borderRadius: BorderRadius.circular(3),
                                  ),
                                );
                              }),
                            );
                          },
                        ),
                        const Spacer(),
                        _NavButton(
                          compact: isPortrait,
                          icon: Icons.fast_forward_rounded,
                          label: 'Next',
                          bg: pillBg,
                          border: pillBorder,
                          fg: primaryText,
                          onTap: () => _stepAyah(1),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildAyahDisplay({
    required int surah,
    required int ayah,
    required String surahEn,
    required List<String> words,
    required int activeWordIdx,
    required double fontSize,
    required Color readText,
    required Color unreadText,
    required Color activeBacklight,
    required Color activeWordColor,
    required Color mutedText,
    required bool showBasmalahBanner,
    required bool showSajdahBadge,
    required bool isId,
    required bool isPortrait,
  }) {
    final String footerText = _flowActive && _phase == _PrayerPhase.surah
        ? '$surahEn  •  Ayat $ayah / ${_currentRakaat.endAyah}'
        : '$surahEn  •  Ayat $ayah / ${QuranMetadata.getAyahCount(surah)}';

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        if (widget.isRecording) {
          setState(() => _subtleControls = !_subtleControls);
        }
      },
      child: Center(
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 280),
          switchInCurve: Curves.easeOutCubic,
          switchOutCurve: Curves.easeInCubic,
          child: SingleChildScrollView(
            key: ValueKey('prayer_${_currentRakaatIndex}_${_phase.name}_${surah}_$ayah'),
            controller: _scrollController,
            padding: EdgeInsets.symmetric(
              horizontal: isPortrait ? 18 : 32,
              vertical: 6,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (showBasmalahBanner) ...[
                  Text(
                    PrayerFlowHelper.basmalahText,
                    textDirection: TextDirection.rtl,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontFamily: QuranTypography.quranWordsFont,
                      fontSize: (fontSize * 0.62).clamp(20.0, 30.0),
                      color: const Color(0xFFD4AF37).withValues(alpha: 0.90),
                      height: 1.5,
                    ),
                  ),
                  const SizedBox(height: 8),
                ],
                Directionality(
                  textDirection: TextDirection.rtl,
                  child: Text.rich(
                    TextSpan(
                      children: [
                        for (int i = 0; i < words.length; i++) ...[
                          if (i > 0)
                            TextSpan(
                              text: ' ',
                              style: TextStyle(
                                fontFamily: QuranTypography.quranWordsFont,
                                fontSize: fontSize,
                              ),
                            ),
                          WidgetSpan(
                            alignment: PlaceholderAlignment.baseline,
                            baseline: TextBaseline.alphabetic,
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 180),
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 5, vertical: 2),
                              decoration: BoxDecoration(
                                color: (widget.isRecording &&
                                        i == activeWordIdx)
                                    ? activeBacklight
                                    : Colors.transparent,
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Text(
                                words[i],
                                style: TextStyle(
                                  fontFamily: QuranTypography.quranWordsFont,
                                  fontSize: fontSize,
                                  height: 1.75,
                                  color: widget.controller
                                          .isWordYellow(ayah, i, surah: surah)
                                      ? const Color(0xFFFBBF24)
                                      : (widget.controller.isWordRead(
                                              ayah, i,
                                              surah: surah)
                                          ? readText
                                          : (widget.isRecording &&
                                                  i == activeWordIdx
                                              ? activeWordColor
                                              : unreadText)),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    textAlign: TextAlign.center,
                  ),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 10,
                  runSpacing: 6,
                  alignment: WrapAlignment.center,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    GestureDetector(
                      onTap: _flowActive
                          ? _openFlowSetup
                          : widget.onSelectSurahTap,
                      child: Text(
                        footerText,
                        style: TextStyle(
                          color: mutedText,
                          fontSize: 14,
                          fontWeight: FontWeight.w500,
                          letterSpacing: 0.3,
                        ),
                      ),
                    ),
                    if (showSajdahBadge)
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 3),
                        decoration: BoxDecoration(
                          color: const Color(0xFFD4AF37).withValues(alpha: 0.18),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color:
                                const Color(0xFFD4AF37).withValues(alpha: 0.55),
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.mosque_outlined,
                                size: 13, color: Color(0xFFD4AF37)),
                            const SizedBox(width: 5),
                            Text(
                              isId
                                  ? 'سجدة • Ayat Sajdah'
                                  : 'سجدة • Sajdah Ayah',
                              style: const TextStyle(
                                color: Color(0xFFFDE68A),
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                              ),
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
      ),
    );
  }

  Widget _buildCountdownRing({
    required int remaining,
    required int total,
    required Color accentColor,
    required Color numberColor,
    required Color mutedText,
    required bool isId,
    double size = 122,
  }) {
    final double progress =
        total > 0 ? (remaining / total).clamp(0.0, 1.0) : 1.0;
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        alignment: Alignment.center,
        children: [
          SizedBox(
            width: size - 4,
            height: size - 4,
            child: CircularProgressIndicator(
              value: progress,
              strokeWidth: 5,
              backgroundColor: mutedText.withValues(alpha: 0.16),
              valueColor: AlwaysStoppedAnimation<Color>(accentColor),
            ),
          ),
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 220),
                transitionBuilder: (child, anim) => ScaleTransition(
                  scale: Tween<double>(begin: 0.78, end: 1.0).animate(anim),
                  child: FadeTransition(opacity: anim, child: child),
                ),
                child: Text(
                  '$remaining',
                  key: ValueKey<int>(remaining),
                  style: TextStyle(
                    color: numberColor,
                    fontSize: size * 0.36,
                    fontWeight: FontWeight.w800,
                    height: 1.0,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              const SizedBox(height: 2),
              Text(
                isId ? 'detik' : 'sec',
                style: TextStyle(
                  color: mutedText,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildAyahPauseView({
    required bool isId,
    required Color primaryText,
    required Color mutedText,
    required bool isPortrait,
  }) {
    final String nextSurahAr =
        QuranMetadata.getSurahNameArabic(_pendingNextSurah);
    final String nextSurahEn = _surahNameEn(_pendingNextSurah);
    final nextVerse = widget.controller.repository
        .getVerse(_pendingNextSurah, _pendingNextAyah);
    final String previewArabic = nextVerse != null &&
            nextVerse.uthmaniWords.isNotEmpty
        ? nextVerse.uthmaniWords.take(5).join(' ') +
            (nextVerse.uthmaniWords.length > 5 ? ' ...' : '')
        : '';

    final Color accentColor = _pendingIsSurahTransition
        ? const Color(0xFF10B981)
        : const Color(0xFFD4AF37);

    return Center(
      child: SingleChildScrollView(
        padding: EdgeInsets.symmetric(
          horizontal: isPortrait ? 20 : 32,
          vertical: 10,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              decoration: BoxDecoration(
                color: accentColor.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: accentColor.withValues(alpha: 0.45)),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    _pendingIsSurahTransition
                        ? Icons.auto_stories_rounded
                        : Icons.hourglass_top_rounded,
                    size: 14,
                    color: accentColor,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    _pendingIsSurahTransition
                        ? (isId
                            ? 'Membuka Surah Selanjutnya'
                            : 'Opening Next Surah')
                        : (isId ? 'Jeda Antar Ayat' : 'Inter-Ayah Pause'),
                    style: TextStyle(
                      color: accentColor,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            _buildCountdownRing(
              remaining: _pauseRemainingSeconds,
              total: _pauseTotalSeconds,
              accentColor: accentColor,
              numberColor: primaryText,
              mutedText: mutedText,
              isId: isId,
              size: isPortrait ? 132 : 118,
            ),
            const SizedBox(height: 14),
            if (_pendingIsSurahTransition) ...[
              Text(
                'سورة $nextSurahAr',
                textDirection: TextDirection.rtl,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontFamily: QuranTypography.quranWordsFont,
                  fontSize: isPortrait ? 28 : 24,
                  color: const Color(0xFFD4AF37),
                ),
              ),
              const SizedBox(height: 4),
              Text(
                isId
                    ? 'Surah $nextSurahEn • Ayat 1'
                    : '$nextSurahEn • Ayah 1',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: primaryText.withValues(alpha: 0.88),
                  fontSize: 14.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ] else ...[
              Text(
                isId
                    ? 'Berikutnya: $nextSurahEn • Ayat $_pendingNextAyah'
                    : 'Up next: $nextSurahEn • Ayah $_pendingNextAyah',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: primaryText.withValues(alpha: 0.88),
                  fontSize: 14.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
              if (previewArabic.isNotEmpty) ...[
                const SizedBox(height: 6),
                Text(
                  previewArabic,
                  textDirection: TextDirection.rtl,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontFamily: QuranTypography.quranWordsFont,
                    fontSize: isPortrait ? 22 : 20,
                    color: mutedText.withValues(alpha: 0.85),
                  ),
                ),
              ],
            ],
            const SizedBox(height: 16),
            Wrap(
              spacing: 10,
              runSpacing: 8,
              alignment: WrapAlignment.center,
              children: [
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: primaryText,
                    side: BorderSide(color: mutedText.withValues(alpha: 0.35)),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  onPressed: () => _addPauseSeconds(5),
                  icon: const Icon(Icons.add_rounded, size: 16),
                  label: Text(
                    isId ? '+5 detik' : '+5 sec',
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFF10B981),
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  onPressed: _completeAyahPause,
                  icon: const Icon(Icons.skip_next_rounded, size: 18),
                  label: Text(
                    _pendingIsSurahTransition
                        ? (isId ? 'Buka Surah Sekarang' : 'Open Surah Now')
                        : (isId ? 'Buka Ayat Sekarang' : 'Open Ayah Now'),
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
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

  Widget _buildAminPauseView({
    required bool isId,
    required Color primaryText,
    required Color mutedText,
  }) {
    final r = _currentRakaat;
    final String nextSurahAr = QuranMetadata.getSurahNameArabic(r.surahNumber);
    final String nextSurahLabel =
        '${_surahNameEn(r.surahNumber)} (${r.startAyah}–${r.endAyah})';

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'آمِين',
              textDirection: TextDirection.rtl,
              style: TextStyle(
                fontFamily: QuranTypography.quranWordsFont,
                fontSize: 40,
                color: const Color(0xFFD4AF37).withValues(alpha: 0.92),
              ),
            ),
            const SizedBox(height: 8),
            _buildCountdownRing(
              remaining: _pauseRemainingSeconds,
              total: _pauseTotalSeconds,
              accentColor: const Color(0xFF10B981),
              numberColor: primaryText,
              mutedText: mutedText,
              isId: isId,
              size: 112,
            ),
            const SizedBox(height: 10),
            Text(
              'سورة $nextSurahAr',
              textDirection: TextDirection.rtl,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontFamily: QuranTypography.quranWordsFont,
                fontSize: 22,
                color: primaryText,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              isId
                  ? 'Membuka Surah $nextSurahLabel'
                  : 'Opening $nextSurahLabel',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: primaryText.withValues(alpha: 0.82),
                fontSize: 14,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 14),
            Wrap(
              spacing: 10,
              runSpacing: 8,
              alignment: WrapAlignment.center,
              children: [
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: primaryText,
                    side: BorderSide(color: mutedText.withValues(alpha: 0.35)),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  onPressed: () => _addPauseSeconds(5),
                  icon: const Icon(Icons.add_rounded, size: 16),
                  label: Text(
                    isId ? '+5 detik' : '+5 sec',
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFF10B981),
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  onPressed: () =>
                      _enterReadingPhase(_currentRakaatIndex, _PrayerPhase.surah),
                  icon: const Icon(Icons.skip_next_rounded, size: 18),
                  label: Text(
                    isId ? 'Buka Surah Sekarang' : 'Go to Surah Now',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildRakaatPauseView({
    required bool isId,
    required Color primaryText,
    required Color mutedText,
    required bool useUltraDim,
  }) {
    final bool isTasyahudAwal = _flow.isTasyahudAwalAfter(_currentRakaatIndex);
    final bool isManual = _flow.transitionMode == PrayerTransitionMode.manual;
    final bool isAutoWake =
        _flow.transitionMode == PrayerTransitionMode.autoWake;
    final double progress = (_pauseTotalSeconds > 0 && !isManual)
        ? (_pauseRemainingSeconds / _pauseTotalSeconds).clamp(0.0, 1.0)
        : 1.0;

    final String phaseTitle = isTasyahudAwal
        ? (isId
            ? 'Ruku\', Sujud & Tasyahud Awal'
            : 'Ruku\', Sujud & First Tashahhud')
        : (isId
            ? 'Jeda Ruku\' & Sujud (Rakaat ${_currentRakaatIndex + 1} Selesai)'
            : 'Ruku\' & Sujud Pause (Rakaat ${_currentRakaatIndex + 1} Done)');

    final Color calmText = useUltraDim
        ? Colors.white.withValues(alpha: 0.72)
        : primaryText;
    final Color calmMuted = useUltraDim
        ? Colors.white.withValues(alpha: 0.42)
        : mutedText;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: isManual ? _advanceToNextRakaat : null,
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                phaseTitle,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: calmMuted,
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0.3,
                ),
              ),
              const SizedBox(height: 12),

              // Center Countdown or Manual Tap indicator
              if (!isManual)
                SizedBox(
                  width: 110,
                  height: 110,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      SizedBox(
                        width: 106,
                        height: 106,
                        child: CircularProgressIndicator(
                          value: progress,
                          strokeWidth: 4,
                          backgroundColor: Colors.white12,
                          valueColor: AlwaysStoppedAnimation<Color>(
                            _autoWakeListeningActive
                                ? const Color(0xFF10B981)
                                : const Color(0xFFD4AF37).withValues(alpha: 0.75),
                          ),
                        ),
                      ),
                      Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            '$_pauseRemainingSeconds',
                            style: TextStyle(
                              color: calmText,
                              fontSize: 34,
                              fontWeight: FontWeight.w700,
                              fontFeatures: const [
                                FontFeature.tabularFigures()
                              ],
                            ),
                          ),
                          Text(
                            isId ? 'detik' : 'sec',
                            style: TextStyle(color: calmMuted, fontSize: 11),
                          ),
                        ],
                      ),
                    ],
                  ),
                )
              else
                Container(
                  padding: const EdgeInsets.symmetric(
                      horizontal: 22, vertical: 14),
                  decoration: BoxDecoration(
                    color: const Color(0xFF10B981).withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(
                      color: const Color(0xFF10B981).withValues(alpha: 0.45),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.touch_app_rounded,
                          color: Color(0xFF34D399), size: 22),
                      const SizedBox(width: 10),
                      Flexible(
                        child: Text(
                          isId
                              ? 'Ketuk Layar untuk Masuk Rakaat ${_currentRakaatIndex + 2}'
                              : 'Tap Screen for Rakaat ${_currentRakaatIndex + 2}',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: calmText,
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

              const SizedBox(height: 12),

              // ASR / Auto-Wake Status Pill
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                decoration: BoxDecoration(
                  color: _autoWakeListeningActive
                      ? const Color(0xFF10B981).withValues(alpha: 0.16)
                      : Colors.white.withValues(alpha: 0.06),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: _autoWakeListeningActive
                        ? const Color(0xFF10B981).withValues(alpha: 0.50)
                        : Colors.white12,
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      _autoWakeListeningActive
                          ? Icons.graphic_eq_rounded
                          : Icons.mic_off_rounded,
                      size: 14,
                      color: _autoWakeListeningActive
                          ? const Color(0xFF34D399)
                          : calmMuted,
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        _autoWakeListeningActive
                            ? (isId
                                ? 'Auto-Wake Aktif: Mulai baca Al-Fatihah untuk lanjut otomatis'
                                : 'Auto-Wake Active: Recite Al-Fatihah to advance automatically')
                            : isAutoWake
                                ? (isId
                                    ? 'Mic dijeda (${(_flow.autoWakeGuardSeconds - _pauseElapsedSeconds).clamp(0, 99)} dtk lagi Auto-Wake aktif)'
                                    : 'Mic paused (Auto-Wake in ${(_flow.autoWakeGuardSeconds - _pauseElapsedSeconds).clamp(0, 99)}s)')
                                : (isId
                                    ? 'Tracking AI dijeda sementara (aman dari takbir/tasbih)'
                                    : 'AI tracking paused (ignoring takbir/tasbih)'),
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: _autoWakeListeningActive
                              ? const Color(0xFF6EE7B7)
                              : calmMuted,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 10),

              // Next Rakaat Preview
              Text(
                '${isId ? "Berikutnya:" : "Up next:"}  ${_nextRakaatSummary(isId)}',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: calmText.withValues(alpha: 0.85),
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                ),
              ),

              const SizedBox(height: 14),

              // Quick Pause Controls (+10s & Skip)
              Wrap(
                spacing: 10,
                runSpacing: 8,
                alignment: WrapAlignment.center,
                children: [
                  if (!isManual)
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: calmText,
                        side: const BorderSide(color: Colors.white24),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      onPressed: () => _addPauseSeconds(10),
                      icon: const Icon(Icons.add_rounded, size: 16),
                      label: Text(
                        isId ? '+10 detik' : '+10 sec',
                        style: const TextStyle(
                            fontSize: 12.5, fontWeight: FontWeight.w600),
                      ),
                    ),
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor:
                          const Color(0xFF10B981).withValues(alpha: 0.85),
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    onPressed: _advanceToNextRakaat,
                    icon: const Icon(Icons.skip_next_rounded, size: 18),
                    label: Text(
                      isId
                          ? 'Lanjut Rakaat ${_currentRakaatIndex + 2}'
                          : 'Start Rakaat ${_currentRakaatIndex + 2}',
                      style: const TextStyle(
                          fontSize: 12.5, fontWeight: FontWeight.w700),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildFinishedView({
    required bool isId,
    required Color primaryText,
    required Color mutedText,
  }) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'الْحَمْدُ لِلَّهِ',
              textDirection: TextDirection.rtl,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontFamily: QuranTypography.quranWordsFont,
                fontSize: 42,
                color: const Color(0xFFD4AF37).withValues(alpha: 0.9),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              isId
                  ? 'Tasyahud Akhir & Salam • ${_flow.rakaatCount} Rakaat Selesai'
                  : 'Final Tashahhud & Salam • ${_flow.rakaatCount} Rakaats Completed',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: primaryText.withValues(alpha: 0.85),
                fontSize: 15,
                fontWeight: FontWeight.w600,
              ),
            ),
          const SizedBox(height: 18),
          Wrap(
            spacing: 10,
            runSpacing: 8,
            alignment: WrapAlignment.center,
            children: [
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFF10B981),
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                onPressed: _restartFlowFromBeginning,
                icon: const Icon(Icons.replay_rounded, size: 18),
                label: Text(
                  isId ? 'Ulangi dari Rakaat 1' : 'Restart from Rakaat 1',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: primaryText,
                  side: const BorderSide(color: Colors.white24),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                onPressed: _openFlowSetup,
                icon: const Icon(Icons.tune_rounded, size: 17),
                label: Text(isId ? 'Atur Rakaat' : 'Rakaat Settings'),
              ),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: const Color(0xFFEF4444),
                  side: BorderSide(
                    color: const Color(0xFFEF4444).withValues(alpha: 0.5),
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                onPressed: widget.onExit,
                icon: const Icon(Icons.exit_to_app_rounded, size: 17),
                label: Text(isId ? 'Keluar' : 'Exit'),
              ),
            ],
          ),
        ],
      ),
      ),
    );
  }

  void _showInterAyahDelaySheet(BuildContext context) {
    final bool isId = AppState.instance.isIndonesian;
    int draftDelay = _flow.interAyahDelaySeconds;
    int draftSurahDelay = _flow.aminDelaySeconds;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: _localDark ? const Color(0xFF14181D) : Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          final Color fg = _localDark ? Colors.white : const Color(0xFF1A1F24);
          final Color muted = _localDark ? Colors.white60 : Colors.black54;
          const Color gold = Color(0xFFD4AF37);
          const Color emerald = Color(0xFF10B981);

          return SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.timer_outlined, color: gold, size: 20),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          isId
                              ? 'Jeda Antar Ayat & Ganti Surah'
                              : 'Inter-Ayah & Surah Countdown',
                          style: TextStyle(
                            color: fg,
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      IconButton(
                        icon: Icon(Icons.close_rounded, color: muted, size: 20),
                        onPressed: () => Navigator.pop(ctx),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          isId ? 'Jeda Antar Ayat (Countdown)' : 'Inter-Ayah Countdown',
                          style: TextStyle(
                              color: fg, fontSize: 13, fontWeight: FontWeight.w700),
                        ),
                      ),
                      Text(
                        draftDelay == 0
                            ? (isId ? 'Off (Langsung)' : 'Off')
                            : '$draftDelay ${isId ? "detik" : "sec"}',
                        style: const TextStyle(
                            color: gold, fontSize: 13, fontWeight: FontWeight.w800),
                      ),
                    ],
                  ),
                  Slider(
                    value: draftDelay.toDouble(),
                    min: 0,
                    max: 15,
                    divisions: 15,
                    activeColor: gold,
                    onChanged: (v) => setModalState(() => draftDelay = v.round()),
                  ),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      for (final sec in [0, 2, 3, 5, 8, 10])
                        ChoiceChip(
                          label: Text(
                            sec == 0 ? 'Off' : '${sec}d',
                            style: TextStyle(
                              color: draftDelay == sec ? Colors.black : fg,
                              fontWeight: FontWeight.w700,
                              fontSize: 12,
                            ),
                          ),
                          selected: draftDelay == sec,
                          selectedColor: gold,
                          backgroundColor: _localDark
                              ? const Color(0xFF1F2630)
                              : const Color(0xFFF3F4F6),
                          onSelected: (_) =>
                              setModalState(() => draftDelay = sec),
                        ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          isId
                              ? 'Jeda Ganti Surah / Aamiin'
                              : 'Next Surah / Ameen Countdown',
                          style: TextStyle(
                              color: fg, fontSize: 13, fontWeight: FontWeight.w700),
                        ),
                      ),
                      Text(
                        draftSurahDelay == 0
                            ? 'Off'
                            : '$draftSurahDelay ${isId ? "detik" : "sec"}',
                        style: const TextStyle(
                            color: emerald,
                            fontSize: 13,
                            fontWeight: FontWeight.w800),
                      ),
                    ],
                  ),
                  Slider(
                    value: draftSurahDelay.toDouble(),
                    min: 0,
                    max: 15,
                    divisions: 15,
                    activeColor: emerald,
                    onChanged: (v) =>
                        setModalState(() => draftSurahDelay = v.round()),
                  ),
                  const SizedBox(height: 10),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: emerald,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      onPressed: () async {
                        await AppState.instance.setPrayerFlowConfig(
                          _flow.copyWith(
                            interAyahDelaySeconds: draftDelay,
                            aminDelaySeconds: draftSurahDelay,
                          ),
                        );
                        if (ctx.mounted) Navigator.pop(ctx);
                      },
                      icon: const Icon(Icons.check_rounded, size: 18),
                      label: Text(
                        isId ? 'Simpan Pengaturan Jeda' : 'Save Pause Settings',
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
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

  String _orientationLabel(bool isId) {
    switch (_orientationPref) {
      case _PrayerOrientationPref.auto:
        return isId
            ? 'Otomatis (Portrait & Landscape)'
            : 'Auto (Portrait & Landscape)';
      case _PrayerOrientationPref.portrait:
        return 'Portrait';
      case _PrayerOrientationPref.landscape:
        return 'Landscape';
    }
  }

  void _cycleOrientation() {
    final next = switch (_orientationPref) {
      _PrayerOrientationPref.auto => _PrayerOrientationPref.portrait,
      _PrayerOrientationPref.portrait => _PrayerOrientationPref.landscape,
      _PrayerOrientationPref.landscape => _PrayerOrientationPref.auto,
    };
    setState(() => _applyOrientationPref(next));
  }

  void _showModeMenu(BuildContext context) {
    final app = AppState.instance;
    final bool isId = app.isIndonesian;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: _localDark ? const Color(0xFF14181D) : Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: const Icon(Icons.format_list_numbered_rounded,
                    color: Color(0xFFD4AF37)),
                title: Text(
                  isId
                      ? 'Atur Alur Rakaat (Rakaat Flow)'
                      : 'Configure Rakaat Flow',
                  style: TextStyle(
                      color: _localDark ? Colors.white : Colors.black87,
                      fontWeight: FontWeight.w700),
                ),
                subtitle: Text(
                  _flowActive
                      ? (isId
                          ? 'Aktif • ${_flow.rakaatCount} Rakaat'
                          : 'Active • ${_flow.rakaatCount} Rakaats')
                      : (isId ? 'Mode Bebas (belum aktif)' : 'Free Mode (off)'),
                  style: TextStyle(
                    color: _localDark ? Colors.white60 : Colors.black54,
                    fontSize: 12,
                  ),
                ),
                onTap: () {
                  Navigator.pop(ctx);
                  _openFlowSetup();
                },
              ),
              ListTile(
                leading: const Icon(Icons.timer_outlined,
                    color: Color(0xFFD4AF37)),
                title: Text(
                  isId
                      ? 'Jeda Antar Ayat & Ganti Surah'
                      : 'Inter-Ayah & Surah Countdown',
                  style: TextStyle(
                      color: _localDark ? Colors.white : Colors.black87,
                      fontWeight: FontWeight.w700),
                ),
                subtitle: Text(
                  _flow.interAyahDelaySeconds > 0
                      ? (isId
                          ? 'Countdown ${_flow.interAyahDelaySeconds} detik antar ayat'
                          : '${_flow.interAyahDelaySeconds}s countdown between ayahs')
                      : (isId
                          ? 'Antar ayat: Langsung • Ganti surah: ${_flow.aminDelaySeconds} dtk'
                          : 'Inter-ayah: Off • Next surah: ${_flow.aminDelaySeconds}s'),
                  style: TextStyle(
                    color: _localDark ? Colors.white60 : Colors.black54,
                    fontSize: 12,
                  ),
                ),
                onTap: () {
                  Navigator.pop(ctx);
                  _showInterAyahDelaySheet(context);
                },
              ),
              ListTile(
                leading: const Icon(Icons.screen_rotation_rounded,
                    color: Color(0xFF10B981)),
                title: Text(
                  isId ? 'Orientasi Layar' : 'Screen Orientation',
                  style: TextStyle(
                      color: _localDark ? Colors.white : Colors.black87,
                      fontWeight: FontWeight.w600),
                ),
                subtitle: Text(
                  _orientationLabel(isId),
                  style: TextStyle(
                    color: _localDark ? Colors.white60 : Colors.black54,
                    fontSize: 12,
                  ),
                ),
                trailing: Text(
                  isId ? 'Ganti' : 'Switch',
                  style: const TextStyle(
                    color: Color(0xFF10B981),
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                onTap: () {
                  Navigator.pop(ctx);
                  _cycleOrientation();
                },
              ),
              if (_flowActive)
                ListTile(
                  leading: const Icon(Icons.replay_rounded,
                      color: Color(0xFF10B981)),
                  title: Text(
                    isId ? 'Ulangi dari Rakaat 1' : 'Restart from Rakaat 1',
                    style: TextStyle(
                        color: _localDark ? Colors.white : Colors.black87,
                        fontWeight: FontWeight.w600),
                  ),
                  onTap: () {
                    Navigator.pop(ctx);
                    _restartFlowFromBeginning();
                  },
                ),
              ListTile(
                leading: const Icon(Icons.menu_book_rounded,
                    color: Color(0xFF10B981)),
                title: Text(
                  isId ? 'Pilih Surah / Ayat (Bebas)' : 'Select Surah / Ayah',
                  style: TextStyle(
                      color: _localDark ? Colors.white : Colors.black87,
                      fontWeight: FontWeight.w600),
                ),
                onTap: () {
                  Navigator.pop(ctx);
                  if (_flowActive) {
                    AppState.instance
                        .setPrayerFlowConfig(_flow.copyWith(enabled: false));
                  }
                  widget.onSelectSurahTap();
                },
              ),
              ListTile(
                leading: const Icon(Icons.exit_to_app_rounded,
                    color: Color(0xFFEF4444)),
                title: Text(
                  isId ? 'Keluar dari Sholat Mode' : 'Exit Prayer Mode',
                  style: TextStyle(
                      color: _localDark ? Colors.white : Colors.black87,
                      fontWeight: FontWeight.w600),
                ),
                onTap: () {
                  Navigator.pop(ctx);
                  widget.onExit();
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TopPill extends StatelessWidget {
  final Widget child;
  final Color bg;
  final Color border;
  final VoidCallback onTap;
  final bool compact;

  const _TopPill({
    required this.child,
    required this.bg,
    required this.border,
    required this.onTap,
    this.compact = false,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: EdgeInsets.symmetric(
          horizontal: compact ? 8 : 11,
          vertical: compact ? 5 : 6,
        ),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: border),
        ),
        child: child,
      ),
    );
  }
}

class _NavButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color bg;
  final Color border;
  final Color fg;
  final VoidCallback onTap;
  final bool compact;

  const _NavButton({
    required this.icon,
    required this.label,
    required this.bg,
    required this.border,
    required this.fg,
    required this.onTap,
    this.compact = false,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: compact ? 56 : 68,
        height: compact ? 50 : 58,
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(compact ? 14 : 16),
          border: Border.all(color: border),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, color: fg, size: compact ? 19 : 22),
            const SizedBox(height: 2),
            Text(
              label,
              style: TextStyle(
                color: fg.withValues(alpha: 0.85),
                fontSize: compact ? 10.5 : 11.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
