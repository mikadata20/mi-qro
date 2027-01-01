import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'platform_utils.dart';
import 'prayer_ring_web_bridge.dart';

/// Input mode for Mi-Pray verse advancement.
enum PrayerRingInputMode {
  /// Default: voice detection only (ring remote disabled during prayer).
  voiceOnly('voice_only'),

  /// Recommended: voice AI runs normally, ring acts as instant thumb fallback.
  hybrid('hybrid'),

  /// Sholat Sirr mode: mic muted/off, 100% ring controlled (3x battery saving).
  ringOnlySirr('ring_only_sirr');

  final String id;
  const PrayerRingInputMode(this.id);

  static PrayerRingInputMode fromId(String? raw) {
    for (final v in values) {
      if (v.id == raw) return v;
    }
    return PrayerRingInputMode.hybrid;
  }

  bool get ringActive => this != PrayerRingInputMode.voiceOnly;

  String label(bool isId) {
    switch (this) {
      case PrayerRingInputMode.voiceOnly:
        return isId ? 'Suara AI Saja' : 'Voice AI Only';
      case PrayerRingInputMode.hybrid:
        return isId ? 'Hybrid (Suara + Ring)' : 'Hybrid (Voice + Ring)';
      case PrayerRingInputMode.ringOnlySirr:
        return isId ? 'Ring Saja (Sholat Sirr)' : 'Ring Only (Silent Prayer)';
    }
  }

  String shortBadge(bool isId) {
    switch (this) {
      case PrayerRingInputMode.voiceOnly:
        return isId ? 'Ring Off' : 'Ring Off';
      case PrayerRingInputMode.hybrid:
        return 'Ring + AI';
      case PrayerRingInputMode.ringOnlySirr:
        return isId ? 'Ring Sirr' : 'Ring Only';
    }
  }

  String description(bool isId) {
    switch (this) {
      case PrayerRingInputMode.voiceOnly:
        return isId
            ? 'Pindah ayat hanya memakai deteksi suara.'
            : 'Advance ayahs using voice recognition only.';
      case PrayerRingInputMode.hybrid:
        return isId
            ? 'Suara AI aktif + klik cincin kapan saja saat suara pelan.'
            : 'Voice AI stays on + click ring anytime as instant backup.';
      case PrayerRingInputMode.ringOnlySirr:
        return isId
            ? 'Mic dimatikan, 100% kontrol cincin. Hemat baterai untuk Dzuhur/Ashar/Tahajud lirih.'
            : 'Mic stays off, 100% ring control. Ideal for quiet/Sirr prayers.';
    }
  }
}

/// Hardware mapping presets for popular Bluetooth Ring Remotes.
enum PrayerRingPreset {
  /// R1 Ring Shape Bluetooth Remote Control (Joystick + 4 buttons + Media).
  r1Ring('r1_ring'),

  /// TikTok / E-book scrolling ring (Volume / D-Pad / Page Up-Down).
  tiktokRing('tiktok_ring'),

  /// 1-button Bluetooth shutter / single-click ring:
  /// 1x tap = Next Ayah, 2x rapid tap = Prev Ayah, hold >= 700ms = Next Rakaat.
  singleButton('single_button'),

  /// User-calibrated custom mapping via Auto-Learn.
  custom('custom');

  final String id;
  const PrayerRingPreset(this.id);

  static PrayerRingPreset fromId(String? raw) {
    for (final v in values) {
      if (v.id == raw) return v;
    }
    return PrayerRingPreset.r1Ring;
  }

  String label(bool isId) {
    switch (this) {
      case PrayerRingPreset.r1Ring:
        return 'R1 Ring Remote';
      case PrayerRingPreset.tiktokRing:
        return isId ? 'Remote TikTok / Scroll HP' : 'TikTok / Scroll Remote';
      case PrayerRingPreset.singleButton:
        return isId ? 'Cincin 1 Tombol' : '1-Button Shutter';
      case PrayerRingPreset.custom:
        return isId ? 'Custom (Auto-Learn)' : 'Custom (Auto-Learn)';
    }
  }

  String subtitle(bool isId) {
    switch (this) {
      case PrayerRingPreset.r1Ring:
        return isId
            ? 'Joystick + Tombol A/B/C/D & Mode Musik'
            : 'Joystick + A/B/C/D Buttons & Music Mode';
      case PrayerRingPreset.tiktokRing:
        return isId
            ? 'Tombol ▲▼◄► (Geser/Vol) + Tengah + Kamera'
            : '▲▼◄► Buttons (Swipe/Vol) + Center + Camera';
      case PrayerRingPreset.singleButton:
        return isId
            ? '1× Klik: Lanjut • 2× Klik: Mundur • Tahan: Rakaat'
            : '1× Tap: Next • 2× Tap: Prev • Hold: Next Rakaat';
      case PrayerRingPreset.custom:
        return isId
            ? 'Rekam tombol cincin pilihan Anda sendiri'
            : 'Record your own ring button mapping';
    }
  }
}

/// High-level actions dispatched to Mi-Qro, Mi-Hafiz, Mi-Pray, Sajadah & Tasbih.
enum PrayerRingAction {
  nextAyah('next_ayah'),
  prevAyah('prev_ayah'),
  nextRakaat('next_rakaat'),
  toggleMic('toggle_mic'),
  toggleTalqin('toggle_talqin'),
  toggleSambungAyat('toggle_sambung_ayat'),
  toggleTajwid('toggle_tajwid'),
  toggleHideAyat('toggle_hide_ayat'),
  toggleTranslation('toggle_translation'),
  togglePlayerMode('toggle_player_mode'),
  none('none');

  final String id;
  const PrayerRingAction(this.id);

  static PrayerRingAction fromId(String? raw) {
    for (final v in values) {
      if (v.id == raw) return v;
    }
    return PrayerRingAction.none;
  }

  /// Whether this action has a default key mapping in built-in presets
  /// (R1 Ring / TikTok Remote / Custom fallback). All 10 actions have defaults.
  bool get hasDefaultPresetBinding => this != PrayerRingAction.none;

  /// Primary default hardware key ID for this action under [preset].
  String defaultKeyId(PrayerRingPreset preset) {
    final bool isTikTok = preset == PrayerRingPreset.tiktokRing;
    switch (this) {
      case PrayerRingAction.nextAyah:
        return isTikTok ? 'SWIPE_UP' : 'JOY_DOWN';
      case PrayerRingAction.prevAyah:
        return isTikTok ? 'SWIPE_DOWN' : 'JOY_UP';
      case PrayerRingAction.nextRakaat:
        return isTikTok ? 'BT_POINTER_TAP' : 'KEYCODE_BUTTON_C';
      case PrayerRingAction.toggleMic:
        return isTikTok ? 'KEYCODE_CAMERA' : 'KEYCODE_BUTTON_Y';
      case PrayerRingAction.toggleTalqin:
        return 'KEYCODE_BUTTON_L1';
      case PrayerRingAction.toggleSambungAyat:
        return 'KEYCODE_BUTTON_R1';
      case PrayerRingAction.toggleTajwid:
        return 'KEYCODE_BUTTON_L2';
      case PrayerRingAction.toggleHideAyat:
        return 'KEYCODE_BUTTON_R2';
      case PrayerRingAction.toggleTranslation:
        return 'KEYCODE_BUTTON_THUMBL';
      case PrayerRingAction.togglePlayerMode:
        return 'KEYCODE_BUTTON_THUMBR';
      case PrayerRingAction.none:
        return '';
    }
  }

