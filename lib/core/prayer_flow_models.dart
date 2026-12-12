import 'dart:convert';

import 'highlighting_controller.dart' show QuranMetadata;

/// How Prayer Mode transitions from the inter-rakaat pause (ruku' & sujud)
/// into the next rakaat's Al-Fatihah.
enum PrayerTransitionMode {
  /// Fixed countdown timer (with manual skip / +10s controls).
  timer,

  /// Minimum silent guard period while ASR is paused, followed by voice
  /// auto-wake listening for Al-Fatihah opening words (with full timer
  /// fallback so the imam is never stuck).
  autoWake,

  /// Stays paused on the dimmed screen until the imam taps to continue.
  manual,
}

/// Identifies which daily or sunnah prayer a Rakaat Flow belongs to.
/// Used for Jahriyah/Sirriyah rules, Qunut Subuh, and 5-Waktu tracker checkoff.
enum PrayerSlotKind {
  custom,
  subuh,
  dzuhur,
  ashar,
  maghrib,
  isya,
  sunnah;

  bool get isFiveDailyFardhu =>
      this == subuh ||
      this == dzuhur ||
      this == ashar ||
      this == maghrib ||
      this == isya;

  String label({required bool isId}) {
    switch (this) {
      case PrayerSlotKind.subuh:
        return isId ? 'Subuh' : 'Fajr';
      case PrayerSlotKind.dzuhur:
        return isId ? 'Dzuhur' : 'Dhuhr';
      case PrayerSlotKind.ashar:
        return isId ? 'Ashar' : 'Asr';
      case PrayerSlotKind.maghrib:
        return 'Maghrib';
      case PrayerSlotKind.isya:
        return isId ? 'Isya' : 'Isha';
      case PrayerSlotKind.sunnah:
        return 'Sunnah / Tarawih';
      case PrayerSlotKind.custom:
        return isId ? 'Bebas / Custom' : 'Custom';
    }
  }
}

/// Configuration for a single rakaat in Prayer Mode Rakaat Flow.
class RakaatConfig {
  final bool includeFatihah;
  final bool hasSurah;
  final int surahNumber;
  final int startAyah;
  final int endAyah;
  final bool showBasmalah;

  const RakaatConfig({
    this.includeFatihah = true,
    this.hasSurah = true,
    this.surahNumber = 112,
    this.startAyah = 1,
    this.endAyah = 4,
    this.showBasmalah = true,
  });

  /// Returns a sanitized copy with surah and ayah bounds clamped to valid values.
  RakaatConfig normalized() {
    final int s = QuranMetadata.clampSurah(surahNumber);
    final int maxA = QuranMetadata.getAyahCount(s);
    final int start = startAyah.clamp(1, maxA);
    final int end = endAyah.clamp(start, maxA);
    return RakaatConfig(
      includeFatihah: includeFatihah,
      hasSurah: hasSurah,
      surahNumber: s,
      startAyah: start,
      endAyah: end,
      showBasmalah: showBasmalah,
    );
  }

  /// Whether Basmalah header should be shown above [startAyah] of [surahNumber].
  /// Only applicable when starting from ayah 1 of any surah other than
  /// Al-Fatihah (1) and At-Taubah (9).
  bool get shouldShowBasmalahHeader =>
      hasSurah &&
      showBasmalah &&
      startAyah == 1 &&
      surahNumber != 1 &&
      surahNumber != 9;

  RakaatConfig copyWith({
    bool? includeFatihah,
    bool? hasSurah,
    int? surahNumber,
    int? startAyah,
    int? endAyah,
    bool? showBasmalah,
  }) {
    return RakaatConfig(
      includeFatihah: includeFatihah ?? this.includeFatihah,
      hasSurah: hasSurah ?? this.hasSurah,
      surahNumber: surahNumber ?? this.surahNumber,
      startAyah: startAyah ?? this.startAyah,
      endAyah: endAyah ?? this.endAyah,
      showBasmalah: showBasmalah ?? this.showBasmalah,
    ).normalized();
  }

  Map<String, dynamic> toJson() => {
        'includeFatihah': includeFatihah,
        'hasSurah': hasSurah,
        'surahNumber': surahNumber,
        'startAyah': startAyah,
        'endAyah': endAyah,
        'showBasmalah': showBasmalah,
      };

