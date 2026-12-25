import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../core/app_flavor.dart';
import 'kitabah_storage_service.dart';

enum KitabahWorksheetGuideMode {
  tracing,
  firstLetters,
  blank,
}

/// High-resolution A4 (1240×1754 px @ 150 DPI) Flutter Canvas renderer for:
/// 1. Printable Student Handwriting Sheet (Hasil Tulisan A4)
/// 2. Printable Arabic Calligraphy Practice Worksheet (Lembar Latihan A4)
/// 3. Printable Hafiz / Kitabah Exam Report Card (Rapor Kitabah A4)
class KitabahA4Renderer {
  KitabahA4Renderer._();

  static const double a4Width = 1240.0;
  static const double a4Height = 1754.0;
  static final Offset _qalamUnit = Offset(math.cos(-0.73), math.sin(-0.73));

  static String get flavorBrandTitle =>
      '${AppFlavorConfig.current.appName.toUpperCase()} KITABAH';

  static String get flavorDomain => switch (AppFlavorConfig.current.flavor) {
        AppFlavor.mihafiz => 'mi-hafiz.vercel.app',
        AppFlavor.mipray => 'mi-pray.vercel.app',
        AppFlavor.mistudio => 'mi-studio.vercel.app',
        _ => 'mi-qro.vercel.app',
      };

  static Color get flavorAccent => AppFlavorConfig.current.primaryColor;

  /// Paints a single calligraphic Qalam stroke with per-point pressure modulation.
  static void paintQalamStroke(
    Canvas canvas,
    List<Offset> points,
    Color color,
    double baseWidth, {
    List<double>? pressures,
  }) {
    if (points.isEmpty) return;
    final fillPaint = Paint()
      ..color = color
      ..style = PaintingStyle.fill
      ..isAntiAlias = true;

    double widthAt(int idx) {
      if (pressures == null || idx >= pressures.length) return baseWidth;
      final p = pressures[idx].clamp(0.45, 1.45);
      return (baseWidth * p).clamp(1.6, 36.0);
    }

    if (points.length == 1) {
      final u = _qalamUnit * (widthAt(0) * 0.56);
      final n = Offset(-u.dy, u.dx) * 0.52;
      final c = points.first;
      final diamond = Path()
        ..moveTo(c.dx - u.dx, c.dy - u.dy)
        ..lineTo(c.dx + n.dx, c.dy + n.dy)
        ..lineTo(c.dx + u.dx, c.dy + u.dy)
        ..lineTo(c.dx - n.dx, c.dy - n.dy)
        ..close();
      canvas.drawPath(diamond, fillPaint);
      return;
    }

    for (int i = 0; i < points.length - 1; i++) {
      final p0 = points[i];
      final p1 = points[i + 1];
      if ((p1 - p0).distanceSquared < 0.01) continue;
      final u0 = _qalamUnit * (widthAt(i) * 0.56);
      final u1 = _qalamUnit * (widthAt(i + 1) * 0.56);
      final quad = Path()
        ..moveTo(p0.dx - u0.dx, p0.dy - u0.dy)
        ..lineTo(p0.dx + u0.dx, p0.dy + u0.dy)
        ..lineTo(p1.dx + u1.dx, p1.dy + u1.dy)
        ..lineTo(p1.dx - u1.dx, p1.dy - u1.dy)
        ..close();
      canvas.drawPath(quad, fillPaint);
    }

    final spinePaint = Paint()
      ..color = color
      ..strokeWidth = math.max(1.6, baseWidth * 0.24)
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;
    final spine = Path()..moveTo(points.first.dx, points.first.dy);
    for (int i = 1; i < points.length; i++) {
      spine.lineTo(points[i].dx, points[i].dy);
    }
    canvas.drawPath(spine, spinePaint);
  }

