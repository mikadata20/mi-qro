import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';

import '../core/highlighting_controller.dart';
import '../audio/mistake_audio_service.dart';
import '../audio/quran_timing_service.dart';
import '../audio/quran_audio_service.dart';
import '../audio/quran_download_service.dart';
import '../audio/camcorder_sound_helper.dart';
import '../audio/mad_duration_meter.dart';
import '../audio/screen_recording_service.dart';
import '../core/platform_utils.dart';
import '../core/prayer_ring_remote_service.dart';
import '../core/quran_translation_service.dart';
import '../core/subscription_service.dart';
import 'widgets/dialogs/ayah_detail_sheet.dart';
import 'widgets/dialogs/dialog_service.dart';
import 'widgets/dialogs/quran_tafsir_chat_sheet.dart';
import 'widgets/dialogs/subscription_paywall_sheet.dart';
import '../core/app_flavor.dart';
import '../core/app_state.dart';
import 'widgets/hafiz_live_tasmi_bar.dart';
import 'widgets/mic_bar.dart';
import 'hafiz_studio_screen.dart';
import '../mushaf/mushaf_kids_widgets.dart';
import '../mushaf/mushaf_view.dart';
import '../verse_list/verse_list_view.dart';
import '../maglis/maglis_controller.dart';
import '../iqro/iqro_audio_service.dart';
import '../iqro/iqro_controller.dart';
import '../iqro/iqro_view.dart';
import 'prayer_mode_view.dart';

/// Main interactive screen for real-time recitation tracking and reading.
/// Supports high-performance vector Mushaf and dedicated Verse List modes.
class TrackingScreen extends StatefulWidget {
  final HighlightingController controller;
  final bool isRecording;
  final bool isVoiceSearching;
  final String voiceSearchText;
  final ValueListenable<String>? voiceSearchTextNotifier;
  final VoidCallback onToggleRecord;
  final VoidCallback onVoiceSearchToggle;
  final bool isLoadingEngine;
  final ValueNotifier<bool>? isVoiceSearchLoading;
  final VoiceSearchController? voiceSearchController;
  final void Function(int surah, int ayah)? onSelectVoiceCandidate;
  final ValueChanged<bool>? onVoiceSearchHoldChanged;
  final VoidCallback onClearBuffer;

  const TrackingScreen({
    super.key,
    required this.controller,
    required this.isRecording,
    required this.isVoiceSearching,
    this.voiceSearchText = '',
    this.voiceSearchTextNotifier,
    this.voiceSearchController,
    this.onSelectVoiceCandidate,
    this.onVoiceSearchHoldChanged,
    required this.onToggleRecord,
    required this.onVoiceSearchToggle,
    this.isLoadingEngine = false,
    this.isVoiceSearchLoading,
    required this.onClearBuffer,
  });

  @override
  State<TrackingScreen> createState() => _TrackingScreenState();
}

