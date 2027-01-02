import 'dart:async';
import 'dart:developer' show log;
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:audio_session/audio_session.dart';
import 'package:http/http.dart' as http;
import 'package:just_audio/just_audio.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../core/app_audio_processor.dart';
import '../core/app_state.dart';
import '../core/highlighting_controller.dart';
import '../core/quran_translation_service.dart';
import 'quran_audio_handler.dart';
import 'quran_timing_service.dart';
import 'translation_voice_tts_service.dart';

/// Metadata describing a Murottal reciter (Qari) supported via EveryAyah.
class QariReciter {
  final String id;
  final String name;
  final String shortName;
  final String everyAyahFolder;
  final bool supportsWordTiming;

  const QariReciter({
    required this.id,
    required this.name,
    required this.shortName,
    required this.everyAyahFolder,
    this.supportsWordTiming = false,
  });

  String get baseUrl => 'https://everyayah.com/data/$everyAyahFolder';
}

/// Canonical reciter presets for verse-by-verse and continuous Murottal.
class QariCatalog {
  QariCatalog._();

  static const QariReciter husary = QariReciter(
    id: 'husary_64',
    name: 'Mahmoud Khalil Al-Husary',
    shortName: 'Al-Husary',
    everyAyahFolder: 'Husary_64kbps',
    supportsWordTiming: true,
  );

  static const List<QariReciter> all = [
    husary,
    QariReciter(
      id: 'alafasy_128',
      name: 'Mishary Rashid Alafasy',
      shortName: 'Alafasy',
      everyAyahFolder: 'Alafasy_128kbps',
    ),
    QariReciter(
      id: 'abdul_basit_64',
      name: 'Abdul Basit Abdus Samad',
      shortName: 'Abdul Basit',
      everyAyahFolder: 'Abdul_Basit_Murattal_64kbps',
    ),
    QariReciter(
      id: 'minshawi_128',
      name: 'Muhammad Siddiq Al-Minshawi',
      shortName: 'Al-Minshawi',
      everyAyahFolder: 'Minshawy_Murattal_128kbps',
    ),
    QariReciter(
      id: 'sudais_192',
      name: 'Abdurrahman As-Sudais',
      shortName: 'As-Sudais',
      everyAyahFolder: 'Abdurrahmaan_As-Sudais_192kbps',
    ),
    QariReciter(
      id: 'ghamadi_40',
      name: "Sa'ad Al-Ghamdi",
      shortName: 'Al-Ghamdi',
      everyAyahFolder: 'Ghamadi_40kbps',
    ),
  ];

  static QariReciter byId(String? id) {
    if (id == null) return husary;
    for (final q in all) {
      if (q.id == id) return q;
    }
    return husary;
  }
}

/// Playback mode governing whether Murottal plays Arabic recitation,
/// Indonesian audio translation, or both back-to-back per verse.
enum QuranAudioPlaybackMode {
  arabicOnly(
    id: 'arabic',
    shortLabel: 'Arab',
  ),
  indonesianTranslationOnly(
    id: 'id_translation',
    shortLabel: 'Arti ID',
  ),
  arabicThenIndonesianTranslation(
    id: 'bilingual_id',
    shortLabel: 'Arab + Arti',
  );

  final String id;
  final String shortLabel;

  const QuranAudioPlaybackMode({
    required this.id,
    required this.shortLabel,
  });

  bool get includesArabic =>
      this == arabicOnly || this == arabicThenIndonesianTranslation;

  bool get includesTranslation =>
      this == indonesianTranslationOnly ||
      this == arabicThenIndonesianTranslation;

  static QuranAudioPlaybackMode fromId(String? id) {
    for (final mode in values) {
      if (mode.id == id) return mode;
    }
    return arabicOnly;
  }
}

/// Authentic human studio audio pack for per-Ayah Quran translation.
class TranslationAudioPack {
  final String languageCode;
  final String shortBadge;
  final String languageLabel;
  final String narrator;
  final String localFolderName;
  final String fileExtension;
  final String dnsHost;
  final double avgAyahSizeKb;
  final String Function(int surah, int ayah) _urlBuilder;

  const TranslationAudioPack({
    required this.languageCode,
    required this.shortBadge,
    required this.languageLabel,
    required this.narrator,
    required this.localFolderName,
    required this.fileExtension,
    required this.dnsHost,
    required this.avgAyahSizeKb,
    required String Function(int surah, int ayah) urlBuilder,
  }) : _urlBuilder = urlBuilder;

  String formatFileName(int surah, int ayah) {
    final s = surah.toString().padLeft(3, '0');
    final a = ayah.toString().padLeft(3, '0');
    return '$s$a$fileExtension';
  }

  String getAudioUrl(int surah, int ayah) => _urlBuilder(surah, ayah);
}

/// Multi-language catalog for per-Ayah Quran translation audio:
///
/// - **Tier 1 (Authentic Human Studio Audio — gapless `just_audio` + offline cache)**:
///   - Indonesian (`id`): Kemenag/LPMQ (`insanalamin/quran-terjemahan-indonesia-audio-by-ayah`)
///   - English (`en`): Ibrahim Walk — Saheeh International (EveryAyah 192kbps)
///   - Urdu (`ur`): Shamshad Ali Khan (EveryAyah 46kbps)
///   - Persian (`fa`): Fooladvand — Hedayatfar (EveryAyah 40kbps)
/// - **Tier 2 (Multi-Language Native/Web TTS)**:
///   - Covers ALL remaining 18+ international languages in [QuranTranslationService.supportedEditions]
///     (`ms`, `tr`, `fr`, `es`, `de`, `it`, `nl`, `sv`, `pt`, `ru`, `bn`, `hi`,
///     `zh`, `ja`, `ko`, `th`, `sw`, `ar`, etc.) automatically!
class QuranTranslationAudioCatalog {
  QuranTranslationAudioCatalog._();

  static const String datasetUrl =
      'https://huggingface.co/datasets/insanalamin/quran-terjemahan-indonesia-audio-by-ayah';
  static const String baseUrl = '$datasetUrl/resolve/main/audio_m4a';
  static const String localFolderName = 'id_translation_kemenag_m4a';
  static const double avgAyahSizeKb = 101.1; // 615.42 MB / 6,236 ayahs

  static String _buildIndonesianUrl(int surah, int ayah) {
    final s = surah.toString().padLeft(3, '0');
    final a = ayah.toString().padLeft(3, '0');
    return '$baseUrl/$s/$s$a.m4a';
  }

  static String _buildEnglishUrl(int surah, int ayah) {
    final s = surah.toString().padLeft(3, '0');
    final a = ayah.toString().padLeft(3, '0');
    return 'https://everyayah.com/data/English/Sahih_Intnl_Ibrahim_Walk_192kbps/$s$a.mp3';
  }

  static String _buildUrduUrl(int surah, int ayah) {
    final s = surah.toString().padLeft(3, '0');
    final a = ayah.toString().padLeft(3, '0');
    return 'https://everyayah.com/data/translations/urdu_shamshad_ali_khan_46kbps/$s$a.mp3';
  }

  static String _buildPersianUrl(int surah, int ayah) {
    final s = surah.toString().padLeft(3, '0');
    final a = ayah.toString().padLeft(3, '0');
    return 'https://everyayah.com/data/translations/Fooladvand_Hedayatfar_40Kbps/$s$a.mp3';
  }

  static const TranslationAudioPack indonesian = TranslationAudioPack(
    languageCode: 'id',
    shortBadge: 'ID',
    languageLabel: 'Bahasa Indonesia',
    narrator: 'Kemenag / LPMQ',
    localFolderName: localFolderName,
    fileExtension: '.m4a',
    dnsHost: 'huggingface.co',
    avgAyahSizeKb: avgAyahSizeKb,
    urlBuilder: _buildIndonesianUrl,
  );

  static const TranslationAudioPack english = TranslationAudioPack(
    languageCode: 'en',
    shortBadge: 'EN',
    languageLabel: 'English (Saheeh Int.)',
    narrator: 'Ibrahim Walk',
    localFolderName: 'en_translation_ibrahim_walk_192',
    fileExtension: '.mp3',
    dnsHost: 'everyayah.com',
    avgAyahSizeKb: 165.0,
    urlBuilder: _buildEnglishUrl,
  );

  static const TranslationAudioPack urdu = TranslationAudioPack(
    languageCode: 'ur',
    shortBadge: 'UR',
    languageLabel: 'اردو (Urdu)',
    narrator: 'Shamshad Ali Khan',
    localFolderName: 'ur_translation_shamshad_46',
    fileExtension: '.mp3',
    dnsHost: 'everyayah.com',
    avgAyahSizeKb: 78.0,
    urlBuilder: _buildUrduUrl,
  );

  static const TranslationAudioPack persian = TranslationAudioPack(
    languageCode: 'fa',
    shortBadge: 'FA',
    languageLabel: 'فارسی (Persian)',
    narrator: 'Fooladvand (Hedayatfar)',
    localFolderName: 'fa_translation_fooladvand_40',
    fileExtension: '.mp3',
    dnsHost: 'everyayah.com',
    avgAyahSizeKb: 68.0,
    urlBuilder: _buildPersianUrl,
  );

  static const List<TranslationAudioPack> studioPacks = [
    indonesian,
    english,
    urdu,
    persian,
  ];

  /// Returns the Tier 1 human studio audio pack for [languageCode], or `null`
  /// when that language uses Tier 2 Multi-Language TTS.
  static TranslationAudioPack? packForLanguage(String languageCode) {
    final code = languageCode.toLowerCase().trim();
    for (final pack in studioPacks) {
      if (pack.languageCode == code) return pack;
    }
    return null;
  }

  /// Active Tier 1 Studio Audio pack matching the currently selected translation edition,
  /// or `null` if the active translation uses Tier 2 Multi-Language TTS.
  static TranslationAudioPack? get activeStudioPack =>
      packForLanguage(QuranTranslationService.instance.currentEdition.languageCode);

