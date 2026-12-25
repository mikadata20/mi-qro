import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'pitch_maqam_analyzer.dart';

/// Shared Colorful Pro Studio palette aligned with MI-Hafiz Studio's joyful,
/// high-clarity aesthetic while keeping deep sapphire-indigo audio monitors.
class StudioPalette {
  StudioPalette._();

  static const Color bgDeep = Color(0xFFF0F7FF);
  static const Color bgCanvas = Color(0xFFF8FAFC);
  static const Color surface = Color(0xFFFFFFFF);
  static const Color surfaceElevated = Color(0xFFEEF5FF);
  static const Color border = Color(0xFFD6E4F5);
  static const Color cyan = Color(0xFF0D9488);
  static const Color sky = Color(0xFF0284C7);
  static const Color proBlue = Color(0xFF2563EB);
  static const Color violet = Color(0xFF7C3AED);
  static const Color pink = Color(0xFFEC4899);
  static const Color recordRed = Color(0xFFEF4444);
  static const Color gold = Color(0xFFD97706);
  static const Color goldGlow = Color(0xFFF59E0B);
  static const Color stageBgTop = Color(0xFF0F172A);
  static const Color stageBgBot = Color(0xFF1E1B4B);
  static const Color accEmerald = Color(0xFF10B981);
  static const Color accAmber = Color(0xFFF59E0B);
  static const Color accCoral = Color(0xFFF43F5E);
  static const Color emerald = Color(0xFF10B981);
  static const Color textPrimary = Color(0xFF0F172A);
  static const Color textSecondary = Color(0xFF475569);
  static const Color textMuted = Color(0xFF64748B);

  /// 3-zone cent accuracy color matching Practice Studio reference:
  /// <= 50c (0.50 st): emerald, <= 100c (1.00 st): amber, > 100c: coral red.
  static Color accuracyColorForSemitones(double absErrSemitones) {
    if (absErrSemitones <= 0.50) return accEmerald;
    if (absErrSemitones <= 1.00) return accAmber;
    return accCoral;
  }

  static const List<String> _noteNames = [
    'C',
    'C#',
    'D',
    'D#',
    'E',
    'F',
    'F#',
    'G',
    'G#',
    'A',
    'A#',
    'B',
  ];

  /// Converts a frequency [hz] into standard MIDI note + octave string (e.g. `D3`, `C4`).
  static String hzToNoteLabel(double hz) {
    if (hz <= 0) return '—';
    final midi = (69.0 + 12.0 * (math.log(hz / 440.0) / math.ln2)).round();
    final name = _noteNames[((midi % 12) + 12) % 12];
    final octave = (midi ~/ 12) - 1;
    return '$name$octave';
  }
}

/// Dark piano-roll live pitch visualizer with chromatic note gutter, right cent axis,
/// optional Maqam scale snap corridors, gold reference ribbon, and live/recorded pitch curve.
class DawPitchCanvasPainter extends CustomPainter {
  final MaqamPhrasePreset preset;
  final TilawahMaqam maqam;
  final double tonicHz;
  final List<double?> timelineSemitones;
  final double? playbackProgress;
  final bool showSemitoneGrid;
  final bool snapToMaqamScale;
  final double verticalZoom;
  final double horizontalZoom;
  final bool isCompact;
  final bool hasActiveReference;
  final double? comfortMinSemitone;
  final double? comfortMaxSemitone;
  final List<NaghamClipNote> clipNotes;
  final double? abLoopStart;
  final double? abLoopEnd;
  final double totalDurationSec;
  final bool isScrollingActive;

