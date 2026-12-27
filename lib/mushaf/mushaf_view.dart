import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:qvp_flutter/qvp_flutter.dart';
import '../audio/quran_audio_service.dart';
import '../core/app_flavor.dart';
import '../core/app_state.dart';
import '../core/highlighting_controller.dart';
import '../core/mushaf_study_lens_service.dart';
import '../core/platform_utils.dart';
import '../core/quran_study_service.dart';
import '../maglis/maglis_controller.dart';
import '../ui/widgets/dialogs/ayah_detail_sheet.dart';
import '../ui/widgets/dialogs/quran_tafsir_chat_sheet.dart';
import '../ui/widgets/hafiz_kids_ui.dart';
import 'mushaf_kids_widgets.dart';
import 'mushaf_kitab_panel.dart';
import 'mushaf_overlays.dart';
import 'mushaf_provider.dart';
import 'mushaf_trace_overlay.dart';
import 'mushaf_trace_service.dart';

export 'mushaf_provider.dart';

/// Single-view Mushaf architecture matching Native Android (MainActivity.kt).
///
/// Instead of mounting multi-page PageViews and competing gesture recognizers,
/// this view hosts a single [QvpPageView] with native swipe fling detection
/// and instant zero-latency page transitions.
class MushafView extends StatefulWidget {
  final HighlightingController controller;
  final bool isRecording;
  final bool showBottomPageNumber;
  final VoidCallback? onOpenNavigatorTap;
  final VoidCallback? onOpenBookmarksTap;

  const MushafView({
    super.key,
    required this.controller,
    required this.isRecording,
    this.showBottomPageNumber = true,
    this.onOpenNavigatorTap,
    this.onOpenBookmarksTap,
  });

  static bool get isSyncingSurah => MushafProvider.instance.isSyncingSurah;
  static set isSyncingSurah(bool v) =>
      MushafProvider.instance.isSyncingSurah = v;

  static void preloadData() => MushafProvider.instance.preloadData();

  static (int surah, int ayah)? getFirstAyahOnPage(int pageNumber) =>
      MushafProvider.instance.getFirstAyahOnPage(pageNumber);

  static int? getDominantSurahOnPage(int pageNumber) =>
      MushafProvider.instance.getDominantSurahOnPage(pageNumber);

  static int? getPageForAyah(int surah, int ayah) =>
      MushafProvider.instance.getPageForAyah(surah, ayah);

  static bool isAyahOnPage({
    required int pageNumber,
    required int surah,
    required int ayah,
  }) =>
      MushafProvider.instance.isAyahOnPage(
        pageNumber: pageNumber,
        surah: surah,
        ayah: ayah,
      );

  static MushafWordRef? getLastWordOnPage(int pageNumber) =>
      MushafProvider.instance.getLastWordOnPage(pageNumber);

  static Future<void> ensureActiveAyahOnCurrentPage({
    required HighlightingController controller,
    int? pageNumber,
  }) =>
      MushafProvider.instance.ensureActiveAyahOnCurrentPage(
        controller: controller,
        pageNumber: pageNumber,
      );

  @override
  State<MushafView> createState() => _MushafViewState();
}

