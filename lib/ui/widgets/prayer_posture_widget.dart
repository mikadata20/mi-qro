import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/highlighting_controller.dart';
import '../../core/prayer_flow_models.dart';
import '../../core/prayer_schedule_service.dart';

/// Canonical prayer postures matching Tata Cara Sholat steps.
enum SholatPosture {
  takbir,
  qiyamRead,
  ruku,
  itidal,
  qunut,
  sujud1,
  dudukAntaraDuaSujud,
  sujud2,
  tasyahudAwal,
  tasyahudAkhir,
  salam,
  sujudTilawah,
  dzikir;

  String label({required bool isId}) {
    switch (this) {
      case SholatPosture.takbir:
        return isId ? 'Takbiratul Ihram' : 'Takbiratul Ihram';
      case SholatPosture.qiyamRead:
        return isId ? 'Berdiri (Qiyam)' : 'Standing (Qiyam)';
      case SholatPosture.ruku:
        return 'Ruku\'';
      case SholatPosture.itidal:
        return isId ? 'I\'tidal' : 'I\'tidal (Rise)';
      case SholatPosture.qunut:
        return isId ? 'Doa Qunut Subuh' : 'Fajr Qunut';
      case SholatPosture.sujud1:
        return isId ? 'Sujud Pertama' : 'First Sujud';
      case SholatPosture.dudukAntaraDuaSujud:
        return isId ? 'Duduk Antara 2 Sujud' : 'Sitting Between Sujud';
      case SholatPosture.sujud2:
        return isId ? 'Sujud Kedua' : 'Second Sujud';
      case SholatPosture.tasyahudAwal:
        return isId ? 'Tasyahud Awal' : 'First Tashahhud';
      case SholatPosture.tasyahudAkhir:
        return isId ? 'Tasyahud Akhir' : 'Final Tashahhud';
      case SholatPosture.salam:
        return isId ? 'Salam Kanan & Kiri' : 'Salam (Completion)';
      case SholatPosture.sujudTilawah:
        return isId ? 'Sujud Tilawah' : 'Sujud Tilawah';
      case SholatPosture.dzikir:
        return isId ? 'Dzikir Ba\'da Sholat' : 'Post-Prayer Adhkar';
    }
  }

  String shortLabel({required bool isId}) {
    switch (this) {
      case SholatPosture.takbir:
        return 'Takbir';
      case SholatPosture.qiyamRead:
        return isId ? 'Qiyam' : 'Qiyam';
      case SholatPosture.ruku:
        return 'Ruku\'';
      case SholatPosture.itidal:
        return 'I\'tidal';
      case SholatPosture.qunut:
        return 'Qunut';
      case SholatPosture.sujud1:
        return 'Sujud 1';
      case SholatPosture.dudukAntaraDuaSujud:
        return isId ? 'Duduk' : 'Sit';
      case SholatPosture.sujud2:
        return 'Sujud 2';
      case SholatPosture.tasyahudAwal:
        return isId ? 'Tasyahud' : 'Tashahhud';
      case SholatPosture.tasyahudAkhir:
        return isId ? 'Tasyahud Akhir' : 'Final Sit';
      case SholatPosture.salam:
        return 'Salam';
      case SholatPosture.sujudTilawah:
        return 'Sajdah';
      case SholatPosture.dzikir:
        return 'Dzikir';
    }
  }

  String get arabicDhikr {
    switch (this) {
      case SholatPosture.takbir:
        return 'اللَّهُ أَكْبَرُ';
      case SholatPosture.qiyamRead:
        return 'قِرَاءَةُ الْفَاتِحَةِ وَالسُّورَةِ';
      case SholatPosture.ruku:
        return 'سُبْحَانَ رَبِّيَ الْعَظِيمِ وَبِحَمْدِهِ';
      case SholatPosture.itidal:
        return 'سَمِعَ اللَّهُ لِمَنْ حَمِدَهُ • رَبَّنَا وَلَكَ الْحَمْدُ';
      case SholatPosture.qunut:
        return 'اللَّهُمَّ اهْدِنِي فِيمَنْ هَدَيْتَ وَعَافِنِي فِيمَنْ عَافَيْتَ';
      case SholatPosture.sujud1:
      case SholatPosture.sujud2:
        return 'سُبْحَانَ رَبِّيَ الْأَعْلَى وَبِحَمْدِهِ';
      case SholatPosture.dudukAntaraDuaSujud:
        return 'رَبِّ اغْفِرْ لِي وَارْحَمْنِي وَاجْبُرْنِي وَارْزُقْنِي';
      case SholatPosture.tasyahudAwal:
        return 'التَّحِيَّاتُ الْمُبَارَكَاتُ الصَّلَوَاتُ الطَّيِّبَاتُ لِلَّهِ';
      case SholatPosture.tasyahudAkhir:
        return 'اللَّهُمَّ صَلِّ عَلَى مُحَمَّدٍ وَعَلَى آلِ مُحَمَّدٍ';
      case SholatPosture.salam:
        return 'السَّلَامُ عَلَيْكُمْ وَرَحْمَةُ اللَّهِ';
      case SholatPosture.sujudTilawah:
        return 'سَجَدَ وَجْهِيَ لِلَّذِي خَلَقَهُ وَشَقَّ سَمْعَهُ وَبَصَرَهُ';
      case SholatPosture.dzikir:
        return 'أَسْتَغْفِرُ اللَّهَ الْعَظِيمَ • اللَّهُمَّ أَنْتَ السَّلَامُ';
    }
  }

