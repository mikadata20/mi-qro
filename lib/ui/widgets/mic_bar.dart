import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';
import '../../core/platform_utils.dart';
import '../../core/app_flavor.dart';
import '../../core/app_state.dart';
import '../../core/tv_cast_service.dart';
import '../../core/tv_voice_remote_service.dart';
import '../../core/subscription_service.dart';
import '../../core/maglis_link_service.dart';
import '../../maglis/maglis_controller.dart';
import '../../audio/quran_audio_service.dart';
import '../../audio/screen_recording_service.dart';
import '../../audio/murojaah_audio_mode_sheet.dart';
import '../../audio/pitch_maqam_sheet.dart';
import '../../iqro/iqro_audio_service.dart';
import '../../iqro/iqro_picker_sheet.dart';
import 'dialogs/dialog_base.dart';
import 'dialogs/live_stream_sheet.dart';
import 'dialogs/subscription_paywall_sheet.dart';
import 'dialogs/tv_cast_sheet.dart';
import 'dialogs/tv_remote_voice_sheet.dart';
import '../../mushaf/mushaf_provider.dart';
import 'dialogs/murottal_control_sheet.dart';
import 'dialogs/evaluation_history_sheet.dart';
import 'dialogs/quran_tafsir_chat_sheet.dart';
import 'dialogs/study_sync_sheet.dart';

enum MicBarMode { recording, maglis, maglisRecording, normal }

class BottomActionBar extends StatelessWidget {
  final bool isRecording;
  final bool isLoadingEngine;
  final ThemeColors c;
  final VoidCallback onMic;
  final bool isBlur;
  final VoidCallback onToggleBlur;
  final bool isTajweed;
  final VoidCallback onToggleTajweed;
  final String surahName;
  final VoidCallback onSurahTap;
  final VoidCallback onSettingsTap;
  final VoidCallback? onPlayReciteTap;
  final VoidCallback? onVoiceSearchTap;
  final bool isVoiceSearching;
  final bool isScreenRecording;
  final VoidCallback? onScreenRecordTap;
  final VoidCallback? onOpenRecordingsTap;
  final bool isInMaglis;
  final VoidCallback? onMaglisTap;
  final VoidCallback? onMaglisExitTap;
  final VoidCallback? onMaglisChatTap;
  final String? maglisRoomCode;
  final int maglisPeerCount;
  final bool isRemoteReciting;
  final bool isIqroMode;
  final VoidCallback? onIqroTap;
  final bool isAutoTalqin;
  final VoidCallback? onToggleAutoTalqin;
  final bool isSambungAyat;
  final VoidCallback? onToggleSambungAyat;
  final bool isSideRail;
  final VoidCallback? onHomeTap;
  final VoidCallback? onPrayerViewTap;
  final VoidCallback? onQuickBookmarkTap;

  const BottomActionBar({
    super.key,
    required this.isRecording,
    this.isLoadingEngine = false,
    required this.c,
    required this.onMic,
    required this.isBlur,
    required this.onToggleBlur,
    required this.isTajweed,
    required this.onToggleTajweed,
    required this.surahName,
    required this.onSurahTap,
    required this.onSettingsTap,
    this.onPlayReciteTap,
    this.onVoiceSearchTap,
    this.isVoiceSearching = false,
    this.isScreenRecording = false,
    this.onScreenRecordTap,
    this.onOpenRecordingsTap,
    this.isInMaglis = false,
    this.onMaglisTap,
    this.onMaglisExitTap,
    this.onMaglisChatTap,
    this.maglisRoomCode,
    this.maglisPeerCount = 0,
    this.isRemoteReciting = false,
    this.isIqroMode = false,
    this.onIqroTap,
    this.isAutoTalqin = false,
    this.onToggleAutoTalqin,
    this.isSambungAyat = false,
    this.onToggleSambungAyat,
    this.isSideRail = false,
    this.onHomeTap,
    this.onPrayerViewTap,
    this.onQuickBookmarkTap,
  });

  MicBarMode get mode => isInMaglis
      ? (isRecording ? MicBarMode.maglisRecording : MicBarMode.maglis)
      : (isRecording ? MicBarMode.recording : MicBarMode.normal);

  static Color _btnBg(bool isDark, {bool isActive = false}) => isActive
      ? const Color(0xFF10B981).withValues(alpha: isDark ? 0.22 : 0.15)
      : (isDark ? const Color(0xFF1B2430) : const Color(0xFFF1F5F9));

  static Color _btnBorder(bool isDark, {bool isActive = false}) => isActive
      ? const Color(0xFF10B981).withValues(alpha: isDark ? 0.75 : 0.60)
      : (isDark
          ? Colors.white.withValues(alpha: 0.10)
          : Colors.black.withValues(alpha: 0.08));

  static Color _btnFg(bool isDark, {bool isActive = false}) => isActive
      ? (isDark ? const Color(0xFF10B981) : const Color(0xFF059699))
      : (isDark ? const Color(0xFFE2E8F0) : const Color(0xFF1E293B));

