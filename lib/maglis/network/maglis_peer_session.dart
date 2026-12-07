import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import '../maglis_core.dart';
import 'maglis_config_manager.dart';
import 'maglis_media_helper.dart';
import 'maglis_participant.dart';

/// MaglisPeerSession
///
/// Encapsulates WebRTC RTCPeerConnection and dual SCTP DataChannel handling (noscall pattern).
/// Manages peer connections, media tracks, audio playout, ICE trickle queues,
/// and fast binary recitation synchronization.
class MaglisPeerSession {
  final String roomCode;
  final String localPeerId;
  final Future<void> Function(String type,
      {String? targetId, required Map<String, dynamic> data}) sendSignal;
  final MaglisPacket Function() onBuildSnapshot;
  final void Function(String peerId) onNatFailure;
  final void Function(Map<String, RTCIceConnectionState> states)
      onStatesChanged;
  final void Function(MaglisPacket packet) onPacketReceived;
  final void Function(MaglisChatMessage chatMessage)? onChatMessageReceived;
  final void Function(TadarusControlPacket controlPacket)? onTadarusControlReceived;
  final void Function(Map<String, dynamic> syncPayload)? onChatSyncReceived;
  final void Function(String peerId)? onPeerChannelOpened;
  final void Function(String peerId) onPeerClosed;
  final void Function(String peerId)? onPeerLeaveSignal;
  final void Function(List<String> discoveredPeers) onPeerListDiscovered;
  final void Function() checkSocketSleepState;
  final VoidCallback? onVideoStateChanged;

  MaglisPeerSession({
    required this.roomCode,
    required this.localPeerId,
    required this.sendSignal,
    required this.onBuildSnapshot,
    required this.onNatFailure,
    required this.onStatesChanged,
    required this.onPacketReceived,
    this.onChatMessageReceived,
    this.onTadarusControlReceived,
    this.onChatSyncReceived,
    this.onPeerChannelOpened,
    required this.onPeerClosed,
    this.onPeerLeaveSignal,
    required this.onPeerListDiscovered,
    required this.checkSocketSleepState,
    this.onVideoStateChanged,
  }) {
    _startHeartbeatTimer();
  }

  MediaStream? localStream;
  MediaStream? localVideoStream;
  MediaStreamTrack? localVideoTrack;
  RTCVideoRenderer? localVideoRenderer;
  bool isMicMuted = false;
  bool isVideoEnabled = false;
  bool isFrontCamera = true;
  bool disposed = false;
  Timer? _heartbeatTimer;

  final Map<String, RTCPeerConnection> peers = {};
  final Map<String, RTCDataChannel> channels = {};
  final Map<String, List<RTCIceCandidate>> iceQueues = {};
  final Map<String, bool> remoteDescSet = {};
  final Map<String, int> lastSeq = {};
  final Map<String, int> lastSeenSurah = {};
  final Map<String, int> lastSeenAyah = {};
  final Map<String, int> _lastRelayedSeq = {};
  final Map<String, int> _lastRelayedClaimTs = {};
  final Map<String, RTCIceConnectionState> peerStates = {};
  final Map<String, int> lastSeenPeerMs = {};
  final Map<String, int> lastDirectPacketMs = {};
  final Map<String, int> lastOfferSentMs = {};
  final Map<String, int> lastDcRecoveryMs = {};
  final Map<String, int> peerLatency = {};
  final Map<String, List<Map<String, dynamic>>> pendingOutboundCandidates = {};
  final Map<String, Set<String>> sentCandidateKeys = {};
  final Map<String, Timer> iceDebounceTimers = {};
  final Map<String, Timer> iceRestartGraceTimers = {};
  final Map<String, MaglisPeerRecoveryWindow> recoveryWindows = {};
  final Map<String, int> reconnectAttempts = {};
  final Map<String, bool> isRestartInProgress = {};
  final Map<String, bool> answerInFlight = {};
  final Set<String> negotiatingPeers = {};
  final Set<String> departedPeers = {};
  final Map<String, List<MediaStreamTrack>> remoteTracks = {};
  final Map<String, List<MediaStream>> remoteStreams = {};
  final Map<String, RTCVideoRenderer> remoteVideoRenderers = {};
  final Map<String, MediaStream> _remoteVideoStreams = {};
  final Map<String, bool> remoteVideoActive = {};
  final Map<String, RTCRtpSender> _videoSenders = {};
  final Set<String> _mediaRenegotiatePending = {};
  final Map<String, RTCVideoRenderer> _audioRenderers = {};
  final Set<String> peersNeedingCatchup = <String>{};
  final Set<String> renegotiatePending = <String>{};
  final PeerTaskQueue _taskQueue = PeerTaskQueue();
  final List<String> pendingVitalPackets = [];
  final Map<String, List<String>> _peerVitalQueues = {};

  static const int maxDataChannelBufferedAmount = 128 * 1024;
  static const int maxRemotePeers = 3;

  int getPeerLatency(String peerId) => peerLatency[peerId] ?? 0;

  Map<String, MaglisPeerDiagnostics> get peerDiagnostics {
    final map = <String, MaglisPeerDiagnostics>{};
    for (final peerId in List<String>.from(peers.keys)) {
      map[peerId] = MaglisPeerDiagnostics(
        peerId: peerId,
        rttMs: peerLatency[peerId] ?? 0,
        state: peerStates[peerId] ??
            RTCIceConnectionState.RTCIceConnectionStateNew,
        lastSeenMs: lastSeenPeerMs[peerId] ?? 0,
      );
    }
    return map;
  }

  /// Synchronizes audio track playout across all room participants.
  /// All 4 connected peers share conference audio continuously while only the active reciter
  /// broadcasts highlighting and Tajweed data.
  void updateActiveFloor(String? activeReciterId) {
    localStream?.getAudioTracks().forEach((t) {
      t.enabled = !isMicMuted;
      try {
        Helper.setMicrophoneMute(isMicMuted, t);
      } catch (_) {}
    });

    // Keep all remote audio tracks enabled at full volume so all peers share audio
    // without Android/iOS OpenSLES/AVAudioEngine playout stalls.
    for (final entry in List<MapEntry<String, List<MediaStreamTrack>>>.from(
        remoteTracks.entries)) {
      final tracks = entry.value;
      for (final t in List<MediaStreamTrack>.from(tracks)) {
        t.enabled = true;
        try {
          Helper.setVolume(1.0, t);
        } catch (_) {}
      }
    }

    MaglisPlatform.setSpeaker(true);
  }

  void _startHeartbeatTimer() {
    _heartbeatTimer?.cancel();
    _heartbeatTimer = Timer.periodic(const Duration(seconds: 4), (_) {
      if (disposed) return;
      final now = DateTime.now().millisecondsSinceEpoch;

      if (channels.isNotEmpty) {
        final pingJson = jsonEncode({
          't': 4,
          'u': localPeerId,
          'm': now,
        });
        dispatchReliable(pingJson, isVital: false);

        // Periodic full-mesh peer gossip: ensures 3- and 4-peer rooms always
        // converge to a complete mesh even if two peers joined at the exact same millisecond.
        final activePeerIds = peers.keys
            .where((p) => p != localPeerId && !departedPeers.contains(p))
            .toList();
        if (activePeerIds.length >= 2) {
          final gossipJson = jsonEncode({
            't': 98,
            'peers': activePeerIds,
          });
          dispatchReliable(gossipJson, isVital: false);
        }
      }

      // Ghost peer reaping: allow up to 35s for handshakes or slow TURN relays.
      // Preserve connected audio peers by recovering their DataChannel with cooldown instead of dropping the call.
      final stalePeers = <String>[];
      for (final peerId in List<String>.from(peers.keys)) {
        if (recoveryWindows[peerId]?.active == true) continue;
        final lastSeen = lastSeenPeerMs[peerId];
        if (lastSeen != null && lastSeen > 0 && (now - lastSeen) > 35000) {
          final state = peerStates[peerId];
          final isConnected = state ==
                  RTCIceConnectionState.RTCIceConnectionStateConnected ||
              state == RTCIceConnectionState.RTCIceConnectionStateCompleted;
          if (isConnected) {
            final dc = channels[peerId];
            final lastDirect = lastDirectPacketMs[peerId] ?? 0;
            if (dc == null ||
                dc.state != RTCDataChannelState.RTCDataChannelOpen ||
                (now - lastDirect) > 30000) {
              unawaited(recoverDataChannel(peerId));
            }
          } else {
            stalePeers.add(peerId);
          }
        }
      }

      for (final peerId in stalePeers) {
        peerStates.remove(peerId);
        onPeerClosed(peerId);
        unawaited(cleanupPeer(peerId));
      }
    });
  }

  Future<T> runPeerExclusive<T>(String peerId, Future<T> Function() block) {
    if (disposed) return Future.error(StateError('MaglisPeerSession disposed'));
    return _taskQueue.run(peerId, block);
  }

  void queueOutboundIce(String remoteId, Map<String, dynamic> candMap) {
    if (departedPeers.contains(remoteId)) return;
    final candStr = candMap['candidate'] as String?;
    if (candStr != null) {
      final sent = sentCandidateKeys.putIfAbsent(remoteId, () => <String>{});
      if (!sent.add(candStr)) {
        return; // Eliminate duplicate candidate dispatch over Nostr signaling
      }
    }
    pendingOutboundCandidates.putIfAbsent(remoteId, () => []).add(candMap);
    if (iceDebounceTimers[remoteId]?.isActive ?? false) return;
    iceDebounceTimers[remoteId] = Timer(const Duration(milliseconds: 80), () {
      final list = pendingOutboundCandidates.remove(remoteId);
      if (list != null &&
          list.isNotEmpty &&
          !disposed &&
          !departedPeers.contains(remoteId)) {
        sendSignal('ice_batch', targetId: remoteId, data: {'candidates': list});
      }
    });
  }

