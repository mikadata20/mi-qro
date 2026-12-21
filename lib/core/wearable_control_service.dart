import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../audio/quran_audio_handler.dart';
import '../audio/quran_audio_service.dart';
import '../mushaf/mushaf_provider.dart';
import 'app_state.dart';
import 'highlighting_controller.dart';
import 'platform_utils.dart';
import 'tv_cast_service.dart';

/// Determines what the smartwatch / Bluetooth AVRCP `Next` and `Previous`
/// buttons control across Murottal Player, Mushaf reading, and TV Screen Cast.
enum WearableSkipMode {
  surah('surah'),
  ayah('ayah'),
  page('page');

  final String id;
  const WearableSkipMode(this.id);

  static WearableSkipMode fromId(String? raw) {
    for (final m in values) {
      if (m.id == raw) return m;
    }
    return WearableSkipMode.surah;
  }

  String label(bool isIndonesian) {
    switch (this) {
      case WearableSkipMode.surah:
        return isIndonesian ? 'Pindah Surat (1–114)' : 'Switch Surah (1–114)';
      case WearableSkipMode.ayah:
        return isIndonesian ? 'Pindah Ayat' : 'Switch Ayah';
      case WearableSkipMode.page:
        return isIndonesian ? 'Pindah Halaman Mushaf' : 'Turn Mushaf Page';
    }
  }

  String shortBadge(bool isIndonesian) {
    switch (this) {
      case WearableSkipMode.surah:
        return isIndonesian ? 'Mode Surat' : 'Surah Mode';
      case WearableSkipMode.ayah:
        return isIndonesian ? 'Mode Ayat' : 'Ayah Mode';
      case WearableSkipMode.page:
        return isIndonesian ? 'Mode Halaman' : 'Page Mode';
    }
  }
}

/// Snapshot of metadata pushed to connected Bluetooth AVRCP smartwatches
/// (e.g. Aolon GT6 Pro, Huawei, Amazfit, Xiaomi, Apple Watch, TWS, Car BT).
@immutable
class WearableNowPlayingMeta {
  final String title;
  final String artist;
  final String album;
  final bool isPlaying;
  final int surah;
  final int ayah;
  final int page;
  final bool isTvCastConnected;

  const WearableNowPlayingMeta({
    required this.title,
    required this.artist,
    required this.album,
    required this.isPlaying,
    required this.surah,
    required this.ayah,
    required this.page,
    required this.isTvCastConnected,
  });

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is WearableNowPlayingMeta &&
        other.title == title &&
        other.artist == artist &&
        other.album == album &&
        other.isPlaying == isPlaying &&
        other.surah == surah &&
        other.ayah == ayah &&
        other.page == page &&
        other.isTvCastConnected == isTvCastConnected;
  }

  @override
  int get hashCode => Object.hash(
        title,
        artist,
        album,
        isPlaying,
        surah,
        ayah,
        page,
        isTvCastConnected,
      );
}

/// Unified Smartwatch & Bluetooth AVRCP Remote Control coordinator.
///
/// Supports:
/// - **Android** (Aolon GT6 Pro, Huawei, Amazfit, Xiaomi, Galaxy Watch, TWS, Car BT)
///   via a lightweight native `android.media.session.MediaSession` in `MainActivity`
///   (no Foreground Service required — Play Store FGS safe).
/// - **iOS** (Aolon GT6 Pro paired to iPhone, Apple Watch, AirPods) via
///   `QuranAudioHandler` (`MPRemoteCommandCenter` & `MPNowPlayingInfoCenter`).
/// - Seamless synchronization across:
///   1. **Murottal Player** (Play/Pause/Next/Prev Surah, Ayah, or Page)
///   2. **Mushaf Reading Mode** (even without audio playing, via Standby Remote mode)
///   3. **TV Screen Cast** (updates phone + TV screen & TV speakers simultaneously)
class WearableControlService {
  WearableControlService._();
  static final WearableControlService instance = WearableControlService._();

