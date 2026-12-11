import 'dart:async';
import 'dart:io' as io;
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';
import 'package:path_provider/path_provider.dart';
import 'pitch_maqam_analyzer.dart';

/// Pure-Dart in-memory synthesizer & player for Tarannum / Nagham guide tones.
/// Produces a warm Nay / vocal-hum harmonic timbre locked to the user's
/// calibrated Qarar (tonic Hz), including true quarter-tone Arab Maqam intervals.
/// Works offline across Android, iOS, Windows, and Web PWA.
class MaqamToneSynthesizer {
  MaqamToneSynthesizer._();
  static final MaqamToneSynthesizer instance = MaqamToneSynthesizer._();

  static const int sampleRate = 22050;

  final ValueNotifier<bool> isPlayingNotifier = ValueNotifier<bool>(false);
  final ValueNotifier<double> playbackProgressNotifier =
      ValueNotifier<double>(0.0);
  final ValueNotifier<String?> activeAssetIdNotifier =
      ValueNotifier<String?>(null);
  final ValueNotifier<bool> activeAssetLoopingNotifier =
      ValueNotifier<bool>(false);
  final ValueNotifier<Duration> playbackPositionNotifier =
      ValueNotifier<Duration>(Duration.zero);
  final ValueNotifier<Duration> playbackDurationNotifier =
      ValueNotifier<Duration>(Duration.zero);
  final ValueNotifier<double?> loopStartFracNotifier =
      ValueNotifier<double?>(null);
  final ValueNotifier<double?> loopEndFracNotifier =
      ValueNotifier<double?>(null);
  DateTime? _lastAbSeekAt;

  AudioPlayer? _player;
  AudioPlayer? _clickPlayer;
  String? _accClickPath;
  String? _tickClickPath;
  StreamSubscription<PlayerState>? _stateSub;
  StreamSubscription<Duration>? _posSub;
  Timer? _progressTicker;
  String? _lastTempPath;
  int _sessionId = 0;
  VoidCallback? _onCompletedCallback;

  bool get isPlaying => isPlayingNotifier.value;

  /// Synthesizes a smooth phase-continuous glissando WAV for any [curveSemitones]
  /// anchored at [tonicHz], lasting [durationSeconds] (scaled by [speed]).
  static Uint8List synthesizeCurveWav({
    required List<double> curveSemitones,
    required double tonicHz,
    required double durationSeconds,
    double speed = 1.0,
    double volume = 0.72,
  }) {
    final safeCurve =
        curveSemitones.isEmpty ? const [0.0, 0.0] : curveSemitones;
    final double clampedTonic = tonicHz.clamp(75.0, 420.0);
    final double effectiveDur =
        (durationSeconds / speed.clamp(0.5, 2.0)).clamp(0.8, 18.0);
    final int totalSamples = math.max(1, (effectiveDur * sampleRate).round());
    final pcm = Int16List(totalSamples);

    final int fadeInSamples = math.min(totalSamples ~/ 6, (sampleRate * 0.04).round());
    final int fadeOutSamples =
        math.min(totalSamples ~/ 5, (sampleRate * 0.08).round());

    double phase = 0.0;
    const double vibratoHz = 5.4;

    for (int i = 0; i < totalSamples; i++) {
      final double normPos =
          totalSamples <= 1 ? 0.0 : i / (totalSamples - 1);
      final double freqSt = _sampleLinear(safeCurve, normPos);

      // Gentle expressive vibrato swells subtly after initial attack
      final double tSec = i / sampleRate;
      final double vibDepthSt = (normPos > 0.12 && normPos < 0.92) ? 0.11 : 0.03;
      final double vibSt =
          math.sin(2.0 * math.pi * vibratoHz * tSec) * vibDepthSt;

      final double instantHz =
          clampedTonic * math.pow(2.0, (freqSt + vibSt) / 12.0);
      phase += (2.0 * math.pi * instantHz) / sampleRate;
      if (phase > 2.0 * math.pi * 1000) {
        phase -= 2.0 * math.pi * 1000;
      }

      // Warm Nay / Hum overtone spectrum (exponentially rolled off highs)
      double sample = math.sin(phase) * 0.64 +
          math.sin(phase * 2.0) * 0.22 +
          math.sin(phase * 3.0) * 0.09 +
          math.sin(phase * 4.0) * 0.03;

      // Envelope shaping
      double env = 1.0;
      if (i < fadeInSamples && fadeInSamples > 0) {
        env = i / fadeInSamples;
      } else if (i >= totalSamples - fadeOutSamples && fadeOutSamples > 0) {
        env = (totalSamples - 1 - i) / fadeOutSamples;
      }

      final int val = (sample * env * volume * 32767.0).round().clamp(-32767, 32767);
      pcm[i] = val;
    }

    return encodeWavMono16(pcm, sampleRate: sampleRate);
  }

