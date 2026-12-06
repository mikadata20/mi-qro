import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/qibla_math.dart';

/// Luxury precision Qibla Compass dial designed for "Sajadah Smart".
///
/// Renders:
/// 1. Fixed vertical Sajadah mat outline + Mihrab apex notch pointing toward the top of the phone.
/// 2. Rotating compass rose (`-headingDeg`) with 72 precision ticks, localized N/E/S/W labels,
///    live Sun Azimuth marker (Rasydul Qiblat), and golden Ka'bah beam + miniature Ka'bah glyph.
/// 3. Center pitch/roll spirit-level bubble so the user knows when the phone rests flat on the mat.
class QiblaCompassDial extends StatelessWidget {
  final double headingDeg;
  final double qiblaBearingDeg;
  final double pitchDeg;
  final double rollDeg;
  final double? solarAzimuthDeg;
  final bool isAligned;
  final bool isDark;
  final bool isIndonesian;
  final double size;

  const QiblaCompassDial({
    super.key,
    required this.headingDeg,
    required this.qiblaBearingDeg,
    this.pitchDeg = 0.0,
    this.rollDeg = 0.0,
    this.solarAzimuthDeg,
    required this.isAligned,
    required this.isDark,
    this.isIndonesian = true,
    this.size = 276.0,
  });

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: SizedBox(
        width: size,
        height: size,
        child: CustomPaint(
          painter: _QiblaCompassPainter(
            headingDeg: headingDeg,
            qiblaBearingDeg: qiblaBearingDeg,
            pitchDeg: pitchDeg,
            rollDeg: rollDeg,
            solarAzimuthDeg: solarAzimuthDeg,
            isAligned: isAligned,
            isDark: isDark,
            isIndonesian: isIndonesian,
          ),
        ),
      ),
    );
  }
}

class _QiblaCompassPainter extends CustomPainter {
  final double headingDeg;
  final double qiblaBearingDeg;
  final double pitchDeg;
  final double rollDeg;
  final double? solarAzimuthDeg;
  final bool isAligned;
  final bool isDark;
  final bool isIndonesian;

