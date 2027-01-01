import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/material.dart';

/// Frosted smoked-glass circular Qibla Compass designed to float cleanly over
/// Mi-Pray's illuminated Sanctuary night panorama.
///
/// 100% original procedural Canvas craftsmanship:
/// - Translucent smoked obsidian-slate glass dial with thin silver/gold rim
/// - Smoothly rotating degree ticks & cardinal letters (N, E, S, W)
/// - Device nose reference line at 12 o'clock
/// - Glowing champagne-gold Qibla pointer needle tipped with a Mosque emblem
/// - Radiant emerald-gold alignment halo when locked onto the Qibla direction
class MiPrayFrostedQiblaCompass extends StatelessWidget {
  final double headingDeg;
  final double qiblaBearingDeg;
  final double? solarAzimuthDeg;
  final bool isAligned;
  final double size;

  const MiPrayFrostedQiblaCompass({
    super.key,
    required this.headingDeg,
    required this.qiblaBearingDeg,
    this.solarAzimuthDeg,
    required this.isAligned,
    this.size = 256,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        alignment: Alignment.center,
        children: [
          // Frosted smoked-glass circular backdrop
          ClipOval(
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 260),
                width: size,
                height: size,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    center: const Alignment(0.0, -0.18),
                    radius: 0.92,
                    colors: isAligned
                        ? [
                            const Color(0x5510B981),
                            const Color(0xAA0C1D24),
                            const Color(0xCC060F1C),
                          ]
                        : [
                            const Color(0x523B4354),
                            const Color(0x9E141E30),
                            const Color(0xC8091224),
                          ],
                    stops: const [0.0, 0.56, 1.0],
                  ),
                  border: Border.all(
                    color: isAligned
                        ? const Color(0xFF34D399).withValues(alpha: 0.92)
                        : Colors.white.withValues(alpha: 0.48),
                    width: isAligned ? 2.2 : 1.25,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: isAligned
                          ? const Color(0xFF10B981).withValues(alpha: 0.38)
                          : Colors.black.withValues(alpha: 0.45),
                      blurRadius: isAligned ? 28 : 20,
                      spreadRadius: isAligned ? 2 : 0,
                    ),
                  ],
                ),
              ),
            ),
          ),

          // Custom-painted rotating ticks, cardinals & gold Mosque Qibla needle
          CustomPaint(
            size: Size.square(size),
            painter: _MiPrayFrostedQiblaPainter(
              headingDeg: headingDeg,
              qiblaBearingDeg: qiblaBearingDeg,
              solarAzimuthDeg: solarAzimuthDeg,
              isAligned: isAligned,
            ),
          ),
        ],
      ),
    );
  }
}

class _MiPrayFrostedQiblaPainter extends CustomPainter {
  final double headingDeg;
  final double qiblaBearingDeg;
  final double? solarAzimuthDeg;
  final bool isAligned;

  const _MiPrayFrostedQiblaPainter({
    required this.headingDeg,
    required this.qiblaBearingDeg,
    required this.solarAzimuthDeg,
    required this.isAligned,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.width / 2;

    // 1. Rotating compass rose (ticks + N / E / S / W)
    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(-headingDeg * math.pi / 180.0);

    final majorTickPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.72)
      ..strokeWidth = 1.8
      ..strokeCap = StrokeCap.round;
    final minorTickPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.24)
      ..strokeWidth = 1.0
      ..strokeCap = StrokeCap.round;

    for (int i = 0; i < 36; i++) {
      final deg = i * 10.0;
      final rad = (deg - 90.0) * math.pi / 180.0;
      final isCardinal = i % 9 == 0;
      final isThirty = i % 3 == 0;
      if (isCardinal) continue; // Cardinal letters sit here

      final outerR = radius - 6.0;
      final innerR = isThirty ? radius - 17.0 : radius - 11.0;
      canvas.drawLine(
        Offset(math.cos(rad) * innerR, math.sin(rad) * innerR),
        Offset(math.cos(rad) * outerR, math.sin(rad) * outerR),
        isThirty ? majorTickPaint : minorTickPaint,
      );
    }

