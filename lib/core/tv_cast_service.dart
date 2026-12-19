import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import '../maglis/maglis_core.dart';
import '../maglis/network/maglis_config_manager.dart';
import 'app_state.dart';
import 'highlighting_controller.dart';
import 'maglis_link_service.dart';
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

/// Serverless Smart TV & Projector Screen Cast sender (`Mi-Qro TV Cast`).
///
/// Streams live Mushaf verses, AI word-by-word highlighting, translations,
/// and Tajweed Meter Harakat drills to any TV/projector browser running
/// `/cast` (`web/cast.html`) over the existing multi-relay Nostr WebSocket fleet.
class TvCastService {
  TvCastService._();
  static final TvCastService instance = TvCastService._();

  static String get receiverUrl => '${MaglisLinkService.baseUrl}/cast';

  final ValueNotifier<bool> isConnectedNotifier = ValueNotifier<bool>(false);
  final ValueNotifier<bool> isConnectingNotifier = ValueNotifier<bool>(false);
  final ValueNotifier<String?> roomCodeNotifier = ValueNotifier<String?>(null);
  final ValueNotifier<int> activeRelayCountNotifier = ValueNotifier<int>(0);
  final ValueNotifier<TvCastTheme> themeNotifier =
      ValueNotifier<TvCastTheme>(TvCastTheme.emeraldNight);
  final ValueNotifier<double> fontScaleNotifier = ValueNotifier<double>(1.0);
  final ValueNotifier<bool> showTranslationNotifier = ValueNotifier<bool>(true);
  final ValueNotifier<bool> showWordHighlightNotifier =
      ValueNotifier<bool>(true);

  bool get isConnected => isConnectedNotifier.value;
  String? get roomCode => roomCodeNotifier.value;

