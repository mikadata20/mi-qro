import 'dart:async';
import 'dart:convert';
import 'dart:io' as io;
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:just_audio/just_audio.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'maqam_tone_synthesizer.dart';

/// Pure PCM WAV celebration sound effects for Guided Memorization Studio.
///
/// Synthesizes gentle, warm kalimba/crystal chimes entirely in memory (0 KB extra assets,
/// works offline on Android, iOS, Web, and Windows):
/// - [playWordPop]: Brief 110ms ascending pentatonic "ting" per matched word (combo feel!).
/// - [playAyahCompleteChime]: Warm 4-note ascending chime when an ayah hits 100%.
/// - [playBlockTriumphFanfare]: Radiant 3-tier golden bell fanfare on passing Results screen.
///
/// Respects user's mute toggle ([sfxEnabledNotifier]) for quiet mosque/class environments.
class HafizCelebrationSound {
  HafizCelebrationSound._();
  static final HafizCelebrationSound instance = HafizCelebrationSound._();

  static const String _prefSfxKey = 'hafiz_celebration_sfx_enabled_v1';
  static const int _sampleRate = 22050;

  final ValueNotifier<bool> sfxEnabledNotifier = ValueNotifier<bool>(true);

  bool _loadedPref = false;
  AudioPlayer? _wordPlayer;
  AudioPlayer? _chimePlayer;

  // Cached synthesized WAV bytes (computed lazily once)
  final Map<int, Uint8List> _wordPopWavs = {};
  Uint8List? _ayahChimeWav;
  Uint8List? _triumphFanfareWav;
  Uint8List? _wrongDongDongWav;

  // Pentatonic ascending notes (Hz): C5, D5, E5, G5, A5, C6
  static const List<double> _pentatonicHz = [
    523.25,
    587.33,
    659.25,
    783.99,
    880.00,
    1046.50,
  ];

  bool get isEnabled => sfxEnabledNotifier.value;

