import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/app_flavor.dart';
import '../../core/app_state.dart';

/// Design System **"Toybox Glossy"** for **Mi-Tahfiz Kids Mode**.
///
/// Features pastel sky-blue clouds, tactile 3D candy buttons with bottom depth
/// lips & top specular shine, reactive animated vector mascots (`QoriBot` &
/// `Hufi`), puzzle-ticket Arabic word slots, rainbow Ayah Spin Wheel, and
/// unified XP / Hearts / Level rewards.
class KidsToyboxTheme {
  KidsToyboxTheme._();

  static const Color skyTop = Color(0xFFD9F1FF);
  static const Color skyMid = Color(0xFFEEF9FF);
  static const Color skyBottom = Color(0xFFE5F8F2);

  static const Color inkDark = Color(0xFF1E293B);
  static const Color inkMuted = Color(0xFF475569);
  static const Color parchment = Color(0xFFFFFBF0);
  static const Color parchmentBorder = Color(0xFFE5C88B);

  // Candy 3D button palettes (top, bottom, lip)
  static const (Color, Color, Color) green = (
    Color(0xFF4ADE80),
    Color(0xFF16A34A),
    Color(0xFF15803D),
  );
  static const (Color, Color, Color) teal = (
    Color(0xFF2DD4BF),
    Color(0xFF0D9488),
    Color(0xFF0F766E),
  );
  static const (Color, Color, Color) blue = (
    Color(0xFF60A5FA),
    Color(0xFF2563EB),
    Color(0xFF1D4ED8),
  );
  static const (Color, Color, Color) sky = (
    Color(0xFF38BDF8),
    Color(0xFF0284C7),
    Color(0xFF0369A1),
  );
  static const (Color, Color, Color) orange = (
    Color(0xFFFB923C),
    Color(0xFFEA580C),
    Color(0xFFC2410C),
  );
  static const (Color, Color, Color) gold = (
    Color(0xFFFDE047),
    Color(0xFFF59E0B),
    Color(0xFFD97706),
  );
  static const (Color, Color, Color) pink = (
    Color(0xFFF472B6),
    Color(0xFFDB2777),
    Color(0xFFBE185D),
  );
  static const (Color, Color, Color) purple = (
    Color(0xFFC084FC),
    Color(0xFF9333EA),
    Color(0xFF7E22CE),
  );
  static const (Color, Color, Color) white = (
    Color(0xFFFFFFFF),
    Color(0xFFF1F5F9),
    Color(0xFFCBD5E1),
  );

  // Rotating pastel puzzle-ticket colors (fill, border, dot)
  static const List<(Color, Color, Color)> puzzleColors = [
    (Color(0xFFDBEAFE), Color(0xFF60A5FA), Color(0xFF3B82F6)), // Sky Blue
    (Color(0xFFFEF3C7), Color(0xFFFBBF24), Color(0xFFD97706)), // Sunny Yellow
    (Color(0xFFD1FAE5), Color(0xFF34D399), Color(0xFF059669)), // Mint Green
    (Color(0xFFFCE7F3), Color(0xFFF472B6), Color(0xFFDB2777)), // Candy Pink
  ];

  // Rainbow wheel slice colors
  static const List<Color> wheelColors = [
    Color(0xFFFB923C),
    Color(0xFF2DD4BF),
    Color(0xFFFACC15),
    Color(0xFF60A5FA),
    Color(0xFF4ADE80),
    Color(0xFFF472B6),
    Color(0xFFA78BFA),
    Color(0xFF38BDF8),
  ];
}

/// Animated Toybox Glossy sky backdrop with floating clouds, twinkling stars & notes.
class KidsToyboxBackdrop extends StatefulWidget {
  final Widget child;
  final bool animate;

  const KidsToyboxBackdrop({
    super.key,
    required this.child,
    this.animate = true,
  });

  @override
  State<KidsToyboxBackdrop> createState() => _KidsToyboxBackdropState();
}

class _KidsToyboxBackdropState extends State<KidsToyboxBackdrop>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 12),
    );
    if (widget.animate) {
      _ctrl.repeat();
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          colors: [
            KidsToyboxTheme.skyTop,
            KidsToyboxTheme.skyMid,
            KidsToyboxTheme.skyBottom,
          ],
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
        ),
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          RepaintBoundary(
            child: IgnorePointer(
              child: AnimatedBuilder(
                animation: _ctrl,
                builder: (_, __) => CustomPaint(
                  painter: _KidsSkyPainter(phase: _ctrl.value),
                ),
              ),
            ),
          ),
          widget.child,
        ],
      ),
    );
  }
}

class _KidsSkyPainter extends CustomPainter {
  final double phase;

  const _KidsSkyPainter({required this.phase});

  @override
  void paint(Canvas canvas, Size size) {
    final double t = phase * math.pi * 2;
    final cloudPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.65)
      ..style = PaintingStyle.fill;

    void drawCloud(double cx, double cy, double scale) {
      final dx = math.sin(t + cy * 0.01) * 8.0;
      final c = Offset(cx + dx, cy);
      canvas.drawCircle(c, 22 * scale, cloudPaint);
      canvas.drawCircle(c + Offset(-18 * scale, 5 * scale), 15 * scale, cloudPaint);
      canvas.drawCircle(c + Offset(18 * scale, 4 * scale), 16 * scale, cloudPaint);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(
            center: c + Offset(0, 10 * scale),
            width: 52 * scale,
            height: 18 * scale,
          ),
          Radius.circular(10 * scale),
        ),
        cloudPaint,
      );
    }

    drawCloud(size.width * 0.14, 58, 0.95);
    drawCloud(size.width * 0.86, 84, 1.05);
    drawCloud(size.width * 0.12, size.height * 0.68, 0.85);
    drawCloud(size.width * 0.90, size.height * 0.80, 0.92);

    // Subtle twinkling pastel stars & confetti dots
    final List<(double x, double y, Color col, double r)> sparkles = [
      (0.08, 0.16, const Color(0xFFFBBF24), 5.0),
      (0.92, 0.22, const Color(0xFFF472B6), 4.5),
      (0.24, 0.11, const Color(0xFF38BDF8), 4.0),
      (0.78, 0.13, const Color(0xFF34D399), 4.5),
      (0.07, 0.45, const Color(0xFFA78BFA), 4.5),
      (0.94, 0.54, const Color(0xFFFBBF24), 5.0),
      (0.18, 0.88, const Color(0xFF34D399), 4.5),
      (0.84, 0.91, const Color(0xFFF472B6), 4.5),
    ];

    for (int i = 0; i < sparkles.length; i++) {
      final s = sparkles[i];
      final pulse = 0.65 + 0.35 * math.sin(t * 2 + i * 1.1);
      final center = Offset(size.width * s.$1, size.height * s.$2);
      final p = Paint()
        ..color = s.$3.withValues(alpha: 0.42 * pulse)
        ..style = PaintingStyle.fill;
      _drawFourPointStar(canvas, center, s.$4 * (0.85 + 0.3 * pulse), p);
    }
  }

  void _drawFourPointStar(Canvas canvas, Offset c, double r, Paint paint) {
    final path = Path()
      ..moveTo(c.dx, c.dy - r)
      ..quadraticBezierTo(c.dx, c.dy, c.dx + r, c.dy)
      ..quadraticBezierTo(c.dx, c.dy, c.dx, c.dy + r)
      ..quadraticBezierTo(c.dx, c.dy, c.dx - r, c.dy)
      ..quadraticBezierTo(c.dx, c.dy, c.dx, c.dy - r)
      ..close();
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant _KidsSkyPainter oldDelegate) =>
      oldDelegate.phase != phase;
}

