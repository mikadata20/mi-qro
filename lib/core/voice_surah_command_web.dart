import 'dart:js_interop';
import 'dart:js_interop_unsafe';

@JS('window')
external JSObject get _window;

JSObject? _activeRecognition;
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

bool webSpeechCommandCanRecordFallback() => false;

/// Starts native Browser Web Speech API (`SpeechRecognition` / `webkitSpeechRecognition`)
/// synchronously within the user gesture (required by Safari iOS & Chrome).
/// When Web Speech API is absent (e.g. Chrome iOS WKWebView / Firefox), returns `false`
/// so the caller immediately uses the 100% on-device Sherpa-ONNX live microphone stream!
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
  if (ctor == null) {
    onError('use_ondevice_asr');
    return false;
  }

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
        onRms(0.70);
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
          final StringBuffer fullFinal = StringBuffer();
          final StringBuffer fullInterim = StringBuffer();

          for (int i = 0; i < len; i++) {
            final resItem = results.getProperty<JSObject?>(i.toJS);
            if (resItem == null) continue;
            final isFinal =
                resItem.getProperty<JSBoolean?>('isFinal'.toJS)?.toDart ??
                    false;
            final altLen =
                (resItem.getProperty<JSNumber?>('length'.toJS)?.toDartInt) ?? 0;
            if (altLen <= 0) continue;

            final alt0 = resItem.getProperty<JSObject?>(0.toJS);
            final t0 =
                (alt0?.getProperty<JSString?>('transcript'.toJS)?.toDart ?? '')
                    .trim();
            if (isFinal) {
              anyFinal = true;
              if (t0.isNotEmpty) {
                if (fullFinal.isNotEmpty) fullFinal.write(' ');
                fullFinal.write(t0);
              }
            } else if (t0.isNotEmpty) {
              if (fullInterim.isNotEmpty) fullInterim.write(' ');
              fullInterim.write(t0);
            }

            if (i == len - 1) {
              for (int a = 0; a < altLen; a++) {
                final alt = resItem.getProperty<JSObject?>(a.toJS);
                final tx =
                    (alt?.getProperty<JSString?>('transcript'.toJS)?.toDart ??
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
        // Any browser-level Web Speech block/failure seamlessly triggers on-device Sherpa ASR
        if (err == 'service-not-allowed' ||
            err == 'language-not-supported' ||
            err == 'audio-capture' ||
            err == 'network') {
          onError('use_ondevice_asr');
          return;
        }
        final mapped = switch (err) {
          'not-allowed' => 'permission',
          'no-speech' => 'timeout',
          _ => 'use_ondevice_asr',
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

    rec.callMethod('start'.toJS);
    onReady();
    return true;
  } catch (_) {
    _activeRecognition = null;
    onError('use_ondevice_asr');
    return false;
  }
}

void webSpeechCommandFinishNow() {
  if (_activeRecognition != null) {
    try {
      _activeRecognition!.callMethod('stop'.toJS);
    } catch (_) {}
  }
}

void webSpeechCommandStop() {
  _sessionSeq++;
  if (_activeRecognition != null) {
    try {
      _activeRecognition!.callMethod('abort'.toJS);
    } catch (_) {}
    _activeRecognition = null;
  }
}
