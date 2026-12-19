import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../audio/quran_audio_service.dart';
import '../core/app_state.dart';
import '../core/hafiz_srs_service.dart';
import '../core/highlighting_controller.dart';
import 'kitabah_canvas_screen.dart';
import 'widgets/hafiz_adaptive_program_tab.dart';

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
  final HighlightingController controller;
  final Future<void> Function(int surah, int ayah)? onOpenBlurAtAyah;

  const HafizStudioScreen({
    super.key,
    required this.controller,
    this.onOpenBlurAtAyah,
  });

  static Future<void> show(
    BuildContext context, {
    required HighlightingController controller,
    Future<void> Function(int surah, int ayah)? onOpenBlurAtAyah,
  }) {
    return Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => HafizStudioScreen(
          controller: controller,
          onOpenBlurAtAyah: onOpenBlurAtAyah,
        ),
      ),
    );
  }

  @override
  State<HafizStudioScreen> createState() => _HafizStudioScreenState();
}

class _HafizStudioScreenState extends State<HafizStudioScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;
  final HafizSrsService _srs = HafizSrsService.instance;
  final QuranAudioService _audio = QuranAudioService.instance;

  // ── Tab 2: Tikrar & Rabt state ──
  int _tikrarSurah = 67; // Default Al-Mulk
  int _tikrarStart = 1;
  int _tikrarEnd = 5;
  int _tikrarRepeatTarget = 3;
  bool _tikrarAutoRabt = true;
  bool _tikrarRunning = false;
  int _tikrarSessionId = 0;
  int _tikrarActiveAyah = 1;
  int _tikrarCurrentRep = 0;
  bool _tikrarInRabtPhase = false;
  _TikrarMaskLevel _tikrarMask = _TikrarMaskLevel.visible;
  int _tikrarHintWords = 0;

  // ── Tab 3: Ujian Tasmi' state ──
  String _examScope = 'juz30'; // 'my_hafalan' | 'juz30' | 'custom_surah'
  int _examCustomSurah = 67;
  int _examCount = 5;
  List<_TasmiQuestion> _examQuestions = [];
  int _examIndex = 0;
  bool _examRunning = false;
  bool _examFinished = false;
  bool _examAnswerRevealed = false;
  int _examHintWords = 0;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 4, vsync: this);
    final app = AppState.instance;
    if (QuranMetadata.isValidSurah(app.lastSurah)) {
      _tikrarSurah = app.lastSurah;
      final maxA = QuranMetadata.getAyahCount(_tikrarSurah).clamp(1, 286);
      _tikrarStart = app.lastAyah.clamp(1, maxA);
      _tikrarEnd = (_tikrarStart + 3).clamp(_tikrarStart, maxA);
      _tikrarActiveAyah = _tikrarStart;
      _examCustomSurah = _tikrarSurah;
    }
    unawaited(_srs.ensureLoaded());
  }

  @override
  void dispose() {
    _tikrarSessionId++;
    if (_tikrarRunning) {
      unawaited(_audio.stop());
    }
    _tabController.dispose();
    super.dispose();
  }

  bool get _isId => AppState.instance.isIndonesian;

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
      for (int a = _tikrarStart; a <= _tikrarEnd; a++) {
        if (_tikrarSessionId != sessionId) return;
        for (int rep = 1; rep <= _tikrarRepeatTarget; rep++) {
          if (_tikrarSessionId != sessionId) return;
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

        // Rabt phase: bind ayah _tikrarStart..a together so transitions stick!
        if (_tikrarAutoRabt && a > _tikrarStart) {
          for (int r = _tikrarStart; r <= a; r++) {
            if (_tikrarSessionId != sessionId) return;
            if (mounted) {
              setState(() {
                _tikrarInRabtPhase = true;
                _tikrarActiveAyah = r;
                _tikrarCurrentRep = 1;
                _tikrarMask = _TikrarMaskLevel.firstWordOnly;
                _tikrarHintWords = 0;
              });
            }
            await _playSingleAyahAndWait(_tikrarSurah, r, sessionId);
          }
        }
      }

      if (_tikrarSessionId == sessionId && mounted) {
        setState(() {
          _tikrarRunning = false;
          _tikrarInRabtPhase = false;
          _tikrarMask = _TikrarMaskLevel.hidden;
          _tikrarHintWords = 0;
        });
        _showSnack(_isId
            ? '✨ Sesi Tikrar & Rabt selesai! Sekarang coba uji hafalan tanpa melihat.'
            : '✨ Tikrar & Rabt complete! Now try reciting from memory.');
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

  void _startTasmiExam() {
    final rng = math.Random();
    final List<int> candidateSurahs = [];

    if (_examScope == 'my_hafalan' && _srs.units.isNotEmpty) {
      for (final u in _srs.units) {
        if (!candidateSurahs.contains(u.surah)) {
          candidateSurahs.add(u.surah);
        }
      }
    } else if (_examScope == 'custom_surah') {
      candidateSurahs.add(_examCustomSurah);
    } else {
      // Juz 30 (An-Naba' 78 .. An-Nas 114)
      for (int s = 78; s <= 114; s++) {
        candidateSurahs.add(s);
      }
    }

    final questions = <_TasmiQuestion>[];
    final usedKeys = <String>{};
    int guard = 0;

    while (questions.length < _examCount && guard < 120) {
      guard++;
      final surah = candidateSurahs[rng.nextInt(candidateSurahs.length)];
      final totalAyahs = QuranMetadata.getAyahCount(surah);
      if (totalAyahs < 3) continue;
      final promptAyah = 1 + rng.nextInt(math.max(1, totalAyahs - 2));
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
          ? 'Tambahkan hafalan terlebih dahulu atau pilih Juz 30.'
          : 'Add memorized units first or select Juz 30.');
      return;
    }

    setState(() {
      _examQuestions = questions;
      _examIndex = 0;
      _examRunning = true;
      _examFinished = false;
      _examAnswerRevealed = false;
      _examHintWords = 0;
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
      setState(() {
        _examRunning = false;
        _examFinished = true;
      });
    }
  }

  Future<void> _showAddUnitDialog() async {
    int selectedSurah = _tikrarSurah;
    int startA = 1;
    int endA = math.min(10, QuranMetadata.getAyahCount(selectedSurah));

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF0E1B16),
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
                  style: const TextStyle(
                    color: Colors.white,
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
                          size: 16, color: Color(0xFF10B981)),
                      label: Text(_isId ? '+ Juz 30 Pendek' : '+ Short Juz 30'),
                      backgroundColor: const Color(0xFF13261F),
                      labelStyle: const TextStyle(
                          color: Colors.white,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700),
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
                          size: 16, color: Color(0xFFF59E0B)),
                      label: Text(_isId
                          ? '+ Surat Pilihan (Mulk/Yasin/Kahfi)'
                          : '+ Selected Surahs'),
                      backgroundColor: const Color(0xFF13261F),
                      labelStyle: const TextStyle(
                          color: Colors.white,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700),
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
                const Divider(color: Colors.white12, height: 24),
                Text(
                  _isId ? 'Atau Pilih Surat & Rentang Ayat:' : 'Or Custom Surah & Ayahs:',
                  style: const TextStyle(
                      color: Color(0xFF94A3B8),
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 8),
                DropdownButtonFormField<int>(
                  initialValue: selectedSurah,
                  dropdownColor: const Color(0xFF13261F),
                  style: const TextStyle(color: Colors.white, fontSize: 13),
                  decoration: InputDecoration(
                    filled: true,
                    fillColor: const Color(0xFF13261F),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: const BorderSide(color: Color(0xFF234136)),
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
                        dropdownColor: const Color(0xFF13261F),
                        style: const TextStyle(color: Colors.white, fontSize: 13),
                        decoration: InputDecoration(
                          labelText: _isId ? 'Dari Ayat' : 'From Ayah',
                          labelStyle: const TextStyle(color: Color(0xFF94A3B8)),
                          filled: true,
                          fillColor: const Color(0xFF13261F),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        items: List.generate(maxA, (i) => i + 1)
                            .map((a) => DropdownMenuItem(value: a, child: Text('Ayat $a')))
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
                        dropdownColor: const Color(0xFF13261F),
                        style: const TextStyle(color: Colors.white, fontSize: 13),
                        decoration: InputDecoration(
                          labelText: _isId ? 'Sampai Ayat' : 'To Ayah',
                          labelStyle: const TextStyle(color: Color(0xFF94A3B8)),
                          filled: true,
                          fillColor: const Color(0xFF13261F),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        items: List.generate(maxA - startA + 1, (i) => startA + i)
                            .map((a) => DropdownMenuItem(value: a, child: Text('Ayat $a')))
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
      backgroundColor: const Color(0xFF0E1B16),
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
              style: const TextStyle(
                color: Colors.white,
                fontSize: 15,
                fontWeight: FontWeight.w900,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              _isId
                  ? 'Jadwal muroja\'ah otomatis menyesuaikan kelancaran bacaan Anda.'
                  : 'Next review date adapts automatically to your fluency.',
              style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 12),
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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF07130F),
      appBar: AppBar(
        backgroundColor: const Color(0xFF0B1C16),
        foregroundColor: Colors.white,
        elevation: 0,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              _isId ? 'Hafiz Studio (30 Juz)' : 'Hafiz Studio (30 Juz)',
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w900),
            ),
            Text(
              _isId
                  ? 'Sabaq–Sabqi–Manzil • Tikrar & Rabt • Ujian Tasmi\''
                  : 'Sabaq–Sabqi–Manzil • Tikrar & Rabt • Tasmi\' Exam',
              style: const TextStyle(fontSize: 10.5, color: Color(0xFF94A3B8)),
            ),
          ],
        ),
        actions: [
          TextButton.icon(
            onPressed: () {
              unawaited(KitabahCanvasScreen.show(
                context,
                controller: widget.controller,
                initialSurah: _tikrarSurah,
                initialAyah: _tikrarStart,
              ));
            },
            icon: const Icon(Icons.draw_rounded,
                color: Color(0xFFFDE68A), size: 18),
            label: Text(
              _isId ? 'Tulis' : 'Write',
              style: const TextStyle(
                color: Color(0xFFFDE68A),
                fontSize: 12,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          IconButton(
            tooltip: _isId ? 'Tambah Hafalan' : 'Add Target',
            onPressed: _showAddUnitDialog,
            icon: const Icon(Icons.add_circle_rounded,
                color: Color(0xFF10B981), size: 24),
          ),
        ],
        bottom: TabBar(
          controller: _tabController,
          isScrollable: true,
          tabAlignment: TabAlignment.center,
          indicatorColor: const Color(0xFF10B981),
          labelColor: const Color(0xFF34D399),
          unselectedLabelColor: const Color(0xFF94A3B8),
          labelStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800),
          tabs: [
            Tab(text: _isId ? '🧭 Program' : '🧭 Program'),
            Tab(text: _isId ? '📅 3-Track SRS' : '📅 3-Track SRS'),
            Tab(text: _isId ? '🔁 Tikrar & Rabt' : '🔁 Tikrar & Rabt'),
            Tab(text: _isId ? '🎯 Ujian Tasmi\'' : '🎯 Tasmi\' Exam'),
          ],
        ),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: TabBarView(
            controller: _tabController,
            children: [
              HafizAdaptiveProgramTab(
                controller: widget.controller,
                onOpenBlurAtAyah: widget.onOpenBlurAtAyah,
                onJumpToSrsTab: () => _tabController.animateTo(1),
                onStartTikrarBlock: (surah, startAyah, endAyah) {
                  setState(() {
                    _tikrarSurah = surah;
                    _tikrarStart = startAyah;
                    _tikrarEnd = endAyah;
                    _tikrarActiveAyah = startAyah;
                  });
                  _tabController.animateTo(2);
                },
              ),
              _buildSrsTab(),
              _buildTikrarTab(),
              _buildTasmiExamTab(),
            ],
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
                gradient: const LinearGradient(
                  colors: [Color(0xFF0E2920), Color(0xFF0A1D17)],
                ),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: const Color(0xFF10B981).withValues(alpha: 0.35),
                ),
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
                    color: const Color(0xFF38BDF8),
                  ),
                  const SizedBox(width: 8),
                  _metricPill(
                    label: _isId ? 'Streak' : 'Streak',
                    value: '${_srs.streakDays}🔥',
                    color: const Color(0xFFF59E0B),
                  ),
                  const SizedBox(width: 8),
                  _metricPill(
                    label: _isId ? 'Hari Ini' : 'Today',
                    value: '${_srs.todayReviews}',
                    color: const Color(0xFFA78BFA),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),

            if (_srs.units.isEmpty) ...[
              Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: const Color(0xFF0E1F19),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: Colors.white12),
                ),
                child: Column(
                  children: [
                    const Icon(Icons.auto_stories_rounded,
                        color: Color(0xFF10B981), size: 36),
                    const SizedBox(height: 10),
                    Text(
                      _isId
                          ? 'Mulai Jadwal Hafalan 3-Track (Sabaq – Sabqi – Manzil)'
                          : 'Start Your 3-Track Memorization Schedule',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 14.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      _isId
                          ? 'Pilih paket cepat di bawah atau tambahkan surat/ayat target Anda. MI-QRO otomatis mengatur jadwal muroja\'ah harian.'
                          : 'Pick a quick pack below or add custom ayahs. MI-QRO schedules your daily reviews automatically.',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                          color: Color(0xFF94A3B8), fontSize: 12),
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
                            foregroundColor: const Color(0xFFF59E0B),
                            side: const BorderSide(color: Color(0xFFF59E0B)),
                          ),
                          onPressed: () async {
                            final n = await _srs.addPresetPack('pilihan');
                            _showSnack(_isId
                                ? '✨ $n blok Surat Pilihan ditambahkan!'
                                : '✨ $n selected surah blocks added!');
                          },
                          icon: const Icon(Icons.star_rounded, size: 16),
                          label: Text(_isId ? 'Surat Pilihan' : 'Selected Surahs'),
                        ),
                        OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            foregroundColor: Colors.white,
                            side: const BorderSide(color: Colors.white24),
                          ),
                          onPressed: _showAddUnitDialog,
                          icon: const Icon(Icons.add_rounded, size: 16),
                          label: Text(_isId ? 'Pilih Surat Kustom' : 'Custom Surah'),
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
                accent: const Color(0xFF10B981),
                units: sabaq,
              ),
              _buildTrackSection(
                title: _isId
                    ? '🟡 SABQI — Ulang 7 Hari Terakhir (${sabqi.length})'
                    : '🟡 SABQI — Recent 7-Day Review (${sabqi.length})',
                accent: const Color(0xFFF59E0B),
                units: sabqi,
              ),
              _buildTrackSection(
                title: _isId
                    ? '🔵 MANZIL — Muroja\'ah Jangka Panjang (${manzil.length})'
                    : '🔵 MANZIL — Long-Term Muroja\'ah (${manzil.length})',
                accent: const Color(0xFF38BDF8),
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
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 6),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(12),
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
              style: const TextStyle(
                color: Color(0xFFCBD5E1),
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
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFF0E1F19),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: u.isDueToday
              ? col.withValues(alpha: 0.55)
              : Colors.white.withValues(alpha: 0.09),
        ),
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
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '$arName • ${u.isDueToday ? (_isId ? "Jadwal Hari Ini" : "Due Today") : (_isId ? "Ulang tiap ${u.intervalDays} hari" : "Every ${u.intervalDays}d")}',
                      style: const TextStyle(
                          color: Color(0xFF94A3B8), fontSize: 11),
                    ),
                  ],
                ),
              ),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: col.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: col.withValues(alpha: 0.5)),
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
                icon: const Icon(Icons.delete_outline_rounded,
                    color: Colors.white38, size: 18),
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
              backgroundColor: Colors.white12,
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: const Color(0xFF34D399),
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
                    foregroundColor: const Color(0xFF38BDF8),
                    side: BorderSide(
                      color: const Color(0xFF38BDF8).withValues(alpha: 0.45),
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
                    _tabController.animateTo(2);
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
  // TAB 2: TIKRAR & RABT (REPEAT + AUTO-BIND + 1-WORD SMART HINT)
  // ═══════════════════════════════════════════════════════════════
  Widget _buildTikrarTab() {
    final maxA = QuranMetadata.getAyahCount(_tikrarSurah).clamp(1, 286);
    final words = _getVerseWords(_tikrarSurah, _tikrarActiveAyah);

    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 28),
      children: [
        // Config Card
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: const Color(0xFF0E1F19),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: Colors.white12),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              DropdownButtonFormField<int>(
                initialValue: _tikrarSurah,
                dropdownColor: const Color(0xFF13261F),
                style: const TextStyle(color: Colors.white, fontSize: 13),
                decoration: InputDecoration(
                  labelText: _isId ? 'Pilih Surat' : 'Select Surah',
                  labelStyle: const TextStyle(color: Color(0xFF94A3B8)),
                  filled: true,
                  fillColor: const Color(0xFF13261F),
                  isDense: true,
                  border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10)),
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
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<int>(
                      initialValue: _tikrarStart.clamp(1, maxA),
                      dropdownColor: const Color(0xFF13261F),
                      style: const TextStyle(color: Colors.white, fontSize: 12.5),
                      decoration: InputDecoration(
                        labelText: _isId ? 'Mulai' : 'Start',
                        labelStyle: const TextStyle(color: Color(0xFF94A3B8)),
                        filled: true,
                        fillColor: const Color(0xFF13261F),
                        isDense: true,
                        border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(10)),
                      ),
                      items: List.generate(maxA, (i) => i + 1)
                          .map((a) =>
                              DropdownMenuItem(value: a, child: Text('Ayat $a')))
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
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: DropdownButtonFormField<int>(
                      initialValue: _tikrarEnd.clamp(_tikrarStart, maxA),
                      dropdownColor: const Color(0xFF13261F),
                      style: const TextStyle(color: Colors.white, fontSize: 12.5),
                      decoration: InputDecoration(
                        labelText: _isId ? 'Akhir' : 'End',
                        labelStyle: const TextStyle(color: Color(0xFF94A3B8)),
                        filled: true,
                        fillColor: const Color(0xFF13261F),
                        isDense: true,
                        border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(10)),
                      ),
                      items: List.generate(
                              maxA - _tikrarStart + 1, (i) => _tikrarStart + i)
                          .map((a) =>
                              DropdownMenuItem(value: a, child: Text('Ayat $a')))
                          .toList(),
                      onChanged: _tikrarRunning
                          ? null
                          : (v) {
                              if (v == null) return;
                              setState(() => _tikrarEnd = v);
                            },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Text(
                    _isId ? 'Ulang/Ayat:' : 'Repeat:',
                    style: const TextStyle(
                        color: Color(0xFF94A3B8),
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(width: 8),
                  for (final r in const [3, 5, 7])
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: ChoiceChip(
                        label: Text('${r}×'),
                        selected: _tikrarRepeatTarget == r,
                        selectedColor: const Color(0xFF10B981),
                        onSelected: _tikrarRunning
                            ? null
                            : (_) => setState(() => _tikrarRepeatTarget = r),
                      ),
                    ),
                  const Spacer(),
                  FilterChip(
                    label: Text(
                      _isId ? 'Rabt' : 'Rabt',
                      style: const TextStyle(fontSize: 11),
                    ),
                    selected: _tikrarAutoRabt,
                    selectedColor: const Color(0xFFF59E0B),
                    onSelected: _tikrarRunning
                        ? null
                        : (v) => setState(() => _tikrarAutoRabt = v),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),

        // Active Ayah Stage with Progressive Mask + Smart 1-Word Hint
        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: const Color(0xFF0A1713),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: _tikrarInRabtPhase
                  ? const Color(0xFFF59E0B)
                  : const Color(0xFF10B981).withValues(alpha: 0.45),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: (_tikrarInRabtPhase
                              ? const Color(0xFFF59E0B)
                              : const Color(0xFF10B981))
                          .withValues(alpha: 0.18),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      _tikrarInRabtPhase
                          ? (_isId
                              ? '🔗 Fase RABT (Gabung) • Ayat $_tikrarActiveAyah'
                              : '🔗 RABT Phase • Ayah $_tikrarActiveAyah')
                          : (_isId
                              ? '🔁 Ayat $_tikrarActiveAyah • Ulang $_tikrarCurrentRep/$_tikrarRepeatTarget'
                              : '🔁 Ayah $_tikrarActiveAyah • Rep $_tikrarCurrentRep/$_tikrarRepeatTarget'),
                      style: TextStyle(
                        color: _tikrarInRabtPhase
                            ? const Color(0xFFFDE68A)
                            : const Color(0xFF34D399),
                        fontSize: 11.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  const Spacer(),
                  SegmentedButton<_TikrarMaskLevel>(
                    showSelectedIcon: false,
                    style: ButtonStyle(
                      visualDensity: VisualDensity.compact,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    segments: const [
                      ButtonSegment(
                          value: _TikrarMaskLevel.visible,
                          icon: Icon(Icons.visibility_rounded, size: 15)),
                      ButtonSegment(
                          value: _TikrarMaskLevel.firstWordOnly,
                          icon: Icon(Icons.short_text_rounded, size: 15)),
                      ButtonSegment(
                          value: _TikrarMaskLevel.hidden,
                          icon: Icon(Icons.visibility_off_rounded, size: 15)),
                    ],
                    selected: {_tikrarMask},
                    onSelectionChanged: (s) => setState(() {
                      _tikrarMask = s.first;
                      _tikrarHintWords = 0;
                    }),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              Directionality(
                textDirection: TextDirection.rtl,
                child: Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 8,
                  runSpacing: 10,
                  children: [
                    for (int i = 0; i < words.length; i++)
                      _buildMaskedWordChip(
                        words[i],
                        visible: _tikrarMask == _TikrarMaskLevel.visible ||
                            (_tikrarMask == _TikrarMaskLevel.firstWordOnly &&
                                i == 0) ||
                            i < _tikrarHintWords,
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 18),
              Row(
                children: [
                  Expanded(
                    flex: 2,
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: _tikrarRunning
                            ? const Color(0xFFEF4444)
                            : const Color(0xFF10B981),
                        padding: const EdgeInsets.symmetric(vertical: 12),
                      ),
                      onPressed: _startTikrarRunner,
                      icon: Icon(_tikrarRunning
                          ? Icons.stop_rounded
                          : Icons.play_arrow_rounded),
                      label: Text(
                        _tikrarRunning
                            ? (_isId ? 'Hentikan' : 'Stop')
                            : (_isId ? 'Mulai Tikrar & Rabt' : 'Start Tikrar'),
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                    ),
                  ),
                  if (_tikrarMask != _TikrarMaskLevel.visible) ...[
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: const Color(0xFFFDE68A),
                          side: const BorderSide(color: Color(0xFFF59E0B)),
                          padding: const EdgeInsets.symmetric(vertical: 12),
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
                              fontSize: 11.5, fontWeight: FontWeight.w800),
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

  Widget _buildMaskedWordChip(String word, {required bool visible}) {
    if (visible) {
      return Text(
        word,
        style: const TextStyle(
          color: Colors.white,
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
        color: Colors.white.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: Colors.white12),
      ),
    );
  }

  // ═══════════════════════════════════════════════════════════════
  // TAB 3: UJIAN TASMI' ACAK + RAPOR MUTQIN
  // ═══════════════════════════════════════════════════════════════
  Widget _buildTasmiExamTab() {
    if (_examFinished && _examQuestions.isNotEmpty) {
      return _buildExamReport();
    }
    if (_examRunning && _examIndex < _examQuestions.length) {
      return _buildActiveExamQuestion(_examQuestions[_examIndex]);
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 28),
      children: [
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: const Color(0xFF0E1F19),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: const Color(0xFF10B981).withValues(alpha: 0.35),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                _isId
                    ? '🎯 Simulasi Ujian Tasmi\' (Sambung Ayat Acak)'
                    : '🎯 Random Tasmi\' Memorization Exam',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 15.5,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                _isId
                    ? 'Qori membacakan 1 ayat pancingan acak, lalu Anda menyambung 2 ayat berikutnya tanpa melihat Mushaf. Di akhir ujian langsung keluar Rapor Mutqin.'
                    : 'The Qori recites 1 random prompt ayah, and you continue the next 2 ayahs from memory. Get a full Mutqin Report at the end.',
                style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 12),
              ),
              const SizedBox(height: 14),
              Text(
                _isId ? 'Rentang Ujian:' : 'Exam Scope:',
                style: const TextStyle(
                    color: Color(0xFFCBD5E1),
                    fontSize: 12,
                    fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  ChoiceChip(
                    label: Text(_isId ? 'Juz 30 (An-Naba\'–An-Nas)' : 'Juz 30'),
                    selected: _examScope == 'juz30',
                    selectedColor: const Color(0xFF10B981),
                    onSelected: (_) => setState(() => _examScope = 'juz30'),
                  ),
                  ChoiceChip(
                    label: Text(_isId
                        ? 'Hafalan Saya (${_srs.units.length})'
                        : 'My Memorized (${_srs.units.length})'),
                    selected: _examScope == 'my_hafalan',
                    selectedColor: const Color(0xFF10B981),
                    onSelected: (_) =>
                        setState(() => _examScope = 'my_hafalan'),
                  ),
                  ChoiceChip(
                    label: Text(_isId ? '1 Surat Khusus' : 'Single Surah'),
                    selected: _examScope == 'custom_surah',
                    selectedColor: const Color(0xFF10B981),
                    onSelected: (_) =>
                        setState(() => _examScope = 'custom_surah'),
                  ),
                ],
              ),
              if (_examScope == 'custom_surah') ...[
                const SizedBox(height: 10),
                DropdownButtonFormField<int>(
                  initialValue: _examCustomSurah,
                  dropdownColor: const Color(0xFF13261F),
                  style: const TextStyle(color: Colors.white, fontSize: 13),
                  decoration: InputDecoration(
                    filled: true,
                    fillColor: const Color(0xFF13261F),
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
                    style: const TextStyle(
                        color: Color(0xFFCBD5E1),
                        fontSize: 12,
                        fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(width: 10),
                  for (final n in const [3, 5, 7])
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ChoiceChip(
                        label: Text('$n'),
                        selected: _examCount == n,
                        selectedColor: const Color(0xFFF59E0B),
                        onSelected: (_) => setState(() => _examCount = n),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 16),
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFF10B981),
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12)),
                ),
                onPressed: _startTasmiExam,
                icon: const Icon(Icons.play_arrow_rounded),
                label: Text(
                  _isId ? 'Mulai Ujian Tasmi\'' : 'Start Tasmi\' Exam',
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
                color: Color(0xFF34D399),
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
                  color: Color(0xFFF59E0B), size: 18),
              label: Text(
                _isId ? 'Putar Ulang Pancingan' : 'Replay Prompt',
                style: const TextStyle(
                    color: Color(0xFFFDE68A), fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        // Prompt Ayah Card
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: const Color(0xFF0E2920),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
                color: const Color(0xFF10B981).withValues(alpha: 0.45)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                '${_isId ? "Ayat Pancingan" : "Prompt Ayah"} • $surahLatin : ${q.promptAyah}',
                style: const TextStyle(
                    color: Color(0xFF34D399),
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 10),
              Directionality(
                textDirection: TextDirection.rtl,
                child: Text(
                  promptWords.join(' '),
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: Colors.white,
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
            color: const Color(0xFF0A1713),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: Colors.white12),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                _isId
                    ? 'Sambungkan Ayat ${q.targetAyahs.first}–${q.targetAyahs.last} dengan suara Anda:'
                    : 'Recite continuation Ayahs ${q.targetAyahs.first}–${q.targetAyahs.last}:',
                style: const TextStyle(
                    color: Color(0xFF94A3B8),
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
                          foregroundColor: const Color(0xFFFDE68A),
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
                          backgroundColor: const Color(0xFF38BDF8),
                          foregroundColor: Colors.black,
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
                          foregroundColor: Colors.black,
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
            gradient: const LinearGradient(
              colors: [Color(0xFF0E2920), Color(0xFF0A1713)],
            ),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: gradeColor.withValues(alpha: 0.55)),
          ),
          child: Column(
            children: [
              Text(
                _isId ? 'RAPOR MUTQIN TASMI\'' : 'TASMI\' MUTQIN REPORT',
                style: const TextStyle(
                  color: Color(0xFF94A3B8),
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
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        if (weak.isNotEmpty) ...[
          Text(
            _isId
                ? 'Ayat yang Masih Ragu / Perlu Diulang (${weak.length}):'
                : 'Ayahs to Strengthen (${weak.length}):',
            style: const TextStyle(
                color: Color(0xFFFDE68A),
                fontSize: 12.5,
                fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 8),
          for (final q in weak)
            Container(
              margin: const EdgeInsets.only(bottom: 6),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: const Color(0xFF0E1F19),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                    color: const Color(0xFFF59E0B).withValues(alpha: 0.35)),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '${_surahLatin(q.surah)} • Ayat ${q.targetAyahs.first}–${q.targetAyahs.last}',
                      style: const TextStyle(
                          color: Colors.white,
                          fontSize: 13,
                          fontWeight: FontWeight.w700),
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
              foregroundColor: Colors.black,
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
              _tabController.animateTo(1);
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
            foregroundColor: Colors.white,
            side: const BorderSide(color: Colors.white24),
            padding: const EdgeInsets.symmetric(vertical: 12),
          ),
          onPressed: () => setState(() {
            _examFinished = false;
            _examRunning = false;
          }),
          icon: const Icon(Icons.refresh_rounded, size: 18),
          label: Text(_isId ? 'Ujian Baru' : 'New Exam'),
        ),
      ],
    );
  }
}
