import 'package:flutter/foundation.dart';

/// Pure-Dart offline Hijri (Islamic lunar) calendar converter using the
/// Kuwaiti / Tabular astronomical algorithm with configurable Rukyatul Hilal
/// day offset (-2..+2 days).
@immutable
class HijriDate {
  final int year;
  final int month; // 1..12
  final int day; // 1..30

  const HijriDate({
    required this.year,
    required this.month,
    required this.day,
  });

  static const List<String> monthsId = <String>[
    'Muharram',
    'Safar',
    "Rabi'ul Awal",
    "Rabi'ul Akhir",
    'Jumadil Awal',
    'Jumadil Akhir',
    'Rajab',
    "Sya'ban",
    'Ramadhan',
    'Syawal',
    'Dzulqaidah',
    'Dzulhijjah',
  ];

  static const List<String> monthsEn = <String>[
    'Muharram',
    'Safar',
    "Rabi' Al-Awwal",
    "Rabi' Al-Thani",
    'Jumada Al-Awwal',
    'Jumada Al-Thani',
    'Rajab',
    "Sha'ban",
    'Ramadan',
    'Shawwal',
    "Dhu Al-Qi'dah",
    'Dhu Al-Hijjah',
  ];

  static const List<String> monthsAr = <String>[
    'مُحَرَّم',
    'صَفَر',
    'رَبِيع الأَوَّل',
    'رَبِيع الثَّانِي',
    'جُمَادَى الأُولَى',
    'جُمَادَى الآخِرَة',
    'رَجَب',
    'شَعْبَان',
    'رَمَضَان',
    'شَوَّال',
    'ذُو القَعْدَة',
    'ذُو الحِجَّة',
  ];

  String monthName({required bool isId}) {
    final idx = (month - 1).clamp(0, 11);
    return isId ? monthsId[idx] : monthsEn[idx];
  }

  String get monthNameArabic {
    final idx = (month - 1).clamp(0, 11);
    return monthsAr[idx];
  }

  String format({required bool isId}) {
    final suffix = isId ? 'H' : 'AH';
    return '$day ${monthName(isId: isId)} $year $suffix';
  }

  String formatArabic() {
    return '${toArabicIndic(day)} $monthNameArabic ${toArabicIndic(year)} هـ';
  }

  /// Converts a Gregorian [DateTime] into a [HijriDate] with optional
  /// [dayOffset] (-2..+2) for local Rukyatul Hilal calibration.
  static HijriDate fromGregorian(DateTime date, {int dayOffset = 0}) {
    final adjusted = DateTime(date.year, date.month, date.day)
        .add(Duration(days: dayOffset.clamp(-2, 2)));
    final int jd = _gregorianToJulianDay(
      adjusted.year,
      adjusted.month,
      adjusted.day,
    );

    // Tabular Islamic calendar (Kuwaiti algorithm, epoch JD 1948440)
    int l = jd - 1948440 + 10632;
    final int n = ((l - 1) / 10631).floor();
    l = l - 10631 * n + 354;
    final int j = (((10985 - l) / 5316).floor()) *
            (((50 * l) / 17719).floor()) +
        ((l / 5670).floor()) * (((43 * l) / 15238).floor());
    l = l -
        (((30 - j) / 15).floor()) * (((17719 * j) / 50).floor()) -
        ((j / 16).floor()) * (((15238 * j) / 43).floor()) +
        29;
    final int month = ((24 * l) / 709).floor();
    final int day = l - ((709 * month) / 24).floor();
    final int year = 30 * n + j - 30;

    return HijriDate(
      year: year,
      month: month.clamp(1, 12),
      day: day.clamp(1, 30),
    );
  }

  static int _gregorianToJulianDay(int year, int month, int day) {
    final int a = (14 - month) ~/ 12;
    final int y = year + 4800 - a;
    final int m = month + 12 * a - 3;
    return day +
        ((153 * m + 2) ~/ 5) +
        365 * y +
        (y ~/ 4) -
        (y ~/ 100) +
        (y ~/ 400) -
        32045;
  }

  /// Formats a Gregorian date cleanly in Indonesian or English without needing
  /// intl locale setup.
  static String formatGregorian(DateTime dt, {required bool isId}) {
    const daysId = <String>[
      'Senin',
      'Selasa',
      'Rabu',
      'Kamis',
      'Jumat',
      'Sabtu',
      'Ahad',
    ];
    const daysEn = <String>[
      'Monday',
      'Tuesday',
      'Wednesday',
      'Thursday',
      'Friday',
      'Saturday',
      'Sunday',
    ];
    const monthsId = <String>[
      'Januari',
      'Februari',
      'Maret',
      'April',
      'Mei',
      'Juni',
      'Juli',
      'Agustus',
      'September',
      'Oktober',
      'November',
      'Desember',
    ];
    const monthsEn = <String>[
      'January',
      'February',
      'March',
      'April',
      'May',
      'June',
      'July',
      'August',
      'September',
      'October',
      'November',
      'December',
    ];
    final dayName = isId
        ? daysId[(dt.weekday - 1).clamp(0, 6)]
        : daysEn[(dt.weekday - 1).clamp(0, 6)];
    final monthName = isId
        ? monthsId[(dt.month - 1).clamp(0, 11)]
        : monthsEn[(dt.month - 1).clamp(0, 11)];
    return '$dayName, ${dt.day} $monthName ${dt.year}';
  }

  /// Converts ASCII digits to Eastern Arabic-Indic numerals (`٠١٢٣٤٥٦٧٨٩`).
  static String toArabicIndic(Object value) {
    const map = <String, String>{
      '0': '٠',
      '1': '١',
      '2': '٢',
      '3': '٣',
      '4': '٤',
      '5': '٥',
      '6': '٦',
      '7': '٧',
      '8': '٨',
      '9': '٩',
    };
    final s = value.toString();
    final buf = StringBuffer();
    for (int i = 0; i < s.length; i++) {
      buf.write(map[s[i]] ?? s[i]);
    }
    return buf.toString();
  }
}
