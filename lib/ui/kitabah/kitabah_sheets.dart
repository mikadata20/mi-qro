import 'package:flutter/material.dart';

import '../../core/app_flavor.dart';
import '../../core/highlighting_controller.dart';
import 'kitabah_a4_renderer.dart';
import 'kitabah_storage_service.dart';

/// Quick Pen Size, Nib, Pressure & Eraser bottom sheet for Kitabah Studio.
class KitabahPenSettingsSheet extends StatefulWidget {
  final double penWidth;
  final bool isQalam;
  final bool eraserMode;
  final bool pressureEnabled;
  final Color penColor;
  final bool isId;
  final ValueChanged<double> onPenWidthChanged;
  final ValueChanged<bool> onNibQalamChanged;
  final ValueChanged<bool> onEraserChanged;
  final ValueChanged<bool> onPressureChanged;

  const KitabahPenSettingsSheet({
    super.key,
    required this.penWidth,
    required this.isQalam,
    required this.eraserMode,
    required this.pressureEnabled,
    required this.penColor,
    required this.isId,
    required this.onPenWidthChanged,
    required this.onNibQalamChanged,
    required this.onEraserChanged,
    required this.onPressureChanged,
  });

  @override
  State<KitabahPenSettingsSheet> createState() => _KitabahPenSettingsSheetState();
}

class _KitabahPenSettingsSheetState extends State<KitabahPenSettingsSheet> {
  late double _width;
  late bool _isQalam;
  late bool _eraser;
  late bool _pressure;

  static const List<(String idLabel, String enLabel, double size)> _presets = [
    ('Harakat', 'Harakat', 3.0),
    ('Halus', 'Fine', 6.0),
    ('Sedang', 'Medium', 10.5),
    ('Tebal', 'Bold', 16.0),
    ('Khat', 'Callig.', 22.0),
  ];

  @override
  void initState() {
    super.initState();
    _width = widget.penWidth;
    _isQalam = widget.isQalam;
    _eraser = widget.eraserMode;
    _pressure = widget.pressureEnabled;
  }

  @override
  Widget build(BuildContext context) {
    final accent = AppFlavorConfig.current.primaryColor;
    final isId = widget.isId;

    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.brush_rounded, color: accent, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  isId ? 'Ukuran Pena & Kaligrafi' : 'Pen Size & Calligraphy',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 15,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.20),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  '${_width.toStringAsFixed(1)} px',
                  style: TextStyle(
                    color: accent,
                    fontSize: 12,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),

