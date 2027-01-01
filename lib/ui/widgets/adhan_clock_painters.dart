import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/adhan_clock_service.dart';
import '../../core/hijri_calendar_helper.dart';
import '../../core/prayer_schedule_service.dart';

/// Original Mi-Pray procedural luminous architectural & celestial backdrop painter.
///
/// Renders atmospheric illuminated Islamic mosque panoramas, twilight clouds,
/// glowing colonnades, uplighted minarets, and celestial arcs across all 6
/// prayer-time sky phases — 100% original Flutter Canvas art with zero copied
/// stock photography.
class MiPraySkyHorizonPainter extends CustomPainter {
  final AdhanSceneTheme theme;
  final PrayerScheduleSnapshot snapshot;
  final DateTime now;
  final double ambientPhase; // 0..1 slow ambient animation

  const MiPraySkyHorizonPainter({
    required this.theme,
    required this.snapshot,
    required this.now,
    required this.ambientPhase,
  });

  static List<Color> skyColorsFor({
    required AdhanSceneTheme theme,
    required PrayerScheduleSnapshot snapshot,
    required DateTime now,
  }) {
    if (theme == AdhanSceneTheme.malamHemat) {
      return const [
        Color(0xFF020508),
        Color(0xFF051018),
        Color(0xFF081922),
      ];
    }

    final bool isBeforeFajr = now.isBefore(snapshot.fajr);
    final bool isFajrDawn = !isBeforeFajr && now.isBefore(snapshot.sunrise);
    final bool isMorning =
        !now.isBefore(snapshot.sunrise) && now.isBefore(snapshot.dhuhr);
    final bool isDhuhr =
        !now.isBefore(snapshot.dhuhr) && now.isBefore(snapshot.asr);
    final bool isAsr =
        !now.isBefore(snapshot.asr) && now.isBefore(snapshot.maghrib);
    final bool isMaghrib =
        !now.isBefore(snapshot.maghrib) && now.isBefore(snapshot.isha);

    if (theme == AdhanSceneTheme.kubahZamrud) {
      if (isFajrDawn) {
        return const [Color(0xFF07172A), Color(0xFF143A52), Color(0xFF7A4B3C)];
      }
      if (isMorning || isDhuhr) {
        return const [Color(0xFF062538), Color(0xFF0D5258), Color(0xFF287F72)];
      }
      if (isAsr || isMaghrib) {
        return const [Color(0xFF0C1838), Color(0xFF3E3468), Color(0xFFD96B43)];
      }
      return const [Color(0xFF040D1C), Color(0xFF0A2438), Color(0xFF15434E)];
    }

    if (theme == AdhanSceneTheme.mihrabAndalus) {
      if (isAsr || isMaghrib) {
        return const [Color(0xFF0E1026), Color(0xFF1F2B46), Color(0xFF5A3D28)];
      }
      if (isMorning || isDhuhr) {
        return const [Color(0xFF081B2C), Color(0xFF0F3B4D), Color(0xFF175E6E)];
      }
      return const [Color(0xFF060C1A), Color(0xFF0E1F36), Color(0xFF143248)];
    }

    // Default: Cakrawala Haram — rich nocturnal sapphire-indigo fading to warm golden horizon
    if (isFajrDawn) {
      return const [Color(0xFF060F24), Color(0xFF132C50), Color(0xFF4A4E69)];
    }
    if (isMorning) {
      return const [Color(0xFF071E38), Color(0xFF10415C), Color(0xFF2C6E78)];
    }
    if (isDhuhr) {
      return const [Color(0xFF071B34), Color(0xFF0D3A56), Color(0xFF1D5C6E)];
    }
    if (isAsr) {
      return const [Color(0xFF081630), Color(0xFF1A3658), Color(0xFF8C5528)];
    }
    if (isMaghrib) {
      return const [Color(0xFF080E24), Color(0xFF282048), Color(0xFF9E4432)];
    }
    return const [Color(0xFF040B1A), Color(0xFF0A1D3B), Color(0xFF163152)];
  }

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final colors = skyColorsFor(theme: theme, snapshot: snapshot, now: now);