  Future<void> initiatePeerConnection(String remoteId) {
    if (departedPeers.contains(remoteId)) return Future.value();
    return runPeerExclusive(
        remoteId, () => initiatePeerConnectionInternal(remoteId));
  }

  Future<void> initiatePeerConnectionInternal(String remoteId) async {
    if (departedPeers.contains(remoteId) ||
        peers.containsKey(remoteId) ||
        negotiatingPeers.contains(remoteId)) {
      return;
    }
    negotiatingPeers.add(remoteId);
    try {
      final pc = await createPeerInternal(remoteId);
      final dc = await pc.createDataChannel(
        'maglis_data',
        RTCDataChannelInit()
          ..ordered = true
          ..binaryType = 'binary',
      );
      bindDataChannel(remoteId, dc);

      final offer = await pc.createOffer(const {
        'mandatory': {
          'OfferToReceiveAudio': true,
          'OfferToReceiveVideo': false
        },
        'optional': []
      });
      final mungedSdp = MaglisMediaHelper.mungeOpusSdp(offer.sdp ?? '');
      await pc.setLocalDescription(
        RTCSessionDescription(mungedSdp, offer.type),
      );
      lastOfferSentMs[remoteId] = DateTime.now().millisecondsSinceEpoch;
      await sendSignal('offer', targetId: remoteId, data: {'sdp': mungedSdp});
    } catch (e) {
      debugPrint('[MaglisPeerSession] initiatePeerConnection error: $e');
      await cleanupPeerInternal(remoteId);
    } finally {
      negotiatingPeers.remove(remoteId);
    }
  }

  Future<RTCPeerConnection> createPeerInternal(String remoteId) async {
    if (peers.containsKey(remoteId)) {
      await cleanupPeerInternal(remoteId, isReconnecting: true);
      await Future.delayed(const Duration(milliseconds: 150));
    }
    final pc = await createPeerConnection(MaglisConfigManager.rtcConfig);
    peers[remoteId] = pc;
    remoteDescSet[remoteId] = false;
    iceQueues.putIfAbsent(remoteId, () => []);

    // Ensure local stream is active before adding to peer (bounded so missing mic never stalls handshake)
    if (localStream == null || localStream!.getAudioTracks().isEmpty) {
      localStream = await MaglisMediaHelper.acquireLocalAudioStream(
        primaryTimeout: const Duration(milliseconds: 1200),
        fallbackTimeout: const Duration(milliseconds: 800),
      );
    }

    // Add local mic audio track
    if (localStream != null) {
      for (final track in localStream!.getAudioTracks()) {
        track.enabled = !isMicMuted;
        try {
          Helper.setMicrophoneMute(isMicMuted, track);
        } catch (_) {}
        try {
          final senders = await pc.getSenders();
          if (!senders.any((s) => s.track?.kind == 'audio')) {
            await pc.addTrack(track, localStream!);
          }
        } catch (e) {
          debugPrint('[MaglisPeerSession] addTrack error: $e');
        }
      }
    }

    // Add local opt-in video track when camera is currently enabled
    if (isVideoEnabled &&
        localVideoStream != null &&
        localVideoTrack != null) {
      try {
        localVideoTrack!.enabled = true;
        final senders = await pc.getSenders();
        if (!senders.any((s) => s.track?.kind == 'video')) {
          final sender = await pc.addTrack(localVideoTrack!, localVideoStream!);
          _videoSenders[remoteId] = sender;
        }
      } catch (e) {
        debugPrint('[MaglisPeerSession] addTrack video error: $e');
      }
    }

    pc.onIceCandidate = (RTCIceCandidate c) {
      if (disposed ||
          peers[remoteId] != pc ||
          departedPeers.contains(remoteId)) {
        return;
      }
      final str = c.candidate;
      if (!MaglisMediaHelper.isValidCandidate(str)) return;
      queueOutboundIce(remoteId, {
        'candidate': str,
        'sdpMid': c.sdpMid,
        'sdpMLineIndex': c.sdpMLineIndex,
      });
    };

    void startRecoveryForPeer() {
      if (disposed ||
          peers[remoteId] != pc ||
          departedPeers.contains(remoteId)) {
        return;
      }
      if (isRestartInProgress[remoteId] == true) {
        Future.delayed(const Duration(milliseconds: 2600), () {
          if (!disposed &&
              peers[remoteId] == pc &&
              !departedPeers.contains(remoteId) &&
              !(recoveryWindows[remoteId]?.active ?? false) &&
              (peerStates[remoteId] ==
                      RTCIceConnectionState.RTCIceConnectionStateFailed ||
                  peerStates[remoteId] ==
                      RTCIceConnectionState.RTCIceConnectionStateDisconnected)) {
            startRecoveryForPeer();
          }
        });
        return;
      }

      // Bounded 35s recovery window with paced retries (2s, 7s, 15s, 24s)
      final window = recoveryWindows.putIfAbsent(
        remoteId,
        () => MaglisPeerRecoveryWindow(),
      );

      window.start(
        onTimeout: () {
          if (!disposed &&
              peers[remoteId] == pc &&
              (peerStates[remoteId] ==
                      RTCIceConnectionState.RTCIceConnectionStateFailed ||
                  peerStates[remoteId] ==
                      RTCIceConnectionState
                          .RTCIceConnectionStateDisconnected)) {
            onNatFailure(remoteId);
            lastSeenPeerMs[remoteId] = 0;
            peerStates.remove(remoteId);
            onPeerClosed(remoteId);
            unawaited(cleanupPeer(remoteId));
            checkSocketSleepState();
          }
        },
        onRetry: () {
          if (!disposed &&
              peers[remoteId] == pc &&
              (peerStates[remoteId] ==
                      RTCIceConnectionState.RTCIceConnectionStateFailed ||
                  peerStates[remoteId] ==
                      RTCIceConnectionState
                          .RTCIceConnectionStateDisconnected)) {
            final attempts = (reconnectAttempts[remoteId] ?? 0) + 1;
            reconnectAttempts[remoteId] = attempts;
            final isInitiator = localPeerId.compareTo(remoteId) < 0;
            if (isInitiator) {
              triggerIceRestart(remoteId);
            } else {
              sendSignal('reconnect_request',
                  targetId: remoteId, data: {'iceRestart': true});
            }
          }
        },
      );
    }

    const iceHandler = CallingIceStateHandler();
    pc.onIceConnectionState = (RTCIceConnectionState state) {
      if (disposed ||
          peers[remoteId] != pc ||
          departedPeers.contains(remoteId)) {
        return;
      }
      peerStates[remoteId] = state;
      onStatesChanged(Map.unmodifiable(peerStates));

      iceHandler.handle(
        state,
        onConnected: () {
          reconnectAttempts.remove(remoteId);
          isRestartInProgress[remoteId] = false;
          recoveryWindows.remove(remoteId)?.cancel();
          iceRestartGraceTimers[remoteId]?.cancel();
          iceRestartGraceTimers.remove(remoteId);
          checkSocketSleepState();
          MaglisPlatform.setSpeaker(true);
        },
        onHangup: () {
          checkSocketSleepState();
          startRecoveryForPeer();
        },
      );
    };

    pc.onConnectionState = (RTCPeerConnectionState state) {
      if (disposed ||
          peers[remoteId] != pc ||
          departedPeers.contains(remoteId)) {
        return;
      }
      if (state == RTCPeerConnectionState.RTCPeerConnectionStateConnected) {
        peerStates[remoteId] =
            RTCIceConnectionState.RTCIceConnectionStateConnected;
        if (!disposed) {
          onStatesChanged(Map.unmodifiable(Map.from(peerStates)));
        }
      } else if (state == RTCPeerConnectionState.RTCPeerConnectionStateClosed) {
        lastSeenPeerMs[remoteId] = 0;
        peerStates.remove(remoteId);
        onPeerClosed(remoteId);
        unawaited(cleanupPeer(remoteId));
      } else if (state == RTCPeerConnectionState.RTCPeerConnectionStateFailed) {
        checkSocketSleepState();
        peerStates[remoteId] =
            RTCIceConnectionState.RTCIceConnectionStateFailed;
        startRecoveryForPeer();
      }
    };

    // Route incoming audio stream to hardware speakerphone at full volume (noscall stream preservation pattern)
    pc.onTrack = (RTCTrackEvent ev) async {
      if (disposed ||
          peers[remoteId] != pc ||
          departedPeers.contains(remoteId)) {
        return;
      }
      if (ev.track.kind == 'audio') {
        ev.track.enabled = true;
        if (ev.streams.isNotEmpty) {
          final streamList = remoteStreams.putIfAbsent(remoteId, () => []);
          for (final s in ev.streams) {
            if (!streamList.any((existing) => existing.id == s.id)) {
              streamList.add(s);
            }
          }
          if (kIsWeb) {
            _attachWebAudioRenderer(remoteId, ev.streams.first);
          }
        } else if (kIsWeb) {
          final existing = remoteStreams[remoteId];
          if (existing != null && existing.isNotEmpty) {
            _attachWebAudioRenderer(remoteId, existing.first);
          } else {
            try {
              final wrapped =
                  await createLocalMediaStream('remote_$remoteId');
              await wrapped.addTrack(ev.track);
              if (disposed ||
                  peers[remoteId] != pc ||
                  departedPeers.contains(remoteId)) {
                await wrapped.dispose();
                return;
              }
              remoteStreams.putIfAbsent(remoteId, () => []).add(wrapped);
              _attachWebAudioRenderer(remoteId, wrapped);
            } catch (_) {}
          }
        }
        final list = remoteTracks.putIfAbsent(remoteId, () => []);
        if (!list.any((t) => t.id == ev.track.id)) {
          list.add(ev.track);
        }
        try {
          Helper.setVolume(1.0, ev.track);
        } catch (_) {}
        if (peerStates[remoteId] !=
            RTCIceConnectionState.RTCIceConnectionStateConnected) {
          peerStates[remoteId] =
              RTCIceConnectionState.RTCIceConnectionStateConnected;
          if (!disposed) {
            onStatesChanged(Map.unmodifiable(Map.from(peerStates)));
          }
        }
        MaglisPlatform.setSpeaker(true);
      } else if (ev.track.kind == 'video') {
        unawaited(_handleRemoteVideoTrack(remoteId, pc, ev));
      }
    };

    pc.onDataChannel = (RTCDataChannel dc) {
      if (disposed ||
          peers[remoteId] != pc ||
          departedPeers.contains(remoteId)) {
        return;
      }
      bindDataChannel(remoteId, dc);
    };

    return pc;
  }