  factory RakaatConfig.fromJson(Map<String, dynamic> json) {
    return RakaatConfig(
      includeFatihah: (json['includeFatihah'] as bool?) ?? true,
      hasSurah: (json['hasSurah'] as bool?) ?? true,
      surahNumber: (json['surahNumber'] as num?)?.toInt() ?? 112,
      startAyah: (json['startAyah'] as num?)?.toInt() ?? 1,
      endAyah: (json['endAyah'] as num?)?.toInt() ?? 4,
      showBasmalah: (json['showBasmalah'] as bool?) ?? true,
    ).normalized();
  }
}

/// Complete Prayer Mode Rakaat Flow configuration.
class PrayerFlowConfig {
  final bool enabled;
  final int rakaatCount;
  final List<RakaatConfig> rakaats;

  /// Pause in seconds between ayahs within the same surah (0 = immediate, 1..15).
  final int interAyahDelaySeconds;

  /// Pause in seconds after finishing the last ayah of a surah before opening
  /// the next surah in Free Mode / Auto-Sambung (0 = immediate, 1..30).
  final int interSurahDelaySeconds;

  /// Pause in seconds after Al-Fatihah ayah 7 (for "Aamiin") before jumping to
  /// the chosen Surah in Rakaat Flow (0 = immediate, 1..15).
  final int aminDelaySeconds;

  /// Pause in seconds between rakaats (ruku', i'tidal, sujud 2x, sitting).
  final int rakaatDelaySeconds;

  /// Pause in seconds after Rakaat 2 when [rakaatCount] >= 3 (Tasyahud Awal).
  final int tasyahudDelaySeconds;

  /// Inter-rakaat transition behavior.
  final PrayerTransitionMode transitionMode;

  /// Minimum silent guard (seconds) during Auto-Wake mode before listening for Al-Fatihah.
  final int autoWakeGuardSeconds;

  /// When editing Rakaat N in setup, auto-fill Rakaat N+1 with the next contiguous ayahs.
  final bool autoContinueNextRakaat;

  /// Dim screen to pure OLED black during inter-rakaat pauses.
  final bool dimScreenDuringPause;

  /// Show subtle Sajdah Tilawah badge when displaying a Sajdah ayah.
  final bool showSajdahReminder;

  /// Identifies the daily/sunnah prayer slot for Jahriyah/Sirriyah & 5-waktu tracking.
  final PrayerSlotKind prayerSlot;

  /// Automatically pace words/ayahs on Sirriyah rakaats (Dzuhur, Ashar, Maghrib R3, Isya R3-4)
  /// without stalling when recited silently/whispered.
  final bool autoPaceSirriyah;

  /// Reading pace (words per minute) used by Smart Sirr Auto-Pace.
  final int sirrWordsPerMinute;

  /// Enable Subuh Rakaat-2 Qunut prompt/pause after I'tidal before Sujud.
  final bool includeQunutSubuh;

  /// Duration in seconds for Qunut Subuh prompt/pause.
  final int qunutDelaySeconds;

  /// Automatically enter a calm Sajdah Tilawah pause after finishing one of the 15 Sajdah verses.
  final bool autoPauseOnSajdah;

  /// Duration in seconds for Sajdah Tilawah pause.
  final int sajdahPauseSeconds;

  /// Enable sajadah touch-lock protection during Prayer Mode Rakaat Flow.
  final bool imamTouchLock;

  /// Auto Mode: opens Voice Search Ayat first, follows detected surah,
  /// returns to Search after Amin & after surah ends or Imam stops for ruku'.
  final bool autoSearchMode;

  const PrayerFlowConfig({
    this.enabled = false,
    this.rakaatCount = 2,
    required this.rakaats,
    this.interAyahDelaySeconds = 0,
    this.interSurahDelaySeconds = 3,
    this.aminDelaySeconds = 3,
    this.rakaatDelaySeconds = 35,
    this.tasyahudDelaySeconds = 50,
    this.transitionMode = PrayerTransitionMode.timer,
    this.autoWakeGuardSeconds = 12,
    this.autoContinueNextRakaat = false,
    this.dimScreenDuringPause = true,
    this.showSajdahReminder = true,
    this.prayerSlot = PrayerSlotKind.custom,
    this.autoPaceSirriyah = false,
    this.sirrWordsPerMinute = 75,
    this.includeQunutSubuh = false,
    this.qunutDelaySeconds = 22,
    this.autoPauseOnSajdah = true,
    this.sajdahPauseSeconds = 12,
    this.imamTouchLock = false,
    this.autoSearchMode = false,
  });