  /// Active downloadable studio pack (falls back to Indonesian Kemenag if active edition uses TTS).
  static TranslationAudioPack get activeDownloadableStudioPack =>
      activeStudioPack ?? indonesian;

  static bool hasStudioAudio(String languageCode) =>
      packForLanguage(languageCode) != null;

  /// Short uppercase code of the currently active translation language (e.g. `ID`, `EN`, `FR`, `JA`).
  static String get activeLanguageBadge =>
      QuranTranslationService.instance.currentEdition.languageCode.toUpperCase();

  /// Human-readable description of the active translation voice source.
  static String activeVoiceSourceLabel({required bool isIndonesianUi}) {
    final ed = QuranTranslationService.instance.currentEdition;
    final pack = packForLanguage(ed.languageCode);
    if (pack != null) {
      return '${ed.flag} ${pack.languageLabel} • ${pack.narrator}';
    }
    return isIndonesianUi
        ? '${ed.flag} ${ed.languageName} • Suara AI TTS'
        : '${ed.flag} ${ed.englishLanguageName} • AI Voice TTS';
  }

  static String formatFileName(int surah, int ayah, {TranslationAudioPack? pack}) {
    return (pack ?? indonesian).formatFileName(surah, ayah);
  }

  /// Returns the studio audio URL for [languageCode] (defaults to Indonesian Kemenag
  /// for backward compatibility).
  static String getAudioUrl(int surah, int ayah, {String? languageCode}) {
    final pack = languageCode != null
        ? (packForLanguage(languageCode) ?? indonesian)
        : indonesian;
    return pack.getAudioUrl(surah, ayah);
  }

  /// Returns the studio audio URL for the currently selected translation language
  /// (or Indonesian Kemenag if the active language uses TTS).
  static String getActiveAudioUrl(int surah, int ayah) {
    return activeDownloadableStudioPack.getAudioUrl(surah, ayah);
  }
}

/// Optional A–B verse range loop settings for Hifz & repetitive listening.
class AudioLoopConfig {
  final bool enabled;
  final int surah;
  final int startAyah;
  final int endAyah;
  final int repeatTotal; // 0 = infinite
  final int completedRepeats;

  const AudioLoopConfig({
    this.enabled = false,
    this.surah = 1,
    this.startAyah = 1,
    this.endAyah = 1,
    this.repeatTotal = 3,
    this.completedRepeats = 0,
  });

  static const AudioLoopConfig off = AudioLoopConfig();

  AudioLoopConfig copyWith({
    bool? enabled,
    int? surah,
    int? startAyah,
    int? endAyah,
    int? repeatTotal,
    int? completedRepeats,
  }) {
    final int s = QuranMetadata.clampSurah(surah ?? this.surah);
    final int maxA = QuranMetadata.getAyahCount(s);
    final int sA = (startAyah ?? this.startAyah).clamp(1, maxA);
    final int eA = (endAyah ?? this.endAyah).clamp(sA, maxA);
    return AudioLoopConfig(
      enabled: enabled ?? this.enabled,
      surah: s,
      startAyah: sA,
      endAyah: eA,
      repeatTotal: (repeatTotal ?? this.repeatTotal).clamp(0, 50),
      completedRepeats: (completedRepeats ?? this.completedRepeats).clamp(0, 999),
    );
  }
}

/// Central Quran Audio Service facade.
///
/// Unifies both word-level auditioning and full-Ayah recitation under the exact same
/// professional audio engine (matching `AudioCtrl` from `quran_library`):
/// - Reciter: Mahmoud Khalil Al-Husary exclusively across both words and ayahs.
/// - Data Source: MP3Quran v4 streaming API with sample-accurate timestamp seeking.
/// - Zero player conflict: uses a single [AudioPlayer] instance to eliminate native
///   audio focus contention, resource duplication, and "Loading interrupted" crashes.
class QuranAudioService {
  QuranAudioService._() {
    _player.onAudioProgress = ({
      int? surah,
      int? ayah,
      int? wordIndex,
      required bool isPlaying,
      required bool isBuffering,
      bool? isPaused,
    }) {
      final int? nextWord = isPlaying ? wordIndex : null;
      if (activeWordIndexNotifier.value != nextWord) {
        activeWordIndexNotifier.value = nextWord;
      }
      onAudioProgress?.call(
        surah: surah,
        ayah: ayah,
        wordIndex: wordIndex,
        isPlaying: isPlaying,
        isBuffering: isBuffering,
        isPaused: isPaused,
      );
    };
    _player.onPlayingChanged = (playing) {
      isPlayingNotifier.value = playing;
      if (!playing) {
        activeWordIndexNotifier.value = null;
      }
      audioEventRevisionNotifier.value++;
      onPlayingChanged?.call(playing);
    };
    _player.onTranslationSegmentChanged = (isTrans) {
      isPlayingTranslationSegmentNotifier.value = isTrans;
      audioEventRevisionNotifier.value++;
    };
    _player.onAudioStateChanged = () {
      audioEventRevisionNotifier.value++;
    };
    QuranTranslationService.instance.currentEditionNotifier.addListener(
      _onTranslationEditionChanged,
    );
  }
  static final QuranAudioService instance = QuranAudioService._();

  void _onTranslationEditionChanged() {
    audioEventRevisionNotifier.value++;
    final curS = activeSurah ?? _player.currentSurah;
    final curA = activeAyah ?? _player.currentAyah;
    if ((isPlaying || isPaused) &&
        !isSingleWordMode &&
        playbackMode.includesTranslation &&
        curS != null &&
        curA != null) {
      final wasContinuous = _player._isContinuous;
      unawaited(() async {
        await _player.stop();
        await play(surah: curS, ayah: curA, continuous: wasContinuous);
      }());
    }
  }

  final VerseAudioPlayer _player = VerseAudioPlayer();

  static const String _prefQariKey = 'quran_audio_qari_v1';
  static const String _prefSpeedKey = 'quran_audio_speed_v1';
  static const String _prefAudioModeKey = 'quran_audio_mode_v1';
  static const List<double> speedOptions = [0.75, 0.9, 1.0, 1.15, 1.25, 1.5];

  final ValueNotifier<bool> isPlayingNotifier = ValueNotifier<bool>(false);
  final ValueNotifier<int> audioEventRevisionNotifier = ValueNotifier<int>(0);
  final ValueNotifier<int?> activeWordIndexNotifier = ValueNotifier<int?>(null);
  final ValueNotifier<QariReciter> selectedQariNotifier =
      ValueNotifier<QariReciter>(QariCatalog.husary);
  final ValueNotifier<QuranAudioPlaybackMode> playbackModeNotifier =
      ValueNotifier<QuranAudioPlaybackMode>(QuranAudioPlaybackMode.arabicOnly);
  final ValueNotifier<bool> isPlayingTranslationSegmentNotifier =
      ValueNotifier<bool>(false);
  final ValueNotifier<double> playbackSpeedNotifier =
      ValueNotifier<double>(1.0);
  final ValueNotifier<AudioLoopConfig> loopConfigNotifier =
      ValueNotifier<AudioLoopConfig>(AudioLoopConfig.off);
  final ValueNotifier<Duration?> sleepTimerRemainingNotifier =
      ValueNotifier<Duration?>(null);
  final ValueNotifier<bool> stopAfterSurahNotifier =
      ValueNotifier<bool>(false);

  Timer? _sleepTimer;
  int _wordLoopSession = 0;
  AudioProgressCallback? onAudioProgress;
  ValueChanged<bool>? onPlayingChanged;

  QariReciter get selectedQari => selectedQariNotifier.value;
  QuranAudioPlaybackMode get playbackMode => playbackModeNotifier.value;
  bool get isPlayingTranslationSegment =>
      isPlayingTranslationSegmentNotifier.value;
  double get playbackSpeed => playbackSpeedNotifier.value;
  AudioLoopConfig get loopConfig => loopConfigNotifier.value;
  Duration? get sleepTimerRemaining => sleepTimerRemainingNotifier.value;
  bool get stopAfterSurah => stopAfterSurahNotifier.value;

