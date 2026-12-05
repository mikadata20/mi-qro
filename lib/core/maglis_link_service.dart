import 'dart:async';
import 'package:app_links/app_links.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import '../main.dart';
import '../ui/widgets/dialogs/dialog_service.dart';
import 'app_state.dart';
import 'highlighting_controller.dart';
import 'platform_utils.dart';

/// MaglisLinkService
///
/// Application-level deep link and App Links manager dedicated to Maglis sessions.
/// Listens to operating system incoming links and routes them to the UI facade.
/// Kept in lib/core/ to keep the lib/maglis/ engine folder completely isolated from UI.
class MaglisLinkService {
  MaglisLinkService._();
  static final MaglisLinkService instance = MaglisLinkService._();

  static String get baseUrl {
    if (kIsWeb && Uri.base.host.isNotEmpty) {
      return Uri.base.origin;
    }
    return 'https://mi-qro.vercel.app';
  }
  static const String fallbackBaseUrl = 'https://ngabar.vercel.app';

  AppLinks? _appLinks;
  StreamSubscription<Uri>? _sub;
  String? _lastHandledCode;
  DateTime? _lastHandledTime;

  bool isAppReady = false;
  String? _pendingRoomCode;
  ({int page, int? surah, int? ayah})? _pendingPageTarget;

  /// Whether a room code arrived before the app finished initialization
  bool get hasPendingRoomCode => _pendingRoomCode != null;

  /// Builds short HTTPS share link: https://ngabar.vercel.app/?m=48291
  static String formatUrl(String code) => '$baseUrl/?m=$code';

  /// Builds rich Zoom-style invitation message for any platform with schedule time support
  static String formatInviteText(
    String code, {
    required bool isArabic,
    bool isIndonesian = true,
    DateTime? scheduledTime,
    String? topic,
  }) {
    final link = formatUrl(code);
    String scheduleLine = '';
    if (scheduledTime != null) {
      final hour = scheduledTime.hour.toString().padLeft(2, '0');
      final min = scheduledTime.minute.toString().padLeft(2, '0');
      final day = scheduledTime.day.toString().padLeft(2, '0');
      final month = scheduledTime.month.toString().padLeft(2, '0');
      final dateStr = '$day/$month/${scheduledTime.year} pukul $hour:$min WIB';
      if (isArabic) {
        scheduleLine = '📅 موعد الانعقاد: $dateStr\n';
      } else if (isIndonesian) {
        scheduleLine = '📅 Waktu Mulai: $dateStr\n';
      } else {
        scheduleLine = '📅 Scheduled: $dateStr\n';
      }
    }

    if (isArabic) {
      return '> إن الذين يتلون كتاب الله وأقاموا الصلاة وأنفقوا مما رزقناهم سرا وعلانية يرجون تجارة لن تبور\n\n'
          'منتظرك في مجلس تلاوة القرآن على "ngabar" (فيديو وصوت مباشر + مصحف ذكي) ❤️\n\n'
          '$scheduleLine'
          '🔗 رابط الانضمام المباشر (تطبيق أو متصفح بدون تثبيت):\n'
          '$link\n\n'
          'رمز المجلس: $code';
    } else if (isIndonesian) {
      final topicLine = (topic != null && topic.trim().isNotEmpty)
          ? '📖 Topik / Tadarus: ${topic.trim()}\n'
          : '';
      return '✨ Undangan Majelis Ngaji Bareng (ngabar) ✨\n\n'
          '$topicLine'
          '$scheduleLine'
          '🎥 Video & Suara Jernih + Mushaf AI Real-Time langsung di satu layar.\n'
          'Bergabunglah ke halaqah tilawah kami via aplikasi atau langsung di browser HP/Laptop:\n\n'
          '🔗 Tautan Majelis (Klik untuk Gabung):\n'
          '$link\n\n'
          '🔢 Kode Majelis: $code\n'
          '💡 Bisa dibuka langsung di Chrome / Safari / Edge tanpa perlu install aplikasi.';
    } else {
      final topicLine = (topic != null && topic.trim().isNotEmpty)
          ? '📖 Topic: ${topic.trim()}\n'
          : '';
      return '✨ Invitation to Quran Majlis (ngabar) ✨\n\n'
          '$topicLine'
          '$scheduleLine'
          '🎥 Live Video & Voice + Real-Time AI Mushaf in one unified room.\n'
          'Join our Quran recitation circle in the app or directly from any web browser:\n\n'
          '🔗 Direct Majlis Link:\n'
          '$link\n\n'
          '🔢 Majlis Code: $code\n'
          '💡 Open in Chrome / Safari / Edge without installing any app.';
    }
  }

