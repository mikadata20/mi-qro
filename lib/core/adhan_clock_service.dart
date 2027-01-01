import 'dart:async';
import 'dart:convert';
import 'dart:io' as io;

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:just_audio/just_audio.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'prayer_flow_models.dart';
import 'prayer_schedule_service.dart';

/// Display mode of the Mi-Pray Smart Adhan Clock.
enum AdhanClockStyle {
  astrolabeAnalog,
  khatDigital,
}

/// Original procedural Mi-Pray architectural sky themes (100% custom vector art).
enum AdhanSceneTheme {
  cakrawalaHaram,
  kubahZamrud,
  mihrabAndalus,
  malamHemat;

  String label({required bool isId}) {
    switch (this) {
      case AdhanSceneTheme.cakrawalaHaram:
        return isId ? 'Cakrawala Haram' : 'Haram Horizon';
      case AdhanSceneTheme.kubahZamrud:
        return isId ? 'Kubah Zamrud' : 'Emerald Dome';
      case AdhanSceneTheme.mihrabAndalus:
        return isId ? 'Mihrab Andalus' : 'Andalus Mihrab';
      case AdhanSceneTheme.malamHemat:
        return isId ? 'Malam AMOLED' : 'AMOLED Night';
    }
  }
}

/// Per-prayer Adhan alert mode.
enum AdhanAlertMode {
  fullAdhan,
  shortTakbir,
  silent;

  AdhanAlertMode next() {
    switch (this) {
      case AdhanAlertMode.fullAdhan:
        return AdhanAlertMode.shortTakbir;
      case AdhanAlertMode.shortTakbir:
        return AdhanAlertMode.silent;
      case AdhanAlertMode.silent:
        return AdhanAlertMode.fullAdhan;
    }
  }

  String label({required bool isId}) {
    switch (this) {
      case AdhanAlertMode.fullAdhan:
        return isId ? 'Adzan Penuh' : 'Full Adhan';
      case AdhanAlertMode.shortTakbir:
        return isId ? 'Takbir Offline' : 'Offline Takbir';
      case AdhanAlertMode.silent:
        return isId ? 'Senyap' : 'Silent';
    }
  }
}

/// Muadzin preset metadata (verified direct MP3 streams + 100% offline fallback).
@immutable
class AdhanMuadzinPreset {
  final String id;
  final String nameId;
  final String nameEn;
  final String origin;
  final String? audioUrl;
  final String? fajrAudioUrl;
  final bool isOfflineBuiltIn;

  const AdhanMuadzinPreset({
    required this.id,
    required this.nameId,
    required this.nameEn,
    required this.origin,
    this.audioUrl,
    this.fajrAudioUrl,
    this.isOfflineBuiltIn = false,
  });

  String name({required bool isId}) => isId ? nameId : nameEn;

