import 'dart:typed_data';

import 'package:flutter/widgets.dart';

import 'murottal_video_export_stub.dart'
    if (dart.library.js_interop) 'murottal_video_export_web.dart';

class PickedImageBytes {
  final String name;
  final Uint8List bytes;
  const PickedImageBytes({required this.name, required this.bytes});
}

class PickedVideoBg {
  final String name;
  final String objectUrl;
  const PickedVideoBg({required this.name, required this.objectUrl});
}

abstract class WebVideoCaptureHandle {
  Future<bool> start();
  Future<Uint8List?> stop();
  void dispose();
  String? get lastError;
  String get mimeType;
  String get fileExtension;
}

bool get supportsWebMurottalExport => supportsWebMurottalExportImpl;

Future<PickedImageBytes?> pickImageBytesInBrowser({bool captureCamera = false}) =>
    pickImageBytesInBrowserImpl(captureCamera: captureCamera);

Future<List<PickedImageBytes>> pickMultipleImagesInBrowser() =>
    pickMultipleImagesInBrowserImpl();

Future<PickedVideoBg?> pickVideoBackgroundInBrowser() =>
    pickVideoBackgroundInBrowserImpl();

Widget buildWebLoopingVideoBg(String objectUrl) =>
    buildWebLoopingVideoBgImpl(objectUrl);

void revokeMediaObjectUrlInBrowser(String? objectUrl) =>
    revokeMediaObjectUrlInBrowserImpl(objectUrl);

bool downloadMediaBytesInBrowser(
  Uint8List bytes,
  String fileName, {
  String mimeType = 'application/octet-stream',
}) =>
    downloadMediaBytesInBrowserImpl(bytes, fileName, mimeType: mimeType);

WebVideoCaptureHandle createWebVideoCaptureHandle() =>
    createWebVideoCaptureHandleImpl();
