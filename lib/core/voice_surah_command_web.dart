import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:typed_data';

@JS('window')
external JSObject get _window;

@JS('navigator')
external JSObject get _navigator;

@JS('fetch')
external JSPromise<JSObject> _jsFetch(String url, JSObject init);

JSObject? _activeRecognition;
JSObject? _activeMediaRecorder;
JSObject? _activeMediaStream;
JSObject? _activeAudioContext;
Timer? _rmsTimer;
Timer? _maxDurationTimer;
bool _mediaRecorderCancelled = false;
int _sessionSeq = 0;

JSFunction? _getSpeechRecognitionCtor() {
  try {
    final sr = _window.getProperty<JSAny?>('SpeechRecognition'.toJS);
    if (sr != null && sr.isA<JSFunction>()) return sr as JSFunction;
    final wsr = _window.getProperty<JSAny?>('webkitSpeechRecognition'.toJS);
    if (wsr != null && wsr.isA<JSFunction>()) return wsr as JSFunction;
  } catch (_) {}
  return null;
}

bool webSpeechCommandIsAvailable() => _getSpeechRecognitionCtor() != null;

bool webSpeechCommandCanRecordFallback() {
  try {
    final md = _navigator.getProperty<JSObject?>('mediaDevices'.toJS);
    final mr = _window.getProperty<JSAny?>('MediaRecorder'.toJS);
    return md != null && mr != null && mr.isA<JSFunction>();
  } catch (_) {
    return false;
  }
}

