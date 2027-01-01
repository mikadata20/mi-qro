import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../audio/quran_audio_service.dart';
import '../../audio/quran_timing_service.dart';
import '../../core/app_state.dart';
import '../../core/hafiz_guided_session_store.dart';
import '../../core/hafiz_program_service.dart';
import '../../core/hafiz_srs_service.dart';
import '../../core/highlighting_controller.dart';
import '../../core/prayer_ring_remote_service.dart';
import '../../core/quran_translation_service.dart';
import 'hafiz_guided_practice_screen.dart';
import 'hafiz_kids_ui.dart';

/// **Step 1: Simak & Ikuti (Word-by-Word Highlighted Block Listening)**.
///
/// Warm Mushaf parchment card with double inner border, individual RTL word
/// tiles with real-time moving golden backlight synchronized to Qari recitation,
/// tap-any-word pronunciation playback, and a compact single-row player +
/// reward dock (`★ +5` · `⏮` · `▶` · `⏭` · `✓ Sudah hafal`).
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

    // Pre-warm word timings immediately so word-by-word backlight starts on frame 1
    unawaited(QuranTimingService.instance.ensureSurahLoaded(_surah));
    unawaited(
      _store.recordActivity(
        surah: _surah,
        startAyah: _startAyah,
        endAyah: _endAyah,
        stepMode: 'simak',
      ),
    );
    unawaited(_initRingRemote());
  }

  Future<void> _initRingRemote() async {
    final ring = PrayerRingRemoteService.instance;
    await ring.ensureLoaded();
    if (!mounted) return;
    await ring.registerConsumer(
      'hafiz_listen',
      onAction: _handleRingAction,
    );
  }

  void _handleRingAction(PrayerRingAction action, RingSignalEvent event) {
    if (!mounted) return;
    final app = AppState.instance;
    switch (action) {
      case PrayerRingAction.nextAyah:
        _stepAyah(1);
        break;
      case PrayerRingAction.prevAyah:
        _stepAyah(-1);
        break;
      case PrayerRingAction.nextRakaat:
        HapticFeedback.selectionClick();
        setState(() => _repeatMode = (_repeatMode + 1) % 3);
        break;
      case PrayerRingAction.toggleMic:
      case PrayerRingAction.toggleTalqin:
      case PrayerRingAction.togglePlayerMode:
        unawaited(_togglePlay());
        break;
      case PrayerRingAction.toggleSambungAyat:
        _stepAyah(1);
        break;
      case PrayerRingAction.toggleTajwid:
        final nextTajwid = app.currentMode != AppMode.tajweed;
        app.setMode(nextTajwid ? AppMode.tajweed : AppMode.wordChecker);
        widget.controller.setTajweedMode(nextTajwid);
        break;
      case PrayerRingAction.toggleHideAyat:
        app.toggleBlurMode();
        break;
      case PrayerRingAction.toggleTranslation:
        HapticFeedback.selectionClick();
        setState(() => _showTranslation = !_showTranslation);
        if (_showTranslation) {
          unawaited(_fetchTranslationForActiveAyah());
        }
        break;
      case PrayerRingAction.none:
        break;
    }
  }

  @override
  void dispose() {
    unawaited(
      PrayerRingRemoteService.instance.unregisterConsumer('hafiz_listen'),
    );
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

    // Ensure word timings for this surah are cached before playing
    await QuranTimingService.instance.ensureSurahLoaded(_surah);
    if (!mounted || sid != _loopSessionId) return;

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
    bool sawPlaying = _audio.isPlaying;
    while (mounted && sid == _loopSessionId) {
      await Future<void>.delayed(const Duration(milliseconds: 120));
      if (_audio.isPlaying) sawPlaying = true;
      final elapsed = DateTime.now().difference(startedAt).inMilliseconds;
      if (sawPlaying && !_audio.isPlaying && elapsed > 300) break;
      if (!sawPlaying && elapsed > 2000 && !_audio.isPlaying) break;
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
                        ? const Color(0xFF0EA5E9)
                            .withValues(alpha: isDark ? 0.2 : 0.12)
                        : null,
                    leading: Icon(
                      q.id == cur.id
                          ? Icons.check_circle_rounded
                          : Icons.headphones_rounded,
                      color: q.id == cur.id
                          ? const Color(0xFF0EA5E9)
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
                              color: Color(0xFF059669),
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
    if (AppState.instance.isKidsMode) {
      unawaited(
        AppState.instance.awardKidsProgress(xp: 25, coins: 5, streakDelta: 1),
      );
    }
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
    return ValueListenableBuilder<bool>(
      valueListenable: AppState.instance.tahfizKidsModeNotifier,
      builder: (_, isKids, __) {
        if (isKids) {
          return _buildKidsListenScaffold(context);
        }
        return _buildProListenScaffold(context);
      },
    );
  }

  Widget _buildKidsListenScaffold(BuildContext context) {
    final verse = widget.controller.repository.getVerse(_surah, _activeAyah);
    final words = verse?.uthmaniWords ?? const <String>[];
    final block = _blockInfo;
    final progress = (_ayahIndexInBlock / _totalAyahsInBlock).clamp(0.0, 1.0);

    return Scaffold(
      backgroundColor: KidsToyboxTheme.skyMid,
      body: KidsToyboxBackdrop(
        child: SafeArea(
          bottom: false,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 640),
              child: Column(
                children: [
                  // ── Kids Top Header (Mockup 2) ────────────────────────
                  Padding(
                    padding: const EdgeInsets.fromLTRB(14, 8, 14, 4),
                    child: Row(
                      children: [
                        Kids3DCircleButton(
                          icon: Icons.chevron_left_rounded,
                          palette: KidsToyboxTheme.sky,
                          size: 40,
                          iconSize: 24,
                          onTap: () => Navigator.of(context).pop(),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Flexible(
                                    child: Text(
                                      '${_surahName(_surah)} • ${_isId ? "Blok" : "Block"} ${block.blockIndex}',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        color: KidsToyboxTheme.inkDark,
                                        fontSize: 16.5,
                                        fontWeight: FontWeight.w900,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 4),
                                  const Icon(
                                    Icons.star_rounded,
                                    size: 18,
                                    color: Color(0xFFF59E0B),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 2),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 9, vertical: 2),
                                decoration: BoxDecoration(
                                  color: Colors.white.withValues(alpha: 0.92),
                                  borderRadius: BorderRadius.circular(999),
                                  border: Border.all(
                                      color: const Color(0xFFBAE6FD)),
                                ),
                                child: Text(
                                  _isId
                                      ? 'Ayat $_startAyah–$_endAyah'
                                      : 'Ayah $_startAyah–$_endAyah',
                                  style: const TextStyle(
                                    color: KidsToyboxTheme.inkMuted,
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 6),
                        Kids3DCircleButton(
                          icon: Icons.translate_rounded,
                          palette: _showTranslation
                              ? KidsToyboxTheme.sky
                              : KidsToyboxTheme.white,
                          iconColor: _showTranslation
                              ? Colors.white
                              : KidsToyboxTheme.inkDark,
                          size: 38,
                          iconSize: 18,
                          onTap: () {
                            HapticFeedback.selectionClick();
                            setState(
                                () => _showTranslation = !_showTranslation);
                            if (_showTranslation) {
                              unawaited(_fetchTranslationForActiveAyah());
                            }
                          },
                        ),
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 6),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.95),
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(
                                color: const Color(0xFF93C5FD), width: 1.4),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                Icons.star_rounded,
                                size: 17,
                                color: Color(0xFFF59E0B),
                              ),
                              const SizedBox(width: 3),
                              Text(
                                '$_ayahIndexInBlock/$_totalAyahsInBlock',
                                style: const TextStyle(
                                  color: Color(0xFF1D4ED8),
                                  fontSize: 13,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),

                  // ── Unified Kids Stats Pill Strip ──────────────────────
                  Padding(
                    padding: const EdgeInsets.fromLTRB(14, 2, 14, 4),
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: KidsTopStatsRow(isId: _isId),
                    ),
                  ),

                  // ── Glossy Star Progress Track ────────────────────────
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                    child: KidsStarProgressBar(
                      progress: progress,
                      colors: const [Color(0xFF38BDF8), Color(0xFF0284C7)],
                      height: 9,
                    ),
                  ),

                  // ── Dashed Cream Parchment Mushaf Card ────────────────
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
                      child: KidsDashedCard(
                        key: const ValueKey('kids_listen_parchment_card'),
                        backgroundColor: KidsToyboxTheme.parchment,
                        borderColor: KidsToyboxTheme.parchmentBorder,
                        outerBorderColor: const Color(0xFFE7CE9B),
                        padding: EdgeInsets.zero,
                        child: AnimatedBuilder(
                          animation: Listenable.merge([
                            _audio.audioEventRevisionNotifier,
                            _audio.activeWordIndexNotifier,
                            _audio.isPlayingNotifier,
                          ]),
                          builder: (_, __) {
                            final bool playingThisAyah = _audio.isPlaying &&
                                _audio.activeSurah == _surah &&
                                _audio.activeAyah == _activeAyah;
                            final int? rawWordIdx = playingThisAyah
                                ? (_audio.activeWordIndexNotifier.value ??
                                    _audio.activeWordIndex)
                                : null;
                            final int? activeWordIdx =
                                (rawWordIdx != null && words.isNotEmpty)
                                    ? rawWordIdx.clamp(0, words.length - 1)
                                    : null;

                            return Column(
                              children: [
                                Expanded(
                                  child: SingleChildScrollView(
                                    padding: const EdgeInsets.fromLTRB(
                                        16, 18, 16, 14),
                                    child: Column(
                                      children: [
                                        // Golden Ribbon `✨ AYAT 1 ✨`
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 18, vertical: 7),
                                          decoration: BoxDecoration(
                                            gradient: const LinearGradient(
                                              colors: [
                                                Color(0xFFFDE047),
                                                Color(0xFFF59E0B),
                                              ],
                                              begin: Alignment.topCenter,
                                              end: Alignment.bottomCenter,
                                            ),
                                            borderRadius:
                                                BorderRadius.circular(999),
                                            border: Border.all(
                                                color: Colors.white,
                                                width: 1.8),
                                            boxShadow: [
                                              BoxShadow(
                                                color: const Color(0xFFD97706)
                                                    .withValues(alpha: 0.30),
                                                blurRadius: 10,
                                                offset: const Offset(0, 3),
                                              ),
                                            ],
                                          ),
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              const Icon(
                                                Icons.auto_awesome_rounded,
                                                size: 14,
                                                color: Colors.white,
                                              ),
                                              const SizedBox(width: 6),
                                              Text(
                                                '${_isId ? "AYAT" : "AYAH"} $_activeAyah',
                                                style: const TextStyle(
                                                  color: Color(0xFF78350F),
                                                  fontSize: 13,
                                                  fontWeight: FontWeight.w900,
                                                  letterSpacing: 0.9,
                                                ),
                                              ),
                                              const SizedBox(width: 6),
                                              const Icon(
                                                Icons.auto_awesome_rounded,
                                                size: 14,
                                                color: Colors.white,
                                              ),
                                            ],
                                          ),
                                        ),

                                        const SizedBox(height: 20),

                                        // 3D Glossy Tactile Arabic Word Tiles
                                        Directionality(
                                          textDirection: TextDirection.rtl,
                                          child: Wrap(
                                            alignment: WrapAlignment.center,
                                            runAlignment: WrapAlignment.center,
                                            spacing: 10,
                                            runSpacing: 12,
                                            children: List.generate(
                                                words.length, (i) {
                                              final bool highlighted =
                                                  activeWordIdx == i;
                                              return _buildKidsWordTile(
                                                word: words[i],
                                                highlighted: highlighted,
                                                showSpeakerBadge: i == 0,
                                                onTap: () {
                                                  HapticFeedback
                                                      .selectionClick();
                                                  unawaited(
                                                    AppState.instance
                                                        .awardKidsProgress(
                                                            xp: 2),
                                                  );
                                                  unawaited(
                                                    _audio.playWord(
                                                      surah: _surah,
                                                      ayah: _activeAyah,
                                                      wordIndex: i,
                                                      endWordIndex: i,
                                                    ),
                                                  );
                                                },
                                              );
                                            }),
                                          ),
                                        ),

                                        const SizedBox(height: 18),

                                        // Hint Row + Hufi Megaphone Mascot
                                        Row(
                                          mainAxisAlignment:
                                              MainAxisAlignment.center,
                                          children: [
                                            const Icon(
                                              Icons.volume_up_rounded,
                                              size: 18,
                                              color: Color(0xFFB45309),
                                            ),
                                            const SizedBox(width: 6),
                                            Expanded(
                                              child: Text(
                                                _isId
                                                    ? 'Ketuk kata Arab mana saja untuk dengar pelafalannya!'
                                                    : 'Tap any Arabic word to hear its pronunciation!',
                                                style: const TextStyle(
                                                  color: Color(0xFF78350F),
                                                  fontSize: 12.5,
                                                  fontWeight: FontWeight.w700,
                                                ),
                                              ),
                                            ),
                                            const SizedBox(width: 6),
                                            KidsMascot(
                                              type:
                                                  KidsMascotType.hufiMegaphone,
                                              mood: playingThisAyah
                                                  ? KidsMascotMood.happy
                                                  : KidsMascotMood.idle,
                                              size: 52,
                                            ),
                                          ],
                                        ),

                                        if (_showTranslation &&
                                            (_loadedTranslation?.isNotEmpty ??
                                                false)) ...[
                                          const SizedBox(height: 14),
                                          Container(
                                            width: double.infinity,
                                            padding: const EdgeInsets.all(12),
                                            decoration: BoxDecoration(
                                              color: const Color(0xFFFFF6DE),
                                              borderRadius:
                                                  BorderRadius.circular(14),
                                              border: Border.all(
                                                  color:
                                                      const Color(0xFFE7CE9B)),
                                            ),
                                            child: Text(
                                              '“$_loadedTranslation”',
                                              textAlign: TextAlign.center,
                                              style: const TextStyle(
                                                color: Color(0xFF5C4421),
                                                fontSize: 13,
                                                height: 1.5,
                                                fontStyle: FontStyle.italic,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ],
                                    ),
                                  ),
                                ),

                                // Qari & Repeat Glossy Cream Pills
                                Padding(
                                  padding:
                                      const EdgeInsets.fromLTRB(12, 4, 12, 12),
                                  child: Wrap(
                                    spacing: 8,
                                    runSpacing: 6,
                                    alignment: WrapAlignment.center,
                                    children: [
                                      ValueListenableBuilder<QariReciter>(
                                        valueListenable:
                                            _audio.selectedQariNotifier,
                                        builder: (_, qari, __) {
                                          return GestureDetector(
                                            onTap: _showQariPicker,
                                            child: Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                      horizontal: 12,
                                                      vertical: 6),
                                              decoration: BoxDecoration(
                                                color: const Color(0xFFFFF4D6),
                                                borderRadius:
                                                    BorderRadius.circular(999),
                                                border: Border.all(
                                                  color:
                                                      const Color(0xFFE2C488),
                                                ),
                                              ),
                                              child: Row(
                                                mainAxisSize: MainAxisSize.min,
                                                children: [
                                                  const Icon(
                                                    Icons.headphones_rounded,
                                                    size: 14,
                                                    color: Color(0xFF78350F),
                                                  ),
                                                  const SizedBox(width: 5),
                                                  Text(
                                                    '${qari.shortName} ⌄',
                                                    style: const TextStyle(
                                                      color: Color(0xFF78350F),
                                                      fontSize: 11.5,
                                                      fontWeight:
                                                          FontWeight.w800,
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                          );
                                        },
                                      ),
                                      GestureDetector(
                                        onTap: _cycleRepeatMode,
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 12, vertical: 6),
                                          decoration: BoxDecoration(
                                            color: _repeatMode > 0
                                                ? const Color(0xFFDBEAFE)
                                                : const Color(0xFFFFF4D6),
                                            borderRadius:
                                                BorderRadius.circular(999),
                                            border: Border.all(
                                              color: _repeatMode > 0
                                                  ? const Color(0xFF38BDF8)
                                                  : const Color(0xFFE2C488),
                                            ),
                                          ),
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Icon(
                                                Icons.repeat_rounded,
                                                size: 14,
                                                color: _repeatMode > 0
                                                    ? const Color(0xFF0284C7)
                                                    : const Color(0xFF78350F),
                                              ),
                                              const SizedBox(width: 4),
                                              Text(
                                                _repeatMode == 0
                                                    ? '1×'
                                                    : (_repeatMode == 1
                                                        ? (_currentRep > 0
                                                            ? '$_currentRep/3'
                                                            : '3×')
                                                        : '∞'),
                                                style: TextStyle(
                                                  color: _repeatMode > 0
                                                      ? const Color(0xFF0284C7)
                                                      : const Color(0xFF78350F),
                                                  fontSize: 11.5,
                                                  fontWeight: FontWeight.w900,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            );
                          },
                        ),
                      ),
                    ),
                  ),

                  // ── Toybox Glossy Bottom Dock (Mockup 2) ──────────────
                  Container(
                    width: double.infinity,
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.92),
                      border: const Border(
                        top: BorderSide(color: Color(0xFFBAE6FD), width: 1.3),
                      ),
                    ),
                    child: SafeArea(
                      top: false,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                        child: ValueListenableBuilder<bool>(
                          valueListenable: _audio.isPlayingNotifier,
                          builder: (_, audioPlaying, __) {
                            final bool active = _isLoopPlaying || audioPlaying;
                            final bool canPrev = _activeAyah > _startAyah;
                            final bool canNext = _activeAyah < _endAyah;

                            return Row(
                              children: [
                                Kids3DButton(
                                  palette: KidsToyboxTheme.gold,
                                  borderRadius: 14,
                                  depth: 3,
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 11, vertical: 10),
                                  onTap: () =>
                                      unawaited(KidsModeSwitchSheet.show(context)),
                                  child: const Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(Icons.star_rounded,
                                          color: Color(0xFF78350F), size: 18),
                                      SizedBox(width: 3),
                                      Text(
                                        '+5',
                                        style: TextStyle(
                                          color: Color(0xFF78350F),
                                          fontWeight: FontWeight.w900,
                                          fontSize: 14,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 4),
                                IconButton(
                                  visualDensity: VisualDensity.compact,
                                  padding: const EdgeInsets.all(4),
                                  constraints: const BoxConstraints(
                                      minWidth: 32, minHeight: 32),
                                  onPressed:
                                      canPrev ? () => _stepAyah(-1) : null,
                                  icon: Icon(
                                    Icons.skip_previous_rounded,
                                    size: 26,
                                    color: canPrev
                                        ? const Color(0xFF1D4ED8)
                                        : const Color(0xFF94A3B8),
                                  ),
                                ),
                                Kids3DCircleButton(
                                  icon: active
                                      ? Icons.pause_rounded
                                      : Icons.play_arrow_rounded,
                                  palette: KidsToyboxTheme.sky,
                                  size: 52,
                                  iconSize: 30,
                                  onTap: _togglePlay,
                                ),
                                IconButton(
                                  visualDensity: VisualDensity.compact,
                                  padding: const EdgeInsets.all(4),
                                  constraints: const BoxConstraints(
                                      minWidth: 32, minHeight: 32),
                                  onPressed:
                                      canNext ? () => _stepAyah(1) : null,
                                  icon: Icon(
                                    Icons.skip_next_rounded,
                                    size: 26,
                                    color: canNext
                                        ? const Color(0xFF1D4ED8)
                                        : const Color(0xFF94A3B8),
                                  ),
                                ),
                                const SizedBox(width: 4),
                                Expanded(
                                  child: Kids3DButton(
                                    key: const ValueKey(
                                        'kids_listen_memorized_btn'),
                                    palette: KidsToyboxTheme.sky,
                                    borderRadius: 16,
                                    depth: 3.5,
                                    showSparkle: true,
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 10, vertical: 11),
                                    onTap: _completeBlockAndContinue,
                                    child: Row(
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      children: [
                                        const Icon(Icons.check_rounded,
                                            color: Colors.white, size: 19),
                                        const SizedBox(width: 5),
                                        Flexible(
                                          child: Text(
                                            _isId
                                                ? 'Sudah hafal!'
                                                : 'Memorized!',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              color: Colors.white,
                                              fontSize: 13.8,
                                              fontWeight: FontWeight.w900,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ],
                            );
                          },
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildKidsWordTile({
    required String word,
    required bool highlighted,
    required bool showSpeakerBadge,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedScale(
        scale: highlighted ? 1.08 : 1.0,
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOutBack,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: highlighted
                  ? const [Color(0xFFFEF08A), Color(0xFFFDE047)]
                  : const [Color(0xFFFFFDF7), Color(0xFFFAF0DA)],
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
            ),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: highlighted
                  ? const Color(0xFFF59E0B)
                  : const Color(0xFFE5CFA4),
              width: highlighted ? 2.2 : 1.4,
            ),
            boxShadow: [
              BoxShadow(
                color: highlighted
                    ? const Color(0xFFD97706)
                    : const Color(0xFFD6BE8F),
                offset: const Offset(0, 3),
                blurRadius: 0,
              ),
              if (highlighted)
                BoxShadow(
                  color: const Color(0xFFF59E0B).withValues(alpha: 0.40),
                  blurRadius: 14,
                  offset: const Offset(0, 4),
                ),
            ],
          ),
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(14, 7, 14, 5),
                    child: Text(
                      word,
                      style: TextStyle(
                        fontFamily: QuranTypography.quranWordsFont,
                        fontFamilyFallback: const ['AmiriQuran', 'Amiri'],
                        color: KidsToyboxTheme.inkDark,
                        fontSize: 31,
                        height: 1.55,
                      ),
                    ),
                  ),
                  Container(
                    height: highlighted ? 3.5 : 2.5,
                    width: 36,
                    margin: const EdgeInsets.only(bottom: 4),
                    decoration: BoxDecoration(
                      color: highlighted
                          ? const Color(0xFFD97706)
                          : const Color(0xFFD1B380),
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                ],
              ),
              if (showSpeakerBadge)
                const Positioned(
                  top: 4,
                  left: 5,
                  child: Icon(
                    Icons.volume_up_rounded,
                    size: 13,
                    color: Color(0xFFB45309),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildProListenScaffold(BuildContext context) {
    final c = AppState.instance.colors;
    final isDark = AppState.instance.isDarkMode;
    final verse = widget.controller.repository.getVerse(_surah, _activeAyah);
    final words = verse?.uthmaniWords ?? const <String>[];
    final block = _blockInfo;
    final progress = (_ayahIndexInBlock / _totalAyahsInBlock).clamp(0.0, 1.0);
    const Color accentBlue = Color(0xFF0EA5E9);

    final Color scaffoldBg =
        isDark ? const Color(0xFF08141A) : const Color(0xFFF4F9FC);
    final Color parchmentTop =
        isDark ? const Color(0xFF13222B) : const Color(0xFFFFFDF7);
    final Color parchmentBottom =
        isDark ? const Color(0xFF0F1B23) : const Color(0xFFFAF3E3);
    final Color parchmentOuterBorder =
        isDark ? const Color(0xFF28414F) : const Color(0xFFE2DACB);
    final Color parchmentInnerBorder =
        isDark ? const Color(0xFF1E3440) : const Color(0xFFE9E0CE);
    final Color badgeBg =
        isDark ? const Color(0xFF1D303A) : const Color(0xFFF4ECDC);
    final Color badgeBorder =
        isDark ? const Color(0xFF335160) : const Color(0xFFE3D5B9);
    final Color badgeFg =
        isDark ? const Color(0xFFDCC79E) : const Color(0xFF7B684B);

    return Scaffold(
      backgroundColor: scaffoldBg,
      body: SafeArea(
        bottom: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: Column(
              children: [
                // ── Top Navigation Bar ──────────────────────────────────
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
                  child: Row(
                    children: [
                      _squareHeaderButton(
                        icon: Icons.chevron_left_rounded,
                        iconSize: 24,
                        isDark: isDark,
                        active: false,
                        accentBlue: accentBlue,
                        c: c,
                        onTap: () => Navigator.of(context).pop(),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${_surahName(_surah)} · ${_isId ? "Blok" : "Block"} ${block.blockIndex}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: isDark
                                    ? Colors.white
                                    : const Color(0xFF0F172A),
                                fontSize: 17,
                                fontWeight: FontWeight.w800,
                                letterSpacing: -0.2,
                              ),
                            ),
                            const SizedBox(height: 1),
                            Text(
                              _isId
                                  ? 'Ayat $_startAyah–$_endAyah'
                                  : 'Ayah $_startAyah–$_endAyah',
                              style: TextStyle(
                                color: isDark
                                    ? Colors.white60
                                    : const Color(0xFF64748B),
                                fontSize: 13,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      _squareHeaderButton(
                        icon: Icons.translate_rounded,
                        iconSize: 19,
                        isDark: isDark,
                        active: _showTranslation,
                        accentBlue: accentBlue,
                        c: c,
                        onTap: () {
                          HapticFeedback.selectionClick();
                          setState(() => _showTranslation = !_showTranslation);
                          if (_showTranslation) {
                            unawaited(_fetchTranslationForActiveAyah());
                          }
                        },
                      ),
                      const SizedBox(width: 10),
                      // Star Progress Pill (`★ 1/7`)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: isDark
                              ? accentBlue.withValues(alpha: 0.18)
                              : const Color(0xFFEBF6FE),
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(
                            color: isDark
                                ? accentBlue.withValues(alpha: 0.45)
                                : const Color(0xFFBAE0FA),
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.star_rounded,
                              size: 16,
                              color: Color(0xFF2196F3),
                            ),
                            const SizedBox(width: 5),
                            Text(
                              '$_ayahIndexInBlock/$_totalAyahsInBlock',
                              style: TextStyle(
                                color: isDark
                                    ? const Color(0xFF7DD3FC)
                                    : const Color(0xFF1565C0),
                                fontSize: 13.5,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),

                // ── Slim Full-Width Gradient Progress Track ─────────────
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 14),
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final double fillWidth =
                          (constraints.maxWidth * progress).clamp(18.0, constraints.maxWidth);
                      return Container(
                        height: 7,
                        width: double.infinity,
                        decoration: BoxDecoration(
                          color: isDark
                              ? Colors.white.withValues(alpha: 0.10)
                              : const Color(0xFFE1EAF2),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        alignment: Alignment.centerLeft,
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 280),
                          curve: Curves.easeOutCubic,
                          height: 7,
                          width: fillWidth,
                          decoration: BoxDecoration(
                            gradient: const LinearGradient(
                              colors: [
                                Color(0xFF1D7AE5),
                                Color(0xFF22B8CF),
                              ],
                            ),
                            borderRadius: BorderRadius.circular(999),
                          ),
                        ),
                      );
                    },
                  ),
                ),

                // ── Hero Warm Parchment Mushaf Card (Double Frame) ──────
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
                    child: Container(
                      width: double.infinity,
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: [parchmentTop, parchmentBottom],
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                        ),
                        borderRadius: BorderRadius.circular(24),
                        border: Border.all(
                          color: parchmentOuterBorder,
                          width: 1.2,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black
                                .withValues(alpha: isDark ? 0.28 : 0.06),
                            blurRadius: 18,
                            offset: const Offset(0, 6),
                          ),
                        ],
                      ),
                      child: Container(
                        margin: const EdgeInsets.all(6),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(
                            color: parchmentInnerBorder,
                            width: 1.0,
                          ),
                        ),
                        child: AnimatedBuilder(
                          animation: Listenable.merge([
                            _audio.audioEventRevisionNotifier,
                            _audio.activeWordIndexNotifier,
                            _audio.isPlayingNotifier,
                          ]),
                          builder: (_, __) {
                            final bool playingThisAyah = _audio.isPlaying &&
                                _audio.activeSurah == _surah &&
                                _audio.activeAyah == _activeAyah;
                            final int? rawWordIdx = playingThisAyah
                                ? (_audio.activeWordIndexNotifier.value ??
                                    _audio.activeWordIndex)
                                : null;
                            final int? activeWordIdx = (rawWordIdx != null &&
                                    words.isNotEmpty)
                                ? rawWordIdx.clamp(0, words.length - 1)
                                : null;

                            return Column(
                              children: [
                                Expanded(
                                  child: SingleChildScrollView(
                                    padding: const EdgeInsets.fromLTRB(
                                        18, 22, 18, 16),
                                    child: Column(
                                      children: [
                                        // ☸ AYAT N Pill Badge
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 14,
                                            vertical: 6,
                                          ),
                                          decoration: BoxDecoration(
                                            color: badgeBg,
                                            borderRadius:
                                                BorderRadius.circular(20),
                                            border:
                                                Border.all(color: badgeBorder),
                                          ),
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              _KhatamStarIcon(
                                                size: 15,
                                                color: badgeFg,
                                              ),
                                              const SizedBox(width: 7),
                                              Text(
                                                '${_isId ? "AYAT" : "AYAH"} $_activeAyah',
                                                style: TextStyle(
                                                  color: badgeFg,
                                                  fontSize: 12.5,
                                                  fontWeight: FontWeight.w800,
                                                  letterSpacing: 0.9,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),

                                        const SizedBox(height: 24),

                                        // RTL Individual Word Tiles with Real-Time Moving Backlight
                                        Directionality(
                                          textDirection: TextDirection.rtl,
                                          child: Wrap(
                                            alignment: WrapAlignment.center,
                                            runAlignment: WrapAlignment.center,
                                            spacing: 8,
                                            runSpacing: 12,
                                            children:
                                                List.generate(words.length, (i) {
                                              final bool highlighted =
                                                  activeWordIdx == i;
                                              return _buildWordTile(
                                                word: words[i],
                                                highlighted: highlighted,
                                                isDark: isDark,
                                                onTap: () {
                                                  HapticFeedback
                                                      .selectionClick();
                                                  unawaited(
                                                    _audio.playWord(
                                                      surah: _surah,
                                                      ayah: _activeAyah,
                                                      wordIndex: i,
                                                      endWordIndex: i,
                                                    ),
                                                  );
                                                },
                                              );
                                            }),
                                          ),
                                        ),

                                        const SizedBox(height: 20),

                                        // Tap Hint Line
                                        Row(
                                          mainAxisSize: MainAxisSize.min,
                                          mainAxisAlignment:
                                              MainAxisAlignment.center,
                                          children: [
                                            Icon(
                                              Icons.volume_up_outlined,
                                              size: 16,
                                              color: isDark
                                                  ? Colors.white60
                                                  : const Color(0xFF475569),
                                            ),
                                            const SizedBox(width: 6),
                                            Flexible(
                                              child: Text(
                                                _isId
                                                    ? 'Ketuk kata Arab mana saja untuk dengar pelafalannya'
                                                    : 'Tap any Arabic word to hear its pronunciation',
                                                textAlign: TextAlign.center,
                                                style: TextStyle(
                                                  color: isDark
                                                      ? Colors.white60
                                                      : const Color(0xFF475569),
                                                  fontSize: 12.2,
                                                  fontWeight: FontWeight.w500,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),

                                        if (_showTranslation &&
                                            (_loadedTranslation?.isNotEmpty ??
                                                false)) ...[
                                          const SizedBox(height: 20),
                                          Container(
                                            width: double.infinity,
                                            padding: const EdgeInsets.all(13),
                                            decoration: BoxDecoration(
                                              color: isDark
                                                  ? Colors.white
                                                      .withValues(alpha: 0.05)
                                                  : const Color(0xFFF6EFE0),
                                              borderRadius:
                                                  BorderRadius.circular(14),
                                              border: Border.all(
                                                color: badgeBorder
                                                    .withValues(alpha: 0.65),
                                              ),
                                            ),
                                            child: Text(
                                              '“$_loadedTranslation”',
                                              textAlign: TextAlign.center,
                                              style: TextStyle(
                                                color: isDark
                                                    ? Colors.white70
                                                    : const Color(0xFF475569),
                                                fontSize: 13,
                                                height: 1.55,
                                                fontStyle: FontStyle.italic,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ],
                                    ),
                                  ),
                                ),

                                // Whisper-quiet Qari & Repeat controls at the card floor
                                Padding(
                                  padding:
                                      const EdgeInsets.fromLTRB(12, 4, 12, 10),
                                  child: Row(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      ValueListenableBuilder<QariReciter>(
                                        valueListenable:
                                            _audio.selectedQariNotifier,
                                        builder: (_, qari, __) {
                                          return InkWell(
                                            borderRadius:
                                                BorderRadius.circular(14),
                                            onTap: _showQariPicker,
                                            child: Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                horizontal: 10,
                                                vertical: 5,
                                              ),
                                              decoration: BoxDecoration(
                                                color: badgeBg.withValues(
                                                    alpha: 0.85),
                                                borderRadius:
                                                    BorderRadius.circular(14),
                                                border: Border.all(
                                                  color: badgeBorder.withValues(
                                                      alpha: 0.7),
                                                ),
                                              ),
                                              child: Row(
                                                mainAxisSize: MainAxisSize.min,
                                                children: [
                                                  Icon(
                                                    Icons.headphones_rounded,
                                                    size: 13.5,
                                                    color: badgeFg,
                                                  ),
                                                  const SizedBox(width: 5),
                                                  Text(
                                                    '${qari.shortName} ⌄',
                                                    style: TextStyle(
                                                      color: badgeFg,
                                                      fontSize: 11.2,
                                                      fontWeight:
                                                          FontWeight.w700,
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                          );
                                        },
                                      ),
                                      const SizedBox(width: 8),
                                      InkWell(
                                        borderRadius: BorderRadius.circular(14),
                                        onTap: _cycleRepeatMode,
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 10,
                                            vertical: 5,
                                          ),
                                          decoration: BoxDecoration(
                                            color: _repeatMode > 0
                                                ? accentBlue.withValues(
                                                    alpha: 0.14)
                                                : badgeBg.withValues(
                                                    alpha: 0.85),
                                            borderRadius:
                                                BorderRadius.circular(14),
                                            border: Border.all(
                                              color: _repeatMode > 0
                                                  ? accentBlue.withValues(
                                                      alpha: 0.45)
                                                  : badgeBorder.withValues(
                                                      alpha: 0.7),
                                            ),
                                          ),
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Icon(
                                                Icons.repeat_rounded,
                                                size: 13.5,
                                                color: _repeatMode > 0
                                                    ? accentBlue
                                                    : badgeFg,
                                              ),
                                              const SizedBox(width: 4),
                                              Text(
                                                _repeatMode == 0
                                                    ? '1×'
                                                    : (_repeatMode == 1
                                                        ? (_currentRep > 0
                                                            ? '$_currentRep/3'
                                                            : '3×')
                                                        : '∞'),
                                                style: TextStyle(
                                                  color: _repeatMode > 0
                                                      ? accentBlue
                                                      : badgeFg,
                                                  fontSize: 11.2,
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
                              ],
                            );
                          },
                        ),
                      ),
                    ),
                  ),
                ),

                // ── Clean Single-Row Bottom Dock Bar (Matches Mockup) ───
                Container(
                  width: double.infinity,
                  decoration: BoxDecoration(
                    color: isDark ? const Color(0xFF0D1C24) : Colors.white,
                    border: Border(
                      top: BorderSide(
                        color: isDark
                            ? Colors.white.withValues(alpha: 0.08)
                            : const Color(0xFFE5EEF5),
                      ),
                    ),
                  ),
                  child: SafeArea(
                    top: false,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                      child: ValueListenableBuilder<bool>(
                        valueListenable: _audio.isPlayingNotifier,
                        builder: (_, audioPlaying, __) {
                          final bool active = _isLoopPlaying || audioPlaying;
                          final bool canPrev = _activeAyah > _startAyah;
                          final bool canNext = _activeAyah < _endAyah;

                          return Row(
                            children: [
                              // `★ +5` Warm Golden Pill
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 11,
                                ),
                                decoration: BoxDecoration(
                                  gradient: LinearGradient(
                                    colors: isDark
                                        ? [
                                            const Color(0xFFF59E0B)
                                                .withValues(alpha: 0.24),
                                            const Color(0xFFD97706)
                                                .withValues(alpha: 0.16),
                                          ]
                                        : const [
                                            Color(0xFFFFF8D6),
                                            Color(0xFFFFE58F),
                                          ],
                                    begin: Alignment.topCenter,
                                    end: Alignment.bottomCenter,
                                  ),
                                  borderRadius: BorderRadius.circular(14),
                                  border: Border.all(
                                    color: const Color(0xFFF2C94C),
                                    width: 1.1,
                                  ),
                                  boxShadow: [
                                    BoxShadow(
                                      color: const Color(0xFFF59E0B)
                                          .withValues(alpha: 0.16),
                                      blurRadius: 8,
                                      offset: const Offset(0, 3),
                                    ),
                                  ],
                                ),
                                child: const Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      Icons.star_rounded,
                                      color: Color(0xFFF59E0B),
                                      size: 18,
                                    ),
                                    SizedBox(width: 4),
                                    Text(
                                      '+5',
                                      style: TextStyle(
                                        color: Color(0xFFB45309),
                                        fontWeight: FontWeight.w900,
                                        fontSize: 14,
                                      ),
                                    ),
                                  ],
                                ),
                              ),

                              const SizedBox(width: 6),

                              // Previous Ayah `⏮`
                              IconButton(
                                visualDensity: VisualDensity.compact,
                                padding: const EdgeInsets.all(6),
                                constraints: const BoxConstraints(
                                  minWidth: 36,
                                  minHeight: 36,
                                ),
                                onPressed:
                                    canPrev ? () => _stepAyah(-1) : null,
                                icon: Icon(
                                  Icons.skip_previous_rounded,
                                  size: 28,
                                  color: canPrev
                                      ? (isDark
                                          ? Colors.white
                                          : const Color(0xFF1E293B))
                                      : (isDark
                                          ? Colors.white24
                                          : const Color(0xFF94A3B8)),
                                ),
                              ),

                              const SizedBox(width: 2),

                              // Center Glossy Cyan-Blue Circular Play/Pause Button
                              GestureDetector(
                                onTap: _togglePlay,
                                child: AnimatedContainer(
                                  duration: const Duration(milliseconds: 200),
                                  width: 54,
                                  height: 54,
                                  decoration: BoxDecoration(
                                    gradient: LinearGradient(
                                      colors: active
                                          ? const [
                                              Color(0xFF0284C7),
                                              Color(0xFF0369A1),
                                            ]
                                          : const [
                                              Color(0xFF4FC3F7),
                                              Color(0xFF0288D1),
                                            ],
                                      begin: Alignment.topCenter,
                                      end: Alignment.bottomCenter,
                                    ),
                                    shape: BoxShape.circle,
                                    border: Border.all(
                                      color: Colors.white
                                          .withValues(alpha: 0.45),
                                      width: 1.6,
                                    ),
                                    boxShadow: [
                                      BoxShadow(
                                        color: const Color(0xFF0EA5E9)
                                            .withValues(alpha: 0.40),
                                        blurRadius: 14,
                                        offset: const Offset(0, 5),
                                      ),
                                    ],
                                  ),
                                  child: Icon(
                                    active
                                        ? Icons.pause_rounded
                                        : Icons.play_arrow_rounded,
                                    color: Colors.white,
                                    size: 30,
                                  ),
                                ),
                              ),

                              const SizedBox(width: 2),

                              // Next Ayah `⏭`
                              IconButton(
                                visualDensity: VisualDensity.compact,
                                padding: const EdgeInsets.all(6),
                                constraints: const BoxConstraints(
                                  minWidth: 36,
                                  minHeight: 36,
                                ),
                                onPressed: canNext ? () => _stepAyah(1) : null,
                                icon: Icon(
                                  Icons.skip_next_rounded,
                                  size: 28,
                                  color: canNext
                                      ? (isDark
                                          ? Colors.white
                                          : const Color(0xFF1E293B))
                                      : (isDark
                                          ? Colors.white24
                                          : const Color(0xFF94A3B8)),
                                ),
                              ),

                              const SizedBox(width: 6),

                              // `✓ Sudah hafal` Glossy Blue-Cyan Pill Button
                              Expanded(
                                child: GestureDetector(
                                  onTap: _completeBlockAndContinue,
                                  child: Container(
                                    height: 46,
                                    decoration: BoxDecoration(
                                      gradient: const LinearGradient(
                                        colors: [
                                          Color(0xFF38C6F4),
                                          Color(0xFF0288D1),
                                        ],
                                        begin: Alignment.topCenter,
                                        end: Alignment.bottomCenter,
                                      ),
                                      borderRadius: BorderRadius.circular(15),
                                      border: Border.all(
                                        color: Colors.white
                                            .withValues(alpha: 0.35),
                                        width: 1.2,
                                      ),
                                      boxShadow: [
                                        BoxShadow(
                                          color: const Color(0xFF0288D1)
                                              .withValues(alpha: 0.34),
                                          blurRadius: 12,
                                          offset: const Offset(0, 4),
                                        ),
                                      ],
                                    ),
                                    child: Row(
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      children: [
                                        const Icon(
                                          Icons.check_rounded,
                                          color: Colors.white,
                                          size: 20,
                                        ),
                                        const SizedBox(width: 6),
                                        Flexible(
                                          child: Text(
                                            _isId
                                                ? 'Sudah hafal'
                                                : 'Memorized',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              color: Colors.white,
                                              fontSize: 14.5,
                                              fontWeight: FontWeight.w800,
                                              letterSpacing: 0.1,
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

  Widget _buildWordTile({
    required String word,
    required bool highlighted,
    required bool isDark,
    required VoidCallback onTap,
  }) {
    final Color idleBg =
        isDark ? const Color(0xFF172933) : const Color(0xFFF9F4E8);
    final Color idleBorder =
        isDark ? const Color(0xFF2C4554) : const Color(0xFFE7DBC5);
    final Color idleUnderline =
        isDark ? const Color(0xFF6B5B3E) : const Color(0xFFC8A977);

    final Color activeBg = isDark
        ? const Color(0xFFF59E0B).withValues(alpha: 0.34)
        : const Color(0xFFFEF08A);
    final Color activeBorder = const Color(0xFFF59E0B);
    final Color activeUnderline = const Color(0xFFD97706);

    return GestureDetector(
      onTap: onTap,
      child: AnimatedScale(
        scale: highlighted ? 1.06 : 1.0,
        duration: const Duration(milliseconds: 160),
        curve: Curves.easeOutBack,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          curve: Curves.easeOut,
          decoration: BoxDecoration(
            color: highlighted ? activeBg : idleBg,
            borderRadius: BorderRadius.circular(11),
            border: Border.all(
              color: highlighted ? activeBorder : idleBorder,
              width: highlighted ? 1.8 : 1.0,
            ),
            boxShadow: highlighted
                ? [
                    BoxShadow(
                      color: const Color(0xFFF59E0B).withValues(alpha: 0.36),
                      blurRadius: 12,
                      offset: const Offset(0, 3),
                    ),
                  ]
                : [
                    BoxShadow(
                      color: Colors.black
                          .withValues(alpha: isDark ? 0.14 : 0.03),
                      blurRadius: 3,
                      offset: const Offset(0, 1),
                    ),
                  ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 6, 12, 4),
                child: Text(
                  word,
                  style: TextStyle(
                    fontFamily: QuranTypography.quranWordsFont,
                    fontFamilyFallback: const ['AmiriQuran', 'Amiri'],
                    color: highlighted
                        ? (isDark
                            ? const Color(0xFFFFFBEB)
                            : const Color(0xFF0F172A))
                        : (isDark
                            ? const Color(0xFFF1F5F9)
                            : const Color(0xFF0F172A)),
                    fontSize: 32,
                    height: 1.55,
                  ),
                ),
              ),
              Container(
                height: highlighted ? 3.0 : 2.2,
                width: 34,
                margin: const EdgeInsets.only(bottom: 1),
                decoration: BoxDecoration(
                  color: highlighted ? activeUnderline : idleUnderline,
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _squareHeaderButton({
    required IconData icon,
    required double iconSize,
    required bool isDark,
    required bool active,
    required Color accentBlue,
    required ThemeColors c,
    required VoidCallback onTap,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: Container(
        width: 40,
        height: 40,
        decoration: BoxDecoration(
          color: active
              ? accentBlue.withValues(alpha: 0.16)
              : (isDark ? Colors.white.withValues(alpha: 0.08) : Colors.white),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: active
                ? accentBlue
                : (isDark
                    ? Colors.white.withValues(alpha: 0.12)
                    : const Color(0xFFE2E8F0)),
          ),
          boxShadow: isDark
              ? null
              : [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.04),
                    blurRadius: 6,
                    offset: const Offset(0, 2),
                  ),
                ],
        ),
        child: Icon(
          icon,
          color: active
              ? accentBlue
              : (isDark ? Colors.white : const Color(0xFF334155)),
          size: iconSize,
        ),
      ),
    );
  }
}

/// Crisp 8-pointed Islamic Khatam star icon for the Ayah pill badge.
class _KhatamStarIcon extends StatelessWidget {
  final double size;
  final Color color;

  const _KhatamStarIcon({
    required this.size,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _KhatamStarPainter(color: color),
      ),
    );
  }
}

class _KhatamStarPainter extends CustomPainter {
  final Color color;
  const _KhatamStarPainter({required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final outerR = size.width * 0.46;
    final innerR = size.width * 0.30;
    final path = Path();
    const int points = 8;
    for (int i = 0; i < points * 2; i++) {
      final r = i.isEven ? outerR : innerR;
      final angle = (i * math.pi / points) - (math.pi / 2);
      final pt = Offset(
        center.dx + r * math.cos(angle),
        center.dy + r * math.sin(angle),
      );
      if (i == 0) {
        path.moveTo(pt.dx, pt.dy);
      } else {
        path.lineTo(pt.dx, pt.dy);
      }
    }
    path.close();

    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.25
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(path, stroke);
    canvas.drawCircle(center, size.width * 0.14, stroke);
  }

  @override
  bool shouldRepaint(covariant _KhatamStarPainter oldDelegate) =>
      oldDelegate.color != color;
}
