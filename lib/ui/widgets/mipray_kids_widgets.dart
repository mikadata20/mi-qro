import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/app_state.dart';
import '../../core/prayer_flow_models.dart';
import '../../core/prayer_schedule_service.dart';
import '../home/home_visuals.dart';
import 'hafiz_kids_ui.dart';

/// Dynamic 5-Waktu Living Sky Backdrop for **Mi-Pray Kids Mode ("Toybox Glossy")**.
///
/// Smoothly adapts pastel sky tones, celestial bodies (rising sun, midday sun,
/// golden clouds, twilight crescent, starry sky) to the active [PrayerSlotKind]
/// while always keeping high readability for [KidsToyboxTheme.inkDark] text.
class MiPrayKidsSkyBackdrop extends StatefulWidget {
  final PrayerSlotKind slot;
  final Widget child;
  final bool animate;

  const MiPrayKidsSkyBackdrop({
    super.key,
    required this.slot,
    required this.child,
    this.animate = true,
  });

  /// Returns a 3-stop pastel Toybox sky gradient tailored to [slot].
  static List<Color> gradientForSlot(PrayerSlotKind slot) {
    switch (slot) {
      case PrayerSlotKind.subuh:
        return const [
          Color(0xFFFDE2E4), // Soft Dawn Rose
          Color(0xFFFEF3C7), // Peach Horizon
          Color(0xFFE0F2FE), // Fresh Morning Sky
        ];
      case PrayerSlotKind.dzuhur:
        return const [
          KidsToyboxTheme.skyTop,
          KidsToyboxTheme.skyMid,
          KidsToyboxTheme.skyBottom,
        ];
      case PrayerSlotKind.ashar:
        return const [
          Color(0xFFFEF3C7), // Warm Afternoon Gold
          Color(0xFFFFF7ED), // Soft Apricot
          Color(0xFFE0F7FA), // Crisp Mint Sky
        ];
      case PrayerSlotKind.maghrib:
        return const [
          Color(0xFFFFE4E6), // Coral Dusk
          Color(0xFFFDE68A), // Sunset Glow
          Color(0xFFE0E7FF), // Pastel Lavender
        ];
      case PrayerSlotKind.isya:
      case PrayerSlotKind.sunnah:
      case PrayerSlotKind.custom:
        return const [
          Color(0xFFDBEAFE), // Cozy Starry Pastel Blue
          Color(0xFFE0E7FF), // Soft Indigo Mist
          Color(0xFFF3E8FF), // Dreamy Lilac
        ];
    }
  }

  @override
  State<MiPrayKidsSkyBackdrop> createState() => _MiPrayKidsSkyBackdropState();
}

class _MiPrayKidsSkyBackdropState extends State<MiPrayKidsSkyBackdrop>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 14),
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
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: MiPrayKidsSkyBackdrop.gradientForSlot(widget.slot),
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
                  painter: _MiPraySkyPainter(
                    slot: widget.slot,
                    phase: _ctrl.value,
                  ),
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

class _MiPraySkyPainter extends CustomPainter {
  final PrayerSlotKind slot;
  final double phase;

  const _MiPraySkyPainter({required this.slot, required this.phase});