  /// Builds a standard `https://wa.me/?text=...` URI for 1-tap WhatsApp invitation.
  static Uri buildWhatsAppInviteUri(
    String code, {
    bool isArabic = false,
    bool isIndonesian = true,
    DateTime? scheduledTime,
    String? topic,
    String? phoneNumber,
  }) {
    final text = formatInviteText(
      code,
      isArabic: isArabic,
      isIndonesian: isIndonesian,
      scheduledTime: scheduledTime,
      topic: topic,
    );
    final phoneDigits = (phoneNumber ?? '').replaceAll(RegExp(r'\D'), '');
    return Uri(
      scheme: 'https',
      host: 'wa.me',
      path: phoneDigits.isEmpty ? '/' : '/$phoneDigits',
      queryParameters: <String, String>{'text': text},
    );
  }

  /// Opens WhatsApp pre-filled with the Majlis video + Mushaf AI invitation link,
  /// falling back gracefully to the native OS Share sheet if WhatsApp cannot be launched.
  static Future<bool> launchWhatsAppInvite(
    String code, {
    bool isArabic = false,
    bool isIndonesian = true,
    DateTime? scheduledTime,
    String? topic,
    String? phoneNumber,
  }) async {
    final waUri = buildWhatsAppInviteUri(
      code,
      isArabic: isArabic,
      isIndonesian: isIndonesian,
      scheduledTime: scheduledTime,
      topic: topic,
      phoneNumber: phoneNumber,
    );
    try {
      if (await canLaunchUrl(waUri)) {
        final launched = await launchUrl(
          waUri,
          mode: LaunchMode.externalApplication,
        );
        if (launched) return true;
      }
    } catch (_) {}

    final fallbackText = formatInviteText(
      code,
      isArabic: isArabic,
      isIndonesian: isIndonesian,
      scheduledTime: scheduledTime,
      topic: topic,
    );
    try {
      await SharePlus.instance.share(ShareParams(text: fallbackText));
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Extracts 5-digit room code from incoming URI
  static String? extractRoomCode(Uri uri) {
    final segments = uri.pathSegments;

    // 1. Direct root format: /48291
    if (segments.length == 1) {
      final code = segments.first.replaceAll(RegExp(r'\D'), '');
      if (code.length == 5) return code;
    }

    // 2. Prefixed path format: /m/48291
    final mIndex = segments.indexOf('m');
    if (mIndex != -1 && mIndex + 1 < segments.length) {
      final code = segments[mIndex + 1].replaceAll(RegExp(r'\D'), '');
      if (code.length == 5) return code;
    }

    // 3. Custom scheme: natlu://maglis/48291
    if (uri.scheme == 'natlu' && uri.host == 'maglis') {
      if (segments.isNotEmpty) {
        final code = segments.first.replaceAll(RegExp(r'\D'), '');
        if (code.length == 5) return code;
      }
    }

    // 4. Web Hash route format: #/48291 or #/m/48291
    if (uri.fragment.isNotEmpty) {
      final fragmentMatch =
          RegExp(r'(?:^|/)(?:m/)?(\d{5})(?:$|/)').firstMatch(uri.fragment);
      if (fragmentMatch != null) {
        return fragmentMatch.group(1);
      }
    }

    // 5. Query params fallback (if any external link passed params): ?m=48291 or ?code=48291
    final queryParam = uri.queryParameters['m'] ??
        uri.queryParameters['code'] ??
        uri.queryParameters['maglis'];
    if (queryParam != null) {
      final code = queryParam.replaceAll(RegExp(r'\D'), '');
      if (code.length == 5) return code;
    }

    return null;
  }

  /// Initializes deep link streams (cold start, warm resume, and Web)
  void init() {
    if (PlatformCapabilities.isWeb) {
      try {
        final code = extractRoomCode(Uri.base);
        if (code != null) {
          _pendingRoomCode = code;
        }
        final pageNav = extractPageTarget(Uri.base);
        if (pageNav != null) {
          _pendingPageTarget = pageNav;
        }
      } catch (_) {}
      return;
    }

    try {
      _appLinks = AppLinks();

      // Check cold-start initial launch URI
      _appLinks!.getInitialLink().then((uri) {
        if (uri != null) _handleIncomingUri(uri);
      }).catchError((_) {});

      // Listen to incoming URIs while running
      _sub?.cancel();
      _sub = _appLinks!.uriLinkStream.listen(
        _handleIncomingUri,
        onError: (_) {},
      );
    } catch (_) {}
  }

  static ({int page, int? surah, int? ayah})? extractPageTarget(Uri uri) {
    final pRaw = uri.queryParameters['p'] ?? uri.queryParameters['page'];
    if (pRaw == null) return null;
    final p = int.tryParse(pRaw.trim());
    if (p == null || p < 1 || p > 604) return null;
    final s = int.tryParse(uri.queryParameters['s'] ?? '');
    final a = int.tryParse(uri.queryParameters['a'] ?? '');
    return (page: QuranMetadata.clampPage(p), surah: s, ayah: a);
  }

  void _handleIncomingUri(Uri uri) {
    final pageNav = extractPageTarget(uri);
    final code = extractRoomCode(uri);
    if (code == null) {
      if (pageNav != null) {
        final ctx = QuranApp.navigatorKey.currentContext;
        if (ctx != null && ctx.mounted && isAppReady) {
          _openMushafPage(pageNav);
        } else {
          _pendingPageTarget = pageNav;
        }
      }
      return;
    }

    // Debounce duplicate triggers within 3 seconds
    final now = DateTime.now();
    if (_lastHandledCode == code &&
        _lastHandledTime != null &&
        now.difference(_lastHandledTime!) < const Duration(seconds: 3)) {
      return;
    }
    _lastHandledCode = code;
    _lastHandledTime = now;

    final context = QuranApp.navigatorKey.currentContext;
    if (context != null && context.mounted && isAppReady) {
      _openJoinDialog(code);
    } else {
      _pendingRoomCode = code;
    }
  }

  /// Consumes cached room code or Mushaf QR page target after initialization
  void consumePendingIfAny(BuildContext context) {
    final code = _pendingRoomCode;
    _pendingRoomCode = null;
    if (code != null) {
      _openJoinDialog(code);
      return;
    }
    final pageNav = _pendingPageTarget;
    _pendingPageTarget = null;
    if (pageNav != null) {
      _openMushafPage(pageNav);
    }
  }

  void _openMushafPage(({int page, int? surah, int? ayah}) target) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final app = AppState.instance;
      if (target.surah != null && target.ayah != null) {
        app.saveLastPosition(target.surah!, target.ayah!);
      }
      app.saveMushafPage(target.page);
      app.setMushafMode(true);
      app.setHomeMode(false);
    });
  }

  void _openJoinDialog(String code) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final ctx = QuranApp.navigatorKey.currentContext;
      if (ctx == null || !ctx.mounted) return;
      if (AppModalRouteObserver.instance.isModalOpen) {
        try {
          Navigator.of(ctx, rootNavigator: true).pop();
        } catch (_) {}
      }
      AppState.instance.setHomeMode(false);
      DialogService.showMaglisEntry(ctx, initialTab: 0, initialCode: code);
    });
  }

  void dispose() {
    _sub?.cancel();
    _sub = null;
  }
}
