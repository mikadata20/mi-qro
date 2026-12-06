import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'prayer_flow_models.dart';

/// Offline city preset with coordinates & timezone for 5-Waktu calculation.
@immutable
class PrayerCityPreset {
  final String id;
  final String name;
  final String countryLabel;
  final double latitude;
  final double longitude;
  final double timezoneHours;

  const PrayerCityPreset({
    required this.id,
    required this.name,
    required this.countryLabel,
    required this.latitude,
    required this.longitude,
    required this.timezoneHours,
  });

  static const PrayerCityPreset jakarta = PrayerCityPreset(
    id: 'jakarta',
    name: 'Jakarta',
    countryLabel: 'WIB (UTC+7)',
    latitude: -6.2088,
    longitude: 106.8456,
    timezoneHours: 7.0,
  );

  static const List<PrayerCityPreset> presets = [
    jakarta,
    PrayerCityPreset(
      id: 'bandung',
      name: 'Bandung',
      countryLabel: 'WIB (UTC+7)',
      latitude: -6.9175,
      longitude: 107.6191,
      timezoneHours: 7.0,
    ),
    PrayerCityPreset(
      id: 'semarang',
      name: 'Semarang',
      countryLabel: 'WIB (UTC+7)',
      latitude: -6.9667,
      longitude: 110.4167,
      timezoneHours: 7.0,
    ),
    PrayerCityPreset(
      id: 'yogyakarta',
      name: 'Yogyakarta',
      countryLabel: 'WIB (UTC+7)',
      latitude: -7.7956,
      longitude: 110.3695,
      timezoneHours: 7.0,
    ),
    PrayerCityPreset(
      id: 'surabaya',
      name: 'Surabaya',
      countryLabel: 'WIB (UTC+7)',
      latitude: -7.2575,
      longitude: 112.7521,
      timezoneHours: 7.0,
    ),
    PrayerCityPreset(
      id: 'medan',
      name: 'Medan',
      countryLabel: 'WIB (UTC+7)',
      latitude: 3.5952,
      longitude: 98.6722,
      timezoneHours: 7.0,
    ),
    PrayerCityPreset(
      id: 'makassar',
      name: 'Makassar',
      countryLabel: 'WITA (UTC+8)',
      latitude: -5.1477,
      longitude: 119.4327,
      timezoneHours: 8.0,
    ),
    PrayerCityPreset(
      id: 'balikpapan',
      name: 'Balikpapan',
      countryLabel: 'WITA (UTC+8)',
      latitude: -1.2379,
      longitude: 116.8529,
      timezoneHours: 8.0,
    ),
    PrayerCityPreset(
      id: 'jayapura',
      name: 'Jayapura',
      countryLabel: 'WIT (UTC+9)',
      latitude: -2.5916,
      longitude: 140.6690,
      timezoneHours: 9.0,
    ),
    PrayerCityPreset(
      id: 'kuala_lumpur',
      name: 'Kuala Lumpur',
      countryLabel: 'MYT (UTC+8)',
      latitude: 3.1390,
      longitude: 101.6869,
      timezoneHours: 8.0,
    ),
    PrayerCityPreset(
      id: 'singapore',
      name: 'Singapura',
      countryLabel: 'SGT (UTC+8)',
      latitude: 1.3521,
      longitude: 103.8198,
      timezoneHours: 8.0,
    ),
    PrayerCityPreset(
      id: 'makkah',
      name: 'Makkah',
      countryLabel: 'AST (UTC+3)',
      latitude: 21.3891,
      longitude: 39.8579,
      timezoneHours: 3.0,
    ),
    PrayerCityPreset(
      id: 'madinah',
      name: 'Madinah',
      countryLabel: 'AST (UTC+3)',
      latitude: 24.5247,
      longitude: 39.5692,
      timezoneHours: 3.0,
    ),
    PrayerCityPreset(
      id: 'bogor',
      name: 'Bogor',
      countryLabel: 'WIB (UTC+7)',
      latitude: -6.5971,
      longitude: 106.8060,
      timezoneHours: 7.0,
    ),
    PrayerCityPreset(
      id: 'malang',
      name: 'Malang',
      countryLabel: 'WIB (UTC+7)',
      latitude: -7.9666,
      longitude: 112.6326,
      timezoneHours: 7.0,
    ),
    PrayerCityPreset(
      id: 'solo',
      name: 'Solo (Surakarta)',
      countryLabel: 'WIB (UTC+7)',
      latitude: -7.5755,
      longitude: 110.8243,
      timezoneHours: 7.0,
    ),
    PrayerCityPreset(
      id: 'palembang',
      name: 'Palembang',
      countryLabel: 'WIB (UTC+7)',
      latitude: -2.9761,
      longitude: 104.7754,
      timezoneHours: 7.0,
    ),
    PrayerCityPreset(
      id: 'padang',
      name: 'Padang',
      countryLabel: 'WIB (UTC+7)',
      latitude: -0.9471,
      longitude: 100.4172,
      timezoneHours: 7.0,
    ),
    PrayerCityPreset(
      id: 'pekanbaru',
      name: 'Pekanbaru',
      countryLabel: 'WIB (UTC+7)',
      latitude: 0.5071,
      longitude: 101.4478,
      timezoneHours: 7.0,
    ),
    PrayerCityPreset(
      id: 'banda_aceh',
      name: 'Banda Aceh',
      countryLabel: 'WIB (UTC+7)',
      latitude: 5.5483,
      longitude: 95.3238,
      timezoneHours: 7.0,
    ),
    PrayerCityPreset(
      id: 'denpasar',
      name: 'Denpasar',
      countryLabel: 'WITA (UTC+8)',
      latitude: -8.6705,
      longitude: 115.2126,
      timezoneHours: 8.0,
    ),
    PrayerCityPreset(
      id: 'banjarmasin',
      name: 'Banjarmasin',
      countryLabel: 'WITA (UTC+8)',
      latitude: -3.3186,
      longitude: 114.5944,
      timezoneHours: 8.0,
    ),
    PrayerCityPreset(
      id: 'pontianak',
      name: 'Pontianak',
      countryLabel: 'WIB (UTC+7)',
      latitude: -0.0263,
      longitude: 109.3425,
      timezoneHours: 7.0,
    ),
    PrayerCityPreset(
      id: 'manado',
      name: 'Manado',
      countryLabel: 'WITA (UTC+8)',
      latitude: 1.4748,
      longitude: 124.8421,
      timezoneHours: 8.0,
    ),
    PrayerCityPreset(
      id: 'ambon',
      name: 'Ambon',
      countryLabel: 'WIT (UTC+9)',
      latitude: -3.6954,
      longitude: 128.1814,
      timezoneHours: 9.0,
    ),
  ];

