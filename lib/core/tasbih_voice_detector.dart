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

/// Strict on-device Arabic **Lafal Dzikir Phrase Matcher** driven by live
/// Sherpa-ONNX Arabic ASR transcripts.
///
/// Unlike loudness-only VAD (which counts any cough, background chatter, or
/// unrelated speech), [TasbihDzikirPhraseMatcher] verifies that the spoken
/// Arabic words actually match the active Tasbih / Custom Dzikir / Al-Ma'tsurat
/// target phrase before incrementing the counter.
class TasbihDzikirPhraseMatcher {
  static final RegExp _diacritics =
      RegExp(r'[\u064B-\u065F\u0670\u06D6-\u06ED\u0640]');
  static final RegExp _nonArabicOrSpace = RegExp(r'[^\u0621-\u064A\s]');
  static final RegExp _multiSpace = RegExp(r'\s+');
  static final RegExp _arabicLetter = RegExp(r'[\u0621-\u064A]');

  /// Generic function words shared across many Arabic phrases — matching ONLY
  /// these (e.g. "الله" alone) must NEVER trigger a dhikr count.
  static const Set<String> _genericStopWords = <String>{
    'الله',
    'لله',
    'بالله',
    'في',
    'من',
    'علي',
    'الي',
    'عن',
    'لا',
    'ما',
    'ان',
    'الا',
    'و',
    'هو',
    'به',
    'يا',
  };

  /// Curated non-overlapping regexes for the 5 core Tasbih presets so rapid
  /// continuous recitations (e.g. "سبحان الله سبحان الله سبحان الله") count
  /// every repetition accurately while strictly rejecting other dhikr or chatter.
  static final Map<String, RegExp> _presetRegexes = <String, RegExp>{
    'istighfar': RegExp(
      r'(?:^|\s)(?:و|ف)?ا?ستغفر(?:وا|ه|ك)?(?:\s*ا?لله(?:\s+العظيم)?)?(?=\s|$)',
    ),
    'subhanallah': RegExp(
      r'(?:^|\s)(?:ف|و)?سبحان(?:ه|\s*ا?لله|\s*ربي)?(?=\s|$)',
    ),
    'alhamdulillah': RegExp(
      r'(?:^|\s)(?:و|ف)?(?:ا?لحمد(?:\s*ا?لله|\s*لله)?|حمد\s*لله)(?=\s|$)',
    ),
    'allahu_akbar': RegExp(
      r'(?:^|\s)(?:(?:و|ف)?ا?لله\s*ا?كب[ره]?|(?:و|ف)?اكبر)(?=\s|$)',
    ),
    'tahlil': RegExp(
      r'(?:^|\s)(?:لا\s*اله\s*الا(?:\s*ا?لله|\s*هو)?|اله\s*الا\s*ا?لله)(?=\s|$)',
    ),
  };

  String _dzikirId = '';
  String _effectiveTargetArabic = '';
  List<String> _targetWords = const <String>[];
  RegExp? _activePresetRegex;

  // Streaming cursor state for growing Sherpa-ONNX partial transcripts
  int _consumedMatches = 0;
  int _consumedWordIdx = 0;
  String _lastNormText = '';
  String _lastHeardArabic = '';
  bool _pendingFreshUtterance = false;

  String get dzikirId => _dzikirId;
  bool get hasArabicTarget => _targetWords.isNotEmpty || _activePresetRegex != null;
  String get lastHeardArabic => _lastHeardArabic;
  int get lastNormalizedLength => _lastNormText.length;

  /// Normalizes Arabic script (strips tashkeel/harakat, unifies alef/hamza/ta-marbuta).
  static String normalizeArabic(String input) {
    if (input.isEmpty) return '';
    var s = input.replaceAll(_diacritics, '');
    s = s
        .replaceAll('أ', 'ا')
        .replaceAll('إ', 'ا')
        .replaceAll('آ', 'ا')
        .replaceAll('ٱ', 'ا')
        .replaceAll('ة', 'ه')
        .replaceAll('ى', 'ي')
        .replaceAll('ؤ', 'و')
        .replaceAll('ئ', 'ي');
    s = s.replaceAll(_nonArabicOrSpace, ' ');
    return s.replaceAll(_multiSpace, ' ').trim();
  }

  static bool hasArabicLetters(String input) => _arabicLetter.hasMatch(input);

