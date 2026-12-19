import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../audio/quran_audio_service.dart';
import '../../core/app_state.dart';
import '../../core/hafiz_program_service.dart';
import '../../core/hafiz_srs_service.dart';
import '../../core/highlighting_controller.dart';

/// Guided Active-Recall Practice Tools embedded inside Tab 3 (`Latihan`):
/// 1. **Isi Kata Rumpang (Cloze / Awa'il-Awakhir Drill)** — hides words in the
///    active block and tests active recall via 4 Arabic word choices or tap-peek.
/// 2. **Rabt Sambung Awal–Akhir Ayat** — specifically trains the #1 memory weak
///    spot in Hifz: transitioning from the closing words of Ayah N to the
///    opening of Ayah N+1.
class HafizPracticeDrillsView extends StatefulWidget {
  final HighlightingController controller;
  final int surah;
  final int startAyah;
  final int endAyah;
  final bool isRabtMode; // false = Cloze Kata Rumpang, true = Sambung Awal-Akhir
  final VoidCallback? onDrillCompleted;

  const HafizPracticeDrillsView({
    super.key,
    required this.controller,
    required this.surah,
    required this.startAyah,
    required this.endAyah,
    required this.isRabtMode,
    this.onDrillCompleted,
  });

  @override
  State<HafizPracticeDrillsView> createState() =>
      _HafizPracticeDrillsViewState();
}

class _ClozeStep {
  final int ayah;
  final List<String> words;
  final Set<int> hiddenIndices;
  final int targetHiddenIndex;
  final List<String> choices;

  const _ClozeStep({
    required this.ayah,
    required this.words,
    required this.hiddenIndices,
    required this.targetHiddenIndex,
    required this.choices,
  });
}

class _RabtStep {
  final int promptAyah;
  final int nextAyah;
  final String promptEnding;
  final String correctOpening;
  final List<String> choices;

  const _RabtStep({
    required this.promptAyah,
    required this.nextAyah,
    required this.promptEnding,
    required this.correctOpening,
    required this.choices,
  });
}

class _HafizPracticeDrillsViewState extends State<HafizPracticeDrillsView> {
  final QuranAudioService _audio = QuranAudioService.instance;
  final math.Random _rng = math.Random();

  // Cloze state
  int _clozeLevel = 1; // 0=30%, 1=50%, 2=Awa'il & Awakhir
  List<_ClozeStep> _clozeSteps = [];
  int _clozeIndex = 0;
  String? _selectedClozeChoice;
  bool? _clozeWasCorrect;
  int _clozeCorrectCount = 0;
  bool _clozeFinished = false;

  // Rabt Awal-Akhir state
  List<_RabtStep> _rabtSteps = [];
  int _rabtIndex = 0;
  String? _selectedRabtChoice;
  bool? _rabtWasCorrect;
  int _rabtCorrectCount = 0;
  final List<int> _weakRabtAyahs = [];
  bool _rabtFinished = false;

  bool get _isId => AppState.instance.isIndonesian;

  @override
  void initState() {
    super.initState();
    _rebuildDrills();
  }

