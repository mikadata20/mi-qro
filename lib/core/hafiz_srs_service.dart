import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'highlighting_controller.dart';

enum HafizTrackStage {
  sabaq, // New memorization (today / < 2 reviews)
  sabqi, // Recent memorization (last 7 days)
  manzil, // Long-term spaced muroja'ah
}

/// One recurring word-level weak spot tracked automatically during AI Blur Tasmi'
/// to render Mushaf error heatmaps and power "Klinik 10 Titik Rawan".
@immutable
class HafizWordWeakSpot {
  final int surah;
  final int ayah;
  final int wordIndex;
  final String wordText;
  final int mistakeCount;
  final int lastMistakeAtMs;

  const HafizWordWeakSpot({
    required this.surah,
    required this.ayah,
    required this.wordIndex,
    required this.wordText,
    required this.mistakeCount,
    required this.lastMistakeAtMs,
  });

  String get key => '${surah}_${ayah}_$wordIndex';

  HafizWordWeakSpot copyWith({
    String? wordText,
    int? mistakeCount,
    int? lastMistakeAtMs,
  }) {
    return HafizWordWeakSpot(
      surah: surah,
      ayah: ayah,
      wordIndex: wordIndex,
      wordText: wordText ?? this.wordText,
      mistakeCount: mistakeCount ?? this.mistakeCount,
      lastMistakeAtMs: lastMistakeAtMs ?? this.lastMistakeAtMs,
    );
  }

  Map<String, dynamic> toJson() => {
        's': surah,
        'a': ayah,
        'w': wordIndex,
        't': wordText,
        'c': mistakeCount,
        'ts': lastMistakeAtMs,
      };

  factory HafizWordWeakSpot.fromJson(Map<String, dynamic> j) =>
      HafizWordWeakSpot(
        surah: (j['s'] as num?)?.toInt() ?? 1,
        ayah: (j['a'] as num?)?.toInt() ?? 1,
        wordIndex: (j['w'] as num?)?.toInt() ?? 0,
        wordText: (j['t'] as String?) ?? '',
        mistakeCount: (j['c'] as num?)?.toInt() ?? 1,
        lastMistakeAtMs: (j['ts'] as num?)?.toInt() ??
            DateTime.now().millisecondsSinceEpoch,
      );
}

class HafizMemoryUnit {
  final String id;
  final int surah;
  final int startAyah;
  final int endAyah;
  final int strength; // 0..100 Mutqin score
  final int reviewCount;
  final int intervalDays;
  final int createdAtMs;
  final int lastReviewedAtMs;
  final int nextReviewAtMs;

  /// FSRS-4.5 memory stability in days (time for retrievability to drop to 90%).
  final double stability;

  /// FSRS-4.5 intrinsic item difficulty (`1.0` easiest .. `10.0` hardest).
  final double difficulty;

  /// Number of times this block lapsed (scored < 70%).
  final int lapses;

  const HafizMemoryUnit({
    required this.id,
    required this.surah,
    required this.startAyah,
    required this.endAyah,
    required this.strength,
    required this.reviewCount,
    required this.intervalDays,
    required this.createdAtMs,
    required this.lastReviewedAtMs,
    required this.nextReviewAtMs,
    this.stability = 1.5,
    this.difficulty = 5.0,
    this.lapses = 0,
  });

  int get ayahCount => (endAyah - startAyah + 1).clamp(1, 286);

  HafizTrackStage get stage {
    final now = DateTime.now().millisecondsSinceEpoch;
    final ageDays = ((now - createdAtMs) / 86400000).floor();
    if (reviewCount < 2 || ageDays <= 1) return HafizTrackStage.sabaq;
    if (ageDays <= 7 || strength < 75 || stability < 7.0) {
      return HafizTrackStage.sabqi;
    }
    return HafizTrackStage.manzil;
  }

  bool get isDueToday {
    final now = DateTime.now().millisecondsSinceEpoch;
    return nextReviewAtMs <= now + 3600 * 1000;
  }

