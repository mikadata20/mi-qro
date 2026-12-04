import 'dart:async';
import 'dart:convert';
import 'package:archive/archive.dart';
import 'package:flutter/material.dart';
import 'highlighting_controller.dart' show QuranMetadata;
import 'package:shared_preferences/shared_preferences.dart';

/// Categories for manual Mushaf / Verse bookmarks.
enum BookmarkCategory {
  khatam,
  hifz,
  favorite,
  majlis,
}

extension BookmarkCategoryMeta on BookmarkCategory {
  Color get color => switch (this) {
        BookmarkCategory.khatam => const Color(0xFFF59E0B), // Gold
        BookmarkCategory.hifz => const Color(0xFF10B981), // Emerald
        BookmarkCategory.favorite => const Color(0xFF38BDF8), // Sky
        BookmarkCategory.majlis => const Color(0xFF818CF8), // Indigo
      };

  IconData get icon => switch (this) {
        BookmarkCategory.khatam => Icons.bookmark_rounded,
        BookmarkCategory.hifz => Icons.psychology_rounded,
        BookmarkCategory.favorite => Icons.star_rounded,
        BookmarkCategory.majlis => Icons.groups_rounded,
      };

  String label({required bool isIndonesian, required bool isArabic}) {
    if (isArabic) {
      return switch (this) {
        BookmarkCategory.khatam => 'حد القراءة',
        BookmarkCategory.hifz => 'الحفظ والمراجعة',
        BookmarkCategory.favorite => 'المفضلة',
        BookmarkCategory.majlis => 'المجلس',
      };
    }
    if (isIndonesian) {
      return switch (this) {
        BookmarkCategory.khatam => 'Batas Baca / Khatam',
        BookmarkCategory.hifz => 'Hafalan / Muroja\'ah',
        BookmarkCategory.favorite => 'Favorit / Tadabbur',
        BookmarkCategory.majlis => 'Penanda Majlis',
      };
    }
    return switch (this) {
      BookmarkCategory.khatam => 'Reading Pin / Khatam',
      BookmarkCategory.hifz => 'Hifz / Review',
      BookmarkCategory.favorite => 'Favorite / Reflection',
      BookmarkCategory.majlis => 'Majlis Marker',
    };
  }
}

/// Canonical Juz metadata entry for 30-Juz navigation & Khatam tracking.
class QuranJuzInfo {
  final int juz;
  final int startSurah;
  final int startAyah;
  final int startPage;
  final int endPage;
  final String nameArabic;
  final String nameLatin;

  const QuranJuzInfo({
    required this.juz,
    required this.startSurah,
    required this.startAyah,
    required this.startPage,
    required this.endPage,
    required this.nameArabic,
    required this.nameLatin,
  });

  int get pageCount => (endPage - startPage + 1).clamp(1, 604);
}

/// Standard 604-page Madani Mushaf 30-Juz lookup catalog.
/// Can be refined at runtime with [QvpAtlas] division lookups when loaded.
class QuranJuzCatalog {
  QuranJuzCatalog._();

