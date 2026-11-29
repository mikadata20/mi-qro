import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:tesseract_ocr/ocr_engine_config.dart';
import 'package:tesseract_ocr/tesseract_ocr.dart';
import '../mushaf/mushaf_provider.dart';
import 'highlighting_controller.dart';

class OcrAyahMatch {
  final int surah;
  final int ayah;
  final int? page;
  final String arabicText;
  final int confidencePct;

  const OcrAyahMatch({
    required this.surah,
    required this.ayah,
    required this.page,
    required this.arabicText,
    required this.confidencePct,
  });
}

class _IndexedVerse {
  final int surah;
  final int ayah;
  final String arabicText;
  final Set<String> tokens;
  final String compact;

  const _IndexedVerse({
    required this.surah,
    required this.ayah,
    required this.arabicText,
    required this.tokens,
    required this.compact,
  });
}

/// Offline Arabic OCR + N-gram Quran Ayah matcher.
/// Runs strictly on-demand when scanning a physical Mushaf photo,
/// adding zero overhead to Sherpa-ONNX real-time voice tracking.
class MushafOcrService {
  MushafOcrService._();
  static final MushafOcrService instance = MushafOcrService._();

  List<_IndexedVerse>? _index;

  Future<String> extractArabicFromImage(String imagePath) async {
    if (kIsWeb) {
      throw UnsupportedError(
        'OCR offline Tesseract tersedia di Android & iOS. Di Web, gunakan Cari Ayat dengan Suara atau ketik teks Arab.',
      );
    }
    try {
      final text = await TesseractOcr.extractText(
        imagePath,
        config: const OCRConfig(
          language: 'ara',
          engine: OCREngine.tesseract,
        ),
      );
      return text.trim();
    } catch (e) {
      debugPrint('[MushafOcrService] OCR error: $e');
      rethrow;
    }
  }

  List<OcrAyahMatch> matchArabicText(
    String rawOcrText, {
    required dynamic repository,
    int limit = 5,
  }) {
    final norm = _normalizeArabic(rawOcrText);
    if (norm.isEmpty) return const [];

    final queryTokens = norm
        .split(' ')
        .where((t) => t.length >= 2)
        .toSet();
    if (queryTokens.isEmpty) return const [];

    final index = _ensureIndex(repository);
    final List<({int score, _IndexedVerse verse})> scored = [];

    for (final v in index) {
      int overlap = 0;
      for (final qt in queryTokens) {
        if (v.tokens.contains(qt)) {
          overlap += 3;
        } else if (qt.length >= 3 && v.compact.contains(qt)) {
          overlap += 2;
        }
      }
      if (overlap >= 3) {
        scored.add((score: overlap, verse: v));
      }
    }

    scored.sort((a, b) => b.score.compareTo(a.score));
    final maxPossible = (queryTokens.length * 3).clamp(1, 100);

    return scored.take(limit).map((item) {
      final v = item.verse;
      final pct = ((item.score / maxPossible) * 100).round().clamp(25, 99);
      final page = MushafProvider.instance.getPageForAyah(v.surah, v.ayah);
      return OcrAyahMatch(
        surah: v.surah,
        ayah: v.ayah,
        page: page,
        arabicText: v.arabicText,
        confidencePct: pct,
      );
    }).toList();
  }

  List<_IndexedVerse> _ensureIndex(dynamic repository) {
    if (_index != null) return _index!;
    final List<_IndexedVerse> list = [];
    for (int s = 1; s <= 114; s++) {
      final count = QuranMetadata.getAyahCount(s);
      for (int a = 1; a <= count; a++) {
        final verse = repository.getVerse(s, a);
        if (verse == null) continue;
        final raw = (verse.uthmaniWords as List<String>).join(' ');
        final norm = _normalizeArabic(raw);
        final tokens = norm.split(' ').where((t) => t.length >= 2).toSet();
        list.add(_IndexedVerse(
          surah: s,
          ayah: a,
          arabicText: raw,
          tokens: tokens,
          compact: norm.replaceAll(' ', ''),
        ));
      }
    }
    _index = list;
    return list;
  }

  static String _normalizeArabic(String input) {
    if (input.isEmpty) return '';
    final sb = StringBuffer();
    for (final rune in input.runes) {
      if ((rune >= 0x064B && rune <= 0x065F) ||
          rune == 0x0670 ||
          rune == 0x0640 ||
          (rune >= 0x06D6 && rune <= 0x06ED)) {
        continue;
      }
      switch (rune) {
        case 0x0622: // آ
        case 0x0623: // أ
        case 0x0625: // إ
        case 0x0671: // ٱ
          sb.write('ا');
          break;
        case 0x0649: // ى
          sb.write('ي');
          break;
        case 0x0629: // ة
          sb.write('ه');
          break;
        default:
          if ((rune >= 0x0621 && rune <= 0x064A) || rune == 0x20) {
            sb.writeCharCode(rune);
          } else {
            sb.write(' ');
          }
      }
    }
    return sb.toString().replaceAll(RegExp(r'\s+'), ' ').trim();
  }
}
