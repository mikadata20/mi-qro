import 'dart:async';
import 'dart:convert';
import 'dart:io' as io;
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum AiBackdropStyle {
  cinematicNature,
  islamicArchitecture,
  starryNight,
  softWatercolor,
}

class AiBackdropResult {
  final Uint8List bytes;
  final String engineLabel;
  final String usedPrompt;

  const AiBackdropResult({
    required this.bytes,
    required this.engineLabel,
    required this.usedPrompt,
  });
}

class SavedAiBackdrop {
  final String id;
  final String prompt;
  final String engineLabel;
  final int createdAtMs;
  final Uint8List bytes;

  const SavedAiBackdrop({
    required this.id,
    required this.prompt,
    required this.engineLabel,
    required this.createdAtMs,
    required this.bytes,
  });
}

/// Generates adab-safe 9:16 Islamic scenic backdrops from a Quran ayah's meaning.
///
/// Uses **AI Pro (Online)** via `/api/generate-backdrop` (Flux.1-schnell -> Gemini Imagen 3
/// -> HuggingFace Flux -> HD 9:16 visual) and automatically saves every generated backdrop
/// into **Local History** for instant 100% offline reuse (zero native APK bloat).
class AiBackdropGeneratorService {
  AiBackdropGeneratorService._();
  static final AiBackdropGeneratorService instance =
      AiBackdropGeneratorService._();

  static const String _prefWebHistoryKey = 'miqro_ai_bg_history_web_v1';
  static const String _vercelApiBase = 'https://mi-qro.vercel.app';

  // In-memory history cache (fast reuse + Web session persistence)
  final List<SavedAiBackdrop> _memoryHistory = <SavedAiBackdrop>[];

  Future<io.Directory?> _getHistoryDir() async {
    if (kIsWeb) return null;
    final base = await getApplicationDocumentsDirectory();
    final dir = io.Directory('${base.path}/ai_backdrop_history');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  /// Loads locally saved AI backdrops (newest first) for 100% offline instant reuse.
  Future<List<SavedAiBackdrop>> getHistory() async {
    if (kIsWeb) {
      if (_memoryHistory.isNotEmpty) {
        return List<SavedAiBackdrop>.unmodifiable(_memoryHistory);
      }
      try {
        final prefs = await SharedPreferences.getInstance();
        final raw = prefs.getString(_prefWebHistoryKey);
        if (raw != null && raw.isNotEmpty) {
          final list = jsonDecode(raw) as List<dynamic>;
          for (final item in list) {
            if (item is Map<String, dynamic>) {
              final b64 = item['b64'] as String? ?? '';
              if (b64.isEmpty) continue;
              final bytes = base64Decode(b64);
              if (_isValidImageBytes(bytes)) {
                _memoryHistory.add(SavedAiBackdrop(
                  id: item['id'] as String? ?? '',
                  prompt: item['prompt'] as String? ?? '',
                  engineLabel: item['engineLabel'] as String? ?? 'AI Pro',
                  createdAtMs: (item['createdAtMs'] as num?)?.toInt() ?? 0,
                  bytes: bytes,
                ));
              }
            }
          }
        }
      } catch (_) {}
      return List<SavedAiBackdrop>.unmodifiable(_memoryHistory);
    }

    final dir = await _getHistoryDir();
    if (dir == null) return const [];
    final idxFile = io.File('${dir.path}/index.json');
    if (!await idxFile.exists()) return const [];
    try {
      final raw = await idxFile.readAsString();
      final list = jsonDecode(raw) as List<dynamic>;
      final out = <SavedAiBackdrop>[];
      for (final item in list) {
        if (item is! Map<String, dynamic>) continue;
        final id = item['id'] as String? ?? '';
        final fileName = item['file'] as String? ?? '';
        if (id.isEmpty || fileName.isEmpty) continue;
        final imgFile = io.File('${dir.path}/$fileName');
        if (!await imgFile.exists()) continue;
        final bytes = await imgFile.readAsBytes();
        if (_isValidImageBytes(bytes)) {
          out.add(SavedAiBackdrop(
            id: id,
            prompt: item['prompt'] as String? ?? '',
            engineLabel: item['engineLabel'] as String? ?? 'AI Pro',
            createdAtMs: (item['createdAtMs'] as num?)?.toInt() ?? 0,
            bytes: bytes,
          ));
        }
      }
      _memoryHistory
        ..clear()
        ..addAll(out);
      return out;
    } catch (_) {
      return const [];
    }
  }

  /// Automatically saves a generated AI backdrop into Local History (100% offline reuse).
  Future<SavedAiBackdrop> saveToHistory({
    required Uint8List bytes,
    required String prompt,
    required String engineLabel,
  }) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final id = 'bg_$now';
    final entry = SavedAiBackdrop(
      id: id,
      prompt: prompt,
      engineLabel: engineLabel,
      createdAtMs: now,
      bytes: bytes,
    );

    _memoryHistory.insert(0, entry);
    if (_memoryHistory.length > 20) {
      _memoryHistory.removeRange(20, _memoryHistory.length);
    }

    if (kIsWeb) {
      // Persist up to 4 compact items in SharedPreferences so reload keeps recent backdrops
      try {
        final prefs = await SharedPreferences.getInstance();
        final compact = _memoryHistory
            .where((e) => e.bytes.length <= 450 * 1024)
            .take(4)
            .map((e) => {
                  'id': e.id,
                  'prompt': e.prompt,
                  'engineLabel': e.engineLabel,
                  'createdAtMs': e.createdAtMs,
                  'b64': base64Encode(e.bytes),
                })
            .toList();
        await prefs.setString(_prefWebHistoryKey, jsonEncode(compact));
      } catch (_) {}
      return entry;
    }

    try {
      final dir = await _getHistoryDir();
      if (dir != null) {
        final ext = (bytes.length >= 4 &&
                bytes[0] == 0x89 &&
                bytes[1] == 0x50 &&
                bytes[2] == 0x4E &&
                bytes[3] == 0x47)
            ? 'png'
            : 'jpg';
        final fileName = '$id.$ext';
        await io.File('${dir.path}/$fileName').writeAsBytes(bytes, flush: true);

        final idxFile = io.File('${dir.path}/index.json');
        List<Map<String, dynamic>> meta = <Map<String, dynamic>>[];
        if (await idxFile.exists()) {
          try {
            final parsed = jsonDecode(await idxFile.readAsString()) as List<dynamic>;
            meta = parsed.whereType<Map<String, dynamic>>().toList();
          } catch (_) {}
        }
        meta.insert(0, {
          'id': id,
          'file': fileName,
          'prompt': prompt,
          'engineLabel': engineLabel,
          'createdAtMs': now,
        });
        // Prune oldest beyond 24 items
        while (meta.length > 24) {
          final removed = meta.removeLast();
          final oldFile = removed['file'] as String?;
          if (oldFile != null && oldFile.isNotEmpty) {
            try {
              final f = io.File('${dir.path}/$oldFile');
              if (await f.exists()) await f.delete();
            } catch (_) {}
          }
        }
        await idxFile.writeAsString(jsonEncode(meta), flush: true);
      }
    } catch (_) {}
    return entry;
  }