  static const List<QuranJuzInfo> fallbackAll = [
    QuranJuzInfo(juz: 1, startSurah: 1, startAyah: 1, startPage: 1, endPage: 21, nameArabic: 'آلم', nameLatin: 'Alif Lam Mim'),
    QuranJuzInfo(juz: 2, startSurah: 2, startAyah: 142, startPage: 22, endPage: 41, nameArabic: 'سَيَقُولُ', nameLatin: 'Sayaqul'),
    QuranJuzInfo(juz: 3, startSurah: 2, startAyah: 253, startPage: 42, endPage: 61, nameArabic: 'تِلْكَ الرُّسُلُ', nameLatin: 'Tilkar Rusul'),
    QuranJuzInfo(juz: 4, startSurah: 3, startAyah: 93, startPage: 62, endPage: 81, nameArabic: 'لَنْ تَنَالُوا', nameLatin: 'Lan Tanalu'),
    QuranJuzInfo(juz: 5, startSurah: 4, startAyah: 24, startPage: 82, endPage: 101, nameArabic: 'وَالْمُحْصَنَاتُ', nameLatin: 'Wal Muhsanat'),
    QuranJuzInfo(juz: 6, startSurah: 4, startAyah: 148, startPage: 102, endPage: 120, nameArabic: 'لَا يُحِبُّ اللَّهُ', nameLatin: 'La Yuhibbullah'),
    QuranJuzInfo(juz: 7, startSurah: 5, startAyah: 82, startPage: 121, endPage: 141, nameArabic: 'وَإِذَا سَمِعُوا', nameLatin: 'Wa Idza Samiu'),
    QuranJuzInfo(juz: 8, startSurah: 6, startAyah: 111, startPage: 142, endPage: 161, nameArabic: 'وَلَوْ أَنَّنَا', nameLatin: 'Wa Lau Annana'),
    QuranJuzInfo(juz: 9, startSurah: 7, startAyah: 88, startPage: 162, endPage: 181, nameArabic: 'قَالَ الْمَلَأُ', nameLatin: 'Qalal Mala-u'),
    QuranJuzInfo(juz: 10, startSurah: 8, startAyah: 41, startPage: 182, endPage: 201, nameArabic: 'وَاعْلَمُوا', nameLatin: 'Wa\'lamu'),
    QuranJuzInfo(juz: 11, startSurah: 9, startAyah: 93, startPage: 202, endPage: 221, nameArabic: 'يَعْتَذِرُونَ', nameLatin: 'Ya\'tadzirun'),
    QuranJuzInfo(juz: 12, startSurah: 11, startAyah: 6, startPage: 222, endPage: 241, nameArabic: 'وَمَا مِنْ دَابَّةٍ', nameLatin: 'Wa Ma Min Dabbah'),
    QuranJuzInfo(juz: 13, startSurah: 12, startAyah: 53, startPage: 242, endPage: 261, nameArabic: 'وَمَا أُبَرِّئُ', nameLatin: 'Wa Ma Ubarri-u'),
    QuranJuzInfo(juz: 14, startSurah: 15, startAyah: 1, startPage: 262, endPage: 281, nameArabic: 'رُبَمَا', nameLatin: 'Rubama'),
    QuranJuzInfo(juz: 15, startSurah: 17, startAyah: 1, startPage: 282, endPage: 301, nameArabic: 'سُبْحَانَ الَّذِي', nameLatin: 'Subhanalladzi'),
    QuranJuzInfo(juz: 16, startSurah: 18, startAyah: 75, startPage: 302, endPage: 321, nameArabic: 'قَالَ أَلَمْ', nameLatin: 'Qala Alam'),
    QuranJuzInfo(juz: 17, startSurah: 21, startAyah: 1, startPage: 322, endPage: 341, nameArabic: 'اقْتَرَبَ', nameLatin: 'Iqtaraba'),
    QuranJuzInfo(juz: 18, startSurah: 23, startAyah: 1, startPage: 342, endPage: 361, nameArabic: 'قَدْ أَفْلَحَ', nameLatin: 'Qad Aflaha'),
    QuranJuzInfo(juz: 19, startSurah: 25, startAyah: 21, startPage: 362, endPage: 381, nameArabic: 'وَقَالَ الَّذِينَ', nameLatin: 'Wa Qalalladzina'),
    QuranJuzInfo(juz: 20, startSurah: 27, startAyah: 56, startPage: 382, endPage: 401, nameArabic: 'أَمَّنْ خَلَقَ', nameLatin: 'Amman Khalaqa'),
    QuranJuzInfo(juz: 21, startSurah: 29, startAyah: 46, startPage: 402, endPage: 421, nameArabic: 'اتْلُ مَا أُوحِيَ', nameLatin: 'Utlu Ma Uhiya'),
    QuranJuzInfo(juz: 22, startSurah: 33, startAyah: 31, startPage: 422, endPage: 441, nameArabic: 'وَمَنْ يَقْنُتْ', nameLatin: 'Wa Man Yaqnut'),
    QuranJuzInfo(juz: 23, startSurah: 36, startAyah: 28, startPage: 442, endPage: 461, nameArabic: 'وَمَا أَنْزَلْنَا', nameLatin: 'Wa Mali'),
    QuranJuzInfo(juz: 24, startSurah: 39, startAyah: 32, startPage: 462, endPage: 481, nameArabic: 'فَمَنْ أَظْلَمُ', nameLatin: 'Faman Azhlamu'),
    QuranJuzInfo(juz: 25, startSurah: 41, startAyah: 47, startPage: 482, endPage: 501, nameArabic: 'إِلَيْهِ يُرَدُّ', nameLatin: 'Ilaihi Yuraddu'),
    QuranJuzInfo(juz: 26, startSurah: 46, startAyah: 1, startPage: 502, endPage: 521, nameArabic: 'حم', nameLatin: 'Ha Mim'),
    QuranJuzInfo(juz: 27, startSurah: 51, startAyah: 31, startPage: 522, endPage: 541, nameArabic: 'قَالَ فَمَا خَطْبُكُمْ', nameLatin: 'Qala Fama Khatbukum'),
    QuranJuzInfo(juz: 28, startSurah: 58, startAyah: 1, startPage: 542, endPage: 561, nameArabic: 'قَدْ سَمِعَ اللَّهُ', nameLatin: 'Qad Sami\'allah'),
    QuranJuzInfo(juz: 29, startSurah: 67, startAyah: 1, startPage: 562, endPage: 581, nameArabic: 'تَبَارَكَ الَّذِي', nameLatin: 'Tabarakalladzi'),
    QuranJuzInfo(juz: 30, startSurah: 78, startAyah: 1, startPage: 582, endPage: 604, nameArabic: 'عَمَّ يَتَسَاءَلُونَ', nameLatin: '\'Amma (Juz Amma)'),
  ];

  /// Optional runtime resolver wired by [MushafProvider] once `QvpAtlas` loads.
  static QuranJuzInfo Function(int juz)? runtimeJuzResolver;
  static int Function(int page)? runtimePageToJuzResolver;

  static QuranJuzInfo getJuz(int juz) {
    final int clamped = juz.clamp(1, 30);
    final resolved = runtimeJuzResolver?.call(clamped);
    if (resolved != null) return resolved;
    return fallbackAll[clamped - 1];
  }

  static List<QuranJuzInfo> getAllJuz() =>
      List<QuranJuzInfo>.generate(30, (i) => getJuz(i + 1));

  static int juzForPage(int page) {
    final int p = QuranMetadata.clampPage(page);
    final resolved = runtimePageToJuzResolver?.call(p);
    if (resolved != null && resolved >= 1 && resolved <= 30) {
      return resolved;
    }
    for (final j in fallbackAll) {
      if (p >= j.startPage && p <= j.endPage) return j.juz;
    }
    return 1;
  }
}

/// Saved manual bookmark / reading pin with optional personal note.
class QuranBookmark {
  final String id;
  final int surah;
  final int ayah;
  final int page;
  final BookmarkCategory category;
  final String label;
  final String note;
  final bool isPrimaryPin;
  final int updatedAtMs;

  const QuranBookmark({
    required this.id,
    required this.surah,
    required this.ayah,
    required this.page,
    required this.category,
    this.label = '',
    this.note = '',
    this.isPrimaryPin = false,
    required this.updatedAtMs,
  });

