import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../audio/quran_audio_service.dart';
import '../main.dart';
import '../mushaf/mushaf_provider.dart';
import '../ui/widgets/dialogs/quran_tafsir_chat_sheet.dart';
import 'app_state.dart';
import 'highlighting_controller.dart';
import 'platform_utils.dart';
import 'voice_surah_command_service.dart';

enum VoiceAssistantAction {
  openAyah,
  playMurottal,
  pauseAudio,
  stopAll,
  continueReading,
  startRecite,
  startVoiceSearch,
  askTafsir,
}

/// Normalized voice assistant command originating from:
/// - Apple Siri App Intents / App Shortcuts (iOS 16+)
/// - Google Assistant App Actions (`shortcuts.xml`) & Android System Voice Intents
/// - Android Dynamic / Pinned Shortcuts & Web URL deep links
class VoiceAssistantCommand {
  final VoiceAssistantAction action;
  final int? surah;
  final int? ayah;
  final int? page;
  final int? juz;
  final String? query;
  final bool autoPlay;
  final String? audioMode; // 'ar', 'id', 'both'
  final String source; // 'siri', 'google', 'shortcut', 'link'
  final String rawUri;

  const VoiceAssistantCommand({
    required this.action,
    this.surah,
    this.ayah,
    this.page,
    this.juz,
    this.query,
    this.autoPlay = false,
    this.audioMode,
    this.source = 'link',
    required this.rawUri,
  });