  Future<void> deleteHistoryItem(String id) async {
    _memoryHistory.removeWhere((e) => e.id == id);
    if (kIsWeb) {
      try {
        final prefs = await SharedPreferences.getInstance();
        final compact = _memoryHistory
            .where((e) => e.bytes.length <= 450 * 1024)
            .take(4)
            .map((e) => {
                  'id': e.id,
                  'prompt': e.prompt,
                  'engineLabel': e.engineLabel,
                  'createdAtMs': e.createdAtMs,
                  'b64': base64Encode(e.bytes),
                })
            .toList();
        await prefs.setString(_prefWebHistoryKey, jsonEncode(compact));
      } catch (_) {}
      return;
    }
    try {
      final dir = await _getHistoryDir();
      if (dir == null) return;
      final idxFile = io.File('${dir.path}/index.json');
      if (!await idxFile.exists()) return;
      final parsed = jsonDecode(await idxFile.readAsString()) as List<dynamic>;
      final meta = parsed.whereType<Map<String, dynamic>>().toList();
      final idx = meta.indexWhere((m) => m['id'] == id);
      if (idx != -1) {
        final removed = meta.removeAt(idx);
        final fName = removed['file'] as String?;
        if (fName != null && fName.isNotEmpty) {
          final f = io.File('${dir.path}/$fName');
          if (await f.exists()) await f.delete();
        }
        await idxFile.writeAsString(jsonEncode(meta), flush: true);
      }
    } catch (_) {}
  }

