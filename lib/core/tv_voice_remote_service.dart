import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:record/record.dart';

import 'app_state.dart';
import 'highlighting_controller.dart';
import 'platform_utils.dart';

/// Intent resolved from a Smart TV remote Voice / Search / Record button.
enum RemoteVoiceTriggerIntent { search, recite, stop }

/// Pure testable state machine supporting both single-click toggle and
/// long-press Push-to-Talk (`>= 700ms`) on Smart TV voice remote buttons.
class RemoteVoiceKeyStateMachine {
  final Duration pushToTalkHoldThreshold;
  final DateTime Function() _now;
  final Map<int, DateTime> _pressedAt = <int, DateTime>{};
  final Map<int, bool> _wasActiveOnDown = <int, bool>{};

  RemoteVoiceKeyStateMachine({
    this.pushToTalkHoldThreshold = const Duration(milliseconds: 700),
    DateTime Function()? nowProvider,
  }) : _now = nowProvider ?? DateTime.now;

  /// Processes a remote key event and returns the action to perform, or `null` if no action.
  RemoteVoiceTriggerIntent? handleKeyEvent({
    required int keyCode,
    required String action, // 'down', 'up', 'tap'
    required bool isVoiceActiveNow,
    required TvRemoteMicAction configuredAction,
    required bool isHomeScreen,
    bool isSearchKey = false,
    bool isRecordKey = false,
  }) {
    if (action == 'tap') {
      return isVoiceActiveNow
          ? RemoteVoiceTriggerIntent.stop
          : _resolveStartIntent(
              configuredAction: configuredAction,
              isHomeScreen: isHomeScreen,
              isSearchKey: isSearchKey,
              isRecordKey: isRecordKey,
            );
    }

    if (action == 'down') {
      _pressedAt[keyCode] = _now();
      _wasActiveOnDown[keyCode] = isVoiceActiveNow;
      if (isVoiceActiveNow) {
        return RemoteVoiceTriggerIntent.stop;
      }
      return _resolveStartIntent(
        configuredAction: configuredAction,
        isHomeScreen: isHomeScreen,
        isSearchKey: isSearchKey,
        isRecordKey: isRecordKey,
      );
    }

    if (action == 'up') {
      final pressedTime = _pressedAt.remove(keyCode);
      final wasActive = _wasActiveOnDown.remove(keyCode) ?? false;
      if (wasActive || pressedTime == null) return null;
      final heldFor = _now().difference(pressedTime);
      // Held >= 700ms -> Push-to-Talk release finishes capture automatically.
      if (heldFor >= pushToTalkHoldThreshold && isVoiceActiveNow) {
        return RemoteVoiceTriggerIntent.stop;
      }
      return null;
    }

    return null;
  }

  RemoteVoiceTriggerIntent _resolveStartIntent({
    required TvRemoteMicAction configuredAction,
    required bool isHomeScreen,
    required bool isSearchKey,
    required bool isRecordKey,
  }) {
    if (isSearchKey) return RemoteVoiceTriggerIntent.search;
    if (isRecordKey) return RemoteVoiceTriggerIntent.recite;
    return switch (configuredAction) {
      TvRemoteMicAction.search => RemoteVoiceTriggerIntent.search,
      TvRemoteMicAction.recite => RemoteVoiceTriggerIntent.recite,
      TvRemoteMicAction.auto =>
        isHomeScreen ? RemoteVoiceTriggerIntent.search : RemoteVoiceTriggerIntent.recite,
    };
  }

  void reset() {
    _pressedAt.clear();
    _wasActiveOnDown.clear();
  }
}

/// Snapshot of native Android TV audio input diagnostics returned by `MainActivity.kt`.
class TvAudioDiagnosticsSnapshot {
  final bool isTv;
  final bool hasMicrophoneFeature;
  final bool isBluetoothScoAvailableOffCall;
  final bool isBluetoothScoOn;
  final List<Map<String, dynamic>> nativeInputs;

  const TvAudioDiagnosticsSnapshot({
    this.isTv = false,
    this.hasMicrophoneFeature = true,
    this.isBluetoothScoAvailableOffCall = false,
    this.isBluetoothScoOn = false,
    this.nativeInputs = const [],
  });