  QuranBookmark copyWith({
    String? id,
    int? surah,
    int? ayah,
    int? page,
    BookmarkCategory? category,
    String? label,
    String? note,
    bool? isPrimaryPin,
    int? updatedAtMs,
  }) {
    return QuranBookmark(
      id: id ?? this.id,
      surah: surah ?? this.surah,
      ayah: ayah ?? this.ayah,
      page: page ?? this.page,
      category: category ?? this.category,
      label: label ?? this.label,
      note: note ?? this.note,
      isPrimaryPin: isPrimaryPin ?? this.isPrimaryPin,
      updatedAtMs: updatedAtMs ?? this.updatedAtMs,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        's': surah,
        'a': ayah,
        'p': page,
        'c': category.name,
        if (label.isNotEmpty) 'l': label,
        if (note.isNotEmpty) 'n': note,
        if (isPrimaryPin) 'pin': true,
        't': updatedAtMs,
      };

  factory QuranBookmark.fromJson(Map<String, dynamic> json) {
    final catName = (json['c'] ?? 'khatam').toString();
    final cat = BookmarkCategory.values.firstWhere(
      (e) => e.name == catName,
      orElse: () => BookmarkCategory.khatam,
    );
    final int s = QuranMetadata.clampSurah((json['s'] as num?)?.toInt() ?? 1);
    final int maxA = QuranMetadata.getAyahCount(s);
    final int a = ((json['a'] as num?)?.toInt() ?? 1).clamp(1, maxA);
    final int p = QuranMetadata.clampPage((json['p'] as num?)?.toInt() ?? 1);
    return QuranBookmark(
      id: (json['id'] ?? '${s}_${a}_${cat.name}').toString(),
      surah: s,
      ayah: a,
      page: p,
      category: cat,
      label: (json['l'] ?? '').toString(),
      note: (json['n'] ?? '').toString(),
      isPrimaryPin: json['pin'] == true,
      updatedAtMs:
          (json['t'] as num?)?.toInt() ?? DateTime.now().millisecondsSinceEpoch,
    );
  }
}

/// Persistent evaluation record of mispronounced words / Tajweed slips / Simakan marks.
class RecitationMistakeRecord {
  final String id;
  final int surah;
  final int ayah;
  final int wordIndex;
  final String wordText;
  final String source; // 'solo' | 'majlis'
  final String ruleHint;
  final int count;
  final int lastSeenMs;
  final bool resolved;

  const RecitationMistakeRecord({
    required this.id,
    required this.surah,
    required this.ayah,
    required this.wordIndex,
    required this.wordText,
    this.source = 'solo',
    this.ruleHint = '',
    this.count = 1,
    required this.lastSeenMs,
    this.resolved = false,
  });

  RecitationMistakeRecord copyWith({
    String? wordText,
    String? source,
    String? ruleHint,
    int? count,
    int? lastSeenMs,
    bool? resolved,
  }) {
    return RecitationMistakeRecord(
      id: id,
      surah: surah,
      ayah: ayah,
      wordIndex: wordIndex,
      wordText: wordText ?? this.wordText,
      source: source ?? this.source,
      ruleHint: ruleHint ?? this.ruleHint,
      count: count ?? this.count,
      lastSeenMs: lastSeenMs ?? this.lastSeenMs,
      resolved: resolved ?? this.resolved,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        's': surah,
        'a': ayah,
        'w': wordIndex,
        'wt': wordText,
        'src': source,
        if (ruleHint.isNotEmpty) 'h': ruleHint,
        'cnt': count,
        't': lastSeenMs,
        if (resolved) 'ok': true,
      };

  factory RecitationMistakeRecord.fromJson(Map<String, dynamic> json) {
    final int s = QuranMetadata.clampSurah((json['s'] as num?)?.toInt() ?? 1);
    final int maxA = QuranMetadata.getAyahCount(s);
    final int a = ((json['a'] as num?)?.toInt() ?? 1).clamp(1, maxA);
    final int w = ((json['w'] as num?)?.toInt() ?? 0).clamp(0, 500);
    return RecitationMistakeRecord(
      id: (json['id'] ?? '${s}_${a}_$w').toString(),
      surah: s,
      ayah: a,
      wordIndex: w,
      wordText: (json['wt'] ?? '').toString(),
      source: (json['src'] ?? 'solo').toString(),
      ruleHint: (json['h'] ?? '').toString(),
      count: ((json['cnt'] as num?)?.toInt() ?? 1).clamp(1, 9999),
      lastSeenMs:
          (json['t'] as num?)?.toInt() ?? DateTime.now().millisecondsSinceEpoch,
      resolved: json['ok'] == true,
    );
  }
}

/// Summary & live metrics of the active or most recent Majlis session.
class MajlisSessionReport {
  final String roomCode;
  final String hostName;
  final int startedAtMs;
  final int? endedAtMs;
  final int peakParticipants;
  final int lastSurah;
  final int lastAyah;
  final int lastPage;
  final int ayahsCompleted;
  final List<String> corrections; // formatted summaries e.g. 'Al-Baqarah 2:5 — كلمة'

  const MajlisSessionReport({
    required this.roomCode,
    this.hostName = '',
    required this.startedAtMs,
    this.endedAtMs,
    this.peakParticipants = 1,
    this.lastSurah = 1,
    this.lastAyah = 1,
    this.lastPage = 1,
    this.ayahsCompleted = 0,
    this.corrections = const [],
  });

  MajlisSessionReport copyWith({
    String? hostName,
    int? endedAtMs,
    int? peakParticipants,
    int? lastSurah,
    int? lastAyah,
    int? lastPage,
    int? ayahsCompleted,
    List<String>? corrections,
  }) {
    return MajlisSessionReport(
      roomCode: roomCode,
      hostName: hostName ?? this.hostName,
      startedAtMs: startedAtMs,
      endedAtMs: endedAtMs ?? this.endedAtMs,
      peakParticipants: peakParticipants ?? this.peakParticipants,
      lastSurah: lastSurah ?? this.lastSurah,
      lastAyah: lastAyah ?? this.lastAyah,
      lastPage: lastPage ?? this.lastPage,
      ayahsCompleted: ayahsCompleted ?? this.ayahsCompleted,
      corrections: corrections ?? this.corrections,
    );
  }

  Duration get duration {
    final end = endedAtMs ?? DateTime.now().millisecondsSinceEpoch;
    return Duration(milliseconds: (end - startedAtMs).clamp(0, 86400000));
  }

