import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:qvp_flutter/qvp_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'quran_translation_service.dart';

/// Standard Indonesian & International Tajweed color categories shown on Mushaf
/// and inside the Al-Jazeerah word lens / popup card.
enum MushafTajwidRuleType {
  none,
  ghunnah,
  ikhfa,
  idgham,
  iqlab,
  qalqalah,
  mad,
}

class MushafTajwidRuleInfo {
  final MushafTajwidRuleType type;
  final String code;
  final String titleId;
  final String titleEn;
  final String explanationId;
  final Color color;

  const MushafTajwidRuleInfo({
    required this.type,
    required this.code,
    required this.titleId,
    required this.titleEn,
    required this.explanationId,
    required this.color,
  });

  bool get hasRule => type != MushafTajwidRuleType.none;
}

/// Deterministic offline Uthmani Arabic Tajweed analyzer & colorizer + Arabic-to-Latin
/// transliterator so Study Mushaf features work at 0ms even without internet.
class MushafTajwidAndLatinAnalyzer {
  MushafTajwidAndLatinAnalyzer._();

  static const Color ghunnahColor = Color(0xFF059669); // Emerald green
  static const Color ikhfaColor = Color(0xFF10B981); // Bright leaf green
  static const Color idghamColor = Color(0xFFA21CAF); // Magenta / purple
  static const Color iqlabColor = Color(0xFF0284C7); // Ocean blue
  static const Color qalqalahColor = Color(0xFF2563EB); // Cobalt blue
  static const Color madColor = Color(0xFFEA580C); // Warm orange

  static const Set<int> _ikhfaLetters = {
    0x062A, // ت
    0x062B, // ث
    0x062C, // ج
    0x062F, // د
    0x0630, // ذ
    0x0632, // ز
    0x0633, // س
    0x0634, // ش
    0x0635, // ص
    0x0636, // ض
    0x0637, // ط
    0x0638, // ظ
    0x0641, // ف
    0x0642, // ق
    0x0643, // ك
  };

  static const Set<int> _idghamBighunnahLetters = {
    0x064A, // ي
    0x0649, // ى
    0x0646, // ن
    0x0645, // م
    0x0648, // و
  };

  static const Set<int> _idghamBilaghunnahLetters = {
    0x0644, // ل
    0x0631, // ر
  };

  static const Set<int> _qalqalahLetters = {
    0x0642, // ق
    0x0637, // ط
    0x0628, // ب
    0x062C, // ج
    0x062F, // د
  };

  static bool _isBaseArabicLetter(int r) =>
      (r >= 0x0621 && r <= 0x064A) || r == 0x0671;

  static int? _firstBaseLetter(String? word) {
    if (word == null || word.isEmpty) return null;
    for (final r in word.runes) {
      if (_isBaseArabicLetter(r)) return r;
    }
    return null;
  }

