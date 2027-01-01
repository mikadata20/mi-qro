import 'dart:async';
import 'dart:io' as io;
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:just_audio/just_audio.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'maqam_tone_synthesizer.dart';

/// Offline wooden-bead Tasbih + Authentic Human Qari Dhikr Voice engine.
///
/// Features:
/// - **Authentic Qari Dhikr Voice ("Lafadz Qari")**: plays studio-recorded
///   offline human Qari audio clips (Sheikh Hamad Al-Durayhim — proper Quranic
///   makharij, tafkhim & waqf) for *Astaghfirullah*, *Subhanallah*,
///   *Alhamdulillah*, *Allahu Akbar*, *Laa ilaaha illallah*, *Ta'awwudz*, and
///   *Basmalah* — NEVER robotic Arabic TTS.
/// - **Authentic wooden Tasbih bead click** on every count (Tap, Bluetooth
///   Remote, or AI Voice Dzikir detection).
/// - **Soft reverse bead knock** on Undo / Previous dzikir.
/// - **Double-bead ascending pip** when advancing via Next Dzikir button /
///   Bluetooth Remote / Auto-Next.
/// - **Warm 2-tone target chime (A5 → D6)** on reaching 33× / 99× / 100×.
/// - Works 100% offline on Android, iOS, Desktop, and Web.
/// - Uses `handleAudioSessionActivation: false` so it NEVER steals Android
///   audio focus from the live Voice Dzikir microphone.
class TasbihSoundHelper {
  TasbihSoundHelper._();
  static final TasbihSoundHelper instance = TasbihSoundHelper._();

  static const String _prefSoundEnabled = 'sajadah_tasbih_sound_enabled_v1';
  static const String _prefVoiceEnabled = 'sajadah_tasbih_voice_enabled_v1';

  /// Bundled offline human Qari audio assets (22.05 kHz mono WAV / MP3).
  static const Map<String, String> dhikrAssetById = <String, String>{
    'istighfar': 'assets/audio/dzikir/istighfar.wav',
    'subhanallah': 'assets/audio/dzikir/subhanallah.wav',
    'alhamdulillah': 'assets/audio/dzikir/alhamdulillah.wav',
    'allahu_akbar': 'assets/audio/dzikir/allahu_akbar.wav',
    'tahlil': 'assets/audio/dzikir/tahlil.wav',
    'taawudz': 'assets/audio/taawudz.mp3',
    'basmalah': 'assets/audio/basmalah.mp3',
  };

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

