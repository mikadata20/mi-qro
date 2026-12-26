import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../audio/hafiz_celebration_sound.dart';
import '../../core/app_state.dart';
import '../../core/hafiz_guided_session_store.dart';
import '../../core/hafiz_program_service.dart';
import '../../core/hafiz_srs_service.dart';
import '../../core/highlighting_controller.dart';
import 'hafiz_kids_ui.dart';
import 'hafiz_practice_drills_view.dart';

/// Crisp 0-KB vector Islamic hero artwork for **Latihan Hafalan**:
/// soft mosque domes & minarets silhouette, open Al-Qur'an on a warm wooden rehal,
/// and fresh botanical emerald leaves.
class HafizPracticeHeroIllustration extends StatelessWidget {
  final bool isDark;

  const HafizPracticeHeroIllustration({
    super.key,
    required this.isDark,
  });

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: const Size(165, 118),
      painter: _HafizHeroArtPainter(isDark: isDark),
    );
  }
}

class _HafizHeroArtPainter extends CustomPainter {
  final bool isDark;
  const _HafizHeroArtPainter({required this.isDark});

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    // 1. Soft atmospheric mosque silhouette (domes + twin minarets)
    final mosquePaint = Paint()
      ..color = isDark
          ? const Color(0xFF38BDF8).withValues(alpha: 0.14)
          : const Color(0xFF93C5FD).withValues(alpha: 0.28);

    // Center big dome
    final centerDome = Path()
      ..moveTo(w * 0.34, h * 0.84)
      ..lineTo(w * 0.34, h * 0.44)
      ..quadraticBezierTo(w * 0.54, h * 0.14, w * 0.74, h * 0.44)
      ..lineTo(w * 0.74, h * 0.84)
      ..close();
    canvas.drawPath(centerDome, mosquePaint);

    // Side small domes
    canvas.drawOval(
      Rect.fromLTWH(w * 0.12, h * 0.48, w * 0.24, h * 0.34),
      mosquePaint,
    );
    canvas.drawOval(
      Rect.fromLTWH(w * 0.70, h * 0.50, w * 0.22, h * 0.32),
      mosquePaint,
    );