  /// Analyzes [arabicWord] (and optional [nextArabicWord] across word boundaries)
  /// returning its dominant pedagogical Tajweed rule, badge code (`Ik`, `Idg`, `Ql`, `Md`, `Gh`, `Iq`),
  /// color, and concise Indonesian explanation.
  static MushafTajwidRuleInfo analyzeWord(
    String arabicWord, {
    String? nextArabicWord,
  }) {
    if (arabicWord.isEmpty) {
      return const MushafTajwidRuleInfo(
        type: MushafTajwidRuleType.none,
        code: '',
        titleId: '',
        titleEn: '',
        explanationId: '',
        color: Colors.transparent,
      );
    }

    final runes = arabicWord.runes.toList(growable: false);

    // 1. Mad Lazim / Wajib / Jaiz (U+0653 combining Maddah ~ or U+0622 precomposed Alif Madda آ)
    int maddahIdx = runes.indexOf(0x0653);
    if (maddahIdx == -1) {
      maddahIdx = runes.indexOf(0x0622);
    }
    if (maddahIdx != -1) {
      final bool isLazim = runes.skip(maddahIdx + 1).any((r) => r == 0x0651);
      return MushafTajwidRuleInfo(
        type: MushafTajwidRuleType.mad,
        code: isLazim ? 'Md6' : 'Md',
        titleId: isLazim ? 'Mad Lazim (6 Harakat)' : 'Mad Wajib/Jaiz (4–5 Harakat)',
        titleEn: isLazim ? 'Mad Lazim (6 counts)' : 'Extended Mad (4–5 counts)',
        explanationId: isLazim
            ? 'Panjangkan bacaan tepat 6 ketukan sebelum huruf bertasydid.'
            : 'Panjangkan bacaan 4–5 harakat karena tanda mad bertemu hamzah.',
        color: madColor,
      );
    }

    // 2. Iqlab (small high meem U+06E2 / U+06ED or nun sukun/tanwin before Ba ب)
    final int? nextFirst = _firstBaseLetter(nextArabicWord);
    final bool hasSmallMeem = runes.any((r) => r == 0x06E2 || r == 0x06ED);
    final bool endsWithNunSukunOrTanwin = _endsWithNunSukunOrTanwin(runes);
    if (hasSmallMeem || (endsWithNunSukunOrTanwin && nextFirst == 0x0628)) {
      return const MushafTajwidRuleInfo(
        type: MushafTajwidRuleType.iqlab,
        code: 'Iq',
        titleId: 'Iqlab (2 Harakat)',
        titleEn: 'Iqlab',
        explanationId: 'Bunyi nun mati/tanwin berubah menjadi mim disertai dengung 2 harakat.',
        color: iqlabColor,
      );
    }

    // 3. Cross-word / intra-word Nun Sukun or Tanwin rules
    if (endsWithNunSukunOrTanwin && nextFirst != null) {
      if (_idghamBighunnahLetters.contains(nextFirst)) {
        return const MushafTajwidRuleInfo(
          type: MushafTajwidRuleType.idgham,
          code: 'Idg',
          titleId: 'Idgham Bighunnah (2 Harakat)',
          titleEn: 'Idgham with Ghunnah',
          explanationId: 'Masukkan nun mati/tanwin ke huruf berikutnya disertai dengung 2 harakat.',
          color: idghamColor,
        );
      }
      if (_idghamBilaghunnahLetters.contains(nextFirst)) {
        return const MushafTajwidRuleInfo(
          type: MushafTajwidRuleType.idgham,
          code: 'Idg',
          titleId: 'Idgham Bilaghunnah',
          titleEn: 'Idgham without Ghunnah',
          explanationId: 'Leburkan bunyi nun/tanwin secara jelas tanpa mendengung.',
          color: idghamColor,
        );
      }
      if (_ikhfaLetters.contains(nextFirst)) {
        return const MushafTajwidRuleInfo(
          type: MushafTajwidRuleType.ikhfa,
          code: 'Ik',
          titleId: 'Ikhfa Haqiqi (2 Harakat)',
          titleEn: 'Ikhfa Haqiqi',
          explanationId: 'Samarkan bunyi nun mati/tanwin menuju makhraj huruf berikutnya selama 2 harakat.',
          color: ikhfaColor,
        );
      }
    }

    // Intra-word Ikhfa / Idgham / Ghunnah
    for (int i = 0; i < runes.length - 1; i++) {
      // Nun or Mim Mushaddadah (نّ / مّ) -> Ghunnah 2 harakat
      if ((runes[i] == 0x0646 || runes[i] == 0x0645) &&
          i + 1 < runes.length &&
          (runes[i + 1] == 0x0651 ||
              (i + 2 < runes.length && runes[i + 2] == 0x0651))) {
        return const MushafTajwidRuleInfo(
          type: MushafTajwidRuleType.ghunnah,
          code: 'Gh',
          titleId: 'Ghunnah (2 Harakat)',
          titleEn: 'Ghunnah (2 counts)',
          explanationId: 'Tahan dengung di pangkal hidung selama 2 harakat.',
          color: ghunnahColor,
        );
      }
      // Mim sukun (مْ / مۡ) + ب (Ikhfa Syafawi) or م (Idgham Mimi)
      if (runes[i] == 0x0645 &&
          (runes[i + 1] == 0x0652 || runes[i + 1] == 0x06E1)) {
        if (nextFirst == 0x0628) {
          return const MushafTajwidRuleInfo(
            type: MushafTajwidRuleType.ikhfa,
            code: 'IkS',
            titleId: 'Ikhfa Syafawi (2 Harakat)',
            titleEn: 'Ikhfa Syafawi',
            explanationId: 'Rapatkan bibir ringan sambil mendengung 2 harakat sebelum huruf Ba.',
            color: ikhfaColor,
          );
        }
        if (nextFirst == 0x0645) {
          return const MushafTajwidRuleInfo(
            type: MushafTajwidRuleType.idgham,
            code: 'IdM',
            titleId: 'Idgham Mimi (2 Harakat)',
            titleEn: 'Idgham Mimi',
            explanationId: 'Leburkan mim sukun ke mim berikutnya dengan dengung 2 harakat.',
            color: idghamColor,
          );
        }
      }
      // Qalqalah letter with sukun (U+0652 or U+06E1)
      if (_qalqalahLetters.contains(runes[i]) &&
          (runes[i + 1] == 0x0652 || runes[i + 1] == 0x06E1)) {
        final bool atEnd = i >= runes.length - 3;
        return MushafTajwidRuleInfo(
          type: MushafTajwidRuleType.qalqalah,
          code: 'Ql',
          titleId: atEnd ? 'Qalqalah Kubra' : 'Qalqalah Sughra',
          titleEn: 'Qalqalah Bounce',
          explanationId:
              'Pantulkan suara huruf ${String.fromCharCode(runes[i])} secara ringan agar tidak terdengar samar.',
          color: qalqalahColor,
        );
      }
    }

    // Intra-word Nun sukun followed by Ikhfa letter
    for (int i = 0; i < runes.length; i++) {
      if (runes[i] == 0x0646) {
        final bool nextIsSukun = i + 1 < runes.length &&
            (runes[i + 1] == 0x0652 || runes[i + 1] == 0x06E1);
        final int searchFrom = nextIsSukun ? i + 2 : i + 1;
        // Also in Uthmani script, bare Nun without harakah before an Ikhfa letter indicates Ikhfa
        final bool nextIsBareLetter = i + 1 < runes.length &&
            _isBaseArabicLetter(runes[i + 1]);
        if (nextIsSukun || nextIsBareLetter) {
          for (int j = searchFrom; j < runes.length; j++) {
            if (_isBaseArabicLetter(runes[j])) {
              if (_ikhfaLetters.contains(runes[j])) {
                return const MushafTajwidRuleInfo(
                  type: MushafTajwidRuleType.ikhfa,
                  code: 'Ik',
                  titleId: 'Ikhfa Haqiqi (2 Harakat)',
                  titleEn: 'Ikhfa Haqiqi',
                  explanationId:
                      'Samarkan bunyi nun mati selama 2 harakat bersiap ke huruf setelahnya.',
                  color: ikhfaColor,
                );
              }
              break;
            }
          }
        }
      }
    }

    return const MushafTajwidRuleInfo(
      type: MushafTajwidRuleType.none,
      code: '',
      titleId: '',
      titleEn: '',
      explanationId: '',
      color: Colors.transparent,
    );
  }

