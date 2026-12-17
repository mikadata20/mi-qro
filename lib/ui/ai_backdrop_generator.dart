import 'dart:async';
import 'dart:convert';
import 'dart:io' as io;
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

enum AiBackdropEngine {
  cloudInstant,
  offlineLocalDiffusion,
}

enum AiBackdropStyle {
  cinematicNature,
  islamicArchitecture,
  starryNight,
  softWatercolor,
}

class OfflineDiffusionModel {
  final String id;
  final String name;
  final String subtitleId;
  final String subtitleEn;
  final String fileName;
  final String downloadUrl;
  final String sizeLabel;

  const OfflineDiffusionModel({
    required this.id,
    required this.name,
    required this.subtitleId,
    required this.subtitleEn,
    required this.fileName,
    required this.downloadUrl,
    required this.sizeLabel,
  });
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
/// Supports two engines:
/// 1. [AiBackdropEngine.cloudInstant] — Free HTTPS diffusion (Pollinations Flux/Turbo),
///    works on Web (Vercel) and all Android phones in ~3–6s without API keys.
/// 2. [AiBackdropEngine.offlineLocalDiffusion] — Connects to a local `Local-Diffusion` /
///    `stable-diffusion.cpp` HTTP endpoint (`sdapi/v1/txt2img`, e.g. `http://127.0.0.1:7860`)
///    on high-spec Android devices, with a built-in 100% offline 720×1280 Islamic scenic
///    procedural renderer fallback when no local server is running.
class AiBackdropGeneratorService {
  AiBackdropGeneratorService._();
  static final AiBackdropGeneratorService instance =
      AiBackdropGeneratorService._();

  static const String _prefLocalUrlKey = 'miqro_local_diffusion_url_v1';
  static const String _prefWebHistoryKey = 'miqro_ai_bg_history_web_v1';
  static const String defaultLocalDiffusionUrl = 'http://127.0.0.1:7860';
  static const String _vercelApiBase = 'https://mi-qro.vercel.app';
  static const MethodChannel _nativeChannel =
      MethodChannel('com.ngabar.app/local_diffusion');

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