  Future<void> loadPreferences() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final qari = QariCatalog.byId(prefs.getString(_prefQariKey));
      selectedQariNotifier.value = qari;
      playbackModeNotifier.value =
          QuranAudioPlaybackMode.fromId(prefs.getString(_prefAudioModeKey));
      final spd = (prefs.getDouble(_prefSpeedKey) ?? 1.0).clamp(0.5, 2.0);
      playbackSpeedNotifier.value = spd;
    } catch (_) {}
  }

  Future<void> setPlaybackMode(QuranAudioPlaybackMode mode) async {
    if (playbackModeNotifier.value == mode) return;
    playbackModeNotifier.value = mode;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefAudioModeKey, mode.id);
    } catch (_) {}

    final curS = activeSurah ?? _player.currentSurah;
    final curA = activeAyah ?? _player.currentAyah;
    if ((isPlaying || isPaused) &&
        !isSingleWordMode &&
        curS != null &&
        curA != null) {
      await _player.stop();
      await play(surah: curS, ayah: curA, continuous: _player._isContinuous);
    }
  }

  Future<void> setQari(QariReciter qari) async {
    if (selectedQariNotifier.value.id == qari.id) return;
    selectedQariNotifier.value = qari;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefQariKey, qari.id);
    } catch (_) {}

    final curS = activeSurah ?? _player.currentSurah;
    final curA = activeAyah ?? _player.currentAyah;
    if (isPlaying && curS != null && curA != null) {
      await _player.stop();
      await play(surah: curS, ayah: curA, continuous: _player._isContinuous);
    }
  }

  Future<void> setPlaybackSpeed(double speed) async {
    final clamped = speed.clamp(0.5, 2.0);
    playbackSpeedNotifier.value = clamped;
    await _player.setSpeed(clamped);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setDouble(_prefSpeedKey, clamped);
    } catch (_) {}
  }

  void setLoopConfig(AudioLoopConfig config) {
    loopConfigNotifier.value = config;
  }

  void clearLoop() {
    loopConfigNotifier.value = AudioLoopConfig.off;
  }

  /// Starts playback looped across `[startAyah..endAyah]` in [surah].
  Future<void> playLoopRange({
    required int surah,
    required int startAyah,
    required int endAyah,
    int repeatTotal = 3,
  }) async {
    final cfg = const AudioLoopConfig(enabled: true).copyWith(
      enabled: true,
      surah: surah,
      startAyah: startAyah,
      endAyah: endAyah,
      repeatTotal: repeatTotal,
      completedRepeats: 0,
    );
    loopConfigNotifier.value = cfg;
    await play(surah: cfg.surah, ayah: cfg.startAyah, continuous: true);
  }

  void setStopAfterCurrentSurah(bool value) {
    stopAfterSurahNotifier.value = value;
  }

  void setSleepTimer(Duration? duration) {
    _sleepTimer?.cancel();
    _sleepTimer = null;
    if (duration == null || duration.inSeconds <= 0) {
      sleepTimerRemainingNotifier.value = null;
      return;
    }
    sleepTimerRemainingNotifier.value = duration;
    _sleepTimer = Timer.periodic(const Duration(seconds: 1), (t) {
      final rem = sleepTimerRemainingNotifier.value;
      if (rem == null || rem.inSeconds <= 1) {
        t.cancel();
        _sleepTimer = null;
        sleepTimerRemainingNotifier.value = null;
        if (isPlaying || isBuffering) {
          unawaited(pause());
        }
      } else {
        sleepTimerRemainingNotifier.value = Duration(seconds: rem.inSeconds - 1);
      }
    });
  }

  bool get isSingleWordMode => _player.isSingleWordMode;
  bool get isPreparingNewTrack => _player.isPreparingNewTrack;
  bool get isPaused => _player.isPaused;
  bool get isPlaying => _player.isPlaying;
  bool get isBuffering => _player.isBuffering;
  int? get activeSurah => _player.activeSurah;
  int? get activeAyah => _player.activeAyah;
  int? get activeWordIndex => _player.activeWordIndex;
  int get currentPositionMs => _player.currentPositionMs;
  int get currentDurationMs => _player.currentDurationMs;
  String? get currentAudioUrl => _player.currentAudioUrl;
  double get volume => _player.volume;

  /// Adjusts local device output volume (`0.0` to `1.0`), e.g. muting phone
  /// speakers while TV Cast plays audio cleanly on the TV.
  Future<void> setVolume(double volume) async {
    await _player.setVolume(volume);
  }

  /// Returns the streaming URL for a Surah audio file using active Qari.
  static String getSurahAudioUrl(int surah) =>
      VerseAudioPlayer.getSurahAudioUrl(surah);

  /// Pre-caches or resolves Ayah audio file in background for instant 0ms playback.
  static Future<String> ensureAyahDownloaded(int surah, int ayah) =>
      VerseAudioPlayer.ensureAyahDownloaded(
        surah,
        ayah,
        qari: QuranAudioService.instance.selectedQari,
      );

  /// Plays an individual word or word phrase using Al-Husary's recitation from MP3Quran.
  /// If [endWordIndex] is supplied, clips audio from [wordIndex] through [endWordIndex].
  Future<void> playWord({
    required int surah,
    required int ayah,
    required int wordIndex,
    int? endWordIndex,
  }) async {
    _wordLoopSession++;
    await _player.playWord(
      surah: surah,
      ayah: ayah,
      wordIndex: wordIndex,
      endWordIndex: endWordIndex,
    );
  }

  /// Repeats a word (or multi-word span) [repeatCount] times (Pen Belajar 3x mode).
  Future<void> playWordLoop({
    required int surah,
    required int ayah,
    required int wordIndex,
    int? endWordIndex,
    int repeatCount = 3,
  }) async {
    final int mySession = ++_wordLoopSession;
    for (int i = 0; i < repeatCount; i++) {
      if (mySession != _wordLoopSession) return;
      await _player.playWord(
        surah: surah,
        ayah: ayah,
        wordIndex: wordIndex,
        endWordIndex: endWordIndex,
      );
      if (mySession != _wordLoopSession) return;
      // Wait for single-word clip completion (up to 6s guard)
      final deadline = DateTime.now().add(const Duration(seconds: 6));
      while (mySession == _wordLoopSession &&
          (_player.isPlaying || _player.isBuffering) &&
          DateTime.now().isBefore(deadline)) {
        await Future<void>.delayed(const Duration(milliseconds: 90));
      }
      if (mySession != _wordLoopSession) return;
      if (i < repeatCount - 1) {
        await Future<void>.delayed(const Duration(milliseconds: 180));
      }
    }
  }

  /// Plays the specified [ayah] in [surah] using the active [playbackMode]
  /// (Arabic recitation, Indonesian translation, or bilingual sequence).
  Future<void> play({
    required int surah,
    required int ayah,
    required bool continuous,
    QuranAudioPlaybackMode? modeOverride,
  }) async {
    _wordLoopSession++;
    await _player.play(
      surah: surah,
      ayah: ayah,
      continuous: continuous,
      modeOverride: modeOverride,
    );
  }

  /// Convenience shortcut to play Indonesian Kemenag translation audio for a verse
  /// without changing the user's saved Murottal mode.
  Future<void> playTranslationOnly({
    required int surah,
    required int ayah,
    bool continuous = false,
  }) async {
    _wordLoopSession++;
    await _player.play(
      surah: surah,
      ayah: ayah,
      continuous: continuous,
      modeOverride: QuranAudioPlaybackMode.indonesianTranslationOnly,
    );
  }

  /// Pauses the active playback.
  Future<void> pause() async {
    _wordLoopSession++;
    await _player.pause();
  }

  /// Resumes the paused playback.
  Future<void> resume() async {
    await _player.resume();
  }

  /// Completely stops playback and resets state.
  Future<void> stop() async {
    _wordLoopSession++;
    await _player.stop();
  }

  /// Skips to the next Ayah in the Surah or subsequent Surah.
  Future<void> skipToNextAyah() async {
    await _player.skipToNextAyah();
  }

  /// Skips to the previous Ayah in the Surah or prior Surah.
  Future<void> skipToPreviousAyah() async {
    await _player.skipToPreviousAyah();
  }

  /// Skips directly to Ayah 1 of the next Surah (`114 -> 1` wrap-around).
  Future<void> skipToNextSurah({bool continuous = true}) async {
    final int baseSurah = activeSurah ?? AppState.instance.lastSurah;
    final int nextSurah = baseSurah >= 114 ? 1 : baseSurah + 1;
    await play(
      surah: nextSurah,
      ayah: 1,
      continuous: continuous,
    );
  }

  /// Skips directly to Ayah 1 of the previous Surah (`1 -> 114` wrap-around).
  Future<void> skipToPreviousSurah({bool continuous = true}) async {
    final int baseSurah = activeSurah ?? AppState.instance.lastSurah;
    final int prevSurah = baseSurah <= 1 ? 114 : baseSurah - 1;
    await play(
      surah: prevSurah,
      ayah: 1,
      continuous: continuous,
    );
  }

  /// Exposes the underlying AudioPlayer.
  AudioPlayer get audioPlayer => _player.audioPlayer;

  /// Seeks to a position in active playback.
  Future<void> seek(Duration position) async {
    await _player.seek(position);
  }

  /// Releases all player resources.
  Future<void> dispose() async {
    await _player.dispose();
  }

  /// Toggles Ayah playback: if currently playing/buffering this ayah -> stop; otherwise -> stop any active playback and play.
  Future<void> toggleAyah({
    required int surah,
    required int ayah,
    required HighlightingController controller,
    bool continuous = true,
    VoidCallback? onTap,
  }) async {
    onTap?.call();

    final bool isThisAyahActive =
        ((controller.isAudioPlaying || controller.isAudioBuffering) &&
            controller.audioSurah == surah &&
            controller.audioAyah == ayah) ||
        ((isPlaying || isBuffering) &&
            activeSurah == surah &&
            activeAyah == ayah);

    if (isThisAyahActive) {
      // STOP button pressed: stop playback completely
      await stop();
      controller.clearAudio();
    } else {
      // PLAY button pressed: play the requested Ayah directly
      controller.clearAudio();
      await play(
        surah: surah,
        ayah: ayah,
        continuous: continuous,
      );
    }
  }
}

/// Verse and word audio playback service directly matching the professional architecture
/// and stability patterns of `quran_library` and `alquranalkareem`.
///
/// Architecture & Highlights:
/// - **Reciter**:  Mahmoud Khalil Al-Husary at **64kbps** (per-Ayah files from EveryAyah).
/// - **Zero Full-Surah Downloads**: Only downloads isolated, tiny per-Ayah files (~20-40 KB each).
/// - **Fast First-Time Local Disk Cache**: Caches each Ayah file to `quran_audio/Husary_64kbps/$s$a.mp3`.
///   Once cached, playback from disk is 100% instant (0ms latency, zero network wait).
/// - **Frame-Accurate Word Highlighting**: Synced with Quran.com Reciter 6 (Mahmoud Khalil Al-Husary)
///   0ms-relative word segments from [QuranTimingService].
/// - **Single Word Playback**: Plays any tapped word in  Al-Husary's voice by seeking to
///   the exact millisecond boundaries of that word in the cached Ayah file.
/// - **Background Pre-Warming**: While Ayah $N$ is actively playing, automatically pre-downloads
///   Ayah $N+1$ so continuous transitions between verses are seamless.
/// Progress callback signature emitted by [VerseAudioPlayer].
typedef AudioProgressCallback = void Function({
  int? surah,
  int? ayah,
  int? wordIndex,
  required bool isPlaying,
  required bool isBuffering,
  bool? isPaused,
});

class _PlaylistTrackItem {
  final int surah;
  final int ayah;
  final bool isTranslation;

  const _PlaylistTrackItem({
    required this.surah,
    required this.ayah,
    required this.isTranslation,
  });
}

class VerseAudioPlayer {
  static const String everyAyahHusaryBaseUrl =
      'https://everyayah.com/data/Husary_64kbps';

