import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import '../audio/quran_audio_service.dart';
import '../audio/quran_timing_service.dart';
import '../iqro/iqro_tajweed_service.dart';
import '../maglis/maglis_core.dart';
import '../maglis/network/maglis_config_manager.dart';
import '../mushaf/mushaf_provider.dart';
import 'app_state.dart';
import 'highlighting_controller.dart';
import 'maglis_link_service.dart';
import 'prayer_schedule_service.dart';
import 'quran_tafsir_chat_service.dart';
import 'quran_translation_service.dart';

/// Visual presentation themes available for the remote Mi-Qro TV Cast receiver.
enum TvCastTheme {
  emeraldNight(
    wireName: 'emeraldNight',
    labelId: 'Emerald Night',
    labelEn: 'Emerald Night',
    previewHex: 0xFF0A241B,
    accentHex: 0xFF10B981,
  ),
  masjidGold(
    wireName: 'masjidGold',
    labelId: 'Masjid Gold',
    labelEn: 'Masjid Gold',
    previewHex: 0xFF24190D,
    accentHex: 0xFFF59E0B,
  ),
  warmMushaf(
    wireName: 'warmMushaf',
    labelId: 'Mushaf Hangat',
    labelEn: 'Warm Mushaf',
    previewHex: 0xFFF5ECD8,
    accentHex: 0xFF059669,
  ),
  highContrast(
    wireName: 'highContrast',
    labelId: 'Kontras Tinggi',
    labelEn: 'High Contrast',
    previewHex: 0xFF000000,
    accentHex: 0xFFFACC15,
  );

  final String wireName;
  final String labelId;
  final String labelEn;
  final int previewHex;
  final int accentHex;

  const TvCastTheme({
    required this.wireName,
    required this.labelId,
    required this.labelEn,
    required this.previewHex,
    required this.accentHex,
  });
}

/// Presentation modes on the remote Smart TV / Projector receiver.
enum TvCastDisplayMode {
  mushaf(
    wireName: 'mushaf',
    labelId: '1 Ayat Fokus',
    labelEn: 'Focus Ayah',
    descId: 'Tadarus & Karaoke Murottal Keluarga',
    descEn: 'Recitation & Family Murottal Karaoke',
  ),
  mushafPage(
    wireName: 'mushaf_page',
    labelId: 'Halaman Penuh',
    labelEn: 'Full Page',
    descId: '1 Halaman Mushaf penuh seperti di HP + backlight live',
    descEn: 'Full Mushaf page like phone + live backlight',
  ),
  tasmi(
    wireName: 'tasmi',
    labelId: "Tasmi'",
    labelEn: "Tasmi'",
    descId: 'Ujian Hafalan: TV disamarkan, terbuka kata demi kata',
    descEn: 'Hifz Exam: TV masked, reveals word-by-word on recite',
  ),
  tarawih(
    wireName: 'tarawih',
    labelId: 'Tarawih',
    labelEn: 'Masjid',
    descId: 'Subtitle Imam Masjid + Auto-Redup Ruku\'/Sujud',
    descEn: 'Live Imam Subtitle + Auto-Dim on Ruku/Sujud',
  ),
  spotlight(
    wireName: 'spotlight',
    labelId: 'Spotlight',
    labelEn: 'Spotlight',
    descId: 'Papan Tulis Laser Tajwid — zoom kata ke layar TV',
    descEn: 'Tajweed Whiteboard — zoom any word onto TV',
  );

  final String wireName;
  final String labelId;
  final String labelEn;
  final String descId;
  final String descEn;

  const TvCastDisplayMode({
    required this.wireName,
    required this.labelId,
    required this.labelEn,
    required this.descId,
    required this.descEn,
  });
}

/// Bookmarked TV / Projector Kiosk code for 1-tap instant reconnection.
@immutable
class SavedCastTv {
  final String code;
  final String name;
  final int lastUsedMs;

  const SavedCastTv({
    required this.code,
    required this.name,
    required this.lastUsedMs,
  });

  Map<String, dynamic> toJson() => {
        'code': code,
        'name': name,
        'lastUsedMs': lastUsedMs,
      };

  static SavedCastTv? fromJson(Map<String, dynamic> m) {
    final code = TvCastService.parseCastCode(m['code']?.toString() ?? '');
    if (code == null) return null;
    final name = (m['name']?.toString() ?? '').trim();
    return SavedCastTv(
      code: code,
      name: name.isEmpty ? 'TV $code' : name,
      lastUsedMs: (m['lastUsedMs'] as num?)?.toInt() ?? 0,
    );
  }
}

/// Serverless Smart TV & Projector Screen Cast sender (`Mi-Qro TV Cast`).
///
/// Supports 4 flagship modes over the existing multi-relay Nostr WebSocket fleet:
/// 1. Mushaf & Family Murottal Karaoke (live AI word highlighting + translation)
/// 2. Asymmetric Dual-Screen Tasmi' Exam (TV hides unread words; HP stays full + Fath hint)
/// 3. Masjid / Tarawih Live Imam Subtitle + Auto-Khusyuk Dimming + 5-Waktu Prayer Schedule
/// 4. Tajweed Whiteboard Laser Spotlight & Real-Time Meter Harakat Oscilloscope
class TvCastService {
  TvCastService._();
  static final TvCastService instance = TvCastService._();

  static const String _prefSavedTvsKey = 'miqro_saved_cast_tvs_v1';

  static String get receiverUrl => '${MaglisLinkService.baseUrl}/cast';

  static String permanentKioskUrlFor(String code, {String? name}) {
    final clean = parseCastCode(code) ?? code;
    final base = '$receiverUrl?c=$clean';
    final trimmed = name?.trim();
    if (trimmed != null && trimmed.isNotEmpty) {
      return '$base&name=${Uri.encodeQueryComponent(trimmed)}';
    }
    return base;
  }

  final ValueNotifier<bool> isConnectedNotifier = ValueNotifier<bool>(false);
  final ValueNotifier<bool> isConnectingNotifier = ValueNotifier<bool>(false);
  final ValueNotifier<String?> roomCodeNotifier = ValueNotifier<String?>(null);
  final ValueNotifier<int> activeRelayCountNotifier = ValueNotifier<int>(0);

