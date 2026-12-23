import 'dart:async';
import 'package:flutter/material.dart';

import '../../audio/mistake_audio_service.dart';
import '../../audio/murojaah_audio_mode_sheet.dart';
import '../../audio/pitch_maqam_sheet.dart';
import '../../core/app_flavor.dart';
import '../../core/app_state.dart';
import '../../core/highlighting_controller.dart';
import '../../core/mushaf_study_lens_service.dart';
import '../../core/quran_study_service.dart';
import '../../core/quran_translation_service.dart';
import '../../core/subscription_service.dart';
import '../../iqro/iqro_progress_service.dart';
import '../../iqro/iqro_repository.dart';
import '../live_sholat_view.dart';
import '../sholat_tutor_view.dart';
import '../tajweed_academy_screen.dart';
import '../widgets/dialogs/app_language_sheet.dart';
import '../widgets/dialogs/dialog_service.dart';
import '../widgets/dialogs/subscription_paywall_sheet.dart';
import '../widgets/dialogs/translation_language_sheet.dart';
import 'home_visuals.dart';

/// Tab 1: Belajar — Iqro' 1–6 quick selector + AI Tajwid/Hafalan/Maqam tools.
class HomeBelajarTab extends StatelessWidget {
  final HomePalette p;
  final HighlightingController controller;
  final void Function(int jilid) onOpenIqroJilid;
  final VoidCallback onOpenTajweedMode;
  final VoidCallback onOpenAutoTalqin;
  final VoidCallback onOpenSambungAyat;
  final VoidCallback onOpenJuzAmma;

  const HomeBelajarTab({
    super.key,
    required this.p,
    required this.controller,
    required this.onOpenIqroJilid,
    required this.onOpenTajweedMode,
    required this.onOpenAutoTalqin,
    required this.onOpenSambungAyat,
    required this.onOpenJuzAmma,
  });