  /// Infers canonical Arabic text when a user created a Latin-only custom dhikr
  /// using a well-known dhikr name.
  static String? inferCanonicalArabicFromLatin(String latin) {
    final l = latin.toLowerCase().replaceAll(RegExp(r"[^a-z\s]"), ' ').trim();
    if (l.isEmpty) return null;
    if (l.contains('subhanallah') || l.contains('subhan')) {
      return 'سبحان الله';
    }
    if (l.contains('alhamdulillah') || l.contains('tahmid')) {
      return 'الحمد لله';
    }
    if (l.contains('allahu akbar') || l.contains('takbir')) {
      return 'الله اكبر';
    }
    if (l.contains('astaghfir') || l.contains('istighfar')) {
      return 'استغفر الله';
    }
    if (l.contains('la ilaha') ||
        l.contains('laa ilaaha') ||
        l.contains('tahlil')) {
      return 'لا اله الا الله';
    }
    if (l.contains('sholawat') ||
        l.contains('shalawat') ||
        l.contains('salawat') ||
        l.contains('shalla')) {
      return 'صلي الله علي محمد';
    }
    if (l.contains('hasbunallah')) {
      return 'حسبنا الله ونعم الوكيل';
    }
    if (l.contains('hauqalah') ||
        l.contains('la haula') ||
        l.contains('laa haula')) {
      return 'لا حول ولا قوه الا بالله';
    }
    if (l.contains('ya hayyu')) {
      return 'يا حي يا قيوم برحمتك استغيث';
    }
    return null;
  }

  /// Configures the matcher for the currently active dhikr and resets streaming cursors.
  void configure({
    required String dzikirId,
    required String targetArabic,
    String targetLatin = '',
  }) {
    _dzikirId = dzikirId;
    _activePresetRegex = _presetRegexes[dzikirId];

    String resolvedArabic = targetArabic;
    if (!hasArabicLetters(resolvedArabic)) {
      resolvedArabic = inferCanonicalArabicFromLatin(targetLatin) ??
          inferCanonicalArabicFromLatin(targetArabic) ??
          '';
    }

    _effectiveTargetArabic = normalizeArabic(resolvedArabic);
    _targetWords = _effectiveTargetArabic.isEmpty
        ? const <String>[]
        : _effectiveTargetArabic
            .split(' ')
            .where((w) => w.isNotEmpty)
            .toList(growable: false);

    // If user typed a custom Latin/Arabic entry matching a core preset exactly,
    // use the tuned preset regex so rapid repetition works effortlessly too.
    if (_activePresetRegex == null && _effectiveTargetArabic.isNotEmpty) {
      if (_effectiveTargetArabic == 'سبحان الله') {
        _activePresetRegex = _presetRegexes['subhanallah'];
      } else if (_effectiveTargetArabic == 'الحمد لله') {
        _activePresetRegex = _presetRegexes['alhamdulillah'];
      } else if (_effectiveTargetArabic == 'الله اكبر') {
        _activePresetRegex = _presetRegexes['allahu_akbar'];
      } else if (_effectiveTargetArabic == 'استغفر الله' ||
          _effectiveTargetArabic == 'استغفر الله العظيم') {
        _activePresetRegex = _presetRegexes['istighfar'];
      } else if (_effectiveTargetArabic == 'لا اله الا الله') {
        _activePresetRegex = _presetRegexes['tahlil'];
      }
    }

    resetStreamingState();
  }

  void resetStreamingState() {
    _consumedMatches = 0;
    _consumedWordIdx = 0;
    _lastNormText = '';
    _lastHeardArabic = '';
    _pendingFreshUtterance = false;
  }

  /// Ingests a partial or final Arabic ASR transcript from Sherpa-ONNX and
  /// returns how many NEW matching recitations of the configured dhikr occurred.
  int ingestTranscript(String rawArabic, {bool isFinal = false}) {
    final String norm = normalizeArabic(rawArabic);
    if (norm.isEmpty) {
      if (isFinal) {
        _consumedMatches = 0;
        _consumedWordIdx = 0;
        _lastNormText = '';
        _pendingFreshUtterance = false;
      }
      return 0;
    }

    _lastHeardArabic = rawArabic.trim();

    if (!hasArabicTarget) {
      if (isFinal) {
        _consumedMatches = 0;
        _consumedWordIdx = 0;
        _lastNormText = '';
      }
      return 0;
    }

    // If previous event finalized an utterance OR the incoming transcript
    // shrank significantly (new Sherpa stream segment), reset cursors first.
    if (_pendingFreshUtterance ||
        (_lastNormText.isNotEmpty && norm.length + 4 < _lastNormText.length)) {
      _consumedMatches = 0;
      _consumedWordIdx = 0;
      _pendingFreshUtterance = false;
    }

    int newlyMatched = 0;
    final RegExp? presetRx = _activePresetRegex;

    if (presetRx != null) {
      final int totalMatches = presetRx.allMatches(norm).length;
      if (totalMatches > _consumedMatches) {
        newlyMatched = totalMatches - _consumedMatches;
        _consumedMatches = totalMatches;
      }
    } else {
      newlyMatched = _matchGeneralArabicSequence(norm);
    }

    _lastNormText = norm;

    if (isFinal) {
      _pendingFreshUtterance = true;
      _consumedMatches = 0;
      _consumedWordIdx = 0;
      _lastNormText = '';
    }

    return newlyMatched;
  }

