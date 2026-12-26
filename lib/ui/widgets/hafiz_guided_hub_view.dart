import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/app_state.dart';
import '../../core/hafiz_guided_session_store.dart';
import '../../core/hafiz_program_service.dart';
import '../../core/hafiz_srs_service.dart';
import '../../core/highlighting_controller.dart';
import 'hafiz_guided_exam_screen.dart';
import 'hafiz_guided_listen_screen.dart';
import 'hafiz_guided_practice_screen.dart';
import 'hafiz_kids_ui.dart';

/// **Beranda Hafalan 3 Langkah (mi-qro Guided Studio — Opsi A)**.
///
/// Clean, approachable 3-step memorization hub designed for all ages:
/// 1. Hero Banner + Total Stars + 1-tap Surah & Block picker.
/// 2. Prominent **"Lanjutkan"** resume card for the active Surah/block.
/// 3. 3 numbered step cards:
///    - **1. Simak & Ikuti** (Word-by-word Qari listening)
///    - **2. Latih Bertahap** (Ziyadah / Murojaah + AI progressive voice reveal)
///    - **3. Uji Setoran AI** (No-text per-ayah exam + Kamu vs Qari comparison)
/// 4. Learning order tip + Quick-Jump chips into **Mode Pro** (Peta 30 Juz,
///    3-Track SRS, 8 Teknik Pro, & Ujian MHQ) so power users have 1-tap access.
class HafizGuidedHubView extends StatefulWidget {
  final HighlightingController controller;
  final void Function(int proTabIndex) onOpenProTab;
  final VoidCallback? onOpenMoreHafalanTools;
  final bool unifiedMode;
  final double bottomPadding;

  const HafizGuidedHubView({
    super.key,
    required this.controller,
    required this.onOpenProTab,
    this.onOpenMoreHafalanTools,
    this.unifiedMode = false,
    this.bottomPadding = 28.0,
  });

  /// Immediately resumes the user's active Surah/block session (used by both
  /// the orange Lanjutkan card and Mi-Hafiz's center glowing Play button).
  static Future<void> resumeActiveSession(
    BuildContext context, {
    required HighlightingController controller,
    required void Function(int proTabIndex) onOpenProTab,
    VoidCallback? onOpenMoreHafalanTools,
  }) async {
    final store = HafizGuidedSessionStore.instance;
    final prog = HafizProgramService.instance;
    await store.ensureLoaded();
    await prog.ensureLoaded();
    if (!context.mounted) return;
    final (s, a1, a2) = store.lastUpdatedAtMs > 0
        ? (store.lastSurah, store.lastStartAyah, store.lastEndAyah)
        : (prog.isEnrolled
            ? (
                prog.todayMission.surah,
                prog.todayMission.startAyah,
                prog.todayMission.endAyah,
              )
            : (store.lastSurah, store.lastStartAyah, store.lastEndAyah));
    HapticFeedback.selectionClick();
    switch (store.lastStepMode) {
      case 'ziyadah':
      case 'murojaah':
        await HafizGuidedPracticeScreen.show(
          context,
          controller: controller,
          surah: s,
          startAyah: a1,
          endAyah: a2,
          mode: store.lastStepMode,
          autoEnterDrill: true,
          onOpenRandomExam: () => onOpenProTab(4),
          onOpenKhatamMap: () => onOpenProTab(1),
          onOpenProDrills: () => onOpenProTab(3),
          onOpenMoreHafalanTools: onOpenMoreHafalanTools,
        );
        break;
      case 'uji':
        await HafizGuidedExamScreen.show(
          context,
          controller: controller,
          surah: s,
          startAyah: a1,
          endAyah: a2,
          onOpenMhqExam: () => onOpenProTab(4),
        );
        break;
      default:
        await HafizGuidedListenScreen.show(
          context,
          controller: controller,
          surah: s,
          startAyah: a1,
          endAyah: a2,
        );
    }
  }

  @override
  State<HafizGuidedHubView> createState() => _HafizGuidedHubViewState();
}

