import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Category tag for user-programmed custom dhikr entries.
enum CustomDzikirCategory {
  quran,
  sholawat,
  wirid,
  custom;

  String label(bool isId) {
    switch (this) {
      case CustomDzikirCategory.quran:
        return isId ? 'Ayat Qur\'an' : 'Quran Verse';
      case CustomDzikirCategory.sholawat:
        return isId ? 'Sholawat' : 'Salawat';
      case CustomDzikirCategory.wirid:
        return isId ? 'Wirid / Doa' : 'Wirid / Dua';
      case CustomDzikirCategory.custom:
        return 'Custom';
    }
  }

  static CustomDzikirCategory fromKey(String? raw) {
    for (final v in CustomDzikirCategory.values) {
      if (v.name == raw) return v;
    }
    return CustomDzikirCategory.custom;
  }
}

/// A single user-programmed dhikr entry (from Quran verse, Sholawat, Wirid, or
/// completely free-form custom text & count).
class CustomDzikirItem {
  final String id;
  final String arabic;
  final String latin;
  final String meaning;
  final int target;
  final CustomDzikirCategory category;
  final int? quranSurah;
  final int? quranStartAyah;
  final int? quranEndAyah;

  const CustomDzikirItem({
    required this.id,
    required this.arabic,
    required this.latin,
    required this.meaning,
    required this.target,
    this.category = CustomDzikirCategory.custom,
    this.quranSurah,
    this.quranStartAyah,
    this.quranEndAyah,
  });

  bool get hasQuranRef => quranSurah != null && quranStartAyah != null;

  String get displayArabic => arabic.trim().isNotEmpty ? arabic.trim() : latin;

  CustomDzikirItem copyWith({
    String? id,
    String? arabic,
    String? latin,
    String? meaning,
    int? target,
    CustomDzikirCategory? category,
    int? quranSurah,
    int? quranStartAyah,
    int? quranEndAyah,
    bool clearQuranRef = false,
  }) {
    return CustomDzikirItem(
      id: id ?? this.id,
      arabic: arabic ?? this.arabic,
      latin: latin ?? this.latin,
      meaning: meaning ?? this.meaning,
      target: target ?? this.target,
      category: category ?? this.category,
      quranSurah: clearQuranRef ? null : (quranSurah ?? this.quranSurah),
      quranStartAyah:
          clearQuranRef ? null : (quranStartAyah ?? this.quranStartAyah),
      quranEndAyah: clearQuranRef ? null : (quranEndAyah ?? this.quranEndAyah),
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'arabic': arabic,
        'latin': latin,
        'meaning': meaning,
        'target': target,
        'category': category.name,
        if (quranSurah != null) 'quranSurah': quranSurah,
        if (quranStartAyah != null) 'quranStartAyah': quranStartAyah,
        if (quranEndAyah != null) 'quranEndAyah': quranEndAyah,
      };

  factory CustomDzikirItem.fromJson(Map<String, dynamic> map) {
    final int parsedTarget = (map['target'] is int)
        ? map['target'] as int
        : (int.tryParse('${map['target']}') ?? 33);
    return CustomDzikirItem(
      id: (map['id'] ?? '').toString().trim().isNotEmpty
          ? map['id'].toString()
          : 'custom_${DateTime.now().microsecondsSinceEpoch}',
      arabic: (map['arabic'] ?? '').toString(),
      latin: (map['latin'] ?? '').toString(),
      meaning: (map['meaning'] ?? '').toString(),
      target: parsedTarget.clamp(1, 10000),
      category: CustomDzikirCategory.fromKey(map['category']?.toString()),
      quranSurah: map['quranSurah'] is int
          ? map['quranSurah'] as int
          : int.tryParse('${map['quranSurah'] ?? ''}'),
      quranStartAyah: map['quranStartAyah'] is int
          ? map['quranStartAyah'] as int
          : int.tryParse('${map['quranStartAyah'] ?? ''}'),
      quranEndAyah: map['quranEndAyah'] is int
          ? map['quranEndAyah'] as int
          : int.tryParse('${map['quranEndAyah'] ?? ''}'),
    );
  }
}

/// Quick shortcut entry for popular Quranic dhikr verses.
class QuranDzikirShortcut {
  final String labelId;
  final String labelEn;
  final int surah;
  final int startAyah;
  final int endAyah;
  final int suggestedTarget;

  const QuranDzikirShortcut({
    required this.labelId,
    required this.labelEn,
    required this.surah,
    required this.startAyah,
    required this.endAyah,
    required this.suggestedTarget,
  });
}

/// Persisted store & template library for user-programmed Custom Dzikir items.
class CustomDzikirService {
  CustomDzikirService._();
  static final CustomDzikirService instance = CustomDzikirService._();

  static const String _prefKey = 'mipray_custom_dzikir_program_v1';

