import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';

import '../../core/sholat_posture.dart';

/// 2D keyframe coordinates (normalized 0.0..1.0) for smooth anatomical pose
/// interpolation across canonical prayer movements.
@immutable
class SholatRigPose {
  final Offset ankle;
  final Offset knee;
  final Offset hip;
  final Offset shoulder;
  final Offset head;
  final Offset elbowL;
  final Offset handL;
  final Offset elbowR;
  final Offset handR;
  final double palmHighlight;
  final bool drawSalamArcs;

  const SholatRigPose({
    required this.ankle,
    required this.knee,
    required this.hip,
    required this.shoulder,
    required this.head,
    required this.elbowL,
    required this.handL,
    required this.elbowR,
    required this.handR,
    this.palmHighlight = 0.0,
    this.drawSalamArcs = false,
  });

  static SholatRigPose lerp(SholatRigPose a, SholatRigPose b, double t) {
    final double clamped = t.clamp(0.0, 1.0);
    return SholatRigPose(
      ankle: Offset.lerp(a.ankle, b.ankle, clamped)!,
      knee: Offset.lerp(a.knee, b.knee, clamped)!,
      hip: Offset.lerp(a.hip, b.hip, clamped)!,
      shoulder: Offset.lerp(a.shoulder, b.shoulder, clamped)!,
      head: Offset.lerp(a.head, b.head, clamped)!,
      elbowL: Offset.lerp(a.elbowL, b.elbowL, clamped)!,
      handL: Offset.lerp(a.handL, b.handL, clamped)!,
      elbowR: Offset.lerp(a.elbowR, b.elbowR, clamped)!,
      handR: Offset.lerp(a.handR, b.handR, clamped)!,
      palmHighlight: lerpDouble(a.palmHighlight, b.palmHighlight, clamped) ?? 0.0,
      drawSalamArcs: clamped > 0.65 ? b.drawSalamArcs : a.drawSalamArcs,
    );
  }

  static SholatRigPose forPosture(SholatPosture posture) {
    switch (posture) {
      case SholatPosture.qiyamRead:
        return const SholatRigPose(
          ankle: Offset(0.45, 0.86),
          knee: Offset(0.46, 0.67),
          hip: Offset(0.45, 0.50),
          shoulder: Offset(0.46, 0.30),
          head: Offset(0.48, 0.17),
          elbowL: Offset(0.42, 0.42),
          handL: Offset(0.55, 0.41),
          elbowR: Offset(0.43, 0.43),
          handR: Offset(0.57, 0.39),
          palmHighlight: 0.35,
        );
      case SholatPosture.takbir:
        return const SholatRigPose(
          ankle: Offset(0.45, 0.86),
          knee: Offset(0.46, 0.67),
          hip: Offset(0.45, 0.50),
          shoulder: Offset(0.46, 0.30),
          head: Offset(0.48, 0.17),
          elbowL: Offset(0.36, 0.27),
          handL: Offset(0.39, 0.16),
          elbowR: Offset(0.58, 0.27),
          handR: Offset(0.56, 0.16),
          palmHighlight: 1.0,
        );
      case SholatPosture.itidal:
        return const SholatRigPose(
          ankle: Offset(0.45, 0.86),
          knee: Offset(0.46, 0.67),
          hip: Offset(0.45, 0.50),
          shoulder: Offset(0.46, 0.30),
          head: Offset(0.48, 0.17),
          elbowL: Offset(0.41, 0.42),
          handL: Offset(0.40, 0.54),
          elbowR: Offset(0.52, 0.42),
          handR: Offset(0.53, 0.54),
        );
      case SholatPosture.qunut:
        return const SholatRigPose(
          ankle: Offset(0.44, 0.86),
          knee: Offset(0.45, 0.67),
          hip: Offset(0.44, 0.50),
          shoulder: Offset(0.45, 0.30),
          head: Offset(0.47, 0.17),
          elbowL: Offset(0.48, 0.41),
          handL: Offset(0.62, 0.34),
          elbowR: Offset(0.52, 0.43),
          handR: Offset(0.66, 0.36),
          palmHighlight: 1.0,
        );
      case SholatPosture.ruku:
        return const SholatRigPose(
          ankle: Offset(0.31, 0.86),
          knee: Offset(0.33, 0.66),
          hip: Offset(0.32, 0.46),
          shoulder: Offset(0.65, 0.46),
          head: Offset(0.78, 0.47),
          elbowL: Offset(0.50, 0.56),
          handL: Offset(0.35, 0.65),
          elbowR: Offset(0.54, 0.58),
          handR: Offset(0.38, 0.66),
          palmHighlight: 0.4,
        );
      case SholatPosture.sujud1:
      case SholatPosture.sujud2:
      case SholatPosture.sujudTilawah:
        return SholatRigPose(
          ankle: const Offset(0.17, 0.85),
          knee: const Offset(0.33, 0.86),
          hip: const Offset(0.36, 0.50),
          shoulder: const Offset(0.62, 0.69),
          head: const Offset(0.77, 0.81),
          elbowL: const Offset(0.63, 0.77),
          handL: const Offset(0.69, 0.86),
          elbowR: const Offset(0.66, 0.78),
          handR: const Offset(0.71, 0.86),
          palmHighlight: posture == SholatPosture.sujudTilawah ? 1.0 : 0.45,
        );
      case SholatPosture.dudukAntaraDuaSujud:
        return const SholatRigPose(
          ankle: Offset(0.28, 0.86),
          knee: Offset(0.61, 0.85),
          hip: Offset(0.34, 0.80),
          shoulder: Offset(0.38, 0.44),
          head: Offset(0.40, 0.29),
          elbowL: Offset(0.44, 0.58),
          handL: Offset(0.55, 0.77),
          elbowR: Offset(0.47, 0.60),
          handR: Offset(0.59, 0.79),
        );
      case SholatPosture.tasyahudAwal:
      case SholatPosture.tasyahudAkhir:
        return const SholatRigPose(
          ankle: Offset(0.26, 0.86),
          knee: Offset(0.62, 0.85),
          hip: Offset(0.34, 0.80),
          shoulder: Offset(0.38, 0.44),
          head: Offset(0.40, 0.29),
          elbowL: Offset(0.44, 0.58),
          handL: Offset(0.55, 0.77),
          elbowR: Offset(0.50, 0.61),
          handR: Offset(0.69, 0.57),
          palmHighlight: 1.0,
        );
      case SholatPosture.salam:
        return const SholatRigPose(
          ankle: Offset(0.28, 0.86),
          knee: Offset(0.61, 0.85),
          hip: Offset(0.34, 0.80),
          shoulder: Offset(0.38, 0.44),
          head: Offset(0.40, 0.29),
          elbowL: Offset(0.44, 0.58),
          handL: Offset(0.55, 0.77),
          elbowR: Offset(0.47, 0.60),
          handR: Offset(0.59, 0.79),
          drawSalamArcs: true,
        );
      case SholatPosture.dzikir:
        return const SholatRigPose(
          ankle: Offset(0.28, 0.86),
          knee: Offset(0.61, 0.85),
          hip: Offset(0.34, 0.80),
          shoulder: Offset(0.38, 0.44),
          head: Offset(0.40, 0.29),
          elbowL: Offset(0.47, 0.56),
          handL: Offset(0.62, 0.46),
          elbowR: Offset(0.50, 0.57),
          handR: Offset(0.65, 0.47),
          palmHighlight: 1.0,
        );
    }
  }
}