  /// Parses an incoming URI from Siri, Google Assistant, Android Shortcuts,
  /// or HTTPS App Links (`/assistant/...`) into a [VoiceAssistantCommand].
  /// Returns `null` if the URI is not a voice assistant command (e.g. Maglis link).
  static VoiceAssistantCommand? fromUri(Uri uri) {
    final String scheme = uri.scheme.toLowerCase();
    final String host = uri.host.toLowerCase();
    final List<String> segments = uri.pathSegments
        .map((s) => s.trim().toLowerCase())
        .where((s) => s.isNotEmpty)
        .toList();

    String? route;

    // 1. Custom scheme:
    //    natlu://assistant/<route>?...
    //    natlu://<route>?... (open, play, recite, continue, tafsir, pause, stop, search, feature, smart)
    if (scheme == 'natlu' || scheme == 'miqro' || scheme == 'ngabar') {
      if (host == 'assistant' || host == 'voice') {
        route = segments.isNotEmpty ? segments.first : 'continue';
      } else if (_directRoutes.contains(host)) {
        route = host;
      }
    }

    // 2. HTTPS App Links / Web:
    //    https://mi-qro.vercel.app/assistant/<route>?...
    if (route == null && (scheme == 'https' || scheme == 'http')) {
      final idx = segments.indexOf('assistant');
      if (idx != -1) {
        route = idx + 1 < segments.length ? segments[idx + 1] : 'continue';
      } else if (uri.queryParameters.containsKey('voice_action')) {
        route = uri.queryParameters['voice_action']?.trim().toLowerCase();
      }
    }

    if (route == null || route.isEmpty) return null;

    final qp = uri.queryParameters;
    final String source = (qp['src'] ?? qp['source'] ?? 'link').trim();
    final String? rawQ = _firstNonEmpty([
      qp['q'],
      qp['query'],
      qp['surah_name'],
      qp['media'],
      qp['name'],
      qp['feature'],
      qp['topic'],
    ]);
    final int? explicitSurah = _parseValidSurah(qp['surah'] ?? qp['s']);
    final int? explicitAyah = _parsePositiveInt(qp['ayah'] ?? qp['a']);
    final int? explicitPage = _parseValidPage(qp['page'] ?? qp['p']);
    final int? explicitJuz = _parseValidJuz(qp['juz'] ?? qp['j']);
    final bool autoPlay =
        qp['autoplay'] == '1' || qp['autoplay'] == 'true' || qp['play'] == '1';
    final String? audioMode = qp['mode']?.trim().toLowerCase();
    final String rawUriStr = uri.toString();

    switch (route) {
      case 'continue':
      case 'resume':
      case 'last':
        return VoiceAssistantCommand(
          action: VoiceAssistantAction.continueReading,
          source: source,
          rawUri: rawUriStr,
        );

      case 'pause':
        return VoiceAssistantCommand(
          action: VoiceAssistantAction.pauseAudio,
          source: source,
          rawUri: rawUriStr,
        );

      case 'stop':
        return VoiceAssistantCommand(
          action: VoiceAssistantAction.stopAll,
          source: source,
          rawUri: rawUriStr,
        );

      case 'search':
      case 'voice_search':
        if (rawQ != null && rawQ.isNotEmpty) {
          return _parseSmartQuery(
            rawQ,
            source: source,
            rawUri: rawUriStr,
          );
        }
        return VoiceAssistantCommand(
          action: VoiceAssistantAction.startVoiceSearch,
          source: source,
          rawUri: rawUriStr,
        );

      case 'recite':
      case 'ngaji':
      case 'tilawah':
        final resolved = _resolveTarget(
          surah: explicitSurah,
          ayah: explicitAyah,
          page: explicitPage,
          juz: explicitJuz,
          query: rawQ,
        );
        return VoiceAssistantCommand(
          action: VoiceAssistantAction.startRecite,
          surah: resolved.surah,
          ayah: resolved.ayah,
          page: resolved.page,
          juz: resolved.juz,
          query: rawQ,
          source: source,
          rawUri: rawUriStr,
        );

      case 'play':
      case 'murottal':
      case 'audio':
        final resolved = _resolveTarget(
          surah: explicitSurah,
          ayah: explicitAyah,
          page: explicitPage,
          juz: explicitJuz,
          query: _stripPlaybackFiller(rawQ),
        );
        return VoiceAssistantCommand(
          action: VoiceAssistantAction.playMurottal,
          surah: resolved.surah,
          ayah: resolved.ayah,
          page: resolved.page,
          juz: resolved.juz,
          query: rawQ,
          autoPlay: true,
          audioMode: audioMode ?? _detectAudioModeFromQuery(rawQ),
          source: source,
          rawUri: rawUriStr,
        );

      case 'tafsir':
      case 'ask':
      case 'chat':
      case 'hadith':
      case 'hadits':
        return VoiceAssistantCommand(
          action: VoiceAssistantAction.askTafsir,
          surah: explicitSurah,
          ayah: explicitAyah,
          query: rawQ,
          source: source,
          rawUri: rawUriStr,
        );

      case 'open':
      case 'buka':
      case 'surah':
      case 'ayah':
        final resolved = _resolveTarget(
          surah: explicitSurah,
          ayah: explicitAyah,
          page: explicitPage,
          juz: explicitJuz,
          query: _stripOpenFiller(rawQ),
        );
        if (resolved.surah == null &&
            resolved.page == null &&
            rawQ != null &&
            rawQ.isNotEmpty) {
          return _parseFeatureName(rawQ, source: source, rawUri: rawUriStr);
        }
        return VoiceAssistantCommand(
          action: autoPlay
              ? VoiceAssistantAction.playMurottal
              : VoiceAssistantAction.openAyah,
          surah: resolved.surah,
          ayah: resolved.ayah,
          page: resolved.page,
          juz: resolved.juz,
          query: rawQ,
          autoPlay: autoPlay,
          audioMode: audioMode,
          source: source,
          rawUri: rawUriStr,
        );

      case 'smart':
      case 'find':
      case 'get':
        return _parseSmartQuery(
          rawQ ?? '',
          source: source,
          rawUri: rawUriStr,
        );

      case 'feature':
        return _parseFeatureName(
          rawQ ?? '',
          source: source,
          rawUri: rawUriStr,
        );

      default:
        return null;
    }
  }

  static const Set<String> _directRoutes = {
    'open',
    'buka',
    'play',
    'murottal',
    'audio',
    'recite',
    'ngaji',
    'tilawah',
    'continue',
    'resume',
    'pause',
    'stop',
    'search',
    'tafsir',
    'ask',
    'chat',
    'feature',
    'smart',
  };