  static bool _endsWithNunSukunOrTanwin(List<int> runes) {
    if (runes.isEmpty) return false;
    for (int i = runes.length - 1; i >= 0 && i >= runes.length - 3; i--) {
      final r = runes[i];
      if (r == 0x064B || r == 0x064C || r == 0x064D) return true; // tanwin
      if (r == 0x0646 &&
          (i == runes.length - 1 ||
              (i + 1 < runes.length &&
                  (runes[i + 1] == 0x0652 || runes[i + 1] == 0x06E1)))) {
        return true;
      }
    }
    return false;
  }

  static const Map<int, String> _consonants = {
    0x0621: "'",
    0x0622: "ā",
    0x0623: "'",
    0x0624: "'",
    0x0625: "'",
    0x0626: "'",
    0x0627: "ā",
    0x0628: "b",
    0x0629: "t",
    0x062A: "t",
    0x062B: "ts",
    0x062C: "j",
    0x062D: "ḥ",
    0x062E: "kh",
    0x062F: "d",
    0x0630: "dz",
    0x0631: "r",
    0x0632: "z",
    0x0633: "s",
    0x0634: "sy",
    0x0635: "ṣ",
    0x0636: "ḍ",
    0x0637: "ṭ",
    0x0638: "ẓ",
    0x0639: "'",
    0x063A: "gh",
    0x0641: "f",
    0x0642: "q",
    0x0643: "k",
    0x0644: "l",
    0x0645: "m",
    0x0646: "n",
    0x0647: "h",
    0x0648: "w",
    0x0649: "ā",
    0x064A: "y",
    0x0671: "a",
  };

