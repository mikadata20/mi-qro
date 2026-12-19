import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/app_state.dart';
import '../../core/hafiz_program_service.dart';
import '../../core/hafiz_srs_service.dart';
import '../../core/highlighting_controller.dart';

/// Tab 1 of [HafizStudioScreen]: **Peta Progres Khatam 30 Juz**.
///
/// Visualizes the entire 30-Juz Quran (6,236 ayahs) as an interactive 30-card
/// mastery grid with 5 color-coded states, Juz detail sheet, 1-tap existing-Juz
/// import into 3-Track SRS, and direct launch into Juz Exam / Tikrar / Blur.
class HafizKhatamMapTab extends StatelessWidget {
  final HighlightingController controller;
  final void Function(int juz) onStartJuzExam;
  final void Function(int surah, int startAyah, int endAyah) onStartTikrarBlock;
  final Future<void> Function(int surah, int ayah)? onOpenBlurAtAyah;

  const HafizKhatamMapTab({
    super.key,
    required this.controller,
    required this.onStartJuzExam,
    required this.onStartTikrarBlock,
    required this.onOpenBlurAtAyah,
  });

  String _surahLatin(int surah) {
    final meta = controller.repository.surahMetadata;
    if (surah >= 1 && surah <= meta.length) {
      return meta[surah - 1].surahNameEn;
    }
    return QuranMetadata.getSurahNameEnglish(surah);
  }