class _MushafViewState extends State<MushafView>
    with SingleTickerProviderStateMixin {
  int _currentPage = 1;
  QvpPage? _currentPageObject;
  QvpPage? _secondaryPageObject;
  bool _isLoading = true;
  bool _twoPageMode = false;
  final FocusNode _focusNode = FocusNode();
  (int surah, int ayah)? _navigationTargetAyah;
  Timer? _savePositionDebounce;
  Timer? _khatamDwellTimer;
  final GlobalKey<MushafTraceInteractiveHostState> _traceHostKey =
      GlobalKey<MushafTraceInteractiveHostState>();
  bool _isTraceZoomed = false;

  // Auto-advance state during live recitation
  int? _lastAdvancedSurah;
  bool _isAdvancingSurah = false;
  int? _lastProgressSurah;
  int? _lastProgressAyah;
  int? _lastProgressWord;
  int? _lastProgressRev;

  // Interactive PageController driving train-style horizontal page transitions
  late PageController _pageController;
  bool _isProgrammaticScroll = false;

  static const int _spreadCount = (QuranMetadata.maxPage + 1) ~/ 2;

  int _spreadRightPage(int page) {
    final clamped = QuranMetadata.clampPage(page);
    return clamped.isOdd ? clamped : clamped - 1;
  }

  int _spreadLeftPage(int page) =>
      (_spreadRightPage(page) + 1).clamp(1, QuranMetadata.maxPage);

  int _spreadIndexForPage(int page) => (_spreadRightPage(page) - 1) ~/ 2;

  bool _isPageVisible(int pageNum) {
    if (!_twoPageMode) return pageNum == _currentPage;
    return pageNum == _spreadRightPage(_currentPage) ||
        pageNum == _spreadLeftPage(_currentPage);
  }

  int? _findVisiblePageForAyah(int surah, int ayah) {
    final provider = MushafProvider.instance;
    if (!_twoPageMode) {
      return provider.isAyahOnPage(
        pageNumber: _currentPage,
        surah: surah,
        ayah: ayah,
      )
          ? _currentPage
          : null;
    }
    final rightP = _spreadRightPage(_currentPage);
    if (provider.isAyahOnPage(pageNumber: rightP, surah: surah, ayah: ayah)) {
      return rightP;
    }
    final leftP = _spreadLeftPage(_currentPage);
    if (leftP != rightP &&
        provider.isAyahOnPage(pageNumber: leftP, surah: surah, ayah: ayah)) {
      return leftP;
    }
    return null;
  }

  bool _isAyahOnVisiblePages(int surah, int ayah) =>
      _findVisiblePageForAyah(surah, ayah) != null;

  void _onScrollEnd() {
    MushafProvider.instance.isPageScrolling.value = false;
    _settleOnPage(_currentPage);
  }

  // Audio spinner animation & fine-grained layer repaint triggers
  late final AnimationController _spinnerController;
  late final AnimationController _spotlightController;
  final ValueNotifier<int> _underlayRepaintTrigger = ValueNotifier<int>(0);
  final ValueNotifier<int> _staticRepaintTrigger = ValueNotifier<int>(0);
  final ValueNotifier<int> _overlayRepaintTrigger = ValueNotifier<int>(0);
  late final Listenable _underlayRepaintListenable;
  late final Listenable _overlayRepaintListenable;
  final ValueNotifier<List<int>> _yellowWordsNotifier =
      ValueNotifier<List<int>>(const []);
  final ValueNotifier<List<int>> _secondaryYellowWordsNotifier =
      ValueNotifier<List<int>>(const []);

  ({
    bool onPage,
    int surah,
    int? ayah,
    int? lead,
    int rev,
    bool recording,
  })? _lastUnderlayState;
  ({bool buffering, bool playing, int? surah, int? ayah})?
      _lastAudioOverlayState;

  List<int> _lastHiddenWords = const [];
  List<int> _lastSecondaryHiddenWords = const [];
  bool _hasMasks = false;
  bool _hasSecondaryMasks = false;
  int _spinnerPageNum = 0;

  // Keyboard navigation: Left = Next page (+1 in RTL), Right = Prev page (-1 in RTL)
  KeyEventResult _controlRLByKeyboard(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;

    if (event.logicalKey == LogicalKeyboardKey.arrowLeft) {
      _nextPage();
      return KeyEventResult.handled;
    } else if (event.logicalKey == LogicalKeyboardKey.arrowRight) {
      _prevPage();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  int _lastWheelMs = 0;

  void _onPointerSignal(PointerSignalEvent event) {
    if (event is PointerScrollEvent) {
      final now = DateTime.now().millisecondsSinceEpoch;
      if (now - _lastWheelMs < 240) return;

      final double delta =
          event.scrollDelta.dy.abs() > event.scrollDelta.dx.abs()
              ? event.scrollDelta.dy
              : -event.scrollDelta.dx;

      if (delta.abs() > 12.0) {
        _lastWheelMs = now;
        if (delta > 0) {
          _nextPage();
        } else {
          _prevPage();
        }
      }
    }
  }

  @override
  void initState() {
    super.initState();
    final provider = MushafProvider.instance;
    _currentPage = _findInitialPage();
    _pageController = PageController(initialPage: _currentPage - 1);
    _isLoading = !provider.isReady;

    _spinnerController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1000),
    );
    _spotlightController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 5200),
      value: 1.0,
    );

    final app = AppState.instance;
    // NOTE: _spinnerController is deliberately NOT in these merges. Each layer
    // has its own dedicated RepaintBoundary driven only by the state it paints:
    // underlay (highlights), static ink (base glyphs, headers, neutral rings),
    // and dynamic overlay (active audio rings, tooltips).
    _underlayRepaintListenable = Listenable.merge([
      _underlayRepaintTrigger,
      _spotlightController,
      app.mushafSpotlightAyahNotifier,
      app.modeNotifier,
      app.blurModeNotifier,
    ]);
    _overlayRepaintListenable = Listenable.merge([
      _underlayRepaintTrigger,
      _overlayRepaintTrigger,
      app.hasClickedTajweedNotifier,
      _yellowWordsNotifier,
      _secondaryYellowWordsNotifier,
    ]);

    widget.controller.addListener(_onControllerProgress);
    widget.controller.activeAyah.addListener(_onActiveAyahChanged);
    app.mushafSpotlightAyahNotifier.addListener(_onSpotlightAyahTriggered);
    app.currentMushafPage.addListener(_onExternalPageChanged);
    app.themeNotifier.addListener(_onVisualSettingsChanged);
    app.tahfizKidsModeNotifier.addListener(_onVisualSettingsChanged);
    app.blurModeNotifier.addListener(_onVisualSettingsChanged);
    app.modeNotifier.addListener(_onVisualSettingsChanged);
    app.deviceLayoutNotifier.addListener(_onLayoutPreferencesChanged);
    app.mushafPageLayoutNotifier.addListener(_onLayoutPreferencesChanged);
    app.mushafTraceModeNotifier.addListener(_onTraceModeChanged);
    MushafTraceService.instance.addListener(_onTraceSettingsChanged);
    QuranStudyService.instance.bookmarksRevision
        .addListener(_onBookmarksChanged);
    final lens = MushafStudyLensService.instance;
    lens.showColorBlocksNotifier.addListener(_onStudyLensChanged);
    lens.showTajwidColorsNotifier.addListener(_onStudyLensChanged);
    lens.penModeEnabledNotifier.addListener(_onStudyLensChanged);
    lens.concealedBlocksRevision.addListener(_onStudyLensChanged);
    lens.activeLensWordNotifier.addListener(_onStudyLensChanged);
    lens.kitabPanelOpenNotifier.addListener(_onStudyKitabPanelChanged);
    MaglisController.instance.sessionListenable
        .addListener(_onMaglisSessionChanged);
    AppModalRouteObserver.instance.activeModalsNotifier
        .addListener(_onModalStateChanged);

    MaglisController.instance.onSyncMushafUI = (page, surah, ayah) {
      if (!mounted) return;
      _navigationTargetAyah = (surah, ayah);
      if (QuranMetadata.isValidPage(page)) {
        if (page != _currentPage) {
          _goToPage(page);
        } else {
          _syncPageSelection(page);
        }
      }
    };

    if (provider.isReady) {
      _isLoading = false;
      _loadCurrentPage(_currentPage, notify: false);
    } else {
      _initMushafData();
    }

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        AppState.instance.currentMushafPage.value = _currentPage;
        MushafProvider.instance.preloadAdjacentPages(
          _currentPage,
          MushafProvider.instance.lastViewportSize,
        );
        if (!AppState.instance.hasClickedMushafAudioAyah) {
          AppState.instance.showMushafAudioBanner();
        }
      }
    });
  }

  void _onBookmarksChanged() {
    if (!mounted) return;
    _staticRepaintTrigger.value++;
  }

  void _onStudyLensChanged() {
    if (!mounted) return;
    _syncVisuals();
    _staticRepaintTrigger.value++;
    _overlayRepaintTrigger.value++;
  }

  void _onStudyKitabPanelChanged() {
    if (!mounted) return;
    setState(() {});
  }

  void _onTraceModeChanged() {
    if (!mounted) return;
    if (AppState.instance.isMushafTraceMode) {
      unawaited(
        MushafTraceService.instance.ensurePageLoaded(
          _currentPage,
          qvpPage: _currentPageObject,
        ),
      );
    } else {
      MushafTraceService.instance.setLoupeActive(false);
    }
    _staticRepaintTrigger.value++;
    _underlayRepaintTrigger.value++;
    _overlayRepaintTrigger.value++;
    setState(() {});
  }

  void _onTraceSettingsChanged() {
    if (!mounted || !AppState.instance.isMushafTraceMode) return;
    _staticRepaintTrigger.value++;
    _underlayRepaintTrigger.value++;
    setState(() {});
  }

  void _onSpotlightAyahTriggered() {
    if (!mounted) return;
    final spot = AppState.instance.mushafSpotlightAyahNotifier.value;
    if (spot != null) {
      _spotlightController.forward(from: 0.0);
    } else {
      _spotlightController.value = 1.0;
    }
    _underlayRepaintTrigger.value++;
  }

  @override
  void didUpdateWidget(MushafView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onControllerProgress);
      oldWidget.controller.activeAyah.removeListener(_onActiveAyahChanged);
      widget.controller.addListener(_onControllerProgress);
      widget.controller.activeAyah.addListener(_onActiveAyahChanged);
      _syncVisuals();
      _notifyUnderlayIfRelevant();
      _syncAudioOverlayState();
    }
    if (!oldWidget.isRecording && widget.isRecording) {
      final active = widget.controller.activeAyah.value;
      final int targetSurah = widget.controller.recitationCoordinate.$1;
      if (active == null || !_isAyahOnVisiblePages(targetSurah, active)) {
        MushafView.ensureActiveAyahOnCurrentPage(
          controller: widget.controller,
          pageNumber: _currentPage,
        ).then((_) {
          if (mounted) {
            _syncVisuals();
          }
        });
      } else {
        _syncVisuals();
      }
      _notifyUnderlayIfRelevant();
    } else if (oldWidget.isRecording && !widget.isRecording) {
      _lastAdvancedSurah = null;
      _syncVisuals();
      _notifyUnderlayIfRelevant();
    } else if (!oldWidget.isRecording && widget.isRecording) {
      _notifyUnderlayIfRelevant();
    }
  }

  void _onModalStateChanged() {
    if (!mounted) return;
    if (!AppModalRouteObserver.instance.isModalOpen) {
      final ctrl = widget.controller;
      final (int activeSurah, int? activeAyah) = ctrl.recitationCoordinate;
      if (ctrl.isCoordinateSettled &&
          (activeSurah != _lastHandledSurah || activeAyah != _lastHandledAyah)) {
        _onActiveAyahChanged();
      }
      if (_needsSyncAfterModal) {
        _needsSyncAfterModal = false;
        _syncVisuals();
        _notifyUnderlayIfRelevant();
        _syncAudioOverlayState();
      }
    }
  }

  int _findInitialPage() {
    final coord = widget.controller.recitationCoordinate;
    return MushafProvider.instance.resolveInitialPage(
      surah: coord.$1,
      ayah: coord.$2,
    );
  }

  Future<void> _initMushafData() async {
    await MushafProvider.instance.loadData();
    if (mounted) {
      final initialPage = _findInitialPage();
      _currentPage = initialPage;
      AppState.instance.currentMushafPage.value = _currentPage;
      await _loadCurrentPage(_currentPage);
      final targetIdx = _twoPageMode
          ? _spreadIndexForPage(_currentPage)
          : (_currentPage - 1);
      if (_pageController.hasClients) {
        _pageController.jumpToPage(targetIdx);
      } else {
        _pageController.dispose();
        _pageController = PageController(initialPage: targetIdx);
      }
      setState(() => _isLoading = false);
    }
  }

  void _debouncedSavePosition(int pageNum, [int? surah, int? ayah]) {
    _savePositionDebounce?.cancel();
    _savePositionDebounce = Timer(const Duration(milliseconds: 400), () {
      if (!mounted || pageNum != _currentPage) return;
      AppState.instance.saveMushafPage(pageNum);
      if (surah != null && ayah != null) {
        AppState.instance.saveLastPosition(surah, ayah);
      }
    });

    _khatamDwellTimer?.cancel();
    _khatamDwellTimer = Timer(const Duration(seconds: 6), () {
      if (!mounted || pageNum != _currentPage) return;
      if (!MaglisController.instance.isRemoteReciting) {
        unawaited(QuranStudyService.instance.markPageRead(pageNum));
      }
    });
  }

  @override
  void dispose() {
    _clearPageVisuals(_currentPageObject, isSecondary: false);
    _clearPageVisuals(_secondaryPageObject, isSecondary: true);
    _spinnerController.dispose();
    _spotlightController.dispose();
    _spinnerMark.dispose();
    _qvpViewCtrl.dispose();
    _secondaryViewCtrl.dispose();
    _pageController.dispose();
    _underlayRepaintTrigger.dispose();
    _staticRepaintTrigger.dispose();
    _overlayRepaintTrigger.dispose();
    _yellowWordsNotifier.dispose();
    _secondaryYellowWordsNotifier.dispose();
    QuranStudyService.instance.bookmarksRevision
        .removeListener(_onBookmarksChanged);
    final lens = MushafStudyLensService.instance;
    lens.showColorBlocksNotifier.removeListener(_onStudyLensChanged);
    lens.showTajwidColorsNotifier.removeListener(_onStudyLensChanged);
    lens.penModeEnabledNotifier.removeListener(_onStudyLensChanged);
    lens.concealedBlocksRevision.removeListener(_onStudyLensChanged);
    lens.activeLensWordNotifier.removeListener(_onStudyLensChanged);
    lens.kitabPanelOpenNotifier.removeListener(_onStudyKitabPanelChanged);
    AppState.instance.mushafTraceModeNotifier
        .removeListener(_onTraceModeChanged);
    MushafTraceService.instance.removeListener(_onTraceSettingsChanged);
    _khatamDwellTimer?.cancel();
    AppModalRouteObserver.instance.activeModalsNotifier
        .removeListener(_onModalStateChanged);
    MaglisController.instance.sessionListenable
        .removeListener(_onMaglisSessionChanged);
    MaglisController.instance.onSyncMushafUI = null;
    _savePositionDebounce?.cancel();
    widget.controller.removeListener(_onControllerProgress);
    widget.controller.activeAyah.removeListener(_onActiveAyahChanged);
    final app = AppState.instance;
    app.mushafSpotlightAyahNotifier.removeListener(_onSpotlightAyahTriggered);
    app.currentMushafPage.removeListener(_onExternalPageChanged);
    app.themeNotifier.removeListener(_onVisualSettingsChanged);
    app.tahfizKidsModeNotifier.removeListener(_onVisualSettingsChanged);
    app.blurModeNotifier.removeListener(_onVisualSettingsChanged);
    app.modeNotifier.removeListener(_onVisualSettingsChanged);
    app.deviceLayoutNotifier.removeListener(_onLayoutPreferencesChanged);
    app.mushafPageLayoutNotifier.removeListener(_onLayoutPreferencesChanged);
    _focusNode.dispose();
    super.dispose();
  }

  void _onLayoutPreferencesChanged() {
    if (mounted) setState(() {});
  }

  bool _lastMaglisInSession = false;

  void _onMaglisSessionChanged() {
    final inSession = MaglisController.instance.inSession;
    if (_lastMaglisInSession != inSession) {
      _lastMaglisInSession = inSession;
      _requestSyncVisuals();
      if (mounted) setState(() {});
    }
  }

  Future<void> _advanceToNextSurah(int currentSurah) async {
    if (_isAdvancingSurah || !mounted || !widget.isRecording) return;
    final int nextSurah = currentSurah + 1;
    if (!QuranMetadata.isValidSurah(nextSurah)) return;

    _isAdvancingSurah = true;
    _lastAdvancedSurah = currentSurah;

    try {
      // Same base page-sync rule as every other coordinate move.
      _syncPageFollow(nextSurah, 1);

      await widget.controller.advanceToNextSurah(
        nextSurah: nextSurah,
        isRecording: widget.isRecording,
      );
      _requestSyncVisuals();
    } catch (e) {
      debugPrint('Error advancing to next surah: $e');
    } finally {
      await Future.delayed(const Duration(milliseconds: 300));
      _isAdvancingSurah = false;
    }
  }

  void _onControllerProgress() {
    final provider = MushafProvider.instance;
    final isCoveredOrTransitioning = AppModalRouteObserver.instance.isModalOpen;
    if (!mounted ||
        isCoveredOrTransitioning ||
        _isAdvancingSurah ||
        !provider.isReady) {
      return;
    }

    // NOTE: Page-turn sync is unified in _onActiveAyahChanged (_syncPageFollow).
    // Audio playback writes the same coordinate into the controller (activeAyah +
    // targetSurah — applyAudioProgress mirrors it), so it is followed by that one
    // rule like every other source. There is no audio-specific page branch here.

    final ctrl = widget.controller;
    final (int activeSurah, int? activeAyah) = ctrl.recitationCoordinate;

    // Follow settled coordinate if it changed (e.g. after surah retarget or manual selection)
    if (ctrl.isCoordinateSettled &&
        (activeSurah != _lastHandledSurah || activeAyah != _lastHandledAyah)) {
      _onActiveAyahChanged();
      return;
    }

    // One lead-word resolver for every source: audio cursor, peer's word, or
    // first unread while recording — decided by source priority inside it.
    final int? activeWord = ctrl.getLeadWordIndex(
      surah: activeSurah,
      ayah: activeAyah ?? 0,
      totalWords: 999,
      isRecording: widget.isRecording,
    );
    final int rev = ctrl.globalRevision.value;

    if (activeSurah == _lastProgressSurah &&
        activeAyah == _lastProgressAyah &&
        activeWord == _lastProgressWord &&
        rev == _lastProgressRev) {
      return;
    }
    _lastProgressSurah = activeSurah;
    _lastProgressAyah = activeAyah;
    _lastProgressWord = activeWord;
    _lastProgressRev = rev;

    // Visual synchronization (Unhide recited words live AND update yellow words for Tajweed tooltips)
    _syncVisuals();
    _notifyUnderlayIfRelevant(
      surah: activeSurah,
      ayah: activeAyah,
      lead: activeWord,
      rev: rev,
    );

    // Spinner start/stop and active audio overlay badge depend on audio state
    // transitions that don't always move the coordinate (buffering -> playing on same ayah).
    _checkSpinnerAnimation();
    _syncAudioOverlayState();

    if (!widget.isRecording) return;

    // 1. Hands-free recitation flow across Surahs (only when reciting the final ayah of the surah)
    final bool isOnLastAyahOfSurah = activeAyah != null &&
        QuranMetadata.isLastAyahInSurah(activeSurah, activeAyah);
    final bool isLastAyahOfSurahCompleted = isOnLastAyahOfSurah &&
        (ctrl.completedAyahsFor(activeSurah).contains(activeAyah) ||
            ctrl.isSurahFinished(activeSurah));

    if (isOnLastAyahOfSurah && isLastAyahOfSurahCompleted) {
      if (activeSurah < QuranMetadata.maxSurah &&
          _lastAdvancedSurah != activeSurah) {
        _advanceToNextSurah(activeSurah);
        return;
      }
    } else {
      if (_lastAdvancedSurah == activeSurah) {
        _lastAdvancedSurah = null;
      }
    }
  }

  void _onExternalPageChanged() {
    if (!mounted) return;
    final targetPage = AppState.instance.currentMushafPage.value;
    if (targetPage > 0 &&
        targetPage != _currentPage &&
        QuranMetadata.isValidPage(targetPage)) {
      _goToPage(targetPage);
    }
  }

  int? _lastHandledAyah;
  int? _lastHandledSurah;

  void _onActiveAyahChanged() {
    if (!mounted) return;

    // Do NOT process or record coordinate changes while the controller is retargeting.
    // Transient writes (null wipe, engine reset to 1) are merge noise.
    if (!widget.controller.isCoordinateSettled) {
      return;
    }

    final (int activeSurah, int? activeAyah) =
        widget.controller.recitationCoordinate;

    // Guard: skip all work if coord hasn't changed.
    // This prevents redundant FFI calls and word loops on every ASR phoneme tick.
    if (_lastHandledAyah == activeAyah && _lastHandledSurah == activeSurah) {
      return;
    }

    _lastHandledAyah = activeAyah;
    _lastHandledSurah = activeSurah;

    // Check spinner and overlay badge only when ayah coord actually changes (not every word tick).
    _checkSpinnerAnimation();
    _syncAudioOverlayState();

    // The one page-sync rule for every recitation source. Local ASR, audio
    // playback and Maglis packets all write the same coordinate into the
    // controller (activeAyah + targetSurah), so whenever that coordinate
    // changes, the mushaf follows it — through ayahs, pages and surahs — with
    // no per-source branch. A manual page turn never rewrites the coordinate:
    // the newest event wins, each event only applies once, as it is received.
    _syncPageFollow(activeSurah, activeAyah);

    _requestSyncVisuals();
    _notifyUnderlayIfRelevant();
  }

  /// Follows the controller's current coordinate to its page. This is the only
  /// place a source (audio playback, local ASR recitation, Maglis packets)
  /// moves the mushaf by itself: they all write (surah, ayah) into the
  /// controller, so the rule is source-agnostic.
  void _syncPageFollow(int surah, int? ayah) {
    // One base rule for every source: never chase the coordinate while the
    // controller is mid-merge — a surah retarget emits transient writes
    // (null wipe, engine reset to ayah 1) through the shared coordinate.
    // The merge's final write re-broadcasts the settled coordinate, which
    // re-triggers this method with the truth.
    if (!widget.controller.isCoordinateSettled) return;
    final provider = MushafProvider.instance;
    if (surah == 0 || ayah == null || !provider.isReady) return;
    final visiblePage = _findVisiblePageForAyah(surah, ayah);
    if (visiblePage != null) {
      if (visiblePage != _currentPage) {
        _currentPage = visiblePage;
        if (AppState.instance.currentMushafPage.value != visiblePage) {
          AppState.instance.currentMushafPage.value = visiblePage;
        }
        _debouncedSavePosition(visiblePage);
      }
      return;
    }
    final targetPage = provider.getPageForAyah(surah, ayah);
    if (targetPage == null || targetPage == _currentPage) return;
    _navigationTargetAyah = (surah, ayah);
    _goToPage(targetPage);
  }

  void _checkSpinnerAnimation() {
    final isBuffering = widget.controller.isAudioBuffering;
    final surah = widget.controller.audioSurah;
    final ayah = widget.controller.audioAyah;

    QvpPage? spinnerTargetObj;
    int spinnerPageNum = 0;

    if (isBuffering && surah != null && ayah != null) {
      final int primaryNum =
          _twoPageMode ? _spreadRightPage(_currentPage) : _currentPage;
      final primary = _currentPageObject;
      if (primary != null &&
          !primary.isDisposed &&
          MushafProvider.instance.isAyahOnPage(
            pageNumber: primaryNum,
            surah: surah,
            ayah: ayah,
          )) {
        spinnerTargetObj = primary;
        spinnerPageNum = primaryNum;
      } else if (_twoPageMode) {
        final int secNum = _spreadLeftPage(_currentPage);
        final sec = _secondaryPageObject;
        if (sec != null &&
            !sec.isDisposed &&
            MushafProvider.instance.isAyahOnPage(
              pageNumber: secNum,
              surah: surah,
              ayah: ayah,
            )) {
          spinnerTargetObj = sec;
          spinnerPageNum = secNum;
        }
      }
    }

    if (spinnerTargetObj != null) {
      _spinnerPageNum = spinnerPageNum;
      if (!_spinnerController.isAnimating) {
        _spinnerController.repeat();
      }
      _updateSpinnerMark(spinnerTargetObj, surah!, ayah!);
    } else {
      _spinnerPageNum = 0;
      if (_spinnerController.isAnimating) {
        _spinnerController.stop();
      }
      _spinnerMark.value = null;
      _spinnerMarkKey = null;
    }
  }

  void _notifyUnderlayIfRelevant({
    int? surah,
    int? ayah,
    int? lead,
    int? rev,
  }) {
    final ctrl = widget.controller;
    final int s;
    final int? a;
    if (surah != null) {
      s = surah;
      a = ayah;
    } else {
      (s, a) = ctrl.recitationCoordinate;
    }
    final provider = MushafProvider.instance;
    final bool coordOnPage = s != 0 &&
        a != null &&
        provider.isReady &&
        _isAyahOnVisiblePages(s, a);
    final int resolvedRev = rev ?? ctrl.globalRevision.value;
    final int? resolvedLead = coordOnPage
        ? (lead ??
            ctrl.getLeadWordIndex(
              surah: s,
              ayah: a,
              totalWords: 999,
              isRecording: widget.isRecording,
            ))
        : null;
    final nextState = (
      onPage: coordOnPage,
      surah: coordOnPage ? s : 0,
      ayah: coordOnPage ? a : null,
      lead: resolvedLead,
      rev: resolvedRev,
      recording: widget.isRecording,
    );
    final bool revChanged = resolvedRev != _lastUnderlayState?.rev;
    final bool wasOnPage = _lastUnderlayState?.onPage ?? false;
    if (_lastUnderlayState != nextState &&
        (coordOnPage || wasOnPage || revChanged)) {
      _lastUnderlayState = nextState;
      _underlayRepaintTrigger.value++;
    } else if (!coordOnPage && !wasOnPage && !revChanged) {
      _lastUnderlayState = nextState;
    }
  }

  void _syncAudioOverlayState() {
    final ctrl = widget.controller;
    final s = ctrl.audioSurah;
    final a = ctrl.audioAyah;
    final provider = MushafProvider.instance;
    final bool onThisPage = s != null &&
        a != null &&
        provider.isReady &&
        _isAyahOnVisiblePages(s, a);
    final nextState = (
      buffering: onThisPage && ctrl.isAudioBuffering,
      playing: onThisPage && ctrl.isAudioPlaying,
      surah: onThisPage ? s : null,
      ayah: onThisPage ? a : null,
    );
    if (_lastAudioOverlayState != nextState) {
      _lastAudioOverlayState = nextState;
      _overlayRepaintTrigger.value++;
    }
  }

  // Isolated buffering-spinner layer state: cached mark geometry plus the
  // key it was computed for, so word ticks during buffering hit an O(1)
  // identity guard instead of an FFI mark scan.
  //
  // The mark is a ValueNotifier, not a plain field: the presence/absence of
  // the arc layer must be reactive. A plain field clear happens with no
  // rebuild attached, so the arc widget would stay in the tree — frozen on
  // screen forever after buffering ends. The builder below reads the
  // geometry once per mark change; per-frame rotation stays on
  // _spinnerController.
  final ValueNotifier<({Offset center, double radius})?> _spinnerMark =
      ValueNotifier(null);
  ({int surah, int ayah, QvpPage page})? _spinnerMarkKey;

  /// Shared view controller for the single-page Qvp view. The page view's fit
  /// writes `view px = offsetX + scale · layout px` into it (page_view.dart's
  /// fit path); the buffering-spinner painter reads the same values at paint
  /// time, so the arc lands exactly on the ayah mark instead of in raw layout
  /// space — the fit transform is part of the page's geometry, not optional.
  final QvpViewController _qvpViewCtrl = QvpViewController();
  final QvpViewController _secondaryViewCtrl = QvpViewController();

  /// Caches the buffering ayah mark's geometry for the spinner layer: zero
  /// FFI and zero allocation per animation tick. The FFI mark scan runs only
  /// when the buffering ayah or page actually changes.
  void _updateSpinnerMark(QvpPage page, int surah, int ayah) {
    final key = (surah: surah, ayah: ayah, page: page);
    if (_spinnerMarkKey == key && _spinnerMark.value != null) return;
    _spinnerMarkKey = key;
    _spinnerMark.value = null;
    for (final m in page.ayahMarksView()) {
      if (widget.controller.isAyahAudioBuffering(m.surah, m.ayah)) {
        _spinnerMark.value = (center: Offset(m.cx, m.cy), radius: m.r * 0.80);
        return;
      }
    }
  }

  void _syncPageSelection(int pageNum) {
    final provider = MushafProvider.instance;
    if (_navigationTargetAyah != null) {
      final target = _navigationTargetAyah!;
      if (provider.isAyahOnPage(
        pageNumber: pageNum,
        surah: target.$1,
        ayah: target.$2,
      )) {
        _navigationTargetAyah = null;
        if (!widget.controller.isAudioActive) {
          if (widget.controller.activeAyah.value != target.$2 ||
              widget.controller.targetSurah != target.$1) {
            widget.controller.setManualAyah(target.$1, target.$2);
          }
        }
        return;
      }
    }

    // Manual page turn: the page never rewrites the recitation coordinate —
    // the coordinate belongs to the session (selection, ASR anchor, audio,
    // Maglis), the page is only the viewport. Swiping away leaves the anchor
    // in place: the active-ayah band and lead word stay bound to it, and the
    // moment the live source's next word lands, the newest event wins and
    // the view follows it. Clearing here used to orphan the anchor — after
    // swiping back, no coordinate existed to paint, and the highlight only
    // reappeared once the reciter's first word re-created it.

    // Preserve any existing selected ayah and save the page position.
    _debouncedSavePosition(pageNum);
  }

  void _stepPage(int dir) {
    if (_twoPageMode) {
      final int currentRight = _spreadRightPage(_currentPage);
      final int target = QuranMetadata.clampPage(currentRight + (dir * 2));
      if (target == currentRight) return;
      _savePositionDebounce?.cancel();
      _navigationTargetAyah = null;
      _goToPage(target);
      return;
    }
    final target = QuranMetadata.clampPage(_currentPage + dir);
    if (target == _currentPage) return;
    _savePositionDebounce?.cancel();
    _navigationTargetAyah = null;
    _goToPage(target);
  }

  void _nextPage() {
    _navigationTargetAyah = null;
    _stepPage(1);
  }

  void _prevPage() {
    _navigationTargetAyah = null;
    _stepPage(-1);
  }

  void _goToPage(int page, {bool animated = true}) {
    _savePositionDebounce?.cancel();
    final clamped = QuranMetadata.clampPage(page);
    if (clamped == _currentPage &&
        _currentPageObject != null &&
        (!_twoPageMode || _secondaryPageObject != null)) {
      return;
    }

    _currentPage = clamped;
    if (AppState.instance.currentMushafPage.value != clamped) {
      AppState.instance.currentMushafPage.value = clamped;
    }
    MushafProvider.instance.preloadAdjacentPages(
      clamped,
      MushafProvider.instance.lastViewportSize,
    );

    if (_pageController.hasClients) {
      final targetIndex =
          _twoPageMode ? _spreadIndexForPage(clamped) : (clamped - 1);
      final currentIndex =
          _pageController.page?.round() ?? _pageController.initialPage;
      if (currentIndex != targetIndex) {
        _isProgrammaticScroll = true;
        final distance = (currentIndex - targetIndex).abs();
        if (animated && distance <= 2) {
          _pageController
              .animateToPage(
                targetIndex,
                duration: const Duration(milliseconds: 280),
                curve: Curves.easeOutCubic,
              )
              .whenComplete(() {
                if (mounted) {
                  _isProgrammaticScroll = false;
                  _settleOnPage(clamped);
                }
              });
          return;
        } else {
          _pageController.jumpToPage(targetIndex);
          _isProgrammaticScroll = false;
          _settleOnPage(clamped);
          return;
        }
      }
    }
    _settleOnPage(clamped);
  }

  void _onPageChangedFromScroll(int index) {
    if (_isProgrammaticScroll) return;
    final targetPage = _twoPageMode ? (index * 2 + 1) : (index + 1);
    if (targetPage == _currentPage) return;
    _currentPage = targetPage;
    if (AppState.instance.currentMushafPage.value != targetPage) {
      AppState.instance.currentMushafPage.value = targetPage;
    }
    MushafProvider.instance.preloadAdjacentPages(
      targetPage,
      MushafProvider.instance.lastViewportSize,
    );
  }

  void _settleOnPage(int pageNumber) {
    if (!mounted) return;
    _syncPageSelection(pageNumber);
    _loadCurrentPage(pageNumber);
    _debouncedSavePosition(pageNumber);
  }

  Future<void> _loadCurrentPage(
    int pageNumber, {
    QvpPage? oldPage,
    bool notify = true,
  }) async {
    final int primaryNum = _twoPageMode ? _spreadRightPage(pageNumber) : pageNumber;
    final int? secondaryNum = _twoPageMode ? _spreadLeftPage(pageNumber) : null;

    final bool primaryCached =
        MushafProvider.instance.getCachedPage(primaryNum) != null;
    var primary = MushafProvider.instance.getCachedPage(primaryNum);
    if (primary == null || primary.isDisposed) {
      primary = await MushafProvider.instance.getPage(primaryNum);
      if (!mounted || !_isPageVisible(primaryNum)) return;
    }

    QvpPage? secondary;
    bool secondaryCached = true;
    if (secondaryNum != null && secondaryNum != primaryNum) {
      secondaryCached =
          MushafProvider.instance.getCachedPage(secondaryNum) != null;
      secondary = MushafProvider.instance.getCachedPage(secondaryNum);
      if (secondary == null || secondary.isDisposed) {
        secondary = await MushafProvider.instance.getPage(secondaryNum);
        if (!mounted || !_isPageVisible(secondaryNum)) return;
      }
    }

    _clearPageVisuals(oldPage ?? _currentPageObject, isSecondary: false);
    _clearPageVisuals(_secondaryPageObject, isSecondary: true);
    _currentPageObject = primary;
    _secondaryPageObject = secondary;
    _lastUnderlayState = null;
    _lastAudioOverlayState = null;
    _checkSpinnerAnimation();
    _syncVisuals();
    _notifyUnderlayIfRelevant();
    _syncAudioOverlayState();
    if (AppState.instance.isMushafTraceMode && primary != null) {
      unawaited(
        MushafTraceService.instance.ensurePageLoaded(
          primaryNum,
          qvpPage: primary,
        ),
      );
    }

    if (notify && mounted && (!primaryCached || !secondaryCached)) {
      setState(() {});
    }
  }

  void _clearPageVisuals(QvpPage? page, {required bool isSecondary}) {
    if (isSecondary) {
      if (page != null && !page.isDisposed && _hasSecondaryMasks) {
        page.unmask();
      }
      _hasSecondaryMasks = false;
      _lastSecondaryHiddenWords = const [];
      if (_secondaryYellowWordsNotifier.value.isNotEmpty) {
        _secondaryYellowWordsNotifier.value = const [];
      }
      return;
    }
    if (page != null && !page.isDisposed && _hasMasks) {
      page.unmask();
    }
    _hasMasks = false;
    _lastHiddenWords = const [];
    _spinnerMark.value = null;
    _spinnerMarkKey = null;
    _spinnerPageNum = 0;
    if (_yellowWordsNotifier.value.isNotEmpty) {
      _yellowWordsNotifier.value = const [];
    }
  }

  // Visual synchronization & recitation highlights
  bool _needsSyncAfterModal = false;

  void _requestSyncVisuals() {
    if (!mounted) return;
    if (AppModalRouteObserver.instance.isModalOpen) {
      _needsSyncAfterModal = true;
      return;
    }
    _syncVisuals();
  }

  void _onVisualSettingsChanged() {
    _syncVisuals();
    _staticRepaintTrigger.value++;
    _underlayRepaintTrigger.value++;
    _overlayRepaintTrigger.value++;
    if (mounted) {
      setState(() {});
      MushafProvider.instance.preloadAdjacentPages(_currentPage);
    }
  }

  void _syncVisuals() {
    _syncVisualsForPage(_currentPageObject, isSecondary: false);
    if (_twoPageMode) {
      _syncVisualsForPage(_secondaryPageObject, isSecondary: true);
    }
  }

  void _syncVisualsForPage(QvpPage? page, {required bool isSecondary}) {
    if (page == null || page.isDisposed || !mounted) return;

    final app = AppState.instance;
    final ctrl = widget.controller;
    final bool isSessionActive =
        widget.isRecording || MaglisController.instance.inSession;
    final bool isBlurEffective =
        app.isBlurEffective(isRecording: isSessionActive);
    final bool needsTajweedTooltip =
        !app.hasClickedTajweedWord && app.currentMode == AppMode.tajweed;

    final bool currentlyMasked = isSecondary ? _hasSecondaryMasks : _hasMasks;
    final yellowNotifier =
        isSecondary ? _secondaryYellowWordsNotifier : _yellowWordsNotifier;
    final lastHidden =
        isSecondary ? _lastSecondaryHiddenWords : _lastHiddenWords;
    final List<int> concealedBlockWords =
        MushafStudyLensService.instance.concealedWordIndicesForPage(page);

    if (!isBlurEffective &&
        !needsTajweedTooltip &&
        !currentlyMasked &&
        concealedBlockWords.isEmpty &&
        yellowNotifier.value.isEmpty) {
      return;
    }

    final int wordCount = page.words.length;
    final List<int> yellowWords = [];
    final Set<int> hiddenWordSet = {...concealedBlockWords};
    final Set<int> seenAyahsWithYellow = {};

    for (int i = 0; i < wordCount; i++) {
      final w = page.words[i];
      final int state =
          ctrl.getWordStatus(w.ayah, w.word - 1, surah: w.surah) ?? 0;

      if (needsTajweedTooltip && state == 2) {
        final ayahKey = QuranCoordinate.packAyahKey(w.surah, w.ayah);
        if (seenAyahsWithYellow.add(ayahKey)) {
          yellowWords.add(i);
        }
      } else if (isBlurEffective && state == 0) {
        hiddenWordSet.add(i);
      }
    }
    final List<int> hiddenWords = hiddenWordSet.toList(growable: false)..sort();

    // Hifz Concealing masks (Native vector invisible ink)
    if (hiddenWords.isNotEmpty) {
      if (!listEquals(lastHidden, hiddenWords) || !currentlyMasked) {
        page.mask(T.words(hiddenWords), 'hide');
        if (isSecondary) {
          _hasSecondaryMasks = true;
          _lastSecondaryHiddenWords = List<int>.from(hiddenWords);
        } else {
          _hasMasks = true;
          _lastHiddenWords = List<int>.from(hiddenWords);
        }
      }
    } else if (currentlyMasked || lastHidden.isNotEmpty) {
      page.unmask();
      if (isSecondary) {
        _hasSecondaryMasks = false;
        _lastSecondaryHiddenWords = const [];
      } else {
        _hasMasks = false;
        _lastHiddenWords = const [];
      }
    }

    // Notify Tajweed tooltips
    if (!listEquals(yellowNotifier.value, yellowWords)) {
      yellowNotifier.value = yellowWords;
    }
  }

  void _onWordTap(BuildContext context, QvpPage page, int wordIndex) {
    if (wordIndex < 0 || wordIndex >= page.words.length) return;
    int effectiveIndex = wordIndex;
    var w = page.words[effectiveIndex];
    var surah = w.surah;
    var ayah = w.ayah;
    var wordIndex0 = w.word - 1;

    bool isWordYellow(int a, int w0, int s) =>
        widget.controller.isWordYellow(a, w0, surah: s);

    // Proximity snap: if tapped adjacent to a yellow word on the same line, snap to it.
    if (!isWordYellow(ayah, wordIndex0, surah)) {
      if (effectiveIndex > 0 &&
          page.words[effectiveIndex - 1].line == w.line &&
          isWordYellow(
            page.words[effectiveIndex - 1].ayah,
            page.words[effectiveIndex - 1].word - 1,
            page.words[effectiveIndex - 1].surah,
          )) {
        effectiveIndex = effectiveIndex - 1;
        w = page.words[effectiveIndex];
        surah = w.surah;
        ayah = w.ayah;
        wordIndex0 = w.word - 1;
      } else if (effectiveIndex + 1 < page.words.length &&
          page.words[effectiveIndex + 1].line == w.line &&
          isWordYellow(
            page.words[effectiveIndex + 1].ayah,
            page.words[effectiveIndex + 1].word - 1,
            page.words[effectiveIndex + 1].surah,
          )) {
        effectiveIndex = effectiveIndex + 1;
        w = page.words[effectiveIndex];
        surah = w.surah;
        ayah = w.ayah;
        wordIndex0 = w.word - 1;
      }
    }

    // Simakan Mode: If Ustadz/Host is listening to a remote reciter in Majlis,
    // tapping a word marks it as a correction directly for all participants!
    final maglis = MaglisController.instance;
    if (maglis.inSession && maglis.isRemoteReciting) {
      maglis.markManualCorrection(
        surah: surah,
        ayah: ayah,
        wordIndex: wordIndex0,
        errorColor: 2, // Red error marker
      );
      HapticFeedback.heavyImpact();
      AppState.instance.showBanner(AppBannerInfo(
        id: 'simakan_marked',
        messageAr: 'تم وضع علامة تصحيح على الكلمة',
        messageEn: 'Marked word correction for reciter',
        messageId: 'Menandai koreksi simakan pada kata untuk qari',
        icon: Icons.edit_note_rounded,
        customDuration: const Duration(seconds: 2),
      ));
      return;
    }

    // Study Mushaf Pen 3x / Tajwid / Color Block Word Inspector
    final lens = MushafStudyLensService.instance;
    final String? nextWordText = (effectiveIndex + 1 < page.words.length &&
            page.words[effectiveIndex + 1].surah == surah &&
            page.words[effectiveIndex + 1].ayah == ayah)
        ? page.words[effectiveIndex + 1].text
        : null;
    if (lens.penModeEnabled || lens.showTajwidColors || lens.showColorBlocks) {
      lens.inspectWord(
        page: page.page,
        surah: surah,
        ayah: ayah,
        wordIndex1: w.word,
        arabicWord: w.text,
        nextArabicWord: nextWordText,
      );
      if (lens.penModeEnabled && !widget.isRecording) {
        HapticFeedback.selectionClick();
        widget.controller.setManualAyah(surah, ayah);
        unawaited(
          QuranAudioService.instance.playWordLoop(
            surah: surah,
            ayah: ayah,
            wordIndex: wordIndex0,
            repeatCount: 3,
          ),
        );
        _notifyUnderlayIfRelevant();
        return;
      }
    }

    QuranInteractionService.handleWordTap(
      context: context,
      surah: surah,
      ayah: ayah,
      wordIndex: wordIndex0,
      wordText: w.text,
      controller: widget.controller,
      isRecording: widget.isRecording,
      onAyahTap: _notifyUnderlayIfRelevant,
    );
  }

  void _onDecorationTap(QvpDecorationInfo dec) {
    if (dec.surah > 0 && dec.ayah > 0) {
      AppState.instance.markMushafAudioAyahClicked();
      AyahDetailSheet.show(
        context,
        surah: dec.surah,
        ayah: dec.ayah,
        arabicText:
            'سورة ${QuranMetadata.getSurahNameArabic(dec.surah)} : ${dec.ayah}',
      );
    }
  }

  void _paintStaticUnderlay(
      ui.Canvas canvas, Size size, QvpPage page, QvpLayout? layout) {
    if (page.isDisposed) return;
    final lens = MushafStudyLensService.instance;
    if (lens.showColorBlocks) {
      final blocks = MushafStudyLensService.buildBlocksForPage(page);
      final memSet = <int>{
        for (final blk in blocks)
          if (lens.isBlockMemorized(page.page, blk.blockIndex)) blk.blockIndex,
      };
      MushafOverlays.paintAlQosbahBlocks(
        canvas,
        size,
        page,
        layout,
        isDark: AppState.instance.isDarkMode,
        concealedBlocks: lens.concealedBlocksForPage(page.page),
        memorizedBlocks: memSet,
      );
    }
    MushafOverlays.paintSurahHeaders(
      canvas,
      page,
      layout,
      isDark: AppState.instance.isDarkMode,
      colors: AppState.instance.colors,
    );
  }

  void _paintUnderlay(
      ui.Canvas canvas, Size size, QvpPage page, QvpLayout? layout) {
    if (page.isDisposed) return;
    if (AppState.instance.isMushafTraceMode) {
      MushafTracePainters.paintGuideUnderlay(
        canvas,
        page,
        layout,
        isDark: AppState.instance.isDarkMode,
        trace: MushafTraceService.instance,
      );
      return;
    }
    MushafOverlays.paintAyahHighlights(
      canvas,
      page,
      layout,
      controller: widget.controller,
      app: AppState.instance,
      isRecording: widget.isRecording,
      spotlightAyah: AppState.instance.mushafSpotlightAyahNotifier.value,
      spotlightAnim: _spotlightController.value,
    );
  }

  void _paintStaticOverlay(
      ui.Canvas canvas, Size size, QvpPage page, QvpLayout? layout) {
    if (page.isDisposed) return;
    final app = AppState.instance;
    final c = app.colors;
    final isDark = app.isDarkMode;
    final neutralRingColor = isDark
        ? const Color(0xFF94A3B8).withValues(alpha: 0.30)
        : const Color(0xFF64748B).withValues(alpha: 0.35);

    MushafOverlays.paintAyahMarks(
      canvas,
      page,
      layout,
      app: app,
      surfaceColor: c.surface,
      goldColor: c.gold,
      neutralRingColor: neutralRingColor,
      paintNeutral: true,
      paintActive: false,
    );

    final pageBookmarks =
        QuranStudyService.instance.bookmarksOnPage(page.page);
    if (pageBookmarks.isNotEmpty) {
      MushafOverlays.paintBookmarks(
        canvas,
        page,
        layout,
        pageBookmarks: pageBookmarks,
      );
    }
  }

  void _paintOverlayForSlot(
    ui.Canvas canvas,
    Size size,
    QvpPage page,
    QvpLayout? layout, {
    required bool isSecondary,
  }) {
    if (page.isDisposed) return;
    final app = AppState.instance;
    if (app.isMushafTraceMode) return;
    final c = app.colors;

    final lens = MushafStudyLensService.instance;
    final activeLensWord = lens.activeLensWordNotifier.value;
    final String? penKey =
        (activeLensWord != null && activeLensWord.page == page.page)
            ? activeLensWord.wordKey
            : null;
    final Set<int> concealedWordSet =
        lens.concealedWordIndicesForPage(page).toSet();

    MushafOverlays.paintWordColorHighlights(
      canvas,
      page,
      layout,
      controller: widget.controller,
      app: app,
      isRecording: widget.isRecording,
      showTajwidColors: lens.showTajwidColors,
      concealedWordIndices: concealedWordSet,
      penActiveWordKey: penKey,
    );

    MushafOverlays.paintAyahMarks(
      canvas,
      page,
      layout,
      app: app,
      surfaceColor: c.surface,
      goldColor: c.gold,
      controller: widget.controller,
      paintNeutral: false,
      paintActive: true,
    );

    final yellowWords = isSecondary
        ? _secondaryYellowWordsNotifier.value
        : _yellowWordsNotifier.value;
    if (!app.hasClickedTajweedWord &&
        app.currentMode == AppMode.tajweed &&
        yellowWords.isNotEmpty) {
      MushafOverlays.paintTajweedTooltip(
        canvas,
        size,
        page,
        layout,
        app: app,
        goldColor: c.gold,
        yellowWords: yellowWords,
      );
    }
  }

  void _paintOverlay(
          ui.Canvas canvas, Size size, QvpPage page, QvpLayout? layout) =>
      _paintOverlayForSlot(canvas, size, page, layout, isSecondary: false);

  void _paintSecondaryOverlay(
          ui.Canvas canvas, Size size, QvpPage page, QvpLayout? layout) =>
      _paintOverlayForSlot(canvas, size, page, layout, isSecondary: true);

  void _switchPagerLayoutMode(bool nextTwoPage) {
    if (_twoPageMode == nextTwoPage) return;
    _twoPageMode = nextTwoPage;
    final oldController = _pageController;
    final targetIdx = nextTwoPage
        ? _spreadIndexForPage(_currentPage)
        : (_currentPage - 1);
    _pageController = PageController(initialPage: targetIdx);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      oldController.dispose();
      if (mounted) {
        _loadCurrentPage(_currentPage, notify: true);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final app = AppState.instance;
    final c = app.colors;

    if (_isLoading) {
      return ColoredBox(
        color: c.surface,
        child: Center(
          child: SizedBox(
            width: 28,
            height: 28,
            child: CircularProgressIndicator(
              strokeWidth: 2.2,
              valueColor: AlwaysStoppedAnimation<Color>(c.primary),
            ),
          ),
        ),
      );
    }

    final layout = app.layoutMetrics(context);
    final padding = MediaQuery.paddingOf(context);
    final viewPadding = MediaQuery.viewPaddingOf(context);
    final safeTop = math.max(padding.top, viewPadding.top);
    final safeBottom = math.max(padding.bottom, viewPadding.bottom);
    final safeLeft = math.max(padding.left, viewPadding.left);
    final safeRight = math.max(padding.right, viewPadding.right);

    final bool isKids = app.isKidsMode;
    final bool isTraceMode = app.isMushafTraceMode;
    final double headerTop = safeTop > 0 ? safeTop + 2.0 : 4.0;
    final double topPadding = widget.showBottomPageNumber
        ? (isKids && !isTraceMode ? (headerTop + 72.0) : (headerTop + 26.0))
        : (safeTop > 0 ? safeTop + 2.0 : 4.0);
    // Reserve tight bottom clearance just above the compact centered Mic dock
    // (or above the 2-row Mushaf Tulis calligraphy dock when Trace Mode is ON)
    final double bottomPadding = isTraceMode
        ? (safeBottom + 94.0)
        : (isKids
            ? (widget.isRecording ? (safeBottom + 78.0) : (safeBottom + 114.0))
            : (safeBottom + 54.0));

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Focus(
        focusNode: _focusNode,
        autofocus: true,
        onKeyEvent: _controlRLByKeyboard,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final bool twoPageMode = !isTraceMode &&
                layout.shouldShowTwoPageMushaf(app.mushafPageLayoutMode);
            if (_twoPageMode != twoPageMode) {
              _switchPagerLayoutMode(twoPageMode);
            }

            final bool canShowSplitKitab =
                (constraints.maxWidth >= 820 && !twoPageMode) ||
                    constraints.maxWidth >= 1080;
            final bool showSplitKitab =
                canShowSplitKitab && MushafStudyLensService.instance.kitabPanelOpen;
            final double splitKitabWidth = showSplitKitab ? 344.0 : 0.0;

            final double usableHeight = math.max(
                0.0, constraints.maxHeight - topPadding - bottomPadding);
            final double usableWidth = math.max(
              0.0,
              constraints.maxWidth -
                  (layout.isTv ? 20.0 : 0.0) -
                  (showSplitKitab ? (splitKitabWidth + 14.0) : 0.0),
            );

            final bool isWideScreen = usableWidth > 650;
            final double spineWidth = twoPageMode
                ? math.max(8.0, layout.verticalHingeWidth)
                : 0.0;
            final double maxHalfWidth =
                math.max(0.0, (usableWidth - spineWidth - 4.0) / 2.0);
            final double singlePageWidth = twoPageMode
                ? math.min(usableHeight * 0.80, maxHalfWidth)
                : (isWideScreen
                    ? math.min(usableWidth, usableHeight * 0.82)
                    : usableWidth);
            final double pageContainerWidth = twoPageMode
                ? (singlePageWidth * 2.0 + spineWidth)
                : singlePageWidth;

            final double pageLabelBottom =
                (!twoPageMode && constraints.maxWidth >= 360.0)
                    ? (safeBottom + 16.0)
                    : (safeBottom + 46.0);

            final viewportSize = Size(
              singlePageWidth,
              usableHeight,
            );
            if (MushafProvider.instance.lastViewportSize != viewportSize) {
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted) {
                  MushafProvider.instance.lastViewportSize = viewportSize;
                }
              });
            }

            final double mushafAreaWidth = showSplitKitab
                ? math.max(singlePageWidth, constraints.maxWidth - splitKitabWidth - 14.0)
                : constraints.maxWidth;
            final double horizontalMargin =
                math.max(0.0, (mushafAreaWidth - pageContainerWidth) / 2.0);
            final double pageLabelLeft = twoPageMode
                ? (horizontalMargin + 12.0)
                : (isWideScreen && mushafAreaWidth > pageContainerWidth
                    ? (horizontalMargin + 12.0)
                    : (safeLeft + 10.0));
            final double pageLabelRight =
                twoPageMode ? (horizontalMargin + 12.0) : (safeRight + 10.0);

            void openOrToggleKitabPanel() {
              final lens = MushafStudyLensService.instance;
              if (canShowSplitKitab) {
                lens.setKitabPanelOpen(!lens.kitabPanelOpen);
              } else {
                MushafKitabSidePanel.showSheet(
                  context,
                  page: _currentPageObject,
                  pageNumber: _currentPage,
                  controller: widget.controller,
                );
              }
            }

            final Widget rawPager = NotificationListener<ScrollNotification>(
                    onNotification: (notification) {
                      if (notification is ScrollStartNotification) {
                        MushafProvider.instance.isPageScrolling.value = true;
                      } else if (notification is ScrollEndNotification) {
                        _onScrollEnd();
                      } else if (notification is UserScrollNotification) {
                        if (notification.direction == ScrollDirection.idle) {
                          _onScrollEnd();
                        } else {
                          MushafProvider.instance.isPageScrolling.value = true;
                        }
                      }
                      return false;
                    },
                    child: PageView.builder(
                      key: ValueKey<bool>(twoPageMode),
                      controller: _pageController,
                      itemCount:
                          twoPageMode ? _spreadCount : QuranMetadata.maxPage,
                      padEnds: false,
                      physics: isTraceMode
                          ? const NeverScrollableScrollPhysics()
                          : const ClampingScrollPhysics(),
                      onPageChanged: _onPageChangedFromScroll,
                      itemBuilder: (context, index) => twoPageMode
                          ? _buildSpreadItem(
                              context,
                              index,
                              spineWidth: spineWidth,
                            )
                          : _buildPageItem(context, index + 1),
                    ),
                  );

            final Widget mushafPagerArea = Padding(
              padding: EdgeInsets.only(top: topPadding, bottom: bottomPadding),
              child: Center(
                child: SizedBox(
                  width: pageContainerWidth,
                  height: usableHeight,
                  child: isKids && !isTraceMode
                      ? MushafKidsParchmentFrame(child: rawPager)
                      : rawPager,
                ),
              ),
            );

            final Widget mainStack = Listener(
              onPointerSignal: _onPointerSignal,
              child: Stack(
                children: [
                  if (showSplitKitab)
                    Row(
                      textDirection: TextDirection.ltr,
                      children: [
                        Expanded(child: mushafPagerArea),
                        Padding(
                          padding: EdgeInsets.fromLTRB(
                            0,
                            topPadding,
                            math.max(10.0, safeRight + 8.0),
                            bottomPadding,
                          ),
                          child: SizedBox(
                            width: splitKitabWidth,
                            child: MushafKitabSidePanel(
                              page: _currentPageObject,
                              pageNumber: _currentPage,
                              controller: widget.controller,
                              onClose: () => MushafStudyLensService.instance
                                  .setKitabPanelOpen(false),
                            ),
                          ),
                        ),
                      ],
                    )
                  else
                    mushafPagerArea,

                  // Quick Spread Turn Arrows in 2-Page PC / TV Mode
                  if (twoPageMode && horizontalMargin >= 36.0) ...[
                    Positioned(
                      right: math.max(8.0, horizontalMargin - 44.0),
                      top: 0,
                      bottom: 0,
                      child: Center(
                        child: _SpreadTurnArrowButton(
                          icon: Icons.chevron_right_rounded,
                          tooltip: app.isIndonesian
                              ? 'Halaman Sebelumnya (→)'
                              : 'Previous Spread (→)',
                          c: c,
                          isDark: app.isDarkMode,
                          isTv: layout.isTv,
                          onTap: _prevPage,
                        ),
                      ),
                    ),
                    Positioned(
                      left: math.max(8.0, horizontalMargin - 44.0),
                      top: 0,
                      bottom: 0,
                      child: Center(
                        child: _SpreadTurnArrowButton(
                          icon: Icons.chevron_left_rounded,
                          tooltip: app.isIndonesian
                              ? 'Halaman Berikutnya (←)'
                              : 'Next Spread (←)',
                          c: c,
                          isDark: app.isDarkMode,
                          isTv: layout.isTv,
                          onTap: _nextPage,
                        ),
                      ),
                    ),
                  ],

                  if (widget.showBottomPageNumber)
                    Positioned(
                      top: headerTop,
                      left: math.max(safeLeft + 8.0, horizontalMargin + 6.0),
                      right: showSplitKitab
                          ? (splitKitabWidth + 20.0)
                          : math.max(safeRight + 8.0, horizontalMargin + 6.0),
                      child: Directionality(
                        textDirection: TextDirection.ltr,
                        child: isKids && !isTraceMode
                            ? MushafKidsHeaderBar(
                                controller: widget.controller,
                                fallbackPage: _currentPage,
                                canToggleTwoPage:
                                    layout.canToggleTwoPageMushaf,
                                isTwoPageActive: twoPageMode,
                                onOpenNavigatorTap: widget.onOpenNavigatorTap,
                                onOpenBookmarksTap: widget.onOpenBookmarksTap,
                                onToggleKitabTap: openOrToggleKitabPanel,
                              )
                            : _MushafStudyHeaderBar(
                                controller: widget.controller,
                                fallbackPage: _currentPage,
                                canToggleTwoPage:
                                    layout.canToggleTwoPageMushaf,
                                isTwoPageActive: twoPageMode,
                                onOpenNavigatorTap: widget.onOpenNavigatorTap,
                                onOpenBookmarksTap: widget.onOpenBookmarksTap,
                                onToggleKitabTap: openOrToggleKitabPanel,
                              ),
                      ),
                    ),

                  // Floating Al-Jazeerah Smart Word Lens (Latin + Meaning + Tajwid + Pen 3x)
                  if (!isTraceMode)
                    Positioned(
                      left: showSplitKitab ? 12.0 : math.max(0.0, safeLeft),
                      right: showSplitKitab
                          ? (splitKitabWidth + 20.0)
                          : math.max(0.0, safeRight),
                      bottom: bottomPadding + 4.0,
                      child: MushafSmartWordLensCard(
                        onOpenKitabTap: openOrToggleKitabPanel,
                      ),
                    ),

                  // Mushaf Tulis: Floating Celebration + Translation Toast on Ayah Completion
                  if (isTraceMode)
                    Positioned(
                      top: topPadding + 4.0,
                      left: math.max(0.0, safeLeft),
                      right: math.max(0.0, safeRight),
                      child: const MushafTraceCompletionToast(),
                    ),

                  // Mushaf Tulis: Kotak Lup Ayat (Spacious Vector Writing Box) + Floating Calligraphy Dock
                  if (isTraceMode)
                    Positioned(
                      left: math.max(0.0, safeLeft),
                      right: math.max(0.0, safeRight),
                      bottom: safeBottom + 2.0,
                      child: AnimatedBuilder(
                        animation: MushafTraceService.instance,
                        builder: (context, _) {
                          final trace = MushafTraceService.instance;
                          final screenH = MediaQuery.sizeOf(context).height;
                          final loupeH = (screenH * 0.39).clamp(210.0, 320.0);
                          final activePageObj = _currentPageObject;
                          return Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (trace.isLoupeActive &&
                                  activePageObj != null &&
                                  !activePageObj.isDisposed)
                                MushafTraceLoupePanel(
                                  page: activePageObj,
                                  viewCtrl: _qvpViewCtrl,
                                  panelHeight: loupeH,
                                ),
                              MushafTraceFloatingDock(
                                currentPage: _currentPage,
                                qvpPage: activePageObj,
                                isZoomed: _isTraceZoomed,
                                onPrevPage: _prevPage,
                                onNextPage: _nextPage,
                                onToggleFocusZoom: () {
                                  _traceHostKey.currentState?.toggleFocusZoom();
                                },
                                onExportPng: () {
                                  final state = _traceHostKey.currentState;
                                  if (state != null) {
                                    unawaited(state.exportPagePng(context));
                                  }
                                },
                                onClose: () {
                                  HapticFeedback.selectionClick();
                                  trace.setLoupeActive(false);
                                  app.setMushafTraceMode(false);
                                },
                              ),
                            ],
                          );
                        },
                      ),
                    ),

                  if (widget.showBottomPageNumber && !isTraceMode && !isKids)
                    ValueListenableBuilder<int>(
                      valueListenable: AppState.instance.currentMushafPage,
                      builder: (context, currentPage, _) {
                        final int page =
                            currentPage > 0 ? currentPage : _currentPage;
                        if (!twoPageMode) {
                          return Positioned(
                            left: pageLabelLeft,
                            bottom: pageLabelBottom,
                            child: Text(
                              QuranTypography.toArabicDigits(page),
                              textDirection: TextDirection.rtl,
                              textScaler: TextScaler.noScaling,
                              style: TextStyle(
                                fontFamily: 'cairo',
                                fontSize: 12.0,
                                fontWeight: FontWeight.w700,
                                color: c.textSecondary,
                                height: 1.0,
                              ),
                            ),
                          );
                        }
                        final int rightNum = _spreadRightPage(page);
                        final int leftNum = _spreadLeftPage(page);
                        return Stack(
                          children: [
                            Positioned(
                              right: pageLabelRight,
                              bottom: pageLabelBottom,
                              child: Text(
                                QuranTypography.toArabicDigits(rightNum),
                                textDirection: TextDirection.rtl,
                                textScaler: TextScaler.noScaling,
                                style: TextStyle(
                                  fontFamily: 'cairo',
                                  fontSize: 13.0,
                                  fontWeight: FontWeight.w700,
                                  color: c.textSecondary,
                                  height: 1.0,
                                ),
                              ),
                            ),
                            Positioned(
                              left: pageLabelLeft,
                              bottom: pageLabelBottom,
                              child: Text(
                                QuranTypography.toArabicDigits(leftNum),
                                textDirection: TextDirection.rtl,
                                textScaler: TextScaler.noScaling,
                                style: TextStyle(
                                  fontFamily: 'cairo',
                                  fontSize: 13.0,
                                  fontWeight: FontWeight.w700,
                                  color: c.textSecondary,
                                  height: 1.0,
                                ),
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                ],
              ),
            );

            return isKids && !isTraceMode
                ? KidsToyboxBackdrop(child: mainStack)
                : mainStack;
          },
        ),
      ),
    );
  }

  /// Builds a 2-page RTL book spread (Odd page on Right, Even page on Left) with hinge-aware center book spine.
  Widget _buildSpreadItem(
    BuildContext context,
    int spreadIndex, {
    double spineWidth = 12.0,
  }) {
    final int rightPage = (spreadIndex * 2) + 1;
    final int leftPage = (rightPage + 1).clamp(1, QuranMetadata.maxPage);
    final int activeRight = _spreadRightPage(_currentPage);
    final bool isActiveSpread = rightPage == activeRight;
    final isDark = AppState.instance.isDarkMode;

    return Container(
      decoration: BoxDecoration(
        color: AppState.instance.colors.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isDark
              ? Colors.white.withValues(alpha: 0.08)
              : Colors.black.withValues(alpha: 0.08),
          width: 1.0,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.42 : 0.10),
            blurRadius: 24,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Row(
        children: [
          // First child in RTL Directionality renders on the RIGHT (odd page: 1, 3, 5...)
          Expanded(
            child: _buildPageItem(
              context,
              rightPage,
              isActiveOverride: isActiveSpread,
              isSecondarySlot: false,
            ),
          ),
          // Center Book Binding / Foldable Hinge-Safe Spine Seam
          Container(
            width: spineWidth,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.centerLeft,
                end: Alignment.centerRight,
                colors: [
                  Colors.black.withValues(alpha: isDark ? 0.30 : 0.08),
                  Colors.black.withValues(alpha: isDark ? 0.58 : 0.18),
                  Colors.black.withValues(alpha: isDark ? 0.30 : 0.08),
                ],
              ),
            ),
          ),
          // Second child in RTL Directionality renders on the LEFT (even page: 2, 4, 6...)
          Expanded(
            child: _buildPageItem(
              context,
              leftPage,
              isActiveOverride: isActiveSpread,
              isSecondarySlot: true,
            ),
          ),
        ],
      ),
    );
  }

  /// Builds a single page item inside the horizontal train strip.
  Widget _buildPageItem(
    BuildContext context,
    int pageNum, {
    bool? isActiveOverride,
    bool isSecondarySlot = false,
  }) {
    final bool isCurrentPage = isActiveOverride ?? (pageNum == _currentPage);
    final bool hasSpinner = pageNum == _spinnerPageNum;
    final bool isTraceActive =
        AppState.instance.isMushafTraceMode && isCurrentPage && !isSecondarySlot;
    final double loupeReservedBottom =
        (isTraceActive && MushafTraceService.instance.isLoupeActive)
            ? ((MediaQuery.sizeOf(context).height * 0.39).clamp(210.0, 320.0) +
                98.0)
            : 0.0;
    return _MushafPageItem(
      key: ValueKey<String>('p_${pageNum}_${isSecondarySlot ? "L" : "R"}'),
      pageNum: pageNum,
      isCurrent: isCurrentPage,
      showSpinner: hasSpinner,
      isTraceMode: isTraceActive,
      loupeReservedBottom: loupeReservedBottom,
      traceHostKey: isTraceActive ? _traceHostKey : null,
      onTraceZoomChanged: isTraceActive
          ? (zoomed) {
              if (mounted && _isTraceZoomed != zoomed) {
                setState(() => _isTraceZoomed = zoomed);
              }
            }
          : null,
      viewCtrl: isSecondarySlot ? _secondaryViewCtrl : _qvpViewCtrl,
      onWordTap: (ctx, page, wordIdx) => _onWordTap(ctx, page, wordIdx),
      onDecorationTap: (dec) => _onDecorationTap(dec),
      staticUnderlay: _paintStaticUnderlay,
      underlay: _paintUnderlay,
      staticOverlay: _paintStaticOverlay,
      overlay: isSecondarySlot ? _paintSecondaryOverlay : _paintOverlay,
      staticRepaintListenable: _staticRepaintTrigger,
      underlayRepaintListenable: _underlayRepaintListenable,
      overlayRepaintListenable: _overlayRepaintListenable,
      spinnerMark: _spinnerMark,
      spinnerController: _spinnerController,
    );
  }
}

