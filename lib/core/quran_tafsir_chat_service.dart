import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'app_state.dart';
import 'highlighting_controller.dart';
import 'islamic_companion_catalog.dart';
import 'mushaf_study_lens_service.dart';
import 'quran_translation_service.dart';
import 'related_hadith_service.dart';
import 'tv_cast_service.dart';
import 'voice_surah_command_service.dart';

/// Depth level for Tafsir explanations.
enum TafsirDepthMode {
  wajiz, // Ringkas & mudah dipahami
  mendalam, // Tafsir Kemenag Tahlili + Ibnu Katsir + Muyassar
  tadabbur, // Pelajaran hidup, refleksi & tajwid
}

/// Specialist persona modes for Muslim Pro / AiDeen+ Companion experience.
enum AiChatPersonaMode {
  tafsir,
  doaDzikir,
  asbabKisah,
  fiqihIbadah,
  kultum;

  String get apiValue => switch (this) {
        AiChatPersonaMode.tafsir => 'tafsir',
        AiChatPersonaMode.doaDzikir => 'doa_dzikir',
        AiChatPersonaMode.asbabKisah => 'asbab_kisah',
        AiChatPersonaMode.fiqihIbadah => 'fiqih_ibadah',
        AiChatPersonaMode.kultum => 'kultum',
      };

  String label({required bool isId}) => switch (this) {
        AiChatPersonaMode.tafsir => isId ? 'Tafsir' : 'Tafsir',
        AiChatPersonaMode.doaDzikir => isId ? 'Doa & Hati' : 'Dua & Mood',
        AiChatPersonaMode.asbabKisah => isId ? 'Asbab & Kisah' : 'Context & Stories',
        AiChatPersonaMode.fiqihIbadah => isId ? 'Fiqih 4 Mazhab' : 'Fiqh 4 Madhhabs',
        AiChatPersonaMode.kultum => isId ? 'Kultum 5m' : '5m Talk',
      };
}

/// Indicates how an assistant answer was produced (transparent to user).
enum TafsirAnswerOrigin {
  offlineVerified, // 100% Offline/Local verified Tafsir & Mushaf (0% hallucination)
  onlineStrictRag, // Cloud LLM strictly grounded on Kemenag RI + Ibn Kathir
  cachedOffline, // Previously grounded RAG answer replayed offline from local cache
}

/// A verified Quran verse card rendered STRICTLY from local Mushaf + official translation/tafsir.
/// AI is NEVER allowed to generate Arabic Quran text!
class TafsirVerseCard {
  final int surah;
  final int ayah;
  final String surahNameEn;
  final String surahNameAr;
  final String arabicText;
  final String translation;
  final String? tafsirKemenag;
  final String? tafsirIbnKathir;
  final String? tafsirSecondary;
  final String? tafsirSecondaryLabel;
  final String? asbabunNuzul;
  final String? latinTransliteration;
  final List<MushafTajwidRuleInfo> tajwidRules;

  const TafsirVerseCard({
    required this.surah,
    required this.ayah,
    required this.surahNameEn,
    required this.surahNameAr,
    required this.arabicText,
    required this.translation,
    this.tafsirKemenag,
    this.tafsirIbnKathir,
    this.tafsirSecondary,
    this.tafsirSecondaryLabel,
    this.asbabunNuzul,
    this.latinTransliteration,
    this.tajwidRules = const [],
  });

  String get referenceKey => '$surah:$ayah';

  String get displayRef => 'QS. $surahNameEn ($surah) : $ayah';

  Map<String, dynamic> toJson() => {
        'surah': surah,
        'ayah': ayah,
        'surahNameEn': surahNameEn,
        'surahNameAr': surahNameAr,
        'arabicText': arabicText,
        'translation': translation,
        'tafsirKemenag': tafsirKemenag,
        'tafsirIbnKathir': tafsirIbnKathir,
        'tafsirSecondary': tafsirSecondary,
        'tafsirSecondaryLabel': tafsirSecondaryLabel,
        'asbabunNuzul': asbabunNuzul,
        'latinTransliteration': latinTransliteration,
      };

  factory TafsirVerseCard.fromJson(Map<String, dynamic> j) => TafsirVerseCard(
        surah: (j['surah'] as num?)?.toInt() ?? 1,
        ayah: (j['ayah'] as num?)?.toInt() ?? 1,
        surahNameEn: j['surahNameEn']?.toString() ?? '',
        surahNameAr: j['surahNameAr']?.toString() ?? '',
        arabicText: j['arabicText']?.toString() ?? '',
        translation: j['translation']?.toString() ?? '',
        tafsirKemenag: j['tafsirKemenag']?.toString(),
        tafsirIbnKathir: j['tafsirIbnKathir']?.toString(),
        tafsirSecondary: j['tafsirSecondary']?.toString(),
        tafsirSecondaryLabel: j['tafsirSecondaryLabel']?.toString(),
        asbabunNuzul: j['asbabunNuzul']?.toString(),
        latinTransliteration: j['latinTransliteration']?.toString(),
      );
}

/// Single chat message in the Quran & Tafsir assistant conversation.
class TafsirChatMessage {
  final String id;
  final bool isUser;
  final String text;
  final List<TafsirVerseCard> verses;
  final List<RelatedHadithCard> hadiths;
  final List<AuthenticDuaCard> duas;
  final ZakatCalcCard? zakatCalc;
  final List<String> sources;
  final List<String> followUpSuggestions;
  final AiChatPersonaMode persona;
  final TafsirAnswerOrigin origin;
  final bool hasFatwaGuardrail;
  final bool showTajwidDetails;
  final bool isBookmarked;
  final DateTime timestamp;

  const TafsirChatMessage({
    required this.id,
    required this.isUser,
    required this.text,
    this.verses = const [],
    this.hadiths = const [],
    this.duas = const [],
    this.zakatCalc,
    this.sources = const [],
    this.followUpSuggestions = const [],
    this.persona = AiChatPersonaMode.tafsir,
    this.origin = TafsirAnswerOrigin.offlineVerified,
    this.hasFatwaGuardrail = false,
    this.showTajwidDetails = false,
    this.isBookmarked = false,
    required this.timestamp,
  });

  TafsirChatMessage copyWith({
    bool? isBookmarked,
    List<String>? followUpSuggestions,
  }) {
    return TafsirChatMessage(
      id: id,
      isUser: isUser,
      text: text,
      verses: verses,
      hadiths: hadiths,
      duas: duas,
      zakatCalc: zakatCalc,
      sources: sources,
      followUpSuggestions: followUpSuggestions ?? this.followUpSuggestions,
      persona: persona,
      origin: origin,
      hasFatwaGuardrail: hasFatwaGuardrail,
      showTajwidDetails: showTajwidDetails,
      isBookmarked: isBookmarked ?? this.isBookmarked,
      timestamp: timestamp,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'isUser': isUser,
        'text': text,
        'verses': verses.map((v) => v.toJson()).toList(),
        'hadiths': hadiths.map((h) => h.toJson()).toList(),
        'duas': duas.map((d) => d.toJson()).toList(),
        if (zakatCalc != null) 'zakatCalc': zakatCalc!.toJson(),
        'sources': sources,
        'followUpSuggestions': followUpSuggestions,
        'persona': persona.name,
        'origin': origin.name,
        'hasFatwaGuardrail': hasFatwaGuardrail,
        'showTajwidDetails': showTajwidDetails,
        'isBookmarked': isBookmarked,
        'timestamp': timestamp.millisecondsSinceEpoch,
      };

  factory TafsirChatMessage.fromJson(Map<String, dynamic> j) =>
      TafsirChatMessage(
        id: j['id']?.toString() ?? '${DateTime.now().millisecondsSinceEpoch}',
        isUser: j['isUser'] == true,
        text: j['text']?.toString() ?? '',
        verses: (j['verses'] as List?)
                ?.whereType<Map>()
                .map((m) =>
                    TafsirVerseCard.fromJson(Map<String, dynamic>.from(m)))
                .toList() ??
            const [],
        hadiths: (j['hadiths'] as List?)
                ?.whereType<Map>()
                .map((m) =>
                    RelatedHadithCard.fromJson(Map<String, dynamic>.from(m)))
                .toList() ??
            const [],
        duas: (j['duas'] as List?)
                ?.whereType<Map>()
                .map((m) =>
                    AuthenticDuaCard.fromJson(Map<String, dynamic>.from(m)))
                .toList() ??
            const [],
        zakatCalc: j['zakatCalc'] is Map
            ? ZakatCalcCard.fromJson(
                Map<String, dynamic>.from(j['zakatCalc'] as Map),
              )
            : null,
        sources: (j['sources'] as List?)?.map((e) => e.toString()).toList() ??
            const [],
        followUpSuggestions: (j['followUpSuggestions'] as List?)
                ?.map((e) => e.toString())
                .toList() ??
            const [],
        persona: AiChatPersonaMode.values.firstWhere(
          (p) => p.name == j['persona'],
          orElse: () => AiChatPersonaMode.tafsir,
        ),
        origin: TafsirAnswerOrigin.values.firstWhere(
          (o) => o.name == j['origin'],
          orElse: () => TafsirAnswerOrigin.offlineVerified,
        ),
        hasFatwaGuardrail: j['hasFatwaGuardrail'] == true,
        showTajwidDetails: j['showTajwidDetails'] == true,
        isBookmarked: j['isBookmarked'] == true,
        timestamp: DateTime.fromMillisecondsSinceEpoch(
          (j['timestamp'] as num?)?.toInt() ??
              DateTime.now().millisecondsSinceEpoch,
        ),
      );
}

/// Multi-session chat thread persisted locally.
class TafsirChatSession {
  final String id;
  final String title;
  final AiChatPersonaMode persona;
  final DateTime createdAt;
  final DateTime updatedAt;
  final List<TafsirChatMessage> messages;

  const TafsirChatSession({
    required this.id,
    required this.title,
    required this.persona,
    required this.createdAt,
    required this.updatedAt,
    required this.messages,
  });

  TafsirChatSession copyWith({
    String? title,
    AiChatPersonaMode? persona,
    DateTime? updatedAt,
    List<TafsirChatMessage>? messages,
  }) {
    return TafsirChatSession(
      id: id,
      title: title ?? this.title,
      persona: persona ?? this.persona,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      messages: messages ?? this.messages,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'persona': persona.name,
        'createdAt': createdAt.millisecondsSinceEpoch,
        'updatedAt': updatedAt.millisecondsSinceEpoch,
        'messages': messages.map((m) => m.toJson()).toList(),
      };

  factory TafsirChatSession.fromJson(Map<String, dynamic> j) =>
      TafsirChatSession(
        id: j['id']?.toString() ?? 's_${DateTime.now().millisecondsSinceEpoch}',
        title: j['title']?.toString() ?? 'Kajian Baru',
        persona: AiChatPersonaMode.values.firstWhere(
          (p) => p.name == j['persona'],
          orElse: () => AiChatPersonaMode.tafsir,
        ),
        createdAt: DateTime.fromMillisecondsSinceEpoch(
          (j['createdAt'] as num?)?.toInt() ??
              DateTime.now().millisecondsSinceEpoch,
        ),
        updatedAt: DateTime.fromMillisecondsSinceEpoch(
          (j['updatedAt'] as num?)?.toInt() ??
              DateTime.now().millisecondsSinceEpoch,
        ),
        messages: (j['messages'] as List?)
                ?.whereType<Map>()
                .map((m) =>
                    TafsirChatMessage.fromJson(Map<String, dynamic>.from(m)))
                .toList() ??
            const [],
      );
}

/// Authentic offline Quran Thematic entry (verified references + concise Indonesian/English guide).
class QuranThematicTopic {
  final String id;
  final String titleId;
  final String titleEn;
  final List<String> keywords;
  final List<(int surah, int ayah)> verses;
  final String summaryId;
  final String summaryEn;