  const DawPitchCanvasPainter({
    required this.preset,
    required this.maqam,
    required this.tonicHz,
    required this.timelineSemitones,
    this.playbackProgress,
    this.showSemitoneGrid = true,
    this.snapToMaqamScale = true,
    this.verticalZoom = 1.0,
    this.horizontalZoom = 1.0,
    this.isCompact = false,
    this.hasActiveReference = true,
    this.comfortMinSemitone,
    this.comfortMaxSemitone,
    this.clipNotes = const [],
    this.abLoopStart,
    this.abLoopEnd,
    this.totalDurationSec = 8.0,
    this.isScrollingActive = false,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final bgRect = Offset.zero & size;
    canvas.drawRect(
      bgRect,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [StudioPalette.stageBgTop, StudioPalette.stageBgBot],
        ).createShader(bgRect),
    );

    final double leftGutter = isCompact ? 34.0 : 40.0;
    final double rightGutter = isCompact ? 42.0 : 54.0;
    final double plotW = math.max(20.0, size.width - leftGutter - rightGutter);
    final double plotH = math.max(20.0, size.height - 16.0);
    const double topPad = 8.0;

    // Subtle gutter shading
    canvas.drawRect(
      Rect.fromLTWH(0, 0, leftGutter, size.height),
      Paint()..color = const Color(0xFF110E0A),
    );
    canvas.drawRect(
      Rect.fromLTWH(size.width - rightGutter, 0, rightGutter, size.height),
      Paint()..color = const Color(0xFF110E0A),
    );

    final double zV = verticalZoom.clamp(0.7, 1.8);
    final bool hasTimedRef = preset.timedSemitones.length >= 2;
    double? dMin;
    double? dMax;
    if (hasActiveReference) {
      if (hasTimedRef) {
        for (final v in preset.timedSemitones) {
          if (v == null) continue;
          dMin = dMin == null ? v : math.min(dMin, v);
          dMax = dMax == null ? v : math.max(dMax, v);
        }
      } else {
        for (final v in preset.curveSemitones) {
          dMin = dMin == null ? v : math.min(dMin, v);
          dMax = dMax == null ? v : math.max(dMax, v);
        }
      }
    }
    for (final v in timelineSemitones) {
      if (v == null) continue;
      dMin = dMin == null ? v : math.min(dMin, v);
      dMax = dMax == null ? v : math.max(dMax, v);
    }
    final double centerSt =
        (dMin != null && dMax != null) ? (dMin + dMax) * 0.5 : 3.5;
    final double rawSpan =
        (dMin != null && dMax != null) ? (dMax - dMin + 5.0) : 16.0;
    final double halfSpan = (math.max(11.0, rawSpan) * 0.5) / zV;
    final double minSt = centerSt - halfSpan;
    final double maxSt = centerSt + halfSpan;

    // 60fps scrolling time-window (playhead rests at ~68% while scrolling)
    final double recordedSec = timelineSemitones.length * 0.032;
    final double clipSec = math.max(
      1.0,
      math.max(totalDurationSec, recordedSec),
    );
    final double zH = horizontalZoom.clamp(0.7, 2.0);
    final bool useScrollWindow = isScrollingActive && playbackProgress != null;
    final double windowSec = useScrollWindow
        ? math.min(clipSec, (9.5 / zH).clamp(4.0, 20.0))
        : clipSec;
    final double curSec =
        (playbackProgress ?? 0.0).clamp(0.0, 1.0) * clipSec;
    final double viewStartSec = useScrollWindow
        ? (curSec - 0.68 * windowSec).clamp(0.0, math.max(0.0, clipSec - windowSec))
        : 0.0;
    double secToX(double sec) {
      if (useScrollWindow) {
        return leftGutter + ((sec - viewStartSec) / windowSec) * plotW;
      }
      return leftGutter + (sec / clipSec) * plotW * zH;
    }

    double stToY(double st) {
      final frac = ((st - minSt) / (maxSt - minSt)).clamp(0.0, 1.0);
      return topPad + plotH * (1.0 - frac);
    }

    // 1. Optional vocal comfort band
    if (comfortMinSemitone != null && comfortMaxSemitone != null) {
      final yTop = stToY(comfortMaxSemitone!);
      final yBot = stToY(comfortMinSemitone!);
      if (yBot > yTop) {
        canvas.drawRect(
          Rect.fromLTRB(leftGutter, yTop, leftGutter + plotW, yBot),
          Paint()..color = StudioPalette.cyan.withValues(alpha: 0.05),
        );
      }
    }

    // 2. Vertical beat / time gridlines
    final int vLines = ((isCompact ? 6 : 12) * horizontalZoom.clamp(0.7, 2.0)).round();
    final vGridPaint = Paint()
      ..color = const Color(0xFF18202D)
      ..strokeWidth = 1.0;
    for (int i = 0; i <= vLines; i++) {
      final x = leftGutter + (i / math.max(1, vLines)) * plotW;
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), vGridPaint);
    }

    // 3. Horizontal chromatic semitone gridlines & left note labels
    final hGridPaint = Paint()
      ..color = const Color(0xFF1D2636)
      ..strokeWidth = 1.0;
    final zeroLinePaint = Paint()
      ..color = StudioPalette.textMuted.withValues(alpha: 0.5)
      ..strokeWidth = 1.25;

    final int startSt = minSt.ceil();
    final int endSt = maxSt.floor();
    for (int st = startSt; st <= endSt; st++) {
      final y = stToY(st.toDouble());
      final isZero = st == 0;
      if (isZero) {
        canvas.drawRect(
          Rect.fromLTRB(
            leftGutter,
            math.max(0.0, y - 9),
            leftGutter + plotW,
            math.min(size.height, y + 9),
          ),
          Paint()..color = StudioPalette.sky.withValues(alpha: 0.05),
        );
      }
      canvas.drawLine(
        Offset(leftGutter, y),
        Offset(leftGutter + plotW, y),
        isZero ? zeroLinePaint : hGridPaint,
      );

      // Show every semitone or alternating labels on extreme zoom-out to avoid crowding
      if (zV >= 0.85 || st % 2 == 0) {
        final double hz = tonicHz * math.pow(2.0, st / 12.0);
        final String label = showSemitoneGrid
            ? StudioPalette.hzToNoteLabel(hz)
            : (st == 0 ? 'Qar' : (st > 0 ? '+$st' : '$st'));
        final tp = TextPainter(
          text: TextSpan(
            text: label,
            style: TextStyle(
              fontFamily: 'cairo',
              fontSize: isCompact ? 9.5 : 10.5,
              fontWeight: isZero ? FontWeight.w800 : FontWeight.w600,
              color: isZero
                  ? const Color(0xFFF8FAFC)
                  : const Color(0xFF94A3B8),
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        tp.paint(canvas, Offset(6, y - tp.height / 2));
      }
    }

    // 4. Microtonal Maqam scale snap corridors (# Snap)
    final degrees = PitchMaqamAnalyzer.maqamScaleDegrees[maqam] ??
        const [0.0, 2.0, 3.0, 5.0, 7.0];
    if (snapToMaqamScale) {
      final snapPaint = Paint()
        ..color = StudioPalette.cyan.withValues(alpha: 0.22)
        ..strokeWidth = 1.1;
      for (final d in degrees) {
        if (d < minSt || d > maxSt) continue;
        final y = stToY(d);
        canvas.drawLine(
          Offset(leftGutter, y),
          Offset(leftGutter + plotW, y),
          snapPaint,
        );
        final bool isQuarter = ((d * 2).round() % 2 != 0);
        if (isQuarter) {
          canvas.drawCircle(
            Offset(leftGutter + 5, y),
            2.2,
            Paint()..color = StudioPalette.cyan.withValues(alpha: 0.85),
          );
        }
      }
    }

    // 5. Right-side cents scale gutter (+50¢ / 0 cents / -50¢)
    _drawCentLabel(canvas, '+50¢', size.width - rightGutter + 6, topPad + 8);
    _drawCentLabel(
      canvas,
      '0 cents',
      size.width - rightGutter + 6,
      stToY(0.0).clamp(24.0, size.height - 24.0),
      highlight: true,
    );
    _drawCentLabel(
      canvas,
      '-50¢',
      size.width - rightGutter + 6,
      size.height - 14.0,
    );

    canvas.save();
    canvas.clipRect(Rect.fromLTWH(leftGutter, 0, plotW, size.height));

    // 6. Golden reference melody corridor + stroke (time-aligned segmented when real Qari PCM exists)
    final curve = preset.curveSemitones;
    final timed = preset.timedSemitones;
    if (hasActiveReference && hasTimedRef) {
      final int n = timed.length;
      final double refDur = totalDurationSec > 0 ? totalDurationSec : clipSec;
      int segStart = -1;

      void flushSegment(int startIdx, int endIdx) {
        if (endIdx < startIdx) return;
        if (startIdx == endIdx) {
          final double t = startIdx / math.max(1, n - 1);
          final double sec = t * refDur;
          final double x = secToX(sec);
          final double y = stToY(timed[startIdx]!);
          final bool played = playbackProgress != null && sec <= curSec;
          canvas.drawCircle(
            Offset(x, y),
            2.6,
            Paint()
              ..color = played
                  ? const Color(0xFF34D399)
                  : StudioPalette.goldGlow,
          );
          return;
        }
        final fullPath = Path();
        final playedPath = Path();
        bool startedPlayed = false;
        final bandTop = Path();
        final bandBot = <Offset>[];

        for (int i = startIdx; i <= endIdx; i++) {
          final double v = timed[i]!;
          final double t = i / math.max(1, n - 1);
          final double sec = t * refDur;
          final double x = secToX(sec);
          final double y = stToY(v);
          final double yUpper = stToY(v + 0.50);
          final double yLower = stToY(v - 0.50);
          if (i == startIdx) {
            fullPath.moveTo(x, y);
            bandTop.moveTo(x, yUpper);
          } else {
            fullPath.lineTo(x, y);
            bandTop.lineTo(x, yUpper);
          }
          bandBot.add(Offset(x, yLower));

          if (playbackProgress != null && sec <= curSec) {
            if (!startedPlayed) {
              playedPath.moveTo(x, y);
              startedPlayed = true;
            } else {
              playedPath.lineTo(x, y);
            }
          }
        }
        for (int i = bandBot.length - 1; i >= 0; i--) {
          bandTop.lineTo(bandBot[i].dx, bandBot[i].dy);
        }
        bandTop.close();

        canvas.drawPath(
          bandTop,
          Paint()..color = StudioPalette.goldGlow.withValues(alpha: 0.12),
        );
        canvas.drawPath(
          fullPath,
          Paint()
            ..color = StudioPalette.goldGlow.withValues(alpha: 0.24)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 6.5
            ..strokeCap = StrokeCap.round
            ..strokeJoin = StrokeJoin.round,
        );
        canvas.drawPath(
          fullPath,
          Paint()
            ..color = StudioPalette.goldGlow
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.3
            ..strokeCap = StrokeCap.round
            ..strokeJoin = StrokeJoin.round,
        );
        if (startedPlayed) {
          canvas.drawPath(
            playedPath,
            Paint()
              ..color = const Color(0xFF34D399).withValues(alpha: 0.36)
              ..style = PaintingStyle.stroke
              ..strokeWidth = 7.5
              ..strokeCap = StrokeCap.round
              ..strokeJoin = StrokeJoin.round,
          );
          canvas.drawPath(
            playedPath,
            Paint()
              ..color = const Color(0xFF34D399)
              ..style = PaintingStyle.stroke
              ..strokeWidth = 2.8
              ..strokeCap = StrokeCap.round
              ..strokeJoin = StrokeJoin.round,
          );
        }
      }

      for (int i = 0; i < n; i++) {
        if (timed[i] != null) {
          if (segStart < 0) segStart = i;
        } else if (segStart >= 0) {
          flushSegment(segStart, i - 1);
          segStart = -1;
        }
      }
      if (segStart >= 0) {
        flushSegment(segStart, n - 1);
      }
    } else if (hasActiveReference && curve.length >= 2) {
      final refPath = Path();
      final bandTop = Path();
      final bandBot = <Offset>[];

      for (int i = 0; i < curve.length; i++) {
        final t = i / (curve.length - 1);
        final x = secToX(t * totalDurationSec);
        final y = stToY(curve[i]);
        final yUpper = stToY(curve[i] + 0.55);
        final yLower = stToY(curve[i] - 0.55);
        if (i == 0) {
          refPath.moveTo(x, y);
          bandTop.moveTo(x, yUpper);
        } else {
          refPath.lineTo(x, y);
          bandTop.lineTo(x, yUpper);
        }
        bandBot.add(Offset(x, yLower));
      }
      for (int i = bandBot.length - 1; i >= 0; i--) {
        bandTop.lineTo(bandBot[i].dx, bandBot[i].dy);
      }
      bandTop.close();

      canvas.drawPath(
        bandTop,
        Paint()..color = StudioPalette.goldGlow.withValues(alpha: 0.11),
      );
      canvas.drawPath(
        refPath,
        Paint()
          ..color = StudioPalette.goldGlow.withValues(alpha: 0.26)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 7.0
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round,
      );
      canvas.drawPath(
        refPath,
        Paint()
          ..color = StudioPalette.goldGlow
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.4
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round,
      );
    }

    // 7. User pitch trace curve (time-aligned at ~31.25 Hz, 3-zone cent accuracy)
    if (timelineSemitones.isNotEmpty) {
      Offset? prevPt;
      double? lastVoicedY;
      Offset? lastHeadPt;
      Color lastHeadColor = StudioPalette.sky;

      for (int i = 0; i < timelineSemitones.length; i++) {
        final double? st = timelineSemitones[i];
        if (st == null) {
          prevPt = null;
          continue;
        }
        final double sampleSec = i * 0.032;
        final double t = (sampleSec / math.max(1.0, totalDurationSec)).clamp(0.0, 1.0);
        final double x = secToX(sampleSec);
        final double y = stToY(st);
        final pt = Offset(x, y);

        Color segColor = StudioPalette.sky;
        if (hasActiveReference && curve.isNotEmpty) {
          final targetSt = preset.targetAtProgress(t);
          final err = (st - targetSt).abs();
          segColor = StudioPalette.accuracyColorForSemitones(err);
        }

        if (prevPt != null) {
          canvas.drawLine(
            prevPt,
            pt,
            Paint()
              ..color = segColor.withValues(alpha: 0.35)
              ..strokeWidth = 5.5
              ..strokeCap = StrokeCap.round,
          );
          canvas.drawLine(
            prevPt,
            pt,
            Paint()
              ..color = segColor
              ..strokeWidth = 2.5
              ..strokeCap = StrokeCap.round,
          );
        }
        prevPt = pt;
        lastVoicedY = y;
        lastHeadPt = pt;
        lastHeadColor = segColor;
      }

      if (lastHeadPt != null && lastVoicedY != null) {
        canvas.drawCircle(
          lastHeadPt,
          6.5,
          Paint()..color = lastHeadColor.withValues(alpha: 0.32),
        );
        canvas.drawCircle(
          lastHeadPt,
          3.5,
          Paint()..color = Colors.white,
        );
      }
    }

    // 8. Pinned timestamped note flags
    for (final note in clipNotes) {
      final nx = secToX(note.progress.clamp(0.0, 1.0) * totalDurationSec);
      canvas.drawLine(
        Offset(nx, 0),
        Offset(nx, size.height),
        Paint()
          ..color = StudioPalette.gold.withValues(alpha: 0.45)
          ..strokeWidth = 1.0,
      );
      canvas.drawCircle(
        Offset(nx, 10),
        3.5,
        Paint()..color = StudioPalette.gold,
      );
    }

    // 9. A-B sub-phrase loop region & markers
    if (abLoopStart != null) {
      final xA = secToX(abLoopStart!.clamp(0.0, 1.0) * totalDurationSec);
      if (abLoopEnd != null && abLoopEnd! > abLoopStart!) {
        final xB = secToX(abLoopEnd!.clamp(0.0, 1.0) * totalDurationSec);
        canvas.drawRect(
          Rect.fromLTRB(xA, 0, xB, size.height),
          Paint()..color = StudioPalette.cyan.withValues(alpha: 0.08),
        );
        canvas.drawLine(
          Offset(xB, 0),
          Offset(xB, size.height),
          Paint()
            ..color = StudioPalette.cyan.withValues(alpha: 0.75)
            ..strokeWidth = 1.4,
        );
      }
      canvas.drawLine(
        Offset(xA, 0),
        Offset(xA, size.height),
        Paint()
          ..color = StudioPalette.cyan.withValues(alpha: 0.75)
          ..strokeWidth = 1.4,
      );
    }

    // 10. Light-blue vertical playhead beam + live glowing pitch dot on reference curve
    final double playX = secToX(curSec);
    final bool hasPlayPos = playbackProgress != null;
    canvas.drawLine(
      Offset(playX, 0),
      Offset(playX, size.height),
      Paint()
        ..color = StudioPalette.sky.withValues(alpha: hasPlayPos ? 0.28 : 0.12)
        ..strokeWidth = 7.0,
    );
    canvas.drawLine(
      Offset(playX, 0),
      Offset(playX, size.height),
      Paint()
        ..color = StudioPalette.sky.withValues(alpha: hasPlayPos ? 0.95 : 0.50)
        ..strokeWidth = 1.6,
    );
    final double normPos =
        (curSec / math.max(1.0, totalDurationSec)).clamp(0.0, 1.0);
    final double? timedDotSt =
        (hasActiveReference && hasTimedRef) ? preset.timedTargetAtProgress(normPos) : null;
    if (hasActiveReference && hasTimedRef) {
      if (timedDotSt != null) {
        final double dotY = stToY(timedDotSt);
        // Subtle horizontal pitch guide back to the left note axis
        canvas.drawLine(
          Offset(leftGutter, dotY),
          Offset(playX, dotY),
          Paint()
            ..color = const Color(0xFF34D399).withValues(alpha: 0.42)
            ..strokeWidth = 1.2,
        );
        canvas.drawCircle(
          Offset(playX, dotY),
          10.0,
          Paint()
            ..color = const Color(0xFF34D399).withValues(alpha: hasPlayPos ? 0.34 : 0.18),
        );
        canvas.drawCircle(
          Offset(playX, dotY),
          5.0,
          Paint()..color = const Color(0xFF34D399),
        );
        canvas.drawCircle(
          Offset(playX, dotY),
          2.2,
          Paint()..color = Colors.white,
        );
      } else if (hasPlayPos) {
        // Soft dim ring on playhead during Qari silence/breath pause
        final double fallbackY = stToY(preset.targetAtProgress(normPos));
        canvas.drawCircle(
          Offset(playX, fallbackY),
          4.5,
          Paint()
            ..color = StudioPalette.sky.withValues(alpha: 0.35)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.5,
        );
      }
    } else {
      final double dotY = (hasActiveReference && curve.length >= 2)
          ? stToY(preset.targetAtProgress(normPos))
          : 8.0;
      canvas.drawCircle(
        Offset(playX, dotY),
        8.0,
        Paint()
          ..color =
              StudioPalette.recordRed.withValues(alpha: hasPlayPos ? 0.38 : 0.20),
      );
      canvas.drawCircle(
        Offset(playX, dotY),
        4.2,
        Paint()..color = StudioPalette.recordRed,
      );
    }

    canvas.restore();
  }

  void _drawCentLabel(
    Canvas canvas,
    String text,
    double x,
    double y, {
    bool highlight = false,
  }) {
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          fontFamily: 'cairo',
          fontSize: isCompact ? 8.5 : 9.5,
          fontWeight: highlight ? FontWeight.w800 : FontWeight.w600,
          color: highlight
              ? const Color(0xFFF8FAFC)
              : const Color(0xFF94A3B8),
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, Offset(x, y - tp.height / 2));
  }

  @override
  bool shouldRepaint(covariant DawPitchCanvasPainter oldDelegate) {
    return oldDelegate.timelineSemitones != timelineSemitones ||
        oldDelegate.playbackProgress != playbackProgress ||
        oldDelegate.preset.id != preset.id ||
        oldDelegate.preset.timedSemitones.length != preset.timedSemitones.length ||
        oldDelegate.preset.waveformBars.length != preset.waveformBars.length ||
        oldDelegate.maqam != maqam ||
        oldDelegate.tonicHz != tonicHz ||
        oldDelegate.showSemitoneGrid != showSemitoneGrid ||
        oldDelegate.snapToMaqamScale != snapToMaqamScale ||
        oldDelegate.verticalZoom != verticalZoom ||
        oldDelegate.horizontalZoom != horizontalZoom ||
        oldDelegate.hasActiveReference != hasActiveReference ||
        oldDelegate.clipNotes.length != clipNotes.length ||
        oldDelegate.abLoopStart != abLoopStart ||
        oldDelegate.abLoopEnd != abLoopEnd ||
        (oldDelegate.totalDurationSec - totalDurationSec).abs() > 0.05 ||
        oldDelegate.isScrollingActive != isScrollingActive;
  }
}

