import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:typed_data';

@JS('document')
external JSObject get _document;

@JS('window')
external JSObject get _window;

Future<bool> printA4PngBytesImpl({
  required Uint8List pngBytes,
  required String jobTitle,
  required String fileName,
}) async {
  try {
    final b64 = base64Encode(pngBytes);
    final safeTitle = jobTitle
        .replaceAll('&', '&amp;')
        .replaceAll('<', '&lt;')
        .replaceAll('>', '&gt;');
    final html = '''<!DOCTYPE html>
<html>
<head>
  <meta charset="utf-8" />
  <title>$safeTitle</title>
  <style>
    @page { size: A4 portrait; margin: 0; }
    * { box-sizing: border-box; margin: 0; padding: 0; }
    html, body {
      width: 210mm;
      height: 297mm;
      background: #ffffff;
      display: flex;
      align-items: center;
      justify-content: center;
    }
    img {
      width: 100%;
      height: 100%;
      object-fit: contain;
      display: block;
    }
  </style>
</head>
<body>
  <img src="data:image/png;base64,$b64" alt="$safeTitle" />
</body>
</html>''';

    // Use a hidden same-origin iframe so popup blockers never block printing!
    final iframe =
        _document.callMethod<JSObject>('createElement'.toJS, 'iframe'.toJS);
    final style = iframe.getProperty<JSObject>('style'.toJS);
    style.setProperty('position'.toJS, 'fixed'.toJS);
    style.setProperty('right'.toJS, '0'.toJS);
    style.setProperty('bottom'.toJS, '0'.toJS);
    style.setProperty('width'.toJS, '0'.toJS);
    style.setProperty('height'.toJS, '0'.toJS);
    style.setProperty('border'.toJS, '0'.toJS);

    final body = _document.getProperty<JSObject?>('body'.toJS);
    if (body == null) return false;
    body.callMethod('appendChild'.toJS, iframe);

    final contentWin = iframe.getProperty<JSObject?>('contentWindow'.toJS);
    final contentDoc = contentWin?.getProperty<JSObject?>('document'.toJS);
    if (contentWin == null || contentDoc == null) {
      try {
        body.callMethod('removeChild'.toJS, iframe);
      } catch (_) {}
      return false;
    }

    contentDoc.callMethod('open'.toJS);
    contentDoc.callMethod('write'.toJS, html.toJS);
    contentDoc.callMethod('close'.toJS);

    // Wait briefly for the embedded base64 PNG to decode before invoking print
    await Future<void>.delayed(const Duration(milliseconds: 280));
    contentWin.callMethod('focus'.toJS);
    contentWin.callMethod('print'.toJS);

    Timer(const Duration(seconds: 60), () {
      try {
        body.callMethod('removeChild'.toJS, iframe);
      } catch (_) {}
    });
    return true;
  } catch (_) {
    // Fallback: trigger browser download of the A4 PNG if iframe print fails
    try {
      final blobCtor = _window.getProperty<JSFunction>('Blob'.toJS);
      final opts = JSObject();
      opts.setProperty('type'.toJS, 'image/png'.toJS);
      final blob = blobCtor.callAsConstructor<JSObject>(
        <JSAny>[pngBytes.toJS].toJS,
        opts,
      );
      final urlObj = _window.getProperty<JSObject>('URL'.toJS);
      final objUrl = urlObj.callMethod<JSString>('createObjectURL'.toJS, blob);
      final a = _document.callMethod<JSObject>('createElement'.toJS, 'a'.toJS);
      a.setProperty('href'.toJS, objUrl);
      a.setProperty('download'.toJS, fileName.toJS);
      final body = _document.getProperty<JSObject?>('body'.toJS);
      body?.callMethod('appendChild'.toJS, a);
      a.callMethod('click'.toJS);
      Timer(const Duration(seconds: 10), () {
        try {
          body?.callMethod('removeChild'.toJS, a);
        } catch (_) {}
        try {
          urlObj.callMethod('revokeObjectURL'.toJS, objUrl);
        } catch (_) {}
      });
      return true;
    } catch (_) {
      return false;
    }
  }
}
