import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:web_socket_channel/web_socket_channel.dart';
import '../maglis_core.dart';
import 'maglis_config_manager.dart';
import 'maglis_reconnection_scheduler.dart';
import 'maglis_room_discovery.dart';

/// MaglisRelayFleet
///
/// Encapsulates multi-relay Nostr signaling transport (noscall pattern).
/// Manages WebSocket connection pools, ping/pong heartbeats, cryptographic signal
/// encryption/signing, and ephemeral room presence verification.
/// Integrated with [MaglisReconnectionScheduler] for jittered exponential backoff.
class MaglisRelayFleet {
  final String roomCode;
  final String localPeerId;
  final bool Function() isHost;
  final bool Function()? isOriginalHost;
  final String? hostPubHex;
  final String? hostProofSig;
  final Function(MaglisSignal signal) onSignalReceived;
  final VoidCallback? onRelayConnected;

  MaglisRelayFleet({
    required this.roomCode,
    required this.localPeerId,
    required this.isHost,
    this.isOriginalHost,
    this.hostPubHex,
    this.hostProofSig,
    required this.onSignalReceived,
    this.onRelayConnected,
  });

  late final String privHex = MaglisCrypto.randomHex32();
  late final String pubHex = MaglisCrypto.getPublicKey(privHex);
  List<String> get activeTags => MaglisCrypto.activeBlindedTags(roomCode);

  final Map<String, WebSocketChannel> sockets = {};
  final Map<String, Future<bool>> _inFlightConnections = {};
  final Map<WebSocketChannel, String> _socketSubIds = {};
  final Set<String> reconnectingRelays = {};
  final LinkedHashSet<String> seenNostrIds = LinkedHashSet<String>();
  final List<String> pendingOutboundSignals = [];
  final MaglisReconnectionScheduler _reconnectionScheduler =
      MaglisReconnectionScheduler();

  bool hasNetworkConnectivity = true;
  bool disposed = false;
  bool isSocketSubscribed = false;
  String? lastSubId;
  DateTime lastRelayFrameTime = DateTime.now();
  final int engineStartTime = DateTime.now().millisecondsSinceEpoch ~/ 1000;

  Timer? relayHeartbeatTimer;
  static const int targetRelayCount = 6;

  List<String> get roomRelays =>
      MaglisConfigManager.roomRelaysForCode(roomCode);

  List<String> get targetRelayUrls {
    final list = roomRelays;
    if (list.isEmpty) return const [];

    // Prioritize the relay confirmed active during room discovery
    final cached = MaglisRoomDiscovery.getCachedRelayForRoom(roomCode);
    if (cached != null && list.contains(cached)) {
      final prioritized = [cached, ...list.where((r) => r != cached)];
      return prioritized.take(targetRelayCount).toList();
    }
    return list.take(targetRelayCount).toList();
  }

  static String formatRelayUrl(String baseUrl, String room) {
    try {
      final uri = Uri.parse(baseUrl);
      if (uri.host.contains('workers.dev')) {
        final cleanRoom = normalizeArabicDigits(room.trim()).toLowerCase();
        return uri.replace(
          path: '/room/$cleanRoom',
          queryParameters: {'room': cleanRoom},
        ).toString();
      }
    } catch (_) {}
    return baseUrl;
  }