/// Synchronized bottom studio waveform bar strip with played cyan gradient & playhead handle.
class DawWaveformStripPainter extends CustomPainter {
  final List<double> bars;
  final double progress;
  final List<double> referenceCurve;
  final bool hasActiveReference;
  final String seedKey;
  final double? abLoopStart;
  final double? abLoopEnd;

  const DawWaveformStripPainter({
    required this.bars,
    required this.progress,
    this.referenceCurve = const [],
    this.hasActiveReference = true,
    this.seedKey = '',
    this.abLoopStart,
    this.abLoopEnd,
  });

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRRect(
      RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(6)),
      Paint()..color = const Color(0xFF0C1017),
    );

    final int count = math.max(48, (size.width / 4.2).floor().clamp(48, 120));
    final List<double> effectiveBars;
    if (bars.isNotEmpty) {
      effectiveBars = bars;
    } else if (hasActiveReference) {
      effectiveBars = _buildReferenceSilhouette(count);
    } else {
      effectiveBars = List<double>.filled(count, 0.08);
    }

    final double midY = size.height / 2.0;
    final double maxHalfH = (size.height - 8.0) / 2.0;
    final double barSlot = size.width / effectiveBars.length;
    final double barW = math.max(1.5, barSlot * 0.56);
    final double pFrac = progress.clamp(0.0, 1.0);
    final double playX = pFrac * size.width;

    // Baseline hairline
    canvas.drawLine(
      Offset(0, midY),
      Offset(size.width, midY),
      Paint()..color = const Color(0xFF1F2837),
    );

    for (int i = 0; i < effectiveBars.length; i++) {
      final double x = i * barSlot + (barSlot - barW) / 2.0;
      final double amp = effectiveBars[i].clamp(0.06, 1.0);
      final double h = math.max(2.0, amp * maxHalfH);
      final bool isPlayed = x <= playX && (bars.isNotEmpty || pFrac > 0.0);
      final paint = Paint()
        ..color = isPlayed
            ? StudioPalette.sky
            : (bars.isNotEmpty || hasActiveReference
                ? const Color(0xFF526075)
                : const Color(0xFF283244));
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(x, midY - h, barW, h * 2.0),
          const Radius.circular(1.2),
        ),
        paint,
      );
    }

    // A-B sub-phrase loop highlight & markers
    if (abLoopStart != null) {
      final xA = abLoopStart!.clamp(0.0, 1.0) * size.width;
      if (abLoopEnd != null && abLoopEnd! > abLoopStart!) {
        final xB = abLoopEnd!.clamp(0.0, 1.0) * size.width;
        canvas.drawRect(
          Rect.fromLTRB(xA, 0, xB, size.height),
          Paint()..color = StudioPalette.cyan.withValues(alpha: 0.14),
        );
        canvas.drawLine(
          Offset(xB, 0),
          Offset(xB, size.height),
          Paint()
            ..color = StudioPalette.cyan
            ..strokeWidth = 1.5,
        );
      }
      canvas.drawLine(
        Offset(xA, 0),
        Offset(xA, size.height),
        Paint()
          ..color = StudioPalette.cyan
          ..strokeWidth = 1.5,
      );
    }

    // Vertical white playhead marker
    canvas.drawLine(
      Offset(playX, 0),
      Offset(playX, size.height),
      Paint()
        ..color = Colors.white
        ..strokeWidth = 1.6,
    );
    canvas.drawCircle(
      Offset(playX.clamp(4.0, size.width - 4.0), 4.5),
      4.0,
      Paint()..color = Colors.white,
    );
  }

  List<double> _buildReferenceSilhouette(int count) {
    final hash = seedKey.codeUnits.fold<int>(17, (a, b) => a * 31 + b);
    final out = <double>[];
    for (int i = 0; i < count; i++) {
      final t = i / math.max(1, count - 1);
      final double env = math.sin(t * math.pi).clamp(0.15, 1.0);
      final double wave = 0.45 +
          0.32 * math.sin(t * 24.0 + (hash % 13)) +
          0.20 * math.cos(t * 53.0 + (hash % 7));
      final double contourBoost = referenceCurve.isEmpty
          ? 0.0
          : (referenceCurve[(t * (referenceCurve.length - 1))
                      .round()
                      .clamp(0, referenceCurve.length - 1)]
                  .abs() /
              28.0);
      out.add(((wave * env) + contourBoost).clamp(0.10, 0.96));
    }
    return out;
  }

  @override
  bool shouldRepaint(covariant DawWaveformStripPainter oldDelegate) {
    return oldDelegate.bars != bars ||
        oldDelegate.progress != progress ||
        oldDelegate.hasActiveReference != hasActiveReference ||
        oldDelegate.seedKey != seedKey ||
        oldDelegate.abLoopStart != abLoopStart ||
        oldDelegate.abLoopEnd != abLoopEnd;
  }
}

