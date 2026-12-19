import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/app_state.dart';
import '../../core/hafiz_program_service.dart';
import '../../core/hafiz_reminder_service.dart';
import '../../core/hafiz_srs_service.dart';
import '../../core/highlighting_controller.dart';
import '../hafiz_studio_screen.dart';
import '../home/home_visuals.dart';

/// Home Dashboard card for **Program Hafiz Adaptif** ("Misi Harian Hafiz").
///
/// Renders either:
/// - A compact invitation card if the user has not enrolled yet, OR
/// - The structured daily mission card with:
///   - Live due-reminder nudge banner (with `Mulai` & `Tunda 30m`)
///   - Persona + Goal Track + Khatam ETA + Reminder Bell status pill
///   - Today's ayah target + Rescue Mode pill + Streak & Mutqin metrics
///   - 3-step mandatory daily checklist (Talqin -> Tikrar & Rabt -> Tasmi' AI)
///   - Smart 1-tap guided CTA that launches the next incomplete step
class HomeHafizMissionCard extends StatelessWidget {
  final HomePalette p;
  final HighlightingController controller;
  final VoidCallback onOpenProgramSetup;
  final Future<void> Function({
    int initialTabIndex,
    (int surah, int start, int end)? tikrarBlock,
  }) onOpenHafizStudio;
  final Future<void> Function(int surah, int startAyah, int endAyah)
      onStartTalqinAudio;
  final Future<void> Function(int surah, int ayah) onOpenBlurAtAyah;
  final VoidCallback onOpenReminderSheet;
  final VoidCallback onOpenPrayerMode;

  const HomeHafizMissionCard({
    super.key,
    required this.p,
    required this.controller,
    required this.onOpenProgramSetup,
    required this.onOpenHafizStudio,
    required this.onStartTalqinAudio,
    required this.onOpenBlurAtAyah,
    required this.onOpenReminderSheet,
    required this.onOpenPrayerMode,
  });

  String _surahLatin(int surah) {
    final meta = controller.repository.surahMetadata;
    if (surah >= 1 && surah <= meta.length) {
      return meta[surah - 1].surahNameEn;
    }
    return QuranMetadata.getSurahNameEnglish(surah);
  }

  IconData _personaIcon(HafizPersona persona) => switch (persona) {
        HafizPersona.santri => Icons.auto_stories_rounded,
        HafizPersona.siswa => Icons.school_rounded,
        HafizPersona.pekerja => Icons.work_rounded,
        HafizPersona.petani => Icons.agriculture_rounded,
      };

  String _rescueLabel(HafizRescueMode mode, bool isId) => switch (mode) {
        HafizRescueMode.onTrack => '',
        HafizRescueMode.qadhaRingan => isId ? 'Qadha Ringan' : 'Light Catch-Up',
        HafizRescueMode.freezeSabaq => isId ? 'Rem Sabaq' : 'Review First',
        HafizRescueMode.downshiftClinic =>
          isId ? 'Porsi Ringan (-35%)' : 'Lighter Pace',
        HafizRescueMode.survivalMode =>
          isId ? 'Mode Sibuk 3 Mnt' : '3-Min Survival',
      };

