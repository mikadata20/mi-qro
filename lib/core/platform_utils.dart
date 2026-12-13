import 'dart:ui' as ui;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Detected or selected device form factor driving responsive layouts & input ergonomics.
enum DeviceFormFactor { phone, tablet, pc, tv }

/// User preference for layout form factor (`auto` inspects device & screen geometry).
enum DeviceLayoutPreference { auto, phone, tablet, pc, tv }

/// User preference for Mushaf page spread mode when in landscape wide viewpaths.
enum MushafPageLayoutMode { auto, singlePage, twoPage }

/// Centralized viewport & form-factor tokens shared across Prayer Mode, Reading, Audio & Home.
@immutable
class DeviceLayoutMetrics {
  final DeviceFormFactor formFactor;
  final Size viewportSize;
  final List<ui.DisplayFeature> displayFeatures;

  const DeviceLayoutMetrics({
    required this.formFactor,
    required this.viewportSize,
    this.displayFeatures = const [],
  });

  bool get isPhone => formFactor == DeviceFormFactor.phone;
  bool get isTablet => formFactor == DeviceFormFactor.tablet;
  bool get isPc => formFactor == DeviceFormFactor.pc;
  bool get isTv => formFactor == DeviceFormFactor.tv;
  bool get isPcOrTv => isPc || isTv;
  bool get isWide => formFactor != DeviceFormFactor.phone;
  bool get isLandscape => viewportSize.width > viewportSize.height;
  bool get isViewportPortrait => viewportSize.height >= viewportSize.width;
  bool get isPortrait =>
      !isWide &&
      (viewportSize.height > viewportSize.width || viewportSize.width < 560);

  /// Vertical physical hinge or fold crease (Samsung Galaxy Z Fold, Huawei Mate X/XT,
  /// Pixel Fold, Oppo Find N, Surface Duo) when unfolded in book posture.
  ui.DisplayFeature? get verticalFoldFeature {
    for (final f in displayFeatures) {
      if (f.type == ui.DisplayFeatureType.hinge ||
          f.type == ui.DisplayFeatureType.fold) {
        final b = f.bounds;
        if (b.height >= b.width && b.height >= viewportSize.height * 0.5) {
          return f;
        }
      }
    }
    return null;
  }

  /// Physical hinge width in logical pixels (0 for seamless foldables like Z Fold / Mate X).
  double get verticalHingeWidth {
    final f = verticalFoldFeature;
    if (f == null) return 0.0;
    return f.bounds.width.clamp(0.0, 48.0);
  }

  /// True when running on an unfolded book-style foldable (e.g. Samsung Z Fold 673×841,
  /// Huawei Mate X 710×780) detected via vertical DisplayFeature or near-square wide screen.
  bool get isFoldableUnfolded {
    if (verticalFoldFeature != null && viewportSize.width >= 540) {
      return true;
    }
    if (viewportSize.width >= 600 && viewportSize.height >= 440) {
      final double aspect = viewportSize.width / viewportSize.height;
      return aspect >= 0.72;
    }
    return false;
  }

  /// Whether the screen is wide enough (or unfolded) to offer a 1-Page / 2-Page Mushaf toggle.
  bool get canToggleTwoPageMushaf =>
      verticalFoldFeature != null || viewportSize.width >= 580;

  /// Whether PC/TV adaptive menus (sidebar / top command dock) should be used.
  /// Always reverts to classic mobile/portrait navigation when height >= width.
  bool get useDesktopOrTvMenu =>
      isPcOrTv && !isViewportPortrait && viewportSize.width >= 840;

  /// Whether Mushaf should display 2 pages side-by-side (RTL book spread).
  /// Supports unfolded book-style foldables (Samsung Z Fold, Huawei Mate X/XT, Pixel Fold)
  /// even in near-square portrait-unfolded posture, plus tablet/PC/TV landscape.
  bool shouldShowTwoPageMushaf(MushafPageLayoutMode mode) {
    if (mode == MushafPageLayoutMode.singlePage) return false;
    if (mode == MushafPageLayoutMode.twoPage) {
      return canToggleTwoPageMushaf;
    }
    if (verticalFoldFeature != null && viewportSize.width >= 540) {
      return true;
    }
    if (isFoldableUnfolded) {
      return true;
    }
    if (!isViewportPortrait &&
        viewportSize.width >= 680 &&
        viewportSize.height >= 440) {
      return true;
    }
    return isPcOrTv && viewportSize.width >= 900 && viewportSize.height >= 440;
  }