  _QiblaCompassPainter({
    required this.headingDeg,
    required this.qiblaBearingDeg,
    required this.pitchDeg,
    required this.rollDeg,
    required this.solarAzimuthDeg,
    required this.isAligned,
    required this.isDark,
    required this.isIndonesian,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final Offset c = Offset(size.width / 2.0, size.height / 2.0);
    final double r = math.min(size.width, size.height) * 0.45;
    const Color emerald = Color(0xFF10B981);
    const Color gold = Color(0xFFF59E0B);
    const Color brightGold = Color(0xFFFDE047);

    // 1. Subtle Ambient Glow behind the dial (intensifies when aligned to Ka'bah)
    final Paint auraPaint = Paint()
      ..shader = RadialGradient(
        colors: isAligned
            ? [
                emerald.withValues(alpha: isDark ? 0.32 : 0.22),
                gold.withValues(alpha: isDark ? 0.14 : 0.08),
                Colors.transparent,
              ]
            : [
                emerald.withValues(alpha: isDark ? 0.12 : 0.08),
                Colors.transparent,
              ],
        stops: isAligned ? const [0.0, 0.58, 1.0] : const [0.0, 1.0],
      ).createShader(Rect.fromCircle(center: c, radius: r * 1.12));
    canvas.drawCircle(c, r * 1.12, auraPaint);

    // 2. Fixed Vertical Sajadah Mat Silhouette + Mihrab Dome Behind Compass Rose
    _drawSajadahSilhouette(canvas, c, r, emerald, gold);

    // 3. Dial Base Disc & Rim
    final Paint discPaint = Paint()
      ..shader = RadialGradient(
        colors: isDark
            ? const [Color(0xFF0E211B), Color(0xFF07130F)]
            : const [Color(0xFFFFFFFF), Color(0xFFF0FDF8)],
      ).createShader(Rect.fromCircle(center: c, radius: r));
    canvas.drawCircle(c, r, discPaint);

    final Paint outerRim = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = isAligned ? 3.2 : 1.8
      ..color = isAligned
          ? emerald
          : (isDark
              ? Colors.white.withValues(alpha: 0.16)
              : emerald.withValues(alpha: 0.25));
    canvas.drawCircle(c, r, outerRim);

    final Paint innerTrack = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0
      ..color = (isDark ? Colors.white : emerald).withValues(alpha: 0.10);
    canvas.drawCircle(c, r * 0.72, innerTrack);
    canvas.drawCircle(c, r * 0.42, innerTrack);

    // 4. Rotating Compass Rose (-headingDeg around center so 12 o'clock = phone's top)
    canvas.save();
    canvas.translate(c.dx, c.dy);
    canvas.rotate(-QiblaMath.normalizeDeg(headingDeg) * (math.pi / 180.0));

    _drawDegreeTicksAndCardinals(canvas, r);

    if (solarAzimuthDeg != null) {
      _drawSolarMarker(canvas, r, solarAzimuthDeg!);
    }

    _drawQiblaBeamAndKaaba(canvas, r, emerald, gold, brightGold);

    canvas.restore();

    // 5. Fixed Top Mihrab Alignment Needle (Device Top / Phone Axis)
    _drawFixedTopApexNeedle(canvas, c, r, emerald, gold);

    // 6. Center Spirit-Level Crosshair & Bubble
    _drawSpiritLevelCenter(canvas, c, r, emerald, gold);
  }

  void _drawSajadahSilhouette(
    Canvas canvas,
    Offset c,
    double r,
    Color emerald,
    Color gold,
  ) {
    final double w = r * 1.18;
    final double h = r * 2.04;
    final Rect matRect = Rect.fromCenter(center: c, width: w, height: h);
    final RRect matRRect =
        RRect.fromRectAndRadius(matRect, const Radius.circular(18));

    final Paint fill = Paint()
      ..color = isAligned
          ? emerald.withValues(alpha: isDark ? 0.16 : 0.11)
          : (isDark
              ? Colors.white.withValues(alpha: 0.03)
              : emerald.withValues(alpha: 0.04));
    canvas.drawRRect(matRRect, fill);

    final Paint border = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = isAligned ? 1.8 : 1.0
      ..color = isAligned
          ? gold.withValues(alpha: 0.72)
          : (isDark
              ? Colors.white.withValues(alpha: 0.09)
              : emerald.withValues(alpha: 0.16));
    canvas.drawRRect(matRRect, border);

    // Mihrab arch inside top edge of mat
    final double archTop = matRect.top + 8;
    final double archW = w * 0.48;
    final Path mihrab = Path()
      ..moveTo(c.dx - archW / 2, archTop + 22)
      ..quadraticBezierTo(c.dx - archW / 2, archTop + 6, c.dx, archTop)
      ..quadraticBezierTo(
          c.dx + archW / 2, archTop + 6, c.dx + archW / 2, archTop + 22);
    canvas.drawPath(
      mihrab,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = isAligned ? 2.0 : 1.2
        ..color = isAligned
            ? brightGoldOrFallback(gold)
            : emerald.withValues(alpha: 0.28),
    );
  }

  Color brightGoldOrFallback(Color gold) => isAligned ? const Color(0xFFFDE047) : gold;

  void _drawDegreeTicksAndCardinals(Canvas canvas, double r) {
    final Paint minorTick = Paint()
      ..strokeWidth = 1.0
      ..strokeCap = StrokeCap.round
      ..color = (isDark ? Colors.white : const Color(0xFF0F172A))
          .withValues(alpha: 0.18);
    final Paint majorTick = Paint()
      ..strokeWidth = 1.8
      ..strokeCap = StrokeCap.round
      ..color = (isDark ? Colors.white : const Color(0xFF0F172A))
          .withValues(alpha: 0.48);

    for (int deg = 0; deg < 360; deg += 5) {
      final bool isMajor = deg % 30 == 0;
      final double angle = (deg - 90) * (math.pi / 180.0);
      final double outer = r * 0.94;
      final double inner = isMajor ? r * 0.84 : r * 0.89;
      canvas.drawLine(
        Offset(math.cos(angle) * inner, math.sin(angle) * inner),
        Offset(math.cos(angle) * outer, math.sin(angle) * outer),
        isMajor ? majorTick : minorTick,
      );
    }

    final labels = isIndonesian
        ? const [(0, 'U'), (90, 'T'), (180, 'S'), (270, 'B')]
        : const [(0, 'N'), (90, 'E'), (180, 'S'), (270, 'W')];

    for (final (int deg, String text) in labels) {
      final double rad = (deg - 90) * (math.pi / 180.0);
      final Offset pos = Offset(
        math.cos(rad) * (r * 0.72),
        math.sin(rad) * (r * 0.72),
      );
      final bool isNorth = deg == 0;
      final tp = TextPainter(
        text: TextSpan(
          text: text,
          style: TextStyle(
            fontFamily: 'cairo',
            fontSize: isNorth ? 14.5 : 12.5,
            fontWeight: FontWeight.w900,
            color: isNorth
                ? const Color(0xFFEF4444)
                : (isDark
                    ? Colors.white.withValues(alpha: 0.80)
                    : const Color(0xFF1E293B)),
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, pos - Offset(tp.width / 2, tp.height / 2));
    }
  }

  void _drawSolarMarker(Canvas canvas, double r, double azimuthDeg) {
    final double rad = (azimuthDeg - 90.0) * (math.pi / 180.0);
    final Offset sunPos =
        Offset(math.cos(rad) * (r * 0.96), math.sin(rad) * (r * 0.96));

    canvas.drawCircle(
      sunPos,
      7.5,
      Paint()..color = const Color(0xFFF59E0B).withValues(alpha: 0.28),
    );
    canvas.drawCircle(
      sunPos,
      4.5,
      Paint()..color = const Color(0xFFFBBF24),
    );
    canvas.drawCircle(
      sunPos,
      4.5,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.1
        ..color = Colors.white,
    );
  }

  void _drawQiblaBeamAndKaaba(
    Canvas canvas,
    double r,
    Color emerald,
    Color gold,
    Color brightGold,
  ) {
    final double qRad = (qiblaBearingDeg - 90.0) * (math.pi / 180.0);
    final Offset tip = Offset(math.cos(qRad) * (r * 0.80), math.sin(qRad) * (r * 0.80));
    final Offset kaabaCenter =
        Offset(math.cos(qRad) * (r * 0.88), math.sin(qRad) * (r * 0.88));

    // Luminous wedge beam toward Ka'bah
    final Paint beam = Paint()
      ..shader = LinearGradient(
        begin: Alignment.center,
        end: Alignment(math.cos(qRad), math.sin(qRad)),
        colors: [
          Colors.transparent,
          (isAligned ? emerald : gold).withValues(alpha: isAligned ? 0.42 : 0.25),
        ],
      ).createShader(Rect.fromCircle(center: Offset.zero, radius: r * 0.82));

    final Path beamCone = Path()
      ..moveTo(0, 0)
      ..lineTo(
        math.cos(qRad - 0.14) * (r * 0.78),
        math.sin(qRad - 0.14) * (r * 0.78),
      )
      ..lineTo(
        math.cos(qRad + 0.14) * (r * 0.78),
        math.sin(qRad + 0.14) * (r * 0.78),
      )
      ..close();
    canvas.drawPath(beamCone, beam);

    // Primary Qibla needle shaft
    canvas.drawLine(
      Offset.zero,
      tip,
      Paint()
        ..color = isAligned ? brightGold : gold
        ..strokeWidth = isAligned ? 4.0 : 3.2
        ..strokeCap = StrokeCap.round,
    );

    // Stylized Ka'bah Icon at tip
    canvas.save();
    canvas.translate(kaabaCenter.dx, kaabaCenter.dy);
    canvas.rotate(qRad + math.pi / 2);

    final RRect halo = RRect.fromRectAndRadius(
      Rect.fromCenter(center: Offset.zero, width: 28, height: 28),
      const Radius.circular(8),
    );
    canvas.drawRRect(
      halo,
      Paint()
        ..color = (isAligned ? emerald : gold)
            .withValues(alpha: isAligned ? 0.35 : 0.22),
    );

    final RRect cube = RRect.fromRectAndRadius(
      Rect.fromCenter(center: Offset.zero, width: 19, height: 19),
      const Radius.circular(4),
    );
    canvas.drawRRect(cube, Paint()..color = const Color(0xFF0B1117));
    canvas.drawRRect(
      cube,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..color = isAligned ? brightGold : gold,
    );
    // Golden Kiswah belt across top third of Ka'bah
    canvas.drawRect(
      const Rect.fromLTWH(-9.0, -5.0, 18.0, 3.0),
      Paint()..color = isAligned ? brightGold : gold,
    );

    canvas.restore();
  }

  void _drawFixedTopApexNeedle(
    Canvas canvas,
    Offset c,
    double r,
    Color emerald,
    Color gold,
  ) {
    final Path notch = Path()
      ..moveTo(c.dx, c.dy - r - 10)
      ..lineTo(c.dx - 7.5, c.dy - r + 4)
      ..lineTo(c.dx + 7.5, c.dy - r + 4)
      ..close();
    canvas.drawPath(
      notch,
      Paint()..color = isAligned ? emerald : gold,
    );
    canvas.drawPath(
      notch,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..color = Colors.white,
    );
  }

  void _drawSpiritLevelCenter(
    Canvas canvas,
    Offset c,
    double r,
    Color emerald,
    Color gold,
  ) {
    final double levelRadius = r * 0.16;
    canvas.drawCircle(
      c,
      levelRadius,
      Paint()
        ..color = isDark
            ? const Color(0xFF0A1713)
            : Colors.white.withValues(alpha: 0.94),
    );
    canvas.drawCircle(
      c,
      levelRadius,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..color = isAligned ? emerald : gold.withValues(alpha: 0.65),
    );

    final bool isFlat = pitchDeg.abs() <= 8.0 && rollDeg.abs() <= 8.0;
    final double maxDisp = levelRadius * 0.52;
    final double dx = (rollDeg.clamp(-30.0, 30.0) / 30.0) * maxDisp;
    final double dy = (pitchDeg.clamp(-30.0, 30.0) / 30.0) * maxDisp;

    canvas.drawCircle(
      c + Offset(dx, dy),
      5.0,
      Paint()..color = isFlat ? emerald : gold,
    );
  }

  @override
  bool shouldRepaint(covariant _QiblaCompassPainter oldDelegate) {
    return oldDelegate.headingDeg != headingDeg ||
        oldDelegate.qiblaBearingDeg != qiblaBearingDeg ||
        oldDelegate.pitchDeg != pitchDeg ||
        oldDelegate.rollDeg != rollDeg ||
        oldDelegate.solarAzimuthDeg != solarAzimuthDeg ||
        oldDelegate.isAligned != isAligned ||
        oldDelegate.isDark != isDark ||
        oldDelegate.isIndonesian != isIndonesian;
  }
}
