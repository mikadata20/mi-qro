import 'dart:convert';
import 'dart:io' as io;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'pitch_maqam_analyzer.dart';

/// One entry in the optional 478-clip Maqam-478 catalog (`assets/audio/maqam/maqam_478_catalog.json`).
class MaqamCatalogItem {
  final String id;
  final TilawahMaqam maqam;
  final String fileName;
  final int indexNum;

  const MaqamCatalogItem({
    required this.id,
    required this.maqam,
    required this.fileName,
    required this.indexNum,
  });
}

/// Manages the optional 478-clip Maqam-478 Extra Pack using the user's own CDN/storage URL,
/// keeping the Play Store AAB lightweight (32 clips offline bundled; 446 extra clips on-demand).
class MaqamExtraPackService {
  MaqamExtraPackService._();
  static final MaqamExtraPackService instance = MaqamExtraPackService._();

  static const String _prefCdnBaseUrlKey = 'maqam_478_cdn_base_url_v1';

  final ValueNotifier<String> cdnBaseUrlNotifier = ValueNotifier<String>('');
  final ValueNotifier<List<MaqamCatalogItem>> catalogNotifier =
      ValueNotifier<List<MaqamCatalogItem>>([]);
  final ValueNotifier<Set<String>> downloadedFilesNotifier =
      ValueNotifier<Set<String>>({});
  final ValueNotifier<bool> isDownloadingNotifier = ValueNotifier<bool>(false);
  final ValueNotifier<double> downloadProgressNotifier =
      ValueNotifier<double>(0.0);

  bool _initialized = false;
  bool _cancelBatchRequested = false;

  String get cdnBaseUrl => cdnBaseUrlNotifier.value;
  bool get hasCdnUrl => cdnBaseUrlNotifier.value.isNotEmpty;

  static TilawahMaqam? _parseMaqamHandle(String raw) => switch (raw) {
        'bayati' => TilawahMaqam.bayyati,
        'hijaz' => TilawahMaqam.hijaz,
        'nahawand' => TilawahMaqam.nahawand,
        'rast' => TilawahMaqam.rast,
        'saba' => TilawahMaqam.saba,
        'sikah' => TilawahMaqam.sika,
        'ajam' => TilawahMaqam.ajam,
        'kurd' => TilawahMaqam.kurd,
        _ => null,
      };

  Future<void> init() async {
    if (_initialized && catalogNotifier.value.isNotEmpty) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final savedUrl = prefs.getString(_prefCdnBaseUrlKey) ?? '';
      cdnBaseUrlNotifier.value = _normalizeUrl(savedUrl);
    } catch (_) {}