  /// Concise human-readable default key hint shown in Auto-Learn & Preset Guide.
  String defaultKeyLabel(PrayerRingPreset preset, bool isId) {
    final bool isTikTok = preset == PrayerRingPreset.tiktokRing;
    switch (this) {
      case PrayerRingAction.nextAyah:
        return isTikTok
            ? (isId ? 'Default: Tombol ▼ / Vol-' : 'Default: ▼ / Vol-')
            : (isId ? 'Default: Joystick ↓ / A' : 'Default: Joystick ↓ / A');
      case PrayerRingAction.prevAyah:
        return isTikTok
            ? (isId ? 'Default: Tombol ▲ / Vol+' : 'Default: ▲ / Vol+')
            : (isId ? 'Default: Joystick ↑ / B' : 'Default: Joystick ↑ / B');
      case PrayerRingAction.nextRakaat:
        return isTikTok
            ? (isId ? 'Default: Tengah ● / Enter' : 'Default: Center ● / Enter')
            : (isId ? 'Default: Tombol C / ⏯' : 'Default: Button C / ⏯');
      case PrayerRingAction.toggleMic:
        return isTikTok
            ? (isId ? 'Default: Kamera / Y / M' : 'Default: Camera / Y / M')
            : (isId ? 'Default: Tombol Y / Start / M' : 'Default: Button Y / Start / M');
      case PrayerRingAction.toggleTalqin:
        return isId ? 'Default: Tombol L1 / T' : 'Default: Button L1 / T';
      case PrayerRingAction.toggleSambungAyat:
        return isId ? 'Default: Tombol R1 / S' : 'Default: Button R1 / S';
      case PrayerRingAction.toggleTajwid:
        return isId ? 'Default: Tombol L2 / Z / J' : 'Default: Button L2 / Z / J';
      case PrayerRingAction.toggleHideAyat:
        return isId
            ? 'Default: Tombol R2 / Select / H'
            : 'Default: Button R2 / Select / H';
      case PrayerRingAction.toggleTranslation:
        return isId ? 'Default: Thumb-L / I' : 'Default: Thumb-L / I';
      case PrayerRingAction.togglePlayerMode:
        return isId
            ? 'Default: Stop ⏹ / Thumb-R / P'
            : 'Default: Stop ⏹ / Thumb-R / P';
      case PrayerRingAction.none:
        return isId ? 'Belum Dipetakan' : 'Unmapped';
    }
  }

  String label(bool isId) {
    switch (this) {
      case PrayerRingAction.nextAyah:
        return isId ? 'Ayat Berikutnya' : 'Next Ayah';
      case PrayerRingAction.prevAyah:
        return isId ? 'Ayat Sebelumnya' : 'Previous Ayah';
      case PrayerRingAction.nextRakaat:
        return isId ? 'Lanjut Rakaat Berikutnya' : 'Next Rakaat';
      case PrayerRingAction.toggleMic:
        return isId ? 'Toggle Mic Suara AI' : 'Toggle Voice AI Mic';
      case PrayerRingAction.toggleTalqin:
        return isId ? 'Auto-Talqin' : 'Auto-Talqin';
      case PrayerRingAction.toggleSambungAyat:
        return isId ? 'Sambung Ayat' : 'Sambung Ayat';
      case PrayerRingAction.toggleTajwid:
        return isId ? 'Mode Tajwid' : 'Tajweed Mode';
      case PrayerRingAction.toggleHideAyat:
        return isId ? 'Hide Ayat (Sembunyikan)' : 'Hide Ayah (Blur)';
      case PrayerRingAction.toggleTranslation:
        return isId ? 'Terjemahan' : 'Translation';
      case PrayerRingAction.togglePlayerMode:
        return isId ? 'Mode Player (Audio Qari)' : 'Player Mode (Qari Audio)';
      case PrayerRingAction.none:
        return isId ? 'Belum Dipetakan' : 'Unmapped';
    }
  }
}

/// Connected external HID / Bluetooth Ring / Gamepad input device metadata.
@immutable
class RingInputDeviceInfo {
  final int id;
  final String name;
  final bool isExternal;
  final String sourcesLabel;
  final bool hasJoystick;
  final bool hasGamepad;

  const RingInputDeviceInfo({
    required this.id,
    required this.name,
    required this.isExternal,
    required this.sourcesLabel,
    this.hasJoystick = false,
    this.hasGamepad = false,
  });

  factory RingInputDeviceInfo.fromMap(Map<dynamic, dynamic> map) {
    return RingInputDeviceInfo(
      id: (map['id'] as num?)?.toInt() ?? 0,
      name: (map['name'] as String?)?.trim().isNotEmpty == true
          ? (map['name'] as String).trim()
          : 'Bluetooth Ring',
      isExternal: map['isExternal'] == true,
      sourcesLabel: (map['sourcesLabel'] as String?) ?? 'HID Remote',
      hasJoystick: map['hasJoystick'] == true,
      hasGamepad: map['hasGamepad'] == true,
    );
  }
}

/// Captured live signal from a Bluetooth Ring Remote (for Live Tester & Prayer).
@immutable
class RingSignalEvent {
  final DateTime timestamp;
  final String keyId;
  final String displayName;
  final String deviceName;
  final String actionType; // 'down' | 'up' | 'double_tap' | 'long_press'
  final String source; // 'key_event' | 'joystick' | 'hardware_keyboard' | 'simulated'
  final PrayerRingAction mappedAction;
  final bool wasDebounced;

  const RingSignalEvent({
    required this.timestamp,
    required this.keyId,
    required this.displayName,
    required this.deviceName,
    required this.actionType,
    required this.source,
    required this.mappedAction,
    this.wasDebounced = false,
  });
}

/// Unified Bluetooth Ring Remote Controller for Mi-Pray.
///
/// Supports:
/// - **R1 Ring Shape Bluetooth Remote** (Android native HID KeyEvent + Analog Joystick
///   `MotionEvent` + AVRCP Media buttons — zero extra Bluetooth permissions).
/// - **TikTok / E-book Page-Turner Rings** (Volume / D-Pad / Page Up-Down).
/// - **1-Button Bluetooth Shutters** (1× Tap = Next Ayah, 2× Tap = Prev Ayah,
///   Hold >= 700ms = Next Rakaat).
/// - **Auto-Learn Calibration** (record any custom key or joystick direction).
/// - **Live Connection & Signal Tester** (real-time device list, key visualizer,
///   and simulated ayah stepping preview).
/// - **Web / iOS / Desktop fallback** via `HardwareKeyboard`.
class PrayerRingRemoteService {
  PrayerRingRemoteService._();
  static final PrayerRingRemoteService instance = PrayerRingRemoteService._();

  static const MethodChannel _channel =
      MethodChannel('com.ngabar.app/prayer_ring');