  String formatShareReport({required bool isIndonesian}) {
    final mins = duration.inMinutes;
    final secs = duration.inSeconds % 60;
    final durStr = mins > 0 ? '${mins}m ${secs}d' : '${secs}d';
    final surahName = QuranMetadata.getSurahNameEnglish(lastSurah);
    final b = StringBuffer();
    if (isIndonesian) {
      b.writeln('Laporan Sesi Majlis ngabar');
      b.writeln('Kode Ruang: $roomCode');
      b.writeln('Peserta Puncak: $peakParticipants orang');
      b.writeln('Durasi: $durStr');
      b.writeln('Posisi Terakhir: QS. $surahName : $lastAyah (Hal. $lastPage)');
      b.writeln('Ayat Selesai Disimak: $ayahsCompleted ayat');
      if (corrections.isNotEmpty) {
        b.writeln('Catatan Koreksi (${corrections.length}):');
        for (final item in corrections.take(10)) {
          b.writeln('• $item');
        }
      } else {
        b.writeln('Catatan Koreksi: Tidak ada koreksi manual');
      }
    } else {
      b.writeln('ngabar Majlis Session Report');
      b.writeln('Room Code: $roomCode');
      b.writeln('Peak Participants: $peakParticipants');
      b.writeln('Duration: $durStr');
      b.writeln('Last Position: Surah $surahName : $lastAyah (Page $lastPage)');
      b.writeln('Ayahs Completed: $ayahsCompleted');
      if (corrections.isNotEmpty) {
        b.writeln('Corrections (${corrections.length}):');
        for (final item in corrections.take(10)) {
          b.writeln('• $item');
        }
      }
    }
    return b.toString().trim();
  }

  Map<String, dynamic> toJson() => {
        'r': roomCode,
        'h': hostName,
        'st': startedAtMs,
        if (endedAtMs != null) 'en': endedAtMs,
        'pk': peakParticipants,
        's': lastSurah,
        'a': lastAyah,
        'p': lastPage,
        'ac': ayahsCompleted,
        if (corrections.isNotEmpty) 'co': corrections,
      };

  factory MajlisSessionReport.fromJson(Map<String, dynamic> json) {
    return MajlisSessionReport(
      roomCode: (json['r'] ?? '').toString(),
      hostName: (json['h'] ?? '').toString(),
      startedAtMs: (json['st'] as num?)?.toInt() ?? 0,
      endedAtMs: (json['en'] as num?)?.toInt(),
      peakParticipants: (json['pk'] as num?)?.toInt() ?? 1,
      lastSurah: QuranMetadata.clampSurah((json['s'] as num?)?.toInt() ?? 1),
      lastAyah: ((json['a'] as num?)?.toInt() ?? 1).clamp(1, 286),
      lastPage: QuranMetadata.clampPage((json['p'] as num?)?.toInt() ?? 1),
      ayahsCompleted: (json['ac'] as num?)?.toInt() ?? 0,
      corrections: (json['co'] as List?)?.map((e) => '$e').toList() ?? const [],
    );
  }
}

/// Unified persistent service for Mushaf Bookmarks (Primary Pin + Categories + Notes),
/// 30-Juz Khatam Tracking & Streaks, Evaluation Mistake History, Majlis Reports,
/// and Cross-Device Sync payloads.
class QuranStudyService extends ChangeNotifier {
  QuranStudyService._();
  static final QuranStudyService instance = QuranStudyService._();

  static const String _prefBookmarksKey = 'quran_study_bookmarks_v1';
  static const String _prefReadPagesKey = 'quran_study_read_pages_v1';
  static const String _prefDailyTargetKey = 'quran_study_daily_target_v1';
  static const String _prefDailyLogKey = 'quran_study_daily_log_v1';
  static const String _prefTodayPagesKey = 'quran_study_today_pages_v1';
  static const String _prefTodayDateKey = 'quran_study_today_date_v1';
  static const String _prefKhatamCountKey = 'quran_study_khatam_count_v1';
  static const String _prefMistakesKey = 'quran_study_mistakes_v1';
  static const String _prefLastMajlisReportKey = 'quran_study_majlis_report_v1';

  static const int maxTotalPages = 604;
  static const int maxBookmarks = 120;
  static const int maxMistakeRecords = 200;

  bool _loaded = false;
  SharedPreferences? _prefs;

  final List<QuranBookmark> _bookmarks = [];
  final Set<int> _readPages = <int>{};
  int _dailyTargetPages = 20; // 20 pages ~ 1 Juz/day default
  int _khatamCount = 0;
  final Map<String, int> _dailyPageCounts = <String, int>{};
  String _todayDateKey = '';
  final Set<int> _todayUniquePages = <int>{};
  final List<RecitationMistakeRecord> _mistakes = [];
  MajlisSessionReport? _activeMajlisReport;
  MajlisSessionReport? _lastMajlisReport;

  final ValueNotifier<int> bookmarksRevision = ValueNotifier<int>(0);
  final ValueNotifier<int> khatamRevision = ValueNotifier<int>(0);
  final ValueNotifier<int> mistakesRevision = ValueNotifier<int>(0);

  Future<SharedPreferences> _getPrefs() async =>
      _prefs ??= await SharedPreferences.getInstance();

