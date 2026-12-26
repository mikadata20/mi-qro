import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import '../../audio/quran_audio_service.dart';
import '../../core/app_state.dart';
import '../../core/hafiz_program_service.dart';
import '../../core/hafiz_srs_service.dart';
import '../../core/highlighting_controller.dart';
import '../../core/quran_study_service.dart' show QuranJuzCatalog;
import 'hafiz_kids_ui.dart';

/// Full **Tasmi' Sekali Duduk (Simulasi MHQ — Musabaqah Hifzhil Qur'an)** view.
///
/// Features authentic judge scoring (starting at 100):
/// - Tajwid / Harakat slip: `-1`
/// - Tawaqquf (stuck / hesitation): `-2`
/// - Talqin (whispered 2-word prompt via Al-Husary `playWord`): `-3`
/// Includes live stopwatch, blur/reveal check, weak-spot auto-logging, and
/// shareable MHQ report card.
class HafizMhqExamView extends StatefulWidget {
  final HighlightingController controller;
  final int initialJuz;
  final int initialSurah;

  const HafizMhqExamView({
    super.key,
    required this.controller,
    this.initialJuz = 30,
    this.initialSurah = 67,
  });

  @override
  State<HafizMhqExamView> createState() => _HafizMhqExamViewState();
}

class _HafizMhqExamViewState extends State<HafizMhqExamView> {
  bool _isJuzScope = true;
  late int _juz;
  late int _surah;
  bool _running = false;
  bool _finished = false;
  bool _revealCurrentAyah = false;

  List<(int surah, int ayah)> _queue = [];
  int _cursor = 0;
  int _revealedWordCount = 0;

  int _score = 100;
  int _tajwidFaults = 0;
  int _tawaqqufFaults = 0;
  int _talqinFaults = 0;
  final List<String> _faultLogs = [];

  final Stopwatch _stopwatch = Stopwatch();
  Timer? _clockTimer;

  bool get _isId => AppState.instance.isIndonesian;
  bool get _dark => AppState.instance.isDarkMode;
  Color get _cardBg => _dark ? const Color(0xFF0E1F19) : Colors.white;
  Color get _cardBgSoft =>
      _dark ? const Color(0xFF0A1713) : const Color(0xFFFFFBEB);
  Color get _fieldBg =>
      _dark ? const Color(0xFF13261F) : const Color(0xFFF8FAFC);
  Color get _ink => _dark ? Colors.white : const Color(0xFF0F172A);
  Color get _inkSub =>
      _dark ? const Color(0xFFCBD5E1) : const Color(0xFF475569);
  Color get _inkMuted =>
      _dark ? const Color(0xFF94A3B8) : const Color(0xFF64748B);
  Color get _borderSoft =>
      _dark ? Colors.white12 : const Color(0xFFE2E8F0);
  List<BoxShadow> get _cardShadow => _dark
      ? const []
      : [
          BoxShadow(
            color: const Color(0xFF0F172A).withValues(alpha: 0.05),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ];

  @override
  void initState() {
    super.initState();
    _juz = widget.initialJuz.clamp(1, 30);
    _surah = QuranMetadata.clampSurah(widget.initialSurah);
  }

  @override
  void dispose() {
    _clockTimer?.cancel();
    _stopwatch.stop();
    super.dispose();
  }

  String _formatElapsed() {
    final sec = _stopwatch.elapsed.inSeconds;
    final m = (sec ~/ 60).toString().padLeft(2, '0');
    final s = (sec % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  void _startMhqSession() {
    final queue = <(int surah, int ayah)>[];
    if (_isJuzScope) {
      for (final seg in HafizProgramService.segmentsForJuz(_juz)) {
        for (int a = seg.$2; a <= seg.$3; a++) {
          queue.add((seg.$1, a));
        }
      }
    } else {
      final maxA = QuranMetadata.getAyahCount(_surah).clamp(1, 286);
      for (int a = 1; a <= maxA; a++) {
        queue.add((_surah, a));
      }
    }
    if (queue.isEmpty) return;

    _stopwatch
      ..reset()
      ..start();
    _clockTimer?.cancel();
    _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted && _running) setState(() {});
    });

    setState(() {
      _queue = queue;
      _cursor = 0;
      _revealedWordCount = 0;
      _revealCurrentAyah = false;
      _score = 100;
      _tajwidFaults = 0;
      _tawaqqufFaults = 0;
      _talqinFaults = 0;
      _faultLogs.clear();
      _running = true;
      _finished = false;
    });
  }