  @override
  void paint(Canvas canvas, Size size) {
    final double t = phase * math.pi * 2;
    final bool isNightish =
        slot == PrayerSlotKind.maghrib || slot == PrayerSlotKind.isya;

    // Celestial orb (Sun for Subuh/Dzuhur/Ashar, Crescent Moon for Maghrib/Isya)
    final Offset celestialCenter = Offset(size.width * 0.86, 62);
    if (isNightish) {
      // Soft moonlight halo
      canvas.drawCircle(
        celestialCenter,
        34,
        Paint()..color = const Color(0xFFFDE68A).withValues(alpha: 0.25),
      );
      // Crescent moon
      final moonPath = Path()
        ..addOval(Rect.fromCircle(center: celestialCenter, radius: 18));
      final cutout = Path()
        ..addOval(Rect.fromCircle(
          center: celestialCenter + const Offset(7, -5),
          radius: 15,
        ));
      final crescent = Path.combine(PathOperation.difference, moonPath, cutout);
      canvas.drawPath(
        crescent,
        Paint()..color = const Color(0xFFF59E0B).withValues(alpha: 0.85),
      );
    } else {
      final Color sunCol = slot == PrayerSlotKind.subuh
          ? const Color(0xFFFB923C)
          : const Color(0xFFFACC15);
      canvas.drawCircle(
        celestialCenter,
        34 + math.sin(t * 2) * 3,
        Paint()..color = sunCol.withValues(alpha: 0.18),
      );
      canvas.drawCircle(
        celestialCenter,
        20,
        Paint()..color = sunCol.withValues(alpha: 0.65),
      );
    }

    // Floating fluffy pastel clouds
    final cloudPaint = Paint()
      ..color = Colors.white.withValues(alpha: isNightish ? 0.45 : 0.70)
      ..style = PaintingStyle.fill;

    void drawCloud(double cx, double cy, double scale) {
      final dx = math.sin(t + cy * 0.015) * 9.0;
      final c = Offset(cx + dx, cy);
      canvas.drawCircle(c, 20 * scale, cloudPaint);
      canvas.drawCircle(
          c + Offset(-16 * scale, 5 * scale), 14 * scale, cloudPaint);
      canvas.drawCircle(
          c + Offset(16 * scale, 4 * scale), 15 * scale, cloudPaint);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(
            center: c + Offset(0, 9 * scale),
            width: 48 * scale,
            height: 16 * scale,
          ),
          Radius.circular(9 * scale),
        ),
        cloudPaint,
      );
    }

    drawCloud(size.width * 0.15, 68, 0.92);
    drawCloud(size.width * 0.78, 134, 0.80);
    drawCloud(size.width * 0.12, size.height * 0.66, 0.85);
    drawCloud(size.width * 0.88, size.height * 0.82, 0.90);

    // Twinkling stars
    final List<(double x, double y, Color col, double r)> sparkles = [
      (0.08, 0.14, const Color(0xFFFBBF24), 5.0),
      (0.72, 0.08, const Color(0xFFF59E0B), 4.5),
      (0.32, 0.10, const Color(0xFF38BDF8), 4.0),
      (0.92, 0.24, const Color(0xFFF472B6), 4.5),
      (0.06, 0.46, const Color(0xFF34D399), 4.5),
      (0.93, 0.56, const Color(0xFFFBBF24), 5.0),
      (0.20, 0.88, const Color(0xFFA78BFA), 4.5),
    ];

    for (int i = 0; i < sparkles.length; i++) {
      final s = sparkles[i];
      final pulse = 0.60 + 0.40 * math.sin(t * 2 + i * 1.15);
      final center = Offset(size.width * s.$1, size.height * s.$2);
      final p = Paint()
        ..color = s.$3.withValues(alpha: (isNightish ? 0.65 : 0.42) * pulse)
        ..style = PaintingStyle.fill;
      _drawStar(canvas, center, s.$4 * (0.85 + 0.3 * pulse), p);
    }
  }

  void _drawStar(Canvas canvas, Offset c, double r, Paint paint) {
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
  bool shouldRepaint(covariant _MiPraySkyPainter oldDelegate) =>
      oldDelegate.slot != slot || oldDelegate.phase != phase;
}

/// Compact 1-tap `Kids / Pro` Toybox 3D mode switcher pill for Mi-Pray screens.
class MiPrayKidsModePill extends StatelessWidget {
  final bool isKids;
  final VoidCallback? onTap;