  @override
  Widget build(BuildContext context) {
    final app = AppState.instance;
    final isId = app.isIndonesian;
    final prog = HafizProgramService.instance;
    final srs = HafizSrsService.instance;
    final rem = HafizReminderService.instance;

    if (!prog.isEnrolled) {
      return _buildUnenrolledCard(isId: isId);
    }

    final est = prog.currentEstimate;
    final mission = prog.todayMission;
    final surahName = _surahLatin(mission.surah);
    final surahAr = QuranMetadata.getSurahNameArabic(mission.surah);
    final personaAccent = Color(prog.persona.accentHex);
    final dueSlot = rem.dueSlotNotifier.value;
    final nextSlot = rem.nextUpcomingSlot;
    final int doneSteps = (mission.talqinDone ? 1 : 0) +
        (mission.tikrarDone ? 1 : 0) +
        (mission.tasmiDone ? 1 : 0);
    final int progressPct = (est.progressRatio * 100).round().clamp(0, 100);

    Future<void> runNextStep() async {
      HapticFeedback.mediumImpact();
      rem.dismissDueBanner();
      if (!mission.talqinDone) {
        await onStartTalqinAudio(
          mission.surah,
          mission.startAyah,
          mission.endAyah,
        );
      } else if (!mission.tikrarDone) {
        await onOpenHafizStudio(
          initialTabIndex: HafizStudioScreen.tabPractice,
          tikrarBlock: (mission.surah, mission.startAyah, mission.endAyah),
        );
      } else if (!mission.tasmiDone) {
        await onOpenBlurAtAyah(mission.surah, mission.startAyah);
      } else {
        onOpenPrayerMode();
      }
    }

    final String primaryCtaLabel = !mission.talqinDone
        ? (isId ? 'Mulai Langkah 1: Talqin Qori' : 'Start Step 1: Talqin Qori')
        : (!mission.tikrarDone
            ? (isId
                ? 'Lanjut Langkah 2: Tikrar & Rabt'
                : 'Step 2: Tikrar & Rabt')
            : (!mission.tasmiDone
                ? (isId
                    ? 'Langkah 3: Setor Tasmi\' AI'
                    : 'Step 3: AI Blur Tasmi\'')
                : (isId
                    ? 'Kunci Hafalan di Mode Sholat'
                    : 'Lock-In with Prayer Mode')));

    final IconData primaryCtaIcon = mission.isFullyDone
        ? Icons.mosque_rounded
        : (!mission.talqinDone
            ? Icons.play_arrow_rounded
            : (!mission.tikrarDone
                ? Icons.repeat_rounded
                : Icons.visibility_off_rounded));

    return Container(
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: p.isDark
              ? [const Color(0xE6083223), const Color(0xE6051E15)]
              : [const Color(0xFFFFFFFF), const Color(0xFFF0FDF4)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: mission.isFullyDone
              ? p.emerald.withValues(alpha: 0.7)
              : personaAccent.withValues(alpha: p.isDark ? 0.42 : 0.35),
          width: 1.25,
        ),
        boxShadow: [
          BoxShadow(
            color: (mission.isFullyDone ? p.emerald : personaAccent)
                .withValues(alpha: p.isDark ? 0.14 : 0.08),
            blurRadius: 14,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 1. Live Due-Reminder Nudge Banner
          if (dueSlot != null && !mission.isFullyDone) ...[
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: (dueSlot.isStreakRescue
                        ? const Color(0xFFF59E0B)
                        : p.emerald)
                    .withValues(alpha: p.isDark ? 0.18 : 0.12),
                borderRadius: BorderRadius.circular(13),
                border: Border.all(
                  color: (dueSlot.isStreakRescue
                          ? const Color(0xFFF59E0B)
                          : p.emerald)
                      .withValues(alpha: 0.50),
                ),
              ),
              child: Row(
                children: [
                  Icon(
                    dueSlot.isStreakRescue
                        ? Icons.local_fire_department_rounded
                        : Icons.notifications_active_rounded,
                    color: dueSlot.isStreakRescue
                        ? const Color(0xFFF59E0B)
                        : p.emeraldSoft,
                    size: 18,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          dueSlot.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: p.textPrimary,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        Text(
                          dueSlot.body,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: p.textSecondary,
                            fontSize: 10.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 6),
                  InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: () => unawaited(runNextStep()),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: p.emerald,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        isId ? 'Mulai' : 'Start',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 10.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 5),
                  InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: () {
                      HapticFeedback.selectionClick();
                      unawaited(rem.snoozeMinutes(30));
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: p.tileBg,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: p.cardBorder),
                      ),
                      child: Text(
                        isId ? '30m' : '30m',
                        style: TextStyle(
                          color: p.textSecondary,
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
          ],

          // 2. Top Row: Persona + Program Title + Reminder Bell Pill
          Row(
            children: [
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: personaAccent.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(99),
                  border: Border.all(
                    color: personaAccent.withValues(alpha: 0.40),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      _personaIcon(prog.persona),
                      size: 13,
                      color: personaAccent,
                    ),
                    const SizedBox(width: 5),
                    Text(
                      isId ? prog.persona.labelId : prog.persona.labelEn,
                      style: TextStyle(
                        color: personaAccent,
                        fontSize: 10.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  isId ? prog.goalTrack.labelId : prog.goalTrack.labelEn,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: p.textSecondary,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              // Reminder Bell Pill
              HomeTapScale(
                onTap: onOpenReminderSheet,
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: rem.enabled
                        ? p.emerald.withValues(alpha: p.isDark ? 0.22 : 0.12)
                        : p.tileBg,
                    borderRadius: BorderRadius.circular(99),
                    border: Border.all(
                      color: rem.enabled
                          ? p.emerald.withValues(alpha: 0.55)
                          : p.cardBorder,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        rem.enabled
                            ? Icons.notifications_active_rounded
                            : Icons.notifications_off_outlined,
                        size: 13.5,
                        color: rem.enabled ? p.emeraldSoft : p.textMuted,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        rem.enabled
                            ? (nextSlot?.hhmm ?? (isId ? 'Aktif' : 'On'))
                            : (isId ? 'Atur' : 'Set'),
                        style: TextStyle(
                          color: rem.enabled ? p.textPrimary : p.textMuted,
                          fontSize: 10.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),

          const SizedBox(height: 9),

          // 3. Today's Target Banner + Streak & Progress Strip
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
            decoration: BoxDecoration(
              color: p.isDark
                  ? Colors.black.withValues(alpha: 0.24)
                  : p.tileBg,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: p.cardBorder),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Text(
                                isId
                                    ? 'MISI HAFALAN HARI INI'
                                    : 'TODAY\'S HIFZ MISSION',
                                style: TextStyle(
                                  color: p.textMuted,
                                  fontSize: 9.5,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: 0.5,
                                ),
                              ),
                              if (mission.rescueMode !=
                                  HafizRescueMode.onTrack) ...[
                                const SizedBox(width: 6),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 1.5,
                                  ),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFF59E0B)
                                        .withValues(alpha: 0.18),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Text(
                                    _rescueLabel(mission.rescueMode, isId),
                                    style: const TextStyle(
                                      color: Color(0xFFF59E0B),
                                      fontSize: 9.2,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '$surahName • ${isId ? "Ayat" : "Ayah"} ${mission.startAyah}–${mission.endAyah} (${mission.ayahCount} ${isId ? "ayat" : "v"})',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: p.textPrimary,
                              fontSize: 13.5,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          surahAr,
                          style: TextStyle(
                            fontFamily: 'AmiriQuran',
                            color: p.emeraldSoft,
                            fontSize: 17,
                            height: 1.1,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          mission.isFullyDone
                              ? (isId ? 'Sah Lulus ✅' : 'Completed ✅')
                              : '$doneSteps/3 ${isId ? "langkah" : "steps"}',
                          style: TextStyle(
                            color: mission.isFullyDone
                                ? p.emeraldSoft
                                : p.textMuted,
                            fontSize: 10,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 7),
                ClipRRect(
                  borderRadius: BorderRadius.circular(99),
                  child: LinearProgressIndicator(
                    value: est.progressRatio,
                    minHeight: 5.5,
                    backgroundColor: p.isDark
                        ? Colors.white.withValues(alpha: 0.10)
                        : p.emerald.withValues(alpha: 0.14),
                    valueColor: AlwaysStoppedAnimation<Color>(personaAccent),
                  ),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 10,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    _miniPill(
                      icon: Icons.flag_rounded,
                      color: personaAccent,
                      label:
                          '$progressPct% • ${est.durationLabel(isId: isId)}',
                    ),
                    _miniPill(
                      icon: Icons.local_fire_department_rounded,
                      color: const Color(0xFFF59E0B),
                      label: isId
                          ? 'Streak ${srs.streakDays}h'
                          : '${srs.streakDays}d streak',
                    ),
                    _miniPill(
                      icon: Icons.verified_rounded,
                      color: const Color(0xFF38BDF8),
                      label: 'Mutqin ${srs.overallMutqinPercent}%',
                    ),
                    if (srs.dueTodayCount > 0)
                      GestureDetector(
                        onTap: () => unawaited(
                          onOpenHafizStudio(
                            initialTabIndex: HafizStudioScreen.tabSrs,
                          ),
                        ),
                        child: _miniPill(
                          icon: Icons.history_edu_rounded,
                          color: const Color(0xFFF43F5E),
                          label: isId
                              ? '${srs.dueTodayCount} muroja\'ah'
                              : '${srs.dueTodayCount} review due',
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),

          const SizedBox(height: 9),

          // 4. 3-Step Mandatory Daily Checklist
          _checklistTile(
            step: '1',
            done: mission.talqinDone,
            active: !mission.talqinDone,
            title: isId
                ? 'Talqin Qori${srs.dueTodayCount > 0 ? " + ${srs.dueTodayCount} Muroja'ah" : ""}'
                : 'Talqin Qori${srs.dueTodayCount > 0 ? " + ${srs.dueTodayCount} Review" : ""}',
            trailingLabel: isId ? 'Putar' : 'Play',
            onTap: () => unawaited(
              onStartTalqinAudio(
                mission.surah,
                mission.startAyah,
                mission.endAyah,
              ),
            ),
          ),
          const SizedBox(height: 5),
          _checklistTile(
            step: '2',
            done: mission.tikrarDone,
            active: mission.talqinDone && !mission.tikrarDone,
            title: prog.persona.audioFirst
                ? (isId
                    ? 'Latihan Tikrar / Mode Telinga'
                    : 'Tikrar / Ear-Hifz Drill')
                : (isId ? 'Latihan Tikrar & Rabt' : 'Tikrar & Rabt Drill'),
            trailingLabel: isId ? 'Latih' : 'Drill',
            onTap: () => unawaited(
              onOpenHafizStudio(
                initialTabIndex: HafizStudioScreen.tabPractice,
                tikrarBlock: (
                  mission.surah,
                  mission.startAyah,
                  mission.endAyah,
                ),
              ),
            ),
          ),
          const SizedBox(height: 5),
          _checklistTile(
            step: '3',
            done: mission.tasmiDone,
            active: mission.talqinDone &&
                mission.tikrarDone &&
                !mission.tasmiDone,
            title: mission.tasmiScore != null
                ? (isId
                    ? 'Setor Tasmi\' AI (Skor ${mission.tasmiScore}%)'
                    : 'AI Blur Tasmi\' (Score ${mission.tasmiScore}%)')
                : (isId
                    ? 'Setor Tasmi\' AI Blur (Verifikasi)'
                    : 'AI Blur Tasmi\' Verification'),
            trailingLabel: isId ? 'Setor' : 'Test',
            onTap: () => unawaited(
              onOpenBlurAtAyah(mission.surah, mission.startAyah),
            ),
          ),

          const SizedBox(height: 10),

          // 5. Guided Action Row
          Row(
            children: [
              Expanded(
                child: HomeTapScale(
                  onTap: () => unawaited(runNextStep()),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: mission.isFullyDone
                            ? [const Color(0xFFD97706), const Color(0xFFB45309)]
                            : [p.emerald, const Color(0xFF059669)],
                      ),
                      borderRadius: BorderRadius.circular(13),
                      boxShadow: [
                        BoxShadow(
                          color: (mission.isFullyDone
                                  ? const Color(0xFFF59E0B)
                                  : p.emerald)
                              .withValues(alpha: 0.28),
                          blurRadius: 10,
                          offset: const Offset(0, 3),
                        ),
                      ],
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(primaryCtaIcon, color: Colors.white, size: 17),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            primaryCtaLabel,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 12,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              HomeTapScale(
                onTap: () => unawaited(
                  onOpenHafizStudio(
                    initialTabIndex: HafizStudioScreen.tabKhatamMap,
                  ),
                ),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: p.tileBg,
                    borderRadius: BorderRadius.circular(13),
                    border: Border.all(color: p.cardBorder),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.map_rounded,
                        size: 16,
                        color: p.gold,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        isId ? '30 Juz' : 'Map',
                        style: TextStyle(
                          color: p.textPrimary,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 6),
              HomeTapScale(
                onTap: () => unawaited(
                  onOpenHafizStudio(
                    initialTabIndex: HafizStudioScreen.tabProgram,
                  ),
                ),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: p.tileBg,
                    borderRadius: BorderRadius.circular(13),
                    border: Border.all(color: p.cardBorder),
                  ),
                  child: Icon(
                    Icons.dashboard_customize_rounded,
                    size: 17,
                    color: p.emeraldSoft,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildUnenrolledCard({required bool isId}) {
    return HomeTapScale(
      onTap: onOpenProgramSetup,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: p.isDark
                ? [const Color(0xE00A3525), const Color(0xE0062218)]
                : [const Color(0xFFFFFFFF), const Color(0xFFECFDF5)],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: p.emeraldSoft.withValues(alpha: p.isDark ? 0.45 : 0.35),
            width: 1.15,
          ),
        ),
        child: Row(
          children: [
            Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [Color(0xFF10B981), Color(0xFF047857)],
                ),
                borderRadius: BorderRadius.circular(13),
              ),
              child: const Icon(
                Icons.auto_stories_rounded,
                color: Colors.white,
                size: 22,
              ),
            ),
            const SizedBox(width: 11),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    isId
                        ? 'Program Hafiz Adaptif & Pengingat'
                        : 'Adaptive Hifz Program & Reminders',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: p.textPrimary,
                      fontSize: 13,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    isId
                        ? 'Jadwal hafalan Santri • Siswa • Pekerja • Tani + alarm sholat'
                        : 'Daily Hifz targets, khatam ETA & prayer-time reminders',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: p.textSecondary,
                      fontSize: 11,
                      height: 1.25,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
              decoration: BoxDecoration(
                color: p.emerald,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                isId ? 'Mulai' : 'Start',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _miniPill({
    required IconData icon,
    required Color color,
    required String label,
  }) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 12.5, color: color),
        const SizedBox(width: 3),
        Text(
          label,
          style: TextStyle(
            color: p.textSecondary,
            fontSize: 10.5,
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    );
  }

  Widget _checklistTile({
    required String step,
    required bool done,
    required bool active,
    required String title,
    required String trailingLabel,
    required VoidCallback onTap,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(11),
      onTap: () {
        HapticFeedback.selectionClick();
        onTap();
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
        decoration: BoxDecoration(
          color: done
              ? p.emerald.withValues(alpha: p.isDark ? 0.14 : 0.09)
              : (active
                  ? p.emerald.withValues(alpha: p.isDark ? 0.09 : 0.05)
                  : p.tileBg.withValues(alpha: p.isDark ? 0.55 : 0.7)),
          borderRadius: BorderRadius.circular(11),
          border: Border.all(
            color: done
                ? p.emerald.withValues(alpha: 0.45)
                : (active
                    ? p.emeraldSoft.withValues(alpha: 0.45)
                    : p.cardBorder),
          ),
        ),
        child: Row(
          children: [
            Container(
              width: 21,
              height: 21,
              decoration: BoxDecoration(
                color: done
                    ? p.emerald
                    : (active
                        ? p.emerald.withValues(alpha: 0.22)
                        : Colors.transparent),
                shape: BoxShape.circle,
                border: Border.all(
                  color: done || active ? p.emerald : p.textMuted,
                  width: 1.4,
                ),
              ),
              child: Center(
                child: done
                    ? const Icon(Icons.check_rounded,
                        size: 13.5, color: Colors.white)
                    : Text(
                        step,
                        style: TextStyle(
                          color: active ? p.emeraldSoft : p.textMuted,
                          fontSize: 10.5,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: done ? p.textSecondary : p.textPrimary,
                  fontSize: 11.8,
                  fontWeight: active ? FontWeight.w800 : FontWeight.w700,
                  decoration: done ? TextDecoration.lineThrough : null,
                ),
              ),
            ),
            const SizedBox(width: 6),
            Text(
              done ? '✓' : trailingLabel,
              style: TextStyle(
                color: done
                    ? p.emeraldSoft
                    : (active ? p.emerald : p.textMuted),
                fontSize: 11,
                fontWeight: FontWeight.w800,
              ),
            ),
            if (!done)
              Icon(
                Icons.chevron_right_rounded,
                size: 15,
                color: active ? p.emerald : p.textMuted,
              ),
          ],
        ),
      ),
    );
  }
}