  String? get latinCue {
    switch (this) {
      case SholatPosture.takbir:
        return 'Allahu Akbar';
      case SholatPosture.qiyamRead:
        return null;
      case SholatPosture.ruku:
        return 'Subhana Rabbiyal-\'Azhimi wa bihamdih (3x)';
      case SholatPosture.itidal:
        return 'Sami\'allahu liman hamidah • Rabbana lakal-hamd';
      case SholatPosture.qunut:
        return 'Allahummahdini fiman hadait, wa \'afini fiman \'afait...';
      case SholatPosture.sujud1:
      case SholatPosture.sujud2:
        return 'Subhana Rabbiyal-A\'la wa bihamdih (3x)';
      case SholatPosture.dudukAntaraDuaSujud:
        return 'Rabbighfirli warhamni wajburni warfa\'ni warzuqni...';
      case SholatPosture.tasyahudAwal:
        return 'At-tahiyyatul-mubarakatush-shalawatuth-thayyibatu lillah...';
      case SholatPosture.tasyahudAkhir:
        return 'Allahumma shalli \'ala Muhammad wa \'ala ali Muhammad...';
      case SholatPosture.salam:
        return 'Assalamu\'alaikum wa rahmatullah (Kanan & Kiri)';
      case SholatPosture.sujudTilawah:
        return 'Sajada wajhiya lilladzi khalaqahu wa syaqqa sam\'ahu wa basharah';
      case SholatPosture.dzikir:
        return 'Astaghfirullahal-\'Azhim (3x)';
    }
  }
}

/// Weighted stage inside an inter-rakaat pause timeline.
@immutable
class SholatPauseStep {
  final SholatPosture posture;
  final double weight;
  final int startSecond;
  final int endSecond;

  const SholatPauseStep({
    required this.posture,
    required this.weight,
    required this.startSecond,
    required this.endSecond,
  });
}

@immutable
class SholatPauseTimelineSnapshot {
  final List<SholatPauseStep> steps;
  final int activeIndex;

  const SholatPauseTimelineSnapshot({
    required this.steps,
    required this.activeIndex,
  });

  SholatPauseStep get activeStep => steps[activeIndex];
  SholatPosture get activePosture => activeStep.posture;
}

/// Computes the canonical sequence of Sholat movements inside [rakaatPause]
/// so the live posture illustration advances from Ruku' -> I'tidal -> [Qunut] ->
/// Sujud 1 -> Sitting -> Sujud 2 -> [Tasyahud Awal].
class SholatSubPhaseTimeline {
  SholatSubPhaseTimeline._();