    // Cardinal markers: N, E, S, W
    const cardinals = [
      (0.0, 'N', true),
      (90.0, 'E', false),
      (180.0, 'S', false),
      (270.0, 'W', false),
    ];
    for (final c in cardinals) {
      final rad = (c.$1 - 90.0) * math.pi / 180.0;
      final labelR = radius - 17.0;
      final pos = Offset(math.cos(rad) * labelR, math.sin(rad) * labelR);

      canvas.save();
      canvas.translate(pos.dx, pos.dy);
      canvas.rotate(c.$1 * math.pi / 180.0);

      final tp = TextPainter(
        text: TextSpan(
          text: c.$2,
          style: TextStyle(
            fontFamily: 'cairo',
            fontSize: c.$3 ? 15 : 13.5,
            fontWeight: FontWeight.w900,
            color: c.$3
                ? const Color(0xFFFDE68A)
                : Colors.white.withValues(alpha: 0.86),
            shadows: const [
              Shadow(color: Colors.black54, blurRadius: 4),
            ],
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(-tp.width / 2, -tp.height / 2));
      canvas.restore();
    }

    // Optional Solar Azimuth tiny amber marker on perimeter
    if (solarAzimuthDeg != null) {
      final sRad = (solarAzimuthDeg! - 90.0) * math.pi / 180.0;
      final sPos = Offset(
        math.cos(sRad) * (radius - 9),
        math.sin(sRad) * (radius - 9),
      );
      canvas.drawCircle(
        sPos,
        4.2,
        Paint()..color = const Color(0xFFFBBF24).withValues(alpha: 0.88),
      );
    }

    canvas.restore();

    // 2. Fixed vertical device-heading indicator line (12 o'clock from center)
    final headingLinePaint = Paint()
      ..color = isAligned
          ? const Color(0xFF34D399).withValues(alpha: 0.85)
          : const Color(0xFF3B82F6).withValues(alpha: 0.55)
      ..strokeWidth = 2.6
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(
      Offset(center.dx, center.dy - 14),
      Offset(center.dx, center.dy - radius * 0.42),
      headingLinePaint,
    );

    // 3. Glowing Gold Qibla Pointer Needle + Mosque/Kaaba Emblem
    final qiblaRelativeRad =
        ((qiblaBearingDeg - headingDeg) - 90.0) * math.pi / 180.0;
    final Color needleColor =
        isAligned ? const Color(0xFF34D399) : const Color(0xFFFBBF24);
    final Color needleGlow =
        isAligned ? const Color(0x8810B981) : const Color(0x88F59E0B);

    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(qiblaRelativeRad + math.pi / 2);

    final double needleLen = radius * 0.64;

    // Soft outer glow under needle
    canvas.drawLine(
      const Offset(0, -8),
      Offset(0, -needleLen + 8),
      Paint()
        ..color = needleGlow
        ..strokeWidth = 7.0
        ..strokeCap = StrokeCap.round
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6),
    );

    // Crisp metallic needle shaft
    canvas.drawLine(
      const Offset(0, -7),
      Offset(0, -needleLen + 10),
      Paint()
        ..color = needleColor
        ..strokeWidth = 2.6
        ..strokeCap = StrokeCap.round,
    );

    // Mosque / Kaaba Emblem at needle tip
    _drawMosqueEmblem(
      canvas,
      Offset(0, -needleLen - 4),
      scale: 1.0,
      color: needleColor,
      glowColor: needleGlow,
    );

    canvas.restore();

    // 4. Center Obsidian-Sapphire Pivot Hub
    canvas.drawCircle(
      center,
      8.5,
      Paint()..color = const Color(0xFF0E1D3A),
    );
    canvas.drawCircle(
      center,
      8.5,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6
        ..color = needleColor.withValues(alpha: 0.78),
    );
    canvas.drawCircle(
      center,
      3.0,
      Paint()..color = needleColor,
    );
  }

  void _drawMosqueEmblem(
    Canvas canvas,
    Offset pos, {
    required double scale,
    required Color color,
    required Color glowColor,
  }) {
    canvas.save();
    canvas.translate(pos.dx, pos.dy);
    canvas.scale(scale);

    // Halo behind emblem
    canvas.drawCircle(
      Offset.zero,
      14,
      Paint()
        ..color = glowColor
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8),
    );

    final fill = Paint()..color = color;