  static VoiceAssistantCommand _parseFeatureName(
    String rawFeature, {
    required String source,
    required String rawUri,
  }) {
    final norm = rawFeature.trim().toLowerCase();
    if (norm.isEmpty) {
      return VoiceAssistantCommand(
        action: VoiceAssistantAction.continueReading,
        source: source,
        rawUri: rawUri,
      );
    }

    // Explicit tafsir / AI chat intents
    if (_containsAny(norm, const [
      'tafsir',
      'tanya',
      'hadits',
      'hadis',
      'hadith',
      'ai chat',
      'chat',
      'ask',
      'arti ',
      'makna ',
      'jelaskan',
      'hukum ',
    ])) {
      final cleaned = norm
          .replaceFirst(
              RegExp(r'^(buka|open|tanya|ask|chat|fitur)\s+'), '')
          .trim();
      final isGenericFeatureName = cleaned == 'tafsir' ||
          cleaned == 'tafsir ai' ||
          cleaned == 'ai' ||
          cleaned == 'chat' ||
          cleaned == 'hadits' ||
          cleaned == 'hadith';
      return VoiceAssistantCommand(
        action: VoiceAssistantAction.askTafsir,
        query: isGenericFeatureName ? null : rawFeature.trim(),
        source: source,
        rawUri: rawUri,
      );
    }

    // Recitation / tracking intents
    if (_containsAny(norm, const [
      'ngaji',
      'tilawah',
      'recite',
      'recitation',
      'rekam',
      'mulai baca',
      'cek bacaan',
      'setoran',
      'hafalan',
      'track',
    ])) {
      final cleanedTarget = _stripOpenFiller(
        norm.replaceAll(
          RegExp(
            r'\b(mulai|start|ngaji|tilawah|recite|recitation|rekam|baca|setoran|hafalan|cek bacaan)\b',
          ),
          ' ',
        ),
      );
      final resolved = _resolveTarget(query: cleanedTarget);
      return VoiceAssistantCommand(
        action: VoiceAssistantAction.startRecite,
        surah: resolved.surah,
        ayah: resolved.ayah,
        page: resolved.page,
        juz: resolved.juz,
        query: rawFeature.trim(),
        source: source,
        rawUri: rawUri,
      );
    }

    // Murottal / audio playback intents
    if (_containsAny(norm, const [
      'murottal',
      'murattal',
      'putar',
      'play',
      'dengar',
      'listen',
      'audio',
      'qori',
      'qari',
    ])) {
      final resolved = _resolveTarget(query: _stripPlaybackFiller(rawFeature));
      return VoiceAssistantCommand(
        action: VoiceAssistantAction.playMurottal,
        surah: resolved.surah,
        ayah: resolved.ayah,
        page: resolved.page,
        juz: resolved.juz,
        query: rawFeature.trim(),
        autoPlay: true,
        audioMode: _detectAudioModeFromQuery(rawFeature),
        source: source,
        rawUri: rawUri,
      );
    }

    // Continue / resume reading intents
    if (_containsAny(norm, const [
      'lanjut',
      'terakhir',
      'continue',
      'resume',
      'last read',
      'terakhir dibaca',
      'bookmark',
    ])) {
      return VoiceAssistantCommand(
        action: VoiceAssistantAction.continueReading,
        source: source,
        rawUri: rawUri,
      );
    }

    // Voice search intent
    if (_containsAny(norm, const [
      'cari suara',
      'cari ayat',
      'voice search',
      'find verse',
      'search verse',
    ])) {
      return VoiceAssistantCommand(
        action: VoiceAssistantAction.startVoiceSearch,
        source: source,
        rawUri: rawUri,
      );
    }

    // Pause / stop
    if (_containsAny(norm, const ['jeda', 'pause'])) {
      return VoiceAssistantCommand(
        action: VoiceAssistantAction.pauseAudio,
        source: source,
        rawUri: rawUri,
      );
    }
    if (_containsAny(norm, const ['berhenti', 'stop', 'matikan'])) {
      return VoiceAssistantCommand(
        action: VoiceAssistantAction.stopAll,
        source: source,
        rawUri: rawUri,
      );
    }

    // Otherwise check if feature name is a Surah / Ayah / Juz / Page
    final resolved = _resolveTarget(query: _stripOpenFiller(rawFeature));
    if (resolved.surah != null || resolved.page != null) {
      return VoiceAssistantCommand(
        action: VoiceAssistantAction.openAyah,
        surah: resolved.surah,
        ayah: resolved.ayah,
        page: resolved.page,
        juz: resolved.juz,
        query: rawFeature.trim(),
        source: source,
        rawUri: rawUri,
      );
    }

    // Last resort: open AI Tafsir with the spoken phrase
    return VoiceAssistantCommand(
      action: VoiceAssistantAction.askTafsir,
      query: rawFeature.trim(),
      source: source,
      rawUri: rawUri,
    );
  }

