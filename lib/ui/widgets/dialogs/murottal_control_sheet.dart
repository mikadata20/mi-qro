import 'dart:async';
import 'package:flutter/material.dart';
import '../../../audio/quran_audio_service.dart';
import '../../../audio/quran_download_service.dart';
import '../../../core/app_state.dart';
import '../../../core/highlighting_controller.dart';
import '../../../core/quran_translation_service.dart';
import 'audio_download_dialog.dart';
import 'dialog_base.dart';
import 'translation_language_sheet.dart';

/// Full Murottal player controls: Qari picker, playback speed, A-B Ayah loop,
/// and sleep timer — usable while reading Mushaf, Daftar Ayat, or on Home.
class MurottalControlSheet extends StatefulWidget {
  final int initialSurah;
  final int initialAyah;

  const MurottalControlSheet({
    super.key,
    required this.initialSurah,
    required this.initialAyah,
  });

  static Future<void> show(
    BuildContext context, {
    int? currentSurah,
    int? currentAyah,
  }) {
    final app = AppState.instance;
    final audio = QuranAudioService.instance;
    final int s = currentSurah ?? audio.activeSurah ?? app.lastSurah;
    final int a = currentAyah ?? audio.activeAyah ?? app.lastAyah;
    return showAdaptiveModalSheet<void>(
      context: context,
      barrierColor: Colors.black54,
      builder: (_) => MurottalControlSheet(
        initialSurah: QuranMetadata.clampSurah(s),
        initialAyah: a.clamp(1, QuranMetadata.getAyahCount(QuranMetadata.clampSurah(s))),
      ),
    );
  }

  @override
  State<MurottalControlSheet> createState() => _MurottalControlSheetState();
}

class _MurottalControlSheetState extends State<MurottalControlSheet> {
  late int _loopStart;
  late int _loopEnd;
  int _loopRepeats = 3; // 0 = infinity

