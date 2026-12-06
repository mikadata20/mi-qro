import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Adaptive visual palette for the Home Dashboard.
/// Dark mode mirrors the deep-emerald glass + glowing lime-emerald aesthetic;
/// Light mode adapts cleanly to soft ivory-emerald for daytime readability.
class HomePalette {
  final bool isDark;
  final Color bgTop;
  final Color bgMid;
  final Color bgBottom;
  final Color cardBg;
  final Color cardBgElevated;
  final Color tileBg;
  final Color cardBorder;
  final Color cardBorderStrong;
  final Color glowLime;
  final Color emerald;
  final Color emeraldSoft;
  final Color textPrimary;
  final Color textSecondary;
  final Color textMuted;
  final Color navBg;
  final Color navDivider;
  final Color arrowCircleBg;
  final Color gold;

  const HomePalette({
    required this.isDark,
    required this.bgTop,
    required this.bgMid,
    required this.bgBottom,
    required this.cardBg,
    required this.cardBgElevated,
    required this.tileBg,
    required this.cardBorder,
    required this.cardBorderStrong,
    required this.glowLime,
    required this.emerald,
    required this.emeraldSoft,
    required this.textPrimary,
    required this.textSecondary,
    required this.textMuted,
    required this.navBg,
    required this.navDivider,
    required this.arrowCircleBg,
    required this.gold,
  });

  factory HomePalette.of(bool isDark) {
    if (isDark) {
      return const HomePalette(
        isDark: true,
        bgTop: Color(0xFF042519),
        bgMid: Color(0xFF031C13),
        bgBottom: Color(0xFF02120C),
        cardBg: Color(0xCC073021),
        cardBgElevated: Color(0xE00A3B29),
        tileBg: Color(0xCC0A3A28),
        cardBorder: Color(0x5534D399),
        cardBorderStrong: Color(0x9984CC16),
        glowLime: Color(0xFFA3E635),
        emerald: Color(0xFF10B981),
        emeraldSoft: Color(0xFF34D399),
        textPrimary: Color(0xFFF8FAFC),
        textSecondary: Color(0xFFC7E7D9),
        textMuted: Color(0xFF8AB9A6),
        navBg: Color(0xEE042016),
        navDivider: Color(0x2834D399),
        arrowCircleBg: Color(0x3310B981),
        gold: Color(0xFFFBBF24),
      );
    }
    return const HomePalette(
      isDark: false,
      bgTop: Color(0xFFEEF7F3),
      bgMid: Color(0xFFF5FAF7),
      bgBottom: Color(0xFFE7F3ED),
      cardBg: Color(0xF5FFFFFF),
      cardBgElevated: Color(0xFFFFFFFF),
      tileBg: Color(0xFFF1F9F5),
      cardBorder: Color(0x33059669),
      cardBorderStrong: Color(0x6610B981),
      glowLime: Color(0xFF65A30D),
      emerald: Color(0xFF059669),
      emeraldSoft: Color(0xFF10B981),
      textPrimary: Color(0xFF06281C),
      textSecondary: Color(0xFF285846),
      textMuted: Color(0xFF5A7F70),
      navBg: Color(0xF5FFFFFF),
      navDivider: Color(0x1F059669),
      arrowCircleBg: Color(0x1A059669),
      gold: Color(0xFFD97706),
    );
  }
}

/// Interactive container with subtle spring-scale feedback and light haptic tap.
class HomeTapScale extends StatefulWidget {
  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final BorderRadius? borderRadius;

  const HomeTapScale({
    super.key,
    required this.child,
    this.onTap,
    this.onLongPress,
    this.borderRadius,
  });

  @override
  State<HomeTapScale> createState() => _HomeTapScaleState();
}

class _HomeTapScaleState extends State<HomeTapScale> {
  bool _pressed = false;

