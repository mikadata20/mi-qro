import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import '../../../core/app_flavor.dart';
import '../../../core/app_state.dart';
import '../../../core/platform_utils.dart';

// ══════════════════════════════════════════════════════════════════════════════
// 1. DESIGN TOKENS
// ══════════════════════════════════════════════════════════════════════════════

/// Centralized Design Tokens for all dialogs, modal sheets, and popups.
abstract final class DialogTokens {
  // ── Radii ──
  static const double dialogRadius = 26.0;
  static const double sheetRadius = 28.0;
  static const double handleRadius = 2.0;
  static const double cardRadius = 18.0;
  static const double buttonRadius = 12.0;
  static const double pillRadius = 12.0;

  // ── Handle Dimensions ──
  static const double handleWidth = 44.0;
  static const double handleHeight = 4.0;

  // ── Insets & Sizing ──
  static const double defaultDialogMaxWidth = 400.0;
  static const double defaultSheetMaxHeightFactor = 0.85;
  static const EdgeInsets dialogInsetPadding =
      EdgeInsets.symmetric(horizontal: 24, vertical: 24);
  static const EdgeInsets dialogContentPadding = EdgeInsets.all(22);

  // ── Barrier Dimming ──
  static final Color barrierColor = Colors.black.withValues(alpha: 0.54);

  // ── Borders ──
  static BorderSide borderSide(ThemeColors c, bool isDark) => BorderSide(
        color: isDark
            ? Colors.white.withValues(alpha: 0.12)
            : c.border.withValues(alpha: 0.28),
        width: 1.0,
      );

  static BorderSide sheetBorderSide(ThemeColors c, bool isDark) => BorderSide(
        color: isDark
            ? c.border.withValues(alpha: 0.35)
            : c.border.withValues(alpha: 0.70),
        width: 1.0,
      );

  // ── Elevation Shadows ──
  static List<BoxShadow> dialogShadow(bool isDark) => [
        BoxShadow(
          color: Colors.black.withValues(alpha: isDark ? 0.38 : 0.08),
          blurRadius: 18,
          offset: const Offset(0, 6),
        ),
      ];

  static List<BoxShadow> sheetShadow(bool isDark) => [
        BoxShadow(
          color: Colors.black.withValues(alpha: isDark ? 0.35 : 0.08),
          blurRadius: 16,
          offset: const Offset(0, -4),
        ),
      ];

  /// Returns true when modal sheets should render as centered floating dialogs
  /// instead of bottom-edge sheets (wide viewports, tablets, PCs, and Smart TVs).
  static bool isWideModal(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    return size.width > 600 || AppState.instance.layoutMetrics(context).isPcOrTv;
  }

  /// Rounds all four corners for centered wide dialogs and top corners only on phones.
  static BorderRadius modalBorderRadius(
    BuildContext context, [
    double radius = sheetRadius,
  ]) {
    return isWideModal(context)
        ? BorderRadius.circular(radius)
        : BorderRadius.vertical(top: Radius.circular(radius));
  }
}