    // 1. Rich multi-stop sky wash
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: colors,
          stops: const [0.0, 0.56, 1.0],
        ).createShader(rect),
    );

    // 2. Twinkling starfield
    _paintStarfield(canvas, size);

    // 3. Soft illuminated nocturnal clouds & celestial moon/sun
    if (theme != AdhanSceneTheme.malamHemat) {
      _paintClouds(canvas, size);
    }
    _paintCelestialBody(canvas, size);

    // 4. Scene-specific illuminated procedural mosque skyline
    switch (theme) {
      case AdhanSceneTheme.cakrawalaHaram:
        _paintCakrawalaHaramPanorama(canvas, size);
      case AdhanSceneTheme.kubahZamrud:
        _paintKubahZamrudPanorama(canvas, size);
      case AdhanSceneTheme.mihrabAndalus:
        _paintMihrabAndalusPattern(canvas, size);
      case AdhanSceneTheme.malamHemat:
        _paintMalamHematAccent(canvas, size);
    }

    // 5. Subtle top & bottom framing vignette so HUD & bottom dock stay crisp
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.black.withValues(alpha: 0.34),
            Colors.transparent,
            Colors.transparent,
            Colors.black.withValues(alpha: 0.88),
          ],
          stops: const [0.0, 0.22, 0.72, 1.0],
        ).createShader(rect),
    );
  }

  void _paintStarfield(Canvas canvas, Size size) {
    final rng = math.Random(1448);
    final int count = theme == AdhanSceneTheme.malamHemat ? 45 : 78;
    for (int i = 0; i < count; i++) {
      final dx = rng.nextDouble() * size.width;
      final dy = rng.nextDouble() * size.height * 0.56;
      final r = 0.55 + rng.nextDouble() * 1.35;
      final twinkle =
          0.45 + 0.55 * math.sin((ambientPhase * math.pi * 2) + (i * 0.87));
      final alpha = (0.18 + 0.52 * twinkle) *
          (theme == AdhanSceneTheme.malamHemat ? 0.55 : 0.90);
      canvas.drawCircle(
        Offset(dx, dy),
        r,
        Paint()..color = const Color(0xFFFEF3C7).withValues(alpha: alpha),
      );
    }
  }

  void _paintClouds(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final drift = math.sin(ambientPhase * math.pi * 2) * 14;
    final bool warmTint =
        theme == AdhanSceneTheme.kubahZamrud || !now.isBefore(snapshot.asr);

    final Color cloudCol = warmTint
        ? const Color(0xFFF59E0B).withValues(alpha: 0.14)
        : const Color(0xFF93C5FD).withValues(alpha: 0.11);

    final blobs = <Rect>[
      Rect.fromCenter(
        center: Offset(w * 0.62 + drift, h * 0.34),
        width: w * 0.30,
        height: h * 0.08,
      ),
      Rect.fromCenter(
        center: Offset(w * 0.76 + drift * 0.6, h * 0.39),
        width: w * 0.24,
        height: h * 0.065,
      ),
      Rect.fromCenter(
        center: Offset(w * 0.26 - drift * 0.8, h * 0.30),
        width: w * 0.26,
        height: h * 0.06,
      ),
    ];
    for (final r in blobs) {
      canvas.drawOval(
        r,
        Paint()
          ..shader = RadialGradient(
            colors: [cloudCol, Colors.transparent],
          ).createShader(r),
      );
    }
  }

  void _paintCelestialBody(Canvas canvas, Size size) {
    final center = Offset(size.width * 0.83, size.height * 0.25);
    final double r = math.min(14.0, size.shortestSide * 0.032);

    // Warm lunar bloom
    canvas.drawCircle(
      center,
      r * 4.2,
      Paint()
        ..shader = RadialGradient(
          colors: [
            const Color(0xFFFEF08A).withValues(alpha: 0.35),
            const Color(0xFFFDE68A).withValues(alpha: 0.08),
            Colors.transparent,
          ],
        ).createShader(Rect.fromCircle(center: center, radius: r * 4.2)),
    );

    final moonPath = Path()
      ..addOval(Rect.fromCircle(center: center, radius: r));
    final cutPath = Path()
      ..addOval(
        Rect.fromCircle(
          center: Offset(center.dx + r * 0.40, center.dy - r * 0.16),
          radius: r * 0.84,
        ),
      );
    final crescent = Path.combine(PathOperation.difference, moonPath, cutPath);
    canvas.drawPath(
      crescent,
      Paint()
        ..color = const Color(0xFFFEF9C3).withValues(
          alpha: theme == AdhanSceneTheme.malamHemat ? 0.55 : 0.96,
        ),
    );
  }

  /// Original Mi-Pray Scene 1: Luminous Illuminated Grand Sanctuary Panorama.
  ///
  /// Layered warm golden colonnade bloom, uplighted sandstone & emerald-beacon
  /// minarets, geometric Sanctuary Pavilion with golden calligraphy band, and
  /// sweeping glowing arch arcade along the horizon.
  void _paintCakrawalaHaramPanorama(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final horizonY = h * 0.68;

    // 1. Radiant warm amber-gold atmospheric horizon bloom
    final bloomRect = Rect.fromLTWH(0, horizonY - h * 0.22, w, h * 0.42);
    canvas.drawRect(
      bloomRect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.transparent,
            const Color(0xFFD97706).withValues(alpha: 0.24),
            const Color(0xFFF59E0B).withValues(alpha: 0.52),
            const Color(0xFFFDE68A).withValues(alpha: 0.34),
            const Color(0xFF0A0D12).withValues(alpha: 0.95),
          ],
          stops: const [0.0, 0.30, 0.58, 0.72, 1.0],
        ).createShader(bloomRect),
    );

    // 2. Distant city silhouette hills & towers
    final cityPaint = Paint()..color = const Color(0xFF0B1424).withValues(alpha: 0.85);
    final cityPath = Path()..moveTo(0, h);
    cityPath.lineTo(0, horizonY - h * 0.05);
    cityPath.lineTo(w * 0.14, horizonY - h * 0.08);
    cityPath.lineTo(w * 0.18, horizonY - h * 0.04);
    cityPath.lineTo(w * 0.56, horizonY - h * 0.04);
    cityPath.lineTo(w * 0.60, horizonY - h * 0.12);
    cityPath.lineTo(w * 0.67, horizonY - h * 0.12);
    cityPath.lineTo(w * 0.70, horizonY - h * 0.05);
    cityPath.lineTo(w * 0.82, horizonY - h * 0.14);
    cityPath.lineTo(w * 0.89, horizonY - h * 0.14);
    cityPath.lineTo(w * 0.92, horizonY - h * 0.05);
    cityPath.lineTo(w, horizonY - h * 0.07);
    cityPath.lineTo(w, h);
    cityPath.close();
    canvas.drawPath(cityPath, cityPaint);

    // 3. Left Illuminated Emerald-Crown Spire Tower (Mi-Pray original landmark)
    _drawIlluminatedSpireTower(
      canvas,
      baseCenter: Offset(w * 0.11, horizonY + h * 0.02),
      height: h * 0.44,
      emeraldBeacon: true,
    );

    // 4. Flanking Golden Uplighted Minarets
    _drawIlluminatedMinaret(
      canvas,
      baseCenter: Offset(w * 0.045, horizonY + h * 0.02),
      height: h * 0.30,
    );
    _drawIlluminatedMinaret(
      canvas,
      baseCenter: Offset(w * 0.54, horizonY + h * 0.01),
      height: h * 0.25,
    );
    _drawIlluminatedMinaret(
      canvas,
      baseCenter: Offset(w * 0.915, horizonY + h * 0.03),
      height: h * 0.42,
    );

    // 5. Sweeping Illuminated Golden Colonnade Arcade across the full horizon
    final arcadeTop = horizonY - h * 0.045;
    final arcadeH = h * 0.13;
    final arcadeRect = Rect.fromLTWH(0, arcadeTop, w, arcadeH);
    canvas.drawRect(
      arcadeRect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: const [
            Color(0xFFFDE68A),
            Color(0xFFF59E0B),
            Color(0xFFB45309),
            Color(0xFF291808),
          ],
          stops: const [0.0, 0.22, 0.62, 1.0],
        ).createShader(arcadeRect),
    );

    // Bright upper parapet cornice glow line
    canvas.drawLine(
      Offset(0, arcadeTop + 2),
      Offset(w, arcadeTop + 2),
      Paint()
        ..color = const Color(0xFFFFFBEB).withValues(alpha: 0.92)
        ..strokeWidth = 2.6,
    );

    // Repeated luminous arched niches along the colonnade
    final int archCount = (w / 24).floor().clamp(14, 42);
    final double step = w / archCount;
    for (int i = 0; i < archCount; i++) {
      final cx = step * (i + 0.5);
      final archW = step * 0.58;
      final archH = arcadeH * 0.54;
      final archR = RRect.fromRectAndCorners(
        Rect.fromCenter(
          center: Offset(cx, arcadeTop + arcadeH * 0.56),
          width: archW,
          height: archH,
        ),
        topLeft: Radius.circular(archW * 0.5),
        topRight: Radius.circular(archW * 0.5),
      );
      canvas.drawRRect(
        archR,
        Paint()..color = const Color(0xFF3A1D08).withValues(alpha: 0.68),
      );
      // Inner lantern light
      canvas.drawCircle(
        Offset(cx, arcadeTop + arcadeH * 0.42),
        archW * 0.22,
        Paint()..color = const Color(0xFFFEF3C7).withValues(alpha: 0.78),
      );
    }

    // 6. Central-Right Geometric Sanctuary Cube Pavilion (original minimalist vector emblem)
    final double pavSize = math.min(w * 0.17, h * 0.24).clamp(62.0, 128.0);
    final double pavLeft = w * 0.58;
    final double pavTop = horizonY - pavSize * 0.42;
    final pavRect = Rect.fromLTWH(pavLeft, pavTop, pavSize * 1.15, pavSize);

    // Subtle warm golden halo behind sanctuary
    canvas.drawCircle(
      pavRect.center,
      pavSize * 0.95,
      Paint()
        ..shader = RadialGradient(
          colors: [
            const Color(0xFFF59E0B).withValues(alpha: 0.34),
            Colors.transparent,
          ],
        ).createShader(
          Rect.fromCircle(center: pavRect.center, radius: pavSize * 0.95),
        ),
    );

    // Deep velvet obsidian sanctuary body with crisp perspective face
    final sideSplit = pavRect.left + pavRect.width * 0.64;
    final leftFace = Path()
      ..moveTo(pavRect.left, pavRect.top + 6)
      ..lineTo(sideSplit, pavRect.top)
      ..lineTo(sideSplit, pavRect.bottom)
      ..lineTo(pavRect.left, pavRect.bottom - 4)
      ..close();
    final rightFace = Path()
      ..moveTo(sideSplit, pavRect.top)
      ..lineTo(pavRect.right, pavRect.top + 9)
      ..lineTo(pavRect.right, pavRect.bottom - 5)
      ..lineTo(sideSplit, pavRect.bottom)
      ..close();

    canvas.drawPath(leftFace, Paint()..color = const Color(0xFF0A0C10));
    canvas.drawPath(rightFace, Paint()..color = const Color(0xFF14171F));

    // Luminous gold ornamental frieze band (Hizam)
    final bandPaint = Paint()
      ..color = const Color(0xFFFBBF24)
      ..strokeWidth = (pavSize * 0.075).clamp(4.0, 8.0)
      ..style = PaintingStyle.stroke;
    final bandY = pavRect.top + pavSize * 0.28;
    canvas.drawLine(
      Offset(pavRect.left + 1, bandY + 4),
      Offset(sideSplit, bandY),
      bandPaint,
    );
    canvas.drawLine(
      Offset(sideSplit, bandY),
      Offset(pavRect.right - 1, bandY + 6),
      bandPaint..color = const Color(0xFFD97706),
    );

    // Subtle geometric gold door accent on right face
    final doorRect = Rect.fromLTWH(
      sideSplit + pavRect.width * 0.08,
      pavRect.top + pavSize * 0.44,
      pavRect.width * 0.14,
      pavSize * 0.34,
    );
    canvas.drawRect(
      doorRect,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFFFDE68A), Color(0xFFB45309)],
        ).createShader(doorRect),
    );

    // Crisp rim highlight along top edge
    canvas.drawPath(
      Path()
        ..moveTo(pavRect.left, pavRect.top + 6)
        ..lineTo(sideSplit, pavRect.top)
        ..lineTo(pavRect.right, pavRect.top + 9),
      Paint()
        ..color = const Color(0xFFFDE68A).withValues(alpha: 0.45)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2,
    );

    // 7. Ground floor dark marble reflection strip below colonnade
    final floorTop = arcadeTop + arcadeH;
    canvas.drawRect(
      Rect.fromLTWH(0, floorTop, w, math.max(0.0, h - floorTop)),
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            const Color(0xFF1F160E),
            const Color(0xFF070A0E),
          ],
        ).createShader(Rect.fromLTWH(0, floorTop, w, math.max(1.0, h - floorTop))),
    );
  }

  /// Original Mi-Pray Scene 2: Illuminated Emerald Dome & Sunset Courtyard.
  void _paintKubahZamrudPanorama(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final baseY = h * 0.72;

    // Warm sunset/twilight horizon glow
    final glowRect = Rect.fromLTWH(0, baseY - h * 0.25, w, h * 0.42);
    canvas.drawRect(
      glowRect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.transparent,
            const Color(0xFFF59E0B).withValues(alpha: 0.28),
            const Color(0xFFFDE68A).withValues(alpha: 0.36),
            const Color(0xFF061614),
          ],
        ).createShader(glowRect),
    );

    // Majestic Emerald Dome on right-center
    final domeCx = w * 0.68;
    final domeW = math.min(w * 0.34, h * 0.40).clamp(110.0, 230.0);
    final domeH = domeW * 0.62;

    canvas.drawCircle(
      Offset(domeCx, baseY - domeH * 0.45),
      domeW * 0.75,
      Paint()
        ..shader = RadialGradient(
          colors: [
            const Color(0xFF10B981).withValues(alpha: 0.36),
            Colors.transparent,
          ],
        ).createShader(
          Rect.fromCircle(
            center: Offset(domeCx, baseY - domeH * 0.45),
            radius: domeW * 0.75,
          ),
        ),
    );

    final domePath = Path()
      ..moveTo(domeCx - domeW / 2, baseY + 10)
      ..cubicTo(
        domeCx - domeW * 0.48,
        baseY - domeH * 0.70,
        domeCx - domeW * 0.14,
        baseY - domeH * 0.94,
        domeCx,
        baseY - domeH,
      )
      ..cubicTo(
        domeCx + domeW * 0.14,
        baseY - domeH * 0.94,
        domeCx + domeW * 0.48,
        baseY - domeH * 0.70,
        domeCx + domeW / 2,
        baseY + 10,
      )
      ..close();

    canvas.drawPath(
      domePath,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: const [Color(0xFF10B981), Color(0xFF065F46), Color(0xFF022C22)],
        ).createShader(
          Rect.fromLTWH(domeCx - domeW / 2, baseY - domeH, domeW, domeH + 10),
        ),
    );
    canvas.drawPath(
      domePath,
      Paint()
        ..color = const Color(0xFF6EE7B7).withValues(alpha: 0.55)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6,
    );

    // Emerald-lit slender minarets
    _drawIlluminatedSpireTower(
      canvas,
      baseCenter: Offset(w * 0.10, baseY + 10),
      height: h * 0.40,
      emeraldBeacon: true,
    );
    _drawIlluminatedSpireTower(
      canvas,
      baseCenter: Offset(w * 0.90, baseY + 10),
      height: h * 0.44,
      emeraldBeacon: true,
    );

    // Illuminated arched courtyard gallery
    final galleryRect = Rect.fromLTWH(0, baseY - 12, w, h * 0.14);
    canvas.drawRect(
      galleryRect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: const [
            Color(0xFFFEF3C7),
            Color(0xFFD97706),
            Color(0xFF0B221D),
          ],
        ).createShader(galleryRect),
    );
    canvas.drawRect(
      Rect.fromLTWH(0, baseY + h * 0.11, w, h),
      Paint()..color = const Color(0xFF041110),
    );
  }

  /// Original Mi-Pray Scene 3: Rotating Rub el Hizb geometric mashrabiya.
  void _paintMihrabAndalusPattern(Canvas canvas, Size size) {
    final center = Offset(size.width * 0.5, size.height * 0.46);
    final maxR = size.longestSide * 0.46;
    final rot = ambientPhase * math.pi * 0.25;

    final linePaint = Paint()
      ..color = const Color(0xFFF59E0B).withValues(alpha: 0.13)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;

    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(rot);
    for (final scale in const [0.38, 0.64, 0.92]) {
      _drawRubElHizb(canvas, maxR * scale, linePaint);
    }
    canvas.restore();

    final archPaint = Paint()
      ..color = const Color(0xFF2DD4BF).withValues(alpha: 0.16)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6;
    final framePath = Path()
      ..moveTo(size.width * 0.06, size.height)
      ..lineTo(size.width * 0.06, size.height * 0.26)
      ..quadraticBezierTo(
        size.width * 0.06,
        size.height * 0.05,
        size.width * 0.5,
        size.height * 0.025,
      )
      ..quadraticBezierTo(
        size.width * 0.94,
        size.height * 0.05,
        size.width * 0.94,
        size.height * 0.26,
      )
      ..lineTo(size.width * 0.94, size.height);
    canvas.drawPath(framePath, archPaint);
  }

  void _paintMalamHematAccent(Canvas canvas, Size size) {
    final y = size.height * 0.76;
    canvas.drawLine(
      Offset(size.width * 0.10, y),
      Offset(size.width * 0.90, y),
      Paint()
        ..shader = LinearGradient(
          colors: [
            Colors.transparent,
            const Color(0xFF14B8A6).withValues(alpha: 0.28),
            Colors.transparent,
          ],
        ).createShader(Rect.fromLTWH(size.width * 0.10, y, size.width * 0.80, 1))
        ..strokeWidth = 1.1,
    );
  }

  void _drawIlluminatedMinaret(
    Canvas canvas, {
    required Offset baseCenter,
    required double height,
  }) {
    final shaftW = (height * 0.105).clamp(11.0, 22.0);
    final topY = baseCenter.dy - height;
    final shaftRect = Rect.fromLTWH(
      baseCenter.dx - shaftW / 2,
      topY + height * 0.22,
      shaftW,
      height * 0.78,
    );

    // Warm uplight aura
    canvas.drawCircle(
      Offset(baseCenter.dx, topY + height * 0.45),
      shaftW * 2.2,
      Paint()
        ..shader = RadialGradient(
          colors: [
            const Color(0xFFF59E0B).withValues(alpha: 0.26),
            Colors.transparent,
          ],
        ).createShader(
          Rect.fromCircle(
            center: Offset(baseCenter.dx, topY + height * 0.45),
            radius: shaftW * 2.2,
          ),
        ),
    );

    canvas.drawRect(
      shaftRect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
          colors: const [Color(0xFF78350F), Color(0xFFFDE68A), Color(0xFF92400E)],
        ).createShader(shaftRect),
    );

    // Twin balconies
    for (final frac in const [0.32, 0.56]) {
      final balRect = Rect.fromCenter(
        center: Offset(baseCenter.dx, topY + height * frac),
        width: shaftW * 1.55,
        height: 5.5,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(balRect, const Radius.circular(2.5)),
        Paint()..color = const Color(0xFFFEF3C7),
      );
    }

    // Spire finial
    final spire = Path()
      ..moveTo(baseCenter.dx - shaftW * 0.52, topY + height * 0.22)
      ..lineTo(baseCenter.dx, topY + height * 0.04)
      ..lineTo(baseCenter.dx + shaftW * 0.52, topY + height * 0.22)
      ..close();
    canvas.drawPath(spire, Paint()..color = const Color(0xFFF59E0B));
    canvas.drawLine(
      Offset(baseCenter.dx, topY + height * 0.04),
      Offset(baseCenter.dx, topY - 4),
      Paint()
        ..color = const Color(0xFFFDE68A)
        ..strokeWidth = 1.6,
    );
  }

  void _drawIlluminatedSpireTower(
    Canvas canvas, {
    required Offset baseCenter,
    required double height,
    required bool emeraldBeacon,
  }) {
    final towerW = (height * 0.17).clamp(18.0, 36.0);
    final topY = baseCenter.dy - height;
    final bodyRect = Rect.fromLTWH(
      baseCenter.dx - towerW / 2,
      topY + height * 0.28,
      towerW,
      height * 0.72,
    );

    canvas.drawRect(
      bodyRect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: const [Color(0xFF1F2937), Color(0xFF3F2B1A), Color(0xFF1C1917)],
        ).createShader(bodyRect),
    );
    canvas.drawRect(
      bodyRect,
      Paint()
        ..color = const Color(0xFFF59E0B).withValues(alpha: 0.45)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.1,
    );

    // Emerald illuminated lantern emblem near top
    if (emeraldBeacon) {
      final beaconCenter = Offset(baseCenter.dx, topY + height * 0.37);
      final beaconR = towerW * 0.34;
      canvas.drawCircle(
        beaconCenter,
        beaconR * 2.4,
        Paint()
          ..shader = RadialGradient(
            colors: [
              const Color(0xFF10B981).withValues(alpha: 0.55),
              Colors.transparent,
            ],
          ).createShader(
            Rect.fromCircle(center: beaconCenter, radius: beaconR * 2.4),
          ),
      );
      canvas.drawCircle(
        beaconCenter,
        beaconR,
        Paint()..color = const Color(0xFF34D399),
      );
      canvas.drawCircle(
        beaconCenter,
        beaconR,
        Paint()
          ..color = const Color(0xFFFDE68A)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2,
      );
    }

    // Golden stepped spire cap
    final spire = Path()
      ..moveTo(baseCenter.dx - towerW * 0.42, topY + height * 0.28)
      ..lineTo(baseCenter.dx - towerW * 0.16, topY + height * 0.12)
      ..lineTo(baseCenter.dx, topY)
      ..lineTo(baseCenter.dx + towerW * 0.16, topY + height * 0.12)
      ..lineTo(baseCenter.dx + towerW * 0.42, topY + height * 0.28)
      ..close();
    canvas.drawPath(
      spire,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: const [Color(0xFFFEF08A), Color(0xFFD97706)],
        ).createShader(
          Rect.fromLTWH(
            baseCenter.dx - towerW / 2,
            topY,
            towerW,
            height * 0.28,
          ),
        ),
    );
  }

  static void _drawRubElHizb(Canvas canvas, double radius, Paint paint) {
    final rect = Rect.fromCenter(
      center: Offset.zero,
      width: radius * 1.42,
      height: radius * 1.42,
    );
    canvas.drawRect(rect, paint);
    canvas.save();
    canvas.rotate(math.pi / 4);
    canvas.drawRect(rect, paint);
    canvas.restore();
    canvas.drawCircle(Offset.zero, radius * 0.50, paint);
  }

  @override
  bool shouldRepaint(covariant MiPraySkyHorizonPainter oldDelegate) {
    return oldDelegate.theme != theme ||
        oldDelegate.ambientPhase != ambientPhase ||
        oldDelegate.now.minute != now.minute ||
        oldDelegate.snapshot.city.id != snapshot.city.id;
  }
}