  const QuranThematicTopic({
    required this.id,
    required this.titleId,
    required this.titleEn,
    required this.keywords,
    required this.verses,
    required this.summaryId,
    required this.summaryEn,
  });
}

/// Curated 100% Offline Authentic Quran Thematic Catalog (0% hallucination).
/// Every Surah:Ayah reference is verified against canonical Madani Mushaf numbering.
class QuranThematicCatalog {
  QuranThematicCatalog._();

  static const List<QuranThematicTopic> topics = [
    QuranThematicTopic(
      id: 'sabar_ujian',
      titleId: 'Sabar & Menghadapi Ujian Hidup',
      titleEn: 'Patience & Facing Life Trials',
      keywords: [
        'sabar', 'shabar', 'ujian', 'cobaan', 'musibah', 'kesulitan', 'berat',
        'masalah', 'putus asa', 'lelah', 'capek', 'patience', 'trial', 'hardship',
      ],
      verses: [(2, 153), (2, 286), (94, 5), (94, 6)],
      summaryId:
          'Al-Qur\'an menegaskan bahwa Allah senantiasa bersama orang-orang yang sabar, tidak membebani hamba di luar kesanggupannya, dan menyertai setiap kesulitan dengan kemudahan. Jadikan sabar dan sholat sebagai penolong utama.',
      summaryEn:
          'The Quran assures us that Allah is with the patient, never burdens a soul beyond its capacity, and pairs every hardship with ease.',
    ),
    QuranThematicTopic(
      id: 'gelisah_tenang',
      titleId: 'Hati Gelisah, Sedih & Ketenangan Jiwa',
      titleEn: 'Anxiety, Sadness & Peace of Heart',
      keywords: [
        'gelisah', 'sedih', 'galau', 'cemas', 'takut', 'stres', 'stress',
        'depresi', 'tenang', 'ketenangan', 'hati', 'overthinking', 'khawatir',
        'anxious', 'sad', 'peace', 'heart', 'worry', 'grief',
      ],
      verses: [(13, 28), (9, 40), (93, 3), (94, 5)],
      summaryId:
          'Ketenangan hati hakiki diraih dengan mengingat Allah (dzikrullah). Allah tidak pernah meninggalkan hamba-Nya sebagaimana firman-Nya dalam Surah Ad-Duha dan jaminan kebersamaan-Nya: "Janganlah engkau bersedih, sesungguhnya Allah bersama kita."',
      summaryEn:
          'True tranquility of the heart is found in the remembrance of Allah. Do not grieve, for Allah is always with the believers.',
    ),
    QuranThematicTopic(
      id: 'rezeki_tawakal',
      titleId: 'Rezeki, Ikhtiar & Tawakal',
      titleEn: 'Sustenance, Effort & Reliance on Allah',
      keywords: [
        'rezeki', 'rizki', 'rizqi', 'uang', 'nafkah', 'kerja', 'usaha',
        'dagang', 'ekonomi', 'miskin', 'kaya', 'tawakal', 'seribu dinar',
        'hutang', 'utang', 'sustenance', 'rizq', 'provision', 'trust',
      ],
      verses: [(65, 2), (65, 3), (11, 6), (14, 7)],
      summaryId:
          'Ketakwaan dan tawakal menjadi kunci jalan keluar dan datangnya rezeki dari arah yang tidak disangka-sangka (QS. At-Talaq: 2-3). Allah menjamin rezeki setiap makhluk yang bergerak di muka bumi disertai ikhtiar dan rasa syukur.',
      summaryEn:
          'Taqwa and reliance upon Allah open doors of provision from unexpected sources, accompanied by sincere effort and gratitude.',
    ),
    QuranThematicTopic(
      id: 'orang_tua',
      titleId: 'Berbakti kepada Orang Tua (Birrul Walidain)',
      titleEn: 'Honoring & Caring for Parents',
      keywords: [
        'orang tua', 'ortu', 'ibu', 'ayah', 'bapak', 'mama', 'papa', 'birrul',
        'walidain', 'berbakti', 'durhaka', 'parents', 'mother', 'father',
      ],
      verses: [(17, 23), (17, 24), (31, 14), (46, 15)],
      summaryId:
          'Allah menggandengkan perintah berbuat baik kepada kedua orang tua tepat setelah perintah mentauhidkan-Nya. Kita diperintahkan berkata lembut, tidak mengucapkan "ah", merendahkan diri penuh kasih sayang, dan mendoakan keduanya.',
      summaryEn:
          'Allah pairs kindness to parents immediately after worshipping Him alone—commanding gentle speech, humility, compassion, and prayer for them.',
    ),
    QuranThematicTopic(
      id: 'taubat_ampunan',
      titleId: 'Taubat, Dosa & Luasnya Ampunan Allah',
      titleEn: 'Repentance & Allah\'s Vast Forgiveness',
      keywords: [
        'taubat', 'tobat', 'dosa', 'maksiat', 'ampun', 'ampunan', 'istighfar',
        'menyesal', 'salah', 'khilaf', 'repentance', 'forgiveness', 'sin',
      ],
      verses: [(39, 53), (66, 8), (4, 110), (25, 70)],
      summaryId:
          'Allah melarang hamba-Nya berputus asa dari rahmat-Nya sebesar apa pun dosa yang pernah diperbuat. Bertaubatlah dengan taubat nasuha (penyesalan tulus, berhenti dari dosa, dan bertekad memperbaiki diri), karena Allah Maha Pengampun lagi Maha Penyayang.',
      summaryEn:
          'Never despair of Allah\'s mercy. Sincere repentance (tawbah nasuha) brings Allah\'s complete forgiveness and renewal.',
    ),
    QuranThematicTopic(
      id: 'sholat',
      titleId: 'Keutamaan Sholat & Kekhusyukan',
      titleEn: 'Prayer (Salah) & Devotion',
      keywords: [
        'sholat', 'shalat', 'salat', 'solat', 'khusyuk', 'khusyu', 'sujud',
        'tahajud', 'subuh', 'prayer', 'salah', 'worship',
      ],
      verses: [(29, 45), (23, 1), (23, 2), (2, 45)],
      summaryId:
          'Sholat adalah tiang agama yang mencegah perbuatan keji dan mungkar. Orang-orang beriman yang beruntung adalah mereka yang menjaga kekhusyukan dalam sholatnya serta menjadikannya penolong dalam hidup.',
      summaryEn:
          'Regular, mindful prayer restrains from immorality and wrongdoing and brings true success to believers.',
    ),
    QuranThematicTopic(
      id: 'sedekah_zakat',
      titleId: 'Sedekah, Infak & Zakat',
      titleEn: 'Charity (Sadaqah) & Zakat',
      keywords: [
        'sedekah', 'shadaqah', 'shodaqoh', 'zakat', 'infak', 'infaq', 'berbagi',
        'dermawan', 'yatim', 'fakir', 'miskin', 'charity', 'giving',
      ],
      verses: [(2, 261), (2, 274), (9, 103), (63, 10)],
      summaryId:
          'Perumpamaan orang yang menginfakkan hartanya di jalan Allah bagaikan sebutir biji yang menumbuhkan tujuh tangkai, pada tiap tangkai ada seratus biji (700 kali lipat). Zakat dan sedekah membersihkan harta dan menenteramkan jiwa.',
      summaryEn:
          'Spending in Allah\'s path multiplies reward like a grain yielding seven hundred ears, purifying wealth and soothing the heart.',
    ),
    QuranThematicTopic(
      id: 'puasa_ramadhan',
      titleId: 'Puasa, Ramadhan & Lailatul Qadar',
      titleEn: 'Fasting, Ramadan & Laylatul Qadr',
      keywords: [
        'puasa', 'shaum', 'ramadhan', 'ramadan', 'lailatul qadar', 'takwa',
        'taqwa', 'sahur', 'berbuka', 'fasting',
      ],
      verses: [(2, 183), (2, 185), (2, 186), (97, 1)],
      summaryId:
          'Puasa Ramadhan diwajibkan agar orang-orang beriman mencapai derajat takwa. Di bulan ini Al-Qur\'an diturunkan dan terdapat malam Lailatul Qadar yang lebih baik dari seribu bulan, serta janji Allah mengabulkan doa hamba-Nya.',
      summaryEn:
          'Fasting in Ramadan cultivates God-consciousness (taqwa), honors the revelation of the Quran, and invites answered prayers.',
    ),
    QuranThematicTopic(
      id: 'doa_pilihan',
      titleId: 'Doa-Doa Pilihan dalam Al-Qur\'an',
      titleEn: 'Selected Quranic Supplications (Duas)',
      keywords: [
        'doa', "do'a", 'sapu jagat', 'memohon', 'dikabulkan', 'ijabah',
        'mustajab', 'nabi yunus', 'rabbana', 'dua', 'supplication', 'pray',
      ],
      verses: [(2, 201), (2, 186), (21, 87), (25, 74)],
      summaryId:
          'Allah sangat dekat dan mengabulkan doa hamba yang memohon dengan tulus (QS. Al-Baqarah: 186). Di antara doa terbaik Al-Qur\'an adalah Doa Sapu Jagat (QS. 2:201), Doa Nabi Yunus saat kesulitan (QS. 21:87), dan doa keluarga penyejuk mata (QS. 25:74).',
      summaryEn:
          'Allah is near and responds to sincere supplications, including Rabbana atina fid-dunya hasanah (2:201) and Prophet Yunus\'s dua (21:87).',
    ),
    QuranThematicTopic(
      id: 'ayat_kursi',
      titleId: 'Keagungan Ayat Kursi & Perlindungan Allah',
      titleEn: 'Ayat Al-Kursi & Divine Protection',
      keywords: [
        'kursi', 'ayat kursi', 'perlindungan', 'lindung', 'setan', 'jin',
        'sihir', 'ruqyah', 'penjagaan', 'protection', 'kursiy',
      ],
      verses: [(2, 255), (2, 285), (2, 286), (113, 1)],
      summaryId:
          'Ayat Kursi (QS. Al-Baqarah: 255) adalah ayat paling agung dalam Al-Qur\'an yang menegaskan keesaan Allah, sifat Al-Hayy (Maha Hidup) dan Al-Qayyum (Maha Mengurus makhluk), ilmu-Nya yang meliputi segala sesuatu, serta kekuasaan-Nya yang sempurna.',
      summaryEn:
          'Ayat Al-Kursi (2:255) is the greatest verse of the Quran, declaring Allah\'s absolute oneness, eternal life, sovereignty, and all-encompassing knowledge.',
    ),
    QuranThematicTopic(
      id: 'keluarga_nikah',
      titleId: 'Pernikahan, Pasangan & Keluarga Sakinah',
      titleEn: 'Marriage, Spouses & Tranquil Family',
      keywords: [
        'nikah', 'menikah', 'jodoh', 'suami', 'istri', 'keluarga', 'sakinah',
        'mawaddah', 'rahmah', 'rumah tangga', 'anak', 'marriage', 'family',
        'spouse',
      ],
      verses: [(30, 21), (25, 74), (4, 19), (66, 6)],
      summaryId:
          'Pernikahan adalah tanda kebesaran Allah agar pasangan merasakan ketenteraman (sakinah), cinta (mawaddah), dan kasih sayang (rahmah). Al-Qur\'an menganjurkan pergaulan yang ma\'ruf serta menjaga keluarga dalam ketaatan.',
      summaryEn:
          'Marriage is a sign of Allah designed to bring tranquility (sakinah), love (mawaddah), and mercy (rahmah) between spouses.',
    ),
    QuranThematicTopic(
      id: 'ilmu_hikmah',
      titleId: 'Keutamaan Ilmu, Membaca & Hikmah',
      titleEn: 'Virtue of Knowledge & Wisdom',
      keywords: [
        'ilmu', 'belajar', 'membaca', 'iqra', 'iqro', 'pintar', 'hikmah',
        'sekolah', 'kuliah', 'ulama', 'knowledge', 'learn', 'wisdom', 'study',
      ],
      verses: [(96, 1), (58, 11), (20, 114), (39, 9)],
      summaryId:
          'Wahyu pertama Al-Qur\'an diawali perintah membaca (Iqra\'). Allah mengangkat derajat orang-orang beriman dan berilmu beberapa derajat, serta mengajarkan doa "Rabbi zidni \'ilma" (Ya Tuhanku, tambahkanlah ilmu kepadaku).',
      summaryEn:
          'The very first revelation commanded reading. Allah elevates those who believe and seek knowledge, teaching us to pray: "My Lord, increase me in knowledge."',
    ),
    QuranThematicTopic(
      id: 'syukur_nikmat',
      titleId: 'Bersyukur atas Nikmat Allah',
      titleEn: 'Gratitude for Allah\'s Blessings',
      keywords: [
        'syukur', 'bersyukur', 'nikmat', 'terima kasih', 'berkah', 'barokah',
        'bahagia', 'gratitude', 'thankful', 'blessing',
      ],
      verses: [(14, 7), (16, 18), (2, 152), (55, 13)],
      summaryId:
          'Allah berjanji secara tegas: jika kita bersyukur, niscaya Allah akan menambah nikmat-Nya. Nikmat Allah tak terhitung banyaknya dan patut disyukuri dengan hati, lisan, serta amal kebaikan.',
      summaryEn:
          'Allah promises that gratitude brings increase in blessings, reminding us that His favors are beyond counting.',
    ),
    QuranThematicTopic(
      id: 'akhlak_maaf',
      titleId: 'Akhlak Mulia, Menahan Amarah & Memaafkan',
      titleEn: 'Noble Character, Restraining Anger & Forgiving',
      keywords: [
        'akhlak', 'akhlaq', 'marah', 'amarah', 'emosi', 'maaf', 'memaafkan',
        'dendam', 'sakit hati', 'ghibah', 'fitnah', 'prasangka', 'character',
        'anger', 'forgive', 'manners',
      ],
      verses: [(3, 134), (41, 34), (49, 11), (49, 12)],
      summaryId:
          'Ciri utama orang bertakwa adalah mampu menahan amarah, memaafkan kesalahan sesama, membalas keburukan dengan cara yang lebih baik, serta menjauhi prasangka buruk dan ghibah.',
      summaryEn:
          'True righteousness shines in restraining anger, pardoning others, repelling harm with goodness, and avoiding suspicion and backbiting.',
    ),
    QuranThematicTopic(
      id: 'kejujuran_amanah',
      titleId: 'Kejujuran, Amanah & Keadilan',
      titleEn: 'Honesty, Trustworthiness & Justice',
      keywords: [
        'jujur', 'kejujuran', 'amanah', 'adil', 'keadilan', 'bohong', 'dusta',
        'curang', 'korupsi', 'janji', 'honesty', 'trust', 'justice',
      ],
      verses: [(4, 58), (5, 8), (9, 119), (16, 90)],
      summaryId:
          'Al-Qur\'an mewajibkan menunaikan amanah kepada yang berhak, berlaku adil meskipun terhadap pihak yang tidak disukai, serta senantiasa bersama orang-orang yang jujur.',
      summaryEn:
          'The Quran commands fulfilling trusts, upholding justice without bias, and standing firmly with the truthful.',
    ),
    QuranThematicTopic(
      id: 'alquran_petunjuk',
      titleId: 'Al-Qur\'an sebagai Petunjuk & Penyembuh Hati',
      titleEn: 'The Quran as Guidance & Healing',
      keywords: [
        'alquran', 'quran', "qur'an", 'petunjuk', 'hidayah', 'obat', 'syifa',
        'penyembuh', 'tadarus', 'membaca quran', 'guidance', 'healing',
      ],
      verses: [(2, 2), (17, 9), (17, 82), (10, 57)],
      summaryId:
          'Al-Qur\'an adalah kitab yang tidak ada keraguan padanya, menjadi petunjuk (huda) ke jalan paling lurus, sekaligus penawar (syifa\') dan rahmat bagi hati orang-orang beriman.',
      summaryEn:
          'The Quran is clear guidance to the straightest path and a healing and mercy for believers.',
    ),
    QuranThematicTopic(
      id: 'kematian_akhirat',
      titleId: 'Kematian, Amal Saleh & Hari Akhir',
      titleEn: 'Mortality, Good Deeds & The Hereafter',
      keywords: [
        'mati', 'kematian', 'wafat', 'meninggal', 'kubur', 'akhirat', 'kiamat',
        'surga', 'neraka', 'hisab', 'amal', 'death', 'hereafter', 'paradise',
      ],
      verses: [(3, 185), (67, 2), (99, 7), (99, 8)],
      summaryId:
          'Setiap yang bernyawa pasti merasakan mati. Allah menciptakan hidup dan mati untuk menguji siapa yang terbaik amalnya, dan sekecil apa pun kebaikan atau keburukan akan diperlihatkan balasannya.',
      summaryEn:
          'Every soul shall taste death. Life and death test who is best in deeds, and even an atom\'s weight of good or evil will be seen.',
    ),
    QuranThematicTopic(
      id: 'riba_halal',
      titleId: 'Harta Halal, Larangan Riba & Muamalah',
      titleEn: 'Lawful Provision, Prohibition of Riba & Fair Trade',
      keywords: [
        'riba', 'bunga', 'halal', 'haram', 'jual beli', 'bisnis', 'pinjol',
        'muamalah', 'perdagangan', 'usury', 'interest', 'trade',
      ],
      verses: [(2, 275), (2, 168), (4, 29), (2, 278)],
      summaryId:
          'Allah menghalalkan jual beli dan mengharamkan riba. Kita diperintahkan mengonsumsi rezeki yang halal lagi baik (halalan thayyiban) serta bertransaksi atas dasar saling ridha tanpa kebatilan.',
      summaryEn:
          'Allah has permitted fair trade and forbidden usury (riba), commanding lawful, wholesome livelihood and mutual consent.',
    ),
    QuranThematicTopic(
      id: 'dzikir_istighfar',
      titleId: 'Dzikir, Istighfar & Mengingat Allah',
      titleEn: 'Remembrance of Allah (Dhikr) & Seeking Forgiveness',
      keywords: [
        'dzikir', 'zikir', 'ingat allah', 'istighfar', 'tasbih', 'tahmid',
        'dhikr', 'remembrance',
      ],
      verses: [(2, 152), (33, 41), (71, 10), (71, 11)],
      summaryId:
          'Ingatlah kepada Allah niscaya Allah mengingat kita. Memperbanyak dzikir dan istighfar menghadirkan ketenteraman jiwa, ampunan, serta keberkahan hidup sebagaimana dakwah Nabi Nuh AS dalam QS. Nuh: 10-12.',
      summaryEn:
          'Remember Allah and He will remember you; abundant dhikr and istighfar invite peace, forgiveness, and blessings.',
    ),
    QuranThematicTopic(
      id: 'ukhuwah_tawadhu',
      titleId: 'Persaudaraan, Kerendahan Hati & Menjauhi Sombong',
      titleEn: 'Brotherhood, Humility & Avoiding Arrogance',
      keywords: [
        'persaudaraan', 'ukhuwah', 'silaturahmi', 'teman', 'tetangga',
        'sombong', 'angkuh', 'rendah hati', 'tawadhu', 'brotherhood', 'humility',
      ],
      verses: [(49, 10), (49, 13), (31, 18), (25, 63)],
      summaryId:
          'Orang-orang beriman itu bersaudara; kemuliaan manusia di sisi Allah diukur dari ketakwaannya, bukan rupa atau harta. Hamba Allah Yang Maha Pengasih berjalan di bumi dengan rendah hati dan tidak sombong.',
      summaryEn:
          'Believers are brothers, honored before Allah by taqwa alone, walking the earth with humility and gentle speech.',
    ),
    QuranThematicTopic(
      id: 'tauhid_ikhlas',
      titleId: 'Tauhid, Keesaan Allah & Keikhlasan Amal',
      titleEn: 'Monotheism (Tawhid) & Sincerity (Ikhlas)',
      keywords: [
        'tauhid', 'ikhlas', 'keikhlasan', 'syirik', 'esanya allah', 'niat',
        'riya', 'tawhid', 'sincerity', 'monotheism',
      ],
      verses: [(112, 1), (112, 2), (98, 5), (1, 5)],
      summaryId:
          'Inti ajaran Islam adalah mengesakan Allah (tauhid) dan memurnikan niat ibadah hanya karena-Nya semata, sebagaimana dirangkum padat dalam Surah Al-Ikhlas dan QS. Al-Bayyinah: 5.',
      summaryEn:
          'The core of Islam is pure monotheism (Tawhid) and devoting all worship sincerely to Allah alone.',
    ),
    QuranThematicTopic(
      id: 'istiqomah_hijrah',
      titleId: 'Istiqomah, Hijrah & Semangat Berubah',
      titleEn: 'Steadfastness (Istiqamah) & Positive Change',
      keywords: [
        'istiqomah', 'istiqamah', 'hijrah', 'berubah', 'konsisten', 'iman',
        'malas ibadah', 'futur', 'steadfast',
      ],
      verses: [(41, 30), (13, 11), (46, 13), (11, 112)],
      summaryId:
          'Orang yang beriman dan beristiqamah di jalan lurus mendapat kabar gembira agar tidak takut dan tidak bersedih. Perubahan keadaan suatu kaum dimulai dari kesungguhan mengubah diri sendiri (QS. Ar-Ra\'d: 11).',
      summaryEn:
          'Those who remain steadfast on the straight path receive glad tidings of fearlessness and peace, starting with sincere self-improvement.',
    ),
  ];

