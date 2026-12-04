import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Represents an international Quran translation edition.
class TranslationEdition {
  final String id;
  final String languageCode;
  final String languageName;
  final String englishLanguageName;
  final String flag;
  final String authorName;
  final int quranComId;
  final int defaultTafsirId;

  const TranslationEdition({
    required this.id,
    required this.languageCode,
    required this.languageName,
    required this.englishLanguageName,
    required this.flag,
    required this.authorName,
    required this.quranComId,
    this.defaultTafsirId = 169, // Default: Ibn Kathir (Abridged)
  });
}

class TranslationSearchHit {
  final int surah;
  final int ayah;
  final String arabicText;
  final String translationText;
  final String sourceName;

  const TranslationSearchHit({
    required this.surah,
    required this.ayah,
    required this.arabicText,
    required this.translationText,
    this.sourceName = '',
  });
}

/// Service managing 80+ international Quran translations and authentic Tafsirs,
/// with offline caching and instant switching.
class QuranTranslationService {
  QuranTranslationService._() {
    _init();
  }

  static final QuranTranslationService instance = QuranTranslationService._();

  static const String _prefKey = 'quran_translation_edition_v1';

  /// Supported international editions.
  static const List<TranslationEdition> supportedEditions = [
    // Asia Tenggara
    TranslationEdition(
      id: 'id_kemenag',
      languageCode: 'id',
      languageName: 'Bahasa Indonesia',
      englishLanguageName: 'Indonesian',
      flag: '🇮🇩',
      authorName: 'Kemenag RI (Kementerian Agama RI)',
      quranComId: 33,
      defaultTafsirId: 0, // 0 = EQuran ID Kemenag Tahlili & Wajiz
    ),
    TranslationEdition(
      id: 'ms_basmeih',
      languageCode: 'ms',
      languageName: 'Bahasa Melayu',
      englishLanguageName: 'Malay',
      flag: '🇲🇾',
      authorName: 'Abdullah Muhammad Basmeih',
      quranComId: 39,
      defaultTafsirId: 169,
    ),

    // Bahasa Inggris (English)
    TranslationEdition(
      id: 'en_saheeh',
      languageCode: 'en',
      languageName: 'English (Saheeh International)',
      englishLanguageName: 'English (Saheeh)',
      flag: '🇬🇧',
      authorName: 'Saheeh International',
      quranComId: 20,
      defaultTafsirId: 169, // Ibn Kathir
    ),
    TranslationEdition(
      id: 'en_clearquran',
      languageCode: 'en',
      languageName: 'English (The Clear Quran)',
      englishLanguageName: 'English (Clear Quran)',
      flag: '🇬🇧',
      authorName: 'Dr. Mustafa Khattab',
      quranComId: 131,
      defaultTafsirId: 169,
    ),
    TranslationEdition(
      id: 'en_yusufali',
      languageCode: 'en',
      languageName: 'English (Yusuf Ali)',
      englishLanguageName: 'English (Yusuf Ali)',
      flag: '🇬🇧',
      authorName: 'Abdullah Yusuf Ali',
      quranComId: 84,
      defaultTafsirId: 168, // Ma'arif al-Qur'an
    ),

    // Timur Tengah & Arab
    TranslationEdition(
      id: 'ar_muyassar',
      languageCode: 'ar',
      languageName: 'العربية (التفسير الميسر)',
      englishLanguageName: 'Arabic (Tafsir Muyassar)',
      flag: '🇸🇦',
      authorName: 'نخبة من العلماء',
      quranComId: 85,
      defaultTafsirId: 16,
    ),
    TranslationEdition(
      id: 'ar_jalalayn',
      languageCode: 'ar',
      languageName: 'العربية (تفسير الجلالين)',
      englishLanguageName: 'Arabic (Jalalayn)',
      flag: '🇸🇦',
      authorName: 'جلال الدين المحلي والسيوطي',
      quranComId: 85,
      defaultTafsirId: 14, // Ibn Kathir
    ),

    // Asia Selatan
    TranslationEdition(
      id: 'ur_maududi',
      languageCode: 'ur',
      languageName: 'اردو (تفہیم القرآن)',
      englishLanguageName: 'Urdu (Maududi)',
      flag: '🇵🇰',
      authorName: 'Syed Abul A\'la Maududi',
      quranComId: 97,
      defaultTafsirId: 160, // Urdu Ibn Kathir
    ),
    TranslationEdition(
      id: 'ur_jalandhry',
      languageCode: 'ur',
      languageName: 'اردو (جالندھری)',
      englishLanguageName: 'Urdu (Jalandhry)',
      flag: '🇵🇰',
      authorName: 'Fateh Muhammad Jalandhry',
      quranComId: 234,
      defaultTafsirId: 159,
    ),
    TranslationEdition(
      id: 'bn_khan',
      languageCode: 'bn',
      languageName: 'বাংলা (মুহিউদ্দীন খান)',
      englishLanguageName: 'Bengali (Khan)',
      flag: '🇧🇩',
      authorName: 'Muhiuddin Khan',
      quranComId: 161,
      defaultTafsirId: 165,
    ),
    TranslationEdition(
      id: 'hi_nadwi',
      languageCode: 'hi',
      languageName: 'हिन्दी (फ़ारूक़ ख़ान)',
      englishLanguageName: 'Hindi (Nadwi)',
      flag: '🇮🇳',
      authorName: 'Suhel Farooq Khan & Saifur Rahman Nadwi',
      quranComId: 122,
      defaultTafsirId: 169,
    ),

    // Timur Tengah & Eurasia
    TranslationEdition(
      id: 'tr_diyanet',
      languageCode: 'tr',
      languageName: 'Türkçe (Diyanet İşleri)',
      englishLanguageName: 'Turkish (Diyanet)',
      flag: '🇹🇷',
      authorName: 'Diyanet İşleri Başkanlığı',
      quranComId: 77,
      defaultTafsirId: 169,
    ),
    TranslationEdition(
      id: 'fa_ansarian',
      languageCode: 'fa',
      languageName: 'فارسی (انصاریان)',
      englishLanguageName: 'Persian (Ansarian)',
      flag: '🇮🇷',
      authorName: 'Hussein Ansarian',
      quranComId: 135,
      defaultTafsirId: 169,
    ),
    TranslationEdition(
      id: 'ru_kuliev',
      languageCode: 'ru',
      languageName: 'Русский (Кулиев)',
      englishLanguageName: 'Russian (Kuliev)',
      flag: '🇷🇺',
      authorName: 'Эльмир Кулиев',
      quranComId: 45,
      defaultTafsirId: 170, // Russian As-Sa'di
    ),

    // Eropa
    TranslationEdition(
      id: 'fr_hamidullah',
      languageCode: 'fr',
      languageName: 'Français (Hamidullah)',
      englishLanguageName: 'French (Hamidullah)',
      flag: '🇫🇷',
      authorName: 'Muhammad Hamidullah',
      quranComId: 31,
      defaultTafsirId: 169,
    ),
    TranslationEdition(
      id: 'es_garcia',
      languageCode: 'es',
      languageName: 'Español (García)',
      englishLanguageName: 'Spanish (Garcia)',
      flag: '🇪🇸',
      authorName: 'Muhammad Isa García',
      quranComId: 83,
      defaultTafsirId: 169,
    ),
    TranslationEdition(
      id: 'de_bubenheim',
      languageCode: 'de',
      languageName: 'Deutsch (Bubenheim)',
      englishLanguageName: 'German (Bubenheim)',
      flag: '🇩🇪',
      authorName: 'Frank Bubenheim & Nadeem Elyas',
      quranComId: 27,
      defaultTafsirId: 169,
    ),
    TranslationEdition(
      id: 'it_piccardo',
      languageCode: 'it',
      languageName: 'Italiano (Piccardo)',
      englishLanguageName: 'Italian (Piccardo)',
      flag: '🇮🇹',
      authorName: 'Hamza Roberto Piccardo',
      quranComId: 38,
      defaultTafsirId: 169,
    ),
    TranslationEdition(
      id: 'nl_siregar',
      languageCode: 'nl',
      languageName: 'Nederlands (Siregar)',
      englishLanguageName: 'Dutch (Siregar)',
      flag: '🇳🇱',
      authorName: 'Sofian S. Siregar',
      quranComId: 41,
      defaultTafsirId: 169,
    ),
    TranslationEdition(
      id: 'sv_bernstrom',
      languageCode: 'sv',
      languageName: 'Svenska (Bernström)',
      englishLanguageName: 'Swedish (Bernstrom)',
      flag: '🇸🇪',
      authorName: 'Knut Bernström',
      quranComId: 74,
      defaultTafsirId: 169,
    ),
    TranslationEdition(
      id: 'pt_nasr',
      languageCode: 'pt',
      languageName: 'Português (Nasr)',
      englishLanguageName: 'Portuguese (Nasr)',
      flag: '🇵🇹',
      authorName: 'Helmi Nasr',
      quranComId: 234,
      defaultTafsirId: 169,
    ),

    // Asia Timur & Lainnya
    TranslationEdition(
      id: 'zh_makin',
      languageCode: 'zh',
      languageName: '中文 (马坚 马金)',
      englishLanguageName: 'Chinese (Makin)',
      flag: '🇨🇳',
      authorName: 'Muhammad Makin (马坚)',
      quranComId: 56,
      defaultTafsirId: 169,
    ),
    TranslationEdition(
      id: 'ja_mita',
      languageCode: 'ja',
      languageName: '日本語 (三田)',
      englishLanguageName: 'Japanese (Mita)',
      flag: '🇯🇵',
      authorName: 'Ryoichi Mita (三田鐐一)',
      quranComId: 218,
      defaultTafsirId: 169,
    ),
    TranslationEdition(
      id: 'ko_kif',
      languageCode: 'ko',
      languageName: '한국어 (KIF)',
      englishLanguageName: 'Korean (KIF)',
      flag: '🇰🇷',
      authorName: 'Korean Islamic Federation',
      quranComId: 220,
      defaultTafsirId: 169,
    ),
    TranslationEdition(
      id: 'th_thai',
      languageCode: 'th',
      languageName: 'ไทย (สมาคม)',
      englishLanguageName: 'Thai (Complex)',
      flag: '🇹🇭',
      authorName: 'King Fahd Quran Printing Complex',
      quranComId: 228,
      defaultTafsirId: 169,
    ),
    TranslationEdition(
      id: 'sw_barwani',
      languageCode: 'sw',
      languageName: 'Kiswahili (Al-Barwani)',
      englishLanguageName: 'Swahili (Barwani)',
      flag: '🇰🇪',
      authorName: 'Ali Muhsin Al-Barwani',
      quranComId: 89,
      defaultTafsirId: 169,
    ),
  ];

