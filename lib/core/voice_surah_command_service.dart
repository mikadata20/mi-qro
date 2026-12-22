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

  static const Map<int, List<String>> _arabicSurahAliases = {
    1: ['فاتحه', 'الفاتحه', 'ام الكتاب'],
    2: ['بقره', 'البقره', 'باقره', 'الباقره'],
    3: ['ال عمران', 'عمران', 'علي عمران'],
    4: ['نساء', 'النساء', 'نيساء'],
    5: ['مائده', 'المائده', 'مايده', 'المايده'],
    9: ['توبه', 'التوبه', 'براءه'],
    17: ['اسراء', 'الاسراء', 'بني اسرائيل'],
    18: ['كهف', 'الكهف', 'كهفي', 'الكهفي'],
    20: ['طه', 'طاها', 'طها', 'تاها'],
    32: ['سجده', 'السجده', 'سجاده'],
    36: ['يس', 'ياسين', 'يا سين', 'يسين'],
    38: ['صاد', 'ساد'],
    40: ['غافر', 'المومن', 'مومن'],
    41: ['فصلت', 'حاميم السجده'],
    50: ['قاف', 'كاف'],
    55: ['رحمن', 'الرحمن', 'رحمان', 'الرحمان'],
    56: ['واقعه', 'الواقعه', 'واقيعه', 'الواقيعه', 'وكيعه'],
    67: ['ملك', 'الملك', 'ملوك', 'الملوك', 'تبارك'],
    68: ['قلم', 'القلم', 'كلام'],
    76: ['انسان', 'الانسان', 'دهر', 'الدهر'],
    78: ['نبا', 'النبا', 'عم', 'عما'],
    94: ['شرح', 'الشرح', 'انشراح', 'الانشراح', 'الم نشرح'],
    96: ['علق', 'العلق', 'اقرا'],
    108: ['كوثر', 'الكوثر', 'كوسر'],
    111: ['مسد', 'المسد', 'لهب', 'اللهب', 'تبت'],
    112: ['اخلاص', 'الاخلاص', 'قل هو', 'كلهو'],
    113: ['فلق', 'الفلق', 'فلك'],
    114: ['ناس', 'الناس'],
  };

  static const Map<String, int> _arUnits = {
    // Standard Arabic spoken numbers
    'صفر': 0,
    'واحد': 1,
    'واحده': 1,
    'احد': 1,
    'احدى': 1,
    'اول': 1,
    'اولى': 1,
    'الاول': 1,
    'الاولى': 1,
    'اثنان': 2,
    'اثنين': 2,
    'اثنتان': 2,
    'اثنتين': 2,
    'ثاني': 2,
    'ثانيه': 2,
    'الثاني': 2,
    'الثانيه': 2,
    'ثلاث': 3,
    'ثلاثه': 3,
    'تلاته': 3,
    'تلات': 3,
    'ثالث': 3,
    'ثالثه': 3,
    'اربع': 4,
    'اربعه': 4,
    'رابع': 4,
    'رابعه': 4,
    'خمس': 5,
    'خمسه': 5,
    'خامس': 5,
    'خامسه': 5,
    'ست': 6,
    'سته': 6,
    'سادس': 6,
    'سادسه': 6,
    'سبع': 7,
    'سبعه': 7,
    'سابع': 7,
    'سابعه': 7,
    'ثمان': 8,
    'ثماني': 8,
    'ثمانيه': 8,
    'تمانيه': 8,
    'ثامن': 8,
    'تسع': 9,
    'تسعه': 9,
    'تاسع': 9,
    'عشر': 10,
    'عشره': 10,
    'عاشر': 10,
    'عشرون': 20,
    'عشرين': 20,
    'ثلاثون': 30,
    'ثلاثين': 30,
    'اربعون': 40,
    'اربعين': 40,
    'خمسون': 50,
    'خمسين': 50,
    'ستون': 60,
    'ستين': 60,
    'سبعون': 70,
    'سبعين': 70,
    'ثمانون': 80,
    'ثمانين': 80,
    'تسعون': 90,
    'تسعين': 90,
    'مئه': 100,
    'مائه': 100,
    'ميه': 100,
    'مئتان': 200,
    'مئتين': 200,
    'مائتان': 200,
    'مائتين': 200,
    'ميتين': 200,
    // Indonesian spoken numbers transcribed into Arabic letters by on-device Zipformer ASR
    'ساتو': 1,
    'صاتو': 1,
    'ساطو': 1,
    'ستو': 1,
    'دوا': 2,
    'ضوا': 2,
    'دووا': 2,
    'تيكا': 3,
    'تيقا': 3,
    'تيغا': 3,
    'تيجا': 3,
    'ثيكا': 3,
    'طيكا': 3,
    'تيكه': 3,
    'امفات': 4,
    'امبات': 4,
    'امفت': 4,
    'امبت': 4,
    'انفات': 4,
    'امفاط': 4,
    'ليما': 5,
    'ليمه': 5,
    'لما': 5,
    'انام': 6,
    'انم': 6,
    'عنام': 6,
    'توجوه': 7,
    'توجو': 7,
    'تجوه': 7,
    'تجو': 7,
    'طوجو': 7,
    'توجع': 7,
    'دلافان': 8,
    'دلابان': 8,
    'دلفان': 8,
    'دلبان': 8,
    'دولافان': 8,
    'سمبيلان': 9,
    'سمبلان': 9,
    'سنبيلان': 9,
    'سبيلان': 9,
    'سفولوه': 10,
    'سبولوه': 10,
    'سفولو': 10,
    'سبولو': 10,
    'سفوله': 10,
    'سبوله': 10,
    'سبلاس': 11,
    'سبلس': 11,
    'سفلاس': 11,
    'سراتوس': 100,
    'سراطوس': 100,
    'سراتس': 100,
  };

  static const Set<String> _arBelasWords = {'بلاس', 'بلس', 'فلاس', 'بلاص'};
  static const Set<String> _arPuluhWords = {
    'فولوه',
    'بولوه',
    'فولو',
    'بولو',
    'فوله',
    'بوله',
    'فلح',
  };
  static const Set<String> _arRatusWords = {'راتوس', 'راطوس', 'راتس', 'رتوس'};
  static const Set<String> _arAyahMarkers = {
    'ايه',
    'ايت',
    'ايات',
    'اياد',
    'رقم',
    'نمر',
    'نومور',
  };
  static const Set<String> _arFillerWords = {
    'سوره',
    'سورت',
    'سورات',
    'سورا',
    'صوره',
    'بوكا',
    'افتح',
    'اقرا',
    'في',
    'من',
    'الى',
    'كه',
    'كي',
  };

  static List<(int surah, String norm, String stripped)>? _cachedArabicIndex;

  static List<(int surah, String norm, String stripped)> _getArabicSurahIndex() {
    if (_cachedArabicIndex != null) return _cachedArabicIndex!;
    final entries = <(int, String, String)>[];
    final seen = <String>{};

    void addAr(int surah, String raw) {
      final n = _normalizeArabic(raw).replaceAll(RegExp(r'\s+'), ' ').trim();
      if (n.isEmpty) return;
      final stripped = n.startsWith('ال') && n.length > 3 ? n.substring(2) : n;
      final key = '$surah|$n';
      if (seen.add(key)) {
        entries.add((surah, n, stripped));
      }
    }

    for (int s = 1; s <= 114; s++) {
      addAr(s, QuranMetadata.getSurahNameArabic(s));
      final aliases = _arabicSurahAliases[s];
      if (aliases != null) {
        for (final a in aliases) {
          addAr(s, a);
        }
      }
    }
    _cachedArabicIndex = entries;
    return entries;
  }

  static VoiceJumpTarget? _tryMatchArabicScript(
    String raw,
    String withNumbers,
  ) {
    if (!RegExp(r'[\u0600-\u06FF]').hasMatch(raw)) return null;
    final normFull = _normalizeArabic(raw)
        .replaceAll(RegExp(r'[^\u0621-\u064A0-9\s]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (normFull.isEmpty) return null;

    // 1. Arabic famous verse & Juz shortcuts
    if (normFull.contains('الكرسي') ||
        RegExp(r'(^|\s)(كرسي|قرسي)(\s|$)').hasMatch(normFull)) {
      return VoiceJumpTarget(
        kind: VoiceJumpKind.ayah,
        surah: 2,
        ayah: 255,
        page: MushafProvider.instance.getPageForAyah(2, 255) ?? 42,
        confidence: 0.99,
        rawTranscript: raw,
        ayahExplicit: true,
      );
    }
    if (RegExp(r'(^|\s)(جزء|جز|جوز)\s+(عم|عما)(\s|$)').hasMatch(normFull)) {
      return _buildJuzTarget(30, raw, 0.98);
    }
    final juzArMatch =
        RegExp(r'(?:^|\s)(?:جزء|جز|جوز)\s+(.+)$').firstMatch(normFull);
    if (juzArMatch != null) {
      final juzNum = _extractArabicNumber(juzArMatch.group(1)!, withNumbers);
      if (juzNum != null && juzNum >= 1 && juzNum <= 30) {
        return _buildJuzTarget(juzNum, raw, 0.96);
      }
    }
    final pageArMatch =
        RegExp(r'(?:^|\s)(?:صفحه|هلامان|حلامان|هلمان)\s+(.+)$')
            .firstMatch(normFull);
    if (pageArMatch != null) {
      final pageNum = _extractArabicNumber(pageArMatch.group(1)!, withNumbers);
      if (pageNum != null && pageNum >= 1 && pageNum <= 604) {
        final first = MushafProvider.instance.getFirstAyahOnPage(pageNum);
        return VoiceJumpTarget(
          kind: VoiceJumpKind.page,
          surah: first?.$1 ?? 1,
          ayah: first?.$2 ?? 1,
          page: pageNum,
          confidence: 0.96,
          rawTranscript: raw,
          ayahExplicit: false,
        );
      }
    }

    // 2. Split into surah segment and optional ayah number segment around marker ("ايه", "ايت", "رقم")
    final tokens = normFull.split(' ').where((t) => t.isNotEmpty).toList();
    int markerIdx = -1;
    for (int i = 0; i < tokens.length; i++) {
      if (_arAyahMarkers.contains(tokens[i])) {
        markerIdx = i;
        break;
      }
    }

    List<String> surahTokens;
    List<String> numberTokens;
    if (markerIdx != -1) {
      surahTokens = tokens.sublist(0, markerIdx);
      numberTokens = tokens.sublist(markerIdx + 1);
    } else {
      surahTokens = List<String>.from(tokens);
      numberTokens = const [];
    }

    // Strip leading filler words ("سوره", "بوكا", etc.)
    surahTokens =
        surahTokens.where((t) => !_arFillerWords.contains(t)).toList();

    // Parse ayah number from explicit tail or digits anywhere
    int? ayahNum;
    if (numberTokens.isNotEmpty) {
      ayahNum = _extractArabicNumber(numberTokens.join(' '), withNumbers);
    } else {
      final digitMatch = RegExp(r'(\d{1,3})').firstMatch(withNumbers);
      if (digitMatch != null) {
        ayahNum = int.tryParse(digitMatch.group(1)!);
      }
    }

    if (surahTokens.isEmpty) return null;

    // 3. Match surah name against all 114 Arabic surahs + phonetic aliases
    final arIndex = _getArabicSurahIndex();
    final String joinedSurah = surahTokens.join(' ');
    int bestSurah = -1;
    double bestScore = 0.0;
    int bestMatchedTokenEnd = 0;

    // 3a. Exact token/phrase match (preferring longer matches)
    for (final (s, normCand, strippedCand) in arIndex) {
      final candTokens = normCand.split(' ');
      final stripTokens = strippedCand.split(' ');
      for (final target in [candTokens, stripTokens]) {
        final tLen = target.length;
        if (tLen == 0 || tLen > surahTokens.length) continue;
        for (int start = 0; start <= surahTokens.length - tLen; start++) {
          bool allEq = true;
          for (int k = 0; k < tLen; k++) {
            final tok = surahTokens[start + k];
            final tokStrip =
                tok.startsWith('ال') && tok.length > 3 ? tok.substring(2) : tok;
            if (tok != target[k] && tokStrip != target[k]) {
              allEq = false;
              break;
            }
          }
          if (allEq) {
            // Length tie-breaker so "ال عمران" beats shorter accidental overlaps
            final score = 0.94 + math.min(0.05, normCand.length * 0.005);
            if (score > bestScore) {
              bestScore = score;
              bestSurah = s;
              bestMatchedTokenEnd = start + tLen;
            }
          }
        }
      }
    }

    // 3b. Phonetic skeleton & fuzzy Levenshtein match (for Zipformer ASR drift)
    if (bestSurah == -1) {
      // Try full surah phrase and each individual token / 2-gram
      final List<(String text, int endIdx)> querySlices = [
        (joinedSurah, surahTokens.length),
      ];
      for (int i = 0; i < surahTokens.length; i++) {
        querySlices.add((surahTokens[i], i + 1));
        if (i + 1 < surahTokens.length) {
          querySlices.add(('${surahTokens[i]} ${surahTokens[i + 1]}', i + 2));
        }
      }

      for (final (slice, endIdx) in querySlices) {
        final qCompact = slice.replaceAll(' ', '');
        if (qCompact.length < 3) continue;
        final qStrip =
            qCompact.startsWith('ال') && qCompact.length > 4
                ? qCompact.substring(2)
                : qCompact;
        final qSkel = _arabicPhoneticSkeleton(qStrip);

        for (final (s, _, strippedCand) in arIndex) {
          final cCompact = strippedCand.replaceAll(' ', '');
          if (cCompact.length < 3) continue;
          final cSkel = _arabicPhoneticSkeleton(cCompact);
          final double simRaw = _similarity(qStrip, cCompact);
          final double simSkel =
              (qSkel.length >= 2 && cSkel.length >= 2)
                  ? _similarity(qSkel, cSkel)
                  : 0.0;
          final double sim = math.max(simRaw, simSkel * 0.97);
          final double minThresh = cCompact.length <= 3 ? 0.88 : 0.74;
          if (sim >= minThresh && sim > bestScore) {
            bestScore = sim;
            bestSurah = s;
            bestMatchedTokenEnd = endIdx;
          }
        }
      }
    }

    if (bestSurah == -1) return null;

    // 4. If no explicit "ايه" marker was present, check remaining tokens after surah match for spoken numbers!
    if (ayahNum == null &&
        markerIdx == -1 &&
        bestMatchedTokenEnd > 0 &&
        bestMatchedTokenEnd < surahTokens.length) {
      final trailing = surahTokens.sublist(bestMatchedTokenEnd).join(' ');
      ayahNum = _extractArabicNumber(trailing, trailing);
    }

    return _buildAyahTarget(
      bestSurah,
      ayahNum ?? 1,
      raw,
      bestScore,
      ayahNum != null,
    );
  }

  /// Extracts an integer (1..604) from Arabic-script spoken numbers (both Arabic
  /// and Indonesian-phonetic-in-Arabic) or digits.
  static int? _extractArabicNumber(String normArabicTail, String withDigits) {
    final digitMatch = RegExp(r'(\d{1,3})').firstMatch(withDigits);
    if (digitMatch != null) {
      return int.tryParse(digitMatch.group(1)!);
    }

    final rawTokens = normArabicTail
        .split(RegExp(r'\s+'))
        .where((t) => t.isNotEmpty)
        .toList();
    if (rawTokens.isEmpty) return null;

    // Expand Arabic "و" conjunction prefixes ("وخمسون" -> "و", "خمسون")
    final tokens = <String>[];
    for (final t in rawTokens) {
      if (t.startsWith('و') && t.length > 2 && !_arUnits.containsKey(t)) {
        final rest = t.substring(1);
        if (_arUnits.containsKey(rest) ||
            _arBelasWords.contains(rest) ||
            _arPuluhWords.contains(rest) ||
            _arRatusWords.contains(rest)) {
          tokens.add('و');
          tokens.add(rest);
          continue;
        }
      }
      tokens.add(t);
    }

    int total = 0;
    int current = 0;
    bool matchedAny = false;

    for (int i = 0; i < tokens.length; i++) {
      final w = tokens[i];
      if (w == 'و' || w == 'دان') continue;

      if (_arRatusWords.contains(w)) {
        if (!matchedAny) continue;
        current = (current == 0 ? 1 : current) * 100;
        continue;
      }
      if (_arPuluhWords.contains(w)) {
        if (!matchedAny) continue;
        if (current >= 100) {
          final hundreds = (current ~/ 100) * 100;
          final rem = current % 100;
          total += hundreds;
          current = (rem == 0 ? 1 : rem) * 10;
        } else {
          current = (current == 0 ? 1 : current) * 10;
        }
        continue;
      }
      if (_arBelasWords.contains(w)) {
        if (!matchedAny) continue;
        if (current >= 100) {
          final hundreds = (current ~/ 100) * 100;
          final rem = current % 100;
          total += hundreds;
          current = 10 + rem;
        } else {
          current = 10 + current;
        }
        continue;
      }

      // Direct Arabic / Indonesian-in-Arabic number lookup
      int? val = _arUnits[w];
      // Check Arabic compound teens: "خمسة عشر" / "ثلاثة عشر"
      if (val != null &&
          val >= 1 &&
          val <= 9 &&
          i + 1 < tokens.length &&
          (tokens[i + 1] == 'عشر' || tokens[i + 1] == 'عشره')) {
        current += 10 + val;
        matchedAny = true;
        i++;
        continue;
      }

      // Fuzzy phonetic fallback for Indonesian-in-Arabic words (len >= 3)
      if (val == null && w.length >= 3) {
        final wSkel = _arabicPhoneticSkeleton(w);
        double bestSim = 0.0;
        int? bestVal;
        for (final entry in _arUnits.entries) {
          if (entry.key.length < 3) continue;
          final s = _similarity(wSkel, _arabicPhoneticSkeleton(entry.key));
          if (s >= 0.84 && s > bestSim) {
            bestSim = s;
            bestVal = entry.value;
          }
        }
        val = bestVal;
      }

      if (val != null) {
        // Arabic "خمسة وعشرون" -> current = 5, then +20 = 25;
        // "مئتان وخمسة وخمسون" -> 200 + 5 + 50 = 255
        current += val;
        matchedAny = true;
      }
    }

    if (!matchedAny) return null;
    final res = total + current;
    return res > 0 ? res : null;
  }

  /// Collapses phonetically confusable Arabic letters (used when matching Zipformer
  /// Arabic ASR output against canonical Arabic surah names and Indonesian phonetic words).
  static String _arabicPhoneticSkeleton(String normAr) {
    final sb = StringBuffer();
    for (int i = 0; i < normAr.length; i++) {
      final ch = normAr[i];
      switch (ch) {
        case 'ق':
        case 'ك':
        case 'غ':
          sb.write('ك');
          break;
        case 'ت':
        case 'ط':
        case 'ث':
          sb.write('ت');
          break;
        case 'س':
        case 'ص':
          sb.write('س');
          break;
        case 'ذ':
        case 'ز':
        case 'ظ':
          sb.write('ز');
          break;
        case 'د':
        case 'ض':
          sb.write('د');
          break;
        case 'ح':
        case 'ه':
        case 'خ':
          sb.write('ه');
          break;
        case 'ع':
        case 'ء':
        case 'ئ':
        case 'ؤ':
          sb.write('ا');
          break;
        case 'ب':
        case 'ف':
          sb.write('ب');
          break;
        default:
          sb.write(ch);
      }
    }
    return sb.toString();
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
  void Function(String rawText)? _onFinalRawText;
  bool? _cachedAvailability;

  bool get isNativeAndroid =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  /// True when a direct platform/browser Speech-to-Text API is available
  /// (Android SpeechRecognizer or Browser Web Speech API).
  /// When false (e.g., Chrome on iOS / Firefox), VoiceSearchDialog seamlessly
  /// uses the 100% on-device Sherpa-ONNX live microphone stream!
  bool get hasDirectSpeechApi =>
      isNativeAndroid || (kIsWeb && webSpeechCommandIsAvailable());

  bool get isNativeSupported => hasDirectSpeechApi;

  Future<bool> isAvailable() async {
    if (kIsWeb) {
      return webSpeechCommandIsAvailable();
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
  /// Pass [onFinalRawText] to capture free-form dictated text (e.g. AI Chat voice input).
  Future<bool> startListening({
    String locale = 'id-ID',
    void Function(VoiceJumpTarget target)? onFinalTarget,
    void Function(String rawText)? onFinalRawText,
  }) {
    _onFinalTarget = onFinalTarget;
    _onFinalRawText = onFinalRawText;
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
          final bestText = text.trim().isNotEmpty
              ? text.trim()
              : (candidates.isNotEmpty ? candidates.first.trim() : '');
          if (bestText.isNotEmpty) {
            partialTextNotifier.value = bestText;
          }
          if (_onFinalRawText != null) {
            final cb = _onFinalRawText;
            _onFinalRawText = null;
            if (bestText.isNotEmpty) {
              cb?.call(bestText);
            } else {
              errorCodeNotifier.value = 'not_understood';
            }
            return;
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
    _onFinalRawText = null;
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
        final bestText = text.trim().isNotEmpty
            ? text.trim()
            : (rawCandidates.isNotEmpty ? rawCandidates.first.trim() : '');
        if (bestText.isNotEmpty) {
          partialTextNotifier.value = bestText;
        }
        if (_onFinalRawText != null) {
          final cb = _onFinalRawText;
          _onFinalRawText = null;
          if (bestText.isNotEmpty) {
            cb?.call(bestText);
          } else {
            errorCodeNotifier.value = 'not_understood';
          }
          break;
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