/// Presents a bottom sheet on compact phone screens and a centered floating
/// modal dialog on wider screens (Tablet, PC, Desktop, Smart TV).
Future<T?> showAdaptiveModalSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool isScrollControlled = true,
  Color? barrierColor,
  bool enableDrag = true,
  bool isDismissible = true,
  bool useRootNavigator = false,
  double? maxWidth,
  double clipRadius = DialogTokens.dialogRadius,
}) {
  final effectiveBarrier = barrierColor ?? DialogTokens.barrierColor;
  if (DialogTokens.isWideModal(context)) {
    return showDialog<T>(
      context: context,
      barrierColor: effectiveBarrier,
      barrierDismissible: isDismissible,
      useRootNavigator: useRootNavigator,
      builder: (ctx) {
        final layout = AppState.instance.layoutMetrics(ctx);
        final resolvedMaxW = maxWidth ?? layout.sheetMaxWidth;
        final viewBottom = MediaQuery.viewInsetsOf(ctx).bottom;
        return SafeArea(
          child: AnimatedPadding(
            duration: const Duration(milliseconds: 120),
            padding: EdgeInsets.fromLTRB(24, 20, 24, 20 + viewBottom),
            child: Center(
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: resolvedMaxW,
                  maxHeight: MediaQuery.sizeOf(ctx).height * 0.90,
                ),
                child: Material(
                  color: Colors.transparent,
                  borderRadius: BorderRadius.circular(clipRadius),
                  clipBehavior: Clip.antiAlias,
                  child: MediaQuery.removeViewInsets(
                    context: ctx,
                    removeBottom: true,
                    child: MediaQuery.removePadding(
                      context: ctx,
                      removeTop: true,
                      removeBottom: true,
                      child: builder(ctx),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: isScrollControlled,
    backgroundColor: Colors.transparent,
    barrierColor: effectiveBarrier,
    elevation: 0,
    enableDrag: enableDrag,
    isDismissible: isDismissible,
    useRootNavigator: useRootNavigator,
    builder: builder,
  );
}

// ══════════════════════════════════════════════════════════════════════════════
// 2. ATOMIC MICRO-COMPONENTS
// ══════════════════════════════════════════════════════════════════════════════

/// Standardized drag handle bar for bottom sheets.
class AppDragHandle extends StatelessWidget {
  final double width;
  final double height;
  final EdgeInsetsGeometry padding;

  const AppDragHandle({
    super.key,
    this.width = DialogTokens.handleWidth,
    this.height = DialogTokens.handleHeight,
    this.padding = const EdgeInsets.only(top: 14, bottom: 12),
  });

  @override
  Widget build(BuildContext context) {
    final app = AppState.instance;
    final c = app.colors;
    final isDark = app.isDarkMode;

    return Center(
      child: Padding(
        padding: padding,
        child: Container(
          width: width,
          height: height,
          decoration: BoxDecoration(
            color: isDark ? c.border.withValues(alpha: 0.8) : c.border,
            borderRadius: BorderRadius.circular(DialogTokens.handleRadius),
          ),
        ),
      ),
    );
  }
}

/// Standardized signature modal header for bottom sheets and dialogs.
/// Displays Title + Subtitle on start, optional extra actions, and a tactile Close (X) button on end.
class AppModalHeader extends StatelessWidget {
  final String title;
  final String? subtitle;
  final Widget? leading;
  final List<Widget>? actions;
  final VoidCallback? onClose;
  final bool showCloseButton;
  final EdgeInsetsGeometry padding;

  const AppModalHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.leading,
    this.actions,
    this.onClose,
    this.showCloseButton = true,
    this.padding = const EdgeInsets.symmetric(horizontal: 18, vertical: 4),
  });

  @override
  Widget build(BuildContext context) {
    final app = AppState.instance;
    final c = app.colors;
    final isAr = app.isArabic;

    return Padding(
      padding: padding,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          if (leading != null) ...[
            leading!,
            const SizedBox(width: 12),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    color: c.text,
                    fontSize: 16.5,
                    fontWeight: FontWeight.bold,
                    letterSpacing: isAr ? 0.0 : -0.2,
                  ),
                ),
                if (subtitle != null && subtitle!.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    subtitle!,
                    style: TextStyle(
                      color: c.muted,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (actions != null) ...actions!,
          if (showCloseButton)
            IconButton(
              tooltip: isAr ? 'إغلاق' : 'Close',
              visualDensity: VisualDensity.compact,
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
              onPressed: () {
                if (onClose != null) {
                  onClose!();
                } else if (Navigator.of(context).canPop()) {
                  Navigator.of(context).pop();
                }
              },
              icon: Icon(
                Icons.close_rounded,
                color: c.muted,
                size: 20,
              ),
            ),
        ],
      ),
    );
  }
}

/// Tactile button wrapper with spring scale press feedback.
class AppScaleButton extends StatefulWidget {
  final Widget child;
  final VoidCallback onTap;
  final double scaleDown;
  final Duration duration;

  const AppScaleButton({
    super.key,
    required this.child,
    required this.onTap,
    this.scaleDown = 0.96,
    this.duration = const Duration(milliseconds: 110),
  });

  @override
  State<AppScaleButton> createState() => _AppScaleButtonState();
}

class _AppScaleButtonState extends State<AppScaleButton> {
  bool _isDown = false;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => setState(() => _isDown = true),
      onTapUp: (_) => setState(() => _isDown = false),
      onTapCancel: () => setState(() => _isDown = false),
      onTap: () {
        widget.onTap();
      },
      child: AnimatedScale(
        scale: _isDown ? widget.scaleDown : 1.0,
        duration: widget.duration,
        curve: _isDown ? Curves.easeOutQuad : Curves.easeOutBack,
        child: widget.child,
      ),
    );
  }
}

/// Ultra-smooth segmented pill selector used across sheets and dialogs.
class AppSegmentedPillSelector extends StatelessWidget {
  final List<String> labels;
  final List<IconData>? icons;
  final int selected;
  final ThemeColors c;
  final ValueChanged<int> onSelected;
  final double height;

  const AppSegmentedPillSelector({
    super.key,
    required this.labels,
    this.icons,
    required this.selected,
    required this.c,
    required this.onSelected,
    this.height = 38.0,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = AppState.instance.isDarkMode;

    return Container(
      height: height,
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: isDark
            ? Colors.white.withValues(alpha: 0.05)
            : Colors.black.withValues(alpha: 0.04),
        borderRadius: BorderRadius.circular(DialogTokens.pillRadius),
        border: Border.all(
          color: isDark
              ? Colors.white.withValues(alpha: 0.08)
              : Colors.black.withValues(alpha: 0.06),
          width: 0.8,
        ),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final pillWidth = constraints.maxWidth / labels.length;

          return Stack(
            children: [
              AnimatedPositioned(
                duration: const Duration(milliseconds: 220),
                curve: Curves.easeOutCubic,
                left: Directionality.of(context) == TextDirection.ltr
                    ? selected * pillWidth
                    : (labels.length - 1 - selected) * pillWidth,
                top: 0,
                bottom: 0,
                width: pillWidth,
                child: Container(
                  decoration: BoxDecoration(
                    color: isDark ? const Color(0xFF22293F) : Colors.white,
                    borderRadius: BorderRadius.circular(DialogTokens.pillRadius - 2),
                    border: Border.all(
                      color: isDark
                          ? Colors.white.withValues(alpha: 0.12)
                          : Colors.black.withValues(alpha: 0.06),
                      width: 0.8,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: isDark ? 0.30 : 0.06),
                        blurRadius: 4,
                        offset: const Offset(0, 1),
                      ),
                    ],
                  ),
                ),
              ),
              Row(
                children: List.generate(labels.length, (i) {
                  final isSel = i == selected;
                  final activeColor = isDark
                      ? const Color(0xFF10B981)
                      : const Color(0xFF059669);

                  return Expanded(
                    child: GestureDetector(
                      onTap: () {
                        onSelected(i);
                      },
                      behavior: HitTestBehavior.opaque,
                      child: Center(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                if (icons != null && i < icons!.length) ...[
                                  Icon(
                                    icons![i],
                                    size: 16,
                                    color: isSel ? activeColor : c.muted,
                                  ),
                                  const SizedBox(width: 6),
                                ],
                                AnimatedDefaultTextStyle(
                                  duration: const Duration(milliseconds: 180),
                                  style: TextStyle(
                                    color: isSel ? activeColor : c.muted,
                                    fontSize: 13,
                                    fontWeight: isSel ? FontWeight.w700 : FontWeight.w500,
                                  ),
                                  child: Text(labels[i]),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  );
                }),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// Shared 3-way view switcher across reading Al-Qur'an and Majlis sessions:
/// Verse List <-> Mushaf Page <-> Mode Prayer (teleprompter without Rakaat UI).
class QuranReadingViewSelector extends StatelessWidget {
  final ThemeColors c;
  final bool popOnPrayerSelect;
  final bool popOnMushafOrListSelect;
  final VoidCallback? onChanged;

  const QuranReadingViewSelector({
    super.key,
    required this.c,
    this.popOnPrayerSelect = true,
    this.popOnMushafOrListSelect = false,
    this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final app = AppState.instance;
    final bool isId = app.isIndonesian;
    final bool isAr = app.isArabic;

    return ListenableBuilder(
      listenable: Listenable.merge([
        app.mushafModeNotifier,
        app.prayerModeNotifier,
      ]),
      builder: (context, _) {
        final bool hidePrayerMode =
            AppFlavorConfig.current.flavor == AppFlavor.mihafiz;
        final int selected = (!hidePrayerMode && app.isPrayerMode)
            ? 2
            : (app.isMushafMode ? 1 : 0);
        return AppSegmentedPillSelector(
          icons: hidePrayerMode
              ? const [
                  Icons.format_list_bulleted_rounded,
                  Icons.auto_stories_rounded,
                ]
              : const [
                  Icons.format_list_bulleted_rounded,
                  Icons.auto_stories_rounded,
                  Icons.center_focus_strong_rounded,
                ],
          labels: hidePrayerMode
              ? (isAr
                  ? const ['الآيات', 'المصحف']
                  : (isId
                      ? const ['Daftar Ayat', 'Mushaf']
                      : const ['Verse List', 'Mushaf']))
              : (isAr
                  ? const ['الآيات', 'المصحف', 'التركيز']
                  : (isId
                      ? const ['Daftar Ayat', 'Mushaf', 'Mode Prayer']
                      : const ['Verse List', 'Mushaf', 'Prayer View'])),
          selected: selected,
          c: c,
          onSelected: (i) {
            if (!hidePrayerMode && i == 2) {
              if (popOnPrayerSelect && Navigator.of(context).canPop()) {
                Navigator.of(context).pop();
              }
              app.setPrayerMode(true, fromPrayerMenu: false);
            } else {
              final bool enableMushaf = (i == 1);
              if (app.isPrayerMode) {
                app.switchPrayerToMushaf(enableMushaf: enableMushaf);
              } else if (app.isMushafMode != enableMushaf) {
                app.setMushafMode(enableMushaf);
              }
              if (popOnMushafOrListSelect && Navigator.of(context).canPop()) {
                Navigator.of(context).pop();
              }
            }
            onChanged?.call();
          },
        );
      },
    );
  }
}

/// Reusable Hero Icon badge displayed prominently at the top of dialogs.
class AppDialogHeroIcon extends StatelessWidget {
  final IconData icon;
  final Color? color;
  final double iconSize;
  final double padding;
  final bool isCircle;

  const AppDialogHeroIcon({
    super.key,
    required this.icon,
    this.color,
    this.iconSize = 32,
    this.padding = 16,
    this.isCircle = true,
  });

  @override
  Widget build(BuildContext context) {
    final app = AppState.instance;
    final c = app.colors;
    final isDark = app.isDarkMode;
    final tint = color ?? c.primary;

    return Container(
      padding: EdgeInsets.all(padding),
      decoration: BoxDecoration(
        color: tint.withValues(alpha: isDark ? 0.14 : 0.09),
        shape: isCircle ? BoxShape.circle : BoxShape.rectangle,
        borderRadius: isCircle ? null : BorderRadius.circular(16),
        border: Border.all(
          color: tint.withValues(alpha: isDark ? 0.28 : 0.20),
          width: 1,
        ),
      ),
      child: Icon(
        icon,
        color: tint,
        size: iconSize,
      ),
    );
  }
}

/// Subtle informative banner used across dialogs to highlight tips or caveats.
class AppDialogInfoBanner extends StatelessWidget {
  final String text;
  final IconData? icon;
  final Color? accentColor;
  final TextAlign textAlign;

  const AppDialogInfoBanner({
    super.key,
    required this.text,
    this.icon,
    this.accentColor,
    this.textAlign = TextAlign.center,
  });

  @override
  Widget build(BuildContext context) {
    final app = AppState.instance;
    final c = app.colors;
    final isDark = app.isDarkMode;
    final accent = accentColor ?? c.primary;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: isDark ? 0.08 : 0.06),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: accent.withValues(alpha: isDark ? 0.22 : 0.15),
          width: 0.8,
        ),
      ),
      child: icon != null
          ? Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 16, color: accent),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    text,
                    textAlign: textAlign,
                    style: TextStyle(
                      color: accent,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      height: 1.35,
                    ),
                  ),
                ),
              ],
            )
          : Text(
              text,
              textAlign: textAlign,
              style: TextStyle(
                color: accent,
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                height: 1.35,
              ),
            ),
    );
  }
}

/// Action item specification for [AppDialogActionButtons].
class AppDialogActionItem {
  final String label;
  final VoidCallback onPressed;
  final bool isDestructive;
  final bool isLoading;

  const AppDialogActionItem({
    required this.label,
    required this.onPressed,
    this.isDestructive = false,
    this.isLoading = false,
  });
}

/// Unified dialog action button row (Primary + Optional Secondary).
class AppDialogActionButtons extends StatelessWidget {
  final AppDialogActionItem primary;
  final AppDialogActionItem? secondary;

  const AppDialogActionButtons({
    super.key,
    required this.primary,
    this.secondary,
  });

  @override
  Widget build(BuildContext context) {
    final app = AppState.instance;
    final c = app.colors;

    final primaryBtn = ElevatedButton(
      onPressed: primary.isLoading
          ? null
          : () {
              primary.onPressed();
            },
      style: ElevatedButton.styleFrom(
        backgroundColor: primary.isDestructive ? c.red : c.primary,
        foregroundColor: Colors.white,
        elevation: 0,
        padding: const EdgeInsets.symmetric(vertical: 13),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(DialogTokens.buttonRadius),
        ),
      ),
      child: primary.isLoading
          ? const SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
              ),
            )
          : Text(
              primary.label,
              style: const TextStyle(
                fontSize: 15.5,
                fontWeight: FontWeight.bold,
              ),
            ),
    );

    if (secondary == null) {
      return SizedBox(
        width: double.infinity,
        child: primaryBtn,
      );
    }

    final secondaryBtn = TextButton(
      onPressed: secondary!.isLoading
          ? null
          : () {
              secondary!.onPressed();
            },
      style: TextButton.styleFrom(
        padding: const EdgeInsets.symmetric(vertical: 13),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(DialogTokens.buttonRadius),
        ),
      ),
      child: Text(
        secondary!.label,
        style: TextStyle(
          color: c.muted,
          fontSize: 15,
          fontWeight: FontWeight.w600,
        ),
      ),
    );

    return Row(
      children: [
        Expanded(child: secondaryBtn),
        const SizedBox(width: 12),
        Expanded(child: primaryBtn),
      ],
    );
  }
}

