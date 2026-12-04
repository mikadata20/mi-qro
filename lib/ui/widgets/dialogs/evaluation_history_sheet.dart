import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';
import '../../../core/app_state.dart';
import '../../../core/highlighting_controller.dart';
import '../../../core/quran_study_service.dart';
import 'dialog_base.dart';

/// Persistent evaluation history across solo AI & Majlis Simakan sessions,
/// plus formatted session summary export for Ustadz / Parents.
class EvaluationHistorySheet extends StatefulWidget {
  final int initialTab; // 0 = Ayat Rawan Lupa, 1 = Laporan Majlis
  final void Function(int surah, int ayah)? onSelectVerse;

  const EvaluationHistorySheet({
    super.key,
    this.initialTab = 0,
    this.onSelectVerse,
  });

  static Future<void> show(
    BuildContext context, {
    int initialTab = 0,
    void Function(int surah, int ayah)? onSelectVerse,
  }) {
    return showAdaptiveModalSheet<void>(
      context: context,
      barrierColor: Colors.black54,
      builder: (_) => EvaluationHistorySheet(
        initialTab: initialTab,
        onSelectVerse: onSelectVerse,
      ),
    );
  }

  @override
  State<EvaluationHistorySheet> createState() => _EvaluationHistorySheetState();
}

class _EvaluationHistorySheetState extends State<EvaluationHistorySheet> {
  late int _tab;

  @override
  void initState() {
    super.initState();
    _tab = widget.initialTab.clamp(0, 1);
  }

  @override
  Widget build(BuildContext context) {
    final app = AppState.instance;
    final study = QuranStudyService.instance;
    final isId = app.isIndonesian;

    return AppBottomSheet(
      maxHeightFactor: 0.84,
      isFixed: true,
      headerBuilder: (context, c, isAr, isDark) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          AppModalHeader(
            title: isId
                ? 'Riwayat Evaluasi & Laporan Majlis'
                : 'Evaluation History & Majlis Report',
            subtitle: isId
                ? 'Catatan ayat rawan lupa lintas sesi & ringkasan simakan'
                : 'Cross-session mistakes & Ustadz Majlis summary',
            leading: Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: c.primary.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(11),
              ),
              child: Icon(Icons.fact_check_rounded, color: c.primary, size: 20),
            ),
            onClose: () => Navigator.of(context).pop(),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 2, 16, 10),
            child: AppSegmentedPillSelector(
              icons: const [
                Icons.history_edu_rounded,
                Icons.groups_rounded,
              ],
              labels: isId
                  ? const ['Ayat Rawan Lupa', 'Laporan Majlis']
                  : const ['Mistake History', 'Majlis Report'],
              selected: _tab,
              c: c,
              onSelected: (i) => setState(() => _tab = i),
            ),
          ),
        ],
      ),
      builder: (context, c, isAr, isDark) => ListenableBuilder(
        listenable: Listenable.merge([study, study.mistakesRevision]),
        builder: (context, _) {
          if (_tab == 1) {
            final report = study.currentOrLastMajlisReport;
            if (report == null) {
              return Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(
                    isId
                        ? 'Belum ada sesi Majlis yang terekam. Mulai atau ikuti Majlis untuk membuat laporan ringkasan.'
                        : 'No Majlis session recorded yet.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: c.textSecondary, fontSize: 13),
                  ),
                ),
              );
            }
            final formatted = report.formatShareReport(isIndonesian: isId);
            return ListView(
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 20),
              children: [
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: isDark
                        ? Colors.white.withValues(alpha: 0.04)
                        : Colors.black.withValues(alpha: 0.03),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: c.border),
                  ),
                  child: SelectableText(
                    formatted,
                    style: TextStyle(
                      color: c.text,
                      fontSize: 13,
                      height: 1.5,
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () {
                          Clipboard.setData(ClipboardData(text: formatted));
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(
                                isId
                                    ? 'Laporan Majlis disalin ke clipboard'
                                    : 'Report copied',
                              ),
                            ),
                          );
                        },
                        icon: const Icon(Icons.copy_rounded, size: 18),
                        label: Text(isId ? 'Salin' : 'Copy'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: () {
                          unawaited(
                            SharePlus.instance.share(
                              ShareParams(
                                text: formatted,
                                subject: 'Laporan Majlis ngabar',
                              ),
                            ),
                          );
                        },
                        icon: const Icon(Icons.share_rounded, size: 18),
                        label: Text(isId ? 'Bagikan WA' : 'Share Report'),
                      ),
                    ),
                  ],
                ),
              ],
            );
          }

          final items = study.mistakes;
          if (items.isEmpty) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  isId
                      ? 'Belum ada catatan kesalahan bacaan atau koreksi simakan. Baca dengan mic AI atau ikuti Majlis untuk mengumpulkan bahan muroja\'ah.'
                      : 'No mistakes logged yet across solo AI or Majlis sessions.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: c.textSecondary, fontSize: 13),
                ),
              ),
            );
          }

          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
            children: [
              Row(
                children: [
                  Text(
                    isId
                        ? '${study.unresolvedMistakes.length} perlu muroja\'ah'
                        : '${study.unresolvedMistakes.length} to review',
                    style: TextStyle(
                      color: c.textSecondary,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const Spacer(),
                  TextButton(
                    onPressed: () => unawaited(study.clearMistakeHistory()),
                    child: Text(
                      isId ? 'Hapus Semua' : 'Clear All',
                      style: TextStyle(color: c.error, fontSize: 12),
                    ),
                  ),
                ],
              ),
              for (final m in items) ...[
                Padding(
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
                        color: m.resolved
                            ? c.primary.withValues(alpha: 0.35)
                            : c.border,
                      ),
                    ),
                    child: Row(
                      children: [
                        Checkbox(
                          value: m.resolved,
                          activeColor: c.primary,
                          onChanged: (v) => unawaited(
                            study.setMistakeResolved(m.id, v ?? false),
                          ),
                        ),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Flexible(
                                    child: Text(
                                      m.wordText.isNotEmpty
                                          ? m.wordText
                                          : 'Kata #${m.wordIndex + 1}',
                                      style: TextStyle(
                                        color: c.text,
                                        fontSize: 16,
                                        fontWeight: FontWeight.w700,
                                        decoration: m.resolved
                                            ? TextDecoration.lineThrough
                                            : null,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 6,
                                      vertical: 2,
                                    ),
                                    decoration: BoxDecoration(
                                      color: (m.source == 'majlis'
                                              ? const Color(0xFF818CF8)
                                              : c.gold)
                                          .withValues(alpha: 0.16),
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: Text(
                                      '${m.source == "majlis" ? "Majlis" : "AI"} • ${m.count}x',
                                      style: TextStyle(
                                        color: m.source == 'majlis'
                                            ? const Color(0xFF818CF8)
                                            : c.gold,
                                        fontSize: 10,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              Text(
                                'QS. ${QuranMetadata.getSurahNameEnglish(m.surah)} : ${m.ayah}${m.ruleHint.isNotEmpty ? " • ${m.ruleHint}" : ""}',
                                style: TextStyle(
                                  color: c.textSecondary,
                                  fontSize: 11.5,
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (widget.onSelectVerse != null)
                          TextButton(
                            onPressed: () {
                              Navigator.of(context).pop();
                              widget.onSelectVerse!(m.surah, m.ayah);
                            },
                            child: Text(isId ? 'Latih' : 'Practice'),
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            ],
          );
        },
      ),
    );
  }
}
