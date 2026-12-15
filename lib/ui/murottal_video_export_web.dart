import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:typed_data';
import 'dart:ui_web' as ui_web;

import 'package:flutter/widgets.dart';

import 'murottal_video_export.dart';

@JS('window')
external JSObject get _window;

@JS('document')
external JSObject get _document;

@JS('navigator')
external JSObject get _navigator;

final Set<String> _registeredVideoViews = <String>{};

bool get supportsWebMurottalExportImpl => true;

Future<PickedImageBytes?> pickImageBytesInBrowserImpl({
  bool captureCamera = false,
}) {
  final completer = Completer<PickedImageBytes?>();
  try {
    final input =
        _document.callMethod<JSObject>('createElement'.toJS, 'input'.toJS);
    input.setProperty('type'.toJS, 'file'.toJS);
    input.setProperty('accept'.toJS, 'image/*'.toJS);
    if (captureCamera) {
      input.callMethod('setAttribute'.toJS, 'capture'.toJS, 'environment'.toJS);
    }

    void finish(PickedImageBytes? res) {
      if (!completer.isCompleted) completer.complete(res);
    }

    input.setProperty(
      'onchange'.toJS,
      ((JSObject _) async {
        try {
          final files = input.getProperty<JSObject?>('files'.toJS);
          final len = files?.getProperty<JSNumber?>('length'.toJS)?.toDartInt ?? 0;
          if (files == null || len == 0) {
            finish(null);
            return;
          }
          final file = files.callMethod<JSObject>('item'.toJS, 0.toJS);
          final name =
              file.getProperty<JSString?>('name'.toJS)?.toDart ?? 'background.jpg';
          final buf = await file
              .callMethod<JSPromise<JSArrayBuffer>>('arrayBuffer'.toJS)
              .toDart;
          final bytes = Uint8List.view(buf.toDart);
          finish(PickedImageBytes(name: name, bytes: Uint8List.fromList(bytes)));
        } catch (_) {
          finish(null);
        }
      }).toJS,
    );

    input.setProperty(
      'oncancel'.toJS,
      ((JSObject _) => finish(null)).toJS,
    );

    input.callMethod('click'.toJS);
  } catch (_) {
    if (!completer.isCompleted) completer.complete(null);
  }
  return completer.future;
}

Future<List<PickedImageBytes>> pickMultipleImagesInBrowserImpl() {
  final completer = Completer<List<PickedImageBytes>>();
  try {
    final input =
        _document.callMethod<JSObject>('createElement'.toJS, 'input'.toJS);
    input.setProperty('type'.toJS, 'file'.toJS);
    input.setProperty('accept'.toJS, 'image/*'.toJS);
    input.setProperty('multiple'.toJS, true.toJS);

    void finish(List<PickedImageBytes> res) {
      if (!completer.isCompleted) completer.complete(res);
    }

    input.setProperty(
      'onchange'.toJS,
      ((JSObject _) async {
        try {
          final files = input.getProperty<JSObject?>('files'.toJS);
          final len =
              files?.getProperty<JSNumber?>('length'.toJS)?.toDartInt ?? 0;
          if (files == null || len == 0) {
            finish(const []);
            return;
          }
          final results = <PickedImageBytes>[];
          final int count = len > 12 ? 12 : len;
          for (int i = 0; i < count; i++) {
            final file = files.callMethod<JSObject>('item'.toJS, i.toJS);
            final name = file.getProperty<JSString?>('name'.toJS)?.toDart ??
                'photo_${i + 1}.jpg';
            final buf = await file
                .callMethod<JSPromise<JSArrayBuffer>>('arrayBuffer'.toJS)
                .toDart;
            final bytes = Uint8List.view(buf.toDart);
            results.add(
                PickedImageBytes(name: name, bytes: Uint8List.fromList(bytes)));
          }
          finish(results);
        } catch (_) {
          finish(const []);
        }
      }).toJS,
    );

    input.setProperty(
      'oncancel'.toJS,
      ((JSObject _) => finish(const [])).toJS,
    );

    input.callMethod('click'.toJS);
  } catch (_) {
    if (!completer.isCompleted) completer.complete(const []);
  }
  return completer.future;
}