  /// Canonical Ayah count for Surahs 1 to 114 from QuranMetadata.
  static List<int> get surahAyahCounts => QuranMetadata.surahAyahCounts;

  AudioPlayer? _player;
  StreamSubscription<Duration>? _positionSub;
  StreamSubscription<PlayerState>? _playerStateSub;
  StreamSubscription<SequenceState?>? _sequenceSub;

  int _sessionId = 0;
  int? _currentSurah;
  int? _currentAyah;
  bool _isContinuous = true;
  bool _isHandlingComplete = false;
  bool _isAdvancingSurah = false;
  double _lastCompleteTime = 0.0;

  // Gapless continuous playlist state
  List<_PlaylistTrackItem> _playlistTracks = [];
  int? _playlistSurah;
  QuranAudioPlaybackMode _activePlaybackMode = QuranAudioPlaybackMode.arabicOnly;
  bool _isPreparingNewTrack = false;

  // Multi-language Tier 2 TTS & Hybrid (Arabic -> TTS) orchestration state
  bool _isTtsOrchestrated = false;
  Completer<void>? _hybridArabicCompleter;

  void _completeHybridArabicSegment() {
    final c = _hybridArabicCompleter;
    _hybridArabicCompleter = null;
    if (c != null && !c.isCompleted) {
      c.complete();
    }
  }

  // Single word auditioning mode state
  bool _isSingleWordMode = false;
  int? _targetWordIndex;
  int? _targetWordEndMs;
  Timer? _singleWordSafetyTimer;

  // Pause retention state
  bool _isPaused = false;
  int? _pausedSurah;
  int? _pausedAyah;
  int? _pausedWordIndex;

  AudioProgressCallback? onAudioProgress;
  ValueChanged<bool>? onPlayingChanged;
  ValueChanged<bool>? onTranslationSegmentChanged;
  VoidCallback? onAudioStateChanged;

  int? _activeSurah;
  int? _activeAyah;
  int? _activeWordIndex;
  bool _isPlaying = false;
  bool _isBuffering = false;
  bool _isPlayingTranslationSegment = false;
  double _volume = 1.0;

  bool get isPaused => _isPaused;
  bool get isPreparingNewTrack => _isPreparingNewTrack;
  int? get pausedSurah => _pausedSurah;
  int? get pausedAyah => _pausedAyah;
  int? get pausedWordIndex => _pausedWordIndex;
  bool get isPlaying => _isPlaying;
  bool get isBuffering => _isBuffering;
  bool get isPlayingTranslationSegment => _isPlayingTranslationSegment;
  bool get isSingleWordMode => _isSingleWordMode;
  int? get activeWordIndex => _activeWordIndex ?? _targetWordIndex;
  int? get currentSurah => _activeSurah ?? _currentSurah;
  int? get currentAyah => _activeAyah ?? _currentAyah;
  int? get activeSurah => _activeSurah;
  int? get activeAyah => _activeAyah;
  double get volume => _volume;
  int get currentPositionMs => _player?.position.inMilliseconds ?? 0;
  int get currentDurationMs => _player?.duration?.inMilliseconds ?? 0;

  String? get currentAudioUrl {
    final s = currentSurah;
    final a = currentAyah;
    if (s == null || a == null || s < 1 || s > 114 || a < 1) return null;
    if (_isPlayingTranslationSegment) {
      return getTranslationAudioUrl(s, a);
    }
    return getAyahAudioUrl(s, a);
  }

  void _setTranslationSegment(bool isTrans) {
    if (_isPlayingTranslationSegment != isTrans) {
      _isPlayingTranslationSegment = isTrans;
      onTranslationSegmentChanged?.call(isTrans);
    }
  }

  void _notifyProgress() {
    onAudioProgress?.call(
      surah: _activeSurah,
      ayah: _activeAyah,
      wordIndex: _activeWordIndex,
      isPlaying: _isPlaying,
      isBuffering: _isBuffering,
      isPaused: _isPaused,
    );
  }

  void _setBuffering(bool buffering) {
    if (_isBuffering != buffering) {
      _isBuffering = buffering;
      _notifyProgress();
    }
  }

  void _setPlaying(bool playing) {
    if (_isPlaying != playing) {
      _isPlaying = playing;
      onPlayingChanged?.call(playing);
      _notifyProgress();
    }
  }

  void _setVerse(int? surah, int? ayah) {
    bool changed = false;
    if (_activeSurah != surah) {
      _activeSurah = surah;
      changed = true;
    }
    if (_activeAyah != ayah) {
      _activeAyah = ayah;
      changed = true;
    }
    if (changed) {
      if (surah != null && ayah != null) {
        AppState.instance.saveLastPosition(surah, ayah);
        if (!_isSingleWordMode) {
          QuranAudioHandler.instance.updateVerse(surah: surah, ayah: ayah);
        }
      }
      _notifyProgress();
      onAudioStateChanged?.call();
    }
  }

  void _setWordIndex(int? wordIndex) {
    if (_activeWordIndex != wordIndex) {
      _activeWordIndex = wordIndex;
      _notifyProgress();
    }
  }

  /// Formats the standard canonical 6-digit audio filename (e.g. 001001.mp3).
  static String formatAyahAudioFileName(int surah, int ayah) {
    final s = surah.toString().padLeft(3, '0');
    final a = ayah.toString().padLeft(3, '0');
    return '$s$a.mp3';
  }

  /// Returns the per-Ayah audio URL for [qari] (defaults to active Qari).
  static String getAyahAudioUrl(
    int surah,
    int ayah, {
    QariReciter? qari,
  }) {
    final active = qari ?? QuranAudioService.instance.selectedQari;
    return '${active.baseUrl}/${formatAyahAudioFileName(surah, ayah)}';
  }

  /// Returns the streaming URL for a studio audio translation Ayah (matches active
  /// Tier 1 Studio pack: `id`, `en`, `ur`, `fa`, defaulting to Indonesian Kemenag).
  static String getTranslationAudioUrl(
    int surah,
    int ayah, {
    TranslationAudioPack? pack,
  }) {
    final resolved =
        pack ?? QuranTranslationAudioCatalog.activeDownloadableStudioPack;
    return resolved.getAudioUrl(surah, ayah);
  }

  /// Backward-compatible URL helper.
  static String getSurahAudioUrl(int surah) => getAyahAudioUrl(surah, 1);

  static final Map<String, String> _cachedAudioDirPaths = {};

  static Future<File> _resolveLocalAudioFile(
    String folder,
    String filename,
  ) async {
    var cachedPath = _cachedAudioDirPaths[folder];
    if (cachedPath == null) {
      final dir = await getApplicationSupportDirectory();
      final audioDir = Directory('${dir.path}/quran_audio/$folder');
      if (!audioDir.existsSync()) {
        audioDir.createSync(recursive: true);
      }
      cachedPath = audioDir.path;
      _cachedAudioDirPaths[folder] = cachedPath;
    }
    return File('$cachedPath/$filename');
  }

  /// Resolves the local disk cache file for an Ayah & Qari.
  static Future<File> getLocalAyahFile(
    int surah,
    int ayah, {
    QariReciter? qari,
  }) {
    final active = qari ?? QuranAudioService.instance.selectedQari;
    return _resolveLocalAudioFile(
      active.everyAyahFolder,
      formatAyahAudioFileName(surah, ayah),
    );
  }

  /// Resolves the local disk cache file for a studio audio translation Ayah.
  static Future<File> getLocalTranslationAyahFile(
    int surah,
    int ayah, {
    TranslationAudioPack? pack,
  }) {
    final resolved =
        pack ?? QuranTranslationAudioCatalog.activeDownloadableStudioPack;
    return _resolveLocalAudioFile(
      resolved.localFolderName,
      resolved.formatFileName(surah, ayah),
    );
  }

  static Future<AudioSource> _createAudioSourceForFile({
    required String url,
    required Future<File> Function() resolveFile,
  }) async {
    if (kIsWeb) {
      return AudioSource.uri(Uri.parse(url));
    }
    try {
      final file = await resolveFile();
      if (file.existsSync() && file.lengthSync() > 1024) {
        return AudioSource.file(file.path);
      }
      return AudioSource.uri(Uri.parse(url));
    } catch (_) {
      return AudioSource.uri(Uri.parse(url));
    }
  }

  /// Creates an AudioSource for an Ayah, utilizing local cached file if present,
  /// or progressive streaming URL.
  static Future<AudioSource> createAyahAudioSource(
    int surah,
    int ayah, {
    QariReciter? qari,
  }) {
    final active = qari ?? QuranAudioService.instance.selectedQari;
    return _createAudioSourceForFile(
      url: getAyahAudioUrl(surah, ayah, qari: active),
      resolveFile: () => getLocalAyahFile(surah, ayah, qari: active),
    );
  }

  /// Creates an AudioSource for the active studio audio translation pack
  /// (`id`, `en`, `ur`, `fa`), preferring local cached file if present.
  static Future<AudioSource> createTranslationAudioSource(
    int surah,
    int ayah, {
    TranslationAudioPack? pack,
  }) {
    final resolved =
        pack ?? QuranTranslationAudioCatalog.activeDownloadableStudioPack;
    return _createAudioSourceForFile(
      url: getTranslationAudioUrl(surah, ayah, pack: resolved),
      resolveFile: () => getLocalTranslationAyahFile(surah, ayah, pack: resolved),
    );
  }

  static final Set<String> _inFlightDownloads = {};

  static Future<String> _ensureAudioFileDownloaded({
    required String cacheKey,
    required String url,
    required Future<File> Function() resolveFile,
  }) async {
    if (kIsWeb) {
      return url;
    }
    try {
      final file = await resolveFile();
      if (file.existsSync() && file.lengthSync() > 1024) {
        return file.path;
      }
      await _downloadAudioBytesToFile(cacheKey: cacheKey, url: url, file: file);
      if (file.existsSync() && file.lengthSync() > 1024) {
        return file.path;
      }
      return url;
    } catch (_) {
      return url;
    }
  }