  factory TvAudioDiagnosticsSnapshot.fromMap(Map<dynamic, dynamic>? map) {
    if (map == null) return const TvAudioDiagnosticsSnapshot();
    final rawInputs = map['inputs'];
    final parsedInputs = <Map<String, dynamic>>[];
    if (rawInputs is List) {
      for (final item in rawInputs) {
        if (item is Map) {
          parsedInputs.add(Map<String, dynamic>.from(item));
        }
      }
    }
    return TvAudioDiagnosticsSnapshot(
      isTv: map['isTv'] == true,
      hasMicrophoneFeature: map['hasMicrophoneFeature'] != false,
      isBluetoothScoAvailableOffCall:
          map['isBluetoothScoAvailableOffCall'] == true,
      isBluetoothScoOn: map['isBluetoothScoOn'] == true,
      nativeInputs: parsedInputs,
    );
  }
}

/// Manages Smart TV Remote microphone routing, BLE/SCO/USB input device scoring,
/// live RMS voice signal monitoring, silence auto-failover, and remote Voice Key events.
class TvVoiceRemoteService {
  TvVoiceRemoteService._();
  static final TvVoiceRemoteService instance = TvVoiceRemoteService._();

  static const MethodChannel _channel = MethodChannel('com.ngabar.app/tv_remote');

  static const List<String> _remoteNameHints = <String>[
    'remote',
    'atv',
    'voice',
    'rc',
    'ble',
    'xiaomi',
    'mi ',
    'sony',
    'tcl',
    'hisense',
    'shield',
    'nvidia',
    'chromecast',
    'google tv',
    'dongle',
    'airmouse',
    'wireless',
    'mic',
  ];

  final ValueNotifier<List<InputDevice>> availableInputsNotifier =
      ValueNotifier<List<InputDevice>>(const []);
  final ValueNotifier<InputDevice?> activeInputDeviceNotifier =
      ValueNotifier<InputDevice?>(null);
  final ValueNotifier<String> activeSourceLabelNotifier =
      ValueNotifier<String>('Auto Remote TV');
  final ValueNotifier<double> signalLevelNotifier = ValueNotifier<double>(0.0);
  final ValueNotifier<bool> hasVoiceActivityNotifier =
      ValueNotifier<bool>(false);
  final ValueNotifier<bool> isSilentWarningNotifier =
      ValueNotifier<bool>(false);
  final ValueNotifier<bool> isTestingSignalNotifier =
      ValueNotifier<bool>(false);
  final ValueNotifier<String> lastRemoteKeyBannerNotifier =
      ValueNotifier<String>('');

  TvAudioDiagnosticsSnapshot _diagnostics = const TvAudioDiagnosticsSnapshot();
  TvAudioDiagnosticsSnapshot get diagnostics => _diagnostics;

  final RemoteVoiceKeyStateMachine _keyStateMachine =
      RemoteVoiceKeyStateMachine();

  bool _initialized = false;
  int _consecutiveSilentChunks = 0;
  bool _failoverRequestedThisCapture = false;
  int _failoverAttemptIndex = 0;
  List<InputDevice> _candidateQueue = const [];

  VoidCallback? _onRemoteRecite;
  VoidCallback? _onRemoteSearch;
  VoidCallback? _onRemoteStop;
  bool Function()? _isRecitingGetter;
  bool Function()? _isSearchingGetter;
  bool Function()? _isHomeGetter;
  VoidCallback? _activeSilenceFailoverCallback;

  // Test recorder state for TV Remote Voice Signal Test modal
  AudioRecorder? _testRecorder;
  StreamSubscription<Uint8List>? _testSub;

  /// Initializes native key listener and input device discovery.
  void init({
    required VoidCallback onTriggerRecite,
    required VoidCallback onTriggerSearch,
    required VoidCallback onStopActiveVoice,
    required bool Function() isReciting,
    required bool Function() isSearching,
    required bool Function() isHomeScreen,
  }) {
    _onRemoteRecite = onTriggerRecite;
    _onRemoteSearch = onTriggerSearch;
    _onRemoteStop = onStopActiveVoice;
    _isRecitingGetter = isReciting;
    _isSearchingGetter = isSearching;
    _isHomeGetter = isHomeScreen;

    if (!_initialized) {
      _initialized = true;
      if (!PlatformCapabilities.isWeb && PlatformCapabilities.isAndroid) {
        _channel.setMethodCallHandler(_handleNativeMethodCall);
      }
      AppState.instance.deviceLayoutNotifier.addListener(syncTvModeToNative);
      AppState.instance.tvPreferredMicIdNotifier.addListener(() {
        unawaited(refreshInputDevices());
      });
    }
    syncTvModeToNative();
    unawaited(refreshInputDevices());
  }

  Future<void> syncTvModeToNative() async {
    if (PlatformCapabilities.isWeb || !PlatformCapabilities.isAndroid) return;
    try {
      await _channel.invokeMethod<bool>('setTvModeActive', {
        'enabled': AppState.instance.isTvLayoutActive,
      });
    } catch (_) {}
  }

