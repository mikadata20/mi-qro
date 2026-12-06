import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import '../core/highlighting_controller.dart';
import '../core/app_state.dart';
import '../core/quran_study_service.dart';
import '../audio/pitch_maqam_analyzer.dart';
import 'maglis_core.dart';
import 'maglis_network.dart';
import '../mushaf/mushaf_provider.dart';

enum MaglisConnectionHealth {
  disconnected,
  connecting,
  waitingPeers,
  connected,
  reconnecting,
}

enum MaglisStartFailureReason {
  none,
  offline,
  micPermissionDenied,
  relayUnavailable,
  timeout,
  cancelled,
  unknown,
}

class MaglisController extends ChangeNotifier {
  MaglisController._() {
    AppState.isMaglisSessionActive = () => inSession;
  }
  static final MaglisController instance = MaglisController._();

  void Function(int page, int surah, int ayah)? onSyncMushafUI;
  void Function(int surah, int ayah)? onRemoteFloorClaimed;
  Future<void> Function()? onBeforeSessionDisposed;
  VoidCallback? onSessionEnded;
  Map<String, int> Function()? onGetSnapshotCumulativeMap;
  void Function({
    required int surah,
    required int ayah,
    int? activeWord,
    List<int> greenWords,
    List<int> yellowWords,
    List<int> redWords,
    Map<int, List<ReciterError>>? errors,
    Map<String, int>? cumulative,
    bool isReciting,
  })? onRemoteRecitationProgress;

  MaglisActiveSession? _session;
  MaglisActiveSession? _pendingSession;
  String _fallbackPeerId = MaglisCrypto.randomHex32().substring(0, 10);
  bool _isLeaving = false;
  Future<void>? _leavingFuture;
  int _startAttemptToken = 0;
  MaglisStartFailureReason lastStartFailure = MaglisStartFailureReason.none;

  void cancelPendingStart() {
    _startAttemptToken++;
    lastStartFailure = MaglisStartFailureReason.cancelled;
    final pending = _pendingSession;
    _pendingSession = null;
    if (pending != null) {
      unawaited(pending.dispose().timeout(const Duration(seconds: 2), onTimeout: () {}));
    }
  }

  bool get isLeaving => _isLeaving;

  final ChangeNotifier _sessionNotifier = ChangeNotifier();
  Listenable get sessionListenable => _sessionNotifier;

  final List<MaglisChatMessage> _chatMessages = [];
  List<MaglisChatMessage> get chatMessages => List.unmodifiable(_chatMessages);
  final ValueNotifier<int> unreadChatCount = ValueNotifier<int>(0);
  final ValueNotifier<MaglisChatMessage?> latestIncomingChat = ValueNotifier<MaglisChatMessage?>(null);
  final ValueNotifier<MaglisConnectionHealth> connectionHealthNotifier =
      ValueNotifier<MaglisConnectionHealth>(MaglisConnectionHealth.disconnected);
  final ValueNotifier<bool> isRejoiningNotifier = ValueNotifier<bool>(false);

  // ── Tadarus Queue & Simakan State ──
  final List<String> _tadarusQueue = [];
  List<String> get tadarusQueue => List.unmodifiable(_tadarusQueue);
  bool get isHandRaised => _tadarusQueue.contains(localPeerId);
  String? get nextInQueue => _tadarusQueue.isNotEmpty ? _tadarusQueue.first : null;

  // ── Auto Ayah Target per Turn (0 = Free/Bebas, 3, 5, 7, 10 Ayat) ──
  int _targetAyahCount = 0;
  int get targetAyahCount => _targetAyahCount;
  int _sessionCompletedAyahs = 0;
  int get sessionCompletedAyahs => _sessionCompletedAyahs;

  void markChatAsRead() {
    unreadChatCount.value = 0;
  }

  void sendChatMessage(String text, {String? senderName}) {
    final s = _session;
    final trimmed = text.trim();
    if (trimmed.isEmpty) return;
    final ts = DateTime.now().millisecondsSinceEpoch;
    final id = '${localPeerId}_$ts';
    final customName = AppState.instance.maglisUserName;
    final name = (customName.isNotEmpty)
        ? customName
        : ((senderName != null && senderName.trim().isNotEmpty)
            ? senderName.trim()
            : 'User ${localPeerId.substring(0, min(4, localPeerId.length))}');

    final msg = MaglisChatMessage(
      id: id,
      senderId: localPeerId,
      senderName: name,
      text: trimmed,
      ts: ts,
      isLocal: true,
    );
    _chatMessages.add(msg);
    s?.net.sendChatMessage(msg);
    notifyListeners();
  }

  // ── Tadarus Turn-Taking Controls ──

  /// Toggles hand raised status to join or leave the reading queue.
  void toggleRaiseHand() {
    final s = _session;
    if (s == null) return;
    final ts = DateTime.now().millisecondsSinceEpoch;
    final bool raising = !isHandRaised;
    if (raising) {
      if (!_tadarusQueue.contains(localPeerId)) {
        _tadarusQueue.add(localPeerId);
      }
      s.net.sendTadarusControl(TadarusControlPacket(
        action: TadarusControlAction.raiseHand,
        senderId: localPeerId,
        ts: ts,
      ));
    } else {
      _tadarusQueue.remove(localPeerId);
      s.net.sendTadarusControl(TadarusControlPacket(
        action: TadarusControlAction.lowerHand,
        senderId: localPeerId,
        ts: ts,
      ));
    }
    notifyListeners();
  }

  /// Passes the reading turn to the next person in the queue or a designated peer.
  void passTurnToNext({String? specificPeerId}) {
    final s = _session;
    if (s == null) return;
    final target = specificPeerId ?? (_tadarusQueue.isNotEmpty ? _tadarusQueue.first : null);
    if (target != null) {
      _tadarusQueue.remove(target);
    }
    final ts = DateTime.now().millisecondsSinceEpoch;
    s.net.sendTadarusControl(TadarusControlPacket(
      action: TadarusControlAction.passTurn,
      senderId: localPeerId,
      targetPeerId: target,
      queue: List<String>.from(_tadarusQueue),
      ts: ts,
    ));
    if (s.isLocalReciting) {
      releaseFloor(
        page: s.remotePage,
        surah: s.remoteSurah,
        ayah: s.remoteAyah,
      );
    }
    notifyListeners();
  }

  /// Host sets the target ayah count limit per turn across the room (0 = bebas).
  void setAyahTargetLimit(int count) {
    _targetAyahCount = count;
    final s = _session;
    if (s != null && s.isHost) {
      final ts = DateTime.now().millisecondsSinceEpoch;
      s.net.sendTadarusControl(TadarusControlPacket(
        action: TadarusControlAction.setAyahLimit,
        senderId: localPeerId,
        ayahLimit: count,
        ts: ts,
      ));
    }
    notifyListeners();
  }

  /// Broadcasts a compact Nagham / Maqam pitch contour template (or live user curve)
  /// to every peer in the active Majlis session so students can imitate it visually.
  void broadcastNaghamGuide(MaqamPhrasePreset preset, {double? tonicHz}) {
    final s = _session;
    if (s == null) return;
    final customName = AppState.instance.maglisUserName;
    final senderName =
        customName.isNotEmpty ? customName : (isHost ? 'Host / Ustadz' : 'Peserta');
    s.net.sendTadarusControl(TadarusControlPacket(
      action: TadarusControlAction.naghamGuide,
      senderId: localPeerId,
      participantName: senderName,
      customPayload: preset.encodeCompactWire(overrideTonicHz: tonicHz),
      ts: DateTime.now().millisecondsSinceEpoch,
    ));
  }

  /// Increments local completed ayah counter during active recitation.
  /// If target limit is reached, triggers gentle pass-turn suggestion.
  void notifyAyahCompleted(int surah, int ayah) {
    if (!isLocalReciting) return;
    _sessionCompletedAyahs++;
    notifyListeners();

    if (_targetAyahCount > 0 && _sessionCompletedAyahs >= _targetAyahCount) {
      AppState.instance.showBanner(AppBannerInfo(
        id: 'target_ayah_reached',
        messageAr: 'تم بلوغ الهدف المحدد ($_targetAyahCount آيات)! يمكنك تمرير الدور للتالي',
        messageEn: 'Reached target limit ($_targetAyahCount verses)! You can pass turn to next reciter',
        messageId: 'Target $_targetAyahCount ayat tercapai! Tekan Oper Giliran untuk peserta berikutnya',
        icon: Icons.check_circle_outline_rounded,
        customDuration: const Duration(seconds: 5),
      ));
    }
  }

