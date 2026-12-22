import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:record/record.dart';

import '../../audio/hafiz_celebration_sound.dart';
import '../../audio/quran_audio_service.dart';
import '../../core/app_state.dart';
import '../../core/hafiz_guided_session_store.dart';
import '../../core/hafiz_program_service.dart';
import '../../core/hafiz_srs_service.dart';
import '../../core/highlighting_controller.dart';
import 'hafiz_celebration_widgets.dart';
import 'hafiz_guided_exam_screen.dart';

/// **Step 2: Latih Bertahap — Ziyadah vs Murojaah + AI Progressive Word Reveal**.
///
/// Phase A: Friendly Mode Selector (Ziyadah = new blocks, Murojaah = review blocks,
///          plus "Terakhir Kamu Latih" 1-tap resume).
/// Phase B: Interactive Voice-Driven Progressive Reveal powered by mi-qro's existing
///          on-device Sherpa-ONNX Arabic ASR (`HighlightingController`) + Auto-Talqin 2-word whisper.
class HafizGuidedPracticeScreen extends StatefulWidget {
  final HighlightingController controller;
  final int initialSurah;
  final int initialStartAyah;
  final int initialEndAyah;
  final String initialMode; // 'ziyadah' | 'murojaah'
  final bool autoEnterDrill;

  const HafizGuidedPracticeScreen({
    super.key,
    required this.controller,
    required this.initialSurah,
    required this.initialStartAyah,
    required this.initialEndAyah,
    this.initialMode = 'ziyadah',
    this.autoEnterDrill = false,
  });

  static Future<void> show(
    BuildContext context, {
    required HighlightingController controller,
    required int surah,
    required int startAyah,
    required int endAyah,
    String mode = 'ziyadah',
    bool autoEnterDrill = false,
  }) {
    return Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => HafizGuidedPracticeScreen(
          controller: controller,
          initialSurah: surah,
          initialStartAyah: startAyah,
          initialEndAyah: endAyah,
          initialMode: mode,
          autoEnterDrill: autoEnterDrill,
        ),
      ),
    );
  }

  @override
  State<HafizGuidedPracticeScreen> createState() =>
      _HafizGuidedPracticeScreenState();
}

class _HafizGuidedPracticeScreenState extends State<HafizGuidedPracticeScreen> {
  final HafizSrsService _srs = HafizSrsService.instance;
  final HafizGuidedSessionStore _store = HafizGuidedSessionStore.instance;
  final QuranAudioService _audio = QuranAudioService.instance;

  bool _inDrill = false;
  late String _mode; // 'ziyadah' | 'murojaah'
  late int _surah;
  late int _startAyah;
  late int _endAyah;
  late int _activeAyah;

  // Mask level: 0 = full mask (words reveal as spoken), 1 = first word visible, 2 = full text
  int _maskLevel = 0;
  bool _autoTalqin = true;
  final bool _autoAdvance = true;
  bool _showAyahCelebration = false;
  String? _celebratedAyahKey;
  Timer? _autoAdvanceTimer;
  final Set<int> _manualRevealedWords = <int>{};
  final Set<int> _aiMatchedWords = <int>{};

  // Single-mic Sherpa-ONNX ASR state
  AudioRecorder? _recorder;
  StreamSubscription<Uint8List>? _micSub;
  final Float32List _asrChunkBuf = Float32List(7680); // 480ms @ 16kHz
  int _asrChunkFill = 0;
  bool _listening = false;
  bool _startingMic = false;
  bool _ctrlListenerAttached = false;
  double _liveMicLevel = 0.0;
  String? _statusMsg;
  Timer? _stallTimer;
  DateTime _lastProgressAt = DateTime.now();
  DateTime _lastWhisperAt = DateTime.fromMillisecondsSinceEpoch(0);

  @override
  void initState() {
    super.initState();
    _mode = widget.initialMode;
    _surah = widget.initialSurah;
    final maxA = QuranMetadata.getAyahCount(_surah).clamp(1, 286);
    _startAyah = widget.initialStartAyah.clamp(1, maxA);
    _endAyah = widget.initialEndAyah.clamp(_startAyah, maxA);
    _activeAyah = _startAyah;
    _inDrill = widget.autoEnterDrill;
    unawaited(_srs.ensureLoaded());
    unawaited(_store.ensureLoaded());
    unawaited(HafizCelebrationSound.instance.ensureLoaded());
  }

  @override
  void dispose() {
    _autoAdvanceTimer?.cancel();
    unawaited(_stopVoiceDrill());
    unawaited(_audio.stop());
    super.dispose();
  }

  bool get _isId => AppState.instance.isIndonesian;