  /// Loads persisted bookmarks, Khatam pages, streaks, and evaluation history.
  Future<void> load({bool force = false}) async {
    if (_loaded && !force) return;
    final prefs = await _getPrefs();

    _bookmarks.clear();
    final bmRaw = prefs.getString(_prefBookmarksKey);
    if (bmRaw != null && bmRaw.isNotEmpty) {
      try {
        final decoded = jsonDecode(bmRaw);
        if (decoded is List) {
          for (final item in decoded) {
            if (item is Map<String, dynamic>) {
              _bookmarks.add(QuranBookmark.fromJson(item));
            } else if (item is Map) {
              _bookmarks.add(
                QuranBookmark.fromJson(Map<String, dynamic>.from(item)),
              );
            }
          }
        }
      } catch (_) {}
    }

    _readPages.clear();
    final pagesList = prefs.getStringList(_prefReadPagesKey);
    if (pagesList != null) {
      for (final raw in pagesList) {
        final p = int.tryParse(raw);
        if (p != null && p >= 1 && p <= maxTotalPages) {
          _readPages.add(p);
        }
      }
    }

    _dailyTargetPages =
        (prefs.getInt(_prefDailyTargetKey) ?? 20).clamp(1, 100);
    _khatamCount = (prefs.getInt(_prefKhatamCountKey) ?? 0).clamp(0, 9999);

    _dailyPageCounts.clear();
    final logRaw = prefs.getString(_prefDailyLogKey);
    if (logRaw != null && logRaw.isNotEmpty) {
      try {
        final decoded = jsonDecode(logRaw);
        if (decoded is Map) {
          decoded.forEach((k, v) {
            final cnt = (v as num?)?.toInt();
            if (cnt != null && cnt >= 0) {
              _dailyPageCounts[k.toString()] = cnt;
            }
          });
        }
      } catch (_) {}
    }

    _todayDateKey = prefs.getString(_prefTodayDateKey) ?? '';
    _todayUniquePages.clear();
    final todayList = prefs.getStringList(_prefTodayPagesKey);
    if (todayList != null) {
      for (final s in todayList) {
        final p = int.tryParse(s);
        if (p != null && p >= 1 && p <= maxTotalPages) {
          _todayUniquePages.add(p);
        }
      }
    }
    _rolloverTodayIfNeeded(DateTime.now());

    _mistakes.clear();
    final mkRaw = prefs.getString(_prefMistakesKey);
    if (mkRaw != null && mkRaw.isNotEmpty) {
      try {
        final decoded = jsonDecode(mkRaw);
        if (decoded is List) {
          for (final item in decoded) {
            if (item is Map<String, dynamic>) {
              _mistakes.add(RecitationMistakeRecord.fromJson(item));
            } else if (item is Map) {
              _mistakes.add(
                RecitationMistakeRecord.fromJson(
                    Map<String, dynamic>.from(item)),
              );
            }
          }
        }
      } catch (_) {}
    }

    final mrRaw = prefs.getString(_prefLastMajlisReportKey);
    if (mrRaw != null && mrRaw.isNotEmpty) {
      try {
        final decoded = jsonDecode(mrRaw);
        if (decoded is Map) {
          _lastMajlisReport =
              MajlisSessionReport.fromJson(Map<String, dynamic>.from(decoded));
        }
      } catch (_) {}
    }

    _sortBookmarksInPlace();
    _loaded = true;
    bookmarksRevision.value++;
    khatamRevision.value++;
    mistakesRevision.value++;
    notifyListeners();
  }

  /// Resets in-memory state cleanly for isolated unit tests.
  @visibleForTesting
  void resetForTest() {
    _loaded = false;
    _prefs = null;
    _bookmarks.clear();
    _readPages.clear();
    _dailyTargetPages = 20;
    _khatamCount = 0;
    _dailyPageCounts.clear();
    _todayDateKey = '';
    _todayUniquePages.clear();
    _mistakes.clear();
    _activeMajlisReport = null;
    _lastMajlisReport = null;
    bookmarksRevision.value++;
    khatamRevision.value++;
    mistakesRevision.value++;
    notifyListeners();
  }

  // ── Bookmarks / Pita Batas Baca ────────────────────────────────────────────

  List<QuranBookmark> get bookmarks => List.unmodifiable(_bookmarks);

  QuranBookmark? get primaryPin {
    for (final b in _bookmarks) {
      if (b.isPrimaryPin) return b;
    }
    return null;
  }

  List<QuranBookmark> bookmarksOnPage(int page) =>
      _bookmarks.where((b) => b.page == page).toList(growable: false);

  QuranBookmark? bookmarkForAyah(int surah, int ayah) {
    for (final b in _bookmarks) {
      if (b.surah == surah && b.ayah == ayah) return b;
    }
    return null;
  }

  bool isAyahPinned(int surah, int ayah) {
    final pin = primaryPin;
    return pin != null && pin.surah == surah && pin.ayah == ayah;
  }

  bool isPagePinned(int page) {
    final pin = primaryPin;
    return pin != null && pin.page == page;
  }

  void _sortBookmarksInPlace() {
    _bookmarks.sort((a, b) {
      if (a.isPrimaryPin != b.isPrimaryPin) {
        return a.isPrimaryPin ? -1 : 1;
      }
      return b.updatedAtMs.compareTo(a.updatedAtMs);
    });
  }

  Future<void> _persistBookmarks() async {
    final prefs = await _getPrefs();
    await prefs.setString(
      _prefBookmarksKey,
      jsonEncode(_bookmarks.map((e) => e.toJson()).toList()),
    );
  }

  /// Explicitly sets or toggles the single gold Primary Reading Ribbon ("Batas Baca Utama").
  /// Unlike auto-last-position, flipping pages casually will NEVER overwrite this!
  Future<void> setPrimaryPin({
    required int surah,
    required int ayah,
    required int page,
    String? note,
  }) async {
    await load();
    final int s = QuranMetadata.clampSurah(surah);
    final int a = ayah.clamp(1, QuranMetadata.getAyahCount(s));
    final int p = QuranMetadata.clampPage(page);
    final int now = DateTime.now().millisecondsSinceEpoch;

    String? preservedNote = note;
    for (int i = 0; i < _bookmarks.length; i++) {
      final b = _bookmarks[i];
      if (b.surah == s && b.ayah == a) {
        preservedNote ??= b.note;
      }
      if (b.isPrimaryPin) {
        if (b.note.isNotEmpty && !(b.surah == s && b.ayah == a)) {
          _bookmarks[i] = b.copyWith(isPrimaryPin: false);
        } else if (b.surah != s || b.ayah != a) {
          _bookmarks.removeAt(i);
          i--;
        }
      }
    }

    final int existingIdx =
        _bookmarks.indexWhere((b) => b.surah == s && b.ayah == a);
    if (existingIdx >= 0) {
      _bookmarks[existingIdx] = _bookmarks[existingIdx].copyWith(
        page: p,
        isPrimaryPin: true,
        category: BookmarkCategory.khatam,
        note: preservedNote,
        updatedAtMs: now,
      );
    } else {
      _bookmarks.add(
        QuranBookmark(
          id: 'pin_${s}_$a',
          surah: s,
          ayah: a,
          page: p,
          category: BookmarkCategory.khatam,
          label: 'Batas Baca',
          note: preservedNote ?? '',
          isPrimaryPin: true,
          updatedAtMs: now,
        ),
      );
    }

    if (_bookmarks.length > maxBookmarks) {
      _bookmarks.removeLast();
    }
    _sortBookmarksInPlace();
    bookmarksRevision.value++;
    notifyListeners();
    await _persistBookmarks();
  }

