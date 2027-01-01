// Global application state singleton.
//
// Manages all user-configurable settings (language, theme, font size,
// blur mode, auto-scroll) and exposes the active [ThemeColors]
// palette. All UI widgets listen to this via [ChangeNotifier].
//
// Design: Zero-persistence — settings reset on app restart.
// This keeps the codebase dependency-free and startup instant.

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'dart:ui' as ui;
import 'package:recite_quran/recite_quran.dart' as rq;
import 'package:shared_preferences/shared_preferences.dart';
import 'highlighting_controller.dart';
import 'platform_utils.dart';
import 'prayer_flow_models.dart';
import '../audio/quran_audio_service.dart';

// Supported UI international languages: Indonesia, English, Arabic, Malay, Turkish, Urdu, French, Russian.
enum AppLanguage { id, en, ar, ms, tr, ur, fr, ru }

// Application Mode: Word Checker (Sherpa) vs Tajweed (Muaalem)
enum AppMode { wordChecker, tajweed }

// Available color themes: White and Black.
enum AppTheme { white, black }

// Action taken when pressing the TV remote dedicated Voice/Mic key.
enum TvRemoteMicAction { auto, recite, search }

// Failure reasons for audio streaming & API fetch.
enum AudioFailureReason {
  networkOffline,
  serverUnavailable,
  rateLimited,
  unknown,
}

/// Real-time Sherpa ASR model download progress tracker for Web.
class ModelDownloadProgress {
  final bool isDownloading;
  final double progress;
  final int loadedBytes;
  final int totalBytes;

  const ModelDownloadProgress({
    this.isDownloading = false,
    this.progress = 0.0,
    this.loadedBytes = 0,
    this.totalBytes = 72705392,
  });

  double get loadedMB => loadedBytes / (1024 * 1024);
  double get totalMB => totalBytes / (1024 * 1024);
  int get percent => (progress * 100).clamp(0, 100).toInt();
}

/// Data payload for modern floating slide-up banners across the app.
class AppBannerInfo {
  final String id;
  final String messageAr;
  final String messageEn;
  final String? messageId;
  final IconData icon;
  final Color Function(ThemeColors c, bool isDark)? customColor;
  final bool isWarning;
  final Duration? customDuration;
  final String? actionLabelAr;
  final String? actionLabelEn;
  final String? actionLabelId;
  final void Function(BuildContext context)? onActionTap;

  const AppBannerInfo({
    required this.id,
    required this.messageAr,
    required this.messageEn,
    this.messageId,
    required this.icon,
    this.customColor,
    this.isWarning = false,
    this.customDuration,
    this.actionLabelAr,
    this.actionLabelEn,
    this.actionLabelId,
    this.onActionTap,
  });

  String resolve(AppState app) {
    if (app.isIndonesian) {
      return messageId ?? messageEn;
    }
    return messageEn;
  }

  String? resolveActionLabel(AppState app) {
    if (app.isIndonesian) return actionLabelId ?? actionLabelEn;
    if (app.isArabic) return actionLabelAr ?? actionLabelEn;
    return actionLabelEn;
  }
}

class AppState extends ChangeNotifier {
  AppState._() {
    // Initialize default language from the device's OS setting (default to id, or en if device is en).
    final deviceLang = ui.PlatformDispatcher.instance.locale.languageCode;
    _lang = (deviceLang == 'en') ? AppLanguage.en : AppLanguage.id;
    languageNotifier = ValueNotifier<AppLanguage>(_lang);
    themeNotifier = ValueNotifier<AppTheme>(_theme);
    HighlightingController.onAutoSavePosition = (surah, ayah) {
      saveLastPosition(surah, ayah);
    };
  }

  /// Singleton instance — accessed everywhere as `AppState.instance`.
  static final AppState instance = AppState._();

  /// Dedicated ValueNotifiers for fine-grained reactivity without rebuilding the entire app tree.
  late final ValueNotifier<AppLanguage> languageNotifier;
  late final ValueNotifier<AppTheme> themeNotifier;
  final ValueNotifier<AppMode> modeNotifier =
      ValueNotifier<AppMode>(AppMode.wordChecker);
  final ValueNotifier<AppBannerInfo?> bannerNotifier =
      ValueNotifier<AppBannerInfo?>(null);

  /// Global Mi-Tahfiz Toybox Glossy Kids Mode state (synced across Hafiz Hub,
  /// Listen, Practice, Sambung/Tebak Ayat, Stage 5 MHQ & Kitabah Studio).
  final ValueNotifier<bool> tahfizKidsModeNotifier = ValueNotifier<bool>(false);
  final ValueNotifier<bool> tahfizModeChosenNotifier =
      ValueNotifier<bool>(false);
  final ValueNotifier<int> kidsStatsVersionNotifier = ValueNotifier<int>(0);

  bool _tahfizKidsMode = false;
  bool _hasChosenTahfizMode = false;
  int _kidsXp = 0;
  int _kidsCoins = 50;
  int _kidsStreak = 0;
  int _kidsHearts = 3;

  bool get isKidsMode => _tahfizKidsMode;
  bool get hasChosenTahfizMode => _hasChosenTahfizMode;
  int get kidsXp => _kidsXp;
  int get kidsCoins => _kidsCoins;
  int get kidsStreak => _kidsStreak;
  int get kidsHearts => _kidsHearts;
  int get kidsLevel => (_kidsXp ~/ 250) + 1;

  Future<void> setTahfizKidsMode(
    bool enabled, {
    bool markChosen = true,
  }) async {
    _tahfizKidsMode = enabled;
    tahfizKidsModeNotifier.value = enabled;
    if (markChosen) {
      _hasChosenTahfizMode = true;
      tahfizModeChosenNotifier.value = true;
    }
    notifyListeners();
    try {
      final prefs = await _getPrefs();
      await prefs.setBool('tahfiz_kids_mode_v1', enabled);
      if (markChosen) {
        await prefs.setBool('tahfiz_mode_chosen_v1', true);
      }
    } catch (_) {}
  }

  Future<void> awardKidsProgress({
    int xp = 0,
    int coins = 0,
    int streakDelta = 0,
    int heartDelta = 0,
    bool resetStreak = false,
    bool refillHearts = false,
  }) async {
    _kidsXp = (_kidsXp + xp).clamp(0, 999999);
    _kidsCoins = (_kidsCoins + coins).clamp(0, 999999);
    _kidsStreak = resetStreak ? 0 : (_kidsStreak + streakDelta).clamp(0, 9999);
    _kidsHearts =
        refillHearts ? 3 : (_kidsHearts + heartDelta).clamp(0, 3);
    kidsStatsVersionNotifier.value++;
    notifyListeners();
    try {
      final prefs = await _getPrefs();
      await prefs.setInt('tahfiz_kids_xp_v1', _kidsXp);
      await prefs.setInt('tahfiz_kids_coins_v1', _kidsCoins);
      await prefs.setInt('tahfiz_kids_streak_v1', _kidsStreak);
      await prefs.setInt('tahfiz_kids_hearts_v1', _kidsHearts);
    } catch (_) {}
  }

  /// Web AI model download progress notifier (fine-grained reactive updates).
  final ValueNotifier<ModelDownloadProgress> modelDownloadNotifier =
      ValueNotifier<ModelDownloadProgress>(const ModelDownloadProgress());

  void updateModelDownloadProgress({
    required int loaded,
    required int total,
    required double fraction,
  }) {
    modelDownloadNotifier.value = ModelDownloadProgress(
      isDownloading: fraction < 1.0,
      progress: fraction,
      loadedBytes: loaded,
      totalBytes: total > 0 ? total : 72705392,
    );
  }

  void startModelDownload() {
    modelDownloadNotifier.value = const ModelDownloadProgress(
      isDownloading: true,
      progress: 0.0,
      loadedBytes: 0,
      totalBytes: 72705392,
    );
  }

  void completeModelDownload() {
    modelDownloadNotifier.value = const ModelDownloadProgress(
      isDownloading: false,
      progress: 1.0,
      loadedBytes: 72705392,
      totalBytes: 72705392,
    );
  }

  void resetModelDownload() {
    modelDownloadNotifier.value = const ModelDownloadProgress();
  }

  SharedPreferences? _prefs;

  Future<SharedPreferences> _getPrefs() async {
    return _prefs ??= await SharedPreferences.getInstance();
  }

  // ── Language ───────────────────────────────────────────────────────────────

  late AppLanguage _lang;
  AppLanguage get lang => _lang;
  bool get isIndonesian => _lang == AppLanguage.id;
  bool get isEnglish => _lang == AppLanguage.en;
  bool get isArabic => _lang == AppLanguage.ar;
  bool get isRtlLanguage => _lang == AppLanguage.ar || _lang == AppLanguage.ur;

  void toggleLanguage() async {
    final nextIndex = (_lang.index + 1) % AppLanguage.values.length;
    setLanguage(AppLanguage.values[nextIndex]);
  }

  void setLanguage(AppLanguage language) async {
    if (_lang == language) return;
    _lang = language;
    languageNotifier.value = _lang;
    notifyListeners();
    final prefs = await _getPrefs();
    await prefs.setString('lang', _lang.name);
  }

  // ── Mode ───────────────────────────────────────────────────────────────────

  AppMode currentMode = AppMode.wordChecker;
  int tajweedClickCount = 0;
  bool get hasClickedTajweedWord => tajweedClickCount >= 10;
  final ValueNotifier<bool> hasClickedTajweedNotifier = ValueNotifier(false);

  void setMode(AppMode mode) {
    if (currentMode != mode) {
      currentMode = mode;
      modeNotifier.value = mode;
      notifyListeners();
    }
  }

  Future<void> markTajweedWordClicked() async {
    if (tajweedClickCount < 10) {
      tajweedClickCount++;
      if (tajweedClickCount >= 10) {
        hasClickedTajweedNotifier.value = true;
      }
      notifyListeners();
      final prefs = await _getPrefs();
      await prefs.setInt('tajweed_click_count', tajweedClickCount);
    }
  }

  // ── Maglis Community Tap Tracking ──────────────────────────────────────────

  int maglisCommunityTapCount = 0;
  bool get showMaglisNewBadge => maglisCommunityTapCount < 5;

  String _maglisUserName = '';
  String get maglisUserName => _maglisUserName;

  String _profileDisplayName = '';
  String get profileDisplayName => _profileDisplayName;

  bool _mistakeAlertEnabled = true;
  bool get mistakeAlertEnabled => _mistakeAlertEnabled;