/// Autonomous single-page host within the horizontal PageView.
///
/// Resolves and loads its own [QvpPage] independently from the parent view.
/// When the page decodes off-thread, this widget triggers its own local [setState],
/// eliminating race conditions, dropped rebuilds, and stuck blank white pages.
class _MushafPageItem extends StatefulWidget {
  final int pageNum;
  final bool isCurrent;
  final bool showSpinner;
  final bool isTraceMode;
  final double loupeReservedBottom;
  final GlobalKey<MushafTraceInteractiveHostState>? traceHostKey;
  final ValueChanged<bool>? onTraceZoomChanged;
  final QvpViewController viewCtrl;
  final void Function(BuildContext context, QvpPage page, int wordIndex) onWordTap;
  final void Function(QvpDecorationInfo dec) onDecorationTap;
  final void Function(ui.Canvas canvas, Size size, QvpPage page, QvpLayout? layout)? staticUnderlay;
  final void Function(ui.Canvas canvas, Size size, QvpPage page, QvpLayout? layout)? underlay;
  final void Function(ui.Canvas canvas, Size size, QvpPage page, QvpLayout? layout)? staticOverlay;
  final void Function(ui.Canvas canvas, Size size, QvpPage page, QvpLayout? layout)? overlay;
  final Listenable? staticRepaintListenable;
  final Listenable? underlayRepaintListenable;
  final Listenable? overlayRepaintListenable;
  final ValueListenable<({Offset center, double radius})?> spinnerMark;
  final AnimationController spinnerController;