  static PrayerCityPreset byId(String? id) {
    for (final c in presets) {
      if (c.id == id) return c;
    }
    return jakarta;
  }
}

/// Daily 5-Waktu schedule snapshot computed strictly offline.
@immutable
class PrayerScheduleSnapshot {
  final PrayerCityPreset city;
  final DateTime referenceTime;
  final DateTime fajr;
  final DateTime sunrise;
  final DateTime dhuhr;
  final DateTime asr;
  final DateTime maghrib;
  final DateTime isha;
  final PrayerSlotKind activeSlot;
  final PrayerSlotKind nextSlot;
  final DateTime nextSlotTime;

  const PrayerScheduleSnapshot({
    required this.city,
    required this.referenceTime,
    required this.fajr,
    required this.sunrise,
    required this.dhuhr,
    required this.asr,
    required this.maghrib,
    required this.isha,
    required this.activeSlot,
    required this.nextSlot,
    required this.nextSlotTime,
  });

  DateTime timeForSlot(PrayerSlotKind slot) {
    switch (slot) {
      case PrayerSlotKind.subuh:
        return fajr;
      case PrayerSlotKind.dzuhur:
        return dhuhr;
      case PrayerSlotKind.ashar:
        return asr;
      case PrayerSlotKind.maghrib:
        return maghrib;
      case PrayerSlotKind.isya:
        return isha;
      case PrayerSlotKind.sunnah:
      case PrayerSlotKind.custom:
        return dhuhr;
    }
  }

