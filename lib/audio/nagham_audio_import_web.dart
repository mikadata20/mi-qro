import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:typed_data';
import 'nagham_audio_import.dart';

@JS('document')
external JSObject get _document;

@JS('window')
external JSObject get _window;

bool get supportsBrowserAudioImportImpl => true;

Future<ImportedAudioPcm?> pickAndDecodeAudioFile16kHzImpl({
  AudioImportProgressCallback? onProgress,
}) async {
  try {
    final completer = Completer<ImportedAudioPcm?>();
    final input =
        _document.callMethod<JSObject>('createElement'.toJS, 'input'.toJS);
    input.setProperty('type'.toJS, 'file'.toJS);
    input.setProperty(
        'accept'.toJS, 'audio/*,video/*,.wav,.mp3,.m4a,.ogg,.aac,.mp4,.webm,.mov'.toJS);

    void finish(ImportedAudioPcm? res) {
      if (!completer.isCompleted) {
        completer.complete(res);
      }
    }

    input.callMethod(
      'addEventListener'.toJS,
      'cancel'.toJS,
      ((JSAny? _) => finish(null)).toJS,
    );

    input.callMethod(
      'addEventListener'.toJS,
      'change'.toJS,
      ((JSAny? _) async {
        try {
          final files = input.getProperty<JSObject?>('files'.toJS);
          final file = files?.callMethod<JSObject?>('item'.toJS, 0.toJS);
          if (file == null) {
            finish(null);
            return;
          }
          final String name =
              file.getProperty<JSString?>('name'.toJS)?.toDart ?? 'audio.wav';
          onProgress?.call(
            0.18,
            'Membaca "$name"...',
            'Reading "$name"...',
          );
          final jsBuf = await file
              .callMethod<JSPromise<JSArrayBuffer>>('arrayBuffer'.toJS)
              .toDart;

          final ctorAny = _window.getProperty<JSAny?>('AudioContext'.toJS) ??
              _window.getProperty<JSAny?>('webkitAudioContext'.toJS);
          if (ctorAny == null) {
            finish(null);
            return;
          }
          final audioCtx = (ctorAny as JSFunction).callAsConstructor<JSObject>();
          try {
            onProgress?.call(
              0.40,
              'Mendekode audio/video "$name"...',
              'Decoding audio/video "$name"...',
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
                    _window
                        .getProperty<JSAny?>('webkitOfflineAudioContext'.toJS);
            if (offlineAny == null) {
              finish(null);
              return;
            }
            onProgress?.call(
              0.64,
              'Mengekstrak track audio 16 kHz...',
              'Extracting 16 kHz audio track...',
            );
            final offlineCtx = (offlineAny as JSFunction)
                .callAsConstructor<JSObject>(
                    1.toJS, targetLen.toJS, 16000.toJS);
            final src =
                offlineCtx.callMethod<JSObject>('createBufferSource'.toJS);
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
              0.78,
              'Menyiapkan buffer studio...',
              'Preparing studio buffer...',
            );

            finish(
              ImportedAudioPcm(
                fileName: name,
                samples16kHz: Float32List.fromList(pcm),
                durationSec: pcm.length / 16000.0,
              ),
            );
          } finally {
            try {
              audioCtx.callMethod('close'.toJS);
            } catch (_) {}
          }
        } catch (_) {
          finish(null);
        }
      }).toJS,
    );

    input.callMethod('click'.toJS);
    return await completer.future.timeout(
      const Duration(minutes: 2),
      onTimeout: () => null,
    );
  } catch (_) {
    return null;
  }
}

Future<ImportedAudioPcm?> decodeLocalAudioFile16kHzImpl(String filePath) async =>
    null;