  Future<bool> isNativeLocalDiffusionSupported() async {
    if (kIsWeb || !io.Platform.isAndroid) return false;
    try {
      final ok = await _nativeChannel.invokeMethod<bool>('isNativeSupported');
      return ok ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<void> cancelNativeGeneration() async {
    if (kIsWeb || !io.Platform.isAndroid) return;
    try {
      await _nativeChannel.invokeMethod<bool>('cancelGeneration');
    } catch (_) {}
  }

  Future<String?> getFirstDownloadedModelPath() async {
    if (kIsWeb) return null;
    final dir = await _getModelsDir();
    if (dir == null) return null;
    for (final m in offlineModels) {
      final f = io.File('${dir.path}/${m.fileName}');
      if (await f.exists() && await f.length() > 1024 * 1024) {
        return f.path;
      }
    }
    return null;
  }

  static const List<OfflineDiffusionModel> offlineModels = [
    OfflineDiffusionModel(
      id: 'sd15_q4',
      name: 'SD 1.5 Q4_0 (Ringan)',
      subtitleId: 'Untuk HP Android RAM 6 GB+ • Local-Diffusion',
      subtitleEn: 'For Android 6 GB+ RAM • Local-Diffusion',
      fileName: 'stable-diffusion-v1-5-pruned-emaonly-Q4_0.gguf',
      downloadUrl:
          'https://huggingface.co/second-state/stable-diffusion-v1-5-GGUF/resolve/main/stable-diffusion-v1-5-pruned-emaonly-Q4_0.gguf',
      sizeLabel: '~650 MB',
    ),
    OfflineDiffusionModel(
      id: 'sd15_q8',
      name: 'SD 1.5 Q8_0 (Detail Pro)',
      subtitleId: 'Untuk HP Flagship RAM 8–12 GB+ • Kualitas Tajam',
      subtitleEn: 'For Flagship 8–12 GB+ RAM • Sharp Quality',
      fileName: 'v1-5-pruned_Q8_0.gguf',
      downloadUrl:
          'https://huggingface.co/kostakoff/stable-diffusion-v1-5-GGUF/resolve/main/v1-5-pruned_Q8_0.gguf',
      sizeLabel: '~1.1 GB',
    ),
  ];

  String _localEndpointUrl = defaultLocalDiffusionUrl;
  String get localEndpointUrl => _localEndpointUrl;

  http.Client? _activeDownloadClient;
  bool _downloadCancelled = false;

  Future<io.Directory?> _getModelsDir() async {
    if (kIsWeb) return null;
    final base = await getApplicationDocumentsDirectory();
    final dir = io.Directory('${base.path}/offline_diffusion_models');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  Future<String?> getModelsDirectoryPath() async {
    final dir = await _getModelsDir();
    return dir?.path;
  }

  Future<Set<String>> getDownloadedModelIds() async {
    if (kIsWeb) return const {};
    final dir = await _getModelsDir();
    if (dir == null) return const {};
    final downloaded = <String>{};
    for (final m in offlineModels) {
      final f = io.File('${dir.path}/${m.fileName}');
      if (await f.exists() && await f.length() > 1024 * 1024) {
        downloaded.add(m.id);
      }
    }
    return downloaded;
  }

  void cancelActiveDownload() {
    _downloadCancelled = true;
    _activeDownloadClient?.close();
    _activeDownloadClient = null;
  }

  Future<bool> downloadModel(
    OfflineDiffusionModel model, {
    required void Function(double progress, int downloadedBytes, int totalBytes)
        onProgress,
  }) async {
    if (kIsWeb) {
      final uri = Uri.parse(model.downloadUrl);
      await launchUrl(uri, mode: LaunchMode.externalApplication);
      return false;
    }
    final dir = await _getModelsDir();
    if (dir == null) return false;

    final partFile = io.File('${dir.path}/${model.fileName}.part');
    final finalFile = io.File('${dir.path}/${model.fileName}');

    _downloadCancelled = false;
    const int maxAttempts = 6;
    Object? lastErr;

    // Try primary HuggingFace URL + mirror fallback on repeated socket resets
    final urls = <String>[
      model.downloadUrl,
      model.downloadUrl.replaceFirst('https://huggingface.co/', 'https://hf-mirror.com/'),
    ];

    for (int attempt = 0; attempt < maxAttempts; attempt++) {
      if (_downloadCancelled) {
        try {
          if (await partFile.exists()) await partFile.delete();
        } catch (_) {}
        return false;
      }

      final String activeUrl = urls[attempt % urls.length];
      final int existingBytes =
          await partFile.exists() ? await partFile.length() : 0;

      final client = http.Client();
      _activeDownloadClient = client;
      io.IOSink? sink;
      try {
        final req = http.Request('GET', Uri.parse(activeUrl));
        req.headers['User-Agent'] = 'MI-QRO-Android/1.3';
        if (existingBytes > 0) {
          req.headers['Range'] = 'bytes=$existingBytes-';
        }
        final res = await client.send(req).timeout(const Duration(seconds: 25));

        if (res.statusCode == 416 && existingBytes > 1024 * 1024) {
          // Already completely downloaded!
          if (await finalFile.exists()) await finalFile.delete();
          await partFile.rename(finalFile.path);
          onProgress(1.0, existingBytes, existingBytes);
          return true;
        }
        if (res.statusCode != 200 && res.statusCode != 206) {
          throw Exception('HTTP ${res.statusCode}');
        }

        final bool isResume = res.statusCode == 206 && existingBytes > 0;
        int received = isResume ? existingBytes : 0;
        final int contentLen = res.contentLength ?? 0;
        final int total =
            contentLen > 0 ? (isResume ? existingBytes + contentLen : contentLen) : 0;

        int lastReportedMs = 0;
        sink = partFile.openWrite(
          mode: isResume ? io.FileMode.append : io.FileMode.write,
        );

        await for (final chunk in res.stream.timeout(const Duration(seconds: 30))) {
          if (_downloadCancelled) {
            throw Exception('cancelled');
          }
          sink.add(chunk);
          received += chunk.length;
          final nowMs = DateTime.now().millisecondsSinceEpoch;
          if (nowMs - lastReportedMs > 180 || (total > 0 && received >= total)) {
            lastReportedMs = nowMs;
            final p = total > 0 ? (received / total).clamp(0.0, 1.0) : 0.0;
            onProgress(p, received, total);
          }
        }

        await sink.flush();
        await sink.close();
        sink = null;

        if (_downloadCancelled) {
          if (await partFile.exists()) await partFile.delete();
          return false;
        }
        if (total > 0 && received < total - 1024) {
          // Stream closed early before EOF — loop will auto-resume via HTTP Range!
          lastErr = 'Incomplete stream ($received / $total bytes)';
          continue;
        }

        if (await finalFile.exists()) await finalFile.delete();
        await partFile.rename(finalFile.path);
        onProgress(1.0, received, total > 0 ? total : received);
        return true;
      } catch (e) {
        try {
          await sink?.flush();
          await sink?.close();
        } catch (_) {}
        if (_downloadCancelled || e.toString().contains('cancelled')) {
          try {
            if (await partFile.exists()) await partFile.delete();
          } catch (_) {}
          rethrow;
        }
        lastErr = e;
        // Keep .part file intact so next retry resumes from exact byte offset!
        if (attempt < maxAttempts - 1) {
          await Future<void>.delayed(Duration(milliseconds: 1200 * (attempt + 1)));
        }
      } finally {
        client.close();
        if (identical(_activeDownloadClient, client)) {
          _activeDownloadClient = null;
        }
      }
    }

    throw Exception(lastErr ?? 'Download interrupted');
  }

  Future<void> deleteModel(OfflineDiffusionModel model) async {
    if (kIsWeb) return;
    final dir = await _getModelsDir();
    if (dir == null) return;
    final f = io.File('${dir.path}/${model.fileName}');
    if (await f.exists()) {
      await f.delete();
    }
  }

  Future<void> loadPrefs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString(_prefLocalUrlKey);
      if (saved != null && saved.trim().isNotEmpty) {
        _localEndpointUrl = saved.trim();
      }
    } catch (_) {}
  }

  Future<void> setLocalEndpointUrl(String url) async {
    final clean = url.trim().isEmpty ? defaultLocalDiffusionUrl : url.trim();
    _localEndpointUrl = clean;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefLocalUrlKey, clean);
    } catch (_) {}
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