  factory PrayerFlowConfig.defaultConfig() {
    return const PrayerFlowConfig(
      enabled: false,
      rakaatCount: 2,
      rakaats: [
        RakaatConfig(
          includeFatihah: true,
          hasSurah: true,
          surahNumber: 87, // Al-A'la
          startAyah: 1,
          endAyah: 19,
          showBasmalah: true,
        ),
        RakaatConfig(
          includeFatihah: true,
          hasSurah: true,
          surahNumber: 88, // Al-Ghasyiyah
          startAyah: 1,
          endAyah: 26,
          showBasmalah: true,
        ),
      ],
      interAyahDelaySeconds: 0,
      interSurahDelaySeconds: 3,
      aminDelaySeconds: 3,
      rakaatDelaySeconds: 35,
      tasyahudDelaySeconds: 50,
      transitionMode: PrayerTransitionMode.timer,
      autoWakeGuardSeconds: 12,
      autoContinueNextRakaat: false,
      dimScreenDuringPause: true,
      showSajdahReminder: true,
      prayerSlot: PrayerSlotKind.custom,
      autoPaceSirriyah: false,
      sirrWordsPerMinute: 75,
      includeQunutSubuh: false,
      qunutDelaySeconds: 22,
      autoPauseOnSajdah: true,
      sajdahPauseSeconds: 12,
      imamTouchLock: false,
    );
  }

  /// Ensures [rakaats] always matches [rakaatCount] (2..4) and all values are clamped.
  PrayerFlowConfig normalized() {
    final int count = rakaatCount.clamp(2, 4);
    final List<RakaatConfig> list = [];
    for (int i = 0; i < count; i++) {
      if (i < rakaats.length) {
        list.add(rakaats[i].normalized());
      } else {
        // Default Rakaat 3 & 4 to Al-Fatihah only; Rakaat 1 & 2 to short surahs
        list.add(
          RakaatConfig(
            includeFatihah: true,
            hasSurah: i < 2,
            surahNumber: i == 0 ? 108 : 112,
            startAyah: 1,
            endAyah: i == 0 ? 3 : 4,
            showBasmalah: true,
          ).normalized(),
        );
      }
    }
    final int interAyah = interAyahDelaySeconds.clamp(0, 15);
    final int interSurah = interSurahDelaySeconds.clamp(0, 30);
    final int amin = aminDelaySeconds.clamp(0, 15);
    final int rakaatDelay = rakaatDelaySeconds.clamp(5, 180);
    final int tasyahudDelay = tasyahudDelaySeconds.clamp(10, 240);
    final int guard = autoWakeGuardSeconds.clamp(5, 60);
    final int sirrWpm = sirrWordsPerMinute.clamp(40, 140);
    final int qunutSec = qunutDelaySeconds.clamp(10, 60);
    final int sajdahSec = sajdahPauseSeconds.clamp(5, 30);
    return PrayerFlowConfig(
      enabled: enabled,
      rakaatCount: count,
      rakaats: list,
      interAyahDelaySeconds: interAyah,
      interSurahDelaySeconds: interSurah,
      aminDelaySeconds: amin,
      rakaatDelaySeconds: rakaatDelay,
      tasyahudDelaySeconds: tasyahudDelay,
      transitionMode: transitionMode,
      autoWakeGuardSeconds: guard,
      autoContinueNextRakaat: autoContinueNextRakaat,
      dimScreenDuringPause: dimScreenDuringPause,
      showSajdahReminder: showSajdahReminder,
      prayerSlot: prayerSlot,
      autoPaceSirriyah: autoPaceSirriyah,
      sirrWordsPerMinute: sirrWpm,
      includeQunutSubuh: includeQunutSubuh,
      qunutDelaySeconds: qunutSec,
      autoPauseOnSajdah: autoPauseOnSajdah,
      sajdahPauseSeconds: sajdahSec,
      imamTouchLock: imamTouchLock,
      autoSearchMode: autoSearchMode,
    );
  }