  static const MethodChannel _channel =
      MethodChannel('com.ngabar.app/wearable_media');

  static const String _prefEnabled = 'wearable_remote_enabled';
  static const String _prefSkipMode = 'wearable_remote_skip_mode';
  static const String _prefStandbyMushaf = 'wearable_remote_standby_mushaf';
  static const String _prefAutoPlayOnSkip = 'wearable_remote_autoplay_on_skip';

  final ValueNotifier<bool> enabledNotifier = ValueNotifier<bool>(true);
  final ValueNotifier<WearableSkipMode> skipModeNotifier =
      ValueNotifier<WearableSkipMode>(WearableSkipMode.surah);
  final ValueNotifier<bool> standbyMushafRemoteNotifier =
      ValueNotifier<bool>(false);
  final ValueNotifier<bool> autoPlayOnSurahSkipNotifier =
      ValueNotifier<bool>(true);
  final ValueNotifier<String?> lastWatchEventNotifier =
      ValueNotifier<String?>(null);
  final ValueNotifier<WearableNowPlayingMeta> nowPlayingMetaNotifier =
      ValueNotifier<WearableNowPlayingMeta>(
    const WearableNowPlayingMeta(
      title: '1. Al-Fatihah • Ayat 1',
      artist: 'Mushaf • Mode Surat',
      album: 'Mi-Qro Al-Quran',
      isPlaying: false,
      surah: 1,
      ayah: 1,
      page: 1,
      isTvCastConnected: false,
    ),
  );

  bool _initialized = false;
  bool _listenersAttached = false;
  HighlightingController? _controller;
  Timer? _metaSyncDebounce;
  String? _lastCommandName;
  DateTime? _lastCommandAt;

  bool get isEnabled => enabledNotifier.value;
  WearableSkipMode get skipMode => skipModeNotifier.value;
  bool get isStandbyMushafRemote => standbyMushafRemoteNotifier.value;
  bool get autoPlayOnSurahSkip => autoPlayOnSurahSkipNotifier.value;

  // ── Pure Navigation & Formatting Helpers (Unit-Testable) ──────────────────

  /// Computes the next Surah in `1..114` with wrap-around (`114 -> 1`).
  static int computeNextSurah(int currentSurah) {
    final s = QuranMetadata.clampSurah(currentSurah);
    return s >= 114 ? 1 : s + 1;
  }

  /// Computes the previous Surah in `1..114` with wrap-around (`1 -> 114`).
  static int computePrevSurah(int currentSurah) {
    final s = QuranMetadata.clampSurah(currentSurah);
    return s <= 1 ? 114 : s - 1;
  }

  /// Computes the next Mushaf page in `1..604` with wrap-around (`604 -> 1`).
  static int computeNextPage(int currentPage) {
    final p = QuranMetadata.clampPage(currentPage);
    return p >= 604 ? 1 : p + 1;
  }

  /// Computes the previous Mushaf page in `1..604` with wrap-around (`1 -> 604`).
  static int computePrevPage(int currentPage) {
    final p = QuranMetadata.clampPage(currentPage);
    return p <= 1 ? 604 : p - 1;
  }

