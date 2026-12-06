import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'qibla_compass_stub.dart'
    if (dart.library.js_interop) 'qibla_compass_web.dart' as web_compass;

/// Live azimuth/orientation sample emitted by [QiblaCompassService].
@immutable
class QiblaCompassReading {
  final double headingDeg;
  final double pitchDeg;
  final double rollDeg;

  /// Magnetometer calibration level matching Android `SensorManager` (`0..3`).
  final int accuracy;
  final bool isSimulated;

  const QiblaCompassReading({
    required this.headingDeg,
    this.pitchDeg = 0.0,
    this.rollDeg = 0.0,
    this.accuracy = 3,
    this.isSimulated = false,
  });
}

/// Cross-platform compass + browser GPS service.
///
/// - On Android: streams fused azimuth/pitch/roll from native
///   `com.ngabar.app/compass_events` (`TYPE_ROTATION_VECTOR` + Accel/Mag fallback).
/// - On Web: streams `deviceorientationabsolute` / `webkitCompassHeading` and
///   offers opt-in `navigator.geolocation` lookup for exact Qibla coordinates.
/// - On Desktop / sensorless devices: returns empty stream so the UI seamlessly
///   offers Manual Rotation + Live Solar Azimuth (Rasydul Qiblat) verification.
class QiblaCompassService {
  QiblaCompassService._();
  static final QiblaCompassService instance = QiblaCompassService._();

  static const MethodChannel _methods = MethodChannel('com.ngabar.app/compass');
  static const EventChannel _events = EventChannel('com.ngabar.app/compass_events');

  Future<bool> isHardwareAvailable() async {
    if (kIsWeb) {
      return web_compass.isWebCompassSupported();
    }
    if (defaultTargetPlatform != TargetPlatform.android) {
      return false;
    }
    try {
      return await _methods.invokeMethod<bool>('isAvailable') ?? false;
    } catch (_) {
      return false;
    }
  }

  bool get needsExplicitWebPermission =>
      kIsWeb && web_compass.needsWebCompassPermission();

  Future<bool> requestWebPermission() async {
    if (!kIsWeb) return true;
    return web_compass.requestWebCompassPermission();
  }

  Future<({double lat, double lng})?> fetchWebGpsLocation() async {
    if (!kIsWeb) return null;
    return web_compass.requestWebGpsCoordinates();
  }

  Stream<QiblaCompassReading> watch() {
    if (kIsWeb) {
      return web_compass.watchWebCompass().map(
            (e) => QiblaCompassReading(
              headingDeg: e.heading,
              pitchDeg: e.pitch,
              rollDeg: e.roll,
              accuracy: e.accuracy,
            ),
          );
    }
    if (defaultTargetPlatform == TargetPlatform.android) {
      return _events.receiveBroadcastStream().map((dynamic raw) {
        if (raw is Map) {
          final h = (raw['heading'] as num?)?.toDouble() ?? 0.0;
          final p = (raw['pitch'] as num?)?.toDouble() ?? 0.0;
          final r = (raw['roll'] as num?)?.toDouble() ?? 0.0;
          final acc = (raw['accuracy'] as num?)?.toInt() ?? 3;
          return QiblaCompassReading(
            headingDeg: h,
            pitchDeg: p,
            rollDeg: r,
            accuracy: acc,
          );
        }
        return const QiblaCompassReading(headingDeg: 0.0);
      }).handleError((Object _) {});
    }
    return const Stream<QiblaCompassReading>.empty();
  }
}