// ══════════════════════════════════════════════════════════════════════════════
// 3. BASE DIALOG SHELL (Centered Modal)
// ══════════════════════════════════════════════════════════════════════════════

typedef AppDialogContentBuilder = Widget Function(
  BuildContext context,
  ThemeColors colors,
  bool isArabic,
  bool isDark,
);

/// Standardized, theme-reactive modal dialog shell for Natlu.
class AppDialog extends StatelessWidget {
  final Widget? heroIcon;
  final String? title;
  final String? subtitle;
  final Widget? banner;
  final Widget? content;
  final AppDialogContentBuilder? contentBuilder;
  final Widget? topTrailing;
  final AppDialogActionItem? primaryAction;
  final AppDialogActionItem? secondaryAction;
  final Widget? customActions;
  final double maxWidth;
  final double? maxHeight;
  final EdgeInsetsGeometry padding;
  final bool scrollable;

  const AppDialog({
    super.key,
    this.heroIcon,
    this.title,
    this.subtitle,
    this.banner,
    this.content,
    this.contentBuilder,
    this.topTrailing,
    this.primaryAction,
    this.secondaryAction,
    this.customActions,
    this.maxWidth = DialogTokens.defaultDialogMaxWidth,
    this.maxHeight,
    this.padding = DialogTokens.dialogContentPadding,
    this.scrollable = false,
  });