  /// FSRS power-law forgetting curve: `R(t, S) = (1 + (19/81) * (t / S))^(-0.5)`
  /// Returns estimated probability of recall (`0.0..1.0`) right now.
  double get retrievability {
    final now = DateTime.now().millisecondsSinceEpoch;
    final baseMs = lastReviewedAtMs > 0 ? lastReviewedAtMs : createdAtMs;
    final elapsedDays = math.max(0.0, (now - baseMs) / 86400000.0);
    final safeStability = math.max(0.5, stability);
    const double factor = 19.0 / 81.0;
    final r = math.pow(1.0 + factor * (elapsedDays / safeStability), -0.5);
    return r.toDouble().clamp(0.15, 1.0);
  }

  /// Effective strength combining Mutqin mastery and live FSRS retrievability.
  int get effectiveStrength {
    if (reviewCount == 0) return strength.clamp(15, 100);
    final fsrsPct = (retrievability * 100.0).round();
    final blended = ((strength * 0.45) + (fsrsPct * 0.55)).round();
    return blended.clamp(15, 100);
  }

  HafizMemoryUnit copyWith({
    int? strength,
    int? reviewCount,
    int? intervalDays,
    int? lastReviewedAtMs,
    int? nextReviewAtMs,
    double? stability,
    double? difficulty,
    int? lapses,
  }) {
    return HafizMemoryUnit(
      id: id,
      surah: surah,
      startAyah: startAyah,
      endAyah: endAyah,
      strength: strength ?? this.strength,
      reviewCount: reviewCount ?? this.reviewCount,
      intervalDays: intervalDays ?? this.intervalDays,
      createdAtMs: createdAtMs,
      lastReviewedAtMs: lastReviewedAtMs ?? this.lastReviewedAtMs,
      nextReviewAtMs: nextReviewAtMs ?? this.nextReviewAtMs,
      stability: stability ?? this.stability,
      difficulty: difficulty ?? this.difficulty,
      lapses: lapses ?? this.lapses,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'surah': surah,
        'startAyah': startAyah,
        'endAyah': endAyah,
        'strength': strength,
        'reviewCount': reviewCount,
        'intervalDays': intervalDays,
        'createdAtMs': createdAtMs,
        'lastReviewedAtMs': lastReviewedAtMs,
        'nextReviewAtMs': nextReviewAtMs,
        'stability': double.parse(stability.toStringAsFixed(2)),
        'difficulty': double.parse(difficulty.toStringAsFixed(2)),
        'lapses': lapses,
      };

  factory HafizMemoryUnit.fromJson(Map<String, dynamic> j) {
    final iv = (j['intervalDays'] as num?)?.toInt() ?? 1;
    final st = (j['stability'] as num?)?.toDouble() ??
        math.max(1.2, iv.toDouble() * 1.15);
    return HafizMemoryUnit(
      id: (j['id'] as String?) ?? '',
      surah: (j['surah'] as num?)?.toInt() ?? 1,
      startAyah: (j['startAyah'] as num?)?.toInt() ?? 1,
      endAyah: (j['endAyah'] as num?)?.toInt() ?? 7,
      strength: (j['strength'] as num?)?.toInt() ?? 50,
      reviewCount: (j['reviewCount'] as num?)?.toInt() ?? 0,
      intervalDays: iv,
      createdAtMs: (j['createdAtMs'] as num?)?.toInt() ??
          DateTime.now().millisecondsSinceEpoch,
      lastReviewedAtMs: (j['lastReviewedAtMs'] as num?)?.toInt() ?? 0,
      nextReviewAtMs: (j['nextReviewAtMs'] as num?)?.toInt() ??
          DateTime.now().millisecondsSinceEpoch,
      stability: st.clamp(0.5, 365.0),
      difficulty: ((j['difficulty'] as num?)?.toDouble() ?? 5.0).clamp(1.0, 10.0),
      lapses: (j['lapses'] as num?)?.toInt() ?? 0,
    );
  }
}

/// Persistent **FSRS Spaced-Repetition (Sabaq - Sabqi - Manzil)**, Mutqin score,
/// and **Word-Level Error Heatmap** engine for Huffaz.
class HafizSrsService extends ChangeNotifier {
  HafizSrsService._();
  static final HafizSrsService instance = HafizSrsService._();

