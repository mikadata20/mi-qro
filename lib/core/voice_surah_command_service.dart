import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';

import 'highlighting_controller.dart';
import '../mushaf/mushaf_provider.dart';
import 'voice_surah_command_stub.dart'
    if (dart.library.js_interop) 'voice_surah_command_web.dart';

enum VoiceJumpKind { ayah, page, juz }

/// Parsed destination from a spoken or typed Surah/Ayah/Page/Juz command.
class VoiceJumpTarget {
  final VoiceJumpKind kind;
  final int surah;
  final int ayah;
  final int? page;
  final int? juz;
  final double confidence;
  final String rawTranscript;
  final bool ayahExplicit;

  const VoiceJumpTarget({
    required this.kind,
    required this.surah,
    required this.ayah,
    this.page,
    this.juz,
    required this.confidence,
    required this.rawTranscript,
    this.ayahExplicit = true,
  });

  String get surahNameEn => QuranMetadata.getSurahNameEnglish(surah);
  String get surahNameAr => QuranMetadata.getSurahNameArabic(surah);

  String displayLabel({required bool isIndonesian}) {
    switch (kind) {
      case VoiceJumpKind.page:
        return isIndonesian
            ? 'Halaman $page ($surahNameEn : $ayah)'
            : 'Page $page ($surahNameEn : $ayah)';
      case VoiceJumpKind.juz:
        return isIndonesian
            ? 'Juz $juz • $surahNameEn : $ayah'
            : 'Juz $juz • $surahNameEn : $ayah';
      case VoiceJumpKind.ayah:
        return isIndonesian
            ? '$surahNameEn • Ayat $ayah'
            : '$surahNameEn • Ayah $ayah';
    }
  }
}

/// Pure-Dart fuzzy parser for spoken Indonesian, English, and Arabic-transliterated
/// Quran navigation commands:
/// - "Al-Baqarah ayat 255", "Baqoroh dua ratus lima puluh lima", "Ayat Kursi"
/// - "Yasin ayat 12", "Al-Mulk 5", "Surat Al-Kahfi"
/// - "Halaman 562", "Juz 30", "Juz Amma"
class VoiceSurahCommandParser {
  VoiceSurahCommandParser._();

  /// Canonical Madinah Mushaf Juz 1..30 start coordinates (surah, ayah, page).
  static const List<(int surah, int ayah, int page)> _juzStarts = [
    (1, 1, 1), // Juz 1
    (2, 142, 22), // Juz 2
    (2, 253, 42), // Juz 3
    (3, 93, 62), // Juz 4
    (4, 24, 82), // Juz 5
    (4, 148, 102), // Juz 6
    (5, 82, 121), // Juz 7
    (6, 111, 142), // Juz 8
    (7, 88, 162), // Juz 9
    (8, 41, 182), // Juz 10
    (9, 93, 201), // Juz 11
    (11, 6, 222), // Juz 12
    (12, 53, 242), // Juz 13
    (15, 1, 262), // Juz 14
    (17, 1, 282), // Juz 15
    (18, 75, 302), // Juz 16
    (21, 1, 322), // Juz 17
    (23, 1, 342), // Juz 18
    (25, 21, 362), // Juz 19
    (27, 56, 382), // Juz 20
    (29, 46, 402), // Juz 21
    (33, 31, 422), // Juz 22
    (36, 28, 442), // Juz 23
    (39, 32, 462), // Juz 24
    (41, 47, 482), // Juz 25
    (46, 1, 502), // Juz 26
    (51, 31, 522), // Juz 27
    (58, 1, 542), // Juz 28
    (67, 1, 562), // Juz 29
    (78, 1, 582), // Juz 30
  ];