  Future<void> setMistakeAlertEnabled(bool value) async {
    if (_mistakeAlertEnabled == value) return;
    _mistakeAlertEnabled = value;
    notifyListeners();
    final prefs = await _getPrefs();
    await prefs.setBool('mistake_alert_enabled', value);
  }

  /// Handycam-style click/chime feedback when toggling Mic & feature buttons.
  bool _buttonSoundEnabled = true;
  bool get buttonSoundEnabled => _buttonSoundEnabled;
  final ValueNotifier<bool> buttonSoundNotifier = ValueNotifier<bool>(true);

  /// Whether button click/chime sounds are audible during Prayer / Sholat Mode.
  /// Defaults to `false` (haptic vibration only) to keep prayer quiet.
  bool _prayerButtonSoundEnabled = false;
  bool get prayerButtonSoundEnabled => _prayerButtonSoundEnabled;
  final ValueNotifier<bool> prayerButtonSoundNotifier =
      ValueNotifier<bool>(false);

  bool get shouldPlayButtonSound =>
      _buttonSoundEnabled && (!isPrayerMode || _prayerButtonSoundEnabled);

  Future<void> setButtonSoundEnabled(bool value) async {
    if (_buttonSoundEnabled == value) return;
    _buttonSoundEnabled = value;
    buttonSoundNotifier.value = value;
    notifyListeners();
    final prefs = await _getPrefs();
    await prefs.setBool('button_sound_enabled', value);
  }

  Future<void> setPrayerButtonSoundEnabled(bool value) async {
    if (_prayerButtonSoundEnabled == value) return;
    _prayerButtonSoundEnabled = value;
    prayerButtonSoundNotifier.value = value;
    notifyListeners();
    final prefs = await _getPrefs();
    await prefs.setBool('prayer_button_sound_enabled', value);
  }

  /// Adaptive screen layout target (auto-detect Phone/Tablet/TV or manual override).
  DeviceLayoutPreference _deviceLayoutPreference = DeviceLayoutPreference.auto;
  DeviceLayoutPreference get deviceLayoutPreference => _deviceLayoutPreference;
  final ValueNotifier<DeviceLayoutPreference> deviceLayoutNotifier =
      ValueNotifier<DeviceLayoutPreference>(DeviceLayoutPreference.auto);

  Future<void> setDeviceLayoutPreference(DeviceLayoutPreference pref) async {
    if (_deviceLayoutPreference == pref) return;
    _deviceLayoutPreference = pref;
    deviceLayoutNotifier.value = pref;
    notifyListeners();
    final prefs = await _getPrefs();
    await prefs.setString('device_layout_pref', pref.name);
  }

  DeviceLayoutMetrics layoutMetrics(BuildContext context) =>
      DeviceLayoutMetrics.of(context, preference: _deviceLayoutPreference);

  DeviceFormFactor resolvedFormFactor(BuildContext context) =>
      layoutMetrics(context).formFactor;

  /// True when either native Android TV / Leanback is detected or the user forced Smart TV layout.
  bool get isTvLayoutActive =>
      PlatformCapabilities.isAndroidTv ||
      _deviceLayoutPreference == DeviceLayoutPreference.tv;

  /// Preferred microphone input ID for Smart TV Remote Voice Capture (`null` = Auto-prioritize Remote).
  String? _tvPreferredMicId;
  String? get tvPreferredMicId => _tvPreferredMicId;
  final ValueNotifier<String?> tvPreferredMicIdNotifier =
      ValueNotifier<String?>(null);

  Future<void> setTvPreferredMicId(String? deviceId) async {
    final normalized =
        (deviceId != null && deviceId.trim().isNotEmpty) ? deviceId.trim() : null;
    if (_tvPreferredMicId == normalized) return;
    _tvPreferredMicId = normalized;
    tvPreferredMicIdNotifier.value = normalized;
    notifyListeners();
    final prefs = await _getPrefs();
    if (normalized == null) {
      await prefs.remove('tv_preferred_mic_id');
    } else {
      await prefs.setString('tv_preferred_mic_id', normalized);
    }
  }

  /// Prefer AndroidAudioSource.voiceRecognition on Smart TV to capture BLE/BT remote mics.
  bool _tvPreferVoiceRecognitionSource = true;
  bool get tvPreferVoiceRecognitionSource => _tvPreferVoiceRecognitionSource;
  final ValueNotifier<bool> tvPreferVoiceRecognitionSourceNotifier =
      ValueNotifier<bool>(true);

  Future<void> setTvPreferVoiceRecognitionSource(bool value) async {
    if (_tvPreferVoiceRecognitionSource == value) return;
    _tvPreferVoiceRecognitionSource = value;
    tvPreferVoiceRecognitionSourceNotifier.value = value;
    notifyListeners();
    final prefs = await _getPrefs();
    await prefs.setBool('tv_prefer_voice_rec_source', value);
  }

  /// Behavior when pressing the Smart TV remote dedicated Voice/Mic button.
  TvRemoteMicAction _tvRemoteMicAction = TvRemoteMicAction.auto;
  TvRemoteMicAction get tvRemoteMicAction => _tvRemoteMicAction;
  final ValueNotifier<TvRemoteMicAction> tvRemoteMicActionNotifier =
      ValueNotifier<TvRemoteMicAction>(TvRemoteMicAction.auto);

  Future<void> setTvRemoteMicAction(TvRemoteMicAction action) async {
    if (_tvRemoteMicAction == action) return;
    _tvRemoteMicAction = action;
    tvRemoteMicActionNotifier.value = action;
    notifyListeners();
    final prefs = await _getPrefs();
    await prefs.setString('tv_remote_mic_action', action.name);
  }

  /// Mushaf page spread preference (auto = 2-page on PC/TV landscape, 1-page in portrait).
  MushafPageLayoutMode _mushafPageLayoutMode = MushafPageLayoutMode.auto;
  MushafPageLayoutMode get mushafPageLayoutMode => _mushafPageLayoutMode;
  final ValueNotifier<MushafPageLayoutMode> mushafPageLayoutNotifier =
      ValueNotifier<MushafPageLayoutMode>(MushafPageLayoutMode.auto);

  Future<void> setMushafPageLayoutMode(MushafPageLayoutMode mode) async {
    if (_mushafPageLayoutMode == mode) return;
    _mushafPageLayoutMode = mode;
    mushafPageLayoutNotifier.value = mode;
    notifyListeners();
    final prefs = await _getPrefs();
    await prefs.setString('mushaf_page_layout_mode', mode.name);
  }

  /// Mode cakupan talqin suara saat pembaca berhenti/lupa.
  /// - `1`: 1 kata (default cepat)
  /// - `2`: 2 kata
  /// - `3`: 3 kata
  /// - `waqaf`: sampai tanda waqaf / tanda berhenti terdekat
  /// - `ayah`: 1 ayat penuh (sisa ayat)
  String _talqinLengthMode = '1';
  String get talqinLengthMode => _talqinLengthMode;
  final ValueNotifier<String> talqinLengthNotifier = ValueNotifier<String>('1');

  Future<void> setTalqinLengthMode(String mode) async {
    if (_talqinLengthMode == mode) return;
    _talqinLengthMode = mode;
    talqinLengthNotifier.value = mode;
    notifyListeners();
    final prefs = await _getPrefs();
    await prefs.setString('talqin_length_mode', mode);
  }

  bool _autoTalqinEnabled = false;
  bool get autoTalqinEnabled => _autoTalqinEnabled;
  final ValueNotifier<bool> autoTalqinNotifier = ValueNotifier<bool>(false);

  Future<void> setAutoTalqinEnabled(bool value) async {
    if (_autoTalqinEnabled == value) return;
    _autoTalqinEnabled = value;
    autoTalqinNotifier.value = value;
    if (value && _sambungAyatEnabled) {
      _sambungAyatEnabled = false;
      sambungAyatNotifier.value = false;
      final prefs = await _getPrefs();
      await prefs.setBool('sambung_ayat_enabled', false);
    }
    notifyListeners();
    final prefs = await _getPrefs();
    await prefs.setBool('auto_talqin_enabled', value);
  }

  /// Mode cakupan sambung ayat saat pembaca berhenti membaca:
  /// - `1`: 1 kata
  /// - `2`: 2 kata
  /// - `3`: 3 kata
  /// - `waqaf`: sampai tanda waqaf / tanda berhenti terdekat
  /// - `ayah`: 1 ayat penuh (sisa ayat)
  String _sambungAyatLengthMode = '1';
  String get sambungAyatLengthMode => _sambungAyatLengthMode;
  final ValueNotifier<String> sambungAyatLengthNotifier =
      ValueNotifier<String>('1');

  Future<void> setSambungAyatLengthMode(String mode) async {
    if (_sambungAyatLengthMode == mode) return;
    _sambungAyatLengthMode = mode;
    sambungAyatLengthNotifier.value = mode;
    notifyListeners();
    final prefs = await _getPrefs();
    await prefs.setString('sambung_ayat_length_mode', mode);
  }

  int _sambungAyatDelaySeconds = 3;
  int get sambungAyatDelaySeconds => _sambungAyatDelaySeconds;
  final ValueNotifier<int> sambungAyatDelayNotifier = ValueNotifier<int>(3);

  Future<void> setSambungAyatDelaySeconds(int seconds) async {
    final clamped = seconds.clamp(1, 10);
    if (_sambungAyatDelaySeconds == clamped) return;
    _sambungAyatDelaySeconds = clamped;
    sambungAyatDelayNotifier.value = clamped;
    notifyListeners();
    final prefs = await _getPrefs();
    await prefs.setInt('sambung_ayat_delay_seconds', clamped);
  }

  bool _sambungAyatEnabled = false;
  bool get sambungAyatEnabled => _sambungAyatEnabled;
  final ValueNotifier<bool> sambungAyatNotifier = ValueNotifier<bool>(false);

  Future<void> setSambungAyatEnabled(bool value) async {
    if (_sambungAyatEnabled == value) return;
    _sambungAyatEnabled = value;
    sambungAyatNotifier.value = value;
    if (value && _autoTalqinEnabled) {
      _autoTalqinEnabled = false;
      autoTalqinNotifier.value = false;
      final prefs = await _getPrefs();
      await prefs.setBool('auto_talqin_enabled', false);
    }
    notifyListeners();
    final prefs = await _getPrefs();
    await prefs.setBool('sambung_ayat_enabled', value);
  }