  /// Builds compact, high-legibility AVRCP metadata optimized for small
  /// smartwatch screens (e.g. Aolon GT6 Pro 1.43" AMOLED).
  static WearableNowPlayingMeta buildMetadata({
    required int surah,
    required int ayah,
    required int page,
    required bool isPlaying,
    required WearableSkipMode skipMode,
    required String qariShortName,
    required bool isTvCastConnected,
    required bool isIndonesian,
  }) {
    final safeSurah = QuranMetadata.clampSurah(surah);
    final maxAyah = QuranMetadata.getAyahCount(safeSurah);
    final safeAyah = ayah.clamp(1, maxAyah > 0 ? maxAyah : 1);
    final safePage = QuranMetadata.clampPage(page);
    final surahName = QuranMetadata.getSurahNameEnglish(safeSurah);

    final String title = skipMode == WearableSkipMode.page
        ? (isIndonesian
            ? 'Hal. $safePage • $safeSurah. $surahName'
            : 'Pg. $safePage • $safeSurah. $surahName')
        : (isIndonesian
            ? '$safeSurah. $surahName • Ayat $safeAyah'
            : '$safeSurah. $surahName • Ayah $safeAyah');

    final List<String> artistParts = [];
    if (isTvCastConnected) {
      artistParts.add('TV Cast');
    }
    if (isPlaying) {
      artistParts.add(qariShortName);
    } else {
      artistParts.add('Mushaf');
    }
    artistParts.add(skipMode.shortBadge(isIndonesian));

    final String album = isIndonesian
        ? 'Mi-Qro • Hal. $safePage'
        : 'Mi-Qro • Page $safePage';

    return WearableNowPlayingMeta(
      title: title,
      artist: artistParts.join(' • '),
      album: album,
      isPlaying: isPlaying,
      surah: safeSurah,
      ayah: safeAyah,
      page: safePage,
      isTvCastConnected: isTvCastConnected,
    );
  }

  // ── Lifecycle & Persistence ───────────────────────────────────────────────

  Future<void> init() async {
    if (_initialized) return;
    _initialized = true;

    try {
      final prefs = await SharedPreferences.getInstance();
      enabledNotifier.value = prefs.getBool(_prefEnabled) ?? true;
      skipModeNotifier.value =
          WearableSkipMode.fromId(prefs.getString(_prefSkipMode));
      standbyMushafRemoteNotifier.value =
          prefs.getBool(_prefStandbyMushaf) ?? false;
      autoPlayOnSurahSkipNotifier.value =
          prefs.getBool(_prefAutoPlayOnSkip) ?? true;
    } catch (_) {}

    if (PlatformCapabilities.isAndroid) {
      _channel.setMethodCallHandler(_onNativeMethodCall);
      await _pushNativeEnabledState();
    }

    _attachListeners();
    scheduleMetadataSync(immediate: true);

    if (PlatformCapabilities.isAndroid &&
        enabledNotifier.value &&
        standbyMushafRemoteNotifier.value) {
      unawaited(claimStandbyFocus());
    }
  }

  void attachController(HighlightingController controller) {
    if (identical(_controller, controller)) return;
    _controller?.removeListener(_onStateChanged);
    _controller?.activeAyah.removeListener(_onStateChanged);
    _controller = controller;
    _controller?.addListener(_onStateChanged);
    _controller?.activeAyah.addListener(_onStateChanged);
    scheduleMetadataSync(immediate: true);
  }

  void dispose() {
    _metaSyncDebounce?.cancel();
    _metaSyncDebounce = null;
    _controller?.removeListener(_onStateChanged);
    _controller?.activeAyah.removeListener(_onStateChanged);
    _controller = null;
    _detachListeners();
    if (PlatformCapabilities.isAndroid) {
      _channel.setMethodCallHandler(null);
    }
    _initialized = false;
  }

  void _attachListeners() {
    if (_listenersAttached) return;
    _listenersAttached = true;

    final app = AppState.instance;
    app.lastPositionNotifier.addListener(_onStateChanged);
    app.currentMushafPage.addListener(_onStateChanged);
    app.languageNotifier.addListener(_onStateChanged);

    final audio = QuranAudioService.instance;
    audio.isPlayingNotifier.addListener(_onStateChanged);
    audio.audioEventRevisionNotifier.addListener(_onStateChanged);
    audio.selectedQariNotifier.addListener(_onStateChanged);

    TvCastService.instance.isConnectedNotifier.addListener(_onTvCastChanged);
  }

