import 'package:flutter/material.dart';
import 'nagham_audio_import.dart';
import 'youtube_web_capture_stub.dart'
    if (dart.library.js_interop) 'youtube_web_capture_web.dart' as impl;

/// Extracts the 11-character YouTube video ID from standard watch, youtu.be,
/// Shorts, Live, or Embed URLs. Returns `null` if [rawUrl] is not a YouTube URL.
String? extractYouTubeVideoId(String rawUrl) {
  final trimmed = rawUrl.trim();
  if (trimmed.isEmpty) return null;
  final uri = Uri.tryParse(trimmed);
  if (uri == null || uri.host.isEmpty) return null;

  final host = uri.host.toLowerCase().replaceFirst('www.', '');
  String? candidate;
  if (host == 'youtu.be') {
    if (uri.pathSegments.isNotEmpty) {
      candidate = uri.pathSegments.first;
    }
  } else if (host == 'youtube.com' ||
      host == 'm.youtube.com' ||
      host == 'music.youtube.com' ||
      host == 'youtube-nocookie.com') {
    if (uri.path == '/watch' || uri.pathSegments.firstOrNull == 'watch') {
      candidate = uri.queryParameters['v'];
    } else if (uri.pathSegments.length >= 2 &&
        (uri.pathSegments.first == 'shorts' ||
            uri.pathSegments.first == 'embed' ||
            uri.pathSegments.first == 'live' ||
            uri.pathSegments.first == 'v')) {
      candidate = uri.pathSegments[1];
    }
  }
  if (candidate == null) return null;
  final clean = candidate.trim();
  if (RegExp(r'^[A-Za-z0-9_-]{11}$').hasMatch(clean)) {
    return clean;
  }
  return null;
}

/// True on Web browsers where YouTube iframe + `getDisplayMedia` tab audio capture is available.
bool get supportsWebYouTubeCapture => impl.supportsWebYouTubeCaptureImpl;

/// Renders an embedded privacy-enhanced YouTube player iframe on Web.
Widget buildYouTubeWebPlayer(String videoId) =>
    impl.buildYouTubeWebPlayerImpl(videoId);

/// Opens the YouTube video in a new browser tab (fallback if owner disables embedding).
void openYouTubeInNewTab(String videoId) =>
    impl.openYouTubeInNewTabImpl(videoId);

/// Captures tab/system audio (e.g. from the embedded YouTube player or any browser tab)
/// via `navigator.mediaDevices.getDisplayMedia` and decodes to 16 kHz mono PCM.
abstract class WebTabAudioCaptureHandle {
  Future<bool> start();
  Future<ImportedAudioPcm?> stopAndDecode({
    required String title,
    AudioImportProgressCallback? onProgress,
  });
  void dispose();
}

WebTabAudioCaptureHandle createWebTabAudioCapture() =>
    impl.createWebTabAudioCaptureImpl();

/// Fetches a direct audio URL (`.mp3`, `.wav`, `.m4a`, etc.) via Vercel's CORS-free
/// `/api/fetch-audio` proxy on Web and decodes to 16 kHz mono PCM.
Future<ImportedAudioPcm?> fetchAndDecodeDirectAudioUrl16kHz(
  String url, {
  AudioImportProgressCallback? onProgress,
}) =>
    impl.fetchAndDecodeDirectAudioUrl16kHzImpl(url, onProgress: onProgress);
