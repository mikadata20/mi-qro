import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app_state.dart';
import 'hafiz_srs_service.dart';
import 'highlighting_controller.dart';
import 'prayer_flow_models.dart';
import 'quran_study_service.dart' show QuranJuzCatalog, QuranJuzInfo;

/// User daily-schedule personas calibrated to realistic Indonesian lifestyles.
enum HafizPersona {
  santri(
    id: 'santri',
    labelId: 'Santri / Full-Time',
    labelEn: 'Full-Time Santri',
    taglineId: 'Target akselerasi • 4 blok waktu/hari',
    taglineEn: 'Accelerated track • 4 blocks/day',
    defaultAyahsPerDay: 18,
    minAyahsPerDay: 8,
    maxAyahsPerDay: 35,
    minutesPerDay: 75,
    audioFirst: false,
    defaultSlots: ['subuh', 'dhuha', 'ashar', 'maghrib'],
    methodNoteId: 'Mushaf + Tikrar + Kitabah + Setor AI harian',
    methodNoteEn: 'Mushaf + Tikrar + Writing + Daily AI Tasmi\'',
    accentHex: 0xFF10B981,
  ),
  siswa(
    id: 'siswa',
    labelId: 'Siswa / Mahasiswa',
    labelEn: 'Student',
    taglineId: '2 blok × 15 menit • Ba\'da Subuh & Maghrib',
    taglineEn: '2 × 15 min blocks • After Fajr & Maghrib',
    defaultAyahsPerDay: 6,
    minAyahsPerDay: 3,
    maxAyahsPerDay: 15,
    minutesPerDay: 30,
    audioFirst: false,
    defaultSlots: ['subuh', 'maghrib'],
    methodNoteId: 'Tikrar pagi + Setor Blur AI sore tanpa ganggu sekolah',
    methodNoteEn: 'Morning Tikrar + Evening AI Blur without disrupting study',
    accentHex: 0xFF38BDF8,
  ),
  pekerja(
    id: 'pekerja',
    labelId: 'Pekerja / Profesional',
    labelEn: 'Working Professional',
    taglineId: '3 micro-sesi × 7 menit • Subuh, Jalan, Malam',
    taglineEn: '3 × 7 min micro-sessions • Fajr, Commute, Night',
    defaultAyahsPerDay: 4,
    minAyahsPerDay: 2,
    maxAyahsPerDay: 10,
    minutesPerDay: 21,
    audioFirst: true,
    defaultSlots: ['subuh', 'siang', 'malam'],
    methodNoteId: 'Audio Hands-Free saat perjalanan + Setor AI 7 mnt malam',
    methodNoteEn: 'Hands-Free commute audio + 7 min evening AI verification',
    accentHex: 0xFFF59E0B,
  ),
  petani(
    id: 'petani',
    labelId: 'Petani / Lapangan / IRT',
    labelEn: 'Farmer / Field / Homemaker',
    taglineId: 'Mode Telinga (Ear-Hifz) sambil kerja + 5 mnt Maghrib',
    taglineEn: 'Ear-First audio while working + 5 min Maghrib recite',
    defaultAyahsPerDay: 3,
    minAyahsPerDay: 1,
    maxAyahsPerDay: 8,
    minutesPerDay: 15,
    audioFirst: true,
    defaultSlots: ['subuh', 'dhuha', 'maghrib'],
    methodNoteId: 'HP di saku (Audio Hands-Free di ladang/dapur) + setor suara',
    methodNoteEn: 'Pocket Hands-Free audio during work + quick voice check',
    accentHex: 0xFF8B5CF6,
  );

  final String id;
  final String labelId;
  final String labelEn;
  final String taglineId;
  final String taglineEn;
  final int defaultAyahsPerDay;
  final int minAyahsPerDay;
  final int maxAyahsPerDay;
  final int minutesPerDay;
  final bool audioFirst;
  final List<String> defaultSlots;
  final String methodNoteId;
  final String methodNoteEn;
  final int accentHex;

  const HafizPersona({
    required this.id,
    required this.labelId,
    required this.labelEn,
    required this.taglineId,
    required this.taglineEn,
    required this.defaultAyahsPerDay,
    required this.minAyahsPerDay,
    required this.maxAyahsPerDay,
    required this.minutesPerDay,
    required this.audioFirst,
    required this.defaultSlots,
    required this.methodNoteId,
    required this.methodNoteEn,
    required this.accentHex,
  });

  static HafizPersona byId(String? id) {
    for (final p in values) {
      if (p.id == id) return p;
    }
    return pekerja;
  }
}

/// Stepped memorization goal tracks so beginners never feel overwhelmed.
enum HafizGoalTrack {
  pilihan(
    id: 'pilihan',
    labelId: 'Surah Pilihan',
    labelEn: 'Selected Surahs',
    subtitleId: 'Al-Mulk, Yasin, Ar-Rahman, Al-Waqi\'ah, Al-Kahfi 1–10',
    subtitleEn: 'Al-Mulk, Yasin, Ar-Rahman, Al-Waqi\'ah, Al-Kahfi 1–10',
  ),
  juz30(
    id: 'juz30',
    labelId: 'Juz 30 (Juz \'Amma)',
    labelEn: 'Juz 30 (Juz \'Amma)',
    subtitleId: '37 Surah dari An-Naba\' hingga An-Nas (564 ayat)',
    subtitleEn: '37 Surahs from An-Naba\' to An-Nas (564 ayahs)',
  ),
  fiveJuz(
    id: 'five_juz',
    labelId: 'Target 5 Juz (26–30)',
    labelEn: '5 Juz Track (26–30)',
    subtitleId: 'Surah Al-Ahqaf (46) hingga An-Nas (114)',
    subtitleEn: 'Surah Al-Ahqaf (46) to An-Nas (114)',
  ),
  khatam30(
    id: 'khatam30',
    labelId: 'Khatam 30 Juz Penuh',
    labelEn: 'Full 30 Juz Khatam',
    subtitleId: '604 Halaman • 6.236 Ayat (Al-Fatihah – An-Nas)',
    subtitleEn: '604 Pages • 6,236 Ayahs (Al-Fatihah – An-Nas)',
  ),
  turkishUtsmani(
    id: 'turkish_utsmani',
    labelId: 'Metode Turki (Utsmani / Çiğ)',
    labelEn: 'Turkish Method (Utsmani / Çiğ)',
    subtitleId: 'Halaman akhir→awal lintas 30 Juz (Hal.20 Juz 1–30, lalu Hal.19...)',
    subtitleEn: 'Last-to-first page cycle across all 30 Juz (P.20 Juz 1–30, then P.19...)',
  ),
  famiBiSyauqin(
    id: 'fami_bi_syauqin',
    labelId: 'Muroja\'ah Fami bi Syauqin (7 Hari)',
    labelEn: 'Fami bi Syauqin (7-Day Khatam)',
    subtitleId: 'Siklus 7 Hizb Sahabat: 3–5–7–9–11–13 Surat + Hizbul Mufashshal',
    subtitleEn: 'Classical 7-day cycle: 3–5–7–9–11–13 Surahs + Mufassal',
  );

  final String id;
  final String labelId;
  final String labelEn;
  final String subtitleId;
  final String subtitleEn;

  const HafizGoalTrack({
    required this.id,
    required this.labelId,
    required this.labelEn,
    required this.subtitleId,
    required this.subtitleEn,
  });

  static HafizGoalTrack byId(String? id) {
    for (final g in values) {
      if (g.id == id) return g;
    }
    return juz30;
  }