  late final ValueNotifier<TranslationEdition> currentEditionNotifier =
      ValueNotifier<TranslationEdition>(supportedEditions.first);

  TranslationEdition get currentEdition => currentEditionNotifier.value;

  // In-memory caches: key = "$editionId:$surah" -> Map<ayahNumber, text>
  final Map<String, Map<int, String>> _translationSurahCache = {};

  // In-memory tafsir cache: key = "$tafsirId:$surah" -> Map<ayahNumber, text>
  final Map<String, Map<int, String>> _tafsirSurahCache = {};

  Directory? _cacheDir;

  Future<void> _init() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final savedId = prefs.getString(_prefKey);
      if (savedId != null) {
        final match = supportedEditions.firstWhere(
          (e) => e.id == savedId,
          orElse: () => supportedEditions.first,
        );
        currentEditionNotifier.value = match;
      }
    } catch (_) {}
  }

  /// Sets the user's active international translation edition.
  Future<void> setEdition(TranslationEdition edition) async {
    currentEditionNotifier.value = edition;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefKey, edition.id);
    } catch (_) {}
  }

  Future<Directory> _getCacheDirectory() async {
    if (_cacheDir != null) return _cacheDir!;
    final base = await getApplicationDocumentsDirectory();
    final dir = Directory('${base.path}/quran_translations_v1');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    _cacheDir = dir;
    return dir;
  }

  /// Strips HTML tags, footnotes and non-text artifacts from raw API responses.
  String cleanText(String raw) {
    if (raw.isEmpty) return '';
    return raw
        .replaceAll(RegExp(r'<[^>]*>'), '')
        .replaceAll(RegExp(r'&quot;'), '"')
        .replaceAll(RegExp(r'&apos;'), "'")
        .replaceAll(RegExp(r'&amp;'), '&')
        .replaceAll(RegExp(r'&lt;'), '<')
        .replaceAll(RegExp(r'&gt;'), '>')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  /// Fetches translation for a specific [surah] and [ayah] in the current (or specified) edition.
  /// Downloads the entire surah in the background so all subsequent ayahs load instantly offline!
  Future<String?> getTranslation(
    int surah,
    int ayah, {
    TranslationEdition? edition,
  }) async {
    final ed = edition ?? currentEdition;
    final cacheKey = '${ed.id}:$surah';

    // 1. Check in-memory cache
    if (_translationSurahCache.containsKey(cacheKey)) {
      final map = _translationSurahCache[cacheKey]!;
      if (map.containsKey(ayah)) {
        return map[ayah];
      }
    }

    // 2. Check disk cache (native/desktop only)
    if (!kIsWeb) {
      try {
        final dir = await _getCacheDirectory();
        final file = File('${dir.path}/trans_${ed.id}_$surah.json');
        if (await file.exists()) {
          final content = await file.readAsString();
          final Map<String, dynamic> raw = jsonDecode(content);
          final Map<int, String> map = {};
          for (final entry in raw.entries) {
            final aNum = int.tryParse(entry.key);
            if (aNum != null) {
              map[aNum] = entry.value.toString();
            }
          }
          _translationSurahCache[cacheKey] = map;
          if (map.containsKey(ayah)) {
            return map[ayah];
          }
        }
      } catch (e) {
        debugPrint('[QuranTranslationService] Disk read error: $e');
      }
    }

    // 3. Network fetch (Full Surah for instant subsequent offline access)
    try {
      final Map<int, String> fetched = await _fetchSurahTranslationOnline(surah, ed);
      if (fetched.isNotEmpty) {
        _translationSurahCache[cacheKey] = fetched;

        // Save to disk asynchronously
        _saveSurahToDisk('trans_${ed.id}_$surah.json', fetched);

        return fetched[ayah];
      }
    } catch (e) {
      debugPrint('[QuranTranslationService] Network fetch error: $e');
    }

    // Fallback: Indonesian Basmalah / General notice if completely offline
    if (surah == 1 && ayah == 1) {
      if (ed.languageCode == 'id') {
        return 'Dengan nama Allah Yang Maha Pengasih lagi Maha Penyayang.';
      }
      return 'In the name of Allah, the Entirely Merciful, the Especially Merciful.';
    }

    return null;
  }

  Future<Map<int, String>> _fetchSurahTranslationOnline(
    int surah,
    TranslationEdition ed,
  ) async {
    final Map<int, String> result = {};

    // For Indonesian Kemenag, equran.id provides official pristine Indonesian text
    if (ed.id == 'id_kemenag') {
      final uri = Uri.parse('https://equran.id/api/v2/surat/$surah');
      final res = await http.get(uri).timeout(const Duration(seconds: 6));
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body);
        final ayat = data['data']?['ayat'] as List?;
        if (ayat != null) {
          for (final a in ayat) {
            final int? aNum = a['nomorAyat'] as int? ?? a['ayat'] as int?;
            final String? txt = a['teksIndonesia'] as String?;
            if (aNum != null && txt != null) {
              result[aNum] = cleanText(txt);
            }
          }
          if (result.isNotEmpty) return result;
        }
      }
    }

    // For all other international languages, use Quran.com API v4
    final quranComUri = Uri.parse(
      'https://api.quran.com/api/v4/verses/by_chapter/$surah?translations=${ed.quranComId}&per_page=300',
    );
    final res = await http.get(quranComUri).timeout(const Duration(seconds: 7));
    if (res.statusCode == 200) {
      final data = jsonDecode(res.body);
      final verses = data['verses'] as List?;
      if (verses != null) {
        for (final v in verses) {
          final int? verseNum = v['verse_number'] as int?;
          final translations = v['translations'] as List?;
          if (verseNum != null && translations != null && translations.isNotEmpty) {
            final firstTrans = translations.first;
            final rawText = firstTrans['text']?.toString() ?? '';
            result[verseNum] = cleanText(rawText);
          }
        }
      }
    }

    return result;
  }

  /// Fetches authentic Tafsir for a specific [surah] and [ayah].
  /// Indonesian uses Kemenag Tahlili & Wajiz; International uses Ibn Kathir / Muyassar / Sa'di.
  Future<String?> getTafsir(
    int surah,
    int ayah, {
    int? customTafsirId,
  }) async {
    final ed = currentEdition;
    final int tafsirId = customTafsirId ?? ed.defaultTafsirId;
    final cacheKey = '$tafsirId:$surah';

    // 1. Check in-memory cache
    if (_tafsirSurahCache.containsKey(cacheKey)) {
      final map = _tafsirSurahCache[cacheKey]!;
      if (map.containsKey(ayah)) {
        return map[ayah];
      }
    }

    // 2. Check disk cache (native/desktop only)
    if (!kIsWeb) {
      try {
        final dir = await _getCacheDirectory();
        final file = File('${dir.path}/tafsir_${tafsirId}_$surah.json');
        if (await file.exists()) {
          final content = await file.readAsString();
          final Map<String, dynamic> raw = jsonDecode(content);
          final Map<int, String> map = {};
          for (final entry in raw.entries) {
            final aNum = int.tryParse(entry.key);
            if (aNum != null) {
              map[aNum] = entry.value.toString();
            }
          }
          _tafsirSurahCache[cacheKey] = map;
          if (map.containsKey(ayah)) {
            return map[ayah];
          }
        }
      } catch (_) {}
    }

    // 3. Network fetch
    try {
      // Indonesian Kemenag Tafsir
      if (tafsirId == 0 || ed.id == 'id_kemenag') {
        final uri = Uri.parse('https://equran.id/api/v2/tafsir/$surah');
        final res = await http.get(uri).timeout(const Duration(seconds: 8));
        if (res.statusCode == 200) {
          final data = jsonDecode(res.body);
          final tafsirList = data['data']?['tafsir'] as List?;
          if (tafsirList != null) {
            final Map<int, String> map = {};
            for (final t in tafsirList) {
              final int? aNum = t['ayat'] as int?;
              final String? txt = t['teks'] as String?;
              if (aNum != null && txt != null) {
                map[aNum] = cleanText(txt);
              }
            }
            if (map.isNotEmpty) {
              _tafsirSurahCache[cacheKey] = map;
              _saveSurahToDisk('tafsir_${tafsirId}_$surah.json', map);
              return map[ayah];
            }
          }
        }
      }

      // International Tafsir via Quran.com API v4
      final uri = Uri.parse(
        'https://api.quran.com/api/v4/tafsirs/$tafsirId/by_ayah/$surah:$ayah',
      );
      final res = await http.get(uri).timeout(const Duration(seconds: 7));
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body);
        final rawText = data['tafsir']?['text']?.toString() ?? '';
        final cleaned = cleanText(rawText);
        if (cleaned.isNotEmpty) {
          _tafsirSurahCache.putIfAbsent(cacheKey, () => {})[ayah] = cleaned;
          return cleaned;
        }
      }
    } catch (e) {
      debugPrint('[QuranTranslationService] Tafsir fetch error: $e');
    }

    return null;
  }

  /// Searches translations using cached offline Surahs + live Quran.com v4 API.
  Future<List<TranslationSearchHit>> searchTranslations(
    String query, {
    int size = 30,
  }) async {
    final trimmed = query.trim();
    if (trimmed.length < 2) return const [];

    final ed = currentEdition;
    final List<TranslationSearchHit> hits = [];
    final Set<String> seenKeys = {};

    // 1. Live online search via Quran.com API v4
    try {
      final uri = Uri.https(
        'api.quran.com',
        '/api/v4/search',
        {
          'q': trimmed,
          'language': ed.languageCode,
          'size': '$size',
        },
      );
      final res = await http.get(uri).timeout(const Duration(seconds: 8));
      if (res.statusCode == 200) {
        final decoded = jsonDecode(res.body);
        final results = decoded['search']?['results'] as List?;
        if (results != null) {
          for (final item in results) {
            final key = (item['verse_key'] ?? '').toString();
            final parts = key.split(':');
            if (parts.length != 2) continue;
            final s = int.tryParse(parts[0]);
            final a = int.tryParse(parts[1]);
            if (s == null || a == null) continue;
            final translations = item['translations'] as List?;
            final rawTrans = (translations != null && translations.isNotEmpty)
                ? (translations.first['text'] ?? '').toString()
                : '';
            final source = (translations != null && translations.isNotEmpty)
                ? (translations.first['name'] ?? ed.authorName).toString()
                : ed.authorName;
            final cleanedTrans = cleanText(rawTrans);
            if (cleanedTrans.isEmpty) continue;
            seenKeys.add('$s:$a');
            hits.add(
              TranslationSearchHit(
                surah: s,
                ayah: a,
                arabicText: (item['text'] ?? '').toString(),
                translationText: cleanedTrans,
                sourceName: source,
              ),
            );
          }
        }
      }
    } catch (e) {
      debugPrint('[QuranTranslationService] Search API error: $e');
    }

    // 2. Fallback / supplement: scan already cached Surahs in active edition
    final lowerQ = trimmed.toLowerCase();
    final prefix = '${ed.id}:';
    for (final entry in _translationSurahCache.entries) {
      if (!entry.key.startsWith(prefix)) continue;
      final s = int.tryParse(entry.key.substring(prefix.length));
      if (s == null) continue;
      for (final vEntry in entry.value.entries) {
        final k = '$s:${vEntry.key}';
        if (seenKeys.contains(k)) continue;
        if (vEntry.value.toLowerCase().contains(lowerQ)) {
          seenKeys.add(k);
          hits.add(
            TranslationSearchHit(
              surah: s,
              ayah: vEntry.key,
              arabicText: '',
              translationText: vEntry.value,
              sourceName: ed.authorName,
            ),
          );
          if (hits.length >= size) break;
        }
      }
      if (hits.length >= size) break;
    }

    return hits;
  }

  void _saveSurahToDisk(String filename, Map<int, String> data) async {
    if (kIsWeb) return;
    try {
      final dir = await _getCacheDirectory();
      final file = File('${dir.path}/$filename');
      final enc = jsonEncode(data.map((k, v) => MapEntry(k.toString(), v)));
      await file.writeAsString(enc);
    } catch (_) {}
  }
}