  @override
  Widget build(BuildContext context) {
    final app = AppState.instance;
    final bool isId = app.isIndonesian;
    final bool isAr = app.isArabic;

    return ListenableBuilder(
      listenable: Listenable.merge([
        IqroProgressService.instance,
        app.iqroPositionNotifier,
        SubscriptionService.instance.isPremiumNotifier,
      ]),
      builder: (context, _) {
        final prog = IqroProgressService.instance;
        final isPro = SubscriptionService.instance.isPremium;

        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 124),
          physics: const BouncingScrollPhysics(),
          children: [
            Text(
              isAr ? 'مركز التعلّم' : (isId ? 'Pusat Belajar' : 'Learning Hub'),
              style: TextStyle(
                color: p.textPrimary,
                fontSize: 22,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              AppFlavorConfig.current.flavor == AppFlavor.miqro
                  ? (isId
                      ? 'Latihan membaca dari dasar Iqro 1–6 hingga Mushaf & Juz \'Amma'
                      : 'Learn from Iqro 1–6 fundamentals to Mushaf & Juz \'Amma')
                  : (isId
                      ? 'Latihan membaca dari dasar Iqro hingga Tahsin & Hafalan AI'
                      : 'From Iqro fundamentals to AI Tajweed & Memorization'),
              style: TextStyle(color: p.textSecondary, fontSize: 12.5),
            ),
            const SizedBox(height: 16),

            // Section 1: Iqro' 1-6 Grid
            HomeGlowCard(
              p: p,
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Home3DBookBadge(
                        labelTop: 'IQRO',
                        coverColors: [Color(0xFF22C55E), Color(0xFF065F46)],
                        glowColor: Color(0xFF4ADE80),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              isId ? 'Seri Iqro 1 – 6' : "Iqro' Series 1 – 6",
                              style: TextStyle(
                                color: p.textPrimary,
                                fontSize: 16.5,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              isId
                                  ? 'Posisi terakhir: Jilid ${app.iqroJilid} • Hal. ${app.iqroPage}'
                                  : 'Last position: Vol. ${app.iqroJilid} • Page ${app.iqroPage}',
                              style: TextStyle(
                                color: p.emeraldSoft,
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  GridView.builder(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    itemCount: IqroRepository.volumes.length,
                    gridDelegate:
                        const SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 2,
                      mainAxisSpacing: 10,
                      crossAxisSpacing: 10,
                      childAspectRatio: 2.05,
                    ),
                    itemBuilder: (context, index) {
                      final vol = IqroRepository.volumes[index];
                      final passed =
                          prog.passedCountFor(vol.jilid, vol.totalPages);
                      final pct =
                          (passed / vol.totalPages).clamp(0.0, 1.0);
                      final bool isCurrent = app.iqroJilid == vol.jilid;

                      return HomeTapScale(
                        onTap: () => onOpenIqroJilid(vol.jilid),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 11,
                            vertical: 9,
                          ),
                          decoration: BoxDecoration(
                            color: p.tileBg,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: isCurrent ? p.glowLime : p.cardBorder,
                              width: isCurrent ? 1.3 : 0.9,
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Row(
                                children: [
                                  Text(
                                    vol.title,
                                    style: TextStyle(
                                      color: p.textPrimary,
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                  const Spacer(),
                                  Text(
                                    '$passed/${vol.totalPages}',
                                    style: TextStyle(
                                      color: p.emeraldSoft,
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ],
                              ),
                              Text(
                                isId ? vol.subtitleId : vol.subtitleEn,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: p.textMuted,
                                  fontSize: 10.5,
                                ),
                              ),
                              ClipRRect(
                                borderRadius: BorderRadius.circular(4),
                                child: LinearProgressIndicator(
                                  value: pct,
                                  minHeight: 4,
                                  backgroundColor: p.isDark
                                      ? Colors.white.withValues(alpha: 0.10)
                                      : const Color(0xFF059669)
                                          .withValues(alpha: 0.12),
                                  valueColor: AlwaysStoppedAnimation<Color>(
                                    isCurrent ? p.glowLime : p.emeraldSoft,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ],
              ),
            ),

            const SizedBox(height: 14),
            Text(
              AppFlavorConfig.current.flavor == AppFlavor.miqro
                  ? (isId ? 'Alat Bantu Tilawah' : 'Recitation Tools')
                  : (isId ? 'Latihan AI & Tahsin' : 'AI Practice & Tahsin'),
              style: TextStyle(
                color: p.textPrimary,
                fontSize: 15.5,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 10),

            if (AppFlavorConfig.current.flavor != AppFlavor.miqro) ...[
              _LearnActionTile(
                p: p,
                icon: Icons.sensors_rounded,
                gradient: const [Color(0xFF059669), Color(0xFF0D9488)],
                title: isId
                    ? 'Mode Live Sholat (Sajadah Pintar)'
                    : 'Live Sholat Mode (Smart Prayer Mat)',
                subtitle: isId
                    ? 'Praktek sholat langsung layar gambar penuh + Mic + Proximity + Rapor'
                    : 'Hands-free full-screen posture guide with Mic, Proximity & Report',
                badge: 'LIVE',
                onTap: () => unawaited(LiveSholatScreen.show(context)),
              ),
              const SizedBox(height: 9),

              _LearnActionTile(
                p: p,
                icon: Icons.accessibility_new_rounded,
                gradient: const [Color(0xFF10B981), Color(0xFF047857)],
                title: isId
                    ? 'Panduan Sholat Otonom (Niat – Salam)'
                    : 'Autonomous Sholat Tutor (Niat – Salam)',
                subtitle: isId
                    ? 'Putar otomatis animasi gerakan sholat 5 waktu, suara Qori & Latin/Arti'
                    : 'Auto-play 5-daily prayer animations, Qori audio, Latin & meaning',
                badge: isId ? 'OTONOM' : 'AUTO',
                onTap: () => unawaited(SholatTutorScreen.show(context)),
              ),
              const SizedBox(height: 9),

              _LearnActionTile(
                p: p,
                icon: Icons.menu_book_rounded,
                gradient: const [Color(0xFF10B981), Color(0xFF047857)],
                title: isId
                    ? 'Akademi Tajwid Modern'
                    : 'Modern Tajweed Academy',
                subtitle: isId
                    ? 'Kurikulum 12 Bab, Lab Makhraj, Meter Harakat Live, Talaqqi A/B & Kuis'
                    : '12 Lessons, Makhraj Lab, Live Mad Meter, Talaqqi A/B & Ear Quiz',
                badge: 'BARU',
                onTap: () {
                  unawaited(TajweedAcademyScreen.show(
                    context,
                    controller: controller,
                    onOpenAiTajweedMode: onOpenTajweedMode,
                  ));
                },
              ),
              const SizedBox(height: 9),
              _LearnActionTile(
                p: p,
                icon: Icons.auto_awesome_rounded,
                gradient: const [Color(0xFF34D399), Color(0xFF059669)],
                title: isId ? 'Mode Tajwid AI' : 'AI Tajweed Checker',
                subtitle: isId
                    ? 'Deteksi hukum tajwid, mad & ghunnah secara real-time'
                    : 'Real-time tajweed, madd & ghunnah pronunciation check',
                badge: isPro ? null : 'PRO',
                onTap: onOpenTajweedMode,
              ),
              const SizedBox(height: 9),
              _LearnActionTile(
                p: p,
                icon: Icons.record_voice_over_rounded,
                gradient: const [Color(0xFF38BDF8), Color(0xFF0284C7)],
                title: 'Auto-Talqin',
                subtitle: isId
                    ? 'AI membacakan potongan ayat dulu, lalu Anda ikuti'
                    : 'AI recites verse chunks first, then you repeat',
                badge: isPro ? null : 'PRO',
                onTap: onOpenAutoTalqin,
              ),
              const SizedBox(height: 9),
              _LearnActionTile(
                p: p,
                icon: Icons.link_rounded,
                gradient: const [Color(0xFF818CF8), Color(0xFF4F46E5)],
                title: isId ? 'Sambung Ayat AI' : 'Continue Ayah AI',
                subtitle: isId
                    ? 'Latihan hafalan: berhenti membaca, AI lanjutkan ayat'
                    : 'Pause recitation and AI continues the next verse',
                badge: isPro ? null : 'PRO',
                onTap: onOpenSambungAyat,
              ),
              const SizedBox(height: 9),
            ],
            _LearnActionTile(
              p: p,
              icon: Icons.headphones_rounded,
              gradient: const [Color(0xFFF59E0B), Color(0xFFD97706)],
              title: AppFlavorConfig.current.flavor == AppFlavor.miqro
                  ? (isId ? 'Audio Murottal Hands-Free' : 'Hands-Free Murottal Audio')
                  : "Audio-Only Muroja'ah",
              subtitle: isId
                  ? 'Mode hands-free: dengar ayat → jeda baca → lanjut otomatis'
                  : 'Hands-free listen → recite pause → auto-advance',
              onTap: () => MurojaahAudioModeSheet.show(context),
            ),
            const SizedBox(height: 9),
            _LearnActionTile(
              p: p,
              icon: Icons.auto_stories_rounded,
              gradient: const [Color(0xFF0EA5E9), Color(0xFF10B981)],
              title: isId
                  ? 'Mushaf Belajar Al-Qosbah (Blok & Pen 3x)'
                  : 'Study Mushaf (Color Blocks & Pen 3x)',
              subtitle: isId
                  ? 'Blok warna, Tajwid langsung, transliterasi & QR halaman'
                  : 'Color blocks, Tajweed ink, Latin per-word & page QR',
              onTap: () {
                final lens = MushafStudyLensService.instance;
                unawaited(lens.setShowColorBlocks(true));
                unawaited(lens.setShowTajwidColors(true));
                unawaited(lens.setPenModeEnabled(true));
                AppState.instance.setMushafMode(true);
                onOpenTajweedMode();
              },
            ),
            if (AppFlavorConfig.current.flavor != AppFlavor.miqro) ...[
              const SizedBox(height: 9),
              _LearnActionTile(
                p: p,
                icon: Icons.graphic_eq_rounded,
                gradient: const [Color(0xFFEC4899), Color(0xFFBE185D)],
                title: isId
                    ? 'Practice Studio (PitchLab Pro)'
                    : 'Practice Studio (PitchLab Pro)',
                subtitle: isId
                    ? 'DAW Pitch Live, Skor /10, Metronome, Tuner ¼ Nada & 32 Klip Maqam-478'
                    : 'Dark DAW Pitch Tracker, /10 Score, Metronome, Tuner & Maqam-478 Clips',
                onTap: () => PitchMaqamSheet.show(context),
              ),
              const SizedBox(height: 9),
              _LearnActionTile(
                p: p,
                icon: Icons.library_music_rounded,
                gradient: const [Color(0xFF6366F1), Color(0xFF4338CA)],
                title: isId
                    ? 'Perpustakaan 8 Maqam & Tuner ¼ Nada'
                    : '8-Maqam Library & Microtonal Tuner',
                subtitle: isId
                    ? 'Kartu not interaktif, contoh Qari + Loop A–B & Drill Bidik Nada'
                    : 'Tappable scale notes, Qari A–B clips & live ±cents pitch drill',
                onTap: () => PitchMaqamSheet.show(context),
              ),
            ],
            const SizedBox(height: 9),
            _LearnActionTile(
              p: p,
              icon: Icons.menu_book_rounded,
              gradient: const [Color(0xFF10B981), Color(0xFF047857)],
              title: isId ? "Juz 'Amma (Juz 30)" : "Juz 'Amma (Juz 30)",
              subtitle: isId
                  ? "Mulai langsung dari An-Naba' sampai An-Nas"
                  : "Jump directly to Surah An-Naba' (78:1)",
              onTap: onOpenJuzAmma,
            ),
            const SizedBox(height: 9),
            _LearnActionTile(
              p: p,
              icon: Icons.help_outline_rounded,
              gradient: const [Color(0xFF64748B), Color(0xFF334155)],
              title: isId ? 'Panduan Penggunaan' : 'App Guide',
              subtitle: isId
                  ? 'Cara pakai Mushaf AI, Murottal, Iqro, Majelis & TV Mode'
                  : 'How to use AI Mushaf, Murottal, Iqro, Majlis & TV Mode',
              onTap: () => DialogService.showAppGuide(context),
            ),
          ],
        );
      },
    );
  }
}

class _LearnActionTile extends StatelessWidget {
  final HomePalette p;
  final IconData icon;
  final List<Color> gradient;
  final String title;
  final String subtitle;
  final String? badge;
  final VoidCallback onTap;

  const _LearnActionTile({
    required this.p,
    required this.icon,
    required this.gradient,
    required this.title,
    required this.subtitle,
    this.badge,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return HomeTapScale(
      onTap: onTap,
      child: HomeGlowCard(
        p: p,
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
        radius: 18,
        child: Row(
          children: [
            Home3DIconBadge(
              icon: icon,
              gradientColors: gradient,
              size: 42,
              iconSize: 22,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: p.textPrimary,
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      if (badge != null) ...[
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 1.5,
                          ),
                          decoration: BoxDecoration(
                            color: p.gold.withValues(alpha: 0.20),
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(
                              color: p.gold.withValues(alpha: 0.65),
                              width: 0.8,
                            ),
                          ),
                          child: Text(
                            badge!,
                            style: TextStyle(
                              color: p.gold,
                              fontSize: 9.5,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: p.textMuted,
                      fontSize: 11.5,
                      height: 1.25,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            HomeArrowCircle(p: p, size: 30),
          ],
        ),
      ),
    );
  }
}

/// Tab 2: Progress — Live statistics from AppState, IqroProgressService & MistakeAudioService.
class HomeProgressTab extends StatelessWidget {
  final HomePalette p;
  final HighlightingController controller;
  final String Function(int surah, bool isArabic) getSurahName;
  final VoidCallback onResumeReading;
  final void Function(int jilid) onOpenIqroJilid;
  final void Function(int surah, int ayah, {int? page})? onJumpToVerse;

  const HomeProgressTab({
    super.key,
    required this.p,
    required this.controller,
    required this.getSurahName,
    required this.onResumeReading,
    required this.onOpenIqroJilid,
    this.onJumpToVerse,
  });

  @override
  Widget build(BuildContext context) {
    final app = AppState.instance;
    final study = QuranStudyService.instance;
    final bool isId = app.isIndonesian;
    final bool isAr = app.isArabic;

    return ListenableBuilder(
      listenable: Listenable.merge([
        app,
        app.lastPositionNotifier,
        app.currentMushafPage,
        study,
        study.bookmarksRevision,
        study.khatamRevision,
        study.mistakesRevision,
        IqroProgressService.instance,
        MistakeAudioService.instance.clipCountNotifier,
        MistakeAudioService.instance.revision,
      ]),
      builder: (context, _) {
        final surahName = getSurahName(app.lastSurah, isAr);
        final int page = app.currentMushafPage.value.clamp(1, 604);
        final int readCount = study.readPagesCount;
        final double quranProgress = study.khatamRatio;
        final int streakDays = study.currentStreakDays();
        final int todayCount = study.todayPagesCount;
        final int targetDaily = study.dailyTargetPages;
        final pin = study.primaryPin;
        final prog = IqroProgressService.instance;
        int totalIqroPages = 0;
        int totalIqroPassed = 0;
        for (final vol in IqroRepository.volumes) {
          totalIqroPages += vol.totalPages;
          totalIqroPassed += prog.passedCountFor(vol.jilid, vol.totalPages);
        }
        final double iqroRatio =
            totalIqroPages > 0 ? totalIqroPassed / totalIqroPages : 0.0;
        final weakLetters = prog.topWeakLetters(limit: 8);
        final mistakeClips = MistakeAudioService.instance.clips;

        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 124),
          physics: const BouncingScrollPhysics(),
          children: [
            Text(
              isAr ? 'تقدّمي' : (isId ? 'Progres Tilawah' : 'Reading Progress'),
              style: TextStyle(
                color: p.textPrimary,
                fontSize: 22,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              isId
                  ? 'Pantau capaian Al-Quran, kelulusan Iqro, & evaluasi bacaan Anda'
                  : 'Track your Quran position, Iqro mastery & recitation feedback',
              style: TextStyle(color: p.textSecondary, fontSize: 12.5),
            ),
            const SizedBox(height: 16),

            // 1. Quran Last Position Card
            HomeTapScale(
              onTap: onResumeReading,
              child: HomeGlowCard(
                p: p,
                highlightBorder: true,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const QuranRehalEmblem(size: 46),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                isId
                                    ? 'Posisi Terakhir Al-Quran'
                                    : 'Last Quran Position',
                                style: TextStyle(
                                  color: p.textMuted,
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                '$surahName • ${isId ? "Ayat" : "Ayah"} ${app.lastAyah}',
                                style: TextStyle(
                                  color: p.textPrimary,
                                  fontSize: 16,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: p.emerald,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Text(
                            isId ? 'Lanjut' : 'Resume',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Text(
                            isId
                                ? 'Khatam: $readCount / 604 Hal. • Hari ini: $todayCount/$targetDaily'
                                : 'Khatam: $readCount / 604 Pages • Today: $todayCount/$targetDaily',
                            style: TextStyle(
                              color: p.textSecondary,
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        Text(
                          '${(quranProgress * 100).toStringAsFixed(1)}%',
                          style: TextStyle(
                            color: p.glowLime,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: LinearProgressIndicator(
                        value: quranProgress,
                        minHeight: 7,
                        backgroundColor: p.isDark
                            ? Colors.white.withValues(alpha: 0.10)
                            : const Color(0xFF059669).withValues(alpha: 0.12),
                        valueColor: AlwaysStoppedAnimation<Color>(p.glowLime),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Text(
                          isId
                              ? 'Streak: $streakDays hari • Batas Baca: ${pin != null ? "Hal. ${pin.page}" : "Hal. $page"}'
                              : 'Streak: ${streakDays}d • Pin: ${pin != null ? "P. ${pin.page}" : "P. $page"}',
                          style: TextStyle(
                            color: p.textMuted,
                            fontSize: 11,
                          ),
                        ),
                        const Spacer(),
                        GestureDetector(
                          onTap: () => DialogService.showKhatamProgress(
                            context,
                            onOpenJuz: (s, a, pNum) =>
                                onJumpToVerse?.call(s, a, page: pNum),
                          ),
                          child: Text(
                            isId ? 'Detail 30 Juz →' : '30 Juz Detail →',
                            style: TextStyle(
                              color: p.emeraldSoft,
                              fontSize: 11.5,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),

            const SizedBox(height: 14),

            // 2. Iqro Mastery Progress Card
            HomeGlowCard(
              p: p,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Home3DIconBadge(
                        icon: Icons.school_rounded,
                        gradientColors: const [
                          Color(0xFF34D399),
                          Color(0xFF047857),
                        ],
                        size: 38,
                        iconSize: 20,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              isId ? 'Kelulusan Iqro 1 – 6' : "Iqro' 1 – 6 Mastery",
                              style: TextStyle(
                                color: p.textPrimary,
                                fontSize: 15,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            Text(
                              isId
                                  ? '$totalIqroPassed dari $totalIqroPages halaman lulus (≥80%)'
                                  : '$totalIqroPassed of $totalIqroPages pages passed (≥80%)',
                              style: TextStyle(
                                color: p.textMuted,
                                fontSize: 11.5,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Text(
                        '${(iqroRatio * 100).round()}%',
                        style: TextStyle(
                          color: p.emeraldSoft,
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  for (final vol in IqroRepository.volumes) ...[
                    _IqroVolumeBarRow(
                      p: p,
                      label: vol.title,
                      passed: prog.passedCountFor(vol.jilid, vol.totalPages),
                      total: vol.totalPages,
                      onTap: () => onOpenIqroJilid(vol.jilid),
                    ),
                    if (vol.jilid < 6) const SizedBox(height: 8),
                  ],
                ],
              ),
            ),

            const SizedBox(height: 14),

            // 3. Weak Hijaiyah Letters Card (Real Data from IqroProgressService)
            HomeGlowCard(
              p: p,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(Icons.track_changes_rounded,
                          color: p.gold, size: 20),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          isId
                              ? 'Huruf Hijaiyah Perlu Dilatih'
                              : 'Hijaiyah Letters to Practice',
                          style: TextStyle(
                            color: p.textPrimary,
                            fontSize: 14.5,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      if (weakLetters.isNotEmpty)
                        GestureDetector(
                          onTap: () => prog.clearWeakLetters(),
                          child: Text(
                            isId ? 'Reset' : 'Clear',
                            style: TextStyle(
                              color: p.textMuted,
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  if (weakLetters.isEmpty)
                    Text(
                      isId
                          ? 'Belum ada catatan kesalahan huruf. Mulai latihan Iqro dengan mikrofon untuk melihat analisis huruf.'
                          : 'No letter mistake history yet. Practice Iqro with the mic to see letter analytics.',
                      style: TextStyle(
                        color: p.textMuted,
                        fontSize: 12,
                        height: 1.35,
                      ),
                    )
                  else
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: weakLetters.map((item) {
                        return Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 7,
                          ),
                          decoration: BoxDecoration(
                            color: p.tileBg,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: p.gold.withValues(alpha: 0.45),
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                item.letter,
                                style: TextStyle(
                                  color: p.textPrimary,
                                  fontSize: 18,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(width: 6),
                              Text(
                                '${item.mistakes}×',
                                style: TextStyle(
                                  color: p.gold,
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ],
                          ),
                        );
                      }).toList(),
                    ),
                ],
              ),
            ),

            const SizedBox(height: 14),

            // 4. Mistake Audio Comparison Clips (Real Data from MistakeAudioService)
            HomeGlowCard(
              p: p,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(Icons.compare_arrows_rounded,
                          color: p.emeraldSoft, size: 20),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          isId
                              ? 'Evaluasi Kesalahan Bacaan (${mistakeClips.length})'
                              : 'Recitation Mistake Clips (${mistakeClips.length})',
                          style: TextStyle(
                            color: p.textPrimary,
                            fontSize: 14.5,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  if (mistakeClips.isEmpty)
                    Text(
                      isId
                          ? 'Saat AI mendeteksi salah baca, potongan suara Anda otomatis direkam di sini agar bisa dibandingkan dengan Qari.'
                          : 'When AI detects a mispronounced word, your clip appears here to compare with the Qari.',
                      style: TextStyle(
                        color: p.textMuted,
                        fontSize: 12,
                        height: 1.35,
                      ),
                    )
                  else
                    Column(
                      children: mistakeClips.take(5).map((clip) {
                        final sName = getSurahName(clip.surah, isAr);
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: HomeTapScale(
                            onTap: () => DialogService.showMistakeCompare(
                              context,
                              clip: clip,
                            ),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 9,
                              ),
                              decoration: BoxDecoration(
                                color: p.tileBg,
                                borderRadius: BorderRadius.circular(13),
                                border: Border.all(color: p.cardBorder),
                              ),
                              child: Row(
                                children: [
                                  Icon(
                                    Icons.play_circle_fill_rounded,
                                    color: p.emeraldSoft,
                                    size: 24,
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          clip.wordText,
                                          style: TextStyle(
                                            color: p.textPrimary,
                                            fontSize: 15,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                        Text(
                                          '$sName : ${clip.ayah}',
                                          style: TextStyle(
                                            color: p.textMuted,
                                            fontSize: 11,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  Text(
                                    isId ? 'Bandingkan' : 'Compare',
                                    style: TextStyle(
                                      color: p.emeraldSoft,
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                ],
              ),
            ),

            const SizedBox(height: 14),

            // 5. Evaluation History & Cross-Device Sync Row
            Row(
              children: [
                Expanded(
                  child: HomeTapScale(
                    onTap: () => DialogService.showEvaluationHistory(
                      context,
                      onSelectVerse: (s, a) => onJumpToVerse?.call(s, a),
                    ),
                    child: HomeGlowCard(
                      p: p,
                      padding: const EdgeInsets.all(13),
                      radius: 18,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Home3DIconBadge(
                            icon: Icons.fact_check_rounded,
                            gradientColors: const [
                              Color(0xFFF59E0B),
                              Color(0xFFD97706),
                            ],
                            size: 36,
                            iconSize: 20,
                          ),
                          const SizedBox(height: 10),
                          Text(
                            isId ? 'Riwayat Evaluasi' : 'Mistake History',
                            style: TextStyle(
                              color: p.textPrimary,
                              fontSize: 13.5,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            isId
                                ? '${study.unresolvedMistakes.length} catatan & laporan Majlis'
                                : '${study.unresolvedMistakes.length} items & Majlis log',
                            style: TextStyle(
                              color: p.textMuted,
                              fontSize: 11,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: HomeTapScale(
                    onTap: () => DialogService.showStudySync(context),
                    child: HomeGlowCard(
                      p: p,
                      padding: const EdgeInsets.all(13),
                      radius: 18,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Home3DIconBadge(
                            icon: Icons.sync_rounded,
                            gradientColors: const [
                              Color(0xFF34D399),
                              Color(0xFF059669),
                            ],
                            size: 36,
                            iconSize: 20,
                          ),
                          const SizedBox(height: 10),
                          Text(
                            isId ? 'Sinkronisasi QR' : 'Sync Study Data',
                            style: TextStyle(
                              color: p.textPrimary,
                              fontSize: 13.5,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            isId ? 'HP ↔ TV ↔ Web' : 'Cross-device backup',
                            style: TextStyle(
                              color: p.textMuted,
                              fontSize: 11,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),

            const SizedBox(height: 10),

            // 6. Offline Audio & Screen Recordings Quick Row
            Row(
              children: [
                Expanded(
                  child: HomeTapScale(
                    onTap: () => DialogService.showAudioDownload(context),
                    child: HomeGlowCard(
                      p: p,
                      padding: const EdgeInsets.all(13),
                      radius: 18,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Home3DIconBadge(
                            icon: Icons.download_for_offline_rounded,
                            gradientColors: const [
                              Color(0xFF38BDF8),
                              Color(0xFF0369A1),
                            ],
                            size: 36,
                            iconSize: 20,
                          ),
                          const SizedBox(height: 10),
                          Text(
                            isId ? 'Audio Offline' : 'Offline Audio',
                            style: TextStyle(
                              color: p.textPrimary,
                              fontSize: 13.5,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            isId ? 'Unduh Murottal' : 'Download Qari',
                            style: TextStyle(
                              color: p.textMuted,
                              fontSize: 11,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: HomeTapScale(
                    onTap: () => DialogService.showScreenRecordings(context),
                    child: HomeGlowCard(
                      p: p,
                      padding: const EdgeInsets.all(13),
                      radius: 18,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Home3DIconBadge(
                            icon: Icons.video_library_rounded,
                            gradientColors: const [
                              Color(0xFFF43F5E),
                              Color(0xFFBE123C),
                            ],
                            size: 36,
                            iconSize: 20,
                          ),
                          const SizedBox(height: 10),
                          Text(
                            isId ? 'Rekaman Saya' : 'My Recordings',
                            style: TextStyle(
                              color: p.textPrimary,
                              fontSize: 13.5,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            isId ? 'Putar & bagikan' : 'Play & share',
                            style: TextStyle(
                              color: p.textMuted,
                              fontSize: 11,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        );
      },
    );
  }
}

class _IqroVolumeBarRow extends StatelessWidget {
  final HomePalette p;
  final String label;
  final int passed;
  final int total;
  final VoidCallback onTap;

  const _IqroVolumeBarRow({
    required this.p,
    required this.label,
    required this.passed,
    required this.total,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final double ratio = total > 0 ? (passed / total).clamp(0.0, 1.0) : 0.0;
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Row(
        children: [
          SizedBox(
            width: 56,
            child: Text(
              label,
              style: TextStyle(
                color: p.textSecondary,
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(5),
              child: LinearProgressIndicator(
                value: ratio,
                minHeight: 6,
                backgroundColor: p.isDark
                    ? Colors.white.withValues(alpha: 0.09)
                    : const Color(0xFF059669).withValues(alpha: 0.12),
                valueColor: AlwaysStoppedAnimation<Color>(p.emeraldSoft),
              ),
            ),
          ),
          const SizedBox(width: 10),
          SizedBox(
            width: 44,
            child: Text(
              '$passed/$total',
              textAlign: TextAlign.end,
              style: TextStyle(
                color: p.textMuted,
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Tab 3: Profil — Majelis profile name, Pro status, donation & quick preferences.
class HomeProfilTab extends StatelessWidget {
  final HomePalette p;
  final HighlightingController controller;
  final VoidCallback onEditProfileName;

  const HomeProfilTab({
    super.key,
    required this.p,
    required this.controller,
    required this.onEditProfileName,
  });

  @override
  Widget build(BuildContext context) {
    final app = AppState.instance;
    final bool isId = app.isIndonesian;

    return ListenableBuilder(
      listenable: Listenable.merge([
        app,
        app.startAtHomeNotifier,
        SubscriptionService.instance.isPremiumNotifier,
        QuranTranslationService.instance.currentEditionNotifier,
      ]),
      builder: (context, _) {
        final isPro = SubscriptionService.instance.isPremium;
        final resolvedName = app.profileDisplayName.isNotEmpty
            ? app.profileDisplayName
            : app.maglisUserName;
        final displayName = resolvedName.isNotEmpty
            ? resolvedName
            : (isId ? 'Sahabat Al-Quran' : 'Quran Companion');
        final ed = QuranTranslationService.instance.currentEdition;

        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 124),
          physics: const BouncingScrollPhysics(),
          children: [
            // Profile Header Card
            HomeGlowCard(
              p: p,
              highlightBorder: true,
              child: Row(
                children: [
                  Container(
                    width: 58,
                    height: 58,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: const LinearGradient(
                        colors: [Color(0xFF34D399), Color(0xFF047857)],
                      ),
                      border: Border.all(
                        color: p.glowLime.withValues(alpha: 0.8),
                        width: 2,
                      ),
                    ),
                    child: Center(
                      child: resolvedName.isNotEmpty
                          ? Text(
                              resolvedName
                                  .substring(
                                      0,
                                      resolvedName.length >= 2
                                          ? 2
                                          : resolvedName.length)
                                  .toUpperCase(),
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 20,
                                fontWeight: FontWeight.w900,
                              ),
                            )
                          : const Icon(
                              Icons.person_rounded,
                              color: Colors.white,
                              size: 30,
                            ),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                displayName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: p.textPrimary,
                                  fontSize: 17.5,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                            if (isPro) ...[
                              const SizedBox(width: 6),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 7,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: p.gold.withValues(alpha: 0.22),
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(color: p.gold),
                                ),
                                child: Text(
                                  'PRO',
                                  style: TextStyle(
                                    color: p.gold,
                                    fontSize: 10,
                                    fontWeight: FontWeight.w900,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                        const SizedBox(height: 3),
                        Text(
                          isId
                              ? 'Nama tampil di Majelis Ngaji Bersama'
                              : 'Displayed in Majlis group sessions',
                          style: TextStyle(color: p.textMuted, fontSize: 11.5),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: onEditProfileName,
                    icon: Icon(Icons.edit_rounded,
                        color: p.emeraldSoft, size: 20),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 12),

            // Subscription Pro Banner
            HomeTapScale(
              onTap: () => SubscriptionPaywallSheet.show(context),
              child: Container(
                padding: const EdgeInsets.all(15),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(20),
                  gradient: LinearGradient(
                    colors: isPro
                        ? const [Color(0xFF065F46), Color(0xFF047857)]
                        : const [Color(0xFFB45309), Color(0xFF78350F)],
                  ),
                  border: Border.all(
                    color: p.gold.withValues(alpha: 0.65),
                    width: 1.1,
                  ),
                ),
                child: Row(
                  children: [
                    Icon(
                      isPro
                          ? Icons.verified_rounded
                          : Icons.workspace_premium_rounded,
                      color: const Color(0xFFFEF08A),
                      size: 30,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            isPro
                                ? (isId
                                    ? 'Status Premium Aktif'
                                    : 'Premium Active')
                                : (isId
                                    ? 'Upgrade ke Ngabar Pro'
                                    : 'Upgrade to Ngabar Pro'),
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 15,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            isPro
                                ? (isId
                                    ? 'Seluruh fitur AI Tajwid, Auto-Talqin & Rekam aktif'
                                    : 'All AI Tajweed, Auto-Talqin & Recording unlocked')
                                : (isId
                                    ? 'Buka Tajwid AI, Auto-Talqin, Sambung Ayat & Rekam Layar'
                                    : 'Unlock AI Tajweed, Auto-Talqin, Sambung Ayat & Recording'),
                            style: TextStyle(
                              color: Colors.white.withValues(alpha: 0.88),
                              fontSize: 11.5,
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
            ),

            const SizedBox(height: 14),

            // Quick Preferences Card
            HomeGlowCard(
              p: p,
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Column(
                children: [
                  _ProfilSwitchRow(
                    p: p,
                    icon: Icons.home_rounded,
                    title: isId ? 'Mulai dari Beranda' : 'Start at Home',
                    subtitle: isId
                        ? 'Tampilkan Beranda setiap membuka aplikasi'
                        : 'Show Home dashboard on app launch',
                    value: app.startAtHome,
                    onChanged: (v) => app.setStartAtHome(v),
                  ),
                  _profilDivider(),
                  _ProfilActionRow(
                    p: p,
                    icon: Icons.dark_mode_rounded,
                    title: isId ? 'Tema Tampilan' : 'Appearance Theme',
                    trailingText: app.isDarkMode
                        ? (isId ? 'Gelap' : 'Dark')
                        : (isId ? 'Terang' : 'Light'),
                    onTap: () => app.setTheme(
                      app.isDarkMode ? AppTheme.white : AppTheme.black,
                    ),
                  ),
                  _profilDivider(),
                  _ProfilActionRow(
                    p: p,
                    icon: Icons.language_rounded,
                    title: isId ? 'Bahasa Aplikasi' : 'App Language',
                    trailingText: app.lang.name.toUpperCase(),
                    onTap: () => AppLanguageSheet.show(context),
                  ),
                  _profilDivider(),
                  _ProfilActionRow(
                    p: p,
                    icon: Icons.translate_rounded,
                    title: isId ? 'Terjemahan & Tafsir' : 'Translation & Tafsir',
                    trailingText: '${ed.flag} ${ed.languageCode.toUpperCase()}',
                    onTap: () => TranslationLanguageSheet.show(context),
                  ),
                  _profilDivider(),
                  _ProfilActionRow(
                    p: p,
                    icon: Icons.tune_rounded,
                    title: isId ? 'Pengaturan Lengkap' : 'All Settings',
                    trailingText: '',
                    onTap: () => DialogService.showSettings(
                      context,
                      controller: controller,
                    ),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _profilDivider() {
    return Divider(
      height: 1,
      indent: 52,
      endIndent: 16,
      color: p.cardBorder.withValues(alpha: 0.45),
    );
  }
}

class _ProfilSwitchRow extends StatelessWidget {
  final HomePalette p;
  final IconData icon;
  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  const _ProfilSwitchRow({
    required this.p,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Row(
        children: [
          Icon(icon, color: p.emeraldSoft, size: 22),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    color: p.textPrimary,
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  subtitle,
                  style: TextStyle(color: p.textMuted, fontSize: 11.5),
                ),
              ],
            ),
          ),
          Switch.adaptive(
            value: value,
            activeTrackColor: p.emerald,
            onChanged: onChanged,
          ),
        ],
      ),
    );
  }
}

class _ProfilActionRow extends StatelessWidget {
  final HomePalette p;
  final IconData icon;
  final String title;
  final String trailingText;
  final VoidCallback onTap;

  const _ProfilActionRow({
    required this.p,
    required this.icon,
    required this.title,
    required this.trailingText,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
        child: Row(
          children: [
            Icon(icon, color: p.emeraldSoft, size: 22),
            const SizedBox(width: 14),
            Expanded(
              child: Text(
                title,
                style: TextStyle(
                  color: p.textPrimary,
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            if (trailingText.isNotEmpty) ...[
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                decoration: BoxDecoration(
                  color: p.emerald.withValues(alpha: p.isDark ? 0.22 : 0.12),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  trailingText,
                  style: TextStyle(
                    color: p.emeraldSoft,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(width: 6),
            ],
            Icon(Icons.chevron_right_rounded, color: p.textMuted, size: 20),
          ],
        ),
      ),
    );
  }
}