  void _detachListeners() {
    if (!_listenersAttached) return;
    _listenersAttached = false;

    final app = AppState.instance;
    app.lastPositionNotifier.removeListener(_onStateChanged);
    app.currentMushafPage.removeListener(_onStateChanged);
    app.languageNotifier.removeListener(_onStateChanged);

    final audio = QuranAudioService.instance;
    audio.isPlayingNotifier.removeListener(_onStateChanged);
    audio.audioEventRevisionNotifier.removeListener(_onStateChanged);
    audio.selectedQariNotifier.removeListener(_onStateChanged);

    TvCastService.instance.isConnectedNotifier.removeListener(_onTvCastChanged);
  }

  void _onStateChanged() {
    scheduleMetadataSync();
  }

  void _onTvCastChanged() {
    scheduleMetadataSync(immediate: true);
    // When TV Cast connects and wearable control is enabled, claim Android
    // AVRCP media focus once so the watch can immediately steer the TV!
    if (TvCastService.instance.isConnected &&
        enabledNotifier.value &&
        PlatformCapabilities.isAndroid) {
      unawaited(claimStandbyFocus());
    }
  }

  // ── User Settings API ─────────────────────────────────────────────────────

  Future<void> setEnabled(bool enabled) async {
    if (enabledNotifier.value == enabled) return;
    enabledNotifier.value = enabled;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_prefEnabled, enabled);
    } catch (_) {}
    await _pushNativeEnabledState();
    if (enabled) {
      scheduleMetadataSync(immediate: true);
      if (standbyMushafRemoteNotifier.value) {
        unawaited(claimStandbyFocus());
      }
    }
  }

  Future<void> setSkipMode(WearableSkipMode mode) async {
    if (skipModeNotifier.value == mode) return;
    skipModeNotifier.value = mode;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefSkipMode, mode.id);
    } catch (_) {}
    scheduleMetadataSync(immediate: true);
  }

  Future<void> setStandbyMushafRemote(bool enabled) async {
    if (standbyMushafRemoteNotifier.value == enabled) return;
    standbyMushafRemoteNotifier.value = enabled;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_prefStandbyMushaf, enabled);
    } catch (_) {}
    if (enabled && enabledNotifier.value) {
      await claimStandbyFocus();
    }
    scheduleMetadataSync(immediate: true);
  }

  Future<void> setAutoPlayOnSurahSkip(bool enabled) async {
    if (autoPlayOnSurahSkipNotifier.value == enabled) return;
    autoPlayOnSurahSkipNotifier.value = enabled;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_prefAutoPlayOnSkip, enabled);
    } catch (_) {}
  }

  /// Claims Android Bluetooth AVRCP media focus by pulsing a tiny 80ms silent
  /// audio frame through `AudioTrack` on `USAGE_MEDIA` and activating the
  /// native `MediaSession`. This allows RTOS smartwatches like Aolon GT6 Pro to
  /// display current Surah/Page and flip Mushaf/TV Cast even when audio is off.
  Future<bool> claimStandbyFocus() async {
    if (!enabledNotifier.value) return false;
    scheduleMetadataSync(immediate: true);
    if (!PlatformCapabilities.isAndroid) return true;
    try {
      final ok = await _channel.invokeMethod<bool>('claimStandbyFocus');
      return ok ?? false;
    } catch (_) {
      return false;
    }
  }

  // ── Native Bridge & Metadata Push ─────────────────────────────────────────

  Future<void> _pushNativeEnabledState() async {
    if (!PlatformCapabilities.isAndroid) return;
    try {
      await _channel.invokeMethod<bool>('setSessionEnabled', {
        'enabled': enabledNotifier.value,
      });
    } catch (_) {}
  }

  void scheduleMetadataSync({bool immediate = false}) {
    _metaSyncDebounce?.cancel();
    if (immediate) {
      unawaited(_pushMetadataNow());
      return;
    }
    _metaSyncDebounce = Timer(const Duration(milliseconds: 90), () {
      unawaited(_pushMetadataNow());
    });
  }

  ({int surah, int ayah, int page}) _resolveCurrentCoordinates() {
    final app = AppState.instance;
    final audio = QuranAudioService.instance;
    final ctrl = _controller ?? app.highlightingController;

    int surah;
    int ayah;
    if ((audio.isPlaying || audio.isBuffering || audio.isPaused) &&
        audio.activeSurah != null &&
        audio.activeAyah != null) {
      surah = audio.activeSurah!;
      ayah = audio.activeAyah!;
    } else if (ctrl?.activeAyahCoordinate != null) {
      final coord = ctrl!.activeAyahCoordinate!;
      surah = coord.$1;
      ayah = coord.$2;
    } else {
      surah = app.lastSurah;
      ayah = app.lastAyah;
    }

    surah = QuranMetadata.clampSurah(surah);
    final maxAyah = QuranMetadata.getAyahCount(surah);
    ayah = ayah.clamp(1, maxAyah > 0 ? maxAyah : 1);

    final int page = MushafProvider.instance.getPageForAyah(surah, ayah) ??
        QuranMetadata.clampPage(app.currentMushafPage.value);

    return (surah: surah, ayah: ayah, page: page);
  }

  Future<void> _pushMetadataNow() async {
    final app = AppState.instance;
    final audio = QuranAudioService.instance;
    final coords = _resolveCurrentCoordinates();

    final meta = buildMetadata(
      surah: coords.surah,
      ayah: coords.ayah,
      page: coords.page,
      isPlaying: audio.isPlaying || audio.isBuffering,
      skipMode: skipModeNotifier.value,
      qariShortName: audio.selectedQari.shortName,
      isTvCastConnected: TvCastService.instance.isConnected,
      isIndonesian: app.isIndonesian,
    );

    nowPlayingMetaNotifier.value = meta;

    if (!enabledNotifier.value) return;

    if (PlatformCapabilities.isAndroid) {
      try {
        await _channel.invokeMethod<bool>('updateMetadata', {
          'title': meta.title,
          'artist': meta.artist,
          'album': meta.album,
          'isPlaying': meta.isPlaying,
          'positionMs': audio.currentPositionMs,
          // Provide a non-zero track duration so RTOS watches (like Aolon GT6 Pro)
          // keep Next/Previous AVRCP controls enabled even in silent Mushaf mode.
          'durationMs': 300000,
        });
      } catch (_) {}
    } else if (PlatformCapabilities.isIOS) {
      QuranAudioHandler.instance.updateWearableMetadata(meta);
    }
  }

  Future<dynamic> _onNativeMethodCall(MethodCall call) async {
    if (call.method == 'onMediaCommand') {
      final args = call.arguments;
      String? command;
      String source = 'watch';
      if (args is Map) {
        command = args['command']?.toString();
        source = args['source']?.toString() ?? 'watch';
      } else if (args is String) {
        command = args;
      }
      if (command != null && command.isNotEmpty) {
        await handleRemoteCommand(command, source: source);
        return true;
      }
    }
    return null;
  }

  // ── Command Execution (Player + Mushaf + TV Cast) ─────────────────────────

  /// Executes a remote media command (`next`, `previous`, `play`, `pause`,
  /// `playPause`, `stop`) originating from a smartwatch, Bluetooth AVRCP
  /// controller, iOS lockscreen/Apple Watch, or in-app test buttons.
  Future<void> handleRemoteCommand(
    String command, {
    String source = 'watch',
  }) async {
    if (!enabledNotifier.value && source != 'test') return;

    final String norm = command.trim().toLowerCase();
    // Deduplicate rapid double-events from OEM phones that fire both
    // MediaSession.Callback and KeyEvent for the same button press.
    final now = DateTime.now();
    if (source != 'test' &&
        _lastCommandName == norm &&
        _lastCommandAt != null &&
        now.difference(_lastCommandAt!) < const Duration(milliseconds: 220)) {
      return;
    }
    _lastCommandName = norm;
    _lastCommandAt = now;

    final app = AppState.instance;
    final audio = QuranAudioService.instance;
    final isId = app.isIndonesian;

    switch (norm) {
      case 'next':
        await _handleSkip(forward: true, source: source);
        break;
      case 'previous':
      case 'prev':
        await _handleSkip(forward: false, source: source);
        break;
      case 'play':
        await _handlePlay(source: source);
        break;
      case 'pause':
        await audio.pause();
        _recordEvent(isId ? '⏸ Jeda Murottal' : '⏸ Paused Murottal', source);
        break;
      case 'playpause':
      case 'toggle':
        if (audio.isPlaying || audio.isBuffering) {
          await audio.pause();
          _recordEvent(isId ? '⏸ Jeda Murottal' : '⏸ Paused Murottal', source);
        } else {
          await _handlePlay(source: source);
        }
        break;
      case 'stop':
        await audio.stop();
        _recordEvent(isId ? '⏹ Murottal Dihentikan' : '⏹ Stopped Murottal', source);
        break;
    }

    scheduleMetadataSync(immediate: true);
  }

  Future<void> _handlePlay({required String source}) async {
    final app = AppState.instance;
    final audio = QuranAudioService.instance;
    final isId = app.isIndonesian;

    if (audio.isPaused) {
      await audio.resume();
      final coords = _resolveCurrentCoordinates();
      final surahName = QuranMetadata.getSurahNameEnglish(coords.surah);
      _recordEvent(
        isId
            ? '▶ Lanjut $surahName:${coords.ayah}'
            : '▶ Resumed $surahName:${coords.ayah}',
        source,
      );
      return;
    }

    final coords = _resolveCurrentCoordinates();
    await _syncPhoneAndTvPosition(
      surah: coords.surah,
      ayah: coords.ayah,
      page: coords.page,
    );
    await audio.play(
      surah: coords.surah,
      ayah: coords.ayah,
      continuous: true,
    );
    final surahName = QuranMetadata.getSurahNameEnglish(coords.surah);
    _recordEvent(
      isId
          ? '▶ Putar ${coords.surah}. $surahName:${coords.ayah}'
          : '▶ Playing ${coords.surah}. $surahName:${coords.ayah}',
      source,
    );
  }

  Future<void> _handleSkip({
    required bool forward,
    required String source,
  }) async {
    final app = AppState.instance;
    final audio = QuranAudioService.instance;
    final isId = app.isIndonesian;
    final bool wasAudioActive = audio.isPlaying || audio.isBuffering;
    final coords = _resolveCurrentCoordinates();

    switch (skipModeNotifier.value) {
      case WearableSkipMode.surah:
        final int targetSurah = forward
            ? computeNextSurah(coords.surah)
            : computePrevSurah(coords.surah);
        final int targetAyah = 1;
        final int? targetPage =
            MushafProvider.instance.getPageForAyah(targetSurah, targetAyah);

        await _syncPhoneAndTvPosition(
          surah: targetSurah,
          ayah: targetAyah,
          page: targetPage,
        );

        if (wasAudioActive && autoPlayOnSurahSkipNotifier.value) {
          await audio.play(
            surah: targetSurah,
            ayah: targetAyah,
            continuous: true,
          );
        } else if (audio.isPaused) {
          await audio.stop();
        }

        final name = QuranMetadata.getSurahNameEnglish(targetSurah);
        final arrow = forward ? '⏭' : '⏮';
        _recordEvent(
          isId
              ? '$arrow Surat $targetSurah. $name'
              : '$arrow Surah $targetSurah. $name',
          source,
        );
        break;

      case WearableSkipMode.ayah:
        if (wasAudioActive) {
          if (forward) {
            await audio.skipToNextAyah();
          } else {
            await audio.skipToPreviousAyah();
          }
          final updated = _resolveCurrentCoordinates();
          final name = QuranMetadata.getSurahNameEnglish(updated.surah);
          final arrow = forward ? '⏭' : '⏮';
          _recordEvent(
            isId
                ? '$arrow $name • Ayat ${updated.ayah}'
                : '$arrow $name • Ayah ${updated.ayah}',
            source,
          );
        } else {
          int targetSurah = coords.surah;
          int targetAyah = coords.ayah;
          if (forward) {
            final next = QuranMetadata.getNextAyah(targetSurah, targetAyah);
            if (next != null) {
              targetSurah = next.$1;
              targetAyah = next.$2;
            } else {
              targetSurah = 1;
              targetAyah = 1;
            }
          } else {
            if (targetAyah > 1) {
              targetAyah -= 1;
            } else {
              targetSurah = computePrevSurah(targetSurah);
              targetAyah = QuranMetadata.getAyahCount(targetSurah);
            }
          }
          final int? targetPage =
              MushafProvider.instance.getPageForAyah(targetSurah, targetAyah);
          await _syncPhoneAndTvPosition(
            surah: targetSurah,
            ayah: targetAyah,
            page: targetPage,
          );
          final name = QuranMetadata.getSurahNameEnglish(targetSurah);
          final arrow = forward ? '⏭' : '⏮';
          _recordEvent(
            isId
                ? '$arrow $name • Ayat $targetAyah'
                : '$arrow $name • Ayah $targetAyah',
            source,
          );
        }
        break;

      case WearableSkipMode.page:
        final int targetPage = forward
            ? computeNextPage(app.currentMushafPage.value)
            : computePrevPage(app.currentMushafPage.value);
        final first = MushafProvider.instance.getFirstAyahOnPage(targetPage);
        final int targetSurah = first?.$1 ?? coords.surah;
        final int targetAyah = first?.$2 ?? coords.ayah;

        await _syncPhoneAndTvPosition(
          surah: targetSurah,
          ayah: targetAyah,
          page: targetPage,
        );

        if (wasAudioActive && autoPlayOnSurahSkipNotifier.value) {
          await audio.play(
            surah: targetSurah,
            ayah: targetAyah,
            continuous: true,
          );
        } else if (audio.isPaused) {
          await audio.stop();
        }

        final name = QuranMetadata.getSurahNameEnglish(targetSurah);
        final arrow = forward ? '⏭' : '⏮';
        _recordEvent(
          isId
              ? '$arrow Halaman $targetPage ($name)'
              : '$arrow Page $targetPage ($name)',
          source,
        );
        break;
    }
  }

  /// Synchronizes MushafView, HighlightingController, AppState persistence,
  /// and connected Smart TV Screen Cast in a single unified transaction.
  Future<void> _syncPhoneAndTvPosition({
    required int surah,
    required int ayah,
    int? page,
  }) async {
    final app = AppState.instance;
    final ctrl = _controller ?? app.highlightingController;

    if (ctrl != null) {
      if (ctrl.targetSurah != surah || !ctrl.isEngineSyncedToSurah(surah)) {
        await ctrl.setTargetSurah(
          surah,
          preserveOtherSurahStates: true,
          clearTargetSurah: false,
        );
      }
      ctrl.setManualAyah(surah, ayah);
    }

    await app.saveLastPosition(surah, ayah);
    final resolvedPage =
        page ?? MushafProvider.instance.getPageForAyah(surah, ayah);
    if (resolvedPage != null && QuranMetadata.isValidPage(resolvedPage)) {
      await app.saveMushafPage(resolvedPage);
    }

    // Force an immediate TV Cast refresh if connected so both Single-Ayah and
    // Full-Mushaf-Page TV views update with minimal latency.
    if (TvCastService.instance.isConnected) {
      unawaited(TvCastService.instance.broadcastCurrentAyahNow());
    }
  }

  void _recordEvent(String message, String source) {
    final suffix = TvCastService.instance.isConnected ? ' • TV' : '';
    final tag = source == 'test' ? ' (Simulasi)' : '';
    lastWatchEventNotifier.value = '$message$suffix$tag';
  }
}