  static const List<AdhanMuadzinPreset> catalog = <AdhanMuadzinPreset>[
    AdhanMuadzinPreset(
      id: 'mishary_one',
      nameId: 'Syaikh Mishary Rashid Alafasy',
      nameEn: 'Sheikh Mishary Rashid Alafasy',
      origin: 'Kuwait • Merdu & Jernih',
      audioUrl: 'https://cdn.aladhan.com/audio/adhans/a4.mp3',
      fajrAudioUrl: 'https://cdn.aladhan.com/audio/adhans/a9.mp3',
    ),
    AdhanMuadzinPreset(
      id: 'mansour_zahrani',
      nameId: 'Syaikh Mansour Al-Zahrani',
      nameEn: 'Sheikh Mansour Al-Zahrani',
      origin: 'Arab Saudi • Khusyuk',
      audioUrl: 'https://cdn.aladhan.com/audio/adhans/a11-mansour-al-zahrani.mp3',
      fajrAudioUrl: 'https://cdn.aladhan.com/audio/adhans/a9.mp3',
    ),
    AdhanMuadzinPreset(
      id: 'ahmad_nafees',
      nameId: 'Syaikh Ahmad Al-Nafees',
      nameEn: 'Sheikh Ahmad Al-Nafees',
      origin: 'Kuwait • Syahdu',
      audioUrl: 'https://cdn.aladhan.com/audio/adhans/a1.mp3',
      fajrAudioUrl: 'https://cdn.aladhan.com/audio/adhans/a9.mp3',
    ),
    AdhanMuadzinPreset(
      id: 'mustafa_ozcan',
      nameId: 'Hafiz Mustafa Özcan',
      nameEn: 'Hafiz Mustafa Ozcan',
      origin: 'Turki • Maqam Utsmani',
      audioUrl: 'https://cdn.aladhan.com/audio/adhans/a2.mp3',
      fajrAudioUrl: 'https://cdn.aladhan.com/audio/adhans/a9.mp3',
    ),
    AdhanMuadzinPreset(
      id: 'makkah_classic',
      nameId: 'Adzan Makkah Klasik',
      nameEn: 'Classic Makkah Adhan',
      origin: 'Masjidil Haram',
      audioUrl: 'https://www.islamcan.com/audio/adhan/azan1.mp3',
      fajrAudioUrl: 'https://cdn.aladhan.com/audio/adhans/a9.mp3',
    ),
    AdhanMuadzinPreset(
      id: 'offline_takbir',
      nameId: 'Takbir Qari Offline (Tanpa Internet)',
      nameEn: 'Offline Qari Takbir (No Internet)',
      origin: 'Syaikh Hamad Al-Durayhim • 100% Offline',
      isOfflineBuiltIn: true,
    ),
  ];

  static AdhanMuadzinPreset byId(String id) {
    for (final m in catalog) {
      if (m.id == id) return m;
    }
    return catalog.first;
  }
}

/// Lafadz Adzan + Sunnah Reply line for interactive display while Adhan sounds.
@immutable
class AdhanCallPhrase {
  final String arabic;
  final String latin;
  final String replyArabic;
  final String replyLatin;
  final bool fajrOnly;

  const AdhanCallPhrase({
    required this.arabic,
    required this.latin,
    required this.replyArabic,
    required this.replyLatin,
    this.fajrOnly = false,
  });

  static List<AdhanCallPhrase> phrasesFor(PrayerSlotKind slot) {
    return <AdhanCallPhrase>[
      const AdhanCallPhrase(
        arabic: 'اللَّهُ أَكْبَرُ ، اللَّهُ أَكْبَرُ',
        latin: 'Allahu Akbar, Allahu Akbar (2×)',
        replyArabic: 'اللَّهُ أَكْبَرُ ، اللَّهُ أَكْبَرُ',
        replyLatin: 'Allahu Akbar, Allahu Akbar',
      ),
      const AdhanCallPhrase(
        arabic: 'أَشْهَدُ أَنْ لَا إِلَٰهَ إِلَّا اللَّهُ',
        latin: 'Asyhadu an laa ilaaha illallah (2×)',
        replyArabic: 'أَشْهَدُ أَنْ لَا إِلَٰهَ إِلَّا اللَّهُ',
        replyLatin: 'Asyhadu an laa ilaaha illallah',
      ),
      const AdhanCallPhrase(
        arabic: 'أَشْهَدُ أَنَّ مُحَمَّدًا رَسُولُ اللَّهِ',
        latin: 'Asyhadu anna Muhammadar Rasulullah (2×)',
        replyArabic: 'أَشْهَدُ أَنَّ مُحَمَّدًا رَسُولُ اللَّهِ',
        replyLatin: 'Asyhadu anna Muhammadar Rasulullah',
      ),
      const AdhanCallPhrase(
        arabic: 'حَيَّ عَلَى الصَّلَاةِ',
        latin: "Hayya 'alash-shalah (2×)",
        replyArabic: 'لَا حَوْلَ وَلَا قُوَّةَ إِلَّا بِاللَّهِ',
        replyLatin: 'Laa haula wa laa quwwata illa billah',
      ),
      const AdhanCallPhrase(
        arabic: 'حَيَّ عَلَى الْفَلَاحِ',
        latin: "Hayya 'alal-falah (2×)",
        replyArabic: 'لَا حَوْلَ وَلَا قُوَّةَ إِلَّا بِاللَّهِ',
        replyLatin: 'Laa haula wa laa quwwata illa billah',
      ),
      if (slot == PrayerSlotKind.subuh)
        const AdhanCallPhrase(
          arabic: 'الصَّلَاةُ خَيْرٌ مِنَ النَّوْمِ',
          latin: 'Ash-shalatu khairum minan-naum (2×)',
          replyArabic: 'صَدَقْتَ وَبَرَرْتَ',
          replyLatin: 'Shadaqta wa bararta',
          fajrOnly: true,
        ),
      const AdhanCallPhrase(
        arabic: 'اللَّهُ أَكْبَرُ ، اللَّهُ أَكْبَرُ',
        latin: 'Allahu Akbar, Allahu Akbar',
        replyArabic: 'اللَّهُ أَكْبَرُ ، اللَّهُ أَكْبَرُ',
        replyLatin: 'Allahu Akbar, Allahu Akbar',
      ),
      const AdhanCallPhrase(
        arabic: 'لَا إِلَٰهَ إِلَّا اللَّهُ',
        latin: 'Laa ilaaha illallah',
        replyArabic: 'لَا إِلَٰهَ إِلَّا اللَّهُ',
        replyLatin: 'Laa ilaaha illallah',
      ),
    ];
  }