  static void _renderHarmonicNote({
    required Int16List pcm,
    required int baseOffset,
    required int toneSamples,
    required double hz,
    required double volume,
    int atkSamples = 550,
    int relSamples = 1200,
  }) {
    final int atk = atkSamples.clamp(1, math.max(1, toneSamples ~/ 3));
    final int rel = relSamples.clamp(1, math.max(1, toneSamples ~/ 2));
    double phase = 0.0;

    for (int i = 0; i < toneSamples; i++) {
      phase += (2.0 * math.pi * hz) / sampleRate;
      final double s = math.sin(phase) * 0.65 +
          math.sin(phase * 2.0) * 0.22 +
          math.sin(phase * 3.0) * 0.08;
      double env = 1.0;
      if (i < atk) {
        env = i / atk;
      } else if (i >= toneSamples - rel) {
        env = (toneSamples - 1 - i) / rel;
      }
      pcm[baseOffset + i] =
          (s * env * volume * 32767.0).round().clamp(-32767, 32767);
    }
  }

  /// Synthesizes a single pure microtonal note (for tappable Scale Notes & Tuner reference).
  static Uint8List synthesizeSingleNoteWav({
    required double semitone,
    required double tonicHz,
    double durationSec = 0.68,
    double volume = 0.78,
  }) {
    final int totalSamples =
        ((durationSec.clamp(0.25, 2.5)) * sampleRate).round();
    final pcm = Int16List(totalSamples);
    final double hz =
        tonicHz.clamp(65.0, 520.0) * math.pow(2.0, semitone / 12.0);
    _renderHarmonicNote(
      pcm: pcm,
      baseOffset: 0,
      toneSamples: totalSamples,
      hz: hz,
      volume: volume,
    );
    return encodeWavMono16(pcm, sampleRate: sampleRate);
  }

  /// Synthesizes a crisp 36ms studio woodblock metronome click WAV.
  static Uint8List synthesizeMetronomeClickWav({bool accent = false}) {
    const double durSec = 0.036;
    final int totalSamples = (durSec * sampleRate).round();
    final pcm = Int16List(totalSamples);
    final double freqHz = accent ? 1320.0 : 880.0;
    final double vol = accent ? 0.85 : 0.65;
    double phase = 0.0;

    for (int i = 0; i < totalSamples; i++) {
      final double t = i / sampleRate;
      phase += (2.0 * math.pi * freqHz) / sampleRate;
      final double env = math.exp(-t * 95.0);
      final double s = math.sin(phase) * 0.78 + math.sin(phase * 1.98) * 0.22;
      pcm[i] = (s * env * vol * 32767.0).round().clamp(-32767, 32767);
    }
    return encodeWavMono16(pcm, sampleRate: sampleRate);
  }

