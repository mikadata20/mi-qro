import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';

import '../audio/quran_audio_service.dart';
import '../core/app_state.dart';
import '../core/highlighting_controller.dart';
import '../core/prayer_flow_models.dart';
import '../core/prayer_schedule_service.dart';
import '../core/sholat_posture.dart';
import '../core/sholat_tutor_models.dart';
import '../iqro/iqro_audio_service.dart';
import 'live_sholat_view.dart';
import 'widgets/animated_sholat_rig.dart';
import 'widgets/hafiz_kids_ui.dart';
import 'widgets/mipray_kids_widgets.dart';

/// Autonomous Sholat Tutor Player (Mode Pembelajaran Sholat Otonom):
/// Continuously guides beginners/learners through Niat -> Takbir -> Iftitah ->
/// Al-Fatihah/Surah (authentic Qori audio) -> Ruku' -> I'tidal -> Sujud ->
/// Tasyahud -> Salam with smooth interpolated skeletal animations and audio.
class SholatTutorScreen extends StatefulWidget {
  final PrayerSlotKind initialSlot;

  const SholatTutorScreen({
    super.key,
    this.initialSlot = PrayerSlotKind.subuh,
  });

  static Future<void> show(
    BuildContext context, {
    PrayerSlotKind initialSlot = PrayerSlotKind.subuh,
  }) {
    return Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => SholatTutorScreen(initialSlot: initialSlot),
      ),
    );
  }

  @override
  State<SholatTutorScreen> createState() => _SholatTutorScreenState();
}

class _SholatTutorScreenState extends State<SholatTutorScreen> {
  static const List<PrayerSlotKind> _fiveWaktu = [
    PrayerSlotKind.subuh,
    PrayerSlotKind.dzuhur,
    PrayerSlotKind.ashar,
    PrayerSlotKind.maghrib,
    PrayerSlotKind.isya,
  ];

  late PrayerSlotKind _slot;
  SholatRoleVariant _role = SholatRoleVariant.munfarid;
  bool _includeQunutSubuh = true;
  int _firstSurah = 103; // Al-Asr
  int _secondSurah = 112; // Al-Ikhlas
  late List<SholatTutorStep> _steps;

  int _stepIdx = 0;
  bool _isPlaying = false;
  bool _loopCurrentStep = false;
  bool _voiceEnabled = true;
  bool _guideNarration = true;
  bool _blindQuizMode = false; // Hides Latin/Translation for self-testing
  double _speed = 1.0; // 0.75 (Beginner) or 1.0 (Normal)

  int _remainingSeconds = 0;
  int _totalStepSeconds = 1;
  int _activeRepeat = 1;
  int? _activeQuranAyah;
  bool _completedAllSteps = false;
  final Set<int> _kidsQuizClaimedSteps = <int>{};
  bool _kidsCompletionXpAwarded = false;

  Timer? _countdownTimer;
  AudioPlayer? _quranPlayer;
  int _playEpoch = 0;

  @override
  void initState() {
    super.initState();
    _slot = widget.initialSlot.isFiveDailyFardhu
        ? widget.initialSlot
        : PrayerSlotKind.subuh;
    _rebuildCurriculum(resetStep: true);
    unawaited(QuranAudioService.instance.stop());
    unawaited(PrayerScheduleService.instance.ensureLoaded());
  }

  @override
  void dispose() {
    _stopAutonomousEngine();
    unawaited(_quranPlayer?.dispose());
    super.dispose();
  }

  bool get _isId => AppState.instance.isIndonesian;

  SholatTutorStep get _currentStep =>
      _steps[_stepIdx.clamp(0, _steps.length - 1)];

  int _scaledSeconds(int baseSeconds) {
    return math.max(3, (baseSeconds / _speed).round());
  }

  void _rebuildCurriculum({bool resetStep = false}) {
    _stopAutonomousEngine();
    _steps = SholatTutorCurriculum.buildSteps(
      slot: _slot,
      role: _role,
      includeQunutSubuh: _includeQunutSubuh,
      firstRakaatSurah: _firstSurah,
      secondRakaatSurah: _secondSurah,
    );
    if (resetStep) {
      _stepIdx = 0;
      _completedAllSteps = false;
      _kidsQuizClaimedSteps.clear();
      _kidsCompletionXpAwarded = false;
    } else {
      _stepIdx = _stepIdx.clamp(0, _steps.length - 1);
    }
    _syncCountersForStep();
  }

  void _syncCountersForStep() {
    final s = _currentStep;
    _totalStepSeconds = _scaledSeconds(s.durationSeconds);
    _remainingSeconds = _totalStepSeconds;
    _activeRepeat = 1;
    _activeQuranAyah = s.quranStartAyah;
  }

  void _stopAutonomousEngine() {
    _playEpoch++;
    _countdownTimer?.cancel();
    _countdownTimer = null;
    _isPlaying = false;
    unawaited(IqroAudioService.instance.stop());
    unawaited(_quranPlayer?.stop());
  }