  Future<dynamic> _handleNativeMethodCall(MethodCall call) async {
    if (call.method != 'onRemoteVoiceKey') return null;
    final args = call.arguments;
    if (args is! Map) return null;
    final int keyCode = (args['keyCode'] as int?) ?? 0;
    final String action = (args['action'] as String?) ?? 'down';
    final bool isSearch = args['isSearch'] == true;
    final bool isRecordKey = args['isRecordKey'] == true;
    final String deviceName = (args['deviceName'] as String?) ?? '';

    handleRemoteVoiceTrigger(
      keyCode: keyCode,
      action: action,
      isSearchKey: isSearch,
      isRecordKey: isRecordKey,
      deviceName: deviceName,
    );
    return true;
  }

  /// Dispatches a hardware Smart TV remote or desktop keyboard voice shortcut.
  void handleRemoteVoiceTrigger({
    required int keyCode,
    required String action,
    bool isSearchKey = false,
    bool isRecordKey = false,
    String deviceName = '',
  }) {
    final bool isReciting = _isRecitingGetter?.call() ?? false;
    final bool isSearching = _isSearchingGetter?.call() ?? false;
    final bool isActiveNow = isReciting || isSearching;
    final bool isHome = _isHomeGetter?.call() ?? false;

    final intent = _keyStateMachine.handleKeyEvent(
      keyCode: keyCode,
      action: action,
      isVoiceActiveNow: isActiveNow,
      configuredAction: AppState.instance.tvRemoteMicAction,
      isHomeScreen: isHome,
      isSearchKey: isSearchKey,
      isRecordKey: isRecordKey,
    );
    if (intent == null) return;

    DebugLogger.logSimple(
      'TV_REMOTE',
      '🎙️ Key=$keyCode action=$action dev="$deviceName" -> $intent',
    );
    lastRemoteKeyBannerNotifier.value =
        deviceName.isNotEmpty ? deviceName : 'Remote TV';

    switch (intent) {
      case RemoteVoiceTriggerIntent.search:
        _onRemoteSearch?.call();
        break;
      case RemoteVoiceTriggerIntent.recite:
        _onRemoteRecite?.call();
        break;
      case RemoteVoiceTriggerIntent.stop:
        _onRemoteStop?.call();
        break;
    }
  }

  /// Scores input devices so Smart TV BLE / BT SCO / USB voice remotes take priority
  /// over built-in TV chassis stubs or HDMI/line inputs.
  static int scoreInputDeviceForTv(InputDevice device) {
    final label = device.label.toLowerCase();
    int score = switch (device.type) {
      InputDeviceType.bluetoothLe => 90,
      InputDeviceType.bluetoothSco => 85,
      InputDeviceType.usb => 75,
      InputDeviceType.wiredHeadset => 55,
      InputDeviceType.unknown => 50,
      InputDeviceType.builtIn => 30,
      InputDeviceType.lineIn => 10,
      InputDeviceType.bluetoothA2dp => 5,
      InputDeviceType.airPlay ||
      InputDeviceType.displayPort ||
      InputDeviceType.thunderbolt =>
        5,
      InputDeviceType.hdmi => -80,
    };

    for (final hint in _remoteNameHints) {
      if (label.contains(hint)) {
        score += 40;
        break;
      }
    }
    if (label.contains('hdmi') || label.contains('arc')) {
      score -= 60;
    }
    if (label.contains('default')) {
      score -= 10;
    }
    return score;
  }

  /// Sorts input devices from highest remote voice priority to lowest.
  static List<InputDevice> sortInputDevicesForTv(List<InputDevice> devices) {
    final copy = List<InputDevice>.from(devices);
    copy.sort((a, b) => scoreInputDeviceForTv(b).compareTo(scoreInputDeviceForTv(a)));
    return copy;
  }

  /// Resolves the best matching input device given an optional saved [preferredId].
  static InputDevice? resolvePreferredInputDevice(
    List<InputDevice> devices, {
    String? preferredId,
  }) {
    if (devices.isEmpty) return null;
    if (preferredId != null && preferredId.isNotEmpty) {
      for (final d in devices) {
        if (d.id == preferredId) return d;
      }
    }
    final sorted = sortInputDevicesForTv(devices);
    final top = sorted.first;
    // Do not force HDMI/invalid capture endpoints as the default voice device.
    if (scoreInputDeviceForTv(top) < 15) return null;
    return top;
  }