  void _recordPenalty({
    required int deduction,
    required String kind,
    bool logWeakSpot = false,
  }) {
    if (_cursor >= _queue.length) return;
    HapticFeedback.mediumImpact();
    final (s, a) = _queue[_cursor];
    final sName = QuranMetadata.getSurahNameEnglish(s);
    setState(() {
      _score = (_score - deduction).clamp(0, 100);
      if (deduction == 1) _tajwidFaults++;
      if (deduction == 2) _tawaqqufFaults++;
      if (deduction == 3) _talqinFaults++;
      _faultLogs.add('$sName:$a • $kind (-$deduction)');
    });
    if (logWeakSpot) {
      final v = widget.controller.repository.getVerse(s, a);
      final int maxIdx = math.max(0, (v?.uthmaniWords.length ?? 1) - 1);
      final int wIdx = _revealedWordCount.clamp(0, maxIdx).toInt();
      final wText =
          (v != null && wIdx < v.uthmaniWords.length) ? v.uthmaniWords[wIdx] : '';
      unawaited(HafizSrsService.instance
          .recordWordMistake(s, a, wIdx, wordText: wText));
      unawaited(HafizSrsService.instance.queueWeakAyahForTomorrow(s, a));
    }
  }

  Future<void> _whisperTwoWords() async {
    if (_cursor >= _queue.length) return;
    final (s, a) = _queue[_cursor];
    final v = widget.controller.repository.getVerse(s, a);
    final words = v?.uthmaniWords ?? const <String>[];
    if (words.isEmpty) return;

    final startW = _revealedWordCount.clamp(0, words.length - 1);
    final endW = math.min(words.length - 1, startW + 1);
    _recordPenalty(
      deduction: 3,
      kind: _isId ? 'Talqin Bisik 2 Kata' : '2-Word Talqin Prompt',
      logWeakSpot: true,
    );
    setState(() {
      _revealedWordCount = (endW + 1).clamp(1, words.length);
    });
    await QuranAudioService.instance.playWord(
      surah: s,
      ayah: a,
      wordIndex: startW,
      endWordIndex: endW,
    );
  }

  void _finishSession() {
    _stopwatch.stop();
    _clockTimer?.cancel();
    if (_isJuzScope) {
      unawaited(HafizProgramService.instance
          .recordJuzExamResult(juz: _juz, scorePercent: _score));
    } else {
      unawaited(HafizProgramService.instance
          .recordGeneralExamResult(scorePercent: _score));
    }
    setState(() {
      _running = false;
      _finished = true;
    });
  }

  String _gradeLabel(int score) {
    if (score >= 90) return 'Mumtaz (ممتاز)';
    if (score >= 80) return 'Jayyid Jiddan (جيد جداً)';
    if (score >= 70) return 'Jayyid (جيد)';
    return _isId ? 'Perlu Muroja\'ah' : 'Needs Review';
  }

