import 'dart:async';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../../audio/camcorder_sound_helper.dart';
import '../../../audio/murojaah_audio_mode_sheet.dart';
import '../../../audio/pitch_maqam_sheet.dart';
import '../../../audio/quran_download_service.dart';
import '../../../audio/quran_audio_service.dart';
import '../../../audio/screen_recording_service.dart';
import '../../../core/app_flavor.dart';
import '../../../core/app_state.dart';
import '../../../core/dev_admin_service.dart';
import '../../../core/highlighting_controller.dart';
import '../../../core/platform_utils.dart';
import '../../../core/subscription_service.dart';
import '../../../core/prayer_ring_remote_service.dart';
import '../../../core/quran_translation_service.dart';
import '../../../core/tv_voice_remote_service.dart';
import '../../../core/wearable_control_service.dart';
import 'app_language_sheet.dart';
import 'dev_admin_sheet.dart';
import 'dialog_service.dart';
import 'prayer_ring_remote_sheet.dart';
import 'subscription_paywall_sheet.dart';
import 'translation_language_sheet.dart';
import '../quran_widget_setup_sheet.dart';

// ══════════════════════════════════════════════════════════════════════════════
// 1. SETTINGS TILE & DIVIDER
// ══════════════════════════════════════════════════════════════════════════════

/// Thin flush separator line for grouped lists.
class SettingDivider extends StatelessWidget {
  final ThemeColors c;
  const SettingDivider({super.key, required this.c});

  @override
  Widget build(BuildContext context) {
    final isDark = AppState.instance.isDarkMode;
    return Container(
      height: 1,
      margin: const EdgeInsetsDirectional.only(start: 56, end: 16),
      color: isDark
          ? Colors.white.withValues(alpha: 0.06)
          : Colors.black.withValues(alpha: 0.05),
    );
  }
}

/// Minimalist setting row tile that handles trailing controls and sub-sliders.
class SettingTile extends StatelessWidget {
  final IconData? icon;
  final Widget? iconWidget;
  final String title;
  final ThemeColors c;
  final Widget? trailing;
  final Widget? bottom;
  final Widget? badge;
  final String? subtitle;
  final double? trailingWidth;
  final VoidCallback? onTap;

  const SettingTile({
    super.key,
    this.icon,
    this.iconWidget,
    required this.title,
    required this.c,
    this.subtitle,
    this.trailing,
    this.bottom,
    this.badge,
    this.trailingWidth,
    this.onTap,
  }) : assert(icon != null || iconWidget != null,
            'Either icon or iconWidget must be provided');

  @override
  Widget build(BuildContext context) {
    final isDark = AppState.instance.isDarkMode;

    final content = Padding(
      padding: const EdgeInsetsDirectional.symmetric(horizontal: 16, vertical: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: const Color(0xFF10B981)
                      .withValues(alpha: isDark ? 0.14 : 0.09),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: const Color(0xFF10B981)
                        .withValues(alpha: isDark ? 0.28 : 0.20),
                    width: 1,
                  ),
                ),
                child: iconWidget ??
                    (icon != null
                        ? Icon(icon, color: const Color(0xFF10B981), size: 20)
                        : const SizedBox.shrink()),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: AlignmentDirectional.centerStart,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            title,
                            maxLines: 1,
                            style: TextStyle(
                              color: c.text,
                              fontSize: 16.5,
                              fontWeight: FontWeight.bold,
                              letterSpacing: 0.1,
                            ),
                          ),
                          if (badge != null) ...[
                            const SizedBox(width: 6),
                            badge!,
                          ],
                        ],
                      ),
                    ),
                    if (subtitle != null) ...[
                      const SizedBox(height: 2),
                      Text(
                        subtitle!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: c.textSecondary,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (trailing != null) ...[
                const SizedBox(width: 12),
                if (trailingWidth != null)
                  SizedBox(width: trailingWidth, child: trailing!)
                else if (trailing is AppSegmentedPillSelector)
                  SizedBox(width: 122, child: trailing!)
                else if (trailing is Row)
                  SizedBox(width: 130, child: trailing!)
                else
                  trailing!,
              ],
            ],
          ),
          if (bottom != null) ...[
            const SizedBox(height: 14),
            bottom!,
          ],
        ],
      ),
    );

    if (onTap != null) {
      return Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: content,
        ),
      );
    }
    return content;
  }
}

/// Offline Quran Recitation & Timings download tile for settings.
class QuranDownloadTile extends StatelessWidget {
  final ThemeColors c;
  final bool isAr;
  final bool isDark;

  const QuranDownloadTile({
    super.key,
    required this.c,
    required this.isAr,
    required this.isDark,
  });

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([
        QuranDownloadService.instance.isDownloading,
        QuranDownloadService.instance.progress,
      ]),
      builder: (context, _) {
        final isDownloading = QuranDownloadService.instance.isDownloading.value;
        final progress = QuranDownloadService.instance.progress.value;
        final percent = (progress * 100).toInt();

        final app = AppState.instance;
        final isId = app.isIndonesian;
        return SettingTile(
          icon: Icons.cloud_download_rounded,
          title: isId ? 'Unduh Audio Tilawah' : 'Download Recitation Audio',
          c: c,
          onTap: () {
            if (Navigator.of(context).canPop()) {
              Navigator.of(context).pop();
            }
            AudioDownloadDialog.show(context);
          },
          trailing: isDownloading
              ? Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: c.primary.withValues(alpha: isDark ? 0.20 : 0.12),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: c.primary.withValues(alpha: isDark ? 0.40 : 0.25),
                      width: 1,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SizedBox(
                        width: 12,
                        height: 12,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          value: progress.clamp(0.0, 1.0),
                          valueColor: AlwaysStoppedAnimation<Color>(c.primary),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        isAr ? '${QuranTypography.toArabicDigits(percent)}٪' : '$percent%',
                        style: TextStyle(
                          fontFamily: 'cairo',
                          color: c.primary,
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                )
              : Icon(
                  Icons.arrow_forward_ios_rounded,
                  size: 15,
                  color: c.muted,
                ),
        );
      },
    );
  }
}

// ══════════════════════════════════════════════════════════════════════════════
// 2. SETTINGS MODAL BOTTOM SHEET
// ══════════════════════════════════════════════════════════════════════════════

/// Settings modal bottom sheet with modern styling and responsive reactivity.
class SettingsSheet extends StatelessWidget {
  final HighlightingController? controller;
  const SettingsSheet({super.key, this.controller});

  static String _getLangFlag(AppLanguage lang) {
    switch (lang) {
      case AppLanguage.id:
        return '🇮🇩';
      case AppLanguage.en:
        return '🇬🇧';
      case AppLanguage.ar:
        return '🇸🇦';
      case AppLanguage.ms:
        return '🇲🇾';
      case AppLanguage.tr:
        return '🇹🇷';
      case AppLanguage.ur:
        return '🇵🇰';
      case AppLanguage.fr:
        return '🇫🇷';
      case AppLanguage.ru:
        return '🇷🇺';
    }
  }

  static String _getLangLabel(AppLanguage lang) {
    switch (lang) {
      case AppLanguage.id:
        return 'Indonesia';
      case AppLanguage.en:
        return 'English';
      case AppLanguage.ar:
        return 'العربية';
      case AppLanguage.ms:
        return 'Melayu';
      case AppLanguage.tr:
        return 'Türkçe';
      case AppLanguage.ur:
        return 'اردو';
      case AppLanguage.fr:
        return 'Français';
      case AppLanguage.ru:
        return 'Русский';
    }
  }

