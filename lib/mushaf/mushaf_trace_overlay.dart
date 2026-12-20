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
}

/// High-FPS isolated CustomPainter that renders saved + live strokes aligned
/// directly over [QvpPageView] using [viewCtrl]'s live fit transform.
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
  }) : super(repaint: trace.canvasRevision);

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
  final ValueChanged<bool>? onZoomChanged;
  final Widget child;

  const MushafTraceInteractiveHost({
    super.key,
    required this.page,
    required this.viewCtrl,
    required this.isDark,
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
    unawaited(
      MushafTraceService.instance.ensurePageLoaded(
        widget.page.page,
        qvpPage: widget.page,
      ),
    );
  }

  @override
  void didUpdateWidget(MushafTraceInteractiveHost oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.page.page != widget.page.page) {
      _zoomScale = 1.0;
      _panOffset = Offset.zero;
      _pointers.clear();
      _drawingPointerId = null;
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

  Offset? _widgetToLayout(Offset widgetPos) {
    final double qScale = widget.viewCtrl.scale;
    if (qScale <= 0) return null;
    // Invert outer zoom/pan transform first
    final double unzoomedX = (widgetPos.dx - _panOffset.dx) / _zoomScale;
    final double unzoomedY = (widgetPos.dy - _panOffset.dy) / _zoomScale;
    // Invert QvpPageView fit transform to exact QvpPage layout space
    return Offset(
      (unzoomedX - widget.viewCtrl.offsetX) / qScale,
      (unzoomedY - widget.viewCtrl.offsetY) / qScale,
    );
  }

  void _onPointerDown(PointerDownEvent e) {
    _pointers[e.pointer] = e.localPosition;
    final trace = MushafTraceService.instance;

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
    final matrix = Matrix4.identity()
      ..translateByDouble(_panOffset.dx, _panOffset.dy, 0.0, 1.0)
      ..scaleByDouble(_zoomScale, _zoomScale, 1.0, 1.0);

    return LayoutBuilder(
      builder: (context, constraints) {
        _viewportSize = Size(constraints.maxWidth, constraints.maxHeight);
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
                            padding: const EdgeInsets.symmetric(horizontal: 2.5),
                            child: GestureDetector(
                              onTap: () => trace.setPenColor(col),
                              child: AnimatedContainer(
                                duration: const Duration(milliseconds: 140),
                                width: activeColor.toARGB32() == col.toARGB32() &&
                                        trace.nib != MushafTraceNib.eraser
                                    ? 22
                                    : 18,
                                height: activeColor.toARGB32() == col.toARGB32() &&
                                        trace.nib != MushafTraceNib.eraser
                                    ? 22
                                    : 18,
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
                              width: 26,
                              height: 26,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: isDark
                                    ? Colors.white.withValues(alpha: 0.08)
                                    : Colors.black.withValues(alpha: 0.05),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Text(
                                trace.strokeWidthLabel,
                                style: TextStyle(
                                  fontFamily: 'cairo',
                                  fontSize: 11,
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

                        // Focus Zoom (2.15x on Next Ayah / Reset)
                        _ToolIconBtn(
                          icon: isZoomed
                              ? Icons.zoom_out_map_rounded
                              : Icons.center_focus_strong_rounded,
                          tooltip: isZoomed
                              ? (isId ? 'Reset Zoom' : 'Reset Zoom')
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
          width: 30,
          height: 30,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: active
                ? activeColor.withValues(alpha: isDark ? 0.24 : 0.14)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Icon(
            icon,
            size: 18,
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
      height: 16,
      margin: const EdgeInsets.symmetric(horizontal: 5),
      color: color,
    );
  }
}