  Future<void> triggerIceRestart(String remoteId) {
    if (departedPeers.contains(remoteId)) return Future.value();
    return runPeerExclusive(
        remoteId, () => triggerIceRestartInternal(remoteId));
  }

  Future<void> triggerIceRestartInternal(String remoteId) async {
    final pc = peers[remoteId];
    if (pc == null || disposed || departedPeers.contains(remoteId)) return;
    if (isRestartInProgress[remoteId] == true) return;
    isRestartInProgress[remoteId] = true;
    sentCandidateKeys[remoteId]?.clear();
    try {
      final curSigState = await pc.getSignalingState() ?? pc.signalingState;
      if (curSigState != RTCSignalingState.RTCSignalingStateStable) {
        renegotiatePending.add(remoteId);
        return;
      }
      renegotiatePending.remove(remoteId);
      final isInitiator = localPeerId.compareTo(remoteId) < 0;
      if (isInitiator) {
        if (channels[remoteId] == null ||
            channels[remoteId]!.state !=
                RTCDataChannelState.RTCDataChannelOpen) {
          try {
            final dc = await pc.createDataChannel(
              'maglis_data',
              RTCDataChannelInit()
                ..ordered = true
                ..binaryType = 'binary',
            );
            bindDataChannel(remoteId, dc);
          } catch (_) {}
        }
        try {
          await pc.restartIce();
        } catch (_) {}
        final offer = await pc.createOffer(
          kIsWeb
              ? const {
                  'iceRestart': true,
                  'offerToReceiveAudio': true,
                  'offerToReceiveVideo': false,
                }
              : const {
                  'mandatory': {
                    'OfferToReceiveAudio': true,
                    'OfferToReceiveVideo': false,
                  },
                  'optional': [
                    {'iceRestart': true},
                  ],
                },
        );
        final mungedSdp = MaglisMediaHelper.mungeOpusSdp(offer.sdp ?? '');
        await pc.setLocalDescription(
          RTCSessionDescription(mungedSdp, offer.type),
        );
        lastOfferSentMs[remoteId] = DateTime.now().millisecondsSinceEpoch;
        remoteDescSet[remoteId] = false;
        await sendSignal('offer', targetId: remoteId, data: {
          'sdp': mungedSdp,
          'iceRestart': true,
        });
      } else {
        // Non-initiator requests the designated offerer to restart ICE (noscall pattern)
        await sendSignal('reconnect_request',
            targetId: remoteId, data: {'iceRestart': true});
      }
    } catch (e) {
      debugPrint('[MaglisPeerSession] restartIce error: $e');
      await cleanupPeerInternal(remoteId);
      await sendSignal('beacon', targetId: remoteId, data: const {});
    } finally {
      iceRestartGraceTimers[remoteId]?.cancel();
      iceRestartGraceTimers[remoteId] =
          Timer(const Duration(milliseconds: 2500), () {
        isRestartInProgress[remoteId] = false;
        iceRestartGraceTimers.remove(remoteId);
      });
    }
  }

  Future<void> recoverDataChannel(String remoteId) {
    if (departedPeers.contains(remoteId)) return Future.value();
    return runPeerExclusive(
        remoteId, () => recoverDataChannelInternal(remoteId));
  }

  Future<void> recoverDataChannelInternal(String remoteId) async {
    if (disposed ||
        departedPeers.contains(remoteId) ||
        !peers.containsKey(remoteId)) {
      return;
    }
    final pc = peers[remoteId];
    if (pc == null) return;

    final now = DateTime.now().millisecondsSinceEpoch;
    final lastAttempt = lastDcRecoveryMs[remoteId] ?? 0;
    if ((now - lastAttempt) < 15000) {
      return; // Prevent rapid SCTP renegotiation storms while peer is momentarily idle
    }
    lastDcRecoveryMs[remoteId] = now;

    final isInitiator = localPeerId.compareTo(remoteId) < 0;
    if (isInitiator) {
      if (negotiatingPeers.contains(remoteId)) {
        renegotiatePending.add(remoteId);
        return;
      }
      negotiatingPeers.add(remoteId);
      try {
        final curDc = channels[remoteId];
        final bool isDcOk = curDc != null &&
            curDc.state == RTCDataChannelState.RTCDataChannelOpen;

        if (isDcOk) return;

        final curSigState = await pc.getSignalingState() ?? pc.signalingState;
        if (curSigState != RTCSignalingState.RTCSignalingStateStable) {
          renegotiatePending.add(remoteId);
          return;
        }

        // Detach stale callbacks on any defunct DataChannel before replacing it
        if (curDc != null) {
          curDc.onDataChannelState = null;
          curDc.onMessage = null;
          curDc.onBufferedAmountLow = null;
        }

        final dc = await pc.createDataChannel(
          'maglis_data',
          RTCDataChannelInit()
            ..ordered = true
            ..binaryType = 'binary',
        );
        bindDataChannel(remoteId, dc);

        final offer = await pc.createOffer(const {
          'mandatory': {
            'OfferToReceiveAudio': true,
            'OfferToReceiveVideo': false
          },
          'optional': []
        });
        final mungedSdp = MaglisMediaHelper.mungeOpusSdp(offer.sdp ?? '');
        await pc.setLocalDescription(
          RTCSessionDescription(mungedSdp, offer.type),
        );
        lastOfferSentMs[remoteId] = DateTime.now().millisecondsSinceEpoch;
        await sendSignal('offer', targetId: remoteId, data: {
          'sdp': mungedSdp,
          'dcRecovery': true,
        });
      } catch (e) {
        debugPrint('[MaglisPeerSession] recoverDataChannel error: $e');
      } finally {
        negotiatingPeers.remove(remoteId);
      }
    } else {
      final curDc = channels[remoteId];
      if (curDc != null &&
          curDc.state == RTCDataChannelState.RTCDataChannelOpen) {
        return;
      }
      sendSignal('reconnect_request',
          targetId: remoteId, data: {'reason': 'dc_recovery'});
    }
  }

  Future<void> flushIceQueue(String remoteId) async {
    final pc = peers[remoteId];
    final queue = iceQueues[remoteId];
    if (pc == null || queue == null) return;
    for (final c in List<RTCIceCandidate>.from(queue)) {
      try {
        await pc.addCandidate(c);
      } catch (_) {}
    }
    queue.clear();
  }