  /// Global flag tracking whether microphone recording is currently active.
  /// Used across audio services to prevent audio session / audio focus hijacking.
  bool isRecording = false;
  final ValueNotifier<bool> isRecordingNotifier = ValueNotifier<bool>(false);
  final ValueNotifier<double> liveMicLevelNotifier = ValueNotifier<double>(0.0);

  void setIsRecording(bool value) {
    if (isRecording != value) {
      isRecording = value;
      isRecordingNotifier.value = value;
      if (!value) {
        liveMicLevelNotifier.value = 0.0;
      }
    }
  }

  Future<void> setMaglisUserName(String name) async {
    final clean = name.trim().toUpperCase();
    final truncated = clean.length > 4 ? clean.substring(0, 4) : clean;
    if (_maglisUserName == truncated) return;
    _maglisUserName = truncated;
    notifyListeners();
    final prefs = await _getPrefs();
    await prefs.setString('maglis_user_name', _maglisUserName);
  }

  Future<void> setProfileDisplayName(String name) async {
    final clean = name.trim();
    final truncated = clean.length > 24 ? clean.substring(0, 24) : clean;
    if (_profileDisplayName == truncated) return;
    _profileDisplayName = truncated;
    if (_maglisUserName.isEmpty && truncated.isNotEmpty) {
      final compact = truncated.replaceAll(RegExp(r'\s+'), '').toUpperCase();
      _maglisUserName = compact.length > 4 ? compact.substring(0, 4) : compact;
      final prefs = await _getPrefs();
      await prefs.setString('maglis_user_name', _maglisUserName);
    }
    notifyListeners();
    final prefs = await _getPrefs();
    await prefs.setString('profile_display_name', _profileDisplayName);
  }

  Future<void> recordMaglisTap() async {
    if (maglisCommunityTapCount < 5) {
      maglisCommunityTapCount++;
      notifyListeners();
      final prefs = await _getPrefs();
      await prefs.setInt('maglis_community_tap_count', maglisCommunityTapCount);
    }
  }

  // ── Theme ──────────────────────────────────────────────────────────────────

  AppTheme _theme = AppTheme.white;
  AppTheme get theme => _theme;
  bool get isDarkMode => _theme == AppTheme.black;
  bool get isBlack => _theme == AppTheme.black;
  bool get isWhite => _theme == AppTheme.white;
  bool get isOled => _theme == AppTheme.black;
  bool get isParchment => false;

  void setTheme(AppTheme t) async {
    _theme = t;
    themeNotifier.value = _theme;
    notifyListeners();
    final prefs = await _getPrefs();
    await prefs.setString('theme', _theme.name);
  }

  // ── Blur Mode ──────────────────────────────────────────────────────────────

  bool isBlurMode = false;

  /// Dedicated notifier for blur mode changes (allows scoped listening without global ChangeNotifier).
  final ValueNotifier<bool> blurModeNotifier = ValueNotifier<bool>(false);

  /// Hook to check if a remote Maglis session is active without circular imports.
  static bool Function()? isMaglisSessionActive;

  /// Whether blur (memorization concealing) should actively conceal unrecited words.
  /// Strictly active inside an active recitation session (local recording or remote Maglis session).
  bool isBlurEffective({bool isRecording = false}) {
    final bool sessionActive =
        isRecording || (isMaglisSessionActive?.call() ?? false);
    return isBlurMode && sessionActive;
  }

  void toggleBlurMode() async {
    isBlurMode = !isBlurMode;
    blurModeNotifier.value = isBlurMode;
    notifyListeners();
    final prefs = await _getPrefs();
    await prefs.setBool('blurMode', isBlurMode);
  }

  // ── Tajweed Static Color Mode ──────────────────────────────────────────────
  bool isTajweedColoring = false;
  final ValueNotifier<bool> tajweedColoringNotifier = ValueNotifier<bool>(false);

  void setTajweedColoring(bool val) async {
    if (isTajweedColoring == val) return;
    isTajweedColoring = val;
    tajweedColoringNotifier.value = val;
    notifyListeners();
    final prefs = await _getPrefs();
    await prefs.setBool('tajweedColoring', val);
  }

  // ── Mushaf Trace Mode (Mushaf Tulis / Traceable Quran) ─────────────────────
  bool isMushafTraceMode = false;
  final ValueNotifier<bool> mushafTraceModeNotifier = ValueNotifier<bool>(false);

  void setMushafTraceMode(bool val) {
    if (isMushafTraceMode == val) return;
    isMushafTraceMode = val;
    mushafTraceModeNotifier.value = val;
    if (val) {
      mushafTranslationPinnedNotifier.value = false;
    }
    notifyListeners();
  }

  void toggleMushafTraceMode() => setMushafTraceMode(!isMushafTraceMode);

  // ── Home Dashboard Navigation ──────────────────────────────────────────────
  bool isHomeMode = true;
  final ValueNotifier<bool> homeModeNotifier = ValueNotifier<bool>(true);
  bool startAtHome = true;
  final ValueNotifier<bool> startAtHomeNotifier = ValueNotifier<bool>(true);
  bool _returnToHomeOnPrayerExit = false;

  void setHomeMode(bool value) {
    if (isHomeMode == value && homeModeNotifier.value == value) return;
    if (value && isMushafTraceMode) {
      isMushafTraceMode = false;
      mushafTraceModeNotifier.value = false;
    }
    if (value) {
      mushafTranslationPinnedNotifier.value = false;
    }
    isHomeMode = value;
    homeModeNotifier.value = value;
    notifyListeners();
  }

  Future<void> setStartAtHome(bool value) async {
    if (startAtHome == value) return;
    startAtHome = value;
    startAtHomeNotifier.value = value;
    notifyListeners();
    final prefs = await _getPrefs();
    await prefs.setBool('start_at_home', value);
  }

  // ── Maglis Layout & Continuity Persistence (WhatsApp-style Rejoin) ────────
  bool isMushafMode = true;
  final ValueNotifier<bool> mushafModeNotifier = ValueNotifier<bool>(true);
  final ValueNotifier<bool> showInlineTranslationNotifier =
      ValueNotifier<bool>(true);
  final ValueNotifier<bool> mushafLiveSubtitleNotifier =
      ValueNotifier<bool>(true);
  final ValueNotifier<bool> mushafTranslationPinnedNotifier =
      ValueNotifier<bool>(false);
  final ValueNotifier<({int surah, int ayah, int seq})?>
      mushafSpotlightAyahNotifier =
      ValueNotifier<({int surah, int ayah, int seq})?>(null);
  int _mushafSpotlightSeq = 0;

  /// When true, the Voice Search dialog is in "Surah & Ayah" command mode so
  /// live Sherpa-ONNX transcripts feed the Surah/Ayah parser instead of verse matching.
  bool voiceSearchSurahCommandActive = false;

  /// Optional initial tab index (0 = Baca Ayat, 1 = Surah & Ayat) when VoiceSearchDialog opens.
  int voiceSearchInitialTab = 0;

  /// Callback registered by main.dart to clear the ASR buffer when switching tabs.
  VoidCallback? onResetVoiceSearchAsr;

  final ValueNotifier<int> currentMushafPage = ValueNotifier<int>(1);
  bool wasInVerseListBeforeMaglis = false;
  bool hasSeenMaglisExplanation = false;
  final ValueNotifier<MaglisContinuityInfo?> maglisContinuityNotifier =
      ValueNotifier<MaglisContinuityInfo?>(null);

  MaglisContinuityInfo? get maglisContinuity {
    final val = maglisContinuityNotifier.value;
    if (val != null && val.isExpired) {
      maglisContinuityNotifier.value = null;
      return null;
    }
    return val;
  }

  Future<void> saveMaglisContinuity({
    required String roomCode,
    required bool isHost,
    String? hostPrivHex,
    int page = 1,
    int surah = 1,
    int ayah = 1,
  }) async {
    final cleanCode = QuranTypography.toWesternDigits(roomCode.trim());
    if (cleanCode.length != 5) return;
    final existing = maglisContinuityNotifier.value;
    final String? effectiveHostPriv = (hostPrivHex != null &&
            hostPrivHex.isNotEmpty)
        ? hostPrivHex
        : (existing != null && existing.roomCode == cleanCode
            ? existing.hostPrivHex
            : null);
    final info = MaglisContinuityInfo(
      roomCode: cleanCode,
      isHost: isHost ||
          (existing != null &&
              existing.roomCode == cleanCode &&
              existing.isHost),
      hostPrivHex: effectiveHostPriv,
      page: page,
      surah: surah,
      ayah: ayah,
      updatedAtMs: DateTime.now().millisecondsSinceEpoch,
    );
    maglisContinuityNotifier.value = info;
    notifyListeners();
    try {
      final prefs = await _getPrefs();
      await prefs.setString('maglis_continuity_v1', jsonEncode(info.toJson()));
    } catch (_) {}
  }

  Future<void> touchMaglisContinuity({int? page, int? surah, int? ayah}) async {
    final current = maglisContinuityNotifier.value;
    if (current == null) return;
    final updated = MaglisContinuityInfo(
      roomCode: current.roomCode,
      isHost: current.isHost,
      hostPrivHex: current.hostPrivHex,
      page: page ?? current.page,
      surah: surah ?? current.surah,
      ayah: ayah ?? current.ayah,
      updatedAtMs: DateTime.now().millisecondsSinceEpoch,
    );
    maglisContinuityNotifier.value = updated;
    try {
      final prefs = await _getPrefs();
      await prefs.setString(
          'maglis_continuity_v1', jsonEncode(updated.toJson()));
    } catch (_) {}
  }

  Future<void> clearMaglisContinuity() async {
    maglisContinuityNotifier.value = null;
    notifyListeners();
    try {
      final prefs = await _getPrefs();
      await prefs.remove('maglis_continuity_v1');
    } catch (_) {}
  }

  // ── Iqro Learning Mode ─────────────────────────────────────────────────────
  bool isIqroMode = false;
  final ValueNotifier<bool> iqroModeNotifier = ValueNotifier<bool>(false);
  int iqroJilid = 1;
  int iqroPage = 1;
  final ValueNotifier<({int jilid, int page})> iqroPositionNotifier =
      ValueNotifier<({int jilid, int page})>((jilid: 1, page: 1));

  Future<void> setIqroMode(bool value) async {
    if (isIqroMode != value) {
      isIqroMode = value;
      iqroModeNotifier.value = value;
      notifyListeners();
      final prefs = await _getPrefs();
      await prefs.setBool('iqroMode', isIqroMode);
    }
  }