  int _matchGeneralArabicSequence(String norm) {
    if (_targetWords.isEmpty) return 0;
    final List<String> spoken =
        norm.split(' ').where((w) => w.isNotEmpty).toList(growable: false);
    if (spoken.isEmpty) return 0;

    if (_consumedWordIdx > spoken.length) {
      _consumedWordIdx = 0;
    }

    final int targetLen = _targetWords.length;
    final bool hasDistinctiveTarget =
        _targetWords.any((w) => !_genericStopWords.contains(w));

    final int minMatches;
    final int minLastTargetIdx;
    if (targetLen == 1) {
      minMatches = 1;
      minLastTargetIdx = 0;
    } else if (targetLen <= 3) {
      minMatches = math.max(2, (targetLen * 0.66).ceil());
      minLastTargetIdx = targetLen - 1;
    } else if (targetLen <= 10) {
      minMatches = math.max(2, (targetLen * 0.50).ceil());
      minLastTargetIdx = targetLen ~/ 2;
    } else {
      minMatches = math.max(4, (targetLen * 0.45).ceil());
      minLastTargetIdx = (targetLen * 0.70).floor();
    }

    int count = 0;
    int scanStart = _consumedWordIdx;

    while (scanStart < spoken.length) {
      int targetCursor = 0;
      int matchedCount = 0;
      int distinctiveMatched = 0;
      int lastMatchedTargetIdx = -1;
      int lastMatchedSpokenIdx = -1;

      for (int sIdx = scanStart; sIdx < spoken.length; sIdx++) {
        final String sWord = spoken[sIdx];
        // Look ahead up to 4 words in target to tolerate slight ASR skips
        final int lookaheadEnd = math.min(targetLen, targetCursor + 4);
        int foundTargetIdx = -1;
        for (int tIdx = targetCursor; tIdx < lookaheadEnd; tIdx++) {
          if (_arabicWordsMatch(sWord, _targetWords[tIdx])) {
            foundTargetIdx = tIdx;
            break;
          }
        }
        if (foundTargetIdx >= 0) {
          matchedCount++;
          if (!_genericStopWords.contains(_targetWords[foundTargetIdx])) {
            distinctiveMatched++;
          }
          lastMatchedTargetIdx = foundTargetIdx;
          lastMatchedSpokenIdx = sIdx;
          targetCursor = foundTargetIdx + 1;

          final bool distinctiveOk =
              !hasDistinctiveTarget || distinctiveMatched >= 1;
          if (matchedCount >= minMatches &&
              distinctiveOk &&
              lastMatchedTargetIdx >= minLastTargetIdx) {
            // If there's still a trailing final target word immediately next
            // in the same utterance (e.g. "محمد" right after "على"), consume it
            // so it doesn't spill into the next repetition scan.
            if (targetCursor < targetLen &&
                sIdx + 1 < spoken.length &&
                _arabicWordsMatch(spoken[sIdx + 1], _targetWords[targetCursor])) {
              lastMatchedSpokenIdx = sIdx + 1;
            }
            count++;
            _consumedWordIdx = lastMatchedSpokenIdx + 1;
            scanStart = _consumedWordIdx;
            break;
          }
        }
      }

      // If this scan pass did not complete a full recitation, stop scanning.
      if (lastMatchedSpokenIdx < 0 || scanStart != lastMatchedSpokenIdx + 1) {
        break;
      }
    }

    return count;
  }

  static bool _arabicWordsMatch(String spoken, String target) {
    if (spoken == target) return true;
    // Handle common Arabic prefix "و" / "ف" / "ال" differences from ASR
    final String sClean = _stripCommonPrefix(spoken);
    final String tClean = _stripCommonPrefix(target);
    if (sClean == tClean && sClean.length >= 2) return true;

    final int maxLen = math.max(sClean.length, tClean.length);
    if (maxLen <= 2) return false;
    final int dist = _levenshtein(sClean, tClean);
    final double sim = 1.0 - (dist / maxLen);
    return sim >= 0.68;
  }

  static String _stripCommonPrefix(String w) {
    if (w.length >= 4 && (w.startsWith('وال') || w.startsWith('فال'))) {
      return w.substring(3);
    }
    if (w.length >= 4 && w.startsWith('ال')) {
      return w.substring(2);
    }
    if (w.length >= 4 && (w.startsWith('و') || w.startsWith('ف'))) {
      return w.substring(1);
    }
    return w;
  }

  static int _levenshtein(String a, String b) {
    final int m = a.length;
    final int n = b.length;
    if (m == 0) return n;
    if (n == 0) return m;
    List<int> prev = List<int>.generate(n + 1, (i) => i);
    List<int> curr = List<int>.filled(n + 1, 0);
    for (int i = 1; i <= m; i++) {
      curr[0] = i;
      final int aCode = a.codeUnitAt(i - 1);
      for (int j = 1; j <= n; j++) {
        final int cost = aCode == b.codeUnitAt(j - 1) ? 0 : 1;
        curr[j] = math.min(
          math.min(curr[j - 1] + 1, prev[j] + 1),
          prev[j - 1] + cost,
        );
      }
      final tmp = prev;
      prev = curr;
      curr = tmp;
    }
    return prev[n];
  }
}