  static SholatPauseTimelineSnapshot evaluate({
    required int totalSeconds,
    required int elapsedSeconds,
    required bool isTasyahudAwal,
    required bool includeQunut,
  }) {
    final List<(SholatPosture, double)> rawWeights;
    if (isTasyahudAwal) {
      rawWeights = const [
        (SholatPosture.ruku, 0.17),
        (SholatPosture.itidal, 0.10),
        (SholatPosture.sujud1, 0.16),
        (SholatPosture.dudukAntaraDuaSujud, 0.10),
        (SholatPosture.sujud2, 0.16),
        (SholatPosture.tasyahudAwal, 0.31),
      ];
    } else if (includeQunut) {
      rawWeights = const [
        (SholatPosture.ruku, 0.16),
        (SholatPosture.itidal, 0.09),
        (SholatPosture.qunut, 0.35),
        (SholatPosture.sujud1, 0.15),
        (SholatPosture.dudukAntaraDuaSujud, 0.09),
        (SholatPosture.sujud2, 0.16),
      ];
    } else {
      rawWeights = const [
        (SholatPosture.ruku, 0.23),
        (SholatPosture.itidal, 0.14),
        (SholatPosture.sujud1, 0.23),
        (SholatPosture.dudukAntaraDuaSujud, 0.14),
        (SholatPosture.sujud2, 0.26),
      ];
    }

    final int safeTotal = math.max(5, totalSeconds);
    final int safeElapsed = elapsedSeconds.clamp(0, safeTotal);

    double cumWeight = 0.0;
    int prevEnd = 0;
    final List<SholatPauseStep> steps = [];
    for (int i = 0; i < rawWeights.length; i++) {
      final (posture, w) = rawWeights[i];
      cumWeight += w;
      final int endSec = i == rawWeights.length - 1
          ? safeTotal
          : math.max(prevEnd + 1, (cumWeight * safeTotal).round());
      steps.add(
        SholatPauseStep(
          posture: posture,
          weight: w,
          startSecond: prevEnd,
          endSecond: endSec,
        ),
      );
      prevEnd = endSec;
    }

    int activeIdx = 0;
    for (int i = 0; i < steps.length; i++) {
      if (safeElapsed >= steps[i].startSecond &&
          (safeElapsed < steps[i].endSecond || i == steps.length - 1)) {
        activeIdx = i;
        break;
      }
    }

    return SholatPauseTimelineSnapshot(
      steps: steps,
      activeIndex: activeIdx,
    );
  }
}

/// Expressive vector prayer posture illustration rendered cleanly in pure Dart.
class PrayerPostureAvatar extends StatelessWidget {
  final SholatPosture posture;
  final double size;
  final Color accentColor;
  final Color figureColor;
  final bool showMat;

  const PrayerPostureAvatar({
    super.key,
    required this.posture,
    this.size = 44,
    this.accentColor = const Color(0xFF10B981),
    this.figureColor = Colors.white,
    this.showMat = true,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _SholatPosturePainter(
          posture: posture,
          accentColor: accentColor,
          figureColor: figureColor,
          showMat: showMat,
        ),
      ),
    );
  }
}

class _SholatPosturePainter extends CustomPainter {
  final SholatPosture posture;
  final Color accentColor;
  final Color figureColor;
  final bool showMat;

