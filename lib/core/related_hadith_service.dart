import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

/// A verified Hadith card rendered directly from the MIT-licensed `gadingnst/hadith-api`
/// dataset (NEVER AI-generated text or invented numbers!).
class RelatedHadithCard {
  final String book; // e.g. 'bukhari', 'muslim'
  final String bookName; // e.g. 'HR. Bukhari', 'HR. Muslim'
  final int number;
  final String grade; // e.g. 'Shahih' or 'Kitab Sunan (cek derajat)'
  final String arab;
  final String translationId;
  final bool isOfflineCurated;

  const RelatedHadithCard({
    required this.book,
    required this.bookName,
    required this.number,
    required this.grade,
    required this.arab,
    required this.translationId,
    this.isOfflineCurated = true,
  });

  String get displayRef => '$bookName No. $number';

  bool get isSahihain => book == 'bukhari' || book == 'muslim';

  Map<String, dynamic> toJson() => {
        'book': book,
        'bookName': bookName,
        'number': number,
        'grade': grade,
        'arab': arab,
        'translationId': translationId,
        'isOfflineCurated': isOfflineCurated,
      };

  factory RelatedHadithCard.fromJson(Map<String, dynamic> j) =>
      RelatedHadithCard(
        book: j['book']?.toString() ?? 'bukhari',
        bookName: j['bookName']?.toString() ?? 'HR. Bukhari',
        number: (j['number'] as num?)?.toInt() ?? 1,
        grade: j['grade']?.toString() ?? 'Shahih',
        arab: j['arab']?.toString() ?? '',
        translationId: j['translationId']?.toString() ?? '',
        isOfflineCurated: j['isOfflineCurated'] != false,
      );
}

class _CuratedHadithEntry {
  final String id;
  final RelatedHadithCard card;
  final Set<String> topics;
  final Set<int> surahs;
  final Set<String> ayahs;
  final String searchLower;

  const _CuratedHadithEntry({
    required this.id,
    required this.card,
    required this.topics,
    required this.surahs,
    required this.ayahs,
    required this.searchLower,
  });
}

/// Hybrid Offline-First + Online Hadith Service powered by `gadingnst/hadith-api` (MIT).
///
/// Layer 1 (Offline, 0ms, 100% Shahih):
///   Loads `assets/data/related_hadiths_sahih.json` (verbatim Shahih Bukhari & Shahih Muslim
///   narrations linked to key Surahs, Ayahs, and all 22 Quran thematic topics).
/// Layer 2 (Online + Local Cache):
///   Queries `https://mi-qro.vercel.app/api/hadith-search` for exact number lookups
///   (e.g. "HR. Bukhari 1") or broader Shahih Bukhari/Muslim keyword searches, caching
///   results in `SharedPreferences` so they remain readable offline.
class RelatedHadithService {
  RelatedHadithService._();

  static final RelatedHadithService instance = RelatedHadithService._();

  static const String _assetPath = 'assets/data/related_hadiths_sahih.json';
  static const String _cachePrefKey = 'related_hadith_online_cache_v1';
  static const String _apiBase = 'https://mi-qro.vercel.app/api/hadith-search';

  List<_CuratedHadithEntry>? _curated;
  final Map<String, List<RelatedHadithCard>> _onlineCache = {};
  bool _cacheLoaded = false;

  static const Map<String, String> _bookAliases = {
    'bukhari': 'bukhari',
    'bukhori': 'bukhari',
    'buchari': 'bukhari',
    'muslim': 'muslim',
    'tirmidzi': 'tirmidzi',
    'tirmizi': 'tirmidzi',
    'turmudzi': 'tirmidzi',
    'nasai': 'nasai',
    "nasa'i": 'nasai',
    'abu daud': 'abu-daud',
    'abudaud': 'abu-daud',
    'abu dawud': 'abu-daud',
    'ibnu majah': 'ibnu-majah',
    'ibnumajah': 'ibnu-majah',
    'ibn majah': 'ibnu-majah',
    'ahmad': 'ahmad',
    'darimi': 'darimi',
    'malik': 'malik',
  };