  HighlightingController? _controller;
  bool _controllerListening = false;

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
    if (c == null || _controllerListening) return;
    _controllerListening = true;
    c.addListener(_onControllerUpdated);
    c.globalRevision.addListener(_onControllerUpdated);
    c.activeAyah.addListener(_onControllerUpdated);
  }

  void _detachControllerListeners() {
    final c = _controller;
    if (c == null || !_controllerListening) return;
    _controllerListening = false;
    c.removeListener(_onControllerUpdated);
    c.globalRevision.removeListener(_onControllerUpdated);
    c.activeAyah.removeListener(_onControllerUpdated);
  }

  void _onControllerUpdated() {
    if (!isConnected) return;
    final c = _controller;
    if (c == null) return;
    final coord = c.activeAyahCoordinate;
    final int s = coord?.$1 ?? AppState.instance.lastSurah;
    final int a = coord?.$2 ?? 1;

    // Flush immediately when ayah changes; throttle rapid word updates to 45ms.
    if (s != _lastSentSurah || a != _lastSentAyah) {
      _throttleTimer?.cancel();
      unawaited(broadcastCurrentAyahNow());
      return;
    }

    if (_throttleTimer?.isActive ?? false) return;
    _throttleTimer = Timer(const Duration(milliseconds: 45), () {
      unawaited(broadcastCurrentAyahNow());
    });
  }

  /// Extracts a clean 6-digit TV Cast code from raw input or scanned QR URL.
  static String? parseCastCode(String raw) {
    final match = RegExp(r'\b(\d{6})\b').firstMatch(raw.trim());
    return match?.group(1);
  }

  /// Connects to the TV Receiver displaying [rawCode] (6 digits).
  Future<bool> connect(String rawCode) async {
    final code = parseCastCode(rawCode);
    if (code == null) return false;

    await disconnect(sendGoodbye: false);
    isConnectingNotifier.value = true;

    _privHex = MaglisCrypto.randomHex32();
    _pubHex = MaglisCrypto.getPublicKey(_privHex!);
    _activeTag = sha256.convert(utf8.encode('miqro-cast:$code')).toString();
    _seq = 0;
    _lastSentSurah = -1;
    _lastSentAyah = -1;

    final relays = MaglisConfigManager.defaultRelays;
    final completer = Completer<bool>();
    int failed = 0;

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
          if (!completer.isCompleted) {
            completer.complete(true);
          }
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
    _attachControllerListeners();

    // Immediately push current Mushaf verse + settings so the TV transitions live!
    await broadcastCurrentAyahNow();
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
    _detachControllerListeners();

    if (sendGoodbye && isConnected) {
      _publishPayload({'type': 'disconnect'});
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
    activeRelayCountNotifier.value = 0;
    isConnectingNotifier.value = false;
    isConnectedNotifier.value = false;
    roomCodeNotifier.value = null;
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

  void _publishSettings() {
    _publishPayload({
      'type': 'settings',
      'theme': themeNotifier.value.wireName,
      'fontScale': fontScaleNotifier.value,
      'showTranslation': showTranslationNotifier.value,
      'showWordHighlight': showWordHighlightNotifier.value,
    });
  }

  /// Broadcasts the currently active Mushaf ayah, word highlight states, and
  /// translation to the connected TV Receiver.
  Future<void> broadcastCurrentAyahNow() async {
    if (!isConnected) return;
    final c = _controller;
    final coord = c?.activeAyahCoordinate;
    final int surah = (coord?.$1 ?? AppState.instance.lastSurah).clamp(1, 114);
    final int ayah = (coord?.$2 ?? 1).clamp(1, 286);

    final verse = c?.repository.getVerse(surah, ayah);
    final List<String> words = verse?.uthmaniWords ?? const [];

    final List<int> green = [];
    final List<int> yellow = [];
    final List<int> red = [];
    int? activeWord = c?.activeWordIndex;

    if (c != null && words.isNotEmpty) {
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
      // If reciting live without an audio word index, highlight the leading unread word
      if (activeWord == null && green.isNotEmpty && green.length < words.length) {
        activeWord = green.last;
      }
    }

    String? translation = QuranTranslationService.instance
        .getCachedTranslation(surah, ayah);

    _lastSentSurah = surah;
    _lastSentAyah = ayah;

    _publishPayload({
      'type': 'mushaf',
      'surah': surah,
      'ayah': ayah,
      'page': AppState.instance.currentMushafPage.value,
      'surahAr': 'سُورَةُ ${QuranMetadata.getSurahNameArabic(surah)}',
      'surahEn': QuranMetadata.getSurahNameEnglish(surah),
      'words': words,
      'green': green,
      'yellow': yellow,
      'red': red,
      if (activeWord != null) 'activeWord': activeWord,
      if (translation != null && translation.isNotEmpty)
        'translation': translation,
      'theme': themeNotifier.value.wireName,
      'fontScale': fontScaleNotifier.value,
      'showTranslation': showTranslationNotifier.value,
      'showWordHighlight': showWordHighlightNotifier.value,
    });

    // If translation wasn't cached yet, fetch asynchronously and push once ready
    if (translation == null && showTranslationNotifier.value) {
      final fetched =
          await QuranTranslationService.instance.getTranslation(surah, ayah);
      if (fetched != null &&
          fetched.isNotEmpty &&
          isConnected &&
          _lastSentSurah == surah &&
          _lastSentAyah == ayah) {
        _publishPayload({
          'type': 'mushaf',
          'surah': surah,
          'ayah': ayah,
          'page': AppState.instance.currentMushafPage.value,
          'surahAr': 'سُورَةُ ${QuranMetadata.getSurahNameArabic(surah)}',
          'surahEn': QuranMetadata.getSurahNameEnglish(surah),
          'words': words,
          'green': green,
          'yellow': yellow,
          'red': red,
          if (activeWord != null) 'activeWord': activeWord,
          'translation': fetched,
          'theme': themeNotifier.value.wireName,
          'fontScale': fontScaleNotifier.value,
          'showTranslation': showTranslationNotifier.value,
          'showWordHighlight': showWordHighlightNotifier.value,
        });
      }
    }
  }

  /// Broadcasts live Tajweed / Meter Harakat classroom state to the TV Receiver.
  void broadcastTajweedDrill({
    required String title,
    required String arabic,
    required String ref,
    required double targetMin,
    required double targetMax,
    required double harakat,
    required String status,
    bool immediate = false,
  }) {
    if (!isConnected) return;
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
        'theme': themeNotifier.value.wireName,
      });
    }

    if (immediate) {
      _tajwidThrottleTimer?.cancel();
      send();
      return;
    }

    if (_tajwidThrottleTimer?.isActive ?? false) return;
    _tajwidThrottleTimer = Timer(const Duration(milliseconds: 85), send);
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