  static const String _prefInputMode = 'prayer_ring_input_mode_v1';
  static const String _prefPreset = 'prayer_ring_preset_v1';
  static const String _prefDebounceMs = 'prayer_ring_debounce_ms_v1';
  static const String _prefBlockVolume = 'prayer_ring_block_volume_v1';
  static const String _prefBlockBack = 'prayer_ring_block_back_v1';
  static const String _prefHaptic = 'prayer_ring_haptic_v1';
  static const String _prefCustomMap = 'prayer_ring_custom_map_v1';
  static const String _prefCapturePointerSwipe =
      'prayer_ring_capture_pointer_swipe_v1';
  static const String _prefInvertDirection = 'prayer_ring_invert_direction_v1';

  // Reactive state notifiers for Mi-Pray & Connection Tester UI
  final ValueNotifier<PrayerRingInputMode> inputModeNotifier =
      ValueNotifier<PrayerRingInputMode>(PrayerRingInputMode.voiceOnly);
  final ValueNotifier<PrayerRingPreset> presetNotifier =
      ValueNotifier<PrayerRingPreset>(PrayerRingPreset.r1Ring);
  final ValueNotifier<int> debounceMsNotifier = ValueNotifier<int>(420);
  final ValueNotifier<bool> blockVolumeNotifier = ValueNotifier<bool>(true);
  final ValueNotifier<bool> blockBackNotifier = ValueNotifier<bool>(true);
  final ValueNotifier<bool> hapticFeedbackNotifier = ValueNotifier<bool>(true);
  final ValueNotifier<bool> capturePointerSwipeNotifier =
      ValueNotifier<bool>(true);
  final ValueNotifier<bool> invertDirectionNotifier =
      ValueNotifier<bool>(false);

  /// Map of `PrayerRingAction.id -> normalized keyId` for Custom Auto-Learn mode.
  final ValueNotifier<Map<PrayerRingAction, String>> customBindingsNotifier =
      ValueNotifier<Map<PrayerRingAction, String>>({});

  /// Non-null while Auto-Learn is waiting for the user to press a ring button.
  final ValueNotifier<PrayerRingAction?> learningTargetNotifier =
      ValueNotifier<PrayerRingAction?>(null);

  /// Connected external Bluetooth HID/Ring/Gamepad devices detected by OS.
  final ValueNotifier<List<RingInputDeviceInfo>> connectedDevicesNotifier =
      ValueNotifier<List<RingInputDeviceInfo>>([]);

  /// Most recent raw/mapped signal received (used by Live Connection Tester).
  final ValueNotifier<RingSignalEvent?> lastSignalNotifier =
      ValueNotifier<RingSignalEvent?>(null);

  /// Rolling log of recent signals (newest first, max 12).
  final ValueNotifier<List<RingSignalEvent>> recentSignalsNotifier =
      ValueNotifier<List<RingSignalEvent>>([]);

  /// Total signals received during the current app session (connection proof).
  final ValueNotifier<int> totalSignalsCountNotifier = ValueNotifier<int>(0);

  /// Callback invoked when a valid Ring command should control Mi-Pray.
  void Function(PrayerRingAction action, RingSignalEvent event)? onPrayerAction;

  /// Callback invoked inside the Connection Tester UI (always fires even if
  /// `inputMode == voiceOnly`, so users can test before enabling!).
  void Function(PrayerRingAction action, RingSignalEvent event)? onTesterSignal;

  /// LIFO stack of screen-level Ring Remote consumers (e.g. Smart Sajadah,
  /// Live Sholat, Tasbih / Al-Ma'tsurat). Topmost eligible consumer wins.
  final List<RingRemoteConsumer> _consumers = <RingRemoteConsumer>[];

  bool _initialized = false;
  bool _prayerScreenActive = false;
  bool _testerSheetActive = false;
  bool _hardwareKeyboardAttached = false;
  RingInputDeviceInfo? _detectedWebDevice;

  // Anti-accidental press debounce tracking
  DateTime? _lastDispatchedAt;

  // Single-button gesture state (1x tap / 2x tap / long-press)
  Timer? _singleTapTimer;
  Timer? _longPressTimer;
  bool _singleButtonLongPressed = false;
  bool _singleButtonDoubleTapped = false;
  String? _activeSingleKeyId;
  String _activeSingleDeviceName = 'Bluetooth Ring';
  String _activeSingleSource = 'key_event';

  PrayerRingInputMode get inputMode => inputModeNotifier.value;
  PrayerRingPreset get preset => presetNotifier.value;
  int get debounceMs => debounceMsNotifier.value;
  bool get blockVolume => blockVolumeNotifier.value;
  bool get blockBack => blockBackNotifier.value;
  bool get hapticFeedback => hapticFeedbackNotifier.value;
  bool get capturePointerSwipe => capturePointerSwipeNotifier.value;
  bool get invertDirection => invertDirectionNotifier.value;
  bool get isRingEnabled => inputMode.ringActive;

  RingRemoteConsumer? get _activeConsumer {
    for (int i = _consumers.length - 1; i >= 0; i--) {
      final c = _consumers[i];
      if (c.bypassInputModeGate || isRingEnabled) return c;
    }
    return null;
  }

  /// Active screen consumer id (for diagnostics/tests), or null.
  String? get activeConsumerId => _activeConsumer?.id;

  bool get isCaptureActive =>
      _testerSheetActive ||
      _activeConsumer != null ||
      (_prayerScreenActive && isRingEnabled);

  // ── Lifecycle & Persistence ───────────────────────────────────────────────

  Future<void> ensureLoaded() async {
    if (_initialized) return;
    _initialized = true;

    try {
      final prefs = await SharedPreferences.getInstance();
      final savedMode = prefs.getString(_prefInputMode);
      if (savedMode != null) {
        inputModeNotifier.value = PrayerRingInputMode.fromId(savedMode);
      }
      presetNotifier.value =
          PrayerRingPreset.fromId(prefs.getString(_prefPreset));
      debounceMsNotifier.value =
          (prefs.getInt(_prefDebounceMs) ?? 420).clamp(200, 1000);
      blockVolumeNotifier.value = prefs.getBool(_prefBlockVolume) ?? true;
      blockBackNotifier.value = prefs.getBool(_prefBlockBack) ?? true;
      hapticFeedbackNotifier.value = prefs.getBool(_prefHaptic) ?? true;
      capturePointerSwipeNotifier.value =
          prefs.getBool(_prefCapturePointerSwipe) ?? true;
      invertDirectionNotifier.value =
          prefs.getBool(_prefInvertDirection) ?? false;

      final rawMap = prefs.getString(_prefCustomMap);
      if (rawMap != null && rawMap.isNotEmpty) {
        final decoded = jsonDecode(rawMap) as Map<String, dynamic>;
        final restored = <PrayerRingAction, String>{};
        decoded.forEach((actionId, keyId) {
          final act = PrayerRingAction.fromId(actionId);
          if (act != PrayerRingAction.none &&
              keyId is String &&
              keyId.trim().isNotEmpty) {
            restored[act] = keyId.trim();
          }
        });
        customBindingsNotifier.value = restored;
      }
    } catch (_) {}

    if (PlatformCapabilities.isAndroid) {
      _channel.setMethodCallHandler(_onNativeMethodCall);
    }
    await _syncNativeCaptureState();
  }