  /// Synthesizes a clean ascending-descending microtonal Sullam (scale ladder)
  /// with crisp inter-note articulation so every quarter-tone degree is audible.
  static Uint8List synthesizeScaleStepsWav({
    required List<double> degreesSemitones,
    required double tonicHz,
    double noteDurationSec = 0.42,
    double speed = 1.0,
    double volume = 0.72,
  }) {
    final base = degreesSemitones.isEmpty
        ? const [0.0, 2.0, 3.0, 5.0, 7.0]
        : degreesSemitones;
    final sequence = <double>[
      ...base,
      ...base.reversed.skip(1),
    ];
    final double noteSec =
        (noteDurationSec / speed.clamp(0.45, 2.0)).clamp(0.20, 1.05);
    final int noteSamples = (noteSec * sampleRate).round();
    final int gapSamples = (noteSamples * 0.14).round();
    final int toneSamples = math.max(128, noteSamples - gapSamples);
    final int totalSamples = sequence.length * noteSamples;
    final pcm = Int16List(totalSamples);

    for (int n = 0; n < sequence.length; n++) {
      final double hz =
          tonicHz.clamp(65.0, 520.0) * math.pow(2.0, sequence[n] / 12.0);
      _renderHarmonicNote(
        pcm: pcm,
        baseOffset: n * noteSamples,
        toneSamples: toneSamples,
        hz: hz,
        volume: volume,
      );
    }

    return encodeWavMono16(pcm, sampleRate: sampleRate);
  }

  static double _sampleLinear(List<double> curve, double t) {
    if (curve.length == 1) return curve.first;
    final pos = t.clamp(0.0, 1.0) * (curve.length - 1);
    final idx = pos.floor().clamp(0, curve.length - 2);
    final frac = pos - idx;
    return curve[idx] * (1.0 - frac) + curve[idx + 1] * frac;
  }

  /// Builds WAV bytes for either a phrase curve or Sullam scale exercise.
  static Uint8List buildWavForPreset(
    MaqamPhrasePreset preset, {
    required double tonicHz,
    double speed = 1.0,
    bool asScaleSteps = false,
  }) {
    if (asScaleSteps) {
      final degrees =
          PitchMaqamAnalyzer.maqamScaleDegrees[preset.maqam] ??
              const [0.0, 2.0, 3.0, 5.0, 7.0];
      return synthesizeScaleStepsWav(
        degreesSemitones: degrees,
        tonicHz: tonicHz,
        speed: speed,
      );
    }
    return synthesizeCurveWav(
      curveSemitones: preset.curveSemitones,
      tonicHz: tonicHz,
      durationSeconds: preset.durationSeconds,
      speed: speed,
    );
  }

  Future<void> _playWavBytes(
    Uint8List wavBytes, {
    required int mySession,
    double volume = 0.9,
    double speed = 1.0,
  }) async {
    final player = await _ensurePlayer();
    if (mySession != _sessionId) return;

    final double expectedDurMs = _wavDurationMs(wavBytes) / speed.clamp(0.45, 2.0);
    playbackProgressNotifier.value = 0.0;
    isPlayingNotifier.value = true;

    if (kIsWeb) {
      await player.setAudioSource(_InMemoryWavSource(wavBytes));
    } else {
      final dir = await getTemporaryDirectory();
      if (mySession != _sessionId) return;
      final path = '${dir.path}/nagham_guide_${mySession % 4}.wav';
      _lastTempPath = path;
      await io.File(path).writeAsBytes(wavBytes, flush: true);
      if (mySession != _sessionId) return;
      await player.setFilePath(path);
    }

    if (mySession != _sessionId) return;
    await player.setSpeed(speed.clamp(0.45, 2.0));
    _startProgressTicker(mySession, expectedDurMs);
    await player.setVolume(volume);
    await player.play();
  }

  /// Plays any encoded WAV audio bytes (such as saved vocal takes or uploaded references)
  /// while driving [playbackProgressNotifier] 0 -> 1 cleanly.
  Future<void> playWavBytes(
    Uint8List wavBytes, {
    double speed = 1.0,
    double volume = 0.95,
    VoidCallback? onCompleted,
  }) async {
    await stop();
    final int mySession = ++_sessionId;
    _onCompletedCallback = onCompleted;
    try {
      await _playWavBytes(
        wavBytes,
        mySession: mySession,
        volume: volume,
        speed: speed,
      );
    } catch (e) {
      debugPrint('[MaqamToneSynthesizer] playWavBytes error: $e');
      if (mySession == _sessionId) {
        await stop();
      }
    }
  }

