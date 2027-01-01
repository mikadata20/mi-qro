import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import '../audio/hafiz_celebration_sound.dart';
import '../audio/quran_audio_service.dart';
import '../core/app_flavor.dart';
import '../core/app_state.dart';
import '../core/hafiz_program_service.dart';
import '../core/hafiz_srs_service.dart';
import '../core/highlighting_controller.dart';
import '../core/prayer_flow_models.dart';
import '../core/prayer_ring_remote_service.dart';
import '../core/quran_study_service.dart' show QuranJuzCatalog;
import 'kitabah_canvas_screen.dart';
import 'widgets/dialogs/prayer_ring_remote_sheet.dart';
import 'widgets/hafiz_adaptive_program_tab.dart';
import 'widgets/hafiz_advanced_drills_view.dart';
import 'widgets/hafiz_guided_hub_view.dart';
import 'widgets/hafiz_khatam_map_tab.dart';
import 'widgets/hafiz_kids_ui.dart';
import 'widgets/hafiz_mhq_exam_view.dart';
import 'widgets/hafiz_practice_drills_view.dart';
import 'widgets/hafiz_stage_flow_hub.dart';

enum _TikrarMaskLevel {
  visible, // 100% visible
  firstWordOnly, // Only first word of each ayah visible
  hidden, // Fully hidden (tap "Intip 1 Kata" for smart hint)
}

class _TasmiQuestion {
  final int surah;
  final int promptAyah;
  final List<int> targetAyahs;
  int? score; // 100 = Lancar, 70 = Ragu, 30 = Lupa

  _TasmiQuestion({
    required this.surah,
    required this.promptAyah,
    required this.targetAyahs,
  });
}

/// Full-screen **Hafiz Studio** combining the 3 highest-impact memorization systems:
/// 1. **Sabaq – Sabqi – Manzil (SRS)** daily schedule + Mutqin strength score.
/// 2. **Tikrar & Rabt** automated repetition + progressive blur + 1-word Smart Hint.
/// 3. **Ujian Tasmi' Acak** random continuation exam + Rapor Mutqin.
class HafizStudioScreen extends StatefulWidget {
  static const int tabProgram = 0;
  static const int tabKhatamMap = 1;
  static const int tabSrs = 2;
  static const int tabPractice = 3;
  static const int tabExam = 4;

  final HighlightingController controller;
  final Future<void> Function(int surah, int ayah)? onOpenBlurAtAyah;
  final VoidCallback? onOpenMoreHafalanTools;
  final int initialTabIndex;
  final (int surah, int start, int end)? initialTikrarBlock;

  const HafizStudioScreen({
    super.key,
    required this.controller,
    this.onOpenBlurAtAyah,
    this.onOpenMoreHafalanTools,
    this.initialTabIndex = 0,
    this.initialTikrarBlock,
  });

  static Future<void> show(
    BuildContext context, {
    required HighlightingController controller,
    Future<void> Function(int surah, int ayah)? onOpenBlurAtAyah,
    VoidCallback? onOpenMoreHafalanTools,
    int initialTabIndex = 0,
    (int surah, int start, int end)? initialTikrarBlock,
  }) {
    return Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => HafizStudioScreen(
          controller: controller,
          onOpenBlurAtAyah: onOpenBlurAtAyah,
          onOpenMoreHafalanTools: onOpenMoreHafalanTools,
          initialTabIndex: initialTabIndex,
          initialTikrarBlock: initialTikrarBlock,
        ),
      ),
    );
  }

  @override
  State<HafizStudioScreen> createState() => _HafizStudioScreenState();
}

class _HafizStudioScreenState extends State<HafizStudioScreen> {
  // Stage Flow state: null = Animated Vertical Stage Flow Hub; 0..4 = active stage view.
  int? _activeStageIndex;
  final HafizSrsService _srs = HafizSrsService.instance;
  final QuranAudioService _audio = QuranAudioService.instance;

  // Opsi A: Guided 3-Step Home by default; switchable anytime to Stage Flow Pro Mode.
  bool _isProMode = false;

  // ── Tab 3: Guided Practice Tools state
  // 0=Tikrar&Rabt, 1=Isi Kata, 2=Sambung Ayat, 3=Mutasyabihat,
  // 4=Fotografi Mushaf, 5=Yadain Makna, 6=Titik Rawan
  int _practiceMode = 0;
  int _tikrarSurah = 67; // Default Al-Mulk
  int _tikrarStart = 1;
  int _tikrarEnd = 5;
  int _tikrarRepeatTarget = 3;
  bool _tikrarAutoRabt = true;
  bool _tikrarMadinahChain = false; // 3x3 Cumulative Chaining (1 -> 1+2 -> 1+2+3)
  bool _tikrarSpeedLadder = false; // 0.8x Tahqiq -> 1.0x Tadwir -> 1.25x Hadr
  bool _tikrarRunning = false;
  int _tikrarSessionId = 0;
  int _tikrarActiveAyah = 1;
  int _tikrarCurrentRep = 0;
  bool _tikrarInRabtPhase = false;
  _TikrarMaskLevel _tikrarMask = _TikrarMaskLevel.visible;
  int _tikrarHintWords = 0;

  // ── Tab 2: Sholat-SRS slot selector ──
  PrayerSlotKind _sholatSrsSlot = PrayerSlotKind.sunnah;

  // ── Tab 4: 4-Tier Ujian Tasmi' & MHQ Single-Sitting state ──
  // _examSubMode: 0 = Ujian Sambung Acak, 1 = Simulasi Tasmi' MHQ
  int _examSubMode = 0;
  // 'today_mission' | 'juz_cert' | 'my_hafalan' | 'custom_surah'
  String _examScope = 'juz_cert';
  int _examJuz = 30;
  int _examCustomSurah = 67;
  int _examCount = 5;
  List<_TasmiQuestion> _examQuestions = [];
  int _examIndex = 0;
  bool _examRunning = false;
  bool _examFinished = false;
  bool _examAnswerRevealed = false;
  int _examHintWords = 0;
  String? _examPostFeedback;

  @override
  void initState() {
    super.initState();
    _isProMode = AppFlavorConfig.current.flavor == AppFlavor.mihafiz ||
        widget.initialTabIndex > 0 ||
        widget.initialTikrarBlock != null;
    if (widget.initialTabIndex > 0 || widget.initialTikrarBlock != null) {
      _activeStageIndex = widget.initialTabIndex.clamp(0, 4);
    } else {
      _activeStageIndex = null;
    }
    final initBlock = widget.initialTikrarBlock;
    if (initBlock != null && QuranMetadata.isValidSurah(initBlock.$1)) {
      _tikrarSurah = initBlock.$1;
      final maxA = QuranMetadata.getAyahCount(_tikrarSurah).clamp(1, 286);
      _tikrarStart = initBlock.$2.clamp(1, maxA);
      _tikrarEnd = initBlock.$3.clamp(_tikrarStart, maxA);
      _tikrarActiveAyah = _tikrarStart;
      _examCustomSurah = _tikrarSurah;
    } else {
      final app = AppState.instance;
      if (QuranMetadata.isValidSurah(app.lastSurah)) {
        _tikrarSurah = app.lastSurah;
        final maxA = QuranMetadata.getAyahCount(_tikrarSurah).clamp(1, 286);
        _tikrarStart = app.lastAyah.clamp(1, maxA);
        _tikrarEnd = (_tikrarStart + 3).clamp(_tikrarStart, maxA);
        _tikrarActiveAyah = _tikrarStart;
        _examCustomSurah = _tikrarSurah;
      }
    }
    unawaited(_srs.ensureLoaded());
  }

  void _openStage(int idx) {
    final target = idx.clamp(0, 4);
    if (!mounted) return;
    setState(() => _activeStageIndex = target);
  }

  @override
  void dispose() {
    _tikrarSessionId++;
    if (_tikrarRunning) {
      unawaited(_audio.stop());
    }
    super.dispose();
  }

