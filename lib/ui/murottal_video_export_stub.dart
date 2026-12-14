import 'dart:typed_data';

import 'murottal_video_export.dart';

bool get supportsWebMurottalExportImpl => false;

Future<PickedImageBytes?> pickImageBytesInBrowserImpl() async => null;

bool downloadMediaBytesInBrowserImpl(
  Uint8List bytes,
  String fileName, {
  String mimeType = 'application/octet-stream',
}) =>
    false;

class _StubWebVideoCapture implements WebVideoCaptureHandle {
  @override
  String? get lastError => null;

  @override
  Future<bool> start() async => false;

  @override
  Future<Uint8List?> stop() async => null;

  @override
  void dispose() {}
}

WebVideoCaptureHandle createWebVideoCaptureHandleImpl() =>
    _StubWebVideoCapture();