  const MiPrayKidsModePill({
    super.key,
    required this.isKids,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Kids3DButton(
      key: const ValueKey('mipray_kids_mode_switch_btn'),
      palette: isKids ? KidsToyboxTheme.gold : KidsToyboxTheme.sky,
      borderRadius: 999,
      depth: 2.5,
      showSparkle: isKids,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      onTap: onTap ?? () => unawaited(KidsModeSwitchSheet.show(context)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            isKids
                ? Icons.sports_esports_rounded
                : Icons.workspace_premium_rounded,
            size: 14,
            color: isKids ? const Color(0xFF78350F) : Colors.white,
          ),
          const SizedBox(width: 4),
          Text(
            isKids ? 'Kids' : 'Pro',
            style: TextStyle(
              color: isKids ? const Color(0xFF78350F) : Colors.white,
              fontSize: 11.5,
              fontWeight: FontWeight.w900,
            ),
          ),
        ],
      ),
    );
  }
}

/// Interactive **Daily 5-Waktu Star Sticker Board** backed by
/// [PrayerScheduleService.instance.completedTodayNotifier].
///
/// Checking off a prayer slot awards `+25 XP` (plus a `+50 XP` bonus on 5/5!).
class MiPrayKidsStickerBoard extends StatelessWidget {
  final PrayerScheduleSnapshot snapshot;
  final bool isId;

  const MiPrayKidsStickerBoard({
    super.key,
    required this.snapshot,
    required this.isId,
  });

  static const List<PrayerSlotKind> _fiveSlots = [
    PrayerSlotKind.subuh,
    PrayerSlotKind.dzuhur,
    PrayerSlotKind.ashar,
    PrayerSlotKind.maghrib,
    PrayerSlotKind.isya,
  ];