  // ── Prayer / Sholat Mode (Landscape Imam Mode) ────────────────────────────
  bool isPrayerMode = false;
  final ValueNotifier<bool> prayerModeNotifier = ValueNotifier<bool>(false);
  bool isPrayerRakaatContext = false;
  final ValueNotifier<bool> prayerRakaatContextNotifier =
      ValueNotifier<bool>(false);
  final ValueNotifier<bool> imamAutoSearchRequestedNotifier =
      ValueNotifier<bool>(false);

  void triggerImamAutoSearch(bool active) {
    imamAutoSearchRequestedNotifier.value = active;
  }
  bool prayerAutoNext = true;
  final ValueNotifier<bool> prayerAutoNextNotifier = ValueNotifier<bool>(true);

  PrayerFlowConfig prayerFlowConfig = PrayerFlowConfig.defaultConfig();
  final ValueNotifier<PrayerFlowConfig> prayerFlowConfigNotifier =
      ValueNotifier<PrayerFlowConfig>(PrayerFlowConfig.defaultConfig());

  List<PrayerFlowPreset> savedPrayerPresets = const [];
  final ValueNotifier<List<PrayerFlowPreset>> savedPrayerPresetsNotifier =
      ValueNotifier<List<PrayerFlowPreset>>(const []);

  /// Software mute gate for Prayer Mode pauses (Amin pause, Rakaat ruku'/sujud
  /// pause, or Prayer finished). Checked directly by the audio stream callback.
  bool isPrayerAsrPaused = false;

  /// When true during a Prayer Mode inter-rakaat pause, mic chunks are routed
  /// to raw ASR transcription to detect Al-Fatihah opening words (Auto-Wake).
  bool isPrayerAutoWakeListening = false;

  /// Incremented when Prayer Mode transitions sections/rakaats so the audio
  /// host flushes Sherpa's acoustic buffer and resets the stuck watchdog.
  final ValueNotifier<int> prayerAsrResetNonce = ValueNotifier<int>(0);

  /// Hook registered by [PrayerModeView] to receive ASR transcripts while
  /// [isPrayerAutoWakeListening] is active.
  void Function(String text)? onPrayerAutoWakeTranscript;

  /// Shared Prayer/Mushaf [HighlightingController] so Practice Studio can use
  /// the exact same proven word-by-word ASR tracking engine as Mode Prayer.
  HighlightingController? highlightingController;

  /// True while Practice Studio streams live 16kHz mic chunks through Sherpa-ONNX
  /// for real-time word-by-word ayah backlight tracking.
  bool isPracticeStudioAsrListening = false;
  final ValueNotifier<bool> isPracticeStudioAiReadyNotifier =
      ValueNotifier<bool>(false);
  void Function(String text, bool isFinal)? onPracticeStudioAsrTranscript;
  void Function(rq.TranscriptionResult result)? onPracticeStudioAsrResult;
  bool Function(Float32List chunk, {bool isFinal})?
      onPracticeStudioAsrFeedChunk;
  VoidCallback? onPracticeStudioAsrReset;
  Future<({int surah, int ayah, bool isUnique, int candidateCount})?> Function(
    String asrText, {
    bool isFinal,
  })? onPracticeStudioDetectAyah;
  Future<bool> Function(BuildContext? dialogContext)?
      onPracticeStudioEnsureAiReady;

  /// True while Live Sholat ("Sajadah Pintar") streams mic chunks through offline
  /// Sherpa-ONNX ASR for Arabic keyword spotting (Allahu Akbar, Sami'allahu, Aamiin, Salam).
  bool isLiveSholatAsrListening = false;

  /// True while Tasbih / Al-Ma'tsurat Voice Dzikir streams live 16kHz mic chunks
  /// through offline Sherpa-ONNX ASR for strict Arabic dhikr phrase verification.
  bool isTasbihAsrListening = false;

  /// Callback invoked by the ASR host whenever a partial or final Arabic transcript
  /// arrives during an active Tasbih / Al-Ma'tsurat Voice Dzikir session.
  void Function(String text, bool isFinal)? onTasbihAsrTranscript;

  /// Callback invoked by the ASR host whenever a partial or final transcript arrives
  /// during an active Live Sholat session.
  void Function(String text, bool isFinal)? onLiveSholatAsrTranscript;

  /// Callback registered by the app audio host to start or stop the shared microphone +
  /// Sherpa-ONNX stream on behalf of Live Sholat.
  Future<bool> Function(bool active)? onLiveSholatAsrToggleRequested;

  /// Incremented when Live Sholat consumes a keyword so Sherpa flushes its buffer
  /// and does not re-emit the same word across consecutive stages.
  final ValueNotifier<int> liveSholatAsrResetNonce = ValueNotifier<int>(0);

  Future<bool> setLiveSholatAsrListening(
    bool active, {
    void Function(String text, bool isFinal)? onTranscript,
  }) async {
    onLiveSholatAsrTranscript = active ? onTranscript : null;
    isLiveSholatAsrListening = active;
    final handler = onLiveSholatAsrToggleRequested;
    if (handler == null) {
      if (active) isLiveSholatAsrListening = false;
      return false;
    }
    final ok = await handler(active);
    if (!ok) {
      isLiveSholatAsrListening = false;
      if (active) onLiveSholatAsrTranscript = null;
    }
    return ok;
  }

  void requestLiveSholatAsrReset() {
    liveSholatAsrResetNonce.value++;
  }

  void setPrayerAsrGate({
    required bool paused,
    bool autoWakeListening = false,
  }) {
    isPrayerAsrPaused = paused;
    isPrayerAutoWakeListening = paused ? false : autoWakeListening;
  }

  void requestPrayerAsrReset() {
    prayerAsrResetNonce.value++;
  }

  Future<void> setPrayerMode(bool value, {bool fromPrayerMenu = true}) async {
    if (value) {
      final bool contextChanged = isPrayerRakaatContext != fromPrayerMenu;
      isPrayerRakaatContext = fromPrayerMenu;
      prayerRakaatContextNotifier.value = fromPrayerMenu;
      if (isPrayerMode) {
        if (contextChanged) notifyListeners();
        return;
      }
      isPrayerMode = true;
      prayerModeNotifier.value = true;
      _returnToHomeOnPrayerExit = fromPrayerMenu && isHomeMode;
      if (isHomeMode) {
        isHomeMode = false;
        homeModeNotifier.value = false;
      }
      if (isIqroMode) {
        await setIqroMode(false);
      }
    } else {
      if (!isPrayerMode) return;
      isPrayerMode = false;
      prayerModeNotifier.value = false;
      isPrayerRakaatContext = false;
      prayerRakaatContextNotifier.value = false;
      isPrayerAsrPaused = false;
      isPrayerAutoWakeListening = false;
      onPrayerAutoWakeTranscript = null;
      if (_returnToHomeOnPrayerExit) {
        _returnToHomeOnPrayerExit = false;
        isHomeMode = true;
        homeModeNotifier.value = true;
      }
    }
    notifyListeners();
  }

  /// Switches from Prayer / Teleprompter View directly to Reading View
  /// (Mushaf page layout when [enableMushaf] is true, or Verse List when false),
  /// keeping any active Majlis session and current reading position intact.
  Future<void> switchPrayerToMushaf({bool enableMushaf = true}) async {
    _returnToHomeOnPrayerExit = false;
    setMushafMode(enableMushaf);
    if (isPrayerMode) {
      await setPrayerMode(false);
    } else if (isHomeMode) {
      isHomeMode = false;
      homeModeNotifier.value = false;
      notifyListeners();
    }
  }

  Future<void> setPrayerAutoNext(bool value) async {
    if (prayerAutoNext == value) return;
    prayerAutoNext = value;
    prayerAutoNextNotifier.value = value;
    notifyListeners();
    final prefs = await _getPrefs();
    await prefs.setBool('prayer_auto_next', value);
  }

  Future<void> setPrayerFlowConfig(PrayerFlowConfig config) async {
    final normalized = config.normalized();
    prayerFlowConfig = normalized;
    prayerFlowConfigNotifier.value = normalized;
    notifyListeners();
    final prefs = await _getPrefs();
    await prefs.setString('prayer_flow_config', normalized.toJsonString());
  }