  /// Localized human-readable description for a Smart TV audio input device.
  static String describeInputDevice(
    InputDevice? device, {
    required bool isId,
  }) {
    if (device == null) {
      return isId ? 'Auto Remote TV' : 'Auto TV Remote';
    }
    final cleanLabel = device.label.trim();
    final prefix = switch (device.type) {
      InputDeviceType.bluetoothLe => 'Remote BLE',
      InputDeviceType.bluetoothSco => 'Bluetooth Mic',
      InputDeviceType.usb => isId ? 'Mic USB / Dongle' : 'USB Remote Mic',
      InputDeviceType.wiredHeadset => isId ? 'Headset Kabel' : 'Wired Headset',
      InputDeviceType.builtIn => isId ? 'Mic Internal TV' : 'TV Built-in Mic',
      _ => isId ? 'Input Remote' : 'Remote Input',
    };
    if (cleanLabel.isEmpty) return prefix;
    return '$prefix · $cleanLabel';
  }

  /// Fast perceptual RMS meter `[0.0 .. 1.0]` over 16kHz Float32 audio chunks.
  static double computeChunkRmsNormalized(Float32List samples) {
    if (samples.isEmpty) return 0.0;
    double sumSq = 0.0;
    // Stride 2 for O(N/2) zero-allocation visualization smoothness
    int count = 0;
    for (int i = 0; i < samples.length; i += 2) {
      final double s = samples[i];
      sumSq += s * s;
      count++;
    }
    if (count == 0) return 0.0;
    final double rms = math.sqrt(sumSq / count);
    // Boost typical far-field / remote speech (~0.01 - 0.15 RMS) into clear [0..1] bar range.
    return (rms * 7.5).clamp(0.0, 1.0);
  }

  /// Refreshes available microphone/remote input devices and native Android TV diagnostics.
  Future<List<InputDevice>> refreshInputDevices() async {
    final recorder = AudioRecorder();
    List<InputDevice> listed = const [];
    try {
      listed = await recorder.listInputDevices();
    } catch (_) {
    } finally {
      try {
        await recorder.dispose();
      } catch (_) {}
    }

    if (!PlatformCapabilities.isWeb && PlatformCapabilities.isAndroid) {
      try {
        final raw = await _channel.invokeMethod<dynamic>('getAudioInputDiagnostics');
        if (raw is Map) {
          _diagnostics = TvAudioDiagnosticsSnapshot.fromMap(raw);
        }
      } catch (_) {}
    }

    final sorted = sortInputDevicesForTv(listed)
        .where((d) => d.type != InputDeviceType.hdmi)
        .toList();
    availableInputsNotifier.value = sorted;
    _candidateQueue = sorted;

    final resolved = resolvePreferredInputDevice(
      sorted,
      preferredId: AppState.instance.tvPreferredMicId,
    );
    activeInputDeviceNotifier.value = resolved;
    activeSourceLabelNotifier.value = describeInputDevice(
      resolved,
      isId: AppState.instance.isIndonesian,
    );
    return sorted;
  }

  /// Prepares native Smart TV Bluetooth/BLE routing and resets silence failover telemetry.
  Future<InputDevice?> prepareAudioCapture({
    VoidCallback? onSilenceFailover,
    bool resetFailoverCursor = true,
  }) async {
    _activeSilenceFailoverCallback = onSilenceFailover;
    _consecutiveSilentChunks = 0;
    _failoverRequestedThisCapture = false;
    isSilentWarningNotifier.value = false;
    if (resetFailoverCursor) {
      _failoverAttemptIndex = 0;
    }

    final devices = await refreshInputDevices();
    InputDevice? selected;
    if (_failoverAttemptIndex == 0) {
      selected = resolvePreferredInputDevice(
        devices,
        preferredId: AppState.instance.tvPreferredMicId,
      );
    } else if (_failoverAttemptIndex <= devices.length) {
      selected = devices[_failoverAttemptIndex - 1];
    } else {
      selected = null; // Final fallback: system default routing
    }

    activeInputDeviceNotifier.value = selected;
    activeSourceLabelNotifier.value = describeInputDevice(
      selected,
      isId: AppState.instance.isIndonesian,
    );

    if (!PlatformCapabilities.isWeb && PlatformCapabilities.isAndroid) {
      final bool preferSco = selected?.type == InputDeviceType.bluetoothSco ||
          selected?.type == InputDeviceType.bluetoothLe ||
          _diagnostics.isBluetoothScoAvailableOffCall;
      try {
        await _channel.invokeMethod<bool>('prepareRemoteVoiceRoute', {
          'preferSco': preferSco,
        });
      } catch (_) {}
    }
    return selected;
  }

  /// Advances to the next input candidate for silence failover; returns true if another candidate exists.
  bool advanceFailoverCandidate() {
    if (_failoverAttemptIndex < _candidateQueue.length) {
      _failoverAttemptIndex++;
      return true;
    }
    return false;
  }

