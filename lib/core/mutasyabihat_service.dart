import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:recite_quran/recite_quran.dart' as rq;

import 'highlighting_controller.dart' show QuranMetadata;

/// Classification of how two Quranic verses resemble each other (Mutasyabihat).
enum MutasyabihatKind {
  /// Similar opening words (*Fawatih al-Ayat*), e.g., وَلَقَدْ أَرْسَلْنَا / يَا أَيُّهَا الَّذِينَ آمَنُوا.
  opening,

  /// Similar closing words (*Khawatim al-Ayat*), e.g., عَلِيمٌ حَكِيمٌ vs عَزِيزٌ حَكِيمٌ.
  ending,

  /// High overall wording overlap across the verse body.
  body,
}

/// One similar-verse match discovered for a source ayah.
@immutable
class MutasyabihatMatch {
  final int surah;
  final int ayah;
  final List<String> words;
  final double similarity; // 0.0..1.0
  final MutasyabihatKind kind;
  final Set<int> sourceSharedWordIndices;
  final Set<int> targetSharedWordIndices;

  const MutasyabihatMatch({
    required this.surah,
    required this.ayah,
    required this.words,
    required this.similarity,
    required this.kind,
    required this.sourceSharedWordIndices,
    required this.targetSharedWordIndices,
  });

  String kindLabel({required bool isId}) {
    switch (kind) {
      case MutasyabihatKind.opening:
        return isId ? 'Mirip Awal Ayat' : 'Similar Opening';
      case MutasyabihatKind.ending:
        return isId ? 'Mirip Akhir Ayat (Khawatim)' : 'Similar Ending';
      case MutasyabihatKind.body:
        return isId ? 'Mirip Redaksi' : 'Similar Wording';
    }
  }
}

/// A trap drill question built from two Mutasyabihat verses so Huffaz practice
/// keeping the right Surah continuation without slipping into another Surah.
@immutable
class MutasyabihatDrillItem {
  final int targetSurah;
  final int targetAyah;
  final int trapSurah;
  final int trapAyah;
  final MutasyabihatKind kind;
  final String sharedCueText;
  final String targetFullText;
  final String trapFullText;
  final String correctContinuation;
  final List<String> choices;

  const MutasyabihatDrillItem({
    required this.targetSurah,
    required this.targetAyah,
    required this.trapSurah,
    required this.trapAyah,
    required this.kind,
    required this.sharedCueText,
    required this.targetFullText,
    required this.trapFullText,
    required this.correctContinuation,
    required this.choices,
  });
}

class _IndexedVerse {
  final int surah;
  final int ayah;
  final int packedKey;
  final List<String> displayWords;
  final List<String> normWords;
  final String openingKey;
  final String endingKey;

  const _IndexedVerse({
    required this.surah,
    required this.ayah,
    required this.packedKey,
    required this.displayWords,
    required this.normWords,
    required this.openingKey,
    required this.endingKey,
  });
}

/// 100% offline **Mutasyabihat (Similar Verses) Radar & Drill Engine**.
///
/// Builds a lightweight inverted n-gram & opening/ending index over the local
/// [rq.QuranRepository] once on demand (< 150ms) and answers similar-verse
/// lookups in O(candidates) with word-level diff highlighting.
class MutasyabihatService {
  MutasyabihatService._();
  static final MutasyabihatService instance = MutasyabihatService._();

  bool _indexed = false;
  final Map<int, _IndexedVerse> _versesByKey = {};
  final Map<String, List<int>> _trigramIndex = {};
  final Map<String, List<int>> _openingIndex = {};
  final Map<String, List<int>> _endingIndex = {};

  bool get isIndexed => _indexed;
  int get indexedVerseCount => _versesByKey.length;

  static int _pack(int surah, int ayah) => (surah << 10) | (ayah & 0x3FF);