  /// Resets completed ayah counter when local user starts reciting.
  void resetCompletedAyahsCounter() {
    _sessionCompletedAyahs = 0;
    notifyListeners();
  }

  /// Ustadz/Host taps a word to mark it as error in Simakan mode (1 = Yellow, 2 = Red).
  void markManualCorrection({
    required int surah,
    required int ayah,
    required int wordIndex,
    int errorColor = 2, // Default Red
  }) {
    final s = _session;
    if (s == null) return;
    final ts = DateTime.now().millisecondsSinceEpoch;

    // Apply locally right away
    _applyManualWordCorrection(surah: surah, ayah: ayah, wordIndex: wordIndex, errorColor: errorColor);

    s.net.sendTadarusControl(TadarusControlPacket(
      action: TadarusControlAction.manualCorrection,
      senderId: localPeerId,
      surah: surah,
      ayah: ayah,
      wordIndex: wordIndex,
      errorColor: errorColor,
      ts: ts,
    ));
  }

  void _applyManualWordCorrection({
    required int surah,
    required int ayah,
    required int wordIndex,
    required int errorColor,
  }) {
    final s = _session;
    if (s == null) return;

    final red = List<int>.from(s.remoteRedWords);
    final yellow = List<int>.from(s.remoteYellowWords);
    final green = List<int>.from(s.remoteGreenWords);

    green.remove(wordIndex);
    if (errorColor == 2) {
      yellow.remove(wordIndex);
      if (!red.contains(wordIndex)) red.add(wordIndex);
    } else {
      red.remove(wordIndex);
      if (!yellow.contains(wordIndex)) yellow.add(wordIndex);
    }

    s.remoteRedWords = red..sort();
    s.remoteYellowWords = yellow..sort();
    s.remoteGreenWords = green..sort();

    final surahName = QuranMetadata.getSurahNameEnglish(surah);
    unawaited(
      QuranStudyService.instance.recordMistake(
        surah: surah,
        ayah: ayah,
        wordIndex: wordIndex,
        wordText: 'Kata #${wordIndex + 1}',
        source: 'majlis',
        ruleHint: errorColor == 2 ? 'Koreksi Simakan (Merah)' : 'Peringatan Tajwid',
      ),
    );
    QuranStudyService.instance.updateMajlisProgress(
      surah: surah,
      ayah: ayah,
      page: s.remotePage,
      manualCorrectionSummary:
          '$surahName $surah:$ayah (Kata #${wordIndex + 1})',
    );

    onRemoteRecitationProgress?.call(
      surah: surah,
      ayah: ayah,
      activeWord: s.remoteWord,
      greenWords: s.remoteGreenWords,
      yellowWords: s.remoteYellowWords,
      redWords: s.remoteRedWords,
      isReciting: s.isRemoteReciting,
    );
    notifyListeners();
  }

  /// Host commands all participants to mute their microphone.
  void muteAllRoom() {
    final s = _session;
    if (s == null) return;
    final ts = DateTime.now().millisecondsSinceEpoch;
    s.net.sendTadarusControl(TadarusControlPacket(
      action: TadarusControlAction.muteAll,
      senderId: localPeerId,
      ts: ts,
    ));
  }

  void _handleTadarusControl(TadarusControlPacket pkt) {
    final s = _session;
    if (s == null) return;

    switch (pkt.action) {
      case TadarusControlAction.raiseHand:
        if (!_tadarusQueue.contains(pkt.senderId)) {
          _tadarusQueue.add(pkt.senderId);
          AppState.instance.showBanner(AppBannerInfo(
            id: 'hand_raised_${pkt.senderId}',
            messageAr: 'قام أحد المشاركين برفع يده للتلاوة',
            messageEn: 'Participant raised hand to recite',
            messageId: 'Peserta antre untuk membaca',
            icon: Icons.pan_tool_rounded,
            customDuration: const Duration(seconds: 3),
          ));
          notifyListeners();
        }
        break;

      case TadarusControlAction.lowerHand:
        if (_tadarusQueue.remove(pkt.senderId)) {
          notifyListeners();
        }
        break;

      case TadarusControlAction.passTurn:
        if (pkt.queue != null) {
          _tadarusQueue
            ..clear()
            ..addAll(pkt.queue!);
        } else if (pkt.targetPeerId != null) {
          _tadarusQueue.remove(pkt.targetPeerId);
        }
        if (pkt.targetPeerId == localPeerId) {
          // It's local user's turn!
          AppState.instance.showBanner(AppBannerInfo(
            id: 'your_turn_to_recite',
            messageAr: 'حان دورك للتلاوة! اضغط على الميكروفون',
            messageEn: "It's your turn to recite! Tap the mic",
            messageId: 'Giliran Anda membaca! Ketuk mikrofon',
            icon: Icons.mic_rounded,
            customDuration: const Duration(seconds: 5),
          ));
        }
        notifyListeners();
        break;

      case TadarusControlAction.syncQueue:
        if (pkt.queue != null) {
          _tadarusQueue
            ..clear()
            ..addAll(pkt.queue!);
          notifyListeners();
        }
        break;

      case TadarusControlAction.manualCorrection:
        if (pkt.surah != null && pkt.ayah != null && pkt.wordIndex != null) {
          _applyManualWordCorrection(
            surah: pkt.surah!,
            ayah: pkt.ayah!,
            wordIndex: pkt.wordIndex!,
            errorColor: pkt.errorColor ?? 2,
          );
          if (s.isLocalReciting) {
            AppState.instance.showBanner(AppBannerInfo(
              id: 'simakan_correction',
              messageAr: 'تنبيه تصحيح من المشرف على الكلمة',
              messageEn: 'Correction from moderator on the word',
              messageId: 'Koreksi simakan dari Ustadz pada kata ini',
              icon: Icons.edit_note_rounded,
              isWarning: true,
              customDuration: const Duration(seconds: 4),
            ));
          }
        }
        break;

      case TadarusControlAction.muteAll:
        if (!s.isHost) {
          setMicMuted(true);
          AppState.instance.showBanner(AppBannerInfo(
            id: 'muted_by_host',
            messageAr: 'تم كتم الصوت من قبل المشرف',
            messageEn: 'Muted by host',
            messageId: 'Mikrofon dibisukan oleh Ustadz/Host',
            icon: Icons.mic_off_rounded,
            customDuration: const Duration(seconds: 3),
          ));
        }
        break;

      case TadarusControlAction.setAyahLimit:
        if (pkt.ayahLimit != null) {
          _targetAyahCount = pkt.ayahLimit!;
          final limitStr = _targetAyahCount == 0 ? 'Bebas' : '$_targetAyahCount Ayat';
          AppState.instance.showBanner(AppBannerInfo(
            id: 'ayah_limit_updated',
            messageAr: 'تم تحديث هدف التلاوة لكل دور: $limitStr',
            messageEn: 'Target recitation per turn set to: $limitStr',
            messageId: 'Target giliran membaca disetel: $limitStr oleh Host',
            icon: Icons.flag_rounded,
            customDuration: const Duration(seconds: 4),
          ));
          notifyListeners();
        }
        break;

      case TadarusControlAction.naghamGuide:
        if (pkt.participantName != null && pkt.participantName!.isNotEmpty) {
          _peerDisplayNames[pkt.senderId] = pkt.participantName!;
        }
        if (pkt.customPayload != null && pkt.customPayload!.isNotEmpty) {
          final decoded = MaqamPhrasePreset.decodeCompactWire(
            pkt.customPayload!,
            senderName: pkt.participantName,
          );
          if (decoded != null) {
            PitchMaqamAnalyzer.instance.deliverRemoteGuide(decoded);
            final maqamLabel = PitchMaqamAnalyzer.maqamName(decoded.maqam);
            final fromName = (pkt.participantName ?? '').isNotEmpty
                ? pkt.participantName!
                : 'Majlis';
            AppState.instance.showBanner(AppBannerInfo(
              id: 'nagham_guide_${pkt.ts}',
              messageAr: 'تم استلام نموذج نغمة $maqamLabel من $fromName',
              messageEn: '$fromName shared a $maqamLabel wave guide in Studio',
              messageId: '$fromName mengirim gelombang $maqamLabel ke Tarannum Studio',
              icon: Icons.graphic_eq_rounded,
              customDuration: const Duration(seconds: 5),
            ));
            notifyListeners();
          }
        }
        break;

      case TadarusControlAction.videoState:
        if (pkt.participantName != null && pkt.participantName!.isNotEmpty) {
          _peerDisplayNames[pkt.senderId] = pkt.participantName!;
        }
        _remoteVideoHints[pkt.senderId] = pkt.customPayload == '1';
        _refreshVideoState();
        break;
    }
  }