  /// Finds the best matching offline authentic thematic topics for [query].
  static List<QuranThematicTopic> matchTopics(String query, {int limit = 2}) {
    final norm = query
        .toLowerCase()
        .replaceAll(RegExp(r"[^\p{L}\p{N}\s']", unicode: true), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (norm.length < 2) return const [];

    final tokens = norm.split(' ').where((t) => t.length >= 2).toSet();
    final scored = <(QuranThematicTopic topic, double score)>[];

    for (final topic in topics) {
      double score = 0.0;
      for (final kw in topic.keywords) {
        if (norm.contains(kw)) {
          score += kw.contains(' ') ? 3.5 : 2.2;
        } else {
          for (final tok in tokens) {
            if (tok.length >= 4 &&
                (kw.startsWith(tok) || tok.startsWith(kw))) {
              score += 1.1;
            }
          }
        }
      }
      if (score >= 1.5) {
        scored.add((topic, score));
      }
    }

    scored.sort((a, b) => b.$2.compareTo(a.$2));
    return scored.take(limit).map((e) => e.$1).toList();
  }
}

/// Hybrid Offline-First + Online Strict RAG Muslim Pro AI Companion Service.
///
/// Anti-Hallucination & Syariat Architecture:
/// 1. 0% AI-generated Arabic text: every cited verse is fetched directly from local
///    verified Mushaf (`QuranRepository`) + official Kemenag RI / Quran.com translation.
/// 2. Multi-Turn Conversation Memory (up to 6 turns + last verse inheritance).
/// 3. Multi-Session Threads & Saved Bookmark Kajian persisted offline.
/// 4. 5 Specialist Personas: Tafsir, Doa & Hati (Mood + Hisnul Muslim), Asbab & Kisah,
///    Fiqih 4 Mazhab + Kalkulator Zakat/Fidyah, and Kultum 5 Menit.
/// 5. Enforces Anti-Fatwa & Adab "La Adri" (Wallahu a'lam) guardrails at all times.
class QuranTafsirChatService {
  QuranTafsirChatService._();

  static final QuranTafsirChatService instance = QuranTafsirChatService._();