Future<PickedVideoBg?> pickVideoBackgroundInBrowserImpl() {
  final completer = Completer<PickedVideoBg?>();
  try {
    final input =
        _document.callMethod<JSObject>('createElement'.toJS, 'input'.toJS);
    input.setProperty('type'.toJS, 'file'.toJS);
    input.setProperty('accept'.toJS, 'video/*'.toJS);

    void finish(PickedVideoBg? res) {
      if (!completer.isCompleted) completer.complete(res);
    }

    input.setProperty(
      'onchange'.toJS,
      ((JSObject _) {
        try {
          final files = input.getProperty<JSObject?>('files'.toJS);
          final len = files?.getProperty<JSNumber?>('length'.toJS)?.toDartInt ?? 0;
          if (files == null || len == 0) {
            finish(null);
            return;
          }
          final file = files.callMethod<JSObject>('item'.toJS, 0.toJS);
          final name =
              file.getProperty<JSString?>('name'.toJS)?.toDart ?? 'video.mp4';
          final urlObj = _window.getProperty<JSObject>('URL'.toJS);
          final objUrl =
              urlObj.callMethod<JSString>('createObjectURL'.toJS, file).toDart;
          finish(PickedVideoBg(name: name, objectUrl: objUrl));
        } catch (_) {
          finish(null);
        }
      }).toJS,
    );

    input.setProperty(
      'oncancel'.toJS,
      ((JSObject _) => finish(null)).toJS,
    );

    input.callMethod('click'.toJS);
  } catch (_) {
    if (!completer.isCompleted) completer.complete(null);
  }
  return completer.future;
}

Widget buildWebLoopingVideoBgImpl(String objectUrl) {
  final viewType = 'miqro-reel-bg-video-${objectUrl.hashCode}';
  if (!_registeredVideoViews.contains(viewType)) {
    _registeredVideoViews.add(viewType);
    ui_web.platformViewRegistry.registerViewFactory(viewType, (int _) {
      final video =
          _document.callMethod<JSObject>('createElement'.toJS, 'video'.toJS);
      video.setProperty('src'.toJS, objectUrl.toJS);
      video.setProperty('autoplay'.toJS, true.toJS);
      video.setProperty('loop'.toJS, true.toJS);
      video.setProperty('muted'.toJS, true.toJS);
      video.setProperty('playsInline'.toJS, true.toJS);
      video.callMethod('setAttribute'.toJS, 'playsinline'.toJS, 'true'.toJS);
      video.callMethod('setAttribute'.toJS, 'muted'.toJS, 'true'.toJS);
      final style = video.getProperty<JSObject>('style'.toJS);
      style.setProperty('width'.toJS, '100%'.toJS);
      style.setProperty('height'.toJS, '100%'.toJS);
      style.setProperty('objectFit'.toJS, 'cover'.toJS);
      style.setProperty('pointerEvents'.toJS, 'none'.toJS);
      return video;
    });
  }
  return HtmlElementView(viewType: viewType);
}

void revokeMediaObjectUrlInBrowserImpl(String? objectUrl) {
  if (objectUrl == null || objectUrl.isEmpty) return;
  try {
    final urlObj = _window.getProperty<JSObject>('URL'.toJS);
    urlObj.callMethod('revokeObjectURL'.toJS, objectUrl.toJS);
  } catch (_) {}
}