class _HafizGuidedHubViewState extends State<HafizGuidedHubView> {
  final HafizGuidedSessionStore _store = HafizGuidedSessionStore.instance;
  final HafizProgramService _prog = HafizProgramService.instance;
  final HafizSrsService _srs = HafizSrsService.instance;

  @override
  void initState() {
    super.initState();
    unawaited(_store.ensureLoaded());
    unawaited(_prog.ensureLoaded());
    unawaited(_srs.ensureLoaded());
  }

  bool get _isId => AppState.instance.isIndonesian;

  String _surahName(int s) {
    final meta = widget.controller.repository.surahMetadata;
    if (s >= 1 && s <= meta.length) return meta[s - 1].surahNameEn;
    return QuranMetadata.getSurahNameEnglish(s);
  }

  (int surah, int start, int end) _activeBlock() {
    if (_store.lastUpdatedAtMs > 0) {
      return (_store.lastSurah, _store.lastStartAyah, _store.lastEndAyah);
    }
    if (_prog.isEnrolled) {
      final m = _prog.todayMission;
      return (m.surah, m.startAyah, m.endAyah);
    }
    return (_store.lastSurah, _store.lastStartAyah, _store.lastEndAyah);
  }

  Future<void> _resumeActiveStep() async {
    await HafizGuidedHubView.resumeActiveSession(
      context,
      controller: widget.controller,
      onOpenProTab: widget.onOpenProTab,
      onOpenMoreHafalanTools: widget.onOpenMoreHafalanTools,
    );
  }

