import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:record/record.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../audio/camcorder_sound_helper.dart';
import '../audio/quran_audio_service.dart';
import '../core/app_flavor.dart';
import '../core/app_state.dart';
import '../core/highlighting_controller.dart';
import '../core/platform_utils.dart';
import '../core/prayer_flow_models.dart';
import '../core/prayer_ring_remote_service.dart';
import '../core/prayer_schedule_service.dart';
import 'live_sholat_view.dart';
import 'prayer_flow_setup_sheet.dart';
import 'sholat_tutor_view.dart';
import 'widgets/dialogs/dialog_base.dart';
import 'widgets/dialogs/prayer_ring_remote_sheet.dart';
import 'widgets/hafiz_kids_ui.dart';
import 'widgets/mipray_kids_widgets.dart';
import 'widgets/prayer_posture_widget.dart';

enum _PrayerPhase {
  fatihah,
  aminPause,
  surah,
  ayahPause,
  sajdahPause,
  rakaatPause,
  finished,
}

enum _PrayerOrientationPref {
  auto,
  portrait,
  landscape,
}

/// Output of [PrayerOpticalFontSolver] describing the largest comfortable
/// typography metrics that fit the actual Player center stage.
class PrayerOpticalFitResult {
  final double fontSize;
  final double stageMaxWidth;
  final double lineHeight;
  final bool requiresScroll;

  const PrayerOpticalFitResult({
    required this.fontSize,
    required this.stageMaxWidth,
    required this.lineHeight,
    required this.requiresScroll,
  });
}

/// Binary-search optical area fitter that maximizes Arabic calligraphy size inside
/// the exact viewport stage without touching ASR / AI word-indexing logic.
class PrayerOpticalFontSolver {
  PrayerOpticalFontSolver._();

  static double stageWidthFor({
    required DeviceLayoutMetrics layout,
    required double maxWidth,
  }) {
    if (layout.isTv) return math.min(maxWidth * 0.96, 1620.0);
    if (layout.isPc) return math.min(maxWidth * 0.95, 1480.0);
    if (layout.isTablet) return math.min(maxWidth * 0.96, 1360.0);
    return maxWidth;
  }

  static double stageHorizontalPadding(DeviceLayoutMetrics layout) {
    if (layout.isTv) return 26.0;
    if (layout.isWide) return 22.0;
    return layout.isPortrait ? 14.0 : 22.0;
  }

  static double comfortFloorFor({
    required DeviceFormFactor formFactor,
    required bool isPortrait,
  }) =>
      switch (formFactor) {
        DeviceFormFactor.tv => 46.0,
        DeviceFormFactor.pc => 42.0,
        DeviceFormFactor.tablet => isPortrait ? 34.0 : 38.0,
        DeviceFormFactor.phone => isPortrait ? 24.0 : 28.0,
      };

  static double maxCapFor({
    required DeviceFormFactor formFactor,
    required bool isPortrait,
  }) =>
      switch (formFactor) {
        DeviceFormFactor.tv => 116.0,
        DeviceFormFactor.pc => 108.0,
        DeviceFormFactor.tablet => isPortrait ? 86.0 : 96.0,
        DeviceFormFactor.phone => isPortrait ? 56.0 : 68.0,
      };

  static double lineHeightFor({
    required DeviceFormFactor formFactor,
    required int wordCount,
  }) {
    if (formFactor == DeviceFormFactor.phone) {
      return wordCount > 24 ? 1.50 : 1.58;
    }
    return wordCount > 24 ? 1.44 : 1.50;
  }

  static double wordPillPadH(double fontSize) => fontSize >= 54.0 ? 5.0 : 4.0;

  static ({bool fits, double height}) _measure({
    required String joinedWords,
    required double fontSize,
    required double lineHeight,
    required double innerWidth,
    required double availTextHeight,
  }) {
    final double padH = wordPillPadH(fontSize);
    final tp = TextPainter(
      text: TextSpan(
        text: joinedWords,
        style: TextStyle(
          fontFamily: QuranTypography.quranWordsFont,
          fontSize: fontSize,
          height: lineHeight,
          wordSpacing: padH * 2.0,
        ),
      ),
      textDirection: TextDirection.rtl,
      textAlign: TextAlign.center,
    )..layout(maxWidth: innerWidth);

    final lines = tp.computeLineMetrics();
    final double totalHeight = tp.height + (lines.length * 4.5);
    final bool fitsWidth = lines.every((m) => m.width <= innerWidth + 1.0);
    return (
      fits: fitsWidth && totalHeight <= availTextHeight,
      height: totalHeight,
    );
  }

  static PrayerOpticalFitResult solve({
    required List<String> words,
    required double availableWidth,
    required double availableHeight,
    required DeviceLayoutMetrics layout,
    required bool showBasmalahBanner,
    required bool showSajdahBadge,
    double userScale = 1.0,
  }) {
    final double stageWidth = stageWidthFor(
      layout: layout,
      maxWidth: math.max(120.0, availableWidth),
    );
    final double padH = stageHorizontalPadding(layout);
    final double innerWidth = math.max(120.0, stageWidth - padH * 2);
    final double lh = lineHeightFor(
      formFactor: layout.formFactor,
      wordCount: words.length,
    );
    final double floorFont = comfortFloorFor(
      formFactor: layout.formFactor,
      isPortrait: layout.isPortrait,
    );
    final double capFont = maxCapFor(
      formFactor: layout.formFactor,
      isPortrait: layout.isPortrait,
    );

    if (words.isEmpty || availableWidth <= 80 || availableHeight <= 80) {
      return PrayerOpticalFitResult(
        fontSize: (floorFont * userScale).clamp(22.0, 128.0),
        stageMaxWidth: stageWidth,
        lineHeight: lh,
        requiresScroll: false,
      );
    }

    final double footerReserve = (layout.isTv ? 42.0 : (layout.isWide ? 36.0 : 32.0)) +
        (showSajdahBadge ? 10.0 : 0.0);
    final double basmalahReserve =
        showBasmalahBanner ? (layout.isTv ? 64.0 : 52.0) : 0.0;
    final double padVReserve = layout.isTv ? 20.0 : 12.0;
    final double availTextHeight = math.max(
      72.0,
      availableHeight - footerReserve - basmalahReserve - padVReserve - 8.0,
    );

    final String joined = words.join(' ');
    double best = floorFont;

    final floorCheck = _measure(
      joinedWords: joined,
      fontSize: floorFont,
      lineHeight: lh,
      innerWidth: innerWidth,
      availTextHeight: availTextHeight,
    );

    bool overflowAtFloor = !floorCheck.fits;

    if (!overflowAtFloor) {
      double lo = floorFont;
      double hi = capFont;
      final capCheck = _measure(
        joinedWords: joined,
        fontSize: hi,
        lineHeight: lh,
        innerWidth: innerWidth,
        availTextHeight: availTextHeight,
      );
      if (capCheck.fits) {
        best = hi;
      } else {
        for (int iter = 0; iter < 8; iter++) {
          final double mid = (lo + hi) * 0.5;
          final probe = _measure(
            joinedWords: joined,
            fontSize: mid,
            lineHeight: lh,
            innerWidth: innerWidth,
            availTextHeight: availTextHeight,
          );
          if (probe.fits) {
            best = mid;
            lo = mid;
          } else {
            hi = mid;
          }
        }
      }
    }

    final double scaledFont = (best * userScale).clamp(22.0, 132.0);
    final bool finalScroll = userScale > 1.02
        ? !_measure(
            joinedWords: joined,
            fontSize: scaledFont,
            lineHeight: lh,
            innerWidth: innerWidth,
            availTextHeight: availTextHeight,
          ).fits
        : overflowAtFloor;

    return PrayerOpticalFitResult(
      fontSize: (scaledFont * 2.0).floorToDouble() / 2.0,
      stageMaxWidth: stageWidth,
      lineHeight: lh,
      requiresScroll: finalScroll,
    );
  }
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
  final bool isVoiceSearching;
  final VoidCallback onToggleRecord;
  final VoidCallback? onVoiceSearchToggle;
  final VoidCallback onSelectSurahTap;
  final VoidCallback? onToggleTajweed;
  final VoidCallback? onToggleAutoTalqin;
  final VoidCallback? onToggleSambungAyat;
  final VoidCallback? onHomeTap;
  final VoidCallback onExit;