  /// Ordered list of `(surah, startAyah, endAyah)` blocks composing this track.
  List<(int surah, int start, int end)> get orderedSegments {
    switch (this) {
      case HafizGoalTrack.pilihan:
        return const [
          (67, 1, 30), // Al-Mulk
          (18, 1, 10), // Al-Kahfi 1-10
          (32, 1, 30), // As-Sajdah
          (55, 1, 78), // Ar-Rahman
          (56, 1, 96), // Al-Waqi'ah
          (36, 1, 83), // Yasin
        ];
      case HafizGoalTrack.juz30:
        return [
          for (int s = 114; s >= 78; s--)
            (s, 1, QuranMetadata.getAyahCount(s).clamp(1, 286)),
        ];
      case HafizGoalTrack.fiveJuz:
        return [
          for (int s = 114; s >= 46; s--)
            (s, 1, QuranMetadata.getAyahCount(s).clamp(1, 286)),
        ];
      case HafizGoalTrack.khatam30:
        return [
          for (int s = 1; s <= 114; s++)
            (s, 1, QuranMetadata.getAyahCount(s).clamp(1, 286)),
        ];
      case HafizGoalTrack.turkishUtsmani:
        return HafizProgramService.buildTurkishUtsmaniSegments();
      case HafizGoalTrack.famiBiSyauqin:
        return [
          for (int s = 1; s <= 114; s++)
            (s, 1, QuranMetadata.getAyahCount(s).clamp(1, 286)),
        ];
    }
  }

  int get totalAyahs {
    int sum = 0;
    for (final seg in orderedSegments) {
      sum += (seg.$3 - seg.$2 + 1).clamp(1, 286);
    }
    return sum;
  }
}

/// 4-Tier Anti-Dropout Rescue state automatically computed from user's discipline & AI scores.
enum HafizRescueMode {
  onTrack, // All healthy: normal Sabaq + Muroja'ah
  qadhaRingan, // Missed 1 day: offer gentle +1 ayah catchup or calm reschedule
  freezeSabaq, // Missed 2-4 days: pause new memorization, 100% Sabqi rescue muroja'ah
  downshiftClinic, // 2+ consecutive AI scores < 80%: reduce daily load -35% + weak spot drill
  survivalMode, // Missed >= 5 days OR manual "Musim Sibuk": 3-min audio muroja'ah keeps streak alive
}

@immutable
class HafizCompletionEstimate {
  final int totalAyahs;
  final int completedAyahs;
  final int remainingAyahs;
  final int effectiveAyahsPerDay;
  final int estimatedDays;
  final DateTime estimatedDate;

  const HafizCompletionEstimate({
    required this.totalAyahs,
    required this.completedAyahs,
    required this.remainingAyahs,
    required this.effectiveAyahsPerDay,
    required this.estimatedDays,
    required this.estimatedDate,
  });

  double get progressRatio =>
      totalAyahs <= 0 ? 0.0 : (completedAyahs / totalAyahs).clamp(0.0, 1.0);

  String durationLabel({required bool isId}) {
    if (remainingAyahs <= 0) return isId ? 'Selesai! 🎉' : 'Completed! 🎉';
    if (estimatedDays <= 45) {
      return isId ? '±$estimatedDays hari' : '~$estimatedDays days';
    }
    final months = (estimatedDays / 30.4).round();
    if (months < 12) {
      return isId ? '±$months bulan' : '~$months months';
    }
    final years = estimatedDays / 365.25;
    final yStr = years.toStringAsFixed(1);
    return isId ? '±$yStr tahun ($months bln)' : '~$yStr years ($months mo)';
  }

  String formattedDate({required bool isId}) {
    const monthsId = [
      'Jan', 'Feb', 'Mar', 'Apr', 'Mei', 'Jun',
      'Jul', 'Agu', 'Sep', 'Okt', 'Nov', 'Des',
    ];
    const monthsEn = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
    ];
    final mList = isId ? monthsId : monthsEn;
    return '${estimatedDate.day} ${mList[estimatedDate.month - 1]} ${estimatedDate.year}';
  }
}

@immutable
class TodayHafizMission {
  final int surah;
  final int startAyah;
  final int endAyah;
  final int ayahCount;
  final HafizRescueMode rescueMode;
  final bool isMurojaahOnly;
  final bool talqinDone;
  final bool tikrarDone;
  final bool tasmiDone;
  final int? tasmiScore;
  final bool sholatAppliedDone;

  const TodayHafizMission({
    required this.surah,
    required this.startAyah,
    required this.endAyah,
    required this.ayahCount,
    required this.rescueMode,
    required this.isMurojaahOnly,
    required this.talqinDone,
    required this.tikrarDone,
    required this.tasmiDone,
    required this.tasmiScore,
    required this.sholatAppliedDone,
  });

  bool get isFullyDone => tasmiDone;
}

/// Persistent certification / best-score record for a single Juz (1..30) exam.
@immutable
class HafizJuzExamRecord {
  final int juz;
  final int bestScore;
  final int attempts;
  final int lastExamAtMs;

  const HafizJuzExamRecord({
    required this.juz,
    required this.bestScore,
    required this.attempts,
    required this.lastExamAtMs,
  });

  bool get isPassed => bestScore >= 85;
  bool get isMumtaz => bestScore >= 92;

  Map<String, dynamic> toJson() => {
        'juz': juz,
        'bestScore': bestScore,
        'attempts': attempts,
        'lastExamAtMs': lastExamAtMs,
      };

  static HafizJuzExamRecord fromJson(Map<String, dynamic> m) =>
      HafizJuzExamRecord(
        juz: ((m['juz'] as num?)?.toInt() ?? 1).clamp(1, 30),
        bestScore: ((m['bestScore'] as num?)?.toInt() ?? 0).clamp(0, 100),
        attempts: ((m['attempts'] as num?)?.toInt() ?? 0).clamp(0, 9999),
        lastExamAtMs: (m['lastExamAtMs'] as num?)?.toInt() ?? 0,
      );
}

/// Live mastery & memorization breakdown for a single Juz (1..30).
@immutable
class HafizJuzProgressSnapshot {
  final int juz;
  final QuranJuzInfo info;
  final int totalAyahs;
  final int memorizedAyahs;
  final int avgMutqin;
  final List<(int surah, int start, int end)> segments;
  final HafizJuzExamRecord? examRecord;

  const HafizJuzProgressSnapshot({
    required this.juz,
    required this.info,
    required this.totalAyahs,
    required this.memorizedAyahs,
    required this.avgMutqin,
    required this.segments,
    required this.examRecord,
  });

  double get ratio =>
      totalAyahs <= 0 ? 0.0 : (memorizedAyahs / totalAyahs).clamp(0.0, 1.0);
  int get percent => (ratio * 100).round().clamp(0, 100);
  bool get isFullyMemorized => totalAyahs > 0 && memorizedAyahs >= totalAyahs;
  bool get isPassedExam => examRecord?.isPassed ?? false;
  bool get isMumtaz => examRecord?.isMumtaz ?? false;
  bool get needsMurojaah => memorizedAyahs > 0 && avgMutqin > 0 && avgMutqin < 65;
}

/// Persistent **Adaptive Hifz Program & Anti-Dropout Engine**.
///
/// Tailors daily Quran memorization plans to real-world schedules (Santri,
/// Student, Office Worker, Farmer/Field Worker/Homemaker), tracks completion
/// milestones, and executes a 4-tier Rescue Protocol when targets are missed.
class HafizProgramService extends ChangeNotifier {
  HafizProgramService._();
  static final HafizProgramService instance = HafizProgramService._();

