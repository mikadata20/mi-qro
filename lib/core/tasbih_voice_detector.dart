import 'dart:math' as math;
import 'dart:typed_data';

/// Result emitted for each processed PCM audio chunk by [TasbihVoiceDetector].
class TasbihVoiceFrameResult {
  /// Number of completed dhikr phrases detected in this chunk (`0`, `1`, or more).
  final int detectedCount;

  /// Normalized live voice level (`0.0..1.0`) for UI mic meter feedback.
  final double liveLevel;

  /// Whether the user is currently mid-phrase (speaking right now).
  final bool speakingNow;

  const TasbihVoiceFrameResult({
    required this.detectedCount,
    required this.liveLevel,
    required this.speakingNow,
  });
}

/// Sample-accurate, low-threshold Voice Activity & Phrase Cadence Detector
/// specifically tuned for hands-free Tasbih dhikr counting on Android, iOS,
/// Desktop, and Web browsers.
///
/// Key properties:
/// - **Sensitive to soft & whispered dhikr** (`startThresh >= 0.009`) while
///   resisting steady room/fan noise via asymmetric noise-floor tracking.
/// - **Noise floor never poisoned by soft speech** (upward adaptation is very
///   slow and capped at `0.018`).
/// - **Sample-clock timing** (`_elapsedMs`) instead of wall-clock `DateTime`,
///   so both low-latency 60ms streams and 480ms buffered chunks count accurately
///   without losing phrases or dropping entire chunks during brief click guards.
class TasbihVoiceDetector {
  static const int sampleRate = 16000;
  static const int _subWindowSamples = 640; // 40ms @ 16kHz
  static const int _subWindowMs = 40;

  double _noiseFloor = 0.0035;
  bool _inPhrase = false;
  int _speechMs = 0;
  int _silenceMs = 0;
  int _elapsedMs = 0;
  int _lastCountMs = -10000;
  int _suppressUntilMs = 0;

  // Carry-over buffer when incoming stream emits sub-40ms fragments.
  final List<double> _carry = <double>[];

  double get noiseFloor => _noiseFloor;
  bool get isSpeaking => _inPhrase;

  void reset() {
    _noiseFloor = 0.0035;
    _inPhrase = false;
    _speechMs = 0;
    _silenceMs = 0;
    _elapsedMs = 0;
    _lastCountMs = -10000;
    _suppressUntilMs = 0;
    _carry.clear();
  }

  /// Suppresses speaker self-echo for [durationMs] of upcoming audio samples
  /// (e.g. `120ms` after a wooden bead click or `650ms` after a target chime).
  void suppressForMs(int durationMs) {
    final int target = _elapsedMs + durationMs;
    if (target > _suppressUntilMs) {
      _suppressUntilMs = target;
    }
    _inPhrase = false;
    _speechMs = 0;
    _silenceMs = 0;
  }

  /// Processes a Float32 PCM chunk (`-1.0..1.0` at 16 kHz mono).
  TasbihVoiceFrameResult processFloat32(
    Float32List chunk, {
    bool longDua = false,
  }) {
    if (chunk.isEmpty) {
      return TasbihVoiceFrameResult(
        detectedCount: 0,
        liveLevel: 0.0,
        speakingNow: _inPhrase,
      );
    }

    final int minSpeechMs = longDua ? 1200 : 80;
    final int endSilenceMs = longDua ? 520 : 120;
    final int maxPhraseMs = longDua ? 13000 : 1150;
    final int cooldownMs = longDua ? 900 : 320;

    // Combine carry-over with new samples cleanly
    final int totalLen = _carry.length + chunk.length;
    final Float32List samples = Float32List(totalLen);
    for (int i = 0; i < _carry.length; i++) {
      samples[i] = _carry[i];
    }
    samples.setRange(_carry.length, totalLen, chunk);
    _carry.clear();

    int detected = 0;
    double peakLevel = 0.0;
    int offset = 0;

    while (offset + _subWindowSamples <= samples.length) {
      double sumSq = 0.0;
      for (int i = offset; i < offset + _subWindowSamples; i++) {
        final double s = samples[i];
        sumSq += s * s;
      }
      offset += _subWindowSamples;
      _elapsedMs += _subWindowMs;

      final double rms = math.sqrt(sumSq / _subWindowSamples);
      final double level = (rms * 14.0).clamp(0.0, 1.0);
      if (level > peakLevel) peakLevel = level;

      if (_elapsedMs <= _suppressUntilMs) {
        _inPhrase = false;
        _speechMs = 0;
        _silenceMs = 0;
        continue;
      }

      final double startThresh =
          math.max(0.009, _noiseFloor * 2.15).clamp(0.009, 0.045);
      final double endThresh =
          math.max(0.006, _noiseFloor * 1.45).clamp(0.006, 0.030);

      if (rms >= startThresh) {
        _inPhrase = true;
        _speechMs += _subWindowMs;
        _silenceMs = 0;
      } else if (_inPhrase) {
        if (rms < endThresh) {
          _silenceMs += _subWindowMs;
        } else {
          // Soft tail consonant / vowel still continuing the phrase
          _speechMs += _subWindowMs;
        }
      } else {
        // Asymmetric adaptive noise floor:
        // - Drops quickly in quiet moments
        // - Rises very slowly & stays capped so soft speech never poisons it
        if (rms < _noiseFloor) {
          _noiseFloor =
              (_noiseFloor * 0.85 + rms * 0.15).clamp(0.002, 0.018);
        } else {
          _noiseFloor =
              (_noiseFloor * 0.985 + rms * 0.015).clamp(0.002, 0.018);
        }
      }

      if (_inPhrase &&
          _speechMs >= minSpeechMs &&
          (_silenceMs >= endSilenceMs || _speechMs >= maxPhraseMs)) {
        if (_elapsedMs - _lastCountMs >= cooldownMs) {
          _lastCountMs = _elapsedMs;
          detected++;
        }
        _inPhrase = false;
        _speechMs = 0;
        _silenceMs = 0;
      }
    }

    // Preserve remaining <40ms tail samples for the next chunk
    if (offset < samples.length) {
      for (int i = offset; i < samples.length; i++) {
        _carry.add(samples[i]);
      }
      if (peakLevel == 0.0) {
        double sumSq = 0.0;
        final int rem = samples.length - offset;
        for (int i = offset; i < samples.length; i++) {
          final double s = samples[i];
          sumSq += s * s;
        }
        peakLevel = (math.sqrt(sumSq / math.max(1, rem)) * 14.0).clamp(0.0, 1.0);
      }
    }

    return TasbihVoiceFrameResult(
      detectedCount: detected,
      liveLevel: peakLevel,
      speakingNow: _inPhrase,
    );
  }

  /// Convenience decoder for raw 16-bit little-endian PCM bytes from
  /// `AudioRecorder.startStream`.
  TasbihVoiceFrameResult processPcm16Bytes(
    Uint8List rawBytes, {
    bool longDua = false,
  }) {
    if (rawBytes.length < 2) {
      return TasbihVoiceFrameResult(
        detectedCount: 0,
        liveLevel: 0.0,
        speakingNow: _inPhrase,
      );
    }
    final int sampleCount = rawBytes.length ~/ 2;
    final ByteData data = ByteData.sublistView(rawBytes);
    final Float32List f32 = Float32List(sampleCount);
    for (int i = 0; i < sampleCount; i++) {
      f32[i] = data.getInt16(i * 2, Endian.little) / 32768.0;
    }
    return processFloat32(f32, longDua: longDua);
  }
}