  void _setPressed(bool v) {
    if (_pressed == v || !mounted) return;
    setState(() => _pressed = v);
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: widget.onTap != null ? (_) => _setPressed(true) : null,
      onTapUp: widget.onTap != null ? (_) => _setPressed(false) : null,
      onTapCancel: () => _setPressed(false),
      onTap: widget.onTap == null
          ? null
          : () {
              HapticFeedback.selectionClick();
              widget.onTap!();
            },
      onLongPress: widget.onLongPress == null
          ? null
          : () {
              HapticFeedback.mediumImpact();
              widget.onLongPress!();
            },
      child: AnimatedScale(
        scale: _pressed ? 0.97 : 1.0,
        duration: const Duration(milliseconds: 110),
        curve: Curves.easeOutCubic,
        child: widget.child,
      ),
    );
  }
}

/// Translucent emerald glass card with glowing border and subtle depth shadow.
class HomeGlowCard extends StatelessWidget {
  final HomePalette p;
  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;
  final bool highlightBorder;
  final Gradient? gradient;

  const HomeGlowCard({
    super.key,
    required this.p,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.radius = 22,
    this.highlightBorder = false,
    this.gradient,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: gradient == null ? p.cardBg : null,
        gradient: gradient ??
            LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: p.isDark
                  ? [
                      const Color(0xD80A3C29),
                      const Color(0xCC06281C),
                    ]
                  : [
                      Colors.white,
                      const Color(0xFFF6FBF8),
                    ],
            ),
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(
          color: highlightBorder ? p.cardBorderStrong : p.cardBorder,
          width: highlightBorder ? 1.3 : 1.0,
        ),
        boxShadow: [
          BoxShadow(
            color: p.isDark
                ? Colors.black.withValues(alpha: 0.32)
                : const Color(0xFF064E3B).withValues(alpha: 0.07),
            blurRadius: p.isDark ? 18 : 14,
            offset: const Offset(0, 6),
          ),
          if (highlightBorder && p.isDark)
            BoxShadow(
              color: p.emerald.withValues(alpha: 0.16),
              blurRadius: 16,
              spreadRadius: -2,
            ),
        ],
      ),
      child: child,
    );
  }
}

/// Circular translucent arrow badge matching the reference design.
class HomeArrowCircle extends StatelessWidget {
  final HomePalette p;
  final double size;
  final IconData icon;

  const HomeArrowCircle({
    super.key,
    required this.p,
    this.size = 34,
    this.icon = Icons.arrow_forward_rounded,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: p.arrowCircleBg,
        shape: BoxShape.circle,
        border: Border.all(
          color: p.emeraldSoft.withValues(alpha: p.isDark ? 0.40 : 0.28),
          width: 1.0,
        ),
      ),
      child: Icon(
        icon,
        size: size * 0.52,
        color: p.isDark ? Colors.white : p.emerald,
      ),
    );
  }
}

/// Hero Banner ("Mari Ngaji Bersama") with lime-to-emerald gradient,
/// custom painted mosque & crescent moon artwork, and circular CTA button.
class HeroMosqueBanner extends StatelessWidget {
  final HomePalette p;
  final String title;
  final String subtitle;
  final String? liveBadgeText;
  final VoidCallback onTap;