  Future<bool> connectRelayFleet({
    Duration timeout = const Duration(seconds: 5),
    int minRelays = 1,
  }) async {
    if (disposed) return false;
    final targetQuorum = minRelays.clamp(1, targetRelayCount);
    final targets = targetRelayUrls;
    final futures = <Future<bool>>[];
    for (final url in targets) {
      if (!sockets.containsKey(url) && !reconnectingRelays.contains(url)) {
        futures.add(connectRelay(url));
      }
    }
    if (sockets.length >= targetQuorum && isSocketSubscribed) {
      return true;
    }
    if (futures.isNotEmpty) {
      int openCount = sockets.length;
      final quorumReady = Completer<void>();
      Timer? graceAfterFirst;
      for (final f in futures) {
        f.then((ok) {
          if (ok) {
            openCount++;
            if (openCount >= targetQuorum && !quorumReady.isCompleted) {
              graceAfterFirst?.cancel();
              quorumReady.complete();
            } else if (targetQuorum > 1) {
              // Wait briefly after the 1st relay connects when >1 quorum is requested.
              graceAfterFirst ??= Timer(const Duration(milliseconds: 350), () {
                if (!quorumReady.isCompleted) quorumReady.complete();
              });
            }
          }
        });
      }
      await Future.any([
        Future.wait(futures),
        quorumReady.future,
        Future.delayed(timeout),
      ]);
      graceAfterFirst?.cancel();
    }
    return sockets.isNotEmpty && isSocketSubscribed;
  }

  /// Tears down all sockets (e.g. after Android background resume or network switch)
  /// and establishes fresh WebSocket connections across the relay fleet.
  Future<bool> reconnectAllRelays({
    Duration timeout = const Duration(seconds: 6),
  }) async {
    if (disposed) return false;
    for (final ws in List<WebSocketChannel>.from(sockets.values)) {
      _socketSubIds.remove(ws);
      try {
        await ws.sink.close();
      } catch (_) {}
    }
    sockets.clear();
    _inFlightConnections.clear();
    reconnectingRelays.clear();
    isSocketSubscribed = false;
    _reconnectionScheduler.resetAll();
    lastRelayFrameTime = DateTime.now();
    return connectRelayFleet(timeout: timeout);
  }

  Future<bool> connectRelay(String url) {
    if (disposed) return Future.value(false);
    if (sockets.containsKey(url)) return Future.value(true);
    final existingInFlight = _inFlightConnections[url];
    if (existingInFlight != null) {
      return existingInFlight;
    }

    final future = _connectRelayInternal(url);
    _inFlightConnections[url] = future;
    future.whenComplete(() {
      _inFlightConnections.remove(url);
    });
    return future;
  }

  Future<bool> _connectRelayInternal(String url) async {
    if (disposed) return false;
    final completer = Completer<bool>();
    WebSocketChannel? ws;
    try {
      final targetUrl = formatRelayUrl(url, roomCode);
      ws = WebSocketChannel.connect(Uri.parse(targetUrl));

      bool errored = false;
      void handleFail() {
        final currentSocket = sockets[url];
        final isStaleReplacedSocket =
            ws != null && currentSocket != null && currentSocket != ws;
        if (ws != null) {
          _socketSubIds.remove(ws);
          try {
            ws.sink.close();
          } catch (_) {}
        }
        // If a newer live socket was already placed in sockets[url] (e.g. during
        // network switch reconnect), NEVER delete it or schedule teardown for it.
        if (isStaleReplacedSocket) {
          if (!completer.isCompleted) completer.complete(false);
          return;
        }
        if (ws == null || currentSocket == ws) {
          sockets.remove(url);
        }
        if (sockets.isEmpty) {
          isSocketSubscribed = false;
        }
        if (!completer.isCompleted) completer.complete(false);
        if (!errored) {
          errored = true;
          scheduleReconnect(url);
        }
      }

      ws.ready.timeout(const Duration(milliseconds: 6000)).then((_) {
        if (disposed || errored) {
          try {
            ws?.sink.close();
          } catch (_) {}
          if (ws != null) {
            _socketSubIds.remove(ws);
          }
          sockets.remove(url);
          if (!completer.isCompleted) completer.complete(false);
          return;
        }
        try {
          sockets[url] = ws!;
          _reconnectionScheduler.recordSuccess(url);
          subscribeRelay(ws);
          if (pendingOutboundSignals.isNotEmpty) {
            final toSend = List<String>.from(pendingOutboundSignals);
            pendingOutboundSignals.clear();
            for (final f in toSend) {
              try {
                ws.sink.add(f);
              } catch (_) {}
            }
          }
          onRelayConnected?.call();
          if (!completer.isCompleted) completer.complete(true);
        } catch (_) {
          handleFail();
        }
      }).catchError((_) {
        handleFail();
      });

      ws.stream.listen(
        onRelayFrame,
        onDone: handleFail,
        onError: (_) => handleFail(),
        cancelOnError: true,
      );
      return await completer.future;
    } catch (_) {
      if (ws != null) {
        _socketSubIds.remove(ws);
        try {
          ws.sink.close();
        } catch (_) {}
      }
      sockets.remove(url);
      scheduleReconnect(url);
      return false;
    }
  }