/// Continuously animated figure demonstrating each prayer movement with
/// smooth skeletal pose transitions and subtle breathing pulse.
class AnimatedSholatRig extends StatefulWidget {
  final SholatPosture posture;
  final double size;
  final Color accentColor;
  final Color figureColor;
  final bool isPlaying;

  const AnimatedSholatRig({
    super.key,
    required this.posture,
    this.size = 180,
    this.accentColor = const Color(0xFF10B981),
    this.figureColor = Colors.white,
    this.isPlaying = true,
  });

  @override
  State<AnimatedSholatRig> createState() => _AnimatedSholatRigState();
}

class _AnimatedSholatRigState extends State<AnimatedSholatRig>
    with TickerProviderStateMixin {
  late AnimationController _poseCtrl;
  late AnimationController _breathCtrl;
  late SholatRigPose _fromPose;
  late SholatRigPose _toPose;

  @override
  void initState() {
    super.initState();
    _fromPose = SholatRigPose.forPosture(widget.posture);
    _toPose = _fromPose;

    _poseCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 780),
      value: 1.0,
    );
    _breathCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2800),
    );
    if (widget.isPlaying) {
      _breathCtrl.repeat(reverse: true);
    }
  }

  @override
  void didUpdateWidget(AnimatedSholatRig oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.posture != widget.posture) {
      final t = Curves.easeInOutCubic.transform(_poseCtrl.value);
      _fromPose = SholatRigPose.lerp(_fromPose, _toPose, t);
      _toPose = SholatRigPose.forPosture(widget.posture);
      _poseCtrl.forward(from: 0.0);
    }
    if (widget.isPlaying && !_breathCtrl.isAnimating) {
      _breathCtrl.repeat(reverse: true);
    } else if (!widget.isPlaying && _breathCtrl.isAnimating) {
      _breathCtrl.stop();
    }
  }

  @override
  void dispose() {
    _poseCtrl.dispose();
    _breathCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: widget.size,
      height: widget.size,
      child: AnimatedBuilder(
        animation: Listenable.merge([_poseCtrl, _breathCtrl]),
        builder: (context, _) {
          final double poseT = Curves.easeInOutCubic.transform(_poseCtrl.value);
          final SholatRigPose current =
              SholatRigPose.lerp(_fromPose, _toPose, poseT);
          return CustomPaint(
            painter: _AnimatedSholatRigPainter(
              pose: current,
              breathPhase: _breathCtrl.value,
              accentColor: widget.accentColor,
              figureColor: widget.figureColor,
            ),
          );
        },
      ),
    );
  }
}