  @override
  Widget build(BuildContext context) {
    return AppBottomSheet(
      maxHeightFactor: 0.75,
      extraListenable: Listenable.merge([
        AppState.instance.mushafModeNotifier,
        AppState.instance.mushafPageLayoutNotifier,
        AppState.instance.autoTalqinNotifier,
      ]),
      headerBuilder: (context, c, isAr, isDark) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 2, 20, 4),
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            color: const Color(0xFF10B981)
                .withValues(alpha: isDark ? 0.08 : 0.06),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: const Color(0xFF10B981)
                  .withValues(alpha: isDark ? 0.22 : 0.15),
              width: 0.8,
            ),
          ),
          child: Center(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                'بفضل الله وبرحمته ربنا تقبل منا إنك أنت السميع العليم',
                maxLines: 1,
                softWrap: false,
                textAlign: TextAlign.center,
                textDirection: TextDirection.rtl,
                style: const TextStyle(
                  color: Color(0xFF10B981),
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  height: 1.25,
                ),
              ),
            ),
          ),
        ),
      ),
      builder: (context, c, isAr, isDark) {
        final app = AppState.instance;
        final isId = app.isIndonesian;
        final isMiPrayOnly = AppFlavorConfig.current.flavor == AppFlavor.mipray;
        final isMiHafizOnly =
            AppFlavorConfig.current.flavor == AppFlavor.mihafiz;
        return SingleChildScrollView(
          physics: const ClampingScrollPhysics(),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 14),

              // ── Ngabar Premium / Subscription Banner ──
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 14),
                child: ValueListenableBuilder<bool>(
                  valueListenable: SubscriptionService.instance.isPremiumNotifier,
                  builder: (context, isPremium, _) {
                    return GestureDetector(
                      onTap: () => SubscriptionPaywallSheet.show(context),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 13,
                        ),
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            colors: isPremium
                                ? [
                                    const Color(0xFF047857),
                                    const Color(0xFF10B981),
                                  ]
                                : [
                                    const Color(0xFF0E7490),
                                    const Color(0xFF10B981),
                                  ],
                          ),
                          borderRadius: BorderRadius.circular(18),
                          boxShadow: [
                            BoxShadow(
                              color: const Color(0xFF10B981)
                                  .withValues(alpha: 0.28),
                              blurRadius: 10,
                              offset: const Offset(0, 3),
                            ),
                          ],
                        ),
                        child: Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.all(8),
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.18),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Icon(
                                isPremium
                                    ? Icons.verified_rounded
                                    : Icons.star_rounded,
                                color: const Color(0xFFFACC15),
                                size: 22,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    isMiPrayOnly
                                        ? (isPremium
                                            ? 'Mi-Pray Premium Aktif'
                                            : 'Upgrade ke Mi-Pray Premium')
                                        : isMiHafizOnly
                                            ? (isPremium
                                                ? 'Mi-Hafiz Premium Aktif'
                                                : 'Upgrade ke Mi-Hafiz Premium')
                                            : (isPremium
                                                ? 'Mi-Qro Premium Aktif'
                                                : 'Upgrade ke Mi-Qro Premium'),
                                    style: const TextStyle(
                                      fontFamily: 'cairo',
                                      fontSize: 14,
                                      fontWeight: FontWeight.w800,
                                      color: Colors.white,
                                    ),
                                  ),
                                  Text(
                                    isMiPrayOnly
                                        ? (isPremium
                                            ? 'Semua fitur Mode Imam & Sholat terbuka'
                                            : 'Mode Imam AI, Pencarian Ayat Suara & Sajadah Smart')
                                        : isMiHafizOnly
                                            ? (isPremium
                                                ? 'Semua fitur Hafalan AI & Ujian terbuka'
                                                : 'Auto-Talqin, Sambung Ayat, Mushaf Blur & Ujian AI')
                                            : (isPremium
                                                ? 'Semua fitur PRO & AI terbuka'
                                                : 'Tajwid AI, Iqro\' AI, Rekam Layar & Majlis'),
                                    style: TextStyle(
                                      fontFamily: 'cairo',
                                      fontSize: 11.5,
                                      color:
                                          Colors.white.withValues(alpha: 0.88),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const Icon(
                              Icons.chevron_right_rounded,
                              color: Colors.white,
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),

              // ── Application Preferences Card ──
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Container(
                  decoration: BoxDecoration(
                    color: isDark
                        ? Colors.white.withValues(alpha: 0.05)
                        : Colors.black.withValues(alpha: 0.035),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: isDark
                          ? Colors.white.withValues(alpha: 0.08)
                          : Colors.black.withValues(alpha: 0.06),
                      width: 1,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(
                            alpha: isDark ? 0.25 : 0.03),
                        blurRadius: 8,
                        offset: const Offset(0, 2),
                      ),
                    ],
                  ),
                  child: Column(
                    children: [
                      // 1. Language
                      SettingTile(
                        icon: Icons.language_rounded,
                        title: app.isIndonesian ? 'Bahasa Aplikasi' : 'App Language',
                        c: c,
                        trailing: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 5),
                          decoration: BoxDecoration(
                            color: const Color(0xFF10B981).withValues(
                                alpha: isDark ? 0.20 : 0.12),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: const Color(0xFF10B981).withValues(
                                  alpha: isDark ? 0.40 : 0.25),
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                _getLangFlag(app.lang),
                                style: const TextStyle(fontSize: 14),
                              ),
                              const SizedBox(width: 5),
                              Text(
                                _getLangLabel(app.lang),
                                style: const TextStyle(
                                  color: Color(0xFF10B981),
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              const SizedBox(width: 3),
                              const Icon(
                                Icons.arrow_drop_down_rounded,
                                size: 16,
                                color: Color(0xFF10B981),
                              ),
                            ],
                          ),
                        ),
                        onTap: () {
                          AppLanguageSheet.show(context);
                        },
                      ),
                      SettingDivider(c: c),

                      // 2. Theme
                      SettingTile(
                        icon: Icons.palette_rounded,
                        title: app.isIndonesian ? 'Tema' : 'Theme',
                        c: c,
                        trailing: AppSegmentedPillSelector(
                          labels: app.isIndonesian
                              ? const ['Terang', 'Gelap']
                              : const ['Light', 'Dark'],
                          selected: app.theme.index,
                          c: c,
                          onSelected: (i) =>
                              app.setTheme(AppTheme.values[i]),
                        ),
                      ),
                      SettingDivider(c: c),

                      // 2.0 Device Form Factor Layout (Auto / Phone / Tablet / PC / Smart TV)
                      ValueListenableBuilder<DeviceLayoutPreference>(
                        valueListenable: app.deviceLayoutNotifier,
                        builder: (context, layoutPref, _) {
                          final resolved = app.resolvedFormFactor(context);
                          final IconData iconData = switch (resolved) {
                            DeviceFormFactor.tv => Icons.tv_rounded,
                            DeviceFormFactor.pc => Icons.computer_rounded,
                            DeviceFormFactor.tablet =>
                              Icons.tablet_android_rounded,
                            DeviceFormFactor.phone => Icons.devices_rounded,
                          };
                          return SettingTile(
                            icon: iconData,
                            title: isId
                                ? 'Tampilan Layar Perangkat'
                                : 'Device Display Mode',
                            subtitle: isId
                                ? 'Otomatis berganti antara HP, Tablet, PC & Smart TV'
                                : 'Auto-adapts across Phone, Tablet, PC & Smart TV',
                            c: c,
                            trailing: Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 9, vertical: 4),
                              decoration: BoxDecoration(
                                color: const Color(0xFF38BDF8)
                                    .withValues(alpha: isDark ? 0.18 : 0.10),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                  color: const Color(0xFF38BDF8)
                                      .withValues(alpha: isDark ? 0.38 : 0.24),
                                ),
                              ),
                              child: Text(
                                deviceLayoutPreferenceLabel(
                                  layoutPref,
                                  context,
                                  isId: isId,
                                ),
                                style: const TextStyle(
                                  color: Color(0xFF38BDF8),
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            onTap: () => showDeviceLayoutPickerSheet(context),
                          );
                        },
                      ),
                      if (!isMiHafizOnly) ...[
                        SettingDivider(c: c),

                        // 2.0b Home Screen & Lock Screen / Standby Quran Widgets
                        SettingTile(
                          icon: Icons.widgets_rounded,
                          title: isId
                              ? 'Widget Layar Utama & Standby'
                              : 'Home & Standby Screen Widgets',
                          subtitle: isId
                              ? 'Kurva sholat, jadwal 5 waktu & ayat harian di layar awal / kunci'
                              : 'Sun-arc countdown, 5-prayer schedule & daily ayah widgets',
                          c: c,
                          trailing: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 9, vertical: 4),
                            decoration: BoxDecoration(
                              color: const Color(0xFF10B981)
                                  .withValues(alpha: isDark ? 0.18 : 0.10),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: const Color(0xFF10B981)
                                    .withValues(alpha: isDark ? 0.38 : 0.24),
                              ),
                            ),
                            child: Text(
                              isId ? '4 Gaya' : '4 Styles',
                              style: const TextStyle(
                                color: Color(0xFF10B981),
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          onTap: () => QuranWidgetSetupSheet.show(context),
                        ),
                      ],
                      // 2.0b Universal Bluetooth Ring Remote (Mi-Qro, Mi-Hafiz & Mi-Pray)
                      SettingDivider(c: c),
                      ValueListenableBuilder<PrayerRingInputMode>(
                        valueListenable:
                            PrayerRingRemoteService.instance.inputModeNotifier,
                        builder: (context, ringMode, _) {
                          final bool ringOn = ringMode.ringActive;
                          final badgeColor = ringOn
                              ? const Color(0xFF10B981)
                              : c.textSecondary;
                          return SettingTile(
                            key: const ValueKey('settings_ring_remote_tile'),
                            icon: Icons.bluetooth_connected_rounded,
                            title: isId
                                ? 'Ring Remote Bluetooth'
                                : 'Bluetooth Ring Remote',
                            subtitle: isId
                                ? 'Kontrol Mi-Qro, Mi-Hafiz & Mi-Pray • Talqin, Tajwid, Hide Ayat, Terjemahan & Player'
                                : 'Control Mi-Qro, Mi-Hafiz & Mi-Pray • Talqin, Tajweed, Hide Ayah, Translation & Player',
                            c: c,
                            trailing: Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 9, vertical: 4),
                              decoration: BoxDecoration(
                                color: badgeColor.withValues(
                                    alpha: isDark ? 0.18 : 0.10),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                  color: badgeColor.withValues(
                                      alpha: isDark ? 0.38 : 0.24),
                                ),
                              ),
                              child: Text(
                                ringMode.shortBadge(isId),
                                style: TextStyle(
                                  color: badgeColor,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            onTap: () => showPrayerRingRemoteSheet(
                              context,
                              forceDark: isDark,
                            ),
                          );
                        },
                      ),
                      if (!isMiPrayOnly && !isMiHafizOnly) ...[
                      SettingDivider(c: c),

                      // 2.0c Smartwatch & Bluetooth AVRCP Remote Control
                      ValueListenableBuilder<bool>(
                        valueListenable:
                            WearableControlService.instance.enabledNotifier,
                        builder: (context, watchEnabled, _) {
                          return ValueListenableBuilder<WearableSkipMode>(
                            valueListenable: WearableControlService
                                .instance.skipModeNotifier,
                            builder: (context, skipMode, _) {
                              final badgeColor = watchEnabled
                                  ? const Color(0xFF0EA5E9)
                                  : c.textSecondary;
                              return SettingTile(
                                icon: Icons.watch_rounded,
                                title: isId
                                    ? 'Remote Smartwatch & Bluetooth'
                                    : 'Smartwatch & Bluetooth Remote',
                                subtitle: isId
                                    ? 'Aolon GT6 Pro, Apple Watch & TWS untuk Player, Mushaf & TV Cast'
                                    : 'Aolon GT6 Pro, Apple Watch & TWS for Player, Mushaf & TV Cast',
                                c: c,
                                trailing: Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 9, vertical: 4),
                                  decoration: BoxDecoration(
                                    color: badgeColor.withValues(
                                        alpha: isDark ? 0.18 : 0.10),
                                    borderRadius: BorderRadius.circular(10),
                                    border: Border.all(
                                      color: badgeColor.withValues(
                                          alpha: isDark ? 0.38 : 0.24),
                                    ),
                                  ),
                                  child: Text(
                                    watchEnabled
                                        ? skipMode.shortBadge(isId)
                                        : (isId ? 'Nonaktif' : 'Off'),
                                    style: TextStyle(
                                      color: badgeColor,
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                                onTap: () =>
                                    DialogService.showWearableControl(context),
                              );
                            },
                          );
                        },
                      ),
                      ValueListenableBuilder<DeviceLayoutPreference>(
                        valueListenable: app.deviceLayoutNotifier,
                        builder: (context, _, __) {
                          if (!app.isTvLayoutActive &&
                              !app.layoutMetrics(context).isTv) {
                            return const SizedBox.shrink();
                          }
                          return ValueListenableBuilder<String>(
                            valueListenable: TvVoiceRemoteService
                                .instance.activeSourceLabelNotifier,
                            builder: (context, micLabel, _) {
                              return Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  SettingDivider(c: c),
                                  SettingTile(
                                    icon: Icons.settings_voice_rounded,
                                    title: isId
                                        ? 'Suara Remote Smart TV'
                                        : 'Smart TV Remote Voice',
                                    subtitle: isId
                                        ? 'Sumber: $micLabel • Uji & pilih mic remote'
                                        : 'Source: $micLabel • Test & select remote mic',
                                    c: c,
                                    trailing: Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 9, vertical: 4),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFF10B981)
                                            .withValues(
                                                alpha: isDark ? 0.18 : 0.10),
                                        borderRadius: BorderRadius.circular(10),
                                        border: Border.all(
                                          color: const Color(0xFF10B981)
                                              .withValues(
                                                  alpha: isDark ? 0.38 : 0.24),
                                        ),
                                      ),
                                      child: Text(
                                        isId ? 'Atur' : 'Setup',
                                        style: const TextStyle(
                                          color: Color(0xFF10B981),
                                          fontSize: 11,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ),
                                    onTap: () =>
                                        TvRemoteVoiceSheet.show(context),
                                  ),
                                ],
                              );
                            },
                          );
                        },
                      ),
                      SettingDivider(c: c),

                      // 2.0b Mushaf 2-Page Spread vs 1-Page preference
                      ValueListenableBuilder<MushafPageLayoutMode>(
                        valueListenable: app.mushafPageLayoutNotifier,
                        builder: (context, spreadMode, _) {
                          return SettingTile(
                            icon: Icons.chrome_reader_mode_rounded,
                            title: isId
                                ? 'Halaman Mushaf (PC / TV)'
                                : 'Mushaf Page Spread',
                            subtitle: isId
                                ? '2 halaman berdampingan di PC/TV (1 hal. saat portrait)'
                                : '2-page spread on PC/TV landscape (1 page in portrait)',
                            c: c,
                            trailing: Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 9, vertical: 4),
                              decoration: BoxDecoration(
                                color: const Color(0xFF10B981)
                                    .withValues(alpha: isDark ? 0.18 : 0.10),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                  color: const Color(0xFF10B981)
                                      .withValues(alpha: isDark ? 0.38 : 0.24),
                                ),
                              ),
                              child: Text(
                                mushafPageLayoutLabel(
                                  spreadMode,
                                  context,
                                  isId: isId,
                                ),
                                style: const TextStyle(
                                  color: Color(0xFF10B981),
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            onTap: () => showMushafPageLayoutPickerSheet(context),
                          );
                        },
                      ),
                      SettingDivider(c: c),

                      // 2.0c Reading View Selector (Daftar Ayat / Mushaf / Mode Prayer without Rakaat)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              children: [
                                Icon(
                                  Icons.view_carousel_rounded,
                                  size: 18,
                                  color: c.primary,
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    isId
                                        ? 'Tampilan Baca Al-Qur\'an'
                                        : (isAr
                                            ? 'طريقة العرض'
                                            : 'Quran Reading View'),
                                    style: TextStyle(
                                      color: c.text,
                                      fontSize: 14,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            QuranReadingViewSelector(
                              c: c,
                              popOnPrayerSelect: true,
                              popOnMushafOrListSelect: true,
                            ),
                          ],
                        ),
                      ),
                      ],
                      if (!isMiPrayOnly) ...[
                      SettingDivider(c: c),

                      // 2.0d Kontrol Audio Murottal (Qari, Suara Arti Multi-Bahasa, Speed, A-B Loop, Sleep Timer)
                      SettingTile(
                        icon: Icons.headphones_rounded,
                        title: isId
                            ? 'Qari, Suara Arti Multi-Bahasa, Speed & Loop A–B'
                            : 'Qari, Multi-Language Voice, Speed & A–B Loop',
                        subtitle:
                            '${QuranAudioService.instance.selectedQari.shortName} • ${QuranAudioService.instance.playbackMode.includesTranslation ? '${QuranAudioService.instance.playbackMode.shortLabel} (${QuranTranslationAudioCatalog.activeLanguageBadge})' : QuranAudioService.instance.playbackMode.shortLabel} • ${QuranAudioService.instance.playbackSpeed}x',
                        c: c,
                        trailing: const Icon(
                          Icons.chevron_right_rounded,
                          color: Color(0xFF10B981),
                        ),
                        onTap: () {
                          Navigator.of(context).pop();
                          DialogService.showMurottalControl(context);
                        },
                      ),
                      SettingDivider(c: c),

                      // 2.0e Sinkronisasi Penanda & Khatam Lintas Perangkat
                      SettingTile(
                        icon: Icons.sync_rounded,
                        title: isId
                            ? 'Sinkronisasi Lintas Perangkat (QR / Kode)'
                            : 'Cross-Device Study Sync (QR / Token)',
                        subtitle: isId
                            ? 'Salin & impor batas baca, bookmark, & progress khatam'
                            : 'Transfer bookmarks & Khatam progress between HP, TV & Web',
                        c: c,
                        trailing: const Icon(
                          Icons.chevron_right_rounded,
                          color: Color(0xFF10B981),
                        ),
                        onTap: () {
                          Navigator.of(context).pop();
                          DialogService.showStudySync(context);
                        },
                      ),
                      ],
                      SettingDivider(c: c),

                      // 2.0 Start at Home preference
                      ValueListenableBuilder<bool>(
                        valueListenable: app.startAtHomeNotifier,
                        builder: (context, startHome, _) {
                          return SettingTile(
                            icon: Icons.home_rounded,
                            title: isId
                                ? 'Mulai dari Beranda'
                                : (isAr ? 'البدء من الرئيسية' : 'Start at Home'),
                            subtitle: isId
                                ? 'Tampilkan halaman Beranda saat membuka aplikasi'
                                : 'Open Home dashboard on app launch',
                            c: c,
                            trailing: Switch.adaptive(
                              value: startHome,
                              activeTrackColor: const Color(0xFF10B981),
                              onChanged: (v) => app.setStartAtHome(v),
                            ),
                          );
                        },
                      ),
                      SettingDivider(c: c),

                      // 2a. Sensitivitas AI Mushaf
                      ListenableBuilder(
                        listenable: app.trackerConfigNotifier,
                        builder: (context, _) {
                          final strictness = app.aiStrictness;
                          final int idx = switch (strictness) {
                            MatchingStrictness.easy => 0,
                            MatchingStrictness.normal => 1,
                            MatchingStrictness.hard => 2,
                          };
                          return SettingTile(
                            icon: Icons.graphic_eq_rounded,
                            title: isMiPrayOnly
                                ? (isId
                                    ? 'Sensitivitas AI Suara Sholat'
                                    : 'Prayer AI Voice Sensitivity')
                                : isMiHafizOnly
                                    ? (isId
                                        ? 'Sensitivitas AI Hafalan'
                                        : 'Hafalan AI Voice Sensitivity')
                                    : (isId
                                        ? 'Sensitivitas AI Mushaf'
                                        : 'AI Voice Sensitivity'),
                            c: c,
                            bottom: AppSegmentedPillSelector(
                              labels: isId
                                  ? const ['Responsif', 'Seimbang', 'Ketat']
                                  : const ['Responsive', 'Balanced', 'Strict'],
                              selected: idx,
                              c: c,
                              height: 36,
                              onSelected: (i) {
                                final next = switch (i) {
                                  0 => MatchingStrictness.easy,
                                  1 => MatchingStrictness.normal,
                                  _ => MatchingStrictness.hard,
                                };
                                app.setAiStrictness(next);
                              },
                            ),
                          );
                        },
                      ),
                      if (!isMiPrayOnly && !isMiHafizOnly) ...[
                      SettingDivider(c: c),

                      // 2b. Mode Belajar Iqro' (Jilid 1-6)
                      ListenableBuilder(
                        listenable: Listenable.merge([
                          app.iqroModeNotifier,
                          app.iqroPositionNotifier,
                        ]),
                        builder: (context, _) {
                          final isIqro = app.isIqroMode;
                          final jilid = app.iqroJilid;
                          final page = app.iqroPage;
                          return SettingTile(
                            icon: Icons.auto_stories_rounded,
                            title: isId
                                ? "Mode Belajar Iqro' (1–6)"
                                : "Iqro' Learning Mode (1–6)",
                            c: c,
                            trailing: Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 9, vertical: 4),
                              decoration: BoxDecoration(
                                color: const Color(0xFF10B981)
                                    .withValues(alpha: isDark ? 0.20 : 0.12),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                  color: const Color(0xFF10B981)
                                      .withValues(alpha: isDark ? 0.40 : 0.25),
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    isIqro
                                        ? "Iqro' $jilid • Hal $page"
                                        : (isId ? 'Buka Iqro' : 'Open Iqro'),
                                    style: const TextStyle(
                                      color: Color(0xFF10B981),
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                  const SizedBox(width: 4),
                                  const Icon(
                                    Icons.arrow_forward_ios_rounded,
                                    size: 10.5,
                                    color: Color(0xFF10B981),
                                  ),
                                ],
                              ),
                            ),
                            onTap: () {
                              Navigator.of(context).pop();
                              DialogService.showIqroPicker(context);
                            },
                          );
                        },
                      ),
                      ],
                      if (!isMiPrayOnly) ...[
                      SettingDivider(c: c),

                      // 3. Offline Audio & Timing Download
                      QuranDownloadTile(c: c, isAr: isAr, isDark: isDark),
                      ],
                      if (!isMiPrayOnly && !isMiHafizOnly) ...[

                      // 3b. Rekaman Layar & Penyimpanan
                      SettingDivider(c: c),
                      ListenableBuilder(
                        listenable: Listenable.merge([
                          ScreenRecordingService.instance.recordingsNotifier,
                          ScreenRecordingService.instance.totalBytesNotifier,
                        ]),
                        builder: (context, _) {
                          final recs = ScreenRecordingService
                              .instance.recordingsNotifier.value;
                          final bytes = ScreenRecordingService
                              .instance.totalBytesNotifier.value;
                          final sizeStr =
                              SavedScreenRecording.formatBytes(bytes);
                          return SettingTile(
                            icon: Icons.video_library_rounded,
                            title: isId
                                ? 'Rekaman Layar & Storage'
                                : 'Screen Recordings & Storage',
                            c: c,
                            trailing: Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 9, vertical: 4),
                              decoration: BoxDecoration(
                                color: const Color(0xFF10B981)
                                    .withValues(alpha: isDark ? 0.18 : 0.10),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                  color: const Color(0xFF10B981)
                                      .withValues(alpha: isDark ? 0.35 : 0.22),
                                ),
                              ),
                              child: Text(
                                recs.isEmpty
                                    ? (isId ? 'Kosong' : 'Empty')
                                    : '${recs.length} · $sizeStr',
                                style: const TextStyle(
                                  color: Color(0xFF10B981),
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            onTap: () {
                              Navigator.of(context).pop();
                              DialogService.showScreenRecordings(context);
                            },
                          );
                        },
                      ),

                      // 3c. Live Streaming (YouTube / Facebook RTMP)
                      SettingDivider(c: c),
                      ListenableBuilder(
                        listenable: Listenable.merge([
                          ScreenRecordingService.instance.isLiveStreamingNotifier,
                          ScreenRecordingService.instance.liveElapsedSecondsNotifier,
                        ]),
                        builder: (context, _) {
                          final isLive = ScreenRecordingService
                              .instance.isLiveStreamingNotifier.value;
                          final secs = ScreenRecordingService
                              .instance.liveElapsedSecondsNotifier.value;
                          final badgeColor = isLive
                              ? const Color(0xFFE11D48)
                              : const Color(0xFF2563EB);
                          return SettingTile(
                            icon: Icons.sensors_rounded,
                            title: isId
                                ? 'Live Streaming (YT / FB)'
                                : 'Live Streaming (RTMP)',
                            c: c,
                            trailing: Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 9, vertical: 4),
                              decoration: BoxDecoration(
                                color: badgeColor
                                    .withValues(alpha: isDark ? 0.18 : 0.10),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                  color: badgeColor
                                      .withValues(alpha: isDark ? 0.38 : 0.24),
                                ),
                              ),
                              child: Text(
                                isLive
                                    ? 'LIVE ${SavedScreenRecording.formatDuration(secs * 1000)}'
                                    : 'RTMP • AI-Safe',
                                style: TextStyle(
                                  color: badgeColor,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            onTap: () {
                              Navigator.of(context).pop();
                              DialogService.showLiveStream(context);
                            },
                          );
                        },
                      ),

                      // 5. Nama Profil Majelis (4 Huruf - Zoom/Teams style)
                      SettingDivider(c: c),
                      SettingTile(
                        icon: Icons.badge_rounded,
                        title: isId ? 'Nama Profil Majelis' : 'Majlis Profile Name',
                        c: c,
                        trailing: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 9, vertical: 4),
                          decoration: BoxDecoration(
                            color: const Color(0xFF10B981)
                                .withValues(alpha: isDark ? 0.20 : 0.12),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: const Color(0xFF10B981)
                                  .withValues(alpha: isDark ? 0.40 : 0.25),
                            ),
                          ),
                          child: Text(
                            app.maglisUserName.isNotEmpty
                                ? app.maglisUserName
                                : (isId ? 'Atur (4 Huruf)' : 'Set (4 Letters)'),
                            style: const TextStyle(
                              color: Color(0xFF10B981),
                              fontSize: 11.5,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.8,
                            ),
                          ),
                        ),
                        onTap: () {
                          Navigator.of(context).pop();
                          _showEditNameDialog(context, app, isDark, isId, c);
                        },
                      ),
                      ],

                      // 6. Peringatan Kesalahan (Suara & Getar)
                      SettingDivider(c: c),
                      SettingTile(
                        icon: Icons.vibration_rounded,
                        title: isId
                            ? 'Peringatan Kesalahan (Suara & Getar)'
                            : 'Mistake Alert (Sound & Vibrate)',
                        c: c,
                        trailing: Switch.adaptive(
                          value: app.mistakeAlertEnabled,
                          activeThumbColor: const Color(0xFF10B981),
                          onChanged: (val) {
                            app.setMistakeAlertEnabled(val);
                            if (val) {
                              CamcorderSoundHelper.instance.playMistakeAlert();
                            }
                          },
                        ),
                      ),

                      // 6b. Efek Suara Tombol (Klik Handycam ON/OFF)
                      SettingDivider(c: c),
                      SettingTile(
                        icon: Icons.volume_up_rounded,
                        title: isId
                            ? 'Efek Suara Tombol (Klik Handycam)'
                            : 'Button Click Sound (Camcorder FX)',
                        subtitle: isId
                            ? 'Bunyi klik saat tombol fitur aktif / nonaktif'
                            : 'Audible click/chime when toggling Mic & features',
                        c: c,
                        trailing: ValueListenableBuilder<bool>(
                          valueListenable: app.buttonSoundNotifier,
                          builder: (context, enabled, _) {
                            return Switch.adaptive(
                              value: enabled,
                              activeThumbColor: const Color(0xFF10B981),
                              onChanged: (val) {
                                app.setButtonSoundEnabled(val);
                                if (val) {
                                  CamcorderSoundHelper.instance.playToggleClick(
                                    isOn: true,
                                    forceSound: true,
                                  );
                                }
                              },
                            );
                          },
                        ),
                      ),
                      if (!isMiHafizOnly)
                      ValueListenableBuilder<bool>(
                        valueListenable: app.buttonSoundNotifier,
                        builder: (context, btnSoundOn, _) {
                          if (!btnSoundOn) return const SizedBox.shrink();
                          return ValueListenableBuilder<bool>(
                            valueListenable: app.prayerButtonSoundNotifier,
                            builder: (context, prayerSoundOn, _) {
                              return SettingTile(
                                icon: Icons.do_not_disturb_on_rounded,
                                title: isId
                                    ? 'Senyap di Sholat Mode (Getar Saja)'
                                    : 'Silent in Prayer Mode (Vibrate Only)',
                                subtitle: isId
                                    ? 'Menjaga kekhusyukan jamaah saat sholat'
                                    : 'Keeps speaker quiet while leading prayer',
                                c: c,
                                trailing: Switch.adaptive(
                                  value: !prayerSoundOn,
                                  activeThumbColor: const Color(0xFFD4AF37),
                                  onChanged: (silentInPrayer) {
                                    app.setPrayerButtonSoundEnabled(
                                        !silentInPrayer);
                                    CamcorderSoundHelper.instance
                                        .playToggleClick(
                                      isOn: !silentInPrayer,
                                      forceSound: !silentInPrayer,
                                    );
                                  },
                                ),
                              );
                            },
                          );
                        },
                      ),

                      if (!isMiPrayOnly) ...[
                      // 5b. Auto-Talqin (Bantu Saat Lupa)
                      SettingDivider(c: c),
                      ValueListenableBuilder<bool>(
                        valueListenable: app.autoTalqinNotifier,
                        builder: (context, autoTalqinEnabled, _) {
                          return Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              SettingTile(
                                icon: Icons.record_voice_over_rounded,
                                title: isId
                                    ? 'Auto-Talqin (Bantu Saat Lupa)'
                                    : (isAr
                                        ? 'التلقين التلقائي عند التوقف'
                                        : 'Auto-Talqin (Prompt When Stuck)'),
                                c: c,
                                trailing: Switch.adaptive(
                                  value: autoTalqinEnabled,
                                  activeThumbColor: const Color(0xFF10B981),
                                  onChanged: (val) {
                                    if (val &&
                                        !SubscriptionService.instance.isPremium) {
                                      SubscriptionPaywallSheet.show(context);
                                      return;
                                    }
                                    app.setAutoTalqinEnabled(val);
                                  },
                                ),
                              ),
                              if (autoTalqinEnabled)
                                Padding(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 16, vertical: 6),
                                  child: Row(
                                    children: [
                                      Text(
                                        isId
                                            ? 'Cakupan Talqin:'
                                            : (isAr
                                                ? 'مدى التلقين:'
                                                : 'Talqin Scope:'),
                                        style: TextStyle(
                                          fontFamily: 'cairo',
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w600,
                                          color: c.textSecondary,
                                        ),
                                      ),
                                      const Spacer(),
                                      ValueListenableBuilder<String>(
                                        valueListenable: app.talqinLengthNotifier,
                                        builder: (context, currentMode, _) {
                                          return Container(
                                            padding: const EdgeInsets.symmetric(
                                                horizontal: 10, vertical: 2),
                                            decoration: BoxDecoration(
                                              color: c.surface,
                                              borderRadius:
                                                  BorderRadius.circular(10),
                                              border: Border.all(
                                                color: const Color(0xFF10B981)
                                                    .withValues(alpha: 0.35),
                                              ),
                                            ),
                                            child: DropdownButtonHideUnderline(
                                              child: DropdownButton<String>(
                                                value: currentMode,
                                                isDense: true,
                                                dropdownColor: c.surfaceHigh,
                                                icon: const Icon(
                                                  Icons.arrow_drop_down_rounded,
                                                  color: Color(0xFF10B981),
                                                  size: 20,
                                                ),
                                                style: TextStyle(
                                                  fontFamily: 'cairo',
                                                  fontSize: 12.5,
                                                  fontWeight: FontWeight.w700,
                                                  color: isDark
                                                      ? Colors.white
                                                      : Colors.black87,
                                                ),
                                                items: [
                                                  DropdownMenuItem(
                                                    value: '1',
                                                    child: Text(isId
                                                        ? '1 Kata'
                                                        : (isAr
                                                            ? 'كلمة واحدة'
                                                            : '1 Word')),
                                                  ),
                                                  DropdownMenuItem(
                                                    value: '2',
                                                    child: Text(isId
                                                        ? '2 Kata'
                                                        : (isAr
                                                            ? 'كلمتان'
                                                            : '2 Words')),
                                                  ),
                                                  DropdownMenuItem(
                                                    value: '3',
                                                    child: Text(isId
                                                        ? '3 Kata'
                                                        : (isAr
                                                            ? '٣ كلمات'
                                                            : '3 Words')),
                                                  ),
                                                  DropdownMenuItem(
                                                    value: 'waqaf',
                                                    child: Text(isId
                                                        ? 'Tanda Waqaf'
                                                        : (isAr
                                                            ? 'علامة الوقف'
                                                            : 'To Waqaf')),
                                                  ),
                                                  DropdownMenuItem(
                                                    value: 'ayah',
                                                    child: Text(isId
                                                        ? '1 Ayat Penuh'
                                                        : (isAr
                                                            ? 'آية كاملة'
                                                            : 'Full Ayah')),
                                                  ),
                                                ],
                                                onChanged: (val) {
                                                  if (val != null) {
                                                    app.setTalqinLengthMode(val);
                                                  }
                                                },
                                              ),
                                            ),
                                          );
                                        },
                                      ),
                                    ],
                                  ),
                                ),
                            ],
                          );
                        },
                      ),

                      // 5c. Sambung Ayat (AI Lanjutkan Bacaan)
                      SettingDivider(c: c),
                      SettingTile(
                        icon: Icons.import_contacts_rounded,
                        title: isId
                            ? 'Sambung Ayat (AI Lanjutkan Bacaan)'
                            : (isAr
                                ? 'متابعة الآية'
                                : 'Verse Relay (AI Continues Reading)'),
                        c: c,
                        trailing: ValueListenableBuilder<bool>(
                          valueListenable: app.sambungAyatNotifier,
                          builder: (context, enabled, _) {
                            return Switch.adaptive(
                              value: enabled,
                              activeThumbColor: const Color(0xFF6366F1),
                              onChanged: (val) {
                                if (val &&
                                    !SubscriptionService.instance.isPremium) {
                                  SubscriptionPaywallSheet.show(context);
                                  return;
                                }
                                app.setSambungAyatEnabled(val);
                              },
                            );
                          },
                        ),
                      ),
                      ValueListenableBuilder<bool>(
                        valueListenable: app.sambungAyatNotifier,
                        builder: (context, sambungEnabled, _) {
                          if (!sambungEnabled) return const SizedBox.shrink();
                          return Column(
                            children: [
                              // Panjang bacaan AI
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 16, vertical: 6),
                                child: Row(
                                  children: [
                                    Text(
                                      isId
                                          ? 'AI Baca:'
                                          : (isAr ? 'يقرأ الذكاء:' : 'AI Reads:'),
                                      style: TextStyle(
                                        fontFamily: 'cairo',
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w600,
                                        color: c.textSecondary,
                                      ),
                                    ),
                                    const Spacer(),
                                    ValueListenableBuilder<String>(
                                      valueListenable:
                                          app.sambungAyatLengthNotifier,
                                      builder: (context, currentMode, _) {
                                        return Container(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 10, vertical: 2),
                                          decoration: BoxDecoration(
                                            color: c.surface,
                                            borderRadius:
                                                BorderRadius.circular(10),
                                            border: Border.all(
                                              color: const Color(0xFF6366F1)
                                                  .withValues(alpha: 0.35),
                                            ),
                                          ),
                                          child: DropdownButtonHideUnderline(
                                            child: DropdownButton<String>(
                                              value: currentMode,
                                              isDense: true,
                                              dropdownColor: c.surfaceHigh,
                                              icon: const Icon(
                                                Icons.arrow_drop_down_rounded,
                                                color: Color(0xFF6366F1),
                                                size: 20,
                                              ),
                                              style: TextStyle(
                                                fontFamily: 'cairo',
                                                fontSize: 12.5,
                                                fontWeight: FontWeight.w700,
                                                color: isDark
                                                    ? Colors.white
                                                    : Colors.black87,
                                              ),
                                              items: [
                                                DropdownMenuItem(
                                                  value: '1',
                                                  child: Text(isId
                                                      ? '1 Kata'
                                                      : (isAr
                                                          ? 'كلمة واحدة'
                                                          : '1 Word')),
                                                ),
                                                DropdownMenuItem(
                                                  value: '2',
                                                  child: Text(isId
                                                      ? '2 Kata'
                                                      : (isAr
                                                          ? 'كلمتان'
                                                          : '2 Words')),
                                                ),
                                                DropdownMenuItem(
                                                  value: '3',
                                                  child: Text(isId
                                                      ? '3 Kata'
                                                      : (isAr
                                                          ? '٣ كلمات'
                                                          : '3 Words')),
                                                ),
                                                DropdownMenuItem(
                                                  value: 'waqaf',
                                                  child: Text(isId
                                                      ? 'Tanda Waqaf'
                                                      : (isAr
                                                          ? 'علامة الوقف'
                                                          : 'To Waqaf')),
                                                ),
                                                DropdownMenuItem(
                                                  value: 'ayah',
                                                  child: Text(isId
                                                      ? '1 Ayat Penuh'
                                                      : (isAr
                                                          ? 'آية كاملة'
                                                          : 'Full Ayah')),
                                                ),
                                              ],
                                              onChanged: (val) {
                                                if (val != null) {
                                                  app.setSambungAyatLengthMode(
                                                      val);
                                                }
                                              },
                                            ),
                                          ),
                                        );
                                      },
                                    ),
                                  ],
                                ),
                              ),
                              // Jeda sebelum AI mulai membaca
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 16, vertical: 2),
                                child: Row(
                                  children: [
                                    Text(
                                      isId
                                          ? 'Jeda Sebelum AI:'
                                          : (isAr
                                              ? 'تأخير الذكاء:'
                                              : 'Delay Before AI:'),
                                      style: TextStyle(
                                        fontFamily: 'cairo',
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w600,
                                        color: c.textSecondary,
                                      ),
                                    ),
                                    const Spacer(),
                                    ValueListenableBuilder<int>(
                                      valueListenable:
                                          app.sambungAyatDelayNotifier,
                                      builder: (context, delay, _) {
                                        return Row(
                                          children: [
                                            Text(
                                              '$delay detik',
                                              style: TextStyle(
                                                fontFamily: 'cairo',
                                                fontSize: 12.5,
                                                fontWeight: FontWeight.w700,
                                                color: const Color(0xFF6366F1),
                                              ),
                                            ),
                                            const SizedBox(width: 8),
                                            SizedBox(
                                              width: 120,
                                              child: Slider(
                                                value: delay.toDouble(),
                                                min: 1,
                                                max: 10,
                                                divisions: 9,
                                                activeColor:
                                                    const Color(0xFF6366F1),
                                                onChanged: (val) {
                                                  app.setSambungAyatDelaySeconds(
                                                      val.round());
                                                },
                                              ),
                                            ),
                                          ],
                                        );
                                      },
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          );
                        },
                      ),
                      ],

                      if (!isMiHafizOnly) ...[
                        // 5d. Sholat Mode (Prayer Mode - Landscape Imam)
                        SettingDivider(c: c),
                        SettingTile(
                          icon: Icons.mosque_rounded,
                          title: isId
                              ? 'Sholat Mode (Landscape Imam)'
                              : (isAr
                                  ? 'وضع الصلاة (أفقي للإمام)'
                                  : 'Prayer Mode (Landscape Imam)'),
                          subtitle: isId
                              ? 'Alur rakaat (Al-Fatihah + surah/ayat & jeda), auto-next & backlight perkata'
                              : 'Rakaat flow (Al-Fatihah + surah/ayah & pause), auto-next & word backlight',
                          c: c,
                          trailing: const Icon(
                            Icons.chevron_right_rounded,
                            color: Color(0xFF10B981),
                          ),
                          onTap: () {
                            Navigator.of(context).pop();
                            app.setPrayerMode(true);
                          },
                        ),
                      ],

                      if (!isMiPrayOnly) ...[
                      SettingDivider(c: c),
                      SettingTile(
                        icon: Icons.headphones_rounded,
                        title: "Audio-Only Muroja'ah (Hands-Free)",
                        subtitle: isId
                            ? 'Putar ayat → jeda baca → lanjut otomatis'
                            : 'Listen, recite in pause, auto-advance',
                        c: c,
                        trailing: const Icon(
                          Icons.chevron_right_rounded,
                          color: Color(0xFF10B981),
                        ),
                        onTap: () {
                          Navigator.of(context).pop();
                          MurojaahAudioModeSheet.show(context);
                        },
                      ),
                      if (!isMiHafizOnly) ...[
                        SettingDivider(c: c),
                        SettingTile(
                          icon: Icons.graphic_eq_rounded,
                          title: isId
                              ? 'Tarannum & Perpustakaan Maqam'
                              : 'Tarannum & Maqam Library',
                          subtitle: isId
                              ? '8 Maqam, Tuner ±cents, Ukur Rentang Vokal & kurva nada live'
                              : '8 Maqamat, ±cents tuner, vocal range finder & live pitch ribbon',
                          c: c,
                          trailing: const Icon(
                            Icons.chevron_right_rounded,
                            color: Color(0xFF10B981),
                          ),
                          onTap: () {
                            Navigator.of(context).pop();
                            PitchMaqamSheet.show(context);
                          },
                        ),
                      ],

                      // 6. Recite Player (Murottal Audio Tilawah)
                      SettingDivider(c: c),
                      ListenableBuilder(
                        listenable: QuranAudioService.instance.isPlayingNotifier,
                        builder: (context, _) {
                          final isPlaying =
                              QuranAudioService.instance.isPlayingNotifier.value;
                          return SettingTile(
                            icon: isPlaying
                                ? Icons.pause_circle_rounded
                                : Icons.play_circle_fill_rounded,
                            title: 'Recite Player (Murottal)',
                            c: c,
                            trailing: Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 10, vertical: 5),
                              decoration: BoxDecoration(
                                color: const Color(0xFF10B981).withValues(
                                    alpha: isDark ? 0.20 : 0.12),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                  color: const Color(0xFF10B981).withValues(
                                      alpha: isDark ? 0.40 : 0.25),
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    isPlaying
                                        ? Icons.pause_rounded
                                        : Icons.play_arrow_rounded,
                                    size: 14,
                                    color: const Color(0xFF10B981),
                                  ),
                                  const SizedBox(width: 4),
                                  Text(
                                    isPlaying ? 'Jeda' : 'Putar',
                                    style: const TextStyle(
                                      color: Color(0xFF10B981),
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            onTap: () async {
                              final player = QuranAudioService.instance;
                              if (player.isPlayingNotifier.value) {
                                await player.pause();
                              } else {
                                final curSurah =
                                    AppState.instance.lastSurah;
                                final curAyah =
                                    AppState.instance.lastAyah;
                                await player.play(
                                  surah: curSurah,
                                  ayah: curAyah,
                                  continuous: true,
                                );
                              }
                            },
                          );
                        },
                      ),

                      // Terjemahan & Tafsir Internasional (80+ Bahasa)
                      SettingDivider(c: c),
                      ListenableBuilder(
                        listenable: QuranTranslationService
                            .instance.currentEditionNotifier,
                        builder: (context, _) {
                          final ed = QuranTranslationService
                              .instance.currentEdition;
                          return SettingTile(
                            icon: Icons.translate_rounded,
                            title: app.isArabic
                                ? 'لغة الترجمة والتفسير'
                                : (app.isIndonesian
                                    ? 'Terjemahan & Tafsir'
                                    : 'Translation & Tafsir'),
                            subtitle:
                                '${ed.flag} ${ed.languageName} • ${ed.authorName}',
                            c: c,
                            trailing: Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 10, vertical: 5),
                              decoration: BoxDecoration(
                                color: const Color(0xFF10B981).withValues(
                                    alpha: isDark ? 0.20 : 0.12),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                  color: const Color(0xFF10B981).withValues(
                                      alpha: isDark ? 0.40 : 0.25),
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    ed.flag,
                                    style: const TextStyle(fontSize: 14),
                                  ),
                                  const SizedBox(width: 4),
                                  Text(
                                    ed.languageCode.toUpperCase(),
                                    style: const TextStyle(
                                      color: Color(0xFF10B981),
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                  const SizedBox(width: 2),
                                  const Icon(
                                    Icons.arrow_drop_down_rounded,
                                    size: 16,
                                    color: Color(0xFF10B981),
                                  ),
                                ],
                              ),
                            ),
                            onTap: () {
                              TranslationLanguageSheet.show(context);
                            },
                          );
                        },
                      ),

                      // 7. Sliders in reading mode
                      if (!app.isMushafMode && !isMiHafizOnly) ...[
                        SettingDivider(c: c),
                        FontSliderTile(c: c, app: app, isAr: isAr),
                        SettingDivider(c: c),
                        AutoScrollSliderTile(c: c, app: app, isAr: isAr),
                      ],
                      ],

                      // 8. Developer & Admin Menu (compile-time stripped on Play Store / App Store builds)
                      if (kEnableDevAdmin) ...[
                        SettingDivider(c: c),
                        SettingTile(
                          icon: Icons.admin_panel_settings_rounded,
                          title: isId
                              ? 'Developer & Admin Mode'
                              : 'Developer & Admin Mode',
                          subtitle: isId
                              ? 'Unlock Pro internal, diagnostik & Hard Reset (Hanya Dev Build)'
                              : 'Internal Pro unlock, diagnostics & Hard Reset (Dev Build Only)',
                          c: c,
                          trailing: const Icon(
                            Icons.chevron_right_rounded,
                            color: Color(0xFFF59E0B),
                          ),
                          onTap: () => unawaited(
                            DevAdminSheet.showPromptAndOpen(context),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),

              const SizedBox(height: 16),

              // ── Bottom Action Buttons (How to Use & Reset - Single Line Guaranteed) ──
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.center,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // 1. How to Use
                      Material(
                        color: Colors.transparent,
                        child: InkWell(
                          borderRadius: BorderRadius.circular(8),
                          onTap: () {
                            if (Navigator.of(context).canPop()) {
                              Navigator.of(context).pop();
                            }
                            DialogService.showAppGuide(context);
                          },
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 4),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.help_outline_rounded,
                                  size: 13,
                                  color: c.textSecondary.withValues(alpha: 0.65),
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  app.isIndonesian
                                      ? 'Panduan Lengkap'
                                      : 'Complete Guide',
                                  style: TextStyle(
                                    color: c.textSecondary.withValues(alpha: 0.70),
                                    fontSize: 12,
                                    fontWeight: FontWeight.w500,
                                    height: 1.1,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),

                      Container(
                        width: 3,
                        height: 3,
                        margin: const EdgeInsets.symmetric(horizontal: 4),
                        decoration: BoxDecoration(
                          color: c.textSecondary.withValues(alpha: 0.35),
                          shape: BoxShape.circle,
                        ),
                      ),

                      // 3. Reset to Default Settings
                      Material(
                        color: Colors.transparent,
                        child: InkWell(
                          borderRadius: BorderRadius.circular(8),
                          onTap: () async {
                            final prefs =
                                await SharedPreferences.getInstance();
                            final savedSurah = prefs.getInt('last_surah');
                            final savedAyah = prefs.getInt('last_ayah');
                            await prefs.clear();
                            if (savedSurah != null) {
                              await prefs.setInt('last_surah', savedSurah);
                            }
                            if (savedAyah != null) {
                              await prefs.setInt('last_ayah', savedAyah);
                            }
                            if (context.mounted) {
                              await app.load();
                              if (context.mounted) {
                                if (Navigator.of(context).canPop()) {
                                  Navigator.of(context).pop();
                                }
                                app.showSettingsResetBanner();
                              }
                            }
                          },
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 4),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.refresh_rounded,
                                  size: 13,
                                  color:
                                      c.textSecondary.withValues(alpha: 0.65),
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  app.isIndonesian
                                      ? 'Atur Ulang Pengaturan'
                                      : 'Reset Settings',
                                  style: TextStyle(
                                    color: c.textSecondary
                                        .withValues(alpha: 0.70),
                                    fontSize: 12,
                                    fontWeight: FontWeight.w500,
                                    height: 1.1,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),

                      Container(
                        width: 3,
                        height: 3,
                        margin: const EdgeInsets.symmetric(horizontal: 4),
                        decoration: BoxDecoration(
                          color: c.textSecondary.withValues(alpha: 0.35),
                          shape: BoxShape.circle,
                        ),
                      ),

                      // 4. Hard Reset Total (Store-safe full wipe with confirmation)
                      Material(
                        color: Colors.transparent,
                        child: InkWell(
                          borderRadius: BorderRadius.circular(8),
                          onTap: () async {
                            final didReset =
                                await HardResetConfirmDialog.show(context);
                            if (didReset && context.mounted) {
                              if (Navigator.of(context).canPop()) {
                                Navigator.of(context).pop();
                              }
                              app.showSettingsResetBanner();
                            }
                          },
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 4),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.delete_forever_rounded,
                                  size: 13,
                                  color: const Color(0xFFEF4444)
                                      .withValues(alpha: 0.8),
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  app.isIndonesian
                                      ? 'Hard Reset'
                                      : 'Hard Reset',
                                  style: TextStyle(
                                    color: const Color(0xFFEF4444)
                                        .withValues(alpha: 0.85),
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    height: 1.1,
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
              ),
              const SizedBox(height: 8),
            ],
          ),
        );
      },
    );
  }

  static void _showEditNameDialog(
    BuildContext context,
    AppState app,
    bool isDark,
    bool isId,
    dynamic c,
  ) {
    final controller = TextEditingController(text: app.maglisUserName);
    showDialog(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: isDark ? const Color(0xFF1E293B) : Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: const Color(0xFF10B981)
                          .withValues(alpha: isDark ? 0.20 : 0.12),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    alignment: Alignment.center,
                    child: const Icon(Icons.badge_rounded,
                        color: Color(0xFF10B981), size: 20),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      isId ? 'Nama Profil Majelis' : 'Majlis Display Name',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                        color: isDark ? Colors.white : const Color(0xFF0F172A),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                isId
                    ? 'Nama singkat (maks. 4 huruf) yang akan ditampilkan saat bergabung di Majelis.'
                    : 'Short display name (max 4 letters) shown to peers in Majlis.',
                style: TextStyle(fontSize: 12, color: c.muted, height: 1.3),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: controller,
                autofocus: true,
                textCapitalization: TextCapitalization.characters,
                maxLength: 4,
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w900,
                  letterSpacing: 2.0,
                  color: Color(0xFF10B981),
                ),
                decoration: InputDecoration(
                  filled: true,
                  fillColor: isDark
                      ? Colors.white.withValues(alpha: 0.06)
                      : Colors.black.withValues(alpha: 0.04),
                  hintText: isId ? 'MISAL: ZAIN' : 'E.G. JOHN',
                  contentPadding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide(
                      color: isDark
                          ? Colors.white.withValues(alpha: 0.15)
                          : Colors.black.withValues(alpha: 0.12),
                    ),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: const BorderSide(
                        color: Color(0xFF10B981), width: 1.8),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: () => Navigator.of(ctx).pop(),
                    child: Text(
                      isId ? 'Batal' : 'Cancel',
                      style: TextStyle(color: c.muted),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFF10B981),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10)),
                    ),
                    onPressed: () {
                      final val = controller.text.trim().toUpperCase();
                      app.setMaglisUserName(val);
                      Navigator.of(ctx).pop();
                    },
                    child: Text(
                      isId ? 'Simpan' : 'Save',
                      style: const TextStyle(fontWeight: FontWeight.bold),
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
}

