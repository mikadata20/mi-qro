import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:math' as math;

typedef WebRingSignalCallback = void Function({
  required String keyId,
  required String actionType,
  required String deviceName,
  required String source,
});

typedef WebRingDevicesCallback = void Function(
  List<Map<String, dynamic>> devices,
);

@JS('window')
external JSObject get _window;

@JS('navigator')
external JSObject get _navigator;

@JS('document')
external JSObject get _document;

/// Web Remote Bridge enabling Bluetooth phone remotes (Magicsee R1, TikTok
/// `▲▼◄►` scroll rings, Bluetooth HID keyboards & gamepads) on Vercel / Web.
///
/// Captures four standard Web APIs simultaneously:
/// 1. **Web Gamepad API (`navigator.getGamepads()`)** — Magicsee R1 Mode Game
///    (`M+C` / `M+B`) & Bluetooth gamepads (joystick + A/B/C/D + D-Pad).
/// 2. **Global `window` Keydown/Keyup** — Arrow, PageUp/Down, Enter, Space,
///    MediaTrackNext/Previous, Volume keys (bypassing Flutter focus quirks).
/// 3. **Web Pointer / Synthetic Swipe Detector** — TikTok `▲▼◄►` remotes &
///    Magicsee R1 Mode Mouse (`M+D`) that emit mouse/pinpoint-touch flicks.
/// 4. **Web MediaSession API (`navigator.mediaSession`)** — hardware media
///    next/prev/play-pause keys on mobile browsers.
class PrayerRingWebBridge {
  PrayerRingWebBridge._();
  static final PrayerRingWebBridge instance = PrayerRingWebBridge._();

  bool get isSupported => true;

  bool _attached = false;
  WebRingSignalCallback? _onSignal;
  WebRingDevicesCallback? _onDevicesChanged;
  bool Function()? _capturePointerSwipe;
  bool Function()? _blockBack;

  JSFunction? _keyDownHandler;
  JSFunction? _keyUpHandler;
  JSFunction? _pointerDownHandler;
  JSFunction? _pointerMoveHandler;
  JSFunction? _pointerUpHandler;
  JSFunction? _pointerCancelHandler;
  JSFunction? _gamepadConnectedHandler;
  JSFunction? _gamepadDisconnectedHandler;

  Timer? _gamepadPollTimer;
  final Map<int, Set<int>> _prevGamepadButtons = <int, Set<int>>{};
  final Map<int, Set<String>> _prevGamepadAxes = <int, Set<String>>{};

  // Active pointer-swipe gesture tracking (TikTok remote / BT mouse)
  bool _ptrActive = false;
  int _ptrId = -1;
  String _ptrType = '';
  double _ptrStartX = 0;
  double _ptrStartY = 0;
  double _ptrLastX = 0;
  double _ptrLastY = 0;
  double _ptrPathLen = 0;
  int _ptrStartMs = 0;
  bool _ptrIsPinpointTouch = false;

  void attach({
    required WebRingSignalCallback onSignal,
    required WebRingDevicesCallback onDevicesChanged,
    required bool Function() capturePointerSwipe,
    required bool Function() blockBack,
  }) {
    _onSignal = onSignal;
    _onDevicesChanged = onDevicesChanged;
    _capturePointerSwipe = capturePointerSwipe;
    _blockBack = blockBack;

    if (_attached) {
      _notifyDevices();
      return;
    }
    _attached = true;

    _attachKeyboardListeners();
    _attachPointerListeners();
    _attachGamepadListeners();
    _attachMediaSessionHandlers();
    _notifyDevices();
  }