class _TrackingScreenState extends State<TrackingScreen>
    with TickerProviderStateMixin, WidgetsBindingObserver {
  static const MethodChannel _lifecycleChannel =
      MethodChannel('com.ngabar.app/audio_lifecycle');

  final ValueNotifier<String> _voiceSearchNotifier = ValueNotifier('');
  final GlobalKey<VerseListViewState> _verseListKey =
      GlobalKey<VerseListViewState>();
  final ValueNotifier<bool> _isAutoScrolling = ValueNotifier<bool>(false);
  late final ValueNotifier<int> _surahNotifier;

  AppBannerInfo? _lastBanner;
  int? _lastAyah;
  int? _lastSurah;
  Timer? _autoTalqinTimer;
  int _lastProgressWordKey = -1;
  int _lastTalqinWordKey = -1;
  // Sambung Ayat state
  Timer? _sambungAyatTimer;
  int _lastSambungAyatWordKey = -1;
  int _lastSambungAyatProgressKey = -1;
  bool _isSambungAyatPlaying = false;
  int _sambungAyatLastSurah = 0;
  int _sambungAyatLastAyah = 0;
  int _sambungAyatLastWordEnd = -1;
  late final Listenable _screenThemeLanguageListenable;
  late final Listenable _bottomBarListenable;

  @override
  void initState() {
    super.initState();
    final app = AppState.instance;
    _surahNotifier = ValueNotifier<int>(_effectiveSurah);
    _screenThemeLanguageListenable = Listenable.merge([
      app.themeNotifier,
      app.languageNotifier,
      app.mushafModeNotifier,
      app.iqroModeNotifier,
      app.prayerModeNotifier,
      app.homeModeNotifier,
      app.deviceLayoutNotifier,
      app.mushafPageLayoutNotifier,
      app.mushafTraceModeNotifier,
      app.tahfizKidsModeNotifier,
    ]);
    _bottomBarListenable = Listenable.merge([
      app.themeNotifier,
      app.languageNotifier,
      app.blurModeNotifier,
      app.modeNotifier,
      app.iqroModeNotifier,
      app.prayerModeNotifier,
      app.deviceLayoutNotifier,
      app.mushafPageLayoutNotifier,
      app.mushafTraceModeNotifier,
      app.tahfizKidsModeNotifier,
      app.mushafTranslationPinnedNotifier,
      app.mushafLiveSubtitleNotifier,
      app.iqroPositionNotifier,
      app.autoTalqinNotifier,
      app.sambungAyatNotifier,
      _surahNotifier,
      MaglisController.instance.sessionListenable,
      ScreenRecordingService.instance.isRecordingNotifier,
    ]);
    if (!PlatformCapabilities.isWeb) {
      WidgetsBinding.instance.addObserver(this);
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    }
    widget.controller.addListener(_onControllerUpdate);
    widget.controller.activeAyah.addListener(_onActiveAyahChanged);
    AppState.instance.mushafModeNotifier.addListener(_onMushafModeChanged);
    AppState.instance.currentMushafPage.addListener(_onMushafPageChanged);
    AppState.instance.isAudioPlaying.addListener(_onAudioPlayingChanged);
    AppState.instance.imamAutoSearchRequestedNotifier
        .addListener(_onImamAutoSearchRequested);
    AppState.instance.prayerModeNotifier.addListener(_syncRingConsumer);
    AppState.instance.homeModeNotifier.addListener(_syncRingConsumer);
    _syncRingConsumer();

    // Warm up Surah timings and Ayah 1 audio in memory/disk in the background for zero-latency instant play
    unawaited(QuranTimingService.instance
        .ensureSurahLoaded(widget.controller.targetSurah));
    if (!PlatformCapabilities.isWeb) {
      unawaited(QuranAudioService.ensureAyahDownloaded(
          widget.controller.targetSurah, 1));
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (PlatformCapabilities.isWeb) return;

    final bool isDesktop = PlatformCapabilities.isDesktop;

    if (state == AppLifecycleState.detached) {
      QuranAudioService.instance.stop();
      if (widget.isRecording) widget.onToggleRecord();
      if (widget.isVoiceSearching) widget.onVoiceSearchToggle();
      return;
    }

    if (!isDesktop) {
      if (state == AppLifecycleState.resumed) {
        // Re-assert immersive sticky fullscreen mode whenever app regains focus or is resumed
        SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
      } else if (state == AppLifecycleState.paused ||
          state == AppLifecycleState.hidden) {
        if (widget.isRecording || QuranAudioService.instance.isSingleWordMode) {
          QuranAudioService.instance.stop();
        } else if (state == AppLifecycleState.paused) {
          // TODO(playstore-fgs): While FOREGROUND_SERVICE_MEDIA_PLAYBACK is disabled,
          // allow audio on screen-off/lock (like v1.2.0+22) and stop if user minimized app.
          if (defaultTargetPlatform == TargetPlatform.android) {
            unawaited(_checkAndStopAudioIfMinimized());
          } else if (defaultTargetPlatform != TargetPlatform.iOS) {
            QuranAudioService.instance.stop();
          }
        }
        // Microphone recording and voice search are suspended.
        if (widget.isRecording) {
          widget.onToggleRecord();
        }
        if (widget.isVoiceSearching) {
          widget.onVoiceSearchToggle();
        }
        // Release camera hardware when mobile app is backgrounded so
        // Android foregroundServiceType="microphone" stays compliant.
        unawaited(MaglisController.instance.onAppBackgrounded());
      }
    }
  }

  void _onImamAutoSearchRequested() {
    if (!mounted) return;
    if (AppState.instance.imamAutoSearchRequestedNotifier.value &&
        !widget.isVoiceSearching) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted &&
            AppState.instance.imamAutoSearchRequestedNotifier.value &&
            !widget.isVoiceSearching) {
          widget.onVoiceSearchToggle();
        }
      });
    }
  }

  Future<void> _checkAndStopAudioIfMinimized() async {
    try {
      final isOffOrLocked =
          await _lifecycleChannel.invokeMethod<bool>('isScreenOffOrLocked') ??
              false;
      if (!isOffOrLocked) {
        await QuranAudioService.instance.stop();
      }
    } catch (_) {
      await QuranAudioService.instance.stop();
    }
  }

  @override
  void dispose() {
    _autoTalqinTimer?.cancel();
    _autoTalqinTimer = null;
    _sambungAyatTimer?.cancel();
    _sambungAyatTimer = null;
    AppState.instance.isAudioPlaying.removeListener(_onAudioPlayingChanged);
    AppState.instance.imamAutoSearchRequestedNotifier
        .removeListener(_onImamAutoSearchRequested);
    AppState.instance.prayerModeNotifier.removeListener(_syncRingConsumer);
    AppState.instance.homeModeNotifier.removeListener(_syncRingConsumer);
    unawaited(
      PrayerRingRemoteService.instance.unregisterConsumer('mushaf_tracking'),
    );
    AppState.instance.stopVerseAudio();
    if (!PlatformCapabilities.isWeb) {
      WidgetsBinding.instance.removeObserver(this);
    }
    widget.controller.removeListener(_onControllerUpdate);
    widget.controller.activeAyah.removeListener(_onActiveAyahChanged);
    AppState.instance.mushafModeNotifier.removeListener(_onMushafModeChanged);
    AppState.instance.currentMushafPage.removeListener(_onMushafPageChanged);
    _voiceSearchNotifier.dispose();
    _isAutoScrolling.dispose();
    _surahNotifier.dispose();
    super.dispose();
  }

  void _syncRingConsumer() {
    if (!mounted) return;
    final app = AppState.instance;
    final shouldListen = !app.isPrayerMode && !app.isHomeMode;
    final ring = PrayerRingRemoteService.instance;
    if (shouldListen) {
      unawaited(ring.ensureLoaded().then((_) {
        if (!mounted) return;
        final a = AppState.instance;
        if (!a.isPrayerMode && !a.isHomeMode) {
          unawaited(ring.registerConsumer(
            'mushaf_tracking',
            onAction: _handleMushafRingAction,
          ));
        }
      }));
    } else {
      unawaited(ring.unregisterConsumer('mushaf_tracking'));
    }
  }

  void _stepMushafAyahByRing(int delta) {
    final app = AppState.instance;
    final curSurah = widget.controller.targetSurah > 0
        ? widget.controller.targetSurah
        : app.lastSurah;
    final curAyah =
        widget.controller.activeAyah.value ?? app.lastAyah.clamp(1, 286);
    final target = delta > 0
        ? QuranMetadata.getNextAyah(curSurah, curAyah)
        : QuranMetadata.getPreviousAyah(curSurah, curAyah);
    if (target == null) return;
    HapticFeedback.selectionClick();
    CamcorderSoundHelper.instance.playToggleClick(isOn: delta > 0);
    unawaited(_jumpMushafToVerse(target.$1, target.$2));
  }

  Future<void> _jumpMushafToVerse(int surah, int ayah) async {
    final app = AppState.instance;
    if (widget.controller.targetSurah != surah) {
      await widget.controller.setTargetSurah(
        surah,
        preserveOtherSurahStates: true,
        clearTargetSurah: false,
      );
      if (!mounted) return;
    }
    widget.controller.setManualAyah(surah, ayah);
    app.saveLastPosition(surah, ayah);
    final mappedPage = MushafView.getPageForAyah(surah, ayah);
    if (mappedPage != null) {
      app.saveMushafPage(mappedPage);
    }
    app.triggerMushafAyahSpotlight(surah, ayah);
  }

  void _handleMushafRingAction(PrayerRingAction action, RingSignalEvent event) {
    if (!mounted) return;
    final app = AppState.instance;
    if (app.isPrayerMode || app.isHomeMode) return;
    final curSurah = widget.controller.targetSurah > 0
        ? widget.controller.targetSurah
        : app.lastSurah;
    final curAyah =
        widget.controller.activeAyah.value ?? app.lastAyah.clamp(1, 286);

    switch (action) {
      case PrayerRingAction.nextAyah:
        _stepMushafAyahByRing(1);
        break;
      case PrayerRingAction.prevAyah:
        _stepMushafAyahByRing(-1);
        break;
      case PrayerRingAction.nextRakaat:
        final nextSurah = curSurah < 114 ? curSurah + 1 : 1;
        HapticFeedback.selectionClick();
        unawaited(_jumpMushafToVerse(nextSurah, 1));
        break;
      case PrayerRingAction.toggleMic:
        widget.onToggleRecord();
        break;
      case PrayerRingAction.toggleTalqin:
        _handleToggleAutoTalqin();
        break;
      case PrayerRingAction.toggleSambungAyat:
        _handleToggleSambungAyat();
        break;
      case PrayerRingAction.toggleTajwid:
        _handleToggleTajweed();
        break;
      case PrayerRingAction.toggleHideAyat:
        app.toggleBlurMode();
        CamcorderSoundHelper.instance.playToggleClick(isOn: app.isBlurMode);
        if (app.isBlurMode) {
          app.showBlurBanner(true);
        } else {
          app.dismissBanner();
        }
        break;
      case PrayerRingAction.toggleTranslation:
        HapticFeedback.selectionClick();
        if (app.isMushafMode) {
          final next = !app.mushafTranslationPinnedNotifier.value;
          app.mushafTranslationPinnedNotifier.value = next;
          if (next && !app.mushafLiveSubtitleNotifier.value) {
            unawaited(app.toggleMushafLiveSubtitle());
          }
        } else {
          unawaited(app.toggleInlineTranslation());
        }
        break;
      case PrayerRingAction.togglePlayerMode:
        HapticFeedback.selectionClick();
        final audio = QuranAudioService.instance;
        if (audio.isPlaying) {
          unawaited(audio.stop());
        } else {
          if (widget.isRecording) {
            widget.onToggleRecord();
          }
          unawaited(audio.play(
            surah: curSurah,
            ayah: curAyah,
            continuous: true,
          ));
        }
        break;
      case PrayerRingAction.none:
        break;
    }
  }

  @override
  void didUpdateWidget(TrackingScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.controller != oldWidget.controller) {
      _surahNotifier.value = widget.controller.targetSurah;
    }
    if (widget.isRecording && !oldWidget.isRecording) {
      AppState.instance.dismissBanner();
      final int targetAyah =
          widget.controller.currentMatchedVerse?.verse.ayah ??
              widget.controller.activeAyah.value ??
              1;
      _lastAyah = targetAyah;
      _lastProgressWordKey = -1;
      _lastTalqinWordKey = -1;
      _lastSambungAyatWordKey = -1;
      _lastSambungAyatProgressKey = -1;
      _scheduleAutoTalqinCheck(forceReset: true);
      _scheduleSambungAyatCheck(forceReset: true);
    } else if (!widget.isRecording && oldWidget.isRecording) {
      _autoTalqinTimer?.cancel();
      _autoTalqinTimer = null;
      _sambungAyatTimer?.cancel();
      _sambungAyatTimer = null;
    }

    if (widget.isVoiceSearching && !oldWidget.isVoiceSearching) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          DialogService.showVoiceSearch(
            context,
            onStop: widget.onVoiceSearchToggle,
            isLoading: widget.isVoiceSearchLoading,
            asrTextNotifier:
                widget.voiceSearchTextNotifier ?? _voiceSearchNotifier,
            searchResultNotifier: widget.voiceSearchController?.currentResult,
            onSelectCandidate: widget.onSelectVoiceCandidate,
            onHoldChanged: widget.onVoiceSearchHoldChanged,
          );
        }
      });
    } else if (!widget.isVoiceSearching && oldWidget.isVoiceSearching) {
      AppState.instance.triggerImamAutoSearch(false);
      if (AppState.instance.isPrayerMode) {
        AppState.instance.setPrayerAsrGate(paused: false, autoWakeListening: false);
      }
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && Navigator.of(context).canPop()) {
          Navigator.of(context).popUntil((route) => route.isFirst);
        }
      });
    }
  }

  /// Resolves the current active or lead word index (0-based in active Ayah).
  /// During recording, scans the store for the first unread word so Auto-Talqin
  /// and MadMeter accurately track the exact word being recited in real time.
  int? _resolveActiveLeadWordIndex({int? surah, int? ayah}) {
    if (widget.controller.isAudioActive) {
      return widget.controller.audioWordIndex;
    }
    if (widget.controller.isRemoteReciting) {
      return widget.controller.activeWordIndex;
    }

    final int s = surah ??
        (widget.controller.targetSurah > 0
            ? widget.controller.targetSurah
            : AppState.instance.lastSurah);
    final int a = ayah ??
        (widget.controller.activeAyah.value ?? AppState.instance.lastAyah);

    final verse = widget.controller.repository.getVerse(s, a);
    if (verse == null || verse.uthmaniWords.isEmpty) return null;

    final int totalWords = verse.uthmaniWords.length;

    // 1. Try controller's built-in getLeadWordIndex
    final lead = widget.controller.getLeadWordIndex(
      surah: s,
      ayah: a,
      totalWords: totalWords,
      isRecording: widget.isRecording,
    );
    if (lead != null && lead < totalWords) return lead;

    // 2. Direct scan: first word that has not been read yet
    for (int i = 0; i < totalWords; i++) {
      if (!widget.controller.isWordRead(a, i, surah: s)) {
        return i;
      }
    }

    // All words in this ayah are read
    return null;
  }

  void _onAudioPlayingChanged() {
    if (!widget.isRecording) return;
    if (!AppState.instance.isAudioPlaying.value) {
      if (AppState.instance.autoTalqinEnabled) {
        // Auto-talqin playback just ended.
        // Re-arm immediately so the 4-second pause timer restarts right as audio finishes.
        _lastTalqinWordKey = -1;
        _scheduleAutoTalqinCheck(forceReset: true);
      } else if (AppState.instance.sambungAyatEnabled && _isSambungAyatPlaying) {
        // Sambung Ayat playback just ended → advance cursor so user picks up from here
        _isSambungAyatPlaying = false;
        _advanceCursorAfterSambungAyat(
          _sambungAyatLastSurah,
          _sambungAyatLastAyah,
          _sambungAyatLastWordEnd,
        );
      }
    }
  }

  void _scheduleAutoTalqinCheck({bool forceReset = false}) {
    final app = AppState.instance;
    if (!widget.isRecording ||
        app.isIqroMode ||
        !app.autoTalqinEnabled ||
        MaglisController.instance.inSession) {
      _autoTalqinTimer?.cancel();
      _autoTalqinTimer = null;
      return;
    }

    int targetS = widget.controller.targetSurah > 0
        ? widget.controller.targetSurah
        : app.lastSurah;
    int targetA = widget.controller.activeAyah.value ?? app.lastAyah;
    int? leadW = _resolveActiveLeadWordIndex(surah: targetS, ayah: targetA);

    int targetW;
    if (leadW != null) {
      targetW = leadW;
    } else {
      // Current ayah is completed: target next ayah's first word
      final maxAyahs = QuranMetadata.getAyahCount(targetS);
      if (targetA < maxAyahs) {
        targetA++;
        targetW = 0;
      } else if (targetS < 114) {
        targetS++;
        targetA = 1;
        targetW = 0;
      } else {
        _autoTalqinTimer?.cancel();
        _autoTalqinTimer = null;
        return;
      }
    }

    final int progressKey =
        QuranCoordinate.packWordKey(targetS, targetA, targetW);

    if (!forceReset &&
        progressKey == _lastProgressWordKey &&
        _autoTalqinTimer != null) {
      return;
    }
    _lastProgressWordKey = progressKey;
    if (forceReset || progressKey != _lastTalqinWordKey) {
      _lastTalqinWordKey = -1;
    }

    _autoTalqinTimer?.cancel();
    _autoTalqinTimer = Timer(const Duration(seconds: 4), () {
      if (!mounted ||
          !widget.isRecording ||
          !AppState.instance.autoTalqinEnabled ||
          QuranAudioService.instance.isPlaying) {
        return;
      }

      int currentS = widget.controller.targetSurah > 0
          ? widget.controller.targetSurah
          : AppState.instance.lastSurah;
      int currentA =
          widget.controller.activeAyah.value ?? AppState.instance.lastAyah;
      int? currentLead =
          _resolveActiveLeadWordIndex(surah: currentS, ayah: currentA);

      int wordToTalqin;
      int ayahToTalqin = currentA;
      int surahToTalqin = currentS;

      if (currentLead != null) {
        wordToTalqin = currentLead;
      } else {
        final maxAyahs = QuranMetadata.getAyahCount(currentS);
        if (currentA < maxAyahs) {
          ayahToTalqin = currentA + 1;
          wordToTalqin = 0;
        } else if (currentS < 114) {
          surahToTalqin = currentS + 1;
          ayahToTalqin = 1;
          wordToTalqin = 0;
        } else {
          return;
        }
      }

      final int talqinKey =
          QuranCoordinate.packWordKey(surahToTalqin, ayahToTalqin, wordToTalqin);
      if (talqinKey == _lastTalqinWordKey) return;
      _lastTalqinWordKey = talqinKey;

      // Hitung batas kata akhir sesuai pengaturan pengguna:
      // '1'     -> 1 kata
      // '2'     -> 2 kata
      // '3'     -> 3 kata
      // 'waqaf' -> sampai tanda waqaf / tanda berhenti terdekat
      // 'ayah'  -> sampai akhir ayat
      int? endWordIndex;
      final mode = AppState.instance.talqinLengthMode;
      final verse = widget.controller.repository.getVerse(surahToTalqin, ayahToTalqin);
      final int totalWordsInAyah = verse?.uthmaniWords.length ?? 0;

      if (totalWordsInAyah > 0) {
        if (mode == '2') {
          endWordIndex = (wordToTalqin + 1).clamp(0, totalWordsInAyah - 1);
        } else if (mode == '3') {
          endWordIndex = (wordToTalqin + 2).clamp(0, totalWordsInAyah - 1);
        } else if (mode == 'ayah') {
          endWordIndex = totalWordsInAyah - 1;
        } else if (mode == 'waqaf') {
          // Cari waqaf mark (ـجـ, ـصلىـ, ـقلىـ, ـمـ, ـلاـ, ۘ, ۚ, ۖ, ۗ, ۛ, dll)
          int foundWaqf = totalWordsInAyah - 1;
          for (int w = wordToTalqin; w < totalWordsInAyah; w++) {
            final wordStr = verse!.uthmaniWords[w];
            if (wordStr.contains('\u06D6') || // صلى
                wordStr.contains('\u06D7') || // قلى
                wordStr.contains('\u06D8') || // لازم (م)
                wordStr.contains('\u06D9') || // لا
                wordStr.contains('\u06DA') || // ج
                wordStr.contains('\u06DB') || // معانقة (ثلاث نقاط)
                wordStr.contains('\u06DC') || // سكتة
                wordStr.contains('ۚ') ||
                wordStr.contains('ۗ') ||
                wordStr.contains('ۖ') ||
                wordStr.contains('ۘ') ||
                wordStr.contains('ۙ') ||
                wordStr.contains('ۛ')) {
              foundWaqf = w;
              break;
            }
          }
          endWordIndex = foundWaqf;
        }
      }

      unawaited(QuranAudioService.instance.playWord(
        surah: surahToTalqin,
        ayah: ayahToTalqin,
        wordIndex: wordToTalqin,
        endWordIndex: endWordIndex,
      ));

      // After auto-talqin audio plays, schedule follow-up check if user stays paused.
      // If user recites, _onControllerUpdate() will cancel this and advance progress.
      // If user does not recite within 5.5s, re-arm talqin so user is never left stuck!
      _autoTalqinTimer = Timer(const Duration(milliseconds: 5500), () {
        if (mounted &&
            widget.isRecording &&
            AppState.instance.autoTalqinEnabled &&
            !QuranAudioService.instance.isPlaying) {
          _lastTalqinWordKey = -1; // allow prompting again or re-checking lead word
          _scheduleAutoTalqinCheck(forceReset: true);
        }
      });
    });
  }

  /// Jadwalkan pemeriksaan Sambung Ayat — mirip [_scheduleAutoTalqinCheck]
  /// tapi AI **melanjutkan** bacaan (bukan mengulang) lalu kursor dimajukan.
  void _scheduleSambungAyatCheck({bool forceReset = false}) {
    final app = AppState.instance;
    if (!widget.isRecording ||
        app.isIqroMode ||
        app.isPrayerMode ||
        !app.sambungAyatEnabled ||
        MaglisController.instance.inSession) {
      _sambungAyatTimer?.cancel();
      _sambungAyatTimer = null;
      return;
    }

    int targetS = widget.controller.targetSurah > 0
        ? widget.controller.targetSurah
        : app.lastSurah;
    int targetA = widget.controller.activeAyah.value ?? app.lastAyah;
    int? leadW = _resolveActiveLeadWordIndex(surah: targetS, ayah: targetA);

    int targetW;
    if (leadW != null) {
      targetW = leadW;
    } else {
      final maxAyahs = QuranMetadata.getAyahCount(targetS);
      if (targetA < maxAyahs) {
        targetA++;
        targetW = 0;
      } else if (targetS < 114) {
        targetS++;
        targetA = 1;
        targetW = 0;
      } else {
        _sambungAyatTimer?.cancel();
        _sambungAyatTimer = null;
        return;
      }
    }

    final int progressKey =
        QuranCoordinate.packWordKey(targetS, targetA, targetW);

    if (!forceReset &&
        progressKey == _lastSambungAyatProgressKey &&
        _sambungAyatTimer != null) {
      return;
    }
    _lastSambungAyatProgressKey = progressKey;
    if (forceReset || progressKey != _lastSambungAyatWordKey) {
      _lastSambungAyatWordKey = -1;
    }

    _sambungAyatTimer?.cancel();
    final int delaySeconds = app.sambungAyatDelaySeconds;
    _sambungAyatTimer = Timer(Duration(seconds: delaySeconds), () {
      if (!mounted ||
          !widget.isRecording ||
          AppState.instance.isPrayerMode ||
          !AppState.instance.sambungAyatEnabled ||
          QuranAudioService.instance.isPlaying) {
        return;
      }

      int currentS = widget.controller.targetSurah > 0
          ? widget.controller.targetSurah
          : AppState.instance.lastSurah;
      int currentA =
          widget.controller.activeAyah.value ?? AppState.instance.lastAyah;
      int? currentLead =
          _resolveActiveLeadWordIndex(surah: currentS, ayah: currentA);

      int wordToPlay;
      int ayahToPlay = currentA;
      int surahToPlay = currentS;

      if (currentLead != null) {
        wordToPlay = currentLead;
      } else {
        final maxAyahs = QuranMetadata.getAyahCount(currentS);
        if (currentA < maxAyahs) {
          ayahToPlay = currentA + 1;
          wordToPlay = 0;
        } else if (currentS < 114) {
          surahToPlay = currentS + 1;
          ayahToPlay = 1;
          wordToPlay = 0;
        } else {
          return;
        }
      }

      final int sambungKey =
          QuranCoordinate.packWordKey(surahToPlay, ayahToPlay, wordToPlay);
      if (sambungKey == _lastSambungAyatWordKey) return;
      _lastSambungAyatWordKey = sambungKey;

      // Hitung end word sesuai mode Sambung Ayat
      int? endWordIndex;
      final mode = AppState.instance.sambungAyatLengthMode;
      final verse =
          widget.controller.repository.getVerse(surahToPlay, ayahToPlay);
      final int totalWordsInAyah = verse?.uthmaniWords.length ?? 0;

      if (totalWordsInAyah > 0) {
        if (mode == '2') {
          endWordIndex = (wordToPlay + 1).clamp(0, totalWordsInAyah - 1);
        } else if (mode == '3') {
          endWordIndex = (wordToPlay + 2).clamp(0, totalWordsInAyah - 1);
        } else if (mode == 'ayah') {
          endWordIndex = totalWordsInAyah - 1;
        } else if (mode == 'waqaf') {
          int foundWaqf = totalWordsInAyah - 1;
          for (int w = wordToPlay; w < totalWordsInAyah; w++) {
            final wordStr = verse!.uthmaniWords[w];
            if (wordStr.contains('\u06D6') ||
                wordStr.contains('\u06D7') ||
                wordStr.contains('\u06D8') ||
                wordStr.contains('\u06D9') ||
                wordStr.contains('\u06DA') ||
                wordStr.contains('\u06DB') ||
                wordStr.contains('\u06DC') ||
                wordStr.contains('ۚ') ||
                wordStr.contains('ۗ') ||
                wordStr.contains('ۖ') ||
                wordStr.contains('ۘ') ||
                wordStr.contains('ۙ') ||
                wordStr.contains('ۛ')) {
              foundWaqf = w;
              break;
            }
          }
          endWordIndex = foundWaqf;
        }
        // mode '1' → endWordIndex null = only wordToPlay
      }

      // Simpan info untuk _advanceCursorAfterSambungAyat
      _isSambungAyatPlaying = true;
      _sambungAyatLastSurah = surahToPlay;
      _sambungAyatLastAyah = ayahToPlay;
      _sambungAyatLastWordEnd = endWordIndex ?? wordToPlay;

      unawaited(QuranAudioService.instance.playWord(
        surah: surahToPlay,
        ayah: ayahToPlay,
        wordIndex: wordToPlay,
        endWordIndex: endWordIndex,
      ));
    });
  }

  /// Setelah AI selesai membaca, majukan kursor ke kata berikutnya
  /// sehingga user bisa langsung menyambung bacaan dari sini.
  void _advanceCursorAfterSambungAyat(
      int surah, int ayah, int lastWordPlayedIdx) {
    if (!mounted) return;
    final verse = widget.controller.repository.getVerse(surah, ayah);
    if (verse == null) return;

    final int totalWords = verse.uthmaniWords.length;

    // Tandai semua kata yang baru dibacakan AI sebagai neutral
    // supaya _resolveActiveLeadWordIndex() skip kata-kata tsb.
    for (int w = 0; w <= lastWordPlayedIdx && w < totalWords; w++) {
      if (!widget.controller.isWordRead(ayah, w, surah: surah)) {
        widget.controller.highlightStore.markNeutral(surah, ayah, w);
      }
    }

    // Pindahkan kursor engine ke ayah ini — ia akan scan word offset pertama
    // yang belum dibaca (otomatis melewati kata yg sudah kita mark neutral).
    if (lastWordPlayedIdx >= totalWords - 1) {
      // AI sudah membaca sampai akhir ayah → pindah ke ayah berikutnya
      final maxAyahs = QuranMetadata.getAyahCount(surah);
      if (ayah < maxAyahs) {
        widget.controller.setManualAyah(surah, ayah + 1);
      } else if (surah < 114) {
        widget.controller.setManualAyah(surah + 1, 1);
      }
    } else {
      widget.controller.setManualAyah(surah, ayah);
    }

    // Reset state & arm ulang agar menunggu user membaca lagi
    _lastSambungAyatWordKey = -1;
    _lastSambungAyatProgressKey = -1;
    _scheduleSambungAyatCheck(forceReset: true);
  }

  void _onControllerUpdate() {
    _scheduleAutoTalqinCheck();
    _scheduleSambungAyatCheck();
    if (widget.isRecording && !AppState.instance.isIqroMode) {
      final int s = widget.controller.targetSurah > 0
          ? widget.controller.targetSurah
          : AppState.instance.lastSurah;
      final int a =
          widget.controller.activeAyah.value ?? AppState.instance.lastAyah;
      final int? leadW = _resolveActiveLeadWordIndex(surah: s, ayah: a);
      final int w = leadW ?? 0;
      final verse = widget.controller.repository.getVerse(s, a);
      if (verse != null && w >= 0 && w < verse.uthmaniWords.length) {
        MadDurationMeter.instance.updateActiveWord(
          wordKey: QuranCoordinate.packWordKey(s, a, w),
          uthmaniWord: verse.uthmaniWords[w],
        );
      }
    } else if (!widget.isRecording) {
      MadDurationMeter.instance.reset();
    }
    if (widget.controller.targetSurah != _lastSurah) {
      final newSurah = widget.controller.targetSurah;
      _surahNotifier.value = newSurah;
      void applyUpdate() {
        if (!mounted) return;
        setState(() {
          _lastSurah = newSurah;
          _lastAyah = null;
        });
      }

      if (SchedulerBinding.instance.schedulerPhase ==
          SchedulerPhase.persistentCallbacks) {
        SchedulerBinding.instance.addPostFrameCallback((_) => applyUpdate());
      } else {
        applyUpdate();
      }
    }
  }

  void _onActiveAyahChanged() {
    if (QuranAudioService.instance.isSingleWordMode) return;

    final active = widget.controller.activeAyah.value;
    if (active != null && active != _lastAyah) {
      final int? prevAyah = _lastAyah;
      _lastAyah = active;
      AppState.instance.saveLastPosition(widget.controller.targetSurah, active);
      // Award Toybox Kids XP whenever AI recitation advances to the next ayah
      // in Kids Mushaf Mode (pure observer — AI engine stays 100% unchanged).
      if (widget.isRecording &&
          AppState.instance.isMushafMode &&
          AppState.instance.isKidsMode &&
          prevAyah != null &&
          active == prevAyah + 1) {
        unawaited(
          AppState.instance.awardKidsProgress(
            xp: 15,
            coins: 5,
            streakDelta: 1,
          ),
        );
      }
    }
  }

  void _onMushafModeChanged() {
    _isAutoScrolling.value = false;
    final bool isMushaf = AppState.instance.isMushafMode;
    if (isMushaf) {
      final int currentSurah = widget.controller.targetSurah;
      final int currentAyah =
          widget.controller.activeAyah.value ?? AppState.instance.lastAyah;
      final mappedPage =
          MushafView.getPageForAyah(currentSurah, currentAyah) ??
              MushafView.getPageForAyah(currentSurah, 1);
      if (mappedPage != null) {
        AppState.instance.saveMushafPage(mappedPage);
      }
    } else {
      final int targetSurah = _effectiveSurah;
      if (widget.controller.targetSurah != targetSurah) {
        widget.controller.setTargetSurah(
          targetSurah,
          preserveOtherSurahStates: true,
          clearTargetSurah: false,
        );
      }
    }
    _surahNotifier.value = _effectiveSurah;
  }

  void _onMushafPageChanged() {
    if (AppState.instance.isMushafMode) {
      final newSurah = _effectiveSurah;
      if (_surahNotifier.value != newSurah) {
        _surahNotifier.value = newSurah;
      }
    }
  }

  int get _effectiveSurah {
    if (AppState.instance.isMushafMode) {
      final page = AppState.instance.currentMushafPage.value;
      final activeAyah = widget.controller.activeAyah.value;
      final activeSurah = widget.controller.targetSurah;
      if (activeAyah != null &&
          MushafView.isAyahOnPage(
            pageNumber: page,
            surah: activeSurah,
            ayah: activeAyah,
          )) {
        return activeSurah;
      }
      final dominant = MushafView.getDominantSurahOnPage(page);
      if (dominant != null) {
        return dominant;
      }
      final first = MushafView.getFirstAyahOnPage(page);
      if (first != null) {
        return first.$1;
      }
    }
    return widget.controller.targetSurah;
  }

  void _showSurahPicker({int initialTab = 0}) {
    DialogService.showSurahPicker(
      context,
      current: _effectiveSurah,
      controller: widget.controller,
      isRecording: widget.isRecording,
      isVoiceSearching: widget.isVoiceSearching,
      onToggleRecord: widget.onToggleRecord,
      onVoiceSearchToggle: widget.onVoiceSearchToggle,
      initialTab: initialTab,
      onPick: (n, {ayah}) async {
          QuranAudioService.instance.stop();
          if (widget.isRecording) {
            widget.onToggleRecord();
          }
          if (Navigator.of(context).canPop()) {
            Navigator.pop(context);
          }
          if (!mounted) return;

          final targetAyah = ayah ?? 1;
          final app = AppState.instance;
          final bool keepPrayerMode =
              AppFlavorConfig.current.flavor == AppFlavor.mipray ||
                  app.isPrayerMode;
          if (app.isHomeMode) app.setHomeMode(false);
          if (app.isIqroMode) app.setIqroMode(false);
          if (keepPrayerMode) {
            if (!app.isPrayerMode) {
              await app.setPrayerMode(true);
            }
          } else {
            if (app.isPrayerMode) app.setPrayerMode(false);
          }
          await widget.controller.setTargetSurah(
            n,
            preserveOtherSurahStates: true,
            clearTargetSurah: false,
          );
          widget.controller.setManualAyah(n, targetAyah);
          app.saveLastPosition(n, targetAyah);
          final mappedPage =
              MushafView.getPageForAyah(n, targetAyah);
          if (mappedPage != null) {
            app.saveMushafPage(mappedPage);
          }
          if (!keepPrayerMode) {
            app.triggerMushafAyahSpotlight(n, targetAyah);
          }
          unawaited(QuranTimingService.instance.ensureSurahLoaded(n));
          unawaited(QuranAudioService.ensureAyahDownloaded(n, 1));

          setState(() {
            _lastAyah = null;
          });
        },
    );
  }

  void _showSettingsDialog() {
    DialogService.showSettings(context, controller: widget.controller);
  }

  void _showSpeedSelectionDialog() {
    DialogService.showSpeedSelection(
      context,
      onSpeedSelected: () => AppState.instance.setHasChosenAutoScrollSpeed(true),
    );
  }

  Future<void> _toggleScreenRecording() async {
    final sr = ScreenRecordingService.instance;
    if (sr.isRecordingNotifier.value) {
      await sr.stopRecording();
      return;
    }
    final app = AppState.instance;
    final maglis = MaglisController.instance;
    final int surah = _effectiveSurah;
    final String surahName = _getSurahName(surah, app.isArabic);
    final int ayah = widget.controller.activeAyah.value ?? app.lastAyah;

    await sr.startRecording(
      isMaglis: maglis.inSession,
      surah: surah,
      surahName: surahName,
      ayah: ayah,
      isExternalMicActive: widget.isRecording || widget.isVoiceSearching,
      maglisRoomCode: maglis.inSession ? maglis.roomCode : null,
    );
  }

  Widget _buildCommandDock(
    ThemeColors c,
    AppState app, {
    required bool isSideRail,
  }) {
    return AnimatedBuilder(
      animation: _bottomBarListenable,
      builder: (context, _) {
        final effectiveSurah = _effectiveSurah;
        final surahName = _getSurahName(effectiveSurah, app.isArabic);
        final maglis = MaglisController.instance;
        final int peerCount = maglis.participantCount;
        final bool isMiHafizOnly =
            AppFlavorConfig.current.flavor == AppFlavor.mihafiz;

        // Toybox Glossy Kids Mode Bottom Dock for Mushaf (identical AI Mic engine!)
        if (!isSideRail &&
            app.isMushafMode &&
            app.isKidsMode &&
            !app.isIqroMode &&
            !app.isPrayerMode) {
          final bool translationShown =
              app.mushafTranslationPinnedNotifier.value ||
                  ((widget.isRecording ||
                          QuranAudioService.instance.isPlayingNotifier.value) &&
                      app.mushafLiveSubtitleNotifier.value);
          return MushafKidsBottomDock(
            key: const ValueKey('mushaf_kids_bottom_dock'),
            isRecording: widget.isRecording,
            isLoadingEngine: widget.isLoadingEngine,
            isIndonesian: app.isIndonesian,
            isTranslationActive: translationShown,
            isAutoTalqin: app.autoTalqinEnabled,
            isSambungAyat: app.sambungAyatEnabled,
            isTajweed: app.currentMode == AppMode.tajweed,
            isBlur: app.isBlurMode,
            onHomeTap: () {
              app.setHomeMode(true);
            },
            onPlayReciteTap: () async {
              final player = QuranAudioService.instance;
              if (player.isPlayingNotifier.value) {
                await player.pause();
              } else {
                final curSurah = effectiveSurah;
                final curAyah =
                    widget.controller.activeAyah.value ?? app.lastAyah;
                await player.play(
                  surah: curSurah,
                  ayah: curAyah,
                  continuous: true,
                );
              }
            },
            onTracePenTap: () {
              app.dismissBanner();
              app.setMushafTraceMode(true);
            },
            onMicTap: () {
              app.dismissBanner();
              CamcorderSoundHelper.instance.playRecordChime(
                isStart: !widget.isRecording,
              );
              if (widget.isVoiceSearching) {
                widget.onVoiceSearchToggle();
              } else {
                widget.onToggleRecord();
              }
            },
            onToggleTranslationTap: () {
              final next = !app.mushafTranslationPinnedNotifier.value;
              app.mushafTranslationPinnedNotifier.value = next;
              if (next && !app.mushafLiveSubtitleNotifier.value) {
                unawaited(app.toggleMushafLiveSubtitle());
              }
            },
            onToggleAutoTalqin: _handleToggleAutoTalqin,
            onToggleSambungAyat: _handleToggleSambungAyat,
            onToggleTajweed: _handleToggleTajweed,
            onToggleBlur: () {
              app.toggleBlurMode();
              CamcorderSoundHelper.instance.playToggleClick(
                isOn: app.isBlurMode,
              );
              if (app.isBlurMode) {
                app.showBlurBanner(true);
              } else {
                app.dismissBanner();
              }
            },
            onSearchTap: _showSurahPicker,
            onQuizTap: () {
              if (widget.isRecording) {
                widget.onToggleRecord();
              }
              unawaited(
                HafizStudioScreen.show(
                  context,
                  controller: widget.controller,
                ),
              );
            },
          );
        }

        return BottomActionBar(
          key: ValueKey(isSideRail ? 'adaptive_side_rail' : 'unified_dock_bar'),
          isSideRail: isSideRail,
          onHomeTap: () {
            if (app.isIqroMode) {
              IqroAudioService.instance.stop();
            }
            app.setHomeMode(true);
          },
          isRecording: widget.isRecording,
          isLoadingEngine: widget.isLoadingEngine,
          c: c,
          onMic: () {
            app.dismissBanner();
            CamcorderSoundHelper.instance.playRecordChime(
              isStart: !widget.isRecording,
            );
            if (widget.isVoiceSearching) {
              widget.onVoiceSearchToggle();
            } else {
              widget.onToggleRecord();
            }
          },
          isBlur: app.isBlurMode,
          onToggleBlur: () {
            app.toggleBlurMode();
            CamcorderSoundHelper.instance.playToggleClick(
              isOn: app.isBlurMode,
            );
            if (app.isBlurMode) {
              app.showBlurBanner(true);
            } else {
              app.dismissBanner();
            }
          },
          isTajweed: app.currentMode == AppMode.tajweed,
          onToggleTajweed: _handleToggleTajweed,
          surahName: app.isIqroMode
              ? "Iqro' ${app.iqroJilid} • ${app.iqroPage}"
              : surahName,
          onSurahTap: app.isIqroMode
              ? () => IqroPickerSheet.show(context)
              : _showSurahPicker,
          isIqroMode: app.isIqroMode,
          onIqroTap: isMiHafizOnly
              ? null
              : () {
                  app.dismissBanner();
                  IqroPickerSheet.show(context);
                },
          onPrayerViewTap: (app.isIqroMode || isMiHafizOnly)
              ? null
              : () => app.setPrayerMode(true, fromPrayerMenu: false),
          isAutoTalqin: app.autoTalqinEnabled,
          onToggleAutoTalqin: _handleToggleAutoTalqin,
          isSambungAyat: app.sambungAyatEnabled,
          onToggleSambungAyat: _handleToggleSambungAyat,
          onSettingsTap: () {
            _showSettingsDialog();
          },
          isVoiceSearching: widget.isVoiceSearching,
          onVoiceSearchTap: () {
            app.dismissBanner();
            widget.onVoiceSearchToggle();
          },
          isScreenRecording:
              ScreenRecordingService.instance.isRecordingNotifier.value,
          onScreenRecordTap: () {
            app.dismissBanner();
            if (!ScreenRecordingService.instance.isRecordingNotifier.value &&
                !SubscriptionService.instance.isPremium) {
              SubscriptionPaywallSheet.show(context);
              return;
            }
            unawaited(_toggleScreenRecording());
          },
          onOpenRecordingsTap: () {
            DialogService.showScreenRecordings(
              context,
              onStartRecordTap: () => unawaited(_toggleScreenRecording()),
            );
          },
          onPlayReciteTap: () async {
            if (app.isIqroMode) {
              final iqroAudio = IqroAudioService.instance;
              if (iqroAudio.isPlaying) {
                await iqroAudio.stop();
                return;
              }
              final page = IqroController.instance.currentPageData;
              if (page != null && page.content.isNotEmpty) {
                final idx = IqroController.instance.activeIndex
                    .clamp(0, page.content.length - 1);
                final cell = page.content[idx];
                await iqroAudio.speakArabic(
                  cell.arabic,
                  latinText: cell.latin,
                );
              }
              return;
            }
            final player = QuranAudioService.instance;
            if (player.isPlayingNotifier.value) {
              await player.pause();
            } else {
              final curSurah = effectiveSurah;
              final curAyah =
                  widget.controller.activeAyah.value ?? app.lastAyah;
              await player.play(
                surah: curSurah,
                ayah: curAyah,
                continuous: true,
              );
            }
          },
          isInMaglis: maglis.inSession,
          maglisRoomCode: maglis.roomCode,
          maglisPeerCount: peerCount,
          isRemoteReciting: maglis.isRemoteReciting,
          onMaglisChatTap: () {
            DialogService.showMaglisChat(context);
          },
          onMaglisTap: isMiHafizOnly
              ? null
              : () async {
                  app.recordMaglisTap();
                  if (!app.hasSeenMaglisExplanation) {
                    await DialogService.showMaglisExplanation(context);
                    if (context.mounted) {
                      DialogService.showMaglisEntry(context);
                    }
                  } else {
                    DialogService.showMaglisEntry(context);
                  }
                },
          onMaglisExitTap: () async {
            if (widget.isRecording) {
              widget.onToggleRecord();
            }
            app.exitMaglisSession();
            await maglis.leaveSession();
            app.showBanner(AppBannerInfo(
              id: 'maglis_left',
              messageAr: 'تمت مغادرة المجلس بنجاح',
              messageEn: 'Left Majlis session',
              messageId: 'Berhasil keluar dari sesi Majlis',
              icon: Icons.exit_to_app_rounded,
            ));
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.paddingOf(context).bottom;
    final safeLeft = MediaQuery.paddingOf(context).left;
    final double pageLabelLeft = safeLeft + 16.0;
    final app = AppState.instance;

    return ListenableBuilder(
      listenable: _screenThemeLanguageListenable,
      builder: (context, child) {
        final c = app.colors;
        final double overlayBottomBase = bottom;

        return PopScope(
          canPop: app.isHomeMode,
          onPopInvokedWithResult: (didPop, _) {
            if (didPop || app.isHomeMode) return;
            if (app.isPrayerMode) {
              app.setPrayerMode(false);
            } else if (app.isIqroMode) {
              IqroAudioService.instance.stop();
              app.setIqroMode(false);
              app.setHomeMode(true);
            } else {
              app.setHomeMode(true);
            }
          },
          child: Directionality(
            textDirection: app.isArabic ? TextDirection.rtl : TextDirection.ltr,
            child: Scaffold(
              resizeToAvoidBottomInset: false,
              backgroundColor: c.bg,
              body: ValueListenableBuilder<bool>(
                valueListenable: _isAutoScrolling,
                child: Positioned.fill(child: _buildVerseContent(c, app)),
                builder: (context, isAutoScrolling, verseContentChild) {
                  final Widget contentStack = Stack(
                    fit: StackFit.expand,
                    children: [
                      // Main Verse Content (Mushaf View or Verse List View - preserved across auto-scroll toggles)
                      if (verseContentChild != null) verseContentChild,

                      // Live AI Blur Tasmi' Mission Verification Bar (auto-appears in Blur Mode on today's mission Surah)
                      if (!app.isIqroMode &&
                          !app.isPrayerMode &&
                          !widget.isVoiceSearching)
                        Positioned(
                          top: MediaQuery.paddingOf(context).top + 48.0,
                          left: 12,
                          right: 12,
                          child: ValueListenableBuilder<bool>(
                            valueListenable: app.blurModeNotifier,
                            builder: (context, isBlur, _) {
                              if (!isBlur) return const SizedBox.shrink();
                              return HafizLiveTasmiBar(
                                controller: widget.controller,
                              );
                            },
                          ),
                        ),

                      // Real-Time Mad & Ghunnah Duration Meter
                      if (widget.isRecording && !app.isIqroMode && !app.isPrayerMode)
                        Positioned(
                          bottom: bottom + 84,
                          left: 20,
                          right: 20,
                          child: const MadMeterPill(),
                        ),

                      // Live Translation Subtitle Bar in Mushaf Mode (dynamically dodges the active ayah so it NEVER covers what is being read!)
                      if (app.isMushafMode &&
                          !app.isMushafTraceMode &&
                          !app.isIqroMode &&
                          !app.isPrayerMode &&
                          !widget.isVoiceSearching)
                        Positioned.fill(
                          child: _MushafLiveTranslationSubtitle(
                            controller: widget.controller,
                            isRecording: widget.isRecording,
                            topInset: MediaQuery.of(context).padding.top +
                                (app.isKidsMode ? 52.0 : 56.0),
                            bottomInset: widget.isRecording
                                ? bottom + 132.0
                                : bottom + (app.isKidsMode ? 84.0 : 82.0),
                            c: c,
                            app: app,
                          ),
                        ),

                      // Quick 1-Tap Inline Translation Toggle in Terjemahan (Verse List) Mode
                      if (!app.isMushafMode &&
                          !app.isIqroMode &&
                          !app.isPrayerMode &&
                          !widget.isRecording &&
                          !widget.isVoiceSearching &&
                          !isAutoScrolling)
                        Positioned(
                          right: MediaQuery.of(context).padding.right + 14.0,
                          bottom: bottom + 56.0,
                          child: _InlineTranslationTogglePill(c: c, app: app),
                        ),

                      // Bottom Action Bar (Compact icon dock with centered Mic orb cleanly below Mushaf)
                      if (!app.isPrayerMode && !(app.isMushafMode && app.isMushafTraceMode))
                        AnimatedPositioned(
                          duration: const Duration(milliseconds: 280),
                          curve: Curves.easeOutCubic,
                          bottom: (!app.isIqroMode && !app.isMushafMode && isAutoScrolling) ? -90.0 : 0,
                          left: 0,
                          right: 0,
                          child: AnimatedOpacity(
                            duration: const Duration(milliseconds: 220),
                            opacity: (!app.isIqroMode && !app.isMushafMode && isAutoScrolling) ? 0.0 : 1.0,
                            child: IgnorePointer(
                              ignoring: !app.isIqroMode && !app.isMushafMode && isAutoScrolling,
                              child: _buildCommandDock(c, app, isSideRail: false),
                            ),
                          ),
                        ),

                      // Auto-Scroll / Pause button in Verse List mode
                      if (!app.isIqroMode && !app.isPrayerMode && !app.isMushafMode && !widget.isRecording && !widget.isVoiceSearching)
                        AnimatedPositioned(
                          duration: const Duration(milliseconds: 280),
                          curve: Curves.easeOutCubic,
                          left: pageLabelLeft - 13.0,
                          bottom: isAutoScrolling
                              ? (bottom + 18.0 - 13.0)
                              : (bottom + 60.0 - 13.0),
                          child: _AutoScrollFloatingButton(
                            isAutoScrolling: isAutoScrolling,
                            c: c,
                            app: app,
                            onTap: () {
                              _verseListKey.currentState?.toggleAutoScroll();
                            },
                            onLongPress: _showSpeedSelectionDialog,
                          ),
                        ),

                      // Floating Status Pills (Majlis Room Pill + Mistake Comparison Pill)
                      if (!widget.isVoiceSearching)
                        _buildFloatingStatusPills(
                          c,
                          app,
                          overlayBottomBase,
                          pageLabelLeft,
                        ),

                      // Modern Floating Slide-Up Banner
                      ValueListenableBuilder<AppBannerInfo?>(
                        valueListenable: app.bannerNotifier,
                        builder: (context, activeBanner, _) =>
                            _buildModernBottomBanner(
                          c,
                          app,
                          overlayBottomBase,
                          activeBanner,
                        ),
                      ),

                      // Floating Download Progress Pill
                      _buildMinimizedDownloadPill(
                        c,
                        app,
                        bottom,
                      ),
                    ],
                  );

                  return contentStack;
                },
              ),
            ),
          ),
        );
      },
    );
  }

  /// Floating compact pills sitting cleanly in the bottom safe margin above the dock:
  /// - Mistake Comparison Pill (when mistake snippets were captured)
  /// - Majlis Room Status Pill (when in an active Majlis session)
  Widget _buildFloatingStatusPills(
      ThemeColors c, AppState app, double bottom, double pageLabelLeft) {
    final safeRight = MediaQuery.paddingOf(context).right;
    final maglis = MaglisController.instance;
    final sr = ScreenRecordingService.instance;
    final audio = QuranAudioService.instance;

    return ListenableBuilder(
      listenable: Listenable.merge([
        MistakeAudioService.instance.clipCountNotifier,
        maglis,
        maglis.connectionHealthNotifier,
        maglis.isRejoiningNotifier,
        app.maglisContinuityNotifier,
        app.bannerNotifier,
        audio.isPlayingNotifier,
        audio.selectedQariNotifier,
        audio.playbackModeNotifier,
        audio.isPlayingTranslationSegmentNotifier,
        audio.playbackSpeedNotifier,
        audio.loopConfigNotifier,
        audio.sleepTimerRemainingNotifier,
        sr.isRecordingNotifier,
        sr.elapsedSecondsNotifier,
        sr.latestCompletedNotifier,
        sr.isLiveStreamingNotifier,
        sr.liveStatusNotifier,
        sr.liveElapsedSecondsNotifier,
        sr.liveBitrateKbpsNotifier,
      ]),
      builder: (context, _) {
        if (app.bannerNotifier.value != null) {
          return const SizedBox.shrink();
        }

        final clips = MistakeAudioService.instance.clips;
        final bool showMistakePill =
            !widget.isRecording && clips.isNotEmpty;
        final bool showMaglisPill = maglis.inSession;
        final MaglisContinuityInfo? continuity =
            !showMaglisPill ? app.maglisContinuity : null;
        final bool showRejoinPill =
            !showMaglisPill && continuity != null && !continuity.isExpired;
        final bool showAudioPill = audio.isPlayingNotifier.value ||
            audio.isPaused ||
            audio.loopConfigNotifier.value.enabled ||
            audio.sleepTimerRemainingNotifier.value != null;
        final bool showLivePill = sr.isLiveStreamingNotifier.value;
        final bool showScreenRecPill =
            !showLivePill && sr.isRecordingNotifier.value;
        final SavedScreenRecording? completedRec =
            (!showScreenRecPill && !showLivePill)
                ? sr.latestCompletedNotifier.value
                : null;

        if (!showMistakePill &&
            !showMaglisPill &&
            !showRejoinPill &&
            !showAudioPill &&
            !showLivePill &&
            !showScreenRecPill &&
            completedRec == null) {
          return const SizedBox.shrink();
        }

        final bool isDark = app.isDarkMode;
        final bool isId = app.isIndonesian;
        final bool isAr = app.isArabic;

        final Color pillBg =
            isDark ? const Color(0xF2121923) : const Color(0xFCFFFFFF);
        final List<BoxShadow> pillShadow = [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.38 : 0.08),
            blurRadius: 12,
            offset: const Offset(0, 3),
          ),
        ];

        Widget? mistakeWidget;
        if (showMistakePill) {
          final Color rose =
              isDark ? const Color(0xFFFB7185) : const Color(0xFFE11D48);
          final int count = clips.length;
          final String label = showMaglisPill
              ? (isId ? '$count Koreksi' : '$count Clips')
              : (isId
                  ? '$count Rekaman Salah • Bandingkan'
                  : (isAr
                      ? '${QuranTypography.toArabicDigits(count)} خطأ • مقارنة'
                      : '$count Mistakes • Compare'));

          mistakeWidget = Material(
            color: Colors.transparent,
            child: InkWell(
              borderRadius: BorderRadius.circular(22),
              onTap: () {
                DialogService.showMistakeCompare(
                  context,
                  clip: clips.last,
                );
              },
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
                decoration: BoxDecoration(
                  color: pillBg,
                  borderRadius: BorderRadius.circular(22),
                  border: Border.all(
                    color: rose.withValues(alpha: isDark ? 0.45 : 0.32),
                    width: 1.0,
                  ),
                  boxShadow: pillShadow,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.compare_arrows_rounded,
                      size: 14.5,
                      color: rose,
                    ),
                    const SizedBox(width: 5.5),
                    Text(
                      label,
                      style: TextStyle(
                        color:
                            isDark ? const Color(0xFFF8FAFC) : const Color(0xFF0F172A),
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        }

        Widget? maglisWidget;
        if (showMaglisPill) {
          final String rawCode = maglis.roomCode;
          final String userName = app.maglisUserName.trim();
          final String primaryText =
              userName.isNotEmpty ? userName : (rawCode.isEmpty ? '----' : rawCode);
          final int peerCount =
              maglis.participantCount > 0 ? maglis.participantCount : 1;
          final bool activeRecite =
              maglis.isRemoteReciting || widget.isRecording;
          final MaglisConnectionHealth health = maglis.connectionHealth;
          final int rttMs = maglis.bestRttMs;
          final bool isReconnecting =
              health == MaglisConnectionHealth.reconnecting ||
              health == MaglisConnectionHealth.connecting;
          final Color emerald =
              isDark ? const Color(0xFF10B981) : const Color(0xFF059669);
          final Color amber = const Color(0xFFF59E0B);
          final Color statusDotColor = isReconnecting ? amber : emerald;
          final Color nameColor = userName.isNotEmpty
              ? (isDark ? const Color(0xFF34D399) : const Color(0xFF047857))
              : (isDark ? const Color(0xFFF8FAFC) : const Color(0xFF0F172A));

          maglisWidget = Material(
            color: Colors.transparent,
            child: InkWell(
              borderRadius: BorderRadius.circular(22),
              onTap: () {
                if (isReconnecting) {
                  unawaited(maglis.retryConnections());
                  app.showBanner(
                    AppBannerInfo(
                      id: 'maglis_manual_retry',
                      messageAr: 'جاري إعادة الاتصال بالمجلس...',
                      messageEn: 'Reconnecting to Majlis peers...',
                      messageId: 'Menyambung ulang koneksi Majlis...',
                      icon: Icons.sync_rounded,
                      customDuration: const Duration(seconds: 2),
                    ),
                  );
                  return;
                }
                if (rawCode.isNotEmpty) {
                  Clipboard.setData(ClipboardData(text: rawCode));
                  app.showBanner(
                    AppBannerInfo(
                      id: 'maglis_code_copied',
                      messageAr: 'تم نسخ رمز المجلس: $rawCode',
                      messageEn: 'Majlis code copied: $rawCode',
                      messageId: 'Kode Majlis disalin: $rawCode',
                      icon: Icons.copy_rounded,
                      customDuration: const Duration(seconds: 2),
                    ),
                  );
                }
              },
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(
                  color: pillBg,
                  borderRadius: BorderRadius.circular(22),
                  border: Border.all(
                    color: isReconnecting
                        ? amber.withValues(alpha: isDark ? 0.65 : 0.55)
                        : activeRecite
                            ? emerald.withValues(alpha: isDark ? 0.55 : 0.38)
                            : (isDark
                                ? Colors.white.withValues(alpha: 0.14)
                                : const Color(0xFFCBD5E1)
                                    .withValues(alpha: 0.85)),
                    width: 1.0,
                  ),
                  boxShadow: pillShadow,
                ),
                child: Directionality(
                  textDirection: TextDirection.ltr,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // Halo live status dot
                      Container(
                        width: 13,
                        height: 13,
                        decoration: BoxDecoration(
                          color: statusDotColor.withValues(
                              alpha: isDark ? 0.22 : 0.16),
                          shape: BoxShape.circle,
                        ),
                        alignment: Alignment.center,
                        child: Container(
                          width: 6.5,
                          height: 6.5,
                          decoration: BoxDecoration(
                            color: statusDotColor,
                            shape: BoxShape.circle,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6.5),
                      Text(
                        primaryText,
                        style: TextStyle(
                          fontFamily: 'cairo',
                          color: nameColor,
                          fontWeight: FontWeight.w800,
                          fontSize: 12.2,
                          letterSpacing: userName.isNotEmpty ? 0.4 : 0.6,
                          height: 1.1,
                        ),
                      ),
                      if (maglis.isHost) ...[
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            gradient: const LinearGradient(
                              colors: [Color(0xFF059669), Color(0xFF0D9488)],
                            ),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: const Text(
                            'USTADZ',
                            style: TextStyle(
                              fontSize: 8.2,
                              fontWeight: FontWeight.w900,
                              color: Colors.white,
                              letterSpacing: 0.5,
                              height: 1.0,
                            ),
                          ),
                        ),
                      ],
                      Container(
                        width: 1,
                        height: 12,
                        margin: const EdgeInsets.symmetric(horizontal: 8),
                        color: isDark
                            ? Colors.white.withValues(alpha: 0.16)
                            : const Color(0xFFCBD5E1),
                      ),
                      Icon(
                        Icons.people_alt_rounded,
                        size: 13.5,
                        color: isDark
                            ? const Color(0xFF94A3B8)
                            : const Color(0xFF64748B),
                      ),
                      const SizedBox(width: 4),
                      Text(
                        '$peerCount',
                        style: TextStyle(
                          color: isDark
                              ? const Color(0xFFE2E8F0)
                              : const Color(0xFF1E293B),
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      if (isReconnecting) ...[
                        const SizedBox(width: 6),
                        Text(
                          isId ? '• Ulang' : '• Retry',
                          style: TextStyle(
                            color: amber,
                            fontSize: 10.5,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ] else if (health == MaglisConnectionHealth.connected &&
                          rttMs > 0) ...[
                        const SizedBox(width: 6),
                        Text(
                          '${rttMs}ms',
                          style: TextStyle(
                            color: emerald,
                            fontSize: 10.2,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          );
        } else if (showRejoinPill) {
          final bool isRejoining = maglis.isRejoiningNotifier.value;
          final Color emerald =
              isDark ? const Color(0xFF10B981) : const Color(0xFF059669);
          final String rejoinLabel = isRejoining
              ? (isId ? 'Menyambung...' : 'Rejoining...')
              : (continuity.isHost
                  ? (isId
                      ? 'Buka Lagi · ${continuity.roomCode}'
                      : 'Reopen · ${continuity.roomCode}')
                  : (isId
                      ? 'Gabung Lagi · ${continuity.roomCode}'
                      : 'Rejoin · ${continuity.roomCode}'));

          maglisWidget = Container(
            padding: const EdgeInsets.fromLTRB(10, 5, 7, 5),
            decoration: BoxDecoration(
              color: pillBg,
              borderRadius: BorderRadius.circular(22),
              border: Border.all(
                color: emerald.withValues(alpha: isDark ? 0.55 : 0.42),
                width: 1.0,
              ),
              boxShadow: pillShadow,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                GestureDetector(
                  onTap: isRejoining
                      ? null
                      : () => unawaited(
                            MaglisController.instance
                                .rejoinSavedSessionWithBanner(),
                          ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (isRejoining)
                        SizedBox(
                          width: 13,
                          height: 13,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            valueColor: AlwaysStoppedAnimation<Color>(emerald),
                          ),
                        )
                      else
                        Icon(
                          Icons.wifi_calling_3_rounded,
                          size: 14.5,
                          color: emerald,
                        ),
                      const SizedBox(width: 6),
                      Text(
                        rejoinLabel,
                        style: TextStyle(
                          color: isDark
                              ? const Color(0xFFF8FAFC)
                              : const Color(0xFF0F172A),
                          fontSize: 11.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                ),
                if (!isRejoining) ...[
                  const SizedBox(width: 6),
                  GestureDetector(
                    onTap: () => unawaited(app.clearMaglisContinuity()),
                    child: Icon(
                      Icons.close_rounded,
                      size: 15,
                      color: isDark
                          ? const Color(0xFF94A3B8)
                          : const Color(0xFF64748B),
                    ),
                  ),
                ],
              ],
            ),
          );
        }

        Widget? screenRecWidget;
        if (showLivePill) {
          final liveStatus = sr.liveStatusNotifier.value;
          final int secs = sr.liveElapsedSecondsNotifier.value;
          final int kbps = sr.liveBitrateKbpsNotifier.value;
          final String timeStr =
              SavedScreenRecording.formatDuration(secs * 1000);
          final bool isConnecting = liveStatus == LiveStreamStatus.connecting;
          final String label = isConnecting
              ? (isId ? 'MENGHUBUNGKAN...' : 'CONNECTING...')
              : (kbps > 0 ? 'LIVE $timeStr · $kbps kbps' : 'LIVE $timeStr');
          screenRecWidget = Material(
            color: Colors.transparent,
            child: InkWell(
              borderRadius: BorderRadius.circular(22),
              onTap: () {
                final int surah = _effectiveSurah;
                DialogService.showLiveStream(
                  context,
                  surah: surah,
                  surahName: _getSurahName(surah, app.isArabic),
                  ayah: widget.controller.activeAyah.value ?? app.lastAyah,
                  isExternalMicActive:
                      widget.isRecording || widget.isVoiceSearching,
                );
              },
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
                decoration: BoxDecoration(
                  color: isConnecting
                      ? const Color(0xFFD97706)
                      : const Color(0xFFE11D48),
                  borderRadius: BorderRadius.circular(22),
                  boxShadow: [
                    BoxShadow(
                      color: (isConnecting
                              ? const Color(0xFFD97706)
                              : const Color(0xFFE11D48))
                          .withValues(alpha: 0.35),
                      blurRadius: 10,
                      offset: const Offset(0, 3),
                    ),
                  ],
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.sensors_rounded,
                      size: 14,
                      color: Colors.white,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      label,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.3,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        } else if (showScreenRecPill) {
          final int secs = sr.elapsedSecondsNotifier.value;
          final String timeStr =
              SavedScreenRecording.formatDuration(secs * 1000);
          screenRecWidget = Material(
            color: Colors.transparent,
            child: InkWell(
              borderRadius: BorderRadius.circular(22),
              onTap: () => unawaited(_toggleScreenRecording()),
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
                decoration: BoxDecoration(
                  color: const Color(0xFFE11D48),
                  borderRadius: BorderRadius.circular(22),
                  boxShadow: [
                    BoxShadow(
                      color: const Color(0xFFE11D48).withValues(alpha: 0.35),
                      blurRadius: 10,
                      offset: const Offset(0, 3),
                    ),
                  ],
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 7,
                      height: 7,
                      decoration: const BoxDecoration(
                        color: Colors.white,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      'REC $timeStr',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.4,
                      ),
                    ),
                    const SizedBox(width: 6),
                    const Icon(
                      Icons.stop_rounded,
                      size: 14,
                      color: Colors.white,
                    ),
                  ],
                ),
              ),
            ),
          );
        } else if (completedRec != null) {
          final Color emerald =
              isDark ? const Color(0xFF10B981) : const Color(0xFF059669);
          screenRecWidget = Container(
            padding: const EdgeInsets.fromLTRB(10, 5, 6, 5),
            decoration: BoxDecoration(
              color: pillBg,
              borderRadius: BorderRadius.circular(22),
              border: Border.all(
                color: emerald.withValues(alpha: isDark ? 0.50 : 0.35),
                width: 1.0,
              ),
              boxShadow: pillShadow,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                GestureDetector(
                  onTap: () {
                    sr.clearLatestCompleted();
                    DialogService.showRecordingPreview(
                      context,
                      recording: completedRec,
                    );
                  },
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.play_circle_filled_rounded,
                        size: 16,
                        color: emerald,
                      ),
                      const SizedBox(width: 5),
                      Text(
                        isId
                            ? 'Video Tersimpan • Putar/Share'
                            : 'Saved • Play/Share',
                        style: TextStyle(
                          color: isDark
                              ? const Color(0xFFF8FAFC)
                              : const Color(0xFF0F172A),
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 6),
                GestureDetector(
                  onTap: () => sr.shareRecording(completedRec),
                  child: Icon(
                    Icons.share_rounded,
                    size: 14.5,
                    color: emerald,
                  ),
                ),
                const SizedBox(width: 4),
                GestureDetector(
                  onTap: () => sr.clearLatestCompleted(),
                  child: Icon(
                    Icons.close_rounded,
                    size: 15,
                    color: isDark
                        ? const Color(0xFF94A3B8)
                        : const Color(0xFF64748B),
                  ),
                ),
              ],
            ),
          );
        }

        Widget? prayerViewWidget;
        if (showMaglisPill && !app.isPrayerMode && !app.isIqroMode) {
          final Color emerald =
              isDark ? const Color(0xFF10B981) : const Color(0xFF059669);
          prayerViewWidget = Material(
            color: Colors.transparent,
            child: InkWell(
              borderRadius: BorderRadius.circular(22),
              onTap: () {
                CamcorderSoundHelper.instance.playToggleClick(isOn: true);
                unawaited(app.setPrayerMode(true, fromPrayerMenu: false));
              },
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
                decoration: BoxDecoration(
                  color: pillBg,
                  borderRadius: BorderRadius.circular(22),
                  border: Border.all(
                    color: emerald.withValues(alpha: isDark ? 0.50 : 0.36),
                    width: 1.0,
                  ),
                  boxShadow: pillShadow,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SujudIcon(
                      size: 16,
                      color: emerald,
                    ),
                    const SizedBox(width: 5),
                    Text(
                      isId
                          ? 'Mode Prayer'
                          : (isAr ? 'وضع التركيز' : 'Prayer View'),
                      style: TextStyle(
                        color: isDark
                            ? const Color(0xFFF8FAFC)
                            : const Color(0xFF0F172A),
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        }

        Widget? audioControlWidget;
        if (showAudioPill && !app.isPrayerMode && !app.isIqroMode) {
          final qari = audio.selectedQariNotifier.value;
          final mode = audio.playbackModeNotifier.value;
          final isTransNow = audio.isPlayingTranslationSegmentNotifier.value;
          final speed = audio.playbackSpeedNotifier.value;
          final loop = audio.loopConfigNotifier.value;
          final sleepRem = audio.sleepTimerRemainingNotifier.value;
          final Color sky =
              isDark ? const Color(0xFF38BDF8) : const Color(0xFF0284C7);
          final String tag = loop.enabled
              ? 'Loop ${loop.startAyah}-${loop.endAyah}'
              : (sleepRem != null
                  ? '${sleepRem.inMinutes + 1}m'
                  : '${speed}x');
          final String langBadge =
              QuranTranslationAudioCatalog.activeLanguageBadge;
          final String sourceLabel = isTransNow
              ? 'Arti $langBadge'
              : switch (mode) {
                  QuranAudioPlaybackMode.arabicOnly => qari.shortName,
                  QuranAudioPlaybackMode.indonesianTranslationOnly =>
                    'Arti $langBadge',
                  QuranAudioPlaybackMode.arabicThenIndonesianTranslation =>
                    '${qari.shortName}+$langBadge',
                };
          audioControlWidget = Material(
            color: Colors.transparent,
            child: InkWell(
              borderRadius: BorderRadius.circular(22),
              onTap: () => DialogService.showMurottalControl(
                context,
                currentSurah: _effectiveSurah,
                currentAyah:
                    widget.controller.activeAyah.value ?? app.lastAyah,
              ),
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
                decoration: BoxDecoration(
                  color: pillBg,
                  borderRadius: BorderRadius.circular(22),
                  border: Border.all(
                    color: sky.withValues(alpha: isDark ? 0.50 : 0.36),
                    width: 1.0,
                  ),
                  boxShadow: pillShadow,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      isTransNow ? Icons.translate_rounded : Icons.tune_rounded,
                      size: 13.5,
                      color: sky,
                    ),
                    const SizedBox(width: 5),
                    Text(
                      '$sourceLabel • $tag',
                      style: TextStyle(
                        color: isDark
                            ? const Color(0xFFF8FAFC)
                            : const Color(0xFF0F172A),
                        fontSize: 11.2,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        }

        final List<Widget> pills = [
          if (screenRecWidget != null) screenRecWidget,
          if (maglisWidget != null) maglisWidget,
          if (prayerViewWidget != null) prayerViewWidget,
          if (audioControlWidget != null) audioControlWidget,
          if (mistakeWidget != null) mistakeWidget,
        ];

        return Positioned(
          bottom: bottom + 68,
          left: pageLabelLeft + 36,
          right: safeRight + 52,
          child: Align(
            alignment: Alignment.center,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.center,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (int i = 0; i < pills.length; i++) ...[
                    if (i > 0) const SizedBox(width: 8),
                    pills[i],
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  /// Floating pill shown when Quran audio download is minimized.
  Widget _buildMinimizedDownloadPill(
      ThemeColors c, AppState app, double bottom) {
    return ListenableBuilder(
      listenable: Listenable.merge([
        QuranDownloadService.instance.isDownloading,
        QuranDownloadService.instance.isMinimized,
        QuranDownloadService.instance.progress,
        QuranDownloadService.instance.activePackage,
      ]),
      builder: (context, _) {
        final isDownloading = QuranDownloadService.instance.isDownloading.value;
        final isMinimized = QuranDownloadService.instance.isMinimized.value;
        if (!isDownloading || !isMinimized) {
          return const SizedBox.shrink();
        }

        final progress = QuranDownloadService.instance.progress.value;
        final pkg = QuranDownloadService.instance.activePackage.value;
        final percent = (progress * 100).toInt();
        final isAr = app.isArabic;
        final isDark = app.isDarkMode;

        return Positioned(
          bottom: bottom + 12,
          left: 16,
          right: 16,
          child: Center(
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                borderRadius: BorderRadius.circular(24),
                onTap: () => AudioDownloadDialog.show(context),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  decoration: BoxDecoration(
                    color: isDark ? const Color(0xFF1E293B) : Colors.white,
                    borderRadius: BorderRadius.circular(24),
                    border: Border.all(
                      color: c.primary.withValues(alpha: isDark ? 0.40 : 0.25),
                      width: 1.2,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black
                            .withValues(alpha: isDark ? 0.35 : 0.12),
                        blurRadius: 12,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.2,
                          value: progress.clamp(0.0, 1.0),
                          valueColor: AlwaysStoppedAnimation<Color>(c.primary),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Text(
                        pkg == AudioDownloadPackage.indonesianTranslation
                            ? (isAr
                                ? 'تحميل الترجمة الصوتية: ${QuranTypography.toArabicDigits(percent)}٪'
                                : 'Unduh Arti ${QuranTranslationAudioCatalog.activeDownloadableStudioPack.shortBadge}: $percent%')
                            : (isAr
                                ? 'جاري تحميل التلاوة: ${QuranTypography.toArabicDigits(percent)}٪'
                                : 'Downloading Audio: $percent%'),
                        style: TextStyle(
                          fontFamily: 'cairo',
                          color: c.text,
                          fontSize: 13,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Icon(Icons.open_in_full_rounded,
                          size: 14, color: c.muted),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  String _getSurahName(int surahNum, bool isArabic) {
    final metadata = widget.controller.repository.surahMetadata;
    if (surahNum >= 1 && surahNum <= metadata.length) {
      final s = metadata[surahNum - 1];
      return isArabic ? s.surahName : s.surahNameEn;
    }
    final verse1 = widget.controller.repository.getVerse(surahNum, 1);
    return isArabic ? (verse1?.surahName ?? '') : (verse1?.surahNameEn ?? '');
  }

  // ──────────────────────────────────────────────────────────────────────────
  // Modern Floating Slide-Up Banner (Slides UP from bottom toolbar for all notices)
  // ──────────────────────────────────────────────────────────────────────────
  Widget _buildModernBottomBanner(
      ThemeColors c, AppState app, double bottom, AppBannerInfo? activeBanner) {
    final bool isDark = app.isDarkMode;
    final bool isAr = app.isArabic;
    final bool isVisible = activeBanner != null;

    if (activeBanner != null) {
      _lastBanner = activeBanner;
    }
    final banner = activeBanner ?? _lastBanner;
    if (banner == null) {
      return const SizedBox.shrink();
    }

    final Color accentColor;
    if (banner.customColor != null) {
      accentColor = banner.customColor!(c, isDark);
    } else if (banner.isWarning) {
      accentColor = isDark ? const Color(0xFFF59E0B) : const Color(0xFFD97706);
    } else {
      accentColor = c.primary;
    }

    final Color iconColor =
        (banner.isWarning && isDark) ? const Color(0xFFFBBF24) : accentColor;
    final String message = banner.resolve(app);

    return AnimatedPositioned(
      duration: const Duration(milliseconds: 280),
      curve: Curves.easeOutCubic,
      bottom: isVisible ? (bottom + 78) : (bottom + 16),
      left: 16,
      right: 16,
      child: IgnorePointer(
        ignoring: !isVisible,
        child: AnimatedOpacity(
          duration: const Duration(milliseconds: 240),
          opacity: isVisible ? 1.0 : 0.0,
          child: RepaintBoundary(
            child: Center(
              child: GestureDetector(
                onTap: () {
                  app.dismissBanner();
                },
                child: Container(
                  constraints: const BoxConstraints(maxWidth: 460),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  decoration: BoxDecoration(
                    color: isDark ? c.surfaceHigh : c.surface,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: accentColor.withValues(alpha: isDark ? 0.38 : 0.30),
                      width: 1.1,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color:
                            Colors.black.withValues(alpha: isDark ? 0.35 : 0.08),
                        blurRadius: 14,
                        offset: const Offset(0, -3),
                      ),
                    ],
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 28,
                        height: 28,
                        decoration: BoxDecoration(
                          color:
                              accentColor.withValues(alpha: isDark ? 0.20 : 0.12),
                          borderRadius: BorderRadius.circular(9),
                          border: Border.all(
                            color: accentColor.withValues(
                                alpha: isDark ? 0.42 : 0.32),
                            width: 0.8,
                          ),
                        ),
                        alignment: Alignment.center,
                        child: Icon(
                          banner.icon,
                          color: iconColor,
                          size: 16,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Flexible(
                        child: Text(
                          message,
                          style: TextStyle(
                            color: c.text,
                            height: 1.35,
                            fontWeight: FontWeight.w600,
                            fontSize: 12.5,
                          ),
                          textAlign: isAr ? TextAlign.right : TextAlign.left,
                          textDirection:
                              isAr ? TextDirection.rtl : TextDirection.ltr,
                        ),
                      ),
                      if (banner.onActionTap != null &&
                          banner.resolveActionLabel(app) != null) ...[
                        const SizedBox(width: 8),
                        GestureDetector(
                          onTap: () {
                            final cb = banner.onActionTap;
                            app.dismissBanner();
                            cb?.call(context);
                          },
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: accentColor.withValues(
                                  alpha: isDark ? 0.24 : 0.14),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: accentColor.withValues(
                                    alpha: isDark ? 0.50 : 0.36),
                                width: 0.9,
                              ),
                            ),
                            child: Text(
                              banner.resolveActionLabel(app)!,
                              style: TextStyle(
                                color: isDark
                                    ? const Color(0xFFFDE68A)
                                    : accentColor,
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                              ),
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
        ),
      ),
    );
  }

  void _handleToggleTajweed() {
    final app = AppState.instance;
    final bool newIsTajweed = app.currentMode != AppMode.tajweed;
    if (newIsTajweed && !SubscriptionService.instance.isPremium) {
      SubscriptionPaywallSheet.show(context);
      return;
    }
    CamcorderSoundHelper.instance.playToggleClick(isOn: newIsTajweed);
    if (newIsTajweed) {
      app.setMode(AppMode.tajweed);
      widget.controller.setTajweedMode(true);
      app.showTajweedBanner();
    } else {
      app.setMode(AppMode.wordChecker);
      widget.controller.setTajweedMode(false);
      app.dismissTajweedBanner();
    }
  }

  void _handleToggleAutoTalqin() {
    final app = AppState.instance;
    final next = !app.autoTalqinEnabled;
    if (next && !SubscriptionService.instance.isPremium) {
      SubscriptionPaywallSheet.show(context);
      return;
    }
    CamcorderSoundHelper.instance.playToggleClick(isOn: next);
    app.setAutoTalqinEnabled(next);
    SemanticsService.sendAnnouncement(
      View.of(context),
      next
          ? 'Auto-Talqin aktif. Ketuk dua kali untuk mulai atau jeda.'
          : 'Auto-Talqin dimatikan.',
      TextDirection.ltr,
    );
    if (next) {
      _scheduleAutoTalqinCheck(forceReset: true);
    }
  }

  void _handleToggleSambungAyat() {
    final app = AppState.instance;
    final next = !app.sambungAyatEnabled;
    if (next && !SubscriptionService.instance.isPremium) {
      SubscriptionPaywallSheet.show(context);
      return;
    }
    CamcorderSoundHelper.instance.playToggleClick(isOn: next);
    app.setSambungAyatEnabled(next);
    SemanticsService.sendAnnouncement(
      View.of(context),
      next
          ? 'Sambung Ayat aktif. AI akan melanjutkan bacaan saat Anda berhenti.'
          : 'Sambung Ayat dimatikan.',
      TextDirection.ltr,
    );
    if (next) {
      _lastSambungAyatWordKey = -1;
      _lastSambungAyatProgressKey = -1;
      _scheduleSambungAyatCheck(forceReset: true);
    }
  }

  Widget _buildVerseContent(ThemeColors c, AppState app) {
    if (app.isPrayerMode) {
      return PrayerModeView(
        key: const ValueKey('prayer_view_main'),
        controller: widget.controller,
        isRecording: widget.isRecording,
        isVoiceSearching: widget.isVoiceSearching,
        onToggleRecord: widget.onToggleRecord,
        onVoiceSearchToggle: widget.onVoiceSearchToggle,
        onSelectSurahTap: _showSurahPicker,
        onToggleTajweed: _handleToggleTajweed,
        onToggleAutoTalqin: _handleToggleAutoTalqin,
        onToggleSambungAyat: _handleToggleSambungAyat,
        onHomeTap: () {
          if (widget.isRecording) {
            widget.onToggleRecord();
          }
          app.setHomeMode(true);
          unawaited(app.setPrayerMode(false));
        },
        onExit: () {
          if (AppFlavorConfig.current.flavor == AppFlavor.mipray) {
            app.setHomeMode(true);
            unawaited(app.setPrayerMode(false));
          } else {
            app.setPrayerMode(false);
          }
        },
      );
    }

    if (app.isIqroMode) {
      return IqroView(
        key: const ValueKey('iqro_view_main'),
        c: c,
        isRecording: widget.isRecording,
        onExitIqro: () => app.setIqroMode(false),
      );
    }

    if (app.isMushafMode) {
      return MushafView(
        key: const ValueKey('mushaf_view_main'),
        controller: widget.controller,
        isRecording: widget.isRecording,
        showBottomPageNumber: true,
        onOpenNavigatorTap: () => _showSurahPicker(initialTab: 1),
        onOpenBookmarksTap: () => _showSurahPicker(initialTab: 3),
      );
    }

    return RepaintBoundary(
      key: const ValueKey('verse_list_boundary'),
      child: VerseListView(
        key: _verseListKey,
        controller: widget.controller,
        isRecording: widget.isRecording,
        onToggleRecord: widget.onToggleRecord,
        onAutoScrollChanged: (scrolling) {
          _isAutoScrolling.value = scrolling;
        },
      ),
    );
  }
}

/// Floating Live Translation Subtitle for Mushaf Mode.
/// Automatically tracks the active ayah during AI voice recitation or Qori Murottal
/// playback so the user understands every verse in real time with 0 clicks.
class _MushafLiveTranslationSubtitle extends StatefulWidget {
  final HighlightingController controller;
  final bool isRecording;
  final double topInset;
  final double bottomInset;
  final ThemeColors c;
  final AppState app;

  const _MushafLiveTranslationSubtitle({
    required this.controller,
    required this.isRecording,
    required this.topInset,
    required this.bottomInset,
    required this.c,
    required this.app,
  });

  @override
  State<_MushafLiveTranslationSubtitle> createState() =>
      _MushafLiveTranslationSubtitleState();
}

class _MushafLiveTranslationSubtitleState
    extends State<_MushafLiveTranslationSubtitle> {
  final ScrollController _scrollController = ScrollController();
  String? _lastReqKey;
  String? _lastShownKey;

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _ensureLoaded(int surah, int ayah) {
    final svc = QuranTranslationService.instance;
    final key = '${svc.currentEdition.id}:$surah:$ayah';
    if (svc.getCachedTranslation(surah, ayah) != null) return;
    if (_lastReqKey == key) return;
    _lastReqKey = key;
    unawaited(svc.getTranslation(surah, ayah));
  }

  void _stepAyah(int surah, int ayah, int delta) {
    final target = delta > 0
        ? QuranMetadata.getNextAyah(surah, ayah)
        : QuranMetadata.getPreviousAyah(surah, ayah);
    if (target == null) return;
    HapticFeedback.selectionClick();
    widget.controller.setManualAyah(target.$1, target.$2);
    final page = MushafProvider.instance.getPageForAyah(target.$1, target.$2);
    if (page != null && page != widget.app.currentMushafPage.value) {
      widget.app.currentMushafPage.value = page;
    }
  }

  @override
  Widget build(BuildContext context) {
    final svc = QuranTranslationService.instance;
    final audio = QuranAudioService.instance;
    return ListenableBuilder(
      listenable: Listenable.merge([
        widget.app.mushafLiveSubtitleNotifier,
        widget.app.mushafTranslationPinnedNotifier,
        widget.app.currentMushafPage,
        widget.app.tahfizKidsModeNotifier,
        widget.controller.activeAyah,
        widget.controller.globalRevision,
        audio.isPlayingNotifier,
        svc.currentEditionNotifier,
        svc.translationCacheRevision,
      ]),
      builder: (context, _) {
        final bool isAudioPlaying =
            audio.isPlaying || audio.isPlayingNotifier.value;
        final bool isPinned = widget.app.mushafTranslationPinnedNotifier.value;
        final bool showForLive = (widget.isRecording || isAudioPlaying) &&
            widget.app.mushafLiveSubtitleNotifier.value;

        if (!isPinned && !showForLive) {
          return const SizedBox.shrink();
        }

        final int currentPage = widget.app.currentMushafPage.value > 0
            ? widget.app.currentMushafPage.value
            : 1;

        int surah;
        int ayah;
        if (isAudioPlaying) {
          surah = audio.activeSurah ?? widget.controller.targetSurah;
          ayah = audio.activeAyah ?? widget.controller.activeAyah.value ?? 1;
        } else if (widget.isRecording) {
          surah = widget.controller.targetSurah > 0
              ? widget.controller.targetSurah
              : widget.app.lastSurah;
          ayah = widget.controller.activeAyah.value ?? widget.app.lastAyah;
        } else {
          // Idle pinned mode: prefer selected ayah if it lives on the current page,
          // otherwise automatically follow the first ayah of whichever page the user turns to!
          final selSurah = widget.controller.targetSurah > 0
              ? widget.controller.targetSurah
              : widget.app.lastSurah;
          final selAyah =
              widget.controller.activeAyah.value ?? widget.app.lastAyah;
          final bool selOnPage = MushafProvider.instance.isAyahOnPage(
            pageNumber: currentPage,
            surah: selSurah,
            ayah: selAyah,
          );
          if (selOnPage) {
            surah = selSurah;
            ayah = selAyah;
          } else {
            final firstOnPage =
                MushafProvider.instance.getFirstAyahOnPage(currentPage);
            surah = firstOnPage?.$1 ?? selSurah;
            ayah = firstOnPage?.$2 ?? selAyah;
          }
        }
        if (surah < 1 || ayah < 1) return const SizedBox.shrink();

        final text = svc.getCachedTranslation(surah, ayah);
        if (text == null) {
          _ensureLoaded(surah, ayah);
        }
        final ed = svc.currentEdition;
        final isRtl = ed.languageCode == 'ar' ||
            ed.languageCode == 'ur' ||
            ed.languageCode == 'fa';
        final surahName = QuranMetadata.getSurahNameArabic(surah);
        final verse = widget.controller.repository.getVerse(surah, ayah);

        // Dynamically place subtitle at TOP when the active ayah is in the lower half
        // of the Mushaf page, and at BOTTOM when in the upper half — never covering the ayah!
        final int activePage =
            MushafProvider.instance.getPageForAyah(surah, ayah) ?? currentPage;
        final double yFrac = MushafProvider.instance
            .getAyahVerticalFraction(activePage, surah, ayah);
        final bool placeAtTop = yFrac >= 0.52;

        // High-contrast 100% opaque surface so the card stands out crisply against
        // both light cream Mushaf pages and dark slate Mushaf pages with ZERO bleed-through.
        final bool isDark = widget.app.isDarkMode;
        final Color cardBg = isDark
            ? const Color(0xFF172634)
            : const Color(0xFF102420);
        final Color cardBorder = isDark
            ? const Color(0xFFFBBF24).withValues(alpha: 0.65)
            : const Color(0xFFF59E0B).withValues(alpha: 0.62);
        const Color headerAccent = Color(0xFFFBBF24);
        const Color bodyTextColor = Color(0xFFF8FAFC);
        final Color iconMuted = Colors.white.withValues(alpha: 0.78);

        final double maxBodyHeight =
            math.min(250.0, MediaQuery.sizeOf(context).height * 0.34);

        if (widget.app.isKidsMode) {
          final String shownKey = '${ed.id}_${surah}_$ayah';
          if (_lastShownKey != shownKey) {
            _lastShownKey = shownKey;
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted &&
                  _scrollController.hasClients &&
                  _scrollController.offset > 0) {
                _scrollController.jumpTo(0);
              }
            });
          }
          final String kidsSurahTitle = widget.app.isArabic
              ? surahName
              : QuranMetadata.getSurahNameEnglish(surah);
          return AnimatedAlign(
            duration: const Duration(milliseconds: 280),
            curve: Curves.easeOutCubic,
            alignment: placeAtTop ? Alignment.topCenter : Alignment.bottomCenter,
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                14,
                placeAtTop ? widget.topInset : 0,
                14,
                placeAtTop ? 0 : widget.bottomInset,
              ),
              child: MushafKidsTranslationCard(
                surah: surah,
                ayah: ayah,
                surahTitle: kidsSurahTitle,
                translationText: text,
                isRtl: isRtl,
                isIndonesian: widget.app.isIndonesian,
                isRecording: widget.isRecording,
                isAudioPlaying: isAudioPlaying,
                maxBodyHeight: maxBodyHeight,
                scrollController: _scrollController,
                shownKey: shownKey,
                onHeaderTap: () {
                  AyahDetailSheet.show(
                    context,
                    surah: surah,
                    ayah: ayah,
                    arabicText: verse?.uthmaniWords.join(' ') ?? '',
                  );
                },
                onCloseTap: () {
                  HapticFeedback.selectionClick();
                  widget.app.mushafTranslationPinnedNotifier.value = false;
                  if (widget.isRecording || isAudioPlaying) {
                    unawaited(widget.app.toggleMushafLiveSubtitle());
                  }
                },
                onPrevAyah: () => _stepAyah(surah, ayah, -1),
                onNextAyah: () => _stepAyah(surah, ayah, 1),
              ),
            ),
          );
        }

        return AnimatedAlign(
          duration: const Duration(milliseconds: 280),
          curve: Curves.easeOutCubic,
          alignment: placeAtTop ? Alignment.topCenter : Alignment.bottomCenter,
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              14,
              placeAtTop ? widget.topInset : 0,
              14,
              placeAtTop ? 0 : widget.bottomInset,
            ),
            child: Directionality(
              textDirection: isRtl ? TextDirection.rtl : TextDirection.ltr,
              child: Container(
                constraints: const BoxConstraints(maxWidth: 480),
                padding: const EdgeInsets.fromLTRB(13, 9, 10, 11),
                decoration: BoxDecoration(
                  color: cardBg,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: cardBorder, width: 1.3),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(
                        alpha: isDark ? 0.58 : 0.30,
                      ),
                      blurRadius: 18,
                      offset: const Offset(0, 6),
                    ),
                  ],
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () {
                              AyahDetailSheet.show(
                                context,
                                surah: surah,
                                ayah: ayah,
                                arabicText:
                                    verse?.uthmaniWords.join(' ') ?? '',
                              );
                            },
                            child: Row(
                              children: [
                                const Icon(
                                  Icons.translate_rounded,
                                  size: 14,
                                  color: headerAccent,
                                ),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Text(
                                    '${ed.flag} $surahName • $surah:$ayah',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: headerAccent,
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        if (AppFlavorConfig.current.flavor !=
                            AppFlavor.mihafiz)
                          InkWell(
                            borderRadius: BorderRadius.circular(10),
                            onTap: () {
                              HapticFeedback.selectionClick();
                              QuranTafsirChatSheet.show(
                                context,
                                contextSurah: surah,
                                contextAyah: ayah,
                              );
                            },
                            child: Container(
                              margin: const EdgeInsets.only(right: 4),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: headerAccent.withValues(alpha: 0.16),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                  color: headerAccent.withValues(alpha: 0.42),
                                  width: 0.8,
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(
                                    Icons.auto_awesome_rounded,
                                    size: 11.5,
                                    color: headerAccent,
                                  ),
                                  const SizedBox(width: 3),
                                  Text(
                                    widget.app.isIndonesian ? 'Tafsir' : 'Ask',
                                    style: const TextStyle(
                                      color: headerAccent,
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        if (!widget.isRecording && !isAudioPlaying) ...[
                          InkWell(
                            borderRadius: BorderRadius.circular(8),
                            onTap: () => _stepAyah(surah, ayah, -1),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 3,
                                vertical: 2,
                              ),
                              child: Icon(
                                Icons.chevron_left_rounded,
                                size: 17,
                                color: iconMuted,
                              ),
                            ),
                          ),
                          InkWell(
                            borderRadius: BorderRadius.circular(8),
                            onTap: () => _stepAyah(surah, ayah, 1),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 3,
                                vertical: 2,
                              ),
                              child: Icon(
                                Icons.chevron_right_rounded,
                                size: 17,
                                color: iconMuted,
                              ),
                            ),
                          ),
                        ],
                        GestureDetector(
                          onTap: () {
                            HapticFeedback.selectionClick();
                            widget.app.mushafTranslationPinnedNotifier.value =
                                false;
                            if (widget.isRecording || isAudioPlaying) {
                              unawaited(widget.app.toggleMushafLiveSubtitle());
                            }
                          },
                          child: Padding(
                            padding: const EdgeInsets.only(left: 6),
                            child: Icon(
                              Icons.close_rounded,
                              size: 16,
                              color: iconMuted,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Builder(
                      builder: (context) {
                        final shownKey = '${ed.id}_${surah}_$ayah';
                        if (_lastShownKey != shownKey) {
                          _lastShownKey = shownKey;
                          WidgetsBinding.instance.addPostFrameCallback((_) {
                            if (mounted &&
                                _scrollController.hasClients &&
                                _scrollController.offset > 0) {
                              _scrollController.jumpTo(0);
                            }
                          });
                        }
                        return ConstrainedBox(
                          constraints: BoxConstraints(maxHeight: maxBodyHeight),
                          child: Scrollbar(
                            controller: _scrollController,
                            thumbVisibility: false,
                            radius: const Radius.circular(6),
                            child: SingleChildScrollView(
                              controller: _scrollController,
                              physics: const BouncingScrollPhysics(),
                              child: AnimatedSwitcher(
                                duration: const Duration(milliseconds: 200),
                                child: SizedBox(
                                  key: ValueKey('sub_$shownKey'),
                                  width: double.infinity,
                                  child: Text(
                                    text ??
                                        (widget.app.isIndonesian
                                            ? 'Memuat terjemahan...'
                                            : 'Loading translation...'),
                                    style: const TextStyle(
                                      color: bodyTextColor,
                                      fontSize: 13.0,
                                      height: 1.48,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Compact 1-tap toggle pill in Terjemahan (Verse List) mode to show/hide inline translations.
class _InlineTranslationTogglePill extends StatelessWidget {
  final ThemeColors c;
  final AppState app;

  const _InlineTranslationTogglePill({
    required this.c,
    required this.app,
  });

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: app.showInlineTranslationNotifier,
      builder: (context, shown, _) {
        return GestureDetector(
          onTap: () => unawaited(app.toggleInlineTranslation()),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: shown
                  ? c.gold.withValues(alpha: 0.18)
                  : c.surface.withValues(alpha: 0.90),
              borderRadius: BorderRadius.circular(999),
              border: Border.all(
                color: shown
                    ? c.gold.withValues(alpha: 0.65)
                    : c.textSecondary.withValues(alpha: 0.3),
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.16),
                  blurRadius: 8,
                  offset: const Offset(0, 2),
                ),
              ],
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  shown ? Icons.translate_rounded : Icons.subtitles_off_rounded,
                  size: 14,
                  color: shown ? c.gold : c.textSecondary,
                ),
                const SizedBox(width: 5),
                Text(
                  app.isIndonesian
                      ? (shown ? 'Arti: ON' : 'Arti: OFF')
                      : (shown ? 'Trans: ON' : 'Trans: OFF'),
                  style: TextStyle(
                    color: shown ? c.gold : c.textSecondary,
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Floating tactical button occupying the exact spot where the Mushaf page number sits.
/// - In idle state: displays speed label (e.g. 1.0x) with scroll chevron; tap starts scroll, hold sets speed.
/// - During auto-scroll: transforms smoothly into a Pause button; tap stops auto-scroll.
class _AutoScrollFloatingButton extends StatefulWidget {
  final bool isAutoScrolling;
  final ThemeColors c;
  final AppState app;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  const _AutoScrollFloatingButton({
    required this.isAutoScrolling,
    required this.c,
    required this.app,
    required this.onTap,
    required this.onLongPress,
  });

  @override
  State<_AutoScrollFloatingButton> createState() =>
      _AutoScrollFloatingButtonState();
}

class _AutoScrollFloatingButtonState extends State<_AutoScrollFloatingButton> {
  bool _isDown = false;

  @override
  Widget build(BuildContext context) {
    final isDark = widget.app.isDarkMode;
    final isScroll = widget.isAutoScrolling;

    // Matches the styling and color semantics of the mic bar buttons (like community/maglis button)
    final Color bgColor = isScroll
        ? const Color(0xFF10B981).withValues(alpha: isDark ? 0.22 : 0.15)
        : (isDark ? const Color(0xFF1B2430) : const Color(0xFFF1F5F9));

    final Color borderColor = isScroll
        ? const Color(0xFF10B981).withValues(alpha: isDark ? 0.75 : 0.60)
        : (isDark
            ? Colors.white.withValues(alpha: 0.10)
            : Colors.black.withValues(alpha: 0.08));

    final Color iconColor = isScroll
        ? (isDark ? const Color(0xFF10B981) : const Color(0xFF059699))
        : (isDark ? const Color(0xFFE2E8F0) : const Color(0xFF1E293B));

    return GestureDetector(
      onTapDown: (_) => setState(() => _isDown = true),
      onTapUp: (_) => setState(() => _isDown = false),
      onTapCancel: () => setState(() => _isDown = false),
      onTap: () {
        widget.onTap();
      },
      onLongPress: () {
        widget.onLongPress();
      },
      behavior: HitTestBehavior.opaque,
      child: Container(
        width: 56,
        height: 56,
        color: Colors.transparent,
        alignment: Alignment.center,
        child: AnimatedScale(
          scale: _isDown ? 0.90 : 1.0,
          duration: const Duration(milliseconds: 100),
          curve: Curves.easeOutCubic,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            curve: Curves.easeOutCubic,
            width: 30,
            height: 30,
            decoration: BoxDecoration(
              color: bgColor,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: borderColor,
                width: isScroll ? 1.2 : 1.0,
              ),
            ),
            alignment: Alignment.center,
            child: Icon(
              isScroll
                  ? Icons.pause_rounded
                  : Icons.keyboard_double_arrow_down_rounded,
              size: 16.5,
              color: iconColor,
            ),
          ),
        ),
      ),
    );
  }
}
