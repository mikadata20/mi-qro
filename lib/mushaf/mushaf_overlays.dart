import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:qvp_flutter/qvp_flutter.dart';
import '../core/app_state.dart';
import '../core/highlighting_controller.dart';
import '../core/mushaf_study_lens_service.dart';
import '../core/quran_study_service.dart';

/// Ultra-lightweight, zero-allocation single-pass overlay/underlay painters
/// for Surah headers, Ayah audio indicators, and Tajweed tutorial tooltips.
class MushafOverlays {
  MushafOverlays._();

  static final Paint _headerFillPaint = Paint()..style = PaintingStyle.fill;
  static final Paint _headerBorderPaint = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = 0.8;
  static final Paint _highlightFillPaint = Paint()..style = PaintingStyle.fill;
  static final Paint _backlightOuterGlowPaint = Paint()
    ..style = PaintingStyle.fill
    ..isAntiAlias = true;
  static final Paint _backlightInnerGlowPaint = Paint()
    ..style = PaintingStyle.fill
    ..isAntiAlias = true;
  static final Paint _backlightBorderPaint = Paint()
    ..style = PaintingStyle.stroke
    ..isAntiAlias = true;

  static final Paint _ringPaint = Paint()..style = PaintingStyle.stroke;
  static final Paint _goldPaint = Paint()..style = PaintingStyle.fill;
  static final Paint _wordFillPaint = Paint()
    ..style = PaintingStyle.fill
    ..isAntiAlias = true;
  static final Paint _wordEraserStrokePaint = Paint()
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round
    ..isAntiAlias = true;
  static final Paint _wordEraserFillPaint = Paint()
    ..style = PaintingStyle.fill
    ..isAntiAlias = true;

  static final Paint _tooltipBgPaint = Paint()..style = PaintingStyle.fill;
  static const Radius _tooltipRadius = Radius.circular(4);
  static const Radius _highlightCornerRadius = Radius.circular(1.5);
  static const TextStyle _tooltipTextStyle = TextStyle(
    color: Colors.white,
    fontSize: 7,
    fontWeight: FontWeight.w600,
    fontFamily: 'sans-serif',
  );

  static TextPainter? _cachedPainterAr;
  static TextPainter? _cachedPainterEn;

  static final Expando<_PageWordLayoutCache> _pageWordCaches =
      Expando<_PageWordLayoutCache>();

  static _PageWordLayoutCache _getLayoutCache(
      QvpPage page, QvpLayout? layout) {
    final l = layout ?? page.currentLayout ?? page.readLayout();
    final cached = _pageWordCaches[page];
    if (cached == null || cached.layout != l) {
      final cache = _PageWordLayoutCache.fromPage(page, l);
      _pageWordCaches[page] = cache;
      return cache;
    }
    return cached;
  }

  static TextPainter _getTooltipTextPainter(bool isArabic) {
    if (isArabic) {
      if (_cachedPainterAr == null) {
        _cachedPainterAr = TextPainter(
          text: const TextSpan(text: 'اضغط هنا', style: _tooltipTextStyle),
          textAlign: TextAlign.center,
          textDirection: TextDirection.rtl,
        )..layout();
        final w = (_cachedPainterAr!.width + 8).roundToDouble();
        _cachedPainterAr!.layout(minWidth: w, maxWidth: w);
      }
      return _cachedPainterAr!;
    } else {
      if (_cachedPainterEn == null) {
        _cachedPainterEn = TextPainter(
          text: const TextSpan(text: 'Tap here', style: _tooltipTextStyle),
          textAlign: TextAlign.center,
          textDirection: TextDirection.ltr,
        )..layout();
        final w = (_cachedPainterEn!.width + 8).roundToDouble();
        _cachedPainterEn!.layout(minWidth: w, maxWidth: w);
      }
      return _cachedPainterEn!;
    }
  }

