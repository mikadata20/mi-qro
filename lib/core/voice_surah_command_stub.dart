/// Non-web stub for browser speech command capture.
bool webSpeechCommandIsAvailable() => false;

bool webSpeechCommandCanRecordFallback() => false;

bool webSpeechCommandStart({
  required String locale,
  required void Function() onReady,
  required void Function(double rms) onRms,
  required void Function(String text, List<String> candidates) onPartial,
  required void Function(String text, List<String> candidates) onResult,
  required void Function(String code) onError,
  required void Function() onEnd,
}) =>
    false;

void webSpeechCommandFinishNow() {}

void webSpeechCommandStop() {}
