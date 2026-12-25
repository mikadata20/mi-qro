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
    final isDark = AppState.instance.isDarkMode;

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
            // 1. Master 30-Juz Khatam Colorful Hero Card
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: isDark
                      ? const [Color(0xFF0E4D3B), Color(0xFF0B2A3C)]
                      : const [Color(0xFF0EA5E9), Color(0xFF10B981)],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                borderRadius: BorderRadius.circular(22),
                boxShadow: [
                  BoxShadow(
                    color: const Color(0xFF0EA5E9)
                        .withValues(alpha: isDark ? 0.22 : 0.28),
                    blurRadius: 16,
                    offset: const Offset(0, 6),
                  ),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 34,
                        height: 34,
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.22),
                          borderRadius: BorderRadius.circular(11),
                        ),
                        child: const Icon(
                          Icons.map_rounded,
                          color: Colors.white,
                          size: 19,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          isId
                              ? 'Peta Perjalanan Khatam 30 Juz'
                              : '30-Juz Khatam Mastery Map',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 15.5,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.22),
                          borderRadius: BorderRadius.circular(99),
                        ),
                        child: Text(
                          '$overallPct%',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(99),
                    child: LinearProgressIndicator(
                      value: overallRatio,
                      minHeight: 8,
                      backgroundColor: Colors.white.withValues(alpha: 0.24),
                      valueColor: const AlwaysStoppedAnimation<Color>(
                        Color(0xFFFDE047),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: _metricCol(
                          isId ? 'Ayat Dihafal' : 'Memorized',
                          '$totalMemorized / 6.236',
                          Colors.white,
                          onHero: true,
                        ),
                      ),
                      Expanded(
                        child: _metricCol(
                          isId ? 'Syahadah Juz' : 'Certified',
                          '$passedJuz / 30 Juz',
                          const Color(0xFFA7F3D0),
                          onHero: true,
                        ),
                      ),
                      Expanded(
                        child: _metricCol(
                          isId ? 'Juz Penuh' : 'Full Juz',
                          '$fullJuz Juz',
                          const Color(0xFFFDE047),
                          onHero: true,
                        ),
                      ),
                      Expanded(
                        child: _metricCol(
                          isId ? 'ETA 30 Juz' : '30-Juz ETA',
                          est30.durationLabel(isId: isId),
                          Colors.white,
                          onHero: true,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),

            const SizedBox(height: 12),

            // 2. Color Status Legend
            Wrap(
              spacing: 10,
              runSpacing: 6,
              children: [
                _legendDot(
                  const Color(0xFF10B981),
                  isId ? 'Lulus Ujian Juz' : 'Passed Exam',
                  isDark: isDark,
                ),
                _legendDot(
                  const Color(0xFFF59E0B),
                  isId ? 'Siap Ujian Juz' : 'Ready for Exam',
                  isDark: isDark,
                ),
                _legendDot(
                  const Color(0xFF0EA5E9),
                  isId ? 'Sedang Dihafal' : 'In Progress',
                  isDark: isDark,
                ),
                _legendDot(
                  const Color(0xFFEF4444),
                  isId ? 'Perlu Muroja\'ah' : 'Needs Review',
                  isDark: isDark,
                ),
                _legendDot(
                  isDark ? const Color(0xFF475569) : const Color(0xFF94A3B8),
                  isId ? 'Belum' : 'Not Started',
                  isDark: isDark,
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
                    return _buildJuzTile(
                      context,
                      snap,
                      isId: isId,
                      isDark: isDark,
                    );
                  },
                );
              },
            ),

            const SizedBox(height: 14),

            // 4. Warm Colorful Tip Card for Existing Hafiz
            Container(
              padding: const EdgeInsets.all(13),
              decoration: BoxDecoration(
                color: isDark
                    ? const Color(0xFFF59E0B).withValues(alpha: 0.12)
                    : const Color(0xFFFEFCE8),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: const Color(0xFFF59E0B).withValues(alpha: 0.38),
                ),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(
                    Icons.lightbulb_rounded,
                    color: Color(0xFFD97706),
                    size: 19,
                  ),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Text(
                      isId
                          ? 'Sudah punya hafalan sebelumnya (misal Juz 30 atau Juz 1)? Ketuk nomor Juz di atas lalu pilih "Tandai Sudah Hafal" agar masuk jadwal 3-Track Muroja\'ah & siap diuji!'
                          : 'Already memorized a Juz (e.g. Juz 30 or Juz 1)? Tap any Juz card above and choose "Mark Already Memorized" to add it to your 3-Track SRS review schedule.',
                      style: TextStyle(
                        color: isDark
                            ? const Color(0xFFFDE68A)
                            : const Color(0xFF92400E),
                        fontSize: 11.8,
                        fontWeight: FontWeight.w600,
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
    required bool isDark,
  }) {
    final accent = _tileAccent(snap);
    final bool hasAny = snap.memorizedAyahs > 0 || snap.isPassedExam;
    // Soft colorful pastel stripe per 6-Juz group in light mode so grid feels lively & simple
    const pastelGroup = <Color>[
      Color(0xFF0EA5E9),
      Color(0xFF10B981),
      Color(0xFF8B5CF6),
      Color(0xFFF59E0B),
      Color(0xFFEC4899),
    ];
    final Color idleTint = pastelGroup[(snap.juz - 1) ~/ 6];

    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: () {
        HapticFeedback.selectionClick();
        _showJuzDetailSheet(context, snap, isId: isId);
      },
      child: Container(
        padding: const EdgeInsets.fromLTRB(6, 7, 6, 6),
        decoration: BoxDecoration(
          color: hasAny
              ? accent.withValues(alpha: isDark ? 0.18 : 0.14)
              : (isDark
                  ? const Color(0xFF102029)
                  : Color.alphaBlend(
                      idleTint.withValues(alpha: 0.06),
                      Colors.white,
                    )),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: hasAny
                ? accent.withValues(alpha: isDark ? 0.65 : 0.75)
                : (isDark
                    ? Colors.white.withValues(alpha: 0.10)
                    : idleTint.withValues(alpha: 0.22)),
            width: snap.isPassedExam ? 1.8 : 1.1,
          ),
          boxShadow: isDark
              ? null
              : [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.035),
                    blurRadius: 8,
                    offset: const Offset(0, 2),
                  ),
                ],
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
                    color: hasAny
                        ? accent
                        : (isDark ? const Color(0xFF64748B) : idleTint),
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
                    color: const Color(0xFF10B981),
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
                    color: Color(0xFFF59E0B),
                  ),
              ],
            ),
            Text(
              '${snap.juz}',
              style: TextStyle(
                color: isDark
                    ? (hasAny ? Colors.white : const Color(0xFFCBD5E1))
                    : const Color(0xFF0F172A),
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
                    color: hasAny
                        ? accent
                        : (isDark
                            ? const Color(0xFF64748B)
                            : const Color(0xFF94A3B8)),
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
                    backgroundColor: isDark
                        ? Colors.white12
                        : idleTint.withValues(alpha: 0.14),
                    valueColor: AlwaysStoppedAnimation<Color>(
                      hasAny ? accent : idleTint,
                    ),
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
    final bool isDark = AppState.instance.isDarkMode;
    final Color sheetBg = isDark ? const Color(0xFF0B1C16) : Colors.white;
    final Color cardBg =
        isDark ? const Color(0xFF0E251D) : const Color(0xFFF8FAFC);
    final Color chipBg =
        isDark ? const Color(0xFF132922) : const Color(0xFFF1F5F9);
    final Color ink = isDark ? Colors.white : const Color(0xFF0F172A);
    final Color inkMuted =
        isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B);
    final Color borderCol =
        isDark ? Colors.white12 : const Color(0xFFE2E8F0);
    final accent = _tileAccent(snap);
    final firstSeg = snap.segments.first;
    final lastSeg = snap.segments.last;
    final rangeStr =
        '${_surahLatin(firstSeg.$1)}:${firstSeg.$2} – ${_surahLatin(lastSeg.$1)}:${lastSeg.$3}';

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: sheetBg,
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
                      color: isDark ? Colors.white24 : const Color(0xFFCBD5E1),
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
                        color: accent.withValues(alpha: isDark ? 0.18 : 0.14),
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
                            style: TextStyle(
                              color: ink,
                              fontSize: 16,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                          Text(
                            rangeStr,
                            style: TextStyle(
                              color: inkMuted,
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Text(
                      snap.info.nameArabic,
                      style: TextStyle(
                        fontFamily: 'AmiriQuran',
                        color: isDark
                            ? const Color(0xFF34D399)
                            : const Color(0xFF059669),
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
                    color: cardBg,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: borderCol),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: _metricCol(
                          isId ? 'Progres Ayat' : 'Ayahs',
                          '${snap.memorizedAyahs}/${snap.totalAyahs} (${snap.percent}%)',
                          ink,
                        ),
                      ),
                      Expanded(
                        child: _metricCol(
                          'Mutqin',
                          snap.avgMutqin > 0 ? '${snap.avgMutqin}%' : '—',
                          isDark
                              ? const Color(0xFFFBBF24)
                              : const Color(0xFFD97706),
                        ),
                      ),
                      Expanded(
                        child: _metricCol(
                          isId ? 'Ujian Juz' : 'Juz Exam',
                          snap.examRecord != null
                              ? '${snap.examRecord!.bestScore}% (${snap.examRecord!.isPassed ? "Lulus" : "Ulang"})'
                              : (isId ? 'Belum' : 'None'),
                          snap.isPassedExam
                              ? (isDark
                                  ? const Color(0xFF34D399)
                                  : const Color(0xFF059669))
                              : inkMuted,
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
                  style: TextStyle(
                    color: inkMuted,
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
                          backgroundColor: chipBg,
                          side: BorderSide(color: borderCol),
                          label: Text(
                            '${_surahLatin(seg.$1)} (${seg.$2}–${seg.$3})',
                            style: TextStyle(
                              color: ink,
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
                    foregroundColor: Colors.white,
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
                          foregroundColor: isDark
                              ? const Color(0xFF38BDF8)
                              : const Color(0xFF0284C7),
                          side: BorderSide(
                            color:
                                const Color(0xFF0EA5E9).withValues(alpha: 0.45),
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
                          foregroundColor: isDark
                              ? const Color(0xFF34D399)
                              : const Color(0xFF059669),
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
                      foregroundColor: isDark
                          ? const Color(0xFFFBBF24)
                          : const Color(0xFFD97706),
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

  Widget _metricCol(
    String label,
    String value,
    Color color, {
    bool onHero = false,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(
            color: onHero
                ? Colors.white.withValues(alpha: 0.80)
                : const Color(0xFF94A3B8),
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

  Widget _legendDot(Color color, String label, {bool isDark = true}) {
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
          style: TextStyle(
            color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF475569),
            fontSize: 10.8,
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    );
  }
}