  static const String _prefKey = 'miqro_hafiz_adaptive_program_v1';

  bool _loaded = false;
  bool _isEnrolled = false;
  HafizPersona _persona = HafizPersona.pekerja;
  HafizGoalTrack _goalTrack = HafizGoalTrack.juz30;
  int _ayahsPerDay = 4;
  List<String> _goldenSlots = ['subuh', 'maghrib'];

  // Curriculum progress cursor (number of ayahs completed inside _goalTrack)
  int _completedAyahsInTrack = 0;
  int _totalCompletedDays = 0;
  String _lastCompletedDay = '';

  // Rescue / Anti-Dropout state
  bool _busySurvivalMode = false;
  bool _downshiftActive = false;
  int _qadhaBonusAyahsRemainingDays = 0;
  int _consecutiveLowScores = 0;
  bool _sabaqFreezeClearedToday = false;
  String _sabaqFreezeClearedDay = '';

  // Today's 3-step checklist + Sholat lock-in
  String _checklistDay = '';
  bool _talqinDone = false;
  bool _tikrarDone = false;
  bool _tasmiDone = false;
  int? _tasmiScore;
  bool _sholatAppliedDone = false;

  // 30-Juz Exam & Certification records (Tahap 2)
  final Map<int, HafizJuzExamRecord> _juzExamRecords = {};
  int _totalExamsTaken = 0;
  int _lastExamScore = 0;

  // 60-day daily discipline & AI score log ('yyyy-MM-dd' -> score 0..100) (Tahap 3)
  final Map<String, int> _dailyActivityScores = {};

  // SRS units currently assigned to Sholat Muroja'ah awaiting post-prayer checkoff
  final List<String> _pendingSholatSrsUnitIds = [];

  List<String> get pendingSholatSrsUnitIds =>
      List.unmodifiable(_pendingSholatSrsUnitIds);

  bool get isLoaded => _loaded;
  bool get isEnrolled => _isEnrolled;
  HafizPersona get persona => _persona;
  HafizGoalTrack get goalTrack => _goalTrack;
  int get ayahsPerDay => _ayahsPerDay;
  List<String> get goldenSlots => List.unmodifiable(_goldenSlots);
  int get completedAyahsInTrack => _completedAyahsInTrack;
  int get totalCompletedDays => _totalCompletedDays;
  bool get busySurvivalMode => _busySurvivalMode;
  bool get downshiftActive => _downshiftActive;
  int get qadhaBonusDaysLeft => _qadhaBonusAyahsRemainingDays;
  int get consecutiveLowScores => _consecutiveLowScores;
  int get passedJuzCount =>
      _juzExamRecords.values.where((r) => r.isPassed).length;
  int get totalExamsTaken => _totalExamsTaken;
  int get lastExamScore => _lastExamScore;

  HafizJuzExamRecord? juzExamRecord(int juz) => _juzExamRecords[juz];

  int? scoreForDay(DateTime d) => _dailyActivityScores[_dayKey(d)];

  int get completedDaysLast7 {
    final now = DateTime.now();
    int count = 0;
    for (int i = 0; i < 7; i++) {
      final k = _dayKey(now.subtract(Duration(days: i)));
      if ((_dailyActivityScores[k] ?? 0) > 0) count++;
    }
    return count;
  }

  int get weeklyAvgScore {
    final now = DateTime.now();
    int sum = 0;
    int count = 0;
    for (int i = 0; i < 7; i++) {
      final sc = _dailyActivityScores[_dayKey(now.subtract(Duration(days: i)))];
      if (sc != null && sc > 0) {
        sum += sc;
        count++;
      }
    }
    return count == 0 ? 0 : (sum / count).round().clamp(0, 100);
  }

  int get completedDaysLast28 {
    final now = DateTime.now();
    int count = 0;
    for (int i = 0; i < 28; i++) {
      final k = _dayKey(now.subtract(Duration(days: i)));
      if ((_dailyActivityScores[k] ?? 0) > 0) count++;
    }
    return count;
  }

  int get disciplinePercent28 =>
      ((completedDaysLast28 / 28.0) * 100).round().clamp(0, 100);

  void _recordDailyActivity(int score) {
    final clamped = score.clamp(1, 100);
    final prev = _dailyActivityScores[_todayKey] ?? 0;
    if (clamped > prev) {
      _dailyActivityScores[_todayKey] = clamped;
    }
    // Keep only last 60 days so SharedPreferences payload stays tiny
    if (_dailyActivityScores.length > 60) {
      final keys = _dailyActivityScores.keys.toList()..sort();
      while (keys.length > 60) {
        _dailyActivityScores.remove(keys.removeAt(0));
      }
    }
  }

  String _dayKey(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  String get _todayKey => _dayKey(DateTime.now());

  /// Number of full calendar days missed since last completed session.
  int get missedDaysCount {
    if (!_isEnrolled || _lastCompletedDay.isEmpty) return 0;
    try {
      final parts = _lastCompletedDay.split('-').map(int.parse).toList();
      if (parts.length != 3) return 0;
      final last = DateTime(parts[0], parts[1], parts[2]);
      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day);
      final diff = today.difference(last).inDays;
      // diff == 0 (done today) or diff == 1 (done yesterday, due today) => 0 missed
      return (diff - 1).clamp(0, 365);
    } catch (_) {
      return 0;
    }
  }

  /// Active 4-tier Rescue Protocol mode for today.
  HafizRescueMode get rescueMode {
    if (!_isEnrolled) return HafizRescueMode.onTrack;
    final missed = missedDaysCount;
    if (_busySurvivalMode || missed >= 5) {
      return HafizRescueMode.survivalMode;
    }
    if (missed >= 2 &&
        !(_sabaqFreezeClearedToday && _sabaqFreezeClearedDay == _todayKey)) {
      return HafizRescueMode.freezeSabaq;
    }
    if (_downshiftActive || _consecutiveLowScores >= 2) {
      return HafizRescueMode.downshiftClinic;
    }
    if (missed == 1) {
      return HafizRescueMode.qadhaRingan;
    }
    return HafizRescueMode.onTrack;
  }

  /// Effective ayahs assigned for today after Rescue Protocol adjustments.
  int get effectiveAyahsToday {
    final mode = rescueMode;
    if (mode == HafizRescueMode.survivalMode ||
        mode == HafizRescueMode.freezeSabaq) {
      return 0; // Muroja'ah only!
    }
    int base = _ayahsPerDay;
    if (mode == HafizRescueMode.downshiftClinic) {
      base = (base * 0.65).round().clamp(2, base);
    }
    if (_qadhaBonusAyahsRemainingDays > 0) {
      base += 1;
    }
    return base.clamp(1, 40);
  }

  /// Computes live realistic completion estimate for any persona/track/pace combo.
  static HafizCompletionEstimate computeEstimate({
    required HafizGoalTrack track,
    required int completedAyahs,
    required int ayahsPerDay,
    bool survivalMode = false,
    bool downshiftActive = false,
  }) {
    final total = track.totalAyahs;
    final done = completedAyahs.clamp(0, total);
    final rem = (total - done).clamp(0, total);
    int eff = ayahsPerDay.clamp(1, 40);
    if (downshiftActive) eff = (eff * 0.65).round().clamp(2, eff);
    if (survivalMode) eff = 1;
    final days = rem == 0 ? 0 : (rem / eff).ceil();
    return HafizCompletionEstimate(
      totalAyahs: total,
      completedAyahs: done,
      remainingAyahs: rem,
      effectiveAyahsPerDay: eff,
      estimatedDays: days,
      estimatedDate: DateTime.now().add(Duration(days: days)),
    );
  }