    // Left minaret
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(w * 0.21, h * 0.22, w * 0.06, h * 0.58),
        const Radius.circular(3),
      ),
      mosquePaint,
    );
    canvas.drawPath(
      Path()
        ..moveTo(w * 0.20, h * 0.24)
        ..lineTo(w * 0.24, h * 0.11)
        ..lineTo(w * 0.28, h * 0.24)
        ..close(),
      mosquePaint,
    );

    // Right minaret
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(w * 0.83, h * 0.26, w * 0.055, h * 0.54),
        const Radius.circular(3),
      ),
      mosquePaint,
    );
    canvas.drawPath(
      Path()
        ..moveTo(w * 0.82, h * 0.28)
        ..lineTo(w * 0.858, h * 0.15)
        ..lineTo(w * 0.895, h * 0.28)
        ..close(),
      mosquePaint,
    );

    // 2. Decorative emerald leaves behind rehal (left & right)
    void drawLeaf(Offset base, double angle, double len, Color color) {
      canvas.save();
      canvas.translate(base.dx, base.dy);
      canvas.rotate(angle);
      final leaf = Path()
        ..moveTo(0, 0)
        ..quadraticBezierTo(-len * 0.36, -len * 0.45, 0, -len)
        ..quadraticBezierTo(len * 0.36, -len * 0.45, 0, 0)
        ..close();
      canvas.drawPath(leaf, Paint()..color = color);
      canvas.restore();
    }

    final leafLight =
        isDark ? const Color(0xFF34D399) : const Color(0xFF4ADE80);
    final leafDeep = isDark ? const Color(0xFF10B981) : const Color(0xFF16A34A);
    drawLeaf(Offset(w * 0.24, h * 0.88), -0.78, 30, leafDeep);
    drawLeaf(Offset(w * 0.28, h * 0.86), -0.35, 34, leafLight);
    drawLeaf(Offset(w * 0.80, h * 0.88), 0.72, 30, leafDeep);
    drawLeaf(Offset(w * 0.76, h * 0.86), 0.30, 34, leafLight);

    // 3. Soft shadow under rehal
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(w * 0.53, h * 0.90),
        width: w * 0.58,
        height: 11,
      ),
      Paint()..color = Colors.black.withValues(alpha: isDark ? 0.35 : 0.12),
    );

    // 4. Warm wooden Rehal (X-shaped Quran stand)
    final woodDark = Paint()
      ..shader = const LinearGradient(
        colors: [Color(0xFFB45309), Color(0xFF78350F)],
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
      ).createShader(Rect.fromLTWH(w * 0.24, h * 0.55, w * 0.58, h * 0.36));
    final woodLight = Paint()
      ..shader = const LinearGradient(
        colors: [Color(0xFFD97706), Color(0xFF92400E)],
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
      ).createShader(Rect.fromLTWH(w * 0.24, h * 0.55, w * 0.58, h * 0.36));

    // Back crossing leg
    final leg1 = Path()
      ..moveTo(w * 0.31, h * 0.89)
      ..lineTo(w * 0.74, h * 0.56)
      ..lineTo(w * 0.79, h * 0.62)
      ..lineTo(w * 0.39, h * 0.90)
      ..close();
    canvas.drawPath(leg1, woodDark);

    // Front crossing leg
    final leg2 = Path()
      ..moveTo(w * 0.27, h * 0.61)
      ..lineTo(w * 0.32, h * 0.56)
      ..lineTo(w * 0.75, h * 0.89)
      ..lineTo(w * 0.66, h * 0.90)
      ..close();
    canvas.drawPath(leg2, woodLight);

    // 5. Open Al-Qur'an Mushaf pages resting on Rehal
    final pageShadow = Paint()..color = const Color(0xFFD9C7A3);
    final pageLeftPaint = Paint()
      ..shader = const LinearGradient(
        colors: [Color(0xFFFFFDF7), Color(0xFFF3EFE6)],
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
      ).createShader(Rect.fromLTWH(w * 0.20, h * 0.34, w * 0.34, h * 0.36));
    final pageRightPaint = Paint()
      ..shader = const LinearGradient(
        colors: [Color(0xFFF8F4EA), Color(0xFFFFFEFA)],
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
      ).createShader(Rect.fromLTWH(w * 0.52, h * 0.34, w * 0.34, h * 0.36));

    // Thick page edge underneath
    final edgePath = Path()
      ..moveTo(w * 0.23, h * 0.59)
      ..quadraticBezierTo(w * 0.38, h * 0.54, w * 0.53, h * 0.69)
      ..quadraticBezierTo(w * 0.68, h * 0.54, w * 0.83, h * 0.59)
      ..lineTo(w * 0.81, h * 0.64)
      ..quadraticBezierTo(w * 0.68, h * 0.60, w * 0.53, h * 0.74)
      ..quadraticBezierTo(w * 0.38, h * 0.60, w * 0.25, h * 0.64)
      ..close();
    canvas.drawPath(edgePath, pageShadow);

    // Left open page
    final leftPage = Path()
      ..moveTo(w * 0.22, h * 0.57)
      ..lineTo(w * 0.33, h * 0.35)
      ..quadraticBezierTo(w * 0.44, h * 0.34, w * 0.53, h * 0.47)
      ..lineTo(w * 0.53, h * 0.69)
      ..quadraticBezierTo(w * 0.38, h * 0.54, w * 0.22, h * 0.57)
      ..close();
    canvas.drawPath(leftPage, pageLeftPaint);

    // Right open page
    final rightPage = Path()
      ..moveTo(w * 0.53, h * 0.47)
      ..quadraticBezierTo(w * 0.62, h * 0.34, w * 0.73, h * 0.35)
      ..lineTo(w * 0.84, h * 0.57)
      ..quadraticBezierTo(w * 0.68, h * 0.54, w * 0.53, h * 0.69)
      ..close();
    canvas.drawPath(rightPage, pageRightPaint);

    // Center spine line
    canvas.drawLine(
      Offset(w * 0.53, h * 0.47),
      Offset(w * 0.53, h * 0.69),
      Paint()
        ..color = const Color(0xFFB8A382)
        ..strokeWidth = 1.4,
    );

    // Subtle decorative Quran script lines on both pages
    final textLinePaint = Paint()
      ..color = const Color(0xFF94A3B8).withValues(alpha: 0.48)
      ..strokeWidth = 1.5
      ..strokeCap = StrokeCap.round;

    for (int row = 0; row < 4; row++) {
      final frac = row / 4.0;
      final ly1 = h * (0.42 + frac * 0.15);
      final lxStart = w * (0.35 - frac * 0.06);
      final lxEnd = w * (0.49 - frac * 0.01);
      canvas.drawLine(Offset(lxStart, ly1), Offset(lxEnd, ly1 + 5), textLinePaint);

      final rxStart = w * (0.57 + frac * 0.01);
      final rxEnd = w * (0.71 + frac * 0.06);
      canvas.drawLine(Offset(rxStart, ly1 + 5), Offset(rxEnd, ly1), textLinePaint);
    }

    // Golden sparkle star above open Quran
    final starPaint = Paint()..color = const Color(0xFFF59E0B);
    final sc = Offset(w * 0.53, h * 0.24);
    const sr = 5.5;
    final star = Path();
    for (int i = 0; i < 8; i++) {
      final ang = (i * math.pi / 4) - math.pi / 2;
      final rad = i.isEven ? sr : sr * 0.38;
      final px = sc.dx + math.cos(ang) * rad;
      final py = sc.dy + math.sin(ang) * rad;
      if (i == 0) {
        star.moveTo(px, py);
      } else {
        star.lineTo(px, py);
      }
    }
    star.close();
    canvas.drawPath(star, starPaint);
  }

  @override
  bool shouldRepaint(covariant _HafizHeroArtPainter oldDelegate) =>
      oldDelegate.isDark != isDark;
}