  /// Rich Indonesian, Malay, English, and phonetic ASR aliases for all 114 surahs.
  static const Map<int, List<String>> _surahAliases = {
    1: ['fatihah', 'alfatihah', 'fatehah', 'fatiha', 'ummul kitab'],
    2: ['baqarah', 'baqoroh', 'bakarah', 'bakoroh', 'baqara', 'albaqarah', 'albaqoroh'],
    3: ['ali imran', 'ali imron', 'alimran', 'imran', 'imron', 'al imran'],
    4: ['nisa', 'annisa', 'anisa', 'nisaa'],
    5: ['maidah', 'almaidah', 'maida', 'al maida'],
    6: ['anam', 'alanam', 'an am'],
    7: ['araf', 'alaraf', 'arof', 'al arof'],
    8: ['anfal', 'alanfal'],
    9: ['taubah', 'tawbah', 'attaubah', 'tobah', 'tobat', 'baroah', 'baraah'],
    10: ['yunus', 'junus'],
    11: ['hud', 'huud'],
    12: ['yusuf', 'jusuf', 'yusup'],
    13: ['rad', 'arrad', 'radu', 'rodu', 'ar rad'],
    14: ['ibrahim', 'ibrohim'],
    15: ['hijr', 'alhijr', 'hijir'],
    16: ['nahl', 'annahl', 'nahal'],
    17: ['isra', 'alisra', 'isro', 'alisro', 'bani israil'],
    18: ['kahfi', 'kahf', 'alkahfi', 'alkahf', 'kafi', 'alkafi'],
    19: ['maryam', 'mariam', 'mariyam'],
    20: ['taha', 'thaha', 'toha', 'thoha'],
    21: ['anbiya', 'alanbiya', 'ambiya'],
    22: ['hajj', 'alhajj', 'haji', 'alhaji', 'haj'],
    23: ['muminun', 'mukminun', 'almuminun', 'almukminun', 'mukminin'],
    24: ['nur', 'annur', 'nuur'],
    25: ['furqan', 'furqon', 'alfurqan', 'alfurqon', 'furkan'],
    26: ['syuara', 'shuara', 'asysyuara', 'syuaro', 'suara'],
    27: ['naml', 'annaml', 'namal'],
    28: ['qasas', 'alqasas', 'qoshosh', 'kosos', 'qashash'],
    29: ['ankabut', 'alankabut', 'angkabut'],
    30: ['rum', 'arrum', 'rom', 'arrom'],
    31: ['luqman', 'lukman', 'loqman'],
    32: ['sajdah', 'sajadah', 'assajdah', 'assajadah'],
    33: ['ahzab', 'alahzab', 'ahsab'],
    34: ['saba', 'sabak'],
    35: ['fatir', 'fathir', 'fotir'],
    36: ['yasin', 'yaasin', 'ya sin', 'yaseen', 'yassin'],
    37: ['saffat', 'shaffat', 'assaffat', 'shofat', 'shoffat', 'safat'],
    38: ['sad', 'shad', 'shod', 'sod', 'shaad'],
    39: ['zumar', 'azzumar', 'jumar'],
    40: ['ghafir', 'gofir', 'gafir', 'al mumin', 'mukmin', 'almukmin'],
    41: ['fussilat', 'fushilat', 'fushshilat', 'fusilat', 'hamim sajdah'],
    42: ['syura', 'shura', 'asysyura', 'syuro', 'suro'],
    43: ['zukhruf', 'azzukhruf', 'zuhruf', 'jukhruf'],
    44: ['dukhan', 'dukhon', 'addukhan', 'dukan'],
    45: ['jatsiyah', 'jathiyah', 'jasiyah', 'aljasiyah', 'aljatsiyah'],
    46: ['ahqaf', 'ahqof', 'alahqaf', 'ahkaf'],
    47: ['muhammad', 'muhamad', 'mohammad'],
    48: ['fath', 'alfath', 'fatah', 'alfatah'],
    49: ['hujurat', 'alhujurat', 'hujurot'],
    50: ['qaf', 'qof', 'kof', 'qaaf', 'kaf'],
    51: ['dzariyat', 'dhariyat', 'zariyat', 'adzariyat', 'azzariyat'],
    52: ['tur', 'thur', 'attur', 'atthur', 'thuur'],
    53: ['najm', 'annajm', 'najam', 'annajam'],
    54: ['qamar', 'qomar', 'alqamar', 'alqomar', 'kamar'],
    55: ['rahman', 'rohman', 'arrahman', 'arrohman'],
    56: ['waqiah', 'wakiah', 'alwaqiah', 'alwakiah', 'waqiyah', 'waqia'],
    57: ['hadid', 'alhadid'],
    58: ['mujadilah', 'mujadila', 'mujadalah', 'almujadilah', 'almujadalah'],
    59: ['hasyr', 'hashr', 'alhasyr', 'alhashr', 'hasyar', 'hasir'],
    60: ['mumtahanah', 'almumtahanah', 'mumtahana'],
    61: ['saf', 'shaf', 'shaff', 'shof', 'assaf', 'asshaf'],
    62: ['jumuah', 'aljumuah', 'jumat', 'jumaat', 'jumah'],
    63: ['munafiqun', 'munafikun', 'almunafiqun', 'almunafikun'],
    64: ['taghabun', 'tagobun', 'attaghabun', 'tagabun'],
    65: ['talaq', 'thalaq', 'talak', 'attalaq', 'atthalaq'],
    66: ['tahrim', 'attahrim'],
    67: ['mulk', 'almulk', 'muluk', 'tabarak', 'tabarok'],
    68: ['qalam', 'qolam', 'alqalam', 'alqolam', 'kalam', 'nun'],
    69: ['haqqah', 'haqoh', 'alhaqqah', 'haqah', 'haqqoh'],
    70: ['maarij', 'almaarij', 'marij'],
    71: ['nuh', 'nuuh'],
    72: ['jin', 'jinn', 'aljin', 'aljinn'],
    73: ['muzzammil', 'muzammil', 'muzamil', 'almuzammil', 'almuzzammil'],
    74: ['muddaththir', 'muddatsir', 'mudatsir', 'mudasir', 'almudatsir'],
    75: ['qiyamah', 'alqiyamah', 'kiamat', 'kiamah', 'qiamah'],
    76: ['insan', 'alinsan', 'dahr', 'addahr', 'dahar'],
    77: ['mursalat', 'almursalat'],
    78: ['naba', 'annaba', 'nabak', 'amma', 'ama'],
    79: ['naziat', 'annaziat', 'nasiat'],
    80: ['abasa', 'abasha'],
    81: ['takwir', 'attakwir'],
    82: ['infitar', 'infithar', 'alinfitar', 'alinfithar', 'infitor'],
    83: ['mutaffifin', 'muthaffifin', 'mutafifin', 'almutaffifin'],
    84: ['insyiqaq', 'inshiqaq', 'insyikak', 'alinsyiqaq', 'insikak'],
    85: ['buruj', 'alburuj'],
    86: ['tariq', 'thariq', 'torik', 'toriq', 'attariq', 'atthariq'],
    87: ['ala', 'alala', 'alaa', 'al alaa'],
    88: ['ghasyiyah', 'ghashiyah', 'gasyiyah', 'alghasyiyah', 'gosiyah'],
    89: ['fajr', 'fajar', 'alfajr', 'alfajar'],
    90: ['balad', 'albalad'],
    91: ['syams', 'shams', 'asysyams', 'syamsi', 'sams'],
    92: ['lail', 'layl', 'allail', 'allayl', 'lael'],
    93: ['duha', 'dhuha', 'adduha', 'addhuha', 'duhaa'],
    94: ['syarh', 'sharh', 'insyirah', 'alinsyirah', 'alam nasyrah', 'alam nasroh', 'nasyrah'],
    95: ['tin', 'attin', 'tiin'],
    96: ['alaq', 'alak', 'alalaq', 'iqra', 'iqro'],
    97: ['qadr', 'qodar', 'qadar', 'alqadr', 'alqodar', 'kadar'],
    98: ['bayyinah', 'bayinah', 'albayyinah'],
    99: ['zalzalah', 'azzalzalah', 'zilzal', 'zalzala'],
    100: ['adiyat', 'aladiyat'],
    101: ['qariah', 'qoriah', 'alqariah', 'alqoriah', 'kariah'],
    102: ['takatsur', 'takathur', 'takasur', 'attakatsur'],
    103: ['asr', 'ashr', 'ashar', 'alasr', 'alashr', 'asar'],
    104: ['humazah', 'alhumazah', 'humaza'],
    105: ['fil', 'alfil', 'fiil', 'al fiil'],
    106: ['quraisy', 'quraish', 'quraysh', 'kuraisy', 'kures'],
    107: ['maun', 'almaun', 'maunah'],
    108: ['kautsar', 'kawthar', 'kausar', 'alkautsar', 'alkausar'],
    109: ['kafirun', 'alkafirun'],
    110: ['nasr', 'nashr', 'annasr', 'annashr', 'nasor', 'nasar'],
    111: ['masad', 'almasad', 'lahab', 'allahab', 'al lahab'],
    112: ['ikhlas', 'alikhlas', 'ihlas', 'iklas', 'kulhu', 'qulhu'],
    113: ['falaq', 'alfalaq', 'falak', 'alfalak'],
    114: ['nas', 'annas', 'naas', 'annaas'],
  };

