import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../maglis_core.dart';

/// MaglisConfigManager
///
/// Manages dynamic relays and WebRTC ICE (STUN/TURN) configurations.
/// Follows noscall-style separated ICE server manager with multi-tier failover:
/// - Tier 1: Cloudflare Edge Worker (/config) - Sub-30ms, no IP rate limits
/// - Tier 2: jsDelivr Global CDN - Worldwide distribution, bypasses worker blocking and GitHub rate limits
/// - Tier 3: GitHub Raw - Direct repository fallback
/// - Tier 4: Built-in hardcoded defaults (_defaultRelays, _defaultRtcConfig)
class MaglisConfigManager {
  static const List<String> defaultRelays = [
    'wss://relay.primal.net',
    'wss://offchain.pub',
    'wss://relay.nostr.net',
    'wss://relay.nos.social',
    'wss://nos.lol',
    'wss://yabu.me',
  ];

  static const List<String> _deadDomains = [
    'nostr.mom',
    'nostr.bitcoiner.social',
    'relay.nostr.band',
    'relay.0xchat.com',
    'relay.snort.social',
    'nostr.oxtr.dev',
    'quran-maglis.recitequrankarem.workers.dev',
  ];

  static List<String> _relays = List.from(defaultRelays);
  static List<String> get relays => List.unmodifiable(_relays);

  static int _currentVersion = 9;
  static int get currentVersion => _currentVersion;

  static const Map<String, dynamic> defaultRtcConfig = {
    'iceServers': [
      {'urls': 'stun:stun.l.google.com:19302'},
      {'urls': 'stun:stun1.l.google.com:19302'},
      {'urls': 'stun:stun.cloudflare.com:3478'},
      {'urls': 'stun:stun.relay.metered.ca:80'},
      {
        'urls': 'turn:global.relay.metered.ca:80',
        'username': '44f9116bb80fac8c92b6bd6c',
        'credential': 'YunizT++uS0H1GRg',
      },
      {
        'urls': 'turn:global.relay.metered.ca:80?transport=tcp',
        'username': '44f9116bb80fac8c92b6bd6c',
        'credential': 'YunizT++uS0H1GRg',
      },
      {
        'urls': 'turn:global.relay.metered.ca:443',
        'username': '44f9116bb80fac8c92b6bd6c',
        'credential': 'YunizT++uS0H1GRg',
      },
      {
        'urls': 'turns:global.relay.metered.ca:443?transport=tcp',
        'username': '44f9116bb80fac8c92b6bd6c',
        'credential': 'YunizT++uS0H1GRg',
      },
    ],
    'iceTransportPolicy': 'all',
    'sdpSemantics': 'unified-plan',
    'bundlePolicy': 'max-bundle',
    'rtcpMuxPolicy': 'require',
    'iceCandidatePoolSize': 1,
  };

  static Map<String, dynamic> _rtcConfig = Map.from(defaultRtcConfig);
  static Map<String, dynamic> get rtcConfig => Map.unmodifiable(_rtcConfig);

  static Future<void>? _configSyncFuture;
  static int _lastSuccessfulSyncMs = 0;
  static const int _syncTtlMs = 15 * 60 * 1000; // 15-minute TTL

  static List<String>? _testRelays;

  @visibleForTesting
  static void setRelaysForTesting(List<String>? testRelays) {
    _testRelays = testRelays != null ? List.from(testRelays) : null;
  }

  /// Deterministically orders Nostr relays for [code] while keeping the top 2
  /// verified anchor relays pinned first across every client so Host and
  /// participants never land on disjoint relay subsets.
  static List<String> roomRelaysForCode(String code) {
    if (_testRelays != null && _testRelays!.isNotEmpty) {
      return List.from(_testRelays!);
    }
    if (_relays.isEmpty) return const [];
    if (_relays.length <= 2) return List.unmodifiable(_relays);
    final anchors = _relays.take(2).toList();
    final fallbacks = _relays.sublist(2);
    final trimmed = normalizeArabicDigits(code.trim());
    final hash =
        trimmed.codeUnits.fold<int>(0, (p, c) => (p * 31 + c) & 0x7FFFFFFF);
    final ordered = List<String>.generate(
      fallbacks.length,
      (i) => fallbacks[(hash + i) % fallbacks.length],
    );
    return [...anchors, ...ordered];
  }

  static List<String> _normalizeRelayFleetOrder(List<String> input) {
    final cleaned = <String>[];
    for (final raw in input) {
      final s = raw.trim();
      if ((s.startsWith('ws://') || s.startsWith('wss://')) &&
          !_deadDomains.any((d) => s.contains(d)) &&
          !cleaned.contains(s)) {
        cleaned.add(s);
      }
    }
    for (final anchor in const [
      'wss://relay.nostr.net',
      'wss://offchain.pub',
      'wss://relay.primal.net',
    ]) {
      if (!cleaned.contains(anchor)) {
        cleaned.insert(0, anchor);
      }
    }
    // Keep workers.dev behind directly reachable public relays so regions where
    // *.workers.dev is ISP-intercepted never block primary room signaling.
    final workers = cleaned.where((r) => r.contains('workers.dev')).toList();
    final nonWorkers = cleaned.where((r) => !r.contains('workers.dev')).toList();
    return [...nonWorkers, ...workers];
  }