  /// Rule-based offline Indonesian phonetic transliteration for any Uthmani Arabic word.
  static String transliterateUthmaniWord(String word) {
    final cleaned = word
        .replaceAll(RegExp(r'[\u06D6-\u06ED\u06DD\u06DE\u0640]'), '')
        .trim();
    if (cleaned.isEmpty) return '';

    final runes = cleaned.runes.toList(growable: false);
    final out = StringBuffer();

    for (int i = 0; i < runes.length; i++) {
      final int r = runes[i];
      if (!_consonants.containsKey(r)) continue;

      bool hasShaddah = false;
      bool hasFatha = false;
      bool hasKasra = false;
      bool hasDamma = false;
      bool hasSukun = false;
      bool hasTanwinFath = false;
      bool hasTanwinDamm = false;
      bool hasTanwinKasr = false;
      bool hasDaggerAlif = false;

      int j = i + 1;
      while (j < runes.length && !_consonants.containsKey(runes[j])) {
        final m = runes[j];
        if (m == 0x0651) hasShaddah = true;
        if (m == 0x064E) hasFatha = true;
        if (m == 0x0650) hasKasra = true;
        if (m == 0x064F) hasDamma = true;
        if (m == 0x0652 || m == 0x06E1) hasSukun = true;
        if (m == 0x064B) hasTanwinFath = true;
        if (m == 0x064C) hasTanwinDamm = true;
        if (m == 0x064D) hasTanwinKasr = true;
        if (m == 0x0670) hasDaggerAlif = true;
        j++;
      }

      // Alif / Waw / Ya acting purely as silent long vowel after previous harakah
      final bool isBareAlif =
          (r == 0x0627 || r == 0x0649 || r == 0x0671) &&
              !hasFatha &&
              !hasKasra &&
              !hasDamma &&
              !hasSukun &&
              !hasTanwinFath;
      if (isBareAlif && i > 0) {
        if (!hasDaggerAlif) {
          i = j - 1;
          continue;
        }
      }

      // Silent Ya or Waw used as mad carrier
      final bool isMadWaw =
          r == 0x0648 && i > 0 && !hasFatha && !hasKasra && !hasDamma && !hasSukun;
      final bool isMadYa =
          r == 0x064A && i > 0 && !hasFatha && !hasKasra && !hasDamma && !hasSukun;
      if (isMadWaw) {
        out.write('ū');
        i = j - 1;
        continue;
      }
      if (isMadYa) {
        out.write('ī');
        i = j - 1;
        continue;
      }

      String cons = _consonants[r]!;
      // Ta marbuta at word end behaves as 'h'
      if (r == 0x0629 && j >= runes.length) {
        cons = 'h';
      }
      if (r == 0x0627 && i == 0 && (hasFatha || hasKasra || hasDamma)) {
        cons = '';
      }

      out.write(cons);
      if (hasShaddah && cons.isNotEmpty) {
        out.write(cons.substring(0, 1));
      }

      if (hasFatha) {
        out.write(hasDaggerAlif ? 'ā' : 'a');
      } else if (hasKasra) {
        out.write('i');
      } else if (hasDamma) {
        out.write('u');
      } else if (hasTanwinFath) {
        out.write('an');
      } else if (hasTanwinKasr) {
        out.write('in');
      } else if (hasTanwinDamm) {
        out.write('un');
      } else if (hasDaggerAlif) {
        out.write('ā');
      } else if (r == 0x0627 && i == 0 && runes.length > 1) {
        out.write('a');
      }

      i = j - 1;
    }

    final text = out.toString().replaceAll("āā", "ā").replaceAll("īī", "ī");
    return text.isEmpty ? cleaned : text;
  }
}

/// Word-by-word metadata parsed from Quran.com v4 or synthesized offline.
class MushafWordGloss {
  final int surah;
  final int ayah;
  final int wordIndex1;
  final String arabicText;
  final String transliteration;
  final String translation;

  const MushafWordGloss({
    required this.surah,
    required this.ayah,
    required this.wordIndex1,
    required this.arabicText,
    required this.transliteration,
    required this.translation,
  });
}

class MushafPageWordData {
  final int page;
  final Map<String, MushafWordGloss> wordsByKey; // '$s:$a:$w1'
  final Map<String, String> ayahTranslations; // '$s:$a'

  const MushafPageWordData({
    required this.page,
    required this.wordsByKey,
    required this.ayahTranslations,
  });
}

/// Active word being inspected by the floating Smart Lens / Multimedia Pen.
class MushafLensTarget {
  final int page;
  final int surah;
  final int ayah;
  final int wordIndex1;
  final String arabicWord;
  final String transliteration;
  final String wordTranslation;
  final String? ayahTranslation;
  final MushafTajwidRuleInfo tajwid;

  const MushafLensTarget({
    required this.page,
    required this.surah,
    required this.ayah,
    required this.wordIndex1,
    required this.arabicWord,
    required this.transliteration,
    required this.wordTranslation,
    this.ayahTranslation,
    required this.tajwid,
  });

  String get wordKey => '$surah:$ayah:$wordIndex1';
}

