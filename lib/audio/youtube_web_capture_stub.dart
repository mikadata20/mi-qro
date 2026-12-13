import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'nagham_audio_import.dart';
import 'youtube_web_capture.dart';

bool get supportsWebYouTubeCaptureImpl => false;

Widget buildYouTubeWebPlayerImpl(String videoId) {
  return const SizedBox.shrink();
}

void openYouTubeInNewTabImpl(String videoId) {}

class _StubTabAudioCapture implements WebTabAudioCaptureHandle {
  @override
  double get liveLevel => 0.0;

  @override
  bool get hasSignal => false;

  @override
  String? get lastError => 'Tab audio capture is only supported on Web.';

  @override
  Future<bool> start() async => false;

  @override
  Future<ImportedAudioPcm?> stopAndDecode({
    required String title,
    AudioImportProgressCallback? onProgress,
  }) async =>
      null;

  @override
  void dispose() {}
}

WebTabAudioCaptureHandle createWebTabAudioCaptureImpl() =>
    _StubTabAudioCapture();

Future<ImportedAudioPcm?> fetchAndDecodeDirectAudioUrl16kHzImpl(
  String url, {
  AudioImportProgressCallback? onProgress,
}) async =>
    null;

Future<ImportedAudioPcm?> fetchAndDecodeYouTubeAuto16kHzImpl(
  String videoId, {
  AudioImportProgressCallback? onProgress,
}) async =>
    null;

bool downloadAudioBytesInBrowserImpl(Uint8List bytes, String fileName) => false;