/// Starts speech command capture on Web:
/// 1. Tier 1: Native Browser Web Speech API (`SpeechRecognition` / `webkitSpeechRecognition`)
///    invoked synchronously within the user gesture (required by iOS Safari).
/// 2. Tier 2: `MediaRecorder` + live Web Audio RMS + `/api/speech-command` fallback
///    for browsers where Web Speech API is absent (such as Chrome iOS WKWebView or Firefox).
bool webSpeechCommandStart({
  required String locale,
  required void Function() onReady,
  required void Function(double rms) onRms,
  required void Function(String text, List<String> candidates) onPartial,
  required void Function(String text, List<String> candidates) onResult,
  required void Function(String code) onError,
  required void Function() onEnd,
}) {
  webSpeechCommandStop();
  final int mySeq = ++_sessionSeq;

  final ctor = _getSpeechRecognitionCtor();
  if (ctor != null) {
    try {
      final rec = ctor.callAsConstructor<JSObject>();
      _activeRecognition = rec;
      rec.setProperty('lang'.toJS, locale.toJS);
      rec.setProperty('interimResults'.toJS, true.toJS);
      rec.setProperty('maxAlternatives'.toJS, 6.toJS);
      rec.setProperty('continuous'.toJS, false.toJS);

      bool gotFinal = false;
      String lastTranscript = '';
      List<String> lastCandidates = const [];

      rec.setProperty(
        'onstart'.toJS,
        ((JSAny? _) {
          if (_sessionSeq != mySeq) return;
          onReady();
        }).toJS,
      );

      rec.setProperty(
        'onspeechstart'.toJS,
        ((JSAny? _) {
          if (_sessionSeq != mySeq) return;
          onRms(0.65);
        }).toJS,
      );

      rec.setProperty(
        'onspeechend'.toJS,
        ((JSAny? _) {
          if (_sessionSeq != mySeq) return;
          onRms(0.0);
        }).toJS,
      );

      rec.setProperty(
        'onresult'.toJS,
        ((JSObject event) {
          if (_sessionSeq != mySeq) return;
          try {
            final results = event.getProperty<JSObject?>('results'.toJS);
            if (results == null) return;
            final len =
                (results.getProperty<JSNumber?>('length'.toJS)?.toDartInt) ?? 0;
            if (len <= 0) return;

            final List<String> candidates = <String>[];
            bool anyFinal = false;

            // Collect latest result alternatives (and aggregate multi-segment transcripts)
            final StringBuffer fullFinal = StringBuffer();
            final StringBuffer fullInterim = StringBuffer();

            for (int i = 0; i < len; i++) {
              final resItem = results.getProperty<JSObject?>(i.toJS);
              if (resItem == null) continue;
              final isFinal =
                  resItem.getProperty<JSBoolean?>('isFinal'.toJS)?.toDart ??
                      false;
              final altLen =
                  (resItem.getProperty<JSNumber?>('length'.toJS)?.toDartInt) ??
                      0;
              if (altLen <= 0) continue;

              final alt0 = resItem.getProperty<JSObject?>(0.toJS);
              final t0 =
                  (alt0?.getProperty<JSString?>('transcript'.toJS)?.toDart ??
                          '')
                      .trim();
              if (isFinal) {
                anyFinal = true;
                if (t0.isNotEmpty) {
                  if (fullFinal.isNotEmpty) fullFinal.write(' ');
                  fullFinal.write(t0);
                }
              } else {
                if (t0.isNotEmpty) {
                  if (fullInterim.isNotEmpty) fullInterim.write(' ');
                  fullInterim.write(t0);
                }
              }

              // Collect all alternatives from the last result slot
              if (i == len - 1) {
                for (int a = 0; a < altLen; a++) {
                  final alt = resItem.getProperty<JSObject?>(a.toJS);
                  final tx = (alt
                              ?.getProperty<JSString?>('transcript'.toJS)
                              ?.toDart ??
                          '')
                      .trim();
                  if (tx.isNotEmpty && !candidates.contains(tx)) {
                    candidates.add(tx);
                  }
                }
              }
            }

            final combined = [
              if (fullFinal.isNotEmpty) fullFinal.toString(),
              if (fullInterim.isNotEmpty) fullInterim.toString(),
            ].join(' ').trim();

            if (combined.isNotEmpty && !candidates.contains(combined)) {
              candidates.insert(0, combined);
            }

            if (candidates.isEmpty) return;
            lastTranscript = candidates.first;
            lastCandidates = List<String>.from(candidates);
            onRms(0.75);

            if (anyFinal) {
              gotFinal = true;
              _activeRecognition = null;
              onRms(0.0);
              onResult(lastTranscript, lastCandidates);
            } else {
              onPartial(lastTranscript, lastCandidates);
            }
          } catch (_) {}
        }).toJS,
      );

      rec.setProperty(
        'onerror'.toJS,
        ((JSObject event) {
          if (_sessionSeq != mySeq) return;
          final err =
              event.getProperty<JSString?>('error'.toJS)?.toDart ?? 'error';
          _activeRecognition = null;
          onRms(0.0);
          if (err == 'aborted') {
            onEnd();
            return;
          }
          // If browser blocks native Web Speech (e.g. iOS WKWebView service-not-allowed),
          // transparently fall back to Tier 2 MediaRecorder if available.
          if ((err == 'service-not-allowed' || err == 'language-not-supported') &&
              webSpeechCommandCanRecordFallback()) {
            _startMediaRecorderFallback(
              mySeq: mySeq,
              locale: locale,
              onReady: onReady,
              onRms: onRms,
              onPartial: onPartial,
              onResult: onResult,
              onError: onError,
              onEnd: onEnd,
            );
            return;
          }
          final mapped = switch (err) {
            'not-allowed' => 'permission',
            'audio-capture' => 'audio',
            'no-speech' => 'timeout',
            'network' => 'network',
            _ => err,
          };
          onError(mapped);
        }).toJS,
      );

      rec.setProperty(
        'onend'.toJS,
        ((JSAny? _) {
          if (_sessionSeq != mySeq) return;
          _activeRecognition = null;
          onRms(0.0);
          if (!gotFinal && lastTranscript.isNotEmpty) {
            gotFinal = true;
            onResult(lastTranscript, lastCandidates);
          } else {
            onEnd();
          }
        }).toJS,
      );

      // Must be called synchronously in tap handler for Safari/iOS user activation
      rec.callMethod('start'.toJS);
      onReady();
      return true;
    } catch (_) {
      _activeRecognition = null;
      // Fall through to Tier 2 MediaRecorder
    }
  }

  if (webSpeechCommandCanRecordFallback()) {
    _startMediaRecorderFallback(
      mySeq: mySeq,
      locale: locale,
      onReady: onReady,
      onRms: onRms,
      onPartial: onPartial,
      onResult: onResult,
      onError: onError,
      onEnd: onEnd,
    );
    return true;
  }

  onError('unavailable');
  return false;
}