  /// Plays one crisp Maqam scale degree note on tap (used by interactive Scale Notes strip & Tuner).
  Future<void> playSingleNote({
    required double semitone,
    required double tonicHz,
    double durationSec = 0.68,
    VoidCallback? onCompleted,
  }) async {
    await stop();
    final int mySession = ++_sessionId;
    _onCompletedCallback = onCompleted;
    try {
      final wavBytes = synthesizeSingleNoteWav(
        semitone: semitone,
        tonicHz: tonicHz,
        durationSec: durationSec,
      );
      await _playWavBytes(wavBytes, mySession: mySession);
    } catch (e) {
      debugPrint('[MaqamToneSynthesizer] playSingleNote error: $e');
      if (mySession == _sessionId) {
        await stop();
      }
    }
  }

  /// Plays synthesized guide tone in memory and animates [playbackProgressNotifier] 0 -> 1.
  Future<void> playCurve({
    required List<double> curveSemitones,
    required double tonicHz,
    required double durationSeconds,
    double speed = 1.0,
    bool asScaleSteps = false,
    TilawahMaqam? scaleMaqam,
    VoidCallback? onCompleted,
  }) async {
    await stop();
    final int mySession = ++_sessionId;
    _onCompletedCallback = onCompleted;

    try {
      final Uint8List wavBytes = asScaleSteps && scaleMaqam != null
          ? synthesizeScaleStepsWav(
              degreesSemitones:
                  PitchMaqamAnalyzer.maqamScaleDegrees[scaleMaqam] ??
                      const [0.0, 2.0, 3.0, 5.0, 7.0],
              tonicHz: tonicHz,
              speed: speed,
            )
          : synthesizeCurveWav(
              curveSemitones: curveSemitones,
              tonicHz: tonicHz,
              durationSeconds: durationSeconds,
              speed: speed,
            );

      await _playWavBytes(wavBytes, mySession: mySession);
    } catch (e) {
      debugPrint('[MaqamToneSynthesizer] playCurve error: $e');
      if (mySession == _sessionId) {
        await stop();
      }
    }
  }

  Future<void> playPreset(
    MaqamPhrasePreset preset, {
    required double tonicHz,
    double speed = 1.0,
    bool asScaleSteps = false,
    VoidCallback? onCompleted,
  }) {
    return playCurve(
      curveSemitones: preset.curveSemitones,
      tonicHz: tonicHz,
      durationSeconds: preset.durationSeconds,
      speed: speed,
      asScaleSteps: asScaleSteps,
      scaleMaqam: preset.maqam,
      onCompleted: onCompleted,
    );
  }

  /// Plays a bundled offline MP3/audio asset (e.g. Maqam-478 reference clip)
  /// with live progress, speed adjustment, and optional single-clip loop.
  Future<void> playAsset(
    String assetPath, {
    required String clipId,
    double speed = 1.0,
    double volume = 0.95,
    bool loop = false,
    VoidCallback? onCompleted,
  }) async {
    final prevClip = activeAssetIdNotifier.value;
    if (prevClip != null && prevClip != clipId) {
      clearAbLoop();
    }
    await stop();
    final int mySession = ++_sessionId;
    _onCompletedCallback = onCompleted;
    activeAssetIdNotifier.value = clipId;
    activeAssetLoopingNotifier.value = loop;

    try {
      final player = await _ensurePlayer();
      if (mySession != _sessionId) return;

      await player.setLoopMode(loop ? LoopMode.one : LoopMode.off);
      final dur = await player.setAsset(assetPath);
      if (mySession != _sessionId) return;

      playbackDurationNotifier.value = dur ?? Duration.zero;
      playbackPositionNotifier.value = Duration.zero;
      playbackProgressNotifier.value = 0.0;
      isPlayingNotifier.value = true;

      await player.setSpeed(speed.clamp(0.45, 2.0));
      await player.setVolume(volume);
      _startProgressTicker(
        mySession,
        (dur?.inMilliseconds ?? 10000).toDouble(),
      );
      await player.play();
    } catch (e) {
      debugPrint('[MaqamToneSynthesizer] playAsset error: $e');
      if (mySession == _sessionId) {
        await stop();
      }
    }
  }