  Future<void> ensureLoaded() async {
    if (_loadedPref) return;
    _loadedPref = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      sfxEnabledNotifier.value = prefs.getBool(_prefSfxKey) ?? true;
    } catch (_) {}
  }

  Future<void> toggleSfx() async {
    await ensureLoaded();
    final next = !sfxEnabledNotifier.value;
    sfxEnabledNotifier.value = next;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_prefSfxKey, next);
    } catch (_) {}
    if (next) {
      unawaited(playWordPop(comboIndex: 2));
    }
  }

  /// Soft 110ms pentatonic crystal pop for each newly matched Arabic word.
  /// Low volume (0.36) and ultra-short decay so it never disrupts Sherpa-ONNX ASR.
  Future<void> playWordPop({int comboIndex = 0}) async {
    await ensureLoaded();
    if (!sfxEnabledNotifier.value) return;
    final idx = comboIndex.abs() % _pentatonicHz.length;
    final wav = _wordPopWavs.putIfAbsent(
      idx,
      () => _synthesizeSoftBellNote(
        freqHz: _pentatonicHz[idx],
        durationSec: 0.115,
        amplitude: 0.42,
      ),
    );
    await _playWithPlayer(
      isWord: true,
      wavBytes: wav,
      cacheName: 'hafiz_word_pop_$idx.wav',
      volume: 0.38,
    );
  }

  /// Warm 4-note ascending chime (`C5 -> E5 -> G5 -> C6`) when an entire ayah is mastered.
  Future<void> playAyahCompleteChime() async {
    await ensureLoaded();
    if (!sfxEnabledNotifier.value) return;
    _ayahChimeWav ??= _synthesizeArpeggio(
      notesHz: const [523.25, 659.25, 783.99, 1046.50],
      stepSec: 0.085,
      noteDurSec: 0.28,
      amplitude: 0.55,
    );
    await _playWithPlayer(
      isWord: false,
      wavBytes: _ayahChimeWav!,
      cacheName: 'hafiz_ayah_complete_v1.wav',
      volume: 0.72,
    );
  }

  /// Golden 3-tier triumph fanfare when a block / exam passes (`>= 70%`).
  Future<void> playBlockTriumphFanfare() async {
    await ensureLoaded();
    if (!sfxEnabledNotifier.value) return;
    _triumphFanfareWav ??= _synthesizeArpeggio(
      notesHz: const [392.00, 523.25, 659.25, 783.99, 1046.50],
      stepSec: 0.105,
      noteDurSec: 0.44,
      amplitude: 0.60,
    );
    await _playWithPlayer(
      isWord: false,
      wavBytes: _triumphFanfareWav!,
      cacheName: 'hafiz_block_triumph_v1.wav',
      volume: 0.78,
    );
  }

  /// Clear, unmistakable 2-tone warning beep when AI detects a recitation mistake.
  /// Never hijacks Android AudioFocus so active microphone tracking stays uninterrupted.
  Future<void> playWrongBeep() async {
    await ensureLoaded();
    if (!sfxEnabledNotifier.value) return;
    _wrongDongDongWav ??= _synthesizeWrongBeep();
    await _playWithPlayer(
      isWord: false,
      wavBytes: _wrongDongDongWav!,
      cacheName: 'hafiz_wrong_beep_v2.wav',
      volume: 0.88,
      fallbackAlert: true,
    );
  }

  /// Alias retained for existing call sites — plays the crisp mistake warning beep.
  Future<void> playWrongDongDong() => playWrongBeep();

  AudioPlayer _createNonInterruptingPlayer() {
    return AudioPlayer(
      handleInterruptions: false,
      handleAudioSessionActivation: false,
      androidApplyAudioAttributes: false,
    );
  }

  Future<void> _playWithPlayer({
    required bool isWord,
    required Uint8List wavBytes,
    required String cacheName,
    required double volume,
    bool fallbackAlert = false,
  }) async {
    try {
      AudioPlayer player;
      if (isWord) {
        _wordPlayer ??= _createNonInterruptingPlayer();
        player = _wordPlayer!;
      } else {
        _chimePlayer ??= _createNonInterruptingPlayer();
        player = _chimePlayer!;
      }
      await player.stop();
      if (kIsWeb) {
        final uri = 'data:audio/wav;base64,${base64Encode(wavBytes)}';
        await player.setUrl(uri);
      } else {
        final dir = await getTemporaryDirectory();
        final file = io.File('${dir.path}${io.Platform.pathSeparator}$cacheName');
        if (!await file.exists()) {
          await file.writeAsBytes(wavBytes, flush: true);
        }
        await player.setFilePath(file.path);
      }
      await player.setVolume(volume.clamp(0.0, 1.0));
      unawaited(player.play());
    } catch (e) {
      debugPrint('[HafizCelebrationSound] play error: $e');
      if (fallbackAlert) {
        try {
          await SystemSound.play(SystemSoundType.alert);
        } catch (_) {}
      }
    }
  }

  /// Synthesizes a single soft kalimba/crystal bell note with warm 2nd harmonic & smooth attack/decay.
  static Uint8List _synthesizeSoftBellNote({
    required double freqHz,
    required double durationSec,
    required double amplitude,
  }) {
    final totalSamples = math.max(1, (durationSec * _sampleRate).round());
    final pcm = Int16List(totalSamples);
    final attackSamples = math.max(1, (0.008 * _sampleRate).round());
    for (int i = 0; i < totalSamples; i++) {
      final t = i / _sampleRate;
      final envAttack = i < attackSamples ? (i / attackSamples) : 1.0;
      final envDecay = math.exp(-t * 22.0);
      final fundamental = math.sin(2.0 * math.pi * freqHz * t);
      final harmonic2 = 0.28 * math.sin(2.0 * math.pi * freqHz * 2.0 * t);
      final harmonic3 = 0.08 * math.sin(2.0 * math.pi * freqHz * 3.0 * t);
      final sample =
          amplitude * envAttack * envDecay * (fundamental + harmonic2 + harmonic3);
      pcm[i] = (sample * 32767.0).round().clamp(-32767, 32767);
    }
    return MaqamToneSynthesizer.encodeWavMono16(pcm, sampleRate: _sampleRate);
  }

  /// Synthesizes a warm overlapping ascending bell arpeggio with gentle shimmer tail.
  static Uint8List _synthesizeArpeggio({
    required List<double> notesHz,
    required double stepSec,
    required double noteDurSec,
    required double amplitude,
  }) {
    final totalDur = (notesHz.length - 1) * stepSec + noteDurSec + 0.06;
    final totalSamples = math.max(1, (totalDur * _sampleRate).round());
    final mix = Float64List(totalSamples);
    final attackSamples = math.max(1, (0.010 * _sampleRate).round());

    for (int n = 0; n < notesHz.length; n++) {
      final freq = notesHz[n];
      final startIdx = (n * stepSec * _sampleRate).round();
      final noteSamples = (noteDurSec * _sampleRate).round();
      final isLast = n == notesHz.length - 1;
      final decayRate = isLast ? 5.2 : 9.5;
      final noteGain = isLast ? 1.0 : 0.72;

      for (int i = 0; i < noteSamples; i++) {
        final outIdx = startIdx + i;
        if (outIdx >= totalSamples) break;
        final t = i / _sampleRate;
        final envA = i < attackSamples ? (i / attackSamples) : 1.0;
        final envD = math.exp(-t * decayRate);
        final wave = math.sin(2.0 * math.pi * freq * t) +
            0.25 * math.sin(2.0 * math.pi * freq * 2.0 * t) +
            0.09 * math.sin(2.0 * math.pi * freq * 3.0 * t);
        mix[outIdx] += amplitude * noteGain * envA * envD * wave;
      }
    }

    final pcm = Int16List(totalSamples);
    for (int i = 0; i < totalSamples; i++) {
      // Soft tanh saturation to guarantee zero clipping
      final v = mix[i].clamp(-0.98, 0.98);
      pcm[i] = (v * 32767.0).round().clamp(-32767, 32767);
    }
    return MaqamToneSynthesizer.encodeWavMono16(pcm, sampleRate: _sampleRate);
  }

  /// Synthesizes a crisp, unmistakable 2-pulse descending warning beep (780Hz -> 440Hz).
  static Uint8List _synthesizeWrongBeep() {
    const double stepSec = 0.125;
    const double pulseDur = 0.115;
    const List<double> freqs = [784.0, 440.0];
    final totalSamples = ((stepSec + pulseDur + 0.04) * _sampleRate).round();
    final mix = Float64List(totalSamples);
    final attackSamples = math.max(1, (0.005 * _sampleRate).round());
    final releaseSamples = math.max(1, (0.018 * _sampleRate).round());

    for (int p = 0; p < freqs.length; p++) {
      final startIdx = (p * stepSec * _sampleRate).round();
      final pulseSamples = (pulseDur * _sampleRate).round();
      final freq = freqs[p];
      for (int i = 0; i < pulseSamples; i++) {
        final outIdx = startIdx + i;
        if (outIdx >= totalSamples) break;
        final t = i / _sampleRate;
        final envA = i < attackSamples ? (i / attackSamples) : 1.0;
        final rem = pulseSamples - 1 - i;
        final envR = rem < releaseSamples ? (rem / releaseSamples) : 1.0;
        // Clean electronic beep with gentle 2nd/3rd harmonic for phone speaker clarity
        final wave = 0.72 * math.sin(2.0 * math.pi * freq * t) +
            0.20 * math.sin(2.0 * math.pi * freq * 2.0 * t) +
            0.08 * math.sin(2.0 * math.pi * freq * 3.0 * t);
        mix[outIdx] += 0.78 * envA * envR * wave;
      }
    }

    final pcm = Int16List(totalSamples);
    for (int i = 0; i < totalSamples; i++) {
      final v = mix[i].clamp(-0.98, 0.98);
      pcm[i] = (v * 32767.0).round().clamp(-32767, 32767);
    }
    return MaqamToneSynthesizer.encodeWavMono16(pcm, sampleRate: _sampleRate);
  }
}
