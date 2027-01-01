import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../audio/murojaah_audio_mode_sheet.dart';
import '../../audio/pitch_maqam_sheet.dart';
import '../../audio/screen_recording_service.dart';
import '../../core/app_flavor.dart';
import '../../core/app_state.dart';
import '../../core/hafiz_srs_service.dart';
import '../../core/highlighting_controller.dart';
import '../../core/prayer_flow_models.dart';
import '../../core/prayer_schedule_service.dart';
import '../../core/qibla_math.dart';
import '../../core/quran_study_service.dart';
import '../../maglis/maglis_controller.dart';
import '../adhan_clock_screen.dart';
import '../murottal_video_studio_screen.dart';
import '../sajadah_smart_view.dart';
import '../sholat_tutor_view.dart';
import '../tajweed_academy_screen.dart';
import '../voice_ayat_guide_screen.dart';
import '../widgets/dialogs/dialog_service.dart';
import '../widgets/dialogs/tv_cast_sheet.dart';
import '../widgets/hafiz_guided_hub_view.dart';
import '../widgets/hafiz_kids_ui.dart';
import '../widgets/hafiz_reminder_sheet.dart';
import '../widgets/mipray_kids_widgets.dart';
import 'home_visuals.dart';

/// Shared colorful header bar used by the 4 standalone flavor apps
/// (`Mi-Qro`, `Mi-Hafiz`, `Mi-Pray`, `Mi-Studio`).
class _FlavorTopBar extends StatelessWidget {
  final AppFlavorConfig config;
  final HomePalette p;
  final IconData brandIcon;
  final Widget? trailingExtra;
  final VoidCallback onOpenSettings;

  const _FlavorTopBar({
    required this.config,
    required this.p,
    required this.brandIcon,
    required this.onOpenSettings,
    this.trailingExtra,
  });

  @override
  Widget build(BuildContext context) {
    final app = AppState.instance;
    return Row(
      children: [
        Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: config.heroGradient.take(2).toList(),
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(13),
            boxShadow: [
              BoxShadow(
                color: config.primaryColor.withValues(alpha: 0.30),
                blurRadius: 10,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Icon(brandIcon, color: Colors.white, size: 22),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                config.appName,
                style: TextStyle(
                  fontFamily: 'cairo',
                  fontSize: 18,
                  fontWeight: FontWeight.w900,
                  color: p.textPrimary,
                  height: 1.05,
                ),
              ),
              Text(
                config.tagline(isId: app.isIndonesian),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: 'cairo',
                  fontSize: 10.5,
                  fontWeight: FontWeight.w600,
                  color: p.textMuted,
                ),
              ),
            ],
          ),
        ),
        if (trailingExtra != null) ...[
          trailingExtra!,
          const SizedBox(width: 6),
        ],
        _CircleActionBtn(
          p: p,
          icon: app.isDarkMode
              ? Icons.light_mode_rounded
              : Icons.dark_mode_rounded,
          onTap: () {
            HapticFeedback.selectionClick();
            app.setTheme(app.isDarkMode ? AppTheme.white : AppTheme.black);
          },
        ),
        const SizedBox(width: 6),
        _CircleActionBtn(
          p: p,
          icon: Icons.tune_rounded,
          onTap: () {
            HapticFeedback.selectionClick();
            onOpenSettings();
          },
        ),
      ],
    );
  }
}

class _CircleActionBtn extends StatelessWidget {
  final HomePalette p;
  final IconData icon;
  final VoidCallback onTap;

  const _CircleActionBtn({
    required this.p,
    required this.icon,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: p.cardBg,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: p.cardBorder),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: SizedBox(
          width: 38,
          height: 38,
          child: Icon(icon, size: 19, color: p.textPrimary),
        ),
      ),
    );
  }
}

class _FlavorFeatureCard extends StatelessWidget {
  final HomePalette p;
  final IconData icon;
  final List<Color> gradient;
  final String title;
  final String subtitle;
  final String? badge;
  final VoidCallback onTap;

  const _FlavorFeatureCard({
    required this.p,
    required this.icon,
    required this.gradient,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.badge,
  });