  /// Releases native Smart TV SCO route and clears live meter state.
  Future<void> releaseAudioCapture({bool inMaglis = false}) async {
    _activeSilenceFailoverCallback = null;
    _consecutiveSilentChunks = 0;
    _failoverRequestedThisCapture = false;
    signalLevelNotifier.value = 0.0;
    hasVoiceActivityNotifier.value = false;
    isSilentWarningNotifier.value = false;
    if (!inMaglis &&
        !PlatformCapabilities.isWeb &&
        PlatformCapabilities.isAndroid) {
      try {
        await _channel.invokeMethod<bool>('releaseRemoteVoiceRoute');
      } catch (_) {}
    }
  }

  /// Feeds every 480ms PCM chunk into the live RMS meter & TV silence failover monitor.
  void ingestPcmChunk(Float32List samples) {
    final double level = computeChunkRmsNormalized(samples);
    signalLevelNotifier.value = level;
    final bool hasSpeech = level >= 0.05;
    if (hasVoiceActivityNotifier.value != hasSpeech) {
      hasVoiceActivityNotifier.value = hasSpeech;
    }

    if (level < 0.012) {
      _consecutiveSilentChunks++;
      // ~2.4s (5 x 480ms chunks) of near-zero digital silence on TV -> warn & try alternate source once
      if (_consecutiveSilentChunks >= 5) {
        if (!isSilentWarningNotifier.value) {
          isSilentWarningNotifier.value = true;
        }
        if (!_failoverRequestedThisCapture &&
            _activeSilenceFailoverCallback != null &&
            advanceFailoverCandidate()) {
          _failoverRequestedThisCapture = true;
          DebugLogger.logSimple(
            'TV_REMOTE',
            '⚠️ Zero audio signal detected; probing candidate #$_failoverAttemptIndex',
          );
          _activeSilenceFailoverCallback?.call();
        }
      }
    } else {
      _consecutiveSilentChunks = 0;
      if (isSilentWarningNotifier.value) {
        isSilentWarningNotifier.value = false;
      }
    }
  }

  /// Live diagnostic stream test for the Smart TV Remote Mic settings sheet.
  Future<bool> startMicSignalTest() async {
    await stopMicSignalTest();
    try {
      final selected = await prepareAudioCapture(resetFailoverCursor: true);
      final rec = AudioRecorder();
      _testRecorder = rec;
      final bool granted = await rec.hasPermission();
      if (!granted) {
        await rec.dispose();
        _testRecorder = null;
        return false;
      }

      final AndroidAudioSource source =
          AppState.instance.tvPreferVoiceRecognitionSource
              ? AndroidAudioSource.voiceRecognition
              : AndroidAudioSource.mic;
      Stream<Uint8List> stream;
      try {
        stream = await rec.startStream(
          RecordConfig(
            encoder: AudioEncoder.pcm16bits,
            sampleRate: 16000,
            numChannels: 1,
            device: selected,
            autoGain: false,
            echoCancel: false,
            noiseSuppress: false,
            androidConfig: AndroidRecordConfig(
              audioSource: source,
              audioManagerMode: AudioManagerMode.modeNormal,
              manageBluetooth: true,
            ),
          ),
        );
      } catch (_) {
        stream = await rec.startStream(
          const RecordConfig(
            encoder: AudioEncoder.pcm16bits,
            sampleRate: 16000,
            numChannels: 1,
            autoGain: false,
            echoCancel: false,
            noiseSuppress: false,
          ),
        );
      }

      isTestingSignalNotifier.value = true;
      _testSub = stream.listen((Uint8List rawData) {
        if (rawData.length < 4) return;
        final aligned =
            rawData.offsetInBytes % 2 == 0 ? rawData : Uint8List.fromList(rawData);
        final int len = (aligned.length ~/ 2);
        final int16 = Int16List.view(aligned.buffer, aligned.offsetInBytes, len);
        final f32 = Float32List(len);
        for (int i = 0; i < len; i++) {
          f32[i] = int16[i] / 32768.0;
        }
        ingestPcmChunk(f32);
      });
      return true;
    } catch (_) {
      await stopMicSignalTest();
      return false;
    }
  }

  Future<void> stopMicSignalTest() async {
    await _testSub?.cancel();
    _testSub = null;
    try {
      await _testRecorder?.stop();
    } catch (_) {}
    try {
      await _testRecorder?.dispose();
    } catch (_) {}
    _testRecorder = null;
    isTestingSignalNotifier.value = false;
    await releaseAudioCapture();
  }
}