  final ValueNotifier<TvCastTheme> themeNotifier =
      ValueNotifier<TvCastTheme>(TvCastTheme.emeraldNight);
  final ValueNotifier<TvCastDisplayMode> displayModeNotifier =
      ValueNotifier<TvCastDisplayMode>(TvCastDisplayMode.mushaf);
  final ValueNotifier<double> fontScaleNotifier = ValueNotifier<double>(1.0);
  final ValueNotifier<bool> showTranslationNotifier = ValueNotifier<bool>(true);
  final ValueNotifier<bool> showWordHighlightNotifier =
      ValueNotifier<bool>(true);

  // TV Audio Output & 0ms Sync controls
  final ValueNotifier<bool> tvAudioEnabledNotifier = ValueNotifier<bool>(true);
  final ValueNotifier<bool> mutePhoneWhenTvAudioNotifier =
      ValueNotifier<bool>(true);

  // Saved Favorite TVs (Permanent Kiosk Codes)
  final ValueNotifier<List<SavedCastTv>> savedTvsNotifier =
      ValueNotifier<List<SavedCastTv>>(const []);
  bool _favoritesLoaded = false;

  // Asymmetric Tasmi' Dual-Screen state
  final ValueNotifier<int?> tasmiHintWordIndexNotifier =
      ValueNotifier<int?>(null);
  final ValueNotifier<int> tasmiRevealedCountNotifier = ValueNotifier<int>(0);
  final ValueNotifier<int> tasmiTotalWordsNotifier = ValueNotifier<int>(0);
  final ValueNotifier<int> tasmiAccuracyPctNotifier = ValueNotifier<int>(100);
  bool _tasmiForceHidden = false;
  Timer? _tasmiHintTimer;

  // Tarawih Auto-Khusyuk Dimming state
  final ValueNotifier<bool> autoDimEnabledNotifier = ValueNotifier<bool>(true);
  final ValueNotifier<int> autoDimSecondsNotifier = ValueNotifier<int>(12);
  final ValueNotifier<bool> isDimmedNotifier = ValueNotifier<bool>(false);
  Timer? _autoDimTimer;

  // Laser Spotlight Tajwid state
  final ValueNotifier<int?> spotlightWordIndexNotifier =
      ValueNotifier<int?>(null);

  bool get isConnected => isConnectedNotifier.value;
  String? get roomCode => roomCodeNotifier.value;
  TvCastDisplayMode get displayMode => displayModeNotifier.value;

  HighlightingController? _controller;
  bool _controllerListening = false;
  bool _auxListenersAttached = false;

  String? _privHex;
  String? _pubHex;
  String? _activeTag;
  int _seq = 0;

  final Map<String, WebSocketChannel> _sockets = {};
  final List<StreamSubscription<dynamic>> _subs = [];
  Timer? _throttleTimer;
  Timer? _tajwidThrottleTimer;
  int _lastSentSurah = -1;
  int _lastSentAyah = -1;
  int _lastSentPage = -1;
  String _lastSentMode = '';
  int _lastWordProgressHash = -1;
  String _lastAudioSyncSig = '';

  /// Returns the currently active ayah's Uthmani words for Spotlight word chips.
  List<String> get currentAyahWords {
    final c = _controller;
    final coord = c?.activeAyahCoordinate;
    final int surah = (coord?.$1 ?? AppState.instance.lastSurah).clamp(1, 114);
    final int ayah = (coord?.$2 ?? 1).clamp(1, 286);
    return c?.repository.getVerse(surah, ayah)?.uthmaniWords ?? const [];
  }

  /// Current active `(surah, ayah)` pair.
  (int, int) get currentCoordinate {
    final coord = _controller?.activeAyahCoordinate;
    final int surah = (coord?.$1 ?? AppState.instance.lastSurah).clamp(1, 114);
    final int ayah = (coord?.$2 ?? 1).clamp(1, 286);
    return (surah, ayah);
  }