  /// Resets in-memory state for deterministic unit/widget tests.
  @visibleForTesting
  void resetForTest() {
    _singleTapTimer?.cancel();
    _singleTapTimer = null;
    _longPressTimer?.cancel();
    _longPressTimer = null;
    _singleButtonLongPressed = false;
    _singleButtonDoubleTapped = false;
    _activeSingleKeyId = null;
    _lastDispatchedAt = null;
    _prayerScreenActive = false;
    _testerSheetActive = false;
    _consumers.clear();
    _detectedWebDevice = null;
    _detachHardwareKeyboard();
    PrayerRingWebBridge.instance.detach();
    inputModeNotifier.value = PrayerRingInputMode.voiceOnly;
    presetNotifier.value = PrayerRingPreset.r1Ring;
    debounceMsNotifier.value = 420;
    blockVolumeNotifier.value = true;
    blockBackNotifier.value = true;
    hapticFeedbackNotifier.value = true;
    capturePointerSwipeNotifier.value = true;
    invertDirectionNotifier.value = false;
    customBindingsNotifier.value = {};
    learningTargetNotifier.value = null;
    connectedDevicesNotifier.value = [];
    lastSignalNotifier.value = null;
    recentSignalsNotifier.value = [];
    totalSignalsCountNotifier.value = 0;
    onPrayerAction = null;
    onTesterSignal = null;
    _initialized = false;
  }

  /// Registers (or updates and brings to top) a screen-level Ring Remote consumer.
  Future<void> registerConsumer(
    String id, {
    required void Function(PrayerRingAction action, RingSignalEvent event)
        onAction,
    int? maxDebounceMs,
    bool bypassInputModeGate = false,
  }) async {
    _consumers.removeWhere((c) => c.id == id);
    _consumers.add(
      RingRemoteConsumer(
        id: id,
        onAction: onAction,
        maxDebounceMs: maxDebounceMs,
        bypassInputModeGate: bypassInputModeGate,
      ),
    );
    await _syncNativeCaptureState();
  }

  /// Unregisters a previously registered screen-level Ring Remote consumer.
  Future<void> unregisterConsumer(String id) async {
    final before = _consumers.length;
    _consumers.removeWhere((c) => c.id == id);
    if (_consumers.length != before) {
      if (!isCaptureActive) {
        _cancelSingleButtonTimers();
      }
      await _syncNativeCaptureState();
    }
  }

  Future<void> setPrayerScreenActive(bool active) async {
    _prayerScreenActive = active;
    if (!active) {
      _cancelSingleButtonTimers();
    }
    await _syncNativeCaptureState();
  }

  Future<void> setTesterSheetActive(bool active) async {
    _testerSheetActive = active;
    if (!active) {
      learningTargetNotifier.value = null;
      _cancelSingleButtonTimers();
    }
    await _syncNativeCaptureState();
    if (active) {
      await refreshConnectedDevices();
    }
  }