  @override
  Widget build(BuildContext context) {
    final svc = PrayerScheduleService.instance;
    return ValueListenableBuilder<Set<PrayerSlotKind>>(
      valueListenable: svc.completedTodayNotifier,
      builder: (context, doneSet, _) {
        final int doneCount =
            _fiveSlots.where((s) => doneSet.contains(s)).length;
        final double progress = doneCount / 5.0;

        return KidsDashedCard(
          key: const ValueKey('mipray_kids_sticker_board'),
          backgroundColor: KidsToyboxTheme.parchment,
          borderColor: const Color(0xFFF59E0B),
          outerBorderColor: const Color(0xFFFDE68A),
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Icon(
                    Icons.stars_rounded,
                    color: Color(0xFFF59E0B),
                    size: 20,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      isId
                          ? 'Stiker Sholat 5 Waktu Hari Ini'
                          : "Today's 5-Prayer Star Board",
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontFamily: 'cairo',
                        color: KidsToyboxTheme.inkDark,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                    decoration: BoxDecoration(
                      color: doneCount == 5
                          ? const Color(0xFFDCFCE7)
                          : const Color(0xFFFEF3C7),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      doneCount == 5
                          ? (isId ? '5/5 Penuh 🏆' : '5/5 Full 🏆')
                          : '$doneCount/5 ⭐',
                      style: TextStyle(
                        color: doneCount == 5
                            ? const Color(0xFF15803D)
                            : const Color(0xFFB45309),
                        fontSize: 11,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              KidsStarProgressBar(
                progress: progress,
                height: 9,
                colors: doneCount == 5
                    ? const [Color(0xFF22C55E), Color(0xFF10B981)]
                    : const [
                        Color(0xFF38BDF8),
                        Color(0xFF34D399),
                        Color(0xFFFACC15),
                      ],
              ),
              const SizedBox(height: 8),
              Row(
                children: _fiveSlots.map((slot) {
                  final bool isDone = doneSet.contains(slot);
                  final bool isNext = snapshot.nextSlot == slot;
                  final String hm =
                      PrayerScheduleSnapshot.formatHm(snapshot.timeForSlot(slot));
                  return Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 2.5),
                      child: GestureDetector(
                        key: ValueKey('mipray_kids_sticker_${slot.name}'),
                        onTap: () => _onTapSlot(context, slot, isDone, doneCount),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 220),
                          curve: Curves.easeOutBack,
                          padding: const EdgeInsets.symmetric(
                            vertical: 8,
                            horizontal: 3,
                          ),
                          decoration: BoxDecoration(
                            gradient: isDone
                                ? const LinearGradient(
                                    colors: [
                                      Color(0xFFFEF08A),
                                      Color(0xFFFDE047),
                                    ],
                                    begin: Alignment.topCenter,
                                    end: Alignment.bottomCenter,
                                  )
                                : null,
                            color: isDone
                                ? null
                                : (isNext
                                    ? const Color(0xFFE0F2FE)
                                    : Colors.white),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: isDone
                                  ? const Color(0xFFF59E0B)
                                  : (isNext
                                      ? const Color(0xFF38BDF8)
                                      : const Color(0xFFE2E8F0)),
                              width: isDone || isNext ? 1.8 : 1.2,
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: (isDone
                                        ? const Color(0xFFD97706)
                                        : const Color(0xFF94A3B8))
                                    .withValues(alpha: 0.22),
                                offset: const Offset(0, 2.5),
                                blurRadius: 0,
                              ),
                            ],
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              AnimatedScale(
                                scale: isDone ? 1.15 : 1.0,
                                duration: const Duration(milliseconds: 240),
                                curve: Curves.easeOutBack,
                                child: Icon(
                                  isDone
                                      ? Icons.star_rounded
                                      : Icons.star_outline_rounded,
                                  size: 22,
                                  color: isDone
                                      ? const Color(0xFFD97706)
                                      : (isNext
                                          ? const Color(0xFF0284C7)
                                          : const Color(0xFF94A3B8)),
                                ),
                              ),
                              const SizedBox(height: 3),
                              Text(
                                slot.label(isId: isId),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontFamily: 'cairo',
                                  fontSize: 10,
                                  fontWeight: FontWeight.w900,
                                  color: isDone
                                      ? const Color(0xFF78350F)
                                      : KidsToyboxTheme.inkDark,
                                ),
                              ),
                              Text(
                                hm,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontFamily: 'cairo',
                                  fontSize: 9.5,
                                  fontWeight: FontWeight.w700,
                                  color: isDone
                                      ? const Color(0xFF92400E)
                                      : KidsToyboxTheme.inkMuted,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  );
                }).toList(),
              ),
              const SizedBox(height: 6),
              Text(
                isId
                    ? 'Ketuk bintang setelah selesai sholat untuk klaim +25 XP!'
                    : 'Tap a star after finishing prayer to claim +25 XP!',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: KidsToyboxTheme.inkMuted,
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  void _onTapSlot(
    BuildContext context,
    PrayerSlotKind slot,
    bool wasDone,
    int previousDoneCount,
  ) {
    HapticFeedback.lightImpact();
    unawaited(PrayerScheduleService.instance.toggleSlotCompleted(slot));
    if (!wasDone) {
      final bool hitsFullFive = previousDoneCount + 1 >= 5;
      final int xp = hitsFullFive ? 75 : 25;
      unawaited(
        AppState.instance.awardKidsProgress(
          xp: xp,
          coins: hitsFullFive ? 30 : 10,
          streakDelta: 1,
        ),
      );
      final messenger = ScaffoldMessenger.maybeOf(context);
      if (messenger != null) {
        messenger.hideCurrentSnackBar();
        messenger.showSnackBar(
          SnackBar(
            behavior: SnackBarBehavior.floating,
            duration: const Duration(seconds: 2),
            backgroundColor: hitsFullFive
                ? const Color(0xFF15803D)
                : const Color(0xFF0284C7),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
            content: Text(
              hitsFullFive
                  ? (isId
                      ? 'MasyaAllah! 5/5 Sholat Penuh Hari Ini! +75 XP 🏆'
                      : 'MashaAllah! All 5 Prayers Completed Today! +75 XP 🏆')
                  : (isId
                      ? 'Hebat! Sholat ${slot.label(isId: true)} selesai! +25 XP ⭐'
                      : 'Great job! ${slot.label(isId: false)} completed! +25 XP ⭐'),
              style: const TextStyle(
                fontWeight: FontWeight.w800,
                color: Colors.white,
              ),
            ),
          ),
        );
      }
    }
  }
}

/// Glossy Toybox 3D menu card for Mi-Pray Kids Home.
class MiPrayKidsFeatureCard extends StatefulWidget {
  final IconData icon;
  final (Color top, Color bottom, Color lip) palette;
  final String title;
  final String subtitle;
  final String? badge;
  final bool compact;
  final VoidCallback onTap;

  const MiPrayKidsFeatureCard({
    super.key,
    required this.icon,
    required this.palette,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.badge,
    this.compact = false,
  });

  @override
  State<MiPrayKidsFeatureCard> createState() => _MiPrayKidsFeatureCardState();
}

class _MiPrayKidsFeatureCardState extends State<MiPrayKidsFeatureCard> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final double depth = 4.0;
    final double offsetY = _pressed ? 2.6 : 0.0;

    return GestureDetector(
      onTapDown: (_) => setState(() => _pressed = true),
      onTapUp: (_) {
        setState(() => _pressed = false);
        HapticFeedback.lightImpact();
        widget.onTap();
      },
      onTapCancel: () => setState(() => _pressed = false),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 90),
        transform: Matrix4.translationValues(0, offsetY, 0),
        margin: EdgeInsets.only(bottom: depth - offsetY),
        padding: EdgeInsets.all(widget.compact ? 12 : 14),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.96),
          borderRadius: BorderRadius.circular(22),
          border: Border.all(
            color: widget.palette.$1.withValues(alpha: 0.65),
            width: 1.8,
          ),
          boxShadow: [
            BoxShadow(
              color: widget.palette.$3.withValues(alpha: 0.30),
              offset: Offset(0, depth - offsetY),
              blurRadius: 0,
            ),
            BoxShadow(
              color: widget.palette.$2.withValues(alpha: 0.14),
              offset: const Offset(0, 6),
              blurRadius: 12,
            ),
          ],
        ),
        child: widget.compact ? _buildCompact() : _buildWide(),
      ),
    );
  }

  Widget _iconBadge() {
    return Container(
      width: widget.compact ? 42 : 48,
      height: widget.compact ? 42 : 48,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [widget.palette.$1, widget.palette.$2],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(15),
        boxShadow: [
          BoxShadow(
            color: widget.palette.$3.withValues(alpha: 0.38),
            offset: const Offset(0, 3),
            blurRadius: 0,
          ),
        ],
      ),
      child: Icon(
        widget.icon,
        color: Colors.white,
        size: widget.compact ? 22 : 26,
      ),
    );
  }

  Widget _badgeChip() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: widget.palette.$1.withValues(alpha: 0.22),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        widget.badge!,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          color: widget.palette.$3,
          fontSize: 9.5,
          fontWeight: FontWeight.w900,
        ),
      ),
    );
  }

  Widget _buildWide() {
    return Row(
      children: [
        _iconBadge(),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      widget.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontFamily: 'cairo',
                        color: KidsToyboxTheme.inkDark,
                        fontSize: 15,
                        fontWeight: FontWeight.w900,
                        height: 1.15,
                      ),
                    ),
                  ),
                  if (widget.badge != null) ...[
                    const SizedBox(width: 6),
                    _badgeChip(),
                  ],
                ],
              ),
              const SizedBox(height: 3),
              Text(
                widget.subtitle,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontFamily: 'cairo',
                  color: KidsToyboxTheme.inkMuted,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  height: 1.25,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 6),
        Icon(
          Icons.chevron_right_rounded,
          color: widget.palette.$2,
          size: 22,
        ),
      ],
    );
  }

  Widget _buildCompact() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            _iconBadge(),
            const Spacer(),
            if (widget.badge != null) Flexible(child: _badgeChip()),
          ],
        ),
        const Spacer(),
        Text(
          widget.title,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            fontFamily: 'cairo',
            color: KidsToyboxTheme.inkDark,
            fontSize: 13.8,
            fontWeight: FontWeight.w900,
            height: 1.15,
          ),
        ),
        const SizedBox(height: 3),
        Text(
          widget.subtitle,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            fontFamily: 'cairo',
            color: KidsToyboxTheme.inkMuted,
            fontSize: 10.8,
            fontWeight: FontWeight.w600,
            height: 1.25,
          ),
        ),
      ],
    );
  }
}

