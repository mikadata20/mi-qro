import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'app_state.dart';
import 'highlighting_controller.dart';
import 'mushaf_study_lens_service.dart';
import 'quran_translation_service.dart';
import 'related_hadith_service.dart';
import 'tv_cast_service.dart';
import 'voice_surah_command_service.dart';

/// Depth level for Tafsir explanations.
enum TafsirDepthMode {
  wajiz, // Ringkas & mudah dipahami
  mendalam, // Tafsir Kemenag Tahlili + Ibnu Katsir
  tadabbur, // Pelajaran hidup, refleksi & tajwid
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
  final List<String> sources;
  final TafsirAnswerOrigin origin;
  final bool hasFatwaGuardrail;
  final bool showTajwidDetails;
  final DateTime timestamp;

  const TafsirChatMessage({
    required this.id,
    required this.isUser,
    required this.text,
    this.verses = const [],
    this.hadiths = const [],
    this.sources = const [],
    this.origin = TafsirAnswerOrigin.offlineVerified,
    this.hasFatwaGuardrail = false,
    this.showTajwidDetails = false,
    required this.timestamp,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'isUser': isUser,
        'text': text,
        'verses': verses.map((v) => v.toJson()).toList(),
        'hadiths': hadiths.map((h) => h.toJson()).toList(),
        'sources': sources,
        'origin': origin.name,
        'hasFatwaGuardrail': hasFatwaGuardrail,
        'showTajwidDetails': showTajwidDetails,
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
        sources: (j['sources'] as List?)?.map((e) => e.toString()).toList() ??
            const [],
        origin: TafsirAnswerOrigin.values.firstWhere(
          (o) => o.name == j['origin'],
          orElse: () => TafsirAnswerOrigin.offlineVerified,
        ),
        hasFatwaGuardrail: j['hasFatwaGuardrail'] == true,
        showTajwidDetails: j['showTajwidDetails'] == true,
        timestamp: DateTime.fromMillisecondsSinceEpoch(
          (j['timestamp'] as num?)?.toInt() ??
              DateTime.now().millisecondsSinceEpoch,
        ),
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

/// Hybrid Offline-First + Online Strict RAG Quran & Tafsir Chatbot Service.
///
/// Anti-Hallucination & Syariat Architecture:
/// 1. 0% AI-generated Arabic text: every cited verse is fetched directly from local
///    verified Mushaf (`QuranRepository`) + official Kemenag RI / Quran.com translation.
/// 2. Works 100% OFFLINE via curated authentic thematic index, cached Kemenag/Ibn Kathir
///    tafsir, and deterministic Tajweed analyzer (`MushafTajwidAndLatinAnalyzer`).
/// 3. Automatically enhances explanations via Strict Closed-Book RAG (`api/quran-chat`)
///    when online & an LLM key is configured on Vercel, then caches locally for offline reuse.
/// 4. Enforces Anti-Fatwa & Adab "La Adri" (Wallahu a'lam) guardrails.
class QuranTafsirChatService {
  QuranTafsirChatService._();

  static final QuranTafsirChatService instance = QuranTafsirChatService._();

  static const String _historyPrefKey = 'quran_tafsir_chat_history_v1';
  static const String _ragCachePrefKey = 'quran_tafsir_rag_cache_v1';
  static const String _apiEndpoint = 'https://mi-qro.vercel.app/api/quran-chat';

  final ValueNotifier<List<TafsirChatMessage>> messagesNotifier =
      ValueNotifier<List<TafsirChatMessage>>(const []);

  final Map<String, _CachedRagEntry> _ragCache = {};
  bool _initialized = false;

  Future<void> ensureInitialized() async {
    if (_initialized) return;
    _initialized = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final rawHist = prefs.getString(_historyPrefKey);
      if (rawHist != null && rawHist.isNotEmpty) {
        final decoded = jsonDecode(rawHist) as List?;
        if (decoded != null) {
          messagesNotifier.value = decoded
              .whereType<Map>()
              .map((m) =>
                  TafsirChatMessage.fromJson(Map<String, dynamic>.from(m)))
              .toList();
        }
      }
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
    }
  }

  Future<void> clearHistory() async {
    messagesNotifier.value = const [];
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_historyPrefKey);
    } catch (_) {}
  }