  static const String _prefKey = 'miqro_hafiz_srs_units_v1';
  static const String _prefStreakKey = 'miqro_hafiz_streak_v1';
  static const String _prefLastDayKey = 'miqro_hafiz_last_day_v1';
  static const String _prefTodayCountKey = 'miqro_hafiz_today_count_v1';
  static const String _prefHeatmapKey = 'miqro_hafiz_word_heatmap_v1';

  bool _loaded = false;
  final List<HafizMemoryUnit> _units = <HafizMemoryUnit>[];
  final Map<String, HafizWordWeakSpot> _weakSpots = <String, HafizWordWeakSpot>{};
  int _streakDays = 0;
  int _todayReviews = 0;
  String _lastReviewDay = '';

  List<HafizMemoryUnit> get units => List.unmodifiable(_units);
  int get streakDays => _streakDays;
  int get todayReviews => _todayReviews;
  int get weakSpotCount => _weakSpots.length;

  int get totalMemorizedAyahs =>
      _units.fold<int>(0, (sum, u) => sum + u.ayahCount);

  int get overallMutqinPercent {
    if (_units.isEmpty) return 0;
    final sum = _units.fold<int>(0, (s, u) => s + u.effectiveStrength);
    return (sum / _units.length).round().clamp(0, 100);
  }

  /// Average live FSRS retrievability percentage across all tracked units.
  int get averageRetrievabilityPercent {
    if (_units.isEmpty) return 0;
    final sum = _units.fold<double>(0.0, (s, u) => s + u.retrievability);
    return ((sum / _units.length) * 100.0).round().clamp(0, 100);
  }

  List<HafizMemoryUnit> unitsByStage(HafizTrackStage stage) {
    final list = _units.where((u) => u.stage == stage).toList();
    list.sort((a, b) => a.nextReviewAtMs.compareTo(b.nextReviewAtMs));
    return list;
  }

  /// Returns due units sorted by urgency (lowest live retrievability first).
  List<HafizMemoryUnit> get dueUnitsSorted {
    final list = _units.where((u) => u.isDueToday).toList();
    list.sort((a, b) => a.retrievability.compareTo(b.retrievability));
    return list;
  }

  int get dueTodayCount => _units.where((u) => u.isDueToday).length;

  // ── Word-Level Heatmap Titik Rawan API ──────────────────────────────────

  int wordHeat(int surah, int ayah, int wordIndex) =>
      _weakSpots['${surah}_${ayah}_$wordIndex']?.mistakeCount ?? 0;

  int ayahHeat(int surah, int ayah) {
    int total = 0;
    for (final spot in _weakSpots.values) {
      if (spot.surah == surah && spot.ayah == ayah) {
        total += spot.mistakeCount;
      }
    }
    return total;
  }

  List<HafizWordWeakSpot> topWeakSpots({int limit = 15, int? surah}) {
    final list = _weakSpots.values
        .where((w) => surah == null || w.surah == surah)
        .toList();
    list.sort((a, b) {
      final cmp = b.mistakeCount.compareTo(a.mistakeCount);
      if (cmp != 0) return cmp;
      return b.lastMistakeAtMs.compareTo(a.lastMistakeAtMs);
    });
    return list.take(limit).toList();
  }