  @override
  Widget build(BuildContext context) {
    final app = AppState.instance;

    return RepaintBoundary(
      child: ListenableBuilder(
        listenable: Listenable.merge([app.themeNotifier, app.languageNotifier]),
        builder: (context, _) {
          final c = app.colors;
          final isAr = app.isArabic;
          final isDark = app.isDarkMode;

          final effectiveContent = contentBuilder != null
              ? contentBuilder!(context, c, isAr, isDark)
              : content;

          final Widget dialogContent = Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (topTrailing != null) ...[
                Align(
                  alignment: AlignmentDirectional.topEnd,
                  child: topTrailing!,
                ),
                const SizedBox(height: 6),
              ],
              if (heroIcon != null) ...[
                Center(child: heroIcon!),
                const SizedBox(height: 16),
              ],
              if (title != null) ...[
                Text(
                  title!,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: c.text,
                    fontSize: 18.5,
                    fontWeight: FontWeight.bold,
                    letterSpacing: isAr ? 0.0 : -0.3,
                    height: isAr ? 1.3 : 1.2,
                  ),
                ),
                if (subtitle != null || banner != null || effectiveContent != null)
                  const SizedBox(height: 10),
              ],
              if (subtitle != null) ...[
                Text(
                  subtitle!,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: c.muted,
                    fontSize: 14.5,
                    height: 1.5,
                  ),
                ),
                if (banner != null || effectiveContent != null)
                  const SizedBox(height: 14),
              ],
              if (banner != null) ...[
                banner!,
                if (effectiveContent != null) const SizedBox(height: 16),
              ],
              if (effectiveContent != null) ...[
                if (scrollable)
                  Flexible(
                    child: SingleChildScrollView(
                      physics: const BouncingScrollPhysics(),
                      child: effectiveContent,
                    ),
                  )
                else
                  effectiveContent,
              ],
              if (customActions != null) ...[
                const SizedBox(height: 22),
                customActions!,
              ] else if (primaryAction != null) ...[
                const SizedBox(height: 22),
                AppDialogActionButtons(
                  primary: primaryAction!,
                  secondary: secondaryAction,
                ),
              ],
            ],
          );