  const _MushafPageItem({
    super.key,
    required this.pageNum,
    required this.isCurrent,
    this.showSpinner = false,
    this.isTraceMode = false,
    this.loupeReservedBottom = 0.0,
    this.traceHostKey,
    this.onTraceZoomChanged,
    required this.viewCtrl,
    required this.onWordTap,
    required this.onDecorationTap,
    this.staticUnderlay,
    this.underlay,
    this.staticOverlay,
    this.overlay,
    this.staticRepaintListenable,
    this.underlayRepaintListenable,
    this.overlayRepaintListenable,
    required this.spinnerMark,
    required this.spinnerController,
  });

  @override
  State<_MushafPageItem> createState() => _MushafPageItemState();
}

class _MushafPageItemState extends State<_MushafPageItem> {
  QvpPage? _page;
  bool _isLoading = false;
  bool _loadFailed = false;

  @override
  void initState() {
    super.initState();
    _resolvePage();
  }

  @override
  void didUpdateWidget(_MushafPageItem oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.pageNum != widget.pageNum) {
      _resolvePage();
    } else if (_page != null && _page!.isDisposed) {
      _resolvePage();
    }
  }

  void _resolvePage({bool forceReload = false, bool fromBuild = false}) {
    if (!forceReload) {
      final cached = MushafProvider.instance.getCachedPage(widget.pageNum);
      if (cached != null && !cached.isDisposed) {
        _page = cached;
        _isLoading = false;
        _loadFailed = false;
        return;
      }
    }

    if (!fromBuild && mounted) {
      setState(() {
        _page = null;
        _isLoading = true;
        _loadFailed = false;
      });
    } else {
      _page = null;
      _isLoading = true;
      _loadFailed = false;
    }

    unawaited(() async {
      try {
        if (forceReload) {
          await MushafProvider.instance.loadData(force: true);
        }
        final p = await MushafProvider.instance.getPage(widget.pageNum);
        if (!mounted) return;
        if (p != null && !p.isDisposed) {
          setState(() {
            _page = p;
            _isLoading = false;
            _loadFailed = false;
          });
        } else {
          setState(() {
            _isLoading = false;
            _loadFailed = true;
          });
        }
      } catch (_) {
        if (!mounted) return;
        setState(() {
          _isLoading = false;
          _loadFailed = true;
        });
      }
    }());
  }

  @override
  Widget build(BuildContext context) {
    var page = _page;
    if (page == null || page.isDisposed) {
      final cached = MushafProvider.instance.getCachedPage(widget.pageNum);
      if (cached != null && !cached.isDisposed) {
        page = cached;
        _page = cached;
        _isLoading = false;
        _loadFailed = false;
      }
    }

    final c = AppState.instance.colors;
    final isId = AppState.instance.isIndonesian;
    if (page == null || page.isDisposed) {
      if (!_isLoading && !_loadFailed) {
        _resolvePage(fromBuild: true);
      }
      if (_loadFailed) {
        return ColoredBox(
          color: c.surface,
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.menu_book_rounded,
                    size: 40,
                    color: c.textSecondary,
                  ),
                  const SizedBox(height: 10),
                  Text(
                    isId
                        ? 'Halaman Mushaf belum termuat'
                        : 'Mushaf page failed to load',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontFamily: 'cairo',
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: c.text,
                    ),
                  ),
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFF10B981),
                      foregroundColor: Colors.white,
                    ),
                    onPressed: () => _resolvePage(forceReload: true),
                    icon: const Icon(Icons.refresh_rounded, size: 17),
                    label: Text(
                      isId ? 'Muat Ulang' : 'Reload',
                      style: const TextStyle(
                        fontFamily: 'cairo',
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      }
      return ColoredBox(
        color: AppState.instance.isKidsMode && !widget.isTraceMode
            ? KidsToyboxTheme.parchment
            : c.surface,
        child: Center(
          child: SizedBox(
            width: 26,
            height: 26,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              valueColor: AlwaysStoppedAnimation<Color>(c.primary),
            ),
          ),
        ),
      );
    }

    final bool isKidsParchment =
        AppState.instance.isKidsMode && !widget.isTraceMode;
    final Color baseInk =
        isKidsParchment ? KidsToyboxTheme.inkDark : c.text;
    final Color effectiveInk = widget.isTraceMode
        ? baseInk.withValues(alpha: MushafTraceService.instance.mushafInkOpacity)
        : baseInk;

    final Widget qvpView = QvpPageView(
      page: page,
      controller: widget.isCurrent ? widget.viewCtrl : null,
      panZoomEnabled: false,
      selectionEnabled: false,
      layout: MushafProvider.mushafLayout,
      hitMaxDistance: 28.0,
      paper: null,
      paperShadow: false,
      defaultInk: effectiveInk,
      onSwipe: null, // Critical: let outer PageView drive horizontal motion
      onWordTap: (word, _) => widget.onWordTap(context, page!, word.index),
      onDecorationTap: (dec, _) => widget.onDecorationTap(dec),
      staticUnderlay: widget.staticUnderlay,
      underlay: widget.underlay,
      staticOverlay: widget.staticOverlay,
      overlay: widget.overlay,
      staticRepaintListenable: widget.staticRepaintListenable,
      underlayRepaintListenable: widget.underlayRepaintListenable,
      overlayRepaintListenable: widget.overlayRepaintListenable,
    );

    return Stack(
      clipBehavior: Clip.hardEdge,
      children: [
        if (widget.isTraceMode)
          MushafTraceInteractiveHost(
            key: widget.traceHostKey,
            page: page,
            viewCtrl: widget.viewCtrl,
            isDark: AppState.instance.isDarkMode,
            loupeReservedBottom: widget.loupeReservedBottom,
            onZoomChanged: widget.onTraceZoomChanged,
            child: qvpView,
          )
        else
          qvpView,
        if (widget.isCurrent && widget.showSpinner && !widget.isTraceMode)
          ValueListenableBuilder<({Offset center, double radius})?>(
            valueListenable: widget.spinnerMark,
            builder: (context, spinnerMark, _) => spinnerMark == null
                ? const SizedBox.shrink()
                : Positioned.fill(
                    child: IgnorePointer(
                      child: RepaintBoundary(
                        child: CustomPaint(
                          painter: _BufferingSpinnerPainter(
                            spinner: widget.spinnerController,
                            viewCtrl: widget.viewCtrl,
                            center: spinnerMark.center,
                            ringRadius: spinnerMark.radius,
                            color: c.primary,
                          ),
                        ),
                      ),
                    ),
                  ),
          ),
        const _PageGutterShadow(isLeftEdge: true),
        const _PageGutterShadow(isLeftEdge: false),
      ],
    );
  }
}