  /// Plays an external audio file path or streaming CDN URL (e.g. Paket Ekstra 478 clips)
  /// with live progress, speed (0.45x-2.0x), volume, and A-B loop support.
  Future<void> playFileOrUrl(
    String source, {
    required String clipId,
    required bool isLocalFile,
    double speed = 1.0,
    double volume = 0.95,
    bool loop = false,
    VoidCallback? onCompleted,
  }) async {
    final prevClip = activeAssetIdNotifier.value;
    if (prevClip != null && prevClip != clipId) {
      clearAbLoop();
    }
    await stop();
    final int mySession = ++_sessionId;
    _onCompletedCallback = onCompleted;
    activeAssetIdNotifier.value = clipId;
    activeAssetLoopingNotifier.value = loop;

    try {
      final player = await _ensurePlayer();
      if (mySession != _sessionId) return;

      await player.setLoopMode(loop ? LoopMode.one : LoopMode.off);
      final dur = isLocalFile
          ? await player.setFilePath(source)
          : await player.setUrl(source);
      if (mySession != _sessionId) return;

      playbackDurationNotifier.value = dur ?? Duration.zero;
      playbackPositionNotifier.value = Duration.zero;
      playbackProgressNotifier.value = 0.0;
      isPlayingNotifier.value = true;

      await player.setSpeed(speed.clamp(0.45, 2.0));
      await player.setVolume(volume);
      _startProgressTicker(
        mySession,
        (dur?.inMilliseconds ?? 15000).toDouble(),
      );
      await player.play();
    } catch (e) {
      debugPrint('[MaqamToneSynthesizer] playFileOrUrl error: $e');
      if (mySession == _sessionId) {
        await stop();
      }
    }
  }

  /// Plays a crisp studio metronome click asynchronously without interrupting the main track.
  Future<void> playMetronomeClick({bool accent = false}) async {
    try {
      final p = _clickPlayer ??= AudioPlayer(
        handleInterruptions: false,
        handleAudioSessionActivation: false,
        androidApplyAudioAttributes: false,
      );
      if (kIsWeb) {
        await p.setAudioSource(
          _InMemoryWavSource(synthesizeMetronomeClickWav(accent: accent)),
        );
      } else {
        String? path = accent ? _accClickPath : _tickClickPath;
        if (path == null) {
          final dir = await getTemporaryDirectory();
          path = '${dir.path}/ngabar_click_${accent ? "acc" : "tick"}.wav';
          await io.File(path).writeAsBytes(
            synthesizeMetronomeClickWav(accent: accent),
            flush: true,
          );
          if (accent) {
            _accClickPath = path;
          } else {
            _tickClickPath = path;
          }
        }
        await p.setFilePath(path);
      }
      await p.seek(Duration.zero);
      await p.play();
    } catch (_) {}
  }

  /// Updates playback speed dynamically while a clip is playing.
  Future<void> setSpeed(double speed) async {
    final p = _player;
    if (p == null || !isPlayingNotifier.value) return;
    try {
      await p.setSpeed(speed.clamp(0.45, 2.0));
    } catch (_) {}
  }

  /// Updates playback volume dynamically cleanly within `[0.0..1.0]`.
  Future<void> setVolume(double volume) async {
    final p = _player;
    if (p == null) return;
    try {
      await p.setVolume(volume.clamp(0.0, 1.0));
    } catch (_) {}
  }

  bool get hasActiveAbLoop {
    final a = loopStartFracNotifier.value;
    final b = loopEndFracNotifier.value;
    return a != null && b != null && b > a + 0.02;
  }