  static const Map<String, int> _idUnits = {
    'nol': 0,
    'kosong': 0,
    'satu': 1,
    'pertama': 1,
    'dua': 2,
    'tiga': 3,
    'empat': 4,
    'lima': 5,
    'enam': 6,
    'tujuh': 7,
    'delapan': 8,
    'sembilan': 9,
    'sepuluh': 10,
    'sebelas': 11,
    // English basics
    'zero': 0,
    'one': 1,
    'first': 1,
    'two': 2,
    'three': 3,
    'four': 4,
    'five': 5,
    'six': 6,
    'seven': 7,
    'eight': 8,
    'nine': 9,
    'ten': 10,
    'eleven': 11,
    'twelve': 12,
    'thirteen': 13,
    'fourteen': 14,
    'fifteen': 15,
    'sixteen': 16,
    'seventeen': 17,
    'eighteen': 18,
    'nineteen': 19,
  };

  static const Map<String, int> _enTens = {
    'twenty': 20,
    'thirty': 30,
    'forty': 40,
    'fifty': 50,
    'sixty': 60,
    'seventy': 70,
    'eighty': 80,
    'ninety': 90,
  };

  static List<(int surah, String norm)>? _cachedIndex;

  static List<(int surah, String norm)> _getSurahIndex() {
    if (_cachedIndex != null) return _cachedIndex!;
    final entries = <(int, String)>[];
    final seen = <String>{};

    void addEntry(int surah, String raw) {
      final n = _normalizeLatin(raw);
      if (n.isEmpty) return;
      final key = '$surah|$n';
      if (seen.add(key)) {
        entries.add((surah, n));
      }
      final stripped = _stripArabicArticle(n);
      if (stripped.isNotEmpty && stripped != n) {
        final sKey = '$surah|$stripped';
        if (seen.add(sKey)) {
          entries.add((surah, stripped));
        }
      }
    }

    for (int s = 1; s <= 114; s++) {
      addEntry(s, QuranMetadata.getSurahNameEnglish(s));
      final aliases = _surahAliases[s];
      if (aliases != null) {
        for (final a in aliases) {
          addEntry(s, a);
        }
      }
    }
    _cachedIndex = entries;
    return entries;
  }