  @override
  Widget build(BuildContext context) {
    if (_finished) return _buildReportCard();
    if (_running && _cursor < _queue.length) return _buildActiveStage();

    return ValueListenableBuilder<bool>(
      valueListenable: AppState.instance.tahfizKidsModeNotifier,
      builder: (_, isKids, __) {
        if (isKids) {
          return KidsDashedCard(
            key: const ValueKey('kids_mhq_exam_card'),
            backgroundColor: KidsToyboxTheme.parchment,
            borderColor: const Color(0xFFF59E0B),
            outerBorderColor: const Color(0xFFFCD34D),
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
                                ? '🏆 Simulasi Tasmi\' Sekali Duduk (MHQ)'
                                : '🏆 Single-Sitting Tasmi\' (MHQ)',
                            style: const TextStyle(
                              color: KidsToyboxTheme.inkDark,
                              fontSize: 15.5,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                          const SizedBox(height: 5),
                          Text(
                            _isId
                                ? 'Mulai dari skor 100 dengan stopwatch & potongan ala juri Musabaqah!'
                                : 'Starts at 100 pts with live stopwatch and Musabaqah judge scoring!',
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
                      size: 56,
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: Kids3DButton(
                        palette: _isJuzScope
                            ? KidsToyboxTheme.gold
                            : KidsToyboxTheme.white,
                        borderRadius: 14,
                        depth: 3,
                        padding: const EdgeInsets.symmetric(vertical: 9),
                        onTap: () => setState(() => _isJuzScope = true),
                        child: Text(
                          _isId ? '1 Juz Penuh' : 'Full Juz',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: _isJuzScope
                                ? const Color(0xFF78350F)
                                : KidsToyboxTheme.inkDark,
                            fontSize: 12.2,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Kids3DButton(
                        palette: !_isJuzScope
                            ? KidsToyboxTheme.green
                            : KidsToyboxTheme.white,
                        borderRadius: 14,
                        depth: 3,
                        padding: const EdgeInsets.symmetric(vertical: 9),
                        onTap: () => setState(() => _isJuzScope = false),
                        child: Text(
                          _isId ? '1 Surat Penuh' : 'Full Surah',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: !_isJuzScope
                                ? Colors.white
                                : KidsToyboxTheme.inkDark,
                            fontSize: 12.2,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                if (_isJuzScope)
                  DropdownButtonFormField<int>(
                    isExpanded: true,
                    initialValue: _juz,
                    dropdownColor: Colors.white,
                    style: const TextStyle(
                        color: KidsToyboxTheme.inkDark, fontSize: 13),
                    decoration: InputDecoration(
                      labelText:
                          _isId ? 'Pilih Juz (1–30)' : 'Select Juz (1–30)',
                      filled: true,
                      fillColor: Colors.white,
                      isDense: true,
                      border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12)),
                    ),
                    items: List.generate(30, (i) {
                      final j = i + 1;
                      final info = QuranJuzCatalog.getJuz(j);
                      return DropdownMenuItem(
                        value: j,
                        child: Text('Juz $j • ${info.nameLatin}'),
                      );
                    }),
                    onChanged: (v) {
                      if (v != null) setState(() => _juz = v);
                    },
                  )
                else
                  DropdownButtonFormField<int>(
                    isExpanded: true,
                    initialValue: _surah,
                    dropdownColor: Colors.white,
                    style: const TextStyle(
                        color: KidsToyboxTheme.inkDark, fontSize: 13),
                    decoration: InputDecoration(
                      labelText: _isId ? 'Pilih Surat' : 'Select Surah',
                      filled: true,
                      fillColor: Colors.white,
                      isDense: true,
                      border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12)),
                    ),
                    items: List.generate(114, (i) {
                      final s = i + 1;
                      return DropdownMenuItem(
                        value: s,
                        child:
                            Text('$s. ${QuranMetadata.getSurahNameEnglish(s)}'),
                      );
                    }),
                    onChanged: (v) {
                      if (v != null) setState(() => _surah = v);
                    },
                  ),
                const SizedBox(height: 14),
                Kids3DButton(
                  palette: KidsToyboxTheme.gold,
                  borderRadius: 16,
                  depth: 4,
                  showSparkle: true,
                  padding: const EdgeInsets.symmetric(vertical: 13),
                  onTap: _startMhqSession,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Icon(Icons.timer_rounded,
                          color: Color(0xFF78350F), size: 20),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          _isId
                              ? 'Mulai Simulasi Tasmi\' MHQ'
                              : 'Start MHQ Tasmi\' Session',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Color(0xFF78350F),
                            fontSize: 13.8,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          );
        }

        return Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: _cardBg,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color:
                  const Color(0xFFF59E0B).withValues(alpha: _dark ? 0.45 : 0.4),
              width: 1.3,
            ),
            boxShadow: _cardShadow,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                _isId
                    ? '🏆 Simulasi Tasmi\' Sekali Duduk (Standar Juri MHQ)'
                    : '🏆 Single-Sitting Tasmi\' Simulation (MHQ Judge Scoring)',
                style: TextStyle(
                  color: _ink,
                  fontSize: 15,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                _isId
                    ? 'Mulai dari skor 100 dengan stopwatch & potongan ala juri Musabaqah (Tajwid -1, Tawaqquf -2, Bisik Talqin 2 Kata -3). Cocok untuk persiapan wisuda tahfidz atau setor ke guru.'
                    : 'Starts at 100 pts with live stopwatch and authentic Musabaqah deductions (Tajwid -1, Hesitation -2, 2-Word Talqin -3).',
                style: TextStyle(color: _inkMuted, fontSize: 12),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: ChoiceChip(
                      label: Center(
                        child: Text(
                          _isId ? '1 Juz Penuh' : 'Full Juz',
                          style: TextStyle(
                            color: _isJuzScope ? Colors.white : _inkSub,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      selected: _isJuzScope,
                      backgroundColor: _fieldBg,
                      selectedColor: const Color(0xFFF59E0B),
                      onSelected: (_) => setState(() => _isJuzScope = true),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: ChoiceChip(
                      label: Center(
                        child: Text(
                          _isId ? '1 Surat Penuh' : 'Full Surah',
                          style: TextStyle(
                            color: !_isJuzScope ? Colors.white : _inkSub,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      selected: !_isJuzScope,
                      backgroundColor: _fieldBg,
                      selectedColor: const Color(0xFF10B981),
                      onSelected: (_) => setState(() => _isJuzScope = false),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              if (_isJuzScope)
                DropdownButtonFormField<int>(
                  initialValue: _juz,
                  dropdownColor: _cardBg,
                  style: TextStyle(color: _ink, fontSize: 13),
                  decoration: InputDecoration(
                    labelText: _isId ? 'Pilih Juz (1–30)' : 'Select Juz (1–30)',
                    labelStyle: TextStyle(color: _inkMuted),
                    filled: true,
                    fillColor: _fieldBg,
                    isDense: true,
                    border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10)),
                  ),
                  items: List.generate(30, (i) {
                    final j = i + 1;
                    final info = QuranJuzCatalog.getJuz(j);
                    return DropdownMenuItem(
                      value: j,
                      child: Text('Juz $j • ${info.nameLatin}'),
                    );
                  }),
                  onChanged: (v) {
                    if (v != null) setState(() => _juz = v);
                  },
                )
              else
                DropdownButtonFormField<int>(
                  initialValue: _surah,
                  dropdownColor: _cardBg,
                  style: TextStyle(color: _ink, fontSize: 13),
                  decoration: InputDecoration(
                    labelText: _isId ? 'Pilih Surat' : 'Select Surah',
                    labelStyle: TextStyle(color: _inkMuted),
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
                      child:
                          Text('$s. ${QuranMetadata.getSurahNameEnglish(s)}'),
                    );
                  }),
                  onChanged: (v) {
                    if (v != null) setState(() => _surah = v);
                  },
                ),
              const SizedBox(height: 14),
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFFF59E0B),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 13),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12)),
                ),
                onPressed: _startMhqSession,
                icon: const Icon(Icons.timer_rounded),
                label: Text(
                  _isId
                      ? 'Mulai Simulasi Tasmi\' MHQ'
                      : 'Start MHQ Tasmi\' Session',
                  style: const TextStyle(
                      fontSize: 13.5, fontWeight: FontWeight.w900),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildActiveStage() {
    final (s, a) = _queue[_cursor];
    final sName = QuranMetadata.getSurahNameEnglish(s);
    final v = widget.controller.repository.getVerse(s, a);
    final words = v?.uthmaniWords ?? const <String>[];

    return Container(
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
        color: _cardBg,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
            color: const Color(0xFFF59E0B).withValues(alpha: 0.5), width: 1.3),
        boxShadow: _cardShadow,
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
                  color: const Color(0xFF10B981)
                      .withValues(alpha: _dark ? 0.2 : 0.12),
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Text(
                  'Skor $_score/100',
                  style: TextStyle(
                    color: _dark
                        ? const Color(0xFF34D399)
                        : const Color(0xFF047857),
                    fontSize: 12,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                '⏱ ${_formatElapsed()}',
                style: TextStyle(
                    color: _dark
                        ? const Color(0xFFFDE68A)
                        : const Color(0xFFB45309),
                    fontSize: 12,
                    fontWeight: FontWeight.w800),
              ),
              const Spacer(),
              Text(
                'Ayat ${_cursor + 1}/${_queue.length}',
                style: TextStyle(
                    color: _inkMuted,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            'QS $s. $sName : Ayat $a',
            textAlign: TextAlign.center,
            style: TextStyle(
                color: _ink, fontSize: 14, fontWeight: FontWeight.w900),
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: _cardBgSoft,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: _borderSoft),
            ),
            child: _revealCurrentAyah
                ? Directionality(
                    textDirection: TextDirection.rtl,
                    child: Text(
                      words.join(' '),
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontFamily: 'HafsSmart',
                        fontSize: 24,
                        color: _ink,
                        height: 1.65,
                      ),
                    ),
                  )
                : (_revealedWordCount > 0 && words.isNotEmpty
                    ? Directionality(
                        textDirection: TextDirection.rtl,
                        child: Text(
                          '${words.take(_revealedWordCount).join(' ')} ...',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontFamily: 'HafsSmart',
                            fontSize: 23,
                            color: _dark
                                ? const Color(0xFFFDE68A)
                                : const Color(0xFFB45309),
                            height: 1.6,
                          ),
                        ),
                      )
                    : Text(
                        _isId
                            ? '🙈 Ayat disembunyikan (Mode Tasmi\'). Lafalkan ayat ini dari hafalan, atau tekan "Bisik 2 Kata" jika macet.'
                            : '🙈 Ayah hidden. Recite from memory, or tap "Whisper 2 Words" if stuck.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: _inkMuted, fontSize: 12),
                      )),
          ),
          const SizedBox(height: 12),
          // 1-Tap Whisper 2 Words (Auto-Talqin) + Peek
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFFF59E0B),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 10),
                  ),
                  onPressed: () => unawaited(_whisperTwoWords()),
                  icon: const Icon(Icons.record_voice_over_rounded, size: 17),
                  label: Text(
                    _isId ? 'Bisik 2 Kata (-3)' : 'Whisper 2 Words (-3)',
                    style: const TextStyle(
                        fontSize: 11.5, fontWeight: FontWeight.w900),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: _dark
                      ? const Color(0xFF38BDF8)
                      : const Color(0xFF0284C7),
                  side: BorderSide(
                      color: _dark
                          ? const Color(0xFF38BDF8)
                          : const Color(0xFF0284C7)),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                ),
                onPressed: () =>
                    setState(() => _revealCurrentAyah = !_revealCurrentAyah),
                icon: Icon(
                  _revealCurrentAyah
                      ? Icons.visibility_off_rounded
                      : Icons.visibility_rounded,
                  size: 16,
                ),
                label: Text(_revealCurrentAyah
                    ? (_isId ? 'Tutup' : 'Hide')
                    : (_isId ? 'Cek' : 'Check')),
              ),
            ],
          ),
          const SizedBox(height: 10),
          // Judge Deduction Buttons
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: _dark
                        ? const Color(0xFFFDE68A)
                        : const Color(0xFFB45309),
                    side: BorderSide(
                        color: const Color(0xFFF59E0B).withValues(alpha: 0.5)),
                    padding: const EdgeInsets.symmetric(vertical: 8),
                  ),
                  onPressed: () => _recordPenalty(
                    deduction: 1,
                    kind: _isId ? 'Salah Tajwid/Harakat' : 'Tajwid/Harakat',
                  ),
                  child: const Text('Tajwid -1',
                      style: TextStyle(
                          fontSize: 11, fontWeight: FontWeight.w800)),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: _dark
                        ? const Color(0xFFFCA5A5)
                        : const Color(0xFFDC2626),
                    side: BorderSide(
                        color: const Color(0xFFEF4444).withValues(alpha: 0.5)),
                    padding: const EdgeInsets.symmetric(vertical: 8),
                  ),
                  onPressed: () => _recordPenalty(
                    deduction: 2,
                    kind: _isId ? 'Tawaqquf / Ragu' : 'Hesitation',
                    logWeakSpot: true,
                  ),
                  child: const Text('Tawaqquf -2',
                      style: TextStyle(
                          fontSize: 11, fontWeight: FontWeight.w800)),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: _inkSub,
                    side: BorderSide(color: _borderSoft),
                    padding: const EdgeInsets.symmetric(vertical: 11),
                  ),
                  onPressed: _finishSession,
                  child: Text(_isId ? 'Selesai & Nilai' : 'Finish & Grade',
                      style: const TextStyle(fontWeight: FontWeight.w800)),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                flex: 2,
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFF10B981),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 11),
                  ),
                  onPressed: () {
                    HapticFeedback.lightImpact();
                    if (_cursor + 1 >= _queue.length) {
                      _finishSession();
                    } else {
                      setState(() {
                        _cursor++;
                        _revealedWordCount = 0;
                        _revealCurrentAyah = false;
                      });
                    }
                  },
                  icon: const Icon(Icons.check_circle_rounded, size: 18),
                  label: Text(
                    _cursor + 1 >= _queue.length
                        ? (_isId ? 'Tamat & Rapor' : 'Complete')
                        : (_isId ? 'Lancar → Ayat Berikutnya' : 'Clean → Next'),
                    style: const TextStyle(fontWeight: FontWeight.w900),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildReportCard() {
    final targetLabel = _isJuzScope
        ? 'Juz $_juz (${QuranJuzCatalog.getJuz(_juz).nameLatin})'
        : 'QS $_surah. ${QuranMetadata.getSurahNameEnglish(_surah)}';
    final grade = _gradeLabel(_score);

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: _cardBg,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: (_score >= 80
                  ? const Color(0xFF10B981)
                  : const Color(0xFFF59E0B))
              .withValues(alpha: 0.7),
          width: 1.4,
        ),
        boxShadow: _cardShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '🏅 $_score / 100',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: _score >= 80
                  ? (_dark ? const Color(0xFF34D399) : const Color(0xFF059669))
                  : (_dark ? const Color(0xFFFBBF24) : const Color(0xFFD97706)),
              fontSize: 34,
              fontWeight: FontWeight.w900,
            ),
          ),
          Text(
            '$grade • $targetLabel',
            textAlign: TextAlign.center,
            style: TextStyle(
                color: _ink, fontSize: 13.5, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 6),
          Text(
            _isId
                ? 'Durasi: ${_formatElapsed()} • Ayat disetor: ${_cursor + 1}/${_queue.length}\nTajwid (-1): $_tajwidFaults× • Tawaqquf (-2): $_tawaqqufFaults× • Talqin (-3): $_talqinFaults×'
                : 'Duration: ${_formatElapsed()} • Ayahs: ${_cursor + 1}/${_queue.length}\nTajwid: $_tajwidFaults • Hesitations: $_tawaqqufFaults • Talqin: $_talqinFaults',
            textAlign: TextAlign.center,
            style: TextStyle(color: _inkMuted, fontSize: 11.5),
          ),
          if (_faultLogs.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(
              _isId ? 'Catatan Koreksi Juri:' : 'Judge Notes:',
              style: TextStyle(
                  color: _dark
                      ? const Color(0xFFFDE68A)
                      : const Color(0xFFB45309),
                  fontSize: 11.5,
                  fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 4),
            for (final log in _faultLogs.take(6))
              Text('• $log',
                  style: TextStyle(color: _inkSub, fontSize: 11)),
          ],
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: _dark
                        ? const Color(0xFF34D399)
                        : const Color(0xFF059669),
                    side: const BorderSide(color: Color(0xFF10B981)),
                  ),
                  onPressed: () {
                    final report = '🏅 *Rapor Simulasi Tasmi\' MHQ — Mi-Qro*\n'
                        '• Materi: $targetLabel\n'
                        '• Skor Akhir: *$_score / 100* ($grade)\n'
                        '• Durasi: ${_formatElapsed()} (${_cursor + 1}/${_queue.length} ayat)\n'
                        '• Rincian: Tajwid $_tajwidFaults× | Tawaqquf $_tawaqqufFaults× | Talqin $_talqinFaults×\n'
                        '— Mi-Qro Hafiz Studio';
                    unawaited(SharePlus.instance.share(ShareParams(text: report)));
                  },
                  icon: const Icon(Icons.share_rounded, size: 16),
                  label: Text(_isId ? 'Bagikan Rapor' : 'Share Report'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFF10B981),
                      foregroundColor: Colors.white),
                  onPressed: () => setState(() {
                    _finished = false;
                    _running = false;
                  }),
                  icon: const Icon(Icons.replay_rounded, size: 16),
                  label: Text(_isId ? 'Ujian Baru' : 'New Session'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
