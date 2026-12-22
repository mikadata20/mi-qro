import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../audio/quran_audio_service.dart';
import '../../core/app_state.dart';
import '../../core/hafiz_guided_session_store.dart';
import '../../core/hafiz_program_service.dart';
import '../../core/hafiz_srs_service.dart';
import '../../core/highlighting_controller.dart';
import '../../core/quran_translation_service.dart';
import 'hafiz_guided_practice_screen.dart';

/// **Step 1: Simak & Ikuti (Word-by-Word Highlighted Block Listening)**.
///
/// Focused, clean verse-by-verse Mushaf card with warm word-by-word Qari tracking,
/// tap-any-word pronunciation playback, repeat loop toggle, Qari selector,
/// and 1-tap block mastery reward (`⭐ +5`).
class HafizGuidedListenScreen extends StatefulWidget {
  final HighlightingController controller;
  final int surah;
  final int startAyah;
  final int endAyah;

  const HafizGuidedListenScreen({
    super.key,
    required this.controller,
    required this.surah,
    required this.startAyah,
    required this.endAyah,
  });

  static Future<void> show(
    BuildContext context, {
    required HighlightingController controller,
    required int surah,
    required int startAyah,
    required int endAyah,
  }) {
    return Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => HafizGuidedListenScreen(
          controller: controller,
          surah: surah,
          startAyah: startAyah,
          endAyah: endAyah,
        ),
      ),
    );
  }

  @override
  State<HafizGuidedListenScreen> createState() =>
      _HafizGuidedListenScreenState();
}

class _HafizGuidedListenScreenState extends State<HafizGuidedListenScreen> {
  final QuranAudioService _audio = QuranAudioService.instance;
  final HafizGuidedSessionStore _store = HafizGuidedSessionStore.instance;

  late int _surah;
  late int _startAyah;
  late int _endAyah;
  late int _activeAyah;

  bool _showTranslation = false;
  String? _loadedTranslation;
  int _repeatMode = 0; // 0 = 1x, 1 = 3x, 2 = ∞ loop
  int _loopSessionId = 0;
  bool _isLoopPlaying = false;
  int _currentRep = 0;

  Future<void> _fetchTranslationForActiveAyah() async {
    final s = _surah;
    final a = _activeAyah;
    final cached = QuranTranslationService.instance.getCachedTranslation(s, a);
    if (cached != null && cached.isNotEmpty) {
      if (mounted) setState(() => _loadedTranslation = cached);
      return;
    }
    final fetched = await QuranTranslationService.instance.getTranslation(s, a);
    if (mounted && _surah == s && _activeAyah == a) {
      setState(() => _loadedTranslation = fetched);
    }
  }

  @override
  void initState() {
    super.initState();
    _surah = widget.surah;
    final maxA = QuranMetadata.getAyahCount(_surah).clamp(1, 286);
    _startAyah = widget.startAyah.clamp(1, maxA);
    _endAyah = widget.endAyah.clamp(_startAyah, maxA);
    _activeAyah = _startAyah;
    unawaited(
      _store.recordActivity(
        surah: _surah,
        startAyah: _startAyah,
        endAyah: _endAyah,
        stepMode: 'simak',
      ),
    );
  }

  @override
  void dispose() {
    _loopSessionId++;
    unawaited(_audio.stop());
    super.dispose();
  }

  bool get _isId => AppState.instance.isIndonesian;

  String _surahName(int s) {
    final meta = widget.controller.repository.surahMetadata;
    if (s >= 1 && s <= meta.length) return meta[s - 1].surahNameEn;
    return QuranMetadata.getSurahNameEnglish(s);
  }

  HafizGuidedBlock get _blockInfo =>
      HafizGuidedBlock.findBlockForAyah(_surah, _startAyah);

  int get _ayahIndexInBlock => (_activeAyah - _startAyah) + 1;
  int get _totalAyahsInBlock => (_endAyah - _startAyah + 1).clamp(1, 286);