  /// Calls Vercel `/api/generate-backdrop` (Flux.1-schnell -> Gemini Imagen 3 -> HF Flux -> HD 9:16).
  Future<AiBackdropResult?> _tryVercelAiPro(
    String prompt,
    AiBackdropStyle style,
    int seed,
  ) async {
    final enQuery = _extractEnglishSearchQuery(prompt);
    final uri = kIsWeb
        ? Uri.parse('/api/generate-backdrop')
        : Uri.parse('$_vercelApiBase/api/generate-backdrop');
    try {
      final res = await http
          .post(
            uri,
            headers: const {'Content-Type': 'application/json'},
            body: jsonEncode({
              'prompt': prompt,
              'query': enQuery,
              'style': style.name,
              'seed': seed,
            }),
          )
          .timeout(const Duration(seconds: 28));
      if (res.statusCode == 200 && _isValidImageBytes(res.bodyBytes)) {
        final engineHeader =
            res.headers['x-miqro-engine']?.trim() ?? 'AI Pro (9:16)';
        return AiBackdropResult(
          bytes: res.bodyBytes,
          engineLabel: engineHeader,
          usedPrompt: prompt,
        );
      }
    } catch (e) {
      debugPrint('[AiBackdropGenerator] Vercel AI Pro fallback: $e');
    }
    return null;
  }

  /// Builds an adab-safe (strictly aniconic: no faces/people/text) 9:16 visual prompt
  /// tailored to the Quran ayah's translation keywords and selected visual style.
  String buildIslamicPromptFromAyah({
    required String surahName,
    required int surah,
    required int ayah,
    String? translationText,
    AiBackdropStyle style = AiBackdropStyle.cinematicNature,
  }) {
    final t = (translationText ?? '').toLowerCase();
    String scene;

    if (t.contains('salat') ||
        t.contains('shalat') ||
        t.contains('sholat') ||
        t.contains('prayer') ||
        t.contains('masjid') ||
        t.contains('sujud') ||
        t.contains('mosque')) {
      scene =
          'serene grand mosque courtyard at golden dawn, warm sunlight rays through ornate Islamic arches, peaceful marble reflection';
    } else if (t.contains('surga') ||
        t.contains('taman') ||
        t.contains('sungai') ||
        t.contains('garden') ||
        t.contains('paradise') ||
        t.contains('river')) {
      scene =
          'lush tranquil emerald valley garden with crystal clear flowing stream, soft golden mist, blooming white flowers';
    } else if (t.contains('laut') ||
        t.contains('air') ||
        t.contains('bahtera') ||
        t.contains('sea') ||
        t.contains('ocean') ||
        t.contains('water')) {
      scene =
          'calm majestic twilight ocean horizon reflecting soft golden and turquoise sky, gentle waves, tranquil atmosphere';
    } else if (t.contains('gunung') ||
        t.contains('bumi') ||
        t.contains('mountain') ||
        t.contains('earth')) {
      scene =
          'majestic misty mountain peaks at sunrise, soft golden clouds, serene epic nature landscape';
    } else if (t.contains('hujan') ||
        t.contains('awan') ||
        t.contains('rain') ||
        t.contains('cloud')) {
      scene =
          'gentle golden rain over peaceful green hills, dramatic soft clouds parting with warm sunbeams';
    } else if (t.contains('malam') ||
        t.contains('bintang') ||
        t.contains('bulan') ||
        t.contains('night') ||
        t.contains('star') ||
        t.contains('moon')) {
      scene =
          'deep indigo starry night sky with glowing crescent moon over quiet desert dunes and distant mosque domes';
    } else if (t.contains('cahaya') ||
        t.contains('fajar') ||
        t.contains('subuh') ||
        t.contains('light') ||
        t.contains('dawn')) {
      scene =
          'radiant golden dawn light breaking through tranquil clouds over Islamic domes, warm spiritual glow';
    } else {
      scene =
          'peaceful Islamic sanctuary domes at twilight with soft golden lantern glow, serene sky and calm nature';
    }

    final String styleClause = switch (style) {
      AiBackdropStyle.cinematicNature =>
        'cinematic 8k landscape photography, atmospheric volumetric lighting, ultra sharp',
      AiBackdropStyle.islamicArchitecture =>
        'fine architectural photography, intricate Islamic geometric arches, warm emerald and gold palette',
      AiBackdropStyle.starryNight =>
        'dreamy astrophotography, glowing crescent moon, deep emerald-midnight sky, soft golden bokeh',
      AiBackdropStyle.softWatercolor =>
        'fine art soft watercolor and gold leaf illustration, tranquil ethereal lighting',
    };

    final String cleanTrans = (translationText ?? '').trim();
    final String shortTrans = cleanTrans.length > 180
        ? '${cleanTrans.substring(0, 180)}...'
        : cleanTrans;
    final String meaningPrefix = shortTrans.isNotEmpty
        ? 'Visualizing Quran $surahName ($surah:$ayah) meaning: "$shortTrans" — '
        : '';

    return '$meaningPrefix$scene, $styleClause, vertical 9:16 portrait wallpaper, dark subtle center for text readability, strictly no people, no human figures, no faces, no animals, no text, no watermark';
  }

