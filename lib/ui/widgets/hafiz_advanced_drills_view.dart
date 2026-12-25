import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../audio/quran_audio_service.dart';
import '../../core/app_state.dart';
import '../../core/hafiz_program_service.dart';
import '../../core/hafiz_srs_service.dart';
import '../../core/highlighting_controller.dart';
import '../../core/mutasyabihat_service.dart';
import '../../core/quran_study_service.dart' show QuranJuzCatalog;
import '../../core/quran_translation_service.dart';
import '../../mushaf/mushaf_provider.dart';

class _DrillPalette {
  final bool dark;
  const _DrillPalette._(this.dark);
  factory _DrillPalette.of() => _DrillPalette._(AppState.instance.isDarkMode);

  Color get cardBg => dark ? const Color(0xFF0E1F19) : Colors.white;
  Color get cardBgSoft =>
      dark ? const Color(0xFF0A1713) : const Color(0xFFF8FAFC);
  Color get boxBg => dark ? const Color(0xFF13261F) : const Color(0xFFFFFBEB);
  Color get ink => dark ? Colors.white : const Color(0xFF0F172A);
  Color get inkSub =>
      dark ? const Color(0xFFCBD5E1) : const Color(0xFF475569);
  Color get inkMuted =>
      dark ? const Color(0xFF94A3B8) : const Color(0xFF64748B);
  Color get borderSoft => dark ? Colors.white12 : const Color(0xFFE2E8F0);
  Color get amberText =>
      dark ? const Color(0xFFFDE68A) : const Color(0xFFB45309);
  Color get emeraldText =>
      dark ? const Color(0xFF34D399) : const Color(0xFF047857);
  Color get skyText =>
      dark ? const Color(0xFF38BDF8) : const Color(0xFF0284C7);
  Color get purpleText =>
      dark ? const Color(0xFFD8B4FE) : const Color(0xFF7E22CE);
  Color get redText =>
      dark ? const Color(0xFFFCA5A5) : const Color(0xFFDC2626);
  List<BoxShadow> get shadow => dark
      ? const []
      : [
          BoxShadow(
            color: const Color(0xFF0F172A).withValues(alpha: 0.05),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ];
}

// ══════════════════════════════════════════════════════════════════════════════
// 1. RADAR & DRILL AYAT MUTASYABIHAT (SIMILAR VERSES TRAP DETECTOR & QUIZ)
// ══════════════════════════════════════════════════════════════════════════════

class MutasyabihatDrillView extends StatefulWidget {
  final HighlightingController controller;
  final int surah;
  final int startAyah;
  final int endAyah;
  final VoidCallback? onDrillCompleted;

  const MutasyabihatDrillView({
    super.key,
    required this.controller,
    required this.surah,
    required this.startAyah,
    required this.endAyah,
    this.onDrillCompleted,
  });

  @override
  State<MutasyabihatDrillView> createState() => _MutasyabihatDrillViewState();
}

class _MutasyabihatDrillViewState extends State<MutasyabihatDrillView> {
  bool _quizMode = false;
  List<({int surah, int ayah, List<String> words, List<MutasyabihatMatch> matches})>
      _traps = [];
  List<MutasyabihatDrillItem> _quizItems = [];
  int _quizIdx = 0;
  int _quizCorrect = 0;
  String? _selectedChoice;
  bool? _wasCorrect;
  bool _quizFinished = false;

  bool get _isId => AppState.instance.isIndonesian;

  @override
  void initState() {
    super.initState();
    _rebuild();
  }

  @override
  void didUpdateWidget(covariant MutasyabihatDrillView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.surah != widget.surah ||
        oldWidget.startAyah != widget.startAyah ||
        oldWidget.endAyah != widget.endAyah) {
      _rebuild();
    }
  }

  void _rebuild() {
    final repo = widget.controller.repository;
    final svc = MutasyabihatService.instance;
    svc.ensureIndexed(repo);

    var traps = svc.scanBlockTraps(
      repo,
      surah: widget.surah,
      startAyah: widget.startAyah,
      endAyah: widget.endAyah,
      maxPerVerse: 4,
    );
    if (traps.isEmpty) {
      final totalA = QuranMetadata.getAyahCount(widget.surah).clamp(1, 286);
      traps = svc.scanBlockTraps(
        repo,
        surah: widget.surah,
        startAyah: 1,
        endAyah: math.min(totalA, 30),
        maxPerVerse: 3,
      );
    }
    final quiz = svc.generateDrillItems(
      repo,
      surah: widget.surah,
      startAyah: widget.startAyah,
      endAyah: widget.endAyah,
      maxItems: 6,
    );

    setState(() {
      _traps = traps;
      _quizItems = quiz;
      _quizIdx = 0;
      _quizCorrect = 0;
      _selectedChoice = null;
      _wasCorrect = null;
      _quizFinished = false;
    });
  }

  String _surahName(int s) => QuranMetadata.getSurahNameEnglish(s);

