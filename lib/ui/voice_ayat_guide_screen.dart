import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:recite_quran/recite_quran.dart' as rq;
import 'package:record/record.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../audio/maqam_tone_synthesizer.dart';
import '../audio/quran_audio_service.dart';
import '../core/app_state.dart';
import '../core/highlighting_controller.dart';

enum VoiceGuideMode {
  phraseTalqin,
  ayahRepeat,
  whisperHafalan,
}

enum _VoiceGuidePhase {
  idle,
  aiGuiding,
  userReciting,
  ayahCompleted,
}

/// Dedicated **AI Voice Guide (Voice Ayat Guidance)** for hands-free headset
/// Quran recitation guided step-by-step by Mode Prayer's [HighlightingController]
/// and authentic word-clipped Qori audio — completely isolated so existing
/// Mushaf, Mode Prayer, Imam Mode, and Practice Studio pipelines stay untouched.
class VoiceAyatGuideScreen extends StatefulWidget {
  final int initialSurah;
  final int initialAyah;

  const VoiceAyatGuideScreen({
    super.key,
    this.initialSurah = 1,
    this.initialAyah = 1,
  });

  static Future<void> show(
    BuildContext context, {
    int? initialSurah,
    int? initialAyah,
  }) {
    final s = initialSurah ?? AppState.instance.lastSurah;
    final a = initialAyah ?? AppState.instance.lastAyah;
    return Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => VoiceAyatGuideScreen(
          initialSurah: QuranMetadata.isValidSurah(s) ? s : 1,
          initialAyah: a > 0 ? a : 1,
        ),
      ),
    );
  }

  @override
  State<VoiceAyatGuideScreen> createState() => _VoiceAyatGuideScreenState();
}

class _VoiceAyatGuideScreenState extends State<VoiceAyatGuideScreen> {
  int _surah = 1;
  int _ayah = 1;
  int _startAyah = 1;
  int _endAyah = 7;
  VoiceGuideMode _mode = VoiceGuideMode.phraseTalqin;
  double _guideSpeed = 0.85;
  int _repeatTarget = 1;
  int _currentRepeat = 0;
  int _phraseWordsCount = 3; // 2..5 words per Talqin chunk
  int _whisperDelaySec = 3; // 2, 3, 5, or 0 (off)
  bool _chimeEnabled = true;
  bool _autoCorrectRedWord = true;
  bool _autoVoiceJumpEnabled = true;
  bool _blindHafalanMode = false;
  bool _loopRange = false;
  bool _pocketOledMode = false;
  bool _driveMode = false;
  bool _accessibilityBlindMode = false;
  bool _readTranslationAfterAyah = false;
  QariReciter _selectedQari = QuranAudioService.instance.selectedQari;

  static const String _prefBlindModeKey = 'voice_guide_blind_mode_v1';
  static const String _prefReadTransKey = 'voice_guide_read_trans_v1';

  // Voice Surah/Ayah Auto-Jump state (detects when user recites another ayah/surah)
  bool _voiceJumpInFlight = false;
  DateTime? _lastVoiceJumpCheckAt;
  String _lastVoiceJumpQuery = '';

  void _toggleDriveMode() {
    setState(() {
      _driveMode = !_driveMode;
      if (_driveMode) {
        _accessibilityBlindMode = false;
        _pocketOledMode = true;
        _chimeEnabled = true;
        _autoCorrectRedWord = true;
        if (_whisperDelaySec == 0) _whisperDelaySec = 3;
      }
    });
    unawaited(HapticFeedback.mediumImpact());
  }