  static const String afterAdhanDuaArabic =
      'اللَّهُمَّ رَبَّ هَٰذِهِ الدَّعْوَةِ التَّامَّةِ، وَالصَّلَاةِ الْقَائِمَةِ، '
      'آتِ مُحَمَّدًا الْوَسِيلَةَ وَالْفَضِيلَةَ، وَابْعَثْهُ مَقَامًا مَحْمُودًا الَّذِي وَعَدْتَهُ';

  static const String afterAdhanDuaLatin =
      'Allahumma rabba hadzihid-da\'watit-tammah, wash-shalatil-qa\'imah, '
      'ati Muhammadanil-wasilata wal-fadhilah, wab\'atshu maqaman mahmudanil-ladzi wa\'adtah.';

  static const String afterAdhanDuaTranslationId =
      'Ya Allah, Tuhan pemilik panggilan yang sempurna ini dan sholat yang akan ditegakkan, '
      'berikanlah kepada Nabi Muhammad al-wasilah dan keutamaan, serta bangkitkanlah beliau pada kedudukan terpuji yang telah Engkau janjikan.';

  static const String afterAdhanDuaTranslationEn =
      'O Allah, Lord of this perfect call and established prayer, grant Muhammad the intercession and favor, '
      'and raise him to the honored station You have promised him.';
}

/// Optional lightweight ambient weather snapshot (gracefully omitted offline).
@immutable
class AdhanWeatherInfo {
  final double tempC;
  final int weatherCode;
  final String cityId;
  final DateTime fetchedAt;

  const AdhanWeatherInfo({
    required this.tempC,
    required this.weatherCode,
    required this.cityId,
    required this.fetchedAt,
  });

  bool get isFresh =>
      DateTime.now().difference(fetchedAt) < const Duration(minutes: 30);

  String conditionLabel({required bool isId}) {
    if (weatherCode == 0) return isId ? 'Cerah' : 'Clear';
    if (weatherCode <= 3) return isId ? 'Berawan' : 'Cloudy';
    if (weatherCode == 45 || weatherCode == 48) return isId ? 'Berkabut' : 'Foggy';
    if (weatherCode >= 51 && weatherCode <= 67) return isId ? 'Hujan' : 'Rain';
    if (weatherCode >= 80 && weatherCode <= 82) return isId ? 'Hujan Ringan' : 'Showers';
    if (weatherCode >= 95) return isId ? 'Badai Petir' : 'Thunder';
    return isId ? 'Cerah Berawan' : 'Partly Cloudy';
  }
}