/// Original Mi-Pray "Astrolabe-Mihrab" Statement Analog Clock.
///
/// Museum-grade luxury Islamic timepiece featuring:
/// - Deep obsidian-emerald dial with double metallic champagne-gold bezel.
/// - Luminous outer Prayer Progress Halo showing real progress toward next prayer.
/// - Ornate original Mi-Pray 8-pointed Rub el Hizb + 12-petal arabesque gold
///   medallion rosette + live Qibla gold diamond marker.
/// - High-contrast luminous numerals (Latin or Eastern Arabic-Indic `١٢ ٣ ٦ ٩`).
/// - Sculpted ivory-gold hour/minute hands & fine gold filigree second hand.
class MiPrayAstrolabeClock extends StatelessWidget {
  final DateTime now;
  final double prayerProgress; // 0.0..1.0 between active and next prayer
  final double qiblaDegrees;
  final bool arabicNumerals;
  final double size;

  const MiPrayAstrolabeClock({
    super.key,
    required this.now,
    required this.prayerProgress,
    required this.qiblaDegrees,
    required this.arabicNumerals,
    required this.size,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _MiPrayAstrolabePainter(
          now: now,
          prayerProgress: prayerProgress.clamp(0.0, 1.0),
          qiblaDegrees: qiblaDegrees,
          arabicNumerals: arabicNumerals,
        ),
      ),
    );
  }
}

