import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'highlighting_controller.dart';

/// Represents a bite-sized memorization block inside a Surah (e.g., Al-Kahf Blok 1: Ayah 1–5).
@immutable
class HafizGuidedBlock {
  final int surah;
  final int startAyah;
  final int endAyah;
  final int blockIndex; // 1-based
  final int totalBlocks;

  const HafizGuidedBlock({
    required this.surah,
    required this.startAyah,
    required this.endAyah,
    required this.blockIndex,
    required this.totalBlocks,
  });

  String get key => '${surah}_${startAyah}_$endAyah';
  int get ayahCount => (endAyah - startAyah + 1).clamp(1, 286);

  /// Splits any Surah into manageable memorization blocks.
  /// Short surahs (<= 8 ayahs) stay as a single block; medium/long surahs use ~5 ayahs/block.
  static List<HafizGuidedBlock> computeBlocksForSurah(
    int surah, {
    int preferredBlockSize = 5,
  }) {
    final totalAyahs = QuranMetadata.getAyahCount(surah).clamp(1, 286);
    if (totalAyahs <= 8) {
      return [
        HafizGuidedBlock(
          surah: surah,
          startAyah: 1,
          endAyah: totalAyahs,
          blockIndex: 1,
          totalBlocks: 1,
        ),
      ];
    }
    final size = preferredBlockSize.clamp(3, 10);
    final totalBlocks = (totalAyahs / size).ceil();
    final result = <HafizGuidedBlock>[];
    for (int i = 0; i < totalBlocks; i++) {
      final s = i * size + 1;
      final e = math.min(totalAyahs, s + size - 1);
      result.add(
        HafizGuidedBlock(
          surah: surah,
          startAyah: s,
          endAyah: e,
          blockIndex: i + 1,
          totalBlocks: totalBlocks,
        ),
      );
    }
    return result;
  }

  /// Finds the block containing [ayah] inside [surah].
  static HafizGuidedBlock findBlockForAyah(int surah, int ayah) {
    final blocks = computeBlocksForSurah(surah);
    for (final b in blocks) {
      if (ayah >= b.startAyah && ayah <= b.endAyah) return b;
    }
    return blocks.first;
  }
}

/// Result of a single-ayah voice memorization check in Guided Exam mode.
class GuidedAyahTestResult {
  /// Score deduction (percentage points) applied for each AI-detected mistake.
  static const int penaltyPerMistakePercent = 5;

  /// Live session star-point deduction applied for each AI-detected mistake.
  static const int penaltyPerMistakePoints = 5;

  final int surah;
  final int ayah;
  final List<String> words;
  final Set<int> aiMatchedWordIndices;
  final Set<int> hintedWordIndices;
  final int mistakeCount;
  final bool usedAiScoring;
  final bool peekedFullAyah;
  final bool peekedOpening;
  final bool playedFullAudio;
  final bool playedOpeningAudio;
  final double userDurationSec;
  final double estimatedQariSec;
  final Uint8List? recordedWavBytes;

  const GuidedAyahTestResult({
    required this.surah,
    required this.ayah,
    required this.words,
    required this.aiMatchedWordIndices,
    this.hintedWordIndices = const {},
    this.mistakeCount = 0,
    this.usedAiScoring = true,
    this.peekedFullAyah = false,
    this.peekedOpening = false,
    this.playedFullAudio = false,
    this.playedOpeningAudio = false,
    required this.userDurationSec,
    required this.estimatedQariSec,
    this.recordedWavBytes,
  });

  int get totalWords => words.length;

  int get mistakePenaltyPercent =>
      (mistakeCount * penaltyPerMistakePercent).clamp(0, 100);

  int get hintCount =>
      (peekedFullAyah ? 1 : 0) +
      (peekedOpening ? 1 : 0) +
      (playedFullAudio ? 1 : 0) +
      (playedOpeningAudio ? 1 : 0);

  /// Real AI word-level accuracy (0..100%) when Sherpa-ONNX matched words;
  /// transparent voice-duration coverage fallback if offline without AI model.
  /// Deducts 5% per AI-detected mistake plus transparent hint penalties.
  int get accuracyPercent {
    if (totalWords == 0) return 0;
    double rawPct;
    if (usedAiScoring) {
      rawPct = (aiMatchedWordIndices.length / totalWords) * 100.0;
    } else {
      final ref = math.max(1.5, estimatedQariSec);
      rawPct = (userDurationSec / ref).clamp(0.0, 1.0) * 100.0;
    }
    // Deduct score for detected recitation mistakes
    rawPct -= mistakeCount * penaltyPerMistakePercent;
    // Gentle transparent penalty for visual/audio hints used during test
    if (peekedFullAyah) rawPct -= 15.0;
    if (peekedOpening) rawPct -= 6.0;
    if (playedFullAudio) rawPct -= 10.0;
    if (playedOpeningAudio) rawPct -= 4.0;
    return rawPct.round().clamp(0, 100);
  }