/// Isolated buffering-spinner layer: paints ONLY the rotating arc, at the
/// cached mark geometry, in the same layout coordinate space the page's
/// overlay painters use. Repaint is driven by the spinner controller alone,
/// so its ticks cost one tiny arc draw instead of a full page re-record.
class _BufferingSpinnerPainter extends CustomPainter {
  _BufferingSpinnerPainter({
    required AnimationController spinner,
    required QvpViewController viewCtrl,
    required this.center,
    required this.ringRadius,
    required this.color,
  }) : _spinner = spinner,
       _viewCtrl = viewCtrl,
       super(repaint: spinner);

  final AnimationController _spinner;

  /// The page view's live fit transform (`view px = offset + scale · layout
  /// px`). Read at paint time, never cached: a viewport resize re-fits before
  /// the next spinner tick, so the arc stays glued to the ayah mark.
  final QvpViewController _viewCtrl;
  final Offset center;
  final double ringRadius;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (ringRadius <= 0) return;
    final double scale = _viewCtrl.scale;
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..color = color
      ..strokeWidth = math.max(ringRadius * scale * 0.18, 1.4);
    canvas.drawArc(
      Rect.fromCircle(
        center: Offset(
          _viewCtrl.offsetX + center.dx * scale,
          _viewCtrl.offsetY + center.dy * scale,
        ),
        radius: ringRadius * scale * 0.58,
      ),
      _spinner.value * 2 * math.pi,
      2.4,
      false,
      paint,
    );
  }

  // Repaint comes from the controller listenable; painter identity changes
  // (new center/radius/color) rebuild the widget instead.
  @override
  bool shouldRepaint(_BufferingSpinnerPainter old) => false;
}

