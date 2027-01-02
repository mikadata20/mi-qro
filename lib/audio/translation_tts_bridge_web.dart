import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

@JS('window')
external JSObject get _window;

@JS('SpeechSynthesisUtterance')
extension type _SpeechSynthesisUtterance._(JSObject _) implements JSObject {
  external factory _SpeechSynthesisUtterance(String text);
  external set lang(String value);
  external set rate(num value);
  external set voice(JSObject? value);
  external set onend(JSFunction? value);
  external set onerror(JSFunction? value);
}

int _webTtsGeneration = 0;

JSObject? _pickVoiceForLang(JSObject synth, String bcp47Lang) {
  try {
    final voicesAny = synth.callMethod<JSAny?>('getVoices'.toJS);
    if (voicesAny == null) return null;
    final voices = (voicesAny as JSArray<JSObject>).toDart;
    if (voices.isEmpty) return null;

    final target = bcp47Lang.toLowerCase().replaceAll('_', '-');
    final prefix = target.split('-').first;

    JSObject? exactPreferred;
    JSObject? exactAny;
    JSObject? prefixPreferred;
    JSObject? prefixAny;
    JSObject? msIdFallback;

    for (final v in voices) {
      final vLang = (v.getProperty<JSString?>('lang'.toJS)?.toDart ?? '')
          .toLowerCase()
          .replaceAll('_', '-');
      final vName = (v.getProperty<JSString?>('name'.toJS)?.toDart ?? '')
          .toLowerCase();
      final isNatural = vName.contains('google') ||
          vName.contains('natural') ||
          vName.contains('microsoft') ||
          vName.contains('neural') ||
          vName.contains('samantha') ||
          vName.contains('enhanced');

      if (vLang == target) {
        if (isNatural && exactPreferred == null) {
          exactPreferred = v;
        }
        exactAny ??= v;
      } else if (vLang == prefix || vLang.startsWith('$prefix-')) {
        if (isNatural && prefixPreferred == null) {
          prefixPreferred = v;
        }
        prefixAny ??= v;
      } else if (prefix == 'ms' &&
          (vLang == 'id' || vLang.startsWith('id-'))) {
        msIdFallback ??= v;
      }
    }

    return exactPreferred ??
        exactAny ??
        prefixPreferred ??
        prefixAny ??
        msIdFallback;
  } catch (_) {
    return null;
  }
}

/// Splits long verse translations into natural sentence chunks (~220 chars)
/// to avoid Chrome's well-known 15-second SpeechSynthesis cutoff bug.
List<String> _chunkTextForWebSpeech(String text) {
  final trimmed = text.trim();
  if (trimmed.length <= 220) return [trimmed];

  final chunks = <String>[];
  final sentences = trimmed.split(RegExp(r'(?<=[.!?;؟。！？])\s+'));
  final buf = StringBuffer();

  for (final s in sentences) {
    final part = s.trim();
    if (part.isEmpty) continue;
    if (buf.isEmpty) {
      buf.write(part);
    } else if (buf.length + 1 + part.length <= 220) {
      buf.write(' ');
      buf.write(part);
    } else {
      chunks.add(buf.toString());
      buf.clear();
      buf.write(part);
    }
  }
  if (buf.isNotEmpty) {
    chunks.add(buf.toString());
  }

  // Sub-split any single chunk still longer than 260 chars by comma/space
  final finalChunks = <String>[];
  for (final c in chunks) {
    if (c.length <= 260) {
      finalChunks.add(c);
      continue;
    }
    final clauses = c.split(RegExp(r'(?<=[,،、])\s+'));
    final sub = StringBuffer();
    for (final cl in clauses) {
      if (sub.isEmpty) {
        sub.write(cl);
      } else if (sub.length + 1 + cl.length <= 240) {
        sub.write(' ');
        sub.write(cl);
      } else {
        finalChunks.add(sub.toString());
        sub.clear();
        sub.write(cl);
      }
    }
    if (sub.isNotEmpty) {
      finalChunks.add(sub.toString());
    }
  }
  return finalChunks.isEmpty ? [trimmed] : finalChunks;
}

Future<bool> speakWebTranslationTts({
  required String text,
  required String bcp47Lang,
  required double rate,
  required void Function() onComplete,
}) async {
  try {
    final synth = _window.getProperty<JSObject?>('speechSynthesis'.toJS);
    if (synth == null) return false;

    final chunks = _chunkTextForWebSpeech(text);
    if (chunks.isEmpty) return false;

    final int myGen = ++_webTtsGeneration;
    synth.callMethod('cancel'.toJS);

    final matchedVoice = _pickVoiceForLang(synth, bcp47Lang);
    final clampedRate = rate.clamp(0.5, 2.0);

    unawaited(() async {
      for (final chunk in chunks) {
        if (myGen != _webTtsGeneration) return;
        final completer = Completer<void>();
        final utterance = _SpeechSynthesisUtterance(chunk)
          ..lang = bcp47Lang
          ..rate = clampedRate;
        if (matchedVoice != null) {
          utterance.voice = matchedVoice;
        }

        void finish() {
          if (!completer.isCompleted) {
            completer.complete();
          }
        }

        utterance.onend = ((JSAny? _) => finish()).toJS;
        utterance.onerror = ((JSAny? _) => finish()).toJS;

        try {
          synth.callMethod('speak'.toJS, utterance);
        } catch (_) {
          finish();
          break;
        }

        // Generous safety timeout per chunk so playback never hangs if tab loses focus
        final int estMs =
            ((chunk.length * 140) / clampedRate).round().clamp(5000, 35000);
        try {
          await completer.future.timeout(Duration(milliseconds: estMs));
        } catch (_) {}
      }
      if (myGen == _webTtsGeneration) {
        onComplete();
      }
    }());

    return true;
  } catch (_) {
    return false;
  }
}

void stopWebTranslationTts() {
  _webTtsGeneration++;
  try {
    final synth = _window.getProperty<JSObject?>('speechSynthesis'.toJS);
    synth?.callMethod('cancel'.toJS);
  } catch (_) {}
}