  double get readingContentMaxWidth => switch (formFactor) {
        DeviceFormFactor.phone => double.infinity,
        DeviceFormFactor.tablet => 860.0,
        DeviceFormFactor.pc => 1120.0,
        DeviceFormFactor.tv => 1180.0,
      };

  double get homeContentMaxWidth => switch (formFactor) {
        DeviceFormFactor.phone => double.infinity,
        DeviceFormFactor.tablet => 780.0,
        DeviceFormFactor.pc => 1240.0,
        DeviceFormFactor.tv => 1280.0,
      };

  double get sheetMaxWidth => switch (formFactor) {
        DeviceFormFactor.phone => double.infinity,
        DeviceFormFactor.tablet => 580.0,
        DeviceFormFactor.pc => 620.0,
        DeviceFormFactor.tv => 720.0,
      };

  double get fontScaleMultiplier => switch (formFactor) {
        DeviceFormFactor.phone => 1.0,
        DeviceFormFactor.tablet => 1.14,
        DeviceFormFactor.pc => 1.18,
        DeviceFormFactor.tv => 1.34,
      };

  EdgeInsets get overscanPadding => isTv
      ? const EdgeInsets.symmetric(horizontal: 36, vertical: 18)
      : (isTablet
          ? const EdgeInsets.symmetric(horizontal: 20, vertical: 10)
          : EdgeInsets.zero);

  static DeviceLayoutMetrics of(
    BuildContext context, {
    DeviceLayoutPreference preference = DeviceLayoutPreference.auto,
  }) {
    return fromSize(
      MediaQuery.sizeOf(context),
      preference: preference,
      displayFeatures: MediaQuery.displayFeaturesOf(context),
    );
  }

  static DeviceLayoutMetrics fromSize(
    Size size, {
    DeviceLayoutPreference preference = DeviceLayoutPreference.auto,
    List<ui.DisplayFeature> displayFeatures = const [],
  }) {
    final DeviceFormFactor factor = switch (preference) {
      DeviceLayoutPreference.phone => DeviceFormFactor.phone,
      DeviceLayoutPreference.tablet => DeviceFormFactor.tablet,
      DeviceLayoutPreference.pc => DeviceFormFactor.pc,
      DeviceLayoutPreference.tv => DeviceFormFactor.tv,
      DeviceLayoutPreference.auto => PlatformCapabilities.detectFormFactor(size),
    };
    return DeviceLayoutMetrics(
      formFactor: factor,
      viewportSize: size,
      displayFeatures: displayFeatures,
    );
  }
}

/// Centralized platform detection and hardware capability abstraction.
/// Eliminates scattered `kIsWeb` and `defaultTargetPlatform` checks across the app.
abstract final class PlatformCapabilities {
  static const MethodChannel _lifecycleChannel =
      MethodChannel('com.ngabar.app/audio_lifecycle');

  /// Native Android TV / Leanback capabilities cached at startup.
  static bool isAndroidTv = false;
  static bool hasLeanbackFeature = false;
  static bool hasTouchscreen = true;
  static int androidSmallestWidthDp = 0;

  static Future<void> detectNativeDeviceInfo() async {
    if (!isAndroid) return;
    try {
      final info = await _lifecycleChannel
          .invokeMethod<Map<dynamic, dynamic>>('getDeviceFormFactorInfo');
      if (info != null) {
        isAndroidTv = info['isTv'] == true;
        hasLeanbackFeature = info['hasLeanback'] == true;
        hasTouchscreen = info['hasTouchscreen'] != false;
        final sw = info['smallestScreenWidthDp'];
        if (sw is int) androidSmallestWidthDp = sw;
      }
    } catch (_) {}
  }
  /// Whether the app is executing inside a web browser.
  static bool get isWeb => kIsWeb;