/// Dual segmented LED studio VU level meter (-50dB .. 0dB) with peak hold.
class DawVuMeterPainter extends CustomPainter {
  final double levelDb;
  final double peakHoldDb;
  final bool showScale;

  const DawVuMeterPainter({
    required this.levelDb,
    required this.peakHoldDb,
    this.showScale = true,
  });

  @override
  void paint(Canvas canvas, Size size) {
    const int segments = 24;
    const double gap = 2.0;
    final double segW =
        math.max(2.0, (size.width - (segments - 1) * gap) / segments);
    final double barH = showScale ? 5.0 : math.min(6.0, (size.height - 4) / 2);

    final double normLevel = ((levelDb + 54.0) / 54.0).clamp(0.0, 1.0);
    final double normPeak = ((peakHoldDb + 54.0) / 54.0).clamp(0.0, 1.0);
    final int activeSegs = (normLevel * segments).round();
    final int peakSeg = (normPeak * (segments - 1)).round().clamp(0, segments - 1);

    for (int ch = 0; ch < 2; ch++) {
      final double y = ch * (barH + 3.0);
      // Slight subtle stereo offset purely for authentic twin-bar feel
      final int chActive = ch == 0
          ? activeSegs
          : math.max(0, activeSegs - (activeSegs > 2 ? 1 : 0));

      for (int s = 0; s < segments; s++) {
        final double x = s * (segW + gap);
        final double frac = s / segments;
        final Color baseColor = frac >= 0.84
            ? StudioPalette.recordRed
            : (frac >= 0.62 ? StudioPalette.gold : StudioPalette.emerald);
        final bool isLit = s < chActive || (normPeak > 0.05 && s == peakSeg);

        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(x, y, segW, barH),
            const Radius.circular(1.2),
          ),
          Paint()
            ..color = isLit ? baseColor : const Color(0xFF1F2735),
        );
      }
    }

    if (showScale) {
      const labels = ['-50', '-36', '-18', '-9', '-3', '0'];
      final double labelY = barH * 2 + 5.0;
      for (int i = 0; i < labels.length; i++) {
        final frac = i / (labels.length - 1);
        final tp = TextPainter(
          text: TextSpan(
            text: labels[i],
            style: const TextStyle(
              fontFamily: 'cairo',
              fontSize: 8.5,
              color: StudioPalette.textMuted,
              fontWeight: FontWeight.w600,
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        final x = (frac * (size.width - tp.width)).clamp(0.0, size.width - tp.width);
        tp.paint(canvas, Offset(x, labelY));
      }
    }
  }

  @override
  bool shouldRepaint(covariant DawVuMeterPainter oldDelegate) {
    return (oldDelegate.levelDb - levelDb).abs() > 0.4 ||
        (oldDelegate.peakHoldDb - peakHoldDb).abs() > 0.4 ||
        oldDelegate.showScale != showScale;
  }
}

/// Dark comparison overlay graph used in the Analyze tab (Gold reference vs User take).
class DawComparePitchPainter extends CustomPainter {
  final List<double> referenceCurve;
  final List<double> userCurve;
  final double? playbackProgress;

  const DawComparePitchPainter({
    required this.referenceCurve,
    required this.userCurve,
    this.playbackProgress,
  });

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRRect(
      RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(10)),
      Paint()..color = const Color(0xFF111827),
    );

    const double padX = 12.0;
    const double padY = 12.0;
    final double w = math.max(10.0, size.width - padX * 2);
    final double h = math.max(10.0, size.height - padY * 2);

    // Subtle grid
    final gridPaint = Paint()..color = const Color(0xFF1D2636);
    for (int i = 0; i <= 4; i++) {
      final y = padY + (i / 4) * h;
      canvas.drawLine(Offset(padX, y), Offset(padX + w, y), gridPaint);
    }

    const double minSt = -4.0;
    const double maxSt = 12.5;
    double stToY(double st) {
      final frac = ((st - minSt) / (maxSt - minSt)).clamp(0.0, 1.0);
      return padY + h * (1.0 - frac);
    }

    if (referenceCurve.length >= 2) {
      final p = Path();
      for (int i = 0; i < referenceCurve.length; i++) {
        final x = padX + (i / (referenceCurve.length - 1)) * w;
        final y = stToY(referenceCurve[i]);
        if (i == 0) {
          p.moveTo(x, y);
        } else {
          p.lineTo(x, y);
        }
      }
      canvas.drawPath(
        p,
        Paint()
          ..color = StudioPalette.gold
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.2
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round,
      );
    }

    if (userCurve.length >= 2) {
      Offset? prevPt;
      for (int i = 0; i < userCurve.length; i++) {
        final frac = i / (userCurve.length - 1);
        final x = padX + frac * w;
        final y = stToY(userCurve[i]);
        final pt = Offset(x, y);
        Color segColor = StudioPalette.cyan;
        if (referenceCurve.length >= 2) {
          final refPos = frac * (referenceCurve.length - 1);
          final lo = refPos.floor().clamp(0, referenceCurve.length - 1);
          final hi = (lo + 1).clamp(0, referenceCurve.length - 1);
          final refSt = referenceCurve[lo] +
              (referenceCurve[hi] - referenceCurve[lo]) * (refPos - lo);
          segColor = StudioPalette.accuracyColorForSemitones(
              (userCurve[i] - refSt).abs());
        }
        if (prevPt != null) {
          canvas.drawLine(
            prevPt,
            pt,
            Paint()
              ..color = segColor.withValues(alpha: 0.30)
              ..strokeWidth = 5.0
              ..strokeCap = StrokeCap.round,
          );
          canvas.drawLine(
            prevPt,
            pt,
            Paint()
              ..color = segColor
              ..strokeWidth = 2.4
              ..strokeCap = StrokeCap.round,
          );
        }
        prevPt = pt;
      }
    }

    if (playbackProgress != null) {
      final px = padX + playbackProgress!.clamp(0.0, 1.0) * w;
      canvas.drawLine(
        Offset(px, padY - 4),
        Offset(px, size.height - padY + 4),
        Paint()
          ..color = StudioPalette.sky.withValues(alpha: 0.92)
          ..strokeWidth = 1.6,
      );
    }
  }

  @override
  bool shouldRepaint(covariant DawComparePitchPainter oldDelegate) {
    return oldDelegate.referenceCurve != referenceCurve ||
        oldDelegate.userCurve != userCurve ||
        oldDelegate.playbackProgress != playbackProgress;
  }
}