  void _showSnack(BuildContext context, String msg) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg, style: const TextStyle(fontWeight: FontWeight.w700)),
        backgroundColor: const Color(0xFF065F46),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 3),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final prog = HafizProgramService.instance;
    final srs = HafizSrsService.instance;
    final isId = AppState.instance.isIndonesian;

    return ListenableBuilder(
      listenable: Listenable.merge([prog, srs]),
      builder: (context, _) {
        final snapshots = prog.computeAllJuzProgress();
        final int totalAyahs30 = 6236;
        final int totalMemorized =
            snapshots.fold<int>(0, (sum, s) => sum + s.memorizedAyahs);
        final double overallRatio =
            (totalMemorized / totalAyahs30).clamp(0.0, 1.0);
        final int overallPct = (overallRatio * 100).round();
        final int passedJuz =
            snapshots.where((s) => s.isPassedExam).length;
        final int fullJuz =
            snapshots.where((s) => s.isFullyMemorized).length;
        final est30 = HafizProgramService.computeEstimate(
          track: HafizGoalTrack.khatam30,
          completedAyahs: totalMemorized,
          ayahsPerDay: prog.ayahsPerDay,
        );

        return ListView(
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 32),
          children: [
            // 1. Master 30-Juz Khatam Hero Card
            Container(
              padding: const EdgeInsets.all(15),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [Color(0xFF0B3426), Color(0xFF071B14)],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                  color: const Color(0xFF10B981).withValues(alpha: 0.42),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(
                        Icons.map_rounded,
                        color: Color(0xFF34D399),
                        size: 20,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          isId
                              ? 'Peta Perjalanan Khatam 30 Juz'
                              : '30-Juz Khatam Mastery Map',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 15,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 9,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color:
                              const Color(0xFF10B981).withValues(alpha: 0.20),
                          borderRadius: BorderRadius.circular(99),
                        ),
                        child: Text(
                          '$overallPct%',
                          style: const TextStyle(
                            color: Color(0xFF34D399),
                            fontSize: 12,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(99),
                    child: LinearProgressIndicator(
                      value: overallRatio,
                      minHeight: 8,
                      backgroundColor: Colors.white12,
                      valueColor: const AlwaysStoppedAnimation<Color>(
                        Color(0xFF10B981),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: _metricCol(
                          isId ? 'Ayat Dihafal' : 'Memorized',
                          '$totalMemorized / 6.236',
                          Colors.white,
                        ),
                      ),
                      Expanded(
                        child: _metricCol(
                          isId ? 'Syahadah Juz' : 'Certified',
                          '$passedJuz / 30 Juz',
                          const Color(0xFF34D399),
                        ),
                      ),
                      Expanded(
                        child: _metricCol(
                          isId ? 'Juz Penuh' : 'Full Juz',
                          '$fullJuz Juz',
                          const Color(0xFFFBBF24),
                        ),
                      ),
                      Expanded(
                        child: _metricCol(
                          isId ? 'ETA 30 Juz' : '30-Juz ETA',
                          est30.durationLabel(isId: isId),
                          const Color(0xFF38BDF8),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),

            const SizedBox(height: 10),

            // 2. Color Status Legend
            Wrap(
              spacing: 10,
              runSpacing: 6,
              children: [
                _legendDot(
                  const Color(0xFF10B981),
                  isId ? 'Lulus Ujian Juz' : 'Passed Exam',
                ),
                _legendDot(
                  const Color(0xFFF59E0B),
                  isId ? 'Siap Ujian Juz' : 'Ready for Exam',
                ),
                _legendDot(
                  const Color(0xFF38BDF8),
                  isId ? 'Sedang Dihafal' : 'In Progress',
                ),
                _legendDot(
                  const Color(0xFFEF4444),
                  isId ? 'Perlu Muroja\'ah' : 'Needs Review',
                ),
                _legendDot(
                  const Color(0xFF475569),
                  isId ? 'Belum' : 'Not Started',
                ),
              ],
            ),

            const SizedBox(height: 12),

            // 3. Interactive 30-Juz Mastery Grid (5 cols on phones, 6 on wider screens)
            LayoutBuilder(
              builder: (context, constraints) {
                final int cols = constraints.maxWidth >= 520 ? 6 : 5;
                return GridView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: snapshots.length,
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: cols,
                    mainAxisSpacing: 8,
                    crossAxisSpacing: 8,
                    childAspectRatio: 0.90,
                  ),
                  itemBuilder: (context, index) {
                    final snap = snapshots[index];
                    return _buildJuzTile(context, snap, isId: isId);
                  },
                );
              },
            ),

            const SizedBox(height: 14),

            // 4. Tip Card for Existing Hafiz
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFF0E1F19),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: Colors.white12),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(
                    Icons.lightbulb_outline_rounded,
                    color: Color(0xFFFBBF24),
                    size: 18,
                  ),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Text(
                      isId
                          ? 'Sudah punya hafalan sebelumnya (misal Juz 30 atau Juz 1)? Ketuk nomor Juz di atas lalu pilih "Tandai Sudah Hafal" agar masuk jadwal 3-Track Muroja\'ah & siap diuji!'
                          : 'Already memorized a Juz (e.g. Juz 30 or Juz 1)? Tap any Juz card above and choose "Mark Already Memorized" to add it to your 3-Track SRS review schedule.',
                      style: const TextStyle(
                        color: Color(0xFFCBD5E1),
                        fontSize: 11.5,
                        height: 1.4,
                      ),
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

  Color _tileAccent(HafizJuzProgressSnapshot snap) {
    if (snap.isPassedExam) return const Color(0xFF10B981);
    if (snap.needsMurojaah) return const Color(0xFFEF4444);
    if (snap.isFullyMemorized) return const Color(0xFFF59E0B);
    if (snap.memorizedAyahs > 0) return const Color(0xFF38BDF8);
    return const Color(0xFF334155);
  }

  Widget _buildJuzTile(
    BuildContext context,
    HafizJuzProgressSnapshot snap, {
    required bool isId,
  }) {
    final accent = _tileAccent(snap);
    final bool hasAny = snap.memorizedAyahs > 0 || snap.isPassedExam;

    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: () {
        HapticFeedback.selectionClick();
        _showJuzDetailSheet(context, snap, isId: isId);
      },
      child: Container(
        padding: const EdgeInsets.fromLTRB(6, 7, 6, 6),
        decoration: BoxDecoration(
          color: hasAny
              ? accent.withValues(alpha: 0.14)
              : const Color(0xFF0C1A15),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: hasAny
                ? accent.withValues(alpha: 0.65)
                : Colors.white.withValues(alpha: 0.10),
            width: snap.isPassedExam ? 1.5 : 1.0,
          ),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'J${snap.juz}',
                  style: TextStyle(
                    color: hasAny ? accent : const Color(0xFF64748B),
                    fontSize: 10,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                if (snap.isPassedExam)
                  Icon(
                    snap.isMumtaz
                        ? Icons.workspace_premium_rounded
                        : Icons.verified_rounded,
                    size: 13.5,
                    color: const Color(0xFF34D399),
                  )
                else if (snap.needsMurojaah)
                  const Icon(
                    Icons.priority_high_rounded,
                    size: 13,
                    color: Color(0xFFEF4444),
                  )
                else if (snap.isFullyMemorized)
                  const Icon(
                    Icons.quiz_rounded,
                    size: 12.5,
                    color: Color(0xFFFBBF24),
                  ),
              ],
            ),
            Text(
              '${snap.juz}',
              style: TextStyle(
                color: hasAny ? Colors.white : const Color(0xFF94A3B8),
                fontSize: 18,
                fontWeight: FontWeight.w900,
                height: 1.0,
              ),
            ),
            Column(
              children: [
                Text(
                  snap.isPassedExam
                      ? '${snap.examRecord!.bestScore}%'
                      : (snap.memorizedAyahs > 0 ? '${snap.percent}%' : '—'),
                  style: TextStyle(
                    color: hasAny ? accent : const Color(0xFF64748B),
                    fontSize: 9.8,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 3),
                ClipRRect(
                  borderRadius: BorderRadius.circular(99),
                  child: LinearProgressIndicator(
                    value: snap.isPassedExam ? 1.0 : snap.ratio,
                    minHeight: 3.5,
                    backgroundColor: Colors.white12,
                    valueColor: AlwaysStoppedAnimation<Color>(accent),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showJuzDetailSheet(
    BuildContext context,
    HafizJuzProgressSnapshot snap, {
    required bool isId,
  }) async {
    final accent = _tileAccent(snap);
    final firstSeg = snap.segments.first;
    final lastSeg = snap.segments.last;
    final rangeStr =
        '${_surahLatin(firstSeg.$1)}:${firstSeg.$2} – ${_surahLatin(lastSeg.$1)}:${lastSeg.$3}';

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF0B1C16),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        return SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 12, 18, 22),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: Colors.white24,
                      borderRadius: BorderRadius.circular(99),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Container(
                      width: 46,
                      height: 46,
                      decoration: BoxDecoration(
                        color: accent.withValues(alpha: 0.18),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: accent),
                      ),
                      child: Center(
                        child: Text(
                          '${snap.juz}',
                          style: TextStyle(
                            color: accent,
                            fontSize: 20,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Juz ${snap.juz} • ${snap.info.nameLatin}',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 16,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                          Text(
                            rangeStr,
                            style: const TextStyle(
                              color: Color(0xFF94A3B8),
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Text(
                      snap.info.nameArabic,
                      style: const TextStyle(
                        fontFamily: 'AmiriQuran',
                        color: Color(0xFF34D399),
                        fontSize: 20,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),

                // Stats Strip
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFF0E251D),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: Colors.white12),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: _metricCol(
                          isId ? 'Progres Ayat' : 'Ayahs',
                          '${snap.memorizedAyahs}/${snap.totalAyahs} (${snap.percent}%)',
                          Colors.white,
                        ),
                      ),
                      Expanded(
                        child: _metricCol(
                          'Mutqin',
                          snap.avgMutqin > 0 ? '${snap.avgMutqin}%' : '—',
                          const Color(0xFFFBBF24),
                        ),
                      ),
                      Expanded(
                        child: _metricCol(
                          isId ? 'Ujian Juz' : 'Juz Exam',
                          snap.examRecord != null
                              ? '${snap.examRecord!.bestScore}% (${snap.examRecord!.isPassed ? "Lulus" : "Ulang"})'
                              : (isId ? 'Belum' : 'None'),
                          snap.isPassedExam
                              ? const Color(0xFF34D399)
                              : const Color(0xFF94A3B8),
                        ),
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 12),

                // Surahs inside this Juz
                Text(
                  isId
                      ? 'Surat di Juz ${snap.juz} (${snap.segments.length} bagian):'
                      : 'Surahs in Juz ${snap.juz} (${snap.segments.length} parts):',
                  style: const TextStyle(
                    color: Color(0xFF94A3B8),
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 7),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 130),
                  child: SingleChildScrollView(
                    child: Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: snap.segments.map((seg) {
                        return ActionChip(
                          backgroundColor: const Color(0xFF132922),
                          side: BorderSide(
                            color: Colors.white.withValues(alpha: 0.12),
                          ),
                          label: Text(
                            '${_surahLatin(seg.$1)} (${seg.$2}–${seg.$3})',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          onPressed: () {
                            Navigator.of(ctx).pop();
                            onStartTikrarBlock(seg.$1, seg.$2, seg.$3);
                          },
                        );
                      }).toList(),
                    ),
                  ),
                ),

                const SizedBox(height: 16),

                // Primary Actions: Ujian Juz + Latih Tikrar + Setor Blur
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFF10B981),
                    foregroundColor: const Color(0xFF022014),
                    padding: const EdgeInsets.symmetric(vertical: 13),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(13),
                    ),
                  ),
                  onPressed: () {
                    Navigator.of(ctx).pop();
                    onStartJuzExam(snap.juz);
                  },
                  icon: const Icon(Icons.quiz_rounded, size: 19),
                  label: Text(
                    isId
                        ? 'Mulai Ujian Sertifikasi Juz ${snap.juz}'
                        : 'Start Juz ${snap.juz} Certification Exam',
                    style: const TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: const Color(0xFF38BDF8),
                          side: BorderSide(
                            color:
                                const Color(0xFF38BDF8).withValues(alpha: 0.45),
                          ),
                          padding: const EdgeInsets.symmetric(vertical: 10),
                        ),
                        onPressed: () {
                          Navigator.of(ctx).pop();
                          final end = (firstSeg.$2 + 4)
                              .clamp(firstSeg.$2, firstSeg.$3);
                          onStartTikrarBlock(firstSeg.$1, firstSeg.$2, end);
                        },
                        icon: const Icon(Icons.repeat_rounded, size: 16),
                        label: Text(
                          isId ? 'Latih Tikrar' : 'Tikrar Drill',
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: const Color(0xFF34D399),
                          side: BorderSide(
                            color:
                                const Color(0xFF10B981).withValues(alpha: 0.45),
                          ),
                          padding: const EdgeInsets.symmetric(vertical: 10),
                        ),
                        onPressed: () async {
                          Navigator.of(ctx).pop();
                          if (onOpenBlurAtAyah != null) {
                            if (context.mounted) {
                              Navigator.of(context).pop();
                            }
                            await onOpenBlurAtAyah!(firstSeg.$1, firstSeg.$2);
                          }
                        },
                        icon: const Icon(
                          Icons.visibility_off_rounded,
                          size: 16,
                        ),
                        label: Text(
                          isId ? 'Setor Blur' : 'Blur Test',
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                if (!snap.isFullyMemorized) ...[
                  const SizedBox(height: 8),
                  TextButton.icon(
                    style: TextButton.styleFrom(
                      foregroundColor: const Color(0xFFFBBF24),
                    ),
                    onPressed: () async {
                      final added = await HafizProgramService.instance
                          .importMemorizedJuz(snap.juz);
                      if (ctx.mounted) Navigator.of(ctx).pop();
                      if (context.mounted) {
                        _showSnack(
                          context,
                          isId
                              ? '✅ Juz ${snap.juz} ditandai sudah hafal ($added blok masuk jadwal Muroja\'ah SRS)!'
                              : '✅ Imported Juz ${snap.juz} ($added blocks added to SRS review)!',
                        );
                      }
                    },
                    icon: const Icon(Icons.download_done_rounded, size: 17),
                    label: Text(
                      isId
                          ? 'Sudah Hafal Juz ${snap.juz}? Tandai & Masukkan ke Muroja\'ah'
                          : 'Already Memorized Juz ${snap.juz}? Import to SRS',
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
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

  Widget _metricCol(String label, String value, Color color) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(
            color: Color(0xFF94A3B8),
            fontSize: 10,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: color,
            fontSize: 12.5,
            fontWeight: FontWeight.w900,
          ),
        ),
      ],
    );
  }

  Widget _legendDot(Color color, String label) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 9,
          height: 9,
          decoration: BoxDecoration(
            color: color,
            shape: BoxShape.circle,
          ),
        ),
        const SizedBox(width: 4),
        Text(
          label,
          style: const TextStyle(
            color: Color(0xFF94A3B8),
            fontSize: 10.5,
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    );
  }
}