  @override
  Widget build(BuildContext context) {
    final p = _DrillPalette.of();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Header + Mode Switch (Radar Side-by-Side vs Kuis Jebakan)
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: p.cardBg,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: const Color(0xFFF59E0B).withValues(alpha: 0.4),
              width: 1.3,
            ),
            boxShadow: p.shadow,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.compare_arrows_rounded,
                      color: Color(0xFFF59E0B), size: 20),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _isId
                          ? '⚠️ Radar & Drill Mutasyabihat (Offline)'
                          : '⚠️ Mutasyabihat Similar-Verse Radar',
                      style: TextStyle(
                        color: p.ink,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF59E0B)
                          .withValues(alpha: p.dark ? 0.18 : 0.14),
                      borderRadius: BorderRadius.circular(99),
                    ),
                    child: Text(
                      '${_traps.length} ${_isId ? "Ayat Mirip" : "Traps"}',
                      style: TextStyle(
                        color: p.amberText,
                        fontSize: 10.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                _isId
                    ? 'Deteksi otomatis ayat mirip lintas 114 surat (Awal, Akhir/Khawatim & Redaksi). Kata pembeda disorot warna kuning agar tidak terpeleset surat lain.'
                    : 'Offline cross-surah similar verse detector. Differentiating words are highlighted in amber to prevent slipping into another Surah.',
                style: TextStyle(color: p.inkMuted, fontSize: 11.5),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: ChoiceChip(
                      label: Center(
                        child: Text(
                          _isId ? '🔍 Radar Perbandingan' : '🔍 Side-by-Side',
                          style: TextStyle(
                              color: !_quizMode ? Colors.white : p.inkSub,
                              fontSize: 11.5,
                              fontWeight: FontWeight.w800),
                        ),
                      ),
                      selected: !_quizMode,
                      backgroundColor: p.cardBgSoft,
                      selectedColor: const Color(0xFFF59E0B),
                      onSelected: (_) => setState(() => _quizMode = false),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: ChoiceChip(
                      label: Center(
                        child: Text(
                          _isId
                              ? '🎯 Kuis Jebakan (${_quizItems.length})'
                              : '🎯 Trap Quiz (${_quizItems.length})',
                          style: TextStyle(
                              color: _quizMode ? Colors.white : p.inkSub,
                              fontSize: 11.5,
                              fontWeight: FontWeight.w800),
                        ),
                      ),
                      selected: _quizMode,
                      backgroundColor: p.cardBgSoft,
                      selectedColor: const Color(0xFF10B981),
                      onSelected: (_) => setState(() => _quizMode = true),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        if (_quizMode) _buildQuizBody(p) else _buildRadarList(p),
      ],
    );
  }

  Widget _buildRadarList(_DrillPalette p) {
    if (_traps.isEmpty) {
      return Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: p.cardBg,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: p.borderSoft),
          boxShadow: p.shadow,
        ),
        child: Text(
          _isId
              ? '✅ Tidak ditemukan ayat mutasyabihat rawan pada rentang ini. Coba surat panjang seperti Al-Baqarah, Al-A\'raf, atau Asy-Syu\'ara\'.'
              : '✅ No high-similarity Mutasyabihat traps found in this block. Try longer surahs like Al-Baqarah or Ash-Shu\'ara.',
          style: TextStyle(color: p.inkSub, fontSize: 12.5),
          textAlign: TextAlign.center,
        ),
      );
    }

    return Column(
      children: [
        for (final entry in _traps)
          Container(
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.all(13),
            decoration: BoxDecoration(
              color: p.cardBg,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: const Color(0xFFF59E0B).withValues(alpha: 0.35),
              ),
              boxShadow: p.shadow,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: const Color(0xFF10B981)
                            .withValues(alpha: p.dark ? 0.2 : 0.12),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        'QS ${entry.surah}. ${_surahName(entry.surah)}:${entry.ayah}',
                        style: TextStyle(
                          color: p.emeraldText,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                    const Spacer(),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      tooltip: _isId ? 'Dengar Ayat' : 'Play Ayah',
                      onPressed: () => unawaited(QuranAudioService.instance
                          .play(surah: entry.surah, ayah: entry.ayah, continuous: false)),
                      icon: Icon(Icons.volume_up_rounded,
                          size: 18, color: p.emeraldText),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                _buildDiffWordWrap(
                  p,
                  entry.words,
                  sharedIndices: entry.matches.first.sourceSharedWordIndices,
                  uniqueColor: p.emeraldText,
                ),
                Divider(color: p.borderSoft, height: 18),
                for (final match in entry.matches.take(3)) ...[
                  Row(
                    children: [
                      const Icon(Icons.warning_amber_rounded,
                          size: 14, color: Color(0xFFF59E0B)),
                      const SizedBox(width: 5),
                      Expanded(
                        child: Text(
                          'QS ${match.surah}. ${_surahName(match.surah)}:${match.ayah} • ${match.kindLabel(isId: _isId)} (${(match.similarity * 100).round()}%)',
                          style: TextStyle(
                            color: p.amberText,
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        onPressed: () => unawaited(QuranAudioService.instance
                            .play(surah: match.surah, ayah: match.ayah, continuous: false)),
                        icon: const Icon(Icons.play_circle_outline_rounded,
                            size: 17, color: Color(0xFFF59E0B)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  _buildDiffWordWrap(
                    p,
                    match.words,
                    sharedIndices: match.targetSharedWordIndices,
                    uniqueColor: p.amberText,
                  ),
                  const SizedBox(height: 8),
                ],
              ],
            ),
          ),
      ],
    );
  }

  Widget _buildDiffWordWrap(
    _DrillPalette p,
    List<String> words, {
    required Set<int> sharedIndices,
    required Color uniqueColor,
  }) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Wrap(
        spacing: 5,
        runSpacing: 4,
        children: [
          for (int i = 0; i < words.length; i++)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
              decoration: sharedIndices.contains(i)
                  ? null
                  : BoxDecoration(
                      color: uniqueColor.withValues(alpha: p.dark ? 0.16 : 0.12),
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(
                          color: uniqueColor.withValues(alpha: 0.5)),
                    ),
              child: Text(
                words[i],
                style: TextStyle(
                  fontFamily: 'HafsSmart',
                  fontSize: 21,
                  height: 1.5,
                  color: sharedIndices.contains(i) ? p.inkSub : uniqueColor,
                  fontWeight: sharedIndices.contains(i)
                      ? FontWeight.w400
                      : FontWeight.w700,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildQuizBody(_DrillPalette p) {
    if (_quizItems.isEmpty) {
      return Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: p.cardBg,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: p.borderSoft),
        ),
        child: Text(
          _isId
              ? 'Belum cukup pasangan Mutasyabihat pada surat ini untuk kuis. Pilih surat lain seperti Al-Baqarah, Al-A\'raf, atau Ar-Rahman.'
              : 'Not enough Mutasyabihat pairs in this Surah for quiz mode.',
          style: TextStyle(color: p.inkSub, fontSize: 12),
          textAlign: TextAlign.center,
        ),
      );
    }

    if (_quizFinished) {
      final pct = ((_quizCorrect / _quizItems.length) * 100).round();
      return Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: p.cardBg,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: const Color(0xFF10B981), width: 1.4),
          boxShadow: p.shadow,
        ),
        child: Column(
          children: [
            Text(
              '🎯 $pct%',
              style: TextStyle(
                color: p.emeraldText,
                fontSize: 32,
                fontWeight: FontWeight.w900,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              _isId
                  ? 'Benar $_quizCorrect / ${_quizItems.length} jebakan Mutasyabihat!'
                  : 'Passed $_quizCorrect / ${_quizItems.length} Mutasyabihat traps!',
              style: TextStyle(
                  color: p.ink, fontSize: 14, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 12),
            FilledButton.icon(
              style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFF10B981),
                  foregroundColor: Colors.white),
              onPressed: _rebuild,
              icon: const Icon(Icons.replay_rounded, size: 17),
              label: Text(_isId ? 'Ulangi Kuis' : 'Retry Quiz'),
            ),
          ],
        ),
      );
    }

    final item = _quizItems[_quizIdx];
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: p.cardBg,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
            color: const Color(0xFFF59E0B).withValues(alpha: 0.45), width: 1.3),
        boxShadow: p.shadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Text(
                _isId
                    ? 'Soal ${_quizIdx + 1}/${_quizItems.length} • Target: ${_surahName(item.targetSurah)}:${item.targetAyah}'
                    : 'Q ${_quizIdx + 1}/${_quizItems.length} • Target: ${_surahName(item.targetSurah)}:${item.targetAyah}',
                style: TextStyle(
                  color: p.emeraldText,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const Spacer(),
              Text(
                _isId
                    ? 'Jebakan: ${_surahName(item.trapSurah)}:${item.trapAyah}'
                    : 'Trap: ${_surahName(item.trapSurah)}:${item.trapAyah}',
                style: TextStyle(
                  color: p.amberText,
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            _isId
                ? 'Pilih sambungan yang TEPAT khusus untuk QS ${_surahName(item.targetSurah)} ayat ${item.targetAyah}:'
                : 'Choose the EXACT continuation for ${_surahName(item.targetSurah)} ayah ${item.targetAyah}:',
            style: TextStyle(color: p.inkSub, fontSize: 12),
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: p.boxBg,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: p.borderSoft),
            ),
            child: Directionality(
              textDirection: TextDirection.rtl,
              child: Text(
                item.sharedCueText,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontFamily: 'HafsSmart',
                  fontSize: 23,
                  color: p.ink,
                  height: 1.6,
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          for (final choice in item.choices)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: _selectedChoice != null
                    ? null
                    : () {
                        HapticFeedback.selectionClick();
                        final ok = choice == item.correctContinuation;
                        setState(() {
                          _selectedChoice = choice;
                          _wasCorrect = ok;
                          if (ok) _quizCorrect++;
                        });
                      },
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  decoration: BoxDecoration(
                    color: _selectedChoice == null
                        ? p.cardBgSoft
                        : (choice == item.correctContinuation
                            ? const Color(0xFF10B981)
                                .withValues(alpha: p.dark ? 0.24 : 0.16)
                            : (_selectedChoice == choice
                                ? const Color(0xFFEF4444)
                                    .withValues(alpha: p.dark ? 0.24 : 0.16)
                                : p.cardBgSoft)),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: _selectedChoice == null
                          ? p.borderSoft
                          : (choice == item.correctContinuation
                              ? const Color(0xFF10B981)
                              : (_selectedChoice == choice
                                  ? const Color(0xFFEF4444)
                                  : p.borderSoft)),
                    ),
                  ),
                  child: Directionality(
                    textDirection: TextDirection.rtl,
                    child: Text(
                      choice,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontFamily: 'HafsSmart',
                        fontSize: 20,
                        color: p.ink,
                        height: 1.5,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          if (_selectedChoice != null) ...[
            const SizedBox(height: 6),
            Text(
              _wasCorrect == true
                  ? (_isId
                      ? '✅ Tepat! Tidak terpeleset ke ${_surahName(item.trapSurah)}:${item.trapAyah}.'
                      : '✅ Exact! Avoided slipping into ${_surahName(item.trapSurah)}:${item.trapAyah}.')
                  : (_isId
                      ? '⚠️ Hati-hati! Perhatikan bedanya dengan ${_surahName(item.trapSurah)}:${item.trapAyah}.'
                      : '⚠️ Watch out! Compare carefully with ${_surahName(item.trapSurah)}:${item.trapAyah}.'),
              style: TextStyle(
                color: _wasCorrect == true ? p.emeraldText : p.amberText,
                fontSize: 12,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 8),
            FilledButton(
              style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFF10B981),
                  foregroundColor: Colors.white),
              onPressed: () {
                if (_quizIdx + 1 >= _quizItems.length) {
                  setState(() => _quizFinished = true);
                  unawaited(
                      HafizProgramService.instance.setStepDone(tikrar: true));
                  widget.onDrillCompleted?.call();
                } else {
                  setState(() {
                    _quizIdx++;
                    _selectedChoice = null;
                    _wasCorrect = null;
                  });
                }
              },
              child: Text(_quizIdx + 1 >= _quizItems.length
                  ? (_isId ? 'Lihat Skor' : 'See Score')
                  : (_isId ? 'Soal Berikutnya' : 'Next Question')),
            ),
          ],
        ],
      ),
    );
  }
}

// ══════════════════════════════════════════════════════════════════════════════
// 2. FOTOGRAFI MUSHAF (GHOST 15-BARIS & AWA'ILUSH SHAFAHAH)
// ══════════════════════════════════════════════════════════════════════════════

class MushafPhotographyDrillView extends StatefulWidget {
  final HighlightingController controller;
  final int surah;
  final int startAyah;
  final Future<void> Function(int surah, int ayah)? onOpenBlurAtAyah;

  const MushafPhotographyDrillView({
    super.key,
    required this.controller,
    required this.surah,
    required this.startAyah,
    this.onOpenBlurAtAyah,
  });

  @override
  State<MushafPhotographyDrillView> createState() =>
      _MushafPhotographyDrillViewState();
}

class _MushafPhotographyDrillViewState
    extends State<MushafPhotographyDrillView> {
  int _subMode = 0; // 0 = Ghost 15-Baris, 1 = Awa'ilush Shafahah, 2 = Kuis Lokasi
  late int _page;
  final Set<int> _revealedSlots = {};
  final Set<int> _revealedAwailPages = {};
  String? _posGuessZone; // 'top' | 'mid' | 'bot'
  String? _posGuessSide; // 'right' | 'left'

  bool get _isId => AppState.instance.isIndonesian;

  @override
  void initState() {
    super.initState();
    _page = _resolveInitialPage();
  }

  @override
  void didUpdateWidget(covariant MushafPhotographyDrillView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.surah != widget.surah ||
        oldWidget.startAyah != widget.startAyah) {
      setState(() {
        _page = _resolveInitialPage();
        _revealedSlots.clear();
        _posGuessZone = null;
        _posGuessSide = null;
      });
    }
  }

  int _resolveInitialPage() {
    final p = MushafProvider.instance
        .getPageForAyah(widget.surah, widget.startAyah);
    if (p != null && p >= 1 && p <= 604) return p;
    // Fallback via Juz catalog mapping
    for (final j in QuranJuzCatalog.getAllJuz().reversed) {
      if (widget.surah >= j.startSurah) return j.startPage;
    }
    return 1;
  }

  List<({int surah, int ayah, String text})> _versesForPage(int page) {
    final range = MushafProvider.instance.getPageRange(page);
    final list = <({int surah, int ayah, String text})>[];
    if (range != null) {
      final (s1, a1) = range.first;
      final (s2, a2) = range.last;
      for (int s = s1; s <= s2; s++) {
        final maxA = QuranMetadata.getAyahCount(s).clamp(1, 286);
        final start = s == s1 ? a1 : 1;
        final end = s == s2 ? a2 : maxA;
        for (int a = start; a <= end; a++) {
          final v = widget.controller.repository.getVerse(s, a);
          if (v != null && v.uthmaniWords.isNotEmpty) {
            list.add((surah: s, ayah: a, text: v.uthmaniWords.join(' ')));
          }
        }
      }
      if (list.isNotEmpty) return list;
    }
    // Fallback when Mushaf atlas is not yet mounted (e.g. unit tests)
    final maxA = QuranMetadata.getAyahCount(widget.surah).clamp(1, 286);
    final endA = math.min(maxA, widget.startAyah + 7);
    for (int a = widget.startAyah; a <= endA; a++) {
      final v = widget.controller.repository.getVerse(widget.surah, a);
      if (v != null && v.uthmaniWords.isNotEmpty) {
        list.add((surah: widget.surah, ayah: a, text: v.uthmaniWords.join(' ')));
      }
    }
    return list;
  }

  @override
  Widget build(BuildContext context) {
    final p = _DrillPalette.of();
    final bool isRightPage = _page.isOdd; // Madinah mushaf: odd = right, even = left
    final int juz = MushafProvider.instance.getJuzForPage(_page);
    final verses = _versesForPage(_page);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: p.cardBg,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
                color: const Color(0xFF0EA5E9).withValues(alpha: 0.4),
                width: 1.3),
            boxShadow: p.shadow,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.grid_view_rounded, color: p.skyText, size: 19),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _isId
                          ? '📸 Fotografi Mushaf & Awa\'ilush Shafahah'
                          : '📸 Mushaf Photography & Page Openings',
                      style: TextStyle(
                        color: p.ink,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    onPressed: _page > 1
                        ? () => setState(() {
                              _page--;
                              _revealedSlots.clear();
                              _posGuessZone = null;
                              _posGuessSide = null;
                            })
                        : null,
                    icon: Icon(Icons.chevron_left_rounded, color: p.ink),
                  ),
                  Expanded(
                    child: Text(
                      _isId
                          ? 'Halaman $_page • Juz $juz • ${isRightPage ? "Sisi Kanan (Ganjil)" : "Sisi Kiri (Genap)"}'
                          : 'Page $_page • Juz $juz • ${isRightPage ? "Right Page (Odd)" : "Left Page (Even)"}',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: p.skyText,
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    onPressed: _page < 604
                        ? () => setState(() {
                              _page++;
                              _revealedSlots.clear();
                              _posGuessZone = null;
                              _posGuessSide = null;
                            })
                        : null,
                    icon: Icon(Icons.chevron_right_rounded, color: p.ink),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    ChoiceChip(
                      label: Text(_isId ? 'Ghost 15 Baris' : 'Ghost 15 Lines',
                          style: TextStyle(
                              fontSize: 11,
                              color: _subMode == 0 ? Colors.white : p.inkSub,
                              fontWeight: FontWeight.w800)),
                      selected: _subMode == 0,
                      backgroundColor: p.cardBgSoft,
                      selectedColor: const Color(0xFF0EA5E9),
                      onSelected: (_) => setState(() => _subMode = 0),
                    ),
                    const SizedBox(width: 6),
                    ChoiceChip(
                      label: Text(
                          _isId ? 'Awa\'ilush Shafahah' : 'Page Openings',
                          style: TextStyle(
                              fontSize: 11,
                              color: _subMode == 1 ? Colors.white : p.inkSub,
                              fontWeight: FontWeight.w800)),
                      selected: _subMode == 1,
                      backgroundColor: p.cardBgSoft,
                      selectedColor: const Color(0xFF10B981),
                      onSelected: (_) => setState(() => _subMode = 1),
                    ),
                    const SizedBox(width: 6),
                    ChoiceChip(
                      label: Text(_isId ? 'Kuis Posisi Ayat' : 'Spatial Quiz',
                          style: TextStyle(
                              fontSize: 11,
                              color: _subMode == 2 ? Colors.white : p.inkSub,
                              fontWeight: FontWeight.w800)),
                      selected: _subMode == 2,
                      backgroundColor: p.cardBgSoft,
                      selectedColor: const Color(0xFFF59E0B),
                      onSelected: (_) => setState(() {
                        _subMode = 2;
                        _posGuessZone = null;
                        _posGuessSide = null;
                      }),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        if (_subMode == 0)
          _buildGhostPageView(p, verses)
        else if (_subMode == 1)
          _buildAwailView(p)
        else
          _buildSpatialQuizView(p, verses, isRightPage),
      ],
    );
  }

  Widget _buildGhostPageView(
      _DrillPalette p, List<({int surah, int ayah, String text})> verses) {
    final bool allRevealed =
        verses.isNotEmpty && _revealedSlots.length >= verses.length;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: p.cardBg,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: p.borderSoft),
        boxShadow: p.shadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  _isId
                      ? 'Ketuk tiap slot dari atas ke bawah setelah melafalkan dari ingatan visual (K1 Atas → K4 Bawah):'
                      : 'Tap each slot top-to-bottom after recalling visually from memory:',
                  style: TextStyle(color: p.inkMuted, fontSize: 11.5),
                ),
              ),
              TextButton(
                onPressed: () {
                  setState(() {
                    if (allRevealed) {
                      _revealedSlots.clear();
                    } else {
                      for (int i = 0; i < verses.length; i++) {
                        _revealedSlots.add(i);
                      }
                    }
                  });
                },
                child: Text(allRevealed
                    ? (_isId ? 'Tutup Semua' : 'Hide All')
                    : (_isId ? 'Buka Semua' : 'Reveal All')),
              ),
            ],
          ),
          const SizedBox(height: 8),
          for (int i = 0; i < verses.length; i++)
            Builder(builder: (_) {
              final v = verses[i];
              final revealed = _revealedSlots.contains(i);
              final frac = verses.length <= 1 ? 0.0 : i / (verses.length - 1);
              final kBlock = frac < 0.25
                  ? ('K1', const Color(0xFF10B981))
                  : (frac < 0.50
                      ? ('K2', const Color(0xFF0EA5E9))
                      : (frac < 0.75
                          ? ('K3', const Color(0xFFF59E0B))
                          : ('K4', const Color(0xFFA855F7))));
              return Padding(
                padding: const EdgeInsets.only(bottom: 7),
                child: InkWell(
                  borderRadius: BorderRadius.circular(10),
                  onTap: () {
                    HapticFeedback.selectionClick();
                    setState(() {
                      if (revealed) {
                        _revealedSlots.remove(i);
                      } else {
                        _revealedSlots.add(i);
                      }
                    });
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 10, vertical: 9),
                    decoration: BoxDecoration(
                      color: revealed
                          ? p.boxBg
                          : kBlock.$2.withValues(alpha: p.dark ? 0.08 : 0.07),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: revealed
                            ? kBlock.$2.withValues(alpha: 0.55)
                            : kBlock.$2.withValues(alpha: 0.25),
                      ),
                    ),
                    child: Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: kBlock.$2
                                .withValues(alpha: p.dark ? 0.22 : 0.14),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            '${kBlock.$1} • ${v.ayah}',
                            style: TextStyle(
                              color: kBlock.$2,
                              fontSize: 10,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: revealed
                              ? Directionality(
                                  textDirection: TextDirection.rtl,
                                  child: Text(
                                    v.text,
                                    style: TextStyle(
                                      fontFamily: 'HafsSmart',
                                      fontSize: 20,
                                      color: p.ink,
                                      height: 1.5,
                                    ),
                                  ),
                                )
                              : Text(
                                  _isId
                                      ? 'Ketuk untuk buka ayat di posisi ${kBlock.$1} (${QuranMetadata.getSurahNameEnglish(v.surah)}:${v.ayah})'
                                      : 'Tap to reveal ${kBlock.$1} slot (${QuranMetadata.getSurahNameEnglish(v.surah)}:${v.ayah})',
                                  style: TextStyle(
                                      color: p.inkMuted,
                                      fontSize: 11.5,
                                      fontStyle: FontStyle.italic),
                                ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            }),
        ],
      ),
    );
  }

  Widget _buildAwailView(_DrillPalette p) {
    final pages = [
      for (int pg = _page; pg <= math.min(604, _page + 4); pg++) pg,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          _isId
              ? '🔑 Metode Yanbu\'a / Kudus: hafalkan baris pertama & terakhir tiap halaman 604 Mushaf Madinah sebagai jangkar perpindahan halaman.'
              : '🔑 Memorize the first and last verses of consecutive Madinah Mushaf pages as visual page anchors.',
          style: TextStyle(color: p.inkMuted, fontSize: 11.5),
        ),
        const SizedBox(height: 8),
        for (final pg in pages)
          Builder(builder: (_) {
            final verses = _versesForPage(pg);
            final first = verses.isNotEmpty ? verses.first : null;
            final last = verses.length > 1 ? verses.last : first;
            final shown = _revealedAwailPages.contains(pg);
            return Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: p.cardBg,
                borderRadius: BorderRadius.circular(13),
                border: Border.all(
                    color: const Color(0xFF10B981).withValues(alpha: 0.3)),
                boxShadow: p.shadow,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Text(
                        'Hal. $pg (${pg.isOdd ? (_isId ? "Kanan" : "Right") : (_isId ? "Kiri" : "Left")})',
                        style: TextStyle(
                          color: p.emeraldText,
                          fontSize: 12,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                      const Spacer(),
                      TextButton(
                        onPressed: () {
                          setState(() {
                            if (shown) {
                              _revealedAwailPages.remove(pg);
                            } else {
                              _revealedAwailPages.add(pg);
                            }
                          });
                        },
                        child: Text(shown
                            ? (_isId ? 'Tutup' : 'Hide')
                            : (_isId ? 'Buka Awal & Akhir' : 'Reveal')),
                      ),
                    ],
                  ),
                  if (shown && first != null) ...[
                    Text(
                      _isId
                          ? '⬆️ Kepala Halaman (${QuranMetadata.getSurahNameEnglish(first.surah)}:${first.ayah}):'
                          : '⬆️ Page Top (${QuranMetadata.getSurahNameEnglish(first.surah)}:${first.ayah}):',
                      style: TextStyle(
                          color: p.skyText,
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700),
                    ),
                    Directionality(
                      textDirection: TextDirection.rtl,
                      child: Text(
                        first.text,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: 'HafsSmart',
                          fontSize: 19,
                          color: p.ink,
                          height: 1.5,
                        ),
                      ),
                    ),
                    if (last != null && last != first) ...[
                      const SizedBox(height: 6),
                      Text(
                        _isId
                            ? '⬇️ Ekor Halaman (${QuranMetadata.getSurahNameEnglish(last.surah)}:${last.ayah}):'
                            : '⬇️ Page Bottom (${QuranMetadata.getSurahNameEnglish(last.surah)}:${last.ayah}):',
                        style: TextStyle(
                            color: p.amberText,
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700),
                      ),
                      Directionality(
                        textDirection: TextDirection.rtl,
                        child: Text(
                          last.text,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: 'HafsSmart',
                            fontSize: 19,
                            color: p.inkSub,
                            height: 1.5,
                          ),
                        ),
                      ),
                    ],
                  ] else
                    Text(
                      _isId
                          ? 'Sebutkan kepala & ekor halaman $pg dari ingatan, lalu ketuk Buka.'
                          : 'Recite the top & bottom of page $pg from memory, then tap Reveal.',
                      style: TextStyle(
                          color: p.inkMuted,
                          fontSize: 11.5,
                          fontStyle: FontStyle.italic),
                    ),
                ],
              ),
            );
          }),
      ],
    );
  }

  Widget _buildSpatialQuizView(
    _DrillPalette p,
    List<({int surah, int ayah, String text})> verses,
    bool isRightPage,
  ) {
    if (verses.isEmpty) return const SizedBox.shrink();
    final target = verses[verses.length ~/ 2];
    final frac = MushafProvider.instance
        .getAyahVerticalFraction(_page, target.surah, target.ayah);
    final actualZone = frac < 0.34 ? 'top' : (frac < 0.68 ? 'mid' : 'bot');
    final actualSide = isRightPage ? 'right' : 'left';
    final answered = _posGuessZone != null && _posGuessSide != null;
    final bothRight =
        answered && _posGuessZone == actualZone && _posGuessSide == actualSide;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: p.cardBg,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
            color: const Color(0xFFF59E0B).withValues(alpha: 0.4), width: 1.3),
        boxShadow: p.shadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            _isId
                ? '🧭 Di manakah letak ayat ini pada Mushaf Madinah 15 Baris?'
                : '🧭 Where is this ayah located on the 15-line Madinah Mushaf?',
            style: TextStyle(
                color: p.amberText,
                fontSize: 12.5,
                fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: p.boxBg,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: p.borderSoft),
            ),
            child: Directionality(
              textDirection: TextDirection.rtl,
              child: Text(
                target.text,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontFamily: 'HafsSmart',
                  fontSize: 22,
                  color: p.ink,
                  height: 1.6,
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          Text(_isId ? '1. Sisi Halaman:' : '1. Page Side:',
              style: TextStyle(color: p.inkSub, fontSize: 11.5)),
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                child: ChoiceChip(
                  label: Center(
                      child: Text(
                    _isId ? 'Kanan (Ganjil)' : 'Right (Odd)',
                    style: TextStyle(
                        color:
                            _posGuessSide == 'right' ? Colors.white : p.inkSub,
                        fontWeight: FontWeight.w800),
                  )),
                  selected: _posGuessSide == 'right',
                  backgroundColor: p.cardBgSoft,
                  selectedColor: const Color(0xFF0EA5E9),
                  onSelected: (_) => setState(() => _posGuessSide = 'right'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: ChoiceChip(
                  label: Center(
                      child: Text(
                    _isId ? 'Kiri (Genap)' : 'Left (Even)',
                    style: TextStyle(
                        color:
                            _posGuessSide == 'left' ? Colors.white : p.inkSub,
                        fontWeight: FontWeight.w800),
                  )),
                  selected: _posGuessSide == 'left',
                  backgroundColor: p.cardBgSoft,
                  selectedColor: const Color(0xFF0EA5E9),
                  onSelected: (_) => setState(() => _posGuessSide = 'left'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(_isId ? '2. Zona Vertikal:' : '2. Vertical Zone:',
              style: TextStyle(color: p.inkSub, fontSize: 11.5)),
          const SizedBox(height: 6),
          Row(
            children: [
              for (final z in [
                ('top', _isId ? 'Atas' : 'Top'),
                ('mid', _isId ? 'Tengah' : 'Middle'),
                ('bot', _isId ? 'Bawah' : 'Bottom'),
              ])
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(
                      label: Center(
                          child: Text(
                        z.$2,
                        style: TextStyle(
                            color: _posGuessZone == z.$1
                                ? Colors.white
                                : p.inkSub,
                            fontWeight: FontWeight.w800),
                      )),
                      selected: _posGuessZone == z.$1,
                      backgroundColor: p.cardBgSoft,
                      selectedColor: const Color(0xFF10B981),
                      onSelected: (_) => setState(() => _posGuessZone = z.$1),
                    ),
                  ),
                ),
            ],
          ),
          if (answered) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: (bothRight
                        ? const Color(0xFF10B981)
                        : const Color(0xFFF59E0B))
                    .withValues(alpha: p.dark ? 0.16 : 0.12),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                bothRight
                    ? (_isId
                        ? '✅ Tepat! Fotografi Mushaf Anda tajam (Hal. $_page • ${isRightPage ? "Kanan" : "Kiri"} • ${actualZone == "top" ? "Atas" : actualZone == "mid" ? "Tengah" : "Bawah"}).'
                        : '✅ Spot on! Page $_page.')
                    : (_isId
                        ? '📍 Posisi sebenarnya: Halaman $_page • Sisi ${isRightPage ? "Kanan" : "Kiri"} • Zona ${actualZone == "top" ? "Atas" : actualZone == "mid" ? "Tengah" : "Bawah"}.'
                        : '📍 Actual location: Page $_page • ${isRightPage ? "Right" : "Left"} • $actualZone.'),
                style: TextStyle(
                  color: bothRight ? p.emeraldText : p.amberText,
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

// ══════════════════════════════════════════════════════════════════════════════
// 3. METODE YADAIN / KAUNY (PETA ALUR MAKNA & RECALL DARI ARTI -> AYAT)
// ══════════════════════════════════════════════════════════════════════════════

class YadainMeaningRecallView extends StatefulWidget {
  final HighlightingController controller;
  final int surah;
  final int startAyah;
  final int endAyah;
  final Future<void> Function(int surah, int ayah)? onOpenBlurAtAyah;

  const YadainMeaningRecallView({
    super.key,
    required this.controller,
    required this.surah,
    required this.startAyah,
    required this.endAyah,
    this.onOpenBlurAtAyah,
  });

  @override
  State<YadainMeaningRecallView> createState() =>
      _YadainMeaningRecallViewState();
}

class _YadainMeaningRecallViewState extends State<YadainMeaningRecallView> {
  final Map<int, String> _translations = {};
  final Set<int> _revealedAyahs = {};
  final Set<int> _hintFirstWordAyahs = {};
  bool _loading = true;

  bool get _isId => AppState.instance.isIndonesian;

  @override
  void initState() {
    super.initState();
    unawaited(_loadTranslations());
  }

  @override
  void didUpdateWidget(covariant YadainMeaningRecallView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.surah != widget.surah ||
        oldWidget.startAyah != widget.startAyah ||
        oldWidget.endAyah != widget.endAyah) {
      unawaited(_loadTranslations());
    }
  }

  Future<void> _loadTranslations() async {
    setState(() {
      _loading = true;
      _translations.clear();
      _revealedAyahs.clear();
      _hintFirstWordAyahs.clear();
    });
    final maxA = QuranMetadata.getAyahCount(widget.surah).clamp(1, 286);
    final sA = widget.startAyah.clamp(1, maxA);
    final eA = widget.endAyah.clamp(sA, math.min(maxA, sA + 9));
    for (int a = sA; a <= eA; a++) {
      try {
        final t = await QuranTranslationService.instance
            .getTranslation(widget.surah, a);
        if (t != null && t.trim().isNotEmpty) {
          _translations[a] = t.trim();
        }
      } catch (_) {}
    }
    if (mounted) {
      setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = _DrillPalette.of();
    final maxA = QuranMetadata.getAyahCount(widget.surah).clamp(1, 286);
    final sA = widget.startAyah.clamp(1, maxA);
    final eA = widget.endAyah.clamp(sA, math.min(maxA, sA + 9));
    final ayahs = [for (int a = sA; a <= eA; a++) a];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: p.cardBg,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
                color: const Color(0xFFA855F7).withValues(alpha: 0.45),
                width: 1.3),
            boxShadow: p.shadow,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.auto_stories_rounded,
                      color: p.purpleText, size: 19),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _isId
                          ? '🧠 Metode Yadain / Kauny (Makna → Lafadz)'
                          : '🧠 Yadain / Kauny (Meaning → Arabic Recall)',
                      style: TextStyle(
                        color: p.ink,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                _isId
                    ? 'Baca alur maknanya terlebih dahulu lalu lafalkan ayat Arabnya dari ingatan. Mengikat makna membuat hafalan 2× lebih sulit lupa!'
                    : 'Read the meaning storyline first, then recite the Arabic verse from memory to anchor retention through comprehension.',
                style: TextStyle(color: p.inkMuted, fontSize: 11.5),
              ),
              if (widget.onOpenBlurAtAyah != null) ...[
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: p.purpleText,
                    side: BorderSide(
                        color: const Color(0xFFA855F7).withValues(alpha: 0.55)),
                  ),
                  onPressed: () {
                    Navigator.of(context).pop();
                    unawaited(widget.onOpenBlurAtAyah!(widget.surah, sA));
                  },
                  icon: const Icon(Icons.mic_rounded, size: 16),
                  label: Text(
                    _isId
                        ? 'Uji Langsung dengan Suara (Mode Blur AI)'
                        : 'Test Live with Voice (AI Blur Mode)',
                    style: const TextStyle(
                        fontSize: 11.5, fontWeight: FontWeight.w800),
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),
        if (_loading)
          const Center(
            child: Padding(
              padding: EdgeInsets.all(24),
              child: CircularProgressIndicator(color: Color(0xFFA855F7)),
            ),
          )
        else
          for (final a in ayahs)
            Builder(builder: (_) {
              final v = widget.controller.repository.getVerse(widget.surah, a);
              final words = v?.uthmaniWords ?? const <String>[];
              final revealed = _revealedAyahs.contains(a);
              final hinted = _hintFirstWordAyahs.contains(a);
              final meaning = _translations[a] ??
                  (_isId
                      ? 'Terjemahan belum dimuat (offline). Tekan Cek Ayat untuk melihat lafadz.'
                      : 'Translation unavailable offline. Tap Reveal to inspect verse.');
              return Container(
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.all(13),
                decoration: BoxDecoration(
                  color: p.cardBg,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: revealed
                        ? const Color(0xFF10B981).withValues(alpha: 0.55)
                        : p.borderSoft,
                  ),
                  boxShadow: p.shadow,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: const Color(0xFFA855F7)
                                .withValues(alpha: p.dark ? 0.2 : 0.12),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            'Ayat $a',
                            style: TextStyle(
                              color: p.purpleText,
                              fontSize: 11,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ),
                        const Spacer(),
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          tooltip: _isId ? 'Dengar Qari' : 'Play Qari',
                          onPressed: () => unawaited(QuranAudioService.instance
                              .play(
                                  surah: widget.surah,
                                  ayah: a,
                                  continuous: false)),
                          icon: Icon(Icons.volume_up_rounded,
                              size: 18, color: p.emeraldText),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '“$meaning”',
                      style: TextStyle(
                        color: p.ink,
                        fontSize: 13,
                        height: 1.45,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 10),
                    if (revealed)
                      Directionality(
                        textDirection: TextDirection.rtl,
                        child: Text(
                          words.join(' '),
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontFamily: 'HafsSmart',
                            fontSize: 23,
                            color: p.emeraldText,
                            height: 1.65,
                          ),
                        ),
                      )
                    else if (hinted && words.isNotEmpty)
                      Directionality(
                        textDirection: TextDirection.rtl,
                        child: Text(
                          '${words.take(2).join(' ')} ...',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontFamily: 'HafsSmart',
                            fontSize: 22,
                            color: p.amberText,
                            height: 1.5,
                          ),
                        ),
                      ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        if (!revealed)
                          Expanded(
                            child: OutlinedButton(
                              style: OutlinedButton.styleFrom(
                                foregroundColor: p.amberText,
                                side: const BorderSide(
                                    color: Color(0xFFF59E0B)),
                                padding:
                                    const EdgeInsets.symmetric(vertical: 8),
                              ),
                              onPressed: () =>
                                  setState(() => _hintFirstWordAyahs.add(a)),
                              child: Text(
                                _isId ? 'Pancing 2 Kata' : '2-Word Hint',
                                style: const TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w800),
                              ),
                            ),
                          ),
                        if (!revealed) const SizedBox(width: 8),
                        Expanded(
                          child: FilledButton(
                            style: FilledButton.styleFrom(
                              backgroundColor: revealed
                                  ? (p.dark
                                      ? const Color(0xFF1E293B)
                                      : const Color(0xFF64748B))
                                  : const Color(0xFF10B981),
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(vertical: 8),
                            ),
                            onPressed: () => setState(() {
                              if (revealed) {
                                _revealedAyahs.remove(a);
                              } else {
                                _revealedAyahs.add(a);
                              }
                            }),
                            child: Text(
                              revealed
                                  ? (_isId ? 'Sembunyikan' : 'Hide')
                                  : (_isId ? 'Cek Lafadz Arab' : 'Reveal Arabic'),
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
            }),
      ],
    );
  }
}

// ══════════════════════════════════════════════════════════════════════════════
// 4. KLINIK 10 TITIK RAWAN (WORD-LEVEL ERROR HEATMAP DRILL)
// ══════════════════════════════════════════════════════════════════════════════

class WeakSpotClinicView extends StatelessWidget {
  final HighlightingController controller;
  final Future<void> Function(int surah, int ayah)? onOpenBlurAtAyah;

  const WeakSpotClinicView({
    super.key,
    required this.controller,
    this.onOpenBlurAtAyah,
  });

  @override
  Widget build(BuildContext context) {
    final p = _DrillPalette.of();
    final isId = AppState.instance.isIndonesian;
    final srs = HafizSrsService.instance;

    return ListenableBuilder(
      listenable: srs,
      builder: (context, _) {
        final spots = srs.topWeakSpots(limit: 12);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: p.cardBg,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: const Color(0xFFEF4444).withValues(alpha: 0.45),
                  width: 1.3,
                ),
                boxShadow: p.shadow,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.local_fire_department_rounded,
                          color: Color(0xFFEF4444), size: 20),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          isId
                              ? '🔥 Klinik Titik Rawan (Heatmap Kesalahan AI)'
                              : '🔥 Weak-Spot Clinic (AI Error Heatmap)',
                          style: TextStyle(
                            color: p.ink,
                            fontSize: 13.5,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    isId
                        ? 'Setiap kata yang sering salah/ragu saat Setor AI otomatis dicatat di sini. Latih penggalan 3 kata di sekitarnya lalu tandai Lancar untuk mendinginkan heatmap.'
                        : 'Words missed during AI Tasmi\' are automatically logged here. Drill the 3-word phrase around each weak spot and mark Mastered to cool down.',
                    style: TextStyle(color: p.inkMuted, fontSize: 11.5),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            if (spots.isEmpty)
              Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: p.cardBg,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: p.borderSoft),
                  boxShadow: p.shadow,
                ),
                child: Column(
                  children: [
                    Icon(Icons.verified_rounded,
                        color: p.emeraldText, size: 34),
                    const SizedBox(height: 8),
                    Text(
                      isId
                          ? 'Bersih! Belum ada titik rawan aktif.'
                          : 'All clear! No active weak spots yet.',
                      style: TextStyle(
                          color: p.ink,
                          fontSize: 13.5,
                          fontWeight: FontWeight.w800),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      isId
                          ? 'Saat Anda menyetor hafalan via Mic/Blur AI dan terjadi kesalahan kata, otomatis akan muncul di Klinik ini.'
                          : 'Whenever AI detects a missed word during Blur Tasmi\', it will automatically appear here.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: p.inkMuted, fontSize: 11.5),
                    ),
                  ],
                ),
              )
            else
              for (final spot in spots)
                Builder(builder: (_) {
                  final v = controller.repository
                      .getVerse(spot.surah, spot.ayah);
                  final words = v?.uthmaniWords ?? const <String>[];
                  final startW = math.max(0, spot.wordIndex - 1);
                  final endW = words.isEmpty
                      ? spot.wordIndex
                      : math.min(words.length - 1, spot.wordIndex + 1);
                  final snippet = words.isNotEmpty
                      ? words.sublist(startW, endW + 1).join(' ')
                      : spot.wordText;
                  final surahName =
                      QuranMetadata.getSurahNameEnglish(spot.surah);

                  return Container(
                    margin: const EdgeInsets.only(bottom: 9),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: p.cardBg,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: (spot.mistakeCount >= 3
                                ? const Color(0xFFEF4444)
                                : const Color(0xFFF59E0B))
                            .withValues(alpha: 0.48),
                      ),
                      boxShadow: p.shadow,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 8, vertical: 3),
                              decoration: BoxDecoration(
                                color: const Color(0xFFEF4444)
                                    .withValues(alpha: p.dark ? 0.2 : 0.12),
                                borderRadius: BorderRadius.circular(99),
                              ),
                              child: Text(
                                '🔥 ${spot.mistakeCount}×',
                                style: TextStyle(
                                  color: p.redText,
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'QS ${spot.surah}. $surahName:${spot.ayah} (Kata #${spot.wordIndex + 1})',
                                style: TextStyle(
                                  color: p.ink,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Directionality(
                          textDirection: TextDirection.rtl,
                          child: Text(
                            snippet,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontFamily: 'HafsSmart',
                              fontSize: 24,
                              color: p.amberText,
                              height: 1.5,
                            ),
                          ),
                        ),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Expanded(
                              child: OutlinedButton.icon(
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: p.skyText,
                                  side: BorderSide(
                                    color: p.skyText.withValues(alpha: 0.5),
                                  ),
                                  padding:
                                      const EdgeInsets.symmetric(vertical: 8),
                                ),
                                onPressed: () => unawaited(
                                  QuranAudioService.instance.playWord(
                                    surah: spot.surah,
                                    ayah: spot.ayah,
                                    wordIndex: startW,
                                    endWordIndex: endW,
                                  ),
                                ),
                                icon: const Icon(Icons.hearing_rounded,
                                    size: 16),
                                label: Text(
                                  isId ? 'Dengar Frasa' : 'Hear Phrase',
                                  style: const TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w800),
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            if (onOpenBlurAtAyah != null) ...[
                              Expanded(
                                child: OutlinedButton.icon(
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor: p.emeraldText,
                                    side: BorderSide(
                                      color: const Color(0xFF10B981)
                                          .withValues(alpha: 0.5),
                                    ),
                                    padding:
                                        const EdgeInsets.symmetric(vertical: 8),
                                  ),
                                  onPressed: () {
                                    Navigator.of(context).pop();
                                    unawaited(
                                        onOpenBlurAtAyah!(spot.surah, spot.ayah));
                                  },
                                  icon: const Icon(Icons.mic_rounded, size: 15),
                                  label: Text(
                                    isId ? 'Setor' : 'Recite',
                                    style: const TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w800),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                            ],
                            Expanded(
                              child: FilledButton.icon(
                                style: FilledButton.styleFrom(
                                  backgroundColor: const Color(0xFF10B981),
                                  foregroundColor: Colors.white,
                                  padding:
                                      const EdgeInsets.symmetric(vertical: 8),
                                ),
                                onPressed: () => unawaited(
                                  srs.coolDownWordWeakSpot(
                                    spot.surah,
                                    spot.ayah,
                                    spot.wordIndex,
                                    clearAll: true,
                                  ),
                                ),
                                icon: const Icon(Icons.check_rounded, size: 15),
                                label: Text(
                                  isId ? 'Lancar' : 'Mastered',
                                  style: const TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w800),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  );
                }),
          ],
        );
      },
    );
  }
}