  /// Returns true if [rakaatIndex] (0-based) is canonically recited silently (Sirriyah).
  bool isSirriyahRakaat(int rakaatIndex) {
    switch (prayerSlot) {
      case PrayerSlotKind.dzuhur:
      case PrayerSlotKind.ashar:
        return true;
      case PrayerSlotKind.maghrib:
      case PrayerSlotKind.isya:
        return rakaatIndex >= 2;
      case PrayerSlotKind.subuh:
      case PrayerSlotKind.sunnah:
      case PrayerSlotKind.custom:
        return false;
    }
  }

  /// Whether Qunut Subuh pause/prompt should be included after Rakaat 2.
  bool shouldQunutAfterRakaat(int rakaatIndex) {
    return includeQunutSubuh &&
        rakaatIndex == 1 &&
        (prayerSlot == PrayerSlotKind.subuh || rakaatCount == 2);
  }

  /// Returns the delay in seconds after finishing [rakaatIndex] (0-based).
  /// Uses [tasyahudDelaySeconds] after Rakaat 2 when total rakaats >= 3.
  int delayAfterRakaat(int rakaatIndex) {
    if (rakaatIndex == 1 && rakaatCount >= 3) {
      return tasyahudDelaySeconds;
    }
    if (shouldQunutAfterRakaat(rakaatIndex)) {
      return rakaatDelaySeconds + qunutDelaySeconds;
    }
    return rakaatDelaySeconds;
  }

  bool isTasyahudAwalAfter(int rakaatIndex) {
    return rakaatIndex == 1 && rakaatCount >= 3;
  }

  PrayerFlowConfig copyWith({
    bool? enabled,
    int? rakaatCount,
    List<RakaatConfig>? rakaats,
    int? interAyahDelaySeconds,
    int? interSurahDelaySeconds,
    int? aminDelaySeconds,
    int? rakaatDelaySeconds,
    int? tasyahudDelaySeconds,
    PrayerTransitionMode? transitionMode,
    int? autoWakeGuardSeconds,
    bool? autoContinueNextRakaat,
    bool? dimScreenDuringPause,
    bool? showSajdahReminder,
    PrayerSlotKind? prayerSlot,
    bool? autoPaceSirriyah,
    int? sirrWordsPerMinute,
    bool? includeQunutSubuh,
    int? qunutDelaySeconds,
    bool? autoPauseOnSajdah,
    int? sajdahPauseSeconds,
    bool? imamTouchLock,
    bool? autoSearchMode,
  }) {
    return PrayerFlowConfig(
      enabled: enabled ?? this.enabled,
      rakaatCount: rakaatCount ?? this.rakaatCount,
      rakaats: rakaats ?? this.rakaats,
      interAyahDelaySeconds:
          interAyahDelaySeconds ?? this.interAyahDelaySeconds,
      interSurahDelaySeconds:
          interSurahDelaySeconds ?? this.interSurahDelaySeconds,
      aminDelaySeconds: aminDelaySeconds ?? this.aminDelaySeconds,
      rakaatDelaySeconds: rakaatDelaySeconds ?? this.rakaatDelaySeconds,
      tasyahudDelaySeconds: tasyahudDelaySeconds ?? this.tasyahudDelaySeconds,
      transitionMode: transitionMode ?? this.transitionMode,
      autoWakeGuardSeconds: autoWakeGuardSeconds ?? this.autoWakeGuardSeconds,
      autoContinueNextRakaat:
          autoContinueNextRakaat ?? this.autoContinueNextRakaat,
      dimScreenDuringPause: dimScreenDuringPause ?? this.dimScreenDuringPause,
      showSajdahReminder: showSajdahReminder ?? this.showSajdahReminder,
      prayerSlot: prayerSlot ?? this.prayerSlot,
      autoPaceSirriyah: autoPaceSirriyah ?? this.autoPaceSirriyah,
      sirrWordsPerMinute: sirrWordsPerMinute ?? this.sirrWordsPerMinute,
      includeQunutSubuh: includeQunutSubuh ?? this.includeQunutSubuh,
      qunutDelaySeconds: qunutDelaySeconds ?? this.qunutDelaySeconds,
      autoPauseOnSajdah: autoPauseOnSajdah ?? this.autoPauseOnSajdah,
      sajdahPauseSeconds: sajdahPauseSeconds ?? this.sajdahPauseSeconds,
      imamTouchLock: imamTouchLock ?? this.imamTouchLock,
      autoSearchMode: autoSearchMode ?? this.autoSearchMode,
    ).normalized();
  }