  Future<void> _togglePlay() async {
    HapticFeedback.selectionClick();
    if (_isLoopPlaying ||
        (_audio.isPlaying &&
            _audio.activeSurah == _surah &&
            _audio.activeAyah == _activeAyah)) {
      _loopSessionId++;
      _isLoopPlaying = false;
      _currentRep = 0;
      await _audio.stop();
      if (mounted) setState(() {});
      return;
    }

    final sid = ++_loopSessionId;
    setState(() {
      _isLoopPlaying = true;
      _currentRep = 1;
    });

    final int targetReps = _repeatMode == 0 ? 1 : (_repeatMode == 1 ? 3 : 999);
    for (int rep = 1; rep <= targetReps; rep++) {
      if (!mounted || sid != _loopSessionId) break;
      setState(() => _currentRep = rep);
      await _playAndWaitAyah(_surah, _activeAyah, sid);
      if (!mounted || sid != _loopSessionId) break;
      if (rep < targetReps) {
        await Future<void>.delayed(const Duration(milliseconds: 350));
      }
    }

    if (mounted && sid == _loopSessionId) {
      setState(() {
        _isLoopPlaying = false;
        _currentRep = 0;
      });
    }
  }

  Future<void> _playAndWaitAyah(int surah, int ayah, int sid) async {
    await _audio.stop();
    if (!mounted || sid != _loopSessionId) return;
    await _audio.play(surah: surah, ayah: ayah, continuous: false);
    final startedAt = DateTime.now();
    while (mounted && sid == _loopSessionId) {
      await Future<void>.delayed(const Duration(milliseconds: 160));
      final elapsed = DateTime.now().difference(startedAt).inMilliseconds;
      if (elapsed > 1500 && !_audio.isPlaying) break;
      if (elapsed > 90000) break;
    }
  }

  void _stepAyah(int delta) {
    final next = (_activeAyah + delta).clamp(_startAyah, _endAyah);
    if (next == _activeAyah) return;
    HapticFeedback.selectionClick();
    _loopSessionId++;
    _isLoopPlaying = false;
    unawaited(_audio.stop());
    setState(() {
      _activeAyah = next;
      _loadedTranslation = null;
    });
    if (_showTranslation) unawaited(_fetchTranslationForActiveAyah());
  }

