import 'dart:convert';
import 'dart:io' as io;
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'pitch_maqam_analyzer.dart';

enum SvrcEngineType { seedVc, rvcV2 }

enum SvrcEngineStatus { notReady, downloading, ready, converting, error }

enum SvrcPresetCategory {
  arabicVocal('Arabic Vocal'),
  qoriStyle('Qori Style'),
  nasheed('Nasheed'),
  softVocal('Soft Vocal'),
  deepMaleVocal('Deep Male Vocal'),
  userCustomVoice('User Custom Voice');

  final String label;
  const SvrcPresetCategory(this.label);
}

class SvrcReferencePreset {
  final String id;
  String name;
  final SvrcPresetCategory category;
  final String? assetPath;
  final String? localWavPath;
  final double durationSec;
  final bool isBuiltIn;

  SvrcReferencePreset({
    required this.id,
    required this.name,
    required this.category,
    this.assetPath,
    this.localWavPath,
    required this.durationSec,
    this.isBuiltIn = false,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'category': category.name,
        'assetPath': assetPath,
        'localWavPath': localWavPath,
        'durationSec': durationSec,
        'isBuiltIn': isBuiltIn,
      };

  factory SvrcReferencePreset.fromJson(Map<String, dynamic> json) {
    final catName = json['category'] as String? ?? 'userCustomVoice';
    final cat = SvrcPresetCategory.values.firstWhere(
      (c) => c.name == catName,
      orElse: () => SvrcPresetCategory.userCustomVoice,
    );
    return SvrcReferencePreset(
      id: json['id'] as String? ?? 'preset_${DateTime.now().millisecondsSinceEpoch}',
      name: json['name'] as String? ?? 'Preset',
      category: cat,
      assetPath: json['assetPath'] as String?,
      localWavPath: json['localWavPath'] as String?,
      durationSec: (json['durationSec'] as num?)?.toDouble() ?? 10.0,
      isBuiltIn: json['isBuiltIn'] as bool? ?? false,
    );
  }
}

class SvrcConversionSettings {
  final double pitchSemitones;
  final double voiceSimilarity;
  final double conversionStrength;
  final bool f0Condition;
  final double volume;
  final bool vocalEnhancement;

  const SvrcConversionSettings({
    this.pitchSemitones = 0.0,
    this.voiceSimilarity = 0.75,
    this.conversionStrength = 0.80,
    this.f0Condition = true,
    this.volume = 0.92,
    this.vocalEnhancement = true,
  });

  SvrcConversionSettings copyWith({
    double? pitchSemitones,
    double? voiceSimilarity,
    double? conversionStrength,
    bool? f0Condition,
    double? volume,
    bool? vocalEnhancement,
  }) {
    return SvrcConversionSettings(
      pitchSemitones: pitchSemitones ?? this.pitchSemitones,
      voiceSimilarity: voiceSimilarity ?? this.voiceSimilarity,
      conversionStrength: conversionStrength ?? this.conversionStrength,
      f0Condition: f0Condition ?? this.f0Condition,
      volume: volume ?? this.volume,
      vocalEnhancement: vocalEnhancement ?? this.vocalEnhancement,
    );
  }
}

class SvrcConversionResult {
  final bool success;
  final Uint8List? outputWavBytes;
  final double durationSec;
  final String engineUsed;
  final String? errorMessage;

  const SvrcConversionResult({
    required this.success,
    this.outputWavBytes,
    this.durationSec = 0.0,
    required this.engineUsed,
    this.errorMessage,
  });
}

/// Modular on-device AI Singing Voice Conversion engine interface.
abstract class SvrcVoiceEngine {
  SvrcEngineType get type;
  String get displayName;
  String get licenseInfo;
  String get architectureNote;
  List<String> get requiredModelFiles;

  Future<SvrcEngineStatus> checkReadiness(String? modelDir);