  /// Smart resolver for Android `GET_THING` / `SEARCH_ACTION`:
  /// Routes Surah/Ayah/Juz/Page queries straight to Mushaf, and conceptual/tafsir/hadith
  /// questions straight to the full-screen AI Tafsir & Shahih Hadith chat.
  static VoiceAssistantCommand _parseSmartQuery(
    String rawQ, {
    required String source,
    required String rawUri,
  }) {
    final trimmed = rawQ.trim();
    if (trimmed.isEmpty) {
      return VoiceAssistantCommand(
        action: VoiceAssistantAction.startVoiceSearch,
        source: source,
        rawUri: rawUri,
      );
    }
    final norm = trimmed.toLowerCase();

    // If explicitly asking for tafsir, meaning, explanation, hadith, or a topic question
    final bool isTafsirQuestion = _containsAny(norm, const [
      'tafsir',
      'hadits',
      'hadis',
      'hadith',
      'tentang ',
      'mengapa ',
      'kenapa ',
      'apa arti',
      'arti ',
      'makna ',
      'jelaskan',
      'hukum ',
      'asbabun nuzul',
      'hikmah',
      'meaning of',
      'explain ',
      'about ',
      'what does',
      'ayat tentang',
      'dalil ',
    ]);
    if (isTafsirQuestion) {
      return VoiceAssistantCommand(
        action: VoiceAssistantAction.askTafsir,
        query: trimmed,
        source: source,
        rawUri: rawUri,
      );
    }

    // Check if it's a direct Surah / Ayah / Juz / Page reference
    final parsed = VoiceSurahCommandParser.parse(_stripOpenFiller(trimmed) ?? trimmed);
    if (parsed != null && parsed.confidence >= 0.72) {
      return VoiceAssistantCommand(
        action: VoiceAssistantAction.openAyah,
        surah: parsed.surah,
        ayah: parsed.ayah,
        page: parsed.page,
        juz: parsed.juz,
        query: trimmed,
        source: source,
        rawUri: rawUri,
      );
    }

    // Default conceptual search -> AI Tafsir & Related Hadith Chat
    return VoiceAssistantCommand(
      action: VoiceAssistantAction.askTafsir,
      query: trimmed,
      source: source,
      rawUri: rawUri,
    );
  }

  static ({int? surah, int? ayah, int? page, int? juz}) _resolveTarget({
    int? surah,
    int? ayah,
    int? page,
    int? juz,
    String? query,
  }) {
    if (surah != null) {
      final maxAyah = QuranMetadata.getAyahCount(surah);
      final clampedAyah = ayah != null
          ? ayah.clamp(1, maxAyah > 0 ? maxAyah : 1)
          : 1;
      return (surah: surah, ayah: clampedAyah, page: page, juz: juz);
    }
    if (page != null) {
      return (surah: null, ayah: null, page: page, juz: juz);
    }
    if (juz != null) {
      final parsedJuz = VoiceSurahCommandParser.parse('juz $juz');
      if (parsedJuz != null) {
        return (
          surah: parsedJuz.surah,
          ayah: parsedJuz.ayah,
          page: parsedJuz.page,
          juz: juz,
        );
      }
    }
    if (query != null && query.trim().isNotEmpty) {
      final parsed = VoiceSurahCommandParser.parse(query.trim());
      if (parsed != null && parsed.confidence >= 0.65) {
        return (
          surah: parsed.surah,
          ayah: parsed.ayah,
          page: parsed.page,
          juz: parsed.juz,
        );
      }
    }
    return (surah: null, ayah: null, page: null, juz: null);
  }

  static String? _stripOpenFiller(String? raw) {
    if (raw == null) return null;
    final cleaned = raw
        .replaceAll(
          RegExp(
            r'\b(buka|bukakan|open|show|tampilkan|ke|di|on|in|mi-?qro|miqro|mikro|ngabar)\b',
            caseSensitive: false,
          ),
          ' ',
        )
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    return cleaned.isEmpty ? null : cleaned;
  }

  static String? _stripPlaybackFiller(String? raw) {
    if (raw == null) return null;
    final cleaned = raw
        .replaceAll(
          RegExp(
            r'\b(putar|putarkan|play|dengar|dengarkan|listen|murottal|murattal|audio|bacaan|terjemahan|indonesia|arab|di|on|in|mi-?qro|miqro|mikro|ngabar)\b',
            caseSensitive: false,
          ),
          ' ',
        )
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    return cleaned.isEmpty ? null : cleaned;
  }