  /// Fast first-time cache: checks local disk first (0ms), otherwise downloads
  /// the tiny file to disk once for instant offline playback.
  static Future<String> ensureAyahDownloaded(
    int surah,
    int ayah, {
    QariReciter? qari,
  }) {
    final active = qari ?? QuranAudioService.instance.selectedQari;
    return _ensureAudioFileDownloaded(
      cacheKey: '${active.id}:$surah:$ayah',
      url: getAyahAudioUrl(surah, ayah, qari: active),
      resolveFile: () => getLocalAyahFile(surah, ayah, qari: active),
    );
  }

  /// Fast first-time cache for the active studio translation audio pack.
  static Future<String> ensureTranslationAyahDownloaded(
    int surah,
    int ayah, {
    TranslationAudioPack? pack,
  }) {
    final resolved =
        pack ?? QuranTranslationAudioCatalog.activeDownloadableStudioPack;
    return _ensureAudioFileDownloaded(
      cacheKey: 'trans_${resolved.languageCode}:$surah:$ayah',
      url: getTranslationAudioUrl(surah, ayah, pack: resolved),
      resolveFile: () => getLocalTranslationAyahFile(surah, ayah, pack: resolved),
    );
  }

  static Future<void> _downloadAudioBytesToFile({
    required String cacheKey,
    required String url,
    required File file,
  }) async {
    if (kIsWeb) return;
    if (_inFlightDownloads.contains(cacheKey)) return;
    _inFlightDownloads.add(cacheKey);

    final client = http.Client();
    try {
      final res = await client.get(
        Uri.parse(url),
        headers: {
          if (!kIsWeb) 'User-Agent': 'Flutter/Natlu',
        },
      ).timeout(const Duration(seconds: 15));

      if (res.statusCode == 200 && res.bodyBytes.isNotEmpty) {
        final tmpFile = File('${file.path}.tmp');
        await tmpFile.writeAsBytes(res.bodyBytes, flush: true);
        if (tmpFile.existsSync() && tmpFile.lengthSync() > 1024) {
          if (file.existsSync()) {
            try {
              file.deleteSync();
            } catch (_) {}
          }
          await tmpFile.rename(file.path);
        }
      }
    } catch (_) {
      // Background cache failure is non-fatal; playback continues via HTTP stream
    } finally {
      _inFlightDownloads.remove(cacheKey);
      client.close();
    }
  }

  /// Cancels all active subscriptions.
  void cancelAllSubscriptions() {
    _positionSub?.cancel();
    _positionSub = null;
    _playerStateSub?.cancel();
    _playerStateSub = null;
    _sequenceSub?.cancel();
    _sequenceSub = null;
  }

