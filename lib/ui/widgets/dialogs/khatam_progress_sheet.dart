import 'dart:async';
import 'package:flutter/material.dart';
import '../../../core/app_state.dart';
import '../../../core/highlighting_controller.dart';
import '../../../core/quran_study_service.dart';
import 'dialog_base.dart';

/// Detailed 30-Juz Khatam Progress Tracker, daily page target setter, and streak summary.
class KhatamProgressSheet extends StatelessWidget {
  final void Function(int surah, int ayah, int page)? onOpenJuz;

  const KhatamProgressSheet({super.key, this.onOpenJuz});

  static Future<void> show(
    BuildContext context, {
    void Function(int surah, int ayah, int page)? onOpenJuz,
  }) {
    return showAdaptiveModalSheet<void>(
      context: context,
      barrierColor: Colors.black54,
      builder: (_) => KhatamProgressSheet(onOpenJuz: onOpenJuz),
    );
  }

  @override
  Widget build(BuildContext context) {
    final app = AppState.instance;
    final study = QuranStudyService.instance;
    final isId = app.isIndonesian;

    return AppBottomSheet(
      maxHeightFactor: 0.88,
      isFixed: true,
      headerBuilder: (context, c, isAr, isDark) => AppModalHeader(
        title: isId ? 'Target Khatam & Progress 30 Juz' : 'Khatam Goal & 30 Juz',
        subtitle: isId
            ? 'Pantau halaman terbaca, streak harian, dan target khatam'
            : 'Track completed pages, daily streak, and khatam progress',
        leading: Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: c.primary.withValues(alpha: 0.14),
            borderRadius: BorderRadius.circular(11),
          ),
          child: Icon(Icons.auto_graph_rounded, color: c.primary, size: 20),
        ),
        onClose: () => Navigator.of(context).pop(),
      ),
      builder: (context, c, isAr, isDark) => ListenableBuilder(
        listenable: Listenable.merge([study, study.khatamRevision]),
        builder: (context, _) {
          final int readCount = study.readPagesCount;
          final double ratio = study.khatamRatio;
          final int todayCount = study.todayPagesCount;
          final int target = study.dailyTargetPages;
          final int streak = study.currentStreakDays();
          final int khatams = study.khatamCount;
          final int daysLeft = ((QuranStudyService.maxTotalPages - readCount) /
                  target.clamp(1, 100))
              .ceil();
          final juzList = QuranJuzCatalog.getAllJuz();

          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 20),
            children: [
              // Summary card
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: c.primary.withValues(alpha: isDark ? 0.14 : 0.08),
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(
                    color: c.primary.withValues(alpha: isDark ? 0.35 : 0.22),
                  ),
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
                              Text(
                                '${(ratio * 100).toStringAsFixed(1)}% ($readCount / 604 ${isId ? "Hal." : "Pages"})',
                                style: TextStyle(
                                  color: c.text,
                                  fontSize: 16,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                isId
                                    ? 'Hari ini: $todayCount/$target hal • Streak: $streak hari • Khatam: ${khatams}x'
                                    : 'Today: $todayCount/$target pages • Streak: ${streak}d • Khatam: ${khatams}x',
                                style: TextStyle(
                                  color: c.textSecondary,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              if (readCount < 604)
                                Text(
                                  isId
                                      ? 'Estimasi khatam: ~$daysLeft hari lagi ($target hal/hari)'
                                      : 'Estimated finish: ~$daysLeft days ($target pages/day)',
                                  style: TextStyle(
                                    color: c.primary,
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                            ],
                          ),
                        ),
                        if (readCount >= 604)
                          FilledButton(
                            onPressed: () =>
                                unawaited(study.completeKhatamAndStartNext()),
                            child: Text(isId ? 'Catat Khatam!' : 'Finish Khatam'),
                          ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: LinearProgressIndicator(
                        value: ratio,
                        minHeight: 8,
                        backgroundColor: c.border,
                        valueColor: AlwaysStoppedAnimation<Color>(c.primary),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      isId ? 'Target Halaman Harian:' : 'Daily Page Target:',
                      style: TextStyle(
                        color: c.text,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        for (final preset in const [
                          (4, '4 hal (~1/waktu sholat)'),
                          (10, '10 hal (1/2 Juz)'),
                          (20, '20 hal (1 Juz/hari)'),
                          (40, '40 hal (2 Juz/hari)'),
                        ])
                          ChoiceChip(
                            label: Text(
                              isId ? preset.$2 : '${preset.$1} pages',
                              style: const TextStyle(fontSize: 11.5),
                            ),
                            selected: target == preset.$1,
                            onSelected: (_) => unawaited(
                              study.setDailyTargetPages(preset.$1),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 14),
              Row(
                children: [
                  Text(
                    isId ? 'Checklist 30 Juz' : '30 Juz Checklist',
                    style: TextStyle(
                      color: c.text,
                      fontSize: 14,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const Spacer(),
                  if (readCount > 0)
                    TextButton(
                      onPressed: () =>
                          unawaited(study.completeKhatamAndStartNext()),
                      child: Text(
                        isId ? 'Mulai Siklus Khatam Baru' : 'New Khatam Cycle',
                        style: TextStyle(color: c.primary, fontSize: 12),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 6),

              for (final j in juzList) ...[
                Builder(
                  builder: (context) {
                    final double pRatio = study.progressForJuz(j.juz);
                    final int donePages = study.readCountForJuz(j.juz);
                    final bool isFull = donePages >= j.pageCount;
                    final String startSurahName =
                        QuranMetadata.getSurahNameEnglish(j.startSurah);

                    return Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: isDark
                              ? Colors.white.withValues(alpha: 0.04)
                              : Colors.black.withValues(alpha: 0.025),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: isFull
                                ? c.primary.withValues(alpha: 0.50)
                                : c.border,
                          ),
                        ),
                        child: Row(
                          children: [
                            Checkbox(
                              value: isFull,
                              activeColor: c.primary,
                              onChanged: (v) => unawaited(
                                study.setJuzRead(j.juz, read: v ?? false),
                              ),
                            ),
                            Expanded(
                              child: InkWell(
                                onTap: onOpenJuz == null
                                    ? null
                                    : () {
                                        Navigator.of(context).pop();
                                        onOpenJuz!(
                                          j.startSurah,
                                          j.startAyah,
                                          j.startPage,
                                        );
                                      },
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Text(
                                          'Juz ${j.juz} • ${j.nameLatin}',
                                          style: TextStyle(
                                            color: c.text,
                                            fontSize: 13.5,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                        const Spacer(),
                                        Text(
                                          '$donePages/${j.pageCount} hal',
                                          style: TextStyle(
                                            color: c.primary,
                                            fontSize: 11.5,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      '$startSurahName : ${j.startAyah} • Hal. ${j.startPage}–${j.endPage}',
                                      style: TextStyle(
                                        color: c.textSecondary,
                                        fontSize: 11.5,
                                      ),
                                    ),
                                    const SizedBox(height: 5),
                                    ClipRRect(
                                      borderRadius: BorderRadius.circular(4),
                                      child: LinearProgressIndicator(
                                        value: pRatio,
                                        minHeight: 4.5,
                                        backgroundColor: c.border,
                                        valueColor:
                                            AlwaysStoppedAnimation<Color>(
                                          c.primary,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            if (onOpenJuz != null)
                              IconButton(
                                tooltip: isId ? 'Buka Juz ${j.juz}' : 'Open Juz ${j.juz}',
                                icon: Icon(
                                  Icons.arrow_forward_ios_rounded,
                                  size: 14,
                                  color: c.primary,
                                ),
                                onPressed: () {
                                  Navigator.of(context).pop();
                                  onOpenJuz!(
                                    j.startSurah,
                                    j.startAyah,
                                    j.startPage,
                                  );
                                },
                              ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ],
            ],
          );
        },
      ),
    );
  }
}