  Future<SvrcConversionResult> convert({
    required Float32List source16kHz,
    required Float32List reference16kHz,
    required SvrcConversionSettings settings,
    required String? modelDir,
    void Function(double progress, String stage)? onProgress,
    bool Function()? isCancelled,
  });
}

/// Seed-VC adapter (audited from Render-AI-Team/cog-seed-vc).
///
/// Upstream cog-seed-vc requires PyTorch 2.4 + CUDA 12.1 + Whisper/XLSR + CAMPPlus
/// + DiT Diffusion + BigVGAN/HiFi-GAN (>1.5 GB FP32). Running on-device on Android
/// requires exporting & quantizing those 4 sub-models to ONNX Runtime Mobile.
/// This adapter never fakes AI conversion: if the ONNX models are not present
/// locally, it reports [SvrcEngineStatus.notReady] honestly.
class SeedVcOnnxEngineAdapter implements SvrcVoiceEngine {
  @override
  SvrcEngineType get type => SvrcEngineType.seedVc;

  @override
  String get displayName => 'Seed-VC (On-Device ONNX)';

  @override
  String get licenseInfo => 'Apache-2.0 / MIT (model weights subject to upstream)';

  @override
  String get architectureNote =>
      'Pipeline: Content Encoder + CAMPPlus + DiT Flow Matching + BigVGAN/HiFi-GAN Vocoder. '
      'Upstream cog-seed-vc berjalan di PyTorch/CUDA server dan memerlukan ekspor & kuantisasi 4 graf ONNX (~400-800 MB) untuk inferensi Android.';

  @override
  List<String> get requiredModelFiles => const [
        'seed_vc_content_encoder.int8.onnx',
        'seed_vc_campplus.onnx',
        'seed_vc_dit.int8.onnx',
        'seed_vc_vocoder.int8.onnx',
      ];

  @override
  Future<SvrcEngineStatus> checkReadiness(String? modelDir) async {
    if (kIsWeb || modelDir == null || modelDir.isEmpty) {
      return SvrcEngineStatus.notReady;
    }
    try {
      for (final f in requiredModelFiles) {
        final file = io.File('$modelDir${io.Platform.pathSeparator}$f');
        if (!await file.exists() || await file.length() < 1024) {
          return SvrcEngineStatus.notReady;
        }
      }
      return SvrcEngineStatus.ready;
    } catch (_) {
      return SvrcEngineStatus.notReady;
    }
  }

  @override
  Future<SvrcConversionResult> convert({
    required Float32List source16kHz,
    required Float32List reference16kHz,
    required SvrcConversionSettings settings,
    required String? modelDir,
    void Function(double progress, String stage)? onProgress,
    bool Function()? isCancelled,
  }) async {
    final status = await checkReadiness(modelDir);
    if (status != SvrcEngineStatus.ready) {
      return SvrcConversionResult(
        success: false,
        engineUsed: displayName,
        errorMessage:
            'Engine Seed-VC ONNX belum tersedia di perangkat. '
            'Model Seed-VC dari cog-seed-vc masih berbasis PyTorch/CUDA dan belum diekspor menjadi 4 graf ONNX tervalidasi di penyimpanan lokal.',
      );
    }
    return SvrcConversionResult(
      success: false,
      engineUsed: displayName,
      errorMessage:
          'File ONNX ditemukan, namun runner FFI multi-graf DiT + Vocoder belum diaktifkan pada build ini.',
    );
  }
}

/// Alternative RVC v2 ONNX adapter (lighter HuBERT-Soft + VITS/HiFi-GAN pipeline).
class RvcOnnxEngineAdapter implements SvrcVoiceEngine {
  @override
  SvrcEngineType get type => SvrcEngineType.rvcV2;

  @override
  String get displayName => 'RVC v2 (Alternative ONNX)';

  @override
  String get licenseInfo => 'MIT License';