/// One color block on a printed 15-line Mushaf page (Al-Qosbah K1..K4 Tikrar style).
class MushafColorBlock {
  final int blockIndex; // 0..3 (K1..K4)
  final String code; // 'K1'..'K4'
  final Color color;
  final List<int> lineNumbers;
  final List<int> wordIndices; // indices in QvpPage.words
  final Set<int> starterWordIndices; // opening words preserved when concealed
  final List<({int surah, int ayah, String arabicStarter})> ayahStarters;
  final double bandTop; // Qvp view coords
  final double bandBottom;

  const MushafColorBlock({
    required this.blockIndex,
    required this.code,
    required this.color,
    required this.lineNumbers,
    required this.wordIndices,
    required this.starterWordIndices,
    required this.ayahStarters,
    required this.bandTop,
    required this.bandBottom,
  });
}

/// Coordinates all interactive Al-Qosbah / Al-Jazeerah study features on the Mushaf:
/// - Color Hafalan Blocks (K1..K4) & "Awalan Ayat" block masking (Tikrar)
/// - Direct Tajweed coloring on vector Mushaf ink + rule popup codes
/// - "Mode Pen 3x" auto-loop & Smart Word Lens (Transliteration + Word Translation + Tajweed)
/// - Twin-Pane Kitab Companion & Page Audio QR Deep Linking (?p=...)
class MushafStudyLensService {
  MushafStudyLensService._();
  static final MushafStudyLensService instance = MushafStudyLensService._();

  static const List<Color> blockPalette = [
    Color(0xFF10B981), // K1 Emerald
    Color(0xFF0EA5E9), // K2 Sky Blue
    Color(0xFFE11D48), // K3 Rose
    Color(0xFFF59E0B), // K4 Amber Gold
  ];

  static const String _prefShowBlocks = 'mushaf_study_blocks_v1';
  static const String _prefShowTajwid = 'mushaf_study_tajwid_v1';
  static const String _prefPenMode = 'mushaf_study_pen_mode_v1';
  static const String _prefMemorizedBlocks = 'mushaf_memorized_blocks_v1';

  final ValueNotifier<bool> showColorBlocksNotifier = ValueNotifier<bool>(false);
  final ValueNotifier<bool> showTajwidColorsNotifier = ValueNotifier<bool>(false);
  final ValueNotifier<bool> penModeEnabledNotifier = ValueNotifier<bool>(false);
  final ValueNotifier<bool> kitabPanelOpenNotifier = ValueNotifier<bool>(false);
  final ValueNotifier<MushafLensTarget?> activeLensWordNotifier =
      ValueNotifier<MushafLensTarget?>(null);
  final ValueNotifier<int> concealedBlocksRevision = ValueNotifier<int>(0);
  final ValueNotifier<int> pageDataRevision = ValueNotifier<int>(0);

  final Map<int, Set<int>> _concealedBlocksByPage = {};
  final Set<String> _memorizedBlockKeys = {}; // '$page:$blockIndex'
  final Map<String, MushafPageWordData> _pageCache = {};
  final Map<String, Future<MushafPageWordData?>> _inFlight = {};

  bool get showColorBlocks => showColorBlocksNotifier.value;
  bool get showTajwidColors => showTajwidColorsNotifier.value;
  bool get penModeEnabled => penModeEnabledNotifier.value;
  bool get kitabPanelOpen => kitabPanelOpenNotifier.value;