  String _surahName(int s) {
    final meta = widget.controller.repository.surahMetadata;
    if (s >= 1 && s <= meta.length) return meta[s - 1].surahNameEn;
    return QuranMetadata.getSurahNameEnglish(s);
  }

  List<String> _wordsFor(int surah, int ayah) {
    return widget.controller.repository.getVerse(surah, ayah)?.uthmaniWords ??
        const <String>[];
  }

  void _enterDrill({
    required String mode,
    required int surah,
    required int startAyah,
    required int endAyah,
  }) {
    HapticFeedback.selectionClick();
    final maxA = QuranMetadata.getAyahCount(surah).clamp(1, 286);
    final sA = startAyah.clamp(1, maxA);
    final eA = endAyah.clamp(sA, maxA);
    setState(() {
      _mode = mode;
      _surah = surah;
      _startAyah = sA;
      _endAyah = eA;
      _activeAyah = sA;
      _maskLevel = mode == 'murojaah' ? 0 : 1;
      _manualRevealedWords.clear();
      _aiMatchedWords.clear();
      _showAyahCelebration = false;
      _celebratedAyahKey = null;
      _autoAdvanceTimer?.cancel();
      _statusMsg = null;
      _inDrill = true;
    });
    unawaited(
      _store.recordActivity(
        surah: surah,
        startAyah: sA,
        endAyah: eA,
        stepMode: mode,
      ),
    );
  }

  Future<void> _toggleVoiceDrill() async {
    if (_listening || _startingMic) {
      await _stopVoiceDrill();
    } else {
      await _startVoiceDrill();
    }
  }