  Future<void> setInputMode(PrayerRingInputMode mode) async {
    if (inputModeNotifier.value == mode) return;
    inputModeNotifier.value = mode;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefInputMode, mode.id);
    } catch (_) {}
    await _syncNativeCaptureState();
  }

  Future<void> setPreset(PrayerRingPreset preset) async {
    if (presetNotifier.value == preset) return;
    presetNotifier.value = preset;
    _cancelSingleButtonTimers();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefPreset, preset.id);
    } catch (_) {}
  }

  Future<void> setDebounceMs(int ms) async {
    final safe = ms.clamp(200, 1000);
    debounceMsNotifier.value = safe;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(_prefDebounceMs, safe);
    } catch (_) {}
  }

  Future<void> setBlockVolume(bool block) async {
    blockVolumeNotifier.value = block;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_prefBlockVolume, block);
    } catch (_) {}
    await _syncNativeCaptureState();
  }

  Future<void> setBlockBack(bool block) async {
    blockBackNotifier.value = block;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_prefBlockBack, block);
    } catch (_) {}
    await _syncNativeCaptureState();
  }

  Future<void> setHapticFeedback(bool enabled) async {
    hapticFeedbackNotifier.value = enabled;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_prefHaptic, enabled);
    } catch (_) {}
  }

  Future<void> setCapturePointerSwipe(bool enabled) async {
    capturePointerSwipeNotifier.value = enabled;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_prefCapturePointerSwipe, enabled);
    } catch (_) {}
    await _syncNativeCaptureState();
  }

  Future<void> setInvertDirection(bool inverted) async {
    invertDirectionNotifier.value = inverted;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_prefInvertDirection, inverted);
    } catch (_) {}
  }

  // ── Auto-Learn Calibration ────────────────────────────────────────────────

  void startLearning(PrayerRingAction target) {
    if (target == PrayerRingAction.none) return;
    learningTargetNotifier.value = target;
  }

  void cancelLearning() {
    learningTargetNotifier.value = null;
  }

  Future<void> bindCustomKey(PrayerRingAction action, String keyId) async {
    if (action == PrayerRingAction.none || keyId.trim().isEmpty) return;
    final normalized = keyId.trim().toUpperCase();
    final updated = Map<PrayerRingAction, String>.from(
      customBindingsNotifier.value,
    );
    // Ensure 1 key maps cleanly to 1 action by removing duplicates
    updated.removeWhere((_, existingKey) => existingKey == normalized);
    updated[action] = normalized;
    customBindingsNotifier.value = updated;
    presetNotifier.value = PrayerRingPreset.custom;
    // Clear any prior invertDirection toggle so explicit Auto-Learn bindings
    // always fire the exact action the user just recorded.
    if (invertDirectionNotifier.value) {
      invertDirectionNotifier.value = false;
    }

    try {
      final prefs = await SharedPreferences.getInstance();
      final encoded = <String, String>{};
      updated.forEach((act, k) => encoded[act.id] = k);
      await prefs.setString(_prefCustomMap, jsonEncode(encoded));
      await prefs.setString(_prefPreset, PrayerRingPreset.custom.id);
      await prefs.setBool(_prefInvertDirection, false);
    } catch (_) {}
  }

  Future<void> clearCustomBindings() async {
    customBindingsNotifier.value = {};
    learningTargetNotifier.value = null;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_prefCustomMap);
    } catch (_) {}
  }

  // ── Connected Device Discovery (Android InputDevice / Web Gamepad API) ────

  Future<List<RingInputDeviceInfo>> refreshConnectedDevices() async {
    if (kIsWeb) {
      final rawWeb = PrayerRingWebBridge.instance.scanConnectedDevices();
      _applyWebConnectedDevices(rawWeb);
      return connectedDevicesNotifier.value;
    }
    if (!PlatformCapabilities.isAndroid) {
      return connectedDevicesNotifier.value;
    }
    try {
      final raw = await _channel
          .invokeListMethod<dynamic>('listConnectedInputDevices');
      final list = (raw ?? const [])
          .whereType<Map<dynamic, dynamic>>()
          .map(RingInputDeviceInfo.fromMap)
          .toList();
      connectedDevicesNotifier.value = list;
      return list;
    } catch (_) {
      return connectedDevicesNotifier.value;
    }
  }

  void _applyWebConnectedDevices(List<Map<String, dynamic>> rawWeb) {
    final list = rawWeb.map(RingInputDeviceInfo.fromMap).toList();
    if (_detectedWebDevice != null &&
        !list.any((d) => d.name == _detectedWebDevice!.name)) {
      list.add(_detectedWebDevice!);
    }
    connectedDevicesNotifier.value = list;
  }

  /// Opens the Android system Bluetooth settings screen so the user can pair
  /// their remote (e.g. `Magicsee R1` or TikTok scroll remote) in 1 tap.
  Future<bool> openBluetoothSettings() async {
    if (!PlatformCapabilities.isAndroid) return false;
    try {
      return await _channel.invokeMethod<bool>('openBluetoothSettings') ?? false;
    } catch (_) {
      return false;
    }
  }

  // ── Native & Web / HardwareKeyboard Capture Coordination ──────────────────

  Future<void> _syncNativeCaptureState() async {
    final active = isCaptureActive;
    if (PlatformCapabilities.isAndroid) {
      try {
        await _channel.invokeMethod<bool>('setCaptureEnabled', {
          'enabled': active,
          'blockVolume': blockVolumeNotifier.value,
          'blockBack': blockBackNotifier.value,
          'capturePointerSwipe': capturePointerSwipeNotifier.value,
        });
      } catch (_) {}
      // Detach Flutter keyboard handler on Android when native handles it,
      // preventing double-firing of the same physical key press.
      _detachHardwareKeyboard();
    } else if (kIsWeb) {
      // On Web (Vercel), PrayerRingWebBridge captures Web Gamepad API
      // (Magicsee R1 Mode Game), global keydown/keyup, TikTok pointer swipes,
      // and MediaSession without double-firing Flutter's HardwareKeyboard.
      _detachHardwareKeyboard();
      if (active) {
        PrayerRingWebBridge.instance.attach(
          onSignal: ({
            required String keyId,
            required String actionType,
            required String deviceName,
            required String source,
          }) {
            handleRawSignal(
              keyId: keyId,
              actionType: actionType,
              deviceName: deviceName,
              source: source,
            );
          },
          onDevicesChanged: _applyWebConnectedDevices,
          capturePointerSwipe: () => capturePointerSwipeNotifier.value,
          blockBack: () => blockBackNotifier.value,
        );
      } else {
        PrayerRingWebBridge.instance.detach();
      }
    } else {
      if (active) {
        _attachHardwareKeyboard();
      } else {
        _detachHardwareKeyboard();
      }
    }
  }

  void _attachHardwareKeyboard() {
    if (_hardwareKeyboardAttached) return;
    _hardwareKeyboardAttached = true;
    HardwareKeyboard.instance.addHandler(_handleHardwareKeyEvent);
  }

  void _detachHardwareKeyboard() {
    if (!_hardwareKeyboardAttached) return;
    _hardwareKeyboardAttached = false;
    HardwareKeyboard.instance.removeHandler(_handleHardwareKeyEvent);
  }

  bool _handleHardwareKeyEvent(KeyEvent event) {
    if (!isCaptureActive) return false;
    final focusedWidget = FocusManager.instance.primaryFocus?.context?.widget;
    if (focusedWidget is EditableText) return false;
    if (HardwareKeyboard.instance.isControlPressed ||
        HardwareKeyboard.instance.isAltPressed ||
        HardwareKeyboard.instance.isMetaPressed) {
      return false;
    }
    if (event is KeyRepeatEvent) return true;
    final String? keyId = logicalKeyToRingKeyId(event.logicalKey);
    if (keyId == null) return false;

    final String actionType = event is KeyUpEvent ? 'up' : 'down';
    handleRawSignal(
      keyId: keyId,
      actionType: actionType,
      deviceName: 'Bluetooth HID Keyboard',
      source: 'hardware_keyboard',
    );
    return true;
  }

  Future<dynamic> _onNativeMethodCall(MethodCall call) async {
    if (call.method == 'onRingKey') {
      final args = call.arguments as Map<dynamic, dynamic>? ?? const {};
      final keyId = (args['keyId'] as String?) ?? '';
      final actionType = (args['action'] as String?) ?? 'down';
      final deviceName = (args['deviceName'] as String?) ?? 'Bluetooth Ring';
      final source = (args['source'] as String?) ?? 'key_event';
      if (keyId.isEmpty) return true;

      handleRawSignal(
        keyId: keyId,
        actionType: actionType,
        deviceName: deviceName,
        source: source,
      );
      return true;
    }
    return null;
  }

  // ── Pure Key Normalization & Preset Mapping (Unit-Testable) ───────────────

  static String? logicalKeyToRingKeyId(LogicalKeyboardKey key) {
    if (key == LogicalKeyboardKey.audioVolumeUp) return 'KEYCODE_VOLUME_UP';
    if (key == LogicalKeyboardKey.audioVolumeDown) return 'KEYCODE_VOLUME_DOWN';
    if (key == LogicalKeyboardKey.mediaTrackNext) return 'KEYCODE_MEDIA_NEXT';
    if (key == LogicalKeyboardKey.mediaTrackPrevious) {
      return 'KEYCODE_MEDIA_PREVIOUS';
    }
    if (key == LogicalKeyboardKey.mediaPlayPause ||
        key == LogicalKeyboardKey.mediaPlay ||
        key == LogicalKeyboardKey.mediaPause) {
      return 'KEYCODE_MEDIA_PLAY_PAUSE';
    }
    if (key == LogicalKeyboardKey.mediaStop) return 'KEYCODE_MEDIA_STOP';
    if (key == LogicalKeyboardKey.arrowDown) return 'KEYCODE_DPAD_DOWN';
    if (key == LogicalKeyboardKey.arrowUp) return 'KEYCODE_DPAD_UP';
    if (key == LogicalKeyboardKey.arrowRight) return 'KEYCODE_DPAD_RIGHT';
    if (key == LogicalKeyboardKey.arrowLeft) return 'KEYCODE_DPAD_LEFT';
    if (key == LogicalKeyboardKey.pageDown) return 'KEYCODE_PAGE_DOWN';
    if (key == LogicalKeyboardKey.pageUp) return 'KEYCODE_PAGE_UP';
    if (key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter) {
      return 'KEYCODE_ENTER';
    }
    if (key == LogicalKeyboardKey.space) return 'KEYCODE_SPACE';
    if (key == LogicalKeyboardKey.gameButtonA) return 'KEYCODE_BUTTON_A';
    if (key == LogicalKeyboardKey.gameButtonB) return 'KEYCODE_BUTTON_B';
    if (key == LogicalKeyboardKey.gameButtonC) return 'KEYCODE_BUTTON_C';
    if (key == LogicalKeyboardKey.gameButtonX) return 'KEYCODE_BUTTON_X';
    if (key == LogicalKeyboardKey.gameButtonY) return 'KEYCODE_BUTTON_Y';
    if (key == LogicalKeyboardKey.gameButtonZ) return 'KEYCODE_BUTTON_Z';
    if (key == LogicalKeyboardKey.gameButtonLeft1) return 'KEYCODE_BUTTON_L1';
    if (key == LogicalKeyboardKey.gameButtonRight1) return 'KEYCODE_BUTTON_R1';
    if (key == LogicalKeyboardKey.gameButtonLeft2) return 'KEYCODE_BUTTON_L2';
    if (key == LogicalKeyboardKey.gameButtonRight2) return 'KEYCODE_BUTTON_R2';
    if (key == LogicalKeyboardKey.gameButtonStart) {
      return 'KEYCODE_BUTTON_START';
    }
    if (key == LogicalKeyboardKey.gameButtonSelect) {
      return 'KEYCODE_BUTTON_SELECT';
    }
    if (key == LogicalKeyboardKey.gameButtonThumbLeft) {
      return 'KEYCODE_BUTTON_THUMBL';
    }
    if (key == LogicalKeyboardKey.gameButtonThumbRight) {
      return 'KEYCODE_BUTTON_THUMBR';
    }
    if (key == LogicalKeyboardKey.keyM) return 'KEYCODE_M';
    if (key == LogicalKeyboardKey.keyT) return 'KEYCODE_T';
    if (key == LogicalKeyboardKey.keyS) return 'KEYCODE_S';
    if (key == LogicalKeyboardKey.keyJ) return 'KEYCODE_J';
    if (key == LogicalKeyboardKey.keyH) return 'KEYCODE_H';
    if (key == LogicalKeyboardKey.keyI) return 'KEYCODE_I';
    if (key == LogicalKeyboardKey.keyP) return 'KEYCODE_P';
    return null;
  }

  static String humanizeKeyId(String keyId) {
    switch (keyId.toUpperCase()) {
      case 'SWIPE_UP':
        return 'Geser Atas / Tombol ▼';
      case 'SWIPE_DOWN':
        return 'Geser Bawah / Tombol ▲';
      case 'SWIPE_LEFT':
        return 'Geser Kiri / Tombol ►';
      case 'SWIPE_RIGHT':
        return 'Geser Kanan / Tombol ◄';
      case 'BT_POINTER_TAP':
        return 'Klik Tengah / Like';
      case 'JOY_DOWN':
        return 'Joystick Bawah ↓';
      case 'JOY_UP':
        return 'Joystick Atas ↑';
      case 'JOY_RIGHT':
        return 'Joystick Kanan →';
      case 'JOY_LEFT':
        return 'Joystick Kiri ←';
      case 'KEYCODE_VOLUME_UP':
        return 'Volume + / Shutter';
      case 'KEYCODE_VOLUME_DOWN':
        return 'Volume -';
      case 'KEYCODE_MEDIA_NEXT':
        return 'Media Next ⏭';
      case 'KEYCODE_MEDIA_PREVIOUS':
        return 'Media Prev ⏮';
      case 'KEYCODE_MEDIA_PLAY_PAUSE':
      case 'KEYCODE_MEDIA_PLAY':
      case 'KEYCODE_MEDIA_PAUSE':
      case 'KEYCODE_HEADSETHOOK':
        return 'Play / Pause ⏯';
      case 'KEYCODE_DPAD_DOWN':
        return 'D-Pad Bawah ↓';
      case 'KEYCODE_DPAD_UP':
        return 'D-Pad Atas ↑';
      case 'KEYCODE_DPAD_RIGHT':
        return 'D-Pad Kanan →';
      case 'KEYCODE_DPAD_LEFT':
        return 'D-Pad Kiri ←';
      case 'KEYCODE_DPAD_CENTER':
      case 'KEYCODE_ENTER':
      case 'KEYCODE_NUMPAD_ENTER':
        return 'OK / Enter';
      case 'KEYCODE_PAGE_DOWN':
        return 'Page Down';
      case 'KEYCODE_PAGE_UP':
        return 'Page Up';
      case 'KEYCODE_SPACE':
        return 'Space / Shutter';
      case 'KEYCODE_BUTTON_A':
        return 'Tombol A (R1)';
      case 'KEYCODE_BUTTON_B':
        return 'Tombol B (R1)';
      case 'KEYCODE_BUTTON_C':
        return 'Tombol C (R1)';
      case 'KEYCODE_BUTTON_X':
        return 'Tombol X (R1)';
      case 'KEYCODE_BUTTON_Y':
        return 'Tombol Y (R1)';
      case 'KEYCODE_BUTTON_Z':
        return 'Tombol Z (R1)';
      case 'KEYCODE_BUTTON_L1':
        return 'Tombol L1';
      case 'KEYCODE_BUTTON_R1':
        return 'Tombol R1';
      case 'KEYCODE_BUTTON_L2':
        return 'Tombol L2';
      case 'KEYCODE_BUTTON_R2':
        return 'Tombol R2';
      case 'KEYCODE_BUTTON_START':
        return 'Tombol Start';
      case 'KEYCODE_BUTTON_SELECT':
        return 'Tombol Select';
      case 'KEYCODE_BUTTON_THUMBL':
        return 'Tombol Thumb-L';
      case 'KEYCODE_BUTTON_THUMBR':
        return 'Tombol Thumb-R';
      case 'KEYCODE_MEDIA_STOP':
        return 'Media Stop ⏹';
      case 'KEYCODE_M':
        return 'Tombol M (Mic)';
      case 'KEYCODE_T':
        return 'Tombol T (Talqin)';
      case 'KEYCODE_S':
        return 'Tombol S (Sambung)';
      case 'KEYCODE_J':
        return 'Tombol J (Tajwid)';
      case 'KEYCODE_H':
        return 'Tombol H (Hide Ayat)';
      case 'KEYCODE_I':
        return 'Tombol I (Terjemahan)';
      case 'KEYCODE_P':
        return 'Tombol P (Player)';
      case 'KEYCODE_CAMERA':
        return 'Camera Shutter';
      case 'KEYCODE_BACK':
      case 'KEYCODE_ESCAPE':
        return 'Tombol Back';
      default:
        return keyId.replaceFirst('KEYCODE_', '').replaceAll('_', ' ');
    }
  }

  /// Resolves a normalized [keyId] into a [PrayerRingAction] for the given preset.
  PrayerRingAction resolveActionForKey(
    String keyId, {
    PrayerRingPreset? overridePreset,
  }) {
    final normalized = keyId.trim().toUpperCase();
    final activePreset = overridePreset ?? presetNotifier.value;

    PrayerRingAction applyInvert(PrayerRingAction act) {
      if (!invertDirectionNotifier.value) return act;
      if (act == PrayerRingAction.nextAyah) return PrayerRingAction.prevAyah;
      if (act == PrayerRingAction.prevAyah) return PrayerRingAction.nextAyah;
      return act;
    }

    if (activePreset != PrayerRingPreset.singleButton) {
      for (final entry in customBindingsNotifier.value.entries) {
        if (entry.value.toUpperCase() == normalized) {
          return applyInvert(entry.key);
        }
      }
      // Graceful fallback to active preset mapping for any unbound slots
    }

    switch (activePreset) {
      case PrayerRingPreset.r1Ring:
      case PrayerRingPreset.custom:
        switch (normalized) {
          case 'JOY_DOWN':
          case 'JOY_RIGHT':
          case 'SWIPE_UP':
          case 'SWIPE_LEFT':
          case 'KEYCODE_DPAD_DOWN':
          case 'KEYCODE_DPAD_RIGHT':
          case 'KEYCODE_MEDIA_NEXT':
          case 'KEYCODE_VOLUME_UP':
          case 'KEYCODE_BUTTON_A':
          case 'KEYCODE_PAGE_DOWN':
          case 'KEYCODE_SPACE':
          case 'KEYCODE_CAMERA':
            return applyInvert(PrayerRingAction.nextAyah);
          case 'JOY_UP':
          case 'JOY_LEFT':
          case 'SWIPE_DOWN':
          case 'SWIPE_RIGHT':
          case 'KEYCODE_DPAD_UP':
          case 'KEYCODE_DPAD_LEFT':
          case 'KEYCODE_MEDIA_PREVIOUS':
          case 'KEYCODE_VOLUME_DOWN':
          case 'KEYCODE_BUTTON_B':
          case 'KEYCODE_PAGE_UP':
            return applyInvert(PrayerRingAction.prevAyah);
          case 'KEYCODE_MEDIA_PLAY_PAUSE':
          case 'KEYCODE_MEDIA_PLAY':
          case 'KEYCODE_MEDIA_PAUSE':
          case 'KEYCODE_HEADSETHOOK':
          case 'KEYCODE_ENTER':
          case 'KEYCODE_NUMPAD_ENTER':
          case 'KEYCODE_DPAD_CENTER':
          case 'KEYCODE_BUTTON_C':
          case 'KEYCODE_BUTTON_X':
          case 'BT_POINTER_TAP':
            return PrayerRingAction.nextRakaat;
          case 'KEYCODE_BUTTON_Y':
          case 'KEYCODE_BUTTON_START':
          case 'KEYCODE_M':
            return PrayerRingAction.toggleMic;
          case 'KEYCODE_BUTTON_L1':
          case 'KEYCODE_T':
            return PrayerRingAction.toggleTalqin;
          case 'KEYCODE_BUTTON_R1':
          case 'KEYCODE_S':
            return PrayerRingAction.toggleSambungAyat;
          case 'KEYCODE_BUTTON_L2':
          case 'KEYCODE_BUTTON_Z':
          case 'KEYCODE_J':
            return PrayerRingAction.toggleTajwid;
          case 'KEYCODE_BUTTON_R2':
          case 'KEYCODE_BUTTON_SELECT':
          case 'KEYCODE_H':
            return PrayerRingAction.toggleHideAyat;
          case 'KEYCODE_BUTTON_THUMBL':
          case 'KEYCODE_I':
            return PrayerRingAction.toggleTranslation;
          case 'KEYCODE_BUTTON_THUMBR':
          case 'KEYCODE_MEDIA_STOP':
          case 'KEYCODE_P':
            return PrayerRingAction.togglePlayerMode;
          default:
            return PrayerRingAction.none;
        }

      case PrayerRingPreset.tiktokRing:
        switch (normalized) {
          // On TikTok / E-Book BT remotes (D01/D07/Y1/B10), pressing ▼ sends
          // SWIPE_UP (scroll to next video) & pressing ► sends SWIPE_LEFT.
          case 'SWIPE_UP':
          case 'SWIPE_LEFT':
          case 'KEYCODE_VOLUME_DOWN':
          case 'KEYCODE_DPAD_DOWN':
          case 'KEYCODE_DPAD_RIGHT':
          case 'KEYCODE_PAGE_DOWN':
          case 'KEYCODE_MEDIA_NEXT':
          case 'JOY_DOWN':
          case 'JOY_RIGHT':
            return applyInvert(PrayerRingAction.nextAyah);
          // Pressing ▲ sends SWIPE_DOWN & pressing ◄ sends SWIPE_RIGHT.
          case 'SWIPE_DOWN':
          case 'SWIPE_RIGHT':
          case 'KEYCODE_VOLUME_UP':
          case 'KEYCODE_DPAD_UP':
          case 'KEYCODE_DPAD_LEFT':
          case 'KEYCODE_PAGE_UP':
          case 'KEYCODE_MEDIA_PREVIOUS':
          case 'JOY_UP':
          case 'JOY_LEFT':
            return applyInvert(PrayerRingAction.prevAyah);
          case 'BT_POINTER_TAP':
          case 'KEYCODE_ENTER':
          case 'KEYCODE_DPAD_CENTER':
          case 'KEYCODE_MEDIA_PLAY_PAUSE':
          case 'KEYCODE_MEDIA_PLAY':
          case 'KEYCODE_MEDIA_PAUSE':
          case 'KEYCODE_HEADSETHOOK':
          case 'KEYCODE_SPACE':
            return PrayerRingAction.nextRakaat;
          case 'KEYCODE_CAMERA':
          case 'KEYCODE_BUTTON_Y':
          case 'KEYCODE_BUTTON_START':
          case 'KEYCODE_M':
            return PrayerRingAction.toggleMic;
          case 'KEYCODE_BUTTON_L1':
          case 'KEYCODE_T':
            return PrayerRingAction.toggleTalqin;
          case 'KEYCODE_BUTTON_R1':
          case 'KEYCODE_S':
            return PrayerRingAction.toggleSambungAyat;
          case 'KEYCODE_BUTTON_L2':
          case 'KEYCODE_BUTTON_Z':
          case 'KEYCODE_J':
            return PrayerRingAction.toggleTajwid;
          case 'KEYCODE_BUTTON_R2':
          case 'KEYCODE_BUTTON_SELECT':
          case 'KEYCODE_H':
            return PrayerRingAction.toggleHideAyat;
          case 'KEYCODE_BUTTON_THUMBL':
          case 'KEYCODE_I':
            return PrayerRingAction.toggleTranslation;
          case 'KEYCODE_BUTTON_THUMBR':
          case 'KEYCODE_MEDIA_STOP':
          case 'KEYCODE_P':
            return PrayerRingAction.togglePlayerMode;
          default:
            return PrayerRingAction.none;
        }

      case PrayerRingPreset.singleButton:
        // Handled via 1x tap / 2x tap / long-press state machine
        return PrayerRingAction.nextAyah;
    }
  }

  // ── Core Signal Processing Pipeline ───────────────────────────────────────

  /// Simulates a ring press directly from the Connection Tester UI.
  void simulateSignal(
    String keyId, {
    String deviceName = 'Simulasi R1 Ring',
  }) {
    handleRawSignal(
      keyId: keyId,
      actionType: 'down',
      deviceName: deviceName,
      source: 'simulated',
      bypassDebounce: true,
    );
    if (presetNotifier.value == PrayerRingPreset.singleButton) {
      handleRawSignal(
        keyId: keyId,
        actionType: 'up',
        deviceName: deviceName,
        source: 'simulated',
        bypassDebounce: true,
      );
    }
  }

  void handleRawSignal({
    required String keyId,
    required String actionType,
    required String deviceName,
    required String source,
    DateTime? nowOverride,
    bool bypassDebounce = false,
  }) {
    final normalized = keyId.trim().toUpperCase();
    if (normalized.isEmpty) return;

    // On Web (Vercel), remember the active Bluetooth/HID/Gamepad remote as soon
    // as its first live signal arrives so the UI badge flips to Connected.
    if (source.startsWith('web_') && source != 'simulated') {
      final bool isGamepad = source == 'web_gamepad';
      final detected = RingInputDeviceInfo(
        id: isGamepad ? 1000 : 1099,
        name: deviceName.trim().isNotEmpty
            ? deviceName.trim()
            : 'Remote Bluetooth Web',
        isExternal: true,
        sourcesLabel: isGamepad
            ? 'Web Gamepad / Joystick'
            : (source == 'web_swipe'
                ? 'Web Pointer Swipe'
                : (source == 'web_media' ? 'Web MediaSession' : 'Web HID')),
        hasJoystick: isGamepad,
        hasGamepad: isGamepad,
      );
      if (_detectedWebDevice?.name != detected.name ||
          connectedDevicesNotifier.value.isEmpty) {
        _detectedWebDevice = detected;
        _applyWebConnectedDevices(
          PrayerRingWebBridge.instance.scanConnectedDevices(),
        );
      }
    }

    // 1. Auto-Learn Calibration Mode intercepts the very first key DOWN
    final learnTarget = learningTargetNotifier.value;
    if (learnTarget != null) {
      if (actionType != 'down') return;
      learningTargetNotifier.value = null;
      unawaited(bindCustomKey(learnTarget, normalized));
      final ev = RingSignalEvent(
        timestamp: nowOverride ?? DateTime.now(),
        keyId: normalized,
        displayName: humanizeKeyId(normalized),
        deviceName: deviceName,
        actionType: 'down',
        source: source,
        mappedAction: learnTarget,
      );
      _recordSignal(ev);
      if (hapticFeedbackNotifier.value) {
        HapticFeedback.mediumImpact();
      }
      return;
    }

    // 2. Single-Button Shutter Gesture State Machine (1x Tap / 2x Tap / Hold)
    if (presetNotifier.value == PrayerRingPreset.singleButton) {
      _handleSingleButtonSignal(
        keyId: normalized,
        actionType: actionType,
        deviceName: deviceName,
        source: source,
        now: nowOverride ?? DateTime.now(),
      );
      return;
    }

    // 3. Standard multi-button / R1 / TikTok / Custom: trigger on key DOWN
    if (actionType != 'down') return;

    final mapped = resolveActionForKey(normalized);
    _dispatchWithDebounce(
      keyId: normalized,
      actionType: actionType,
      deviceName: deviceName,
      source: source,
      mappedAction: mapped,
      now: nowOverride ?? DateTime.now(),
      bypassDebounce: bypassDebounce,
    );
  }

  void _handleSingleButtonSignal({
    required String keyId,
    required String actionType,
    required String deviceName,
    required String source,
    required DateTime now,
  }) {
    if (actionType == 'down') {
      _activeSingleKeyId = keyId;
      _activeSingleDeviceName = deviceName;
      _activeSingleSource = source;
      _singleButtonLongPressed = false;

      // Second tap inside 320ms window => Previous Ayah!
      if (_singleTapTimer != null && _singleTapTimer!.isActive) {
        _singleTapTimer!.cancel();
        _singleTapTimer = null;
        _longPressTimer?.cancel();
        _longPressTimer = null;
        _singleButtonDoubleTapped = true;
        _dispatchWithDebounce(
          keyId: keyId,
          actionType: 'double_tap',
          deviceName: deviceName,
          source: source,
          mappedAction: PrayerRingAction.prevAyah,
          now: now,
          bypassDebounce: true,
        );
        return;
      }

      _singleButtonDoubleTapped = false;
      // Start long-press detector (>= 700ms => Next Rakaat)
      _longPressTimer?.cancel();
      _longPressTimer = Timer(const Duration(milliseconds: 700), () {
        _singleButtonLongPressed = true;
        _singleTapTimer?.cancel();
        _singleTapTimer = null;
        _dispatchWithDebounce(
          keyId: _activeSingleKeyId ?? keyId,
          actionType: 'long_press',
          deviceName: _activeSingleDeviceName,
          source: _activeSingleSource,
          mappedAction: PrayerRingAction.nextRakaat,
          now: DateTime.now(),
          bypassDebounce: true,
        );
      });
    } else if (actionType == 'up') {
      _longPressTimer?.cancel();
      _longPressTimer = null;
      if (_singleButtonLongPressed) {
        _singleButtonLongPressed = false;
        return;
      }
      if (_singleButtonDoubleTapped) {
        _singleButtonDoubleTapped = false;
        return;
      }
      // Wait 320ms to see if a second tap arrives; otherwise fire Next Ayah
      _singleTapTimer?.cancel();
      _singleTapTimer = Timer(const Duration(milliseconds: 320), () {
        _singleTapTimer = null;
        _dispatchWithDebounce(
          keyId: _activeSingleKeyId ?? keyId,
          actionType: 'down',
          deviceName: _activeSingleDeviceName,
          source: _activeSingleSource,
          mappedAction: PrayerRingAction.nextAyah,
          now: DateTime.now(),
        );
      });
    }
  }

  void _dispatchWithDebounce({
    required String keyId,
    required String actionType,
    required String deviceName,
    required String source,
    required PrayerRingAction mappedAction,
    required DateTime now,
    bool bypassDebounce = false,
  }) {
    final RingRemoteConsumer? activeConsumer =
        _testerSheetActive ? null : _activeConsumer;
    int minGap = debounceMsNotifier.value;
    if (activeConsumer?.maxDebounceMs != null) {
      minGap = math.min(minGap, activeConsumer!.maxDebounceMs!);
    }
    final bool debounced = !bypassDebounce &&
        _lastDispatchedAt != null &&
        now.difference(_lastDispatchedAt!).inMilliseconds < minGap;

    final ev = RingSignalEvent(
      timestamp: now,
      keyId: keyId,
      displayName: humanizeKeyId(keyId),
      deviceName: deviceName,
      actionType: actionType,
      source: source,
      mappedAction: mappedAction,
      wasDebounced: debounced,
    );
    _recordSignal(ev);

    if (debounced || mappedAction == PrayerRingAction.none) return;
    _lastDispatchedAt = now;

    if (hapticFeedbackNotifier.value) {
      HapticFeedback.selectionClick();
    }

    if (_testerSheetActive) {
      onTesterSignal?.call(mappedAction, ev);
    } else if (activeConsumer != null) {
      activeConsumer.onAction(mappedAction, ev);
    } else if (_prayerScreenActive && isRingEnabled) {
      onPrayerAction?.call(mappedAction, ev);
    }
  }

  void _recordSignal(RingSignalEvent ev) {
    lastSignalNotifier.value = ev;
    totalSignalsCountNotifier.value = totalSignalsCountNotifier.value + 1;
    final nextLog = [ev, ...recentSignalsNotifier.value];
    if (nextLog.length > 12) {
      nextLog.removeRange(12, nextLog.length);
    }
    recentSignalsNotifier.value = nextLog;
  }

  void _cancelSingleButtonTimers() {
    _singleTapTimer?.cancel();
    _singleTapTimer = null;
    _longPressTimer?.cancel();
    _longPressTimer = null;
    _singleButtonLongPressed = false;
    _singleButtonDoubleTapped = false;
  }
}

/// A registered screen-level consumer of Ring Remote signals (LIFO stack).
class RingRemoteConsumer {
  final String id;
  final void Function(PrayerRingAction action, RingSignalEvent event) onAction;

  /// Optional upper cap on debounce (e.g. `180` ms for fast 33× Tasbih clicks).
  final int? maxDebounceMs;

  /// When true, receives signals even if `inputMode == voiceOnly`.
  final bool bypassInputModeGate;

  const RingRemoteConsumer({
    required this.id,
    required this.onAction,
    this.maxDebounceMs,
    this.bypassInputModeGate = false,
  });
}