  /// Suggests the most relevant Fardhu preset ID based on current time or next upcoming prayer.
  /// If a Fardhu prayer time entered within the last 75 minutes, suggests that active prayer;
  /// otherwise suggests the next upcoming prayer.
  PrayerSlotKind get suggestedPrayerSlot {
    final bool isMorningAfterSunrise =
        referenceTime.isAfter(sunrise) && referenceTime.isBefore(dhuhr);
    if (isMorningAfterSunrise) {
      return PrayerSlotKind.dzuhur;
    }
    final DateTime activeStart = timeForSlot(activeSlot);
    if (!referenceTime.isBefore(activeStart) &&
        referenceTime.difference(activeStart).inMinutes <= 75) {
      return activeSlot;
    }
    if (referenceTime.isAfter(fajr) && referenceTime.isBefore(sunrise)) {
      return PrayerSlotKind.subuh;
    }
    if (referenceTime.isAfter(dhuhr) && referenceTime.isBefore(asr)) {
      return PrayerSlotKind.dzuhur;
    }
    if (referenceTime.isAfter(asr) && referenceTime.isBefore(maghrib)) {
      return PrayerSlotKind.ashar;
    }
    if (referenceTime.isAfter(maghrib) && referenceTime.isBefore(isha)) {
      return PrayerSlotKind.maghrib;
    }
    if (referenceTime.isAfter(isha)) {
      return PrayerSlotKind.isya;
    }
    return nextSlot;
  }

  static String formatHm(DateTime dt) {
    final h = dt.hour.toString().padLeft(2, '0');
    final m = dt.minute.toString().padLeft(2, '0');
    return '$h:$m';
  }

  String formatCountdown({required bool isId}) {
    final diff = nextSlotTime.difference(referenceTime);
    if (diff.isNegative) return '0m';
    final hours = diff.inHours;
    final mins = diff.inMinutes % 60;
    if (hours > 0) {
      return isId ? '${hours}j ${mins}m' : '${hours}h ${mins}m';
    }
    return '${mins}m';
  }
}

/// Offline astronomical calculator & daily 5-Waktu completion tracker.
class PrayerScheduleService {
  PrayerScheduleService._();
  static final PrayerScheduleService instance = PrayerScheduleService._();

  static const String _prefCityKey = 'prayer_schedule_city_id_v1';
  static const String _prefCustomGpsKey = 'prayer_custom_gps_v1';
  static const String _prefTrackerDateKey = 'prayer_5waktu_tracker_date_v1';
  static const String _prefTrackerSlotsKey = 'prayer_5waktu_tracker_slots_v1';

  final ValueNotifier<PrayerCityPreset> cityNotifier =
      ValueNotifier<PrayerCityPreset>(PrayerCityPreset.jakarta);
  final ValueNotifier<Set<PrayerSlotKind>> completedTodayNotifier =
      ValueNotifier<Set<PrayerSlotKind>>(<PrayerSlotKind>{});

  bool _loaded = false;
  String _loadedDateKey = '';

