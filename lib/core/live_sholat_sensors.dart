import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:record/record.dart';

import 'app_state.dart';

/// Proximity sensor bridge (Android native EventChannel).
///
/// Emits `true` when an object (forehead during sujud) is near the phone.
/// On platforms without the sensor (Web, Desktop, iOS for now) [available]
/// stays false and the Live Sholat engine falls back to voice + timer.
class ProximitySensorService {
  ProximitySensorService._();
  static final ProximitySensorService instance = ProximitySensorService._();

  static const EventChannel _events =
      EventChannel('com.ngabar.app/proximity_events');
  static const MethodChannel _methods =
      MethodChannel('com.ngabar.app/proximity');

  Future<bool> isAvailable() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      return false;
    }
    try {
      return await _methods.invokeMethod<bool>('isAvailable') ?? false;
    } catch (_) {
      return false;
    }
  }

  Stream<bool> watch() {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      return const Stream<bool>.empty();
    }
    return _events
        .receiveBroadcastStream()
        .map((dynamic e) => e == true)
        .handleError((Object _) {});
  }
}

/// Lightweight microphone voice-activity detector for Live Sholat.
///
/// Opens its own PCM16 stream via `record`. If the microphone is already in
/// use by the recitation engine, falls back to passively reading
/// [AppState.liveMicLevelNotifier] so no audio session is interrupted.
class LiveSholatMicMonitor {
  LiveSholatMicMonitor({
    this.onThreshold = 0.012,
    this.offHangSeconds = 0.45,
  });

  /// Mean absolute amplitude threshold that counts as voice.
  final double onThreshold;

  /// Silence must last this long before reporting "not speaking".
  final double offHangSeconds;

  final ValueNotifier<double> level = ValueNotifier<double>(0.0);
  final ValueNotifier<bool> speaking = ValueNotifier<bool>(false);

  AudioRecorder? _recorder;
  StreamSubscription<Uint8List>? _sub;
  bool _passive = false;
  bool _running = false;
  final Stopwatch _clock = Stopwatch();
  double _lastVoiceAt = -10;

  bool get isRunning => _running;
  bool get isPassive => _passive;

  /// Returns false if permission was denied / mic unavailable.
  Future<bool> start() async {
    if (_running) return true;
    _clock
      ..reset()
      ..start();
    try {
      final rec = AudioRecorder();
      _recorder = rec;
      final hasPerm = await rec.hasPermission();
      if (!hasPerm) {
        await _disposeRecorder();
        return false;
      }
      final stream = await rec.startStream(
        const RecordConfig(
          encoder: AudioEncoder.pcm16bits,
          sampleRate: 16000,
          numChannels: 1,
          autoGain: false,
          echoCancel: false,
          noiseSuppress: false,
        ),
      );
      _sub = stream.listen(_onPcm, onError: (Object _) {});
      _running = true;
      _passive = false;
      return true;
    } catch (_) {
      await _disposeRecorder();
      // Mic busy (e.g. recitation tracking active): listen passively.
      _passive = true;
      _running = true;
      AppState.instance.liveMicLevelNotifier.addListener(_onPassiveLevel);
      return true;
    }
  }

  void _onPcm(Uint8List bytes) {
    if (bytes.length < 2) return;
    final n = bytes.length ~/ 2;
    final data = ByteData.sublistView(bytes);
    double sum = 0;
    int count = 0;
    for (int i = 0; i < n; i += 4) {
      sum += data.getInt16(i * 2, Endian.little).abs() / 32768.0;
      count++;
    }
    if (count == 0) return;
    final mean = sum / count;
    _pushLevel(mean, (mean * 14.0).clamp(0.0, 1.0));
  }

  void _onPassiveLevel() {
    final lvl = AppState.instance.liveMicLevelNotifier.value;
    _pushLevel(lvl / 14.0, lvl);
  }

  void _pushLevel(double meanAbs, double uiLevel) {
    level.value = uiLevel;
    final t = _clock.elapsedMilliseconds / 1000.0;
    if (meanAbs >= onThreshold) {
      _lastVoiceAt = t;
      if (!speaking.value) speaking.value = true;
    } else if (speaking.value && t - _lastVoiceAt >= offHangSeconds) {
      speaking.value = false;
    }
  }

  Future<void> stop() async {
    _running = false;
    if (_passive) {
      AppState.instance.liveMicLevelNotifier.removeListener(_onPassiveLevel);
      _passive = false;
    }
    await _disposeRecorder();
    level.value = 0;
    speaking.value = false;
  }

  Future<void> _disposeRecorder() async {
    await _sub?.cancel();
    _sub = null;
    try {
      if (_recorder != null && await _recorder!.isRecording()) {
        await _recorder!.stop();
      }
    } catch (_) {}
    try {
      await _recorder?.dispose();
    } catch (_) {}
    _recorder = null;
  }

  void dispose() {
    unawaited(stop());
    level.dispose();
    speaking.dispose();
  }
}