  /// Paints a smooth Round pen stroke with optional pressure modulation.
  static void paintRoundStroke(
    Canvas canvas,
    List<Offset> points,
    Color color,
    double baseWidth, {
    List<double>? pressures,
  }) {
    if (points.isEmpty) return;
    if (points.length == 1) {
      canvas.drawCircle(
        points.first,
        baseWidth / 2,
        Paint()..color = color,
      );
      return;
    }
    final bool hasPressure = pressures != null &&
        pressures.length == points.length &&
        pressures.any((p) => (p - 1.0).abs() > 0.06);
    if (!hasPressure) {
      final path = Path()..moveTo(points.first.dx, points.first.dy);
      for (int i = 1; i < points.length - 1; i++) {
        final mid = (points[i] + points[i + 1]) / 2;
        path.quadraticBezierTo(points[i].dx, points[i].dy, mid.dx, mid.dy);
      }
      path.lineTo(points.last.dx, points.last.dy);
      canvas.drawPath(
        path,
        Paint()
          ..color = color
          ..strokeWidth = baseWidth
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..style = PaintingStyle.stroke,
      );
      return;
    }
    for (int i = 0; i < points.length - 1; i++) {
      final w = (baseWidth * ((pressures[i] + pressures[i + 1]) * 0.5))
          .clamp(1.5, 36.0);
      canvas.drawLine(
        points[i],
        points[i + 1],
        Paint()
          ..color = color
          ..strokeWidth = w
          ..strokeCap = StrokeCap.round,
      );
    }
  }

