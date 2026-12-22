import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Wraps an Arabic word tile and plays a crisp elastic bounce + sparkle flash
/// the exact moment [matched] transitions from `false` -> `true`.
class HafizWordBounceChip extends StatefulWidget {
  final bool matched;
  final Widget child;

  const HafizWordBounceChip({
    super.key,
    required this.matched,
    required this.child,
  });

  @override
  State<HafizWordBounceChip> createState() => _HafizWordBounceChipState();
}

class _HafizWordBounceChipState extends State<HafizWordBounceChip>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  late final Animation<double> _scale;
  late final Animation<double> _sparkle;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 520),
    );
    _scale = TweenSequence<double>([
      TweenSequenceItem(
        tween: Tween(begin: 1.0, end: 1.18)
            .chain(CurveTween(curve: Curves.easeOutCubic)),
        weight: 38,
      ),
      TweenSequenceItem(
        tween: Tween(begin: 1.18, end: 0.96)
            .chain(CurveTween(curve: Curves.easeInOut)),
        weight: 28,
      ),
      TweenSequenceItem(
        tween: Tween(begin: 0.96, end: 1.0)
            .chain(CurveTween(curve: Curves.easeOut)),
        weight: 34,
      ),
    ]).animate(_ctrl);
    _sparkle = CurvedAnimation(parent: _ctrl, curve: Curves.easeOutCubic);
  }

  @override
  void didUpdateWidget(covariant HafizWordBounceChip oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!oldWidget.matched && widget.matched) {
      _ctrl.forward(from: 0.0);
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _ctrl,
      builder: (_, child) {
        return Stack(
          clipBehavior: Clip.none,
          alignment: Alignment.center,
          children: [
            Transform.scale(
              scale: _ctrl.isAnimating ? _scale.value : 1.0,
              child: child,
            ),
            if (_ctrl.isAnimating)
              Positioned.fill(
                child: IgnorePointer(
                  child: CustomPaint(
                    painter: _WordSparklePainter(progress: _sparkle.value),
                  ),
                ),
              ),
          ],
        );
      },
      child: widget.child,
    );
  }
}

class _WordSparklePainter extends CustomPainter {
  final double progress;
  const _WordSparklePainter({required this.progress});