  @override
  String get architectureNote =>
      'Pipeline alternatif lebih ringan (ContentVec/HuBERT-Soft + RMVPE/YIN F0 + VITS Synthesizer ONNX ~60-120 MB), '
      'tetap membutuhkan model suara target terlatih (.onnx) di perangkat.';

  @override
  List<String> get requiredModelFiles => const [
        'rvc_hubert_soft.int8.onnx',
        'rvc_synthesizer.int8.onnx',
      ];

  @override
  Future<SvrcEngineStatus> checkReadiness(String? modelDir) async {
    if (kIsWeb || modelDir == null || modelDir.isEmpty) {
      return SvrcEngineStatus.notReady;
    }
    try {
      for (final f in requiredModelFiles) {
        final file = io.File('$modelDir${io.Platform.pathSeparator}$f');
        if (!await file.exists() || await file.length() < 1024) {
          return SvrcEngineStatus.notReady;
        }
      }
      return SvrcEngineStatus.ready;
    } catch (_) {
      return SvrcEngineStatus.notReady;
    }
  }

  @override
  Future<SvrcConversionResult> convert({
    required Float32List source16kHz,
    required Float32List reference16kHz,
    required SvrcConversionSettings settings,
    required String? modelDir,
    void Function(double progress, String stage)? onProgress,
    bool Function()? isCancelled,
  }) async {
    final status = await checkReadiness(modelDir);
    if (status != SvrcEngineStatus.ready) {
      return SvrcConversionResult(
        success: false,
        engineUsed: displayName,
        errorMessage:
            'Engine RVC v2 ONNX belum tersedia di perangkat. '
            'Model ONNX lokal belum terpasang di folder svrc_models.',
      );
    }
    return SvrcConversionResult(
      success: false,
      engineUsed: displayName,
      errorMessage:
          'File RVC ONNX ditemukan, namun runner inferensi VITS belum diaktifkan pada build ini.',
    );
  }
}

class SvrcEngineManager extends ChangeNotifier {
  SvrcEngineManager._();
  static final SvrcEngineManager instance = SvrcEngineManager._();

  static const String _prefsPresetsKey = 'svrc_reference_presets_v1';
  static const String _prefsCdnUrlKey = 'svrc_model_cdn_base_url_v1';
  static const String _prefsAutoDownloadKey = 'svrc_auto_download_enabled_v1';

  final List<SvrcVoiceEngine> engines = [
    RvcOnnxEngineAdapter(),
    SeedVcOnnxEngineAdapter(),
  ];

  SvrcEngineType _selectedEngineType = SvrcEngineType.rvcV2;
  SvrcEngineStatus _status = SvrcEngineStatus.notReady;
  String? _modelDir;
  String _modelCdnBaseUrl = '';
  bool _autoDownloadEnabled = true;
  double _downloadProgress = 0.0;
  String _downloadStatusText = '';
  bool _isDownloading = false;
  bool _initialized = false;

  final List<SvrcReferencePreset> _presets = [];

  SvrcEngineType get selectedEngineType => _selectedEngineType;
  SvrcEngineStatus get status => _status;
  String? get modelDir => _modelDir;
  String get modelCdnBaseUrl => _modelCdnBaseUrl;
  bool get autoDownloadEnabled => _autoDownloadEnabled;
  double get downloadProgress => _downloadProgress;
  String get downloadStatusText => _downloadStatusText;
  bool get isDownloading => _isDownloading;
  List<SvrcReferencePreset> get presets => List.unmodifiable(_presets);

  SvrcVoiceEngine get activeEngine => engines.firstWhere(
        (e) => e.type == _selectedEngineType,
        orElse: () => engines.first,
      );

