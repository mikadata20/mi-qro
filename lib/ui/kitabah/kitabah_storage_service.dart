import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui';

import 'package:shared_preferences/shared_preferences.dart';

/// Serializable stroke snapshot for Kitabah Auto-Save & Gallery.
class KitabahStrokeData {
  final List<Offset> points;
  final List<double> timestamps;
  final List<double> pressures;
  final int colorArgb;
  final double width;
  final bool isQalam;

  const KitabahStrokeData({
    required this.points,
    required this.timestamps,
    required this.pressures,
    required this.colorArgb,
    required this.width,
    required this.isQalam,
  });

  Map<String, dynamic> toJson() {
    // Downsample very dense strokes slightly to keep SharedPreferences snappy
    final int step = points.length > 180 ? 2 : 1;
    final pts = <double>[];
    final ts = <double>[];
    final pr = <double>[];
    for (int i = 0; i < points.length; i += step) {
      pts.add(_round1(points[i].dx));
      pts.add(_round1(points[i].dy));
      ts.add(i < timestamps.length ? _round2(timestamps[i]) : 0.0);
      pr.add(i < pressures.length ? _round2(pressures[i]) : 1.0);
    }
    if (step > 1 && points.isNotEmpty) {
      final lastIdx = points.length - 1;
      pts.add(_round1(points[lastIdx].dx));
      pts.add(_round1(points[lastIdx].dy));
      ts.add(lastIdx < timestamps.length ? _round2(timestamps[lastIdx]) : 0.0);
      pr.add(lastIdx < pressures.length ? _round2(pressures[lastIdx]) : 1.0);
    }
    return {
      'c': colorArgb,
      'w': _round1(width),
      'q': isQalam ? 1 : 0,
      'p': pts,
      't': ts,
      'r': pr,
    };
  }

  static KitabahStrokeData? fromJson(Map<String, dynamic> m) {
    try {
      final rawPts = (m['p'] as List?)?.cast<num>() ?? const <num>[];
      if (rawPts.length < 2) return null;
      final points = <Offset>[];
      for (int i = 0; i + 1 < rawPts.length; i += 2) {
        points.add(Offset(rawPts[i].toDouble(), rawPts[i + 1].toDouble()));
      }
      final rawTs = (m['t'] as List?)?.cast<num>() ?? const <num>[];
      final rawPr = (m['r'] as List?)?.cast<num>() ?? const <num>[];
      final timestamps = List<double>.generate(
        points.length,
        (i) => i < rawTs.length ? rawTs[i].toDouble() : i * 0.016,
      );
      final pressures = List<double>.generate(
        points.length,
        (i) => i < rawPr.length ? rawPr[i].toDouble() : 1.0,
      );
      return KitabahStrokeData(
        points: points,
        timestamps: timestamps,
        pressures: pressures,
        colorArgb: (m['c'] as num?)?.toInt() ?? 0xFF064E3B,
        width: (m['w'] as num?)?.toDouble() ?? 10.0,
        isQalam: ((m['q'] as num?)?.toInt() ?? 1) == 1,
      );
    } catch (_) {
      return null;
    }
  }

  static double _round1(double v) => (v * 10.0).roundToDouble() / 10.0;
  static double _round2(double v) => (v * 100.0).roundToDouble() / 100.0;
}

/// Persisted Kitabah practice artwork & progress record for one Surah:Ayah.
class KitabahSavedWork {
  final int surah;
  final int ayah;
  final int khatStyleIndex;
  final String modeName;
  final int? bestScore;
  final bool imlaPassed;
  final double canvasWidth;
  final double canvasHeight;
  final DateTime updatedAt;
  final List<KitabahStrokeData> strokes;

  const KitabahSavedWork({
    required this.surah,
    required this.ayah,
    required this.khatStyleIndex,
    required this.modeName,
    this.bestScore,
    this.imlaPassed = false,
    required this.canvasWidth,
    required this.canvasHeight,
    required this.updatedAt,
    required this.strokes,
  });