  static String? _detectAudioModeFromQuery(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    final lower = raw.toLowerCase();
    if (lower.contains('terjemah') || lower.contains('translation')) {
      if (lower.contains('arab') || lower.contains('bilingual')) {
        return 'both';
      }
      return 'id';
    }
    return null;
  }

  static String? _firstNonEmpty(List<String?> values) {
    for (final v in values) {
      if (v != null && v.trim().isNotEmpty) return v.trim();
    }
    return null;
  }

  static int? _parseValidSurah(String? raw) {
    if (raw == null) return null;
    final n = int.tryParse(raw.trim());
    if (n != null && QuranMetadata.isValidSurah(n)) return n;
    return null;
  }

  static int? _parsePositiveInt(String? raw) {
    if (raw == null) return null;
    final n = int.tryParse(raw.trim());
    if (n != null && n > 0) return n;
    return null;
  }

  static int? _parseValidPage(String? raw) {
    if (raw == null) return null;
    final n = int.tryParse(raw.trim());
    if (n != null && n >= 1 && n <= 604) return n;
    return null;
  }

  static int? _parseValidJuz(String? raw) {
    if (raw == null) return null;
    final n = int.tryParse(raw.trim());
    if (n != null && n >= 1 && n <= 30) return n;
    return null;
  }

  static bool _containsAny(String haystack, List<String> needles) {
    for (final needle in needles) {
      if (haystack.contains(needle)) return true;
    }
    return false;
  }
}

/// Unified Flutter Voice Assistant Router for Apple Siri (App Intents) &
/// Google Assistant / Gemini (App Actions, `MEDIA_PLAY_FROM_SEARCH`,
/// `SEARCH_ACTION`, and Android Dynamic Shortcuts).
class VoiceAssistantRouter {
  VoiceAssistantRouter._();
  static final VoiceAssistantRouter instance = VoiceAssistantRouter._();

  static const MethodChannel _channel =
      MethodChannel('com.ngabar.app/voice_assistant');

  bool _initialized = false;
  bool _isAppReady = false;
  VoiceAssistantCommand? _pendingCommand;

  String? _lastHandledUri;
  DateTime? _lastHandledTime;
  Timer? _donationDebounce;

  VoidCallback? _onStartRecite;
  VoidCallback? _onStartVoiceSearch;
  VoidCallback? _onStopActiveVoice;

  bool get hasPendingCommand => _pendingCommand != null;

  /// Binds native MethodChannel listeners and AppState last-read donation.
  void init() {
    if (_initialized) return;
    _initialized = true;

    if (!PlatformCapabilities.isWeb) {
      _channel.setMethodCallHandler(_onNativeMethodCall);
      // Pull any cold-start voice intent captured natively before Dart booted.
      unawaited(_pullInitialNativeCommand());
      // Listen to reading position changes so Siri & Android Dynamic Shortcuts
      // stay updated with the latest Surah & Ayah.
      AppState.instance.lastPositionNotifier
          .addListener(_scheduleShortcutDonation);
    } else {
      try {
        final cmd = VoiceAssistantCommand.fromUri(Uri.base);
        if (cmd != null) {
          _pendingCommand = cmd;
        }
      } catch (_) {}
    }
  }

  /// Registers Tracking/Recitation callbacks from the root app state.
  void configure({
    required VoidCallback onStartRecite,
    required VoidCallback onStartVoiceSearch,
    required VoidCallback onStopActiveVoice,
  }) {
    _onStartRecite = onStartRecite;
    _onStartVoiceSearch = onStartVoiceSearch;
    _onStopActiveVoice = onStopActiveVoice;
  }

  void markAppReady() {
    _isAppReady = true;
    _scheduleShortcutDonation();
  }

  Future<void> _pullInitialNativeCommand() async {
    try {
      final raw = await _channel.invokeMethod<String>('getInitialCommand');
      if (raw != null && raw.trim().isNotEmpty) {
        handleIncomingUriString(raw.trim());
      }
    } catch (_) {
      // Safe no-op on platforms without native handler (e.g. desktop / tests).
    }
  }

  Future<dynamic> _onNativeMethodCall(MethodCall call) async {
    if (call.method == 'onVoiceCommand') {
      final raw = call.arguments;
      if (raw is String && raw.trim().isNotEmpty) {
        handleIncomingUriString(raw.trim());
        return true;
      }
    }
    return null;
  }