  bool get _isId => AppState.instance.isIndonesian;
  bool get _dark => AppState.instance.isDarkMode;
  Color get _cardBg => _dark ? const Color(0xFF102029) : Colors.white;
  Color get _fieldBg =>
      _dark ? const Color(0xFF162B36) : const Color(0xFFF1F5F9);
  Color get _ink => _dark ? Colors.white : const Color(0xFF0F172A);
  Color get _inkSub =>
      _dark ? const Color(0xFF94A3B8) : const Color(0xFF475569);
  Color get _inkMuted =>
      _dark ? const Color(0xFFCBD5E1) : const Color(0xFF334155);
  Color get _cardBorder =>
      _dark ? Colors.white12 : const Color(0xFFE2E8F0);
  List<BoxShadow>? get _cardShadow => _dark
      ? null
      : [
          BoxShadow(
            color: const Color(0xFF0F172A).withValues(alpha: 0.05),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ];

  String _surahLatin(int surah) {
    final meta = widget.controller.repository.surahMetadata;
    if (surah >= 1 && surah <= meta.length) {
      return meta[surah - 1].surahNameEn;
    }
    return QuranMetadata.getSurahNameArabic(surah);
  }

  void _showSnack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg, style: const TextStyle(fontWeight: FontWeight.w700)),
        backgroundColor: const Color(0xFF065F46),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 2),
      ),
    );
  }

  List<String> _getVerseWords(int surah, int ayah) {
    final v = widget.controller.repository.getVerse(surah, ayah);
    if (v == null || v.uthmaniWords.isEmpty) return const [];
    return v.uthmaniWords;
  }

  Future<void> _playSingleAyahAndWait(int surah, int ayah, int sessionId) async {
    await _audio.play(
      surah: surah,
      ayah: ayah,
      continuous: false,
    );
    // Wait until playback starts (up to 4s) then wait until it finishes
    final startWait = DateTime.now();
    while (_tikrarSessionId == sessionId &&
        !_audio.isPlaying &&
        DateTime.now().difference(startWait).inMilliseconds < 3500) {
      await Future<void>.delayed(const Duration(milliseconds: 120));
    }
    while (_tikrarSessionId == sessionId && _audio.isPlaying) {
      await Future<void>.delayed(const Duration(milliseconds: 180));
    }
    if (_tikrarSessionId == sessionId) {
      await Future<void>.delayed(const Duration(milliseconds: 650));
    }
  }

  Future<void> _startTikrarRunner() async {
    if (_tikrarRunning) {
      _stopTikrarRunner();
      return;
    }
    final sessionId = ++_tikrarSessionId;
    setState(() {
      _tikrarRunning = true;
      _tikrarInRabtPhase = false;
      _tikrarActiveAyah = _tikrarStart;
      _tikrarCurrentRep = 1;
      _tikrarMask = _TikrarMaskLevel.visible;
      _tikrarHintWords = 0;
    });

    try {
      const ladderRates = [0.8, 1.0, 1.25];
      for (int a = _tikrarStart; a <= _tikrarEnd; a++) {
        if (_tikrarSessionId != sessionId) return;
        for (int rep = 1; rep <= _tikrarRepeatTarget; rep++) {
          if (_tikrarSessionId != sessionId) return;
          if (_tikrarSpeedLadder) {
            final idx = ((rep - 1) * ladderRates.length ~/ _tikrarRepeatTarget)
                .clamp(0, ladderRates.length - 1);
            await _audio.setPlaybackSpeed(ladderRates[idx]);
          }
          // Progressive fade: last repetition shows only first word to train recall!
          final mask = (rep == _tikrarRepeatTarget && _tikrarRepeatTarget >= 3)
              ? _TikrarMaskLevel.firstWordOnly
              : _TikrarMaskLevel.visible;
          if (mounted) {
            setState(() {
              _tikrarInRabtPhase = false;
              _tikrarActiveAyah = a;
              _tikrarCurrentRep = rep;
              _tikrarMask = mask;
              _tikrarHintWords = 0;
            });
          }
          await _playSingleAyahAndWait(_tikrarSurah, a, sessionId);
        }

        // Rabt / Madinah 3x3 Cumulative Chain phase: bind _tikrarStart..a together!
        if ((_tikrarAutoRabt || _tikrarMadinahChain) && a > _tikrarStart) {
          final int chainPasses = _tikrarMadinahChain ? 3 : 1;
          for (int pass = 1; pass <= chainPasses; pass++) {
            if (_tikrarSpeedLadder) {
              await _audio.setPlaybackSpeed(
                  ladderRates[(pass - 1).clamp(0, ladderRates.length - 1)]);
            }
            for (int r = _tikrarStart; r <= a; r++) {
              if (_tikrarSessionId != sessionId) return;
              if (mounted) {
                setState(() {
                  _tikrarInRabtPhase = true;
                  _tikrarActiveAyah = r;
                  _tikrarCurrentRep = pass;
                  _tikrarMask = pass >= 3
                      ? _TikrarMaskLevel.hidden
                      : _TikrarMaskLevel.firstWordOnly;
                  _tikrarHintWords = 0;
                });
              }
              await _playSingleAyahAndWait(_tikrarSurah, r, sessionId);
            }
          }
        }
      }
      if (_tikrarSpeedLadder) {
        await _audio.setPlaybackSpeed(1.0);
      }

      if (_tikrarSessionId == sessionId && mounted) {
        unawaited(HafizProgramService.instance.setStepDone(tikrar: true));
        setState(() {
          _tikrarRunning = false;
          _tikrarInRabtPhase = false;
          _tikrarMask = _TikrarMaskLevel.hidden;
          _tikrarHintWords = 0;
        });
        _showSnack(_isId
            ? '✨ Sesi Tikrar & Rabt selesai! Langkah 2 hari ini otomatis tercentang.'
            : '✨ Tikrar & Rabt complete! Step 2 marked done.');
      }
    } catch (_) {
      if (_tikrarSessionId == sessionId && mounted) {
        setState(() => _tikrarRunning = false);
      }
    }
  }

  void _stopTikrarRunner() {
    _tikrarSessionId++;
    unawaited(_audio.stop());
    if (mounted) {
      setState(() {
        _tikrarRunning = false;
        _tikrarInRabtPhase = false;
      });
    }
  }

  void _launchJuzExam(int juz) {
    setState(() {
      _examScope = 'juz_cert';
      _examJuz = juz.clamp(1, 30);
      _examCount = 7;
      _examRunning = false;
      _examFinished = false;
      _examPostFeedback = null;
    });
    _openStage(HafizStudioScreen.tabExam);
    _startTasmiExam();
  }

  void _startTasmiExam() {
    final rng = math.Random();
    final List<(int surah, int start, int end)> candidateSegments = [];
    final prog = HafizProgramService.instance;

    if (_examScope == 'today_mission' && prog.isEnrolled) {
      final m = prog.todayMission;
      final maxA = QuranMetadata.getAyahCount(m.surah).clamp(1, 286);
      // Expand by 1 ayah if mission is only 1-2 ayahs so we can build a prompt+continuation
      final eA = math.min(maxA, math.max(m.endAyah, m.startAyah + 2));
      candidateSegments.add((m.surah, m.startAyah, eA));
    } else if (_examScope == 'my_hafalan' && _srs.units.isNotEmpty) {
      // Prioritize weaker SRS units first so exam strengthens weak spots!
      final sorted = List<HafizMemoryUnit>.from(_srs.units)
        ..sort((a, b) => a.effectiveStrength.compareTo(b.effectiveStrength));
      for (final u in sorted) {
        candidateSegments.add((u.surah, u.startAyah, u.endAyah));
      }
    } else if (_examScope == 'custom_surah') {
      final maxA = QuranMetadata.getAyahCount(_examCustomSurah).clamp(1, 286);
      candidateSegments.add((_examCustomSurah, 1, maxA));
    } else {
      // Juz Certification Exam (Juz 1..30)
      candidateSegments.addAll(HafizProgramService.segmentsForJuz(_examJuz));
    }

    final questions = <_TasmiQuestion>[];
    final usedKeys = <String>{};
    int guard = 0;
    final int targetQuestions =
        _examScope == 'today_mission' ? math.min(_examCount, 3) : _examCount;

    while (questions.length < targetQuestions &&
        candidateSegments.isNotEmpty &&
        guard < 160) {
      guard++;
      final seg = candidateSegments[rng.nextInt(candidateSegments.length)];
      final surah = seg.$1;
      final totalAyahs = QuranMetadata.getAyahCount(surah).clamp(1, 286);
      final segStart = seg.$2.clamp(1, totalAyahs);
      final segEnd = seg.$3.clamp(segStart, totalAyahs);
      if (segEnd - segStart < 1) {
        // Fallback: if segment is 1 ayah and not last ayah of surah, test continuation
        if (segStart >= totalAyahs) continue;
      }
      final maxPrompt = math.max(segStart, math.min(segEnd - 1, totalAyahs - 1));
      final span = math.max(1, maxPrompt - segStart + 1);
      final promptAyah = segStart + rng.nextInt(span);
      if (promptAyah >= totalAyahs) continue;

      final key = '$surah:$promptAyah';
      if (usedKeys.contains(key)) continue;
      usedKeys.add(key);
      final targetEnd = math.min(totalAyahs, promptAyah + 2);
      questions.add(_TasmiQuestion(
        surah: surah,
        promptAyah: promptAyah,
        targetAyahs: [for (int a = promptAyah + 1; a <= targetEnd; a++) a],
      ));
    }

    if (questions.isEmpty) {
      _showSnack(_isId
          ? 'Tambahkan hafalan terlebih dahulu atau pilih Ujian Juz.'
          : 'Add memorized units first or select a Juz Exam.');
      return;
    }

    setState(() {
      _examQuestions = questions;
      _examIndex = 0;
      _examRunning = true;
      _examFinished = false;
      _examAnswerRevealed = false;
      _examHintWords = 0;
      _examPostFeedback = null;
    });

    final first = questions.first;
    unawaited(_audio.play(
      surah: first.surah,
      ayah: first.promptAyah,
      continuous: false,
    ));
  }

  void _gradeCurrentExamQuestion(int score) {
    if (_examIndex >= _examQuestions.length) return;
    HapticFeedback.selectionClick();
    _examQuestions[_examIndex].score = score;
    unawaited(_audio.stop());

    if (_examIndex + 1 < _examQuestions.length) {
      final nextIdx = _examIndex + 1;
      setState(() {
        _examIndex = nextIdx;
        _examAnswerRevealed = false;
        _examHintWords = 0;
      });
      final q = _examQuestions[nextIdx];
      unawaited(_audio.play(
        surah: q.surah,
        ayah: q.promptAyah,
        continuous: false,
      ));
    } else {
      final totalScore = _examQuestions.fold<int>(
        0,
        (sum, q) => sum + (q.score ?? 0),
      );
      final avg = (totalScore / _examQuestions.length).round().clamp(0, 100);
      setState(() {
        _examRunning = false;
        _examFinished = true;
      });
      unawaited(_finalizeExamResult(avg));
    }
  }

  Future<void> _finalizeExamResult(int avg) async {
    final prog = HafizProgramService.instance;
    if (_examScope == 'juz_cert') {
      await prog.recordJuzExamResult(juz: _examJuz, scorePercent: avg);
      if (mounted) {
        setState(() {
          _examPostFeedback = avg >= 85
              ? (_isId
                  ? '🏅 Lencana Syahadah Juz $_examJuz terbuka di Peta 30 Juz!'
                  : '🏅 Juz $_examJuz Certification badge unlocked on your 30-Juz Map!')
              : (_isId
                  ? '🎯 Target lulus Ujian Juz adalah ≥85%. Ulangi ayat ragu di bawah lalu coba lagi!'
                  : '🎯 Juz certification requires ≥85%. Drill weak verses below and retry!');
        });
      }
    } else if (_examScope == 'today_mission' && prog.isEnrolled) {
      final msg = await prog.recordTodayTasmiResult(avg, isId: _isId);
      await prog.recordGeneralExamResult(scorePercent: avg);
      if (mounted) {
        setState(() => _examPostFeedback = msg);
      }
    } else {
      await prog.recordGeneralExamResult(scorePercent: avg);
    }
  }

  Future<void> _showAddUnitDialog() async {
    int selectedSurah = _tikrarSurah;
    int startA = 1;
    int endA = math.min(10, QuranMetadata.getAyahCount(selectedSurah));

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: _cardBg,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) {
          final maxA = QuranMetadata.getAyahCount(selectedSurah).clamp(1, 286);
          if (startA > maxA) startA = 1;
          if (endA > maxA) endA = maxA;
          if (endA < startA) endA = startA;

          return Padding(
            padding: EdgeInsets.fromLTRB(
              18,
              16,
              18,
              MediaQuery.of(ctx).viewInsets.bottom + 20,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  _isId ? 'Tambah Target Hafalan' : 'Add Memorization Target',
                  style: TextStyle(
                    color: _ink,
                    fontSize: 16,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 12),
                // Quick Preset Packs
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    ActionChip(
                      avatar: const Icon(Icons.bolt_rounded,
                          size: 16, color: Color(0xFF059669)),
                      label: Text(_isId ? '+ Juz 30 Pendek' : '+ Short Juz 30'),
                      backgroundColor: _dark
                          ? const Color(0xFF13261F)
                          : const Color(0xFFECFDF5),
                      side: BorderSide(
                        color: const Color(0xFF10B981).withValues(alpha: 0.4),
                      ),
                      labelStyle: TextStyle(
                          color: _dark
                              ? Colors.white
                              : const Color(0xFF065F46),
                          fontSize: 11.5,
                          fontWeight: FontWeight.w800),
                      onPressed: () async {
                        final added = await _srs.addPresetPack('juz30_short');
                        if (ctx.mounted) Navigator.pop(ctx);
                        _showSnack(_isId
                            ? '✨ $added surat pendek Juz 30 ditambahkan!'
                            : '✨ Added $added short Juz 30 surahs!');
                      },
                    ),
                    ActionChip(
                      avatar: const Icon(Icons.auto_awesome_rounded,
                          size: 16, color: Color(0xFFD97706)),
                      label: Text(_isId
                          ? '+ Surat Pilihan (Mulk/Yasin/Kahfi)'
                          : '+ Selected Surahs'),
                      backgroundColor: _dark
                          ? const Color(0xFF13261F)
                          : const Color(0xFFFFFBEB),
                      side: BorderSide(
                        color: const Color(0xFFF59E0B).withValues(alpha: 0.45),
                      ),
                      labelStyle: TextStyle(
                          color: _dark
                              ? Colors.white
                              : const Color(0xFF92400E),
                          fontSize: 11.5,
                          fontWeight: FontWeight.w800),
                      onPressed: () async {
                        final added = await _srs.addPresetPack('pilihan');
                        if (ctx.mounted) Navigator.pop(ctx);
                        _showSnack(_isId
                            ? '✨ $added blok Surat Pilihan ditambahkan!'
                            : '✨ Added $added selected surah blocks!');
                      },
                    ),
                  ],
                ),
                Divider(color: _cardBorder, height: 24),
                Text(
                  _isId
                      ? 'Atau Pilih Surat & Rentang Ayat:'
                      : 'Or Custom Surah & Ayahs:',
                  style: TextStyle(
                      color: _inkSub,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 8),
                DropdownButtonFormField<int>(
                  initialValue: selectedSurah,
                  dropdownColor: _cardBg,
                  style: TextStyle(color: _ink, fontSize: 13),
                  decoration: InputDecoration(
                    filled: true,
                    fillColor: _fieldBg,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide(color: _cardBorder),
                    ),
                  ),
                  items: List.generate(114, (i) {
                    final s = i + 1;
                    return DropdownMenuItem<int>(
                      value: s,
                      child: Text(
                        '$s. ${_surahLatin(s)} (${QuranMetadata.getSurahNameArabic(s)})',
                      ),
                    );
                  }),
                  onChanged: (v) {
                    if (v == null) return;
                    setLocal(() {
                      selectedSurah = v;
                      final m = QuranMetadata.getAyahCount(v).clamp(1, 286);
                      startA = 1;
                      endA = math.min(10, m);
                    });
                  },
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: DropdownButtonFormField<int>(
                        initialValue: startA,
                        dropdownColor: _cardBg,
                        style: TextStyle(color: _ink, fontSize: 13),
                        decoration: InputDecoration(
                          labelText: _isId ? 'Dari Ayat' : 'From Ayah',
                          labelStyle: TextStyle(color: _inkSub),
                          filled: true,
                          fillColor: _fieldBg,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        items: List.generate(maxA, (i) => i + 1)
                            .map((a) => DropdownMenuItem(
                                value: a, child: Text('Ayat $a')))
                            .toList(),
                        onChanged: (v) {
                          if (v == null) return;
                          setLocal(() {
                            startA = v;
                            if (endA < startA) endA = startA;
                          });
                        },
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: DropdownButtonFormField<int>(
                        initialValue: endA,
                        dropdownColor: _cardBg,
                        style: TextStyle(color: _ink, fontSize: 13),
                        decoration: InputDecoration(
                          labelText: _isId ? 'Sampai Ayat' : 'To Ayah',
                          labelStyle: TextStyle(color: _inkSub),
                          filled: true,
                          fillColor: _fieldBg,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        items: List.generate(maxA - startA + 1, (i) => startA + i)
                            .map((a) => DropdownMenuItem(
                                value: a, child: Text('Ayat $a')))
                            .toList(),
                        onChanged: (v) {
                          if (v == null) return;
                          setLocal(() => endA = v);
                        },
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFF10B981),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 13),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  onPressed: () async {
                    await _srs.addUnit(
                      surah: selectedSurah,
                      startAyah: startA,
                      endAyah: endA,
                    );
                    if (ctx.mounted) Navigator.pop(ctx);
                    _showSnack(_isId
                        ? '✅ Ditambahkan ke jadwal Sabaq hari ini!'
                        : '✅ Added to today\'s Sabaq schedule!');
                  },
                  icon: const Icon(Icons.add_rounded, size: 18),
                  label: Text(
                    _isId ? 'Simpan ke Jadwal Hafalan' : 'Save to Schedule',
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Future<void> _showRateUnitSheet(HafizMemoryUnit unit) async {
    final name = _surahLatin(unit.surah);
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: _cardBg,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(18, 16, 18, 22),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              '${_isId ? "Nilai Setoran" : "Rate Review"} • $name ${unit.startAyah}–${unit.endAyah}',
              style: TextStyle(
                color: _ink,
                fontSize: 15,
                fontWeight: FontWeight.w900,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              _isId
                  ? 'Jadwal muroja\'ah otomatis menyesuaikan kelancaran bacaan Anda.'
                  : 'Next review date adapts automatically to your fluency.',
              style: TextStyle(color: _inkSub, fontSize: 12),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFF10B981),
                      padding: const EdgeInsets.symmetric(vertical: 12),
                    ),
                    onPressed: () async {
                      await _srs.recordReview(unit.id, 100);
                      if (ctx.mounted) Navigator.pop(ctx);
                      _showSnack(_isId
                          ? '🌟 Mutqin! Skor naik & jadwal mundur otomatis.'
                          : '🌟 Mutqin! Strength increased.');
                    },
                    child: Text(
                      _isId ? 'Mutqin\n(100%)' : 'Mutqin\n(100%)',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                          fontSize: 12, fontWeight: FontWeight.w800),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFFF59E0B),
                      foregroundColor: Colors.black,
                      padding: const EdgeInsets.symmetric(vertical: 12),
                    ),
                    onPressed: () async {
                      await _srs.recordReview(unit.id, 80);
                      if (ctx.mounted) Navigator.pop(ctx);
                      _showSnack(_isId
                          ? '👍 Lancar! Dijadwalkan ulang 2 hari lagi.'
                          : '👍 Good! Scheduled in 2 days.');
                    },
                    child: Text(
                      _isId ? 'Lancar\n(80%)' : 'Good\n(80%)',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                          fontSize: 12, fontWeight: FontWeight.w800),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFFEF4444),
                      padding: const EdgeInsets.symmetric(vertical: 12),
                    ),
                    onPressed: () async {
                      await _srs.recordReview(unit.id, 50);
                      if (ctx.mounted) Navigator.pop(ctx);
                      _showSnack(_isId
                          ? '🔁 Dijadwalkan ulang besok agar makin kuat.'
                          : '🔁 Scheduled again tomorrow.');
                    },
                    child: Text(
                      _isId ? 'Perlu Ulang\n(50%)' : 'Repeat\n(50%)',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                          fontSize: 12, fontWeight: FontWeight.w800),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Color _strengthColor(int strength) {
    if (strength >= 80) return const Color(0xFF10B981);
    if (strength >= 55) return const Color(0xFFF59E0B);
    return const Color(0xFFEF4444);
  }

  Widget _buildModeSwitcherPill({required bool isDark}) {
    return Container(
      margin: const EdgeInsets.only(right: 8),
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: isDark
            ? Colors.white.withValues(alpha: 0.08)
            : Colors.black.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _modePillOption(
            label: _isId ? '3 Langkah' : 'Guided',
            selected: !_isProMode,
            isDark: isDark,
            onTap: () {
              if (!_isProMode) return;
              HapticFeedback.selectionClick();
              setState(() => _isProMode = false);
            },
          ),
          _modePillOption(
            label: _isId ? 'Mode Pro' : 'Pro Mode',
            selected: _isProMode,
            isDark: isDark,
            onTap: () {
              if (_isProMode) return;
              HapticFeedback.selectionClick();
              setState(() => _isProMode = true);
            },
          ),
        ],
      ),
    );
  }

  Widget _modePillOption({
    required String label,
    required bool selected,
    required bool isDark,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 5),
        decoration: BoxDecoration(
          color: selected ? const Color(0xFF10B981) : Colors.transparent,
          borderRadius: BorderRadius.circular(11),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: selected
                ? Colors.white
                : (isDark ? const Color(0xFF94A3B8) : const Color(0xFF475569)),
            fontSize: 10.6,
            fontWeight: FontWeight.w800,
          ),
        ),
      ),
    );
  }

  Widget _buildKidsModeTogglePill(bool isKids, {bool compact = false}) {
    if (compact) {
      return IconButton(
        key: const ValueKey('studio_kids_mode_toggle_btn'),
        tooltip: isKids
            ? (_isId ? 'Mode Kids (Ketuk untuk ganti)' : 'Kids Mode (Tap to switch)')
            : (_isId ? 'Mode Pro (Ketuk untuk ganti)' : 'Pro Mode (Tap to switch)'),
        visualDensity: VisualDensity.compact,
        padding: const EdgeInsets.all(4),
        constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
        onPressed: () => unawaited(KidsModeSwitchSheet.show(context)),
        icon: Container(
          width: 30,
          height: 30,
          decoration: BoxDecoration(
            color: isKids
                ? const Color(0xFFFDE047)
                : Colors.white.withValues(alpha: 0.16),
            shape: BoxShape.circle,
            border: Border.all(
              color: isKids
                  ? Colors.white
                  : Colors.white.withValues(alpha: 0.30),
            ),
          ),
          alignment: Alignment.center,
          child: Text(
            isKids ? '🎈' : '🎓',
            style: const TextStyle(fontSize: 13),
          ),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(right: 4),
      child: Kids3DButton(
        key: const ValueKey('studio_kids_mode_toggle_btn'),
        palette: isKids ? KidsToyboxTheme.gold : KidsToyboxTheme.white,
        borderRadius: 999,
        depth: 2.2,
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
        onTap: () => unawaited(KidsModeSwitchSheet.show(context)),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              isKids ? '🎈' : '🎓',
              style: const TextStyle(fontSize: 12),
            ),
            const SizedBox(width: 4),
            Text(
              isKids ? 'Kids' : 'Pro',
              style: TextStyle(
                color: isKids
                    ? const Color(0xFF78350F)
                    : KidsToyboxTheme.inkDark,
                fontSize: 11,
                fontWeight: FontWeight.w900,
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final app = AppState.instance;
    final isDark = app.isDarkMode;
    final c = app.colors;

    return ValueListenableBuilder<bool>(
      valueListenable: app.tahfizKidsModeNotifier,
      builder: (_, isKids, __) {
        if (!_isProMode) {
          final Widget guidedBody = Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 680),
              child: HafizGuidedHubView(
                controller: widget.controller,
                onOpenProTab: (tabIdx) {
                  setState(() {
                    _isProMode = true;
                    _activeStageIndex = tabIdx.clamp(0, 4);
                  });
                },
                onOpenMoreHafalanTools: widget.onOpenMoreHafalanTools == null
                    ? null
                    : () {
                        final cb = widget.onOpenMoreHafalanTools!;
                        Navigator.of(context).pop();
                        WidgetsBinding.instance
                            .addPostFrameCallback((_) => cb());
                      },
              ),
            ),
          );

          return Scaffold(
            backgroundColor: isKids
                ? KidsToyboxTheme.skyMid
                : (isDark ? const Color(0xFF081418) : const Color(0xFFF3F8FC)),
            appBar: AppBar(
              backgroundColor: isKids
                  ? KidsToyboxTheme.skyTop
                  : (isDark
                      ? const Color(0xFF0B1C22)
                      : const Color(0xFFF3F8FC)),
              foregroundColor: isKids ? KidsToyboxTheme.inkDark : c.text,
              elevation: 0,
              title: Text(
                isKids
                    ? (_isId ? 'Studio Hafalan Kids ⭐' : 'Kids Hafiz Studio ⭐')
                    : (_isId ? 'Studio Hafalan' : 'Memorization Studio'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: isKids ? KidsToyboxTheme.inkDark : c.text,
                  fontSize: 16.5,
                  fontWeight: FontWeight.w900,
                ),
              ),
              actions: [
                IconButton(
                  key: const ValueKey('hafiz_studio_ring_btn'),
                  tooltip: _isId
                      ? 'Ring Remote Bluetooth'
                      : 'Bluetooth Ring Remote',
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.all(4),
                  constraints:
                      const BoxConstraints(minWidth: 34, minHeight: 34),
                  onPressed: () {
                    HapticFeedback.selectionClick();
                    unawaited(showPrayerRingRemoteSheet(
                      context,
                      forceDark: isDark && !isKids,
                    ));
                  },
                  icon: ValueListenableBuilder<PrayerRingInputMode>(
                    valueListenable:
                        PrayerRingRemoteService.instance.inputModeNotifier,
                    builder: (_, ringMode, __) {
                      final active = ringMode.ringActive;
                      return Container(
                        width: 30,
                        height: 30,
                        decoration: BoxDecoration(
                          color: active
                              ? const Color(0xFF10B981).withValues(alpha: 0.22)
                              : (isKids
                                  ? Colors.white.withValues(alpha: 0.72)
                                  : c.surface),
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: active
                                ? const Color(0xFF10B981)
                                : (isKids
                                    ? KidsToyboxTheme.inkDark
                                        .withValues(alpha: 0.25)
                                    : c.border),
                          ),
                        ),
                        alignment: Alignment.center,
                        child: Icon(
                          Icons.bluetooth_connected_rounded,
                          color: active
                              ? const Color(0xFF10B981)
                              : (isKids ? KidsToyboxTheme.inkDark : c.text),
                          size: 16,
                        ),
                      );
                    },
                  ),
                ),
                Center(child: _buildKidsModeTogglePill(isKids)),
                Center(child: _buildModeSwitcherPill(isDark: isDark && !isKids)),
              ],
            ),
            body: isKids ? KidsToyboxBackdrop(child: guidedBody) : guidedBody,
          );
        }

        final scaffoldBg = isKids
            ? KidsToyboxTheme.skyMid
            : (isDark ? const Color(0xFF0A1419) : const Color(0xFFF1FBF8));
        final activeStage =
            _activeStageIndex != null ? kHafizStages[_activeStageIndex!] : null;

        final Widget stageBody = Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 300),
              switchInCurve: Curves.easeOutCubic,
              switchOutCurve: Curves.easeInCubic,
              transitionBuilder: (child, animation) {
                final slide = Tween<Offset>(
                  begin: const Offset(0.05, 0),
                  end: Offset.zero,
                ).animate(animation);
                return FadeTransition(
                  opacity: animation,
                  child: SlideTransition(position: slide, child: child),
                );
              },
              child: _activeStageIndex == null
                  ? KeyedSubtree(
                      key: const ValueKey('stage_hub'),
                      child: HafizStageFlowHub(
                        onSelectStage: _openStage,
                        onOpenKitabah: () {
                          unawaited(KitabahCanvasScreen.show(
                            context,
                            controller: widget.controller,
                            initialSurah: _tikrarSurah,
                            initialAyah: _tikrarStart,
                          ));
                        },
                        onAddTarget: _showAddUnitDialog,
                      ),
                    )
                  : KeyedSubtree(
                      key: ValueKey('stage_$_activeStageIndex'),
                      child: _buildStageBody(_activeStageIndex!),
                    ),
            ),
          ),
        );

        return PopScope(
          canPop: _activeStageIndex == null,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop && _activeStageIndex != null) {
              HapticFeedback.selectionClick();
              setState(() => _activeStageIndex = null);
            }
          },
          child: Scaffold(
            backgroundColor: scaffoldBg,
            appBar: AppBar(
              backgroundColor: Colors.transparent,
              foregroundColor: Colors.white,
              elevation: 0,
              leading: IconButton(
                tooltip: _activeStageIndex != null
                    ? (_isId ? 'Kembali ke Peta Alur' : 'Back to Stage Flow')
                    : MaterialLocalizations.of(context).backButtonTooltip,
                onPressed: () {
                  HapticFeedback.selectionClick();
                  if (_activeStageIndex != null) {
                    setState(() => _activeStageIndex = null);
                  } else {
                    Navigator.of(context).maybePop();
                  }
                },
                icon: Icon(
                  _activeStageIndex != null
                      ? Icons.arrow_back_ios_new_rounded
                      : Icons.arrow_back_rounded,
                  size: 20,
                ),
              ),
              flexibleSpace: AnimatedContainer(
                duration: const Duration(milliseconds: 360),
                curve: Curves.easeOutCubic,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: isKids
                        ? const [Color(0xFF0EA5E9), Color(0xFF14B8A6)]
                        : (activeStage != null
                            ? (isDark
                                ? [
                                    activeStage.colorEnd
                                        .withValues(alpha: 0.72),
                                    const Color(0xFF102029),
                                  ]
                                : [activeStage.colorStart, activeStage.colorEnd])
                            : (isDark
                                ? const [Color(0xFF0F2942), Color(0xFF102029)]
                                : const [
                                    Color(0xFF0EA5E9),
                                    Color(0xFF4F46E5),
                                  ])),
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                ),
              ),
              titleSpacing: 0,
              title: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      if (activeStage != null) ...[
                        Icon(activeStage.icon, size: 15, color: Colors.white),
                        const SizedBox(width: 4),
                        Expanded(
                          child: Text(
                            'Stage ${activeStage.index + 1} • ${activeStage.title(_isId)}',
                            style: const TextStyle(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w900,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ] else
                        Expanded(
                          child: Text(
                            isKids
                                ? 'Mi-Hafiz Kids ⭐'
                                : (AppFlavorConfig.current.flavor ==
                                        AppFlavor.mihafiz
                                    ? 'Mi-Hafiz Studio'
                                    : 'Hafiz Studio Pro'),
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w900,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                  ),
                  Text(
                    activeStage != null
                        ? activeStage.subtitle(_isId)
                        : (_isId
                            ? 'Alur Petualangan Hafiz • 5 Stage Seru'
                            : 'Hafiz Adventure Flow • 5 Fun Stages'),
                    style: TextStyle(
                      fontSize: 10.5,
                      color: Colors.white.withValues(alpha: 0.88),
                      fontWeight: FontWeight.w600,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
              actions: [
                IconButton(
                  key: const ValueKey('hafiz_studio_ring_btn'),
                  tooltip: _isId
                      ? 'Ring Remote Bluetooth'
                      : 'Bluetooth Ring Remote',
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.all(4),
                  constraints:
                      const BoxConstraints(minWidth: 34, minHeight: 34),
                  onPressed: () {
                    HapticFeedback.selectionClick();
                    unawaited(showPrayerRingRemoteSheet(
                      context,
                      forceDark: isDark && !isKids,
                    ));
                  },
                  icon: ValueListenableBuilder<PrayerRingInputMode>(
                    valueListenable:
                        PrayerRingRemoteService.instance.inputModeNotifier,
                    builder: (_, ringMode, __) {
                      final active = ringMode.ringActive;
                      return Container(
                        width: 30,
                        height: 30,
                        decoration: BoxDecoration(
                          color: active
                              ? const Color(0xFF10B981).withValues(alpha: 0.30)
                              : Colors.white.withValues(alpha: 0.16),
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: active
                                ? const Color(0xFF34D399)
                                : Colors.white.withValues(alpha: 0.28),
                          ),
                        ),
                        alignment: Alignment.center,
                        child: Icon(
                          Icons.bluetooth_connected_rounded,
                          color: active
                              ? const Color(0xFF6EE7B7)
                              : Colors.white,
                          size: 16,
                        ),
                      );
                    },
                  ),
                ),
                _buildKidsModeTogglePill(isKids, compact: true),
                if (AppFlavorConfig.current.flavor != AppFlavor.mihafiz)
                  Center(child: _buildModeSwitcherPill(isDark: true)),
                IconButton(
                  tooltip: _isId ? 'Latihan Tulis (Kitabah)' : 'Writing Drill',
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.all(4),
                  constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
                  onPressed: () {
                    unawaited(KitabahCanvasScreen.show(
                      context,
                      controller: widget.controller,
                      initialSurah: _tikrarSurah,
                      initialAyah: _tikrarStart,
                    ));
                  },
                  icon: Container(
                    width: 30,
                    height: 30,
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.16),
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.28),
                      ),
                    ),
                    alignment: Alignment.center,
                    child: const Icon(Icons.edit_outlined,
                        color: Colors.white, size: 16),
                  ),
                ),
                IconButton(
                  tooltip: _isId ? 'Tambah Hafalan' : 'Add Target',
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.all(4),
                  constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
                  onPressed: _showAddUnitDialog,
                  icon: Container(
                    width: 30,
                    height: 30,
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.16),
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.28),
                      ),
                    ),
                    alignment: Alignment.center,
                    child: const Icon(Icons.add_rounded,
                        color: Colors.white, size: 18),
                  ),
                ),
                const SizedBox(width: 2),
              ],
            ),
            body: isKids ? KidsToyboxBackdrop(child: stageBody) : stageBody,
            bottomNavigationBar: activeStage == null
                ? null
                : _buildStageBottomNav(
                    activeStage,
                    isDark: isDark,
                    isKids: isKids,
                  ),
          ),
        );
      },
    );
  }

  Widget _buildStageBody(int stageIndex) {
    switch (stageIndex) {
      case HafizStudioScreen.tabProgram:
        return HafizAdaptiveProgramTab(
          controller: widget.controller,
          onOpenBlurAtAyah: widget.onOpenBlurAtAyah,
          onJumpToSrsTab: () => _openStage(HafizStudioScreen.tabSrs),
          onStartTikrarBlock: (surah, startAyah, endAyah) {
            setState(() {
              _tikrarSurah = surah;
              _tikrarStart = startAyah;
              _tikrarEnd = endAyah;
              _tikrarActiveAyah = startAyah;
            });
            _openStage(HafizStudioScreen.tabPractice);
          },
        );
      case HafizStudioScreen.tabKhatamMap:
        return HafizKhatamMapTab(
          controller: widget.controller,
          onStartJuzExam: _launchJuzExam,
          onStartTikrarBlock: (surah, startAyah, endAyah) {
            setState(() {
              _tikrarSurah = surah;
              _tikrarStart = startAyah;
              _tikrarEnd = endAyah;
              _tikrarActiveAyah = startAyah;
            });
            _openStage(HafizStudioScreen.tabPractice);
          },
          onOpenBlurAtAyah: widget.onOpenBlurAtAyah,
        );
      case HafizStudioScreen.tabSrs:
        return _buildSrsTab();
      case HafizStudioScreen.tabPractice:
        return _buildTikrarTab();
      case HafizStudioScreen.tabExam:
      default:
        return _buildTasmiExamTab();
    }
  }

  Widget _buildStageBottomNav(
    HafizStageMeta stage, {
    required bool isDark,
    bool isKids = false,
  }) {
    final bool hasNext = stage.index < kHafizStages.length - 1;
    final HafizStageMeta? nextStage =
        hasNext ? kHafizStages[stage.index + 1] : null;
    if (isKids) {
      return Container(
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.94),
          border: const Border(
            top: BorderSide(color: Color(0xFFBAE6FD), width: 1.3),
          ),
        ),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 9, 12, 10),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: Row(
                children: [
                  Kids3DButton(
                    palette: KidsToyboxTheme.white,
                    borderRadius: 999,
                    depth: 3,
                    padding: const EdgeInsets.symmetric(
                        horizontal: 14, vertical: 11),
                    onTap: () {
                      HapticFeedback.selectionClick();
                      setState(() => _activeStageIndex = null);
                    },
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.map_outlined,
                            size: 17, color: Color(0xFF0F766E)),
                        const SizedBox(width: 5),
                        Text(
                          _isId ? 'Peta Alur' : 'All Stages',
                          style: const TextStyle(
                            color: KidsToyboxTheme.inkDark,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Kids3DButton(
                      palette: nextStage != null
                          ? KidsToyboxTheme.sky
                          : KidsToyboxTheme.green,
                      borderRadius: 999,
                      depth: 3.5,
                      showSparkle: true,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 11),
                      onTap: () {
                        HapticFeedback.lightImpact();
                        if (nextStage != null) {
                          unawaited(HafizCelebrationSound.instance
                              .playWordPop(comboIndex: nextStage.index));
                          _openStage(nextStage.index);
                        } else {
                          unawaited(HafizCelebrationSound.instance
                              .playAyahCompleteChime());
                          setState(() => _activeStageIndex = null);
                        }
                      },
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Flexible(
                            child: Text(
                              nextStage != null
                                  ? (_isId
                                      ? 'Lanjut: ${nextStage.emoji} ${nextStage.titleId}'
                                      : 'Next: ${nextStage.emoji} ${nextStage.titleEn}')
                                  : (_isId
                                      ? '🏆 Selesai • Kembali ke Alur 🚀'
                                      : '🏆 Finish • Back to Path 🚀'),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 12.5,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    final barBg = isDark ? const Color(0xFF0E1D26) : Colors.white;
    final border = isDark ? Colors.white12 : const Color(0xFFE2E8F0);

    return Container(
      decoration: BoxDecoration(
        color: barBg,
        border: Border(top: BorderSide(color: border)),
        boxShadow: isDark
            ? null
            : [
                BoxShadow(
                  color: const Color(0xFF0F172A).withValues(alpha: 0.06),
                  blurRadius: 12,
                  offset: const Offset(0, -3),
                ),
              ],
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 9, 12, 10),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: Row(
              children: [
                // Back to Vertical Stage Flow Hub
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: _ink,
                    side: BorderSide(color: border),
                    padding: const EdgeInsets.symmetric(
                        horizontal: 14, vertical: 12),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                  onPressed: () {
                    HapticFeedback.selectionClick();
                    setState(() => _activeStageIndex = null);
                  },
                  icon: const Icon(Icons.map_outlined, size: 17),
                  label: Text(
                    _isId ? 'Peta Alur' : 'All Stages',
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                // Advance to Next Stage (or finish & celebrate back on Hub)
                Expanded(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: nextStage != null
                            ? [nextStage.colorStart, nextStage.colorEnd]
                            : const [Color(0xFF10B981), Color(0xFF059669)],
                      ),
                      borderRadius: BorderRadius.circular(999),
                      boxShadow: [
                        BoxShadow(
                          color: (nextStage?.colorStart ??
                                  const Color(0xFF10B981))
                              .withValues(alpha: 0.32),
                          blurRadius: 12,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: Material(
                      color: Colors.transparent,
                      child: InkWell(
                        borderRadius: BorderRadius.circular(999),
                        onTap: () {
                          HapticFeedback.lightImpact();
                          if (nextStage != null) {
                            unawaited(HafizCelebrationSound.instance
                                .playWordPop(comboIndex: nextStage.index));
                            _openStage(nextStage.index);
                          } else {
                            unawaited(HafizCelebrationSound.instance
                                .playAyahCompleteChime());
                            setState(() => _activeStageIndex = null);
                          }
                        },
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 16, vertical: 12),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Flexible(
                                child: Text(
                                  nextStage != null
                                      ? (_isId
                                          ? 'Lanjut: ${nextStage.emoji} ${nextStage.titleId}'
                                          : 'Next: ${nextStage.emoji} ${nextStage.titleEn}')
                                      : (_isId
                                          ? '🏆 Selesai • Kembali ke Alur'
                                          : '🏆 Finish • Back to Path'),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w900,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              Icon(
                                nextStage != null
                                    ? Icons.arrow_forward_rounded
                                    : Icons.celebration_rounded,
                                color: Colors.white,
                                size: 17,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ═══════════════════════════════════════════════════════════════
  // TAB 1: SABAQ – SABQI – MANZIL (SRS) & MUTQIN SCORE
  // ═══════════════════════════════════════════════════════════════
  Widget _buildSrsTab() {
    return ListenableBuilder(
      listenable: _srs,
      builder: (context, _) {
        final sabaq = _srs.unitsByStage(HafizTrackStage.sabaq);
        final sabqi = _srs.unitsByStage(HafizTrackStage.sabqi);
        final manzil = _srs.unitsByStage(HafizTrackStage.manzil);
        final mutqin = _srs.overallMutqinPercent;

        return ListView(
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 28),
          children: [
            // Hero Mutqin Dashboard Card
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: _dark
                      ? const [Color(0xFF0E2920), Color(0xFF0A1D17)]
                      : const [Color(0xFFECFDF5), Color(0xFFE0F2FE)],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(
                  color: const Color(0xFF10B981)
                      .withValues(alpha: _dark ? 0.35 : 0.30),
                ),
                boxShadow: _cardShadow,
              ),
              child: Row(
                children: [
                  _metricPill(
                    label: _isId ? 'Skor Mutqin' : 'Mutqin',
                    value: '$mutqin%',
                    color: _strengthColor(mutqin),
                  ),
                  const SizedBox(width: 8),
                  _metricPill(
                    label: _isId ? 'Total Ayat' : 'Ayahs',
                    value: '${_srs.totalMemorizedAyahs}',
                    color: const Color(0xFF0284C7),
                  ),
                  const SizedBox(width: 8),
                  _metricPill(
                    label: _isId ? 'Streak' : 'Streak',
                    value: '${_srs.streakDays}🔥',
                    color: const Color(0xFFD97706),
                  ),
                  const SizedBox(width: 8),
                  _metricPill(
                    label: _isId ? 'Hari Ini' : 'Today',
                    value: '${_srs.todayReviews}',
                    color: const Color(0xFF7C3AED),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),

            // Fami bi Syauqin 7-Day Cycle quick guide banner (if selected)
            if (HafizProgramService.instance.goalTrack ==
                HafizGoalTrack.famiBiSyauqin) ...[
              Builder(builder: (_) {
                final todayHizb = HafizProgramService.famiBiSyauqinDay(
                    DateTime.now().weekday);
                return Container(
                  margin: const EdgeInsets.only(bottom: 10),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: _dark ? const Color(0xFF0E1F19) : const Color(0xFFF0F9FF),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: const Color(0xFF0EA5E9).withValues(alpha: 0.40),
                    ),
                    boxShadow: _cardShadow,
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.calendar_view_week_rounded,
                          color: Color(0xFF0284C7), size: 20),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '📖 Fami bi Syauqin • ${todayHizb.arabicMnemonic}',
                              style: TextStyle(
                                color: _dark
                                    ? const Color(0xFF38BDF8)
                                    : const Color(0xFF0369A1),
                                fontSize: 11.5,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                            Text(
                              _isId ? todayHizb.titleId : todayHizb.titleEn,
                              style: TextStyle(
                                color: _ink,
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                );
              }),
            ],

            // Error Heatmap quick-jump banner when mistakes exist
            if (_srs.weakSpotCount > 0) ...[
              InkWell(
                borderRadius: BorderRadius.circular(14),
                onTap: () {
                  setState(() => _practiceMode = 6);
                  _openStage(HafizStudioScreen.tabPractice);
                },
                child: Container(
                  margin: const EdgeInsets.only(bottom: 10),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  decoration: BoxDecoration(
                    color: const Color(0xFFEF4444)
                        .withValues(alpha: _dark ? 0.14 : 0.08),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: const Color(0xFFEF4444).withValues(alpha: 0.42),
                    ),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.local_fire_department_rounded,
                          color: Color(0xFFEF4444), size: 20),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          _isId
                              ? '🔥 ${_srs.weakSpotCount} Titik Rawan terdeteksi — Latih di Klinik Heatmap'
                              : '🔥 ${_srs.weakSpotCount} Weak Spots detected — Open Heatmap Clinic',
                          style: TextStyle(
                            color: _dark
                                ? const Color(0xFFFCA5A5)
                                : const Color(0xFFB91C1C),
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      const Icon(Icons.chevron_right_rounded,
                          color: Color(0xFFEF4444), size: 18),
                    ],
                  ),
                ),
              ),
            ],

            // Sholat-Driven Muroja'ah (FSRS Due Units -> Rakaat 1 & 2)
            if (_srs.units.isNotEmpty) ...[
              ListenableBuilder(
                listenable: HafizProgramService.instance,
                builder: (context, _) {
                  final pendingIds =
                      HafizProgramService.instance.pendingSholatSrsUnitIds;
                  return Container(
                    margin: const EdgeInsets.only(bottom: 12),
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: _cardBg,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: const Color(0xFF10B981).withValues(alpha: 0.35),
                      ),
                      boxShadow: _cardShadow,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            const Icon(Icons.mosque_rounded,
                                color: Color(0xFF059669), size: 18),
                            const SizedBox(width: 7),
                            Expanded(
                              child: Text(
                                _isId
                                    ? '🕌 Muroja\'ah dalam Sholat (FSRS → Rakaat 1 & 2)'
                                    : '🕌 Prayer-Driven Muroja\'ah (FSRS → Rakaat 1 & 2)',
                                style: TextStyle(
                                  color: _ink,
                                  fontSize: 12.2,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            children: [
                              for (final slot in const [
                                PrayerSlotKind.subuh,
                                PrayerSlotKind.maghrib,
                                PrayerSlotKind.isya,
                                PrayerSlotKind.sunnah,
                              ])
                                Padding(
                                  padding: const EdgeInsets.only(right: 6),
                                  child: ChoiceChip(
                                    label: Text(slot.label(isId: _isId),
                                        style: TextStyle(
                                          fontSize: 10.5,
                                          fontWeight: FontWeight.w700,
                                          color: _sholatSrsSlot == slot
                                              ? Colors.white
                                              : _inkMuted,
                                        )),
                                    selected: _sholatSrsSlot == slot,
                                    selectedColor: const Color(0xFF10B981),
                                    backgroundColor: _fieldBg,
                                    onSelected: (_) =>
                                        setState(() => _sholatSrsSlot = slot),
                                  ),
                                ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Expanded(
                              child: FilledButton.icon(
                                style: FilledButton.styleFrom(
                                  backgroundColor: const Color(0xFF10B981),
                                  foregroundColor: Colors.white,
                                  padding:
                                      const EdgeInsets.symmetric(vertical: 9),
                                ),
                                onPressed: () async {
                                  final n = await HafizProgramService.instance
                                      .launchSrsDueInPrayerMode(
                                          slot: _sholatSrsSlot);
                                  if (!context.mounted) return;
                                  if (n > 0) {
                                    Navigator.of(context).pop();
                                  }
                                },
                                icon: const Icon(Icons.play_arrow_rounded,
                                    size: 16),
                                label: Text(
                                  _isId
                                      ? 'Pasang ke Sholat (${_sholatSrsSlot.label(isId: true)})'
                                      : 'Load into Prayer',
                                  style: const TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w900),
                                ),
                              ),
                            ),
                            if (pendingIds.isNotEmpty) ...[
                              const SizedBox(width: 8),
                              OutlinedButton.icon(
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: _dark
                                      ? const Color(0xFFFDE68A)
                                      : const Color(0xFFB45309),
                                  side: const BorderSide(
                                      color: Color(0xFFF59E0B)),
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 10, vertical: 9),
                                ),
                                onPressed: () async {
                                  final done = await HafizProgramService
                                      .instance
                                      .completePendingSholatSrsReview();
                                  _showSnack(_isId
                                      ? '✅ $done blok SRS selesai muroja\'ah via Sholat!'
                                      : '✅ $done SRS units marked reviewed via Prayer!');
                                },
                                icon: const Icon(Icons.verified_rounded,
                                    size: 15),
                                label: Text(
                                  _isId ? 'Selesai Sholat' : 'Mark Done',
                                  style: const TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w800),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ],
                    ),
                  );
                },
              ),
            ],

            if (_srs.units.isEmpty) ...[
              Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: _cardBg,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: _cardBorder),
                  boxShadow: _cardShadow,
                ),
                child: Column(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: const Color(0xFF10B981)
                            .withValues(alpha: _dark ? 0.18 : 0.12),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(Icons.auto_stories_rounded,
                          color: Color(0xFF10B981), size: 32),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      _isId
                          ? 'Mulai Jadwal Hafalan 3-Track (Sabaq – Sabqi – Manzil)'
                          : 'Start Your 3-Track Memorization Schedule',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: _ink,
                        fontSize: 14.5,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      _isId
                          ? 'Pilih paket cepat di bawah atau tambahkan surat/ayat target Anda. MI-QRO otomatis mengatur jadwal muroja\'ah harian.'
                          : 'Pick a quick pack below or add custom ayahs. MI-QRO schedules your daily reviews automatically.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: _inkSub, fontSize: 12),
                    ),
                    const SizedBox(height: 14),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      alignment: WrapAlignment.center,
                      children: [
                        FilledButton.icon(
                          style: FilledButton.styleFrom(
                            backgroundColor: const Color(0xFF10B981),
                            foregroundColor: Colors.white,
                          ),
                          onPressed: () async {
                            final n = await _srs.addPresetPack('juz30_short');
                            _showSnack(_isId
                                ? '✨ $n surat pendek Juz 30 siap dihafal!'
                                : '✨ $n Juz 30 short surahs ready!');
                          },
                          icon: const Icon(Icons.bolt_rounded, size: 16),
                          label: Text(_isId
                              ? 'Mulai Juz 30 Pendek'
                              : 'Start Short Juz 30'),
                        ),
                        OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            foregroundColor: _dark
                                ? const Color(0xFFF59E0B)
                                : const Color(0xFFB45309),
                            side: const BorderSide(color: Color(0xFFF59E0B)),
                          ),
                          onPressed: () async {
                            final n = await _srs.addPresetPack('pilihan');
                            _showSnack(_isId
                                ? '✨ $n blok Surat Pilihan ditambahkan!'
                                : '✨ $n selected surah blocks added!');
                          },
                          icon: const Icon(Icons.star_rounded, size: 16),
                          label:
                              Text(_isId ? 'Surat Pilihan' : 'Selected Surahs'),
                        ),
                        OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            foregroundColor: _ink,
                            side: BorderSide(color: _cardBorder),
                          ),
                          onPressed: _showAddUnitDialog,
                          icon: const Icon(Icons.add_rounded, size: 16),
                          label: Text(
                              _isId ? 'Pilih Surat Kustom' : 'Custom Surah'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ] else ...[
              _buildTrackSection(
                title: _isId
                    ? '🟢 SABAQ — Hafalan Baru (${sabaq.length})'
                    : '🟢 SABAQ — New Memorization (${sabaq.length})',
                accent: const Color(0xFF059669),
                units: sabaq,
              ),
              _buildTrackSection(
                title: _isId
                    ? '🟡 SABQI — Ulang 7 Hari Terakhir (${sabqi.length})'
                    : '🟡 SABQI — Recent 7-Day Review (${sabqi.length})',
                accent: const Color(0xFFD97706),
                units: sabqi,
              ),
              _buildTrackSection(
                title: _isId
                    ? '🔵 MANZIL — Muroja\'ah Jangka Panjang (${manzil.length})'
                    : '🔵 MANZIL — Long-Term Muroja\'ah (${manzil.length})',
                accent: const Color(0xFF0284C7),
                units: manzil,
              ),
            ],
          ],
        );
      },
    );
  }

  Widget _metricPill({
    required String label,
    required String value,
    required Color color,
  }) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 6),
        decoration: BoxDecoration(
          color: _dark
              ? color.withValues(alpha: 0.14)
              : Colors.white.withValues(alpha: 0.90),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: color.withValues(alpha: 0.35)),
        ),
        child: Column(
          children: [
            Text(
              value,
              style: TextStyle(
                color: color,
                fontSize: 16,
                fontWeight: FontWeight.w900,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: _inkSub,
                fontSize: 10,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTrackSection({
    required String title,
    required Color accent,
    required List<HafizMemoryUnit> units,
  }) {
    if (units.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 6, bottom: 8),
          child: Text(
            title,
            style: TextStyle(
              color: accent,
              fontSize: 12.5,
              fontWeight: FontWeight.w900,
            ),
          ),
        ),
        for (final u in units) _buildUnitCard(u),
        const SizedBox(height: 8),
      ],
    );
  }

  Widget _buildUnitCard(HafizMemoryUnit u) {
    final sName = _surahLatin(u.surah);
    final arName = QuranMetadata.getSurahNameArabic(u.surah);
    final str = u.effectiveStrength;
    final col = _strengthColor(str);

    return Container(
      margin: const EdgeInsets.only(bottom: 9),
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: _cardBg,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: u.isDueToday ? col.withValues(alpha: 0.55) : _cardBorder,
        ),
        boxShadow: _cardShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '$sName • Ayat ${u.startAyah}–${u.endAyah}',
                      style: TextStyle(
                        color: _ink,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '$arName • ${u.isDueToday ? (_isId ? "Jadwal Hari Ini" : "Due Today") : (_isId ? "Ulang tiap ${u.intervalDays} hr" : "Every ${u.intervalDays}d")} • FSRS R:${(u.retrievability * 100).round()}% S:${u.stability.toStringAsFixed(1)}h',
                      style: TextStyle(color: _inkSub, fontSize: 10.5),
                    ),
                  ],
                ),
              ),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: col.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: col.withValues(alpha: 0.45)),
                ),
                child: Text(
                  '$str%',
                  style: TextStyle(
                    color: col,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                tooltip: _isId ? 'Hapus' : 'Remove',
                onPressed: () => unawaited(_srs.removeUnit(u.id)),
                icon: Icon(Icons.delete_outline_rounded,
                    color: _inkSub.withValues(alpha: 0.7), size: 18),
              ),
            ],
          ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: str / 100.0,
              minHeight: 5,
              color: col,
              backgroundColor: _dark ? Colors.white12 : const Color(0xFFE2E8F0),
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: const Color(0xFF059669),
                    side: BorderSide(
                      color: const Color(0xFF10B981).withValues(alpha: 0.5),
                    ),
                    padding: const EdgeInsets.symmetric(vertical: 8),
                  ),
                  onPressed: () async {
                    if (widget.onOpenBlurAtAyah != null) {
                      Navigator.of(context).pop();
                      await widget.onOpenBlurAtAyah!(u.surah, u.startAyah);
                    }
                  },
                  icon: const Icon(Icons.visibility_off_rounded, size: 15),
                  label: Text(
                    _isId ? 'Setor Blur' : 'Blur Recite',
                    style: const TextStyle(
                        fontSize: 11.5, fontWeight: FontWeight.w800),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: const Color(0xFF0284C7),
                    side: BorderSide(
                      color: const Color(0xFF0EA5E9).withValues(alpha: 0.45),
                    ),
                    padding: const EdgeInsets.symmetric(vertical: 8),
                  ),
                  onPressed: () {
                    setState(() {
                      _tikrarSurah = u.surah;
                      _tikrarStart = u.startAyah;
                      _tikrarEnd = u.endAyah;
                      _tikrarActiveAyah = u.startAyah;
                    });
                    _openStage(HafizStudioScreen.tabPractice);
                  },
                  icon: const Icon(Icons.repeat_rounded, size: 15),
                  label: const Text(
                    'Tikrar',
                    style:
                        TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFF10B981),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 8),
                  ),
                  onPressed: () => _showRateUnitSheet(u),
                  icon: const Icon(Icons.check_rounded, size: 15),
                  label: Text(
                    _isId ? 'Nilai' : 'Rate',
                    style: const TextStyle(
                        fontSize: 11.5, fontWeight: FontWeight.w800),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // ═══════════════════════════════════════════════════════════════
  // TAB 2: ARENA LATIHAN — TIKRAR 3×3 & 7 METODE HAFIZ PRO
  // ═══════════════════════════════════════════════════════════════
  Widget _buildTikrarTab() {
    final maxA = QuranMetadata.getAyahCount(_tikrarSurah).clamp(1, 286);
    final words = _getVerseWords(_tikrarSurah, _tikrarActiveAyah);
    final dropdownBorderColor =
        _dark ? Colors.white.withValues(alpha: 0.16) : const Color(0xFFCBD5E1);
    final dropdownBg = _dark ? const Color(0xFF162B36) : Colors.white;

    InputDecoration cleanDropdownDecoration() => InputDecoration(
          filled: true,
          fillColor: dropdownBg,
          isDense: true,
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: BorderSide(color: dropdownBorderColor),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: BorderSide(color: dropdownBorderColor),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: const BorderSide(color: Color(0xFF10B981), width: 1.5),
          ),
        );

    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 28),
      children: [
        // ── 1. Clean Elevated Config Card ──
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: _cardBg,
            borderRadius: BorderRadius.circular(22),
            border: Border.all(
              color: _dark ? Colors.white12 : const Color(0xFFE2E8F0),
            ),
            boxShadow: _dark
                ? null
                : [
                    BoxShadow(
                      color: const Color(0xFF0F172A).withValues(alpha: 0.06),
                      blurRadius: 18,
                      offset: const Offset(0, 6),
                    ),
                  ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Surah Selector Header + Dropdown
              Row(
                children: [
                  Icon(Icons.menu_book_outlined, size: 15, color: _inkSub),
                  const SizedBox(width: 6),
                  Text(
                    _isId ? 'Pilih Surah' : 'Select Surah',
                    style: TextStyle(
                      color: _inkSub,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              DropdownButtonFormField<int>(
                initialValue: _tikrarSurah,
                isExpanded: true,
                icon: Icon(Icons.keyboard_arrow_down_rounded, color: _inkSub),
                dropdownColor: _cardBg,
                style: TextStyle(
                  color: _ink,
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                ),
                decoration: cleanDropdownDecoration(),
                items: List.generate(114, (i) {
                  final s = i + 1;
                  return DropdownMenuItem<int>(
                    value: s,
                    child: Text(
                      '$s. ${_surahLatin(s)} (${QuranMetadata.getSurahNameArabic(s)})',
                      overflow: TextOverflow.ellipsis,
                    ),
                  );
                }),
                onChanged: _tikrarRunning
                    ? null
                    : (v) {
                        if (v == null) return;
                        final m = QuranMetadata.getAyahCount(v).clamp(1, 286);
                        setState(() {
                          _tikrarSurah = v;
                          _tikrarStart = 1;
                          _tikrarEnd = math.min(5, m);
                          _tikrarActiveAyah = 1;
                          _tikrarHintWords = 0;
                        });
                      },
              ),
              const SizedBox(height: 12),

              // Mulai & Akhir 2-Column Dropdowns
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(Icons.timer_outlined,
                                size: 15, color: _inkSub),
                            const SizedBox(width: 5),
                            Text(
                              _isId ? 'Mulai' : 'Start',
                              style: TextStyle(
                                color: _inkSub,
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        DropdownButtonFormField<int>(
                          initialValue: _tikrarStart.clamp(1, maxA),
                          isExpanded: true,
                          icon: Icon(Icons.keyboard_arrow_down_rounded,
                              color: _inkSub),
                          dropdownColor: _cardBg,
                          style: TextStyle(
                            color: _ink,
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                          ),
                          decoration: cleanDropdownDecoration(),
                          items: List.generate(maxA, (i) => i + 1)
                              .map((a) => DropdownMenuItem(
                                  value: a, child: Text('Ayat $a')))
                              .toList(),
                          onChanged: _tikrarRunning
                              ? null
                              : (v) {
                                  if (v == null) return;
                                  setState(() {
                                    _tikrarStart = v;
                                    if (_tikrarEnd < v) _tikrarEnd = v;
                                    _tikrarActiveAyah = v;
                                  });
                                },
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(Icons.hourglass_empty_rounded,
                                size: 15, color: _inkSub),
                            const SizedBox(width: 5),
                            Text(
                              _isId ? 'Akhir' : 'End',
                              style: TextStyle(
                                color: _inkSub,
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        DropdownButtonFormField<int>(
                          initialValue: _tikrarEnd.clamp(_tikrarStart, maxA),
                          isExpanded: true,
                          icon: Icon(Icons.keyboard_arrow_down_rounded,
                              color: _inkSub),
                          dropdownColor: _cardBg,
                          style: TextStyle(
                            color: _ink,
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                          ),
                          decoration: cleanDropdownDecoration(),
                          items: List.generate(maxA - _tikrarStart + 1,
                                  (i) => _tikrarStart + i)
                              .map((a) => DropdownMenuItem(
                                  value: a, child: Text('Ayat $a')))
                              .toList(),
                          onChanged: _tikrarRunning
                              ? null
                              : (v) {
                                  if (v == null) return;
                                  setState(() => _tikrarEnd = v);
                                },
                        ),
                      ],
                    ),
                  ),
                ],
              ),

              // Quick Load Today's Mission Chip (when enrolled)
              if (HafizProgramService.instance.isEnrolled) ...[
                const SizedBox(height: 10),
                Align(
                  alignment: Alignment.centerLeft,
                  child: ActionChip(
                    avatar: const Icon(
                      Icons.today_rounded,
                      size: 15,
                      color: Color(0xFF059669),
                    ),
                    backgroundColor: _dark
                        ? const Color(0xFF132D24)
                        : const Color(0xFFECFDF5),
                    side: BorderSide(
                      color: const Color(0xFF10B981).withValues(alpha: 0.40),
                    ),
                    label: Text(
                      () {
                        final m = HafizProgramService.instance.todayMission;
                        return _isId
                            ? 'Muat Misi Hari Ini (${_surahLatin(m.surah)} ${m.startAyah}–${m.endAyah})'
                            : 'Load Today\'s Mission (${_surahLatin(m.surah)} ${m.startAyah}–${m.endAyah})';
                      }(),
                      style: TextStyle(
                        color: _dark
                            ? const Color(0xFF34D399)
                            : const Color(0xFF065F46),
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    onPressed: _tikrarRunning
                        ? null
                        : () {
                            final m = HafizProgramService.instance.todayMission;
                            setState(() {
                              _tikrarSurah = m.surah;
                              _tikrarStart = m.startAyah;
                              _tikrarEnd = m.endAyah;
                              _tikrarActiveAyah = m.startAyah;
                            });
                          },
                  ),
                ),
              ],

              // Tikrar 3×/5×/7× + Rabt + Chaining Madinah + Speed Ladder
              if (_practiceMode == 0) ...[
                const SizedBox(height: 14),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      Text(
                        _isId ? 'Ulang per Ayat:' : 'Repeat/Ayah:',
                        style: TextStyle(
                          color: _inkSub,
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(width: 8),
                      for (final r in const [3, 5, 7]) ...[
                        _buildRepeatPill(r),
                        const SizedBox(width: 6),
                      ],
                      const SizedBox(width: 4),
                      _buildRabtPill(),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _buildTechniqueTogglePill(
                      icon: Icons.link_rounded,
                      iconColor: _tikrarMadinahChain
                          ? Colors.white
                          : const Color(0xFF64748B),
                      label: _isId
                          ? 'Chaining Madinah 3×3'
                          : 'Madinah 3×3 Chain',
                      selected: _tikrarMadinahChain,
                      activeColor: const Color(0xFF0EA5E9),
                      onTap: _tikrarRunning
                          ? null
                          : () => setState(() {
                                _tikrarMadinahChain = !_tikrarMadinahChain;
                                if (_tikrarMadinahChain) _tikrarAutoRabt = true;
                              }),
                    ),
                    _buildTechniqueTogglePill(
                      icon: Icons.bolt_rounded,
                      iconColor: _tikrarSpeedLadder
                          ? const Color(0xFFFEF08A)
                          : const Color(0xFFF59E0B),
                      label: _isId
                          ? 'Tangga 0.8 → 1.25× (Hadr)'
                          : 'Speed Ladder 0.8 → 1.25×',
                      selected: _tikrarSpeedLadder,
                      activeColor: const Color(0xFF8B5CF6),
                      onTap: _tikrarRunning
                          ? null
                          : () => setState(
                                () => _tikrarSpeedLadder = !_tikrarSpeedLadder,
                              ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 14),

        // ── 2. Colorful Pro-Icon Practice Mode Selector (7 Hifz Methods) ──
        SizedBox(
          height: 92,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 2),
            children: [
              _practiceModeIconTile(
                index: 0,
                icon: Icons.repeat_rounded,
                label: _isId ? 'Tikrar &\n3×3' : 'Tikrar &\n3×3',
                gradStart: const Color(0xFF10B981),
                gradEnd: const Color(0xFF059669),
              ),
              const SizedBox(width: 8),
              _practiceModeIconTile(
                index: 1,
                icon: Icons.extension_rounded,
                label: _isId ? 'Isi Kata' : 'Cloze',
                gradStart: const Color(0xFF3B82F6),
                gradEnd: const Color(0xFF2563EB),
              ),
              const SizedBox(width: 8),
              _practiceModeIconTile(
                index: 2,
                icon: Icons.link_rounded,
                label: _isId ? 'Sambung\nAyat' : 'Verse\nLink',
                gradStart: const Color(0xFFA855F7),
                gradEnd: const Color(0xFF7C3AED),
              ),
              const SizedBox(width: 8),
              _practiceModeIconTile(
                index: 3,
                icon: Icons.plagiarism_rounded,
                label: _isId ? 'Mutasyabihat' : 'Similar',
                gradStart: const Color(0xFFFBBF24),
                gradEnd: const Color(0xFFD97706),
              ),
              const SizedBox(width: 8),
              _practiceModeIconTile(
                index: 4,
                icon: Icons.photo_camera_rounded,
                label: _isId ? 'Fotografi\nMushaf' : 'Mushaf\nPhoto',
                gradStart: const Color(0xFF38BDF8),
                gradEnd: const Color(0xFF0284C7),
              ),
              const SizedBox(width: 8),
              _practiceModeIconTile(
                index: 5,
                icon: Icons.menu_book_rounded,
                label: _isId ? 'Yadain' : 'Yadain',
                gradStart: const Color(0xFFF472B6),
                gradEnd: const Color(0xFFDB2777),
              ),
              const SizedBox(width: 8),
              _practiceModeIconTile(
                index: 6,
                icon: Icons.local_fire_department_rounded,
                label: _isId ? 'Titik\nRawan' : 'Weak\nSpots',
                gradStart: const Color(0xFFFB923C),
                gradEnd: const Color(0xFFEA580C),
                badgeCount: _srs.weakSpotCount,
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),

        // ── 3. Active Drill Body or Clean Tikrar Verse Stage Card ──
        if (_practiceMode == 1)
          HafizPracticeDrillsView(
            controller: widget.controller,
            surah: _tikrarSurah,
            startAyah: _tikrarStart,
            endAyah: _tikrarEnd,
            isRabtMode: false,
            forceDark: false,
            onDrillCompleted: () => _showSnack(
              _isId
                  ? '✅ Latihan Isi Kata selesai! Langkah 2 tercentang.'
                  : '✅ Fill-in-Blank complete! Step 2 marked done.',
            ),
          )
        else if (_practiceMode == 2)
          HafizPracticeDrillsView(
            controller: widget.controller,
            surah: _tikrarSurah,
            startAyah: _tikrarStart,
            endAyah: _tikrarEnd,
            isRabtMode: true,
            forceDark: false,
            onDrillCompleted: () => _showSnack(
              _isId
                  ? '✅ Latihan Sambung Awal–Akhir selesai! Langkah 2 tercentang.'
                  : '✅ Verse Transition drill complete! Step 2 marked done.',
            ),
          )
        else if (_practiceMode == 3)
          MutasyabihatDrillView(
            controller: widget.controller,
            surah: _tikrarSurah,
            startAyah: _tikrarStart,
            endAyah: _tikrarEnd,
            onDrillCompleted: () => _showSnack(
              _isId
                  ? '✅ Latihan Mutasyabihat selesai!'
                  : '✅ Mutasyabihat drill complete!',
            ),
          )
        else if (_practiceMode == 4)
          MushafPhotographyDrillView(
            controller: widget.controller,
            surah: _tikrarSurah,
            startAyah: _tikrarStart,
            onOpenBlurAtAyah: widget.onOpenBlurAtAyah,
          )
        else if (_practiceMode == 5)
          YadainMeaningRecallView(
            controller: widget.controller,
            surah: _tikrarSurah,
            startAyah: _tikrarStart,
            endAyah: _tikrarEnd,
            onOpenBlurAtAyah: widget.onOpenBlurAtAyah,
          )
        else if (_practiceMode == 6)
          WeakSpotClinicView(
            controller: widget.controller,
            onOpenBlurAtAyah: widget.onOpenBlurAtAyah,
          )
        else
          // Active Ayah Stage with Clean Mint Badge, Pill Visibility Switcher & Emerald CTA
          Container(
            padding: const EdgeInsets.fromLTRB(18, 16, 18, 20),
            decoration: BoxDecoration(
              color: _cardBg,
              borderRadius: BorderRadius.circular(24),
              border: Border.all(
                color: _tikrarInRabtPhase
                    ? const Color(0xFFF59E0B)
                    : (_dark
                        ? const Color(0xFF10B981).withValues(alpha: 0.40)
                        : const Color(0xFFA7F3D0)),
                width: 1.5,
              ),
              boxShadow: _dark
                  ? null
                  : [
                      BoxShadow(
                        color: const Color(0xFF10B981).withValues(alpha: 0.08),
                        blurRadius: 20,
                        offset: const Offset(0, 8),
                      ),
                    ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Top Row: Repetition Pill + 3-Segment Visibility Pill Switcher
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Flexible(
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 11, vertical: 6),
                        decoration: BoxDecoration(
                          color: (_tikrarInRabtPhase
                                  ? const Color(0xFFF59E0B)
                                  : const Color(0xFF10B981))
                              .withValues(alpha: _dark ? 0.20 : 0.11),
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(
                            color: (_tikrarInRabtPhase
                                    ? const Color(0xFFF59E0B)
                                    : const Color(0xFF10B981))
                                .withValues(alpha: _dark ? 0.40 : 0.28),
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              _tikrarInRabtPhase
                                  ? Icons.link_rounded
                                  : Icons.repeat_rounded,
                              size: 14.5,
                              color: _tikrarInRabtPhase
                                  ? (_dark
                                      ? const Color(0xFFFDE68A)
                                      : const Color(0xFFB45309))
                                  : (_dark
                                      ? const Color(0xFF34D399)
                                      : const Color(0xFF059669)),
                            ),
                            const SizedBox(width: 5),
                            Flexible(
                              child: Text(
                                _tikrarInRabtPhase
                                    ? (_isId
                                        ? 'RABT • Ayat $_tikrarActiveAyah'
                                        : 'RABT • Ayah $_tikrarActiveAyah')
                                    : (_isId
                                        ? 'Ayat $_tikrarActiveAyah • Ulang $_tikrarCurrentRep/$_tikrarRepeatTarget'
                                        : 'Ayah $_tikrarActiveAyah • Rep $_tikrarCurrentRep/$_tikrarRepeatTarget'),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: _tikrarInRabtPhase
                                      ? (_dark
                                          ? const Color(0xFFFDE68A)
                                          : const Color(0xFFB45309))
                                      : (_dark
                                          ? const Color(0xFF34D399)
                                          : const Color(0xFF047857)),
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    _buildVisibilityPillSwitcher(),
                  ],
                ),

                // Spacious Centered Arabic Verse Display
                ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 168),
                  child: Center(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 22),
                      child: Directionality(
                        textDirection: TextDirection.rtl,
                        child: Wrap(
                          alignment: WrapAlignment.center,
                          spacing: 8,
                          runSpacing: 12,
                          children: [
                            for (int i = 0; i < words.length; i++)
                              _buildMaskedWordChip(
                                words[i],
                                visible: _tikrarMask ==
                                        _TikrarMaskLevel.visible ||
                                    (_tikrarMask ==
                                            _TikrarMaskLevel.firstWordOnly &&
                                        i == 0) ||
                                    i < _tikrarHintWords,
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),

                // Full-Width Vibrant Emerald Pill CTA + Optional Hint Pill
                Row(
                  children: [
                    Expanded(
                      flex: 2,
                      child: Container(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(999),
                          boxShadow: [
                            BoxShadow(
                              color: (_tikrarRunning
                                      ? const Color(0xFFEF4444)
                                      : const Color(0xFF10B981))
                                  .withValues(alpha: 0.30),
                              blurRadius: 12,
                              offset: const Offset(0, 4),
                            ),
                          ],
                        ),
                        child: FilledButton.icon(
                          style: FilledButton.styleFrom(
                            backgroundColor: _tikrarRunning
                                ? const Color(0xFFEF4444)
                                : const Color(0xFF10B981),
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(vertical: 14),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(999),
                            ),
                          ),
                          onPressed: _startTikrarRunner,
                          icon: Icon(
                            _tikrarRunning
                                ? Icons.stop_rounded
                                : Icons.play_arrow_rounded,
                            size: 20,
                          ),
                          label: Text(
                            _tikrarRunning
                                ? (_isId ? 'Hentikan' : 'Stop')
                                : (_isId
                                    ? 'Mulai Tikrar & Rabt'
                                    : 'Start Tikrar & Rabt'),
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ),
                      ),
                    ),
                    if (_tikrarMask != _TikrarMaskLevel.visible) ...[
                      const SizedBox(width: 8),
                      Expanded(
                        child: OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            foregroundColor: _dark
                                ? const Color(0xFFFDE68A)
                                : const Color(0xFFB45309),
                            side: const BorderSide(color: Color(0xFFF59E0B)),
                            padding: const EdgeInsets.symmetric(vertical: 14),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(999),
                            ),
                          ),
                          onPressed: () {
                            setState(() {
                              if (_tikrarHintWords < words.length) {
                                _tikrarHintWords++;
                              }
                            });
                          },
                          icon: const Icon(Icons.lightbulb_outline_rounded,
                              size: 16),
                          label: Text(
                            _isId ? 'Intip +1' : 'Hint +1',
                            style: const TextStyle(
                                fontSize: 12, fontWeight: FontWeight.w800),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _buildRepeatPill(int repeatCount) {
    final sel = _tikrarRepeatTarget == repeatCount;
    return InkWell(
      borderRadius: BorderRadius.circular(999),
      onTap: _tikrarRunning
          ? null
          : () {
              HapticFeedback.selectionClick();
              setState(() => _tikrarRepeatTarget = repeatCount);
            },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: EdgeInsets.symmetric(
          horizontal: sel ? 13 : 13,
          vertical: 7,
        ),
        decoration: BoxDecoration(
          color: sel
              ? const Color(0xFF10B981)
              : (_dark ? _fieldBg : Colors.white),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: sel
                ? const Color(0xFF10B981)
                : (_dark ? Colors.white24 : const Color(0xFFCBD5E1)),
          ),
          boxShadow: sel
              ? [
                  BoxShadow(
                    color: const Color(0xFF10B981).withValues(alpha: 0.28),
                    blurRadius: 8,
                    offset: const Offset(0, 3),
                  ),
                ]
              : null,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (sel) ...[
              const Icon(Icons.check_rounded, size: 15, color: Colors.white),
              const SizedBox(width: 4),
            ],
            Text(
              '${repeatCount}×',
              style: TextStyle(
                color: sel ? Colors.white : _ink,
                fontSize: 12.5,
                fontWeight: FontWeight.w800,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildRabtPill() {
    final sel = _tikrarAutoRabt;
    return InkWell(
      borderRadius: BorderRadius.circular(999),
      onTap: _tikrarRunning
          ? null
          : () {
              HapticFeedback.selectionClick();
              setState(() => _tikrarAutoRabt = !_tikrarAutoRabt);
            },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 7),
        decoration: BoxDecoration(
          color: sel
              ? const Color(0xFFF59E0B)
              : (_dark ? _fieldBg : Colors.white),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: sel
                ? const Color(0xFFF59E0B)
                : const Color(0xFFF59E0B).withValues(alpha: 0.55),
          ),
          boxShadow: sel
              ? [
                  BoxShadow(
                    color: const Color(0xFFF59E0B).withValues(alpha: 0.30),
                    blurRadius: 8,
                    offset: const Offset(0, 3),
                  ),
                ]
              : null,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.repeat_rounded,
              size: 14.5,
              color: sel ? Colors.white : const Color(0xFFD97706),
            ),
            const SizedBox(width: 5),
            Text(
              'Rabt',
              style: TextStyle(
                color: sel ? Colors.white : const Color(0xFFD97706),
                fontSize: 12.5,
                fontWeight: FontWeight.w900,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTechniqueTogglePill({
    required IconData icon,
    required Color iconColor,
    required String label,
    required bool selected,
    required Color activeColor,
    required VoidCallback? onTap,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap == null
          ? null
          : () {
              HapticFeedback.selectionClick();
              onTap();
            },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7.5),
        decoration: BoxDecoration(
          color: selected
              ? activeColor
              : (_dark ? _fieldBg : const Color(0xFFF8FAFC)),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: selected
                ? activeColor
                : (_dark ? Colors.white12 : const Color(0xFFE2E8F0)),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 15, color: iconColor),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: selected ? Colors.white : _ink,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildVisibilityPillSwitcher() {
    final trackBg = _dark
        ? Colors.white.withValues(alpha: 0.08)
        : const Color(0xFFF1F5F9);
    final activeThumbBg = _dark ? const Color(0xFF1E293B) : Colors.white;
    const options = [
      (_TikrarMaskLevel.visible, Icons.visibility_outlined),
      (_TikrarMaskLevel.firstWordOnly, Icons.short_text_rounded),
      (_TikrarMaskLevel.hidden, Icons.visibility_off_outlined),
    ];

    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: trackBg,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: _dark ? Colors.white12 : const Color(0xFFE2E8F0),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final opt in options)
            GestureDetector(
              onTap: () {
                HapticFeedback.selectionClick();
                setState(() {
                  _tikrarMask = opt.$1;
                  _tikrarHintWords = 0;
                });
              },
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 160),
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: _tikrarMask == opt.$1
                      ? activeThumbBg
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(999),
                  boxShadow: _tikrarMask == opt.$1 && !_dark
                      ? [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.08),
                            blurRadius: 6,
                            offset: const Offset(0, 2),
                          ),
                        ]
                      : null,
                ),
                child: Icon(
                  opt.$2,
                  size: 16.5,
                  color: _tikrarMask == opt.$1
                      ? _ink
                      : (_dark
                          ? const Color(0xFF94A3B8)
                          : const Color(0xFF64748B)),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _practiceModeIconTile({
    required int index,
    required IconData icon,
    required String label,
    required Color gradStart,
    required Color gradEnd,
    int badgeCount = 0,
  }) {
    final sel = _practiceMode == index;
    return GestureDetector(
      onTap: () {
        HapticFeedback.selectionClick();
        if (_tikrarRunning) _stopTikrarRunner();
        setState(() => _practiceMode = index);
      },
      child: SizedBox(
        width: 68,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Stack(
              clipBehavior: Clip.none,
              children: [
                AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  width: 50,
                  height: 50,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [gradStart, gradEnd],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    borderRadius: BorderRadius.circular(15),
                    border: sel
                        ? Border.all(
                            color: _dark ? Colors.white : gradEnd,
                            width: 2.5,
                          )
                        : null,
                    boxShadow: [
                      BoxShadow(
                        color: gradStart.withValues(alpha: sel ? 0.42 : 0.22),
                        blurRadius: sel ? 12 : 6,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  alignment: Alignment.center,
                  child: Icon(icon, color: Colors.white, size: 24),
                ),
                if (badgeCount > 0)
                  Positioned(
                    top: -4,
                    right: -4,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 5, vertical: 1.5),
                      decoration: BoxDecoration(
                        color: const Color(0xFFEF4444),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(color: Colors.white, width: 1.5),
                      ),
                      child: Text(
                        '$badgeCount',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 9.5,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              label,
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: sel
                    ? (_dark ? gradStart : gradEnd)
                    : (_dark ? Colors.white70 : const Color(0xFF1E293B)),
                fontSize: 10.2,
                height: 1.15,
                fontWeight: sel ? FontWeight.w900 : FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMaskedWordChip(String word, {required bool visible}) {
    if (visible) {
      return Text(
        word,
        style: TextStyle(
          color: _ink,
          fontSize: 27,
          height: 1.6,
          fontFamily: 'HafsSmart',
        ),
      );
    }
    return Container(
      width: 46,
      height: 30,
      margin: const EdgeInsets.symmetric(vertical: 6),
      decoration: BoxDecoration(
        color: _dark
            ? Colors.white.withValues(alpha: 0.10)
            : const Color(0xFFE2E8F0),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: _dark ? Colors.white12 : const Color(0xFFCBD5E1),
        ),
      ),
    );
  }

  // ═══════════════════════════════════════════════════════════════
  // TAB 3: UJIAN TASMI' ACAK + RAPOR MUTQIN
  // ═══════════════════════════════════════════════════════════════
  Widget _buildTasmiExamTab() {
    if (_examSubMode == 0 && _examFinished && _examQuestions.isNotEmpty) {
      return _buildExamReport();
    }
    if (_examSubMode == 0 &&
        _examRunning &&
        _examIndex < _examQuestions.length) {
      return _buildActiveExamQuestion(_examQuestions[_examIndex]);
    }

    if (AppState.instance.isKidsMode) {
      return _buildKidsTasmiExamTab();
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 28),
      children: [
        // Sub-mode switcher: Random Continuation Exam vs MHQ Single-Sitting
        Row(
          children: [
            Expanded(
              child: ChoiceChip(
                label: Center(
                  child: Text(
                    _isId ? '🎯 Sambung Acak' : '🎯 Random Exam',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w800,
                      color: _examSubMode == 0 ? Colors.white : _ink,
                    ),
                  ),
                ),
                selected: _examSubMode == 0,
                selectedColor: const Color(0xFF10B981),
                backgroundColor: _cardBg,
                side: BorderSide(
                  color: _examSubMode == 0
                      ? const Color(0xFF10B981)
                      : _cardBorder,
                ),
                onSelected: (_) => setState(() => _examSubMode = 0),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: ChoiceChip(
                label: Center(
                  child: Text(
                    _isId ? '🏆 Tasmi\' MHQ (Skor 100)' : '🏆 MHQ Single-Sitting',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w800,
                      color: _examSubMode == 1 ? Colors.white : _ink,
                    ),
                  ),
                ),
                selected: _examSubMode == 1,
                selectedColor: const Color(0xFFF59E0B),
                backgroundColor: _cardBg,
                side: BorderSide(
                  color: _examSubMode == 1
                      ? const Color(0xFFF59E0B)
                      : _cardBorder,
                ),
                onSelected: (_) => setState(() => _examSubMode = 1),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (_examSubMode == 1)
          HafizMhqExamView(
            controller: widget.controller,
            initialJuz: _examJuz,
            initialSurah: _examCustomSurah,
          )
        else
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: _cardBg,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: const Color(0xFF10B981).withValues(alpha: 0.35),
            ),
            boxShadow: _cardShadow,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                _isId
                    ? '🎯 Ujian Tasmi\' Berjenjang (4 Tingkat)'
                    : '🎯 4-Tier Tasmi\' Memorization Exam',
                style: TextStyle(
                  color: _ink,
                  fontSize: 15.5,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                _isId
                    ? 'Pilih jenjang ujian: Misi Hari Ini, Sertifikasi 1 Juz (1–30), Muroja\'ah Hafalan Saya (prioritas ayat lemah), atau 1 Surat Penuh.'
                    : 'Choose exam tier: Today\'s Mission, 1-Juz Certification (1–30), My Memorized SRS (weakest first), or Single Surah.',
                style: TextStyle(color: _inkSub, fontSize: 12),
              ),
              const SizedBox(height: 14),
              Text(
                _isId ? 'Jenjang Ujian:' : 'Exam Tier:',
                style: TextStyle(
                    color: _inkMuted,
                    fontSize: 12,
                    fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  if (HafizProgramService.instance.isEnrolled)
                    ChoiceChip(
                      label: Text(
                        _isId ? '1. Misi Hari Ini' : '1. Today',
                        style: TextStyle(
                          color: _examScope == 'today_mission'
                              ? Colors.white
                              : _inkMuted,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      selected: _examScope == 'today_mission',
                      selectedColor: const Color(0xFF10B981),
                      backgroundColor: _fieldBg,
                      onSelected: (_) =>
                          setState(() => _examScope = 'today_mission'),
                    ),
                  ChoiceChip(
                    label: Text(
                      _isId
                          ? '2. Sertifikasi Juz $_examJuz'
                          : '2. Juz $_examJuz Exam',
                      style: TextStyle(
                        color: _examScope == 'juz_cert'
                            ? Colors.white
                            : _inkMuted,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    selected: _examScope == 'juz_cert',
                    selectedColor: const Color(0xFF10B981),
                    backgroundColor: _fieldBg,
                    onSelected: (_) => setState(() => _examScope = 'juz_cert'),
                  ),
                  ChoiceChip(
                    label: Text(
                      _isId
                          ? '3. Hafalan Saya (${_srs.units.length})'
                          : '3. My SRS (${_srs.units.length})',
                      style: TextStyle(
                        color: _examScope == 'my_hafalan'
                            ? Colors.white
                            : _inkMuted,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    selected: _examScope == 'my_hafalan',
                    selectedColor: const Color(0xFF10B981),
                    backgroundColor: _fieldBg,
                    onSelected: (_) =>
                        setState(() => _examScope = 'my_hafalan'),
                  ),
                  ChoiceChip(
                    label: Text(
                      _isId ? '4. 1 Surat Khusus' : '4. Single Surah',
                      style: TextStyle(
                        color: _examScope == 'custom_surah'
                            ? Colors.white
                            : _inkMuted,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    selected: _examScope == 'custom_surah',
                    selectedColor: const Color(0xFF10B981),
                    backgroundColor: _fieldBg,
                    onSelected: (_) =>
                        setState(() => _examScope = 'custom_surah'),
                  ),
                ],
              ),
              if (_examScope == 'juz_cert') ...[
                const SizedBox(height: 10),
                DropdownButtonFormField<int>(
                  initialValue: _examJuz,
                  dropdownColor: _cardBg,
                  style: TextStyle(color: _ink, fontSize: 13),
                  decoration: InputDecoration(
                    labelText: _isId ? 'Pilih Juz (1–30)' : 'Select Juz (1–30)',
                    labelStyle: TextStyle(color: _inkSub),
                    filled: true,
                    fillColor: _fieldBg,
                    isDense: true,
                    border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10)),
                  ),
                  items: List.generate(30, (i) {
                    final j = i + 1;
                    final info = QuranJuzCatalog.getJuz(j);
                    final rec = HafizProgramService.instance.juzExamRecord(j);
                    final badge = rec != null && rec.isPassed
                        ? ' ✅ (${rec.bestScore}%)'
                        : '';
                    return DropdownMenuItem(
                      value: j,
                      child: Text('Juz $j • ${info.nameLatin}$badge'),
                    );
                  }),
                  onChanged: (v) {
                    if (v != null) setState(() => _examJuz = v);
                  },
                ),
              ],
              if (_examScope == 'custom_surah') ...[
                const SizedBox(height: 10),
                DropdownButtonFormField<int>(
                  initialValue: _examCustomSurah,
                  dropdownColor: _cardBg,
                  style: TextStyle(color: _ink, fontSize: 13),
                  decoration: InputDecoration(
                    filled: true,
                    fillColor: _fieldBg,
                    isDense: true,
                    border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10)),
                  ),
                  items: List.generate(114, (i) {
                    final s = i + 1;
                    return DropdownMenuItem(
                      value: s,
                      child: Text('$s. ${_surahLatin(s)}'),
                    );
                  }),
                  onChanged: (v) {
                    if (v != null) setState(() => _examCustomSurah = v);
                  },
                ),
              ],
              const SizedBox(height: 12),
              Row(
                children: [
                  Text(
                    _isId ? 'Jumlah Soal:' : 'Questions:',
                    style: TextStyle(
                        color: _inkMuted,
                        fontSize: 12,
                        fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(width: 10),
                  for (final n in const [3, 5, 7, 10])
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: ChoiceChip(
                        label: Text(
                          '$n',
                          style: TextStyle(
                            color: _examCount == n ? Colors.white : _inkMuted,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        selected: _examCount == n,
                        selectedColor: const Color(0xFFF59E0B),
                        backgroundColor: _fieldBg,
                        onSelected: (_) => setState(() => _examCount = n),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 16),
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFF10B981),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12)),
                ),
                onPressed: _startTasmiExam,
                icon: const Icon(Icons.play_arrow_rounded),
                label: Text(
                  _examScope == 'juz_cert'
                      ? (_isId
                          ? 'Mulai Ujian Sertifikasi Juz $_examJuz'
                          : 'Start Juz $_examJuz Exam')
                      : (_isId ? 'Mulai Ujian Tasmi\'' : 'Start Tasmi\' Exam'),
                  style: const TextStyle(
                      fontSize: 14, fontWeight: FontWeight.w900),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  /// Toybox Glossy Kids Mode Stage 5 • Ujian & Tasmi' MHQ (Mockup 5).
  Widget _buildKidsTasmiExamTab() {
    return ListView(
      key: const ValueKey('kids_stage5_exam_list'),
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 24),
      children: [
        Align(
          alignment: Alignment.centerRight,
          child: KidsTopStatsRow(isId: _isId),
        ),
        const SizedBox(height: 10),
        // Sub-mode 3D Candy Switcher (`🎯 Sambung Acak` | `🏆 Tasmi' MHQ`)
        Row(
          children: [
            Expanded(
              child: Kids3DButton(
                palette: _examSubMode == 0
                    ? KidsToyboxTheme.green
                    : KidsToyboxTheme.white,
                borderRadius: 16,
                depth: 3.5,
                showSparkle: _examSubMode == 0,
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                onTap: () => setState(() => _examSubMode = 0),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Flexible(
                      child: Text(
                        _isId ? '🎯 Sambung Acak' : '🎯 Random Exam',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w900,
                          color: _examSubMode == 0
                              ? Colors.white
                              : KidsToyboxTheme.inkDark,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Kids3DButton(
                palette: _examSubMode == 1
                    ? KidsToyboxTheme.gold
                    : KidsToyboxTheme.white,
                borderRadius: 16,
                depth: 3.5,
                showSparkle: _examSubMode == 1,
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                onTap: () => setState(() => _examSubMode = 1),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Flexible(
                      child: Text(
                        _isId
                            ? '🏆 Tasmi\' MHQ (Skor 100)'
                            : '🏆 MHQ Single-Sitting',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11.8,
                          fontWeight: FontWeight.w900,
                          color: _examSubMode == 1
                              ? const Color(0xFF78350F)
                              : KidsToyboxTheme.inkDark,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (_examSubMode == 1)
          HafizMhqExamView(
            controller: widget.controller,
            initialJuz: _examJuz,
            initialSurah: _examCustomSurah,
          )
        else
          KidsDashedCard(
            key: const ValueKey('kids_stage5_exam_card'),
            backgroundColor: KidsToyboxTheme.parchment,
            borderColor: const Color(0xFF2DD4BF),
            outerBorderColor: const Color(0xFF5EEAD4),
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _isId
                                ? '🎯 Ujian Tasmi\' Berjenjang (4 Tingkat)'
                                : '🎯 4-Tier Tasmi\' Exam',
                            style: const TextStyle(
                              color: KidsToyboxTheme.inkDark,
                              fontSize: 16,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                          const SizedBox(height: 5),
                          Text(
                            _isId
                                ? 'Pilih jenjang ujian seru: Misi Hari Ini, Sertifikasi 1 Juz, Muroja\'ah Hafalan Saya, atau 1 Surat Penuh!'
                                : 'Pick your fun challenge: Today\'s Mission, 1-Juz Certification, My SRS, or Single Surah!',
                            style: const TextStyle(
                              color: KidsToyboxTheme.inkMuted,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    const KidsMascot(
                      type: KidsMascotType.hufiExplorer,
                      mood: KidsMascotMood.happy,
                      size: 62,
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Text(
                  _isId ? 'Jenjang Ujian:' : 'Exam Tier:',
                  style: const TextStyle(
                    color: KidsToyboxTheme.inkDark,
                    fontSize: 12.2,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    if (HafizProgramService.instance.isEnrolled)
                      _kidsExamTierBtn(
                        'today_mission',
                        _isId ? '1. Misi Hari Ini' : '1. Today',
                      ),
                    _kidsExamTierBtn(
                      'juz_cert',
                      _isId
                          ? '2. Sertifikasi Juz $_examJuz'
                          : '2. Juz $_examJuz Exam',
                    ),
                    _kidsExamTierBtn(
                      'my_hafalan',
                      _isId
                          ? '3. Hafalan Saya (${_srs.units.length})'
                          : '3. My SRS (${_srs.units.length})',
                    ),
                    _kidsExamTierBtn(
                      'custom_surah',
                      _isId ? '4. 1 Surat Khusus' : '4. Single Surah',
                    ),
                  ],
                ),
                if (_examScope == 'juz_cert') ...[
                  const SizedBox(height: 12),
                  DropdownButtonFormField<int>(
                    isExpanded: true,
                    initialValue: _examJuz,
                    dropdownColor: Colors.white,
                    style: const TextStyle(
                      color: KidsToyboxTheme.inkDark,
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                    ),
                    decoration: InputDecoration(
                      labelText:
                          _isId ? 'Pilih Juz (1–30)' : 'Select Juz (1–30)',
                      filled: true,
                      fillColor: Colors.white,
                      isDense: true,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    items: List.generate(30, (i) {
                      final j = i + 1;
                      final info = QuranJuzCatalog.getJuz(j);
                      final rec =
                          HafizProgramService.instance.juzExamRecord(j);
                      final badge = rec != null && rec.isPassed
                          ? ' ✅ (${rec.bestScore}%)'
                          : '';
                      return DropdownMenuItem(
                        value: j,
                        child: Text('Juz $j • ${info.nameLatin}$badge'),
                      );
                    }),
                    onChanged: (v) {
                      if (v != null) setState(() => _examJuz = v);
                    },
                  ),
                ],
                if (_examScope == 'custom_surah') ...[
                  const SizedBox(height: 12),
                  DropdownButtonFormField<int>(
                    isExpanded: true,
                    initialValue: _examCustomSurah,
                    dropdownColor: Colors.white,
                    style: const TextStyle(
                      color: KidsToyboxTheme.inkDark,
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                    ),
                    decoration: InputDecoration(
                      filled: true,
                      fillColor: Colors.white,
                      isDense: true,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    items: List.generate(114, (i) {
                      final s = i + 1;
                      return DropdownMenuItem(
                        value: s,
                        child: Text('$s. ${_surahLatin(s)}'),
                      );
                    }),
                    onChanged: (v) {
                      if (v != null) setState(() => _examCustomSurah = v);
                    },
                  ),
                ],
                const SizedBox(height: 14),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      _isId ? 'Jumlah Soal:' : 'Questions:',
                      style: const TextStyle(
                        color: KidsToyboxTheme.inkDark,
                        fontSize: 12.2,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    for (final n in const [3, 5, 7, 10])
                      Kids3DButton(
                        palette: _examCount == n
                            ? KidsToyboxTheme.gold
                            : KidsToyboxTheme.white,
                        borderRadius: 12,
                        depth: 2.5,
                        showSparkle: _examCount == n,
                        padding: const EdgeInsets.symmetric(
                            horizontal: 13, vertical: 7),
                        onTap: () => setState(() => _examCount = n),
                        child: Text(
                          _examCount == n ? '$n ★' : '$n',
                          style: TextStyle(
                            color: _examCount == n
                                ? const Color(0xFF78350F)
                                : KidsToyboxTheme.inkDark,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 16),
                Kids3DButton(
                  key: const ValueKey('kids_start_tasmi_exam_btn'),
                  palette: KidsToyboxTheme.green,
                  borderRadius: 18,
                  depth: 4,
                  showSparkle: true,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  onTap: _startTasmiExam,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Icon(Icons.play_arrow_rounded,
                          color: Colors.white, size: 22),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          _examScope == 'juz_cert'
                              ? (_isId
                                  ? 'Mulai Ujian Sertifikasi Juz $_examJuz'
                                  : 'Start Juz $_examJuz Exam')
                              : (_isId
                                  ? 'Mulai Ujian Tasmi\''
                                  : 'Start Tasmi\' Exam'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 14,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _kidsExamTierBtn(String scope, String label) {
    final active = _examScope == scope;
    return Kids3DButton(
      palette: active ? KidsToyboxTheme.green : KidsToyboxTheme.white,
      borderRadius: 14,
      depth: 2.5,
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
      onTap: () => setState(() => _examScope = scope),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (active) ...[
            const Icon(Icons.check_rounded, size: 14, color: Colors.white),
            const SizedBox(width: 4),
          ],
          Text(
            label,
            style: TextStyle(
              color: active ? Colors.white : KidsToyboxTheme.inkDark,
              fontSize: 11.8,
              fontWeight: FontWeight.w900,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildActiveExamQuestion(_TasmiQuestion q) {
    final surahLatin = _surahLatin(q.surah);
    final promptWords = _getVerseWords(q.surah, q.promptAyah);
    final allTargetWords = <String>[
      for (final a in q.targetAyahs) ..._getVerseWords(q.surah, a),
    ];

    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 28),
      children: [
        Row(
          children: [
            Text(
              '${_isId ? "Soal" : "Question"} ${_examIndex + 1} / ${_examQuestions.length}',
              style: const TextStyle(
                color: Color(0xFF059669),
                fontSize: 13,
                fontWeight: FontWeight.w900,
              ),
            ),
            const Spacer(),
            TextButton.icon(
              onPressed: () {
                unawaited(_audio.play(
                  surah: q.surah,
                  ayah: q.promptAyah,
                  continuous: false,
                ));
              },
              icon: const Icon(Icons.volume_up_rounded,
                  color: Color(0xFFD97706), size: 18),
              label: Text(
                _isId ? 'Putar Ulang Pancingan' : 'Replay Prompt',
                style: TextStyle(
                    color: _dark
                        ? const Color(0xFFFDE68A)
                        : const Color(0xFFB45309),
                    fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        // Prompt Ayah Card
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: _dark ? const Color(0xFF0E2920) : const Color(0xFFECFDF5),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
                color: const Color(0xFF10B981).withValues(alpha: 0.45)),
            boxShadow: _cardShadow,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                '${_isId ? "Ayat Pancingan" : "Prompt Ayah"} • $surahLatin : ${q.promptAyah}',
                style: TextStyle(
                    color: _dark
                        ? const Color(0xFF34D399)
                        : const Color(0xFF047857),
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 10),
              Directionality(
                textDirection: TextDirection.rtl,
                child: Text(
                  promptWords.join(' '),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: _ink,
                    fontSize: 25,
                    height: 1.65,
                    fontFamily: 'HafsSmart',
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        // Continuation Area (Hidden until user checks or taps Hint)
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: _cardBg,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: _cardBorder),
            boxShadow: _cardShadow,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                _isId
                    ? 'Sambungkan Ayat ${q.targetAyahs.first}–${q.targetAyahs.last} dengan suara Anda:'
                    : 'Recite continuation Ayahs ${q.targetAyahs.first}–${q.targetAyahs.last}:',
                style: TextStyle(
                    color: _inkSub,
                    fontSize: 12,
                    fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 12),
              Directionality(
                textDirection: TextDirection.rtl,
                child: Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 7,
                  runSpacing: 8,
                  children: [
                    for (int i = 0; i < allTargetWords.length; i++)
                      _buildMaskedWordChip(
                        allTargetWords[i],
                        visible: _examAnswerRevealed || i < _examHintWords,
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              if (!_examAnswerRevealed)
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: _dark
                              ? const Color(0xFFFDE68A)
                              : const Color(0xFFB45309),
                          side: const BorderSide(color: Color(0xFFF59E0B)),
                          padding: const EdgeInsets.symmetric(vertical: 12),
                        ),
                        onPressed: () {
                          setState(() {
                            if (_examHintWords < allTargetWords.length) {
                              _examHintWords++;
                            }
                          });
                        },
                        icon: const Icon(Icons.lightbulb_outline_rounded,
                            size: 16),
                        label: Text(_isId ? 'Intip +1 Kata' : 'Hint +1 Word'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: const Color(0xFF0EA5E9),
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 12),
                        ),
                        onPressed: () =>
                            setState(() => _examAnswerRevealed = true),
                        icon: const Icon(Icons.visibility_rounded, size: 16),
                        label: Text(
                          _isId ? 'Cek Jawaban' : 'Reveal Answer',
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                      ),
                    ),
                  ],
                )
              else
                Row(
                  children: [
                    Expanded(
                      child: FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: const Color(0xFF10B981),
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 12),
                        ),
                        onPressed: () => _gradeCurrentExamQuestion(100),
                        child: Text(_isId ? '✓ Lancar' : '✓ Fluent',
                            style:
                                const TextStyle(fontWeight: FontWeight.w800)),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: const Color(0xFFF59E0B),
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 12),
                        ),
                        onPressed: () => _gradeCurrentExamQuestion(70),
                        child: Text(_isId ? '~ Ragu' : '~ Hesitant',
                            style:
                                const TextStyle(fontWeight: FontWeight.w800)),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: const Color(0xFFEF4444),
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 12),
                        ),
                        onPressed: () => _gradeCurrentExamQuestion(30),
                        child: Text(_isId ? '✗ Lupa' : '✗ Forgot',
                            style:
                                const TextStyle(fontWeight: FontWeight.w800)),
                      ),
                    ),
                  ],
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildExamReport() {
    final totalScore = _examQuestions.fold<int>(
        0, (sum, q) => sum + (q.score ?? 0));
    final avg = (totalScore / _examQuestions.length).round();
    final weak = _examQuestions.where((q) => (q.score ?? 0) < 90).toList();
    final grade = avg >= 90
        ? 'Mumtaz (Mutqin)'
        : (avg >= 75
            ? 'Jayyid Jiddan'
            : (_isId ? 'Perlu Muroja\'ah' : 'Needs Review'));
    final gradeColor = _strengthColor(avg);

    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 28),
      children: [
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: _dark
                  ? const [Color(0xFF0E2920), Color(0xFF0A1713)]
                  : const [Color(0xFFECFDF5), Color(0xFFE0F2FE)],
            ),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: gradeColor.withValues(alpha: 0.55)),
            boxShadow: _cardShadow,
          ),
          child: Column(
            children: [
              Text(
                _isId ? 'RAPOR MUTQIN TASMI\'' : 'TASMI\' MUTQIN REPORT',
                style: TextStyle(
                  color: _inkSub,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1.2,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                '$avg%',
                style: TextStyle(
                  color: gradeColor,
                  fontSize: 44,
                  fontWeight: FontWeight.w900,
                ),
              ),
              Text(
                grade,
                style: TextStyle(
                  color: _ink,
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                ),
              ),
              if (_examPostFeedback != null) ...[
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: gradeColor.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(11),
                  ),
                  child: Text(
                    _examPostFeedback!,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: _ink,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
        if (_examScope == 'juz_cert') ...[
          const SizedBox(height: 10),
          FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFF10B981),
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(vertical: 12),
            ),
            onPressed: () async {
              final text = HafizProgramService.instance
                  .buildJuzExamCertificateText(
                juz: _examJuz,
                scorePercent: avg,
                isId: _isId,
              );
              try {
                await SharePlus.instance.share(
                  ShareParams(
                    text: text,
                    subject: _isId
                        ? 'Syahadah Ujian Juz $_examJuz Mi-Qro'
                        : 'Mi-Qro Juz $_examJuz Exam Certificate',
                  ),
                );
              } catch (_) {
                await Clipboard.setData(ClipboardData(text: text));
                _showSnack(_isId
                    ? '📋 Syahadah Ujian Juz $_examJuz disalin!'
                    : '📋 Juz $_examJuz certificate copied!');
              }
            },
            icon: const Icon(Icons.workspace_premium_rounded, size: 18),
            label: Text(
              _isId
                  ? 'Bagikan Syahadah Juz $_examJuz ke Ustadz / WA'
                  : 'Share Juz $_examJuz Report',
              style: const TextStyle(fontWeight: FontWeight.w900),
            ),
          ),
        ],
        const SizedBox(height: 14),
        if (weak.isNotEmpty) ...[
          Text(
            _isId
                ? 'Ayat yang Masih Ragu / Perlu Diulang (${weak.length}):'
                : 'Ayahs to Strengthen (${weak.length}):',
            style: TextStyle(
                color: _dark
                    ? const Color(0xFFFDE68A)
                    : const Color(0xFFB45309),
                fontSize: 12.5,
                fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 8),
          for (final q in weak)
            Container(
              margin: const EdgeInsets.only(bottom: 6),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: _cardBg,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                    color: const Color(0xFFF59E0B).withValues(alpha: 0.40)),
                boxShadow: _cardShadow,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '${_surahLatin(q.surah)} • Ayat ${q.targetAyahs.first}–${q.targetAyahs.last}',
                      style: TextStyle(
                          color: _ink,
                          fontSize: 13,
                          fontWeight: FontWeight.w700),
                    ),
                  ),
                  TextButton(
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      minimumSize: Size.zero,
                    ),
                    onPressed: () {
                      setState(() {
                        _tikrarSurah = q.surah;
                        _tikrarStart = q.targetAyahs.first;
                        _tikrarEnd = q.targetAyahs.last;
                        _tikrarActiveAyah = q.targetAyahs.first;
                        _practiceMode = 0;
                      });
                      _openStage(HafizStudioScreen.tabPractice);
                    },
                    child: Text(
                      _isId ? 'Latih' : 'Drill',
                      style: const TextStyle(
                        color: Color(0xFF0284C7),
                        fontSize: 11.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  Text(
                    '${q.score ?? 0}%',
                    style: TextStyle(
                      color: _strengthColor(q.score ?? 0),
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 10),
          FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFFF59E0B),
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(vertical: 12),
            ),
            onPressed: () async {
              for (final q in weak) {
                await _srs.queueWeakAyahForTomorrow(
                    q.surah, q.targetAyahs.first);
              }
              _showSnack(_isId
                  ? '✅ ${weak.length} ayat ragu dimasukkan ke Jadwal Muroja\'ah!'
                  : '✅ Queued ${weak.length} ayahs into Muroja\'ah schedule!');
              _openStage(HafizStudioScreen.tabSrs);
            },
            icon: const Icon(Icons.event_repeat_rounded, size: 18),
            label: Text(
              _isId
                  ? 'Masukkan ke Jadwal Muroja\'ah'
                  : 'Add Weak Ayahs to Schedule',
              style: const TextStyle(fontWeight: FontWeight.w900),
            ),
          ),
          const SizedBox(height: 10),
        ],
        OutlinedButton.icon(
          style: OutlinedButton.styleFrom(
            foregroundColor: _ink,
            side: BorderSide(color: _cardBorder),
            padding: const EdgeInsets.symmetric(vertical: 12),
          ),
          onPressed: () => setState(() {
            _examFinished = false;
            _examRunning = false;
            _examPostFeedback = null;
          }),
          icon: const Icon(Icons.refresh_rounded, size: 18),
          label: Text(_isId ? 'Ujian Baru' : 'New Exam'),
        ),
      ],
    );
  }
}