  /// 1. Renders an A4 print-ready student handwriting sheet (.PNG).
  static Future<Uint8List?> renderA4ArtworkPng({
    required String surahName,
    required int surah,
    required int ayah,
    required String arabicText,
    required String fontFamily,
    required double lineHeight,
    required String khatLabel,
    required Size sourceCanvasSize,
    required List<KitabahStrokeData> strokes,
    required bool includeGuideUnderlay,
    String? translationText,
    int? score,
    String? studentName,
    required bool isId,
  }) async {
    final rec = ui.PictureRecorder();
    final canvas = Canvas(rec, const Rect.fromLTWH(0, 0, a4Width, a4Height));

    // Crisp print-friendly white A4 sheet
    canvas.drawRect(
      const Rect.fromLTWH(0, 0, a4Width, a4Height),
      Paint()..color = Colors.white,
    );

    final accent = flavorAccent;
    _drawA4FrameAndHeader(
      canvas: canvas,
      accent: accent,
      subtitle: '$surahName ($surah:$ayah)  •  $khatLabel',
      studentName: studentName,
      isId: isId,
    );

    // Artwork box
    const Rect artRect = Rect.fromLTWH(76, 290, a4Width - 152, 980);
    canvas.drawRRect(
      RRect.fromRectAndRadius(artRect, const Radius.circular(24)),
      Paint()..color = const Color(0xFFFAFBF9),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(artRect, const Radius.circular(24)),
      Paint()
        ..color = accent.withValues(alpha: 0.25)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0,
    );

    // Subtle Khat proportion baselines inside art box
    _drawProportionGuides(canvas, artRect);

    // Optional faint reference guide
    if (includeGuideUnderlay && arabicText.isNotEmpty) {
      final double refFontSize =
          (arabicText.length <= 28 ? 112.0 : (arabicText.length <= 75 ? 84.0 : 62.0));
      final tp = TextPainter(
        text: TextSpan(
          text: arabicText,
          style: TextStyle(
            fontFamily: fontFamily,
            fontFamilyFallback: const ['HafsSmart', 'AmiriQuran'],
            fontSize: refFontSize,
            height: lineHeight,
            color: const Color(0xFF0F172A).withValues(alpha: 0.14),
          ),
        ),
        textDirection: TextDirection.rtl,
        textAlign: TextAlign.center,
      )..layout(maxWidth: artRect.width - 48);
      tp.paint(
        canvas,
        Offset(
          artRect.left + (artRect.width - tp.width) / 2,
          artRect.top + (artRect.height - tp.height) / 2,
        ),
      );
    }

    // Scale user strokes cleanly into artRect (remapping light-on-dark colors for white paper)
    if (strokes.isNotEmpty) {
      final double sx = artRect.width / math.max(1.0, sourceCanvasSize.width);
      final double sy = artRect.height / math.max(1.0, sourceCanvasSize.height);
      final double sFit = math.min(sx, sy);
      final double offX =
          artRect.left + (artRect.width - sourceCanvasSize.width * sFit) / 2;
      final double offY =
          artRect.top + (artRect.height - sourceCanvasSize.height * sFit) / 2;

      canvas.save();
      canvas.clipRRect(RRect.fromRectAndRadius(artRect, const Radius.circular(24)));
      canvas.translate(offX, offY);
      canvas.scale(sFit);
      for (final st in strokes) {
        Color c = Color(st.colorArgb);
        // Ensure white/very light strokes written on Dark Paper remain visible on white A4 print
        if (c.computeLuminance() > 0.78) {
          c = const Color(0xFF0F172A);
        }
        if (st.isQalam) {
          paintQalamStroke(canvas, st.points, c, st.width, pressures: st.pressures);
        } else {
          paintRoundStroke(canvas, st.points, c, st.width, pressures: st.pressures);
        }
      }
      canvas.restore();
    }

    // Reference model + Translation block below artwork
    double curY = 1300;
    if (arabicText.isNotEmpty) {
      final modelTp = TextPainter(
        text: TextSpan(
          text: arabicText,
          style: TextStyle(
            fontFamily: fontFamily,
            fontFamilyFallback: const ['HafsSmart', 'AmiriQuran'],
            fontSize: arabicText.length > 90 ? 30 : 38,
            height: 1.65,
            color: const Color(0xFF0F172A),
          ),
        ),
        textDirection: TextDirection.rtl,
        textAlign: TextAlign.center,
        maxLines: 3,
        ellipsis: '...',
      )..layout(maxWidth: a4Width - 160);
      modelTp.paint(canvas, Offset((a4Width - modelTp.width) / 2, curY));
      curY += modelTp.height + 16;
    }

    if (translationText != null && translationText.isNotEmpty) {
      final transTp = TextPainter(
        text: TextSpan(
          text: '"$translationText"',
          style: const TextStyle(
            color: Color(0xFF475569),
            fontSize: 22,
            height: 1.45,
            fontStyle: FontStyle.italic,
          ),
        ),
        textDirection: TextDirection.ltr,
        textAlign: TextAlign.center,
        maxLines: 3,
        ellipsis: '...',
      )..layout(maxWidth: a4Width - 180);
      transTp.paint(canvas, Offset((a4Width - transTp.width) / 2, curY));
    }

    // Score & Teacher signature footer
    _drawSignatureAndFooter(
      canvas: canvas,
      accent: accent,
      score: score,
      isId: isId,
    );

    return _encodeToPng(rec);
  }