/// Compact sparkline of recent `/10` scores on the active clip.
class DawScoreTrendPainter extends CustomPainter {
  final List<double> scoresOutOf10;

  const DawScoreTrendPainter({required this.scoresOutOf10});

  @override
  void paint(Canvas canvas, Size size) {
    if (scoresOutOf10.isEmpty) return;
    const double pad = 4.0;
    final double w = math.max(8.0, size.width - pad * 2);
    final double h = math.max(8.0, size.height - pad * 2);

    final path = Path();
    final pts = <Offset>[];
    final denom = math.max(1, scoresOutOf10.length - 1);
    for (int i = 0; i < scoresOutOf10.length; i++) {
      final x = scoresOutOf10.length == 1
          ? pad + w * 0.5
          : pad + (i / denom) * w;
      final norm = (scoresOutOf10[i] / 10.0).clamp(0.0, 1.0);
      final y = pad + h * (1.0 - norm);
      final pt = Offset(x, y);
      pts.add(pt);
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    if (pts.length >= 2) {
      canvas.drawPath(
        path,
        Paint()
          ..color = StudioPalette.goldGlow
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.0
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round,
      );
    }
    for (int i = 0; i < pts.length; i++) {
      final isLast = i == pts.length - 1;
      canvas.drawCircle(
        pts[i],
        isLast ? 3.5 : 2.3,
        Paint()
          ..color = isLast ? StudioPalette.accEmerald : StudioPalette.goldGlow,
      );
    }
  }

  @override
  bool shouldRepaint(covariant DawScoreTrendPainter oldDelegate) {
    return oldDelegate.scoresOutOf10 != scoresOutOf10;
  }
}
