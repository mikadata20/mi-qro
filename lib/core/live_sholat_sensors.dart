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

/// Ambient light sensor bridge (Android native `Sensor.TYPE_LIGHT`).
///
/// Used together with [ProximitySensorService] for Sujud sensor fusion:
/// when the worshipper prostrates toward the phone, both proximity and the
/// ambient light reading drop sharply as the forehead shadows the sensor.
class AmbientLightSensorService {
  AmbientLightSensorService._();
  static final AmbientLightSensorService instance = AmbientLightSensorService._();

  static const EventChannel _events =
      EventChannel('com.ngabar.app/light_events');
  static const MethodChannel _methods = MethodChannel('com.ngabar.app/light');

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

  Stream<double> watch() {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      return const Stream<double>.empty();
    }
    return _events
        .receiveBroadcastStream()
        .where((dynamic e) => e is num)
        .map((dynamic e) => (e as num).toDouble())
        .handleError((Object _) {});
  }
}

/// 1.5-second automatic ambient noise-floor calibrator.
///
/// Collects initial room noise samples (fan, AC, ambient hum), takes the
/// median so sudden claps or takbir spikes do not skew calibration, and raises
/// the speech onset threshold cleanly above background noise.
class NoiseFloorCalibrator {
  NoiseFloorCalibrator({
    this.calibrationSeconds = 1.5,
    this.baseThreshold = 0.012,
  });

  final double calibrationSeconds;
  final double baseThreshold;

  final List<double> _samples = [];
  bool _calibrating = true;
  double _noiseFloor = 0.0;
  double _effectiveThreshold = 0.012;

  bool get isCalibrating => _calibrating;
  double get noiseFloor => _noiseFloor;
  double get effectiveThreshold => _effectiveThreshold;

  void reset() {
    _samples.clear();
    _calibrating = true;
    _noiseFloor = 0.0;
    _effectiveThreshold = baseThreshold;
  }

  void addSample(double meanAbs, double elapsedSec) {
    if (!_calibrating) return;
    _samples.add(meanAbs.clamp(0.0, 1.0));
    if (elapsedSec < calibrationSeconds) return;

    _calibrating = false;
    if (_samples.isEmpty) {
      _noiseFloor = 0.0;
      _effectiveThreshold = baseThreshold;
      return;
    }
    final sorted = List<double>.from(_samples)..sort();
    _noiseFloor = sorted[sorted.length ~/ 2];
    _effectiveThreshold =
        (_noiseFloor * 2.4 + 0.008).clamp(baseThreshold, 0.12);
  }
}

/// Lightweight microphone voice-activity detector for Live Sholat.
///
/// Opens its own PCM16 stream via `record`, or passes [preferPassive: true]
/// when the shared offline Sherpa-ONNX ASR engine already owns the microphone.
class LiveSholatMicMonitor {
  LiveSholatMicMonitor({
    this.onThreshold = 0.012,
    this.offHangSeconds = 0.45,
    double calibrationSeconds = 1.5,
  }) : calibrator = NoiseFloorCalibrator(
          calibrationSeconds: calibrationSeconds,
          baseThreshold: onThreshold,
        );

  /// Mean absolute amplitude threshold that counts as voice.
  final double onThreshold;

  /// Silence must last this long before reporting "not speaking".
  final double offHangSeconds;

  final NoiseFloorCalibrator calibrator;
  final ValueNotifier<double> level = ValueNotifier<double>(0.0);
  final ValueNotifier<bool> speaking = ValueNotifier<bool>(false);
  final ValueNotifier<bool> calibrating = ValueNotifier<bool>(false);

  AudioRecorder? _recorder;
  StreamSubscription<Uint8List>? _sub;
  bool _passive = false;
  bool _running = false;
  final Stopwatch _clock = Stopwatch();
  double _lastVoiceAt = -10;

  bool get isRunning => _running;
  bool get isPassive => _passive;

  /// Returns false if permission was denied / mic unavailable.
  Future<bool> start({bool preferPassive = false}) async {
    if (_running) return true;
    calibrator.reset();
    calibrating.value = true;
    _lastVoiceAt = -10;
    _clock
      ..reset()
      ..start();

    if (preferPassive || AppState.instance.isLiveSholatAsrListening) {
      _passive = true;
      _running = true;
      AppState.instance.liveMicLevelNotifier.addListener(_onPassiveLevel);
      return true;
    }

    try {
      final rec = AudioRecorder();
      _recorder = rec;
      final hasPerm = await rec.hasPermission();
      if (!hasPerm) {
        await _disposeRecorder();
        calibrating.value = false;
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
      // Mic busy (e.g. Sherpa-ONNX recitation/ASR active): listen passively.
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
    if (calibrator.isCalibrating) {
      calibrator.addSample(meanAbs, t);
      if (!calibrator.isCalibrating) {
        calibrating.value = false;
      }
    }
    if (meanAbs >= calibrator.effectiveThreshold) {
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
    calibrating.value = false;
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
    calibrating.dispose();
  }
}