  @override
  void didUpdateWidget(covariant HafizPracticeDrillsView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.surah != widget.surah ||
        oldWidget.startAyah != widget.startAyah ||
        oldWidget.endAyah != widget.endAyah ||
        oldWidget.isRabtMode != widget.isRabtMode) {
      _rebuildDrills();
    }
  }

  List<String> _words(int surah, int ayah) {
    final v = widget.controller.repository.getVerse(surah, ayah);
    if (v == null || v.uthmaniWords.isEmpty) return const [];
    return v.uthmaniWords;
  }

  String _surahLatin(int surah) {
    final meta = widget.controller.repository.surahMetadata;
    if (surah >= 1 && surah <= meta.length) {
      return meta[surah - 1].surahNameEn;
    }
    return QuranMetadata.getSurahNameEnglish(surah);
  }

  void _rebuildDrills() {
    _buildClozeSteps();
    _buildRabtSteps();
  }

  void _buildClozeSteps() {
    final maxA = QuranMetadata.getAyahCount(widget.surah).clamp(1, 286);
    final sA = widget.startAyah.clamp(1, maxA);
    final eA = widget.endAyah.clamp(sA, maxA);

    // Collect distractor word pool from this surah (or nearby ayahs)
    final pool = <String>{};
    final poolStart = math.max(1, sA - 4);
    final poolEnd = math.min(maxA, eA + 6);
    for (int a = poolStart; a <= poolEnd; a++) {
      for (final w in _words(widget.surah, a)) {
        if (w.trim().length >= 2) pool.add(w);
      }
    }
    final poolList = pool.toList();

    final steps = <_ClozeStep>[];
    for (int a = sA; a <= eA; a++) {
      final w = _words(widget.surah, a);
      if (w.length < 2) continue;

      final hidden = <int>{};
      if (_clozeLevel == 2 && w.length >= 3) {
        // Awa'il & Awakhir: keep first & last word visible, hide middle
        for (int i = 1; i < w.length - 1; i++) {
          hidden.add(i);
        }
      } else {
        final ratio = _clozeLevel == 0 ? 0.35 : 0.55;
        final targetCount = math.max(1, (w.length * ratio).round());
        final idxs = List<int>.generate(w.length, (i) => i)..shuffle(_rng);
        for (int i = 0; i < targetCount && i < idxs.length; i++) {
          hidden.add(idxs[i]);
        }
      }
      final sortedHidden = hidden.toList()..sort();
      final targetIdx = sortedHidden[_rng.nextInt(sortedHidden.length)];
      final correctWord = w[targetIdx];

      final choices = <String>[correctWord];
      final shuffledPool = List<String>.from(poolList)..shuffle(_rng);
      for (final cand in shuffledPool) {
        if (choices.length >= 4) break;
        if (cand != correctWord && !choices.contains(cand)) {
          choices.add(cand);
        }
      }
      choices.shuffle(_rng);

      steps.add(
        _ClozeStep(
          ayah: a,
          words: w,
          hiddenIndices: hidden,
          targetHiddenIndex: targetIdx,
          choices: choices,
        ),
      );
    }

    setState(() {
      _clozeSteps = steps;
      _clozeIndex = 0;
      _selectedClozeChoice = null;
      _clozeWasCorrect = null;
      _clozeCorrectCount = 0;
      _clozeFinished = false;
    });
  }

  void _buildRabtSteps() {
    final maxA = QuranMetadata.getAyahCount(widget.surah).clamp(1, 286);
    final sA = widget.startAyah.clamp(1, maxA);
    // Need at least 2 consecutive ayahs for transition drill
    final eA = math.min(maxA, math.max(widget.endAyah, sA + 1));

    // Collect plausible openings from this surah
    final openingsPool = <String>[];
    final poolStart = math.max(1, sA - 3);
    final poolEnd = math.min(maxA, eA + 8);
    for (int a = poolStart; a <= poolEnd; a++) {
      final w = _words(widget.surah, a);
      if (w.isEmpty) continue;
      final open = w.take(math.min(3, w.length)).join(' ');
      if (open.isNotEmpty && !openingsPool.contains(open)) {
        openingsPool.add(open);
      }
    }

    final steps = <_RabtStep>[];
    for (int a = sA; a < eA; a++) {
      final currW = _words(widget.surah, a);
      final nextW = _words(widget.surah, a + 1);
      if (currW.isEmpty || nextW.isEmpty) continue;

      final endCount = math.min(3, currW.length);
      final ending = currW.sublist(currW.length - endCount).join(' ');
      final openCount = math.min(3, nextW.length);
      final correctOpen = nextW.take(openCount).join(' ');

      final choices = <String>[correctOpen];
      final shuffled = List<String>.from(openingsPool)..shuffle(_rng);
      for (final cand in shuffled) {
        if (choices.length >= 4) break;
        if (cand != correctOpen && !choices.contains(cand)) {
          choices.add(cand);
        }
      }
      choices.shuffle(_rng);

      steps.add(
        _RabtStep(
          promptAyah: a,
          nextAyah: a + 1,
          promptEnding: ending,
          correctOpening: correctOpen,
          choices: choices,
        ),
      );
    }

    setState(() {
      _rabtSteps = steps;
      _rabtIndex = 0;
      _selectedRabtChoice = null;
      _rabtWasCorrect = null;
      _rabtCorrectCount = 0;
      _weakRabtAyahs.clear();
      _rabtFinished = false;
    });
  }

  void _pickClozeChoice(String choice) {
    if (_clozeWasCorrect != null || _clozeIndex >= _clozeSteps.length) return;
    final step = _clozeSteps[_clozeIndex];
    final correct = choice == step.words[step.targetHiddenIndex];
    HapticFeedback.selectionClick();
    setState(() {
      _selectedClozeChoice = choice;
      _clozeWasCorrect = correct;
      if (correct) _clozeCorrectCount++;
    });
  }

  void _nextClozeStep() {
    if (_clozeIndex + 1 < _clozeSteps.length) {
      setState(() {
        _clozeIndex++;
        _selectedClozeChoice = null;
        _clozeWasCorrect = null;
      });
    } else {
      setState(() => _clozeFinished = true);
      unawaited(HafizProgramService.instance.setStepDone(tikrar: true));
      widget.onDrillCompleted?.call();
    }
  }

  void _pickRabtChoice(String choice) {
    if (_rabtWasCorrect != null || _rabtIndex >= _rabtSteps.length) return;
    final step = _rabtSteps[_rabtIndex];
    final correct = choice == step.correctOpening;
    HapticFeedback.selectionClick();
    setState(() {
      _selectedRabtChoice = choice;
      _rabtWasCorrect = correct;
      if (correct) {
        _rabtCorrectCount++;
      } else {
        _weakRabtAyahs.add(step.nextAyah);
      }
    });
  }

  void _nextRabtStep() {
    if (_rabtIndex + 1 < _rabtSteps.length) {
      setState(() {
        _rabtIndex++;
        _selectedRabtChoice = null;
        _rabtWasCorrect = null;
      });
    } else {
      setState(() => _rabtFinished = true);
      unawaited(HafizProgramService.instance.setStepDone(tikrar: true));
      widget.onDrillCompleted?.call();
    }
  }

  @override
  Widget build(BuildContext context) {
    return widget.isRabtMode ? _buildRabtView() : _buildClozeView();
  }

  Widget _buildClozeView() {
    if (_clozeSteps.isEmpty) {
      return _emptyBox(
        _isId
            ? 'Teks ayat belum siap untuk latihan kata rumpang.'
            : 'Verse words are not ready for cloze drill.',
      );
    }

    if (_clozeFinished) {
      final pct =
          ((_clozeCorrectCount / _clozeSteps.length) * 100).round().clamp(0, 100);
      return _finishCard(
        title: _isId
            ? 'Latihan Isi Kata Selesai!'
            : 'Cloze Recall Drill Complete!',
        scorePct: pct,
        detail: _isId
            ? 'Benar $_clozeCorrectCount dari ${_clozeSteps.length} ayat (${_surahLatin(widget.surah)} ${widget.startAyah}–${widget.endAyah}).'
            : '$_clozeCorrectCount / ${_clozeSteps.length} correct (${_surahLatin(widget.surah)} ${widget.startAyah}–${widget.endAyah}).',
        onRetry: _buildClozeSteps,
      );
    }

    final step = _clozeSteps[_clozeIndex];
    final correctWord = step.words[step.targetHiddenIndex];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Difficulty Selector
        Row(
          children: [
            Text(
              _isId ? 'Tingkat Uji:' : 'Difficulty:',
              style: const TextStyle(
                color: Color(0xFF94A3B8),
                fontSize: 11.5,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    _levelChip(0, _isId ? '35% Rumpang' : '35% Blank'),
                    const SizedBox(width: 6),
                    _levelChip(1, _isId ? '55% Rumpang' : '55% Blank'),
                    const SizedBox(width: 6),
                    _levelChip(2, _isId ? 'Awa\'il–Awakhir' : 'First & Last'),
                  ],
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),

        // Verse Box with highlighted target blank
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: const Color(0xFF0A1713),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: const Color(0xFF10B981).withValues(alpha: 0.40),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Text(
                    '${_surahLatin(widget.surah)} : ${step.ayah}  •  ${_clozeIndex + 1}/${_clozeSteps.length}',
                    style: const TextStyle(
                      color: Color(0xFF34D399),
                      fontSize: 11.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const Spacer(),
                  InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: () => unawaited(
                      _audio.play(
                        surah: widget.surah,
                        ayah: step.ayah,
                        continuous: false,
                      ),
                    ),
                    child: const Padding(
                      padding: EdgeInsets.all(4),
                      child: Row(
                        children: [
                          Icon(
                            Icons.volume_up_rounded,
                            color: Color(0xFFFBBF24),
                            size: 16,
                          ),
                          SizedBox(width: 4),
                          Text(
                            'Qori',
                            style: TextStyle(
                              color: Color(0xFFFDE68A),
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
              const SizedBox(height: 10),
              Directionality(
                textDirection: TextDirection.rtl,
                child: Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (int i = 0; i < step.words.length; i++)
                      _buildClozeWordChip(
                        word: step.words[i],
                        isTarget: i == step.targetHiddenIndex,
                        isHidden: step.hiddenIndices.contains(i),
                        revealed: _clozeWasCorrect != null,
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),

        const SizedBox(height: 12),

        Text(
          _isId
              ? 'Pilih kata yang tepat untuk kotak kuning (?):'
              : 'Select the missing word for the amber box (?):',
          style: const TextStyle(
            color: Color(0xFFCBD5E1),
            fontSize: 12,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 8),

        // 2x2 Arabic Choice Grid
        GridView.count(
          crossAxisCount: 2,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 8,
          crossAxisSpacing: 8,
          childAspectRatio: 2.35,
          children: step.choices.map((c) {
            final answered = _clozeWasCorrect != null;
            final isRight = c == correctWord;
            final isPicked = c == _selectedClozeChoice;
            Color bg = const Color(0xFF10241D);
            Color border = Colors.white12;
            if (answered) {
              if (isRight) {
                bg = const Color(0xFF10B981).withValues(alpha: 0.25);
                border = const Color(0xFF10B981);
              } else if (isPicked) {
                bg = const Color(0xFFEF4444).withValues(alpha: 0.25);
                border = const Color(0xFFEF4444);
              }
            }
            return InkWell(
              borderRadius: BorderRadius.circular(13),
              onTap: answered ? null : () => _pickClozeChoice(c),
              child: Container(
                alignment: Alignment.center,
                padding: const EdgeInsets.symmetric(horizontal: 8),
                decoration: BoxDecoration(
                  color: bg,
                  borderRadius: BorderRadius.circular(13),
                  border: Border.all(color: border, width: 1.3),
                ),
                child: Directionality(
                  textDirection: TextDirection.rtl,
                  child: Text(
                    c,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 22,
                      fontFamily: 'HafsSmart',
                    ),
                  ),
                ),
              ),
            );
          }).toList(),
        ),

        if (_clozeWasCorrect != null) ...[
          const SizedBox(height: 12),
          FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: _clozeWasCorrect!
                  ? const Color(0xFF10B981)
                  : const Color(0xFFF59E0B),
              foregroundColor: const Color(0xFF022014),
              padding: const EdgeInsets.symmetric(vertical: 12),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            onPressed: _nextClozeStep,
            icon: Icon(
              _clozeIndex + 1 < _clozeSteps.length
                  ? Icons.arrow_forward_rounded
                  : Icons.check_circle_rounded,
              size: 18,
            ),
            label: Text(
              _clozeIndex + 1 < _clozeSteps.length
                  ? (_isId ? 'Ayat Berikutnya' : 'Next Ayah')
                  : (_isId ? 'Lihat Hasil Latihan' : 'See Results'),
              style: const TextStyle(fontWeight: FontWeight.w900),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildRabtView() {
    if (_rabtSteps.isEmpty) {
      return _emptyBox(
        _isId
            ? 'Pilih minimal 2 ayat berurutan untuk melatih Sambung Awal–Akhir Ayat.'
            : 'Select at least 2 consecutive ayahs for transition Rabt drill.',
      );
    }

    if (_rabtFinished) {
      final pct =
          ((_rabtCorrectCount / _rabtSteps.length) * 100).round().clamp(0, 100);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _finishCard(
            title: _isId
                ? 'Latihan Rabt Sambung Ayat Selesai!'
                : 'Rabt Transition Drill Complete!',
            scorePct: pct,
            detail: _isId
                ? 'Transisi benar $_rabtCorrectCount dari ${_rabtSteps.length} sambungan ayat.'
                : '$_rabtCorrectCount / ${_rabtSteps.length} verse transitions correct.',
            onRetry: _buildRabtSteps,
          ),
          if (_weakRabtAyahs.isNotEmpty) ...[
            const SizedBox(height: 10),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                foregroundColor: const Color(0xFFFBBF24),
                side: BorderSide(
                  color: const Color(0xFFF59E0B).withValues(alpha: 0.55),
                ),
                padding: const EdgeInsets.symmetric(vertical: 11),
              ),
              onPressed: () async {
                for (final a in _weakRabtAyahs.toSet()) {
                  await HafizSrsService.instance
                      .queueWeakAyahForTomorrow(widget.surah, a);
                }
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(
                        _isId
                            ? '✅ ${_weakRabtAyahs.toSet().length} titik sambungan ragu dimasukkan ke Muroja\'ah SRS!'
                            : '✅ Queued ${_weakRabtAyahs.toSet().length} weak transitions to SRS!',
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      backgroundColor: const Color(0xFF065F46),
                    ),
                  );
                }
              },
              icon: const Icon(Icons.event_repeat_rounded, size: 17),
              label: Text(
                _isId
                    ? 'Masukkan ${_weakRabtAyahs.toSet().length} Transisi Ragu ke Muroja\'ah'
                    : 'Queue ${_weakRabtAyahs.toSet().length} Weak Transitions to SRS',
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
            ),
          ],
        ],
      );
    }

    final step = _rabtSteps[_rabtIndex];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: const Color(0xFF0E251D),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: const Color(0xFF38BDF8).withValues(alpha: 0.42),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Text(
                    '${_isId ? "Akhir Ayat" : "End of Ayah"} ${step.promptAyah} → ${step.nextAyah}  (${_rabtIndex + 1}/${_rabtSteps.length})',
                    style: const TextStyle(
                      color: Color(0xFF38BDF8),
                      fontSize: 11.5,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  const Spacer(),
                  InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: () => unawaited(
                      _audio.play(
                        surah: widget.surah,
                        ayah: step.promptAyah,
                        continuous: false,
                      ),
                    ),
                    child: const Row(
                      children: [
                        Icon(
                          Icons.volume_up_rounded,
                          color: Color(0xFFFBBF24),
                          size: 16,
                        ),
                        SizedBox(width: 4),
                        Text(
                          'Qori',
                          style: TextStyle(
                            color: Color(0xFFFDE68A),
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Directionality(
                textDirection: TextDirection.rtl,
                child: Text(
                  '... ${step.promptEnding} ﴿${step.promptAyah}﴾',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 25,
                    height: 1.6,
                    fontFamily: 'HafsSmart',
                  ),
                ),
              ),
            ],
          ),
        ),

        const SizedBox(height: 12),
        Text(
          _isId
              ? 'Pilih sambungan awal Ayat ${step.nextAyah}:'
              : 'Pick the opening of Ayah ${step.nextAyah}:',
          style: const TextStyle(
            color: Color(0xFFCBD5E1),
            fontSize: 12,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 8),

        for (final choice in step.choices) ...[
          Builder(
            builder: (_) {
              final answered = _rabtWasCorrect != null;
              final isRight = choice == step.correctOpening;
              final isPicked = choice == _selectedRabtChoice;
              Color bg = const Color(0xFF10241D);
              Color border = Colors.white12;
              if (answered) {
                if (isRight) {
                  bg = const Color(0xFF10B981).withValues(alpha: 0.25);
                  border = const Color(0xFF10B981);
                } else if (isPicked) {
                  bg = const Color(0xFFEF4444).withValues(alpha: 0.25);
                  border = const Color(0xFFEF4444);
                }
              }
              return Padding(
                padding: const EdgeInsets.only(bottom: 7),
                child: InkWell(
                  borderRadius: BorderRadius.circular(13),
                  onTap: answered ? null : () => _pickRabtChoice(choice),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: bg,
                      borderRadius: BorderRadius.circular(13),
                      border: Border.all(color: border, width: 1.3),
                    ),
                    child: Directionality(
                      textDirection: TextDirection.rtl,
                      child: Text(
                        '$choice ...',
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 22,
                          height: 1.45,
                          fontFamily: 'HafsSmart',
                        ),
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ],

        if (_rabtWasCorrect != null) ...[
          const SizedBox(height: 6),
          FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: _rabtWasCorrect!
                  ? const Color(0xFF10B981)
                  : const Color(0xFFF59E0B),
              foregroundColor: const Color(0xFF022014),
              padding: const EdgeInsets.symmetric(vertical: 12),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            onPressed: _nextRabtStep,
            icon: Icon(
              _rabtIndex + 1 < _rabtSteps.length
                  ? Icons.arrow_forward_rounded
                  : Icons.check_circle_rounded,
              size: 18,
            ),
            label: Text(
              _rabtIndex + 1 < _rabtSteps.length
                  ? (_isId ? 'Sambungan Berikutnya' : 'Next Transition')
                  : (_isId ? 'Selesai Latihan Rabt' : 'Finish Rabt Drill'),
              style: const TextStyle(fontWeight: FontWeight.w900),
            ),
          ),
        ],
      ],
    );
  }

  Widget _levelChip(int level, String label) {
    final sel = _clozeLevel == level;
    return ChoiceChip(
      label: Text(
        label,
        style: TextStyle(
          color: sel ? const Color(0xFF022014) : Colors.white70,
          fontSize: 11,
          fontWeight: FontWeight.w800,
        ),
      ),
      selected: sel,
      selectedColor: const Color(0xFF10B981),
      backgroundColor: const Color(0xFF10241D),
      onSelected: (_) {
        setState(() => _clozeLevel = level);
        _buildClozeSteps();
      },
    );
  }

  Widget _buildClozeWordChip({
    required String word,
    required bool isTarget,
    required bool isHidden,
    required bool revealed,
  }) {
    if (!isHidden || (revealed && isTarget)) {
      return Container(
        padding: isTarget
            ? const EdgeInsets.symmetric(horizontal: 8, vertical: 2)
            : EdgeInsets.zero,
        decoration: isTarget
            ? BoxDecoration(
                color: const Color(0xFF10B981).withValues(alpha: 0.25),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: const Color(0xFF10B981)),
              )
            : null,
        child: Text(
          word,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 24,
            height: 1.55,
            fontFamily: 'HafsSmart',
          ),
        ),
      );
    }

    if (isTarget) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
        decoration: BoxDecoration(
          color: const Color(0xFFF59E0B).withValues(alpha: 0.22),
          borderRadius: BorderRadius.circular(9),
          border: Border.all(color: const Color(0xFFF59E0B), width: 1.6),
        ),
        child: const Text(
          '؟',
          style: TextStyle(
            color: Color(0xFFFBBF24),
            fontSize: 22,
            fontWeight: FontWeight.w900,
          ),
        ),
      );
    }

    return Container(
      width: 42,
      height: 28,
      margin: const EdgeInsets.symmetric(vertical: 5),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(7),
        border: Border.all(color: Colors.white12),
      ),
    );
  }

  Widget _emptyBox(String msg) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: const Color(0xFF0E1F19),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.white12),
      ),
      child: Text(
        msg,
        textAlign: TextAlign.center,
        style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 12.5),
      ),
    );
  }

  Widget _finishCard({
    required String title,
    required int scorePct,
    required String detail,
    required VoidCallback onRetry,
  }) {
    final col = scorePct >= 85
        ? const Color(0xFF10B981)
        : (scorePct >= 60 ? const Color(0xFFF59E0B) : const Color(0xFFEF4444));
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF0E2920), Color(0xFF091712)],
        ),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: col.withValues(alpha: 0.55)),
      ),
      child: Column(
        children: [
          Icon(Icons.emoji_events_rounded, color: col, size: 34),
          const SizedBox(height: 6),
          Text(
            title,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 15,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            '$scorePct%',
            style: TextStyle(
              color: col,
              fontSize: 38,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            detail,
            textAlign: TextAlign.center,
            style: const TextStyle(color: Color(0xFFCBD5E1), fontSize: 12),
          ),
          const SizedBox(height: 14),
          FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFF10B981),
              foregroundColor: const Color(0xFF022014),
            ),
            onPressed: onRetry,
            icon: const Icon(Icons.refresh_rounded, size: 17),
            label: Text(
              _isId ? 'Ulangi Latihan Acak' : 'Practice Again',
              style: const TextStyle(fontWeight: FontWeight.w900),
            ),
          ),
        ],
      ),
    );
  }
}