  /// Normalizes Arabic Uthmani words into skeleton letters so diacritics,
  /// waqf marks, and alef variants don't hide genuine Mutasyabihat matches.
  static String normalizeWord(String raw) {
    if (raw.isEmpty) return '';
    final sb = StringBuffer();
    for (final rune in raw.runes) {
      // Strip diacritics, harakat, Uthmani pause/ornament marks & HafsSmart PUA
      if ((rune >= 0x0610 && rune <= 0x061A) ||
          (rune >= 0x064B && rune <= 0x065F) ||
          rune == 0x0670 ||
          (rune >= 0x06D6 && rune <= 0x06ED) ||
          rune == 0x0640 ||
          (rune >= 0xE000 && rune <= 0xF8FF) ||
          (rune >= 0xFC00 && rune <= 0xFDFF)) {
        continue;
      }
      // Normalize Alef / Hamza / Ya / Ta-Marbutah variants
      switch (rune) {
        case 0x0622: // آ
        case 0x0623: // أ
        case 0x0625: // إ
        case 0x0671: // ٱ
          sb.writeCharCode(0x0627); // ا
        case 0x0649: // ى
        case 0x0626: // ئ
          sb.writeCharCode(0x064A); // ي
        case 0x0629: // ة
          sb.writeCharCode(0x0647); // ه
        case 0x0624: // ؤ
          sb.writeCharCode(0x0648); // و
        default:
          if (rune >= 0x0621 && rune <= 0x064A) {
            sb.writeCharCode(rune);
          }
      }
    }
    return sb.toString();
  }

  /// Lazily indexes all available verses from [repository] once.
  void ensureIndexed(rq.QuranRepository repository) {
    if (_indexed && _versesByKey.isNotEmpty) return;
    _versesByKey.clear();
    _trigramIndex.clear();
    _openingIndex.clear();
    _endingIndex.clear();

    for (int s = 1; s <= 114; s++) {
      final totalAyahs = QuranMetadata.getAyahCount(s).clamp(1, 286);
      for (int a = 1; a <= totalAyahs; a++) {
        final v = repository.getVerse(s, a);
        if (v == null || v.uthmaniWords.isEmpty) continue;
        final display = v.uthmaniWords;
        final norm = <String>[];
        for (final w in display) {
          final n = normalizeWord(w);
          norm.add(n);
        }
        final nonEmpty = norm.where((w) => w.isNotEmpty).toList();
        if (nonEmpty.length < 2) continue;

        final key = _pack(s, a);
        final openKey = nonEmpty.length >= 3
            ? '${nonEmpty[0]} ${nonEmpty[1]} ${nonEmpty[2]}'
            : '${nonEmpty[0]} ${nonEmpty[1]}';
        final endKey = nonEmpty.length >= 2
            ? '${nonEmpty[nonEmpty.length - 2]} ${nonEmpty[nonEmpty.length - 1]}'
            : '';

        final entry = _IndexedVerse(
          surah: s,
          ayah: a,
          packedKey: key,
          displayWords: display,
          normWords: norm,
          openingKey: openKey,
          endingKey: endKey,
        );
        _versesByKey[key] = entry;

        if (openKey.isNotEmpty) {
          (_openingIndex[openKey] ??= <int>[]).add(key);
        }
        if (endKey.isNotEmpty && endKey.length >= 6) {
          (_endingIndex[endKey] ??= <int>[]).add(key);
        }
        // 3-word sliding window trigrams for body similarity
        if (nonEmpty.length >= 3) {
          final seen = <String>{};
          for (int i = 0; i <= nonEmpty.length - 3; i++) {
            final tri = '${nonEmpty[i]} ${nonEmpty[i + 1]} ${nonEmpty[i + 2]}';
            if (seen.add(tri)) {
              (_trigramIndex[tri] ??= <int>[]).add(key);
            }
          }
        }
      }
    }

    if (_versesByKey.isNotEmpty) {
      _indexed = true;
    }
  }