  String _dateKey(DateTime dt) {
    final y = dt.year.toString().padLeft(4, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  Future<void> ensureLoaded({DateTime? now}) async {
    final currentKey = _dateKey(now ?? DateTime.now());
    if (_loaded && _loadedDateKey == currentKey) return;
    _loaded = true;
    _loadedDateKey = currentKey;
    try {
      final prefs = await SharedPreferences.getInstance();
      final cityId = prefs.getString(_prefCityKey);
      if (cityId == 'gps_custom') {
        final rawGps = prefs.getString(_prefCustomGpsKey);
        if (rawGps != null && rawGps.isNotEmpty) {
          try {
            final map = jsonDecode(rawGps) as Map<String, dynamic>;
            cityNotifier.value = PrayerCityPreset(
              id: 'gps_custom',
              name: (map['name'] as String?) ?? 'Lokasi GPS',
              countryLabel: (map['countryLabel'] as String?) ?? 'GPS',
              latitude: (map['lat'] as num).toDouble(),
              longitude: (map['lng'] as num).toDouble(),
              timezoneHours: (map['tz'] as num?)?.toDouble() ??
                  (DateTime.now().timeZoneOffset.inMinutes / 60.0),
            );
          } catch (_) {
            cityNotifier.value = PrayerCityPreset.jakarta;
          }
        } else {
          cityNotifier.value = PrayerCityPreset.jakarta;
        }
      } else {
        cityNotifier.value = PrayerCityPreset.byId(cityId);
      }

      final savedDate = prefs.getString(_prefTrackerDateKey);
      if (savedDate == currentKey) {
        final raw = prefs.getString(_prefTrackerSlotsKey);
        completedTodayNotifier.value = _decodeSlots(raw);
      } else {
        completedTodayNotifier.value = <PrayerSlotKind>{};
        await prefs.setString(_prefTrackerDateKey, currentKey);
        await prefs.setString(_prefTrackerSlotsKey, '[]');
      }
    } catch (_) {
      completedTodayNotifier.value = <PrayerSlotKind>{};
    }
  }

  Set<PrayerSlotKind> _decodeSlots(String? raw) {
    if (raw == null || raw.isEmpty) return <PrayerSlotKind>{};
    try {
      final list = jsonDecode(raw);
      if (list is List) {
        final out = <PrayerSlotKind>{};
        for (final item in list) {
          for (final slot in PrayerSlotKind.values) {
            if (slot.name == item && slot.isFiveDailyFardhu) {
              out.add(slot);
            }
          }
        }
        return out;
      }
    } catch (_) {}
    return <PrayerSlotKind>{};
  }

  Future<void> setCity(PrayerCityPreset city) async {
    cityNotifier.value = city;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefCityKey, city.id);
    } catch (_) {}
  }