  bool _isValidImageBytes(Uint8List b) {
    if (b.length < 16) return false;
    // PNG: 89 50 4E 47
    if (b[0] == 0x89 && b[1] == 0x50 && b[2] == 0x4E && b[3] == 0x47) {
      return true;
    }
    // JPEG: FF D8 FF
    if (b[0] == 0xFF && b[1] == 0xD8 && b[2] == 0xFF) {
      return true;
    }
    // WEBP: RIFF....WEBP
    if (b[0] == 0x52 &&
        b[1] == 0x49 &&
        b[2] == 0x46 &&
        b[3] == 0x46 &&
        b[8] == 0x57 &&
        b[9] == 0x45 &&
        b[10] == 0x42 &&
        b[11] == 0x50) {
      return true;
    }
    return false;
  }

  /// Generates a 9:16 backdrop image via AI Pro (Online) and saves it to Local History.
  Future<AiBackdropResult> generate({
    required String prompt,
    required AiBackdropStyle style,
    int? seed,
    void Function(String status, double? progress)? onProgress,
  }) async {
    final int useSeed = seed ?? (DateTime.now().millisecondsSinceEpoch % 999999);

    onProgress?.call('⚡ AI Pro (Flux / Imagen / HD) melukis 9:16...', null);
    final proResult = await _tryVercelAiPro(prompt, style, useSeed);
    if (proResult != null) {
      await saveToHistory(
        bytes: proResult.bytes,
        prompt: prompt,
        engineLabel: proResult.engineLabel,
      );
      return proResult;
    }

    onProgress?.call('Mencari foto HD 9:16...', null);
    final photoBytes = await _tryOpenverseTallPhoto(prompt, useSeed);
    if (photoBytes != null) {
      await saveToHistory(
        bytes: photoBytes,
        prompt: prompt,
        engineLabel: 'AI Pro HD Visual (9:16)',
      );
      return AiBackdropResult(
        bytes: photoBytes,
        engineLabel: 'AI Pro HD Visual (9:16)',
        usedPrompt: prompt,
      );
    }

    // Graceful lightweight Dart fallback if device has no internet connection at all:
    final fallbackBytes = await _renderOfflineIslamicScene(
      prompt: prompt,
      style: style,
      seed: useSeed,
    );
    await saveToHistory(
      bytes: fallbackBytes,
      prompt: prompt,
      engineLabel: 'Islamic Scenic Art',
    );
    return AiBackdropResult(
      bytes: fallbackBytes,
      engineLabel: 'Islamic Scenic Art',
      usedPrompt: prompt,
    );
  }

  static const Map<String, String> _idToEnVisualTerms = {
    'bunga': 'flower',
    'mawar': 'rose flower',
    'melati': 'jasmine flower',
    'anggrek': 'orchid flower',
    'tulip': 'tulip flower',
    'sakura': 'cherry blossom',
    'teratai': 'lotus flower',
    'hutan': 'forest',
    'air terjun': 'waterfall',
    'masjid': 'mosque',
    'kabah': 'mecca kaaba',
    'ka\'bah': 'mecca kaaba',
    'mekkah': 'mecca',
    'mekah': 'mecca',
    'madinah': 'medina mosque',
    'laut': 'ocean',
    'lautan': 'ocean',
    'pantai': 'beach',
    'gunung': 'mountain',
    'pegunungan': 'mountain',
    'hujan': 'rain',
    'langit': 'sky',
    'bintang': 'starry night',
    'bulan': 'moon night',
    'senja': 'sunset',
    'sore': 'sunset',
    'fajar': 'sunrise',
    'pagi': 'sunrise',
    'subuh': 'dawn sky',
    'taman': 'garden',
    'surga': 'paradise garden',
    'sungai': 'river',
    'gurun': 'desert',
    'pasir': 'desert',
    'awan': 'clouds',
    'cahaya': 'golden light',
    'lentera': 'lantern',
    'pohon': 'tree',
    'daun': 'leaves',
    'danau': 'lake',
    'salju': 'snow',
    'sawah': 'rice field',
    'malam': 'night sky',
    'sholat': 'mosque',
    'shalat': 'mosque',
    'salat': 'mosque',
    'sujud': 'mosque',
    'quran': 'quran',
    'alquran': 'quran',
    'kaligrafi': 'islamic calligraphy',
    'pelangi': 'rainbow',
    'embun': 'morning dew',
    'kupu': 'butterfly',
  };