  HafizCompletionEstimate get currentEstimate => computeEstimate(
        track: _goalTrack,
        completedAyahs: _completedAyahsInTrack,
        ayahsPerDay: _ayahsPerDay,
        survivalMode: _busySurvivalMode,
        downshiftActive: _downshiftActive,
      );

  /// Resolves the exact `(surah, startAyah, endAyah)` block for today's mission.
  TodayHafizMission get todayMission {
    _syncChecklistDay();
    final mode = rescueMode;

    // If Freeze Sabaq or Survival Mode: pull most urgent unit from HafizSrsService
    if (mode == HafizRescueMode.freezeSabaq ||
        mode == HafizRescueMode.survivalMode) {
      final srs = HafizSrsService.instance;
      if (srs.units.isNotEmpty) {
        final sorted = List<HafizMemoryUnit>.from(srs.units)
          ..sort((a, b) => a.effectiveStrength.compareTo(b.effectiveStrength));
        final urgent = sorted.first;
        return TodayHafizMission(
          surah: urgent.surah,
          startAyah: urgent.startAyah,
          endAyah: urgent.endAyah,
          ayahCount: urgent.ayahCount,
          rescueMode: mode,
          isMurojaahOnly: true,
          talqinDone: _talqinDone,
          tikrarDone: _tikrarDone,
          tasmiDone: _tasmiDone,
          tasmiScore: _tasmiScore,
          sholatAppliedDone: _sholatAppliedDone,
        );
      }
    }

    final (s, a1, a2) = _resolveNextBlockInTrack(
      _goalTrack,
      _completedAyahsInTrack,
      effectiveAyahsToday.clamp(1, 40),
    );
    return TodayHafizMission(
      surah: s,
      startAyah: a1,
      endAyah: a2,
      ayahCount: (a2 - a1 + 1).clamp(1, 286),
      rescueMode: mode,
      isMurojaahOnly: false,
      talqinDone: _talqinDone,
      tikrarDone: _tikrarDone,
      tasmiDone: _tasmiDone,
      tasmiScore: _tasmiScore,
      sholatAppliedDone: _sholatAppliedDone,
    );
  }

  (int surah, int start, int end) _resolveNextBlockInTrack(
    HafizGoalTrack track,
    int offsetAyahs,
    int desiredCount,
  ) {
    int remainingOffset = offsetAyahs;
    final segments = track.orderedSegments;
    for (final seg in segments) {
      final len = (seg.$3 - seg.$2 + 1).clamp(1, 286);
      if (remainingOffset < len) {
        final start = seg.$2 + remainingOffset;
        final end = (start + desiredCount - 1).clamp(start, seg.$3);
        return (seg.$1, start, end);
      }
      remainingOffset -= len;
    }
    final last = segments.last;
    return (last.$1, last.$2, last.$3);
  }

  void _syncChecklistDay() {
    final today = _todayKey;
    if (_checklistDay != today) {
      _checklistDay = today;
      _talqinDone = false;
      _tikrarDone = false;
      _tasmiDone = false;
      _tasmiScore = null;
      _sholatAppliedDone = false;
    }
  }

