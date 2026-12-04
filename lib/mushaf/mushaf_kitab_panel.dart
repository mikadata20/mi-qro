import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:qvp_flutter/qvp_flutter.dart';
import 'package:share_plus/share_plus.dart';
import '../audio/quran_audio_service.dart';
import '../core/app_state.dart';
import '../core/highlighting_controller.dart';
import '../core/mushaf_study_lens_service.dart';
import '../core/quran_translation_service.dart';
import '../ui/widgets/dialogs/dialog_base.dart';

/// Floating Al-Jazeerah style Smart Word Lens bar shown when tapping/playing
/// a word in Study Pen / Tajwid / Color Block mode: shows Arabic + Latin
/// transliteration + word meaning + Tajwid badge + 3x audio loop buttons.
class MushafSmartWordLensCard extends StatelessWidget {
  final VoidCallback? onOpenKitabTap;

  const MushafSmartWordLensCard({
    super.key,
    this.onOpenKitabTap,
  });

  @override
  Widget build(BuildContext context) {
    final lens = MushafStudyLensService.instance;
    final app = AppState.instance;
    final c = app.colors;
    final isDark = app.isDarkMode;
    final isId = app.isIndonesian;

    return ValueListenableBuilder<MushafLensTarget?>(
      valueListenable: lens.activeLensWordNotifier,
      builder: (context, target, _) {
        if (target == null) return const SizedBox.shrink();

        final rule = target.tajwid;
        return Directionality(
          textDirection: TextDirection.ltr,
          child: Container(
            margin: const EdgeInsets.symmetric(horizontal: 10),
            padding: const EdgeInsets.fromLTRB(12, 9, 10, 9),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xF2141E2B) : const Color(0xF8FFFFFF),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(
                color: rule.hasRule
                    ? rule.color.withValues(alpha: 0.55)
                    : c.border.withValues(alpha: 0.65),
                width: 1.2,
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: isDark ? 0.42 : 0.12),
                  blurRadius: 16,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    // Arabic word + coordinate pill
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: (rule.hasRule ? rule.color : c.primary)
                            .withValues(alpha: isDark ? 0.18 : 0.1),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        target.arabicWord,
                        textDirection: TextDirection.rtl,
                        style: TextStyle(
                          fontFamily: 'HafsSmart',
                          fontSize: 21,
                          color: rule.hasRule ? rule.color : c.text,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    // Latin transliteration + word translation
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Flexible(
                                child: Text(
                                  target.transliteration,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontFamily: 'cairo',
                                    fontSize: 13,
                                    fontWeight: FontWeight.w800,
                                    color: c.text,
                                  ),
                                ),
                              ),
                              if (rule.hasRule) ...[
                                const SizedBox(width: 6),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 1.5,
                                  ),
                                  decoration: BoxDecoration(
                                    color: rule.color,
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Text(
                                    '${rule.code} • ${rule.titleId}',
                                    style: const TextStyle(
                                      fontFamily: 'cairo',
                                      fontSize: 9.5,
                                      fontWeight: FontWeight.w800,
                                      color: Colors.white,
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                          Text(
                            target.wordTranslation.isNotEmpty
                                ? '${target.wordTranslation}  (QS ${target.surah}:${target.ayah})'
                                : 'QS ${target.surah}:${target.ayah} • Kata ke-${target.wordIndex1}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontFamily: 'cairo',
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              color: c.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    // Close button
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      icon: Icon(Icons.close_rounded, size: 18, color: c.textSecondary),
                      onPressed: lens.clearLens,
                    ),
                  ],
                ),
                if (rule.hasRule) ...[
                  const SizedBox(height: 5),
                  Text(
                    rule.explanationId,
                    style: TextStyle(
                      fontFamily: 'cairo',
                      fontSize: 10.5,
                      color: rule.color,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
                const SizedBox(height: 7),
                Row(
                  children: [
                    // Word 3x Pen audio button
                    Expanded(
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          foregroundColor: c.primary,
                          side: BorderSide(color: c.primary.withValues(alpha: 0.55)),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                        onPressed: () {
                          unawaited(
                            QuranAudioService.instance.playWordLoop(
                              surah: target.surah,
                              ayah: target.ayah,
                              wordIndex: target.wordIndex1 - 1,
                              repeatCount: 3,
                            ),
                          );
                        },
                        icon: const Icon(Icons.repeat_rounded, size: 15),
                        label: Text(
                          isId ? 'Pen Kata 3x' : 'Word 3x',
                          style: const TextStyle(
                            fontFamily: 'cairo',
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 7),
                    // Verse 3x loop button
                    Expanded(
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          foregroundColor: const Color(0xFF0EA5E9),
                          side: BorderSide(
                            color: const Color(0xFF0EA5E9).withValues(alpha: 0.55),
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                        onPressed: () {
                          unawaited(
                            QuranAudioService.instance.playLoopRange(
                              surah: target.surah,
                              startAyah: target.ayah,
                              endAyah: target.ayah,
                              repeatTotal: 3,
                            ),
                          );
                        },
                        icon: const Icon(Icons.graphic_eq_rounded, size: 15),
                        label: Text(
                          isId ? 'Pen Ayat 3x' : 'Ayah 3x',
                          style: const TextStyle(
                            fontFamily: 'cairo',
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 7),
                    // Open Kitab panel for full page view
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                      onPressed: () {
                        if (onOpenKitabTap != null) {
                          onOpenKitabTap!();
                        } else {
                          lens.setKitabPanelOpen(true);
                        }
                      },
                      icon: const Icon(Icons.menu_book_rounded, size: 15),
                      label: Text(
                        isId ? 'Kitab' : 'Study',
                        style: const TextStyle(
                          fontFamily: 'cairo',
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Complete Al-Qosbah / Al-Jazeerah Study Mushaf Companion Panel:
/// - K1..K4 Memorization Color Blocks + "Awalan Ayat" hiding mask & checklist
/// - Page Word-by-Word Latin Transliteration, Translation, and Full Verse Translations
/// - Scannable Page Audio QR Code + Deep Link sharing
class MushafKitabSidePanel extends StatefulWidget {
  final QvpPage? page;
  final int pageNumber;
  final HighlightingController controller;
  final bool isModalSheet;
  final VoidCallback? onClose;

  const MushafKitabSidePanel({
    super.key,
    required this.page,
    required this.pageNumber,
    required this.controller,
    this.isModalSheet = false,
    this.onClose,
  });

  static Future<void> showSheet(
    BuildContext context, {
    required QvpPage? page,
    required int pageNumber,
    required HighlightingController controller,
  }) {
    return showAdaptiveModalSheet<void>(
      context: context,
      clipRadius: 24,
      builder: (_) => SizedBox(
        height: MediaQuery.of(context).size.height * 0.86,
        child: MushafKitabSidePanel(
          page: page,
          pageNumber: pageNumber,
          controller: controller,
          isModalSheet: true,
          onClose: () => Navigator.of(context).pop(),
        ),
      ),
    );
  }

  @override
  State<MushafKitabSidePanel> createState() => _MushafKitabSidePanelState();
}

class _MushafKitabSidePanelState extends State<MushafKitabSidePanel> {
  int _tabIndex = 0; // 0: Blok Hafalan, 1: Terjemah & Per-Kata, 2: QR & Tajwid

  @override
  void initState() {
    super.initState();
    unawaited(MushafStudyLensService.instance.fetchPageStudyData(widget.pageNumber));
  }

  @override
  void didUpdateWidget(MushafKitabSidePanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.pageNumber != widget.pageNumber) {
      unawaited(MushafStudyLensService.instance.fetchPageStudyData(widget.pageNumber));
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = AppState.instance;
    final c = app.colors;
    final isDark = app.isDarkMode;
    final lens = MushafStudyLensService.instance;

    return Directionality(
      textDirection: TextDirection.ltr,
      child: Container(
        decoration: BoxDecoration(
          color: c.surface,
          borderRadius: widget.isModalSheet
              ? DialogTokens.modalBorderRadius(context, 24)
              : BorderRadius.circular(14),
          border: Border.all(color: c.border.withValues(alpha: 0.45)),
        ),
        child: Column(
          children: [
            // Header + Toggle Pills
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 10, 8),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(7),
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: [Color(0xFF10B981), Color(0xFF0EA5E9)],
                      ),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(
                      Icons.auto_stories_rounded,
                      color: Colors.white,
                      size: 18,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Kitab Belajar • Hal. ${widget.pageNumber}',
                          style: TextStyle(
                            fontFamily: 'cairo',
                            fontSize: 14,
                            fontWeight: FontWeight.w800,
                            color: c.text,
                          ),
                        ),
                        Text(
                          'Blok Hafalan, Pen 3x, Per-Kata & QR Audio',
                          style: TextStyle(
                            fontFamily: 'cairo',
                            fontSize: 10.5,
                            color: c.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (widget.onClose != null)
                    IconButton(
                      onPressed: widget.onClose,
                      icon: Icon(Icons.close_rounded, color: c.textSecondary),
                    ),
                ],
              ),
            ),

            // Feature Switches (Blok Warna | Tajwid Warna | Mode Pen 3x)
            ListenableBuilder(
              listenable: Listenable.merge([
                lens.showColorBlocksNotifier,
                lens.showTajwidColorsNotifier,
                lens.penModeEnabledNotifier,
              ]),
              builder: (context, _) {
                return Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Row(
                    children: [
                      _KitabSwitchChip(
                        label: 'Blok Warna',
                        icon: Icons.view_agenda_rounded,
                        active: lens.showColorBlocks,
                        color: const Color(0xFF10B981),
                        c: c,
                        isDark: isDark,
                        onTap: () => unawaited(lens.setShowColorBlocks(!lens.showColorBlocks)),
                      ),
                      const SizedBox(width: 6),
                      _KitabSwitchChip(
                        label: 'Tajwid Warna',
                        icon: Icons.palette_rounded,
                        active: lens.showTajwidColors,
                        color: const Color(0xFFEA580C),
                        c: c,
                        isDark: isDark,
                        onTap: () => unawaited(lens.setShowTajwidColors(!lens.showTajwidColors)),
                      ),
                      const SizedBox(width: 6),
                      _KitabSwitchChip(
                        label: 'Pen 3x',
                        icon: Icons.touch_app_rounded,
                        active: lens.penModeEnabled,
                        color: const Color(0xFF0EA5E9),
                        c: c,
                        isDark: isDark,
                        onTap: () => unawaited(lens.setPenModeEnabled(!lens.penModeEnabled)),
                      ),
                    ],
                  ),
                );
              },
            ),
            const SizedBox(height: 8),

            // 3 Tabs
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Container(
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(
                  color: c.bg,
                  borderRadius: BorderRadius.circular(11),
                  border: Border.all(color: c.border.withValues(alpha: 0.4)),
                ),
                child: Row(
                  children: [
                    _SubTabButton(
                      label: 'Blok Hafalan',
                      active: _tabIndex == 0,
                      c: c,
                      isDark: isDark,
                      onTap: () => setState(() => _tabIndex = 0),
                    ),
                    _SubTabButton(
                      label: 'Terjemah & Kata',
                      active: _tabIndex == 1,
                      c: c,
                      isDark: isDark,
                      onTap: () => setState(() => _tabIndex = 1),
                    ),
                    _SubTabButton(
                      label: 'QR & Kode',
                      active: _tabIndex == 2,
                      c: c,
                      isDark: isDark,
                      onTap: () => setState(() => _tabIndex = 2),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 8),

            // Active tab body
            Expanded(
              child: switch (_tabIndex) {
                0 => _buildBlocksTab(c, isDark, lens),
                1 => _buildPerWordAndTranslationTab(c, isDark, lens),
                _ => _buildQrAndTajwidLegendTab(c, isDark),
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBlocksTab(
    ThemeColors c,
    bool isDark,
    MushafStudyLensService lens,
  ) {
    final page = widget.page;
    if (page == null || page.isDisposed) {
      return Center(
        child: Text(
          'Memuat halaman Mushaf...',
          style: TextStyle(fontFamily: 'cairo', color: c.textSecondary),
        ),
      );
    }

    return ListenableBuilder(
      listenable: Listenable.merge([
        lens.concealedBlocksRevision,
        lens.showColorBlocksNotifier,
      ]),
      builder: (context, _) {
        final blocks = MushafStudyLensService.buildBlocksForPage(page);
        if (blocks.isEmpty) {
          return Center(
            child: Text(
              'Tidak ada blok ayat pada halaman ini.',
              style: TextStyle(fontFamily: 'cairo', color: c.textSecondary),
            ),
          );
        }

        return ListView.separated(
          padding: const EdgeInsets.fromLTRB(12, 4, 12, 14),
          itemCount: blocks.length + 1,
          separatorBuilder: (_, __) => const SizedBox(height: 8),
          itemBuilder: (context, idx) {
            if (idx == 0) {
              return Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: c.bg,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: c.border.withValues(alpha: 0.45)),
                ),
                child: Row(
                  children: [
                    Icon(Icons.visibility_off_rounded, size: 16, color: c.primary),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Ketuk Tutup Blok untuk menyembunyikan isi blok & menyisakan Awalan Ayat saja.',
                        style: TextStyle(
                          fontFamily: 'cairo',
                          fontSize: 11,
                          color: c.textSecondary,
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: () => lens.revealAllBlocksOnPage(widget.pageNumber),
                      child: const Text(
                        'Buka Semua',
                        style: TextStyle(fontFamily: 'cairo', fontSize: 11, fontWeight: FontWeight.w700),
                      ),
                    ),
                  ],
                ),
              );
            }

            final blk = blocks[idx - 1];
            final bool concealed =
                lens.isBlockConcealed(widget.pageNumber, blk.blockIndex);
            final bool memorized =
                lens.isBlockMemorized(widget.pageNumber, blk.blockIndex);

            return Container(
              decoration: BoxDecoration(
                color: blk.color.withValues(alpha: isDark ? 0.12 : 0.06),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: blk.color.withValues(alpha: concealed ? 0.85 : 0.45),
                  width: concealed ? 1.5 : 1.0,
                ),
              ),
              padding: const EdgeInsets.all(10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: blk.color,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          '${blk.code} • Baris ${blk.lineNumbers.first}-${blk.lineNumbers.last}',
                          style: const TextStyle(
                            fontFamily: 'cairo',
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            color: Colors.white,
                          ),
                        ),
                      ),
                      const Spacer(),
                      // Play 3x block loop
                      IconButton(
                        tooltip: 'Putar Blok 3x',
                        visualDensity: VisualDensity.compact,
                        onPressed: blk.ayahStarters.isEmpty
                            ? null
                            : () {
                                final first = blk.ayahStarters.first;
                                final last = blk.ayahStarters.last;
                                final endAyah =
                                    last.surah == first.surah ? last.ayah : first.ayah;
                                unawaited(
                                  QuranAudioService.instance.playLoopRange(
                                    surah: first.surah,
                                    startAyah: first.ayah,
                                    endAyah: endAyah,
                                    repeatTotal: 3,
                                  ),
                                );
                              },
                        icon: Icon(Icons.repeat_rounded, size: 18, color: blk.color),
                      ),
                      // Conceal block leaving only Awalan Ayat
                      IconButton(
                        tooltip: concealed ? 'Buka Blok' : 'Tutup Isi Blok (Tes Hafalan)',
                        visualDensity: VisualDensity.compact,
                        onPressed: () =>
                            lens.toggleBlockConcealed(widget.pageNumber, blk.blockIndex),
                        icon: Icon(
                          concealed
                              ? Icons.visibility_rounded
                              : Icons.visibility_off_rounded,
                          size: 18,
                          color: concealed ? const Color(0xFFEF4444) : c.textSecondary,
                        ),
                      ),
                      // Memorized check
                      IconButton(
                        tooltip: 'Tandai Blok Hafal',
                        visualDensity: VisualDensity.compact,
                        onPressed: () => unawaited(
                          lens.toggleBlockMemorized(widget.pageNumber, blk.blockIndex),
                        ),
                        icon: Icon(
                          memorized
                              ? Icons.check_box_rounded
                              : Icons.check_box_outline_blank_rounded,
                          size: 18,
                          color: memorized ? blk.color : c.textSecondary,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Awalan Ayat:',
                    style: TextStyle(
                      fontFamily: 'cairo',
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                      color: c.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 4),
                  for (final starter in blk.ayahStarters)
                    InkWell(
                      borderRadius: BorderRadius.circular(8),
                      onTap: () {
                        widget.controller.setManualAyah(starter.surah, starter.ayah);
                        unawaited(
                          QuranAudioService.instance.play(
                            surah: starter.surah,
                            ayah: starter.ayah,
                            continuous: false,
                          ),
                        );
                      },
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 3, horizontal: 4),
                        child: Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                              decoration: BoxDecoration(
                                color: blk.color.withValues(alpha: 0.16),
                                borderRadius: BorderRadius.circular(5),
                              ),
                              child: Text(
                                '${starter.surah}:${starter.ayah}',
                                style: TextStyle(
                                  fontFamily: 'cairo',
                                  fontSize: 10,
                                  fontWeight: FontWeight.w800,
                                  color: blk.color,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                starter.arabicStarter,
                                textDirection: TextDirection.rtl,
                                style: TextStyle(
                                  fontFamily: 'HafsSmart',
                                  fontSize: 17,
                                  color: c.text,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildPerWordAndTranslationTab(
    ThemeColors c,
    bool isDark,
    MushafStudyLensService lens,
  ) {
    final page = widget.page;
    return ListenableBuilder(
      listenable: lens.pageDataRevision,
      builder: (context, _) {
        final pageData = lens.getCachedPageStudyData(widget.pageNumber);
        if (page == null || page.isDisposed) {
          return const Center(child: CircularProgressIndicator());
        }

        // Group words on this page by (surah, ayah)
        final Map<(int, int), List<QvpWordInfo>> grouped = {};
        for (final w in page.words) {
          (grouped[(w.surah, w.ayah)] ??= []).add(w);
        }
        final entries = grouped.entries.toList(growable: false);

        return ListView.separated(
          padding: const EdgeInsets.fromLTRB(12, 4, 12, 16),
          itemCount: entries.length,
          separatorBuilder: (_, __) => const SizedBox(height: 10),
          itemBuilder: (context, i) {
            final coord = entries[i].key;
            final words = entries[i].value;
            final ayahTrans = pageData?.ayahTranslations['${coord.$1}:${coord.$2}'];

            return Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: c.bg,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: c.border.withValues(alpha: 0.45)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                        decoration: BoxDecoration(
                          color: c.primary.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          '${QuranMetadata.getSurahNameEnglish(coord.$1)} : ${coord.$2}',
                          style: TextStyle(
                            fontFamily: 'cairo',
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            color: c.primary,
                          ),
                        ),
                      ),
                      const Spacer(),
                      TextButton.icon(
                        style: TextButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                          minimumSize: Size.zero,
                        ),
                        onPressed: () => unawaited(
                          QuranAudioService.instance.playLoopRange(
                            surah: coord.$1,
                            startAyah: coord.$2,
                            endAyah: coord.$2,
                            repeatTotal: 3,
                          ),
                        ),
                        icon: Icon(Icons.repeat_rounded, size: 15, color: c.primary),
                        label: Text(
                          'Pen 3x',
                          style: TextStyle(
                            fontFamily: 'cairo',
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: c.primary,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  // Al-Jazeerah style per-word RTL blocks (Arabic + Latin + Meaning + Tajwid)
                  Directionality(
                    textDirection: TextDirection.rtl,
                    child: Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (int wi = 0; wi < words.length; wi++)
                          _buildWordGlossTile(
                            word: words[wi],
                            nextWord: wi + 1 < words.length ? words[wi + 1] : null,
                            gloss: pageData?.wordsByKey[words[wi].wordKey],
                            c: c,
                            isDark: isDark,
                            lens: lens,
                          ),
                      ],
                    ),
                  ),
                  if (ayahTrans != null && ayahTrans.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: c.surface,
                        borderRadius: BorderRadius.circular(9),
                      ),
                      child: Text(
                        ayahTrans,
                        style: TextStyle(
                          fontFamily: 'cairo',
                          fontSize: 11.5,
                          height: 1.45,
                          color: c.text,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildWordGlossTile({
    required QvpWordInfo word,
    required QvpWordInfo? nextWord,
    required MushafWordGloss? gloss,
    required ThemeColors c,
    required bool isDark,
    required MushafStudyLensService lens,
  }) {
    final rule = MushafTajwidAndLatinAnalyzer.analyzeWord(
      word.text,
      nextArabicWord: nextWord?.text,
    );
    final latin = (gloss != null && gloss.transliteration.isNotEmpty)
        ? gloss.transliteration
        : MushafTajwidAndLatinAnalyzer.transliterateUthmaniWord(word.text);
    final meaning = gloss?.translation ?? '';

    return InkWell(
      borderRadius: BorderRadius.circular(9),
      onTap: () {
        lens.inspectWord(
          page: widget.pageNumber,
          surah: word.surah,
          ayah: word.ayah,
          wordIndex1: word.word,
          arabicWord: word.text,
          nextArabicWord: nextWord?.text,
        );
        unawaited(
          QuranAudioService.instance.playWordLoop(
            surah: word.surah,
            ayah: word.ayah,
            wordIndex: word.word - 1,
            repeatCount: lens.penModeEnabled ? 3 : 1,
          ),
        );
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
        decoration: BoxDecoration(
          color: rule.hasRule
              ? rule.color.withValues(alpha: isDark ? 0.14 : 0.08)
              : c.surface,
          borderRadius: BorderRadius.circular(9),
          border: Border.all(
            color: rule.hasRule
                ? rule.color.withValues(alpha: 0.45)
                : c.border.withValues(alpha: 0.35),
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (rule.hasRule)
                  Container(
                    margin: const EdgeInsets.only(left: 4),
                    padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 0.5),
                    decoration: BoxDecoration(
                      color: rule.color,
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(
                      rule.code,
                      style: const TextStyle(
                        fontSize: 8.5,
                        fontWeight: FontWeight.w800,
                        color: Colors.white,
                      ),
                    ),
                  ),
                Text(
                  word.text,
                  style: TextStyle(
                    fontFamily: 'HafsSmart',
                    fontSize: 18,
                    color: rule.hasRule ? rule.color : c.text,
                  ),
                ),
              ],
            ),
            Text(
              latin,
              textDirection: TextDirection.ltr,
              style: TextStyle(
                fontFamily: 'cairo',
                fontSize: 10,
                fontWeight: FontWeight.w700,
                color: c.primary,
              ),
            ),
            if (meaning.isNotEmpty)
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 96),
                child: Text(
                  meaning,
                  textDirection: TextDirection.ltr,
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: 'cairo',
                    fontSize: 9.5,
                    color: c.textSecondary,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildQrAndTajwidLegendTab(ThemeColors c, bool isDark) {
    final firstWord = (widget.page != null && widget.page!.words.isNotEmpty)
        ? widget.page!.words.first
        : null;
    final qrUrl = MushafStudyLensService.buildPageQrUrl(
      widget.pageNumber,
      surah: firstWord?.surah,
      ayah: firstWord?.ayah,
    );

    const legendItems = [
      ('Gh', 'Ghunnah (2 Harakat)', 'Mim / Nun bertasydid (نّ / مّ)', MushafTajwidAndLatinAnalyzer.ghunnahColor),
      ('Ik', 'Ikhfa Haqiqi / Syafawi', 'Samarkan dengung 2 harakat', MushafTajwidAndLatinAnalyzer.ikhfaColor),
      ('Idg', 'Idgham (Bighunnah / Bilaghunnah)', 'Peleburan bunyi huruf', MushafTajwidAndLatinAnalyzer.idghamColor),
      ('Iq', 'Iqlab (2 Harakat)', 'Nun mati/tanwin bertemu Ba', MushafTajwidAndLatinAnalyzer.iqlabColor),
      ('Ql', 'Qalqalah (Sughra / Kubra)', 'Pantulan huruf ق ط ب ج د', MushafTajwidAndLatinAnalyzer.qalqalahColor),
      ('Md', 'Mad Wajib / Jaiz / Lazim', 'Bacaan panjang 4–6 harakat', MushafTajwidAndLatinAnalyzer.madColor),
    ];

    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 16),
      children: [
        // Page Audio QR card (matching printed Mushaf corner QR)
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: c.bg,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: c.border.withValues(alpha: 0.45)),
          ),
          child: Column(
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(6),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: c.border.withValues(alpha: 0.3)),
                    ),
                    child: QrImageView(
                      data: qrUrl,
                      version: QrVersions.auto,
                      size: 96,
                      backgroundColor: Colors.white,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'QR Audio Halaman ${widget.pageNumber}',
                          style: TextStyle(
                            fontFamily: 'cairo',
                            fontSize: 13.5,
                            fontWeight: FontWeight.w800,
                            color: c.text,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          'Scan dari HP lain untuk langsung membuka halaman ini dan mendengar Murottal pelafalan yang benar.',
                          style: TextStyle(
                            fontFamily: 'cairo',
                            fontSize: 11,
                            color: c.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () {
                        Clipboard.setData(ClipboardData(text: qrUrl));
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text('Tautan halaman disalin!'),
                            duration: Duration(seconds: 2),
                          ),
                        );
                      },
                      icon: const Icon(Icons.copy_rounded, size: 15),
                      label: const Text(
                        'Salin Link',
                        style: TextStyle(fontFamily: 'cairo', fontSize: 11.5, fontWeight: FontWeight.w700),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: c.primary,
                        foregroundColor: Colors.white,
                      ),
                      onPressed: () {
                        unawaited(SharePlus.instance.share(ShareParams(text: qrUrl)));
                      },
                      icon: const Icon(Icons.share_rounded, size: 15),
                      label: const Text(
                        'Bagikan QR Link',
                        style: TextStyle(fontFamily: 'cairo', fontSize: 11.5, fontWeight: FontWeight.w700),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),

        // Tajwid Guide Legend
        Text(
          'Panduan Kode & Warna Tajwid Mushaf',
          style: TextStyle(
            fontFamily: 'cairo',
            fontSize: 12.5,
            fontWeight: FontWeight.w800,
            color: c.text,
          ),
        ),
        const SizedBox(height: 6),
        for (final item in legendItems)
          Container(
            margin: const EdgeInsets.only(bottom: 6),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            decoration: BoxDecoration(
              color: c.bg,
              borderRadius: BorderRadius.circular(11),
              border: Border.all(color: item.$4.withValues(alpha: 0.35)),
            ),
            child: Row(
              children: [
                Container(
                  width: 34,
                  padding: const EdgeInsets.symmetric(vertical: 3),
                  decoration: BoxDecoration(
                    color: item.$4,
                    borderRadius: BorderRadius.circular(7),
                  ),
                  child: Text(
                    item.$1,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w900,
                      color: Colors.white,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item.$2,
                        style: TextStyle(
                          fontFamily: 'cairo',
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          color: c.text,
                        ),
                      ),
                      Text(
                        item.$3,
                        style: TextStyle(
                          fontFamily: 'cairo',
                          fontSize: 10.5,
                          color: c.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _KitabSwitchChip extends StatelessWidget {
  final String label;
  final IconData icon;
  final bool active;
  final Color color;
  final ThemeColors c;
  final bool isDark;
  final VoidCallback onTap;

  const _KitabSwitchChip({
    required this.label,
    required this.icon,
    required this.active,
    required this.color,
    required this.c,
    required this.isDark,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
          decoration: BoxDecoration(
            color: active ? color.withValues(alpha: isDark ? 0.25 : 0.14) : c.bg,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: active ? color : c.border.withValues(alpha: 0.45),
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 13.5, color: active ? color : c.textSecondary),
              const SizedBox(width: 4),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: 'cairo',
                    fontSize: 10.5,
                    fontWeight: active ? FontWeight.w800 : FontWeight.w600,
                    color: active ? color : c.textSecondary,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SubTabButton extends StatelessWidget {
  final String label;
  final bool active;
  final ThemeColors c;
  final bool isDark;
  final VoidCallback onTap;

  const _SubTabButton({
    required this.label,
    required this.active,
    required this.c,
    required this.isDark,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 6),
          decoration: BoxDecoration(
            color: active
                ? c.primary.withValues(alpha: isDark ? 0.24 : 0.14)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Text(
            label,
            textAlign: TextAlign.center,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontFamily: 'cairo',
              fontSize: 11,
              fontWeight: active ? FontWeight.w800 : FontWeight.w600,
              color: active ? c.primary : c.textSecondary,
            ),
          ),
        ),
      ),
    );
  }
}