  // Dual alternating per-asset Qari voice players ([slotA, slotB]) so rapid
  // taps NEVER contend on a single playing/completed AudioPlayer, and NEVER
  // call `.stop()` (which puts just_audio into ProcessingState.idle and causes
  // intermittent silence on subsequent taps!).
  final Map<String, List<AudioPlayer>> _qariPlayerPairs =
      <String, List<AudioPlayer>>{};
  final Map<String, int> _qariSlotCursor = <String, int>{};
  final Map<String, Future<List<AudioPlayer>?>> _qariPlayerLoads =
      <String, Future<List<AudioPlayer>?>>{};
  AudioPlayer? _activeQariPlayer;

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
    String? previewId,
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
    } else if (previewId != null ||
        previewArabic != null ||
        previewLatin != null) {
      unawaited(speakDzikir(
        dzikirId: previewId,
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
  Future<void> playBeadClick({bool force = false, bool subtle = false}) async {
    if (!force && !enabledNotifier.value) return;
    await _ensureAudioReady();
    final AudioPlayer? player = _useBeadA ? _beadPlayerA : _beadPlayerB;
    _useBeadA = !_useBeadA;
    final double vol = subtle ? 0.36 : 0.82;
    await _playPlayerOrFallback(
      player,
      wav: _beadWav ?? buildWoodBeadClickWav(),
      volume: vol,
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
  Future<void> playNextDzikir({bool force = false, bool subtle = false}) async {
    if (!force && !enabledNotifier.value) return;
    await _ensureAudioReady();
    await _playPlayerOrFallback(
      _nextPlayer,
      wav: _nextWav ?? buildNextDzikirWav(),
      volume: subtle ? 0.44 : 0.80,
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
        if (player.processingState == ProcessingState.idle) {
          await player.setAudioSource(_TasbihMemoryAudioSource(wav));
        }
        if (player.playing) {
          await player.pause();
        }
        await player.setVolume(volume);
        await player.seek(Duration.zero);
        unawaited(player.play().catchError((_) {}));
        return;
      }
      await MaqamToneSynthesizer.instance.playWavBytes(wav, volume: volume);
    } catch (_) {
      try {
        await SystemSound.play(fallback);
      } catch (_) {}
    }
  }

  /// Resolves the bundled authentic human Qari asset path for a given dhikr
  /// ID, Arabic text, or Latin transliteration.
  ///
  /// Returns `null` when no authentic human Qari recording is bundled for that
  /// item (e.g. long Al-Ma'tsurat supplications) so the app never falls back to
  /// stiff robotic Arabic TTS.
  static String? resolveAssetForDzikir({
    String? dzikirId,
    String arabic = '',
    String latin = '',
  }) {
    final String id = (dzikirId ?? '').trim().toLowerCase();
    if (id.isNotEmpty) {
      final String? direct = dhikrAssetById[id];
      if (direct != null) return direct;
    }

    final String ar = _normalizeArabic(arabic);
    final String lat = latin
        .trim()
        .toLowerCase()
        .replaceAll(RegExp(r"['’`\-]"), '')
        .replaceAll(RegExp(r'\s+'), ' ');

    if (ar.contains('سبحان الله') || lat.contains('subhanallah')) {
      return dhikrAssetById['subhanallah'];
    }
    if (ar.contains('الحمد لله') || lat.contains('alhamdulillah')) {
      return dhikrAssetById['alhamdulillah'];
    }
    if (ar.contains('الله اكبر') || lat.contains('allahu akbar')) {
      return dhikrAssetById['allahu_akbar'];
    }
    if (ar.contains('استغفر الله') ||
        lat.contains('astaghfirullah') ||
        lat.contains('istighfar')) {
      return dhikrAssetById['istighfar'];
    }
    if (ar.contains('لا اله الا الله') ||
        lat.contains('laa ilaaha illallah') ||
        lat.contains('la ilaha illallah') ||
        lat.contains('tahlil')) {
      return dhikrAssetById['tahlil'];
    }
    if (ar.contains('اعوذ بالله من الشيطان') ||
        lat.contains('taawudz') ||
        lat.contains('taawwudz')) {
      return dhikrAssetById['taawudz'];
    }
    if (ar.contains('بسم الله الرحمن الرحيم') || lat.contains('basmalah')) {
      return dhikrAssetById['basmalah'];
    }
    return null;
  }

  static String _normalizeArabic(String raw) {
    if (raw.isEmpty) return '';
    return raw
        // Strip harakat, tatweel, and Quranic annotation marks
        .replaceAll(
          RegExp(r'[\u064B-\u065F\u0670\u0640\u06D6-\u06ED\u0610-\u061A]'),
          '',
        )
        // Normalize Alef variants
        .replaceAll(RegExp(r'[أإآٱ]'), 'ا')
        .replaceAll('ى', 'ي')
        .replaceAll('ة', 'ه')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  Future<AudioPlayer> _buildQariSlotPlayer(String assetPath) async {
    final player = AudioPlayer(
      handleInterruptions: false,
      handleAudioSessionActivation: false,
      androidApplyAudioAttributes: false,
    );
    await player.setAsset(assetPath);
    await player.setVolume(0.96);
    return player;
  }

  Future<List<AudioPlayer>?> _ensureQariPair(String assetPath) async {
    final List<AudioPlayer>? existing = _qariPlayerPairs[assetPath];
    if (existing != null && existing.isNotEmpty) return existing;
    final Future<List<AudioPlayer>?>? pending = _qariPlayerLoads[assetPath];
    if (pending != null) return pending;

    final Future<List<AudioPlayer>?> loader = () async {
      try {
        final slotA = await _buildQariSlotPlayer(assetPath);
        final slotB = await _buildQariSlotPlayer(assetPath);
        final pair = <AudioPlayer>[slotA, slotB];
        _qariPlayerPairs[assetPath] = pair;
        return pair;
      } catch (e) {
        debugPrint('[TasbihSoundHelper] load Qari asset $assetPath error: $e');
        return null;
      } finally {
        _qariPlayerLoads.remove(assetPath);
      }
    }();
    _qariPlayerLoads[assetPath] = loader;
    return loader;
  }

  /// Preloads the bundled human Qari audio player pair for the given dhikr so
  /// the very first tap and rapid 33× taps play with zero latency or dropouts.
  Future<void> preloadDzikir({
    String? dzikirId,
    String arabic = '',
    String latin = '',
  }) async {
    final String? assetPath = resolveAssetForDzikir(
      dzikirId: dzikirId,
      arabic: arabic,
      latin: latin,
    );
    if (assetPath == null) return;
    await _ensureQariPair(assetPath);
  }

  /// Plays the authentic offline human Qari dhikr recording (e.g. Subhanallah,
  /// Alhamdulillah, Allahu Akbar, Astaghfirullah, Laa ilaaha illallah) when
  /// "Lafadz Qari" is enabled.
  ///
  /// Uses a dual-slot alternating player pool per asset and pauses (never
  /// `.stop()`s!) previous playback so cached players never enter
  /// `ProcessingState.idle` and rapid 33× taps play 100% consistently on both
  /// Web and Android/iOS.
  Future<bool> speakDzikir({
    String? dzikirId,
    String arabic = '',
    String latin = '',
    bool force = false,
  }) async {
    if (!force && !isVoiceEnabled) return false;
    final String? assetPath = resolveAssetForDzikir(
      dzikirId: dzikirId,
      arabic: arabic,
      latin: latin,
    );
    if (assetPath == null) return false;

    final int epoch = ++_speakEpoch;
    try {
      final List<AudioPlayer>? pair = await _ensureQariPair(assetPath);
      if (pair == null || pair.isEmpty || epoch != _speakEpoch) return false;

      final int idx = (_qariSlotCursor[assetPath] ?? 0) % pair.length;
      _qariSlotCursor[assetPath] = idx + 1;
      AudioPlayer player = pair[idx];

      // Pause (NEVER stop!) any previously playing Qari slot so its loaded
      // audio buffer stays hot and ready for instant reuse.
      final AudioPlayer? previous = _activeQariPlayer;
      if (previous != null && previous != player) {
        try {
          if (previous.playing) {
            await previous.pause();
          }
          await previous.seek(Duration.zero);
        } catch (_) {}
      }

      if (epoch != _speakEpoch) return false;

      // Self-heal if this slot ever became idle (e.g. browser evicted media).
      if (player.processingState == ProcessingState.idle) {
        try {
          await player.setAsset(assetPath);
        } catch (_) {
          // Recreate slot cleanly if the underlying player errored out.
          try {
            await player.dispose();
          } catch (_) {}
          player = await _buildQariSlotPlayer(assetPath);
          pair[idx] = player;
        }
      }

      if (player.playing) {
        await player.pause();
      }
      await player.setVolume(0.96);
      await player.seek(Duration.zero);
      if (epoch != _speakEpoch) return false;

      _activeQariPlayer = player;
      unawaited(
        player.play().catchError((Object e) {
          debugPrint('[TasbihSoundHelper] Qari play error ($assetPath): $e');
          // Evict broken pair so the next tap rebuilds cleanly.
          _qariPlayerPairs.remove(assetPath);
        }),
      );
      return true;
    } catch (e) {
      debugPrint('[TasbihSoundHelper] speakDzikir error: $e');
      _qariPlayerPairs.remove(assetPath);
      return false;
    }
  }

  /// Immediately pauses & rewinds any ongoing Qari dhikr playback without
  /// unloading its cached audio source.
  void stopSpeaking() {
    _speakEpoch++;
    final AudioPlayer? active = _activeQariPlayer;
    _activeQariPlayer = null;
    if (active != null) {
      unawaited(
        active
            .pause()
            .then((_) => active.seek(Duration.zero))
            .catchError((_) {}),
      );
    }
  }

  @visibleForTesting
  void resetForTest() {
    enabledNotifier.value = true;
    voiceEnabledNotifier.value = true;
    _prefLoaded = false;
    _speakEpoch++;
    _activeQariPlayer = null;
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