  static const String _legacyHistoryPrefKey = 'quran_tafsir_chat_history_v1';
  static const String _sessionsPrefKey = 'quran_tafsir_sessions_v2';
  static const String _bookmarksPrefKey = 'quran_tafsir_bookmarks_v2';
  static const String _ragCachePrefKey = 'quran_tafsir_rag_cache_v1';
  static const String _apiEndpoint = 'https://mi-qro.vercel.app/api/quran-chat';

  final ValueNotifier<List<TafsirChatMessage>> messagesNotifier =
      ValueNotifier<List<TafsirChatMessage>>(const []);
  final ValueNotifier<List<TafsirChatSession>> sessionsNotifier =
      ValueNotifier<List<TafsirChatSession>>(const []);
  final ValueNotifier<String> activeSessionIdNotifier =
      ValueNotifier<String>('');
  final ValueNotifier<List<TafsirChatMessage>> bookmarkedMessagesNotifier =
      ValueNotifier<List<TafsirChatMessage>>(const []);

  final Map<String, _CachedRagEntry> _ragCache = {};
  bool _initialized = false;

  Future<void> ensureInitialized() async {
    if (_initialized) return;
    _initialized = true;
    try {
      final prefs = await SharedPreferences.getInstance();

      // 1. Load saved multi-sessions (v2), or migrate legacy flat history (v1)
      final rawSessions = prefs.getString(_sessionsPrefKey);
      if (rawSessions != null && rawSessions.isNotEmpty) {
        final decoded = jsonDecode(rawSessions) as List?;
        if (decoded != null && decoded.isNotEmpty) {
          final parsed = decoded
              .whereType<Map>()
              .map((m) =>
                  TafsirChatSession.fromJson(Map<String, dynamic>.from(m)))
              .toList();
          if (parsed.isNotEmpty) {
            sessionsNotifier.value = parsed;
            activeSessionIdNotifier.value = parsed.first.id;
            messagesNotifier.value = parsed.first.messages;
          }
        }
      } else {
        final rawHist = prefs.getString(_legacyHistoryPrefKey);
        if (rawHist != null && rawHist.isNotEmpty) {
          final decoded = jsonDecode(rawHist) as List?;
          if (decoded != null && decoded.isNotEmpty) {
            final legacyMsgs = decoded
                .whereType<Map>()
                .map((m) =>
                    TafsirChatMessage.fromJson(Map<String, dynamic>.from(m)))
                .toList();
            if (legacyMsgs.isNotEmpty) {
              final now = DateTime.now();
              final firstUser = legacyMsgs.firstWhere(
                (m) => m.isUser,
                orElse: () => legacyMsgs.first,
              );
              final migrated = TafsirChatSession(
                id: 's_migrated_${now.millisecondsSinceEpoch}',
                title: _buildSessionTitle(firstUser.text),
                persona: AiChatPersonaMode.tafsir,
                createdAt: legacyMsgs.first.timestamp,
                updatedAt: legacyMsgs.last.timestamp,
                messages: legacyMsgs,
              );
              sessionsNotifier.value = [migrated];
              activeSessionIdNotifier.value = migrated.id;
              messagesNotifier.value = legacyMsgs;
              unawaited(_persistSessions());
            }
          }
        }
      }

      if (sessionsNotifier.value.isEmpty) {
        _createDefaultSessionInternal();
      }

      // 2. Load saved bookmarked replies
      final rawBm = prefs.getString(_bookmarksPrefKey);
      if (rawBm != null && rawBm.isNotEmpty) {
        final decoded = jsonDecode(rawBm) as List?;
        if (decoded != null) {
          bookmarkedMessagesNotifier.value = decoded
              .whereType<Map>()
              .map((m) =>
                  TafsirChatMessage.fromJson(Map<String, dynamic>.from(m)))
              .toList();
        }
      }

      // 3. Load offline RAG cache
      final rawCache = prefs.getString(_ragCachePrefKey);
      if (rawCache != null && rawCache.isNotEmpty) {
        final decoded = jsonDecode(rawCache) as Map?;
        if (decoded != null) {
          for (final entry in decoded.entries) {
            if (entry.value is Map) {
              _ragCache[entry.key.toString()] = _CachedRagEntry.fromJson(
                Map<String, dynamic>.from(entry.value as Map),
              );
            }
          }
        }
      }
    } catch (e) {
      debugPrint('[QuranTafsirChatService] init error: $e');
      if (sessionsNotifier.value.isEmpty) {
        _createDefaultSessionInternal();
      }
    }
  }

  /// Resets in-memory state (useful for unit tests).
  @visibleForTesting
  void resetForTesting() {
    _initialized = false;
    _ragCache.clear();
    messagesNotifier.value = const [];
    sessionsNotifier.value = const [];
    activeSessionIdNotifier.value = '';
    bookmarkedMessagesNotifier.value = const [];
  }

  void _createDefaultSessionInternal({
    AiChatPersonaMode persona = AiChatPersonaMode.tafsir,
  }) {
    final now = DateTime.now();
    final session = TafsirChatSession(
      id: 's_${now.microsecondsSinceEpoch}',
      title: AppState.instance.isEnglish ? 'New Study' : 'Kajian Baru',
      persona: persona,
      createdAt: now,
      updatedAt: now,
      messages: const [],
    );
    sessionsNotifier.value = [session, ...sessionsNotifier.value];
    activeSessionIdNotifier.value = session.id;
    messagesNotifier.value = const [];
  }

  /// Starts a brand-new conversation thread while keeping previous sessions in history.
  Future<TafsirChatSession> startNewSession({
    AiChatPersonaMode persona = AiChatPersonaMode.tafsir,
  }) async {
    await ensureInitialized();
    // Reuse active session if it is already empty
    final activeIdx = sessionsNotifier.value
        .indexWhere((s) => s.id == activeSessionIdNotifier.value);
    if (activeIdx >= 0 && sessionsNotifier.value[activeIdx].messages.isEmpty) {
      final updated = sessionsNotifier.value[activeIdx].copyWith(
        persona: persona,
        updatedAt: DateTime.now(),
      );
      final next = List<TafsirChatSession>.from(sessionsNotifier.value);
      next[activeIdx] = updated;
      sessionsNotifier.value = next;
      messagesNotifier.value = const [];
      return updated;
    }

    _createDefaultSessionInternal(persona: persona);
    // Keep up to 25 recent sessions
    if (sessionsNotifier.value.length > 25) {
      sessionsNotifier.value = sessionsNotifier.value.take(25).toList();
    }
    unawaited(_persistSessions());
    return sessionsNotifier.value.first;
  }

  Future<void> switchSession(String sessionId) async {
    await ensureInitialized();
    final idx = sessionsNotifier.value.indexWhere((s) => s.id == sessionId);
    if (idx < 0) return;
    final target = sessionsNotifier.value[idx];
    activeSessionIdNotifier.value = target.id;
    messagesNotifier.value = target.messages;
  }

  Future<void> deleteSession(String sessionId) async {
    await ensureInitialized();
    final next =
        sessionsNotifier.value.where((s) => s.id != sessionId).toList();
    if (next.isEmpty) {
      sessionsNotifier.value = const [];
      _createDefaultSessionInternal();
    } else {
      sessionsNotifier.value = next;
      if (activeSessionIdNotifier.value == sessionId) {
        activeSessionIdNotifier.value = next.first.id;
        messagesNotifier.value = next.first.messages;
      }
    }
    await _persistSessions();
  }

  bool isMessageBookmarked(String messageId) {
    return bookmarkedMessagesNotifier.value.any((m) => m.id == messageId);
  }

  /// Toggles saving/bookmarking an assistant reply to "Kajian Tersimpan".
  Future<bool> toggleBookmarkMessage(TafsirChatMessage message) async {
    await ensureInitialized();
    final current =
        List<TafsirChatMessage>.from(bookmarkedMessagesNotifier.value);
    final existingIdx = current.indexWhere((m) => m.id == message.id);
    final bool nowBookmarked;
    if (existingIdx >= 0) {
      current.removeAt(existingIdx);
      nowBookmarked = false;
    } else {
      current.insert(0, message.copyWith(isBookmarked: true));
      if (current.length > 60) {
        current.removeRange(60, current.length);
      }
      nowBookmarked = true;
    }
    bookmarkedMessagesNotifier.value = current;

    // Mirror flag inside active messages & sessions
    final updatedMsgs = messagesNotifier.value
        .map((m) =>
            m.id == message.id ? m.copyWith(isBookmarked: nowBookmarked) : m)
        .toList();
    messagesNotifier.value = updatedMsgs;
    _syncActiveSessionMessages(updatedMsgs);

    await _persistBookmarks();
    await _persistSessions();
    return nowBookmarked;
  }

  /// Clears messages in the currently active session.
  Future<void> clearHistory() async {
    await ensureInitialized();
    messagesNotifier.value = const [];
    _syncActiveSessionMessages(const [], resetTitle: true);
    await _persistSessions();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_legacyHistoryPrefKey);
    } catch (_) {}
  }

  /// Formats an assistant reply into a clean shareable Kajian card (WhatsApp / Copy).
  static String formatMessageForShare(
    TafsirChatMessage msg, {
    required bool isId,
  }) {
    final sb = StringBuffer();
    sb.writeln(isId
        ? '✨ Kajian AI Tafsir — mi-qro'
        : '✨ AI Quran Study — mi-qro');
    sb.writeln('────────────────────');
    sb.writeln(msg.text.replaceAll(RegExp(r'#{1,3}\s*'), '').replaceAll('**', ''));
    if (msg.verses.isNotEmpty) {
      sb.writeln();
      for (final v in msg.verses) {
        sb.writeln('📖 ${v.displayRef}');
        if (v.arabicText.isNotEmpty) sb.writeln(v.arabicText);
        if (v.translation.isNotEmpty) sb.writeln('"${v.translation}"');
        sb.writeln();
      }
    }
    if (msg.duas.isNotEmpty) {
      for (final d in msg.duas) {
        sb.writeln('🤲 ${isId ? d.titleId : d.titleEn}');
        sb.writeln(d.arabic);
        sb.writeln(d.latin);
        sb.writeln('"${isId ? d.translationId : d.translationEn}" (${d.source})');
        sb.writeln();
      }
    }
    if (msg.zakatCalc != null) {
      final z = msg.zakatCalc!;
      sb.writeln('🧮 ${isId ? z.titleId : z.titleEn}');
      sb.writeln(isId ? z.formulaSummaryId : z.formulaSummaryEn);
      sb.writeln(isId ? z.notesId : z.notesEn);
      sb.writeln();
    }
    if (msg.hadiths.isNotEmpty) {
      for (final h in msg.hadiths) {
        sb.writeln('📜 ${h.displayRef}');
        sb.writeln('"${h.translationId}"');
        sb.writeln();
      }
    }
    if (msg.sources.isNotEmpty) {
      sb.writeln('${isId ? 'Rujukan' : 'Sources'}: ${msg.sources.join(' • ')}');
    }
    sb.writeln('— Dibagikan dari Aplikasi Al-Qur\'an mi-qro');
    return sb.toString().trim();
  }

  /// Detects if a query asks for personal fatwa / complex fiqh rulings / sensitive
  /// sectarian judgments so the Anti-Fatwa & Adab guardrail is always activated.
  static bool isFatwaOrSensitiveQuery(String raw) {
    final lower = raw.toLowerCase();
    return RegExp(
      r'\b(fatwa|talak|cerai|waris|warisan|nikah siri|poligami|bidah|bid.ah|kafir|murtad|sesat|halal atau haram|haram atau halal|bolehkah saya|apakah boleh|hukumnya|hukum islam tentang|mazhab mana|siapa yang benar|bank konvensional|kredit rumah|kpr|asuransi|crypto|saham|trading|vaksin|tato|musik|jamak|qashar|fidyah|qadha|wudhu|batal)\b',
    ).hasMatch(lower);
  }