/// Full-screen colorful wrapper for **Sambung Ayat** (`isRabtMode: true`)
/// and **Tebak Ayat** (`isRabtMode: false`), directly powered by [HafizPracticeDrillsView].
class HafizDrillRouteScreen extends StatefulWidget {
  final HighlightingController controller;
  final int surah;
  final int startAyah;
  final int endAyah;
  final bool isRabtMode;

  const HafizDrillRouteScreen({
    super.key,
    required this.controller,
    required this.surah,
    required this.startAyah,
    required this.endAyah,
    required this.isRabtMode,
  });

  static Future<void> show(
    BuildContext context, {
    required HighlightingController controller,
    required int surah,
    required int startAyah,
    required int endAyah,
    required bool isRabtMode,
  }) {
    return Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => HafizDrillRouteScreen(
          controller: controller,
          surah: surah,
          startAyah: startAyah,
          endAyah: endAyah,
          isRabtMode: isRabtMode,
        ),
      ),
    );
  }

  @override
  State<HafizDrillRouteScreen> createState() => _HafizDrillRouteScreenState();
}

class _HafizDrillRouteScreenState extends State<HafizDrillRouteScreen> {
  late int _surah;
  late int _startAyah;
  late int _endAyah;

  @override
  void initState() {
    super.initState();
    _surah = widget.surah;
    final maxA = QuranMetadata.getAyahCount(_surah).clamp(1, 286);
    _startAyah = widget.startAyah.clamp(1, maxA);
    _endAyah = widget.endAyah.clamp(_startAyah, maxA);
    // Rabt (Sambung Ayat) requires at least 2 ayahs to connect Ayah N -> N+1
    if (widget.isRabtMode && _endAyah <= _startAyah && maxA > 1) {
      if (_endAyah < maxA) {
        _endAyah = math.min(maxA, _startAyah + 4);
      } else {
        _startAyah = math.max(1, _endAyah - 4);
      }
    }
  }