/// Persistent preferences for the Mi-Pray Smart Adhan Clock.
@immutable
class AdhanClockSettings {
  final AdhanClockStyle clockStyle;
  final AdhanSceneTheme sceneTheme;
  final String muadzinId;
  final bool use24Hour;
  final bool arabicNumerals;
  final int hijriDayOffset;
  final int iqomahMinutes;
  final bool autoPlayAdhan;
  final Map<PrayerSlotKind, AdhanAlertMode> slotAlerts;

  const AdhanClockSettings({
    this.clockStyle = AdhanClockStyle.astrolabeAnalog,
    this.sceneTheme = AdhanSceneTheme.cakrawalaHaram,
    this.muadzinId = 'mishary_one',
    this.use24Hour = true,
    this.arabicNumerals = false,
    this.hijriDayOffset = 0,
    this.iqomahMinutes = 10,
    this.autoPlayAdhan = true,
    this.slotAlerts = const <PrayerSlotKind, AdhanAlertMode>{
      PrayerSlotKind.subuh: AdhanAlertMode.fullAdhan,
      PrayerSlotKind.dzuhur: AdhanAlertMode.fullAdhan,
      PrayerSlotKind.ashar: AdhanAlertMode.fullAdhan,
      PrayerSlotKind.maghrib: AdhanAlertMode.fullAdhan,
      PrayerSlotKind.isya: AdhanAlertMode.fullAdhan,
    },
  });

  AdhanAlertMode alertFor(PrayerSlotKind slot) =>
      slotAlerts[slot] ?? AdhanAlertMode.fullAdhan;

  AdhanMuadzinPreset get muadzin => AdhanMuadzinPreset.byId(muadzinId);