  @override
  void paint(Canvas canvas, Size size) {
    if (progress <= 0 || progress >= 1) return;
    final alpha = (1.0 - progress).clamp(0.0, 1.0);
    final center = Offset(size.width / 2, size.height / 2);
    final maxR = math.max(size.width, size.height) * 0.65;
    final colors = [
      const Color(0xFFF59E0B),
      const Color(0xFF10B981),
      const Color(0xFFFDE047),
      const Color(0xFF38BDF8),
    ];

    for (int i = 0; i < 6; i++) {
      final angle = (i * math.pi / 3) - math.pi / 6;
      final dist = maxR * (0.45 + progress * 0.72);
      final pos = Offset(
        center.dx + math.cos(angle) * dist,
        center.dy + math.sin(angle) * dist - progress * 8,
      );
      final paint = Paint()
        ..color = colors[i % colors.length].withValues(alpha: alpha);
      final r = (3.4 * (1.0 - progress * 0.5)).clamp(1.0, 4.0);
      canvas.drawCircle(pos, r, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _WordSparklePainter oldDelegate) =>
      oldDelegate.progress != progress;
}

/// Animated **Ayah Mastered Celebration Overlay** featuring:
/// - Custom vector Islamic 8-point star (Rub el Hizb) + glowing crescent + golden star emblem
/// - 60fps celebratory confetti shower
/// - Rotating warm Islamic praise + `+1 ⭐` reward badge
/// - 1-tap Next Ayah / Dismiss button
class HafizAyahCelebrationOverlay extends StatefulWidget {
  final int ayahNumber;
  final int? accuracyPercent;
  final int starsEarned;
  final bool isId;
  final bool hasNextAyah;
  final VoidCallback onContinue;
  final VoidCallback onDismiss;

  const HafizAyahCelebrationOverlay({
    super.key,
    required this.ayahNumber,
    this.accuracyPercent,
    this.starsEarned = 1,
    required this.isId,
    required this.hasNextAyah,
    required this.onContinue,
    required this.onDismiss,
  });

  @override
  State<HafizAyahCelebrationOverlay> createState() =>
      _HafizAyahCelebrationOverlayState();
}

class _HafizAyahCelebrationOverlayState
    extends State<HafizAyahCelebrationOverlay> with TickerProviderStateMixin {
  late final AnimationController _cardCtrl;
  late final AnimationController _confettiCtrl;
  late final Animation<double> _cardScale;

  static const _praisesId = [
    'MasyaAllah, Mumtaz! ✨',
    'Barakallahu Fiik! 🌟',
    'Hafalanmu Lancar! 🏆',
    'Ahsanta! Tepat Sekali! 🌙',
  ];
  static const _praisesEn = [
    'MashaAllah, Excellent! ✨',
    'Barakallahu Fiik! 🌟',
    'Fluent Recitation! 🏆',
    'Spot On! Keep Going! 🌙',
  ];

  @override
  void initState() {
    super.initState();
    _cardCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 520),
    );
    _cardScale = CurvedAnimation(
      parent: _cardCtrl,
      curve: Curves.elasticOut,
    );
    _confettiCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1900),
    );
    _cardCtrl.forward();
    _confettiCtrl.forward();
  }

  @override
  void dispose() {
    _cardCtrl.dispose();
    _confettiCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final praises = widget.isId ? _praisesId : _praisesEn;
    final praise = praises[widget.ayahNumber % praises.length];
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return GestureDetector(
      onTap: widget.onDismiss,
      child: Container(
        color: Colors.black.withValues(alpha: 0.42),
        child: Stack(
          alignment: Alignment.center,
          children: [
            // Full-overlay 60fps Confetti Burst
            Positioned.fill(
              child: IgnorePointer(
                child: AnimatedBuilder(
                  animation: _confettiCtrl,
                  builder: (_, __) => CustomPaint(
                    painter: _ConfettiBurstPainter(
                      progress: _confettiCtrl.value,
                      seed: widget.ayahNumber * 17 + 3,
                    ),
                  ),
                ),
              ),
            ),

            // Animated Islamic Emblem + Praise Card
            ScaleTransition(
              scale: _cardScale,
              child: GestureDetector(
                onTap: () {}, // Prevent tap-through on card body
                child: Container(
                  width: 295,
                  padding: const EdgeInsets.fromLTRB(20, 22, 20, 18),
                  decoration: BoxDecoration(
                    color: isDark ? const Color(0xFF0F242B) : Colors.white,
                    borderRadius: BorderRadius.circular(28),
                    border: Border.all(
                      color: const Color(0xFF10B981).withValues(alpha: 0.55),
                      width: 1.6,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: const Color(0xFF10B981).withValues(alpha: 0.28),
                        blurRadius: 28,
                        offset: const Offset(0, 10),
                      ),
                    ],
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // Custom Vector Illustration: Rub el Hizb + Crescent + Golden Star
                      SizedBox(
                        width: 96,
                        height: 96,
                        child: CustomPaint(
                          painter: _HafizEmblemPainter(isTrophy: false),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        praise,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: isDark ? Colors.white : const Color(0xFF064E3B),
                          fontSize: 18.5,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                      const SizedBox(height: 5),
                      Text(
                        widget.accuracyPercent != null
                            ? (widget.isId
                                ? 'Ayat ${widget.ayahNumber} terbaca benar (${widget.accuracyPercent}% AI)'
                                : 'Ayah ${widget.ayahNumber} verified (${widget.accuracyPercent}% AI)')
                            : (widget.isId
                                ? 'Ayat ${widget.ayahNumber} terbaca lengkap & tepat!'
                                : 'Ayah ${widget.ayahNumber} recited completely!'),
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: isDark
                              ? const Color(0xFF94A3B8)
                              : const Color(0xFF475569),
                          fontSize: 12.6,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFEF3C7),
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(
                            color: const Color(0xFFF59E0B).withValues(alpha: 0.55),
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.star_rounded,
                                color: Color(0xFFF59E0B), size: 18),
                            const SizedBox(width: 5),
                            Text(
                              '+${widget.starsEarned} ${widget.isId ? "Bintang Hafalan" : "Hifz Star"}',
                              style: const TextStyle(
                                color: Color(0xFFB45309),
                                fontSize: 12.2,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton(
                          style: FilledButton.styleFrom(
                            backgroundColor: const Color(0xFF10B981),
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(15),
                            ),
                          ),
                          onPressed: widget.onContinue,
                          child: Text(
                            widget.hasNextAyah
                                ? (widget.isId
                                    ? 'Lanjut Ayat Berikutnya →'
                                    : 'Next Ayah →')
                                : (widget.isId ? 'Lanjutkan →' : 'Continue →'),
                            style: const TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 13.5,
                            ),
                          ),
                        ),
                      ),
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

/// Animated **3-Star Golden Trophy Banner** displayed on the Results screen when score >= 70%.
class HafizResultsCelebrationBanner extends StatefulWidget {
  final int scorePercent;
  final bool isId;

  const HafizResultsCelebrationBanner({
    super.key,
    required this.scorePercent,
    required this.isId,
  });

  @override
  State<HafizResultsCelebrationBanner> createState() =>
      _HafizResultsCelebrationBannerState();
}

class _HafizResultsCelebrationBannerState
    extends State<HafizResultsCelebrationBanner> with TickerProviderStateMixin {
  late final AnimationController _starCtrl;
  late final AnimationController _confettiCtrl;

  int get _starCount {
    if (widget.scorePercent >= 90) return 3;
    if (widget.scorePercent >= 70) return 2;
    if (widget.scorePercent >= 45) return 1;
    return 0;
  }

  @override
  void initState() {
    super.initState();
    _starCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 950),
    )..forward();
    _confettiCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2200),
    )..forward();
  }

  @override
  void dispose() {
    _starCtrl.dispose();
    _confettiCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final stars = _starCount;
    return SizedBox(
      height: 112,
      child: Stack(
        alignment: Alignment.center,
        children: [
          if (stars >= 2)
            Positioned.fill(
              child: IgnorePointer(
                child: AnimatedBuilder(
                  animation: _confettiCtrl,
                  builder: (_, __) => CustomPaint(
                    painter: _ConfettiBurstPainter(
                      progress: _confettiCtrl.value,
                      seed: widget.scorePercent + 42,
                    ),
                  ),
                ),
              ),
            ),
          Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              SizedBox(
                width: 64,
                height: 64,
                child: CustomPaint(
                  painter: _HafizEmblemPainter(isTrophy: true),
                ),
              ),
              const SizedBox(height: 6),
              AnimatedBuilder(
                animation: _starCtrl,
                builder: (_, __) {
                  return Row(
                    mainAxisSize: MainAxisSize.min,
                    children: List.generate(3, (i) {
                      final earned = i < stars;
                      final start = i * 0.25;
                      final end = (start + 0.45).clamp(0.0, 1.0);
                      final t = Interval(start, end, curve: Curves.elasticOut)
                          .transform(_starCtrl.value);
                      return Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: Transform.scale(
                          scale: earned ? (0.4 + 0.6 * t) : 0.9,
                          child: Icon(
                            earned
                                ? Icons.star_rounded
                                : Icons.star_outline_rounded,
                            size: i == 1 ? 34 : 28,
                            color: earned
                                ? const Color(0xFFF59E0B)
                                : const Color(0xFF94A3B8).withValues(alpha: 0.4),
                          ),
                        ),
                      );
                    }),
                  );
                },
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Crisp vector painter for the Islamic 8-point star (Rub el Hizb) badge with
/// glowing emerald aura, golden crescent, and central star/trophy icon.
class _HafizEmblemPainter extends CustomPainter {
  final bool isTrophy;
  const _HafizEmblemPainter({required this.isTrophy});

  @override
  void paint(Canvas canvas, Size size) {
    final c = Offset(size.width / 2, size.height / 2);
    final r = math.min(size.width, size.height) * 0.46;

    // Soft glowing halo
    final halo = Paint()
      ..shader = RadialGradient(
        colors: [
          const Color(0xFF10B981).withValues(alpha: 0.28),
          const Color(0xFF10B981).withValues(alpha: 0.0),
        ],
      ).createShader(Rect.fromCircle(center: c, radius: r * 1.15));
    canvas.drawCircle(c, r * 1.15, halo);

    // Islamic 8-point Rub el Hizb (two overlapping rotated squares)
    final sqSize = r * 1.24;
    final fillGrad = Paint()
      ..shader = LinearGradient(
        colors: isTrophy
            ? const [Color(0xFFFBBF24), Color(0xFFD97706)]
            : const [Color(0xFF34D399), Color(0xFF059669)],
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
      ).createShader(Rect.fromCircle(center: c, radius: r));
    final borderPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0
      ..color = const Color(0xFFFDE68A);

    for (final angle in [0.0, math.pi / 4]) {
      canvas.save();
      canvas.translate(c.dx, c.dy);
      canvas.rotate(angle);
      final rr = RRect.fromRectAndRadius(
        Rect.fromCenter(center: Offset.zero, width: sqSize, height: sqSize),
        Radius.circular(r * 0.16),
      );
      canvas.drawRRect(rr, fillGrad);
      canvas.drawRRect(rr, borderPaint);
      canvas.restore();
    }

    // Inner bright circle
    canvas.drawCircle(
      c,
      r * 0.56,
      Paint()
        ..color = isTrophy ? const Color(0xFFFFFBEB) : const Color(0xFFECFDF5),
    );

    // Center golden 5-point star
    final starPath = Path();
    final outerR = r * 0.36;
    final innerR = r * 0.16;
    for (int i = 0; i < 10; i++) {
      final rad = i.isEven ? outerR : innerR;
      final a = -math.pi / 2 + i * math.pi / 5;
      final p = Offset(c.dx + math.cos(a) * rad, c.dy + math.sin(a) * rad);
      if (i == 0) {
        starPath.moveTo(p.dx, p.dy);
      } else {
        starPath.lineTo(p.dx, p.dy);
      }
    }
    starPath.close();
    canvas.drawPath(
      starPath,
      Paint()..color = const Color(0xFFF59E0B),
    );
  }

  @override
  bool shouldRepaint(covariant _HafizEmblemPainter oldDelegate) =>
      oldDelegate.isTrophy != isTrophy;
}

class _ConfettiBurstPainter extends CustomPainter {
  final double progress;
  final int seed;

  const _ConfettiBurstPainter({
    required this.progress,
    required this.seed,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (progress <= 0 || progress >= 1) return;
    final rng = math.Random(seed);
    final origin = Offset(size.width / 2, size.height * 0.42);
    final colors = const [
      Color(0xFF10B981),
      Color(0xFFF59E0B),
      Color(0xFF0EA5E9),
      Color(0xFFFDE047),
      Color(0xFFA855F7),
      Color(0xFFFB7185),
    ];
    final alpha = progress > 0.72
        ? ((1.0 - progress) / 0.28).clamp(0.0, 1.0)
        : 1.0;

    for (int i = 0; i < 34; i++) {
      final angle = rng.nextDouble() * 2 * math.pi;
      final speed = 70.0 + rng.nextDouble() * 195.0;
      final gravity = 210.0 + rng.nextDouble() * 110.0;
      final t = progress;
      final dx = math.cos(angle) * speed * t;
      final dy = math.sin(angle) * speed * t + 0.5 * gravity * t * t;
      final pos = Offset(origin.dx + dx, origin.dy + dy);
      final spin = rng.nextDouble() * 6.0 * t;
      final w = 5.0 + rng.nextDouble() * 5.0;
      final h = 3.5 + rng.nextDouble() * 3.5;

      canvas.save();
      canvas.translate(pos.dx, pos.dy);
      canvas.rotate(spin);
      final paint = Paint()
        ..color = colors[i % colors.length].withValues(alpha: alpha);
      if (i % 3 == 0) {
        canvas.drawCircle(Offset.zero, w * 0.42, paint);
      } else {
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(center: Offset.zero, width: w, height: h),
            const Radius.circular(1.5),
          ),
          paint,
        );
      }
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant _ConfettiBurstPainter oldDelegate) =>
      oldDelegate.progress != progress;
}