  /// Indices of words missed by AI (used for heatmap weak-spot logging).
  List<int> get missedWordIndices {
    if (!usedAiScoring) return const [];
    final missed = <int>[];
    for (int i = 0; i < words.length; i++) {
      if (!aiMatchedWordIndices.contains(i)) {
        missed.add(i);
      }
    }
    return missed;
  }

  int get starsEarned {
    final s = accuracyPercent;
    if (s >= 90) return 3;
    if (s >= 70) return 2;
    if (s >= 45) return 1;
    return 0;
  }
}

/// Lightweight Arabic phonetic/script comparison helper used to detect clearly
/// wrong spoken words from live Sherpa-ONNX transcripts even before the tracker
/// advances past the current expected word.
class HafizVoiceMistakeHelper {
  static final RegExp _arabicDiacriticsAndMarks = RegExp(
    r'[\u0610-\u061A\u064B-\u065F\u0670\u06D6-\u06ED\u0640]',
  );
  static final RegExp _nonArabicLetters = RegExp(r'[^\u0621-\u063A\u0641-\u064A\s]');

  /// Strips harakat, tatweel, Quranic pause marks, and normalizes hamza/alef/teh forms.
  static String normalizeArabic(String input) {
    var s = input
        .replaceAll('\u0671', '\u0627') // Alef Wasla -> Alef
        .replaceAll(_arabicDiacriticsAndMarks, '')
        .replaceAll(RegExp(r'[أإآ]'), 'ا')
        .replaceAll('ى', 'ي')
        .replaceAll('ة', 'ه')
        .replaceAll('ؤ', 'و')
        .replaceAll('ئ', 'ي')
        .replaceAll(_nonArabicLetters, ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    return s;
  }

  /// Returns normalized Levenshtein similarity in `[0.0, 1.0]`.
  static double similarity(String a, String b) {
    final na = normalizeArabic(a).replaceAll(' ', '');
    final nb = normalizeArabic(b).replaceAll(' ', '');
    if (na.isEmpty || nb.isEmpty) return 0.0;
    if (na == nb) return 1.0;
    final int m = na.length;
    final int n = nb.length;
    final prev = List<int>.generate(n + 1, (j) => j);
    final curr = List<int>.filled(n + 1, 0);
    for (int i = 1; i <= m; i++) {
      curr[0] = i;
      for (int j = 1; j <= n; j++) {
        final cost = na.codeUnitAt(i - 1) == nb.codeUnitAt(j - 1) ? 0 : 1;
        curr[j] = math.min(
          math.min(curr[j - 1] + 1, prev[j] + 1),
          prev[j - 1] + cost,
        );
      }
      for (int j = 0; j <= n; j++) {
        prev[j] = curr[j];
      }
    }
    final dist = prev[n];
    return 1.0 - (dist / math.max(m, n));
  }

  /// Returns `true` when [spokenSuffix] contains a clearly spoken Arabic word
  /// (`>= 3` letters) that does NOT resemble any of [acceptableTargetWords].
  ///
  /// Conservative threshold (`< 0.42` similarity) avoids false positives on
  /// mild accent variations or partial words while catching real wrong words.
  static bool isClearWrongSpokenWord({
    required String spokenSuffix,
    required List<String> acceptableTargetWords,
  }) {
    final normSpoken = normalizeArabic(spokenSuffix);
    if (normSpoken.isEmpty) return false;
    final tokens = normSpoken
        .split(' ')
        .where((t) => t.length >= 3)
        .toList(growable: false);
    if (tokens.isEmpty) return false;

    final String latestToken = tokens.last;
    final List<String> targets = acceptableTargetWords
        .map(normalizeArabic)
        .where((t) => t.isNotEmpty)
        .toList(growable: false);
    if (targets.isEmpty) return false;

    for (final target in targets) {
      if (target.contains(latestToken) || latestToken.contains(target)) {
        return false;
      }
      if (similarity(latestToken, target) >= 0.42) {
        return false;
      }
    }
    return true;
  }
}

/// Persistent store for the 3-Step Guided Memorization Studio (stars, recent block, completed blocks).
class HafizGuidedSessionStore extends ChangeNotifier {
  HafizGuidedSessionStore._();
  static final HafizGuidedSessionStore instance = HafizGuidedSessionStore._();

  static const String _prefKey = 'hafiz_guided_studio_v1';