  AdhanClockSettings copyWith({
    AdhanClockStyle? clockStyle,
    AdhanSceneTheme? sceneTheme,
    String? muadzinId,
    bool? use24Hour,
    bool? arabicNumerals,
    int? hijriDayOffset,
    int? iqomahMinutes,
    bool? autoPlayAdhan,
    Map<PrayerSlotKind, AdhanAlertMode>? slotAlerts,
  }) {
    return AdhanClockSettings(
      clockStyle: clockStyle ?? this.clockStyle,
      sceneTheme: sceneTheme ?? this.sceneTheme,
      muadzinId: muadzinId ?? this.muadzinId,
      use24Hour: use24Hour ?? this.use24Hour,
      arabicNumerals: arabicNumerals ?? this.arabicNumerals,
      hijriDayOffset: (hijriDayOffset ?? this.hijriDayOffset).clamp(-2, 2),
      iqomahMinutes: (iqomahMinutes ?? this.iqomahMinutes).clamp(1, 30),
      autoPlayAdhan: autoPlayAdhan ?? this.autoPlayAdhan,
      slotAlerts: slotAlerts ?? this.slotAlerts,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'clockStyle': clockStyle.name,
        'sceneTheme': sceneTheme.name,
        'muadzinId': muadzinId,
        'use24Hour': use24Hour,
        'arabicNumerals': arabicNumerals,
        'hijriDayOffset': hijriDayOffset,
        'iqomahMinutes': iqomahMinutes,
        'autoPlayAdhan': autoPlayAdhan,
        'slotAlerts': slotAlerts.map((k, v) => MapEntry(k.name, v.name)),
      };

  static AdhanClockSettings fromJson(Map<String, dynamic> json) {
    AdhanClockStyle style = AdhanClockStyle.astrolabeAnalog;
    for (final s in AdhanClockStyle.values) {
      if (s.name == json['clockStyle']) style = s;
    }
    AdhanSceneTheme theme = AdhanSceneTheme.cakrawalaHaram;
    for (final t in AdhanSceneTheme.values) {
      if (t.name == json['sceneTheme']) theme = t;
    }
    final Map<PrayerSlotKind, AdhanAlertMode> alerts =
        <PrayerSlotKind, AdhanAlertMode>{
      PrayerSlotKind.subuh: AdhanAlertMode.fullAdhan,
      PrayerSlotKind.dzuhur: AdhanAlertMode.fullAdhan,
      PrayerSlotKind.ashar: AdhanAlertMode.fullAdhan,
      PrayerSlotKind.maghrib: AdhanAlertMode.fullAdhan,
      PrayerSlotKind.isya: AdhanAlertMode.fullAdhan,
    };
    final rawAlerts = json['slotAlerts'];
    if (rawAlerts is Map) {
      for (final slot in const [
        PrayerSlotKind.subuh,
        PrayerSlotKind.dzuhur,
        PrayerSlotKind.ashar,
        PrayerSlotKind.maghrib,
        PrayerSlotKind.isya,
      ]) {
        final modeName = rawAlerts[slot.name];
        for (final m in AdhanAlertMode.values) {
          if (m.name == modeName) {
            alerts[slot] = m;
          }
        }
      }
    }
    return AdhanClockSettings(
      clockStyle: style,
      sceneTheme: theme,
      muadzinId: (json['muadzinId'] as String?) ?? 'mishary_one',
      use24Hour: (json['use24Hour'] as bool?) ?? true,
      arabicNumerals: (json['arabicNumerals'] as bool?) ?? false,
      hijriDayOffset: ((json['hijriDayOffset'] as num?)?.toInt() ?? 0).clamp(-2, 2),
      iqomahMinutes: ((json['iqomahMinutes'] as num?)?.toInt() ?? 10).clamp(1, 30),
      autoPlayAdhan: (json['autoPlayAdhan'] as bool?) ?? true,
      slotAlerts: alerts,
    );
  }
}

/// Live Adhan playback state exposed to the Smart Adhan Clock UI.
@immutable
class AdhanPlaybackState {
  final bool isPlaying;
  final bool isLoading;
  final PrayerSlotKind? activeSlot;
  final String muadzinLabel;
  final bool isOfflineFallback;
  final bool isTestMode;
  final Duration position;
  final Duration duration;

  const AdhanPlaybackState({
    this.isPlaying = false,
    this.isLoading = false,
    this.activeSlot,
    this.muadzinLabel = '',
    this.isOfflineFallback = false,
    this.isTestMode = false,
    this.position = Duration.zero,
    this.duration = Duration.zero,
  });

  static const AdhanPlaybackState idle = AdhanPlaybackState();

  double get progress {
    if (duration.inMilliseconds <= 0) return 0.0;
    return (position.inMilliseconds / duration.inMilliseconds).clamp(0.0, 1.0);
  }

  AdhanPlaybackState copyWith({
    bool? isPlaying,
    bool? isLoading,
    PrayerSlotKind? activeSlot,
    bool clearSlot = false,
    String? muadzinLabel,
    bool? isOfflineFallback,
    bool? isTestMode,
    Duration? position,
    Duration? duration,
  }) {
    return AdhanPlaybackState(
      isPlaying: isPlaying ?? this.isPlaying,
      isLoading: isLoading ?? this.isLoading,
      activeSlot: clearSlot ? null : (activeSlot ?? this.activeSlot),
      muadzinLabel: muadzinLabel ?? this.muadzinLabel,
      isOfflineFallback: isOfflineFallback ?? this.isOfflineFallback,
      isTestMode: isTestMode ?? this.isTestMode,
      position: position ?? this.position,
      duration: duration ?? this.duration,
    );
  }
}

/// Singleton service managing Smart Adhan Clock preferences, Muadzin audio
/// playback (with transparent local caching + 100% offline Qari Takbir
/// fallback), and optional lightweight ambient temperature lookup.
class AdhanClockService {
  AdhanClockService._();
  static final AdhanClockService instance = AdhanClockService._();