  Future<void> _selectStep(int index, {bool autoPlayIfActive = false}) async {
    final bool wasPlaying = _isPlaying;
    _stopAutonomousEngine();
    setState(() {
      _stepIdx = index.clamp(0, _steps.length - 1);
      _completedAllSteps = false;
      _syncCountersForStep();
    });
    if (wasPlaying || autoPlayIfActive) {
      await _startAutonomousPlay();
    }
  }

  Future<void> _showStepsAndSettingsSheet({
    required BuildContext context,
    required Color cardBg,
    required Color border,
    required Color primaryText,
    required Color mutedText,
    required bool isId,
  }) {
    const Color emerald = Color(0xFF10B981);
    const Color gold = Color(0xFFD4AF37);
    return showModalBottomSheet<void>(
      context: context,
      backgroundColor: cardBg,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) => SafeArea(
          child: SizedBox(
            height: math.min(540, MediaQuery.sizeOf(ctx).height * 0.72),
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 12, 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          '${_slot.label(isId: isId)} • ${isId ? "Daftar Gerakan & Peran" : "Steps & Role"}',
                          style: TextStyle(
                            color: primaryText,
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      PopupMenuButton<SholatRoleVariant>(
                        tooltip: isId ? 'Peran Niat' : 'Intention Role',
                        color: cardBg,
                        onSelected: (r) {
                          setState(() {
                            _role = r;
                            _rebuildCurriculum(resetStep: false);
                          });
                          setSheetState(() {});
                        },
                        itemBuilder: (_) => [
                          for (final r in SholatRoleVariant.values)
                            PopupMenuItem(
                              value: r,
                              child: Text(
                                r.label(isId: isId),
                                style:
                                    TextStyle(color: primaryText, fontSize: 13),
                              ),
                            ),
                        ],
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 6),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: border),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.person_outline_rounded,
                                  size: 14, color: gold),
                              const SizedBox(width: 4),
                              Text(
                                _role.label(isId: isId),
                                style: TextStyle(
                                  color: primaryText,
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      if (_slot == PrayerSlotKind.subuh) ...[
                        const SizedBox(width: 6),
                        FilterChip(
                          visualDensity: VisualDensity.compact,
                          selected: _includeQunutSubuh,
                          selectedColor: gold.withValues(alpha: 0.22),
                          checkmarkColor: gold,
                          backgroundColor: cardBg,
                          side: BorderSide(
                              color: _includeQunutSubuh ? gold : border),
                          label: Text(
                            'Qunut',
                            style: TextStyle(
                              color: _includeQunutSubuh ? gold : mutedText,
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          onSelected: (v) {
                            setState(() {
                              _includeQunutSubuh = v;
                              _rebuildCurriculum(resetStep: false);
                            });
                            setSheetState(() {});
                          },
                        ),
                      ],
                    ],
                  ),
                ),
                Divider(height: 1, color: border),
                Expanded(
                  child: ListView.builder(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    itemCount: _steps.length,
                    itemBuilder: (_, idx) {
                      final st = _steps[idx];
                      final isCur = idx == _stepIdx;
                      return ListTile(
                        dense: true,
                        leading: CircleAvatar(
                          radius: 13,
                          backgroundColor: isCur
                              ? emerald
                              : emerald.withValues(alpha: 0.14),
                          child: Text(
                            '${idx + 1}',
                            style: TextStyle(
                              color: isCur ? Colors.white : emerald,
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        title: Text(
                          'Rakaat ${st.rakaatNumber} • ${st.title(isId: isId)}',
                          style: TextStyle(
                            color: isCur ? emerald : primaryText,
                            fontSize: 13,
                            fontWeight:
                                isCur ? FontWeight.w800 : FontWeight.w600,
                          ),
                        ),
                        trailing: Text(
                          '${st.durationSeconds}d',
                          style: TextStyle(color: mutedText, fontSize: 11.5),
                        ),
                        onTap: () {
                          Navigator.of(ctx).pop();
                          unawaited(_selectStep(idx));
                        },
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

  Future<void> _togglePlayPause() async {
    if (_isPlaying) {
      _stopAutonomousEngine();
      if (mounted) setState(() {});
      return;
    }
    if (_completedAllSteps) {
      _stepIdx = 0;
      _completedAllSteps = false;
      _syncCountersForStep();
    }
    await _startAutonomousPlay();
  }

  Future<void> _startAutonomousPlay() async {
    final int epoch = ++_playEpoch;
    final SholatTutorStep step = _currentStep;
    setState(() {
      _isPlaying = true;
      _completedAllSteps = false;
      _totalStepSeconds = _scaledSeconds(step.durationSeconds);
      _remainingSeconds = _totalStepSeconds;
      _activeRepeat = 1;
      _activeQuranAyah = step.quranStartAyah;
    });

    // Visual ticker runs alongside audio to guarantee smooth countdown + repeat indicator
    _countdownTimer?.cancel();
    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted || epoch != _playEpoch || !_isPlaying) {
        t.cancel();
        return;
      }
      setState(() {
        if (_remainingSeconds > 0) {
          _remainingSeconds--;
        }
        if (step.repeatCount > 1 && !_voiceEnabled) {
          final int elapsed = (_totalStepSeconds - _remainingSeconds)
              .clamp(0, _totalStepSeconds);
          final double frac = elapsed / math.max(1, _totalStepSeconds);
          _activeRepeat =
              (frac * step.repeatCount).floor().clamp(0, step.repeatCount - 1) +
                  1;
        }
      });
      if (_remainingSeconds <= 0 && !_voiceEnabled) {
        t.cancel();
        unawaited(_onStepFinished(epoch));
      }
    });

    if (!_voiceEnabled) return;

    // 1. Optional brief step action guidance in Indonesian / English
    if (_guideNarration) {
      final String cue = _isId ? step.titleId : step.titleEn;
      await IqroAudioService.instance.speakTtsPhrase(
        text: cue,
        lang: _isId ? 'id-ID' : 'en-US',
        rateMultiplier: _speed == 0.75 ? 0.92 : 1.08,
        maxWaitMs: 3600,
      );
      if (!mounted || epoch != _playEpoch || !_isPlaying) return;
      await Future<void>.delayed(const Duration(milliseconds: 260));
      if (!mounted || epoch != _playEpoch || !_isPlaying) return;
    }

    // 2. Recite Arabic step audio:
    //    - Al-Fatihah / Surahs -> Authentic Qori recitation via EveryAyah + VerseAudioPlayer
    //    - Takbir / Iftitah / Tasbih / Qunut / Tasyahud / Salam -> Arabic TTS
    if (step.hasQuranRecitation &&
        step.quranSurah != null &&
        step.quranStartAyah != null &&
        step.quranEndAyah != null) {
      await _playQuranRange(
        surah: step.quranSurah!,
        startAyah: step.quranStartAyah!,
        endAyah: step.quranEndAyah!,
        epoch: epoch,
      );
    } else {
      await _playArabicDhikrStep(step, epoch);
    }

    if (!mounted || epoch != _playEpoch || !_isPlaying) return;

    // Ensure serene pause (tuma'ninah) if audio finished quickly
    while (_remainingSeconds > 0 && mounted && epoch == _playEpoch && _isPlaying) {
      final int wait = math.min(_remainingSeconds, 2);
      if (wait <= 0) break;
      await Future<void>.delayed(const Duration(milliseconds: 500));
    }

    if (!mounted || epoch != _playEpoch || !_isPlaying) return;
    await _onStepFinished(epoch);
  }

  Future<void> _playQuranRange({
    required int surah,
    required int startAyah,
    required int endAyah,
    required int epoch,
  }) async {
    _quranPlayer ??= AudioPlayer();
    final player = _quranPlayer!;
    final qari = QuranAudioService.instance.selectedQari;

    for (int ayah = startAyah; ayah <= endAyah; ayah++) {
      if (!mounted || epoch != _playEpoch || !_isPlaying) return;
      setState(() => _activeQuranAyah = ayah);
      try {
        final source = await VerseAudioPlayer.createAyahAudioSource(
          surah,
          ayah,
          qari: qari,
        );
        if (!mounted || epoch != _playEpoch || !_isPlaying) return;
        await player.setAudioSource(source);
        await player.setSpeed(_speed);
        if (!mounted || epoch != _playEpoch || !_isPlaying) return;
        await player
            .play()
            .timeout(const Duration(seconds: 25), onTimeout: () {});
      } catch (_) {
        // Offline or stream fallback: rely cleanly on step countdown timer
        break;
      }
      if (!mounted || epoch != _playEpoch || !_isPlaying) return;
      await Future<void>.delayed(const Duration(milliseconds: 220));
    }
  }

  Future<void> _playArabicDhikrStep(SholatTutorStep step, int epoch) async {
    final String speakableArabic = step.arabicText
        .replaceAll(RegExp(r'\(×٣\)|\(×3\)'), '')
        .replaceAll('...', ' ')
        .trim();

    for (int r = 1; r <= step.repeatCount; r++) {
      if (!mounted || epoch != _playEpoch || !_isPlaying) return;
      setState(() => _activeRepeat = r);
      final bool spoke = await IqroAudioService.instance.speakTtsPhrase(
        text: speakableArabic,
        lang: 'ar-SA',
        rateMultiplier: _speed == 0.75 ? 0.85 : 1.0,
        maxWaitMs: 11000,
      );
      if (!mounted || epoch != _playEpoch || !_isPlaying) return;
      if (!spoke) break;
      if (r < step.repeatCount) {
        await Future<void>.delayed(const Duration(milliseconds: 350));
      }
    }
  }

  Future<void> _onStepFinished(int epoch) async {
    if (!mounted || epoch != _playEpoch || !_isPlaying) return;
    _countdownTimer?.cancel();

    if (_loopCurrentStep) {
      await Future<void>.delayed(const Duration(milliseconds: 450));
      if (!mounted || epoch != _playEpoch || !_isPlaying) return;
      await _startAutonomousPlay();
      return;
    }

    if (_stepIdx + 1 < _steps.length) {
      setState(() {
        _stepIdx++;
        _syncCountersForStep();
      });
      await Future<void>.delayed(const Duration(milliseconds: 400));
      if (!mounted || epoch != _playEpoch || !_isPlaying) return;
      await _startAutonomousPlay();
      return;
    }

    // Prayer finished completely!
    setState(() {
      _isPlaying = false;
      _completedAllSteps = true;
      _remainingSeconds = 0;
    });
    if (_slot.isFiveDailyFardhu) {
      unawaited(PrayerScheduleService.instance.markSlotCompleted(_slot));
    }
    if (AppState.instance.isKidsMode && !_kidsCompletionXpAwarded) {
      _kidsCompletionXpAwarded = true;
      unawaited(
        AppState.instance.awardKidsProgress(
          xp: 40,
          coins: 15,
          streakDelta: 1,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: AppState.instance.tahfizKidsModeNotifier,
      builder: (context, isKids, _) => _buildScreen(context, isKids: isKids),
    );
  }

  Widget _buildScreen(BuildContext context, {required bool isKids}) {
    final bool isId = _isId;
    final bool isDark = !isKids && AppState.instance.isDarkMode;
    final Color bg = isKids
        ? Colors.transparent
        : (isDark ? const Color(0xFF060B09) : const Color(0xFFF6F5F0));
    final Color cardBg = isKids
        ? Colors.white.withValues(alpha: 0.96)
        : (isDark ? const Color(0xFF101916) : Colors.white);
    final Color border = isKids
        ? const Color(0xFFBAE6FD)
        : (isDark ? Colors.white12 : Colors.black12);
    final Color primaryText = isKids
        ? KidsToyboxTheme.inkDark
        : (isDark ? const Color(0xFFF3EFE6) : const Color(0xFF141B18));
    final Color mutedText = isKids
        ? KidsToyboxTheme.inkMuted
        : (isDark ? Colors.white60 : Colors.black54);
    const Color emerald = Color(0xFF10B981);
    const Color gold = Color(0xFFD4AF37);

    final SholatTutorStep step = _currentStep;
    final int totalRakaats = SholatTutorCurriculum.rakaatCountFor(_slot);
    final bool isWide = MediaQuery.sizeOf(context).width >= 760;

    final Widget scaffold = Scaffold(
      backgroundColor: bg,
      body: SafeArea(
        child: Column(
          children: [
            // ── Compact Single-Row Top Bar (48-54px) ───────────────────────
            SizedBox(
              height: isKids ? 54 : 48,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: Row(
                  children: [
                    if (isKids)
                      Kids3DCircleButton(
                        icon: Icons.arrow_back_rounded,
                        palette: KidsToyboxTheme.sky,
                        size: 34,
                        iconSize: 18,
                        onTap: () {
                          _stopAutonomousEngine();
                          Navigator.of(context).pop();
                        },
                      )
                    else
                      IconButton(
                        constraints:
                            const BoxConstraints.tightFor(width: 34, height: 34),
                        padding: EdgeInsets.zero,
                        iconSize: 20,
                        icon: Icon(Icons.arrow_back_rounded, color: primaryText),
                        onPressed: () {
                          _stopAutonomousEngine();
                          Navigator.of(context).pop();
                        },
                      ),
                    const SizedBox(width: 4),
                    // Prayer Selector Dropdown Pill (saves whole row of chips)
                    PopupMenuButton<PrayerSlotKind>(
                      tooltip: isId ? 'Pilih Sholat 5 Waktu' : 'Select Prayer',
                      color: cardBg,
                      onSelected: (s) {
                        setState(() {
                          _slot = s;
                          _rebuildCurriculum(resetStep: true);
                        });
                      },
                      itemBuilder: (_) => [
                        for (final s in _fiveWaktu)
                          PopupMenuItem(
                            value: s,
                            child: Text(
                              '${s.label(isId: isId)} (${SholatTutorCurriculum.rakaatCountFor(s)}R)',
                              style: TextStyle(
                                color: _slot == s ? emerald : primaryText,
                                fontWeight: _slot == s
                                    ? FontWeight.w800
                                    : FontWeight.w600,
                                fontSize: 13,
                              ),
                            ),
                          ),
                      ],
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 9, vertical: 5),
                        decoration: BoxDecoration(
                          color: isKids
                              ? const Color(0xFFFEF3C7)
                              : emerald.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: isKids
                                ? const Color(0xFFF59E0B)
                                : emerald.withValues(alpha: 0.45),
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              '${_slot.label(isId: isId)} ${totalRakaats}R',
                              style: TextStyle(
                                color: isKids
                                    ? const Color(0xFF78350F)
                                    : primaryText,
                                fontSize: 12,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(width: 2),
                            Icon(
                              Icons.keyboard_arrow_down_rounded,
                              size: 16,
                              color: isKids
                                  ? const Color(0xFFD97706)
                                  : emerald,
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    // Tappable Step Index Pill -> opens full Steps & Role sheet
                    InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: () => unawaited(_showStepsAndSettingsSheet(
                        context: context,
                        cardBg: cardBg,
                        border: border,
                        primaryText: primaryText,
                        mutedText: mutedText,
                        isId: isId,
                      )),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 5),
                        decoration: BoxDecoration(
                          color: cardBg,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: border),
                        ),
                        child: Text(
                          '${_stepIdx + 1}/${_steps.length}',
                          style: TextStyle(
                            color: mutedText,
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ),
                    const Spacer(),
                    if (!isKids) ...[
                      // Quick switch to Live Sholat (Sajadah Pintar)
                      InkWell(
                        borderRadius: BorderRadius.circular(14),
                        onTap: () {
                          _stopAutonomousEngine();
                          unawaited(
                            LiveSholatScreen.show(context, initialSlot: _slot),
                          );
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 5),
                          decoration: BoxDecoration(
                            color: emerald.withValues(alpha: 0.18),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: emerald.withValues(alpha: 0.55),
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                Icons.sensors_rounded,
                                size: 13,
                                color: emerald,
                              ),
                              const SizedBox(width: 3),
                              Text(
                                'Live',
                                style: TextStyle(
                                  color: primaryText,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 5),
                    ],
                    // Compact Speed Pill (0.75x / 1.0x)
                    InkWell(
                      borderRadius: BorderRadius.circular(14),
                      onTap: () {
                        setState(() {
                          _speed = _speed == 1.0 ? 0.75 : 1.0;
                          _syncCountersForStep();
                        });
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 7, vertical: 5),
                        decoration: BoxDecoration(
                          color: (_speed < 1.0 ? gold : emerald)
                              .withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: (_speed < 1.0 ? gold : emerald)
                                .withValues(alpha: 0.4),
                          ),
                        ),
                        child: Text(
                          _speed < 1.0 ? '0.75x' : '1.0x',
                          style: TextStyle(
                            color: primaryText,
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 2),
                    // Blind Quiz Mode (hide Latin/Meaning to test memorization)
                    IconButton(
                      constraints:
                          const BoxConstraints.tightFor(width: 34, height: 34),
                      padding: EdgeInsets.zero,
                      tooltip: isId
                          ? 'Mode Uji Hafalan (Sembunyikan Latin)'
                          : 'Blind Self-Test Mode',
                      icon: Icon(
                        _blindQuizMode
                            ? Icons.visibility_off_rounded
                            : Icons.visibility_rounded,
                        color: _blindQuizMode ? gold : mutedText,
                        size: 18,
                      ),
                      onPressed: () =>
                          setState(() => _blindQuizMode = !_blindQuizMode),
                    ),
                  ],
                ),
              ),
            ),

            if (isKids)
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 4),
                child: Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  alignment: WrapAlignment.center,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    KidsTopStatsRow(isId: isId),
                    const MiPrayKidsModePill(isKids: true),
                  ],
                ),
              ),

            // ── Progress Bar (Toybox Star Bar in Kids, Slim 3px in Pro) ────
            if (isKids)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
                child: KidsStarProgressBar(
                  progress: (_stepIdx + 1) / _steps.length,
                  height: 9,
                ),
              )
            else
              LinearProgressIndicator(
                value: (_stepIdx + 1) / _steps.length,
                minHeight: 3,
                backgroundColor: border,
                valueColor: const AlwaysStoppedAnimation<Color>(emerald),
              ),

            // ── Center Animated Stage + Synced Text Cards ──────────────────
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 14),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 920),
                    child: Column(
                      children: [
                        if (isKids && _completedAllSteps) ...[
                          MiPrayKidsCelebrationBanner(
                            title: isId
                                ? 'MasyaAllah! Panduan Sholat Selesai! 🏆'
                                : 'MashaAllah! Salah Guide Complete! 🏆',
                            subtitle: isId
                                ? 'Kamu sudah menyelesaikan semua gerakan sholat ${_slot.label(isId: true)}!'
                                : 'You finished every posture of ${_slot.label(isId: false)} prayer!',
                            xpBadge: '+40 XP',
                          ),
                          const SizedBox(height: 12),
                        ],
                        isWide
                            ? Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Expanded(
                                    flex: 4,
                                    child: _buildAnimationStageCard(
                                      step: step,
                                      totalRakaats: totalRakaats,
                                      cardBg: cardBg,
                                      border: border,
                                      primaryText: primaryText,
                                      mutedText: mutedText,
                                      isDark: isDark,
                                      isId: isId,
                                      isKids: isKids,
                                    ),
                                  ),
                                  const SizedBox(width: 14),
                                  Expanded(
                                    flex: 6,
                                    child: _buildRecitationTextCard(
                                      step: step,
                                      cardBg: cardBg,
                                      border: border,
                                      primaryText: primaryText,
                                      mutedText: mutedText,
                                      isId: isId,
                                      isKids: isKids,
                                    ),
                                  ),
                                ],
                              )
                            : Column(
                                children: [
                                  _buildAnimationStageCard(
                                    step: step,
                                    totalRakaats: totalRakaats,
                                    cardBg: cardBg,
                                    border: border,
                                    primaryText: primaryText,
                                    mutedText: mutedText,
                                    isDark: isDark,
                                    isId: isId,
                                    isKids: isKids,
                                  ),
                                  const SizedBox(height: 12),
                                  _buildRecitationTextCard(
                                    step: step,
                                    cardBg: cardBg,
                                    border: border,
                                    primaryText: primaryText,
                                    mutedText: mutedText,
                                    isId: isId,
                                    isKids: isKids,
                                  ),
                                ],
                              ),
                      ],
                    ),
                  ),
                ),
              ),
            ),

            // ── Bottom Player Controls ─────────────────────────────────────
            Container(
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
              decoration: BoxDecoration(
                color: isKids ? Colors.white.withValues(alpha: 0.96) : cardBg,
                border: Border(top: BorderSide(color: border)),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      // Voice On/Off toggle
                      IconButton(
                        constraints: const BoxConstraints.tightFor(
                          width: 38,
                          height: 38,
                        ),
                        padding: EdgeInsets.zero,
                        tooltip: isId
                            ? 'Suara Panduan On/Off'
                            : 'Toggle Audio Guidance',
                        icon: Icon(
                          _voiceEnabled
                              ? Icons.volume_up_rounded
                              : Icons.volume_off_rounded,
                          color: _voiceEnabled ? emerald : mutedText,
                        ),
                        onPressed: () {
                          final next = !_voiceEnabled;
                          if (!next) {
                            unawaited(IqroAudioService.instance.stop());
                            unawaited(_quranPlayer?.stop());
                          }
                          setState(() => _voiceEnabled = next);
                        },
                      ),
                      const SizedBox(width: 2),
                      // Previous Step
                      IconButton(
                        constraints: const BoxConstraints.tightFor(
                          width: 38,
                          height: 38,
                        ),
                        padding: EdgeInsets.zero,
                        tooltip: isId ? 'Gerakan Sebelumnya' : 'Previous Step',
                        icon: Icon(
                          Icons.skip_previous_rounded,
                          size: 28,
                          color: _stepIdx > 0 ? primaryText : mutedText,
                        ),
                        onPressed: _stepIdx > 0
                            ? () => unawaited(_selectStep(_stepIdx - 1))
                            : null,
                      ),
                      const SizedBox(width: 6),
                      // Main Play / Pause Autonomous Button
                      Flexible(
                        child: isKids
                            ? Kids3DButton(
                                palette: _isPlaying
                                    ? KidsToyboxTheme.orange
                                    : KidsToyboxTheme.green,
                                borderRadius: 28,
                                showSparkle: !_isPlaying,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 10,
                                ),
                                onTap: () => unawaited(_togglePlayPause()),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      _isPlaying
                                          ? Icons.pause_rounded
                                          : (_completedAllSteps
                                              ? Icons.replay_rounded
                                              : Icons.play_arrow_rounded),
                                      size: 20,
                                      color: Colors.white,
                                    ),
                                    const SizedBox(width: 5),
                                    Flexible(
                                      child: Text(
                                        _isPlaying
                                            ? (isId ? 'Jeda' : 'Pause')
                                            : (_completedAllSteps
                                                ? (isId ? 'Ulangi!' : 'Replay!')
                                                : (isId ? 'Putar!' : 'Play!')),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 13.5,
                                          fontWeight: FontWeight.w900,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              )
                            : FilledButton.icon(
                                style: FilledButton.styleFrom(
                                  backgroundColor: emerald,
                                  foregroundColor: Colors.white,
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 18, vertical: 11),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(28),
                                  ),
                                ),
                                onPressed: () => unawaited(_togglePlayPause()),
                                icon: Icon(
                                  _isPlaying
                                      ? Icons.pause_rounded
                                      : (_completedAllSteps
                                          ? Icons.replay_rounded
                                          : Icons.play_arrow_rounded),
                                  size: 22,
                                ),
                                label: Text(
                                  _isPlaying
                                      ? (isId ? 'Jeda' : 'Pause')
                                      : (_completedAllSteps
                                          ? (isId ? 'Ulangi Sholat' : 'Replay')
                                          : (isId ? 'Putar Otonom' : 'Play All')),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                      ),
                      const SizedBox(width: 6),
                      // Next Step
                      IconButton(
                        constraints: const BoxConstraints.tightFor(
                          width: 38,
                          height: 38,
                        ),
                        padding: EdgeInsets.zero,
                        tooltip: isId ? 'Gerakan Berikutnya' : 'Next Step',
                        icon: Icon(
                          Icons.skip_next_rounded,
                          size: 28,
                          color: _stepIdx + 1 < _steps.length
                              ? primaryText
                              : mutedText,
                        ),
                        onPressed: _stepIdx + 1 < _steps.length
                            ? () => unawaited(_selectStep(_stepIdx + 1))
                            : null,
                      ),
                      const SizedBox(width: 2),
                      // Loop Current Movement Toggle
                      IconButton(
                        constraints: const BoxConstraints.tightFor(
                          width: 38,
                          height: 38,
                        ),
                        padding: EdgeInsets.zero,
                        tooltip: isId
                            ? 'Ulangi Gerakan Ini Terus'
                            : 'Loop This Movement',
                        icon: Icon(
                          Icons.repeat_one_rounded,
                          color: _loopCurrentStep ? gold : mutedText,
                        ),
                        onPressed: () => setState(
                            () => _loopCurrentStep = !_loopCurrentStep),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );

    return isKids ? KidsToyboxBackdrop(child: scaffold) : scaffold;
  }

  Widget _buildAnimationStageCard({
    required SholatTutorStep step,
    required int totalRakaats,
    required Color cardBg,
    required Color border,
    required Color primaryText,
    required Color mutedText,
    required bool isDark,
    required bool isId,
    required bool isKids,
  }) {
    const Color emerald = Color(0xFF10B981);
    const Color gold = Color(0xFFD4AF37);
    final double timerProgress = _totalStepSeconds > 0
        ? (_remainingSeconds / _totalStepSeconds).clamp(0.0, 1.0)
        : 1.0;

    final Widget stageBody = Column(
      children: [
        Row(
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: isKids
                    ? const Color(0xFFFEF3C7)
                    : gold.withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                '${isId ? "Rakaat" : "Rakaat"} ${step.rakaatNumber} / $totalRakaats',
                style: TextStyle(
                  color: isKids ? const Color(0xFFB45309) : gold,
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                step.posture.label(isId: isId),
                style: const TextStyle(
                  color: emerald,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            if (isKids)
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: KidsMascot(
                  type: KidsMascotType.hufiExplorer,
                  mood: _isPlaying ? KidsMascotMood.happy : KidsMascotMood.idle,
                  size: 32,
                ),
              ),
            SizedBox(
              width: 34,
              height: 34,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  CircularProgressIndicator(
                    value: timerProgress,
                    strokeWidth: 3,
                    backgroundColor: border,
                    valueColor: AlwaysStoppedAnimation<Color>(
                      _isPlaying ? emerald : gold,
                    ),
                  ),
                  Text(
                    '$_remainingSeconds',
                    style: TextStyle(
                      color: primaryText,
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Container(
          padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 12),
          decoration: BoxDecoration(
            color: isKids
                ? const Color(0xFFE0F2FE).withValues(alpha: 0.55)
                : (isDark
                    ? Colors.white.withValues(alpha: 0.03)
                    : const Color(0xFFF3EFE6)),
            borderRadius: BorderRadius.circular(18),
          ),
          child: AnimatedSholatRig(
            posture: step.posture,
            size: 168,
            accentColor: step.posture == SholatPosture.qunut ? gold : emerald,
            figureColor: primaryText,
            isPlaying: _isPlaying,
          ),
        ),
        const SizedBox(height: 10),
        if (step.repeatCount > 1)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
              decoration: BoxDecoration(
                color: emerald.withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                '${isId ? "Bacaan ke" : "Repetition"} $_activeRepeat / ${step.repeatCount}',
                style: const TextStyle(
                  color: emerald,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ),
        Text(
          step.instruction(isId: isId),
          textAlign: TextAlign.center,
          style: TextStyle(
            color: primaryText.withValues(alpha: 0.88),
            fontSize: 12.5,
            height: 1.4,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );

    if (isKids) {
      return KidsDashedCard(
        key: const ValueKey('sholat_tutor_kids_stage_card'),
        backgroundColor: Colors.white.withValues(alpha: 0.96),
        borderColor: const Color(0xFF38BDF8),
        outerBorderColor: const Color(0xFFBAE6FD),
        padding: const EdgeInsets.all(14),
        child: stageBody,
      );
    }

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: (_isPlaying ? emerald : gold).withValues(alpha: 0.35),
        ),
      ),
      child: stageBody,
    );
  }

  Widget _buildRecitationTextCard({
    required SholatTutorStep step,
    required Color cardBg,
    required Color border,
    required Color primaryText,
    required Color mutedText,
    required bool isId,
    required bool isKids,
  }) {
    const Color emerald = Color(0xFF10B981);
    const Color gold = Color(0xFFD4AF37);
    final bool stepQuizClaimed = _kidsQuizClaimedSteps.contains(_stepIdx);

    final Widget textBody = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                step.title(isId: isId),
                style: TextStyle(
                  color: primaryText,
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            if (step.hasQuranRecitation && _activeQuranAyah != null)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                decoration: BoxDecoration(
                  color: emerald.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  'Ayat $_activeQuranAyah / ${step.quranEndAyah}',
                  style: const TextStyle(
                    color: emerald,
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
          decoration: BoxDecoration(
            color: isKids
                ? const Color(0xFFFFFBEB)
                : gold.withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: isKids
                  ? const Color(0xFFFBBF24)
                  : gold.withValues(alpha: 0.25),
            ),
          ),
          child: SelectableText(
            step.arabicText,
            textDirection: TextDirection.rtl,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontFamily: QuranTypography.quranWordsFont,
              fontFamilyFallback: const ['AmiriQuran', 'Amiri'],
              fontSize: isKids ? 27 : 25,
              height: 1.75,
              color: primaryText,
            ),
          ),
        ),
        const SizedBox(height: 12),
        if (!_blindQuizMode) ...[
          Text(
            step.latinText,
            style: TextStyle(
              color: isKids ? const Color(0xFF0369A1) : gold,
              fontSize: 13.5,
              height: 1.45,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            step.translation(isId: isId),
            style: TextStyle(
              color: mutedText,
              fontSize: 12.5,
              height: 1.45,
            ),
          ),
        ] else ...[
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: gold.withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              children: [
                const Icon(Icons.visibility_off_rounded,
                    size: 16, color: gold),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    isId
                        ? 'Mode Uji Hafalan Aktif — teks Latin & Arti disembunyikan'
                        : 'Blind Test Active — transliteration & meaning hidden',
                    style: TextStyle(
                      color: mutedText,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (isKids) ...[
            const SizedBox(height: 10),
            Kids3DButton(
              key: const ValueKey('sholat_tutor_kids_quiz_claim_btn'),
              palette:
                  stepQuizClaimed ? KidsToyboxTheme.white : KidsToyboxTheme.green,
              showSparkle: !stepQuizClaimed,
              onTap: stepQuizClaimed
                  ? null
                  : () {
                      setState(() => _kidsQuizClaimedSteps.add(_stepIdx));
                      unawaited(
                        AppState.instance.awardKidsProgress(xp: 10, coins: 5),
                      );
                    },
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    stepQuizClaimed
                        ? Icons.verified_rounded
                        : Icons.star_rounded,
                    color: stepQuizClaimed
                        ? const Color(0xFF16A34A)
                        : Colors.white,
                    size: 18,
                  ),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      stepQuizClaimed
                          ? (isId
                              ? 'Lulus Kuis Langkah Ini ✓'
                              : 'Step Quiz Passed ✓')
                          : (isId
                              ? 'Aku Hafal Bacaan Ini! (+10 XP)'
                              : 'I Memorized This! (+10 XP)'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: stepQuizClaimed
                            ? const Color(0xFF15803D)
                            : Colors.white,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            ActionChip(
              avatar: Icon(
                _guideNarration
                    ? Icons.record_voice_over_rounded
                    : Icons.voice_over_off_rounded,
                size: 15,
                color: _guideNarration ? emerald : mutedText,
              ),
              label: Text(
                isId ? 'Narasi Langkah' : 'Step Voice Cue',
                style: TextStyle(
                  color: primaryText,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
              backgroundColor: cardBg,
              side: BorderSide(color: _guideNarration ? emerald : border),
              onPressed: () =>
                  setState(() => _guideNarration = !_guideNarration),
            ),
            if (step.rakaatNumber <= 2)
              PopupMenuButton<int>(
                tooltip: isId ? 'Ganti Surah Pendek' : 'Switch Short Surah',
                color: cardBg,
                onSelected: (s) {
                  setState(() {
                    if (step.rakaatNumber == 1) {
                      _firstSurah = s;
                    } else {
                      _secondSurah = s;
                    }
                    _rebuildCurriculum(resetStep: false);
                  });
                },
                itemBuilder: (_) => [
                  PopupMenuItem(
                    value: 103,
                    child: Text(
                      '103. Al-\'Ashr',
                      style: TextStyle(color: primaryText, fontSize: 13),
                    ),
                  ),
                  PopupMenuItem(
                    value: 108,
                    child: Text(
                      '108. Al-Kautsar',
                      style: TextStyle(color: primaryText, fontSize: 13),
                    ),
                  ),
                  PopupMenuItem(
                    value: 112,
                    child: Text(
                      '112. Al-Ikhlas',
                      style: TextStyle(color: primaryText, fontSize: 13),
                    ),
                  ),
                  PopupMenuItem(
                    value: 113,
                    child: Text(
                      '113. Al-Falaq',
                      style: TextStyle(color: primaryText, fontSize: 13),
                    ),
                  ),
                ],
                child: Chip(
                  avatar: const Icon(Icons.menu_book_rounded,
                      size: 15, color: gold),
                  label: Text(
                    isId ? 'Ganti Surah' : 'Change Surah',
                    style: TextStyle(
                      color: primaryText,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  backgroundColor: cardBg,
                  side: BorderSide(color: border),
                ),
              ),
          ],
        ),
      ],
    );

    if (isKids) {
      return KidsDashedCard(
        key: const ValueKey('sholat_tutor_kids_text_card'),
        backgroundColor: KidsToyboxTheme.parchment,
        borderColor: const Color(0xFFF59E0B),
        outerBorderColor: const Color(0xFFFDE68A),
        padding: const EdgeInsets.all(16),
        child: textBody,
      );
    }

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: border),
      ),
      child: textBody,
    );
  }
}