  void bindDataChannel(String remoteId, RTCDataChannel dc) {
    final prevDc = channels[remoteId];
    if (prevDc != null && prevDc != dc) {
      prevDc.onDataChannelState = null;
      prevDc.onMessage = null;
      prevDc.onBufferedAmountLow = null;
    }
    channels[remoteId] = dc;
    try {
      dc.bufferedAmountLowThreshold = 64 * 1024;
    } catch (_) {}
    dc.onBufferedAmountLow = (_) {
      if (!disposed && channels[remoteId] == dc) {
        final peerQueue = _peerVitalQueues.remove(remoteId);
        if (peerQueue != null && peerQueue.isNotEmpty) {
          for (final vital in peerQueue) {
            try {
              dc.send(RTCDataChannelMessage(vital));
            } catch (_) {}
          }
        }
        if (pendingVitalPackets.isNotEmpty) {
          final toSend = List<String>.from(pendingVitalPackets);
          pendingVitalPackets.clear();
          for (final vital in toSend) {
            try {
              dc.send(RTCDataChannelMessage(vital));
            } catch (_) {}
          }
        }
        if (peersNeedingCatchup.remove(remoteId)) {
          try {
            dc.send(RTCDataChannelMessage(onBuildSnapshot().pack()));
          } catch (_) {}
        }
      }
    };

    void sendGossipList() {
      final activeOthers = peers.keys
          .where((p) =>
              p != remoteId && p != localPeerId && !departedPeers.contains(p))
          .toList();
      if (activeOthers.isNotEmpty) {
        try {
          dc.send(RTCDataChannelMessage(jsonEncode({
            't': 98,
            'peers': activeOthers,
          })));
        } catch (_) {}
      }
      for (final existingPeerId in activeOthers) {
        final existingDc = channels[existingPeerId];
        if (existingDc != null &&
            existingDc.state == RTCDataChannelState.RTCDataChannelOpen) {
          try {
            existingDc.send(RTCDataChannelMessage(jsonEncode({
              't': 98,
              'peers': [remoteId],
            })));
          } catch (_) {}
        }
      }
    }

    void onChannelOpen() {
      if (disposed ||
          channels[remoteId] != dc ||
          departedPeers.contains(remoteId)) {
        return;
      }
      lastSeenPeerMs[remoteId] = DateTime.now().millisecondsSinceEpoch;
      peerStates[remoteId] =
          RTCIceConnectionState.RTCIceConnectionStateConnected;
      if (!disposed) {
        onStatesChanged(Map.unmodifiable(Map.from(peerStates)));
      }
      checkSocketSleepState();

      try {
        dc.send(RTCDataChannelMessage(onBuildSnapshot().pack()));
      } catch (_) {}

      onPeerChannelOpened?.call(remoteId);
      sendGossipList();

      // Hedged 350ms follow-up snapshot + peer gossip guarantees state and mesh synchronization
      // even if initial frame was sent before remote listener binding or concurrent peer negotiation completed.
      Future.delayed(const Duration(milliseconds: 350), () {
        if (!disposed &&
            channels[remoteId] == dc &&
            dc.state == RTCDataChannelState.RTCDataChannelOpen) {
          try {
            dc.send(RTCDataChannelMessage(onBuildSnapshot().pack()));
          } catch (_) {}
          sendGossipList();
        }
      });

      final peerQueue = _peerVitalQueues.remove(remoteId);
      if (peerQueue != null && peerQueue.isNotEmpty) {
        for (final vital in peerQueue) {
          try {
            dc.send(RTCDataChannelMessage(vital));
          } catch (_) {}
        }
      }
      if (pendingVitalPackets.isNotEmpty) {
        final toSend = List<String>.from(pendingVitalPackets);
        pendingVitalPackets.clear();
        for (final otherPeer in peers.keys) {
          if (otherPeer != remoteId) {
            for (final v in toSend) {
              _queuePeerVitalPacket(otherPeer, v);
            }
          }
        }
        for (final vital in toSend) {
          try {
            dc.send(RTCDataChannelMessage(vital));
          } catch (_) {}
        }
      }
    }

    // Attach dc.onMessage FIRST before inspecting dc.state or triggering onChannelOpen
    dc.onMessage = (RTCDataChannelMessage msg) {
      if (disposed || departedPeers.contains(remoteId)) return;
      final nowMs = DateTime.now().millisecondsSinceEpoch;
      lastSeenPeerMs[remoteId] = nowMs;
      lastDirectPacketMs[remoteId] = nowMs;
      if (peerStates[remoteId] !=
          RTCIceConnectionState.RTCIceConnectionStateConnected) {
        peerStates[remoteId] =
            RTCIceConnectionState.RTCIceConnectionStateConnected;
        if (!disposed) {
          onStatesChanged(Map.unmodifiable(Map.from(peerStates)));
        }
      }
      if (msg.isBinary) {
        final pkt = MaglisPacket.unpackBinary(msg.binary);
        if (pkt != null) {
          handleIncomingPacket(pkt, fromDirectDataChannel: true);
        }
        return;
      }
      if (msg.text.isEmpty) return;
      handleIncomingPacketString(msg.text, directPeerId: remoteId);
    };

    dc.onDataChannelState = (RTCDataChannelState state) {
      if (disposed || channels[remoteId] != dc) return;
      if (state == RTCDataChannelState.RTCDataChannelOpen) {
        onChannelOpen();
      } else if (state == RTCDataChannelState.RTCDataChannelClosed) {
        channels.remove(remoteId);
        if (!disposed &&
            !departedPeers.contains(remoteId) &&
            peers.containsKey(remoteId)) {
          final peerState = peerStates[remoteId];
          final isConnected = peerState ==
                  RTCIceConnectionState.RTCIceConnectionStateConnected ||
              peerState == RTCIceConnectionState.RTCIceConnectionStateCompleted;
          if (isConnected) {
            unawaited(recoverDataChannel(remoteId));
          }
        }
      }
    };

    if (dc.state == RTCDataChannelState.RTCDataChannelOpen) {
      onChannelOpen();
    }
  }

  void handleIncomingPacketString(String raw, {String? directPeerId}) {
    if (raw.isEmpty) return;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        final dynamic wireType = decoded['t'];
        final dynamic strType = decoded['type'];
        if (wireType == 99 || strType == 'leave') {
          final u = decoded['u'] as String?;
          if (u != null && u.isNotEmpty && u != localPeerId) {
            departedPeers.add(u);
            peerStates.remove(u);
            onPeerLeaveSignal?.call(u);
            onPeerClosed(u);
            unawaited(cleanupPeer(u));
          }
          return;
        }

        if (wireType == 98 || strType == 'peer_list') {
          final peersList = decoded['peers'] as List<dynamic>?;
          if (peersList != null) {
            final list = peersList
                .map((e) => e.toString())
                .where((id) => !departedPeers.contains(id))
                .toList();
            if (list.isNotEmpty) {
              onPeerListDiscovered(list);
            }
          }
          return;
        }

        if (wireType == 97 || strType == 'chat') {
          final u = decoded['u'] as String?;
          if (u != null && u.isNotEmpty && u != localPeerId) {
            final chatMsg = MaglisChatMessage.fromJson(decoded);
            onChatMessageReceived?.call(chatMsg);
            _relayChatToOtherPeers(raw, senderId: u);
          }
          return;
        }

        if (wireType == 96 || strType == 'tadarus_control') {
          final u = decoded['u'] as String?;
          if (u != null && u.isNotEmpty && u != localPeerId) {
            final ctrlPkt = TadarusControlPacket.fromJson(decoded);
            onTadarusControlReceived?.call(ctrlPkt);
            _relayChatToOtherPeers(raw, senderId: u);
          }
          return;
        }

        if (wireType == 95 || strType == 'chat_sync') {
          final u = decoded['u'] as String?;
          if (u != null && u.isNotEmpty && u != localPeerId) {
            onChatSyncReceived?.call(decoded);
          }
          return;
        }
      }