  @override
  void initState() {
    super.initState();
    final audio = QuranAudioService.instance;
    final maxAyah = QuranMetadata.getAyahCount(widget.initialSurah);
    final cfg = audio.loopConfig;
    if (cfg.enabled && cfg.surah == widget.initialSurah) {
      _loopStart = cfg.startAyah.clamp(1, maxAyah);
      _loopEnd = cfg.endAyah.clamp(_loopStart, maxAyah);
      _loopRepeats = cfg.repeatTotal;
    } else {
      _loopStart = widget.initialAyah.clamp(1, maxAyah);
      _loopEnd = (_loopStart + 2).clamp(_loopStart, maxAyah);
      _loopRepeats = 3;
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = AppState.instance;
    final audio = QuranAudioService.instance;
    final isId = app.isIndonesian;
    final maxAyah = QuranMetadata.getAyahCount(widget.initialSurah);
    final surahName = app.isArabic
        ? QuranMetadata.getSurahNameArabic(widget.initialSurah)
        : QuranMetadata.getSurahNameEnglish(widget.initialSurah);

    return AppBottomSheet(
      maxHeightFactor: 0.86,
      headerBuilder: (context, c, isAr, isDark) => AppModalHeader(
        title: isId ? 'Kontrol Audio Murottal' : 'Murottal Audio Controls',
        subtitle: '$surahName • ${isId ? "Ayat" : "Ayah"} ${widget.initialAyah}',
        leading: Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: c.primary.withValues(alpha: 0.14),
            borderRadius: BorderRadius.circular(11),
          ),
          child: Icon(Icons.headphones_rounded, color: c.primary, size: 20),
        ),
        onClose: () => Navigator.of(context).pop(),
      ),
      builder: (context, c, isAr, isDark) => ListenableBuilder(
        listenable: Listenable.merge([
          audio.isPlayingNotifier,
          audio.selectedQariNotifier,
          audio.playbackModeNotifier,
          audio.isPlayingTranslationSegmentNotifier,
          audio.playbackSpeedNotifier,
          audio.loopConfigNotifier,
          audio.sleepTimerRemainingNotifier,
          audio.stopAfterSurahNotifier,
          QuranTranslationService.instance.currentEditionNotifier,
        ]),
        builder: (context, _) {
          final bool playing = audio.isPlayingNotifier.value;
          final QariReciter activeQari = audio.selectedQariNotifier.value;
          final QuranAudioPlaybackMode playbackMode =
              audio.playbackModeNotifier.value;
          final bool isTransSegment =
              audio.isPlayingTranslationSegmentNotifier.value;
          final double speed = audio.playbackSpeedNotifier.value;
          final AudioLoopConfig loop = audio.loopConfigNotifier.value;
          final Duration? sleepRem = audio.sleepTimerRemainingNotifier.value;
          final bool stopAfterSurah = audio.stopAfterSurahNotifier.value;
          final activeEdition =
              QuranTranslationService.instance.currentEditionNotifier.value;
          final studioPack = QuranTranslationAudioCatalog.packForLanguage(
            activeEdition.languageCode,
          );
          final String langCode = activeEdition.languageCode.toUpperCase();
          final int activeSurah = audio.activeSurah ?? widget.initialSurah;
          final int activeAyah = audio.activeAyah ?? widget.initialAyah;
          final String playBtnLabel = playing
              ? (isId ? 'Jeda' : 'Pause')
              : switch (playbackMode) {
                  QuranAudioPlaybackMode.arabicOnly =>
                    isId ? 'Putar Murottal' : 'Play Murottal',
                  QuranAudioPlaybackMode.indonesianTranslationOnly =>
                    isId ? 'Putar Arti $langCode' : 'Play $langCode Voice',
                  QuranAudioPlaybackMode.arabicThenIndonesianTranslation =>
                    isId ? 'Putar Arab + Arti' : 'Play Arab + $langCode',
                };

          return ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
            children: [
              // 1. Transport Controls Row
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: c.primary.withValues(alpha: isDark ? 0.14 : 0.08),
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(
                    color: c.primary.withValues(alpha: isDark ? 0.35 : 0.22),
                  ),
                ),
                child: Column(
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        IconButton.filledTonal(
                          onPressed: () => unawaited(audio.skipToPreviousAyah()),
                          icon: const Icon(Icons.skip_previous_rounded),
                          tooltip: isId ? 'Ayat Sebelumnya' : 'Previous Ayah',
                        ),
                        const SizedBox(width: 14),
                        FilledButton.icon(
                          style: FilledButton.styleFrom(
                            backgroundColor: c.primary,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 20,
                              vertical: 12,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16),
                            ),
                          ),
                          onPressed: () async {
                            if (playing) {
                              await audio.pause();
                            } else {
                              await audio.play(
                                surah: activeSurah,
                                ayah: activeAyah,
                                continuous: true,
                              );
                            }
                          },
                          icon: Icon(
                            playing
                                ? Icons.pause_rounded
                                : Icons.play_arrow_rounded,
                            size: 22,
                          ),
                          label: Text(
                            playBtnLabel,
                            style: const TextStyle(fontWeight: FontWeight.w800),
                          ),
                        ),
                        const SizedBox(width: 14),
                        IconButton.filledTonal(
                          onPressed: () => unawaited(audio.skipToNextAyah()),
                          icon: const Icon(Icons.skip_next_rounded),
                          tooltip: isId ? 'Ayat Berikutnya' : 'Next Ayah',
                        ),
                      ],
                    ),
                    if (playing && isTransSegment) ...[
                      const SizedBox(height: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFF0EA5E9).withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Text(
                          '🔊 ${isId ? 'Memutar Arti' : 'Playing'}: ${QuranTranslationAudioCatalog.activeVoiceSourceLabel(isIndonesianUi: isId)}',
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF0EA5E9),
                          ),
                        ),
                      ),
                    ],
                    if (playing || audio.isPaused) ...[
                      const SizedBox(height: 6),
                      TextButton.icon(
                        onPressed: () => unawaited(audio.stop()),
                        icon: const Icon(Icons.stop_rounded, size: 17),
                        label: Text(isId ? 'Hentikan Audio' : 'Stop Playback'),
                      ),
                    ],
                  ],
                ),
              ),

              const SizedBox(height: 16),

              // 2. Playback Mode: Arab Saja / Arti Indonesia / Arab + Arti
              Row(
                children: [
                  Expanded(
                    child: Text(
                      isId
                          ? 'Mode Suara (Murottal & Arti)'
                          : 'Audio Mode (Recitation & Translation)',
                      style: TextStyle(
                        color: c.text,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  TextButton.icon(
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                    ),
                    onPressed: () {
                      Navigator.of(context).pop();
                      AudioDownloadDialog.show(
                        context,
                        initialPackage: playbackMode.includesTranslation
                            ? AudioDownloadPackage.indonesianTranslation
                            : AudioDownloadPackage.murottal,
                      );
                    },
                    icon: const Icon(Icons.cloud_download_rounded, size: 15),
                    label: Text(
                      isId ? 'Unduh Offline' : 'Offline',
                      style: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  ChoiceChip(
                    label: Text(isId ? 'Murottal Saja' : 'Arabic Only'),
                    selected:
                        playbackMode == QuranAudioPlaybackMode.arabicOnly,
                    onSelected: (_) => unawaited(
                      audio.setPlaybackMode(QuranAudioPlaybackMode.arabicOnly),
                    ),
                  ),
                  ChoiceChip(
                    label: Text(
                      isId ? 'Murottal + Arti $langCode' : 'Arabic + $langCode',
                    ),
                    selected: playbackMode ==
                        QuranAudioPlaybackMode.arabicThenIndonesianTranslation,
                    onSelected: (_) => unawaited(
                      audio.setPlaybackMode(
                        QuranAudioPlaybackMode.arabicThenIndonesianTranslation,
                      ),
                    ),
                  ),
                  ChoiceChip(
                    label: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(isId ? 'Arti $langCode Saja' : '$langCode Only'),
                        const SizedBox(width: 5),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 5,
                            vertical: 1,
                          ),
                          decoration: BoxDecoration(
                            color: (studioPack != null
                                    ? const Color(0xFF10B981)
                                    : const Color(0xFF0EA5E9))
                                .withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(5),
                          ),
                          child: Text(
                            studioPack != null ? 'Studio' : 'TTS',
                            style: TextStyle(
                              fontSize: 9,
                              fontWeight: FontWeight.w800,
                              color: studioPack != null
                                  ? const Color(0xFF10B981)
                                  : const Color(0xFF0EA5E9),
                            ),
                          ),
                        ),
                      ],
                    ),
                    selected: playbackMode ==
                        QuranAudioPlaybackMode.indonesianTranslationOnly,
                    onSelected: (_) => unawaited(
                      audio.setPlaybackMode(
                        QuranAudioPlaybackMode.indonesianTranslationOnly,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              // Multi-language translation voice picker pill
              Material(
                color: Colors.transparent,
                child: InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () => TranslationLanguageSheet.show(context),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 11,
                      vertical: 9,
                    ),
                    decoration: BoxDecoration(
                      color: isDark
                          ? Colors.white.withValues(alpha: 0.05)
                          : const Color(0xFFF1F5F9),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: (studioPack != null
                                ? const Color(0xFF10B981)
                                : const Color(0xFF0EA5E9))
                            .withValues(alpha: 0.35),
                      ),
                    ),
                    child: Row(
                      children: [
                        Text(
                          activeEdition.flag,
                          style: const TextStyle(fontSize: 20),
                        ),
                        const SizedBox(width: 9),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                isId
                                    ? 'Bahasa Suara Arti: ${activeEdition.languageName}'
                                    : 'Translation Voice: ${activeEdition.englishLanguageName}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: c.text,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              const SizedBox(height: 1),
                              Text(
                                studioPack != null
                                    ? (isId
                                        ? '🎙️ Studio Audio Asli • ${studioPack.narrator}'
                                        : '🎙️ Human Studio Audio • ${studioPack.narrator}')
                                    : (isId
                                        ? '🔊 Suara AI Multi-Bahasa (20+ bahasa dunia)'
                                        : '🔊 Multi-Language AI Voice TTS (20+ languages)'),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: studioPack != null
                                      ? const Color(0xFF10B981)
                                      : const Color(0xFF0EA5E9),
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: c.primary.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            isId ? 'Ganti' : 'Change',
                            style: TextStyle(
                              color: c.primary,
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 11,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: c.primary.withValues(alpha: isDark ? 0.10 : 0.06),
                  borderRadius: BorderRadius.circular(11),
                  border: Border.all(
                    color: c.primary.withValues(alpha: 0.22),
                  ),
                ),
                child: Text(
                  switch (playbackMode) {
                    QuranAudioPlaybackMode.arabicOnly => isId
                        ? 'Urutan: Qari (${activeQari.shortName}) membaca ayat demi ayat.'
                        : 'Flow: Qari (${activeQari.shortName}) recites verse by verse.',
                    QuranAudioPlaybackMode.arabicThenIndonesianTranslation =>
                      isId
                          ? 'Urutan: Qari (${activeQari.shortName}) baca ayat → dilanjutkan suara Arti ${activeEdition.languageName} → otomatis lanjut ayat berikutnya.'
                          : 'Flow: Qari (${activeQari.shortName}) recites → ${activeEdition.englishLanguageName} voice translation → next verse.',
                    QuranAudioPlaybackMode.indonesianTranslationOnly => isId
                        ? (studioPack != null
                            ? 'Urutan: Memutar suara Arti ${activeEdition.languageName} (Studio ${studioPack.narrator} • gratis).'
                            : 'Urutan: Memutar suara Arti ${activeEdition.languageName} menggunakan AI Voice TTS multi-bahasa.')
                        : (studioPack != null
                            ? 'Flow: ${activeEdition.englishLanguageName} translation studio audio (${studioPack.narrator} • free).'
                            : 'Flow: ${activeEdition.englishLanguageName} translation spoken via multi-language AI Voice TTS.'),
                  },
                  style: TextStyle(
                    color: c.textSecondary,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    height: 1.35,
                  ),
                ),
              ),

              const SizedBox(height: 16),

              // 3. Qari Selection
              Text(
                playbackMode == QuranAudioPlaybackMode.indonesianTranslationOnly
                    ? (isId
                        ? 'Pilihan Qari (Aktif untuk mode Arab)'
                        : 'Reciter (Active in Arabic modes)')
                    : (isId ? 'Pilihan Qari (Murottal)' : 'Reciter (Qari)'),
                style: TextStyle(
                  color: playbackMode ==
                          QuranAudioPlaybackMode.indonesianTranslationOnly
                      ? c.textSecondary
                      : c.text,
                  fontSize: 13.5,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final q in QariCatalog.all)
                    ChoiceChip(
                      label: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(q.shortName),
                          if (q.supportsWordTiming) ...[
                            const SizedBox(width: 4),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 5,
                                vertical: 1,
                              ),
                              decoration: BoxDecoration(
                                color: c.primary.withValues(alpha: 0.18),
                                borderRadius: BorderRadius.circular(5),
                              ),
                              child: Text(
                                'Per-Kata',
                                style: TextStyle(
                                  fontSize: 9,
                                  fontWeight: FontWeight.w800,
                                  color: c.primary,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                      selected: activeQari.id == q.id,
                      onSelected: (_) => unawaited(audio.setQari(q)),
                    ),
                ],
              ),

              const SizedBox(height: 16),

              // 3. Playback Speed
              Text(
                isId ? 'Kecepatan Baca' : 'Playback Speed',
                style: TextStyle(
                  color: c.text,
                  fontSize: 13.5,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  for (final s in QuranAudioService.speedOptions)
                    ChoiceChip(
                      label: Text('${s}x'),
                      selected: (speed - s).abs() < 0.02,
                      onSelected: (_) => unawaited(audio.setPlaybackSpeed(s)),
                    ),
                ],
              ),

              const SizedBox(height: 16),

              // 4. A-B Verse Range Loop (Hifz Repeat)
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: isDark
                      ? Colors.white.withValues(alpha: 0.04)
                      : Colors.black.withValues(alpha: 0.03),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: loop.enabled
                        ? c.primary.withValues(alpha: 0.55)
                        : c.border,
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(Icons.repeat_rounded, color: c.primary, size: 19),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            isId
                                ? 'Ulang Rentang Ayat (Loop A–B Hafalan)'
                                : 'A–B Verse Range Loop (Memorization)',
                            style: TextStyle(
                              color: c.text,
                              fontSize: 13.5,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        if (loop.enabled)
                          TextButton(
                            onPressed: () => audio.clearLoop(),
                            child: Text(isId ? 'Matikan' : 'Disable'),
                          ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: _AyahStepper(
                            label: isId ? 'Mulai Ayat' : 'Start Ayah',
                            value: _loopStart,
                            min: 1,
                            max: maxAyah,
                            c: c,
                            onChanged: (v) {
                              setState(() {
                                _loopStart = v;
                                if (_loopEnd < _loopStart) _loopEnd = _loopStart;
                              });
                            },
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: _AyahStepper(
                            label: isId ? 'Sampai Ayat' : 'End Ayah',
                            value: _loopEnd,
                            min: _loopStart,
                            max: maxAyah,
                            c: c,
                            onChanged: (v) => setState(() => _loopEnd = v),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          isId ? 'Ulang:' : 'Repeat:',
                          style: TextStyle(
                            color: c.textSecondary,
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        for (final rep in [1, 3, 5, 10, 0])
                          ChoiceChip(
                            label: Text(rep == 0 ? '∞' : '${rep}x'),
                            selected: _loopRepeats == rep,
                            onSelected: (_) => setState(() => _loopRepeats = rep),
                          ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: c.primary,
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        onPressed: () {
                          unawaited(
                            audio.playLoopRange(
                              surah: widget.initialSurah,
                              startAyah: _loopStart,
                              endAyah: _loopEnd,
                              repeatTotal: _loopRepeats,
                            ),
                          );
                        },
                        icon: const Icon(Icons.playlist_play_rounded),
                        label: Text(
                          isId
                              ? 'Putar Loop Ayat $_loopStart–$_loopEnd (${_loopRepeats == 0 ? "Terus-menerus" : "${_loopRepeats}x"})'
                              : 'Loop Ayah $_loopStart–$_loopEnd (${_loopRepeats == 0 ? "∞" : "${_loopRepeats}x"})',
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 16),

              // 5. Sleep Timer
              Row(
                children: [
                  Icon(Icons.bedtime_rounded, color: c.gold, size: 18),
                  const SizedBox(width: 8),
                  Text(
                    isId ? 'Sleep Timer (Berhenti Otomatis)' : 'Sleep Timer',
                    style: TextStyle(
                      color: c.text,
                      fontSize: 13.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const Spacer(),
                  if (sleepRem != null)
                    Text(
                      '${sleepRem.inMinutes}:${(sleepRem.inSeconds % 60).toString().padLeft(2, '0')}',
                      style: TextStyle(
                        color: c.primary,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  ChoiceChip(
                    label: Text(isId ? 'Mati' : 'Off'),
                    selected: sleepRem == null && !stopAfterSurah,
                    onSelected: (_) {
                      audio.setSleepTimer(null);
                      audio.setStopAfterCurrentSurah(false);
                    },
                  ),
                  for (final mins in [10, 15, 30, 45, 60])
                    ChoiceChip(
                      label: Text('${mins}m'),
                      selected: sleepRem != null &&
                          sleepRem.inMinutes > mins - 2 &&
                          sleepRem.inMinutes <= mins,
                      onSelected: (_) {
                        audio.setStopAfterCurrentSurah(false);
                        audio.setSleepTimer(Duration(minutes: mins));
                      },
                    ),
                  ChoiceChip(
                    label: Text(isId ? 'Akhir Surat' : 'End of Surah'),
                    selected: stopAfterSurah,
                    onSelected: (v) {
                      if (v) audio.setSleepTimer(null);
                      audio.setStopAfterCurrentSurah(v);
                    },
                  ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}

class _AyahStepper extends StatelessWidget {
  final String label;
  final int value;
  final int min;
  final int max;
  final ThemeColors c;
  final ValueChanged<int> onChanged;

  const _AyahStepper({
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.c,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: c.border),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: TextStyle(color: c.textSecondary, fontSize: 10.5),
                ),
                Text(
                  '$value',
                  style: TextStyle(
                    color: c.text,
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            visualDensity: VisualDensity.compact,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
            onPressed: value > min ? () => onChanged(value - 1) : null,
            icon: const Icon(Icons.remove_rounded, size: 18),
          ),
          IconButton(
            visualDensity: VisualDensity.compact,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
            onPressed: value < max ? () => onChanged(value + 1) : null,
            icon: const Icon(Icons.add_rounded, size: 18),
          ),
        ],
      ),
    );
  }
}