          return Directionality(
            textDirection: isAr ? TextDirection.rtl : TextDirection.ltr,
            child: Dialog(
              backgroundColor: Colors.transparent,
              elevation: 0,
              insetPadding: DialogTokens.dialogInsetPadding,
              child: Container(
                constraints: BoxConstraints(
                  maxWidth: maxWidth,
                  maxHeight: maxHeight ?? double.infinity,
                ),
                decoration: BoxDecoration(
                  color: c.surface,
                  borderRadius: BorderRadius.circular(DialogTokens.dialogRadius),
                  border: Border.fromBorderSide(DialogTokens.borderSide(c, isDark)),
                  boxShadow: DialogTokens.dialogShadow(isDark),
                ),
                padding: padding,
                child: dialogContent,
              ),
            ),
          );
        },
      ),
    );
  }
}

// ══════════════════════════════════════════════════════════════════════════════
// 4. BASE BOTTOM SHEET SHELL
// ══════════════════════════════════════════════════════════════════════════════

typedef AppBottomSheetContentBuilder = Widget Function(
  BuildContext context,
  ThemeColors colors,
  bool isArabic,
  bool isDark,
);

/// Standardized, theme-reactive modal bottom sheet shell for Natlu.
class AppBottomSheet extends StatelessWidget {
  final Widget? child;
  final AppBottomSheetContentBuilder? builder;
  final Widget? header;
  final AppBottomSheetContentBuilder? headerBuilder;
  final double maxHeightFactor;
  final bool isFixed;
  final bool showHandle;
  final EdgeInsetsGeometry padding;
  final Listenable? extraListenable;