    // Base plinth
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTRB(-11, 2, 11, 9),
        const Radius.circular(2),
      ),
      fill,
    );

    // Central dome
    final dome = Path()
      ..moveTo(-6.5, 2.5)
      ..quadraticBezierTo(-6.5, -5.5, 0, -9.5)
      ..quadraticBezierTo(6.5, -5.5, 6.5, 2.5)
      ..close();
    canvas.drawPath(dome, fill);

    // Spire finial
    canvas.drawLine(
      const Offset(0, -9.5),
      const Offset(0, -12.5),
      Paint()
        ..color = color
        ..strokeWidth = 1.5
        ..strokeCap = StrokeCap.round,
    );

    // Left & right twin minarets
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTRB(-11, -5.5, -8.2, 3),
        const Radius.circular(1),
      ),
      fill,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTRB(8.2, -5.5, 11, 3),
        const Radius.circular(1),
      ),
      fill,
    );

    // Tiny arched doorway cutout
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTRB(-2.2, 3.8, 2.2, 9.0),
        const Radius.circular(2),
      ),
      Paint()..color = const Color(0xFF0A1429),
    );

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _MiPrayFrostedQiblaPainter old) {
    return (old.headingDeg - headingDeg).abs() > 0.1 ||
        (old.qiblaBearingDeg - qiblaBearingDeg).abs() > 0.1 ||
        old.solarAzimuthDeg != solarAzimuthDeg ||
        old.isAligned != isAligned;
  }
}

// =============================================================================
// LUXURY MIDNIGHT-SAPPHIRE & GOLD 33-BEAD CIRCULAR TASBIH RING
// =============================================================================

/// Signature interactive 33-bead circular Tasbih rosary in deep lapis-sapphire
/// & champagne gold with a large gold Imam bead at 12 o'clock, ornate gold
/// finial + sapphire silk tassel (`Rumbai`) at 6 o'clock, and clickable center
/// counter medallion.
class MiPrayTasbihBeadsRing extends StatelessWidget {
  final int count;
  final int target;
  final bool doneTarget;
  final bool isBlinking;
  final bool voiceActive;
  final bool voiceSpeaking;
  final bool isId;
  final VoidCallback onTap;
  final double size;

  const MiPrayTasbihBeadsRing({
    super.key,
    required this.count,
    required this.target,
    required this.doneTarget,
    required this.isBlinking,
    required this.voiceActive,
    required this.voiceSpeaking,
    required this.isId,
    required this.onTap,
    this.size = 276,
  });