  final ValueNotifier<List<CustomDzikirItem>> itemsNotifier =
      ValueNotifier<List<CustomDzikirItem>>(const []);

  bool _loaded = false;

  List<CustomDzikirItem> get items => itemsNotifier.value;

  /// Curated 1-tap Quranic verse shortcuts for dhikr / wirid.
  static const List<QuranDzikirShortcut> popularQuranShortcuts = [
    QuranDzikirShortcut(
      labelId: 'Ayat Kursi (2:255)',
      labelEn: 'Ayat al-Kursi (2:255)',
      surah: 2,
      startAyah: 255,
      endAyah: 255,
      suggestedTarget: 7,
    ),
    QuranDzikirShortcut(
      labelId: 'Doa Nabi Yunus (21:87)',
      labelEn: 'Dua of Yunus (21:87)',
      surah: 21,
      startAyah: 87,
      endAyah: 87,
      suggestedTarget: 40,
    ),
    QuranDzikirShortcut(
      labelId: 'Doa Sapu Jagat (2:201)',
      labelEn: 'Rabbana Atina (2:201)',
      surah: 2,
      startAyah: 201,
      endAyah: 201,
      suggestedTarget: 33,
    ),
    QuranDzikirShortcut(
      labelId: 'Al-Ikhlas (112:1–4)',
      labelEn: 'Al-Ikhlas (112:1–4)',
      surah: 112,
      startAyah: 1,
      endAyah: 4,
      suggestedTarget: 3,
    ),
    QuranDzikirShortcut(
      labelId: 'Akhir Al-Baqarah (2:285–286)',
      labelEn: 'End of Al-Baqarah (2:285–286)',
      surah: 2,
      startAyah: 285,
      endAyah: 286,
      suggestedTarget: 1,
    ),
    QuranDzikirShortcut(
      labelId: 'Al-Fatihah (1:1–7)',
      labelEn: 'Al-Fatihah (1:1–7)',
      surah: 1,
      startAyah: 1,
      endAyah: 7,
      suggestedTarget: 7,
    ),
  ];

  /// Curated ready-to-use Sholawat & Sunnah Wirid templates.
  static const List<CustomDzikirItem> sholawatAndWiridTemplates = [
    CustomDzikirItem(
      id: 'tpl_sholawat_jibril',
      arabic: 'صَلَّى اللَّهُ عَلَى مُحَمَّدٍ',
      latin: 'Sholawat Jibril',
      meaning: 'Semoga rahmat Allah tercurah atas Nabi Muhammad ﷺ',
      target: 100,
      category: CustomDzikirCategory.sholawat,
    ),
    CustomDzikirItem(
      id: 'tpl_sholawat_nabi',
      arabic: 'اللَّهُمَّ صَلِّ عَلَى مُحَمَّدٍ وَعَلَى آلِ مُحَمَّدٍ',
      latin: 'Sholawat Nabi',
      meaning: 'Ya Allah, limpahkan sholawat atas Nabi Muhammad dan keluarganya',
      target: 100,
      category: CustomDzikirCategory.sholawat,
    ),
    CustomDzikirItem(
      id: 'tpl_sholawat_nariyah',
      arabic:
          'اللَّهُمَّ صَلِّ صَلَاةً كَامِلَةً وَسَلِّمْ سَلَامًا تَامًّا عَلَى سَيِّدِنَا مُحَمَّدٍ الَّذِي تَنْحَلُّ بِهِ الْعُقَدُ وَتَنْفَرِجُ بِهِ الْكُرَبُ',
      latin: 'Sholawat Nariyah',
      meaning:
          'Ya Allah, limpahkan sholawat sempurna atas Nabi Muhammad yang dengannya terurai segala kesulitan',
      target: 11,
      category: CustomDzikirCategory.sholawat,
    ),
    CustomDzikirItem(
      id: 'tpl_sholawat_thibbil',
      arabic:
          'اللَّهُمَّ صَلِّ عَلَى سَيِّدِنَا مُحَمَّدٍ طِبِّ الْقُلُوبِ وَدَوَائِهَا وَعَافِيَةِ الْأَبْدَانِ وَشِفَائِهَا وَنُورِ الْأَبْصَارِ وَضِيَائِهَا',
      latin: 'Sholawat Thibbil Qulub',
      meaning:
          'Sholawat penyembuh hati, kesehatan jasmani, dan cahaya penglihatan',
      target: 11,
      category: CustomDzikirCategory.sholawat,
    ),
    CustomDzikirItem(
      id: 'tpl_subhanallah_wabihamdihi',
      arabic: 'سُبْحَانَ اللَّهِ وَبِحَمْدِهِ، سُبْحَانَ اللَّهِ الْعَظِيمِ',
      latin: 'Subhanallahi wa Bihamdihi',
      meaning: 'Maha Suci Allah dengan segala puji-Nya, Maha Suci Allah Yang Maha Agung',
      target: 100,
      category: CustomDzikirCategory.wirid,
    ),
    CustomDzikirItem(
      id: 'tpl_hauqalah',
      arabic: 'لَا حَوْلَ وَلَا قُوَّةَ إِلَّا بِاللَّهِ الْعَلِيِّ الْعَظِيمِ',
      latin: 'Hauqalah',
      meaning:
          'Tiada daya dan kekuatan kecuali dengan pertolongan Allah Yang Maha Tinggi lagi Maha Agung',
      target: 33,
      category: CustomDzikirCategory.wirid,
    ),
    CustomDzikirItem(
      id: 'tpl_hasbunallah',
      arabic: 'حَسْبُنَا اللَّهُ وَنِعْمَ الْوَكِيلُ',
      latin: 'Hasbunallah wa Ni\'mal Wakil',
      meaning: 'Cukuplah Allah menjadi penolong kami dan sebaik-baik pelindung',
      target: 100,
      category: CustomDzikirCategory.wirid,
    ),
    CustomDzikirItem(
      id: 'tpl_doa_yunus',
      arabic: 'لَا إِلَهَ إِلَّا أَنْتَ سُبْحَانَكَ إِنِّي كُنْتُ مِنَ الظَّالِمِينَ',
      latin: 'Doa Nabi Yunus',
      meaning:
          'Tiada Tuhan selain Engkau, Maha Suci Engkau, sungguh aku termasuk orang yang zalim',
      target: 40,
      category: CustomDzikirCategory.wirid,
    ),
    CustomDzikirItem(
      id: 'tpl_ya_hayyu',
      arabic: 'يَا حَيُّ يَا قَيُّومُ بِرَحْمَتِكَ أَسْتَغِيثُ',
      latin: 'Ya Hayyu Ya Qayyum',
      meaning:
          'Wahai Yang Maha Hidup lagi Maha Berdiri Sendiri, dengan rahmat-Mu aku memohon pertolongan',
      target: 33,
      category: CustomDzikirCategory.wirid,
    ),
    CustomDzikirItem(
      id: 'tpl_sayyidul_istighfar',
      arabic:
          'اللَّهُمَّ أَنْتَ رَبِّي لَا إِلَهَ إِلَّا أَنْتَ خَلَقْتَنِي وَأَنَا عَبْدُكَ وَأَنَا عَلَى عَهْدِكَ وَوَعْدِكَ مَا اسْتَطَعْتُ',
      latin: 'Sayyidul Istighfar',
      meaning: 'Penghulu istighfar — memohon ampunan dan perlindungan Allah',
      target: 3,
      category: CustomDzikirCategory.wirid,
    ),
  ];