  /// Paints Al-Qosbah style Tikrar color blocks (K1..K4) along the margins
  /// and translucent pastel bands across page line spans.
  static void paintAlQosbahBlocks(
    Canvas canvas,
    Size size,
    QvpPage page,
    QvpLayout? layout, {
    required bool isDark,
    required Set<int> concealedBlocks,
    required Set<int> memorizedBlocks,
  }) {
    if (page.isDisposed) return;
    final blocks = MushafStudyLensService.buildBlocksForPage(page, layout: layout);
    if (blocks.isEmpty) return;

    final ribbonPaint = Paint()..style = PaintingStyle.fill;
    final bandPaint = Paint()..style = PaintingStyle.fill;
    final hairlinePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.7;

    for (final blk in blocks) {
      final top = blk.bandTop;
      final bottom = blk.bandBottom;
      if (bottom <= top) continue;

      final bool isConcealed = concealedBlocks.contains(blk.blockIndex);
      final bool isMemorized = memorizedBlocks.contains(blk.blockIndex);

      // Subtle pastel band tint behind block lines (Al-Qosbah 8-block palette)
      bandPaint.color = blk.color.withValues(
        alpha: isConcealed
            ? (isDark ? 0.14 : 0.10)
            : (isDark ? 0.065 : 0.048),
      );
      canvas.drawRect(
        Rect.fromLTRB(4.0, top, size.width - 4.0, bottom),
        bandPaint,
      );

      // Vibrant margin guide stripe on both edges
      ribbonPaint.color = blk.color.withValues(alpha: isDark ? 0.78 : 0.72);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTRB(3.0, top + 1.5, 6.8, bottom - 1.5),
          const Radius.circular(2.0),
        ),
        ribbonPaint,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTRB(size.width - 6.8, top + 1.5, size.width - 3.0, bottom - 1.5),
          const Radius.circular(2.0),
        ),
        ribbonPaint,
      );

      // Separator hairline between consecutive blocks
      if (blk.blockIndex > 0) {
        hairlinePaint.color = blk.color.withValues(alpha: isDark ? 0.30 : 0.25);
        canvas.drawLine(
          Offset(8.0, top),
          Offset(size.width - 8.0, top),
          hairlinePaint,
        );
      }

      // Crisp K1..K4 pill anchored at left margin center of block
      final pillCenterY = (top + bottom) * 0.5;
      final String badgeText = isConcealed
          ? '${blk.code}🔒'
          : (isMemorized ? '${blk.code}✓' : blk.code);
      final tp = TextPainter(
        text: TextSpan(
          text: badgeText,
          style: const TextStyle(
            fontFamily: 'cairo',
            fontSize: 8.0,
            fontWeight: FontWeight.w800,
            color: Colors.white,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();

      final double pillW = tp.width + 6.0;
      final double pillH = tp.height + 2.5;
      final RRect pillRect = RRect.fromRectAndRadius(
        Rect.fromLTWH(8.5, pillCenterY - pillH * 0.5, pillW, pillH),
        const Radius.circular(4.0),
      );
      ribbonPaint.color = blk.color.withValues(alpha: isDark ? 0.88 : 0.85);
      canvas.drawRRect(pillRect, ribbonPaint);
      tp.paint(canvas, Offset(11.5, pillCenterY - tp.height * 0.5));
    }
  }

  /// Single-pass underlay: Paints elegant modern cards behind Surah titles.
  static void paintSurahHeaders(
    Canvas canvas,
    QvpPage page,
    QvpLayout? layout, {
    required bool isDark,
    required ThemeColors colors,
  }) {
    if (page.isDisposed) return;
    final headers = page.surahHeadersView();
    if (headers.isEmpty) return;

    final l = layout ?? page.readLayout() ?? page.currentLayout;
    if (l == null) return;

    final double contentW = l.contentW;

    final bool isKids = AppState.instance.isKidsMode;
    _headerFillPaint.color = isKids
        ? const Color(0xFFFFF4D2)
        : (isDark
            ? const Color(0xFF1E252D).withValues(alpha: 0.75)
            : const Color(0xFFF7F4EB));

    _headerBorderPaint.color = isKids
        ? const Color(0xFFF59E0B).withValues(alpha: 0.45)
        : (isDark
            ? colors.gold.withValues(alpha: 0.20)
            : colors.gold.withValues(alpha: 0.30));

    for (final h in headers) {
      final double top = h.y1 > h.y0 ? h.y0 : (h.titleY0 - 6.0);
      final double bottom = h.y1 > h.y0 ? h.y1 : (h.titleY1 + 6.0);
      if (bottom <= top) continue;

      final double left = (h.x1 > h.x0 && h.x0 >= 0) ? h.x0 : 0.0;
      final double right = (h.x1 > h.x0 && h.x1 <= contentW) ? h.x1 : contentW;

      final rect = Rect.fromLTRB(left, top, right, bottom);
      canvas.drawRect(rect, _headerFillPaint);
      canvas.drawLine(
          Offset(left, top), Offset(right, top), _headerBorderPaint);
      canvas.drawLine(
          Offset(left, bottom), Offset(right, bottom), _headerBorderPaint);
    }
  }

  /// Single-pass underlay: Paints continuous Ayah background highlight box
  /// and current waited word beacon band matching the official quran-engine specification.
  /// Evaluated words (green/yellow/red) do NOT have background highlight bands —
  /// only the word's text changes color via [paintWordColorHighlights].
  static void paintAyahHighlights(
    Canvas canvas,
    QvpPage page,
    QvpLayout? layout, {
    required HighlightingController controller,
    required AppState app,
    required bool isRecording,
    ({int surah, int ayah, int seq})? spotlightAyah,
    double spotlightAnim = 1.0,
  }) {
    if (page.isDisposed) return;

    // 1. Resolve Active Ayah Coordinate (surah, ayah)
    final coord = controller.activeAyahCoordinate;
    final int activeSurah = coord?.$1 ?? 0;
    final int activeAyah = coord?.$2 ?? 0;

    if (activeSurah == 0 || activeAyah == 0) return;

    final cache = _getLayoutCache(page, layout);
    final wordsByAyah = cache.wordsByAyah;
    final activeWords = wordsByAyah[(activeSurah, activeAyah)];
    if (activeWords == null || activeWords.isEmpty) return;

    final bool isDark = app.isDarkMode;
    final palette = QuranHighlightPalette.fromTheme(
      colors: app.colors,
      isDark: isDark,
    );

    final bool isSpotlight = spotlightAyah != null &&
        spotlightAyah.surah == activeSurah &&
        spotlightAyah.ayah == activeAyah;

    // Smooth breathing radiance pulse while spotlight animation runs,
    // settling into a persistent high-contrast luminous backlight.
    final double glowBoost = isSpotlight
        ? (spotlightAnim < 0.999
            ? (0.78 + 0.22 * math.sin(spotlightAnim * math.pi * 6.0))
            : 0.90)
        : 0.0;

    // 2. Resolve Active / Waited Lead Word on this page with zero FFI calls.
    int? activeWordPageIdx;
    final bool isSessionActive =
        isRecording || controller.isAudioActive || controller.isRemoteReciting;
    if (isSessionActive) {
      final maxWordOnPage =
          cache.maxWordPerAyah[(activeSurah, activeAyah)] ?? 0;
      if (maxWordOnPage > 0) {
        final leadW0 = controller.getLeadWordIndex(
          surah: activeSurah,
          ayah: activeAyah,
          totalWords: maxWordOnPage,
          isRecording: isRecording,
        );
        if (leadW0 != null) {
          final targetWord1Based = leadW0 + 1;
          for (final w in activeWords) {
            if (w.word == targetWord1Based) {
              activeWordPageIdx = w.index;
              break;
            }
          }
        }
      }
    }

    // 3. Render continuous line boxes for the active ayah:
    // - When spotlighted (found via search/voice/jump), emit a multi-layer radiant
    //   backlight bloom + high-contrast fill + luminous rim (especially vivid in Dark Mode).
    // - Waited word has leadWordBand.
    // - All other words of the active ayah have activeAyahBand.
    final lines = cache.lineGeometriesFor(page, activeSurah, activeAyah);
    if (lines.isEmpty) return;

    final bool isKids = app.isKidsMode;
    final Color effectiveBandColor = isKids
        ? (isSpotlight
            ? const Color(0xFFFDE047).withValues(alpha: 0.62 * glowBoost)
            : const Color(0xFFFDE68A).withValues(alpha: 0.56))
        : (isSpotlight
            ? (isDark
                ? const Color(0xFFF59E0B).withValues(alpha: 0.34 * glowBoost)
                : const Color(0xFFFDE047).withValues(alpha: 0.50 * glowBoost))
            : (isDark
                ? const Color(0xFFFBBF24).withValues(alpha: 0.19)
                : palette.activeAyahBand));

    // Pre-configure luminous glow paints once per ayah
    if (isSpotlight) {
      _backlightOuterGlowPaint
        ..color = isDark
            ? const Color(0xFFFBBF24).withValues(alpha: 0.46 * glowBoost)
            : const Color(0xFFF59E0B).withValues(alpha: 0.34 * glowBoost)
        ..maskFilter = MaskFilter.blur(
          BlurStyle.normal,
          isDark ? 11.5 : 7.0,
        );
      _backlightInnerGlowPaint
        ..color = isDark
            ? const Color(0xFFFDE68A).withValues(alpha: 0.32 * glowBoost)
            : const Color(0xFFFEF08A).withValues(alpha: 0.38 * glowBoost)
        ..maskFilter = MaskFilter.blur(
          BlurStyle.normal,
          isDark ? 4.8 : 3.2,
        );
      _backlightBorderPaint
        ..color = isDark
            ? const Color(0xFFFDE047).withValues(alpha: 0.92 * glowBoost)
            : const Color(0xFFD97706).withValues(alpha: 0.80 * glowBoost)
        ..strokeWidth = isDark ? 1.45 : 1.2;
    } else if (isDark) {
      _backlightOuterGlowPaint
        ..color = const Color(0xFFFBBF24).withValues(alpha: 0.16)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4.5);
      _backlightBorderPaint
        ..color = const Color(0xFFFBBF24).withValues(alpha: 0.42)
        ..strokeWidth = 0.85;
    }

    for (final line in lines) {
      final rects = line.wordRects;
      final k = rects.length;
      if (k == 0) continue;

      // Paint luminous outer backlight halo behind each line of the ayah
      if (isSpotlight) {
        final RRect outerHalo = RRect.fromRectAndRadius(
          line.outerRRect.outerRect.inflate(isDark ? 3.8 : 2.8),
          const Radius.circular(5.0),
        );
        canvas.drawRRect(outerHalo, _backlightOuterGlowPaint);

        final RRect innerHalo = RRect.fromRectAndRadius(
          line.outerRRect.outerRect.inflate(isDark ? 1.8 : 1.2),
          const Radius.circular(3.5),
        );
        canvas.drawRRect(innerHalo, _backlightInnerGlowPaint);
      } else if (isDark) {
        final RRect subtleHalo = RRect.fromRectAndRadius(
          line.outerRRect.outerRect.inflate(1.6),
          const Radius.circular(3.0),
        );
        canvas.drawRRect(subtleHalo, _backlightOuterGlowPaint);
      }

      // Fast path: if the awaited word is not on this line, draw the entire ayah line in 1 call.
      int activeWordIdx = -1;
      if (activeWordPageIdx != null) {
        for (var j = 0; j < k; j++) {
          if (rects[j].word.index == activeWordPageIdx) {
            activeWordIdx = j;
            break;
          }
        }
      }

      if (activeWordIdx == -1) {
        _highlightFillPaint.color = effectiveBandColor;
        canvas.drawRRect(
          isSpotlight
              ? RRect.fromRectAndRadius(
                  line.outerRRect.outerRect.inflate(isDark ? 0.9 : 0.6),
                  const Radius.circular(3.2),
                )
              : line.outerRRect,
          _highlightFillPaint,
        );
        if (isSpotlight || isDark) {
          canvas.drawRRect(
            RRect.fromRectAndRadius(
              line.outerRRect.outerRect.inflate(isSpotlight ? 0.9 : 0.3),
              Radius.circular(isSpotlight ? 3.2 : 2.0),
            ),
            _backlightBorderPaint,
          );
        }
        continue;
      }

      // The awaited word is on this line: render split runs with zero overlap and zero gap.
      final top = line.outerRRect.top;
      final bottom = line.outerRRect.bottom;
      final left = line.outerRRect.left;
      final right = line.outerRRect.right;

      if (k == 1) {
        _highlightFillPaint.color = palette.leadWordBand;
        canvas.drawRRect(line.outerRRect, _highlightFillPaint);
      } else if (activeWordIdx == 0) {
        final splitX = rects[0].rect.left;
        _highlightFillPaint.color = palette.leadWordBand;
        canvas.drawRRect(
          RRect.fromRectAndCorners(
            Rect.fromLTRB(splitX, top, right, bottom),
            topRight: _highlightCornerRadius,
            bottomRight: _highlightCornerRadius,
          ),
          _highlightFillPaint,
        );
        _highlightFillPaint.color = effectiveBandColor;
        canvas.drawRRect(
          RRect.fromRectAndCorners(
            Rect.fromLTRB(left, top, splitX, bottom),
            topLeft: _highlightCornerRadius,
            bottomLeft: _highlightCornerRadius,
          ),
          _highlightFillPaint,
        );
      } else if (activeWordIdx == k - 1) {
        final splitX = rects[k - 1].rect.right;
        _highlightFillPaint.color = effectiveBandColor;
        canvas.drawRRect(
          RRect.fromRectAndCorners(
            Rect.fromLTRB(splitX, top, right, bottom),
            topRight: _highlightCornerRadius,
            bottomRight: _highlightCornerRadius,
          ),
          _highlightFillPaint,
        );
        _highlightFillPaint.color = palette.leadWordBand;
        canvas.drawRRect(
          RRect.fromRectAndCorners(
            Rect.fromLTRB(left, top, splitX, bottom),
            topLeft: _highlightCornerRadius,
            bottomLeft: _highlightCornerRadius,
          ),
          _highlightFillPaint,
        );
      } else {
        final splitRight = rects[activeWordIdx].rect.right;
        final splitLeft = rects[activeWordIdx].rect.left;
        _highlightFillPaint.color = effectiveBandColor;
        canvas.drawRRect(
          RRect.fromRectAndCorners(
            Rect.fromLTRB(splitRight, top, right, bottom),
            topRight: _highlightCornerRadius,
            bottomRight: _highlightCornerRadius,
          ),
          _highlightFillPaint,
        );
        _highlightFillPaint.color = palette.leadWordBand;
        canvas.drawRect(
          Rect.fromLTRB(splitLeft, top, splitRight, bottom),
          _highlightFillPaint,
        );
        _highlightFillPaint.color = effectiveBandColor;
        canvas.drawRRect(
          RRect.fromRectAndCorners(
            Rect.fromLTRB(left, top, splitLeft, bottom),
            topLeft: _highlightCornerRadius,
            bottomLeft: _highlightCornerRadius,
          ),
          _highlightFillPaint,
        );
      }

      if (isSpotlight || isDark) {
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            line.outerRRect.outerRect.inflate(isSpotlight ? 0.9 : 0.3),
            Radius.circular(isSpotlight ? 3.2 : 2.0),
          ),
          _backlightBorderPaint,
        );
      }
    }
  }

  /// Single-pass overlay: Paints colored vector glyphs directly over base ink
  /// ONLY for evaluated words (Right: green, Tajweed warning: yellow, Mistake: red).
  ///
  /// Text ink is pure vector fill with subpixel-exact placement from layoutPlacements:
  /// zero blur, zero halation, zero FFI on recitation ticks, zero allocations.
  static void paintWordColorHighlights(
    Canvas canvas,
    QvpPage page,
    QvpLayout? layout, {
    required HighlightingController controller,
    required AppState app,
    required bool isRecording,
    bool showTajwidColors = false,
    Set<int> concealedWordIndices = const {},
    String? penActiveWordKey,
  }) {
    if (page.isDisposed) return;

    final coord = controller.activeAyahCoordinate;
    final int activeSurah = coord?.$1 ?? 0;
    final int activeAyah = coord?.$2 ?? 0;

    final cache = _getLayoutCache(page, layout);
    final l = cache.layout;
    if (l == null) return;
    final wordsByAyah = cache.wordsByAyah;
    final tajwidByWord = cache.tajwidByWordIdx;

    final c = app.colors;
    final double ls = l.scale;
    final double ox = l.offsetX;
    final double oy = l.offsetY;

    final palette = QuranHighlightPalette.fromTheme(
      colors: c,
      isDark: app.isDarkMode,
    );
    final Color activeAyahBg =
        Color.alphaBlend(palette.activeAyahBand, c.surface);
    final Color defaultBg = c.surface;
    _wordEraserStrokePaint.strokeWidth = 0.65 / ls;

    for (final entry in wordsByAyah.entries) {
      final key = entry.key;
      final bool isActive = (key.$1 == activeSurah && key.$2 == activeAyah);
      final bool hasAiHighlights = controller.hasAyahHighlights(key.$1, key.$2);
      final bool hasActivePenInAyah =
          penActiveWordKey != null && penActiveWordKey.startsWith('${key.$1}:${key.$2}:');

      if (!isActive && !hasAiHighlights && !showTajwidColors && !hasActivePenInAyah) {
        continue;
      }

      final Color eraserColor = isActive ? activeAyahBg : defaultBg;
      _wordEraserStrokePaint.color = eraserColor;
      _wordEraserFillPaint.color = eraserColor;

      final ayahWords = entry.value;
      for (final w in ayahWords) {
        if (w.nPaths <= 0) continue;
        if (concealedWordIndices.contains(w.index)) continue;

        final int? status =
            controller.getWordStatus(w.ayah, w.word - 1, surah: w.surah);

        // Priority 1: Live AI evaluation colors (Right green, Tajweed yellow, Error red)
        Color? color = status == 1
            ? c.green
            : (status == 2 ? c.warning : (status == 3 ? c.red : null));

        final MushafTajwidRuleInfo? tajwidRule = tajwidByWord[w.index];
        final bool isPenWord = penActiveWordKey == w.wordKey;

        // Priority 2: Al-Jazeerah direct Tajweed coloring when toggle is active
        if (color == null && showTajwidColors && tajwidRule != null && tajwidRule.hasRule) {
          color = tajwidRule.color;
        } else if (color == null && isPenWord) {
          color = (tajwidRule != null && tajwidRule.hasRule)
              ? tajwidRule.color
              : const Color(0xFF0EA5E9);
        }

        if (isPenWord) {
          final box = page.wordBoxView(w.index, layout: l);
          final padRect = Rect.fromLTRB(
            box.x0 - 2.0,
            box.y0 - 2.0,
            box.x1 + 2.0,
            box.y1 + 2.0,
          );
          final focusColor = (tajwidRule != null && tajwidRule.hasRule)
              ? tajwidRule.color
              : const Color(0xFF0EA5E9);
          canvas.drawRRect(
            RRect.fromRectAndRadius(padRect, const Radius.circular(4.0)),
            Paint()..color = focusColor.withValues(alpha: 0.14),
          );
          canvas.drawRRect(
            RRect.fromRectAndRadius(padRect, const Radius.circular(4.0)),
            Paint()
              ..color = focusColor.withValues(alpha: 0.85)
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1.2,
          );

          if (tajwidRule != null && tajwidRule.hasRule) {
            final badgeTp = TextPainter(
              text: TextSpan(
                text: tajwidRule.code,
                style: const TextStyle(
                  fontSize: 7.5,
                  fontWeight: FontWeight.w800,
                  color: Colors.white,
                ),
              ),
              textDirection: TextDirection.ltr,
            )..layout();
            final bw = badgeTp.width + 6.0;
            final bh = badgeTp.height + 2.0;
            final badgeRect = RRect.fromRectAndRadius(
              Rect.fromLTWH(padRect.center.dx - bw * 0.5, padRect.top - bh - 1.5, bw, bh),
              const Radius.circular(3.5),
            );
            canvas.drawRRect(badgeRect, Paint()..color = tajwidRule.color);
            badgeTp.paint(
              canvas,
              Offset(padRect.center.dx - badgeTp.width * 0.5, padRect.top - bh - 0.5),
            );
          }
        }

        if (color == null) continue;

        _wordFillPaint.color = color;
        QvpPlacement? curQ;
        bool open = false;
        final end = w.firstPath + w.nPaths;

        for (var p = w.firstPath; p < end; p++) {
          final q = cache.placementOfPath[p] ?? QvpPlacement.identity;
          if (!open || curQ != q) {
            if (open) canvas.restore();
            canvas.save();
            canvas.translate(ox + q.dx * ls, oy + q.dy * ls);
            canvas.scale(ls * q.kx, ls * q.ky);
            open = true;
            curQ = q;
          }
          final path = page.path(p);
          // 1. Wipe out underlying black raster ink & bilinear edge bleed:
          canvas.drawPath(path, _wordEraserStrokePaint);
          canvas.drawPath(path, _wordEraserFillPaint);
          // 2. Draw pristine, crisp colored vector glyph:
          canvas.drawPath(path, _wordFillPaint);
        }
        if (open) canvas.restore();
      }
    }
  }

  /// Single-pass overlay: Paints Ayah audio indicators (loading ring, stop icon).
  ///
  /// The rotating buffering arc is NOT painted here: it lives on an isolated
  /// top layer driven only by the spinner controller, so its 60–120Hz ticks
  /// repaint just that tiny painter instead of re-recording this whole page.
  /// This painter redraws only when audio state actually changes (ring/icon).
  static void paintAyahMarks(
    Canvas canvas,
    QvpPage page,
    QvpLayout? layout, {
    required AppState app,
    required Color surfaceColor,
    required Color goldColor,
    Color? neutralRingColor,
    Color? ayahHighlightColor,
    HighlightingController? controller,
    bool paintNeutral = true,
    bool paintActive = true,
  }) {
    if (page.isDisposed) return;
    if (!paintNeutral && !paintActive) return;
    if (!paintNeutral &&
        (controller == null ||
            controller.audioSurah == null ||
            controller.audioAyah == null)) {
      return;
    }
    final l = layout ?? page.currentLayout;
    if (l == null) return;

    final marks = page.ayahMarksView();
    if (marks.isEmpty) return;

    final Color greenBtnColor = app.colors.primary;

    final ringColor = neutralRingColor ??
        (app.isDarkMode
            ? const Color(0xFF94A3B8).withValues(alpha: 0.30)
            : const Color(0xFF64748B).withValues(alpha: 0.35));

    for (final m in marks) {
      final bool isThisBuffering = paintActive &&
          controller != null &&
          controller.isAyahAudioBuffering(m.surah, m.ayah);
      final bool isThisPlaying = paintActive &&
          controller != null &&
          controller.isAyahAudioPlaying(m.surah, m.ayah);

      if (!isThisBuffering && !isThisPlaying && !paintNeutral) continue;

      final center = Offset(m.cx, m.cy);
      final double customR = m.r * 0.80;

      if (isThisBuffering) {
        _headerFillPaint.color = surfaceColor;
        canvas.drawCircle(center, customR - 0.5, _headerFillPaint);

        _ringPaint.color = greenBtnColor;
        _ringPaint.strokeWidth = 1.2;
        canvas.drawCircle(center, customR, _ringPaint);
      } else if (isThisPlaying) {
        _headerFillPaint.color = surfaceColor;
        canvas.drawCircle(center, customR - 0.5, _headerFillPaint);

        _ringPaint.color = greenBtnColor;
        _ringPaint.strokeWidth = 1.2;
        canvas.drawCircle(center, customR, _ringPaint);

        final double stopHalf = customR * 0.32;
        _goldPaint.color = greenBtnColor;
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(
              center: center,
              width: stopHalf * 2,
              height: stopHalf * 2,
            ),
            Radius.circular(stopHalf * 0.25),
          ),
          _goldPaint,
        );
      } else if (paintNeutral) {
        if (app.isKidsMode) {
          // Toybox Glossy Kids Mode: cheerful pastel gold / mint / sky rosettes
          const List<(Color, Color)> kidsRosettes = [
            (Color(0xFFFDE68A), Color(0xFFF59E0B)), // Sunny Gold
            (Color(0xFFA7F3D0), Color(0xFF10B981)), // Mint Green
            (Color(0xFFBAE6FD), Color(0xFF38BDF8)), // Sky Blue
          ];
          final (Color fillCol, Color strokeCol) =
              kidsRosettes[m.ayah % kidsRosettes.length];
          _headerFillPaint.color = fillCol.withValues(alpha: 0.32);
          canvas.drawCircle(center, customR + 0.5, _headerFillPaint);
          _ringPaint.color = strokeCol.withValues(alpha: 0.82);
          _ringPaint.strokeWidth = 1.45;
          canvas.drawCircle(center, customR + 0.5, _ringPaint);
        } else {
          // Normal state: ring color stays strictly consistent and neutral.
          // It NEVER changes color on completion or during recitation highlighting.
          _ringPaint.color = ringColor;
          _ringPaint.strokeWidth = 1.0;
          canvas.drawCircle(center, customR, _ringPaint);
        }
      }
    }
  }

  /// Paints manual reading pins (gold primary ribbon) and categorized bookmarks
  /// directly onto bookmarked ayahs and page corners.
  static void paintBookmarks(
    Canvas canvas,
    QvpPage page,
    QvpLayout? layout, {
    required List<QuranBookmark> pageBookmarks,
  }) {
    if (page.isDisposed || pageBookmarks.isEmpty) return;

    final bool hasPrimaryPin = pageBookmarks.any((b) => b.isPrimaryPin);
    if (hasPrimaryPin) {
      // Classic notched ribbon at top-right page margin
      const double rx = 14.0;
      const double rw = 13.0;
      const double rh = 21.0;
      final Path ribbon = Path()
        ..moveTo(rx, 0)
        ..lineTo(rx + rw, 0)
        ..lineTo(rx + rw, rh)
        ..lineTo(rx + rw / 2, rh - 5.5)
        ..lineTo(rx, rh)
        ..close();
      _goldPaint.color = BookmarkCategory.khatam.color;
      canvas.drawPath(ribbon, _goldPaint);
      _ringPaint
        ..color = Colors.white.withValues(alpha: 0.75)
        ..strokeWidth = 0.8;
      canvas.drawPath(ribbon, _ringPaint);
    }

    final marks = page.ayahMarksView();
    if (marks.isEmpty) return;

    final Map<String, QuranBookmark> byKey = {
      for (final b in pageBookmarks) '${b.surah}:${b.ayah}': b,
    };

    for (final m in marks) {
      final bm = byKey['${m.surah}:${m.ayah}'];
      if (bm == null) continue;

      final Color badgeColor = bm.category.color;
      final center = Offset(m.cx, m.cy);
      final double r = m.r * 0.92;

      _ringPaint
        ..color = badgeColor
        ..strokeWidth = bm.isPrimaryPin ? 2.0 : 1.6;
      canvas.drawCircle(center, r, _ringPaint);

      // Tiny notched bookmark tag anchored above the ayah medallion
      final double tagW = math.max(6.4, m.r * 0.72);
      final double tagH = math.max(8.5, m.r * 0.96);
      final double left = m.cx - tagW / 2;
      final double top = m.cy - r - tagH * 0.65;
      final Path tag = Path()
        ..moveTo(left, top)
        ..lineTo(left + tagW, top)
        ..lineTo(left + tagW, top + tagH)
        ..lineTo(left + tagW / 2, top + tagH * 0.72)
        ..lineTo(left, top + tagH)
        ..close();
      _goldPaint.color = badgeColor;
      canvas.drawPath(tag, _goldPaint);
    }
  }

  /// Single-pass overlay: Paints onboarding Tajweed tutorial tooltip ("اضغط هنا") beneath yellow words.
  static void paintTajweedTooltip(
    Canvas canvas,
    Size size,
    QvpPage page,
    QvpLayout? layout, {
    required AppState app,
    required Color goldColor,
    required List<int> yellowWords,
  }) {
    if (app.hasClickedTajweedWord ||
        app.currentMode != AppMode.tajweed ||
        page.isDisposed ||
        yellowWords.isEmpty) {
      return;
    }

    final l = layout ?? page.currentLayout ?? page.readLayout();
    if (l == null) return;

    final textPainter = _getTooltipTextPainter(app.isArabic);
    final tooltipWidth = textPainter.width;
    final tooltipHeight = (textPainter.height + 2).roundToDouble();

    final double maxW = l.contentW > 0 ? l.contentW : size.width;

    // Badge geometry is cached per (page, layout, yellowWords) with zero full-page FFI calls.
    if (!identical(page, _tooltipCachePage) ||
        !identical(l, _tooltipCacheLayout) ||
        !listEquals(yellowWords, _tooltipCacheWords)) {
      _tooltipCachePage = page;
      _tooltipCacheLayout = l;
      _tooltipCacheWords = yellowWords;
      _tooltipCacheBadges = _computeTooltipBadges(
        page,
        l,
        yellowWords,
        tooltipWidth: tooltipWidth,
        tooltipHeight: tooltipHeight,
        maxW: maxW,
      );
    }
    final badges = _tooltipCacheBadges;
    if (badges == null || badges.isEmpty) return;

    _tooltipBgPaint.color = goldColor;
    for (final (rawX, by) in badges) {
      final double bx = rawX.roundToDouble();

      final bgRect = RRect.fromLTRBR(
        bx,
        by,
        bx + tooltipWidth,
        by + tooltipHeight,
        _tooltipRadius,
      );

      canvas.drawRRect(bgRect, _tooltipBgPaint);
      textPainter.paint(canvas, Offset(bx, by + 1.0));
    }
  }

  static QvpPage? _tooltipCachePage;
  static QvpLayout? _tooltipCacheLayout;
  static List<int>? _tooltipCacheWords;
  static List<(double, double)>? _tooltipCacheBadges;

  /// Resolves badge positions for the current yellow words: one badge per
  /// ayah, placed beneath its first word's line, then spread apart so badges
  /// never overlap and stay inside the content bounds.
  static List<(double, double)> _computeTooltipBadges(
    QvpPage page,
    QvpLayout layout,
    List<int> yellowWords, {
    required double tooltipWidth,
    required double tooltipHeight,
    required double maxW,
  }) {
    final Set<int> seenAyahs = {};
    final Map<int, List<int>> wordsByLine = {};
    for (final wordIdx in yellowWords) {
      if (wordIdx < 0 || wordIdx >= page.words.length) continue;
      final w = page.words[wordIdx];
      final ayahKey = QuranCoordinate.packAyahKey(w.surah, w.ayah);
      if (seenAyahs.add(ayahKey)) {
        final line = w.line;
        (wordsByLine[line] ??= []).add(wordIdx);
      }
    }

    const double minGap = 2.0;

    final badges = <(double, double)>[];
    for (final wordsOnLine in wordsByLine.values) {
      final List<_BadgePosition> lineBadges = [];

      for (final wordIdx in wordsOnLine) {
        final box = page.wordBoxView(wordIdx, layout: layout);
        final double centerX = (box.x0 + box.x1) / 2.0;
        final double idealX = centerX - tooltipWidth / 2.0;
        final double tooltipY = (box.y1 + 1.0).roundToDouble();

        lineBadges.add(_BadgePosition(x: idealX, y: tooltipY));
      }

      if (lineBadges.length > 1) {
        lineBadges.sort((a, b) => a.x.compareTo(b.x));

        for (int i = 0; i < lineBadges.length - 1; i++) {
          final cur = lineBadges[i];
          final next = lineBadges[i + 1];
          if (cur.x + tooltipWidth + minGap > next.x) {
            final overlap = (cur.x + tooltipWidth + minGap) - next.x;
            cur.x -= overlap / 2.0;
            next.x += overlap / 2.0;
          }
        }

        for (int i = 1; i < lineBadges.length; i++) {
          if (lineBadges[i].x < lineBadges[i - 1].x + tooltipWidth + minGap) {
            lineBadges[i].x = lineBadges[i - 1].x + tooltipWidth + minGap;
          }
        }

        if (lineBadges.last.x + tooltipWidth > maxW - 4.0) {
          final shift = (lineBadges.last.x + tooltipWidth) - (maxW - 4.0);
          for (final b in lineBadges) {
            b.x -= shift;
          }
        }
        if (lineBadges.first.x < 4.0) {
          final shift = 4.0 - lineBadges.first.x;
          for (final b in lineBadges) {
            b.x += shift;
          }
        }
      } else if (lineBadges.isNotEmpty) {
        lineBadges.first.x = lineBadges.first.x
            .clamp(4.0, maxW - tooltipWidth - 4.0)
            .roundToDouble();
      }

      for (final badge in lineBadges) {
        badges.add((badge.x, badge.y));
      }
    }
    return badges;
  }
}