  Future<void> recordWordMistake(
    int surah,
    int ayah,
    int wordIndex, {
    String wordText = '',
  }) async {
    await ensureLoaded();
    if (!QuranMetadata.isValidSurah(surah) || ayah < 1 || wordIndex < 0) return;
    final key = '${surah}_${ayah}_$wordIndex';
    final now = DateTime.now().millisecondsSinceEpoch;
    final prev = _weakSpots[key];
    _weakSpots[key] = prev == null
        ? HafizWordWeakSpot(
            surah: surah,
            ayah: ayah,
            wordIndex: wordIndex,
            wordText: wordText,
            mistakeCount: 1,
            lastMistakeAtMs: now,
          )
        : prev.copyWith(
            wordText: wordText.isNotEmpty ? wordText : prev.wordText,
            mistakeCount: (prev.mistakeCount + 1).clamp(1, 99),
            lastMistakeAtMs: now,
          );
    // Keep store bounded to 250 hottest weak spots
    if (_weakSpots.length > 250) {
      final sorted = _weakSpots.values.toList()
        ..sort((a, b) => a.lastMistakeAtMs.compareTo(b.lastMistakeAtMs));
      for (final old in sorted.take(_weakSpots.length - 250)) {
        _weakSpots.remove(old.key);
      }
    }
    notifyListeners();
    await _persistHeatmap();
  }

  Future<void> coolDownWordWeakSpot(
    int surah,
    int ayah,
    int wordIndex, {
    bool clearAll = false,
  }) async {
    await ensureLoaded();
    final key = '${surah}_${ayah}_$wordIndex';
    final prev = _weakSpots[key];
    if (prev == null) return;
    if (clearAll || prev.mistakeCount <= 1) {
      _weakSpots.remove(key);
    } else {
      _weakSpots[key] = prev.copyWith(mistakeCount: prev.mistakeCount - 1);
    }
    notifyListeners();
    await _persistHeatmap();
  }

  String _todayKey() {
    final d = DateTime.now();
    return '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
  }