      final pkt = MaglisPacket.unpack(raw);
      final isDirect = directPeerId != null && pkt.senderId == directPeerId;
      handleIncomingPacket(pkt, fromDirectDataChannel: isDirect);
    } catch (_) {}
  }

  void _relayChatToOtherPeers(String raw, {required String senderId}) {
    if (disposed || channels.length < 2) return;
    final msg = RTCDataChannelMessage(raw);
    for (final entry in List<MapEntry<String, RTCDataChannel>>.from(channels.entries)) {
      final targetId = entry.key;
      if (targetId == senderId || targetId == localPeerId || departedPeers.contains(targetId)) {
        continue;
      }
      final dc = entry.value;
      if (dc.state == RTCDataChannelState.RTCDataChannelOpen) {
        try {
          dc.send(msg);
        } catch (_) {}
      }
    }
  }

  void _relayPacketToOtherPeers(MaglisPacket pkt) {
    if (disposed || channels.length < 2) return;
    if (pkt.senderId.isEmpty || pkt.senderId == localPeerId) return;

    if (pkt.type == MaglisPacketType.floorClaim) {
      if (pkt.ts > 0 && _lastRelayedClaimTs[pkt.senderId] == pkt.ts) return;
      _lastRelayedClaimTs[pkt.senderId] = pkt.ts;
    } else if (pkt.type == MaglisPacketType.floorRelease ||
        pkt.type == MaglisPacketType.recitationUpdate) {
      final prevRelayed = _lastRelayedSeq[pkt.senderId] ?? -1;
      if (pkt.seq <= prevRelayed && (prevRelayed - pkt.seq) < 50000) return;
      _lastRelayedSeq[pkt.senderId] = pkt.seq;
    } else {
      return;
    }

    final msg = RTCDataChannelMessage.fromBinary(pkt.packBinary());
    for (final entry
        in List<MapEntry<String, RTCDataChannel>>.from(channels.entries)) {
      final targetId = entry.key;
      if (targetId == pkt.senderId ||
          targetId == localPeerId ||
          departedPeers.contains(targetId)) {
        continue;
      }
      final dc = entry.value;
      if (dc.state == RTCDataChannelState.RTCDataChannelOpen) {
        final buf = dc.bufferedAmount ?? 0;
        if (buf <= maxDataChannelBufferedAmount) {
          try {
            dc.send(msg);
          } catch (_) {}
        }
      }
    }
  }

  void handleIncomingPacket(
    MaglisPacket pkt, {
    bool fromDirectDataChannel = false,
  }) {
    try {
      if (pkt.senderId.isEmpty || departedPeers.contains(pkt.senderId)) return;
      if (fromDirectDataChannel && pkt.senderId != localPeerId) {
        final nowMs = DateTime.now().millisecondsSinceEpoch;
        lastSeenPeerMs[pkt.senderId] = nowMs;
        lastDirectPacketMs[pkt.senderId] = nowMs;
        if (peers.containsKey(pkt.senderId) &&
            peerStates[pkt.senderId] !=
                RTCIceConnectionState.RTCIceConnectionStateConnected) {
          peerStates[pkt.senderId] =
              RTCIceConnectionState.RTCIceConnectionStateConnected;
          if (!disposed) {
            onStatesChanged(Map.unmodifiable(Map.from(peerStates)));
          }
        }
      }

      if (pkt.type == MaglisPacketType.ping) {
        final pongJson = jsonEncode({
          't': 5,
          'u': localPeerId,
          'm': pkt.ts,
        });
        final targetDc = channels[pkt.senderId];
        if (targetDc != null &&
            targetDc.state == RTCDataChannelState.RTCDataChannelOpen) {
          final buf = targetDc.bufferedAmount ?? 0;
          if (buf <= maxDataChannelBufferedAmount) {
            try {
              targetDc.send(RTCDataChannelMessage(pongJson));
            } catch (_) {}
          }
        } else {
          dispatchReliable(pongJson, isVital: false);
        }
        onPacketReceived(pkt);
        return;
      }
      if (pkt.type == MaglisPacketType.pong) {
        final now = DateTime.now().millisecondsSinceEpoch;
        final rtt = (now - pkt.ts).clamp(0, 10000);
        peerLatency[pkt.senderId] = rtt;
        onPacketReceived(pkt);
        return;
      }

      final prev = lastSeq[pkt.senderId] ?? -1;
      if ((pkt.type == MaglisPacketType.floorClaim ||
              pkt.type == MaglisPacketType.snapshot) &&
          (prev - pkt.seq) > 50000) {
        lastSeq.remove(pkt.senderId);
      }

      final curPrev = lastSeq[pkt.senderId] ?? -1;
      final lastS = lastSeenSurah[pkt.senderId] ?? -1;
      final lastA = lastSeenAyah[pkt.senderId] ?? -1;
      final bool isForwardVerseChange =
          pkt.type == MaglisPacketType.recitationUpdate &&
              (pkt.surah != lastS || pkt.ayah != lastA) &&
              pkt.seq != curPrev;

      if (pkt.type == MaglisPacketType.recitationUpdate &&
          !isForwardVerseChange &&
          pkt.seq <= curPrev &&
          (curPrev - pkt.seq) < 50000) {
        return;
      }
      if (pkt.seq > curPrev ||
          pkt.type == MaglisPacketType.floorClaim ||
          pkt.type == MaglisPacketType.snapshot) {
        lastSeq[pkt.senderId] = pkt.seq;
      }
      lastSeenSurah[pkt.senderId] = pkt.surah;
      lastSeenAyah[pkt.senderId] = pkt.ayah;

      // 1-hop deduplicated mesh relay: ensures peers whose direct P2P link is still
      // negotiating (or behind Symmetric NAT) still receive floor claims and highlights immediately.
      _relayPacketToOtherPeers(pkt);

      onPacketReceived(pkt);
    } catch (_) {}
  }

  void dispatchReliable(String raw, {bool isVital = true}) {
    final msg = RTCDataChannelMessage(raw);
    bool anyChannelOpen = false;

    for (final entry
        in List<MapEntry<String, RTCDataChannel>>.from(channels.entries)) {
      final dc = entry.value;
      if (dc.state == RTCDataChannelState.RTCDataChannelOpen) {
        anyChannelOpen = true;
        final buf = dc.bufferedAmount ?? 0;
        if (buf <= maxDataChannelBufferedAmount) {
          try {
            dc.send(msg);
          } catch (_) {}
        } else if (isVital) {
          _queuePeerVitalPacket(entry.key, raw);
        }
      } else if (isVital) {
        _queuePeerVitalPacket(entry.key, raw);
      }
    }

    if (!anyChannelOpen && isVital) {
      queueVitalPacket(raw);
    }
  }

  void _queuePeerVitalPacket(String peerId, String raw) {
    final list = _peerVitalQueues.putIfAbsent(peerId, () => <String>[]);
    if (!list.contains(raw)) {
      list.add(raw);
      if (list.length > 30) {
        list.removeAt(0);
      }
    }
  }

  void queueVitalPacket(String raw) {
    if (!pendingVitalPackets.contains(raw)) {
      pendingVitalPackets.add(raw);
      if (pendingVitalPackets.length > 30) {
        pendingVitalPackets.removeAt(0);
      }
    }
  }

  void dispatchReliableBinary(Uint8List bytes, {String? vitalFallbackJson}) {
    final msg = RTCDataChannelMessage.fromBinary(bytes);
    bool anyChannelOpen = false;

    for (final entry
        in List<MapEntry<String, RTCDataChannel>>.from(channels.entries)) {
      final dc = entry.value;
      if (dc.state == RTCDataChannelState.RTCDataChannelOpen) {
        anyChannelOpen = true;
        final buf = dc.bufferedAmount ?? 0;
        if (buf <= maxDataChannelBufferedAmount) {
          try {
            dc.send(msg);
          } catch (_) {}
        } else {
          peersNeedingCatchup.add(entry.key);
          if (vitalFallbackJson != null) {
            _queuePeerVitalPacket(entry.key, vitalFallbackJson);
          }
        }
      } else if (vitalFallbackJson != null) {
        _queuePeerVitalPacket(entry.key, vitalFallbackJson);
      }
    }

    if (!anyChannelOpen && vitalFallbackJson != null) {
      queueVitalPacket(vitalFallbackJson);
    }
  }

  void dispatchRaw(String raw, {bool? isVital}) {
    dispatchReliable(raw, isVital: isVital ?? true);
  }

  void sendDirectRaw(String peerId, String raw) {
    if (disposed || departedPeers.contains(peerId)) return;
    final dc = channels[peerId];
    if (dc != null && dc.state == RTCDataChannelState.RTCDataChannelOpen) {
      try {
        dc.send(RTCDataChannelMessage(raw));
        return;
      } catch (_) {}
    }
    _queuePeerVitalPacket(peerId, raw);
  }

  Future<void> handleOffer(
    String remoteId,
    String sdp, {
    bool isIceRestart = false,
    bool isDataChannelRecovery = false,
    bool isMediaRenegotiation = false,
  }) async {
    if (departedPeers.contains(remoteId)) return;
    return runPeerExclusive(remoteId, () async {
      if (departedPeers.contains(remoteId)) return;
      if (!peers.containsKey(remoteId) && peers.length >= maxRemotePeers) {
        return;
      }

      final isInitiator = localPeerId.compareTo(remoteId) < 0;
      final bool isRenegotiation =
          isIceRestart || isDataChannelRecovery || isMediaRenegotiation;

      if (isInitiator && !isRenegotiation && peers.containsKey(remoteId)) {
        return;
      }

      final existingOfferPc = peers[remoteId];
      final existingOfferState = peerStates[remoteId];
      if (existingOfferPc != null && !isRenegotiation) {
        // When a remote designated offerer (!isInitiator) sends a brand-new initial
        // offer (e.g. after tearing down and reconnecting), never let a zombie local PC
        // reject it — tear down the old PC cleanly and accept the fresh offer.
        final lastDirectAge = DateTime.now().millisecondsSinceEpoch -
            (lastDirectPacketMs[remoteId] ?? 0);
        final isZombieRemoteRestart = !isInitiator ||
            existingOfferState ==
                RTCIceConnectionState.RTCIceConnectionStateDisconnected ||
            existingOfferState ==
                RTCIceConnectionState.RTCIceConnectionStateFailed ||
            existingOfferState ==
                RTCIceConnectionState.RTCIceConnectionStateClosed ||
            lastDirectAge > 6000;
        if (!isZombieRemoteRestart &&
            (existingOfferState ==
                    RTCIceConnectionState.RTCIceConnectionStateConnected ||
                existingOfferState ==
                    RTCIceConnectionState.RTCIceConnectionStateCompleted)) {
          return;
        }
        await cleanupPeerInternal(remoteId, isReconnecting: true);
      }

      if (negotiatingPeers.contains(remoteId)) {
        return;
      }
      negotiatingPeers.add(remoteId);
      try {
        var pc = peers[remoteId] ?? await createPeerInternal(remoteId);
        final curSigState = await pc.getSignalingState() ?? pc.signalingState;
        if (curSigState == RTCSignalingState.RTCSignalingStateHaveLocalOffer) {
          if (localPeerId.compareTo(remoteId) > 0) {
            if (isMediaRenegotiation) {
              try {
                await pc.setLocalDescription(
                  RTCSessionDescription('', 'rollback'),
                );
              } catch (_) {
                await cleanupPeerInternal(remoteId, isReconnecting: true);
                pc = await createPeerInternal(remoteId);
              }
            } else {
              await cleanupPeerInternal(remoteId, isReconnecting: true);
              pc = await createPeerInternal(remoteId);
            }
          } else {
            return;
          }
        }

        await pc.setRemoteDescription(RTCSessionDescription(sdp, 'offer'));
        remoteDescSet[remoteId] = true;

        // Bind local mic audio track AFTER setRemoteDescription so Unified Plan
        // attaches to the offered m=audio transceiver instead of spawning an extra m-line.
        if (localStream != null) {
          for (final track in localStream!.getAudioTracks()) {
            track.enabled = !isMicMuted;
            try {
              Helper.setMicrophoneMute(isMicMuted, track);
            } catch (_) {}
            try {
              final senders = await pc.getSenders();
              if (!senders.any((s) => s.track?.kind == 'audio')) {
                await pc.addTrack(track, localStream!);
              }
            } catch (_) {}
          }
        }

        if (localStream != null && localStream!.getAudioTracks().isNotEmpty) {
          try {
            final transceivers = await pc.getTransceivers();
            for (final tr in transceivers) {
              if (tr.receiver.track?.kind == 'audio' ||
                  tr.sender.track?.kind == 'audio') {
                final dir = await tr.getDirection();
                if (dir == TransceiverDirection.RecvOnly) {
                  await tr.setDirection(TransceiverDirection.SendRecv);
                }
              }
            }
          } catch (_) {}
        }

        if (isVideoEnabled &&
            localVideoStream != null &&
            localVideoTrack != null) {
          try {
            localVideoTrack!.enabled = true;
            await _ensureLocalVideoAttached(remoteId, pc, triggerOffer: false);
          } catch (_) {}
        }

        final answer = await pc.createAnswer(const {
          'mandatory': {
            'OfferToReceiveAudio': true,
            'OfferToReceiveVideo': false
          },
          'optional': []
        });
        final mungedSdp = MaglisMediaHelper.mungeOpusSdp(answer.sdp ?? '');
        await pc.setLocalDescription(
          RTCSessionDescription(mungedSdp, answer.type),
        );
        await flushIceQueue(remoteId);
        await sendSignal('answer',
            targetId: remoteId, data: {'sdp': mungedSdp});
      } catch (e) {
        debugPrint('[MaglisPeerSession] handleOffer SDP exchange error: $e');
        if (!isMediaRenegotiation) {
          await cleanupPeerInternal(remoteId);
        }
      } finally {
        negotiatingPeers.remove(remoteId);
      }
    });
  }

  Future<void> handleAnswer(String remoteId, String sdp) async {
    if (departedPeers.contains(remoteId)) return;
    return runPeerExclusive(remoteId, () async {
      final pc = peers[remoteId];
      if (pc == null || disposed || departedPeers.contains(remoteId)) return;
      if (answerInFlight[remoteId] == true) return;

      final curState = await pc.getSignalingState() ?? pc.signalingState;
      if (curState != RTCSignalingState.RTCSignalingStateHaveLocalOffer) {
        return;
      }

      answerInFlight[remoteId] = true;
      try {
        await pc.setRemoteDescription(RTCSessionDescription(sdp, 'answer'));
        remoteDescSet[remoteId] = true;
        await flushIceQueue(remoteId);
      } catch (e) {
        debugPrint('[MaglisPeerSession] setRemoteDescription answer error: $e');
      } finally {
        answerInFlight[remoteId] = false;
      }

      if (_mediaRenegotiatePending.remove(remoteId) && !disposed) {
        unawaited(renegotiateMedia(remoteId));
      } else if (renegotiatePending.remove(remoteId) && !disposed) {
        final isInitiator = localPeerId.compareTo(remoteId) < 0;
        if (isInitiator) {
          unawaited(triggerIceRestart(remoteId));
        }
      }
    });
  }

  Future<void> handleIceBatch(String remoteId, List<dynamic> list) async {
    if (disposed || departedPeers.contains(remoteId)) return;
    for (final item in list) {
      if (item is Map) {
        final candStr = item['candidate'] as String?;
        if (!MaglisMediaHelper.isValidCandidate(candStr)) continue;
        final cand = RTCIceCandidate(
          candStr,
          item['sdpMid'] as String?,
          item['sdpMLineIndex'] as int?,
        );
        if (remoteDescSet[remoteId] == true && peers[remoteId] != null) {
          try {
            await peers[remoteId]!.addCandidate(cand);
          } catch (_) {
            iceQueues.putIfAbsent(remoteId, () => []).add(cand);
          }
        } else {
          iceQueues.putIfAbsent(remoteId, () => []).add(cand);
        }
      }
    }
  }

  void sendPacket(MaglisPacket packet, {bool throttle = false}) {
    if (disposed) return;
    final bytes = packet.packBinary();
    final bool isVitalFloorEvent = packet.type == MaglisPacketType.floorClaim ||
        packet.type == MaglisPacketType.floorRelease;
    dispatchReliableBinary(
      bytes,
      vitalFallbackJson: isVitalFloorEvent ? packet.pack() : null,
    );
  }

  Future<void> setMicMuted(bool muted) async {
    isMicMuted = muted;
    if (!muted &&
        (localStream == null || localStream!.getAudioTracks().isEmpty)) {
      try {
        final stream = await MaglisMediaHelper.acquireLocalAudioStream();
        if (stream != null) {
          await attachLocalAudioStream(stream);
        }
      } catch (_) {}
    } else {
      localStream?.getAudioTracks().forEach((t) {
        t.enabled = !muted;
        try {
          Helper.setMicrophoneMute(muted, t);
        } catch (_) {}
      });
    }
  }

  /// Attaches a background-acquired microphone [stream] to [localStream] and any
  /// already-established peer connections, renegotiating media if tracks are added.
  Future<void> attachLocalAudioStream(MediaStream stream) async {
    if (disposed) {
      for (final t in stream.getTracks()) {
        try {
          await t.stop();
        } catch (_) {}
      }
      try {
        await stream.dispose();
      } catch (_) {}
      return;
    }

    final previous = localStream;
    if (previous != null && previous != stream) {
      for (final t in previous.getTracks()) {
        try {
          await t.stop();
        } catch (_) {}
      }
      try {
        await previous.dispose();
      } catch (_) {}
    }
    localStream = stream;

    final audioTracks = stream.getAudioTracks();
    for (final track in audioTracks) {
      track.enabled = !isMicMuted;
      if (!kIsWeb &&
          (defaultTargetPlatform == TargetPlatform.android ||
              defaultTargetPlatform == TargetPlatform.iOS)) {
        try {
          Helper.setMicrophoneMute(isMicMuted, track);
        } catch (_) {}
      }
    }
    if (audioTracks.isEmpty) return;

    for (final entry
        in List<MapEntry<String, RTCPeerConnection>>.from(peers.entries)) {
      final peerId = entry.key;
      final pc = entry.value;
      if (departedPeers.contains(peerId)) continue;
      unawaited(runPeerExclusive(peerId, () async {
        if (disposed || peers[peerId] != pc || departedPeers.contains(peerId)) {
          return;
        }
        bool added = false;
        final senders = await pc.getSenders();
        for (final track in audioTracks) {
          if (!senders.any((s) => s.track?.kind == 'audio')) {
            await pc.addTrack(track, stream);
            added = true;
          }
        }
        if (added && !disposed) {
          unawaited(renegotiateMedia(peerId));
        }
      }).catchError((_) {}));
    }
  }

  Future<void> retryConnections() async {
    final now = DateTime.now().millisecondsSinceEpoch;
    for (final entry
        in List<MapEntry<String, RTCPeerConnection>>.from(peers.entries)) {
      final peerId = entry.key;
      final state = peerStates[peerId];
      final lastDirectAge = now - (lastDirectPacketMs[peerId] ?? 0);
      final dc = channels[peerId];
      final isDcDead =
          dc == null || dc.state != RTCDataChannelState.RTCDataChannelOpen;
      final needsRestart =
          state == RTCIceConnectionState.RTCIceConnectionStateFailed ||
              state == RTCIceConnectionState.RTCIceConnectionStateDisconnected ||
              state == RTCIceConnectionState.RTCIceConnectionStateChecking ||
              isDcDead ||
              lastDirectAge > 12000;
      if (needsRestart) {
        final isInitiator = localPeerId.compareTo(peerId) < 0;
        if (isInitiator) {
          unawaited(triggerIceRestart(peerId));
        } else {
          unawaited(sendSignal('reconnect_request',
              targetId: peerId, data: {'iceRestart': true}));
        }
      }
    }
    await sendSignal('beacon', data: const {});
  }

  Future<void> cleanupPeer(String peerId) {
    return runPeerExclusive(peerId, () => cleanupPeerInternal(peerId));
  }

  Future<void> cleanupPeerInternal(String peerId,
      {bool isReconnecting = false}) async {
    peersNeedingCatchup.remove(peerId);
    renegotiatePending.remove(peerId);
    _peerVitalQueues.remove(peerId);
    iceQueues.remove(peerId);
    pendingOutboundCandidates.remove(peerId);
    iceDebounceTimers.remove(peerId)?.cancel();
    iceRestartGraceTimers.remove(peerId)?.cancel();
    recoveryWindows.remove(peerId)?.cancel();
    sentCandidateKeys.remove(peerId);
    reconnectAttempts.remove(peerId);
    isRestartInProgress.remove(peerId);
    peerLatency.remove(peerId);
    remoteDescSet.remove(peerId);
    answerInFlight.remove(peerId);
    negotiatingPeers.remove(peerId);
    lastSeq.remove(peerId);
    lastSeenSurah.remove(peerId);
    lastSeenAyah.remove(peerId);
    _lastRelayedSeq.remove(peerId);
    _lastRelayedClaimTs.remove(peerId);
    lastDirectPacketMs.remove(peerId);
    lastOfferSentMs.remove(peerId);
    lastDcRecoveryMs.remove(peerId);

    if (!isReconnecting) {
      peerStates.remove(peerId);
      lastSeenPeerMs.remove(peerId);
    } else {
      peerStates[peerId] = RTCIceConnectionState.RTCIceConnectionStateChecking;
    }

    final streams = remoteStreams.remove(peerId);
    if (streams != null) {
      for (final s in streams) {
        try {
          await s.dispose();
        } catch (_) {}
      }
    }

    final webRenderer = _audioRenderers.remove(peerId);
    if (webRenderer != null) {
      try {
        webRenderer.srcObject = null;
        await webRenderer.dispose();
      } catch (_) {}
    }

    final tracks = remoteTracks.remove(peerId);
    if (tracks != null) {
      for (final t in tracks) {
        try {
          t.enabled = false;
          Helper.setVolume(0.0, t);
        } catch (_) {}
      }
    }

    _videoSenders.remove(peerId);
    _mediaRenegotiatePending.remove(peerId);
    await _cleanupRemoteVideo(peerId);

    try {
      final dc = channels.remove(peerId);
      if (dc != null) {
        dc.onDataChannelState = null;
        dc.onMessage = null;
        dc.onBufferedAmountLow = null;
        try {
          if (dc.state == RTCDataChannelState.RTCDataChannelOpen) {
            await dc.close();
          }
        } catch (_) {}
      }
    } catch (_) {}

    try {
      final pc = peers.remove(peerId);
      if (pc != null) {
        pc.onIceCandidate = null;
        pc.onIceConnectionState = null;
        pc.onConnectionState = null;
        pc.onSignalingState = null;
        pc.onTrack = null;
        pc.onDataChannel = null;
        pc.onRenegotiationNeeded = null;

        try {
          await pc.close();
        } catch (_) {}
        try {
          await pc.dispose();
        } catch (_) {}
      }
    } catch (_) {}

    // Cancel any pending tasks queued for this peer AFTER async teardown completes
    if (!isReconnecting) {
      _taskQueue.cancelPeer(peerId);
    }

    if (!disposed) {
      onStatesChanged(Map.unmodifiable(Map.from(peerStates)));
    }
  }

  Future<void> dispose() async {
    disposed = true;
    _heartbeatTimer?.cancel();
    _heartbeatTimer = null;
    for (final timer in List<Timer>.from(iceDebounceTimers.values)) {
      timer.cancel();
    }
    iceDebounceTimers.clear();
    for (final timer in List<Timer>.from(iceRestartGraceTimers.values)) {
      timer.cancel();
    }
    iceRestartGraceTimers.clear();
    for (final window
        in List<MaglisPeerRecoveryWindow>.from(recoveryWindows.values)) {
      window.cancel();
    }
    recoveryWindows.clear();
    sentCandidateKeys.clear();
    reconnectAttempts.clear();
    isRestartInProgress.clear();
    peerLatency.clear();
    pendingOutboundCandidates.clear();
    pendingVitalPackets.clear();
    _peerVitalQueues.clear();
    lastDirectPacketMs.clear();
    lastOfferSentMs.clear();
    lastDcRecoveryMs.clear();
    renegotiatePending.clear();
    departedPeers.clear();
    _lastRelayedSeq.clear();
    _lastRelayedClaimTs.clear();
    _taskQueue.clear();

    // 1. Immediately stop hardware mic & optional camera tracks
    await _disposeLocalVideoInternal(notify: false);
    try {
      localStream?.getTracks().forEach((t) {
        try {
          t.stop();
        } catch (_) {}
      });
      await localStream?.dispose();
      localStream = null;
    } catch (_) {}

    // 2. Clear all DataChannels callbacks
    for (final dc in List<RTCDataChannel>.from(channels.values)) {
      try {
        dc.onDataChannelState = null;
        dc.onMessage = null;
        dc.onBufferedAmountLow = null;
      } catch (_) {}
    }
    channels.clear();

    // 3. Tear down all peer connections and remote audio tracks
    for (final id in List<String>.from(peers.keys)) {
      await cleanupPeerInternal(id);
    }
    for (final list in List<List<MediaStream>>.from(remoteStreams.values)) {
      for (final s in list) {
        try {
          await s.dispose();
        } catch (_) {}
      }
    }
    for (final r in List<RTCVideoRenderer>.from(_audioRenderers.values)) {
      try {
        r.srcObject = null;
        await r.dispose();
      } catch (_) {}
    }
    _audioRenderers.clear();
    for (final r in List<RTCVideoRenderer>.from(remoteVideoRenderers.values)) {
      try {
        r.srcObject = null;
        await r.dispose();
      } catch (_) {}
    }
    remoteVideoRenderers.clear();
    for (final s in List<MediaStream>.from(_remoteVideoStreams.values)) {
      try {
        await s.dispose();
      } catch (_) {}
    }
    _remoteVideoStreams.clear();
    remoteVideoActive.clear();
    _videoSenders.clear();
    _mediaRenegotiatePending.clear();
    remoteStreams.clear();
    remoteTracks.clear();
  }

  Future<void> _handleRemoteVideoTrack(
    String remoteId,
    RTCPeerConnection pc,
    RTCTrackEvent ev,
  ) async {
    if (disposed || peers[remoteId] != pc || departedPeers.contains(remoteId)) {
      return;
    }
    try {
      final track = ev.track;
      track.enabled = true;

      MediaStream stream;
      if (ev.streams.isNotEmpty) {
        stream = ev.streams.first;
      } else {
        final existingStream = _remoteVideoStreams[remoteId];
        if (existingStream != null) {
          await existingStream.addTrack(track);
          stream = existingStream;
        } else {
          stream = await createLocalMediaStream('remote_vid_$remoteId');
          await stream.addTrack(track);
        }
      }

      if (disposed ||
          peers[remoteId] != pc ||
          departedPeers.contains(remoteId)) {
        return;
      }

      _remoteVideoStreams[remoteId] = stream;
      var renderer = remoteVideoRenderers[remoteId];
      if (renderer == null) {
        renderer = RTCVideoRenderer();
        await renderer.initialize();
        if (disposed ||
            peers[remoteId] != pc ||
            departedPeers.contains(remoteId)) {
          await renderer.dispose();
          return;
        }
        remoteVideoRenderers[remoteId] = renderer;
      }
      renderer.srcObject = stream;
      remoteVideoActive[remoteId] = true;

      track.onMute = () {
        if (disposed) return;
        remoteVideoActive[remoteId] = false;
        onVideoStateChanged?.call();
      };
      track.onUnMute = () {
        if (disposed) return;
        remoteVideoActive[remoteId] = true;
        onVideoStateChanged?.call();
      };
      track.onEnded = () {
        if (disposed) return;
        remoteVideoActive[remoteId] = false;
        onVideoStateChanged?.call();
      };

      onVideoStateChanged?.call();
    } catch (e) {
      debugPrint('[MaglisPeerSession] Remote video attach error: $e');
    }
  }

  Future<void> _cleanupRemoteVideo(String peerId) async {
    remoteVideoActive.remove(peerId);
    final renderer = remoteVideoRenderers.remove(peerId);
    if (renderer != null) {
      try {
        renderer.srcObject = null;
        await renderer.dispose();
      } catch (_) {}
    }
    final stream = _remoteVideoStreams.remove(peerId);
    if (stream != null) {
      try {
        await stream.dispose();
      } catch (_) {}
    }
    if (!disposed) {
      onVideoStateChanged?.call();
    }
  }

  Future<void> _disposeLocalVideoInternal({bool notify = true}) async {
    isVideoEnabled = false;
    final renderer = localVideoRenderer;
    localVideoRenderer = null;
    if (renderer != null) {
      try {
        renderer.srcObject = null;
        await renderer.dispose();
      } catch (_) {}
    }
    final track = localVideoTrack;
    localVideoTrack = null;
    if (track != null) {
      try {
        track.enabled = false;
        await track.stop();
      } catch (_) {}
    }
    final stream = localVideoStream;
    localVideoStream = null;
    if (stream != null) {
      try {
        await stream.dispose();
      } catch (_) {}
    }
    if (notify && !disposed) {
      onVideoStateChanged?.call();
    }
  }

  Future<RTCRtpSender?> _findVideoSender(RTCPeerConnection pc, String peerId) async {
    final cached = _videoSenders[peerId];
    if (cached != null) return cached;
    try {
      final transceivers = await pc.getTransceivers();
      for (final tr in transceivers) {
        if (tr.receiver.track?.kind == 'video' ||
            tr.sender.track?.kind == 'video') {
          _videoSenders[peerId] = tr.sender;
          return tr.sender;
        }
      }
      final senders = await pc.getSenders();
      for (final s in senders) {
        if (s.track?.kind == 'video') {
          _videoSenders[peerId] = s;
          return s;
        }
      }
    } catch (_) {}
    return null;
  }

  Future<void> _ensureLocalVideoAttached(
    String remoteId,
    RTCPeerConnection pc, {
    required bool triggerOffer,
  }) async {
    final stream = localVideoStream;
    final track = localVideoTrack;
    if (stream == null || track == null || disposed) return;

    final existingSender = await _findVideoSender(pc, remoteId);
    if (existingSender != null) {
      await existingSender.replaceTrack(track);
      bool directionChanged = false;
      try {
        final transceivers = await pc.getTransceivers();
        for (final tr in transceivers) {
          if (tr.sender.senderId == existingSender.senderId ||
              tr.receiver.track?.kind == 'video') {
            final dir = await tr.getDirection();
            if (dir != TransceiverDirection.SendRecv &&
                dir != TransceiverDirection.SendOnly) {
              await tr.setDirection(TransceiverDirection.SendRecv);
              directionChanged = true;
            }
          }
        }
      } catch (_) {}
      if (triggerOffer && directionChanged) {
        await _renegotiateMediaInternal(remoteId);
      }
    } else {
      final sender = await pc.addTrack(track, stream);
      _videoSenders[remoteId] = sender;
      if (triggerOffer) {
        await _renegotiateMediaInternal(remoteId);
      }
    }
  }

  Future<void> renegotiateMedia(String remoteId) {
    if (disposed || departedPeers.contains(remoteId)) return Future.value();
    return runPeerExclusive(
        remoteId, () => _renegotiateMediaInternal(remoteId));
  }

  Future<void> _renegotiateMediaInternal(String remoteId) async {
    final pc = peers[remoteId];
    if (pc == null ||
        disposed ||
        departedPeers.contains(remoteId) ||
        negotiatingPeers.contains(remoteId)) {
      return;
    }

    final curSigState = await pc.getSignalingState() ?? pc.signalingState;
    if (curSigState != RTCSignalingState.RTCSignalingStateStable) {
      _mediaRenegotiatePending.add(remoteId);
      return;
    }

    negotiatingPeers.add(remoteId);
    try {
      final offer = await pc.createOffer(const {
        'mandatory': {
          'OfferToReceiveAudio': true,
          'OfferToReceiveVideo': false,
        },
        'optional': [],
      });
      final mungedSdp = MaglisMediaHelper.mungeOpusSdp(offer.sdp ?? '');
      await pc.setLocalDescription(
        RTCSessionDescription(mungedSdp, offer.type),
      );
      lastOfferSentMs[remoteId] = DateTime.now().millisecondsSinceEpoch;
      await sendSignal(
        'offer',
        targetId: remoteId,
        data: {
          'sdp': mungedSdp,
          'mediaRenegotiate': true,
        },
      );
    } catch (e) {
      debugPrint('[MaglisPeerSession] Media renegotiate error: $e');
    } finally {
      negotiatingPeers.remove(remoteId);
    }
  }

  Future<bool> setVideoEnabled(bool enabled) async {
    if (disposed) return false;

    if (!enabled) {
      isVideoEnabled = false;
      for (final peerId in List<String>.from(peers.keys)) {
        if (departedPeers.contains(peerId)) continue;
        unawaited(runPeerExclusive(peerId, () async {
          final pc = peers[peerId];
          if (pc == null) return;
          final sender = await _findVideoSender(pc, peerId);
          if (sender != null) {
            try {
              await sender.replaceTrack(null);
            } catch (_) {}
          }
        }));
      }
      await _disposeLocalVideoInternal(notify: true);
      return false;
    }

    try {
      if (localVideoStream == null || localVideoTrack == null) {
        final vidStream = await navigator.mediaDevices.getUserMedia(<String, dynamic>{
          'audio': false,
          'video': MaglisMediaHelper.buildVideoConstraints(
            frontCamera: isFrontCamera,
          ),
        });
        if (disposed) {
          for (final t in vidStream.getTracks()) {
            try {
              await t.stop();
            } catch (_) {}
          }
          await vidStream.dispose();
          return false;
        }
        final tracks = vidStream.getVideoTracks();
        if (tracks.isEmpty) {
          await vidStream.dispose();
          return false;
        }
        localVideoStream = vidStream;
        localVideoTrack = tracks.first;
      }
      localVideoTrack!.enabled = true;

      var renderer = localVideoRenderer;
      if (renderer == null) {
        renderer = RTCVideoRenderer();
        await renderer.initialize();
        if (disposed) {
          await renderer.dispose();
          return false;
        }
        localVideoRenderer = renderer;
      }
      renderer.srcObject = localVideoStream;
      isVideoEnabled = true;
      onVideoStateChanged?.call();

      for (final peerId in List<String>.from(peers.keys)) {
        if (departedPeers.contains(peerId)) continue;
        unawaited(runPeerExclusive(peerId, () async {
          final pc = peers[peerId];
          if (pc == null || disposed) return;
          await _ensureLocalVideoAttached(peerId, pc, triggerOffer: true);
        }));
      }
      return true;
    } catch (e) {
      debugPrint('[MaglisPeerSession] Enable camera failed: $e');
      await _disposeLocalVideoInternal(notify: true);
      return false;
    }
  }

  Future<bool> switchCamera() async {
    if (disposed || !isVideoEnabled || localVideoTrack == null) return false;
    final nextFront = !isFrontCamera;
    if (!kIsWeb) {
      try {
        await Helper.switchCamera(localVideoTrack!);
        isFrontCamera = nextFront;
        onVideoStateChanged?.call();
        return true;
      } catch (_) {}
    }

    // Fallback for Web/Desktop or browsers rejecting in-place switchCamera
    try {
      final newStream =
          await navigator.mediaDevices.getUserMedia(<String, dynamic>{
        'audio': false,
        'video': MaglisMediaHelper.buildVideoConstraints(
          frontCamera: nextFront,
        ),
      });
      final newTracks = newStream.getVideoTracks();
      if (newTracks.isEmpty || disposed) {
        await newStream.dispose();
        return false;
      }
      final newTrack = newTracks.first;
      newTrack.enabled = true;

      final oldTrack = localVideoTrack;
      final oldStream = localVideoStream;

      localVideoStream = newStream;
      localVideoTrack = newTrack;
      isFrontCamera = nextFront;
      localVideoRenderer?.srcObject = newStream;
      onVideoStateChanged?.call();

      for (final peerId in List<String>.from(peers.keys)) {
        if (departedPeers.contains(peerId)) continue;
        unawaited(runPeerExclusive(peerId, () async {
          final pc = peers[peerId];
          if (pc == null || disposed) return;
          final sender = await _findVideoSender(pc, peerId);
          if (sender != null) {
            try {
              await sender.replaceTrack(newTrack);
            } catch (_) {}
          }
        }));
      }

      if (oldTrack != null) {
        try {
          oldTrack.enabled = false;
          await oldTrack.stop();
        } catch (_) {}
      }
      if (oldStream != null) {
        try {
          await oldStream.dispose();
        } catch (_) {}
      }
      return true;
    } catch (e) {
      debugPrint('[MaglisPeerSession] switchCamera error: $e');
      return false;
    }
  }

  void _attachWebAudioRenderer(String remoteId, MediaStream stream) {
    if (!kIsWeb) return;
    unawaited(() async {
      try {
        var renderer = _audioRenderers[remoteId];
        if (renderer == null) {
          renderer = RTCVideoRenderer();
          await renderer.initialize();
          if (disposed || departedPeers.contains(remoteId)) {
            await renderer.dispose();
            return;
          }
          _audioRenderers[remoteId] = renderer;
        }
        renderer.srcObject = stream;
      } catch (e) {
        debugPrint('[MaglisPeerSession] Web audio renderer error: $e');
      }
    }());
  }
}