  /// Detects if user is asking for Tajweed rules or Latin pronunciation of a verse.
  static bool isTajwidQuery(String raw) {
    final lower = raw.toLowerCase();
    return RegExp(
      r'\b(tajwid|tajweed|hukum bacaan|cara baca|bacaan|ghunnah|ikhfa|idgham|iqlab|qalqalah|mad|latin|transliterasi|makhraj)\b',
    ).hasMatch(lower);
  }

  /// Detects if user is asking a multi-turn follow-up referring to the prior conversation.
  static bool isFollowUpReferenceQuery(String raw) {
    final lower = raw.toLowerCase();
    return RegExp(
      r'\b(lanjut|lanjutkan|lanjutan|tadi|tersebut|ayat ini|surat ini|surah ini|doanya|apa doanya|asbabun nuzulnya|tafsirnya|tajwidnya|amalannya|contoh amalan|buatkan kultum|ringkas lagi|jelaskan lagi|lebih mendalam|continue|elaborate|its dua|this verse|that verse|more details)\b',
    ).hasMatch(lower);
  }

  /// Finds the most recently discussed Surah:Ayah in the active session for multi-turn memory.
  (int surah, int ayah)? _findLastDiscussedVerse() {
    final msgs = messagesNotifier.value;
    for (int i = msgs.length - 1; i >= 0; i--) {
      final m = msgs[i];
      if (!m.isUser && m.verses.isNotEmpty) {
        return (m.verses.first.surah, m.verses.first.ayah);
      }
    }
    return null;
  }

