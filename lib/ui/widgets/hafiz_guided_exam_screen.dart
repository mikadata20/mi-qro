import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:record/record.dart';

import '../../audio/hafiz_celebration_sound.dart';
import '../../audio/maqam_tone_synthesizer.dart';
import '../../audio/quran_audio_service.dart';
import '../../core/app_state.dart';
import '../../core/hafiz_guided_session_store.dart';
import '../../core/hafiz_program_service.dart';
import '../../core/hafiz_srs_service.dart';
import '../../core/highlighting_controller.dart';
import 'dialogs/quran_tafsir_chat_sheet.dart';
import 'hafiz_celebration_widgets.dart';

/// **Step 3: Uji Setoran per Ayat + Hasil Uji AI & Bandingkan Suara (Kamu vs Qari)**.
///
/// Uses a **single-mic 16kHz PCM pipeline** that simultaneously:
/// 1. Feeds mi-qro's existing on-device Sherpa-ONNX Arabic ASR (`HighlightingController`)
///    for REAL word-level memorization accuracy scoring (not just duration guessing!).
/// 2. Records the user's exact vocal clip per ayah into lightweight mono WAV bytes
///    so the Results screen lets the user (or parent/teacher) compare **Kamu vs Qari**
///    audio side-by-side per ayah!
class HafizGuidedExamScreen extends StatefulWidget {
  final HighlightingController controller;
  final int surah;
  final int startAyah;
  final int endAyah;
  final VoidCallback? onOpenMhqExam;

  const HafizGuidedExamScreen({
    super.key,
    required this.controller,
    required this.surah,
    required this.startAyah,
    required this.endAyah,
    this.onOpenMhqExam,
  });

  static Future<void> show(
    BuildContext context, {
    required HighlightingController controller,
    required int surah,
    required int startAyah,
    required int endAyah,
    VoidCallback? onOpenMhqExam,
  }) {
    return Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => HafizGuidedExamScreen(
          controller: controller,
          surah: surah,
          startAyah: startAyah,
          endAyah: endAyah,
          onOpenMhqExam: onOpenMhqExam,
        ),
      ),
    );
  }

  @override
  State<HafizGuidedExamScreen> createState() => _HafizGuidedExamScreenState();
}

class _HafizGuidedExamScreenState extends State<HafizGuidedExamScreen> {
  final QuranAudioService _audio = QuranAudioService.instance;
  final MaqamToneSynthesizer _synth = MaqamToneSynthesizer.instance;
  final HafizSrsService _srs = HafizSrsService.instance;
  final HafizGuidedSessionStore _store = HafizGuidedSessionStore.instance;

  late int _surah;
  late int _startAyah;
  late int _endAyah;
  late int _activeAyah;

  bool _showingResults = false;
  int? _playingUserResultAyah;
  int? _celebrationAyahNum;
  int? _celebrationAyahScore;
  bool _playedResultsFanfare = false;

  // Per-ayah hints used during current ayah
  // 0 = hidden, 1 = opening (2 words), 2 = full ayah
  int _revealedTextMode = 0;
  bool _peekedFull = false;
  bool _peekedOpening = false;
  bool _playedFull = false;
  bool _playedOpening = false;

  // Collected results keyed by ayah number
  final Map<int, GuidedAyahTestResult> _resultsByAyah = {};

  // Active single-mic recording + Sherpa ASR state
  AudioRecorder? _recorder;
  StreamSubscription<Uint8List>? _micSub;
  final Float32List _asrChunkBuf = Float32List(7680); // 480ms @ 16kHz
  int _asrChunkFill = 0;
  final List<int> _recordedPcm = <int>[];
  final Set<int> _liveAiMatchedWords = <int>{};
  bool _isRecording = false;
  bool _isStartingMic = false;
  bool _aiEngineActive = false;
  bool _ctrlListenerAttached = false;
  double _liveLevel = 0.0;
  DateTime? _recStartedAt;
  Timer? _recClock;
  int _recElapsedSec = 0;
  String? _bannerNotice;

  @override
  void initState() {
    super.initState();
    _surah = widget.surah;
    final maxA = QuranMetadata.getAyahCount(_surah).clamp(1, 286);
    _startAyah = widget.startAyah.clamp(1, maxA);
    _endAyah = widget.endAyah.clamp(_startAyah, maxA);
    _activeAyah = _startAyah;
    unawaited(HafizCelebrationSound.instance.ensureLoaded());
    unawaited(
      _store.recordActivity(
        surah: _surah,
        startAyah: _startAyah,
        endAyah: _endAyah,
        stepMode: 'uji',
      ),
    );
  }

  @override
  void dispose() {
    unawaited(_stopRecording(saveResult: false));
    unawaited(_audio.stop());
    unawaited(_synth.stop());
    super.dispose();
  }

  bool get _isId => AppState.instance.isIndonesian;

  int get _totalAyahs => (_endAyah - _startAyah + 1).clamp(1, 286);

  String _surahName(int s) {
    final meta = widget.controller.repository.surahMetadata;
    if (s >= 1 && s <= meta.length) return meta[s - 1].surahNameEn;
    return QuranMetadata.getSurahNameEnglish(s);
  }

  List<String> _wordsFor(int surah, int ayah) {
    return widget.controller.repository.getVerse(surah, ayah)?.uthmaniWords ??
        const <String>[];
  }

  double _estimateQariDurationSec(List<String> words) {
    // Average Murattal recitation cadence ~0.95s/word (minimum 3.0s)
    return math.max(3.0, words.length * 0.95);
  }

  void _selectAyah(int ayah) {
    if (_isRecording) return;
    final clamped = ayah.clamp(_startAyah, _endAyah);
    HapticFeedback.selectionClick();
    unawaited(_audio.stop());
    setState(() {
      _activeAyah = clamped;
      _revealedTextMode = 0;
      _peekedFull = false;
      _peekedOpening = false;
      _playedFull = false;
      _playedOpening = false;
      _liveAiMatchedWords.clear();
      _bannerNotice = null;
    });
  }

