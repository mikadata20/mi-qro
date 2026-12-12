import 'dart:async';

import 'package:flutter/material.dart';

import '../core/app_state.dart';
import '../core/highlighting_controller.dart';
import '../core/prayer_flow_models.dart';
import '../core/prayer_schedule_service.dart';
import 'live_sholat_view.dart';
import 'sholat_tutor_view.dart';

/// Portrait & Landscape responsive modal dialog for configuring Prayer Mode
/// Rakaat Flow and Inter-Ayah Countdown settings.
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

  @override
  void initState() {
    super.initState();
    _draft = AppState.instance.prayerFlowConfig.normalized();
    unawaited(
      PrayerScheduleService.instance.ensureLoaded().then((_) {
        if (mounted) setState(() {});
      }),
    );
  }

  void _applyPresetForSlot(
    PrayerSlotKind slot,
    List<PrayerFlowPreset> builtInPresets,
  ) {
    final targetId = PrayerScheduleService.presetIdForSlot(slot);
    final match = builtInPresets.where((p) => p.id == targetId).firstOrNull;
    if (match != null) {
      setState(() {
        _draft = match.config.copyWith(enabled: true).normalized();
      });
    } else {
      setState(() {
        _draft = _draft.copyWith(enabled: true, prayerSlot: slot);
      });
    }
  }

  bool get _id => AppState.instance.isIndonesian;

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

    // If Auto-Continue is enabled and this rakaat has a surah, cascade forward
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
    final int maxVal = isStart ? maxA : maxA;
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
      _updateRakaat(rakaatIndex, r.copyWith(startAyah: picked, endAyah: newEnd));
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
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
          title: Text(
            _id ? 'Simpan Preset Sholat' : 'Save Prayer Preset',
            style: TextStyle(color: fg, fontSize: 16, fontWeight: FontWeight.w700),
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

  @override
  Widget build(BuildContext context) {
    final Size size = MediaQuery.of(context).size;
    final bool isCompact = size.width < 520;
    final Color surface =
        widget.isDark ? const Color(0xFF11161C) : const Color(0xFFFDFBF7);
    final Color cardBg =
        widget.isDark ? const Color(0xFF192028) : Colors.white;
    final Color border =
        widget.isDark ? Colors.white12 : Colors.black12;
    final Color primaryText =
        widget.isDark ? const Color(0xFFF3EFE6) : const Color(0xFF1A1F24);
    final Color mutedText =
        widget.isDark ? Colors.white60 : Colors.black54;
    const Color accent = Color(0xFF10B981);
    const Color gold = Color(0xFFD4AF37);

    final builtInPresets = PrayerFlowHelper.builtInPresets(isIndonesian: _id);

    final Widget modeSwitch = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          _draft.enabled
              ? (_id ? 'Alur Rakaat Aktif' : 'Rakaat Flow On')
              : (_id ? 'Mode Bebas' : 'Free Mode'),
          style: TextStyle(
            color: _draft.enabled ? accent : mutedText,
            fontSize: 12,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(width: 6),
        Switch.adaptive(
          value: _draft.enabled,
          activeTrackColor: accent,
          onChanged: (v) =>
              setState(() => _draft = _draft.copyWith(enabled: v)),
        ),
      ],
    );

    return Dialog(
      backgroundColor: surface,
      insetPadding: EdgeInsets.symmetric(
        horizontal: isCompact ? 10 : 18,
        vertical: 14,
      ),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(22),
        side: BorderSide(color: border),
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: 780,
          maxHeight: size.height * 0.92,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // ── Header (Portrait & Landscape Adaptive) ────────────────────
            Padding(
              padding: EdgeInsets.fromLTRB(
                isCompact ? 14 : 18,
                14,
                isCompact ? 8 : 12,
                10,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: accent.withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: const Icon(
                          Icons.mosque_rounded,
                          color: accent,
                          size: 20,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _id
                                  ? 'Pengaturan Sholat & Jeda Ayat'
                                  : 'Prayer & Ayah Pause Settings',
                              style: TextStyle(
                                color: primaryText,
                                fontSize: isCompact ? 14.5 : 16,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            Text(
                              _id
                                  ? 'Atur jeda countdown antar ayat, alur rakaat, surah & rentang ayat'
                                  : 'Configure inter-ayah countdown, rakaat flow, surah & ayah ranges',
                              style: TextStyle(color: mutedText, fontSize: 11.5),
                            ),
                          ],
                        ),
                      ),
                      if (!isCompact) modeSwitch,
                      Tooltip(
                        message: _id
                            ? 'Buka Mode Live Sholat (Sajadah Pintar)'
                            : 'Open Live Sholat Mode',
                        child: TextButton.icon(
                          style: TextButton.styleFrom(
                            foregroundColor: accent,
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 4),
                            minimumSize: Size.zero,
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                          onPressed: () {
                            final slot = _draft.prayerSlot;
                            Navigator.pop(context);
                            unawaited(
                              LiveSholatScreen.show(
                                context,
                                initialSlot: slot,
                              ),
                            );
                          },
                          icon: const Icon(Icons.sensors_rounded, size: 16),
                          label: const Text(
                            'Live',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ),
                      Tooltip(
                        message: _id
                            ? 'Buka Panduan Sholat Otonom'
                            : 'Open Autonomous Sholat Tutor',
                        child: TextButton.icon(
                          style: TextButton.styleFrom(
                            foregroundColor: gold,
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 4),
                            minimumSize: Size.zero,
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                          onPressed: () {
                            final slot = _draft.prayerSlot;
                            Navigator.pop(context);
                            unawaited(
                              SholatTutorScreen.show(
                                context,
                                initialSlot: slot,
                              ),
                            );
                          },
                          icon: const Icon(Icons.school_rounded, size: 16),
                          label: Text(
                            _id ? 'Belajar' : 'Tutor',
                            style: const TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ),
                      IconButton(
                        icon: Icon(Icons.close_rounded, color: mutedText, size: 20),
                        onPressed: () => Navigator.pop(context),
                      ),
                    ],
                  ),
                  if (isCompact) ...[
                    const SizedBox(height: 6),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 2),
                      decoration: BoxDecoration(
                        color: cardBg,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: border),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              _id ? 'Mode Rakaat Flow' : 'Rakaat Flow Mode',
                              style: TextStyle(
                                color: primaryText,
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          modeSwitch,
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
            Divider(height: 1, color: border),

            // ── Scrollable Body ───────────────────────────────────────────
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(18, 14, 18, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Auto Mode (Hands-Free Imam Voice Search Loop)
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 8),
                      decoration: BoxDecoration(
                        color: _draft.autoSearchMode
                            ? accent.withValues(alpha: 0.14)
                            : cardBg,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: _draft.autoSearchMode
                              ? accent.withValues(alpha: 0.65)
                              : border,
                        ),
                      ),
                      child: Material(
                        type: MaterialType.transparency,
                        child: SwitchListTile.adaptive(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          secondary: Icon(
                            Icons.hearing_rounded,
                            color: _draft.autoSearchMode ? accent : mutedText,
                          ),
                          title: Text(
                            _id
                                ? 'Auto Mode (Deteksi Bacaan Imam)'
                                : 'Auto Mode (Follow Imam Recitation)',
                            style: TextStyle(
                              color: primaryText,
                              fontSize: 13.5,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          subtitle: Text(
                            _id
                                ? 'Buka Search Ayat otomatis saat mulai, setelah Amin, dan saat Imam rukuk / selesai membaca.'
                                : 'Auto-opens Voice Search on start, after Amin, and when Imam finishes or stops to ruku.',
                            style: TextStyle(
                              color: mutedText,
                              fontSize: 11,
                            ),
                          ),
                          value: _draft.autoSearchMode,
                          activeTrackColor: accent,
                          onChanged: (v) => setState(() {
                            _draft = _draft.copyWith(
                              autoSearchMode: v,
                              enabled: v ? true : _draft.enabled,
                            );
                          }),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),

                    // 0. Live 5-Waktu Schedule Strip + City Selector + Daily Tracker
                    _buildFiveWaktuScheduleCard(
                      builtInPresets: builtInPresets,
                      cardBg: cardBg,
                      surface: surface,
                      border: border,
                      primaryText: primaryText,
                      mutedText: mutedText,
                      accent: accent,
                      gold: gold,
                    ),

                    const SizedBox(height: 14),

                    // 1. Presets Row
                    Row(
                      children: [
                        Icon(Icons.bookmarks_rounded, size: 15, color: gold),
                        const SizedBox(width: 6),
                        Text(
                          _id ? 'Preset Cepat' : 'Quick Presets',
                          style: TextStyle(
                            color: primaryText,
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const Spacer(),
                        TextButton.icon(
                          onPressed: _promptSavePreset,
                          style: TextButton.styleFrom(
                            foregroundColor: accent,
                            padding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 4),
                            minimumSize: Size.zero,
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                          icon: const Icon(Icons.add_rounded, size: 16),
                          label: Text(
                            _id ? 'Simpan Preset' : 'Save Preset',
                            style: const TextStyle(
                                fontSize: 12, fontWeight: FontWeight.w700),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    ValueListenableBuilder<List<PrayerFlowPreset>>(
                      valueListenable:
                          AppState.instance.savedPrayerPresetsNotifier,
                      builder: (context, savedPresets, _) {
                        final allPresets = [...savedPresets, ...builtInPresets];
                        return SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            children: [
                              for (final p in allPresets)
                                Padding(
                                  padding: const EdgeInsets.only(right: 8),
                                  child: InkWell(
                                    borderRadius: BorderRadius.circular(14),
                                    onTap: () {
                                      setState(() {
                                        _draft = p.config
                                            .copyWith(enabled: true)
                                            .normalized();
                                      });
                                    },
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 11, vertical: 7),
                                      decoration: BoxDecoration(
                                        color: p.isBuiltIn
                                            ? cardBg
                                            : accent.withValues(alpha: 0.14),
                                        borderRadius: BorderRadius.circular(14),
                                        border: Border.all(
                                          color: p.isBuiltIn
                                              ? border
                                              : accent.withValues(alpha: 0.45),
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
                                            color: p.isBuiltIn ? gold : accent,
                                          ),
                                          const SizedBox(width: 5),
                                          Text(
                                            p.name,
                                            style: TextStyle(
                                              color: primaryText,
                                              fontSize: 12,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                          if (!p.isBuiltIn) ...[
                                            const SizedBox(width: 6),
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

                    const SizedBox(height: 16),

                    // 2. Rakaat Count + Auto-Continue
                    Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              _id ? 'Jumlah Rakaat:' : 'Rakaat Count:',
                              style: TextStyle(
                                color: primaryText,
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            for (final count in [2, 3, 4])
                              ChoiceChip(
                                label: Text(
                                  '$count ${_id ? "Rakaat" : "R"}',
                                  style: TextStyle(
                                    color: _draft.rakaatCount == count
                                        ? Colors.white
                                        : primaryText,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                selected: _draft.rakaatCount == count,
                                selectedColor: accent,
                                backgroundColor: cardBg,
                                side: BorderSide(
                                  color: _draft.rakaatCount == count
                                      ? accent
                                      : border,
                                ),
                                onSelected: (_) {
                                  var nextCfg = _draft.copyWith(
                                    rakaatCount: count,
                                    enabled: true,
                                  );
                                  if (nextCfg.autoContinueNextRakaat &&
                                      nextCfg.rakaats.length >= 2) {
                                    final list = List<RakaatConfig>.from(
                                      nextCfg.rakaats,
                                    );
                                    for (int i = 1; i < list.length; i++) {
                                      if (!list[i].hasSurah) break;
                                      list[i] = PrayerFlowHelper
                                          .computeNextContinuation(list[i - 1]);
                                    }
                                    nextCfg = nextCfg.copyWith(rakaats: list);
                                  }
                                  setState(() => _draft = nextCfg);
                                },
                              ),
                          ],
                        ),
                        // Auto-Continue Toggle Pill
                        InkWell(
                          borderRadius: BorderRadius.circular(14),
                          onTap: () {
                            final nextVal = !_draft.autoContinueNextRakaat;
                            var nextCfg = _draft.copyWith(
                              autoContinueNextRakaat: nextVal,
                            );
                            if (nextVal && nextCfg.rakaats.length >= 2) {
                              final list =
                                  List<RakaatConfig>.from(nextCfg.rakaats);
                              for (int i = 1; i < list.length; i++) {
                                if (!list[i].hasSurah) break;
                                list[i] = PrayerFlowHelper
                                    .computeNextContinuation(list[i - 1]);
                              }
                              nextCfg = nextCfg.copyWith(rakaats: list);
                            }
                            setState(() => _draft = nextCfg);
                          },
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 6),
                            decoration: BoxDecoration(
                              color: _draft.autoContinueNextRakaat
                                  ? accent.withValues(alpha: 0.16)
                                  : cardBg,
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                color: _draft.autoContinueNextRakaat
                                    ? accent
                                    : border,
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.link_rounded,
                                  size: 15,
                                  color: _draft.autoContinueNextRakaat
                                      ? accent
                                      : mutedText,
                                ),
                                const SizedBox(width: 5),
                                Text(
                                  _id
                                      ? 'Sambung Otomatis Ayat'
                                      : 'Auto-Continue Ayahs',
                                  style: TextStyle(
                                    color: _draft.autoContinueNextRakaat
                                        ? accent
                                        : primaryText,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),

                    const SizedBox(height: 14),

                    // 3. Per-Rakaat Cards
                    for (int i = 0; i < _draft.rakaats.length; i++) ...[
                      _buildRakaatCard(
                        index: i,
                        config: _draft.rakaats[i],
                        cardBg: cardBg,
                        border: border,
                        primaryText: primaryText,
                        mutedText: mutedText,
                        accent: accent,
                        gold: gold,
                      ),
                      const SizedBox(height: 10),
                    ],

                    const SizedBox(height: 6),

                    // 4. Timing & Transition Card
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: cardBg,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: border),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              const Icon(Icons.timer_outlined,
                                  size: 16, color: accent),
                              const SizedBox(width: 6),
                              Text(
                                _id
                                    ? 'Pengaturan Jeda & Transisi'
                                    : 'Pause & Transition Settings',
                                style: TextStyle(
                                  color: primaryText,
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),

                          // Transition Mode Selector
                          Text(
                            _id
                                ? 'Mode Transisi Antar Rakaat:'
                                : 'Inter-Rakaat Transition Mode:',
                            style: TextStyle(
                              color: mutedText,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              _transitionChip(
                                mode: PrayerTransitionMode.timer,
                                icon: Icons.hourglass_bottom_rounded,
                                label: _id ? 'Timer Tetap' : 'Fixed Timer',
                                cardBg: surface,
                                border: border,
                                primaryText: primaryText,
                                accent: accent,
                              ),
                              _transitionChip(
                                mode: PrayerTransitionMode.autoWake,
                                icon: Icons.graphic_eq_rounded,
                                label: _id
                                    ? 'Auto-Wake (Deteksi Al-Fatihah)'
                                    : 'Auto-Wake (Voice Al-Fatihah)',
                                cardBg: surface,
                                border: border,
                                primaryText: primaryText,
                                accent: accent,
                              ),
                              _transitionChip(
                                mode: PrayerTransitionMode.manual,
                                icon: Icons.touch_app_rounded,
                                label: _id ? 'Manual (Tap)' : 'Manual Tap',
                                cardBg: surface,
                                border: border,
                                primaryText: primaryText,
                                accent: accent,
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),

                          // ── 1. Jeda Antar Ayat (khusus pindah ayat dalam surat yang sama) ──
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
                          Padding(
                            padding: const EdgeInsets.only(top: 4, bottom: 8),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Wrap(
                                  spacing: 6,
                                  runSpacing: 6,
                                  children: [
                                    for (final sec in [0, 2, 3, 5, 8])
                                      ChoiceChip(
                                        visualDensity: VisualDensity.compact,
                                        label: Text(
                                          sec == 0
                                              ? (_id ? 'Langsung (Off)' : 'Off')
                                              : '$sec ${_id ? "dtk" : "s"}',
                                          style: TextStyle(
                                            color:
                                                _draft.interAyahDelaySeconds ==
                                                        sec
                                                    ? Colors.black
                                                    : primaryText,
                                            fontSize: 11.5,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                        selected:
                                            _draft.interAyahDelaySeconds == sec,
                                        selectedColor: gold,
                                        backgroundColor: surface,
                                        side: BorderSide(
                                          color: _draft.interAyahDelaySeconds ==
                                                  sec
                                              ? gold
                                              : border,
                                        ),
                                        onSelected: (_) => setState(
                                          () => _draft = _draft.copyWith(
                                            interAyahDelaySeconds: sec,
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  _id
                                      ? 'Khusus jeda pindah antar ayat dalam surat yang sama (terpisah dari jeda antar surat).'
                                      : 'Only applies between ayahs within the same surah (independent from inter-surah pause).',
                                  style: TextStyle(
                                      color: mutedText, fontSize: 11),
                                ),
                              ],
                            ),
                          ),
                          Divider(height: 12, color: border),

                          // ── 2. Jeda Antar Surat (khusus selesai surat -> surat berikutnya) ──
                          _durationRow(
                            label: _id
                                ? 'Jeda Antar Surat (Auto-Sambung)'
                                : 'Inter-Surah Pause (Auto-Continue)',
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
                          Padding(
                            padding: const EdgeInsets.only(top: 4, bottom: 8),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Wrap(
                                  spacing: 6,
                                  runSpacing: 6,
                                  children: [
                                    for (final sec in [0, 3, 5, 8, 10, 15])
                                      ChoiceChip(
                                        visualDensity: VisualDensity.compact,
                                        label: Text(
                                          sec == 0
                                              ? (_id ? 'Langsung (Off)' : 'Off')
                                              : '$sec ${_id ? "dtk" : "s"}',
                                          style: TextStyle(
                                            color:
                                                _draft.interSurahDelaySeconds ==
                                                        sec
                                                    ? Colors.white
                                                    : primaryText,
                                            fontSize: 11.5,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                        selected:
                                            _draft.interSurahDelaySeconds ==
                                                sec,
                                        selectedColor: accent,
                                        backgroundColor: surface,
                                        side: BorderSide(
                                          color:
                                              _draft.interSurahDelaySeconds ==
                                                      sec
                                                  ? accent
                                                  : border,
                                        ),
                                        onSelected: (_) => setState(
                                          () => _draft = _draft.copyWith(
                                            interSurahDelaySeconds: sec,
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  _id
                                      ? 'Khusus countdown setelah ayat terakhir selesai sebelum otomatis membuka surat berikutnya (Mode Bebas).'
                                      : 'Only applies after the final ayah of a surah before automatically opening the next surah (Free Mode).',
                                  style: TextStyle(
                                      color: mutedText, fontSize: 11),
                                ),
                              ],
                            ),
                          ),
                          Divider(height: 12, color: border),

                          // ── 3. Jeda "Aamiin" (Al-Fatihah -> Surat Pilihan di Alur Rakaat) ──
                          _durationRow(
                            label: _id
                                ? 'Jeda "Aamiin" (Al-Fatihah → Surat Rakaat)'
                                : '"Ameen" Pause (Al-Fatihah → Rakaat Surah)',
                            value: _draft.aminDelaySeconds,
                            min: 0,
                            max: 15,
                            step: 1,
                            primaryText: primaryText,
                            mutedText: mutedText,
                            accent: accent,
                            isCompact: isCompact,
                            onChanged: (v) => setState(() => _draft =
                                _draft.copyWith(aminDelaySeconds: v)),
                          ),
                          if (_draft.transitionMode !=
                              PrayerTransitionMode.manual) ...[
                            const SizedBox(height: 8),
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
                            const SizedBox(height: 8),
                            _durationRow(
                              label: _id
                                  ? 'Jeda Tasyahud Awal (setelah Rakaat 2)'
                                  : 'First Tashahhud Pause (after Rakaat 2)',
                              value: _draft.tasyahudDelaySeconds,
                              min: 10,
                              max: 240,
                              step: 5,
                              primaryText: primaryText,
                              mutedText: mutedText,
                              accent: accent,
                              isCompact: isCompact,
                              onChanged: (v) => setState(() => _draft =
                                  _draft.copyWith(tasyahudDelaySeconds: v)),
                            ),
                          ],
                          if (_draft.transitionMode ==
                              PrayerTransitionMode.autoWake) ...[
                            const SizedBox(height: 8),
                            _durationRow(
                              label: _id
                                  ? 'Jeda Hening Minimum sebelum Auto-Wake'
                                  : 'Min Silent Guard before Auto-Wake',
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
                            Padding(
                              padding: const EdgeInsets.only(top: 4),
                              child: Text(
                                _id
                                    ? 'Mic di-pause selama jeda hening (agar takbir/tasbih tidak salah tangkap), lalu mendengarkan awal Al-Fatihah dan otomatis lanjut saat Anda mulai membaca.'
                                    : 'Mic stays paused during the silent guard to ignore takbir/tasbih, then listens for Al-Fatihah opening words and advances automatically.',
                                style:
                                    TextStyle(color: mutedText, fontSize: 11),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),

                    const SizedBox(height: 12),

                    // 5. Display & Imam Preferences
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 10),
                      decoration: BoxDecoration(
                        color: cardBg,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: border),
                      ),
                      child: Column(
                        children: [
                          _compactSwitchRow(
                            icon: Icons.brightness_2_rounded,
                            iconColor: gold,
                            title: _id
                                ? 'Redupkan Layar (OLED Black) Saat Jeda'
                                : 'Dim Screen (OLED Black) During Pause',
                            subtitle: _id
                                ? 'Tidak menyilaukan saat ruku\'/sujud & hemat baterai'
                                : 'Anti-glare during ruku\'/sujud & saves battery',
                            value: _draft.dimScreenDuringPause,
                            primaryText: primaryText,
                            mutedText: mutedText,
                            accent: accent,
                            onChanged: (v) => setState(() => _draft =
                                _draft.copyWith(dimScreenDuringPause: v)),
                          ),
                          Divider(height: 14, color: border),
                          _compactSwitchRow(
                            icon: Icons.notifications_active_outlined,
                            iconColor: accent,
                            title: _id
                                ? 'Pengingat Ayat Sajdah (Tilawah)'
                                : 'Sajdah Tilawah Ayah Reminder',
                            subtitle: _id
                                ? 'Tampilkan tanda khusus pada 15 ayat sajdah'
                                : 'Show a subtle badge on the 15 Sajdah ayahs',
                            value: _draft.showSajdahReminder,
                            primaryText: primaryText,
                            mutedText: mutedText,
                            accent: accent,
                            onChanged: (v) => setState(() => _draft =
                                _draft.copyWith(showSajdahReminder: v)),
                          ),
                          Divider(height: 14, color: border),
                          _compactSwitchRow(
                            icon: Icons.self_improvement_rounded,
                            iconColor: gold,
                            title: _id
                                ? 'Jeda Otomatis Sujud Tilawah (${_draft.sajdahPauseSeconds}d)'
                                : 'Auto-Pause on Sajdah (${_draft.sajdahPauseSeconds}s)',
                            subtitle: _id
                                ? 'Pause tenang otomatis setelah baca ayat sajdah (mis. As-Sajdah 32:15) sebelum lanjut'
                                : 'Calmly pauses after a Sajdah verse (e.g. As-Sajdah 32:15) before continuing',
                            value: _draft.autoPauseOnSajdah,
                            primaryText: primaryText,
                            mutedText: mutedText,
                            accent: accent,
                            onChanged: (v) => setState(() => _draft =
                                _draft.copyWith(autoPauseOnSajdah: v)),
                          ),
                          Divider(height: 14, color: border),
                          _compactSwitchRow(
                            icon: Icons.speed_rounded,
                            iconColor: const Color(0xFF38BDF8),
                            title: _id
                                ? 'Tombol Gulir Manual Sirr (Opsional)'
                                : 'Manual Sirr Auto-Pace Pill (Optional)',
                            subtitle: _id
                                ? 'Default sesuai deteksi suara AI; aktifkan untuk memunculkan tombol timer Sirr manual (${_draft.sirrWordsPerMinute} kata/mnt)'
                                : 'Follows AI voice detection by default; enable to show an optional manual Sirr timer pill (${_draft.sirrWordsPerMinute} WPM)',
                            value: _draft.autoPaceSirriyah,
                            primaryText: primaryText,
                            mutedText: mutedText,
                            accent: const Color(0xFF38BDF8),
                            onChanged: (v) => setState(() => _draft =
                                _draft.copyWith(autoPaceSirriyah: v)),
                          ),
                          Divider(height: 14, color: border),
                          _compactSwitchRow(
                            icon: Icons.pan_tool_alt_outlined,
                            iconColor: accent,
                            title: _id
                                ? 'Doa Qunut Subuh (Rakaat 2)'
                                : 'Fajr Qunut Prompt (Rakaat 2)',
                            subtitle: _id
                                ? 'Tampilkan ilustrasi & teks Doa Qunut + tambah jeda ${(_draft.qunutDelaySeconds)}d setelah I\'tidal Subuh'
                                : 'Show Qunut posture & Dua text + add ${_draft.qunutDelaySeconds}s pause after Fajr Rakaat 2 I\'tidal',
                            value: _draft.includeQunutSubuh,
                            primaryText: primaryText,
                            mutedText: mutedText,
                            accent: accent,
                            onChanged: (v) => setState(() => _draft =
                                _draft.copyWith(includeQunutSubuh: v)),
                          ),
                          Divider(height: 14, color: border),
                          _compactSwitchRow(
                            icon: Icons.lock_outline_rounded,
                            iconColor: gold,
                            title: _id
                                ? 'Kunci Sentuh Sajadah (Imam Touch-Lock)'
                                : 'Sajadah Touch-Lock (Imam Shield)',
                            subtitle: _id
                                ? 'Mencegah keluar/geser tidak sengaja saat HP di depan sajadah (tahan 1,5d untuk buka)'
                                : 'Prevents accidental taps near the prayer mat (hold 1.5s to unlock)',
                            value: _draft.imamTouchLock,
                            primaryText: primaryText,
                            mutedText: mutedText,
                            accent: accent,
                            onChanged: (v) => setState(() => _draft =
                                _draft.copyWith(imamTouchLock: v)),
                          ),
                        ],
                      ),
                    ),

                    const SizedBox(height: 10),

                    // 6. DND & Wakelock Info Banner
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 9),
                      decoration: BoxDecoration(
                        color: gold.withValues(alpha: 0.10),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: gold.withValues(alpha: 0.35)),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.do_not_disturb_on_rounded,
                              size: 16, color: gold),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              _id
                                  ? 'Tips Imam: Aktifkan Mode Jangan Ganggu (DND) agar notifikasi tidak muncul saat sholat. Layar otomatis tetap menyala (wakelock aktif).'
                                  : 'Imam Tip: Enable Do Not Disturb (DND) so notifications do not interrupt prayer. Screen stays awake automatically.',
                              style: TextStyle(
                                color: primaryText.withValues(alpha: 0.85),
                                fontSize: 11.5,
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

            Divider(height: 1, color: border),

            // ── Footer Actions (Portrait & Landscape Adaptive) ───────────
            Padding(
              padding: EdgeInsets.fromLTRB(
                isCompact ? 12 : 16,
                10,
                isCompact ? 12 : 16,
                12,
              ),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                alignment: WrapAlignment.end,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: Text(
                      _id ? 'Batal' : 'Cancel',
                      style: TextStyle(color: mutedText),
                    ),
                  ),
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: primaryText,
                      side: BorderSide(color: border),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    onPressed: () {
                      Navigator.pop(
                        context,
                        _draft.copyWith(enabled: false).normalized(),
                      );
                    },
                    icon: const Icon(Icons.menu_book_rounded, size: 16),
                    label: Text(
                      _id ? 'Simpan Mode Bebas' : 'Save Free Mode',
                      style: const TextStyle(fontSize: 12.5),
                    ),
                  ),
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: accent,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 16, vertical: 10),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    onPressed: () {
                      Navigator.pop(
                        context,
                        _draft.copyWith(enabled: true).normalized(),
                      );
                    },
                    icon: const Icon(Icons.play_arrow_rounded, size: 18),
                    label: Text(
                      _id ? 'Mulai Rakaat 1' : 'Start Rakaat 1',
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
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

  Widget _buildRakaatCard({
    required int index,
    required RakaatConfig config,
    required Color cardBg,
    required Color border,
    required Color primaryText,
    required Color mutedText,
    required Color accent,
    required Color gold,
  }) {
    final int maxAyah = QuranMetadata.getAyahCount(config.surahNumber);
    final bool canShowBasmalahToggle =
        config.hasSurah && config.startAyah == 1 && config.surahNumber != 1 && config.surahNumber != 9;
    final bool hasNextRakaat = index + 1 < _draft.rakaats.length;
    final bool isSirrRakaat = _draft.isSirriyahRakaat(index);
    final bool isFardhuSlot = _draft.prayerSlot.isFiveDailyFardhu;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Top row: Rakaat badge + Al-Fatihah toggle + Surah toggle
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  '${_id ? "Rakaat" : "Rakaat"} ${index + 1}',
                  style: TextStyle(
                    color: accent,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              if (isFardhuSlot)
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: (isSirrRakaat ? const Color(0xFF38BDF8) : gold)
                        .withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: (isSirrRakaat ? const Color(0xFF38BDF8) : gold)
                          .withValues(alpha: 0.35),
                    ),
                  ),
                  child: Text(
                    isSirrRakaat
                        ? (_id ? 'Sirr (Pelan)' : 'Sirr (Silent)')
                        : (_id ? 'Jahr (Keras)' : 'Jahr (Aloud)'),
                    style: TextStyle(
                      color: isSirrRakaat ? const Color(0xFF38BDF8) : gold,
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              // Al-Fatihah chip
              FilterChip(
                label: Text(
                  'Al-Fatihah (1–7)',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: config.includeFatihah ? accent : mutedText,
                  ),
                ),
                selected: config.includeFatihah,
                selectedColor: accent.withValues(alpha: 0.15),
                checkmarkColor: accent,
                backgroundColor: Colors.transparent,
                side: BorderSide(
                  color: config.includeFatihah
                      ? accent.withValues(alpha: 0.5)
                      : border,
                ),
                visualDensity: VisualDensity.compact,
                onSelected: (v) {
                  // Prevent turning off both Al-Fatihah and Surah
                  if (!v && !config.hasSurah) return;
                  _updateRakaat(index, config.copyWith(includeFatihah: v));
                },
              ),
              // Surah Pilihan toggle chip
              FilterChip(
                label: Text(
                  _id ? '+ Surah Pilihan' : '+ Chosen Surah',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: config.hasSurah ? gold : mutedText,
                  ),
                ),
                selected: config.hasSurah,
                selectedColor: gold.withValues(alpha: 0.16),
                checkmarkColor: gold,
                backgroundColor: Colors.transparent,
                side: BorderSide(
                  color: config.hasSurah
                      ? gold.withValues(alpha: 0.5)
                      : border,
                ),
                visualDensity: VisualDensity.compact,
                onSelected: (v) {
                  if (!v && !config.includeFatihah) return;
                  _updateRakaat(index, config.copyWith(hasSurah: v));
                },
              ),
            ],
          ),

          if (config.hasSurah) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 10,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                // Surah Selector Button
                InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () => _pickSurahForRakaat(index),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 12, vertical: 8),
                    decoration: BoxDecoration(
                      color: widget.isDark
                          ? const Color(0xFF0E1318)
                          : const Color(0xFFF5F3EE),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: border),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          '${config.surahNumber}. ${_surahNameEn(config.surahNumber)}',
                          style: TextStyle(
                            color: primaryText,
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          _surahNameAr(config.surahNumber),
                          style: TextStyle(
                            fontFamily: QuranTypography.quranWordsFont,
                            color: gold,
                            fontSize: 15,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Icon(Icons.keyboard_arrow_down_rounded,
                            size: 18, color: mutedText),
                      ],
                    ),
                  ),
                ),

                // Start Ayah Stepper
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

                // End Ayah Stepper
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

                // Full Surah quick pill
                if (config.startAyah != 1 || config.endAyah != maxAyah)
                  TextButton(
                    style: TextButton.styleFrom(
                      foregroundColor: accent,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 4),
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
                          fontSize: 11.5, fontWeight: FontWeight.w700),
                    ),
                  ),
              ],
            ),

            const SizedBox(height: 8),

            // Secondary row: Basmalah toggle + Continue to next rakaat button
            Wrap(
              spacing: 12,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (canShowBasmalahToggle)
                  InkWell(
                    borderRadius: BorderRadius.circular(10),
                    onTap: () => _updateRakaat(
                      index,
                      config.copyWith(showBasmalah: !config.showBasmalah),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          config.showBasmalah
                              ? Icons.check_box_rounded
                              : Icons.check_box_outline_blank_rounded,
                          size: 16,
                          color: config.showBasmalah ? accent : mutedText,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          _id ? 'Tampilkan Basmalah' : 'Show Basmalah',
                          style: TextStyle(
                            color: mutedText,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                if (hasNextRakaat)
                  InkWell(
                    borderRadius: BorderRadius.circular(10),
                    onTap: () => _applyContinuationToNext(index),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.fast_forward_rounded,
                            size: 15, color: gold),
                        const SizedBox(width: 4),
                        Text(
                          _id
                              ? 'Sambung ke Rakaat ${index + 2}'
                              : 'Continue into Rakaat ${index + 2}',
                          style: TextStyle(
                            color: gold,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ] else ...[
            const SizedBox(height: 6),
            Text(
              _id
                  ? 'Hanya membaca Al-Fatihah (1–7), tanpa surah tambahan.'
                  : 'Reads Al-Fatihah (1–7) only, no additional surah.',
              style: TextStyle(color: mutedText, fontSize: 11.5),
            ),
          ],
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
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: cardBg,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: gold.withValues(alpha: 0.35)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.access_time_filled_rounded,
                      size: 16, color: Color(0xFFD4AF37)),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      _id
                          ? 'Jadwal Sholat 5 Waktu (${completed.length}/5)'
                          : '5 Daily Prayers Schedule (${completed.length}/5)',
                      style: TextStyle(
                        color: primaryText,
                        fontSize: 13,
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
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Icon(Icons.arrow_drop_down_rounded,
                              size: 16, color: mutedText),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 5),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      _id
                          ? 'Berikutnya: ${snap.nextSlot.label(isId: true)} (${PrayerScheduleSnapshot.formatHm(snap.nextSlotTime)} • ${snap.formatCountdown(isId: true)}) • Tap waktu sholat di bawah untuk pakai presetnya'
                          : 'Next: ${snap.nextSlot.label(isId: false)} (${PrayerScheduleSnapshot.formatHm(snap.nextSlotTime)} • in ${snap.formatCountdown(isId: false)}) • Tap a prayer pill below to load preset',
                      style: TextStyle(
                        color: mutedText,
                        fontSize: 11,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 9),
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
                          borderRadius: BorderRadius.circular(12),
                          onTap: () =>
                              _applyPresetForSlot(slot, builtInPresets),
                          onLongPress: () =>
                              scheduleSvc.toggleSlotCompleted(slot),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 9, vertical: 6),
                            decoration: BoxDecoration(
                              color: isSelected
                                  ? accent.withValues(alpha: 0.16)
                                  : (isSuggested
                                      ? gold.withValues(alpha: 0.12)
                                      : surface),
                              borderRadius: BorderRadius.circular(12),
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
                                    size: 14,
                                    color: isDone
                                        ? accent
                                        : (isSuggested ? gold : mutedText),
                                  ),
                                ),
                                const SizedBox(width: 5),
                                Text(
                                  '${slot.label(isId: _id)} $hm',
                                  style: TextStyle(
                                    color: isSelected
                                        ? accent
                                        : (isDone ? accent : primaryText),
                                    fontSize: 11.5,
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
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
      decoration: BoxDecoration(
        color: widget.isDark
            ? const Color(0xFF0E1318)
            : const Color(0xFFF5F3EE),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.only(left: 4, right: 4),
            child: Text(
              label,
              style: TextStyle(color: mutedText, fontSize: 11.5),
            ),
          ),
          InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: value > min ? () => onChanged(value - 1) : null,
            child: Padding(
              padding: const EdgeInsets.all(4),
              child: Icon(
                Icons.remove_rounded,
                size: 16,
                color: value > min ? primaryText : mutedText.withValues(alpha: 0.3),
              ),
            ),
          ),
          InkWell(
            borderRadius: BorderRadius.circular(6),
            onTap: onTapValue,
            child: Container(
              constraints: const BoxConstraints(minWidth: 30),
              alignment: Alignment.center,
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
              child: Text(
                '$value',
                style: TextStyle(
                  color: primaryText,
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ),
          InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: value < max ? () => onChanged(value + 1) : null,
            child: Padding(
              padding: const EdgeInsets.all(4),
              child: Icon(
                Icons.add_rounded,
                size: 16,
                color: value < max ? primaryText : mutedText.withValues(alpha: 0.3),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _transitionChip({
    required PrayerTransitionMode mode,
    required IconData icon,
    required String label,
    required Color cardBg,
    required Color border,
    required Color primaryText,
    required Color accent,
  }) {
    final bool selected = _draft.transitionMode == mode;
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: () => setState(() => _draft = _draft.copyWith(transitionMode: mode)),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        decoration: BoxDecoration(
          color: selected ? accent.withValues(alpha: 0.16) : cardBg,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: selected ? accent : border),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 15, color: selected ? accent : primaryText),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(
                color: selected ? accent : primaryText,
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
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
      width: 56,
      child: Text(
        value == 0 ? 'Off' : '$value ${_id ? "dtk" : "s"}',
        textAlign: TextAlign.end,
        style: TextStyle(
          color: accent,
          fontSize: 12.5,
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
                    fontSize: 12.5,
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
              fontSize: 12.5,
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
        Icon(icon, size: 18, color: iconColor),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: TextStyle(
                  color: primaryText,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
              Text(
                subtitle,
                style: TextStyle(color: mutedText, fontSize: 11),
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