  Map<String, dynamic> toJson() => {
        'enabled': enabled,
        'rakaatCount': rakaatCount,
        'rakaats': rakaats.map((r) => r.toJson()).toList(),
        'interAyahDelaySeconds': interAyahDelaySeconds,
        'interSurahDelaySeconds': interSurahDelaySeconds,
        'aminDelaySeconds': aminDelaySeconds,
        'rakaatDelaySeconds': rakaatDelaySeconds,
        'tasyahudDelaySeconds': tasyahudDelaySeconds,
        'transitionMode': transitionMode.name,
        'autoWakeGuardSeconds': autoWakeGuardSeconds,
        'autoContinueNextRakaat': autoContinueNextRakaat,
        'dimScreenDuringPause': dimScreenDuringPause,
        'showSajdahReminder': showSajdahReminder,
        'prayerSlot': prayerSlot.name,
        'autoPaceSirriyah': autoPaceSirriyah,
        'sirrWordsPerMinute': sirrWordsPerMinute,
        'includeQunutSubuh': includeQunutSubuh,
        'qunutDelaySeconds': qunutDelaySeconds,
        'autoPauseOnSajdah': autoPauseOnSajdah,
        'sajdahPauseSeconds': sajdahPauseSeconds,
        'imamTouchLock': imamTouchLock,
        'autoSearchMode': autoSearchMode,
      };

  String toJsonString() => jsonEncode(toJson());

  factory PrayerFlowConfig.fromJson(Map<String, dynamic> json) {
    final rawList = json['rakaats'];
    final List<RakaatConfig> parsedRakaats = [];
    if (rawList is List) {
      for (final item in rawList) {
        if (item is Map<String, dynamic>) {
          parsedRakaats.add(RakaatConfig.fromJson(item));
        } else if (item is Map) {
          parsedRakaats.add(
            RakaatConfig.fromJson(Map<String, dynamic>.from(item)),
          );
        }
      }
    }
    final String? modeStr = json['transitionMode'] as String?;
    final PrayerTransitionMode mode = PrayerTransitionMode.values.firstWhere(
      (m) => m.name == modeStr,
      orElse: () => PrayerTransitionMode.timer,
    );
    final String? slotStr = json['prayerSlot'] as String?;
    final PrayerSlotKind slot = PrayerSlotKind.values.firstWhere(
      (s) => s.name == slotStr,
      orElse: () => PrayerSlotKind.custom,
    );

    return PrayerFlowConfig(
      enabled: (json['enabled'] as bool?) ?? false,
      rakaatCount: (json['rakaatCount'] as num?)?.toInt() ?? 2,
      rakaats: parsedRakaats,
      interAyahDelaySeconds:
          (json['interAyahDelaySeconds'] as num?)?.toInt() ?? 0,
      interSurahDelaySeconds:
          (json['interSurahDelaySeconds'] as num?)?.toInt() ??
              (json['aminDelaySeconds'] as num?)?.toInt() ??
              3,
      aminDelaySeconds: (json['aminDelaySeconds'] as num?)?.toInt() ?? 3,
      rakaatDelaySeconds: (json['rakaatDelaySeconds'] as num?)?.toInt() ?? 35,
      tasyahudDelaySeconds:
          (json['tasyahudDelaySeconds'] as num?)?.toInt() ?? 50,
      transitionMode: mode,
      autoWakeGuardSeconds:
          (json['autoWakeGuardSeconds'] as num?)?.toInt() ?? 12,
      autoContinueNextRakaat:
          (json['autoContinueNextRakaat'] as bool?) ?? false,
      dimScreenDuringPause: (json['dimScreenDuringPause'] as bool?) ?? true,
      showSajdahReminder: (json['showSajdahReminder'] as bool?) ?? true,
      prayerSlot: slot,
      autoPaceSirriyah: (json['autoPaceSirriyah'] as bool?) ?? false,
      sirrWordsPerMinute:
          (json['sirrWordsPerMinute'] as num?)?.toInt() ?? 75,
      includeQunutSubuh: (json['includeQunutSubuh'] as bool?) ?? false,
      qunutDelaySeconds:
          (json['qunutDelaySeconds'] as num?)?.toInt() ?? 22,
      autoPauseOnSajdah: (json['autoPauseOnSajdah'] as bool?) ?? true,
      sajdahPauseSeconds:
          (json['sajdahPauseSeconds'] as num?)?.toInt() ?? 12,
      imamTouchLock: (json['imamTouchLock'] as bool?) ?? false,
      autoSearchMode: (json['autoSearchMode'] as bool?) ?? false,
    ).normalized();
  }