  Future<void> _startVoiceDrill() async {
    if (_startingMic || _listening) return;
    HapticFeedback.mediumImpact();
    await _audio.stop();
    setState(() {
      _startingMic = true;
      _statusMsg = _isId
          ? 'Menyiapkan AI Deteksi Suara...'
          : 'Preparing On-Device AI Voice...';
    });

    try {
      // 1. Ensure existing Sherpa-ONNX model is ready
      final ensureAi = AppState.instance.onPracticeStudioEnsureAiReady;
      if (ensureAi != null) {
        final ok = await ensureAi(context);
        if (!mounted) return;
        if (!ok) {
          setState(() {
            _startingMic = false;
            _statusMsg = _isId
                ? 'Model AI belum aktif. Kamu tetap bisa ketuk kata untuk membuka manual.'
                : 'AI model not active yet. You can still tap words to reveal manually.';
          });
          return;
        }
      }

      // 2. Start single 16kHz PCM mic stream
      final rec = AudioRecorder();
      final allowed = await rec.hasPermission();
      if (!allowed) {
        await rec.dispose();
        if (mounted) {
          setState(() {
            _startingMic = false;
            _statusMsg = _isId
                ? 'Izin mikrofon ditolak. Aktifkan izin mic di pengaturan.'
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

      // 3. Bind existing HighlightingController to active Surah & Ayah
      final ctrl = widget.controller;
      await ctrl.setTargetSurah(
        _surah,
        preserveOtherSurahStates: false,
        clearTargetSurah: true,
      );
      ctrl.setManualAyah(_surah, _activeAyah);
      ctrl.startRecordingSession();
      if (!_ctrlListenerAttached) {
        ctrl.globalRevision.addListener(_onAsrTick);
        _ctrlListenerAttached = true;
      }

      _recorder = rec;
      _asrChunkFill = 0;
      _listening = true;
      _startingMic = false;
      _lastProgressAt = DateTime.now();

      _micSub = stream.listen(
        (bytes) {
          if (!mounted || !_listening || bytes.length < 4) return;
          final aligned = bytes.offsetInBytes % 2 != 0
              ? Uint8List.fromList(bytes)
              : bytes;
          final bd = ByteData.sublistView(aligned);
          final samples = aligned.lengthInBytes ~/ 2;
          double sumSq = 0.0;
          for (int i = 0; i < samples; i++) {
            final s = bd.getInt16(i * 2, Endian.little) / 32768.0;
            sumSq += s * s;
            _asrChunkBuf[_asrChunkFill++] = s;
            if (_asrChunkFill >= _asrChunkBuf.length) {
              AppState.instance.onPracticeStudioAsrFeedChunk?.call(
                Float32List.fromList(_asrChunkBuf),
              );
              _asrChunkFill = 0;
            }
          }
          final rms = math.sqrt(sumSq / math.max(1, samples));
          final lvl = (rms * 5.0).clamp(0.0, 1.0);
          if ((lvl - _liveMicLevel).abs() > 0.06) {
            setState(() => _liveMicLevel = lvl);
          }
        },
        onError: (_) => unawaited(_stopVoiceDrill()),
      );

      // 4. Auto-Talqin 2-word whisper watchdog when stalled > 4.5s
      _stallTimer?.cancel();
      _stallTimer = Timer.periodic(
        const Duration(seconds: 1),
        (_) => _checkAutoTalqin(),
      );

      if (mounted) {
        setState(() {
          _statusMsg = _isId
              ? 'Mendengarkan... bacakan Ayat $_activeAyah dengan suara jelas!'
              : 'Listening... recite Ayah $_activeAyah clearly!';
        });
      }
    } catch (e) {
      await _stopVoiceDrill();
      if (mounted) {
        setState(() {
          _startingMic = false;
          _statusMsg = 'Mic error: $e';
        });
      }
    }
  }

  void _onAsrTick() {
    if (!mounted || !_listening) return;
    final words = _wordsFor(_surah, _activeAyah);
    int newlyMatched = 0;
    for (int i = 0; i < words.length; i++) {
      if (widget.controller.isWordRead(_activeAyah, i, surah: _surah)) {
        if (_aiMatchedWords.add(i)) {
          newlyMatched++;
          _lastProgressAt = DateTime.now();
        }
      }
    }
    if (newlyMatched > 0) {
      final isAyahComplete =
          words.isNotEmpty && _aiMatchedWords.length >= words.length;
      if (isAyahComplete) {
        final ayahKey = '${_surah}_$_activeAyah';
        final firstTimeCelebrating = _celebratedAyahKey != ayahKey;
        if (firstTimeCelebrating) {
          _celebratedAyahKey = ayahKey;
          HapticFeedback.heavyImpact();
          unawaited(HafizCelebrationSound.instance.playAyahCompleteChime());
          unawaited(
            _store.recordActivity(
              surah: _surah,
              startAyah: _startAyah,
              endAyah: _endAyah,
              stepMode: _mode,
              addStars: 1,
            ),
          );
          _autoAdvanceTimer?.cancel();
          if (_autoAdvance && _activeAyah < _endAyah) {
            final nextAyah = _activeAyah + 1;
            _autoAdvanceTimer = Timer(const Duration(milliseconds: 2400), () {
              if (!mounted || !_showAyahCelebration) return;
              setState(() => _showAyahCelebration = false);
              unawaited(_switchAyah(nextAyah));
            });
          }
        }
        setState(() {
          if (firstTimeCelebrating) _showAyahCelebration = true;
          _statusMsg = _isId
              ? '✅ MasyaAllah! Ayat $_activeAyah terbaca lengkap!'
              : '✅ Awesome! Ayah $_activeAyah completed!';
        });
      } else {
        HapticFeedback.lightImpact();
        unawaited(
          HafizCelebrationSound.instance.playWordPop(
            comboIndex: _aiMatchedWords.length - 1,
          ),
        );
        setState(() {});
      }
    }
  }

  void _checkAutoTalqin() {
    if (!mounted || !_listening || !_autoTalqin) return;
    final words = _wordsFor(_surah, _activeAyah);
    if (words.isEmpty || _aiMatchedWords.length >= words.length) return;
    final now = DateTime.now();
    if (now.difference(_lastProgressAt).inMilliseconds < 4500) return;
    if (now.difference(_lastWhisperAt).inMilliseconds < 6500) return;

    int nextIdx = 0;
    for (int i = 0; i < words.length; i++) {
      if (!_aiMatchedWords.contains(i) && !_manualRevealedWords.contains(i)) {
        nextIdx = i;
        break;
      }
    }
    _lastWhisperAt = now;
    final endIdx = math.min(words.length - 1, nextIdx + 1);
    setState(() {
      _manualRevealedWords.add(nextIdx);
      _statusMsg = _isId
          ? '💡 Bisikan Talqin: "${words.sublist(nextIdx, endIdx + 1).join(' ')}"'
          : '💡 Whisper hint: "${words.sublist(nextIdx, endIdx + 1).join(' ')}"';
    });
    unawaited(
      _audio.playWord(
        surah: _surah,
        ayah: _activeAyah,
        wordIndex: nextIdx,
        endWordIndex: endIdx,
      ),
    );
  }

  Future<void> _stopVoiceDrill() async {
    _listening = false;
    _startingMic = false;
    _liveMicLevel = 0.0;
    _stallTimer?.cancel();
    _stallTimer = null;
    if (_ctrlListenerAttached) {
      widget.controller.globalRevision.removeListener(_onAsrTick);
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
    if (mounted) setState(() {});
  }

  Future<void> _switchAyah(int targetAyah) async {
    final clamped = targetAyah.clamp(_startAyah, _endAyah);
    if (clamped == _activeAyah) return;
    HapticFeedback.selectionClick();
    _autoAdvanceTimer?.cancel();
    final wasListening = _listening;
    if (wasListening) {
      await _stopVoiceDrill();
    }
    await _audio.stop();
    setState(() {
      _activeAyah = clamped;
      _manualRevealedWords.clear();
      _aiMatchedWords.clear();
      _showAyahCelebration = false;
      _celebratedAyahKey = null;
      _statusMsg = null;
    });
    if (wasListening) {
      await _startVoiceDrill();
    }
  }

  void _peekNextWord() {
    final words = _wordsFor(_surah, _activeAyah);
    for (int i = 0; i < words.length; i++) {
      if (!_aiMatchedWords.contains(i) && !_manualRevealedWords.contains(i)) {
        HapticFeedback.selectionClick();
        setState(() => _manualRevealedWords.add(i));
        unawaited(
          _audio.playWord(
            surah: _surah,
            ayah: _activeAyah,
            wordIndex: i,
            endWordIndex: i,
          ),
        );
        return;
      }
    }
  }

  Future<void> _goToStep3Exam() async {
    await _stopVoiceDrill();
    await _audio.stop();
    final prog = HafizProgramService.instance;
    if (prog.isEnrolled) {
      final m = prog.todayMission;
      if (m.surah == _surah &&
          m.startAyah <= _endAyah &&
          m.endAyah >= _startAyah) {
        await prog.setStepDone(tikrar: true);
      }
    }
    await _store.recordActivity(
      surah: _surah,
      startAyah: _startAyah,
      endAyah: _endAyah,
      stepMode: _mode,
      addStars: 3,
    );
    if (!mounted) return;
    await Navigator.of(context).pushReplacement<void, void>(
      MaterialPageRoute<void>(
        builder: (_) => HafizGuidedExamScreen(
          controller: widget.controller,
          surah: _surah,
          startAyah: _startAyah,
          endAyah: _endAyah,
        ),
      ),
    );
  }

  Future<void> _showPickUnitSheet({required bool isMurojaah}) async {
    final c = AppState.instance.colors;
    final isDark = AppState.instance.isDarkMode;
    final units = isMurojaah
        ? [
            ..._srs.unitsByStage(HafizTrackStage.sabqi),
            ..._srs.unitsByStage(HafizTrackStage.manzil),
          ]
        : _srs.unitsByStage(HafizTrackStage.sabaq);

    if (units.isEmpty) {
      _enterDrill(
        mode: isMurojaah ? 'murojaah' : 'ziyadah',
        surah: _surah,
        startAyah: _startAyah,
        endAyah: _endAyah,
      );
      return;
    }

    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: c.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 38,
                    height: 4,
                    decoration: BoxDecoration(
                      color: c.muted.withValues(alpha: 0.4),
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  isMurojaah
                      ? (_isId
                          ? 'Pilih Blok Murojaah'
                          : 'Select Murojaah Block')
                      : (_isId
                          ? 'Pilih Blok Ziyadah (Hafalan Baru)'
                          : 'Select Ziyadah Block'),
                  style: TextStyle(
                    color: c.text,
                    fontSize: 16,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 10),
                Flexible(
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: units.length + 1,
                    separatorBuilder: (_, __) => const SizedBox(height: 7),
                    itemBuilder: (_, i) {
                      if (i == 0) {
                        return ListTile(
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                            side: BorderSide(
                              color: const Color(0xFF10B981)
                                  .withValues(alpha: 0.4),
                            ),
                          ),
                          tileColor: const Color(0xFF10B981)
                              .withValues(alpha: isDark ? 0.14 : 0.08),
                          leading: const Icon(Icons.play_circle_fill_rounded,
                              color: Color(0xFF10B981)),
                          title: Text(
                            '${_surahName(_surah)} (${_isId ? "Ayat" : "Ayah"} $_startAyah–$_endAyah)',
                            style: TextStyle(
                                color: c.text, fontWeight: FontWeight.w800),
                          ),
                          subtitle: Text(
                            _isId ? 'Blok aktif saat ini' : 'Current active block',
                            style: TextStyle(color: c.muted, fontSize: 11.5),
                          ),
                          onTap: () {
                            Navigator.of(ctx).pop();
                            _enterDrill(
                              mode: isMurojaah ? 'murojaah' : 'ziyadah',
                              surah: _surah,
                              startAyah: _startAyah,
                              endAyah: _endAyah,
                            );
                          },
                        );
                      }
                      final u = units[i - 1];
                      return ListTile(
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                          side: BorderSide(
                            color: c.border.withValues(alpha: 0.25),
                          ),
                        ),
                        leading: CircleAvatar(
                          backgroundColor: (isMurojaah
                                  ? const Color(0xFF8B5CF6)
                                  : const Color(0xFF22C55E))
                              .withValues(alpha: 0.18),
                          child: Text(
                            '${u.effectiveStrength}%',
                            style: TextStyle(
                              color: isMurojaah
                                  ? const Color(0xFF7C3AED)
                                  : const Color(0xFF16A34A),
                              fontSize: 10.5,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ),
                        title: Text(
                          '${_surahName(u.surah)} (${u.startAyah}–${u.endAyah})',
                          style: TextStyle(
                              color: c.text, fontWeight: FontWeight.w800),
                        ),
                        subtitle: Text(
                          u.isDueToday
                              ? (_isId
                                  ? 'Jatuh tempo hari ini'
                                  : 'Due today')
                              : (_isId
                                  ? 'Mutqin ${u.effectiveStrength}%'
                                  : 'Mastery ${u.effectiveStrength}%'),
                          style: TextStyle(color: c.muted, fontSize: 11.5),
                        ),
                        trailing:
                            Icon(Icons.chevron_right_rounded, color: c.muted),
                        onTap: () {
                          Navigator.of(ctx).pop();
                          _enterDrill(
                            mode: isMurojaah ? 'murojaah' : 'ziyadah',
                            surah: u.surah,
                            startAyah: u.startAyah,
                            endAyah: u.endAyah,
                          );
                        },
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = AppState.instance.colors;
    final isDark = AppState.instance.isDarkMode;
    return Scaffold(
      backgroundColor:
          isDark ? const Color(0xFF0A1419) : const Color(0xFFF3F8FC),
      body: Stack(
        children: [
          SafeArea(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 680),
                child: _inDrill
                    ? _buildVoiceRevealDrill(c, isDark)
                    : _buildModeChooser(c, isDark),
              ),
            ),
          ),
          if (_showAyahCelebration)
            Positioned.fill(
              child: HafizAyahCelebrationOverlay(
                ayahNumber: _activeAyah,
                accuracyPercent: 100,
                starsEarned: 1,
                isId: _isId,
                hasNextAyah: _activeAyah < _endAyah,
                onContinue: () {
                  _autoAdvanceTimer?.cancel();
                  setState(() => _showAyahCelebration = false);
                  if (_activeAyah < _endAyah) {
                    unawaited(_switchAyah(_activeAyah + 1));
                  } else {
                    unawaited(_goToStep3Exam());
                  }
                },
                onDismiss: () {
                  _autoAdvanceTimer?.cancel();
                  setState(() => _showAyahCelebration = false);
                },
              ),
            ),
        ],
      ),
    );
  }

  // ── Phase A: Ziyadah vs Murojaah Mode Chooser ──
  Widget _buildModeChooser(ThemeColors c, bool isDark) {
    return AnimatedBuilder(
      animation: Listenable.merge([_srs, _store]),
      builder: (_, __) {
        final sabaqCount = _srs.unitsByStage(HafizTrackStage.sabaq).length;
        final murojaahCount =
            _srs.unitsByStage(HafizTrackStage.sabqi).length +
                _srs.unitsByStage(HafizTrackStage.manzil).length;

        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Header
              Row(
                children: [
                  _roundBackBtn(
                    isDark: isDark,
                    c: c,
                    onTap: () => Navigator.of(context).pop(),
                  ),
                  const SizedBox(width: 12),
                  Text(
                    _isId ? 'Latihan Hafalan' : 'Memorization Practice',
                    style: TextStyle(
                      color: c.text,
                      fontSize: 18,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),

              // Friendly Voice Prompt Banner
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: isDark
                      ? const Color(0xFF7C2D12).withValues(alpha: 0.25)
                      : const Color(0xFFFFF1EB),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: const Color(0xFFFB923C).withValues(alpha: 0.45),
                  ),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: const Color(0xFFF59E0B).withValues(alpha: 0.2),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: const Icon(
                        Icons.star_rounded,
                        color: Color(0xFFF59E0B),
                        size: 28,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _isId
                                ? 'Ucapkan hafalanmu!'
                                : 'Recite your memorization!',
                            style: TextStyle(
                              color: isDark
                                  ? const Color(0xFFFDBA74)
                                  : const Color(0xFF9A3412),
                              fontSize: 15,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            _isId
                                ? 'Baca dengan suara, teks terbuka kata demi kata mengikuti AI'
                                : 'Recite aloud — words reveal step-by-step via on-device AI',
                            style: TextStyle(
                              color: c.textSecondary,
                              fontSize: 12.2,
                              height: 1.35,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const Icon(Icons.mic_rounded,
                        color: Color(0xFFEA580C), size: 22),
                  ],
                ),
              ),
              const SizedBox(height: 22),

              Text(
                _isId ? 'PILIH MODE' : 'CHOOSE MODE',
                style: TextStyle(
                  color: c.muted,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1.0,
                ),
              ),
              const SizedBox(height: 10),

              // Ziyadah Card (Vibrant Fresh Green)
              _modeGradientCard(
                gradient: const [Color(0xFF84CC16), Color(0xFF22C55E)],
                icon: Icons.eco_rounded,
                iconBgColor: Colors.white,
                iconColor: const Color(0xFF16A34A),
                title: 'Ziyadah',
                subtitle: _isId ? 'Latih hafalan baru' : 'Practice new blocks',
                badges: [
                  _isId
                      ? '${math.max(1, sabaqCount)} sedang dihafal'
                      : '${math.max(1, sabaqCount)} in progress',
                  _isId ? '+ Mulai di sini' : '+ Start here',
                ],
                onTap: () => _showPickUnitSheet(isMurojaah: false),
              ),
              const SizedBox(height: 12),

              // Murojaah Card (Vibrant Soft Purple)
              _modeGradientCard(
                gradient: const [Color(0xFFA78BFA), Color(0xFF7C3AED)],
                icon: Icons.history_rounded,
                iconBgColor: Colors.white,
                iconColor: const Color(0xFF7C3AED),
                title: 'Murojaah',
                subtitle:
                    _isId ? 'Latih hafalan lama' : 'Strengthen past blocks',
                badges: [
                  _isId
                      ? '$murojaahCount sudah hafal'
                      : '$murojaahCount memorized',
                  if (_srs.dueTodayCount > 0)
                    _isId
                        ? '${_srs.dueTodayCount} jatuh tempo'
                        : '${_srs.dueTodayCount} due today',
                ],
                onTap: () => _showPickUnitSheet(isMurojaah: true),
              ),

              const SizedBox(height: 24),
              Text(
                _isId ? 'TERAKHIR KAMU LATIH' : 'RECENTLY PRACTICED',
                style: TextStyle(
                  color: c.muted,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1.0,
                ),
              ),
              const SizedBox(height: 10),

              InkWell(
                borderRadius: BorderRadius.circular(18),
                onTap: () => _enterDrill(
                  mode: _store.lastStepMode == 'murojaah'
                      ? 'murojaah'
                      : 'ziyadah',
                  surah: _store.lastSurah,
                  startAyah: _store.lastStartAyah,
                  endAyah: _store.lastEndAyah,
                ),
                child: Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: isDark ? const Color(0xFF112028) : Colors.white,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: c.border.withValues(alpha: 0.28)),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 42,
                        height: 42,
                        decoration: BoxDecoration(
                          color: const Color(0xFF22C55E).withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: const Icon(Icons.eco_rounded,
                            color: Color(0xFF16A34A), size: 22),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${_surahName(_store.lastSurah)} · ${_store.modeLabel(isId: _isId)}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: c.text,
                                fontSize: 14,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '${_isId ? "Ayat" : "Ayah"} ${_store.lastStartAyah}–${_store.lastEndAyah} · ${_store.lastUpdatedLabel(isId: _isId)}',
                              style: TextStyle(
                                color: c.muted,
                                fontSize: 11.6,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 6),
                        decoration: BoxDecoration(
                          color: const Color(0xFF10B981).withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.mic_rounded,
                                size: 15, color: Color(0xFF10B981)),
                            const SizedBox(width: 4),
                            Text(
                              _isId ? 'Lanjut' : 'Resume',
                              style: const TextStyle(
                                color: Color(0xFF10B981),
                                fontSize: 11.5,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _modeGradientCard({
    required List<Color> gradient,
    required IconData icon,
    required Color iconBgColor,
    required Color iconColor,
    required String title,
    required String subtitle,
    required List<String> badges,
    required VoidCallback onTap,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(22),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: gradient,
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          borderRadius: BorderRadius.circular(22),
          boxShadow: [
            BoxShadow(
              color: gradient.last.withValues(alpha: 0.28),
              blurRadius: 14,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: Row(
          children: [
            Container(
              width: 50,
              height: 50,
              decoration: BoxDecoration(
                color: iconBgColor,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Icon(icon, color: iconColor, size: 28),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 18,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  Text(
                    subtitle,
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.92),
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 5,
                    children: badges.map((b) {
                      return Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 9, vertical: 3.5),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.92),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          b,
                          style: TextStyle(
                            color: iconColor,
                            fontSize: 10.8,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                ],
              ),
            ),
            Container(
              width: 34,
              height: 34,
              decoration: const BoxDecoration(
                color: Colors.white,
                shape: BoxShape.circle,
              ),
              child: Icon(Icons.chevron_right_rounded,
                  color: iconColor, size: 22),
            ),
          ],
        ),
      ),
    );
  }

  // ── Phase B: Progressive Voice-Reveal Practice Drill ──
  Widget _buildVoiceRevealDrill(ThemeColors c, bool isDark) {
    final words = _wordsFor(_surah, _activeAyah);
    final totalInBlock = (_endAyah - _startAyah + 1).clamp(1, 286);
    final ayahPos = (_activeAyah - _startAyah) + 1;
    final matchedCount = _aiMatchedWords.length;
    final accent = _mode == 'murojaah'
        ? const Color(0xFF7C3AED)
        : const Color(0xFF10B981);

    return Column(
      children: [
        // Top Header
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
          child: Row(
            children: [
              _roundBackBtn(
                isDark: isDark,
                c: c,
                onTap: () {
                  unawaited(_stopVoiceDrill());
                  if (widget.autoEnterDrill) {
                    Navigator.of(context).pop();
                  } else {
                    setState(() => _inDrill = false);
                  }
                },
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${_surahName(_surah)} · ${_mode == "murojaah" ? "Murojaah" : "Ziyadah"}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: c.text,
                        fontSize: 15.5,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    Text(
                      '${_isId ? "Ayat" : "Ayah"} $_activeAyah ($ayahPos/$totalInBlock) · AI ${words.isEmpty ? 0 : ((matchedCount / words.length) * 100).round()}%',
                      style: TextStyle(
                        color: c.muted,
                        fontSize: 11.4,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              // Sound Effect Toggle (Quiet Mosque Mode)
              ValueListenableBuilder<bool>(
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
                        sfxOn
                            ? Icons.volume_up_rounded
                            : Icons.volume_off_rounded,
                        size: 16,
                        color: sfxOn ? const Color(0xFFD97706) : c.muted,
                      ),
                    ),
                  );
                },
              ),
              const SizedBox(width: 6),
              // Auto-Talqin Toggle Chip
              InkWell(
                borderRadius: BorderRadius.circular(14),
                onTap: () {
                  HapticFeedback.selectionClick();
                  setState(() => _autoTalqin = !_autoTalqin);
                },
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
                  decoration: BoxDecoration(
                    color: _autoTalqin
                        ? accent.withValues(alpha: 0.16)
                        : (isDark
                            ? Colors.white.withValues(alpha: 0.06)
                            : Colors.white),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: _autoTalqin
                          ? accent
                          : c.border.withValues(alpha: 0.35),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.record_voice_over_rounded,
                          size: 14, color: _autoTalqin ? accent : c.muted),
                      const SizedBox(width: 4),
                      Text(
                        'Talqin',
                        style: TextStyle(
                          color: _autoTalqin ? accent : c.muted,
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),

        // Mask Mode Pills
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 2, 14, 10),
          child: Row(
            children: [
              _maskChip(0, _isId ? 'Tutup Semua' : 'Hide All', accent, c, isDark),
              const SizedBox(width: 6),
              _maskChip(1, _isId ? 'Awalan 1 Kata' : '1st Word', accent, c, isDark),
              const SizedBox(width: 6),
              _maskChip(2, _isId ? 'Tampil Penuh' : 'Full Text', accent, c, isDark),
            ],
          ),
        ),

        // Ayah Word Reveal Card
        Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Container(
              width: double.infinity,
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF102029) : Colors.white,
                borderRadius: BorderRadius.circular(24),
                border: Border.all(
                  color: _listening
                      ? accent.withValues(alpha: 0.65)
                      : c.border.withValues(alpha: 0.25),
                  width: _listening ? 1.6 : 1.0,
                ),
              ),
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 18, 16, 20),
                child: Column(
                  children: [
                    Text(
                      '${_isId ? "AYAT" : "AYAH"} $_activeAyah',
                      style: TextStyle(
                        color: c.muted,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1.0,
                      ),
                    ),
                    const SizedBox(height: 16),
                    Directionality(
                      textDirection: TextDirection.rtl,
                      child: Wrap(
                        alignment: WrapAlignment.center,
                        spacing: 8,
                        runSpacing: 10,
                        children: List.generate(words.length, (i) {
                          final matched = _aiMatchedWords.contains(i);
                          final revealed = _maskLevel == 2 ||
                              (_maskLevel == 1 && i == 0) ||
                              matched ||
                              _manualRevealedWords.contains(i);
                          return HafizWordBounceChip(
                            matched: matched,
                            child: GestureDetector(
                              onTap: () {
                                HapticFeedback.selectionClick();
                                setState(() => _manualRevealedWords.add(i));
                                unawaited(
                                  _audio.playWord(
                                    surah: _surah,
                                    ayah: _activeAyah,
                                    wordIndex: i,
                                    endWordIndex: i,
                                  ),
                                );
                              },
                              child: AnimatedContainer(
                                duration: const Duration(milliseconds: 180),
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 10, vertical: 5),
                                decoration: BoxDecoration(
                                  color: matched
                                      ? const Color(0xFF10B981)
                                          .withValues(alpha: isDark ? 0.28 : 0.16)
                                      : revealed
                                          ? (isDark
                                              ? Colors.white
                                                  .withValues(alpha: 0.06)
                                              : const Color(0xFFF8FAFC))
                                          : (isDark
                                              ? Colors.white
                                                  .withValues(alpha: 0.09)
                                              : const Color(0xFFE2E8F0)),
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(
                                    color: matched
                                        ? const Color(0xFF10B981)
                                        : Colors.transparent,
                                  ),
                                ),
                                child: Text(
                                  revealed ? words[i] : '••••',
                                  style: TextStyle(
                                    fontFamily: revealed
                                        ? QuranTypography.quranWordsFont
                                        : null,
                                    fontFamilyFallback: const [
                                      'AmiriQuran',
                                      'Amiri',
                                    ],
                                    color: revealed
                                        ? (matched
                                            ? (isDark
                                                ? const Color(0xFF6EE7B7)
                                                : const Color(0xFF065F46))
                                            : c.text)
                                        : c.muted.withValues(alpha: 0.55),
                                    fontSize: revealed ? 29 : 19,
                                    height: revealed ? 1.8 : 1.4,
                                  ),
                                ),
                              ),
                            ),
                          );
                        }),
                      ),
                    ),
                    if (_statusMsg != null) ...[
                      const SizedBox(height: 16),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 8),
                        decoration: BoxDecoration(
                          color: accent.withValues(alpha: isDark ? 0.18 : 0.10),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          _statusMsg!,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: c.text,
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),

        // Quick Assist & Ayah Nav Bar
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 6),
          child: Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: c.text,
                    side: BorderSide(color: c.border.withValues(alpha: 0.35)),
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14)),
                  ),
                  onPressed: _peekNextWord,
                  icon: const Icon(Icons.visibility_outlined, size: 17),
                  label: Text(
                    _isId ? 'Intip 1 Kata' : 'Hint 1 Word',
                    style: const TextStyle(
                        fontSize: 12, fontWeight: FontWeight.w700),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: c.text,
                    side: BorderSide(color: c.border.withValues(alpha: 0.35)),
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14)),
                  ),
                  onPressed: () {
                    HapticFeedback.selectionClick();
                    unawaited(
                      _audio.play(
                        surah: _surah,
                        ayah: _activeAyah,
                        continuous: false,
                      ),
                    );
                  },
                  icon: const Icon(Icons.volume_up_rounded, size: 17),
                  label: Text(
                    _isId ? 'Dengar Qari' : 'Play Qari',
                    style: const TextStyle(
                        fontSize: 12, fontWeight: FontWeight.w700),
                  ),
                ),
              ),
            ],
          ),
        ),

        // Bottom Controls: Prev | Big AI Mic | Next or Exam
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 4, 14, 14),
          child: Row(
            children: [
              IconButton.filledTonal(
                onPressed: _activeAyah > _startAyah
                    ? () => unawaited(_switchAyah(_activeAyah - 1))
                    : null,
                icon: const Icon(Icons.chevron_left_rounded),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor:
                        _listening ? const Color(0xFFEF4444) : accent,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                  ),
                  onPressed: _startingMic ? null : _toggleVoiceDrill,
                  icon: Icon(
                    _listening ? Icons.stop_rounded : Icons.mic_rounded,
                    size: 21,
                  ),
                  label: Text(
                    _startingMic
                        ? (_isId ? 'Menyiapkan AI...' : 'Starting AI...')
                        : _listening
                            ? (_isId
                                ? 'Berhenti (${(_liveMicLevel * 100).round()}%)'
                                : 'Stop Listening')
                            : (_isId
                                ? 'Mulai Baca (AI)'
                                : 'Start Reciting (AI)'),
                    style: const TextStyle(
                        fontWeight: FontWeight.w800, fontSize: 14),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              _activeAyah < _endAyah
                  ? IconButton.filledTonal(
                      onPressed: () => unawaited(_switchAyah(_activeAyah + 1)),
                      icon: const Icon(Icons.chevron_right_rounded),
                    )
                  : FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFF0EA5E9),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(
                            horizontal: 14, vertical: 14),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16)),
                      ),
                      onPressed: _goToStep3Exam,
                      child: Text(
                        _isId ? 'Uji →' : 'Test →',
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                    ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _maskChip(
    int level,
    String label,
    Color accent,
    ThemeColors c,
    bool isDark,
  ) {
    final active = _maskLevel == level;
    return Expanded(
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () {
          HapticFeedback.selectionClick();
          setState(() => _maskLevel = level);
        },
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 7),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: active
                ? accent
                : (isDark
                    ? Colors.white.withValues(alpha: 0.06)
                    : Colors.white),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: active ? accent : c.border.withValues(alpha: 0.3),
            ),
          ),
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: active ? Colors.white : c.textSecondary,
              fontSize: 11.2,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
      ),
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