  const PrayerModeView({
    super.key,
    required this.controller,
    required this.isRecording,
    this.isVoiceSearching = false,
    required this.onToggleRecord,
    this.onVoiceSearchToggle,
    required this.onSelectSurahTap,
    this.onToggleTajweed,
    this.onToggleAutoTalqin,
    this.onToggleSambungAyat,
    this.onHomeTap,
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

  // User adjustable font scale multiplier on top of Optical Auto-Max (1.0 = Auto Max)
  static const String _prefFontScaleKey = 'prayer_font_scale_v1';
  double _userFontScale = 1.0;

  // O(1) memoization cache for Optical Auto-Max solver during rapid word tracking
  String? _cachedFitKey;
  PrayerOpticalFitResult? _cachedFitResult;

  // Locked surah/ayah when Auto Next is OFF (or while Flow targets a verse)
  int _lockedSurah = 1;
  int _lockedAyah = 1;
  int _lastWordScrollKey = -1;

  // ── Rakaat Flow & Inter-Ayah Countdown State Machine ────────────────────────
  _PrayerOrientationPref _orientationPref = _PrayerOrientationPref.auto;
  int _currentRakaatIndex = 0;
  _PrayerPhase _phase = _PrayerPhase.fatihah;
  _PrayerPhase _phaseBeforeAyahPause = _PrayerPhase.surah;
  int _pendingFromSurah = 1;
  int _pendingNextSurah = 1;
  int _pendingNextAyah = 1;
  bool _pendingIsSurahTransition = false;
  Timer? _pauseTimer;
  int _pauseRemainingSeconds = 0;
  int _pauseElapsedSeconds = 0;
  int _pauseTotalSeconds = 0;
  bool _autoWakeListeningActive = false;
  bool _isTransitioningPhase = false;
  bool _isAwaitingSurahLoad = false;
  int _transitionGuardEpoch = 0;

  // Smart Sirr Auto-Pace, Sajdah Tilawah Pause & Imam Touch-Lock state
  Timer? _sirrAutoPaceTimer;
  int _sirrWordCursor = -1;
  bool _sirrAutoPlayOverride = false;
  bool _touchLocked = false;
  _PrayerPhase _phaseBeforeSajdahPause = _PrayerPhase.surah;
  int _pendingSajdahNextSurah = 1;
  int _pendingSajdahNextAyah = 1;
  bool _pendingSajdahCrossSurah = false;
  bool _pendingSajdahCompletesRakaat = false;
  String? _lastSajdahPausedKey;

  // Brief DND tip banner on entering Prayer Mode
  bool _showDndTip = true;
  Timer? _dndTipTimer;
  Timer? _autoRukuSilenceTimer;
  Timer? _ringToastTimer;
  String? _ringToastText;
  bool _kidsCompletionXpAwarded = false;

  PrayerFlowConfig get _flow => AppState.instance.prayerFlowConfig;
  bool get _isRakaatContext => AppState.instance.isPrayerRakaatContext;
  bool get _flowActive => _isRakaatContext && _flow.enabled;
  bool get _isAutoSearchMode => _flowActive && _flow.autoSearchMode;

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
    AppState.instance.prayerRakaatContextNotifier
        .addListener(_onFlowConfigChanged);
    AppState.instance.prayerAutoNextNotifier
        .addListener(_onAutoNextChanged);
    widget.controller.addListener(_onControllerChanged);
    widget.controller.activeAyah.addListener(_onControllerChanged);
    unawaited(_loadFontScalePref());
    unawaited(PrayerScheduleService.instance.ensureLoaded());
    PrayerRingRemoteService.instance.onPrayerAction = _handleRingAction;
    PrayerRingRemoteService.instance.inputModeNotifier
        .addListener(_onRingModeChanged);
    unawaited(
      PrayerRingRemoteService.instance.ensureLoaded().then((_) async {
        await PrayerRingRemoteService.instance.setPrayerScreenActive(true);
        if (mounted &&
            PrayerRingRemoteService.instance.inputMode ==
                PrayerRingInputMode.ringOnlySirr &&
            widget.isRecording) {
          widget.onToggleRecord();
        }
      }),
    );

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

  void _onAutoNextChanged() {
    if (!mounted) return;
    if (AppState.instance.prayerAutoNext) {
      _onControllerChanged();
    } else {
      setState(() {});
    }
  }

  @override
  void didUpdateWidget(PrayerModeView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isRecording && !oldWidget.isRecording) {
      _recSeconds = 0;
      _waveController.repeat();
      _startRecTimer();
      _isTransitioningPhase = false;
      _isAwaitingSurahLoad = false;
      if (_flowActive && _phase == _PrayerPhase.finished) {
        _restartFlowFromBeginning();
      } else if (_flowActive && _phase == _PrayerPhase.rakaatPause) {
        AppState.instance.setPrayerAsrGate(
          paused: !_autoWakeListeningActive,
          autoWakeListening: _autoWakeListeningActive,
        );
      } else if (_phase == _PrayerPhase.aminPause ||
          _phase == _PrayerPhase.ayahPause ||
          _phase == _PrayerPhase.sajdahPause) {
        AppState.instance.setPrayerAsrGate(paused: true);
      } else {
        // Actively reading (fatihah or surah): ensure ASR gate is open
        // and locked coordinates match the active controller coordinate.
        AppState.instance.setPrayerAsrGate(
          paused: false,
          autoWakeListening: false,
        );
        if (!_flowActive) {
          final int s = widget.controller.targetSurah;
          final int? a = widget.controller.activeAyah.value;
          if (s > 0) _lockedSurah = s;
          if (a != null && a > 0) {
            _lockedAyah = a.clamp(1, QuranMetadata.getAyahCount(_lockedSurah));
          }
        }
        _syncSirrAutoPaceTimer();
      }
    } else if (!widget.isRecording && oldWidget.isRecording) {
      _waveController.stop();
      _recTimer?.cancel();
      _recTimer = null;
      _syncSirrAutoPaceTimer();
      if (_subtleControls) {
        setState(() => _subtleControls = false);
      }
    }
  }

  void _onFlowConfigChanged() {
    if (!mounted) return;
    if (!_flowActive &&
        _phase != _PrayerPhase.ayahPause &&
        _phase != _PrayerPhase.sajdahPause) {
      _pauseTimer?.cancel();
      _pauseTimer = null;
      _sirrAutoPaceTimer?.cancel();
      _sirrAutoPaceTimer = null;
      _sirrAutoPlayOverride = false;
      _sirrWordCursor = -1;
      _touchLocked = false;
      _autoWakeListeningActive = false;
      _phase = _PrayerPhase.surah;
      AppState.instance.setPrayerAsrGate(paused: false);
    } else if (_flowActive && !_flow.imamTouchLock && _touchLocked) {
      _touchLocked = false;
    }
    _syncSirrAutoPaceTimer();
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

  void _returnToImamAutoSearch() {
    _pauseTimer?.cancel();
    _pauseTimer = null;
    _autoRukuSilenceTimer?.cancel();
    _autoRukuSilenceTimer = null;
    _sirrAutoPaceTimer?.cancel();
    _sirrAutoPaceTimer = null;
    _sirrWordCursor = -1;
    _autoWakeListeningActive = false;
    AppState.instance.setPrayerAsrGate(paused: true, autoWakeListening: false);
    AppState.instance.requestPrayerAsrReset();
    AppState.instance.triggerImamAutoSearch(true);
    if (mounted) setState(() {});
  }

  void _resetAutoRukuSilenceTimer() {
    _autoRukuSilenceTimer?.cancel();
    if (!_isAutoSearchMode || !widget.isRecording) return;
    if (_phase == _PrayerPhase.aminPause ||
        _phase == _PrayerPhase.ayahPause ||
        _phase == _PrayerPhase.sajdahPause ||
        _phase == _PrayerPhase.rakaatPause) {
      return;
    }
    // If Imam stops reading for >= 6 seconds (e.g. went to Ruku mid-surah),
    // automatically return to Search Ayat mode for the next recitation.
    _autoRukuSilenceTimer = Timer(const Duration(seconds: 6), () {
      if (!mounted || !_isAutoSearchMode) return;
      _returnToImamAutoSearch();
    });
  }

  void _restartFlowFromBeginning() {
    _lastSajdahPausedKey = null;
    _sirrAutoPlayOverride = false;
    _sirrWordCursor = -1;
    _touchLocked = _flowActive && _flow.imamTouchLock;
    if (_isAutoSearchMode) {
      _phase = _PrayerPhase.fatihah;
      _returnToImamAutoSearch();
      return;
    }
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

    // Pause ASR gate during the entire retargeting + session restart so audio
    // frames from the previous ayah/surah never race into the new target.
    AppState.instance.setPrayerAsrGate(paused: true, autoWakeListening: false);

    final bool switchingSurah =
        widget.controller.targetSurah != targetSurah ||
            !widget.controller.isEngineSyncedToSurah(targetSurah);
    if (switchingSurah) {
      _isAwaitingSurahLoad = true;
      await widget.controller.setTargetSurah(
        targetSurah,
        preserveOtherSurahStates: false,
        clearTargetSurah: clearSurah,
      );
      if (!mounted || _transitionGuardEpoch != epoch) return;
      _isAwaitingSurahLoad = false;
    } else if (clearSurah) {
      widget.controller.clearHighlightsForSurah(targetSurah);
    } else {
      // Clear target ayah and forward highlights in the local HighlightStore
      // so a revisited/next ayah starts clean without stale completed flags.
      widget.controller.clearHighlightsForwardFrom(targetSurah, targetAyah);
    }

    // Flush audio buffer & stuck watchdog BEFORE starting the new verse session
    AppState.instance.requestPrayerAsrReset();
    widget.controller.setManualAyah(targetSurah, targetAyah);
    if (widget.isRecording) {
      // Revives TrackerState.tracking (critical after recite_quran calls
      // finalize() on the final word of the previous surah!) and aligns the
      // phoneme isolate cleanly to targetAyah word 0.
      widget.controller.startRecordingSession();
    }
    AppState.instance.setPrayerAsrGate(paused: false, autoWakeListening: false);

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
    _sirrAutoPaceTimer?.cancel();
    _sirrAutoPaceTimer = null;
    _sirrWordCursor = -1;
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
      ).then((_) {
        if (mounted) _syncSirrAutoPaceTimer();
      }),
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
    _sirrAutoPaceTimer?.cancel();
    _sirrAutoPaceTimer = null;
    _sirrWordCursor = -1;
    _autoWakeListeningActive = false;
    _phaseBeforeAyahPause = returnPhase;
    _pendingFromSurah = _lockedSurah;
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
      ).then((_) {
        if (mounted) _syncSirrAutoPaceTimer();
      }),
    );
  }

  void _startAminPause() {
    final int delay = _flow.aminDelaySeconds;
    if (delay <= 0) {
      _enterReadingPhase(_currentRakaatIndex, _PrayerPhase.surah);
      return;
    }

    _pauseTimer?.cancel();
    _sirrAutoPaceTimer?.cancel();
    _sirrAutoPaceTimer = null;
    _sirrWordCursor = -1;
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
        if (_isAutoSearchMode) {
          _returnToImamAutoSearch();
        } else {
          _enterReadingPhase(_currentRakaatIndex, _PrayerPhase.surah);
        }
      } else {
        setState(() {});
      }
    });

    if (mounted) setState(() {});
  }

  void _onRakaatReadingCompleted() {
    if (_isAutoSearchMode) {
      _returnToImamAutoSearch();
      return;
    }
    if (_currentRakaatIndex + 1 >= _flow.rakaatCount) {
      _enterFinishedPhase();
    } else {
      _startRakaatPause();
    }
  }

  void _startRakaatPause() {
    _pauseTimer?.cancel();
    _sirrAutoPaceTimer?.cancel();
    _sirrAutoPaceTimer = null;
    _sirrWordCursor = -1;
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
        _phase != _PrayerPhase.ayahPause &&
        _phase != _PrayerPhase.sajdahPause) {
      return;
    }
    setState(() {
      _pauseRemainingSeconds += extra;
      _pauseTotalSeconds += extra;
    });
  }

  bool get _isSirrPacingActive =>
      _flowActive &&
      _flow.autoPaceSirriyah &&
      _sirrAutoPlayOverride &&
      _flow.isSirriyahRakaat(_currentRakaatIndex) &&
      (_phase == _PrayerPhase.fatihah || _phase == _PrayerPhase.surah) &&
      !widget.controller.isAudioActive;

  void _syncSirrAutoPaceTimer() {
    if (!_isSirrPacingActive || _isTransitioningPhase) {
      _sirrAutoPaceTimer?.cancel();
      _sirrAutoPaceTimer = null;
      return;
    }
    if (_sirrAutoPaceTimer != null && _sirrAutoPaceTimer!.isActive) return;

    final int intervalMs =
        (60000 / _flow.sirrWordsPerMinute.clamp(40, 140)).round();
    _sirrAutoPaceTimer =
        Timer.periodic(Duration(milliseconds: intervalMs), (_) {
      if (!mounted || !_isSirrPacingActive || _isTransitioningPhase) {
        _sirrAutoPaceTimer?.cancel();
        _sirrAutoPaceTimer = null;
        return;
      }
      final (int s, int a) = _currentTarget();
      final verse = widget.controller.repository.getVerse(s, a);
      final int wordCount = verse?.uthmaniWords.length ?? 0;
      if (wordCount <= 0) return;

      if (_sirrWordCursor < 0) {
        _sirrWordCursor = _findActiveWordIndex(s, a, wordCount);
      }

      if (_sirrWordCursor + 1 < wordCount) {
        setState(() => _sirrWordCursor++);
      } else {
        _sirrWordCursor = -1;
        _handleSirrAyahCompleted(s, a);
      }
    });
  }

  void _handleSirrAyahCompleted(int surah, int ayah) {
    if (!_flowActive) return;
    final RakaatConfig r = _currentRakaat;
    final int expectedSurah = _phase == _PrayerPhase.fatihah ? 1 : r.surahNumber;
    final int endAyah = _phase == _PrayerPhase.fatihah ? 7 : r.endAyah;
    if (surah != expectedSurah) return;

    if (ayah < endAyah) {
      final int nextAyah = ayah + 1;
      if (_maybeTriggerSajdahPause(
        finishedSurah: surah,
        finishedAyah: ayah,
        nextSurah: expectedSurah,
        nextAyah: nextAyah,
        crossSurah: false,
        returnPhase: _phase,
        completesRakaatAfter: false,
      )) {
        return;
      }
      if (_flow.interAyahDelaySeconds > 0) {
        _startAyahPause(
          nextSurah: expectedSurah,
          nextAyah: nextAyah,
          isSurahTransition: false,
          delaySeconds: _flow.interAyahDelaySeconds,
          returnPhase: _phase,
        );
      } else {
        _switchToVerse(expectedSurah, nextAyah, clearSurah: false).then((_) {
          if (mounted) _syncSirrAutoPaceTimer();
        });
      }
      return;
    }

    if (_maybeTriggerSajdahPause(
      finishedSurah: surah,
      finishedAyah: ayah,
      nextSurah: surah,
      nextAyah: ayah,
      crossSurah: false,
      returnPhase: _phase,
      completesRakaatAfter: true,
    )) {
      return;
    }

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

  bool _maybeTriggerSajdahPause({
    required int finishedSurah,
    required int finishedAyah,
    required int nextSurah,
    required int nextAyah,
    required bool crossSurah,
    required _PrayerPhase returnPhase,
    required bool completesRakaatAfter,
  }) {
    if (!_flow.autoPauseOnSajdah ||
        !PrayerFlowHelper.isSajdahAyah(finishedSurah, finishedAyah)) {
      return false;
    }
    final String dedupeKey =
        '$finishedSurah:$finishedAyah:$_currentRakaatIndex:${returnPhase.name}';
    if (_lastSajdahPausedKey == dedupeKey) return false;
    _lastSajdahPausedKey = dedupeKey;

    _startSajdahPause(
      nextSurah: nextSurah,
      nextAyah: nextAyah,
      crossSurah: crossSurah,
      returnPhase: returnPhase,
      completesRakaatAfter: completesRakaatAfter,
    );
    return true;
  }

  void _startSajdahPause({
    required int nextSurah,
    required int nextAyah,
    required bool crossSurah,
    required _PrayerPhase returnPhase,
    required bool completesRakaatAfter,
  }) {
    _pauseTimer?.cancel();
    _sirrAutoPaceTimer?.cancel();
    _sirrAutoPaceTimer = null;
    _sirrWordCursor = -1;
    _autoWakeListeningActive = false;

    _phaseBeforeSajdahPause = returnPhase;
    _pendingSajdahNextSurah = nextSurah;
    _pendingSajdahNextAyah = nextAyah;
    _pendingSajdahCrossSurah = crossSurah;
    _pendingSajdahCompletesRakaat = completesRakaatAfter;
    _phase = _PrayerPhase.sajdahPause;

    final int sec = _flow.sajdahPauseSeconds;
    _pauseTotalSeconds = sec;
    _pauseRemainingSeconds = sec;
    _pauseElapsedSeconds = 0;

    AppState.instance.setPrayerAsrGate(paused: true, autoWakeListening: false);
    AppState.instance.requestPrayerAsrReset();

    _pauseTimer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted || _phase != _PrayerPhase.sajdahPause) {
        t.cancel();
        return;
      }
      _pauseElapsedSeconds++;
      _pauseRemainingSeconds = (_pauseRemainingSeconds - 1).clamp(0, 999);
      if (_pauseRemainingSeconds <= 0) {
        t.cancel();
        _completeSajdahPause();
      } else {
        setState(() {});
      }
    });

    if (mounted) setState(() {});
  }

  void _completeSajdahPause() {
    _pauseTimer?.cancel();
    _pauseTimer = null;
    _autoWakeListeningActive = false;

    if (_pendingSajdahCompletesRakaat && _flowActive) {
      if (_phaseBeforeSajdahPause == _PrayerPhase.fatihah &&
          _currentRakaat.hasSurah) {
        _startAminPause();
      } else {
        _onRakaatReadingCompleted();
      }
      return;
    }

    _phase = _flowActive ? _phaseBeforeSajdahPause : _PrayerPhase.surah;
    unawaited(
      _switchToVerse(
        _pendingSajdahNextSurah,
        _pendingSajdahNextAyah,
        clearSurah: _pendingSajdahCrossSurah,
      ).then((_) {
        if (mounted) _syncSirrAutoPaceTimer();
      }),
    );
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
    _sirrAutoPaceTimer?.cancel();
    _sirrAutoPaceTimer = null;
    _sirrAutoPlayOverride = false;
    _sirrWordCursor = -1;
    _touchLocked = false;
    _autoWakeListeningActive = false;
    _phase = _PrayerPhase.finished;
    AppState.instance.setPrayerAsrGate(paused: true, autoWakeListening: false);
    AppState.instance.requestPrayerAsrReset();
    if (_flowActive && _flow.prayerSlot.isFiveDailyFardhu) {
      unawaited(
        PrayerScheduleService.instance.markSlotCompleted(_flow.prayerSlot),
      );
    }
    if (AppState.instance.isKidsMode && !_kidsCompletionXpAwarded) {
      _kidsCompletionXpAwarded = true;
      unawaited(
        AppState.instance.awardKidsProgress(
          xp: 50,
          coins: 20,
          streakDelta: 1,
        ),
      );
    }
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
    final bool activeReciting =
        widget.isRecording || widget.controller.isAudioActive;

    if (_flowActive) {
      // Ignore controller ticks while paused or finished
      if (_phase == _PrayerPhase.aminPause ||
          _phase == _PrayerPhase.ayahPause ||
          _phase == _PrayerPhase.sajdahPause ||
          _phase == _PrayerPhase.rakaatPause ||
          _phase == _PrayerPhase.finished) {
        return;
      }

      if (_isTransitioningPhase) {
        // Never release guard while async setTargetSurah is still loading
        if (!_isAwaitingSurahLoad &&
            widget.controller.targetSurah == _lockedSurah &&
            widget.controller.activeAyah.value == _lockedAyah) {
          _isTransitioningPhase = false;
        } else {
          return;
        }
      }

      final RakaatConfig r = _currentRakaat;
      final int ctrlTarget = widget.controller.targetSurah > 0
          ? widget.controller.targetSurah
          : 1;
      if (_isAutoSearchMode && !AppState.instance.imamAutoSearchRequestedNotifier.value) {
        _lockedSurah = ctrlTarget;
        _phase = ctrlTarget == 1 ? _PrayerPhase.fatihah : _PrayerPhase.surah;
      }
      final int expectedSurah = _isAutoSearchMode
          ? ctrlTarget
          : (_phase == _PrayerPhase.fatihah ? 1 : r.surahNumber);
      final int startAyah = _isAutoSearchMode
          ? 1
          : (_phase == _PrayerPhase.fatihah ? 1 : r.startAyah);
      final int endAyah = _isAutoSearchMode
          ? QuranMetadata.getAyahCount(expectedSurah)
          : (_phase == _PrayerPhase.fatihah ? 7 : r.endAyah);

      if (activeReciting &&
          AppState.instance.prayerAutoNext &&
          widget.controller.targetSurah == expectedSurah) {
        if (_isAutoSearchMode) {
          _resetAutoRukuSilenceTimer();
        }
        final int? ctrlAyah = widget.controller.activeAyah.value;

        // Check if current section reached or crossed its configured endAyah
        final bool crossedEnd = ctrlAyah != null && ctrlAyah > endAyah;
        final bool endIsLastOfSurah =
            endAyah == QuranMetadata.getAyahCount(expectedSurah);
        final bool nearOrAtEnd = _lockedAyah >= endAyah ||
            (ctrlAyah != null && ctrlAyah >= endAyah);
        final bool finishedEnd = nearOrAtEnd &&
            (_isAyahFinishedInController(expectedSurah, endAyah) ||
                (endIsLastOfSurah &&
                    widget.controller.isSurahFinished(expectedSurah)));

        if (crossedEnd || finishedEnd) {
          if (_maybeTriggerSajdahPause(
            finishedSurah: expectedSurah,
            finishedAyah: endAyah,
            nextSurah: expectedSurah,
            nextAyah: endAyah,
            crossSurah: false,
            returnPhase: _phase,
            completesRakaatAfter: true,
          )) {
            return;
          }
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
            final int finishedAyah = _lockedAyah;
            final int nextAyah = (ctrlAyah != null && ctrlAyah > _lockedAyah
                    ? ctrlAyah
                    : _lockedAyah + 1)
                .clamp(startAyah, endAyah);
            if (_maybeTriggerSajdahPause(
              finishedSurah: expectedSurah,
              finishedAyah: finishedAyah,
              nextSurah: expectedSurah,
              nextAyah: nextAyah,
              crossSurah: false,
              returnPhase: _phase,
              completesRakaatAfter: false,
            )) {
              return;
            }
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
    if (_phase == _PrayerPhase.ayahPause ||
        _phase == _PrayerPhase.sajdahPause) {
      return;
    }

    if (_isTransitioningPhase) {
      if (!_isAwaitingSurahLoad &&
          widget.controller.targetSurah == _lockedSurah &&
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
      _lockedAyah =
          (ctrlAyah ?? 1).clamp(1, QuranMetadata.getAyahCount(ctrlSurah));
      setState(() {});
      return;
    }

    // When idle (not recording / not playing audio), adopt external ayah picks
    // within the same surah (e.g., Surah Picker jumped to Surah 2 Ayah 255).
    if (!activeReciting && ctrlAyah != null) {
      final int clamped =
          ctrlAyah.clamp(1, QuranMetadata.getAyahCount(_lockedSurah));
      if (clamped != _lockedAyah) {
        _lockedAyah = clamped;
      }
      setState(() {});
      return;
    }

    if (activeReciting && AppState.instance.prayerAutoNext) {
      final int s = _lockedSurah;
      final int maxAyah = QuranMetadata.getAyahCount(s);

      // 1. Auto-Sambung across Surah boundary: uses ONLY interSurahDelaySeconds
      //    (independent from interAyahDelaySeconds!).
      final bool nearOrAtEnd =
          _lockedAyah >= maxAyah || (ctrlAyah != null && ctrlAyah >= maxAyah);
      final bool reachedSurahEnd = (ctrlAyah != null && ctrlAyah > maxAyah) ||
          (nearOrAtEnd &&
              (widget.controller.isSurahFinished(s) ||
                  _isAyahFinishedInController(s, maxAyah)));
      if (reachedSurahEnd && s < QuranMetadata.maxSurah) {
        if (_maybeTriggerSajdahPause(
          finishedSurah: s,
          finishedAyah: maxAyah,
          nextSurah: s + 1,
          nextAyah: 1,
          crossSurah: true,
          returnPhase: _PrayerPhase.surah,
          completesRakaatAfter: false,
        )) {
          return;
        }
        _startAyahPause(
          nextSurah: s + 1,
          nextAyah: 1,
          isSurahTransition: true,
          delaySeconds: _flow.interSurahDelaySeconds,
          returnPhase: _PrayerPhase.surah,
        );
        return;
      }

      // 2. Auto-Sambung between Ayahs within Surah: uses ONLY interAyahDelaySeconds
      if (_lockedAyah < maxAyah) {
        final bool finishedCurrent =
            _isAyahFinishedInController(s, _lockedAyah) ||
                (ctrlAyah != null && ctrlAyah > _lockedAyah);
        if (finishedCurrent) {
          final int finishedAyah = _lockedAyah;
          final int nextAyah = (ctrlAyah != null && ctrlAyah > _lockedAyah
                  ? ctrlAyah
                  : _lockedAyah + 1)
              .clamp(1, maxAyah);
          if (_maybeTriggerSajdahPause(
            finishedSurah: s,
            finishedAyah: finishedAyah,
            nextSurah: s,
            nextAyah: nextAyah,
            crossSurah: false,
            returnPhase: _PrayerPhase.surah,
            completesRakaatAfter: false,
          )) {
            return;
          }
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
    AppState.instance.prayerRakaatContextNotifier
        .removeListener(_onFlowConfigChanged);
    AppState.instance.prayerAutoNextNotifier
        .removeListener(_onAutoNextChanged);
    _autoRukuSilenceTimer?.cancel();
    _autoRukuSilenceTimer = null;
    AppState.instance.onPrayerAutoWakeTranscript = null;
    AppState.instance.setPrayerAsrGate(paused: false, autoWakeListening: false);
    widget.controller.removeListener(_onControllerChanged);
    widget.controller.activeAyah.removeListener(_onControllerChanged);
    _pauseTimer?.cancel();
    _sirrAutoPaceTimer?.cancel();
    _dndTipTimer?.cancel();
    _ringToastTimer?.cancel();
    _recTimer?.cancel();
    PrayerRingRemoteService.instance.inputModeNotifier
        .removeListener(_onRingModeChanged);
    if (identical(
        PrayerRingRemoteService.instance.onPrayerAction, _handleRingAction)) {
      PrayerRingRemoteService.instance.onPrayerAction = null;
    }
    unawaited(PrayerRingRemoteService.instance.setPrayerScreenActive(false));
    _waveController.dispose();
    _scrollController.dispose();
    if (!PlatformCapabilities.isWeb && !PlatformCapabilities.isDesktop) {
      unawaited(PlatformCapabilities.restoreDefaultAppOrientations());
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

  void _onRingModeChanged() {
    if (!mounted) return;
    if (PrayerRingRemoteService.instance.inputMode ==
            PrayerRingInputMode.ringOnlySirr &&
        widget.isRecording) {
      widget.onToggleRecord();
    }
    setState(() {});
  }

  void _showBriefRingToast(String label) {
    _ringToastTimer?.cancel();
    setState(() => _ringToastText = label);
    _ringToastTimer = Timer(const Duration(milliseconds: 1150), () {
      if (mounted) setState(() => _ringToastText = null);
    });
  }

  void _handleRingAction(PrayerRingAction action, RingSignalEvent event) {
    if (!mounted) return;
    final bool isId = AppState.instance.isIndonesian;
    switch (action) {
      case PrayerRingAction.nextAyah:
        _stepAyah(1);
        _showBriefRingToast(isId ? 'Ring • Ayat Berikutnya' : 'Ring • Next Ayah');
        break;
      case PrayerRingAction.prevAyah:
        _stepAyah(-1);
        _showBriefRingToast(
            isId ? 'Ring • Ayat Sebelumnya' : 'Ring • Prev Ayah');
        break;
      case PrayerRingAction.nextRakaat:
        if (_flowActive) {
          if (_phase != _PrayerPhase.finished) {
            _advanceToNextRakaat();
          }
          _showBriefRingToast(
              isId ? 'Ring • Rakaat Berikutnya' : 'Ring • Next Rakaat');
        } else {
          final (s, _) = _currentTarget();
          final nextS = s < 114 ? s + 1 : 1;
          unawaited(_switchToVerse(nextS, 1, clearSurah: true));
          _showBriefRingToast(
              isId ? 'Ring • Surah Berikutnya' : 'Ring • Next Surah');
        }
        break;
      case PrayerRingAction.toggleMic:
        widget.onToggleRecord();
        _showBriefRingToast(
            isId ? 'Ring • Toggle Mic AI' : 'Ring • Toggle Mic');
        break;
      case PrayerRingAction.toggleTalqin:
        widget.onToggleAutoTalqin?.call();
        _showBriefRingToast(
            isId ? 'Ring • Auto-Talqin' : 'Ring • Auto-Talqin');
        break;
      case PrayerRingAction.toggleSambungAyat:
        widget.onToggleSambungAyat?.call();
        _showBriefRingToast(
            isId ? 'Ring • Sambung Ayat' : 'Ring • Sambung Ayat');
        break;
      case PrayerRingAction.toggleTajwid:
        widget.onToggleTajweed?.call();
        _showBriefRingToast(
            isId ? 'Ring • Mode Tajwid' : 'Ring • Tajweed Mode');
        break;
      case PrayerRingAction.toggleHideAyat:
        final app = AppState.instance;
        app.toggleBlurMode();
        CamcorderSoundHelper.instance.playToggleClick(isOn: app.isBlurMode);
        _showBriefRingToast(app.isBlurMode
            ? (isId ? 'Ring • Hide Ayat Aktif' : 'Ring • Hide Ayah On')
            : (isId ? 'Ring • Ayat Ditampilkan' : 'Ring • Ayah Shown'));
        break;
      case PrayerRingAction.toggleTranslation:
        unawaited(AppState.instance.toggleInlineTranslation());
        _showBriefRingToast(
            isId ? 'Ring • Terjemahan' : 'Ring • Translation');
        break;
      case PrayerRingAction.togglePlayerMode:
        final audio = QuranAudioService.instance;
        if (audio.isPlaying) {
          unawaited(audio.stop());
          _showBriefRingToast(
              isId ? 'Ring • Player Berhenti' : 'Ring • Player Stopped');
        } else {
          final (s, a) = _currentTarget();
          unawaited(audio.play(surah: s, ayah: a, continuous: true));
          _showBriefRingToast(
              isId ? 'Ring • Mode Player Aktif' : 'Ring • Player Playing');
        }
        break;
      case PrayerRingAction.none:
        break;
    }
  }

  void _stepAyah(int delta) {
    CamcorderSoundHelper.instance.playToggleClick(isOn: delta > 0);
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
        // Stepping forward across a Surah boundary honors Jeda Antar Surat
        // (tap Next again or "Buka Surah Sekarang" to skip immediately).
        if (_flow.interSurahDelaySeconds > 0) {
          _startAyahPause(
            nextSurah: s + 1,
            nextAyah: 1,
            isSurahTransition: true,
            delaySeconds: _flow.interSurahDelaySeconds,
            returnPhase: _PrayerPhase.surah,
          );
          return;
        }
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
      if (_phase == _PrayerPhase.sajdahPause) {
        _completeSajdahPause();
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
    if (_phase == _PrayerPhase.sajdahPause) {
      _pauseTimer?.cancel();
      _pauseTimer = null;
      _phase = _phaseBeforeSajdahPause;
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
    int asrIdx = wordCount > 0 ? wordCount - 1 : 0;
    for (int i = 0; i < wordCount; i++) {
      if (!widget.controller.isWordRead(ayah, i, surah: surah)) {
        asrIdx = i;
        break;
      }
    }
    if (_isSirrPacingActive && _sirrWordCursor >= 0 && wordCount > 0) {
      return math.max(asrIdx, _sirrWordCursor.clamp(0, wordCount - 1));
    }
    return asrIdx;
  }

  Future<void> _loadFontScalePref() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final double? saved = prefs.getDouble(_prefFontScaleKey);
      if (saved != null && mounted) {
        setState(() {
          _userFontScale = saved.clamp(0.75, 1.35);
          _cachedFitKey = null;
        });
      }
    } catch (_) {}
  }

  Future<void> _setUserFontScale(double next) async {
    final double clamped =
        next == 1.0 ? 1.0 : ((next * 20).round() / 20.0).clamp(0.75, 1.35);
    setState(() {
      _userFontScale = clamped;
      _cachedFitKey = null;
      _lastWordScrollKey = -1;
    });
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setDouble(_prefFontScaleKey, clamped);
    } catch (_) {}
  }

  PrayerOpticalFitResult _resolveOpticalFit({
    required int surah,
    required int ayah,
    required List<String> words,
    required double centerWidth,
    required double centerHeight,
    required DeviceLayoutMetrics layout,
    required bool showBasmalahBanner,
    required bool showSajdahBadge,
  }) {
    final String key =
        '${surah}_${ayah}_${words.length}_${centerWidth.round()}_${centerHeight.round()}_${layout.formFactor.name}_${layout.isPortrait}_${showBasmalahBanner}_${showSajdahBadge}_${_userFontScale.toStringAsFixed(2)}';
    if (_cachedFitKey == key && _cachedFitResult != null) {
      return _cachedFitResult!;
    }
    final res = PrayerOpticalFontSolver.solve(
      words: words,
      availableWidth: centerWidth,
      availableHeight: centerHeight,
      layout: layout,
      showBasmalahBanner: showBasmalahBanner,
      showSajdahBadge: showSajdahBadge,
      userScale: _userFontScale,
    );
    _cachedFitKey = key;
    _cachedFitResult = res;
    return res;
  }

  String _formatTimer(int seconds) {
    final m = (seconds ~/ 60).toString().padLeft(2, '0');
    final s = (seconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    final app = AppState.instance;
    return ValueListenableBuilder<bool>(
      valueListenable: app.tahfizKidsModeNotifier,
      builder: (context, isKids, _) => _buildPrayerScaffold(
        context,
        app: app,
        isKids: isKids,
      ),
    );
  }

  Widget _buildPrayerScaffold(
    BuildContext context, {
    required AppState app,
    required bool isKids,
  }) {
    final bool isId = app.isIndonesian;

    final bool isAyahPause = _phase == _PrayerPhase.ayahPause;
    final bool isSajdahPause = _phase == _PrayerPhase.sajdahPause;
    final bool isPauseOrFinished = isAyahPause ||
        isSajdahPause ||
        (_flowActive &&
            (_phase == _PrayerPhase.aminPause ||
                _phase == _PrayerPhase.rakaatPause ||
                _phase == _PrayerPhase.finished));
    final bool useUltraDimBg = (isSajdahPause ||
            (_flowActive &&
                (_phase == _PrayerPhase.rakaatPause ||
                    _phase == _PrayerPhase.finished))) &&
        _flow.dimScreenDuringPause;

    final (surah, ayah) = _currentTarget();
    final verse = widget.controller.repository.getVerse(surah, ayah);
    final words = verse?.uthmaniWords ?? const <String>[];
    final String surahAr =
        verse?.surahName ?? QuranMetadata.getSurahNameArabic(surah);
    final String surahEn = verse?.surahNameEn ?? _surahNameEn(surah);
    final int activeWordIdx = _findActiveWordIndex(surah, ayah, words.length);

    final bool effectiveDark = useUltraDimBg || (!isKids && _localDark);
    final Color bg = useUltraDimBg
        ? const Color(0xFF000000)
        : (isKids
            ? KidsToyboxTheme.parchment
            : (_localDark ? const Color(0xFF000000) : const Color(0xFFFDFBF7)));
    final Color primaryText = effectiveDark
        ? const Color(0xFFF3EFE6)
        : (isKids ? KidsToyboxTheme.inkDark : const Color(0xFF1A1F24));
    final Color readText =
        effectiveDark ? const Color(0xFF6EE7B7) : const Color(0xFF059669);
    final Color unreadText = effectiveDark
        ? const Color(0xFFF3EFE6).withValues(alpha: 0.72)
        : primaryText.withValues(alpha: 0.72);
    final Color activeBacklight = effectiveDark
        ? const Color(0xFFF59E0B).withValues(alpha: 0.22)
        : (isKids
            ? const Color(0xFFFEF08A)
            : const Color(0xFF10B981).withValues(alpha: 0.16));
    final Color activeWordColor =
        effectiveDark ? const Color(0xFFFDE68A) : const Color(0xFF047857);
    final Color mutedText = effectiveDark
        ? Colors.white54
        : (isKids ? KidsToyboxTheme.inkMuted : Colors.black54);
    final Color pillBg = effectiveDark
        ? const Color(0xFF111417)
        : (isKids ? const Color(0xFFE0F2FE) : const Color(0xFFEFECE6));
    final Color pillBorder = effectiveDark
        ? Colors.white12
        : (isKids ? const Color(0xFF7DD3FC) : Colors.black12);

    // Smart Teleprompter auto-scroll whenever measured text overflows 1 screen
    if (!isPauseOrFinished) {
      final int scrollKey = surah * 100000 + ayah * 1000 + activeWordIdx;
      if (scrollKey != _lastWordScrollKey && words.isNotEmpty) {
        _lastWordScrollKey = scrollKey;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (_scrollController.hasClients &&
              _scrollController.position.maxScrollExtent > 4.0) {
            final double progress =
                (activeWordIdx / (words.length - 1).clamp(1, 999))
                    .clamp(0.0, 1.0);
            // Center-biased teleprompter curve keeps active word comfortably around mid-screen
            final double teleprompterRatio =
                ((progress - 0.14) / 0.72).clamp(0.0, 1.0);
            final double targetOffset =
                teleprompterRatio * _scrollController.position.maxScrollExtent;
            _scrollController.animateTo(
              targetOffset,
              duration: const Duration(milliseconds: 340),
              curve: Curves.easeOutCubic,
            );
          }
        });
      }
    }

    final bool showBasmalahBanner = _flowActive &&
        _phase == _PrayerPhase.surah &&
        ayah == _currentRakaat.startAyah &&
        _currentRakaat.shouldShowBasmalahHeader;

    final bool showSajdahBadge = _flow.showSajdahReminder &&
        !isPauseOrFinished &&
        PrayerFlowHelper.isSajdahAyah(surah, ayah);

    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        const SingleActivator(LogicalKeyboardKey.mediaPlayPause):
            widget.onToggleRecord,
        const SingleActivator(LogicalKeyboardKey.mediaRecord):
            widget.onToggleRecord,
        const SingleActivator(LogicalKeyboardKey.mediaTrackPrevious): () =>
            _stepAyah(-1),
        const SingleActivator(LogicalKeyboardKey.mediaTrackNext): () =>
            _stepAyah(1),
        const SingleActivator(LogicalKeyboardKey.channelDown): () =>
            _stepAyah(-1),
        const SingleActivator(LogicalKeyboardKey.channelUp): () =>
            _stepAyah(1),
      },
      child: ValueListenableBuilder<DeviceLayoutPreference>(
        valueListenable: app.deviceLayoutNotifier,
        builder: (context, layoutPref, _) {
          return Scaffold(
            backgroundColor: bg,
            body: SafeArea(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final DeviceLayoutMetrics layout =
                      DeviceLayoutMetrics.fromSize(
                    Size(constraints.maxWidth, constraints.maxHeight),
                    preference: layoutPref,
                  );
                  final bool isTv = layout.isTv;
                  final bool isTablet = layout.isTablet;
                  final bool isWide = layout.isWide;
                  final bool isPortrait = layout.isPortrait;

            final Widget sholatMenuPill = _TopPill(
              compact: isPortrait,
              onTap: () => _showModeMenu(context),
              bg: const Color(0xFF064E3B).withValues(alpha: 0.45),
              border: const Color(0xFF10B981).withValues(alpha: 0.45),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    _isRakaatContext
                        ? Icons.mosque_rounded
                        : Icons.center_focus_strong_rounded,
                    size: 14,
                    color: const Color(0xFF10B981),
                  ),
                  const SizedBox(width: 4),
                  Text(
                    _isRakaatContext
                        ? (isId ? 'Sholat' : 'Prayer')
                        : (isPortrait
                            ? 'Prayer'
                            : (isId ? 'Mode Prayer' : 'Prayer View')),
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

            final Widget mushafSwitchPill = _TopPill(
              compact: isPortrait,
              onTap: () {
                CamcorderSoundHelper.instance.playToggleClick(isOn: false);
                unawaited(
                  AppState.instance.switchPrayerToMushaf(enableMushaf: true),
                );
              },
              bg: const Color(0xFF10B981).withValues(alpha: 0.22),
              border: const Color(0xFF34D399).withValues(alpha: 0.85),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.auto_stories_rounded,
                    size: 13.5,
                    color: Color(0xFF34D399),
                  ),
                  const SizedBox(width: 4),
                  Text(
                    isPortrait
                        ? 'Mushaf'
                        : (isId ? 'Ke Mushaf' : 'Mushaf'),
                    style: const TextStyle(
                      color: Color(0xFFA7F3D0),
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
            );

            final Color hudAccent = (_flowActive &&
                    _flow.isSirriyahRakaat(_currentRakaatIndex))
                ? const Color(0xFF38BDF8)
                : const Color(0xFF10B981);
            final String compactPostureHeaderText = _flowActive
                ? (isPortrait
                    ? 'R${_currentRakaatIndex + 1}/${_flow.rakaatCount} • Qiyam'
                    : (_flow.prayerSlot == PrayerSlotKind.custom
                        ? 'Rakaat ${_currentRakaatIndex + 1}/${_flow.rakaatCount} • Qiyam'
                        : 'R${_currentRakaatIndex + 1}/${_flow.rakaatCount} • ${_flow.prayerSlot.label(isId: isId)} • Qiyam'))
                : 'Qiyam';

            final Widget rakaatFlowPill = _TopPill(
              compact: isPortrait,
              onTap: _openFlowSetup,
              bg: _flowActive
                  ? hudAccent.withValues(alpha: 0.14)
                  : pillBg,
              border: _flowActive
                  ? hudAccent.withValues(alpha: 0.50)
                  : pillBorder,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  PrayerPostureAvatar(
                    posture: SholatPosture.qiyamRead,
                    size: isPortrait ? 16 : 18,
                    showMat: false,
                    accentColor: _flowActive ? hudAccent : const Color(0xFFD4AF37),
                    figureColor: primaryText,
                  ),
                  const SizedBox(width: 4),
                  Flexible(
                    child: Text(
                      compactPostureHeaderText,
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

            final Widget? sirrHeaderPill = (_flowActive &&
                    _flow.autoPaceSirriyah &&
                    !isPauseOrFinished &&
                    _flow.isSirriyahRakaat(_currentRakaatIndex))
                ? _TopPill(
                    compact: isPortrait,
                    onTap: () {
                      setState(() {
                        _sirrAutoPlayOverride = !_sirrAutoPlayOverride;
                      });
                      _syncSirrAutoPaceTimer();
                    },
                    bg: _isSirrPacingActive
                        ? const Color(0xFF38BDF8).withValues(alpha: 0.18)
                        : pillBg,
                    border: _isSirrPacingActive
                        ? const Color(0xFF38BDF8).withValues(alpha: 0.6)
                        : pillBorder,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          _sirrAutoPlayOverride
                              ? Icons.pause_circle_outline_rounded
                              : Icons.speed_rounded,
                          size: 13.5,
                          color: _isSirrPacingActive
                              ? const Color(0xFF38BDF8)
                              : mutedText,
                        ),
                        if (!isPortrait) ...[
                          const SizedBox(width: 4),
                          Text(
                            _isSirrPacingActive ? 'Sirr ON' : 'Sirr',
                            style: TextStyle(
                              color: _isSirrPacingActive
                                  ? const Color(0xFF7DD3FC)
                                  : primaryText,
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ],
                    ),
                  )
                : null;

            final Widget? lockHeaderPill = (_flowActive && !isPauseOrFinished)
                ? _TopPill(
                    compact: true,
                    onTap: () => setState(() => _touchLocked = true),
                    bg: pillBg,
                    border: pillBorder,
                    child: const Icon(
                      Icons.lock_outline_rounded,
                      size: 14,
                      color: Color(0xFFD4AF37),
                    ),
                  )
                : null;

            final int ayahSec = _flow.interAyahDelaySeconds;
            final int surahSec = _flow.interSurahDelaySeconds;
            final bool hasAnyDelay = ayahSec > 0 || surahSec > 0;
            final String u = isId ? 'd' : 's';
            final String delayPillText = (ayahSec > 0 && surahSec > 0)
                ? (isPortrait
                    ? 'A:$ayahSec$u S:$surahSec$u'
                    : (isId
                        ? 'Ayat $ayahSec$u • Surat $surahSec$u'
                        : 'Ayah $ayahSec$u • Surah $surahSec$u'))
                : ayahSec > 0
                    ? (isPortrait
                        ? 'A:$ayahSec$u'
                        : (isId
                            ? 'Ayat: $ayahSec$u'
                            : 'Ayah: $ayahSec$u'))
                    : surahSec > 0
                        ? (isPortrait
                            ? 'S:$surahSec$u'
                            : (isId
                                ? 'Surat: $surahSec$u'
                                : 'Surah: $surahSec$u'))
                        : (isPortrait
                            ? (isId ? 'Jeda' : '0s')
                            : (isId ? 'Jeda: Off' : 'Pause: Off'));
            final Color delayAccent = surahSec > 0 && ayahSec == 0
                ? const Color(0xFF10B981)
                : const Color(0xFFD4AF37);
            final Widget interAyahPill = _TopPill(
              compact: isPortrait,
              onTap: () => _showInterAyahDelaySheet(context),
              bg: hasAnyDelay
                  ? delayAccent.withValues(alpha: 0.16)
                  : pillBg,
              border: hasAnyDelay
                  ? delayAccent.withValues(alpha: 0.55)
                  : pillBorder,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.timer_outlined,
                    size: 13.5,
                    color: hasAnyDelay ? delayAccent : mutedText,
                  ),
                  const SizedBox(width: 3),
                  Text(
                    delayPillText,
                    style: TextStyle(
                      color: hasAnyDelay
                          ? (effectiveDark
                              ? (surahSec > 0 && ayahSec == 0
                                  ? const Color(0xFF6EE7B7)
                                  : const Color(0xFFFDE68A))
                              : (surahSec > 0 && ayahSec == 0
                                  ? const Color(0xFF065F46)
                                  : const Color(0xFF92400E)))
                          : primaryText,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            );

            final Widget ringRemotePill = ValueListenableBuilder<PrayerRingInputMode>(
              valueListenable: PrayerRingRemoteService.instance.inputModeNotifier,
              builder: (context, ringMode, _) {
                final bool active = ringMode.ringActive;
                final Color accent = ringMode == PrayerRingInputMode.ringOnlySirr
                    ? const Color(0xFFA855F7)
                    : const Color(0xFF10B981);
                return _TopPill(
                  compact: isPortrait,
                  onTap: () => showPrayerRingRemoteSheet(
                    context,
                    forceDark: _localDark,
                  ),
                  bg: active ? accent.withValues(alpha: 0.18) : pillBg,
                  border: active ? accent.withValues(alpha: 0.55) : pillBorder,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        active
                            ? Icons.bluetooth_connected_rounded
                            : Icons.bluetooth_rounded,
                        size: 13.5,
                        color: active ? accent : mutedText,
                      ),
                      if (!isPortrait || active) ...[
                        const SizedBox(width: 3),
                        Text(
                          active
                              ? ringMode.shortBadge(isId)
                              : 'Ring',
                          style: TextStyle(
                            color: active
                                ? (effectiveDark
                                    ? Colors.white
                                    : accent)
                                : primaryText,
                            fontSize: 10.5,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ],
                    ],
                  ),
                );
              },
            );

            final Widget darkTogglePill = _TopPill(
              compact: isPortrait,
              onTap: () {
                final nextDark = !_localDark;
                CamcorderSoundHelper.instance.playToggleClick(isOn: nextDark);
                setState(() => _localDark = nextDark);
              },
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
                  onTap: () {
                    final next = !autoNext;
                    CamcorderSoundHelper.instance.playToggleClick(isOn: next);
                    app.setPrayerAutoNext(next);
                  },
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

            final Widget deviceBadgePill = _TopPill(
              compact: isPortrait,
              large: isTv,
              onTap: () => showDeviceLayoutPickerSheet(
                context,
                forceDark: _localDark,
              ),
              bg: isWide
                  ? const Color(0xFF064E3B).withValues(alpha: 0.35)
                  : pillBg,
              border: isWide
                  ? const Color(0xFF10B981).withValues(alpha: 0.45)
                  : pillBorder,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    isTv
                        ? Icons.tv_rounded
                        : (isTablet
                            ? Icons.tablet_android_rounded
                            : Icons.devices_rounded),
                    size: isTv ? 16 : 13.5,
                    color: isWide ? const Color(0xFF34D399) : mutedText,
                  ),
                  if (isWide) ...[
                    const SizedBox(width: 5),
                    Text(
                      isTv ? 'Smart TV' : 'Tablet',
                      style: TextStyle(
                        color: effectiveDark
                            ? const Color(0xFF6EE7B7)
                            : const Color(0xFF065F46),
                        fontSize: isTv ? 12.5 : 11.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ],
              ),
            );

            final Widget surahTitleBanner = AppFocusableAction(
              borderRadius: 14,
              onTap: _flowActive ? _openFlowSetup : widget.onSelectSurahTap,
              child: Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: isWide ? 10 : 4,
                  vertical: 2,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: isPortrait ? 44 : (isTv ? 54 : 36),
                          height: 1,
                          color:
                              const Color(0xFFD4AF37).withValues(alpha: 0.5),
                        ),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          child: Icon(Icons.auto_awesome,
                              size: isTv ? 16 : 13,
                              color: const Color(0xFFD4AF37)),
                        ),
                        Container(
                          width: isPortrait ? 44 : (isTv ? 54 : 36),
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
                        fontSize: isTv
                            ? 26
                            : (isTablet ? 22 : (isPortrait ? 19 : 17)),
                        color: primaryText,
                      ),
                    ),
                  ],
                ),
              ),
            );

            return Stack(
              children: [
                AbsorbPointer(
                  absorbing: _touchLocked,
                  child: Padding(
                    padding: layout.overscanPadding,
                    child: Column(
                      children: [
                // ── Top Bar (Phone Portrait/Landscape, Tablet & Smart TV) ────
                AnimatedOpacity(
                  duration: const Duration(milliseconds: 250),
                  opacity: useUltraDimBg
                      ? 0.45
                      : (_subtleControls ? 0.35 : 1.0),
                  child: Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: isPortrait ? 10 : (isWide ? 18 : 14),
                      vertical: isPortrait ? 6 : (isTv ? 10 : 7),
                    ),
                    child: isPortrait
                        ? Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Align(
                                      alignment: Alignment.centerLeft,
                                      child: FittedBox(
                                        fit: BoxFit.scaleDown,
                                        alignment: Alignment.centerLeft,
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            sholatMenuPill,
                                            if (_isRakaatContext) ...[
                                              const SizedBox(width: 5),
                                              rakaatFlowPill,
                                            ],
                                            if (AppFlavorConfig.current.flavor !=
                                                AppFlavor.mipray) ...[
                                              const SizedBox(width: 5),
                                              mushafSwitchPill,
                                            ],
                                            const SizedBox(width: 5),
                                            interAyahPill,
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        if (sirrHeaderPill != null) ...[
                                          sirrHeaderPill,
                                          const SizedBox(width: 5),
                                        ],
                                        if (lockHeaderPill != null) ...[
                                          lockHeaderPill,
                                          const SizedBox(width: 5),
                                        ],
                                        ringRemotePill,
                                        const SizedBox(width: 5),
                                        darkTogglePill,
                                        const SizedBox(width: 5),
                                        autoNextPill,
                                      ],
                                    ),
                                  ),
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
                              Expanded(
                                child: Align(
                                  alignment: Alignment.centerLeft,
                                  child: FittedBox(
                                    fit: BoxFit.scaleDown,
                                    alignment: Alignment.centerLeft,
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        sholatMenuPill,
                                        if (_isRakaatContext) ...[
                                          const SizedBox(width: 6),
                                          rakaatFlowPill,
                                        ],
                                        if (AppFlavorConfig.current.flavor !=
                                            AppFlavor.mipray) ...[
                                          const SizedBox(width: 6),
                                          mushafSwitchPill,
                                        ],
                                        const SizedBox(width: 6),
                                        interAyahPill,
                                        if (isWide) ...[
                                          const SizedBox(width: 6),
                                          deviceBadgePill,
                                        ],
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                              if (!isPauseOrFinished) ...[
                                const SizedBox(width: 8),
                                surahTitleBanner,
                                const SizedBox(width: 8),
                              ],
                              Expanded(
                                child: Align(
                                  alignment: Alignment.centerRight,
                                  child: FittedBox(
                                    fit: BoxFit.scaleDown,
                                    alignment: Alignment.centerRight,
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        if (sirrHeaderPill != null) ...[
                                          sirrHeaderPill,
                                          const SizedBox(width: 6),
                                        ],
                                        if (lockHeaderPill != null) ...[
                                          lockHeaderPill,
                                          const SizedBox(width: 6),
                                        ],
                                        ringRemotePill,
                                        const SizedBox(width: 6),
                                        darkTogglePill,
                                        const SizedBox(width: 6),
                                        autoNextPill,
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                  ),
                ),

                // Subtle live Ring Remote feedback pill when a click fires
                if (_ringToastText != null)
                  Container(
                    margin: const EdgeInsets.fromLTRB(12, 0, 12, 4),
                    padding: const EdgeInsets.symmetric(
                        horizontal: 12, vertical: 4),
                    decoration: BoxDecoration(
                      color: const Color(0xFF10B981).withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(
                        color: const Color(0xFF10B981).withValues(alpha: 0.45),
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.bluetooth_connected_rounded,
                          size: 13.5,
                          color: Color(0xFF10B981),
                        ),
                        const SizedBox(width: 5),
                        Text(
                          _ringToastText!,
                          style: TextStyle(
                            color: effectiveDark
                                ? const Color(0xFF6EE7B7)
                                : const Color(0xFF065F46),
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ],
                    ),
                  ),

                // Subtle dismissible DND / TV Remote reminder chip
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
                          Icon(
                              isTv
                                  ? Icons.settings_remote_rounded
                                  : Icons.do_not_disturb_on_rounded,
                              size: isTv ? 15 : 13,
                              color: const Color(0xFFD4AF37)),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              isTv
                                  ? (isId
                                      ? 'Mode Smart TV Aktif • Gunakan Remote ◄ ► untuk navigasi & OK untuk Mic/Pilih'
                                      : 'Smart TV Mode • Use Remote D-Pad to navigate & OK to select')
                                  : (isId
                                      ? 'Aktifkan Mode Hening / DND agar tidak terganggu notifikasi • Layar tetap menyala'
                                      : 'Tip: Enable Do Not Disturb (DND) during prayer • Screen stays awake'),
                              maxLines: 2,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: primaryText.withValues(alpha: 0.8),
                                fontSize: isTv ? 12.5 : 10.5,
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
                  child: Center(
                    child: (isAyahPause ||
                            isSajdahPause ||
                            (_flowActive &&
                                (_phase == _PrayerPhase.aminPause ||
                                    _phase == _PrayerPhase.rakaatPause ||
                                    _phase == _PrayerPhase.finished)))
                        ? ConstrainedBox(
                            constraints: BoxConstraints(
                              maxWidth: layout.readingContentMaxWidth,
                            ),
                            child: isAyahPause
                                ? _buildAyahPauseView(
                                    isId: isId,
                                    primaryText: primaryText,
                                    mutedText: mutedText,
                                    isPortrait: isPortrait,
                                    layout: layout,
                                  )
                                : isSajdahPause
                                    ? _buildSajdahPauseView(
                                        isId: isId,
                                        primaryText: primaryText,
                                        mutedText: mutedText,
                                        useUltraDim: useUltraDimBg,
                                        layout: layout,
                                      )
                                    : _phase == _PrayerPhase.aminPause
                                        ? _buildAminPauseView(
                                            isId: isId,
                                            primaryText: primaryText,
                                            mutedText: mutedText,
                                            layout: layout,
                                          )
                                        : _phase == _PrayerPhase.rakaatPause
                                            ? _buildRakaatPauseView(
                                                isId: isId,
                                                primaryText: primaryText,
                                                mutedText: mutedText,
                                                useUltraDim: useUltraDimBg,
                                                layout: layout,
                                              )
                                            : _buildFinishedView(
                                                isId: isId,
                                                primaryText: primaryText,
                                                mutedText: mutedText,
                                                layout: layout,
                                              ),
                          )
                        : LayoutBuilder(
                            builder: (context, stageConstraints) {
                              final fit = _resolveOpticalFit(
                                surah: surah,
                                ayah: ayah,
                                words: words,
                                centerWidth: stageConstraints.maxWidth,
                                centerHeight: stageConstraints.maxHeight,
                                layout: layout,
                                showBasmalahBanner: showBasmalahBanner,
                                showSajdahBadge: showSajdahBadge,
                              );
                              return ConstrainedBox(
                                constraints: BoxConstraints(
                                  maxWidth: fit.stageMaxWidth,
                                ),
                                child: _buildAyahDisplay(
                                  surah: surah,
                                  ayah: ayah,
                                  surahEn: surahEn,
                                  words: words,
                                  activeWordIdx: activeWordIdx,
                                  fit: fit,
                                  readText: readText,
                                  unreadText: unreadText,
                                  activeBacklight: activeBacklight,
                                  activeWordColor: activeWordColor,
                                  mutedText: mutedText,
                                  showBasmalahBanner: showBasmalahBanner,
                                  showSajdahBadge: showSajdahBadge,
                                  isId: isId,
                                  isPortrait: isPortrait,
                                  layout: layout,
                                ),
                              );
                            },
                          ),
                  ),
                ),

                // ── Bottom Control Bar (Portrait & Landscape Adaptive) ─────
                AnimatedOpacity(
                  duration: const Duration(milliseconds: 280),
                  opacity: useUltraDimBg
                      ? 0.30
                      : (_subtleControls ? 0.28 : 1.0),
                  child: AnimatedBuilder(
                    animation: Listenable.merge([
                      app.modeNotifier,
                      app.autoTalqinNotifier,
                      app.sambungAyatNotifier,
                      app.liveMicLevelNotifier,
                    ]),
                    builder: (context, _) {
                      final bool isTajweedActive =
                          app.currentMode == AppMode.tajweed;
                      final bool isTalqinActive = app.autoTalqinEnabled;
                      final bool isSambungActive = app.sambungAyatEnabled;
                      final double liveLevel = app.liveMicLevelNotifier.value;

                      final Widget tajwidBtn = _MicSideFeatureButton(
                        compact: isPortrait,
                        large: isWide,
                        icon: isTajweedActive
                            ? Icons.record_voice_over_rounded
                            : Icons.record_voice_over_outlined,
                        label: isId ? 'Tajwid' : 'Tajweed',
                        isActive: isTajweedActive,
                        activeColor: const Color(0xFF10B981),
                        pillBg: pillBg,
                        pillBorder: pillBorder,
                        fg: primaryText,
                        muted: mutedText,
                        onTap: widget.onToggleTajweed ?? () {},
                      );

                      final Widget talqinBtn = _MicSideFeatureButton(
                        compact: isPortrait,
                        large: isWide,
                        icon: isTalqinActive
                            ? Icons.hearing_rounded
                            : Icons.hearing_outlined,
                        label: 'Talqin',
                        isActive: isTalqinActive,
                        activeColor: const Color(0xFF38BDF8),
                        pillBg: pillBg,
                        pillBorder: pillBorder,
                        fg: primaryText,
                        muted: mutedText,
                        onTap: widget.onToggleAutoTalqin ?? () {},
                      );

                      final Widget sambungBtn = _MicSideFeatureButton(
                        compact: isPortrait,
                        large: isWide,
                        icon: isSambungActive
                            ? Icons.import_contacts_rounded
                            : Icons.import_contacts_outlined,
                        label: isId ? 'Sambung' : 'Relay',
                        isActive: isSambungActive,
                        activeColor: const Color(0xFF818CF8),
                        pillBg: pillBg,
                        pillBorder: pillBorder,
                        fg: primaryText,
                        muted: mutedText,
                        onTap: widget.onToggleSambungAyat ?? () {},
                      );

                      final bool isMiPrayOnly =
                          AppFlavorConfig.current.flavor == AppFlavor.mipray;

                      final Widget homeBtn = _MicSideFeatureButton(
                        compact: isPortrait,
                        large: isWide,
                        icon: Icons.home_rounded,
                        label: isId ? 'Home' : 'Home',
                        isActive: false,
                        activeColor: const Color(0xFF10B981),
                        pillBg: pillBg,
                        pillBorder: pillBorder,
                        fg: primaryText,
                        muted: mutedText,
                        onTap: () {
                          CamcorderSoundHelper.instance
                              .playToggleClick(isOn: false);
                          if (widget.onHomeTap != null) {
                            widget.onHomeTap!();
                          } else {
                            widget.onExit();
                          }
                        },
                      );

                      final Widget voiceSearchBtn = _MicSideFeatureButton(
                        compact: isPortrait,
                        large: isWide,
                        icon: Icons.mic_rounded,
                        label: isId ? 'Cari Ayat' : 'Find Ayah',
                        isActive: widget.isVoiceSearching,
                        activeColor: const Color(0xFF10B981),
                        pillBg: pillBg,
                        pillBorder: pillBorder,
                        fg: primaryText,
                        muted: mutedText,
                        onTap: () {
                          CamcorderSoundHelper.instance
                              .playToggleClick(isOn: true);
                          widget.onVoiceSearchToggle?.call();
                        },
                      );

                      final Widget tesMicBtn = _MicSideFeatureButton(
                        compact: isPortrait,
                        large: isWide,
                        icon: Icons.graphic_eq_rounded,
                        label: isId ? 'Tes Mic' : 'Test Mic',
                        isActive: widget.isRecording && liveLevel >= 0.14,
                        activeColor: const Color(0xFFF59E0B),
                        pillBg: pillBg,
                        pillBorder: pillBorder,
                        fg: primaryText,
                        muted: mutedText,
                        onTap: () {
                          CamcorderSoundHelper.instance.playToggleClick(isOn: true);
                          _showMicTestSheet(context);
                        },
                      );

                      final Widget mushafBottomBtn = _MicSideFeatureButton(
                        compact: isPortrait,
                        large: isWide,
                        icon: Icons.auto_stories_rounded,
                        label: 'Mushaf',
                        isActive: true,
                        activeColor: const Color(0xFF10B981),
                        pillBg: pillBg,
                        pillBorder: pillBorder,
                        fg: primaryText,
                        muted: mutedText,
                        onTap: () {
                          CamcorderSoundHelper.instance.playToggleClick(isOn: false);
                          unawaited(
                            AppState.instance.switchPrayerToMushaf(enableMushaf: true),
                          );
                        },
                      );

                      final double micSize = isTv
                          ? 72
                          : (isTablet ? 64 : (isPortrait ? 54 : 60));
                      final Widget micButton = AppFocusableAction(
                        autofocus: isTv,
                        borderRadius: 999,
                        focusColor: const Color(0xFFFBBF24),
                        onTap: () {
                          CamcorderSoundHelper.instance.playRecordChime(
                            isStart: !widget.isRecording,
                          );
                          widget.onToggleRecord();
                        },
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 220),
                          width: micSize,
                          height: micSize,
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
                              width: isTv ? 2.8 : 2.2,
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
                          child: ValueListenableBuilder<ModelDownloadProgress>(
                            valueListenable:
                                AppState.instance.modelDownloadNotifier,
                            builder: (context, dl, _) {
                              if (dl.isDownloading && !widget.isRecording) {
                                final bool hasProgress = dl.loadedBytes > 0;
                                final double ringSize =
                                    isTv ? 42 : (isTablet ? 36 : 30);
                                return FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Stack(
                                    alignment: Alignment.center,
                                    children: [
                                      SizedBox(
                                        width: ringSize,
                                        height: ringSize,
                                        child: CircularProgressIndicator(
                                          value: hasProgress
                                              ? dl.progress.clamp(0.0, 1.0)
                                              : null,
                                          strokeWidth: 2.5,
                                          color: const Color(0xFFFBBF24),
                                          backgroundColor: primaryText
                                              .withValues(alpha: 0.2),
                                        ),
                                      ),
                                      if (hasProgress)
                                        Text(
                                          '${dl.percent}%',
                                          style: TextStyle(
                                            color: primaryText,
                                            fontSize: isTv ? 11.5 : 9.5,
                                            fontWeight: FontWeight.w800,
                                          ),
                                        ),
                                    ],
                                  ),
                                );
                              }
                              return Icon(
                                widget.isRecording
                                    ? (AppState.instance.isPrayerAsrPaused
                                        ? Icons.mic_off_rounded
                                        : Icons.mic_rounded)
                                    : Icons.mic_none_rounded,
                                size: isTv
                                    ? 32
                                    : (isTablet ? 28 : (isPortrait ? 24 : 27)),
                                color: widget.isRecording
                                    ? (AppState.instance.isPrayerAsrPaused
                                        ? Colors.white54
                                        : (_autoWakeListeningActive
                                            ? const Color(0xFF34D399)
                                            : const Color(0xFFFBBF24)))
                                    : primaryText,
                              );
                            },
                          ),
                        ),
                      );

                      final Widget timerText = Text(
                        _formatTimer(_recSeconds),
                        style: TextStyle(
                          color: mutedText,
                          fontSize:
                              isTv ? 18 : (isTablet ? 16.5 : (isPortrait ? 14 : 15.5)),
                          fontWeight: FontWeight.w600,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      );

                      final Widget waveform = AnimatedBuilder(
                        animation: _waveController,
                        builder: (context, _) {
                          final bool activeWave = widget.isRecording &&
                              !AppState.instance.isPrayerAsrPaused;
                          final int barCount = isPortrait ? 6 : 8;
                          final double boost =
                              activeWave ? (0.35 + liveLevel * 0.65) : 0.0;
                          return Row(
                            mainAxisSize: MainAxisSize.min,
                            children: List.generate(barCount, (idx) {
                              final double phase =
                                  (_waveController.value * 2 * math.pi) +
                                      (idx * 0.55);
                              final double h = activeWave
                                  ? 6.0 +
                                      (math.sin(phase).abs() * 16.0 * boost)
                                  : (idx < 4 ? 9.0 - idx * 1.1 : 4.0);
                              return Container(
                                width: isPortrait ? 3.0 : 3.2,
                                height: h,
                                margin: EdgeInsets.symmetric(
                                    horizontal: isPortrait ? 1.5 : 1.8),
                                decoration: BoxDecoration(
                                  color: activeWave
                                      ? (_autoWakeListeningActive
                                          ? const Color(0xFF10B981)
                                              .withValues(alpha: 0.78)
                                          : const Color(0xFFF59E0B)
                                              .withValues(alpha: 0.72))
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
                      );

                      return Padding(
                        padding: EdgeInsets.fromLTRB(
                          isPortrait ? 12 : 18,
                          4,
                          isPortrait ? 12 : 18,
                          isPortrait ? 10 : 12,
                        ),
                        child: isPortrait
                            ? Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: isMiPrayOnly
                                          ? [
                                              homeBtn,
                                              const SizedBox(width: 8),
                                              voiceSearchBtn,
                                              const SizedBox(width: 8),
                                              tesMicBtn,
                                            ]
                                          : [
                                              homeBtn,
                                              const SizedBox(width: 8),
                                              tajwidBtn,
                                              const SizedBox(width: 8),
                                              talqinBtn,
                                              const SizedBox(width: 8),
                                              sambungBtn,
                                              const SizedBox(width: 8),
                                              voiceSearchBtn,
                                              const SizedBox(width: 8),
                                              tesMicBtn,
                                              const SizedBox(width: 8),
                                              mushafBottomBtn,
                                            ],
                                    ),
                                  ),
                                  const SizedBox(height: 8),
                                  Row(
                                    children: [
                                      _NavButton(
                                        compact: true,
                                        icon: Icons.fast_rewind_rounded,
                                        label: 'Prev',
                                        bg: pillBg,
                                        border: pillBorder,
                                        fg: primaryText,
                                        onTap: () => _stepAyah(-1),
                                      ),
                                      const Spacer(),
                                      timerText,
                                      const SizedBox(width: 12),
                                      micButton,
                                      const SizedBox(width: 12),
                                      waveform,
                                      const Spacer(),
                                      _NavButton(
                                        compact: true,
                                        icon: Icons.fast_forward_rounded,
                                        label: 'Next',
                                        bg: pillBg,
                                        border: pillBorder,
                                        fg: primaryText,
                                        onTap: () => _stepAyah(1),
                                      ),
                                    ],
                                  ),
                                ],
                              )
                            : Center(
                                child: ConstrainedBox(
                                  constraints: BoxConstraints(
                                    maxWidth: isTv
                                        ? 1080
                                        : (isTablet ? 860 : double.infinity),
                                  ),
                                  child: Row(
                                    children: [
                                      _NavButton(
                                        compact: false,
                                        large: isWide,
                                        icon: Icons.fast_rewind_rounded,
                                        label: 'Prev',
                                        bg: pillBg,
                                        border: pillBorder,
                                        fg: primaryText,
                                        onTap: () => _stepAyah(-1),
                                      ),
                                      const SizedBox(width: 10),
                                      Expanded(
                                        child: FittedBox(
                                          fit: BoxFit.scaleDown,
                                          alignment: Alignment.centerRight,
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: isMiPrayOnly
                                                ? [
                                                    homeBtn,
                                                    const SizedBox(width: 8),
                                                    voiceSearchBtn,
                                                    const SizedBox(width: 12),
                                                    timerText,
                                                  ]
                                                : [
                                                    homeBtn,
                                                    const SizedBox(width: 8),
                                                    tajwidBtn,
                                                    const SizedBox(width: 8),
                                                    talqinBtn,
                                                    const SizedBox(width: 12),
                                                    timerText,
                                                  ],
                                          ),
                                        ),
                                      ),
                                      SizedBox(width: isTv ? 18 : 14),
                                      micButton,
                                      SizedBox(width: isTv ? 18 : 14),
                                      Expanded(
                                        child: FittedBox(
                                          fit: BoxFit.scaleDown,
                                          alignment: Alignment.centerLeft,
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: isMiPrayOnly
                                                ? [
                                                    waveform,
                                                    const SizedBox(width: 12),
                                                    tesMicBtn,
                                                  ]
                                                : [
                                                    waveform,
                                                    const SizedBox(width: 12),
                                                    sambungBtn,
                                                    const SizedBox(width: 8),
                                                    voiceSearchBtn,
                                                    const SizedBox(width: 8),
                                                    tesMicBtn,
                                                    const SizedBox(width: 8),
                                                    mushafBottomBtn,
                                                  ],
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 10),
                                      _NavButton(
                                        compact: false,
                                        large: isWide,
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
                      );
                    },
                  ),
                ),
                ],
              ),
            ),
                ),
                if (_touchLocked)
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: isPortrait ? 16 : 20,
                    child: Center(
                      child: GestureDetector(
                        onLongPress: () {
                          CamcorderSoundHelper.instance
                              .playToggleClick(isOn: false);
                          setState(() => _touchLocked = false);
                        },
                        onDoubleTap: () {
                          CamcorderSoundHelper.instance
                              .playToggleClick(isOn: false);
                          setState(() => _touchLocked = false);
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 9,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.85),
                            borderRadius: BorderRadius.circular(24),
                            border: Border.all(
                              color: const Color(0xFFD4AF37)
                                  .withValues(alpha: 0.75),
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.45),
                                blurRadius: 16,
                              ),
                            ],
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                Icons.lock_rounded,
                                size: 16,
                                color: Color(0xFFD4AF37),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                isId
                                    ? 'Layar Terkunci (Tahan / Ketuk 2x untuk Buka)'
                                    : 'Screen Locked (Hold / Double-Tap to Unlock)',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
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
    );
        },
      ),
    );
  }

  Widget _buildAyahDisplay({
    required int surah,
    required int ayah,
    required String surahEn,
    required List<String> words,
    required int activeWordIdx,
    required PrayerOpticalFitResult fit,
    required Color readText,
    required Color unreadText,
    required Color activeBacklight,
    required Color activeWordColor,
    required Color mutedText,
    required bool showBasmalahBanner,
    required bool showSajdahBadge,
    required bool isId,
    required bool isPortrait,
    required DeviceLayoutMetrics layout,
  }) {
    final double fontSize = fit.fontSize;
    final double wordPadH = PrayerOpticalFontSolver.wordPillPadH(fontSize);
    final double padH = PrayerOpticalFontSolver.stageHorizontalPadding(layout);
    final String footerText = _flowActive && _phase == _PrayerPhase.surah
        ? '$surahEn  •  Ayat $ayah / ${_currentRakaat.endAyah}'
        : '$surahEn  •  Ayat $ayah / ${QuranMetadata.getAyahCount(surah)}';
    final bool isTv = layout.isTv;
    final bool isWide = layout.isWide;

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
              horizontal: padH,
              vertical: isTv ? 8 : 4,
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
                      fontSize: (fontSize * 0.56)
                          .clamp(20.0, isTv ? 42.0 : (isWide ? 36.0 : 28.0)),
                      color: const Color(0xFFD4AF37).withValues(alpha: 0.90),
                      height: 1.45,
                    ),
                  ),
                  SizedBox(height: isTv ? 10 : 6),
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
                              padding: EdgeInsets.symmetric(
                                  horizontal: wordPadH, vertical: 2),
                              decoration: BoxDecoration(
                                color: ((widget.isRecording ||
                                            _isSirrPacingActive) &&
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
                                  height: fit.lineHeight,
                                  color: widget.controller
                                          .isWordYellow(ayah, i, surah: surah)
                                      ? const Color(0xFFFBBF24)
                                      : ((widget.controller.isWordRead(
                                                  ayah, i,
                                                  surah: surah) ||
                                              (_isSirrPacingActive &&
                                                  i < _sirrWordCursor))
                                          ? readText
                                          : ((widget.isRecording ||
                                                      _isSirrPacingActive) &&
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
                const SizedBox(height: 8),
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
                          fontSize: isTv ? 18 : (isWide ? 16 : 14),
                          fontWeight: FontWeight.w500,
                          letterSpacing: 0.3,
                        ),
                      ),
                    ),
                    if (fit.requiresScroll)
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 2),
                        decoration: BoxDecoration(
                          color: const Color(0xFF10B981).withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color:
                                const Color(0xFF10B981).withValues(alpha: 0.35),
                          ),
                        ),
                        child: Text(
                          isId ? 'Auto-Scroll' : 'Teleprompter',
                          style: const TextStyle(
                            color: Color(0xFF34D399),
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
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

  Widget _buildSajdahPauseView({
    required bool isId,
    required Color primaryText,
    required Color mutedText,
    required bool useUltraDim,
    required DeviceLayoutMetrics layout,
  }) {
    final bool isTv = layout.isTv;
    final bool isWide = layout.isWide;
    const Color gold = Color(0xFFD4AF37);
    final Color calmText =
        useUltraDim ? Colors.white.withValues(alpha: 0.85) : primaryText;

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 10),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (_flowActive) ...[
              PrayerRakaatAndPostureHud(
                currentRakaatOneBased: _currentRakaatIndex + 1,
                totalRakaats: _flow.rakaatCount,
                posture: SholatPosture.sujudTilawah,
                slotKind: _flow.prayerSlot,
                isSirriyah: _flow.isSirriyahRakaat(_currentRakaatIndex),
                isId: isId,
                isDark: true,
                compact: !isWide,
              ),
              const SizedBox(height: 12),
            ],
            PrayerPostureAvatar(
              posture: SholatPosture.sujudTilawah,
              size: isTv ? 104 : (isWide ? 90 : 78),
              accentColor: gold,
              figureColor: calmText,
            ),
            const SizedBox(height: 8),
            Text(
              'سجدة التلاوة',
              textDirection: TextDirection.rtl,
              style: TextStyle(
                fontFamily: QuranTypography.quranWordsFont,
                fontSize: isTv ? 36 : 28,
                color: gold,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              isId ? 'Jeda Sujud Tilawah' : 'Sujud Tilawah Pause',
              style: TextStyle(
                color: calmText,
                fontSize: 15,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 12),
            _buildCountdownRing(
              remaining: _pauseRemainingSeconds,
              total: _pauseTotalSeconds,
              accentColor: gold,
              numberColor: calmText,
              mutedText: mutedText,
              isId: isId,
              size: isTv ? 148 : (isWide ? 130 : 112),
            ),
            const SizedBox(height: 10),
            Text(
              SholatPosture.sujudTilawah.arabicDhikr,
              textDirection: TextDirection.rtl,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontFamily: QuranTypography.quranWordsFont,
                fontSize: isTv ? 24 : 20,
                color: calmText.withValues(alpha: 0.9),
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
                    foregroundColor: calmText,
                    side: BorderSide(color: mutedText.withValues(alpha: 0.35)),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  onPressed: () => _addPauseSeconds(5),
                  icon: const Icon(Icons.add_rounded, size: 16),
                  label: Text(isId ? '+5 detik' : '+5 sec'),
                ),
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: gold,
                    foregroundColor: Colors.black,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  onPressed: _completeSajdahPause,
                  icon: const Icon(Icons.skip_next_rounded, size: 18),
                  label: Text(
                    isId ? 'Bangun & Lanjut Baca' : 'Resume Recitation',
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                ),
              ],
            ),
          ],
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
    required DeviceLayoutMetrics layout,
  }) {
    final bool isTv = layout.isTv;
    final bool isWide = layout.isWide;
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
                            ? 'Jeda Antar Surat • Ganti Surah'
                            : 'Inter-Surah Pause • Next Surah')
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
              size: isTv ? 160 : (isWide ? 142 : (isPortrait ? 132 : 118)),
            ),
            const SizedBox(height: 14),
            if (_pendingIsSurahTransition) ...[
              Text(
                isId
                    ? 'Selesai: ${_surahNameEn(_pendingFromSurah)}'
                    : 'Finished: ${_surahNameEn(_pendingFromSurah)}',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: mutedText,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 4),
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
                    ? 'Membuka: Surah $nextSurahEn • Ayat 1'
                    : 'Opening: $nextSurahEn • Ayah 1',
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
    required DeviceLayoutMetrics layout,
  }) {
    final r = _currentRakaat;
    final String nextSurahAr = QuranMetadata.getSurahNameArabic(r.surahNumber);
    final String nextSurahLabel =
        '${_surahNameEn(r.surahNumber)} (${r.startAyah}–${r.endAyah})';
    final bool isTv = layout.isTv;
    final bool isWide = layout.isWide;

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            PrayerRakaatAndPostureHud(
              currentRakaatOneBased: _currentRakaatIndex + 1,
              totalRakaats: _flow.rakaatCount,
              posture: SholatPosture.qiyamRead,
              slotKind: _flow.prayerSlot,
              isSirriyah: _flow.isSirriyahRakaat(_currentRakaatIndex),
              isId: isId,
              isDark: _localDark,
              compact: !isWide,
            ),
            const SizedBox(height: 10),
            Text(
              'آمِين',
              textDirection: TextDirection.rtl,
              style: TextStyle(
                fontFamily: QuranTypography.quranWordsFont,
                fontSize: isTv ? 56 : (isWide ? 48 : 40),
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
              size: isTv ? 152 : (isWide ? 134 : 112),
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
    required DeviceLayoutMetrics layout,
  }) {
    final bool isTv = layout.isTv;
    final bool isWide = layout.isWide;
    final bool isTasyahudAwal = _flow.isTasyahudAwalAfter(_currentRakaatIndex);
    final bool includeQunut =
        _flow.shouldQunutAfterRakaat(_currentRakaatIndex);
    final bool isManual = _flow.transitionMode == PrayerTransitionMode.manual;
    final bool isAutoWake =
        _flow.transitionMode == PrayerTransitionMode.autoWake;
    final double progress = (_pauseTotalSeconds > 0 && !isManual)
        ? (_pauseRemainingSeconds / _pauseTotalSeconds).clamp(0.0, 1.0)
        : 1.0;

    final SholatPauseTimelineSnapshot timeline = SholatSubPhaseTimeline.evaluate(
      totalSeconds: _pauseTotalSeconds > 0
          ? _pauseTotalSeconds
          : _flow.delayAfterRakaat(_currentRakaatIndex),
      elapsedSeconds: isManual ? 0 : _pauseElapsedSeconds,
      isTasyahudAwal: isTasyahudAwal,
      includeQunut: includeQunut,
    );
    final SholatPosture activePosture = timeline.activePosture;

    final String phaseTitle = isTasyahudAwal
        ? (isId
            ? 'Ruku\', Sujud & Tasyahud Awal (Rakaat ${_currentRakaatIndex + 1} / ${_flow.rakaatCount})'
            : 'Ruku\', Sujud & First Tashahhud (Rakaat ${_currentRakaatIndex + 1} / ${_flow.rakaatCount})')
        : includeQunut
            ? (isId
                ? 'Ruku\', Qunut Subuh & Sujud (Rakaat ${_currentRakaatIndex + 1} / ${_flow.rakaatCount})'
                : 'Ruku\', Fajr Qunut & Sujud (Rakaat ${_currentRakaatIndex + 1} / ${_flow.rakaatCount})')
            : (isId
                ? 'Ruku\' & Sujud (Selesai Rakaat ${_currentRakaatIndex + 1} / ${_flow.rakaatCount})'
                : 'Ruku\' & Sujud (Rakaat ${_currentRakaatIndex + 1} / ${_flow.rakaatCount} Done)');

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
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              PrayerRakaatAndPostureHud(
                currentRakaatOneBased: _currentRakaatIndex + 1,
                totalRakaats: _flow.rakaatCount,
                posture: activePosture,
                slotKind: _flow.prayerSlot,
                isSirriyah: _flow.isSirriyahRakaat(_currentRakaatIndex),
                isId: isId,
                isDark: true,
                compact: !isWide,
              ),
              const SizedBox(height: 10),
              Text(
                phaseTitle,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: calmMuted,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0.2,
                ),
              ),
              const SizedBox(height: 12),

              // Live Posture Illustration + Center Countdown (or Manual Tap)
              Wrap(
                spacing: 16,
                runSpacing: 12,
                alignment: WrapAlignment.center,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: const Color(0xFF10B981).withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(
                        color: const Color(0xFF10B981).withValues(alpha: 0.38),
                      ),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        AnimatedSwitcher(
                          duration: const Duration(milliseconds: 280),
                          child: PrayerPostureAvatar(
                            key: ValueKey(activePosture),
                            posture: activePosture,
                            size: isTv ? 98 : (isWide ? 84 : 74),
                            accentColor: activePosture == SholatPosture.qunut
                                ? const Color(0xFFD4AF37)
                                : const Color(0xFF10B981),
                            figureColor: calmText,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          activePosture.label(isId: isId),
                          style: TextStyle(
                            color: calmText,
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (!isManual)
                    SizedBox(
                      width: isTv ? 134 : (isWide ? 118 : 102),
                      height: isTv ? 134 : (isWide ? 118 : 102),
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          SizedBox(
                            width: isTv ? 128 : (isWide ? 112 : 96),
                            height: isTv ? 128 : (isWide ? 112 : 96),
                            child: CircularProgressIndicator(
                              value: progress,
                              strokeWidth: 4,
                              backgroundColor: Colors.white12,
                              valueColor: AlwaysStoppedAnimation<Color>(
                                _autoWakeListeningActive
                                    ? const Color(0xFF10B981)
                                    : const Color(0xFFD4AF37)
                                        .withValues(alpha: 0.78),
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
                                  fontSize: 32,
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
                          horizontal: 20, vertical: 14),
                      decoration: BoxDecoration(
                        color: const Color(0xFF10B981).withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(
                          color:
                              const Color(0xFF10B981).withValues(alpha: 0.45),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.touch_app_rounded,
                              color: Color(0xFF34D399), size: 22),
                          const SizedBox(width: 10),
                          Text(
                            isId
                                ? 'Ketuk Layar untuk Rakaat ${_currentRakaatIndex + 2}'
                                : 'Tap Screen for Rakaat ${_currentRakaatIndex + 2}',
                            style: TextStyle(
                              color: calmText,
                              fontSize: 14.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),

              const SizedBox(height: 10),

              // Active Posture Dhikr Cue + Extended Qunut Prompt if Qunut
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.04),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: Colors.white10),
                ),
                child: Column(
                  children: [
                    Text(
                      activePosture.arabicDhikr,
                      textDirection: TextDirection.rtl,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontFamily: QuranTypography.quranWordsFont,
                        fontSize: isTv ? 24 : 19,
                        color: const Color(0xFFD4AF37).withValues(alpha: 0.9),
                      ),
                    ),
                    if (activePosture.latinCue != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(
                          activePosture.latinCue!,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: calmMuted,
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                  ],
                ),
              ),

              const SizedBox(height: 10),

              // Horizontal Ruku' -> I'tidal -> Sujud -> Tasyahud Sequence Stepper
              Wrap(
                spacing: 5,
                runSpacing: 5,
                alignment: WrapAlignment.center,
                children: [
                  for (int i = 0; i < timeline.steps.length; i++)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: i == timeline.activeIndex
                            ? const Color(0xFF10B981).withValues(alpha: 0.22)
                            : i < timeline.activeIndex
                                ? Colors.white.withValues(alpha: 0.08)
                                : Colors.transparent,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: i == timeline.activeIndex
                              ? const Color(0xFF10B981)
                              : Colors.white12,
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          PrayerPostureAvatar(
                            posture: timeline.steps[i].posture,
                            size: 16,
                            showMat: false,
                            accentColor: i == timeline.activeIndex
                                ? const Color(0xFF34D399)
                                : const Color(0xFFD4AF37),
                            figureColor: calmText,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            timeline.steps[i].posture.shortLabel(isId: isId),
                            style: TextStyle(
                              color: i == timeline.activeIndex
                                  ? const Color(0xFF6EE7B7)
                                  : calmMuted,
                              fontSize: 10.5,
                              fontWeight: i == timeline.activeIndex
                                  ? FontWeight.w800
                                  : FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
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
    required DeviceLayoutMetrics layout,
  }) {
    final bool isTv = layout.isTv;
    final bool isWide = layout.isWide;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (AppState.instance.isKidsMode) ...[
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 520),
                child: MiPrayKidsCelebrationBanner(
                  title: isId
                      ? 'MasyaAllah! Sholat Selesai! 🏆'
                      : 'MashaAllah! Prayer Complete! 🏆',
                  subtitle: isId
                      ? 'Hebat! ${_flow.rakaatCount} rakaat selesai & stiker hari ini terbuka!'
                      : 'Awesome! ${_flow.rakaatCount} rakaats done & daily star unlocked!',
                  xpBadge: '+50 XP',
                ),
              ),
              const SizedBox(height: 12),
            ],
            PrayerRakaatAndPostureHud(
              currentRakaatOneBased: _flow.rakaatCount,
              totalRakaats: _flow.rakaatCount,
              posture: SholatPosture.salam,
              slotKind: _flow.prayerSlot,
              isSirriyah: false,
              isId: isId,
              isDark: true,
              compact: !isWide,
            ),
            const SizedBox(height: 10),
            PrayerPostureAvatar(
              posture: SholatPosture.salam,
              size: isTv ? 92 : (isWide ? 80 : 68),
              accentColor: const Color(0xFFD4AF37),
              figureColor: primaryText,
            ),
            const SizedBox(height: 6),
            Text(
              'الْحَمْدُ لِلَّهِ',
              textDirection: TextDirection.rtl,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontFamily: QuranTypography.quranWordsFont,
                fontSize: isTv ? 54 : (isWide ? 44 : 38),
                color: const Color(0xFFD4AF37).withValues(alpha: 0.9),
              ),
            ),
            const SizedBox(height: 4),
            Text(
              isId
                  ? 'Tasyahud Akhir & Salam • ${_flow.rakaatCount} Rakaat Selesai'
                  : 'Final Tashahhud & Salam • ${_flow.rakaatCount} Rakaats Completed',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: primaryText.withValues(alpha: 0.85),
                fontSize: 14.5,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 14),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: PrayerBadaSholatDzikirPanel(
                activeSlot: _flow.prayerSlot,
                isId: isId,
                primaryText: primaryText,
                mutedText: mutedText,
              ),
            ),
            const SizedBox(height: 16),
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

  Future<void> _showPrayerAdaptiveSheet(
    BuildContext context, {
    required WidgetBuilder builder,
    double radius = 22,
  }) {
    return showAdaptiveModalSheet<void>(
      context: context,
      clipRadius: radius,
      builder: (ctx) {
        final bool asCentered = DialogTokens.isWideModal(ctx);
        return Align(
          alignment: asCentered ? Alignment.center : Alignment.bottomCenter,
          heightFactor: 1.0,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: AppState.instance.layoutMetrics(ctx).sheetMaxWidth,
              maxHeight: MediaQuery.sizeOf(ctx).height * 0.86,
            ),
            child: Material(
              color: _localDark ? const Color(0xFF14181D) : Colors.white,
              borderRadius: DialogTokens.modalBorderRadius(ctx, radius),
              clipBehavior: Clip.antiAlias,
              child: builder(ctx),
            ),
          ),
        );
      },
    );
  }

  void _showInterAyahDelaySheet(BuildContext context) {
    final bool isId = AppState.instance.isIndonesian;
    int draftAyahDelay = _flow.interAyahDelaySeconds;
    int draftSurahDelay = _flow.interSurahDelaySeconds;
    int draftAminDelay = _flow.aminDelaySeconds;
    _showPrayerAdaptiveSheet(
      context,
      radius: 22,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          final Color fg = _localDark ? Colors.white : const Color(0xFF1A1F24);
          final Color muted = _localDark ? Colors.white60 : Colors.black54;
          final Color cardBg = _localDark
              ? const Color(0xFF1B2129)
              : const Color(0xFFF8F9FA);
          final Color cardBorder = _localDark
              ? Colors.white.withValues(alpha: 0.10)
              : Colors.black.withValues(alpha: 0.08);
          final Color chipBg = _localDark
              ? const Color(0xFF252D38)
              : const Color(0xFFEAECEF);
          const Color gold = Color(0xFFD4AF37);
          const Color emerald = Color(0xFF10B981);
          const Color sky = Color(0xFF38BDF8);

          Widget buildDelayCard({
            required IconData icon,
            required Color accent,
            required Color selectedLabelColor,
            required String title,
            required String subtitle,
            required int value,
            required int max,
            required List<int> presets,
            required ValueChanged<int> onChanged,
          }) {
            return Container(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
              decoration: BoxDecoration(
                color: cardBg,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: value > 0
                      ? accent.withValues(alpha: 0.45)
                      : cardBorder,
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(6),
                        decoration: BoxDecoration(
                          color: accent.withValues(alpha: 0.15),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Icon(icon, color: accent, size: 17),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              title,
                              style: TextStyle(
                                color: fg,
                                fontSize: 13.5,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(height: 1),
                            Text(
                              subtitle,
                              style: TextStyle(color: muted, fontSize: 11),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(
                          color: accent.withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          value == 0
                              ? (isId ? 'Off' : 'Off')
                              : '$value ${isId ? "dtk" : "s"}',
                          style: TextStyle(
                            color: accent,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ],
                  ),
                  Slider(
                    value: value.toDouble(),
                    min: 0,
                    max: max.toDouble(),
                    divisions: max,
                    activeColor: accent,
                    onChanged: (v) => onChanged(v.round()),
                  ),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final sec in presets)
                        ChoiceChip(
                          visualDensity: VisualDensity.compact,
                          label: Text(
                            sec == 0 ? 'Off' : '$sec${isId ? "d" : "s"}',
                            style: TextStyle(
                              color: value == sec ? selectedLabelColor : fg,
                              fontWeight: FontWeight.w700,
                              fontSize: 11.5,
                            ),
                          ),
                          selected: value == sec,
                          selectedColor: accent,
                          backgroundColor: chipBg,
                          side: BorderSide(
                            color: value == sec ? accent : cardBorder,
                          ),
                          onSelected: (_) => onChanged(sec),
                        ),
                    ],
                  ),
                ],
              ),
            );
          }

          return SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 18),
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
                              ? 'Pengaturan Jeda Ayat & Surat'
                              : 'Ayah & Surah Pause Settings',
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
                  const SizedBox(height: 8),

                  // ── Card 1: Jeda Antar Ayat ────────────────────────────
                  buildDelayCard(
                    icon: Icons.short_text_rounded,
                    accent: gold,
                    selectedLabelColor: Colors.black,
                    title: isId ? '1. Jeda Antar Ayat' : '1. Inter-Ayah Pause',
                    subtitle: isId
                        ? 'Countdown setiap pindah ayat dalam surat yang sama'
                        : 'Countdown between ayahs within the same surah',
                    value: draftAyahDelay,
                    max: 15,
                    presets: const [0, 2, 3, 5, 8, 10],
                    onChanged: (v) => setModalState(() => draftAyahDelay = v),
                  ),
                  const SizedBox(height: 12),

                  // ── Card 2: Jeda Antar Surat ───────────────────────────
                  buildDelayCard(
                    icon: Icons.auto_stories_rounded,
                    accent: emerald,
                    selectedLabelColor: Colors.white,
                    title:
                        isId ? '2. Jeda Antar Surat' : '2. Inter-Surah Pause',
                    subtitle: isId
                        ? 'Countdown selesai 1 surat sebelum membuka surat berikutnya'
                        : 'Countdown after finishing a surah before opening the next',
                    value: draftSurahDelay,
                    max: 30,
                    presets: const [0, 3, 5, 8, 10, 15],
                    onChanged: (v) => setModalState(() => draftSurahDelay = v),
                  ),

                  // ── Card 3: Jeda Aamiin (Rakaat Flow only) ─────────────
                  if (_flowActive) ...[
                    const SizedBox(height: 12),
                    buildDelayCard(
                      icon: Icons.mosque_rounded,
                      accent: sky,
                      selectedLabelColor: Colors.black,
                      title: isId
                          ? '3. Jeda "Aamiin" (Al-Fatihah → Surat)'
                          : '3. "Ameen" Pause (Al-Fatihah → Surah)',
                      subtitle: isId
                          ? 'Khusus Alur Rakaat setelah ayat 7 Al-Fatihah'
                          : 'Rakaat Flow only, after Al-Fatihah ayah 7',
                      value: draftAminDelay,
                      max: 15,
                      presets: const [0, 2, 3, 5, 8],
                      onChanged: (v) => setModalState(() => draftAminDelay = v),
                    ),
                  ],

                  const SizedBox(height: 14),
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
                            interAyahDelaySeconds: draftAyahDelay,
                            interSurahDelaySeconds: draftSurahDelay,
                            aminDelaySeconds: draftAminDelay,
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

  void _showMicTestSheet(BuildContext context) {
    _showPrayerAdaptiveSheet(
      context,
      radius: 22,
      builder: (ctx) => _PrayerMicTestSheet(
        isDark: _localDark,
        isCurrentlyRecording: widget.isRecording,
        onStartRecording: () {
          if (!widget.isRecording) {
            CamcorderSoundHelper.instance.playRecordChime(isStart: true);
            widget.onToggleRecord();
          }
        },
      ),
    );
  }

  void _showModeMenu(BuildContext context) {
    final app = AppState.instance;
    final bool isId = app.isIndonesian;
    _showPrayerAdaptiveSheet(
      context,
      radius: 20,
      builder: (ctx) => SafeArea(
        child: StatefulBuilder(
          builder: (ctx, setSheetState) {
            final bool isAutoMax = (_userFontScale - 1.0).abs() < 0.01;
            final int pct = (_userFontScale * 100).round();
            return SingleChildScrollView(
              padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    margin: const EdgeInsets.only(bottom: 8),
                    padding: const EdgeInsets.symmetric(
                        horizontal: 12, vertical: 10),
                    decoration: BoxDecoration(
                      color: _localDark
                          ? Colors.white.withValues(alpha: 0.05)
                          : Colors.black.withValues(alpha: 0.04),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: const Color(0xFF10B981).withValues(alpha: 0.28),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Icon(Icons.format_size_rounded,
                                size: 18, color: Color(0xFF10B981)),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                isId
                                    ? 'Ukuran Ayat (${isAutoMax ? "Auto Max" : "$pct%"})'
                                    : 'Verse Size (${isAutoMax ? "Auto Max" : "$pct%"})',
                                style: TextStyle(
                                  color:
                                      _localDark ? Colors.white : Colors.black87,
                                  fontWeight: FontWeight.w700,
                                  fontSize: 13.5,
                                ),
                              ),
                            ),
                            if (!isAutoMax)
                              TextButton(
                                style: TextButton.styleFrom(
                                  visualDensity: VisualDensity.compact,
                                  padding:
                                      const EdgeInsets.symmetric(horizontal: 8),
                                ),
                                onPressed: () {
                                  unawaited(_setUserFontScale(1.0));
                                  setSheetState(() {});
                                },
                                child: const Text(
                                  'Auto Max',
                                  style: TextStyle(
                                    color: Color(0xFF10B981),
                                    fontWeight: FontWeight.w800,
                                    fontSize: 12,
                                  ),
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Row(
                          children: [
                            IconButton.filledTonal(
                              visualDensity: VisualDensity.compact,
                              onPressed: _userFontScale > 0.76
                                  ? () {
                                      unawaited(_setUserFontScale(
                                          _userFontScale - 0.10));
                                      setSheetState(() {});
                                    }
                                  : null,
                              icon: const Icon(Icons.remove_rounded, size: 18),
                            ),
                            Expanded(
                              child: Slider(
                                min: 0.75,
                                max: 1.35,
                                divisions: 12,
                                activeColor: const Color(0xFF10B981),
                                value: _userFontScale.clamp(0.75, 1.35),
                                onChanged: (val) {
                                  unawaited(_setUserFontScale(val));
                                  setSheetState(() {});
                                },
                              ),
                            ),
                            IconButton.filledTonal(
                              visualDensity: VisualDensity.compact,
                              onPressed: _userFontScale < 1.34
                                  ? () {
                                      unawaited(_setUserFontScale(
                                          _userFontScale + 0.10));
                                      setSheetState(() {});
                                    }
                                  : null,
                              icon: const Icon(Icons.add_rounded, size: 18),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  if (AppFlavorConfig.current.flavor != AppFlavor.mipray) ...[
                    ListTile(
                      leading: const Icon(Icons.auto_stories_rounded,
                          color: Color(0xFF10B981)),
                      title: Text(
                        isId
                            ? 'Beralih ke Tampilan Mushaf'
                            : 'Switch to Mushaf View',
                        style: TextStyle(
                            color: _localDark ? Colors.white : Colors.black87,
                            fontWeight: FontWeight.w700),
                      ),
                      subtitle: Text(
                        isId
                            ? 'Baca tampilan halaman Mushaf tanpa memutus bacaan / Majlis'
                            : 'Read full Mushaf pages keeping current position & Majlis',
                        style: TextStyle(
                          color: _localDark ? Colors.white60 : Colors.black54,
                          fontSize: 12,
                        ),
                      ),
                      onTap: () {
                        Navigator.pop(ctx);
                        unawaited(
                          AppState.instance
                              .switchPrayerToMushaf(enableMushaf: true),
                        );
                      },
                    ),
                    ListTile(
                      leading: const Icon(Icons.format_list_bulleted_rounded,
                          color: Color(0xFF10B981)),
                      title: Text(
                        isId
                            ? 'Beralih ke Daftar Ayat'
                            : 'Switch to Verse List View',
                        style: TextStyle(
                            color: _localDark ? Colors.white : Colors.black87,
                            fontWeight: FontWeight.w700),
                      ),
                      onTap: () {
                        Navigator.pop(ctx);
                        unawaited(
                          AppState.instance
                              .switchPrayerToMushaf(enableMushaf: false),
                        );
                      },
                    ),
                  ],
              if (_isRakaatContext)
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
                leading: const Icon(Icons.bluetooth_connected_rounded,
                    color: Color(0xFF10B981)),
                title: Text(
                  isId
                      ? 'Ring Remote Bluetooth & Tes Koneksi'
                      : 'Bluetooth Ring Remote & Connection Test',
                  style: TextStyle(
                      color: _localDark ? Colors.white : Colors.black87,
                      fontWeight: FontWeight.w700),
                ),
                subtitle: Text(
                  '${PrayerRingRemoteService.instance.inputMode.label(isId)} • ${PrayerRingRemoteService.instance.preset.label(isId)}',
                  style: TextStyle(
                    color: _localDark ? Colors.white60 : Colors.black54,
                    fontSize: 12,
                  ),
                ),
                trailing: const Icon(Icons.chevron_right_rounded,
                    color: Color(0xFF10B981)),
                onTap: () {
                  Navigator.pop(ctx);
                  unawaited(
                    showPrayerRingRemoteSheet(context, forceDark: _localDark),
                  );
                },
              ),
              ListTile(
                leading: const Icon(Icons.timer_outlined,
                    color: Color(0xFFD4AF37)),
                title: Text(
                  isId
                      ? 'Pengaturan Jeda Ayat & Surat'
                      : 'Ayah & Surah Pause Settings',
                  style: TextStyle(
                      color: _localDark ? Colors.white : Colors.black87,
                      fontWeight: FontWeight.w700),
                ),
                subtitle: Text(
                  isId
                      ? 'Ayat: ${_flow.interAyahDelaySeconds == 0 ? "Off" : "${_flow.interAyahDelaySeconds} dtk"} • Surat: ${_flow.interSurahDelaySeconds == 0 ? "Off" : "${_flow.interSurahDelaySeconds} dtk"}'
                      : 'Ayah: ${_flow.interAyahDelaySeconds == 0 ? "Off" : "${_flow.interAyahDelaySeconds}s"} • Surah: ${_flow.interSurahDelaySeconds == 0 ? "Off" : "${_flow.interSurahDelaySeconds}s"}',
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
              ListTile(
                leading: const Icon(Icons.devices_rounded,
                    color: Color(0xFF38BDF8)),
                title: Text(
                  isId ? 'Tampilan Layar Perangkat' : 'Device Display Mode',
                  style: TextStyle(
                      color: _localDark ? Colors.white : Colors.black87,
                      fontWeight: FontWeight.w600),
                ),
                subtitle: Text(
                  deviceLayoutPreferenceLabel(
                    app.deviceLayoutPreference,
                    context,
                    isId: isId,
                  ),
                  style: TextStyle(
                    color: _localDark ? Colors.white60 : Colors.black54,
                    fontSize: 12,
                  ),
                ),
                trailing: Text(
                  isId ? 'Pilih' : 'Choose',
                  style: const TextStyle(
                    color: Color(0xFF38BDF8),
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                onTap: () {
                  Navigator.pop(ctx);
                  showDeviceLayoutPickerSheet(
                    context,
                    forceDark: _localDark,
                  );
                },
              ),
              ValueListenableBuilder<bool>(
                valueListenable: app.prayerButtonSoundNotifier,
                builder: (context, soundOn, _) {
                  return SwitchListTile.adaptive(
                    secondary: Icon(
                      soundOn
                          ? Icons.volume_up_rounded
                          : Icons.volume_off_rounded,
                      color: soundOn
                          ? const Color(0xFF10B981)
                          : const Color(0xFFD4AF37),
                    ),
                    title: Text(
                      isId
                          ? 'Suara Klik di Sholat Mode'
                          : 'Button Sound in Prayer Mode',
                      style: TextStyle(
                        color: _localDark ? Colors.white : Colors.black87,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    subtitle: Text(
                      soundOn
                          ? (isId
                              ? 'Aktif (bunyi klik & chime saat tombol ditekan)'
                              : 'Audible click & chime enabled')
                          : (isId
                              ? 'Senyap / Getar saja (aman untuk sholat berjamaah)'
                              : 'Silent / Vibrate only (recommended for prayer)'),
                      style: TextStyle(
                        color: _localDark ? Colors.white60 : Colors.black54,
                        fontSize: 12,
                      ),
                    ),
                    value: soundOn,
                    activeThumbColor: const Color(0xFF10B981),
                    onChanged: (val) {
                      app.setPrayerButtonSoundEnabled(val);
                      CamcorderSoundHelper.instance.playToggleClick(
                        isOn: val,
                        forceSound: val,
                      );
                    },
                  );
                },
              ),
              if (_isRakaatContext && _flowActive)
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
                leading: const Icon(Icons.sensors_rounded,
                    color: Color(0xFF10B981)),
                title: Text(
                  isId
                      ? 'Mode Live Sholat (Sajadah Pintar)'
                      : 'Live Sholat Mode (Full-Screen Picture)',
                  style: TextStyle(
                      color: _localDark ? Colors.white : Colors.black87,
                      fontWeight: FontWeight.w800),
                ),
                subtitle: Text(
                  isId
                      ? 'Praktek langsung mode gambar penuh + Mic + Proximity + Rapor Khusyuk'
                      : 'Hands-free full-screen posture, Mic, Proximity & Khusyuk report',
                  style: TextStyle(
                    color: _localDark ? Colors.white60 : Colors.black54,
                    fontSize: 12,
                  ),
                ),
                onTap: () {
                  Navigator.pop(ctx);
                  unawaited(
                    LiveSholatScreen.show(
                      context,
                      initialSlot: _flow.prayerSlot,
                    ),
                  );
                },
              ),
              ListTile(
                leading: const Icon(Icons.accessibility_new_rounded,
                    color: Color(0xFFD4AF37)),
                title: Text(
                  isId
                      ? 'Panduan Sholat Otonom (Belajar Gerakan)'
                      : 'Autonomous Sholat Tutor (Learn Postures)',
                  style: TextStyle(
                      color: _localDark ? Colors.white : Colors.black87,
                      fontWeight: FontWeight.w700),
                ),
                subtitle: Text(
                  isId
                      ? 'Pemutar interaktif Niat–Salam: animasi gerakan, suara Qori & arti'
                      : 'Interactive player from Niat to Salam with Qori audio & guide',
                  style: TextStyle(
                    color: _localDark ? Colors.white60 : Colors.black54,
                    fontSize: 12,
                  ),
                ),
                onTap: () {
                  Navigator.pop(ctx);
                  unawaited(
                    SholatTutorScreen.show(
                      context,
                      initialSlot: _flow.prayerSlot,
                    ),
                  );
                },
              ),
              ListTile(
                leading: const Icon(Icons.mic_rounded,
                    color: Color(0xFF10B981)),
                title: Text(
                  isId
                      ? 'Cari Surat / Ayat via Suara (Baca Ayat)'
                      : 'Voice Search Surah / Ayah',
                  style: TextStyle(
                      color: _localDark ? Colors.white : Colors.black87,
                      fontWeight: FontWeight.w700),
                ),
                subtitle: Text(
                  isId
                      ? 'Bacakan potongan ayat untuk langsung berpindah posisi'
                      : 'Recite a verse snippet to jump directly to that ayah',
                  style: TextStyle(
                    color: _localDark ? Colors.white60 : Colors.black54,
                    fontSize: 12,
                  ),
                ),
                onTap: () {
                  Navigator.pop(ctx);
                  widget.onVoiceSearchToggle?.call();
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
                  AppFlavorConfig.current.flavor == AppFlavor.mipray
                      ? (isId
                          ? 'Kembali ke Beranda Mi-Pray'
                          : 'Back to Mi-Pray Home')
                      : (_isRakaatContext
                          ? (isId
                              ? 'Keluar dari Sholat Mode'
                              : 'Exit Prayer Mode')
                          : (isId
                              ? 'Kembali ke Tampilan Baca'
                              : 'Back to Reading View')),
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
        );
          },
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
  final bool large;

  const _TopPill({
    required this.child,
    required this.bg,
    required this.border,
    required this.onTap,
    this.compact = false,
    this.large = false,
  });

  @override
  Widget build(BuildContext context) {
    return AppFocusableAction(
      borderRadius: 20,
      onTap: onTap,
      child: Container(
        padding: EdgeInsets.symmetric(
          horizontal: compact ? 8 : (large ? 14 : 11),
          vertical: compact ? 5 : (large ? 8 : 6),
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
  final bool large;

  const _NavButton({
    required this.icon,
    required this.label,
    required this.bg,
    required this.border,
    required this.fg,
    required this.onTap,
    this.compact = false,
    this.large = false,
  });

  @override
  Widget build(BuildContext context) {
    final double radius = compact ? 14 : (large ? 18 : 16);
    return AppFocusableAction(
      borderRadius: radius,
      onTap: onTap,
      child: Container(
        width: compact ? 56 : (large ? 84 : 68),
        height: compact ? 50 : (large ? 66 : 58),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(radius),
          border: Border.all(color: border),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, color: fg, size: compact ? 19 : (large ? 26 : 22)),
            const SizedBox(height: 2),
            Text(
              label,
              style: TextStyle(
                color: fg.withValues(alpha: 0.85),
                fontSize: compact ? 10.5 : (large ? 13 : 11.5),
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MicSideFeatureButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool isActive;
  final Color activeColor;
  final Color pillBg;
  final Color pillBorder;
  final Color fg;
  final Color muted;
  final bool compact;
  final bool large;
  final VoidCallback onTap;

  const _MicSideFeatureButton({
    required this.icon,
    required this.label,
    required this.isActive,
    required this.activeColor,
    required this.pillBg,
    required this.pillBorder,
    required this.fg,
    required this.muted,
    required this.onTap,
    this.compact = false,
    this.large = false,
  });

  @override
  Widget build(BuildContext context) {
    return AppFocusableAction(
      borderRadius: large ? 16 : 14,
      focusColor: activeColor,
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: EdgeInsets.symmetric(
          horizontal: compact ? 10 : (large ? 15 : 12),
          vertical: compact ? 7 : (large ? 11 : 9),
        ),
        decoration: BoxDecoration(
          color: isActive ? activeColor.withValues(alpha: 0.18) : pillBg,
          borderRadius: BorderRadius.circular(large ? 16 : 14),
          border: Border.all(
            color: isActive ? activeColor.withValues(alpha: 0.65) : pillBorder,
            width: isActive ? 1.3 : 1.0,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: compact ? 16 : (large ? 21 : 18),
              color: isActive ? activeColor : muted,
            ),
            const SizedBox(width: 5),
            Text(
              label,
              style: TextStyle(
                color: isActive ? activeColor : fg.withValues(alpha: 0.88),
                fontSize: compact ? 11.5 : (large ? 14 : 12),
                fontWeight: isActive ? FontWeight.w800 : FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Real-time microphone voice detection tester for Prayer Mode.
/// - When idle: streams PCM16 temporarily via `record` and measures amplitude.
/// - When already recording: passively reads [AppState.liveMicLevelNotifier]
///   so the active Sherpa-ONNX audio stream is never interrupted.
class _PrayerMicTestSheet extends StatefulWidget {
  final bool isDark;
  final bool isCurrentlyRecording;
  final VoidCallback onStartRecording;

  const _PrayerMicTestSheet({
    required this.isDark,
    required this.isCurrentlyRecording,
    required this.onStartRecording,
  });

  @override
  State<_PrayerMicTestSheet> createState() => _PrayerMicTestSheetState();
}

class _PrayerMicTestSheetState extends State<_PrayerMicTestSheet> {
  AudioRecorder? _recorder;
  StreamSubscription<Uint8List>? _streamSub;
  bool _starting = true;
  bool _permissionDenied = false;
  String? _errorText;
  double _currentLevel = 0.0;
  double _peakLevel = 0.0;
  bool _voiceDetected = false;

  @override
  void initState() {
    super.initState();
    if (widget.isCurrentlyRecording) {
      _starting = false;
      _onPassiveMicLevel();
      AppState.instance.liveMicLevelNotifier.addListener(_onPassiveMicLevel);
    } else {
      unawaited(_startTestMic());
    }
  }

  void _onPassiveMicLevel() {
    if (!mounted) return;
    final lvl = AppState.instance.liveMicLevelNotifier.value;
    setState(() {
      _currentLevel = lvl;
      if (lvl > _peakLevel) _peakLevel = lvl;
      if (lvl >= 0.14) _voiceDetected = true;
    });
  }

  Future<void> _startTestMic() async {
    setState(() {
      _starting = true;
      _permissionDenied = false;
      _errorText = null;
    });

    try {
      await _stopTestMic();
      final rec = AudioRecorder();
      _recorder = rec;
      final hasPerm = await rec.hasPermission();
      if (!mounted) return;
      if (!hasPerm) {
        setState(() {
          _starting = false;
          _permissionDenied = true;
        });
        return;
      }

      final stream = await rec.startStream(
        const RecordConfig(
          encoder: AudioEncoder.pcm16bits,
          sampleRate: 16000,
          numChannels: 1,
          autoGain: false,
          echoCancel: false,
          noiseSuppress: false,
        ),
      );
      if (!mounted) {
        await _stopTestMic();
        return;
      }

      setState(() => _starting = false);

      _streamSub = stream.listen(
        (Uint8List rawBytes) {
          if (!mounted || rawBytes.length < 2) return;
          final int sampleCount = rawBytes.length ~/ 2;
          final byteData = ByteData.sublistView(rawBytes);
          double sumAbs = 0.0;
          double peak = 0.0;
          int count = 0;
          for (int i = 0; i < sampleCount; i += 4) {
            final double v =
                (byteData.getInt16(i * 2, Endian.little).abs()) / 32768.0;
            sumAbs += v;
            if (v > peak) peak = v;
            count++;
          }
          if (count == 0) return;
          final double meanAbs = sumAbs / count;
          final double level = (meanAbs * 14.0).clamp(0.0, 1.0);
          final bool heardVoice = meanAbs >= 0.011 || peak >= 0.035;
          setState(() {
            _currentLevel = level;
            if (level > _peakLevel) _peakLevel = level;
            if (heardVoice) _voiceDetected = true;
          });
        },
        onError: (Object err) {
          if (mounted) {
            setState(() {
              _starting = false;
              _errorText = err.toString();
            });
          }
        },
      );
    } catch (e) {
      if (mounted) {
        setState(() {
          _starting = false;
          _errorText = e.toString();
        });
      }
    }
  }

  Future<void> _stopTestMic() async {
    await _streamSub?.cancel();
    _streamSub = null;
    try {
      if (_recorder != null && await _recorder!.isRecording()) {
        await _recorder!.stop();
      }
    } catch (_) {}
    try {
      await _recorder?.dispose();
    } catch (_) {}
    _recorder = null;
  }

  @override
  void dispose() {
    if (widget.isCurrentlyRecording) {
      AppState.instance.liveMicLevelNotifier.removeListener(_onPassiveMicLevel);
    }
    unawaited(_stopTestMic());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bool isId = AppState.instance.isIndonesian;
    final Color fg = widget.isDark ? Colors.white : const Color(0xFF1A1F24);
    final Color muted = widget.isDark ? Colors.white60 : Colors.black54;
    const Color emerald = Color(0xFF10B981);
    const Color amber = Color(0xFFF59E0B);

    final Color statusColor = _permissionDenied || _errorText != null
        ? const Color(0xFFEF4444)
        : (_voiceDetected ? emerald : amber);

    final String statusText;
    if (_starting) {
      statusText = isId ? 'Menyiapkan mikrofon...' : 'Preparing microphone...';
    } else if (_permissionDenied) {
      statusText = isId
          ? 'Izin mikrofon ditolak. Aktifkan izin mic di pengaturan perangkat.'
          : 'Microphone permission denied. Please enable it in device settings.';
    } else if (_errorText != null) {
      statusText = isId
          ? 'Gagal mengakses mic: $_errorText'
          : 'Mic access failed: $_errorText';
    } else if (_voiceDetected) {
      statusText = isId
          ? 'Suara terdeteksi jelas! Mikrofon siap dipakai Sholat.'
          : 'Voice detected clearly! Microphone is ready.';
    } else {
      statusText = isId
          ? 'Silakan bicara atau baca "Bismillah" untuk mengetes mic...'
          : 'Speak or recite "Bismillah" to test your microphone...';
    }

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Icon(Icons.mic_rounded, color: statusColor, size: 22),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    isId
                        ? 'Tes Mikrofon (Deteksi Suara)'
                        : 'Microphone Voice Test',
                    style: TextStyle(
                      color: fg,
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                IconButton(
                  icon: Icon(Icons.close_rounded, color: muted),
                  onPressed: () => Navigator.pop(context),
                ),
              ],
            ),
            const SizedBox(height: 14),
            // 16-bar Live Audio Level Meter
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
              decoration: BoxDecoration(
                color: widget.isDark
                    ? const Color(0xFF1B2129)
                    : const Color(0xFFF3F4F6),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(
                  color: statusColor.withValues(alpha: 0.45),
                ),
              ),
              child: Column(
                children: [
                  SizedBox(
                    height: 44,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: List.generate(16, (idx) {
                        final double threshold = (idx + 1) / 16.0;
                        final bool lit = _currentLevel >= threshold * 0.85;
                        final Color barColor = idx >= 12
                            ? const Color(0xFFF59E0B)
                            : emerald;
                        return AnimatedContainer(
                          duration: const Duration(milliseconds: 90),
                          width: 8,
                          height: lit ? (16.0 + idx * 1.7) : 10.0,
                          margin: const EdgeInsets.symmetric(horizontal: 2.5),
                          decoration: BoxDecoration(
                            color: lit
                                ? barColor
                                : muted.withValues(alpha: 0.22),
                            borderRadius: BorderRadius.circular(4),
                          ),
                        );
                      }),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        _voiceDetected
                            ? Icons.check_circle_rounded
                            : Icons.hearing_rounded,
                        size: 18,
                        color: statusColor,
                      ),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          statusText,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: _voiceDetected ? emerald : fg,
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Level: ${(_currentLevel * 100).round()}%  •  ${isId ? "Puncak" : "Peak"}: ${(_peakLevel * 100).round()}%',
                    style: TextStyle(
                      color: muted,
                      fontSize: 11.5,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                if (_permissionDenied || _errorText != null)
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _startTestMic,
                      icon: const Icon(Icons.refresh_rounded, size: 18),
                      label: Text(isId ? 'Coba Lagi' : 'Retry'),
                    ),
                  )
                else
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => Navigator.pop(context),
                      child: Text(isId ? 'Tutup' : 'Close'),
                    ),
                  ),
                if (!widget.isCurrentlyRecording) ...[
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: emerald,
                        foregroundColor: Colors.white,
                      ),
                      onPressed: () async {
                        await _stopTestMic();
                        if (!context.mounted) return;
                        Navigator.pop(context);
                        widget.onStartRecording();
                      },
                      icon: const Icon(Icons.mic_rounded, size: 18),
                      label: Text(
                        isId ? 'Mulai Rekam' : 'Start Mic',
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}