  void detach() {
    if (!_attached) return;
    _attached = false;

    _gamepadPollTimer?.cancel();
    _gamepadPollTimer = null;
    _prevGamepadButtons.clear();
    _prevGamepadAxes.clear();
    _ptrActive = false;

    _removeWindowListener('keydown', _keyDownHandler, capture: true);
    _removeWindowListener('keyup', _keyUpHandler, capture: true);
    _removeWindowListener('pointerdown', _pointerDownHandler, capture: true);
    _removeWindowListener('pointermove', _pointerMoveHandler, capture: true);
    _removeWindowListener('pointerup', _pointerUpHandler, capture: true);
    _removeWindowListener('pointercancel', _pointerCancelHandler, capture: true);
    _removeWindowListener('gamepadconnected', _gamepadConnectedHandler);
    _removeWindowListener('gamepaddisconnected', _gamepadDisconnectedHandler);

    _keyDownHandler = null;
    _keyUpHandler = null;
    _pointerDownHandler = null;
    _pointerMoveHandler = null;
    _pointerUpHandler = null;
    _pointerCancelHandler = null;
    _gamepadConnectedHandler = null;
    _gamepadDisconnectedHandler = null;

    _clearMediaSessionHandlers();
  }

  static int _jsInt(JSAny? v, [int fallback = 0]) =>
      (v != null && v.isA<JSNumber>()) ? (v as JSNumber).toDartInt : fallback;

  static double _jsDouble(JSAny? v, [double fallback = 0.0]) =>
      (v != null && v.isA<JSNumber>())
          ? (v as JSNumber).toDartDouble
          : fallback;

  static bool _jsBool(JSAny? v, [bool fallback = false]) =>
      (v != null && v.isA<JSBoolean>()) ? (v as JSBoolean).toDart : fallback;

  static String _jsString(JSAny? v, [String fallback = '']) =>
      (v != null && v.isA<JSString>()) ? (v as JSString).toDart : fallback;

  List<Map<String, dynamic>> scanConnectedDevices() {
    final devices = <Map<String, dynamic>>[];
    try {
      final getGp = _navigator.getProperty<JSAny?>('getGamepads'.toJS);
      if (getGp == null || getGp.isUndefinedOrNull) return devices;
      final list = _navigator.callMethod<JSAny?>('getGamepads'.toJS);
      if (list == null || list.isUndefinedOrNull) return devices;
      final gpObj = list as JSObject;
      final int len = _jsInt(gpObj.getProperty<JSAny?>('length'.toJS));
      for (int i = 0; i < len; i++) {
        final item = gpObj.getProperty<JSAny?>(i.toJS);
        if (item == null || item.isUndefinedOrNull) continue;
        final gp = item as JSObject;
        final bool connected =
            _jsBool(gp.getProperty<JSAny?>('connected'.toJS), true);
        if (!connected) continue;
        final String idStr = _jsString(gp.getProperty<JSAny?>('id'.toJS)).trim();
        final String rawName =
            idStr.isNotEmpty ? idStr : 'Bluetooth Remote Gamepad';
        final axesAny = gp.getProperty<JSAny?>('axes'.toJS);
        int axesLen = 0;
        if (axesAny != null && !axesAny.isUndefinedOrNull) {
          axesLen =
              _jsInt((axesAny as JSObject).getProperty<JSAny?>('length'.toJS));
        }
        devices.add(<String, dynamic>{
          'id': 1000 + i,
          'name': rawName,
          'isExternal': true,
          'sourcesLabel': 'Web Gamepad / Joystick',
          'hasJoystick': axesLen >= 2,
          'hasGamepad': true,
        });
      }
    } catch (_) {}
    return devices;
  }

  void _notifyDevices() {
    final cb = _onDevicesChanged;
    if (cb == null) return;
    cb(scanConnectedDevices());
  }

  // ── 1. Global Keyboard / Media / Arrow Listener ───────────────────────────

  void _attachKeyboardListeners() {
    _keyDownHandler = ((JSObject evt) {
      _handleDomKey(evt, isUp: false);
    }).toJS;
    _keyUpHandler = ((JSObject evt) {
      _handleDomKey(evt, isUp: true);
    }).toJS;
    _addWindowListener('keydown', _keyDownHandler!, capture: true);
    _addWindowListener('keyup', _keyUpHandler!, capture: true);
  }