/// Subtle circular page-turn chevron on wide PC/TV spreads.
class _SpreadTurnArrowButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final ThemeColors c;
  final bool isDark;
  final bool isTv;
  final VoidCallback onTap;

  const _SpreadTurnArrowButton({
    required this.icon,
    required this.tooltip,
    required this.c,
    required this.isDark,
    required this.isTv,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final double size = isTv ? 48.0 : 38.0;
    return Tooltip(
      message: tooltip,
      child: AppFocusableAction(
        borderRadius: 999,
        onTap: onTap,
        child: Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: (isDark ? const Color(0xFF0F172A) : Colors.white)
                .withValues(alpha: 0.78),
            border: Border.all(
              color: isDark
                  ? Colors.white.withValues(alpha: 0.14)
                  : Colors.black.withValues(alpha: 0.10),
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: isDark ? 0.35 : 0.08),
                blurRadius: 10,
              ),
            ],
          ),
          alignment: Alignment.center,
          child: Icon(
            icon,
            size: isTv ? 30.0 : 24.0,
            color: c.text,
          ),
        ),
      ),
    );
  }
}

/// Subtle vertical gradient shadow along page edges mimicking physical paper depth (book gutter seam).
class _PageGutterShadow extends StatelessWidget {
  final bool isLeftEdge;
  const _PageGutterShadow({required this.isLeftEdge});