  Future<void> savePrayerPreset(String name, PrayerFlowConfig config) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return;
    final preset = PrayerFlowPreset(
      id: 'user_${DateTime.now().millisecondsSinceEpoch}',
      name: trimmed,
      config: config.copyWith(enabled: true),
      isBuiltIn: false,
    );
    final updated = [preset, ...savedPrayerPresets];
    savedPrayerPresets = updated;
    savedPrayerPresetsNotifier.value = List.unmodifiable(updated);
    notifyListeners();
    final prefs = await _getPrefs();
    await prefs.setString(
      'prayer_flow_presets',
      jsonEncode(updated.map((p) => p.toJson()).toList()),
    );
  }

  Future<void> deletePrayerPreset(String id) async {
    final updated = savedPrayerPresets.where((p) => p.id != id).toList();
    savedPrayerPresets = updated;
    savedPrayerPresetsNotifier.value = List.unmodifiable(updated);
    notifyListeners();
    final prefs = await _getPrefs();
    await prefs.setString(
      'prayer_flow_presets',
      jsonEncode(updated.map((p) => p.toJson()).toList()),
    );
  }

  Future<void> setIqroPosition(int jilid, int page) async {
    final int clampedJilid = jilid.clamp(1, 6);
    final int maxPage = clampedJilid == 1 ? 32 : 30;
    final int clampedPage = page.clamp(1, maxPage);
    if (iqroJilid != clampedJilid || iqroPage != clampedPage) {
      iqroJilid = clampedJilid;
      iqroPage = clampedPage;
      iqroPositionNotifier.value = (jilid: clampedJilid, page: clampedPage);
      notifyListeners();
      final prefs = await _getPrefs();
      await prefs.setInt('iqroJilid', clampedJilid);
      await prefs.setInt('iqroPage', clampedPage);
    }
  }

  void enterMaglisSession([int? mappedPage]) {
    if (isHomeMode) {
      setHomeMode(false);
    }
    if (isIqroMode) {
      setIqroMode(false);
    }
    if (!isMushafMode) {
      wasInVerseListBeforeMaglis = true;
      if (mappedPage != null && QuranMetadata.isValidPage(mappedPage)) {
        saveMushafPage(mappedPage);
      }
      setMushafMode(true);
    }
  }

  void exitMaglisSession() {
    if (wasInVerseListBeforeMaglis) {
      wasInVerseListBeforeMaglis = false;
      setMushafMode(false);
    }
  }

  void toggleMushafMode() async {
    isMushafMode = !isMushafMode;
    mushafModeNotifier.value = isMushafMode;
    notifyListeners();
    final prefs = await _getPrefs();
    await prefs.setBool('mushafMode', isMushafMode);
    if (isMushafMode && !hasClickedMushafAudioAyah) {
      showMushafAudioBanner();
    }
  }

  Future<void> toggleInlineTranslation() async {
    final next = !showInlineTranslationNotifier.value;
    showInlineTranslationNotifier.value = next;
    notifyListeners();
    final prefs = await _getPrefs();
    await prefs.setBool('showInlineTranslation', next);
  }

  Future<void> toggleMushafLiveSubtitle() async {
    final next = !mushafLiveSubtitleNotifier.value;
    mushafLiveSubtitleNotifier.value = next;
    if (!next) {
      mushafTranslationPinnedNotifier.value = false;
    }
    notifyListeners();
    final prefs = await _getPrefs();
    await prefs.setBool('mushafLiveSubtitle', next);
  }

  /// Toggles the floating Mushaf translation card from the dock/rail button.
  /// Works immediately both during idle reading AND during live audio/mic tracking.
  Future<void> toggleMushafTranslationOverlay({
    required bool isLiveActive,
  }) async {
    if (isLiveActive) {
      final currentlyVisible = mushafTranslationPinnedNotifier.value ||
          mushafLiveSubtitleNotifier.value;
      final next = !currentlyVisible;
      mushafLiveSubtitleNotifier.value = next;
      mushafTranslationPinnedNotifier.value = next;
      notifyListeners();
      final prefs = await _getPrefs();
      await prefs.setBool('mushafLiveSubtitle', next);
    } else {
      final next = !mushafTranslationPinnedNotifier.value;
      mushafTranslationPinnedNotifier.value = next;
      if (next && !mushafLiveSubtitleNotifier.value) {
        mushafLiveSubtitleNotifier.value = true;
        final prefs = await _getPrefs();
        await prefs.setBool('mushafLiveSubtitle', true);
      }
      notifyListeners();
    }
  }

  /// Triggers a high-contrast luminous backlight glow on the found/selected ayah in Mushaf.
  void triggerMushafAyahSpotlight(int surah, int ayah) {
    if (surah < 1 || ayah < 1) return;
    _mushafSpotlightSeq++;
    mushafSpotlightAyahNotifier.value = (
      surah: surah,
      ayah: ayah,
      seq: _mushafSpotlightSeq,
    );
  }

  void clearMushafAyahSpotlight() {
    if (mushafSpotlightAyahNotifier.value != null) {
      mushafSpotlightAyahNotifier.value = null;
    }
  }

  void setMushafMode(bool value) async {
    if (isMushafMode != value || mushafModeNotifier.value != value) {
      if (!value && isMushafTraceMode) {
        isMushafTraceMode = false;
        mushafTraceModeNotifier.value = false;
      }
      isMushafMode = value;
      mushafModeNotifier.value = isMushafMode;
      notifyListeners();
      final prefs = await _getPrefs();
      await prefs.setBool('mushafMode', isMushafMode);
      if (isMushafMode && !hasClickedMushafAudioAyah) {
        showMushafAudioBanner();
      }
    }
  }

  // ── Auto Scroll ──
  static const List<double> autoScrollMultipliers = [
    0.25,
    0.5,
    1.0,
    1.5,
    3.0,
    4.5,
    6.0
  ];
  static const List<String> speedLabels = [
    '0.25x',
    '0.5x',
    '1.0x',
    '1.5x',
    '2.0x',
    '2.5x',
    '3.0x'
  ];
  int autoScrollSpeed = 2; // 2 = 1.0x (index in new array)
  bool hasChosenAutoScrollSpeed = false;

  void setAutoScrollSpeed(int speed) async {
    autoScrollSpeed = speed;
    notifyListeners();
    final prefs = await _getPrefs();
    await prefs.setInt('autoScrollSpeed', autoScrollSpeed);
  }

  void setHasChosenAutoScrollSpeed(bool chosen) async {
    hasChosenAutoScrollSpeed = chosen;
    final prefs = await _getPrefs();
    await prefs.setBool('has_chosen_speed', chosen);
  }

  void cycleAutoScrollSpeed() {
    final next = (autoScrollSpeed + 1) % autoScrollMultipliers.length;
    setAutoScrollSpeed(next);
  }

  // ── Font Size ──
  final ValueNotifier<double> fontSizeNotifier = ValueNotifier<double>(28.0);
  double get fontSize => fontSizeNotifier.value;
  set fontSize(double size) => fontSizeNotifier.value = size;

  Timer? _fontSizeDebounceTimer;

  void setFontSize(double size, {bool persistImmediately = false}) {
    if (fontSizeNotifier.value != size) {
      fontSizeNotifier.value = size;
      notifyListeners();
    }
    if (persistImmediately) {
      _fontSizeDebounceTimer?.cancel();
      _saveFontSize(size);
    } else {
      _fontSizeDebounceTimer?.cancel();
      _fontSizeDebounceTimer = Timer(const Duration(milliseconds: 300), () {
        _saveFontSize(size);
      });
    }
  }

  Future<void> _saveFontSize(double size) async {
    try {
      final prefs = await _getPrefs();
      await prefs.setDouble('fontSize', size);
    } catch (_) {}
  }

  int mushafAudioClickCount = 0;
  bool get hasClickedMushafAudioAyah => mushafAudioClickCount >= 10;

  Future<void> markMushafAudioAyahClicked() async {
    if (mushafAudioClickCount < 10) {
      mushafAudioClickCount++;
      notifyListeners();
      final prefs = await _getPrefs();
      await prefs.setInt('mushaf_audio_click_count', mushafAudioClickCount);
    }
  }

  Future<void> saveMushafPage(int page) async {
    if (!QuranMetadata.isValidPage(page)) return;
    currentMushafPage.value = page;
    try {
      final prefs = await _getPrefs();
      await prefs.setInt('last_mushaf_page', page);
    } catch (_) {}
  }

  // ── Last Recitation Position ──────────────────────────────────────────────

  int lastSurah = 1;
  int lastAyah = 1;
  final ValueNotifier<({int surah, int ayah})> lastPositionNotifier =
      ValueNotifier<({int surah, int ayah})>((surah: 1, ayah: 1));
  Timer? _savePositionDebounce;

  Future<void> saveLastPosition(int surah, int ayah) async {
    if (!QuranMetadata.isValidAyah(surah, ayah)) return;
    if (lastSurah == surah && lastAyah == ayah) return;
    lastSurah = surah;
    lastAyah = ayah;
    lastPositionNotifier.value = (surah: surah, ayah: ayah);
    _savePositionDebounce?.cancel();
    _savePositionDebounce = Timer(const Duration(milliseconds: 500), () async {
      try {
        final prefs = await _getPrefs();
        await prefs.setInt('last_surah', surah);
        await prefs.setInt('last_ayah', ayah);
      } catch (_) {}
    });
  }

  // ── Tracker Configuration ──────────────────────────────────────────────────
  // Default to Balanced (MatchingStrictness.normal, maxSkipWords = 2) with
  // fast auto-reanchor threshold (28 phonemes) for crisp, low-latency tracking.
  MatchingStrictness aiStrictness = MatchingStrictness.normal;
  TrackerConfig _trackerConfig = _buildTrackerConfig(MatchingStrictness.normal);
  TrackerConfig get trackerConfig => _trackerConfig;
  late final ValueNotifier<TrackerConfig> trackerConfigNotifier =
      ValueNotifier<TrackerConfig>(_trackerConfig);

  static TrackerConfig _buildTrackerConfig(MatchingStrictness strictness) {
    final int stallThreshold = switch (strictness) {
      MatchingStrictness.easy => 24,
      MatchingStrictness.normal => 28,
      MatchingStrictness.hard => 36,
    };
    return TrackerConfig(
      recitationSpeed: RecitationSpeed.normal,
      matchingStrictness: strictness,
      enableEarlyMatching: true,
      enableAutoReanchor: true,
      reanchorStallThreshold: stallThreshold,
    );
  }

  Future<void> setAiStrictness(MatchingStrictness strictness) async {
    if (aiStrictness == strictness) return;
    aiStrictness = strictness;
    _trackerConfig = _buildTrackerConfig(strictness);
    trackerConfigNotifier.value = _trackerConfig;
    notifyListeners();
    final prefs = await _getPrefs();
    await prefs.setString('ai_strictness', strictness.name);
  }

  // ── Verse Audio Playback (Backward-compatible reactive bridge to QuranAudioService) ──
  final ValueNotifier<int?> activeAudioAyah = ValueNotifier<int?>(null);
  final ValueNotifier<int?> activeAudioSurah = ValueNotifier<int?>(null);
  final ValueNotifier<bool> isAudioPlaying = ValueNotifier<bool>(false);
  final ValueNotifier<bool> isAudioBuffering = ValueNotifier<bool>(false);
  final ValueNotifier<int?> activeAudioWordIndex = ValueNotifier<int?>(null);
  final ValueNotifier<bool> isContinuousPlayback = ValueNotifier<bool>(true);

  void toggleVerseAudio({
    required int surah,
    required int ayah,
    bool continuous = true,
  }) {
    QuranAudioService.instance.play(
      surah: surah,
      ayah: ayah,
      continuous: continuous,
    );
  }

  void stopVerseAudio() {
    isAudioBuffering.value = false;
    QuranAudioService.instance.stop();
  }

  void updateAudioState({
    int? surah,
    int? ayah,
    int? wordIndex,
    required bool isPlaying,
    required bool isBuffering,
  }) {
    activeAudioSurah.value = surah;
    activeAudioAyah.value = ayah;
    activeAudioWordIndex.value = wordIndex;
    isAudioPlaying.value = isPlaying;
    isAudioBuffering.value = isBuffering;
  }

  /// Currently active modern banner (replaces old SnackBars and unifies feedback).
  AppBannerInfo? currentBanner;
  Timer? _bannerTimer;

  bool get isBannerVisible => currentBanner != null;

  /// Whether audio failure banner is visible (backward compatibility).
  bool get isAudioErrorBannerVisible => currentBanner?.id == 'audio_error';
  AudioFailureReason lastAudioFailureReason = AudioFailureReason.networkOffline;

  /// Set of banner IDs already seen by the user to provide adaptive display durations.
  final Set<String> _seenBannerIds = <String>{};

  /// Computes adaptive duration: readable on first impression, fast and non-intrusive on subsequent views.
  Duration _getDynamicBannerDuration(AppBannerInfo banner) {
    if (banner.customDuration != null) return banner.customDuration!;

    final bool isFirstTime = !_seenBannerIds.contains(banner.id);
    if (isFirstTime) {
      _seenBannerIds.add(banner.id);
      unawaited(_saveSeenBanners());
      // First appearance: comfortably readable
      if (banner.id == 'ayah_not_found') {
        return const Duration(milliseconds: 2400);
      }
      return const Duration(milliseconds: 3200);
    } else {
      // Subsequent appearances: fast, snappy confirmation
      if (banner.id == 'ayah_not_found') {
        return const Duration(milliseconds: 1700);
      }
      return const Duration(milliseconds: 1800);
    }
  }

  Future<void> _saveSeenBanners() async {
    try {
      final prefs = await _getPrefs();
      await prefs.setStringList('seen_banner_ids', _seenBannerIds.toList());
    } catch (_) {}
  }

  /// Displays the modern slide-up floating banner.
  void showBanner(AppBannerInfo banner) {
    currentBanner = banner;
    bannerNotifier.value = banner;
    _bannerTimer?.cancel();
    notifyListeners();

    final Duration effectiveDuration = _getDynamicBannerDuration(banner);
    _bannerTimer = Timer(effectiveDuration, () {
      if (currentBanner?.id == banner.id) {
        currentBanner = null;
        bannerNotifier.value = null;
        notifyListeners();
      }
    });
  }

  /// Dismisses any currently visible modern banner.
  void dismissBanner() {
    _bannerTimer?.cancel();
    if (currentBanner != null) {
      currentBanner = null;
      bannerNotifier.value = null;
      notifyListeners();
    }
  }

  /// Dispatches an audio failure event to display the modern serene banner.
  void triggerAudioError(
      [AudioFailureReason reason = AudioFailureReason.networkOffline]) {
    lastAudioFailureReason = reason;

    final String arMsg;
    final String enMsg;
    final IconData icon;
    switch (reason) {
      case AudioFailureReason.serverUnavailable:
        icon = Icons.cloud_off_rounded;
        arMsg = 'تعذر الوصول إلى خادم التلاوة • يرجى المحاولة لاحقاً';
        enMsg = 'Audio server temporarily unavailable • Please try again later';
        break;
      case AudioFailureReason.rateLimited:
        icon = Icons.hourglass_top_rounded;
        arMsg = 'تم تجاوز حد الطلبات المؤقت • يرجى الانتظار قليلاً';
        enMsg = 'Rate limit reached • Please wait a moment and try again';
        break;
      case AudioFailureReason.networkOffline:
      case AudioFailureReason.unknown:
        icon = Icons.wifi_off_rounded;
        arMsg =
            'يتطلب تشغيل التلاوة اتصالاً بالإنترنت • تحقق من الشبكة وحاول ثانية';
        enMsg =
            'Audio playback requires internet • Check connection and try again';
        break;
    }

    showBanner(AppBannerInfo(
      id: 'audio_error',
      messageAr: arMsg,
      messageEn: enMsg,
      icon: icon,
      isWarning: true,
      customDuration: const Duration(milliseconds: 3600),
    ));
  }

  /// Immediately dismisses the audio error banner.
  void dismissAudioError() {
    if (currentBanner?.id == 'audio_error') {
      dismissBanner();
    }
  }

  /// Dispatches the modern Tajweed mode enabled banner.
  void showTajweedBanner() {
    showBanner(const AppBannerInfo(
      id: 'tajweed',
      messageAr: 'تم تفعيل التجويد • اضغط على الكلمات الصفراء لمعرفة الخطأ',
      messageEn: 'Tajweed Enabled • Tap yellow words for error details',
      messageId: 'Tajwid Aktif • Tekan kata berwarna kuning untuk detail kesalahan',
      icon: Icons.record_voice_over_rounded,
      isWarning: false,
    ));
  }

  /// Dismisses the Tajweed banner.
  void dismissTajweedBanner() {
    if (currentBanner?.id == 'tajweed') {
      dismissBanner();
    }
  }

  /// Dispatches the modern Ayah Not Found banner (replacing old SnackBar).
  void showAyahNotFoundBanner() {
    showBanner(const AppBannerInfo(
      id: 'ayah_not_found',
      messageAr: 'لم يتم العثور على أي آية • حاول مرة أخرى',
      messageEn: 'No Ayah found • Please try again',
      messageId: 'Ayat tidak ditemukan • Silakan coba lagi',
      icon: Icons.search_off_rounded,
      isWarning: true,
    ));
  }

  /// Dispatches the modern Settings Reset banner (replacing old SnackBar).
  void showSettingsResetBanner() {
    showBanner(const AppBannerInfo(
      id: 'settings_reset',
      messageAr: 'تمت إعادة ضبط الإعدادات بنجاح',
      messageEn: 'Settings reset successfully',
      messageId: 'Pengaturan berhasil diatur ulang',
      icon: Icons.check_circle_outline_rounded,
      isWarning: false,
    ));
  }

  /// Dispatches the modern Memorization (Blur) banner.
  void showBlurBanner(bool isEnabled) {
    if (isEnabled) {
      showBanner(const AppBannerInfo(
        id: 'blur_mode',
        messageAr: 'تم تفعيل وضع الحفظ • إخفاء الكلمات لاختبار التسميع',
        messageEn:
            'Memorization Mode Enabled • Words hidden for recitation test',
        messageId:
            'Mode Hafalan Aktif • Teks ayat disembunyikan untuk menguji hafalan',
        icon: Icons.visibility_off_rounded,
        isWarning: false,
      ));
    }
  }

  /// Dispatches the modern Maglis peer joined banner.
  void showMaglisPeerJoinedBanner() {
    showBanner(const AppBannerInfo(
      id: 'maglis_peer_joined',
      messageAr: 'انضم مشارك جديد إلى المجلس',
      messageEn: 'A participant joined the Majlis',
      icon: Icons.person_rounded,
      isWarning: false,
    ));
  }

  /// Dispatches the modern Maglis peer left banner.
  void showMaglisPeerLeftBanner() {
    showBanner(const AppBannerInfo(
      id: 'maglis_peer_left',
      messageAr: 'غادر أحد المشاركين المجلس',
      messageEn: 'A participant left the Majlis',
      icon: Icons.logout_rounded,
      isWarning: false,
    ));
  }

  /// Dispatches the Mushaf Ayah audio hint banner (shows until user clicks ayah audio 10 times).
  void showMushafAudioBanner() {
    if (hasClickedMushafAudioAyah) return;
    showBanner(const AppBannerInfo(
      id: 'mushaf_audio_hint',
      messageAr: 'المس رقم الآية للاستماع إلى التلاوة',
      messageEn: 'Tap Ayah number to listen to recitation',
      icon: Icons.headphones_rounded,
      isWarning: false,
      customDuration: Duration(milliseconds: 4000),
    ));
  }

  /// Dismisses the Mushaf Ayah audio hint banner.
  void dismissMushafAudioBanner() {
    if (currentBanner?.id == 'mushaf_audio_hint') {
      dismissBanner();
    }
  }

  /// Displays actionable guidance when live recitation tracking appears stuck
  /// despite active vocal input. Automatically clears once cursor advances.
  void showRecitationStuckBanner({
    required bool isTajweedMode,
    void Function(BuildContext context)? onOpenGuide,
  }) {
    showBanner(AppBannerInfo(
      id: 'recitation_stuck',
      messageAr:
          'توقف المؤشر؟ أعد نطق الكلمة بوضوح، أو اقرأ كلمتين للأمام، أو اضغط الآية لإعادة التوجيه.',
      messageEn: isTajweedMode
          ? 'Tracking paused • Keep word endings & Madd steady, read 2–3 words ahead, or tap the verse.'
          : 'Tracking paused • Pronounce clearly, read 2–3 words ahead, or tap the verse on screen.',
      messageId: isTajweedMode
          ? 'Bacaan tertahan • Jaga panjang mad & huruf akhir jelas, lanjut 2–3 kata, atau ketuk langsung ayat.'
          : 'Bacaan tertahan • Ucapkan harakat lebih jelas, lanjut 2–3 kata, atau ketuk langsung ayat.',
      icon: Icons.support_agent_rounded,
      isWarning: true,
      customDuration: const Duration(seconds: 7),
      actionLabelId: onOpenGuide != null ? 'Tips' : null,
      actionLabelEn: onOpenGuide != null ? 'Tips' : null,
      actionLabelAr: onOpenGuide != null ? 'نصائح' : null,
      onActionTap: onOpenGuide,
    ));
  }

  /// Immediately dismisses the stuck recitation hint once tracking moves again.
  void dismissRecitationStuckBanner() {
    if (currentBanner?.id == 'recitation_stuck') {
      dismissBanner();
    }
  }

  // ── Colors ─────────────────────────────────────────────────────────────────

  /// Returns the active color palette based on the current theme.
  ThemeColors get colors {
    switch (_theme) {
      case AppTheme.white:
        return _whiteColors;
      case AppTheme.black:
        return _blackColors;
    }
  }

  /// Alias for [colors] to ensure clean multi-sheet consistency.
  ThemeColors get currentThemeColors => colors;

  // ──────────────────────────────────────────────────────────────────────────
  // WHITE THEME — Warm Natural Linen (Zero Glare, Eye-Comfortable)
  // Warm ivory foundation (#FAF8F5), soft clean surfaces, gentle borders,
  // deep charcoal typography (#1E293B) to avoid harsh optical glare.
  // ──────────────────────────────────────────────────────────────────────────
  static const ThemeColors _whiteColors = ThemeColors(
    bg: Color(0xFFFAF8F5), // Warm natural linen paper (minimizes blue light)
    surface: Color(0xFFFFFFFF), // Clean white card surface
    surfaceHigh: Color(0xFFF4F0E8), // Soft warm elevation layer 1
    surfaceVariant: Color(0xFFEBE5D8), // Soft warm elevation layer 2
    glassSurface: Color(0xEEFAF8F5), // 93% frosted linen overlay
    border: Color(0xFFE8E2D5), // Gentle warm border
    cardBorder: Color(0xFFE8E2D5),
    primary: Color(0xFF047857), // Deep calm emerald green
    onPrimary: Color(0xFFFFFFFF), // Crisp white on primary
    secondary: Color(0xFF0D9488), // Calming Teal
    gold: Color(0xFFB45309), // Warm antique gold
    green: Color(
        0xFF15803D), // Soothing Botanical Green (true green, 5.4:1 contrast on linen, zero glare)
    red: Color(
        0xFFDC2626), // Warm terracotta crimson coral (refined, 5.8:1 contrast, non-alarming)
    muted: Color(0xFF64748B), // Slate-500 neutral muted
    currentWord: Color(0xFF0D9488), // Calming teal active word highlight
    wordHighlight: Color(0xFF0D9488), // Calming teal active word highlight
    text:
        Color(0xFF1E293B), // Slate-800 deep charcoal (13:1 eye-gentle contrast)
    textSecondary: Color(0xFF475569), // Slate-600 secondary text
    tashkeel: Color(0xFF64748B), // Slate-500 neutral muted (5.2:1 contrast for diacritics/waqf)
    tajweed: const TajweedPalette(
      madd: Color(0xFFE11D48), // Crimson Rose for Madd
      iqlab: Color(0xFFD97706), // Warm Amber for Iqlab small meem
      waqf: Color(0xFF16A34A), // Botanical Green for stop marks
      tanwin: Color(0xFF9333EA), // Royal Amethyst for Tanwin
      harakah: Color(0xFF2563EB), // Sapphire Blue for short vowels
      dabt: Color(0xFF0D9488), // Calm Teal for Dabt/reading signs
    ),
    ayahOutline: Color(0x2EB45309), // Soft warm amber outline (~18% alpha)
    ambientGlow: Color(0x18047857), // Ambient soft emerald glow
    success: Color(0xFF15803D), // Soothing botanical green success
    warning: Color(
        0xFFD97706), // Eye-comforting warm antique amber (high legibility on linen, zero orange glare)
    error: Color(0xFFDC2626), // Terracotta crimson error
    info: Color(0xFF2563EB), // Calming sapphire info
    cyan: Color(0xFF0D9488), // Calm teal
    indigo: Color(0xFF4338CA), // Royal Indigo
    emerald: Color(0xFF047857), // Deep emerald
  );

  // ──────────────────────────────────────────────────────────────────────────
  // BLACK THEME — Deep OLED True Black (Tahajjud Eye Comfort)
  // True black foundation (#000000) for OLED battery, paired with soft
  // moonlit pearl text (#E2E8F0) to eliminate night glare & eye fatigue.
  // Highlighting colors optimized for eye comfort, high legibility, and zero halation.
  // ──────────────────────────────────────────────────────────────────────────
  static const ThemeColors _blackColors = ThemeColors(
    bg: Color(0xFF000000), // Pure OLED True Black
    surface: Color(0xFF0D0F14), // Ultra-deep charcoal surface
    surfaceHigh: Color(0xFF151922), // Elevation layer 1
    surfaceVariant: Color(0xFF1C222E), // Elevation layer 2
    glassSurface: Color(0xE005070A), // 88% OLED glassmorphism
    border: Color(0xFF202736), // Subtle boundary
    cardBorder: Color(0xFF202736),
    primary: Color(0xFF10B981), // Serene Emerald
    onPrimary: Color(0xFF000000),
    secondary: Color(0xFF38BDF8), // Celestial Sky Azure
    gold: Color(0xFFEAB308), // Luminous Amber Gold
    green: Color(0xFF10B981), // Tranquil Botanical Emerald (soothing, eye-comfortable, zero halation)
    red: Color(0xFFF87171), // Warm Terracotta Crimson (softened, clear mistake detection, zero glare)
    muted: Color(0xFF64748B), // Slate-500 neutral muted
    currentWord: Color(0xFF38BDF8), // Celestial Sky Azure active word highlight (distinct focal beacon, glare-free)
    wordHighlight: Color(0xFF38BDF8), // Celestial Sky Azure active word highlight (distinct focal beacon, glare-free)
    text: Color(0xFFE2E8F0), // Moonlit pearl (halation-free)
    textSecondary: Color(0xFF94A3B8), // Slate-400
    tashkeel: Color(0xFF94A3B8), // Slate-400 steel mist (5.8:1 contrast for diacritics/waqf)
    tajweed: const TajweedPalette(
      madd: Color(0xFFFB7185), // Luminous Rose for Madd
      iqlab: Color(0xFFFBBF24), // Amber Gold for Iqlab small meem
      waqf: Color(0xFF34D399), // Emerald Mint for stop marks
      tanwin: Color(0xFFC084FC), // Luminous Violet for Tanwin
      harakah: Color(0xFF60A5FA), // Sky Blue for short vowels
      dabt: Color(0xFF2DD4BF), // Bright Teal for Dabt/reading signs
    ),
    ayahOutline: Color(0x35EAB308), // Soft amber outline
    ambientGlow: Color(0x2510B981), // Gentle emerald glow
    success: Color(0xFF10B981), // Calming emerald green success
    warning: Color(0xFFF59E0B), // Warm candlelight honey amber (pure warm amber, zero glare)
    error: Color(0xFFF87171), // Warm Terracotta Crimson error
    info: Color(0xFF38BDF8),
    cyan: Color(0xFF06B6D4),
    indigo: Color(0xFF818CF8),
    emerald: Color(0xFF10B981),
  );

  Future<void> load() async {
    try {
      final prefs = await _getPrefs();

      if (prefs.containsKey('lang')) {
        final langStr = prefs.getString('lang');
        try {
          _lang = AppLanguage.values.firstWhere((l) => l.name == langStr);
        } catch (_) {
          _lang = (langStr == 'en') ? AppLanguage.en : AppLanguage.id;
        }
      }
      if (prefs.containsKey('theme')) {
        final themeStr = prefs.getString('theme');
        try {
          _theme = AppTheme.values.firstWhere((t) => t.name == themeStr);
        } catch (_) {
          _theme =
              (themeStr == 'dark' || themeStr == 'oled' || themeStr == 'black')
                  ? AppTheme.black
                  : AppTheme.white;
        }
      } else {
        final brightness =
            WidgetsBinding.instance.platformDispatcher.platformBrightness;
        _theme =
            brightness == Brightness.dark ? AppTheme.black : AppTheme.white;
      }
      isBlurMode = prefs.getBool('blurMode') ?? false;
      blurModeNotifier.value = isBlurMode;
      isTajweedColoring = prefs.getBool('tajweedColoring') ?? false;
      tajweedColoringNotifier.value = isTajweedColoring;

      tajweedClickCount = prefs.getInt('tajweed_click_count') ?? 0;
      // Migrate old boolean value if present
      if (tajweedClickCount == 0 &&
          (prefs.getBool('has_clicked_tajweed_word') ?? false)) {
        tajweedClickCount = 10;
      }
      hasClickedTajweedNotifier.value = (tajweedClickCount >= 10);

      mushafAudioClickCount = prefs.getInt('mushaf_audio_click_count') ?? 0;
      maglisCommunityTapCount = prefs.getInt('maglis_community_tap_count') ?? 0;
      _maglisUserName = prefs.getString('maglis_user_name') ?? '';
      _profileDisplayName = prefs.getString('profile_display_name') ?? '';
      _mistakeAlertEnabled = prefs.getBool('mistake_alert_enabled') ?? true;
      _buttonSoundEnabled = prefs.getBool('button_sound_enabled') ?? true;
      buttonSoundNotifier.value = _buttonSoundEnabled;
      _prayerButtonSoundEnabled =
          prefs.getBool('prayer_button_sound_enabled') ?? false;
      prayerButtonSoundNotifier.value = _prayerButtonSoundEnabled;
      final savedLayoutPref = prefs.getString('device_layout_pref');
      if (savedLayoutPref != null) {
        try {
          _deviceLayoutPreference = DeviceLayoutPreference.values
              .firstWhere((e) => e.name == savedLayoutPref);
        } catch (_) {
          _deviceLayoutPreference = DeviceLayoutPreference.auto;
        }
      }
      deviceLayoutNotifier.value = _deviceLayoutPreference;
      final savedTvMicId = prefs.getString('tv_preferred_mic_id');
      _tvPreferredMicId =
          (savedTvMicId != null && savedTvMicId.isNotEmpty) ? savedTvMicId : null;
      tvPreferredMicIdNotifier.value = _tvPreferredMicId;
      _tvPreferVoiceRecognitionSource =
          prefs.getBool('tv_prefer_voice_rec_source') ?? true;
      tvPreferVoiceRecognitionSourceNotifier.value =
          _tvPreferVoiceRecognitionSource;
      final savedTvMicAction = prefs.getString('tv_remote_mic_action');
      if (savedTvMicAction != null) {
        try {
          _tvRemoteMicAction = TvRemoteMicAction.values
              .firstWhere((e) => e.name == savedTvMicAction);
        } catch (_) {
          _tvRemoteMicAction = TvRemoteMicAction.auto;
        }
      }
      tvRemoteMicActionNotifier.value = _tvRemoteMicAction;
      final savedMushafLayout = prefs.getString('mushaf_page_layout_mode');
      if (savedMushafLayout != null) {
        try {
          _mushafPageLayoutMode = MushafPageLayoutMode.values
              .firstWhere((e) => e.name == savedMushafLayout);
        } catch (_) {
          _mushafPageLayoutMode = MushafPageLayoutMode.auto;
        }
      }
      mushafPageLayoutNotifier.value = _mushafPageLayoutMode;
      _autoTalqinEnabled = prefs.getBool('auto_talqin_enabled') ?? false;
      autoTalqinNotifier.value = _autoTalqinEnabled;
      _talqinLengthMode = prefs.getString('talqin_length_mode') ?? '1';
      talqinLengthNotifier.value = _talqinLengthMode;
      _sambungAyatEnabled = prefs.getBool('sambung_ayat_enabled') ?? false;
      sambungAyatNotifier.value = _sambungAyatEnabled;
      _sambungAyatLengthMode = prefs.getString('sambung_ayat_length_mode') ?? '1';
      sambungAyatLengthNotifier.value = _sambungAyatLengthMode;
      _sambungAyatDelaySeconds = prefs.getInt('sambung_ayat_delay_seconds') ?? 3;
      sambungAyatDelayNotifier.value = _sambungAyatDelaySeconds;
      prayerAutoNext = prefs.getBool('prayer_auto_next') ?? true;
      prayerAutoNextNotifier.value = prayerAutoNext;

      final savedPrayerCfg = PrayerFlowConfig.tryFromJsonString(
        prefs.getString('prayer_flow_config'),
      );
      if (savedPrayerCfg != null) {
        prayerFlowConfig = savedPrayerCfg;
        prayerFlowConfigNotifier.value = savedPrayerCfg;
      }

      final savedPresetsRaw = prefs.getString('prayer_flow_presets');
      if (savedPresetsRaw != null && savedPresetsRaw.isNotEmpty) {
        try {
          final decoded = jsonDecode(savedPresetsRaw);
          if (decoded is List) {
            final parsed = <PrayerFlowPreset>[];
            for (final item in decoded) {
              if (item is Map<String, dynamic>) {
                parsed.add(PrayerFlowPreset.fromJson(item));
              } else if (item is Map) {
                parsed.add(
                  PrayerFlowPreset.fromJson(Map<String, dynamic>.from(item)),
                );
              }
            }
            savedPrayerPresets = parsed;
            savedPrayerPresetsNotifier.value = List.unmodifiable(parsed);
          }
        } catch (_) {}
      }

      final seenBanners = prefs.getStringList('seen_banner_ids');
      if (seenBanners != null) {
        _seenBannerIds.addAll(seenBanners);
      }

      lastSurah = QuranMetadata.clampSurah(prefs.getInt('last_surah') ?? 1);
      lastAyah = (prefs.getInt('last_ayah') ?? 1).clamp(1, 286);
      lastPositionNotifier.value = (surah: lastSurah, ayah: lastAyah);
      final savedPage = prefs.getInt('last_mushaf_page');
      if (savedPage != null && QuranMetadata.isValidPage(savedPage)) {
        currentMushafPage.value = savedPage;
      }

      startAtHome = prefs.getBool('start_at_home') ?? true;
      startAtHomeNotifier.value = startAtHome;
      if (!isPrayerMode) {
        isHomeMode = startAtHome;
        homeModeNotifier.value = isHomeMode;
      }

      isMushafMode = prefs.getBool('mushafMode') ?? true;
      mushafModeNotifier.value = isMushafMode;
      showInlineTranslationNotifier.value =
          prefs.getBool('showInlineTranslation') ?? true;
      mushafLiveSubtitleNotifier.value =
          prefs.getBool('mushafLiveSubtitle') ?? true;
      isIqroMode = prefs.getBool('iqroMode') ?? false;
      iqroModeNotifier.value = isIqroMode;
      iqroJilid = (prefs.getInt('iqroJilid') ?? 1).clamp(1, 6);
      final int maxIqroPage = iqroJilid == 1 ? 32 : 30;
      iqroPage = (prefs.getInt('iqroPage') ?? 1).clamp(1, maxIqroPage);
      iqroPositionNotifier.value = (jilid: iqroJilid, page: iqroPage);
      autoScrollSpeed = prefs.getInt('autoScrollSpeed') ?? 2;
      hasChosenAutoScrollSpeed = prefs.getBool('has_chosen_speed') ?? false;
      hasSeenMaglisExplanation =
          prefs.getBool('has_seen_maglis_explanation') ?? false;
      if (prefs.containsKey('fontSize')) {
        fontSizeNotifier.value = prefs.getDouble('fontSize') ?? 28.0;
      }

      final savedStrictness = prefs.getString('ai_strictness');
      aiStrictness = savedStrictness != null
          ? MatchingStrictness.fromName(savedStrictness)
          : MatchingStrictness.normal;
      _trackerConfig = _buildTrackerConfig(aiStrictness);
      trackerConfigNotifier.value = _trackerConfig;

      final savedContJson = prefs.getString('maglis_continuity_v1');
      if (savedContJson != null && savedContJson.isNotEmpty) {
        try {
          final parsed = MaglisContinuityInfo.fromJson(
            Map<String, dynamic>.from(jsonDecode(savedContJson) as Map),
          );
          if (!parsed.isExpired && parsed.roomCode.length == 5) {
            maglisContinuityNotifier.value = parsed;
          } else {
            await prefs.remove('maglis_continuity_v1');
          }
        } catch (_) {
          await prefs.remove('maglis_continuity_v1');
        }
      }

      _tahfizKidsMode = prefs.getBool('tahfiz_kids_mode_v1') ?? false;
      _hasChosenTahfizMode = prefs.getBool('tahfiz_mode_chosen_v1') ?? false;
      _kidsXp = prefs.getInt('tahfiz_kids_xp_v1') ?? 0;
      _kidsCoins = prefs.getInt('tahfiz_kids_coins_v1') ?? 50;
      _kidsStreak = prefs.getInt('tahfiz_kids_streak_v1') ?? 0;
      _kidsHearts = (prefs.getInt('tahfiz_kids_hearts_v1') ?? 3).clamp(0, 3);
      tahfizKidsModeNotifier.value = _tahfizKidsMode;
      tahfizModeChosenNotifier.value = _hasChosenTahfizMode;
      kidsStatsVersionNotifier.value++;

      themeNotifier.value = _theme;
      languageNotifier.value = _lang;
      modeNotifier.value = currentMode;

      notifyListeners();
    } catch (e) {
      DebugLogger.logSimple('AppState', "Error loading settings: $e");
    }
  }

  /// Restores all cached in-memory settings to factory defaults and reloads from SharedPreferences.
  Future<void> resetToFactoryDefaults() async {
    _lang = AppLanguage.id;
    _deviceLayoutPreference = DeviceLayoutPreference.auto;
    deviceLayoutNotifier.value = DeviceLayoutPreference.auto;
    _tvPreferredMicId = null;
    tvPreferredMicIdNotifier.value = null;
    _tvPreferVoiceRecognitionSource = true;
    tvPreferVoiceRecognitionSourceNotifier.value = true;
    _tvRemoteMicAction = TvRemoteMicAction.auto;
    tvRemoteMicActionNotifier.value = TvRemoteMicAction.auto;
    _mushafPageLayoutMode = MushafPageLayoutMode.auto;
    mushafPageLayoutNotifier.value = MushafPageLayoutMode.auto;
    currentMushafPage.value = 1;
    maglisContinuityNotifier.value = null;
    fontSizeNotifier.value = 28.0;
    prayerFlowConfig = PrayerFlowConfig.defaultConfig();
    prayerFlowConfigNotifier.value = PrayerFlowConfig.defaultConfig();
    savedPrayerPresets = const [];
    savedPrayerPresetsNotifier.value = const [];
    _tahfizKidsMode = false;
    _hasChosenTahfizMode = false;
    _kidsXp = 0;
    _kidsCoins = 50;
    _kidsStreak = 0;
    _kidsHearts = 3;
    tahfizKidsModeNotifier.value = false;
    tahfizModeChosenNotifier.value = false;
    kidsStatsVersionNotifier.value++;
    _seenBannerIds.clear();
    await load();
  }
}