  bool _isTypingInTextField() {
    try {
      final active = _document.getProperty<JSAny?>('activeElement'.toJS);
      if (active == null || active.isUndefinedOrNull) return false;
      final el = active as JSObject;
      final String tag =
          _jsString(el.getProperty<JSAny?>('tagName'.toJS)).toUpperCase();
      if (tag == 'INPUT' || tag == 'TEXTAREA' || tag == 'SELECT') {
        // Ignore Flutter's hidden text editing proxy if not actively focused
        return true;
      }
      if (_jsBool(el.getProperty<JSAny?>('isContentEditable'.toJS))) return true;
    } catch (_) {}
    return false;
  }

  void _handleDomKey(JSObject evt, {required bool isUp}) {
    if (!_attached) return;
    if (_isTypingInTextField()) return;
    if (_jsBool(evt.getProperty<JSAny?>('ctrlKey'.toJS)) ||
        _jsBool(evt.getProperty<JSAny?>('altKey'.toJS)) ||
        _jsBool(evt.getProperty<JSAny?>('metaKey'.toJS))) {
      return;
    }

    if (!isUp && _jsBool(evt.getProperty<JSAny?>('repeat'.toJS))) {
      _tryPreventDefault(evt);
      return;
    }

    final String key = _jsString(evt.getProperty<JSAny?>('key'.toJS));
    final String code = _jsString(evt.getProperty<JSAny?>('code'.toJS));

    final String? ringKeyId = _mapDomKeyToRingKeyId(
      key,
      code,
      blockBack: _blockBack?.call() ?? false,
    );
    if (ringKeyId == null) return;

    _tryPreventDefault(evt);
    _onSignal?.call(
      keyId: ringKeyId,
      actionType: isUp ? 'up' : 'down',
      deviceName: 'Remote Bluetooth Web (HID)',
      source: 'web_keyboard',
    );
  }

  static String? _mapDomKeyToRingKeyId(
    String key,
    String code, {
    required bool blockBack,
  }) {
    switch (key) {
      case 'AudioVolumeUp':
      case 'VolumeUp':
        return 'KEYCODE_VOLUME_UP';
      case 'AudioVolumeDown':
      case 'VolumeDown':
        return 'KEYCODE_VOLUME_DOWN';
      case 'MediaTrackNext':
        return 'KEYCODE_MEDIA_NEXT';
      case 'MediaTrackPrevious':
        return 'KEYCODE_MEDIA_PREVIOUS';
      case 'MediaPlayPause':
      case 'MediaPlay':
      case 'MediaPause':
        return 'KEYCODE_MEDIA_PLAY_PAUSE';
      case 'MediaStop':
        return 'KEYCODE_MEDIA_STOP';
      case 'ArrowDown':
        return 'KEYCODE_DPAD_DOWN';
      case 'ArrowUp':
        return 'KEYCODE_DPAD_UP';
      case 'ArrowRight':
        return 'KEYCODE_DPAD_RIGHT';
      case 'ArrowLeft':
        return 'KEYCODE_DPAD_LEFT';
      case 'PageDown':
        return 'KEYCODE_PAGE_DOWN';
      case 'PageUp':
        return 'KEYCODE_PAGE_UP';
      case 'Enter':
        return 'KEYCODE_ENTER';
      case ' ':
      case 'Spacebar':
        return 'KEYCODE_SPACE';
      case 'm':
      case 'M':
        return 'KEYCODE_M';
      case 't':
      case 'T':
        return 'KEYCODE_T';
      case 's':
      case 'S':
        return 'KEYCODE_S';
      case 'j':
      case 'J':
        return 'KEYCODE_J';
      case 'h':
      case 'H':
        return 'KEYCODE_H';
      case 'i':
      case 'I':
        return 'KEYCODE_I';
      case 'p':
      case 'P':
        return 'KEYCODE_P';
      case 'Escape':
      case 'GoBack':
      case 'BrowserBack':
        return blockBack ? 'KEYCODE_BACK' : null;
    }
    switch (code) {
      case 'AudioVolumeUp':
      case 'VolumeUp':
        return 'KEYCODE_VOLUME_UP';
      case 'AudioVolumeDown':
      case 'VolumeDown':
        return 'KEYCODE_VOLUME_DOWN';
      case 'MediaTrackNext':
        return 'KEYCODE_MEDIA_NEXT';
      case 'MediaTrackPrevious':
        return 'KEYCODE_MEDIA_PREVIOUS';
      case 'MediaPlayPause':
        return 'KEYCODE_MEDIA_PLAY_PAUSE';
      case 'MediaStop':
        return 'KEYCODE_MEDIA_STOP';
      case 'NumpadEnter':
        return 'KEYCODE_ENTER';
    }
    return null;
  }