  Future<void> setCustomGpsLocation({
    required double latitude,
    required double longitude,
    String? name,
  }) async {
    final double tz = DateTime.now().timeZoneOffset.inMinutes / 60.0;
    final custom = PrayerCityPreset(
      id: 'gps_custom',
      name: (name != null && name.trim().isNotEmpty)
          ? name.trim()
          : 'Lokasi GPS (${latitude.toStringAsFixed(2)}, ${longitude.toStringAsFixed(2)})',
      countryLabel: 'GPS',
      latitude: latitude,
      longitude: longitude,
      timezoneHours: tz,
    );
    cityNotifier.value = custom;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefCityKey, 'gps_custom');
      await prefs.setString(
        _prefCustomGpsKey,
        jsonEncode({
          'name': custom.name,
          'countryLabel': custom.countryLabel,
          'lat': latitude,
          'lng': longitude,
          'tz': tz,
        }),
      );
    } catch (_) {}
  }

  Future<void> markSlotCompleted(
    PrayerSlotKind slot, {
    bool completed = true,
    DateTime? now,
  }) async {
    if (!slot.isFiveDailyFardhu) return;
    await ensureLoaded(now: now);
    final next = Set<PrayerSlotKind>.from(completedTodayNotifier.value);
    if (completed) {
      next.add(slot);
    } else {
      next.remove(slot);
    }
    completedTodayNotifier.value = next;
    await _persistToday(next, now: now);
  }

  Future<void> toggleSlotCompleted(
    PrayerSlotKind slot, {
    DateTime? now,
  }) async {
    if (!slot.isFiveDailyFardhu) return;
    await ensureLoaded(now: now);
    final currentlyDone = completedTodayNotifier.value.contains(slot);
    await markSlotCompleted(slot, completed: !currentlyDone, now: now);
  }

  Future<void> _persistToday(
    Set<PrayerSlotKind> slots, {
    DateTime? now,
  }) async {
    final key = _dateKey(now ?? DateTime.now());
    _loadedDateKey = key;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefTrackerDateKey, key);
      await prefs.setString(
        _prefTrackerSlotsKey,
        jsonEncode(slots.map((e) => e.name).toList()),
      );
    } catch (_) {}
  }

  /// Clears in-memory & persisted 5-Waktu schedule/tracker state on Hard Reset.
  Future<void> resetForFactoryHardReset() async {
    _loaded = false;
    _loadedDateKey = '';
    cityNotifier.value = PrayerCityPreset.jakarta;
    completedTodayNotifier.value = <PrayerSlotKind>{};
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_prefCityKey);
      await prefs.remove(_prefCustomGpsKey);
      await prefs.remove(_prefTrackerDateKey);
      await prefs.remove(_prefTrackerSlotsKey);
    } catch (_) {}
  }

  /// Resolves the preset ID matching a 5-Waktu slot (aware of Friday Subuh).
  static String presetIdForSlot(
    PrayerSlotKind slot, {
    DateTime? date,
  }) {
    final dt = date ?? DateTime.now();
    switch (slot) {
      case PrayerSlotKind.subuh:
        return dt.weekday == DateTime.friday
            ? 'builtin_subuh_jumat'
            : 'builtin_subuh';
      case PrayerSlotKind.dzuhur:
        return 'builtin_dzuhur';
      case PrayerSlotKind.ashar:
        return 'builtin_ashar';
      case PrayerSlotKind.maghrib:
        return 'builtin_maghrib';
      case PrayerSlotKind.isya:
        return 'builtin_isya';
      case PrayerSlotKind.sunnah:
      case PrayerSlotKind.custom:
        return 'builtin_tarawih';
    }
  }

  /// Computes today's Subuh, Syuruq, Dzuhur, Ashar, Maghrib, and Isya times
  /// using Kemenag / MWL-compatible solar geometry (-20° Fajr, -18° Isha, +2m ihtiyat).
  PrayerScheduleSnapshot computeSchedule({
    DateTime? now,
    PrayerCityPreset? city,
  }) {
    final DateTime ref = now ?? DateTime.now();
    final PrayerCityPreset loc = city ?? cityNotifier.value;

    final int year = ref.year;
    final int month = ref.month;
    final int day = ref.day;

    // Julian Day at 00:00 UT for the target local date
    final double jd = _julianDay(year, month, day) - (loc.timezoneHours / 24.0);

    // Mid-day estimation for solar declination & equation of time
    final (double declMid, double eotHours) = _sunPosition(jd + 0.5);
    final double solarNoonHours =
        12.0 + loc.timezoneHours - (loc.longitude / 15.0) - eotHours;

    // Kemenag standard angles: Fajr 20°, Sunrise/Sunset 0.833°, Isha 18°
    final double fajrAngleRad = _degToRad(-20.0);
    final double sunriseAngleRad = _degToRad(-0.8333);
    final double ishaAngleRad = _degToRad(-18.0);
    final double latRad = _degToRad(loc.latitude);

    // Shafi'i / Kemenag Asr altitude: acot(1 + tan(|lat - decl|))
    final double asrAltRad =
        math.atan(1.0 / (1.0 + math.tan((latRad - declMid).abs())));

    final double fajrDiff = _hourAngleHours(latRad, declMid, fajrAngleRad);
    final double sunriseDiff = _hourAngleHours(latRad, declMid, sunriseAngleRad);
    final double asrDiff = _hourAngleHours(latRad, declMid, asrAltRad);
    final double ishaDiff = _hourAngleHours(latRad, declMid, ishaAngleRad);

    // Kemenag ihtiyat safety buffer (+2 minutes on Fardhu prayer starts)
    const double ihtiyatMin = 2.0 / 60.0;

    final DateTime fajr =
        _hoursToDateTime(ref, solarNoonHours - fajrDiff + ihtiyatMin);
    final DateTime sunrise =
        _hoursToDateTime(ref, solarNoonHours - sunriseDiff);
    final DateTime dhuhr = _hoursToDateTime(ref, solarNoonHours + ihtiyatMin);
    final DateTime asr = _hoursToDateTime(ref, solarNoonHours + asrDiff + ihtiyatMin);
    final DateTime maghrib =
        _hoursToDateTime(ref, solarNoonHours + sunriseDiff + ihtiyatMin);
    final DateTime isha = _hoursToDateTime(ref, solarNoonHours + ishaDiff + ihtiyatMin);

    late final PrayerSlotKind activeSlot;
    late final PrayerSlotKind nextSlot;
    late final DateTime nextSlotTime;

    if (ref.isBefore(fajr)) {
      activeSlot = PrayerSlotKind.isya;
      nextSlot = PrayerSlotKind.subuh;
      nextSlotTime = fajr;
    } else if (ref.isBefore(dhuhr)) {
      activeSlot = PrayerSlotKind.subuh;
      nextSlot = PrayerSlotKind.dzuhur;
      nextSlotTime = dhuhr;
    } else if (ref.isBefore(asr)) {
      activeSlot = PrayerSlotKind.dzuhur;
      nextSlot = PrayerSlotKind.ashar;
      nextSlotTime = asr;
    } else if (ref.isBefore(maghrib)) {
      activeSlot = PrayerSlotKind.ashar;
      nextSlot = PrayerSlotKind.maghrib;
      nextSlotTime = maghrib;
    } else if (ref.isBefore(isha)) {
      activeSlot = PrayerSlotKind.maghrib;
      nextSlot = PrayerSlotKind.isya;
      nextSlotTime = isha;
    } else {
      activeSlot = PrayerSlotKind.isya;
      nextSlot = PrayerSlotKind.subuh;
      nextSlotTime = fajr.add(const Duration(days: 1));
    }

    return PrayerScheduleSnapshot(
      city: loc,
      referenceTime: ref,
      fajr: fajr,
      sunrise: sunrise,
      dhuhr: dhuhr,
      asr: asr,
      maghrib: maghrib,
      isha: isha,
      activeSlot: activeSlot,
      nextSlot: nextSlot,
      nextSlotTime: nextSlotTime,
    );
  }

  static double _degToRad(double deg) => deg * (math.pi / 180.0);

  static double _radToDeg(double rad) => rad * (180.0 / math.pi);

  static double _fixAngle(double deg) {
    final double res = deg % 360.0;
    return res < 0 ? res + 360.0 : res;
  }

  static double _julianDay(int year, int month, int day) {
    int y = year;
    int m = month;
    if (m <= 2) {
      y -= 1;
      m += 12;
    }
    final int a = y ~/ 100;
    final int b = 2 - a + (a ~/ 4);
    return (365.25 * (y + 4716)).floorToDouble() +
        (30.6001 * (m + 1)).floorToDouble() +
        day +
        b -
        1524.5;
  }

  /// Returns `(declinationRadians, equationOfTimeHours)`.
  static (double declRad, double eotHours) _sunPosition(double jd) {
    final double d = jd - 2451545.0;
    final double g = _degToRad(_fixAngle(357.529 + 0.98560028 * d));
    final double q = _fixAngle(280.459 + 0.98564736 * d);
    final double l = _degToRad(
      _fixAngle(q + 1.915 * math.sin(g) + 0.020 * math.sin(2.0 * g)),
    );
    final double e = _degToRad(23.439 - 0.00000036 * d);
    final double sinDecl = math.sin(e) * math.sin(l);
    final double decl = math.asin(sinDecl.clamp(-1.0, 1.0));

    final double raHours = _fixHour(
      _radToDeg(math.atan2(math.cos(e) * math.sin(l), math.cos(l))) / 15.0,
    );
    double eot = _fixHour(q / 15.0) - raHours;
    if (eot > 12.0) eot -= 24.0;
    if (eot < -12.0) eot += 24.0;
    return (decl, eot);
  }

  static double _fixHour(double a) {
    final double res = a % 24.0;
    return res < 0 ? res + 24.0 : res;
  }

  static double _hourAngleHours(
    double latRad,
    double declRad,
    double altRad,
  ) {
    final double cosH = (math.sin(altRad) - math.sin(latRad) * math.sin(declRad)) /
        (math.cos(latRad) * math.cos(declRad));
    final double clamped = cosH.clamp(-0.999999, 0.999999);
    return _radToDeg(math.acos(clamped)) / 15.0;
  }

  static DateTime _hoursToDateTime(DateTime base, double hoursFloat) {
    final int totalMinutes = (hoursFloat * 60.0).round();
    final int dayOffset = totalMinutes < 0 ? -1 : 0;
    final int normMin = ((totalMinutes % 1440) + 1440) % 1440;
    final int h = normMin ~/ 60;
    final int m = normMin % 60;
    return DateTime(base.year, base.month, base.day + dayOffset, h, m);
  }
}