class _BadgePosition {
  double x;
  final double y;
  _BadgePosition({required this.x, required this.y});
}

class _LineHighlightGeometry {
  final RRect outerRRect;
  final List<({QvpWordInfo word, Rect rect})> wordRects;

  const _LineHighlightGeometry({
    required this.outerRRect,
    required this.wordRects,
  });
}

class _PageWordLayoutCache {
  final QvpLayout? layout;
  final Map<(int, int), List<QvpWordInfo>> wordsByAyah;
  final Map<(int, int), int> maxWordPerAyah;
  final Map<int, QvpPlacement> placementOfPath;
  final Map<int, MushafTajwidRuleInfo> tajwidByWordIdx;
  final Map<(int, int), List<_LineHighlightGeometry>> _lineGeometriesCache = {};

  _PageWordLayoutCache._({
    required this.layout,
    required this.wordsByAyah,
    required this.maxWordPerAyah,
    required this.placementOfPath,
    required this.tajwidByWordIdx,
  });

  factory _PageWordLayoutCache.fromPage(QvpPage page,
      [QvpLayout? currentLayout]) {
    final wordsByAyah = <(int, int), List<QvpWordInfo>>{};
    final maxWordPerAyah = <(int, int), int>{};
    final tajwidByWordIdx = <int, MushafTajwidRuleInfo>{};
    final int total = page.words.length;
    for (int i = 0; i < total; i++) {
      final w = page.words[i];
      final key = (w.surah, w.ayah);
      (wordsByAyah[key] ??= []).add(w);
      final currentMax = maxWordPerAyah[key] ?? 0;
      if (w.word > currentMax) {
        maxWordPerAyah[key] = w.word;
      }
      final nextWord = (i + 1 < total &&
              page.words[i + 1].surah == w.surah &&
              page.words[i + 1].ayah == w.ayah)
          ? page.words[i + 1].text
          : null;
      final rule = MushafTajwidAndLatinAnalyzer.analyzeWord(
        w.text,
        nextArabicWord: nextWord,
      );
      if (rule.hasRule) {
        tajwidByWordIdx[w.index] = rule;
      }
    }

    final placementOfPath = <int, QvpPlacement>{};
    if (!page.isDisposed) {
      try {
        final draws = page.layoutDrawList();
        final places = page.layoutPlacements();
        for (final d in draws) {
          if (d.placement >= 0 && d.placement < places.length) {
            placementOfPath[d.path] = places[d.placement];
          }
        }
      } catch (_) {}
    }

    return _PageWordLayoutCache._(
      layout: currentLayout,
      wordsByAyah: wordsByAyah,
      maxWordPerAyah: maxWordPerAyah,
      placementOfPath: placementOfPath,
      tajwidByWordIdx: tajwidByWordIdx,
    );
  }