void _startMediaRecorderFallback({
  required int mySeq,
  required String locale,
  required void Function() onReady,
  required void Function(double rms) onRms,
  required void Function(String text, List<String> candidates) onPartial,
  required void Function(String text, List<String> candidates) onResult,
  required void Function(String code) onError,
  required void Function() onEnd,
}) {
  _mediaRecorderCancelled = false;
  unawaited(() async {
    try {
      final md = _navigator.getProperty<JSObject?>('mediaDevices'.toJS);
      if (md == null) {
        if (_sessionSeq == mySeq) onError('unavailable');
        return;
      }
      final constraints = {'audio': true}.jsify() as JSObject;
      final streamPromise =
          md.callMethod<JSPromise<JSObject>>('getUserMedia'.toJS, constraints);
      final stream = await streamPromise.toDart;
      if (_sessionSeq != mySeq || _mediaRecorderCancelled) {
        _stopStreamTracks(stream);
        return;
      }
      _activeMediaStream = stream;

      final mrCtor =
          _window.getProperty<JSFunction>('MediaRecorder'.toJS);
      String mimeType = '';
      for (final candidate in const [
        'audio/mp4',
        'audio/webm;codecs=opus',
        'audio/webm',
      ]) {
        try {
          final ok = mrCtor
              .callMethod<JSBoolean?>('isTypeSupported'.toJS, candidate.toJS)
              ?.toDart;
          if (ok == true) {
            mimeType = candidate;
            break;
          }
        } catch (_) {}
      }

      final JSObject recorder;
      if (mimeType.isNotEmpty) {
        recorder = mrCtor.callAsConstructor<JSObject>(
          stream,
          {'mimeType': mimeType}.jsify() as JSObject,
        );
      } else {
        recorder = mrCtor.callAsConstructor<JSObject>(stream);
      }
      _activeMediaRecorder = recorder;

      final List<JSObject> chunks = <JSObject>[];

      recorder.setProperty(
        'ondataavailable'.toJS,
        ((JSObject e) {
          final data = e.getProperty<JSObject?>('data'.toJS);
          if (data != null) {
            final sz =
                data.getProperty<JSNumber?>('size'.toJS)?.toDartInt ?? 0;
            if (sz > 0) chunks.add(data);
          }
        }).toJS,
      );

      recorder.setProperty(
        'onstop'.toJS,
        ((JSAny? _) {
          _cleanupMediaCapture();
          if (_sessionSeq != mySeq || _mediaRecorderCancelled) return;
          if (chunks.isEmpty) {
            onError('timeout');
            return;
          }
          onPartial('...', const []);
          unawaited(_uploadRecordedAudio(
            mySeq: mySeq,
            chunks: chunks,
            mimeType: mimeType.isNotEmpty ? mimeType : 'audio/webm',
            locale: locale,
            onResult: onResult,
            onError: onError,
          ));
        }).toJS,
      );

      // Start Web Audio RMS meter + auto-silence stop (~1.2s after speech)
      _startRmsAndSilenceWatcher(
        mySeq: mySeq,
        stream: stream,
        onRms: onRms,
        onSilenceDetected: () {
          if (_sessionSeq == mySeq) {
            webSpeechCommandFinishNow();
          }
        },
      );

      recorder.callMethod('start'.toJS, 250.toJS);
      onReady();

      // Safety cap: auto-finish after 5.5s so short commands never hang
      _maxDurationTimer?.cancel();
      _maxDurationTimer = Timer(const Duration(milliseconds: 5500), () {
        if (_sessionSeq == mySeq) {
          webSpeechCommandFinishNow();
        }
      });
    } catch (e) {
      _cleanupMediaCapture();
      if (_sessionSeq != mySeq) return;
      final msg = e.toString().toLowerCase();
      if (msg.contains('notallowed') || msg.contains('permission')) {
        onError('permission');
      } else {
        onError('audio');
      }
    }
  }());
}

void _startRmsAndSilenceWatcher({
  required int mySeq,
  required JSObject stream,
  required void Function(double rms) onRms,
  required void Function() onSilenceDetected,
}) {
  try {
    final acCtor = (_window.getProperty<JSAny?>('AudioContext'.toJS) ??
        _window.getProperty<JSAny?>('webkitAudioContext'.toJS)) as JSFunction?;
    if (acCtor == null) return;
    final ctx = acCtor.callAsConstructor<JSObject>();
    _activeAudioContext = ctx;
    final src = ctx.callMethod<JSObject>('createMediaStreamSource'.toJS, stream);
    final analyser = ctx.callMethod<JSObject>('createAnalyser'.toJS);
    analyser.setProperty('fftSize'.toJS, 256.toJS);
    src.callMethod('connect'.toJS, analyser);

    final dataBuf = Uint8List(256).toJS;
    bool heardVoice = false;
    int silentTicks = 0;

    _rmsTimer?.cancel();
    _rmsTimer = Timer.periodic(const Duration(milliseconds: 90), (_) {
      if (_sessionSeq != mySeq || _activeAudioContext == null) {
        _rmsTimer?.cancel();
        return;
      }
      try {
        analyser.callMethod('getByteTimeDomainData'.toJS, dataBuf);
        final bytes = dataBuf.toDart;
        double sumSq = 0;
        for (int i = 0; i < bytes.length; i++) {
          final v = (bytes[i] - 128) / 128.0;
          sumSq += v * v;
        }
        final rms = (sumSq / bytes.length);
        final norm = (rms * 18.0).clamp(0.0, 1.0);
        onRms(norm);

        if (norm > 0.14) {
          heardVoice = true;
          silentTicks = 0;
        } else if (heardVoice) {
          silentTicks++;
          // ~1.15s of silence after speech triggers instant transcription
          if (silentTicks >= 13) {
            _rmsTimer?.cancel();
            onSilenceDetected();
          }
        }
      } catch (_) {}
    });
  } catch (_) {}
}