// ══════════════════════════════════════════════════════════════════════════════
// 3. FONT SIZE & AUTO-SCROLL SLIDERS
// ══════════════════════════════════════════════════════════════════════════════

class FontSliderTile extends StatefulWidget {
  final ThemeColors c;
  final AppState app;
  final bool isAr;

  const FontSliderTile({
    super.key,
    required this.c,
    required this.app,
    required this.isAr,
  });

  @override
  State<FontSliderTile> createState() => _FontSliderTileState();
}

class _FontSliderTileState extends State<FontSliderTile> {
  late double _localSize;

  @override
  void initState() {
    super.initState();
    _localSize = widget.app.fontSize;
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.c;
    final app = widget.app;
    final isDark = app.isDarkMode;

    return SettingTile(
      iconWidget: const Center(
        child: Text(
          'Aa',
          style: TextStyle(
            color: Color(0xFF10B981),
            fontSize: 16,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.5,
          ),
        ),
      ),
      title: app.isIndonesian ? 'Ukuran Font' : 'Font Size',
      c: c,
      trailing: Row(
        children: [
          Text(
            'أ',
            style: TextStyle(
              fontFamily: 'HafsSmart',
              color: c.muted,
              fontSize: 12,
            ),
          ),
          Expanded(
            child: SliderTheme(
              data: SliderThemeData(
                thumbShape: const RoundSliderThumbShape(
                  enabledThumbRadius: 7,
                ),
                overlayShape: const RoundSliderOverlayShape(
                  overlayRadius: 14,
                ),
                trackHeight: 4,
                activeTrackColor: const Color(0xFF10B981),
                inactiveTrackColor: isDark
                    ? Colors.white.withValues(alpha: 0.12)
                    : Colors.black.withValues(alpha: 0.08),
                thumbColor: const Color(0xFF10B981),
                overlayColor: const Color(0xFF10B981).withValues(alpha: 0.15),
              ),
              child: Slider(
                value: _localSize,
                min: 16.0,
                max: 42.0,
                onChanged: (v) {
                  setState(() => _localSize = v);
                  app.setFontSize(v);
                },
                onChangeEnd: (v) {
                  app.setFontSize(v, persistImmediately: true);
                },
              ),
            ),
          ),
          Text(
            'أ',
            style: TextStyle(
              fontFamily: 'HafsSmart',
              color: c.muted,
              fontSize: 22,
            ),
          ),
        ],
      ),
    );
  }
}