  bool _loaded = false;
  int _totalStars = 0;
  int _lastSurah = 1; // Default Al-Fatihah
  int _lastStartAyah = 1;
  int _lastEndAyah = 7;
  String _lastStepMode = 'simak'; // 'simak' | 'ziyadah' | 'murojaah' | 'uji'
  int _lastUpdatedAtMs = 0;
  final Set<String> _completedBlocks = <String>{};

  int get totalStars => _totalStars;
  int get lastSurah => _lastSurah;
  int get lastStartAyah => _lastStartAyah;
  int get lastEndAyah => _lastEndAyah;
  String get lastStepMode => _lastStepMode;
  int get lastUpdatedAtMs => _lastUpdatedAtMs;
  Set<String> get completedBlocks => Set.unmodifiable(_completedBlocks);

  bool isBlockCompleted(int surah, int startAyah, int endAyah) =>
      _completedBlocks.contains('${surah}_${startAyah}_$endAyah');

  int completedBlocksCountForSurah(int surah) {
    final prefix = '${surah}_';
    return _completedBlocks.where((k) => k.startsWith(prefix)).length;
  }

  String lastUpdatedLabel({required bool isId}) {
    if (_lastUpdatedAtMs <= 0) {
      return isId ? 'Siap dimulai' : 'Ready to start';
    }
    final dt = DateTime.fromMillisecondsSinceEpoch(_lastUpdatedAtMs);
    final now = DateTime.now();
    if (dt.year == now.year && dt.month == now.month && dt.day == now.day) {
      return isId ? 'Hari ini' : 'Today';
    }
    final diffDays = now.difference(dt).inDays;
    if (diffDays <= 1) return isId ? 'Kemarin' : 'Yesterday';
    return isId ? '$diffDays hari lalu' : '$diffDays days ago';
  }

  String modeLabel({required bool isId}) {
    return switch (_lastStepMode) {
      'ziyadah' => isId ? 'Ziyadah' : 'Ziyadah',
      'murojaah' => isId ? 'Murojaah' : 'Murojaah',
      'uji' => isId ? 'Uji Setoran AI' : 'AI Recitation Test',
      _ => isId ? 'Simak & Ikuti' : 'Listen & Follow',
    };
  }

  Future<void> ensureLoaded() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_prefKey);
      if (raw != null && raw.isNotEmpty) {
        final m = jsonDecode(raw) as Map<String, dynamic>;
        _totalStars = (m['stars'] as num?)?.toInt() ?? 0;
        final s = (m['lastSurah'] as num?)?.toInt() ?? 1;
        _lastSurah = QuranMetadata.isValidSurah(s) ? s : 1;
        final maxA = QuranMetadata.getAyahCount(_lastSurah).clamp(1, 286);
        _lastStartAyah = ((m['lastStart'] as num?)?.toInt() ?? 1).clamp(1, maxA);
        _lastEndAyah =
            ((m['lastEnd'] as num?)?.toInt() ?? math.min(maxA, 7))
                .clamp(_lastStartAyah, maxA);
        _lastStepMode = (m['lastMode'] as String?) ?? 'simak';
        _lastUpdatedAtMs = (m['lastUpdatedAtMs'] as num?)?.toInt() ?? 0;
        final list = (m['completedBlocks'] as List<dynamic>?) ?? const [];
        _completedBlocks
          ..clear()
          ..addAll(list.whereType<String>());
      }
    } catch (_) {}
    notifyListeners();
  }

  Future<void> recordActivity({
    required int surah,
    required int startAyah,
    required int endAyah,
    required String stepMode,
    int addStars = 0,
    bool markBlockCompleted = false,
  }) async {
    await ensureLoaded();
    if (!QuranMetadata.isValidSurah(surah)) return;
    final maxA = QuranMetadata.getAyahCount(surah).clamp(1, 286);
    _lastSurah = surah;
    _lastStartAyah = startAyah.clamp(1, maxA);
    _lastEndAyah = endAyah.clamp(_lastStartAyah, maxA);
    _lastStepMode = stepMode;
    _lastUpdatedAtMs = DateTime.now().millisecondsSinceEpoch;
    if (addStars > 0) {
      _totalStars += addStars;
    }
    if (markBlockCompleted) {
      _completedBlocks.add('${_lastSurah}_${_lastStartAyah}_$_lastEndAyah');
    }
    notifyListeners();
    await _persist();
  }

  Future<void> _persist() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _prefKey,
        jsonEncode({
          'stars': _totalStars,
          'lastSurah': _lastSurah,
          'lastStart': _lastStartAyah,
          'lastEnd': _lastEndAyah,
          'lastMode': _lastStepMode,
          'lastUpdatedAtMs': _lastUpdatedAtMs,
          'completedBlocks': _completedBlocks.toList(),
        }),
      );
    } catch (_) {}
  }
}
