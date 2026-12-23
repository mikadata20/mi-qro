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
    return MouseRegion(
      cursor: widget.onTap != null
          ? SystemMouseCursors.click
          : MouseCursor.defer,
      child: GestureDetector(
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

/// Hero Banner ("Mi-Qro • Quran Digital • Audio • AI") rendering the custom
/// high-resolution glowing emerald-gold banner artwork with interactive zones
/// for Mushaf, AI Voice Detection, Voice Analyzer, Machine Learning, Hafalan,
/// Terjemahan, Ngaji Bersama, and Settings gear.
class HeroMosqueBanner extends StatelessWidget {
  final HomePalette p;
  final String title;
  final String subtitle;
  final String? liveBadgeText;
  final VoidCallback onTap;
  final VoidCallback? onOpenMushaf;
  final VoidCallback? onOpenHafalan;
  final VoidCallback? onOpenTerjemahan;
  final VoidCallback? onOpenVoiceSearch;
  final VoidCallback? onOpenTajweed;
  final VoidCallback? onOpenMaqamStudio;
  final VoidCallback? onOpenSettings;

  const HeroMosqueBanner({
    super.key,
    required this.p,
    required this.title,
    required this.subtitle,
    this.liveBadgeText,
    required this.onTap,
    this.onOpenMushaf,
    this.onOpenHafalan,
    this.onOpenTerjemahan,
    this.onOpenVoiceSearch,
    this.onOpenTajweed,
    this.onOpenMaqamStudio,
    this.onOpenSettings,
  });

  void _handleZoneTap(Offset localPos, Size size) {
    if (size.width <= 0 || size.height <= 0) {
      onTap();
      return;
    }
    final double fx = (localPos.dx / size.width).clamp(0.0, 1.0);
    final double fy = (localPos.dy / size.height).clamp(0.0, 1.0);

    // Far-right circular Settings gear button
    if (fx >= 0.925 && onOpenSettings != null) {
      onOpenSettings!();
      return;
    }

    // Bottom quick-pill strip (Mushaf Digital | Hafalan & Murojaah | Terjemahan | Ngaji Bersama)
    if (fy >= 0.68 && fx >= 0.52 && fx < 0.93) {
      if (fx < 0.63) {
        (onOpenMushaf ?? onTap)();
      } else if (fx < 0.75) {
        (onOpenHafalan ?? onTap)();
      } else if (fx < 0.84) {
        (onOpenTerjemahan ?? onTap)();
      } else {
        onTap();
      }
      return;
    }

    // Upper-right AI feature cards (AI Voice Detection | Voice Analyzer | AI Machine Learning)
    if (fy < 0.68 && fx >= 0.54 && fx < 0.925) {
      if (fx < 0.64) {
        (onOpenVoiceSearch ?? onOpenMushaf ?? onTap)();
      } else if (fx < 0.77) {
        (onOpenTajweed ?? onOpenMushaf ?? onTap)();
      } else {
        (onOpenMaqamStudio ?? onOpenTajweed ?? onTap)();
      }
      return;
    }

    // Left Mi-Qro brand + glowing Quran on rehal
    (onOpenMushaf ?? onTap)();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final double width = constraints.maxWidth.isFinite
            ? constraints.maxWidth
            : MediaQuery.sizeOf(context).width - 32;
        final double height = width * (185.0 / 1024.0);
        final double radius = (height * 0.24).clamp(14.0, 32.0);

        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapUp: (details) {
            HapticFeedback.selectionClick();
            _handleZoneTap(details.localPosition, Size(width, height));
          },
          child: Container(
            width: width,
            height: height,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(radius),
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFF10B981)
                      .withValues(alpha: p.isDark ? 0.34 : 0.22),
                  blurRadius: 20,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
            child: Stack(
              fit: StackFit.expand,
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(radius),
                  child: Image.asset(
                    'assets/icon/miqro_home_banner.png',
                    width: width,
                    height: height,
                    fit: BoxFit.fill,
                    filterQuality: FilterQuality.high,
                    semanticLabel:
                        'Mi-Qro Quran Digital Audio AI Banner',
                    errorBuilder: (_, __, ___) => Container(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(radius),
                        gradient: const LinearGradient(
                          colors: [
                            Color(0xFF10B981),
                            Color(0xFF047857),
                            Color(0xFF064E3B),
                          ],
                        ),
                      ),
                      alignment: Alignment.centerLeft,
                      padding: const EdgeInsets.symmetric(horizontal: 18),
                      child: Text(
                        title,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ),
                ),
                if (liveBadgeText != null)
                  Positioned(
                    top: 6,
                    left: 14,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 2.5,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFF022C22).withValues(alpha: 0.85),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                          color:
                              const Color(0xFF86EFAC).withValues(alpha: 0.75),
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
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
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
  final IconData icon;
  final Widget? customIcon;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  const HomeShinyOrangeMicButton({
    super.key,
    required this.isDark,
    required this.isRecording,
    required this.tooltip,
    this.icon = Icons.menu_book_rounded,
    this.customIcon,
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

                    widget.customIcon ??
                        Icon(
                          widget.icon,
                          size: 28,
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

/// Crisp custom vector Sujud (prostration in prayer) icon for the Mi-Pray
/// glowing center button.
class SujudIcon extends StatelessWidget {
  final double size;
  final Color color;
  final bool showShadow;

  const SujudIcon({
    super.key,
    this.size = 32,
    this.color = Colors.white,
    this.showShadow = true,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _SujudIconPainter(color: color, showShadow: showShadow),
      ),
    );
  }
}

class _SujudIconPainter extends CustomPainter {
  final Color color;
  final bool showShadow;

  const _SujudIconPainter({
    required this.color,
    required this.showShadow,
  });

  void _paintGlyph(Canvas canvas, Size size, Color paintColor, {bool isShadow = false}) {
    final double w = size.width;
    final double h = size.height;

    final Paint fillPaint = Paint()
      ..color = paintColor
      ..style = PaintingStyle.fill
      ..isAntiAlias = true;
    if (isShadow) {
      fillPaint.maskFilter = const MaskFilter.blur(BlurStyle.normal, 2.2);
    }

    final Paint strokePaint = Paint()
      ..color = paintColor
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..isAntiAlias = true;
    if (isShadow) {
      strokePaint.maskFilter = const MaskFilter.blur(BlurStyle.normal, 2.2);
    }

    // 1. Subtle sajadah / ground line beneath prostrating silhouette
    strokePaint.strokeWidth = w * 0.068;
    canvas.drawLine(
      Offset(w * 0.09, h * 0.83),
      Offset(w * 0.91, h * 0.83),
      strokePaint,
    );

    // 2. Lower leg (toes -> knee on mat) & raised thigh (knee -> hip)
    strokePaint.strokeWidth = w * 0.125;
    final Path legPath = Path()
      ..moveTo(w * 0.16, h * 0.72)
      ..lineTo(w * 0.34, h * 0.72)
      ..lineTo(w * 0.38, h * 0.36);
    canvas.drawPath(legPath, strokePaint);

    // 3. Arched torso / back from hip curving smoothly down to shoulder
    final Path backPath = Path()
      ..moveTo(w * 0.38, h * 0.35)
      ..quadraticBezierTo(w * 0.52, h * 0.30, w * 0.64, h * 0.53);
    strokePaint.strokeWidth = w * 0.175;
    canvas.drawPath(backPath, strokePaint);

    // 4. Arm bent down to palm resting on mat beside forehead
    final Path armPath = Path()
      ..moveTo(w * 0.62, h * 0.56)
      ..lineTo(w * 0.56, h * 0.68)
      ..lineTo(w * 0.68, h * 0.72);
    strokePaint.strokeWidth = w * 0.095;
    canvas.drawPath(armPath, strokePaint);

    // 5. Head bowed resting on the sajadah
    canvas.drawCircle(
      Offset(w * 0.80, h * 0.65),
      w * 0.115,
      fillPaint,
    );
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (showShadow) {
      canvas.save();
      canvas.translate(0, 1.6);
      _paintGlyph(canvas, size, const Color(0x559A3412), isShadow: true);
      canvas.restore();
    }
    _paintGlyph(canvas, size, color);
  }

  @override
  bool shouldRepaint(covariant _SujudIconPainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.showShadow != showShadow;
}
