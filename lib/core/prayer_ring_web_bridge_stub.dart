typedef WebRingSignalCallback = void Function({
  required String keyId,
  required String actionType,
  required String deviceName,
  required String source,
});

typedef WebRingDevicesCallback = void Function(
  List<Map<String, dynamic>> devices,
);

/// No-op stub for non-web platforms (Android/iOS/Desktop).
class PrayerRingWebBridge {
  PrayerRingWebBridge._();
  static final PrayerRingWebBridge instance = PrayerRingWebBridge._();

  bool get isSupported => false;

  void attach({
    required WebRingSignalCallback onSignal,
    required WebRingDevicesCallback onDevicesChanged,
    required bool Function() capturePointerSwipe,
    required bool Function() blockBack,
  }) {}

  void detach() {}

  List<Map<String, dynamic>> scanConnectedDevices() => const [];
}
