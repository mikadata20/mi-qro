import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:typed_data';
import 'dart:ui_web' as ui_web;
import 'package:flutter/material.dart';
import 'nagham_audio_import.dart';
import 'youtube_web_capture.dart';

@JS('document')
external JSObject get _document;

@JS('window')
external JSObject get _window;

@JS('navigator')
external JSObject get _navigator;

@JS('fetch')
external JSPromise<JSObject> _jsFetch(JSString url);

bool get supportsWebYouTubeCaptureImpl => true;

final Set<String> _registeredYtViewTypes = <String>{};

Widget buildYouTubeWebPlayerImpl(String videoId) {
  final viewType = 'miqro-yt-embed-$videoId';
  if (!_registeredYtViewTypes.contains(viewType)) {
    _registeredYtViewTypes.add(viewType);
    ui_web.platformViewRegistry.registerViewFactory(viewType, (int _) {
      final iframe =
          _document.callMethod<JSObject>('createElement'.toJS, 'iframe'.toJS);
      // Required so Chrome allows cross-origin YouTube embed inside our
      // COEP (Cross-Origin-Embedder-Policy: credentialless) WASM page.
      iframe.callMethod('setAttribute'.toJS, 'credentialless'.toJS, ''.toJS);
      iframe.setProperty('credentialless'.toJS, true.toJS);
      iframe.callMethod(
        'setAttribute'.toJS,
        'referrerpolicy'.toJS,
        'strict-origin-when-cross-origin'.toJS,
      );
      iframe.setProperty(
        'src'.toJS,
        'https://www.youtube.com/embed/$videoId?rel=0&modestbranding=1&playsinline=1'
            .toJS,
      );
      iframe.setProperty(
        'allow'.toJS,
        'accelerometer; autoplay; clipboard-write; encrypted-media; gyroscope; picture-in-picture'
            .toJS,
      );
      iframe.setProperty('allowFullscreen'.toJS, true.toJS);
      final style = iframe.getProperty<JSObject>('style'.toJS);
      style.setProperty('border'.toJS, 'none'.toJS);
      style.setProperty('width'.toJS, '100%'.toJS);
      style.setProperty('height'.toJS, '100%'.toJS);
      style.setProperty('borderRadius'.toJS, '10px'.toJS);
      return iframe;
    });
  }
  return ClipRRect(
    borderRadius: BorderRadius.circular(10),
    child: AspectRatio(
      aspectRatio: 16 / 9,
      child: HtmlElementView(viewType: viewType),
    ),
  );
}

void openYouTubeInNewTabImpl(String videoId) {
  try {
    _window.callMethod(
      'open'.toJS,
      'https://www.youtube.com/watch?v=$videoId'.toJS,
      '_blank'.toJS,
      'noopener,noreferrer'.toJS,
    );
  } catch (_) {}
}

Future<ImportedAudioPcm?> _decodeArrayBufferTo16kHz({
  required JSArrayBuffer jsBuf,
  required String fileName,
  AudioImportProgressCallback? onProgress,
}) async {
  final ctorAny = _window.getProperty<JSAny?>('AudioContext'.toJS) ??
      _window.getProperty<JSAny?>('webkitAudioContext'.toJS);
  if (ctorAny == null) return null;
  final audioCtx = (ctorAny as JSFunction).callAsConstructor<JSObject>();
  try {
    onProgress?.call(
      0.45,
      'Mendekode audio "$fileName"...',
      'Decoding audio "$fileName"...',
    );
    final audioBuffer = await audioCtx
        .callMethod<JSPromise<JSObject>>('decodeAudioData'.toJS, jsBuf)
        .toDart;
    final double rawDur =
        audioBuffer.getProperty<JSNumber>('duration'.toJS).toDartDouble;
    final double clampedDur = rawDur.clamp(0.4, 600.0);
    final int targetLen =
        (clampedDur * 16000.0).round().clamp(1024, 9600000);

    final offlineAny =
        _window.getProperty<JSAny?>('OfflineAudioContext'.toJS) ??
            _window.getProperty<JSAny?>('webkitOfflineAudioContext'.toJS);
    if (offlineAny == null) return null;

    onProgress?.call(
      0.68,
      'Mengekstrak track audio 16 kHz...',
      'Extracting 16 kHz audio track...',
    );
    final offlineCtx = (offlineAny as JSFunction)
        .callAsConstructor<JSObject>(1.toJS, targetLen.toJS, 16000.toJS);
    final src = offlineCtx.callMethod<JSObject>('createBufferSource'.toJS);
    src.setProperty('buffer'.toJS, audioBuffer);
    final dest = offlineCtx.getProperty<JSObject>('destination'.toJS);
    src.callMethod('connect'.toJS, dest);
    src.callMethod('start'.toJS, 0.toJS);

    final rendered = await offlineCtx
        .callMethod<JSPromise<JSObject>>('startRendering'.toJS)
        .toDart;
    final Float32List pcm = rendered
        .callMethod<JSFloat32Array>('getChannelData'.toJS, 0.toJS)
        .toDart;

    onProgress?.call(
      0.82,
      'Menyiapkan buffer studio...',
      'Preparing studio buffer...',
    );
    return ImportedAudioPcm(
      fileName: fileName,
      samples16kHz: Float32List.fromList(pcm),
      durationSec: clampedDur,
    );
  } finally {
    try {
      audioCtx.callMethod('close'.toJS);
    } catch (_) {}
  }
}

class _WebTabAudioCapture implements WebTabAudioCaptureHandle {
  JSObject? _displayStream;
  JSObject? _audioOnlyStream;
  JSObject? _mediaRecorder;
  final List<JSAny> _chunks = <JSAny>[];