  /// Extracts explicit Surah & Ayah reference from a natural language sentence
  /// (e.g., "tolong jelaskan Al-Mulk ayat 6" or "apa makna QS 2:255?").
  static (int surah, int ayah)? extractVerseReference(String raw) {
    final colonRe = RegExp(r'\b(\d{1,3})\s*:\s*(\d{1,3})\b').firstMatch(raw);
    if (colonRe != null) {
      final s = int.tryParse(colonRe.group(1)!);
      final a = int.tryParse(colonRe.group(2)!);
      if (s != null &&
          s >= 1 &&
          s <= 114 &&
          a != null &&
          a >= 1 &&
          a <= QuranMetadata.getAyahCount(s)) {
        return (s, a);
      }
    }

    final direct = VoiceSurahCommandParser.parse(raw);
    if (direct != null && direct.kind == VoiceJumpKind.ayah) {
      return (direct.surah, direct.ayah);
    }

    final stripped = raw
        .toLowerCase()
        .replaceAll(
          RegExp(
            r'\b(tolong|coba|jelaskan|jelasin|terangkan|apa|makna|arti|tafsir|tafsirnya|maksud|kandungan|isi|pelajaran|tadabbur|asbabun nuzul|tajwid|hukum bacaan|kultum|ceramah|khutbah|kisah|dari|tentang|mengenai|pada|di|dalam|explain|what|is|the|meaning|of|about|verse)\b',
          ),
          ' ',
        )
        .replaceAll(RegExp(r'[?!.,"]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();

    if (stripped.isNotEmpty) {
      final parsed = VoiceSurahCommandParser.parse(stripped);
      if (parsed != null && parsed.kind == VoiceJumpKind.ayah) {
        return (parsed.surah, parsed.ayah);
      }
    }
    return null;
  }

  /// Directly posts a deterministic Zakat/Fidyah calculation result card from the interactive modal.
  Future<TafsirChatMessage> postInteractiveZakatResult(
    ZakatCalcCard card, {
    required String promptLabel,
  }) async {
    await ensureInitialized();
    final bool isId = !AppState.instance.isEnglish;
    _appendMessage(
      TafsirChatMessage(
        id: 'u_${DateTime.now().microsecondsSinceEpoch}',
        isUser: true,
        text: promptLabel,
        persona: AiChatPersonaMode.fiqihIbadah,
        timestamp: DateTime.now(),
      ),
    );

    final verseRef = card.kind == 'fidyah' ? (2, 184) : (9, 103);
    final verseCard = await _hydrateVerifiedVerseCard(
      verseRef.$1,
      verseRef.$2,
      fetchIbnKathir: false,
      fetchSecondaryTafsir: false,
      allowNetwork: true,
    );

    final reply = TafsirChatMessage(
      id: 'a_${DateTime.now().microsecondsSinceEpoch}',
      isUser: false,
      text: isId
          ? '### ${card.titleId}\n\n${card.notesId}\n\n**Rumus:** ${card.formulaSummaryId}'
          : '### ${card.titleEn}\n\n${card.notesEn}\n\n**Formula:** ${card.formulaSummaryEn}',
      verses: [verseCard],
      zakatCalc: card,
      sources: [
        'Kalkulator Zakat & Fidyah Terverifikasi (BAZNAS / 4 Mazhab)',
        verseCard.displayRef,
      ],
      followUpSuggestions: isId
          ? const [
              'Ketentuan zakat menurut 4 mazhab',
              'Ayat Al-Qur\'an tentang keutamaan sedekah',
              'Doa menerima & menunaikan zakat',
            ]
          : const [
              'Zakat rulings across 4 madhhabs',
              'Quran verses on charity & generosity',
              'How to calculate fasting Fidyah',
            ],
      persona: AiChatPersonaMode.fiqihIbadah,
      origin: TafsirAnswerOrigin.offlineVerified,
      hasFatwaGuardrail: true,
      timestamp: DateTime.now(),
    );
    _appendMessage(reply);
    return reply;
  }

  /// Main entry point: answers a user's Quran / Tafsir / Companion question using the
  /// Hybrid Offline-First + Strict Closed-Book RAG pipeline with Multi-Turn Memory.
  Future<TafsirChatMessage> askQuestion(
    String rawQuestion, {
    int? contextSurah,
    int? contextAyah,
    TafsirDepthMode depth = TafsirDepthMode.wajiz,
    AiChatPersonaMode persona = AiChatPersonaMode.tafsir,
    bool allowOnlineRag = true,
  }) async {
    await ensureInitialized();
    final question = rawQuestion.trim();
    final bool isId = !AppState.instance.isEnglish;

    // Capture prior conversation turns BEFORE appending the current user message
    final priorHistory = _buildRecentHistoryPayload();
    final lastDiscussedVerse = _findLastDiscussedVerse();

    final userMsg = TafsirChatMessage(
      id: 'u_${DateTime.now().microsecondsSinceEpoch}',
      isUser: true,
      text: question,
      persona: persona,
      timestamp: DateTime.now(),
    );
    _appendMessage(userMsg);

    final lowerQ = question.toLowerCase();
    final bool fatwaSensitive = isFatwaOrSensitiveQuery(question) ||
        persona == AiChatPersonaMode.fiqihIbadah;
    final bool wantsTajwid = isTajwidQuery(question);
    final bool wantsKultum = persona == AiChatPersonaMode.kultum ||
        RegExp(r'\b(kultum|khutbah|ceramah|materi dakwah|talk outline)\b')
            .hasMatch(lowerQ);
    final bool wantsAsbab = persona == AiChatPersonaMode.asbabKisah ||
        RegExp(r'\b(asbabun nuzul|asbab|sebab turun|kisah|cerita nabi|sejarah ayat)\b')
            .hasMatch(lowerQ);
    final bool wantsDuaMood = persona == AiChatPersonaMode.doaDzikir ||
        RegExp(r"\b(doa|do'a|dzikir|zikir|mood|hati saya|lagi sedih|lagi gelisah|susah tidur|mau ujian|interview)\b")
            .hasMatch(lowerQ);
    final explicitHadithRef =
        RelatedHadithService.parseExplicitHadithRef(question);
    final bool isExplicitHadith =
        RelatedHadithService.isExplicitHadithQuery(question);

    // ── STEP 0: Deterministic Zakat / Fidyah Calculator Fast-Path ──
    final zakatCalc = IslamicCompanionCatalog.tryParseAndCalculateFromPrompt(question);
    if (zakatCalc != null) {
      final verseRef = zakatCalc.kind == 'fidyah' ? (2, 184) : (9, 103);
      final verseCard = await _hydrateVerifiedVerseCard(
        verseRef.$1,
        verseRef.$2,
        fetchIbnKathir: false,
        fetchSecondaryTafsir: false,
        allowNetwork: allowOnlineRag,
      );
      final reply = TafsirChatMessage(
        id: 'a_${DateTime.now().microsecondsSinceEpoch}',
        isUser: false,
        text: isId
            ? '### ${zakatCalc.titleId}\n\n${zakatCalc.notesId}\n\n**Rumus:** ${zakatCalc.formulaSummaryId}'
            : '### ${zakatCalc.titleEn}\n\n${zakatCalc.notesEn}\n\n**Formula:** ${zakatCalc.formulaSummaryEn}',
        verses: [verseCard],
        zakatCalc: zakatCalc,
        sources: [
          'Kalkulator Zakat & Fidyah Terverifikasi (BAZNAS / 4 Mazhab)',
          verseCard.displayRef,
        ],
        followUpSuggestions: isId
            ? const [
                'Perbandingan zakat menurut 4 mazhab',
                'Ayat tentang sedekah & infak',
                'Hitung fidyah 10 hari puasa',
              ]
            : const [
                'Zakat rulings across 4 madhhabs',
                'Verses on charity (Sadaqah)',
                'Calculate Fidyah for 10 days',
              ],
        persona: AiChatPersonaMode.fiqihIbadah,
        origin: TafsirAnswerOrigin.offlineVerified,
        hasFatwaGuardrail: true,
        timestamp: DateTime.now(),
      );
      _appendMessage(reply);
      return reply;
    }

    // ── STEP 1: Resolve Grounded Verses + Companion Matches ──
    final List<(int surah, int ayah)> targetRefs = [];
    final Set<String> seenRefs = {};
    void addRef(int s, int a) {
      if (s < 1 || s > 114) return;
      final maxA = QuranMetadata.getAyahCount(s);
      final clampedA = a.clamp(1, maxA);
      final k = '$s:$clampedA';
      if (seenRefs.add(k)) targetRefs.add((s, clampedA));
    }

    final moodMatch = IslamicCompanionCatalog.matchMood(question);
    final fiqihMatch = (persona == AiChatPersonaMode.fiqihIbadah ||
            RegExp(r'\b(mazhab|fiqih|fikih|jamak|qashar|wudhu|fidyah|qadha|zakat)\b')
                .hasMatch(lowerQ))
        ? IslamicCompanionCatalog.matchFiqih(question)
        : null;
    final asbabByQuery = wantsAsbab
        ? IslamicCompanionCatalog.findAsbabunNuzul(query: question)
        : null;

    // 1a. Explicit Surah:Ayah mentioned in user question
    final explicitRef =
        explicitHadithRef == null ? extractVerseReference(question) : null;
    if (explicitRef != null) {
      addRef(explicitRef.$1, explicitRef.$2);
    }

    // 1b. Multi-turn follow-up inheritance OR active Mushaf context
    final bool isFollowUp = isFollowUpReferenceQuery(question);
    if (targetRefs.isEmpty && explicitHadithRef == null && isFollowUp) {
      if (lastDiscussedVerse != null) {
        addRef(lastDiscussedVerse.$1, lastDiscussedVerse.$2);
      } else if (contextSurah != null && contextAyah != null) {
        addRef(contextSurah, contextAyah);
      }
    }

    // 1c. Persona companion matches (Asbab, Fiqih, Mood)
    if (targetRefs.isEmpty && asbabByQuery != null) {
      addRef(asbabByQuery.surah, asbabByQuery.ayah);
    }
    if (targetRefs.isEmpty && fiqihMatch != null) {
      for (final ref in fiqihMatch.verses) {
        addRef(ref.$1, ref.$2);
      }
    }
    if (targetRefs.isEmpty && moodMatch != null && (wantsDuaMood || explicitRef == null)) {
      for (final ref in moodMatch.verses.take(3)) {
        addRef(ref.$1, ref.$2);
      }
    }

    // 1d. Offline Curated Authentic Thematic Catalog match
    final matchedTopics = explicitHadithRef == null
        ? QuranThematicCatalog.matchTopics(question, limit: 2)
        : const <QuranThematicTopic>[];
    if (targetRefs.isEmpty && matchedTopics.isNotEmpty) {
      for (final ref in matchedTopics.first.verses.take(3)) {
        addRef(ref.$1, ref.$2);
      }
    }

    // 1e. Full-text Quran translation search (only when online fetch allowed)
    if (targetRefs.isEmpty && !isExplicitHadith && allowOnlineRag) {
      final cleanSearch = question
          .toLowerCase()
          .replaceAll(
            RegExp(
              r'\b(apa|bagaimana|tolong|cari|carikan|ayat|tentang|mengenai|yang|membahas|dalam|alquran|quran|jelaskan|tafsir|menurut|islam|di|dan|atau|untuk|saat|ketika|buatkan|kultum|ceramah|doa)\b',
            ),
            ' ',
          )
          .replaceAll(RegExp(r'[?!.,"]'), ' ')
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();

      if (cleanSearch.length >= 2) {
        try {
          final hits = await QuranTranslationService.instance
              .searchTranslations(cleanSearch, size: 6);
          for (final h in hits.take(3)) {
            addRef(h.surah, h.ayah);
          }
        } catch (_) {}
      }
    }

    // 1f. Fallback to last discussed verse or active Mushaf context for short/follow-up prompts
    if (targetRefs.isEmpty && !isExplicitHadith) {
      if (lastDiscussedVerse != null &&
          (wantsKultum || wantsAsbab || wantsTajwid || wantsDuaMood || question.split(' ').length <= 5)) {
        addRef(lastDiscussedVerse.$1, lastDiscussedVerse.$2);
      } else if (contextSurah != null &&
          contextAyah != null &&
          question.split(' ').length <= 5) {
        addRef(contextSurah, contextAyah);
      }
    }

    // ── STEP 2: Hydrate Authentic Verified Verse Cards, Duas & Shahih Hadiths ──
    final bool fetchDeepTafsirs = depth == TafsirDepthMode.mendalam ||
        wantsAsbab ||
        !isId;
    final List<TafsirVerseCard> cards = [];
    for (final (s, a) in targetRefs.take(3)) {
      cards.add(await _hydrateVerifiedVerseCard(
        s,
        a,
        fetchIbnKathir: fetchDeepTafsirs,
        fetchSecondaryTafsir: depth == TafsirDepthMode.mendalam,
        allowNetwork: allowOnlineRag,
      ));
    }

    final List<AuthenticDuaCard> attachedDuas = (wantsDuaMood || moodMatch != null)
        ? IslamicCompanionCatalog.findDuasForQuery(
            moodMatch != null ? moodMatch.labelId : question,
            limit: 2,
          )
        : const [];

    final List<RelatedHadithCard> relatedHadiths =
        await RelatedHadithService.instance.findRelatedHadiths(
      query: question,
      verses: targetRefs,
      topicIds: matchedTopics.map((t) => t.id).toList(),
      allowOnlineSearch: allowOnlineRag,
      limit: 2,
    );

    // ── STEP 2b: Pure Hadith Lookup ──
    if (cards.isEmpty && relatedHadiths.isNotEmpty) {
      final bookNames = relatedHadiths.map((h) => h.bookName).toSet().join(' & ');
      final hadithOnlyMsg = TafsirChatMessage(
        id: 'a_${DateTime.now().microsecondsSinceEpoch}',
        isUser: false,
        text: isId
            ? 'Berikut rujukan hadits asli ($bookNames) dari dataset gadingnst/hadith-api — ditampilkan apa adanya tanpa karangan AI:'
            : 'Here is the authentic narration ($bookNames) fetched verbatim from the gadingnst/hadith-api dataset:',
        hadiths: relatedHadiths,
        duas: attachedDuas,
        sources: ['$bookNames (gadingnst/hadith-api)'],
        followUpSuggestions: isId
            ? const [
                'Ayat Al-Qur\'an yang sejalan dengan tema ini',
                'Buatkan kultum 5 menit dari hadits ini',
                'Doa terkait tema ini',
              ]
            : const [
                'Quran verses aligned with this topic',
                'Build a 5-min reminder from this hadith',
                'Related authentic duas',
              ],
        persona: persona,
        origin: TafsirAnswerOrigin.offlineVerified,
        hasFatwaGuardrail: fatwaSensitive,
        timestamp: DateTime.now(),
      );
      _appendMessage(hadithOnlyMsg);
      return hadithOnlyMsg;
    }

    // ── STEP 2c: Pure Authentic Dua Match (if user asked for a specific dua) ──
    if (cards.isEmpty && attachedDuas.isNotEmpty) {
      final duaMsg = TafsirChatMessage(
        id: 'a_${DateTime.now().microsecondsSinceEpoch}',
        isUser: false,
        text: isId
            ? 'Berikut doa ma\'tsur (Hisnul Muslim / Sunnah Shahihah) yang sesuai untuk kondisi Anda:'
            : 'Here are authentic prophetic supplications (Hisnul Muslim / Sahih Sunnah) for your situation:',
        duas: attachedDuas,
        sources: const ['Hisnul Muslim & Hadits Shahih'],
        followUpSuggestions: isId
            ? const [
                'Ayat Al-Qur\'an penenang hati',
                'Doa pagi & petang',
                'Tadabbur QS. Al-Insyirah: 5-6',
              ]
            : const [
                'Quran verses for peace of heart',
                'Morning & evening supplications',
                'Reflect on Surah Ash-Sharh 94:5-6',
              ],
        persona: AiChatPersonaMode.doaDzikir,
        origin: TafsirAnswerOrigin.offlineVerified,
        timestamp: DateTime.now(),
      );
      _appendMessage(duaMsg);
      return duaMsg;
    }

    // ── STEP 3: If no grounded verse, hadith, or dua matched -> Adab "La Adri" ──
    if (cards.isEmpty) {
      final noMatchMsg = TafsirChatMessage(
        id: 'a_${DateTime.now().microsecondsSinceEpoch}',
        isUser: false,
        text: isId
            ? 'Wallahu a\'lam, saya belum menemukan ayat, tafsir, doa ma\'tsur, atau hadits rujukan yang tepat untuk pertanyaan tersebut.\n\nAgar 0% halusinasi, asisten ini hanya menjawab berdasarkan Mushaf resmi, kitab tafsir mu\'tabar, Hisnul Muslim, dan Hadits Shahih. Coba sebutkan nama surah & ayat (mis. "Al-Mulk ayat 6", "Ayat Kursi"), mood/doa (mis. "hati gelisah", "susah tidur"), fiqih/zakat (mis. "hitung zakat maal 150 juta", "sholat jamak qashar"), atau nomor hadits (mis. "HR. Bukhari 1").'
            : 'Wallahu a\'lam, I could not find a verified Quran verse, tafsir, dua, or authentic hadith matching that query.\n\nTo guarantee zero hallucination, try naming a Surah & Ayah (e.g. "Al-Mulk 6", "Ayat Kursi"), a mood/dua (e.g. "anxious", "sleepless"), zakat/fiqh (e.g. "travel prayer"), or a hadith (e.g. "HR. Bukhari 1").',
        sources: const ['Prinsip Adab Ilmu (La Adri)'],
        followUpSuggestions: isId
            ? const [
                'Hati sedang gelisah, ayat & doanya apa?',
                'Tafsir & Asbabun Nuzul Ayat Kursi',
                'Hitung zakat penghasilan 12 juta',
              ]
            : const [
                'Feeling anxious — Quran & dua?',
                'Tafsir & context of Ayat Al-Kursi',
                'Explain travel prayer (4 madhhabs)',
              ],
        persona: persona,
        origin: TafsirAnswerOrigin.offlineVerified,
        hasFatwaGuardrail: fatwaSensitive,
        timestamp: DateTime.now(),
      );
      _appendMessage(noMatchMsg);
      return noMatchMsg;
    }

    // ── STEP 4: Build Sources, Follow-ups & Deterministic Specialist Paths ──
    final List<String> sources = _collectSources(
      cards,
      relatedHadiths,
      attachedDuas,
      wantsTajwid,
      fiqihMatch != null,
      isId,
    );
    final followUps = _buildSmartFollowUps(
      cards: cards,
      mood: moodMatch,
      persona: persona,
      wantsTajwid: wantsTajwid,
      wantsKultum: wantsKultum,
      isId: isId,
    );

    // 4a. Deterministic Tajweed Breakdown (100% local, superior to LLM)
    if (wantsTajwid && cards.isNotEmpty) {
      final tajwidAnswer = _buildDeterministicTajwidResponse(cards.first, isId);
      final msg = TafsirChatMessage(
        id: 'a_${DateTime.now().microsecondsSinceEpoch}',
        isUser: false,
        text: tajwidAnswer,
        verses: cards,
        hadiths: relatedHadiths,
        duas: attachedDuas,
        sources: sources,
        followUpSuggestions: followUps,
        persona: persona,
        origin: TafsirAnswerOrigin.offlineVerified,
        hasFatwaGuardrail: fatwaSensitive,
        showTajwidDetails: true,
        timestamp: DateTime.now(),
      );
      _appendMessage(msg);
      return msg;
    }

    // 4b. Deterministic 4-Mazhab Fiqih Ibadah Praktis Card (zero hallucination!)
    if (fiqihMatch != null && !wantsKultum) {
      final sb = StringBuffer();
      sb.writeln('### ${isId ? fiqihMatch.titleId : fiqihMatch.titleEn}');
      sb.writeln();
      sb.writeln(isId ? fiqihMatch.summaryId : fiqihMatch.summaryEn);
      sb.writeln();
      for (final e in fiqihMatch.mazhabViewsId.entries) {
        sb.writeln('• **Mazhab ${e.key}:** ${e.value}');
      }
      final msg = TafsirChatMessage(
        id: 'a_${DateTime.now().microsecondsSinceEpoch}',
        isUser: false,
        text: sb.toString().trim(),
        verses: cards,
        hadiths: relatedHadiths,
        duas: attachedDuas,
        sources: sources,
        followUpSuggestions: followUps,
        persona: AiChatPersonaMode.fiqihIbadah,
        origin: TafsirAnswerOrigin.offlineVerified,
        hasFatwaGuardrail: true,
        timestamp: DateTime.now(),
      );
      _appendMessage(msg);
      return msg;
    }

    // 4c. Deterministic 5-Minute Kultum Outline (offline-first, enhanced by RAG when online)
    final cacheKey = _buildCacheKey(
      question: question,
      cards: cards,
      depth: depth,
      persona: persona,
      isId: isId,
    );

    final cachedRag = _ragCache[cacheKey];
    if (cachedRag != null && priorHistory.isEmpty) {
      final msg = TafsirChatMessage(
        id: 'a_${DateTime.now().microsecondsSinceEpoch}',
        isUser: false,
        text: cachedRag.answer,
        verses: cards,
        hadiths: relatedHadiths,
        duas: attachedDuas,
        sources: sources,
        followUpSuggestions: followUps,
        persona: persona,
        origin: TafsirAnswerOrigin.cachedOffline,
        hasFatwaGuardrail: fatwaSensitive,
        showTajwidDetails: depth == TafsirDepthMode.tadabbur,
        timestamp: DateTime.now(),
      );
      _appendMessage(msg);
      return msg;
    }

    // ── STEP 5: Try Online Strict Closed-Book RAG with Multi-Turn Memory ──
    if (allowOnlineRag &&
        cards.any((c) =>
            (c.tafsirKemenag?.isNotEmpty ?? false) ||
            (c.tafsirIbnKathir?.isNotEmpty ?? false) ||
            (c.asbabunNuzul?.isNotEmpty ?? false) ||
            c.translation.isNotEmpty)) {
      final effectivePersona = wantsKultum
          ? AiChatPersonaMode.kultum
          : wantsAsbab
              ? AiChatPersonaMode.asbabKisah
              : (wantsDuaMood || moodMatch != null)
                  ? AiChatPersonaMode.doaDzikir
                  : persona;

      final ragAnswer = await _tryOnlineStrictRag(
        question: question,
        cards: cards,
        depth: depth,
        persona: effectivePersona,
        history: priorHistory,
        isId: isId,
        fatwaSensitive: fatwaSensitive,
      );
      if (ragAnswer != null && ragAnswer.isNotEmpty) {
        if (priorHistory.isEmpty) {
          _ragCache[cacheKey] = _CachedRagEntry(
            answer: ragAnswer,
            savedAtMs: DateTime.now().millisecondsSinceEpoch,
          );
          unawaited(_persistRagCache());
        }

        final msg = TafsirChatMessage(
          id: 'a_${DateTime.now().microsecondsSinceEpoch}',
          isUser: false,
          text: ragAnswer,
          verses: cards,
          hadiths: relatedHadiths,
          duas: attachedDuas,
          sources: sources,
          followUpSuggestions: followUps,
          persona: effectivePersona,
          origin: TafsirAnswerOrigin.onlineStrictRag,
          hasFatwaGuardrail: fatwaSensitive,
          showTajwidDetails: depth == TafsirDepthMode.tadabbur,
          timestamp: DateTime.now(),
        );
        _appendMessage(msg);
        return msg;
      }
    }

    // ── STEP 6: Seamless 100% Offline-First Verified Response (0% Hallucination) ──
    final String offlineText;
    if (wantsKultum) {
      final topicTitle = matchedTopics.isNotEmpty
          ? (isId ? matchedTopics.first.titleId : matchedTopics.first.titleEn)
          : cards.first.displayRef;
      offlineText = IslamicCompanionCatalog.buildKultumOutline(
        topicTitle: topicTitle,
        verseRefs: cards.map((c) => c.displayRef).toList(),
        verseTranslations: cards.map((c) => c.translation).toList(),
        hadithRefs: relatedHadiths.map((h) => h.displayRef).toList(),
        isId: isId,
      );
    } else if (wantsAsbab && cards.first.asbabunNuzul != null) {
      final entry = IslamicCompanionCatalog.findAsbabunNuzul(
        surah: cards.first.surah,
        ayah: cards.first.ayah,
      );
      final title = entry != null
          ? (isId ? entry.titleId : entry.titleEn)
          : 'Asbabun Nuzul — ${cards.first.displayRef}';
      offlineText =
          '### $title\n\n${cards.first.asbabunNuzul!}\n\n${entry != null ? '**Sumber Riwayat:** ${entry.source}' : ''}';
    } else if (moodMatch != null && (wantsDuaMood || explicitRef == null)) {
      offlineText =
          '### ${moodMatch.emoji} ${isId ? moodMatch.labelId : moodMatch.labelEn}\n\n${isId ? moodMatch.summaryId : moodMatch.summaryEn}';
    } else {
      offlineText = _buildOfflineVerifiedResponse(
        cards: cards,
        matchedTopics: matchedTopics,
        depth: depth,
        isId: isId,
      );
    }

    final offlineMsg = TafsirChatMessage(
      id: 'a_${DateTime.now().microsecondsSinceEpoch}',
      isUser: false,
      text: offlineText.trim(),
      verses: cards,
      hadiths: relatedHadiths,
      duas: attachedDuas,
      sources: sources,
      followUpSuggestions: followUps,
      persona: persona,
      origin: TafsirAnswerOrigin.offlineVerified,
      hasFatwaGuardrail: fatwaSensitive,
      showTajwidDetails: depth == TafsirDepthMode.tadabbur,
      timestamp: DateTime.now(),
    );
    _appendMessage(offlineMsg);
    return offlineMsg;
  }

  /// Hydrates a verse card strictly from local Mushaf + official translation/tafsir + Asbabun Nuzul + Tajweed.
  Future<TafsirVerseCard> _hydrateVerifiedVerseCard(
    int surah,
    int ayah, {
    bool fetchIbnKathir = false,
    bool fetchSecondaryTafsir = false,
    bool allowNetwork = true,
  }) async {
    final repo = AppState.instance.highlightingController?.repository;
    final verse = repo?.getVerse(surah, ayah);
    final arabicWords = verse?.uthmaniWords ?? const <String>[];
    final arabicText = arabicWords.join(' ');

    final List<MushafTajwidRuleInfo> uniqueRules = [];
    final Set<MushafTajwidRuleType> seenRuleTypes = {};
    String? latin;
    if (arabicWords.isNotEmpty) {
      final latinParts = <String>[];
      for (int i = 0; i < arabicWords.length; i++) {
        final w = arabicWords[i];
        final next = (i + 1 < arabicWords.length) ? arabicWords[i + 1] : null;
        final rule = MushafTajwidAndLatinAnalyzer.analyzeWord(
          w,
          nextArabicWord: next,
        );
        if (rule.hasRule && seenRuleTypes.add(rule.type)) {
          uniqueRules.add(rule);
        }
        final l = MushafTajwidAndLatinAnalyzer.transliterateUthmaniWord(w);
        if (l.isNotEmpty) latinParts.add(l);
      }
      if (latinParts.isNotEmpty) {
        latin = latinParts.join(' ');
      }
    }

    final asbabEntry = IslamicCompanionCatalog.findAsbabunNuzul(
      surah: surah,
      ayah: ayah,
    );
    final bool isId = !AppState.instance.isEnglish;
    final String? asbabText = asbabEntry != null
        ? (isId ? asbabEntry.narrativeId : asbabEntry.narrativeEn)
        : null;

    final transSvc = QuranTranslationService.instance;
    String? translation = transSvc.getCachedTranslation(surah, ayah);
    String? tafsirKemenag;
    String? tafsirIbnKathir;
    String? tafsirSecondary;
    String? tafsirSecondaryLabel;

    if (allowNetwork) {
      try {
        final futures = <Future<String?>>[
          translation != null
              ? Future.value(translation)
              : transSvc
                  .getTranslation(surah, ayah)
                  .timeout(const Duration(seconds: 5), onTimeout: () => null),
          transSvc
              .getTafsir(surah, ayah, customTafsirId: 0)
              .timeout(const Duration(seconds: 6), onTimeout: () => null),
          if (fetchIbnKathir)
            transSvc
                .getTafsir(surah, ayah, customTafsirId: 169)
                .timeout(const Duration(seconds: 6), onTimeout: () => null),
          if (fetchSecondaryTafsir)
            transSvc
                .getTafsir(surah, ayah, customTafsirId: 16)
                .timeout(const Duration(seconds: 6), onTimeout: () => null),
        ];
        final res = await Future.wait(futures);
        translation = res[0];
        tafsirKemenag = res[1];
        int idx = 2;
        if (fetchIbnKathir && idx < res.length) {
          tafsirIbnKathir = res[idx++];
        }
        if (fetchSecondaryTafsir &&
            idx < res.length &&
            res[idx]?.isNotEmpty == true) {
          tafsirSecondary = res[idx];
          tafsirSecondaryLabel = 'Tafsir Al-Muyassar (Arab)';
        }
      } catch (_) {}
    }

    return TafsirVerseCard(
      surah: surah,
      ayah: ayah,
      surahNameEn: QuranMetadata.getSurahNameEnglish(surah),
      surahNameAr: QuranMetadata.getSurahNameArabic(surah),
      arabicText: arabicText,
      translation: translation ?? '',
      tafsirKemenag: tafsirKemenag,
      tafsirIbnKathir: tafsirIbnKathir,
      tafsirSecondary: tafsirSecondary,
      tafsirSecondaryLabel: tafsirSecondaryLabel,
      asbabunNuzul: asbabText,
      latinTransliteration: latin,
      tajwidRules: uniqueRules,
    );
  }

  List<Map<String, String>> _buildRecentHistoryPayload() {
    final msgs = messagesNotifier.value;
    if (msgs.isEmpty) return const [];
    final recent = msgs.length > 6 ? msgs.sublist(msgs.length - 6) : msgs;
    return recent
        .map((m) => {
              'role': m.isUser ? 'user' : 'assistant',
              'text': m.text.length > 550 ? m.text.substring(0, 550) : m.text,
            })
        .toList();
  }

  Future<String?> _tryOnlineStrictRag({
    required String question,
    required List<TafsirVerseCard> cards,
    required TafsirDepthMode depth,
    required AiChatPersonaMode persona,
    required List<Map<String, String>> history,
    required bool isId,
    required bool fatwaSensitive,
  }) async {
    try {
      final payload = {
        'question': question,
        'language': isId ? 'id' : 'en',
        'depth': depth.name,
        'persona': persona.apiValue,
        'isFatwaSensitive': fatwaSensitive,
        if (history.isNotEmpty) 'history': history,
        'sources': cards
            .map((c) => {
                  'surah': c.surah,
                  'ayah': c.ayah,
                  'surahName': c.surahNameEn,
                  'translation': c.translation,
                  'tafsirKemenag': c.tafsirKemenag ?? '',
                  'tafsirIbnKathir': c.tafsirIbnKathir ?? '',
                  if (c.tafsirSecondary != null)
                    'tafsirSecondary': c.tafsirSecondary,
                  if (c.tafsirSecondaryLabel != null)
                    'tafsirSecondaryLabel': c.tafsirSecondaryLabel,
                  if (c.asbabunNuzul != null) 'asbabunNuzul': c.asbabunNuzul,
                })
            .toList(),
      };

      final resp = await http
          .post(
            Uri.parse(_apiEndpoint),
            headers: const {'Content-Type': 'application/json'},
            body: jsonEncode(payload),
          )
          .timeout(const Duration(seconds: 10));

      if (resp.statusCode != 200) return null;
      final data = jsonDecode(resp.body) as Map<String, dynamic>?;
      final rawAnswer = data?['answer']?.toString().trim() ?? '';
      if (rawAnswer.isEmpty) return null;

      return formatCitationTagsForDisplay(rawAnswer);
    } catch (_) {
      return null;
    }
  }

  /// Replaces structured `[[QS:s:a]]` tokens with clean verified labels while
  /// dropping any out-of-range reference as a client-side second layer of protection.
  static String formatCitationTagsForDisplay(String raw) {
    return raw.replaceAllMapped(RegExp(r'\[\[QS:(\d{1,3}):(\d{1,3})\]\]'), (m) {
      final s = int.tryParse(m.group(1)!) ?? 0;
      final a = int.tryParse(m.group(2)!) ?? 0;
      if (s < 1 || s > 114 || a < 1 || a > QuranMetadata.getAyahCount(s)) {
        return '';
      }
      final name = QuranMetadata.getSurahNameEnglish(s);
      return 'QS. $name ($s):$a';
    });
  }

  List<String> _buildSmartFollowUps({
    required List<TafsirVerseCard> cards,
    required MoodCompanionEntry? mood,
    required AiChatPersonaMode persona,
    required bool wantsTajwid,
    required bool wantsKultum,
    required bool isId,
  }) {
    if (mood != null && (persona == AiChatPersonaMode.doaDzikir)) {
      return isId ? mood.followUpsId : mood.followUpsEn;
    }
    if (cards.isEmpty) return const [];
    final primary = cards.first;
    final ref = '${primary.surahNameEn} ${primary.surah}:${primary.ayah}';

    final suggestions = <String>[];
    if (isId) {
      if (primary.asbabunNuzul != null) {
        suggestions.add('Asbabun Nuzul $ref');
      } else {
        suggestions.add('Tafsir mendalam Ibnu Katsir $ref');
      }
      if (!wantsTajwid) {
        suggestions.add('Cek hukum tajwid & Latin $ref');
      } else {
        suggestions.add('Pelajaran tadabbur dari $ref');
      }
      if (!wantsKultum) {
        suggestions.add('Buatkan kultum 5 menit dari $ref');
      } else {
        suggestions.add('Apa doa yang berkaitan dengan $ref?');
      }
    } else {
      if (primary.asbabunNuzul != null) {
        suggestions.add('Revelation context of $ref');
      } else {
        suggestions.add('Deep Ibn Kathir tafsir of $ref');
      }
      if (!wantsTajwid) {
        suggestions.add('Tajweed & transliteration of $ref');
      } else {
        suggestions.add('Daily tadabbur lessons from $ref');
      }
      if (!wantsKultum) {
        suggestions.add('Create a 5-min talk outline for $ref');
      } else {
        suggestions.add('Authentic dua related to $ref');
      }
    }
    return suggestions.take(3).toList();
  }

  String _buildDeterministicTajwidResponse(TafsirVerseCard card, bool isId) {
    final sb = StringBuffer();
    if (isId) {
      sb.writeln(
          '### Analisis Tajwid & Latin — ${card.displayRef}');
      sb.writeln();
      if (card.tajwidRules.isEmpty) {
        sb.writeln(
            '• Baca sesuai harakat dan panjang pendek huruf pada Mushaf resmi.');
      } else {
        for (final r in card.tajwidRules) {
          sb.writeln('• **${r.titleId}:** ${r.explanationId}');
        }
      }
      if (card.latinTransliteration != null &&
          card.latinTransliteration!.isNotEmpty) {
        sb.writeln('\n**Panduan Latin:** ${card.latinTransliteration}');
      }
    } else {
      sb.writeln(
          '### Tajweed & Transliteration — ${card.displayRef}');
      sb.writeln();
      for (final r in card.tajwidRules) {
        sb.writeln('• **${r.titleEn}:** ${r.explanationId}');
      }
      if (card.latinTransliteration != null &&
          card.latinTransliteration!.isNotEmpty) {
        sb.writeln('\n**Transliteration:** ${card.latinTransliteration}');
      }
    }
    return sb.toString().trim();
  }

  String _buildOfflineVerifiedResponse({
    required List<TafsirVerseCard> cards,
    required List<QuranThematicTopic> matchedTopics,
    required TafsirDepthMode depth,
    required bool isId,
  }) {
    final sb = StringBuffer();

    if (matchedTopics.isNotEmpty) {
      final topic = matchedTopics.first;
      sb.writeln('### ${isId ? topic.titleId : topic.titleEn}');
      sb.writeln();
      sb.writeln(isId ? topic.summaryId : topic.summaryEn);
      sb.writeln();
      sb.writeln(isId
          ? 'Ketuk **Putar Audio**, **Hafalkan**, atau **Lihat Tafsir Asli** pada kartu ayat di bawah:'
          : 'Tap **Play Audio**, **Memorize**, or **View Raw Tafsir** on any verified verse card below:');
      return sb.toString().trim();
    }

    final primary = cards.first;
    final rawTafsir = primary.tafsirKemenag?.isNotEmpty == true
        ? primary.tafsirKemenag!
        : (primary.tafsirIbnKathir ?? '');

    if (rawTafsir.isNotEmpty) {
      final excerpt = _extractCleanSummary(
        rawTafsir,
        maxChars: depth == TafsirDepthMode.mendalam ? 950 : 440,
      );
      if (isId) {
        final modeTitle = switch (depth) {
          TafsirDepthMode.wajiz => 'Ringkasan Tafsir',
          TafsirDepthMode.mendalam => 'Penjelasan Tafsir Mendalam',
          TafsirDepthMode.tadabbur => 'Tadabbur & Pokok Kandungan',
        };
        sb.writeln('### $modeTitle — ${primary.displayRef}');
        sb.writeln();
        sb.writeln(excerpt);
        if (primary.asbabunNuzul != null) {
          sb.writeln();
          sb.writeln('**Konteks Turunnya Ayat:** ${primary.asbabunNuzul}');
        }
        if (depth == TafsirDepthMode.tadabbur && primary.tajwidRules.isNotEmpty) {
          sb.writeln();
          sb.writeln(
              '**Hukum Tajwid utama:** ${primary.tajwidRules.map((r) => r.titleId).join(', ')}.');
        }
      } else {
        sb.writeln('### Authentic Tafsir — ${primary.displayRef}');
        sb.writeln();
        sb.writeln(excerpt);
      }
      return sb.toString().trim();
    }

    if (isId) {
      sb.writeln('### Rujukan Mushaf Resmi — ${primary.displayRef}');
      if (primary.translation.isNotEmpty) {
        sb.writeln();
        sb.writeln('**Terjemahan:** "${primary.translation}"');
      }
      if (primary.asbabunNuzul != null) {
        sb.writeln();
        sb.writeln('**Asbabun Nuzul:** ${primary.asbabunNuzul}');
      }
      if (primary.tajwidRules.isNotEmpty) {
        sb.writeln();
        sb.writeln(
            '**Hukum Tajwid utama:** ${primary.tajwidRules.map((r) => r.titleId).join(', ')}.');
      }
      sb.writeln();
      sb.writeln(
          'Naskah Tafsir Kemenag RI untuk surah ini akan otomatis tersimpan offline begitu tersambung ke internet sekali saja.');
    } else {
      sb.writeln('### Verified Mushaf Reference — ${primary.displayRef}');
      if (primary.translation.isNotEmpty) {
        sb.writeln();
        sb.writeln('**Translation:** "${primary.translation}"');
      }
      sb.writeln();
      sb.writeln(
          'Connect once to cache full authentic Tafsir for this Surah offline.');
    }
    return sb.toString().trim();
  }

  static String _extractCleanSummary(String text, {required int maxChars}) {
    final cleaned = text.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (cleaned.length <= maxChars) return cleaned;
    final cut = cleaned.substring(0, maxChars);
    final lastPeriod = cut.lastIndexOf('.');
    if (lastPeriod > maxChars * 0.55) {
      return cut.substring(0, lastPeriod + 1);
    }
    return '$cut…';
  }

  List<String> _collectSources(
    List<TafsirVerseCard> cards,
    List<RelatedHadithCard> hadiths,
    List<AuthenticDuaCard> duas,
    bool wantsTajwid,
    bool hasFiqih,
    bool isId,
  ) {
    final set = <String>{'Mushaf Utsmani Resmi'};
    if (cards.any((c) => c.translation.isNotEmpty)) {
      set.add(isId ? 'Terjemahan Kemenag RI' : 'Official Quran Translation');
    }
    if (cards.any((c) => c.tafsirKemenag?.isNotEmpty == true)) {
      set.add('Tafsir Kemenag RI');
    }
    if (cards.any((c) => c.tafsirIbnKathir?.isNotEmpty == true)) {
      set.add('Tafsir Ibnu Katsir');
    }
    if (cards.any((c) => c.tafsirSecondary?.isNotEmpty == true)) {
      set.add('Tafsir Al-Muyassar');
    }
    if (cards.any((c) => c.asbabunNuzul?.isNotEmpty == true)) {
      set.add('Asbabun Nuzul');
    }
    if (duas.isNotEmpty) {
      set.add('Hisnul Muslim & Sunnah');
    }
    if (hasFiqih) {
      set.add('Ringkasan Fiqih 4 Mazhab');
    }
    if (hadiths.isNotEmpty) {
      final hasOnlySahihain = hadiths.every((h) => h.isSahihain);
      set.add(hasOnlySahihain
          ? 'Hadits Shahih Bukhari & Muslim'
          : '${hadiths.map((h) => h.bookName).toSet().join(' & ')} (hadith-api)');
    }
    if (wantsTajwid) {
      set.add('Analisis Tajwid Lokal');
    }
    return set.toList();
  }

  String _buildCacheKey({
    required String question,
    required List<TafsirVerseCard> cards,
    required TafsirDepthMode depth,
    required AiChatPersonaMode persona,
    required bool isId,
  }) {
    final refs = cards.map((c) => c.referenceKey).join(',');
    final qNorm = question.toLowerCase().replaceAll(RegExp(r'\s+'), ' ').trim();
    return '${isId ? 'id' : 'en'}|${persona.name}|${depth.name}|$refs|$qNorm';
  }

  static String _buildSessionTitle(String firstQuery) {
    final cleaned = firstQuery.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (cleaned.isEmpty) return 'Kajian Baru';
    if (cleaned.length <= 42) return cleaned;
    return '${cleaned.substring(0, 41)}…';
  }

  void _syncActiveSessionMessages(
    List<TafsirChatMessage> msgs, {
    bool resetTitle = false,
  }) {
    final sessions = List<TafsirChatSession>.from(sessionsNotifier.value);
    if (sessions.isEmpty) return;
    final idx = sessions.indexWhere((s) => s.id == activeSessionIdNotifier.value);
    if (idx < 0) return;

    final existing = sessions[idx];
    String title = existing.title;
    if (resetTitle) {
      title = AppState.instance.isEnglish ? 'New Study' : 'Kajian Baru';
    } else if (existing.messages.isEmpty && msgs.isNotEmpty) {
      final firstUser = msgs.firstWhere(
        (m) => m.isUser,
        orElse: () => msgs.first,
      );
      title = _buildSessionTitle(firstUser.text);
    }

    final updated = existing.copyWith(
      title: title,
      updatedAt: DateTime.now(),
      messages: msgs,
    );
    sessions.removeAt(idx);
    sessions.insert(0, updated);
    sessionsNotifier.value = sessions;
  }

  void _appendMessage(TafsirChatMessage msg) {
    final prevList = messagesNotifier.value;
    final next = List<TafsirChatMessage>.from(prevList)..add(msg);
    if (next.length > 50) {
      next.removeRange(0, next.length - 50);
    }
    messagesNotifier.value = next;
    _syncActiveSessionMessages(next);
    unawaited(_persistSessions());

    if (!msg.isUser && TvCastService.instance.isConnected) {
      String question = '';
      for (int i = prevList.length - 1; i >= 0; i--) {
        if (prevList[i].isUser) {
          question = prevList[i].text;
          break;
        }
      }
      TvCastService.instance.broadcastTafsirChat(
        question: question,
        reply: msg,
      );
    }
  }

  Future<void> _persistSessions() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final encoded = jsonEncode(
        sessionsNotifier.value.map((s) => s.toJson()).toList(),
      );
      await prefs.setString(_sessionsPrefKey, encoded);
    } catch (_) {}
  }

  Future<void> _persistBookmarks() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final encoded = jsonEncode(
        bookmarkedMessagesNotifier.value.map((m) => m.toJson()).toList(),
      );
      await prefs.setString(_bookmarksPrefKey, encoded);
    } catch (_) {}
  }

  Future<void> _persistRagCache() async {
    try {
      while (_ragCache.length > 50) {
        _ragCache.remove(_ragCache.keys.first);
      }
      final prefs = await SharedPreferences.getInstance();
      final map = <String, dynamic>{};
      for (final e in _ragCache.entries) {
        map[e.key] = e.value.toJson();
      }
      await prefs.setString(_ragCachePrefKey, jsonEncode(map));
    } catch (_) {}
  }
}

class _CachedRagEntry {
  final String answer;
  final int savedAtMs;

  const _CachedRagEntry({required this.answer, required this.savedAtMs});

  Map<String, dynamic> toJson() => {'answer': answer, 'savedAtMs': savedAtMs};

  factory _CachedRagEntry.fromJson(Map<String, dynamic> j) => _CachedRagEntry(
        answer: j['answer']?.toString() ?? '',
        savedAtMs: (j['savedAtMs'] as num?)?.toInt() ?? 0,
      );
}