  bool get _isId => AppState.instance.isIndonesian;

  String _surahName(int s) {
    final meta = widget.controller.repository.surahMetadata;
    if (s >= 1 && s <= meta.length) return meta[s - 1].surahNameEn;
    return QuranMetadata.getSurahNameEnglish(s);
  }

  Future<void> _pickSurahBlock() async {
    final c = AppState.instance.colors;
    int pickedSurah = _surah;
    var blocks = HafizGuidedBlock.computeBlocksForSurah(pickedSurah);
    HafizGuidedBlock pickedBlock =
        HafizGuidedBlock.findBlockForAyah(pickedSurah, _startAyah);

    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: c.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setModal) {
            return SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 18),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      _isId ? 'Ganti Surat & Blok' : 'Change Surah & Block',
                      style: TextStyle(
                        color: c.text,
                        fontSize: 16,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<int>(
                      initialValue: pickedSurah,
                      isExpanded: true,
                      dropdownColor: c.surface,
                      style: TextStyle(
                          color: c.text, fontWeight: FontWeight.w700),
                      decoration: InputDecoration(
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                        contentPadding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 10),
                      ),
                      items: List.generate(114, (i) {
                        final s = i + 1;
                        return DropdownMenuItem(
                          value: s,
                          child: Text('$s. ${_surahName(s)}'),
                        );
                      }),
                      onChanged: (v) {
                        if (v == null) return;
                        setModal(() {
                          pickedSurah = v;
                          blocks =
                              HafizGuidedBlock.computeBlocksForSurah(v);
                          pickedBlock = blocks.first;
                        });
                      },
                    ),
                    const SizedBox(height: 10),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxHeight: 160),
                      child: SingleChildScrollView(
                        child: Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: blocks.map((b) {
                            final sel = b.key == pickedBlock.key;
                            return ChoiceChip(
                              selected: sel,
                              label: Text(
                                '${_isId ? "Blok" : "Block"} ${b.blockIndex} (${b.startAyah}–${b.endAyah})',
                              ),
                              onSelected: (_) =>
                                  setModal(() => pickedBlock = b),
                            );
                          }).toList(),
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    FilledButton(
                      onPressed: () {
                        setState(() {
                          _surah = pickedBlock.surah;
                          _startAyah = pickedBlock.startAyah;
                          _endAyah = pickedBlock.endAyah;
                        });
                        Navigator.of(ctx).pop();
                      },
                      child: Text(_isId ? 'Mulai Latihan' : 'Start Drill'),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = AppState.instance.colors;
    final isDark = AppState.instance.isDarkMode;
    final accent = widget.isRabtMode
        ? const Color(0xFFEA580C) // Vibrant Orange (Sambung Ayat)
        : const Color(0xFFDB2777); // Vibrant Rose Pink (Tebak Ayat)
    final heroLightGrad = widget.isRabtMode
        ? const [Color(0xFFFFF3E4), Color(0xFFFFE4CC)]
        : const [Color(0xFFFDF2F8), Color(0xFFFCE7F3)];
    final title = widget.isRabtMode
        ? (_isId ? 'Sambung Ayat' : 'Connect Ayahs')
        : (_isId ? 'Tebak Ayat' : 'Guess Missing Words');
    final subtitle = widget.isRabtMode
        ? (_isId
            ? 'Sambung ayat otomatis dengan suara AI Sherpa-ONNX'
            : 'Recite the next ayah aloud via on-device AI')
        : (_isId
            ? 'Uji ingatan kata rumpang di setiap ayat'
            : 'Test word-level memory recall per ayah');

    return ValueListenableBuilder<bool>(
      valueListenable: AppState.instance.tahfizKidsModeNotifier,
      builder: (_, isKids, __) {
        final Widget drillBody = HafizPracticeDrillsView(
          key: ValueKey(
            '${_surah}_${_startAyah}_${_endAyah}_${widget.isRabtMode}_$isKids',
          ),
          controller: widget.controller,
          surah: _surah,
          startAyah: _startAyah,
          endAyah: _endAyah,
          isRabtMode: widget.isRabtMode,
          forceDark: false,
          onDrillCompleted: () {
            HapticFeedback.heavyImpact();
            unawaited(
              HafizCelebrationSound.instance.playAyahCompleteChime(),
            );
            unawaited(
              HafizGuidedSessionStore.instance.recordActivity(
                surah: _surah,
                startAyah: _startAyah,
                endAyah: _endAyah,
                stepMode: widget.isRabtMode ? 'ziyadah' : 'murojaah',
                addStars: 2,
              ),
            );
            if (isKids) {
              unawaited(
                AppState.instance.awardKidsProgress(
                  xp: 45,
                  coins: 10,
                  streakDelta: 1,
                ),
              );
            }
          },
        );

        if (isKids) {
          return Scaffold(
            backgroundColor: KidsToyboxTheme.skyMid,
            body: KidsToyboxBackdrop(
              child: SafeArea(
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 680),
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(14, 8, 14, 24),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Align(
                            alignment: Alignment.centerRight,
                            child: KidsTopStatsRow(isId: _isId),
                          ),
                          const SizedBox(height: 8),
                          KidsDashedCard(
                            key: ValueKey(
                              widget.isRabtMode
                                  ? 'kids_sambung_header_card'
                                  : 'kids_tebak_header_card',
                            ),
                            backgroundColor: widget.isRabtMode
                                ? const Color(0xFFFFEFE3)
                                : const Color(0xFFFFECF4),
                            borderColor: widget.isRabtMode
                                ? const Color(0xFFFB923C)
                                : const Color(0xFFF472B6),
                            outerBorderColor: widget.isRabtMode
                                ? const Color(0xFFFDBA74)
                                : const Color(0xFFF9A8D4),
                            padding: const EdgeInsets.fromLTRB(12, 12, 12, 10),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Kids3DCircleButton(
                                      icon: Icons.chevron_left_rounded,
                                      palette: widget.isRabtMode
                                          ? KidsToyboxTheme.white
                                          : KidsToyboxTheme.sky,
                                      iconColor: widget.isRabtMode
                                          ? KidsToyboxTheme.inkDark
                                          : Colors.white,
                                      size: 38,
                                      iconSize: 22,
                                      onTap: () => Navigator.of(context).pop(),
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            '$title ✨',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              color: KidsToyboxTheme.inkDark,
                                              fontSize: 18,
                                              fontWeight: FontWeight.w900,
                                            ),
                                          ),
                                          const SizedBox(height: 2),
                                          Container(
                                            padding: const EdgeInsets.symmetric(
                                                horizontal: 8, vertical: 2),
                                            decoration: BoxDecoration(
                                              color: const Color(0xFFFEF3C7),
                                              borderRadius:
                                                  BorderRadius.circular(999),
                                            ),
                                            child: Text(
                                              '${_surahName(_surah)} • ${_isId ? "Ayat" : "Ayah"} $_startAyah–$_endAyah',
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(
                                                color: Color(0xFFB45309),
                                                fontSize: 11.2,
                                                fontWeight: FontWeight.w900,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    Kids3DButton(
                                      palette: widget.isRabtMode
                                          ? KidsToyboxTheme.orange
                                          : KidsToyboxTheme.pink,
                                      borderRadius: 14,
                                      depth: 3,
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 10, vertical: 7),
                                      onTap: _pickSurahBlock,
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          const Icon(Icons.swap_horiz_rounded,
                                              size: 15, color: Colors.white),
                                          const SizedBox(width: 4),
                                          Text(
                                            _isId ? 'Ganti Blok' : 'Switch',
                                            style: const TextStyle(
                                              color: Colors.white,
                                              fontSize: 11.2,
                                              fontWeight: FontWeight.w900,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 8),
                                Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        subtitle,
                                        style: const TextStyle(
                                          color: KidsToyboxTheme.inkDark,
                                          fontSize: 12,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    KidsMascot(
                                      type: widget.isRabtMode
                                          ? KidsMascotType.qoriBot
                                          : KidsMascotType.hufiExplorer,
                                      mood: KidsMascotMood.happy,
                                      size: 48,
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 12),
                          drillBody,
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
        }

        return Scaffold(
          backgroundColor:
              isDark ? const Color(0xFF0A1419) : const Color(0xFFF3F8FC),
          body: SafeArea(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 680),
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 28),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // Colorful Hero Header Banner matching Latihan Hafalan UI
                      Container(
                        padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            colors: isDark
                                ? [
                                    accent.withValues(alpha: 0.28),
                                    const Color(0xFF0F2029),
                                  ]
                                : heroLightGrad,
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                          ),
                          borderRadius: BorderRadius.circular(24),
                          border: Border.all(
                            color: accent.withValues(
                                alpha: isDark ? 0.35 : 0.28),
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                InkWell(
                                  borderRadius: BorderRadius.circular(14),
                                  onTap: () => Navigator.of(context).pop(),
                                  child: Container(
                                    width: 38,
                                    height: 38,
                                    decoration: BoxDecoration(
                                      color: isDark
                                          ? Colors.white.withValues(alpha: 0.10)
                                          : Colors.white,
                                      borderRadius: BorderRadius.circular(14),
                                      border: Border.all(
                                          color:
                                              c.border.withValues(alpha: 0.28)),
                                    ),
                                    child: Icon(
                                      Icons.chevron_left_rounded,
                                      color: c.text,
                                      size: 24,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        title,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          color: isDark
                                              ? Colors.white
                                              : const Color(0xFF0F2942),
                                          fontSize: 18,
                                          fontWeight: FontWeight.w900,
                                        ),
                                      ),
                                      Text(
                                        '${_surahName(_surah)} · ${_isId ? "Ayat" : "Ayah"} $_startAyah–$_endAyah',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          color: isDark
                                              ? Colors.white
                                                  .withValues(alpha: 0.8)
                                              : accent,
                                          fontSize: 12,
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                InkWell(
                                  borderRadius: BorderRadius.circular(14),
                                  onTap: _pickSurahBlock,
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 10, vertical: 7),
                                    decoration: BoxDecoration(
                                      color: isDark
                                          ? accent.withValues(alpha: 0.25)
                                          : Colors.white,
                                      borderRadius: BorderRadius.circular(14),
                                      border: Border.all(
                                        color: accent.withValues(alpha: 0.4),
                                      ),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(Icons.swap_horiz_rounded,
                                            size: 16, color: accent),
                                        const SizedBox(width: 4),
                                        Text(
                                          _isId ? 'Ganti Blok' : 'Switch',
                                          style: TextStyle(
                                            color:
                                                isDark ? Colors.white : accent,
                                            fontSize: 11.5,
                                            fontWeight: FontWeight.w800,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Text(
                              subtitle,
                              style: TextStyle(
                                color: isDark
                                    ? Colors.white.withValues(alpha: 0.78)
                                    : const Color(0xFF475569),
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 14),
                      drillBody,
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Colorful **Statistik Hafalan** detail bottom sheet with real KPIs,
/// 3-Track SRS progress bars, and 1-tap launch into the 30-Juz Map.
class HafizStatsDetailSheet extends StatelessWidget {
  final HighlightingController controller;
  final VoidCallback? onOpenKhatamMap;

  const HafizStatsDetailSheet({
    super.key,
    required this.controller,
    this.onOpenKhatamMap,
  });

  static Future<void> show(
    BuildContext context, {
    required HighlightingController controller,
    VoidCallback? onOpenKhatamMap,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppState.instance.colors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
      ),
      builder: (_) => HafizStatsDetailSheet(
        controller: controller,
        onOpenKhatamMap: onOpenKhatamMap,
      ),
    );
  }

  String _surahName(int s) {
    final meta = controller.repository.surahMetadata;
    if (s >= 1 && s <= meta.length) return meta[s - 1].surahNameEn;
    return QuranMetadata.getSurahNameEnglish(s);
  }

  @override
  Widget build(BuildContext context) {
    final c = AppState.instance.colors;
    final isDark = AppState.instance.isDarkMode;
    final isId = AppState.instance.isIndonesian;
    final store = HafizGuidedSessionStore.instance;
    final srs = HafizSrsService.instance;
    final prog = HafizProgramService.instance;

    return AnimatedBuilder(
      animation: Listenable.merge([store, srs, prog]),
      builder: (_, __) {
        final sabaq = srs.unitsByStage(HafizTrackStage.sabaq).length;
        final sabqi = srs.unitsByStage(HafizTrackStage.sabqi).length;
        final manzil = srs.unitsByStage(HafizTrackStage.manzil).length;
        final totalUnits = math.max(1, sabaq + sabqi + manzil);
        final avgStrength = srs.units.isEmpty
            ? 0
            : (srs.units.fold<int>(0, (s, u) => s + u.effectiveStrength) /
                    srs.units.length)
                .round();
        final topUnits = List<HafizMemoryUnit>.from(srs.units)
          ..sort((a, b) => b.effectiveStrength.compareTo(a.effectiveStrength));

        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 12, 18, 22),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 42,
                    height: 4,
                    decoration: BoxDecoration(
                      color: c.muted.withValues(alpha: 0.4),
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Container(
                      width: 42,
                      height: 42,
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          colors: [Color(0xFF34D399), Color(0xFF059669)],
                        ),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: const Icon(Icons.bar_chart_rounded,
                          color: Colors.white, size: 24),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            isId ? 'Statistik Hafalan' : 'Memorization Stats',
                            style: TextStyle(
                              color: c.text,
                              fontSize: 17,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                          Text(
                            isId
                                ? 'Capaian bintang, kekuatan ingatan & riwayat blok'
                                : 'Stars earned, memory strength & block history',
                            style: TextStyle(color: c.muted, fontSize: 11.8),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.of(context).pop(),
                      icon: Icon(Icons.close_rounded, color: c.muted),
                    ),
                  ],
                ),
                const SizedBox(height: 16),

                // 4 Colorful KPI Tiles
                Row(
                  children: [
                    Expanded(
                      child: _kpiTile(
                        icon: Icons.star_rounded,
                        value: '${store.totalStars}',
                        label: isId ? 'Total Bintang' : 'Total Stars',
                        bg: const Color(0xFFFEF3C7),
                        accent: const Color(0xFFD97706),
                        isDark: isDark,
                        c: c,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _kpiTile(
                        icon: Icons.verified_rounded,
                        value: '${store.completedBlocks.length}',
                        label: isId ? 'Blok Selesai' : 'Blocks Done',
                        bg: const Color(0xFFDCFCE7),
                        accent: const Color(0xFF059669),
                        isDark: isDark,
                        c: c,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: _kpiTile(
                        icon: Icons.psychology_rounded,
                        value: '$avgStrength%',
                        label: isId ? 'Rata-rata Mutqin' : 'Avg Strength',
                        bg: const Color(0xFFEDE9FE),
                        accent: const Color(0xFF7C3AED),
                        isDark: isDark,
                        c: c,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _kpiTile(
                        icon: Icons.event_available_rounded,
                        value: '${srs.dueTodayCount}',
                        label: isId ? 'Jatuh Tempo' : 'Due Today',
                        bg: const Color(0xFFDBEAFE),
                        accent: const Color(0xFF2563EB),
                        isDark: isDark,
                        c: c,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),

                // 3-Track SRS Distribution
                Text(
                  isId ? 'DISTRIBUSI 3-TRACK HAFALAN' : '3-TRACK BREAKDOWN',
                  style: TextStyle(
                    color: c.muted,
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.9,
                  ),
                ),
                const SizedBox(height: 8),
                _trackBar(
                  label: 'Sabaq (${isId ? "Hafalan Baru" : "New"})',
                  count: sabaq,
                  ratio: sabaq / totalUnits,
                  color: const Color(0xFF22C55E),
                  c: c,
                ),
                const SizedBox(height: 6),
                _trackBar(
                  label: 'Sabqi (${isId ? "Murojaah Dekat" : "Recent"})',
                  count: sabqi,
                  ratio: sabqi / totalUnits,
                  color: const Color(0xFF3B82F6),
                  c: c,
                ),
                const SizedBox(height: 6),
                _trackBar(
                  label: 'Manzil (${isId ? "Murojaah Lama" : "Long-Term"})',
                  count: manzil,
                  ratio: manzil / totalUnits,
                  color: const Color(0xFF8B5CF6),
                  c: c,
                ),

                if (topUnits.isNotEmpty) ...[
                  const SizedBox(height: 14),
                  Text(
                    isId ? 'RIWAYAT BLOK TERKUAT' : 'TOP MEMORIZED BLOCKS',
                    style: TextStyle(
                      color: c.muted,
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.9,
                    ),
                  ),
                  const SizedBox(height: 8),
                  ...topUnits.take(3).map((u) {
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 9),
                        decoration: BoxDecoration(
                          color: isDark
                              ? Colors.white.withValues(alpha: 0.05)
                              : const Color(0xFFF8FAFC),
                          borderRadius: BorderRadius.circular(12),
                          border:
                              Border.all(color: c.border.withValues(alpha: 0.2)),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                '${_surahName(u.surah)} (${isId ? "Ayat" : "Ayah"} ${u.startAyah}–${u.endAyah})',
                                style: TextStyle(
                                  color: c.text,
                                  fontSize: 12.8,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 8, vertical: 3),
                              decoration: BoxDecoration(
                                color: const Color(0xFF10B981)
                                    .withValues(alpha: 0.16),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Text(
                                '${u.effectiveStrength}%',
                                style: const TextStyle(
                                  color: Color(0xFF059669),
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  }),
                ],

                if (onOpenKhatamMap != null) ...[
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFF059669),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 13),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(15),
                      ),
                    ),
                    onPressed: () {
                      Navigator.of(context).pop();
                      onOpenKhatamMap!();
                    },
                    icon: const Icon(Icons.map_rounded, size: 19),
                    label: Text(
                      isId ? 'Buka Peta Khatam 30 Juz →' : 'Open 30-Juz Map →',
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _kpiTile({
    required IconData icon,
    required String value,
    required String label,
    required Color bg,
    required Color accent,
    required bool isDark,
    required ThemeColors c,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
      decoration: BoxDecoration(
        color: isDark ? accent.withValues(alpha: 0.16) : bg,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: accent.withValues(alpha: 0.25)),
      ),
      child: Row(
        children: [
          Icon(icon, color: accent, size: 22),
          const SizedBox(width: 9),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  value,
                  style: TextStyle(
                    color: isDark ? Colors.white : accent,
                    fontSize: 17,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: c.textSecondary,
                    fontSize: 10.8,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _trackBar({
    required String label,
    required int count,
    required double ratio,
    required Color color,
    required ThemeColors c,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                label,
                style: TextStyle(
                  color: c.text,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            Text(
              '$count blok',
              style: TextStyle(
                color: color,
                fontSize: 11.8,
                fontWeight: FontWeight.w900,
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: LinearProgressIndicator(
            value: ratio.clamp(0.04, 1.0),
            minHeight: 7,
            backgroundColor: c.border.withValues(alpha: 0.22),
            valueColor: AlwaysStoppedAnimation<Color>(color),
          ),
        ),
      ],
    );
  }
}