/// Curated authentic Tajweed color palette for static vector marks.
class TajweedPalette {
  final Color madd;
  final Color iqlab;
  final Color waqf;
  final Color tanwin;
  final Color harakah;
  final Color dabt;

  const TajweedPalette({
    required this.madd,
    required this.iqlab,
    required this.waqf,
    required this.tanwin,
    required this.harakah,
    required this.dabt,
  });
}

/// 2026 Design Token Palette used across the application.
///
/// Implements WCAG AA/AAA compliant Obsidian / Slate dark mode architecture,
/// clean spacious light mode, and vibrant 2026 accents (Emerald Glow, Cyan Spark, Electric Indigo).
class ThemeColors {
  final Color bg;
  final Color surface;
  final Color surfaceHigh;
  final Color surfaceVariant;
  final Color glassSurface;
  final Color border;
  final Color cardBorder;
  final Color primary;
  final Color onPrimary;
  final Color secondary;
  final Color gold;
  final Color green;
  final Color red;
  final Color muted;
  final Color currentWord;
  final Color wordHighlight;
  final Color text;
  final Color textSecondary;
  final Color tashkeel;
  final TajweedPalette tajweed;
  final Color ayahOutline;
  final Color ambientGlow;
  final Color success;
  final Color warning;
  final Color error;
  final Color info;
  final Color cyan;
  final Color indigo;
  final Color emerald;