  void subscribeRelay(WebSocketChannel ws) {
    final tags = activeTags;
    final newSubId = 'maglis_${tags.first}';
    final prevSubId = _socketSubIds[ws];
    if (prevSubId != null && prevSubId != newSubId) {
      try {
        ws.sink.add(jsonEncode(['CLOSE', prevSubId]));
      } catch (_) {}
    }
    _socketSubIds[ws] = newSubId;
    lastSubId = newSubId;
    try {
      ws.sink.add(jsonEncode([
        'REQ',
        newSubId,
        {
          'kinds': [20000],
          '#t': tags,
        }
      ]));
      isSocketSubscribed = true;
    } catch (_) {}
  }

  void resubscribeRelays() {
    if (disposed) return;
    for (final ws in List<WebSocketChannel>.from(sockets.values)) {
      try {
        subscribeRelay(ws);
      } catch (_) {}
    }
  }

  void checkSocketSleepState() {
    if (disposed) return;
    if (!isSocketSubscribed && sockets.isNotEmpty) {
      resubscribeRelays();
    }
  }

  void scheduleReconnect(String url) {
    if (disposed) return;

    reconnectingRelays.add(url);
    final scheduled = _reconnectionScheduler.schedule(
      relay: url,
      hasNetworkConnectivity: hasNetworkConnectivity,
      isRelayManaged: () => !disposed && roomRelays.contains(url),
      reconnect: () {
        reconnectingRelays.remove(url);
        if (!disposed && !sockets.containsKey(url)) {
          unawaited(connectRelay(url));
        }
      },
    );
    if (!scheduled) {
      reconnectingRelays.remove(url);
    }
  }

  void startHeartbeat() {
    relayHeartbeatTimer?.cancel();
    relayHeartbeatTimer = Timer.periodic(const Duration(seconds: 18), (_) {
      if (disposed) return;
      final pingTag = 'hb_${DateTime.now().millisecondsSinceEpoch}';
      for (final ws in List<WebSocketChannel>.from(sockets.values)) {
        try {
          ws.sink.add(jsonEncode([
            'REQ',
            pingTag,
            {'limit': 0}
          ]));
          ws.sink.add(jsonEncode(['CLOSE', pingTag]));
        } catch (_) {}
      }
    });
  }