  String _extractEnglishSearchQuery(String rawPrompt) {
    String p = rawPrompt.toLowerCase();
    // If prompt is an Auto-Pro generated prompt ("Visualizing Quran ... — <scene>, ...")
    if (p.contains('—')) {
      p = p.split('—').last;
    }
    if (p.contains(',')) {
      p = p.split(',').first;
    }
    // Translate Indonesian visual keywords to English first
    final matchedTerms = <String>[];
    for (final entry in _idToEnVisualTerms.entries) {
      if (p.contains(entry.key)) {
        matchedTerms.add(entry.value);
        if (matchedTerms.length >= 2) break;
      }
    }
    if (matchedTerms.isNotEmpty) {
      return matchedTerms.join(' ');
    }
    // Otherwise clean filler words and keep core 1–3 words
    const stopWords = {
      'buat', 'buatkan', 'gambar', 'image', 'foto', 'photo', 'latar',
      'background', 'wallpaper', 'yang', 'dari', 'tentang', 'di', 'ke',
      'dan', 'dengan', 'untuk', 'make', 'create', 'generate', 'a', 'an',
      'the', 'of', 'in', 'with', 'vertical', 'portrait', '9:16', 'serene',
      'peaceful', 'cinematic', 'strictly', 'no', 'people', 'faces',
    };
    final words = p
        .replaceAll(RegExp(r'[^a-z0-9\s]'), ' ')
        .split(RegExp(r'\s+'))
        .where((w) => w.length >= 3 && !stopWords.contains(w))
        .take(3)
        .toList();
    return words.isEmpty ? 'islamic mosque dawn' : words.join(' ');
  }

  Future<Uint8List?> _tryOpenverseTallPhoto(String prompt, int seed) async {
    final query = _extractEnglishSearchQuery(prompt);
    final encoded = Uri.encodeQueryComponent(query);
    final searchUrls = <String>[
      'https://api.openverse.org/v1/images/?q=$encoded&aspect_ratio=tall&page_size=12&mature=false',
      'https://api.openverse.org/v1/images/?q=$encoded&page_size=10&mature=false',
    ];

    for (final searchUrl in searchUrls) {
      try {
        final res = await http.get(
          Uri.parse(searchUrl),
          headers: const {'User-Agent': 'MI-QRO/1.3 (https://mi-qro.vercel.app)'},
        ).timeout(const Duration(seconds: 10));
        if (res.statusCode != 200) continue;
        final decoded = jsonDecode(res.body);
        if (decoded is! Map || decoded['results'] is! List) continue;
        final results = decoded['results'] as List;
        if (results.isEmpty) continue;

        final int startIdx = seed % results.length;
        final int tries = math.min(5, results.length);
        for (int t = 0; t < tries; t++) {
          final item = results[(startIdx + t) % results.length];
          if (item is! Map) continue;
          final candidates = <String>[
            if (item['url'] is String) item['url'] as String,
            if (!kIsWeb && item['thumbnail'] is String)
              item['thumbnail'] as String,
          ];
          for (final imgUrl in candidates) {
            if (!imgUrl.startsWith('https://')) continue;
            try {
              final imgRes = await http
                  .get(Uri.parse(imgUrl))
                  .timeout(const Duration(seconds: 9));
              if (imgRes.statusCode == 200 &&
                  _isValidImageBytes(imgRes.bodyBytes)) {
                return imgRes.bodyBytes;
              }
            } catch (_) {}
          }
        }
      } catch (_) {}
    }
    return null;
  }

  /// Lightweight 720×1280 9:16 Islamic scenic artwork fallback using `dart:ui` (zero native bloat).
  /// Designed with luminous skies, radiant volumetric light, and focal silhouettes positioned
  /// cleanly in the visible middle-upper canvas (never hidden behind the bottom drawer).
  Future<Uint8List> _renderOfflineIslamicScene({
    required String prompt,
    required AiBackdropStyle style,
    required int seed,
  }) async {
    const double w = 720;
    const double h = 1280;
    final rng = math.Random(seed);
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder, const Rect.fromLTWH(0, 0, w, h));