  void _notifySessionChanged() {
    _refreshSpotlightPeer();
    _sessionNotifier.notifyListeners();
  }

  // Compact 32-bit integer key: delegated to canonical QuranCoordinate
  static int wordKey(int surah, int ayah, int word0) =>
      QuranCoordinate.packWordKey(surah, ayah, word0);

  /// Ultra-compact structured error map for minimum bandwidth over WebRTC.
  static Map<String, dynamic> compactErrorMap(ReciterError e) =>
      MaglisPacket.compactErrorMap(e);

  /// Clears broadcast state when local floor claim begins.
  void clearHighlightsFrom(int startSurah, int startAyah) {
    final s = _session;
    if (s == null) return;
    s.lastBroadcastPage = null;
    s.lastBroadcastSurah = null;
    s.lastBroadcastAyah = null;
    s.lastBroadcastWord = null;
    notifyListeners();
  }

  void _onPeerJoined(String peerId) {
    AppState.instance.showMaglisPeerJoinedBanner();
    _notifySessionChanged();
  }

  void _onPeerLeft(String peerId) {
    final s = _session;
    if (s == null) return;
    final bool removedFromQueue = _tadarusQueue.remove(peerId);
    final bool reciterLeft = s.activeReciterId == peerId;
    if (reciterLeft) {
      s.activeReciterId = null;
      s.remoteWord = null;
      s.net.updateActiveFloor(null);
    }
    AppState.instance.showMaglisPeerLeftBanner();
    _notifySessionChanged();
    if (reciterLeft || removedFromQueue) {
      notifyListeners();
    }
  }

  bool get inSession => _session != null;
  String get roomCode => _session?.roomCode ?? '';
  String get localPeerId => _session?.localPeerId ?? _fallbackPeerId;
  bool get isHost => _session?.net.isHost ?? false;
  String? get roomHostPeerId => isHost ? localPeerId : null;
  String? get activeReciterId => _session?.activeReciterId;
  String? get natFailedPeer => _session?.natFailedPeer;
  int get participantCount => _session?.net.participantCount ?? 1;
  bool get isLocalReciting => inSession && _session!.isLocalReciting;
  bool get isRemoteReciting => inSession && _session!.isRemoteReciting;
  bool get isMicMuted => _session?.net.isMicMuted ?? true;
  MaglisConnectionHealth get connectionHealth => connectionHealthNotifier.value;
  int get bestRttMs {
    final s = _session;
    if (s == null) return 0;
    int best = 0;
    for (final diag in s.net.peerDiagnostics.values) {
      if (diag.rttMs > 0 && (best == 0 || diag.rttMs < best)) {
        best = diag.rttMs;
      }
    }
    return best;
  }

  void _refreshConnectionHealth() {
    final s = _session;
    if (s == null) {
      if (connectionHealthNotifier.value != MaglisConnectionHealth.disconnected) {
        connectionHealthNotifier.value = MaglisConnectionHealth.disconnected;
      }
      return;
    }
    final states = s.peers.values;
    final bool hasConnected = states.any(
      (st) =>
          st == RTCIceConnectionState.RTCIceConnectionStateConnected ||
          st == RTCIceConnectionState.RTCIceConnectionStateCompleted,
    );
    final MaglisConnectionHealth next;
    if (hasConnected) {
      next = MaglisConnectionHealth.connected;
    } else if (!s.net.hasRelayConnection ||
        states.any((st) =>
            st == RTCIceConnectionState.RTCIceConnectionStateDisconnected ||
            st == RTCIceConnectionState.RTCIceConnectionStateFailed)) {
      next = MaglisConnectionHealth.reconnecting;
    } else if (states.any((st) =>
        st == RTCIceConnectionState.RTCIceConnectionStateChecking ||
        st == RTCIceConnectionState.RTCIceConnectionStateNew)) {
      next = MaglisConnectionHealth.connecting;
    } else {
      next = MaglisConnectionHealth.waitingPeers;
    }
    if (connectionHealthNotifier.value != next) {
      connectionHealthNotifier.value = next;
    }
  }

  void _sendChatSyncToPeer(String peerId) {
    final s = _session;
    if (s == null) return;
    if (_chatMessages.isEmpty && _tadarusQueue.isEmpty && !isHost) return;
    final recent = _chatMessages.length > 25
        ? _chatMessages.sublist(_chatMessages.length - 25)
        : _chatMessages;
    s.net.sendChatSyncToPeer(peerId, {
      't': 95,
      'type': 'chat_sync',
      'u': s.localPeerId,
      'msgs': recent.map((m) => m.toJson()).toList(),
      if (_tadarusQueue.isNotEmpty) 'q': List<String>.from(_tadarusQueue),
      if (isHost) 'lim': _targetAyahCount,
    });
  }

  void _handleChatSyncPayload(Map<String, dynamic> payload) {
    final s = _session;
    if (s == null) return;
    bool changed = false;

    final rawMsgs = payload['msgs'] as List<dynamic>?;
    if (rawMsgs != null && rawMsgs.isNotEmpty) {
      final existingIds = _chatMessages.map((m) => m.id).toSet();
      int addedRemote = 0;
      for (final item in rawMsgs) {
        if (item is Map) {
          final msg = MaglisChatMessage.fromJson(
            Map<String, dynamic>.from(item),
          );
          if (msg.id.isNotEmpty &&
              msg.text.isNotEmpty &&
              !existingIds.contains(msg.id)) {
            existingIds.add(msg.id);
            _chatMessages.add(msg);
            if (msg.senderId != s.localPeerId) {
              addedRemote++;
            }
            changed = true;
          }
        }
      }
      if (addedRemote > 0) {
        _chatMessages.sort((a, b) => a.ts.compareTo(b.ts));
        if (_chatMessages.length > 80) {
          _chatMessages.removeRange(0, _chatMessages.length - 80);
        }
        unreadChatCount.value += addedRemote;
      }
    }

    final rawQueue = payload['q'] as List<dynamic>?;
    if (_tadarusQueue.isEmpty && rawQueue != null && rawQueue.isNotEmpty) {
      for (final p in rawQueue) {
        final id = p.toString();
        if (id.isNotEmpty && !_tadarusQueue.contains(id)) {
          _tadarusQueue.add(id);
          changed = true;
        }
      }
    }

    final lim = payload['lim'];
    if (!s.net.isHost && lim is int && lim != _targetAyahCount) {
      _targetAyahCount = lim;
      changed = true;
    }

    if (changed) {
      notifyListeners();
    }
  }
  final ValueNotifier<bool> localVideoEnabledNotifier = ValueNotifier<bool>(false);
  final ValueNotifier<bool> frontCameraNotifier = ValueNotifier<bool>(true);
  final ValueNotifier<Map<String, RTCVideoRenderer>> remoteVideoRenderersNotifier =
      ValueNotifier<Map<String, RTCVideoRenderer>>(const {});
  final ValueNotifier<String?> spotlightPeerIdNotifier = ValueNotifier<String?>(null);

  final Map<String, String> _peerDisplayNames = {};
  final Map<String, bool> _remoteVideoHints = {};
  StreamSubscription<void>? _videoStateSub;

  bool get isVideoEnabled => _session?.net.isVideoEnabled ?? false;
  bool get isFrontCamera => _session?.net.isFrontCamera ?? true;
  RTCVideoRenderer? get localVideoRenderer => _session?.net.localVideoRenderer;

  /// Pure deterministic spotlight selection:
  /// 1. Active reciter if streaming video (and != localPeerId)
  /// 2. Room host if streaming video
  /// 3. First remote peer actively streaming video
  static String? selectSpotlightPeerId({
    required String localPeerId,
    String? activeReciterId,
    String? hostPeerId,
    required Iterable<String> availableRemoteVideoPeerIds,
  }) {
    final candidates = availableRemoteVideoPeerIds.toList(growable: false);
    if (candidates.isEmpty) return null;
    if (activeReciterId != null &&
        activeReciterId.isNotEmpty &&
        activeReciterId != localPeerId &&
        candidates.contains(activeReciterId)) {
      return activeReciterId;
    }
    if (hostPeerId != null &&
        hostPeerId.isNotEmpty &&
        hostPeerId != localPeerId &&
        candidates.contains(hostPeerId)) {
      return hostPeerId;
    }
    return candidates.first;
  }