  const HeroMosqueBanner({
    super.key,
    required this.p,
    required this.title,
    required this.subtitle,
    this.liveBadgeText,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return HomeTapScale(
      onTap: onTap,
      child: Container(
        height: 112,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(22),
          gradient: const LinearGradient(
            begin: Alignment.centerLeft,
            end: Alignment.centerRight,
            colors: [
              Color(0xFF4ADE80),
              Color(0xFF10B981),
              Color(0xFF047857),
              Color(0xFF064E3B),
            ],
            stops: [0.0, 0.36, 0.72, 1.0],
          ),
          border: Border.all(
            color: const Color(0xFFD9F99D).withValues(alpha: 0.75),
            width: 1.3,
          ),
          boxShadow: [
            BoxShadow(
              color: const Color(0xFF22C55E).withValues(alpha: p.isDark ? 0.30 : 0.22),
              blurRadius: 20,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(21),
          child: Stack(
            children: [
              // Soft sun/lime sheen on top-left
              Positioned(
                left: -24,
                top: -28,
                child: Container(
                  width: 130,
                  height: 110,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: RadialGradient(
                      colors: [
                        const Color(0xFFECFCCB).withValues(alpha: 0.55),
                        Colors.transparent,
                      ],
                    ),
                  ),
                ),
              ),
              // Mosque + Crescent vector artwork on the right
              Positioned.fill(
                child: CustomPaint(
                  painter: _HeroMosquePainter(),
                ),
              ),
              // Content
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 16, 14, 14),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          if (liveBadgeText != null) ...[
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 2.5,
                              ),
                              margin: const EdgeInsets.only(bottom: 5),
                              decoration: BoxDecoration(
                                color: const Color(0xFF022C22).withValues(alpha: 0.65),
                                borderRadius: BorderRadius.circular(20),
                                border: Border.all(
                                  color: const Color(0xFF86EFAC).withValues(alpha: 0.65),
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Container(
                                    width: 6,
                                    height: 6,
                                    decoration: const BoxDecoration(
                                      color: Color(0xFF4ADE80),
                                      shape: BoxShape.circle,
                                    ),
                                  ),
                                  const SizedBox(width: 5),
                                  Text(
                                    liveBadgeText!,
                                    style: const TextStyle(
                                      color: Color(0xFFECFDF5),
                                      fontSize: 10,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                          Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 18.5,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.2,
                              shadows: [
                                Shadow(
                                  color: Color(0x45022C22),
                                  blurRadius: 8,
                                  offset: Offset(0, 2),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            subtitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: Colors.white.withValues(alpha: 0.92),
                              fontSize: 12.5,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 48),
                    Align(
                      alignment: Alignment.bottomRight,
                      child: Container(
                        width: 30,
                        height: 30,
                        decoration: BoxDecoration(
                          color: Colors.white,
                          shape: BoxShape.circle,
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.22),
                              blurRadius: 8,
                              offset: const Offset(0, 2),
                            ),
                          ],
                        ),
                        child: const Icon(
                          Icons.chevron_right_rounded,
                          color: Color(0xFF047857),
                          size: 20,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _HeroMosquePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final double w = size.width;
    final double h = size.height;

    // Crescent moon & stars on right sky
    final moonCenter = Offset(w * 0.80, h * 0.26);
    final moonPaint = Paint()..color = const Color(0xFFFEF08A);
    final moonPath = Path()
      ..addOval(Rect.fromCircle(center: moonCenter, radius: 10.5));
    final cutPath = Path()
      ..addOval(Rect.fromCircle(
        center: Offset(moonCenter.dx + 4.2, moonCenter.dy - 2.2),
        radius: 9.2,
      ));
    final crescent = Path.combine(PathOperation.difference, moonPath, cutPath);
    canvas.drawPath(crescent, moonPaint);

    // Twinkling stars
    final starPaint = Paint()..color = const Color(0xCCFEF9C3);
    for (final pt in [
      Offset(w * 0.67, h * 0.20),
      Offset(w * 0.72, h * 0.30),
      Offset(w * 0.88, h * 0.18),
      Offset(w * 0.93, h * 0.32),
      Offset(w * 0.61, h * 0.28),
    ]) {
      canvas.drawCircle(pt, 1.4, starPaint);
    }

    // Soft rolling hill at bottom right
    final hillPaint = Paint()
      ..color = const Color(0xFF064E3B).withValues(alpha: 0.55);
    final hillPath = Path()
      ..moveTo(w * 0.42, h)
      ..quadraticBezierTo(w * 0.68, h * 0.72, w, h * 0.84)
      ..lineTo(w, h)
      ..close();
    canvas.drawPath(hillPath, hillPaint);

    // Mosque base building (cream-ivory silhouette)
    final double cx = w * 0.77;
    final double baseTop = h * 0.64;
    final double baseH = h - baseTop;
    final wallPaint = Paint()..color = const Color(0xFFECFDF5).withValues(alpha: 0.90);
    final domePaint = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Color(0xFF6EE7B7), Color(0xFF059669)],
      ).createShader(Rect.fromLTWH(cx - 32, h * 0.28, 64, 42));
    final archPaint = Paint()..color = const Color(0xFF065F46);

    // Left & right minarets
    for (final mx in [cx - 46, cx + 46]) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(mx - 5, h * 0.42, 10, h * 0.58),
          const Radius.circular(2),
        ),
        wallPaint,
      );
      final minaretCap = Path()
        ..moveTo(mx - 6, h * 0.42)
        ..quadraticBezierTo(mx, h * 0.26, mx + 6, h * 0.42)
        ..close();
      canvas.drawPath(minaretCap, domePaint);
    }

    // Main wall
    canvas.drawRRect(
      RRect.fromRectAndCorners(
        Rect.fromLTWH(cx - 38, baseTop, 76, baseH),
        topLeft: const Radius.circular(6),
        topRight: const Radius.circular(6),
      ),
      wallPaint,
    );

    // Center dome
    final mainDome = Path()
      ..moveTo(cx - 24, baseTop)
      ..cubicTo(cx - 24, baseTop - 22, cx - 6, baseTop - 30, cx, baseTop - 36)
      ..cubicTo(cx + 6, baseTop - 30, cx + 24, baseTop - 22, cx + 24, baseTop)
      ..close();
    canvas.drawPath(mainDome, domePaint);

    // Side mini domes
    for (final dx in [-26.0, 26.0]) {
      final sideDome = Path()
        ..moveTo(cx + dx - 11, baseTop)
        ..quadraticBezierTo(cx + dx, baseTop - 18, cx + dx + 11, baseTop)
        ..close();
      canvas.drawPath(sideDome, domePaint);
    }

    // Center arched doorway + side windows
    canvas.drawRRect(
      RRect.fromRectAndCorners(
        Rect.fromLTWH(cx - 7, baseTop + 12, 14, baseH - 12),
        topLeft: const Radius.circular(8),
        topRight: const Radius.circular(8),
      ),
      archPaint,
    );
    for (final wx in [-22.0, 22.0]) {
      canvas.drawRRect(
        RRect.fromRectAndCorners(
          Rect.fromLTWH(cx + wx - 4, baseTop + 16, 8, 12),
          topLeft: const Radius.circular(4),
          topRight: const Radius.circular(4),
        ),
        archPaint,
      );
    }

    // Decorative green trees flanking the mosque
    final treePaint = Paint()..color = const Color(0xFF15803D).withValues(alpha: 0.90);
    canvas.drawCircle(Offset(cx - 60, h * 0.80), 10, treePaint);
    canvas.drawCircle(Offset(cx - 53, h * 0.86), 8, treePaint);
    canvas.drawCircle(Offset(cx + 58, h * 0.82), 9, treePaint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// Glossy 3D-inspired icon medallion for feature grid & quick tools.
class Home3DIconBadge extends StatelessWidget {
  final IconData icon;
  final List<Color> gradientColors;
  final double size;
  final double iconSize;
  final Color iconColor;
  final bool circular;

  const Home3DIconBadge({
    super.key,
    required this.icon,
    required this.gradientColors,
    this.size = 44,
    this.iconSize = 24,
    this.iconColor = Colors.white,
    this.circular = false,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: circular ? BoxShape.circle : BoxShape.rectangle,
        borderRadius: circular ? null : BorderRadius.circular(size * 0.30),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: gradientColors,
        ),
        border: Border.all(
          color: Colors.white.withValues(alpha: 0.28),
          width: 1.0,
        ),
        boxShadow: [
          BoxShadow(
            color: gradientColors.last.withValues(alpha: 0.42),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Stack(
        alignment: Alignment.center,
        children: [
          // Top glossy highlight
          Positioned(
            top: 2,
            left: size * 0.16,
            right: size * 0.16,
            height: size * 0.34,
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(size),
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Colors.white.withValues(alpha: 0.34),
                    Colors.white.withValues(alpha: 0.0),
                  ],
                ),
              ),
            ),
          ),
          Icon(
            icon,
            size: iconSize,
            color: iconColor,
            shadows: [
              Shadow(
                color: Colors.black.withValues(alpha: 0.22),
                blurRadius: 4,
                offset: const Offset(0, 1.5),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Miniature 3D green book graphic matching the "IQRO" and "Juz 'Amma" cards.
class Home3DBookBadge extends StatelessWidget {
  final String labelTop;
  final String? labelBottom;
  final List<Color> coverColors;
  final Color glowColor;

  const Home3DBookBadge({
    super.key,
    required this.labelTop,
    this.labelBottom,
    required this.coverColors,
    required this.glowColor,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 62,
      height: 66,
      child: Stack(
        alignment: Alignment.center,
        children: [
          // Ambient lime-green glow behind book
          Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              boxShadow: [
                BoxShadow(
                  color: glowColor.withValues(alpha: 0.48),
                  blurRadius: 18,
                  spreadRadius: 1,
                ),
              ],
            ),
          ),
          // 3D tilted book cover
          Transform(
            alignment: Alignment.center,
            transform: Matrix4.identity()
              ..rotateZ(-0.08),
            child: Container(
              width: 48,
              height: 60,
              decoration: BoxDecoration(
                borderRadius: const BorderRadius.only(
                  topLeft: Radius.circular(5),
                  bottomLeft: Radius.circular(5),
                  topRight: Radius.circular(8),
                  bottomRight: Radius.circular(8),
                ),
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: coverColors,
                ),
                border: Border.all(
                  color: const Color(0xFFFDE68A).withValues(alpha: 0.65),
                  width: 1.1,
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.42),
                    blurRadius: 10,
                    offset: const Offset(3, 5),
                  ),
                ],
              ),
              child: Stack(
                children: [
                  // Spine crease
                  Positioned(
                    left: 5,
                    top: 0,
                    bottom: 0,
                    child: Container(
                      width: 1.4,
                      color: Colors.black.withValues(alpha: 0.25),
                    ),
                  ),
                  // Gold ornate inner frame
                  Positioned.fill(
                    child: Container(
                      margin: const EdgeInsets.fromLTRB(9, 5, 4, 5),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(3),
                        border: Border.all(
                          color: const Color(0xFFFCD34D).withValues(alpha: 0.55),
                          width: 0.8,
                        ),
                      ),
                      child: Center(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 2),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                labelTop,
                                textAlign: TextAlign.center,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Color(0xFFFEF08A),
                                  fontSize: 9.5,
                                  fontWeight: FontWeight.w900,
                                  letterSpacing: 0.3,
                                  height: 1.05,
                                ),
                              ),
                              if (labelBottom != null)
                                Text(
                                  labelBottom!,
                                  textAlign: TextAlign.center,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Color(0xFFFDE68A),
                                    fontSize: 8.5,
                                    fontWeight: FontWeight.w800,
                                    height: 1.1,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  // White paper pages bottom edge
                  Positioned(
                    left: 6,
                    right: 3,
                    bottom: 0,
                    child: Container(
                      height: 3.2,
                      decoration: const BoxDecoration(
                        color: Color(0xFFF1F5F9),
                        borderRadius: BorderRadius.only(
                          bottomRight: Radius.circular(6),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Circular green emblem with stylized open Quran on a wooden rehal stand
/// matching the main "Al-Quran" card hero badge.
class QuranRehalEmblem extends StatelessWidget {
  final double size;

  const QuranRehalEmblem({super.key, this.size = 64});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color(0xFF4ADE80),
            Color(0xFF10B981),
            Color(0xFF047857),
          ],
        ),
        border: Border.all(
          color: const Color(0xFFBBF7D0).withValues(alpha: 0.70),
          width: 1.5,
        ),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF10B981).withValues(alpha: 0.42),
            blurRadius: 16,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: CustomPaint(
        painter: _QuranRehalPainter(),
      ),
    );
  }
}

class _QuranRehalPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    // Wooden rehal X-stand
    final woodPaint = Paint()
      ..color = const Color(0xFFB45309)
      ..strokeWidth = w * 0.08
      ..strokeCap = StrokeCap.round;
    final woodHighlight = Paint()
      ..color = const Color(0xFFF59E0B)
      ..strokeWidth = w * 0.03
      ..strokeCap = StrokeCap.round;

    canvas.drawLine(
      Offset(w * 0.28, h * 0.78),
      Offset(w * 0.68, h * 0.48),
      woodPaint,
    );
    canvas.drawLine(
      Offset(w * 0.72, h * 0.78),
      Offset(w * 0.32, h * 0.48),
      woodPaint,
    );
    canvas.drawLine(
      Offset(w * 0.31, h * 0.75),
      Offset(w * 0.65, h * 0.50),
      woodHighlight,
    );

    // Open Quran pages (left & right winged pages)
    final pagePaint = Paint()..color = const Color(0xFFFFFBEB);
    final pageBorder = Paint()
      ..color = const Color(0xFFD97706)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.3;

    final leftPage = Path()
      ..moveTo(w * 0.50, h * 0.58)
      ..quadraticBezierTo(w * 0.32, h * 0.56, w * 0.16, h * 0.42)
      ..lineTo(w * 0.24, h * 0.24)
      ..quadraticBezierTo(w * 0.38, h * 0.34, w * 0.50, h * 0.40)
      ..close();

    final rightPage = Path()
      ..moveTo(w * 0.50, h * 0.58)
      ..quadraticBezierTo(w * 0.68, h * 0.56, w * 0.84, h * 0.42)
      ..lineTo(w * 0.76, h * 0.24)
      ..quadraticBezierTo(w * 0.62, h * 0.34, w * 0.50, h * 0.40)
      ..close();

    canvas.drawPath(leftPage, pagePaint);
    canvas.drawPath(rightPage, pagePaint);
    canvas.drawPath(leftPage, pageBorder);
    canvas.drawPath(rightPage, pageBorder);

    // Subtle calligraphy lines on pages
    final linePaint = Paint()
      ..color = const Color(0xFF065F46).withValues(alpha: 0.45)
      ..strokeWidth = 1.2
      ..strokeCap = StrokeCap.round;

    for (int i = 0; i < 3; i++) {
      final dy = i * (h * 0.055);
      canvas.drawLine(
        Offset(w * 0.26, h * 0.33 + dy),
        Offset(w * 0.43, h * 0.41 + dy),
        linePaint,
      );
      canvas.drawLine(
        Offset(w * 0.74, h * 0.33 + dy),
        Offset(w * 0.57, h * 0.41 + dy),
        linePaint,
      );
    }

    // Center spine shadow
    canvas.drawLine(
      Offset(w * 0.50, h * 0.40),
      Offset(w * 0.50, h * 0.58),
      Paint()
        ..color = const Color(0xFF92400E).withValues(alpha: 0.55)
        ..strokeWidth = 1.6,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// Subtle ambient background with radial emerald glow spots.
class HomeAmbientBackground extends StatelessWidget {
  final HomePalette p;
  final Widget child;

  const HomeAmbientBackground({
    super.key,
    required this.p,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [p.bgTop, p.bgMid, p.bgBottom],
          stops: const [0.0, 0.45, 1.0],
        ),
      ),
      child: Stack(
        children: [
          if (p.isDark) ...[
            Positioned(
              top: -90,
              right: -70,
              child: IgnorePointer(
                child: Container(
                  width: 260,
                  height: 260,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: RadialGradient(
                      colors: [
                        const Color(0xFF10B981).withValues(alpha: 0.22),
                        Colors.transparent,
                      ],
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              bottom: 60,
              left: -80,
              child: IgnorePointer(
                child: Container(
                  width: 220,
                  height: 220,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: RadialGradient(
                      colors: [
                        const Color(0xFF34D399).withValues(alpha: 0.12),
                        Colors.transparent,
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
          child,
        ],
      ),
    );
  }
}

/// Keeps helper math import active for potential future visual effects.
double clampHomeProgress(double v) => math.max(0.0, math.min(1.0, v));

/// Luminous shiny orange ("jingga berkilau") floating center Mic button
/// anchored to the Home bottom navigation pill capsule.
class HomeShinyOrangeMicButton extends StatefulWidget {
  final bool isDark;
  final bool isRecording;
  final String tooltip;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  const HomeShinyOrangeMicButton({
    super.key,
    required this.isDark,
    required this.isRecording,
    required this.tooltip,
    required this.onTap,
    this.onLongPress,
  });

  @override
  State<HomeShinyOrangeMicButton> createState() =>
      _HomeShinyOrangeMicButtonState();
}

class _HomeShinyOrangeMicButtonState extends State<HomeShinyOrangeMicButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _shimmerCtrl;
  bool _animationsDisabled = false;

  @override
  void initState() {
    super.initState();
    _shimmerCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2800),
    )..repeat();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final disabled = MediaQuery.disableAnimationsOf(context);
    if (disabled != _animationsDisabled) {
      _animationsDisabled = disabled;
      if (disabled) {
        _shimmerCtrl.stop();
      } else if (!_shimmerCtrl.isAnimating) {
        _shimmerCtrl.repeat();
      }
    }
  }

  @override
  void dispose() {
    _shimmerCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final List<Color> orbGradient = widget.isRecording
        ? const [
            Color(0xFFFFE066),
            Color(0xFFFF6D00),
            Color(0xFFDC2626),
          ]
        : const [
            Color(0xFFFFD166),
            Color(0xFFFF922B),
            Color(0xFFF97316),
            Color(0xFFEA580C),
          ];

    return Semantics(
      button: true,
      label: widget.tooltip,
      child: Tooltip(
        message: widget.tooltip,
        child: HomeTapScale(
          onTap: widget.onTap,
          onLongPress: widget.onLongPress,
          borderRadius: BorderRadius.circular(34),
          child: Container(
            width: 68,
            height: 68,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: Colors.white.withValues(alpha: widget.isDark ? 0.24 : 0.94),
              border: Border.all(
                color: widget.isRecording
                    ? const Color(0xFFFF8A65)
                    : const Color(0xFFFFB74D),
                width: 1.5,
              ),
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFFFF7A00)
                      .withValues(alpha: widget.isDark ? 0.45 : 0.36),
                  blurRadius: 20,
                  spreadRadius: 1,
                ),
                BoxShadow(
                  color: const Color(0xFFFFB300)
                      .withValues(alpha: widget.isDark ? 0.28 : 0.24),
                  blurRadius: 10,
                  offset: const Offset(0, 3),
                ),
              ],
            ),
            child: ClipOval(
              child: Container(
                width: 58,
                height: 58,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: orbGradient,
                  ),
                  border: Border.all(
                    color: const Color(0xFFFFF3C4).withValues(alpha: 0.85),
                    width: 1.5,
                  ),
                ),
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    // Animated diagonal glossy sheen ("jingga berkilau")
                    if (!_animationsDisabled)
                      AnimatedBuilder(
                        animation: _shimmerCtrl,
                        builder: (context, _) {
                          final double slide =
                              (_shimmerCtrl.value * 2.6) - 1.3;
                          return Positioned.fill(
                            child: IgnorePointer(
                              child: Transform.translate(
                                offset: Offset(slide * 42, slide * 12),
                                child: Transform.rotate(
                                  angle: -0.55,
                                  child: Container(
                                    width: 24,
                                    decoration: BoxDecoration(
                                      gradient: LinearGradient(
                                        begin: Alignment.centerLeft,
                                        end: Alignment.centerRight,
                                        colors: [
                                          Colors.transparent,
                                          Colors.white.withValues(alpha: 0.36),
                                          Colors.transparent,
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          );
                        },
                      ),

                    // Upper dome glass crescent highlight
                    Positioned(
                      top: 2,
                      left: 6,
                      right: 6,
                      height: 26,
                      child: IgnorePointer(
                        child: Container(
                          decoration: BoxDecoration(
                            borderRadius: const BorderRadius.vertical(
                              top: Radius.circular(28),
                              bottom: Radius.circular(14),
                            ),
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [
                                Colors.white.withValues(alpha: 0.56),
                                Colors.transparent,
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),

                    // Sparkle glint dot near top-left rim
                    Positioned(
                      top: 9,
                      left: 12,
                      child: IgnorePointer(
                        child: Container(
                          width: 6,
                          height: 6,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: Colors.white.withValues(alpha: 0.92),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.white.withValues(alpha: 0.85),
                                blurRadius: 5,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),

                    Icon(
                      widget.isRecording
                          ? Icons.stop_rounded
                          : Icons.mic_rounded,
                      size: 29,
                      color: Colors.white,
                      shadows: const [
                        Shadow(
                          color: Color(0x559A3412),
                          blurRadius: 6,
                          offset: Offset(0, 2),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