  /// Attempts to parse and execute a raw URI string. Returns `true` if recognized.
  bool handleIncomingUriString(String rawUri) {
    final uri = Uri.tryParse(rawUri);
    if (uri == null) return false;
    return handleIncomingUri(uri);
  }

  /// Attempts to parse and execute an incoming [Uri]. Returns `true` if it was
  /// handled as a voice assistant command (so other link routers can skip it).
  bool handleIncomingUri(Uri uri) {
    final cmd = VoiceAssistantCommand.fromUri(uri);
    if (cmd == null) return false;

    final now = DateTime.now();
    if (_lastHandledUri == cmd.rawUri &&
        _lastHandledTime != null &&
        now.difference(_lastHandledTime!) < const Duration(seconds: 2)) {
      return true;
    }
    _lastHandledUri = cmd.rawUri;
    _lastHandledTime = now;

    final ctx = QuranApp.navigatorKey.currentContext;
    if (_isAppReady && ctx != null && ctx.mounted) {
      unawaited(_executeCommand(cmd));
    } else {
      _pendingCommand = cmd;
    }
    return true;
  }

  /// Consumes a queued cold-start command once the app and Mushaf are ready.
  bool consumePendingIfAny() {
    final cmd = _pendingCommand;
    _pendingCommand = null;
    if (cmd == null) return false;
    unawaited(_executeCommand(cmd));
    return true;
  }