  const AppBottomSheet({
    super.key,
    this.child,
    this.builder,
    this.header,
    this.headerBuilder,
    this.maxHeightFactor = DialogTokens.defaultSheetMaxHeightFactor,
    this.isFixed = false,
    this.showHandle = true,
    this.padding = EdgeInsets.zero,
    this.extraListenable,
  }) : assert(child != null || builder != null, 'Provide either child or builder');

  @override
  Widget build(BuildContext context) {
    final app = AppState.instance;

    final listenables = extraListenable != null
        ? [
            app.themeNotifier,
            app.languageNotifier,
            app.deviceLayoutNotifier,
            extraListenable!,
          ]
        : [
            app.themeNotifier,
            app.languageNotifier,
            app.deviceLayoutNotifier,
          ];

    return RepaintBoundary(
      child: ListenableBuilder(
        listenable: Listenable.merge(listenables),
        builder: (context, _) {
          final c = app.colors;
          final isAr = app.isArabic;
          final isDark = app.isDarkMode;
          final screenHeight = MediaQuery.sizeOf(context).height;
          final layout = app.layoutMetrics(context);
          final asCenteredDialog = DialogTokens.isWideModal(context);

          final effectiveHeader = headerBuilder != null
              ? headerBuilder!(context, c, isAr, isDark)
              : header;

          final effectiveChild = builder != null
              ? builder!(context, c, isAr, isDark)
              : child!;

          return Directionality(
            textDirection: isAr ? TextDirection.rtl : TextDirection.ltr,
            child: Align(
              alignment:
                  asCenteredDialog ? Alignment.center : Alignment.bottomCenter,
              heightFactor: 1.0,
              child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: layout.sheetMaxWidth),
                child: Padding(
                  padding: EdgeInsets.only(
                    bottom: asCenteredDialog
                        ? 0.0
                        : MediaQuery.viewInsetsOf(context).bottom,
                  ),
                  child: Container(
                    height: isFixed ? screenHeight * maxHeightFactor : null,
                    constraints: isFixed
                        ? null
                        : BoxConstraints(
                            maxHeight: screenHeight * maxHeightFactor,
                          ),
                    decoration: BoxDecoration(
                      color: c.surface,
                      borderRadius: asCenteredDialog
                          ? BorderRadius.circular(DialogTokens.dialogRadius)
                          : const BorderRadius.vertical(
                              top: Radius.circular(DialogTokens.sheetRadius),
                            ),
                      border: Border.fromBorderSide(
                        asCenteredDialog
                            ? DialogTokens.borderSide(c, isDark)
                            : DialogTokens.sheetBorderSide(c, isDark),
                      ),
                      boxShadow: asCenteredDialog
                          ? DialogTokens.dialogShadow(isDark)
                          : DialogTokens.sheetShadow(isDark),
                    ),
                    child: Material(
                      color: Colors.transparent,
                      child: SafeArea(
                        top: false,
                        bottom: !asCenteredDialog,
                        child: isFixed
                            ? Column(
                                children: [
                                  if (showHandle && !asCenteredDialog)
                                    const AppDragHandle()
                                  else if (asCenteredDialog)
                                    const SizedBox(height: 14),
                                  if (effectiveHeader != null) effectiveHeader,
                                  Expanded(
                                    child: Padding(
                                      padding: padding,
                                      child: effectiveChild,
                                    ),
                                  ),
                                ],
                              )
                            : Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  if (showHandle && !asCenteredDialog)
                                    const AppDragHandle()
                                  else if (asCenteredDialog)
                                    const SizedBox(height: 14),
                                  if (effectiveHeader != null) effectiveHeader,
                                  Flexible(
                                    child: Padding(
                                      padding: padding,
                                      child: effectiveChild,
                                    ),
                                  ),
                                ],
                              ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// Shared labels for resolved/preferred device layout modes.
String deviceLayoutPreferenceLabel(
  DeviceLayoutPreference pref,
  BuildContext context, {
  required bool isId,
}) {
  final autoResolved = PlatformCapabilities.detectFormFactor(
    MediaQuery.sizeOf(context),
  );
  String factorName(DeviceFormFactor f) => switch (f) {
        DeviceFormFactor.phone => isId ? 'HP' : 'Phone',
        DeviceFormFactor.tablet => 'Tablet',
        DeviceFormFactor.pc => 'PC',
        DeviceFormFactor.tv => 'Smart TV',
      };
  return switch (pref) {
    DeviceLayoutPreference.auto =>
      '${isId ? "Otomatis" : "Auto"} (${factorName(autoResolved)})',
    DeviceLayoutPreference.phone => isId ? 'Mode HP' : 'Phone Layout',
    DeviceLayoutPreference.tablet => isId ? 'Mode Tablet' : 'Tablet Layout',
    DeviceLayoutPreference.pc => isId ? 'Mode PC' : 'PC Layout',
    DeviceLayoutPreference.tv => isId ? 'Mode Smart TV' : 'Smart TV Layout',
  };
}

/// Returns concise localized label for Mushaf page spread mode.
String mushafPageLayoutLabel(
  MushafPageLayoutMode mode,
  BuildContext context, {
  required bool isId,
}) {
  final layout = AppState.instance.layoutMetrics(context);
  final bool autoTwoPage =
      layout.shouldShowTwoPageMushaf(MushafPageLayoutMode.auto);
  return switch (mode) {
    MushafPageLayoutMode.auto => isId
        ? 'Otomatis (${autoTwoPage ? "2 Hal." : "1 Hal."})'
        : 'Auto (${autoTwoPage ? "2 Pages" : "1 Page"})',
    MushafPageLayoutMode.singlePage => isId ? '1 Halaman' : '1 Page',
    MushafPageLayoutMode.twoPage => isId ? '2 Halaman' : '2 Pages',
  };
}

class _SheetPickerOption<T> {
  final T value;
  final IconData icon;
  final String title;
  final String subtitle;

  const _SheetPickerOption({
    required this.value,
    required this.icon,
    required this.title,
    required this.subtitle,
  });
}

Future<void> _showSegmentedOptionPickerSheet<T>({
  required BuildContext context,
  required IconData headerIcon,
  required String title,
  required ValueListenable<T> listenable,
  required List<_SheetPickerOption<T>> options,
  required ValueChanged<T> onSelected,
  bool? forceDark,
}) {
  final app = AppState.instance;
  final bool dark = forceDark ?? app.isDarkMode;
  final Color bg = dark ? const Color(0xFF14181D) : Colors.white;
  final Color fg = dark ? Colors.white : const Color(0xFF111827);
  final Color muted = dark ? Colors.white60 : Colors.black54;
  const Color emerald = Color(0xFF10B981);

  return showAdaptiveModalSheet<void>(
    context: context,
    clipRadius: 22,
    builder: (ctx) {
      final maxW = app.layoutMetrics(ctx).sheetMaxWidth;
      final asCenteredDialog = DialogTokens.isWideModal(ctx);
      return Align(
        alignment:
            asCenteredDialog ? Alignment.center : Alignment.bottomCenter,
        heightFactor: 1.0,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxW),
          child: Container(
            decoration: BoxDecoration(
              color: bg,
              borderRadius: DialogTokens.modalBorderRadius(ctx, 22),
              border: Border.all(
                color: dark ? Colors.white12 : Colors.black12,
              ),
            ),
            child: SafeArea(
              top: false,
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                child: ValueListenableBuilder<T>(
                  valueListenable: listenable,
                  builder: (_, currentValue, __) {
                    return Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(headerIcon, color: emerald, size: 20),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                title,
                                style: TextStyle(
                                  color: fg,
                                  fontSize: 16,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                            IconButton(
                              icon: Icon(Icons.close_rounded, color: muted),
                              onPressed: () => Navigator.pop(ctx),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        for (final opt in options)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 6),
                            child: AppFocusableAction(
                              borderRadius: 14,
                              onTap: () {
                                onSelected(opt.value);
                                Navigator.pop(ctx);
                              },
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 10,
                                ),
                                decoration: BoxDecoration(
                                  color: currentValue == opt.value
                                      ? emerald.withValues(alpha: 0.14)
                                      : (dark
                                          ? Colors.white.withValues(alpha: 0.04)
                                          : Colors.black
                                              .withValues(alpha: 0.03)),
                                  borderRadius: BorderRadius.circular(14),
                                  border: Border.all(
                                    color: currentValue == opt.value
                                        ? emerald.withValues(alpha: 0.65)
                                        : (dark
                                            ? Colors.white10
                                            : Colors.black12),
                                  ),
                                ),
                                child: Row(
                                  children: [
                                    Icon(
                                      opt.icon,
                                      size: 22,
                                      color: currentValue == opt.value
                                          ? emerald
                                          : muted,
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            opt.title,
                                            style: TextStyle(
                                              color: fg,
                                              fontSize: 13.5,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                          Text(
                                            opt.subtitle,
                                            style: TextStyle(
                                              color: muted,
                                              fontSize: 11.5,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    if (currentValue == opt.value)
                                      const Icon(
                                        Icons.check_circle_rounded,
                                        color: emerald,
                                        size: 20,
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
              ),
            ),
          ),
        ),
      );
    },
  );
}

/// Shows a shared picker sheet to switch between Auto, Phone, Tablet, PC, and Smart TV layouts.
Future<void> showDeviceLayoutPickerSheet(
  BuildContext context, {
  bool? forceDark,
}) {
  final app = AppState.instance;
  final bool isId = app.isIndonesian;

  final autoFactor =
      PlatformCapabilities.detectFormFactor(MediaQuery.sizeOf(context));
  final autoLabel = switch (autoFactor) {
    DeviceFormFactor.phone => isId ? 'HP' : 'Phone',
    DeviceFormFactor.tablet => 'Tablet',
    DeviceFormFactor.pc => 'PC',
    DeviceFormFactor.tv => 'Smart TV',
  };

  final options = [
    _SheetPickerOption<DeviceLayoutPreference>(
      value: DeviceLayoutPreference.auto,
      icon: Icons.auto_awesome_rounded,
      title: isId ? 'Otomatis (Sesuai Perangkat)' : 'Auto (Match Device)',
      subtitle: isId
          ? 'Terdeteksi saat ini: $autoLabel'
          : 'Currently detected: $autoLabel',
    ),
    _SheetPickerOption<DeviceLayoutPreference>(
      value: DeviceLayoutPreference.phone,
      icon: Icons.smartphone_rounded,
      title: isId ? 'Tampilan HP' : 'Phone Layout',
      subtitle: isId
          ? 'Tata letak ringkas untuk genggaman tangan'
          : 'Compact layout for handheld phones',
    ),
    _SheetPickerOption<DeviceLayoutPreference>(
      value: DeviceLayoutPreference.tablet,
      icon: Icons.tablet_android_rounded,
      title: isId ? 'Tampilan Tablet' : 'Tablet Layout',
      subtitle: isId
          ? 'Kanvas lebar nyaman dengan huruf lebih besar'
          : 'Balanced wide canvas with larger typography',
    ),
    _SheetPickerOption<DeviceLayoutPreference>(
      value: DeviceLayoutPreference.pc,
      icon: Icons.computer_rounded,
      title: isId ? 'Tampilan PC / Laptop' : 'PC / Laptop Layout',
      subtitle: isId
          ? 'Sidebar/toolbar desktop & Mushaf 2 halaman (landscape)'
          : 'Desktop sidebar/toolbar & 2-page Mushaf (landscape)',
    ),
    _SheetPickerOption<DeviceLayoutPreference>(
      value: DeviceLayoutPreference.tv,
      icon: Icons.tv_rounded,
      title: isId ? 'Tampilan Smart TV' : 'Smart TV Layout',
      subtitle: isId
          ? 'Huruf ekstra besar, fokus D-Pad remote & Mushaf 2 halaman'
          : 'Extra-large 10-foot UI, D-Pad focus & 2-page Mushaf',
    ),
  ];

  return _showSegmentedOptionPickerSheet<DeviceLayoutPreference>(
    context: context,
    headerIcon: Icons.devices_rounded,
    title: isId ? 'Tampilan Layar Perangkat' : 'Device Screen Layout',
    listenable: app.deviceLayoutNotifier,
    options: options,
    onSelected: app.setDeviceLayoutPreference,
    forceDark: forceDark,
  );
}

/// Shows picker sheet for Mushaf 1-page vs 2-page RTL book spread mode.
Future<void> showMushafPageLayoutPickerSheet(
  BuildContext context, {
  bool? forceDark,
}) {
  final app = AppState.instance;
  final bool isId = app.isIndonesian;

  final options = [
    _SheetPickerOption<MushafPageLayoutMode>(
      value: MushafPageLayoutMode.auto,
      icon: Icons.auto_awesome_rounded,
      title: isId
          ? 'Otomatis (2 Halaman di PC/TV)'
          : 'Auto (2 Pages on PC/TV)',
      subtitle: isId
          ? '2 halaman terbuka di PC & TV landscape; 1 halaman saat portrait/HP'
          : '2-page book spread on PC & TV landscape; 1-page in portrait/phone',
    ),
    _SheetPickerOption<MushafPageLayoutMode>(
      value: MushafPageLayoutMode.twoPage,
      icon: Icons.menu_book_rounded,
      title: isId ? 'Selalu 2 Halaman (Landscape)' : 'Always 2 Pages (Landscape)',
      subtitle: isId
          ? 'Dua halaman berdampingan kanan-kiri (kembali 1 hal. jika portrait)'
          : 'Open book spread side-by-side (reverts to 1 page in portrait)',
    ),
    _SheetPickerOption<MushafPageLayoutMode>(
      value: MushafPageLayoutMode.singlePage,
      icon: Icons.article_rounded,
      title: isId ? 'Selalu 1 Halaman' : 'Always 1 Page',
      subtitle: isId
          ? 'Tampilkan satu halaman penuh untuk ukuran teks maksimal'
          : 'Single full-height page for largest Arabic calligraphy',
    ),
  ];

  return _showSegmentedOptionPickerSheet<MushafPageLayoutMode>(
    context: context,
    headerIcon: Icons.chrome_reader_mode_rounded,
    title: isId ? 'Tampilan Halaman Mushaf' : 'Mushaf Page Spread',
    listenable: app.mushafPageLayoutNotifier,
    options: options,
    onSelected: app.setMushafPageLayoutMode,
    forceDark: forceDark,
  );
}