    final pLower = prompt.toLowerCase();
    final List<Color> skyColors = switch (style) {
      AiBackdropStyle.cinematicNature => pLower.contains('dawn') ||
              pLower.contains('fajar') ||
              pLower.contains('sunrise') ||
              pLower.contains('cahaya')
          ? const [Color(0xFF1E1B4B), Color(0xFFB45309), Color(0xFFFBBF24)]
          : const [Color(0xFF064E3B), Color(0xFF0F766E), Color(0xFF2DD4BF)],
      AiBackdropStyle.islamicArchitecture => const [
          Color(0xFF0F172A),
          Color(0xFF115E59),
          Color(0xFFD97706),
        ],
      AiBackdropStyle.starryNight => const [
          Color(0xFF090D24),
          Color(0xFF1E3A8A),
          Color(0xFF0E7490),
        ],
      AiBackdropStyle.softWatercolor => const [
          Color(0xFF312E81),
          Color(0xFF9D174D),
          Color(0xFFF59E0B),
        ],
    };

    // 1. Vivid luminous sky gradient
    final skyPaint = Paint()
      ..shader = ui.Gradient.linear(
        const Offset(0, 0),
        const Offset(0, h),
        skyColors,
        const [0.0, 0.52, 1.0],
      );
    canvas.drawRect(const Rect.fromLTWH(0, 0, w, h), skyPaint);

    // 2. Radiant celestial glow + volumetric light rays
    final double orbX = w * (0.28 + rng.nextDouble() * 0.44);
    final double orbY = h * (0.20 + rng.nextDouble() * 0.10);
    final glowPaint = Paint()
      ..shader = ui.Gradient.radial(
        Offset(orbX, orbY),
        340,
        [
          const Color(0xFFFEF08A).withValues(alpha: 0.78),
          const Color(0xFFF59E0B).withValues(alpha: 0.34),
          Colors.transparent,
        ],
        const [0.0, 0.42, 1.0],
      );
    canvas.drawCircle(Offset(orbX, orbY), 340, glowPaint);

    // Volumetric sunbeams fanning across the sky
    final beamPaint = Paint()
      ..color = const Color(0xFFFEF3C7).withValues(alpha: 0.14)
      ..strokeWidth = 38
      ..strokeCap = StrokeCap.round;
    for (int i = -2; i <= 2; i++) {
      canvas.drawLine(
        Offset(orbX, orbY),
        Offset(w * 0.5 + i * 240, h * 0.78),
        beamPaint,
      );
    }

    // Glowing crescent moon
    canvas.drawCircle(
      Offset(orbX, orbY),
      44,
      Paint()..color = const Color(0xFFFFFBEB),
    );
    canvas.drawCircle(
      Offset(orbX + 16, orbY - 8),
      38,
      Paint()..color = skyColors.first.withValues(alpha: 0.92),
    );

    // 3. Soft atmospheric clouds
    final cloudPaint = Paint()..color = Colors.white.withValues(alpha: 0.14);
    for (int i = 0; i < 6; i++) {
      final cx = rng.nextDouble() * w;
      final cy = h * (0.14 + rng.nextDouble() * 0.34);
      final cw = 180 + rng.nextDouble() * 200;
      canvas.drawOval(
        Rect.fromCenter(center: Offset(cx, cy), width: cw, height: cw * 0.28),
        cloudPaint,
      );
    }

    // 4. Twinkling starfield & golden bokeh motes
    final starPaint = Paint();
    for (int i = 0; i < 95; i++) {
      final sx = rng.nextDouble() * w;
      final sy = rng.nextDouble() * (h * 0.62);
      final r = 1.1 + rng.nextDouble() * 2.8;
      starPaint.color = const Color(0xFFFEF9C3)
          .withValues(alpha: 0.35 + rng.nextDouble() * 0.60);
      canvas.drawCircle(Offset(sx, sy), r, starPaint);
    }

