import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

@JS('window')
external JSObject get _window;

@JS('navigator')
external JSObject get _navigator;

@JS('DeviceOrientationEvent')
external JSObject? get _deviceOrientationEvent;

bool isWebCompassSupported() {
  try {
    return _window.has('DeviceOrientationEvent');
  } catch (_) {
    return false;
  }
}

bool needsWebCompassPermission() {
  try {
    final evtCls = _deviceOrientationEvent;
    if (evtCls == null) return false;
    final fn = evtCls.getProperty<JSAny?>('requestPermission'.toJS);
    return fn != null && !fn.isUndefinedOrNull;
  } catch (_) {
    return false;
  }
}

Future<bool> requestWebCompassPermission() async {
  try {
    final evtCls = _deviceOrientationEvent;
    if (evtCls == null) return false;
    if (!needsWebCompassPermission()) return true;
    final promise = evtCls.callMethod<JSPromise<JSString>>('requestPermission'.toJS);
    final res = await promise.toDart;
    return res.toDart == 'granted';
  } catch (_) {
    return false;
  }
}

Stream<({double heading, double pitch, double roll, int accuracy})>
    watchWebCompass() {
  if (!isWebCompassSupported()) {
    return const Stream.empty();
  }

  late final StreamController<
      ({double heading, double pitch, double roll, int accuracy})> controller;
  JSFunction? handler;
  bool usingAbsolute = false;
  int lastEmitMs = 0;

  void onEvent(JSObject evt, {required bool isAbsoluteEvent}) {
    if (controller.isClosed) return;
    if (!isAbsoluteEvent && usingAbsolute) return;

    double? heading;
    final webkitProp = evt.getProperty<JSAny?>('webkitCompassHeading'.toJS);
    if (webkitProp != null && !webkitProp.isUndefinedOrNull) {
      heading = (webkitProp as JSNumber).toDartDouble;
    } else {
      final absProp = evt.getProperty<JSAny?>('absolute'.toJS);
      final bool isAbs = isAbsoluteEvent ||
          (absProp != null &&
              !absProp.isUndefinedOrNull &&
              (absProp as JSBoolean).toDart);
      final alphaProp = evt.getProperty<JSAny?>('alpha'.toJS);
      if (alphaProp != null && !alphaProp.isUndefinedOrNull) {
        final double alpha = (alphaProp as JSNumber).toDartDouble;
        heading = (360.0 - alpha) % 360.0;
        if (isAbs) usingAbsolute = true;
      }
    }

    if (heading == null || heading.isNaN) return;
    if (isAbsoluteEvent) usingAbsolute = true;

    final int nowMs = DateTime.now().millisecondsSinceEpoch;
    if (nowMs - lastEmitMs < 33) return;
    lastEmitMs = nowMs;

    double pitch = 0.0;
    double roll = 0.0;
    final betaProp = evt.getProperty<JSAny?>('beta'.toJS);
    if (betaProp != null && !betaProp.isUndefinedOrNull) {
      pitch = (betaProp as JSNumber).toDartDouble;
    }
    final gammaProp = evt.getProperty<JSAny?>('gamma'.toJS);
    if (gammaProp != null && !gammaProp.isUndefinedOrNull) {
      roll = (gammaProp as JSNumber).toDartDouble;
    }

    int accuracy = 3;
    final accProp = evt.getProperty<JSAny?>('webkitCompassAccuracy'.toJS);
    if (accProp != null && !accProp.isUndefinedOrNull) {
      final errDeg = (accProp as JSNumber).toDartDouble;
      if (errDeg < 0) {
        accuracy = 1;
      } else if (errDeg <= 15) {
        accuracy = 3;
      } else if (errDeg <= 30) {
        accuracy = 2;
      } else {
        accuracy = 1;
      }
    }

    controller.add((
      heading: ((heading % 360.0) + 360.0) % 360.0,
      pitch: pitch.isNaN ? 0.0 : pitch,
      roll: roll.isNaN ? 0.0 : roll,
      accuracy: accuracy,
    ));
  }

  JSFunction? absHandler;

  controller = StreamController<
      ({double heading, double pitch, double roll, int accuracy})>.broadcast(
    onListen: () {
      absHandler = ((JSObject evt) => onEvent(evt, isAbsoluteEvent: true)).toJS;
      handler = ((JSObject evt) => onEvent(evt, isAbsoluteEvent: false)).toJS;
      _window.callMethod(
        'addEventListener'.toJS,
        'deviceorientationabsolute'.toJS,
        absHandler,
      );
      _window.callMethod(
        'addEventListener'.toJS,
        'deviceorientation'.toJS,
        handler,
      );
    },
    onCancel: () {
      if (absHandler != null) {
        _window.callMethod(
          'removeEventListener'.toJS,
          'deviceorientationabsolute'.toJS,
          absHandler,
        );
      }
      if (handler != null) {
        _window.callMethod(
          'removeEventListener'.toJS,
          'deviceorientation'.toJS,
          handler,
        );
      }
    },
  );

  return controller.stream;
}

Future<({double lat, double lng})?> requestWebGpsCoordinates() async {
  try {
    final geo = _navigator.getProperty<JSObject?>('geolocation'.toJS);
    if (geo == null || geo.isUndefinedOrNull) return null;

    final completer = Completer<({double lat, double lng})?>();
    final onSuccess = ((JSObject pos) {
      if (completer.isCompleted) return;
      try {
        final coords = pos.getProperty<JSObject?>('coords'.toJS);
        final lat = (coords?.getProperty<JSNumber?>('latitude'.toJS))?.toDartDouble;
        final lng = (coords?.getProperty<JSNumber?>('longitude'.toJS))?.toDartDouble;
        if (lat != null && lng != null) {
          completer.complete((lat: lat, lng: lng));
          return;
        }
      } catch (_) {}
      completer.complete(null);
    }).toJS;

    final onError = ((JSAny? _) {
      if (!completer.isCompleted) completer.complete(null);
    }).toJS;

    final opts = JSObject();
    opts.setProperty('enableHighAccuracy'.toJS, true.toJS);
    opts.setProperty('timeout'.toJS, 7500.toJS);
    opts.setProperty('maximumAge'.toJS, 60000.toJS);

    geo.callMethod('getCurrentPosition'.toJS, onSuccess, onError, opts);

    return await completer.future.timeout(
      const Duration(seconds: 8),
      onTimeout: () => null,
    );
  } catch (_) {
    return null;
  }
}