class AutoScrollSliderTile extends StatefulWidget {
  final ThemeColors c;
  final AppState app;
  final bool isAr;

  const AutoScrollSliderTile({
    super.key,
    required this.c,
    required this.app,
    required this.isAr,
  });

  @override
  State<AutoScrollSliderTile> createState() => _AutoScrollSliderTileState();
}

class _AutoScrollSliderTileState extends State<AutoScrollSliderTile> {
  late double _localSpeed;

  @override
  void initState() {
    super.initState();
    _localSpeed = widget.app.autoScrollSpeed.toDouble();
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.c;
    final app = widget.app;
    final isDark = app.isDarkMode;
    final labels = AppState.speedLabels;

    return SettingTile(
      icon: Icons.speed_rounded,
      title: app.isIndonesian ? 'Kecepatan Gulir' : 'Auto-Scroll Speed',
      c: c,
      trailing: Text(
        labels[_localSpeed.toInt()],
        style: const TextStyle(
          color: Color(0xFF10B981),
          fontSize: 14,
          fontWeight: FontWeight.bold,
        ),
      ),
      bottom: SliderTheme(
        data: SliderThemeData(
          thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
          overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
          trackHeight: 4,
          activeTrackColor: const Color(0xFF10B981),
          inactiveTrackColor: isDark
              ? Colors.white.withValues(alpha: 0.12)
              : Colors.black.withValues(alpha: 0.08),
          thumbColor: const Color(0xFF10B981),
          overlayColor: const Color(0xFF10B981).withValues(alpha: 0.15),
          tickMarkShape: const RoundSliderTickMarkShape(tickMarkRadius: 2),
          activeTickMarkColor: Colors.white,
          inactiveTickMarkColor: isDark
              ? Colors.white.withValues(alpha: 0.15)
              : Colors.black.withValues(alpha: 0.12),
        ),
        child: Slider(
          value: _localSpeed,
          min: 0,
          max: (labels.length - 1).toDouble(),
          divisions: labels.length - 1,
          label: labels[_localSpeed.toInt()],
          onChanged: (v) {
            setState(() => _localSpeed = v);
          },
          onChangeEnd: (v) {
            app.setAutoScrollSpeed(v.toInt());
          },
        ),
      ),
    );
  }
}