  @override
  Future<bool> start() async {
    dispose();
    try {
      final mediaDevices =
          _navigator.getProperty<JSObject?>('mediaDevices'.toJS);
      if (mediaDevices == null) return false;

      final constraints = JSObject();
      constraints.setProperty('video'.toJS, true.toJS);
      final audioOpt = JSObject();
      audioOpt.setProperty('echoCancellation'.toJS, false.toJS);
      audioOpt.setProperty('noiseSuppression'.toJS, false.toJS);
      audioOpt.setProperty('autoGainControl'.toJS, false.toJS);
      constraints.setProperty('audio'.toJS, audioOpt);
      // Allow picking either this tab (embedded YouTube) OR a separate YouTube tab
      constraints.setProperty('selfBrowserSurface'.toJS, 'include'.toJS);
      constraints.setProperty('surfaceSwitching'.toJS, 'include'.toJS);

      final stream = await mediaDevices
          .callMethod<JSPromise<JSObject>>(
            'getDisplayMedia'.toJS,
            constraints,
          )
          .toDart;
      _displayStream = stream;

      final audioTracks =
          stream.callMethod<JSArray<JSObject>>('getAudioTracks'.toJS).toDart;
      if (audioTracks.isEmpty) {
        dispose();
        return false;
      }

      final msCtor = _window.getProperty<JSFunction>('MediaStream'.toJS);
      final audioOnly =
          msCtor.callAsConstructor<JSObject>(audioTracks.toJS);
      _audioOnlyStream = audioOnly;

      final mrCtor = _window.getProperty<JSFunction>('MediaRecorder'.toJS);
      final recorder = mrCtor.callAsConstructor<JSObject>(audioOnly);
      _mediaRecorder = recorder;
      _chunks.clear();

      recorder.callMethod(
        'addEventListener'.toJS,
        'dataavailable'.toJS,
        ((JSObject evt) {
          final data = evt.getProperty<JSObject?>('data'.toJS);
          if (data != null) {
            final size =
                data.getProperty<JSNumber?>('size'.toJS)?.toDartInt ?? 0;
            if (size > 0) {
              _chunks.add(data);
            }
          }
        }).toJS,
      );

      recorder.callMethod('start'.toJS, 250.toJS);
      return true;
    } catch (_) {
      dispose();
      return false;
    }
  }

  @override
  Future<ImportedAudioPcm?> stopAndDecode({
    required String title,
    AudioImportProgressCallback? onProgress,
  }) async {
    final rec = _mediaRecorder;
    if (rec == null) return null;
    try {
      onProgress?.call(
        0.18,
        'Menyelesaikan tangkapan audio tab...',
        'Finalizing tab audio capture...',
      );
      final stopped = Completer<void>();
      rec.callMethod(
        'addEventListener'.toJS,
        'stop'.toJS,
        ((JSAny? _) {
          if (!stopped.isCompleted) stopped.complete();
        }).toJS,
      );
      final state = rec.getProperty<JSString?>('state'.toJS)?.toDart ?? '';
      if (state != 'inactive') {
        rec.callMethod('stop'.toJS);
        await stopped.future.timeout(
          const Duration(seconds: 4),
          onTimeout: () {},
        );
      }

      _stopStreamTracks();
      if (_chunks.isEmpty) return null;

      final blobCtor = _window.getProperty<JSFunction>('Blob'.toJS);
      final blobOpts = JSObject();
      blobOpts.setProperty('type'.toJS, 'audio/webm'.toJS);
      final blob =
          blobCtor.callAsConstructor<JSObject>(_chunks.toJS, blobOpts);
      final jsBuf = await blob
          .callMethod<JSPromise<JSArrayBuffer>>('arrayBuffer'.toJS)
          .toDart;
      return await _decodeArrayBufferTo16kHz(
        jsBuf: jsBuf,
        fileName: title,
        onProgress: onProgress,
      );
    } catch (_) {
      return null;
    } finally {
      dispose();
    }
  }

  void _stopStreamTracks() {
    for (final s in [_displayStream, _audioOnlyStream]) {
      if (s == null) continue;
      try {
        final tracks = s.callMethod<JSArray<JSObject>>('getTracks'.toJS).toDart;
        for (final t in tracks) {
          t.callMethod('stop'.toJS);
        }
      } catch (_) {}
    }
  }

  @override
  void dispose() {
    _stopStreamTracks();
    _displayStream = null;
    _audioOnlyStream = null;
    _mediaRecorder = null;
    _chunks.clear();
  }
}

WebTabAudioCaptureHandle createWebTabAudioCaptureImpl() =>
    _WebTabAudioCapture();

Future<ImportedAudioPcm?> fetchAndDecodeDirectAudioUrl16kHzImpl(
  String url, {
  AudioImportProgressCallback? onProgress,
}) async {
  try {
    final trimmed = url.trim();
    if (trimmed.isEmpty) return null;
    onProgress?.call(
      0.16,
      'Mengunduh audio dari URL...',
      'Downloading audio from URL...',
    );
    final proxyUrl = '/api/fetch-audio?url=${Uri.encodeComponent(trimmed)}';
    final resp = await _jsFetch(proxyUrl.toJS).toDart;
    final ok = resp.getProperty<JSBoolean?>('ok'.toJS)?.toDart ?? false;
    if (!ok) return null;
    final jsBuf = await resp
        .callMethod<JSPromise<JSArrayBuffer>>('arrayBuffer'.toJS)
        .toDart;
    final uri = Uri.tryParse(trimmed);
    final name = (uri != null && uri.pathSegments.isNotEmpty)
        ? uri.pathSegments.last
        : 'url_audio.mp3';
    return await _decodeArrayBufferTo16kHz(
      jsBuf: jsBuf,
      fileName: name,
      onProgress: onProgress,
    );
  } catch (_) {
    return null;
  }
}