  String get key => '${surah}_$ayah';

  Map<String, dynamic> toJson() => {
        's': surah,
        'a': ayah,
        'k': khatStyleIndex,
        'm': modeName,
        'sc': bestScore,
        'ip': imlaPassed ? 1 : 0,
        'cw': canvasWidth.round(),
        'ch': canvasHeight.round(),
        'u': updatedAt.toIso8601String(),
        'st': strokes.map((e) => e.toJson()).toList(growable: false),
      };

  static KitabahSavedWork? fromJson(Map<String, dynamic> m) {
    try {
      final s = (m['s'] as num?)?.toInt();
      final a = (m['a'] as num?)?.toInt();
      if (s == null || a == null || s < 1 || a < 1) return null;
      final rawStrokes = (m['st'] as List?) ?? const [];
      final strokes = <KitabahStrokeData>[];
      for (final item in rawStrokes) {
        if (item is Map<String, dynamic>) {
          final parsed = KitabahStrokeData.fromJson(item);
          if (parsed != null) strokes.add(parsed);
        }
      }
      return KitabahSavedWork(
        surah: s,
        ayah: a,
        khatStyleIndex: (m['k'] as num?)?.toInt() ?? 1,
        modeName: (m['m'] as String?) ?? 'tracing',
        bestScore: (m['sc'] as num?)?.toInt(),
        imlaPassed: ((m['ip'] as num?)?.toInt() ?? 0) == 1,
        canvasWidth: ((m['cw'] as num?)?.toDouble() ?? 360.0).clamp(120.0, 2400.0),
        canvasHeight: ((m['ch'] as num?)?.toDouble() ?? 420.0).clamp(120.0, 2400.0),
        updatedAt: DateTime.tryParse((m['u'] as String?) ?? '') ?? DateTime.now(),
        strokes: strokes,
      );
    } catch (_) {
      return null;
    }
  }
}

/// One item in a Multi-Ayah Imla' Exam report.
class KitabahExamEntry {
  final int surah;
  final int ayah;
  final int score;
  final bool passed;

  const KitabahExamEntry({
    required this.surah,
    required this.ayah,
    required this.score,
    required this.passed,
  });

  Map<String, dynamic> toJson() => {
        's': surah,
        'a': ayah,
        'sc': score,
        'p': passed ? 1 : 0,
      };

  static KitabahExamEntry? fromJson(Map<String, dynamic> m) {
    final s = (m['s'] as num?)?.toInt();
    final a = (m['a'] as num?)?.toInt();
    final sc = (m['sc'] as num?)?.toInt();
    if (s == null || a == null || sc == null) return null;
    return KitabahExamEntry(
      surah: s,
      ayah: a,
      score: sc,
      passed: ((m['p'] as num?)?.toInt() ?? 0) == 1,
    );
  }
}

/// Saved Multi-Ayah Imla' Exam session record for Hafiz Report Card.
class KitabahExamReport {
  final int surah;
  final int startAyah;
  final int endAyah;
  final List<KitabahExamEntry> entries;
  final DateTime completedAt;

  const KitabahExamReport({
    required this.surah,
    required this.startAyah,
    required this.endAyah,
    required this.entries,
    required this.completedAt,
  });

  int get averageScore {
    if (entries.isEmpty) return 0;
    final sum = entries.fold<int>(0, (acc, e) => acc + e.score);
    return (sum / entries.length).round();
  }

  int get passedCount => entries.where((e) => e.passed).length;

  String gradeLabel({required bool isId}) {
    final avg = averageScore;
    if (avg >= 85) return isId ? 'Mumtaz (Istimewa)' : 'Mumtaz (Excellent)';
    if (avg >= 72) return isId ? 'Jayyid Jiddan (Sangat Baik)' : 'Jayyid Jiddan (Very Good)';
    if (avg >= 60) return isId ? 'Jayyid (Baik)' : 'Jayyid (Good)';
    return isId ? 'Perlu Latihan Ulang' : 'Needs More Practice';
  }

