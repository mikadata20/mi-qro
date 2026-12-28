import 'dart:async';
import 'dart:io' as io;
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:just_audio/just_audio.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../iqro/iqro_audio_service.dart';
import 'maqam_tone_synthesizer.dart';

/// Synthesized offline wooden-bead Tasbih + Spoken Dhikr Voice engine.
///
/// Features:
/// - **Spoken Dhikr Voice ("Lafadz Dzikir")**: speaks *Subhanallah*,
///   *Alhamdulillah*, *Allahu Akbar*, *Astaghfirullahal 'Azhim*, *Laa ilaaha
///   illallah*, etc. via Arabic TTS (`ar-SA`) with automatic Indonesian/Latin
///   TTS fallback (`id-ID`) when a device lacks an Arabic voice pack.
/// - **Authentic wooden Tasbih bead click** on every count (Tap, Bluetooth
///   Remote, or AI Voice Dzikir detection).
/// - **Soft reverse bead knock** on Undo / Previous dzikir.
/// - **Double-bead ascending pip** when advancing via Next Dzikir button /
///   Bluetooth Remote / Auto-Next.
/// - **Warm 2-tone target chime (A5 → D6)** on reaching 33× / 99× / 100×.
/// - Pure 16-bit PCM WAV synthesis (zero external assets, offline Android/iOS/Web).
/// - Uses `handleAudioSessionActivation: false` so it NEVER steals Android
///   audio focus from the live Voice Dzikir microphone.
class TasbihSoundHelper {
  TasbihSoundHelper._();
  static final TasbihSoundHelper instance = TasbihSoundHelper._();

  static const String _prefSoundEnabled = 'sajadah_tasbih_sound_enabled_v1';
  static const String _prefVoiceEnabled = 'sajadah_tasbih_voice_enabled_v1';

  final ValueNotifier<bool> enabledNotifier = ValueNotifier<bool>(true);
  final ValueNotifier<bool> voiceEnabledNotifier = ValueNotifier<bool>(true);

  bool get isEnabled => enabledNotifier.value;
  bool get isVoiceEnabled =>
      enabledNotifier.value && voiceEnabledNotifier.value;

  bool _prefLoaded = false;
  bool _audioInit = false;
  int _speakEpoch = 0;

  // Dual alternating bead players so rapid 33x clicks never clip each other.
  AudioPlayer? _beadPlayerA;
  AudioPlayer? _beadPlayerB;
  bool _useBeadA = true;
  AudioPlayer? _undoPlayer;
  AudioPlayer? _nextPlayer;
  AudioPlayer? _targetPlayer;

  static Uint8List? _beadWav;
  static Uint8List? _undoWav;
  static Uint8List? _nextWav;
  static Uint8List? _targetWav;