  /// Whether running on native Windows desktop.
  static bool get isWindows =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.windows;

  /// Whether running on native Android mobile/tablet.
  static bool get isAndroid =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  /// Whether running on native Apple iOS.
  static bool get isIOS =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;

  /// Whether running on any native desktop operating system (Windows, macOS, Linux).
  static bool get isDesktop =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.windows ||
          defaultTargetPlatform == TargetPlatform.macOS ||
          defaultTargetPlatform == TargetPlatform.linux);

  /// Whether running on native mobile (Android or iOS).
  static bool get isMobile =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  /// Whether the device supports dynamic high refresh rate switching (e.g. 120Hz on Android).
  static bool get supportsHighRefreshRate => isAndroid;

  /// Whether the platform utilizes MediaKit / LibVLC for native audio streaming.
  static bool get usesMediaKitAudio => isWindows;

  /// True when the native Android device reports tablet screen geometry (`sw >= 600dp`).
  static bool get isNativeTablet => isAndroid && androidSmallestWidthDp >= 600;

  /// Lock portrait at app launch only on phones; Tablets & Smart TVs stay orientation-free.
  static bool get shouldLockPortraitOnLaunch =>
      !isWeb && !isDesktop && !isAndroidTv && !isNativeTablet;

  /// Restores the baseline preferred orientation outside Prayer Mode.
  static Future<void> restoreDefaultAppOrientations() async {
    if (isWeb || isDesktop) return;
    if (shouldLockPortraitOnLaunch) {
      await SystemChrome.setPreferredOrientations([
        DeviceOrientation.portraitUp,
      ]);
    } else {
      await SystemChrome.setPreferredOrientations([
        DeviceOrientation.portraitUp,
        DeviceOrientation.landscapeLeft,
        DeviceOrientation.landscapeRight,
      ]);
    }
  }

  /// Automatically resolves whether the current viewport behaves as Phone, Tablet, PC, or Smart TV.
  static DeviceFormFactor detectFormFactor(Size size) {
    if (isAndroidTv) return DeviceFormFactor.tv;
    if (isAndroid && !hasTouchscreen && size.longestSide >= 700) {
      return DeviceFormFactor.tv;
    }
    if ((kIsWeb || isDesktop) && size.width >= 1000 && size.height >= 480) {
      return DeviceFormFactor.pc;
    }
    if (size.shortestSide >= 600 ||
        ((kIsWeb || isDesktop) && size.width >= 768)) {
      return DeviceFormFactor.tablet;
    }
    return DeviceFormFactor.phone;
  }
}

/// Shared tap + D-Pad/keyboard focusable wrapper for TV remotes & tablets.
/// Only renders a high-contrast focus ring during traditional (D-Pad/Tab) navigation
/// or when [alwaysShowFocusRing] is true, keeping touch interactions clean.
class AppFocusableAction extends StatefulWidget {
  final Widget child;
  final VoidCallback? onTap;
  final double borderRadius;
  final Color focusColor;
  final bool autofocus;
  final bool alwaysShowFocusRing;
  final EdgeInsetsGeometry? focusPadding;

  const AppFocusableAction({
    super.key,
    required this.child,
    this.onTap,
    this.borderRadius = 16.0,
    this.focusColor = const Color(0xFFFBBF24),
    this.autofocus = false,
    this.alwaysShowFocusRing = false,
    this.focusPadding,
  });

  @override
  State<AppFocusableAction> createState() => _AppFocusableActionState();
}

class _AppFocusableActionState extends State<AppFocusableAction> {
  bool _isFocused = false;
  bool _showHighlight = false;