  Map<String, dynamic> toJson() => {
        's': surah,
        'sa': startAyah,
        'ea': endAyah,
        'c': completedAt.toIso8601String(),
        'e': entries.map((x) => x.toJson()).toList(growable: false),
      };

  static KitabahExamReport? fromJson(Map<String, dynamic> m) {
    final s = (m['s'] as num?)?.toInt();
    final sa = (m['sa'] as num?)?.toInt();
    final ea = (m['ea'] as num?)?.toInt();
    if (s == null || sa == null || ea == null) return null;
    final raw = (m['e'] as List?) ?? const [];
    final entries = <KitabahExamEntry>[];
    for (final item in raw) {
      if (item is Map<String, dynamic>) {
        final parsed = KitabahExamEntry.fromJson(item);
        if (parsed != null) entries.add(parsed);
      }
    }
    return KitabahExamReport(
      surah: s,
      startAyah: sa,
      endAyah: ea,
      entries: entries,
      completedAt: DateTime.tryParse((m['c'] as String?) ?? '') ?? DateTime.now(),
    );
  }
}

/// Summary of Mushaf-wide Kitabah progress ("Mushaf Tulisan Sendiri").
class KitabahMushafSummary {
  final int totalWrittenAyahs;
  final int totalImlaPassedAyahs;
  final int averageScore;
  final Map<int, int> writtenPerSurah;
  final Map<int, int> imlaPassedPerSurah;

  const KitabahMushafSummary({
    required this.totalWrittenAyahs,
    required this.totalImlaPassedAyahs,
    required this.averageScore,
    required this.writtenPerSurah,
    required this.imlaPassedPerSurah,
  });
}

/// Gamified Kids Mode profile (XP, Coins, Streak, Hearts, Stars & Mode preference).
class KitabahKidsProfile {
  final bool enabled;
  final int xp;
  final int coins;
  final int streak;
  final int hearts;
  final int totalStars;

  const KitabahKidsProfile({
    this.enabled = false,
    this.xp = 0,
    this.coins = 50,
    this.streak = 0,
    this.hearts = 3,
    this.totalStars = 0,
  });

  int get level => (xp ~/ 250) + 1;

  String levelTitle({required bool isId}) {
    if (level >= 10) return isId ? 'Master Khat Cilik' : 'Junior Khat Master';
    if (level >= 6) return isId ? 'Kaligrafer Hebat' : 'Super Calligrapher';
    if (level >= 3) return isId ? 'Penulis Ceria' : 'Joyful Writer';
    return isId ? 'Pemula Hebat' : 'Rising Star';
  }

  KitabahKidsProfile copyWith({
    bool? enabled,
    int? xp,
    int? coins,
    int? streak,
    int? hearts,
    int? totalStars,
  }) {
    return KitabahKidsProfile(
      enabled: enabled ?? this.enabled,
      xp: xp ?? this.xp,
      coins: coins ?? this.coins,
      streak: streak ?? this.streak,
      hearts: (hearts ?? this.hearts).clamp(0, 3),
      totalStars: totalStars ?? this.totalStars,
    );
  }

