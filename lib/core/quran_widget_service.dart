import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'app_state.dart';
import 'prayer_schedule_service.dart';

/// Available native Android Home Screen & Lock Screen (Standby) widget styles.
enum QuranWidgetType {
  arc('arc'),
  schedule('schedule'),
  ayah('ayah'),
  compactBar('compact_bar');

  final String nativeKey;
  const QuranWidgetType(this.nativeKey);
}

/// Synchronizes Mi-Qro's offline prayer city & language state to the native
/// Android Home Screen / Lock Screen (Standby) AppWidgets via MethodChannel.
class QuranWidgetService {
  QuranWidgetService._();
  static final QuranWidgetService instance = QuranWidgetService._();

  static const MethodChannel _channel =
      MethodChannel('com.ngabar.app/quran_widget');

  bool _initialized = false;
  bool _listenersAttached = false;

  bool get isSupportedPlatform =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  /// Loads prayer city prefs, attaches reactive sync listeners, and pushes
  /// initial coordinates to all active Android Home/Standby widgets.
  Future<void> init() async {
    if (_initialized) return;
    _initialized = true;

    try {
      await PrayerScheduleService.instance.ensureLoaded();
    } catch (_) {}

    if (!_listenersAttached) {
      _listenersAttached = true;
      PrayerScheduleService.instance.cityNotifier.addListener(_onConfigChanged);
      AppState.instance.addListener(_onConfigChanged);
    }

    await syncNow();
  }

  void _onConfigChanged() {
    unawaited(syncNow());
  }

  /// Pushes active city coordinates, timezone, and language to native widgets
  /// and triggers an immediate redraw of all active widget instances.
  Future<bool> syncNow() async {
    if (!isSupportedPlatform) return false;
    try {
      final city = PrayerScheduleService.instance.cityNotifier.value;
      final isId = AppState.instance.isIndonesian;
      final ok = await _channel.invokeMethod<bool>('syncConfig', {
        'cityName': city.name,
        'lat': city.latitude,
        'lng': city.longitude,
        'tz': city.timezoneHours,
        'isIndonesian': isId,
      });
      return ok ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Forces a refresh of all active native widgets without changing config.
  Future<bool> refreshAll() async {
    if (!isSupportedPlatform) return false;
    try {
      final ok = await _channel.invokeMethod<bool>('refreshAll');
      return ok ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Returns true when the current Android launcher supports 1-tap widget pinning.
  Future<bool> canPinWidgets() async {
    if (!isSupportedPlatform) return false;
    try {
      final ok = await _channel.invokeMethod<bool>('canPinWidgets');
      return ok ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Requests the Android launcher to pin one of Mi-Qro's 4 widgets directly
  /// onto the user's Home Screen.
  Future<bool> pinWidget(QuranWidgetType type) async {
    if (!isSupportedPlatform) return false;
    await syncNow();
    try {
      final ok = await _channel.invokeMethod<bool>('pinWidget', {
        'type': type.nativeKey,
      });
      return ok ?? false;
    } catch (_) {
      return false;
    }
  }
}