  static PrayerFlowConfig? tryFromJsonString(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        return PrayerFlowConfig.fromJson(decoded);
      }
    } catch (_) {}
    return null;
  }
}

/// Named preset for Prayer Mode Rakaat Flow (either built-in or user-saved).
class PrayerFlowPreset {
  final String id;
  final String name;
  final PrayerFlowConfig config;
  final bool isBuiltIn;

  const PrayerFlowPreset({
    required this.id,
    required this.name,
    required this.config,
    this.isBuiltIn = false,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'config': config.toJson(),
      };

  factory PrayerFlowPreset.fromJson(Map<String, dynamic> json) {
    final cfgRaw = json['config'];
    final cfg = cfgRaw is Map<String, dynamic>
        ? PrayerFlowConfig.fromJson(cfgRaw)
        : (cfgRaw is Map
            ? PrayerFlowConfig.fromJson(Map<String, dynamic>.from(cfgRaw))
            : PrayerFlowConfig.defaultConfig());
    return PrayerFlowPreset(
      id: (json['id'] as String?) ??
          DateTime.now().millisecondsSinceEpoch.toString(),
      name: (json['name'] as String?) ?? 'Preset',
      config: cfg,
      isBuiltIn: false,
    );
  }
}

/// Utilities, built-in presets, Sajdah lookup, and Al-Fatihah Auto-Wake matcher.
abstract final class PrayerFlowHelper {
  /// Canonical Basmalah string shown above Ayah 1 of non-Fatihah/non-Taubah surahs.
  static const String basmalahText = 'بِسْمِ ٱللَّهِ ٱلرَّحْمَـٰنِ ٱلرَّحِيمِ';

  /// Canonical 15 Sajdah Tilawah ayahs in the Mushaf (surah:ayah).
  static const Set<String> sajdahAyahKeys = {
    '7:206',
    '13:15',
    '16:50',
    '17:109',
    '19:58',
    '22:18',
    '22:77',
    '25:60',
    '27:26',
    '32:15',
    '38:24',
    '41:38',
    '53:62',
    '84:21',
    '96:19',
  };

  static bool isSajdahAyah(int surah, int ayah) =>
      sajdahAyahKeys.contains('$surah:$ayah');

  /// Computes the next contiguous ayah range after [prev] with the same span.
  /// Automatically rolls over to the next surah if [prev.endAyah] is the last ayah.
  static RakaatConfig computeNextContinuation(RakaatConfig prev) {
    final p = prev.normalized();
    final int span = (p.endAyah - p.startAyah + 1).clamp(1, 286);
    final int currentMax = QuranMetadata.getAyahCount(p.surahNumber);

    int nextSurah = p.surahNumber;
    int nextStart = p.endAyah + 1;
    if (nextStart > currentMax) {
      if (nextSurah < QuranMetadata.maxSurah) {
        nextSurah += 1;
        nextStart = 1;
      } else {
        nextStart = 1;
      }
    }
    final int nextMax = QuranMetadata.getAyahCount(nextSurah);
    final int nextEnd = (nextStart + span - 1).clamp(nextStart, nextMax);

    return RakaatConfig(
      includeFatihah: true,
      hasSurah: true,
      surahNumber: nextSurah,
      startAyah: nextStart,
      endAyah: nextEnd,
      showBasmalah: p.showBasmalah,
    ).normalized();
  }