  // ── 2. Web Pointer / Synthetic Swipe Detector (TikTok Remote & R1 Mouse) ──

  void _attachPointerListeners() {
    _pointerDownHandler = ((JSObject evt) {
      _onPointerDown(evt);
    }).toJS;
    _pointerMoveHandler = ((JSObject evt) {
      _onPointerMove(evt);
    }).toJS;
    _pointerUpHandler = ((JSObject evt) {
      _onPointerEnd(evt, cancelled: false);
    }).toJS;
    _pointerCancelHandler = ((JSObject evt) {
      _onPointerEnd(evt, cancelled: true);
    }).toJS;

    _addWindowListener('pointerdown', _pointerDownHandler!, capture: true);
    _addWindowListener('pointermove', _pointerMoveHandler!, capture: true);
    _addWindowListener('pointerup', _pointerUpHandler!, capture: true);
    _addWindowListener('pointercancel', _pointerCancelHandler!, capture: true);
  }

  bool _isMobileTouchDevice() {
    try {
      if (_jsInt(_navigator.getProperty<JSAny?>('maxTouchPoints'.toJS)) > 0) {
        return true;
      }
    } catch (_) {}
    return false;
  }

  void _onPointerDown(JSObject evt) {
    if (!_attached) return;
    if (!(_capturePointerSwipe?.call() ?? true)) return;

    final String pType = _jsString(evt.getProperty<JSAny?>('pointerType'.toJS));
    final int pId = _jsInt(evt.getProperty<JSAny?>('pointerId'.toJS));
    final double x = _jsDouble(evt.getProperty<JSAny?>('clientX'.toJS));
    final double y = _jsDouble(evt.getProperty<JSAny?>('clientY'.toJS));
    final double w = _jsDouble(evt.getProperty<JSAny?>('width'.toJS), 20.0);
    final double h = _jsDouble(evt.getProperty<JSAny?>('height'.toJS), 20.0);

    // On Android Chrome, Bluetooth TikTok scroll remotes emulate either:
    //  (a) pointerType === 'mouse' / 'pen' on a touch phone, OR
    //  (b) pointerType === 'touch' with synthetic pinpoint contact (width <= 2.5px
    //      & height <= 2.5px), whereas a real human finger is ~18-45px wide!
    final bool isPinpointTouch = pType == 'touch' && w <= 2.5 && h <= 2.5;
    final bool isExternalMouseOnMobile =
        (pType == 'mouse' || pType == 'pen') && _isMobileTouchDevice();

    if (!isPinpointTouch && !isExternalMouseOnMobile) {
      _ptrActive = false;
      return;
    }

    _ptrActive = true;
    _ptrId = pId;
    _ptrType = pType;
    _ptrStartX = x;
    _ptrStartY = y;
    _ptrLastX = x;
    _ptrLastY = y;
    _ptrPathLen = 0;
    _ptrStartMs = DateTime.now().millisecondsSinceEpoch;
    _ptrIsPinpointTouch = isPinpointTouch;
  }