  Future<void> _toggleAccessibilityBlindMode() async {
    final bool next = !_accessibilityBlindMode;
    setState(() {
      _accessibilityBlindMode = next;
      if (next) {
        _driveMode = false;
        _pocketOledMode = true;
        _chimeEnabled = true;
        _autoCorrectRedWord = true;
        _autoVoiceJumpEnabled = true;
        if (_whisperDelaySec == 0) _whisperDelaySec = 3;
      }
    });
    unawaited(HapticFeedback.heavyImpact());
    if (next) {
      unawaited(_playYourTurnChime());
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_prefBlindModeKey, next);
    } catch (_) {}
  }

  Future<void> _toggleReadTranslationAfterAyah() async {
    final bool next = !_readTranslationAfterAyah;
    setState(() => _readTranslationAfterAyah = next);
    unawaited(HapticFeedback.selectionClick());
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_prefReadTransKey, next);
    } catch (_) {}
  }

  Future<void> _loadAccessibilityPrefs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final blind = prefs.getBool(_prefBlindModeKey) ?? false;
      final readTrans = prefs.getBool(_prefReadTransKey) ?? false;
      if (!mounted) return;
      if (blind || readTrans) {
        setState(() {
          _accessibilityBlindMode = blind;
          _readTranslationAfterAyah = readTrans;
          if (blind) {
            _pocketOledMode = true;
            _chimeEnabled = true;
            _autoCorrectRedWord = true;
            _autoVoiceJumpEnabled = true;
          }
        });
      }
    } catch (_) {}
  }

  _VoiceGuidePhase _phase = _VoiceGuidePhase.idle;
  bool _sessionActive = false;
  bool _micMutedForAiPrompt = false;
  bool _startingSession = false;
  String? _statusMessage;
  String? _errorMessage;
  double _liveMicLevel = 0.0;

  // Phrase chunk bounds inside active ayah (for phraseTalqin mode)
  int _chunkStartWord = 0;
  int _chunkEndWord = 2;
  int _lastObservedMatchedWord = -1;
  DateTime _lastWordProgressAt = DateTime.now();
  bool _promptInFlight = false;
  int _sessionEpoch = 0;

  // Mic streaming (isolated AudioRecorder feeding 16kHz Float32 -> Sherpa)
  AudioRecorder? _recorder;
  StreamSubscription<Uint8List>? _micSub;
  final Float32List _asrChunkBuf = Float32List(1600);
  int _asrChunkFill = 0;

  Timer? _stallPromptTimer;
  bool _ctrlListenerAttached = false;

  HighlightingController? get _ctrl => AppState.instance.highlightingController;

  @override
  void initState() {
    super.initState();
    _surah = widget.initialSurah;
    _ayah = widget.initialAyah;
    _startAyah = _ayah;
    _endAyah = QuranMetadata.getAyahCount(_surah);
    unawaited(_preloadSurah(_surah));
    unawaited(_loadAccessibilityPrefs());
  }

  Future<void> _preloadSurah(int surah) async {
    final ctrl = _ctrl;
    if (ctrl == null) return;
    try {
      await ctrl.repository.loadSurahAsync(surah);
      if (mounted) setState(() {});
    } catch (_) {}
  }

  @override
  void dispose() {
    _sessionEpoch++;
    _stallPromptTimer?.cancel();
    unawaited(_stopSession(fromDispose: true));
    super.dispose();
  }

  // ── Synthesized Offline Headset Audio Cues (Zero Asset Deps) ──

  static Uint8List _buildCueWav({
    required List<({double hz, int ms})> notes,
    double amp = 0.65,
  }) {
    const int sr = 16000;
    const int gap = 480; // 30ms
    int total = 0;
    for (int i = 0; i < notes.length; i++) {
      total += (notes[i].ms * sr) ~/ 1000;
      if (i < notes.length - 1) total += gap;
    }
    final pcm = Int16List(total);
    int offset = 0;
    for (int n = 0; n < notes.length; n++) {
      final int len = (notes[n].ms * sr) ~/ 1000;
      final double hz = notes[n].hz;
      for (int i = 0; i < len; i++) {
        final double t = i / sr;
        final double frac = i / math.max(1, len);
        final double env =
            (frac < 0.08 ? frac / 0.08 : 1.0) * math.exp(-3.4 * frac);
        final double wave = 0.72 * math.sin(2 * math.pi * hz * t) +
            0.22 * math.sin(2 * math.pi * hz * 2.0 * t);
        pcm[offset + i] =
            (wave * env * amp * 32767.0).round().clamp(-32767, 32767);
      }
      offset += len + (n < notes.length - 1 ? gap : 0);
    }
    return MaqamToneSynthesizer.encodeWavMono16(pcm, sampleRate: sr);
  }

  Future<void> _playYourTurnChime() async {
    if (!_chimeEnabled) return;
    try {
      final wav = _buildCueWav(notes: const [(hz: 659.25, ms: 130)], amp: 0.48);
      await MaqamToneSynthesizer.instance.playWavBytes(wav, volume: 0.72);
    } catch (_) {}
  }

  Future<void> _playSuccessChime() async {
    if (!_chimeEnabled) return;
    try {
      final wav = _buildCueWav(
        notes: const [(hz: 880.0, ms: 130), (hz: 1174.66, ms: 210)],
        amp: 0.62,
      );
      await MaqamToneSynthesizer.instance.playWavBytes(wav, volume: 0.85);
    } catch (_) {}
  }

  Future<void> _playPromptNudgeTone() async {
    if (!_chimeEnabled) return;
    try {
      final wav = _buildCueWav(notes: const [(hz: 523.25, ms: 110)], amp: 0.42);
      await MaqamToneSynthesizer.instance.playWavBytes(wav, volume: 0.65);
    } catch (_) {}
  }

  // ── Session Lifecycle (Read-Only Consumer of Mode Prayer HighlightingController) ──

  Future<void> _toggleSession() async {
    if (_sessionActive || _startingSession) {
      await _stopSession();
    } else {
      await _startSession();
    }
  }

  Future<void> _startSession() async {
    if (_startingSession || _sessionActive) return;
    final isId = AppState.instance.isIndonesian;
    setState(() {
      _startingSession = true;
      _errorMessage = null;
      _statusMessage = isId
          ? 'Menyiapkan AI Mode Prayer & Headset...'
          : 'Preparing Mode Prayer AI & Headset...';
    });

    final int epoch = ++_sessionEpoch;
    try {
      // 1. Ensure AI model is ready
      final ensureAi = AppState.instance.onPracticeStudioEnsureAiReady;
      if (ensureAi != null) {
        final ok = await ensureAi(context);
        if (!mounted || epoch != _sessionEpoch) return;
        if (!ok) {
          setState(() {
            _startingSession = false;
            _errorMessage = isId
                ? 'Model AI suara (72MB) diperlukan agar AI dapat mendengar bacaan Anda.'
                : 'AI voice model (72MB) is required so AI can listen to your recitation.';
          });
          return;
        }
      }

      // 2. Open isolated headset mic stream (16kHz PCM16)
      final rec = AudioRecorder();
      final allowed = await rec.hasPermission();
      if (!allowed) {
        await rec.dispose();
        if (mounted) {
          setState(() {
            _startingSession = false;
            _errorMessage = isId
                ? 'Izin mikrofon ditolak. Aktifkan izin mic untuk AI Voice Guide.'
                : 'Microphone permission denied. Please allow microphone access.';
          });
        }
        return;
      }

      Stream<Uint8List>? stream;
      try {
        stream = await rec.startStream(
          const RecordConfig(
            encoder: AudioEncoder.pcm16bits,
            sampleRate: 16000,
            numChannels: 1,
            echoCancel: true,
            noiseSuppress: true,
            autoGain: true,
          ),
        );
      } catch (_) {
        stream = await rec.startStream(
          const RecordConfig(
            encoder: AudioEncoder.pcm16bits,
            sampleRate: 16000,
            numChannels: 1,
          ),
        );
      }

      if (!mounted || epoch != _sessionEpoch) {
        try {
          await rec.stop();
          await rec.dispose();
        } catch (_) {}
        return;
      }

      _recorder = rec;
      _asrChunkFill = 0;
      _micMutedForAiPrompt = true;

      _micSub = stream.listen(
        (bytes) {
          if (!mounted || !_sessionActive || bytes.length < 4) return;
          final int samples = bytes.length ~/ 2;
          final bd = ByteData.sublistView(bytes);
          double sumSq = 0.0;
          for (int i = 0; i < samples; i++) {
            final s = bd.getInt16(i * 2, Endian.little) / 32768.0;
            sumSq += s * s;
            if (!_micMutedForAiPrompt) {
              _asrChunkBuf[_asrChunkFill++] = s;
              if (_asrChunkFill >= _asrChunkBuf.length) {
                AppState.instance.onPracticeStudioAsrFeedChunk?.call(
                  Float32List.fromList(_asrChunkBuf),
                );
                _asrChunkFill = 0;
              }
            }
          }
          final double rms = math.sqrt(sumSq / samples);
          final double level =
              _micMutedForAiPrompt ? 0.0 : (rms * 5.2).clamp(0.0, 1.0);
          if ((level - _liveMicLevel).abs() > 0.06) {
            setState(() => _liveMicLevel = level);
          }
        },
        onError: (_) => unawaited(_stopSession()),
      );

      // 3. Bind Mode Prayer HighlightingController to current Surah & Ayah
      await _bindPrayerController(_surah, _ayah);
      if (!mounted || epoch != _sessionEpoch) return;

      setState(() {
        _sessionActive = true;
        _startingSession = false;
        _currentRepeat = 0;
        _chunkStartWord = 0;
        _lastObservedMatchedWord = -1;
        _lastWordProgressAt = DateTime.now();
      });

      // 4. Start Stall / Auto-Whisper Watchdog
      _stallPromptTimer?.cancel();
      _stallPromptTimer = Timer.periodic(
        const Duration(milliseconds: 500),
        (_) => _checkAutoWhisperStall(),
      );

      // 5. Kick off initial step based on chosen mode
      await _beginCurrentStep(epoch);
    } catch (e) {
      await _stopSession();
      if (mounted) {
        setState(() {
          _errorMessage = isId
              ? 'Gagal memulai AI Voice Guide: $e'
              : 'Failed to start AI Voice Guide: $e';
        });
      }
    }
  }

  Future<void> _bindPrayerController(int surah, int ayah) async {
    final ctrl = _ctrl;
    if (ctrl == null) return;
    await ctrl.setTargetSurah(
      surah,
      preserveOtherSurahStates: false,
      clearTargetSurah: true,
    );
    if (!mounted) return;
    // IMPORTANT: Never call raw onPracticeStudioAsrReset() behind HighlightingController's
    // back — that increments Sherpa's streamEpoch and desyncs HighlightingController!
    ctrl.setManualAyah(surah, ayah);
    ctrl.startRecordingSession();
    if (!_ctrlListenerAttached) {
      ctrl.globalRevision.addListener(_onPrayerControllerTick);
      ctrl.activeAyah.addListener(_onPrayerControllerTick);
      ctrl.debugRecognizedText.addListener(_onPrayerAsrTextChanged);
      _ctrlListenerAttached = true;
    }
  }

  void _unbindPrayerController() {
    final ctrl = _ctrl;
    if (ctrl != null && _ctrlListenerAttached) {
      ctrl.globalRevision.removeListener(_onPrayerControllerTick);
      ctrl.activeAyah.removeListener(_onPrayerControllerTick);
      ctrl.debugRecognizedText.removeListener(_onPrayerAsrTextChanged);
      _ctrlListenerAttached = false;
    }
    if (ctrl != null) {
      try {
        ctrl.finalize();
      } catch (_) {}
    }
  }

  Future<void> _stopSession({bool fromDispose = false}) async {
    _sessionEpoch++;
    _sessionActive = false;
    _startingSession = false;
    _micMutedForAiPrompt = false;
    _promptInFlight = false;
    _phase = _VoiceGuidePhase.idle;
    _liveMicLevel = 0.0;
    _asrChunkFill = 0;
    _stallPromptTimer?.cancel();
    _stallPromptTimer = null;

    _unbindPrayerController();
    unawaited(QuranAudioService.instance.stop());

    final sub = _micSub;
    _micSub = null;
    try {
      await sub?.cancel();
    } catch (_) {}

    final rec = _recorder;
    _recorder = null;
    if (rec != null) {
      try {
        await rec.stop();
      } catch (_) {}
      try {
        await rec.dispose();
      } catch (_) {}
    }

    if (!fromDispose && mounted) {
      setState(() => _statusMessage = null);
    }
  }

  // ── Guided Step Machine (Half-Duplex Headset Flow) ──

  Future<void> _beginCurrentStep(int epoch) async {
    if (!mounted || !_sessionActive || epoch != _sessionEpoch) return;
    final ctrl = _ctrl;
    final verse = ctrl?.repository.getVerse(_surah, _ayah);
    final int wordCount = verse?.uthmaniWords.length ?? 0;
    if (wordCount == 0) return;

    final isId = AppState.instance.isIndonesian;

    if (_mode == VoiceGuideMode.whisperHafalan) {
      // Mode Bisik: user recites straight away; AI whispers only if stalled/mistake
      setState(() {
        _chunkStartWord = 0;
        _chunkEndWord = wordCount - 1;
        _phase = _VoiceGuidePhase.userReciting;
        _micMutedForAiPrompt = false;
        _lastWordProgressAt = DateTime.now();
        _statusMessage = isId
            ? 'Silakan membaca — AI siap membisikkan jika lupa...'
            : 'Recite freely — AI will whisper if you pause...';
      });
      await _playYourTurnChime();
      return;
    }

    if (_mode == VoiceGuideMode.phraseTalqin) {
      _chunkEndWord = math.min(wordCount - 1, _chunkStartWord + _phraseWordsCount - 1);
      await _playGuidedPrompt(
        epoch: epoch,
        startWord: _chunkStartWord,
        endWord: _chunkEndWord,
        fullAyah: false,
      );
    } else {
      _chunkStartWord = 0;
      _chunkEndWord = wordCount - 1;
      await _playGuidedPrompt(
        epoch: epoch,
        startWord: 0,
        endWord: wordCount - 1,
        fullAyah: true,
      );
    }
  }

  Future<void> _playGuidedPrompt({
    required int epoch,
    required int startWord,
    required int endWord,
    required bool fullAyah,
    bool isWhisper = false,
  }) async {
    if (!mounted || !_sessionActive || epoch != _sessionEpoch) return;
    _promptInFlight = true;
    final isId = AppState.instance.isIndonesian;

    setState(() {
      _micMutedForAiPrompt = true; // Half-duplex anti-echo gate!
      _asrChunkFill = 0;
      _phase = _VoiceGuidePhase.aiGuiding;
      _statusMessage = isWhisper
          ? (isId
              ? 'AI membisikkan lanjutan kata di headset...'
              : 'AI whispering next words to headset...')
          : (isId
              ? 'Dengarkan tuntunan AI di headset...'
              : 'Listen to AI guidance in headset...');
    });

    try {
      final audio = QuranAudioService.instance;
      await audio.setPlaybackSpeed(isWhisper ? 0.80 : _guideSpeed);
      if (isWhisper) {
        await _playPromptNudgeTone();
        await Future<void>.delayed(const Duration(milliseconds: 140));
      }
      if (!mounted || !_sessionActive || epoch != _sessionEpoch) return;

      if (fullAyah) {
        await audio.play(
          surah: _surah,
          ayah: _ayah,
          continuous: false,
          modeOverride: QuranAudioPlaybackMode.arabicOnly,
        );
      } else {
        await audio.playWord(
          surah: _surah,
          ayah: _ayah,
          wordIndex: startWord,
          endWordIndex: endWord,
        );
      }

      // Wait for Qori audio to finish buffering AND complete playback
      // (never exit early while audio.isBuffering / isPreparingNewTrack is true!)
      final startDeadline = DateTime.now().add(const Duration(seconds: 4));
      while (mounted &&
          _sessionActive &&
          epoch == _sessionEpoch &&
          !audio.isPlaying &&
          !audio.isPlayingNotifier.value &&
          (audio.isBuffering || audio.isPreparingNewTrack) &&
          DateTime.now().isBefore(startDeadline)) {
        await Future<void>.delayed(const Duration(milliseconds: 80));
      }

      final playDeadline = DateTime.now()
          .add(Duration(seconds: fullAyah ? 30 : 12));
      await Future<void>.delayed(const Duration(milliseconds: 180));
      while (mounted &&
          _sessionActive &&
          epoch == _sessionEpoch &&
          (audio.isPlaying ||
              audio.isPlayingNotifier.value ||
              audio.isBuffering ||
              audio.isPreparingNewTrack) &&
          DateTime.now().isBefore(playDeadline)) {
        await Future<void>.delayed(const Duration(milliseconds: 90));
      }
      if (!mounted || !_sessionActive || epoch != _sessionEpoch) return;

      // Short acoustic tail guard so headset audio decays before mic opens
      await Future<void>.delayed(const Duration(milliseconds: 220));
      if (!mounted || !_sessionActive || epoch != _sessionEpoch) return;

      // Clear mic buffer only — NEVER reset HighlightingController mid-ayah,
      // otherwise word progress resets to 0 and repeats from the beginning!
      _asrChunkFill = 0;
      if (!isWhisper) {
        await _playYourTurnChime();
        await Future<void>.delayed(const Duration(milliseconds: 150));
      }
      if (!mounted || !_sessionActive || epoch != _sessionEpoch) return;

      setState(() {
        _micMutedForAiPrompt = false;
        _phase = _VoiceGuidePhase.userReciting;
        _lastWordProgressAt = DateTime.now();
        _lastVoiceJumpQuery = '';
        _statusMessage = isId
            ? 'Giliran Anda — ucapkan perlahan...'
            : 'Your turn — recite clearly...';
      });
    } finally {
      _promptInFlight = false;
    }
  }

  /// Mirrors Mushaf Auto-Talqin: finds the first unread word index in the active ayah,
  /// or returns null if every word in the ayah has already been read.
  int? _resolveFirstUnreadWord(HighlightingController ctrl, int wordCount) {
    final lead = ctrl.getLeadWordIndex(
      surah: _surah,
      ayah: _ayah,
      totalWords: wordCount,
      isRecording: true,
    );
    if (lead != null && lead < wordCount && !ctrl.isWordRead(_ayah, lead, surah: _surah)) {
      return lead;
    }
    for (int w = 0; w < wordCount; w++) {
      if (!ctrl.isWordRead(_ayah, w, surah: _surah)) {
        return w;
      }
    }
    return null;
  }

  void _onPrayerControllerTick() {
    if (!mounted || !_sessionActive || _micMutedForAiPrompt || _promptInFlight) {
      return;
    }
    final ctrl = _ctrl;
    if (ctrl == null || ctrl.targetSurah != _surah) return;
    final verse = ctrl.repository.getVerse(_surah, _ayah);
    if (verse == null || verse.uthmaniWords.isEmpty) return;

    final int wordCount = verse.uthmaniWords.length;
    int highestRead = -1;
    int firstRedWord = -1;
    for (int w = 0; w < wordCount; w++) {
      if (ctrl.isWordRead(_ayah, w, surah: _surah)) {
        highestRead = w;
      }
      if (firstRedWord < 0 && ctrl.isWordRed(_ayah, w, surah: _surah)) {
        firstRedWord = w;
      }
    }

    if (highestRead > _lastObservedMatchedWord) {
      _lastObservedMatchedWord = highestRead;
      _lastWordProgressAt = DateTime.now();
    }

    final int? firstUnread = _resolveFirstUnreadWord(ctrl, wordCount);
    final int activeAyahVal = ctrl.activeAyah.value ?? _ayah;
    final bool ayahPassed = activeAyahVal > _ayah;
    final bool ayahMarkedDone =
        ctrl.completedAyahsFor(_surah).contains(_ayah);
    final bool ayahCompleted =
        ayahPassed || ayahMarkedDone || firstUnread == null || highestRead >= wordCount - 1;

    // 1. Check if current Talqin phrase or full Ayah is completed!
    if (_mode == VoiceGuideMode.phraseTalqin) {
      final bool chunkDone = ayahCompleted ||
          highestRead >= _chunkEndWord ||
          firstUnread > _chunkEndWord;
      if (chunkDone) {
        if (_chunkEndWord < wordCount - 1 && !ayahCompleted) {
          // Advance to next phrase in same Ayah (never repeat previous phrase!)
          _chunkStartWord = math.max(_chunkEndWord + 1, firstUnread);
          _lastWordProgressAt = DateTime.now();
          unawaited(HapticFeedback.lightImpact());
          unawaited(_beginCurrentStep(_sessionEpoch));
        } else {
          unawaited(_handleAyahCompleted(_sessionEpoch));
        }
        return;
      }
    } else {
      if (ayahCompleted) {
        unawaited(_handleAyahCompleted(_sessionEpoch));
        return;
      }
    }

    // 2. If user made a red mistake on a word, gently whisper that word + next word!
    if (_autoCorrectRedWord &&
        firstRedWord >= 0 &&
        firstRedWord >= _chunkStartWord &&
        firstRedWord > highestRead) {
      final int endW = math.min(wordCount - 1, firstRedWord + 1);
      unawaited(
        _playGuidedPrompt(
          epoch: _sessionEpoch,
          startWord: firstRedWord,
          endWord: endW,
          fullAyah: false,
          isWhisper: true,
        ),
      );
    }
  }

  void _checkAutoWhisperStall() {
    if (!mounted ||
        !_sessionActive ||
        _whisperDelaySec <= 0 ||
        _phase != _VoiceGuidePhase.userReciting ||
        _micMutedForAiPrompt ||
        _promptInFlight) {
      return;
    }
    final int stallThresholdMs = _whisperDelaySec * 1000;
    final int elapsedMs =
        DateTime.now().difference(_lastWordProgressAt).inMilliseconds;
    if (elapsedMs < stallThresholdMs) return;

    final ctrl = _ctrl;
    final verse = ctrl?.repository.getVerse(_surah, _ayah);
    if (ctrl == null || verse == null || verse.uthmaniWords.isEmpty) return;

    // Use Mushaf Auto-Talqin's exact unread-word lookup instead of repeating word 0!
    final int? unread = _resolveFirstUnreadWord(ctrl, verse.uthmaniWords.length);
    if (unread == null) {
      unawaited(_handleAyahCompleted(_sessionEpoch));
      return;
    }
    final int nextW = unread.clamp(_chunkStartWord, verse.uthmaniWords.length - 1);
    final int endW = math.min(verse.uthmaniWords.length - 1, nextW + 1);
    _lastWordProgressAt = DateTime.now();
    unawaited(
      _playGuidedPrompt(
        epoch: _sessionEpoch,
        startWord: nextW,
        endWord: endW,
        fullAyah: false,
        isWhisper: true,
      ),
    );
  }

  /// Auto-Jump via Voice: when the user recites a different Ayah or Surah
  /// hands-free (e.g. jumps to Al-Ikhlas or next Surah without touching screen),
  /// detect it via the 6,236-verse search index and smoothly follow the user!
  void _onPrayerAsrTextChanged() {
    if (!mounted ||
        !_sessionActive ||
        !_autoVoiceJumpEnabled ||
        _phase != _VoiceGuidePhase.userReciting ||
        _micMutedForAiPrompt ||
        _promptInFlight ||
        _voiceJumpInFlight) {
      return;
    }
    final ctrl = _ctrl;
    final detector = AppState.instance.onPracticeStudioDetectAyah;
    if (ctrl == null || detector == null) return;

    final String raw = ctrl.debugRecognizedText.value.trim();
    final String compact = raw.replaceAll(RegExp(r'\s+'), '');
    if (compact.length < 8) return;

    // Only attempt cross-ayah/surah voice jump if no word matched on current
    // ayah for >= 1.6 seconds (so normal recitation on current ayah is never disturbed).
    final int sinceProgressMs =
        DateTime.now().difference(_lastWordProgressAt).inMilliseconds;
    if (sinceProgressMs < 1600) return;

    final int sinceCheckMs = _lastVoiceJumpCheckAt == null
        ? 9999
        : DateTime.now().difference(_lastVoiceJumpCheckAt!).inMilliseconds;
    if (sinceCheckMs < 650) return;

    final String tail =
        raw.length > 44 ? raw.substring(raw.length - 44).trim() : raw;
    if (tail == _lastVoiceJumpQuery) return;
    _lastVoiceJumpCheckAt = DateTime.now();
    _lastVoiceJumpQuery = tail;
    _voiceJumpInFlight = true;

    final int myEpoch = _sessionEpoch;
    unawaited(() async {
      try {
        final res = await detector(tail, isFinal: false);
        if (!mounted || !_sessionActive || myEpoch != _sessionEpoch) return;
        if (res == null) return;
        // Ignore Basmalah (1:1) unless user is already in Surah 1
        if (res.surah == 1 && res.ayah == 1 && _surah != 1) return;
        final bool isDifferent = res.surah != _surah || res.ayah != _ayah;
        if (!isDifferent) return;
        // Require either unique match or next sequential ayah/surah
        final bool isNextSeq =
            (res.surah == _surah && res.ayah == _ayah + 1) ||
                (res.surah == _surah + 1 && res.ayah == 1);
        if (!res.isUnique && !isNextSeq) return;

        await _jumpToSurahAyahByVoice(res.surah, res.ayah, myEpoch);
      } finally {
        _voiceJumpInFlight = false;
      }
    }());
  }

  Future<void> _jumpToSurahAyahByVoice(
      int targetSurah, int targetAyah, int epoch) async {
    if (!mounted || !_sessionActive || epoch != _sessionEpoch) return;
    final isId = AppState.instance.isIndonesian;
    final int maxA = QuranMetadata.getAyahCount(targetSurah);
    final int safeAyah = targetAyah.clamp(1, maxA);
    final String sName = QuranMetadata.getSurahNameArabic(targetSurah);

    _promptInFlight = true;
    try {
      setState(() {
        _surah = targetSurah;
        _ayah = safeAyah;
        _startAyah = safeAyah;
        _endAyah = maxA;
        _currentRepeat = 0;
        _chunkStartWord = 0;
        _lastObservedMatchedWord = -1;
        _lastWordProgressAt = DateTime.now();
        _statusMessage = isId
            ? 'Berpindah ke $sName Ayat $safeAyah...'
            : 'Switched to $sName Ayah $safeAyah...';
      });
      await _preloadSurah(targetSurah);
      await _bindPrayerController(targetSurah, safeAyah);
      unawaited(HapticFeedback.mediumImpact());
      await _playYourTurnChime();
    } finally {
      _promptInFlight = false;
    }
    if (!mounted || !_sessionActive || epoch != _sessionEpoch) return;
    // Stay in userReciting so user can continue reciting smoothly without interruption!
    setState(() {
      _micMutedForAiPrompt = false;
      _phase = _VoiceGuidePhase.userReciting;
      _lastWordProgressAt = DateTime.now();
      _statusMessage = isId
          ? 'Melanjutkan $sName Ayat $safeAyah...'
          : 'Following $sName Ayah $safeAyah...';
    });
  }

  Future<void> _skipToNextAyah() async {
    if (_promptInFlight) return;
    final int maxAyah = QuranMetadata.getAyahCount(_surah);
    final int rangeEnd = _endAyah.clamp(_startAyah, maxAyah);
    int nextSurah = _surah;
    int nextAyah = _ayah + 1;
    if (nextAyah > rangeEnd) {
      if (_loopRange) {
        nextAyah = _startAyah;
      } else if (_surah < 114) {
        nextSurah = _surah + 1;
        nextAyah = 1;
      } else {
        return;
      }
    }
    final int nextMax = QuranMetadata.getAyahCount(nextSurah);
    final bool surahChanged = nextSurah != _surah;
    setState(() {
      _surah = nextSurah;
      _ayah = nextAyah;
      if (surahChanged || nextAyah == 1) {
        _startAyah = 1;
        _endAyah = nextMax;
      }
      _currentRepeat = 0;
      _chunkStartWord = 0;
      _lastObservedMatchedWord = -1;
    });
    unawaited(HapticFeedback.mediumImpact());
    await _preloadSurah(nextSurah);
    if (_sessionActive) {
      await _bindPrayerController(nextSurah, nextAyah);
      await _beginCurrentStep(_sessionEpoch);
    } else {
      await _playYourTurnChime();
    }
  }

  Future<void> _skipToPrevAyah() async {
    if (_promptInFlight) return;
    int prevSurah = _surah;
    int prevAyah = _ayah - 1;
    if (prevAyah < 1) {
      if (_surah > 1) {
        prevSurah = _surah - 1;
        prevAyah = QuranMetadata.getAyahCount(prevSurah);
      } else {
        return;
      }
    }
    final int prevMax = QuranMetadata.getAyahCount(prevSurah);
    final bool surahChanged = prevSurah != _surah;
    setState(() {
      _surah = prevSurah;
      _ayah = prevAyah;
      if (surahChanged) {
        _startAyah = 1;
        _endAyah = prevMax;
      } else if (prevAyah < _startAyah) {
        _startAyah = prevAyah;
      }
      _currentRepeat = 0;
      _chunkStartWord = 0;
      _lastObservedMatchedWord = -1;
    });
    unawaited(HapticFeedback.mediumImpact());
    await _preloadSurah(prevSurah);
    if (_sessionActive) {
      await _bindPrayerController(prevSurah, prevAyah);
      await _beginCurrentStep(_sessionEpoch);
    } else {
      await _playPromptNudgeTone();
    }
  }

  void _cycleGuideMode({bool forward = true}) {
    const modes = VoiceGuideMode.values;
    final int idx = modes.indexOf(_mode);
    final int nextIdx =
        forward ? (idx + 1) % modes.length : (idx - 1 + modes.length) % modes.length;
    final isId = AppState.instance.isIndonesian;
    final nextMode = modes[nextIdx];
    final String label = switch (nextMode) {
      VoiceGuideMode.phraseTalqin =>
        isId ? 'Mode: Talqin $_phraseWordsCount Kata' : 'Mode: $_phraseWordsCount-Word Talqin',
      VoiceGuideMode.ayahRepeat =>
        isId ? 'Mode: Tuntun 1 Ayat' : 'Mode: Full Ayah Guide',
      VoiceGuideMode.whisperHafalan =>
        isId ? 'Mode: Bisik Hafalan' : 'Mode: Memory Whisper',
    };
    setState(() {
      _mode = nextMode;
      _chunkStartWord = 0;
      _statusMessage = label;
    });
    unawaited(HapticFeedback.mediumImpact());
    unawaited(_playPromptNudgeTone());
  }

  Future<void> _handleAyahCompleted(int epoch) async {
    if (!mounted || !_sessionActive || epoch != _sessionEpoch) return;
    _promptInFlight = true;
    final isId = AppState.instance.isIndonesian;
    final int nextRepeat = _currentRepeat + 1;

    setState(() {
      _micMutedForAiPrompt = true;
      _phase = _VoiceGuidePhase.ayahCompleted;
      _currentRepeat = nextRepeat;
      _statusMessage = nextRepeat < _repeatTarget
          ? (isId
              ? 'Bagus! Mengulang ayat ($nextRepeat/$_repeatTarget)...'
              : 'Great! Repeating ayah ($nextRepeat/$_repeatTarget)...')
          : (isId
              ? 'Sudah benar! Lanjut ke ayat berikutnya...'
              : 'Correct! Moving to next ayah...');
    });

    unawaited(HapticFeedback.heavyImpact());
    await _playSuccessChime();
    await Future<void>.delayed(const Duration(milliseconds: 650));
    if (!mounted || !_sessionActive || epoch != _sessionEpoch) return;

    // Optional Indonesian translation audio read-aloud for eyes-free understanding
    if (_readTranslationAfterAyah && nextRepeat >= _repeatTarget) {
      setState(() {
        _statusMessage = isId
            ? 'Membacakan arti ayat $_ayah...'
            : 'Reading Indonesian translation for ayah $_ayah...';
      });
      final audio = QuranAudioService.instance;
      try {
        await audio.playTranslationOnly(surah: _surah, ayah: _ayah);
        final startWait = DateTime.now().add(const Duration(seconds: 4));
        while (mounted &&
            _sessionActive &&
            epoch == _sessionEpoch &&
            !audio.isPlaying &&
            !audio.isPlayingNotifier.value &&
            (audio.isBuffering || audio.isPreparingNewTrack) &&
            DateTime.now().isBefore(startWait)) {
          await Future<void>.delayed(const Duration(milliseconds: 80));
        }
        final transDeadline = DateTime.now().add(const Duration(seconds: 25));
        await Future<void>.delayed(const Duration(milliseconds: 180));
        while (mounted &&
            _sessionActive &&
            epoch == _sessionEpoch &&
            (audio.isPlaying ||
                audio.isPlayingNotifier.value ||
                audio.isBuffering ||
                audio.isPreparingNewTrack) &&
            DateTime.now().isBefore(transDeadline)) {
          await Future<void>.delayed(const Duration(milliseconds: 90));
        }
      } catch (_) {}
      if (!mounted || !_sessionActive || epoch != _sessionEpoch) return;
      await Future<void>.delayed(const Duration(milliseconds: 220));
    }

    final int maxAyah = QuranMetadata.getAyahCount(_surah);
    final int rangeEnd = _endAyah.clamp(_startAyah, maxAyah);
    if (nextRepeat < _repeatTarget) {
      _chunkStartWord = 0;
      _lastObservedMatchedWord = -1;
      await _bindPrayerController(_surah, _ayah);
      _promptInFlight = false;
      await _beginCurrentStep(epoch);
    } else if (_ayah < rangeEnd) {
      setState(() {
        _ayah++;
        _currentRepeat = 0;
        _chunkStartWord = 0;
        _lastObservedMatchedWord = -1;
      });
      await _bindPrayerController(_surah, _ayah);
      _promptInFlight = false;
      await _beginCurrentStep(epoch);
    } else if (_loopRange) {
      setState(() {
        _ayah = _startAyah.clamp(1, maxAyah);
        _currentRepeat = 0;
        _chunkStartWord = 0;
        _lastObservedMatchedWord = -1;
      });
      await _bindPrayerController(_surah, _ayah);
      _promptInFlight = false;
      await _beginCurrentStep(epoch);
    } else if (rangeEnd == maxAyah && _surah < 114) {
      // Automatically continue to next Surah Ayah 1 when full Surah finishes!
      final int nextSurah = _surah + 1;
      final int nextMax = QuranMetadata.getAyahCount(nextSurah);
      setState(() {
        _surah = nextSurah;
        _startAyah = 1;
        _endAyah = nextMax;
        _ayah = 1;
        _currentRepeat = 0;
        _chunkStartWord = 0;
        _lastObservedMatchedWord = -1;
      });
      await _preloadSurah(nextSurah);
      await _bindPrayerController(nextSurah, 1);
      _promptInFlight = false;
      await _beginCurrentStep(epoch);
    } else {
      _promptInFlight = false;
      await _stopSession();
      if (mounted) {
        setState(() {
          _statusMessage = isId
              ? 'MasyaAllah! Target ayat selesai dituntun.'
              : 'MashaAllah! Target ayahs completed.';
        });
      }
    }
  }

  Future<void> _triggerManualWhisper() async {
    if (!_sessionActive || _promptInFlight) return;
    final verse = _ctrl?.repository.getVerse(_surah, _ayah);
    if (verse == null || verse.uthmaniWords.isEmpty) return;
    final int nextW = (_lastObservedMatchedWord + 1)
        .clamp(_chunkStartWord, verse.uthmaniWords.length - 1);
    final int endW = math.min(verse.uthmaniWords.length - 1, nextW + 1);
    await _playGuidedPrompt(
      epoch: _sessionEpoch,
      startWord: nextW,
      endWord: endW,
      fullAyah: false,
      isWhisper: true,
    );
  }

  Future<void> _pickQariSheet() async {
    final isId = AppState.instance.isIndonesian;
    const Color emerald = Color(0xFF10B981);
    const Color cyan = Color(0xFF38BDF8);
    String? previewingId;

    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xFF0B1813),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (sheetCtx) => StatefulBuilder(
        builder: (sheetCtx, setSheet) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.2),
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    const Icon(Icons.record_voice_over_rounded,
                        color: cyan, size: 20),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        isId ? 'Pilih Qori Penuntun' : 'Select Guide Qari',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 16,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                    IconButton(
                      onPressed: () {
                        unawaited(QuranAudioService.instance.stop());
                        Navigator.pop(sheetCtx);
                      },
                      icon: const Icon(Icons.close_rounded,
                          color: Color(0xFF94A3B8), size: 20),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Flexible(
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: QariCatalog.all.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 8),
                    itemBuilder: (_, idx) {
                      final q = QariCatalog.all[idx];
                      final bool selected = q.id == _selectedQari.id;
                      final bool isPreviewing = previewingId == q.id;
                      return InkWell(
                        borderRadius: BorderRadius.circular(14),
                        onTap: () {
                          unawaited(QuranAudioService.instance.stop());
                          setState(() => _selectedQari = q);
                          unawaited(QuranAudioService.instance.setQari(q));
                          Navigator.pop(sheetCtx);
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 12, vertical: 10),
                          decoration: BoxDecoration(
                            color: selected
                                ? emerald.withValues(alpha: 0.16)
                                : Colors.white.withValues(alpha: 0.04),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: selected
                                  ? emerald.withValues(alpha: 0.75)
                                  : Colors.white.withValues(alpha: 0.08),
                            ),
                          ),
                          child: Row(
                            children: [
                              Container(
                                width: 34,
                                height: 34,
                                decoration: BoxDecoration(
                                  color: (selected ? emerald : cyan)
                                      .withValues(alpha: 0.16),
                                  shape: BoxShape.circle,
                                ),
                                child: Icon(
                                  selected
                                      ? Icons.check_rounded
                                      : Icons.person_rounded,
                                  color: selected ? emerald : cyan,
                                  size: 18,
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      q.name,
                                      style: TextStyle(
                                        color: Colors.white,
                                        fontSize: 13.5,
                                        fontWeight: selected
                                            ? FontWeight.w800
                                            : FontWeight.w700,
                                      ),
                                    ),
                                    if (q.supportsWordTiming)
                                      Text(
                                        isId
                                            ? 'Direkomendasikan • Presisi Per-Kata ✨'
                                            : 'Recommended • Word-Level Precision ✨',
                                        style: const TextStyle(
                                          color: emerald,
                                          fontSize: 10.5,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                              OutlinedButton.icon(
                                style: OutlinedButton.styleFrom(
                                  foregroundColor:
                                      isPreviewing ? emerald : cyan,
                                  side: BorderSide(
                                    color: (isPreviewing ? emerald : cyan)
                                        .withValues(alpha: 0.45),
                                  ),
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 10, vertical: 6),
                                  visualDensity: VisualDensity.compact,
                                ),
                                onPressed: () async {
                                  final audio = QuranAudioService.instance;
                                  if (isPreviewing) {
                                    await audio.stop();
                                    setSheet(() => previewingId = null);
                                  } else {
                                    setSheet(() => previewingId = q.id);
                                    await audio.setQari(q);
                                    await audio.setPlaybackSpeed(_guideSpeed);
                                    await audio.play(
                                      surah: _surah,
                                      ayah: _ayah,
                                      continuous: false,
                                    );
                                  }
                                },
                                icon: Icon(
                                  isPreviewing
                                      ? Icons.stop_rounded
                                      : Icons.play_arrow_rounded,
                                  size: 16,
                                ),
                                label: Text(
                                  isPreviewing
                                      ? (isId ? 'Stop' : 'Stop')
                                      : (isId ? 'Cek' : 'Test'),
                                  style: const TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _pickSurahAyah() async {
    final isId = AppState.instance.isIndonesian;
    int tempSurah = _surah;
    int tempStart = _startAyah;
    int tempEnd = _endAyah;
    final picked =
        await showDialog<({int surah, int startAyah, int endAyah})>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) {
          final maxAyah = QuranMetadata.getAyahCount(tempSurah);
          if (tempStart > maxAyah) tempStart = 1;
          if (tempEnd > maxAyah) tempEnd = maxAyah;
          if (tempEnd < tempStart) tempEnd = tempStart;
          return AlertDialog(
            backgroundColor: const Color(0xFF0E1B16),
            title: Text(
              isId ? 'Pilih Surah & Rentang Ayat' : 'Select Surah & Ayah Range',
              style: const TextStyle(
                color: Colors.white,
                fontSize: 15.5,
                fontWeight: FontWeight.w800,
              ),
            ),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<int>(
                  initialValue: tempSurah,
                  dropdownColor: const Color(0xFF13261F),
                  style: const TextStyle(color: Colors.white, fontSize: 13),
                  decoration: InputDecoration(
                    labelText: 'Surah',
                    labelStyle: const TextStyle(color: Color(0xFF94A3B8)),
                    enabledBorder: OutlineInputBorder(
                      borderSide: const BorderSide(color: Color(0xFF234136)),
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  items: List.generate(114, (i) {
                    final s = i + 1;
                    return DropdownMenuItem(
                      value: s,
                      child: Text('$s. ${QuranMetadata.getSurahNameArabic(s)}'),
                    );
                  }),
                  onChanged: (v) {
                    if (v != null) {
                      setLocal(() {
                        tempSurah = v;
                        tempStart = 1;
                        tempEnd = QuranMetadata.getAyahCount(v);
                      });
                    }
                  },
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: DropdownButtonFormField<int>(
                        initialValue: tempStart,
                        dropdownColor: const Color(0xFF13261F),
                        style:
                            const TextStyle(color: Colors.white, fontSize: 13),
                        decoration: InputDecoration(
                          labelText: isId ? 'Dari Ayat' : 'From Ayah',
                          labelStyle: const TextStyle(color: Color(0xFF94A3B8)),
                          enabledBorder: OutlineInputBorder(
                            borderSide:
                                const BorderSide(color: Color(0xFF234136)),
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                        items: List.generate(maxAyah, (i) {
                          final a = i + 1;
                          return DropdownMenuItem(
                              value: a, child: Text('Ayat $a'));
                        }),
                        onChanged: (v) {
                          if (v != null) {
                            setLocal(() {
                              tempStart = v;
                              if (tempEnd < tempStart) tempEnd = tempStart;
                            });
                          }
                        },
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: DropdownButtonFormField<int>(
                        initialValue: tempEnd,
                        dropdownColor: const Color(0xFF13261F),
                        style:
                            const TextStyle(color: Colors.white, fontSize: 13),
                        decoration: InputDecoration(
                          labelText: isId ? 'Sampai' : 'To Ayah',
                          labelStyle: const TextStyle(color: Color(0xFF94A3B8)),
                          enabledBorder: OutlineInputBorder(
                            borderSide:
                                const BorderSide(color: Color(0xFF234136)),
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                        items: List.generate(maxAyah - tempStart + 1, (i) {
                          final a = tempStart + i;
                          return DropdownMenuItem(
                              value: a, child: Text('Ayat $a'));
                        }),
                        onChanged: (v) {
                          if (v != null) setLocal(() => tempEnd = v);
                        },
                      ),
                    ),
                  ],
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: Text(isId ? 'Batal' : 'Cancel'),
              ),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFF10B981),
                ),
                onPressed: () => Navigator.pop(
                  ctx,
                  (surah: tempSurah, startAyah: tempStart, endAyah: tempEnd),
                ),
                child: Text(isId ? 'Pilih' : 'Select'),
              ),
            ],
          );
        },
      ),
    );

    if (picked != null && mounted) {
      final wasActive = _sessionActive;
      if (wasActive) await _stopSession();
      setState(() {
        _surah = picked.surah;
        _startAyah = picked.startAyah;
        _endAyah = picked.endAyah;
        _ayah = picked.startAyah;
        _chunkStartWord = 0;
        _currentRepeat = 0;
        _lastObservedMatchedWord = -1;
      });
      await _preloadSurah(_surah);
      if (wasActive && mounted) {
        unawaited(_startSession());
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isId = AppState.instance.isIndonesian;
    final ctrl = _ctrl;
    final Color bg = _pocketOledMode
        ? Colors.black
        : const Color(0xFF071310);
    final Color surface = _pocketOledMode
        ? const Color(0xFF090D0B)
        : const Color(0xFF0E1F1A);
    const Color emerald = Color(0xFF10B981);
    const Color cyan = Color(0xFF38BDF8);
    const Color gold = Color(0xFFF59E0B);

    final String surahName = QuranMetadata.getSurahNameArabic(_surah);
    final int maxAyah = QuranMetadata.getAyahCount(_surah);

    return Scaffold(
      backgroundColor: bg,
      appBar: AppBar(
        backgroundColor: bg,
        foregroundColor: Colors.white,
        elevation: 0,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'AI Voice Guide',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900),
            ),
            Text(
              isId
                  ? 'Tuntunan Baca Al-Qur\'an via Headset • Mode Prayer AI'
                  : 'Headset Quran Voice Guidance • Mode Prayer AI',
              style: const TextStyle(
                fontSize: 10.5,
                color: Color(0xFF94A3B8),
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 4),
            child: Semantics(
              button: true,
              toggled: _accessibilityBlindMode,
              label: isId
                  ? 'Mode Tunanetra tanpa lihat layar'
                  : 'Blind-friendly eyes-free mode',
              child: TextButton.icon(
                key: const ValueKey('voice_guide_blind_mode_btn'),
                style: TextButton.styleFrom(
                  backgroundColor: _accessibilityBlindMode
                      ? gold.withValues(alpha: 0.24)
                      : Colors.white.withValues(alpha: 0.06),
                  foregroundColor: _accessibilityBlindMode
                      ? gold
                      : const Color(0xFFCBD5E1),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                  minimumSize: const Size(0, 34),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                    side: BorderSide(
                      color: _accessibilityBlindMode
                          ? gold.withValues(alpha: 0.75)
                          : Colors.white.withValues(alpha: 0.1),
                    ),
                  ),
                ),
                onPressed: () => unawaited(_toggleAccessibilityBlindMode()),
                icon: const Icon(Icons.accessibility_new_rounded, size: 16),
                label: Text(
                  isId ? 'Tunanetra' : 'Eyes-Free',
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(right: 4),
            child: TextButton.icon(
              key: const ValueKey('voice_guide_drive_mode_btn'),
              style: TextButton.styleFrom(
                backgroundColor: _driveMode
                    ? emerald.withValues(alpha: 0.22)
                    : Colors.white.withValues(alpha: 0.06),
                foregroundColor: _driveMode ? emerald : const Color(0xFFCBD5E1),
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                minimumSize: const Size(0, 34),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                  side: BorderSide(
                    color: _driveMode
                        ? emerald.withValues(alpha: 0.7)
                        : Colors.white.withValues(alpha: 0.1),
                  ),
                ),
              ),
              onPressed: _toggleDriveMode,
              icon: const Icon(Icons.directions_car_rounded, size: 16),
              label: Text(
                _driveMode ? 'Drive ON' : 'Drive',
                style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: _accessibilityBlindMode
            ? _buildBlindCompanionBody(
                isId: isId,
                surahName: surahName,
                maxAyah: maxAyah,
                emerald: emerald,
                cyan: cyan,
                gold: gold,
              )
            : _driveMode
                ? _buildDriveModeBody(
                    isId: isId,
                    surahName: surahName,
                    maxAyah: maxAyah,
                    emerald: emerald,
                    cyan: cyan,
                    gold: gold,
                  )
                : SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Surah / Ayah Selector + Headset Tip Banner
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                decoration: BoxDecoration(
                  color: surface,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: emerald.withValues(alpha: 0.25)),
                ),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: cyan.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Icon(Icons.headset_mic_rounded,
                          color: cyan, size: 20),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '$surahName • ${isId ? 'Ayat' : 'Ayah'} $_ayah (${_startAyah}–${_endAyah.clamp(_startAyah, maxAyah)})',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 14,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          Text(
                            isId
                                ? 'Gunakan headset agar bebas gema & tanpa perlu melihat layar'
                                : 'Use a headset for echo-free, eyes-free guidance',
                            style: const TextStyle(
                              color: Color(0xFF94A3B8),
                              fontSize: 10.5,
                            ),
                          ),
                        ],
                      ),
                    ),
                    TextButton(
                      key: const ValueKey('voice_guide_pick_surah_btn'),
                      onPressed: _pickSurahAyah,
                      child: Text(
                        isId ? 'Ganti' : 'Change',
                        style: const TextStyle(
                          color: emerald,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 10),

              // 3 Guiding Mode Chips
              Wrap(
                spacing: 8,
                runSpacing: 6,
                alignment: WrapAlignment.center,
                children: [
                  _modeChip(
                    mode: VoiceGuideMode.phraseTalqin,
                    label: isId ? 'Talqin 3 Kata' : '3-Word Talqin',
                    icon: Icons.record_voice_over_rounded,
                    color: emerald,
                  ),
                  _modeChip(
                    mode: VoiceGuideMode.ayahRepeat,
                    label: isId ? 'Tuntun 1 Ayat' : 'Full Ayah Guide',
                    icon: Icons.menu_book_rounded,
                    color: cyan,
                  ),
                  _modeChip(
                    mode: VoiceGuideMode.whisperHafalan,
                    label: isId ? 'Bisik Hafalan' : 'Whisper Prompt',
                    icon: Icons.hearing_rounded,
                    color: gold,
                  ),
                ],
              ),

              const SizedBox(height: 12),

              // Main Live Ayah Stage (Mode Prayer HighlightingController Backlight)
              Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: surface,
                  borderRadius: BorderRadius.circular(22),
                  border: Border.all(
                    color: _phase == _VoiceGuidePhase.aiGuiding
                        ? cyan.withValues(alpha: 0.75)
                        : (_phase == _VoiceGuidePhase.userReciting
                            ? emerald.withValues(alpha: 0.75)
                            : (_phase == _VoiceGuidePhase.ayahCompleted
                                ? gold
                                : Colors.white.withValues(alpha: 0.08))),
                    width: 1.5,
                  ),
                ),
                child: Column(
                  children: [
                    // Phase status pill
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 5),
                      decoration: BoxDecoration(
                        color: (_phase == _VoiceGuidePhase.aiGuiding
                                ? cyan
                                : (_phase == _VoiceGuidePhase.ayahCompleted
                                    ? gold
                                    : emerald))
                            .withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            _phase == _VoiceGuidePhase.aiGuiding
                                ? Icons.volume_up_rounded
                                : (_phase == _VoiceGuidePhase.userReciting
                                    ? Icons.mic_rounded
                                    : (_phase == _VoiceGuidePhase.ayahCompleted
                                        ? Icons.check_circle_rounded
                                        : Icons.headset_rounded)),
                            size: 14,
                            color: _phase == _VoiceGuidePhase.aiGuiding
                                ? cyan
                                : (_phase == _VoiceGuidePhase.ayahCompleted
                                    ? gold
                                    : emerald),
                          ),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              _statusMessage ??
                                  (isId
                                      ? 'Tekan Mulai untuk Tuntunan Suara AI'
                                      : 'Press Start for AI Voice Guidance'),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: _phase == _VoiceGuidePhase.aiGuiding
                                    ? cyan
                                    : (_phase == _VoiceGuidePhase.ayahCompleted
                                        ? gold
                                        : emerald),
                                fontSize: 11.5,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),

                    const SizedBox(height: 16),

                    // Live Word-by-Word Ayah Backlight (from Mode Prayer HighlightingController)
                    ListenableBuilder(
                      listenable: Listenable.merge([
                        if (ctrl != null) ctrl.globalRevision,
                        if (ctrl != null) ctrl.activeAyah,
                      ]),
                      builder: (_, __) {
                        final rq.QuranVerse? verse =
                            ctrl?.repository.getVerse(_surah, _ayah);
                        if (verse == null) {
                          return Padding(
                            padding: const EdgeInsets.symmetric(vertical: 18),
                            child: Text(
                              isId
                                  ? 'Memuat ayat Al-Qur\'an...'
                                  : 'Loading Quranic ayah...',
                              style: const TextStyle(color: Color(0xFF94A3B8)),
                            ),
                          );
                        }

                        int lastGreen = -1;
                        if (ctrl != null && ctrl.targetSurah == _surah) {
                          for (int w = 0; w < verse.uthmaniWords.length; w++) {
                            if (ctrl.isWordGreen(_ayah, w, surah: _surah) ||
                                ctrl.isWordYellow(_ayah, w, surah: _surah)) {
                              lastGreen = w;
                            }
                          }
                        }

                        return Directionality(
                          textDirection: TextDirection.rtl,
                          child: Wrap(
                            alignment: WrapAlignment.center,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            spacing: 6,
                            runSpacing: 8,
                            children: [
                              for (int w = 0;
                                  w < verse.uthmaniWords.length;
                                  w++)
                                Builder(builder: (_) {
                                  final bool isGreen = ctrl != null &&
                                      ctrl.targetSurah == _surah &&
                                      (ctrl.isWordGreen(_ayah, w,
                                              surah: _surah) ||
                                          ctrl.isWordYellow(_ayah, w,
                                              surah: _surah));
                                  final bool isRed = ctrl != null &&
                                      ctrl.targetSurah == _surah &&
                                      ctrl.isWordRed(_ayah, w, surah: _surah);
                                  final bool inActiveChunk =
                                      _mode == VoiceGuideMode.phraseTalqin &&
                                          _sessionActive &&
                                          w >= _chunkStartWord &&
                                          w <= _chunkEndWord;
                                  final bool isCurrentFocus = _sessionActive &&
                                      w ==
                                          (lastGreen >= 0
                                              ? math.min(
                                                  verse.uthmaniWords.length - 1,
                                                  lastGreen + 1)
                                              : _chunkStartWord);

                                  final bool hideForBlindTest =
                                      _blindHafalanMode &&
                                          !isGreen &&
                                          !(_phase == _VoiceGuidePhase.aiGuiding &&
                                              isCurrentFocus);
                                  return AnimatedContainer(
                                    duration:
                                        const Duration(milliseconds: 160),
                                    padding: EdgeInsets.symmetric(
                                      horizontal: isCurrentFocus ? 10 : 4,
                                      vertical: 4,
                                    ),
                                    decoration: isCurrentFocus
                                        ? BoxDecoration(
                                            color: (_phase ==
                                                        _VoiceGuidePhase
                                                            .aiGuiding
                                                    ? cyan
                                                    : gold)
                                                .withValues(alpha: 0.24),
                                            borderRadius:
                                                BorderRadius.circular(10),
                                            border: Border.all(
                                              color: (_phase ==
                                                          _VoiceGuidePhase
                                                              .aiGuiding
                                                      ? cyan
                                                      : gold)
                                                  .withValues(alpha: 0.9),
                                            ),
                                          )
                                        : (inActiveChunk
                                            ? BoxDecoration(
                                                color: emerald.withValues(
                                                    alpha: 0.10),
                                                borderRadius:
                                                    BorderRadius.circular(8),
                                              )
                                            : const BoxDecoration(
                                                color: Colors.transparent)),
                                    child: Text(
                                      hideForBlindTest
                                          ? '••••'
                                          : verse.uthmaniWords[w],
                                      style: TextStyle(
                                        fontFamily: 'HafsSmart',
                                        fontSize: isCurrentFocus ? 28 : 25,
                                        height: 1.55,
                                        color: hideForBlindTest
                                            ? Colors.white
                                                .withValues(alpha: 0.18)
                                            : (isRed
                                                ? const Color(0xFFFF6B6B)
                                                : (isGreen
                                                    ? emerald
                                                    : Colors.white.withValues(
                                                        alpha: _pocketOledMode
                                                            ? 0.72
                                                            : 0.95))),
                                      ),
                                    ),
                                  );
                                }),
                              Text(
                                '﴿$_ayah﴾',
                                style: const TextStyle(
                                  fontFamily: 'HafsSmart',
                                  fontSize: 22,
                                  color: gold,
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),

                    const SizedBox(height: 16),

                    // Live Headset Voice Wave Bar
                    if (_sessionActive) ...[
                      SizedBox(
                        width: 210,
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(4),
                          child: LinearProgressIndicator(
                            value: _phase == _VoiceGuidePhase.aiGuiding
                                ? null
                                : _liveMicLevel.clamp(0.05, 1.0),
                            minHeight: 5,
                            backgroundColor:
                                Colors.white.withValues(alpha: 0.08),
                            valueColor: AlwaysStoppedAnimation<Color>(
                              _phase == _VoiceGuidePhase.aiGuiding
                                  ? cyan
                                  : emerald,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),
                    ],

                    if (_errorMessage != null) ...[
                      Text(
                        _errorMessage!,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: Color(0xFFFCA5A5),
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 10),
                    ],

                    // Big Start / Stop + Whisper Prompt + Prev/Next Buttons
                    Wrap(
                      alignment: WrapAlignment.center,
                      spacing: 10,
                      runSpacing: 8,
                      children: [
                        FilledButton.icon(
                          key: const ValueKey('voice_guide_start_btn'),
                          style: FilledButton.styleFrom(
                            backgroundColor: _sessionActive
                                ? const Color(0xFFEF4444)
                                : emerald,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(
                                horizontal: 20, vertical: 12),
                          ),
                          onPressed: _startingSession
                              ? null
                              : () => unawaited(_toggleSession()),
                          icon: Icon(
                            _sessionActive
                                ? Icons.stop_rounded
                                : Icons.headset_mic_rounded,
                            size: 20,
                          ),
                          label: Text(
                            _sessionActive
                                ? (isId ? 'Berhenti' : 'Stop')
                                : (isId
                                    ? 'Mulai Tuntunan AI'
                                    : 'Start AI Guidance'),
                            style: const TextStyle(fontWeight: FontWeight.w800),
                          ),
                        ),
                        if (_sessionActive) ...[
                          OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(
                              foregroundColor: cyan,
                              side: BorderSide(
                                  color: cyan.withValues(alpha: 0.5)),
                            ),
                            onPressed: _promptInFlight
                                ? null
                                : () => unawaited(_triggerManualWhisper()),
                            icon: const Icon(Icons.volume_up_rounded, size: 17),
                            label: Text(
                                isId ? 'Bisikkan Kata' : 'Whisper Next'),
                          ),
                          OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(
                              foregroundColor: emerald,
                              side: BorderSide(
                                  color: emerald.withValues(alpha: 0.5)),
                            ),
                            onPressed: _promptInFlight
                                ? null
                                : () => unawaited(_skipToNextAyah()),
                            icon: const Icon(Icons.skip_next_rounded, size: 17),
                            label: Text(isId ? 'Ayat Berikut' : 'Next Ayah'),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 12),

              // Clean, Minimalist PRO Settings Panel
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: surface,
                  borderRadius: BorderRadius.circular(18),
                  border:
                      Border.all(color: Colors.white.withValues(alpha: 0.08)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Row 1: PRO Qori Penuntun Picker Tile (opens sheet with live audio preview)
                    InkWell(
                      key: const ValueKey('voice_guide_qari_selector'),
                      borderRadius: BorderRadius.circular(12),
                      onTap: () => unawaited(_pickQariSheet()),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 10),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.05),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: cyan.withValues(alpha: 0.30),
                          ),
                        ),
                        child: Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.all(7),
                              decoration: BoxDecoration(
                                color: cyan.withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(9),
                              ),
                              child: const Icon(
                                Icons.record_voice_over_rounded,
                                size: 17,
                                color: cyan,
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    isId ? 'Qori Penuntun' : 'Guide Qari',
                                    style: const TextStyle(
                                      color: Color(0xFF94A3B8),
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  Text(
                                    _selectedQari.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 13,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 9, vertical: 5),
                              decoration: BoxDecoration(
                                color: cyan.withValues(alpha: 0.15),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    isId ? 'Pilih Qori' : 'Change',
                                    style: const TextStyle(
                                      color: cyan,
                                      fontSize: 11,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                  const SizedBox(width: 2),
                                  const Icon(Icons.keyboard_arrow_down_rounded,
                                      size: 16, color: cyan),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),

                    const SizedBox(height: 12),

                    // Row 2: Speed & Repeat (sleek segmented bars)
                    _settingPillRow<double>(
                      label: isId ? 'Kecepatan' : 'Speed',
                      accent: cyan,
                      selected: _guideSpeed,
                      options: const [
                        (value: 0.75, text: '0.75×'),
                        (value: 0.85, text: '0.85×'),
                        (value: 1.0, text: '1.0×'),
                      ],
                      onSelect: (v) => setState(() => _guideSpeed = v),
                    ),
                    const SizedBox(height: 9),
                    _settingPillRow<int>(
                      label: isId ? 'Ulangi Ayat' : 'Repeat',
                      accent: emerald,
                      selected: _repeatTarget,
                      options: const [
                        (value: 1, text: '1×'),
                        (value: 2, text: '2×'),
                        (value: 3, text: '3×'),
                      ],
                      onSelect: (v) => setState(() => _repeatTarget = v),
                    ),
                    if (_mode == VoiceGuideMode.phraseTalqin) ...[
                      const SizedBox(height: 9),
                      _settingPillRow<int>(
                        label: isId ? 'Penggalan' : 'Chunk Size',
                        accent: emerald,
                        selected: _phraseWordsCount,
                        options: [
                          (value: 2, text: isId ? '2 Kata' : '2w'),
                          (value: 3, text: isId ? '3 Kata' : '3w'),
                          (value: 4, text: isId ? '4 Kata' : '4w'),
                          (value: 5, text: isId ? '5 Kata' : '5w'),
                        ],
                        onSelect: (v) => setState(() => _phraseWordsCount = v),
                      ),
                    ],
                    const SizedBox(height: 9),
                    _settingPillRow<int>(
                      label: isId ? 'Jeda Bisikan' : 'Whisper Wait',
                      accent: gold,
                      selected: _whisperDelaySec,
                      options: [
                        (value: 2, text: '2s'),
                        (value: 3, text: '3s'),
                        (value: 5, text: '5s'),
                        (value: 0, text: isId ? 'Mati' : 'Off'),
                      ],
                      onSelect: (v) => setState(() => _whisperDelaySec = v),
                    ),

                    const SizedBox(height: 12),
                    Divider(
                      height: 1,
                      color: Colors.white.withValues(alpha: 0.08),
                    ),
                    const SizedBox(height: 10),

                    // Row 3: Compact Pro Feature Toggles
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        _proTogglePill(
                          icon: Icons.visibility_off_rounded,
                          label: isId ? 'Uji Hafalan' : 'Blind Test',
                          active: _blindHafalanMode,
                          accent: gold,
                          onTap: () => setState(
                              () => _blindHafalanMode = !_blindHafalanMode),
                        ),
                        _proTogglePill(
                          icon: Icons.notifications_active_rounded,
                          label: isId ? 'Nada Chime' : 'Chime',
                          active: _chimeEnabled,
                          accent: cyan,
                          onTap: () =>
                              setState(() => _chimeEnabled = !_chimeEnabled),
                        ),
                        _proTogglePill(
                          icon: Icons.spellcheck_rounded,
                          label: isId ? 'Koreksi Salah' : 'Auto-Correct',
                          active: _autoCorrectRedWord,
                          accent: emerald,
                          onTap: () => setState(
                              () => _autoCorrectRedWord = !_autoCorrectRedWord),
                        ),
                        _proTogglePill(
                          icon: Icons.repeat_rounded,
                          label: isId ? 'Loop Rentang' : 'Loop Range',
                          active: _loopRange,
                          accent: emerald,
                          onTap: () =>
                              setState(() => _loopRange = !_loopRange),
                        ),
                        _proTogglePill(
                          icon: Icons.auto_awesome_rounded,
                          label: isId ? 'Auto-Pindah Surah' : 'Voice Jump',
                          active: _autoVoiceJumpEnabled,
                          accent: cyan,
                          onTap: () => setState(() =>
                              _autoVoiceJumpEnabled = !_autoVoiceJumpEnabled),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildBlindCompanionBody({
    required bool isId,
    required String surahName,
    required int maxAyah,
    required Color emerald,
    required Color cyan,
    required Color gold,
  }) {
    final String modeLabel = switch (_mode) {
      VoiceGuideMode.phraseTalqin =>
        isId ? 'Talqin $_phraseWordsCount Kata' : '$_phraseWordsCount-Word Talqin',
      VoiceGuideMode.ayahRepeat => isId ? 'Tuntun 1 Ayat' : 'Full Ayah Guide',
      VoiceGuideMode.whisperHafalan => isId ? 'Bisik Hafalan' : 'Memory Whisper',
    };
    final Color phaseColor = switch (_phase) {
      _VoiceGuidePhase.aiGuiding => cyan,
      _VoiceGuidePhase.userReciting => emerald,
      _VoiceGuidePhase.ayahCompleted => gold,
      _VoiceGuidePhase.idle => gold,
    };
    final String phaseLabel = switch (_phase) {
      _VoiceGuidePhase.aiGuiding =>
        isId ? 'DENGARKAN QORI' : 'LISTEN TO QARI',
      _VoiceGuidePhase.userReciting =>
        isId ? 'GILIRAN ANDA' : 'YOUR TURN',
      _VoiceGuidePhase.ayahCompleted =>
        isId ? 'AYAT SELESAI' : 'AYAH COMPLETED',
      _VoiceGuidePhase.idle =>
        isId ? 'KETUK 2× MULAI' : 'DOUBLE TAP START',
    };
    final String spokenSummary = isId
        ? 'Mode Tunanetra aktif. Surah $surahName ayat $_ayah dari $maxAyah. $modeLabel. ${_statusMessage ?? phaseLabel}. Ketuk dua kali untuk mulai atau jeda, tekan lama untuk bisik kata, geser kiri atau kanan untuk pindah ayat, geser atas atau bawah untuk ganti mode.'
        : 'Eyes-Free mode active. Surah $surahName ayah $_ayah of $maxAyah. $modeLabel. ${_statusMessage ?? phaseLabel}. Double tap to start or pause, long press to whisper next words, swipe left or right to change ayah, swipe up or down to change mode.';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: Semantics(
            label: spokenSummary,
            liveRegion: true,
            button: true,
            child: GestureDetector(
              key: const ValueKey('voice_guide_blind_gesture_pad'),
              behavior: HitTestBehavior.opaque,
              onDoubleTap: () {
                unawaited(HapticFeedback.heavyImpact());
                unawaited(_toggleSession());
              },
              onLongPress: () {
                unawaited(HapticFeedback.heavyImpact());
                if (_sessionActive) {
                  unawaited(_triggerManualWhisper());
                } else {
                  unawaited(_toggleSession());
                }
              },
              onHorizontalDragEnd: (details) {
                final v = details.primaryVelocity ?? 0.0;
                if (v.abs() < 180) return;
                if (v < 0) {
                  unawaited(_skipToNextAyah());
                } else {
                  unawaited(_skipToPrevAyah());
                }
              },
              onVerticalDragEnd: (details) {
                final v = details.primaryVelocity ?? 0.0;
                if (v.abs() < 180) return;
                _cycleGuideMode(forward: v < 0);
              },
              child: Container(
                margin: const EdgeInsets.fromLTRB(14, 6, 14, 10),
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
                decoration: BoxDecoration(
                  color: const Color(0xFF050A08),
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(
                    color: phaseColor.withValues(alpha: 0.7),
                    width: 2,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: phaseColor.withValues(alpha: 0.16),
                      blurRadius: 24,
                    ),
                  ],
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    // Top status + Surah / Ayah (high contrast for low vision)
                    Column(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 12, vertical: 5),
                          decoration: BoxDecoration(
                            color: gold.withValues(alpha: 0.18),
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(color: gold.withValues(alpha: 0.6)),
                          ),
                          child: Text(
                            '♿ ${isId ? 'MODE TUNANETRA (EYES-FREE)' : 'BLIND-FRIENDLY (EYES-FREE)'} • $modeLabel',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: gold,
                              fontSize: 11,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ),
                        const SizedBox(height: 10),
                        Text(
                          '$surahName • ${isId ? 'Ayat' : 'Ayah'} $_ayah / $maxAyah',
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 22,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ],
                    ),

                    // Huge center tactile ring
                    Column(
                      children: [
                        Container(
                          width: 146,
                          height: 146,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: phaseColor.withValues(alpha: 0.18),
                            border: Border.all(color: phaseColor, width: 3.5),
                            boxShadow: [
                              BoxShadow(
                                color: phaseColor.withValues(alpha: 0.35),
                                blurRadius: 28,
                              ),
                            ],
                          ),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(
                                _sessionActive
                                    ? (_phase == _VoiceGuidePhase.aiGuiding
                                        ? Icons.volume_up_rounded
                                        : Icons.mic_rounded)
                                    : Icons.touch_app_rounded,
                                size: 46,
                                color: Colors.white,
                              ),
                              const SizedBox(height: 6),
                              Padding(
                                padding:
                                    const EdgeInsets.symmetric(horizontal: 10),
                                child: Text(
                                  phaseLabel,
                                  textAlign: TextAlign.center,
                                  maxLines: 2,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w900,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 12),
                        Text(
                          _statusMessage ??
                              (isId
                                  ? 'Ketuk 2× di mana saja untuk mulai tuntunan suara'
                                  : 'Double tap anywhere to start voice guidance'),
                          textAlign: TextAlign.center,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Color(0xFFE2E8F0),
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),

                    // Tactile Gesture Legend
                    Wrap(
                      alignment: WrapAlignment.center,
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        _blindHintChip(
                          isId ? 'Ketuk 2×: Mulai/Stop' : '2× Tap: Start/Stop',
                          emerald,
                        ),
                        _blindHintChip(
                          isId ? 'Tahan: Bisik Kata' : 'Hold: Whisper',
                          cyan,
                        ),
                        _blindHintChip(
                          isId ? 'Geser ◀ ▶: Ayat' : 'Swipe ◀ ▶: Ayah',
                          gold,
                        ),
                        _blindHintChip(
                          isId ? 'Geser ▲ ▼: Mode' : 'Swipe ▲ ▼: Mode',
                          const Color(0xFFA78BFA),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),

        // Accessible Bottom Quick Controls (Bacakan Arti ID + Pilih Qori + Pilih Surah)
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
          child: Row(
            children: [
              Expanded(
                flex: 3,
                child: Semantics(
                  button: true,
                  toggled: _readTranslationAfterAyah,
                  label: isId
                      ? 'Bacakan arti bahasa Indonesia setelah ayat selesai'
                      : 'Read Indonesian translation aloud after ayah',
                  child: SizedBox(
                    height: 52,
                    child: ElevatedButton.icon(
                      key: const ValueKey('voice_guide_read_trans_btn'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: _readTranslationAfterAyah
                            ? emerald
                            : const Color(0xFF13261F),
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                          side: BorderSide(
                            color: _readTranslationAfterAyah
                                ? emerald
                                : Colors.white.withValues(alpha: 0.16),
                          ),
                        ),
                      ),
                      onPressed: () =>
                          unawaited(_toggleReadTranslationAfterAyah()),
                      icon: Icon(
                        _readTranslationAfterAyah
                            ? Icons.record_voice_over_rounded
                            : Icons.translate_rounded,
                        size: 18,
                      ),
                      label: Text(
                        _readTranslationAfterAyah
                            ? (isId ? 'Arti ID: ON' : 'Trans ID: ON')
                            : (isId ? 'Bacakan Arti' : 'Read Trans'),
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                flex: 2,
                child: Semantics(
                  button: true,
                  label: isId ? 'Pilih Qori penuntun' : 'Choose guiding Qari',
                  child: SizedBox(
                    height: 52,
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.white,
                        side: BorderSide(color: cyan.withValues(alpha: 0.5)),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      onPressed: _pickQariSheet,
                      icon: const Icon(Icons.person_rounded, size: 18),
                      label: Text(
                        _selectedQari.shortName,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _blindHintChip(String text, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Text(
        text,
        style: TextStyle(
          color: color,
          fontSize: 11,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }

  Widget _buildDriveModeBody({
    required bool isId,
    required String surahName,
    required int maxAyah,
    required Color emerald,
    required Color cyan,
    required Color gold,
  }) {
    final int rangeEnd = _endAyah.clamp(_startAyah, maxAyah);
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 12, 18, 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Safety reminder pill
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: gold.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: gold.withValues(alpha: 0.45)),
            ),
            child: Row(
              children: [
                Icon(Icons.shield_rounded, color: gold, size: 18),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    isId
                        ? 'Fokus ke jalan — gunakan Bluetooth mobil/headset tanpa menatap layar.'
                        : 'Keep eyes on the road — use car Bluetooth/headset eyes-free.',
                    style: TextStyle(
                      color: gold,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          // Minimal high-contrast status + Surah/Ayah header
          Expanded(
            child: Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: const Color(0xFF0A120F),
                borderRadius: BorderRadius.circular(24),
                border: Border.all(
                  color: _phase == _VoiceGuidePhase.aiGuiding
                      ? cyan.withValues(alpha: 0.75)
                      : (_phase == _VoiceGuidePhase.userReciting
                          ? emerald.withValues(alpha: 0.75)
                          : Colors.white.withValues(alpha: 0.12)),
                  width: 1.8,
                ),
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    _phase == _VoiceGuidePhase.aiGuiding
                        ? Icons.volume_up_rounded
                        : (_phase == _VoiceGuidePhase.userReciting
                            ? Icons.mic_rounded
                            : Icons.directions_car_rounded),
                    size: 46,
                    color: _phase == _VoiceGuidePhase.aiGuiding
                        ? cyan
                        : (_phase == _VoiceGuidePhase.userReciting
                            ? emerald
                            : gold),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    '$surahName • ${isId ? 'Ayat' : 'Ayah'} $_ayah / $rangeEnd',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 22,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    _statusMessage ??
                        (isId
                            ? 'Siap Menuntun — Ketuk Tombol Besar di Bawah'
                            : 'Ready — Tap Large Button Below'),
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: _phase == _VoiceGuidePhase.aiGuiding
                          ? cyan
                          : emerald,
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  if (_sessionActive) ...[
                    const SizedBox(height: 16),
                    SizedBox(
                      width: 220,
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(5),
                        child: LinearProgressIndicator(
                          value: _phase == _VoiceGuidePhase.aiGuiding
                              ? null
                              : _liveMicLevel.clamp(0.06, 1.0),
                          minHeight: 7,
                          backgroundColor:
                              Colors.white.withValues(alpha: 0.08),
                          valueColor: AlwaysStoppedAnimation<Color>(
                            _phase == _VoiceGuidePhase.aiGuiding
                                ? cyan
                                : emerald,
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),

          const SizedBox(height: 16),

          // Giant Eyes-Free Primary Button (Start / Stop)
          SizedBox(
            height: 76,
            child: FilledButton.icon(
              key: const ValueKey('voice_guide_drive_primary_btn'),
              style: FilledButton.styleFrom(
                backgroundColor:
                    _sessionActive ? const Color(0xFFEF4444) : emerald,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(20),
                ),
              ),
              onPressed: _startingSession
                  ? null
                  : () => unawaited(_toggleSession()),
              icon: Icon(
                _sessionActive ? Icons.stop_rounded : Icons.play_arrow_rounded,
                size: 32,
              ),
              label: Text(
                _sessionActive
                    ? (isId ? 'BERHENTI' : 'STOP')
                    : (isId ? 'MULAI TUNTUNAN' : 'START GUIDANCE'),
                style: const TextStyle(
                  fontSize: 19,
                  fontWeight: FontWeight.w900,
                  letterSpacing: 0.6,
                ),
              ),
            ),
          ),

          const SizedBox(height: 12),

          // Giant Secondary Button (Whisper Next Word)
          SizedBox(
            height: 64,
            child: OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                foregroundColor: cyan,
                side: BorderSide(color: cyan.withValues(alpha: 0.6), width: 1.6),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(18),
                ),
              ),
              onPressed: (!_sessionActive || _promptInFlight)
                  ? null
                  : () => unawaited(_triggerManualWhisper()),
              icon: const Icon(Icons.volume_up_rounded, size: 24),
              label: Text(
                isId ? 'BISIKKAN KATA BERIKUTNYA' : 'WHISPER NEXT WORDS',
                style: const TextStyle(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _settingPillRow<T>({
    required String label,
    required Color accent,
    required T selected,
    required List<({T value, String text})> options,
    required ValueChanged<T> onSelect,
  }) {
    return Row(
      children: [
        SizedBox(
          width: 96,
          child: Text(
            label,
            style: const TextStyle(
              color: Color(0xFF94A3B8),
              fontSize: 12,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        Expanded(
          child: Container(
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.04),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: Colors.white.withValues(alpha: 0.07)),
            ),
            child: Row(
              children: options.map((opt) {
                final bool active = opt.value == selected;
                return Expanded(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => onSelect(opt.value),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 150),
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      decoration: BoxDecoration(
                        color: active
                            ? accent.withValues(alpha: 0.22)
                            : Colors.transparent,
                        borderRadius: BorderRadius.circular(7),
                      ),
                      child: Text(
                        opt.text,
                        textAlign: TextAlign.center,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: active ? accent : const Color(0xFF94A3B8),
                          fontSize: 11.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
          ),
        ),
      ],
    );
  }

  Widget _proTogglePill({
    required IconData icon,
    required String label,
    required bool active,
    required Color accent,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        decoration: BoxDecoration(
          color: active
              ? accent.withValues(alpha: 0.18)
              : Colors.white.withValues(alpha: 0.04),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: active
                ? accent.withValues(alpha: 0.65)
                : Colors.white.withValues(alpha: 0.08),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 14,
              color: active ? accent : const Color(0xFF64748B),
            ),
            const SizedBox(width: 5),
            Text(
              label,
              style: TextStyle(
                color: active ? Colors.white : const Color(0xFF94A3B8),
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _modeChip({
    required VoiceGuideMode mode,
    required String label,
    required IconData icon,
    required Color color,
  }) {
    final bool selected = _mode == mode;
    return ChoiceChip(
      avatar: Icon(icon, size: 15, color: selected ? color : const Color(0xFF94A3B8)),
      label: Text(label),
      selected: selected,
      selectedColor: color.withValues(alpha: 0.2),
      backgroundColor: const Color(0xFF0E1F1A),
      labelStyle: TextStyle(
        color: selected ? color : const Color(0xFFCBD5E1),
        fontSize: 11.5,
        fontWeight: FontWeight.w800,
      ),
      side: BorderSide(
        color: selected
            ? color.withValues(alpha: 0.75)
            : Colors.white.withValues(alpha: 0.08),
      ),
      onSelected: (_) {
        setState(() {
          _mode = mode;
          _chunkStartWord = 0;
        });
        if (_sessionActive) {
          unawaited(_beginCurrentStep(_sessionEpoch));
        }
      },
    );
  }
}
