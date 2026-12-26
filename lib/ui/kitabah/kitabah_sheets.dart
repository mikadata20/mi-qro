import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/app_flavor.dart';
import '../../core/highlighting_controller.dart';
import 'kitabah_a4_renderer.dart';
import 'kitabah_storage_service.dart';

/// Quick Pen Size, Calligraphy Nib, Stylus Pressure, Auto Thick-Thin & Eraser
/// bottom sheet for Kitabah Studio.
class KitabahPenSettingsSheet extends StatefulWidget {
  final double penWidth;
  final bool isQalam;
  final bool eraserMode;
  final bool pressureEnabled;
  final bool autoTaperEnabled;
  final Color penColor;
  final bool isId;
  final bool isDark;
  final ValueChanged<double> onPenWidthChanged;
  final ValueChanged<bool> onNibQalamChanged;
  final ValueChanged<bool> onEraserChanged;
  final ValueChanged<bool> onPressureChanged;
  final ValueChanged<bool>? onAutoTaperChanged;

  const KitabahPenSettingsSheet({
    super.key,
    required this.penWidth,
    required this.isQalam,
    required this.eraserMode,
    required this.pressureEnabled,
    this.autoTaperEnabled = true,
    required this.penColor,
    required this.isId,
    this.isDark = false,
    required this.onPenWidthChanged,
    required this.onNibQalamChanged,
    required this.onEraserChanged,
    required this.onPressureChanged,
    this.onAutoTaperChanged,
  });

  @override
  State<KitabahPenSettingsSheet> createState() =>
      _KitabahPenSettingsSheetState();
}

class _KitabahPenSettingsSheetState extends State<KitabahPenSettingsSheet> {
  static const double _minWidth = 1.0;
  static const double _maxWidth = 50.0;
  static const Color _skyPrimary = Color(0xFF0EA5E9);
  static const Color _skyPillBg = Color(0xFF14B4E4);

  static const List<double> _presets = [2.5, 5.0, 10.5, 16.0, 24.0];

  late double _width;
  late bool _isQalam;
  late bool _eraser;
  late bool _pressure;
  late bool _autoTaper;

  @override
  void initState() {
    super.initState();
    _width = widget.penWidth.clamp(_minWidth, _maxWidth);
    _isQalam = widget.isQalam;
    _eraser = widget.eraserMode;
    _pressure = widget.pressureEnabled;
    _autoTaper = widget.autoTaperEnabled;
  }

  String _formatPx(double v) => '${v.toStringAsFixed(1)} px';

