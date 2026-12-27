import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../audio/quran_audio_service.dart';
import '../core/app_state.dart';
import '../core/highlighting_controller.dart';
import '../core/mushaf_study_lens_service.dart';
import '../core/platform_utils.dart';
import '../core/quran_study_service.dart';
import '../iqro/iqro_audio_service.dart';
import '../ui/widgets/hafiz_kids_ui.dart';
import 'mushaf_provider.dart';

/// Toybox Glossy Parchment Frame wrapping the Mushaf page in Kids Mode.
///
/// Renders a warm cream storybook parchment card with soft caramel-gold borders
/// and playful pastel sparkles/leaves along the edges while keeping the Mushaf
/// page canvas completely unobstructed and fast to repaint.
class MushafKidsParchmentFrame extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry margin;

  const MushafKidsParchmentFrame({
    super.key,
    required this.child,
    this.margin = const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: margin,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Container(
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Color(0xFFFFFDF6),
                  Color(0xFFFEF9EB),
                ],
              ),
              borderRadius: BorderRadius.circular(22),
              border: Border.all(
                color: const Color(0xFFE7C78A),
                width: 2.0,
              ),
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFF0284C7).withValues(alpha: 0.13),
                  blurRadius: 18,
                  offset: const Offset(0, 8),
                ),
                const BoxShadow(
                  color: Color(0x66FFF4D6),
                  blurRadius: 0,
                  spreadRadius: 2.0,
                ),
              ],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(20),
              child: child,
            ),
          ),
          // Subtle non-interactive Toybox sparkles & corner leaves
          const Positioned.fill(
            child: IgnorePointer(
              child: RepaintBoundary(
                child: CustomPaint(
                  painter: _ParchmentCornerDecorPainter(),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ParchmentCornerDecorPainter extends CustomPainter {
  const _ParchmentCornerDecorPainter();

  @override
  void paint(Canvas canvas, Size size) {
    // Soft inner frame line
    final innerRect = RRect.fromRectAndRadius(
      Rect.fromLTWH(5, 5, size.width - 10, size.height - 10),
      const Radius.circular(16),
    );
    canvas.drawRRect(
      innerRect,
      Paint()
        ..color = const Color(0xFFF3D9A4).withValues(alpha: 0.55)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0,
    );

    // Cute pastel sparkles at corners & mid-edges
    _drawStar(canvas, const Offset(16, -2), 6.5, const Color(0xFFFBBF24));
    _drawStar(canvas, Offset(size.width - 28, -3), 5.5, const Color(0xFFF472B6));
    _drawStar(canvas, Offset(-2, size.height * 0.34), 4.5, const Color(0xFFFACC15));
    _drawStar(canvas, Offset(size.width + 2, size.height * 0.58), 4.5, const Color(0xFF38BDF8));

    // Tiny green leaves peeking at top-right & bottom-left
    _drawLeaf(canvas, Offset(size.width - 10, 42), -0.4, const Color(0xFF86EFAC));
    _drawLeaf(canvas, Offset(size.width - 6, 54), 0.3, const Color(0xFF4ADE80));
    _drawLeaf(canvas, Offset(8, size.height - 52), 2.5, const Color(0xFF86EFAC));
    _drawLeaf(canvas, Offset(4, size.height - 38), 3.1, const Color(0xFF4ADE80));
  }

  void _drawStar(Canvas canvas, Offset c, double r, Color color) {
    final path = Path();
    for (int i = 0; i < 8; i++) {
      final angle = (i * math.pi) / 4 - math.pi / 2;
      final rad = i.isEven ? r : r * 0.38;
      final x = c.dx + math.cos(angle) * rad;
      final y = c.dy + math.sin(angle) * rad;
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    path.close();
    canvas.drawPath(path, Paint()..color = color);
  }

  void _drawLeaf(Canvas canvas, Offset pos, double rot, Color color) {
    canvas.save();
    canvas.translate(pos.dx, pos.dy);
    canvas.rotate(rot);
    final path = Path()
      ..moveTo(0, 0)
      ..quadraticBezierTo(6, -5, 11, 0)
      ..quadraticBezierTo(6, 5, 0, 0);
    canvas.drawPath(path, Paint()..color = color.withValues(alpha: 0.78));
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _ParchmentCornerDecorPainter oldDelegate) =>
      false;
}

/// Toybox Glossy 2-row Top Bar for Mushaf Kids Mode.
///
/// Row 1: Glossy Surah + Juz/Page selector pill on the left, live XP & Level
/// badges on the right (tapping XP/Level opens [KidsModeSwitchSheet]).
/// Row 2: Compact pastel quick-action pills: `Tandai`, `Selesai`, `Kitab`
/// (plus optional 2-page toggle on tablets/foldables).
class MushafKidsHeaderBar extends StatelessWidget {
  final HighlightingController controller;
  final int fallbackPage;
  final bool canToggleTwoPage;
  final bool isTwoPageActive;
  final VoidCallback? onOpenNavigatorTap;
  final VoidCallback? onOpenBookmarksTap;
  final VoidCallback? onToggleKitabTap;

  const MushafKidsHeaderBar({
    super.key,
    required this.controller,
    required this.fallbackPage,
    this.canToggleTwoPage = false,
    this.isTwoPageActive = false,
    this.onOpenNavigatorTap,
    this.onOpenBookmarksTap,
    this.onToggleKitabTap,
  });

  @override
  Widget build(BuildContext context) {
    final app = AppState.instance;
    final study = QuranStudyService.instance;
    final lens = MushafStudyLensService.instance;
    final bool isId = app.isIndonesian;

    return ListenableBuilder(
      listenable: Listenable.merge([
        app.currentMushafPage,
        app.kidsStatsVersionNotifier,
        controller.activeAyah,
        study.bookmarksRevision,
        study.khatamRevision,
        lens.showColorBlocksNotifier,
        lens.showTajwidColorsNotifier,
        lens.penModeEnabledNotifier,
        lens.kitabPanelOpenNotifier,
      ]),
      builder: (context, _) {
        final int page = QuranMetadata.clampPage(
          app.currentMushafPage.value > 0
              ? app.currentMushafPage.value
              : fallbackPage,
        );
        final int juz = MushafProvider.instance.getJuzForPage(page);
        final first = MushafProvider.instance.getFirstAyahOnPage(page);
        final int domSurah = first?.$1 ??
            (controller.targetSurah > 0 ? controller.targetSurah : app.lastSurah);
        final String surahName = app.isArabic
            ? QuranMetadata.getSurahNameArabic(domSurah)
            : QuranMetadata.getSurahNameEnglish(domSurah);

        final bool isPinnedHere = study.isPagePinned(page);
        final bool isReadHere = study.isPageRead(page);
        final bool anyStudyActive = lens.kitabPanelOpen ||
            lens.showColorBlocks ||
            lens.showTajwidColors ||
            lens.penModeEnabled;

        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Row 1: Surah Pill (left) + XP & Level Pills (right)
            Row(
              children: [
                Flexible(
                  child: GestureDetector(
                    key: const ValueKey('mushaf_kids_surah_pill'),
                    onTap: () {
                      HapticFeedback.selectionClick();
                      onOpenNavigatorTap?.call();
                    },
                    child: Container(
                      padding: const EdgeInsets.fromLTRB(7, 5, 10, 5),
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [Colors.white, Color(0xFFF0F9FF)],
                        ),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color: const Color(0xFFBAE6FD),
                          width: 1.6,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: const Color(0xFF0284C7)
                                .withValues(alpha: 0.14),
                            blurRadius: 8,
                            offset: const Offset(0, 3),
                          ),
                        ],
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          // Mini green Mushaf book badge
                          Container(
                            width: 28,
                            height: 28,
                            decoration: BoxDecoration(
                              gradient: const LinearGradient(
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                                colors: [Color(0xFF34D399), Color(0xFF047857)],
                              ),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                color: const Color(0xFFFDE68A),
                                width: 1.2,
                              ),
                            ),
                            child: const Icon(
                              Icons.menu_book_rounded,
                              size: 16,
                              color: Color(0xFFFEF3C7),
                            ),
                          ),
                          const SizedBox(width: 7),
                          Flexible(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  surahName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: KidsToyboxTheme.inkDark,
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w900,
                                    height: 1.1,
                                  ),
                                ),
                                Text(
                                  'Juz $juz • $page/604',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: KidsToyboxTheme.inkMuted,
                                    fontSize: 10.0,
                                    fontWeight: FontWeight.w800,
                                    height: 1.15,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (onOpenNavigatorTap != null) ...[
                            const SizedBox(width: 3),
                            const Icon(
                              Icons.keyboard_arrow_down_rounded,
                              size: 17,
                              color: Color(0xFF0284C7),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                // XP Pill
                GestureDetector(
                  key: const ValueKey('mushaf_kids_xp_pill'),
                  onTap: () {
                    HapticFeedback.selectionClick();
                    KidsModeSwitchSheet.show(context);
                  },
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Color(0xFFFFFBEB), Color(0xFFFEF3C7)],
                      ),
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(
                        color: const Color(0xFFFBBF24),
                        width: 1.5,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color:
                              const Color(0xFFD97706).withValues(alpha: 0.16),
                          blurRadius: 6,
                          offset: const Offset(0, 2),
                        ),
                      ],
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.star_rounded,
                          size: 15,
                          color: Color(0xFFF59E0B),
                        ),
                        const SizedBox(width: 3),
                        Text(
                          '${app.kidsXp} XP',
                          style: const TextStyle(
                            color: Color(0xFF92400E),
                            fontSize: 11.2,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 5),
                // Level Pill (1-tap Kids/Pro Switcher)
                Tooltip(
                  message: isId
                      ? 'Ketuk untuk lihat piala atau ganti ke Mode Pro'
                      : 'Tap for trophies or switch to Pro Mode',
                  child: GestureDetector(
                    key: const ValueKey('mushaf_kids_level_pill'),
                    onTap: () {
                      HapticFeedback.selectionClick();
                      KidsModeSwitchSheet.show(context);
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 9, vertical: 6),
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [Colors.white, Color(0xFFE0F2FE)],
                        ),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                          color: const Color(0xFF7DD3FC),
                          width: 1.5,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: const Color(0xFF0284C7)
                                .withValues(alpha: 0.14),
                            blurRadius: 6,
                            offset: const Offset(0, 2),
                          ),
                        ],
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.emoji_events_rounded,
                            size: 14.5,
                            color: Color(0xFFD97706),
                          ),
                          const SizedBox(width: 3),
                          Text(
                            'Lv ${app.kidsLevel}',
                            style: const TextStyle(
                              color: KidsToyboxTheme.inkDark,
                              fontSize: 11.2,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),

            const SizedBox(height: 5),

            // Row 2: Compact pastel action pills (Tandai, Selesai, Kitab, 2-Hal)
            Align(
              alignment: Alignment.centerRight,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerRight,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Tandai (Bookmark pin)
                    _KidsMiniActionPill(
                      key: const ValueKey('mushaf_kids_tandai_pill'),
                      icon: Icons.bookmark_rounded,
                      label: isId ? 'Tandai' : 'Pin',
                      bgTop: isPinnedHere
                          ? const Color(0xFFFEF3C7)
                          : const Color(0xFFF3E8FF),
                      bgBottom: isPinnedHere
                          ? const Color(0xFFFDE68A)
                          : const Color(0xFFE9D5FF),
                      borderColor: isPinnedHere
                          ? const Color(0xFFF59E0B)
                          : const Color(0xFFA855F7),
                      fgColor: isPinnedHere
                          ? const Color(0xFF92400E)
                          : const Color(0xFF6B21A8),
                      onTap: () async {
                        HapticFeedback.selectionClick();
                        if (isPinnedHere) {
                          await study.clearPrimaryPin();
                        } else {
                          final bool activeOnPage =
                              controller.activeAyah.value != null &&
                                  MushafProvider.instance.isAyahOnPage(
                                    pageNumber: page,
                                    surah: controller.targetSurah,
                                    ayah: controller.activeAyah.value!,
                                  );
                          final int s = activeOnPage
                              ? controller.targetSurah
                              : (first?.$1 ?? domSurah);
                          final int a = activeOnPage
                              ? controller.activeAyah.value!
                              : (first?.$2 ?? 1);
                          await study.setPrimaryPin(
                            surah: s,
                            ayah: a,
                            page: page,
                          );
                          app.showBanner(
                            AppBannerInfo(
                              id: 'mushaf_kids_pin_saved',
                              messageAr: 'تم تثبيت حد القراءة في الصفحة $page',
                              messageEn: 'Bookmark saved on Page $page',
                              messageId:
                                  'Halaman $page ditandai ($surahName : $a)',
                              icon: Icons.bookmark_rounded,
                              customDuration: const Duration(seconds: 2),
                            ),
                          );
                        }
                      },
                    ),
                    const SizedBox(width: 6),
                    // Selesai (Khatam + Kids XP reward!)
                    _KidsMiniActionPill(
                      key: const ValueKey('mushaf_kids_selesai_pill'),
                      icon: isReadHere
                          ? Icons.check_circle_rounded
                          : Icons.check_circle_outline_rounded,
                      label: isId ? 'Selesai' : 'Done',
                      bgTop: isReadHere
                          ? const Color(0xFFBBF7D0)
                          : const Color(0xFFDCFCE7),
                      bgBottom: isReadHere
                          ? const Color(0xFF86EFAC)
                          : const Color(0xFFBBF7D0),
                      borderColor: const Color(0xFF22C55E),
                      fgColor: const Color(0xFF166534),
                      onTap: () {
                        HapticFeedback.mediumImpact();
                        final bool willMarkRead = !isReadHere;
                        unawaited(study.togglePageRead(page));
                        if (willMarkRead) {
                          unawaited(
                            app.awardKidsProgress(
                              xp: 25,
                              coins: 10,
                              streakDelta: 1,
                            ),
                          );
                          app.showBanner(
                            AppBannerInfo(
                              id: 'mushaf_kids_page_done',
                              messageAr: 'أحسنت! +25 نقطة خبرة',
                              messageEn: 'Great job! +25 XP earned!',
                              messageId:
                                  'MasyaAllah! Halaman $page selesai (+25 XP ⭐)',
                              icon: Icons.stars_rounded,
                              customDuration: const Duration(seconds: 2),
                            ),
                          );
                        }
                      },
                    ),
                    if (onToggleKitabTap != null) ...[
                      const SizedBox(width: 6),
                      _KidsMiniActionPill(
                        key: const ValueKey('mushaf_kids_kitab_pill'),
                        icon: Icons.menu_book_rounded,
                        label: isId ? 'Kitab' : 'Study',
                        bgTop: anyStudyActive
                            ? const Color(0xFFE0F2FE)
                            : const Color(0xFFFFEDD5),
                        bgBottom: anyStudyActive
                            ? const Color(0xFFBAE6FD)
                            : const Color(0xFFFED7AA),
                        borderColor: anyStudyActive
                            ? const Color(0xFF0EA5E9)
                            : const Color(0xFFFB923C),
                        fgColor: anyStudyActive
                            ? const Color(0xFF0369A1)
                            : const Color(0xFF9A3412),
                        onTap: () {
                          HapticFeedback.selectionClick();
                          onToggleKitabTap?.call();
                        },
                      ),
                    ],
                    if (canToggleTwoPage) ...[
                      const SizedBox(width: 6),
                      _KidsMiniActionPill(
                        key: const ValueKey('mushaf_kids_spread_pill'),
                        icon: isTwoPageActive
                            ? Icons.auto_stories_rounded
                            : Icons.description_outlined,
                        label: isTwoPageActive
                            ? (isId ? '2 Hal' : '2P')
                            : (isId ? '1 Hal' : '1P'),
                        bgTop: const Color(0xFFE0F2FE),
                        bgBottom: const Color(0xFFBAE6FD),
                        borderColor: const Color(0xFF38BDF8),
                        fgColor: const Color(0xFF0369A1),
                        onTap: () {
                          HapticFeedback.selectionClick();
                          unawaited(
                            app.setMushafPageLayoutMode(
                              isTwoPageActive
                                  ? MushafPageLayoutMode.singlePage
                                  : MushafPageLayoutMode.twoPage,
                            ),
                          );
                        },
                      ),
                    ],
                    const SizedBox(width: 6),
                    _KidsMiniActionPill(
                      key: const ValueKey('mushaf_kids_pro_pill'),
                      icon: Icons.workspace_premium_rounded,
                      label: 'Pro',
                      bgTop: const Color(0xFFF1F5F9),
                      bgBottom: const Color(0xFFE2E8F0),
                      borderColor: const Color(0xFF94A3B8),
                      fgColor: const Color(0xFF334155),
                      onTap: () {
                        HapticFeedback.selectionClick();
                        unawaited(app.setTahfizKidsMode(false));
                      },
                    ),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _KidsMiniActionPill extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color bgTop;
  final Color bgBottom;
  final Color borderColor;
  final Color fgColor;
  final VoidCallback onTap;

  const _KidsMiniActionPill({
    super.key,
    required this.icon,
    required this.label,
    required this.bgTop,
    required this.bgBottom,
    required this.borderColor,
    required this.fgColor,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        height: 27,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [bgTop, bgBottom],
          ),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: borderColor.withValues(alpha: 0.75),
            width: 1.3,
          ),
          boxShadow: [
            BoxShadow(
              color: borderColor.withValues(alpha: 0.22),
              blurRadius: 4,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 13.5, color: fgColor),
            const SizedBox(width: 4),
            Text(
              label,
              style: TextStyle(
                color: fgColor,
                fontSize: 10.8,
                fontWeight: FontWeight.w900,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Toybox Glossy Floating "Arti Ayat" card with Hufi Mascot, TTS "Dengar Arti"
/// button, and "Hebat!" celebration pill for Kids Mode Mushaf.
class MushafKidsTranslationCard extends StatefulWidget {
  final int surah;
  final int ayah;
  final String surahTitle;
  final String? translationText;
  final bool isRtl;
  final bool isIndonesian;
  final bool isRecording;
  final bool isAudioPlaying;
  final double maxBodyHeight;
  final ScrollController scrollController;
  final String shownKey;
  final VoidCallback onHeaderTap;
  final VoidCallback onCloseTap;
  final VoidCallback? onPrevAyah;
  final VoidCallback? onNextAyah;

  const MushafKidsTranslationCard({
    super.key,
    required this.surah,
    required this.ayah,
    required this.surahTitle,
    required this.translationText,
    required this.isRtl,
    required this.isIndonesian,
    required this.isRecording,
    required this.isAudioPlaying,
    required this.maxBodyHeight,
    required this.scrollController,
    required this.shownKey,
    required this.onHeaderTap,
    required this.onCloseTap,
    this.onPrevAyah,
    this.onNextAyah,
  });

  @override
  State<MushafKidsTranslationCard> createState() =>
      _MushafKidsTranslationCardState();
}

class _MushafKidsTranslationCardState extends State<MushafKidsTranslationCard> {
  bool _isSpeakingTts = false;
  final Set<String> _celebratedAyahKeys = <String>{};

  @override
  void dispose() {
    if (_isSpeakingTts) {
      unawaited(IqroAudioService.instance.stop());
    }
    super.dispose();
  }

  Future<void> _toggleSpeakTranslation() async {
    final text = widget.translationText?.trim();
    if (text == null || text.isEmpty) return;
    HapticFeedback.selectionClick();
    if (_isSpeakingTts) {
      await IqroAudioService.instance.stop();
      if (mounted) setState(() => _isSpeakingTts = false);
      return;
    }
    setState(() => _isSpeakingTts = true);
    try {
      await IqroAudioService.instance.speakTtsPhrase(
        text: text,
        lang: widget.isIndonesian ? 'id-ID' : 'en-US',
        rateMultiplier: 0.94,
        maxWaitMs: 14000,
      );
    } finally {
      if (mounted) setState(() => _isSpeakingTts = false);
    }
  }

  void _onHebatTap() {
    HapticFeedback.mediumImpact();
    final key = '${widget.surah}:${widget.ayah}';
    final bool firstTime = _celebratedAyahKeys.add(key);
    if (firstTime) {
      unawaited(
        AppState.instance.awardKidsProgress(
          xp: 5,
          coins: 2,
        ),
      );
    }
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final String ayahKey = '${widget.surah}:${widget.ayah}';
    final bool celebrated = _celebratedAyahKeys.contains(ayahKey);
    final bool isId = widget.isIndonesian;

    return Directionality(
      textDirection: widget.isRtl ? TextDirection.rtl : TextDirection.ltr,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            // Main warm parchment card
            Container(
              margin: const EdgeInsets.only(top: 16),
              padding: const EdgeInsets.fromLTRB(14, 22, 12, 11),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Color(0xFFFFFDF7), Color(0xFFFEF7E4)],
                ),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                  color: const Color(0xFFF5C469),
                  width: 1.9,
                ),
                boxShadow: [
                  BoxShadow(
                    color: const Color(0xFF0284C7).withValues(alpha: 0.16),
                    blurRadius: 16,
                    offset: const Offset(0, 6),
                  ),
                ],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Top-right close & optional step controls
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      if (!widget.isRecording &&
                          !widget.isAudioPlaying &&
                          widget.onPrevAyah != null &&
                          widget.onNextAyah != null) ...[
                        InkWell(
                          borderRadius: BorderRadius.circular(8),
                          onTap: widget.onPrevAyah,
                          child: const Padding(
                            padding: EdgeInsets.symmetric(
                                horizontal: 3, vertical: 2),
                            child: Icon(
                              Icons.chevron_left_rounded,
                              size: 18,
                              color: Color(0xFF9A6B2F),
                            ),
                          ),
                        ),
                        InkWell(
                          borderRadius: BorderRadius.circular(8),
                          onTap: widget.onNextAyah,
                          child: const Padding(
                            padding: EdgeInsets.symmetric(
                                horizontal: 3, vertical: 2),
                            child: Icon(
                              Icons.chevron_right_rounded,
                              size: 18,
                              color: Color(0xFF9A6B2F),
                            ),
                          ),
                        ),
                      ],
                      GestureDetector(
                        key: const ValueKey('mushaf_kids_translation_close'),
                        onTap: widget.onCloseTap,
                        child: Container(
                          width: 24,
                          height: 24,
                          decoration: BoxDecoration(
                            color: const Color(0xFFFDE68A)
                                .withValues(alpha: 0.45),
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(
                            Icons.close_rounded,
                            size: 15,
                            color: Color(0xFF78350F),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  // Translation body text
                  ConstrainedBox(
                    constraints: BoxConstraints(
                      maxHeight: math.min(widget.maxBodyHeight, 145.0),
                    ),
                    child: Scrollbar(
                      controller: widget.scrollController,
                      thumbVisibility: false,
                      radius: const Radius.circular(6),
                      child: SingleChildScrollView(
                        controller: widget.scrollController,
                        physics: const BouncingScrollPhysics(),
                        child: AnimatedSwitcher(
                          duration: const Duration(milliseconds: 200),
                          child: SizedBox(
                            key: ValueKey('kids_sub_${widget.shownKey}'),
                            width: double.infinity,
                            child: Text(
                              widget.translationText ??
                                  (isId
                                      ? 'Memuat arti ayat...'
                                      : 'Loading verse meaning...'),
                              style: const TextStyle(
                                color: KidsToyboxTheme.inkDark,
                                fontSize: 13.0,
                                height: 1.46,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 9),
                  // Bottom interactive row: Dengar Arti (left) + Hebat! (right)
                  Row(
                    children: [
                      Flexible(
                        child: GestureDetector(
                          key: const ValueKey('mushaf_kids_tts_btn'),
                          onTap: _toggleSpeakTranslation,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 11, vertical: 6),
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: _isSpeakingTts
                                    ? const [
                                        Color(0xFF38BDF8),
                                        Color(0xFF0284C7),
                                      ]
                                    : const [
                                        Color(0xFFE0F2FE),
                                        Color(0xFFBAE6FD),
                                      ],
                              ),
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(
                                color: const Color(0xFF38BDF8),
                                width: 1.3,
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  _isSpeakingTts
                                      ? Icons.stop_rounded
                                      : Icons.volume_up_rounded,
                                  size: 14.5,
                                  color: _isSpeakingTts
                                      ? Colors.white
                                      : const Color(0xFF0369A1),
                                ),
                                const SizedBox(width: 5),
                                Flexible(
                                  child: Text(
                                    _isSpeakingTts
                                        ? (isId ? 'Berhenti' : 'Stop')
                                        : (isId
                                            ? 'Dengar Arti'
                                            : 'Listen Meaning'),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: _isSpeakingTts
                                          ? Colors.white
                                          : const Color(0xFF0369A1),
                                      fontSize: 11.2,
                                      fontWeight: FontWeight.w900,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      GestureDetector(
                        key: const ValueKey('mushaf_kids_hebat_btn'),
                        onTap: _onHebatTap,
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 220),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 11, vertical: 6),
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: celebrated || widget.isRecording
                                  ? const [
                                      Color(0xFFFDE047),
                                      Color(0xFFF59E0B),
                                    ]
                                  : const [
                                      Color(0xFFFEF3C7),
                                      Color(0xFFFDE68A),
                                    ],
                            ),
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(
                              color: const Color(0xFFF59E0B),
                              width: 1.3,
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.auto_awesome_rounded,
                                size: 13.5,
                                color: celebrated || widget.isRecording
                                    ? Colors.white
                                    : const Color(0xFFB45309),
                              ),
                              const SizedBox(width: 4),
                              Text(
                                celebrated
                                    ? (isId ? 'Hebat! +5 XP' : 'Great! +5 XP')
                                    : (isId ? 'Hebat!' : 'Awesome!'),
                                style: TextStyle(
                                  color: celebrated || widget.isRecording
                                      ? Colors.white
                                      : const Color(0xFF92400E),
                                  fontSize: 11.2,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),

            // Centered glossy orange header ribbon: "⭐ Arti Ayat · Surah:Ayah ⭐"
            Positioned(
              top: 2,
              left: 58,
              right: 26,
              child: Align(
                alignment: Alignment.topCenter,
                child: GestureDetector(
                  onTap: widget.onHeaderTap,
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Color(0xFFFB923C), Color(0xFFEA580C)],
                      ),
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(color: Colors.white, width: 1.8),
                      boxShadow: [
                        BoxShadow(
                          color:
                              const Color(0xFFEA580C).withValues(alpha: 0.35),
                          blurRadius: 8,
                          offset: const Offset(0, 3),
                        ),
                      ],
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.star_rounded,
                          size: 13,
                          color: Color(0xFFFEF08A),
                        ),
                        const SizedBox(width: 4),
                        Flexible(
                          child: Text(
                            '${isId ? "Arti Ayat" : "Meaning"} • ${widget.surahTitle}: ${widget.ayah}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 11.2,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ),
                        const SizedBox(width: 4),
                        const Icon(
                          Icons.star_rounded,
                          size: 13,
                          color: Color(0xFFFEF08A),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),

            // Cute Hufi mascot peeking at top-left
            Positioned(
              top: -12,
              left: 4,
              child: IgnorePointer(
                child: KidsMascot(
                  type: KidsMascotType.hufiMegaphone,
                  mood: widget.isRecording
                      ? KidsMascotMood.listening
                      : (celebrated
                          ? KidsMascotMood.happy
                          : KidsMascotMood.idle),
                  size: 54,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Toybox Glossy Bottom Dock for Mushaf Kids Mode with raised central green
/// AI Mic orb wired directly to the existing Sherpa-ONNX / Whisper AI engine.
///
/// - **Idle state**: Displays a compact floating Toybox AI Pill Ribbon
///   (`Talqin`, `Sambung`, `Tajwid`, `Sembunyi`) right above the 6-item Kids
///   dock (`Home`, `Dengar`, `Warnai` | AI Mic | `Terjemah`, `Cari`, `Kuis`).
/// - **Recording state (AI Aktif)**: Smoothly morphs into the dedicated
///   5-button Toybox Glossy AI Recording Dock (`Sambung`, `Talqin` | AI Mic |
///   `Tajwid`, `Sembunyi`, `Arti`) mirroring the Pro recording bar 1-to-1.
class MushafKidsBottomDock extends StatefulWidget {
  final bool isRecording;
  final bool isLoadingEngine;
  final bool isIndonesian;
  final bool isTranslationActive;
  final bool isAutoTalqin;
  final bool isSambungAyat;
  final bool isTajweed;
  final bool isBlur;
  final VoidCallback onHomeTap;
  final VoidCallback onPlayReciteTap;
  final VoidCallback onTracePenTap;
  final VoidCallback onMicTap;
  final VoidCallback onToggleTranslationTap;
  final VoidCallback? onToggleAutoTalqin;
  final VoidCallback? onToggleSambungAyat;
  final VoidCallback? onToggleTajweed;
  final VoidCallback? onToggleBlur;
  final VoidCallback onSearchTap;
  final VoidCallback onQuizTap;

  const MushafKidsBottomDock({
    super.key,
    required this.isRecording,
    required this.isLoadingEngine,
    required this.isIndonesian,
    required this.isTranslationActive,
    this.isAutoTalqin = false,
    this.isSambungAyat = false,
    this.isTajweed = false,
    this.isBlur = false,
    required this.onHomeTap,
    required this.onPlayReciteTap,
    required this.onTracePenTap,
    required this.onMicTap,
    required this.onToggleTranslationTap,
    this.onToggleAutoTalqin,
    this.onToggleSambungAyat,
    this.onToggleTajweed,
    this.onToggleBlur,
    required this.onSearchTap,
    required this.onQuizTap,
  });

  @override
  State<MushafKidsBottomDock> createState() => _MushafKidsBottomDockState();
}

class _MushafKidsBottomDockState extends State<MushafKidsBottomDock>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulseCtrl;

  @override
  void initState() {
    super.initState();
    _pulseCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1100),
    );
    if (widget.isRecording) {
      _pulseCtrl.repeat(reverse: true);
    }
  }

  @override
  void didUpdateWidget(MushafKidsBottomDock oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isRecording && !_pulseCtrl.isAnimating) {
      _pulseCtrl.repeat(reverse: true);
    } else if (!widget.isRecording && _pulseCtrl.isAnimating) {
      _pulseCtrl.stop();
      _pulseCtrl.value = 0.0;
    }
  }

  @override
  void dispose() {
    _pulseCtrl.dispose();
    super.dispose();
  }

  Widget _buildIdleDockRow(bool isId, bool isQoriPlaying) {
    return Row(
      key: const ValueKey('mushaf_kids_dock_row_idle'),
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(
          child: _KidsDockItem(
            key: const ValueKey('mushaf_kids_dock_home'),
            icon: Icons.home_rounded,
            label: 'Home',
            badgeColors: const [
              Color(0xFFFDE047),
              Color(0xFFF59E0B),
            ],
            iconColor: Colors.white,
            isHighlighted: true,
            onTap: widget.onHomeTap,
          ),
        ),
        Expanded(
          child: _KidsDockItem(
            key: const ValueKey('mushaf_kids_dock_play'),
            icon:
                isQoriPlaying ? Icons.pause_rounded : Icons.music_note_rounded,
            label: isQoriPlaying
                ? (isId ? 'Jeda' : 'Pause')
                : (isId ? 'Dengar' : 'Play'),
            badgeColors: isQoriPlaying
                ? const [Color(0xFF38BDF8), Color(0xFF0284C7)]
                : const [Color(0xFFDBEAFE), Color(0xFFBFDBFE)],
            iconColor:
                isQoriPlaying ? Colors.white : const Color(0xFF1D4ED8),
            isHighlighted: isQoriPlaying,
            onTap: widget.onPlayReciteTap,
          ),
        ),
        Expanded(
          child: _KidsDockItem(
            key: const ValueKey('mushaf_kids_dock_pen'),
            icon: Icons.edit_rounded,
            label: isId ? 'Warnai' : 'Draw',
            badgeColors: const [
              Color(0xFFFEF3C7),
              Color(0xFFFDE68A),
            ],
            iconColor: const Color(0xFFD97706),
            onTap: widget.onTracePenTap,
          ),
        ),
        // Center gap for raised green AI Mic orb
        const SizedBox(width: 72),
        Expanded(
          child: _KidsDockItem(
            key: const ValueKey('mushaf_kids_dock_translate'),
            icon: Icons.translate_rounded,
            label: isId ? 'Terjemah' : 'Meaning',
            badgeColors: widget.isTranslationActive
                ? const [Color(0xFF38BDF8), Color(0xFF0284C7)]
                : const [Color(0xFFE0F2FE), Color(0xFFBAE6FD)],
            iconColor: widget.isTranslationActive
                ? Colors.white
                : const Color(0xFF0369A1),
            isHighlighted: widget.isTranslationActive,
            showActiveDot: widget.isTranslationActive,
            onTap: widget.onToggleTranslationTap,
          ),
        ),
        Expanded(
          child: _KidsDockItem(
            key: const ValueKey('mushaf_kids_dock_search'),
            icon: Icons.search_rounded,
            label: isId ? 'Cari' : 'Search',
            badgeColors: const [
              Color(0xFFDBEAFE),
              Color(0xFF93C5FD),
            ],
            iconColor: const Color(0xFF1E40AF),
            onTap: widget.onSearchTap,
          ),
        ),
        Expanded(
          child: _KidsDockItem(
            key: const ValueKey('mushaf_kids_dock_quiz'),
            icon: Icons.auto_awesome_rounded,
            label: isId ? 'Kuis' : 'Quiz',
            badgeColors: const [
              Color(0xFFF3E8FF),
              Color(0xFFD8B4FE),
            ],
            iconColor: const Color(0xFF7E22CE),
            onTap: widget.onQuizTap,
          ),
        ),
      ],
    );
  }

  Widget _buildRecordingDockRow(bool isId) {
    return Row(
      key: const ValueKey('mushaf_kids_dock_row_recording'),
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        // Left side: Sambung Ayat + Auto-Talqin
        Expanded(
          child: Row(
            children: [
              Expanded(
                child: Tooltip(
                  message: isId
                      ? 'Sambung Ayat (AI lanjutkan bacaan)'
                      : 'Verse Relay',
                  child: _KidsDockItem(
                    key: const ValueKey('mushaf_kids_rec_sambung'),
                    icon: Icons.menu_book_rounded,
                    label: isId ? 'Sambung' : 'Relay',
                    badgeColors: widget.isSambungAyat
                        ? const [Color(0xFF34D399), Color(0xFF059669)]
                        : const [Color(0xFFDCFCE7), Color(0xFFBBF7D0)],
                    iconColor: widget.isSambungAyat
                        ? Colors.white
                        : const Color(0xFF15803D),
                    isHighlighted: widget.isSambungAyat,
                    showActiveDot: widget.isSambungAyat,
                    onTap: widget.onToggleSambungAyat ?? () {},
                  ),
                ),
              ),
              Expanded(
                child: Tooltip(
                  message: isId
                      ? 'Auto-Talqin (bantu saat lupa)'
                      : 'Auto-Talqin',
                  child: _KidsDockItem(
                    key: const ValueKey('mushaf_kids_rec_talqin'),
                    icon: Icons.hearing_rounded,
                    label: 'Talqin',
                    badgeColors: widget.isAutoTalqin
                        ? const [Color(0xFFA855F7), Color(0xFF7C3AED)]
                        : const [Color(0xFFF3E8FF), Color(0xFFE9D5FF)],
                    iconColor: widget.isAutoTalqin
                        ? Colors.white
                        : const Color(0xFF6D28D9),
                    isHighlighted: widget.isAutoTalqin,
                    showActiveDot: widget.isAutoTalqin,
                    onTap: widget.onToggleAutoTalqin ?? () {},
                  ),
                ),
              ),
            ],
          ),
        ),
        // Center gap for raised pulsing Stop AI Mic orb
        const SizedBox(width: 72),
        // Right side: Tajwid + Sembunyikan Ayat + Terjemahan
        Expanded(
          child: Row(
            children: [
              Expanded(
                child: Tooltip(
                  message: isId ? 'Pemeriksa Tajwid' : 'Tajweed Checker',
                  child: _KidsDockItem(
                    key: const ValueKey('mushaf_kids_rec_tajwid'),
                    icon: Icons.record_voice_over_rounded,
                    label: 'Tajwid',
                    badgeColors: widget.isTajweed
                        ? const [Color(0xFFFBBF24), Color(0xFFD97706)]
                        : const [Color(0xFFFEF3C7), Color(0xFFFDE68A)],
                    iconColor: widget.isTajweed
                        ? Colors.white
                        : const Color(0xFFB45309),
                    isHighlighted: widget.isTajweed,
                    showActiveDot: widget.isTajweed,
                    onTap: widget.onToggleTajweed ?? () {},
                  ),
                ),
              ),
              Expanded(
                child: Tooltip(
                  message: isId ? 'Sembunyikan Ayat (Hafalan)' : 'Hide Verses',
                  child: _KidsDockItem(
                    key: const ValueKey('mushaf_kids_rec_blur'),
                    icon: widget.isBlur
                        ? Icons.visibility_off_rounded
                        : Icons.visibility_rounded,
                    label: isId ? 'Sembunyi' : 'Hide',
                    badgeColors: widget.isBlur
                        ? const [Color(0xFF14B8A6), Color(0xFF0F766E)]
                        : const [Color(0xFFCCFBF1), Color(0xFF99F6E4)],
                    iconColor: widget.isBlur
                        ? Colors.white
                        : const Color(0xFF0F766E),
                    isHighlighted: widget.isBlur,
                    showActiveDot: widget.isBlur,
                    onTap: widget.onToggleBlur ?? () {},
                  ),
                ),
              ),
              Expanded(
                child: Tooltip(
                  message: isId ? 'Terjemahan Ayat' : 'Translation',
                  child: _KidsDockItem(
                    key: const ValueKey('mushaf_kids_rec_translate'),
                    icon: Icons.translate_rounded,
                    label: isId ? 'Arti' : 'Trans',
                    badgeColors: widget.isTranslationActive
                        ? const [Color(0xFF38BDF8), Color(0xFF0284C7)]
                        : const [Color(0xFFE0F2FE), Color(0xFFBAE6FD)],
                    iconColor: widget.isTranslationActive
                        ? Colors.white
                        : const Color(0xFF0369A1),
                    isHighlighted: widget.isTranslationActive,
                    showActiveDot: widget.isTranslationActive,
                    onTap: widget.onToggleTranslationTap,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildIdleAiPillRibbon(bool isId) {
    return Container(
      key: const ValueKey('mushaf_kids_ai_pill_ribbon'),
      height: 32,
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 3),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xF5FFFFFF), Color(0xF0EBF8FF)],
        ),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: const Color(0xFFBAE6FD),
          width: 1.5,
        ),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF0284C7).withValues(alpha: 0.14),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _KidsAiToolPill(
              key: const ValueKey('mushaf_kids_pill_talqin'),
              icon: Icons.hearing_rounded,
              label: 'Talqin',
              tooltip: isId
                  ? 'Auto-Talqin (bantu saat lupa)'
                  : 'Auto-Talqin',
              isActive: widget.isAutoTalqin,
              activeColors: const [Color(0xFFA855F7), Color(0xFF7C3AED)],
              idleColors: const [Color(0xFFF3E8FF), Color(0xFFE9D5FF)],
              idleFg: const Color(0xFF6D28D9),
              borderColor: const Color(0xFFA855F7),
              onTap: widget.onToggleAutoTalqin ?? () {},
            ),
            const SizedBox(width: 5),
            _KidsAiToolPill(
              key: const ValueKey('mushaf_kids_pill_sambung'),
              icon: Icons.menu_book_rounded,
              label: isId ? 'Sambung' : 'Relay',
              tooltip: isId
                  ? 'Sambung Ayat (AI lanjutkan bacaan)'
                  : 'Verse Relay',
              isActive: widget.isSambungAyat,
              activeColors: const [Color(0xFF34D399), Color(0xFF059669)],
              idleColors: const [Color(0xFFDCFCE7), Color(0xFFBBF7D0)],
              idleFg: const Color(0xFF15803D),
              borderColor: const Color(0xFF22C55E),
              onTap: widget.onToggleSambungAyat ?? () {},
            ),
            const SizedBox(width: 5),
            _KidsAiToolPill(
              key: const ValueKey('mushaf_kids_pill_tajwid'),
              icon: Icons.record_voice_over_rounded,
              label: 'Tajwid',
              tooltip: isId ? 'Pemeriksa Tajwid' : 'Tajweed Checker',
              isActive: widget.isTajweed,
              activeColors: const [Color(0xFFFBBF24), Color(0xFFD97706)],
              idleColors: const [Color(0xFFFEF3C7), Color(0xFFFDE68A)],
              idleFg: const Color(0xFFB45309),
              borderColor: const Color(0xFFF59E0B),
              onTap: widget.onToggleTajweed ?? () {},
            ),
            const SizedBox(width: 5),
            _KidsAiToolPill(
              key: const ValueKey('mushaf_kids_pill_blur'),
              icon: widget.isBlur
                  ? Icons.visibility_off_rounded
                  : Icons.visibility_rounded,
              label: isId ? 'Sembunyi' : 'Hide',
              tooltip: isId
                  ? 'Sembunyikan Ayat (Mode Hafalan)'
                  : 'Hide Verses (Hifz)',
              isActive: widget.isBlur,
              activeColors: const [Color(0xFF14B8A6), Color(0xFF0F766E)],
              idleColors: const [Color(0xFFCCFBF1), Color(0xFF99F6E4)],
              idleFg: const Color(0xFF0F766E),
              borderColor: const Color(0xFF14B8A6),
              onTap: widget.onToggleBlur ?? () {},
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final double bottomSafe = MediaQuery.paddingOf(context).bottom;
    final bool isId = widget.isIndonesian;
    final bool hasAiQuickPills = !widget.isRecording &&
        (widget.onToggleAutoTalqin != null ||
            widget.onToggleSambungAyat != null ||
            widget.onToggleTajweed != null ||
            widget.onToggleBlur != null);
    final double totalHeight = (hasAiQuickPills ? 114.0 : 78.0) + bottomSafe;

    return ValueListenableBuilder<bool>(
      valueListenable: QuranAudioService.instance.isPlayingNotifier,
      builder: (context, isQoriPlaying, _) {
        return SizedBox(
          height: totalHeight,
          child: Stack(
            clipBehavior: Clip.none,
            alignment: Alignment.bottomCenter,
            children: [
              // Floating compact Toybox AI Pill Ribbon (Idle state: 1-tap Talqin, Sambung, Tajwid, Sembunyi!)
              if (hasAiQuickPills)
                Positioned(
                  bottom: bottomSafe + 78.0,
                  left: 10,
                  right: 10,
                  child: Center(
                    child: _buildIdleAiPillRibbon(isId),
                  ),
                ),

              // Glossy rounded ice-white dock surface
              Container(
                height: 62.0 + bottomSafe,
                padding: EdgeInsets.fromLTRB(6, 6, 6, bottomSafe + 4),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Color(0xF7FFFFFF), Color(0xF7EBF8FF)],
                  ),
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(24),
                  ),
                  border: Border(
                    top: BorderSide(
                      color: widget.isRecording
                          ? const Color(0xFFFCA5A5)
                          : const Color(0xFFBAE6FD),
                      width: 1.8,
                    ),
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: (widget.isRecording
                              ? const Color(0xFFEF4444)
                              : const Color(0xFF0284C7))
                          .withValues(alpha: 0.14),
                      blurRadius: 16,
                      offset: const Offset(0, -4),
                    ),
                  ],
                ),
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 220),
                  switchInCurve: Curves.easeOutCubic,
                  switchOutCurve: Curves.easeInCubic,
                  child: widget.isRecording
                      ? _buildRecordingDockRow(isId)
                      : _buildIdleDockRow(isId, isQoriPlaying),
                ),
              ),

              // Center raised glossy 3D green/orange AI Mic orb
              Positioned(
                bottom: bottomSafe + 10,
                child: AnimatedBuilder(
                  animation: _pulseCtrl,
                  builder: (context, child) {
                    final double pulse =
                        widget.isRecording ? _pulseCtrl.value : 0.0;
                    return Container(
                      width: 70 + pulse * 6,
                      height: 70 + pulse * 6,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: widget.isRecording
                            ? const Color(0xFFEF4444)
                                .withValues(alpha: 0.28 - pulse * 0.14)
                            : Colors.white.withValues(alpha: 0.88),
                        boxShadow: [
                          BoxShadow(
                            color: (widget.isRecording
                                    ? const Color(0xFFDC2626)
                                    : const Color(0xFF0284C7))
                                .withValues(alpha: 0.26),
                            blurRadius: 14,
                            offset: const Offset(0, 4),
                          ),
                        ],
                      ),
                      alignment: Alignment.center,
                      child: child,
                    );
                  },
                  child: Kids3DButton(
                    key: const ValueKey('mushaf_kids_dock_mic'),
                    palette: widget.isRecording
                        ? KidsToyboxTheme.pink
                        : KidsToyboxTheme.green,
                    borderRadius: 999,
                    depth: 4.0,
                    padding: EdgeInsets.zero,
                    onTap: widget.onMicTap,
                    child: SizedBox(
                      width: 60,
                      height: 60,
                      child: Center(
                        child: widget.isLoadingEngine
                            ? const SizedBox(
                                width: 24,
                                height: 24,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2.6,
                                  valueColor: AlwaysStoppedAnimation<Color>(
                                    Colors.white,
                                  ),
                                ),
                              )
                            : Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.graphic_eq_rounded,
                                    size: 14,
                                    color: Colors.white.withValues(alpha: 0.85),
                                  ),
                                  Icon(
                                    widget.isRecording
                                        ? Icons.stop_rounded
                                        : Icons.mic_rounded,
                                    size: 26,
                                    color: Colors.white,
                                  ),
                                  Icon(
                                    Icons.graphic_eq_rounded,
                                    size: 14,
                                    color: Colors.white.withValues(alpha: 0.85),
                                  ),
                                ],
                              ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _KidsAiToolPill extends StatelessWidget {
  final IconData icon;
  final String label;
  final String tooltip;
  final bool isActive;
  final List<Color> activeColors;
  final List<Color> idleColors;
  final Color idleFg;
  final Color borderColor;
  final VoidCallback onTap;

  const _KidsAiToolPill({
    super.key,
    required this.icon,
    required this.label,
    required this.tooltip,
    required this.isActive,
    required this.activeColors,
    required this.idleColors,
    required this.idleFg,
    required this.borderColor,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: GestureDetector(
        onTap: () {
          HapticFeedback.selectionClick();
          onTap();
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          height: 24,
          padding: const EdgeInsets.symmetric(horizontal: 8.5),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: isActive ? activeColors : idleColors,
            ),
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: isActive
                  ? Colors.white
                  : borderColor.withValues(alpha: 0.55),
              width: 1.25,
            ),
            boxShadow: isActive
                ? [
                    BoxShadow(
                      color: borderColor.withValues(alpha: 0.34),
                      blurRadius: 6,
                      offset: const Offset(0, 2),
                    ),
                  ]
                : null,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                icon,
                size: 13.0,
                color: isActive ? Colors.white : idleFg,
              ),
              const SizedBox(width: 4),
              Text(
                label,
                style: TextStyle(
                  color: isActive ? Colors.white : idleFg,
                  fontSize: 10.4,
                  fontWeight: FontWeight.w900,
                  height: 1.0,
                ),
              ),
              if (isActive) ...[
                const SizedBox(width: 3.5),
                Container(
                  width: 5,
                  height: 5,
                  decoration: const BoxDecoration(
                    color: Color(0xFFFEF08A),
                    shape: BoxShape.circle,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _KidsDockItem extends StatelessWidget {
  final IconData icon;
  final String label;
  final List<Color> badgeColors;
  final Color iconColor;
  final bool isHighlighted;
  final bool showActiveDot;
  final VoidCallback onTap;

  const _KidsDockItem({
    super.key,
    required this.icon,
    required this.label,
    required this.badgeColors,
    required this.iconColor,
    this.isHighlighted = false,
    this.showActiveDot = false,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        HapticFeedback.selectionClick();
        onTap();
      },
      child: Column(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Stack(
            clipBehavior: Clip.none,
            children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: badgeColors,
                  ),
                  borderRadius: BorderRadius.circular(11),
                  border: Border.all(
                    color: isHighlighted
                        ? Colors.white
                        : iconColor.withValues(alpha: 0.25),
                    width: 1.3,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: iconColor.withValues(
                        alpha: isHighlighted ? 0.28 : 0.16,
                      ),
                      blurRadius: isHighlighted ? 6 : 4,
                      offset: const Offset(0, 2),
                    ),
                  ],
                ),
                child: Icon(icon, size: 18, color: iconColor),
              ),
              if (showActiveDot)
                Positioned(
                  top: -2,
                  right: -2,
                  child: Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: const Color(0xFFFACC15),
                      shape: BoxShape.circle,
                      border: Border.all(color: Colors.white, width: 1.3),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 2.5),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: isHighlighted
                  ? KidsToyboxTheme.inkDark
                  : KidsToyboxTheme.inkMuted,
              fontSize: 9.6,
              fontWeight: isHighlighted ? FontWeight.w900 : FontWeight.w800,
              height: 1.05,
            ),
          ),
        ],
      ),
    );
  }
}
