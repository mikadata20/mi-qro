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
// LUXURY CRIMSON-RUBY & SILVER MARQUISE GEMSTONE 33-BEAD CIRCULAR TASBIH RING
// =============================================================================

/// Signature interactive 33-bead circular Tasbih rosary featuring glossy
/// crimson-ruby beads with gold spacer beads, a large golden Imam bead at
/// 12 o'clock, sculpted gold finial + crimson silk tassel at 6 o'clock, and a
/// centerpiece Silver/Platinum Marquise Bezel holding a faceted Ruby Gemstone
/// ("Batu Tengah") that ignites with blazing molten energy veins, light flares,
/// and ember sparks for several seconds whenever the target count is reached.
class MiPrayTasbihBeadsRing extends StatefulWidget {
  final int count;
  final int target;
  final bool doneTarget;
  final bool isBlinking;
  final bool voiceActive;
  final bool voiceSpeaking;
  final bool isId;
  final VoidCallback onTap;
  final double size;

  /// Incremented by the parent whenever target count is reached to trigger the
  /// multi-second incandescent gemstone blaze animation.
  final int targetPulseEpoch;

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
    this.targetPulseEpoch = 0,
  });

  @override
  State<MiPrayTasbihBeadsRing> createState() => _MiPrayTasbihBeadsRingState();
}