  /// Generates a 9:16 backdrop image using the selected engine.
  Future<AiBackdropResult> generate({
    required String prompt,
    required AiBackdropEngine engine,
    required AiBackdropStyle style,
    int? seed,
    void Function(String status, double? progress)? onProgress,
  }) async {
    final int useSeed = seed ?? (DateTime.now().millisecondsSinceEpoch % 999999);

    if (engine == AiBackdropEngine.cloudInstant) {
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
      // Graceful fallback if completely offline:
      final fallbackBytes = await _renderOfflineIslamicScene(
        prompt: prompt,
        style: style,
        seed: useSeed,
      );
      await saveToHistory(
        bytes: fallbackBytes,
        prompt: prompt,
        engineLabel: 'Offline Scenic Art',
      );
      return AiBackdropResult(
        bytes: fallbackBytes,
        engineLabel: 'Offline Scenic Art',
        usedPrompt: prompt,
      );
    }

    // Offline / Local-Diffusion mode:
    // 1. FIRST: Execute downloaded .GGUF model natively on-device via C++ stable-diffusion.cpp JNI!
    if (!kIsWeb && io.Platform.isAndroid) {
      final modelPath = await getFirstDownloadedModelPath();
      if (modelPath != null && await isNativeLocalDiffusionSupported()) {
        final startedAt = DateTime.now();
        onProgress?.call('Memuat model AI Offline (.GGUF)...', 0.05);
        Timer? pollTimer;
        if (onProgress != null) {
          pollTimer = Timer.periodic(const Duration(milliseconds: 450), (_) async {
            try {
              final raw =
                  await _nativeChannel.invokeMethod<String>('getProgress') ??
                      'idle|0|0';
              final parts = raw.split('|');
              final stage = parts.isNotEmpty ? parts[0] : 'working';
              final completed =
                  parts.length > 1 ? (int.tryParse(parts[1]) ?? 0) : 0;
              final total =
                  parts.length > 2 ? (int.tryParse(parts[2]) ?? 0) : 0;
              final secs = DateTime.now().difference(startedAt).inSeconds;

              if (stage == 'sampling' && total > 0) {
                final frac = (completed / total).clamp(0.0, 1.0);
                final pct = (frac * 100).round();
                onProgress(
                  'AI Melukis: Langkah $completed/$total ($pct%) • ${secs}dtk',
                  0.15 + frac * 0.78,
                );
              } else if (stage == 'loading') {
                final frac = total > 0 ? (completed / total).clamp(0.0, 1.0) : 0.0;
                onProgress(
                  'Memuat model SD 1.5 ke RAM... • ${secs}dtk',
                  total > 0 ? 0.05 + frac * 0.10 : null,
                );
              } else if (stage == 'encoding' || stage == 'decoding') {
                onProgress('Menyelesaikan gambar 9:16... • ${secs}dtk', 0.95);
              } else {
                onProgress('AI Offline memproses... • ${secs}dtk', null);
              }
            } catch (_) {}
          });
        }
        try {
          final enPrompt = _extractEnglishSearchQuery(prompt);
          final sdPrompt =
              '$enPrompt, ultra detailed, cinematic lighting, 9:16 vertical wallpaper, no people, no faces, no text';
          final nativeBytes = await _nativeChannel.invokeMethod<Uint8List>(
            'generateImage',
            <String, dynamic>{
              'modelPath': modelPath,
              'prompt': sdPrompt,
              'negativePrompt':
                  'people, person, human, face, portrait, animal, text, watermark, blurry, distorted, ugly',
              'width': 256,
              'height': 448,
              'steps': 6,
              'cfgScale': 5.0,
              'seed': useSeed,
            },
          );
          if (nativeBytes != null && _isValidImageBytes(nativeBytes)) {
            await saveToHistory(
              bytes: nativeBytes,
              prompt: prompt,
              engineLabel: 'AI Offline Native (SD 1.5)',
            );
            return AiBackdropResult(
              bytes: nativeBytes,
              engineLabel: 'AI Offline Native (SD 1.5)',
              usedPrompt: prompt,
            );
          }
        } on PlatformException catch (e) {
          if (e.code == 'CANCELLED') {
            throw Exception('CANCELLED');
          }
          debugPrint('[AiBackdropGenerator] Native SD PlatformException: ${e.code} ${e.message}');
        } catch (e) {
          debugPrint('[AiBackdropGenerator] Native SD error: $e');
        } finally {
          pollTimer?.cancel();
        }
      }
    }

    // 2. Try user's local stable-diffusion.cpp / Local-Diffusion HTTP server if running.
    final localBytes = await _tryLocalDiffusionServer(prompt, useSeed);
    if (localBytes != null && _isValidImageBytes(localBytes)) {
      return AiBackdropResult(
        bytes: localBytes,
        engineLabel: 'Local-Diffusion (Offline)',
        usedPrompt: prompt,
      );
    }

    // 3. Seamless 100% offline procedural Islamic scenic art fallback (zero bytes download!).
    final proceduralBytes = await _renderOfflineIslamicScene(
      prompt: prompt,
      style: style,
      seed: useSeed,
    );
    return AiBackdropResult(
      bytes: proceduralBytes,
      engineLabel: 'Offline Scenic Art',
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

  Future<Uint8List?> _tryLocalDiffusionServer(String prompt, int seed) async {
    try {
      final base = _localEndpointUrl.endsWith('/')
          ? _localEndpointUrl.substring(0, _localEndpointUrl.length - 1)
          : _localEndpointUrl;
      final uri = Uri.parse('$base/sdapi/v1/txt2img');
      final res = await http
          .post(
            uri,
            headers: const {'Content-Type': 'application/json'},
            body: jsonEncode({
              'prompt': prompt,
              'negative_prompt':
                  'people, person, face, portrait, human, animal, text, watermark, signature, blurry, ugly',
              'width': 512,
              'height': 896,
              'steps': 12,
              'cfg_scale': 5.5,
              'seed': seed,
            }),
          )
          .timeout(const Duration(seconds: 6));
      if (res.statusCode == 200) {
        final decoded = jsonDecode(res.body);
        if (decoded is Map &&
            decoded['images'] is List &&
            (decoded['images'] as List).isNotEmpty) {
          final String b64 = (decoded['images'] as List).first.toString();
          final clean = b64.contains(',') ? b64.split(',').last : b64;
          final bytes = base64Decode(clean);
          if (bytes.length > 2048) return bytes;
        }
      }
    } catch (_) {
      // Local-Diffusion daemon not running — caller falls back to built-in offline art.
    }
    return null;
  }

  /// 100% offline 720×1280 9:16 vivid Islamic scenic artwork generator using `dart:ui`.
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