  Future<void> ensureLoaded() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_prefKey);
      if (raw == null || raw.trim().isEmpty) return;
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        final parsed = decoded
            .whereType<Map>()
            .map((m) => CustomDzikirItem.fromJson(
                  Map<String, dynamic>.from(m),
                ))
            .where((item) => item.latin.trim().isNotEmpty || item.arabic.trim().isNotEmpty)
            .toList();
        itemsNotifier.value = List<CustomDzikirItem>.unmodifiable(parsed);
      }
    } catch (e) {
      debugPrint('[CustomDzikirService] load error: $e');
    }
  }

  Future<void> _persist() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final encoded =
          jsonEncode(itemsNotifier.value.map((e) => e.toJson()).toList());
      await prefs.setString(_prefKey, encoded);
    } catch (e) {
      debugPrint('[CustomDzikirService] persist error: $e');
    }
  }

  Future<CustomDzikirItem> addItem(CustomDzikirItem item) async {
    final normalized = item.copyWith(
      id: item.id.trim().isEmpty
          ? 'custom_${DateTime.now().microsecondsSinceEpoch}'
          : item.id,
      target: item.target.clamp(1, 10000),
    );
    final next = <CustomDzikirItem>[...itemsNotifier.value, normalized];
    itemsNotifier.value = List<CustomDzikirItem>.unmodifiable(next);
    await _persist();
    return normalized;
  }

  Future<void> updateItem(CustomDzikirItem updated) async {
    final normalized = updated.copyWith(target: updated.target.clamp(1, 10000));
    final next = itemsNotifier.value
        .map((e) => e.id == normalized.id ? normalized : e)
        .toList();
    itemsNotifier.value = List<CustomDzikirItem>.unmodifiable(next);
    await _persist();
  }

  Future<void> deleteItem(String id) async {
    final next = itemsNotifier.value.where((e) => e.id != id).toList();
    itemsNotifier.value = List<CustomDzikirItem>.unmodifiable(next);
    await _persist();
  }

  @visibleForTesting
  void resetForTest() {
    _loaded = false;
    itemsNotifier.value = const [];
  }
}