  /// Applies an accuracy evaluation (0..100) and returns updated profile + rewards.
  ({KitabahKidsProfile profile, int earnedXp, int earnedCoins, int stars})
      applyScore(int score) {
    if (score >= 82) {
      final int nextStreak = streak + 1;
      final int streakBonus = math.min(50, nextStreak * 10);
      final int gainedXp = 100 + streakBonus;
      final int gainedCoins = 25 + math.min(15, nextStreak * 3);
      return (
        profile: copyWith(
          xp: xp + gainedXp,
          coins: coins + gainedCoins,
          streak: nextStreak,
          hearts: math.min(3, hearts + 1),
          totalStars: totalStars + 3,
        ),
        earnedXp: gainedXp,
        earnedCoins: gainedCoins,
        stars: 3,
      );
    }
    if (score >= 62) {
      final int nextStreak = streak + 1;
      const int gainedXp = 60;
      const int gainedCoins = 15;
      return (
        profile: copyWith(
          xp: xp + gainedXp,
          coins: coins + gainedCoins,
          streak: nextStreak,
          hearts: math.min(3, hearts + (hearts < 3 ? 1 : 0)),
          totalStars: totalStars + 2,
        ),
        earnedXp: gainedXp,
        earnedCoins: gainedCoins,
        stars: 2,
      );
    }
    if (score >= 40) {
      const int gainedXp = 25;
      const int gainedCoins = 5;
      return (
        profile: copyWith(
          xp: xp + gainedXp,
          coins: coins + gainedCoins,
          totalStars: totalStars + 1,
        ),
        earnedXp: gainedXp,
        earnedCoins: gainedCoins,
        stars: 1,
      );
    }
    return (
      profile: copyWith(
        xp: xp + 10,
        streak: 0,
        hearts: math.max(1, hearts - 1),
      ),
      earnedXp: 10,
      earnedCoins: 0,
      stars: 0,
    );
  }

  Map<String, dynamic> toJson() => {
        'en': enabled,
        'xp': xp,
        'c': coins,
        's': streak,
        'h': hearts,
        'st': totalStars,
      };

  static KitabahKidsProfile fromJson(Map<String, dynamic> m) {
    return KitabahKidsProfile(
      enabled: (m['en'] as bool?) ?? false,
      xp: (m['xp'] as num?)?.toInt() ?? 0,
      coins: (m['c'] as num?)?.toInt() ?? 50,
      streak: (m['s'] as num?)?.toInt() ?? 0,
      hearts: ((m['h'] as num?)?.toInt() ?? 3).clamp(0, 3),
      totalStars: (m['st'] as num?)?.toInt() ?? 0,
    );
  }
}

/// Persistent Auto-Save, Gallery, Mushaf Kitabah Progress & Multi-Ayah Exam Store.
class KitabahStorageService {
  KitabahStorageService._();
  static final KitabahStorageService instance = KitabahStorageService._();

  static const String _worksKey = 'kitabah_saved_works_v1';
  static const String _examsKey = 'kitabah_exam_reports_v1';
  static const String _kidsProfileKey = 'kitabah_kids_profile_v1';
  static const int _maxSavedWorks = 60;
  static const int _maxExamReports = 20;

  bool _loaded = false;
  final Map<String, KitabahSavedWork> _works = {};
  final List<KitabahExamReport> _examReports = [];
  KitabahKidsProfile _kidsProfile = const KitabahKidsProfile();