  @override
  Widget build(BuildContext context) {
    final bool activeRing =
        _isFocused && (_showHighlight || widget.alwaysShowFocusRing);

    Widget content = AnimatedScale(
      scale: activeRing ? 1.05 : 1.0,
      duration: const Duration(milliseconds: 140),
      curve: Curves.easeOutCubic,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 140),
        padding: widget.focusPadding,
        foregroundDecoration: activeRing
            ? BoxDecoration(
                borderRadius: BorderRadius.circular(widget.borderRadius),
                border: Border.all(
                  color: widget.focusColor,
                  width: 2.6,
                ),
                boxShadow: [
                  BoxShadow(
                    color: widget.focusColor.withValues(alpha: 0.34),
                    blurRadius: 14,
                    spreadRadius: 1,
                  ),
                ],
              )
            : null,
        child: widget.child,
      ),
    );

    if (widget.onTap != null) {
      content = GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: content,
      );
    }

    return FocusableActionDetector(
      autofocus: widget.autofocus,
      enabled: widget.onTap != null,
      onFocusChange: (focused) {
        if (mounted && _isFocused != focused) {
          setState(() => _isFocused = focused);
        }
      },
      onShowFocusHighlight: (show) {
        if (mounted && _showHighlight != show) {
          setState(() => _showHighlight = show);
        }
      },
      actions: <Type, Action<Intent>>{
        ActivateIntent: CallbackAction<ActivateIntent>(
          onInvoke: (_) {
            widget.onTap?.call();
            return null;
          },
        ),
        ButtonActivateIntent: CallbackAction<ButtonActivateIntent>(
          onInvoke: (_) {
            widget.onTap?.call();
            return null;
          },
        ),
      },
      child: content,
    );
  }
}

/// AppModalRouteObserver
///
/// Reliably tracks the presence of modal dialogs, bottom sheets, and popup routes
/// on the Flutter Navigator.
///
/// In Flutter, modal bottom sheets and dialogs are non-opaque ([PopupRoute]),
/// which means Flutter NEVER drives [ModalRoute.secondaryAnimation] on underlying routes.
/// This observer directly intercepts route pushes and pops, providing an instant,
/// zero-overhead notification stream ([activeModalsNotifier]) to pause/resume
/// background ASR visual sync and waveform tickers during modal interactions.
class AppModalRouteObserver extends NavigatorObserver {
  AppModalRouteObserver._();
  static final AppModalRouteObserver instance = AppModalRouteObserver._();

  final ValueNotifier<int> _activeModalsCount = ValueNotifier<int>(0);

  /// ValueNotifier indicating whether any modal bottom sheet, dialog, or popup is open.
  final ValueNotifier<bool> activeModalsNotifier = ValueNotifier<bool>(false);

  /// Whether any modal is currently open.
  bool get isModalOpen => activeModalsNotifier.value;

  bool _isModal(Route<dynamic> route) => route is PopupRoute;

  void _update() {
    final bool open = _activeModalsCount.value > 0;
    if (activeModalsNotifier.value != open) {
      activeModalsNotifier.value = open;
    }
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    super.didPush(route, previousRoute);
    if (_isModal(route)) {
      _activeModalsCount.value++;
      _update();
    }
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    super.didPop(route, previousRoute);
    if (_isModal(route) && _activeModalsCount.value > 0) {
      if (route is TransitionRoute &&
          route.animation != null &&
          !route.animation!.isDismissed) {
        late final AnimationStatusListener statusListener;
        statusListener = (status) {
          if (status == AnimationStatus.dismissed) {
            route.animation?.removeStatusListener(statusListener);
            if (_activeModalsCount.value > 0) {
              _activeModalsCount.value--;
              _update();
            }
          }
        };
        route.animation!.addStatusListener(statusListener);
      } else {
        _activeModalsCount.value--;
        _update();
      }
    }
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    super.didRemove(route, previousRoute);
    if (_isModal(route) && _activeModalsCount.value > 0) {
      _activeModalsCount.value--;
      _update();
    }
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    super.didReplace(newRoute: newRoute, oldRoute: oldRoute);
    if (oldRoute != null && _isModal(oldRoute) && _activeModalsCount.value > 0) {
      _activeModalsCount.value--;
    }
    if (newRoute != null && _isModal(newRoute)) {
      _activeModalsCount.value++;
    }
    _update();
  }
}