  @override
  Widget build(BuildContext context) {
    // Extra bottom space for the hanging gold finial & sapphire silk tassel
    final double totalHeight = size + 46;
    final double innerDialDiameter = size * 0.57;

    return GestureDetector(
      key: const ValueKey('sajadah_tasbih_tap_btn'),
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: SizedBox(
        width: size,
        height: totalHeight,
        child: Stack(
          alignment: Alignment.topCenter,
          children: [
            // 1. Custom-painted 33-Bead Rosary + Gold Imam Bead + Silk Tassel
            Positioned(
              top: 0,
              child: CustomPaint(
                size: Size(size, totalHeight),
                painter: _MiPrayTasbihBeadsPainter(
                  count: count,
                  target: target,
                  doneTarget: doneTarget,
                  isBlinking: isBlinking,
                  ringDiameter: size,
                ),
              ),
            ),

            // 2. Clickable Center Sapphire-Navy Counter Medallion
            Positioned(
              top: (size - innerDialDiameter) / 2,
              child: AnimatedScale(
                scale: isBlinking ? 1.045 : (voiceSpeaking ? 1.02 : 1.0),
                duration: const Duration(milliseconds: 140),
                curve: Curves.easeOutBack,
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 160),
                  width: innerDialDiameter,
                  height: innerDialDiameter,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: RadialGradient(
                      center: const Alignment(0.0, -0.25),
                      radius: 0.92,
                      colors: doneTarget
                          ? const [
                              Color(0xFF28375E),
                              Color(0xFF172343),
                              Color(0xFF0E1731),
                            ]
                          : const [
                              Color(0xFF233560),
                              Color(0xFF172549),
                              Color(0xFF101B38),
                            ],
                    ),
                    border: Border.all(
                      color: doneTarget || isBlinking
                          ? const Color(0xFFFDE68A).withValues(alpha: 0.85)
                          : const Color(0xFFFDE68A).withValues(alpha: 0.34),
                      width: isBlinking ? 2.0 : 1.3,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: (doneTarget || isBlinking
                                ? const Color(0xFFF59E0B)
                                : const Color(0xFF1E3A8A))
                            .withValues(alpha: isBlinking ? 0.38 : 0.25),
                        blurRadius: isBlinking ? 24 : 16,
                        spreadRadius: isBlinking ? 2 : 0,
                      ),
                    ],
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        '$count',
                        key: const ValueKey('sajadah_tasbih_count'),
                        style: TextStyle(
                          fontFamily: 'cairo',
                          color: doneTarget
                              ? const Color(0xFFFDE68A)
                              : Colors.white,
                          fontSize: innerDialDiameter * 0.29,
                          fontWeight: FontWeight.w900,
                          height: 1.0,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        '/ $target',
                        style: TextStyle(
                          fontFamily: 'cairo',
                          color: Colors.white.withValues(alpha: 0.62),
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      if (doneTarget || voiceActive) ...[
                        const SizedBox(height: 4),
                        Text(
                          doneTarget
                              ? (isId ? 'Target Tercapai ✨' : 'Completed ✨')
                              : (voiceSpeaking
                                  ? (isId ? 'Terdeteksi...' : 'Detected...')
                                  : (isId ? 'Dengar Suara...' : 'Listening...')),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: 'cairo',
                            color: doneTarget
                                ? const Color(0xFFFBBF24)
                                : const Color(0xFF5EEAD4),
                            fontSize: 10,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MiPrayTasbihBeadsPainter extends CustomPainter {
  final int count;
  final int target;
  final bool doneTarget;
  final bool isBlinking;
  final double ringDiameter;

  const _MiPrayTasbihBeadsPainter({
    required this.count,
    required this.target,
    required this.doneTarget,
    required this.isBlinking,
    required this.ringDiameter,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(ringDiameter / 2, ringDiameter / 2);
    final double beadOrbitR = ringDiameter * 0.425;
    const int visualBeads = 33;

    // Subtle silk cord underneath all beads
    canvas.drawCircle(
      center,
      beadOrbitR,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6
        ..color = const Color(0xFF334778).withValues(alpha: 0.65),
    );

    // Map current progress onto the 33 beads cleanly (supports 3/33/99/100)
    final int filledBeads = target <= 0
        ? 0
        : (count == 0
            ? 0
            : ((count % target == 0 && count > 0)
                ? visualBeads
                : ((count % target) * visualBeads / target).ceil().clamp(1, visualBeads)));

    // 1. Draw tiny gleaming gold spacer beads between the 33 sapphire beads
    for (int i = 0; i < visualBeads; i++) {
      final double spacerAngle =
          -math.pi / 2 + ((i + 0.5) / visualBeads) * 2 * math.pi;
      final Offset spPos = Offset(
        center.dx + math.cos(spacerAngle) * beadOrbitR,
        center.dy + math.sin(spacerAngle) * beadOrbitR,
      );
      canvas.drawCircle(
        spPos,
        2.3,
        Paint()
          ..shader = RadialGradient(
            center: const Alignment(-0.3, -0.3),
            colors: const [Color(0xFFFEF08A), Color(0xFFB47B14)],
          ).createShader(Rect.fromCircle(center: spPos, radius: 2.3)),
      );
    }

    // 2. Draw the 33 beads (index 0 at 12 o'clock is the larger Gold Imam Bead)
    for (int i = 0; i < visualBeads; i++) {
      final double angle = -math.pi / 2 + (i / visualBeads) * 2 * math.pi;
      final Offset pos = Offset(
        center.dx + math.cos(angle) * beadOrbitR,
        center.dy + math.sin(angle) * beadOrbitR,
      );

      if (i == 0) {
        // Prominent 12 o'clock Gold Imam Bead
        final double imamR = ringDiameter * 0.056;
        canvas.drawCircle(
          pos,
          imamR + 4,
          Paint()
            ..color = const Color(0xFFF59E0B)
                .withValues(alpha: doneTarget ? 0.50 : 0.25)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 7),
        );
        canvas.drawCircle(
          pos,
          imamR,
          Paint()
            ..shader = RadialGradient(
              center: const Alignment(-0.35, -0.35),
              colors: const [
                Color(0xFFFEF9C3),
                Color(0xFFFBBF24),
                Color(0xFFB45309),
              ],
              stops: const [0.0, 0.55, 1.0],
            ).createShader(Rect.fromCircle(center: pos, radius: imamR)),
        );
        continue;
      }

      final bool isCurrentActive = count > 0 && i == filledBeads;
      final bool isCompleted = i <= filledBeads && count > 0;
      final double beadR =
          isCurrentActive ? ringDiameter * 0.036 : ringDiameter * 0.031;

      if (isCurrentActive) {
        canvas.drawCircle(
          pos,
          beadR + 5,
          Paint()
            ..color = const Color(0xFFFBBF24)
                .withValues(alpha: isBlinking ? 0.65 : 0.42)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6),
        );
      }

      final List<Color> beadColors = isCurrentActive
          ? const [Color(0xFFFEF3C7), Color(0xFFF59E0B), Color(0xFF92400E)]
          : (isCompleted
              ? const [Color(0xFF6082D6), Color(0xFF2B4589), Color(0xFF162552)]
              : const [Color(0xFF3E5285), Color(0xFF23325C), Color(0xFF141E3B)]);

      canvas.drawCircle(
        pos,
        beadR,
        Paint()
          ..shader = RadialGradient(
            center: const Alignment(-0.35, -0.35),
            colors: beadColors,
            stops: const [0.0, 0.58, 1.0],
          ).createShader(Rect.fromCircle(center: pos, radius: beadR)),
      );

      // Subtle gold rim on completed beads
      if (isCompleted && !isCurrentActive) {
        canvas.drawCircle(
          pos,
          beadR,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 0.9
            ..color = const Color(0xFFFDE68A).withValues(alpha: 0.42),
        );
      }
    }

    // 3. Ornate Gold Finial & Layered Sapphire Silk Tassel at 6 o'clock
    final double tasselTopY = center.dy + beadOrbitR + 7;
    final double cx = center.dx;

    // Gold neck connector
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(center: Offset(cx, tasselTopY + 3), width: 7, height: 6),
        const Radius.circular(2),
      ),
      Paint()..color = const Color(0xFFD97706),
    );

    // Sculpted Gold Teardrop Finial Bead
    final finialCenter = Offset(cx, tasselTopY + 12);
    canvas.drawOval(
      Rect.fromCenter(center: finialCenter, width: 17, height: 15),
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(-0.35, -0.3),
          colors: const [
            Color(0xFFFEF08A),
            Color(0xFFF59E0B),
            Color(0xFF92400E),
          ],
        ).createShader(
          Rect.fromCenter(center: finialCenter, width: 17, height: 15),
        ),
    );

    // Gold collar ring above silk strands
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(center: Offset(cx, tasselTopY + 21), width: 11, height: 4),
        const Radius.circular(2),
      ),
      Paint()..color = const Color(0xFFFBBF24),
    );

    // Fanned Sapphire Silk Tassel Strands (Rumbai)
    final double strandStartY = tasselTopY + 23;
    final double strandEndY = tasselTopY + 46;
    const int strandCount = 11;
    for (int s = 0; s < strandCount; s++) {
      final double t = (s / (strandCount - 1)) * 2 - 1; // -1.0 .. +1.0
      final double topX = cx + t * 4.0;
      final double botX = cx + t * 17.5;
      final double botY = strandEndY - (t.abs() * 2.5);
      final bool isCenterStrand = t.abs() < 0.35;

      canvas.drawLine(
        Offset(topX, strandStartY),
        Offset(botX, botY),
        Paint()
          ..color = isCenterStrand
              ? const Color(0xFF4F69A8)
              : const Color(0xFF2B3E70)
          ..strokeWidth = 1.7
          ..strokeCap = StrokeCap.round,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _MiPrayTasbihBeadsPainter old) {
    return old.count != count ||
        old.target != target ||
        old.doneTarget != doneTarget ||
        old.isBlinking != isBlinking;
  }
}