  const ThemeColors({
    required this.bg,
    required this.surface,
    required this.surfaceHigh,
    required this.surfaceVariant,
    required this.glassSurface,
    required this.border,
    required this.cardBorder,
    required this.primary,
    required this.onPrimary,
    required this.secondary,
    required this.gold,
    required this.green,
    required this.red,
    required this.muted,
    required this.currentWord,
    required this.wordHighlight,
    required this.text,
    required this.textSecondary,
    required this.tashkeel,
    required this.tajweed,
    required this.ayahOutline,
    required this.ambientGlow,
    required this.success,
    required this.warning,
    required this.error,
    required this.info,
    required this.cyan,
    required this.indigo,
    required this.emerald,
  });

  /// A faded version of gold for subtle backgrounds.
  Color get goldFade => gold.withValues(alpha: 0.25);

  /// A faded version of primary for subtle pill backgrounds.
  Color get primaryFade => primary.withValues(alpha: 0.12);

  /// Modern eye-comforting word recitation text colors:
  /// green = correct, red = skipped, yellow/warning = wrong/mistake
  Color get wordCorrect => green;
  Color get wordSkipped => red;
  Color get wordWrong => warning;
}

/// Persisted snapshot of an active/recently dropped Majlis session for
/// WhatsApp-style 1-tap call continuity across reconnects and app restarts.
class MaglisContinuityInfo {
  static const int ttlMs = 2 * 60 * 60 * 1000; // 2 hours