class _MiPrayAstrolabePainter extends CustomPainter {
  final DateTime now;
  final double prayerProgress;
  final double qiblaDegrees;
  final bool arabicNumerals;

  const _MiPrayAstrolabePainter({
    required this.now,
    required this.prayerProgress,
    required this.qiblaDegrees,
    required this.arabicNumerals,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = math.min(size.width, size.height) / 2;
    final dialRadius = radius * 0.93;

    // 1. Deep drop shadow + warm gold rim glow
    canvas.drawCircle(
      center.translate(0, 4),
      dialRadius * 1.02,
      Paint()
        ..color = Colors.black.withValues(alpha: 0.55)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 14),
    );

    // 2. Deep gloss obsidian-emerald face
    canvas.drawCircle(
      center,
      dialRadius,
      Paint()
        ..shader = RadialGradient(
          colors: const [
            Color(0xFF0A1D22),
            Color(0xFF061015),
            Color(0xFF04090D),
          ],
          stops: const [0.0, 0.55, 1.0],
        ).createShader(Rect.fromCircle(center: center, radius: dialRadius)),
    );

    // 3. Double Metallic Champagne-Gold Bezel
    canvas.drawCircle(
      center,
      dialRadius,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = (radius * 0.044).clamp(3.0, 7.0)
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color(0xFFFEF08A),
            Color(0xFFB45309),
            Color(0xFFFDE68A),
            Color(0xFF92400E),
            Color(0xFFFBBF24),
          ],
        ).createShader(Rect.fromCircle(center: center, radius: dialRadius)),
    );
    canvas.drawCircle(
      center,
      dialRadius * 0.94,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0
        ..color = const Color(0xFFFDE68A).withValues(alpha: 0.42),
    );

    // 4. Outer Luminous Prayer Progress Arc
    final arcRadius = radius * 0.985;
    if (prayerProgress > 0.01) {
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: arcRadius),
        -math.pi / 2,
        prayerProgress * math.pi * 2,
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = (radius * 0.022).clamp(2.0, 3.6)
          ..shader = const SweepGradient(
            startAngle: -math.pi / 2,
            endAngle: math.pi * 1.5,
            colors: [
              Color(0xFF2DD4BF),
              Color(0xFFFDE68A),
              Color(0xFFF59E0B),
              Color(0xFF2DD4BF),
            ],
          ).createShader(Rect.fromCircle(center: center, radius: arcRadius)),
      );
    }

    // 5. Ornate Inner Gold-Emerald Medallion Rosette (Original Mi-Pray Filigree)
    final innerR = dialRadius * 0.44;
    canvas.drawCircle(
      center,
      innerR,
      Paint()
        ..shader = RadialGradient(
          colors: [
            const Color(0xFF92400E).withValues(alpha: 0.65),
            const Color(0xFF451A03).withValues(alpha: 0.72),
            const Color(0xFF0A1D22).withValues(alpha: 0.88),
          ],
          stops: const [0.0, 0.72, 1.0],
        ).createShader(Rect.fromCircle(center: center, radius: innerR)),
    );

    canvas.save();
    canvas.translate(center.dx, center.dy);

    // Concentric filigree rings
    for (final f in const [1.0, 0.88, 0.56]) {
      canvas.drawCircle(
        Offset.zero,
        innerR * f,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = f == 1.0 ? 1.5 : 0.9
          ..color = const Color(0xFFFDE68A).withValues(alpha: f == 1.0 ? 0.82 : 0.48),
      );
    }

    // 8-pointed Rub el Hizb star + 12-petal arabesque rosette
    MiPraySkyHorizonPainter._drawRubElHizb(
      canvas,
      innerR * 0.80,
      Paint()
        ..color = const Color(0xFFFBBF24).withValues(alpha: 0.55)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0,
    );
    final petalPaint = Paint()
      ..color = const Color(0xFFFDE68A).withValues(alpha: 0.52)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0;
    for (int p = 0; p < 12; p++) {
      final a = (p * 30) * math.pi / 180.0;
      canvas.save();
      canvas.rotate(a);
      canvas.drawOval(
        Rect.fromCenter(
          center: Offset(0, -innerR * 0.42),
          width: innerR * 0.28,
          height: innerR * 0.56,
        ),
        petalPaint,
      );
      canvas.restore();
    }

    // Live Qibla gold-emerald diamond indicator on medallion rim
    final qiblaRad = (qiblaDegrees - 90) * math.pi / 180.0;
    final qPt = Offset(
      math.cos(qiblaRad) * innerR,
      math.sin(qiblaRad) * innerR,
    );
    canvas.save();
    canvas.translate(qPt.dx, qPt.dy);
    canvas.rotate(qiblaRad + math.pi / 2);
    final diamond = Path()
      ..moveTo(0, -4.5)
      ..lineTo(3.2, 0)
      ..lineTo(0, 4.5)
      ..lineTo(-3.2, 0)
      ..close();
    canvas.drawPath(diamond, Paint()..color = const Color(0xFF2DD4BF));
    canvas.restore();
    canvas.restore();

    // 6. Crisp 60-minute gold chapter ring ticks
    for (int i = 0; i < 60; i++) {
      final angle = (i * 6 - 90) * math.pi / 180.0;
      final bool isMajor = i % 5 == 0;
      final bool isCardinal = i % 15 == 0;
      final double outer = dialRadius * 0.93;
      final double inner =
          dialRadius * (isCardinal ? 0.84 : (isMajor ? 0.87 : 0.90));
      canvas.drawLine(
        Offset(
          center.dx + math.cos(angle) * inner,
          center.dy + math.sin(angle) * inner,
        ),
        Offset(
          center.dx + math.cos(angle) * outer,
          center.dy + math.sin(angle) * outer,
        ),
        Paint()
          ..color = isCardinal
              ? const Color(0xFFFEF3C7)
              : (isMajor
                  ? const Color(0xFFFBBF24).withValues(alpha: 0.90)
                  : const Color(0xFFFDE68A).withValues(alpha: 0.36))
          ..strokeWidth = isCardinal ? 2.4 : (isMajor ? 1.5 : 0.85)
          ..strokeCap = StrokeCap.round,
      );
    }

    // 7. High-contrast crisp numerals
    final numRadius = dialRadius * 0.72;
    final fontSize = (radius * 0.165).clamp(9.0, 26.0);
    for (int h = 1; h <= 12; h++) {
      final angle = (h * 30 - 90) * math.pi / 180.0;
      final label = arabicNumerals ? HijriDate.toArabicIndic(h) : '$h';
      final tp = TextPainter(
        text: TextSpan(
          text: label,
          style: TextStyle(
            fontFamily: 'Amiri',
            fontSize: h % 3 == 0 ? fontSize * 1.12 : fontSize * 0.98,
            fontWeight: FontWeight.w700,
            color: const Color(0xFFFFFBEB),
            height: 1.0,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(
        canvas,
        Offset(
          center.dx + math.cos(angle) * numRadius - tp.width / 2,
          center.dy + math.sin(angle) * numRadius - tp.height / 2,
        ),
      );
    }

    // 8. Smooth hands
    final double sec = now.second + (now.millisecond / 1000.0);
    final double min = now.minute + (sec / 60.0);
    final double hr = (now.hour % 12) + (min / 60.0);

    final double hourAngle = (hr * 30 - 90) * math.pi / 180.0;
    final double minAngle = (min * 6 - 90) * math.pi / 180.0;
    final double secAngle = (sec * 6 - 90) * math.pi / 180.0;

    // Sculpted Ivory-Gold Hour Hand
    _drawSculptedHand(
      canvas: canvas,
      center: center,
      angle: hourAngle,
      length: dialRadius * 0.52,
      tail: dialRadius * 0.12,
      baseWidth: (radius * 0.058).clamp(3.0, 8.0),
      fillColor: const Color(0xFFFFFBEB),
      borderColor: const Color(0xFFD97706),
    );

    // Sculpted Luminous Minute Hand
    _drawSculptedHand(
      canvas: canvas,
      center: center,
      angle: minAngle,
      length: dialRadius * 0.76,
      tail: dialRadius * 0.15,
      baseWidth: (radius * 0.044).clamp(2.4, 6.2),
      fillColor: Colors.white,
      borderColor: const Color(0xFFF59E0B),
    );

    // Fine Filigree Gold Second Hand
    final secEnd = Offset(
      center.dx + math.cos(secAngle) * dialRadius * 0.82,
      center.dy + math.sin(secAngle) * dialRadius * 0.82,
    );
    final secTail = Offset(
      center.dx - math.cos(secAngle) * dialRadius * 0.22,
      center.dy - math.sin(secAngle) * dialRadius * 0.22,
    );
    canvas.drawLine(
      secTail,
      secEnd,
      Paint()
        ..color = const Color(0xFFFDE68A)
        ..strokeWidth = 1.6
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawCircle(secEnd, 2.5, Paint()..color = const Color(0xFF2DD4BF));

    // Center metallic cap
    canvas.drawCircle(
      center,
      (radius * 0.058).clamp(3.0, 7.5),
      Paint()..color = const Color(0xFFFFFBEB),
    );
    canvas.drawCircle(
      center,
      (radius * 0.058).clamp(3.0, 7.5),
      Paint()
        ..color = const Color(0xFFD97706)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6,
    );
  }

  void _drawSculptedHand({
    required Canvas canvas,
    required Offset center,
    required double angle,
    required double length,
    required double tail,
    required double baseWidth,
    required Color fillColor,
    required Color borderColor,
  }) {
    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(angle);
    final path = Path()
      ..moveTo(-tail, -baseWidth * 0.34)
      ..lineTo(length * 0.84, -baseWidth * 0.24)
      ..lineTo(length, 0)
      ..lineTo(length * 0.84, baseWidth * 0.24)
      ..lineTo(-tail, baseWidth * 0.34)
      ..close();
    canvas.drawShadow(path, Colors.black.withValues(alpha: 0.50), 3.5, false);
    canvas.drawPath(path, Paint()..color = fillColor);
    canvas.drawPath(
      path,
      Paint()
        ..color = borderColor.withValues(alpha: 0.72)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _MiPrayAstrolabePainter oldDelegate) {
    return oldDelegate.now.second != now.second ||
        oldDelegate.prayerProgress != prayerProgress ||
        oldDelegate.arabicNumerals != arabicNumerals ||
        oldDelegate.qiblaDegrees != qiblaDegrees;
  }
}