  @override
  Widget build(BuildContext context) {
    final app = AppState.instance;
    final bool isDark = app.isDarkMode;
    final bool isAr = app.isArabic;

    if (isSideRail) {
      return _buildSideActionRail(
        context,
        layout: app.layoutMetrics(context),
        isDark: isDark,
        isAr: isAr,
      );
    }

    return SafeArea(
      top: false,
      child: RepaintBoundary(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final double maxW = constraints.maxWidth;
            final layout = app.layoutMetrics(context);
            final bool isTv = layout.isTv;
            final bool isTablet = layout.isTablet;
            final bool isNarrow = !layout.isWide && maxW < 360.0;

            if (mode == MicBarMode.normal) {
              return _buildProNormalDock(
                context,
                maxW: maxW,
                layout: layout,
                isDark: isDark,
                isAr: isAr,
              );
            }

            if (mode == MicBarMode.recording) {
              return _buildCenteredRecordingDock(
                context,
                maxW: maxW,
                layout: layout,
                isDark: isDark,
                isAr: isAr,
              );
            }

            final double dockHeight = isTv
                ? 58.0
                : (isTablet ? 52.0 : (isNarrow ? 46.0 : 48.0));
            final double dockRadius = isTv ? 24.0 : 20.0;
            const double hPad = 8.0;
            const double borderW = 1.1;
            const double rightTuck = 4.0;
            final double btnHeight = isTv
                ? 46.0
                : (isTablet ? 41.0 : (isNarrow ? 36.0 : 38.0));

            const double protrusion = 4.0;
            final double recHeight = dockHeight + (protrusion * 2.0);
            final double micWidth = isTv
                ? 74.0
                : (isTablet ? 68.0 : (isNarrow ? 56.0 : 62.0));

            final double stdBtnWidth = isTv
                ? 46.0
                : (isTablet
                    ? 41.0
                    : (isNarrow ? 30.0 : (maxW < 400.0 ? 33.5 : 37.0)));
            final double gap = isTv
                ? 8.0
                : (isTablet ? 6.5 : (isNarrow ? 2.5 : (maxW < 400.0 ? 3.5 : 5.0)));
            final double maglisGap =
                isTv ? 10.0 : (isTablet ? 9.0 : (isNarrow ? 6.0 : 8.0));

            final int baseRecCount = (onToggleAutoTalqin != null ? 1 : 0) +
                (onToggleSambungAyat != null ? 1 : 0) +
                2;
            final int recBtnCount =
                onPrayerViewTap != null ? baseRecCount + 1 : baseRecCount;
            final double maxNormalCap =
                isTv ? 620.0 : (isTablet ? 540.0 : 460.0);
            final double normalWidth = math.min(maxW - 20.0, maxNormalCap);
            final double recordingWidth =
                micWidth + (stdBtnWidth * recBtnCount) + (gap * recBtnCount) + 22.0;

            final double maxMaglisCap =
                isTv ? 460.0 : (isTablet ? 400.0 : 344.0);
            final double maglisWidth = math.min(maxW - 28.0, maxMaglisCap);
            final double maglisRightMargin =
                math.max(14.0, (maxW - maglisWidth) / 2.0);

            final double targetWidth = switch (mode) {
              MicBarMode.recording => recordingWidth,
              MicBarMode.maglis || MicBarMode.maglisRecording => maglisWidth,
              MicBarMode.normal => normalWidth,
            };

            final double normalRightMargin =
                math.max(10.0, (maxW - normalWidth) / 2.0);
            final double rightMargin =
                (mode == MicBarMode.maglis || mode == MicBarMode.maglisRecording)
                    ? maglisRightMargin
                    : normalRightMargin;

            final int normalBtnCount = 2 +
                (onIqroTap != null ? 1 : 0) +
                (onVoiceSearchTap != null ? 1 : 0) +
                (onPlayReciteTap != null ? 1 : 0);
            final double minNormalActionWidth =
                (stdBtnWidth * normalBtnCount) + (gap * normalBtnCount) + 72.0;
            const double minMaglisActionWidth = 220.0;

            final Color pillBg =
                isDark ? const Color(0xF40F151D) : const Color(0xFAFFFFFF);
            final Color pillBorder = isRecording
                ? const Color(0xFFF43F5E)
                    .withValues(alpha: isDark ? 0.42 : 0.30)
                : (isDark
                    ? Colors.white.withValues(alpha: 0.12)
                    : Colors.black.withValues(alpha: 0.08));

            return Padding(
              padding: EdgeInsets.only(
                bottom: 10.0 - protrusion,
                right: rightMargin,
                left: 10.0,
              ),
              child: Align(
                alignment: Alignment.bottomRight,
                child: SizedBox(
                  width: targetWidth,
                  height: recHeight,
                  child: Stack(
                    clipBehavior: Clip.none,
                    alignment: Alignment.centerRight,
                    children: [
                      // 1. Floating Capsule Back Chassis
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 200),
                        curve: Curves.easeOutCubic,
                        width: targetWidth,
                        height: dockHeight,
                        margin: const EdgeInsets.only(right: rightTuck),
                        padding: const EdgeInsets.only(left: hPad),
                        decoration: BoxDecoration(
                          color: pillBg,
                          borderRadius: BorderRadius.circular(dockRadius),
                          border: Border.all(
                            color: pillBorder,
                            width: borderW,
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: isRecording
                                  ? const Color(0xFFF43F5E).withValues(
                                      alpha: isDark ? 0.22 : 0.12,
                                    )
                                  : Colors.black.withValues(
                                      alpha: isDark ? 0.38 : 0.08,
                                    ),
                              blurRadius: 16,
                              offset: const Offset(0, 4),
                            ),
                          ],
                        ),
                        child: Directionality(
                          textDirection: TextDirection.rtl,
                          child: Row(
                            children: [
                              SizedBox(
                                width: micWidth - rightTuck - borderW + 4.0,
                              ),
                              SizedBox(
                                width:
                                    (mode == MicBarMode.maglis || mode == MicBarMode.maglisRecording) ? maglisGap : gap,
                              ),
                              Expanded(
                                child: AnimatedSwitcher(
                                  duration: const Duration(milliseconds: 160),
                                  switchInCurve: Curves.easeOutCubic,
                                  switchOutCurve: Curves.easeInCubic,
                                  layoutBuilder:
                                      (currentChild, previousChildren) {
                                    return Stack(
                                      clipBehavior: Clip.hardEdge,
                                      alignment: Alignment.centerRight,
                                      children: [
                                        ...previousChildren.map(
                                          (w) => IgnorePointer(child: w),
                                        ),
                                        if (currentChild != null) currentChild,
                                      ],
                                    );
                                  },
                                  child: switch (mode) {
                                    // CASE 1: SOLO RECORDING (Compact Tarteel Pill)
                                    MicBarMode.recording =>
                                      SingleChildScrollView(
                                        key: const ValueKey('mode_recording'),
                                        scrollDirection: Axis.horizontal,
                                        physics:
                                            const NeverScrollableScrollPhysics(),
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            _buildActionButton(
                                              child: Icon(
                                                isBlur
                                                    ? Icons
                                                        .visibility_off_rounded
                                                    : Icons.visibility_outlined,
                                                size: 19.5,
                                                color: _btnFg(
                                                  isDark,
                                                  isActive: isBlur,
                                                ),
                                              ),
                                              tooltip: isAr
                                                  ? 'إخفاء الآيات'
                                                  : 'Sembunyikan Ayat',
                                              isActive: isBlur,
                                              isDark: isDark,
                                              borderlessWhenInactive: true,
                                              width: stdBtnWidth,
                                              height: btnHeight,
                                              dockHeight: dockHeight,
                                              onTap: onToggleBlur,
                                            ),
                                            SizedBox(width: gap),
                                            _buildActionButton(
                                              child: Icon(
                                                isTajweed
                                                    ? Icons
                                                        .record_voice_over_rounded
                                                    : Icons
                                                        .record_voice_over_outlined,
                                                size: 19.0,
                                                color: _btnFg(
                                                  isDark,
                                                  isActive: isTajweed,
                                                ),
                                              ),
                                              tooltip: isAr
                                                  ? 'أحكام التجويد'
                                                  : 'Pemeriksa Tajwid',
                                              isActive: isTajweed,
                                              isDark: isDark,
                                              borderlessWhenInactive: true,
                                              width: stdBtnWidth,
                                              height: btnHeight,
                                              dockHeight: dockHeight,
                                              onTap: onToggleTajweed,
                                            ),
                                            if (onToggleAutoTalqin != null) ...[
                                              SizedBox(width: gap),
                                              _buildActionButton(
                                                child: Icon(
                                                  isAutoTalqin
                                                      ? Icons.hearing_rounded
                                                      : Icons.hearing_outlined,
                                                  size: 19.0,
                                                  color: _btnFg(
                                                    isDark,
                                                    isActive: isAutoTalqin,
                                                  ),
                                                ),
                                                tooltip: app.isIndonesian
                                                    ? 'Auto-Talqin (Bantu Saat Lupa)'
                                                    : (isAr
                                                        ? 'التلقين التلقائي'
                                                        : 'Auto-Talqin'),
                                                isActive: isAutoTalqin,
                                                isDark: isDark,
                                                borderlessWhenInactive: true,
                                                width: stdBtnWidth,
                                                height: btnHeight,
                                                dockHeight: dockHeight,
                                                onTap: onToggleAutoTalqin!,
                                              ),
                                            ],
                                            if (onToggleSambungAyat != null) ...[
                                              SizedBox(width: gap),
                                              _buildActionButton(
                                                child: Icon(
                                                  isSambungAyat
                                                      ? Icons.import_contacts_rounded
                                                      : Icons.import_contacts_outlined,
                                                  size: 19.0,
                                                  color: _btnFg(
                                                    isDark,
                                                    isActive: isSambungAyat,
                                                  ),
                                                ),
                                                tooltip: app.isIndonesian
                                                    ? 'Sambung Ayat (AI Lanjutkan Bacaan)'
                                                    : (isAr
                                                        ? 'متابعة الآية'
                                                        : 'Verse Relay'),
                                                isActive: isSambungAyat,
                                                isDark: isDark,
                                                borderlessWhenInactive: true,
                                                width: stdBtnWidth,
                                                height: btnHeight,
                                                dockHeight: dockHeight,
                                                onTap: onToggleSambungAyat!,
                                              ),
                                            ],
                                            if (onPrayerViewTap != null) ...[
                                              SizedBox(width: gap),
                                              _buildActionButton(
                                                child: SujudIcon(
                                                  size: 21.0,
                                                  color: _btnFg(isDark),
                                                ),
                                                tooltip: app.isIndonesian
                                                    ? 'Mode Prayer'
                                                    : (isAr
                                                        ? 'وضع الصلاة'
                                                        : 'Prayer View'),
                                                isActive: false,
                                                isDark: isDark,
                                                borderlessWhenInactive: true,
                                                width: stdBtnWidth,
                                                height: btnHeight,
                                                dockHeight: dockHeight,
                                                onTap: onPrayerViewTap!,
                                              ),
                                            ],
                                          ],
                                        ),
                                      ),

                                    // CASE 2: MAGLIS SESSION (Minimal & Breathable)
                                    MicBarMode.maglis ||
                                    MicBarMode.maglisRecording =>
                                      _NonOverflowingActionRow(
                                        key: const ValueKey('mode_maglis'),
                                        minWidth: minMaglisActionWidth,
                                        child: Row(
                                          children: [
                                            // 1. Quick Reading Tools (Surah, Blur, Tajweed, Settings)
                                            Expanded(
                                              child: Stack(
                                                clipBehavior: Clip.none,
                                                children: [
                                                  _buildActionButton(
                                                    child: Icon(
                                                      Icons.tune_rounded,
                                                      size: 20.0,
                                                      color: isScreenRecording
                                                          ? const Color(0xFFE11D48)
                                                          : _btnFg(
                                                              isDark,
                                                              isActive: isBlur || isTajweed,
                                                            ),
                                                    ),
                                                    tooltip: app.isIndonesian
                                                        ? 'Alat Baca & Surah'
                                                        : (isAr
                                                            ? 'أدوات القراءة والسورة'
                                                            : 'Reading Tools & Surah'),
                                                    isActive: isBlur || isTajweed || isScreenRecording,
                                                    isDark: isDark,
                                                    borderlessWhenInactive: true,
                                                    height: btnHeight,
                                                    dockHeight: dockHeight,
                                                    onTap: () =>
                                                        _showMaglisToolsSheet(context),
                                                  ),
                                                  if (isBlur || isTajweed || isScreenRecording)
                                                    Positioned(
                                                      top: 6,
                                                      right: 6,
                                                      child: Container(
                                                        width: 7,
                                                        height: 7,
                                                        decoration: BoxDecoration(
                                                          color: isScreenRecording
                                                              ? const Color(0xFFE11D48)
                                                              : const Color(0xFF10B981),
                                                          shape: BoxShape.circle,
                                                        ),
                                                      ),
                                                    ),
                                                ],
                                              ),
                                            ),
                                            SizedBox(width: maglisGap),
                                            // 2. Raise Hand / Turn-Taking
                                            Expanded(
                                              child: AnimatedBuilder(
                                                animation: MaglisController.instance,
                                                builder: (context, _) {
                                                  final maglis = MaglisController.instance;
                                                  final bool raised = maglis.isHandRaised;
                                                  final int queueCount = maglis.tadarusQueue.length;
                                                  final bool isMyTurn =
                                                      maglis.nextInQueue == maglis.localPeerId;

                                                  return Stack(
                                                    clipBehavior: Clip.none,
                                                    children: [
                                                      _buildActionButton(
                                                        child: Icon(
                                                          raised
                                                              ? Icons.pan_tool_rounded
                                                              : Icons.pan_tool_outlined,
                                                          size: 19.0,
                                                          color: isMyTurn
                                                              ? const Color(0xFF10B981)
                                                              : (raised
                                                                  ? const Color(0xFFF59E0B)
                                                                  : _btnFg(isDark)),
                                                        ),
                                                        tooltip: app.isIndonesian
                                                            ? (raised
                                                                ? 'Turunkan Tangan (Batal Antre)'
                                                                : 'Angkat Tangan (Antre Giliran)')
                                                            : (isAr
                                                                ? 'رفع اليد للتلاوة'
                                                                : 'Raise Hand to Recite'),
                                                        isActive: raised || isMyTurn,
                                                        isDark: isDark,
                                                        borderlessWhenInactive: true,
                                                        height: btnHeight,
                                                        dockHeight: dockHeight,
                                                        onTap: () {
                                                          maglis.toggleRaiseHand();
                                                        },
                                                      ),
                                                      if (queueCount > 0)
                                                        Positioned(
                                                          top: 3,
                                                          right: 4,
                                                          child: Container(
                                                            padding: const EdgeInsets.all(2.5),
                                                            decoration: BoxDecoration(
                                                              color: isMyTurn
                                                                  ? const Color(0xFF10B981)
                                                                  : const Color(0xFFF59E0B),
                                                              shape: BoxShape.circle,
                                                            ),
                                                            constraints: const BoxConstraints(
                                                                minWidth: 14, minHeight: 14),
                                                            alignment: Alignment.center,
                                                            child: Text(
                                                              '$queueCount',
                                                              style: const TextStyle(
                                                                color: Colors.white,
                                                                fontSize: 8,
                                                                fontWeight: FontWeight.w900,
                                                              ),
                                                            ),
                                                          ),
                                                        ),
                                                    ],
                                                  );
                                                },
                                              ),
                                            ),
                                            // 3. Pass Turn / Oper Giliran (only when active/queued)
                                            AnimatedBuilder(
                                              animation: MaglisController.instance,
                                              builder: (context, _) {
                                                final maglis = MaglisController.instance;
                                                final bool canPass = isRecording ||
                                                    maglis.isLocalReciting ||
                                                    (maglis.isHost &&
                                                        maglis.tadarusQueue.isNotEmpty);
                                                if (!canPass) return const SizedBox.shrink();

                                                return Container(
                                                  width: stdBtnWidth,
                                                  margin: EdgeInsets.only(right: maglisGap),
                                                  child: _buildActionButton(
                                                    child: const Icon(
                                                      Icons.skip_next_rounded,
                                                      size: 21.0,
                                                      color: Color(0xFF10B981),
                                                    ),
                                                    tooltip: app.isIndonesian
                                                        ? 'Oper Giliran Membaca'
                                                        : (isAr
                                                            ? 'تمرير الدور للتالي'
                                                            : 'Pass Turn to Next'),
                                                    isActive: true,
                                                    isDark: isDark,
                                                    width: stdBtnWidth,
                                                    height: btnHeight,
                                                    dockHeight: dockHeight,
                                                    onTap: () {
                                                      maglis.passTurnToNext();
                                                    },
                                                  ),
                                                );
                                              },
                                            ),
                                            SizedBox(width: maglisGap),
                                            // 4. Majlis Chat
                                            Expanded(
                                              child: ValueListenableBuilder<int>(
                                                valueListenable:
                                                    MaglisController.instance.unreadChatCount,
                                                builder: (context, unreadCount, _) {
                                                  final bool hasUnread = unreadCount > 0;
                                                  return Stack(
                                                    clipBehavior: Clip.none,
                                                    children: [
                                                      _buildActionButton(
                                                        child: Icon(
                                                          Icons.chat_bubble_outline_rounded,
                                                          size: 19.0,
                                                          color: hasUnread
                                                              ? const Color(0xFF10B981)
                                                              : _btnFg(isDark),
                                                        ),
                                                        tooltip: app.isIndonesian
                                                            ? 'Obrolan Majlis'
                                                            : (isAr
                                                                ? 'محادثة المجلس'
                                                                : 'Majlis Chat'),
                                                        isActive: hasUnread,
                                                        isDark: isDark,
                                                        borderlessWhenInactive: true,
                                                        height: btnHeight,
                                                        dockHeight: dockHeight,
                                                        onTap: onMaglisChatTap ?? () {},
                                                      ),
                                                      if (hasUnread)
                                                        Positioned(
                                                          top: 5,
                                                          right: 5,
                                                          child: Container(
                                                            width: 8,
                                                            height: 8,
                                                            decoration: const BoxDecoration(
                                                              color: Color(0xFF10B981),
                                                              shape: BoxShape.circle,
                                                            ),
                                                          ),
                                                        ),
                                                    ],
                                                  );
                                                },
                                              ),
                                            ),
                                            SizedBox(width: maglisGap),
                                            // 5. Leave Majlis (Clean soft-rose button)
                                            Expanded(
                                              child: _buildLeaveButton(
                                                height: btnHeight,
                                                dockHeight: dockHeight,
                                                isDark: isDark,
                                                isAr: isAr,
                                                onTap: onMaglisExitTap ?? () {},
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),

                                    // CASE 3: NORMAL READING (Clean Tarteel AI Style)
                                    MicBarMode.normal =>
                                      _NonOverflowingActionRow(
                                        key: const ValueKey('mode_normal'),
                                        minWidth: minNormalActionWidth,
                                        child: Row(
                                          children: [
                                            _buildMaglisEntryButton(
                                              isDark: isDark,
                                              isAr: isAr,
                                              width: stdBtnWidth,
                                              height: btnHeight,
                                              dockHeight: dockHeight,
                                              showNewBadge:
                                                  app.showMaglisNewBadge,
                                              onTap: onMaglisTap ?? () {},
                                            ),
                                            SizedBox(width: gap),
                                            Expanded(
                                              child: _buildSurahPill(
                                                isDark: isDark,
                                                isAr: isAr,
                                                isNarrow: isNarrow,
                                                height: btnHeight,
                                                dockHeight: dockHeight,
                                              ),
                                            ),
                                            if (onIqroTap != null) ...[
                                              SizedBox(width: gap),
                                              _buildActionButton(
                                                child: Column(
                                                  mainAxisAlignment:
                                                      MainAxisAlignment.center,
                                                  children: [
                                                    Icon(
                                                      Icons.auto_stories_rounded,
                                                      size: 16.5,
                                                      color: _btnFg(
                                                        isDark,
                                                        isActive: isIqroMode,
                                                      ),
                                                    ),
                                                    Text(
                                                      'IQRO',
                                                      style: TextStyle(
                                                        fontFamily: 'cairo',
                                                        fontSize: 7.5,
                                                        height: 1.0,
                                                        fontWeight:
                                                            FontWeight.w800,
                                                        color: _btnFg(
                                                          isDark,
                                                          isActive: isIqroMode,
                                                        ),
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                                tooltip: isAr
                                                    ? 'تعلم اقرأ (١-٦)'
                                                    : "Belajar Iqro' (Jilid 1–6)",
                                                isActive: isIqroMode,
                                                isDark: isDark,
                                                borderlessWhenInactive: true,
                                                width: stdBtnWidth,
                                                height: btnHeight,
                                                dockHeight: dockHeight,
                                                onTap: onIqroTap!,
                                              ),
                                            ],
                                            if (onVoiceSearchTap != null) ...[
                                              SizedBox(width: gap),
                                              _buildActionButton(
                                                child: SizedBox(
                                                  width: 22,
                                                  height: 22,
                                                  child: Stack(
                                                    clipBehavior: Clip.none,
                                                    alignment: Alignment.center,
                                                    children: [
                                                      Icon(
                                                        Icons.search_rounded,
                                                        size: 20.0,
                                                        color: _btnFg(
                                                          isDark,
                                                          isActive:
                                                              isVoiceSearching,
                                                        ),
                                                      ),
                                                      Positioned(
                                                        right: -1,
                                                        bottom: 0,
                                                        child: Container(
                                                          padding:
                                                              const EdgeInsets
                                                                  .all(1),
                                                          decoration:
                                                              BoxDecoration(
                                                            color: isDark
                                                                ? const Color(
                                                                    0xFF0F151D)
                                                                : Colors.white,
                                                            shape:
                                                                BoxShape.circle,
                                                          ),
                                                          child: const Icon(
                                                            Icons.mic_rounded,
                                                            size: 9.5,
                                                            color: Color(
                                                                0xFF10B981),
                                                          ),
                                                        ),
                                                      ),
                                                    ],
                                                  ),
                                                ),
                                                tooltip: app.isIndonesian
                                                    ? 'Cari Ayat dengan Suara'
                                                    : (isAr
                                                        ? 'البحث الصوتي عن الآية'
                                                        : 'Voice Verse Search'),
                                                isActive: isVoiceSearching,
                                                isDark: isDark,
                                                borderlessWhenInactive: true,
                                                width: stdBtnWidth,
                                                height: btnHeight,
                                                dockHeight: dockHeight,
                                                onTap: onVoiceSearchTap!,
                                              ),
                                            ],
                                            if (onPlayReciteTap != null) ...[
                                              SizedBox(width: gap),
                                              ListenableBuilder(
                                                listenable: Listenable.merge([
                                                  QuranAudioService
                                                      .instance.isPlayingNotifier,
                                                  QuranAudioService
                                                      .instance.playbackModeNotifier,
                                                  IqroAudioService
                                                      .instance.isPlayingNotifier,
                                                ]),
                                                builder: (context, _) {
                                                  final isPlaying = isIqroMode
                                                      ? IqroAudioService.instance
                                                          .isPlayingNotifier.value
                                                      : QuranAudioService.instance
                                                          .isPlayingNotifier.value;
                                                  final mode = QuranAudioService
                                                      .instance.playbackModeNotifier.value;
                                                  final bool hasTransDot = !isIqroMode &&
                                                      mode.includesTranslation;
                                                  return GestureDetector(
                                                    behavior: HitTestBehavior.translucent,
                                                    onLongPress: isIqroMode
                                                        ? null
                                                        : () => MurottalControlSheet.show(context),
                                                    child: _buildActionButton(
                                                      child: Stack(
                                                        clipBehavior: Clip.none,
                                                        alignment: Alignment.center,
                                                        children: [
                                                          Icon(
                                                            isPlaying
                                                                ? Icons.pause_rounded
                                                                : Icons
                                                                    .play_arrow_rounded,
                                                            size: 22.0,
                                                            color: isPlaying
                                                                ? const Color(
                                                                    0xFF10B981)
                                                                : _btnFg(isDark),
                                                          ),
                                                          if (hasTransDot)
                                                            Positioned(
                                                              top: -2,
                                                              right: -5,
                                                              child: Container(
                                                                padding: const EdgeInsets.symmetric(
                                                                  horizontal: 3,
                                                                  vertical: 0.5,
                                                                ),
                                                                decoration: BoxDecoration(
                                                                  color: const Color(0xFF0EA5E9),
                                                                  borderRadius:
                                                                      BorderRadius.circular(4),
                                                                ),
                                                                child: Text(
                                                                  mode ==
                                                                          QuranAudioPlaybackMode
                                                                              .indonesianTranslationOnly
                                                                      ? 'ID'
                                                                      : '+Arti',
                                                                  style: const TextStyle(
                                                                    color: Colors.white,
                                                                    fontSize: 6.8,
                                                                    fontWeight: FontWeight.w900,
                                                                    height: 1.1,
                                                                  ),
                                                                ),
                                                              ),
                                                            ),
                                                        ],
                                                      ),
                                                      tooltip: isIqroMode
                                                          ? (isPlaying
                                                              ? 'Hentikan Audio Iqro'
                                                              : 'Putar Lafal Iqro')
                                                          : '${isPlaying ? "Jeda" : "Putar"} (${mode.shortLabel}) • Tahan: Atur Murottal / +Arti',
                                                      isActive: isPlaying,
                                                      isDark: isDark,
                                                      borderlessWhenInactive:
                                                          true,
                                                      width: stdBtnWidth,
                                                      height: btnHeight,
                                                      dockHeight: dockHeight,
                                                      onTap: onPlayReciteTap!,
                                                    ),
                                                  );
                                                },
                                              ),
                                            ],
                                            SizedBox(width: gap),
                                            Tooltip(
                                              message: isAr
                                                  ? 'الرئيسية (اضغط مطولاً للإعدادات)'
                                                  : (app.isIndonesian
                                                      ? 'Beranda (Tahan: Pengaturan)'
                                                      : 'Home (Hold: Settings)'),
                                              waitDuration: const Duration(
                                                  milliseconds: 350),
                                              child: Material(
                                                color: Colors.transparent,
                                                child: InkWell(
                                                  key: const ValueKey(
                                                      'footer_home_button'),
                                                  borderRadius:
                                                      BorderRadius.circular(12),
                                                  onTap: onHomeTap ??
                                                      onSettingsTap,
                                                  onLongPress: onSettingsTap,
                                                  child: SizedBox(
                                                    width: stdBtnWidth,
                                                    height: dockHeight,
                                                    child: Center(
                                                      child: Container(
                                                        width: stdBtnWidth,
                                                        height: btnHeight,
                                                        alignment:
                                                            Alignment.center,
                                                        decoration:
                                                            BoxDecoration(
                                                          gradient:
                                                              LinearGradient(
                                                            begin: Alignment
                                                                .topLeft,
                                                            end: Alignment
                                                                .bottomRight,
                                                            colors: [
                                                              const Color(
                                                                      0xFFFDE047)
                                                                  .withValues(
                                                                alpha: isDark
                                                                    ? 0.22
                                                                    : 0.26,
                                                              ),
                                                              const Color(
                                                                      0xFFF59E0B)
                                                                  .withValues(
                                                                alpha: isDark
                                                                    ? 0.14
                                                                    : 0.16,
                                                              ),
                                                            ],
                                                          ),
                                                          borderRadius:
                                                              BorderRadius
                                                                  .circular(12),
                                                          border: Border.all(
                                                            color: const Color(
                                                                    0xFFF59E0B)
                                                                .withValues(
                                                              alpha: isDark
                                                                  ? 0.55
                                                                  : 0.45,
                                                            ),
                                                            width: 1.0,
                                                          ),
                                                        ),
                                                        child: Icon(
                                                          Icons.home_rounded,
                                                          size: 22.0,
                                                          color: isDark
                                                              ? const Color(
                                                                  0xFFFACC15)
                                                              : const Color(
                                                                  0xFFEAB308),
                                                          shadows: const [
                                                            Shadow(
                                                              color: Color(
                                                                  0x66B45309),
                                                              blurRadius: 5,
                                                              offset:
                                                                  Offset(0, 1),
                                                            ),
                                                          ],
                                                        ),
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                  },
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),

                    // 2. Protruding Hero Record Key (Flush with right edge)
                      Positioned(
                        top: 0.0,
                        bottom: 0.0,
                        right: 0.0,
                        child: _buildMicButton(
                          width: micWidth,
                          height: recHeight,
                          isDark: isDark,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  void _openTafsirChat(BuildContext context) {
    HapticFeedback.selectionClick();
    final app = AppState.instance;
    final ctrl = app.highlightingController;
    final int curPage =
        app.currentMushafPage.value > 0 ? app.currentMushafPage.value : 1;
    final int selSurah = (ctrl != null && ctrl.targetSurah > 0)
        ? ctrl.targetSurah
        : app.lastSurah;
    final int selAyah = ctrl?.activeAyah.value ?? app.lastAyah;
    int ctxSurah = selSurah;
    int ctxAyah = selAyah;
    if (app.isMushafMode) {
      final onPage = MushafProvider.instance.isAyahOnPage(
        pageNumber: curPage,
        surah: selSurah,
        ayah: selAyah,
      );
      if (!onPage) {
        final first = MushafProvider.instance.getFirstAyahOnPage(curPage);
        if (first != null) {
          ctxSurah = first.$1;
          ctxAyah = first.$2;
        }
      }
    }
    QuranTafsirChatSheet.show(
      context,
      contextSurah: ctxSurah,
      contextAyah: ctxAyah,
    );
  }

  /// Pro symmetric normal reading dock:
  /// Left: [Home] [Play] [Trace] [AI Tafsir] | Center: [Glowing Green Mic] | Right: [Majlis] [Translate] [Voice Search] [Surah Search]
  Widget _buildProNormalDock(
    BuildContext context, {
    required double maxW,
    required DeviceLayoutMetrics layout,
    required bool isDark,
    required bool isAr,
  }) {
    final app = AppState.instance;
    final bool isId = app.isIndonesian;
    final bool isTv = layout.isTv;
    final bool isVeryNarrow = !layout.isWide && maxW < 345.0;
    final bool isNarrow = !layout.isWide && maxW < 385.0;
    final bool isMiHafizOnly =
        AppFlavorConfig.current.flavor == AppFlavor.mihafiz;
    final bool showTracePen = !isIqroMode && app.isMushafMode;
    final bool showAiChatBtn = !isIqroMode && !isMiHafizOnly;
    final bool showMaglisBtn = !isIqroMode && !isMiHafizOnly && onMaglisTap != null;
    final bool showTranslateBtn = !isIqroMode;
    final bool hasExtraButtons =
        showTracePen || showAiChatBtn || showMaglisBtn || showTranslateBtn;

    final double maxCap = isTv ? 464.0 : (hasExtraButtons ? 404.0 : 296.0);
    final double targetWidth = math.min(maxW - 14.0, maxCap);
    final double dockHeight = isTv ? 44.0 : 38.0;
    final double outerHeight = dockHeight + 8.0;
    final double orbWidth =
        isTv ? 54.0 : (isVeryNarrow ? 42.0 : (isNarrow ? 45.0 : 48.0));
    final double orbHeight = dockHeight + 6.0;
    final double btnHeight = isTv ? 34.0 : 30.0;
    final double btnWidth = isTv
        ? 38.0
        : (isVeryNarrow
            ? 25.5
            : (isNarrow
                ? (hasExtraButtons ? 28.5 : 30.0)
                : (hasExtraButtons ? 31.0 : 33.0)));
    final double itemGap = hasExtraButtons
        ? (isVeryNarrow ? 2.0 : (isNarrow ? 3.0 : 5.0))
        : 8.0;

    final Color pillBg =
        isDark ? const Color(0xF50F151D) : const Color(0xFAFFFFFF);
    final Color pillBorder = isDark
        ? Colors.white.withValues(alpha: 0.14)
        : Colors.black.withValues(alpha: 0.08);

    return Padding(
      padding: const EdgeInsets.only(bottom: 4.0, left: 6.0, right: 6.0),
      child: Center(
        child: SizedBox(
          width: targetWidth,
          height: outerHeight,
          child: Stack(
            alignment: Alignment.center,
            clipBehavior: Clip.none,
            children: [
              // Frosted capsule chassis
              Container(
                width: targetWidth,
                height: dockHeight,
                padding: EdgeInsets.symmetric(
                  horizontal: isVeryNarrow ? 6.0 : 8.0,
                ),
                decoration: BoxDecoration(
                  color: pillBg,
                  borderRadius: BorderRadius.circular(24.0),
                  border: Border.all(color: pillBorder, width: 1.1),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: isDark ? 0.42 : 0.10),
                      blurRadius: 18,
                      offset: const Offset(0, 6),
                    ),
                  ],
                ),
                child: Row(
                  children: [
                    // Left 1: Home
                    Tooltip(
                      message: isAr
                          ? 'الرئيسية'
                          : (isId ? 'Beranda (Tahan: Pengaturan)' : 'Home'),
                      child: Material(
                        color: Colors.transparent,
                        child: InkWell(
                          key: const ValueKey('footer_home_button'),
                          borderRadius: BorderRadius.circular(12),
                          onTap: onHomeTap ?? onSettingsTap,
                          onLongPress: onSettingsTap,
                          child: Container(
                            width: btnWidth,
                            height: btnHeight,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                colors: [
                                  const Color(0xFFFDE047)
                                      .withValues(alpha: isDark ? 0.22 : 0.28),
                                  const Color(0xFFF59E0B)
                                      .withValues(alpha: isDark ? 0.14 : 0.18),
                                ],
                              ),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: const Color(0xFFFBBF24)
                                    .withValues(alpha: isDark ? 0.45 : 0.55),
                              ),
                            ),
                            child: const Icon(
                              Icons.home_rounded,
                              size: 21,
                              color: Color(0xFFEAB308),
                            ),
                          ),
                        ),
                      ),
                    ),
                    SizedBox(width: itemGap),
                    // Left 2: Play Murottal
                    ListenableBuilder(
                      listenable: Listenable.merge([
                        QuranAudioService.instance.isPlayingNotifier,
                        QuranAudioService.instance.playbackModeNotifier,
                        IqroAudioService.instance.isPlayingNotifier,
                      ]),
                      builder: (context, _) {
                        final isPlaying = isIqroMode
                            ? IqroAudioService.instance.isPlayingNotifier.value
                            : QuranAudioService.instance.isPlayingNotifier.value;
                        final pMode =
                            QuranAudioService.instance.playbackModeNotifier.value;
                        final bool hasTransDot =
                            !isIqroMode && pMode.includesTranslation;
                        return GestureDetector(
                          behavior: HitTestBehavior.translucent,
                          onLongPress: isIqroMode
                              ? null
                              : () => MurottalControlSheet.show(context),
                          child: _buildActionButton(
                            child: Stack(
                              clipBehavior: Clip.none,
                              alignment: Alignment.center,
                              children: [
                                Icon(
                                  isPlaying
                                      ? Icons.pause_rounded
                                      : Icons.play_arrow_rounded,
                                  size: 22.0,
                                  color: isPlaying
                                      ? const Color(0xFF10B981)
                                      : _btnFg(isDark),
                                ),
                                if (hasTransDot)
                                  Positioned(
                                    top: -2,
                                    right: -5,
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 3,
                                        vertical: 0.5,
                                      ),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFF0EA5E9),
                                        borderRadius: BorderRadius.circular(4),
                                      ),
                                      child: Text(
                                        pMode ==
                                                QuranAudioPlaybackMode
                                                    .indonesianTranslationOnly
                                            ? 'ID'
                                            : '+Arti',
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 6.8,
                                          fontWeight: FontWeight.w900,
                                          height: 1.1,
                                        ),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                            tooltip: isId
                                ? '${isPlaying ? "Jeda" : "Putar"} Murottal'
                                : '${isPlaying ? "Pause" : "Play"} Murottal',
                            isActive: isPlaying,
                            isDark: isDark,
                            borderlessWhenInactive: true,
                            width: btnWidth,
                            height: btnHeight,
                            dockHeight: dockHeight,
                            onTap: onPlayReciteTap ?? () {},
                          ),
                        );
                      },
                    ),
                    if (showTracePen) ...[
                      SizedBox(width: itemGap),
                      // Left 3: Mushaf Tulis (Traceable Quran Pen)
                      ValueListenableBuilder<bool>(
                        valueListenable: app.mushafTraceModeNotifier,
                        builder: (context, isTracing, _) {
                          return _buildActionButton(
                            key: const ValueKey('footer_mushaf_trace_pen_button'),
                            child: Icon(
                              Icons.draw_rounded,
                              size: 19.5,
                              color: isTracing
                                  ? const Color(0xFF0EA5E9)
                                  : _btnFg(isDark),
                            ),
                            tooltip: isId
                                ? 'Mushaf Tulis (Tebalkan Ayat)'
                                : (isAr
                                    ? 'مصحف الكتابة'
                                    : 'Traceable Mushaf'),
                            isActive: isTracing,
                            isDark: isDark,
                            borderlessWhenInactive: true,
                            width: btnWidth,
                            height: btnHeight,
                            dockHeight: dockHeight,
                            onTap: () {
                              HapticFeedback.selectionClick();
                              app.toggleMushafTraceMode();
                            },
                          );
                        },
                      ),
                    ],

                    if (showAiChatBtn) ...[
                      SizedBox(width: itemGap),
                      // Left 4 (Directly left beside Mic): AI Quran & Tafsir Chat
                      _buildActionButton(
                        key: const ValueKey('footer_tafsir_ai_chat_button'),
                        child: Container(
                          width: btnWidth,
                          height: btnHeight,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: const Color(0xFF10B981)
                                .withValues(alpha: isDark ? 0.16 : 0.11),
                            borderRadius: BorderRadius.circular(11.0),
                          ),
                          child: const Icon(
                            Icons.auto_awesome_rounded,
                            size: 18.5,
                            color: Color(0xFF10B981),
                          ),
                        ),
                        tooltip: isId
                            ? 'Tanya AI Tafsir Al-Qur\'an'
                            : (isAr
                                ? 'مساعد التفسير'
                                : 'AI Quran & Tafsir Chat'),
                        isActive: false,
                        isDark: isDark,
                        borderlessWhenInactive: true,
                        width: btnWidth,
                        height: btnHeight,
                        dockHeight: dockHeight,
                        onTap: () => _openTafsirChat(context),
                      ),
                    ],

                    const Spacer(),
                    SizedBox(width: orbWidth + 6),
                    const Spacer(),

                    // Right 1 (Directly right beside Mic): Majlis Ngaji Bareng
                    if (showMaglisBtn) ...[
                      _buildMaglisEntryButton(
                        isDark: isDark,
                        isAr: isAr,
                        width: btnWidth,
                        height: btnHeight,
                        dockHeight: dockHeight,
                        showNewBadge: app.showMaglisNewBadge,
                        onTap: onMaglisTap!,
                      ),
                      SizedBox(width: itemGap),
                    ],

                    // Right 2: Translation Toggle
                    if (showTranslateBtn) ...[
                      ListenableBuilder(
                        listenable: Listenable.merge([
                          app.mushafTranslationPinnedNotifier,
                          app.mushafLiveSubtitleNotifier,
                          app.showInlineTranslationNotifier,
                          app.mushafModeNotifier,
                          QuranAudioService.instance.isPlayingNotifier,
                        ]),
                        builder: (context, _) {
                          final bool isMushaf = app.isMushafMode;
                          final bool isAudioPlaying =
                              QuranAudioService.instance.isPlaying ||
                                  QuranAudioService
                                      .instance.isPlayingNotifier.value;
                          final bool isLiveActive =
                              isRecording || isAudioPlaying;
                          final bool isTransOn = isMushaf
                              ? (app.mushafTranslationPinnedNotifier.value ||
                                  (isLiveActive &&
                                      app.mushafLiveSubtitleNotifier.value))
                              : app.showInlineTranslationNotifier.value;
                          return _buildActionButton(
                            key: const ValueKey(
                              'footer_translation_toggle_button',
                            ),
                            child: Icon(
                              Icons.translate_rounded,
                              size: 19.5,
                              color: isTransOn
                                  ? const Color(0xFF10B981)
                                  : _btnFg(isDark),
                            ),
                            tooltip: isId
                                ? (isTransOn
                                    ? 'Sembunyikan Terjemahan'
                                    : 'Tampilkan Terjemahan')
                                : (isAr
                                    ? 'الترجمة'
                                    : (isTransOn
                                        ? 'Hide Translation'
                                        : 'Show Translation')),
                            isActive: isTransOn,
                            isDark: isDark,
                            borderlessWhenInactive: true,
                            width: btnWidth,
                            height: btnHeight,
                            dockHeight: dockHeight,
                            onTap: () {
                              HapticFeedback.selectionClick();
                              if (isMushaf) {
                                unawaited(
                                  app.toggleMushafTranslationOverlay(
                                    isLiveActive: isLiveActive,
                                  ),
                                );
                              } else {
                                unawaited(app.toggleInlineTranslation());
                              }
                            },
                          );
                        },
                      ),
                      SizedBox(width: itemGap),
                    ],

                    // Right 2: Search Ayat Voice
                    _buildActionButton(
                      child: SizedBox(
                        width: 22,
                        height: 22,
                        child: Stack(
                          clipBehavior: Clip.none,
                          alignment: Alignment.center,
                          children: [
                            Icon(
                              Icons.search_rounded,
                              size: 20.0,
                              color: _btnFg(isDark, isActive: isVoiceSearching),
                            ),
                            Positioned(
                              right: -1,
                              bottom: 0,
                              child: Container(
                                padding: const EdgeInsets.all(1),
                                decoration: BoxDecoration(
                                  color: isDark
                                      ? const Color(0xFF0F151D)
                                      : Colors.white,
                                  shape: BoxShape.circle,
                                ),
                                child: const Icon(
                                  Icons.mic_rounded,
                                  size: 9.5,
                                  color: Color(0xFF10B981),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      tooltip: isId
                          ? 'Cari Ayat dengan Suara'
                          : 'Voice Verse Search',
                      isActive: isVoiceSearching,
                      isDark: isDark,
                      borderlessWhenInactive: true,
                      width: btnWidth,
                      height: btnHeight,
                      dockHeight: dockHeight,
                      onTap: onVoiceSearchTap ?? () {},
                    ),
                    SizedBox(width: itemGap),
                    // Right 2: Search Ayat (Pilih Surah / Ayat)
                    _buildActionButton(
                      child: Icon(
                        Icons.manage_search_rounded,
                        size: 21.0,
                        color: _btnFg(isDark),
                      ),
                      tooltip: isId ? 'Cari Ayat / Surah' : 'Search Ayah / Surah',
                      isActive: false,
                      isDark: isDark,
                      borderlessWhenInactive: true,
                      width: btnWidth,
                      height: btnHeight,
                      dockHeight: dockHeight,
                      onTap: onSurahTap,
                    ),
                  ],
                ),
              ),

              // Center Glowing Green Mic
              Container(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(20.0),
                  boxShadow: [
                    BoxShadow(
                      color: const Color(0xFF10B981)
                          .withValues(alpha: isDark ? 0.55 : 0.40),
                      blurRadius: 20,
                      spreadRadius: 2,
                    ),
                  ],
                ),
                child: _buildMicButton(
                  width: orbWidth,
                  height: orbHeight,
                  isDark: isDark,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Centered Solo Recording dock (Image 2 style):
  /// Wide white/frosted stadium pill with protruding centered glowing red-orange
  /// circular mic sphere and 6 colorful quick actions (3 left, 3 right).
  Widget _buildCenteredRecordingDock(
    BuildContext context, {
    required double maxW,
    required DeviceLayoutMetrics layout,
    required bool isDark,
    required bool isAr,
  }) {
    final app = AppState.instance;
    final bool isId = app.isIndonesian;
    final bool isTv = layout.isTv;
    final bool isNarrow = !layout.isWide && maxW < 360.0;

    final double maxCap = isTv ? 480.0 : 370.0;
    final double targetWidth = math.min(maxW - 20.0, maxCap);
    final double dockHeight = isTv ? 48.0 : 42.0;
    final double outerHeight = isTv ? 64.0 : 58.0;
    final double orbSize = isTv ? 54.0 : (isNarrow ? 46.0 : 48.0);
    final double gapToOrb = isTv ? 68.0 : (isNarrow ? 54.0 : 60.0);

    final Color pillBg =
        isDark ? const Color(0xF50F151D) : const Color(0xFCFFFFFF);
    final Color pillBorder = isDark
        ? Colors.white.withValues(alpha: 0.14)
        : Colors.black.withValues(alpha: 0.07);

    Widget buildRecIcon({
      Key? key,
      IconData? icon,
      Widget? customIcon,
      required Color color,
      required String tooltip,
      required bool isActive,
      required VoidCallback? onTap,
    }) {
      return Tooltip(
        message: tooltip,
        waitDuration: const Duration(milliseconds: 350),
        child: Semantics(
          button: true,
          toggled: isActive,
          label: tooltip,
          child: _TapScale(
            onTap: onTap ?? () {},
            child: AnimatedContainer(
              key: key,
              duration: const Duration(milliseconds: 160),
              width: isNarrow ? 30.0 : 33.0,
              height: isNarrow ? 30.0 : 33.0,
              decoration: BoxDecoration(
                color: isActive
                    ? color.withValues(alpha: isDark ? 0.24 : 0.13)
                    : Colors.transparent,
                borderRadius: BorderRadius.circular(10.0),
                border: isActive
                    ? Border.all(
                        color: color.withValues(alpha: isDark ? 0.58 : 0.38),
                        width: 1.1,
                      )
                    : null,
              ),
              alignment: Alignment.center,
              child: customIcon ??
                  Icon(
                    icon,
                    size: isNarrow ? 18.0 : 19.5,
                    color: color,
                  ),
            ),
          ),
        ),
      );
    }

    Widget buildCenterMicOrb() {
      return Tooltip(
        message: isId ? 'Hentikan Rekaman Bacaan' : 'Stop Recitation Recording',
        waitDuration: const Duration(milliseconds: 350),
        child: Semantics(
          button: true,
          toggled: true,
          label: isId
              ? 'Hentikan rekaman bacaan'
              : 'Stop recording recitation',
          child: _TapScale(
            key: const ValueKey('recording_center_mic_button'),
            onTap: onMic,
            child: ValueListenableBuilder<double>(
              valueListenable: app.liveMicLevelNotifier,
              builder: (context, level, _) {
                final double clamped = level.clamp(0.0, 1.0);
                final double pulse = 1.0 + (clamped * 0.08);
                final bool isIqro = app.isIqroMode;
                final List<Color> orbGrad = isIqro
                    ? const [
                        Color(0xFFFDE047),
                        Color(0xFFF59E0B),
                        Color(0xFFD97706),
                      ]
                    : const [
                        Color(0xFFFF7854),
                        Color(0xFFEF4444),
                        Color(0xFFDC2626),
                      ];
                final Color glowColor = isIqro
                    ? const Color(0xFFF59E0B)
                    : const Color(0xFFEF4444);

                return SizedBox(
                  width: orbSize + 20.0,
                  height: outerHeight,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      Transform.scale(
                        scale: pulse,
                        child: Container(
                          width: orbSize + 18.0,
                          height: orbSize + 18.0,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: glowColor.withValues(
                              alpha: isDark ? 0.20 : 0.14,
                            ),
                          ),
                        ),
                      ),
                      Container(
                        width: orbSize + 9.0,
                        height: orbSize + 9.0,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: glowColor.withValues(
                            alpha: isDark ? 0.30 : 0.24,
                          ),
                        ),
                      ),
                      Container(
                        width: orbSize,
                        height: orbSize,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: orbGrad,
                          ),
                          border: Border.all(
                            color: Colors.white.withValues(
                              alpha: isDark ? 0.55 : 0.85,
                            ),
                            width: 2.0,
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: glowColor.withValues(alpha: 0.48),
                              blurRadius: 16,
                              spreadRadius: 1,
                              offset: const Offset(0, 4),
                            ),
                          ],
                        ),
                        alignment: Alignment.center,
                        child: isLoadingEngine
                            ? const SizedBox(
                                width: 22,
                                height: 22,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2.2,
                                  color: Colors.white,
                                ),
                              )
                            : _CenterOrbMicWave(level: clamped),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(10.0, 0.0, 10.0, 6.0),
      child: Center(
        child: SizedBox(
          width: targetWidth,
          height: outerHeight,
          child: Stack(
            clipBehavior: Clip.none,
            alignment: Alignment.center,
            children: [
              // Floating Stadium Capsule Chassis
              Container(
                width: targetWidth,
                height: dockHeight,
                padding: EdgeInsets.symmetric(
                  horizontal: isNarrow ? 6.0 : 12.0,
                ),
                decoration: BoxDecoration(
                  color: pillBg,
                  borderRadius: BorderRadius.circular(28.0),
                  border: Border.all(color: pillBorder, width: 1.0),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(
                        alpha: isDark ? 0.40 : 0.09,
                      ),
                      blurRadius: 18,
                      offset: const Offset(0, 5),
                    ),
                  ],
                ),
                child: Directionality(
                  textDirection: TextDirection.ltr,
                  child: Row(
                    children: [
                      Expanded(
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                          children: [
                            if (onPrayerViewTap != null)
                              buildRecIcon(
                                key: const ValueKey('recording_prayer_mode_btn'),
                                customIcon: SujudIcon(
                                  size: isNarrow ? 22.0 : 24.0,
                                  color: const Color(0xFF0EA5E9),
                                ),
                                color: const Color(0xFF0EA5E9),
                                tooltip: isId
                                    ? 'Mode Prayer'
                                    : (isAr ? 'وضع الصلاة' : 'Prayer View'),
                                isActive: false,
                                onTap: onPrayerViewTap,
                              ),
                            buildRecIcon(
                              key: const ValueKey('recording_sambung_btn'),
                              icon: Icons.menu_book_rounded,
                              color: const Color(0xFF16A34A),
                              tooltip: isId
                                  ? 'Sambung Ayat (AI Lanjutkan Bacaan)'
                                  : (isAr ? 'متابعة الآية' : 'Verse Relay'),
                              isActive: isSambungAyat,
                              onTap: onToggleSambungAyat,
                            ),
                            buildRecIcon(
                              key: const ValueKey('recording_talqin_btn'),
                              icon: Icons.hearing_rounded,
                              color: const Color(0xFF7C3AED),
                              tooltip: isId
                                  ? 'Auto-Talqin (Bantu Saat Lupa)'
                                  : (isAr
                                      ? 'التلقين التلقائي'
                                      : 'Auto-Talqin'),
                              isActive: isAutoTalqin,
                              onTap: onToggleAutoTalqin,
                            ),
                          ],
                        ),
                      ),
                      SizedBox(width: gapToOrb),
                      Expanded(
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                          children: [
                            buildRecIcon(
                              key: const ValueKey('recording_tajweed_btn'),
                              icon: Icons.record_voice_over_rounded,
                              color: const Color(0xFFF59E0B),
                              tooltip: isAr
                                  ? 'أحكام التجويد'
                                  : 'Pemeriksa Tajwid',
                              isActive: isTajweed,
                              onTap: onToggleTajweed,
                            ),
                            buildRecIcon(
                              key: const ValueKey('recording_blur_btn'),
                              icon: isBlur
                                  ? Icons.visibility_off_rounded
                                  : Icons.visibility_rounded,
                              color: const Color(0xFF059669),
                              tooltip: isAr
                                  ? 'إخفاء الآيات'
                                  : 'Sembunyikan Ayat',
                              isActive: isBlur,
                              onTap: onToggleBlur,
                            ),
                            ListenableBuilder(
                              listenable: Listenable.merge([
                                app.mushafLiveSubtitleNotifier,
                                app.showInlineTranslationNotifier,
                                app.mushafModeNotifier,
                              ]),
                              builder: (context, _) {
                                final bool isMushaf = app.isMushafMode;
                                final bool isTransOn = isMushaf
                                    ? app.mushafLiveSubtitleNotifier.value
                                    : app.showInlineTranslationNotifier.value;
                                return buildRecIcon(
                                  key: const ValueKey(
                                      'recording_translation_button'),
                                  icon: Icons.translate_rounded,
                                  color: const Color(0xFF0EA5E9),
                                  tooltip: isId
                                      ? (isTransOn
                                          ? 'Sembunyikan Terjemahan'
                                          : 'Tampilkan Terjemahan')
                                      : (isTransOn
                                          ? 'Hide Translation'
                                          : 'Show Translation'),
                                  isActive: isTransOn,
                                  onTap: () {
                                    HapticFeedback.selectionClick();
                                    if (isMushaf) {
                                      app.toggleMushafLiveSubtitle();
                                    } else {
                                      app.toggleInlineTranslation();
                                    }
                                  },
                                );
                              },
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),

              // Centered Protruding Circular Red-Orange Mic Button
              Positioned(
                top: 0,
                bottom: 0,
                child: buildCenterMicOrb(),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Adaptive vertical command menu for PC (compact icon rail) and Smart TV (10-foot D-Pad rail).
  Widget _buildSideActionRail(
    BuildContext context, {
    required DeviceLayoutMetrics layout,
    required bool isDark,
    required bool isAr,
  }) {
    final app = AppState.instance;
    final bool isId = app.isIndonesian;
    final bool isTv = layout.isTv;
    final double railWidth = isTv ? 186.0 : 82.0;

    final Color bg = isDark ? const Color(0xF20D141C) : const Color(0xFAFFFFFF);
    final Color borderColor = isDark
        ? Colors.white.withValues(alpha: 0.10)
        : Colors.black.withValues(alpha: 0.08);
    final Color textColor =
        isDark ? const Color(0xFFF1F5F9) : const Color(0xFF0F172A);
    final Color mutedColor =
        isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B);

    Widget buildRailBtn({
      required IconData icon,
      required String label,
      required VoidCallback onTap,
      bool isActive = false,
      Color? activeColor,
      String? badge,
    }) {
      final Color accent = activeColor ?? const Color(0xFF10B981);
      final Color fg = isActive ? accent : (isDark ? const Color(0xFFE2E8F0) : const Color(0xFF1E293B));
      final Widget tileContent = Container(
        padding: EdgeInsets.symmetric(
          horizontal: isTv ? 12 : 6,
          vertical: isTv ? 10 : 8,
        ),
        decoration: BoxDecoration(
          color: isActive
              ? accent.withValues(alpha: isDark ? 0.20 : 0.12)
              : (isDark
                  ? Colors.white.withValues(alpha: 0.04)
                  : Colors.black.withValues(alpha: 0.03)),
          borderRadius: BorderRadius.circular(isTv ? 15 : 12),
          border: Border.all(
            color: isActive
                ? accent.withValues(alpha: 0.60)
                : (isDark
                    ? Colors.white.withValues(alpha: 0.08)
                    : Colors.black.withValues(alpha: 0.07)),
          ),
        ),
        child: isTv
            ? Row(
                children: [
                  Icon(icon, size: 22, color: fg),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: isActive ? fg : textColor,
                        fontSize: 13.0,
                        fontWeight: isActive ? FontWeight.w800 : FontWeight.w600,
                      ),
                    ),
                  ),
                  if (badge != null) ...[
                    const SizedBox(width: 4),
                    Text(
                      badge,
                      style: TextStyle(
                        color: accent,
                        fontSize: 10.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ],
              )
            : Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon, size: 20, color: fg),
                  const SizedBox(height: 3),
                  Text(
                    badge != null ? '$label ($badge)' : label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: isActive ? fg : mutedColor,
                      fontSize: 9.5,
                      fontWeight: isActive ? FontWeight.w800 : FontWeight.w600,
                    ),
                  ),
                ],
              ),
      );

      final Widget interactive = AppFocusableAction(
        borderRadius: isTv ? 15 : 12,
        focusColor: const Color(0xFFFBBF24),
        onTap: onTap,
        child: tileContent,
      );

      return Padding(
        padding: EdgeInsets.only(bottom: isTv ? 7 : 6),
        child: isTv ? interactive : Tooltip(message: label, child: interactive),
      );
    }

    final bool showSpreadToggle = !isIqroMode && app.isMushafMode;
    final bool isSpreadActive =
        layout.shouldShowTwoPageMushaf(app.mushafPageLayoutMode);

    return SafeArea(
      right: false,
      child: RepaintBoundary(
        child: Container(
          width: railWidth,
          padding: EdgeInsets.fromLTRB(
            isTv ? 16 : 8,
            isTv ? 18 : 10,
            isTv ? 12 : 8,
            isTv ? 18 : 10,
          ),
          decoration: BoxDecoration(
            color: bg,
            border: BorderDirectional(
              end: BorderSide(color: borderColor, width: 1.0),
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: isDark ? 0.35 : 0.06),
                blurRadius: 14,
              ),
            ],
          ),
          child: LayoutBuilder(
            builder: (context, constraints) {
              return SingleChildScrollView(
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: constraints.maxHeight),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (onHomeTap != null)
                            buildRailBtn(
                              icon: Icons.home_rounded,
                              label: isAr
                                  ? 'الرئيسية'
                                  : (isId ? 'Beranda' : 'Home'),
                              onTap: onHomeTap!,
                            ),
                          // Primary AI Mic Action
                          Padding(
                            padding: EdgeInsets.only(bottom: isTv ? 10 : 8),
                            child: Center(
                              child: _buildMicButton(
                                width: isTv ? railWidth - 28 : 62,
                                height: isTv ? 54 : 52,
                                isDark: isDark,
                              ),
                            ),
                          ),
                          if (isTv)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 10),
                              child: _buildTvRemoteSignalTile(
                                context,
                                isDark: isDark,
                                isId: isId,
                                textColor: textColor,
                                mutedColor: mutedColor,
                              ),
                            ),
                          buildRailBtn(
                            icon: Icons.menu_book_rounded,
                            label: surahName,
                            isActive: true,
                            activeColor: const Color(0xFFFBBF24),
                            onTap: onSurahTap,
                          ),
                          if (onPrayerViewTap != null && !isIqroMode)
                            buildRailBtn(
                              icon: Icons.center_focus_strong_rounded,
                              label: isId
                                  ? 'Mode Prayer'
                                  : (isAr ? 'التركيز' : 'Prayer View'),
                              activeColor: const Color(0xFF10B981),
                              onTap: onPrayerViewTap!,
                            ),
                          if (onPlayReciteTap != null)
                            ListenableBuilder(
                              listenable: Listenable.merge([
                                QuranAudioService.instance.isPlayingNotifier,
                                QuranAudioService.instance.playbackModeNotifier,
                                IqroAudioService.instance.isPlayingNotifier,
                              ]),
                              builder: (context, _) {
                                final isPlaying = isIqroMode
                                    ? IqroAudioService
                                        .instance.isPlayingNotifier.value
                                    : QuranAudioService
                                        .instance.isPlayingNotifier.value;
                                final mode = QuranAudioService
                                    .instance.playbackModeNotifier.value;
                                final String? modeBadge = isIqroMode
                                    ? null
                                    : switch (mode) {
                                        QuranAudioPlaybackMode.arabicOnly => null,
                                        QuranAudioPlaybackMode
                                            .indonesianTranslationOnly =>
                                          'Arti',
                                        QuranAudioPlaybackMode
                                            .arabicThenIndonesianTranslation =>
                                          '+Arti',
                                      };
                                return GestureDetector(
                                  behavior: HitTestBehavior.translucent,
                                  onLongPress: isIqroMode
                                      ? null
                                      : () => MurottalControlSheet.show(context),
                                  child: buildRailBtn(
                                    icon: isPlaying
                                        ? Icons.pause_rounded
                                        : Icons.play_arrow_rounded,
                                    label: isPlaying
                                        ? (isId ? 'Jeda' : 'Pause')
                                        : (isId ? 'Murottal' : 'Play'),
                                    badge: modeBadge,
                                    isActive: isPlaying || modeBadge != null,
                                    onTap: onPlayReciteTap!,
                                  ),
                                );
                              },
                            ),
                          if (showSpreadToggle)
                            buildRailBtn(
                              icon: isSpreadActive
                                  ? Icons.chrome_reader_mode_rounded
                                  : Icons.article_rounded,
                              label: isId ? 'Halaman' : 'Pages',
                              badge: isSpreadActive ? '2H' : '1H',
                              isActive: isSpreadActive,
                              activeColor: const Color(0xFF38BDF8),
                              onTap: () => showMushafPageLayoutPickerSheet(
                                context,
                              ),
                            ),
                          if (showSpreadToggle)
                            ValueListenableBuilder<bool>(
                              valueListenable: app.mushafTraceModeNotifier,
                              builder: (context, isTracing, _) => buildRailBtn(
                                icon: Icons.draw_rounded,
                                label: isId ? 'Tulis' : 'Trace',
                                isActive: isTracing,
                                activeColor: const Color(0xFF0EA5E9),
                                onTap: () {
                                  HapticFeedback.selectionClick();
                                  app.toggleMushafTraceMode();
                                },
                              ),
                            ),
                          if (!isIqroMode &&
                              AppFlavorConfig.current.flavor !=
                                  AppFlavor.mihafiz)
                            buildRailBtn(
                              icon: Icons.auto_awesome_rounded,
                              label: isId ? 'Tafsir AI' : 'Tafsir AI',
                              isActive: false,
                              activeColor: const Color(0xFF10B981),
                              onTap: () => _openTafsirChat(context),
                            ),
                          if (!isIqroMode)
                            ListenableBuilder(
                              listenable: Listenable.merge([
                                app.mushafTranslationPinnedNotifier,
                                app.mushafLiveSubtitleNotifier,
                                app.showInlineTranslationNotifier,
                                app.mushafModeNotifier,
                                QuranAudioService.instance.isPlayingNotifier,
                              ]),
                              builder: (context, _) {
                                final bool isMushaf = app.isMushafMode;
                                final bool isAudioPlaying =
                                    QuranAudioService.instance.isPlaying ||
                                        QuranAudioService
                                            .instance.isPlayingNotifier.value;
                                final bool isLiveActive =
                                    isRecording || isAudioPlaying;
                                final bool isTransOn = isMushaf
                                    ? (app.mushafTranslationPinnedNotifier
                                            .value ||
                                        (isLiveActive &&
                                            app.mushafLiveSubtitleNotifier
                                                .value))
                                    : app.showInlineTranslationNotifier.value;
                                return buildRailBtn(
                                  icon: Icons.translate_rounded,
                                  label: isId ? 'Arti' : 'Trans',
                                  isActive: isTransOn,
                                  activeColor: const Color(0xFF10B981),
                                  onTap: () {
                                    HapticFeedback.selectionClick();
                                    if (isMushaf) {
                                      unawaited(
                                        app.toggleMushafTranslationOverlay(
                                          isLiveActive: isLiveActive,
                                        ),
                                      );
                                    } else {
                                      unawaited(app.toggleInlineTranslation());
                                    }
                                  },
                                );
                              },
                            ),
                          if (onVoiceSearchTap != null)
                            buildRailBtn(
                              icon: Icons.search_rounded,
                              label: isId ? 'Cari Ayat' : 'Search',
                              isActive: isVoiceSearching,
                              onTap: onVoiceSearchTap!,
                            ),
                          buildRailBtn(
                            icon: isBlur
                                ? Icons.visibility_off_rounded
                                : Icons.remove_red_eye_outlined,
                            label: isId ? 'Samar' : 'Hide',
                            isActive: isBlur,
                            onTap: onToggleBlur,
                          ),
                          buildRailBtn(
                            icon: Icons.auto_fix_high_rounded,
                            label: isId ? 'Tajwid' : 'Tajweed',
                            isActive: isTajweed,
                            onTap: onToggleTajweed,
                          ),
                          if (onToggleAutoTalqin != null && !isIqroMode)
                            buildRailBtn(
                              icon: Icons.hearing_rounded,
                              label: 'Talqin',
                              isActive: isAutoTalqin,
                              activeColor: const Color(0xFF38BDF8),
                              onTap: onToggleAutoTalqin!,
                            ),
                          if (onToggleSambungAyat != null && !isIqroMode)
                            buildRailBtn(
                              icon: Icons.import_contacts_rounded,
                              label: isId ? 'Sambung' : 'Relay',
                              isActive: isSambungAyat,
                              activeColor: const Color(0xFF818CF8),
                              onTap: onToggleSambungAyat!,
                            ),
                        ],
                      ),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (isInMaglis && onMaglisChatTap != null)
                            buildRailBtn(
                              icon: Icons.chat_bubble_outline_rounded,
                              label: isId ? 'Obrolan' : 'Chat',
                              isActive: true,
                              onTap: onMaglisChatTap!,
                            ),
                          if (isInMaglis && onMaglisExitTap != null)
                            buildRailBtn(
                              icon: Icons.logout_rounded,
                              label: isId ? 'Keluar Majlis' : 'Leave',
                              isActive: true,
                              activeColor: const Color(0xFFF43F5E),
                              onTap: onMaglisExitTap!,
                            )
                          else if (onMaglisTap != null)
                            buildRailBtn(
                              icon: Icons.groups_rounded,
                              label: isId ? 'Majlis' : 'Majlis',
                              onTap: onMaglisTap!,
                            ),
                          buildRailBtn(
                            icon: Icons.tune_rounded,
                            label: isId ? 'Pengaturan' : 'Settings',
                            onTap: onSettingsTap,
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildTvRemoteSignalTile(
    BuildContext context, {
    required bool isDark,
    required bool isId,
    required Color textColor,
    required Color mutedColor,
  }) {
    final tv = TvVoiceRemoteService.instance;
    return ListenableBuilder(
      listenable: Listenable.merge([
        tv.signalLevelNotifier,
        tv.hasVoiceActivityNotifier,
        tv.isSilentWarningNotifier,
        tv.activeSourceLabelNotifier,
      ]),
      builder: (context, _) {
        final bool isListening = isRecording || isVoiceSearching;
        final double signal = tv.signalLevelNotifier.value;
        final bool hasSpeech = tv.hasVoiceActivityNotifier.value;
        final bool silentWarn = tv.isSilentWarningNotifier.value;
        final String srcLabel = tv.activeSourceLabelNotifier.value;
        const Color emerald = Color(0xFF10B981);
        const Color amber = Color(0xFFF59E0B);
        final Color statusColor = isListening
            ? (hasSpeech ? emerald : (silentWarn ? amber : const Color(0xFF38BDF8)))
            : emerald;

        return AppFocusableAction(
          borderRadius: 14,
          focusColor: const Color(0xFFFBBF24),
          onTap: () => TvRemoteVoiceSheet.show(context),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: isListening
                  ? statusColor.withValues(alpha: isDark ? 0.16 : 0.10)
                  : (isDark
                      ? Colors.white.withValues(alpha: 0.04)
                      : Colors.black.withValues(alpha: 0.03)),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: isListening
                    ? statusColor.withValues(alpha: 0.55)
                    : (isDark
                        ? Colors.white.withValues(alpha: 0.10)
                        : Colors.black.withValues(alpha: 0.08)),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Icon(
                      Icons.settings_voice_rounded,
                      size: 16,
                      color: statusColor,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        srcLabel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: textColor,
                          fontSize: 11.2,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 5),
                if (isListening) ...[
                  ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(
                      value: signal,
                      minHeight: 4,
                      backgroundColor: isDark
                          ? Colors.white.withValues(alpha: 0.10)
                          : Colors.black.withValues(alpha: 0.08),
                      valueColor: AlwaysStoppedAnimation<Color>(statusColor),
                    ),
                  ),
                  const SizedBox(height: 3),
                ],
                Text(
                  isListening
                      ? (silentWarn
                          ? (isId ? 'Tekan Mic Remote' : 'Hold Remote Mic')
                          : (hasSpeech
                              ? (isId ? 'Sinyal Masuk' : 'Voice Active')
                              : (isId ? 'Siap Tangkap...' : 'Listening...')))
                      : (isId ? 'Atur Mic Remote' : 'Remote Mic Setup'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: isListening && silentWarn ? amber : mutedColor,
                    fontSize: 10.0,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildMicButton({
    required double width,
    required double height,
    required bool isDark,
  }) {
    final bool isIqro = AppState.instance.isIqroMode;
    final List<Color> gradient = isRecording
        ? (isIqro
            ? const [Color(0xFFFFC107), Color(0xFFF59E0B)]
            : const [Color(0xFFFF3B6B), Color(0xFFE11D48)])
        : const [Color(0xFF10B981), Color(0xFF059669)];

    return Semantics(
      button: true,
      toggled: isRecording,
      label: isRecording
          ? (AppState.instance.isIndonesian
              ? 'Hentikan rekaman bacaan'
              : 'Stop recording recitation')
          : (AppState.instance.isIndonesian
              ? 'Mulai merekam bacaan'
              : 'Start recording recitation'),
      child: _TapScale(
        onTap: onMic,
      child: Container(
        width: width,
        height: height,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(18.0),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: gradient,
          ),
          border: Border.all(
            color: Colors.white.withValues(alpha: isDark ? 0.40 : 0.65),
            width: 1.3,
          ),
          boxShadow: [
            if (isRecording && isIqro) ...[
              BoxShadow(
                color: const Color(0xFFF59E0B)
                    .withValues(alpha: isDark ? 0.70 : 0.55),
                blurRadius: 18,
                spreadRadius: 2.5,
                offset: const Offset(0, 0),
              ),
              BoxShadow(
                color: const Color(0xFFFFD54F)
                    .withValues(alpha: isDark ? 0.50 : 0.40),
                blurRadius: 8,
                spreadRadius: 1,
                offset: const Offset(0, 2),
              ),
            ] else ...[
              BoxShadow(
                color: gradient[0].withValues(alpha: isDark ? 0.38 : 0.25),
                blurRadius: 10,
                offset: const Offset(0, 3),
              ),
            ],
          ],
        ),
        alignment: Alignment.center,
        child: isLoadingEngine
            ? ValueListenableBuilder<ModelDownloadProgress>(
                valueListenable: AppState.instance.modelDownloadNotifier,
                builder: (context, dl, _) {
                  final bool hasProgress =
                      dl.isDownloading && dl.loadedBytes > 0;
                  final double? progressVal =
                      hasProgress ? dl.progress.clamp(0.0, 1.0) : null;
                  final String pctText = '${dl.percent}%';
                  final String mbText =
                      '${dl.loadedMB.toInt()}/${dl.totalMB.round()} MB';

                  return FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 2.0),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Stack(
                            alignment: Alignment.center,
                            children: [
                              SizedBox(
                                width: 21,
                                height: 21,
                                child: CircularProgressIndicator(
                                  value: progressVal,
                                  strokeWidth: 2.1,
                                  color: Colors.white,
                                  backgroundColor:
                                      Colors.white.withValues(alpha: 0.25),
                                ),
                              ),
                              if (hasProgress)
                                Text(
                                  pctText,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 7.5,
                                    fontWeight: FontWeight.w900,
                                    letterSpacing: -0.5,
                                  ),
                                ),
                            ],
                          ),
                          if (hasProgress) ...[
                            const SizedBox(height: 2),
                            Text(
                              mbText,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 8.0,
                                fontWeight: FontWeight.w700,
                                letterSpacing: -0.2,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  );
                },
              )
            : (isRecording
                ? const _AudioWaveform()
                : const Icon(
                    Icons.mic_rounded,
                    color: Colors.white,
                    size: 26.0,
                  )),
      ),
      ),
    );
  }

  Widget _buildActionButton({
    Key? key,
    required Widget child,
    required String tooltip,
    required bool isActive,
    required bool isDark,
    bool borderlessWhenInactive = false,
    double? width,
    required double height,
    required double dockHeight,
    required VoidCallback onTap,
  }) {
    final bool showBox = isActive || !borderlessWhenInactive;
    return Tooltip(
      key: key,
      message: tooltip,
      waitDuration: const Duration(milliseconds: 350),
      child: Semantics(
        button: true,
        toggled: isActive,
        label: tooltip,
        child: _TapScale(
          onTap: onTap,
        child: SizedBox(
          width: width,
          height: dockHeight,
          child: Center(
            child: Container(
              width: width ?? double.infinity,
              height: height,
              decoration: BoxDecoration(
                color: showBox ? _btnBg(isDark, isActive: isActive) : Colors.transparent,
                borderRadius: BorderRadius.circular(10.0),
                border: showBox
                    ? Border.all(
                        color: _btnBorder(isDark, isActive: isActive),
                        width: isActive ? 1.2 : 1.0,
                      )
                    : null,
              ),
              alignment: Alignment.center,
              child: child,
            ),
          ),
        ),
        ),
      ),
    );
  }

  void _showMaglisToolsSheet(BuildContext context) {
    final app = AppState.instance;
    final bool isDark = app.isDarkMode;
    final bool isId = app.isIndonesian;
    final bool isAr = app.isArabic;
    final sr = ScreenRecordingService.instance;
    final tvCast = TvCastService.instance;

    showAdaptiveModalSheet<void>(
      context: context,
      clipRadius: 22,
      builder: (sheetCtx) {
        return ListenableBuilder(
          listenable: Listenable.merge([
            app.blurModeNotifier,
            app.modeNotifier,
            sr.isRecordingNotifier,
            sr.elapsedSecondsNotifier,
            sr.recordingsNotifier,
            sr.totalBytesNotifier,
            sr.isLiveStreamingNotifier,
            sr.liveElapsedSecondsNotifier,
            tvCast.isConnectedNotifier,
            tvCast.roomCodeNotifier,
          ]),
          builder: (_, __) {
            final bool blurActive = app.isBlurMode;
            final bool tajweedActive = app.currentMode == AppMode.tajweed;
            final bool screenRecActive = sr.isRecordingNotifier.value;
            final bool liveActive = sr.isLiveStreamingNotifier.value;
            final bool tvCastActive = tvCast.isConnectedNotifier.value;
            final String? tvCastCode = tvCast.roomCodeNotifier.value;
            final int elapsedSec = sr.elapsedSecondsNotifier.value;
            final int liveSec = sr.liveElapsedSecondsNotifier.value;
            final int savedCount = sr.recordingsNotifier.value.length;
            final String savedSize =
                SavedScreenRecording.formatBytes(sr.totalBytesNotifier.value);
            final Color surface =
                isDark ? const Color(0xFF131922) : Colors.white;
            final Color border = isDark
                ? Colors.white.withValues(alpha: 0.10)
                : Colors.black.withValues(alpha: 0.08);
            final Color textCol =
                isDark ? const Color(0xFFF1F5F9) : const Color(0xFF0F172A);
            final Color subCol =
                isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B);
            final bool asCentered = DialogTokens.isWideModal(sheetCtx);

            return Align(
              alignment:
                  asCentered ? Alignment.center : Alignment.bottomCenter,
              heightFactor: 1.0,
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: app.layoutMetrics(sheetCtx).sheetMaxWidth,
                ),
                child: Container(
              margin: asCentered
                  ? EdgeInsets.zero
                  : const EdgeInsets.fromLTRB(12, 0, 12, 16),
              padding: asCentered
                  ? const EdgeInsets.all(16)
                  : const EdgeInsets.fromLTRB(16, 10, 16, 16),
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(sheetCtx).height * 0.78,
              ),
              decoration: BoxDecoration(
                color: surface,
                borderRadius: BorderRadius.circular(22),
                border: Border.all(color: border),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: isDark ? 0.45 : 0.12),
                    blurRadius: 24,
                    offset: asCentered ? const Offset(0, 6) : const Offset(0, -4),
                  ),
                ],
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (!asCentered)
                      Container(
                        width: 36,
                        height: 4,
                        margin: const EdgeInsets.only(bottom: 14),
                        decoration: BoxDecoration(
                          color: subCol.withValues(alpha: 0.35),
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    if (!isIqroMode) ...[
                      Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Padding(
                              padding: const EdgeInsets.only(left: 4, bottom: 6),
                              child: Text(
                                AppFlavorConfig.current.flavor ==
                                        AppFlavor.mihafiz
                                    ? (isId
                                        ? 'Tampilan Bacaan (Daftar Ayat / Mushaf)'
                                        : (isAr
                                            ? 'وضع عرض الآيات'
                                            : 'Reading View (Verse List / Mushaf)'))
                                    : (isId
                                        ? 'Tampilan Bacaan (Mushaf / Mode Prayer)'
                                        : (isAr
                                            ? 'وضع عرض الآيات'
                                            : 'Reading View (Mushaf / Prayer View)')),
                                style: TextStyle(
                                  color: subCol,
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            QuranReadingViewSelector(
                              c: c,
                              popOnPrayerSelect: true,
                              popOnMushafOrListSelect: true,
                            ),
                          ],
                        ),
                      ),
                    ],
                    if (onHomeTap != null) ...[
                      _buildToolsTile(
                        icon: Icons.home_rounded,
                        title: isId
                            ? 'Kembali ke Beranda'
                            : (isAr ? 'العودة للرئيسية' : 'Back to Home'),
                        subtitle: isId
                            ? 'Tampilkan halaman utama Beranda aplikasi'
                            : 'Open the Home dashboard',
                        isDark: isDark,
                        textCol: const Color(0xFFEAB308),
                        subCol: subCol,
                        onTap: () {
                          Navigator.of(sheetCtx).pop();
                          onHomeTap!();
                        },
                      ),
                      const SizedBox(height: 8),
                    ],
                    if (MaglisController.instance.inSession) ...[
                      _buildToolsTile(
                        icon: Icons.share_rounded,
                        title: isId
                            ? 'Undang Teman (Salin / Bagikan Link)'
                            : (isAr ? 'دعوة للمجلس (مشاركة الرابط)' : 'Invite Friends (Share Link)'),
                        subtitle: isId
                            ? 'Bisa dibuka di HP/Laptop via browser (https://mi-qro.vercel.app)'
                            : 'Open via browser without installing app',
                        isDark: isDark,
                        textCol: textCol,
                        subCol: subCol,
                        onTap: () async {
                          Navigator.of(sheetCtx).pop();
                          final code = MaglisController.instance.roomCode;
                          final inviteText = MaglisLinkService.formatInviteText(
                            code,
                            isArabic: isAr,
                            isIndonesian: isId,
                          );
                          final subject = isId
                              ? 'Undangan Majelis Ngaji Bareng (ngabar)'
                              : 'Quran Majlis Invitation';
                          try {
                            await SharePlus.instance.share(ShareParams(
                              text: inviteText,
                              subject: subject,
                              title: subject,
                            ));
                          } catch (_) {
                            final link = MaglisLinkService.formatUrl(code);
                            Clipboard.setData(ClipboardData(text: link));
                            AppState.instance.showBanner(AppBannerInfo(
                              id: 'maglis_link_copied',
                              messageAr: 'تم نسخ رابط المجلس: $link',
                              messageEn: 'Majlis link copied: $link',
                              messageId: 'Tautan Majelis disalin: $link',
                              icon: Icons.link_rounded,
                              customDuration: const Duration(seconds: 2),
                            ));
                          }
                        },
                      ),
                      const SizedBox(height: 8),
                    ],
                    _buildToolsTile(
                      icon: Icons.menu_book_rounded,
                      title: isId
                          ? 'Pilih Surah'
                          : (isAr ? 'اختيار السورة' : 'Select Surah'),
                      subtitle: surahName,
                      isDark: isDark,
                      textCol: textCol,
                      subCol: subCol,
                      onTap: () {
                        Navigator.of(sheetCtx).pop();
                        onSurahTap();
                      },
                    ),
                    const SizedBox(height: 8),
                    if (AppFlavorConfig.current.flavor !=
                        AppFlavor.mihafiz) ...[
                      _buildToolsTile(
                        icon: Icons.auto_stories_rounded,
                        title: isId
                            ? "Buka Belajar Iqro' (Jilid 1–6)"
                            : (isAr ? 'فتح تعلم اقرأ (١-٦)' : "Open Iqro' (1–6)"),
                        subtitle: isId
                            ? 'Belajar huruf Hijaiyah interaktif dengan pengenalan suara AI'
                            : 'Learn Hijaiyah letters with AI voice matching',
                        isDark: isDark,
                        textCol: textCol,
                        subCol: subCol,
                        onTap: () {
                          Navigator.of(sheetCtx).pop();
                          IqroPickerSheet.show(context);
                        },
                      ),
                      const SizedBox(height: 8),
                    ],
                    if (onScreenRecordTap != null) ...[
                      _buildToolsTile(
                        icon: screenRecActive
                            ? Icons.stop_circle_rounded
                            : Icons.videocam_rounded,
                        title: isId
                            ? (screenRecActive
                                ? 'Hentikan Rekam Layar'
                                : 'Rekam Layar Majlis')
                            : (screenRecActive
                                ? 'Stop Screen Recording'
                                : 'Record Majlis Screen'),
                        subtitle: screenRecActive
                            ? (isId
                                ? 'Sedang merekam · ${SavedScreenRecording.formatDuration(elapsedSec * 1000)}'
                                : 'Recording · ${SavedScreenRecording.formatDuration(elapsedSec * 1000)}')
                            : (isId
                                ? 'Simpan video mushaf & suara sesi Majlis'
                                : 'Save mushaf video & Majlis audio'),
                        isActive: screenRecActive,
                        isDark: isDark,
                        textCol: textCol,
                        subCol: subCol,
                        onTap: () {
                          Navigator.of(sheetCtx).pop();
                          onScreenRecordTap!();
                        },
                      ),
                      const SizedBox(height: 8),
                    ],
                    if (onOpenRecordingsTap != null) ...[
                      _buildToolsTile(
                        icon: Icons.video_library_rounded,
                        title: isId
                            ? 'Hasil Rekaman & Storage'
                            : 'Saved Recordings & Storage',
                        subtitle: savedCount == 0
                            ? (isId ? 'Belum ada video' : 'No videos yet')
                            : (isId
                                ? '$savedCount video · $savedSize'
                                : '$savedCount videos · $savedSize'),
                        isDark: isDark,
                        textCol: textCol,
                        subCol: subCol,
                        onTap: () {
                          Navigator.of(sheetCtx).pop();
                          onOpenRecordingsTap!();
                        },
                      ),
                      const SizedBox(height: 8),
                    ],
                    if (sr.isSupported) ...[
                      _buildToolsTile(
                        icon: Icons.sensors_rounded,
                        title: isId
                            ? (liveActive
                                ? 'Live Streaming Aktif'
                                : 'Live Streaming (YT / FB)')
                            : (liveActive
                                ? 'Live Stream Active'
                                : 'Live Stream (YT / FB)'),
                        subtitle: liveActive
                            ? 'LIVE · ${SavedScreenRecording.formatDuration(liveSec * 1000)}'
                            : (isId
                                ? 'Siaran langsung via RTMP • Encoder Aman AI'
                                : 'Broadcast via RTMP • AI-Safe Encoder'),
                        isActive: liveActive,
                        isDark: isDark,
                        textCol: textCol,
                        subCol: subCol,
                        onTap: () {
                          Navigator.of(sheetCtx).pop();
                          if (!liveActive &&
                              !SubscriptionService.instance.isPremium) {
                            SubscriptionPaywallSheet.show(context);
                            return;
                          }
                          LiveStreamSheet.show(
                            context,
                            surahName: surahName,
                            isExternalMicActive: isRecording || isVoiceSearching,
                          );
                        },
                      ),
                      const SizedBox(height: 8),
                    ],
                    _buildToolsTile(
                      icon: tvCastActive
                          ? Icons.cast_connected_rounded
                          : Icons.cast_rounded,
                      title: isId
                          ? (tvCastActive
                              ? 'TV Cast Aktif (Kode: ${tvCastCode ?? "-"})'
                              : 'TV Cast (Smart TV / Proyektor)')
                          : (tvCastActive
                              ? 'TV Cast Active (Code: ${tvCastCode ?? "-"})'
                              : 'TV Cast (Smart TV / Projector)'),
                      subtitle: isId
                          ? (tvCastActive
                              ? 'Mushaf & highlight AI sedang tampil di layar besar'
                              : 'Tampilkan Mushaf 16:9, Terjemahan & Tajwid ke TV via QR')
                          : (tvCastActive
                              ? 'Mushaf & AI highlights live on big screen'
                              : 'Mirror 16:9 Mushaf, Translation & Tajweed to TV via QR'),
                      isActive: tvCastActive,
                      isDark: isDark,
                      textCol: textCol,
                      subCol: subCol,
                      onTap: () {
                        Navigator.of(sheetCtx).pop();
                        TvCastSheet.show(context);
                      },
                    ),
                    const SizedBox(height: 8),
                    _buildToolsTile(
                      icon: Icons.headphones_rounded,
                      title: isId
                          ? "Audio-Only Muroja'ah (Hands-Free)"
                          : "Audio-Only Muroja'ah (Hands-Free)",
                      subtitle: isId
                          ? 'Putar ayat → jeda baca → lanjut otomatis'
                          : 'Listen, recite in pause, auto-advance',
                      isActive: false,
                      isDark: isDark,
                      textCol: textCol,
                      subCol: subCol,
                      onTap: () {
                        Navigator.of(sheetCtx).pop();
                        MurojaahAudioModeSheet.show(context);
                      },
                    ),
                    const SizedBox(height: 8),
                    _buildToolsTile(
                      icon: Icons.graphic_eq_rounded,
                      title: isId
                          ? 'Tarannum & Perpustakaan Maqam'
                          : 'Tarannum & Maqam Studio',
                      subtitle: isId
                          ? '8 Maqam, Tuner ¼ nada, Perpustakaan & kirim contoh ke Majlis'
                          : '8 Maqamat, microtonal tuner, Library & Majlis wave guide',
                      isActive: false,
                      isDark: isDark,
                      textCol: textCol,
                      subCol: subCol,
                      onTap: () {
                        Navigator.of(sheetCtx).pop();
                        PitchMaqamSheet.show(
                          context,
                          initialSurah: AppState.instance.lastSurah,
                          initialAyah: AppState.instance.lastAyah,
                        );
                      },
                    ),
                    const SizedBox(height: 8),
                    _buildToolsTile(
                      icon: blurActive
                          ? Icons.visibility_off_rounded
                          : Icons.visibility_rounded,
                      title: isId
                          ? 'Sembunyikan Ayat (Hafalan)'
                          : (isAr ? 'إخفاء الآيات (للحفظ)' : 'Hide Verses (Hifz)'),
                      subtitle: isId
                          ? (blurActive ? 'Aktif — ayat disamarkan' : 'Nonaktif')
                          : (blurActive ? 'Active' : 'Off'),
                      isActive: blurActive,
                      isDark: isDark,
                      textCol: textCol,
                      subCol: subCol,
                      trailing: Switch.adaptive(
                        value: blurActive,
                        activeTrackColor: const Color(0xFF10B981),
                        onChanged: (_) => onToggleBlur(),
                      ),
                      onTap: onToggleBlur,
                    ),
                    const SizedBox(height: 8),
                    _buildToolsTile(
                      icon: tajweedActive
                          ? Icons.record_voice_over_rounded
                          : Icons.record_voice_over_outlined,
                      title: isId
                          ? 'Pemeriksa Tajwid'
                          : (isAr ? 'مدقق التجويد' : 'Tajweed Checker'),
                      subtitle: isId
                          ? (tajweedActive
                              ? 'Aktif — tandai makhraj & mad'
                              : 'Nonaktif')
                          : (tajweedActive ? 'Active' : 'Off'),
                      isActive: tajweedActive,
                      isDark: isDark,
                      textCol: textCol,
                      subCol: subCol,
                      trailing: Switch.adaptive(
                        value: tajweedActive,
                        activeTrackColor: const Color(0xFF10B981),
                        onChanged: (_) => onToggleTajweed(),
                      ),
                      onTap: onToggleTajweed,
                    ),
                    const SizedBox(height: 8),
                    _buildToolsTile(
                      icon: Icons.headphones_rounded,
                      title: isId
                          ? 'Kontrol Murottal (Mode Arab / +Arti ID, Qari, Loop)'
                          : 'Murottal Controls (Arabic / +ID Mode, Qari, Loop)',
                      subtitle: isId
                          ? 'Atur Murottal saja atau Qari + Arti Audio, kecepatan & sleep timer'
                          : 'Switch Arabic only or Qari + ID audio, speed, loop & sleep timer',
                      isDark: isDark,
                      textCol: textCol,
                      subCol: subCol,
                      onTap: () {
                        Navigator.of(sheetCtx).pop();
                        MurottalControlSheet.show(context);
                      },
                    ),
                    const SizedBox(height: 8),
                    _buildToolsTile(
                      icon: Icons.fact_check_rounded,
                      title: isId
                          ? 'Laporan Majlis & Riwayat Evaluasi'
                          : 'Majlis Report & Evaluation History',
                      subtitle: isId
                          ? 'Ringkasan sesi, catatan koreksi simakan & bagikan laporan'
                          : 'Session summary, word corrections & shareable report',
                      isDark: isDark,
                      textCol: textCol,
                      subCol: subCol,
                      onTap: () {
                        Navigator.of(sheetCtx).pop();
                        EvaluationHistorySheet.show(
                          context,
                          initialTab: MaglisController.instance.inSession ? 1 : 0,
                        );
                      },
                    ),
                    const SizedBox(height: 8),
                    _buildToolsTile(
                      icon: Icons.sync_rounded,
                      title: isId
                          ? 'Sinkronisasi Penanda (QR / Kode)'
                          : 'Sync Bookmarks Across Devices',
                      subtitle: isId
                          ? 'Pindahkan batas baca & progress khatam antara HP, TV & Web'
                          : 'Transfer reading pins & Khatam progress via QR/Code',
                      isDark: isDark,
                      textCol: textCol,
                      subCol: subCol,
                      onTap: () {
                        Navigator.of(sheetCtx).pop();
                        StudySyncSheet.show(context);
                      },
                    ),
                    const SizedBox(height: 8),
                    _buildToolsTile(
                      icon: Icons.settings_outlined,
                      title: isId
                          ? 'Pengaturan Tampilan & Audio'
                          : (isAr ? 'الإعدادات' : 'Settings'),
                      isDark: isDark,
                      textCol: textCol,
                      subCol: subCol,
                      onTap: () {
                        Navigator.of(sheetCtx).pop();
                        onSettingsTap();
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
      },
    );
  }

  Widget _buildToolsTile({
    required IconData icon,
    required String title,
    String? subtitle,
    bool isActive = false,
    required bool isDark,
    required Color textCol,
    required Color subCol,
    Widget? trailing,
    required VoidCallback onTap,
  }) {
    const Color emerald = Color(0xFF10B981);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: isActive
                ? emerald.withValues(alpha: isDark ? 0.14 : 0.08)
                : (isDark
                    ? Colors.white.withValues(alpha: 0.04)
                    : Colors.black.withValues(alpha: 0.025)),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: isActive
                  ? emerald.withValues(alpha: 0.45)
                  : (isDark
                      ? Colors.white.withValues(alpha: 0.07)
                      : Colors.black.withValues(alpha: 0.05)),
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: (isActive ? emerald : subCol)
                      .withValues(alpha: isDark ? 0.18 : 0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                alignment: Alignment.center,
                child: Icon(
                  icon,
                  size: 18,
                  color: isActive ? emerald : textCol,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        color: textCol,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (subtitle != null && subtitle.isNotEmpty)
                      Text(
                        subtitle,
                        style: TextStyle(
                          color: subCol,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                  ],
                ),
              ),
              trailing ??
                  Icon(
                    Icons.chevron_right_rounded,
                    size: 18,
                    color: subCol,
                  ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildLeaveButton({
    required double height,
    required double dockHeight,
    required bool isDark,
    required bool isAr,
    required VoidCallback onTap,
  }) {
    const Color rose = Color(0xFFF43F5E);
    return Tooltip(
      message: isAr ? 'مغادرة المجلس' : 'Keluar Majlis',
      waitDuration: const Duration(milliseconds: 350),
      child: _TapScale(
        onTap: onTap,
        child: SizedBox(
          height: dockHeight,
          child: Center(
            child: Container(
              width: double.infinity,
              height: height,
              decoration: BoxDecoration(
                color: rose.withValues(alpha: isDark ? 0.22 : 0.13),
                borderRadius: BorderRadius.circular(10.0),
                border: Border.all(
                  color: rose.withValues(alpha: isDark ? 0.45 : 0.35),
                  width: 1.0,
                ),
              ),
              alignment: Alignment.center,
              child: const Icon(
                Icons.call_end_rounded,
                size: 18.5,
                color: rose,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildMaglisEntryButton({
    required bool isDark,
    required bool isAr,
    required double width,
    required double height,
    required double dockHeight,
    required bool showNewBadge,
    required VoidCallback onTap,
  }) {
    final isId = AppState.instance.isIndonesian;
    final tooltip =
        isId ? 'Majlis Ngaji Bareng' : (isAr ? 'مجلس القرآن' : 'Quran Majlis');
    const Color warmGold = Color(0xFFD97706);

    final btn = Tooltip(
      message: tooltip,
      waitDuration: const Duration(milliseconds: 350),
      child: _TapScale(
        onTap: onTap,
        child: SizedBox(
          width: width,
          height: dockHeight,
          child: Center(
            child: Container(
              width: width,
              height: height,
              decoration: BoxDecoration(
                color: isDark
                    ? const Color(0xFFF59E0B).withValues(alpha: 0.14)
                    : const Color(0xFFF59E0B).withValues(alpha: 0.10),
                borderRadius: BorderRadius.circular(12.0),
              ),
              alignment: Alignment.center,
              child: Icon(
                Icons.groups_rounded,
                size: 21.0,
                color: isDark ? const Color(0xFFFBBF24) : warmGold,
              ),
            ),
          ),
        ),
      ),
    );

    if (!showNewBadge) return btn;

    return Stack(
      clipBehavior: Clip.none,
      children: [
        btn,
        Positioned(
          top: 4.0,
          right: isAr ? 2.0 : null,
          left: isAr ? null : 2.0,
          child: IgnorePointer(
            child: Container(
              width: 8.0,
              height: 8.0,
              decoration: BoxDecoration(
                color: const Color(0xFFF59E0B),
                shape: BoxShape.circle,
                border: Border.all(
                  color: isDark ? const Color(0xFF0F151D) : Colors.white,
                  width: 1.3,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildSurahPill({
    required bool isDark,
    required bool isAr,
    required bool isNarrow,
    required double height,
    required double dockHeight,
  }) {
    final Color fgColor = _btnFg(isDark);
    final Color effectiveFg = isIqroMode
        ? (isDark ? const Color(0xFF34D399) : const Color(0xFF047857))
        : fgColor;

    return Semantics(
      button: true,
      label: AppState.instance.isIndonesian
          ? 'Pilih Surah atau Halaman: $surahName'
          : 'Select Surah or Page: $surahName',
      child: _TapScale(
        onTap: onSurahTap,
      child: SizedBox(
        height: dockHeight,
        child: Center(
          child: Container(
            height: height,
            padding: EdgeInsets.symmetric(horizontal: isNarrow ? 8.0 : 11.0),
            decoration: BoxDecoration(
              color: isIqroMode
                  ? const Color(0xFF10B981)
                      .withValues(alpha: isDark ? 0.16 : 0.10)
                  : (isDark
                      ? Colors.white.withValues(alpha: 0.06)
                      : Colors.black.withValues(alpha: 0.045)),
              borderRadius: BorderRadius.circular(14.0),
              border: isIqroMode
                  ? Border.all(
                      color: const Color(0xFF10B981)
                          .withValues(alpha: isDark ? 0.45 : 0.35),
                      width: 1.0,
                    )
                  : null,
            ),
            child: Row(
              children: [
                if (isIqroMode)
                  Icon(
                    Icons.auto_stories_rounded,
                    size: isNarrow ? 15.5 : 16.5,
                    color: const Color(0xFF10B981),
                  )
                else
                  _EmptyMushafIcon(
                    size: isNarrow ? 16.0 : 17.0,
                    color: isDark
                        ? const Color(0xFF94A3B8)
                        : const Color(0xFF64748B),
                  ),
                SizedBox(width: isNarrow ? 5.0 : 7.0),
                Expanded(
                  child: Text(
                    surahName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontFamily: 'cairo',
                      color: effectiveFg,
                      fontSize: isNarrow ? 12.0 : (isAr ? 13.5 : 13.0),
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                Icon(
                  Icons.keyboard_arrow_down_rounded,
                  color: isIqroMode
                      ? const Color(0xFF10B981)
                      : (isDark
                          ? const Color(0xFF94A3B8)
                          : const Color(0xFF64748B)),
                  size: isNarrow ? 16.0 : 17.5,
                ),
              ],
            ),
          ),
        ),
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Prevents RenderFlex Overflow During Collapse / Decollapse Width Transitions
// ─────────────────────────────────────────────────────────────────────────────
class _NonOverflowingActionRow extends StatelessWidget {
  final double minWidth;
  final Widget child;

  const _NonOverflowingActionRow({
    super.key,
    required this.minWidth,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth >= minWidth) {
          return child;
        }
        return ClipRect(
          child: OverflowBox(
            minWidth: minWidth,
            maxWidth: minWidth,
            alignment: Alignment.centerRight,
            child: SizedBox(
              width: minWidth,
              child: child,
            ),
          ),
        );
      },
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Empty Open Mushaf Vector Icon (No inner lines)
// ─────────────────────────────────────────────────────────────────────────────
class _EmptyMushafIcon extends StatelessWidget {
  final double size;
  final Color color;

  const _EmptyMushafIcon({required this.size, required this.color});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(painter: _EmptyMushafPainter(color)),
    );
  }
}

class _EmptyMushafPainter extends CustomPainter {
  final Color color;
  _EmptyMushafPainter(this.color);

  final Paint _paint = Paint()
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round
    ..isAntiAlias = true;

  final Path _path = Path();

  @override
  void paint(Canvas canvas, Size size) {
    final double w = size.width;
    final double h = size.height;
    _paint
      ..color = color
      ..strokeWidth = w * 0.095;

    _path.reset();
    _path
      ..moveTo(w * 0.50, h * 0.25)
      ..quadraticBezierTo(w * 0.31, h * 0.17, w * 0.12, h * 0.23)
      ..lineTo(w * 0.12, h * 0.75)
      ..quadraticBezierTo(w * 0.31, h * 0.69, w * 0.50, h * 0.79)
      ..moveTo(w * 0.50, h * 0.25)
      ..quadraticBezierTo(w * 0.69, h * 0.17, w * 0.88, h * 0.23)
      ..lineTo(w * 0.88, h * 0.75)
      ..quadraticBezierTo(w * 0.69, h * 0.69, w * 0.50, h * 0.79);

    canvas.drawPath(_path, _paint);
    canvas.drawLine(
      Offset(w * 0.50, h * 0.25),
      Offset(w * 0.50, h * 0.80),
      _paint,
    );
  }

  @override
  bool shouldRepaint(covariant _EmptyMushafPainter old) => old.color != color;
}

// ─────────────────────────────────────────────────────────────────────────────
// Smooth 4-Bar Audio Waveform
// ─────────────────────────────────────────────────────────────────────────────
class _AudioWaveform extends StatefulWidget {
  const _AudioWaveform();

  @override
  State<_AudioWaveform> createState() => _AudioWaveformState();
}

class _AudioWaveformState extends State<_AudioWaveform>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  bool _isCurrentRoute = true;
  Animation<double>? _secondaryAnimation;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1600),
    );
    if (!AppModalRouteObserver.instance.isModalOpen) {
      _ctrl.repeat();
    }
    AppModalRouteObserver.instance.activeModalsNotifier
        .addListener(_onModalStateChanged);
  }

  void _onModalStateChanged() {
    if (!mounted) return;
    _syncAnimationState();
  }

  void _syncAnimationState() {
    final bool isModalOpen = AppModalRouteObserver.instance.isModalOpen;
    final bool isCovered = !_isCurrentRoute ||
        isModalOpen ||
        (_secondaryAnimation != null && !_secondaryAnimation!.isDismissed);

    if (isCovered) {
      if (_ctrl.isAnimating) _ctrl.stop();
    } else {
      if (!_ctrl.isAnimating) _ctrl.repeat();
    }
  }

  void _onSecondaryStatus(AnimationStatus status) {
    if (!mounted) return;
    _syncAnimationState();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    final isCurrent = route?.isCurrent ?? true;
    _isCurrentRoute = isCurrent;

    final newSecondary = route?.secondaryAnimation;
    if (newSecondary != _secondaryAnimation) {
      _secondaryAnimation?.removeStatusListener(_onSecondaryStatus);
      _secondaryAnimation = newSecondary;
      _secondaryAnimation?.addStatusListener(_onSecondaryStatus);
    }

    _syncAnimationState();
  }

  @override
  void dispose() {
    AppModalRouteObserver.instance.activeModalsNotifier
        .removeListener(_onModalStateChanged);
    _secondaryAnimation?.removeStatusListener(_onSecondaryStatus);
    _secondaryAnimation = null;
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: SizedBox(
        width: 24,
        height: 18,
        child: AnimatedBuilder(
          animation: _ctrl,
          builder: (context, _) =>
              CustomPaint(painter: _WaveformPainter(_ctrl.value)),
        ),
      ),
    );
  }
}

class _WaveformPainter extends CustomPainter {
  final double progress;
  _WaveformPainter(this.progress);

  static final Paint _paint = Paint()..color = Colors.white;

  @override
  void paint(Canvas canvas, Size size) {
    final double t = progress * 2.0 * math.pi;
    const double barW = 2.6;
    const double gap = 2.6;
    double x = (size.width - (4 * barW + 3 * gap)) / 2.0;
    final double cy = size.height / 2.0;

    void drawBar(double h) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(x, cy - h / 2.0, barW, h),
          const Radius.circular(1.3),
        ),
        _paint,
      );
      x += barW + gap;
    }

    drawBar(6.0 + 3.0 * math.sin(t));
    drawBar(10.0 + 4.5 * math.sin(t + 1.4));
    drawBar(9.5 + 4.0 * math.sin(t + 2.8));
    drawBar(6.5 + 3.0 * math.sin(t + 4.2));
  }

  @override
  bool shouldRepaint(covariant _WaveformPainter old) =>
      old.progress != progress;
}

class _CenterOrbMicWave extends StatelessWidget {
  final double level;
  const _CenterOrbMicWave({required this.level});

  @override
  Widget build(BuildContext context) {
    final double boost = level.clamp(0.0, 1.0) * 4.5;
    Widget miniBar(double baseH) {
      return AnimatedContainer(
        duration: const Duration(milliseconds: 90),
        width: 2.2,
        height: (baseH + boost).clamp(4.0, 16.0),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.92),
          borderRadius: BorderRadius.circular(2),
        ),
      );
    }

    return Row(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        miniBar(5.0),
        const SizedBox(width: 2),
        miniBar(9.0),
        const SizedBox(width: 2),
        miniBar(6.0),
        const SizedBox(width: 3),
        const Icon(Icons.mic_rounded, color: Colors.white, size: 22.0),
        const SizedBox(width: 3),
        miniBar(6.0),
        const SizedBox(width: 2),
        miniBar(9.0),
        const SizedBox(width: 2),
        miniBar(5.0),
      ],
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Robust Touch Handler with Tap Animation
// ─────────────────────────────────────────────────────────────────────────────
class _TapScale extends StatefulWidget {
  final Widget child;
  final VoidCallback onTap;

  const _TapScale({
    super.key,
    required this.child,
    required this.onTap,
  });

  @override
  State<_TapScale> createState() => _TapScaleState();
}

class _TapScaleState extends State<_TapScale> {
  final ValueNotifier<bool> _down = ValueNotifier<bool>(false);

  @override
  void dispose() {
    _down.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: (_) => _down.value = true,
      onPointerUp: (_) => _down.value = false,
      onPointerCancel: (_) => _down.value = false,
      child: AppFocusableAction(
        borderRadius: 14,
        onTap: widget.onTap,
        child: ValueListenableBuilder<bool>(
          valueListenable: _down,
          builder: (context, isDown, child) {
            return AnimatedScale(
              scale: isDown ? 0.94 : 1.0,
              duration: const Duration(milliseconds: 60),
              curve: Curves.easeOutCubic,
              child: child,
            );
          },
          child: widget.child,
        ),
      ),
    );
  }
}

/// Crisp vector silhouette icon representing a Muslim in Sujud (prostration)
/// on a prayer mat, used for the Mode Prayer toggle button.
class SujudIcon extends StatelessWidget {
  final double size;
  final Color color;

  const SujudIcon({
    super.key,
    this.size = 22.0,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _SujudIconPainter(color: color),
      ),
    );
  }
}

class _SujudIconPainter extends CustomPainter {
  final Color color;

  const _SujudIconPainter({required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final double sx = size.width / 24.0;
    final double sy = size.height / 24.0;
    final double s = math.min(sx, sy);

    // 1. Sajadah (prayer mat) baseline
    final Paint matPaint = Paint()
      ..color = color.withValues(alpha: 0.72)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.7 * s
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(
      Offset(2.2 * sx, 20.6 * sy),
      Offset(21.8 * sx, 20.6 * sy),
      matPaint,
    );

    // 2. Head touching the prayer mat (prostration)
    final Paint fillPaint = Paint()
      ..color = color
      ..style = PaintingStyle.fill;
    canvas.drawCircle(
      Offset(18.7 * sx, 16.7 * sy),
      2.35 * s,
      fillPaint,
    );

    // 3. Body in Sujud: palm/arm -> arched back -> folded thigh/knee -> shin/foot
    final Paint bodyPaint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.75 * s
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final Path body = Path()
      ..moveTo(14.6 * sx, 18.0 * sy) // palm/forearm on mat
      ..lineTo(14.3 * sx, 14.3 * sy) // shoulder
      ..quadraticBezierTo(
        11.2 * sx,
        9.6 * sy, // high curved back
        7.8 * sx,
        11.2 * sy, // hip
      )
      ..lineTo(7.8 * sx, 17.9 * sy) // knee on mat
      ..lineTo(3.3 * sx, 17.9 * sy); // shin & foot on mat
    canvas.drawPath(body, bodyPaint);
  }

  @override
  bool shouldRepaint(covariant _SujudIconPainter oldDelegate) =>
      oldDelegate.color != color;
}