  final String roomCode;
  final bool isHost;
  final String? hostPrivHex;
  final int page;
  final int surah;
  final int ayah;
  final int updatedAtMs;

  const MaglisContinuityInfo({
    required this.roomCode,
    required this.isHost,
    this.hostPrivHex,
    required this.page,
    required this.surah,
    required this.ayah,
    required this.updatedAtMs,
  });

  bool get isExpired =>
      (DateTime.now().millisecondsSinceEpoch - updatedAtMs) > ttlMs;

  Map<String, dynamic> toJson() => {
        'roomCode': roomCode,
        'isHost': isHost,
        if (hostPrivHex != null) 'hostPrivHex': hostPrivHex,
        'page': page,
        'surah': surah,
        'ayah': ayah,
        'updatedAtMs': updatedAtMs,
      };

  factory MaglisContinuityInfo.fromJson(Map<String, dynamic> json) {
    return MaglisContinuityInfo(
      roomCode: (json['roomCode'] as String?) ?? '',
      isHost: json['isHost'] == true,
      hostPrivHex: json['hostPrivHex'] as String?,
      page: (json['page'] as int?) ?? 1,
      surah: (json['surah'] as int?) ?? 1,
      ayah: (json['ayah'] as int?) ?? 1,
      updatedAtMs: (json['updatedAtMs'] as int?) ?? 0,
    );
  }
}