Future<void> _uploadRecordedAudio({
  required int mySeq,
  required List<JSObject> chunks,
  required String mimeType,
  required String locale,
  required void Function(String text, List<String> candidates) onResult,
  required void Function(String code) onError,
}) async {
  try {
    final blobCtor = _window.getProperty<JSFunction>('Blob'.toJS);
    final blob = blobCtor.callAsConstructor<JSObject>(
      chunks.toJS,
      {'type': mimeType}.jsify() as JSObject,
    );
    final abPromise = blob.callMethod<JSPromise<JSArrayBuffer>>('arrayBuffer'.toJS);
    final arrayBuf = await abPromise.toDart;
    if (_sessionSeq != mySeq) return;

    final bytes = arrayBuf.toDart.asUint8List();
    if (bytes.length < 400) {
      onError('timeout');
      return;
    }

    final payload = jsonEncode({
      'audioBase64': base64Encode(bytes),
      'mimeType': mimeType,
      'locale': locale,
    });

    final resp = await _jsFetch(
      '/api/speech-command',
      {
        'method': 'POST',
        'headers': {'Content-Type': 'application/json'},
        'body': payload,
      }.jsify() as JSObject,
    ).toDart;

    if (_sessionSeq != mySeq) return;
    final status = resp.getProperty<JSNumber?>('status'.toJS)?.toDartInt ?? 500;
    final bodyStr =
        (await resp.callMethod<JSPromise<JSString>>('text'.toJS).toDart).toDart;

    if (status == 503) {
      onError('browser_no_speech');
      return;
    }
    if (status < 200 || status >= 300) {
      onError('network');
      return;
    }

    final decoded = jsonDecode(bodyStr);
    if (decoded is Map) {
      final text = (decoded['text'] ?? '').toString().trim();
      final rawList = (decoded['candidates'] as List?)
              ?.map((e) => e.toString().trim())
              .where((e) => e.isNotEmpty)
              .toList() ??
          (text.isNotEmpty ? [text] : <String>[]);
      if (rawList.isNotEmpty) {
        onResult(rawList.first, rawList);
        return;
      }
    }
    onError('no_match');
  } catch (_) {
    if (_sessionSeq == mySeq) {
      onError('browser_no_speech');
    }
  }
}

void webSpeechCommandFinishNow() {
  _maxDurationTimer?.cancel();
  _rmsTimer?.cancel();
  if (_activeRecognition != null) {
    try {
      _activeRecognition!.callMethod('stop'.toJS);
    } catch (_) {}
    return;
  }
  if (_activeMediaRecorder != null) {
    try {
      final state =
          _activeMediaRecorder!.getProperty<JSString?>('state'.toJS)?.toDart;
      if (state == 'recording') {
        _activeMediaRecorder!.callMethod('stop'.toJS);
      }
    } catch (_) {}
  }
}

void webSpeechCommandStop() {
  _sessionSeq++;
  _mediaRecorderCancelled = true;
  _maxDurationTimer?.cancel();
  _rmsTimer?.cancel();

  if (_activeRecognition != null) {
    try {
      _activeRecognition!.callMethod('abort'.toJS);
    } catch (_) {}
    _activeRecognition = null;
  }
  _cleanupMediaCapture();
}

void _cleanupMediaCapture() {
  _maxDurationTimer?.cancel();
  _rmsTimer?.cancel();
  if (_activeMediaRecorder != null) {
    try {
      final state =
          _activeMediaRecorder!.getProperty<JSString?>('state'.toJS)?.toDart;
      if (state == 'recording') {
        _activeMediaRecorder!.callMethod('stop'.toJS);
      }
    } catch (_) {}
    _activeMediaRecorder = null;
  }
  if (_activeMediaStream != null) {
    _stopStreamTracks(_activeMediaStream!);
    _activeMediaStream = null;
  }
  if (_activeAudioContext != null) {
    try {
      _activeAudioContext!.callMethod('close'.toJS);
    } catch (_) {}
    _activeAudioContext = null;
  }
}

void _stopStreamTracks(JSObject stream) {
  try {
    final tracks = stream.callMethod<JSArray<JSObject>?>('getTracks'.toJS);
    if (tracks != null) {
      for (final t in tracks.toDart) {
        t.callMethod('stop'.toJS);
      }
    }
  } catch (_) {}
}