  /// Fetches latest dynamic fleet configuration from GitHub raw / CDN in the background.
  /// Completely non-blocking with 2.5-second per-tier timeout, falling back seamlessly on network errors.
  /// Automatically retries on subsequent calls if a prior attempt failed or the 15-minute TTL expired.
  static Future<void> syncRemoteConfig() {
    final now = DateTime.now().millisecondsSinceEpoch;
    if (_lastSuccessfulSyncMs > 0 &&
        (now - _lastSuccessfulSyncMs) < _syncTtlMs) {
      return Future.value();
    }
    if (_configSyncFuture != null) {
      return _configSyncFuture!;
    }
    final future = _syncRemoteConfigInternal();
    _configSyncFuture = future;
    future.whenComplete(() {
      _configSyncFuture = null;
    });
    return future;
  }

  static Future<void> _syncRemoteConfigInternal() async {
    try {
      final prefs = await SharedPreferences.getInstance();

      final cachedVer = prefs.getInt('maglis_config_version') ?? 0;

      // 1. Immediately load any previously cached relays and ICE config if version >= built-in v7
      final cachedRelaysJson = prefs.getString('maglis_cached_relays');
      if (cachedVer >= _currentVersion && cachedRelaysJson != null) {
        final List<dynamic> list = jsonDecode(cachedRelaysJson);
        if (list.isNotEmpty) {
          final normalized =
              _normalizeRelayFleetOrder(list.map((e) => e.toString()).toList());
          if (normalized.isNotEmpty) {
            _relays = normalized;
          }
        }
      } else if (cachedVer < _currentVersion) {
        await prefs.remove('maglis_cached_relays');
      }
      if (cachedVer > _currentVersion) {
        _currentVersion = cachedVer;
      }

      final cachedRtcJson = prefs.getString('maglis_cached_rtc');
      if (cachedRtcJson != null) {
        final Map<String, dynamic> rtc = jsonDecode(cachedRtcJson);
        final ice = rtc['iceServers'] as List?;
        if (ice != null && ice.isNotEmpty) {
          final bool containsDeadTurn = ice.any((entry) {
            if (entry is Map) {
              final user = entry['username']?.toString() ?? '';
              final urls = entry['urls']?.toString() ?? '';
              return user == '0xchat' ||
                  user == 'openrelayproject' ||
                  urls.contains('openrelay.metered.ca') ||
                  urls.contains('free.expressturn.com') ||
                  urls.contains('52.76.210.159');
            }
            return false;
          });
          final int rtcVer = (rtc['version'] as int?) ?? cachedVer;
          if (rtcVer >= _currentVersion && !containsDeadTurn) {
            final mergedRtc = Map<String, dynamic>.from(defaultRtcConfig);
            mergedRtc.addAll(rtc);
            mergedRtc['iceServers'] = List.from(ice);
            _rtcConfig = mergedRtc;
          } else {
            // Invalidate outdated cache (< currentVersion) or dead servers
            await prefs.remove('maglis_cached_rtc');
            _rtcConfig = Map.from(defaultRtcConfig);
          }
        }
      }

      // 2. Multi-tier fallback config sync (ignore remote configs older than built-in _currentVersion)
      const edgeUrl =
          'https://quran-maglis.recitequrankarem.workers.dev/config';
      const cdnUrl =
          'https://cdn.jsdelivr.net/gh/Recite-Quran/Natlu@Natlu-%D8%A7%D9%84%D8%AD%D9%85%D8%AF%D9%84%D9%84%D9%87/maglis_relay/maglis_config.json';
      const primaryUrl =
          'https://raw.githubusercontent.com/Recite-Quran/Natlu/Natlu-%D8%A7%D9%84%D8%AD%D9%85%D8%AF%D9%84%D9%84%D9%87/maglis_relay/maglis_config.json';

      http.Response? bestRes;
      int highestFoundVersion = _currentVersion;

      for (final url in [cdnUrl, primaryUrl, edgeUrl]) {
        try {
          final res = await http
              .get(Uri.parse(url))
              .timeout(const Duration(milliseconds: 2500));
          if (res.statusCode == 200) {
            final data = jsonDecode(res.body);
            if (data is Map<String, dynamic>) {
              final v = (data['version'] as int?) ?? 0;
              if (v >= highestFoundVersion) {
                bestRes = res;
                highestFoundVersion = v;
                if (v > _currentVersion) break;
              }
            }
          }
        } catch (_) {}
      }

      if (bestRes != null && bestRes.statusCode == 200) {
        final data = jsonDecode(bestRes.body);
        if (data is Map<String, dynamic>) {
          final v = (data['version'] as int?) ?? 0;
          if (v >= _currentVersion) {
            _currentVersion = v;
            await prefs.setInt('maglis_config_version', v);

            if (data['relays'] is List) {
              final fetchedRelays = _normalizeRelayFleetOrder(
                (data['relays'] as List).map((e) => e.toString()).toList(),
              );
              if (fetchedRelays.length >= 2) {
                _relays = fetchedRelays;
                await prefs.setString(
                    'maglis_cached_relays', jsonEncode(fetchedRelays));
              }
            }
            if (data['iceServers'] is List &&
                (data['iceServers'] as List).isNotEmpty) {
              final cleanedIce = (data['iceServers'] as List)
                  .where((e) =>
                      !(e is Map &&
                          (e['urls']?.toString() ?? '')
                              .contains('free.expressturn.com')))
                  .toList();
              if (cleanedIce.isNotEmpty) {
                final updatedRtc = Map<String, dynamic>.from(defaultRtcConfig);
                updatedRtc['iceServers'] = cleanedIce;
                updatedRtc['version'] = v;
                _rtcConfig = updatedRtc;
                await prefs.setString(
                    'maglis_cached_rtc', jsonEncode(updatedRtc));
              }
            }
          }
          _lastSuccessfulSyncMs = DateTime.now().millisecondsSinceEpoch;
        }
      }
    } catch (_) {
      // Fail-safe: silently continue with built-in defaults or existing cache
    }
  }
}