  void _onPointerMove(JSObject evt) {
    if (!_ptrActive) return;
    final int pId = _jsInt(evt.getProperty<JSAny?>('pointerId'.toJS));
    if (pId != _ptrId) return;

    final double x =
        _jsDouble(evt.getProperty<JSAny?>('clientX'.toJS), _ptrLastX);
    final double y =
        _jsDouble(evt.getProperty<JSAny?>('clientY'.toJS), _ptrLastY);

    final double stepDx = x - _ptrLastX;
    final double stepDy = y - _ptrLastY;
    final double step = math.sqrt(stepDx * stepDx + stepDy * stepDy);
    _ptrPathLen += step;
    _ptrLastX = x;
    _ptrLastY = y;
  }

  void _onPointerEnd(JSObject evt, {required bool cancelled}) {
    if (!_ptrActive) return;
    final int pId = _jsInt(evt.getProperty<JSAny?>('pointerId'.toJS));
    if (pId != _ptrId) return;

    _ptrActive = false;
    if (!cancelled) {
      _ptrLastX = _jsDouble(evt.getProperty<JSAny?>('clientX'.toJS), _ptrLastX);
      _ptrLastY = _jsDouble(evt.getProperty<JSAny?>('clientY'.toJS), _ptrLastY);
    }

    final int elapsedMs = DateTime.now().millisecondsSinceEpoch - _ptrStartMs;
    final double dx = _ptrLastX - _ptrStartX;
    final double dy = _ptrLastY - _ptrStartY;
    final double dist = math.sqrt(dx * dx + dy * dy);

    // Require a clear fast straight swipe (characteristic of TikTok ▲▼◄► remote)
    final double minDist = _ptrIsPinpointTouch ? 32.0 : 24.0;
    final double straightness = _ptrPathLen > 1.0 ? (dist / _ptrPathLen) : 1.0;

    if (dist >= minDist && elapsedMs <= 650 && straightness >= 0.80) {
      final String keyId;
      if (dx.abs() >= dy.abs()) {
        keyId = dx > 0 ? 'SWIPE_RIGHT' : 'SWIPE_LEFT';
      } else {
        keyId = dy < 0 ? 'SWIPE_UP' : 'SWIPE_DOWN';
      }
      _onSignal?.call(
        keyId: keyId,
        actionType: 'down',
        deviceName: _ptrType == 'mouse'
            ? 'Remote Bluetooth Web (Mouse)'
            : 'Remote TikTok Web (Swipe)',
        source: 'web_swipe',
      );
    }
  }

  // ── 3. Web Gamepad API (Magicsee R1 Mode Game M+C / M+B) ──────────────────

  void _attachGamepadListeners() {
    _gamepadConnectedHandler = ((JSObject _) {
      _notifyDevices();
    }).toJS;
    _gamepadDisconnectedHandler = ((JSObject _) {
      _prevGamepadButtons.clear();
      _prevGamepadAxes.clear();
      _notifyDevices();
    }).toJS;

    _addWindowListener('gamepadconnected', _gamepadConnectedHandler!);
    _addWindowListener('gamepaddisconnected', _gamepadDisconnectedHandler!);

    _gamepadPollTimer?.cancel();
    _gamepadPollTimer = Timer.periodic(
      const Duration(milliseconds: 45),
      (_) => _pollGamepads(),
    );
  }