  String peerDisplayName(String peerId) {
    final stored = _peerDisplayNames[peerId];
    if (stored != null && stored.isNotEmpty) return stored;
    if (peerId == localPeerId) {
      final custom = AppState.instance.maglisUserName;
      if (custom.isNotEmpty) return custom;
      return isHost ? 'Host / Ustadz' : 'Saya';
    }
    final short = peerId.length >= 4 ? peerId.substring(0, 4) : peerId;
    return 'Peserta $short';
  }

  void _refreshSpotlightPeer() {
    final s = _session;
    if (s == null) {
      spotlightPeerIdNotifier.value = null;
      return;
    }
    final available = remoteVideoRenderersNotifier.value.keys;
    spotlightPeerIdNotifier.value = selectSpotlightPeerId(
      localPeerId: s.localPeerId,
      activeReciterId: s.activeReciterId,
      hostPeerId: s.net.knownHostPeerId,
      availableRemoteVideoPeerIds: available,
    );
  }

  void _refreshVideoState() {
    final s = _session;
    if (s == null) {
      localVideoEnabledNotifier.value = false;
      frontCameraNotifier.value = true;
      remoteVideoRenderersNotifier.value = const {};
      spotlightPeerIdNotifier.value = null;
      return;
    }

    localVideoEnabledNotifier.value = s.net.isVideoEnabled;
    frontCameraNotifier.value = s.net.isFrontCamera;

    final raw = s.net.remoteVideoRenderers;
    final activeMap = s.net.remoteVideoActive;
    final visible = <String, RTCVideoRenderer>{};
    raw.forEach((peerId, renderer) {
      final isTrackActive = activeMap[peerId] ?? true;
      final hintActive = _remoteVideoHints[peerId] ?? true;
      if (isTrackActive && hintActive) {
        visible[peerId] = renderer;
      }
    });
    remoteVideoRenderersNotifier.value = Map.unmodifiable(visible);
    _refreshSpotlightPeer();
    notifyListeners();
  }

  Future<bool> setVideoEnabled(bool enabled) async {
    final s = _session;
    if (s == null) return false;
    final actual = await s.net.setVideoEnabled(enabled);
    final customName = AppState.instance.maglisUserName;
    final senderName =
        customName.isNotEmpty ? customName : (isHost ? 'Host / Ustadz' : 'Peserta');
    try {
      s.net.sendTadarusControl(TadarusControlPacket(
        action: TadarusControlAction.videoState,
        senderId: localPeerId,
        participantName: senderName,
        customPayload: actual ? '1' : '0',
        ts: DateTime.now().millisecondsSinceEpoch,
      ));
    } catch (_) {}
    _refreshVideoState();
    _notifySessionChanged();
    return actual;
  }

  Future<bool> toggleVideo() async {
    return setVideoEnabled(!isVideoEnabled);
  }

  Future<bool> switchCamera() async {
    final s = _session;
    if (s == null) return false;
    final switched = await s.net.switchCamera();
    _refreshVideoState();
    return switched;
  }

  /// Disables local camera safely when the app moves into background so OS
  /// foreground-service microphone permissions stay compliant.
  Future<void> onAppBackgrounded() async {
    if (_session != null && isVideoEnabled) {
      await setVideoEnabled(false);
    }
  }

  Map<String, MaglisPeerDiagnostics> get peerDiagnostics =>
      _session?.net.peerDiagnostics ?? const {};

  Future<void> setMicMuted(bool muted) async {
    await _session?.net.setMicMuted(muted);
    _notifySessionChanged();
    notifyListeners();
  }

  Future<void> toggleMic() async {
    final next = !isMicMuted;
    await setMicMuted(next);
  }

  /// Re-establishes idle WebRTC/relay links after returning from background.
  Future<void> retryConnections() async {
    await _session?.net.retryConnections();
  }

  int get remotePage => _session?.remotePage ?? 1;
  int get remoteSurah => _session?.remoteSurah ?? 1;
  int get remoteAyah => _session?.remoteAyah ?? 1;
  int? get remoteWord => _session?.remoteWord;
  List<int> get remoteGreenWords => _session?.remoteGreenWords ?? const [];
  List<int> get remoteYellowWords => _session?.remoteYellowWords ?? const [];
  List<int> get remoteRedWords => _session?.remoteRedWords ?? const [];
  Map<String, RTCIceConnectionState> get peers =>
      _session != null ? Map.unmodifiable(_session!.peers) : const {};

  /// Verifies room existence and capacity before connecting.
  Future<MaglisJoinResult> verifyAndJoinRoom({
    required String code,
    required int page,
    required int surah,
    required int ayah,
  }) async {
    final check = await MaglisNetworkEngine.verifyRoomJoinable(code);
    if (check != MaglisJoinResult.success) {
      return check;
    }
    final started = await startSession(
      code: code,
      isHost: false,
      page: page,
      surah: surah,
      ayah: ayah,
    );
    return started ? MaglisJoinResult.success : MaglisJoinResult.error;
  }