  Future<void> _toggleRecordAyah() async {
    if (_isRecording) {
      await _stopRecording(saveResult: true);
      return;
    }
    if (_isStartingMic) return;

    HapticFeedback.mediumImpact();
    await _audio.stop();
    await _synth.stop();
    setState(() {
      _isStartingMic = true;
      _bannerNotice = null;
      _revealedTextMode = 0; // Hide text while testing memorization!
      _liveAiMatchedWords.clear();
    });

    try {
      // 1. Try ensuring existing Sherpa-ONNX Arabic AI model is ready
      bool aiReady = false;
      final ensureAi = AppState.instance.onPracticeStudioEnsureAiReady;
      if (ensureAi != null) {
        try {
          aiReady = await ensureAi(context);
        } catch (_) {
          aiReady = false;
        }
      }
      if (!mounted) return;

      // 2. Open single 16kHz PCM microphone stream
      final rec = AudioRecorder();
      final allowed = await rec.hasPermission();
      if (!allowed) {
        await rec.dispose();
        if (mounted) {
          setState(() {
            _isStartingMic = false;
            _bannerNotice = _isId
                ? 'Izin mikrofon ditolak. Aktifkan izin mikrofon untuk merekam hafalan.'
                : 'Microphone permission denied.';
          });
        }
        return;
      }

      Stream<Uint8List> stream;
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

      if (!mounted) {
        await rec.stop();
        await rec.dispose();
        return;
      }

      // 3. Bind HighlightingController if AI model is ready
      _aiEngineActive = aiReady;
      if (_aiEngineActive) {
        final ctrl = widget.controller;
        await ctrl.setTargetSurah(
          _surah,
          preserveOtherSurahStates: false,
          clearTargetSurah: true,
        );
        ctrl.setManualAyah(_surah, _activeAyah);
        ctrl.startRecordingSession();
        if (!_ctrlListenerAttached) {
          ctrl.globalRevision.addListener(_onAsrWordTick);
          _ctrlListenerAttached = true;
        }
      }

      _recorder = rec;
      _recordedPcm.clear();
      _asrChunkFill = 0;
      _isRecording = true;
      _isStartingMic = false;
      _recStartedAt = DateTime.now();
      _recElapsedSec = 0;

      _recClock?.cancel();
      _recClock = Timer.periodic(const Duration(seconds: 1), (_) {
        if (!mounted || !_isRecording) return;
        setState(() => _recElapsedSec++);
        if (_recElapsedSec >= 90) {
          unawaited(_stopRecording(saveResult: true));
        }
      });

      // Single-mic listener: simultaneously records PCM WAV AND feeds Sherpa-ONNX ASR!
      _micSub = stream.listen(
        (bytes) {
          if (!mounted || !_isRecording || bytes.length < 4) return;
          final aligned = bytes.offsetInBytes % 2 != 0
              ? Uint8List.fromList(bytes)
              : bytes;
          final bd = ByteData.sublistView(aligned);
          final samples = aligned.lengthInBytes ~/ 2;
          double sumSq = 0.0;
          final bool keepRecording = _recordedPcm.length < 16000 * 90;
          for (int i = 0; i < samples; i++) {
            final int16Val = bd.getInt16(i * 2, Endian.little);
            if (keepRecording) _recordedPcm.add(int16Val);
            final s = int16Val / 32768.0;
            sumSq += s * s;
            if (_aiEngineActive) {
              _asrChunkBuf[_asrChunkFill++] = s;
              if (_asrChunkFill >= _asrChunkBuf.length) {
                AppState.instance.onPracticeStudioAsrFeedChunk?.call(
                  Float32List.fromList(_asrChunkBuf),
                );
                _asrChunkFill = 0;
              }
            }
          }
          final rms = math.sqrt(sumSq / math.max(1, samples));
          final lvl = (rms * 5.0).clamp(0.0, 1.0);
          if ((lvl - _liveLevel).abs() > 0.06) {
            setState(() => _liveLevel = lvl);
          }
        },
        onError: (_) => unawaited(_stopRecording(saveResult: false)),
      );

      if (mounted) setState(() {});
    } catch (e) {
      await _stopRecording(saveResult: false);
      if (mounted) {
        setState(() {
          _isStartingMic = false;
          _bannerNotice = 'Mic error: $e';
        });
      }
    }
  }

  void _onAsrWordTick() {
    if (!mounted || !_isRecording || !_aiEngineActive) return;
    final words = _wordsFor(_surah, _activeAyah);
    bool changed = false;
    for (int i = 0; i < words.length; i++) {
      if (widget.controller.isWordRead(_activeAyah, i, surah: _surah)) {
        if (_liveAiMatchedWords.add(i)) {
          changed = true;
        }
      }
    }
    if (changed) {
      // Gentle silent haptic per matched word so the recorded WAV clip stays clean
      HapticFeedback.selectionClick();
      setState(() {});
    }
  }

  Future<void> _stopRecording({required bool saveResult}) async {
    final wasRecording = _isRecording;
    _isRecording = false;
    _isStartingMic = false;
    _liveLevel = 0.0;
    _recClock?.cancel();
    _recClock = null;

    if (_ctrlListenerAttached) {
      widget.controller.globalRevision.removeListener(_onAsrWordTick);
      _ctrlListenerAttached = false;
    }

    try {
      await _micSub?.cancel();
    } catch (_) {}
    _micSub = null;

    final rec = _recorder;
    _recorder = null;
    if (rec != null) {
      try {
        await rec.stop();
        await rec.dispose();
      } catch (_) {}
    }

    if (!saveResult || !wasRecording) {
      if (mounted) setState(() {});
      return;
    }

    final words = _wordsFor(_surah, _activeAyah);
    // Final pass reading controller word matches
    if (_aiEngineActive) {
      for (int i = 0; i < words.length; i++) {
        if (widget.controller.isWordRead(_activeAyah, i, surah: _surah)) {
          _liveAiMatchedWords.add(i);
        }
      }
    }

    Uint8List? wavBytes;
    double durSec = _recStartedAt != null
        ? DateTime.now().difference(_recStartedAt!).inMilliseconds / 1000.0
        : _recElapsedSec.toDouble();
    if (_recordedPcm.length >= 1600) {
      final pcm = Int16List.fromList(_recordedPcm);
      wavBytes = MaqamToneSynthesizer.encodeWavMono16(pcm, sampleRate: 16000);
      durSec = pcm.length / 16000.0;
    }

    final hinted = <int>{};
    if (_peekedFull) {
      for (int i = 0; i < words.length; i++) {
        hinted.add(i);
      }
    } else if (_peekedOpening) {
      for (int i = 0; i < math.min(2, words.length); i++) {
        hinted.add(i);
      }
    }

    final result = GuidedAyahTestResult(
      surah: _surah,
      ayah: _activeAyah,
      words: words,
      aiMatchedWordIndices: Set<int>.from(_liveAiMatchedWords),
      hintedWordIndices: hinted,
      usedAiScoring: _aiEngineActive,
      peekedFullAyah: _peekedFull,
      peekedOpening: _peekedOpening,
      playedFullAudio: _playedFull,
      playedOpeningAudio: _playedOpening,
      userDurationSec: durSec,
      estimatedQariSec: _estimateQariDurationSec(words),
      recordedWavBytes: wavBytes,
    );

    _resultsByAyah[_activeAyah] = result;

    if (!mounted) return;
    final bool celebrate = result.accuracyPercent >= 80;
    if (celebrate) {
      HapticFeedback.heavyImpact();
      unawaited(HafizCelebrationSound.instance.playAyahCompleteChime());
    } else {
      HapticFeedback.mediumImpact();
    }
    setState(() {
      if (celebrate) {
        _celebrationAyahNum = _activeAyah;
        _celebrationAyahScore = result.accuracyPercent;
      }
      if (_activeAyah < _endAyah) {
        _bannerNotice = _isId
            ? '✅ Ayat $_activeAyah direkam (${result.accuracyPercent}%). Tekan "Ayat Berikutnya" atau pilih nomor ayat.'
            : '✅ Ayah $_activeAyah recorded (${result.accuracyPercent}%). Tap "Next Ayah" to continue.';
      } else {
        _bannerNotice = _isId
            ? '🎉 Semua ayat selesai direkam! Tekan "Lihat Hasil Uji" di bawah.'
            : '🎉 Block recorded! Tap "View Results" below.';
      }
    });
  }