  void _pollGamepads() {
    if (!_attached) return;
    try {
      final getGp = _navigator.getProperty<JSAny?>('getGamepads'.toJS);
      if (getGp == null || getGp.isUndefinedOrNull) return;
      final list = _navigator.callMethod<JSAny?>('getGamepads'.toJS);
      if (list == null || list.isUndefinedOrNull) return;
      final gpObj = list as JSObject;
      final int len = _jsInt(gpObj.getProperty<JSAny?>('length'.toJS));

      for (int i = 0; i < len; i++) {
        final item = gpObj.getProperty<JSAny?>(i.toJS);
        if (item == null || item.isUndefinedOrNull) continue;
        final gp = item as JSObject;
        if (!_jsBool(gp.getProperty<JSAny?>('connected'.toJS), true)) continue;

        final String idStr = _jsString(gp.getProperty<JSAny?>('id'.toJS)).trim();
        final String deviceName =
            idStr.isNotEmpty ? idStr : 'Magicsee R1 (Web Gamepad)';

        // Buttons
        final prevBtns = _prevGamepadButtons.putIfAbsent(i, () => <int>{});
        final currBtns = <int>{};
        final btnsAny = gp.getProperty<JSAny?>('buttons'.toJS);
        if (btnsAny != null && !btnsAny.isUndefinedOrNull) {
          final btnsObj = btnsAny as JSObject;
          final int bLen = _jsInt(btnsObj.getProperty<JSAny?>('length'.toJS));
          for (int b = 0; b < bLen; b++) {
            final bItem = btnsObj.getProperty<JSAny?>(b.toJS);
            if (bItem == null || bItem.isUndefinedOrNull) continue;
            final bObj = bItem as JSObject;
            final bool pressed =
                _jsBool(bObj.getProperty<JSAny?>('pressed'.toJS)) ||
                    _jsDouble(bObj.getProperty<JSAny?>('value'.toJS)) > 0.5;
            if (pressed) currBtns.add(b);
          }
        }

        for (final b in currBtns) {
          if (!prevBtns.contains(b)) {
            _onSignal?.call(
              keyId: _mapGamepadButtonToKeyId(b),
              actionType: 'down',
              deviceName: deviceName,
              source: 'web_gamepad',
            );
          }
        }
        for (final b in prevBtns) {
          if (!currBtns.contains(b)) {
            _onSignal?.call(
              keyId: _mapGamepadButtonToKeyId(b),
              actionType: 'up',
              deviceName: deviceName,
              source: 'web_gamepad',
            );
          }
        }
        prevBtns
          ..clear()
          ..addAll(currBtns);

        // Joystick axes (axes[0] = X, axes[1] = Y) with hysteresis deadzone
        final prevAxes = _prevGamepadAxes.putIfAbsent(i, () => <String>{});
        final nextAxes = <String>{};
        final axesAny = gp.getProperty<JSAny?>('axes'.toJS);
        if (axesAny != null && !axesAny.isUndefinedOrNull) {
          final axesObj = axesAny as JSObject;
          final int aLen = _jsInt(axesObj.getProperty<JSAny?>('length'.toJS));
          final double ax =
              aLen >= 1 ? _jsDouble(axesObj.getProperty<JSAny?>(0.toJS)) : 0.0;
          final double ay =
              aLen >= 2 ? _jsDouble(axesObj.getProperty<JSAny?>(1.toJS)) : 0.0;

          _evalAxis(ax, 'JOY_RIGHT', 'JOY_LEFT', prevAxes, nextAxes);
          _evalAxis(ay, 'JOY_DOWN', 'JOY_UP', prevAxes, nextAxes);
        }

        for (final dir in nextAxes) {
          if (!prevAxes.contains(dir)) {
            _onSignal?.call(
              keyId: dir,
              actionType: 'down',
              deviceName: deviceName,
              source: 'web_gamepad',
            );
          }
        }
        for (final dir in prevAxes) {
          if (!nextAxes.contains(dir)) {
            _onSignal?.call(
              keyId: dir,
              actionType: 'up',
              deviceName: deviceName,
              source: 'web_gamepad',
            );
          }
        }
        prevAxes
          ..clear()
          ..addAll(nextAxes);
      }
    } catch (_) {}
  }

  static void _evalAxis(
    double value,
    String posKey,
    String negKey,
    Set<String> prev,
    Set<String> next,
  ) {
    const double engage = 0.55;
    const double release = 0.25;
    if (value >= engage || (prev.contains(posKey) && value >= release)) {
      next.add(posKey);
    } else if (value <= -engage ||
        (prev.contains(negKey) && value <= -release)) {
      next.add(negKey);
    }
  }