  /// Sets A–B sub-phrase loop boundaries in normalized `[0.0..1.0]` fractions.
  void setAbLoopRange({double? startFrac, double? endFrac}) {
    loopStartFracNotifier.value = startFrac?.clamp(0.0, 0.98);
    loopEndFracNotifier.value = endFrac?.clamp(0.02, 1.0);
  }

  /// Clears any active A–B sub-phrase loop markers.
  void clearAbLoop() {
    loopStartFracNotifier.value = null;
    loopEndFracNotifier.value = null;
  }

  void _maybeLoopAbRange(int posMs, int totalMs) {
    final a = loopStartFracNotifier.value;
    final b = loopEndFracNotifier.value;
    if (a == null || b == null || b <= a + 0.02 || totalMs <= 0) return;
    if (posMs / totalMs >= b) {
      final now = DateTime.now();
      if (_lastAbSeekAt != null &&
          now.difference(_lastAbSeekAt!).inMilliseconds < 180) {
        return;
      }
      _lastAbSeekAt = now;
      unawaited(seekFraction(a));
    }
  }

  /// Seeks to [fraction] in [0.0..1.0] of the currently loaded audio asset.
  Future<void> seekFraction(double fraction) async {
    final p = _player;
    if (p == null) return;
    final durMs = p.duration?.inMilliseconds ??
        playbackDurationNotifier.value.inMilliseconds;
    if (durMs <= 0) return;
    final clamped = fraction.clamp(0.0, 1.0);
    final target = Duration(milliseconds: (durMs * clamped).round());
    playbackProgressNotifier.value = clamped;
    playbackPositionNotifier.value = target;
    try {
      await p.seek(target);
    } catch (_) {}
  }

  void _startProgressTicker(int session, double expectedDurMs) {
    _progressTicker?.cancel();
    final sw = Stopwatch()..start();
    _progressTicker = Timer.periodic(const Duration(milliseconds: 28), (t) {
      if (session != _sessionId || !isPlayingNotifier.value) {
        t.cancel();
        return;
      }
      final posMs = _player?.position.inMilliseconds ?? sw.elapsedMilliseconds;
      final totalMs =
          (_player?.duration?.inMilliseconds ?? expectedDurMs.round())
              .clamp(200, 180000);
      playbackProgressNotifier.value = (posMs / totalMs).clamp(0.0, 1.0);
      _maybeLoopAbRange(posMs, totalMs);
    });
  }

  Future<AudioPlayer> _ensurePlayer() async {
    if (_player != null) return _player!;
    // KeepAudioSession untouched so Maglis WebRTC and mic streams stay intact
    final p = AudioPlayer(
      handleInterruptions: false,
      handleAudioSessionActivation: false,
      androidApplyAudioAttributes: false,
    );
    _player = p;

    _stateSub = p.playerStateStream.listen((state) {
      if (state.processingState == ProcessingState.completed) {
        final cb = _onCompletedCallback;
        _onCompletedCallback = null;
        _progressTicker?.cancel();
        playbackProgressNotifier.value = 1.0;
        isPlayingNotifier.value = false;
        activeAssetIdNotifier.value = null;
        activeAssetLoopingNotifier.value = false;
        cb?.call();
      }
    });

    _posSub = p.positionStream.listen((pos) {
      if (!isPlayingNotifier.value) return;
      playbackPositionNotifier.value = pos;
      final playerDur = p.duration;
      if (playerDur != null) {
        playbackDurationNotifier.value = playerDur;
      }
      final durMs = playerDur?.inMilliseconds ?? 0;
      if (durMs > 0) {
        playbackProgressNotifier.value =
            (pos.inMilliseconds / durMs).clamp(0.0, 1.0);
        _maybeLoopAbRange(pos.inMilliseconds, durMs);
      }
    });
    return p;
  }