  /// Evaluates multiple N-best speech hypotheses and returns the highest-confidence match.
  static VoiceJumpTarget? parseBest(List<String> hypotheses) {
    VoiceJumpTarget? best;
    for (int i = 0; i < hypotheses.length; i++) {
      final parsed = parse(hypotheses[i]);
      if (parsed == null) continue;
      // Slight preference for earlier ASR hypotheses and explicit ayah numbers
      final rankBonus = (hypotheses.length - i) * 0.008;
      final ayahBonus = parsed.ayahExplicit ? 0.04 : 0.0;
      final score = parsed.confidence + rankBonus + ayahBonus;
      final bestScore = best == null
          ? -1.0
          : best.confidence + (best.ayahExplicit ? 0.04 : 0.0);
      if (best == null || score > bestScore) {
        best = parsed;
      }
    }
    return best;
  }

  /// Parses a single spoken or typed query string into a [VoiceJumpTarget].
  static VoiceJumpTarget? parse(String rawInput) {
    final trimmed = rawInput.trim();
    if (trimmed.isEmpty) return null;

    // 0. Normalize digits (Arabic-Indic -> Western) & convert spoken numbers
    final western = QuranTypography.toWesternDigits(trimmed);
    final lowered = western
        .toLowerCase()
        .replaceAll(RegExp(r"[‘’'`´]"), '')
        .replaceAll(RegExp(r'[-_,;/\\()]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();

    if (lowered.isEmpty) return null;

    // 1. Famous named verse shortcuts
    if (RegExp(r'\b(ayat|ayatul)?\s*kursi\b').hasMatch(lowered) &&
        lowered.contains('kursi')) {
      return VoiceJumpTarget(
        kind: VoiceJumpKind.ayah,
        surah: 2,
        ayah: 255,
        page: MushafProvider.instance.getPageForAyah(2, 255) ?? 42,
        confidence: 0.99,
        rawTranscript: trimmed,
        ayahExplicit: true,
      );
    }
    if (lowered.contains('seribu dinar') || lowered.contains('1000 dinar')) {
      return VoiceJumpTarget(
        kind: VoiceJumpKind.ayah,
        surah: 65,
        ayah: 2,
        page: MushafProvider.instance.getPageForAyah(65, 2) ?? 558,
        confidence: 0.98,
        rawTranscript: trimmed,
        ayahExplicit: true,
      );
    }
    if (lowered.contains('sapu jagat') || lowered.contains('sapu jagad')) {
      return VoiceJumpTarget(
        kind: VoiceJumpKind.ayah,
        surah: 2,
        ayah: 201,
        page: MushafProvider.instance.getPageForAyah(2, 201) ?? 31,
        confidence: 0.97,
        rawTranscript: trimmed,
        ayahExplicit: true,
      );
    }
    if (lowered.contains('amanar rasul') || lowered.contains('amanarrasul')) {
      return VoiceJumpTarget(
        kind: VoiceJumpKind.ayah,
        surah: 2,
        ayah: 285,
        page: MushafProvider.instance.getPageForAyah(2, 285) ?? 49,
        confidence: 0.97,
        rawTranscript: trimmed,
        ayahExplicit: true,
      );
    }

    final withNumbers = _replaceSpokenNumbers(lowered);

    // 2. Direct Juz jump: "juz 30", "juz amma", "juz tiga puluh"
    if (RegExp(r'\bjuz\s+(amma|ama)\b').hasMatch(withNumbers)) {
      return _buildJuzTarget(30, trimmed, 0.98);
    }
    final juzMatch = RegExp(r'\bjuz\s*(?:ke\s*|nomor\s*)?(\d{1,2})\b')
        .firstMatch(withNumbers);
    if (juzMatch != null && !withNumbers.contains('ayat')) {
      final juzNum = int.tryParse(juzMatch.group(1)!);
      if (juzNum != null && juzNum >= 1 && juzNum <= 30) {
        return _buildJuzTarget(juzNum, trimmed, 0.97);
      }
    }

    // 3. Direct Page jump: "halaman 562", "hal 562", "page 562"
    final pageMatch = RegExp(
      r'\b(?:halaman|hal|page|muka surat|safhah|halamannya)\s*(?:ke\s*|nomor\s*)?(\d{1,3})\b',
    ).firstMatch(withNumbers);
    if (pageMatch != null) {
      final pageNum = int.tryParse(pageMatch.group(1)!);
      if (pageNum != null && pageNum >= 1 && pageNum <= 604) {
        final first = MushafProvider.instance.getFirstAyahOnPage(pageNum);
        return VoiceJumpTarget(
          kind: VoiceJumpKind.page,
          surah: first?.$1 ?? 1,
          ayah: first?.$2 ?? 1,
          page: pageNum,
          confidence: 0.97,
          rawTranscript: trimmed,
          ayahExplicit: false,
        );
      }
    }

    // 4. Direct colon notation: "2:255", "67:5", "al mulk:5"
    final colonMatch = RegExp(r'^(.+?)\s*:\s*(\d{1,3})$').firstMatch(withNumbers);
    if (colonMatch != null) {
      final leftPart = colonMatch.group(1)!.trim();
      final ayahNum = int.tryParse(colonMatch.group(2)!);
      final directSurahNum = int.tryParse(leftPart);
      if (directSurahNum != null &&
          directSurahNum >= 1 &&
          directSurahNum <= 114 &&
          ayahNum != null) {
        return _buildAyahTarget(directSurahNum, ayahNum, trimmed, 0.99, true);
      }
      final matchedSurah = _matchSurahName(leftPart);
      if (matchedSurah != null && ayahNum != null) {
        return _buildAyahTarget(
          matchedSurah.$1,
          ayahNum,
          trimmed,
          matchedSurah.$2,
          true,
        );
      }
    }

    // 5. Numeric Surah + Ayah: "surah 2 ayat 255", "surat nomor 67 ayat 5"
    final numSurahAyah = RegExp(
      r'^(?:buka\s+|cari\s+)?(?:surah|surat|suroh|sura|qs|q\.s)?\s*(?:nomor\s*|no\s*)?(\d{1,3})\s+(?:ayat|ayah|verse|ke|nomor)?\s*(\d{1,3})$',
    ).firstMatch(withNumbers);
    if (numSurahAyah != null) {
      final s = int.tryParse(numSurahAyah.group(1)!);
      final a = int.tryParse(numSurahAyah.group(2)!);
      if (s != null && s >= 1 && s <= 114 && a != null && a >= 1) {
        return _buildAyahTarget(s, a, trimmed, 0.96, true);
      }
    }

    // 6. Arabic script direct Surah match (if user spoke in Arabic locale)
    final arabicTarget = _tryMatchArabicScript(trimmed, withNumbers);
    if (arabicTarget != null) return arabicTarget;

    // 7. Surah name + optional Ayah number
    // Clean polite command prefixes
    String cleaned = withNumbers.replaceFirst(
      RegExp(
        r'^(?:tolong\s+)?(?:buka|bukakan|cari|carikan|tampilkan|lihat|pergi\s+ke|lompat\s+ke|ke|open|go\s+to|find|show|read|baca)\s+',
      ),
      '',
    );
    cleaned = cleaned.replaceFirst(
      RegExp(r'^(?:surah|surat|suroh|sura|qs|q\.s\.?)\s+'),
      '',
    ).trim();

    if (cleaned.isEmpty) return null;

    String surahPart = cleaned;
    int? parsedAyah;
    bool ayahExplicit = false;

    // Check explicit "ayat <N>" / "ayah <N>" / "verse <N>"
    final explicitAyahRe = RegExp(
      r'\b(?:ayat|ayah|ayyat|ayyah|verse|nomor|no)\s*(?:ke\s*|yang\s+ke\s*)?(\d{1,3})\b',
    );
    final explicitMatch = explicitAyahRe.firstMatch(cleaned);
    if (explicitMatch != null) {
      parsedAyah = int.tryParse(explicitMatch.group(1)!);
      ayahExplicit = parsedAyah != null;
      surahPart = cleaned
          .replaceRange(explicitMatch.start, explicitMatch.end, ' ')
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();
    } else {
      // Check trailing number: "al baqarah 255", "yasin 12"
      final trailingNum = RegExp(r'^(.+?)\s+(\d{1,3})$').firstMatch(cleaned);
      if (trailingNum != null) {
        surahPart = trailingNum.group(1)!.trim();
        parsedAyah = int.tryParse(trailingNum.group(2)!);
        ayahExplicit = parsedAyah != null;
      }
    }

    // Also strip any trailing filler words from surahPart
    surahPart = surahPart
        .replaceAll(RegExp(r'\b(ayat|ayah|verse|ke|yang|di|mushaf)\b'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();

    if (surahPart.isEmpty) return null;

    // Numeric surah alone: "surat 36" -> Yasin ayah 1
    final pureSurahNum = int.tryParse(surahPart);
    if (pureSurahNum != null && pureSurahNum >= 1 && pureSurahNum <= 114) {
      return _buildAyahTarget(
        pureSurahNum,
        parsedAyah ?? 1,
        trimmed,
        0.92,
        ayahExplicit,
      );
    }

    final matched = _matchSurahName(surahPart);
    if (matched == null) return null;

    return _buildAyahTarget(
      matched.$1,
      parsedAyah ?? 1,
      trimmed,
      matched.$2,
      ayahExplicit,
    );
  }

  static VoiceJumpTarget _buildJuzTarget(
    int juz,
    String rawTranscript,
    double confidence,
  ) {
    final j = juz.clamp(1, 30);
    final entry = _juzStarts[j - 1];
    return VoiceJumpTarget(
      kind: VoiceJumpKind.juz,
      surah: entry.$1,
      ayah: entry.$2,
      page: entry.$3,
      juz: j,
      confidence: confidence,
      rawTranscript: rawTranscript,
      ayahExplicit: false,
    );
  }

  static VoiceJumpTarget _buildAyahTarget(
    int surah,
    int requestedAyah,
    String rawTranscript,
    double confidence,
    bool ayahExplicit,
  ) {
    final s = surah.clamp(1, 114);
    final maxAyahs = QuranMetadata.getAyahCount(s);
    final a = requestedAyah.clamp(1, maxAyahs);
    final page = MushafProvider.instance.getPageForAyah(s, a);
    return VoiceJumpTarget(
      kind: VoiceJumpKind.ayah,
      surah: s,
      ayah: a,
      page: page,
      confidence: confidence,
      rawTranscript: rawTranscript,
      ayahExplicit: ayahExplicit,
    );
  }

  static VoiceJumpTarget? _tryMatchArabicScript(
    String raw,
    String withNumbers,
  ) {
    if (!RegExp(r'[\u0600-\u06FF]').hasMatch(raw)) return null;
    final normAr = _normalizeArabic(raw)
        .replaceAll('سوره', '')
        .replaceAll('سورة', '')
        .trim();

    int? ayahNum;
    final numMatch = RegExp(r'(\d{1,3})').firstMatch(withNumbers);
    if (numMatch != null) {
      ayahNum = int.tryParse(numMatch.group(1)!);
    }

    int bestSurah = -1;
    double bestScore = 0.0;
    for (int s = 1; s <= 114; s++) {
      final candidate = _normalizeArabic(QuranMetadata.getSurahNameArabic(s));
      if (candidate.isEmpty) continue;
      if (normAr.contains(candidate)) {
        final score = 0.96;
        if (score > bestScore) {
          bestScore = score;
          bestSurah = s;
        }
      }
    }
    if (bestSurah != -1) {
      return _buildAyahTarget(
        bestSurah,
        ayahNum ?? 1,
        raw,
        bestScore,
        ayahNum != null,
      );
    }
    return null;
  }

  /// Fuzzy-matches a normalized Latin surah name against all 114 surahs + aliases.
  static (int surah, double confidence)? _matchSurahName(String rawQuery) {
    final norm = _normalizeLatin(rawQuery);
    if (norm.isEmpty) return null;
    final stripped = _stripArabicArticle(norm);

    final index = _getSurahIndex();
    int bestSurah = -1;
    double bestScore = 0.0;

    for (final (surah, candidate) in index) {
      if (norm == candidate || (stripped.isNotEmpty && stripped == candidate)) {
        return (surah, 0.99);
      }

      // High score if one cleanly starts with the other (min len >= 3)
      final q = stripped.length >= 2 ? stripped : norm;
      final c = _stripArabicArticle(candidate);
      if (q.length >= 3 && c.length >= 3) {
        if (c == q) return (surah, 0.98);
        if (c.startsWith(q) && q.length >= 4) {
          final s = 0.88 + (q.length / c.length) * 0.08;
          if (s > bestScore) {
            bestScore = s;
            bestSurah = surah;
          }
          continue;
        }
      }

      // Compute Levenshtein similarity on both raw and article-stripped forms
      final double sim1 = _similarity(norm, candidate);
      final double sim2 =
          (stripped.isNotEmpty && c.isNotEmpty) ? _similarity(stripped, c) : 0.0;
      final double sim = math.max(sim1, sim2);
      if (sim > bestScore) {
        bestScore = sim;
        bestSurah = surah;
      }
    }

    // Require strong match for very short queries (e.g. "sad", "qaf", "hud", "nuh", "jin")
    final double minThreshold = stripped.length <= 3 ? 0.82 : 0.72;
    if (bestSurah != -1 && bestScore >= minThreshold) {
      return (bestSurah, bestScore);
    }
    return null;
  }

  /// Converts spoken Indonesian & English numbers inside [input] into ASCII digits.
  /// E.g., "al baqarah ayat dua ratus lima puluh lima" -> "al baqarah ayat 255".
  static String _replaceSpokenNumbers(String input) {
    final tokens = input.split(RegExp(r'\s+')).where((t) => t.isNotEmpty).toList();
    if (tokens.isEmpty) return input;

    final out = <String>[];
    int i = 0;
    while (i < tokens.length) {
      final parsed = _consumeNumberTokens(tokens, i);
      if (parsed != null) {
        out.add('${parsed.$1}');
        i = parsed.$2;
      } else {
        out.add(tokens[i]);
        i++;
      }
    }
    return out.join(' ');
  }

  /// Tries to parse a contiguous sequence of Indonesian/English number words starting at [start].
  /// Returns `(value, nextIndex)` or `null` if `tokens[start]` is not a number word.
  static (int value, int nextIndex)? _consumeNumberTokens(
    List<String> tokens,
    int start,
  ) {
    int i = start;
    int total = 0;
    int current = 0;
    bool matchedAny = false;

    while (i < tokens.length) {
      final w = tokens[i];
      if (w == 'and' || w == 'dan') {
        if (!matchedAny) break;
        // Peek ahead: only consume connector if followed by a number word
        if (i + 1 < tokens.length && _isNumberWord(tokens[i + 1])) {
          i++;
          continue;
        }
        break;
      }
      if (w == 'seratus') {
        current += 100;
        matchedAny = true;
        i++;
        continue;
      }
      if (w == 'ratus' || w == 'hundred') {
        if (!matchedAny) break;
        current = (current == 0 ? 1 : current) * 100;
        i++;
        continue;
      }
      if (w == 'puluh') {
        if (!matchedAny) break;
        // e.g. "dua ratus lima puluh" -> total += 200, current = 5 * 10
        if (current >= 100) {
          final hundreds = (current ~/ 100) * 100;
          final rem = current % 100;
          total += hundreds;
          current = (rem == 0 ? 1 : rem) * 10;
        } else {
          current = (current == 0 ? 1 : current) * 10;
        }
        i++;
        continue;
      }
      if (w == 'belas') {
        if (!matchedAny) break;
        if (current >= 100) {
          final hundreds = (current ~/ 100) * 100;
          final rem = current % 100;
          total += hundreds;
          current = 10 + rem;
        } else {
          current = 10 + current;
        }
        i++;
        continue;
      }
      final enTen = _enTens[w];
      if (enTen != null) {
        current += enTen;
        matchedAny = true;
        i++;
        continue;
      }
      final unit = _idUnits[w];
      if (unit != null) {
        current += unit;
        matchedAny = true;
        i++;
        continue;
      }
      break;
    }

    if (!matchedAny) return null;
    return (total + current, i);
  }

  static bool _isNumberWord(String w) {
    return _idUnits.containsKey(w) ||
        _enTens.containsKey(w) ||
        w == 'seratus' ||
        w == 'ratus' ||
        w == 'puluh' ||
        w == 'belas' ||
        w == 'hundred';
  }

  static String _normalizeLatin(String input) {
    return input
        .toLowerCase()
        .replaceAll(RegExp(r"[^a-z0-9]"), '');
  }

  static String _stripArabicArticle(String norm) {
    // Strip common assimilated Arabic definite articles: al, an, ar, as, ash, asy, at, ath, az, ad, adh, adz
    for (final prefix in const [
      'ash',
      'asy',
      'adh',
      'adz',
      'ath',
      'al',
      'an',
      'ar',
      'as',
      'at',
      'az',
      'ad',
    ]) {
      if (norm.startsWith(prefix) && norm.length > prefix.length + 2) {
        return norm.substring(prefix.length);
      }
    }
    return norm;
  }

  static String _normalizeArabic(String text) {
    final sb = StringBuffer();
    for (int i = 0; i < text.length; i++) {
      final code = text.codeUnitAt(i);
      if ((code >= 0x064B && code <= 0x065F) || code == 0x0670) continue;
      switch (code) {
        case 0x0622:
        case 0x0623:
        case 0x0625:
        case 0x0671:
          sb.write('ا');
          break;
        case 0x0629:
          sb.write('ه');
          break;
        case 0x0649:
          sb.write('ي');
          break;
        default:
          sb.writeCharCode(code);
      }
    }
    return sb.toString();
  }

  static double _similarity(String a, String b) {
    if (a == b) return 1.0;
    if (a.isEmpty || b.isEmpty) return 0.0;
    final int dist = _levenshtein(a, b);
    final int maxLen = math.max(a.length, b.length);
    return (1.0 - (dist / maxLen)).clamp(0.0, 1.0);
  }

  static int _levenshtein(String s, String t) {
    final int m = s.length;
    final int n = t.length;
    final prev = List<int>.generate(n + 1, (j) => j);
    final curr = List<int>.filled(n + 1, 0);
    for (int i = 1; i <= m; i++) {
      curr[0] = i;
      final sc = s.codeUnitAt(i - 1);
      for (int j = 1; j <= n; j++) {
        final cost = sc == t.codeUnitAt(j - 1) ? 0 : 1;
        curr[j] = math.min(
          math.min(curr[j - 1] + 1, prev[j] + 1),
          prev[j - 1] + cost,
        );
      }
      for (int j = 0; j <= n; j++) {
        prev[j] = curr[j];
      }
    }
    return prev[n];
  }
}

/// Cross-platform native Speech Command controller for spoken Surah & Ayah navigation.
/// Uses Android's built-in `SpeechRecognizer` via `com.ngabar.app/speech_command`
/// (zero APK size overhead) and degrades gracefully to typed command entry on desktop/web.
class VoiceSurahCommandService {
  VoiceSurahCommandService._() {
    _channel.setMethodCallHandler(_handleNativeCallback);
  }

  static final VoiceSurahCommandService instance = VoiceSurahCommandService._();

  static const MethodChannel _channel =
      MethodChannel('com.ngabar.app/speech_command');

  final ValueNotifier<bool> isListeningNotifier = ValueNotifier<bool>(false);
  final ValueNotifier<String> partialTextNotifier = ValueNotifier<String>('');
  final ValueNotifier<double> rmsNotifier = ValueNotifier<double>(0.0);
  final ValueNotifier<String?> errorCodeNotifier = ValueNotifier<String?>(null);
  final ValueNotifier<VoiceJumpTarget?> matchedTargetNotifier =
      ValueNotifier<VoiceJumpTarget?>(null);

  void Function(VoiceJumpTarget target)? _onFinalTarget;
  bool? _cachedAvailability;

  bool get isNativeAndroid =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  bool get isNativeSupported =>
      isNativeAndroid ||
      (kIsWeb &&
          (webSpeechCommandIsAvailable() || webSpeechCommandCanRecordFallback()));

  Future<bool> isAvailable() async {
    if (kIsWeb) {
      return webSpeechCommandIsAvailable() || webSpeechCommandCanRecordFallback();
    }
    if (!isNativeAndroid) return false;
    if (_cachedAvailability != null) return _cachedAvailability!;
    try {
      final ok = await _channel.invokeMethod<bool>('isAvailable') ?? false;
      _cachedAvailability = ok;
      return ok;
    } catch (_) {
      return false;
    }
  }

  /// Starts speech listening. On Web, invokes browser speech capture SYNCHRONOUSLY
  /// before any `await` so Safari/iOS preserves the active user tap gesture.
  Future<bool> startListening({
    String locale = 'id-ID',
    void Function(VoiceJumpTarget target)? onFinalTarget,
  }) {
    _onFinalTarget = onFinalTarget;
    errorCodeNotifier.value = null;
    partialTextNotifier.value = '';
    matchedTargetNotifier.value = null;
    rmsNotifier.value = 0.0;

    if (kIsWeb) {
      isListeningNotifier.value = true;
      final started = webSpeechCommandStart(
        locale: locale,
        onReady: () {
          isListeningNotifier.value = true;
          errorCodeNotifier.value = null;
        },
        onRms: (v) {
          rmsNotifier.value = v.clamp(0.0, 1.0);
        },
        onPartial: (text, candidates) {
          partialTextNotifier.value = text;
          if (candidates.isNotEmpty) {
            final parsed = VoiceSurahCommandParser.parseBest(candidates);
            if (parsed != null) {
              matchedTargetNotifier.value = parsed;
            }
          }
        },
        onResult: (text, candidates) {
          isListeningNotifier.value = false;
          rmsNotifier.value = 0.0;
          if (text.isNotEmpty) {
            partialTextNotifier.value = text;
          }
          final parsed = VoiceSurahCommandParser.parseBest(candidates);
          if (parsed != null) {
            matchedTargetNotifier.value = parsed;
            _onFinalTarget?.call(parsed);
          } else {
            errorCodeNotifier.value = 'not_understood';
          }
        },
        onError: (code) {
          isListeningNotifier.value = false;
          rmsNotifier.value = 0.0;
          errorCodeNotifier.value = code;
        },
        onEnd: () {
          isListeningNotifier.value = false;
          rmsNotifier.value = 0.0;
        },
      );
      if (!started) {
        isListeningNotifier.value = false;
      }
      return Future<bool>.value(started);
    }

    return _startAndroidNativeListening(locale);
  }

  Future<bool> _startAndroidNativeListening(String locale) async {
    if (!isNativeAndroid) {
      errorCodeNotifier.value = 'unavailable';
      isListeningNotifier.value = false;
      return false;
    }

    try {
      final status = await Permission.microphone.status;
      if (!status.isGranted) {
        final req = await Permission.microphone.request();
        if (!req.isGranted) {
          errorCodeNotifier.value = 'permission';
          isListeningNotifier.value = false;
          return false;
        }
      }
      isListeningNotifier.value = true;
      final started = await _channel.invokeMethod<bool>(
            'startListening',
            {'locale': locale},
          ) ??
          false;
      if (!started) {
        isListeningNotifier.value = false;
      }
      return started;
    } catch (_) {
      isListeningNotifier.value = false;
      errorCodeNotifier.value = 'failed';
      return false;
    }
  }

  /// Finishes current utterance capture immediately (submits audio for recognition).
  Future<void> finishListening() async {
    if (kIsWeb) {
      webSpeechCommandFinishNow();
      return;
    }
    await stopListening();
  }

  Future<void> stopListening() async {
    _onFinalTarget = null;
    isListeningNotifier.value = false;
    rmsNotifier.value = 0.0;
    if (kIsWeb) {
      webSpeechCommandStop();
      return;
    }
    if (!isNativeAndroid) return;
    try {
      await _channel.invokeMethod<void>('stopListening');
    } catch (_) {}
  }

  Future<dynamic> _handleNativeCallback(MethodCall call) async {
    switch (call.method) {
      case 'onReady':
        isListeningNotifier.value = true;
        errorCodeNotifier.value = null;
        break;
      case 'onRms':
        final v = (call.arguments as num?)?.toDouble() ?? 0.0;
        rmsNotifier.value = v.clamp(0.0, 1.0);
        break;
      case 'onPartial':
        final map = call.arguments as Map?;
        final text = (map?['text'] as String?) ?? '';
        final rawCandidates = (map?['candidates'] as List?)
                ?.map((e) => e.toString())
                .toList() ??
            (text.isNotEmpty ? [text] : const <String>[]);
        partialTextNotifier.value = text;
        if (rawCandidates.isNotEmpty) {
          final parsed = VoiceSurahCommandParser.parseBest(rawCandidates);
          if (parsed != null) {
            matchedTargetNotifier.value = parsed;
          }
        }
        break;
      case 'onResult':
        isListeningNotifier.value = false;
        rmsNotifier.value = 0.0;
        final map = call.arguments as Map?;
        final text = (map?['text'] as String?) ?? '';
        final rawCandidates = (map?['candidates'] as List?)
                ?.map((e) => e.toString())
                .toList() ??
            (text.isNotEmpty ? [text] : const <String>[]);
        if (text.isNotEmpty) {
          partialTextNotifier.value = text;
        }
        final parsed = VoiceSurahCommandParser.parseBest(rawCandidates);
        if (parsed != null) {
          matchedTargetNotifier.value = parsed;
          _onFinalTarget?.call(parsed);
        } else {
          errorCodeNotifier.value = 'not_understood';
        }
        break;
      case 'onEndOfSpeech':
        rmsNotifier.value = 0.0;
        break;
      case 'onError':
        isListeningNotifier.value = false;
        rmsNotifier.value = 0.0;
        final map = call.arguments as Map?;
        errorCodeNotifier.value = (map?['message'] as String?) ?? 'error';
        break;
    }
  }
}