  void _cycleRepeatMode() {
    HapticFeedback.selectionClick();
    setState(() => _repeatMode = (_repeatMode + 1) % 3);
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
                  _isId ? 'Pilih Qari Murottal' : 'Select Murottal Qari',
                  style: TextStyle(
                    color: c.text,
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 10),
                for (final q in QariCatalog.all)
                  ListTile(
                    dense: true,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    tileColor: q.id == cur.id
                        ? const Color(0xFF10B981)
                            .withValues(alpha: isDark ? 0.2 : 0.12)
                        : null,
                    leading: Icon(
                      q.id == cur.id
                          ? Icons.check_circle_rounded
                          : Icons.headphones_rounded,
                      color: q.id == cur.id
                          ? const Color(0xFF10B981)
                          : c.muted,
                    ),
                    title: Text(
                      q.name,
                      style: TextStyle(
                        color: c.text,
                        fontWeight: FontWeight.w700,
                        fontSize: 13.5,
                      ),
                    ),
                    subtitle: q.supportsWordTiming
                        ? Text(
                            _isId
                                ? 'Mendukung sorotan per kata real-time ✨'
                                : 'Supports real-time word highlighting ✨',
                            style: const TextStyle(
                              color: Color(0xFF10B981),
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                            ),
                          )
                        : null,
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

  Future<void> _completeBlockAndContinue() async {
    HapticFeedback.mediumImpact();
    _loopSessionId++;
    _isLoopPlaying = false;
    await _audio.stop();

    await _store.recordActivity(
      surah: _surah,
      startAyah: _startAyah,
      endAyah: _endAyah,
      stepMode: 'simak',
      addStars: 5,
      markBlockCompleted: true,
    );
    await HafizSrsService.instance.addUnit(
      surah: _surah,
      startAyah: _startAyah,
      endAyah: _endAyah,
      initialStrength: 60,
    );
    final prog = HafizProgramService.instance;
    if (prog.isEnrolled) {
      final m = prog.todayMission;
      if (m.surah == _surah &&
          m.startAyah <= _endAyah &&
          m.endAyah >= _startAyah) {
        await prog.setStepDone(talqin: true);
      }
    }

    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          _isId
              ? '⭐ +5 Bintang! Blok selesai disimak — lanjut Latih Suara AI!'
              : '⭐ +5 Stars! Listening complete — moving to Voice Practice!',
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
        backgroundColor: const Color(0xFF059669),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 2),
      ),
    );
    await Navigator.of(context).pushReplacement<void, void>(
      MaterialPageRoute<void>(
        builder: (_) => HafizGuidedPracticeScreen(
          controller: widget.controller,
          initialSurah: _surah,
          initialStartAyah: _startAyah,
          initialEndAyah: _endAyah,
          initialMode: 'ziyadah',
          autoEnterDrill: true,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = AppState.instance.colors;
    final isDark = AppState.instance.isDarkMode;
    final verse = widget.controller.repository.getVerse(_surah, _activeAyah);
    final words = verse?.uthmaniWords ?? const <String>[];
    final block = _blockInfo;
    final progress = (_ayahIndexInBlock / _totalAyahsInBlock).clamp(0.0, 1.0);
    final accentBlue = const Color(0xFF0EA5E9);

    return Scaffold(
      backgroundColor: isDark ? const Color(0xFF08141A) : const Color(0xFFF2F8FC),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 680),
            child: Column(
              children: [
                // ── Top Bar ──
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
                  child: Row(
                    children: [
                      _roundIconButton(
                        icon: Icons.chevron_left_rounded,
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
                              '${_surahName(_surah)} · ${_isId ? "Blok" : "Block"} ${block.blockIndex}',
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
                                  ? 'Ayat $_startAyah–$_endAyah'
                                  : 'Ayah $_startAyah–$_endAyah',
                              style: TextStyle(
                                color: c.muted,
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                      // Translation toggle
                      InkWell(
                        borderRadius: BorderRadius.circular(12),
                        onTap: () {
                          HapticFeedback.selectionClick();
                          setState(() => _showTranslation = !_showTranslation);
                          if (_showTranslation) {
                            unawaited(_fetchTranslationForActiveAyah());
                          }
                        },
                        child: Container(
                          width: 36,
                          height: 36,
                          decoration: BoxDecoration(
                            color: _showTranslation
                                ? accentBlue.withValues(alpha: 0.16)
                                : (isDark
                                    ? Colors.white.withValues(alpha: 0.08)
                                    : Colors.white),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: _showTranslation
                                  ? accentBlue
                                  : c.border.withValues(alpha: 0.35),
                            ),
                          ),
                          child: Icon(
                            Icons.translate_rounded,
                            size: 18,
                            color: _showTranslation ? accentBlue : c.text,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      // Star Progress Pill
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 7,
                        ),
                        decoration: BoxDecoration(
                          color: isDark
                              ? const Color(0xFF0EA5E9).withValues(alpha: 0.18)
                              : const Color(0xFFE0F2FE),
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(
                            color: accentBlue.withValues(alpha: 0.45),
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.star_rounded,
                                size: 15, color: accentBlue),
                            const SizedBox(width: 4),
                            Text(
                              '$_ayahIndexInBlock/$_totalAyahsInBlock',
                              style: TextStyle(
                                color: isDark
                                    ? const Color(0xFF7DD3FC)
                                    : const Color(0xFF0369A1),
                                fontSize: 12,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),

                // ── Progress Bar + Metadata ──
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
                  child: Row(
                    children: [
                      Expanded(
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: LinearProgressIndicator(
                            value: progress,
                            minHeight: 7,
                            backgroundColor: isDark
                                ? Colors.white.withValues(alpha: 0.09)
                                : const Color(0xFFDCE7F0),
                            valueColor:
                                AlwaysStoppedAnimation<Color>(accentBlue),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Text(
                        '${_isId ? "blok" : "block"} ${block.blockIndex}/${block.totalBlocks} · ${_isId ? "ayat" : "ayah"} $_ayahIndexInBlock/$_totalAyahsInBlock',
                        style: TextStyle(
                          color: c.textSecondary,
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),

                // ── Main Focused Ayah Card ──
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    child: Container(
                      width: double.infinity,
                      decoration: BoxDecoration(
                        color: isDark ? const Color(0xFF102029) : Colors.white,
                        borderRadius: BorderRadius.circular(24),
                        border: Border.all(
                          color: c.border.withValues(alpha: isDark ? 0.28 : 0.2),
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black
                                .withValues(alpha: isDark ? 0.25 : 0.06),
                            blurRadius: 18,
                            offset: const Offset(0, 6),
                          ),
                        ],
                      ),
                      child: ValueListenableBuilder<int>(
                        valueListenable: _audio.audioEventRevisionNotifier,
                        builder: (_, __, ___) {
                          final bool playingThisAyah = _audio.isPlaying &&
                              _audio.activeSurah == _surah &&
                              _audio.activeAyah == _activeAyah;
                          final int? activeWordIdx =
                              playingThisAyah ? _audio.activeWordIndex : null;

                          return SingleChildScrollView(
                            padding: const EdgeInsets.fromLTRB(18, 18, 18, 22),
                            child: Column(
                              children: [
                                Text(
                                  '${_isId ? "AYAT" : "AYAH"} $_activeAyah',
                                  style: TextStyle(
                                    color: c.muted,
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: 1.1,
                                  ),
                                ),
                                const SizedBox(height: 18),
                                Directionality(
                                  textDirection: TextDirection.rtl,
                                  child: Wrap(
                                    alignment: WrapAlignment.center,
                                    runAlignment: WrapAlignment.center,
                                    spacing: 8,
                                    runSpacing: 12,
                                    children: List.generate(words.length, (i) {
                                      final highlighted = activeWordIdx == i;
                                      return GestureDetector(
                                        onTap: () {
                                          HapticFeedback.selectionClick();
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
                                          duration:
                                              const Duration(milliseconds: 160),
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 8,
                                            vertical: 4,
                                          ),
                                          decoration: BoxDecoration(
                                            color: highlighted
                                                ? (isDark
                                                    ? const Color(0xFFF59E0B)
                                                        .withValues(alpha: 0.34)
                                                    : const Color(0xFFFDE68A))
                                                : Colors.transparent,
                                            borderRadius:
                                                BorderRadius.circular(12),
                                            border: highlighted
                                                ? Border.all(
                                                    color:
                                                        const Color(0xFFF59E0B)
                                                            .withValues(
                                                                alpha: 0.6),
                                                  )
                                                : null,
                                          ),
                                          child: Text(
                                            words[i],
                                            style: TextStyle(
                                              fontFamily: QuranTypography
                                                  .quranWordsFont,
                                              fontFamilyFallback: const [
                                                'AmiriQuran',
                                                'Amiri',
                                              ],
                                              color: c.text,
                                              fontSize: 31,
                                              height: 1.85,
                                            ),
                                          ),
                                        ),
                                      );
                                    }),
                                  ),
                                ),
                                if (_showTranslation &&
                                    (_loadedTranslation?.isNotEmpty ??
                                        false)) ...[
                                  const SizedBox(height: 20),
                                  Container(
                                    padding: const EdgeInsets.all(12),
                                    decoration: BoxDecoration(
                                      color: isDark
                                          ? Colors.white.withValues(alpha: 0.05)
                                          : const Color(0xFFF8FAFC),
                                      borderRadius: BorderRadius.circular(14),
                                    ),
                                    child: Text(
                                      '“$_loadedTranslation”',
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        color: c.textSecondary,
                                        fontSize: 12.8,
                                        height: 1.5,
                                        fontStyle: FontStyle.italic,
                                      ),
                                    ),
                                  ),
                                ],
                                const SizedBox(height: 14),
                                Text(
                                  _isId
                                      ? 'Ketuk kata Arab mana saja untuk dengar pelafalannya'
                                      : 'Tap any Arabic word to hear its pronunciation',
                                  style: TextStyle(
                                    color: c.muted.withValues(alpha: 0.8),
                                    fontSize: 10.8,
                                  ),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                ),

                // ── Big Player Control Card ──
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 12, 14, 6),
                  child: ValueListenableBuilder<bool>(
                    valueListenable: _audio.isPlayingNotifier,
                    builder: (_, audioPlaying, __) {
                      final active = _isLoopPlaying || audioPlaying;
                      return Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 18,
                          vertical: 14,
                        ),
                        decoration: BoxDecoration(
                          color:
                              isDark ? const Color(0xFF102029) : Colors.white,
                          borderRadius: BorderRadius.circular(22),
                          border: Border.all(
                            color: c.border.withValues(alpha: 0.25),
                          ),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            IconButton(
                              onPressed: _activeAyah > _startAyah
                                  ? () => _stepAyah(-1)
                                  : null,
                              icon: Icon(
                                Icons.skip_previous_rounded,
                                size: 30,
                                color: _activeAyah > _startAyah
                                    ? c.text
                                    : c.muted.withValues(alpha: 0.35),
                              ),
                            ),
                            const SizedBox(width: 14),
                            GestureDetector(
                              onTap: _togglePlay,
                              child: Container(
                                width: 62,
                                height: 62,
                                decoration: BoxDecoration(
                                  gradient: LinearGradient(
                                    colors: active
                                        ? const [
                                            Color(0xFF0284C7),
                                            Color(0xFF0EA5E9),
                                          ]
                                        : const [
                                            Color(0xFF38BDF8),
                                            Color(0xFF0284C7),
                                          ],
                                    begin: Alignment.topLeft,
                                    end: Alignment.bottomRight,
                                  ),
                                  shape: BoxShape.circle,
                                  boxShadow: [
                                    BoxShadow(
                                      color: accentBlue.withValues(alpha: 0.36),
                                      blurRadius: 14,
                                      offset: const Offset(0, 4),
                                    ),
                                  ],
                                ),
                                child: Icon(
                                  active
                                      ? Icons.pause_rounded
                                      : Icons.play_arrow_rounded,
                                  color: Colors.white,
                                  size: 34,
                                ),
                              ),
                            ),
                            const SizedBox(width: 14),
                            IconButton(
                              onPressed: _activeAyah < _endAyah
                                  ? () => _stepAyah(1)
                                  : null,
                              icon: Icon(
                                Icons.skip_next_rounded,
                                size: 30,
                                color: _activeAyah < _endAyah
                                    ? c.text
                                    : c.muted.withValues(alpha: 0.35),
                              ),
                            ),
                            const SizedBox(width: 6),
                            InkWell(
                              borderRadius: BorderRadius.circular(12),
                              onTap: _cycleRepeatMode,
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 9,
                                  vertical: 6,
                                ),
                                decoration: BoxDecoration(
                                  color: _repeatMode > 0
                                      ? accentBlue.withValues(alpha: 0.16)
                                      : Colors.transparent,
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      Icons.repeat_rounded,
                                      size: 20,
                                      color: _repeatMode > 0
                                          ? accentBlue
                                          : c.textSecondary,
                                    ),
                                    if (_repeatMode > 0) ...[
                                      const SizedBox(width: 3),
                                      Text(
                                        _repeatMode == 1
                                            ? (_currentRep > 0
                                                ? '$_currentRep/3'
                                                : '3×')
                                            : '∞',
                                        style: TextStyle(
                                          color: accentBlue,
                                          fontSize: 11,
                                          fontWeight: FontWeight.w900,
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),

                // ── Qari Selector Strip ──
                ValueListenableBuilder<QariReciter>(
                  valueListenable: _audio.selectedQariNotifier,
                  builder: (_, qari, __) {
                    return TextButton.icon(
                      style: TextButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 4),
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      onPressed: _showQariPicker,
                      icon: Icon(Icons.headphones_rounded,
                          size: 15, color: accentBlue),
                      label: Text(
                        'Qari: ${qari.shortName} (${_isId ? "Murattal" : "Murattal"}) ⌄',
                        style: TextStyle(
                          color: isDark
                              ? const Color(0xFF7DD3FC)
                              : const Color(0xFF0369A1),
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    );
                  },
                ),

                // ── Bottom CTA: Reward Badge + Sudah Hafal Blok Ini ──
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 4, 14, 14),
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 13,
                          vertical: 12,
                        ),
                        decoration: BoxDecoration(
                          color: isDark
                              ? const Color(0xFFF59E0B).withValues(alpha: 0.16)
                              : const Color(0xFFFEF9C3),
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                            color: const Color(0xFFF59E0B)
                                .withValues(alpha: 0.45),
                          ),
                        ),
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.star_rounded,
                                color: Color(0xFFF59E0B), size: 18),
                            SizedBox(width: 4),
                            Text(
                              '+5',
                              style: TextStyle(
                                color: Color(0xFFD97706),
                                fontWeight: FontWeight.w900,
                                fontSize: 13.5,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: FilledButton.icon(
                          style: FilledButton.styleFrom(
                            backgroundColor: accentBlue,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(vertical: 14),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16),
                            ),
                          ),
                          onPressed: _completeBlockAndContinue,
                          icon: const Icon(Icons.check_rounded, size: 20),
                          label: Text(
                            _isId
                                ? 'Sudah hafal blok ini'
                                : 'Mastered this block',
                            style: const TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 14,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _roundIconButton({
    required IconData icon,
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
        child: Icon(icon, color: c.text, size: 22),
      ),
    );
  }
}
