import 'dart:typed_data';

import 'murottal_video_export_stub.dart'
    if (dart.library.js_interop) 'murottal_video_export_web.dart';

class PickedImageBytes {
  final String name;
  final Uint8List bytes;
  const PickedImageBytes({required this.name, required this.bytes});
}

abstract class WebVideoCaptureHandle {
  Future<bool> start();
  Future<Uint8List?> stop();
  void dispose();
  String? get lastError;
}

bool get supportsWebMurottalExport => supportsWebMurottalExportImpl;

Future<PickedImageBytes?> pickImageBytesInBrowser() =>
    pickImageBytesInBrowserImpl();

bool downloadMediaBytesInBrowser(
  Uint8List bytes,
  String fileName, {
  String mimeType = 'application/octet-stream',
}) =>
    downloadMediaBytesInBrowserImpl(bytes, fileName, mimeType: mimeType);

WebVideoCaptureHandle createWebVideoCaptureHandle() =>
    createWebVideoCaptureHandleImpl();