  /// Finds the top Mutasyabihat (similar) verses for `(surah, ayah)`.
  /// Excludes identical short Basmalah-only hits and prefers cross-surah traps.
  List<MutasyabihatMatch> findSimilarVerses(
    rq.QuranRepository repository,
    int surah,
    int ayah, {
    int maxResults = 6,
    double minSimilarity = 0.34,
  }) {
    ensureIndexed(repository);
    final src = _versesByKey[_pack(surah, ayah)];
    if (src == null) return const [];

    final srcClean = src.normWords.where((w) => w.isNotEmpty).toList();
    if (srcClean.length < 2) return const [];

    // Gather candidate packed keys from opening, ending, and trigram buckets
    final candidateKeys = <int>{};
    final openHits = _openingIndex[src.openingKey];
    if (openHits != null && openHits.length <= 60) {
      candidateKeys.addAll(openHits);
    }
    final endHits = _endingIndex[src.endingKey];
    if (endHits != null && endHits.length <= 80) {
      candidateKeys.addAll(endHits);
    }
    if (srcClean.length >= 3) {
      for (int i = 0; i <= srcClean.length - 3; i++) {
        final tri = '${srcClean[i]} ${srcClean[i + 1]} ${srcClean[i + 2]}';
        final bucket = _trigramIndex[tri];
        if (bucket != null && bucket.length <= 45) {
          candidateKeys.addAll(bucket);
        }
      }
    }
    candidateKeys.remove(src.packedKey);
    if (candidateKeys.isEmpty) return const [];

    final matches = <MutasyabihatMatch>[];
    final srcBag = srcClean.toSet();

    for (final cKey in candidateKeys) {
      final tgt = _versesByKey[cKey];
      if (tgt == null) continue;
      final tgtClean = tgt.normWords.where((w) => w.isNotEmpty).toList();
      if (tgtClean.length < 2) continue;

      final tgtBag = tgtClean.toSet();
      final sharedTokens = srcBag.intersection(tgtBag);
      if (sharedTokens.length < 2) continue;

      final double dice =
          (2.0 * sharedTokens.length) / (srcBag.length + tgtBag.length);
      final bool sameOpening = src.openingKey == tgt.openingKey;
      final bool sameEnding =
          src.endingKey.isNotEmpty && src.endingKey == tgt.endingKey;

      // Boost genuine opening/ending Mutasyabihat traps
      double score = dice;
      if (sameOpening) score = math.max(score, 0.56 + dice * 0.35);
      if (sameEnding) score = math.max(score, 0.46 + dice * 0.35);
      score = score.clamp(0.0, 1.0);

      if (score < minSimilarity) continue;

      // Classify dominant resemblance type
      final MutasyabihatKind kind;
      if (sameOpening && dice < 0.72) {
        kind = MutasyabihatKind.opening;
      } else if (sameEnding && !sameOpening && dice < 0.72) {
        kind = MutasyabihatKind.ending;
      } else {
        kind = MutasyabihatKind.body;
      }

      // Compute exact word-level shared indices for side-by-side diff coloring
      final srcSharedIdx = <int>{};
      final tgtSharedIdx = <int>{};
      for (int i = 0; i < src.normWords.length; i++) {
        if (sharedTokens.contains(src.normWords[i])) srcSharedIdx.add(i);
      }
      for (int i = 0; i < tgt.normWords.length; i++) {
        if (sharedTokens.contains(tgt.normWords[i])) tgtSharedIdx.add(i);
      }

      matches.add(MutasyabihatMatch(
        surah: tgt.surah,
        ayah: tgt.ayah,
        words: tgt.displayWords,
        similarity: score,
        kind: kind,
        sourceSharedWordIndices: srcSharedIdx,
        targetSharedWordIndices: tgtSharedIdx,
      ));
    }

    matches.sort((a, b) {
      // Slightly prefer cross-surah traps when scores are nearly tied
      final crossA = a.surah != surah ? 0.04 : 0.0;
      final crossB = b.surah != surah ? 0.04 : 0.0;
      return (b.similarity + crossB).compareTo(a.similarity + crossA);
    });

    return matches.take(maxResults).toList();
  }

  /// Scans a Surah range (`startAyah..endAyah`) and returns all verses that
  /// have at least one Mutasyabihat trap match.
  List<({int surah, int ayah, List<String> words, List<MutasyabihatMatch> matches})>
      scanBlockTraps(
    rq.QuranRepository repository, {
    required int surah,
    required int startAyah,
    required int endAyah,
    int maxPerVerse = 4,
  }) {
    ensureIndexed(repository);
    final results = <({
      int surah,
      int ayah,
      List<String> words,
      List<MutasyabihatMatch> matches,
    })>[];
    final maxA = QuranMetadata.getAyahCount(surah).clamp(1, 286);
    final sA = startAyah.clamp(1, maxA);
    final eA = endAyah.clamp(sA, maxA);
    for (int a = sA; a <= eA; a++) {
      final hits = findSimilarVerses(
        repository,
        surah,
        a,
        maxResults: maxPerVerse,
      );
      if (hits.isNotEmpty) {
        final v = repository.getVerse(surah, a);
        results.add((
          surah: surah,
          ayah: a,
          words: v?.uthmaniWords ?? const [],
          matches: hits,
        ));
      }
    }
    return results;
  }