  Future<void> sendSignal(
    String type, {
    String? targetId,
    required Map<String, dynamic> data,
  }) async {
    if (disposed) return;
    final payloadData = Map<String, dynamic>.from(data);
    payloadData['auth'] = MaglisCrypto.admissionToken(roomCode, localPeerId);
    if (isHost()) {
      payloadData['host'] = true;
    }
    if (isOriginalHost?.call() == true) {
      payloadData['origHost'] = true;
      if (hostPubHex != null && hostProofSig != null) {
        payloadData['hostPub'] = hostPubHex;
        payloadData['hostSig'] = hostProofSig;
      }
    }

    final sig = MaglisSignal(
      type: type,
      senderId: localPeerId,
      targetId: targetId,
      data: payloadData,
    );
    final cipher = await MaglisCrypto.encrypt(sig.pack(), roomCode);
    final tags = activeTags;
    final frame = await MaglisCrypto.signNostrEventAsync(
      privHex: privHex,
      pubHex: pubHex,
      tag: tags.first,
      additionalTags: tags.length > 1 ? tags.sublist(1) : null,
      content: cipher,
    );
    if (disposed) return;

    if (sockets.isEmpty) {
      if (!pendingOutboundSignals.contains(frame)) {
        pendingOutboundSignals.add(frame);
        if (pendingOutboundSignals.length > 25) {
          pendingOutboundSignals.removeAt(0);
        }
      }
      unawaited(connectRelayFleet());
      return;
    }
    for (final ws in List<WebSocketChannel>.from(sockets.values)) {
      try {
        ws.sink.add(frame);
      } catch (_) {}
    }

    // Hedge critical handshake/reconnection signals by ensuring >= 2 relays are connected
    final bool isCriticalSignaling = type == 'reconnect_request' ||
        type == 'beacon' ||
        type == 'offer' ||
        type == 'answer' ||
        type == 'ice_batch';

    if (isCriticalSignaling && sockets.length < 2) {
      if (!pendingOutboundSignals.contains(frame)) {
        pendingOutboundSignals.add(frame);
        if (pendingOutboundSignals.length > 25) {
          pendingOutboundSignals.removeAt(0);
        }
      }
      unawaited(connectRelayFleet());
    }
  }

  Future<void> onRelayFrame(dynamic rawFrame) async {
    if (disposed || rawFrame is! String) return;
    lastRelayFrameTime = DateTime.now();
    try {
      final list = jsonDecode(rawFrame);
      if (list is! List || list.length < 3 || list[0] != 'EVENT') return;
      final ev = list[2] as Map<String, dynamic>;
      final id = ev['id'] as String?;
      final content = ev['content'] as String?;
      final createdAt = ev['created_at'] as int?;
      if (id == null || content == null) return;

      final nowSec = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      // Discard stale events older than 15 minutes (aligned with ±15m blinded epoch tolerance)
      if (createdAt != null &&
          (createdAt < (engineStartTime - 900) || createdAt < (nowSec - 900))) {
        return;
      }

      if (seenNostrIds.contains(id)) return;
      seenNostrIds.add(id);
      if (seenNostrIds.length > 400) {
        seenNostrIds.remove(seenNostrIds.first);
      }

      final clear = await MaglisCrypto.decrypt(content, roomCode);
      if (clear == null || disposed) return;

      final sig = MaglisSignal.unpack(clear);
      if (sig.senderId.isEmpty || sig.senderId == localPeerId) return;
      if (sig.targetId != null && sig.targetId != localPeerId) return;

      // Host Admission Shield: Authenticate admission token derived from roomCode + peerId + pepper
      final auth = sig.data['auth'] as String?;
      if (auth == null ||
          !MaglisCrypto.verifyAdmissionToken(roomCode, sig.senderId, auth)) {
        return; // Reject unauthenticated probes
      }

      onSignalReceived(sig);
    } catch (_) {}
  }

  void resetReconnectionScheduler() {
    _reconnectionScheduler.resetAll();
  }

  void updateConnectivity(bool hasConnection) {
    hasNetworkConnectivity = hasConnection;
    if (hasConnection) {
      _reconnectionScheduler.resetAll();
    }
  }

  void dispose() {
    disposed = true;
    _reconnectionScheduler.cancelAll();
    relayHeartbeatTimer?.cancel();
    relayHeartbeatTimer = null;
    for (final ws in List<WebSocketChannel>.from(sockets.values)) {
      try {
        ws.sink.close();
      } catch (_) {}
    }
    sockets.clear();
    _inFlightConnections.clear();
    _socketSubIds.clear();
    reconnectingRelays.clear();
    pendingOutboundSignals.clear();
  }

  // --- Static Presence and Verification Delegations (Noscall Facade Pattern) ---

  static Future<MaglisJoinResult> verifyRoomJoinable(String roomCode) =>
      MaglisRoomDiscovery.verifyRoomJoinable(roomCode);
}