  Future<void> ensureLoaded() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_prefKey);
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw) as List<dynamic>;
        _units
          ..clear()
          ..addAll(decoded
              .whereType<Map<String, dynamic>>()
              .map(HafizMemoryUnit.fromJson)
              .where((u) => u.id.isNotEmpty));
      }
      final rawHeat = prefs.getString(_prefHeatmapKey);
      if (rawHeat != null && rawHeat.isNotEmpty) {
        final decodedHeat = jsonDecode(rawHeat) as List<dynamic>;
        _weakSpots.clear();
        for (final item in decodedHeat.whereType<Map<String, dynamic>>()) {
          final spot = HafizWordWeakSpot.fromJson(item);
          _weakSpots[spot.key] = spot;
        }
      }
      _streakDays = prefs.getInt(_prefStreakKey) ?? 0;
      _lastReviewDay = prefs.getString(_prefLastDayKey) ?? '';
      final today = _todayKey();
      _todayReviews =
          (_lastReviewDay == today) ? (prefs.getInt(_prefTodayCountKey) ?? 0) : 0;
    } catch (_) {}
    notifyListeners();
  }

  Future<void> _persist() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _prefKey,
        jsonEncode(_units.map((u) => u.toJson()).toList()),
      );
      await prefs.setInt(_prefStreakKey, _streakDays);
      await prefs.setString(_prefLastDayKey, _lastReviewDay);
      await prefs.setInt(_prefTodayCountKey, _todayReviews);
    } catch (_) {}
  }

  Future<void> _persistHeatmap() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _prefHeatmapKey,
        jsonEncode(_weakSpots.values.map((w) => w.toJson()).toList()),
      );
    } catch (_) {}
  }

  Future<void> addUnit({
    required int surah,
    required int startAyah,
    required int endAyah,
    int initialStrength = 55,
  }) async {
    await ensureLoaded();
    final maxAyah = QuranMetadata.getAyahCount(surah).clamp(1, 286);
    final sA = startAyah.clamp(1, maxAyah);
    final eA = endAyah.clamp(sA, maxAyah);
    final id = 'u_${surah}_${sA}_$eA';
    if (_units.any((u) => u.id == id)) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    _units.insert(
      0,
      HafizMemoryUnit(
        id: id,
        surah: surah,
        startAyah: sA,
        endAyah: eA,
        strength: initialStrength.clamp(20, 100),
        reviewCount: 0,
        intervalDays: 1,
        createdAtMs: now,
        lastReviewedAtMs: 0,
        nextReviewAtMs: now,
        stability: 1.5,
        difficulty: 5.0,
        lapses: 0,
      ),
    );
    notifyListeners();
    await _persist();
  }

  /// Adds a curated preset pack (e.g., Juz 30 short surahs or Surat Pilihan).
  Future<int> addPresetPack(String packId) async {
    await ensureLoaded();
    final List<(int surah, int start, int end)> items = switch (packId) {
      'juz30_short' => const [
          (114, 1, 6),
          (113, 1, 5),
          (112, 1, 4),
          (111, 1, 5),
          (110, 1, 3),
          (109, 1, 6),
          (108, 1, 3),
          (107, 1, 7),
          (106, 1, 4),
          (105, 1, 5),
          (103, 1, 3),
          (97, 1, 5),
          (93, 1, 11),
          (87, 1, 19),
        ],
      'juz30_full' => [
          for (int s = 78; s <= 114; s++)
            (s, 1, QuranMetadata.getAyahCount(s).clamp(1, 286)),
        ],
      'pilihan' => const [
          (67, 1, 15), // Al-Mulk 1-15
          (67, 16, 30), // Al-Mulk 16-30
          (36, 1, 20), // Yasin 1-20
          (55, 1, 25), // Ar-Rahman 1-25
          (18, 1, 10), // Al-Kahfi 1-10
        ],
      _ => const [],
    };
    int added = 0;
    final now = DateTime.now().millisecondsSinceEpoch;
    for (final (s, a1, a2) in items) {
      final id = 'u_${s}_${a1}_$a2';
      if (_units.any((u) => u.id == id)) continue;
      _units.add(HafizMemoryUnit(
        id: id,
        surah: s,
        startAyah: a1,
        endAyah: a2,
        strength: 55,
        reviewCount: 0,
        intervalDays: 1,
        createdAtMs: now,
        lastReviewedAtMs: 0,
        nextReviewAtMs: now,
        stability: 1.5,
        difficulty: 5.0,
        lapses: 0,
      ));
      added++;
    }
    if (added > 0) {
      notifyListeners();
      await _persist();
    }
    return added;
  }

  /// Records a review score (`0..100`) using **FSRS-4.5** Stability, Difficulty,
  /// and target 90% Retrievability scheduling.
  Future<void> recordReview(String id, int scorePercent) async {
    await ensureLoaded();
    final idx = _units.indexWhere((u) => u.id == id);
    if (idx == -1) return;
    final cur = _units[idx];
    final now = DateTime.now().millisecondsSinceEpoch;
    final r = cur.retrievability;

    // Map scorePercent (0..100) to FSRS grade (1=Again, 2=Hard, 3=Good, 4=Easy)
    final int grade;
    if (scorePercent >= 95) {
      grade = 4; // Easy / Mutqin
    } else if (scorePercent >= 85) {
      grade = 3; // Good / Lancar
    } else if (scorePercent >= 70) {
      grade = 2; // Hard / Ragu
    } else {
      grade = 1; // Again / Lupa (Lapse)
    }

    // Update Difficulty D in [1.0, 10.0] with mean reversion toward 5.0
    final double deltaD = switch (grade) {
      4 => -0.75,
      3 => -0.15,
      2 => 0.45,
      _ => 1.10,
    };
    final double nextDifficulty =
        (cur.difficulty + deltaD + 0.08 * (5.0 - cur.difficulty))
            .clamp(1.0, 10.0);

    // Update Stability S (days until R drops to 90%)
    double nextStability;
    int nextLapses = cur.lapses;
    int nextStrength;
    if (grade == 1) {
      // Lapse: shrink stability, keep small floor so recovery is gentle
      nextLapses = cur.lapses + 1;
      nextStability = math.max(0.8, cur.stability * 0.42);
      nextStrength = (cur.strength - 15).clamp(20, 100);
    } else {
      // FSRS recall stability gain: larger boost when recalled at lower R & lower D
      final double diffFactor = (11.0 - nextDifficulty) / 10.0; // 0.1..1.0
      final double recBonus = 1.0 + 0.9 * (1.0 - r);
      final double gradeMult = switch (grade) {
        4 => 1.38,
        3 => 1.0,
        _ => 0.72,
      };
      if (cur.reviewCount == 0) {
        nextStability = switch (grade) {
          4 => 4.2,
          3 => 2.6,
          _ => 1.4,
        };
      } else {
        final double growth =
            1.0 + (1.45 * diffFactor * recBonus * gradeMult);
        nextStability = (cur.stability * growth).clamp(1.0, 180.0);
      }
      nextStrength = switch (grade) {
        4 => (cur.strength + 22).clamp(0, 100),
        3 => (cur.strength + 15).clamp(0, 100),
        _ => (cur.strength + 7).clamp(0, 100),
      };
    }

    // For target retention 90%, optimal interval in days ~= round(nextStability)
    final int nextIntervalDays =
        grade == 1 ? 1 : nextStability.round().clamp(1, 90);

    _units[idx] = cur.copyWith(
      strength: nextStrength,
      reviewCount: cur.reviewCount + 1,
      intervalDays: nextIntervalDays,
      lastReviewedAtMs: now,
      nextReviewAtMs: now + (nextIntervalDays * 86400000),
      stability: nextStability,
      difficulty: nextDifficulty,
      lapses: nextLapses,
    );

    final today = _todayKey();
    if (_lastReviewDay != today) {
      final yesterday = DateTime.now().subtract(const Duration(days: 1));
      final yKey =
          '${yesterday.year}-${yesterday.month.toString().padLeft(2, '0')}-${yesterday.day.toString().padLeft(2, '0')}';
      _streakDays = (_lastReviewDay == yKey) ? (_streakDays + 1) : 1;
      _lastReviewDay = today;
      _todayReviews = 1;
    } else {
      _todayReviews++;
    }

    notifyListeners();
    await _persist();
  }

  /// Queues a weak ayah from Tasmi' exam into tomorrow's muroja'ah schedule.
  Future<void> queueWeakAyahForTomorrow(int surah, int ayah) async {
    await ensureLoaded();
    final maxAyah = QuranMetadata.getAyahCount(surah).clamp(1, 286);
    final endA = (ayah + 2).clamp(ayah, maxAyah);
    final id = 'u_${surah}_${ayah}_$endA';
    final now = DateTime.now().millisecondsSinceEpoch;
    final existingIdx = _units.indexWhere((u) => u.id == id);
    if (existingIdx != -1) {
      final prev = _units[existingIdx];
      _units[existingIdx] = prev.copyWith(
        strength: 45,
        intervalDays: 1,
        stability: 1.0,
        difficulty: math.min(10.0, prev.difficulty + 0.8),
        lapses: prev.lapses + 1,
        nextReviewAtMs: now,
      );
    } else {
      _units.insert(
        0,
        HafizMemoryUnit(
          id: id,
          surah: surah,
          startAyah: ayah,
          endAyah: endA,
          strength: 45,
          reviewCount: 1,
          intervalDays: 1,
          createdAtMs: now,
          lastReviewedAtMs: now,
          nextReviewAtMs: now,
          stability: 1.0,
          difficulty: 6.2,
          lapses: 1,
        ),
      );
    }
    notifyListeners();
    await _persist();
  }

  Future<void> removeUnit(String id) async {
    await ensureLoaded();
    _units.removeWhere((u) => u.id == id);
    notifyListeners();
    await _persist();
  }
}