bool downloadMediaBytesInBrowserImpl(
  Uint8List bytes,
  String fileName, {
  String mimeType = 'application/octet-stream',
}) {
  try {
    final blobCtor = _window.getProperty<JSFunction>('Blob'.toJS);
    final opts = JSObject();
    opts.setProperty('type'.toJS, mimeType.toJS);
    final parts = <JSAny>[bytes.toJS].toJS;
    final blob = blobCtor.callAsConstructor<JSObject>(parts, opts);
    final urlObj = _window.getProperty<JSObject>('URL'.toJS);
    final objUrl = urlObj.callMethod<JSString>('createObjectURL'.toJS, blob);
    final a = _document.callMethod<JSObject>('createElement'.toJS, 'a'.toJS);
    a.setProperty('href'.toJS, objUrl);
    a.setProperty('download'.toJS, fileName.toJS);
    final style = a.getProperty<JSObject>('style'.toJS);
    style.setProperty('display'.toJS, 'none'.toJS);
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

class _BrowserTabVideoCapture implements WebVideoCaptureHandle {
  JSObject? _stream;
  JSObject? _recorder;
  final List<JSObject> _chunks = [];
  String? _lastError;
  String _selectedMimeType = 'video/mp4';
  String _selectedExt = 'mp4';

  @override
  String? get lastError => _lastError;

  @override
  String get mimeType => _selectedMimeType;

  @override
  String get fileExtension => _selectedExt;

  (String mime, String ext) _pickBestVideoMime(JSFunction recCtor) {
    const candidates = <(String, String)>[
      ('video/mp4;codecs=avc1.42E01E,mp4a.40.2', 'mp4'),
      ('video/mp4', 'mp4'),
      ('video/webm;codecs=vp9,opus', 'webm'),
      ('video/webm', 'webm'),
    ];
    for (final (mime, ext) in candidates) {
      try {
        final supported = recCtor
            .callMethod<JSBoolean>('isTypeSupported'.toJS, mime.toJS)
            .toDart;
        if (supported) return (mime, ext);
      } catch (_) {}
    }
    return ('video/webm', 'webm');
  }

  @override
  Future<bool> start() async {
    _lastError = null;
    try {
      final mediaDevices = _navigator.getProperty<JSObject?>('mediaDevices'.toJS);
      if (mediaDevices == null) {
        _lastError = 'Browser tidak mendukung perekaman layar tab.';
        return false;
      }
      final constraints = JSObject();
      constraints.setProperty('video'.toJS, true.toJS);
      constraints.setProperty('audio'.toJS, true.toJS);
      final stream = await mediaDevices
          .callMethod<JSPromise<JSObject>>('getDisplayMedia'.toJS, constraints)
          .toDart;
      _stream = stream;
      _chunks.clear();

      final recCtor = _window.getProperty<JSFunction>('MediaRecorder'.toJS);
      final (bestMime, bestExt) = _pickBestVideoMime(recCtor);
      _selectedMimeType = bestMime;
      _selectedExt = bestExt;
      final opts = JSObject();
      opts.setProperty('mimeType'.toJS, bestMime.toJS);
      JSObject rec;
      try {
        rec = recCtor.callAsConstructor<JSObject>(stream, opts);
      } catch (_) {
        _selectedMimeType = 'video/webm';
        _selectedExt = 'webm';
        rec = recCtor.callAsConstructor<JSObject>(stream);
      }
      _recorder = rec;
      rec.setProperty(
        'ondataavailable'.toJS,
        ((JSObject evt) {
          final data = evt.getProperty<JSObject?>('data'.toJS);
          final size = data?.getProperty<JSNumber?>('size'.toJS)?.toDartInt ?? 0;
          if (data != null && size > 0) {
            _chunks.add(data);
          }
        }).toJS,
      );
      rec.callMethod('start'.toJS, 500.toJS);
      return true;
    } catch (e) {
      _lastError = 'Perekaman video dibatalkan: $e';
      dispose();
      return false;
    }
  }

  @override
  Future<Uint8List?> stop() async {
    final rec = _recorder;
    if (rec == null) return null;
    final completer = Completer<Uint8List?>();
    rec.setProperty(
      'onstop'.toJS,
      ((JSObject _) async {
        try {
          if (_chunks.isEmpty) {
            if (!completer.isCompleted) completer.complete(null);
            return;
          }
          final blobCtor = _window.getProperty<JSFunction>('Blob'.toJS);
          final opts = JSObject();
          opts.setProperty('type'.toJS, _selectedMimeType.toJS);
          final blob =
              blobCtor.callAsConstructor<JSObject>(_chunks.toJS, opts);
          final buf = await blob
              .callMethod<JSPromise<JSArrayBuffer>>('arrayBuffer'.toJS)
              .toDart;
          final bytes = Uint8List.fromList(Uint8List.view(buf.toDart));
          if (!completer.isCompleted) completer.complete(bytes);
        } catch (_) {
          if (!completer.isCompleted) completer.complete(null);
        } finally {
          dispose();
        }
      }).toJS,
    );
    try {
      rec.callMethod('stop'.toJS);
    } catch (_) {
      dispose();
      if (!completer.isCompleted) completer.complete(null);
    }
    return completer.future;
  }

  @override
  void dispose() {
    if (_stream != null) {
      try {
        final tracks =
            _stream!.callMethod<JSArray<JSObject>>('getTracks'.toJS).toDart;
        for (final t in tracks) {
          t.callMethod('stop'.toJS);
        }
      } catch (_) {}
    }
    _stream = null;
    _recorder = null;
    _chunks.clear();
  }
}

WebVideoCaptureHandle createWebVideoCaptureHandleImpl() =>
    _BrowserTabVideoCapture();