  Future<void> stop() async {
    _sessionId++;
    _onCompletedCallback = null;
    _progressTicker?.cancel();
    _progressTicker = null;
    isPlayingNotifier.value = false;
    playbackProgressNotifier.value = 0.0;
    activeAssetIdNotifier.value = null;
    activeAssetLoopingNotifier.value = false;
    playbackPositionNotifier.value = Duration.zero;
    playbackDurationNotifier.value = Duration.zero;
    try {
      await _player?.setLoopMode(LoopMode.off);
    } catch (_) {}
    try {
      await _player?.stop();
    } catch (_) {}
  }

  Future<void> dispose() async {
    await stop();
    await _stateSub?.cancel();
    await _posSub?.cancel();
    await _player?.dispose();
    _player = null;
    try {
      await _clickPlayer?.dispose();
    } catch (_) {}
    _clickPlayer = null;
    if (!kIsWeb && _lastTempPath != null) {
      unawaited(
        io.File(_lastTempPath!)
            .delete()
            .catchError((_) => io.File(_lastTempPath!)),
      );
    }
  }

  static double _wavDurationMs(Uint8List wavBytes) {
    if (wavBytes.length >= 44) {
      final bd = ByteData.sublistView(wavBytes);
      final byteRate = bd.getUint32(28, Endian.little);
      if (byteRate > 0) {
        final dataBytes = math.max(0, wavBytes.length - 44);
        return (dataBytes / byteRate) * 1000.0;
      }
    }
    final pcmBytes = math.max(0, wavBytes.length - 44);
    final samples = pcmBytes ~/ 2;
    return (samples / sampleRate) * 1000.0;
  }

  /// Standard 44-byte RIFF/WAVE PCM 16-bit mono header encoder.
  static Uint8List encodeWavMono16(
    Int16List pcmData, {
    int sampleRate = sampleRate,
  }) {
    const int numChannels = 1;
    const int bitsPerSample = 16;
    const int blockAlign = numChannels * (bitsPerSample ~/ 8);
    final int byteRate = sampleRate * blockAlign;
    final int dataSize = pcmData.lengthInBytes;
    final int chunkSize = 36 + dataSize;

    final ByteData header = ByteData(44);
    header.setUint8(0, 0x52); // R
    header.setUint8(1, 0x49); // I
    header.setUint8(2, 0x46); // F
    header.setUint8(3, 0x46); // F
    header.setUint32(4, chunkSize, Endian.little);
    header.setUint8(8, 0x57); // W
    header.setUint8(9, 0x41); // A
    header.setUint8(10, 0x56); // V
    header.setUint8(11, 0x45); // E
    header.setUint8(12, 0x66); // f
    header.setUint8(13, 0x6D); // m
    header.setUint8(14, 0x74); // t
    header.setUint8(15, 0x20); // ' '
    header.setUint32(16, 16, Endian.little);
    header.setUint16(20, 1, Endian.little);
    header.setUint16(22, numChannels, Endian.little);
    header.setUint32(24, sampleRate, Endian.little);
    header.setUint32(28, byteRate, Endian.little);
    header.setUint16(32, blockAlign, Endian.little);
    header.setUint16(34, bitsPerSample, Endian.little);
    header.setUint8(36, 0x64); // d
    header.setUint8(37, 0x61); // a
    header.setUint8(38, 0x74); // t
    header.setUint8(39, 0x61); // a
    header.setUint32(40, dataSize, Endian.little);

    final out = Uint8List(44 + dataSize);
    out.setRange(0, 44, header.buffer.asUint8List());
    out.setRange(44, 44 + dataSize, pcmData.buffer.asUint8List());
    return out;
  }
}

class _InMemoryWavSource extends StreamAudioSource {
  final Uint8List _buffer;
  _InMemoryWavSource(this._buffer) : super(tag: 'nagham_synth');

  @override
  Future<StreamAudioResponse> request([int? start, int? end]) async {
    start ??= 0;
    end ??= _buffer.length;
    return StreamAudioResponse(
      sourceLength: _buffer.length,
      contentLength: end - start,
      offset: start,
      stream: Stream.value(_buffer.sublist(start, end)),
      contentType: 'audio/wav',
    );
  }
}