  /// Loads saved favorite TV Kiosk codes from SharedPreferences.
  Future<void> ensureFavoritesLoaded() async {
    if (_favoritesLoaded) return;
    _favoritesLoaded = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_prefSavedTvsKey);
      if (raw == null || raw.isEmpty) return;
      final list = jsonDecode(raw) as List<dynamic>;
      final parsed = <SavedCastTv>[];
      for (final item in list) {
        if (item is Map<String, dynamic>) {
          final tv = SavedCastTv.fromJson(item);
          if (tv != null) parsed.add(tv);
        }
      }
      parsed.sort((a, b) => b.lastUsedMs.compareTo(a.lastUsedMs));
      savedTvsNotifier.value = parsed;
    } catch (_) {}
  }

  Future<void> saveFavoriteTv(String rawCode, String name) async {
    await ensureFavoritesLoaded();
    final code = parseCastCode(rawCode);
    if (code == null) return;
    final cleanName = name.trim().isEmpty ? 'TV $code' : name.trim();
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final next = List<SavedCastTv>.from(savedTvsNotifier.value)
      ..removeWhere((t) => t.code == code);
    next.insert(0, SavedCastTv(code: code, name: cleanName, lastUsedMs: nowMs));
    if (next.length > 10) next.removeRange(10, next.length);
    savedTvsNotifier.value = next;
    await _persistFavorites(next);
  }

  Future<void> removeFavoriteTv(String code) async {
    await ensureFavoritesLoaded();
    final next = List<SavedCastTv>.from(savedTvsNotifier.value)
      ..removeWhere((t) => t.code == code);
    savedTvsNotifier.value = next;
    await _persistFavorites(next);
  }

  bool isSavedFavorite(String? code) {
    if (code == null) return false;
    return savedTvsNotifier.value.any((t) => t.code == code);
  }

  String? savedNameFor(String? code) {
    if (code == null) return null;
    for (final t in savedTvsNotifier.value) {
      if (t.code == code) return t.name;
    }
    return null;
  }

  Future<void> _persistFavorites(List<SavedCastTv> list) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _prefSavedTvsKey,
        jsonEncode(list.map((e) => e.toJson()).toList()),
      );
    } catch (_) {}
  }

  /// Binds the app's primary [HighlightingController] so live recitation,
  /// audio playback, and verse taps mirror automatically to the connected TV.
  void attachController(HighlightingController controller) {
    if (identical(_controller, controller)) return;
    _detachControllerListeners();
    _controller = controller;
    if (isConnected) {
      _attachControllerListeners();
    }
  }

  void _attachControllerListeners() {
    final c = _controller;
    if (c != null && !_controllerListening) {
      _controllerListening = true;
      c.addListener(_onControllerUpdated);
      c.globalRevision.addListener(_onControllerUpdated);
      c.activeAyah.addListener(_onControllerUpdated);
    }
    if (!_auxListenersAttached) {
      _auxListenersAttached = true;
      AppState.instance.currentMushafPage.addListener(_onMushafPageChanged);
      final audio = QuranAudioService.instance;
      audio.isPlayingNotifier.addListener(_onAudioStateChanged);
      audio.audioEventRevisionNotifier.addListener(_onAudioStateChanged);
      audio.playbackSpeedNotifier.addListener(_onAudioStateChanged);
      audio.selectedQariNotifier.addListener(_onAudioStateChanged);
      audio.playbackModeNotifier.addListener(_onAudioStateChanged);
      audio.isPlayingTranslationSegmentNotifier.addListener(_onAudioStateChanged);
    }
  }

  void _detachControllerListeners() {
    final c = _controller;
    if (c != null && _controllerListening) {
      _controllerListening = false;
      c.removeListener(_onControllerUpdated);
      c.globalRevision.removeListener(_onControllerUpdated);
      c.activeAyah.removeListener(_onControllerUpdated);
    }
    if (_auxListenersAttached) {
      _auxListenersAttached = false;
      AppState.instance.currentMushafPage.removeListener(_onMushafPageChanged);
      final audio = QuranAudioService.instance;
      audio.isPlayingNotifier.removeListener(_onAudioStateChanged);
      audio.audioEventRevisionNotifier.removeListener(_onAudioStateChanged);
      audio.playbackSpeedNotifier.removeListener(_onAudioStateChanged);
      audio.selectedQariNotifier.removeListener(_onAudioStateChanged);
      audio.playbackModeNotifier.removeListener(_onAudioStateChanged);
      audio.isPlayingTranslationSegmentNotifier
          .removeListener(_onAudioStateChanged);
    }
  }

  void _onMushafPageChanged() {
    if (!isConnected) return;
    if (displayModeNotifier.value == TvCastDisplayMode.mushafPage) {
      final int page = AppState.instance.currentMushafPage.value;
      if (page != _lastSentPage) {
        unawaited(broadcastCurrentAyahNow());
      }
    }
  }

  void _onAudioStateChanged() {
    if (!isConnected) return;
    _applyPhoneMutePolicy();
    _broadcastAudioSyncNow();
  }

  void _applyPhoneMutePolicy() {
    final bool shouldMutePhone = isConnected &&
        tvAudioEnabledNotifier.value &&
        mutePhoneWhenTvAudioNotifier.value;
    unawaited(QuranAudioService.instance.setVolume(shouldMutePhone ? 0.0 : 1.0));
  }

  void _onControllerUpdated() {
    if (!isConnected) return;
    final c = _controller;
    final coord = c?.activeAyahCoordinate;
    final int curSurah = coord?.$1 ?? AppState.instance.lastSurah;
    final int curAyah = coord?.$2 ?? 1;
    final int curPage = AppState.instance.currentMushafPage.value;
    final String curMode = displayModeNotifier.value.wireName;

    final bool ayahChanged =
        curSurah != _lastSentSurah || curAyah != _lastSentAyah;
    final bool pageChanged =
        displayModeNotifier.value == TvCastDisplayMode.mushafPage &&
            curPage != _lastSentPage;
    final bool modeChanged = curMode != _lastSentMode;

    if (ayahChanged || pageChanged || modeChanged) {
      if (ayahChanged) {
        _tasmiForceHidden = false;
        _tasmiHintTimer?.cancel();
        tasmiHintWordIndexNotifier.value = null;
        spotlightWordIndexNotifier.value = null;
        if (displayModeNotifier.value == TvCastDisplayMode.spotlight) {
          displayModeNotifier.value = TvCastDisplayMode.mushaf;
        }
      }
      _wakeFromDimAndResetTimer();
      _throttleTimer?.cancel();
      unawaited(broadcastCurrentAyahNow());
      return;
    }

    // Check if word progress changed to wake Tarawih Auto-Dim & clear manual Tasmi' hide
    final int curHash = _computeWordProgressHash(curSurah, curAyah);
    if (curHash == _lastWordProgressHash) return;
    _lastWordProgressHash = curHash;
    if (_tasmiForceHidden) _tasmiForceHidden = false;
    _wakeFromDimAndResetTimer();

    // If teacher is holding a Laser Spotlight freeze, don't overwrite spotlight on minor ticks
    if (displayModeNotifier.value == TvCastDisplayMode.spotlight &&
        spotlightWordIndexNotifier.value != null) {
      return;
    }

    // If TV is playing Murottal audio locally with 0ms word-timing sync for this exact ayah,
    // skip redundant relay word ticks so delayed network packets never pull TV highlight backwards!
    final audio = QuranAudioService.instance;
    final bool tvDrivingAudioWordSync = tvAudioEnabledNotifier.value &&
        audio.isPlaying &&
        !audio.isSingleWordMode &&
        !audio.isPlayingTranslationSegment &&
        audio.activeSurah == curSurah &&
        audio.activeAyah == curAyah &&
        displayModeNotifier.value != TvCastDisplayMode.tasmi;
    if (tvDrivingAudioWordSync) return;

    // Ultra-fast 12ms coalesced delta word tick (~85 bytes) instead of full 3KB payload!
    if (_throttleTimer?.isActive ?? false) return;
    _throttleTimer = Timer(const Duration(milliseconds: 12), () {
      if (isConnected) {
        _broadcastWordTickNow();
      }
    });
  }

  int _computeWordProgressHash(int surah, int ayah) {
    final c = _controller;
    if (c == null) return 0;
    final words = c.repository.getVerse(surah, ayah)?.uthmaniWords ?? const [];
    int h = (c.activeWordIndex ?? -1) * 31;
    for (int i = 0; i < words.length; i++) {
      final st = c.getWordStatus(ayah, i, surah: surah);
      if (st != null) h = (h * 17 + i * 7 + st) & 0x7FFFFFFF;
    }
    return h;
  }

  /// Extracts a valid 6-digit Cast code from raw input, QR text (`miqro-cast:482915`),
  /// or URL (`https://mi-qro.vercel.app/cast?c=482915`).
  static String? parseCastCode(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    final direct = trimmed.replaceAll(RegExp(r'\s+'), '');
    if (RegExp(r'^\d{6}$').hasMatch(direct)) return direct;
    final m = RegExp(r'\b(\d{6})\b').firstMatch(trimmed);
    return m?.group(1);
  }

  /// Connects to the TV Receiver displaying [rawCode] over the multi-relay fleet.
  Future<bool> connect(String rawCode) async {
    final code = parseCastCode(rawCode);
    if (code == null) return false;

    await ensureFavoritesLoaded();
    unawaited(PrayerScheduleService.instance.ensureLoaded());

    if (isConnected && roomCode == code) {
      await broadcastCurrentAyahNow();
      return true;
    }

    await disconnect(sendGoodbye: false);

    isConnectingNotifier.value = true;
    _privHex = MaglisCrypto.randomHex32();
    _pubHex = MaglisCrypto.getPublicKey(_privHex!);
    _activeTag = sha256.convert(utf8.encode('miqro-cast:$code')).toString();
    _seq = 0;

    final completer = Completer<bool>();
    int failed = 0;
    final relays = MaglisConfigManager.defaultRelays;

    for (final url in relays) {
      try {
        final channel = WebSocketChannel.connect(Uri.parse(url));
        unawaited(channel.ready.then((_) {
          if (_activeTag == null) {
            try {
              channel.sink.close();
            } catch (_) {}
            return;
          }
          _sockets[url] = channel;
          activeRelayCountNotifier.value = _sockets.length;
          if (!completer.isCompleted) completer.complete(true);

          final sub = channel.stream.listen(
            (_) {},
            onError: (_) => _dropSocket(url),
            onDone: () => _dropSocket(url),
          );
          _subs.add(sub);
        }).catchError((_) {
          failed++;
          if (failed >= relays.length && !completer.isCompleted) {
            completer.complete(false);
          }
        }));
      } catch (_) {
        failed++;
        if (failed >= relays.length && !completer.isCompleted) {
          completer.complete(false);
        }
      }
    }

    final bool ok = await completer.future.timeout(
      const Duration(seconds: 6),
      onTimeout: () => _sockets.isNotEmpty,
    );

    isConnectingNotifier.value = false;
    if (!ok || _sockets.isEmpty) {
      await disconnect(sendGoodbye: false);
      return false;
    }

    roomCodeNotifier.value = code;
    isConnectedNotifier.value = true;
    isDimmedNotifier.value = false;
    _lastSentSurah = -1;
    _lastSentAyah = -1;
    _lastSentPage = -1;
    _lastSentMode = '';
    _lastAudioSyncSig = '';
    _attachControllerListeners();
    _applyPhoneMutePolicy();

    // Update lastUsedMs if this TV is already in favorites
    final existingName = savedNameFor(code);
    if (existingName != null) {
      unawaited(saveFavoriteTv(code, existingName));
    }

    // Immediately push current Mushaf verse + audio + settings + prayer schedule!
    await broadcastCurrentAyahNow();
    _scheduleAutoDimIfNeeded();
    return true;
  }

  void _dropSocket(String url) {
    final ch = _sockets.remove(url);
    if (ch != null) {
      try {
        ch.sink.close();
      } catch (_) {}
      activeRelayCountNotifier.value = _sockets.length;
    }
  }

  Future<void> disconnect({bool sendGoodbye = true}) async {
    _throttleTimer?.cancel();
    _throttleTimer = null;
    _tajwidThrottleTimer?.cancel();
    _tajwidThrottleTimer = null;
    _tasmiHintTimer?.cancel();
    _tasmiHintTimer = null;
    _autoDimTimer?.cancel();
    _autoDimTimer = null;
    _detachControllerListeners();

    if (sendGoodbye && isConnected) {
      _publishPayload({
        'type': 'disconnect',
        'prayer': _buildPrayerPayload(),
      });
      await Future<void>.delayed(const Duration(milliseconds: 120));
    }

    for (final s in _subs) {
      unawaited(s.cancel());
    }
    _subs.clear();

    for (final ch in _sockets.values) {
      try {
        ch.sink.close();
      } catch (_) {}
    }
    _sockets.clear();

    _activeTag = null;
    _privHex = null;
    _pubHex = null;
    _lastSentSurah = -1;
    _lastSentAyah = -1;
    _lastSentPage = -1;
    _lastSentMode = '';
    _lastAudioSyncSig = '';
    tasmiHintWordIndexNotifier.value = null;
    spotlightWordIndexNotifier.value = null;
    isDimmedNotifier.value = false;
    activeRelayCountNotifier.value = 0;
    isConnectingNotifier.value = false;
    isConnectedNotifier.value = false;
    roomCodeNotifier.value = null;
    // Always restore phone speaker volume when TV Cast disconnects!
    unawaited(QuranAudioService.instance.setVolume(1.0));
  }

  // --- Display Mode, Theme & Remote Controls ---

  void setDisplayMode(TvCastDisplayMode mode) {
    if (displayModeNotifier.value == mode) return;
    displayModeNotifier.value = mode;
    _tasmiForceHidden = false;
    _tasmiHintTimer?.cancel();
    tasmiHintWordIndexNotifier.value = null;

    if (mode != TvCastDisplayMode.tarawih) {
      _autoDimTimer?.cancel();
      if (isDimmedNotifier.value) {
        isDimmedNotifier.value = false;
      }
    } else {
      _scheduleAutoDimIfNeeded();
    }

    if (mode == TvCastDisplayMode.spotlight) {
      final words = currentAyahWords;
      if (words.isNotEmpty) {
        final int idx = (_controller?.activeWordIndex ?? 0)
            .clamp(0, words.length - 1);
        spotlightWord(idx);
        return;
      }
    } else {
      spotlightWordIndexNotifier.value = null;
    }

    if (isConnected) {
      unawaited(broadcastCurrentAyahNow());
    }
  }

  void setTheme(TvCastTheme theme) {
    themeNotifier.value = theme;
    if (isConnected) {
      _publishSettings();
    }
  }

  void setFontScale(double scale) {
    fontScaleNotifier.value = scale.clamp(0.8, 1.5);
    if (isConnected) {
      _publishSettings();
    }
  }

  void setShowTranslation(bool show) {
    showTranslationNotifier.value = show;
    if (isConnected) {
      unawaited(broadcastCurrentAyahNow());
    }
  }

  void setShowWordHighlight(bool show) {
    showWordHighlightNotifier.value = show;
    if (isConnected) {
      unawaited(broadcastCurrentAyahNow());
    }
  }

  /// Enables or disables Murottal audio playback on the TV speaker (with 0ms local word sync).
  void setTvAudioEnabled(bool enabled) {
    if (tvAudioEnabledNotifier.value == enabled) return;
    tvAudioEnabledNotifier.value = enabled;
    _applyPhoneMutePolicy();
    if (isConnected) {
      _lastAudioSyncSig = '';
      _broadcastAudioSyncNow(force: true);
    }
  }

  /// Controls whether the phone speaker is auto-muted while TV plays audio (avoids echo).
  void setMutePhoneWhenTvAudio(bool mute) {
    if (mutePhoneWhenTvAudioNotifier.value == mute) return;
    mutePhoneWhenTvAudioNotifier.value = mute;
    _applyPhoneMutePolicy();
  }

  // --- Asymmetric Dual-Screen Tasmi' Controls ---

  /// Reveals the next hidden word on the TV in golden hint glow for 4 seconds
  /// ("Bantu 1 Kata / Fath") while the Ustadz's phone stays fully visible.
  String? triggerTasmiFathHint() {
    if (!isConnected) return null;
    if (displayModeNotifier.value != TvCastDisplayMode.tasmi) {
      displayModeNotifier.value = TvCastDisplayMode.tasmi;
    }
    final (surah, ayah) = currentCoordinate;
    final words = currentAyahWords;
    if (words.isEmpty) return null;

    final c = _controller;
    int nextHidden = 0;
    if (!_tasmiForceHidden && c != null) {
      for (int i = 0; i < words.length; i++) {
        final st = c.getWordStatus(ayah, i, surah: surah);
        if (st == 1) {
          nextHidden = i + 1;
        }
      }
    }
    if (nextHidden >= words.length) {
      nextHidden = words.length - 1;
    }

    tasmiHintWordIndexNotifier.value = nextHidden;
    _tasmiHintTimer?.cancel();
    _tasmiHintTimer = Timer(const Duration(seconds: 4), () {
      tasmiHintWordIndexNotifier.value = null;
      if (isConnected && displayModeNotifier.value == TvCastDisplayMode.tasmi) {
        unawaited(broadcastCurrentAyahNow());
      }
    });

    unawaited(broadcastCurrentAyahNow());
    return words[nextHidden];
  }

  /// Re-hides all words of the current ayah on the TV for a fresh Tasmi' attempt.
  void resetTasmiVerse() {
    _tasmiForceHidden = true;
    _tasmiHintTimer?.cancel();
    tasmiHintWordIndexNotifier.value = null;
    if (isConnected) {
      unawaited(broadcastCurrentAyahNow());
    }
  }

  // --- Tarawih / Masjid Auto-Khusyuk Dimming Controls ---

  void setAutoDimEnabled(bool enabled) {
    autoDimEnabledNotifier.value = enabled;
    if (!enabled) {
      _autoDimTimer?.cancel();
      if (isDimmedNotifier.value) setDimmed(false);
    } else {
      _scheduleAutoDimIfNeeded();
    }
  }

  void setAutoDimSeconds(int seconds) {
    autoDimSecondsNotifier.value = seconds.clamp(5, 60);
    _scheduleAutoDimIfNeeded();
  }

  void setDimmed(bool dimmed) {
    if (isDimmedNotifier.value == dimmed) return;
    isDimmedNotifier.value = dimmed;
    if (!dimmed) {
      _scheduleAutoDimIfNeeded();
    } else {
      _autoDimTimer?.cancel();
    }
    if (isConnected) {
      _publishPayload({
        'type': 'dim',
        'dimmed': dimmed,
        'prayer': _buildPrayerPayload(),
        'theme': themeNotifier.value.wireName,
      });
    }
  }

  void _wakeFromDimAndResetTimer() {
    if (isDimmedNotifier.value) {
      isDimmedNotifier.value = false;
    }
    _scheduleAutoDimIfNeeded();
  }

  void _scheduleAutoDimIfNeeded() {
    _autoDimTimer?.cancel();
    if (!isConnected) return;
    if (displayModeNotifier.value != TvCastDisplayMode.tarawih) return;
    if (!autoDimEnabledNotifier.value) return;
    if (isDimmedNotifier.value) return;

    _autoDimTimer = Timer(
      Duration(seconds: autoDimSecondsNotifier.value),
      () {
        if (isConnected &&
            displayModeNotifier.value == TvCastDisplayMode.tarawih &&
            autoDimEnabledNotifier.value) {
          setDimmed(true);
        }
      },
    );
  }

  // --- Laser Spotlight Tajwid Controls ---

  /// Zooms a specific word of the active ayah giant center-screen on the TV
  /// with automatic Tajweed rule detection and optional Qori audio playback.
  void spotlightWord(int wordIndex, {bool playQori = false}) {
    if (!isConnected) return;
    final (surah, ayah) = currentCoordinate;
    final words = currentAyahWords;
    if (words.isEmpty) return;
    final int idx = wordIndex.clamp(0, words.length - 1);
    final String word = words[idx];
    final String prevWord = idx > 0 ? words[idx - 1] : '';
    final String nextWord = idx + 1 < words.length ? words[idx + 1] : '';

    // Detect Tajweed rule on the word itself or with its following word (for Ikhfa/Idgham)
    final rule = IqroTajweedService.instance.detectRule(word) ??
        (nextWord.isNotEmpty
            ? IqroTajweedService.instance.detectRule('$word $nextWord')
            : null);

    final bool isId = AppState.instance.isIndonesian;
    spotlightWordIndexNotifier.value = idx;
    if (displayModeNotifier.value != TvCastDisplayMode.spotlight) {
      displayModeNotifier.value = TvCastDisplayMode.spotlight;
    }
    if (isDimmedNotifier.value) {
      isDimmedNotifier.value = false;
    }

    Map<String, dynamic>? wordAudioPayload;
    if (playQori && tvAudioEnabledNotifier.value) {
      final ayahTiming =
          QuranTimingService.instance.getCachedAyahTiming(surah, ayah);
      if (ayahTiming != null && ayahTiming.words.isNotEmpty) {
        final wt = ayahTiming.words.firstWhere(
          (w) => w.wordIndex == idx,
          orElse: () => ayahTiming.words[idx.clamp(0, ayahTiming.words.length - 1)],
        );
        wordAudioPayload = {
          'url': VerseAudioPlayer.getAyahAudioUrl(
            surah,
            ayah,
            qari: QariCatalog.husary,
          ),
          'startMs': wt.startMs,
          'endMs': wt.endMs,
        };
      }
    }

    _publishPayload({
      'type': 'spotlight',
      'surah': surah,
      'ayah': ayah,
      'surahAr': 'سُورَةُ ${QuranMetadata.getSurahNameArabic(surah)}',
      'surahEn': QuranMetadata.getSurahNameEnglish(surah),
      'wordIndex': idx,
      'totalWords': words.length,
      'word': word,
      'prevWord': prevWord,
      'nextWord': nextWord,
      if (rule != null) ...{
        'ruleName': isId ? rule.nameId : rule.nameEn,
        'ruleAr': rule.nameAr,
        'ruleDesc': isId ? rule.descriptionId : rule.descriptionEn,
        'ruleColor':
            '#${(rule.badgeColorValue & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}',
      },
      if (wordAudioPayload != null) 'wordAudio': wordAudioPayload,
      'theme': themeNotifier.value.wireName,
      'dimmed': false,
    });

    if (playQori) {
      _applyPhoneMutePolicy();
      unawaited(QuranAudioService.instance.playWord(
        surah: surah,
        ayah: ayah,
        wordIndex: idx,
      ));
    }
  }

  /// Exits Laser Spotlight and returns the TV to live Mushaf view.
  void clearSpotlight() {
    spotlightWordIndexNotifier.value = null;
    if (displayModeNotifier.value == TvCastDisplayMode.spotlight) {
      displayModeNotifier.value = TvCastDisplayMode.mushaf;
    }
    if (isConnected) {
      unawaited(broadcastCurrentAyahNow());
    }
  }

  void _publishSettings() {
    _publishPayload({
      'type': 'settings',
      'mode': displayModeNotifier.value.wireName,
      'theme': themeNotifier.value.wireName,
      'fontScale': fontScaleNotifier.value,
      'showTranslation': showTranslationNotifier.value,
      'showWordHighlight': showWordHighlightNotifier.value,
      'dimmed': isDimmedNotifier.value,
      'prayer': _buildPrayerPayload(),
    });
  }

  Map<String, dynamic> _buildPrayerPayload() {
    try {
      final snap = PrayerScheduleService.instance.computeSchedule();
      final bool isId = AppState.instance.isIndonesian;
      String fmt(DateTime dt) =>
          '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
      return {
        'city': snap.city.name,
        'nextName': snap.nextSlot.label(isId: isId),
        'nextTime': fmt(snap.nextSlotTime),
        'nextEpochMs': snap.nextSlotTime.millisecondsSinceEpoch,
        'schedule': [
          {'name': isId ? 'Subuh' : 'Fajr', 'time': fmt(snap.fajr)},
          {'name': isId ? 'Dzuhur' : 'Dhuhr', 'time': fmt(snap.dhuhr)},
          {'name': isId ? 'Ashar' : 'Asr', 'time': fmt(snap.asr)},
          {'name': 'Maghrib', 'time': fmt(snap.maghrib)},
          {'name': isId ? 'Isya' : 'Isha', 'time': fmt(snap.isha)},
        ],
      };
    } catch (_) {
      return const {};
    }
  }

  /// Builds the live TV audio playback & 0ms word-timing sync payload.
  Map<String, dynamic> _buildAudioPayload({int? fallbackSurah, int? fallbackAyah}) {
    final audio = QuranAudioService.instance;
    if (!tvAudioEnabledNotifier.value) {
      return const {'enabled': false, 'playing': false, 'stop': true};
    }
    if (audio.isSingleWordMode) {
      return const {'enabled': true, 'playing': false};
    }
    final int? s = audio.activeSurah ?? fallbackSurah;
    final int? a = audio.activeAyah ?? fallbackAyah;
    final String? url = audio.currentAudioUrl;
    if (s == null || a == null || url == null || (!audio.isPlaying && !audio.isPaused)) {
      return const {'enabled': true, 'playing': false, 'stop': true};
    }

    // Build compact [[wordIndex, startMs, endMs], ...] array for 0ms local TV word sync
    List<List<int>>? wordTimings;
    if (!audio.isPlayingTranslationSegment &&
        audio.selectedQari.supportsWordTiming) {
      final ayahTiming = QuranTimingService.instance.getCachedAyahTiming(s, a);
      if (ayahTiming != null && ayahTiming.words.isNotEmpty) {
        wordTimings = ayahTiming.words
            .map((w) => [w.wordIndex, w.startMs, w.endMs])
            .toList(growable: false);
      } else {
        unawaited(QuranTimingService.instance.ensureSurahLoaded(s));
      }
    }

    String? nextUrl;
    final nextCoord = QuranMetadata.getNextAyah(s, a);
    if (nextCoord != null) {
      nextUrl = audio.isPlayingTranslationSegment
          ? VerseAudioPlayer.getTranslationAudioUrl(nextCoord.$1, nextCoord.$2)
          : VerseAudioPlayer.getAyahAudioUrl(nextCoord.$1, nextCoord.$2);
    }

    return {
      'enabled': true,
      'playing': audio.isPlaying,
      'paused': audio.isPaused,
      'surah': s,
      'ayah': a,
      'url': url,
      if (nextUrl != null) 'nextUrl': nextUrl,
      'isTranslation': audio.isPlayingTranslationSegment,
      'positionMs': audio.currentPositionMs,
      'speed': audio.playbackSpeed,
      'sentAtMs': DateTime.now().millisecondsSinceEpoch,
      if (wordTimings != null) 'wordTimings': wordTimings,
    };
  }

  void _broadcastAudioSyncNow({bool force = false}) {
    if (!isConnected) return;
    final payload = _buildAudioPayload();
    final sig =
        '${payload['enabled']}|${payload['playing']}|${payload['paused']}|${payload['url']}|${payload['speed']}|${(payload['wordTimings'] as List?)?.length ?? 0}';
    if (!force && sig == _lastAudioSyncSig) return;
    _lastAudioSyncSig = sig;
    _publishPayload({
      'type': 'audio',
      'audio': payload,
    });
  }

  /// Sends an ultra-lightweight (~85 byte) delta word highlight tick to the TV
  /// so live mic ASR updates arrive with minimal latency and zero DOM rebuild.
  void _broadcastWordTickNow() {
    if (!isConnected) return;
    final c = _controller;
    final (surah, ayah) = currentCoordinate;
    final verse = c?.repository.getVerse(surah, ayah);
    final List<String> words = verse?.uthmaniWords ?? const [];

    final List<int> green = [];
    final List<int> yellow = [];
    final List<int> red = [];
    int? activeWord = c?.activeWordIndex;

    if (c != null && words.isNotEmpty && !_tasmiForceHidden) {
      for (int i = 0; i < words.length; i++) {
        final int? st = c.getWordStatus(ayah, i, surah: surah);
        if (st == 1) {
          green.add(i);
        } else if (st == 3 || st == 4) {
          yellow.add(i);
        } else if (st == 2) {
          red.add(i);
        }
      }
      if (activeWord == null &&
          green.isNotEmpty &&
          green.length < words.length) {
        activeWord = green.last;
      }
    }

    final int revealedCount = green.length;
    final int errorCount = red.length + yellow.length;
    final int attempted = revealedCount + errorCount;
    final int accuracyPct = attempted > 0
        ? ((revealedCount * 100) / attempted).round().clamp(0, 100)
        : 100;
    tasmiRevealedCountNotifier.value = revealedCount;
    tasmiTotalWordsNotifier.value = words.length;
    tasmiAccuracyPctNotifier.value = accuracyPct;

    _publishPayload({
      'type': 'tick',
      'surah': surah,
      'ayah': ayah,
      'green': green,
      'yellow': yellow,
      'red': red,
      if (activeWord != null) 'activeWord': activeWord,
      if (displayModeNotifier.value == TvCastDisplayMode.tasmi)
        'tasmi': {
          'revealedCount': revealedCount,
          'totalWords': words.length,
          'accuracyPct': accuracyPct,
          'errorCount': errorCount,
          if (tasmiHintWordIndexNotifier.value != null)
            'hintWord': tasmiHintWordIndexNotifier.value,
        },
    });
  }

  /// Broadcasts the currently active Mushaf / Full Page / Tasmi' / Tarawih ayah,
  /// word highlight states, audio sync, prayer schedule, and translation to the TV.
  Future<void> broadcastCurrentAyahNow() async {
    if (!isConnected) return;
    final c = _controller;
    final (surah, ayah) = currentCoordinate;
    final int page = AppState.instance.currentMushafPage.value;

    final verse = c?.repository.getVerse(surah, ayah);
    final List<String> words = verse?.uthmaniWords ?? const [];

    final List<int> green = [];
    final List<int> yellow = [];
    final List<int> red = [];
    int? activeWord = c?.activeWordIndex;

    if (c != null && words.isNotEmpty && !_tasmiForceHidden) {
      for (int i = 0; i < words.length; i++) {
        final int? st = c.getWordStatus(ayah, i, surah: surah);
        if (st == 1) {
          green.add(i);
        } else if (st == 3 || st == 4) {
          yellow.add(i);
        } else if (st == 2) {
          red.add(i);
        }
      }
      if (activeWord == null &&
          green.isNotEmpty &&
          green.length < words.length) {
        activeWord = green.last;
      }
    }

    // Compute live Tasmi' dual-screen metrics
    final int revealedCount = green.length;
    final int errorCount = red.length + yellow.length;
    final int attempted = revealedCount + errorCount;
    final int accuracyPct = attempted > 0
        ? ((revealedCount * 100) / attempted).round().clamp(0, 100)
        : 100;
    tasmiRevealedCountNotifier.value = revealedCount;
    tasmiTotalWordsNotifier.value = words.length;
    tasmiAccuracyPctNotifier.value = accuracyPct;

    String? translation = QuranTranslationService.instance
        .getCachedTranslation(surah, ayah);

    _lastSentSurah = surah;
    _lastSentAyah = ayah;
    _lastSentPage = page;
    _lastSentMode = displayModeNotifier.value.wireName;

    final modeWire = displayModeNotifier.value == TvCastDisplayMode.spotlight
        ? TvCastDisplayMode.mushaf.wireName
        : displayModeNotifier.value.wireName;

    final audioPayload = _buildAudioPayload(
      fallbackSurah: surah,
      fallbackAyah: ayah,
    );

    // Full Mushaf Page Mode: gather all ayahs on the current Madani Mushaf page
    if (modeWire == TvCastDisplayMode.mushafPage.wireName) {
      final List<Map<String, dynamic>> pageAyahs = [];
      final range = MushafProvider.instance.getPageRange(page);
      if (range != null && c != null) {
        final (firstS, firstA) = range.first;
        final (lastS, lastA) = range.last;
        int count = 0;
        for (int s = firstS; s <= lastS && count < 60; s++) {
          final int startA = (s == firstS) ? firstA : 1;
          final int endA = (s == lastS)
              ? lastA
              : QuranMetadata.getAyahCount(s).clamp(1, 286);
          for (int a = startA; a <= endA && count < 60; a++) {
            final v = c.repository.getVerse(s, a);
            if (v == null || v.uthmaniWords.isEmpty) continue;
            final List<int> g = [];
            final List<int> y = [];
            final List<int> r = [];
            for (int i = 0; i < v.uthmaniWords.length; i++) {
              final int? st = c.getWordStatus(a, i, surah: s);
              if (st == 1) {
                g.add(i);
              } else if (st == 3 || st == 4) {
                y.add(i);
              } else if (st == 2) {
                r.add(i);
              }
            }
            pageAyahs.add({
              'surah': s,
              'ayah': a,
              if (a == 1) 'surahAr': 'سُورَةُ ${QuranMetadata.getSurahNameArabic(s)}',
              if (a == 1) 'surahEn': QuranMetadata.getSurahNameEnglish(s),
              'words': v.uthmaniWords,
              if (g.isNotEmpty) 'green': g,
              if (y.isNotEmpty) 'yellow': y,
              if (r.isNotEmpty) 'red': r,
            });
            count++;
          }
        }
      }

      if (pageAyahs.isNotEmpty) {
        Map<String, dynamic> buildPageMsg(String? tr) => {
              'type': 'mushaf_page',
              'mode': modeWire,
              'page': page,
              'surah': surah,
              'ayah': ayah,
              'surahAr': 'سُورَةُ ${QuranMetadata.getSurahNameArabic(surah)}',
              'surahEn': QuranMetadata.getSurahNameEnglish(surah),
              if (activeWord != null) 'activeWord': activeWord,
              'ayahs': pageAyahs,
              if (tr != null && tr.isNotEmpty) 'translation': tr,
              'audio': audioPayload,
              'dimmed': isDimmedNotifier.value,
              'prayer': _buildPrayerPayload(),
              'theme': themeNotifier.value.wireName,
              'fontScale': fontScaleNotifier.value,
              'showTranslation': showTranslationNotifier.value,
              'showWordHighlight': showWordHighlightNotifier.value,
            };

        _publishPayload(buildPageMsg(translation));
        if (translation == null && showTranslationNotifier.value) {
          final fetched =
              await QuranTranslationService.instance.getTranslation(surah, ayah);
          if (fetched != null &&
              fetched.isNotEmpty &&
              isConnected &&
              _lastSentSurah == surah &&
              _lastSentAyah == ayah &&
              displayModeNotifier.value == TvCastDisplayMode.mushafPage) {
            _publishPayload(buildPageMsg(fetched));
          }
        }
        return;
      }
    }

    final nextVerse = modeWire != 'tasmi'
        ? c?.repository.getVerse(surah, ayah + 1)
        : null;

    Map<String, dynamic> buildMsg(String? tr) => {
          'type': 'mushaf',
          'mode': modeWire,
          'surah': surah,
          'ayah': ayah,
          'page': page,
          'surahAr': 'سُورَةُ ${QuranMetadata.getSurahNameArabic(surah)}',
          'surahEn': QuranMetadata.getSurahNameEnglish(surah),
          'words': words,
          'green': green,
          'yellow': yellow,
          'red': red,
          if (activeWord != null) 'activeWord': activeWord,
          if (nextVerse != null && nextVerse.uthmaniWords.isNotEmpty)
            'nextAyah': {
              'ayah': nextVerse.ayah,
              'text': nextVerse.uthmaniWords.join(' '),
            },
          if (tr != null && tr.isNotEmpty) 'translation': tr,
          if (modeWire == 'tasmi')
            'tasmi': {
              'revealedCount': revealedCount,
              'totalWords': words.length,
              'accuracyPct': accuracyPct,
              'errorCount': errorCount,
              if (tasmiHintWordIndexNotifier.value != null)
                'hintWord': tasmiHintWordIndexNotifier.value,
            },
          'audio': audioPayload,
          'dimmed': isDimmedNotifier.value,
          'prayer': _buildPrayerPayload(),
          'theme': themeNotifier.value.wireName,
          'fontScale': fontScaleNotifier.value,
          'showTranslation': showTranslationNotifier.value,
          'showWordHighlight': showWordHighlightNotifier.value,
        };

    _publishPayload(buildMsg(translation));

    // If translation wasn't cached yet, fetch asynchronously and push once ready
    if (translation == null && showTranslationNotifier.value) {
      final fetched =
          await QuranTranslationService.instance.getTranslation(surah, ayah);
      if (fetched != null &&
          fetched.isNotEmpty &&
          isConnected &&
          _lastSentSurah == surah &&
          _lastSentAyah == ayah) {
        _publishPayload(buildMsg(fetched));
      }
    }
  }

  /// Mirrors an AI Tafsir & Related Shahih Hadith answer onto the connected TV screen.
  void broadcastTafsirChat({
    required String question,
    required TafsirChatMessage reply,
  }) {
    if (!isConnected) return;
    if (isDimmedNotifier.value) {
      isDimmedNotifier.value = false;
    }
    _publishPayload({
      'type': 'tafsir',
      'question': question,
      'answer': reply.text,
      'verses': reply.verses
          .take(2)
          .map((v) => {
                'ref': v.displayRef,
                'surahAr': v.surahNameAr,
                'arabic': v.arabicText,
                'translation': v.translation,
              })
          .toList(),
      'hadiths': reply.hadiths
          .take(2)
          .map((h) => {
                'ref': h.displayRef,
                'grade': h.grade,
                'isSahihain': h.isSahihain,
                'arab': h.arab,
                'translation': h.translationId,
              })
          .toList(),
      'sources': reply.sources,
      'theme': themeNotifier.value.wireName,
      'dimmed': false,
    });
  }

  /// Broadcasts live Tajweed / Meter Harakat classroom state — including
  /// real-time user voice envelope & Qori Ghost Curve points — to the TV Receiver.
  void broadcastTajweedDrill({
    required String title,
    required String arabic,
    required String ref,
    required double targetMin,
    required double targetMax,
    required double harakat,
    required String status,
    List<List<double>>? userPoints,
    List<List<double>>? ghostPoints,
    int? precisionScore,
    int? stabilityPct,
    String? tempoLabel,
    bool immediate = false,
  }) {
    if (!isConnected) return;
    if (isDimmedNotifier.value) {
      isDimmedNotifier.value = false;
    }

    void send() {
      _publishPayload({
        'type': 'tajwid',
        'title': title,
        'arabic': arabic,
        'ref': ref,
        'targetMin': targetMin,
        'targetMax': targetMax,
        'harakat': double.parse(harakat.toStringAsFixed(2)),
        'status': status,
        if (userPoints != null) 'userPoints': userPoints,
        if (ghostPoints != null) 'ghostPoints': ghostPoints,
        if (precisionScore != null) 'precisionScore': precisionScore,
        if (stabilityPct != null) 'stabilityPct': stabilityPct,
        if (tempoLabel != null) 'tempoLabel': tempoLabel,
        'theme': themeNotifier.value.wireName,
        'dimmed': false,
      });
    }

    if (immediate) {
      _tajwidThrottleTimer?.cancel();
      send();
      return;
    }

    if (_tajwidThrottleTimer?.isActive ?? false) return;
    _tajwidThrottleTimer = Timer(const Duration(milliseconds: 90), send);
  }

  void _publishPayload(Map<String, dynamic> payload) {
    final tag = _activeTag;
    final priv = _privHex;
    final pub = _pubHex;
    if (tag == null || priv == null || pub == null || _sockets.isEmpty) return;

    payload['seq'] = ++_seq;
    final String content = jsonEncode(payload);
    final String signedEvent = MaglisCrypto.signNostrEvent(
      privHex: priv,
      pubHex: pub,
      tag: tag,
      content: content,
    );

    for (final entry in _sockets.entries.toList()) {
      try {
        entry.value.sink.add(signedEvent);
      } catch (_) {
        _dropSocket(entry.key);
      }
    }
  }
}