  Future<void> init() async {
    if (_initialized) return;
    _initialized = true;

    if (!kIsWeb) {
      try {
        final docs = await getApplicationDocumentsDirectory();
        final dir = io.Directory('${docs.path}${io.Platform.pathSeparator}svrc_models');
        if (!await dir.exists()) {
          await dir.create(recursive: true);
        }
        _modelDir = dir.path;
      } catch (_) {}
    }

    try {
      final prefs = await SharedPreferences.getInstance();
      _modelCdnBaseUrl = (prefs.getString(_prefsCdnUrlKey) ?? '').trim();
      _autoDownloadEnabled = prefs.getBool(_prefsAutoDownloadKey) ?? true;
    } catch (_) {}

    await _loadPresets();
    await refreshStatus();

    // Auto-download on-device ONNX models after install when CDN URL is configured
    if (!kIsWeb &&
        _autoDownloadEnabled &&
        _modelCdnBaseUrl.isNotEmpty &&
        _status == SvrcEngineStatus.notReady) {
      Future<void>.microtask(() => downloadRequiredModels());
    }
  }

  Future<void> setModelCdnBaseUrl(String rawUrl) async {
    final normalized = rawUrl.trim().replaceAll(RegExp(r'/+$'), '');
    _modelCdnBaseUrl = normalized;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefsCdnUrlKey, normalized);
    } catch (_) {}
    notifyListeners();
  }

  Future<void> setAutoDownloadEnabled(bool enabled) async {
    _autoDownloadEnabled = enabled;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_prefsAutoDownloadKey, enabled);
    } catch (_) {}
    notifyListeners();
  }

  Future<bool> downloadRequiredModels({bool force = false}) async {
    if (kIsWeb) {
      _downloadStatusText = 'Unduhan model ONNX lokal hanya untuk Android/Mobile.';
      notifyListeners();
      return false;
    }
    if (_isDownloading) return false;
    if (_modelCdnBaseUrl.isEmpty) {
      _downloadStatusText =
          'Atur URL CDN model RVC/SVC terlebih dahulu (0 KB di APK Play Store).';
      notifyListeners();
      return false;
    }
    final dirPath = _modelDir;
    if (dirPath == null || dirPath.isEmpty) return false;

    _isDownloading = true;
    _status = SvrcEngineStatus.downloading;
    _downloadProgress = 0.0;
    _downloadStatusText = 'Menyiapkan unduhan model...';
    notifyListeners();

    final files = activeEngine.requiredModelFiles;
    final client = http.Client();
    try {
      for (int idx = 0; idx < files.length; idx++) {
        final name = files[idx];
        final dest = io.File('$dirPath${io.Platform.pathSeparator}$name');
        if (!force && await dest.exists() && await dest.length() >= 1024) {
          _downloadProgress = (idx + 1) / files.length;
          notifyListeners();
          continue;
        }
        final url = Uri.parse('$_modelCdnBaseUrl/$name');
        _downloadStatusText = 'Mengunduh $name (${idx + 1}/${files.length})...';
        notifyListeners();

        final req = http.Request('GET', url);
        final res = await client.send(req);
        if (res.statusCode < 200 || res.statusCode >= 300) {
          _downloadStatusText =
              'Gagal mengunduh $name (HTTP ${res.statusCode}).';
          _status = SvrcEngineStatus.error;
          _isDownloading = false;
          notifyListeners();
          return false;
        }

        final partFile = io.File('${dest.path}.part');
        final sink = partFile.openWrite();
        final totalBytes = res.contentLength ?? 0;
        int received = 0;
        await for (final chunk in res.stream) {
          sink.add(chunk);
          received += chunk.length;
          if (totalBytes > 0) {
            final fileFrac = (received / totalBytes).clamp(0.0, 1.0);
            _downloadProgress = (idx + fileFrac) / files.length;
            notifyListeners();
          }
        }
        await sink.close();
        if (await dest.exists()) await dest.delete();
        await partFile.rename(dest.path);
      }
      _downloadProgress = 1.0;
      _downloadStatusText = 'Model siap digunakan offline!';
      await refreshStatus();
      return _status == SvrcEngineStatus.ready;
    } catch (e) {
      _downloadStatusText = 'Unduhan gagal: $e';
      _status = SvrcEngineStatus.error;
      return false;
    } finally {
      _isDownloading = false;
      client.close();
      notifyListeners();
    }
  }

  Future<void> deleteDownloadedModels() async {
    final dirPath = _modelDir;
    if (dirPath == null || dirPath.isEmpty) return;
    try {
      final dir = io.Directory(dirPath);
      if (await dir.exists()) {
        await for (final entity in dir.list()) {
          if (entity is io.File) {
            await entity.delete();
          }
        }
      }
    } catch (_) {}
    _downloadProgress = 0.0;
    _downloadStatusText = 'Cache model lokal dihapus.';
    await refreshStatus();
  }

  Future<void> refreshStatus() async {
    _status = await activeEngine.checkReadiness(_modelDir);
    notifyListeners();
  }

  Future<void> selectEngine(SvrcEngineType type) async {
    _selectedEngineType = type;
    await refreshStatus();
  }

  Future<void> _loadPresets() async {
    _presets.clear();
    // Safe built-in presets from local Maqam-478 open dataset (no unauthorized artist models)
    _presets.addAll([
      SvrcReferencePreset(
        id: 'preset_default_dukhan',
        name: 'Arabic Vocal — Ad-Dukhan (Default)',
        category: SvrcPresetCategory.arabicVocal,
        assetPath: PitchMaqamAnalyzer.defaultStudioClip.assetPath,
        durationSec: 69.06,
        isBuiltIn: true,
      ),
      SvrcReferencePreset(
        id: 'preset_qori_nahawand',
        name: 'Qori Style — Nahawand #1',
        category: SvrcPresetCategory.qoriStyle,
        assetPath: 'assets/audio/maqam/maqam-478-nahawand-00.mp3',
        durationSec: 34.99,
        isBuiltIn: true,
      ),
      SvrcReferencePreset(
        id: 'preset_nasheed_bayyati',
        name: 'Nasheed — Bayyati #1',
        category: SvrcPresetCategory.nasheed,
        assetPath: 'assets/audio/maqam/maqam-478-bayati-00.mp3',
        durationSec: 30.75,
        isBuiltIn: true,
      ),
      SvrcReferencePreset(
        id: 'preset_soft_hijaz',
        name: 'Soft Vocal — Hijaz #1',
        category: SvrcPresetCategory.softVocal,
        assetPath: 'assets/audio/maqam/maqam-478-hijaz-00.mp3',
        durationSec: 35.33,
        isBuiltIn: true,
      ),
      SvrcReferencePreset(
        id: 'preset_deep_rast',
        name: 'Deep Male Vocal — Rast #1',
        category: SvrcPresetCategory.deepMaleVocal,
        assetPath: 'assets/audio/maqam/maqam-478-rast-00.mp3',
        durationSec: 43.15,
        isBuiltIn: true,
      ),
    ]);

    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_prefsPresetsKey);
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw) as List<dynamic>;
        for (final item in decoded) {
          if (item is Map<String, dynamic>) {
            final p = SvrcReferencePreset.fromJson(item);
            final existingIdx = _presets.indexWhere((x) => x.id == p.id);
            if (existingIdx >= 0) {
              _presets[existingIdx].name = p.name;
            } else {
              _presets.add(p);
            }
          }
        }
      }
    } catch (_) {}
    notifyListeners();
  }

  Future<void> _savePresets() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final list = _presets.map((p) => p.toJson()).toList();
      await prefs.setString(_prefsPresetsKey, jsonEncode(list));
    } catch (_) {}
  }

  Future<void> addCustomPreset(SvrcReferencePreset preset) async {
    _presets.add(preset);
    await _savePresets();
    notifyListeners();
  }

  Future<void> renamePreset(String id, String newName) async {
    final idx = _presets.indexWhere((p) => p.id == id);
    if (idx < 0 || newName.trim().isEmpty) return;
    _presets[idx].name = newName.trim();
    await _savePresets();
    notifyListeners();
  }
}