  Future<void> ensureLoaded() async {
    if (_curated == null) {
      try {
        final raw = await rootBundle.loadString(_assetPath);
        _curated = parseCuratedJson(raw);
      } catch (e) {
        debugPrint('[RelatedHadithService] Asset load warning: $e');
        _curated = const [];
      }
    }
    if (!_cacheLoaded) {
      _cacheLoaded = true;
      try {
        final prefs = await SharedPreferences.getInstance();
        final raw = prefs.getString(_cachePrefKey);
        if (raw != null && raw.isNotEmpty) {
          final decoded = jsonDecode(raw) as Map?;
          if (decoded != null) {
            for (final entry in decoded.entries) {
              if (entry.value is List) {
                _onlineCache[entry.key.toString()] = (entry.value as List)
                    .whereType<Map>()
                    .map((m) => RelatedHadithCard.fromJson(
                        Map<String, dynamic>.from(m)))
                    .toList();
              }
            }
          }
        }
      } catch (_) {}
    }
  }

  /// Exposed for unit tests so curated JSON parsing can be verified cleanly.
  static List<_CuratedHadithEntry> parseCuratedJson(String rawJson) {
    final decoded = jsonDecode(rawJson) as List?;
    if (decoded == null) return const [];
    final out = <_CuratedHadithEntry>[];
    for (final item in decoded) {
      if (item is! Map) continue;
      final map = Map<String, dynamic>.from(item);
      final card = RelatedHadithCard.fromJson(map);
      out.add(
        _CuratedHadithEntry(
          id: map['id']?.toString() ?? '${card.book}_${card.number}',
          card: card,
          topics: (map['topics'] as List?)?.map((e) => e.toString()).toSet() ??
              const {},
          surahs: (map['surahs'] as List?)
                  ?.map((e) => (e as num).toInt())
                  .toSet() ??
              const {},
          ayahs: (map['ayahs'] as List?)?.map((e) => e.toString()).toSet() ??
              const {},
          searchLower:
              '${card.bookName} ${card.number} ${card.translationId}'.toLowerCase(),
        ),
      );
    }
    return out;
  }

  /// Detects if the user is explicitly asking for a Hadith (e.g. "hadits tentang sabar", "HR Bukhari 1").
  static bool isExplicitHadithQuery(String raw) {
    final lower = raw.toLowerCase();
    return RegExp(
      r'\b(hadits|hadis|hadith|hr\.?|bukhari|bukhori|muslim|tirmidzi|abu daud|ibnu majah|nasai|sabda nabi|sabda rasul|riwayat)\b',
    ).hasMatch(lower);
  }

