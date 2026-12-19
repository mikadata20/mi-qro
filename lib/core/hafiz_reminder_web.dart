import 'dart:js_interop';
import 'dart:js_interop_unsafe';

@JS('window')
external JSObject get _window;

@JS('document')
external JSObject get _document;

@JS('Notification')
extension type _WebNotification._(JSObject _) implements JSObject {
  external factory _WebNotification(String title, [JSObject? options]);
}

@JS('Blob')
extension type _WebBlob._(JSObject _) implements JSObject {
  external factory _WebBlob(JSArray<JSAny?> parts, [JSObject? options]);
}

/// Requests browser Notification permission on Web / PWA.
Future<bool> requestWebNotificationPermission() async {
  try {
    final notif = _window.getProperty<JSObject?>('Notification'.toJS);
    if (notif == null) return false;
    final perm = notif.getProperty<JSString?>('permission'.toJS)?.toDart;
    if (perm == 'granted') return true;
    if (perm == 'denied') return false;
    final promise = notif.callMethod<JSPromise<JSString>>(
      'requestPermission'.toJS,
    );
    final result = (await promise.toDart).toDart;
    return result == 'granted';
  } catch (_) {
    return false;
  }
}

bool get isWebNotificationGranted {
  try {
    final notif = _window.getProperty<JSObject?>('Notification'.toJS);
    if (notif == null) return false;
    return notif.getProperty<JSString?>('permission'.toJS)?.toDart == 'granted';
  } catch (_) {
    return false;
  }
}

/// Shows an OS/browser notification on Web / PWA.
bool showWebNotification({
  required String title,
  required String body,
}) {
  try {
    if (!isWebNotificationGranted) return false;
    final opts = JSObject()
      ..setProperty('body'.toJS, body.toJS)
      ..setProperty('icon'.toJS, '/icons/Icon-192.png'.toJS)
      ..setProperty('badge'.toJS, '/icons/Icon-192.png'.toJS)
      ..setProperty('tag'.toJS, 'miqro-hafiz-reminder'.toJS);
    _WebNotification(title, opts);
    return true;
  } catch (_) {
    return false;
  }
}

/// Triggers direct browser download of an `.ics` recurring calendar file.
bool downloadIcsOnWeb({
  required String filename,
  required String icsContent,
}) {
  try {
    final urlApi = _window.getProperty<JSObject?>('URL'.toJS);
    if (urlApi == null) return false;
    final opts = JSObject()
      ..setProperty('type'.toJS, 'text/calendar;charset=utf-8'.toJS);
    final parts = <JSAny?>[icsContent.toJS].toJS;
    final blob = _WebBlob(parts, opts);
    final blobUrl = urlApi.callMethod<JSString>('createObjectURL'.toJS, blob);

    final anchor = _document.callMethod<JSObject>(
      'createElement'.toJS,
      'a'.toJS,
    );
    anchor.setProperty('href'.toJS, blobUrl);
    anchor.setProperty('download'.toJS, filename.toJS);
    final body = _document.getProperty<JSObject?>('body'.toJS);
    body?.callMethod('appendChild'.toJS, anchor);
    anchor.callMethod('click'.toJS);
    body?.callMethod('removeChild'.toJS, anchor);
    urlApi.callMethod('revokeObjectURL'.toJS, blobUrl);
    return true;
  } catch (_) {
    return false;
  }
}