  /// Built-in prayer presets for quick Imam selection (all 5 Fardhu + Tarawih).
  static List<PrayerFlowPreset> builtInPresets({required bool isIndonesian}) {
    return [
      PrayerFlowPreset(
        id: 'builtin_subuh',
        name: isIndonesian ? 'Subuh (2R • Jahr)' : 'Fajr (2R • Jahr)',
        isBuiltIn: true,
        config: const PrayerFlowConfig(
          enabled: true,
          prayerSlot: PrayerSlotKind.subuh,
          rakaatCount: 2,
          rakaats: [
            RakaatConfig(
              surahNumber: 87, // Al-A'la
              startAyah: 1,
              endAyah: 19,
            ),
            RakaatConfig(
              surahNumber: 88, // Al-Ghasyiyah
              startAyah: 1,
              endAyah: 26,
            ),
          ],
          aminDelaySeconds: 3,
          rakaatDelaySeconds: 40,
        ),
      ),
      PrayerFlowPreset(
        id: 'builtin_subuh_jumat',
        name: isIndonesian ? 'Subuh Jumat (2R)' : 'Friday Fajr (2R)',
        isBuiltIn: true,
        config: const PrayerFlowConfig(
          enabled: true,
          prayerSlot: PrayerSlotKind.subuh,
          rakaatCount: 2,
          rakaats: [
            RakaatConfig(
              surahNumber: 32, // As-Sajdah
              startAyah: 1,
              endAyah: 30,
            ),
            RakaatConfig(
              surahNumber: 76, // Al-Insan
              startAyah: 1,
              endAyah: 31,
            ),
          ],
          aminDelaySeconds: 3,
          rakaatDelaySeconds: 45,
          showSajdahReminder: true,
          autoPauseOnSajdah: true,
        ),
      ),
      PrayerFlowPreset(
        id: 'builtin_dzuhur',
        name: isIndonesian ? 'Dzuhur (4R • Sirr)' : 'Dhuhr (4R • Sirr)',
        isBuiltIn: true,
        config: const PrayerFlowConfig(
          enabled: true,
          prayerSlot: PrayerSlotKind.dzuhur,
          rakaatCount: 4,
          rakaats: [
            RakaatConfig(
              surahNumber: 103, // Al-Asr
              startAyah: 1,
              endAyah: 3,
            ),
            RakaatConfig(
              surahNumber: 108, // Al-Kautsar
              startAyah: 1,
              endAyah: 3,
            ),
            RakaatConfig(
              includeFatihah: true,
              hasSurah: false,
              surahNumber: 112,
              startAyah: 1,
              endAyah: 4,
            ),
            RakaatConfig(
              includeFatihah: true,
              hasSurah: false,
              surahNumber: 112,
              startAyah: 1,
              endAyah: 4,
            ),
          ],
          aminDelaySeconds: 2,
          rakaatDelaySeconds: 35,
          tasyahudDelaySeconds: 50,
          autoPaceSirriyah: false,
        ),
      ),
      PrayerFlowPreset(
        id: 'builtin_ashar',
        name: isIndonesian ? 'Ashar (4R • Sirr)' : 'Asr (4R • Sirr)',
        isBuiltIn: true,
        config: const PrayerFlowConfig(
          enabled: true,
          prayerSlot: PrayerSlotKind.ashar,
          rakaatCount: 4,
          rakaats: [
            RakaatConfig(
              surahNumber: 109, // Al-Kafirun
              startAyah: 1,
              endAyah: 6,
            ),
            RakaatConfig(
              surahNumber: 112, // Al-Ikhlas
              startAyah: 1,
              endAyah: 4,
            ),
            RakaatConfig(
              includeFatihah: true,
              hasSurah: false,
              surahNumber: 112,
              startAyah: 1,
              endAyah: 4,
            ),
            RakaatConfig(
              includeFatihah: true,
              hasSurah: false,
              surahNumber: 112,
              startAyah: 1,
              endAyah: 4,
            ),
          ],
          aminDelaySeconds: 2,
          rakaatDelaySeconds: 35,
          tasyahudDelaySeconds: 50,
          autoPaceSirriyah: false,
        ),
      ),
      PrayerFlowPreset(
        id: 'builtin_maghrib',
        name: isIndonesian ? 'Maghrib (3R)' : 'Maghrib (3R)',
        isBuiltIn: true,
        config: const PrayerFlowConfig(
          enabled: true,
          prayerSlot: PrayerSlotKind.maghrib,
          rakaatCount: 3,
          rakaats: [
            RakaatConfig(
              surahNumber: 95, // At-Tin
              startAyah: 1,
              endAyah: 8,
            ),
            RakaatConfig(
              surahNumber: 112, // Al-Ikhlas
              startAyah: 1,
              endAyah: 4,
            ),
            RakaatConfig(
              includeFatihah: true,
              hasSurah: false,
              surahNumber: 112,
              startAyah: 1,
              endAyah: 4,
            ),
          ],
          aminDelaySeconds: 3,
          rakaatDelaySeconds: 35,
          tasyahudDelaySeconds: 50,
          autoPaceSirriyah: false,
        ),
      ),
      PrayerFlowPreset(
        id: 'builtin_isya',
        name: isIndonesian ? 'Isya (4R)' : 'Isha (4R)',
        isBuiltIn: true,
        config: const PrayerFlowConfig(
          enabled: true,
          prayerSlot: PrayerSlotKind.isya,
          rakaatCount: 4,
          rakaats: [
            RakaatConfig(
              surahNumber: 91, // Asy-Syams
              startAyah: 1,
              endAyah: 15,
            ),
            RakaatConfig(
              surahNumber: 92, // Al-Lail
              startAyah: 1,
              endAyah: 21,
            ),
            RakaatConfig(
              includeFatihah: true,
              hasSurah: false,
              surahNumber: 112,
              startAyah: 1,
              endAyah: 4,
            ),
            RakaatConfig(
              includeFatihah: true,
              hasSurah: false,
              surahNumber: 112,
              startAyah: 1,
              endAyah: 4,
            ),
          ],
          aminDelaySeconds: 3,
          rakaatDelaySeconds: 35,
          tasyahudDelaySeconds: 50,
          autoPaceSirriyah: false,
        ),
      ),
      PrayerFlowPreset(
        id: 'builtin_tarawih',
        name: isIndonesian ? 'Tarawih Sambung (2R)' : 'Tarawih Continuous (2R)',
        isBuiltIn: true,
        config: const PrayerFlowConfig(
          enabled: true,
          prayerSlot: PrayerSlotKind.sunnah,
          rakaatCount: 2,
          rakaats: [
            RakaatConfig(
              surahNumber: 2, // Al-Baqarah
              startAyah: 1,
              endAyah: 10,
            ),
            RakaatConfig(
              surahNumber: 2, // Al-Baqarah
              startAyah: 11,
              endAyah: 20,
            ),
          ],
          aminDelaySeconds: 3,
          rakaatDelaySeconds: 30,
          autoContinueNextRakaat: true,
        ),
      ),
    ];
  }