  /// Lazily computes continuous midpoint-split line geometries for one ayah on demand,
  /// using zero-FFI layout box math via [QvpPage.wordBoxView].
  List<_LineHighlightGeometry> lineGeometriesFor(
    QvpPage page,
    int surah,
    int ayah,
  ) {
    final ayahKey = (surah, ayah);
    final existing = _lineGeometriesCache[ayahKey];
    if (existing != null) return existing;

    final ayahWords = wordsByAyah[ayahKey];
    if (ayahWords == null || ayahWords.isEmpty) {
      return _lineGeometriesCache[ayahKey] = const [];
    }

    final byLine = <int, List<QvpWordInfo>>{};
    for (final w in ayahWords) {
      (byLine[w.line] ??= []).add(w);
    }

    final list = <_LineHighlightGeometry>[];
    for (final lineWords in byLine.values) {
      if (lineWords.isEmpty) continue;
      if (lineWords.length > 1) {
        lineWords.sort((w1, w2) => w1.word.compareTo(w2.word));
      }
      final int k = lineWords.length;

      final boxes = List<QvpBox>.generate(
        k,
        (i) => page.wordBoxView(lineWords[i].index, layout: layout),
      );

      double lineX0 = double.infinity;
      double lineX1 = double.negativeInfinity;
      double lineY0 = double.infinity;
      double lineY1 = double.negativeInfinity;

      for (var i = 0; i < k; i++) {
        final b = boxes[i];
        if (b.x0 < lineX0) lineX0 = b.x0;
        if (b.x1 > lineX1) lineX1 = b.x1;
        if (b.y0 < lineY0) lineY0 = b.y0;
        if (b.y1 > lineY1) lineY1 = b.y1;
      }

      if (lineX1 <= lineX0 || lineY1 <= lineY0) continue;

      final outerRect = Rect.fromLTRB(lineX0, lineY0, lineX1, lineY1);
      final outerRRect =
          RRect.fromRectAndRadius(outerRect, MushafOverlays._highlightCornerRadius);

      final rects = <({QvpWordInfo word, Rect rect})>[];
      for (var i = 0; i < k; i++) {
        final w = lineWords[i];
        final b = boxes[i];

        final double right = (i == 0)
            ? lineX1
            : ((boxes[i - 1].x0 + b.x1) / 2.0).clamp(lineX0, lineX1);

        final double left = (i == k - 1)
            ? lineX0
            : ((b.x0 + boxes[i + 1].x1) / 2.0).clamp(lineX0, lineX1);

        final double minX = math.min(left, right);
        final double maxX = math.max(left, right);
        if (maxX > minX) {
          rects.add((
            word: w,
            rect: Rect.fromLTRB(minX, lineY0, maxX, lineY1),
          ));
        }
      }

      list.add(_LineHighlightGeometry(
        outerRRect: outerRRect,
        wordRects: rects,
      ));
    }

    return _lineGeometriesCache[ayahKey] = list;
  }
}