  /// Explicitly configures and activates the native media audio session (STREAM_MUSIC)
  /// so recitation plays through high-fidelity media speakers at full volume.
  static Future<void> ensureMediaAudioSession() async {
    // NEVER hijack or reconfigure the AudioSession while ANY microphone (Mushaf,
    // Mi-Hafiz, Sajadah, etc.) is actively recording, otherwise Android's hardware
    // AudioRecord session gets interrupted and permanently silenced!
    if (AppState.instance.isRecording || AppAudioProcessor.isAnyMicActive) {
      return;
    }
    if (!kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.android ||
            defaultTargetPlatform == TargetPlatform.iOS)) {
      try {
        final session = await AudioSession.instance;
        await session.configure(const AudioSessionConfiguration.music());
        await session.setActive(true);
      } catch (_) {}
    }
  }

  /// Exposes the underlying AudioPlayer.
  AudioPlayer get audioPlayer => _audioPlayer;

  /// Applies playback speed (`0.5x–2.0x`) to the underlying player.
  Future<void> setSpeed(double speed) async {
    try {
      await _player?.setSpeed(speed.clamp(0.5, 2.0));
      onAudioStateChanged?.call();
    } catch (_) {}
  }

  /// Applies output volume (`0.0–1.0`) to the underlying player.
  Future<void> setVolume(double volume) async {
    _volume = volume.clamp(0.0, 1.0);
    try {
      await _player?.setVolume(_volume);
    } catch (_) {}
  }

  /// Seeks to a position in active playback.
  Future<void> seek(Duration position) async {
    await _player?.seek(position);
    onAudioStateChanged?.call();
  }

  AudioPlayer get _audioPlayer {
    if (_player == null) {
      final p = AudioPlayer(
        handleInterruptions: false,
        handleAudioSessionActivation: false,
        androidApplyAudioAttributes: false,
      );
      unawaited(p.setVolume(_volume));
      _player = p;
      _ensureSubscriptions(p);
    } else {
      _ensureSubscriptions(_player!);
    }
    return _player!;
  }

  void _ensureSubscriptions(AudioPlayer p) {
    _positionSub ??= p
        .createPositionStream(
          minPeriod: const Duration(milliseconds: 20),
          maxPeriod: const Duration(milliseconds: 40),
        )
        .listen(_handlePosition);
    _sequenceSub ??= p.sequenceStateStream.listen((seqState) {
      if (_isSingleWordMode || _isPaused) return;
      _handleIndexChanged(seqState.currentIndex);
    });

    _playerStateSub ??= p.playerStateStream.listen((state) {
      final isBuffering = state.processingState == ProcessingState.buffering ||
          state.processingState == ProcessingState.loading;
      _setBuffering(isBuffering);

      if (!_isSingleWordMode) {
        QuranAudioHandler.instance.syncPlaybackState(
          player: p,
          isPlaying: state.playing,
          isBuffering: isBuffering,
        );
      }

      if (state.processingState == ProcessingState.completed) {
        if (_isTtsOrchestrated) {
          _completeHybridArabicSegment();
        } else {
          _handleTrackComplete();
        }
      } else if (state.processingState == ProcessingState.idle) {
        if (!_isAdvancingSurah && !_isPreparingNewTrack && !_isTtsOrchestrated) {
          _resetStopped();
        }
      } else if (state.playing) {
        _setPlaying(true);
        // When audio officially begins playing, activate target word or word 0
        if (_isSingleWordMode) {
          if (_targetWordIndex != null) {
            _setWordIndex(_targetWordIndex);
          }
        } else if (_activeWordIndex == null && !_isPlayingTranslationSegment) {
          _setWordIndex(0);
        }
      } else if (!state.playing && !isBuffering && !_isAdvancingSurah && !_isPreparingNewTrack) {
        if (_isSingleWordMode) {
          // If single-word playback paused or finished playing, reset cleanly so mic software-mute disengages!
          stop();
        } else if (!_isTtsOrchestrated) {
          _setPlaying(false);
        }
      }
    });
  }

  Future<String> _ensureTrackCached(_PlaylistTrackItem track) {
    if (track.isTranslation) {
      return ensureTranslationAyahDownloaded(track.surah, track.ayah);
    }
    return ensureAyahDownloaded(
      track.surah,
      track.ayah,
      qari: QuranAudioService.instance.selectedQari,
    );
  }

  /// Handles playlist index changes for seamless gapless transition between tracks.
  void _handleIndexChanged(int? index) {
    if (_isSingleWordMode || _isPaused) return;
    if (_playlistTracks.isEmpty) return;
    if (index == null || index < 0 || index >= _playlistTracks.length) return;

    final track = _playlistTracks[index];
    final newAyah = track.ayah;
    final surah = _playlistSurah ?? track.surah;

    _setTranslationSegment(track.isTranslation);

    if (_currentAyah != newAyah || _currentSurah != surah) {
      _currentAyah = newAyah;
      _currentSurah = surah;
      _setVerse(surah, newAyah);
      _setWordIndex(track.isTranslation ? null : 0);
    } else if (track.isTranslation) {
      _setWordIndex(null);
    } else {
      _setWordIndex(0);
    }

    // Pre-cache upcoming track in background
    if (index + 1 < _playlistTracks.length) {
      unawaited(_ensureTrackCached(_playlistTracks[index + 1]));
    } else if (surah < 114) {
      if (_activePlaybackMode.includesArabic) {
        unawaited(ensureAyahDownloaded(surah + 1, 1));
        unawaited(QuranTimingService.instance.ensureSurahLoaded(surah + 1));
      }
      if (_activePlaybackMode.includesTranslation) {
        unawaited(ensureTranslationAyahDownloaded(surah + 1, 1));
      }
    }
  }

  /// Plays a single word or span of words in [ayah] of [surah] recited by Mahmoud Khalil Al-Husary.
  Future<void> playWord({
    required int surah,
    required int ayah,
    required int wordIndex,
    int? endWordIndex,
  }) async {
    final int session = ++_sessionId;

    try {
      _player?.stop();
    } catch (_) {}

    _isPreparingNewTrack = true;
    _isSingleWordMode = true;
    _isPaused = false;
    _currentSurah = surah;
    _currentAyah = ayah;
    _targetWordIndex = wordIndex;
    _isContinuous = false;
    _playlistSurah = surah;
    _playlistTracks = [
      _PlaylistTrackItem(surah: surah, ayah: ayah, isTranslation: false),
    ];
    _setTranslationSegment(false);

    _setVerse(surah, ayah);
    _setWordIndex(wordIndex);
    _setBuffering(true);
    _setPlaying(false);

    try {
      // 1. Ensure timings are loaded from Quran.com / disk cache
      final surahTiming =
          await QuranTimingService.instance.ensureSurahLoaded(surah);
      if (session != _sessionId) {
        _isPreparingNewTrack = false;
        return;
      }

      final ayahTiming = surahTiming?.getAyah(ayah);
      WordTiming? targetWord;
      WordTiming? endWord;
      final int lastWordTarget = (endWordIndex != null && endWordIndex >= wordIndex)
          ? endWordIndex
          : wordIndex;

      if (ayahTiming != null && ayahTiming.words.isNotEmpty) {
        for (final w in ayahTiming.words) {
          if (w.wordIndex == wordIndex) {
            targetWord = w;
          }
          if (w.wordIndex == lastWordTarget) {
            endWord = w;
          }
        }
        if (targetWord == null &&
            wordIndex >= 0 &&
            wordIndex < ayahTiming.words.length) {
          targetWord = ayahTiming.words[wordIndex];
        }
        if (endWord == null &&
            lastWordTarget >= 0 &&
            lastWordTarget < ayahTiming.words.length) {
          endWord = ayahTiming.words[lastWordTarget];
        }
      }

      await ensureMediaAudioSession();
      final player = _audioPlayer;

      // Ensure local Husary file is on disk (word timings strictly match Al-Husary)
      await ensureAyahDownloaded(surah, ayah, qari: QariCatalog.husary);
      if (session != _sessionId) {
        _isPreparingNewTrack = false;
        return;
      }

      // 2. Fetch/resolve cached 64kbps Husary file AudioSource
      final source =
          await createAyahAudioSource(surah, ayah, qari: QariCatalog.husary);
      if (session != _sessionId) {
        _isPreparingNewTrack = false;
        return;
      }

      int startMs = 0;
      int endMs = 2000;
      if (targetWord != null) {
        startMs = targetWord.startMs;
        endMs = endWord?.endMs ?? targetWord.endMs;
      } else if (ayahTiming != null && ayahTiming.words.isNotEmpty) {
        final last = ayahTiming.words.last;
        startMs = last.startMs;
        endMs = last.endMs;
      } else {
        // Fallback: estimate bounded word slice
        startMs = (wordIndex * 600).clamp(0, 30000);
        final span = (lastWordTarget - wordIndex + 1).clamp(1, 10);
        endMs = startMs + (span * 750);
      }

      // In ClippingAudioSource, player position starts at 0ms and ends at clipDurationMs!
      final int clipDurationMs = (endMs - startMs).clamp(200, 180000);
      _targetWordEndMs = clipDurationMs;

      if (session != _sessionId) {
        _isPreparingNewTrack = false;
        return;
      }

      AudioSource wordSource = source;
      if (source is UriAudioSource) {
        wordSource = ClippingAudioSource(
          child: source,
          start: Duration(milliseconds: startMs),
          end: Duration(milliseconds: endMs),
        );
      }

      await player.setAudioSources([wordSource]);
      if (session != _sessionId) {
        _isPreparingNewTrack = false;
        return;
      }

      _isPreparingNewTrack = false;
      _setBuffering(false);
      _setPlaying(true);
      _setWordIndex(wordIndex);

      // Safety timeout: guarantees playback stops even if ExoPlayer drops EOF or completed event
      _singleWordSafetyTimer?.cancel();
      _singleWordSafetyTimer =
          Timer(Duration(milliseconds: clipDurationMs + 300), () {
        if (_isSingleWordMode) {
          unawaited(stop());
        }
      });

      // Single-word playback uses normal 1.0x speed so pronunciation stays clear
      await player.setSpeed(1.0);
      await player.play();
    } on PlatformException catch (e, stack) {
      _isPreparingNewTrack = false;
      if (session == _sessionId) {
        log('PlatformException in playWord: ${e.message}',
            name: 'VerseAudioPlayer', error: e, stackTrace: stack);
        _resetStopped(triggerError: true);
      }
    } catch (e, stack) {
      _isPreparingNewTrack = false;
      if (session == _sessionId) {
        log('Error playing word $surah:$ayah:$wordIndex: $e',
            name: 'VerseAudioPlayer', error: e, stackTrace: stack);
        _resetStopped(triggerError: true);
      }
    }
  }

  /// Plays [ayah] in [surah] in the requested [modeOverride] (or active mode)
  /// with gapless 0ms playlist queuing across Arabic and/or Tier 1 Studio translation
  /// audio (`id`, `en`, `ur`, `fa`), and seamless Tier 2 Multi-Language TTS for all
  /// other 18+ international languages (`ms`, `tr`, `fr`, `es`, `de`, `ja`, `ko`, etc.).
  Future<void> play({
    required int surah,
    required int ayah,
    required bool continuous,
    QuranAudioPlaybackMode? modeOverride,
  }) async {
    final int session = ++_sessionId;
    final effectiveMode = modeOverride ?? QuranAudioService.instance.playbackMode;
    final activeEdition = QuranTranslationService.instance.currentEdition;
    final studioPack = QuranTranslationAudioCatalog.packForLanguage(
      activeEdition.languageCode,
    );
    final bool useTtsForTranslation =
        effectiveMode.includesTranslation && studioPack == null;

    _isPreparingNewTrack = true;
    _playlistTracks = [];
    _completeHybridArabicSegment();
    unawaited(TranslationVoiceTtsService.instance.stop());

    // Synchronously stop any active audio immediately so no old playback or
    // position callbacks leak through while loading the new verse.
    try {
      _player?.stop();
    } catch (_) {}

    // Fast-path resume if this exact Ayah & mode were paused (non-TTS, non-single-word)
    if (!_isSingleWordMode &&
        !useTtsForTranslation &&
        !_isTtsOrchestrated &&
        _player != null &&
        _activePlaybackMode == effectiveMode &&
        _currentSurah == surah &&
        _currentAyah == ayah &&
        _player!.processingState == ProcessingState.ready &&
        !_player!.playing) {
      _isContinuous = continuous;
      _isPreparingNewTrack = false;
      await resume();
      return;
    }

    _activePlaybackMode = effectiveMode;
    _isSingleWordMode = false;
    _isTtsOrchestrated = false;
    _targetWordIndex = null;
    _targetWordEndMs = null;
    _isPaused = false;
    _currentSurah = surah;
    _currentAyah = ayah;
    _isContinuous = continuous;
    _playlistSurah = surah;

    _setTranslationSegment(effectiveMode == QuranAudioPlaybackMode.indonesianTranslationOnly);
    _setVerse(surah, ayah);
    _setWordIndex(effectiveMode == QuranAudioPlaybackMode.indonesianTranslationOnly ? null : 0);
    _setBuffering(true);
    _setPlaying(false);

    // Pre-warm Surah timing in background when Arabic track is active
    if (effectiveMode.includesArabic) {
      unawaited(QuranTimingService.instance.ensureSurahLoaded(surah));
    }
    unawaited(QuranAudioHandler.ensureInitialized());

    try {
      await ensureMediaAudioSession();
      final int maxAyahs = QuranMetadata.getAyahCount(surah);

      final activeQari = QuranAudioService.instance.selectedQari;
      final loopCfg = QuranAudioService.instance.loopConfig;
      final bool useLoopRange = loopCfg.enabled && loopCfg.surah == surah;

      // Determine ayah span
      final List<int> ayahs;
      if (useLoopRange) {
        final int clampedStart = loopCfg.startAyah.clamp(1, maxAyahs);
        final int clampedEnd = loopCfg.endAyah.clamp(clampedStart, maxAyahs);
        final int startAt =
            (ayah >= clampedStart && ayah <= clampedEnd) ? ayah : clampedStart;
        ayahs = [for (int a = startAt; a <= clampedEnd; a++) a];
      } else {
        ayahs = continuous
            ? [for (int a = ayah; a <= maxAyahs; a++) a]
            : [ayah];
      }

      // Tier 2 Multi-Language TTS path (covers all 18+ international languages without
      // dedicated studio MP3/M4A packs, in both "Translation Only" and "Arabic + Translation" modes)
      if (useTtsForTranslation) {
        await _playWithTtsOrchestration(
          session: session,
          surah: surah,
          ayahs: ayahs,
          effectiveMode: effectiveMode,
          edition: activeEdition,
          activeQari: activeQari,
        );
        return;
      }

      final player = _audioPlayer;

      // Tier 1 Gapless `just_audio` playlist (Arabic-only, Studio Translation-only, or Bilingual)
      final tracks = <_PlaylistTrackItem>[
        for (final a in ayahs) ...[
          if (effectiveMode.includesArabic)
            _PlaylistTrackItem(surah: surah, ayah: a, isTranslation: false),
          if (effectiveMode.includesTranslation)
            _PlaylistTrackItem(surah: surah, ayah: a, isTranslation: true),
        ],
      ];
      _playlistTracks = tracks;
      _playlistSurah = surah;

      if (tracks.isNotEmpty) {
        await _ensureTrackCached(tracks.first);
      }
      if (session != _sessionId) {
        _isPreparingNewTrack = false;
        return;
      }

      final sources = await Future.wait(
        tracks.map((t) => t.isTranslation
            ? createTranslationAudioSource(t.surah, t.ayah, pack: studioPack)
            : createAyahAudioSource(t.surah, t.ayah, qari: activeQari)),
      );
      if (session != _sessionId) {
        _isPreparingNewTrack = false;
        return;
      }

      try {
        await player.stop();
      } catch (_) {}
      if (session != _sessionId) {
        _isPreparingNewTrack = false;
        return;
      }

      await player.setAudioSources(
        sources,
        initialIndex: 0,
        initialPosition: Duration.zero,
      );
      await player.setShuffleModeEnabled(false);
      await player.setLoopMode(LoopMode.off);
      await player.setSpeed(QuranAudioService.instance.playbackSpeed);

      if (session != _sessionId) {
        _isPreparingNewTrack = false;
        return;
      }

      _isPreparingNewTrack = false;
      _setBuffering(false);
      _setPlaying(true);
      final firstTrack = tracks.first;
      _setTranslationSegment(firstTrack.isTranslation);
      _setWordIndex(firstTrack.isTranslation ? null : 0);

      // Pre-cache upcoming track in background
      if (tracks.length > 1) {
        unawaited(_ensureTrackCached(tracks[1]));
      }

      await player.play();
    } catch (e, stack) {
      _isPreparingNewTrack = false;
      if (session == _sessionId) {
        // Resilient fallback: if Tier 1 studio translation stream fails (e.g. offline),
        // seamlessly speak the cached verse translation text via Multi-Language TTS!
        if (effectiveMode == QuranAudioPlaybackMode.indonesianTranslationOnly &&
            !useTtsForTranslation) {
          log('Studio translation audio failed for $surah:$ayah ($e); falling back to TTS',
              name: 'VerseAudioPlayer');
          final int maxAyahs = QuranMetadata.getAyahCount(surah);
          final fallbackAyahs = continuous
              ? [for (int a = ayah; a <= maxAyahs; a++) a]
              : [ayah];
          await _playWithTtsOrchestration(
            session: session,
            surah: surah,
            ayahs: fallbackAyahs,
            effectiveMode: effectiveMode,
            edition: activeEdition,
            activeQari: QuranAudioService.instance.selectedQari,
          );
          return;
        }
        log('Error playing $surah:$ayah: $e',
            name: 'VerseAudioPlayer', error: e, stackTrace: stack);
        _resetStopped(triggerError: true);
      }
    }
  }

  /// Orchestrates verse-by-verse playback when the active translation language uses
  /// Tier 2 Multi-Language TTS (supports both Translation-Only and Arabic -> Translation).
  Future<void> _playWithTtsOrchestration({
    required int session,
    required int surah,
    required List<int> ayahs,
    required QuranAudioPlaybackMode effectiveMode,
    required TranslationEdition edition,
    required QariReciter activeQari,
  }) async {
    _isTtsOrchestrated = true;
    _playlistSurah = surah;

    try {
      for (int i = 0; i < ayahs.length; i++) {
        if (session != _sessionId || _isPaused) return;
        final int a = ayahs[i];

        _currentSurah = surah;
        _currentAyah = a;
        _setVerse(surah, a);

        // Start fetching translation text immediately (in parallel with Arabic recitation!)
        final Future<String?> transTextFuture = QuranTranslationService.instance
            .getTranslation(surah, a, edition: edition);

        // Step 1: Arabic Qari recitation (if bilingual mode)
        if (effectiveMode.includesArabic) {
          _isPreparingNewTrack = true;
          _setTranslationSegment(false);
          _setWordIndex(0);
          _setBuffering(true);

          final arabicTrack = _PlaylistTrackItem(
            surah: surah,
            ayah: a,
            isTranslation: false,
          );
          _playlistTracks = [arabicTrack];

          await ensureAyahDownloaded(surah, a, qari: activeQari);
          if (session != _sessionId || _isPaused) return;

          final source = await createAyahAudioSource(
            surah,
            a,
            qari: activeQari,
          );
          if (session != _sessionId || _isPaused) return;

          // Pre-warm next ayah Qari audio in background
          if (i + 1 < ayahs.length) {
            unawaited(
              ensureAyahDownloaded(surah, ayahs[i + 1], qari: activeQari),
            );
          }

          final player = _audioPlayer;
          try {
            await player.stop();
          } catch (_) {}
          if (session != _sessionId || _isPaused) return;

          final arabicDone = Completer<void>();
          _hybridArabicCompleter = arabicDone;

          await player.setAudioSources(
            [source],
            initialIndex: 0,
            initialPosition: Duration.zero,
          );
          await player.setShuffleModeEnabled(false);
          await player.setLoopMode(LoopMode.off);
          await player.setSpeed(QuranAudioService.instance.playbackSpeed);
          if (session != _sessionId || _isPaused) return;

          _isPreparingNewTrack = false;
          _setBuffering(false);
          _setPlaying(true);

          await player.play();
          await arabicDone.future;

          try {
            await player.stop();
          } catch (_) {}
          if (session != _sessionId || _isPaused) return;
        }

        // Step 2: Speak translated verse via Multi-Language TTS
        _isPreparingNewTrack = false;
        _playlistTracks = [
          _PlaylistTrackItem(surah: surah, ayah: a, isTranslation: true),
        ];
        _setTranslationSegment(true);
        _setWordIndex(null);

        final transText = await transTextFuture;
        if (session != _sessionId || _isPaused) return;

        _setBuffering(false);
        _setPlaying(true);

        if (transText != null && transText.trim().isNotEmpty) {
          final completed = await TranslationVoiceTtsService.instance.speak(
            text: transText,
            languageCode: edition.languageCode,
            rate: QuranAudioService.instance.playbackSpeed,
            volume: _volume,
          );
          if (!completed || session != _sessionId || _isPaused) return;
        }

        // Pre-fetch next surah's translations when reaching the last ayah
        if (i + 1 == ayahs.length && surah < 114) {
          unawaited(
            QuranTranslationService.instance
                .getTranslation(surah + 1, 1, edition: edition),
          );
        } else if (i + 1 < ayahs.length) {
          await Future<void>.delayed(const Duration(milliseconds: 220));
        }
      }

      if (session == _sessionId && !_isPaused) {
        _isTtsOrchestrated = false;
        _handleTrackComplete();
      }
    } catch (e, stack) {
      _isPreparingNewTrack = false;
      _isTtsOrchestrated = false;
      if (session == _sessionId) {
        log('Error in TTS orchestration $surah: $e',
            name: 'VerseAudioPlayer', error: e, stackTrace: stack);
        _resetStopped(triggerError: true);
      }
    }
  }

  /// Real-time position listener for word-by-word tracking & track completion.
  void _handlePosition(Duration pos) {
    if (_isPaused || !isPlaying || !(_player?.playing ?? false)) return;
    final procState = _player?.processingState;
    if (procState != ProcessingState.ready &&
        !(procState == ProcessingState.buffering && pos.inMilliseconds > 0)) {
      return;
    }

    // Single-word mode: stop cleanly when target word end timestamp is reached
    if (_isSingleWordMode) {
      final int posMs = pos.inMilliseconds;
      if (_targetWordEndMs != null && posMs >= _targetWordEndMs!) {
        stop();
      }
      return;
    }

    if (_playlistTracks.isEmpty) return;

    final int playerIndex =
        _player?.currentIndex ?? (_playlistTracks.length == 1 ? 0 : -1);
    if (playerIndex < 0 || playerIndex >= _playlistTracks.length) {
      return;
    }

    final track = _playlistTracks[playerIndex];
    final int playingAyah = track.ayah;
    final int playingSurah = _playlistSurah ?? track.surah;
    final bool isTerminalTrack = playerIndex >= _playlistTracks.length - 1;

    _setTranslationSegment(track.isTranslation);

    // Synchronize current Ayah state with the exact track playing in hardware
    if (_currentAyah != playingAyah || _currentSurah != playingSurah) {
      _currentAyah = playingAyah;
      _currentSurah = playingSurah;
      _setVerse(playingSurah, playingAyah);
    }

    final int posMs = pos.inMilliseconds;
    final bool hasExactWordTiming = !track.isTranslation &&
        QuranAudioService.instance.selectedQari.supportsWordTiming;

    // Hybrid Arabic -> TTS mode: complete Arabic segment when end is reached so TTS starts promptly.
    if (_isTtsOrchestrated && !track.isTranslation) {
      if (hasExactWordTiming) {
        final ayahTiming = QuranTimingService.instance
            .getCachedAyahTiming(playingSurah, playingAyah);
        if (ayahTiming != null && ayahTiming.words.isNotEmpty) {
          final lastWordEndMs = ayahTiming.words.last.endMs;
          if (posMs >= lastWordEndMs + 80) {
            _completeHybridArabicSegment();
            return;
          }
        }
      } else {
        final int? durationMs = _player?.duration?.inMilliseconds;
        if (durationMs != null && durationMs > 0 && posMs >= durationMs - 80) {
          _completeHybridArabicSegment();
          return;
        }
      }
    } else if (!_isContinuous) {
      // Single-ayah mode (note: bilingual mode has 2 tracks for 1 ayah, so only stop on terminal track):
      if (isTerminalTrack) {
        if (hasExactWordTiming) {
          final ayahTiming = QuranTimingService.instance
              .getCachedAyahTiming(playingSurah, playingAyah);
          if (ayahTiming != null && ayahTiming.words.isNotEmpty) {
            final lastWordEndMs = ayahTiming.words.last.endMs;
            if (posMs >= lastWordEndMs + 80) {
              stop();
              return;
            }
          }
        } else {
          final int? durationMs = _player?.duration?.inMilliseconds;
          if (durationMs != null && durationMs > 0 && posMs >= durationMs - 80) {
            stop();
            return;
          }
        }
      }
    } else if (isTerminalTrack && !_isAdvancingSurah && !_isHandlingComplete) {
      // Continuous / A-B loop mode at final queued track:
      final ayahTiming = hasExactWordTiming
          ? QuranTimingService.instance
              .getCachedAyahTiming(playingSurah, playingAyah)
          : null;
      final int? lastWordEndMs =
          (ayahTiming != null && ayahTiming.words.isNotEmpty)
              ? ayahTiming.words.last.endMs
              : null;
      final int? durationMs = _player?.duration?.inMilliseconds;
      final bool finishedByTiming =
          lastWordEndMs != null && posMs >= lastWordEndMs + 80;
      final bool finishedByDuration =
          durationMs != null && durationMs > 0 && posMs >= durationMs - 120;
      if (finishedByTiming || finishedByDuration) {
        _handleTrackComplete();
        return;
      }
    }

    // During Indonesian translation playback, highlight the whole ayah without Arabic word cursor.
    if (track.isTranslation) {
      if (_activeWordIndex != null) {
        _setWordIndex(null);
      }
      return;
    }

    // Continuous Arabic recitation mode: lookup active word index.
    int? activeIdx = hasExactWordTiming
        ? QuranTimingService.instance.getActiveWordIndexAtMs(
            surah: playingSurah,
            ayah: playingAyah,
            positionMs: posMs,
          )
        : null;

    if (activeIdx == null) {
      if (QuranTimingService.instance.getSurahTiming(playingSurah) == null) {
        unawaited(QuranTimingService.instance.ensureSurahLoaded(playingSurah));
      }
      final duration = _player?.duration;
      final ayahTiming = QuranTimingService.instance
          .getCachedAyahTiming(playingSurah, playingAyah);
      final int wordCount = (ayahTiming != null && ayahTiming.words.isNotEmpty)
          ? ayahTiming.words.length
          : 8;
      final int totalMs = (duration != null && duration.inMilliseconds > 0)
          ? duration.inMilliseconds
          : (wordCount * 600);
      if (totalMs > 0 && wordCount > 0) {
        activeIdx =
            ((posMs / totalMs) * wordCount).floor().clamp(0, wordCount - 1);
      }
    }

    if (activeIdx != null && _activeWordIndex != activeIdx) {
      _setWordIndex(activeIdx);
    }
  }

  void _handleTrackComplete() {
    final now = DateTime.now().millisecondsSinceEpoch / 1000.0;
    if (_isHandlingComplete ||
        (now - _lastCompleteTime) < 0.2 ||
        _isAdvancingSurah) return;
    _isHandlingComplete = true;
    _lastCompleteTime = now;

    try {
      if (_isSingleWordMode || !_isContinuous) {
        stop();
        return;
      }

      final surah = _currentSurah;
      final ayah = _currentAyah;
      if (surah == null || ayah == null) {
        stop();
        return;
      }

      // Check active A–B loop range before moving to next Surah
      final loopCfg = QuranAudioService.instance.loopConfig;
      if (loopCfg.enabled && loopCfg.surah == surah) {
        final nextDone = loopCfg.completedRepeats + 1;
        if (loopCfg.repeatTotal == 0 || nextDone < loopCfg.repeatTotal) {
          QuranAudioService.instance.setLoopConfig(
            loopCfg.copyWith(completedRepeats: nextDone),
          );
          _isAdvancingSurah = true;
          unawaited(() async {
            try {
              await play(
                surah: loopCfg.surah,
                ayah: loopCfg.startAyah,
                continuous: true,
                modeOverride: _activePlaybackMode,
              );
            } finally {
              _isAdvancingSurah = false;
              _isHandlingComplete = false;
            }
          }());
          return;
        } else {
          QuranAudioService.instance.clearLoop();
          stop();
          return;
        }
      }

      if (QuranAudioService.instance.stopAfterSurah) {
        QuranAudioService.instance.setStopAfterCurrentSurah(false);
        stop();
        return;
      }

      final maxAyahs = QuranMetadata.getAyahCount(surah);

      final next = QuranMetadata.getNextAyah(surah, ayah);
      if (ayah >= maxAyahs && next != null) {
        _isAdvancingSurah = true;
        unawaited(() async {
          try {
            await play(
              surah: next.$1,
              ayah: next.$2,
              continuous: true,
              modeOverride: _activePlaybackMode,
            );
          } finally {
            _isAdvancingSurah = false;
            _isHandlingComplete = false;
          }
        }());
        return;
      }

      stop();
    } finally {
      if (!_isAdvancingSurah) {
        _isHandlingComplete = false;
      }
    }
  }

  /// Pauses playback and clears active word highlight while retaining resume state.
  Future<void> pause() async {
    try {
      _isPaused = true;
      _pausedSurah = _currentSurah;
      _pausedAyah = _currentAyah;
      _pausedWordIndex = _activeWordIndex;
      if (_isTtsOrchestrated) {
        _sessionId++;
        _isTtsOrchestrated = false;
        _completeHybridArabicSegment();
        await TranslationVoiceTtsService.instance.stop();
      }
      await _player?.pause();
    } catch (e) {
      log('Error pausing: $e', name: 'VerseAudioPlayer');
    }
    _setPlaying(false);
    _setBuffering(false);
    if (_player != null && !_isSingleWordMode) {
      QuranAudioHandler.instance.syncPlaybackState(
        player: _player!,
        isPlaying: false,
        isBuffering: false,
      );
    }
  }

  /// Resumes playback from the exact paused position.
  Future<void> resume() async {
    try {
      final bool needsTtsRestart = _activePlaybackMode.includesTranslation &&
          QuranTranslationAudioCatalog.activeStudioPack == null &&
          _pausedSurah != null &&
          _pausedAyah != null;
      if (needsTtsRestart) {
        await play(
          surah: _pausedSurah!,
          ayah: _pausedAyah!,
          continuous: _isContinuous,
          modeOverride: _activePlaybackMode,
        );
        return;
      }
      await ensureMediaAudioSession();
      _isPaused = false;
      _setBuffering(false);
      _setPlaying(true);
      if (_pausedWordIndex != null) {
        _setWordIndex(_pausedWordIndex);
      }
      if (_player != null && !_isSingleWordMode) {
        QuranAudioHandler.instance.syncPlaybackState(
          player: _player!,
          isPlaying: true,
          isBuffering: false,
        );
      }
      await _audioPlayer.setSpeed(QuranAudioService.instance.playbackSpeed);
      await _audioPlayer.play();
    } catch (e, stack) {
      log('Error resuming: $e',
          name: 'VerseAudioPlayer', error: e, stackTrace: stack);
      _resetStopped(triggerError: true);
    }
  }

  /// Stops playback and clears all active audio states.
  Future<void> stop() async {
    _sessionId++;
    _isTtsOrchestrated = false;
    _completeHybridArabicSegment();
    unawaited(TranslationVoiceTtsService.instance.stop());
    _singleWordSafetyTimer?.cancel();
    _singleWordSafetyTimer = null;
    final bool wasPlaying = _isPlaying;
    _isPlaying = false;
    _isBuffering = false;
    if (wasPlaying) {
      onPlayingChanged?.call(false);
    }
    _isSingleWordMode = false;
    _notifyProgress();
    try {
      await _player?.stop();
    } catch (e) {
      log('Error stopping: $e', name: 'VerseAudioPlayer');
    }
    _resetStopped();
  }

  void _resetStopped({bool triggerError = false}) {
    _isTtsOrchestrated = false;
    _completeHybridArabicSegment();
    _singleWordSafetyTimer?.cancel();
    _singleWordSafetyTimer = null;
    final bool wasPlaying = _isPlaying;
    _isPlaying = false;
    _isPaused = false;
    _targetWordIndex = null;
    _targetWordEndMs = null;
    _pausedSurah = null;
    _pausedAyah = null;
    _pausedWordIndex = null;
    _currentSurah = null;
    _currentAyah = null;
    _playlistTracks = [];
    _playlistSurah = null;
    _setTranslationSegment(false);

    _activeWordIndex = null;
    _activeAyah = null;
    _activeSurah = null;
    _isBuffering = false;
    if (wasPlaying) {
      onPlayingChanged?.call(false);
    }
    _isSingleWordMode = false;
    _notifyProgress();
    QuranAudioHandler.instance.resetState();

    if (triggerError) {
      AppState.instance
          .triggerAudioError(QuranTimingService.instance.lastFailureReason);
    }
  }

  /// Skips to the next Ayah in the Surah or subsequent Surah.
  Future<void> skipToNextAyah() async {
    if (_isTtsOrchestrated) {
      final s = _currentSurah;
      final a = _currentAyah;
      if (s != null && a != null) {
        final next = QuranMetadata.getNextAyah(s, a);
        if (next != null) {
          await play(
            surah: next.$1,
            ayah: next.$2,
            continuous: _isContinuous,
            modeOverride: _activePlaybackMode,
          );
        }
      }
      return;
    }
    final player = _player;
    if (player == null) return;
    final int? curIdx = player.currentIndex;
    if (curIdx != null &&
        curIdx >= 0 &&
        curIdx < _playlistTracks.length) {
      final int curAyah = _playlistTracks[curIdx].ayah;
      final int nextIdx = _playlistTracks.indexWhere(
        (t) => t.ayah != curAyah,
        curIdx + 1,
      );
      if (nextIdx != -1) {
        await player.seek(Duration.zero, index: nextIdx);
        return;
      }
    }
    if (player.hasNext) {
      await player.seekToNext();
    } else {
      final s = _currentSurah;
      final a = _currentAyah;
      if (s != null && a != null) {
        final next = QuranMetadata.getNextAyah(s, a);
        if (next != null) {
          await play(
            surah: next.$1,
            ayah: next.$2,
            continuous: true,
            modeOverride: _activePlaybackMode,
          );
        }
      }
    }
  }

  /// Skips to the previous Ayah in the Surah or prior Surah.
  Future<void> skipToPreviousAyah() async {
    if (_isTtsOrchestrated) {
      final s = _currentSurah;
      final a = _currentAyah;
      if (s != null && a != null) {
        if (a > 1) {
          await play(
            surah: s,
            ayah: a - 1,
            continuous: _isContinuous,
            modeOverride: _activePlaybackMode,
          );
        } else if (s > 1) {
          final prevSurah = s - 1;
          final prevMax = QuranMetadata.getAyahCount(prevSurah);
          await play(
            surah: prevSurah,
            ayah: prevMax,
            continuous: _isContinuous,
            modeOverride: _activePlaybackMode,
          );
        }
      }
      return;
    }
    final player = _player;
    if (player == null) return;
    final int? curIdx = player.currentIndex;
    if (curIdx != null &&
        curIdx >= 0 &&
        curIdx < _playlistTracks.length) {
      final int curAyah = _playlistTracks[curIdx].ayah;
      // Jump to start of previous distinct ayah in queued list if available
      for (int i = curIdx - 1; i >= 0; i--) {
        if (_playlistTracks[i].ayah != curAyah) {
          final int targetAyah = _playlistTracks[i].ayah;
          final int startIdx = _playlistTracks.indexWhere(
            (t) => t.ayah == targetAyah,
          );
          await player.seek(
            Duration.zero,
            index: startIdx >= 0 ? startIdx : i,
          );
          return;
        }
      }
    }
    if (player.hasPrevious) {
      await player.seekToPrevious();
    } else {
      final s = _currentSurah;
      final a = _currentAyah;
      if (s != null && a != null) {
        if (a > 1) {
          await play(
            surah: s,
            ayah: a - 1,
            continuous: true,
            modeOverride: _activePlaybackMode,
          );
        } else if (s > 1) {
          final prevSurah = s - 1;
          final prevMax = QuranMetadata.getAyahCount(prevSurah);
          await play(
            surah: prevSurah,
            ayah: prevMax,
            continuous: true,
            modeOverride: _activePlaybackMode,
          );
        }
      }
    }
  }

  Future<void> dispose() async {
    await stop();
    cancelAllSubscriptions();
    try {
      await _player?.dispose();
    } catch (_) {}
    _player = null;
  }
}