  @override
  Widget build(BuildContext context) {
    return Positioned(
      top: 0,
      bottom: 0,
      left: isLeftEdge ? 0 : null,
      right: isLeftEdge ? null : 0,
      width: 14.0,
      child: IgnorePointer(
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: isLeftEdge ? Alignment.centerLeft : Alignment.centerRight,
              end: isLeftEdge ? Alignment.centerRight : Alignment.centerLeft,
              colors: [
                Colors.black.withValues(alpha: 0.07),
                Colors.black.withValues(alpha: 0.02),
                Colors.transparent,
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Compact top study ribbon on the Mushaf showing Surah, Juz, Page,
/// 1-tap Primary Reading Pin ("Batas Baca"), and Khatam page completion check.
class _MushafStudyHeaderBar extends StatelessWidget {
  final HighlightingController controller;
  final int fallbackPage;
  final bool canToggleTwoPage;
  final bool isTwoPageActive;
  final VoidCallback? onOpenNavigatorTap;
  final VoidCallback? onOpenBookmarksTap;
  final VoidCallback? onToggleKitabTap;

  const _MushafStudyHeaderBar({
    required this.controller,
    required this.fallbackPage,
    this.canToggleTwoPage = false,
    this.isTwoPageActive = false,
    this.onOpenNavigatorTap,
    this.onOpenBookmarksTap,
    this.onToggleKitabTap,
  });

  @override
  Widget build(BuildContext context) {
    final app = AppState.instance;
    final study = QuranStudyService.instance;
    final lens = MushafStudyLensService.instance;
    final bool isDark = app.isDarkMode;
    final bool isId = app.isIndonesian;

    return ListenableBuilder(
      listenable: Listenable.merge([
        app.currentMushafPage,
        controller.activeAyah,
        study.bookmarksRevision,
        study.khatamRevision,
        lens.showColorBlocksNotifier,
        lens.showTajwidColorsNotifier,
        lens.penModeEnabledNotifier,
        lens.kitabPanelOpenNotifier,
      ]),
      builder: (context, _) {
        final int page = QuranMetadata.clampPage(
          app.currentMushafPage.value > 0
              ? app.currentMushafPage.value
              : fallbackPage,
        );
        final int juz = MushafProvider.instance.getJuzForPage(page);
        final first = MushafProvider.instance.getFirstAyahOnPage(page);
        final int domSurah = first?.$1 ??
            (controller.targetSurah > 0 ? controller.targetSurah : app.lastSurah);
        final String surahName = app.isArabic
            ? QuranMetadata.getSurahNameArabic(domSurah)
            : QuranMetadata.getSurahNameEnglish(domSurah);

        final bool isPinnedHere = study.isPagePinned(page);
        final bool isReadHere = study.isPageRead(page);
        final int bmCount = study.bookmarks.length;

        final Color bg =
            isDark ? const Color(0xEB111822) : const Color(0xF5FFFFFF);
        final Color border = isDark
            ? Colors.white.withValues(alpha: 0.12)
            : Colors.black.withValues(alpha: 0.08);
        final Color textCol =
            isDark ? const Color(0xFFF1F5F9) : const Color(0xFF0F172A);
        final Color mutedCol =
            isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B);
        final Color gold = BookmarkCategory.khatam.color;
        final Color emerald = app.colors.primary;

        Widget pillChip({
          Key? key,
          required Widget child,
          EdgeInsetsGeometry padding =
              const EdgeInsets.symmetric(horizontal: 9),
          Color? customBg,
          Color? customBorder,
        }) {
          return Container(
            key: key,
            height: 25.5,
            padding: padding,
            decoration: BoxDecoration(
              color: customBg ?? bg,
              borderRadius: BorderRadius.circular(9.5),
              border: Border.all(color: customBorder ?? border),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: isDark ? 0.24 : 0.05),
                  blurRadius: 6,
                  offset: const Offset(0, 1.5),
                ),
              ],
            ),
            child: child,
          );
        }

        const Color tandaiAccent = Color(0xFF6366F1);
        const Color daftarPenandaTeal = Color(0xFF0D9488);
        const Color kitabAmber = Color(0xFFD97706);

        return Center(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Chip 1: Surah • Juz • Hal X/604 (opens Navigator sheet)
                pillChip(
                  key: const ValueKey('mushaf_header_navigator_chip'),
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(10),
                    onTap: onOpenNavigatorTap,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 3),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            '$surahName  •  Juz $juz  •  ${isId ? "Hal." : "P."} $page/604',
                            style: TextStyle(
                              color: textCol,
                              fontSize: 11.2,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          if (onOpenNavigatorTap != null) ...[
                            const SizedBox(width: 2),
                            Icon(
                              Icons.keyboard_arrow_down_rounded,
                              size: 16,
                              color: mutedCol,
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),

                const SizedBox(width: 5),

                // Chip 2: 1-Tap Instant Kids Toybox Mode Switcher (front & center!)
                pillChip(
                  key: const ValueKey('mushaf_header_kids_toggle_chip'),
                  padding: const EdgeInsets.symmetric(horizontal: 7),
                  customBg: const Color(0xFFFFF7ED)
                      .withValues(alpha: isDark ? 0.18 : 0.98),
                  customBorder:
                      const Color(0xFFFB923C).withValues(alpha: 0.65),
                  child: Tooltip(
                    message: isId
                        ? 'Aktifkan Mode Mushaf Kids (Toybox Glossy)'
                        : 'Switch to Kids Toybox Mushaf Mode',
                    child: InkWell(
                      borderRadius: BorderRadius.circular(10),
                      onTap: () {
                        HapticFeedback.mediumImpact();
                        app.mushafTranslationPinnedNotifier.value = true;
                        unawaited(app.setTahfizKidsMode(true));
                      },
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text('🎈', style: TextStyle(fontSize: 11.5)),
                          SizedBox(width: 3),
                          Text(
                            'Kids',
                            style: TextStyle(
                              color: Color(0xFFEA580C),
                              fontSize: 10.8,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),

                const SizedBox(width: 5),

                // Chip 3: Tandai | Selesai (Separated glass pill)
                pillChip(
                  key: const ValueKey('mushaf_header_action_chip'),
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Tooltip(
                        message: isId
                            ? (isPinnedHere
                                ? 'Batas Baca aktif di halaman ini (ketuk untuk melepas)'
                                : 'Tandai sebagai Batas Baca Utama')
                            : (isPinnedHere
                                ? 'Primary reading pin set on this page'
                                : 'Mark as Primary Reading Pin'),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(9),
                          onTap: () async {
                            HapticFeedback.selectionClick();
                            if (isPinnedHere) {
                              await study.clearPrimaryPin();
                            } else {
                              final int s = controller.activeAyah.value != null &&
                                      MushafProvider.instance.isAyahOnPage(
                                        pageNumber: page,
                                        surah: controller.targetSurah,
                                        ayah: controller.activeAyah.value!,
                                      )
                                  ? controller.targetSurah
                                  : (first?.$1 ?? domSurah);
                              final int a = controller.activeAyah.value != null &&
                                      MushafProvider.instance.isAyahOnPage(
                                        pageNumber: page,
                                        surah: controller.targetSurah,
                                        ayah: controller.activeAyah.value!,
                                      )
                                  ? controller.activeAyah.value!
                                  : (first?.$2 ?? 1);
                              await study.setPrimaryPin(
                                surah: s,
                                ayah: a,
                                page: page,
                              );
                              app.showBanner(
                                AppBannerInfo(
                                  id: 'mushaf_pin_saved',
                                  messageAr:
                                      'تم تثبيت حد القراءة في الصفحة $page',
                                  messageEn:
                                      'Reading Pin saved on Page $page',
                                  messageId:
                                      'Batas baca ditandai: $surahName : $a (Hal. $page)',
                                  icon: Icons.bookmark_rounded,
                                  customDuration: const Duration(seconds: 2),
                                ),
                              );
                            }
                          },
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 6, vertical: 3),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.bookmark_rounded,
                                  size: 14.5,
                                  color: isPinnedHere ? gold : tandaiAccent,
                                ),
                                const SizedBox(width: 3),
                                Text(
                                  isId ? 'Tandai' : 'Pin',
                                  style: TextStyle(
                                    color: isPinnedHere ? gold : textCol,
                                    fontSize: 10.8,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      Container(width: 1, height: 14, color: border),
                      Tooltip(
                        message: isId
                            ? (isReadHere
                                ? 'Halaman ini sudah ditandai selesai dibaca'
                                : 'Tandai halaman ini selesai dibaca (Khatam)')
                            : 'Mark page read for Khatam tracker',
                        child: InkWell(
                          borderRadius: BorderRadius.circular(9),
                          onTap: () => unawaited(study.togglePageRead(page)),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 6, vertical: 3),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  isReadHere
                                      ? Icons.check_circle_rounded
                                      : Icons.check_circle_outline_rounded,
                                  size: 14.5,
                                  color: isReadHere
                                      ? emerald
                                      : emerald.withValues(alpha: 0.72),
                                ),
                                const SizedBox(width: 3),
                                Text(
                                  isId ? 'Selesai' : 'Read',
                                  style: TextStyle(
                                    color: isReadHere
                                        ? emerald
                                        : emerald.withValues(alpha: 0.85),
                                    fontSize: 10.8,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

                if (canToggleTwoPage) ...[
                  const SizedBox(width: 5),
                  Tooltip(
                    message: isId
                        ? (isTwoPageActive
                            ? 'Beralih ke 1 Halaman Mushaf'
                            : 'Beralih ke 2 Halaman Mushaf (Foldable / Buku)')
                        : (isTwoPageActive
                            ? 'Switch to 1-Page Mushaf'
                            : 'Switch to 2-Page Book Spread'),
                    child: pillChip(
                      key: const ValueKey('mushaf_header_spread_toggle'),
                      padding: const EdgeInsets.symmetric(horizontal: 7),
                      customBg: isTwoPageActive
                          ? const Color(0xFF0EA5E9)
                              .withValues(alpha: isDark ? 0.22 : 0.12)
                          : null,
                      customBorder: isTwoPageActive
                          ? const Color(0xFF0EA5E9)
                              .withValues(alpha: isDark ? 0.55 : 0.42)
                          : null,
                      child: InkWell(
                        borderRadius: BorderRadius.circular(10),
                        onTap: () {
                          HapticFeedback.selectionClick();
                          unawaited(
                            app.setMushafPageLayoutMode(
                              isTwoPageActive
                                  ? MushafPageLayoutMode.singlePage
                                  : MushafPageLayoutMode.twoPage,
                            ),
                          );
                        },
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              isTwoPageActive
                                  ? Icons.auto_stories_rounded
                                  : Icons.description_outlined,
                              size: 14.0,
                              color: isTwoPageActive
                                  ? const Color(0xFF0EA5E9)
                                  : mutedCol,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              isTwoPageActive
                                  ? (isId ? '2 Hal' : '2P')
                                  : (isId ? '1 Hal' : '1P'),
                              style: TextStyle(
                                color: isTwoPageActive
                                    ? const Color(0xFF0EA5E9)
                                    : textCol,
                                fontSize: 10.8,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],

                if (onOpenBookmarksTap != null) ...[
                  const SizedBox(width: 5),
                  // Chip 3: Bookmarks list quick pill
                  pillChip(
                    key: const ValueKey('mushaf_header_bookmarks_chip'),
                    padding: const EdgeInsets.symmetric(horizontal: 7),
                    child: Tooltip(
                      message: isId ? 'Lihat Semua Penanda' : 'View Bookmarks',
                      child: InkWell(
                        borderRadius: BorderRadius.circular(10),
                        onTap: onOpenBookmarksTap,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.bookmark_rounded,
                              size: 15,
                              color: bmCount > 0 ? gold : daftarPenandaTeal,
                            ),
                            if (bmCount > 0) ...[
                              const SizedBox(width: 3),
                              Text(
                                '$bmCount',
                                style: TextStyle(
                                  color: gold,
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                ],

                if (onToggleKitabTap != null) ...[
                  const SizedBox(width: 5),
                  // Chip 4: Kitab quick toggle pill
                  Builder(
                    builder: (context) {
                      final bool anyStudyActive = lens.kitabPanelOpen ||
                          lens.showColorBlocks ||
                          lens.showTajwidColors ||
                          lens.penModeEnabled;
                      final Color activeCol = const Color(0xFF0EA5E9);
                      final Color chipColor =
                          anyStudyActive ? activeCol : kitabAmber;
                      return pillChip(
                        key: const ValueKey('mushaf_header_kitab_chip'),
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        customBorder: anyStudyActive
                            ? activeCol.withValues(alpha: 0.45)
                            : border,
                        child: Tooltip(
                          message: isId
                              ? 'Kitab Belajar Al-Qosbah (Blok Warna, Tajwid, Pen 3x, QR)'
                              : 'Study Kitab Panel (Blocks, Tajweed, Pen 3x, QR)',
                          child: InkWell(
                            borderRadius: BorderRadius.circular(10),
                            onTap: onToggleKitabTap,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.menu_book_rounded,
                                  size: 14.5,
                                  color: chipColor,
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  isId ? 'Kitab' : 'Study',
                                  style: TextStyle(
                                    color: chipColor,
                                    fontSize: 10.8,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ],

                // Chip 5: Tanya Tafsir (Hybrid Offline-First & Strict RAG Chatbot)
                if (AppFlavorConfig.current.flavor != AppFlavor.mihafiz) ...[
                  const SizedBox(width: 5),
                  pillChip(
                    key: const ValueKey('mushaf_header_tafsir_chat_chip'),
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    customBorder: emerald.withValues(alpha: 0.42),
                    child: Tooltip(
                      message: isId
                          ? 'Tanya Tafsir Al-Qur\'an (Anti-Halusinasi • Offline & Online)'
                          : 'Ask Quran & Tafsir Assistant (Zero-Hallucination)',
                      child: InkWell(
                        borderRadius: BorderRadius.circular(10),
                        onTap: () {
                          HapticFeedback.selectionClick();
                          final int selSurah = controller.targetSurah > 0
                              ? controller.targetSurah
                              : domSurah;
                          final int selAyah =
                              controller.activeAyah.value ?? (first?.$2 ?? 1);
                          final bool onPage =
                              MushafProvider.instance.isAyahOnPage(
                            pageNumber: page,
                            surah: selSurah,
                            ayah: selAyah,
                          );
                          final int ctxSurah =
                              onPage ? selSurah : (first?.$1 ?? domSurah);
                          final int ctxAyah =
                              onPage ? selAyah : (first?.$2 ?? 1);
                          QuranTafsirChatSheet.show(
                            context,
                            contextSurah: ctxSurah,
                            contextAyah: ctxAyah,
                          );
                        },
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.auto_awesome_rounded,
                              size: 13.5,
                              color: emerald,
                            ),
                            const SizedBox(width: 4),
                                Text(
                                  'Tafsir',
                                  style: TextStyle(
                                    color: emerald,
                                    fontSize: 10.8,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
              ],
            ),
          ),
        );
      },
    );
  }
}
