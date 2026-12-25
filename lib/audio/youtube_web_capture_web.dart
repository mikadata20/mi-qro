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
  JSObject? _audioCtx;
  JSObject? _sourceNode;
  JSObject? _processorNode;
  JSObject? _silentGain;
  double _captureSampleRate = 48000.0;
  final List<Float32List> _pcmChunks = <Float32List>[];
  int _totalCapturedSamples = 0;
  double _liveLevel = 0.0;
  bool _hasSignal = false;
  String? _lastError;

  @override
  double get liveLevel => _liveLevel;

  @override
  bool get hasSignal => _hasSignal;

  @override
  String? get lastError => _lastError;

  @override
  Future<bool> start() async {
    dispose();
    _lastError = null;
    try {
      final mediaDevices =
          _navigator.getProperty<JSObject?>('mediaDevices'.toJS);
      if (mediaDevices == null ||
          mediaDevices.getProperty<JSAny?>('getDisplayMedia'.toJS) == null) {
        _lastError =
            'Browser ini belum mendukung Tangkap Audio Tab (gunakan Chrome/Edge di PC/Laptop).';
        return false;
      }

      JSObject? stream;
      try {
        final constraints = JSObject();
        constraints.setProperty('video'.toJS, true.toJS);
        constraints.setProperty('audio'.toJS, true.toJS);
        constraints.setProperty('selfBrowserSurface'.toJS, 'include'.toJS);
        stream = await mediaDevices
            .callMethod<JSPromise<JSObject>>(
              'getDisplayMedia'.toJS,
              constraints,
            )
            .toDart;
      } catch (_) {
        // Fallback without Chrome-specific selfBrowserSurface option
        final basic = JSObject();
        basic.setProperty('video'.toJS, true.toJS);
        basic.setProperty('audio'.toJS, true.toJS);
        stream = await mediaDevices
            .callMethod<JSPromise<JSObject>>(
              'getDisplayMedia'.toJS,
              basic,
            )
            .toDart;
      }
      _displayStream = stream;

      final audioTracks =
          stream.callMethod<JSArray<JSObject>>('getAudioTracks'.toJS).toDart;
      if (audioTracks.isEmpty) {
        _lastError =
            'Audio tab belum dicentang! Pilih tab browser & aktifkan sakelar "Share tab audio / Bagikan audio tab".';
        dispose();
        return false;
      }

      final ctorAny = _window.getProperty<JSAny?>('AudioContext'.toJS) ??
          _window.getProperty<JSAny?>('webkitAudioContext'.toJS);
      if (ctorAny == null) {
        _lastError = 'AudioContext tidak tersedia di browser ini.';
        dispose();
        return false;
      }
      final audioCtx = (ctorAny as JSFunction).callAsConstructor<JSObject>();
      _audioCtx = audioCtx;
      _captureSampleRate =
          audioCtx.getProperty<JSNumber?>('sampleRate'.toJS)?.toDartDouble ??
              48000.0;

      try {
        await audioCtx.callMethod<JSPromise<JSAny?>>('resume'.toJS).toDart;
      } catch (_) {}

      // Feed display stream directly to Web Audio API (no MediaStream reconstruction needed)
      final src = audioCtx.callMethod<JSObject>(
          'createMediaStreamSource'.toJS, stream);
      final proc = audioCtx.callMethod<JSObject>(
          'createScriptProcessor'.toJS, 4096.toJS, 1.toJS, 1.toJS);
      final gain = audioCtx.callMethod<JSObject>('createGain'.toJS);
      gain
          .getProperty<JSObject>('gain'.toJS)
          .setProperty('value'.toJS, 0.0.toJS);
      final dest = audioCtx.getProperty<JSObject>('destination'.toJS);

      _sourceNode = src;
      _processorNode = proc;
      _silentGain = gain;
      _pcmChunks.clear();
      _totalCapturedSamples = 0;
      _liveLevel = 0.0;
      _hasSignal = false;

      proc.setProperty(
        'onaudioprocess'.toJS,
        ((JSObject evt) {
          if (_totalCapturedSamples >= (_captureSampleRate * 600).round()) {
            return;
          }
          final inputBuf = evt.getProperty<JSObject?>('inputBuffer'.toJS);
          if (inputBuf == null) return;
          final ch0 = inputBuf
              .callMethod<JSFloat32Array>('getChannelData'.toJS, 0.toJS)
              .toDart;
          if (ch0.isNotEmpty) {
            final copy = Float32List.fromList(ch0);
            double peak = 0.0;
            for (int i = 0; i < copy.length; i += 8) {
              final av = copy[i].abs();
              if (av > peak) peak = av;
            }
            _liveLevel = (peak * 2.2).clamp(0.0, 1.0);
            if (peak > 0.008) _hasSignal = true;
            _pcmChunks.add(copy);
            _totalCapturedSamples += copy.length;
          }
        }).toJS,
      );

      src.callMethod('connect'.toJS, proc);
      proc.callMethod('connect'.toJS, gain);
      gain.callMethod('connect'.toJS, dest);
      return true;
    } catch (e) {
      _lastError = 'Gagal mulai tangkap audio: $e';
      dispose();
      return false;
    }
  }

  @override
  Future<ImportedAudioPcm?> stopAndDecode({
    required String title,
    AudioImportProgressCallback? onProgress,
  }) async {
    try {
      onProgress?.call(
        0.30,
        'Menggabungkan PCM audio YouTube...',
        'Assembling captured YouTube PCM...',
      );
      final chunks = List<Float32List>.from(_pcmChunks);
      final totalLen = _totalCapturedSamples;
      final srcRate = _captureSampleRate > 8000 ? _captureSampleRate : 48000.0;
      dispose();

      if (chunks.isEmpty || totalLen < 1024) return null;

      final combined = Float32List(totalLen);
      int pos = 0;
      for (final c in chunks) {
        combined.setRange(pos, pos + c.length, c);
        pos += c.length;
      }

      onProgress?.call(
        0.62,
        'Resampling audio ke 16 kHz mono...',
        'Resampling audio to 16 kHz mono...',
      );

      // Resample cleanly from srcRate (usually 48kHz/44.1kHz) to 16kHz mono
      final double durSec = (totalLen / srcRate).clamp(0.4, 600.0);
      final int outLen = (durSec * 16000.0).round().clamp(1024, 9600000);
      final resampled = Float32List(outLen);
      final double ratio = srcRate / 16000.0;
      double peak = 0.0;
      for (int i = 0; i < outLen; i++) {
        final double srcIdx = i * ratio;
        final int i0 = srcIdx.floor().clamp(0, totalLen - 1);
        final int i1 = (i0 + 1).clamp(0, totalLen - 1);
        final double frac = srcIdx - i0;
        final double v = combined[i0] * (1.0 - frac) + combined[i1] * frac;
        resampled[i] = v;
        final av = v.abs();
        if (av > peak) peak = av;
      }

      // If audio was completely silent (user forgot to check "Share tab audio")
      if (peak < 0.002) {
        return null;
      }

      onProgress?.call(
        0.82,
        'Menyiapkan WAV & kurva pitch F0...',
        'Preparing WAV & F0 pitch curve...',
      );
      return ImportedAudioPcm(
        fileName: title,
        samples16kHz: resampled,
        durationSec: durSec,
      );
    } catch (_) {
      dispose();
      return null;
    }
  }

  void _stopStreamTracks() {
    for (final node in [_sourceNode, _processorNode, _silentGain]) {
      if (node == null) continue;
      try {
        node.callMethod('disconnect'.toJS);
      } catch (_) {}
    }
    if (_audioCtx != null) {
      try {
        _audioCtx!.callMethod('close'.toJS);
      } catch (_) {}
    }
    if (_displayStream != null) {
      try {
        final tracks =
            _displayStream!.callMethod<JSArray<JSObject>>('getTracks'.toJS).toDart;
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
    _audioCtx = null;
    _sourceNode = null;
    _processorNode = null;
    _silentGain = null;
    _pcmChunks.clear();
    _totalCapturedSamples = 0;
    _liveLevel = 0.0;
    _hasSignal = false;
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
    final encoded = Uri.encodeComponent(trimmed);
    final proxyUrl = '/api/fetch-audio?url=$encoded';
    var resp = await _jsFetch(proxyUrl.toJS).toDart;
    var ok = resp.getProperty<JSBoolean?>('ok'.toJS)?.toDart ?? false;
    if (!ok) {
      // Fallback for local dev servers (localhost) without Vercel /api routes
      try {
        resp = await _jsFetch(
          'https://mi-qro.vercel.app/api/fetch-audio?url=$encoded'.toJS,
        ).toDart;
        ok = resp.getProperty<JSBoolean?>('ok'.toJS)?.toDart ?? false;
      } catch (_) {}
    }
    if (!ok) {
      // Final fallback: direct fetch if origin supports CORS
      try {
        resp = await _jsFetch(trimmed.toJS).toDart;
        ok = resp.getProperty<JSBoolean?>('ok'.toJS)?.toDart ?? false;
      } catch (_) {}
    }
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

Future<ImportedAudioPcm?> fetchAndDecodeYouTubeAuto16kHzImpl(
  String videoId, {
  AudioImportProgressCallback? onProgress,
}) async {
  try {
    onProgress?.call(
      0.16,
      'Mengekstrak audio YouTube dari server...',
      'Extracting YouTube audio from server...',
    );
    final resp = await _jsFetch('/api/yt-audio?id=$videoId'.toJS).toDart;
    final ok = resp.getProperty<JSBoolean?>('ok'.toJS)?.toDart ?? false;
    if (!ok) return null;
    final jsBuf = await resp
        .callMethod<JSPromise<JSArrayBuffer>>('arrayBuffer'.toJS)
        .toDart;
    return await _decodeArrayBufferTo16kHz(
      jsBuf: jsBuf,
      fileName: 'YouTube_$videoId.wav',
      onProgress: onProgress,
    );
  } catch (_) {
    return null;
  }
}

bool downloadAudioBytesInBrowserImpl(Uint8List bytes, String fileName) {
  try {
    final blobCtor = _window.getProperty<JSFunction>('Blob'.toJS);
    final opts = JSObject();
    opts.setProperty('type'.toJS, 'audio/wav'.toJS);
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
    // Delay revoking the blob URL so Chrome completes saving the file to Downloads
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