    await _loadCatalogAsset();
    await _scanLocalCache();
    _initialized = true;
  }

  Future<void> _loadCatalogAsset() async {
    try {
      final raw = await rootBundle
          .loadString('assets/audio/maqam/maqam_478_catalog.json');
      final decoded = jsonDecode(raw);
      if (decoded is! Map || decoded['items'] is! List) return;
      final out = <MaqamCatalogItem>[];
      for (final row in decoded['items'] as List) {
        if (row is! Map) continue;
        final id = row['id']?.toString() ?? '';
        final handle = row['maqam']?.toString() ?? '';
        final file = row['file']?.toString() ?? '';
        final maqam = _parseMaqamHandle(handle);
        if (id.isEmpty || file.isEmpty || maqam == null) continue;
        final numPart =
            int.tryParse(file.replaceAll(RegExp(r'[^0-9]'), '').split('').reversed.take(2).toList().reversed.join()) ??
                out.length;
        out.add(
          MaqamCatalogItem(
            id: id,
            maqam: maqam,
            fileName: file,
            indexNum: numPart,
          ),
        );
      }
      catalogNotifier.value = out;
    } catch (_) {}
  }

  Future<io.Directory?> _extraDir() async {
    if (kIsWeb) return null;
    try {
      final docs = await getApplicationDocumentsDirectory();
      final dir = io.Directory('${docs.path}/maqam_478_extra');
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }
      return dir;
    } catch (_) {
      return null;
    }
  }

  Future<void> _scanLocalCache() async {
    if (kIsWeb) return;
    final dir = await _extraDir();
    if (dir == null) return;
    try {
      final files = <String>{};
      await for (final ent in dir.list()) {
        if (ent is io.File && ent.path.endsWith('.mp3')) {
          final name = ent.uri.pathSegments.isNotEmpty
              ? ent.uri.pathSegments.last
              : ent.path.split(RegExp(r'[/\\]')).last;
          if (await ent.length() > 4000) {
            files.add(name);
          }
        }
      }
      downloadedFilesNotifier.value = files;
    } catch (_) {}
  }

  static String _normalizeUrl(String raw) {
    var trimmed = raw.trim();
    while (trimmed.endsWith('/')) {
      trimmed = trimmed.substring(0, trimmed.length - 1);
    }
    return trimmed;
  }

  Future<void> setCdnBaseUrl(String rawUrl) async {
    final normalized = _normalizeUrl(rawUrl);
    cdnBaseUrlNotifier.value = normalized;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (normalized.isEmpty) {
        await prefs.remove(_prefCdnBaseUrlKey);
      } else {
        await prefs.setString(_prefCdnBaseUrlKey, normalized);
      }
    } catch (_) {}
  }

  List<MaqamCatalogItem> itemsForMaqam(TilawahMaqam maqam) => catalogNotifier
      .value
      .where((item) => item.maqam == maqam)
      .toList(growable: false);

  bool isClipDownloaded(MaqamCatalogItem item) =>
      downloadedFilesNotifier.value.contains(item.fileName);

  String? streamUrlFor(MaqamCatalogItem item) {
    final base = cdnBaseUrlNotifier.value;
    if (base.isEmpty) return null;
    return '$base/${item.fileName}';
  }

  Future<String?> localFilePathFor(MaqamCatalogItem item) async {
    if (kIsWeb) return null;
    final dir = await _extraDir();
    if (dir == null) return null;
    final file = io.File('${dir.path}/${item.fileName}');
    if (await file.exists() && await file.length() > 4000) {
      return file.path;
    }
    return null;
  }

  Future<bool> downloadClip(MaqamCatalogItem item) async {
    if (kIsWeb) return false;
    final url = streamUrlFor(item);
    if (url == null) return false;
    final dir = await _extraDir();
    if (dir == null) return false;
    try {
      final resp =
          await http.get(Uri.parse(url)).timeout(const Duration(seconds: 25));
      if (resp.statusCode != 200 || resp.bodyBytes.length <= 4000) {
        return false;
      }
      final file = io.File('${dir.path}/${item.fileName}');
      await file.writeAsBytes(resp.bodyBytes, flush: true);
      downloadedFilesNotifier.value = {
        ...downloadedFilesNotifier.value,
        item.fileName,
      };
      return true;
    } catch (_) {
      return false;
    }
  }

  void cancelBatchDownload() {
    _cancelBatchRequested = true;
  }

  Future<int> downloadMaqamPack(TilawahMaqam maqam) async {
    if (kIsWeb || !hasCdnUrl || isDownloadingNotifier.value) return 0;
    final items = itemsForMaqam(maqam);
    if (items.isEmpty) return 0;

    _cancelBatchRequested = false;
    isDownloadingNotifier.value = true;
    downloadProgressNotifier.value = 0.0;
    int success = 0;

    try {
      for (int i = 0; i < items.length; i++) {
        if (_cancelBatchRequested) break;
        final item = items[i];
        if (!isClipDownloaded(item)) {
          final ok = await downloadClip(item);
          if (ok) success++;
        } else {
          success++;
        }
        downloadProgressNotifier.value = (i + 1) / items.length;
      }
    } finally {
      isDownloadingNotifier.value = false;
      downloadProgressNotifier.value = 0.0;
    }
    return success;
  }

  Future<void> deleteMaqamPack(TilawahMaqam maqam) async {
    if (kIsWeb) return;
    final dir = await _extraDir();
    if (dir == null) return;
    final items = itemsForMaqam(maqam);
    final updated = Set<String>.from(downloadedFilesNotifier.value);
    for (final item in items) {
      final file = io.File('${dir.path}/${item.fileName}');
      try {
        if (await file.exists()) {
          await file.delete();
        }
        updated.remove(item.fileName);
      } catch (_) {}
    }
    downloadedFilesNotifier.value = updated;
  }
}