  static const String _prefKey = 'mipray_adhan_clock_settings_v1';
  static const String _offlineTakbirAsset = 'assets/audio/dzikir/allahu_akbar.wav';

  final ValueNotifier<AdhanClockSettings> settingsNotifier =
      ValueNotifier<AdhanClockSettings>(const AdhanClockSettings());
  final ValueNotifier<AdhanPlaybackState> playbackNotifier =
      ValueNotifier<AdhanPlaybackState>(AdhanPlaybackState.idle);
  final ValueNotifier<AdhanWeatherInfo?> weatherNotifier =
      ValueNotifier<AdhanWeatherInfo?>(null);

  bool _loaded = false;
  AudioPlayer? _player;
  StreamSubscription<Duration>? _posSub;
  StreamSubscription<Duration?>? _durSub;
  StreamSubscription<PlayerState>? _stateSub;
  int _playEpoch = 0;

  /// Tracks already-triggered prayer slots (`YYYY-MM-DD:slotName`) so auto-Adhan
  /// triggers at most once per prayer slot per day.
  final Set<String> _triggeredSlotKeys = <String>{};

  Future<void> ensureLoaded() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_prefKey);
      if (raw != null && raw.isNotEmpty) {
        final map = jsonDecode(raw);
        if (map is Map<String, dynamic>) {
          settingsNotifier.value = AdhanClockSettings.fromJson(map);
        }
      }
    } catch (_) {}
  }

  Future<void> updateSettings(AdhanClockSettings next) async {
    settingsNotifier.value = next;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefKey, jsonEncode(next.toJson()));
    } catch (_) {}
  }

  Future<void> cycleSlotAlert(PrayerSlotKind slot) async {
    if (!slot.isFiveDailyFardhu) return;
    final current = settingsNotifier.value;
    final map = Map<PrayerSlotKind, AdhanAlertMode>.from(current.slotAlerts);
    map[slot] = current.alertFor(slot).next();
    await updateSettings(current.copyWith(slotAlerts: map));
  }

  /// Checks whether [now] has just entered an enabled prayer slot (within a
  /// 45-second window of the scheduled minute) and returns the slot to trigger
  /// once per day, or `null` if no trigger should fire.
  PrayerSlotKind? checkAutoTriggerSlot(
    PrayerScheduleSnapshot snap,
    DateTime now,
  ) {
    final cfg = settingsNotifier.value;
    if (!cfg.autoPlayAdhan) return null;
    final datePrefix =
        '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';

    for (final slot in const [
      PrayerSlotKind.subuh,
      PrayerSlotKind.dzuhur,
      PrayerSlotKind.ashar,
      PrayerSlotKind.maghrib,
      PrayerSlotKind.isya,
    ]) {
      if (cfg.alertFor(slot) == AdhanAlertMode.silent) continue;
      final DateTime target = snap.timeForSlot(slot);
      final int diffSec = now.difference(target).inSeconds;
      if (diffSec >= 0 && diffSec <= 45) {
        final key = '$datePrefix:${slot.name}';
        if (_triggeredSlotKeys.add(key)) {
          return slot;
        }
      }
    }
    return null;
  }

  AudioPlayer _ensurePlayer() {
    final existing = _player;
    if (existing != null) return existing;
    final player = AudioPlayer();
    _player = player;
    _posSub = player.positionStream.listen((pos) {
      final st = playbackNotifier.value;
      if (st.isPlaying || st.isLoading) {
        playbackNotifier.value = st.copyWith(position: pos);
      }
    });
    _durSub = player.durationStream.listen((dur) {
      final st = playbackNotifier.value;
      if (dur != null && (st.isPlaying || st.isLoading)) {
        playbackNotifier.value = st.copyWith(duration: dur);
      }
    });
    _stateSub = player.playerStateStream.listen((ps) {
      if (ps.processingState == ProcessingState.completed) {
        if (playbackNotifier.value.isPlaying) {
          playbackNotifier.value = AdhanPlaybackState.idle;
        }
      }
    });
    return player;
  }

  /// Plays Adhan for [slot]. Uses local cached MP3 or streams verified CDN
  /// Muadzin MP3; falls back seamlessly to bundled 100% offline Qari Takbir
  /// (`assets/audio/dzikir/allahu_akbar.wav` × 2) if offline or if mode is
  /// [AdhanAlertMode.shortTakbir].
  Future<void> playAdhan({
    required PrayerSlotKind slot,
    bool isTest = false,
    String? overrideMuadzinId,
    bool isId = true,
  }) async {
    final int epoch = ++_playEpoch;
    final cfg = settingsNotifier.value;
    final AdhanAlertMode mode =
        isTest ? AdhanAlertMode.fullAdhan : cfg.alertFor(slot);
    if (!isTest && mode == AdhanAlertMode.silent) return;

    final muadzin =
        AdhanMuadzinPreset.byId(overrideMuadzinId ?? cfg.muadzinId);
    final bool forceOfflineTakbir =
        mode == AdhanAlertMode.shortTakbir || muadzin.isOfflineBuiltIn;

    playbackNotifier.value = AdhanPlaybackState(
      isPlaying: false,
      isLoading: true,
      activeSlot: slot,
      muadzinLabel: forceOfflineTakbir
          ? (isId ? 'Takbir Qari Offline' : 'Offline Qari Takbir')
          : muadzin.name(isId: isId),
      isOfflineFallback: forceOfflineTakbir,
      isTestMode: isTest,
    );

    final player = _ensurePlayer();
    try {
      await player.stop();
    } catch (_) {}
    if (epoch != _playEpoch) return;

    if (!forceOfflineTakbir) {
      final String? url = (slot == PrayerSlotKind.subuh &&
              muadzin.fajrAudioUrl != null &&
              muadzin.fajrAudioUrl!.isNotEmpty)
          ? muadzin.fajrAudioUrl
          : muadzin.audioUrl;

      if (url != null && url.isNotEmpty) {
        final bool played = await _tryPlayUrlOrCached(
          player: player,
          url: url,
          cacheKey: '${muadzin.id}_${slot == PrayerSlotKind.subuh ? 'fajr' : 'std'}',
          epoch: epoch,
        );
        if (played) {
          if (epoch != _playEpoch) return;
          playbackNotifier.value = playbackNotifier.value.copyWith(
            isPlaying: true,
            isLoading: false,
            isOfflineFallback: false,
          );
          return;
        }
      }
    }

    // Guaranteed 100% offline Qari Takbir fallback (2× authentic Allahu Akbar)
    if (epoch != _playEpoch) return;
    await _playOfflineTakbirSequence(
      player: player,
      slot: slot,
      epoch: epoch,
      isTest: isTest,
      isId: isId,
    );
  }

  Future<bool> _tryPlayUrlOrCached({
    required AudioPlayer player,
    required String url,
    required String cacheKey,
    required int epoch,
  }) async {
    try {
      if (!kIsWeb) {
        final file = await _getCacheFile(cacheKey);
        if (file != null && await file.exists() && await file.length() > 8000) {
          await player.setFilePath(file.path);
          if (epoch != _playEpoch) return false;
          unawaited(player.play());
          return true;
        }
        // Stream directly while opportunistically caching in background
        await player.setUrl(url).timeout(const Duration(seconds: 7));
        if (epoch != _playEpoch) return false;
        unawaited(player.play());
        if (file != null) {
          unawaited(_cacheUrlToFile(url, file));
        }
        return true;
      } else {
        await player.setUrl(url).timeout(const Duration(seconds: 7));
        if (epoch != _playEpoch) return false;
        unawaited(player.play());
        return true;
      }
    } catch (_) {
      return false;
    }
  }

  Future<io.File?> _getCacheFile(String key) async {
    try {
      final dir = await getApplicationSupportDirectory();
      final cacheDir = io.Directory('${dir.path}${io.Platform.pathSeparator}adhan_cache');
      if (!await cacheDir.exists()) {
        await cacheDir.create(recursive: true);
      }
      return io.File('${cacheDir.path}${io.Platform.pathSeparator}$key.mp3');
    } catch (_) {
      return null;
    }
  }

  Future<void> _cacheUrlToFile(String url, io.File target) async {
    try {
      final resp = await http
          .get(Uri.parse(url))
          .timeout(const Duration(seconds: 20));
      if (resp.statusCode == 200 && resp.bodyBytes.length > 8000) {
        await target.writeAsBytes(resp.bodyBytes, flush: true);
      }
    } catch (_) {}
  }

  Future<void> _playOfflineTakbirSequence({
    required AudioPlayer player,
    required PrayerSlotKind slot,
    required int epoch,
    required bool isTest,
    required bool isId,
  }) async {
    try {
      playbackNotifier.value = AdhanPlaybackState(
        isPlaying: true,
        isLoading: false,
        activeSlot: slot,
        muadzinLabel: isId
            ? 'Takbir Qari Offline (Syaikh Hamad Al-Durayhim)'
            : 'Offline Qari Takbir (Sheikh Hamad Al-Durayhim)',
        isOfflineFallback: true,
        isTestMode: isTest,
      );
      for (int i = 0; i < 2; i++) {
        if (epoch != _playEpoch) return;
        await player.setAsset(_offlineTakbirAsset);
        if (epoch != _playEpoch) return;
        await player.play();
        if (i == 0 && epoch == _playEpoch) {
          await Future<void>.delayed(const Duration(milliseconds: 350));
        }
      }
      if (epoch == _playEpoch) {
        playbackNotifier.value = AdhanPlaybackState.idle;
      }
    } catch (_) {
      if (epoch == _playEpoch) {
        playbackNotifier.value = AdhanPlaybackState.idle;
      }
    }
  }

  Future<void> stopAdhan() async {
    _playEpoch++;
    playbackNotifier.value = AdhanPlaybackState.idle;
    try {
      await _player?.stop();
    } catch (_) {}
  }

  /// Opportunistically fetches lightweight temperature for [city] via keyless
  /// Open-Meteo API. Silently skips on error/offline so clock remains 100%
  /// offline-resilient.
  Future<void> refreshWeatherIfNeeded(PrayerCityPreset city) async {
    final existing = weatherNotifier.value;
    if (existing != null && existing.cityId == city.id && existing.isFresh) {
      return;
    }
    try {
      final uri = Uri.parse(
        'https://api.open-meteo.com/v1/forecast'
        '?latitude=${city.latitude.toStringAsFixed(4)}'
        '&longitude=${city.longitude.toStringAsFixed(4)}'
        '&current=temperature_2m,weather_code',
      );
      final resp = await http.get(uri).timeout(const Duration(seconds: 4));
      if (resp.statusCode != 200) return;
      final data = jsonDecode(resp.body);
      if (data is Map<String, dynamic>) {
        final current = data['current'];
        if (current is Map<String, dynamic>) {
          final temp = (current['temperature_2m'] as num?)?.toDouble();
          final code = (current['weather_code'] as num?)?.toInt() ?? 0;
          if (temp != null) {
            weatherNotifier.value = AdhanWeatherInfo(
              tempC: temp,
              weatherCode: code,
              cityId: city.id,
              fetchedAt: DateTime.now(),
            );
          }
        }
      }
    } catch (_) {
      // Offline or blocked — keep clock crisp with Qibla/Solar badge instead.
    }
  }

  Future<void> disposePlayer() async {
    await stopAdhan();
    await _posSub?.cancel();
    await _durSub?.cancel();
    await _stateSub?.cancel();
    _posSub = null;
    _durSub = null;
    _stateSub = null;
    try {
      await _player?.dispose();
    } catch (_) {}
    _player = null;
  }
}