  Future<bool> startSession({
    String? code,
    bool isHost = true,
    String? hostPrivHexOverride,
    int page = 1,
    int surah = 1,
    int ayah = 1,
  }) async {
    final int attempt = ++_startAttemptToken;
    lastStartFailure = MaglisStartFailureReason.none;
    MaglisActiveSession? pendingSession;
    try {
      final granted = await MaglisPlatform.requestPermissions()
          .timeout(const Duration(seconds: 4), onTimeout: () => true);
      if (attempt != _startAttemptToken) {
        lastStartFailure = MaglisStartFailureReason.cancelled;
        return false;
      }
      if (!granted) {
        lastStartFailure = MaglisStartFailureReason.micPermissionDenied;
        return false;
      }

      while (_leavingFuture != null) {
        await _leavingFuture!.timeout(const Duration(seconds: 2), onTimeout: () {});
      }
      await leaveSession(
        resetHardwareAudio: false,
        restoreMode: false,
        explicitUserExit: false,
      ).timeout(const Duration(seconds: 2), onTimeout: () {});

      if (attempt != _startAttemptToken) {
        lastStartFailure = MaglisStartFailureReason.cancelled;
        return false;
      }

      final sessionPeerId = MaglisCrypto.randomHex32().substring(0, 10);
      _fallbackPeerId = sessionPeerId;
      final sessionRoomCode = (code != null && code.trim().isNotEmpty)
          ? normalizeArabicDigits(code.trim())
          : (10000 + Random.secure().nextInt(90000)).toString();

      final existingCont = AppState.instance.maglisContinuity;
      final String? hostPrivHex = isHost
          ? ((hostPrivHexOverride != null && hostPrivHexOverride.isNotEmpty)
              ? hostPrivHexOverride
              : (existingCont != null &&
                      existingCont.roomCode == sessionRoomCode &&
                      existingCont.hostPrivHex != null &&
                      existingCont.hostPrivHex!.isNotEmpty
                  ? existingCont.hostPrivHex
                  : MaglisCrypto.randomHex32()))
          : null;

      late final MaglisActiveSession session;
      final net = MaglisNetworkEngine(
        roomCode: sessionRoomCode,
        localPeerId: sessionPeerId,
        isHost: isHost,
        hostPrivHex: hostPrivHex,
        onBuildSnapshot: _buildSnapshot,
        onParticipantJoined: _onPeerJoined,
        onParticipantLeft: _onPeerLeft,
        onPeerChannelOpened: _sendChatSyncToPeer,
        onChatSyncReceived: _handleChatSyncPayload,
        onRelayConnected: () {
          if (_session == session) {
            _refreshConnectionHealth();
            _notifySessionChanged();
          }
        },
      );

      session = MaglisActiveSession(
        roomCode: sessionRoomCode,
        localPeerId: sessionPeerId,
        isHost: isHost,
        net: net,
        remotePage: page,
        remoteSurah: surah,
        remoteAyah: ayah,
      );
      pendingSession = session;
      _pendingSession = session;
      unawaited(_videoStateSub?.cancel());
      _videoStateSub = net.onVideoStateChanged.listen((_) {
        if (_session != session) return;
        _refreshVideoState();
      });

      session.pktSub = net.onPacket.listen(_handleIncomingPacket);
      session.stateSub = net.onPeerStates.listen((map) {
        if (_session != session) return;
        session.peers = map;
        _refreshConnectionHealth();
        _notifySessionChanged();
      });
      session.natSub = net.onNatFailure.listen((peerId) {
        if (_session != session) return;
        if (session.natFailedPeer != peerId) {
          session.natFailedPeer = peerId;
          _refreshConnectionHealth();
          _notifySessionChanged();
        }
      });
      session.participantSub = net.onParticipantCount.listen((_) {
        if (_session != session) return;
        _refreshConnectionHealth();
        _notifySessionChanged();
      });
      session.chatSub = net.onChatMessage.listen((msg) {
        if (_session != session) return;
        if (_chatMessages.any((existing) => existing.id == msg.id)) return;
        _chatMessages.add(msg);
        if (_chatMessages.length > 80) {
          _chatMessages.removeRange(0, _chatMessages.length - 80);
        }
        unreadChatCount.value++;
        latestIncomingChat.value = msg;
        notifyListeners();
      });
      session.tadarusSub = net.onTadarusControl.listen((ctrlPkt) {
        if (_session != session) return;
        _handleTadarusControl(ctrlPkt);
      });

      // Connect and establish room presence across relays without flashing active session UI prematurely
      await net.start().timeout(const Duration(seconds: 7));

      if (attempt != _startAttemptToken) {
        lastStartFailure = MaglisStartFailureReason.cancelled;
        if (_pendingSession == session) _pendingSession = null;
        pendingSession = null;
        await session.dispose().timeout(const Duration(seconds: 2), onTimeout: () {});
        return false;
      }

      if (_pendingSession == session) {
        _pendingSession = null;
      }
      pendingSession = null;
      _session = session;

      // Only enter session UI once startup handshake completes!
      final mappedPage = MushafProvider.instance.getPageForAyah(
            AppState.instance.lastSurah,
            AppState.instance.lastAyah,
          ) ??
          page;
      AppState.instance.enterMaglisSession(mappedPage);
      QuranStudyService.instance.beginMajlisReport(
        roomCode: sessionRoomCode,
        hostName: AppState.instance.maglisUserName,
        surah: surah,
        ayah: ayah,
        page: mappedPage,
      );
      unawaited(AppState.instance.saveMaglisContinuity(
        roomCode: sessionRoomCode,
        isHost: isHost,
        hostPrivHex: hostPrivHex,
        page: mappedPage,
        surah: surah,
        ayah: ayah,
      ));
      _refreshConnectionHealth();

      _notifySessionChanged();
      notifyListeners();
      return true;
    } catch (e, st) {
      debugPrint('Maglis startSession failed: $e\n$st');
      if (attempt != _startAttemptToken) {
        lastStartFailure = MaglisStartFailureReason.cancelled;
      } else if (e is TimeoutException) {
        lastStartFailure = MaglisStartFailureReason.timeout;
      } else if (e is SocketException) {
        lastStartFailure = e.message.toLowerCase().contains('internet')
            ? MaglisStartFailureReason.offline
            : MaglisStartFailureReason.relayUnavailable;
      } else {
        lastStartFailure = MaglisStartFailureReason.unknown;
      }
      final stalePending = _pendingSession == pendingSession ? pendingSession : null;
      if (stalePending != null) {
        _pendingSession = null;
        await stalePending
            .dispose()
            .timeout(const Duration(seconds: 2), onTimeout: () {});
      }
      await leaveSession(
        resetHardwareAudio: true,
        restoreMode: false,
        explicitUserExit: false,
      ).timeout(const Duration(seconds: 3), onTimeout: () {});
      return false;
    }
  }

  /// WhatsApp-style 1-tap session rejoin using saved [MaglisContinuityInfo].
  Future<MaglisJoinResult> rejoinSavedSession() async {
    final cont = AppState.instance.maglisContinuity;
    if (cont == null || inSession || isRejoiningNotifier.value) {
      return MaglisJoinResult.error;
    }
    isRejoiningNotifier.value = true;
    try {
      final int page = MushafProvider.instance.getPageForAyah(
            AppState.instance.lastSurah,
            AppState.instance.lastAyah,
          ) ??
          cont.page;
      if (cont.isHost) {
        final ok = await startSession(
          code: cont.roomCode,
          isHost: true,
          hostPrivHexOverride: cont.hostPrivHex,
          page: page,
          surah: cont.surah,
          ayah: cont.ayah,
        );
        return ok ? MaglisJoinResult.success : MaglisJoinResult.error;
      } else {
        return await verifyAndJoinRoom(
          code: cont.roomCode,
          page: page,
          surah: cont.surah,
          ayah: cont.ayah,
        );
      }
    } finally {
      isRejoiningNotifier.value = false;
    }
  }

  /// Rejoins saved [MaglisContinuityInfo] and displays unified banner feedback.
  Future<MaglisJoinResult> rejoinSavedSessionWithBanner({
    bool showSuccessBanner = true,
  }) async {
    final app = AppState.instance;
    final cont = app.maglisContinuity;
    if (cont == null || cont.isExpired) {
      await app.clearMaglisContinuity();
      return MaglisJoinResult.notFound;
    }
    final result = await rejoinSavedSession();
    if (result == MaglisJoinResult.success) {
      if (showSuccessBanner) {
        app.showBanner(
          AppBannerInfo(
            id: 'maglis_rejoined_ok',
            messageAr: 'تمت العودة للمجلس ${cont.roomCode}',
            messageEn: 'Rejoined Majlis ${cont.roomCode}',
            messageId: 'Berhasil masuk kembali ke Majlis ${cont.roomCode}',
            icon: Icons.check_circle_rounded,
            customDuration: const Duration(seconds: 2),
          ),
        );
      }
      return MaglisJoinResult.success;
    }
    if (result == MaglisJoinResult.notFound) {
      await app.clearMaglisContinuity();
      app.showBanner(
        AppBannerInfo(
          id: 'maglis_continuity_ended',
          messageAr: 'انتهى المجلس ${cont.roomCode}',
          messageEn: 'Majlis ${cont.roomCode} has ended',
          messageId: 'Majlis ${cont.roomCode} sudah berakhir',
          icon: Icons.info_outline_rounded,
        ),
      );
      return MaglisJoinResult.notFound;
    }
    if (result == MaglisJoinResult.full) {
      app.showBanner(
        AppBannerInfo(
          id: 'maglis_continuity_full',
          messageAr: 'غرفة المجلس مكتملة حالياً',
          messageEn: 'Majlis room is currently full',
          messageId: 'Ruang Majlis sedang penuh',
          icon: Icons.groups_rounded,
        ),
      );
      return MaglisJoinResult.full;
    }
    app.showBanner(
      AppBannerInfo(
        id: 'maglis_continuity_retry',
        messageAr: 'تعذر الاتصال، تحقق من الإنترنت ثم حاول مجدداً',
        messageEn: 'Unable to reconnect. Check internet and tap Rejoin again.',
        messageId: 'Gagal menyambung ulang. Cek internet lalu ketuk Gabung lagi.',
        icon: Icons.wifi_off_rounded,
      ),
    );
    return result;
  }

  MaglisPacket _buildSnapshot() {
    final s = _session;
    return MaglisPacket(
      type: MaglisPacketType.snapshot,
      seq: s != null ? ++s.seq : 1,
      senderId: localPeerId,
      page: s?.remotePage ?? 1,
      surah: s?.remoteSurah ?? 1,
      ayah: s?.remoteAyah ?? 1,
      activeWord: s?.remoteWord,
      greenWords: s?.remoteGreenWords ?? const [],
      yellowWords: s?.remoteYellowWords ?? const [],
      redWords: s?.remoteRedWords ?? const [],
      activeReciterId: s?.activeReciterId,
      cumulative: onGetSnapshotCumulativeMap?.call(),
      errors: null,
      ts: DateTime.now().millisecondsSinceEpoch,
    );
  }