  const _SholatPosturePainter({
    required this.posture,
    required this.accentColor,
    required this.figureColor,
    required this.showMat,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final double w = size.width;
    final double h = size.height;

    final Paint limbPaint = Paint()
      ..color = figureColor
      ..strokeWidth = math.max(1.8, w * 0.085)
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;

    final Paint accentStroke = Paint()
      ..color = accentColor
      ..strokeWidth = math.max(1.4, w * 0.06)
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;

    final Paint bodyFill = Paint()
      ..color = figureColor.withValues(alpha: 0.92)
      ..style = PaintingStyle.fill;

    final Paint accentFill = Paint()
      ..color = accentColor.withValues(alpha: 0.25)
      ..style = PaintingStyle.fill;

    // Sajadah mat baseline at y = 0.87 * h
    final double groundY = h * 0.86;
    if (showMat) {
      final Path mat = Path()
        ..moveTo(w * 0.14, groundY + h * 0.04)
        ..lineTo(w * 0.86, groundY + h * 0.04)
        ..lineTo(w * 0.92, groundY + h * 0.10)
        ..lineTo(w * 0.08, groundY + h * 0.10)
        ..close();
      canvas.drawPath(mat, accentFill);
      canvas.drawLine(
        Offset(w * 0.12, groundY + h * 0.05),
        Offset(w * 0.88, groundY + h * 0.05),
        accentStroke,
      );
    }

    switch (posture) {
      case SholatPosture.takbir:
        _drawStanding(
          canvas,
          w,
          h,
          groundY,
          bodyFill,
          limbPaint,
          accentColor,
          handsMode: 0,
        );
        break;
      case SholatPosture.qiyamRead:
        _drawStanding(
          canvas,
          w,
          h,
          groundY,
          bodyFill,
          limbPaint,
          accentColor,
          handsMode: 1,
        );
        break;
      case SholatPosture.itidal:
        _drawStanding(
          canvas,
          w,
          h,
          groundY,
          bodyFill,
          limbPaint,
          accentColor,
          handsMode: 2,
        );
        break;
      case SholatPosture.qunut:
        _drawStanding(
          canvas,
          w,
          h,
          groundY,
          bodyFill,
          limbPaint,
          accentColor,
          handsMode: 3,
        );
        break;
      case SholatPosture.ruku:
        _drawRuku(canvas, w, h, groundY, bodyFill, limbPaint, accentColor);
        break;
      case SholatPosture.sujud1:
      case SholatPosture.sujud2:
      case SholatPosture.sujudTilawah:
        _drawSujud(
          canvas,
          w,
          h,
          groundY,
          bodyFill,
          limbPaint,
          accentColor,
          isSecond: posture == SholatPosture.sujud2,
          isTilawah: posture == SholatPosture.sujudTilawah,
        );
        break;
      case SholatPosture.dudukAntaraDuaSujud:
        _drawSitting(
          canvas,
          w,
          h,
          groundY,
          bodyFill,
          limbPaint,
          accentColor,
          variant: 0,
        );
        break;
      case SholatPosture.tasyahudAwal:
      case SholatPosture.tasyahudAkhir:
        _drawSitting(
          canvas,
          w,
          h,
          groundY,
          bodyFill,
          limbPaint,
          accentColor,
          variant: 1,
        );
        break;
      case SholatPosture.salam:
        _drawSitting(
          canvas,
          w,
          h,
          groundY,
          bodyFill,
          limbPaint,
          accentColor,
          variant: 2,
        );
        break;
      case SholatPosture.dzikir:
        _drawSitting(
          canvas,
          w,
          h,
          groundY,
          bodyFill,
          limbPaint,
          accentColor,
          variant: 3,
        );
        break;
    }
  }

  /// Standing variants:
  /// 0 = Takbir (hands beside ears),
  /// 1 = Qiyam sedekap (folded across chest),
  /// 2 = I'tidal (arms at sides),
  /// 3 = Qunut (palms open raised forward).
  void _drawStanding(
    Canvas canvas,
    double w,
    double h,
    double groundY,
    Paint bodyFill,
    Paint limbPaint,
    Color accent, {
    required int handsMode,
  }) {
    final double cx = w * 0.5;
    final double headR = w * 0.095;
    final Offset headCenter = Offset(cx, h * 0.21);

    // Kopiah / head
    canvas.drawCircle(headCenter, headR, bodyFill);
    canvas.drawArc(
      Rect.fromCircle(center: Offset(cx, headCenter.dy - headR * 0.15), radius: headR),
      math.pi,
      math.pi,
      false,
      Paint()
        ..color = accent
        ..style = PaintingStyle.fill,
    );

    // Torso/thobe trapezoid
    final Path gown = Path()
      ..moveTo(cx - w * 0.11, h * 0.34)
      ..lineTo(cx + w * 0.11, h * 0.34)
      ..lineTo(cx + w * 0.13, groundY - h * 0.04)
      ..lineTo(cx - w * 0.13, groundY - h * 0.04)
      ..close();
    canvas.drawPath(gown, bodyFill);

    // Feet
    canvas.drawLine(
      Offset(cx - w * 0.06, groundY - h * 0.04),
      Offset(cx - w * 0.08, groundY + h * 0.02),
      limbPaint,
    );
    canvas.drawLine(
      Offset(cx + w * 0.06, groundY - h * 0.04),
      Offset(cx + w * 0.08, groundY + h * 0.02),
      limbPaint,
    );

    final double shoulderY = h * 0.36;
    if (handsMode == 0) {
      // Takbiratul Ihram: raised beside ears
      canvas.drawLine(
        Offset(cx - w * 0.11, shoulderY),
        Offset(cx - w * 0.24, h * 0.26),
        limbPaint,
      );
      canvas.drawLine(
        Offset(cx - w * 0.24, h * 0.26),
        Offset(cx - w * 0.21, h * 0.17),
        limbPaint,
      );
      canvas.drawLine(
        Offset(cx + w * 0.11, shoulderY),
        Offset(cx + w * 0.24, h * 0.26),
        limbPaint,
      );
      canvas.drawLine(
        Offset(cx + w * 0.24, h * 0.26),
        Offset(cx + w * 0.21, h * 0.17),
        limbPaint,
      );
    } else if (handsMode == 1) {
      // Qiyam Sedekap: folded horizontally on upper torso in accent contrast
      final Paint armFold = Paint()
        ..color = accent
        ..strokeWidth = limbPaint.strokeWidth * 0.9
        ..strokeCap = StrokeCap.round;
      canvas.drawLine(
        Offset(cx - w * 0.11, shoulderY),
        Offset(cx - w * 0.16, h * 0.48),
        limbPaint,
      );
      canvas.drawLine(
        Offset(cx - w * 0.16, h * 0.48),
        Offset(cx + w * 0.08, h * 0.47),
        armFold,
      );
      canvas.drawLine(
        Offset(cx + w * 0.11, shoulderY),
        Offset(cx + w * 0.16, h * 0.48),
        limbPaint,
      );
      canvas.drawLine(
        Offset(cx + w * 0.16, h * 0.48),
        Offset(cx - w * 0.07, h * 0.50),
        armFold,
      );
    } else if (handsMode == 2) {
      // I'tidal: arms down cleanly at sides
      canvas.drawLine(
        Offset(cx - w * 0.11, shoulderY),
        Offset(cx - w * 0.17, h * 0.56),
        limbPaint,
      );
      canvas.drawLine(
        Offset(cx + w * 0.11, shoulderY),
        Offset(cx + w * 0.17, h * 0.56),
        limbPaint,
      );
    } else {
      // Qunut: open palms uplifted
      final Paint goldPaint = Paint()
        ..color = const Color(0xFFD4AF37)
        ..strokeWidth = limbPaint.strokeWidth * 0.85
        ..strokeCap = StrokeCap.round;
      canvas.drawLine(
        Offset(cx - w * 0.11, shoulderY),
        Offset(cx - w * 0.22, h * 0.44),
        limbPaint,
      );
      canvas.drawLine(
        Offset(cx - w * 0.22, h * 0.44),
        Offset(cx - w * 0.14, h * 0.36),
        goldPaint,
      );
      canvas.drawLine(
        Offset(cx + w * 0.11, shoulderY),
        Offset(cx + w * 0.22, h * 0.44),
        limbPaint,
      );
      canvas.drawLine(
        Offset(cx + w * 0.22, h * 0.44),
        Offset(cx + w * 0.14, h * 0.36),
        goldPaint,
      );
    }
  }

  /// Side profile Ruku' (facing right -> horizontal straight back, arms gripping knees).
  void _drawRuku(
    Canvas canvas,
    double w,
    double h,
    double groundY,
    Paint bodyFill,
    Paint limbPaint,
    Color accent,
  ) {
    final Offset ankle = Offset(w * 0.32, groundY + h * 0.01);
    final Offset hip = Offset(w * 0.33, h * 0.47);
    final Offset shoulder = Offset(w * 0.64, h * 0.47);
    final Offset head = Offset(w * 0.77, h * 0.48);
    final Offset knee = Offset(w * 0.34, h * 0.67);
    final Offset hand = Offset(w * 0.44, h * 0.67);

    // Legs
    canvas.drawLine(ankle, hip, limbPaint);
    // Flat horizontal torso (thick pill line)
    final Paint backPaint = Paint()
      ..color = figureColor
      ..strokeWidth = w * 0.14
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(hip, shoulder, backPaint);
    // Arms reaching down to grip knees
    canvas.drawLine(shoulder, hand, limbPaint);
    canvas.drawLine(hand, knee, Paint()
      ..color = accent
      ..strokeWidth = limbPaint.strokeWidth * 0.85
      ..strokeCap = StrokeCap.round);
    // Head
    canvas.drawCircle(head, w * 0.09, bodyFill);
  }

  /// Side profile Sujud (facing right -> knees down, forehead resting on mat).
  void _drawSujud(
    Canvas canvas,
    double w,
    double h,
    double groundY,
    Paint bodyFill,
    Paint limbPaint,
    Color accent, {
    required bool isSecond,
    required bool isTilawah,
  }) {
    final Offset toes = Offset(w * 0.18, groundY);
    final Offset knee = Offset(w * 0.33, groundY);
    final Offset hip = Offset(w * 0.36, h * 0.50);
    final Offset shoulder = Offset(w * 0.62, h * 0.69);
    final Offset palm = Offset(w * 0.67, groundY);
    final Offset forehead = Offset(w * 0.77, groundY - h * 0.04);

    // Legs bent neatly
    canvas.drawLine(toes, knee, limbPaint);
    canvas.drawLine(knee, hip, limbPaint);
    // Back angled down smoothly toward mat
    final Paint backPaint = Paint()
      ..color = figureColor
      ..strokeWidth = w * 0.13
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(hip, shoulder, backPaint);
    // Arms down to palms on floor
    canvas.drawLine(shoulder, palm, limbPaint);
    // Head bowing on sajadah
    canvas.drawCircle(forehead, w * 0.085, bodyFill);

    if (isTilawah) {
      canvas.drawCircle(
        Offset(w * 0.77, groundY - h * 0.18),
        w * 0.04,
        Paint()..color = const Color(0xFFD4AF37),
      );
    } else if (isSecond) {
      canvas.drawCircle(
        Offset(w * 0.24, h * 0.36),
        w * 0.035,
        Paint()..color = accent,
      );
    }
  }

  /// Seated variants:
  /// 0 = Duduk antara dua sujud (hands calmly on thighs),
  /// 1 = Tasyahud (right index finger raised forward in gold/emerald),
  /// 2 = Salam (head turning chevron indicators),
  /// 3 = Dzikir (palms lifted in dua).
  void _drawSitting(
    Canvas canvas,
    double w,
    double h,
    double groundY,
    Paint bodyFill,
    Paint limbPaint,
    Color accent, {
    required int variant,
  }) {
    final Offset feet = Offset(w * 0.28, groundY);
    final Offset hip = Offset(w * 0.34, groundY - h * 0.06);
    final Offset knee = Offset(w * 0.60, groundY - h * 0.01);
    final Offset shoulder = Offset(w * 0.38, h * 0.44);
    final Offset head = Offset(w * 0.40, h * 0.29);

    // Folded legs resting along sajadah
    canvas.drawLine(feet, knee, limbPaint);
    // Upright back
    final Paint backPaint = Paint()
      ..color = figureColor
      ..strokeWidth = w * 0.13
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(hip, shoulder, backPaint);
    // Thigh contour
    canvas.drawLine(hip, knee, limbPaint);
    // Head
    canvas.drawCircle(head, w * 0.09, bodyFill);

    if (variant == 0) {
      // Hands resting calmly near knee
      canvas.drawLine(shoulder, Offset(w * 0.52, h * 0.68), limbPaint);
      canvas.drawLine(
        Offset(w * 0.52, h * 0.68),
        Offset(w * 0.60, groundY - h * 0.05),
        limbPaint,
      );
    } else if (variant == 1) {
      // Tasyahud: right forearm extended forward + pointing index finger
      canvas.drawLine(shoulder, Offset(w * 0.54, h * 0.66), limbPaint);
      canvas.drawLine(
        Offset(w * 0.54, h * 0.66),
        Offset(w * 0.69, h * 0.59),
        Paint()
          ..color = accent
          ..strokeWidth = limbPaint.strokeWidth * 0.9
          ..strokeCap = StrokeCap.round,
      );
    } else if (variant == 2) {
      // Salam: hands resting + gentle turn arrows left & right of head
      canvas.drawLine(shoulder, Offset(w * 0.55, groundY - h * 0.06), limbPaint);
      final Paint arrowPaint = Paint()
        ..color = const Color(0xFFD4AF37)
        ..strokeWidth = math.max(1.5, w * 0.055)
        ..strokeCap = StrokeCap.round
        ..style = PaintingStyle.stroke;
      // Right turn arc & arrowhead
      canvas.drawArc(
        Rect.fromCenter(center: head, width: w * 0.38, height: h * 0.14),
        -0.3,
        0.9,
        false,
        arrowPaint,
      );
      canvas.drawArc(
        Rect.fromCenter(center: head, width: w * 0.38, height: h * 0.14),
        math.pi - 0.6,
        0.9,
        false,
        arrowPaint,
      );
    } else {
      // Dzikir: palms cupped & lifted in supplication
      canvas.drawLine(shoulder, Offset(w * 0.54, h * 0.52), limbPaint);
      canvas.drawLine(
        Offset(w * 0.54, h * 0.52),
        Offset(w * 0.67, h * 0.43),
        Paint()
          ..color = const Color(0xFFD4AF37)
          ..strokeWidth = limbPaint.strokeWidth * 0.85
          ..strokeCap = StrokeCap.round,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _SholatPosturePainter oldDelegate) {
    return oldDelegate.posture != posture ||
        oldDelegate.accentColor != accentColor ||
        oldDelegate.figureColor != figureColor ||
        oldDelegate.showMat != showMat;
  }
}

/// Prominent HUD displaying active Rakaat ("Rakaat X dari Y"), step dots,
/// Vocal rule (`Jahr` / `Sirr`), and current live Sholat Posture icon.
class PrayerRakaatAndPostureHud extends StatelessWidget {
  final int currentRakaatOneBased;
  final int totalRakaats;
  final SholatPosture posture;
  final PrayerSlotKind slotKind;
  final bool isSirriyah;
  final bool isId;
  final bool isDark;
  final bool compact;
  final VoidCallback? onTap;

  const PrayerRakaatAndPostureHud({
    super.key,
    required this.currentRakaatOneBased,
    required this.totalRakaats,
    required this.posture,
    required this.slotKind,
    required this.isSirriyah,
    required this.isId,
    required this.isDark,
    this.compact = false,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final Color emerald = const Color(0xFF10B981);
    final Color gold = const Color(0xFFD4AF37);
    final Color accent = isSirriyah ? const Color(0xFF38BDF8) : emerald;
    final Color bg = isDark
        ? Colors.white.withValues(alpha: 0.06)
        : const Color(0xFFF3EFE6);
    final Color border = accent.withValues(alpha: isDark ? 0.36 : 0.45);
    final Color fg = isDark ? Colors.white : const Color(0xFF1A1F24);
    final Color muted = isDark ? Colors.white70 : Colors.black54;

    final String slotText =
        slotKind == PrayerSlotKind.custom ? 'Rakaat' : slotKind.label(isId: isId);
    final String vocalTag = slotKind.isFiveDailyFardhu
        ? (isSirriyah ? '• Sirr' : '• Jahr')
        : '';

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: Container(
          padding: EdgeInsets.symmetric(
            horizontal: compact ? 10 : 14,
            vertical: compact ? 6 : 8,
          ),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: border),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Live Sholat Posture Illustration Badge
              Container(
                width: compact ? 36 : 42,
                height: compact ? 36 : 42,
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: accent.withValues(alpha: 0.45)),
                ),
                alignment: Alignment.center,
                child: PrayerPostureAvatar(
                  posture: posture,
                  size: compact ? 32 : 38,
                  accentColor: accent,
                  figureColor: fg,
                ),
              ),
              SizedBox(width: compact ? 8 : 10),

              // Prominent "RAKAAT X / Y" + Posture label + Step Dots
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '${isId ? "Rakaat" : "Rakaat"} $currentRakaatOneBased / $totalRakaats',
                        style: TextStyle(
                          color: isDark ? const Color(0xFFFDE68A) : const Color(0xFF92400E),
                          fontSize: compact ? 12.5 : 14,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.2,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 1.5,
                        ),
                        decoration: BoxDecoration(
                          color: accent.withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          '$slotText $vocalTag'.trim(),
                          style: TextStyle(
                            color: isDark
                                ? (isSirriyah
                                    ? const Color(0xFF7DD3FC)
                                    : const Color(0xFF6EE7B7))
                                : const Color(0xFF065F46),
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 3),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        posture.label(isId: isId),
                        style: TextStyle(
                          color: muted,
                          fontSize: compact ? 11 : 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(width: 8),
                      for (int i = 1; i <= totalRakaats; i++) ...[
                        if (i > 1) const SizedBox(width: 4),
                        AnimatedContainer(
                          duration: const Duration(milliseconds: 220),
                          width: i == currentRakaatOneBased ? 16 : 8,
                          height: 6,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(99),
                            color: i < currentRakaatOneBased
                                ? emerald
                                : i == currentRakaatOneBased
                                    ? gold
                                    : fg.withValues(alpha: 0.18),
                          ),
                        ),
                      ],
                    ],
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

/// Interactive post-Salam Dzikir Ba'da Sholat panel with 33x Tasbih/Tahmid/Takbir counter
/// & Daily 5-Waktu completion tracker pills.
class PrayerBadaSholatDzikirPanel extends StatefulWidget {
  final PrayerSlotKind activeSlot;
  final bool isId;
  final Color primaryText;
  final Color mutedText;

  const PrayerBadaSholatDzikirPanel({
    super.key,
    required this.activeSlot,
    required this.isId,
    required this.primaryText,
    required this.mutedText,
  });

  @override
  State<PrayerBadaSholatDzikirPanel> createState() =>
      _PrayerBadaSholatDzikirPanelState();
}

class _PrayerBadaSholatDzikirPanelState
    extends State<PrayerBadaSholatDzikirPanel> {
  int _tasbihStep = 0; // 0 = Subhanallah (33), 1 = Alhamdulillah (33), 2 = Allahu Akbar (33), 3 = Done
  int _count = 0;

  static const _dhikrArabic = [
    'سُبْحَانَ اللَّهِ',
    'الْحَمْدُ لِلَّهِ',
    'اللَّهُ أَكْبَرُ',
    'لَا إِلَٰهَ إِلَّا اللَّهُ وَحْدَهُ لَا شَرِيكَ لَهُ',
  ];

  static const _dhikrLatin = [
    'Subhanallah',
    'Alhamdulillah',
    'Allahu Akbar',
    'La ilaha illallahu wahdahu la syarikalah...',
  ];

  void _incrementTasbih() {
    setState(() {
      if (_tasbihStep >= 3) {
        _tasbihStep = 0;
        _count = 1;
        return;
      }
      _count++;
      if (_count >= 33) {
        _count = 0;
        _tasbihStep++;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final bool isId = widget.isId;
    const Color gold = Color(0xFFD4AF37);
    const Color emerald = Color(0xFF10B981);

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        // 1. Dzikir Tasbih 33x Interactive Card
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.05),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: gold.withValues(alpha: 0.35)),
          ),
          child: Column(
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  PrayerPostureAvatar(
                    posture: SholatPosture.dzikir,
                    size: 30,
                    accentColor: gold,
                    figureColor: widget.primaryText,
                  ),
                  const SizedBox(width: 8),
                  Text(
                    isId ? 'Dzikir Ba\'da Sholat' : 'Post-Prayer Adhkar',
                    style: TextStyle(
                      color: gold,
                      fontSize: 13.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                'أَسْتَغْفِرُ اللَّهَ الْعَظِيمَ (×٣) • اللَّهُمَّ أَنْتَ السَّلَامُ وَمِنْكَ السَّلَامُ',
                textDirection: TextDirection.rtl,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontFamily: QuranTypography.quranWordsFont,
                  fontSize: 17,
                  color: widget.primaryText.withValues(alpha: 0.86),
                ),
              ),
              const SizedBox(height: 10),
              InkWell(
                onTap: _incrementTasbih,
                borderRadius: BorderRadius.circular(14),
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: emerald.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: emerald.withValues(alpha: 0.45)),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _dhikrArabic[_tasbihStep],
                              textDirection: TextDirection.rtl,
                              style: TextStyle(
                                fontFamily: QuranTypography.quranWordsFont,
                                fontSize: 20,
                                color: widget.primaryText,
                              ),
                            ),
                            Text(
                              _dhikrLatin[_tasbihStep],
                              style: TextStyle(
                                color: widget.mutedText,
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: emerald,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          _tasbihStep < 3
                              ? '$_count / 33'
                              : (isId ? 'Ulang' : 'Reset'),
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 13,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),

        const SizedBox(height: 10),

        // 2. Daily 5-Waktu Checklist Row
        ValueListenableBuilder<Set<PrayerSlotKind>>(
          valueListenable: PrayerScheduleService.instance.completedTodayNotifier,
          builder: (context, completedSet, _) {
            const slots = [
              PrayerSlotKind.subuh,
              PrayerSlotKind.dzuhur,
              PrayerSlotKind.ashar,
              PrayerSlotKind.maghrib,
              PrayerSlotKind.isya,
            ];
            return Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.04),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: Colors.white12),
              ),
              child: Column(
                children: [
                  Text(
                    isId
                        ? 'Checklist Sholat 5 Waktu Hari Ini (${completedSet.length}/5)'
                        : 'Today\'s 5-Prayer Tracker (${completedSet.length}/5)',
                    style: TextStyle(
                      color: widget.mutedText,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    alignment: WrapAlignment.center,
                    children: [
                      for (final slot in slots)
                        FilterChip(
                          visualDensity: VisualDensity.compact,
                          selected: completedSet.contains(slot),
                          selectedColor: emerald,
                          checkmarkColor: Colors.white,
                          backgroundColor: Colors.white.withValues(alpha: 0.06),
                          side: BorderSide(
                            color: slot == widget.activeSlot
                                ? gold
                                : Colors.white24,
                          ),
                          label: Text(
                            slot.label(isId: isId),
                            style: TextStyle(
                              color: completedSet.contains(slot)
                                  ? Colors.white
                                  : widget.primaryText,
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          onSelected: (_) {
                            PrayerScheduleService.instance
                                .toggleSlotCompleted(slot);
                          },
                        ),
                    ],
                  ),
                ],
              ),
            );
          },
        ),
      ],
    );
  }
}
