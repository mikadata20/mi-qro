import 'dart:typed_data';

import 'package:flutter/widgets.dart';

import 'murottal_video_export.dart';

bool get supportsWebMurottalExportImpl => false;

Future<PickedImageBytes?> pickImageBytesInBrowserImpl({
  bool captureCamera = false,
}) async =>
    null;

Future<PickedVideoBg?> pickVideoBackgroundInBrowserImpl() async => null;

Widget buildWebLoopingVideoBgImpl(String objectUrl) => const SizedBox.shrink();

void revokeMediaObjectUrlInBrowserImpl(String? objectUrl) {}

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