  /// Generates interactive Mutasyabihat discrimination quiz items for a block
  /// (falling back to the full Surah if the narrow block has fewer traps).
  List<MutasyabihatDrillItem> generateDrillItems(
    rq.QuranRepository repository, {
    required int surah,
    required int startAyah,
    required int endAyah,
    int maxItems = 6,
  }) {
    ensureIndexed(repository);
    var traps = scanBlockTraps(
      repository,
      surah: surah,
      startAyah: startAyah,
      endAyah: endAyah,
      maxPerVerse: 3,
    );
    if (traps.isEmpty) {
      final totalA = QuranMetadata.getAyahCount(surah).clamp(1, 286);
      traps = scanBlockTraps(
        repository,
        surah: surah,
        startAyah: 1,
        endAyah: math.min(totalA, 40),
        maxPerVerse: 3,
      );
    }

    final rng = math.Random();
    final items = <MutasyabihatDrillItem>[];

    for (final entry in traps) {
      if (items.length >= maxItems) break;
      final words = entry.words;
      if (words.length < 4) continue;
      // Pick best non-identical match so user actually has a meaningful distinction
      MutasyabihatMatch? bestTrap;
      for (final m in entry.matches) {
        if (m.words.join(' ') != words.join(' ')) {
          bestTrap = m;
          break;
        }
      }
      if (bestTrap == null || bestTrap.words.length < 4) continue;

      final String cue;
      final String correctTail;
      final String trapTail;

      if (bestTrap.kind == MutasyabihatKind.ending) {
        // Show opening half -> test distinguishing the exact closing (Khawatim)
        final splitA = math.max(2, words.length - 3);
        final splitB = math.max(2, bestTrap.words.length - 3);
        cue = '${words.take(splitA).join(' ')} ...';
        correctTail = words.skip(splitA).join(' ');
        trapTail = bestTrap.words.skip(splitB).join(' ');
      } else {
        // Show shared opening 2..3 words -> test continuing the exact target Surah!
        final cueLen = math.min(3, math.max(2, words.length ~/ 3));
        cue = '${words.take(cueLen).join(' ')} ...';
        correctTail = words.skip(cueLen).take(5).join(' ');
        final trapCueLen = math.min(cueLen, bestTrap.words.length - 2);
        trapTail = bestTrap.words.skip(trapCueLen).take(5).join(' ');
      }

      if (correctTail.trim().isEmpty ||
          trapTail.trim().isEmpty ||
          correctTail == trapTail) {
        continue;
      }

      final choices = <String>[correctTail, trapTail];
      // Add up to 2 extra distractors from other matches or neighboring ayahs
      for (final extra in entry.matches.skip(1)) {
        if (choices.length >= 4) break;
        if (extra.words.length < 4) continue;
        final tail = bestTrap.kind == MutasyabihatKind.ending
            ? extra.words.skip(math.max(2, extra.words.length - 3)).join(' ')
            : extra.words.skip(2).take(5).join(' ');
        if (tail.isNotEmpty && !choices.contains(tail)) {
          choices.add(tail);
        }
      }
      final maxA = QuranMetadata.getAyahCount(surah).clamp(1, 286);
      for (int offset = 1; offset <= 6 && choices.length < 4; offset++) {
        final candAyah = ((entry.ayah + offset - 1) % maxA) + 1;
        if (candAyah == entry.ayah) continue;
        final v = repository.getVerse(surah, candAyah);
        if (v == null || v.uthmaniWords.length < 4) continue;
        final tail = bestTrap.kind == MutasyabihatKind.ending
            ? v.uthmaniWords
                .skip(math.max(2, v.uthmaniWords.length - 3))
                .join(' ')
            : v.uthmaniWords.skip(2).take(5).join(' ');
        if (tail.isNotEmpty && !choices.contains(tail)) {
          choices.add(tail);
        }
      }
      choices.shuffle(rng);

      items.add(MutasyabihatDrillItem(
        targetSurah: entry.surah,
        targetAyah: entry.ayah,
        trapSurah: bestTrap.surah,
        trapAyah: bestTrap.ayah,
        kind: bestTrap.kind,
        sharedCueText: cue,
        targetFullText: words.join(' '),
        trapFullText: bestTrap.words.join(' '),
        correctContinuation: correctTail,
        choices: choices,
      ));
    }

    return items;
  }
}