  /// Parses an explicit Hadith book + number reference (e.g. "HR. Bukhari 1", "hadits muslim no 1343").
  static (String book, int number)? parseExplicitHadithRef(String raw) {
    final lower = raw
        .toLowerCase()
        .replaceAll(RegExp(r'[.,:;()]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    for (final entry in _bookAliases.entries) {
      final re = RegExp(
        '\\b${RegExp.escape(entry.key)}\\s*(?:no|nomor|num|#)?\\s*(\\d{1,5})\\b',
      );
      final m = re.firstMatch(lower);
      if (m != null) {
        final num = int.tryParse(m.group(1)!);
        if (num != null && num > 0) {
          return (entry.value, num);
        }
      }
    }
    return null;
  }

  /// Finds verified Related Hadiths (Shahih Bukhari & Muslim first) for the given query,
  /// Quran verses, and thematic topic IDs. Works 100% offline first, with seamless online fallback.
  Future<List<RelatedHadithCard>> findRelatedHadiths({
    required String query,
    List<(int surah, int ayah)> verses = const [],
    List<String> topicIds = const [],
    bool allowOnlineSearch = true,
    int limit = 2,
  }) async {
    await ensureLoaded();
    final curated = _curated ?? const [];

    // 1. Explicit Hadith book & number lookup (e.g. "HR. Bukhari 1")
    final explicit = parseExplicitHadithRef(query);
    if (explicit != null) {
      final (book, number) = explicit;
      for (final e in curated) {
        if (e.card.book == book && e.card.number == number) {
          return [e.card];
        }
      }
      final cacheKey = 'ref:$book:$number';
      if (_onlineCache.containsKey(cacheKey)) {
        return _onlineCache[cacheKey]!;
      }
      if (allowOnlineSearch) {
        final fetched = await _fetchOnline(
          Uri.parse('$_apiBase?book=$book&number=$number'),
        );
        if (fetched.isNotEmpty) {
          _saveToCache(cacheKey, fetched);
          return fetched;
        }
      }
      return const [];
    }

    // 2. Score curated offline Shahih Bukhari & Shahih Muslim hadiths
    final verseKeys = verses.map((v) => '${v.$1}:${v.$2}').toSet();
    final surahSet = verses.map((v) => v.$1).toSet();
    final topicSet = topicIds.toSet();
    final qTokens = query
        .toLowerCase()
        .replaceAll(RegExp(r"[^\p{L}\p{N}\s']", unicode: true), ' ')
        .split(RegExp(r'\s+'))
        .where((w) => w.length >= 4)
        .toSet();

    final scored = <(_CuratedHadithEntry entry, double score)>[];
    for (final e in curated) {
      double score = 0.0;
      // Highest priority: exact Ayah match (e.g. Ayat Kursi 2:255, Doa Sapu Jagat 2:201)
      for (final ak in verseKeys) {
        if (e.ayahs.contains(ak)) score += 10.0;
      }
      // Strong match: matched Quran Thematic Topic ID
      for (final t in topicSet) {
        if (e.topics.contains(t)) score += 6.0;
      }
      // Strong match: Surah-specific virtues (Al-Fatihah, Al-Kahfi, Al-Ikhlas)
      for (final s in surahSet) {
        if (e.surahs.contains(s)) {
          // Give extra weight to dedicated single-surah virtue hadiths
          score += e.surahs.length == 1 ? 7.5 : 2.5;
        }
      }
      // Keyword overlap inside authentic Indonesian translation
      int kwHits = 0;
      for (final tok in qTokens) {
        if (e.searchLower.contains(tok)) {
          kwHits++;
          score += 1.4;
        }
      }
      if (score >= 4.0 || (kwHits >= 2 && score >= 2.8)) {
        scored.add((e, score));
      }
    }

    scored.sort((a, b) => b.$2.compareTo(a.$2));
    if (scored.isNotEmpty) {
      return scored.take(limit).map((s) => s.$1.card).toList();
    }

    // 3. Online search in full Shahih Bukhari & Shahih Muslim (via Vercel endpoint)
    if (allowOnlineSearch &&
        (isExplicitHadithQuery(query) || topicSet.isEmpty)) {
      final cleanQ = query
          .toLowerCase()
          .replaceAll(
            RegExp(
              r'\b(hadits|hadis|hadith|tentang|mengenai|cari|carikan|apa|yang|membahas|tolong|jelaskan|nabi|rasulullah|dalam|islam)\b',
            ),
            ' ',
          )
          .replaceAll(RegExp(r'[?!.,"]'), ' ')
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();
      if (cleanQ.length >= 3) {
        final cacheKey = 'q:$cleanQ';
        if (_onlineCache.containsKey(cacheKey)) {
          return _onlineCache[cacheKey]!.take(limit).toList();
        }
        final fetched = await _fetchOnline(
          Uri.parse(
            '$_apiBase?q=${Uri.encodeQueryComponent(cleanQ)}&limit=$limit',
          ),
        );
        if (fetched.isNotEmpty) {
          _saveToCache(cacheKey, fetched);
          return fetched;
        }
      }
    }

    return const [];
  }

  Future<List<RelatedHadithCard>> _fetchOnline(Uri uri) async {
    try {
      final resp = await http.get(uri).timeout(const Duration(seconds: 7));
      if (resp.statusCode != 200) return const [];
      final data = jsonDecode(resp.body) as Map<String, dynamic>?;
      final items = data?['items'] as List?;
      if (items == null || items.isEmpty) return const [];
      return items
          .whereType<Map>()
          .map((m) => RelatedHadithCard.fromJson({
                ...Map<String, dynamic>.from(m),
                'isOfflineCurated': false,
              }))
          .toList();
    } catch (_) {
      return const [];
    }
  }

  void _saveToCache(String key, List<RelatedHadithCard> items) {
    _onlineCache[key] = items;
    while (_onlineCache.length > 40) {
      _onlineCache.remove(_onlineCache.keys.first);
    }
    unawaited(() async {
      try {
        final prefs = await SharedPreferences.getInstance();
        final map = <String, dynamic>{};
        for (final e in _onlineCache.entries) {
          map[e.key] = e.value.map((c) => c.toJson()).toList();
        }
        await prefs.setString(_cachePrefKey, jsonEncode(map));
      } catch (_) {}
    }());
  }
}