  @override
  Widget build(BuildContext context) {
    final bool isId = widget.isId;
    final bool isDark = widget.isDark;

    final Color sheetBg = isDark ? const Color(0xFF111C19) : Colors.white;
    final Color cardBg = isDark ? const Color(0xFF172622) : Colors.white;
    final Color borderCol =
        isDark ? Colors.white.withValues(alpha: 0.12) : const Color(0xFFE2E8F0);
    final Color titleCol = isDark ? Colors.white : const Color(0xFF1E293B);
    final Color mutedCol =
        isDark ? Colors.white60 : const Color(0xFF64748B);
    final Color subtleCol =
        isDark ? Colors.white38 : const Color(0xFF94A3B8);
    final Color handleCol =
        isDark ? Colors.white24 : const Color(0xFFCBD5E1);

    return Container(
      decoration: BoxDecoration(
        color: sheetBg,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.42 : 0.12),
            blurRadius: 24,
            offset: const Offset(0, -6),
          ),
        ],
      ),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 10, 20, 22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Drag handle
              Center(
                child: Container(
                  width: 44,
                  height: 4.5,
                  decoration: BoxDecoration(
                    color: handleCol,
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
              ),
              const SizedBox(height: 16),

              // Header: cyan brush icon + title + live width pill
              Row(
                children: [
                  const Icon(
                    Icons.brush_rounded,
                    color: _skyPrimary,
                    size: 24,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      isId
                          ? 'Ukuran Pena & Kaligrafi'
                          : 'Pen Size & Calligraphy',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: titleCol,
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.2,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: _skyPillBg,
                      borderRadius: BorderRadius.circular(999),
                      boxShadow: [
                        BoxShadow(
                          color: _skyPillBg.withValues(alpha: 0.28),
                          blurRadius: 8,
                          offset: const Offset(0, 2),
                        ),
                      ],
                    ),
                    child: Text(
                      _formatPx(_width),
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),

              // Live Calligraphic Stroke Preview Card
              Container(
                height: 112,
                decoration: BoxDecoration(
                  color: cardBg,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: borderCol, width: 1.2),
                ),
                clipBehavior: Clip.antiAlias,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    CustomPaint(
                      painter: _PenPreviewPainter(
                        width: _width,
                        isQalam: _isQalam,
                        autoTaper: _autoTaper,
                        pressureEnabled: _pressure,
                        color: _eraser
                            ? const Color(0xFFEC4899)
                            : widget.penColor,
                        isEraser: _eraser,
                        isDark: isDark,
                      ),
                    ),
                    Positioned(
                      left: 14,
                      top: 10,
                      child: Text(
                        isId ? 'Preview' : 'Preview',
                        style: TextStyle(
                          color: mutedCol,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),

              // 5 Size Preset Pills (2.5 px .. 24.0 px)
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (int i = 0; i < _presets.length; i++)
                    _buildSizePresetPill(
                      size: _presets[i],
                      weightLevel: i,
                      selected: (_width - _presets[i]).abs() < 0.35 && !_eraser,
                      isDark: isDark,
                      borderCol: borderCol,
                      titleCol: titleCol,
                      mutedCol: mutedCol,
                    ),
                ],
              ),
              const SizedBox(height: 14),

              // Continuous Width Slider (1 px .. 50 px)
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  _NibGlyph(
                    weightLevel: 0,
                    size: 18,
                    color: mutedCol,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: SliderTheme(
                      data: SliderTheme.of(context).copyWith(
                        trackHeight: 6,
                        activeTrackColor: _skyPrimary,
                        inactiveTrackColor: isDark
                            ? Colors.white.withValues(alpha: 0.14)
                            : const Color(0xFFE2E8F0),
                        thumbColor: _skyPrimary,
                        overlayColor: _skyPrimary.withValues(alpha: 0.22),
                        thumbShape: const _HaloSliderThumbShape(
                          enabledThumbRadius: 10.5,
                          haloRadius: 14.5,
                        ),
                        overlayShape:
                            const RoundSliderOverlayShape(overlayRadius: 20),
                      ),
                      child: Slider(
                        value: _width.clamp(_minWidth, _maxWidth),
                        min: _minWidth,
                        max: _maxWidth,
                        onChanged: (v) {
                          final rounded = (v * 2).round() / 2.0;
                          setState(() {
                            _width = rounded;
                            _eraser = false;
                          });
                          widget.onEraserChanged(false);
                          widget.onPenWidthChanged(rounded);
                        },
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  _NibGlyph(
                    weightLevel: 4,
                    size: 22,
                    color: mutedCol,
                  ),
                ],
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 26),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      '1 px',
                      style: TextStyle(
                        color: subtleCol,
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    Text(
                      '50 px',
                      style: TextStyle(
                        color: subtleCol,
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),

              // Row 1: Tool Mode Pills (Pena Kaligrafi, Pensil / Kuas, Penghapus)
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _buildActionPill(
                    label: isId ? 'Pena Kaligrafi' : 'Calligraphy Pen',
                    icon: Icons.brush_rounded,
                    selected: _isQalam && !_eraser,
                    showCheckWhenSelected: false,
                    activeBg: isDark
                        ? const Color(0xFF10B981).withValues(alpha: 0.24)
                        : const Color(0xFFD5F7EC),
                    activeBorder: isDark
                        ? const Color(0xFF34D399).withValues(alpha: 0.45)
                        : const Color(0xFFA7F3D0),
                    activeFg: isDark
                        ? const Color(0xFF34D399)
                        : const Color(0xFF059669),
                    isDark: isDark,
                    borderCol: borderCol,
                    titleCol: titleCol,
                    mutedCol: mutedCol,
                    onTap: () {
                      setState(() {
                        _isQalam = true;
                        _eraser = false;
                      });
                      widget.onEraserChanged(false);
                      widget.onNibQalamChanged(true);
                    },
                  ),
                  _buildActionPill(
                    label: isId ? 'Pensil / Kuas' : 'Pencil / Brush',
                    icon: Icons.edit_rounded,
                    selected: !_isQalam && !_eraser,
                    showCheckWhenSelected: false,
                    activeBg: isDark
                        ? _skyPrimary.withValues(alpha: 0.24)
                        : const Color(0xFFE0F2FE),
                    activeBorder: isDark
                        ? const Color(0xFF38BDF8).withValues(alpha: 0.50)
                        : const Color(0xFF7DD3FC),
                    activeFg: isDark
                        ? const Color(0xFF38BDF8)
                        : const Color(0xFF0369A1),
                    isDark: isDark,
                    borderCol: borderCol,
                    titleCol: titleCol,
                    mutedCol: mutedCol,
                    onTap: () {
                      setState(() {
                        _isQalam = false;
                        _eraser = false;
                      });
                      widget.onEraserChanged(false);
                      widget.onNibQalamChanged(false);
                    },
                  ),
                  _buildActionPill(
                    label: isId ? 'Penghapus' : 'Eraser',
                    icon: Icons.auto_fix_normal_rounded,
                    selected: _eraser,
                    showCheckWhenSelected: true,
                    activeBg: isDark
                        ? const Color(0xFFEC4899).withValues(alpha: 0.24)
                        : const Color(0xFFFCE7F3),
                    activeBorder: isDark
                        ? const Color(0xFFF472B6).withValues(alpha: 0.50)
                        : const Color(0xFFFBCFE8),
                    activeFg: isDark
                        ? const Color(0xFFF472B6)
                        : const Color(0xFFBE185D),
                    isDark: isDark,
                    borderCol: borderCol,
                    titleCol: titleCol,
                    mutedCol: mutedCol,
                    onTap: () {
                      final next = !_eraser;
                      setState(() => _eraser = next);
                      widget.onEraserChanged(next);
                    },
                  ),
                ],
              ),
              const SizedBox(height: 10),

              // Row 2: Behavior Toggles (Tekanan Stylus, Tebal-Tipis Otomatis)
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _buildActionPill(
                    label: isId ? 'Tekanan Stylus' : 'Stylus Pressure',
                    icon: Icons.gesture_rounded,
                    selected: _pressure,
                    showCheckWhenSelected: true,
                    activeBg: isDark
                        ? const Color(0xFF8B5CF6).withValues(alpha: 0.26)
                        : const Color(0xFFF3E8FF),
                    activeBorder: isDark
                        ? const Color(0xFFC4B5FD).withValues(alpha: 0.45)
                        : const Color(0xFFE9D5FF),
                    activeFg: isDark
                        ? const Color(0xFFC4B5FD)
                        : const Color(0xFF6D28D9),
                    isDark: isDark,
                    borderCol: borderCol,
                    titleCol: titleCol,
                    mutedCol: mutedCol,
                    onTap: () {
                      final next = !_pressure;
                      setState(() => _pressure = next);
                      widget.onPressureChanged(next);
                    },
                  ),
                  _buildActionPill(
                    label: isId ? 'Tebal-Tipis Otomatis' : 'Auto Thick-Thin',
                    icon: Icons.cached_rounded,
                    selected: _autoTaper,
                    showCheckWhenSelected: true,
                    activeBg: isDark
                        ? const Color(0xFF0EA5E9).withValues(alpha: 0.24)
                        : const Color(0xFFECFAFE),
                    activeBorder: isDark
                        ? const Color(0xFF38BDF8).withValues(alpha: 0.48)
                        : const Color(0xFF7DD3FC),
                    activeFg: isDark
                        ? const Color(0xFF38BDF8)
                        : const Color(0xFF0369A1),
                    isDark: isDark,
                    borderCol: borderCol,
                    titleCol: titleCol,
                    mutedCol: mutedCol,
                    onTap: () {
                      final next = !_autoTaper;
                      setState(() => _autoTaper = next);
                      widget.onAutoTaperChanged?.call(next);
                    },
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSizePresetPill({
    required double size,
    required int weightLevel,
    required bool selected,
    required bool isDark,
    required Color borderCol,
    required Color titleCol,
    required Color mutedCol,
  }) {
    final Color bg = selected
        ? (isDark
            ? _skyPrimary.withValues(alpha: 0.22)
            : const Color(0xFFECFAFE))
        : (isDark ? Colors.white.withValues(alpha: 0.05) : Colors.white);
    final Color border = selected ? _skyPrimary : borderCol;
    final Color fg = selected
        ? (isDark ? const Color(0xFF38BDF8) : const Color(0xFF0369A1))
        : titleCol;
    final Color glyphCol = selected
        ? (isDark ? const Color(0xFF38BDF8) : const Color(0xFF0284C7))
        : mutedCol;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () {
          setState(() {
            _width = size;
            _eraser = false;
          });
          widget.onEraserChanged(false);
          widget.onPenWidthChanged(size);
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: border,
              width: selected ? 1.5 : 1.0,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _NibGlyph(
                weightLevel: weightLevel,
                size: 16,
                color: glyphCol,
              ),
              const SizedBox(width: 6),
              Text(
                _formatPx(size),
                style: TextStyle(
                  color: fg,
                  fontSize: 13,
                  fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildActionPill({
    required String label,
    required IconData icon,
    required bool selected,
    required bool showCheckWhenSelected,
    required Color activeBg,
    required Color activeBorder,
    required Color activeFg,
    required bool isDark,
    required Color borderCol,
    required Color titleCol,
    required Color mutedCol,
    required VoidCallback onTap,
  }) {
    final Color bg = selected
        ? activeBg
        : (isDark ? Colors.white.withValues(alpha: 0.05) : Colors.white);
    final Color border = selected ? activeBorder : borderCol;
    final Color fg = selected ? activeFg : titleCol;
    final Color icCol = selected ? activeFg : mutedCol;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: border, width: 1.1),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (selected && showCheckWhenSelected) ...[
                Icon(Icons.check_circle_rounded, size: 17, color: activeFg),
                const SizedBox(width: 6),
              ],
              Icon(icon, size: 17, color: icCol),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: fg,
                    fontSize: 13.5,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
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

/// Custom sky-blue slider thumb with soft glowing halo ring.
class _HaloSliderThumbShape extends SliderComponentShape {
  final double enabledThumbRadius;
  final double haloRadius;

  const _HaloSliderThumbShape({
    this.enabledThumbRadius = 10.5,
    this.haloRadius = 14.5,
  });

  @override
  Size getPreferredSize(bool isEnabled, bool isDiscrete) =>
      Size.fromRadius(haloRadius);

  @override
  void paint(
    PaintingContext context,
    Offset center, {
    required Animation<double> activationAnimation,
    required Animation<double> enableAnimation,
    required bool isDiscrete,
    required TextPainter labelPainter,
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required TextDirection textDirection,
    required double value,
    required double textScaleFactor,
    required Size sizeWithOverflow,
  }) {
    final Canvas canvas = context.canvas;
    final Color thumbColor = sliderTheme.thumbColor ?? const Color(0xFF0EA5E9);

    canvas.drawCircle(
      center,
      haloRadius,
      Paint()..color = thumbColor.withValues(alpha: 0.22),
    );
    canvas.drawCircle(
      center,
      enabledThumbRadius,
      Paint()..color = thumbColor,
    );
  }
}

/// Progressive fine-to-chisel calligraphy nib glyph used on size presets and slider ends.
class _NibGlyph extends StatelessWidget {
  final int weightLevel; // 0 (finest) .. 4 (boldest chisel)
  final double size;
  final Color color;

  const _NibGlyph({
    required this.weightLevel,
    required this.size,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _NibGlyphPainter(weightLevel: weightLevel, color: color),
      ),
    );
  }
}

class _NibGlyphPainter extends CustomPainter {
  final int weightLevel;
  final Color color;

  const _NibGlyphPainter({required this.weightLevel, required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final double w = size.width;
    final double h = size.height;
    final double thickness = 0.08 + (weightLevel.clamp(0, 4) * 0.045);

    canvas.save();
    canvas.translate(w * 0.5, h * 0.5);
    canvas.rotate(-math.pi / 4);

    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.fill
      ..isAntiAlias = true;

    final double bodyHalfH = h * thickness;
    final double tipX = -w * 0.44;
    final double shoulderX = -w * 0.14;
    final double tailX = w * 0.44;

    // Tapered calligraphy nib tip
    final tipPath = Path()
      ..moveTo(tipX, 0)
      ..quadraticBezierTo(
        (tipX + shoulderX) * 0.5,
        -bodyHalfH * 1.08,
        shoulderX,
        -bodyHalfH,
      )
      ..lineTo(shoulderX, bodyHalfH)
      ..quadraticBezierTo(
        (tipX + shoulderX) * 0.5,
        bodyHalfH * 1.08,
        tipX,
        0,
      )
      ..close();
    canvas.drawPath(tipPath, paint);

    // Pen barrel behind small collar gap
    final barrel = RRect.fromLTRBR(
      shoulderX + w * 0.07,
      -bodyHalfH,
      tailX,
      bodyHalfH,
      Radius.circular(bodyHalfH),
    );
    canvas.drawRRect(barrel, paint);

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _NibGlyphPainter oldDelegate) =>
      oldDelegate.weightLevel != weightLevel || oldDelegate.color != color;
}

class _PenPreviewPainter extends CustomPainter {
  final double width;
  final bool isQalam;
  final bool autoTaper;
  final bool pressureEnabled;
  final Color color;
  final bool isEraser;
  final bool isDark;

  const _PenPreviewPainter({
    required this.width,
    required this.isQalam,
    required this.autoTaper,
    required this.pressureEnabled,
    required this.color,
    required this.isEraser,
    required this.isDark,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final double padX = math.max(24.0, size.width * 0.08);
    final double usableW = math.max(40.0, size.width - padX * 2);
    final double cy = size.height * 0.56;
    final double ampY = size.height * 0.21;

    // Two cubic segments forming an expressive calligraphic S-flourish
    final Offset p0 = Offset(padX, cy + ampY * 0.15);
    final Offset c1 = Offset(padX + usableW * 0.30, cy - ampY * 1.15);
    final Offset c2 = Offset(padX + usableW * 0.54, cy - ampY * 0.95);
    final Offset mid = Offset(padX + usableW * 0.49, cy + ampY * 0.05);
    final Offset c3 = Offset(padX + usableW * 0.44, cy + ampY * 1.05);
    final Offset c4 = Offset(padX + usableW * 0.72, cy + ampY * 0.85);
    final Offset p3 = Offset(padX + usableW, cy - ampY * 0.18);

    Offset evalCubic(Offset a, Offset b, Offset c, Offset d, double t) {
      final double u = 1.0 - t;
      return a * (u * u * u) +
          b * (3 * u * u * t) +
          c * (3 * u * t * t) +
          d * (t * t * t);
    }

    const int halfSteps = 32;
    final List<Offset> pts = [];
    for (int i = 0; i <= halfSteps; i++) {
      pts.add(evalCubic(p0, c1, c2, mid, i / halfSteps));
    }
    for (int i = 1; i <= halfSteps; i++) {
      pts.add(evalCubic(mid, c3, c4, p3, i / halfSteps));
    }

    // Scale preview thickness gracefully across 1..50 px so 50 px stays framed
    final double visualWidth = width <= 24.0
        ? width
        : 24.0 + (width - 24.0) * 0.55;

    final List<double> pressures = [];
    final int total = pts.length;
    for (int i = 0; i < total; i++) {
      final double t = i / (total - 1);
      if (isEraser) {
        pressures.add(1.0);
      } else if (autoTaper || isQalam) {
        // Tapered calligraphic entry & exit + subtle pressure swell in center
        final double taper = math.pow(math.sin(t * math.pi), 0.72).toDouble();
        final double swell = pressureEnabled ? 1.18 : 0.96;
        pressures.add((0.22 + taper * swell).clamp(0.22, 1.38));
      } else if (pressureEnabled) {
        final double swell = 0.76 + 0.44 * math.sin(t * math.pi);
        pressures.add(swell);
      } else {
        pressures.add(1.0);
      }
    }

    if (isEraser) {
      final eraserStroke = Paint()
        ..color = color.withValues(alpha: isDark ? 0.34 : 0.24)
        ..strokeWidth = (visualWidth + 6.0).clamp(8.0, 44.0)
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..style = PaintingStyle.stroke;
      final path = Path()..moveTo(pts.first.dx, pts.first.dy);
      for (int i = 1; i < pts.length; i++) {
        path.lineTo(pts[i].dx, pts[i].dy);
      }
      canvas.drawPath(path, eraserStroke);

      final dashPaint = Paint()
        ..color = color.withValues(alpha: isDark ? 0.85 : 0.72)
        ..strokeWidth = 1.6
        ..strokeCap = StrokeCap.round
        ..style = PaintingStyle.stroke;
      for (int i = 0; i < pts.length - 2; i += 3) {
        canvas.drawLine(pts[i], pts[i + 1], dashPaint);
      }
      return;
    }

    if (isQalam) {
      // Smooth variable-width calligraphic ribbon with angled nib orientation
      final double nibAngle = -0.68;
      final Offset qUnit = Offset(math.cos(nibAngle), math.sin(nibAngle));
      final fillPaint = Paint()
        ..color = color
        ..style = PaintingStyle.fill
        ..isAntiAlias = true;

      for (int i = 0; i < pts.length - 1; i++) {
        final Offset a = pts[i];
        final Offset b = pts[i + 1];
        final Offset d = b - a;
        final double len = d.distance;
        if (len < 0.01) continue;
        final Offset dir = d / len;
        final double angleFactor =
            (0.45 + 0.70 * (dir.dx * qUnit.dy - dir.dy * qUnit.dx).abs());
        final double r0 = (visualWidth * pressures[i] * angleFactor * 0.56)
            .clamp(0.75, 24.0);
        final double r1 = (visualWidth * pressures[i + 1] * angleFactor * 0.56)
            .clamp(0.75, 24.0);
        final Offset perp = Offset(-dir.dy, dir.dx);
        final quad = Path()
          ..moveTo(a.dx - perp.dx * r0, a.dy - perp.dy * r0)
          ..lineTo(a.dx + perp.dx * r0, a.dy + perp.dy * r0)
          ..lineTo(b.dx + perp.dx * r1, b.dy + perp.dy * r1)
          ..lineTo(b.dx - perp.dx * r1, b.dy - perp.dy * r1)
          ..close();
        canvas.drawPath(quad, fillPaint);
        canvas.drawCircle(b, r1, fillPaint);
      }
      return;
    }

    // Round / Pencil / Brush mode
    if (!autoTaper && !pressureEnabled) {
      KitabahA4Renderer.paintRoundStroke(canvas, pts, color, visualWidth);
    } else {
      for (int i = 0; i < pts.length - 1; i++) {
        final double w = (visualWidth * ((pressures[i] + pressures[i + 1]) * 0.5))
            .clamp(1.0, 42.0);
        canvas.drawLine(
          pts[i],
          pts[i + 1],
          Paint()
            ..color = color
            ..strokeWidth = w
            ..strokeCap = StrokeCap.round
            ..isAntiAlias = true,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _PenPreviewPainter oldDelegate) =>
      oldDelegate.width != width ||
      oldDelegate.isQalam != isQalam ||
      oldDelegate.autoTaper != autoTaper ||
      oldDelegate.pressureEnabled != pressureEnabled ||
      oldDelegate.color != color ||
      oldDelegate.isEraser != isEraser ||
      oldDelegate.isDark != isDark;
}

/// Export & Print Sheet (A4 Print Artwork, A4 Practice Worksheet, A4 Report Card, PNG, Time-Lapse).
class KitabahExportPrintSheet extends StatefulWidget {
  final bool isId;
  final bool isWeb;
  final String initialStudentName;
  final ValueChanged<String> onPrintArtworkA4;
  final void Function(KitabahWorksheetGuideMode mode, String studentName)
      onPrintWorksheetA4;
  final VoidCallback onPrintPortfolioA4;
  final VoidCallback onExportPosterPng;
  final VoidCallback onStartTimeLapse;

  const KitabahExportPrintSheet({
    super.key,
    required this.isId,
    required this.isWeb,
    required this.initialStudentName,
    required this.onPrintArtworkA4,
    required this.onPrintWorksheetA4,
    required this.onPrintPortfolioA4,
    required this.onExportPosterPng,
    required this.onStartTimeLapse,
  });

  @override
  State<KitabahExportPrintSheet> createState() =>
      _KitabahExportPrintSheetState();
}

class _KitabahExportPrintSheetState extends State<KitabahExportPrintSheet> {
  late final TextEditingController _nameCtrl;
  KitabahWorksheetGuideMode _worksheetMode = KitabahWorksheetGuideMode.tracing;

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController(text: widget.initialStudentName);
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isId = widget.isId;
    final accent = AppFlavorConfig.current.primaryColor;

    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        18,
        16,
        18,
        24 + MediaQuery.of(context).viewInsets.bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.print_rounded, color: accent, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  isId
                      ? 'Cetak A4, PDF & Ekspor Karya'
                      : 'Print A4, PDF & Export Calligraphy',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 15,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.2),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  AppFlavorConfig.current.appName,
                  style: TextStyle(
                    color: accent,
                    fontSize: 10.5,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),

          // Optional Student Name for printed A4 header
          TextField(
            controller: _nameCtrl,
            style: const TextStyle(color: Colors.white, fontSize: 13),
            decoration: InputDecoration(
              isDense: true,
              filled: true,
              fillColor: Colors.white.withValues(alpha: 0.07),
              prefixIcon: const Icon(Icons.person_outline_rounded,
                  color: Colors.white54, size: 18),
              hintText: isId
                  ? 'Nama Santri / Penulis (opsional untuk cetakan A4)'
                  : 'Student Name (optional for A4 printout)',
              hintStyle: const TextStyle(color: Colors.white38, fontSize: 12),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: const BorderSide(color: Colors.white24),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: const BorderSide(color: Colors.white12),
              ),
            ),
          ),
          const SizedBox(height: 12),

          // 1. Direct Print A4 Artwork
          FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: accent,
              padding: const EdgeInsets.symmetric(vertical: 13),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
            onPressed: () {
              final name = _nameCtrl.text.trim();
              Navigator.pop(context);
              widget.onPrintArtworkA4(name);
            },
            icon: const Icon(Icons.print_rounded, size: 19),
            label: Text(
              isId
                  ? 'Cetak Hasil Tulisan (Print A4 / Simpan PDF)'
                  : 'Print Handwriting Sheet (A4 / Save PDF)',
              style: const TextStyle(fontWeight: FontWeight.w900),
            ),
          ),
          const SizedBox(height: 10),

          // 2. Printable A4 Practice Worksheet box
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.05),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: Colors.white12),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  isId
                      ? 'Cetak Lembar Latihan Kertas (Worksheet A4)'
                      : 'Print Paper Practice Worksheet (A4)',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    _wsChip(
                      KitabahWorksheetGuideMode.tracing,
                      isId ? 'Tracing Penuh' : 'Full Tracing',
                      accent,
                    ),
                    _wsChip(
                      KitabahWorksheetGuideMode.firstLetters,
                      isId ? 'Awal Kata' : 'First Letters',
                      accent,
                    ),
                    _wsChip(
                      KitabahWorksheetGuideMode.blank,
                      isId ? "Kosong Imla'" : "Blank Imla'",
                      accent,
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: const Color(0xFF38BDF8),
                    side: BorderSide(
                      color: const Color(0xFF38BDF8).withValues(alpha: 0.6),
                    ),
                    padding: const EdgeInsets.symmetric(vertical: 11),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  onPressed: () {
                    final name = _nameCtrl.text.trim();
                    Navigator.pop(context);
                    widget.onPrintWorksheetA4(_worksheetMode, name);
                  },
                  icon: const Icon(Icons.description_outlined, size: 18),
                  label: Text(
                    isId
                        ? 'Cetak Lembar Latihan A4 (5 Baris Khat)'
                        : 'Print A4 Practice Worksheet (5 Rows)',
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),

          // 3. Print Report Card / Portfolio A4
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              foregroundColor: const Color(0xFFC4B5FD),
              side: BorderSide(
                color: const Color(0xFF8B5CF6).withValues(alpha: 0.6),
              ),
              padding: const EdgeInsets.symmetric(vertical: 12),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
            onPressed: () {
              Navigator.pop(context);
              widget.onPrintPortfolioA4();
            },
            icon: const Icon(Icons.assignment_turned_in_rounded, size: 18),
            label: Text(
              isId
                  ? 'Cetak Rapor / Portofolio Kitabah (A4)'
                  : 'Print Kitabah Report Card (A4)',
              style: const TextStyle(fontWeight: FontWeight.w800),
            ),
          ),
          const SizedBox(height: 8),

          // 4. HD Poster PNG
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              foregroundColor: const Color(0xFF6EE7B7),
              side: BorderSide(
                color: const Color(0xFF10B981).withValues(alpha: 0.55),
              ),
              padding: const EdgeInsets.symmetric(vertical: 12),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
            onPressed: () {
              Navigator.pop(context);
              widget.onExportPosterPng();
            },
            icon: const Icon(Icons.image_rounded, size: 18),
            label: Text(
              isId
                  ? 'Simpan / Bagikan Poster Kaligrafi HD (.PNG)'
                  : 'Save / Share HD Calligraphy Poster (.PNG)',
              style: const TextStyle(fontWeight: FontWeight.w800),
            ),
          ),
          const SizedBox(height: 8),

          // 5. Cinema Time-Lapse
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              foregroundColor: const Color(0xFFFDE68A),
              side: BorderSide(
                color: const Color(0xFFD4A017).withValues(alpha: 0.6),
              ),
              padding: const EdgeInsets.symmetric(vertical: 12),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
            onPressed: () {
              Navigator.pop(context);
              widget.onStartTimeLapse();
            },
            icon: const Icon(Icons.movie_creation_rounded, size: 18),
            label: Text(
              isId
                  ? (widget.isWeb
                      ? 'Rekam / Putar Time-Lapse Replay + Audio Qori'
                      : 'Cinema Time-Lapse Replay + Audio Qori')
                  : 'Cinema Time-Lapse Replay + Qori Audio',
              style: const TextStyle(fontWeight: FontWeight.w800),
            ),
          ),
        ],
      ),
    );
  }

  Widget _wsChip(KitabahWorksheetGuideMode m, String label, Color accent) {
    final sel = _worksheetMode == m;
    return ChoiceChip(
      selected: sel,
      selectedColor: accent,
      backgroundColor: Colors.white.withValues(alpha: 0.08),
      label: Text(
        label,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 11,
          fontWeight: FontWeight.w800,
        ),
      ),
      onSelected: (_) => setState(() => _worksheetMode = m),
    );
  }
}

/// 3-Tab Kitabah Portfolio, Mushaf Progress Map & Multi-Ayah Imla' Exam Sheet.
class KitabahPortfolioAndExamSheet extends StatefulWidget {
  final int currentSurah;
  final int currentAyah;
  final bool isId;
  final void Function(int surah, int ayah) onOpenWork;
  final void Function(int surah, int startAyah, int count) onStartMultiAyahExam;
  final void Function(KitabahExamReport report) onPrintExamReport;
  final VoidCallback onPrintPortfolio;

  const KitabahPortfolioAndExamSheet({
    super.key,
    required this.currentSurah,
    required this.currentAyah,
    required this.isId,
    required this.onOpenWork,
    required this.onStartMultiAyahExam,
    required this.onPrintExamReport,
    required this.onPrintPortfolio,
  });

  @override
  State<KitabahPortfolioAndExamSheet> createState() =>
      _KitabahPortfolioAndExamSheetState();
}

class _KitabahPortfolioAndExamSheetState
    extends State<KitabahPortfolioAndExamSheet> {
  int _tabIdx = 0;
  int _examCount = 3;

  @override
  Widget build(BuildContext context) {
    final store = KitabahStorageService.instance;
    final works = store.allWorksSorted;
    final summary = store.computeMushafSummary();
    final exams = store.examReports;
    final accent = AppFlavorConfig.current.primaryColor;
    final isId = widget.isId;

    return SizedBox(
      height: MediaQuery.of(context).size.height * 0.72,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(Icons.menu_book_rounded, color: accent, size: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    isId
                        ? 'Buku Kitabah, Mushaf & Ujian Imla\''
                        : 'Kitabah Book, Mushaf Map & Imla\' Exam',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 15,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close_rounded, color: Colors.white70),
                ),
              ],
            ),
            const SizedBox(height: 8),

            // 3 segmented tabs
            Row(
              children: [
                _segTab(0, isId ? 'Galeri (${works.length})' : 'Gallery (${works.length})', accent),
                const SizedBox(width: 6),
                _segTab(1, isId ? 'Mushaf Saya' : 'My Mushaf', accent),
                const SizedBox(width: 6),
                _segTab(2, isId ? "Ujian Imla'" : "Imla' Exam", accent),
              ],
            ),
            const SizedBox(height: 12),

            Expanded(
              child: switch (_tabIdx) {
                0 => _buildGalleryTab(works, accent, isId),
                1 => _buildMushafProgressTab(summary, accent, isId),
                _ => _buildExamTab(exams, accent, isId),
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _segTab(int idx, String label, Color accent) {
    final active = _tabIdx == idx;
    return Expanded(
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => setState(() => _tabIdx = idx),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 9),
          decoration: BoxDecoration(
            color: active ? accent : Colors.white.withValues(alpha: 0.07),
            borderRadius: BorderRadius.circular(12),
          ),
          alignment: Alignment.center,
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: active ? Colors.white : Colors.white70,
              fontSize: 11.5,
              fontWeight: FontWeight.w900,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildGalleryTab(
    List<KitabahSavedWork> works,
    Color accent,
    bool isId,
  ) {
    if (works.isEmpty) {
      return Center(
        child: Text(
          isId
              ? 'Belum ada karya tersimpan.\nMulai menulis di kanvas — hasil tersimpan otomatis!'
              : 'No saved works yet.\nStart writing on the canvas — auto-saves automatically!',
          textAlign: TextAlign.center,
          style: const TextStyle(color: Colors.white60, fontSize: 13),
        ),
      );
    }
    return ListView.separated(
      itemCount: works.length,
      separatorBuilder: (_, __) => const SizedBox(height: 8),
      itemBuilder: (_, i) {
        final w = works[i];
        final surahName = QuranMetadata.getSurahNameEnglish(w.surah);
        return Container(
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.06),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: Colors.white12),
          ),
          child: ListTile(
            onTap: () {
              Navigator.pop(context);
              widget.onOpenWork(w.surah, w.ayah);
            },
            leading: CircleAvatar(
              backgroundColor: accent.withValues(alpha: 0.22),
              child: Text(
                '${w.surah}:${w.ayah}',
                style: TextStyle(
                  color: accent,
                  fontSize: 10,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ),
            title: Text(
              '$surahName • QS ${w.surah}:${w.ayah}',
              style: const TextStyle(
                color: Colors.white,
                fontSize: 13,
                fontWeight: FontWeight.w800,
              ),
            ),
            subtitle: Text(
              '${w.strokes.length} ${isId ? "goresan" : "strokes"}'
              '${w.bestScore != null ? " • ${isId ? "Skor" : "Score"} ${w.bestScore}%" : ""}'
              '${w.imlaPassed ? " • Lulus Imla\' ✓" : ""}',
              style: const TextStyle(color: Colors.white60, fontSize: 11),
            ),
            trailing: IconButton(
              tooltip: isId ? 'Hapus karya' : 'Delete work',
              icon: const Icon(Icons.delete_outline_rounded,
                  color: Color(0xFFF87171), size: 19),
              onPressed: () async {
                await KitabahStorageService.instance.deleteWork(w.surah, w.ayah);
                if (mounted) setState(() {});
              },
            ),
          ),
        );
      },
    );
  }

  Widget _buildMushafProgressTab(
    KitabahMushafSummary summary,
    Color accent,
    bool isId,
  ) {
    final surahIds = summary.writtenPerSurah.keys.toList()..sort();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            _statCard(
              isId ? 'Ayat Tertulis' : 'Written',
              '${summary.totalWrittenAyahs}',
              accent,
            ),
            const SizedBox(width: 8),
            _statCard(
              isId ? "Lulus Imla'" : "Imla' Pass",
              '${summary.totalImlaPassedAyahs}',
              const Color(0xFF10B981),
            ),
            const SizedBox(width: 8),
            _statCard(
              isId ? 'Rata Skor' : 'Avg Score',
              '${summary.averageScore}%',
              const Color(0xFFF59E0B),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Expanded(
          child: surahIds.isEmpty
              ? Center(
                  child: Text(
                    isId
                        ? 'Peta Mushaf Kitabah Anda akan terisi otomatis saat menulis ayat.'
                        : 'Your personal Kitabah Mushaf map fills automatically as you write ayahs.',
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.white60, fontSize: 12.5),
                  ),
                )
              : ListView.separated(
                  itemCount: surahIds.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 8),
                  itemBuilder: (_, idx) {
                    final s = surahIds[idx];
                    final total = QuranMetadata.getAyahCount(s).clamp(1, 286);
                    final written = summary.writtenPerSurah[s] ?? 0;
                    final passed = summary.imlaPassedPerSurah[s] ?? 0;
                    final frac = (written / total).clamp(0.0, 1.0);
                    return Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.06),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  'QS $s. ${QuranMetadata.getSurahNameEnglish(s)}',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 13,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                              Text(
                                '$written / $total ${isId ? "ayat" : "ayahs"} • Imla\' $passed',
                                style: const TextStyle(
                                  color: Color(0xFF6EE7B7),
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(999),
                            child: LinearProgressIndicator(
                              value: frac,
                              minHeight: 7,
                              backgroundColor: Colors.white12,
                              color: accent,
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
        ),
        const SizedBox(height: 10),
        FilledButton.icon(
          style: FilledButton.styleFrom(
            backgroundColor: accent,
            padding: const EdgeInsets.symmetric(vertical: 12),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
          onPressed: () {
            Navigator.pop(context);
            widget.onPrintPortfolio();
          },
          icon: const Icon(Icons.print_rounded, size: 18),
          label: Text(
            isId ? 'Cetak Rapor Portofolio Mushaf (A4)' : 'Print Mushaf Portfolio (A4)',
            style: const TextStyle(fontWeight: FontWeight.w900),
          ),
        ),
      ],
    );
  }

  Widget _buildExamTab(
    List<KitabahExamReport> exams,
    Color accent,
    bool isId,
  ) {
    final surahName = QuranMetadata.getSurahNameEnglish(widget.currentSurah);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [
                accent.withValues(alpha: 0.28),
                const Color(0xFF8B5CF6).withValues(alpha: 0.22),
              ],
            ),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: accent.withValues(alpha: 0.45)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                isId
                    ? "Mulai Ujian Imla' Multi-Ayat (Hafiz)"
                    : "Start Multi-Ayah Imla' Exam",
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 13.5,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                isId
                    ? 'Mulai dari QS ${widget.currentSurah}. $surahName ayat ${widget.currentAyah} — sistem mendiktekan audio, menilai tiap ayat, lalu membuat Rapor A4 siap cetak.'
                    : 'Starts at QS ${widget.currentSurah}. $surahName ayah ${widget.currentAyah} — dictates audio, scores each ayah, and builds a printable A4 report.',
                style: const TextStyle(color: Colors.white70, fontSize: 11.5),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 6,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                alignment: WrapAlignment.spaceBetween,
                children: [
                  for (final cnt in [3, 5, 7])
                    ChoiceChip(
                      selected: _examCount == cnt,
                      selectedColor: accent,
                      backgroundColor: Colors.white12,
                      label: Text(
                        '$cnt ${isId ? "Ayat" : "Ayahs"}',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      onSelected: (_) => setState(() => _examCount = cnt),
                    ),
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFF10B981),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 10),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(999),
                      ),
                    ),
                    onPressed: () {
                      Navigator.pop(context);
                      widget.onStartMultiAyahExam(
                        widget.currentSurah,
                        widget.currentAyah,
                        _examCount,
                      );
                    },
                    icon: const Icon(Icons.play_arrow_rounded, size: 17),
                    label: Text(
                      isId ? 'Mulai' : 'Start',
                      style: const TextStyle(fontWeight: FontWeight.w900),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Text(
          isId ? 'Riwayat Rapor Ujian' : 'Exam Report History',
          style: const TextStyle(
            color: Colors.white70,
            fontSize: 12,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 6),
        Expanded(
          child: exams.isEmpty
              ? Center(
                  child: Text(
                    isId
                        ? 'Belum ada rapor ujian Imla\'.'
                        : 'No Imla\' exam reports yet.',
                    style: const TextStyle(color: Colors.white54, fontSize: 12),
                  ),
                )
              : ListView.separated(
                  itemCount: exams.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 8),
                  itemBuilder: (_, i) {
                    final r = exams[i];
                    final sName = QuranMetadata.getSurahNameEnglish(r.surah);
                    return Container(
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.06),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: ListTile(
                        title: Text(
                          '$sName ${r.surah}:${r.startAyah}-${r.endAyah}',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 13,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        subtitle: Text(
                          '${r.averageScore}% • ${r.gradeLabel(isId: isId)} • ${r.passedCount}/${r.entries.length} ${isId ? "Lulus" : "Passed"}',
                          style: const TextStyle(
                            color: Color(0xFF6EE7B7),
                            fontSize: 11,
                          ),
                        ),
                        trailing: IconButton(
                          tooltip: isId ? 'Cetak Rapor A4' : 'Print A4 Report',
                          icon: Icon(Icons.print_rounded, color: accent),
                          onPressed: () {
                            Navigator.pop(context);
                            widget.onPrintExamReport(r);
                          },
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _statCard(String label, String value, Color color) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.16),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: color.withValues(alpha: 0.4)),
        ),
        child: Column(
          children: [
            Text(
              value,
              style: TextStyle(
                color: color,
                fontSize: 18,
                fontWeight: FontWeight.w900,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              label,
              style: const TextStyle(
                color: Colors.white70,
                fontSize: 10.5,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