  Future<void> ensureLoaded() async {
    if (_prefLoaded) return;
    _prefLoaded = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getBool(_prefSoundEnabled);
      if (saved != null) {
        enabledNotifier.value = saved;
      }
      final savedVoice = prefs.getBool(_prefVoiceEnabled);
      if (savedVoice != null) {
        voiceEnabledNotifier.value = savedVoice;
      }
    } catch (_) {}
  }

  Future<void> setEnabled(bool enabled, {bool playPreview = true}) async {
    enabledNotifier.value = enabled;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_prefSoundEnabled, enabled);
    } catch (_) {}
    if (!enabled) {
      stopSpeaking();
    } else if (playPreview) {
      unawaited(playBeadClick());
    }
  }

  Future<void> setVoiceEnabled(
    bool enabled, {
    String? previewArabic,
    String? previewLatin,
  }) async {
    voiceEnabledNotifier.value = enabled;
    if (enabled && !enabledNotifier.value) {
      enabledNotifier.value = true;
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_prefVoiceEnabled, enabled);
      if (enabled) {
        await prefs.setBool(_prefSoundEnabled, true);
      }
    } catch (_) {}
    if (!enabled) {
      stopSpeaking();
    } else if (previewArabic != null || previewLatin != null) {
      unawaited(speakDzikir(
        arabic: previewArabic ?? '',
        latin: previewLatin ?? '',
        force: true,
      ));
    }
  }

  Future<void> _ensureAudioReady() async {
    if (_audioInit) return;
    _audioInit = true;
    try {
      _beadWav ??= buildWoodBeadClickWav();
      _undoWav ??= buildUndoBeadWav();
      _nextWav ??= buildNextDzikirWav();
      _targetWav ??= buildTargetChimeWav();

      final String? tempPath =
          kIsWeb ? null : (await getTemporaryDirectory()).path;

      _beadPlayerA = await _createPlayer(
        _beadWav!,
        filePath: tempPath != null ? '$tempPath/tasbih_bead_a_v1.wav' : null,
        volume: 0.82,
      );
      _beadPlayerB = await _createPlayer(
        _beadWav!,
        filePath: tempPath != null ? '$tempPath/tasbih_bead_b_v1.wav' : null,
        volume: 0.82,
      );
      _undoPlayer = await _createPlayer(
        _undoWav!,
        filePath: tempPath != null ? '$tempPath/tasbih_undo_v1.wav' : null,
        volume: 0.68,
      );
      _nextPlayer = await _createPlayer(
        _nextWav!,
        filePath: tempPath != null ? '$tempPath/tasbih_next_v1.wav' : null,
        volume: 0.80,
      );
      _targetPlayer = await _createPlayer(
        _targetWav!,
        filePath: tempPath != null ? '$tempPath/tasbih_target_v1.wav' : null,
        volume: 0.90,
      );
    } catch (e) {
      debugPrint('[TasbihSoundHelper] init error: $e');
    }
  }

  Future<AudioPlayer> _createPlayer(
    Uint8List wavBytes, {
    required String? filePath,
    required double volume,
  }) async {
    final player = AudioPlayer(
      handleInterruptions: false,
      handleAudioSessionActivation: false,
      androidApplyAudioAttributes: false,
    );
    if (!kIsWeb && filePath != null) {
      await io.File(filePath).writeAsBytes(wavBytes, flush: true);
      await player.setFilePath(filePath);
    } else {
      await player.setAudioSource(_TasbihMemoryAudioSource(wavBytes));
    }
    await player.setVolume(volume);
    return player;
  }

  /// Plays a crisp warm wooden Tasbih bead knock (+1 count).
  Future<void> playBeadClick({bool force = false}) async {
    if (!force && !enabledNotifier.value) return;
    await _ensureAudioReady();
    final AudioPlayer? player = _useBeadA ? _beadPlayerA : _beadPlayerB;
    _useBeadA = !_useBeadA;
    await _playPlayerOrFallback(
      player,
      wav: _beadWav ?? buildWoodBeadClickWav(),
      volume: 0.82,
      fallback: SystemSoundType.click,
    );
  }

  /// Plays a softer low wooden knock for Undo / Previous dzikir.
  Future<void> playBeadUndo({bool force = false}) async {
    if (!force && !enabledNotifier.value) return;
    await _ensureAudioReady();
    await _playPlayerOrFallback(
      _undoPlayer,
      wav: _undoWav ?? buildUndoBeadWav(),
      volume: 0.68,
      fallback: SystemSoundType.click,
    );
  }

  /// Plays an ascending double-bead pip when switching to the Next dzikir.
  Future<void> playNextDzikir({bool force = false}) async {
    if (!force && !enabledNotifier.value) return;
    await _ensureAudioReady();
    await _playPlayerOrFallback(
      _nextPlayer,
      wav: _nextWav ?? buildNextDzikirWav(),
      volume: 0.80,
      fallback: SystemSoundType.click,
    );
  }

  /// Plays the warm 2-tone ascending target completion chime (33× / 99× / 100×).
  Future<void> playTargetChime({bool force = false}) async {
    if (!force && !enabledNotifier.value) return;
    await _ensureAudioReady();
    await _playPlayerOrFallback(
      _targetPlayer,
      wav: _targetWav ?? buildTargetChimeWav(),
      volume: 0.90,
      fallback: SystemSoundType.alert,
    );
  }

  Future<void> _playPlayerOrFallback(
    AudioPlayer? player, {
    required Uint8List wav,
    required double volume,
    required SystemSoundType fallback,
  }) async {
    try {
      if (player != null) {
        await player.seek(Duration.zero);
        await player.play();
        return;
      }
      await MaqamToneSynthesizer.instance.playWavBytes(wav, volume: volume);
    } catch (_) {
      try {
        await SystemSound.play(fallback);
      } catch (_) {}
    }
  }

  /// Speaks the active dhikr phrase (e.g. Subhanallah, Alhamdulillah, Allahu
  /// Akbar, Astaghfirullahal 'Azhim, Laa ilaaha illallah) when "Suara Lafadz
  /// Dzikir" is enabled.
  ///
  /// Tries native Arabic (`ar-SA`) TTS first for authentic pronunciation, and
  /// automatically falls back to Indonesian/Latin (`id-ID`) TTS when a device
  /// or browser does not have an Arabic TTS voice pack installed.
  Future<bool> speakDzikir({
    required String arabic,
    required String latin,
    bool force = false,
    double rateMultiplier = 1.12,
  }) async {
    if (!force && !isVoiceEnabled) return false;
    final String cleanArabic = arabic.trim();
    final String cleanLatin = _normalizeLatinForIdTts(latin);
    if (cleanArabic.isEmpty && cleanLatin.isEmpty) return false;

    final int epoch = ++_speakEpoch;
    try {
      if (cleanArabic.isNotEmpty) {
        final bool spokeAr = await IqroAudioService.instance.speakTtsPhrase(
          text: cleanArabic,
          lang: 'ar-SA',
          rateMultiplier: rateMultiplier,
          maxWaitMs: 3600,
        );
        if (spokeAr || epoch != _speakEpoch) return spokeAr;
      }
      if (cleanLatin.isNotEmpty && epoch == _speakEpoch) {
        return await IqroAudioService.instance.speakTtsPhrase(
          text: cleanLatin,
          lang: 'id-ID',
          rateMultiplier: (rateMultiplier * 0.96).clamp(0.8, 1.35),
          maxWaitMs: 3600,
        );
      }
    } catch (e) {
      debugPrint('[TasbihSoundHelper] speakDzikir error: $e');
    }
    return false;
  }

  /// Immediately stops any ongoing spoken dhikr utterance.
  void stopSpeaking() {
    _speakEpoch++;
    unawaited(IqroAudioService.instance.stop());
  }

  /// Normalizes Latin dhikr spellings so Indonesian TTS (`id-ID`) pronounces
  /// them naturally and smoothly without awkward apostrophe pauses.
  static String _normalizeLatinForIdTts(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return '';
    return trimmed
        .replaceAll("'", '')
        .replaceAll('’', '')
        .replaceAll('Azhim', 'Azim')
        .replaceAll('azhim', 'azim')
        .replaceAll('Laa ilaaha', 'La ilaha')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  @visibleForTesting
  void resetForTest() {
    enabledNotifier.value = true;
    voiceEnabledNotifier.value = true;
    _prefLoaded = false;
    _speakEpoch++;
  }

  // ── Pure PCM 16-bit Offline Waveform Synthesizers ─────────────────────────

  /// Warm wooden Tasbih bead click (~52ms): woody body + crisp bead strike.
  static Uint8List buildWoodBeadClickWav() {
    const int sr = 16000;
    const int total = 840; // 52.5ms
    final pcm = Int16List(total);
    for (int i = 0; i < total; i++) {
      final double t = i / sr;
      final double frac = i / total;
      // Fast 1.5ms attack + woody exponential decay
      final double attack = i < 24 ? (i / 24.0) : 1.0;
      final double bodyEnv = attack * math.exp(-7.5 * frac);
      final double knockEnv = attack * math.exp(-20.0 * frac);
      final double woodyBody =
          0.58 * math.sin(2 * math.pi * 880.0 * t) +
          0.32 * math.sin(2 * math.pi * 1460.0 * t);
      final double beadKnock =
          0.45 * math.sin(2 * math.pi * 2650.0 * t) +
          0.22 * math.sin(2 * math.pi * 3920.0 * t);
      final double sample = woodyBody * bodyEnv + beadKnock * knockEnv;
      pcm[i] = (sample * 21500).round().clamp(-32767, 32767);
    }
    return MaqamToneSynthesizer.encodeWavMono16(pcm, sampleRate: sr);
  }

  /// Softer lower wooden bead tap (~46ms) for Undo / Prev.
  static Uint8List buildUndoBeadWav() {
    const int sr = 16000;
    const int total = 740; // 46ms
    final pcm = Int16List(total);
    for (int i = 0; i < total; i++) {
      final double t = i / sr;
      final double frac = i / total;
      final double attack = i < 24 ? (i / 24.0) : 1.0;
      final double env = attack * math.exp(-8.5 * frac);
      final double wave =
          0.65 * math.sin(2 * math.pi * 590.0 * t) +
          0.30 * math.sin(2 * math.pi * 1020.0 * t);
      pcm[i] = (wave * env * 18500).round().clamp(-32767, 32767);
    }
    return MaqamToneSynthesizer.encodeWavMono16(pcm, sampleRate: sr);
  }

  /// Crisp ascending double-bead pip (~140ms) for switching to Next Dzikir.
  static Uint8List buildNextDzikirWav() {
    const int sr = 16000;
    const int pip1 = 720; // 45ms
    const int gap = 480; // 30ms
    const int pip2 = 1040; // 65ms
    final int total = pip1 + gap + pip2;
    final pcm = Int16List(total);

    for (int i = 0; i < pip1; i++) {
      final double t = i / sr;
      final double frac = i / pip1;
      final double attack = i < 20 ? (i / 20.0) : 1.0;
      final double env = attack * math.exp(-7.0 * frac);
      final double wave =
          0.62 * math.sin(2 * math.pi * 740.0 * t) +
          0.30 * math.sin(2 * math.pi * 1480.0 * t);
      pcm[i] = (wave * env * 19500).round().clamp(-32767, 32767);
    }
    final int start2 = pip1 + gap;
    for (int i = 0; i < pip2; i++) {
      final double t = i / sr;
      final double frac = i / pip2;
      final double attack = i < 20 ? (i / 20.0) : 1.0;
      final double env = attack * math.exp(-6.2 * frac);
      final double wave =
          0.65 * math.sin(2 * math.pi * 1046.5 * t) +
          0.28 * math.sin(2 * math.pi * 2093.0 * t);
      pcm[start2 + i] = (wave * env * 22500).round().clamp(-32767, 32767);
    }
    return MaqamToneSynthesizer.encodeWavMono16(pcm, sampleRate: sr);
  }

  /// Gentle 2-tone ascending chime (A5 → D6) on reaching target (33× / 99× / 100×).
  static Uint8List buildTargetChimeWav() {
    const int sr = 16000;
    const int note1Samples = 2400; // 150ms
    const int gapSamples = 640; // 40ms
    const int note2Samples = 3680; // 230ms
    final int total = note1Samples + gapSamples + note2Samples;
    final pcm = Int16List(total);

    for (int i = 0; i < note1Samples; i++) {
      final double t = i / sr;
      final double env = math.sin(math.pi * (i / note1Samples)) *
          math.exp(-3.0 * (i / note1Samples));
      final double wave = 0.65 * math.sin(2 * math.pi * 880.0 * t) +
          0.25 * math.sin(2 * math.pi * 1760.0 * t);
      pcm[i] = (wave * env * 24000).round().clamp(-32767, 32767);
    }
    final int start2 = note1Samples + gapSamples;
    for (int i = 0; i < note2Samples; i++) {
      final double t = i / sr;
      final double frac = i / note2Samples;
      final double env = (frac < 0.08 ? frac / 0.08 : 1.0) * math.exp(-3.6 * frac);
      final double wave = 0.68 * math.sin(2 * math.pi * 1174.66 * t) +
          0.22 * math.sin(2 * math.pi * 2349.32 * t);
      pcm[start2 + i] = (wave * env * 25500).round().clamp(-32767, 32767);
    }
    return MaqamToneSynthesizer.encodeWavMono16(pcm, sampleRate: sr);
  }
}

// ignore: experimental_member_use
class _TasbihMemoryAudioSource extends StreamAudioSource {
  final Uint8List _bytes;
  _TasbihMemoryAudioSource(this._bytes);

  @override
  // ignore: experimental_member_use
  Future<StreamAudioResponse> request([int? start, int? end]) async {
    final s = start ?? 0;
    final e = end ?? _bytes.length;
    // ignore: experimental_member_use
    return StreamAudioResponse(
      sourceLength: _bytes.length,
      contentLength: e - s,
      offset: s,
      stream: Stream.value(_bytes.sublist(s, e)),
      contentType: 'audio/wav',
    );
  }
}