          // Live preview box
          Container(
            height: 54,
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(14),
            ),
            child: CustomPaint(
              painter: _PenPreviewPainter(
                width: _width,
                isQalam: _isQalam,
                color: _eraser ? const Color(0xFFEF4444) : widget.penColor,
                isEraser: _eraser,
              ),
            ),
          ),
          const SizedBox(height: 12),

          // Preset chips (Harakat 3px .. Khat 22px)
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final p in _presets)
                ChoiceChip(
                  selected: (_width - p.$3).abs() < 0.8 && !_eraser,
                  selectedColor: accent,
                  backgroundColor: Colors.white.withValues(alpha: 0.08),
                  side: BorderSide(
                    color: (_width - p.$3).abs() < 0.8 && !_eraser
                        ? accent
                        : Colors.white24,
                  ),
                  label: Text(
                    '${isId ? p.$1 : p.$2} (${p.$3.toStringAsFixed(0)})',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  onSelected: (_) {
                    setState(() {
                      _width = p.$3;
                      _eraser = false;
                    });
                    widget.onEraserChanged(false);
                    widget.onPenWidthChanged(p.$3);
                  },
                ),
            ],
          ),
          const SizedBox(height: 8),

          // Fine width slider (2.0 .. 24.0)
          Row(
            children: [
              const Icon(Icons.lens, color: Colors.white54, size: 8),
              Expanded(
                child: Slider(
                  value: _width.clamp(2.0, 24.0),
                  min: 2.0,
                  max: 24.0,
                  activeColor: accent,
                  inactiveColor: Colors.white24,
                  onChanged: (v) {
                    setState(() {
                      _width = v;
                      _eraser = false;
                    });
                    widget.onEraserChanged(false);
                    widget.onPenWidthChanged(v);
                  },
                ),
              ),
              const Icon(Icons.lens, color: Colors.white70, size: 18),
            ],
          ),
          const SizedBox(height: 6),

          // Nib style + Eraser + Stylus Pressure toggles
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilterChip(
                selected: _isQalam && !_eraser,
                selectedColor: accent.withValues(alpha: 0.30),
                backgroundColor: Colors.white.withValues(alpha: 0.08),
                avatar: Icon(Icons.brush_rounded, size: 15, color: accent),
                label: Text(
                  isId ? 'Mata Qalam' : 'Qalam Nib',
                  style: const TextStyle(color: Colors.white, fontSize: 11.5, fontWeight: FontWeight.w700),
                ),
                onSelected: (_) {
                  setState(() {
                    _isQalam = true;
                    _eraser = false;
                  });
                  widget.onEraserChanged(false);
                  widget.onNibQalamChanged(true);
                },
              ),
              FilterChip(
                selected: !_isQalam && !_eraser,
                selectedColor: accent.withValues(alpha: 0.30),
                backgroundColor: Colors.white.withValues(alpha: 0.08),
                avatar: const Icon(Icons.edit_rounded, size: 15, color: Color(0xFF38BDF8)),
                label: Text(
                  isId ? 'Pena Bulat' : 'Round Pen',
                  style: const TextStyle(color: Colors.white, fontSize: 11.5, fontWeight: FontWeight.w700),
                ),
                onSelected: (_) {
                  setState(() {
                    _isQalam = false;
                    _eraser = false;
                  });
                  widget.onEraserChanged(false);
                  widget.onNibQalamChanged(false);
                },
              ),
              FilterChip(
                selected: _eraser,
                selectedColor: const Color(0xFFEF4444).withValues(alpha: 0.35),
                backgroundColor: Colors.white.withValues(alpha: 0.08),
                avatar: const Icon(Icons.auto_fix_normal_rounded, size: 15, color: Color(0xFFFCA5A5)),
                label: Text(
                  isId ? 'Penghapus' : 'Eraser',
                  style: const TextStyle(color: Colors.white, fontSize: 11.5, fontWeight: FontWeight.w700),
                ),
                onSelected: (v) {
                  setState(() => _eraser = v);
                  widget.onEraserChanged(v);
                },
              ),
              FilterChip(
                selected: _pressure,
                selectedColor: const Color(0xFF8B5CF6).withValues(alpha: 0.35),
                backgroundColor: Colors.white.withValues(alpha: 0.08),
                avatar: const Icon(Icons.gesture_rounded, size: 15, color: Color(0xFFC4B5FD)),
                label: Text(
                  isId ? 'Tekanan Stylus' : 'Stylus Pressure',
                  style: const TextStyle(color: Colors.white, fontSize: 11.5, fontWeight: FontWeight.w700),
                ),
                onSelected: (v) {
                  setState(() => _pressure = v);
                  widget.onPressureChanged(v);
                },
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _PenPreviewPainter extends CustomPainter {
  final double width;
  final bool isQalam;
  final Color color;
  final bool isEraser;

  const _PenPreviewPainter({
    required this.width,
    required this.isQalam,
    required this.color,
    required this.isEraser,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final pts = <Offset>[];
    final pressures = <double>[];
    const int n = 36;
    for (int i = 0; i < n; i++) {
      final t = i / (n - 1);
      final x = 28.0 + t * (size.width - 56.0);
      final y = size.height * 0.52 +
          (t < 0.5 ? -8.0 : 8.0) * (0.5 - (t - 0.5).abs());
      pts.add(Offset(x, y));
      pressures.add(0.65 + 0.55 * (1.0 - (2 * t - 1).abs()));
    }
    if (isEraser) {
      KitabahA4Renderer.paintRoundStroke(
        canvas,
        pts,
        const Color(0xFFEF4444).withValues(alpha: 0.45),
        width + 6,
      );
      return;
    }
    if (isQalam) {
      KitabahA4Renderer.paintQalamStroke(
        canvas,
        pts,
        color,
        width,
        pressures: pressures,
      );
    } else {
      KitabahA4Renderer.paintRoundStroke(
        canvas,
        pts,
        color,
        width,
        pressures: pressures,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _PenPreviewPainter oldDelegate) =>
      oldDelegate.width != width ||
      oldDelegate.isQalam != isQalam ||
      oldDelegate.color != color ||
      oldDelegate.isEraser != isEraser;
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
