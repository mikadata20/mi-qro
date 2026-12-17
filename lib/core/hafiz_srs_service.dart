import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'highlighting_controller.dart';

enum HafizTrackStage {
  sabaq, // New memorization (today / < 2 reviews)
  sabqi, // Recent memorization (last 7 days)
  manzil, // Long-term spaced muroja'ah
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
  });

  int get ayahCount => (endAyah - startAyah + 1).clamp(1, 286);

  HafizTrackStage get stage {
    final now = DateTime.now().millisecondsSinceEpoch;
    final ageDays = ((now - createdAtMs) / 86400000).floor();
    if (reviewCount < 2 || ageDays <= 1) return HafizTrackStage.sabaq;
    if (ageDays <= 7 || strength < 75) return HafizTrackStage.sabqi;
    return HafizTrackStage.manzil;
  }

  bool get isDueToday {
    final now = DateTime.now().millisecondsSinceEpoch;
    return nextReviewAtMs <= now + 3600 * 1000;
  }

  /// Decayed effective strength if overdue by several days.
  int get effectiveStrength {
    final now = DateTime.now().millisecondsSinceEpoch;
    if (now <= nextReviewAtMs) return strength;
    final overdueDays = ((now - nextReviewAtMs) / 86400000).floor();
    return (strength - (overdueDays * 6)).clamp(15, 100);
  }

  HafizMemoryUnit copyWith({
    int? strength,
    int? reviewCount,
    int? intervalDays,
    int? lastReviewedAtMs,
    int? nextReviewAtMs,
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
      };

  factory HafizMemoryUnit.fromJson(Map<String, dynamic> j) => HafizMemoryUnit(
        id: (j['id'] as String?) ?? '',
        surah: (j['surah'] as num?)?.toInt() ?? 1,
        startAyah: (j['startAyah'] as num?)?.toInt() ?? 1,
        endAyah: (j['endAyah'] as num?)?.toInt() ?? 7,
        strength: (j['strength'] as num?)?.toInt() ?? 50,
        reviewCount: (j['reviewCount'] as num?)?.toInt() ?? 0,
        intervalDays: (j['intervalDays'] as num?)?.toInt() ?? 1,
        createdAtMs: (j['createdAtMs'] as num?)?.toInt() ??
            DateTime.now().millisecondsSinceEpoch,
        lastReviewedAtMs: (j['lastReviewedAtMs'] as num?)?.toInt() ?? 0,
        nextReviewAtMs: (j['nextReviewAtMs'] as num?)?.toInt() ??
            DateTime.now().millisecondsSinceEpoch,
      );
}

/// Persistent Spaced-Repetition (Sabaq - Sabqi - Manzil) & Mutqin score engine for Huffaz.
class HafizSrsService extends ChangeNotifier {
  HafizSrsService._();
  static final HafizSrsService instance = HafizSrsService._();

  static const String _prefKey = 'miqro_hafiz_srs_units_v1';
  static const String _prefStreakKey = 'miqro_hafiz_streak_v1';
  static const String _prefLastDayKey = 'miqro_hafiz_last_day_v1';
  static const String _prefTodayCountKey = 'miqro_hafiz_today_count_v1';

  bool _loaded = false;
  final List<HafizMemoryUnit> _units = <HafizMemoryUnit>[];
  int _streakDays = 0;
  int _todayReviews = 0;
  String _lastReviewDay = '';

  List<HafizMemoryUnit> get units => List.unmodifiable(_units);
  int get streakDays => _streakDays;
  int get todayReviews => _todayReviews;

  int get totalMemorizedAyahs =>
      _units.fold<int>(0, (sum, u) => sum + u.ayahCount);

  int get overallMutqinPercent {
    if (_units.isEmpty) return 0;
    final sum = _units.fold<int>(0, (s, u) => s + u.effectiveStrength);
    return (sum / _units.length).round().clamp(0, 100);
  }

  List<HafizMemoryUnit> unitsByStage(HafizTrackStage stage) {
    final list = _units.where((u) => u.stage == stage).toList();
    list.sort((a, b) => a.nextReviewAtMs.compareTo(b.nextReviewAtMs));
    return list;
  }

  int get dueTodayCount => _units.where((u) => u.isDueToday).length;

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
      ));
      added++;
    }
    if (added > 0) {
      notifyListeners();
      await _persist();
    }
    return added;
  }

  /// Records a review score (0..100) and computes next SRS interval.
  Future<void> recordReview(String id, int scorePercent) async {
    await ensureLoaded();
    final idx = _units.indexWhere((u) => u.id == id);
    if (idx == -1) return;
    final cur = _units[idx];
    final now = DateTime.now().millisecondsSinceEpoch;
    final int nextStrength;
    final int nextIntervalDays;

    if (scorePercent >= 90) {
      nextStrength = (cur.strength + 22).clamp(0, 100);
      nextIntervalDays = switch (cur.intervalDays) {
        <= 1 => 3,
        <= 3 => 7,
        <= 7 => 14,
        _ => 30,
      };
    } else if (scorePercent >= 70) {
      nextStrength = (cur.strength + 10).clamp(0, 100);
      nextIntervalDays = 2;
    } else {
      nextStrength = (cur.strength - 15).clamp(20, 100);
      nextIntervalDays = 1;
    }

    _units[idx] = cur.copyWith(
      strength: nextStrength,
      reviewCount: cur.reviewCount + 1,
      intervalDays: nextIntervalDays,
      lastReviewedAtMs: now,
      nextReviewAtMs: now + (nextIntervalDays * 86400000),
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
      _units[existingIdx] = _units[existingIdx].copyWith(
        strength: 45,
        intervalDays: 1,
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