  void _handleIncomingPacket(MaglisPacket pkt) {
    final s = _session;
    if (s == null) return;

    if (pkt.type == MaglisPacketType.ping ||
        pkt.type == MaglisPacketType.pong) {
      return;
    }

    final now = DateTime.now().millisecondsSinceEpoch;

    // 1. Preemption & Local-Reciter Shield:
    // Evaluate BEFORE merging words/errors so stale in-flight packets from a
    // preempted reciter (or a passive listener's DataChannel snapshot) never
    // overwrite the new reciter's cleared highlights or kill their active recording.
    if (s.isLocalReciting && pkt.type != MaglisPacketType.floorClaim) {
      // Background connection snapshots must NEVER preempt the local reciter.
      if (pkt.type == MaglisPacketType.snapshot) {
        if (pkt.cumulative != null && pkt.cumulative!.isNotEmpty) {
          final currentKeyPrefix =
              QuranCoordinate.packWordKey(s.remoteSurah, s.remoteAyah, 0);
          final priorOnly = <String, int>{};
          pkt.cumulative!.forEach((k, v) {
            final parsed = int.tryParse(k, radix: 16);
            if (parsed != null && parsed < currentKeyPrefix) {
              priorOnly[k] = v;
            }
          });
          if (priorOnly.isNotEmpty) {
            onRemoteRecitationProgress?.call(
              surah: s.remoteSurah,
              ayah: s.remoteAyah,
              cumulative: priorOnly,
              isReciting: true,
            );
          }
        }
        return;
      }

      if (pkt.activeReciterId != null && pkt.activeReciterId != s.localPeerId) {
        final localClaimAge = now - s.localFloorClaimTs;
        if (localClaimAge >= 0 && localClaimAge < 1500) {
          // Stale in-flight packet from the previous reciter sent before our
          // floorClaim reached them. Re-assert our floorClaim (rate-limited to
          // once per 300ms) so their device is forced to stop immediately!
          if ((now - s.lastPreemptionRemindTs) >= 300) {
            s.lastPreemptionRemindTs = now;
            final remindTs = s.lastFloorClaimRemoteOriginTs > 0
                ? s.lastFloorClaimRemoteOriginTs
                : now;
            s.net.sendPacket(
              MaglisPacket(
                type: MaglisPacketType.floorClaim,
                seq: ++s.seq,
                senderId: s.localPeerId,
                page: s.remotePage,
                surah: s.remoteSurah,
                ayah: s.remoteAyah,
                activeReciterId: s.localPeerId,
                ts: remindTs,
              ),
            );
            s.net.sendSignalFast('floor_claim', data: {
              'page': s.remotePage,
              'surah': s.remoteSurah,
              'ayah': s.remoteAyah,
              'seq': s.seq,
              'ts': remindTs,
            });
          }
          return;
        }
        // Fail-safe: Another peer is genuinely reciting after the grace window
        // (e.g., their floorClaim packet was dropped on a lossy link). Yield floor!
        s.recitationSyncTimer?.cancel();
        s.recitationSyncTimer = null;
        s.floorClaimHedgeTimer1?.cancel();
        s.floorClaimHedgeTimer1 = null;
        s.floorClaimHedgeTimer2?.cancel();
        s.floorClaimHedgeTimer2 = null;
        s.activeReciterId = pkt.activeReciterId;
        s.lastFloorClaimTs = now;
        s.net.updateActiveFloor(pkt.activeReciterId);
        onRemoteFloorClaimed?.call(pkt.surah, pkt.ayah);
      } else {
        return;
      }
    }

    // 2. Listener Preemption Fence:
    // If Peer B just claimed the floor, drop any late in-flight recitationUpdate
    // packets arriving from Peer A within the 1500ms transition window.
    if (pkt.type == MaglisPacketType.recitationUpdate &&
        s.activeReciterId != null &&
        pkt.senderId != s.activeReciterId &&
        (now - s.lastFloorClaimTs) >= 0 &&
        (now - s.lastFloorClaimTs) < 1500) {
      return;
    }

    // 3. Deduplicate dual-path (DataChannel + Nostr + hedged re-transmits + mesh relay) arrival for floorClaim
    // BEFORE merging words or clearing highlights so a late copy never rolls back the verse position,
    // wipes highlights after the reciter already advanced, or re-locks a floor that was already released.
    if (pkt.type == MaglisPacketType.floorClaim) {
      final bool isSameClaimByTimestamp =
          pkt.ts > 0 && pkt.ts == s.lastFloorClaimRemoteOriginTs;
      final lastReleaseTs = s.lastFloorReleaseOriginTsByPeer[pkt.senderId] ?? 0;
      final bool isAlreadyReleasedClaim =
          pkt.ts > 0 && lastReleaseTs > 0 && pkt.ts <= lastReleaseTs;
      final bool isRecentDuplicateFromActiveReciter =
          s.activeReciterId == pkt.senderId &&
              s.remoteSurah == pkt.surah &&
              s.remoteAyah == pkt.ayah &&
              (now - s.lastFloorClaimTs).abs() < 2000;
      if (isSameClaimByTimestamp ||
          isAlreadyReleasedClaim ||
          isRecentDuplicateFromActiveReciter) {
        return;
      }
    }

    // 4. Protect active recitation cursor from third-party background connection snapshots:
    // If we are already tracking an active reciter, a snapshot from a different peer
    // (e.g. a 3rd or 4th peer whose DataChannel just opened) must only merge cumulative history,
    // never overwrite the live reciter's ID or verse cursor.
    if (pkt.type == MaglisPacketType.snapshot &&
        s.activeReciterId != null &&
        pkt.senderId != s.activeReciterId &&
        pkt.activeReciterId != s.activeReciterId) {
      if (pkt.cumulative != null && pkt.cumulative!.isNotEmpty) {
        onRemoteRecitationProgress?.call(
          surah: s.remoteSurah,
          ayah: s.remoteAyah,
          cumulative: pkt.cumulative,
          isReciting: false,
        );
      }
      return;
    }

    final bool cumulativeChanged =
        (pkt.cumulative != null && pkt.cumulative!.isNotEmpty);

    Map<int, List<ReciterError>>? parsedWordErrors;
    if (pkt.errors != null && pkt.errors!.isNotEmpty) {
      parsedWordErrors = <int, List<ReciterError>>{};
      pkt.errors!.forEach((k, list) {
        int? w0;
        final key = int.tryParse(k, radix: 16);
        if (key != null) {
          final (sNum, aNum, word0) = QuranCoordinate.unpackWordKey(key);
          if (sNum == pkt.surah && aNum == pkt.ayah) {
            w0 = word0;
          }
        } else {
          w0 = int.tryParse(k);
        }
        if (w0 != null) {
          parsedWordErrors![w0] = list
              .map((m) => MaglisPacket.decodeError(m as Map))
              .toList();
        }
      });
    }

    switch (pkt.type) {
      case MaglisPacketType.floorClaim:
        if (pkt.senderId != s.localPeerId) {
          if (s.isLocalReciting) {
            // TRUE GLARE DETECTION (Clock-Skew Immune):
            // Measure how long the LOCAL user has been reciting using strictly local time.
            // Only apply deterministic tiebreak if the local user ALSO pressed Record
            // within the last 500ms (true simultaneous button press).
            // For deliberate takeovers (local user has been recording >= 500ms),
            // the new remote claim ALWAYS wins regardless of peer ID ordering.
            final localRecitingAge = now - s.localFloorClaimTs;
            final isSimultaneousGlare =
                localRecitingAge >= 0 && localRecitingAge < 500;

            if (isSimultaneousGlare) {
              final localWins = s.localPeerId.compareTo(pkt.senderId) < 0;
              if (localWins) {
                s.net.sendPacket(
                  MaglisPacket(
                    type: MaglisPacketType.floorClaim,
                    seq: ++s.seq,
                    senderId: s.localPeerId,
                    page: s.remotePage,
                    surah: s.remoteSurah,
                    ayah: s.remoteAyah,
                    activeReciterId: s.localPeerId,
                    ts: s.lastFloorClaimRemoteOriginTs > 0
                        ? s.lastFloorClaimRemoteOriginTs
                        : now,
                  ),
                );
                return;
              }
            }
            // DELIBERATE TAKEOVER or lost glare: yield floor to the remote peer
            s.recitationSyncTimer?.cancel();
            s.recitationSyncTimer = null;
            s.floorClaimHedgeTimer1?.cancel();
            s.floorClaimHedgeTimer1 = null;
            s.floorClaimHedgeTimer2?.cancel();
            s.floorClaimHedgeTimer2 = null;
          }
        }
        s.activeReciterId = pkt.senderId;
        s.lastFloorClaimTs = now;
        s.lastFloorClaimRemoteOriginTs = pkt.ts;
        s.net.updateActiveFloor(pkt.senderId);
        s.remotePage = pkt.page;
        s.remoteSurah = pkt.surah;
        s.remoteAyah = pkt.ayah;
        final int remoteWord = pkt.activeWord ?? 0;
        s.remoteWord = remoteWord;
        s.remoteGreenWords = List<int>.from(pkt.greenWords)..sort();
        s.remoteYellowWords = List<int>.from(pkt.yellowWords)..sort();
        s.remoteRedWords = List<int>.from(pkt.redWords)..sort();

        if (pkt.senderId != s.localPeerId) {
          onRemoteFloorClaimed?.call(pkt.surah, pkt.ayah);
        }
        clearHighlightsFrom(pkt.surah, pkt.ayah);

        _notifySessionChanged();
        notifyListeners();
        onSyncMushafUI?.call(pkt.page, pkt.surah, pkt.ayah);
        if (pkt.senderId != s.localPeerId) {
          onRemoteRecitationProgress?.call(
            surah: pkt.surah,
            ayah: pkt.ayah,
            activeWord: remoteWord,
            greenWords: pkt.greenWords,
            yellowWords: pkt.yellowWords,
            redWords: pkt.redWords,
            errors: parsedWordErrors,
            cumulative: pkt.cumulative,
            isReciting: true,
          );
        }
        break;

      case MaglisPacketType.floorRelease:
        if (pkt.ts > 0) {
          s.lastFloorReleaseOriginTsByPeer[pkt.senderId] = pkt.ts;
        }
        if (s.activeReciterId == pkt.senderId) {
          s.activeReciterId = null;
          s.remoteWord = null;
          s.net.updateActiveFloor(null);
          _notifySessionChanged();
          notifyListeners();
          onRemoteRecitationProgress?.call(
            surah: s.remoteSurah,
            ayah: s.remoteAyah,
            activeWord: null,
            isReciting: false,
          );
        }
        break;

      case MaglisPacketType.recitationUpdate:
        final bool pageChanged = s.remotePage != pkt.page;
        final bool ayahChanged =
            pkt.surah != s.remoteSurah || pkt.ayah != s.remoteAyah;

        final newGreenList = List<int>.from(pkt.greenWords)..sort();
        final newYellowList = List<int>.from(pkt.yellowWords)..sort();
        final newRedList = List<int>.from(pkt.redWords)..sort();

        final bool wordsChanged =
            !listEquals(s.remoteGreenWords, newGreenList) ||
                !listEquals(s.remoteYellowWords, newYellowList) ||
                !listEquals(s.remoteRedWords, newRedList);

        final bool posChanged = pageChanged ||
            ayahChanged ||
            s.remoteWord != pkt.activeWord ||
            s.activeReciterId != pkt.senderId;

        if (!posChanged && !wordsChanged && !cumulativeChanged) {
          return;
        }

        final bool reciterChanged = s.activeReciterId != pkt.senderId;
        s.activeReciterId = pkt.senderId;
        s.net.updateActiveFloor(pkt.senderId);
        s.remotePage = pkt.page;
        s.remoteSurah = pkt.surah;
        s.remoteAyah = pkt.ayah;
        s.remoteWord = pkt.activeWord;
        s.remoteGreenWords = newGreenList;
        s.remoteYellowWords = newYellowList;
        s.remoteRedWords = newRedList;

        if (reciterChanged) {
          _notifySessionChanged();
        }
        notifyListeners();
        if (pageChanged) {
          onSyncMushafUI?.call(pkt.page, pkt.surah, pkt.ayah);
        }
        if (pkt.senderId != s.localPeerId) {
          onRemoteRecitationProgress?.call(
            surah: pkt.surah,
            ayah: pkt.ayah,
            activeWord: pkt.activeWord,
            greenWords: pkt.greenWords,
            yellowWords: pkt.yellowWords,
            redWords: pkt.redWords,
            errors: parsedWordErrors,
            cumulative: pkt.cumulative,
            isReciting: true,
          );
        }
        break;

      case MaglisPacketType.snapshot:
        if (pkt.activeReciterId != null) {
          s.activeReciterId = pkt.activeReciterId;
          s.net.updateActiveFloor(pkt.activeReciterId);
          s.remotePage = pkt.page;
          s.remoteSurah = pkt.surah;
          s.remoteAyah = pkt.ayah;
          s.remoteWord = pkt.activeWord;
          s.remoteGreenWords = List<int>.from(pkt.greenWords)..sort();
          s.remoteYellowWords = List<int>.from(pkt.yellowWords)..sort();
          s.remoteRedWords = List<int>.from(pkt.redWords)..sort();
          _notifySessionChanged();
          notifyListeners();
          onSyncMushafUI?.call(pkt.page, pkt.surah, pkt.ayah);
          if (pkt.activeReciterId != s.localPeerId) {
            onRemoteRecitationProgress?.call(
              surah: pkt.surah,
              ayah: pkt.ayah,
              activeWord: pkt.activeWord,
              greenWords: pkt.greenWords,
              yellowWords: pkt.yellowWords,
              redWords: pkt.redWords,
              errors: parsedWordErrors,
              cumulative: pkt.cumulative,
              isReciting: true,
            );
          }
        } else {
          if (s.isLocalReciting) break;
          if (cumulativeChanged) {
            notifyListeners();
            if (pkt.cumulative != null && pkt.cumulative!.isNotEmpty) {
              onRemoteRecitationProgress?.call(
                surah: s.remoteSurah,
                ayah: s.remoteAyah,
                cumulative: pkt.cumulative,
                isReciting: false,
              );
            }
          }
        }
        break;

      case MaglisPacketType.ping:
      case MaglisPacketType.pong:
        return;
    }
  }