  @override
  Widget build(BuildContext context) {
    return HomeTapScale(
      onTap: () {
        HapticFeedback.selectionClick();
        onTap();
      },
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: [
              gradient.first.withValues(alpha: p.isDark ? 0.24 : 0.12),
              gradient.last.withValues(alpha: p.isDark ? 0.14 : 0.06),
            ],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: gradient.first.withValues(alpha: p.isDark ? 0.45 : 0.30),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: gradient,
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    borderRadius: BorderRadius.circular(13),
                    boxShadow: [
                      BoxShadow(
                        color: gradient.first.withValues(alpha: 0.32),
                        blurRadius: 10,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: Icon(icon, color: Colors.white, size: 22),
                ),
                const Spacer(),
                if (badge != null) ...[
                  const SizedBox(width: 6),
                  Flexible(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: gradient.first.withValues(alpha: 0.18),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        badge!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: 'cairo',
                          fontSize: 10,
                          fontWeight: FontWeight.w800,
                          color: p.isDark ? Colors.white : gradient.last,
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 12),
            Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontFamily: 'cairo',
                fontSize: 14.5,
                fontWeight: FontWeight.w900,
                color: p.textPrimary,
              ),
            ),
            const SizedBox(height: 3),
            Text(
              subtitle,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontFamily: 'cairo',
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: p.textMuted,
                height: 1.25,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _FlavorHeroBannerCard extends StatelessWidget {
  final List<Color> gradient;
  final Widget child;

  const _FlavorHeroBannerCard({
    required this.gradient,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: gradient,
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(24),
        boxShadow: [
          BoxShadow(
            color: gradient.first.withValues(alpha: 0.30),
            blurRadius: 18,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: child,
    );
  }
}

class _QuickPillButton extends StatelessWidget {
  final HomePalette p;
  final IconData icon;
  final Color accent;
  final String label;
  final VoidCallback onTap;

  const _QuickPillButton({
    required this.p,
    required this.icon,
    required this.accent,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: accent.withValues(alpha: p.isDark ? 0.18 : 0.10),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: accent.withValues(alpha: p.isDark ? 0.42 : 0.28),
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () {
          HapticFeedback.selectionClick();
          onTap();
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 16, color: accent),
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(
                  fontFamily: 'cairo',
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                  color: p.textPrimary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// =============================================================================
// 1. MI-QRO STANDALONE HOME
//    Al-Qur'an Mushaf & Terjemah • Murottal • Iqro 1–6 • Ngaji Bareng • TV Mode
// =============================================================================
class MiQroFlavorHomeView extends StatelessWidget {
  final HomePalette p;
  final HighlightingController controller;
  final String Function(int surah, bool isAr) getSurahName;
  final Future<void> Function({required bool mushafMode}) onOpenQuranReading;
  final Future<void> Function(int surah, int ayah, {bool? forceMushafMode})
      onJumpToSurahAyah;
  final VoidCallback onOpenStudyNavigator;
  final VoidCallback onOpenMurottal;
  final Future<void> Function({int? jilid}) onOpenIqro;
  final VoidCallback onOpenMaglis;
  final VoidCallback onOpenVoiceSearch;
  final VoidCallback onOpenSettings;

  const MiQroFlavorHomeView({
    super.key,
    required this.p,
    required this.controller,
    required this.getSurahName,
    required this.onOpenQuranReading,
    required this.onJumpToSurahAyah,
    required this.onOpenStudyNavigator,
    required this.onOpenMurottal,
    required this.onOpenIqro,
    required this.onOpenMaglis,
    required this.onOpenVoiceSearch,
    required this.onOpenSettings,
  });

  @override
  Widget build(BuildContext context) {
    final app = AppState.instance;
    final isId = app.isIndonesian;
    final isAr = app.isArabic;
    final maglis = MaglisController.instance;
    final pin = QuranStudyService.instance.primaryPin;
    final int surah = pin?.surah ?? app.lastSurah;
    final int ayah = pin?.ayah ?? app.lastAyah;
    final int page = pin?.page ?? app.currentMushafPage.value;
    final String surahName = getSurahName(surah, isAr);
    final int juz = QuranJuzCatalog.juzForPage(page);

    return ValueListenableBuilder<bool>(
      valueListenable: app.tahfizKidsModeNotifier,
      builder: (context, isKids, _) {
        return ListView(
          padding: EdgeInsets.fromLTRB(
            16,
            12,
            16,
            MediaQuery.paddingOf(context).bottom + 28,
          ),
          children: [
            _FlavorTopBar(
              config: AppFlavorConfig.miqroConfig,
              p: p,
              brandIcon: Icons.menu_book_rounded,
              onOpenSettings: onOpenSettings,
              trailingExtra: Kids3DButton(
                key: const ValueKey('miqro_kids_mode_switch_btn'),
                palette: isKids ? KidsToyboxTheme.gold : KidsToyboxTheme.sky,
                borderRadius: 999,
                depth: 2.5,
                showSparkle: isKids,
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 5,
                ),
                onTap: () {
                  HapticFeedback.selectionClick();
                  if (!isKids) {
                    app.mushafTranslationPinnedNotifier.value = true;
                  }
                  unawaited(KidsModeSwitchSheet.show(context));
                },
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      isKids
                          ? Icons.sports_esports_rounded
                          : Icons.workspace_premium_rounded,
                      size: 14,
                      color: isKids ? const Color(0xFF78350F) : Colors.white,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      isKids ? 'Kids' : 'Pro',
                      style: TextStyle(
                        color: isKids ? const Color(0xFF78350F) : Colors.white,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 14),

            // Hero Resume Card
            _FlavorHeroBannerCard(
              gradient: AppFlavorConfig.miqroConfig.heroGradient,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.20),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          pin != null
                              ? (isId ? '📌 Batas Baca' : '📌 Primary Bookmark')
                              : (isId ? '✨ Terakhir Dibaca' : '✨ Last Read'),
                          style: const TextStyle(
                            fontFamily: 'cairo',
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            color: Colors.white,
                          ),
                        ),
                      ),
                      const Spacer(),
                      Text(
                        'Juz $juz • ${isId ? 'Hal' : 'P.'} $page',
                        style: TextStyle(
                          fontFamily: 'cairo',
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: Colors.white.withValues(alpha: 0.90),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text(
                    surahName.isEmpty ? 'Al-Fatihah' : surahName,
                    style: const TextStyle(
                      fontFamily: 'cairo',
                      fontSize: 23,
                      fontWeight: FontWeight.w900,
                      color: Colors.white,
                      height: 1.1,
                    ),
                  ),
                  Text(
                    isId
                        ? 'Surah $surah • Ayat $ayah — Siap lanjut tilawah'
                        : 'Surah $surah • Ayah $ayah — Ready to resume',
                    style: TextStyle(
                      fontFamily: 'cairo',
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: Colors.white.withValues(alpha: 0.88),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(
                        child: FilledButton.icon(
                          style: FilledButton.styleFrom(
                            backgroundColor: Colors.white,
                            foregroundColor: const Color(0xFF065F46),
                            padding: const EdgeInsets.symmetric(vertical: 11),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                          onPressed: () =>
                              unawaited(onOpenQuranReading(mushafMode: true)),
                          icon:
                              const Icon(Icons.auto_stories_rounded, size: 18),
                          label: Text(
                            isId ? 'Buka Mushaf' : 'Open Mushaf',
                            style: const TextStyle(
                              fontFamily: 'cairo',
                              fontWeight: FontWeight.w900,
                              fontSize: 13,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            foregroundColor: Colors.white,
                            side: BorderSide(
                              color: Colors.white.withValues(alpha: 0.55),
                            ),
                            padding: const EdgeInsets.symmetric(vertical: 11),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                          onPressed: () =>
                              unawaited(onOpenQuranReading(mushafMode: false)),
                          icon: const Icon(Icons.translate_rounded, size: 18),
                          label: Text(
                            isId ? 'Terjemah' : 'Translation',
                            style: const TextStyle(
                              fontFamily: 'cairo',
                              fontWeight: FontWeight.w800,
                              fontSize: 13,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 9),
                  SizedBox(
                    width: double.infinity,
                    child: Kids3DButton(
                      key: const ValueKey('miqro_open_mushaf_kids_btn'),
                      palette: KidsToyboxTheme.gold,
                      borderRadius: 14,
                      depth: 3.0,
                      showSparkle: true,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 9,
                      ),
                      onTap: () {
                        HapticFeedback.mediumImpact();
                        app.mushafTranslationPinnedNotifier.value = true;
                        unawaited(app.setTahfizKidsMode(true));
                        unawaited(onOpenQuranReading(mushafMode: true));
                      },
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const Text('🎈', style: TextStyle(fontSize: 15)),
                          const SizedBox(width: 7),
                          Flexible(
                            child: Text(
                              isId
                                  ? 'Buka Mushaf Kids (Toybox Glossy)'
                                  : 'Open Kids Mushaf (Toybox Glossy)',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Color(0xFF78350F),
                                fontSize: 12.8,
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
            const SizedBox(height: 16),

        // Core 2x2 Feature Grid: Murottal, Iqro, Ngaji Bareng, TV Mode
        GridView.count(
          crossAxisCount: 2,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          crossAxisSpacing: 12,
          mainAxisSpacing: 12,
          childAspectRatio: 1.08,
          children: [
            _FlavorFeatureCard(
              p: p,
              icon: Icons.headphones_rounded,
              gradient: const [Color(0xFF38BDF8), Color(0xFF2563EB)],
              title: 'Murottal',
              subtitle: isId
                  ? 'Audio Qari dunia & sorotan per ayat'
                  : 'World Qaris with synced ayah audio',
              badge: 'HD Audio',
              onTap: onOpenMurottal,
            ),
            _FlavorFeatureCard(
              p: p,
              icon: Icons.school_rounded,
              gradient: const [Color(0xFF22C55E), Color(0xFF047857)],
              title: 'Iqro 1–6',
              subtitle: isId
                  ? 'Jilid ${app.iqroJilid} • Hal ${app.iqroPage}'
                  : 'Vol ${app.iqroJilid} • P.${app.iqroPage}',
              badge: isId ? 'Interaktif' : 'Guided',
              onTap: () => unawaited(onOpenIqro()),
            ),
            _FlavorFeatureCard(
              p: p,
              icon: Icons.groups_rounded,
              gradient: const [Color(0xFF14B8A6), Color(0xFF0284C7)],
              title: isId ? 'Ngaji Bareng' : 'Live Majlis',
              subtitle: maglis.inSession
                  ? (isId
                      ? 'Aktif • ${maglis.participantCount} peserta'
                      : 'Live • ${maglis.participantCount} peers')
                  : (isId
                      ? 'Majelis tadarus & simak suara langsung'
                      : 'Group recitation room with audio'),
              badge: maglis.inSession ? 'LIVE' : 'Majelis',
              onTap: onOpenMaglis,
            ),
            _FlavorFeatureCard(
              p: p,
              icon: Icons.tv_rounded,
              gradient: const [Color(0xFF8B5CF6), Color(0xFF4F46E5)],
              title: 'TV Mode & Cast',
              subtitle: isId
                  ? 'Tampilkan mushaf layar lebar ke TV'
                  : 'Cast live Mushaf & audio to TV',
              badge: 'Big Screen',
              onTap: () => unawaited(TvCastSheet.show(context)),
            ),
          ],
        ),
        const SizedBox(height: 16),

        // Quick Tools Wrap
        Text(
          isId ? 'AKSES CEPAT AL-QUR\'AN' : 'QUICK QURAN TOOLS',
          style: TextStyle(
            fontFamily: 'cairo',
            fontSize: 11,
            fontWeight: FontWeight.w800,
            letterSpacing: 0.8,
            color: p.textMuted,
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            _QuickPillButton(
              p: p,
              icon: Icons.mic_rounded,
              accent: const Color(0xFF10B981),
              label: isId ? 'Cari Ayat via Suara' : 'Voice Search',
              onTap: onOpenVoiceSearch,
            ),
            _QuickPillButton(
              p: p,
              icon: Icons.list_alt_rounded,
              accent: const Color(0xFF0EA5E9),
              label: isId ? 'Daftar Surat & Juz' : 'Surah & Juz Index',
              onTap: onOpenStudyNavigator,
            ),
            _QuickPillButton(
              p: p,
              icon: Icons.bookmark_rounded,
              accent: const Color(0xFFF59E0B),
              label: "Juz 'Amma",
              onTap: () => unawaited(
                onJumpToSurahAyah(78, 1, forceMushafMode: true),
              ),
            ),
            _QuickPillButton(
              p: p,
              icon: Icons.headset_mic_rounded,
              accent: const Color(0xFF8B5CF6),
              label: 'Voice Guide',
              onTap: () => unawaited(VoiceAyatGuideScreen.show(context)),
            ),
          ],
        ),
        const SizedBox(height: 16),

        // Iqro Quick Jilid Strip
        Text(
          isId ? 'PILIH JILID IQRO' : 'IQRO VOLUMES',
          style: TextStyle(
            fontFamily: 'cairo',
            fontSize: 11,
            fontWeight: FontWeight.w800,
            letterSpacing: 0.8,
            color: p.textMuted,
          ),
        ),
        const SizedBox(height: 8),
        SizedBox(
          height: 44,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: 6,
            separatorBuilder: (_, __) => const SizedBox(width: 8),
            itemBuilder: (_, idx) {
              final jilid = idx + 1;
              final active = app.iqroJilid == jilid;
              return ChoiceChip(
                selected: active,
                label: Text(
                  'Iqro $jilid',
                  style: TextStyle(
                    fontFamily: 'cairo',
                    fontWeight: FontWeight.w800,
                    color: active ? Colors.white : p.textPrimary,
                  ),
                ),
                selectedColor: const Color(0xFF10B981),
                backgroundColor: p.cardBg,
                side: BorderSide(color: p.cardBorder),
                onSelected: (_) => unawaited(onOpenIqro(jilid: jilid)),
              );
            },
          ),
        ),
      ],
    );
      },
    );
  }
}

// =============================================================================
// 2. MI-HAFIZ STANDALONE HOME
//    Opens straight into Studio Hafalan 3 Langkah + 1-tap Mode Pro & Pengingat
// =============================================================================
class MiHafizFlavorHomeView extends StatelessWidget {
  final HomePalette p;
  final HighlightingController controller;
  final VoidCallback onOpenMushaf;
  final Future<void> Function({int initialTabIndex}) onOpenProStudio;
  final VoidCallback onOpenMoreHafalanTools;
  final VoidCallback onOpenSettings;

  const MiHafizFlavorHomeView({
    super.key,
    required this.p,
    required this.controller,
    required this.onOpenMushaf,
    required this.onOpenProStudio,
    required this.onOpenMoreHafalanTools,
    required this.onOpenSettings,
  });

  @override
  Widget build(BuildContext context) {
    final isId = AppState.instance.isIndonesian;
    final safeBottom = MediaQuery.paddingOf(context).bottom;
    final Color pillBg =
        p.isDark ? const Color(0xF205271B) : const Color(0xFAFFFFFF);
    final Color pillBorder = p.isDark
        ? const Color(0xFF34D399).withValues(alpha: 0.28)
        : const Color(0xFF059669).withValues(alpha: 0.14);

    Widget buildNavItem({
      Key? key,
      required IconData icon,
      required String label,
      required VoidCallback onTap,
      bool isSelected = false,
      int badgeCount = 0,
    }) {
      return Expanded(
        child: HomeTapScale(
          key: key,
          borderRadius: BorderRadius.circular(24),
          onTap: onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            curve: Curves.easeOutCubic,
            width: double.infinity,
            height: double.infinity,
            alignment: Alignment.center,
            margin: const EdgeInsets.symmetric(horizontal: 2),
            padding: const EdgeInsets.symmetric(vertical: 4),
            decoration: isSelected
                ? BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: p.isDark
                          ? const [
                              Color(0xFF34D399),
                              Color(0xFF10B981),
                              Color(0xFF047857),
                            ]
                          : const [
                              Color(0xFF10B981),
                              Color(0xFF059669),
                            ],
                    ),
                    borderRadius: BorderRadius.circular(24),
                    boxShadow: [
                      BoxShadow(
                        color: const Color(0xFF10B981)
                            .withValues(alpha: p.isDark ? 0.36 : 0.24),
                        blurRadius: 10,
                        offset: const Offset(0, 2),
                      ),
                    ],
                  )
                : null,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Icon(
                      icon,
                      size: 20,
                      color: isSelected ? Colors.white : p.textMuted,
                    ),
                    if (badgeCount > 0)
                      Positioned(
                        top: -4,
                        right: -8,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 4,
                            vertical: 1,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFEF4444),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            badgeCount > 99 ? '99+' : '$badgeCount',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 8.5,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: isSelected ? Colors.white : p.textMuted,
                    fontSize: 10,
                    fontWeight: isSelected ? FontWeight.w800 : FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final app = AppState.instance;
    return ListenableBuilder(
      listenable: Listenable.merge([
        app.tahfizKidsModeNotifier,
        app.tahfizModeChosenNotifier,
      ]),
      builder: (context, _) {
        if (!app.hasChosenTahfizMode) {
          return KidsModeSelectorScreen(
            onSelectKidsMode: (kids) {
              unawaited(app.setTahfizKidsMode(kids, markChosen: true));
            },
          );
        }
        final bool isKids = app.isKidsMode;

        final Widget homeContent = Stack(
          children: [
            Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
                  child: _FlavorTopBar(
                    config: AppFlavorConfig.mihafizConfig,
                    p: p,
                    brandIcon: isKids
                        ? Icons.sports_esports_rounded
                        : Icons.workspace_premium_rounded,
                    onOpenSettings: onOpenSettings,
                    trailingExtra: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Kids3DButton(
                          key: const ValueKey('mihafiz_kids_mode_switch_btn'),
                          palette: isKids
                              ? KidsToyboxTheme.gold
                              : KidsToyboxTheme.sky,
                          borderRadius: 999,
                          depth: 2.5,
                          showSparkle: isKids,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 5,
                          ),
                          onTap: () => unawaited(
                            KidsModeSwitchSheet.show(context),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                isKids
                                    ? Icons.sports_esports_rounded
                                    : Icons.workspace_premium_rounded,
                                size: 14,
                                color: isKids
                                    ? const Color(0xFF78350F)
                                    : Colors.white,
                              ),
                              const SizedBox(width: 4),
                              Text(
                                isKids ? 'Kids' : 'Pro',
                                style: TextStyle(
                                  color: isKids
                                      ? const Color(0xFF78350F)
                                      : Colors.white,
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 6),
                        _CircleActionBtn(
                          p: p,
                          icon: Icons.notifications_active_rounded,
                          onTap: () =>
                              unawaited(HafizReminderSheet.show(context)),
                        ),
                      ],
                    ),
                  ),
                ),
                Expanded(
                  child: HafizGuidedHubView(
                    controller: controller,
                    unifiedMode: true,
                    bottomPadding: safeBottom + 116,
                    onOpenProTab: (tabIdx) =>
                        unawaited(onOpenProStudio(initialTabIndex: tabIdx)),
                    onOpenMoreHafalanTools: onOpenMoreHafalanTools,
                  ),
                ),
              ],
            ),

        // Floating rounded-pill Bottom Navigation Bar (Mi-Qro / Mi-Pray style)
        // with protruding glowing center Resume Hafalan orb button
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              14,
              0,
              14,
              safeBottom > 0 ? safeBottom + 6 : 12,
            ),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 580),
                child: SizedBox(
                  height: 82,
                  child: Stack(
                    clipBehavior: Clip.none,
                    alignment: Alignment.bottomCenter,
                    children: [
                      Positioned(
                        left: 0,
                        right: 0,
                        bottom: 0,
                        child: Container(
                          height: 62,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            color: pillBg,
                            borderRadius: BorderRadius.circular(31),
                            border: Border.all(color: pillBorder, width: 1.0),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(
                                  alpha: p.isDark ? 0.45 : 0.10,
                                ),
                                blurRadius: 22,
                                offset: const Offset(0, 6),
                              ),
                            ],
                          ),
                          child: ListenableBuilder(
                            listenable: HafizSrsService.instance,
                            builder: (_, __) {
                              final dueCount =
                                  HafizSrsService.instance.dueTodayCount;
                              return Row(
                                children: [
                                  buildNavItem(
                                    key: const ValueKey('mihafiz_nav_mushaf'),
                                    icon: Icons.auto_stories_rounded,
                                    label: 'Mushaf',
                                    onTap: onOpenMushaf,
                                  ),
                                  buildNavItem(
                                    icon: Icons.event_note_rounded,
                                    label: isId ? 'Program' : 'Program',
                                    badgeCount: dueCount,
                                    onTap: () => unawaited(
                                      onOpenProStudio(initialTabIndex: 0),
                                    ),
                                  ),
                                  const SizedBox(width: 74),
                                  buildNavItem(
                                    icon: Icons.map_rounded,
                                    label: isId ? 'Peta Juz' : '30 Juz',
                                    onTap: () => unawaited(
                                      onOpenProStudio(initialTabIndex: 1),
                                    ),
                                  ),
                                  buildNavItem(
                                    icon: Icons.settings_rounded,
                                    label: isId ? 'Setting' : 'Settings',
                                    onTap: onOpenSettings,
                                  ),
                                ],
                              );
                            },
                          ),
                        ),
                      ),
                      Positioned(
                        top: 0,
                        child: HomeShinyOrangeMicButton(
                          key: const ValueKey('mihafiz_center_play_button'),
                          isDark: p.isDark,
                          isRecording: false,
                          customIcon: const Icon(
                            Icons.play_arrow_rounded,
                            size: 34,
                            color: Colors.white,
                          ),
                          tooltip: isId
                              ? 'Lanjutkan Hafalan Aktif'
                              : 'Resume Active Memorization',
                          onTap: () => unawaited(
                            HafizGuidedHubView.resumeActiveSession(
                              context,
                              controller: controller,
                              onOpenProTab: (tabIdx) => unawaited(
                                onOpenProStudio(initialTabIndex: tabIdx),
                              ),
                              onOpenMoreHafalanTools: onOpenMoreHafalanTools,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
        return isKids ? KidsToyboxBackdrop(child: homeContent) : homeContent;
      },
    );
  }
}

// =============================================================================
// 3. MI-PRAY STANDALONE HOME
//    Jadwal Sholat 5 Waktu • Prayer Mode / Mode Imam • Sajadah Smart • Panduan Sholat
// =============================================================================
class MiPrayFlavorHomeView extends StatelessWidget {
  final HomePalette p;
  final VoidCallback onOpenPrayerMode;
  final VoidCallback onOpenImamSetup;
  final VoidCallback onOpenVoiceSearch;
  final VoidCallback onOpenJuzAmma;
  final VoidCallback onOpenSettings;

  const MiPrayFlavorHomeView({
    super.key,
    required this.p,
    required this.onOpenPrayerMode,
    required this.onOpenImamSetup,
    required this.onOpenVoiceSearch,
    required this.onOpenJuzAmma,
    required this.onOpenSettings,
  });

  void _showCityPicker(BuildContext context) {
    final isId = AppState.instance.isIndonesian;
    final current = PrayerScheduleService.instance.cityNotifier.value;
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: p.cardBgElevated,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 10),
              Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: p.textMuted.withValues(alpha: 0.35),
                  borderRadius: BorderRadius.circular(99),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 14, 18, 8),
                child: Row(
                  children: [
                    const Icon(Icons.location_on_rounded,
                        color: Color(0xFF0D9488)),
                    const SizedBox(width: 8),
                    Text(
                      isId ? 'Pilih Kota Jadwal Sholat' : 'Select Prayer City',
                      style: TextStyle(
                        fontFamily: 'cairo',
                        fontSize: 16,
                        fontWeight: FontWeight.w900,
                        color: p.textPrimary,
                      ),
                    ),
                  ],
                ),
              ),
              Flexible(
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: PrayerCityPreset.presets.length,
                  itemBuilder: (_, idx) {
                    final city = PrayerCityPreset.presets[idx];
                    final selected = city.id == current.id;
                    return ListTile(
                      leading: Icon(
                        selected
                            ? Icons.check_circle_rounded
                            : Icons.location_city_rounded,
                        color: selected ? const Color(0xFF0D9488) : p.textMuted,
                      ),
                      title: Text(
                        city.name,
                        style: TextStyle(
                          fontFamily: 'cairo',
                          fontWeight: FontWeight.w800,
                          color: p.textPrimary,
                        ),
                      ),
                      subtitle: Text(
                        city.countryLabel,
                        style: TextStyle(
                          fontFamily: 'cairo',
                          fontSize: 11,
                          color: p.textMuted,
                        ),
                      ),
                      onTap: () {
                        unawaited(PrayerScheduleService.instance.setCity(city));
                        Navigator.of(ctx).pop();
                      },
                    );
                  },
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final app = AppState.instance;
    return ListenableBuilder(
      listenable: Listenable.merge([
        app.tahfizKidsModeNotifier,
        app.tahfizModeChosenNotifier,
        PrayerScheduleService.instance.cityNotifier,
      ]),
      builder: (context, _) {
        if (!app.hasChosenTahfizMode) {
          return KidsModeSelectorScreen(
            onSelectKidsMode: (kids) {
              unawaited(app.setTahfizKidsMode(kids, markChosen: true));
            },
          );
        }
        final bool isId = app.isIndonesian;
        final svc = PrayerScheduleService.instance;
        final city = svc.cityNotifier.value;
        final snap = svc.computeSchedule();
        final qiblaDeg = QiblaMath.bearingDeg(city.latitude, city.longitude);
        final qiblaKm = QiblaMath.distanceKm(city.latitude, city.longitude);

        if (app.isKidsMode) {
          return _buildKidsHome(
            context,
            isId: isId,
            city: city,
            snap: snap,
            qiblaDeg: qiblaDeg,
            qiblaKm: qiblaKm,
          );
        }

        return _buildProHome(
          context,
          isId: isId,
          svc: svc,
          city: city,
          snap: snap,
          qiblaDeg: qiblaDeg,
          qiblaKm: qiblaKm,
        );
      },
    );
  }

  Widget _buildKidsHome(
    BuildContext context, {
    required bool isId,
    required PrayerCityPreset city,
    required PrayerScheduleSnapshot snap,
    required double qiblaDeg,
    required double qiblaKm,
  }) {
    final safeBottom = MediaQuery.paddingOf(context).bottom;
    final String nextName = snap.nextSlot.label(isId: isId);
    final String nextTime = PrayerScheduleSnapshot.formatHm(snap.nextSlotTime);
    final String countdown = snap.formatCountdown(isId: isId);

    return MiPrayKidsSkyBackdrop(
      slot: snap.nextSlot,
      child: Stack(
        children: [
          ListView(
            key: const ValueKey('mipray_kids_home_list'),
            padding: EdgeInsets.fromLTRB(16, 10, 16, safeBottom + 118),
            children: [
              // 1. Toybox Top Bar: Brand + City + Kids/Pro Toggle + Settings
              Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: [Color(0xFF34D399), Color(0xFF0D9488)],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: Colors.white, width: 2),
                      boxShadow: [
                        BoxShadow(
                          color: const Color(0xFF0F766E).withValues(alpha: 0.30),
                          offset: const Offset(0, 3),
                          blurRadius: 0,
                        ),
                      ],
                    ),
                    child: const Icon(
                      Icons.mosque_rounded,
                      color: Colors.white,
                      size: 21,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Mi-Pray Kids',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: 'cairo',
                            fontSize: 17,
                            fontWeight: FontWeight.w900,
                            color: KidsToyboxTheme.inkDark,
                            height: 1.05,
                          ),
                        ),
                        GestureDetector(
                          onTap: () => _showCityPicker(context),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                Icons.location_on_rounded,
                                size: 12,
                                color: Color(0xFF0D9488),
                              ),
                              const SizedBox(width: 2),
                              Flexible(
                                child: Text(
                                  '${city.name} • ${qiblaDeg.toStringAsFixed(0)}°',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontFamily: 'cairo',
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w800,
                                    color: KidsToyboxTheme.inkMuted,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 6),
                  const MiPrayKidsModePill(isKids: true),
                  const SizedBox(width: 6),
                  Kids3DCircleButton(
                    icon: Icons.tune_rounded,
                    palette: KidsToyboxTheme.white,
                    iconColor: KidsToyboxTheme.inkDark,
                    size: 36,
                    iconSize: 18,
                    onTap: onOpenSettings,
                  ),
                ],
              ),

              const SizedBox(height: 10),

              // 2. Unified Kids XP / Hearts / Level Row
              Center(child: KidsTopStatsRow(isId: isId)),

              const SizedBox(height: 12),

              // 3. Hufi Explorer Mascot + Living 5-Waktu Countdown Hero Card
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [Color(0xFF0EA5E9), Color(0xFF0D9488)],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.70),
                    width: 2.0,
                  ),
                  boxShadow: [
                    const BoxShadow(
                      color: Color(0xFF0F766E),
                      offset: Offset(0, 4.5),
                      blurRadius: 0,
                    ),
                    BoxShadow(
                      color: const Color(0xFF0284C7).withValues(alpha: 0.25),
                      offset: const Offset(0, 10),
                      blurRadius: 18,
                    ),
                  ],
                ),
                child: Row(
                  children: [
                    const KidsMascot(
                      type: KidsMascotType.hufiExplorer,
                      mood: KidsMascotMood.happy,
                      size: 64,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 9,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.22),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              isId
                                  ? '🕌 Sholat Berikutnya: $nextName'
                                  : '🕌 Next Prayer: $nextName',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 11,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                          ),
                          const SizedBox(height: 5),
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Text(
                                nextTime,
                                style: const TextStyle(
                                  fontFamily: 'cairo',
                                  fontSize: 29,
                                  fontWeight: FontWeight.w900,
                                  color: Colors.white,
                                  height: 1.0,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Flexible(
                                child: Padding(
                                  padding: const EdgeInsets.only(bottom: 3),
                                  child: Text(
                                    isId ? 'dalam $countdown' : 'in $countdown',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: Color(0xFFFEF08A),
                                      fontSize: 12,
                                      fontWeight: FontWeight.w900,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text(
                            isId
                                ? '🧭 Arah Ka\'bah ${qiblaDeg.toStringAsFixed(0)}° • ${qiblaKm.toStringAsFixed(0)} km'
                                : '🧭 Qibla ${qiblaDeg.toStringAsFixed(0)}° • ${qiblaKm.toStringAsFixed(0)} km',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: Colors.white.withValues(alpha: 0.92),
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 14),

              // 4. Daily 5-Waktu Star Sticker Board (+25 XP / +75 XP bonus)
              MiPrayKidsStickerBoard(snapshot: snap, isId: isId),

              const SizedBox(height: 12),

              // 4b. Smart Adhan Clock (Jam Adzan Pintar)
              MiPrayKidsFeatureCard(
                key: const ValueKey('mipray_kids_card_adhan_clock'),
                icon: Icons.access_time_filled_rounded,
                palette: KidsToyboxTheme.gold,
                title: isId ? 'Jam Adzan Pintar' : 'Smart Adhan Clock',
                subtitle: isId
                    ? 'Jam analog & digital bergaya langit sholat, suara adzan & hitung mundur iqomah!'
                    : 'Analog & digital sky clock, melodious adhan voice & iqamah countdown!',
                badge: isId ? 'Adzan' : 'Clock',
                onTap: () => unawaited(
                  AdhanClockScreen.show(
                    context,
                    onOpenPrayerMode: onOpenPrayerMode,
                    onOpenImamSetup: onOpenImamSetup,
                  ),
                ),
              ),

              const SizedBox(height: 12),

              // 5. Primary Toybox Feature Card: Ayo Sholat! (Prayer Mode & Setup Anak)
              MiPrayKidsFeatureCard(
                key: const ValueKey('mipray_kids_card_prayer_mode'),
                icon: Icons.mosque_rounded,
                palette: KidsToyboxTheme.green,
                title: isId ? 'Ayo Sholat Pintar!' : 'Smart Prayer Adventure!',
                subtitle: isId
                    ? 'Atur Rakaat Anak, surat pendek Juz \'Amma & pengingat ayat otomatis'
                    : 'Kid-friendly rakaat flow, Juz 30 short surahs & live AI tracking',
                badge: '+50 XP',
                onTap: onOpenImamSetup,
              ),

              const SizedBox(height: 10),

              // 6. Side-by-Side Toybox Cards: Kiblat & Sajadah | Belajar Sholat
              GridView.count(
                crossAxisCount: 2,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                crossAxisSpacing: 10,
                mainAxisSpacing: 10,
                childAspectRatio: 0.95,
                children: [
                  MiPrayKidsFeatureCard(
                    key: const ValueKey('mipray_kids_card_sajadah'),
                    compact: true,
                    icon: Icons.explore_rounded,
                    palette: KidsToyboxTheme.sky,
                    title: isId ? 'Petualangan Kiblat' : 'Qibla Quest',
                    subtitle: isId
                        ? 'Kompas Ka\'bah & sensor sujud pintar'
                        : 'Kaaba compass & smart sujud sensor',
                    badge: '+10 XP',
                    onTap: () => unawaited(
                      SajadahSmartScreen.show(
                        context,
                        onOpenImamMode: onOpenImamSetup,
                      ),
                    ),
                  ),
                  MiPrayKidsFeatureCard(
                    key: const ValueKey('mipray_kids_card_tutor'),
                    compact: true,
                    icon: Icons.menu_book_rounded,
                    palette: KidsToyboxTheme.orange,
                    title: isId ? 'Belajar Sholat' : 'Salah Tutor',
                    subtitle: isId
                        ? 'Animasi gerakan, bacaan Arab & kuis seru'
                        : 'Animated postures, Arabic audio & quiz',
                    badge: '+40 XP',
                    onTap: () => unawaited(SholatTutorScreen.show(context)),
                  ),
                ],
              ),

              const SizedBox(height: 10),

              // 7. Pop-It Tasbih & Dzikir Anak
              MiPrayKidsFeatureCard(
                key: const ValueKey('mipray_kids_card_tasbih'),
                icon: Icons.bubble_chart_rounded,
                palette: KidsToyboxTheme.pink,
                title: isId
                    ? 'Gelembung Tasbih & Dzikir'
                    : 'Pop-It Tasbih & Dhikr',
                subtitle: isId
                    ? 'Tekan bola tasbih warna-warni, kumpulkan bintang & baca Al-Ma\'tsurat'
                    : 'Tap colorful tasbih bubbles, collect stars & recite Al-Ma\'tsurat',
                badge: '+15 XP',
                onTap: () => unawaited(
                  SajadahSmartScreen.show(
                    context,
                    initialTab: 2,
                    onOpenImamMode: onOpenImamSetup,
                  ),
                ),
              ),

              const SizedBox(height: 10),

              // 8. Cari Surat Pendek via Suara
              MiPrayKidsFeatureCard(
                key: const ValueKey('mipray_kids_card_voice_search'),
                icon: Icons.mic_rounded,
                palette: KidsToyboxTheme.purple,
                title: isId
                    ? 'Cari Surat Pendek via Suara'
                    : 'Voice Surah Finder',
                subtitle: isId
                    ? 'Bacakan potongan ayat, QoriBot langsung temukan suratnya!'
                    : 'Recite any verse and QoriBot finds the surah instantly!',
                badge: 'AI Voice',
                onTap: onOpenVoiceSearch,
              ),

              const SizedBox(height: 12),

              // 9. Quick Toybox 3D Action Pills
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  Kids3DButton(
                    palette: KidsToyboxTheme.teal,
                    borderRadius: 999,
                    depth: 2.5,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    onTap: onOpenPrayerMode,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.play_arrow_rounded,
                          color: Colors.white,
                          size: 16,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          isId ? 'Mulai Sholat Langsung' : 'Quick Prayer Mode',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Kids3DButton(
                    palette: KidsToyboxTheme.gold,
                    borderRadius: 999,
                    depth: 2.5,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    onTap: onOpenJuzAmma,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.auto_stories_rounded,
                          color: Color(0xFF78350F),
                          size: 15,
                        ),
                        const SizedBox(width: 5),
                        Text(
                          isId ? "Surat Pendek Juz 'Amma" : 'Short Surahs (Juz 30)',
                          style: const TextStyle(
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
            ],
          ),

          // Toybox Glossy Bottom Navigation Dock with raised Sujud orb
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: MiPrayKidsBottomDock(
              isId: isId,
              onOpenDzikir: () => unawaited(
                SajadahSmartScreen.show(
                  context,
                  initialTab: 2,
                  onOpenImamMode: onOpenImamSetup,
                ),
              ),
              onOpenSajadah: () => unawaited(
                SajadahSmartScreen.show(
                  context,
                  onOpenImamMode: onOpenImamSetup,
                ),
              ),
              onOpenPrayerMode: onOpenPrayerMode,
              onOpenImamSetup: onOpenImamSetup,
              onOpenPanduan: () => unawaited(SholatTutorScreen.show(context)),
              onOpenSettings: onOpenSettings,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildProHome(
    BuildContext context, {
    required bool isId,
    required PrayerScheduleService svc,
    required PrayerCityPreset city,
    required PrayerScheduleSnapshot snap,
    required double qiblaDeg,
    required double qiblaKm,
  }) {
    final slots = const [
      PrayerSlotKind.subuh,
      PrayerSlotKind.dzuhur,
      PrayerSlotKind.ashar,
      PrayerSlotKind.maghrib,
      PrayerSlotKind.isya,
    ];

    final safeBottom = MediaQuery.paddingOf(context).bottom;
    final Color pillBg =
        p.isDark ? const Color(0xF205271B) : const Color(0xFAFFFFFF);
    final Color pillBorder = p.isDark
        ? const Color(0xFF34D399).withValues(alpha: 0.28)
        : const Color(0xFF059669).withValues(alpha: 0.14);

    Widget buildNavItem({
      required IconData icon,
      required String label,
      required VoidCallback onTap,
      bool isSelected = false,
    }) {
      return Expanded(
        child: HomeTapScale(
          borderRadius: BorderRadius.circular(24),
          onTap: () {
            HapticFeedback.selectionClick();
            onTap();
          },
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            curve: Curves.easeOutCubic,
            margin: const EdgeInsets.symmetric(horizontal: 2),
            padding: const EdgeInsets.symmetric(vertical: 6),
            decoration: isSelected
                ? BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: p.isDark
                          ? const [
                              Color(0xFF34D399),
                              Color(0xFF10B981),
                              Color(0xFF047857),
                            ]
                          : const [
                              Color(0xFF10B981),
                              Color(0xFF059669),
                            ],
                    ),
                    borderRadius: BorderRadius.circular(24),
                    boxShadow: [
                      BoxShadow(
                        color: const Color(0xFF10B981)
                            .withValues(alpha: p.isDark ? 0.36 : 0.24),
                        blurRadius: 10,
                        offset: const Offset(0, 2),
                      ),
                    ],
                  )
                : null,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  icon,
                  size: 20,
                  color: isSelected ? Colors.white : p.textMuted,
                ),
                const SizedBox(height: 2),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: isSelected ? Colors.white : p.textMuted,
                    fontSize: 10,
                    fontWeight: isSelected ? FontWeight.w800 : FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Stack(
      children: [
        ListView(
          padding: EdgeInsets.fromLTRB(
            16,
            12,
            16,
            safeBottom + 116,
          ),
          children: [
        _FlavorTopBar(
          config: AppFlavorConfig.miprayConfig,
          p: p,
          brandIcon: Icons.mosque_rounded,
          onOpenSettings: onOpenSettings,
          trailingExtra: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const MiPrayKidsModePill(isKids: false),
              const SizedBox(width: 6),
              Material(
                color: const Color(0xFF0D9488).withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(12),
                child: InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () => _showCityPicker(context),
                  child: Padding(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.location_on_rounded,
                            size: 13, color: Color(0xFF0D9488)),
                        const SizedBox(width: 3),
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 74),
                          child: Text(
                            city.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontFamily: 'cairo',
                              fontSize: 10.5,
                              fontWeight: FontWeight.w800,
                              color: p.textPrimary,
                            ),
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
        const SizedBox(height: 14),

        // Live Prayer Countdown + 5-Waktu Hero Card
        _FlavorHeroBannerCard(
          gradient: AppFlavorConfig.miprayConfig.heroGradient,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Flexible(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.20),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        '🕌 ${isId ? 'Berikutnya' : 'Next'}: ${snap.nextSlot.label(isId: isId)}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontFamily: 'cairo',
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      '🧭 ${qiblaDeg.toStringAsFixed(0)}° • ${qiblaKm.toStringAsFixed(0)} km',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.end,
                      style: TextStyle(
                        fontFamily: 'cairo',
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: Colors.white.withValues(alpha: 0.90),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    PrayerScheduleSnapshot.formatHm(snap.nextSlotTime),
                    style: const TextStyle(
                      fontFamily: 'cairo',
                      fontSize: 32,
                      fontWeight: FontWeight.w900,
                      color: Colors.white,
                      height: 1.0,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Text(
                        isId
                            ? 'dalam ${snap.formatCountdown(isId: true)}'
                            : 'in ${snap.formatCountdown(isId: false)}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: 'cairo',
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: Colors.white.withValues(alpha: 0.92),
                        ),
                      ),
                    ),
                  ),
                  Material(
                    color: const Color(0xFFFDE68A).withValues(alpha: 0.22),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                      side: BorderSide(
                        color: const Color(0xFFFDE68A).withValues(alpha: 0.65),
                      ),
                    ),
                    child: InkWell(
                      key: const ValueKey('mipray_hero_adhan_clock_btn'),
                      borderRadius: BorderRadius.circular(14),
                      onTap: () {
                        HapticFeedback.lightImpact();
                        unawaited(
                          AdhanClockScreen.show(
                            context,
                            onOpenPrayerMode: onOpenPrayerMode,
                            onOpenImamSetup: onOpenImamSetup,
                          ),
                        );
                      },
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 7,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.access_time_filled_rounded,
                              size: 15,
                              color: Color(0xFFFEF3C7),
                            ),
                            const SizedBox(width: 5),
                            Text(
                              isId ? 'Jam Adzan' : 'Adhan Clock',
                              style: const TextStyle(
                                fontFamily: 'cairo',
                                fontSize: 11.5,
                                fontWeight: FontWeight.w900,
                                color: Color(0xFFFEF3C7),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              ValueListenableBuilder<Set<PrayerSlotKind>>(
                valueListenable: svc.completedTodayNotifier,
                builder: (_, doneSet, __) {
                  return Row(
                    children: slots.map((slot) {
                      final isNext = snap.nextSlot == slot;
                      final isDone = doneSet.contains(slot);
                      return Expanded(
                        child: GestureDetector(
                          onTap: () {
                            HapticFeedback.selectionClick();
                            unawaited(svc.toggleSlotCompleted(slot));
                          },
                          child: Container(
                            margin: const EdgeInsets.symmetric(horizontal: 2.5),
                            padding: const EdgeInsets.symmetric(vertical: 7),
                            decoration: BoxDecoration(
                              color: isNext
                                  ? Colors.white.withValues(alpha: 0.28)
                                  : Colors.black.withValues(alpha: 0.16),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: isNext
                                    ? Colors.white.withValues(alpha: 0.7)
                                    : Colors.white.withValues(alpha: 0.18),
                              ),
                            ),
                            child: Column(
                              children: [
                                Text(
                                  slot.label(isId: isId),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontFamily: 'cairo',
                                    fontSize: 10,
                                    fontWeight: FontWeight.w800,
                                    color: Colors.white,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  PrayerScheduleSnapshot.formatHm(
                                    snap.timeForSlot(slot),
                                  ),
                                  style: const TextStyle(
                                    fontFamily: 'cairo',
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w900,
                                    color: Colors.white,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Icon(
                                  isDone
                                      ? Icons.check_circle_rounded
                                      : Icons.radio_button_unchecked_rounded,
                                  size: 13,
                                  color: isDone
                                      ? const Color(0xFFA7F3D0)
                                      : Colors.white.withValues(alpha: 0.6),
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    }).toList(),
                  );
                },
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),

        // 0. Jam Adzan Pintar (Original Mi-Pray Astrolabe & Digital Desk Clock)
        _FlavorFeatureCard(
          p: p,
          icon: Icons.access_time_filled_rounded,
          gradient: const [Color(0xFF0F766E), Color(0xFFD97706)],
          title: isId
              ? 'Jam Adzan Pintar & Mode Meja'
              : 'Smart Adhan & Desk Clock',
          subtitle: isId
              ? 'Jam Astrolabe & Digital layar penuh, langit 5 waktu, suara Muadzin, jawab adzan & timer iqomah'
              : 'Fullscreen Astrolabe & Digital clock, dynamic prayer sky, Muadzin voice & iqamah timer',
          badge: isId ? 'Adzan Live' : 'Live Clock',
          onTap: () => unawaited(
            AdhanClockScreen.show(
              context,
              onOpenPrayerMode: onOpenPrayerMode,
              onOpenImamSetup: onOpenImamSetup,
            ),
          ),
        ),
        const SizedBox(height: 12),

        // 1. Prayer Mode / Mode Imam (Full-width featured card)
        _FlavorFeatureCard(
          p: p,
          icon: Icons.mosque_rounded,
          gradient: const [Color(0xFF10B981), Color(0xFF047857)],
          title: isId ? 'Prayer Mode & Mode Imam AI' : 'Prayer & Imam AI Mode',
          subtitle: isId
              ? 'Atur alur rakaat, surat pilihan, Qunut Subuh & pengingat ayat otomatis saat sholat'
              : 'Configure rakaat flow, chosen surahs, Qunut & live AI verse tracking during prayer',
          badge: isId ? 'Rakaat Flow' : 'Imam AI',
          onTap: onOpenImamSetup,
        ),
        const SizedBox(height: 12),

        // 2. Sajadah Smart & Panduan Sholat 5 Waktu (Side-by-side)
        GridView.count(
          crossAxisCount: 2,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          crossAxisSpacing: 12,
          mainAxisSpacing: 12,
          childAspectRatio: 0.98,
          children: [
            _FlavorFeatureCard(
              p: p,
              icon: Icons.explore_rounded,
              gradient: const [Color(0xFF0EA5E9), Color(0xFF1D4ED8)],
              title: 'Sajadah Smart',
              subtitle: isId
                  ? 'Kompas Kiblat akurat, penghitung sujud & tasbih digital'
                  : 'Precision Qibla compass, sujud counter & digital tasbih',
              badge: 'Kiblat + AI',
              onTap: () => unawaited(
                SajadahSmartScreen.show(
                  context,
                  onOpenImamMode: onOpenImamSetup,
                ),
              ),
            ),
            _FlavorFeatureCard(
              p: p,
              icon: Icons.menu_book_rounded,
              gradient: const [Color(0xFFF59E0B), Color(0xFFEA580C)],
              title: isId ? 'Panduan Sholat' : 'Salah Tutor',
              subtitle: isId
                  ? 'Gerakan sholat, bacaan Arab/Latin/Arti & audio lengkap'
                  : 'Step-by-step postures, recitations & audio guide',
              badge: isId ? '5 Waktu' : 'Guide',
              onTap: () => unawaited(SholatTutorScreen.show(context)),
            ),
          ],
        ),
        const SizedBox(height: 16),

        // 3. Voice Surah & Ayah Search (Baca Ayat -> langsung tampil di Mode Sholat)
        _FlavorFeatureCard(
          p: p,
          icon: Icons.mic_rounded,
          gradient: const [Color(0xFF059669), Color(0xFF0D9488)],
          title: isId
              ? 'Cari Surat & Ayat via Suara'
              : 'Voice Surah & Ayah Search',
          subtitle: isId
              ? 'Bacakan potongan ayat Al-Qur\'an, AI langsung menemukan surat & ayat untuk Mode Sholat'
              : 'Recite any verse snippet and AI immediately locates the surah & ayah for Prayer Mode',
          badge: isId ? 'Baca Ayat' : 'Voice AI',
          onTap: onOpenVoiceSearch,
        ),
        const SizedBox(height: 14),

        // Quick Actions Strip
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            _QuickPillButton(
              p: p,
              icon: Icons.mic_rounded,
              accent: const Color(0xFF0D9488),
              label: isId ? 'Cari Ayat via Suara' : 'Voice Search Ayah',
              onTap: onOpenVoiceSearch,
            ),
            _QuickPillButton(
              p: p,
              icon: Icons.play_circle_fill_rounded,
              accent: const Color(0xFF10B981),
              label: isId ? 'Mulai Prayer Mode Langsung' : 'Quick Prayer Mode',
              onTap: onOpenPrayerMode,
            ),
            _QuickPillButton(
              p: p,
              icon: Icons.auto_stories_rounded,
              accent: const Color(0xFFF59E0B),
              label: isId ? "Surat Pendek (Juz 'Amma)" : "Short Surahs (Juz 30)",
              onTap: onOpenJuzAmma,
            ),
          ],
        ),
      ],
        ),

        // Floating rounded-pill Bottom Navigation Bar (Mi-Qro style) with
        // protruding glowing center Sholat orb button
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              14,
              0,
              14,
              safeBottom > 0 ? safeBottom + 6 : 12,
            ),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 580),
                child: SizedBox(
                  height: 82,
                  child: Stack(
                    clipBehavior: Clip.none,
                    alignment: Alignment.bottomCenter,
                    children: [
                      Positioned(
                        left: 0,
                        right: 0,
                        bottom: 0,
                        child: Container(
                          height: 62,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            color: pillBg,
                            borderRadius: BorderRadius.circular(31),
                            border: Border.all(color: pillBorder, width: 1.0),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(
                                  alpha: p.isDark ? 0.45 : 0.10,
                                ),
                                blurRadius: 22,
                                offset: const Offset(0, 6),
                              ),
                            ],
                          ),
                          child: Row(
                            children: [
                              buildNavItem(
                                icon: Icons.fingerprint_rounded,
                                label: isId ? 'Dzikir' : 'Dhikr',
                                onTap: () => unawaited(
                                  SajadahSmartScreen.show(
                                    context,
                                    initialTab: 2,
                                    onOpenImamMode: onOpenImamSetup,
                                  ),
                                ),
                              ),
                              buildNavItem(
                                icon: Icons.explore_rounded,
                                label: 'Sajadah',
                                onTap: () => unawaited(
                                  SajadahSmartScreen.show(
                                    context,
                                    onOpenImamMode: onOpenImamSetup,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 74),
                              buildNavItem(
                                icon: Icons.menu_book_rounded,
                                label: isId ? 'Panduan' : 'Tutor',
                                onTap: () => unawaited(
                                  SholatTutorScreen.show(context),
                                ),
                              ),
                              buildNavItem(
                                icon: Icons.settings_rounded,
                                label: isId ? 'Setting' : 'Settings',
                                onTap: onOpenSettings,
                              ),
                            ],
                          ),
                        ),
                      ),
                      Positioned(
                        top: 0,
                        child: HomeShinyOrangeMicButton(
                          key: const ValueKey('mipray_center_sholat_button'),
                          isDark: p.isDark,
                          isRecording: false,
                          customIcon: const SujudIcon(
                            size: 32,
                            color: Colors.white,
                          ),
                          tooltip: isId
                              ? 'Mulai Prayer Mode Sholat (Tahan: Atur Rakaat)'
                              : 'Start Prayer Mode (Hold: Imam Setup)',
                          onTap: onOpenPrayerMode,
                          onLongPress: onOpenImamSetup,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

// =============================================================================
// 4. MI-STUDIO STANDALONE HOME
//    Video Murottal Studio 9:16 • Practice Studio (Pitch & Maqam DAW) • Tajwid • Recorder
// =============================================================================
class MiStudioFlavorHomeView extends StatelessWidget {
  final HomePalette p;
  final HighlightingController controller;
  final VoidCallback onOpenAiTajweed;
  final VoidCallback onOpenMushaf;
  final VoidCallback onOpenMurottal;
  final VoidCallback onOpenSettings;

  const MiStudioFlavorHomeView({
    super.key,
    required this.p,
    required this.controller,
    required this.onOpenAiTajweed,
    required this.onOpenMushaf,
    required this.onOpenMurottal,
    required this.onOpenSettings,
  });

  @override
  Widget build(BuildContext context) {
    final isId = AppState.instance.isIndonesian;
    final sr = ScreenRecordingService.instance;
    final bool isRec = sr.isRecordingNotifier.value;

    return ListView(
      padding: EdgeInsets.fromLTRB(
        16,
        12,
        16,
        MediaQuery.paddingOf(context).bottom + 28,
      ),
      children: [
        _FlavorTopBar(
          config: AppFlavorConfig.mistudioConfig,
          p: p,
          brandIcon: Icons.graphic_eq_rounded,
          onOpenSettings: onOpenSettings,
        ),
        const SizedBox(height: 14),

        // Hero Studio Banner
        _FlavorHeroBannerCard(
          gradient: AppFlavorConfig.mistudioConfig.heroGradient,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.22),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  isId
                      ? '🎬 Creator & Practice DAW Al-Qur\'an'
                      : '🎬 Quran Creator & Practice DAW',
                  style: const TextStyle(
                    fontFamily: 'cairo',
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    color: Colors.white,
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Text(
                isId
                    ? 'Produksi Video Murottal &\nLatih Irama Maqam'
                    : 'Create Murottal Videos &\nMaster Maqam Pitch',
                style: const TextStyle(
                  fontFamily: 'cairo',
                  fontSize: 21,
                  fontWeight: FontWeight.w900,
                  color: Colors.white,
                  height: 1.18,
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: Colors.white,
                        foregroundColor: const Color(0xFF4F46E5),
                        padding: const EdgeInsets.symmetric(vertical: 11),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      onPressed: () =>
                          unawaited(MurottalVideoStudioScreen.show(context)),
                      icon: const Icon(Icons.movie_creation_rounded, size: 18),
                      label: Text(
                        isId ? 'Video 9:16' : '9:16 Studio',
                        style: const TextStyle(
                          fontFamily: 'cairo',
                          fontWeight: FontWeight.w900,
                          fontSize: 13,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.white,
                        side: BorderSide(
                          color: Colors.white.withValues(alpha: 0.58),
                        ),
                        padding: const EdgeInsets.symmetric(vertical: 11),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      onPressed: () => PitchMaqamSheet.show(context),
                      icon: const Icon(Icons.tune_rounded, size: 18),
                      label: Text(
                        isId ? 'Practice DAW' : 'Pitch DAW',
                        style: const TextStyle(
                          fontFamily: 'cairo',
                          fontWeight: FontWeight.w800,
                          fontSize: 13,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),

        // 2x2 Studio Tools Grid
        GridView.count(
          crossAxisCount: 2,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          crossAxisSpacing: 12,
          mainAxisSpacing: 12,
          childAspectRatio: 1.02,
          children: [
            _FlavorFeatureCard(
              p: p,
              icon: Icons.video_camera_back_rounded,
              gradient: const [Color(0xFFEC4899), Color(0xFFF59E0B)],
              title: isId ? 'Video Studio' : 'Video Studio',
              subtitle: isId
                  ? 'Reels, Shorts & TikTok ayat 9:16 + audio Qari'
                  : 'Vertical 9:16 ayah videos with Qari sync',
              badge: '9:16 HD',
              onTap: () => unawaited(MurottalVideoStudioScreen.show(context)),
            ),
            _FlavorFeatureCard(
              p: p,
              icon: Icons.graphic_eq_rounded,
              gradient: const [Color(0xFF6366F1), Color(0xFF9333EA)],
              title: isId ? 'Practice Studio' : 'Practice Studio',
              subtitle: isId
                  ? 'Pitch monitor, 7 Maqam, Mad meter & synth'
                  : 'Live pitch monitor, 7 Maqams & Mad meter',
              badge: 'DAW',
              onTap: () => PitchMaqamSheet.show(context),
            ),
            _FlavorFeatureCard(
              p: p,
              icon: Icons.record_voice_over_rounded,
              gradient: const [Color(0xFF10B981), Color(0xFF0D9488)],
              title: isId ? 'Tajwid Academy' : 'Tajweed Academy',
              subtitle: isId
                  ? 'Makhraj interaktif, sifat huruf & hukum tajwid'
                  : 'Interactive Makhraj points & tajweed rules',
              badge: 'Makhraj',
              onTap: () => unawaited(
                TajweedAcademyScreen.show(
                  context,
                  controller: controller,
                  onOpenAiTajweedMode: onOpenAiTajweed,
                ),
              ),
            ),
            _FlavorFeatureCard(
              p: p,
              icon: Icons.repeat_rounded,
              gradient: const [Color(0xFF38BDF8), Color(0xFF2563EB)],
              title: isId ? 'Audio Loop' : 'Audio Loop',
              subtitle: isId
                  ? 'Murojaah & pengulangan audio per rentang ayat'
                  : 'Ayah-range audio looping for vocal drill',
              badge: 'Practice',
              onTap: () => unawaited(MurojaahAudioModeSheet.show(context)),
            ),
          ],
        ),
        const SizedBox(height: 16),

        // Quick Creator Actions
        Text(
          isId ? 'ALAT REKAM & REFERENSI' : 'RECORDING & REFERENCE',
          style: TextStyle(
            fontFamily: 'cairo',
            fontSize: 11,
            fontWeight: FontWeight.w800,
            letterSpacing: 0.8,
            color: p.textMuted,
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            _QuickPillButton(
              p: p,
              icon: isRec
                  ? Icons.stop_circle_rounded
                  : Icons.fiber_manual_record_rounded,
              accent: const Color(0xFFEF4444),
              label: isRec
                  ? (isId ? 'Hentikan Rekam Layar' : 'Stop Screen Rec')
                  : (isId ? 'Rekam Layar Tilawah' : 'Record Tilawah'),
              onTap: () {
                if (isRec) {
                  unawaited(sr.stopRecording());
                } else {
                  final app = AppState.instance;
                  unawaited(
                    sr.startRecording(
                      isMaglis: false,
                      surah: app.lastSurah,
                      surahName:
                          QuranMetadata.getSurahNameEnglish(app.lastSurah),
                      ayah: app.lastAyah,
                      isExternalMicActive: false,
                    ),
                  );
                }
              },
            ),
            _QuickPillButton(
              p: p,
              icon: Icons.auto_fix_high_rounded,
              accent: const Color(0xFFF59E0B),
              label: isId ? 'AI Tajwid Live' : 'AI Tajweed Live',
              onTap: onOpenAiTajweed,
            ),
            _QuickPillButton(
              p: p,
              icon: Icons.menu_book_rounded,
              accent: const Color(0xFF10B981),
              label: isId ? 'Buka Mushaf' : 'Open Mushaf',
              onTap: onOpenMushaf,
            ),
            _QuickPillButton(
              p: p,
              icon: Icons.headphones_rounded,
              accent: const Color(0xFF6366F1),
              label: isId ? 'Murottal Qari' : 'Qari Audio',
              onTap: onOpenMurottal,
            ),
            _QuickPillButton(
              p: p,
              icon: Icons.help_outline_rounded,
              accent: const Color(0xFF14B8A6),
              label: isId ? 'Panduan' : 'Guide',
              onTap: () => DialogService.showAppGuide(context),
            ),
          ],
        ),
      ],
    );
  }
}