  void _openResultsView() {
    HapticFeedback.selectionClick();
    unawaited(_audio.stop());
    final results = _orderedResults;
    final avgScore = results.isEmpty
        ? 0
        : (results.fold<int>(0, (s, r) => s + r.accuracyPercent) /
                results.length)
            .round()
            .clamp(0, 100);
    if (avgScore >= 70 && !_playedResultsFanfare) {
      _playedResultsFanfare = true;
      HapticFeedback.heavyImpact();
      unawaited(HafizCelebrationSound.instance.playBlockTriumphFanfare());
    }
    setState(() {
      _celebrationAyahNum = null;
      _celebrationAyahScore = null;
      _showingResults = true;
    });
  }

  Future<void> _showQariPicker() async {
    final c = AppState.instance.colors;
    final isDark = AppState.instance.isDarkMode;
    final picked = await showModalBottomSheet<QariReciter>(
      context: context,
      backgroundColor: c.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) {
        final cur = _audio.selectedQariNotifier.value;
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  _isId ? 'Pilih Qari Pembanding' : 'Select Reference Qari',
                  style: TextStyle(
                    color: c.text,
                    fontSize: 15.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 10),
                for (final q in QariCatalog.all)
                  ListTile(
                    dense: true,
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12)),
                    tileColor: q.id == cur.id
                        ? const Color(0xFF10B981)
                            .withValues(alpha: isDark ? 0.2 : 0.12)
                        : null,
                    leading: Icon(
                      q.id == cur.id
                          ? Icons.check_circle_rounded
                          : Icons.headphones_rounded,
                      color:
                          q.id == cur.id ? const Color(0xFF10B981) : c.muted,
                    ),
                    title: Text(q.name,
                        style: TextStyle(
                            color: c.text, fontWeight: FontWeight.w700)),
                    onTap: () => Navigator.of(ctx).pop(q),
                  ),
              ],
            ),
          ),
        );
      },
    );
    if (picked != null) {
      await _audio.setQari(picked);
      if (mounted) setState(() {});
    }
  }

  Future<void> _playUserRecording(GuidedAyahTestResult res) async {
    final wav = res.recordedWavBytes;
    if (wav == null || wav.isEmpty) return;
    HapticFeedback.selectionClick();
    await _audio.stop();
    if (_synth.isPlaying && _playingUserResultAyah == res.ayah) {
      await _synth.stop();
      setState(() => _playingUserResultAyah = null);
      return;
    }
    setState(() => _playingUserResultAyah = res.ayah);
    await _synth.playWavBytes(
      wav,
      onCompleted: () {
        if (mounted) setState(() => _playingUserResultAyah = null);
      },
    );
  }

  Future<void> _saveResultsAndFinish() async {
    HapticFeedback.mediumImpact();
    await _audio.stop();
    await _synth.stop();

    final results = _orderedResults;
    if (results.isEmpty) {
      if (mounted) Navigator.of(context).pop();
      return;
    }

    final avgScore = (results.fold<int>(0, (s, r) => s + r.accuracyPercent) /
            results.length)
        .round()
        .clamp(0, 100);
    final totalStars = results.fold<int>(0, (s, r) => s + r.starsEarned);

    // 1. Register / update 3-Track SRS unit with real score
    await _srs.ensureLoaded();
    final unitId = 'u_${_surah}_${_startAyah}_$_endAyah';
    if (!_srs.units.any((u) => u.id == unitId)) {
      await _srs.addUnit(
        surah: _surah,
        startAyah: _startAyah,
        endAyah: _endAyah,
        initialStrength: avgScore,
      );
    }
    await _srs.recordReview(unitId, avgScore);

    // 2. Log AI-detected missed words to weak-spot heatmap
    for (final r in results) {
      for (final wIdx in r.missedWordIndices.take(4)) {
        if (wIdx >= 0 && wIdx < r.words.length) {
          await _srs.recordWordMistake(
            r.surah,
            r.ayah,
            wIdx,
            wordText: r.words[wIdx],
          );
        }
      }
    }

    // 3. Update HafizProgramService if matching today's mission
    final prog = HafizProgramService.instance;
    String? programMsg;
    if (prog.isEnrolled) {
      final m = prog.todayMission;
      if (m.surah == _surah &&
          m.startAyah <= _endAyah &&
          m.endAyah >= _startAyah) {
        programMsg = await prog.recordTodayTasmiResult(avgScore, isId: _isId);
      }
    }

    // 4. Save stars & block completion to Guided Session Store
    await _store.recordActivity(
      surah: _surah,
      startAyah: _startAyah,
      endAyah: _endAyah,
      stepMode: 'uji',
      addStars: math.max(2, totalStars),
      markBlockCompleted: avgScore >= 75,
    );

    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          programMsg ??
              (_isId
                  ? '✅ Tersimpan! Skor $avgScore% • +${math.max(2, totalStars)} ⭐ masuk jadwal SRS'
                  : '✅ Saved! Score $avgScore% • +${math.max(2, totalStars)} ⭐ synced to SRS'),
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
        backgroundColor: const Color(0xFF059669),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 3),
      ),
    );
    Navigator.of(context).pop();
  }

  List<GuidedAyahTestResult> get _orderedResults {
    final list = _resultsByAyah.values.toList()
      ..sort((a, b) => a.ayah.compareTo(b.ayah));
    return list;
  }

  String _fmtSec(double sec) {
    final total = math.max(0, sec.round());
    final m = (total ~/ 60).toString().padLeft(2, '0');
    final s = (total % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    final c = AppState.instance.colors;
    final isDark = AppState.instance.isDarkMode;
    return Scaffold(
      backgroundColor:
          isDark ? const Color(0xFF081418) : const Color(0xFFF3F8FC),
      body: Stack(
        children: [
          SafeArea(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 680),
                child: _showingResults
                    ? _buildResultsView(c, isDark)
                    : _buildExamRecordingView(c, isDark),
              ),
            ),
          ),
          if (_celebrationAyahNum != null && !_showingResults)
            Positioned.fill(
              child: HafizAyahCelebrationOverlay(
                ayahNumber: _celebrationAyahNum!,
                accuracyPercent: _celebrationAyahScore,
                starsEarned: (_celebrationAyahScore ?? 0) >= 90 ? 2 : 1,
                isId: _isId,
                hasNextAyah: _activeAyah < _endAyah,
                onContinue: () {
                  setState(() {
                    _celebrationAyahNum = null;
                    _celebrationAyahScore = null;
                  });
                  if (_activeAyah < _endAyah) {
                    _selectAyah(_activeAyah + 1);
                  } else {
                    _openResultsView();
                  }
                },
                onDismiss: () {
                  setState(() {
                    _celebrationAyahNum = null;
                    _celebrationAyahScore = null;
                  });
                },
              ),
            ),
        ],
      ),
    );
  }

  Widget _sfxToggleBtn(ThemeColors c, bool isDark) {
    return ValueListenableBuilder<bool>(
      valueListenable: HafizCelebrationSound.instance.sfxEnabledNotifier,
      builder: (_, sfxOn, __) {
        return InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: () {
            HapticFeedback.selectionClick();
            unawaited(HafizCelebrationSound.instance.toggleSfx());
          },
          child: Container(
            padding: const EdgeInsets.all(7),
            decoration: BoxDecoration(
              color: sfxOn
                  ? const Color(0xFFF59E0B).withValues(alpha: 0.16)
                  : (isDark
                      ? Colors.white.withValues(alpha: 0.06)
                      : Colors.white),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: sfxOn
                    ? const Color(0xFFF59E0B).withValues(alpha: 0.6)
                    : c.border.withValues(alpha: 0.35),
              ),
            ),
            child: Icon(
              sfxOn ? Icons.volume_up_rounded : Icons.volume_off_rounded,
              size: 16,
              color: sfxOn ? const Color(0xFFD97706) : c.muted,
            ),
          ),
        );
      },
    );
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // PHASE 1: PER-AYAH MEMORIZATION TEST (STEPPER + 4 HINTS + RECORD AI)
  // ═══════════════════════════════════════════════════════════════════════════

  Widget _buildExamRecordingView(ThemeColors c, bool isDark) {
    final words = _wordsFor(_surah, _activeAyah);
    final recordedCount = _resultsByAyah.length;
    final currentRecorded = _resultsByAyah.containsKey(_activeAyah);
    final teal = const Color(0xFF0D9488);

    return Column(
      children: [
        // Top Header
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
          child: Row(
            children: [
              _roundBackBtn(
                isDark: isDark,
                c: c,
                onTap: () => Navigator.of(context).pop(),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${_surahName(_surah)}  ${QuranMetadata.getSurahNameArabic(_surah)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: c.text,
                        fontSize: 15.5,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    Text(
                      _isId
                          ? 'Hafalan · rekam & uji AI per ayat, tanpa teks'
                          : 'Test · record & AI-score per ayah, no text',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: c.muted,
                        fontSize: 11.2,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              if (widget.onOpenMhqExam != null) ...[
                InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: () {
                    HapticFeedback.selectionClick();
                    final cb = widget.onOpenMhqExam!;
                    Navigator.of(context).pop();
                    WidgetsBinding.instance.addPostFrameCallback((_) => cb());
                  },
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
                    decoration: BoxDecoration(
                      color: const Color(0xFF6366F1)
                          .withValues(alpha: isDark ? 0.24 : 0.12),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: const Color(0xFF6366F1)
                            .withValues(alpha: isDark ? 0.55 : 0.35),
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.emoji_events_rounded,
                          size: 13.5,
                          color: isDark
                              ? const Color(0xFFA5B4FC)
                              : const Color(0xFF4F46E5),
                        ),
                        const SizedBox(width: 4),
                        Text(
                          'MHQ',
                          style: TextStyle(
                            color: isDark
                                ? const Color(0xFFA5B4FC)
                                : const Color(0xFF4F46E5),
                            fontSize: 11.2,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 6),
              ],
              _sfxToggleBtn(c, isDark),
              const SizedBox(width: 6),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: teal.withValues(alpha: isDark ? 0.22 : 0.12),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Text(
                  '$_totalAyahs ${_isId ? "ayat" : "ayahs"}',
                  style: TextStyle(
                    color: isDark ? const Color(0xFF5EEAD4) : teal,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
        ),

        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(14, 6, 14, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Instruction Banner
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  decoration: BoxDecoration(
                    color: teal.withValues(alpha: isDark ? 0.16 : 0.10),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: teal.withValues(alpha: 0.3)),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.visibility_off_outlined,
                          size: 18, color: teal),
                      const SizedBox(width: 9),
                      Expanded(
                        child: Text(
                          _isId
                              ? 'Lafalkan dari ingatan. Rekam satu ayat, AI akan menilai per kata, lalu tekan Ayat berikutnya.'
                              : 'Recite from memory. Record one ayah, AI checks every word, then continue.',
                          style: TextStyle(
                            color: isDark
                                ? const Color(0xFF99F6E4)
                                : const Color(0xFF115E59),
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            height: 1.35,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),

                // Stepper Header + Legend
                Row(
                  children: [
                    Text(
                      _isId ? 'NOMOR AYAT' : 'AYAH NUMBER',
                      style: TextStyle(
                        color: c.muted,
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.9,
                      ),
                    ),
                    const Spacer(),
                    Text(
                      '$recordedCount/$_totalAyahs ${_isId ? "direkam" : "recorded"}',
                      style: TextStyle(
                        color: c.textSecondary,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    _legendDot(
                        c.border.withValues(alpha: 0.45),
                        _isId ? 'Belum' : 'Pending',
                        c),
                    const SizedBox(width: 12),
                    _legendDot(
                        const Color(0xFFF59E0B),
                        _isId ? 'Sekarang' : 'Current',
                        c),
                    const SizedBox(width: 12),
                    _legendDot(
                        teal, _isId ? 'Sudah direkam' : 'Recorded', c),
                  ],
                ),
                const SizedBox(height: 10),

                // Numbered Ayah Tiles
                SizedBox(
                  height: 52,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: _totalAyahs,
                    separatorBuilder: (_, __) => const SizedBox(width: 8),
                    itemBuilder: (_, idx) {
                      final ayahNum = _startAyah + idx;
                      final isCur = ayahNum == _activeAyah;
                      final isDone = _resultsByAyah.containsKey(ayahNum);
                      return InkWell(
                        borderRadius: BorderRadius.circular(14),
                        onTap: () => _selectAyah(ayahNum),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 160),
                          width: 48,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: isCur
                                ? (isDark
                                    ? const Color(0xFFF59E0B)
                                        .withValues(alpha: 0.24)
                                    : const Color(0xFFFEF3C7))
                                : isDone
                                    ? teal.withValues(
                                        alpha: isDark ? 0.28 : 0.16)
                                    : (isDark
                                        ? Colors.white.withValues(alpha: 0.06)
                                        : Colors.white),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: isCur
                                  ? const Color(0xFFF59E0B)
                                  : isDone
                                      ? teal
                                      : c.border.withValues(alpha: 0.3),
                              width: isCur ? 1.8 : 1.0,
                            ),
                          ),
                          child: Text(
                            '$ayahNum',
                            style: TextStyle(
                              color: isCur
                                  ? (isDark
                                      ? const Color(0xFFFDE68A)
                                      : const Color(0xFFB45309))
                                  : isDone
                                      ? (isDark
                                          ? const Color(0xFF5EEAD4)
                                          : teal)
                                      : c.text,
                              fontSize: 15,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
                const SizedBox(height: 14),

                // Main Hidden / Peeked Ayah Card
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: isDark ? const Color(0xFF102029) : Colors.white,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: _isRecording
                          ? const Color(0xFFEF4444)
                          : _revealedTextMode > 0
                              ? const Color(0xFFF59E0B)
                              : c.border.withValues(alpha: 0.3),
                      width: (_isRecording || _revealedTextMode > 0) ? 1.6 : 1.0,
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Text(
                            _revealedTextMode == 1
                                ? '${_isId ? "AWALAN AYAT" : "OPENING AYAH"} $_activeAyah'
                                : '${_isId ? "TEKS AYAT" : "AYAH"} $_activeAyah',
                            style: TextStyle(
                              color: _revealedTextMode > 0
                                  ? const Color(0xFFD97706)
                                  : c.muted,
                              fontSize: 11.2,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.6,
                            ),
                          ),
                          const Spacer(),
                          if (_revealedTextMode > 0)
                            InkWell(
                              onTap: () =>
                                  setState(() => _revealedTextMode = 0),
                              child: Icon(Icons.close_rounded,
                                  size: 18, color: c.muted),
                            )
                          else if (currentRecorded)
                            Text(
                              '✓ ${_resultsByAyah[_activeAyah]!.accuracyPercent}%',
                              style: TextStyle(
                                color: teal,
                                fontSize: 12,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      if (_revealedTextMode == 2) ...[
                        Directionality(
                          textDirection: TextDirection.rtl,
                          child: Text(
                            words.join(' '),
                            textAlign: TextAlign.right,
                            style: TextStyle(
                              fontFamily: QuranTypography.quranWordsFont,
                              fontFamilyFallback: const ['AmiriQuran', 'Amiri'],
                              color: c.text,
                              fontSize: 27,
                              height: 1.9,
                            ),
                          ),
                        ),
                      ] else if (_revealedTextMode == 1) ...[
                        Directionality(
                          textDirection: TextDirection.rtl,
                          child: Text(
                            '${words.take(2).join(' ')}  ...',
                            textAlign: TextAlign.right,
                            style: TextStyle(
                              fontFamily: QuranTypography.quranWordsFont,
                              fontFamilyFallback: const ['AmiriQuran', 'Amiri'],
                              color: c.text,
                              fontSize: 27,
                              height: 1.9,
                            ),
                          ),
                        ),
                      ] else if (_isRecording) ...[
                        Column(
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Container(
                                  width: 10,
                                  height: 10,
                                  decoration: const BoxDecoration(
                                    color: Color(0xFFEF4444),
                                    shape: BoxShape.circle,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  '${_isId ? "Merekam & Menilai AI" : "Recording & AI Scoring"} · ${_fmtSec(_recElapsedSec.toDouble())}',
                                  style: const TextStyle(
                                    color: Color(0xFFEF4444),
                                    fontWeight: FontWeight.w800,
                                    fontSize: 13.5,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 12),
                            ClipRRect(
                              borderRadius: BorderRadius.circular(8),
                              child: LinearProgressIndicator(
                                value: _liveLevel.clamp(0.08, 1.0),
                                minHeight: 8,
                                backgroundColor:
                                    c.border.withValues(alpha: 0.25),
                                valueColor: const AlwaysStoppedAnimation<Color>(
                                    Color(0xFFEF4444)),
                              ),
                            ),
                            if (_aiEngineActive && words.isNotEmpty) ...[
                              const SizedBox(height: 12),
                              // Anonymous progress dots (no text spoilers!)
                              Wrap(
                                spacing: 5,
                                runSpacing: 5,
                                alignment: WrapAlignment.center,
                                children: List.generate(words.length, (i) {
                                  final hit = _liveAiMatchedWords.contains(i);
                                  return Container(
                                    width: 10,
                                    height: 10,
                                    decoration: BoxDecoration(
                                      color: hit
                                          ? const Color(0xFF10B981)
                                          : c.border.withValues(alpha: 0.35),
                                      shape: BoxShape.circle,
                                    ),
                                  );
                                }),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                '${_liveAiMatchedWords.length}/${words.length} ${_isId ? "kata terdeteksi AI" : "words matched by AI"}',
                                style: TextStyle(
                                  color: c.muted,
                                  fontSize: 11.2,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ] else ...[
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          child: Column(
                            children: [
                              Icon(
                                currentRecorded
                                    ? Icons.check_circle_rounded
                                    : Icons.lock_outline_rounded,
                                size: 32,
                                color: currentRecorded ? teal : c.muted,
                              ),
                              const SizedBox(height: 6),
                              Text(
                                currentRecorded
                                    ? (_isId
                                        ? 'Ayat $_activeAyah sudah direkam! Kamu bisa rekam ulang atau lanjut.'
                                        : 'Ayah $_activeAyah recorded! Re-record or continue.')
                                    : (_isId
                                        ? 'Teks disembunyikan untuk uji hafalan'
                                        : 'Text hidden for memory recall'),
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  color: c.textSecondary,
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                ),

                if (_bannerNotice != null) ...[
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 12, vertical: 8),
                    decoration: BoxDecoration(
                      color: teal.withValues(alpha: isDark ? 0.16 : 0.10),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      _bannerNotice!,
                      style: TextStyle(
                        color: c.text,
                        fontSize: 11.8,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 14),

                // BANTUAN Header + Qari Picker Pill
                Row(
                  children: [
                    Text(
                      _isId ? 'BANTUAN' : 'ASSISTANCE',
                      style: TextStyle(
                        color: c.muted,
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.9,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 7, vertical: 2),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF59E0B)
                            .withValues(alpha: isDark ? 0.22 : 0.14),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        '${_isId ? "Ayat" : "Ayah"} $_activeAyah',
                        style: const TextStyle(
                          color: Color(0xFFD97706),
                          fontSize: 10.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    const Spacer(),
                    ValueListenableBuilder<QariReciter>(
                      valueListenable: _audio.selectedQariNotifier,
                      builder: (_, qari, __) {
                        return InkWell(
                          borderRadius: BorderRadius.circular(16),
                          onTap: _showQariPicker,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 9, vertical: 4),
                            decoration: BoxDecoration(
                              color: isDark
                                  ? Colors.white.withValues(alpha: 0.08)
                                  : Colors.white,
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(
                                  color: c.border.withValues(alpha: 0.35)),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.headphones_rounded,
                                    size: 13.5, color: teal),
                                const SizedBox(width: 4),
                                Text(
                                  '${qari.shortName} ›',
                                  style: TextStyle(
                                    color: c.text,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 9),

                // 2x2 Assistance Grid: Play Ayat | Lihat Ayat / Play Awalan | Lihat Awalan
                Row(
                  children: [
                    Expanded(
                      child: _assistBtn(
                        icon: Icons.play_arrow_rounded,
                        label: _isId ? 'Putar ayat' : 'Play ayah',
                        active: _playedFull,
                        teal: teal,
                        c: c,
                        isDark: isDark,
                        onTap: _isRecording
                            ? null
                            : () {
                                HapticFeedback.selectionClick();
                                setState(() => _playedFull = true);
                                unawaited(
                                  _audio.play(
                                    surah: _surah,
                                    ayah: _activeAyah,
                                    continuous: false,
                                  ),
                                );
                              },
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _assistBtn(
                        icon: Icons.visibility_rounded,
                        label: _isId ? 'Lihat ayat' : 'Show ayah',
                        active: _revealedTextMode == 2,
                        filledWhenActive: true,
                        teal: teal,
                        c: c,
                        isDark: isDark,
                        onTap: _isRecording
                            ? null
                            : () {
                                HapticFeedback.selectionClick();
                                setState(() {
                                  if (_revealedTextMode == 2) {
                                    _revealedTextMode = 0;
                                  } else {
                                    _revealedTextMode = 2;
                                    _peekedFull = true;
                                  }
                                });
                              },
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: _assistBtn(
                        icon: Icons.fast_forward_rounded,
                        label: _isId ? 'Putar awalan' : 'Play opening',
                        active: _playedOpening,
                        teal: teal,
                        c: c,
                        isDark: isDark,
                        onTap: _isRecording
                            ? null
                            : () {
                                HapticFeedback.selectionClick();
                                setState(() => _playedOpening = true);
                                final endW =
                                    math.min(1, math.max(0, words.length - 1));
                                unawaited(
                                  _audio.playWord(
                                    surah: _surah,
                                    ayah: _activeAyah,
                                    wordIndex: 0,
                                    endWordIndex: endW,
                                  ),
                                );
                              },
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _assistBtn(
                        icon: Icons.remove_red_eye_outlined,
                        label: _isId ? 'Lihat awalan' : 'Show opening',
                        active: _revealedTextMode == 1,
                        teal: teal,
                        c: c,
                        isDark: isDark,
                        onTap: _isRecording
                            ? null
                            : () {
                                HapticFeedback.selectionClick();
                                setState(() {
                                  if (_revealedTextMode == 1) {
                                    _revealedTextMode = 0;
                                  } else {
                                    _revealedTextMode = 1;
                                    _peekedOpening = true;
                                  }
                                });
                              },
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),

        // Bottom Record / Next / Results Action Bar
        Container(
          padding: const EdgeInsets.fromLTRB(14, 8, 14, 14),
          decoration: BoxDecoration(
            color: c.surface,
            border: Border(
              top: BorderSide(color: c.border.withValues(alpha: 0.2)),
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Expanded(
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: _isRecording
                            ? const Color(0xFFEF4444)
                            : teal,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                        ),
                      ),
                      onPressed: _isStartingMic ? null : _toggleRecordAyah,
                      icon: Icon(
                        _isRecording ? Icons.stop_rounded : Icons.mic_rounded,
                        size: 21,
                      ),
                      label: Text(
                        _isStartingMic
                            ? (_isId ? 'Menyiapkan...' : 'Starting...')
                            : _isRecording
                                ? (_isId
                                    ? 'Selesai Rekam (${_fmtSec(_recElapsedSec.toDouble())})'
                                    : 'Stop Recording (${_fmtSec(_recElapsedSec.toDouble())})')
                                : (currentRecorded
                                    ? (_isId
                                        ? 'Rekam Ulang Ayat $_activeAyah'
                                        : 'Re-record Ayah $_activeAyah')
                                    : (_isId
                                        ? 'Rekam Hafalanmu'
                                        : 'Record Recitation')),
                        style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 14,
                        ),
                      ),
                    ),
                  ),
                  if (!_isRecording && currentRecorded && _activeAyah < _endAyah) ...[
                    const SizedBox(width: 8),
                    FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFF0EA5E9),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(
                            horizontal: 14, vertical: 14),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16)),
                      ),
                      onPressed: () => _selectAyah(_activeAyah + 1),
                      child: Text(
                        _isId ? 'Lanjut →' : 'Next →',
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                    ),
                  ],
                ],
              ),
              if (!_isRecording && recordedCount > 0) ...[
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: teal,
                      side: BorderSide(color: teal.withValues(alpha: 0.6)),
                      padding: const EdgeInsets.symmetric(vertical: 11),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    onPressed: _openResultsView,
                    icon: const Icon(Icons.assessment_rounded, size: 18),
                    label: Text(
                      _isId
                          ? 'Lihat Hasil Uji ($recordedCount/$_totalAyahs ayat) →'
                          : 'View Results ($recordedCount/$_totalAyahs ayahs) →',
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // PHASE 2: HASIL UJI AI & PERBANDINGAN SUARA PER AYAT (KAMU VS QARI)
  // ═══════════════════════════════════════════════════════════════════════════

  Widget _buildResultsView(ThemeColors c, bool isDark) {
    final results = _orderedResults;
    final teal = const Color(0xFF0D9488);
    final avgScore = results.isEmpty
        ? 0
        : (results.fold<int>(0, (s, r) => s + r.accuracyPercent) /
                results.length)
            .round()
            .clamp(0, 100);
    final totalUserSec =
        results.fold<double>(0.0, (s, r) => s + r.userDurationSec);
    final totalQariSec =
        results.fold<double>(0.0, (s, r) => s + r.estimatedQariSec);
    final anyAi = results.any((r) => r.usedAiScoring);

    final String feedbackTitle;
    if (avgScore >= 90) {
      feedbackTitle = _isId
          ? 'MasyaAllah, bacaanmu sudah sangat lancar! ✨'
          : 'MashaAllah, your recitation is fluent! ✨';
    } else if (avgScore >= 70) {
      feedbackTitle = _isId
          ? 'Bagus! Tinggal poles sedikit bagian yang bertanda merah.'
          : 'Great job! Polish the highlighted words below.';
    } else {
      feedbackTitle = _isId
          ? 'Semangat! Dengarkan Qari di bawah lalu ulangi lagi.'
          : 'Keep going! Compare with the Qari below and retry.';
    }

    return Column(
      children: [
        // Header
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
          child: Row(
            children: [
              _roundBackBtn(
                isDark: isDark,
                c: c,
                onTap: () {
                  unawaited(_audio.stop());
                  unawaited(_synth.stop());
                  setState(() => _showingResults = false);
                },
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _isId ? 'Hasil Uji' : 'Test Results',
                      style: TextStyle(
                        color: c.text,
                        fontSize: 16,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    Text(
                      '${_surahName(_surah)} · ${_isId ? "koreksi bacaan per ayat" : "per-ayah review"}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: c.muted,
                        fontSize: 11.4,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              _sfxToggleBtn(c, isDark),
              const SizedBox(width: 6),
              ValueListenableBuilder<QariReciter>(
                valueListenable: _audio.selectedQariNotifier,
                builder: (_, qari, __) {
                  return InkWell(
                    borderRadius: BorderRadius.circular(18),
                    onTap: _showQariPicker,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(
                        color: teal.withValues(alpha: isDark ? 0.22 : 0.12),
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(color: teal.withValues(alpha: 0.4)),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.headphones_rounded,
                              size: 14, color: teal),
                          const SizedBox(width: 4),
                          Text(
                            '${qari.shortName} ›',
                            style: TextStyle(
                              color: isDark ? const Color(0xFF5EEAD4) : teal,
                              fontSize: 11.2,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ],
          ),
        ),

        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(14, 8, 14, 20),
            children: [
              // Overall Score Card
              Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: isDark ? const Color(0xFF102029) : Colors.white,
                  borderRadius: BorderRadius.circular(22),
                  border: Border.all(color: c.border.withValues(alpha: 0.25)),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black
                          .withValues(alpha: isDark ? 0.22 : 0.05),
                      blurRadius: 14,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: Column(
                  children: [
                    if (avgScore >= 45) ...[
                      HafizResultsCelebrationBanner(
                        scorePercent: avgScore,
                        isId: _isId,
                      ),
                      const SizedBox(height: 6),
                    ],
                    Text(
                      anyAi
                          ? (_isId
                              ? 'Akurasi Bacaan AI (Sherpa-ONNX)'
                              : 'AI Word Accuracy (Sherpa-ONNX)')
                          : (_isId ? 'Cakupan Bacaan' : 'Recitation Coverage'),
                      style: TextStyle(
                        color: c.muted,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '$avgScore%',
                      style: TextStyle(
                        color: avgScore >= 80
                            ? teal
                            : (avgScore >= 60
                                ? const Color(0xFFF59E0B)
                                : const Color(0xFFEF4444)),
                        fontSize: 44,
                        fontWeight: FontWeight.w900,
                        letterSpacing: -1.0,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 6),
                      decoration: BoxDecoration(
                        color: teal.withValues(alpha: isDark ? 0.2 : 0.11),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: teal.withValues(alpha: 0.35)),
                      ),
                      child: Text(
                        '✓ ${_isId ? "Bacaanmu" : "Yours"} ${_fmtSec(totalUserSec)} · Qari ${_fmtSec(totalQariSec)}',
                        style: TextStyle(
                          color: isDark ? const Color(0xFF5EEAD4) : teal,
                          fontSize: 12.2,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      feedbackTitle,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: c.text,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      anyAi
                          ? (_isId
                              ? 'Hijau = terbaca tepat AI · Kuning = bantuan · Merah = perlu diulang. Bandingkan rekamanmu vs Qari di bawah untuk koreksi tajwid.'
                              : 'Green = AI matched · Amber = hinted · Red = review. Compare your voice vs Qari below for tajweed check.')
                          : (_isId
                              ? 'Mode offline tanpa model AI: skor dihitung dari cakupan durasi. Putar rekamanmu vs Qari di bawah untuk koreksi bersama orang tua/guru.'
                              : 'Offline fallback without AI model: compare your recording vs Qari below.'),
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: c.muted,
                        fontSize: 11,
                        height: 1.4,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),

              Text(
                _isId ? 'KOREKSI PER AYAT' : 'PER-AYAH REVIEW',
                style: TextStyle(
                  color: c.muted,
                  fontSize: 11.2,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1.0,
                ),
              ),
              const SizedBox(height: 10),

              for (final res in results) ...[
                _buildPerAyahResultCard(res, teal, c, isDark),
                const SizedBox(height: 12),
              ],
            ],
          ),
        ),

        // Bottom Sticky Bar: Rekam ulang | Simpan & selesai →
        Container(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 14),
          decoration: BoxDecoration(
            color: c.surface,
            border: Border(
              top: BorderSide(color: c.border.withValues(alpha: 0.22)),
            ),
          ),
          child: Row(
            children: [
              Expanded(
                flex: 4,
                child: OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: c.text,
                    side: BorderSide(color: c.border.withValues(alpha: 0.4)),
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16)),
                  ),
                  onPressed: () {
                    HapticFeedback.selectionClick();
                    unawaited(_audio.stop());
                    unawaited(_synth.stop());
                    setState(() => _showingResults = false);
                  },
                  child: Text(
                    _isId ? 'Rekam ulang' : 'Retry',
                    style: const TextStyle(
                        fontWeight: FontWeight.w800, fontSize: 13.5),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                flex: 6,
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: teal,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16)),
                  ),
                  onPressed: _saveResultsAndFinish,
                  child: Text(
                    _isId ? 'Simpan & selesai →' : 'Save & finish →',
                    style: const TextStyle(
                        fontWeight: FontWeight.w800, fontSize: 14),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildPerAyahResultCard(
    GuidedAyahTestResult res,
    Color teal,
    ThemeColors c,
    bool isDark,
  ) {
    final pct = res.accuracyPercent;
    final badgeColor = pct >= 80
        ? teal
        : (pct >= 60 ? const Color(0xFFF59E0B) : const Color(0xFFEF4444));
    final hasUserWav = res.recordedWavBytes != null &&
        res.recordedWavBytes!.isNotEmpty;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF102029) : Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: c.border.withValues(alpha: 0.25)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Ayah Number Badge + Score Pill
          Row(
            children: [
              Container(
                width: 28,
                height: 28,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: teal,
                  borderRadius: BorderRadius.circular(9),
                ),
                child: Text(
                  '${res.ayah}',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Text(
                  '${_isId ? "Ayat" : "Ayah"} ${res.ayah}',
                  style: TextStyle(
                    color: c.text,
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                decoration: BoxDecoration(
                  color: badgeColor.withValues(alpha: isDark ? 0.22 : 0.12),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: badgeColor.withValues(alpha: 0.4)),
                ),
                child: Text(
                  '✓ $pct%',
                  style: TextStyle(
                    color: badgeColor,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),

          // Arabic Text Card with Per-Word AI Accuracy Coloring
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
            decoration: BoxDecoration(
              color: teal.withValues(alpha: isDark ? 0.14 : 0.08),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: teal.withValues(alpha: 0.28)),
            ),
            child: Directionality(
              textDirection: TextDirection.rtl,
              child: Wrap(
                alignment: WrapAlignment.center,
                spacing: 6,
                runSpacing: 6,
                children: List.generate(res.words.length, (i) {
                  final matched = res.aiMatchedWordIndices.contains(i);
                  final hinted = res.hintedWordIndices.contains(i);
                  Color? wordBg;
                  Color wordColor = c.text;
                  if (res.usedAiScoring) {
                    if (matched && !hinted) {
                      wordBg = const Color(0xFF10B981)
                          .withValues(alpha: isDark ? 0.24 : 0.16);
                    } else if (hinted) {
                      wordBg = const Color(0xFFF59E0B)
                          .withValues(alpha: isDark ? 0.24 : 0.18);
                    } else {
                      wordBg = const Color(0xFFEF4444)
                          .withValues(alpha: isDark ? 0.22 : 0.14);
                      wordColor = isDark
                          ? const Color(0xFFFCA5A5)
                          : const Color(0xFFB91C1C);
                    }
                  }
                  return Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: wordBg,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      res.words[i],
                      style: TextStyle(
                        fontFamily: QuranTypography.quranWordsFont,
                        fontFamilyFallback: const ['AmiriQuran', 'Amiri'],
                        color: wordColor,
                        fontSize: 25,
                        height: 1.8,
                      ),
                    ),
                  );
                }),
              ),
            ),
          ),
          const SizedBox(height: 12),

          // Player 1: "Kamu" (User Recorded Audio)
          if (hasUserWav)
            ValueListenableBuilder<bool>(
              valueListenable: _synth.isPlayingNotifier,
              builder: (_, playingAny, __) {
                final playingThis =
                    playingAny && _playingUserResultAyah == res.ayah;
                return ValueListenableBuilder<double>(
                  valueListenable: _synth.playbackProgressNotifier,
                  builder: (_, prog, __) {
                    final barVal = playingThis ? prog.clamp(0.0, 1.0) : 0.0;
                    return Row(
                      children: [
                        SizedBox(
                          width: 44,
                          child: Text(
                            _isId ? 'Kamu' : 'You',
                            style: TextStyle(
                              color: c.textSecondary,
                              fontSize: 11.8,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        Expanded(
                          child: InkWell(
                            borderRadius: BorderRadius.circular(14),
                            onTap: () => _playUserRecording(res),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 12, vertical: 9),
                              decoration: BoxDecoration(
                                color: isDark
                                    ? const Color(0xFF273540)
                                    : const Color(0xFF78716C),
                                borderRadius: BorderRadius.circular(14),
                              ),
                              child: Row(
                                children: [
                                  Icon(
                                    playingThis
                                        ? Icons.pause_rounded
                                        : Icons.play_arrow_rounded,
                                    color: Colors.white,
                                    size: 20,
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: ClipRRect(
                                      borderRadius: BorderRadius.circular(6),
                                      child: LinearProgressIndicator(
                                        value: barVal,
                                        minHeight: 5,
                                        backgroundColor:
                                            Colors.white.withValues(alpha: 0.28),
                                        valueColor:
                                            const AlwaysStoppedAnimation<Color>(
                                                Colors.white),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Text(
                                    _fmtSec(res.userDurationSec),
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                    );
                  },
                );
              },
            ),
          if (hasUserWav) const SizedBox(height: 8),

          // Player 2: "Qari" (Reference Murottal Audio)
          ValueListenableBuilder<int>(
            valueListenable: _audio.audioEventRevisionNotifier,
            builder: (_, __, ___) {
              final qariPlayingThis = _audio.isPlaying &&
                  _audio.activeSurah == res.surah &&
                  _audio.activeAyah == res.ayah;
              return Row(
                children: [
                  SizedBox(
                    width: 44,
                    child: Text(
                      'Qari',
                      style: TextStyle(
                        color: c.textSecondary,
                        fontSize: 11.8,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  Expanded(
                    child: InkWell(
                      borderRadius: BorderRadius.circular(14),
                      onTap: () {
                        HapticFeedback.selectionClick();
                        unawaited(_synth.stop());
                        if (qariPlayingThis) {
                          unawaited(_audio.stop());
                        } else {
                          unawaited(
                            _audio.play(
                              surah: res.surah,
                              ayah: res.ayah,
                              continuous: false,
                            ),
                          );
                        }
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 10),
                        decoration: BoxDecoration(
                          color: isDark
                              ? Colors.white.withValues(alpha: 0.06)
                              : const Color(0xFFF8FAFC),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: qariPlayingThis
                                ? teal
                                : c.border.withValues(alpha: 0.35),
                          ),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              qariPlayingThis
                                  ? Icons.stop_rounded
                                  : Icons.play_arrow_rounded,
                              color: teal,
                              size: 19,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                qariPlayingThis
                                    ? (_isId
                                        ? 'Memutar Qari...'
                                        : 'Playing Qari...')
                                    : (_isId
                                        ? 'Dengar qari ayat ini'
                                        : 'Listen to Qari for this ayah'),
                                style: TextStyle(
                                  color: c.text,
                                  fontSize: 12.2,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              );
            },
          ),

          // Optional 1-tap AI Ustadz Tajweed/Tafsir Help for this Ayah
          const SizedBox(height: 6),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              style: TextButton.styleFrom(
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              onPressed: () {
                unawaited(
                  QuranTafsirChatSheet.show(
                    context,
                    contextSurah: res.surah,
                    contextAyah: res.ayah,
                    initialQuestion: _isId
                        ? 'Jelaskan hukum tajwid penting & makna singkat ${_surahName(res.surah)} ayat ${res.ayah} agar mudah dihafal'
                        : 'Explain key tajweed and brief meaning of ${_surahName(res.surah)} ayah ${res.ayah} to help memorize',
                  ),
                );
              },
              icon: const Icon(Icons.auto_awesome_rounded,
                  size: 14, color: Color(0xFF10B981)),
              label: Text(
                _isId ? 'Tanya Tajwid & Makna AI' : 'Ask AI Tajweed & Meaning',
                style: const TextStyle(
                  color: Color(0xFF10B981),
                  fontSize: 11.2,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _assistBtn({
    required IconData icon,
    required String label,
    required bool active,
    bool filledWhenActive = false,
    required Color teal,
    required ThemeColors c,
    required bool isDark,
    required VoidCallback? onTap,
  }) {
    final filled = active && filledWhenActive;
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        decoration: BoxDecoration(
          color: filled
              ? teal
              : (isDark ? const Color(0xFF102029) : Colors.white),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: active ? teal : c.border.withValues(alpha: 0.35),
          ),
        ),
        child: Row(
          children: [
            Container(
              width: 26,
              height: 26,
              decoration: BoxDecoration(
                color: filled
                    ? Colors.white.withValues(alpha: 0.22)
                    : teal.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Icon(
                icon,
                size: 16,
                color: filled ? Colors.white : teal,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: filled ? Colors.white : c.text,
                  fontSize: 12.2,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _legendDot(Color color, String label, ThemeColors c) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 11,
          height: 11,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(3.5),
          ),
        ),
        const SizedBox(width: 4),
        Text(
          label,
          style: TextStyle(
            color: c.muted,
            fontSize: 11,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
  }

  Widget _roundBackBtn({
    required bool isDark,
    required ThemeColors c,
    required VoidCallback onTap,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: Container(
        width: 38,
        height: 38,
        decoration: BoxDecoration(
          color: isDark ? Colors.white.withValues(alpha: 0.08) : Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: c.border.withValues(alpha: 0.3)),
        ),
        child: Icon(Icons.chevron_left_rounded, color: c.text, size: 22),
      ),
    );
  }
}