  Future<void> loadPreferences() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      showColorBlocksNotifier.value = prefs.getBool(_prefShowBlocks) ?? false;
      showTajwidColorsNotifier.value = prefs.getBool(_prefShowTajwid) ?? false;
      penModeEnabledNotifier.value = prefs.getBool(_prefPenMode) ?? false;
      final mem = prefs.getStringList(_prefMemorizedBlocks);
      if (mem != null) {
        _memorizedBlockKeys
          ..clear()
          ..addAll(mem);
      } else {
        _memorizedBlockKeys.clear();
      }
    } catch (_) {}
  }

  /// Clears in-memory Hifz/Lens concealments and reloads clean defaults.
  Future<void> resetAll() async {
    _memorizedBlockKeys.clear();
    _concealedBlocksByPage.clear();
    concealedBlocksRevision.value++;
    pageDataRevision.value++;
    await loadPreferences();
  }

  Future<void> setShowColorBlocks(bool v) async {
    showColorBlocksNotifier.value = v;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_prefShowBlocks, v);
    } catch (_) {}
  }

  Future<void> setShowTajwidColors(bool v) async {
    showTajwidColorsNotifier.value = v;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_prefShowTajwid, v);
    } catch (_) {}
  }

  Future<void> setPenModeEnabled(bool v) async {
    penModeEnabledNotifier.value = v;
    if (!v) {
      activeLensWordNotifier.value = null;
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_prefPenMode, v);
    } catch (_) {}
  }

  void setKitabPanelOpen(bool v) {
    kitabPanelOpenNotifier.value = v;
  }

  bool isBlockConcealed(int page, int blockIndex) =>
      _concealedBlocksByPage[page]?.contains(blockIndex) ?? false;

  Set<int> concealedBlocksForPage(int page) =>
      Set<int>.unmodifiable(_concealedBlocksByPage[page] ?? const {});

  void toggleBlockConcealed(int page, int blockIndex) {
    final set = _concealedBlocksByPage.putIfAbsent(page, () => {});
    if (!set.add(blockIndex)) {
      set.remove(blockIndex);
    }
    if (!showColorBlocksNotifier.value && set.isNotEmpty) {
      showColorBlocksNotifier.value = true;
    }
    concealedBlocksRevision.value++;
  }

  void revealAllBlocksOnPage(int page) {
    if (_concealedBlocksByPage.remove(page) != null) {
      concealedBlocksRevision.value++;
    }
  }

  bool isBlockMemorized(int page, int blockIndex) =>
      _memorizedBlockKeys.contains('$page:$blockIndex');

  Future<void> toggleBlockMemorized(int page, int blockIndex) async {
    final key = '$page:$blockIndex';
    if (!_memorizedBlockKeys.add(key)) {
      _memorizedBlockKeys.remove(key);
    }
    concealedBlocksRevision.value++;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(
        _prefMemorizedBlocks,
        _memorizedBlockKeys.toList(growable: false),
      );
    } catch (_) {}
  }

  void clearLens() {
    activeLensWordNotifier.value = null;
  }

  /// Inspects a word, immediately emitting offline Latin + Tajweed metadata and
  /// asynchronously enriching with Quran.com word-by-word Indonesian/English glosses.
  MushafLensTarget inspectWord({
    required int page,
    required int surah,
    required int ayah,
    required int wordIndex1,
    required String arabicWord,
    String? nextArabicWord,
    bool openLens = true,
  }) {
    final tajwid = MushafTajwidAndLatinAnalyzer.analyzeWord(
      arabicWord,
      nextArabicWord: nextArabicWord,
    );
    final ed = QuranTranslationService.instance.currentEdition;
    final cacheKey = '${ed.id}:$page';
    final cachedPage = _pageCache[cacheKey];
    final wordKey = '$surah:$ayah:$wordIndex1';
    final ayahKey = '$surah:$ayah';
    final gloss = cachedPage?.wordsByKey[wordKey];
    final String? cachedAyahTrans = cachedPage?.ayahTranslations[ayahKey];

    final target = MushafLensTarget(
      page: page,
      surah: surah,
      ayah: ayah,
      wordIndex1: wordIndex1,
      arabicWord: arabicWord,
      transliteration: (gloss != null && gloss.transliteration.isNotEmpty)
          ? gloss.transliteration
          : MushafTajwidAndLatinAnalyzer.transliterateUthmaniWord(arabicWord),
      wordTranslation: gloss?.translation ?? '',
      ayahTranslation: cachedAyahTrans,
      tajwid: tajwid,
    );

    if (openLens) {
      activeLensWordNotifier.value = target;
    }

    // Lazily enrich with online word-by-word gloss if page isn't cached yet
    if (cachedPage == null) {
      fetchPageStudyData(page).then((loaded) {
        if (loaded == null) return;
        final current = activeLensWordNotifier.value;
        if (current != null &&
            current.page == page &&
            current.wordKey == wordKey) {
          final updatedGloss = loaded.wordsByKey[wordKey];
          final updatedAyah = loaded.ayahTranslations[ayahKey];
          if (updatedGloss != null || updatedAyah != null) {
            activeLensWordNotifier.value = MushafLensTarget(
              page: page,
              surah: surah,
              ayah: ayah,
              wordIndex1: wordIndex1,
              arabicWord: arabicWord,
              transliteration:
                  (updatedGloss != null && updatedGloss.transliteration.isNotEmpty)
                      ? updatedGloss.transliteration
                      : current.transliteration,
              wordTranslation: updatedGloss?.translation ?? current.wordTranslation,
              ayahTranslation: updatedAyah ?? current.ayahTranslation,
              tajwid: tajwid,
            );
          }
        }
      });
    }

    return target;
  }

  MushafPageWordData? getCachedPageStudyData(int page) {
    final ed = QuranTranslationService.instance.currentEdition;
    return _pageCache['${ed.id}:$page'];
  }

  /// Fetches & caches word-by-word transliteration + translation + full verse translations
  /// for every word on [pageNumber] via Quran.com API v4.
  Future<MushafPageWordData?> fetchPageStudyData(int pageNumber) async {
    final ed = QuranTranslationService.instance.currentEdition;
    final key = '${ed.id}:$pageNumber';
    final existing = _pageCache[key];
    if (existing != null) return existing;

    final pending = _inFlight[key];
    if (pending != null) return pending;

    final future = _doFetchPageStudyData(pageNumber, ed, key);
    _inFlight[key] = future;
    try {
      return await future;
    } finally {
      _inFlight.remove(key);
    }
  }

  Future<MushafPageWordData?> _doFetchPageStudyData(
    int pageNumber,
    TranslationEdition ed,
    String key,
  ) async {
    try {
      final rawJson = await _loadOrFetchPageJson(pageNumber, ed);
      if (rawJson == null) return null;

      final decoded = jsonDecode(rawJson);
      final verses = decoded['verses'] as List?;
      if (verses == null) return null;

      final wordsMap = <String, MushafWordGloss>{};
      final ayahTransMap = <String, String>{};

      for (final v in verses) {
        final vKey = (v['verse_key'] ?? '').toString();
        final parts = vKey.split(':');
        if (parts.length != 2) continue;
        final s = int.tryParse(parts[0]);
        final a = int.tryParse(parts[1]);
        if (s == null || a == null) continue;

        final transList = v['translations'] as List?;
        if (transList != null && transList.isNotEmpty) {
          final cleanAyah = QuranTranslationService.instance.cleanText(
            (transList.first['text'] ?? '').toString(),
          );
          if (cleanAyah.isNotEmpty) {
            ayahTransMap['$s:$a'] = cleanAyah;
          }
        }

        final wordsList = v['words'] as List?;
        if (wordsList != null) {
          int wCounter = 0;
          for (final wItem in wordsList) {
            final charType = (wItem['char_type_name'] ?? 'word').toString();
            if (charType == 'end') continue;
            wCounter++;
            final int pos = (wItem['position'] as int?) ?? wCounter;
            final String ar = (wItem['text_uthmani'] ?? wItem['text'] ?? '').toString();
            final String trLit =
                (wItem['transliteration']?['text'] ?? '').toString();
            final String trWord =
                QuranTranslationService.instance.cleanText(
                  (wItem['translation']?['text'] ?? '').toString(),
                );
            wordsMap['$s:$a:$pos'] = MushafWordGloss(
              surah: s,
              ayah: a,
              wordIndex1: pos,
              arabicText: ar,
              transliteration: trLit,
              translation: trWord,
            );
          }
        }
      }

      final result = MushafPageWordData(
        page: pageNumber,
        wordsByKey: wordsMap,
        ayahTranslations: ayahTransMap,
      );
      _pageCache[key] = result;
      if (_pageCache.length > 35) {
        _pageCache.remove(_pageCache.keys.first);
      }
      pageDataRevision.value++;
      return result;
    } catch (e) {
      debugPrint('[MushafStudyLensService] fetch error p.$pageNumber: $e');
      return null;
    }
  }

  Future<String?> _loadOrFetchPageJson(
    int pageNumber,
    TranslationEdition ed,
  ) async {
    final fileName = 'wbw_${ed.id}_p$pageNumber.json';
    if (!kIsWeb) {
      try {
        final dir = await getApplicationDocumentsDirectory();
        final file = File('${dir.path}/$fileName');
        if (await file.exists()) {
          return await file.readAsString();
        }
      } catch (_) {}
    }

    final wordLang = ed.languageCode == 'id' || ed.languageCode == 'en'
        ? ed.languageCode
        : 'en';
    final uri = Uri.https(
      'api.quran.com',
      '/api/v4/verses/by_page/$pageNumber',
      {
        'language': wordLang,
        'words': 'true',
        'word_fields': 'text_uthmani,transliteration,translation',
        'translations': '${ed.quranComId}',
        'per_page': '50',
      },
    );
    final res = await http.get(uri).timeout(const Duration(seconds: 9));
    if (res.statusCode == 200) {
      if (!kIsWeb) {
        try {
          final dir = await getApplicationDocumentsDirectory();
          final file = File('${dir.path}/$fileName');
          await file.writeAsString(res.body);
        } catch (_) {}
      }
      return res.body;
    }
    return null;
  }

  /// Builds 4 Al-Qosbah style color blocks (`K1`..`K4`) for any [QvpPage], mapping
  /// lines, word indices, opening starter cues ("Awalan Ayat"), and view coordinates.
  static List<MushafColorBlock> buildBlocksForPage(
    QvpPage page, {
    QvpLayout? layout,
  }) {
    if (page.isDisposed) return const [];
    final textLines = page.lines
        .where((l) => !l.isHeader && l.nWords > 0)
        .toList(growable: false);
    if (textLines.isEmpty) return const [];

    final int blockCount = textLines.length >= 8
        ? 4
        : textLines.length.clamp(1, 4);
    final double linesPerBlock = textLines.length / blockCount;

    final List<MushafColorBlock> blocks = [];
    for (int b = 0; b < blockCount; b++) {
      final int startIdx = (b * linesPerBlock).floor();
      final int endIdx = b == blockCount - 1
          ? textLines.length
          : ((b + 1) * linesPerBlock).floor();
      if (endIdx <= startIdx) continue;

      final sliceLines = textLines.sublist(startIdx, endIdx);
      final lineNumSet = {for (final l in sliceLines) l.lineNumber};
      double top = double.infinity;
      double bottom = double.negativeInfinity;

      final wordIndices = <int>[];
      final starterWordIndices = <int>{};
      final ayahStarters = <({int surah, int ayah, String arabicStarter})>[];
      final seenAyahKeys = <String>{};

      for (int wi = 0; wi < page.words.length; wi++) {
        final w = page.words[wi];
        if (!lineNumSet.contains(w.line)) continue;
        wordIndices.add(wi);

        final box = page.wordBoxView(wi, layout: layout);
        if (box.y0 < top) top = box.y0;
        if (box.y1 > bottom) bottom = box.y1;

        // Preserve first 2 words of each Ayah (or first word inside block) as "Awalan Ayat"
        if (w.word <= 2) {
          starterWordIndices.add(wi);
        }
        if (seenAyahKeys.add(w.ayahKey)) {
          starterWordIndices.add(wi);
          final secondWord = (wi + 1 < page.words.length &&
                  page.words[wi + 1].surah == w.surah &&
                  page.words[wi + 1].ayah == w.ayah)
              ? ' ${page.words[wi + 1].text}'
              : '';
          ayahStarters.add((
            surah: w.surah,
            ayah: w.ayah,
            arabicStarter: '${w.text}$secondWord...',
          ));
        }
      }

      if (wordIndices.isEmpty) continue;
      final double paddedTop = top.isFinite ? (top - 2.0) : 0.0;
      final double paddedBottom = bottom.isFinite ? (bottom + 2.0) : 0.0;
      blocks.add(
        MushafColorBlock(
          blockIndex: b,
          code: 'K${b + 1}',
          color: blockPalette[b % blockPalette.length],
          lineNumbers: lineNumSet.toList(growable: false),
          wordIndices: wordIndices,
          starterWordIndices: starterWordIndices,
          ayahStarters: ayahStarters,
          bandTop: paddedTop,
          bandBottom: paddedBottom,
        ),
      );
    }

    return blocks;
  }

  /// Computes which words on [page] should be hidden by K1..K4 Al-Qosbah block masking
  /// (concealing every word inside concealed blocks while keeping `Awalan Ayat` visible).
  List<int> concealedWordIndicesForPage(QvpPage page) {
    final concealed = _concealedBlocksByPage[page.page];
    if (concealed == null || concealed.isEmpty) return const [];
    final blocks = buildBlocksForPage(page);
    final hidden = <int>[];
    for (final blk in blocks) {
      if (!concealed.contains(blk.blockIndex)) continue;
      for (final wi in blk.wordIndices) {
        if (!blk.starterWordIndices.contains(wi)) {
          hidden.add(wi);
        }
      }
    }
    return hidden;
  }

  /// Generates shareable QR URL encoding page, surah, and ayah coordinates.
  static String buildPageQrUrl(int page, {int? surah, int? ayah}) {
    final base = kIsWeb && Uri.base.host.isNotEmpty
        ? Uri.base.origin
        : 'https://mi-qro.vercel.app';
    final qp = <String, String>{'p': '$page'};
    if (surah != null && surah > 0) qp['s'] = '$surah';
    if (ayah != null && ayah > 0) qp['a'] = '$ayah';
    return Uri.parse(base).replace(queryParameters: qp).toString();
  }
}