  Future<void> ensureLoaded() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_prefKey);
      if (raw != null && raw.isNotEmpty) {
        final m = jsonDecode(raw) as Map<String, dynamic>;
        _isEnrolled = (m['isEnrolled'] as bool?) ?? false;
        _persona = HafizPersona.byId(m['persona'] as String?);
        _goalTrack = HafizGoalTrack.byId(m['goalTrack'] as String?);
        _ayahsPerDay = ((m['ayahsPerDay'] as num?)?.toInt() ??
                _persona.defaultAyahsPerDay)
            .clamp(1, 40);
        final slots = (m['goldenSlots'] as List<dynamic>?)
            ?.map((e) => e.toString())
            .toList();
        if (slots != null && slots.isNotEmpty) {
          _goldenSlots = slots;
        } else {
          _goldenSlots = List<String>.from(_persona.defaultSlots);
        }
        _completedAyahsInTrack =
            (m['completedAyahsInTrack'] as num?)?.toInt() ?? 0;
        _totalCompletedDays = (m['totalCompletedDays'] as num?)?.toInt() ?? 0;
        _lastCompletedDay = (m['lastCompletedDay'] as String?) ?? '';
        _busySurvivalMode = (m['busySurvivalMode'] as bool?) ?? false;
        _downshiftActive = (m['downshiftActive'] as bool?) ?? false;
        _qadhaBonusAyahsRemainingDays =
            (m['qadhaBonusDays'] as num?)?.toInt() ?? 0;
        _consecutiveLowScores =
            (m['consecutiveLowScores'] as num?)?.toInt() ?? 0;
        _sabaqFreezeClearedDay = (m['sabaqFreezeClearedDay'] as String?) ?? '';
        _sabaqFreezeClearedToday = _sabaqFreezeClearedDay == _todayKey;

        _checklistDay = (m['checklistDay'] as String?) ?? '';
        if (_checklistDay == _todayKey) {
          _talqinDone = (m['talqinDone'] as bool?) ?? false;
          _tikrarDone = (m['tikrarDone'] as bool?) ?? false;
          _tasmiDone = (m['tasmiDone'] as bool?) ?? false;
          _tasmiScore = (m['tasmiScore'] as num?)?.toInt();
          _sholatAppliedDone = (m['sholatAppliedDone'] as bool?) ?? false;
        }
        final rawExams = m['juzExams'] as List<dynamic>?;
        _juzExamRecords.clear();
        if (rawExams != null) {
          for (final item in rawExams.whereType<Map<String, dynamic>>()) {
            final rec = HafizJuzExamRecord.fromJson(item);
            _juzExamRecords[rec.juz] = rec;
          }
        }
        _totalExamsTaken = (m['totalExamsTaken'] as num?)?.toInt() ?? 0;
        _lastExamScore = (m['lastExamScore'] as num?)?.toInt() ?? 0;
        _dailyActivityScores.clear();
        final rawDaily = m['dailyActivity'];
        if (rawDaily is Map) {
          for (final e in rawDaily.entries) {
            final v = (e.value as num?)?.toInt();
            if (v != null && v > 0) {
              _dailyActivityScores[e.key.toString()] = v.clamp(1, 100);
            }
          }
        }
      }
    } catch (_) {}
    notifyListeners();
  }

  Future<void> _persist() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _prefKey,
        jsonEncode({
          'isEnrolled': _isEnrolled,
          'persona': _persona.id,
          'goalTrack': _goalTrack.id,
          'ayahsPerDay': _ayahsPerDay,
          'goldenSlots': _goldenSlots,
          'completedAyahsInTrack': _completedAyahsInTrack,
          'totalCompletedDays': _totalCompletedDays,
          'lastCompletedDay': _lastCompletedDay,
          'busySurvivalMode': _busySurvivalMode,
          'downshiftActive': _downshiftActive,
          'qadhaBonusDays': _qadhaBonusAyahsRemainingDays,
          'consecutiveLowScores': _consecutiveLowScores,
          'sabaqFreezeClearedDay': _sabaqFreezeClearedDay,
          'checklistDay': _checklistDay,
          'talqinDone': _talqinDone,
          'tikrarDone': _tikrarDone,
          'tasmiDone': _tasmiDone,
          'tasmiScore': _tasmiScore,
          'sholatAppliedDone': _sholatAppliedDone,
          'juzExams': _juzExamRecords.values.map((r) => r.toJson()).toList(),
          'totalExamsTaken': _totalExamsTaken,
          'lastExamScore': _lastExamScore,
          'dailyActivity': _dailyActivityScores,
        }),
      );
    } catch (_) {}
  }

  /// Enrolls or updates the user's Adaptive Hifz Program.
  Future<void> saveProgram({
    required HafizPersona persona,
    required HafizGoalTrack goalTrack,
    required int ayahsPerDay,
    required List<String> goldenSlots,
    bool resetProgress = false,
  }) async {
    await ensureLoaded();
    final bool trackChanged = _goalTrack != goalTrack;
    _isEnrolled = true;
    _persona = persona;
    _goalTrack = goalTrack;
    _ayahsPerDay = ayahsPerDay.clamp(1, 40);
    _goldenSlots =
        goldenSlots.isEmpty ? List<String>.from(persona.defaultSlots) : goldenSlots;
    if (resetProgress || trackChanged) {
      _completedAyahsInTrack = 0;
      _downshiftActive = false;
      _consecutiveLowScores = 0;
      _qadhaBonusAyahsRemainingDays = 0;
    }
    _syncChecklistDay();
    notifyListeners();
    await _persist();
  }

  Future<void> setStepDone({
    bool? talqin,
    bool? tikrar,
    bool? sholatApplied,
  }) async {
    await ensureLoaded();
    _syncChecklistDay();
    if (talqin != null) _talqinDone = talqin;
    if (tikrar != null) _tikrarDone = tikrar;
    if (sholatApplied != null) _sholatAppliedDone = sholatApplied;
    notifyListeners();
    await _persist();
  }

  /// Records today's Tasmi' AI verification score (0..100).
  ///
  /// - `>= 90%`: Passes today's mission, adds Sabaq block to [HafizSrsService],
  ///   advances cursor, and clears any downshift/freeze!
  /// - `70..89%`: Partial pass (keeps user encouraged, queues SRS review soon).
  /// - `< 70%`: Triggers Weak-Spot clinic; after 2× triggers **Auto-Downshift**!
  Future<String> recordTodayTasmiResult(
    int scorePercent, {
    required bool isId,
  }) async {
    await ensureLoaded();
    _syncChecklistDay();
    final mission = todayMission;
    final clamped = scorePercent.clamp(0, 100);
    _tasmiScore = clamped;

    // Case 1: Muroja'ah-only rescue day (Freeze Sabaq or Survival Mode)
    if (mission.isMurojaahOnly) {
      _tasmiDone = true;
      _lastCompletedDay = _todayKey;
      _totalCompletedDays++;
      _sabaqFreezeClearedToday = true;
      _sabaqFreezeClearedDay = _todayKey;
      _recordDailyActivity(clamped);

      final srs = HafizSrsService.instance;
      await srs.ensureLoaded();
      final match = srs.units.where((u) =>
          u.surah == mission.surah && u.startAyah == mission.startAyah);
      if (match.isNotEmpty) {
        await srs.recordReview(match.first.id, clamped);
      }
      notifyListeners();
      await _persist();
      return isId
          ? '🎉 Muroja\'ah penyelamatan selesai! Hafalan lama aman & streak terjaga.'
          : '🎉 Rescue muroja\'ah complete! Your memory & streak are safe.';
    }

    // Case 2: Normal Sabaq verification
    if (clamped >= 90) {
      _tasmiDone = true;
      _consecutiveLowScores = 0;
      _recordDailyActivity(clamped);
      if (_downshiftActive) {
        _downshiftActive = false; // Automatically recover pace once strong again!
      }
      if (_qadhaBonusAyahsRemainingDays > 0) {
        _qadhaBonusAyahsRemainingDays--;
      }
      _completedAyahsInTrack = (_completedAyahsInTrack + mission.ayahCount)
          .clamp(0, _goalTrack.totalAyahs);
      if (_lastCompletedDay != _todayKey) {
        _lastCompletedDay = _todayKey;
        _totalCompletedDays++;
      }

      // Register newly memorized block into 3-Track SRS schedule
      await HafizSrsService.instance.addUnit(
        surah: mission.surah,
        startAyah: mission.startAyah,
        endAyah: mission.endAyah,
        initialStrength: clamped,
      );
      notifyListeners();
      await _persist();
      return isId
          ? '✅ Sah Lulus ($clamped%)! Blok ayat masuk jadwal 3-Track SRS & siap dipakai sholat.'
          : '✅ Passed ($clamped%)! Added to 3-Track SRS & ready for Prayer recitation.';
    } else if (clamped >= 70) {
      _tasmiDone = false;
      _consecutiveLowScores = (_consecutiveLowScores + 1).clamp(0, 5);
      await HafizSrsService.instance.queueWeakAyahForTomorrow(
        mission.surah,
        mission.startAyah,
      );
      if (_consecutiveLowScores >= 2) {
        _downshiftActive = true;
      }
      notifyListeners();
      await _persist();
      return isId
          ? '🟡 Hampir lancar ($clamped%). Ulangi 2× di Tikrar lalu setor ulang untuk target ≥90%.'
          : '🟡 Almost there ($clamped%). Repeat 2× in Tikrar to hit ≥90%.';
    } else {
      _tasmiDone = false;
      _consecutiveLowScores++;
      await HafizSrsService.instance.queueWeakAyahForTomorrow(
        mission.surah,
        mission.startAyah,
      );
      if (_consecutiveLowScores >= 2) {
        _downshiftActive = true;
      }
      notifyListeners();
      await _persist();
      return _downshiftActive
          ? (isId
              ? '🟣 Auto-Downshift aktif: porsi diturunkan sementara agar lebih ringan & mutqin.'
              : '🟣 Auto-Downshift active: daily load lightened temporarily for mastery.')
          : (isId
              ? '🔁 Belum lulus ($clamped%). Tenang — fokus ulangi di Tikrar & Rabt dulu.'
              : '🔁 Not passed yet ($clamped%). Take it easy — drill in Tikrar & Rabt first.');
    }
  }

  // --- Rescue Protocol Actions ---

  /// Action for 1 missed day: peacefully shift ETA without piling guilt/debt.
  Future<void> acceptGentleReschedule() async {
    await ensureLoaded();
    _lastCompletedDay = _dayKey(DateTime.now().subtract(const Duration(days: 1)));
    notifyListeners();
    await _persist();
  }

  /// Action for 1 missed day: gently spread catch-up (+1 ayah/day for 3 days).
  Future<void> activateQadhaCicil() async {
    await ensureLoaded();
    _qadhaBonusAyahsRemainingDays = 3;
    _lastCompletedDay = _dayKey(DateTime.now().subtract(const Duration(days: 1)));
    notifyListeners();
    await _persist();
  }

  /// Toggles "Mode Musim Sibuk / Survival Mode (3 menit audio/hari)".
  Future<void> setBusySurvivalMode(bool enabled) async {
    await ensureLoaded();
    _busySurvivalMode = enabled;
    if (!enabled && missedDaysCount >= 5) {
      // Fresh peaceful restart without penalty when returning from busy week
      _lastCompletedDay =
          _dayKey(DateTime.now().subtract(const Duration(days: 1)));
    }
    notifyListeners();
    await _persist();
  }

  /// Manually toggles Auto-Downshift (lighten daily portion when verses feel dense).
  Future<void> setDownshiftActive(bool enabled) async {
    await ensureLoaded();
    _downshiftActive = enabled;
    if (!enabled) _consecutiveLowScores = 0;
    notifyListeners();
    await _persist();
  }

  /// Completes 3-minute Hands-Free Survival check-in so streak stays alive.
  Future<void> completeSurvivalCheckIn() async {
    await ensureLoaded();
    _syncChecklistDay();
    _talqinDone = true;
    _tikrarDone = true;
    _tasmiDone = true;
    _tasmiScore = 95;
    _lastCompletedDay = _todayKey;
    _totalCompletedDays++;
    _recordDailyActivity(95);
    notifyListeners();
    await _persist();
  }

  /// Auto-configures a 2-Rakaat Sunnah/Muroja'ah Prayer Flow using today's
  /// memorized block (Rakaat 1) + weak SRS review or repeat (Rakaat 2),
  /// marks Sholat Lock-In done, and launches Prayer Mode!
  Future<void> launchTodayMissionInPrayerMode() async {
    await ensureLoaded();
    final mission = todayMission;
    final srs = HafizSrsService.instance;
    await srs.ensureLoaded();

    final r1 = RakaatConfig(
      includeFatihah: true,
      hasSurah: true,
      surahNumber: mission.surah,
      startAyah: mission.startAyah,
      endAyah: mission.endAyah,
      showBasmalah: mission.startAyah == 1,
    ).normalized();

    // Rakaat 2: weakest due SRS unit (if different from R1), else repeat today's block for 3x lock-in
    RakaatConfig r2 = r1;
    final others = srs.units
        .where((u) =>
            u.surah != mission.surah || u.startAyah != mission.startAyah)
        .toList()
      ..sort((a, b) => a.effectiveStrength.compareTo(b.effectiveStrength));
    if (others.isNotEmpty) {
      final u = others.first;
      r2 = RakaatConfig(
        includeFatihah: true,
        hasSurah: true,
        surahNumber: u.surah,
        startAyah: u.startAyah,
        endAyah: u.endAyah,
        showBasmalah: u.startAyah == 1,
      ).normalized();
    }

    final currentCfg = AppState.instance.prayerFlowConfig.normalized();
    final hafizPrayerCfg = currentCfg.copyWith(
      enabled: true,
      rakaatCount: 2,
      rakaats: [r1, r2],
      prayerSlot: PrayerSlotKind.sunnah,
    );
    await AppState.instance.setPrayerFlowConfig(hafizPrayerCfg);
    await setStepDone(sholatApplied: true);
    await AppState.instance.setPrayerMode(true);
  }

  /// Auto-assigns the top 2 due/weakest FSRS units into Rakaat 1 & Rakaat 2
  /// for the chosen [slot] (Subuh, Maghrib, Isya, Sunnah/Tahajud), remembers
  /// them in [pendingSholatSrsUnitIds], and launches Prayer Mode.
  Future<int> launchSrsDueInPrayerMode({
    PrayerSlotKind slot = PrayerSlotKind.sunnah,
  }) async {
    await ensureLoaded();
    final srs = HafizSrsService.instance;
    await srs.ensureLoaded();
    if (srs.units.isEmpty) return 0;

    final sorted = List<HafizMemoryUnit>.from(srs.units)
      ..sort((a, b) {
        if (a.isDueToday != b.isDueToday) return a.isDueToday ? -1 : 1;
        return a.retrievability.compareTo(b.retrievability);
      });
    final u1 = sorted.first;
    final u2 = sorted.length > 1 ? sorted[1] : sorted.first;

    final r1 = RakaatConfig(
      includeFatihah: true,
      hasSurah: true,
      surahNumber: u1.surah,
      startAyah: u1.startAyah,
      endAyah: u1.endAyah,
      showBasmalah: u1.startAyah == 1,
    ).normalized();
    final r2 = RakaatConfig(
      includeFatihah: true,
      hasSurah: true,
      surahNumber: u2.surah,
      startAyah: u2.startAyah,
      endAyah: u2.endAyah,
      showBasmalah: u2.startAyah == 1,
    ).normalized();

    _pendingSholatSrsUnitIds
      ..clear()
      ..add(u1.id);
    if (u2.id != u1.id) _pendingSholatSrsUnitIds.add(u2.id);

    final int rakaatCount = switch (slot) {
      PrayerSlotKind.maghrib => 3,
      PrayerSlotKind.dzuhur || PrayerSlotKind.ashar || PrayerSlotKind.isya => 4,
      _ => 2,
    };
    final List<RakaatConfig> rakaats = [
      r1,
      r2,
      for (int i = 2; i < rakaatCount; i++)
        const RakaatConfig(includeFatihah: true, hasSurah: false),
    ];

    final currentCfg = AppState.instance.prayerFlowConfig.normalized();
    final nextCfg = currentCfg.copyWith(
      enabled: true,
      rakaatCount: rakaatCount,
      rakaats: rakaats,
      prayerSlot: slot,
    );
    await AppState.instance.setPrayerFlowConfig(nextCfg);
    await setStepDone(sholatApplied: true);
    await AppState.instance.setPrayerMode(true);
    notifyListeners();
    return _pendingSholatSrsUnitIds.length;
  }

  /// Marks all SRS units prayed in the latest Sholat Muroja'ah session as
  /// reviewed in [HafizSrsService] so Sholat directly strengthens FSRS stability!
  Future<int> completePendingSholatSrsReview({int scorePercent = 92}) async {
    await ensureLoaded();
    if (_pendingSholatSrsUnitIds.isEmpty) return 0;
    final ids = List<String>.from(_pendingSholatSrsUnitIds);
    _pendingSholatSrsUnitIds.clear();
    for (final id in ids) {
      await HafizSrsService.instance.recordReview(id, scorePercent);
    }
    notifyListeners();
    return ids.length;
  }

  /// Classical **Fami bi Syauqin** (فمي بشوق) 7-day Khatam Muroja'ah schedule
  /// practiced by the Sahabah (3, 5, 7, 9, 11, 13 surahs + Hizbul Mufashshal).
  static ({
    int day,
    String titleId,
    String titleEn,
    int startSurah,
    int endSurah,
    String arabicMnemonic,
  }) famiBiSyauqinDay(int day1to7) {
    final d = day1to7.clamp(1, 7);
    return switch (d) {
      1 => (
          day: 1,
          titleId: 'Hari 1 • 3 Surat (Al-Fatihah – An-Nisa)',
          titleEn: 'Day 1 • 3 Surahs (Al-Fatihah – An-Nisa)',
          startSurah: 1,
          endSurah: 4,
          arabicMnemonic: 'ف (الفاتحة)',
        ),
      2 => (
          day: 2,
          titleId: 'Hari 2 • 5 Surat (Al-Ma\'idah – At-Taubah)',
          titleEn: 'Day 2 • 5 Surahs (Al-Ma\'idah – At-Taubah)',
          startSurah: 5,
          endSurah: 9,
          arabicMnemonic: 'م (المائدة)',
        ),
      3 => (
          day: 3,
          titleId: 'Hari 3 • 7 Surat (Yunus – An-Nahl)',
          titleEn: 'Day 3 • 7 Surahs (Yunus – An-Nahl)',
          startSurah: 10,
          endSurah: 16,
          arabicMnemonic: 'ي (يونس)',
        ),
      4 => (
          day: 4,
          titleId: 'Hari 4 • 9 Surat (Al-Isra\' – Al-Furqan)',
          titleEn: 'Day 4 • 9 Surahs (Al-Isra\' – Al-Furqan)',
          startSurah: 17,
          endSurah: 25,
          arabicMnemonic: 'ب (بني إسرائيل)',
        ),
      5 => (
          day: 5,
          titleId: 'Hari 5 • 11 Surat (Asy-Syu\'ara\' – Yasin)',
          titleEn: 'Day 5 • 11 Surahs (Ash-Shu\'ara\' – Yasin)',
          startSurah: 26,
          endSurah: 36,
          arabicMnemonic: 'ش (الشعراء)',
        ),
      6 => (
          day: 6,
          titleId: 'Hari 6 • 13 Surat (As-Saffat – Al-Hujurat)',
          titleEn: 'Day 6 • 13 Surahs (As-Saffat – Al-Hujurat)',
          startSurah: 37,
          endSurah: 49,
          arabicMnemonic: 'و (والصافات)',
        ),
      _ => (
          day: 7,
          titleId: 'Hari 7 • Hizbul Mufashshal (Qaf – An-Nas)',
          titleEn: 'Day 7 • Hizb al-Mufassal (Qaf – An-Nas)',
          startSurah: 50,
          endSurah: 114,
          arabicMnemonic: 'ق (ق)',
        ),
    };
  }

  /// Generates **Turkish Utsmani / Çiğ** memorization segments: divides each of
  /// the 30 Juz into 20 page-equivalent slices and iterates slice #20 across
  /// Juz 1→30, then slice #19 across Juz 1→30, ..., down to slice #1.
  static List<(int surah, int start, int end)> buildTurkishUtsmaniSegments() {
    // Pre-slice each Juz into 20 ordered mini-buckets
    final perJuzBuckets = <List<List<(int, int, int)>>>[];
    for (int j = 1; j <= 30; j++) {
      final segs = segmentsForJuz(j);
      // Flatten into (surah, ayah) pairs for clean 20-page proportional splitting
      final totalAyahs = segs.fold<int>(
        0,
        (sum, s) => sum + (s.$3 - s.$2 + 1).clamp(1, 286),
      );
      final buckets = List.generate(20, (_) => <(int, int, int)>[]);
      int globalIdx = 0;
      for (final seg in segs) {
        int cur = seg.$2;
        while (cur <= seg.$3) {
          final bucketIdx =
              ((globalIdx * 20) ~/ (totalAyahs > 0 ? totalAyahs : 1))
                  .clamp(0, 19);
          // Find end of continuous run within this bucket
          int runEnd = cur;
          while (runEnd < seg.$3) {
            final nextB =
                (((globalIdx + (runEnd - cur) + 1) * 20) ~/
                        (totalAyahs > 0 ? totalAyahs : 1))
                    .clamp(0, 19);
            if (nextB != bucketIdx) break;
            runEnd++;
          }
          buckets[bucketIdx].add((seg.$1, cur, runEnd));
          globalIdx += (runEnd - cur + 1);
          cur = runEnd + 1;
        }
      }
      perJuzBuckets.add(buckets);
    }

    // Cycle back-to-front: Page 20 of Juz 1..30, then Page 19 of Juz 1..30, ...
    final ordered = <(int surah, int start, int end)>[];
    for (int pageSlot = 19; pageSlot >= 0; pageSlot--) {
      for (int j = 0; j < 30; j++) {
        ordered.addAll(perJuzBuckets[j][pageSlot]);
      }
    }
    return ordered;
  }

  /// Builds a clean WhatsApp/Telegram Weekly Report for Ustadz, Parents, or Majlis partner.
  String buildWeeklyReportText({required bool isId}) {
    final est = currentEstimate;
    final srs = HafizSrsService.instance;
    final mission = todayMission;
    final surahName = QuranMetadata.getSurahNameEnglish(mission.surah);
    final pct = (est.progressRatio * 100).toStringAsFixed(1);
    final statusStr = switch (rescueMode) {
      HafizRescueMode.onTrack => isId ? '🟢 On Track' : '🟢 On Track',
      HafizRescueMode.qadhaRingan =>
        isId ? '🔵 Qadha Ringan (Bolong 1 hr)' : '🔵 Gentle Catch-Up',
      HafizRescueMode.freezeSabaq =>
        isId ? '🟠 Rem Sabaq (Fokus Muroja\'ah)' : '🟠 Sabaq Freeze (Review)',
      HafizRescueMode.downshiftClinic =>
        isId ? '🟣 Auto-Downshift (Pemantapan)' : '🟣 Auto-Downshift',
      HafizRescueMode.survivalMode =>
        isId ? '💛 Mode Sibuk (Bertahan 3 mnt)' : '💛 Busy Survival Mode',
    };

    if (isId) {
      return '📖 *Rapor Program Hafiz Adaptif — Mi-Qro*\n'
          '• Profil: ${_persona.labelId} ($_ayahsPerDay ayat/hari)\n'
          '• Target: ${_goalTrack.labelId}\n'
          '• Progres: ${est.completedAyahs}/${est.totalAyahs} ayat ($pct%)\n'
          '• Syahadah Juz Lulus: $passedJuzCount / 30 Juz\n'
          '• Disiplin 7 Hr: $completedDaysLast7/7 hari • 28 Hr: $disciplinePercent28%\n'
          '• Estimasi Khatam: ${est.durationLabel(isId: true)} (${est.formattedDate(isId: true)})\n'
          '• Skor Mutqin SRS: ${srs.overallMutqinPercent}% • Streak: ${srs.streakDays} hari\n'
          '• Misi Hari Ini: $surahName ${mission.startAyah}–${mission.endAyah} (${mission.isFullyDone ? "Sah Lulus ✅" : "Sedang Berjalan"})\n'
          '• Status Kontrol: $statusStr\n'
          '— Dikirim dari Mi-Qro (https://mi-qro.vercel.app)';
    }
    return '📖 *Adaptive Hifz Progress Report — Mi-Qro*\n'
        '• Track: ${_persona.labelEn} ($_ayahsPerDay ayahs/day)\n'
        '• Goal: ${_goalTrack.labelEn}\n'
        '• Progress: ${est.completedAyahs}/${est.totalAyahs} ayahs ($pct%)\n'
        '• Certified Juz: $passedJuzCount / 30 Juz\n'
        '• 7-Day Discipline: $completedDaysLast7/7 days • 28d: $disciplinePercent28%\n'
        '• Est. Completion: ${est.durationLabel(isId: false)} (${est.formattedDate(isId: false)})\n'
        '• Mutqin Score: ${srs.overallMutqinPercent}% • Streak: ${srs.streakDays} days\n'
        '• Today\'s Mission: $surahName ${mission.startAyah}–${mission.endAyah}\n'
        '• Control Status: $statusStr';
  }

  // =========================================================================
  // 30-JUZ KHATAM MAP ENGINE & JUZ EXAM CERTIFICATION (TAHAP 2)
  // =========================================================================

  /// Returns exact `(surah, startAyah, endAyah)` segments composing Juz [juz] (1..30).
  static List<(int surah, int start, int end)> segmentsForJuz(int juz) {
    final clamped = juz.clamp(1, 30);
    final current = QuranJuzCatalog.fallbackAll[clamped - 1];
    final int startSurah = current.startSurah;
    final int startAyah = current.startAyah;

    late final int endSurah;
    late final int endAyah;
    if (clamped < 30) {
      final next = QuranJuzCatalog.fallbackAll[clamped];
      if (next.startAyah > 1) {
        endSurah = next.startSurah;
        endAyah = next.startAyah - 1;
      } else {
        endSurah = (next.startSurah - 1).clamp(1, 114);
        endAyah = QuranMetadata.getAyahCount(endSurah).clamp(1, 286);
      }
    } else {
      endSurah = 114;
      endAyah = QuranMetadata.getAyahCount(114).clamp(1, 286);
    }

    final result = <(int, int, int)>[];
    for (int s = startSurah; s <= endSurah; s++) {
      final maxA = QuranMetadata.getAyahCount(s).clamp(1, 286);
      final sStart = (s == startSurah) ? startAyah.clamp(1, maxA) : 1;
      final sEnd = (s == endSurah) ? endAyah.clamp(sStart, maxA) : maxA;
      result.add((s, sStart, sEnd));
    }
    return result;
  }

  /// Computes live 30-Juz memorization & Mutqin snapshots merging both SRS units
  /// and active Program track progress.
  List<HafizJuzProgressSnapshot> computeAllJuzProgress() {
    final srs = HafizSrsService.instance;
    // Map ayah key (surah * 1000 + ayah) -> best Mutqin strength (0..100)
    final Map<int, int> memorizedStrength = {};

    for (final u in srs.units) {
      final strength = u.effectiveStrength;
      for (int a = u.startAyah; a <= u.endAyah; a++) {
        final key = u.surah * 1000 + a;
        final prev = memorizedStrength[key];
        if (prev == null || strength > prev) {
          memorizedStrength[key] = strength;
        }
      }
    }

    // Also reflect completed curriculum ayahs in the active track
    if (_isEnrolled && _completedAyahsInTrack > 0) {
      int rem = _completedAyahsInTrack;
      for (final seg in _goalTrack.orderedSegments) {
        if (rem <= 0) break;
        final len = (seg.$3 - seg.$2 + 1).clamp(1, 286);
        final take = rem < len ? rem : len;
        for (int i = 0; i < take; i++) {
          final key = seg.$1 * 1000 + (seg.$2 + i);
          memorizedStrength.putIfAbsent(key, () => 85);
        }
        rem -= take;
      }
    }

    final List<HafizJuzProgressSnapshot> list = [];
    for (int j = 1; j <= 30; j++) {
      final info = QuranJuzCatalog.getJuz(j);
      final segs = segmentsForJuz(j);
      int total = 0;
      int mem = 0;
      int strengthSum = 0;
      for (final seg in segs) {
        for (int a = seg.$2; a <= seg.$3; a++) {
          total++;
          final st = memorizedStrength[seg.$1 * 1000 + a];
          if (st != null) {
            mem++;
            strengthSum += st;
          }
        }
      }
      final avgM = mem > 0 ? (strengthSum / mem).round().clamp(0, 100) : 0;
      list.add(
        HafizJuzProgressSnapshot(
          juz: j,
          info: info,
          totalAyahs: total,
          memorizedAyahs: mem,
          avgMutqin: avgM,
          segments: segs,
          examRecord: _juzExamRecords[j],
        ),
      );
    }
    return list;
  }

  /// Total unique memorized ayahs across all 30 Juz (out of 6,236).
  int get totalMemorizedAyahs30Juz {
    final snaps = computeAllJuzProgress();
    return snaps.fold<int>(0, (sum, s) => sum + s.memorizedAyahs);
  }

  /// Records a Juz-level Tasmi' exam result and updates certification badge.
  Future<void> recordJuzExamResult({
    required int juz,
    required int scorePercent,
  }) async {
    await ensureLoaded();
    final j = juz.clamp(1, 30);
    final score = scorePercent.clamp(0, 100);
    final prev = _juzExamRecords[j];
    _juzExamRecords[j] = HafizJuzExamRecord(
      juz: j,
      bestScore: prev == null ? score : (score > prev.bestScore ? score : prev.bestScore),
      attempts: (prev?.attempts ?? 0) + 1,
      lastExamAtMs: DateTime.now().millisecondsSinceEpoch,
    );
    _totalExamsTaken++;
    _lastExamScore = score;
    notifyListeners();
    await _persist();
  }

  /// Records a non-Juz Tasmi' exam attempt in statistics.
  Future<void> recordGeneralExamResult({required int scorePercent}) async {
    await ensureLoaded();
    _totalExamsTaken++;
    _lastExamScore = scorePercent.clamp(0, 100);
    notifyListeners();
    await _persist();
  }

  /// Imports an already-memorized Juz (e.g. Juz 30 or Juz 1) into 3-Track SRS
  /// cleanly chunked so existing hafiz can immediately track & review it.
  Future<int> importMemorizedJuz(int juz, {int initialStrength = 82}) async {
    await ensureLoaded();
    final srs = HafizSrsService.instance;
    await srs.ensureLoaded();
    final segs = segmentsForJuz(juz);
    int added = 0;
    for (final seg in segs) {
      final surah = seg.$1;
      int cursor = seg.$2;
      final end = seg.$3;
      // Chunk long surahs into ~20-ayah review blocks; keep short surahs whole
      while (cursor <= end) {
        final chunkEnd = (end - cursor + 1 <= 24)
            ? end
            : (cursor + 19).clamp(cursor, end);
        final before = srs.units.length;
        await srs.addUnit(
          surah: surah,
          startAyah: cursor,
          endAyah: chunkEnd,
          initialStrength: initialStrength,
        );
        if (srs.units.length > before) added++;
        cursor = chunkEnd + 1;
      }
    }
    notifyListeners();
    return added;
  }

  /// Builds a shareable Syahadah / Juz Exam Certificate text for WhatsApp Ustadz/Parents.
  String buildJuzExamCertificateText({
    required int juz,
    required int scorePercent,
    required bool isId,
  }) {
    final info = QuranJuzCatalog.getJuz(juz);
    final grade = scorePercent >= 92
        ? 'Mumtaz (Mutqin)'
        : (scorePercent >= 85
            ? 'Jayyid Jiddan'
            : (isId ? 'Perlu Muroja\'ah' : 'Needs Review'));
    if (isId) {
      return '🏅 *Syahadah Ujian Juz $juz (${info.nameLatin}) — Mi-Qro*\n'
          '• Nilai Ujian Tasmi\': *$scorePercent%* ($grade)\n'
          '• Status: ${scorePercent >= 85 ? "✅ LULUS UJIAN JUZ" : "🔁 Latihan Muroja\'ah"}\n'
          '• Total Juz Lulus: $passedJuzCount / 30 Juz\n'
          '• Total Hafalan Terdata: $totalMemorizedAyahs30Juz / 6.236 ayat\n'
          '— Diverifikasi melalui Program Hafiz Mi-Qro (https://mi-qro.vercel.app)';
    }
    return '🏅 *Juz $juz (${info.nameLatin}) Tasmi\' Exam Report — Mi-Qro*\n'
        '• Score: *$scorePercent%* ($grade)\n'
        '• Status: ${scorePercent >= 85 ? "✅ PASSED" : "🔁 Review Needed"}\n'
        '• Certified Juz: $passedJuzCount / 30 Juz\n'
        '— Verified via Mi-Qro Hafiz Studio (https://mi-qro.vercel.app)';
  }
}