  static final RegExp _arabicDiacritics = RegExp(
    r'[\u0610-\u061A\u064B-\u065F\u0670\u06D6-\u06ED\u0640]',
  );

  /// Normalizes Arabic ASR text for resilient keyword matching.
  static String _normalizeArabic(String input) {
    return input
        .replaceAll(_arabicDiacritics, '')
        .replaceAll(RegExp(r'[أإآٱ]'), 'ا')
        .replaceAll('ة', 'ه')
        .replaceAll('ى', 'ي')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  /// Returns true if the recognized speech during an Auto-Wake pause matches
  /// the opening of Al-Fatihah (Basmalah / Alhamdulillah) while ignoring
  /// standard ruku'/sujud dhikr (Takbir, Tasbih, Tasmi').
  static bool matchesFatihahOpening(String rawArabic) {
    final String norm = _normalizeArabic(rawArabic);
    if (norm.length < 3) return false;

    // Ignore common ruku'/sujud/standing dhikr phrases
    const ignoredDhikr = [
      'اكبر',
      'سبحان',
      'سمع الله',
      'لمن حمده',
      'ولك الحمد',
      'ربنا ولك',
      'اغفر لي',
    ];
    for (final phrase in ignoredDhikr) {
      if (norm.contains(phrase)) {
        // Still allow if the transcript clearly moved on into Al-Fatihah
        final bool hasFatihahAfter = norm.contains('بسم الله') ||
            norm.contains('الحمد لله') ||
            norm.contains('رب العالمين') ||
            norm.contains('الرحمن الرحيم');
        if (!hasFatihahAfter) return false;
      }
    }

    const fatihahTriggers = [
      'بسم الله',
      'بسم',
      'الرحمن الرحيم',
      'الحمد لله',
      'الحمدلله',
      'رب العالمين',
      'العالمين',
      'مالك يوم',
    ];
    for (final trigger in fatihahTriggers) {
      if (norm.contains(trigger)) {
        return true;
      }
    }
    return false;
  }
}