    // 5. Theme-specific scenic composition placed prominently at h * 0.56..0.80
    if (pLower.contains('bunga') ||
        pLower.contains('flower') ||
        pLower.contains('mawar') ||
        pLower.contains('rose') ||
        pLower.contains('melati') ||
        pLower.contains('sakura') ||
        pLower.contains('tulip')) {
      // Blooming Luminous Floral Garden (works 100% offline!)
      final stemPaint = Paint()
        ..color = const Color(0xFF065F46)
        ..strokeWidth = 6
        ..strokeCap = StrokeCap.round;
      final petalColors = [
        const Color(0xFFF472B6),
        const Color(0xFFFBBF24),
        const Color(0xFFFB7185),
        const Color(0xFFFDE68A),
      ];
      for (int f = 0; f < 9; f++) {
        final fx = w * (0.12 + (f % 3) * 0.36 + (rng.nextDouble() - 0.5) * 0.14);
        final fy = h * (0.48 + (f ~/ 3) * 0.14 + (rng.nextDouble() - 0.5) * 0.05);
        final r = 28.0 + rng.nextDouble() * 24.0;
        canvas.drawLine(Offset(fx, fy + r * 0.6), Offset(fx + (rng.nextDouble() - 0.5) * 30, h), stemPaint);
        final col = petalColors[f % petalColors.length];
        final petalPaint = Paint()..color = col.withValues(alpha: 0.90);
        for (int p = 0; p < 6; p++) {
          final ang = (p * math.pi * 2 / 6) + (f * 0.3);
          canvas.drawCircle(
            Offset(fx + math.cos(ang) * r * 0.65, fy + math.sin(ang) * r * 0.65),
            r * 0.52,
            petalPaint,
          );
        }
        canvas.drawCircle(
          Offset(fx, fy),
          r * 0.36,
          Paint()..color = const Color(0xFFFEF08A),
        );
      }
    } else if (pLower.contains('ocean') ||
        pLower.contains('laut') ||
        pLower.contains('sea') ||
        pLower.contains('bahtera')) {
      final waterTop = h * 0.56;
      canvas.drawRect(
        Rect.fromLTWH(0, waterTop, w, h - waterTop),
        Paint()
          ..shader = ui.Gradient.linear(
            Offset(0, waterTop),
            const Offset(0, h),
            const [Color(0xFF0284C7), Color(0xFF0C4A6E), Color(0xFF082F49)],
            const [0.0, 0.45, 1.0],
          ),
      );
      final shimmerPaint = Paint()..strokeCap = StrokeCap.round;
      for (int i = 0; i < 28; i++) {
        final ry = waterTop + 14 + i * 16.0;
        final rw = (180 - i * 4.2).clamp(28.0, 180.0);
        shimmerPaint
          ..color = const Color(0xFFFEF08A)
              .withValues(alpha: (0.72 - i * 0.02).clamp(0.12, 0.72))
          ..strokeWidth = 3.5;
        canvas.drawLine(
          Offset(orbX - rw * 0.5 + (rng.nextDouble() - 0.5) * 22, ry),
          Offset(orbX + rw * 0.5 + (rng.nextDouble() - 0.5) * 22, ry),
          shimmerPaint,
        );
      }
    } else if (pLower.contains('garden') ||
        pLower.contains('surga') ||
        pLower.contains('taman') ||
        pLower.contains('sungai') ||
        pLower.contains('paradise') ||
        pLower.contains('river')) {
      final valley = Path()
        ..moveTo(0, h * 0.58)
        ..quadraticBezierTo(w * 0.28, h * 0.48, w * 0.52, h * 0.58)
        ..quadraticBezierTo(w * 0.78, h * 0.46, w, h * 0.56)
        ..lineTo(w, h)
        ..lineTo(0, h)
        ..close();
      canvas.drawPath(valley, Paint()..color = const Color(0xFF065F46));
      final river = Path()
        ..moveTo(w * 0.44, h * 0.57)
        ..quadraticBezierTo(w * 0.65, h * 0.70, w * 0.34, h * 0.84)
        ..quadraticBezierTo(w * 0.24, h * 0.94, w * 0.50, h)
        ..lineTo(w * 0.78, h)
        ..quadraticBezierTo(w * 0.54, h * 0.84, w * 0.74, h * 0.70)
        ..quadraticBezierTo(w * 0.62, h * 0.62, w * 0.55, h * 0.57)
        ..close();
      canvas.drawPath(
        river,
        Paint()
          ..shader = ui.Gradient.linear(
            Offset(0, h * 0.57),
            const Offset(0, h),
            const [Color(0xFF5EEAD4), Color(0xFF14B8A6), Color(0xFF0F766E)],
            const [0.0, 0.5, 1.0],
          ),
      );
    } else if (pLower.contains('mountain') || pLower.contains('gunung')) {
      final m1 = Path()
        ..moveTo(0, h * 0.68)
        ..lineTo(w * 0.24, h * 0.44)
        ..lineTo(w * 0.54, h * 0.60)
        ..lineTo(w * 0.78, h * 0.40)
        ..lineTo(w, h * 0.62)
        ..lineTo(w, h)
        ..lineTo(0, h)
        ..close();
      canvas.drawPath(m1, Paint()..color = const Color(0xFF134E4A));
      final m2 = Path()
        ..moveTo(0, h * 0.74)
        ..lineTo(w * 0.36, h * 0.54)
        ..lineTo(w * 0.68, h * 0.68)
        ..lineTo(w, h * 0.56)
        ..lineTo(w, h)
        ..lineTo(0, h)
        ..close();
      canvas.drawPath(m2, Paint()..color = const Color(0xFF062E26));
    } else {
      // Iconic Grand Mosque Domes & Twin Minarets with Glowing Golden Arch Windows
      if (pLower.contains('rain') || pLower.contains('hujan')) {
        final rainPaint = Paint()
          ..color = Colors.white.withValues(alpha: 0.28)
          ..strokeWidth = 1.8;
        for (int i = 0; i < 75; i++) {
          final rx = rng.nextDouble() * w;
          final ry = rng.nextDouble() * (h * 0.72);
          canvas.drawLine(Offset(rx, ry), Offset(rx - 12, ry + 40), rainPaint);
        }
      }
      // Horizon dunes
      final hill1 = Path()
        ..moveTo(0, h * 0.62)
        ..quadraticBezierTo(w * 0.30, h * 0.53, w * 0.58, h * 0.60)
        ..quadraticBezierTo(w * 0.84, h * 0.66, w, h * 0.57)
        ..lineTo(w, h)
        ..lineTo(0, h)
        ..close();
      canvas.drawPath(
        hill1,
        Paint()..color = const Color(0xFF064E3B).withValues(alpha: 0.72),
      );

      final double baseY = h * 0.68;
      final silPaint = Paint()..color = const Color(0xFF052E24);
      final goldStroke = Paint()
        ..color = const Color(0xFFFBBF24).withValues(alpha: 0.75)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3.0;

      // Mosque base & glowing horizon reflection
      canvas.drawRect(Rect.fromLTWH(0, baseY, w, h - baseY), silPaint);
      // Central grand dome
      final mainDome =
          Rect.fromCenter(center: Offset(w * 0.5, baseY), width: 290, height: 225);
      canvas.drawOval(mainDome, silPaint);
      canvas.drawOval(mainDome, goldStroke);
      // Side domes
      for (final dx in [w * 0.23, w * 0.77]) {
        final dRect =
            Rect.fromCenter(center: Offset(dx, baseY + 14), width: 135, height: 110);
        canvas.drawOval(dRect, silPaint);
        canvas.drawOval(dRect, goldStroke);
      }
      // Twin minarets
      for (final mx in [w * 0.12, w * 0.88]) {
        canvas.drawRect(Rect.fromLTWH(mx - 16, baseY - 220, 32, 230), silPaint);
        final spire = Path()
          ..moveTo(mx - 18, baseY - 220)
          ..lineTo(mx, baseY - 280)
          ..lineTo(mx + 18, baseY - 220)
          ..close();
        canvas.drawPath(spire, silPaint);
        canvas.drawPath(spire, goldStroke);
        // Glowing minaret lantern
        canvas.drawCircle(
          Offset(mx, baseY - 200),
          9,
          Paint()..color = const Color(0xFFFEF08A),
        );
      }
      // Warm glowing arched mosque windows (immediately visible in middle-lower canvas!)
      final winPaint = Paint()..color = const Color(0xFFFDE047).withValues(alpha: 0.88);
      for (int i = -2; i <= 2; i++) {
        final wx = w * 0.5 + i * 76.0;
        final wy = baseY + 26;
        canvas.drawRRect(
          RRect.fromRectAndCorners(
            Rect.fromCenter(center: Offset(wx, wy), width: 26, height: 42),
            topLeft: const Radius.circular(14),
            topRight: const Radius.circular(14),
          ),
          winPaint,
        );
      }
      // Warm golden light halo behind mosque
      canvas.drawCircle(
        Offset(w * 0.5, baseY + 10),
        260,
        Paint()
          ..shader = ui.Gradient.radial(
            Offset(w * 0.5, baseY + 10),
            260,
            [
              const Color(0xFFF59E0B).withValues(alpha: 0.34),
              Colors.transparent,
            ],
          ),
      );
    }

    final picture = recorder.endRecording();
    final image = await picture.toImage(w.toInt(), h.toInt());
    final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
    return byteData!.buffer.asUint8List();
  }
}