  static String _mapGamepadButtonToKeyId(int index) {
    switch (index) {
      case 0:
        return 'KEYCODE_BUTTON_A';
      case 1:
        return 'KEYCODE_BUTTON_B';
      case 2:
        return 'KEYCODE_BUTTON_X';
      case 3:
        return 'KEYCODE_BUTTON_Y';
      case 4:
        return 'KEYCODE_BUTTON_L1';
      case 5:
        return 'KEYCODE_BUTTON_R1';
      case 6:
        return 'KEYCODE_BUTTON_L2';
      case 7:
        return 'KEYCODE_BUTTON_R2';
      case 8:
        return 'KEYCODE_BUTTON_SELECT';
      case 9:
        return 'KEYCODE_BUTTON_START';
      case 10:
        return 'KEYCODE_BUTTON_THUMBL';
      case 11:
        return 'KEYCODE_BUTTON_THUMBR';
      case 12:
        return 'KEYCODE_DPAD_UP';
      case 13:
        return 'KEYCODE_DPAD_DOWN';
      case 14:
        return 'KEYCODE_DPAD_LEFT';
      case 15:
        return 'KEYCODE_DPAD_RIGHT';
      default:
        return 'KEYCODE_BUTTON_C';
    }
  }

  // ── 4. Web MediaSession API (Hardware Media Next/Prev/Play-Pause) ─────────

  void _attachMediaSessionHandlers() {
    _setMediaAction('nexttrack', 'KEYCODE_MEDIA_NEXT');
    _setMediaAction('previoustrack', 'KEYCODE_MEDIA_PREVIOUS');
    _setMediaAction('play', 'KEYCODE_MEDIA_PLAY_PAUSE');
    _setMediaAction('pause', 'KEYCODE_MEDIA_PLAY_PAUSE');
  }

  void _clearMediaSessionHandlers() {
    for (final act in const ['nexttrack', 'previoustrack', 'play', 'pause']) {
      try {
        final ms = _navigator.getProperty<JSAny?>('mediaSession'.toJS);
        if (ms == null || ms.isUndefinedOrNull) return;
        (ms as JSObject).callMethod<JSAny?>(
          'setActionHandler'.toJS,
          act.toJS,
          null,
        );
      } catch (_) {}
    }
  }

  void _setMediaAction(String action, String keyId) {
    try {
      final ms = _navigator.getProperty<JSAny?>('mediaSession'.toJS);
      if (ms == null || ms.isUndefinedOrNull) return;
      final handler = (() {
        if (!_attached) return;
        _onSignal?.call(
          keyId: keyId,
          actionType: 'down',
          deviceName: 'Remote Media Web',
          source: 'web_media',
        );
      }).toJS;
      (ms as JSObject).callMethod<JSAny?>(
        'setActionHandler'.toJS,
        action.toJS,
        handler,
      );
    } catch (_) {}
  }

  // ── DOM Event Listener Helpers ────────────────────────────────────────────

  void _addWindowListener(
    String type,
    JSFunction listener, {
    bool capture = false,
  }) {
    try {
      _window.callMethod<JSAny?>(
        'addEventListener'.toJS,
        type.toJS,
        listener,
        capture.toJS,
      );
    } catch (_) {}
  }

  void _removeWindowListener(
    String type,
    JSFunction? listener, {
    bool capture = false,
  }) {
    if (listener == null) return;
    try {
      _window.callMethod<JSAny?>(
        'removeEventListener'.toJS,
        type.toJS,
        listener,
        capture.toJS,
      );
    } catch (_) {}
  }

  void _tryPreventDefault(JSObject evt) {
    try {
      evt.callMethod<JSAny?>('preventDefault'.toJS);
    } catch (_) {}
  }
}