/// A bounded recovery attempt for an individual WebRTC peer connection.
/// - Fixed grace period (35s deadline) allowing mobile TURN/Wi-Fi handovers
/// - Paced retries at 2s, 7s, 15s, and 24s
/// - Repeated disconnect events cannot extend or delay the deadline.
class MaglisPeerRecoveryWindow {
  static const Duration defaultGracePeriod = Duration(seconds: 35);
  static const Duration defaultRetryDelay = Duration(seconds: 2);

  final Duration gracePeriod;
  final Duration retryDelay;

  Timer? _deadline;
  final List<Timer> _retries = [];

  MaglisPeerRecoveryWindow({
    this.gracePeriod = defaultGracePeriod,
    this.retryDelay = defaultRetryDelay,
  });

  bool get active => _deadline != null;

  void start({
    required void Function() onTimeout,
    required void Function() onRetry,
  }) {
    if (active) return;
    _deadline = Timer(gracePeriod, () {
      cancel();
      onTimeout();
    });
    _retries.add(Timer(retryDelay, onRetry));
    for (final delayMs in const [7000, 15000, 24000]) {
      if (gracePeriod.inMilliseconds > delayMs + 2000) {
        _retries.add(Timer(Duration(milliseconds: delayMs), onRetry));
      }
    }
  }