  /// Called when the local user presses Record to start reciting
  Future<void> claimFloor({
    required int page,
    required int surah,
    required int ayah,
    int activeWord = 0,
  }) async {
    final s = _session;
    if (s == null) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    s.localFloorClaimTs = now;
    s.lastFloorClaimTs = now;
    s.lastFloorClaimRemoteOriginTs = now;
    s.lastPreemptionRemindTs = now;
    s.activeReciterId = s.localPeerId;
    s.net.updateActiveFloor(s.localPeerId);
    unawaited(setMicMuted(false));
    s.remotePage = page;
    s.remoteSurah = surah;
    s.remoteAyah = ayah;
    s.remoteWord = activeWord;
    s.remoteGreenWords = const [];
    s.remoteYellowWords = const [];
    s.remoteRedWords = const [];

    // Clear broadcast state from [surah, ayah] onwards so stale highlights
    // from a previous reciter are never re-broadcast by recitationSyncTimer.
    clearHighlightsFrom(surah, ayah);
    s.lastBroadcastPage = null;
    s.lastBroadcastSurah = null;
    s.lastBroadcastAyah = null;
    s.lastBroadcastWord = null;

    final claimSeq = ++s.seq;
    s.net.sendPacket(
      MaglisPacket(
        type: MaglisPacketType.floorClaim,
        seq: claimSeq,
        senderId: s.localPeerId,
        page: page,
        surah: surah,
        ayah: ayah,
        activeWord: activeWord,
        activeReciterId: s.localPeerId,
        ts: now,
      ),
    );
    s.net.sendSignalFast('floor_claim', data: {
      'page': page,
      'surah': surah,
      'ayah': ayah,
      'activeWord': activeWord,
      'seq': claimSeq,
      'ts': now,
    });

    // Hedged 250ms & 650ms floorClaim re-transmits over DataChannel defeat mobile packet loss
    // and ensure a preempted reciter ALWAYS stops recording immediately.
    // Peers that already received the first packet deduplicate these via `lastFloorClaimRemoteOriginTs == now`.
    s.floorClaimHedgeTimer1?.cancel();
    s.floorClaimHedgeTimer2?.cancel();
    s.floorClaimHedgeTimer1 = Timer(const Duration(milliseconds: 250), () {
      if (_session == s &&
          s.isLocalReciting &&
          s.lastFloorClaimRemoteOriginTs == now) {
        s.net.sendPacket(
          MaglisPacket(
            type: MaglisPacketType.floorClaim,
            seq: claimSeq,
            senderId: s.localPeerId,
            page: s.remotePage,
            surah: s.remoteSurah,
            ayah: s.remoteAyah,
            activeWord: s.remoteWord,
            activeReciterId: s.localPeerId,
            ts: now,
          ),
        );
      }
    });
    s.floorClaimHedgeTimer2 = Timer(const Duration(milliseconds: 650), () {
      if (_session == s &&
          s.isLocalReciting &&
          s.lastFloorClaimRemoteOriginTs == now) {
        s.net.sendPacket(
          MaglisPacket(
            type: MaglisPacketType.floorClaim,
            seq: claimSeq,
            senderId: s.localPeerId,
            page: s.remotePage,
            surah: s.remoteSurah,
            ayah: s.remoteAyah,
            activeWord: s.remoteWord,
            activeReciterId: s.localPeerId,
            ts: now,
          ),
        );
      }
    });

    // Periodic 2.5s recitation state sync: heals any packet dropped over cellular/VPN
    s.recitationSyncTimer?.cancel();
    int syncTicks = 0;
    s.recitationSyncTimer =
        Timer.periodic(const Duration(milliseconds: 2500), (_) {
      if (_session != s || !s.isLocalReciting) return;
      syncTicks++;
      final bool includeCumulative = (syncTicks % 3 == 0);

      Map<String, int>? cumulativeMap;
      if (includeCumulative) {
        cumulativeMap = onGetSnapshotCumulativeMap?.call();
      }

      s.net.sendPacket(
        MaglisPacket(
          type: MaglisPacketType.recitationUpdate,
          seq: ++s.seq,
          senderId: s.localPeerId,
          page: s.remotePage,
          surah: s.remoteSurah,
          ayah: s.remoteAyah,
          activeWord: s.remoteWord,
          greenWords: s.remoteGreenWords,
          yellowWords: s.remoteYellowWords,
          redWords: s.remoteRedWords,
          activeReciterId: s.localPeerId,
          cumulative: cumulativeMap,
          errors: null,
          ts: DateTime.now().millisecondsSinceEpoch,
        ),
      );
    });

    _notifySessionChanged();
    notifyListeners();
  }

