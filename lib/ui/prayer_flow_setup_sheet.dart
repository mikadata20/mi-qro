import 'dart:async';

import 'package:flutter/material.dart';

import '../core/app_state.dart';
import '../core/highlighting_controller.dart';
import '../core/prayer_flow_models.dart';
import '../core/prayer_schedule_service.dart';
import '../core/sholat_posture.dart';
import 'live_sholat_view.dart';
import 'sholat_tutor_view.dart';
import 'widgets/animated_sholat_rig.dart';
import 'widgets/hafiz_kids_ui.dart';

/// Portrait & Landscape responsive modal dialog for configuring Prayer Mode
/// Rakaat Flow and Inter-Ayah Countdown settings with a visual, icon-first
/// rakaat timeline and live animated posture preview.
///
/// Returns the saved [PrayerFlowConfig] when the user saves,
/// or `null` if cancelled.
Future<PrayerFlowConfig?> showPrayerFlowSetupDialog({
  required BuildContext context,
  required HighlightingController controller,
  required bool isDark,
}) {
  return showDialog<PrayerFlowConfig>(
    context: context,
    barrierDismissible: true,
    builder: (ctx) => _PrayerFlowSetupDialog(
      controller: controller,
      isDark: isDark,
    ),
  );
}

class _PrayerFlowSetupDialog extends StatefulWidget {
  final HighlightingController controller;
  final bool isDark;

  const _PrayerFlowSetupDialog({
    required this.controller,
    required this.isDark,
  });

  @override
  State<_PrayerFlowSetupDialog> createState() => _PrayerFlowSetupDialogState();
}

class _PrayerFlowSetupDialogState extends State<_PrayerFlowSetupDialog> {
  late PrayerFlowConfig _draft;
  int _selectedRakaatIndex = 0;
  SholatPosture? _pinnedMilestonePosture;
  int _poseStepIndex = 0;
  Timer? _poseCycleTimer;
  bool _showAdvanced = false;
  bool _showTimerQuickChips = false;

  @override
  void initState() {
    super.initState();
    _draft = AppState.instance.prayerFlowConfig.normalized();
    _showTimerQuickChips =
        _draft.transitionMode == PrayerTransitionMode.timer;
    _startPoseCycleTimer();
    unawaited(
      PrayerScheduleService.instance.ensureLoaded().then((_) {
        if (mounted) setState(() {});
      }),
    );
  }

  @override
  void dispose() {
    _poseCycleTimer?.cancel();
    super.dispose();
  }

  void _startPoseCycleTimer() {
    _poseCycleTimer?.cancel();
    _poseCycleTimer = Timer.periodic(const Duration(milliseconds: 2400), (_) {
      if (!mounted || _pinnedMilestonePosture != null) return;
      setState(() {
        _poseStepIndex++;
      });
    });
  }

  bool get _id => AppState.instance.isIndonesian;

  int get _safeSelectedIndex =>
      _selectedRakaatIndex.clamp(0, _draft.rakaats.length - 1);

  List<SholatPosture> _rakaatPostureCycle(int index) {
    final List<SholatPosture> cycle = [
      SholatPosture.qiyamRead,
      SholatPosture.ruku,
    ];
    if (_draft.prayerSlot == PrayerSlotKind.subuh &&
        index == 1 &&
        _draft.includeQunutSubuh) {
      cycle.add(SholatPosture.qunut);
    }
    cycle.add(SholatPosture.sujud1);
    if (_draft.isTasyahudAwalAfter(index)) {
      cycle.add(SholatPosture.tasyahudAwal);
    }
    if (index == _draft.rakaats.length - 1) {
      cycle.add(SholatPosture.tasyahudAkhir);
      cycle.add(SholatPosture.salam);
    }
    return cycle;
  }

  SholatPosture get _activePreviewPosture {
    if (_pinnedMilestonePosture != null) return _pinnedMilestonePosture!;
    final cycle = _rakaatPostureCycle(_safeSelectedIndex);
    return cycle[_poseStepIndex % cycle.length];
  }

  void _selectRakaat(int index) {
    setState(() {
      _selectedRakaatIndex = index.clamp(0, _draft.rakaats.length - 1);
      _pinnedMilestonePosture = null;
      _poseStepIndex = 0;
    });
    _startPoseCycleTimer();
  }

  void _selectMilestone(SholatPosture posture) {
    setState(() {
      _pinnedMilestonePosture = posture;
    });
  }

  void _stepPreviewPosture() {
    setState(() {
      if (_pinnedMilestonePosture != null) {
        _pinnedMilestonePosture = null;
        _poseStepIndex = 0;
      } else {
        _poseStepIndex++;
      }
    });
    _startPoseCycleTimer();
  }

  void _applyPresetForSlot(
    PrayerSlotKind slot,
    List<PrayerFlowPreset> builtInPresets,
  ) {
    final targetId = PrayerScheduleService.presetIdForSlot(slot);
    final match = builtInPresets.where((p) => p.id == targetId).firstOrNull;
    setState(() {
      if (match != null) {
        _draft = match.config.copyWith(enabled: true).normalized();
      } else {
        _draft = _draft.copyWith(enabled: true, prayerSlot: slot).normalized();
      }
      _selectedRakaatIndex = 0;
      _pinnedMilestonePosture = null;
      _poseStepIndex = 0;
    });
    _startPoseCycleTimer();
  }

  void _applyKidsCeriaPreset() {
    final slot = _draft.prayerSlot.isFiveDailyFardhu
        ? _draft.prayerSlot
        : PrayerSlotKind.subuh;
    final int count = switch (slot) {
      PrayerSlotKind.subuh => 2,
      PrayerSlotKind.maghrib => 3,
      _ => 4,
    };
    final List<RakaatConfig> rakaats = [
      const RakaatConfig(
        includeFatihah: true,
        hasSurah: true,
        surahNumber: 108, // Al-Kautsar
        startAyah: 1,
        endAyah: 3,
      ),
      const RakaatConfig(
        includeFatihah: true,
        hasSurah: true,
        surahNumber: 112, // Al-Ikhlas
        startAyah: 1,
        endAyah: 4,
      ),
      for (int i = 2; i < count; i++)
        const RakaatConfig(
          includeFatihah: true,
          hasSurah: false,
          surahNumber: 1,
          startAyah: 1,
          endAyah: 7,
        ),
    ];
    setState(() {
      _draft = _draft
          .copyWith(
            enabled: true,
            prayerSlot: slot,
            rakaatCount: count,
            rakaats: rakaats,
            autoContinueNextRakaat: false,
          )
          .normalized();
      _selectedRakaatIndex = 0;
      _pinnedMilestonePosture = null;
      _poseStepIndex = 0;
    });
    _startPoseCycleTimer();
  }

  void _setRakaatCount(int count) {
    var nextCfg = _draft.copyWith(
      rakaatCount: count,
      enabled: true,
    );
    if (nextCfg.autoContinueNextRakaat && nextCfg.rakaats.length >= 2) {
      final list = List<RakaatConfig>.from(nextCfg.rakaats);
      for (int i = 1; i < list.length; i++) {
        if (!list[i].hasSurah) break;
        list[i] = PrayerFlowHelper.computeNextContinuation(list[i - 1]);
      }
      nextCfg = nextCfg.copyWith(rakaats: list);
    }
    setState(() {
      _draft = nextCfg.normalized();
      if (_selectedRakaatIndex >= _draft.rakaats.length) {
        _selectedRakaatIndex = _draft.rakaats.length - 1;
      }
      if (_pinnedMilestonePosture == SholatPosture.tasyahudAwal &&
          _draft.rakaatCount < 3) {
        _pinnedMilestonePosture = null;
      }
      _poseStepIndex = 0;
    });
    _startPoseCycleTimer();
  }

  String _surahNameEn(int surah) {
    final meta = widget.controller.repository.surahMetadata;
    if (surah >= 1 && surah <= meta.length) {
      return meta[surah - 1].surahNameEn;
    }
    return widget.controller.repository.getVerse(surah, 1)?.surahNameEn ??
        'Surah $surah';
  }

  String _surahNameAr(int surah) => QuranMetadata.getSurahNameArabic(surah);

  void _updateRakaat(int index, RakaatConfig updated) {
    final list = List<RakaatConfig>.from(_draft.rakaats);
    list[index] = updated.normalized();

    if (_draft.autoContinueNextRakaat &&
        updated.hasSurah &&
        index + 1 < list.length &&
        list[index + 1].hasSurah) {
      for (int i = index + 1; i < list.length; i++) {
        if (!list[i].hasSurah) break;
        list[i] = PrayerFlowHelper.computeNextContinuation(list[i - 1]);
      }
    }

    setState(() {
      _draft = _draft.copyWith(rakaats: list);
    });
  }

  void _applyContinuationToNext(int index) {
    if (index + 1 >= _draft.rakaats.length) return;
    final list = List<RakaatConfig>.from(_draft.rakaats);
    list[index + 1] = PrayerFlowHelper.computeNextContinuation(list[index]);
    setState(() {
      _draft = _draft.copyWith(rakaats: list);
    });
  }

  Future<void> _pickSurahForRakaat(int index) async {
    final current = _draft.rakaats[index];
    final int? picked = await showDialog<int>(
      context: context,
      builder: (ctx) => _SurahSearchPickerDialog(
        controller: widget.controller,
        initialSurah: current.surahNumber,
        isDark: widget.isDark,
        isIndonesian: _id,
      ),
    );
    if (picked == null || !mounted) return;
    final int maxA = QuranMetadata.getAyahCount(picked);
    _updateRakaat(
      index,
      current.copyWith(
        hasSurah: true,
        surahNumber: picked,
        startAyah: 1,
        endAyah: maxA,
      ),
    );
  }