  /// 2. Renders an A4 Printable Practice Worksheet (Lembar Latihan Menulis A4).
  static Future<Uint8List?> renderA4WorksheetPng({
    required String surahName,
    required int surah,
    required int ayah,
    required String arabicText,
    required String firstLettersText,
    required String fontFamily,
    required String khatLabel,
    required KitabahWorksheetGuideMode guideMode,
    String? translationText,
    required bool isId,
  }) async {
    final rec = ui.PictureRecorder();
    final canvas = Canvas(rec, const Rect.fromLTWH(0, 0, a4Width, a4Height));

    canvas.drawRect(
      const Rect.fromLTWH(0, 0, a4Width, a4Height),
      Paint()..color = Colors.white,
    );

    final accent = flavorAccent;
    final String modeLabel = switch (guideMode) {
      KitabahWorksheetGuideMode.tracing =>
        isId ? 'Lembar Tracing Penuh' : 'Full Tracing Worksheet',
      KitabahWorksheetGuideMode.firstLetters =>
        isId ? 'Lembar Awal Kata' : 'First-Letters Worksheet',
      KitabahWorksheetGuideMode.blank =>
        isId ? "Lembar Imla' (Kosong)" : "Imla' Blank Worksheet",
    };

    _drawA4FrameAndHeader(
      canvas: canvas,
      accent: accent,
      subtitle: '$modeLabel  •  $surahName ($surah:$ayah)  •  $khatLabel',
      studentName: null,
      isId: isId,
    );

    // Top Reference Model Card (Full opacity)
    const Rect modelRect = Rect.fromLTWH(76, 275, a4Width - 152, 200);
    canvas.drawRRect(
      RRect.fromRectAndRadius(modelRect, const Radius.circular(18)),
      Paint()..color = accent.withValues(alpha: 0.06),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(modelRect, const Radius.circular(18)),
      Paint()
        ..color = accent.withValues(alpha: 0.35)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0,
    );

    final double modelFontSize = arabicText.length <= 45
        ? 50.0
        : (arabicText.length <= 95 ? 38.0 : 30.0);
    final modelTp = TextPainter(
      text: TextSpan(
        text: arabicText,
        style: TextStyle(
          fontFamily: fontFamily,
          fontFamilyFallback: const ['HafsSmart', 'AmiriQuran'],
          fontSize: modelFontSize,
          height: 1.6,
          color: const Color(0xFF0F172A),
        ),
      ),
      textDirection: TextDirection.rtl,
      textAlign: TextAlign.center,
      maxLines: 2,
      ellipsis: '...',
    )..layout(maxWidth: modelRect.width - 40);
    modelTp.paint(
      canvas,
      Offset(
        modelRect.left + (modelRect.width - modelTp.width) / 2,
        modelRect.top + 22,
      ),
    );

    if (translationText != null && translationText.isNotEmpty) {
      final trTp = TextPainter(
        text: TextSpan(
          text: translationText,
          style: const TextStyle(
            color: Color(0xFF475569),
            fontSize: 18,
            fontStyle: FontStyle.italic,
          ),
        ),
        textDirection: TextDirection.ltr,
        textAlign: TextAlign.center,
        maxLines: 2,
        ellipsis: '...',
      )..layout(maxWidth: modelRect.width - 48);
      trTp.paint(
        canvas,
        Offset(
          modelRect.left + (modelRect.width - trTp.width) / 2,
          modelRect.bottom - trTp.height - 14,
        ),
      );
    }

    // 5 Practice Rows with Khat proportion guides & progressive tracing opacity
    const int rowCount = 5;
    const double startY = 505;
    const double rowH = 195;
    const double gapY = 18;

    for (int r = 0; r < rowCount; r++) {
      final Rect rowRect = Rect.fromLTWH(
        76,
        startY + r * (rowH + gapY),
        a4Width - 152,
        rowH,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(rowRect, const Radius.circular(14)),
        Paint()..color = Colors.white,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(rowRect, const Radius.circular(14)),
        Paint()
          ..color = const Color(0xFFCBD5E1)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6,
      );

      // Row number badge (top-left)
      final numTp = TextPainter(
        text: TextSpan(
          text: '${r + 1}',
          style: TextStyle(
            color: accent,
            fontSize: 18,
            fontWeight: FontWeight.w800,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      numTp.paint(canvas, Offset(rowRect.left + 16, rowRect.top + 10));

      _drawProportionGuides(canvas, rowRect);

      String rowText = '';
      double rowAlpha = 0.0;
      if (guideMode == KitabahWorksheetGuideMode.tracing) {
        rowText = arabicText;
        // Progressive fading: rows 1-3 tracing, row 4 faint, row 5 self-practice!
        rowAlpha = switch (r) {
          0 => 0.28,
          1 => 0.22,
          2 => 0.16,
          3 => 0.10,
          _ => 0.0,
        };
      } else if (guideMode == KitabahWorksheetGuideMode.firstLetters) {
        rowText = firstLettersText;
        rowAlpha = r < 4 ? 0.24 : 0.0;
      }

      if (rowText.isNotEmpty && rowAlpha > 0.0) {
        final rTp = TextPainter(
          text: TextSpan(
            text: rowText,
            style: TextStyle(
              fontFamily: fontFamily,
              fontFamilyFallback: const ['HafsSmart', 'AmiriQuran'],
              fontSize: modelFontSize,
              height: 1.55,
              color: const Color(0xFF0F172A).withValues(alpha: rowAlpha),
            ),
          ),
          textDirection: TextDirection.rtl,
          textAlign: TextAlign.center,
          maxLines: 2,
          ellipsis: '...',
        )..layout(maxWidth: rowRect.width - 56);
        rTp.paint(
          canvas,
          Offset(
            rowRect.left + (rowRect.width - rTp.width) / 2,
            rowRect.top + (rowRect.height - rTp.height) / 2,
          ),
        );
      } else if (r == rowCount - 1) {
        final hintTp = TextPainter(
          text: TextSpan(
            text: isId
                ? 'Baris mandiri (tulis ulang tanpa panduan)'
                : 'Independent row (write from memory)',
            style: const TextStyle(
              color: Color(0xFF94A3B8),
              fontSize: 16,
              fontStyle: FontStyle.italic,
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        hintTp.paint(canvas, Offset(rowRect.left + 44, rowRect.top + 12));
      }
    }

    _drawSignatureAndFooter(
      canvas: canvas,
      accent: accent,
      score: null,
      isId: isId,
    );

    return _encodeToPng(rec);
  }

  /// 3. Renders an A4 Printable Multi-Ayah Exam / Portfolio Report Card (Rapor Kitabah A4).
  static Future<Uint8List?> renderA4ReportCardPng({
    required String reportTitle,
    required String surahName,
    required List<KitabahExamEntry> entries,
    required int totalWrittenAyahs,
    required int totalImlaPassed,
    required int averageScore,
    required String gradeLabel,
    required bool isId,
  }) async {
    final rec = ui.PictureRecorder();
    final canvas = Canvas(rec, const Rect.fromLTWH(0, 0, a4Width, a4Height));

    canvas.drawRect(
      const Rect.fromLTWH(0, 0, a4Width, a4Height),
      Paint()..color = Colors.white,
    );

    final accent = flavorAccent;
    _drawA4FrameAndHeader(
      canvas: canvas,
      accent: accent,
      subtitle: '$reportTitle  •  $surahName',
      studentName: null,
      isId: isId,
    );

    // Summary stats strip
    const Rect statsRect = Rect.fromLTWH(76, 285, a4Width - 152, 165);
    canvas.drawRRect(
      RRect.fromRectAndRadius(statsRect, const Radius.circular(20)),
      Paint()..color = accent.withValues(alpha: 0.08),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(statsRect, const Radius.circular(20)),
      Paint()
        ..color = accent.withValues(alpha: 0.35)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0,
    );

    final metrics = [
      (isId ? 'Rata-Rata Skor' : 'Average Score', '$averageScore%'),
      (isId ? 'Predikat' : 'Grade', gradeLabel.split(' ').first),
      (isId ? 'Ayat Tertulis' : 'Written Ayahs', '$totalWrittenAyahs'),
      (isId ? "Lulus Imla'" : "Imla' Passed", '$totalImlaPassed'),
    ];
    final colW = statsRect.width / metrics.length;
    for (int i = 0; i < metrics.length; i++) {
      final cx = statsRect.left + colW * i + colW / 2;
      final valTp = TextPainter(
        text: TextSpan(
          text: metrics[i].$2,
          style: TextStyle(
            color: accent,
            fontSize: 40,
            fontWeight: FontWeight.w900,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      valTp.paint(canvas, Offset(cx - valTp.width / 2, statsRect.top + 32));

      final lblTp = TextPainter(
        text: TextSpan(
          text: metrics[i].$1,
          style: const TextStyle(
            color: Color(0xFF475569),
            fontSize: 19,
            fontWeight: FontWeight.w700,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      lblTp.paint(canvas, Offset(cx - lblTp.width / 2, statsRect.top + 98));
    }

    // Table header
    double y = 490;
    final Rect headerRow = Rect.fromLTWH(76, y, a4Width - 152, 54);
    canvas.drawRRect(
      RRect.fromRectAndRadius(headerRow, const Radius.circular(12)),
      Paint()..color = accent,
    );
    _paintCell(canvas, isId ? 'No' : '#', 96, y + 14, Colors.white, bold: true);
    _paintCell(canvas, isId ? 'Surah & Ayat' : 'Surah & Ayah', 180, y + 14, Colors.white, bold: true);
    _paintCell(canvas, isId ? 'Skor' : 'Score', 760, y + 14, Colors.white, bold: true);
    _paintCell(canvas, 'Status', 930, y + 14, Colors.white, bold: true);
    y += 66;

    final maxRows = math.min(entries.length, 15);
    for (int i = 0; i < maxRows; i++) {
      final e = entries[i];
      final Rect rowRect = Rect.fromLTWH(76, y, a4Width - 152, 58);
      if (i.isEven) {
        canvas.drawRRect(
          RRect.fromRectAndRadius(rowRect, const Radius.circular(8)),
          Paint()..color = const Color(0xFFF8FAFC),
        );
      }
      _paintCell(canvas, '${i + 1}', 96, y + 16, const Color(0xFF334155));
      _paintCell(
        canvas,
        '$surahName • QS ${e.surah}:${e.ayah}',
        180,
        y + 16,
        const Color(0xFF0F172A),
        bold: true,
      );
      _paintCell(
        canvas,
        '${e.score}%',
        760,
        y + 16,
        e.score >= 70 ? const Color(0xFF059669) : const Color(0xFFD97706),
        bold: true,
      );
      _paintCell(
        canvas,
        e.passed
            ? (isId ? 'Lulus ✓' : 'Passed ✓')
            : (isId ? 'Latihan Lagi' : 'Review'),
        930,
        y + 16,
        e.passed ? const Color(0xFF059669) : const Color(0xFFDC2626),
        bold: true,
      );
      y += 62;
    }

    _drawSignatureAndFooter(
      canvas: canvas,
      accent: accent,
      score: averageScore,
      isId: isId,
    );

    return _encodeToPng(rec);
  }

  static void _drawA4FrameAndHeader({
    required Canvas canvas,
    required Color accent,
    required String subtitle,
    required String? studentName,
    required bool isId,
  }) {
    // Double ornamental border
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(34, 34, a4Width - 68, a4Height - 68),
        const Radius.circular(28),
      ),
      Paint()
        ..color = const Color(0xFFD4A017).withValues(alpha: 0.65)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3.5,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(48, 48, a4Width - 96, a4Height - 96),
        const Radius.circular(22),
      ),
      Paint()
        ..color = accent.withValues(alpha: 0.35)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6,
    );

    // Brand Title
    final titleTp = TextPainter(
      text: TextSpan(
        text: flavorBrandTitle,
        style: TextStyle(
          color: accent,
          fontSize: 34,
          fontWeight: FontWeight.w900,
          letterSpacing: 2.2,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    titleTp.paint(canvas, Offset((a4Width - titleTp.width) / 2, 76));

    // Subtitle
    final subTp = TextPainter(
      text: TextSpan(
        text: subtitle,
        style: const TextStyle(
          color: Color(0xFF334155),
          fontSize: 22,
          fontWeight: FontWeight.w700,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: a4Width - 160);
    subTp.paint(canvas, Offset((a4Width - subTp.width) / 2, 126));

    // Name & Date fill-in strip
    final now = DateTime.now();
    final dateStr =
        '${now.day.toString().padLeft(2, "0")}/${now.month.toString().padLeft(2, "0")}/${now.year}';
    final nameDisplay = (studentName != null && studentName.trim().isNotEmpty)
        ? studentName.trim()
        : '_______________________________';
    final infoTp = TextPainter(
      text: TextSpan(
        text: isId
            ? 'Nama Santri: $nameDisplay          Tanggal: $dateStr'
            : 'Student Name: $nameDisplay          Date: $dateStr',
        style: const TextStyle(
          color: Color(0xFF475569),
          fontSize: 20,
          fontWeight: FontWeight.w600,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: a4Width - 160);
    infoTp.paint(canvas, Offset(82, 198));

    canvas.drawLine(
      const Offset(76, 242),
      const Offset(a4Width - 76, 242),
      Paint()
        ..color = const Color(0xFFE2E8F0)
        ..strokeWidth = 2.0,
    );
  }

  static void _drawProportionGuides(Canvas canvas, Rect rect) {
    final baseY = rect.top + rect.height * 0.62;
    final ascY = rect.top + rect.height * 0.24;
    final descY = rect.top + rect.height * 0.84;

    canvas.drawLine(
      Offset(rect.left + 20, baseY),
      Offset(rect.right - 20, baseY),
      Paint()
        ..color = const Color(0xFF10B981).withValues(alpha: 0.35)
        ..strokeWidth = 1.6,
    );

    final dashedPaint = Paint()
      ..color = const Color(0xFF94A3B8).withValues(alpha: 0.35)
      ..strokeWidth = 1.2;
    for (final y in [ascY, descY]) {
      double x = rect.left + 20;
      while (x < rect.right - 28) {
        canvas.drawLine(
          Offset(x, y),
          Offset(math.min(x + 12, rect.right - 20), y),
          dashedPaint,
        );
        x += 22;
      }
    }
  }

  static void _drawSignatureAndFooter({
    required Canvas canvas,
    required Color accent,
    required int? score,
    required bool isId,
  }) {
    final String leftSign = isId
        ? 'Paraf Ustadz / Orang Tua:\n\n_______________________'
        : 'Teacher / Parent Sign:\n\n_______________________';
    final leftTp = TextPainter(
      text: TextSpan(
        text: leftSign,
        style: const TextStyle(
          color: Color(0xFF475569),
          fontSize: 18,
          height: 1.4,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    leftTp.paint(canvas, const Offset(90, a4Height - 205));

    final String rightInfo = score != null
        ? (isId ? 'Nilai Kitabah: $score%' : 'Kitabah Score: $score%')
        : (isId ? 'Nilai / Catatan: _________' : 'Score / Notes: _________');
    final rightTp = TextPainter(
      text: TextSpan(
        text: rightInfo,
        style: TextStyle(
          color: score != null ? accent : const Color(0xFF475569),
          fontSize: score != null ? 24 : 19,
          fontWeight: FontWeight.w800,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    rightTp.paint(canvas, Offset(a4Width - rightTp.width - 90, a4Height - 175));

    final footTp = TextPainter(
      text: TextSpan(
        text: '$flavorBrandTitle  •  $flavorDomain',
        style: const TextStyle(
          color: Color(0xFFD4A017),
          fontSize: 19,
          fontWeight: FontWeight.w800,
          letterSpacing: 1.0,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    footTp.paint(canvas, Offset((a4Width - footTp.width) / 2, a4Height - 92));
  }

  static void _paintCell(
    Canvas canvas,
    String text,
    double x,
    double y,
    Color color, {
    bool bold = false,
  }) {
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          color: color,
          fontSize: 21,
          fontWeight: bold ? FontWeight.w800 : FontWeight.w600,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, Offset(x, y));
  }

  static Future<Uint8List?> _encodeToPng(ui.PictureRecorder rec) async {
    final img =
        await rec.endRecording().toImage(a4Width.toInt(), a4Height.toInt());
    final data = await img.toByteData(format: ui.ImageByteFormat.png);
    img.dispose();
    return data?.buffer.asUint8List();
  }
}