  Future<void> ensureLoaded() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final rawWorks = prefs.getString(_worksKey);
      if (rawWorks != null && rawWorks.isNotEmpty) {
        final decoded = jsonDecode(rawWorks);
        if (decoded is List) {
          for (final item in decoded) {
            if (item is Map<String, dynamic>) {
              final work = KitabahSavedWork.fromJson(item);
              if (work != null) _works[work.key] = work;
            }
          }
        }
      }
      final rawExams = prefs.getString(_examsKey);
      if (rawExams != null && rawExams.isNotEmpty) {
        final decoded = jsonDecode(rawExams);
        if (decoded is List) {
          for (final item in decoded) {
            if (item is Map<String, dynamic>) {
              final report = KitabahExamReport.fromJson(item);
              if (report != null) _examReports.add(report);
            }
          }
        }
      }
      final rawKids = prefs.getString(_kidsProfileKey);
      if (rawKids != null && rawKids.isNotEmpty) {
        final decoded = jsonDecode(rawKids);
        if (decoded is Map<String, dynamic>) {
          _kidsProfile = KitabahKidsProfile.fromJson(decoded);
        }
      }
    } catch (_) {
      // Ignore corrupt storage gracefully
    }
  }

  /// Resets in-memory cache (helpful in unit tests).
  void resetForTest() {
    _loaded = false;
    _works.clear();
    _examReports.clear();
    _kidsProfile = const KitabahKidsProfile();
  }

  KitabahKidsProfile get kidsProfile => _kidsProfile;

  Future<void> saveKidsProfile(KitabahKidsProfile profile) async {
    await ensureLoaded();
    _kidsProfile = profile;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_kidsProfileKey, jsonEncode(profile.toJson()));
    } catch (_) {}
  }

  KitabahSavedWork? getWork(int surah, int ayah) => _works['${surah}_$ayah'];

  List<KitabahSavedWork> get allWorksSorted {
    final list = _works.values.toList();
    list.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return list;
  }

  List<KitabahExamReport> get examReports => List.unmodifiable(_examReports);

  KitabahMushafSummary computeMushafSummary() {
    final writtenPerSurah = <int, int>{};
    final imlaPerSurah = <int, int>{};
    int scoreSum = 0;
    int scoreCount = 0;
    int imlaPassed = 0;

    for (final w in _works.values) {
      if (w.strokes.isEmpty && w.bestScore == null) continue;
      writtenPerSurah[w.surah] = (writtenPerSurah[w.surah] ?? 0) + 1;
      if (w.imlaPassed) {
        imlaPassed++;
        imlaPerSurah[w.surah] = (imlaPerSurah[w.surah] ?? 0) + 1;
      }
      if (w.bestScore != null) {
        scoreSum += w.bestScore!;
        scoreCount++;
      }
    }

    return KitabahMushafSummary(
      totalWrittenAyahs:
          writtenPerSurah.values.fold<int>(0, (acc, v) => acc + v),
      totalImlaPassedAyahs: imlaPassed,
      averageScore: scoreCount > 0 ? (scoreSum / scoreCount).round() : 0,
      writtenPerSurah: writtenPerSurah,
      imlaPassedPerSurah: imlaPerSurah,
    );
  }

  Future<void> saveWork(KitabahSavedWork work) async {
    await ensureLoaded();
    final existing = _works[work.key];
    final int? mergedBestScore = (existing?.bestScore != null && work.bestScore != null)
        ? math.max(existing!.bestScore!, work.bestScore!)
        : (work.bestScore ?? existing?.bestScore);
    final bool mergedImla = (existing?.imlaPassed ?? false) || work.imlaPassed;

    _works[work.key] = KitabahSavedWork(
      surah: work.surah,
      ayah: work.ayah,
      khatStyleIndex: work.khatStyleIndex,
      modeName: work.modeName,
      bestScore: mergedBestScore,
      imlaPassed: mergedImla,
      canvasWidth: work.canvasWidth,
      canvasHeight: work.canvasHeight,
      updatedAt: work.updatedAt,
      strokes: work.strokes,
    );

    if (_works.length > _maxSavedWorks) {
      final sorted = allWorksSorted;
      for (int i = _maxSavedWorks; i < sorted.length; i++) {
        _works.remove(sorted[i].key);
      }
    }
    await _persistWorks();
  }

  Future<void> deleteWork(int surah, int ayah) async {
    await ensureLoaded();
    _works.remove('${surah}_$ayah');
    await _persistWorks();
  }

  Future<void> saveExamReport(KitabahExamReport report) async {
    await ensureLoaded();
    _examReports.insert(0, report);
    if (_examReports.length > _maxExamReports) {
      _examReports.removeRange(_maxExamReports, _examReports.length);
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _examsKey,
        jsonEncode(_examReports.map((e) => e.toJson()).toList(growable: false)),
      );
    } catch (_) {}
  }

  Future<void> _persistWorks() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final list = allWorksSorted.map((e) => e.toJson()).toList(growable: false);
      await prefs.setString(_worksKey, jsonEncode(list));
    } catch (_) {}
  }
}