  /// Detects if a query asks for personal fatwa / complex fiqh rulings / sensitive
  /// sectarian judgments so the Anti-Fatwa & Adab guardrail is always activated.
  static bool isFatwaOrSensitiveQuery(String raw) {
    final lower = raw.toLowerCase();
    return RegExp(
      r'\b(fatwa|talak|cerai|waris|warisan|nikah siri|poligami|bidah|bid.ah|kafir|murtad|sesat|halal atau haram|haram atau halal|bolehkah saya|apakah boleh|hukumnya|hukum islam tentang|mazhab mana|siapa yang benar|bank konvensional|kredit rumah|kpr|asuransi|crypto|saham|trading|vaksin|tato|musik)\b',
    ).hasMatch(lower);
  }

  /// Detects if user is asking for Tajweed rules or Latin pronunciation of a verse.
  static bool isTajwidQuery(String raw) {
    final lower = raw.toLowerCase();
    return RegExp(
      r'\b(tajwid|tajweed|hukum bacaan|cara baca|bacaan|ghunnah|ikhfa|idgham|iqlab|qalqalah|mad|latin|transliterasi|makhraj)\b',
    ).hasMatch(lower);
  }

  /// Extracts explicit Surah & Ayah reference from a natural language sentence
  /// (e.g., "tolong jelaskan Al-Mulk ayat 6" or "apa makna QS 2:255?").
  static (int surah, int ayah)? extractVerseReference(String raw) {
    // 1. Direct numeric notation anywhere in sentence: "2:255", "QS 67:6", "QS. 18 : 10"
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

    // 2. Try VoiceSurahCommandParser on cleaned query & sub-phrases
    final direct = VoiceSurahCommandParser.parse(raw);
    if (direct != null && direct.kind == VoiceJumpKind.ayah) {
      return (direct.surah, direct.ayah);
    }

    // Strip conversational Indonesian/English prefixes so "jelaskan tafsir al mulk ayat 6" parses cleanly
    final stripped = raw
        .toLowerCase()
        .replaceAll(
          RegExp(
            r'\b(tolong|coba|jelaskan|jelasin|terangkan|apa|makna|arti|tafsir|tafsirnya|maksud|kandungan|isi|pelajaran|tadabbur|asbabun nuzul|tajwid|hukum bacaan|dari|tentang|mengenai|pada|di|dalam|explain|what|is|the|meaning|of|about|verse)\b',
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

  /// Main entry point: answers a user's Quran / Tafsir question using the
  /// Hybrid Offline-First + Strict Closed-Book RAG pipeline.
  Future<TafsirChatMessage> askQuestion(
    String rawQuestion, {
    int? contextSurah,
    int? contextAyah,
    TafsirDepthMode depth = TafsirDepthMode.wajiz,
    bool allowOnlineRag = true,
  }) async {
    await ensureInitialized();
    final question = rawQuestion.trim();
    final bool isId = !AppState.instance.isEnglish;

    final userMsg = TafsirChatMessage(
      id: 'u_${DateTime.now().microsecondsSinceEpoch}',
      isUser: true,
      text: question,
      timestamp: DateTime.now(),
    );
    _appendMessage(userMsg);

    final bool fatwaSensitive = isFatwaOrSensitiveQuery(question);
    final bool wantsTajwid = isTajwidQuery(question);
    final explicitHadithRef =
        RelatedHadithService.parseExplicitHadithRef(question);
    final bool isExplicitHadith =
        RelatedHadithService.isExplicitHadithQuery(question);

    // ── STEP 1: Resolve Grounded Verses (Verified Surah:Ayah targets) ──
    final List<(int surah, int ayah)> targetRefs = [];
    final Set<String> seenRefs = {};
    void addRef(int s, int a) {
      if (s < 1 || s > 114) return;
      final maxA = QuranMetadata.getAyahCount(s);
      final clampedA = a.clamp(1, maxA);
      final k = '$s:$clampedA';
      if (seenRefs.add(k)) targetRefs.add((s, clampedA));
    }

    // 1a. Explicit Surah:Ayah mentioned in user question (skip if explicit Hadith ref like "HR. Bukhari 1")
    final explicitRef =
        explicitHadithRef == null ? extractVerseReference(question) : null;
    if (explicitRef != null) {
      addRef(explicitRef.$1, explicitRef.$2);
    }

    // 1b. Contextual ayah ("ayat ini", "tafsirnya", "tajwid", "ringkas", "mendalam", "tadabbur")
    final bool refersToContext = explicitHadithRef == null &&
        contextSurah != null &&
        contextAyah != null &&
        (explicitRef == null) &&
        RegExp(
          r'\b(ayat ini|surat ini|surah ini|ini|ringkas|wajiz|mendalam|ibnu katsir|tadabbur|pelajaran|tajwid|latin|asbabun|jelaskan|maknanya|tafsirnya|this verse|this ayah)\b',
          caseSensitive: false,
        ).hasMatch(question);

    if (refersToContext) {
      addRef(contextSurah, contextAyah);
    }

    // 1c. Offline Curated Authentic Thematic Catalog match
    final matchedTopics = explicitHadithRef == null
        ? QuranThematicCatalog.matchTopics(question, limit: 2)
        : const <QuranThematicTopic>[];
    if (targetRefs.isEmpty && matchedTopics.isNotEmpty) {
      for (final ref in matchedTopics.first.verses.take(3)) {
        addRef(ref.$1, ref.$2);
      }
    }

    // 1d. Full-text Quran translation search (offline cached surahs + online Kemenag index)
    if (targetRefs.isEmpty && !isExplicitHadith) {
      final cleanSearch = question
          .toLowerCase()
          .replaceAll(
            RegExp(
              r'\b(apa|bagaimana|tolong|cari|carikan|ayat|tentang|mengenai|yang|membahas|dalam|alquran|quran|jelaskan|tafsir|menurut|islam|di|dan|atau|untuk|saat|ketika)\b',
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

    // 1e. Fallback to active Mushaf context if user asked a short generic question
    if (targetRefs.isEmpty &&
        !isExplicitHadith &&
        contextSurah != null &&
        contextAyah != null &&
        question.split(' ').length <= 4) {
      addRef(contextSurah, contextAyah);
    }

    // ── STEP 2: Hydrate Authentic Verified Verse Cards + Related Shahih Hadiths ──
    final List<TafsirVerseCard> cards = [];
    for (final (s, a) in targetRefs.take(3)) {
      cards.add(await _hydrateVerifiedVerseCard(
        s,
        a,
        fetchIbnKathir: depth == TafsirDepthMode.mendalam || !isId,
      ));
    }

    final List<RelatedHadithCard> relatedHadiths =
        await RelatedHadithService.instance.findRelatedHadiths(
      query: question,
      verses: targetRefs,
      topicIds: matchedTopics.map((t) => t.id).toList(),
      allowOnlineSearch: allowOnlineRag,
      limit: 2,
    );

    // ── STEP 2b: Pure Hadith Lookup (e.g. "HR. Bukhari 1" or "hadits tentang niat") ──
    if (cards.isEmpty && relatedHadiths.isNotEmpty) {
      final bookNames = relatedHadiths.map((h) => h.bookName).toSet().join(' & ');
      final hadithOnlyMsg = TafsirChatMessage(
        id: 'a_${DateTime.now().microsecondsSinceEpoch}',
        isUser: false,
        text: isId
            ? 'Berikut rujukan hadits asli ($bookNames) dari dataset gadingnst/hadith-api — ditampilkan apa adanya tanpa karangan AI:'
            : 'Here is the authentic narration ($bookNames) fetched verbatim from the gadingnst/hadith-api dataset:',
        hadiths: relatedHadiths,
        sources: ['$bookNames (gadingnst/hadith-api)'],
        origin: TafsirAnswerOrigin.offlineVerified,
        hasFatwaGuardrail: fatwaSensitive,
        timestamp: DateTime.now(),
      );
      _appendMessage(hadithOnlyMsg);
      return hadithOnlyMsg;
    }

    // ── STEP 3: If no grounded verse or hadith matched -> Adab "La Adri" (Wallahu a'lam) ──
    if (cards.isEmpty) {
      final noMatchMsg = TafsirChatMessage(
        id: 'a_${DateTime.now().microsecondsSinceEpoch}',
        isUser: false,
        text: isId
            ? 'Wallahu a\'lam, saya belum menemukan ayat, tafsir, atau hadits rujukan yang tepat untuk pertanyaan tersebut.\n\nAgar bebas halusinasi, asisten ini hanya menjawab berdasarkan Mushaf resmi, kitab tafsir mu\'tabar, dan Hadits Shahih Bukhari/Muslim. Coba sebutkan nama surah & ayat (mis. "Al-Mulk ayat 6", "Ayat Kursi"), nomor hadits (mis. "HR. Bukhari 1"), atau tema seperti "sabar", "rezeki", "orang tua", atau "doa".'
            : 'Wallahu a\'lam, I could not find a verified Quran verse, tafsir, or authentic hadith reference matching that question.\n\nTo guarantee zero hallucination, try naming a Surah & Ayah (e.g. "Al-Mulk 6", "Ayat Kursi"), a hadith number (e.g. "HR. Bukhari 1"), or a theme like "patience", "parents", or "gratitude".',
        sources: const ['Prinsip Adab Ilmu (La Adri)'],
        origin: TafsirAnswerOrigin.offlineVerified,
        hasFatwaGuardrail: fatwaSensitive,
        timestamp: DateTime.now(),
      );
      _appendMessage(noMatchMsg);
      return noMatchMsg;
    }

    // ── STEP 4: Build Sources List & Check Local Offline Cache ──
    final List<String> sources =
        _collectSources(cards, relatedHadiths, wantsTajwid, isId);
    final cacheKey = _buildCacheKey(
      question: question,
      cards: cards,
      depth: depth,
      isId: isId,
    );

    // For pure Tajweed queries, 100% deterministic offline analyzer is superior to any LLM!
    if (wantsTajwid && cards.isNotEmpty) {
      final tajwidAnswer = _buildDeterministicTajwidResponse(cards.first, isId);
      final msg = TafsirChatMessage(
        id: 'a_${DateTime.now().microsecondsSinceEpoch}',
        isUser: false,
        text: tajwidAnswer,
        verses: cards,
        hadiths: relatedHadiths,
        sources: sources,
        origin: TafsirAnswerOrigin.offlineVerified,
        hasFatwaGuardrail: fatwaSensitive,
        showTajwidDetails: true,
        timestamp: DateTime.now(),
      );
      _appendMessage(msg);
      return msg;
    }

    // Replay cached Online Strict RAG response instantly even when offline!
    final cachedRag = _ragCache[cacheKey];
    if (cachedRag != null) {
      final msg = TafsirChatMessage(
        id: 'a_${DateTime.now().microsecondsSinceEpoch}',
        isUser: false,
        text: cachedRag.answer,
        verses: cards,
        hadiths: relatedHadiths,
        sources: sources,
        origin: TafsirAnswerOrigin.cachedOffline,
        hasFatwaGuardrail: fatwaSensitive,
        showTajwidDetails: depth == TafsirDepthMode.tadabbur,
        timestamp: DateTime.now(),
      );
      _appendMessage(msg);
      return msg;
    }

    // ── STEP 5: Try Online Strict Closed-Book RAG (if allowed & online) ──
    if (allowOnlineRag &&
        cards.any((c) =>
            (c.tafsirKemenag?.isNotEmpty ?? false) ||
            (c.tafsirIbnKathir?.isNotEmpty ?? false) ||
            c.translation.isNotEmpty)) {
      final ragAnswer = await _tryOnlineStrictRag(
        question: question,
        cards: cards,
        depth: depth,
        isId: isId,
        fatwaSensitive: fatwaSensitive,
      );
      if (ragAnswer != null && ragAnswer.isNotEmpty) {
        _ragCache[cacheKey] = _CachedRagEntry(
          answer: ragAnswer,
          savedAtMs: DateTime.now().millisecondsSinceEpoch,
        );
        unawaited(_persistRagCache());

        final msg = TafsirChatMessage(
          id: 'a_${DateTime.now().microsecondsSinceEpoch}',
          isUser: false,
          text: ragAnswer,
          verses: cards,
          hadiths: relatedHadiths,
          sources: sources,
          origin: TafsirAnswerOrigin.onlineStrictRag,
          hasFatwaGuardrail: fatwaSensitive,
          showTajwidDetails: depth == TafsirDepthMode.tadabbur,
          timestamp: DateTime.now(),
        );
        _appendMessage(msg);
        return msg;
      }
    }

    // ── STEP 6: Seamless 100% Offline-First Verified Tafsir Response (0% Hallucination) ──
    final offlineText = _buildOfflineVerifiedResponse(
      cards: cards,
      matchedTopics: matchedTopics,
      depth: depth,
      isId: isId,
    );
    final offlineMsg = TafsirChatMessage(
      id: 'a_${DateTime.now().microsecondsSinceEpoch}',
      isUser: false,
      text: offlineText,
      verses: cards,
      hadiths: relatedHadiths,
      sources: sources,
      origin: TafsirAnswerOrigin.offlineVerified,
      hasFatwaGuardrail: fatwaSensitive,
      showTajwidDetails: depth == TafsirDepthMode.tadabbur,
      timestamp: DateTime.now(),
    );
    _appendMessage(offlineMsg);
    return offlineMsg;
  }

  /// Hydrates a verse card strictly from local Mushaf + official translation/tafsir + offline Tajweed.
  Future<TafsirVerseCard> _hydrateVerifiedVerseCard(
    int surah,
    int ayah, {
    bool fetchIbnKathir = false,
  }) async {
    final repo = AppState.instance.highlightingController?.repository;
    final verse = repo?.getVerse(surah, ayah);
    final arabicWords = verse?.uthmaniWords ?? const <String>[];
    final arabicText = arabicWords.join(' ');

    // Deterministic offline Tajweed & Latin transliteration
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

    // Translation & Tafsir (memory/disk cache first -> online fetch -> offline graceful fallback)
    final transSvc = QuranTranslationService.instance;
    String? translation = transSvc.getCachedTranslation(surah, ayah);
    String? tafsirKemenag;
    String? tafsirIbnKathir;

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
      ];
      final res = await Future.wait(futures);
      translation = res[0];
      tafsirKemenag = res[1];
      if (fetchIbnKathir && res.length > 2) {
        tafsirIbnKathir = res[2];
      }
    } catch (_) {}

    return TafsirVerseCard(
      surah: surah,
      ayah: ayah,
      surahNameEn: QuranMetadata.getSurahNameEnglish(surah),
      surahNameAr: QuranMetadata.getSurahNameArabic(surah),
      arabicText: arabicText,
      translation: translation ?? '',
      tafsirKemenag: tafsirKemenag,
      tafsirIbnKathir: tafsirIbnKathir,
      latinTransliteration: latin,
      tajwidRules: uniqueRules,
    );
  }

  Future<String?> _tryOnlineStrictRag({
    required String question,
    required List<TafsirVerseCard> cards,
    required TafsirDepthMode depth,
    required bool isId,
    required bool fatwaSensitive,
  }) async {
    try {
      final payload = {
        'question': question,
        'language': isId ? 'id' : 'en',
        'depth': depth.name,
        'isFatwaSensitive': fatwaSensitive,
        'sources': cards
            .map((c) => {
                  'surah': c.surah,
                  'ayah': c.ayah,
                  'surahName': c.surahNameEn,
                  'translation': c.translation,
                  'tafsirKemenag': c.tafsirKemenag ?? '',
                  'tafsirIbnKathir': c.tafsirIbnKathir ?? '',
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

      // Replace [[QS:s:a]] tags in prose with human-readable verified Surah:Ayah labels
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

  String _buildDeterministicTajwidResponse(TafsirVerseCard card, bool isId) {
    final sb = StringBuffer();
    if (isId) {
      sb.writeln(
          'Analisis hukum tajwid & bacaan Latin untuk ${card.displayRef} (100% lokal, tanpa AI):');
      if (card.tajwidRules.isEmpty) {
        sb.writeln(
            '• Baca sesuai harakat dan panjang pendek huruf pada Mushaf.');
      } else {
        for (final r in card.tajwidRules) {
          sb.writeln('• ${r.titleId}: ${r.explanationId}');
        }
      }
      if (card.latinTransliteration != null &&
          card.latinTransliteration!.isNotEmpty) {
        sb.writeln('\nPanduan Latin: ${card.latinTransliteration}');
      }
    } else {
      sb.writeln(
          'Deterministic Tajweed & transliteration breakdown for ${card.displayRef} (100% offline):');
      for (final r in card.tajwidRules) {
        sb.writeln('• ${r.titleEn}: ${r.explanationId}');
      }
      if (card.latinTransliteration != null &&
          card.latinTransliteration!.isNotEmpty) {
        sb.writeln('\nTransliteration: ${card.latinTransliteration}');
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
      sb.writeln(isId ? topic.titleId : topic.titleEn);
      sb.writeln();
      sb.writeln(isId ? topic.summaryId : topic.summaryEn);
      sb.writeln();
      sb.writeln(isId
          ? 'Berikut ayat rujukan resmi beserta tafsir aslinya di bawah ini — ketuk "Lihat Tafsir Asli" atau "Buka di Mushaf":'
          : 'Here are the verified verses and authentic tafsir references below:');
      return sb.toString().trim();
    }

    final primary = cards.first;
    final rawTafsir = primary.tafsirKemenag?.isNotEmpty == true
        ? primary.tafsirKemenag!
        : (primary.tafsirIbnKathir ?? '');

    if (rawTafsir.isNotEmpty) {
      final excerpt = _extractCleanSummary(
        rawTafsir,
        maxChars: depth == TafsirDepthMode.mendalam ? 950 : 420,
      );
      if (isId) {
        final modeTitle = switch (depth) {
          TafsirDepthMode.wajiz => 'Ringkasan Tafsir',
          TafsirDepthMode.mendalam => 'Penjelasan Tafsir Mendalam',
          TafsirDepthMode.tadabbur => 'Tadabbur & Pokok Kandungan',
        };
        sb.writeln('$modeTitle — ${primary.displayRef}:');
        sb.writeln();
        sb.writeln(excerpt);
        if (depth == TafsirDepthMode.tadabbur && primary.tajwidRules.isNotEmpty) {
          sb.writeln();
          sb.writeln(
              'Hukum Tajwid yang terdeteksi: ${primary.tajwidRules.map((r) => r.titleId).join(', ')}.');
        }
      } else {
        sb.writeln('Authentic Tafsir — ${primary.displayRef}:');
        sb.writeln();
        sb.writeln(excerpt);
      }
      return sb.toString().trim();
    }

    // Completely offline & Surah tafsir not yet cached on disk -> still shows verified Mushaf + translation + tajwid!
    if (isId) {
      sb.writeln('Rujukan Mushaf Resmi — ${primary.displayRef}');
      if (primary.translation.isNotEmpty) {
        sb.writeln();
        sb.writeln('Terjemahan: "${primary.translation}"');
      }
      if (primary.tajwidRules.isNotEmpty) {
        sb.writeln();
        sb.writeln(
            'Hukum Tajwid utama: ${primary.tajwidRules.map((r) => r.titleId).join(', ')}.');
      }
      sb.writeln();
      sb.writeln(
          'Naskah Tafsir Kemenag RI untuk surah ini akan otomatis tersimpan offline begitu tersambung ke internet sekali saja.');
    } else {
      sb.writeln('Verified Mushaf Reference — ${primary.displayRef}');
      if (primary.translation.isNotEmpty) {
        sb.writeln();
        sb.writeln('Translation: "${primary.translation}"');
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
    bool wantsTajwid,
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
    if (hadiths.isNotEmpty) {
      final hasOnlySahihain = hadiths.every((h) => h.isSahihain);
      set.add(hasOnlySahihain
          ? 'Hadits Shahih Bukhari & Muslim (hadith-api)'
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
    required bool isId,
  }) {
    final refs = cards.map((c) => c.referenceKey).join(',');
    final qNorm = question.toLowerCase().replaceAll(RegExp(r'\s+'), ' ').trim();
    return '${isId ? 'id' : 'en'}|${depth.name}|$refs|$qNorm';
  }

  void _appendMessage(TafsirChatMessage msg) {
    final prevList = messagesNotifier.value;
    final next = List<TafsirChatMessage>.from(prevList)..add(msg);
    // Keep last 40 messages locally so storage stays compact & instant
    if (next.length > 40) {
      next.removeRange(0, next.length - 40);
    }
    messagesNotifier.value = next;
    unawaited(_persistHistory());

    // Mirror grounded assistant Tafsir & Hadith replies onto connected TV Cast screen!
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

  Future<void> _persistHistory() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final encoded = jsonEncode(
        messagesNotifier.value.map((m) => m.toJson()).toList(),
      );
      await prefs.setString(_historyPrefKey, encoded);
    } catch (_) {}
  }

  Future<void> _persistRagCache() async {
    try {
      // Cap cache to 50 entries (FIFO)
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
