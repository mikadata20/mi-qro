import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import '../../../core/app_state.dart';
import '../../../core/highlighting_controller.dart';
import '../../../core/mushaf_ocr_service.dart';

/// Offline Arabic OCR scanner sheet to jump directly to a physical Mushaf
/// Surah, Ayah, and Page.
class MushafOcrScanSheet extends StatefulWidget {
  final HighlightingController controller;

  const MushafOcrScanSheet({super.key, required this.controller});

  static Future<void> show(
    BuildContext context, {
    required HighlightingController controller,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => MushafOcrScanSheet(controller: controller),
    );
  }

  @override
  State<MushafOcrScanSheet> createState() => _MushafOcrScanSheetState();
}

class _MushafOcrScanSheetState extends State<MushafOcrScanSheet> {
  final ImagePicker _picker = ImagePicker();
  final TextEditingController _ocrTextCtrl = TextEditingController();

  bool _isScanning = false;
  String? _errorText;
  List<OcrAyahMatch> _matches = const [];

  @override
  void dispose() {
    _ocrTextCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickAndScan(ImageSource source) async {
    HapticFeedback.selectionClick();
    try {
      final XFile? picked = await _picker.pickImage(
        source: source,
        maxWidth: 1600,
        imageQuality: 90,
      );
      if (picked == null) return;

      setState(() {
        _isScanning = true;
        _errorText = null;
        _matches = const [];
      });

      final text =
          await MushafOcrService.instance.extractArabicFromImage(picked.path);
      if (!mounted) return;
      _ocrTextCtrl.text = text;
      _runMatch(text);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _errorText = 'Gagal membaca gambar OCR: $e';
      });
    } finally {
      if (mounted) {
        setState(() => _isScanning = false);
      }
    }
  }

  void _runMatch(String text) {
    final found = MushafOcrService.instance.matchArabicText(
      text,
      repository: widget.controller.repository,
    );
    setState(() {
      _matches = found;
      if (found.isEmpty && text.trim().isNotEmpty) {
        _errorText =
            'Ayat belum cocok. Coba foto lebih dekat/terang pada 1–2 baris teks.';
      } else {
        _errorText = null;
      }
    });
  }

  Future<void> _jumpToMatch(OcrAyahMatch match) async {
    HapticFeedback.mediumImpact();
    final app = AppState.instance;
    if (app.isIqroMode) {
      await app.setIqroMode(false);
    }
    if (!app.isMushafMode) {
      app.setMushafMode(true);
    }
    await widget.controller.setTargetSurah(
      match.surah,
      preserveOtherSurahStates: true,
      clearTargetSurah: false,
    );
    widget.controller.setManualAyah(match.surah, match.ayah);
    app.saveLastPosition(match.surah, match.ayah);
    if (match.page != null) {
      app.saveMushafPage(match.page!);
    }
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final app = AppState.instance;
    final c = app.colors;
    final isDark = app.isDarkMode;

    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.86,
      ),
      padding: EdgeInsets.fromLTRB(
        18,
        12,
        18,
        MediaQuery.of(context).viewInsets.bottom + 20,
      ),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
        border: Border.all(color: c.border.withValues(alpha: 0.5)),
      ),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: c.textSecondary.withValues(alpha: 0.3),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: const Color(0xFF10B981)
                          .withValues(alpha: isDark ? 0.2 : 0.12),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(
                      Icons.document_scanner_rounded,
                      color: Color(0xFF10B981),
                      size: 22,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Scan Mushaf Fisik (OCR Offline)',
                          style: TextStyle(
                            fontFamily: 'cairo',
                            fontSize: 15.5,
                            fontWeight: FontWeight.w800,
                            color: c.text,
                          ),
                        ),
                        Text(
                          'Foto halaman Al-Qur\'an cetak untuk langsung loncat ke ayat',
                          style: TextStyle(
                            fontFamily: 'cairo',
                            fontSize: 11.5,
                            color: c.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),

              // Camera & Gallery buttons
              Row(
                children: [
                  Expanded(
                    child: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF10B981),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      onPressed: _isScanning
                          ? null
                          : () => _pickAndScan(ImageSource.camera),
                      icon: const Icon(Icons.camera_alt_rounded, size: 19),
                      label: const Text(
                        'Foto Kamera',
                        style: TextStyle(
                          fontFamily: 'cairo',
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: c.text,
                        side: BorderSide(color: c.border),
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      onPressed: _isScanning
                          ? null
                          : () => _pickAndScan(ImageSource.gallery),
                      icon: const Icon(Icons.photo_library_rounded, size: 19),
                      label: const Text(
                        'Dari Galeri',
                        style: TextStyle(
                          fontFamily: 'cairo',
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                ],
              ),

              if (_isScanning) ...[
                const SizedBox(height: 18),
                const Center(
                  child: Column(
                    children: [
                      CircularProgressIndicator(color: Color(0xFF10B981)),
                      SizedBox(height: 8),
                      Text(
                        'Membaca teks Arab offline (Tesseract)...',
                        style: TextStyle(fontFamily: 'cairo', fontSize: 12),
                      ),
                    ],
                  ),
                ),
              ],

              if (_ocrTextCtrl.text.isNotEmpty) ...[
                const SizedBox(height: 14),
                TextField(
                  controller: _ocrTextCtrl,
                  textDirection: TextDirection.rtl,
                  maxLines: 2,
                  style: TextStyle(
                    fontFamily: 'HafsSmart',
                    fontSize: 18,
                    color: c.text,
                  ),
                  decoration: InputDecoration(
                    labelText: 'Hasil OCR Arab (bisa diedit)',
                    labelStyle: TextStyle(
                      fontFamily: 'cairo',
                      fontSize: 12,
                      color: c.textSecondary,
                    ),
                    suffixIcon: IconButton(
                      icon: const Icon(Icons.search_rounded),
                      onPressed: () => _runMatch(_ocrTextCtrl.text),
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  onSubmitted: _runMatch,
                ),
              ],

              if (_errorText != null) ...[
                const SizedBox(height: 10),
                Text(
                  _errorText!,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontFamily: 'cairo',
                    fontSize: 12,
                    color: Color(0xFFF59E0B),
                  ),
                ),
              ],

              if (_matches.isNotEmpty) ...[
                const SizedBox(height: 14),
                Text(
                  'Hasil Pencocokan Ayat (${_matches.length}):',
                  style: TextStyle(
                    fontFamily: 'cairo',
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                    color: c.text,
                  ),
                ),
                const SizedBox(height: 8),
                for (final m in _matches)
                  GestureDetector(
                    onTap: () => _jumpToMatch(m),
                    child: Container(
                      margin: const EdgeInsets.only(bottom: 8),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: c.bg,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: const Color(0xFF10B981).withValues(alpha: 0.45),
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                '${QuranMetadata.getSurahNameArabic(m.surah)} • Ayat ${m.ayah}'
                                '${m.page != null ? ' (Hal ${m.page})' : ''}',
                                style: const TextStyle(
                                  fontFamily: 'cairo',
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w800,
                                  color: Color(0xFF10B981),
                                ),
                              ),
                              Text(
                                '${m.confidencePct}% cocok',
                                style: TextStyle(
                                  fontFamily: 'cairo',
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: c.textSecondary,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Text(
                            m.arabicText,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            textDirection: TextDirection.rtl,
                            style: TextStyle(
                              fontFamily: 'HafsSmart',
                              fontSize: 19,
                              color: c.text,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