  Future<void> _pickAyahNumber({
    required int rakaatIndex,
    required bool isStart,
  }) async {
    final r = _draft.rakaats[rakaatIndex];
    final int maxA = QuranMetadata.getAyahCount(r.surahNumber);
    final int minVal = isStart ? 1 : r.startAyah;
    final int maxVal = maxA;
    final int initial = isStart ? r.startAyah : r.endAyah;

    final int? picked = await showDialog<int>(
      context: context,
      builder: (ctx) => _AyahNumberPickerDialog(
        title: isStart
            ? (_id ? 'Mulai dari Ayat' : 'Start Ayah')
            : (_id ? 'Sampai Ayat' : 'End Ayah'),
        minVal: minVal,
        maxVal: maxVal,
        initial: initial,
        isDark: widget.isDark,
      ),
    );
    if (picked == null || !mounted) return;
    if (isStart) {
      final int newEnd = r.endAyah < picked ? picked : r.endAyah;
      _updateRakaat(
          rakaatIndex, r.copyWith(startAyah: picked, endAyah: newEnd));
    } else {
      _updateRakaat(rakaatIndex, r.copyWith(endAyah: picked));
    }
  }

  Future<void> _promptSavePreset() async {
    final textCtrl = TextEditingController();
    final String? name = await showDialog<String>(
      context: context,
      builder: (ctx) {
        final bg = widget.isDark ? const Color(0xFF161B22) : Colors.white;
        final fg = widget.isDark ? Colors.white : const Color(0xFF111827);
        return AlertDialog(
          backgroundColor: bg,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
          title: Text(
            _id ? 'Simpan Preset Sholat' : 'Save Prayer Preset',
            style: TextStyle(
                color: fg, fontSize: 16, fontWeight: FontWeight.w700),
          ),
          content: TextField(
            controller: textCtrl,
            autofocus: true,
            style: TextStyle(color: fg),
            decoration: InputDecoration(
              hintText: _id
                  ? 'Contoh: Subuh Jumat, Tarawih Malam 1'
                  : 'e.g. Friday Fajr, Tarawih Night 1',
              hintStyle: TextStyle(color: fg.withValues(alpha: 0.45)),
              filled: true,
              fillColor: widget.isDark
                  ? const Color(0xFF0D1117)
                  : const Color(0xFFF3F4F6),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide.none,
              ),
            ),
            onSubmitted: (v) => Navigator.pop(ctx, v),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(_id ? 'Batal' : 'Cancel'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFF10B981),
              ),
              onPressed: () => Navigator.pop(ctx, textCtrl.text),
              child: Text(_id ? 'Simpan' : 'Save'),
            ),
          ],
        );
      },
    );
    textCtrl.dispose();
    if (name != null && name.trim().isNotEmpty) {
      await AppState.instance.savePrayerPreset(name.trim(), _draft);
      if (mounted) {
        setState(() {});
      }
    }
  }

  ({IconData icon, Color color}) _slotVisual(PrayerSlotKind slot) {
    switch (slot) {
      case PrayerSlotKind.subuh:
        return (
          icon: Icons.wb_twilight_rounded,
          color: const Color(0xFFF59E0B),
        );
      case PrayerSlotKind.dzuhur:
        return (
          icon: Icons.wb_sunny_rounded,
          color: const Color(0xFF0EA5E9),
        );
      case PrayerSlotKind.ashar:
        return (
          icon: Icons.wb_cloudy_rounded,
          color: const Color(0xFFF97316),
        );
      case PrayerSlotKind.maghrib:
        return (
          icon: Icons.nights_stay_rounded,
          color: const Color(0xFF8B5CF6),
        );
      case PrayerSlotKind.isya:
        return (
          icon: Icons.dark_mode_rounded,
          color: const Color(0xFF6366F1),
        );
      case PrayerSlotKind.sunnah:
      case PrayerSlotKind.custom:
        return (
          icon: Icons.auto_awesome_rounded,
          color: const Color(0xFF10B981),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final bool isKids = AppState.instance.isKidsMode;
    final bool effectiveDark = !isKids && widget.isDark;
    final Size size = MediaQuery.of(context).size;
    final bool isCompact = size.width < 520;
    final Color surface = isKids
        ? const Color(0xFFF0F9FF)
        : (effectiveDark ? const Color(0xFF0F151B) : const Color(0xFFF6FBF9));
    final Color cardBg = effectiveDark ? const Color(0xFF172029) : Colors.white;
    final Color border = isKids
        ? const Color(0xFF7DD3FC)
        : (effectiveDark
            ? Colors.white.withValues(alpha: 0.10)
            : const Color(0xFF10B981).withValues(alpha: 0.14));
    final Color primaryText = isKids
        ? KidsToyboxTheme.inkDark
        : (effectiveDark ? const Color(0xFFF3EFE6) : const Color(0xFF102A24));
    final Color mutedText = isKids
        ? KidsToyboxTheme.inkMuted
        : (effectiveDark ? Colors.white60 : const Color(0xFF52726A));
    const Color accent = Color(0xFF10B981);
    const Color gold = Color(0xFFD4AF37);

    final builtInPresets = PrayerFlowHelper.builtInPresets(isIndonesian: _id);
    final slotStyle = _slotVisual(_draft.prayerSlot);

    return Dialog(
      backgroundColor: surface,
      insetPadding: EdgeInsets.symmetric(
        horizontal: isCompact ? 10 : 18,
        vertical: 14,
      ),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(24),
        side: BorderSide(color: border),
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: 740,
          maxHeight: size.height * 0.92,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // ── Compact Colorful Header ───────────────────────────────────
            Padding(
              padding: EdgeInsets.fromLTRB(
                isCompact ? 14 : 18,
                12,
                isCompact ? 8 : 12,
                10,
              ),
              child: Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: [
                          slotStyle.color,
                          accent,
                        ],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                      borderRadius: BorderRadius.circular(13),
                      boxShadow: [
                        BoxShadow(
                          color: accent.withValues(alpha: 0.25),
                          blurRadius: 8,
                          offset: const Offset(0, 3),
                        ),
                      ],
                    ),
                    child: Icon(
                      slotStyle.icon,
                      color: Colors.white,
                      size: 21,
                    ),
                  ),
                  const SizedBox(width: 11),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _id ? 'Atur Rakaat Sholat' : 'Rakaat Setup',
                          style: TextStyle(
                            color: primaryText,
                            fontSize: isCompact ? 15 : 16.5,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        Text(
                          '${_draft.prayerSlot.label(isId: _id)} • ${_draft.rakaatCount} ${_id ? "Rakaat" : "Rakaats"}',
                          style: TextStyle(
                            color: mutedText,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                  _headerIconPill(
                    icon: Icons.sensors_rounded,
                    label: 'Live',
                    color: accent,
                    tooltip: _id
                        ? 'Buka Mode Live Sholat (Sajadah Pintar)'
                        : 'Open Live Sholat Mode',
                    onTap: () {
                      final slot = _draft.prayerSlot;
                      Navigator.pop(context);
                      unawaited(
                        LiveSholatScreen.show(context, initialSlot: slot),
                      );
                    },
                  ),
                  const SizedBox(width: 6),
                  _headerIconPill(
                    icon: Icons.school_rounded,
                    label: _id ? 'Belajar' : 'Tutor',
                    color: gold,
                    tooltip: _id
                        ? 'Buka Panduan Sholat Otonom'
                        : 'Open Autonomous Sholat Tutor',
                    onTap: () {
                      final slot = _draft.prayerSlot;
                      Navigator.pop(context);
                      unawaited(
                        SholatTutorScreen.show(context, initialSlot: slot),
                      );
                    },
                  ),
                  IconButton(
                    icon:
                        Icon(Icons.close_rounded, color: mutedText, size: 20),
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
            ),
            Divider(height: 1, color: border),

            // ── Scrollable Body ───────────────────────────────────────────
            Flexible(
              child: SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(
                  isCompact ? 13 : 18,
                  12,
                  isCompact ? 13 : 18,
                  14,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (isKids) ...[
                      KidsDashedCard(
                        backgroundColor: const Color(0xFFFFFBF0),
                        borderColor: const Color(0xFFF59E0B),
                        outerBorderColor: const Color(0xFFFDE68A),
                        padding: const EdgeInsets.all(12),
                        child: Row(
                          children: [
                            const KidsMascot(
                              type: KidsMascotType.hufiExplorer,
                              mood: KidsMascotMood.happy,
                              size: 46,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    _id
                                        ? '🎈 Preset Sholat Anak Ceria'
                                        : '🎈 Kids Cheerful Prayer Preset',
                                    style: const TextStyle(
                                      color: KidsToyboxTheme.inkDark,
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w900,
                                    ),
                                  ),
                                  Text(
                                    _id
                                        ? 'R1: Al-Kautsar • R2: Al-Ikhlas (Juz \'Amma)'
                                        : 'R1: Al-Kautsar • R2: Al-Ikhlas (Short Surahs)',
                                    style: const TextStyle(
                                      color: KidsToyboxTheme.inkMuted,
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            Kids3DButton(
                              key: const ValueKey(
                                'prayer_setup_kids_preset_btn',
                              ),
                              palette: KidsToyboxTheme.green,
                              borderRadius: 14,
                              depth: 2.5,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 11,
                                vertical: 8,
                              ),
                              onTap: _applyKidsCeriaPreset,
                              child: Text(
                                _id ? 'Pakai' : 'Apply',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                    ],
                    // 1. Visual 1-Tap Prayer Slot Icon Strip
                    _buildSlotIconStrip(
                      builtInPresets: builtInPresets,
                      cardBg: cardBg,
                      border: border,
                      primaryText: primaryText,
                      mutedText: mutedText,
                      accent: accent,
                    ),

                    const SizedBox(height: 12),

                    // 2. Rakaat Count Segmented Pill + Visual Timeline
                    _buildRakaatCountBar(
                      cardBg: cardBg,
                      border: border,
                      primaryText: primaryText,
                      mutedText: mutedText,
                      accent: accent,
                    ),

                    const SizedBox(height: 10),

                    // 3. Interactive Visual Timeline (R1 -> R2 -> [Tasyahud] -> R3 -> R4 -> [Salam])
                    _buildVisualRakaatTimeline(
                      cardBg: cardBg,
                      border: border,
                      primaryText: primaryText,
                      mutedText: mutedText,
                      accent: accent,
                      gold: gold,
                    ),

                    const SizedBox(height: 12),

                    // 4. Focused Rakaat / Milestone Card + Live Mini AnimatedSholatRig
                    _buildAnimatedFocusCard(
                      isCompact: isCompact,
                      cardBg: cardBg,
                      surface: surface,
                      border: border,
                      primaryText: primaryText,
                      mutedText: mutedText,
                      accent: accent,
                      gold: gold,
                    ),

                    const SizedBox(height: 12),

                    // 5. Simple Visual Transition Mode Icons + Quick Toggles
                    _buildQuickModeSection(
                      cardBg: cardBg,
                      surface: surface,
                      border: border,
                      primaryText: primaryText,
                      mutedText: mutedText,
                      accent: accent,
                      gold: gold,
                    ),

                    const SizedBox(height: 10),

                    // 6. Collapsible Advanced Settings & Presets (cleanly tucked away)
                    _buildAdvancedAccordion(
                      builtInPresets: builtInPresets,
                      isCompact: isCompact,
                      cardBg: cardBg,
                      surface: surface,
                      border: border,
                      primaryText: primaryText,
                      mutedText: mutedText,
                      accent: accent,
                      gold: gold,
                    ),
                  ],
                ),
              ),
            ),

            Divider(height: 1, color: border),

            // ── Clean Action Footer ───────────────────────────────────────
            Padding(
              padding: EdgeInsets.fromLTRB(
                isCompact ? 12 : 16,
                10,
                isCompact ? 12 : 16,
                12,
              ),
              child: Row(
                children: [
                  TextButton.icon(
                    style: TextButton.styleFrom(
                      foregroundColor: mutedText,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 6),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    onPressed: () {
                      Navigator.pop(
                        context,
                        _draft.copyWith(enabled: false).normalized(),
                      );
                    },
                    icon: const Icon(Icons.menu_book_rounded, size: 16),
                    label: Text(
                      _id ? 'Mode Bebas' : 'Free Mode',
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const Spacer(),
                  if (!isCompact) ...[
                    TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: Text(
                        _id ? 'Batal' : 'Cancel',
                        style: TextStyle(color: mutedText),
                      ),
                    ),
                    const SizedBox(width: 6),
                  ],
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: accent,
                      foregroundColor: Colors.white,
                      padding: EdgeInsets.symmetric(
                        horizontal: isCompact ? 16 : 20,
                        vertical: 11,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    onPressed: () {
                      Navigator.pop(
                        context,
                        _draft.copyWith(enabled: true).normalized(),
                      );
                    },
                    icon: const Icon(Icons.play_arrow_rounded, size: 20),
                    label: Text(
                      _id ? 'Mulai Rakaat 1' : 'Start Rakaat 1',
                      style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _headerIconPill({
    required IconData icon,
    required String label,
    required Color color,
    required String tooltip,
    required VoidCallback onTap,
  }) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.13),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: color.withValues(alpha: 0.28)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 14, color: color),
              const SizedBox(width: 4),
              Text(
                label,
                style: TextStyle(
                  color: color,
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSlotIconStrip({
    required List<PrayerFlowPreset> builtInPresets,
    required Color cardBg,
    required Color border,
    required Color primaryText,
    required Color mutedText,
    required Color accent,
  }) {
    final scheduleSvc = PrayerScheduleService.instance;
    const slots = [
      PrayerSlotKind.subuh,
      PrayerSlotKind.dzuhur,
      PrayerSlotKind.ashar,
      PrayerSlotKind.maghrib,
      PrayerSlotKind.isya,
      PrayerSlotKind.sunnah,
    ];

    return AnimatedBuilder(
      animation: Listenable.merge([
        scheduleSvc.cityNotifier,
        scheduleSvc.completedTodayNotifier,
      ]),
      builder: (context, _) {
        final city = scheduleSvc.cityNotifier.value;
        final completed = scheduleSvc.completedTodayNotifier.value;
        final snap = scheduleSvc.computeSchedule(city: city);

        return SizedBox(
          height: 76,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: slots.length,
            separatorBuilder: (_, __) => const SizedBox(width: 8),
            itemBuilder: (context, i) {
              final slot = slots[i];
              final visual = _slotVisual(slot);
              final bool selected = _draft.prayerSlot == slot ||
                  (slot == PrayerSlotKind.sunnah &&
                      _draft.prayerSlot == PrayerSlotKind.custom);
              final bool isDone = completed.contains(slot);
              final String subLabel = slot.isFiveDailyFardhu
                  ? PrayerScheduleSnapshot.formatHm(snap.timeForSlot(slot))
                  : (_id ? 'Bebas' : 'Custom');

              return GestureDetector(
                onTap: () => _applyPresetForSlot(slot, builtInPresets),
                onLongPress: slot.isFiveDailyFardhu
                    ? () => scheduleSvc.toggleSlotCompleted(slot)
                    : null,
                child: AnimatedScale(
                  scale: selected ? 1.03 : 1.0,
                  duration: const Duration(milliseconds: 220),
                  curve: Curves.easeOutBack,
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 220),
                    width: 78,
                    padding:
                        const EdgeInsets.symmetric(horizontal: 6, vertical: 7),
                    decoration: BoxDecoration(
                      color: selected
                          ? visual.color.withValues(
                              alpha: widget.isDark ? 0.22 : 0.13)
                          : cardBg,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: selected ? visual.color : border,
                        width: selected ? 1.7 : 1.0,
                      ),
                      boxShadow: selected
                          ? [
                              BoxShadow(
                                color: visual.color.withValues(alpha: 0.18),
                                blurRadius: 8,
                                offset: const Offset(0, 3),
                              ),
                            ]
                          : null,
                    ),
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        Center(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Container(
                                width: 30,
                                height: 30,
                                decoration: BoxDecoration(
                                  color: selected
                                      ? visual.color
                                      : visual.color.withValues(alpha: 0.14),
                                  shape: BoxShape.circle,
                                ),
                                child: Icon(
                                  visual.icon,
                                  size: 16,
                                  color:
                                      selected ? Colors.white : visual.color,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                slot == PrayerSlotKind.sunnah
                                    ? 'Sunnah'
                                    : slot.label(isId: _id),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: selected ? visual.color : primaryText,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              Text(
                                subLabel,
                                maxLines: 1,
                                style: TextStyle(
                                  color: mutedText,
                                  fontSize: 9.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (isDone)
                          Positioned(
                            top: -2,
                            right: -2,
                            child: Icon(
                              Icons.check_circle_rounded,
                              size: 14,
                              color: accent,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        );
      },
    );
  }

  Widget _buildRakaatCountBar({
    required Color cardBg,
    required Color border,
    required Color primaryText,
    required Color mutedText,
    required Color accent,
  }) {
    return Row(
      children: [
        Icon(Icons.timeline_rounded, size: 16, color: accent),
        const SizedBox(width: 6),
        Text(
          _id ? 'Alur Rakaat' : 'Rakaat Flow',
          style: TextStyle(
            color: primaryText,
            fontSize: 13,
            fontWeight: FontWeight.w800,
          ),
        ),
        const Spacer(),
        Container(
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(
            color: cardBg,
            borderRadius: BorderRadius.circular(13),
            border: Border.all(color: border),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final count in [2, 3, 4])
                GestureDetector(
                  onTap: () => _setRakaatCount(count),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    padding: const EdgeInsets.symmetric(
                        horizontal: 11, vertical: 5),
                    decoration: BoxDecoration(
                      color: _draft.rakaatCount == count
                          ? accent
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      '$count ${_id ? "Rakaat" : "R"}',
                      style: TextStyle(
                        color: _draft.rakaatCount == count
                            ? Colors.white
                            : mutedText,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildVisualRakaatTimeline({
    required Color cardBg,
    required Color border,
    required Color primaryText,
    required Color mutedText,
    required Color accent,
    required Color gold,
  }) {
    final List<Widget> nodes = [];
    for (int i = 0; i < _draft.rakaats.length; i++) {
      final cfg = _draft.rakaats[i];
      final bool isSelected =
          _pinnedMilestonePosture == null && _safeSelectedIndex == i;
      final bool isSirr = _draft.isSirriyahRakaat(i);
      final bool hasQunutBadge = _draft.prayerSlot == PrayerSlotKind.subuh &&
          i == 1 &&
          _draft.includeQunutSubuh;
      final String shortSubtitle = cfg.hasSurah
          ? _surahNameEn(cfg.surahNumber)
          : 'Al-Fatihah';

      nodes.add(
        GestureDetector(
          onTap: () => _selectRakaat(i),
          child: AnimatedScale(
            scale: isSelected ? 1.04 : 1.0,
            duration: const Duration(milliseconds: 200),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 220),
              width: 96,
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
              decoration: BoxDecoration(
                color: isSelected
                    ? accent.withValues(alpha: widget.isDark ? 0.22 : 0.13)
                    : cardBg,
                borderRadius: BorderRadius.circular(15),
                border: Border.all(
                  color: isSelected ? accent : border,
                  width: isSelected ? 1.8 : 1.0,
                ),
                boxShadow: isSelected
                    ? [
                        BoxShadow(
                          color: accent.withValues(alpha: 0.16),
                          blurRadius: 8,
                          offset: const Offset(0, 3),
                        ),
                      ]
                    : null,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Container(
                        width: 24,
                        height: 24,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: isSelected
                              ? accent
                              : accent.withValues(alpha: 0.15),
                          shape: BoxShape.circle,
                        ),
                        child: Text(
                          'R${i + 1}',
                          style: TextStyle(
                            color: isSelected ? Colors.white : accent,
                            fontSize: 10.5,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ),
                      const SizedBox(width: 4),
                      Icon(
                        cfg.hasSurah
                            ? Icons.menu_book_rounded
                            : Icons.auto_stories_outlined,
                        size: 14,
                        color: cfg.hasSurah ? gold : mutedText,
                      ),
                      if (hasQunutBadge) ...[
                        const SizedBox(width: 3),
                        Icon(
                          Icons.pan_tool_alt_rounded,
                          size: 12,
                          color: gold,
                        ),
                      ] else if (_draft.prayerSlot.isFiveDailyFardhu) ...[
                        const SizedBox(width: 3),
                        Icon(
                          isSirr
                              ? Icons.volume_off_rounded
                              : Icons.volume_up_rounded,
                          size: 12,
                          color: isSirr ? const Color(0xFF38BDF8) : gold,
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 5),
                  Text(
                    shortSubtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: isSelected ? accent : primaryText,
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  Text(
                    cfg.hasSurah
                        ? '${_id ? "Ayat" : "A"} ${cfg.startAyah}–${cfg.endAyah}'
                        : (_id ? 'Fatihah saja' : 'Fatihah only'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: mutedText,
                      fontSize: 9.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );

      // Connector + Tasyahud Awal milestone between R2 and R3
      if (i < _draft.rakaats.length - 1) {
        nodes.add(_timelineArrow(accent));
        if (_draft.isTasyahudAwalAfter(i)) {
          final bool tasyahudSelected =
              _pinnedMilestonePosture == SholatPosture.tasyahudAwal;
          nodes.add(
            _milestoneNode(
              icon: Icons.event_seat_rounded,
              label: 'Tasyahud',
              subLabel: '${_draft.tasyahudDelaySeconds}d',
              color: gold,
              selected: tasyahudSelected,
              cardBg: cardBg,
              border: border,
              onTap: () => _selectMilestone(SholatPosture.tasyahudAwal),
            ),
          );
          nodes.add(_timelineArrow(accent));
        }
      }
    }

    // Final Salam milestone
    nodes.add(_timelineArrow(accent));
    nodes.add(
      _milestoneNode(
        icon: Icons.check_circle_rounded,
        label: 'Salam',
        subLabel: _id ? 'Selesai' : 'Done',
        color: accent,
        selected: _pinnedMilestonePosture == SholatPosture.salam,
        cardBg: cardBg,
        border: border,
        onTap: () => _selectMilestone(SholatPosture.salam),
      ),
    );

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: nodes,
      ),
    );
  }

  Widget _timelineArrow(Color accent) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Icon(
        Icons.arrow_forward_rounded,
        size: 15,
        color: accent.withValues(alpha: 0.55),
      ),
    );
  }

  Widget _milestoneNode({
    required IconData icon,
    required String label,
    required String subLabel,
    required Color color,
    required bool selected,
    required Color cardBg,
    required Color border,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedScale(
        scale: selected ? 1.05 : 1.0,
        duration: const Duration(milliseconds: 200),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 8),
          decoration: BoxDecoration(
            color: selected
                ? color.withValues(alpha: widget.isDark ? 0.24 : 0.16)
                : cardBg,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: selected ? color : color.withValues(alpha: 0.35),
              width: selected ? 1.7 : 1.0,
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 18, color: color),
              const SizedBox(height: 3),
              Text(
                label,
                style: TextStyle(
                  color: color,
                  fontSize: 10.5,
                  fontWeight: FontWeight.w800,
                ),
              ),
              Text(
                subLabel,
                style: TextStyle(
                  color: color.withValues(alpha: 0.78),
                  fontSize: 9.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildAnimatedFocusCard({
    required bool isCompact,
    required Color cardBg,
    required Color surface,
    required Color border,
    required Color primaryText,
    required Color mutedText,
    required Color accent,
    required Color gold,
  }) {
    final SholatPosture previewPosture = _activePreviewPosture;
    final Color figureColor =
        widget.isDark ? const Color(0xFFF3EFE6) : const Color(0xFF0F2F28);
    final Color rigAccent =
        previewPosture == SholatPosture.qunut ||
                previewPosture == SholatPosture.tasyahudAwal
            ? gold
            : accent;

    final Widget rigStage = GestureDetector(
      onTap: _stepPreviewPosture,
      child: Tooltip(
        message: _id ? 'Ketuk untuk lihat gerakan berikutnya' : 'Tap to preview next movement',
        child: Container(
          width: isCompact ? 96 : 112,
          padding: const EdgeInsets.fromLTRB(6, 8, 6, 7),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [
                rigAccent.withValues(alpha: widget.isDark ? 0.18 : 0.12),
                gold.withValues(alpha: widget.isDark ? 0.10 : 0.06),
              ],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: rigAccent.withValues(alpha: 0.30)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              AnimatedSholatRig(
                posture: previewPosture,
                size: isCompact ? 76 : 88,
                accentColor: rigAccent,
                figureColor: figureColor,
                isPlaying: true,
              ),
              const SizedBox(height: 4),
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 220),
                child: Container(
                  key: ValueKey<SholatPosture>(previewPosture),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                  decoration: BoxDecoration(
                    color: rigAccent.withValues(alpha: 0.18),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    previewPosture.shortLabel(isId: _id),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: rigAccent,
                      fontSize: 10,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );

    final Widget detailPane = _pinnedMilestonePosture ==
            SholatPosture.tasyahudAwal
        ? _buildTasyahudFocusPane(
            primaryText: primaryText,
            mutedText: mutedText,
            surface: surface,
            border: border,
            accent: accent,
            gold: gold,
          )
        : (_pinnedMilestonePosture == SholatPosture.salam
            ? _buildSalamFocusPane(
                primaryText: primaryText,
                mutedText: mutedText,
                accent: accent,
                gold: gold,
              )
            : _buildSelectedRakaatPane(
                index: _safeSelectedIndex,
                config: _draft.rakaats[_safeSelectedIndex],
                surface: surface,
                border: border,
                primaryText: primaryText,
                mutedText: mutedText,
                accent: accent,
                gold: gold,
              ));

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: border),
        boxShadow: widget.isDark
            ? null
            : [
                BoxShadow(
                  color: const Color(0xFF10B981).withValues(alpha: 0.06),
                  blurRadius: 12,
                  offset: const Offset(0, 4),
                ),
              ],
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          rigStage,
          const SizedBox(width: 12),
          Expanded(
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 200),
              child: KeyedSubtree(
                key: ValueKey<String>(
                  _pinnedMilestonePosture?.name ?? 'r_$_safeSelectedIndex',
                ),
                child: detailPane,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTasyahudFocusPane({
    required Color primaryText,
    required Color mutedText,
    required Color surface,
    required Color border,
    required Color accent,
    required Color gold,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(Icons.event_seat_rounded, size: 16, color: gold),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                _id ? 'Tasyahud Awal' : 'First Tashahhud',
                style: TextStyle(
                  color: primaryText,
                  fontSize: 13.5,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          _id
              ? 'Jeda duduk setelah Rakaat 2 sebelum berdiri ke Rakaat 3.'
              : 'Sitting pause after Rakaat 2 before standing for Rakaat 3.',
          style: TextStyle(color: mutedText, fontSize: 11.5),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final sec in [30, 45, 50, 60, 90])
              ChoiceChip(
                visualDensity: VisualDensity.compact,
                label: Text(
                  '$sec${_id ? "d" : "s"}',
                  style: TextStyle(
                    color: _draft.tasyahudDelaySeconds == sec
                        ? Colors.black
                        : primaryText,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                selected: _draft.tasyahudDelaySeconds == sec,
                selectedColor: gold,
                backgroundColor: surface,
                side: BorderSide(
                  color: _draft.tasyahudDelaySeconds == sec ? gold : border,
                ),
                onSelected: (_) => setState(
                  () => _draft = _draft.copyWith(tasyahudDelaySeconds: sec),
                ),
              ),
          ],
        ),
        const SizedBox(height: 8),
        TextButton.icon(
          style: TextButton.styleFrom(
            foregroundColor: accent,
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            minimumSize: Size.zero,
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
          onPressed: () => _selectRakaat(2.clamp(0, _draft.rakaats.length - 1)),
          icon: const Icon(Icons.arrow_forward_rounded, size: 15),
          label: Text(
            _id ? 'Lanjut atur Rakaat 3' : 'Edit Rakaat 3',
            style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700),
          ),
        ),
      ],
    );
  }

  Widget _buildSalamFocusPane({
    required Color primaryText,
    required Color mutedText,
    required Color accent,
    required Color gold,
  }) {
    final String transLabel = switch (_draft.transitionMode) {
      PrayerTransitionMode.timer =>
        '${_id ? "Timer" : "Timer"} ${_draft.rakaatDelaySeconds}d',
      PrayerTransitionMode.autoWake => 'Auto-Wake',
      PrayerTransitionMode.manual => 'Manual',
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(Icons.check_circle_rounded, size: 16, color: accent),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                _id ? 'Tasyahud Akhir & Salam' : 'Final Tashahhud & Salam',
                style: TextStyle(
                  color: primaryText,
                  fontSize: 13.5,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          _id
              ? '${_draft.prayerSlot.label(isId: true)} • ${_draft.rakaatCount} Rakaat • Transisi $transLabel.'
              : '${_draft.prayerSlot.label(isId: false)} • ${_draft.rakaatCount} Rakaats • $transLabel.',
          style: TextStyle(color: mutedText, fontSize: 11.5),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            _miniIconToggle(
              icon: Icons.lock_outline_rounded,
              label: _id ? 'Kunci Sajadah' : 'Touch-Lock',
              active: _draft.imamTouchLock,
              activeColor: gold,
              mutedText: mutedText,
              onTap: () => setState(
                () => _draft =
                    _draft.copyWith(imamTouchLock: !_draft.imamTouchLock),
              ),
            ),
            _miniIconToggle(
              icon: Icons.brightness_2_rounded,
              label: 'OLED Black',
              active: _draft.dimScreenDuringPause,
              activeColor: accent,
              mutedText: mutedText,
              onTap: () => setState(
                () => _draft = _draft.copyWith(
                    dimScreenDuringPause: !_draft.dimScreenDuringPause),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildSelectedRakaatPane({
    required int index,
    required RakaatConfig config,
    required Color surface,
    required Color border,
    required Color primaryText,
    required Color mutedText,
    required Color accent,
    required Color gold,
  }) {
    final int maxAyah = QuranMetadata.getAyahCount(config.surahNumber);
    final bool canShowBasmalahToggle = config.hasSurah &&
        config.startAyah == 1 &&
        config.surahNumber != 1 &&
        config.surahNumber != 9;
    final bool hasNextRakaat = index + 1 < _draft.rakaats.length;
    final bool isSirr = _draft.isSirriyahRakaat(index);
    final bool isFardhu = _draft.prayerSlot.isFiveDailyFardhu;
    final bool isSubuhR2 =
        _draft.prayerSlot == PrayerSlotKind.subuh && index == 1;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Top header row: Rakaat N + Jahr/Sirr + Fatihah/Surah toggles
        Wrap(
          spacing: 6,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              'Rakaat ${index + 1}',
              style: TextStyle(
                color: primaryText,
                fontSize: 14,
                fontWeight: FontWeight.w900,
              ),
            ),
            if (isFardhu)
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: (isSirr ? const Color(0xFF38BDF8) : gold)
                      .withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(7),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      isSirr
                          ? Icons.volume_off_rounded
                          : Icons.volume_up_rounded,
                      size: 11,
                      color: isSirr ? const Color(0xFF38BDF8) : gold,
                    ),
                    const SizedBox(width: 3),
                    Text(
                      isSirr ? 'Sirr' : 'Jahr',
                      style: TextStyle(
                        color: isSirr ? const Color(0xFF38BDF8) : gold,
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
              ),
            _miniIconToggle(
              icon: Icons.check_circle_outline_rounded,
              label: 'Fatihah',
              active: config.includeFatihah,
              activeColor: accent,
              mutedText: mutedText,
              onTap: () {
                if (config.includeFatihah && !config.hasSurah) return;
                _updateRakaat(
                  index,
                  config.copyWith(includeFatihah: !config.includeFatihah),
                );
              },
            ),
            _miniIconToggle(
              icon: Icons.menu_book_rounded,
              label: _id ? '+ Surat' : '+ Surah',
              active: config.hasSurah,
              activeColor: gold,
              mutedText: mutedText,
              onTap: () {
                if (config.hasSurah && !config.includeFatihah) return;
                _updateRakaat(
                  index,
                  config.copyWith(hasSurah: !config.hasSurah),
                );
              },
            ),
          ],
        ),

        const SizedBox(height: 9),

        if (config.hasSurah) ...[
          // Prominent Tappable Surah Selector
          InkWell(
            borderRadius: BorderRadius.circular(13),
            onTap: () => _pickSurahForRakaat(index),
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
              decoration: BoxDecoration(
                color: surface,
                borderRadius: BorderRadius.circular(13),
                border: Border.all(color: accent.withValues(alpha: 0.30)),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '${config.surahNumber}. ${_surahNameEn(config.surahNumber)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: primaryText,
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    _surahNameAr(config.surahNumber),
                    style: TextStyle(
                      fontFamily: QuranTypography.quranWordsFont,
                      color: gold,
                      fontSize: 15,
                    ),
                  ),
                  const SizedBox(width: 4),
                  Icon(
                    Icons.keyboard_arrow_down_rounded,
                    size: 18,
                    color: mutedText,
                  ),
                ],
              ),
            ),
          ),

          const SizedBox(height: 8),

          // Ayah Range Steppers
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              _ayahStepper(
                label: _id ? 'Dari' : 'From',
                value: config.startAyah,
                min: 1,
                max: maxAyah,
                primaryText: primaryText,
                mutedText: mutedText,
                border: border,
                onTapValue: () =>
                    _pickAyahNumber(rakaatIndex: index, isStart: true),
                onChanged: (v) {
                  final newEnd = config.endAyah < v ? v : config.endAyah;
                  _updateRakaat(
                      index, config.copyWith(startAyah: v, endAyah: newEnd));
                },
              ),
              _ayahStepper(
                label: _id ? 'Sampai' : 'To',
                value: config.endAyah,
                min: config.startAyah,
                max: maxAyah,
                primaryText: primaryText,
                mutedText: mutedText,
                border: border,
                onTapValue: () =>
                    _pickAyahNumber(rakaatIndex: index, isStart: false),
                onChanged: (v) {
                  _updateRakaat(index, config.copyWith(endAyah: v));
                },
              ),
              if (config.startAyah != 1 || config.endAyah != maxAyah)
                TextButton(
                  style: TextButton.styleFrom(
                    foregroundColor: accent,
                    padding:
                        const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  onPressed: () => _updateRakaat(
                    index,
                    config.copyWith(startAyah: 1, endAyah: maxAyah),
                  ),
                  child: Text(
                    'Full (1–$maxAyah)',
                    style: const TextStyle(
                        fontSize: 11, fontWeight: FontWeight.w800),
                  ),
                ),
            ],
          ),

          const SizedBox(height: 7),

          // Secondary Quick Actions: Basmalah, Sambung ke R+1, Qunut Subuh R2
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (hasNextRakaat)
                InkWell(
                  borderRadius: BorderRadius.circular(9),
                  onTap: () => _applyContinuationToNext(index),
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: gold.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(9),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.fast_forward_rounded, size: 13, color: gold),
                        const SizedBox(width: 4),
                        Text(
                          _id ? 'Sambung → R${index + 2}' : 'Next → R${index + 2}',
                          style: TextStyle(
                            color: gold,
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              if (isSubuhR2)
                _miniIconToggle(
                  icon: Icons.pan_tool_alt_rounded,
                  label: 'Qunut',
                  active: _draft.includeQunutSubuh,
                  activeColor: gold,
                  mutedText: mutedText,
                  onTap: () => setState(() {
                    _draft = _draft.copyWith(
                      includeQunutSubuh: !_draft.includeQunutSubuh,
                    );
                  }),
                ),
              if (canShowBasmalahToggle)
                _miniIconToggle(
                  icon: Icons.format_quote_rounded,
                  label: 'Basmalah',
                  active: config.showBasmalah,
                  activeColor: accent,
                  mutedText: mutedText,
                  onTap: () => _updateRakaat(
                    index,
                    config.copyWith(showBasmalah: !config.showBasmalah),
                  ),
                ),
            ],
          ),
        ] else ...[
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 10),
            decoration: BoxDecoration(
              color: surface,
              borderRadius: BorderRadius.circular(13),
              border: Border.all(color: border),
            ),
            child: Row(
              children: [
                Icon(Icons.auto_stories_outlined, size: 18, color: accent),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    _id
                        ? 'Hanya Al-Fatihah (1–7)'
                        : 'Al-Fatihah (1–7) only',
                    style: TextStyle(
                      color: mutedText,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                TextButton.icon(
                  style: TextButton.styleFrom(
                    foregroundColor: gold,
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  onPressed: () =>
                      _updateRakaat(index, config.copyWith(hasSurah: true)),
                  icon: const Icon(Icons.add_rounded, size: 15),
                  label: Text(
                    _id ? 'Tambah Surat' : 'Add Surah',
                    style: const TextStyle(
                        fontSize: 11.5, fontWeight: FontWeight.w800),
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _miniIconToggle({
    required IconData icon,
    required String label,
    required bool active,
    required Color activeColor,
    required Color mutedText,
    required VoidCallback onTap,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(9),
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
        decoration: BoxDecoration(
          color: active
              ? activeColor.withValues(alpha: 0.15)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(9),
          border: Border.all(
            color: active
                ? activeColor.withValues(alpha: 0.55)
                : mutedText.withValues(alpha: 0.28),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 12.5, color: active ? activeColor : mutedText),
            const SizedBox(width: 4),
            Text(
              label,
              style: TextStyle(
                color: active ? activeColor : mutedText,
                fontSize: 10.5,
                fontWeight: FontWeight.w800,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildQuickModeSection({
    required Color cardBg,
    required Color surface,
    required Color border,
    required Color primaryText,
    required Color mutedText,
    required Color accent,
    required Color gold,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // 3 Visual Transition Mode Cards
        Row(
          children: [
            Expanded(
              child: _visualModeTile(
                icon: Icons.timer_rounded,
                title: 'Timer',
                subtitle: '${_draft.rakaatDelaySeconds}${_id ? "d" : "s"}',
                selected: _draft.transitionMode == PrayerTransitionMode.timer,
                color: accent,
                cardBg: cardBg,
                border: border,
                primaryText: primaryText,
                mutedText: mutedText,
                onTap: () => setState(() {
                  if (_draft.transitionMode == PrayerTransitionMode.timer) {
                    _showTimerQuickChips = !_showTimerQuickChips;
                  } else {
                    _draft = _draft.copyWith(
                        transitionMode: PrayerTransitionMode.timer);
                    _showTimerQuickChips = true;
                  }
                }),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _visualModeTile(
                icon: Icons.graphic_eq_rounded,
                title: 'Auto-Wake',
                subtitle: _id ? 'Suara Fatihah' : 'Voice Wake',
                selected:
                    _draft.transitionMode == PrayerTransitionMode.autoWake,
                color: const Color(0xFF0EA5E9),
                cardBg: cardBg,
                border: border,
                primaryText: primaryText,
                mutedText: mutedText,
                onTap: () => setState(() {
                  _draft = _draft.copyWith(
                      transitionMode: PrayerTransitionMode.autoWake);
                  _showTimerQuickChips = false;
                }),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _visualModeTile(
                icon: Icons.touch_app_rounded,
                title: 'Manual',
                subtitle: _id ? 'Tap Layar' : 'Tap Screen',
                selected: _draft.transitionMode == PrayerTransitionMode.manual,
                color: const Color(0xFF8B5CF6),
                cardBg: cardBg,
                border: border,
                primaryText: primaryText,
                mutedText: mutedText,
                onTap: () => setState(() {
                  _draft = _draft.copyWith(
                      transitionMode: PrayerTransitionMode.manual);
                  _showTimerQuickChips = false;
                }),
              ),
            ),
          ],
        ),

        // Smooth animated quick timer chips when Timer mode is active
        AnimatedSize(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          child: (_draft.transitionMode == PrayerTransitionMode.timer &&
                  _showTimerQuickChips)
              ? Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Row(
                    children: [
                      Icon(Icons.hourglass_bottom_rounded,
                          size: 14, color: mutedText),
                      const SizedBox(width: 6),
                      Expanded(
                        child: SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            children: [
                              for (final sec in [20, 30, 35, 45, 60])
                                Padding(
                                  padding: const EdgeInsets.only(right: 6),
                                  child: ChoiceChip(
                                    visualDensity: VisualDensity.compact,
                                    label: Text(
                                      '$sec${_id ? " dtk" : "s"}',
                                      style: TextStyle(
                                        color: _draft.rakaatDelaySeconds == sec
                                            ? Colors.white
                                            : primaryText,
                                        fontSize: 11,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                    selected: _draft.rakaatDelaySeconds == sec,
                                    selectedColor: accent,
                                    backgroundColor: cardBg,
                                    side: BorderSide(
                                      color: _draft.rakaatDelaySeconds == sec
                                          ? accent
                                          : border,
                                    ),
                                    onSelected: (_) => setState(() {
                                      _draft = _draft.copyWith(
                                          rakaatDelaySeconds: sec);
                                    }),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                )
              : const SizedBox.shrink(),
        ),

        const SizedBox(height: 10),

        // 4 One-Tap Feature Icon Chips
        Wrap(
          spacing: 7,
          runSpacing: 7,
          children: [
            _featurePillChip(
              icon: Icons.hearing_rounded,
              label: _id ? 'Auto Imam' : 'Auto Imam',
              active: _draft.autoSearchMode,
              color: accent,
              cardBg: cardBg,
              border: border,
              primaryText: primaryText,
              onTap: () => setState(() {
                final next = !_draft.autoSearchMode;
                _draft = _draft.copyWith(
                  autoSearchMode: next,
                  enabled: next ? true : _draft.enabled,
                );
              }),
            ),
            _featurePillChip(
              icon: Icons.link_rounded,
              label: _id ? 'Sambung Ayat' : 'Auto-Continue',
              active: _draft.autoContinueNextRakaat,
              color: const Color(0xFF0EA5E9),
              cardBg: cardBg,
              border: border,
              primaryText: primaryText,
              onTap: () {
                final nextVal = !_draft.autoContinueNextRakaat;
                var nextCfg = _draft.copyWith(autoContinueNextRakaat: nextVal);
                if (nextVal && nextCfg.rakaats.length >= 2) {
                  final list = List<RakaatConfig>.from(nextCfg.rakaats);
                  for (int i = 1; i < list.length; i++) {
                    if (!list[i].hasSurah) break;
                    list[i] =
                        PrayerFlowHelper.computeNextContinuation(list[i - 1]);
                  }
                  nextCfg = nextCfg.copyWith(rakaats: list);
                }
                setState(() => _draft = nextCfg);
              },
            ),
            _featurePillChip(
              icon: Icons.pan_tool_alt_outlined,
              label: 'Qunut',
              active: _draft.includeQunutSubuh,
              color: gold,
              cardBg: cardBg,
              border: border,
              primaryText: primaryText,
              onTap: () => setState(() {
                _draft = _draft.copyWith(
                  includeQunutSubuh: !_draft.includeQunutSubuh,
                );
              }),
            ),
            _featurePillChip(
              icon: Icons.lock_outline_rounded,
              label: _id ? 'Kunci Sajadah' : 'Touch-Lock',
              active: _draft.imamTouchLock,
              color: const Color(0xFFF97316),
              cardBg: cardBg,
              border: border,
              primaryText: primaryText,
              onTap: () => setState(() {
                _draft =
                    _draft.copyWith(imamTouchLock: !_draft.imamTouchLock);
              }),
            ),
          ],
        ),
      ],
    );
  }

  Widget _visualModeTile({
    required IconData icon,
    required String title,
    required String subtitle,
    required bool selected,
    required Color color,
    required Color cardBg,
    required Color border,
    required Color primaryText,
    required Color mutedText,
    required VoidCallback onTap,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(15),
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 9),
        decoration: BoxDecoration(
          color: selected
              ? color.withValues(alpha: widget.isDark ? 0.22 : 0.12)
              : cardBg,
          borderRadius: BorderRadius.circular(15),
          border: Border.all(
            color: selected ? color : border,
            width: selected ? 1.6 : 1.0,
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 20, color: selected ? color : mutedText),
            const SizedBox(height: 4),
            Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: selected ? color : primaryText,
                fontSize: 12,
                fontWeight: FontWeight.w800,
              ),
            ),
            Text(
              subtitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: mutedText,
                fontSize: 10,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _featurePillChip({
    required IconData icon,
    required String label,
    required bool active,
    required Color color,
    required Color cardBg,
    required Color border,
    required Color primaryText,
    required VoidCallback onTap,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(13),
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        decoration: BoxDecoration(
          color: active
              ? color.withValues(alpha: widget.isDark ? 0.22 : 0.13)
              : cardBg,
          borderRadius: BorderRadius.circular(13),
          border: Border.all(
            color: active ? color : border,
            width: active ? 1.4 : 1.0,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 15, color: active ? color : primaryText),
            const SizedBox(width: 5),
            Text(
              label,
              style: TextStyle(
                color: active ? color : primaryText,
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildAdvancedAccordion({
    required List<PrayerFlowPreset> builtInPresets,
    required bool isCompact,
    required Color cardBg,
    required Color surface,
    required Color border,
    required Color primaryText,
    required Color mutedText,
    required Color accent,
    required Color gold,
  }) {
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: border),
      ),
      child: Column(
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: () => setState(() => _showAdvanced = !_showAdvanced),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
              child: Row(
                children: [
                  Icon(Icons.tune_rounded, size: 17, color: accent),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _id
                          ? 'Pengaturan Lanjutan, Jeda & Preset'
                          : 'Advanced Timings, Schedule & Presets',
                      style: TextStyle(
                        color: primaryText,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  AnimatedRotation(
                    turns: _showAdvanced ? 0.5 : 0.0,
                    duration: const Duration(milliseconds: 220),
                    child: Icon(
                      Icons.keyboard_arrow_down_rounded,
                      color: mutedText,
                      size: 20,
                    ),
                  ),
                ],
              ),
            ),
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 260),
            curve: Curves.easeOutCubic,
            child: _showAdvanced
                ? Padding(
                    padding: const EdgeInsets.fromLTRB(13, 0, 13, 13),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Divider(height: 1, color: border),
                        const SizedBox(height: 12),

                        // Presets Row
                        Row(
                          children: [
                            Icon(Icons.bookmarks_rounded,
                                size: 15, color: gold),
                            const SizedBox(width: 6),
                            Text(
                              _id ? 'Preset Tersimpan & Bawaan' : 'Presets',
                              style: TextStyle(
                                color: primaryText,
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const Spacer(),
                            TextButton.icon(
                              onPressed: _promptSavePreset,
                              style: TextButton.styleFrom(
                                foregroundColor: accent,
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 8, vertical: 4),
                                minimumSize: Size.zero,
                                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              ),
                              icon: const Icon(Icons.add_rounded, size: 15),
                              label: Text(
                                _id ? 'Simpan' : 'Save',
                                style: const TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w700),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        ValueListenableBuilder<List<PrayerFlowPreset>>(
                          valueListenable:
                              AppState.instance.savedPrayerPresetsNotifier,
                          builder: (context, savedPresets, _) {
                            final allPresets = [
                              ...savedPresets,
                              ...builtInPresets
                            ];
                            return SingleChildScrollView(
                              scrollDirection: Axis.horizontal,
                              child: Row(
                                children: [
                                  for (final p in allPresets)
                                    Padding(
                                      padding: const EdgeInsets.only(right: 8),
                                      child: InkWell(
                                        borderRadius:
                                            BorderRadius.circular(12),
                                        onTap: () {
                                          setState(() {
                                            _draft = p.config
                                                .copyWith(enabled: true)
                                                .normalized();
                                            _selectedRakaatIndex = 0;
                                            _pinnedMilestonePosture = null;
                                          });
                                        },
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 10, vertical: 6),
                                          decoration: BoxDecoration(
                                            color: p.isBuiltIn
                                                ? surface
                                                : accent.withValues(
                                                    alpha: 0.14),
                                            borderRadius:
                                                BorderRadius.circular(12),
                                            border: Border.all(
                                              color: p.isBuiltIn
                                                  ? border
                                                  : accent.withValues(
                                                      alpha: 0.45),
                                            ),
                                          ),
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Icon(
                                                p.isBuiltIn
                                                    ? Icons.auto_awesome_rounded
                                                    : Icons.bookmark_rounded,
                                                size: 13,
                                                color:
                                                    p.isBuiltIn ? gold : accent,
                                              ),
                                              const SizedBox(width: 5),
                                              Text(
                                                p.name,
                                                style: TextStyle(
                                                  color: primaryText,
                                                  fontSize: 11.5,
                                                  fontWeight: FontWeight.w600,
                                                ),
                                              ),
                                              if (!p.isBuiltIn) ...[
                                                const SizedBox(width: 5),
                                                GestureDetector(
                                                  onTap: () => AppState.instance
                                                      .deletePrayerPreset(p.id),
                                                  child: Icon(
                                                    Icons.close_rounded,
                                                    size: 14,
                                                    color: mutedText,
                                                  ),
                                                ),
                                              ],
                                            ],
                                          ),
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            );
                          },
                        ),

                        const SizedBox(height: 12),

                        // 5-Waktu Schedule & City Picker
                        _buildFiveWaktuScheduleCard(
                          builtInPresets: builtInPresets,
                          cardBg: surface,
                          surface: cardBg,
                          border: border,
                          primaryText: primaryText,
                          mutedText: mutedText,
                          accent: accent,
                          gold: gold,
                        ),

                        const SizedBox(height: 12),

                        // Detailed Timing Sliders
                        _durationRow(
                          label: _id
                              ? 'Jeda Antar Ayat (Countdown)'
                              : 'Inter-Ayah Pause (Countdown)',
                          value: _draft.interAyahDelaySeconds,
                          min: 0,
                          max: 15,
                          step: 1,
                          primaryText: primaryText,
                          mutedText: mutedText,
                          accent: gold,
                          isCompact: isCompact,
                          onChanged: (v) => setState(() => _draft =
                              _draft.copyWith(interAyahDelaySeconds: v)),
                        ),
                        const SizedBox(height: 6),
                        _durationRow(
                          label: _id
                              ? 'Jeda Antar Surat (Mode Bebas)'
                              : 'Inter-Surah Pause (Free Mode)',
                          value: _draft.interSurahDelaySeconds,
                          min: 0,
                          max: 30,
                          step: 1,
                          primaryText: primaryText,
                          mutedText: mutedText,
                          accent: accent,
                          isCompact: isCompact,
                          onChanged: (v) => setState(() => _draft =
                              _draft.copyWith(interSurahDelaySeconds: v)),
                        ),
                        const SizedBox(height: 6),
                        _durationRow(
                          label: _id
                              ? 'Jeda "Aamiin" (Al-Fatihah → Surat)'
                              : '"Ameen" Pause (Al-Fatihah → Surah)',
                          value: _draft.aminDelaySeconds,
                          min: 0,
                          max: 15,
                          step: 1,
                          primaryText: primaryText,
                          mutedText: mutedText,
                          accent: accent,
                          isCompact: isCompact,
                          onChanged: (v) => setState(() =>
                              _draft = _draft.copyWith(aminDelaySeconds: v)),
                        ),
                        if (_draft.transitionMode !=
                            PrayerTransitionMode.manual) ...[
                          const SizedBox(height: 6),
                          _durationRow(
                            label: _id
                                ? 'Jeda Antar Rakaat (Ruku\' & Sujud)'
                                : 'Inter-Rakaat Pause (Ruku\' & Sujud)',
                            value: _draft.rakaatDelaySeconds,
                            min: 5,
                            max: 180,
                            step: 5,
                            primaryText: primaryText,
                            mutedText: mutedText,
                            accent: accent,
                            isCompact: isCompact,
                            onChanged: (v) => setState(() => _draft =
                                _draft.copyWith(rakaatDelaySeconds: v)),
                          ),
                        ],
                        if (_draft.rakaatCount >= 3 &&
                            _draft.transitionMode !=
                                PrayerTransitionMode.manual) ...[
                          const SizedBox(height: 6),
                          _durationRow(
                            label: _id
                                ? 'Jeda Tasyahud Awal (setelah R2)'
                                : 'First Tashahhud Pause (after R2)',
                            value: _draft.tasyahudDelaySeconds,
                            min: 10,
                            max: 240,
                            step: 5,
                            primaryText: primaryText,
                            mutedText: mutedText,
                            accent: gold,
                            isCompact: isCompact,
                            onChanged: (v) => setState(() => _draft =
                                _draft.copyWith(tasyahudDelaySeconds: v)),
                          ),
                        ],
                        if (_draft.transitionMode ==
                            PrayerTransitionMode.autoWake) ...[
                          const SizedBox(height: 6),
                          _durationRow(
                            label: _id
                                ? 'Jeda Hening Minimum Auto-Wake'
                                : 'Min Silent Guard (Auto-Wake)',
                            value: _draft.autoWakeGuardSeconds,
                            min: 5,
                            max: 60,
                            step: 1,
                            primaryText: primaryText,
                            mutedText: mutedText,
                            accent: gold,
                            isCompact: isCompact,
                            onChanged: (v) => setState(() => _draft =
                                _draft.copyWith(autoWakeGuardSeconds: v)),
                          ),
                        ],

                        Divider(height: 18, color: border),

                        // Display & Imam Switches
                        _compactSwitchRow(
                          icon: Icons.brightness_2_rounded,
                          iconColor: gold,
                          title: _id
                              ? 'Redupkan Layar (OLED Black) Saat Jeda'
                              : 'Dim Screen (OLED Black) During Pause',
                          subtitle: _id
                              ? 'Anti-silau saat ruku\'/sujud & hemat baterai'
                              : 'Anti-glare during ruku\'/sujud & saves battery',
                          value: _draft.dimScreenDuringPause,
                          primaryText: primaryText,
                          mutedText: mutedText,
                          accent: accent,
                          onChanged: (v) => setState(() => _draft =
                              _draft.copyWith(dimScreenDuringPause: v)),
                        ),
                        Divider(height: 12, color: border),
                        _compactSwitchRow(
                          icon: Icons.notifications_active_outlined,
                          iconColor: accent,
                          title: _id
                              ? 'Pengingat Ayat Sajdah (Tilawah)'
                              : 'Sajdah Tilawah Reminder',
                          subtitle: _id
                              ? 'Tampilkan tanda khusus pada 15 ayat sajdah'
                              : 'Show a subtle badge on the 15 Sajdah ayahs',
                          value: _draft.showSajdahReminder,
                          primaryText: primaryText,
                          mutedText: mutedText,
                          accent: accent,
                          onChanged: (v) => setState(() =>
                              _draft = _draft.copyWith(showSajdahReminder: v)),
                        ),
                        Divider(height: 12, color: border),
                        _compactSwitchRow(
                          icon: Icons.self_improvement_rounded,
                          iconColor: gold,
                          title: _id
                              ? 'Jeda Otomatis Sujud Tilawah (${_draft.sajdahPauseSeconds}d)'
                              : 'Auto-Pause on Sajdah (${_draft.sajdahPauseSeconds}s)',
                          subtitle: _id
                              ? 'Pause tenang setelah baca ayat sajdah sebelum lanjut'
                              : 'Calmly pauses after a Sajdah verse before continuing',
                          value: _draft.autoPauseOnSajdah,
                          primaryText: primaryText,
                          mutedText: mutedText,
                          accent: accent,
                          onChanged: (v) => setState(() =>
                              _draft = _draft.copyWith(autoPauseOnSajdah: v)),
                        ),
                        Divider(height: 12, color: border),
                        _compactSwitchRow(
                          icon: Icons.speed_rounded,
                          iconColor: const Color(0xFF38BDF8),
                          title: _id
                              ? 'Tombol Gulir Manual Sirr (Opsional)'
                              : 'Manual Sirr Auto-Pace Pill (Optional)',
                          subtitle: _id
                              ? 'Munculkan tombol timer Sirr (${_draft.sirrWordsPerMinute} kata/mnt)'
                              : 'Show optional manual Sirr timer pill (${_draft.sirrWordsPerMinute} WPM)',
                          value: _draft.autoPaceSirriyah,
                          primaryText: primaryText,
                          mutedText: mutedText,
                          accent: const Color(0xFF38BDF8),
                          onChanged: (v) => setState(() =>
                              _draft = _draft.copyWith(autoPaceSirriyah: v)),
                        ),

                        const SizedBox(height: 10),
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 8),
                          decoration: BoxDecoration(
                            color: gold.withValues(alpha: 0.10),
                            borderRadius: BorderRadius.circular(11),
                            border:
                                Border.all(color: gold.withValues(alpha: 0.30)),
                          ),
                          child: Row(
                            children: [
                              Icon(Icons.do_not_disturb_on_rounded,
                                  size: 15, color: gold),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  _id
                                      ? 'Aktifkan Mode Jangan Ganggu (DND) agar notifikasi tidak muncul saat sholat. Layar otomatis tetap menyala.'
                                      : 'Enable Do Not Disturb (DND) so notifications do not interrupt prayer. Screen stays awake automatically.',
                                  style: TextStyle(
                                    color: primaryText.withValues(alpha: 0.85),
                                    fontSize: 11,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  )
                : const SizedBox.shrink(),
          ),
        ],
      ),
    );
  }

  Widget _buildFiveWaktuScheduleCard({
    required List<PrayerFlowPreset> builtInPresets,
    required Color cardBg,
    required Color surface,
    required Color border,
    required Color primaryText,
    required Color mutedText,
    required Color accent,
    required Color gold,
  }) {
    final scheduleSvc = PrayerScheduleService.instance;
    return AnimatedBuilder(
      animation: Listenable.merge([
        scheduleSvc.cityNotifier,
        scheduleSvc.completedTodayNotifier,
      ]),
      builder: (context, _) {
        final city = scheduleSvc.cityNotifier.value;
        final completed = scheduleSvc.completedTodayNotifier.value;
        final snap = scheduleSvc.computeSchedule(city: city);
        final suggested = snap.suggestedPrayerSlot;

        const fiveSlots = [
          PrayerSlotKind.subuh,
          PrayerSlotKind.dzuhur,
          PrayerSlotKind.ashar,
          PrayerSlotKind.maghrib,
          PrayerSlotKind.isya,
        ];

        return Container(
          width: double.infinity,
          padding: const EdgeInsets.all(11),
          decoration: BoxDecoration(
            color: cardBg,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: gold.withValues(alpha: 0.30)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.access_time_filled_rounded,
                      size: 15, color: Color(0xFFD4AF37)),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      _id
                          ? 'Jadwal 5 Waktu (${completed.length}/5)'
                          : '5 Daily Prayers (${completed.length}/5)',
                      style: TextStyle(
                        color: primaryText,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  PopupMenuButton<PrayerCityPreset>(
                    tooltip: _id ? 'Pilih Kota' : 'Choose City',
                    color: surface,
                    onSelected: (picked) => scheduleSvc.setCity(picked),
                    itemBuilder: (_) => [
                      for (final c in PrayerCityPreset.presets)
                        PopupMenuItem<PrayerCityPreset>(
                          value: c,
                          child: Row(
                            children: [
                              Icon(
                                c.id == city.id
                                    ? Icons.check_circle_rounded
                                    : Icons.location_on_outlined,
                                size: 16,
                                color: c.id == city.id ? accent : mutedText,
                              ),
                              const SizedBox(width: 8),
                              Text(
                                '${c.name} • ${c.countryLabel}',
                                style: TextStyle(
                                  color: primaryText,
                                  fontSize: 12.5,
                                  fontWeight: c.id == city.id
                                      ? FontWeight.w700
                                      : FontWeight.w500,
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(
                        color: surface,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: border),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.location_on_rounded,
                              size: 13, color: accent),
                          const SizedBox(width: 4),
                          Text(
                            city.name,
                            style: TextStyle(
                              color: primaryText,
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Icon(Icons.arrow_drop_down_rounded,
                              size: 15, color: mutedText),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 5),
              Text(
                _id
                    ? 'Berikutnya: ${snap.nextSlot.label(isId: true)} (${PrayerScheduleSnapshot.formatHm(snap.nextSlotTime)} • ${snap.formatCountdown(isId: true)})'
                    : 'Next: ${snap.nextSlot.label(isId: false)} (${PrayerScheduleSnapshot.formatHm(snap.nextSlotTime)} • in ${snap.formatCountdown(isId: false)})',
                style: TextStyle(
                  color: mutedText,
                  fontSize: 10.5,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final slot in fiveSlots)
                    Builder(
                      builder: (context) {
                        final bool isSelected = _draft.prayerSlot == slot;
                        final bool isSuggested = suggested == slot;
                        final bool isDone = completed.contains(slot);
                        final String hm = PrayerScheduleSnapshot.formatHm(
                          snap.timeForSlot(slot),
                        );
                        return InkWell(
                          borderRadius: BorderRadius.circular(11),
                          onTap: () =>
                              _applyPresetForSlot(slot, builtInPresets),
                          onLongPress: () =>
                              scheduleSvc.toggleSlotCompleted(slot),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 5),
                            decoration: BoxDecoration(
                              color: isSelected
                                  ? accent.withValues(alpha: 0.16)
                                  : (isSuggested
                                      ? gold.withValues(alpha: 0.12)
                                      : surface),
                              borderRadius: BorderRadius.circular(11),
                              border: Border.all(
                                color: isSelected
                                    ? accent
                                    : (isSuggested
                                        ? gold.withValues(alpha: 0.55)
                                        : border),
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                GestureDetector(
                                  onTap: () =>
                                      scheduleSvc.toggleSlotCompleted(slot),
                                  child: Icon(
                                    isDone
                                        ? Icons.check_circle_rounded
                                        : Icons.radio_button_unchecked_rounded,
                                    size: 13.5,
                                    color: isDone
                                        ? accent
                                        : (isSuggested ? gold : mutedText),
                                  ),
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  '${slot.label(isId: _id)} $hm',
                                  style: TextStyle(
                                    color: isSelected || isDone
                                        ? accent
                                        : primaryText,
                                    fontSize: 11,
                                    fontWeight: isSelected || isSuggested
                                        ? FontWeight.w800
                                        : FontWeight.w600,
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
            ],
          ),
        );
      },
    );
  }

  Widget _ayahStepper({
    required String label,
    required int value,
    required int min,
    required int max,
    required Color primaryText,
    required Color mutedText,
    required Color border,
    required VoidCallback onTapValue,
    required ValueChanged<int> onChanged,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 3),
      decoration: BoxDecoration(
        color: widget.isDark
            ? const Color(0xFF0E1318)
            : const Color(0xFFF3F8F6),
        borderRadius: BorderRadius.circular(11),
        border: Border.all(color: border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.only(left: 4, right: 3),
            child: Text(
              label,
              style: TextStyle(color: mutedText, fontSize: 11),
            ),
          ),
          InkWell(
            borderRadius: BorderRadius.circular(7),
            onTap: value > min ? () => onChanged(value - 1) : null,
            child: Padding(
              padding: const EdgeInsets.all(3),
              child: Icon(
                Icons.remove_rounded,
                size: 15,
                color: value > min
                    ? primaryText
                    : mutedText.withValues(alpha: 0.3),
              ),
            ),
          ),
          InkWell(
            borderRadius: BorderRadius.circular(6),
            onTap: onTapValue,
            child: Container(
              constraints: const BoxConstraints(minWidth: 26),
              alignment: Alignment.center,
              padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 1),
              child: Text(
                '$value',
                style: TextStyle(
                  color: primaryText,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ),
          InkWell(
            borderRadius: BorderRadius.circular(7),
            onTap: value < max ? () => onChanged(value + 1) : null,
            child: Padding(
              padding: const EdgeInsets.all(3),
              child: Icon(
                Icons.add_rounded,
                size: 15,
                color: value < max
                    ? primaryText
                    : mutedText.withValues(alpha: 0.3),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _durationRow({
    required String label,
    required int value,
    required int min,
    required int max,
    required int step,
    required Color primaryText,
    required Color mutedText,
    required Color accent,
    required bool isCompact,
    required ValueChanged<int> onChanged,
  }) {
    final Widget slider = SliderTheme(
      data: SliderTheme.of(context).copyWith(
        activeTrackColor: accent,
        thumbColor: accent,
        inactiveTrackColor: accent.withValues(alpha: 0.2),
        trackHeight: 3,
        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
      ),
      child: Slider(
        value: value.toDouble().clamp(min.toDouble(), max.toDouble()),
        min: min.toDouble(),
        max: max.toDouble(),
        divisions: ((max - min) ~/ step).clamp(1, 100),
        onChanged: (d) => onChanged((d / step).round() * step),
      ),
    );

    final Widget valueText = SizedBox(
      width: 52,
      child: Text(
        value == 0 ? 'Off' : '$value ${_id ? "dtk" : "s"}',
        textAlign: TextAlign.end,
        style: TextStyle(
          color: accent,
          fontSize: 12,
          fontWeight: FontWeight.w800,
        ),
      ),
    );

    if (isCompact) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(
                    color: primaryText,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              valueText,
            ],
          ),
          slider,
        ],
      );
    }

    return Row(
      children: [
        Expanded(
          flex: 3,
          child: Text(
            label,
            style: TextStyle(
              color: primaryText,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        Expanded(
          flex: 3,
          child: slider,
        ),
        valueText,
      ],
    );
  }

  Widget _compactSwitchRow({
    required IconData icon,
    required Color iconColor,
    required String title,
    required String subtitle,
    required bool value,
    required Color primaryText,
    required Color mutedText,
    required Color accent,
    required ValueChanged<bool> onChanged,
  }) {
    return Row(
      children: [
        Icon(icon, size: 17, color: iconColor),
        const SizedBox(width: 9),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: TextStyle(
                  color: primaryText,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
              Text(
                subtitle,
                style: TextStyle(color: mutedText, fontSize: 10.5),
              ),
            ],
          ),
        ),
        Switch.adaptive(
          value: value,
          activeTrackColor: accent,
          onChanged: onChanged,
        ),
      ],
    );
  }
}

class _SurahSearchPickerDialog extends StatefulWidget {
  final HighlightingController controller;
  final int initialSurah;
  final bool isDark;
  final bool isIndonesian;

  const _SurahSearchPickerDialog({
    required this.controller,
    required this.initialSurah,
    required this.isDark,
    required this.isIndonesian,
  });

  @override
  State<_SurahSearchPickerDialog> createState() =>
      _SurahSearchPickerDialogState();
}

class _SurahSearchPickerDialogState extends State<_SurahSearchPickerDialog> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final bg = widget.isDark ? const Color(0xFF141920) : Colors.white;
    final fg = widget.isDark ? Colors.white : const Color(0xFF1A1F24);
    final muted = widget.isDark ? Colors.white60 : Colors.black54;
    const accent = Color(0xFF10B981);

    final meta = widget.controller.repository.surahMetadata;
    final List<int> matches = [];
    final q = _query.trim().toLowerCase();
    for (int s = 1; s <= 114; s++) {
      final en = s <= meta.length ? meta[s - 1].surahNameEn : 'Surah $s';
      final ar = QuranMetadata.getSurahNameArabic(s);
      if (q.isEmpty ||
          '$s'.contains(q) ||
          en.toLowerCase().contains(q) ||
          ar.contains(q)) {
        matches.add(s);
      }
    }

    return Dialog(
      backgroundColor: bg,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: 460,
          maxHeight: MediaQuery.of(context).size.height * 0.82,
        ),
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 14, 14, 8),
              child: TextField(
                autofocus: false,
                style: TextStyle(color: fg, fontSize: 13.5),
                decoration: InputDecoration(
                  prefixIcon: Icon(Icons.search_rounded, color: muted, size: 19),
                  hintText: widget.isIndonesian
                      ? 'Cari surah (nama atau nomor 1-114)...'
                      : 'Search surah (name or number 1-114)...',
                  hintStyle: TextStyle(color: muted, fontSize: 13),
                  isDense: true,
                  filled: true,
                  fillColor: widget.isDark
                      ? const Color(0xFF0D1117)
                      : const Color(0xFFF3F4F6),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide.none,
                  ),
                ),
                onChanged: (v) => setState(() => _query = v),
              ),
            ),
            Expanded(
              child: ListView.builder(
                itemCount: matches.length,
                itemBuilder: (ctx, idx) {
                  final s = matches[idx];
                  final en =
                      s <= meta.length ? meta[s - 1].surahNameEn : 'Surah $s';
                  final ar = QuranMetadata.getSurahNameArabic(s);
                  final count = QuranMetadata.getAyahCount(s);
                  final isSelected = s == widget.initialSurah;
                  return ListTile(
                    dense: true,
                    selected: isSelected,
                    selectedTileColor: accent.withValues(alpha: 0.14),
                    leading: CircleAvatar(
                      radius: 14,
                      backgroundColor: isSelected
                          ? accent
                          : accent.withValues(alpha: 0.14),
                      child: Text(
                        '$s',
                        style: TextStyle(
                          color: isSelected ? Colors.white : accent,
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    title: Text(
                      en,
                      style: TextStyle(
                        color: fg,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    subtitle: Text(
                      '$count ${widget.isIndonesian ? "ayat" : "ayahs"}',
                      style: TextStyle(color: muted, fontSize: 11),
                    ),
                    trailing: Text(
                      ar,
                      style: TextStyle(
                        fontFamily: QuranTypography.quranWordsFont,
                        color: isSelected ? accent : const Color(0xFFD4AF37),
                        fontSize: 17,
                      ),
                    ),
                    onTap: () => Navigator.pop(ctx, s),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AyahNumberPickerDialog extends StatelessWidget {
  final String title;
  final int minVal;
  final int maxVal;
  final int initial;
  final bool isDark;

  const _AyahNumberPickerDialog({
    required this.title,
    required this.minVal,
    required this.maxVal,
    required this.initial,
    required this.isDark,
  });

  @override
  Widget build(BuildContext context) {
    final bg = isDark ? const Color(0xFF141920) : Colors.white;
    final fg = isDark ? Colors.white : const Color(0xFF1A1F24);
    const accent = Color(0xFF10B981);
    final int count = (maxVal - minVal + 1).clamp(1, 286);

    return Dialog(
      backgroundColor: bg,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: 380,
          maxHeight: MediaQuery.of(context).size.height * 0.75,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
              child: Text(
                title,
                style: TextStyle(
                  color: fg,
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            Flexible(
              child: GridView.builder(
                padding: const EdgeInsets.all(12),
                shrinkWrap: true,
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 6,
                  mainAxisSpacing: 8,
                  crossAxisSpacing: 8,
                ),
                itemCount: count,
                itemBuilder: (ctx, i) {
                  final numVal = minVal + i;
                  final selected = numVal == initial;
                  return InkWell(
                    borderRadius: BorderRadius.circular(10),
                    onTap: () => Navigator.pop(ctx, numVal),
                    child: Container(
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: selected
                            ? accent
                            : (isDark
                                ? const Color(0xFF1E2630)
                                : const Color(0xFFF3F4F6)),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        '$numVal',
                        style: TextStyle(
                          color: selected ? Colors.white : fg,
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