  void cancel() {
    _deadline?.cancel();
    _deadline = null;
    for (final t in _retries) {
      t.cancel();
    }
    _retries.clear();
  }
}

/// Sequential task execution queue per peer (LiveKit & PeerRTC pattern).
/// Enforces bounded execution, prevents concurrent state mutations, and eliminates deadlocks.
class PeerTaskQueue {
  final Map<String, List<_QueuedTask>> _queues = {};
  final Map<String, bool> _running = {};

  Future<T> run<T>(
    String peerId,
    Future<T> Function() action, {
    Duration timeout = const Duration(seconds: 8),
  }) {
    final completer = Completer<T>();
    final task = _QueuedTask(
      action: () async {
        try {
          final res = await action().timeout(timeout);
          if (!completer.isCompleted) completer.complete(res);
        } catch (e, st) {
          if (!completer.isCompleted) completer.completeError(e, st);
        }
      },
      completer: completer,
    );

    _queues.putIfAbsent(peerId, () => []).add(task);
    _processNext(peerId);
    return completer.future;
  }

  void _processNext(String peerId) {
    if (_running[peerId] == true) return;
    final queue = _queues[peerId];
    if (queue == null || queue.isEmpty) {
      _queues.remove(peerId);
      _running.remove(peerId);
      return;
    }

    _running[peerId] = true;
    final task = queue.removeAt(0);

    task.action().whenComplete(() {
      _running[peerId] = false;
      _processNext(peerId);
    });
  }

  void cancelPeer(String peerId) {
    final queue = _queues.remove(peerId);
    // Do NOT remove _running[peerId] here if a task is currently mid-flight;
    // whenComplete() will clear _running[peerId] once the active task finishes.
    if (_running[peerId] != true) {
      _running.remove(peerId);
    }
    if (queue != null) {
      for (final t in queue) {
        if (!t.completer.isCompleted) {
          t.completer.completeError(StateError('Peer $peerId queue cancelled'));
        }
      }
    }
  }

  void clear() {
    for (final peerId in List<String>.from(_queues.keys)) {
      final queue = _queues.remove(peerId);
      if (queue != null) {
        for (final t in queue) {
          if (!t.completer.isCompleted) {
            t.completer
                .completeError(StateError('Peer $peerId queue cancelled'));
          }
        }
      }
    }
    _queues.clear();
    _running.clear();
  }
}

class _QueuedTask {
  final Future<void> Function() action;
  final Completer completer;
  _QueuedTask({required this.action, required this.completer});
}