class _AnimatedSholatRigPainter extends CustomPainter {
  final SholatRigPose pose;
  final double breathPhase;
  final Color accentColor;
  final Color figureColor;

  const _AnimatedSholatRigPainter({
    required this.pose,
    required this.breathPhase,
    required this.accentColor,
    required this.figureColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final double w = size.width;
    final double h = size.height;
    final double breathe = (breathPhase - 0.5) * h * 0.011;

    Offset p(Offset norm, {bool applyBreath = false}) => Offset(
          norm.dx * w,
          norm.dy * h + (applyBreath ? breathe : 0.0),
        );

    final Offset ankle = p(pose.ankle);
    final Offset knee = p(pose.knee);
    final Offset hip = p(pose.hip);
    final Offset shoulder = p(pose.shoulder, applyBreath: true);
    final Offset head = p(pose.head, applyBreath: true);
    final Offset elbowL = p(pose.elbowL, applyBreath: true);
    final Offset handL = p(pose.handL, applyBreath: true);
    final Offset elbowR = p(pose.elbowR, applyBreath: true);
    final Offset handR = p(pose.handR, applyBreath: true);

    // Subtle Sajadah Mat + Qibla glow
    final double groundY = h * 0.87;
    final Path mat = Path()
      ..moveTo(w * 0.10, groundY)
      ..lineTo(w * 0.90, groundY)
      ..lineTo(w * 0.96, groundY + h * 0.08)
      ..lineTo(w * 0.04, groundY + h * 0.08)
      ..close();
    canvas.drawPath(
      mat,
      Paint()..color = accentColor.withValues(alpha: 0.18),
    );
    canvas.drawLine(
      Offset(w * 0.10, groundY + 1),
      Offset(w * 0.90, groundY + 1),
      Paint()
        ..color = accentColor.withValues(alpha: 0.72)
        ..strokeWidth = math.max(1.6, w * 0.018)
        ..strokeCap = StrokeCap.round,
    );

    final double limbWidth = math.max(2.6, w * 0.056);
    final Paint limbPaint = Paint()
      ..color = figureColor.withValues(alpha: 0.92)
      ..strokeWidth = limbWidth
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final Paint torsoPaint = Paint()
      ..color = figureColor
      ..strokeWidth = w * 0.115
      ..strokeCap = StrokeCap.round;

    // Back arm (subtle depth)
    final Paint backArmPaint = Paint()
      ..color = figureColor.withValues(alpha: 0.58)
      ..strokeWidth = limbWidth * 0.92
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(shoulder, elbowL, backArmPaint);
    canvas.drawLine(elbowL, handL, backArmPaint);

    // Legs (Ankle -> Knee -> Hip)
    canvas.drawLine(ankle, knee, limbPaint);
    canvas.drawLine(knee, hip, limbPaint);

    // Torso (Hip -> Shoulder)
    canvas.drawLine(hip, shoulder, torsoPaint);

    // Head + Kopiah cap accent
    final double headR = w * 0.078;
    canvas.drawCircle(
      head,
      headR,
      Paint()..color = figureColor,
    );
    canvas.drawArc(
      Rect.fromCircle(
        center: Offset(head.dx, head.dy - headR * 0.14),
        radius: headR,
      ),
      math.pi,
      math.pi,
      false,
      Paint()..color = accentColor,
    );

    // Front arm + animated accent hand (e.g., Takbir / Qunut / Tasyahud pointing)
    canvas.drawLine(shoulder, elbowR, limbPaint);
    canvas.drawLine(elbowR, handR, limbPaint);

    if (pose.palmHighlight > 0.05) {
      final Color handDotColor = Color.lerp(
        accentColor,
        const Color(0xFFD4AF37),
        pose.palmHighlight,
      )!;
      canvas.drawCircle(
        handR,
        limbWidth * (0.45 + 0.3 * pose.palmHighlight),
        Paint()..color = handDotColor,
      );
    }

    // Animated Salam directional arcs turning head right & left
    if (pose.drawSalamArcs) {
      final Paint salamPaint = Paint()
        ..color = const Color(0xFFD4AF37)
        ..strokeWidth = math.max(1.8, w * 0.022)
        ..strokeCap = StrokeCap.round
        ..style = PaintingStyle.stroke;
      final double sway = math.sin(breathPhase * math.pi * 2) * w * 0.025;
      canvas.drawArc(
        Rect.fromCenter(
          center: Offset(head.dx + sway, head.dy),
          width: headR * 3.8,
          height: headR * 1.4,
        ),
        -0.35,
        0.95,
        false,
        salamPaint,
      );
      canvas.drawArc(
        Rect.fromCenter(
          center: Offset(head.dx + sway, head.dy),
          width: headR * 3.8,
          height: headR * 1.4,
        ),
        math.pi - 0.60,
        0.95,
        false,
        salamPaint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _AnimatedSholatRigPainter oldDelegate) {
    return oldDelegate.pose != pose ||
        oldDelegate.breathPhase != breathPhase ||
        oldDelegate.accentColor != accentColor ||
        oldDelegate.figureColor != figureColor;
  }
}