/// Squishy 3D glossy candy button with depth lip, top specular shine & sparkle.
class Kids3DButton extends StatefulWidget {
  final Widget child;
  final (Color top, Color bottom, Color lip) palette;
  final VoidCallback? onTap;
  final double borderRadius;
  final EdgeInsetsGeometry padding;
  final double depth;
  final bool showSparkle;
  final Color? borderColor;

  const Kids3DButton({
    super.key,
    required this.child,
    this.palette = KidsToyboxTheme.green,
    this.onTap,
    this.borderRadius = 16,
    this.padding = const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
    this.depth = 3.5,
    this.showSparkle = false,
    this.borderColor,
  });

  @override
  State<Kids3DButton> createState() => _Kids3DButtonState();
}

class _Kids3DButtonState extends State<Kids3DButton> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final bool enabled = widget.onTap != null;
    final double offsetY = _pressed && enabled ? widget.depth * 0.72 : 0.0;
    final double visibleLip =
        _pressed && enabled ? widget.depth * 0.28 : widget.depth;

    return GestureDetector(
      onTapDown: enabled ? (_) => setState(() => _pressed = true) : null,
      onTapUp: enabled
          ? (_) {
              setState(() => _pressed = false);
              HapticFeedback.lightImpact();
              widget.onTap?.call();
            }
          : null,
      onTapCancel: enabled ? () => setState(() => _pressed = false) : null,
      child: Opacity(
        opacity: enabled ? 1.0 : 0.55,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 90),
              transform: Matrix4.translationValues(0, offsetY, 0),
              margin: EdgeInsets.only(bottom: widget.depth - offsetY),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [widget.palette.$1, widget.palette.$2],
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                ),
                borderRadius: BorderRadius.circular(widget.borderRadius),
                border: Border.all(
                  color: widget.borderColor ??
                      Colors.white.withValues(alpha: 0.45),
                  width: 1.2,
                ),
                boxShadow: [
                  BoxShadow(
                    color: widget.palette.$3,
                    offset: Offset(0, visibleLip),
                    blurRadius: 0,
                  ),
                  BoxShadow(
                    color: widget.palette.$3.withValues(alpha: 0.25),
                    offset: Offset(0, visibleLip + 3),
                    blurRadius: 8,
                  ),
                ],
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(widget.borderRadius - 1),
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    // Glossy top specular shine strip
                    Positioned(
                      top: 2,
                      left: 10,
                      right: 10,
                      child: Container(
                        height: 6,
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.30),
                          borderRadius: BorderRadius.circular(999),
                        ),
                      ),
                    ),
                    Padding(
                      padding: widget.padding,
                      child: widget.child,
                    ),
                  ],
                ),
              ),
            ),
            if (widget.showSparkle)
              const Positioned(
                top: -5,
                right: -4,
                child: IgnorePointer(
                  child: Icon(
                    Icons.auto_awesome_rounded,
                    size: 16,
                    color: Color(0xFFF59E0B),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Circular 3D candy icon button (Back, Play, Home, Audio).
class Kids3DCircleButton extends StatelessWidget {
  final IconData icon;
  final (Color, Color, Color) palette;
  final Color iconColor;
  final double size;
  final double iconSize;
  final VoidCallback? onTap;
  final String? tooltip;

  const Kids3DCircleButton({
    super.key,
    required this.icon,
    this.palette = KidsToyboxTheme.sky,
    this.iconColor = Colors.white,
    this.size = 40,
    this.iconSize = 20,
    this.onTap,
    this.tooltip,
  });

  @override
  Widget build(BuildContext context) {
    final btn = Kids3DButton(
      palette: palette,
      borderRadius: 999,
      depth: 3.0,
      padding: EdgeInsets.zero,
      onTap: onTap,
      child: SizedBox(
        width: size,
        height: size,
        child: Icon(icon, color: iconColor, size: iconSize),
      ),
    );
    if (tooltip == null) return btn;
    return Tooltip(message: tooltip!, child: btn);
  }
}

enum KidsMascotType {
  qoriBot,
  hufiMegaphone,
  hufiThinking,
  hufiExplorer,
}

enum KidsMascotMood {
  idle,
  listening,
  happy,
  oops,
}

/// Cute pure-Flutter animated vector mascots (`QoriBot` AI robot & `Hufi` bird).
class KidsMascot extends StatefulWidget {
  final KidsMascotType type;
  final KidsMascotMood mood;
  final double size;

  const KidsMascot({
    super.key,
    this.type = KidsMascotType.qoriBot,
    this.mood = KidsMascotMood.idle,
    this.size = 64,
  });

  @override
  State<KidsMascot> createState() => _KidsMascotState();
}

class _KidsMascotState extends State<KidsMascot>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2200),
    )..repeat();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: widget.size,
      height: widget.size,
      child: RepaintBoundary(
        child: AnimatedBuilder(
          animation: _ctrl,
          builder: (_, __) {
            final t = _ctrl.value * math.pi * 2;
            final double bobY = switch (widget.mood) {
              KidsMascotMood.happy => -math.sin(t * 2).abs() * 6.0,
              KidsMascotMood.listening => math.sin(t * 2) * 3.0,
              KidsMascotMood.oops => 0.0,
              KidsMascotMood.idle => math.sin(t) * 2.5,
            };
            final double wiggleX = widget.mood == KidsMascotMood.oops
                ? math.sin(t * 4) * 3.0
                : 0.0;
            final bool blink = _ctrl.value > 0.92 && _ctrl.value < 0.96;

            return Transform.translate(
              offset: Offset(wiggleX, bobY),
              child: CustomPaint(
                painter: _KidsMascotPainter(
                  type: widget.type,
                  mood: widget.mood,
                  phase: _ctrl.value,
                  blink: blink,
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _KidsMascotPainter extends CustomPainter {
  final KidsMascotType type;
  final KidsMascotMood mood;
  final double phase;
  final bool blink;

  const _KidsMascotPainter({
    required this.type,
    required this.mood,
    required this.phase,
    required this.blink,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final double w = size.width;
    final double h = size.height;
    final Offset c = Offset(w * 0.5, h * 0.52);

    // Pulsing sound aura when listening
    if (mood == KidsMascotMood.listening) {
      final r = w * (0.42 + 0.12 * math.sin(phase * math.pi * 4));
      canvas.drawCircle(
        c,
        r,
        Paint()..color = const Color(0xFF38BDF8).withValues(alpha: 0.22),
      );
    }

    if (type == KidsMascotType.qoriBot) {
      _paintQoriBot(canvas, size);
    } else {
      _paintHufiBird(canvas, size);
    }

    // Happy golden sparkles around mascot
    if (mood == KidsMascotMood.happy) {
      final sp = Paint()..color = const Color(0xFFF59E0B);
      canvas.drawCircle(Offset(w * 0.14, h * 0.18), 3.2, sp);
      canvas.drawCircle(Offset(w * 0.88, h * 0.22), 2.8, sp);
    }
  }

  void _paintQoriBot(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final outline = Paint()
      ..color = const Color(0xFF1E3A5F)
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(1.5, w * 0.032);

    // Headphones band
    canvas.drawArc(
      Rect.fromCenter(
        center: Offset(w * 0.5, h * 0.44),
        width: w * 0.72,
        height: h * 0.58,
      ),
      math.pi * 1.05,
      math.pi * 0.90,
      false,
      Paint()
        ..color = const Color(0xFF0284C7)
        ..style = PaintingStyle.stroke
        ..strokeWidth = w * 0.07
        ..strokeCap = StrokeCap.round,
    );

    // Ear cups
    final earPaint = Paint()..color = const Color(0xFF38BDF8);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: Offset(w * 0.15, h * 0.46),
          width: w * 0.14,
          height: h * 0.24,
        ),
        Radius.circular(w * 0.06),
      ),
      earPaint,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: Offset(w * 0.85, h * 0.46),
          width: w * 0.14,
          height: h * 0.24,
        ),
        Radius.circular(w * 0.06),
      ),
      earPaint,
    );

    // Body
    final bodyRect = RRect.fromRectAndRadius(
      Rect.fromCenter(
        center: Offset(w * 0.5, h * 0.78),
        width: w * 0.46,
        height: h * 0.30,
      ),
      Radius.circular(w * 0.14),
    );
    canvas.drawRRect(bodyRect, Paint()..color = const Color(0xFFE0F2FE));
    canvas.drawRRect(bodyRect, outline);

    // Head shell
    final headRect = RRect.fromRectAndRadius(
      Rect.fromCenter(
        center: Offset(w * 0.5, h * 0.45),
        width: w * 0.62,
        height: h * 0.44,
      ),
      Radius.circular(w * 0.18),
    );
    canvas.drawRRect(headRect, Paint()..color = Colors.white);
    canvas.drawRRect(headRect, outline);

    // Dark screen visor
    final visorRect = RRect.fromRectAndRadius(
      Rect.fromCenter(
        center: Offset(w * 0.5, h * 0.46),
        width: w * 0.48,
        height: h * 0.28,
      ),
      Radius.circular(w * 0.11),
    );
    canvas.drawRRect(visorRect, Paint()..color = const Color(0xFF0F2942));

    // Glowing cyan eyes
    final eyeCol = mood == KidsMascotMood.oops
        ? const Color(0xFFFBBF24)
        : const Color(0xFF38BDF8);
    final eyePaint = Paint()
      ..color = eyeCol
      ..style = PaintingStyle.fill;
    if (blink) {
      final lineP = Paint()
        ..color = eyeCol
        ..strokeWidth = 2.0
        ..strokeCap = StrokeCap.round;
      canvas.drawLine(
          Offset(w * 0.34, h * 0.45), Offset(w * 0.42, h * 0.45), lineP);
      canvas.drawLine(
          Offset(w * 0.58, h * 0.45), Offset(w * 0.66, h * 0.45), lineP);
    } else {
      canvas.drawCircle(Offset(w * 0.38, h * 0.44), w * 0.052, eyePaint);
      canvas.drawCircle(Offset(w * 0.62, h * 0.44), w * 0.052, eyePaint);
    }

    // Smile on visor
    final smilePaint = Paint()
      ..color = eyeCol
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0
      ..strokeCap = StrokeCap.round;
    final smilePath = Path();
    if (mood == KidsMascotMood.oops) {
      smilePath
        ..moveTo(w * 0.44, h * 0.54)
        ..quadraticBezierTo(w * 0.50, h * 0.50, w * 0.56, h * 0.54);
    } else {
      smilePath
        ..moveTo(w * 0.43, h * 0.51)
        ..quadraticBezierTo(w * 0.50, h * 0.57, w * 0.57, h * 0.51);
    }
    canvas.drawPath(smilePath, smilePaint);
  }

  void _paintHufiBird(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final outline = Paint()
      ..color = const Color(0xFF1E3A5F)
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(1.4, w * 0.03);

    // Round sky-blue body
    final bodyOval = Rect.fromCenter(
      center: Offset(w * 0.50, h * 0.58),
      width: w * 0.62,
      height: h * 0.60,
    );
    canvas.drawOval(bodyOval, Paint()..color = const Color(0xFF60A5FA));
    canvas.drawOval(bodyOval, outline);

    // Creamy white belly
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(w * 0.50, h * 0.67),
        width: w * 0.42,
        height: h * 0.36,
      ),
      Paint()..color = Colors.white,
    );

    // Cute side wings
    final wingPaint = Paint()..color = const Color(0xFF3B82F6);
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(w * 0.19, h * 0.58),
        width: w * 0.16,
        height: h * 0.24,
      ),
      wingPaint,
    );
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(w * 0.81, h * 0.58),
        width: w * 0.16,
        height: h * 0.24,
      ),
      wingPaint,
    );

    // Expressive eyes
    if (blink) {
      final lp = Paint()
        ..color = const Color(0xFF0F172A)
        ..strokeWidth = 2.0
        ..strokeCap = StrokeCap.round;
      canvas.drawLine(
          Offset(w * 0.34, h * 0.48), Offset(w * 0.42, h * 0.48), lp);
      canvas.drawLine(
          Offset(w * 0.58, h * 0.48), Offset(w * 0.66, h * 0.48), lp);
    } else {
      canvas.drawCircle(
          Offset(w * 0.38, h * 0.48), w * 0.06, Paint()..color = Colors.white);
      canvas.drawCircle(
          Offset(w * 0.62, h * 0.48), w * 0.06, Paint()..color = Colors.white);
      canvas.drawCircle(Offset(w * 0.39, h * 0.48), w * 0.036,
          Paint()..color = const Color(0xFF0F172A));
      canvas.drawCircle(Offset(w * 0.61, h * 0.48), w * 0.036,
          Paint()..color = const Color(0xFF0F172A));
    }

    // Little golden beak
    final beak = Path()
      ..moveTo(w * 0.45, h * 0.55)
      ..lineTo(w * 0.55, h * 0.55)
      ..lineTo(w * 0.50, h * 0.62)
      ..close();
    canvas.drawPath(beak, Paint()..color = const Color(0xFFF59E0B));

    // Role-specific accessories
    if (type == KidsMascotType.hufiExplorer) {
      // Safari/Explorer hat + gold medal
      canvas.drawOval(
        Rect.fromCenter(
          center: Offset(w * 0.50, h * 0.28),
          width: w * 0.72,
          height: h * 0.15,
        ),
        Paint()..color = const Color(0xFFD9B382),
      );
      canvas.drawArc(
        Rect.fromCenter(
          center: Offset(w * 0.50, h * 0.28),
          width: w * 0.48,
          height: h * 0.32,
        ),
        math.pi,
        math.pi,
        true,
        Paint()..color = const Color(0xFFE5C89B),
      );
      // Gold medal on belly
      canvas.drawCircle(
        Offset(w * 0.50, h * 0.74),
        w * 0.075,
        Paint()..color = const Color(0xFFF59E0B),
      );
    } else if (type == KidsMascotType.hufiMegaphone) {
      // Cute megaphone on left
      final mega = Path()
        ..moveTo(w * 0.05, h * 0.40)
        ..lineTo(w * 0.22, h * 0.48)
        ..lineTo(w * 0.20, h * 0.57)
        ..lineTo(w * 0.03, h * 0.58)
        ..close();
      canvas.drawPath(mega, Paint()..color = const Color(0xFF38BDF8));
      canvas.drawPath(mega, outline);
    } else if (type == KidsMascotType.hufiThinking) {
      // Little golden '?' thought badge
      canvas.drawCircle(
        Offset(w * 0.84, h * 0.24),
        w * 0.13,
        Paint()..color = const Color(0xFFFDE047),
      );
      final tp = TextPainter(
        text: TextSpan(
          text: '?',
          style: TextStyle(
            color: const Color(0xFF92400E),
            fontSize: w * 0.16,
            fontWeight: FontWeight.w900,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(
        canvas,
        Offset(w * 0.84 - tp.width / 2, h * 0.24 - tp.height / 2),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _KidsMascotPainter oldDelegate) =>
      oldDelegate.type != type ||
      oldDelegate.mood != mood ||
      oldDelegate.phase != phase ||
      oldDelegate.blink != blink;
}

/// Unified Kids Gamification Top Stats Strip (`⭐ XP`, `❤️ 3/3`, `🏆 Level X`).
class KidsTopStatsRow extends StatelessWidget {
  final bool isId;
  final VoidCallback? onTapModeSwitcher;

  const KidsTopStatsRow({
    super.key,
    required this.isId,
    this.onTapModeSwitcher,
  });

  @override
  Widget build(BuildContext context) {
    final app = AppState.instance;
    return ValueListenableBuilder<int>(
      valueListenable: app.kidsStatsVersionNotifier,
      builder: (_, __, ___) {
        return Wrap(
          spacing: 6,
          runSpacing: 6,
          alignment: WrapAlignment.center,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            _statPill(
              icon: Icons.star_rounded,
              iconColor: const Color(0xFFF59E0B),
              text: '${app.kidsXp} XP',
              onTap: () => _openStatsSheet(context),
            ),
            _statPill(
              icon: Icons.favorite_rounded,
              iconColor: const Color(0xFFEF4444),
              text: '${app.kidsHearts}/3',
              onTap: () => _openStatsSheet(context),
            ),
            _statPill(
              icon: Icons.emoji_events_rounded,
              iconColor: const Color(0xFFD97706),
              text: 'Level ${app.kidsLevel}',
              onTap: () => _openStatsSheet(context),
            ),
          ],
        );
      },
    );
  }

  Widget _statPill({
    required IconData icon,
    required Color iconColor,
    required String text,
    VoidCallback? onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.96),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: const Color(0xFFDBEAFE), width: 1.2),
          boxShadow: [
            BoxShadow(
              color: const Color(0xFF0284C7).withValues(alpha: 0.10),
              blurRadius: 8,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 16, color: iconColor),
            const SizedBox(width: 4),
            Text(
              text,
              style: const TextStyle(
                color: KidsToyboxTheme.inkDark,
                fontSize: 12,
                fontWeight: FontWeight.w900,
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _openStatsSheet(BuildContext context) {
    if (onTapModeSwitcher != null) {
      onTapModeSwitcher!();
      return;
    }
    unawaited(KidsModeSwitchSheet.show(context));
  }
}

/// Glossy rainbow/emerald progress bar with a golden star riding at the tip.
class KidsStarProgressBar extends StatelessWidget {
  final double progress; // 0.0 .. 1.0
  final List<Color> colors;
  final double height;

  const KidsStarProgressBar({
    super.key,
    required this.progress,
    this.colors = const [Color(0xFF22C55E), Color(0xFF84CC16), Color(0xFFFACC15)],
    this.height = 10,
  });

  @override
  Widget build(BuildContext context) {
    final double clamped = progress.clamp(0.0, 1.0);
    return LayoutBuilder(
      builder: (_, constraints) {
        final double maxW = math.max(40.0, constraints.maxWidth);
        final double starLeft = (clamped * (maxW - 22)).clamp(0.0, maxW - 22);
        return SizedBox(
          height: math.max(24, height + 12),
          child: Stack(
            alignment: Alignment.centerLeft,
            children: [
              Container(
                height: height,
                decoration: BoxDecoration(
                  color: const Color(0xFFE2E8F0),
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.9),
                    width: 1,
                  ),
                ),
              ),
              AnimatedContainer(
                duration: const Duration(milliseconds: 300),
                curve: Curves.easeOutCubic,
                width: math.max(12, maxW * clamped),
                height: height,
                decoration: BoxDecoration(
                  gradient: LinearGradient(colors: colors),
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
              AnimatedPositioned(
                duration: const Duration(milliseconds: 300),
                curve: Curves.easeOutBack,
                left: starLeft,
                child: const Icon(
                  Icons.star_rounded,
                  size: 22,
                  color: Color(0xFFF59E0B),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Warm cream or pastel card with crisp dashed inner border (Mockups 2, 3, 4, 5).
class KidsDashedCard extends StatelessWidget {
  final Widget child;
  final Color backgroundColor;
  final Color borderColor;
  final Color outerBorderColor;
  final double borderRadius;
  final EdgeInsetsGeometry padding;

  const KidsDashedCard({
    super.key,
    required this.child,
    this.backgroundColor = KidsToyboxTheme.parchment,
    this.borderColor = KidsToyboxTheme.parchmentBorder,
    this.outerBorderColor = const Color(0xFFEBD7B0),
    this.borderRadius = 22,
    this.padding = const EdgeInsets.all(14),
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(borderRadius),
        border: Border.all(color: outerBorderColor, width: 1.6),
        boxShadow: [
          BoxShadow(
            color: borderColor.withValues(alpha: 0.22),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: CustomPaint(
        painter: _DashedInnerBorderPainter(
          color: borderColor,
          radius: math.max(4, borderRadius - 5),
        ),
        child: Padding(
          padding: padding,
          child: child,
        ),
      ),
    );
  }
}

class _DashedInnerBorderPainter extends CustomPainter {
  final Color color;
  final double radius;

  const _DashedInnerBorderPainter({required this.color, required this.radius});

  @override
  void paint(Canvas canvas, Size size) {
    const double inset = 5.0;
    if (size.width <= inset * 2 || size.height <= inset * 2) return;
    final rrect = RRect.fromRectAndRadius(
      Rect.fromLTWH(inset, inset, size.width - inset * 2, size.height - inset * 2),
      Radius.circular(radius),
    );
    final path = Path()..addRRect(rrect);
    final paint = Paint()
      ..color = color.withValues(alpha: 0.72)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4;

    const double dash = 6.0;
    const double gap = 4.5;
    for (final metric in path.computeMetrics()) {
      double dist = 0.0;
      while (dist < metric.length) {
        final double next = math.min(metric.length, dist + dash);
        canvas.drawPath(metric.extractPath(dist, next), paint);
        dist += dash + gap;
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DashedInnerBorderPainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.radius != radius;
}

/// Puzzle-ticket word slot (Mockups 1 & 3) with flip reveal when spoken right!
class KidsPuzzleWordTile extends StatelessWidget {
  final int index;
  final String? revealedArabic;
  final bool isCurrent;
  final bool isWrong;
  final VoidCallback? onTap;

  const KidsPuzzleWordTile({
    super.key,
    required this.index,
    this.revealedArabic,
    this.isCurrent = false,
    this.isWrong = false,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final palette =
        KidsToyboxTheme.puzzleColors[index % KidsToyboxTheme.puzzleColors.length];
    final bool isRevealed = revealedArabic != null && revealedArabic!.isNotEmpty;

    final Color fill = isWrong
        ? const Color(0xFFFEE2E2)
        : (isRevealed ? const Color(0xFFFEF9C3) : palette.$1);
    final Color border = isWrong
        ? const Color(0xFFEF4444)
        : (isCurrent || isRevealed ? const Color(0xFFF59E0B) : palette.$2);
    final Color dot = isWrong ? const Color(0xFFEF4444) : palette.$3;

    return GestureDetector(
      onTap: onTap,
      child: AnimatedScale(
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutBack,
        scale: isCurrent ? 1.06 : 1.0,
        child: CustomPaint(
          painter: _PuzzleTicketPainter(fill: fill, border: border),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 68, minHeight: 44),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
              child: Center(
                widthFactor: 1.0,
                heightFactor: 1.0,
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 260),
                  transitionBuilder: (child, anim) => ScaleTransition(
                    scale: CurvedAnimation(
                        parent: anim, curve: Curves.easeOutBack),
                    child: child,
                  ),
                  child: isRevealed
                      ? Text(
                          revealedArabic!,
                          key: ValueKey('rev_$index'),
                          textDirection: TextDirection.rtl,
                          style: const TextStyle(
                            fontFamily: 'HafsSmart',
                            fontFamilyFallback: ['AmiriQuran', 'Amiri'],
                            fontSize: 25,
                            color: KidsToyboxTheme.inkDark,
                            height: 1.45,
                          ),
                        )
                      : Row(
                          key: ValueKey('hid_$index'),
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            for (int d = 0; d < 4; d++) ...[
                              Container(
                                width: 5,
                                height: 5,
                                decoration: BoxDecoration(
                                  color: dot.withValues(alpha: 0.72),
                                  shape: BoxShape.circle,
                                ),
                              ),
                              if (d < 3) const SizedBox(width: 4),
                            ],
                          ],
                        ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PuzzleTicketPainter extends CustomPainter {
  final Color fill;
  final Color border;

  const _PuzzleTicketPainter({required this.fill, required this.border});

  @override
  void paint(Canvas canvas, Size size) {
    final double w = size.width;
    final double h = size.height;
    const double r = 9.0;
    const double notch = 5.5;
    final double midY = h * 0.5;

    final path = Path()
      ..moveTo(r, 0)
      ..lineTo(w - r, 0)
      ..quadraticBezierTo(w, 0, w, r)
      ..lineTo(w, midY - notch)
      ..arcToPoint(
        Offset(w, midY + notch),
        radius: const Radius.circular(notch),
        clockwise: false,
      )
      ..lineTo(w, h - r)
      ..quadraticBezierTo(w, h, w - r, h)
      ..lineTo(r, h)
      ..quadraticBezierTo(0, h, 0, h - r)
      ..lineTo(0, midY + notch)
      ..arcToPoint(
        Offset(0, midY - notch),
        radius: const Radius.circular(notch),
        clockwise: false,
      )
      ..lineTo(0, r)
      ..quadraticBezierTo(0, 0, r, 0)
      ..close();

    // Subtle 3D bottom shadow
    canvas.save();
    canvas.translate(0, 2.5);
    canvas.drawPath(
      path,
      Paint()..color = border.withValues(alpha: 0.35),
    );
    canvas.restore();

    canvas.drawPath(path, Paint()..color = fill);
    canvas.drawPath(
      path,
      Paint()
        ..color = border
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6,
    );
  }

  @override
  bool shouldRepaint(covariant _PuzzleTicketPainter oldDelegate) =>
      oldDelegate.fill != fill || oldDelegate.border != border;
}

/// Rainbow segmented Ayah Spin Wheel (Mockup 1) with golden center coin!
class KidsAyahSpinWheel extends StatelessWidget {
  final List<int> ayahNumbers;
  final int activeIndex;
  final Set<int> passedAyahs;
  final ValueChanged<int> onSelectIndex;
  final double size;

  const KidsAyahSpinWheel({
    super.key,
    required this.ayahNumbers,
    required this.activeIndex,
    required this.passedAyahs,
    required this.onSelectIndex,
    this.size = 200,
  });

  @override
  Widget build(BuildContext context) {
    final int count = math.max(1, ayahNumbers.length);
    final int safeIdx = activeIndex.clamp(0, count - 1);
    final int activeAyah = ayahNumbers[safeIdx];

    return GestureDetector(
      onTapUp: (details) {
        final Offset center = Offset(size / 2, size / 2);
        final Offset d = details.localPosition - center;
        if (d.distance < size * 0.22 || d.distance > size * 0.50) return;
        double angle = math.atan2(d.dy, d.dx) + math.pi / 2;
        if (angle < 0) angle += math.pi * 2;
        final int tapped =
            ((angle / (math.pi * 2)) * count).floor().clamp(0, count - 1);
        HapticFeedback.selectionClick();
        onSelectIndex(tapped);
      },
      child: SizedBox(
        width: size,
        height: size,
        child: Stack(
          alignment: Alignment.center,
          children: [
            CustomPaint(
              size: Size.square(size),
              painter: _KidsWheelPainter(
                ayahNumbers: ayahNumbers,
                activeIndex: safeIdx,
                passedAyahs: passedAyahs,
              ),
            ),
            // Golden Center Coin ("AYAT 1")
            Container(
              width: size * 0.42,
              height: size * 0.42,
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [Color(0xFFFDE047), Color(0xFFF59E0B)],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                shape: BoxShape.circle,
                border: Border.all(color: Colors.white, width: 3.5),
                boxShadow: [
                  BoxShadow(
                    color: const Color(0xFFD97706).withValues(alpha: 0.40),
                    blurRadius: 12,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              alignment: Alignment.center,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    'AYAT',
                    style: TextStyle(
                      color: Color(0xFF92400E),
                      fontSize: 9.5,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 0.8,
                    ),
                  ),
                  Text(
                    '$activeAyah',
                    style: const TextStyle(
                      color: Color(0xFF78350F),
                      fontSize: 24,
                      fontWeight: FontWeight.w900,
                      height: 1.05,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _KidsWheelPainter extends CustomPainter {
  final List<int> ayahNumbers;
  final int activeIndex;
  final Set<int> passedAyahs;

  const _KidsWheelPainter({
    required this.ayahNumbers,
    required this.activeIndex,
    required this.passedAyahs,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final int n = math.max(1, ayahNumbers.length);
    final Offset c = Offset(size.width / 2, size.height / 2);
    final double outerR = size.width * 0.47;
    final double innerR = size.width * 0.24;
    final double sweep = (math.pi * 2) / n;

    // Outer glossy blue rim
    canvas.drawCircle(
      c,
      outerR + 4,
      Paint()..color = const Color(0xFF60A5FA).withValues(alpha: 0.38),
    );
    canvas.drawCircle(
      c,
      outerR + 2,
      Paint()
        ..color = const Color(0xFF3B82F6)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5,
    );

    for (int i = 0; i < n; i++) {
      final double startAngle = -math.pi / 2 + i * sweep;
      final bool isActive = i == activeIndex;
      final bool isPassed = passedAyahs.contains(ayahNumbers[i]);

      final Color baseCol = isPassed
          ? const Color(0xFF0EA5E9)
          : KidsToyboxTheme.wheelColors[i % KidsToyboxTheme.wheelColors.length];

      final double sliceOuter = isActive ? outerR + 3 : outerR;
      final path = Path()
        ..arcTo(
          Rect.fromCircle(center: c, radius: sliceOuter),
          startAngle + 0.02,
          sweep - 0.04,
          false,
        )
        ..arcTo(
          Rect.fromCircle(center: c, radius: innerR),
          startAngle + sweep - 0.02,
          -(sweep - 0.04),
          false,
        )
        ..close();

      canvas.drawPath(
        path,
        Paint()
          ..color = isActive ? const Color(0xFFFB923C) : baseCol
          ..style = PaintingStyle.fill,
      );
      canvas.drawPath(
        path,
        Paint()
          ..color = isActive ? const Color(0xFFFDE047) : Colors.white
          ..style = PaintingStyle.stroke
          ..strokeWidth = isActive ? 2.6 : 1.8,
      );

      // Ayah number label inside slice
      final double midAngle = startAngle + sweep / 2;
      final double labelR = (sliceOuter + innerR) * 0.52;
      final Offset pos = c +
          Offset(math.cos(midAngle) * labelR, math.sin(midAngle) * labelR);

      final tp = TextPainter(
        text: TextSpan(
          text: isPassed ? '💎' : '${ayahNumbers[i]}',
          style: TextStyle(
            color: Colors.white,
            fontSize: n > 10 ? 11 : 14,
            fontWeight: FontWeight.w900,
            shadows: const [
              Shadow(color: Color(0x55000000), blurRadius: 3),
            ],
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, pos - Offset(tp.width / 2, tp.height / 2));
    }
  }

  @override
  bool shouldRepaint(covariant _KidsWheelPainter oldDelegate) =>
      oldDelegate.activeIndex != activeIndex ||
      oldDelegate.ayahNumbers.length != ayahNumbers.length ||
      oldDelegate.passedAyahs.length != passedAyahs.length;
}

/// Bottom sheet showing Kids Trophies, Anti-Frustration Hearts Refill,
/// and 1-tap switcher between **Mi-Tahfiz Kids** and **Mi-Tahfiz Pro**.
class KidsModeSwitchSheet extends StatelessWidget {
  const KidsModeSwitchSheet({super.key});

  static Future<void> show(BuildContext context) {
    return showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (_) => const KidsModeSwitchSheet(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final app = AppState.instance;
    final bool isId = app.isIndonesian;
    final bool isKids = app.isKidsMode;
    final bool isMiPray = AppFlavorConfig.current.flavor == AppFlavor.mipray;

    return Container(
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 44,
                  height: 4.5,
                  decoration: BoxDecoration(
                    color: const Color(0xFFCBD5E1),
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  KidsMascot(
                    type: isMiPray
                        ? KidsMascotType.hufiExplorer
                        : KidsMascotType.qoriBot,
                    mood: KidsMascotMood.happy,
                    size: 50,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          isMiPray
                              ? (isId
                                  ? 'Mode Tampilan Mi-Pray'
                                  : 'Mi-Pray Display Mode')
                              : (isId
                                  ? 'Mode Tampilan Mi-Tahfiz'
                                  : 'Mi-Tahfiz Display Mode'),
                          style: const TextStyle(
                            color: KidsToyboxTheme.inkDark,
                            fontSize: 17,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Level ${app.kidsLevel} • ${app.kidsXp} XP • ❤️ ${app.kidsHearts}/3',
                          style: const TextStyle(
                            color: KidsToyboxTheme.inkMuted,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              if (app.kidsHearts < 3) ...[
                const SizedBox(height: 12),
                Kids3DButton(
                  palette: KidsToyboxTheme.pink,
                  showSparkle: true,
                  onTap: () {
                    unawaited(app.awardKidsProgress(refillHearts: true));
                    Navigator.of(context).pop();
                  },
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Icon(Icons.favorite_rounded,
                          color: Colors.white, size: 18),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          isId
                              ? 'Isi Ulang Hati Penuh (3/3) ❤️'
                              : 'Refill Full Hearts (3/3) ❤️',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 13.5,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: Kids3DButton(
                      palette: isKids
                          ? KidsToyboxTheme.green
                          : KidsToyboxTheme.sky,
                      showSparkle: isKids,
                      onTap: () {
                        app.mushafTranslationPinnedNotifier.value = true;
                        unawaited(app.setTahfizKidsMode(true));
                        Navigator.of(context).pop();
                      },
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.sports_esports_rounded,
                              color: Colors.white, size: 22),
                          const SizedBox(height: 4),
                          Text(
                            isId ? 'Mode Kids' : 'Kids Mode',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 13.5,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                          Text(
                            isId ? 'Toybox Game' : 'Toybox Game',
                            style: TextStyle(
                              color: Colors.white.withValues(alpha: 0.9),
                              fontSize: 10.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Kids3DButton(
                      palette: !isKids
                          ? KidsToyboxTheme.teal
                          : KidsToyboxTheme.white,
                      onTap: () {
                        unawaited(app.setTahfizKidsMode(false));
                        Navigator.of(context).pop();
                      },
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.workspace_premium_rounded,
                            color: !isKids
                                ? Colors.white
                                : KidsToyboxTheme.inkDark,
                            size: 22,
                          ),
                          const SizedBox(height: 4),
                          Text(
                            isId ? 'Mode Pro' : 'Pro Mode',
                            style: TextStyle(
                              color: !isKids
                                  ? Colors.white
                                  : KidsToyboxTheme.inkDark,
                              fontSize: 13.5,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                          Text(
                            isId ? 'Studio Fokus' : 'Focus Studio',
                            style: TextStyle(
                              color: (!isKids
                                      ? Colors.white
                                      : KidsToyboxTheme.inkMuted)
                                  .withValues(alpha: 0.9),
                              fontSize: 10.5,
                              fontWeight: FontWeight.w600,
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
      ),
    );
  }
}

/// First-Launch & Switchable **"Pilih Dunia Belajarmu"** Screen (`Kids` vs `Pro`).
class KidsModeSelectorScreen extends StatelessWidget {
  final ValueChanged<bool> onSelectKidsMode;

  const KidsModeSelectorScreen({
    super.key,
    required this.onSelectKidsMode,
  });

  @override
  Widget build(BuildContext context) {
    final bool isId = AppState.instance.isIndonesian;
    final bool isMiPray = AppFlavorConfig.current.flavor == AppFlavor.mipray;

    return KidsToyboxBackdrop(
      child: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Header badge
                  Center(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.92),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                          color: const Color(0xFFBAE6FD),
                          width: 1.4,
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.auto_awesome_rounded,
                            size: 16,
                            color: Color(0xFFF59E0B),
                          ),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              isMiPray
                                  ? (isId
                                      ? 'Selamat Datang di Mi-Pray'
                                      : 'Welcome to Mi-Pray')
                                  : (isId
                                      ? 'Selamat Datang di Mi-Tahfiz'
                                      : 'Welcome to Mi-Tahfiz'),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Color(0xFF0369A1),
                                fontSize: 12.5,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    isMiPray
                        ? (isId
                            ? 'Pilih Mode Ibadahmu'
                            : 'Choose Your Prayer Mode')
                        : (isId
                            ? 'Pilih Dunia Belajarmu'
                            : 'Choose Your Learning Mode'),
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: KidsToyboxTheme.inkDark,
                      fontSize: 24,
                      fontWeight: FontWeight.w900,
                      letterSpacing: -0.4,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    isId
                        ? 'Kamu bisa ganti mode kapan saja lewat tombol di bagian atas.'
                        : 'You can switch modes anytime from the top bar.',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: KidsToyboxTheme.inkMuted,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 18),

                  // Card 1: Kids Mode (Toybox Glossy Game)
                  KidsDashedCard(
                    backgroundColor: const Color(0xFFFFFBF0),
                    borderColor: const Color(0xFFFBBF24),
                    outerBorderColor: const Color(0xFFFDE68A),
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            const KidsMascot(
                              type: KidsMascotType.qoriBot,
                              mood: KidsMascotMood.happy,
                              size: 62,
                            ),
                            const SizedBox(width: 8),
                            const KidsMascot(
                              type: KidsMascotType.hufiExplorer,
                              mood: KidsMascotMood.idle,
                              size: 56,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 3,
                                    ),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFFFEF3C7),
                                      borderRadius: BorderRadius.circular(999),
                                    ),
                                    child: Text(
                                      isMiPray
                                          ? (isId
                                              ? 'TOYBOX SHOLAT'
                                              : 'KIDS PRAYER')
                                          : 'TOYBOX GAME',
                                      style: const TextStyle(
                                        color: Color(0xFFB45309),
                                        fontSize: 10,
                                        fontWeight: FontWeight.w900,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    isMiPray ? 'Mi-Pray Kids' : 'Mi-Tahfiz Kids',
                                    style: const TextStyle(
                                      color: KidsToyboxTheme.inkDark,
                                      fontSize: 19,
                                      fontWeight: FontWeight.w900,
                                    ),
                                  ),
                                  Text(
                                    isMiPray
                                        ? (isId
                                            ? 'Stiker 5 Waktu ⭐ • Kompas Ka\'bah • Panduan Sholat • Pop-It Tasbih'
                                            : '5-Prayer Stars ⭐ • Qibla Quest • Salah Tutor • Pop-It Tasbih')
                                        : (isId
                                            ? 'Roda Ayat • Puzzle Kata • XP & Hati ❤️ • Kitabah Game'
                                            : 'Ayah Wheel • Word Puzzle • XP & Hearts ❤️ • Kitabah Game'),
                                    style: const TextStyle(
                                      color: KidsToyboxTheme.inkMuted,
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        Kids3DButton(
                          key: const ValueKey('select_mihafiz_kids_mode_btn'),
                          palette: KidsToyboxTheme.green,
                          showSparkle: true,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 12,
                          ),
                          onTap: () => onSelectKidsMode(true),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              const Icon(
                                Icons.sports_esports_rounded,
                                color: Colors.white,
                                size: 20,
                              ),
                              const SizedBox(width: 8),
                              Flexible(
                                child: Text(
                                  isMiPray
                                      ? (isId
                                          ? 'Mulai Mi-Pray Kids (Ceria)'
                                          : 'Start Mi-Pray Kids')
                                      : (isId
                                          ? 'Mulai Mode Kids (Game)'
                                          : 'Start Kids Mode (Game)'),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 14.5,
                                    fontWeight: FontWeight.w900,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),

                  // Card 2: Pro Mode (Focus Studio)
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: [Color(0xFF064E3B), Color(0xFF0F766E)],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                      borderRadius: BorderRadius.circular(22),
                      border: Border.all(
                        color: const Color(0xFF34D399).withValues(alpha: 0.45),
                        width: 1.4,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: const Color(0xFF064E3B).withValues(alpha: 0.24),
                          blurRadius: 16,
                          offset: const Offset(0, 6),
                        ),
                      ],
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Container(
                              width: 52,
                              height: 52,
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(16),
                              ),
                              alignment: Alignment.center,
                              child: Icon(
                                isMiPray
                                    ? Icons.mosque_rounded
                                    : Icons.workspace_premium_rounded,
                                color: const Color(0xFFFDE047),
                                size: 28,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 3,
                                    ),
                                    decoration: BoxDecoration(
                                      color: Colors.white.withValues(alpha: 0.16),
                                      borderRadius: BorderRadius.circular(999),
                                    ),
                                    child: Text(
                                      isMiPray
                                          ? (isId ? 'IBADAH PRO' : 'PRO PRAYER')
                                          : (isId ? 'STUDIO PRO' : 'PRO STUDIO'),
                                      style: const TextStyle(
                                        color: Color(0xFFA7F3D0),
                                        fontSize: 10,
                                        fontWeight: FontWeight.w900,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    isMiPray ? 'Mi-Pray Pro' : 'Mi-Tahfiz Pro',
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 19,
                                      fontWeight: FontWeight.w900,
                                    ),
                                  ),
                                  Text(
                                    isMiPray
                                        ? (isId
                                            ? 'Mode Imam AI • Sajadah Pintar OLED • Kompas Kiblat • Al-Ma\'tsurat'
                                            : 'Imam AI Mode • Smart Mat OLED • Qibla Compass • Al-Ma\'tsurat')
                                        : (isId
                                            ? '5 Stage Fokus • SRS Mutqin • Peta 30 Juz • Ujian MHQ'
                                            : '5 Focus Stages • Mutqin SRS • 30 Juz Map • MHQ Exam'),
                                    style: TextStyle(
                                      color: Colors.white.withValues(alpha: 0.85),
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        Kids3DButton(
                          key: const ValueKey('select_mihafiz_pro_mode_btn'),
                          palette: KidsToyboxTheme.white,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 12,
                          ),
                          onTap: () => onSelectKidsMode(false),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(
                                isMiPray
                                    ? Icons.mosque_rounded
                                    : Icons.school_rounded,
                                color: const Color(0xFF065F46),
                                size: 19,
                              ),
                              const SizedBox(width: 8),
                              Flexible(
                                child: Text(
                                  isMiPray
                                      ? (isId
                                          ? 'Masuk Mode Pro (Khusyuk / Dewasa)'
                                          : 'Enter Pro Mode (Standard)')
                                      : (isId
                                          ? 'Masuk Mode Pro (Santri / Dewasa)'
                                          : 'Enter Pro Mode (Standard)'),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Color(0xFF065F46),
                                    fontSize: 14,
                                    fontWeight: FontWeight.w900,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