  /// Called when the local user stops recording
  Future<void> releaseFloor({
    required int page,
    required int surah,
    required int ayah,
  }) async {
    final s = _session;
    if (s == null) return;
    s.recitationSyncTimer?.cancel();
    s.recitationSyncTimer = null;
    s.floorClaimHedgeTimer1?.cancel();
    s.floorClaimHedgeTimer1 = null;
    s.floorClaimHedgeTimer2?.cancel();
    s.floorClaimHedgeTimer2 = null;
    if (s.activeReciterId == s.localPeerId) {
      final now = DateTime.now().millisecondsSinceEpoch;
      s.activeReciterId = null;
      s.localFloorClaimTs = 0;
      s.lastFloorReleaseOriginTsByPeer[s.localPeerId] = now;
      s.net.updateActiveFloor(null);

      final releaseSeq = ++s.seq;
      s.net.sendPacket(
        MaglisPacket(
          type: MaglisPacketType.floorRelease,
          seq: releaseSeq,
          senderId: s.localPeerId,
          page: page,
          surah: surah,
          ayah: ayah,
          ts: now,
        ),
      );
      s.net.sendSignalFast('floor_release', data: {
        'page': page,
        'surah': surah,
        'ayah': ayah,
        'seq': releaseSeq,
        'ts': now,
      });
      _notifySessionChanged();
      notifyListeners();
    }
  }

  /// Broadcasts live recitation position and word highlights (green/yellow/red).
  /// Strictly transmits only DELTAS (newly colored words) and transmits each Tajweed error ONCE
  /// to achieve the absolute minimum packet size and network bandwidth.
  void broadcastRecitation({
    required int page,
    required int surah,
    required int ayah,
    int? activeWord,
    List<int> greenWords = const [],
    List<int> yellowWords = const [],
    List<int> redWords = const [],
    Map<int, List<ReciterError>>? errors,
  }) {
    final s = _session;
    if (s == null || s.activeReciterId != s.localPeerId) return;

    final sortedGreen = List<int>.from(greenWords)..sort();
    final sortedYellow = List<int>.from(yellowWords)..sort();
    final sortedRed = List<int>.from(redWords)..sort();

    // Serialize active errors strictly once per word
    final serializedErrors = MaglisPacket.serializeErrors(
      surah,
      ayah,
      errors,
    );

    s.remotePage = page;
    s.remoteSurah = surah;
    s.remoteAyah = ayah;
    s.remoteWord = activeWord;

    // Deduplication check:
    final bool pageOrVerseChanged = page != s.lastBroadcastPage ||
        surah != s.lastBroadcastSurah ||
        ayah != s.lastBroadcastAyah;

    final bool cursorMoved = activeWord != s.lastBroadcastWord;

    final bool wordsChanged = !listEquals(sortedGreen, s.remoteGreenWords) ||
        !listEquals(sortedYellow, s.remoteYellowWords) ||
        !listEquals(sortedRed, s.remoteRedWords);

    final bool errorsChanged =
        serializedErrors != null && serializedErrors.isNotEmpty;

    if (!pageOrVerseChanged &&
        !cursorMoved &&
        !wordsChanged &&
        !errorsChanged) {
      return; // Absolute zero packets sent if reciter pauses or stays on current word!
    }

    s.lastBroadcastPage = page;
    s.lastBroadcastSurah = surah;
    s.lastBroadcastAyah = ayah;
    s.lastBroadcastWord = activeWord;

    s.remoteGreenWords = sortedGreen;
    s.remoteYellowWords = sortedYellow;
    s.remoteRedWords = sortedRed;

    if (pageOrVerseChanged) {
      QuranStudyService.instance.updateMajlisProgress(
        surah: surah,
        ayah: ayah,
        page: page,
        ayahsCompleted: _sessionCompletedAyahs,
      );
    }

    s.net.sendPacket(
      MaglisPacket(
        type: MaglisPacketType.recitationUpdate,
        seq: ++s.seq,
        senderId: s.localPeerId,
        page: page,
        surah: surah,
        ayah: ayah,
        activeWord: activeWord,
        greenWords: sortedGreen,
        yellowWords: sortedYellow,
        redWords: sortedRed,
        activeReciterId: s.localPeerId,
        errors: serializedErrors,
        ts: DateTime.now().millisecondsSinceEpoch,
      ),
      throttle: true,
    );
  }

  Future<void> leaveSession({
    bool resetHardwareAudio = true,
    bool restoreMode = true,
    bool explicitUserExit = true,
  }) {
    if (restoreMode) {
      try {
        AppState.instance.exitMaglisSession();
      } catch (_) {}
    }

    if (explicitUserExit) {
      unawaited(AppState.instance.clearMaglisContinuity());
    }

    if (_leavingFuture != null) {
      return _leavingFuture!;
    }

    final oldSession = _session;
    if (oldSession == null) {
      _refreshConnectionHealth();
      return Future.value();
    }

    if (!explicitUserExit) {
      unawaited(AppState.instance.touchMaglisContinuity(
        page: oldSession.remotePage,
        surah: oldSession.remoteSurah,
        ayah: oldSession.remoteAyah,
      ));
    }

    final completer = Completer<void>();
    _leavingFuture = completer.future;

    () async {
      _isLeaving = true;
      unawaited(_videoStateSub?.cancel());
      _videoStateSub = null;
      _remoteVideoHints.clear();
      _peerDisplayNames.clear();
      localVideoEnabledNotifier.value = false;
      frontCameraNotifier.value = true;
      remoteVideoRenderersNotifier.value = const {};
      spotlightPeerIdNotifier.value = null;
      try {
        await onBeforeSessionDisposed?.call();
      } catch (_) {}

      _session = null;
      connectionHealthNotifier.value = MaglisConnectionHealth.disconnected;
      unawaited(QuranStudyService.instance.finishMajlisReport());
      _chatMessages.clear();
      _tadarusQueue.clear();
      unreadChatCount.value = 0;
      latestIncomingChat.value = null;
      onSessionEnded?.call();
      onRemoteRecitationProgress?.call(
        surah: 1,
        ayah: 1,
        isReciting: false,
      );

      try {
        await oldSession
            .dispose()
            .timeout(const Duration(seconds: 2), onTimeout: () {});
      } catch (_) {
      } finally {
        if (resetHardwareAudio) {
          try {
            await MaglisPlatform.resetAudio()
                .timeout(const Duration(seconds: 2), onTimeout: () {});
          } catch (_) {}
        }
        _isLeaving = false;
        _leavingFuture = null;
        if (!completer.isCompleted) {
          completer.complete();
        }
        _notifySessionChanged();
        notifyListeners();
      }
    }();

    return completer.future;
  }
}