  Future<void> _executeCommand(VoiceAssistantCommand cmd) async {
    final app = AppState.instance;
    final ctrl = app.highlightingController;

    // Close any blocking modal/sheet first so navigation is visible immediately.
    void dismissActiveModal() {
      final ctx = QuranApp.navigatorKey.currentContext;
      if (ctx != null && ctx.mounted && AppModalRouteObserver.instance.isModalOpen) {
        try {
          Navigator.of(ctx, rootNavigator: true).pop();
        } catch (_) {}
      }
    }

    Future<({int surah, int ayah})> navigateToResolvedTarget({
      int? surah,
      int? ayah,
      int? page,
    }) async {
      int targetSurah = surah ?? app.lastSurah;
      int targetAyah = ayah ?? (surah != null ? 1 : app.lastAyah);
      int? targetPage = page;

      if (surah == null && page != null) {
        final first = MushafProvider.instance.getFirstAyahOnPage(page);
        if (first != null) {
          targetSurah = first.$1;
          targetAyah = first.$2;
        }
      }

      if (!QuranMetadata.isValidSurah(targetSurah)) {
        targetSurah = 1;
        targetAyah = 1;
      } else {
        final maxAyah = QuranMetadata.getAyahCount(targetSurah);
        targetAyah = targetAyah.clamp(1, maxAyah > 0 ? maxAyah : 1);
      }

      targetPage ??=
          MushafProvider.instance.getPageForAyah(targetSurah, targetAyah);

      await app.setIqroMode(false);
      await app.setPrayerMode(false);
      app.setMushafMode(true);
      app.setHomeMode(false);

      if (ctrl != null) {
        if (ctrl.targetSurah != targetSurah ||
            !ctrl.isEngineSyncedToSurah(targetSurah)) {
          await ctrl.setTargetSurah(
            targetSurah,
            preserveOtherSurahStates: true,
            clearTargetSurah: false,
          );
        }
        ctrl.setManualAyah(targetSurah, targetAyah);
      }

      await app.saveLastPosition(targetSurah, targetAyah);
      if (targetPage != null) {
        app.saveMushafPage(targetPage);
      }
      return (surah: targetSurah, ayah: targetAyah);
    }

    try {
      switch (cmd.action) {
        case VoiceAssistantAction.pauseAudio:
          await QuranAudioService.instance.pause();
          return;

        case VoiceAssistantAction.stopAll:
          await QuranAudioService.instance.stop();
          _onStopActiveVoice?.call();
          return;

        case VoiceAssistantAction.continueReading:
          dismissActiveModal();
          await navigateToResolvedTarget(
            surah: app.lastSurah,
            ayah: app.lastAyah,
          );
          _reportShortcutUsed('continue_reading');
          return;

        case VoiceAssistantAction.openAyah:
          dismissActiveModal();
          await navigateToResolvedTarget(
            surah: cmd.surah,
            ayah: cmd.ayah,
            page: cmd.page,
          );
          return;

        case VoiceAssistantAction.playMurottal:
          dismissActiveModal();
          final pos = await navigateToResolvedTarget(
            surah: cmd.surah,
            ayah: cmd.ayah,
            page: cmd.page,
          );
          QuranAudioPlaybackMode? modeOverride;
          if (cmd.audioMode == 'id') {
            modeOverride = QuranAudioPlaybackMode.indonesianTranslationOnly;
          } else if (cmd.audioMode == 'both') {
            modeOverride = QuranAudioPlaybackMode.arabicThenIndonesianTranslation;
          } else if (cmd.audioMode == 'ar') {
            modeOverride = QuranAudioPlaybackMode.arabicOnly;
          }
          await QuranAudioService.instance.play(
            surah: pos.surah,
            ayah: pos.ayah,
            continuous: true,
            modeOverride: modeOverride,
          );
          _reportShortcutUsed('play_murottal');
          return;

        case VoiceAssistantAction.startRecite:
          dismissActiveModal();
          if (cmd.surah != null || cmd.page != null) {
            await navigateToResolvedTarget(
              surah: cmd.surah,
              ayah: cmd.ayah,
              page: cmd.page,
            );
          } else {
            await app.setIqroMode(false);
            await app.setPrayerMode(false);
            app.setHomeMode(false);
          }
          WidgetsBinding.instance.addPostFrameCallback((_) {
            _onStartRecite?.call();
          });
          _reportShortcutUsed('start_recite');
          return;

        case VoiceAssistantAction.startVoiceSearch:
          dismissActiveModal();
          app.setHomeMode(false);
          WidgetsBinding.instance.addPostFrameCallback((_) {
            _onStartVoiceSearch?.call();
          });
          return;

        case VoiceAssistantAction.askTafsir:
          dismissActiveModal();
          app.setHomeMode(false);
          final int ctxSurah = cmd.surah ?? app.lastSurah;
          final int ctxAyah = cmd.ayah ?? app.lastAyah;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            final ctx = QuranApp.navigatorKey.currentContext;
            if (ctx == null || !ctx.mounted) return;
            QuranTafsirChatSheet.show(
              ctx,
              contextSurah: ctxSurah,
              contextAyah: ctxAyah,
              initialQuestion: cmd.query,
              onJumpToAyah: (s, a) {
                unawaited(navigateToResolvedTarget(surah: s, ayah: a));
              },
            );
          });
          _reportShortcutUsed('ask_tafsir');
          return;
      }
    } catch (e) {
      debugPrint('VoiceAssistantRouter execution error: $e');
    }
  }

  void _scheduleShortcutDonation() {
    if (PlatformCapabilities.isWeb) return;
    _donationDebounce?.cancel();
    _donationDebounce = Timer(const Duration(seconds: 2), () {
      unawaited(donateCurrentReadingPosition());
    });
  }

  /// Syncs the user's current Surah & Ayah to Android Dynamic Shortcuts and
  /// iOS Siri UserDefaults so voice assistants personalize "Continue Reading".
  Future<void> donateCurrentReadingPosition() async {
    if (PlatformCapabilities.isWeb) return;
    final app = AppState.instance;
    final surah = app.lastSurah;
    final ayah = app.lastAyah;
    if (!QuranMetadata.isValidAyah(surah, ayah)) return;
    final surahName = QuranMetadata.getSurahNameEnglish(surah);
    final page = MushafProvider.instance.getPageForAyah(surah, ayah) ??
        app.currentMushafPage.value;

    try {
      await _channel.invokeMethod<void>('updateLastRead', {
        'surah': surah,
        'ayah': ayah,
        'page': page,
        'surahName': surahName,
        'isIndonesian': app.isIndonesian,
      });
    } catch (_) {
      // Safe no-op on desktop/tests
    }
  }

  void _reportShortcutUsed(String shortcutId) {
    if (PlatformCapabilities.isWeb) return;
    unawaited(
      _channel
          .invokeMethod<void>('reportShortcutUsed', {'id': shortcutId})
          .catchError((_) {}),
    );
  }

  void dispose() {
    _donationDebounce?.cancel();
    _donationDebounce = null;
    AppState.instance.lastPositionNotifier
        .removeListener(_scheduleShortcutDonation);
  }
}
