import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:qvp_flutter/qvp_flutter.dart';
import 'package:share_plus/share_plus.dart';

import '../audio/quran_audio_service.dart';
import '../core/app_state.dart';
import 'mushaf_trace_service.dart';

/// Static painters invoked in `QvpPage` layout coordinate space.
class MushafTracePainters {
  MushafTracePainters._();

  static const double _qalamAngleRad = 38.0 * math.pi / 180.0;
  static final double _nibDx = math.cos(_qalamAngleRad);
  static final double _nibDy = -math.sin(_qalamAngleRad);

  /// Draws My Traceable Quran style horizontal notebook ruled lines between
  /// every printed Quran line, plus soft golden wash on completed ayahs and
  /// a subtle spotlight band on the next ayah to trace.
  static void paintGuideUnderlay(
    Canvas canvas,
    QvpPage page,
    QvpLayout? layout, {
    required bool isDark,
    required MushafTraceService trace,
  }) {
    if (page.isDisposed) return;
    final l = layout ?? page.currentLayout ?? page.readLayout();
    if (l == null) return;

    final double contentW = l.contentW;
    if (contentW <= 0) return;

    final progress = trace.pageProgress(page);
    final completedKeys = progress.completedKeysOnPage;
    final nextAyah = progress.nextAyah;

    // 1. Group word vertical bounds per line so ruled lines align cleanly to all 15 rows
    final lineMinY = <int, double>{};
    final lineMaxY = <int, double>{};
    final completedBoxesByLine = <int, List<Rect>>{};

    for (final w in page.words) {
      try {
        final b = page.wordBoxView(w.index, layout: l);
        if (b.x1 <= b.x0 || b.y1 <= b.y0) continue;
        final prevMin = lineMinY[w.line];
        final prevMax = lineMaxY[w.line];
        lineMinY[w.line] = prevMin == null ? b.y0 : math.min(prevMin, b.y0);
        lineMaxY[w.line] = prevMax == null ? b.y1 : math.max(prevMax, b.y1);

        final keyStr = '${w.surah}:${w.ayah}';
        if (completedKeys.contains(keyStr)) {
          (completedBoxesByLine[w.line] ??= []).add(
            Rect.fromLTRB(b.x0, b.y0, b.x1, b.y1),
          );
        }
      } catch (_) {}
    }

    // 2. Soft emerald/gold celebration tint behind completed ayahs
    if (completedBoxesByLine.isNotEmpty) {
      final donePaint = Paint()
        ..style = PaintingStyle.fill
        ..color = (isDark ? const Color(0xFF10B981) : const Color(0xFF059669))
            .withValues(alpha: isDark ? 0.12 : 0.08);
      for (final rects in completedBoxesByLine.values) {
        for (final r in rects) {
          canvas.drawRRect(
            RRect.fromRectAndRadius(
              r.inflate(1.5),
              const Radius.circular(3.0),
            ),
            donePaint,
          );
        }
      }
    }

    // 3. Subtle focus frame behind the next untraced ayah
    if (nextAyah != null) {
      final focusPaint = Paint()
        ..style = PaintingStyle.fill
        ..color = (isDark ? const Color(0xFF38BDF8) : const Color(0xFF0EA5E9))
            .withValues(alpha: isDark ? 0.08 : 0.055);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          nextAyah.bounds.inflate(2.0),
          const Radius.circular(4.0),
        ),
        focusPaint,
      );
    }

    // 4. Iconic MTQ horizontal notebook guide lines (sky-blue thin rules + soft baseline)
    if (trace.guideLinesEnabled && lineMinY.isNotEmpty) {
      final double marginX = math.max(4.0, contentW * 0.02);
      final double xStart = marginX;
      final double xEnd = contentW - marginX;

      final borderLinePaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.65
        ..color = (isDark ? const Color(0xFF38BDF8) : const Color(0xFF0284C7))
            .withValues(alpha: isDark ? 0.22 : 0.24);

      final baselinePaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.45
        ..color = (isDark ? const Color(0xFF94A3B8) : const Color(0xFF0EA5E9))
            .withValues(alpha: isDark ? 0.14 : 0.13);

      final sortedLines = lineMinY.keys.toList()..sort();
      for (final ln in sortedLines) {
        final topY = lineMinY[ln]!;
        final botY = lineMaxY[ln]!;
        final lineH = botY - topY;
        if (lineH <= 1.0) continue;

        // Bottom separator rule (like MTQ printed blue rule under every line)
        final ruleY = botY + 1.8;
        canvas.drawLine(Offset(xStart, ruleY), Offset(xEnd, ruleY), borderLinePaint);

        // Subtle calligraphy baseline kursi at ~66% down the row
        final kursiY = topY + lineH * 0.66;
        canvas.drawLine(Offset(xStart, kursiY), Offset(xEnd, kursiY), baselinePaint);
      }
    }
  }

  /// Paints all completed strokes, the active live stroke, and golden celebration
  /// rings on completed ayah medallions in `QvpPage` layout coordinate space.
  static void paintStrokesAndMedals(
    Canvas canvas, {
    required QvpPage page,
    required MushafTraceService trace,
    required bool isDark,
  }) {
    if (page.isDisposed) return;

    // 1. Golden halo ring around completed ayah medallions
    final completedKeys = trace.pageProgress(page).completedKeysOnPage;
    if (completedKeys.isNotEmpty) {
      try {
        final marks = page.ayahMarksView();
        final haloFill = Paint()
          ..style = PaintingStyle.fill
          ..color = const Color(0xFFF59E0B).withValues(alpha: isDark ? 0.24 : 0.20);
        final haloStroke = Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.15
          ..color = const Color(0xFFF59E0B).withValues(alpha: 0.90);

        for (final m in marks) {
          if (completedKeys.contains('${m.surah}:${m.ayah}')) {
            final center = Offset(m.cx, m.cy);
            final rad = math.max(m.r * 1.08, 6.0);
            canvas.drawCircle(center, rad, haloFill);
            canvas.drawCircle(center, rad, haloStroke);
          }
        }
      } catch (_) {}
    }

    // 2. Saved strokes
    final strokes = trace.strokesForPage(page.page);
    for (final s in strokes) {
      _paintStroke(canvas, s);
    }

    // 3. Active in-progress stroke
    final active = trace.activeStrokeForPage(page.page);
    if (active != null) {
      _paintStroke(canvas, active);
    }
  }

  static void _paintStroke(Canvas canvas, MushafTraceStroke stroke) {
    final pts = stroke.points;
    if (pts.isEmpty) return;

    if (stroke.nib == MushafTraceNib.qalam) {
      _paintQalamStroke(canvas, pts, stroke.color, stroke.width);
    } else {
      _paintRoundStroke(canvas, pts, stroke.color, stroke.width);
    }
  }

  /// Authentic oblique 38° reed-pen (Qalam) calligraphy ribbon renderer.
  static void _paintQalamStroke(
    Canvas canvas,
    List<Offset> pts,
    Color color,
    double width,
  ) {
    final double halfNib = width * 0.72;
    final Offset nibVec = Offset(_nibDx * halfNib, _nibDy * halfNib);
    final fillPaint = Paint()
      ..color = color
      ..style = PaintingStyle.fill
      ..isAntiAlias = true;

    if (pts.length == 1) {
      final p = pts.first;
      final dotPath = Path()
        ..moveTo(p.dx - nibVec.dx, p.dy - nibVec.dy)
        ..lineTo(p.dx + nibVec.dx, p.dy + nibVec.dy)
        ..lineTo(p.dx + nibVec.dx + 0.6, p.dy + nibVec.dy + 0.6)
        ..lineTo(p.dx - nibVec.dx + 0.6, p.dy - nibVec.dy + 0.6)
        ..close();
      canvas.drawPath(dotPath, fillPaint);
      return;
    }

    // Sweep oblique quad ribbon along smoothed stroke points
    for (int i = 0; i < pts.length - 1; i++) {
      final p0 = pts[i];
      final p1 = pts[i + 1];
      final quad = Path()
        ..moveTo(p0.dx - nibVec.dx, p0.dy - nibVec.dy)
        ..lineTo(p0.dx + nibVec.dx, p0.dy + nibVec.dy)
        ..lineTo(p1.dx + nibVec.dx, p1.dy + nibVec.dy)
        ..lineTo(p1.dx - nibVec.dx, p1.dy - nibVec.dy)
        ..close();
      canvas.drawPath(quad, fillPaint);
    }
  }

  /// Smooth quadratic midpoint Bezier ink stroke.
  static void _paintRoundStroke(
    Canvas canvas,
    List<Offset> pts,
    Color color,
    double width,
  ) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = width
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..isAntiAlias = true;

    if (pts.length == 1) {
      canvas.drawCircle(
        pts.first,
        width * 0.5,
        Paint()
          ..color = color
          ..style = PaintingStyle.fill
          ..isAntiAlias = true,
      );
      return;
    }

    final path = Path()..moveTo(pts.first.dx, pts.first.dy);
    for (int i = 1; i < pts.length - 1; i++) {
      final mid = Offset(
        (pts[i].dx + pts[i + 1].dx) * 0.5,
        (pts[i].dy + pts[i + 1].dy) * 0.5,
      );
      path.quadraticBezierTo(pts[i].dx, pts[i].dy, mid.dx, mid.dy);
    }
    path.lineTo(pts.last.dx, pts.last.dy);
    canvas.drawPath(path, paint);
  }
  /// Draws the glowing draggable Kotak Bidik Lup (target frame) on the full
  /// Mushaf overview so the user sees the exact magnified region in real time.
  static void paintLoupeTargetFrame(
    Canvas canvas, {
    required Rect targetRect,
    required double zoomFactor,
    required bool isDark,
  }) {
    final Color accent =
        isDark ? const Color(0xFF38BDF8) : const Color(0xFF0284C7);
    final Color emerald =
        isDark ? const Color(0xFF34D399) : const Color(0xFF059669);

    final rrect = RRect.fromRectAndRadius(targetRect, const Radius.circular(4.0));

    // Soft translucent cyan wash inside the target frame
    canvas.drawRRect(
      rrect,
      Paint()
        ..style = PaintingStyle.fill
        ..color = accent.withValues(alpha: isDark ? 0.14 : 0.09),
    );

    // Crisp glowing outline
    canvas.drawRRect(
      rrect,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.35
        ..color = accent.withValues(alpha: 0.92),
    );

    // 4 high-contrast corner L-brackets (viewfinder feel)
    final bracketPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.4
      ..strokeCap = StrokeCap.round
      ..color = emerald;
    final double arm = math.min(9.0, math.min(targetRect.width, targetRect.height) * 0.28);

    // Top-left
    canvas.drawLine(targetRect.topLeft, targetRect.topLeft + Offset(arm, 0), bracketPaint);
    canvas.drawLine(targetRect.topLeft, targetRect.topLeft + Offset(0, arm), bracketPaint);
    // Top-right
    canvas.drawLine(targetRect.topRight, targetRect.topRight + Offset(-arm, 0), bracketPaint);
    canvas.drawLine(targetRect.topRight, targetRect.topRight + Offset(0, arm), bracketPaint);
    // Bottom-left
    canvas.drawLine(targetRect.bottomLeft, targetRect.bottomLeft + Offset(arm, 0), bracketPaint);
    canvas.drawLine(targetRect.bottomLeft, targetRect.bottomLeft + Offset(0, -arm), bracketPaint);
    // Bottom-right
    canvas.drawLine(targetRect.bottomRight, targetRect.bottomRight + Offset(-arm, 0), bracketPaint);
    canvas.drawLine(targetRect.bottomRight, targetRect.bottomRight + Offset(0, -arm), bracketPaint);

    // Tiny magnification pill tag at top-right corner of the frame
    final tp = TextPainter(
      text: TextSpan(
        text: '${zoomFactor.toStringAsFixed(1)}×',
        style: const TextStyle(
          fontFamily: 'cairo',
          fontSize: 6.5,
          fontWeight: FontWeight.w900,
          color: Colors.white,
          height: 1.0,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    final pillRect = Rect.fromLTWH(
      targetRect.right - tp.width - 7.0,
      targetRect.top - tp.height - 4.5,
      tp.width + 7.0,
      tp.height + 3.5,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(pillRect, const Radius.circular(3.5)),
      Paint()..color = accent,
    );
    tp.paint(canvas, Offset(pillRect.left + 3.5, pillRect.top + 1.8));
  }

  /// Renders razor-sharp native vector Quran calligraphy, MTQ guide lines,
  /// completed ayah halos, and live user strokes inside the Kotak Lup viewport
  /// at ANY magnification (zero bitmap blur, 120fps).
  static void paintLoupeVectorCalligraphy(
    Canvas canvas,
    Size viewportSize, {
    required QvpPage page,
    required Rect visibleLayoutRect,
    required Color baseInkColor,
    required bool isDark,
    required MushafTraceService trace,
  }) {
    if (page.isDisposed ||
        visibleLayoutRect.width <= 1.0 ||
        visibleLayoutRect.height <= 1.0) {
      return;
    }

    final l = page.currentLayout ?? page.readLayout();
    if (l == null) return;

    final double sx = viewportSize.width / visibleLayoutRect.width;
    final double sy = viewportSize.height / visibleLayoutRect.height;
    final double scale = math.min(sx, sy);

    // Center the layout rect cleanly inside the Loupe viewport
    final double drawW = visibleLayoutRect.width * scale;
    final double drawH = visibleLayoutRect.height * scale;
    final double padX = (viewportSize.width - drawW) * 0.5;
    final double padY = (viewportSize.height - drawH) * 0.5;

    canvas.save();
    canvas.clipRect(Offset.zero & viewportSize);
    canvas.translate(
      padX - visibleLayoutRect.left * scale,
      padY - visibleLayoutRect.top * scale,
    );
    canvas.scale(scale, scale);

    // 1. MTQ guide lines, kursi baseline & ayah spotlight wash
    paintGuideUnderlay(
      canvas,
      page,
      l,
      isDark: isDark,
      trace: trace,
    );

    // 2. Ultra-sharp native vector Arabic calligraphy glyphs in the visible vertical band
    final double opacity = trace.mushafInkOpacity;
    if (opacity > 0.001) {
      final inkPaint = Paint()
        ..color = baseInkColor.withValues(alpha: opacity)
        ..style = PaintingStyle.fill
        ..isAntiAlias = true;

      try {
        final draws = page.layoutDrawList(
          bandTop: math.max(0.0, visibleLayoutRect.top - 28.0),
          bandBottom: visibleLayoutRect.bottom + 28.0,
        );
        final places = page.layoutPlacements();
        final double ls = l.scale;
        int curPlacement = -1;
        bool open = false;
        for (final d in draws) {
          if (d.placement != curPlacement) {
            if (open) canvas.restore();
            canvas.save();
            final q = d.placement < places.length
                ? places[d.placement]
                : QvpPlacement.identity;
            canvas.translate(l.offsetX + q.dx * ls, l.offsetY + q.dy * ls);
            canvas.scale(ls * q.kx, ls * q.ky);
            open = true;
            curPlacement = d.placement;
          }
          canvas.drawPath(page.path(d.path), inkPaint);
        }
        if (open) canvas.restore();
      } catch (_) {}
    }

    // 3. Saved + live user calligraphy strokes & golden completion halos
    paintStrokesAndMedals(
      canvas,
      page: page,
      trace: trace,
      isDark: isDark,
    );

    canvas.restore();
  }
}

/// High-FPS isolated CustomPainter that renders saved + live strokes aligned
/// directly over [QvpPageView] using [viewCtrl]'s live fit transform, plus
/// the glowing Kotak Bidik Lup target frame when Loupe Mode is active.
class _MushafTraceStrokePainter extends CustomPainter {
  final QvpPage page;
  final QvpViewController viewCtrl;
  final MushafTraceService trace;
  final bool isDark;

  _MushafTraceStrokePainter({
    required this.page,
    required this.viewCtrl,
    required this.trace,
    required this.isDark,
  }) : super(
          repaint: Listenable.merge([
            trace.canvasRevision,
            trace.loupeRectNotifier,
          ]),
        );

  @override
  void paint(Canvas canvas, Size size) {
    if (page.isDisposed) return;
    final double scale = viewCtrl.scale;
    if (scale <= 0) return;

    canvas.save();
    canvas.translate(viewCtrl.offsetX, viewCtrl.offsetY);
    canvas.scale(scale, scale);
    MushafTracePainters.paintStrokesAndMedals(
      canvas,
      page: page,
      trace: trace,
      isDark: isDark,
    );
    if (trace.isLoupeActive) {
      final loupeRect = trace.loupeRectNotifier.value;
      if (loupeRect != null) {
        MushafTracePainters.paintLoupeTargetFrame(
          canvas,
          targetRect: loupeRect,
          zoomFactor: trace.loupeZoom,
          isDark: isDark,
        );
      }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_MushafTraceStrokePainter old) =>
      old.page != page || old.isDark != isDark || old.viewCtrl != viewCtrl;
}

/// Interactive host wrapping the current Mushaf page when Trace Mode is ON.
/// Supports zero-latency 1-finger/stylus calligraphy drawing, palm rejection,
/// smooth 2-finger pinch-to-zoom (1.0x–3.5x) & pan, 1-tap Focus Ayah zoom,
/// and HD PNG export of the traced page.
class MushafTraceInteractiveHost extends StatefulWidget {
  final QvpPage page;
  final QvpViewController viewCtrl;
  final bool isDark;
  final double loupeReservedBottom;
  final ValueChanged<bool>? onZoomChanged;
  final Widget child;

  const MushafTraceInteractiveHost({
    super.key,
    required this.page,
    required this.viewCtrl,
    required this.isDark,
    this.loupeReservedBottom = 0.0,
    this.onZoomChanged,
    required this.child,
  });

  @override
  State<MushafTraceInteractiveHost> createState() =>
      MushafTraceInteractiveHostState();
}

class MushafTraceInteractiveHostState extends State<MushafTraceInteractiveHost>
    with SingleTickerProviderStateMixin {
  final GlobalKey _exportBoundaryKey = GlobalKey();

  // Smooth zoom & pan transform state
  double _zoomScale = 1.0;
  Offset _panOffset = Offset.zero;
  Size _viewportSize = Size.zero;

  // Multi-touch pointer tracking
  final Map<int, Offset> _pointers = {};
  int? _drawingPointerId;
  DateTime? _strokeStartTime;
  bool _isPinching = false;
  double _pinchStartScale = 1.0;
  Offset _pinchStartPan = Offset.zero;
  Offset _pinchStartFocal = Offset.zero;
  double _pinchStartDist = 1.0;

  // Smooth Focus-Ayah / Reset animation
  late final AnimationController _zoomAnimCtrl;
  double _animFromScale = 1.0;
  double _animToScale = 1.0;
  Offset _animFromPan = Offset.zero;
  Offset _animToPan = Offset.zero;

  bool _lastReportedZoomed = false;

  bool get isZoomed => _zoomScale > 1.05;

  void _notifyZoomIfChanged() {
    final zoomed = isZoomed;
    if (zoomed != _lastReportedZoomed) {
      _lastReportedZoomed = zoomed;
      widget.onZoomChanged?.call(zoomed);
    }
  }

  // Loupe overview drag & auto-shift state
  int? _loupeDragPointerId;

  @override
  void initState() {
    super.initState();
    _zoomAnimCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 280),
    )..addListener(() {
        final t = Curves.easeOutCubic.transform(_zoomAnimCtrl.value);
        setState(() {
          _zoomScale = ui.lerpDouble(_animFromScale, _animToScale, t) ?? 1.0;
          _panOffset = Offset.lerp(_animFromPan, _animToPan, t) ?? Offset.zero;
        });
        _notifyZoomIfChanged();
      });
    MushafTraceService.instance.loupeRectNotifier.addListener(_onLoupeRectMoved);
    unawaited(
      MushafTraceService.instance.ensurePageLoaded(
        widget.page.page,
        qvpPage: widget.page,
      ),
    );
  }

  void _onLoupeRectMoved() {
    if (!mounted || !MushafTraceService.instance.isLoupeActive) return;
    setState(() {});
  }

  @override
  void didUpdateWidget(MushafTraceInteractiveHost oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.page.page != widget.page.page) {
      _zoomScale = 1.0;
      _panOffset = Offset.zero;
      _pointers.clear();
      _drawingPointerId = null;
      _loupeDragPointerId = null;
      _isPinching = false;
      _notifyZoomIfChanged();
      unawaited(
        MushafTraceService.instance.ensurePageLoaded(
          widget.page.page,
          qvpPage: widget.page,
        ),
      );
    }
  }

  @override
  void dispose() {
    MushafTraceService.instance.loupeRectNotifier.removeListener(_onLoupeRectMoved);
    _zoomAnimCtrl.dispose();
    super.dispose();
  }

  void resetZoom() {
    _animateZoomTo(1.0, Offset.zero);
  }

  /// Toggles 1-tap Auto-Zoom Fokus Ayat (2.15x centered on next untraced ayah).
  void toggleFocusZoom() {
    if (isZoomed) {
      resetZoom();
      return;
    }
    final progress = MushafTraceService.instance.pageProgress(widget.page);
    final next = progress.nextAyah;
    if (next == null || _viewportSize.isEmpty || widget.viewCtrl.scale <= 0) {
      _animateZoomTo(1.85, Offset.zero);
      return;
    }
    final double targetScale = 2.15;
    final Offset centerViewPx = Offset(
      widget.viewCtrl.offsetX + next.bounds.center.dx * widget.viewCtrl.scale,
      widget.viewCtrl.offsetY + next.bounds.center.dy * widget.viewCtrl.scale,
    );
    final Offset desiredPan = Offset(
      _viewportSize.width * 0.5 - centerViewPx.dx * targetScale,
      _viewportSize.height * 0.44 - centerViewPx.dy * targetScale,
    );
    _animateZoomTo(targetScale, _clampPan(desiredPan, targetScale));
  }

  void _animateZoomTo(double targetScale, Offset targetPan) {
    _animFromScale = _zoomScale;
    _animToScale = targetScale;
    _animFromPan = _panOffset;
    _animToPan = _clampPan(targetPan, targetScale);
    _zoomAnimCtrl.forward(from: 0.0);
  }

  Offset _clampPan(Offset pan, double scale) {
    if (_viewportSize.isEmpty || scale <= 1.0) return Offset.zero;
    final double minX = _viewportSize.width * (1.0 - scale);
    final double minY = _viewportSize.height * (1.0 - scale);
    return Offset(
      pan.dx.clamp(minX, 0.0),
      pan.dy.clamp(minY, 0.0),
    );
  }

  double _computeLoupeOverviewShiftY() {
    final trace = MushafTraceService.instance;
    if (!trace.isLoupeActive ||
        widget.loupeReservedBottom <= 0 ||
        _viewportSize.height <= 0 ||
        widget.viewCtrl.scale <= 0) {
      return 0.0;
    }
    final rect = trace.loupeRectNotifier.value;
    if (rect == null) return 0.0;
    final double visibleH =
        math.max(120.0, _viewportSize.height - widget.loupeReservedBottom);
    final double targetCenterY =
        widget.viewCtrl.offsetY + rect.center.dy * widget.viewCtrl.scale;
    final double comfortableMaxY = visibleH * 0.66;
    if (targetCenterY <= comfortableMaxY) return 0.0;
    final double desiredShift = comfortableMaxY - targetCenterY;
    final double maxShift = -widget.loupeReservedBottom;
    return desiredShift.clamp(maxShift, 0.0);
  }

  Offset? _widgetToLayout(Offset widgetPos) {
    final double qScale = widget.viewCtrl.scale;
    if (qScale <= 0) return null;
    final trace = MushafTraceService.instance;
    final double shiftY = trace.isLoupeActive ? _computeLoupeOverviewShiftY() : 0.0;
    final double effZoom = trace.isLoupeActive ? 1.0 : _zoomScale;
    final Offset effPan =
        trace.isLoupeActive ? Offset(0.0, shiftY) : _panOffset;
    // Invert outer zoom/pan transform first
    final double unzoomedX = (widgetPos.dx - effPan.dx) / effZoom;
    final double unzoomedY = (widgetPos.dy - effPan.dy) / effZoom;
    // Invert QvpPageView fit transform to exact QvpPage layout space
    return Offset(
      (unzoomedX - widget.viewCtrl.offsetX) / qScale,
      (unzoomedY - widget.viewCtrl.offsetY) / qScale,
    );
  }

  void _repositionLoupeToLayoutPt(Offset layoutPt) {
    final trace = MushafTraceService.instance;
    final cur = trace.loupeRectNotifier.value;
    if (cur == null) return;
    final l = widget.page.currentLayout ?? widget.page.readLayout();
    final double contentW = l?.contentW ?? widget.page.width;
    final double contentH = l?.contentH ?? widget.page.height;
    final double padX = cur.width * 0.14;
    final double padY = cur.height * 0.16;
    final double minLeft = -padX;
    final double maxLeft = math.max(minLeft, contentW - cur.width + padX);
    final double minTop = -padY;
    final double maxTop = math.max(minTop, contentH - cur.height + padY);
    final double left = (layoutPt.dx - cur.width * 0.5).clamp(minLeft, maxLeft);
    final double top = (layoutPt.dy - cur.height * 0.5).clamp(minTop, maxTop);
    trace.updateLoupeRect(
      Rect.fromLTWH(left, top, cur.width, cur.height),
      page: widget.page,
    );
  }

  void _onPointerDown(PointerDownEvent e) {
    _pointers[e.pointer] = e.localPosition;
    final trace = MushafTraceService.instance;

    // When Kotak Lup is open, touching/dragging the top Mushaf repositions the
    // glowing Kotak Bidik target frame directly to any ayah/word!
    if (trace.isLoupeActive) {
      final layoutPt = _widgetToLayout(e.localPosition);
      if (layoutPt != null) {
        _loupeDragPointerId = e.pointer;
        _repositionLoupeToLayoutPt(layoutPt);
      }
      return;
    }

    if (_pointers.length >= 2) {
      // Entering 2-finger pinch/pan mode: cancel accidental stray stroke if started < 160ms ago
      if (_drawingPointerId != null) {
        final started = _strokeStartTime;
        if (started != null &&
            DateTime.now().difference(started).inMilliseconds < 160) {
          trace.cancelActiveStroke();
        } else {
          trace.endStroke(pageNum: widget.page.page, qvpPage: widget.page);
        }
        _drawingPointerId = null;
      }
      _startPinch();
      return;
    }

    // Palm rejection: ignore finger touches when stylusOnly is enabled
    if (trace.stylusOnly &&
        e.kind != PointerDeviceKind.stylus &&
        e.kind != PointerDeviceKind.invertedStylus &&
        e.kind != PointerDeviceKind.mouse) {
      return;
    }

    final layoutPt = _widgetToLayout(e.localPosition);
    if (layoutPt == null) return;
    _drawingPointerId = e.pointer;
    _strokeStartTime = DateTime.now();
    trace.beginStroke(
      pageNum: widget.page.page,
      layoutPoint: layoutPt,
      isDark: widget.isDark,
      qvpPage: widget.page,
    );
  }

  void _onPointerMove(PointerMoveEvent e) {
    if (!_pointers.containsKey(e.pointer)) return;
    _pointers[e.pointer] = e.localPosition;

    if (MushafTraceService.instance.isLoupeActive) {
      if (_loupeDragPointerId == e.pointer) {
        final layoutPt = _widgetToLayout(e.localPosition);
        if (layoutPt != null) {
          _repositionLoupeToLayoutPt(layoutPt);
        }
      }
      return;
    }

    if (_isPinching && _pointers.length >= 2) {
      _updatePinch();
      return;
    }

    if (_drawingPointerId == e.pointer) {
      final layoutPt = _widgetToLayout(e.localPosition);
      if (layoutPt == null) return;
      MushafTraceService.instance.appendStrokePoint(
        pageNum: widget.page.page,
        layoutPoint: layoutPt,
        qvpPage: widget.page,
      );
    }
  }

  void _onPointerUpOrCancel(PointerEvent e) {
    _pointers.remove(e.pointer);

    if (_loupeDragPointerId == e.pointer) {
      _loupeDragPointerId = null;
    }

    if (_drawingPointerId == e.pointer) {
      _drawingPointerId = null;
      MushafTraceService.instance.endStroke(
        pageNum: widget.page.page,
        qvpPage: widget.page,
      );
    }

    if (_pointers.length < 2) {
      _isPinching = false;
    }
  }

  void _startPinch() {
    final pts = _pointers.values.take(2).toList();
    if (pts.length < 2) return;
    _isPinching = true;
    _pinchStartScale = _zoomScale;
    _pinchStartPan = _panOffset;
    _pinchStartFocal = (pts[0] + pts[1]) * 0.5;
    _pinchStartDist = math.max(12.0, (pts[0] - pts[1]).distance);
  }

  void _updatePinch() {
    final pts = _pointers.values.take(2).toList();
    if (pts.length < 2) return;
    final focal = (pts[0] + pts[1]) * 0.5;
    final dist = math.max(12.0, (pts[0] - pts[1]).distance);
    final nextScale =
        (_pinchStartScale * (dist / _pinchStartDist)).clamp(1.0, 3.5);
    final focalContent = (_pinchStartFocal - _pinchStartPan) / _pinchStartScale;
    final nextPan = _clampPan(focal - focalContent * nextScale, nextScale);

    setState(() {
      _zoomScale = nextScale;
      _panOffset = nextPan;
    });
    _notifyZoomIfChanged();
  }

  /// Captures the traced Mushaf page as a high-res PNG and opens system share/save.
  Future<void> exportPagePng(BuildContext context) async {
    final app = AppState.instance;
    final isId = app.isIndonesian;
    try {
      final boundary = _exportBoundaryKey.currentContext?.findRenderObject()
          as RenderRepaintBoundary?;
      if (boundary == null) return;

      HapticFeedback.mediumImpact();
      final ui.Image image = await boundary.toImage(pixelRatio: 3.0);
      final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      if (byteData == null) return;

      final bytes = byteData.buffer.asUint8List();
      final filename = 'mushaf_tulis_hal_${widget.page.page}.png';
      final xfile = XFile.fromData(
        bytes,
        mimeType: 'image/png',
        name: filename,
      );
      await SharePlus.instance.share(
        ShareParams(
          files: [xfile],
          text: isId
              ? 'Karya Mushaf Tulis — Halaman ${widget.page.page} (ngabar)'
              : 'My Traceable Mushaf — Page ${widget.page.page} (ngabar)',
        ),
      );
    } catch (e) {
      debugPrint('[MushafTrace] Export PNG error: $e');
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              isId
                  ? 'Gagal mengekspor gambar halaman'
                  : 'Failed to export page image',
            ),
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final trace = MushafTraceService.instance;
    return LayoutBuilder(
      builder: (context, constraints) {
        _viewportSize = Size(constraints.maxWidth, constraints.maxHeight);
        final double shiftY =
            trace.isLoupeActive ? _computeLoupeOverviewShiftY() : 0.0;
        final double effZoom = trace.isLoupeActive ? 1.0 : _zoomScale;
        final Offset effPan =
            trace.isLoupeActive ? Offset(0.0, shiftY) : _panOffset;
        final matrix = Matrix4.identity()
          ..translateByDouble(effPan.dx, effPan.dy, 0.0, 1.0)
          ..scaleByDouble(effZoom, effZoom, 1.0, 1.0);

        return Listener(
          behavior: HitTestBehavior.opaque,
          onPointerDown: _onPointerDown,
          onPointerMove: _onPointerMove,
          onPointerUp: _onPointerUpOrCancel,
          onPointerCancel: _onPointerUpOrCancel,
          child: ClipRect(
            child: Transform(
              transform: matrix,
              alignment: Alignment.topLeft,
              child: RepaintBoundary(
                key: _exportBoundaryKey,
                child: ColoredBox(
                  color: AppState.instance.colors.surface,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      // Disable QvpPageView internal tap handling while drawing
                      IgnorePointer(child: widget.child),
                      // 120fps isolated calligraphy stroke layer
                      Positioned.fill(
                        child: IgnorePointer(
                          child: RepaintBoundary(
                            child: CustomPaint(
                              painter: _MushafTraceStrokePainter(
                                page: widget.page,
                                viewCtrl: widget.viewCtrl,
                                trace: MushafTraceService.instance,
                                isDark: widget.isDark,
                              ),
                            ),
                          ),
                        ),
                      ),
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

/// Floating celebration toast that slides in whenever an ayah finishes being traced,
/// showing the Surah:Ayah badge, live Qari playback indicator, and translation snippet.
class MushafTraceCompletionToast extends StatelessWidget {
  const MushafTraceCompletionToast({super.key});

  @override
  Widget build(BuildContext context) {
    final trace = MushafTraceService.instance;
    final app = AppState.instance;
    final isDark = app.isDarkMode;
    final isId = app.isIndonesian;

    return ValueListenableBuilder<MushafTraceCompletionEvent?>(
      valueListenable: trace.lastCompletedAyahNotifier,
      builder: (context, event, _) {
        if (event == null) return const SizedBox.shrink();
        final title = MushafTraceService.formatAyahRef(
          event.surah,
          event.ayah,
          isId,
        );
        return AnimatedSwitcher(
          duration: const Duration(milliseconds: 260),
          child: Center(
            key: ValueKey('${event.surah}:${event.ayah}:${event.timestamp}'),
            child: Container(
              constraints: const BoxConstraints(maxWidth: 420),
              margin: const EdgeInsets.symmetric(horizontal: 14),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              decoration: BoxDecoration(
                color: isDark
                    ? const Color(0xF2101A26)
                    : const Color(0xFAFFFFFF),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: const Color(0xFF10B981).withValues(alpha: 0.45),
                  width: 1.2,
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: isDark ? 0.42 : 0.12),
                    blurRadius: 18,
                    offset: const Offset(0, 6),
                  ),
                ],
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 30,
                    height: 30,
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: [Color(0xFF10B981), Color(0xFF059669)],
                      ),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(
                      Icons.check_rounded,
                      size: 18,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Row(
                          children: [
                            Text(
                              title,
                              style: TextStyle(
                                fontFamily: 'cairo',
                                fontSize: 12.5,
                                fontWeight: FontWeight.w800,
                                color: isDark
                                    ? const Color(0xFF34D399)
                                    : const Color(0xFF047857),
                              ),
                            ),
                            const SizedBox(width: 6),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 1,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0xFFF59E0B)
                                    .withValues(alpha: 0.16),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                isId ? 'Selesai Ditulis' : 'Ayah Traced',
                                style: TextStyle(
                                  fontFamily: 'cairo',
                                  fontSize: 9.5,
                                  fontWeight: FontWeight.w800,
                                  color: isDark
                                      ? const Color(0xFFFBBF24)
                                      : const Color(0xFFB45309),
                                ),
                              ),
                            ),
                          ],
                        ),
                        if (event.translation != null &&
                            event.translation!.isNotEmpty) ...[
                          const SizedBox(height: 3),
                          Text(
                            event.translation!,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontFamily: 'cairo',
                              fontSize: 11,
                              height: 1.32,
                              color: app.colors.textSecondary,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: 6),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    padding: EdgeInsets.zero,
                    constraints:
                        const BoxConstraints(minWidth: 28, minHeight: 28),
                    tooltip: isId ? 'Putar Ulang Qari' : 'Replay Qari',
                    onPressed: () {
                      unawaited(
                        QuranAudioService.instance.play(
                          surah: event.surah,
                          ayah: event.ayah,
                          continuous: false,
                        ),
                      );
                    },
                    icon: const Icon(
                      Icons.volume_up_rounded,
                      size: 18,
                      color: Color(0xFF10B981),
                    ),
                  ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    padding: EdgeInsets.zero,
                    constraints:
                        const BoxConstraints(minWidth: 24, minHeight: 24),
                    onPressed: trace.dismissCompletionToast,
                    icon: Icon(
                      Icons.close_rounded,
                      size: 16,
                      color: app.colors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Sleek 2-row frosted-glass floating Calligraphy Toolbar for Mushaf Tulis.
class MushafTraceFloatingDock extends StatelessWidget {
  final int currentPage;
  final QvpPage? qvpPage;
  final bool isZoomed;
  final VoidCallback onPrevPage;
  final VoidCallback onNextPage;
  final VoidCallback onToggleFocusZoom;
  final VoidCallback onExportPng;
  final VoidCallback onClose;

  const MushafTraceFloatingDock({
    super.key,
    required this.currentPage,
    required this.qvpPage,
    required this.isZoomed,
    required this.onPrevPage,
    required this.onNextPage,
    required this.onToggleFocusZoom,
    required this.onExportPng,
    required this.onClose,
  });

  @override
  Widget build(BuildContext context) {
    final trace = MushafTraceService.instance;
    final app = AppState.instance;
    final isDark = app.isDarkMode;
    final isId = app.isIndonesian;

    return Directionality(
      textDirection: TextDirection.ltr,
      child: AnimatedBuilder(
        animation: Listenable.merge([trace, trace.canvasRevision]),
        builder: (context, _) {
          final palette = trace.paletteForTheme(isDark);
          final activeColor = trace.effectivePenColor(isDark);
          final progress = trace.pageProgress(qvpPage);

          final Color bg =
              isDark ? const Color(0xF50F151D) : const Color(0xFAFFFFFF);
          final Color border = isDark
              ? Colors.white.withValues(alpha: 0.14)
              : Colors.black.withValues(alpha: 0.08);
          final Color fg =
              isDark ? const Color(0xFFE2E8F0) : const Color(0xFF1E293B);
          final Color muted =
              isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B);

          final String soundLabel = switch (trace.soundMode) {
            MushafTraceSoundMode.ayahQari => isId ? 'Bunyi Ayat' : 'Ayah Qari',
            MushafTraceSoundMode.wordQari => isId ? 'Per Kata' : 'Word',
            MushafTraceSoundMode.chimeOnly => isId ? 'Chime' : 'Chime',
            MushafTraceSoundMode.silent => isId ? 'Hening' : 'Silent',
          };
          final IconData soundIcon = switch (trace.soundMode) {
            MushafTraceSoundMode.ayahQari => Icons.record_voice_over_rounded,
            MushafTraceSoundMode.wordQari => Icons.graphic_eq_rounded,
            MushafTraceSoundMode.chimeOnly => Icons.notifications_active_rounded,
            MushafTraceSoundMode.silent => Icons.volume_off_rounded,
          };

          final String levelLabel = switch (trace.level) {
            MushafTraceLevel.trace => isId ? 'Tebalkan' : 'Trace',
            MushafTraceLevel.faint => isId ? 'Samar' : 'Faint',
            MushafTraceLevel.imla => isId ? "Imla'" : 'Blank',
          };

          return Padding(
            padding: const EdgeInsets.fromLTRB(8, 0, 8, 4),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Row 1: Smart Status & Mode Strip (Page Nav + Progress + Sound + Level)
                Container(
                  constraints: const BoxConstraints(maxWidth: 460),
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: bg,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: border, width: 1.0),
                    boxShadow: [
                      BoxShadow(
                        color:
                            Colors.black.withValues(alpha: isDark ? 0.35 : 0.08),
                        blurRadius: 12,
                        offset: const Offset(0, 3),
                      ),
                    ],
                  ),
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        // RTL Mushaf Page Switcher: Left = Next Page, Right = Prev Page
                        _MiniIconBtn(
                          icon: Icons.chevron_left_rounded,
                          tooltip: isId ? 'Halaman Berikutnya' : 'Next Page',
                          color: fg,
                          onTap: onNextPage,
                        ),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 3),
                          child: Text(
                            isId ? 'Hal $currentPage' : 'P.$currentPage',
                            style: TextStyle(
                              fontFamily: 'cairo',
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                              color: fg,
                            ),
                          ),
                        ),
                        _MiniIconBtn(
                          icon: Icons.chevron_right_rounded,
                          tooltip: isId ? 'Halaman Sebelumnya' : 'Prev Page',
                          color: fg,
                          onTap: onPrevPage,
                        ),
                        _ChipDivider(color: border),
                        // Page Ayah Completion Badge
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFF10B981)
                                .withValues(alpha: isDark ? 0.22 : 0.12),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            progress.total > 0
                                ? '${progress.completed}/${progress.total} ${isId ? "ayat" : "v"}'
                                : '${trace.totalCompletedAyahs} ${isId ? "ayat" : "v"}',
                            style: TextStyle(
                              fontFamily: 'cairo',
                              fontSize: 10.5,
                              fontWeight: FontWeight.w800,
                              color: isDark
                                  ? const Color(0xFF34D399)
                                  : const Color(0xFF047857),
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        // Smart RTL Loupe Box (Kotak Lup Ayat) Toggle Chip
                        _MiniChip(
                          icon: Icons.zoom_in_rounded,
                          label: isId ? 'Lup Ayat' : 'Loupe',
                          active: trace.isLoupeActive,
                          activeColor: const Color(0xFF0EA5E9),
                          fg: fg,
                          isDark: isDark,
                          onTap: trace.toggleLoupe,
                        ),
                        const SizedBox(width: 5),
                        // Sound Mode Cycle Chip
                        _MiniChip(
                          icon: soundIcon,
                          label: soundLabel,
                          active: trace.soundMode != MushafTraceSoundMode.silent,
                          activeColor: const Color(0xFF10B981),
                          fg: fg,
                          isDark: isDark,
                          onTap: trace.cycleSoundMode,
                        ),
                        const SizedBox(width: 5),
                        // Opacity Level Cycle Chip (Tebalkan / Samar / Imla')
                        _MiniChip(
                          icon: Icons.opacity_rounded,
                          label: levelLabel,
                          active: trace.level != MushafTraceLevel.trace,
                          activeColor: const Color(0xFF0EA5E9),
                          fg: fg,
                          isDark: isDark,
                          onTap: trace.cycleLevel,
                        ),
                        if (trace.level == MushafTraceLevel.imla) ...[
                          const SizedBox(width: 5),
                          GestureDetector(
                            onTapDown: (_) => trace.setPeeking(true),
                            onTapUp: (_) => trace.setPeeking(false),
                            onTapCancel: () => trace.setPeeking(false),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0xFFF59E0B).withValues(
                                  alpha: trace.isPeeking ? 0.35 : 0.18,
                                ),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                  color: const Color(0xFFF59E0B)
                                      .withValues(alpha: 0.6),
                                ),
                              ),
                              child: Text(
                                isId ? 'Tahan Intip' : 'Hold Peek',
                                style: TextStyle(
                                  fontFamily: 'cairo',
                                  fontSize: 10,
                                  fontWeight: FontWeight.w800,
                                  color: isDark
                                      ? const Color(0xFFFBBF24)
                                      : const Color(0xFFB45309),
                                ),
                              ),
                            ),
                          ),
                        ],
                        const SizedBox(width: 5),
                        // Palm Rejection (Stylus Only) Toggle
                        _MiniChip(
                          icon: Icons.drive_file_rename_outline_rounded,
                          label: 'Stylus',
                          active: trace.stylusOnly,
                          activeColor: const Color(0xFF8B5CF6),
                          fg: fg,
                          isDark: isDark,
                          onTap: trace.toggleStylusOnly,
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 5),

                // Row 2: Main Calligraphy Pen & Tools Capsule
                Container(
                  constraints: const BoxConstraints(maxWidth: 460),
                  height: 44,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  decoration: BoxDecoration(
                    color: bg,
                    borderRadius: BorderRadius.circular(22),
                    border: Border.all(color: border, width: 1.1),
                    boxShadow: [
                      BoxShadow(
                        color:
                            Colors.black.withValues(alpha: isDark ? 0.44 : 0.11),
                        blurRadius: 18,
                        offset: const Offset(0, 6),
                      ),
                    ],
                  ),
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        // Close / Exit Trace Mode button
                        Tooltip(
                          message: isId ? 'Selesai Menulis' : 'Exit Trace Mode',
                          child: InkWell(
                            borderRadius: BorderRadius.circular(14),
                            onTap: onClose,
                            child: Container(
                              height: 30,
                              padding: const EdgeInsets.symmetric(horizontal: 9),
                              decoration: BoxDecoration(
                                gradient: const LinearGradient(
                                  colors: [Color(0xFF10B981), Color(0xFF059669)],
                                ),
                                borderRadius: BorderRadius.circular(14),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(
                                    Icons.check_rounded,
                                    size: 16,
                                    color: Colors.white,
                                  ),
                                  const SizedBox(width: 3),
                                  Text(
                                    isId ? 'Selesai' : 'Done',
                                    style: const TextStyle(
                                      fontFamily: 'cairo',
                                      fontSize: 11,
                                      fontWeight: FontWeight.w800,
                                      color: Colors.white,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),

                        // Nib Selector: Qalam, Pen, Eraser
                        _ToolIconBtn(
                          icon: Icons.draw_rounded,
                          tooltip: 'Qalam Khat',
                          active: trace.nib == MushafTraceNib.qalam,
                          fg: fg,
                          isDark: isDark,
                          onTap: () => trace.setNib(MushafTraceNib.qalam),
                        ),
                        _ToolIconBtn(
                          icon: Icons.edit_rounded,
                          tooltip: isId ? 'Pulpen Halus' : 'Smooth Pen',
                          active: trace.nib == MushafTraceNib.pen,
                          fg: fg,
                          isDark: isDark,
                          onTap: () => trace.setNib(MushafTraceNib.pen),
                        ),
                        _ToolIconBtn(
                          icon: Icons.auto_fix_normal_rounded,
                          tooltip: isId ? 'Penghapus' : 'Eraser',
                          active: trace.nib == MushafTraceNib.eraser,
                          activeColor: const Color(0xFFEF4444),
                          fg: fg,
                          isDark: isDark,
                          onTap: () => trace.setNib(MushafTraceNib.eraser),
                        ),
                        _ChipDivider(color: border),

                        // 5 Aesthetic Ink Color Dots
                        for (final col in palette)
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 2.0),
                            child: GestureDetector(
                              onTap: () => trace.setPenColor(col),
                              child: AnimatedContainer(
                                duration: const Duration(milliseconds: 140),
                                width: activeColor.toARGB32() == col.toARGB32() &&
                                        trace.nib != MushafTraceNib.eraser
                                    ? 20
                                    : 16,
                                height: activeColor.toARGB32() == col.toARGB32() &&
                                        trace.nib != MushafTraceNib.eraser
                                    ? 20
                                    : 16,
                                decoration: BoxDecoration(
                                  color: col,
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: activeColor.toARGB32() ==
                                                col.toARGB32() &&
                                            trace.nib != MushafTraceNib.eraser
                                        ? const Color(0xFF10B981)
                                        : border,
                                    width: activeColor.toARGB32() ==
                                                col.toARGB32() &&
                                            trace.nib != MushafTraceNib.eraser
                                        ? 2.2
                                        : 1.0,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        _ChipDivider(color: border),

                        // Stroke Thickness S/M/L
                        Tooltip(
                          message: isId ? 'Ketebalan Pena' : 'Stroke Size',
                          child: InkWell(
                            borderRadius: BorderRadius.circular(10),
                            onTap: trace.cycleStrokeWidth,
                            child: Container(
                              width: 24,
                              height: 24,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: isDark
                                    ? Colors.white.withValues(alpha: 0.08)
                                    : Colors.black.withValues(alpha: 0.05),
                                borderRadius: BorderRadius.circular(7),
                              ),
                              child: Text(
                                trace.strokeWidthLabel,
                                style: TextStyle(
                                  fontFamily: 'cairo',
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w900,
                                  color: fg,
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 2),

                        // Undo / Redo
                        _ToolIconBtn(
                          icon: Icons.undo_rounded,
                          tooltip: 'Undo',
                          active: false,
                          fg: trace.canUndo(currentPage) ? fg : muted.withValues(alpha: 0.4),
                          isDark: isDark,
                          onTap: trace.canUndo(currentPage)
                              ? () => trace.undo(currentPage, qvpPage: qvpPage)
                              : null,
                        ),
                        _ToolIconBtn(
                          icon: Icons.redo_rounded,
                          tooltip: 'Redo',
                          active: false,
                          fg: trace.canRedo(currentPage) ? fg : muted.withValues(alpha: 0.4),
                          isDark: isDark,
                          onTap: trace.canRedo(currentPage)
                              ? () => trace.redo(currentPage, qvpPage: qvpPage)
                              : null,
                        ),

                        // Kotak Lup Ayat (Spacious Magnified Writing Box)
                        _ToolIconBtn(
                          icon: Icons.zoom_in_rounded,
                          tooltip: isId
                              ? 'Kotak Lup Ayat (Tulis Luas)'
                              : 'Ayah Loupe Writing Box',
                          active: trace.isLoupeActive,
                          activeColor: const Color(0xFF0EA5E9),
                          fg: fg,
                          isDark: isDark,
                          onTap: trace.toggleLoupe,
                        ),

                        // Focus Zoom (2.15x on Next Ayah / Reset) when Loupe is closed
                        if (!trace.isLoupeActive)
                          _ToolIconBtn(
                            icon: isZoomed
                                ? Icons.zoom_out_map_rounded
                                : Icons.center_focus_strong_rounded,
                            tooltip: isZoomed
                                ? 'Reset Zoom'
                                : (isId ? 'Fokus Zoom Ayat' : 'Focus Zoom Ayah'),
                            active: isZoomed,
                            activeColor: const Color(0xFF0EA5E9),
                            fg: fg,
                            isDark: isDark,
                            onTap: onToggleFocusZoom,
                          ),

                        // Export HD PNG
                        _ToolIconBtn(
                          icon: Icons.ios_share_rounded,
                          tooltip:
                              isId ? 'Simpan / Bagikan HD' : 'Export HD PNG',
                          active: false,
                          fg: fg,
                          isDark: isDark,
                          onTap: onExportPng,
                        ),

                        // Clear Page
                        _ToolIconBtn(
                          icon: Icons.delete_sweep_rounded,
                          tooltip: isId ? 'Bersihkan Halaman' : 'Clear Page',
                          active: false,
                          fg: trace.canUndo(currentPage)
                              ? const Color(0xFFEF4444)
                              : muted.withValues(alpha: 0.4),
                          isDark: isDark,
                          onTap: trace.canUndo(currentPage)
                              ? () => trace.clearPage(currentPage, qvpPage: qvpPage)
                              : null,
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _MiniIconBtn extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final Color color;
  final VoidCallback onTap;

  const _MiniIconBtn({
    required this.icon,
    required this.tooltip,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(3),
          child: Icon(icon, size: 17, color: color),
        ),
      ),
    );
  }
}

class _MiniChip extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool active;
  final Color activeColor;
  final Color fg;
  final bool isDark;
  final VoidCallback onTap;

  const _MiniChip({
    required this.icon,
    required this.label,
    required this.active,
    required this.activeColor,
    required this.fg,
    required this.isDark,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
        decoration: BoxDecoration(
          color: active
              ? activeColor.withValues(alpha: isDark ? 0.22 : 0.13)
              : (isDark
                  ? Colors.white.withValues(alpha: 0.06)
                  : Colors.black.withValues(alpha: 0.04)),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: active
                ? activeColor.withValues(alpha: 0.45)
                : Colors.transparent,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 12.5,
              color: active ? activeColor : fg.withValues(alpha: 0.8),
            ),
            const SizedBox(width: 4),
            Text(
              label,
              style: TextStyle(
                fontFamily: 'cairo',
                fontSize: 10,
                fontWeight: FontWeight.w700,
                color: active ? activeColor : fg,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ToolIconBtn extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final bool active;
  final Color activeColor;
  final Color fg;
  final bool isDark;
  final VoidCallback? onTap;

  const _ToolIconBtn({
    required this.icon,
    required this.tooltip,
    required this.active,
    this.activeColor = const Color(0xFF10B981),
    required this.fg,
    required this.isDark,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: Container(
          width: 28,
          height: 28,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: active
                ? activeColor.withValues(alpha: isDark ? 0.24 : 0.14)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(9),
          ),
          child: Icon(
            icon,
            size: 17.5,
            color: active ? activeColor : fg,
          ),
        ),
      ),
    );
  }
}

class _ChipDivider extends StatelessWidget {
  final Color color;
  const _ChipDivider({required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 1,
      height: 15,
      margin: const EdgeInsets.symmetric(horizontal: 4),
      color: color,
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Smart RTL Calligraphy Loupe Writing Box (Kotak Lup Ayat)
// ─────────────────────────────────────────────────────────────────────────────

/// Spacious, ultra-sharp native vector magnified writing pad designed for both
/// stylus AND finger (jemari) calligraphy tracing, featuring:
/// - 1:1 live stroke sync with the full Mushaf page above
/// - GoodNotes-inspired **RTL Auto-Advance** left margin (glides right → left & wraps lines!)
/// - Auto-jump to the next ayah upon ayah completion + chime & Qari recitation
/// - 1-finger / stylus zero-latency Qalam writing & 2-finger smooth pan/pinch zoom
/// - Quick Qari listen preview, zoom presets (2.4× / 3.2× / 4.2×), and bottom palm rest.
class MushafTraceLoupePanel extends StatefulWidget {
  final QvpPage page;
  final QvpViewController viewCtrl;
  final double panelHeight;

  const MushafTraceLoupePanel({
    super.key,
    required this.page,
    required this.viewCtrl,
    required this.panelHeight,
  });

  @override
  State<MushafTraceLoupePanel> createState() => _MushafTraceLoupePanelState();
}

class _MushafTraceLoupePanelState extends State<MushafTraceLoupePanel>
    with SingleTickerProviderStateMixin {
  late final AnimationController _glideCtrl;
  Rect? _glideFrom;
  Rect? _glideTo;
  Size _canvasSize = Size.zero;

  // Multi-touch pointer tracking inside the Kotak Lup
  final Map<int, Offset> _pointers = {};
  int? _drawingPointerId;
  DateTime? _strokeStartTime;
  bool _isTwoFingerMoving = false;
  Rect? _gestureStartRect;
  Offset _gestureStartFocal = Offset.zero;
  double _gestureStartDist = 1.0;
  double _gestureStartZoom = 3.2;

  Timer? _autoAdvanceTimer;
  Timer? _ayahAdvanceTimer;
  double _lastZoomSeen = 3.2;

  @override
  void initState() {
    super.initState();
    final trace = MushafTraceService.instance;
    _lastZoomSeen = trace.loupeZoom;
    _glideCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 280),
    )..addListener(() {
        final from = _glideFrom;
        final to = _glideTo;
        if (from == null || to == null) return;
        final t = Curves.easeOutCubic.transform(_glideCtrl.value);
        final rect = Rect.lerp(from, to, t);
        if (rect != null) {
          trace.updateLoupeRect(rect, page: widget.page);
        }
      });

    trace.addListener(_onTraceSettingsChanged);
    trace.lastCompletedAyahNotifier.addListener(_onAyahCompleted);
  }

  @override
  void didUpdateWidget(MushafTraceLoupePanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.page.page != widget.page.page) {
      _cancelTimers();
      _pointers.clear();
      _drawingPointerId = null;
      _isTwoFingerMoving = false;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _snapToStartAyah(animate: false);
      });
    }
  }

  @override
  void dispose() {
    _cancelTimers();
    final trace = MushafTraceService.instance;
    trace.removeListener(_onTraceSettingsChanged);
    trace.lastCompletedAyahNotifier.removeListener(_onAyahCompleted);
    _glideCtrl.dispose();
    super.dispose();
  }

  void _cancelTimers() {
    _autoAdvanceTimer?.cancel();
    _autoAdvanceTimer = null;
    _ayahAdvanceTimer?.cancel();
    _ayahAdvanceTimer = null;
  }

  double get _mushafScale =>
      widget.viewCtrl.scale > 0.1 ? widget.viewCtrl.scale : 1.0;

  void _onTraceSettingsChanged() {
    if (!mounted) return;
    final trace = MushafTraceService.instance;
    if ((trace.loupeZoom - _lastZoomSeen).abs() > 0.01) {
      _lastZoomSeen = trace.loupeZoom;
      final cur = trace.loupeRectNotifier.value;
      if (cur != null && !_canvasSize.isEmpty) {
        final resized = trace.computeLoupeRectForCenter(
          widget.page,
          cur.center,
          loupeViewportSize: _canvasSize,
          mushafScale: _mushafScale,
        );
        _glideToRect(resized);
      }
    }
  }

  void _onAyahCompleted() {
    if (!mounted) return;
    final trace = MushafTraceService.instance;
    if (!trace.isLoupeActive || !trace.loupeAutoAdvance) return;
    final evt = trace.lastCompletedAyahNotifier.value;
    if (evt == null || evt.page != widget.page.page) return;

    // Give the user a moment to enjoy the golden halo + chime, then smoothly
    // glide the Kotak Lup to the start of the next untraced ayah!
    _ayahAdvanceTimer?.cancel();
    _ayahAdvanceTimer = Timer(const Duration(milliseconds: 1150), () {
      if (!mounted || !trace.isLoupeActive || _canvasSize.isEmpty) return;
      final nextRect = trace.computeAyahStartRect(
        widget.page,
        loupeViewportSize: _canvasSize,
        mushafScale: _mushafScale,
        targetSurah: evt.surah,
        targetAyah: evt.ayah,
        pickNextAfterTarget: true,
      );
      if (nextRect != null) {
        _glideToRect(nextRect);
      }
    });
  }

  void _ensureInitialRect(Size canvasSize) {
    if (canvasSize.isEmpty) return;
    final sizeChanged = (_canvasSize.width - canvasSize.width).abs() > 2.0 ||
        (_canvasSize.height - canvasSize.height).abs() > 2.0;
    _canvasSize = canvasSize;
    final trace = MushafTraceService.instance;
    if (trace.loupeRectNotifier.value == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _snapToStartAyah(animate: false);
      });
    } else if (sizeChanged) {
      final cur = trace.loupeRectNotifier.value!;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final resized = trace.computeLoupeRectForCenter(
          widget.page,
          cur.center,
          loupeViewportSize: _canvasSize,
          mushafScale: _mushafScale,
        );
        trace.updateLoupeRect(resized, page: widget.page);
      });
    }
  }

  void _snapToStartAyah({
    bool animate = true,
    int? targetSurah,
    int? targetAyah,
    bool pickNextAfterTarget = false,
  }) {
    if (_canvasSize.isEmpty || widget.page.isDisposed) return;
    final trace = MushafTraceService.instance;
    final target = trace.computeAyahStartRect(
      widget.page,
      loupeViewportSize: _canvasSize,
      mushafScale: _mushafScale,
      targetSurah: targetSurah,
      targetAyah: targetAyah,
      pickNextAfterTarget: pickNextAfterTarget,
    );
    if (target == null) return;
    if (animate && trace.loupeRectNotifier.value != null) {
      _glideToRect(target);
    } else {
      trace.updateLoupeRect(target, page: widget.page);
    }
  }

  void _glideToRect(Rect target) {
    final trace = MushafTraceService.instance;
    final cur = trace.loupeRectNotifier.value;
    if (cur == null) {
      trace.updateLoupeRect(target, page: widget.page);
      return;
    }
    _glideFrom = cur;
    _glideTo = target;
    _glideCtrl.forward(from: 0.0);
  }

  void _stepRtl(int direction) {
    if (_canvasSize.isEmpty || widget.page.isDisposed) return;
    final trace = MushafTraceService.instance;
    final cur = trace.loupeRectNotifier.value;
    if (cur == null) {
      _snapToStartAyah(animate: false);
      return;
    }
    HapticFeedback.selectionClick();
    final next = trace.computeRtlStepRect(
      widget.page,
      cur,
      direction: direction,
      loupeViewportSize: _canvasSize,
      mushafScale: _mushafScale,
    );
    _glideToRect(next);
  }

  void _jumpNextAyah() {
    HapticFeedback.selectionClick();
    final curAyah = MushafTraceService.instance.loupeAyahNotifier.value;
    _snapToStartAyah(
      animate: true,
      targetSurah: curAyah?.surah,
      targetAyah: curAyah?.ayah,
      pickNextAfterTarget: curAyah != null,
    );
  }

  Offset? _loupeLocalToLayout(Offset localPos) {
    final rect = MushafTraceService.instance.loupeRectNotifier.value;
    if (rect == null || _canvasSize.isEmpty || rect.width <= 1 || rect.height <= 1) {
      return null;
    }
    final double sx = _canvasSize.width / rect.width;
    final double sy = _canvasSize.height / rect.height;
    final double scale = math.min(sx, sy);
    final double padX = (_canvasSize.width - rect.width * scale) * 0.5;
    final double padY = (_canvasSize.height - rect.height * scale) * 0.5;
    return Offset(
      rect.left + (localPos.dx - padX) / scale,
      rect.top + (localPos.dy - padY) / scale,
    );
  }

  void _onPointerDown(PointerDownEvent e) {
    _pointers[e.pointer] = e.localPosition;
    // Cancel pending auto-advance immediately when user touches down (e.g. adding harakat/dots!)
    _autoAdvanceTimer?.cancel();
    final trace = MushafTraceService.instance;

    if (_pointers.length >= 2) {
      if (_drawingPointerId != null) {
        final started = _strokeStartTime;
        if (started != null &&
            DateTime.now().difference(started).inMilliseconds < 160) {
          trace.cancelActiveStroke();
        } else {
          trace.endStroke(pageNum: widget.page.page, qvpPage: widget.page);
        }
        _drawingPointerId = null;
      }
      _startTwoFingerGesture();
      return;
    }

    if (trace.stylusOnly &&
        e.kind != PointerDeviceKind.stylus &&
        e.kind != PointerDeviceKind.invertedStylus &&
        e.kind != PointerDeviceKind.mouse) {
      return;
    }

    final layoutPt = _loupeLocalToLayout(e.localPosition);
    if (layoutPt == null) return;
    _drawingPointerId = e.pointer;
    _strokeStartTime = DateTime.now();
    trace.beginStroke(
      pageNum: widget.page.page,
      layoutPoint: layoutPt,
      isDark: AppState.instance.isDarkMode,
      qvpPage: widget.page,
    );
  }

  void _onPointerMove(PointerMoveEvent e) {
    if (!_pointers.containsKey(e.pointer)) return;
    _pointers[e.pointer] = e.localPosition;

    if (_isTwoFingerMoving && _pointers.length >= 2) {
      _updateTwoFingerGesture();
      return;
    }

    if (_drawingPointerId == e.pointer) {
      final layoutPt = _loupeLocalToLayout(e.localPosition);
      if (layoutPt == null) return;
      MushafTraceService.instance.appendStrokePoint(
        pageNum: widget.page.page,
        layoutPoint: layoutPt,
        qvpPage: widget.page,
      );
    }
  }

  void _onPointerUpOrCancel(PointerEvent e) {
    final lastLocalPos = _pointers.remove(e.pointer);
    final trace = MushafTraceService.instance;

    if (_drawingPointerId == e.pointer) {
      _drawingPointerId = null;
      trace.endStroke(pageNum: widget.page.page, qvpPage: widget.page);

      // GoodNotes-inspired RTL Auto-Advance:
      // If stroke ended inside the left 18% advance strip, smoothly glide left
      // after a brief 320ms beat (gives time to add dots/harakat before gliding!).
      if (trace.loupeAutoAdvance &&
          trace.nib != MushafTraceNib.eraser &&
          lastLocalPos != null &&
          _canvasSize.width > 0 &&
          lastLocalPos.dx <= _canvasSize.width * 0.18) {
        _autoAdvanceTimer?.cancel();
        _autoAdvanceTimer = Timer(const Duration(milliseconds: 340), () {
          if (mounted && _drawingPointerId == null && trace.isLoupeActive) {
            _stepRtl(1);
          }
        });
      }
    }

    if (_pointers.length < 2) {
      _isTwoFingerMoving = false;
    }
  }

  void _startTwoFingerGesture() {
    final pts = _pointers.values.take(2).toList();
    if (pts.length < 2) return;
    _isTwoFingerMoving = true;
    _gestureStartRect = MushafTraceService.instance.loupeRectNotifier.value;
    _gestureStartFocal = (pts[0] + pts[1]) * 0.5;
    _gestureStartDist = math.max(12.0, (pts[0] - pts[1]).distance);
    _gestureStartZoom = MushafTraceService.instance.loupeZoom;
  }

  void _updateTwoFingerGesture() {
    final startRect = _gestureStartRect;
    if (startRect == null || _canvasSize.isEmpty) return;
    final pts = _pointers.values.take(2).toList();
    if (pts.length < 2) return;

    final trace = MushafTraceService.instance;
    final focal = (pts[0] + pts[1]) * 0.5;
    final dist = math.max(12.0, (pts[0] - pts[1]).distance);

    final double nextZoom =
        (_gestureStartZoom * (dist / _gestureStartDist)).clamp(2.0, 5.0);
    if ((nextZoom - trace.loupeZoom).abs() > 0.04) {
      _lastZoomSeen = nextZoom;
      trace.setLoupeZoom(nextZoom);
    }

    final double scaleX = _canvasSize.width / startRect.width;
    final double scaleY = _canvasSize.height / startRect.height;
    final double effScale = math.min(scaleX, scaleY);
    final Offset deltaLayout = Offset(
      -(focal.dx - _gestureStartFocal.dx) / effScale,
      -(focal.dy - _gestureStartFocal.dy) / effScale,
    );

    final nextRect = trace.computeLoupeRectForCenter(
      widget.page,
      startRect.center + deltaLayout,
      loupeViewportSize: _canvasSize,
      mushafScale: _mushafScale,
      zoomOverride: nextZoom,
    );
    trace.updateLoupeRect(nextRect, page: widget.page);
  }

  @override
  Widget build(BuildContext context) {
    final trace = MushafTraceService.instance;
    final app = AppState.instance;
    final isDark = app.isDarkMode;
    final isId = app.isIndonesian;

    final Color cardBg = app.colors.surface;
    final Color headerBg =
        isDark ? const Color(0xF5111827) : const Color(0xF8F8FAFC);
    final Color border = isDark
        ? const Color(0xFF38BDF8).withValues(alpha: 0.45)
        : const Color(0xFF0284C7).withValues(alpha: 0.38);
    final Color fg =
        isDark ? const Color(0xFFE2E8F0) : const Color(0xFF0F172A);
    final Color accent =
        isDark ? const Color(0xFF38BDF8) : const Color(0xFF0284C7);
    final Color emerald =
        isDark ? const Color(0xFF34D399) : const Color(0xFF059669);

    return Directionality(
      textDirection: TextDirection.ltr,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 0, 8, 6),
        child: Container(
          height: widget.panelHeight,
          decoration: BoxDecoration(
            color: cardBg,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: border, width: 1.6),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: isDark ? 0.55 : 0.16),
                blurRadius: 22,
                offset: const Offset(0, -4),
              ),
            ],
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              // ── Header Control Bar (38px) ──────────────────────────────────
              Container(
                height: 38,
                padding: const EdgeInsets.symmetric(horizontal: 8),
                decoration: BoxDecoration(
                  color: headerBg,
                  border: Border(
                    bottom: BorderSide(
                      color: isDark
                          ? Colors.white.withValues(alpha: 0.10)
                          : Colors.black.withValues(alpha: 0.08),
                    ),
                  ),
                ),
                child: AnimatedBuilder(
                  animation: Listenable.merge([trace, trace.loupeAyahNotifier]),
                  builder: (context, _) {
                    final curAyah = trace.loupeAyahNotifier.value;
                    final String ayahLabel = curAyah != null
                        ? MushafTraceService.formatAyahRef(
                            curAyah.surah,
                            curAyah.ayah,
                            isId,
                          )
                        : (isId ? 'Kotak Lup Ayat' : 'Ayah Loupe');

                    return Row(
                      children: [
                        // Live Ayah Badge + Quick Qari Listen
                        Flexible(
                          child: SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.zoom_in_rounded,
                                  size: 15,
                                  color: accent,
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  ayahLabel,
                                  style: TextStyle(
                                    fontFamily: 'cairo',
                                    fontSize: 11,
                                    fontWeight: FontWeight.w800,
                                    color: fg,
                                  ),
                                ),
                                if (curAyah != null) ...[
                                  const SizedBox(width: 4),
                                  InkWell(
                                    borderRadius: BorderRadius.circular(10),
                                    onTap: () {
                                      HapticFeedback.selectionClick();
                                      unawaited(
                                        QuranAudioService.instance.play(
                                          surah: curAyah.surah,
                                          ayah: curAyah.ayah,
                                          continuous: false,
                                        ),
                                      );
                                    },
                                    child: Container(
                                      padding: const EdgeInsets.all(4),
                                      decoration: BoxDecoration(
                                        color: emerald.withValues(
                                          alpha: isDark ? 0.22 : 0.12,
                                        ),
                                        shape: BoxShape.circle,
                                      ),
                                      child: Icon(
                                        Icons.volume_up_rounded,
                                        size: 13,
                                        color: emerald,
                                      ),
                                    ),
                                  ),
                                ],
                                const SizedBox(width: 6),
                                // RTL Forward Step (← Lanjut)
                                _LoupeActionPill(
                                  icon: Icons.arrow_back_rounded,
                                  label: isId ? 'Lanjut' : 'Next',
                                  color: emerald,
                                  filled: true,
                                  isDark: isDark,
                                  onTap: () => _stepRtl(1),
                                ),
                                const SizedBox(width: 4),
                                // RTL Back Step (→)
                                _LoupeActionPill(
                                  icon: Icons.arrow_forward_rounded,
                                  label: '',
                                  color: fg.withValues(alpha: 0.78),
                                  filled: false,
                                  isDark: isDark,
                                  onTap: () => _stepRtl(-1),
                                ),
                                const SizedBox(width: 4),
                                // Next Ayah Jump
                                _LoupeActionPill(
                                  icon: Icons.skip_next_rounded,
                                  label: isId ? 'Ayat' : 'Ayah',
                                  color: accent,
                                  filled: false,
                                  isDark: isDark,
                                  onTap: _jumpNextAyah,
                                ),
                                const SizedBox(width: 4),
                                // Auto-Advance Toggle
                                _LoupeActionPill(
                                  icon: Icons.auto_awesome_rounded,
                                  label: 'Auto',
                                  color: trace.loupeAutoAdvance
                                      ? emerald
                                      : fg.withValues(alpha: 0.55),
                                  filled: trace.loupeAutoAdvance,
                                  isDark: isDark,
                                  onTap: trace.toggleLoupeAutoAdvance,
                                ),
                                const SizedBox(width: 4),
                                // Zoom Level Cycle (2.4x / 3.2x / 4.2x)
                                _LoupeActionPill(
                                  icon: Icons.search_rounded,
                                  label: '${trace.loupeZoom.toStringAsFixed(1)}×',
                                  color: accent,
                                  filled: false,
                                  isDark: isDark,
                                  onTap: trace.cycleLoupeZoom,
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(width: 4),
                        // Close Loupe button
                        InkWell(
                          borderRadius: BorderRadius.circular(12),
                          onTap: () => trace.setLoupeActive(false),
                          child: Container(
                            width: 24,
                            height: 24,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: isDark
                                  ? Colors.white.withValues(alpha: 0.08)
                                  : Colors.black.withValues(alpha: 0.06),
                              shape: BoxShape.circle,
                            ),
                            child: Icon(Icons.close_rounded, size: 15, color: fg),
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),

              // ── Giant Ultra-Sharp Vector Calligraphy Writing Pad ───────────
              Expanded(
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final canvasSize =
                        Size(constraints.maxWidth, constraints.maxHeight);
                    _ensureInitialRect(canvasSize);

                    return Listener(
                      behavior: HitTestBehavior.opaque,
                      onPointerDown: _onPointerDown,
                      onPointerMove: _onPointerMove,
                      onPointerUp: _onPointerUpOrCancel,
                      onPointerCancel: _onPointerUpOrCancel,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          // Native vector Mushaf calligraphy + guide lines + live strokes
                          RepaintBoundary(
                            child: CustomPaint(
                              painter: _LoupeVectorCanvasPainter(
                                page: widget.page,
                                trace: trace,
                                baseInkColor: app.colors.text,
                                isDark: isDark,
                              ),
                            ),
                          ),

                          // RTL Auto-Advance Left Margin Strip (GoodNotes-style, flipped RTL!)
                          AnimatedBuilder(
                            animation: trace,
                            builder: (context, _) {
                              if (!trace.loupeAutoAdvance) {
                                return const SizedBox.shrink();
                              }
                              return Align(
                                alignment: Alignment.centerLeft,
                                child: IgnorePointer(
                                  child: Container(
                                    width: canvasSize.width * 0.18,
                                    decoration: BoxDecoration(
                                      gradient: LinearGradient(
                                        begin: Alignment.centerLeft,
                                        end: Alignment.centerRight,
                                        colors: [
                                          accent.withValues(
                                            alpha: isDark ? 0.17 : 0.11,
                                          ),
                                          accent.withValues(alpha: 0.0),
                                        ],
                                      ),
                                      border: Border(
                                        right: BorderSide(
                                          color: accent.withValues(
                                            alpha: isDark ? 0.25 : 0.22,
                                          ),
                                          width: 1.0,
                                        ),
                                      ),
                                    ),
                                    child: Center(
                                      child: Icon(
                                        Icons.keyboard_double_arrow_left_rounded,
                                        size: 20,
                                        color: accent.withValues(
                                          alpha: isDark ? 0.45 : 0.36,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              );
                            },
                          ),

                          // Subtle RTL Writing Direction Hint Watermark at Bottom-Right
                          Positioned(
                            right: 10,
                            bottom: 4,
                            child: IgnorePointer(
                              child: Text(
                                isId
                                    ? '← Tulis kanan ke kiri • 2 jari geser/zoom'
                                    : '← Write right-to-left • 2 fingers pan/zoom',
                                style: TextStyle(
                                  fontFamily: 'cairo',
                                  fontSize: 9.5,
                                  fontWeight: FontWeight.w600,
                                  color: fg.withValues(alpha: 0.36),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),

              // ── Subtle Ergonomic Palm-Rest Cushion Strip (8px) ─────────────
              Container(
                height: 8,
                decoration: BoxDecoration(
                  color: headerBg,
                  border: Border(
                    top: BorderSide(
                      color: isDark
                          ? Colors.white.withValues(alpha: 0.06)
                          : Colors.black.withValues(alpha: 0.05),
                    ),
                  ),
                ),
                child: Center(
                  child: Container(
                    width: 36,
                    height: 3,
                    decoration: BoxDecoration(
                      color: fg.withValues(alpha: 0.20),
                      borderRadius: BorderRadius.circular(2),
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

class _LoupeVectorCanvasPainter extends CustomPainter {
  final QvpPage page;
  final MushafTraceService trace;
  final Color baseInkColor;
  final bool isDark;

  _LoupeVectorCanvasPainter({
    required this.page,
    required this.trace,
    required this.baseInkColor,
    required this.isDark,
  }) : super(
          repaint: Listenable.merge([
            trace.canvasRevision,
            trace.loupeRectNotifier,
            trace,
          ]),
        );

  @override
  void paint(Canvas canvas, Size size) {
    final rect = trace.loupeRectNotifier.value;
    if (rect == null || page.isDisposed) return;
    MushafTracePainters.paintLoupeVectorCalligraphy(
      canvas,
      size,
      page: page,
      visibleLayoutRect: rect,
      baseInkColor: baseInkColor,
      isDark: isDark,
      trace: trace,
    );
  }

  @override
  bool shouldRepaint(_LoupeVectorCanvasPainter old) =>
      old.page != page ||
      old.baseInkColor != baseInkColor ||
      old.isDark != isDark;
}

class _LoupeActionPill extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;
  final bool filled;
  final bool isDark;
  final VoidCallback onTap;

  const _LoupeActionPill({
    required this.icon,
    required this.label,
    required this.color,
    required this.filled,
    required this.isDark,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: onTap,
      child: Container(
        padding: EdgeInsets.symmetric(
          horizontal: label.isEmpty ? 6 : 7,
          vertical: 3.5,
        ),
        decoration: BoxDecoration(
          color: filled
              ? color.withValues(alpha: isDark ? 0.24 : 0.14)
              : (isDark
                  ? Colors.white.withValues(alpha: 0.06)
                  : Colors.black.withValues(alpha: 0.045)),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: filled
                ? color.withValues(alpha: 0.50)
                : Colors.transparent,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 13, color: color),
            if (label.isNotEmpty) ...[
              const SizedBox(width: 3),
              Text(
                label,
                style: TextStyle(
                  fontFamily: 'cairo',
                  fontSize: 10,
                  fontWeight: FontWeight.w800,
                  color: color,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