  /// Removes the Primary Reading Ribbon only if currently placed at `(surah, ayah)` or anywhere.
  Future<void> clearPrimaryPin() async {
    await load();
    bool changed = false;
    for (int i = 0; i < _bookmarks.length; i++) {
      if (_bookmarks[i].isPrimaryPin) {
        if (_bookmarks[i].note.isNotEmpty) {
          _bookmarks[i] = _bookmarks[i].copyWith(isPrimaryPin: false);
        } else {
          _bookmarks.removeAt(i);
          i--;
        }
        changed = true;
      }
    }
    if (!changed) return;
    _sortBookmarksInPlace();
    bookmarksRevision.value++;
    notifyListeners();
    await _persistBookmarks();
  }

  /// Adds or updates a categorized bookmark and/or personal note on an ayah.
  Future<void> upsertBookmark({
    required int surah,
    required int ayah,
    required int page,
    BookmarkCategory category = BookmarkCategory.favorite,
    String label = '',
    String note = '',
    bool makePrimaryPin = false,
  }) async {
    await load();
    final int s = QuranMetadata.clampSurah(surah);
    final int a = ayah.clamp(1, QuranMetadata.getAyahCount(s));
    final int p = QuranMetadata.clampPage(page);
    final int now = DateTime.now().millisecondsSinceEpoch;

    if (makePrimaryPin) {
      await setPrimaryPin(surah: s, ayah: a, page: p, note: note);
      return;
    }

    final int idx = _bookmarks.indexWhere((b) => b.surah == s && b.ayah == a);
    if (idx >= 0) {
      _bookmarks[idx] = _bookmarks[idx].copyWith(
        page: p,
        category: category,
        label: label.isNotEmpty ? label : _bookmarks[idx].label,
        note: note,
        updatedAtMs: now,
      );
    } else {
      _bookmarks.add(
        QuranBookmark(
          id: 'bm_${s}_${a}_$now',
          surah: s,
          ayah: a,
          page: p,
          category: category,
          label: label,
          note: note,
          isPrimaryPin: false,
          updatedAtMs: now,
        ),
      );
    }

    if (_bookmarks.length > maxBookmarks) {
      _bookmarks.removeLast();
    }
    _sortBookmarksInPlace();
    bookmarksRevision.value++;
    notifyListeners();
    await _persistBookmarks();
  }

  Future<void> removeBookmark(String id) async {
    await load();
    final before = _bookmarks.length;
    _bookmarks.removeWhere((b) => b.id == id);
    if (_bookmarks.length == before) return;
    bookmarksRevision.value++;
    notifyListeners();
    await _persistBookmarks();
  }

  // ── Khatam Tracker & Daily Streaks ─────────────────────────────────────────

  Set<int> get readPages => Set.unmodifiable(_readPages);
  int get readPagesCount => _readPages.length;
  double get khatamRatio => (_readPages.length / maxTotalPages).clamp(0.0, 1.0);
  int get dailyTargetPages => _dailyTargetPages;
  int get khatamCount => _khatamCount;
  int get todayPagesCount => _todayUniquePages.length;
  double get todayTargetRatio =>
      (_todayUniquePages.length / _dailyTargetPages).clamp(0.0, 1.0);
  bool isPageRead(int page) => _readPages.contains(page);

