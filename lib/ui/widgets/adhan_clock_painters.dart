import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/adhan_clock_service.dart';
import '../../core/hijri_calendar_helper.dart';
import '../../core/prayer_schedule_service.dart';

/// Original Mi-Pray procedural architectural & celestial backdrop painter.
///
/// Renders dynamic 6-phase prayer-time sky gradients, solar/lunar arc,
/// twinkling starfield, and 4 original vector Islamic scenes with zero
/// stock/third-party photography.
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

  /// Returns an atmospheric palette matching the active prayer window.
  static List<Color> skyColorsFor({
    required AdhanSceneTheme theme,
    required PrayerScheduleSnapshot snapshot,
    required DateTime now,
  }) {
    if (theme == AdhanSceneTheme.malamHemat) {
      return const [
        Color(0xFF02060A),
        Color(0xFF06131C),
        Color(0xFF091B24),
      ];
    }

    final bool isBeforeFajr = now.isBefore(snapshot.fajr);
    final bool isFajrDawn =
        !isBeforeFajr && now.isBefore(snapshot.sunrise);
    final bool isMorning = !now.isBefore(snapshot.sunrise) &&
        now.isBefore(snapshot.dhuhr);
    final bool isDhuhr =
        !now.isBefore(snapshot.dhuhr) && now.isBefore(snapshot.asr);
    final bool isAsr =
        !now.isBefore(snapshot.asr) && now.isBefore(snapshot.maghrib);
    final bool isMaghrib =
        !now.isBefore(snapshot.maghrib) && now.isBefore(snapshot.isha);

    if (theme == AdhanSceneTheme.kubahZamrud) {
      if (isFajrDawn) {
        return const [Color(0xFF071A26), Color(0xFF0E3B43), Color(0xFF285E5A)];
      }
      if (isMorning) {
        return const [Color(0xFF062C30), Color(0xFF0D5C54), Color(0xFF2B7A69)];
      }
      if (isDhuhr) {
        return const [Color(0xFF052E2B), Color(0xFF0F6B5D), Color(0xFF1D8A74)];
      }
      if (isAsr) {
        return const [Color(0xFF0B2532), Color(0xFF134E4A), Color(0xFF6B532A)];
      }
      if (isMaghrib) {
        return const [Color(0xFF0B132B), Color(0xFF1C3B47), Color(0xFF7C3F2C)];
      }
      return const [Color(0xFF030D16), Color(0xFF08222D), Color(0xFF0D353C)];
    }

    if (theme == AdhanSceneTheme.mihrabAndalus) {
      if (isAsr || isMaghrib) {
        return const [Color(0xFF121024), Color(0xFF1E293B), Color(0xFF423121)];
      }
      if (isMorning || isDhuhr) {
        return const [Color(0xFF091B29), Color(0xFF0F3545), Color(0xFF164E63)];
      }
      return const [Color(0xFF070D19), Color(0xFF0F1E33), Color(0xFF162C42)];
    }

    // Default: Cakrawala Haram (Signature Mi-Pray Deep Emerald-Teal + Warm Gold)
    if (isFajrDawn) {
      return const [Color(0xFF091428), Color(0xFF16324F), Color(0xFF3E4C5E)];
    }
    if (isMorning) {
      return const [Color(0xFF0B2B3C), Color(0xFF13545E), Color(0xFF2C7A7B)];
    }
    if (isDhuhr) {
      return const [Color(0xFF082A38), Color(0xFF0F4C5C), Color(0xFF1F6F78)];
    }
    if (isAsr) {
      return const [Color(0xFF0F2233), Color(0xFF1F4B52), Color(0xFF8C5A2B)];
    }
    if (isMaghrib) {
      return const [Color(0xFF0C1226), Color(0xFF2B2440), Color(0xFF8F3D38)];
    }
    return const [Color(0xFF050D1A), Color(0xFF0B1F30), Color(0xFF112E3C)];
  }

  bool get _isNightOrTwilight =>
      now.isBefore(snapshot.sunrise) || !now.isBefore(snapshot.maghrib);

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final colors = skyColorsFor(theme: theme, snapshot: snapshot, now: now);

    // 1. Multi-stop sky wash
    final skyPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: colors,
        stops: const [0.0, 0.58, 1.0],
      ).createShader(rect);
    canvas.drawRect(rect, skyPaint);

    // 2. Subtle atmospheric radial aura near horizon
    final auraCenter = Offset(size.width * 0.62, size.height * 0.68);
    final auraColor = theme == AdhanSceneTheme.malamHemat
        ? const Color(0xFF14B8A6).withValues(alpha: 0.08)
        : (now.isAfter(snapshot.asr) && now.isBefore(snapshot.isha)
            ? const Color(0xFFF59E0B).withValues(alpha: 0.22)
            : const Color(0xFF2DD4BF).withValues(alpha: 0.16));
    canvas.drawCircle(
      auraCenter,
      size.longestSide * 0.55,
      Paint()
        ..shader = RadialGradient(
          colors: [auraColor, Colors.transparent],
        ).createShader(
          Rect.fromCircle(center: auraCenter, radius: size.longestSide * 0.55),
        ),
    );

    // 3. Starfield (visible at night, Fajr, Maghrib, and AMOLED Nightstand)
    if (_isNightOrTwilight || theme == AdhanSceneTheme.malamHemat) {
      _paintStarfield(canvas, size);
    }

    // 4. Celestial body (crescent moon or golden sun along real day arc)
    _paintCelestialBody(canvas, size);

    // 5. Scene-specific original Mi-Pray procedural Islamic geometry / skyline
    switch (theme) {
      case AdhanSceneTheme.cakrawalaHaram:
        _paintCakrawalaHaramHorizon(canvas, size);
      case AdhanSceneTheme.kubahZamrud:
        _paintKubahZamrudHorizon(canvas, size);
      case AdhanSceneTheme.mihrabAndalus:
        _paintMihrabAndalusPattern(canvas, size);
      case AdhanSceneTheme.malamHemat:
        _paintMalamHematAccent(canvas, size);
    }

    // 6. Gentle bottom readability vignette for the 5-Waktu dock
    final vignette = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          Colors.black.withValues(alpha: 0.22),
          Colors.transparent,
          Colors.black.withValues(alpha: 0.58),
        ],
        stops: const [0.0, 0.42, 1.0],
      ).createShader(rect);
    canvas.drawRect(rect, vignette);
  }

  void _paintStarfield(Canvas canvas, Size size) {
    final rng = math.Random(1448);
    final int count = theme == AdhanSceneTheme.malamHemat ? 42 : 68;
    for (int i = 0; i < count; i++) {
      final dx = rng.nextDouble() * size.width;
      final dy = rng.nextDouble() * size.height * 0.62;
      final baseR = 0.6 + rng.nextDouble() * 1.4;
      final twinkle = 0.45 +
          0.55 *
              math.sin(
                (ambientPhase * math.pi * 2) + (i * 0.91),
              );
      final alpha = (0.22 + 0.55 * twinkle) *
          (theme == AdhanSceneTheme.malamHemat ? 0.55 : 0.85);
      canvas.drawCircle(
        Offset(dx, dy),
        baseR,
        Paint()..color = const Color(0xFFFEF3C7).withValues(alpha: alpha),
      );
    }
  }

  void _paintCelestialBody(Canvas canvas, Size size) {
    final bool daytime =
        !now.isBefore(snapshot.sunrise) && now.isBefore(snapshot.maghrib);

    if (daytime && theme != AdhanSceneTheme.malamHemat) {
      final totalDayMin =
          math.max(1, snapshot.maghrib.difference(snapshot.sunrise).inMinutes);
      final elapsedMin =
          now.difference(snapshot.sunrise).inMinutes.clamp(0, totalDayMin);
      final double t = elapsedMin / totalDayMin; // 0 = sunrise, 1 = sunset
      final double x = size.width * (0.14 + 0.72 * t);
      final double y = size.height * (0.42 - 0.24 * math.sin(t * math.pi));
      final center = Offset(x, y);

      canvas.drawCircle(
        center,
        size.shortestSide * 0.16,
        Paint()
          ..shader = RadialGradient(
            colors: [
              const Color(0xFFFDE68A).withValues(alpha: 0.34),
              const Color(0xFFF59E0B).withValues(alpha: 0.08),
              Colors.transparent,
            ],
          ).createShader(
            Rect.fromCircle(center: center, radius: size.shortestSide * 0.16),
          ),
      );
      canvas.drawCircle(
        center,
        14,
        Paint()..color = const Color(0xFFFEF3C7).withValues(alpha: 0.92),
      );
    } else {
      // Crescent moon (Hilal) in upper right quadrant
      final center = Offset(size.width * 0.82, size.height * 0.20);
      final double r = math.min(22.0, size.shortestSide * 0.048);

      // Soft lunar halo
      canvas.drawCircle(
        center,
        r * 3.0,
        Paint()
          ..shader = RadialGradient(
            colors: [
              const Color(0xFFFEF08A).withValues(alpha: 0.20),
              Colors.transparent,
            ],
          ).createShader(Rect.fromCircle(center: center, radius: r * 3.0)),
      );

      final moonPath = Path()
        ..addOval(Rect.fromCircle(center: center, radius: r));
      final cutPath = Path()
        ..addOval(
          Rect.fromCircle(
            center: Offset(center.dx + r * 0.42, center.dy - r * 0.18),
            radius: r * 0.86,
          ),
        );
      final crescent = Path.combine(PathOperation.difference, moonPath, cutPath);
      canvas.drawPath(
        crescent,
        Paint()
          ..color = const Color(0xFFFEF3C7).withValues(
            alpha: theme == AdhanSceneTheme.malamHemat ? 0.55 : 0.92,
          ),
      );
    }
  }

  /// Original Mi-Pray Scene 1: Layered geometric Mihrab & twin-minaret horizon
  /// with warm golden lantern haze along the lower skyline.
  void _paintCakrawalaHaramHorizon(Canvas canvas, Size size) {
    final baseY = size.height * 0.78;
    final w = size.width;

    // Warm horizon glow band
    final glowRect = Rect.fromLTWH(0, baseY - 90, w, 130);
    canvas.drawRect(
      glowRect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.transparent,
            const Color(0xFFD97706).withValues(alpha: 0.18),
            const Color(0xFFF59E0B).withValues(alpha: 0.28),
            Colors.transparent,
          ],
        ).createShader(glowRect),
    );

    // Distant rolling desert ridges
    final ridgePath = Path()..moveTo(0, size.height);
    ridgePath.lineTo(0, baseY - 12);
    ridgePath.quadraticBezierTo(w * 0.25, baseY - 42, w * 0.52, baseY - 18);
    ridgePath.quadraticBezierTo(w * 0.78, baseY + 6, w, baseY - 30);
    ridgePath.lineTo(w, size.height);
    ridgePath.close();
    canvas.drawPath(
      ridgePath,
      Paint()..color = const Color(0xFF071923).withValues(alpha: 0.55),
    );

    // Original silhouette of twin slender minarets + central ogee Mihrab arcade
    final archPaint = Paint()..color = const Color(0xFF041018).withValues(alpha: 0.88);
    final goldLine = Paint()
      ..color = const Color(0xFFF59E0B).withValues(alpha: 0.35)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;

    // Left & right minarets
    _drawMinaret(canvas, Offset(w * 0.12, baseY + 12), size.height * 0.28, archPaint, goldLine);
    _drawMinaret(canvas, Offset(w * 0.88, baseY + 12), size.height * 0.31, archPaint, goldLine);

    // Central pointed dome silhouette
    final domeCenterX = w * 0.72;
    final domeW = math.min(w * 0.26, 200.0);
    final domeH = domeW * 0.58;
    final domePath = Path()
      ..moveTo(domeCenterX - domeW / 2, baseY + 14)
      ..cubicTo(
        domeCenterX - domeW * 0.48,
        baseY - domeH * 0.65,
        domeCenterX - domeW * 0.10,
        baseY - domeH * 0.92,
        domeCenterX,
        baseY - domeH,
      )
      ..cubicTo(
        domeCenterX + domeW * 0.10,
        baseY - domeH * 0.92,
        domeCenterX + domeW * 0.48,
        baseY - domeH * 0.65,
        domeCenterX + domeW / 2,
        baseY + 14,
      )
      ..close();
    canvas.drawPath(domePath, archPaint);
    canvas.drawPath(domePath, goldLine);

    // Finial on dome
    canvas.drawLine(
      Offset(domeCenterX, baseY - domeH),
      Offset(domeCenterX, baseY - domeH - 16),
      goldLine..strokeWidth = 1.8,
    );

    // Colonade base wall with subtle glowing arched windows
    final wallRect = Rect.fromLTWH(0, baseY + 10, w, size.height - baseY);
    canvas.drawRect(wallRect, archPaint);

    final int archCount = (w / 46).floor().clamp(6, 18);
    final double archStep = w / archCount;
    final windowGlow = Paint()
      ..color = const Color(0xFFFDE68A).withValues(alpha: 0.20);
    for (int i = 0; i < archCount; i++) {
      final cx = archStep * (i + 0.5);
      final archR = RRect.fromRectAndCorners(
        Rect.fromCenter(center: Offset(cx, baseY + 26), width: 12, height: 18),
        topLeft: const Radius.circular(8),
        topRight: const Radius.circular(8),
      );
      canvas.drawRRect(archR, windowGlow);
    }
  }

  /// Original Mi-Pray Scene 2: Emerald Dome & luminous twin-minaret skyline.
  void _paintKubahZamrudHorizon(Canvas canvas, Size size) {
    final baseY = size.height * 0.77;
    final w = size.width;

    // Drifting twilight cloud ribbons
    final cloudPaint = Paint()
      ..color = const Color(0xFF5EEAD4).withValues(alpha: 0.08);
    final drift = math.sin(ambientPhase * math.pi * 2) * 18;
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(w * 0.25 + drift, size.height * 0.26),
        width: w * 0.45,
        height: 28,
      ),
      cloudPaint,
    );
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(w * 0.74 - drift, size.height * 0.34),
        width: w * 0.40,
        height: 24,
      ),
      cloudPaint,
    );

    // Emerald dome aura
    final domeCx = w * 0.50;
    final domeW = math.min(w * 0.34, 240.0);
    final domeH = domeW * 0.62;
    canvas.drawCircle(
      Offset(domeCx, baseY - domeH * 0.4),
      domeW * 0.75,
      Paint()
        ..shader = RadialGradient(
          colors: [
            const Color(0xFF10B981).withValues(alpha: 0.28),
            Colors.transparent,
          ],
        ).createShader(
          Rect.fromCircle(
            center: Offset(domeCx, baseY - domeH * 0.4),
            radius: domeW * 0.75,
          ),
        ),
    );

    final domePaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: const [Color(0xFF065F46), Color(0xFF022C22)],
      ).createShader(Rect.fromLTWH(domeCx - domeW / 2, baseY - domeH, domeW, domeH));

    final domePath = Path()
      ..moveTo(domeCx - domeW / 2, baseY + 12)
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
        baseY + 12,
      )
      ..close();
    canvas.drawPath(domePath, domePaint);
    canvas.drawPath(
      domePath,
      Paint()
        ..color = const Color(0xFF34D399).withValues(alpha: 0.45)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4,
    );

    // Flanked minarets
    final darkSilhouette = Paint()..color = const Color(0xFF021A17).withValues(alpha: 0.90);
    final emeraldRim = Paint()
      ..color = const Color(0xFF34D399).withValues(alpha: 0.32)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.1;
    _drawMinaret(canvas, Offset(w * 0.16, baseY + 12), size.height * 0.30, darkSilhouette, emeraldRim);
    _drawMinaret(canvas, Offset(w * 0.84, baseY + 12), size.height * 0.30, darkSilhouette, emeraldRim);

    canvas.drawRect(
      Rect.fromLTWH(0, baseY + 10, w, size.height - baseY),
      darkSilhouette,
    );
  }

  /// Original Mi-Pray Scene 3: Slowly rotating Rub el Hizb geometric mashrabiya.
  void _paintMihrabAndalusPattern(Canvas canvas, Size size) {
    final center = Offset(size.width * 0.5, size.height * 0.46);
    final maxR = size.longestSide * 0.46;
    final rot = ambientPhase * math.pi * 0.25;

    final linePaint = Paint()
      ..color = const Color(0xFFF59E0B).withValues(alpha: 0.10)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.1;

    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(rot);

    for (final scale in const [0.42, 0.68, 0.95]) {
      final r = maxR * scale;
      _drawRubElHizb(canvas, r, linePaint);
    }
    canvas.restore();

    // Pointed Mihrab arch framing the top
    final archPaint = Paint()
      ..color = const Color(0xFF2DD4BF).withValues(alpha: 0.12)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6;
    final framePath = Path()
      ..moveTo(size.width * 0.08, size.height)
      ..lineTo(size.width * 0.08, size.height * 0.28)
      ..quadraticBezierTo(
        size.width * 0.08,
        size.height * 0.06,
        size.width * 0.5,
        size.height * 0.03,
      )
      ..quadraticBezierTo(
        size.width * 0.92,
        size.height * 0.06,
        size.width * 0.92,
        size.height * 0.28,
      )
      ..lineTo(size.width * 0.92, size.height);
    canvas.drawPath(framePath, archPaint);
  }

  void _paintMalamHematAccent(Canvas canvas, Size size) {
    // Minimal horizon hairline for OLED bedside battery saving
    final y = size.height * 0.80;
    canvas.drawLine(
      Offset(size.width * 0.12, y),
      Offset(size.width * 0.88, y),
      Paint()
        ..shader = LinearGradient(
          colors: [
            Colors.transparent,
            const Color(0xFF14B8A6).withValues(alpha: 0.25),
            Colors.transparent,
          ],
        ).createShader(Rect.fromLTWH(size.width * 0.12, y, size.width * 0.76, 1))
        ..strokeWidth = 1.0,
    );
  }

  void _drawMinaret(
    Canvas canvas,
    Offset baseCenter,
    double height,
    Paint fill,
    Paint stroke,
  ) {
    final shaftW = math.max(12.0, height * 0.09);
    final topY = baseCenter.dy - height;
    final rect = Rect.fromLTWH(
      baseCenter.dx - shaftW / 2,
      topY + height * 0.20,
      shaftW,
      height * 0.80,
    );
    canvas.drawRect(rect, fill);
    canvas.drawRect(rect, stroke);

    // Balcony ring
    final balRect = Rect.fromCenter(
      center: Offset(baseCenter.dx, topY + height * 0.34),
      width: shaftW * 1.55,
      height: 6,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(balRect, const Radius.circular(3)),
      fill,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(balRect, const Radius.circular(3)),
      stroke,
    );

    // Spire cap
    final spire = Path()
      ..moveTo(baseCenter.dx - shaftW * 0.52, topY + height * 0.20)
      ..lineTo(baseCenter.dx, topY)
      ..lineTo(baseCenter.dx + shaftW * 0.52, topY + height * 0.20)
      ..close();
    canvas.drawPath(spire, fill);
    canvas.drawPath(spire, stroke);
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

/// Original Mi-Pray "Astrolabe-Mihrab" Analog Clock.
///
/// Distinctly original design featuring:
/// - Deep translucent obsidian-emerald frosted dial with champagne-gold bevel.
/// - Outer Luminous Prayer Progress Arc showing real elapsed progress toward
///   the next Fardhu prayer.
/// - Inner 8-pointed Rub el Hizb filigree rosette + live Qibla gold diamond
///   bearing indicator.
/// - Toggleable Eastern Arabic-Indic (`١٢ ٣ ٦ ٩`) or clean Latin numerals.
/// - Tapered emerald-gold hands and a crescent-counterweight sweeping second hand.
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

    // 1. Soft ambient emerald halo behind the astrolabe
    canvas.drawCircle(
      center,
      radius * 1.03,
      Paint()
        ..shader = RadialGradient(
          colors: [
            const Color(0xFF14B8A6).withValues(alpha: 0.22),
            Colors.transparent,
          ],
          stops: const [0.78, 1.0],
        ).createShader(Rect.fromCircle(center: center, radius: radius * 1.03)),
    );

    // 2. Translucent obsidian-emerald dial body
    final dialRadius = radius * 0.92;
    canvas.drawCircle(
      center,
      dialRadius,
      Paint()
        ..shader = RadialGradient(
          colors: const [
            Color(0xE60B2930),
            Color(0xF005161E),
            Color(0xF5030D14),
          ],
          stops: const [0.0, 0.62, 1.0],
        ).createShader(Rect.fromCircle(center: center, radius: dialRadius)),
    );

    // 3. Outer champagne-gold astrolabe rim
    canvas.drawCircle(
      center,
      dialRadius,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = radius * 0.026
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color(0xFFFDE68A),
            Color(0xFFD97706),
            Color(0xFF14B8A6),
            Color(0xFFF59E0B),
          ],
        ).createShader(Rect.fromCircle(center: center, radius: dialRadius)),
    );

    // 4. Outer Prayer Progress Track & Luminous Arc (starts at 12 o'clock)
    final arcRadius = radius * 0.975;
    canvas.drawCircle(
      center,
      arcRadius,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = radius * 0.024
        ..color = Colors.white.withValues(alpha: 0.12),
    );
    if (prayerProgress > 0.01) {
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: arcRadius),
        -math.pi / 2,
        prayerProgress * math.pi * 2,
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = radius * 0.028
          ..shader = const SweepGradient(
            startAngle: -math.pi / 2,
            endAngle: math.pi * 1.5,
            colors: [
              Color(0xFF2DD4BF),
              Color(0xFF34D399),
              Color(0xFFFBBF24),
              Color(0xFF2DD4BF),
            ],
          ).createShader(Rect.fromCircle(center: center, radius: arcRadius)),
      );
    }

    // 5. Inner Rub el Hizb geometric compass rose + Qibla bearing diamond
    final innerR = dialRadius * 0.42;
    canvas.save();
    canvas.translate(center.dx, center.dy);
    final filigreePaint = Paint()
      ..color = const Color(0xFF2DD4BF).withValues(alpha: 0.22)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.1;
    MiPraySkyHorizonPainter._drawRubElHizb(canvas, innerR, filigreePaint);
    canvas.drawCircle(
      Offset.zero,
      innerR * 0.96,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0
        ..color = const Color(0xFFFBBF24).withValues(alpha: 0.28),
    );

    // Subtle Qibla direction diamond on the inner compass ring
    final qiblaRad = (qiblaDegrees - 90) * math.pi / 180.0;
    final qPt = Offset(
      math.cos(qiblaRad) * innerR * 0.96,
      math.sin(qiblaRad) * innerR * 0.96,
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
    canvas.drawPath(diamond, Paint()..color = const Color(0xFFFBBF24));
    canvas.restore();
    canvas.restore();

    // 6. 60 Minute ticks & 12 Hour ticks
    for (int i = 0; i < 60; i++) {
      final angle = (i * 6 - 90) * math.pi / 180.0;
      final bool isMajor = i % 5 == 0;
      final bool isCardinal = i % 15 == 0;
      final double outer = dialRadius * 0.94;
      final double inner =
          dialRadius * (isCardinal ? 0.84 : (isMajor ? 0.87 : 0.905));
      final p1 = Offset(
        center.dx + math.cos(angle) * inner,
        center.dy + math.sin(angle) * inner,
      );
      final p2 = Offset(
        center.dx + math.cos(angle) * outer,
        center.dy + math.sin(angle) * outer,
      );
      canvas.drawLine(
        p1,
        p2,
        Paint()
          ..color = isCardinal
              ? const Color(0xFFFDE68A)
              : (isMajor
                  ? const Color(0xFF5EEAD4).withValues(alpha: 0.82)
                  : Colors.white.withValues(alpha: 0.25))
          ..strokeWidth = isCardinal ? 2.4 : (isMajor ? 1.5 : 0.9)
          ..strokeCap = StrokeCap.round,
      );
    }

    // 7. Numerals (clean Latin or Eastern Arabic-Indic)
    final numRadius = dialRadius * 0.72;
    final fontSize = (radius * 0.145).clamp(11.0, 26.0);
    for (int h = 1; h <= 12; h++) {
      final angle = (h * 30 - 90) * math.pi / 180.0;
      final bool isCardinal = h % 3 == 0;
      final label = arabicNumerals ? HijriDate.toArabicIndic(h) : '$h';
      final tp = TextPainter(
        text: TextSpan(
          text: label,
          style: TextStyle(
            fontFamily: 'cairo',
            fontSize: isCardinal ? fontSize * 1.12 : fontSize * 0.92,
            fontWeight: isCardinal ? FontWeight.w800 : FontWeight.w600,
            color: isCardinal
                ? const Color(0xFFFEF3C7)
                : Colors.white.withValues(alpha: 0.82),
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      final pos = Offset(
        center.dx + math.cos(angle) * numRadius - tp.width / 2,
        center.dy + math.sin(angle) * numRadius - tp.height / 2,
      );
      tp.paint(canvas, pos);
    }

    // 8. Clock hands (smooth continuous angles)
    final double sec = now.second + (now.millisecond / 1000.0);
    final double min = now.minute + (sec / 60.0);
    final double hr = (now.hour % 12) + (min / 60.0);

    final double hourAngle = (hr * 30 - 90) * math.pi / 180.0;
    final double minAngle = (min * 6 - 90) * math.pi / 180.0;
    final double secAngle = (sec * 6 - 90) * math.pi / 180.0;

    // Tapered Champagne-Gold Hour Hand
    _drawTaperedHand(
      canvas: canvas,
      center: center,
      angle: hourAngle,
      length: dialRadius * 0.50,
      tail: dialRadius * 0.12,
      baseWidth: radius * 0.048,
      color: const Color(0xFFFBBF24),
    );

    // Tapered Luminous Mint-White Minute Hand
    _drawTaperedHand(
      canvas: canvas,
      center: center,
      angle: minAngle,
      length: dialRadius * 0.72,
      tail: dialRadius * 0.15,
      baseWidth: radius * 0.034,
      color: const Color(0xFFECFEFF),
    );

    // Sweeping Emerald-Teal Second Hand with Crescent Tip
    final secEnd = Offset(
      center.dx + math.cos(secAngle) * dialRadius * 0.80,
      center.dy + math.sin(secAngle) * dialRadius * 0.80,
    );
    final secTail = Offset(
      center.dx - math.cos(secAngle) * dialRadius * 0.20,
      center.dy - math.sin(secAngle) * dialRadius * 0.20,
    );
    canvas.drawLine(
      secTail,
      secEnd,
      Paint()
        ..color = const Color(0xFF2DD4BF)
        ..strokeWidth = 1.8
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawCircle(
      secEnd,
      3.0,
      Paint()..color = const Color(0xFF5EEAD4),
    );

    // Center jewel pivot
    canvas.drawCircle(
      center,
      radius * 0.055,
      Paint()..color = const Color(0xFFFBBF24),
    );
    canvas.drawCircle(
      center,
      radius * 0.025,
      Paint()..color = const Color(0xFF042F2E),
    );
  }

  void _drawTaperedHand({
    required Canvas canvas,
    required Offset center,
    required double angle,
    required double length,
    required double tail,
    required double baseWidth,
    required Color color,
  }) {
    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(angle);
    final path = Path()
      ..moveTo(-tail, -baseWidth * 0.35)
      ..lineTo(length * 0.86, -baseWidth * 0.22)
      ..lineTo(length, 0)
      ..lineTo(length * 0.86, baseWidth * 0.22)
      ..lineTo(-tail, baseWidth * 0.35)
      ..close();
    canvas.drawShadow(path, Colors.black.withValues(alpha: 0.45), 4, false);
    canvas.drawPath(path, Paint()..color = color);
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