class _MiPrayTasbihBeadsRingState extends State<MiPrayTasbihBeadsRing>
    with TickerProviderStateMixin {
  late final AnimationController _igniteCtrl;
  late final AnimationController _tapPulseCtrl;

  @override
  void initState() {
    super.initState();
    _igniteCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 3600),
    );
    _tapPulseCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 260),
    );
    if (widget.doneTarget) {
      _igniteCtrl.forward(from: 0.0);
    }
  }

  @override
  void didUpdateWidget(covariant MiPrayTasbihBeadsRing oldWidget) {
    super.didUpdateWidget(oldWidget);
    final bool targetTriggered =
        widget.targetPulseEpoch != oldWidget.targetPulseEpoch ||
        (widget.doneTarget && !oldWidget.doneTarget);
    if (targetTriggered) {
      _igniteCtrl.forward(from: 0.0);
    } else if (widget.count > oldWidget.count) {
      _tapPulseCtrl.forward(from: 0.0);
    }
  }

  @override
  void dispose() {
    _igniteCtrl.dispose();
    _tapPulseCtrl.dispose();
    super.dispose();
  }

  /// Smooth envelope for the 3.6-second gemstone ignition:
  /// - 0.00..0.10 (0.36s): fast molten ignition ramp-up
  /// - 0.10..0.74 (2.30s): sustained blazing ruby-gold peak with organic breath
  /// - 0.74..1.00 (0.94s): graceful ember cooldown back to deep ruby crystal
  double _computeIgniteIntensity(double t) {
    if (t <= 0.0 || t >= 1.0) return 0.0;
    if (t < 0.10) {
      return Curves.easeOutCubic.transform(t / 0.10);
    }
    if (t < 0.74) {
      final double local = (t - 0.10) / 0.64;
      final double breath =
          0.90 + 0.10 * math.sin(local * math.pi * 6.0);
      return breath.clamp(0.0, 1.0);
    }
    final double fade = 1.0 - ((t - 0.74) / 0.26);
    return Curves.easeInOutCubic.transform(fade.clamp(0.0, 1.0));
  }

  @override
  Widget build(BuildContext context) {
    final double size = widget.size;
    // Extra bottom space for the hanging gold finial & crimson ruby silk tassel
    final double totalHeight = size + 46;
    final double bezelCenterY = size / 2;
    final double countFontSize = (size * 0.195).clamp(34.0, 52.0);

    return GestureDetector(
      key: const ValueKey('sajadah_tasbih_tap_btn'),
      behavior: HitTestBehavior.opaque,
      onTap: widget.onTap,
      child: SizedBox(
        width: size,
        height: totalHeight,
        child: AnimatedBuilder(
          animation: Listenable.merge([_igniteCtrl, _tapPulseCtrl]),
          builder: (context, _) {
            final double igniteT = _igniteCtrl.value;
            final double igniteIntensity = _computeIgniteIntensity(igniteT);
            final double tapPulse = _tapPulseCtrl.isAnimating
                ? math.sin(_tapPulseCtrl.value * math.pi)
                : 0.0;
            final bool isIgniting = igniteIntensity > 0.02;
            final double stoneScale = 1.0 +
                (tapPulse * 0.032) +
                (igniteIntensity * 0.055) +
                (widget.voiceSpeaking ? 0.015 : 0.0);

            return Stack(
              alignment: Alignment.topCenter,
              children: [
                // 1. Custom-painted 33 Crimson Ruby Beads + Gold Spacers +
                //    Gold Imam Bead + Crimson Tassel + Silver Marquise Bezel +
                //    Faceted Ruby Gemstone & Blazing Fire FX
                Positioned(
                  top: 0,
                  child: CustomPaint(
                    size: Size(size, totalHeight),
                    painter: _MiPrayTasbihBeadsPainter(
                      count: widget.count,
                      target: widget.target,
                      doneTarget: widget.doneTarget,
                      isBlinking: widget.isBlinking,
                      ringDiameter: size,
                      igniteProgress: igniteT,
                      igniteIntensity: igniteIntensity,
                      tapPulse: tapPulse,
                      stoneScale: stoneScale,
                    ),
                  ),
                ),

                // 2. Crisp Centered Counter Overlay over the Ruby Gemstone
                Positioned(
                  top: bezelCenterY - (size * 0.21),
                  width: size * 0.44,
                  height: size * 0.42,
                  child: Transform.scale(
                    scale: stoneScale,
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          '${widget.count}',
                          key: const ValueKey('sajadah_tasbih_count'),
                          style: TextStyle(
                            fontFamily: 'cairo',
                            color: isIgniting
                                ? const Color(0xFFFFFDF5)
                                : Colors.white,
                            fontSize: countFontSize,
                            fontWeight: FontWeight.w900,
                            height: 0.98,
                            fontFeatures: const [FontFeature.tabularFigures()],
                            shadows: [
                              Shadow(
                                color: isIgniting
                                    ? const Color(0xDD9A3412)
                                    : const Color(0xCC2A0409),
                                blurRadius: isIgniting ? 12 : 8,
                                offset: const Offset(0, 1.5),
                              ),
                              if (isIgniting)
                                Shadow(
                                  color: const Color(0xFFFDE68A)
                                      .withValues(alpha: 0.85 * igniteIntensity),
                                  blurRadius: 16,
                                ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 1),
                        Text(
                          '/ ${widget.target}',
                          style: TextStyle(
                            fontFamily: 'cairo',
                            color: Colors.white
                                .withValues(alpha: isIgniting ? 0.94 : 0.78),
                            fontSize: (size * 0.068).clamp(12.5, 16.0),
                            fontWeight: FontWeight.w800,
                            shadows: const [
                              Shadow(
                                color: Color(0xCC2A0409),
                                blurRadius: 6,
                                offset: Offset(0, 1),
                              ),
                            ],
                          ),
                        ),
                        if (isIgniting ||
                            widget.doneTarget ||
                            widget.voiceActive) ...[
                          const SizedBox(height: 3),
                          Text(
                            (isIgniting || widget.doneTarget)
                                ? (widget.isId
                                    ? 'Tercapai ✨'
                                    : 'Reached ✨')
                                : (widget.voiceSpeaking
                                    ? (widget.isId
                                        ? 'Terdeteksi...'
                                        : 'Detected...')
                                    : (widget.isId
                                        ? 'Dengar...'
                                        : 'Listening...')),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontFamily: 'cairo',
                              color: (isIgniting || widget.doneTarget)
                                  ? const Color(0xFFFEF08A)
                                  : const Color(0xFF5EEAD4),
                              fontSize: 9.5,
                              fontWeight: FontWeight.w900,
                              shadows: const [
                                Shadow(
                                  color: Color(0xDD1A0308),
                                  blurRadius: 5,
                                ),
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ],
            );
          },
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
  final double igniteProgress;
  final double igniteIntensity;
  final double tapPulse;
  final double stoneScale;

  const _MiPrayTasbihBeadsPainter({
    required this.count,
    required this.target,
    required this.doneTarget,
    required this.isBlinking,
    required this.ringDiameter,
    required this.igniteProgress,
    required this.igniteIntensity,
    required this.tapPulse,
    required this.stoneScale,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(ringDiameter / 2, ringDiameter / 2);
    final double beadOrbitR = ringDiameter * 0.435;
    const int visualBeads = 33;

    // 1. Subtle deep crimson-gold silk cord underneath all 33 beads
    canvas.drawCircle(
      center,
      beadOrbitR,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6
        ..color = Color.lerp(
          const Color(0xFF6B1427).withValues(alpha: 0.72),
          const Color(0xFFF59E0B).withValues(alpha: 0.80),
          igniteIntensity * 0.65,
        )!,
    );

    // Map current progress onto the 33 beads cleanly (supports 3/33/99/100)
    final int filledBeads = target <= 0
        ? 0
        : (count == 0
            ? 0
            : ((count % target == 0 && count > 0)
                ? visualBeads
                : ((count % target) * visualBeads / target)
                    .ceil()
                    .clamp(1, visualBeads)));

    // 2. Tiny gleaming gold spacer beads between the 33 crimson ruby beads
    for (int i = 0; i < visualBeads; i++) {
      final double spacerAngle =
          -math.pi / 2 + ((i + 0.5) / visualBeads) * 2 * math.pi;
      final Offset spPos = Offset(
        center.dx + math.cos(spacerAngle) * beadOrbitR,
        center.dy + math.sin(spacerAngle) * beadOrbitR,
      );
      canvas.drawCircle(
        spPos,
        2.4,
        Paint()
          ..shader = const RadialGradient(
            center: Alignment(-0.32, -0.32),
            colors: [Color(0xFFFEF9C3), Color(0xFFF59E0B), Color(0xFF92400E)],
            stops: [0.0, 0.55, 1.0],
          ).createShader(Rect.fromCircle(center: spPos, radius: 2.4)),
      );
    }

    // 3. Draw the 33 beads (index 0 at 12 o'clock is the large Gold Imam Bead,
    //    indices 1..32 are glossy 3D Crimson Ruby beads)
    for (int i = 0; i < visualBeads; i++) {
      final double angle = -math.pi / 2 + (i / visualBeads) * 2 * math.pi;
      final Offset pos = Offset(
        center.dx + math.cos(angle) * beadOrbitR,
        center.dy + math.sin(angle) * beadOrbitR,
      );

      if (i == 0) {
        // Prominent 12 o'clock Gold Imam Bead
        final double imamR = ringDiameter * 0.058;
        canvas.drawCircle(
          pos,
          imamR + 5 + (igniteIntensity * 4),
          Paint()
            ..color = const Color(0xFFF59E0B).withValues(
              alpha: 0.28 + (igniteIntensity * 0.45),
            )
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8),
        );
        canvas.drawCircle(
          pos,
          imamR,
          Paint()
            ..shader = const RadialGradient(
              center: Alignment(-0.32, -0.32),
              colors: [
                Color(0xFFFFFBEB),
                Color(0xFFFBBF24),
                Color(0xFFD97706),
                Color(0xFF78350F),
              ],
              stops: [0.0, 0.42, 0.78, 1.0],
            ).createShader(Rect.fromCircle(center: pos, radius: imamR)),
        );
        continue;
      }

      final bool isCurrentActive = count > 0 && i == filledBeads;
      final bool isCompleted = i <= filledBeads && count > 0;
      final double waveBoost = igniteIntensity > 0
          ? (0.5 +
                  0.5 *
                      math.sin(
                        (igniteProgress * 12.0) - (i / visualBeads) * math.pi * 2,
                      )) *
              igniteIntensity
          : 0.0;
      final double beadR =
          isCurrentActive ? ringDiameter * 0.0365 : ringDiameter * 0.0325;

      // Subtle outer glow on active bead or during golden target celebration wave
      if (isCurrentActive || waveBoost > 0.25) {
        canvas.drawCircle(
          pos,
          beadR + 4.5,
          Paint()
            ..color = (isCurrentActive
                    ? const Color(0xFFFB923C)
                    : const Color(0xFFF43F5E))
                .withValues(
              alpha: isCurrentActive
                  ? (isBlinking ? 0.68 : 0.44)
                  : (waveBoost * 0.42),
            )
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5),
        );
      }

      // Glossy 3D Ruby Bead body
      final List<Color> beadColors = isCurrentActive
          ? const [
              Color(0xFFFECDD3),
              Color(0xFFF43F5E),
              Color(0xFFBE123C),
              Color(0xFF58081B),
            ]
          : (isCompleted
              ? const [
                  Color(0xFFFB7185),
                  Color(0xFFE11D48),
                  Color(0xFF9F1239),
                  Color(0xFF4C0519),
                ]
              : const [
                  Color(0xFFE11D48),
                  Color(0xFF9F1239),
                  Color(0xFF6B0A24),
                  Color(0xFF2D030F),
                ]);

      canvas.drawCircle(
        pos,
        beadR,
        Paint()
          ..shader = RadialGradient(
            center: const Alignment(-0.34, -0.34),
            colors: beadColors,
            stops: const [0.0, 0.36, 0.74, 1.0],
          ).createShader(Rect.fromCircle(center: pos, radius: beadR)),
      );

      // Crisp glassy top-left specular glint on every ruby bead
      canvas.drawOval(
        Rect.fromCenter(
          center: Offset(pos.dx - beadR * 0.28, pos.dy - beadR * 0.30),
          width: beadR * 0.44,
          height: beadR * 0.26,
        ),
        Paint()
          ..color = Colors.white.withValues(
            alpha: isCurrentActive ? 0.72 : (isCompleted ? 0.56 : 0.42),
          ),
      );

      // Subtle warm ruby rim bounce light on bottom-right edge
      canvas.drawCircle(
        pos,
        beadR - 0.5,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.85
          ..color = (isCurrentActive
                  ? const Color(0xFFFDE68A)
                  : const Color(0xFFFB7185))
              .withValues(alpha: isCurrentActive ? 0.65 : 0.28),
      );
    }

    // 4. Ornate Gold Finial & Crimson Ruby Silk Tassel (`Rumbai`) at 6 o'clock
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
        ..shader = const RadialGradient(
          center: Alignment(-0.35, -0.3),
          colors: [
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

    // Fanned Crimson Ruby Silk Tassel Strands (Rumbai)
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
              ? const Color(0xFFE11D48)
              : const Color(0xFF881337)
          ..strokeWidth = 1.75
          ..strokeCap = StrokeCap.round,
      );
    }

    // 5. Center Concentric Orbital Halo + Silver Marquise Bezel + Faceted Ruby Stone
    _drawCenterGemstoneMedallion(canvas, center);
  }

  void _drawCenterGemstoneMedallion(Canvas canvas, Offset center) {
    final double haloR = ringDiameter * 0.295;
    final double glowEnergy = (igniteIntensity + tapPulse * 0.32).clamp(0.0, 1.0);

    // A. Ambient Ruby / Molten Aura Behind the Stone
    if (glowEnergy > 0.01) {
      canvas.drawCircle(
        center,
        haloR * (0.95 + 0.14 * igniteIntensity),
        Paint()
          ..shader = RadialGradient(
            colors: [
              const Color(0xFFFDE68A).withValues(alpha: 0.42 * glowEnergy),
              const Color(0xFFF97316).withValues(alpha: 0.34 * glowEnergy),
              const Color(0xFFDC2626).withValues(alpha: 0.20 * glowEnergy),
              Colors.transparent,
            ],
            stops: const [0.0, 0.36, 0.68, 1.0],
          ).createShader(
            Rect.fromCircle(
              center: center,
              radius: haloR * (0.95 + 0.14 * igniteIntensity),
            ),
          ),
      );
    } else {
      // Subtle resting crimson ambient shadow/glow
      canvas.drawCircle(
        center,
        haloR * 0.86,
        Paint()
          ..shader = RadialGradient(
            colors: [
              const Color(0xFF9F1239).withValues(alpha: 0.22),
              Colors.transparent,
            ],
          ).createShader(Rect.fromCircle(center: center, radius: haloR * 0.86)),
      );
    }

    // B. Thin Metallic Concentric Orbital Halo Ring
    canvas.drawCircle(
      center,
      haloR,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.15 + (0.65 * igniteIntensity)
        ..shader = SweepGradient(
          colors: [
            const Color(0xFFFDE68A)
                .withValues(alpha: 0.28 + 0.60 * igniteIntensity),
            const Color(0xFFE2E8F0)
                .withValues(alpha: 0.55 + 0.35 * igniteIntensity),
            const Color(0xFFFB923C)
                .withValues(alpha: 0.22 + 0.65 * igniteIntensity),
            const Color(0xFFFDE68A)
                .withValues(alpha: 0.28 + 0.60 * igniteIntensity),
          ],
        ).createShader(Rect.fromCircle(center: center, radius: haloR)),
    );

    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.scale(stoneScale);

    final double bezelW = ringDiameter * 0.42;
    final double bezelH = ringDiameter * 0.50;
    final double halfW = bezelW / 2;
    final double halfH = bezelH / 2;

    // C. Sculpted Silver / Platinum Marquise (Ogee-Diamond) Outer Bezel Path
    Path buildMarquisePath(double hw, double hh) {
      return Path()
        ..moveTo(0, -hh)
        ..cubicTo(hw * 0.22, -hh * 0.86, hw, -hh * 0.48, hw, 0)
        ..cubicTo(hw, hh * 0.48, hw * 0.22, hh * 0.86, 0, hh)
        ..cubicTo(-hw * 0.22, hh * 0.86, -hw, hh * 0.48, -hw, 0)
        ..cubicTo(-hw, -hh * 0.48, -hw * 0.22, -hh * 0.86, 0, -hh)
        ..close();
    }

    final Path outerBezel = buildMarquisePath(halfW, halfH);
    final Path midRidge = buildMarquisePath(halfW * 0.84, halfH * 0.85);
    final Rect bezelRect = Rect.fromCenter(
      center: Offset.zero,
      width: bezelW,
      height: bezelH,
    );

    // Soft drop shadow behind metallic bezel
    canvas.drawPath(
      outerBezel.shift(const Offset(0, 3)),
      Paint()
        ..color = const Color(0xAA020617)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 9),
    );

    // Outer Brushed Silver/Platinum Metallic Fill
    canvas.drawPath(
      outerBezel,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            const Color(0xFFF8FAFC),
            const Color(0xFFCBD5E1),
            const Color(0xFF64748B),
            const Color(0xFFE2E8F0),
            const Color(0xFF475569),
            const Color(0xFFF1F5F9),
          ],
          stops: const [0.0, 0.20, 0.44, 0.62, 0.84, 1.0],
        ).createShader(bezelRect),
    );

    // Warm molten fire reflection across metallic silver flanks when ignited
    if (glowEnergy > 0.01) {
      canvas.drawPath(
        outerBezel,
        Paint()
          ..shader = RadialGradient(
            colors: [
              const Color(0xFFFB923C).withValues(alpha: 0.42 * glowEnergy),
              const Color(0xFFF97316).withValues(alpha: 0.14 * glowEnergy),
              Colors.transparent,
            ],
          ).createShader(bezelRect),
      );
    }

    // Sculpted recessed silver bevel ring
    canvas.drawPath(
      midRidge,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.bottomRight,
          end: Alignment.topLeft,
          colors: [
            Color(0xFF334155),
            Color(0xFF94A3B8),
            Color(0xFFE2E8F0),
            Color(0xFF475569),
          ],
        ).createShader(bezelRect),
    );

    // Crisp specular chrome edge stroke
    canvas.drawPath(
      outerBezel,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.35
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Colors.white.withValues(alpha: 0.90),
            const Color(0xFF94A3B8).withValues(alpha: 0.45),
            const Color(0xFFFDE68A).withValues(alpha: 0.35 + 0.50 * glowEnergy),
          ],
        ).createShader(bezelRect),
    );

    // D. Center Faceted Ruby / Garnet Gemstone Well ("Batu Tengah")
    final double gemW = bezelW * 0.64;
    final double gemH = bezelH * 0.66;
    final Rect gemRect = Rect.fromCenter(
      center: Offset.zero,
      width: gemW,
      height: gemH,
    );
    final Path gemClip = Path()..addOval(gemRect);

    // Dark recessed setting rim around the stone
    canvas.drawOval(
      gemRect.inflate(2.2),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.6
        ..color = Color.lerp(
          const Color(0xFF1E293B),
          const Color(0xFF9A3412),
          glowEnergy * 0.75,
        )!,
    );

    canvas.save();
    canvas.clipPath(gemClip);

    // Base Ruby-Garnet Gradient (deep translucent crimson at rest -> blazing molten ruby when ignited)
    canvas.drawOval(
      gemRect,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(0.0, -0.10),
          radius: 0.85,
          colors: [
            Color.lerp(
              const Color(0xFF9F1239),
              const Color(0xFFFFF7ED),
              glowEnergy * 0.82,
            )!,
            Color.lerp(
              const Color(0xFF6B0A20),
              const Color(0xFFF97316),
              glowEnergy * 0.90,
            )!,
            Color.lerp(
              const Color(0xFF3A0410),
              const Color(0xFFDC2626),
              glowEnergy * 0.85,
            )!,
            Color.lerp(
              const Color(0xFF1C0208),
              const Color(0xFF7F1D1D),
              glowEnergy * 0.80,
            )!,
          ],
          stops: const [0.0, 0.34, 0.70, 1.0],
        ).createShader(gemRect),
    );

    // Internal Geometric Ruby Crystal Facet Polygons (give genuine 3D stone depth)
    final double gx = gemW / 2;
    final double gy = gemH / 2;
    final List<List<Offset>> facets = [
      [
        Offset(0, -gy),
        Offset(gx * 0.58, -gy * 0.48),
        Offset(0, -gy * 0.22),
        Offset(-gx * 0.58, -gy * 0.48),
      ],
      [
        Offset(-gx, -gy * 0.15),
        Offset(-gx * 0.48, -gy * 0.46),
        Offset(-gx * 0.22, gy * 0.18),
        Offset(-gx * 0.88, gy * 0.42),
      ],
      [
        Offset(gx, -gy * 0.15),
        Offset(gx * 0.88, gy * 0.42),
        Offset(gx * 0.24, gy * 0.20),
        Offset(gx * 0.48, -gy * 0.46),
      ],
      [
        Offset(-gx * 0.52, gy * 0.55),
        Offset(0, gy * 0.24),
        Offset(gx * 0.52, gy * 0.55),
        Offset(0, gy),
      ],
      [
        Offset(-gx * 0.34, -gy * 0.20),
        Offset(gx * 0.34, -gy * 0.20),
        Offset(gx * 0.24, gy * 0.34),
        Offset(-gx * 0.24, gy * 0.34),
      ],
    ];

    for (int f = 0; f < facets.length; f++) {
      final path = Path()..addPolygon(facets[f], true);
      final bool isBrightFacet = f == 0 || f == 4;
      canvas.drawPath(
        path,
        Paint()
          ..color = (isBrightFacet
                  ? Color.lerp(
                      const Color(0xFFE11D48),
                      const Color(0xFFFDE68A),
                      glowEnergy * 0.78,
                    )!
                  : Color.lerp(
                      const Color(0xFF4C0519),
                      const Color(0xFFB91C1C),
                      glowEnergy * 0.65,
                    )!)
              .withValues(alpha: isBrightFacet ? 0.28 : 0.36),
      );
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.8
          ..color = Color.lerp(
            const Color(0xFFFB7185).withValues(alpha: 0.22),
            const Color(0xFFFEF08A).withValues(alpha: 0.70),
            glowEnergy,
          )!,
      );
    }

    // Incandescent Molten Energy Cracks / Veins Inside the Stone When Ignited!
    if (glowEnergy > 0.02) {
      final double flicker = 0.80 +
          0.20 * math.sin(igniteProgress * math.pi * 16.0);
      final double veinAlpha = (glowEnergy * flicker).clamp(0.0, 1.0);

      final List<Path> veins = [
        Path()
          ..moveTo(-gx * 0.62, -gy * 0.56)
          ..lineTo(-gx * 0.22, -gy * 0.16)
          ..lineTo(-gx * 0.45, gy * 0.18)
          ..lineTo(-gx * 0.12, gy * 0.52),
        Path()
          ..moveTo(gx * 0.65, -gy * 0.48)
          ..lineTo(gx * 0.26, -gy * 0.08)
          ..lineTo(gx * 0.48, gy * 0.24)
          ..lineTo(gx * 0.18, gy * 0.62),
        Path()
          ..moveTo(-gx * 0.30, -gy * 0.74)
          ..lineTo(0, -gy * 0.36)
          ..lineTo(gx * 0.32, -gy * 0.64),
        Path()
          ..moveTo(-gx * 0.58, gy * 0.38)
          ..lineTo(0, gy * 0.14)
          ..lineTo(gx * 0.56, gy * 0.42),
      ];

      final veinGlowPaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3.8
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..color = const Color(0xFFFB923C).withValues(alpha: 0.78 * veinAlpha)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4);

      final veinCorePaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.25
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..color = const Color(0xFFFEF9C3).withValues(alpha: 0.92 * veinAlpha);

      for (final v in veins) {
        canvas.drawPath(v, veinGlowPaint);
        canvas.drawPath(v, veinCorePaint);
      }
    }

    // Translucent top-left glass dome reflection on the ruby
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(-gx * 0.22, -gy * 0.44),
        width: gx * 0.85,
        height: gy * 0.36,
      ),
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.white.withValues(alpha: 0.38 + 0.18 * glowEnergy),
            Colors.white.withValues(alpha: 0.0),
          ],
        ).createShader(gemRect),
    );

    canvas.restore(); // End gem clip

    // E. Blazing Anamorphic Light Flares + Swirling Fire Wisps + Ember Sparks
    //    (Active for ~3.6 seconds whenever count reaches target!)
    if (igniteIntensity > 0.01) {
      final double flicker =
          0.84 + 0.16 * math.sin(igniteProgress * math.pi * 18.0);
      final double fxAlpha = (igniteIntensity * flicker).clamp(0.0, 1.0);

      // 1. Horizontal blazing anamorphic flare ray across the bezel
      final double rayHalfLen = haloR * (0.86 + 0.14 * flicker);
      canvas.drawRect(
        Rect.fromCenter(
          center: Offset.zero,
          width: rayHalfLen * 2,
          height: 5.5,
        ),
        Paint()
          ..shader = LinearGradient(
            colors: [
              Colors.transparent,
              const Color(0xFFFB923C).withValues(alpha: 0.65 * fxAlpha),
              const Color(0xFFFEF9C3).withValues(alpha: 0.92 * fxAlpha),
              const Color(0xFFFB923C).withValues(alpha: 0.65 * fxAlpha),
              Colors.transparent,
            ],
          ).createShader(
            Rect.fromCenter(
              center: Offset.zero,
              width: rayHalfLen * 2,
              height: 5.5,
            ),
          )
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
      );

      // 2. Soft diagonal golden sun-ray cross
      for (final double deg in const [-32.0, 32.0]) {
        canvas.save();
        canvas.rotate(deg * math.pi / 180.0);
        canvas.drawRect(
          Rect.fromCenter(
            center: Offset.zero,
            width: rayHalfLen * 1.35,
            height: 3.0,
          ),
          Paint()
            ..shader = LinearGradient(
              colors: [
                Colors.transparent,
                const Color(0xFFFDE68A).withValues(alpha: 0.45 * fxAlpha),
                Colors.transparent,
              ],
            ).createShader(
              Rect.fromCenter(
                center: Offset.zero,
                width: rayHalfLen * 1.35,
                height: 3.0,
              ),
            )
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3),
        );
        canvas.restore();
      }

      // 3. Swirling Fiery Energy Wisps licking around the silver bezel
      for (int w = 0; w < 4; w++) {
        final double side = w.isEven ? 1.0 : -1.0;
        final double phase = igniteProgress * 4.5 + (w * 1.57);
        final double yShift = math.sin(phase) * 7.0;
        final Path wisp = Path()
          ..moveTo(side * (gx * 0.72), -gy * 0.35 + yShift)
          ..quadraticBezierTo(
            side * (halfW * 1.12),
            -gy * 0.62 + yShift * 0.5,
            side * (halfW * 0.88),
            -gy * 0.96 + yShift * 0.3,
          );
        canvas.drawPath(
          wisp,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.6
            ..strokeCap = StrokeCap.round
            ..color = const Color(0xFFFB923C).withValues(alpha: 0.72 * fxAlpha)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3),
        );
        canvas.drawPath(
          wisp,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.0
            ..strokeCap = StrokeCap.round
            ..color = const Color(0xFFFEF9C3).withValues(alpha: 0.86 * fxAlpha),
        );
      }

      // 4. Floating Golden-Orange Ember Sparks radiating outward
      const int sparkCount = 14;
      for (int s = 0; s < sparkCount; s++) {
        final double baseAngle = (s / sparkCount) * math.pi * 2;
        final double drift = (igniteProgress * 1.8 + (s * 0.19)) % 1.0;
        final double dist =
            (halfW * 0.82) + drift * (haloR * 0.42);
        final double angle =
            baseAngle + math.sin(igniteProgress * 6.0 + s) * 0.18;
        final Offset sp = Offset(
          math.cos(angle) * dist,
          math.sin(angle) * dist * 1.12 - (drift * 8.0),
        );
        final double spAlpha =
            math.sin(drift * math.pi) * fxAlpha;
        final double spR = (1.3 + (s % 3) * 0.55) * (1.0 - drift * 0.35);
        if (spAlpha > 0.05) {
          canvas.drawCircle(
            sp,
            spR * 2.2,
            Paint()
              ..color = const Color(0xFFF97316).withValues(alpha: 0.55 * spAlpha)
              ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2.5),
          );
          canvas.drawCircle(
            sp,
            spR,
            Paint()
              ..color = const Color(0xFFFEF9C3).withValues(alpha: 0.95 * spAlpha),
          );
        }
      }
    }

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _MiPrayTasbihBeadsPainter old) {
    return old.count != count ||
        old.target != target ||
        old.doneTarget != doneTarget ||
        old.isBlinking != isBlinking ||
        old.igniteProgress != igniteProgress ||
        old.igniteIntensity != igniteIntensity ||
        old.tapPulse != tapPulse ||
        old.stoneScale != stoneScale;
  }
}