  static String dateKeyOf(DateTime dt) {
    final y = dt.year.toString().padLeft(4, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  void _rolloverTodayIfNeeded(DateTime now) {
    final key = dateKeyOf(now);
    if (_todayDateKey != key) {
      _todayDateKey = key;
      _todayUniquePages.clear();
    }
  }

  /// Consecutive days ending today or yesterday where at least 1 page was completed.
  int currentStreakDays({DateTime? reference}) {
    final now = reference ?? DateTime.now();
    int streak = 0;
    DateTime cursor = DateTime(now.year, now.month, now.day);
    final todayKey = dateKeyOf(cursor);
    if ((_dailyPageCounts[todayKey] ?? 0) == 0) {
      cursor = cursor.subtract(const Duration(days: 1));
    }
    while (true) {
      final key = dateKeyOf(cursor);
      final count = _dailyPageCounts[key] ?? 0;
      if (count <= 0) break;
      streak++;
      cursor = cursor.subtract(const Duration(days: 1));
    }
    return streak;
  }

  double progressForJuz(int juz) {
    final info = QuranJuzCatalog.getJuz(juz);
    int hit = 0;
    for (int p = info.startPage; p <= info.endPage; p++) {
      if (_readPages.contains(p)) hit++;
    }
    return (hit / info.pageCount).clamp(0.0, 1.0);
  }

  int readCountForJuz(int juz) {
    final info = QuranJuzCatalog.getJuz(juz);
    int hit = 0;
    for (int p = info.startPage; p <= info.endPage; p++) {
      if (_readPages.contains(p)) hit++;
    }
    return hit;
  }

  Future<void> _persistKhatam() async {
    final prefs = await _getPrefs();
    await prefs.setStringList(
      _prefReadPagesKey,
      _readPages.map((e) => '$e').toList(),
    );
    await prefs.setInt(_prefDailyTargetKey, _dailyTargetPages);
    await prefs.setInt(_prefKhatamCountKey, _khatamCount);
    await prefs.setString(_prefDailyLogKey, jsonEncode(_dailyPageCounts));
    await prefs.setString(_prefTodayDateKey, _todayDateKey);
    await prefs.setStringList(
      _prefTodayPagesKey,
      _todayUniquePages.map((e) => '$e').toList(),
    );
  }

  Future<void> markPageRead(int page, {DateTime? now}) async {
    await load();
    final int p = QuranMetadata.clampPage(page);
    final DateTime ts = now ?? DateTime.now();
    _rolloverTodayIfNeeded(ts);

    final bool addedToKhatam = _readPages.add(p);
    final bool addedToday = _todayUniquePages.add(p);
    if (addedToday) {
      _dailyPageCounts[_todayDateKey] = _todayUniquePages.length;
      if (_dailyPageCounts.length > 90) {
        final keys = _dailyPageCounts.keys.toList()..sort();
        while (keys.length > 90) {
          _dailyPageCounts.remove(keys.removeAt(0));
        }
      }
    }
    if (!addedToKhatam && !addedToday) return;

    khatamRevision.value++;
    notifyListeners();
    await _persistKhatam();
  }

  Future<void> togglePageRead(int page) async {
    await load();
    final int p = QuranMetadata.clampPage(page);
    if (_readPages.contains(p)) {
      _readPages.remove(p);
      khatamRevision.value++;
      notifyListeners();
      await _persistKhatam();
    } else {
      await markPageRead(p);
    }
  }

  Future<void> setJuzRead(int juz, {required bool read}) async {
    await load();
    final info = QuranJuzCatalog.getJuz(juz);
    final now = DateTime.now();
    _rolloverTodayIfNeeded(now);
    for (int p = info.startPage; p <= info.endPage; p++) {
      if (read) {
        _readPages.add(p);
        _todayUniquePages.add(p);
      } else {
        _readPages.remove(p);
      }
    }
    if (read) {
      _dailyPageCounts[_todayDateKey] = _todayUniquePages.length;
    }
    khatamRevision.value++;
    notifyListeners();
    await _persistKhatam();
  }

  Future<void> setDailyTargetPages(int target) async {
    await load();
    final int clamped = target.clamp(1, 100);
    if (_dailyTargetPages == clamped) return;
    _dailyTargetPages = clamped;
    khatamRevision.value++;
    notifyListeners();
    await _persistKhatam();
  }

  /// Marks 1 Khatam completed (`khatamCount++`) and starts a fresh 604-page cycle.
  Future<void> completeKhatamAndStartNext() async {
    await load();
    _khatamCount++;
    _readPages.clear();
    khatamRevision.value++;
    notifyListeners();
    await _persistKhatam();
  }

  // ── Persistent Evaluation Mistake History ──────────────────────────────────

  List<RecitationMistakeRecord> get mistakes => List.unmodifiable(_mistakes);

  List<RecitationMistakeRecord> get unresolvedMistakes =>
      _mistakes.where((m) => !m.resolved).toList(growable: false);

  Future<void> _persistMistakes() async {
    final prefs = await _getPrefs();
    await prefs.setString(
      _prefMistakesKey,
      jsonEncode(_mistakes.map((e) => e.toJson()).toList()),
    );
  }

  Future<void> recordMistake({
    required int surah,
    required int ayah,
    required int wordIndex,
    required String wordText,
    String source = 'solo',
    String ruleHint = '',
  }) async {
    await load();
    final int s = QuranMetadata.clampSurah(surah);
    final int a = ayah.clamp(1, QuranMetadata.getAyahCount(s));
    final int now = DateTime.now().millisecondsSinceEpoch;
    final String id = '${s}_${a}_$wordIndex';
    final idx = _mistakes.indexWhere((m) => m.id == id);
    if (idx >= 0) {
      final old = _mistakes[idx];
      _mistakes[idx] = old.copyWith(
        wordText: wordText.isNotEmpty ? wordText : old.wordText,
        source: source,
        ruleHint: ruleHint.isNotEmpty ? ruleHint : old.ruleHint,
        count: old.count + 1,
        lastSeenMs: now,
        resolved: false,
      );
    } else {
      _mistakes.insert(
        0,
        RecitationMistakeRecord(
          id: id,
          surah: s,
          ayah: a,
          wordIndex: wordIndex,
          wordText: wordText,
          source: source,
          ruleHint: ruleHint,
          count: 1,
          lastSeenMs: now,
          resolved: false,
        ),
      );
    }
    _mistakes.sort((x, y) {
      if (x.resolved != y.resolved) return x.resolved ? 1 : -1;
      return y.lastSeenMs.compareTo(x.lastSeenMs);
    });
    if (_mistakes.length > maxMistakeRecords) {
      _mistakes.removeRange(maxMistakeRecords, _mistakes.length);
    }
    mistakesRevision.value++;
    notifyListeners();
    await _persistMistakes();
  }

  Future<void> setMistakeResolved(String id, bool resolved) async {
    await load();
    final idx = _mistakes.indexWhere((m) => m.id == id);
    if (idx < 0) return;
    _mistakes[idx] = _mistakes[idx].copyWith(resolved: resolved);
    mistakesRevision.value++;
    notifyListeners();
    await _persistMistakes();
  }

  Future<void> clearMistakeHistory() async {
    await load();
    if (_mistakes.isEmpty) return;
    _mistakes.clear();
    mistakesRevision.value++;
    notifyListeners();
    await _persistMistakes();
  }

  // ── Majlis Session Reports ─────────────────────────────────────────────────

  MajlisSessionReport? get currentOrLastMajlisReport =>
      _activeMajlisReport ?? _lastMajlisReport;

  void beginMajlisReport({
    required String roomCode,
    String hostName = '',
    int surah = 1,
    int ayah = 1,
    int page = 1,
  }) {
    _activeMajlisReport = MajlisSessionReport(
      roomCode: roomCode,
      hostName: hostName,
      startedAtMs: DateTime.now().millisecondsSinceEpoch,
      peakParticipants: 1,
      lastSurah: QuranMetadata.clampSurah(surah),
      lastAyah: ayah.clamp(1, QuranMetadata.getAyahCount(QuranMetadata.clampSurah(surah))),
      lastPage: QuranMetadata.clampPage(page),
    );
    notifyListeners();
  }

  void updateMajlisProgress({
    int? participants,
    int? surah,
    int? ayah,
    int? page,
    int? ayahsCompleted,
    String? manualCorrectionSummary,
  }) {
    final cur = _activeMajlisReport;
    if (cur == null) return;
    final List<String> nextCorrections =
        manualCorrectionSummary != null && manualCorrectionSummary.isNotEmpty
            ? [...cur.corrections, manualCorrectionSummary]
            : cur.corrections;
    _activeMajlisReport = cur.copyWith(
      peakParticipants: participants != null && participants > cur.peakParticipants
          ? participants
          : cur.peakParticipants,
      lastSurah: surah != null ? QuranMetadata.clampSurah(surah) : cur.lastSurah,
      lastAyah: ayah != null ? ayah : cur.lastAyah,
      lastPage: page != null ? QuranMetadata.clampPage(page) : cur.lastPage,
      ayahsCompleted: ayahsCompleted ?? cur.ayahsCompleted,
      corrections: nextCorrections.length > 60
          ? nextCorrections.sublist(nextCorrections.length - 60)
          : nextCorrections,
    );
  }

  Future<void> finishMajlisReport() async {
    final cur = _activeMajlisReport;
    if (cur == null) return;
    final finished = cur.copyWith(
      endedAtMs: DateTime.now().millisecondsSinceEpoch,
    );
    _lastMajlisReport = finished;
    _activeMajlisReport = null;
    notifyListeners();
    try {
      final prefs = await _getPrefs();
      await prefs.setString(
        _prefLastMajlisReportKey,
        jsonEncode(finished.toJson()),
      );
    } catch (_) {}
  }

  // ── Cross-Device Study Sync (QR / Sync Code / Link) ────────────────────────

  static const String syncPrefix = 'NGABAR1:';

  /// Exports bookmarks, primary reading pin, Khatam read pages, daily target,
  /// and evaluation history as a compact URL-safe compressed string (`NGABAR1:...`).
  Future<String> exportSyncCode({
    int? currentLastSurah,
    int? currentLastAyah,
    int? currentLastPage,
  }) async {
    await load();
    final payload = <String, dynamic>{
      'v': 1,
      'ts': DateTime.now().millisecondsSinceEpoch,
      'dt': _dailyTargetPages,
      'kc': _khatamCount,
      if (currentLastSurah != null) 'ls': currentLastSurah,
      if (currentLastAyah != null) 'la': currentLastAyah,
      if (currentLastPage != null) 'lp': currentLastPage,
      'rp': _readPages.toList()..sort(),
      'bm': _bookmarks.map((b) => b.toJson()).toList(),
      'mk': _mistakes.take(80).map((m) => m.toJson()).toList(),
    };
    final jsonBytes = utf8.encode(jsonEncode(payload));
    final compressed = ZLibEncoder().encode(jsonBytes);
    return '$syncPrefix${base64UrlEncode(compressed)}';
  }

  /// Imports a cross-device sync bundle (`NGABAR1:...` or raw JSON).
  /// Returns summary counts and optional imported last `(surah, ayah, page)`.
  Future<({int bookmarksImported, int pagesImported, int mistakesImported, int? lastSurah, int? lastAyah, int? lastPage})>
      importSyncCode(String raw, {bool merge = true}) async {
    await load();
    String text = raw.trim();
    if (text.contains(syncPrefix)) {
      text = text.substring(text.indexOf(syncPrefix));
      // Trim trailing whitespace or punctuation if copied inside a message
      text = text.split(RegExp(r'\s+')).first;
    }

    late final Map<String, dynamic> data;
    if (text.startsWith(syncPrefix)) {
      final b64 = text.substring(syncPrefix.length);
      final normalized = base64Url.normalize(b64);
      final rawBytes = ZLibDecoder().decodeBytes(base64Url.decode(normalized));
      final decoded = jsonDecode(utf8.decode(rawBytes));
      if (decoded is! Map) {
        throw const FormatException('Invalid NGABAR1 sync payload');
      }
      data = Map<String, dynamic>.from(decoded);
    } else {
      final decoded = jsonDecode(text);
      if (decoded is! Map) {
        throw const FormatException('Invalid JSON sync payload');
      }
      data = Map<String, dynamic>.from(decoded);
    }

    if (!merge) {
      _bookmarks.clear();
      _readPages.clear();
      _mistakes.clear();
    }

    int bmAdded = 0;
    final rawBm = data['bm'];
    if (rawBm is List) {
      for (final item in rawBm) {
        if (item is Map) {
          final parsed = QuranBookmark.fromJson(Map<String, dynamic>.from(item));
          if (parsed.isPrimaryPin) {
            for (int i = 0; i < _bookmarks.length; i++) {
              if (_bookmarks[i].isPrimaryPin) {
                _bookmarks[i] = _bookmarks[i].copyWith(isPrimaryPin: false);
              }
            }
          }
          final idx = _bookmarks.indexWhere(
            (b) => b.surah == parsed.surah && b.ayah == parsed.ayah,
          );
          if (idx >= 0) {
            if (parsed.updatedAtMs >= _bookmarks[idx].updatedAtMs) {
              _bookmarks[idx] = parsed;
              bmAdded++;
            }
          } else {
            _bookmarks.add(parsed);
            bmAdded++;
          }
        }
      }
    }

    int pagesAdded = 0;
    final rawRp = data['rp'];
    if (rawRp is List) {
      for (final p in rawRp) {
        final page = (p as num?)?.toInt();
        if (page != null && page >= 1 && page <= maxTotalPages) {
          if (_readPages.add(page)) pagesAdded++;
        }
      }
    }

    int mkAdded = 0;
    final rawMk = data['mk'];
    if (rawMk is List) {
      for (final item in rawMk) {
        if (item is Map) {
          final parsed =
              RecitationMistakeRecord.fromJson(Map<String, dynamic>.from(item));
          final idx = _mistakes.indexWhere((m) => m.id == parsed.id);
          if (idx >= 0) {
            if (parsed.lastSeenMs > _mistakes[idx].lastSeenMs) {
              _mistakes[idx] = parsed;
              mkAdded++;
            }
          } else {
            _mistakes.add(parsed);
            mkAdded++;
          }
        }
      }
    }

    if (data['dt'] is num) {
      _dailyTargetPages = (data['dt'] as num).toInt().clamp(1, 100);
    }
    if (data['kc'] is num) {
      final kc = (data['kc'] as num).toInt().clamp(0, 9999);
      if (!merge || kc > _khatamCount) {
        _khatamCount = kc;
      }
    }

    _sortBookmarksInPlace();
    bookmarksRevision.value++;
    khatamRevision.value++;
    mistakesRevision.value++;
    notifyListeners();
    await _persistBookmarks();
    await _persistKhatam();
    await _persistMistakes();

    return (
      bookmarksImported: bmAdded,
      pagesImported: pagesAdded,
      mistakesImported: mkAdded,
      lastSurah: (data['ls'] as num?)?.toInt(),
      lastAyah: (data['la'] as num?)?.toInt(),
      lastPage: (data['lp'] as num?)?.toInt(),
    );
  }
}