  Future<void> _showSurahBlockPicker() async {
    final c = AppState.instance.colors;
    final isDark = AppState.instance.isDarkMode;
    final (curS, curA1, _) = _activeBlock();
    int pickedSurah = curS;
    var blocks = HafizGuidedBlock.computeBlocksForSurah(pickedSurah);
    HafizGuidedBlock pickedBlock =
        HafizGuidedBlock.findBlockForAyah(pickedSurah, curA1);

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: c.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            return SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Center(
                      child: Container(
                        width: 40,
                        height: 4,
                        decoration: BoxDecoration(
                          color: c.muted.withValues(alpha: 0.4),
                          borderRadius: BorderRadius.circular(4),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      _isId
                          ? 'Pilih Surat & Blok Hafalan'
                          : 'Choose Surah & Memorization Block',
                      style: TextStyle(
                        color: c.text,
                        fontSize: 16,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      decoration: BoxDecoration(
                        color: isDark
                            ? Colors.white.withValues(alpha: 0.06)
                            : const Color(0xFFF1F5F9),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: DropdownButtonHideUnderline(
                        child: DropdownButton<int>(
                          value: pickedSurah,
                          isExpanded: true,
                          dropdownColor: c.surface,
                          style: TextStyle(
                            color: c.text,
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                          ),
                          items: List.generate(114, (i) {
                            final s = i + 1;
                            return DropdownMenuItem<int>(
                              value: s,
                              child: Text(
                                '$s. ${_surahName(s)} (${QuranMetadata.getSurahNameArabic(s)})',
                                overflow: TextOverflow.ellipsis,
                              ),
                            );
                          }),
                          onChanged: (val) {
                            if (val == null) return;
                            setModalState(() {
                              pickedSurah = val;
                              blocks = HafizGuidedBlock.computeBlocksForSurah(
                                  pickedSurah);
                              pickedBlock = blocks.first;
                            });
                          },
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      _isId
                          ? 'Pilih Blok (${blocks.length} blok tersedia):'
                          : 'Select Block (${blocks.length} blocks):',
                      style: TextStyle(
                        color: c.textSecondary,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 8),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxHeight: 220),
                      child: SingleChildScrollView(
                        child: Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: blocks.map((b) {
                            final selected = b.key == pickedBlock.key;
                            final done = _store.isBlockCompleted(
                                b.surah, b.startAyah, b.endAyah);
                            return InkWell(
                              borderRadius: BorderRadius.circular(12),
                              onTap: () => setModalState(() => pickedBlock = b),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 11, vertical: 8),
                                decoration: BoxDecoration(
                                  color: selected
                                      ? const Color(0xFF0EA5E9)
                                      : done
                                          ? const Color(0xFF10B981).withValues(
                                              alpha: isDark ? 0.2 : 0.12)
                                          : (isDark
                                              ? Colors.white
                                                  .withValues(alpha: 0.06)
                                              : const Color(0xFFF1F5F9)),
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(
                                    color: selected
                                        ? const Color(0xFF0EA5E9)
                                        : done
                                            ? const Color(0xFF10B981)
                                                .withValues(alpha: 0.5)
                                            : c.border.withValues(alpha: 0.25),
                                  ),
                                ),
                                child: Text(
                                  '${done ? "✓ " : ""}${_isId ? "Blok" : "Block"} ${b.blockIndex} (${b.startAyah}–${b.endAyah})',
                                  style: TextStyle(
                                    color: selected ? Colors.white : c.text,
                                    fontSize: 11.8,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                            );
                          }).toList(),
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFF10B981),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16)),
                      ),
                      onPressed: () async {
                        await _store.recordActivity(
                          surah: pickedBlock.surah,
                          startAyah: pickedBlock.startAyah,
                          endAyah: pickedBlock.endAyah,
                          stepMode: 'simak',
                        );
                        if (ctx.mounted) Navigator.of(ctx).pop();
                      },
                      icon: const Icon(Icons.check_rounded, size: 19),
                      label: Text(
                        _isId ? 'Gunakan Blok Ini' : 'Use This Block',
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final app = AppState.instance;
    final c = app.colors;
    final isDark = app.isDarkMode;

    return AnimatedBuilder(
      animation: Listenable.merge([
        _store,
        _prog,
        _srs,
        app.tahfizKidsModeNotifier,
        app.kidsStatsVersionNotifier,
      ]),
      builder: (_, __) {
        final bool isKids = app.isKidsMode;
        final (activeSurah, activeStart, activeEnd) = _activeBlock();
        final blockInfo =
            HafizGuidedBlock.findBlockForAyah(activeSurah, activeStart);
        final doneInSurah = _store.completedBlocksCountForSurah(activeSurah);

        return SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(16, 12, 16, widget.bottomPadding),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (isKids) ...[
                KidsTopStatsRow(isId: _isId),
                const SizedBox(height: 10),
                // ── Toybox Glossy Kids Hero Card ──
                KidsDashedCard(
                  backgroundColor: const Color(0xFFFFFBF0),
                  borderColor: const Color(0xFFFBBF24),
                  outerBorderColor: const Color(0xFFFDE68A),
                  padding: const EdgeInsets.all(15),
                  child: Row(
                    children: [
                      const KidsMascot(
                        type: KidsMascotType.qoriBot,
                        mood: KidsMascotMood.happy,
                        size: 58,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _isId
                                  ? 'Petualangan Hafiz Cilik ✨'
                                  : 'Junior Hafiz Adventure ✨',
                              style: const TextStyle(
                                color: KidsToyboxTheme.inkDark,
                                fontSize: 16.5,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              _isId
                                  ? 'Mainkan 3 langkah seru, kumpulkan bintang & XP!'
                                  : 'Play 3 fun steps, collect stars & XP!',
                              style: const TextStyle(
                                color: KidsToyboxTheme.inkMuted,
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFEF3C7),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: const Color(0xFFFBBF24)),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.star_rounded,
                              color: Color(0xFFF59E0B),
                              size: 16,
                            ),
                            const SizedBox(width: 3),
                            Text(
                              '${_store.totalStars}',
                              style: const TextStyle(
                                color: Color(0xFF92400E),
                                fontSize: 13,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ] else
                // ── 1. Hero Banner (Studio Hafalan · 3 Langkah) ──
                Container(
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [Color(0xFF0EA5E9), Color(0xFF0284C7)],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    borderRadius: BorderRadius.circular(24),
                    boxShadow: [
                      BoxShadow(
                        color: const Color(0xFF0EA5E9).withValues(alpha: 0.28),
                        blurRadius: 16,
                        offset: const Offset(0, 6),
                      ),
                    ],
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 50,
                        height: 50,
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.2),
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: const Icon(
                          Icons.star_rounded,
                          color: Color(0xFFFDE047),
                          size: 32,
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _isId
                                  ? 'Hafalan Terpandu'
                                  : 'Guided Memorization',
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 19,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              _isId
                                  ? '3 langkah menghafal dengan AI — pilih caramu ✨'
                                  : '3 AI-guided steps — choose your pace ✨',
                              style: TextStyle(
                                color: Colors.white.withValues(alpha: 0.92),
                                fontSize: 12.2,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 6),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.2),
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.star_rounded,
                                color: Color(0xFFFDE047), size: 16),
                            const SizedBox(width: 4),
                            Text(
                              '${_store.totalStars}',
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 13,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              const SizedBox(height: 14),

              // ── 2. Prominent "Lanjutkan" Active Block Card ──
              InkWell(
                borderRadius: BorderRadius.circular(24),
                onTap: _resumeActiveStep,
                child: Container(
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [Color(0xFFF97316), Color(0xFFEA580C)],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    borderRadius: BorderRadius.circular(24),
                    boxShadow: [
                      BoxShadow(
                        color: const Color(0xFFEA580C).withValues(alpha: 0.28),
                        blurRadius: 16,
                        offset: const Offset(0, 6),
                      ),
                    ],
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 9, vertical: 3.5),
                                  decoration: BoxDecoration(
                                    color: Colors.white.withValues(alpha: 0.22),
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      const Icon(Icons.refresh_rounded,
                                          color: Colors.white, size: 13),
                                      const SizedBox(width: 4),
                                      Text(
                                        _isId ? 'Lanjutkan' : 'Continue',
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 11.2,
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 8),
                                GestureDetector(
                                  onTap: _showSurahBlockPicker,
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 8, vertical: 3.5),
                                    decoration: BoxDecoration(
                                      color:
                                          Colors.black.withValues(alpha: 0.18),
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                    child: Text(
                                      _isId ? 'Ganti Surat ⌄' : 'Change ⌄',
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 10.8,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            Text(
                              '${_surahName(activeSurah)}  ${QuranMetadata.getSurahNameArabic(activeSurah)}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 20,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              '${_isId ? "Blok" : "Block"} ${blockInfo.blockIndex}/${blockInfo.totalBlocks} (${_isId ? "Ayat" : "Ayah"} $activeStart–$activeEnd) · ${doneInSurah > 0 ? "$doneInSurah ${_isId ? "selesai" : "done"} · " : ""}${_store.lastUpdatedLabel(isId: _isId)}',
                              style: TextStyle(
                                color: Colors.white.withValues(alpha: 0.92),
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            if (widget.unifiedMode) ...[
                              const SizedBox(height: 8),
                              GestureDetector(
                                onTap: () {
                                  HapticFeedback.selectionClick();
                                  widget.onOpenProTab(
                                    _srs.dueTodayCount > 0 ? 2 : 0,
                                  );
                                },
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 9,
                                    vertical: 3.5,
                                  ),
                                  decoration: BoxDecoration(
                                    color:
                                        Colors.black.withValues(alpha: 0.16),
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: Text(
                                    _isId
                                        ? '📅 Program Harian · Muroja\'ah SRS: ${_srs.dueTodayCount}'
                                        : '📅 Daily Program · SRS Due: ${_srs.dueTodayCount}',
                                    style: TextStyle(
                                      color:
                                          Colors.white.withValues(alpha: 0.94),
                                      fontSize: 10.8,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),
                      Container(
                        width: 50,
                        height: 50,
                        decoration: const BoxDecoration(
                          color: Colors.white,
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(
                          Icons.play_arrow_rounded,
                          color: Color(0xFFEA580C),
                          size: 30,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),

              // ── 3. Three Numbered Step Cards ──
              _stepCard(
                stepNumber: 1,
                icon: Icons.headphones_rounded,
                accentColor: const Color(0xFFEAB308),
                title: _isId ? 'Simak & Ikuti' : 'Listen & Follow',
                subtitle: _isId
                    ? 'Dengar murottal dengan sorotan per kata & ikuti bacaannya'
                    : 'Listen to Qari with word-by-word highlight & follow along',
                c: c,
                isDark: isDark,
                onTap: () {
                  HapticFeedback.selectionClick();
                  unawaited(
                    HafizGuidedListenScreen.show(
                      context,
                      controller: widget.controller,
                      surah: activeSurah,
                      startAyah: activeStart,
                      endAyah: activeEnd,
                    ),
                  );
                },
              ),
              const SizedBox(height: 10),
              _stepCard(
                stepNumber: 2,
                icon: Icons.mic_rounded,
                accentColor: const Color(0xFF8B5CF6),
                title: _isId ? 'Latih Bertahap' : 'Progressive Practice',
                subtitle: _isId
                    ? (widget.unifiedMode
                        ? 'Ziyadah, Murojaah, Kitabah, 8 Teknik & Blur AI'
                        : 'Ziyadah & Murojaah — teks terbuka kata demi kata lewat AI')
                    : (widget.unifiedMode
                        ? 'Ziyadah, Murojaah, Writing, 8 Drills & AI Blur'
                        : 'Ziyadah & Murojaah — words reveal aloud via AI'),
                c: c,
                isDark: isDark,
                onTap: () {
                  HapticFeedback.selectionClick();
                  unawaited(
                    HafizGuidedPracticeScreen.show(
                      context,
                      controller: widget.controller,
                      surah: activeSurah,
                      startAyah: activeStart,
                      endAyah: activeEnd,
                      onOpenRandomExam: () => widget.onOpenProTab(4),
                      onOpenKhatamMap: () => widget.onOpenProTab(1),
                      onOpenProDrills: () => widget.onOpenProTab(3),
                      onOpenMoreHafalanTools: widget.onOpenMoreHafalanTools,
                    ),
                  );
                },
              ),
              const SizedBox(height: 10),
              _stepCard(
                stepNumber: 3,
                icon: Icons.auto_stories_rounded,
                accentColor: const Color(0xFF06B6D4),
                title: _isId ? 'Uji Setoran AI' : 'AI Memory Test',
                subtitle: _isId
                    ? (widget.unifiedMode
                        ? 'Uji setoran per ayat, bandingkan vs Qari & Ujian MHQ'
                        : 'Uji tanpa teks per ayat, dinilai AI & bandingkan suara vs Qari')
                    : (widget.unifiedMode
                        ? 'Per-ayah AI test, Qari comparison & MHQ Exam'
                        : 'No-text per-ayah test with AI scoring & Qari comparison'),
                c: c,
                isDark: isDark,
                onTap: () {
                  HapticFeedback.selectionClick();
                  unawaited(
                    HafizGuidedExamScreen.show(
                      context,
                      controller: widget.controller,
                      surah: activeSurah,
                      startAyah: activeStart,
                      endAyah: activeEnd,
                      onOpenMhqExam: () => widget.onOpenProTab(4),
                    ),
                  );
                },
              ),
              const SizedBox(height: 14),

              // ── 4. Gentle Order Tip Banner ──
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
                decoration: BoxDecoration(
                  color: isDark
                      ? const Color(0xFFF59E0B).withValues(alpha: 0.12)
                      : const Color(0xFFFEFCE8),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: const Color(0xFFF59E0B).withValues(alpha: 0.35),
                  ),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(Icons.lightbulb_rounded,
                        size: 18, color: Color(0xFFD97706)),
                    const SizedBox(width: 9),
                    Expanded(
                      child: Text(
                        _isId
                            ? 'Ikuti urutan: simak dulu sampai hafal nadanya, latih bertahap dengan suara AI, lalu uji tanpa teks!'
                            : 'Follow the order: listen until the rhythm sticks, practice aloud with AI, then test from memory!',
                        style: TextStyle(
                          color: isDark
                              ? const Color(0xFFFDE68A)
                              : const Color(0xFF92400E),
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          height: 1.4,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              if (!widget.unifiedMode) ...[
                const SizedBox(height: 18),

                // ── 5. Quick Access Strip to Mode Pro (Preserves ALL Pro Tools!) ──
                Text(
                  _isId
                      ? 'FITUR LANJUTAN (MODE PRO)'
                      : 'ADVANCED TOOLS (PRO MODE)',
                  style: TextStyle(
                    color: c.muted,
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.9,
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _proQuickChip(
                      label: _isId ? '🧭 Program Harian' : '🧭 Daily Program',
                      c: c,
                      isDark: isDark,
                      onTap: () => widget.onOpenProTab(0),
                    ),
                    _proQuickChip(
                      label: _isId ? '🗺️ Peta 30 Juz' : '🗺️ 30-Juz Map',
                      c: c,
                      isDark: isDark,
                      onTap: () => widget.onOpenProTab(1),
                    ),
                    _proQuickChip(
                      label: _isId
                          ? '📅 3-Track SRS (${_srs.dueTodayCount})'
                          : '📅 3-Track SRS (${_srs.dueTodayCount})',
                      c: c,
                      isDark: isDark,
                      onTap: () => widget.onOpenProTab(2),
                    ),
                    _proQuickChip(
                      label: _isId ? '🔁 8 Teknik Pro' : '🔁 8 Pro Drills',
                      c: c,
                      isDark: isDark,
                      onTap: () => widget.onOpenProTab(3),
                    ),
                    _proQuickChip(
                      label: _isId ? '🎯 Ujian MHQ' : '🎯 MHQ Exam',
                      c: c,
                      isDark: isDark,
                      onTap: () => widget.onOpenProTab(4),
                    ),
                    if (widget.onOpenMoreHafalanTools != null)
                      _proQuickChip(
                        label: _isId
                            ? '🧰 Blur, Kitabah & Talqin'
                            : '🧰 Blur, Writing & Talqin',
                        c: c,
                        isDark: isDark,
                        onTap: widget.onOpenMoreHafalanTools!,
                      ),
                  ],
                ),
              ],
            ],
          ),
        );
      },
    );
  }

  Widget _stepCard({
    required int stepNumber,
    required IconData icon,
    required Color accentColor,
    required String title,
    required String subtitle,
    required ThemeColors c,
    required bool isDark,
    required VoidCallback onTap,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(20),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 15),
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF102029) : Colors.white,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: c.border.withValues(alpha: 0.25)),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: isDark ? 0.18 : 0.04),
              blurRadius: 12,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Row(
          children: [
            Stack(
              clipBehavior: Clip.none,
              children: [
                Container(
                  width: 50,
                  height: 50,
                  decoration: BoxDecoration(
                    color: accentColor.withValues(alpha: isDark ? 0.22 : 0.16),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Icon(icon, color: accentColor, size: 26),
                ),
                Positioned(
                  top: -5,
                  left: -5,
                  child: Container(
                    width: 22,
                    height: 22,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: accentColor,
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: isDark ? const Color(0xFF102029) : Colors.white,
                        width: 2,
                      ),
                    ),
                    child: Text(
                      '$stepNumber',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 11,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      color: c.text,
                      fontSize: 15.5,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: TextStyle(
                      color: c.textSecondary,
                      fontSize: 12.1,
                      height: 1.35,
                    ),
                  ),
                ],
              ),
            ),
            Icon(Icons.chevron_right_rounded, color: c.muted, size: 22),
          ],
        ),
      ),
    );
  }

  Widget _proQuickChip({
    required String label,
    required ThemeColors c,
    required bool isDark,
    required VoidCallback onTap,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: () {
        HapticFeedback.selectionClick();
        onTap();
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
        decoration: BoxDecoration(
          color: isDark ? Colors.white.withValues(alpha: 0.06) : Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: c.border.withValues(alpha: 0.3)),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: c.text,
            fontSize: 11.8,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }
}