/// Toybox Glossy Bottom Navigation Dock for Mi-Pray Kids Home with raised
/// glowing 3D Sujud orb button in the center.
class MiPrayKidsBottomDock extends StatelessWidget {
  final bool isId;
  final VoidCallback onOpenDzikir;
  final VoidCallback onOpenSajadah;
  final VoidCallback onOpenPrayerMode;
  final VoidCallback onOpenImamSetup;
  final VoidCallback onOpenPanduan;
  final VoidCallback onOpenSettings;

  const MiPrayKidsBottomDock({
    super.key,
    required this.isId,
    required this.onOpenDzikir,
    required this.onOpenSajadah,
    required this.onOpenPrayerMode,
    required this.onOpenImamSetup,
    required this.onOpenPanduan,
    required this.onOpenSettings,
  });

  @override
  Widget build(BuildContext context) {
    final safeBottom = MediaQuery.paddingOf(context).bottom;

    Widget buildKidsNavTile({
      required IconData icon,
      required String label,
      required Color bg,
      required Color fg,
      required VoidCallback onTap,
    }) {
      return Expanded(
        child: HomeTapScale(
          borderRadius: BorderRadius.circular(18),
          onTap: () {
            HapticFeedback.selectionClick();
            onTap();
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 2, horizontal: 2),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 30,
                  height: 26,
                  decoration: BoxDecoration(
                    color: bg,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(icon, size: 17, color: fg),
                ),
                const SizedBox(height: 2),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: KidsToyboxTheme.inkDark,
                    fontSize: 9.5,
                    fontWeight: FontWeight.w800,
                    height: 1.05,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Padding(
      padding: EdgeInsets.fromLTRB(
        14,
        0,
        14,
        safeBottom > 0 ? safeBottom + 6 : 12,
      ),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 580),
          child: SizedBox(
            height: 88,
            child: Stack(
              clipBehavior: Clip.none,
              alignment: Alignment.bottomCenter,
              children: [
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: Container(
                    height: 66,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.97),
                      borderRadius: BorderRadius.circular(32),
                      border: Border.all(
                        color: const Color(0xFFBAE6FD),
                        width: 1.8,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: const Color(0xFF0284C7).withValues(alpha: 0.16),
                          blurRadius: 18,
                          offset: const Offset(0, 6),
                        ),
                      ],
                    ),
                    child: Row(
                      children: [
                        buildKidsNavTile(
                          icon: Icons.bubble_chart_rounded,
                          label: isId ? 'Tasbih' : 'Dhikr',
                          bg: const Color(0xFFFCE7F3),
                          fg: const Color(0xFFDB2777),
                          onTap: onOpenDzikir,
                        ),
                        buildKidsNavTile(
                          icon: Icons.explore_rounded,
                          label: isId ? 'Kiblat' : 'Qibla',
                          bg: const Color(0xFFE0F2FE),
                          fg: const Color(0xFF0284C7),
                          onTap: onOpenSajadah,
                        ),
                        const SizedBox(width: 76),
                        buildKidsNavTile(
                          icon: Icons.menu_book_rounded,
                          label: isId ? 'Belajar' : 'Tutor',
                          bg: const Color(0xFFFEF3C7),
                          fg: const Color(0xFFD97706),
                          onTap: onOpenPanduan,
                        ),
                        buildKidsNavTile(
                          icon: Icons.tune_rounded,
                          label: isId ? 'Atur' : 'Setup',
                          bg: const Color(0xFFEDE9FE),
                          fg: const Color(0xFF7C3AED),
                          onTap: onOpenSettings,
                        ),
                      ],
                    ),
                  ),
                ),
                Positioned(
                  top: 0,
                  child: HomeShinyOrangeMicButton(
                    key: const ValueKey('mipray_center_sholat_button'),
                    isDark: false,
                    isRecording: false,
                    customIcon: const SujudIcon(
                      size: 32,
                      color: Colors.white,
                    ),
                    tooltip: isId
                        ? 'Ayo Sholat! (Tahan: Atur Rakaat Anak)'
                        : 'Start Prayer Mode (Hold: Setup)',
                    onTap: onOpenPrayerMode,
                    onLongPress: onOpenImamSetup,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Tactile Pop-It 3D Tasbih Bubble Orb for Mi-Pray Kids Mode!
///
/// Preserves the canonical `ValueKey('sajadah_tasbih_tap_btn')` and
/// `ValueKey('sajadah_tasbih_count')` keys for seamless test & Pro parity.
class MiPrayKidsTasbihOrb extends StatelessWidget {
  final int count;
  final int target;
  final bool doneTarget;
  final bool isBlinking;
  final bool voiceActive;
  final bool voiceSpeaking;
  final bool isId;
  final VoidCallback onTap;

  const MiPrayKidsTasbihOrb({
    super.key,
    required this.count,
    required this.target,
    required this.doneTarget,
    required this.isBlinking,
    required this.voiceActive,
    required this.voiceSpeaking,
    required this.isId,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final double progress = (count / math.max(1, target)).clamp(0.0, 1.0);
    final List<Color> orbGrad = doneTarget
        ? const [Color(0xFFFDE047), Color(0xFFF59E0B)]
        : const [Color(0xFF38BDF8), Color(0xFF2563EB)];
    final Color lipCol =
        doneTarget ? const Color(0xFFB45309) : const Color(0xFF1D4ED8);

    return GestureDetector(
      key: const ValueKey('sajadah_tasbih_tap_btn'),
      onTap: onTap,
      child: AnimatedScale(
        scale: isBlinking ? 1.09 : (voiceSpeaking ? 1.04 : 1.0),
        duration: const Duration(milliseconds: 160),
        curve: Curves.easeOutBack,
        child: SizedBox(
          width: 182,
          height: 182,
          child: Stack(
            alignment: Alignment.center,
            children: [
              // Outer rainbow progress ring
              SizedBox(
                width: 172,
                height: 172,
                child: CircularProgressIndicator(
                  value: progress,
                  strokeWidth: isBlinking ? 13 : 10,
                  strokeCap: StrokeCap.round,
                  backgroundColor: const Color(0xFFE0F2FE),
                  valueColor: AlwaysStoppedAnimation<Color>(
                    doneTarget
                        ? const Color(0xFFF59E0B)
                        : const Color(0xFF22C55E),
                  ),
                ),
              ),
              // Glossy 3D Pop-It Candy Orb
              Container(
                width: 140,
                height: 140,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: LinearGradient(
                    colors: orbGrad,
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                  ),
                  border: Border.all(color: Colors.white, width: 3.5),
                  boxShadow: [
                    BoxShadow(
                      color: lipCol,
                      offset: const Offset(0, 5),
                      blurRadius: 0,
                    ),
                    BoxShadow(
                      color: orbGrad.last.withValues(alpha: 0.35),
                      offset: const Offset(0, 10),
                      blurRadius: 18,
                    ),
                  ],
                ),
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    // Specular shine arc on top
                    Positioned(
                      top: 10,
                      child: Container(
                        width: 64,
                        height: 16,
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.32),
                          borderRadius: BorderRadius.circular(999),
                        ),
                      ),
                    ),
                    Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          '$count',
                          key: const ValueKey('sajadah_tasbih_count'),
                          style: TextStyle(
                            color: doneTarget
                                ? const Color(0xFF78350F)
                                : Colors.white,
                            fontSize: 40,
                            fontWeight: FontWeight.w900,
                            height: 1.0,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '/ $target',
                          style: TextStyle(
                            color: doneTarget
                                ? const Color(0xFF92400E)
                                : Colors.white.withValues(alpha: 0.90),
                            fontSize: 13.5,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          doneTarget
                              ? (isId ? 'Hebat! +15 XP 🏆' : 'Great! +15 XP 🏆')
                              : (voiceActive
                                  ? (voiceSpeaking
                                      ? (isId ? 'Terdengar! 🎤' : 'Heard! 🎤')
                                      : (isId ? 'Dengar Suara...' : 'Listening...'))
                                  : (isId ? 'Tekan Pop!' : 'Pop Me!')),
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: doneTarget
                                ? const Color(0xFF78350F)
                                : const Color(0xFFFEF08A),
                            fontSize: 11,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              if (isBlinking)
                Positioned(
                  top: 6,
                  right: 14,
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFDE047),
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(color: Colors.white, width: 1.5),
                    ),
                    child: const Text(
                      '+1 ✨',
                      style: TextStyle(
                        color: Color(0xFF92400E),
                        fontSize: 11,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Interactive 3D Mission Checklist Tile for Mi-Pray Kids Mode.
class MiPrayKidsChecklistCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final bool checked;
  final Color accent;
  final VoidCallback onTap;

  const MiPrayKidsChecklistCard({
    super.key,
    required this.icon,
    required this.title,
    required this.checked,
    required this.accent,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: GestureDetector(
        onTap: () {
          HapticFeedback.lightImpact();
          onTap();
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: checked
                ? const Color(0xFFDCFCE7)
                : Colors.white.withValues(alpha: 0.96),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: checked
                  ? const Color(0xFF22C55E)
                  : accent.withValues(alpha: 0.35),
              width: checked ? 1.8 : 1.3,
            ),
            boxShadow: [
              BoxShadow(
                color: (checked ? const Color(0xFF16A34A) : accent)
                    .withValues(alpha: 0.16),
                offset: const Offset(0, 2.5),
                blurRadius: 0,
              ),
            ],
          ),
          child: Row(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: checked
                      ? const Color(0xFF22C55E)
                      : accent.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(11),
                ),
                child: Icon(
                  icon,
                  size: 18,
                  color: checked ? Colors.white : accent,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(
                    color: checked
                        ? const Color(0xFF14532D)
                        : KidsToyboxTheme.inkDark,
                    fontSize: 12.8,
                    fontWeight: FontWeight.w800,
                    decoration: checked ? TextDecoration.lineThrough : null,
                  ),
                ),
              ),
              AnimatedScale(
                scale: checked ? 1.15 : 1.0,
                duration: const Duration(milliseconds: 200),
                curve: Curves.easeOutBack,
                child: Icon(
                  checked
                      ? Icons.check_circle_rounded
                      : Icons.radio_button_unchecked_rounded,
                  size: 22,
                  color: checked
                      ? const Color(0xFF16A34A)
                      : const Color(0xFF94A3B8),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Golden Toybox Celebration Banner for completed Prayer / Tutor / Qibla goals.
class MiPrayKidsCelebrationBanner extends StatelessWidget {
  final String title;
  final String subtitle;
  final String xpBadge;

  const MiPrayKidsCelebrationBanner({
    super.key,
    required this.title,
    required this.subtitle,
    required this.xpBadge,
  });

  @override
  Widget build(BuildContext context) {
    return KidsDashedCard(
      backgroundColor: const Color(0xFFFEF9C3),
      borderColor: const Color(0xFFF59E0B),
      outerBorderColor: const Color(0xFFFDE047),
      padding: const EdgeInsets.all(14),
      child: Row(
        children: [
          const KidsMascot(
            type: KidsMascotType.hufiExplorer,
            mood: KidsMascotMood.happy,
            size: 56,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    color: Color(0xFF78350F),
                    fontSize: 15,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: const TextStyle(
                    color: Color(0xFF92400E),
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [Color(0xFF4ADE80), Color(0xFF16A34A)],
              ),
              borderRadius: BorderRadius.circular(999),
            ),
            child: Text(
              xpBadge,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 12,
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
