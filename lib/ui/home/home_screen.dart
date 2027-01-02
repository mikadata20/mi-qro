import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../audio/murojaah_audio_mode_sheet.dart';
import '../../audio/pitch_maqam_sheet.dart';
import '../../audio/quran_audio_service.dart';
import '../../audio/quran_timing_service.dart';
import '../../audio/screen_recording_service.dart';
import '../../core/app_flavor.dart';
import '../../core/app_state.dart';
import '../../core/hafiz_program_service.dart';
import '../../core/hafiz_reminder_service.dart';
import '../../core/hafiz_srs_service.dart';
import '../../core/highlighting_controller.dart';
import '../../core/platform_utils.dart';
import '../../core/prayer_schedule_service.dart';
import '../../core/qibla_math.dart';
import '../../core/quran_study_service.dart';
import '../../core/quran_translation_service.dart';
import '../../core/subscription_service.dart';
import '../../core/tv_cast_service.dart';
import '../../iqro/iqro_progress_service.dart';
import '../../maglis/maglis_controller.dart';
import '../../maglis/maglis_core.dart';
import '../../mushaf/mushaf_view.dart';
import '../adhan_clock_screen.dart';
import '../hafiz_studio_screen.dart';
import '../kitabah_canvas_screen.dart';
import '../murottal_video_studio_screen.dart';
import '../prayer_flow_setup_sheet.dart';
import '../sajadah_smart_view.dart';
import '../sholat_tutor_view.dart';
import '../tajweed_academy_screen.dart';
import '../voice_ayat_guide_screen.dart';
import '../widgets/dialogs/dialog_service.dart';
import '../widgets/dialogs/quran_tafsir_chat_sheet.dart';
import '../widgets/dialogs/subscription_paywall_sheet.dart';
import '../widgets/dialogs/translation_language_sheet.dart';
import '../widgets/dialogs/tv_cast_sheet.dart';
import '../widgets/hafiz_kids_ui.dart';
import '../widgets/hafiz_reminder_sheet.dart';
import '../widgets/home_hafiz_mission_card.dart';
import '../widgets/prayer_posture_widget.dart';
import 'flavor_home_views.dart';
import 'home_tabs.dart';
import 'home_visuals.dart';

/// Modern Emerald-Glass Home Dashboard for `mi-qro` (ngabar).
///
/// Sits cleanly alongside [TrackingScreen] inside an [IndexedStack] in `main.dart`
/// so that existing ASR, Mushaf, Iqro, Prayer Mode, Audio & Maglis sessions are
/// never disposed or disrupted.
class HomeScreen extends StatefulWidget {
  final HighlightingController controller;
  final bool isRecording;
  final VoidCallback onVoiceSearchToggle;
  final VoidCallback onToggleRecord;

  const HomeScreen({
    super.key,
    required this.controller,
    required this.isRecording,
    required this.onVoiceSearchToggle,
    required this.onToggleRecord,
  });

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _tabIndex = 0;

  @override
  void initState() {
    super.initState();
    unawaited(IqroProgressService.instance.ensureLoaded());
    unawaited(PrayerScheduleService.instance.ensureLoaded());
  }

  String _getSurahName(int surahNum, bool isArabic) {
    final metadata = widget.controller.repository.surahMetadata;
    if (surahNum >= 1 && surahNum <= metadata.length) {
      final s = metadata[surahNum - 1];
      return isArabic ? s.surahName : s.surahNameEn;
    }
    final verse1 = widget.controller.repository.getVerse(surahNum, 1);
    return isArabic ? (verse1?.surahName ?? '') : (verse1?.surahNameEn ?? '');
  }

  Future<void> _openQuranReading({required bool mushafMode}) async {
    final app = AppState.instance;
    if (mushafMode && !MushafProvider.instance.isReady) {
      unawaited(MushafProvider.instance.loadData());
    }
    if (app.isIqroMode) await app.setIqroMode(false);
    if (app.isPrayerMode) await app.setPrayerMode(false);
    app.setMushafMode(mushafMode);
    app.setHomeMode(false);
    if (mounted && Navigator.of(context).canPop()) {
      Navigator.of(context).popUntil((route) => route.isFirst);
    }
  }

  Future<void> _jumpToSurahAyah(
    int surah,
    int ayah, {
    bool? forceMushafMode,
  }) async {
    final app = AppState.instance;
    if (app.isIqroMode) await app.setIqroMode(false);
    if (app.isPrayerMode) await app.setPrayerMode(false);
    if (forceMushafMode != null) {
      app.setMushafMode(forceMushafMode);
    }
    await widget.controller.setTargetSurah(
      surah,
      preserveOtherSurahStates: true,
      clearTargetSurah: false,
    );
    widget.controller.setManualAyah(surah, ayah);
    app.saveLastPosition(surah, ayah);
    final mappedPage = MushafView.getPageForAyah(surah, ayah);
    if (mappedPage != null) {
      app.saveMushafPage(mappedPage);
    }
    unawaited(QuranTimingService.instance.ensureSurahLoaded(surah));
    app.setHomeMode(false);
  }

  void _openStudyNavigator({int initialTab = 0}) {
    DialogService.showSurahPicker(
      context,
      current: AppState.instance.lastSurah,
      controller: widget.controller,
      isRecording: widget.isRecording,
      isVoiceSearching: false,
      onToggleRecord: widget.onToggleRecord,
      onVoiceSearchToggle: () => unawaited(_openVoiceSearch()),
      initialTab: initialTab,
      onPick: (s, {ayah}) {
        if (Navigator.of(context).canPop()) {
          Navigator.of(context).pop();
        }
        unawaited(_jumpToSurahAyah(s, ayah ?? 1));
      },
      onPickPage: (p) {
        AppState.instance.saveMushafPage(p);
        final first = MushafView.getFirstAyahOnPage(p);
        unawaited(
          _jumpToSurahAyah(
            first?.$1 ?? AppState.instance.lastSurah,
            first?.$2 ?? 1,
            forceMushafMode: true,
          ),
        );
      },
    );
  }

  Future<void> _openIqro({int? jilid}) async {
    final app = AppState.instance;
    if (app.isPrayerMode) await app.setPrayerMode(false);
    if (jilid != null && jilid != app.iqroJilid) {
      await app.setIqroPosition(jilid, 1);
    }
    await app.setIqroMode(true);
    app.setHomeMode(false);
  }

  Future<void> _openPrayerMode() async {
    await AppState.instance.setPrayerMode(true);
  }

  Future<void> _openSurahInPrayerMode(int surah, int ayah) async {
    final app = AppState.instance;
    if (app.isIqroMode) await app.setIqroMode(false);
    if (app.prayerFlowConfig.enabled) {
      await app.setPrayerFlowConfig(
        app.prayerFlowConfig.copyWith(enabled: false),
      );
    }
    await widget.controller.setTargetSurah(
      surah,
      preserveOtherSurahStates: true,
      clearTargetSurah: false,
    );
    widget.controller.setManualAyah(surah, ayah);
    app.saveLastPosition(surah, ayah);
    await app.setPrayerMode(true);
    app.setHomeMode(false);
  }

  Future<void> _openImamSetup() async {
    final app = AppState.instance;
    final result = await showPrayerFlowSetupDialog(
      context: context,
      controller: widget.controller,
      isDark: app.isDarkMode,
    );
    if (result != null && mounted) {
      await app.setPrayerFlowConfig(result);
      await app.setPrayerMode(true);
    }
  }

  Future<void> _openMaglis() async {
    final app = AppState.instance;
    if (MaglisController.instance.inSession) {
      app.setHomeMode(false);
      return;
    }
    app.recordMaglisTap();
    if (!app.hasSeenMaglisExplanation) {
      await DialogService.showMaglisExplanation(context);
      if (!mounted) return;
    }
    DialogService.showMaglisEntry(context);
  }

  Future<void> _openVoiceSearch() async {
    final app = AppState.instance;
    if (app.isIqroMode) await app.setIqroMode(false);
    if (AppFlavorConfig.current.flavor == AppFlavor.mipray) {
      if (!app.isPrayerMode) await app.setPrayerMode(true);
    } else {
      if (app.isPrayerMode) await app.setPrayerMode(false);
    }
    app.setHomeMode(false);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      widget.onVoiceSearchToggle();
    });
  }

  Future<void> _openTajweedMode() async {
    final app = AppState.instance;
    if (!SubscriptionService.instance.isPremium) {
      SubscriptionPaywallSheet.show(context);
      return;
    }
    app.setMode(AppMode.tajweed);
    widget.controller.setTajweedMode(true);
    await _openQuranReading(mushafMode: app.isMushafMode);
    app.showTajweedBanner();
  }

  Future<void> _openAutoTalqin() async {
    final app = AppState.instance;
    if (!SubscriptionService.instance.isPremium) {
      SubscriptionPaywallSheet.show(context);
      return;
    }
    await app.setAutoTalqinEnabled(true);
    await _openQuranReading(mushafMode: app.isMushafMode);
  }

  Future<void> _openSambungAyat() async {
    final app = AppState.instance;
    if (!SubscriptionService.instance.isPremium) {
      SubscriptionPaywallSheet.show(context);
      return;
    }
    await app.setSambungAyatEnabled(true);
    await _openQuranReading(mushafMode: app.isMushafMode);
  }

  Future<void> _openBlurHafalan({int? surah, int? ayah}) async {
    final app = AppState.instance;
    if (surah != null && ayah != null) {
      unawaited(app.saveLastPosition(surah, ayah));
      widget.controller.setTargetSurah(surah);
      widget.controller.activeAyah.value = ayah;
      final page = MushafView.getPageForAyah(surah, ayah);
      if (page != null && page > 0) {
        app.currentMushafPage.value = page;
      }
    }
    if (!app.isBlurMode) {
      app.toggleBlurMode();
    }
    await _openQuranReading(mushafMode: true);
    app.showBlurBanner(true);
  }

  Future<void> _openHafizStudio({
    int initialTabIndex = 0,
    (int surah, int start, int end)? tikrarBlock,
    HomePalette? palette,
  }) async {
    await HafizStudioScreen.show(
      context,
      controller: widget.controller,
      onOpenBlurAtAyah: (surah, ayah) =>
          _openBlurHafalan(surah: surah, ayah: ayah),
      onOpenMoreHafalanTools: palette == null
          ? null
          : () => unawaited(_showHafalanQuickSheet(palette)),
      initialTabIndex: initialTabIndex,
      initialTikrarBlock: tikrarBlock,
    );
  }

  Future<void> _startHafizTalqin(int surah, int startAyah, int endAyah) async {
    await HafizProgramService.instance.setStepDone(talqin: true);
    unawaited(
      QuranAudioService.instance.play(
        surah: surah,
        ayah: startAyah,
        continuous: false,
      ),
    );
    final surahName = _getSurahName(surah, false);
    AppState.instance.showBanner(
      AppBannerInfo(
        id: 'hafiz_talqin_${surah}_$startAyah',
        messageAr: 'استماع التلقين • $surahName $startAyah–$endAyah',
        messageEn: '🎧 Playing Talqin Qori: $surahName $startAyah–$endAyah',
        messageId: '🎧 Memutar Talqin Qori: $surahName ayat $startAyah–$endAyah',
        icon: Icons.headphones_rounded,
        customDuration: const Duration(seconds: 3),
      ),
    );
  }

  Future<void> _showHafalanQuickSheet(HomePalette p) async {
    unawaited(HafizProgramService.instance.ensureLoaded());
    unawaited(HafizSrsService.instance.ensureLoaded());
    unawaited(HafizReminderService.instance.ensureLoaded());
    final app = AppState.instance;
    final isId = app.isIndonesian;
    final isPro = SubscriptionService.instance.isPremium;
    await _showHomeActionSheet(
      p: p,
      title: isId ? 'Hafalan & Murojaah' : 'Memorization & Murojaah',
      subtitle: isId
          ? 'Pilih metode latihan hafalan Al-Quran'
          : 'Choose your memorization practice mode',
      topCardBuilder: (sheetCtx, dismissSheet) => ListenableBuilder(
        listenable: Listenable.merge([
          HafizProgramService.instance,
          HafizSrsService.instance,
          HafizReminderService.instance,
          HafizReminderService.instance.dueSlotNotifier,
        ]),
        builder: (_, __) => HomeHafizMissionCard(
          p: p,
          controller: widget.controller,
          onOpenProgramSetup: () {
            dismissSheet();
            unawaited(_openHafizStudio(initialTabIndex: 0));
          },
          onOpenHafizStudio: ({initialTabIndex = 0, tikrarBlock}) async {
            dismissSheet();
            await _openHafizStudio(
              initialTabIndex: initialTabIndex,
              tikrarBlock: tikrarBlock,
            );
          },
          onStartTalqinAudio: _startHafizTalqin,
          onOpenBlurAtAyah: (surah, ayah) async {
            dismissSheet();
            await _openBlurHafalan(surah: surah, ayah: ayah);
          },
          onOpenReminderSheet: () =>
              unawaited(HafizReminderSheet.show(sheetCtx)),
          onOpenPrayerMode: () {
            dismissSheet();
            unawaited(
              HafizProgramService.instance.launchTodayMissionInPrayerMode(),
            );
          },
        ),
      ),
      actions: [
        _QuickSheetAction(
          icon: Icons.school_rounded,
          gradient: const [Color(0xFFF59E0B), Color(0xFF10B981)],
          title: isId
              ? 'Hafiz Studio (Sabaq • Tikrar • Ujian Tasmi\')'
              : 'Hafiz Studio (SRS • Tikrar • Tasmi\' Exam)',
          subtitle: isId
              ? 'Jadwal 3-Track Mutqin, pengulangan Rabt + Intip 1 Kata & Ujian Sambung Acak'
              : '3-Track Mutqin schedule, Tikrar & Rabt + Smart Hint & Random Exam',
          badge: 'BARU',
          onTap: () {
            unawaited(_openHafizStudio());
          },
        ),
        _QuickSheetAction(
          icon: Icons.draw_rounded,
          gradient: const [Color(0xFF065F46), Color(0xFFD4A017)],
          title: isId
              ? 'Tulis Ayat (Kanvas Kitabah)'
              : 'Write Ayah (Kitabah Canvas)',
          subtitle: isId
              ? 'Kertas kaligrafi layar penuh dengan tulisan samar & cek kemiripan goresan'
              : 'Full-screen calligraphy paper with faint ghost text & stroke scoring',
          badge: 'BARU',
          onTap: () {
            unawaited(KitabahCanvasScreen.show(
              context,
              controller: widget.controller,
            ));
          },
        ),
        _QuickSheetAction(
          icon: Icons.visibility_off_rounded,
          gradient: const [Color(0xFF34D399), Color(0xFF059669)],
          title: isId ? 'Mode Blur (Uji Hafalan)' : 'Blur Mode (Test Memory)',
          subtitle: isId
              ? 'Ayat disamarkan & terbuka otomatis saat Anda baca'
              : 'Verses blur and reveal as you recite accurately',
          onTap: () {
            unawaited(_openBlurHafalan());
          },
        ),
        _QuickSheetAction(
          icon: Icons.link_rounded,
          gradient: const [Color(0xFF818CF8), Color(0xFF4F46E5)],
          title: isId ? 'Sambung Ayat AI' : 'Continue Ayah AI',
          subtitle: isId
              ? 'Berhenti sejenak dan AI menyambung potongan ayat berikutnya'
              : 'Pause and let AI continue the next verse chunk',
          badge: isPro ? null : 'PRO',
          onTap: () {
            unawaited(_openSambungAyat());
          },
        ),
        _QuickSheetAction(
          icon: Icons.record_voice_over_rounded,
          gradient: const [Color(0xFF38BDF8), Color(0xFF0284C7)],
          title: 'Auto-Talqin',
          subtitle: isId
              ? 'Qari membacakan ayat terlebih dahulu untuk Anda ikuti'
              : 'Qari recites first so you can repeat smoothly',
          badge: isPro ? null : 'PRO',
          onTap: () {
            unawaited(_openAutoTalqin());
          },
        ),
        _QuickSheetAction(
          icon: Icons.headphones_rounded,
          gradient: const [Color(0xFFF59E0B), Color(0xFFD97706)],
          title: "Audio-Only Muroja'ah",
          subtitle: isId
              ? 'Dengar ayat → jeda baca mandiri → lanjut otomatis'
              : 'Hands-free listen → recite pause → auto-advance',
          onTap: () {
            MurojaahAudioModeSheet.show(context);
          },
        ),
        _QuickSheetAction(
          icon: Icons.fact_check_rounded,
          gradient: const [Color(0xFFF43F5E), Color(0xFFBE123C)],
          title: isId
              ? 'Riwayat Evaluasi & Ayat Lupa'
              : 'Mistake History & Review',
          subtitle: isId
              ? 'Daftar kata & ayat yang perlu diulang lintas sesi'
              : 'Words & verses flagged across solo AI and Majlis',
          onTap: () {
            DialogService.showEvaluationHistory(
              context,
              onSelectVerse: (s, a) => unawaited(_jumpToSurahAyah(s, a)),
            );
          },
        ),
      ],
    );
  }

  Future<void> _showMurottalQuickSheet(HomePalette p) async {
    final app = AppState.instance;
    final isId = app.isIndonesian;
    final player = QuranAudioService.instance;
    final isPlaying = player.isPlayingNotifier.value;

    await _showHomeActionSheet(
      p: p,
      title: isId ? 'Murottal & Audio Tilawah' : 'Murottal & Recitation Audio',
      subtitle: isId
          ? 'Pilih Murottal Qari saja atau disambung Suara Arti Multi-Bahasa per ayat'
          : 'Choose Qari recitation only or Qari followed by Multi-Language voice per ayah',
      headerContent: ListenableBuilder(
        listenable: Listenable.merge([
          player.playbackModeNotifier,
          player.selectedQariNotifier,
          QuranTranslationService.instance.currentEditionNotifier,
        ]),
        builder: (context, _) {
          final mode = player.playbackModeNotifier.value;
          final qariName = player.selectedQariNotifier.value.shortName;
          final activeEd =
              QuranTranslationService.instance.currentEditionNotifier.value;
          final studioPack = QuranTranslationAudioCatalog.packForLanguage(
            activeEd.languageCode,
          );
          final langCode = activeEd.languageCode.toUpperCase();
          final String flowDesc = switch (mode) {
            QuranAudioPlaybackMode.arabicOnly => isId
                ? 'Urutan: Qari ($qariName) membaca ayat demi ayat.'
                : 'Flow: Qari ($qariName) recites verse by verse.',
            QuranAudioPlaybackMode.arabicThenIndonesianTranslation => isId
                ? 'Urutan: Qari ($qariName) baca ayat → lanjut Arti ${activeEd.languageName} → ayat berikutnya.'
                : 'Flow: Qari ($qariName) recites → ${activeEd.englishLanguageName} voice → next verse.',
            QuranAudioPlaybackMode.indonesianTranslationOnly => isId
                ? 'Urutan: Memutar suara Arti ${activeEd.languageName} (${studioPack != null ? 'Studio ${studioPack.narrator}' : 'AI Voice TTS'}).'
                : 'Flow: ${activeEd.englishLanguageName} translation voice (${studioPack != null ? 'Studio ${studioPack.narrator}' : 'AI Voice TTS'}).',
          };
          Widget modeBtn(
            QuranAudioPlaybackMode target,
            String label,
          ) {
            final bool sel = mode == target;
            return Expanded(
              child: GestureDetector(
                onTap: () => unawaited(player.setPlaybackMode(target)),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 160),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 9,
                  ),
                  decoration: BoxDecoration(
                    color: sel
                        ? const Color(0xFF10B981)
                        : (p.isDark
                            ? Colors.white.withValues(alpha: 0.06)
                            : Colors.black.withValues(alpha: 0.05)),
                    borderRadius: BorderRadius.circular(11),
                    border: Border.all(
                      color: sel
                          ? const Color(0xFF10B981)
                          : p.cardBorder,
                    ),
                  ),
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w800,
                      color: sel ? Colors.white : p.textPrimary,
                    ),
                  ),
                ),
              ),
            );
          }

          return Container(
            margin: const EdgeInsets.fromLTRB(16, 6, 16, 4),
            padding: const EdgeInsets.all(11),
            decoration: BoxDecoration(
              color: const Color(0xFF10B981)
                  .withValues(alpha: p.isDark ? 0.10 : 0.06),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: const Color(0xFF10B981).withValues(alpha: 0.28),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    modeBtn(
                      QuranAudioPlaybackMode.arabicOnly,
                      isId ? 'Murottal Saja' : 'Arabic Only',
                    ),
                    const SizedBox(width: 6),
                    modeBtn(
                      QuranAudioPlaybackMode.arabicThenIndonesianTranslation,
                      isId ? 'Arab + Arti $langCode' : 'Arab + $langCode',
                    ),
                    const SizedBox(width: 6),
                    modeBtn(
                      QuranAudioPlaybackMode.indonesianTranslationOnly,
                      isId ? 'Arti $langCode Saja' : '$langCode Only',
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        flowDesc,
                        style: TextStyle(
                          color: p.textSecondary,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          height: 1.35,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    InkWell(
                      borderRadius: BorderRadius.circular(9),
                      onTap: () => TranslationLanguageSheet.show(context),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFF10B981).withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(9),
                          border: Border.all(
                            color: const Color(0xFF10B981).withValues(alpha: 0.35),
                          ),
                        ),
                        child: Text(
                          '${activeEd.flag} $langCode ▾',
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFF10B981),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          );
        },
      ),
      actions: [
        _QuickSheetAction(
          icon: Icons.tune_rounded,
          gradient: const [Color(0xFF818CF8), Color(0xFF4F46E5)],
          title: isId
              ? 'Atur Qari, Kecepatan, Loop A–B & Sleep Timer'
              : 'Qari, Playback Speed, A–B Loop & Timer',
          subtitle: isId
              ? 'Aktif: ${player.selectedQari.shortName} • ${player.playbackMode.shortLabel} • ${player.playbackSpeed}x'
              : 'Active: ${player.selectedQari.shortName} • ${player.playbackMode.shortLabel} • ${player.playbackSpeed}x',
          onTap: () {
            DialogService.showMurottalControl(
              context,
              currentSurah: app.lastSurah,
              currentAyah: app.lastAyah,
            );
          },
        ),
        _QuickSheetAction(
          icon: isPlaying
              ? Icons.pause_circle_filled_rounded
              : Icons.play_circle_filled_rounded,
          gradient: const [Color(0xFF34D399), Color(0xFF059669)],
          title: isPlaying
              ? (isId ? 'Jeda Murottal Sekarang' : 'Pause Recitation')
              : (isId ? 'Putar Murottal Terakhir' : 'Play Last Position'),
          subtitle:
              '${_getSurahName(app.lastSurah, app.isArabic)} • ${isId ? "Ayat" : "Ayah"} ${app.lastAyah} • ${player.playbackMode.shortLabel}',
          onTap: () async {
            if (isPlaying) {
              await player.pause();
            } else {
              await player.play(
                surah: app.lastSurah,
                ayah: app.lastAyah,
                continuous: true,
              );
            }
          },
        ),
        _QuickSheetAction(
          icon: Icons.headphones_rounded,
          gradient: const [Color(0xFF38BDF8), Color(0xFF0284C7)],
          title: "Audio-Only Muroja'ah (Hands-Free)",
          subtitle: isId
              ? 'Putar ayat → jeda baca → lanjut otomatis'
              : 'Listen → pause to recite → auto-advance',
          onTap: () {
            MurojaahAudioModeSheet.show(context);
          },
        ),
        _QuickSheetAction(
          icon: Icons.download_for_offline_rounded,
          gradient: const [Color(0xFFF59E0B), Color(0xFFD97706)],
          title: isId ? 'Unduh Audio Offline' : 'Download Offline Audio',
          subtitle: isId
              ? 'Simpan audio surah agar bisa diputar tanpa internet'
              : 'Cache surah audio for offline playback',
          onTap: () {
            DialogService.showAudioDownload(context);
          },
        ),
      ],
    );
  }

  Future<void> _showTajwidTafsirQuickSheet(HomePalette p) async {
    final app = AppState.instance;
    final isId = app.isIndonesian;
    final isPro = SubscriptionService.instance.isPremium;

    await _showHomeActionSheet(
      p: p,
      title: isId ? 'Tajwid AI & Tafsir' : 'AI Tajweed & Tafsir',
      subtitle: isId
          ? 'Periksa hukum bacaan dengan AI atau pilih terjemahan/tafsir 80+ bahasa'
          : 'Check recitation rules with AI or choose 80+ translation/tafsir editions',
      actions: [
        _QuickSheetAction(
          icon: Icons.menu_book_rounded,
          gradient: const [Color(0xFF10B981), Color(0xFF047857)],
          title: isId
              ? 'Akademi Tajwid Modern (Lab & Talaqqi)'
              : 'Modern Tajweed Academy (Labs & Quiz)',
          subtitle: isId
              ? 'Kurikulum Tajwid, Lab Makhraj 28 Huruf, Meter Harakat Live, Talaqqi A/B & Kuis'
              : 'Structured lessons, 28-letter Makhraj Lab, Live Mad Meter, Talaqqi A/B & Quiz',
          badge: 'BARU',
          onTap: () {
            unawaited(TajweedAcademyScreen.show(
              context,
              controller: widget.controller,
              onOpenAiTajweedMode: () => unawaited(_openTajweedMode()),
            ));
          },
        ),
        _QuickSheetAction(
          icon: Icons.movie_creation_rounded,
          gradient: const [Color(0xFFEC4899), Color(0xFFF59E0B)],
          title: isId
              ? 'Murottal Video Studio (9:16 TikTok & Shorts)'
              : 'Murottal Video Studio (9:16 TikTok & Shorts)',
          subtitle: isId
              ? 'Upload foto, pilih Qori / audio Practice Studio, backlight ayat & share ke TikTok/Shorts'
              : 'Upload photo, pick Qari or Practice Studio audio, live ayah backlight & share',
          onTap: () {
            unawaited(MurottalVideoStudioScreen.show(context));
          },
        ),
        _QuickSheetAction(
          icon: Icons.headset_mic_rounded,
          gradient: const [Color(0xFF10B981), Color(0xFF0EA5E9)],
          title: isId
              ? 'AI Voice Guide (Tuntunan Headset)'
              : 'AI Voice Guide (Headset Guidance)',
          subtitle: isId
              ? 'Dituntun perlahan per-kata / per-ayat / bisik hafalan via headset dengan AI Mode Prayer'
              : 'Guided slowly phrase-by-phrase, ayah-by-ayah, or whisper prompt via headset',
          onTap: () {
            unawaited(VoiceAyatGuideScreen.show(context));
          },
        ),
        _QuickSheetAction(
          icon: Icons.auto_awesome_rounded,
          gradient: const [Color(0xFF34D399), Color(0xFF059669)],
          title: isId ? 'Mode Tajwid AI' : 'AI Tajweed Mode',
          subtitle: isId
              ? 'Analisis kesalahan harakat, mad, ghunnah & makhraj'
              : 'Analyze harakat, madd, ghunnah & phonetic accuracy',
          badge: isPro ? null : 'PRO',
          onTap: () {
            unawaited(_openTajweedMode());
          },
        ),
        _QuickSheetAction(
          icon: Icons.translate_rounded,
          gradient: const [Color(0xFF38BDF8), Color(0xFF0284C7)],
          title: isId
              ? 'Pilih Terjemahan & Tafsir (80+ Bahasa)'
              : 'Choose Translation & Tafsir (80+ Languages)',
          subtitle: isId
              ? 'Kemenag RI, Tafsir Jalalayn, Ibn Kathir, dll.'
              : 'Switch active Quran translation or tafsir edition',
          onTap: () {
            TranslationLanguageSheet.show(context);
          },
        ),
        _QuickSheetAction(
          icon: Icons.manage_search_rounded,
          gradient: const [Color(0xFFF59E0B), Color(0xFFD97706)],
          title: isId
              ? 'Cari Kata Kunci di Terjemahan'
              : 'Search Translation Keywords',
          subtitle: isId
              ? 'Temukan ayat tentang sabar, shalat, rezeki, dll.'
              : 'Find verses by meaning or topic across the Quran',
          onTap: () {
            DialogService.showTranslationSearch(
              context,
              onSelectVerse: (s, a) => unawaited(_jumpToSurahAyah(s, a)),
            );
          },
        ),
        _QuickSheetAction(
          icon: Icons.menu_book_rounded,
          gradient: const [Color(0xFF818CF8), Color(0xFF4F46E5)],
          title: isId
              ? 'Buka Mode Ayat & Terjemahan'
              : 'Open Verse & Translation Mode',
          subtitle: isId
              ? 'Baca ayat per baris beserta terjemahan & tafsir'
              : 'Read ayah-by-ayah with inline translation',
          onTap: () {
            unawaited(_openQuranReading(mushafMode: false));
          },
        ),
      ],
    );
  }

  Future<void> _showRekamLiveQuickSheet(HomePalette p) async {
    final app = AppState.instance;
    final isId = app.isIndonesian;
    final surah = app.lastSurah;
    final ayah = app.lastAyah;

    await _showHomeActionSheet(
      p: p,
      title: isId ? 'Rekam Layar & Live Streaming' : 'Recording & Live Stream',
      subtitle: isId
          ? 'Bagikan bacaan Anda atau siarkan langsung ke YouTube / Facebook'
          : 'Share recordings or broadcast live via RTMP',
      actions: [
        _QuickSheetAction(
          icon: Icons.video_library_rounded,
          gradient: const [Color(0xFFF43F5E), Color(0xFFBE123C)],
          title: isId ? 'Galeri Rekaman Layar' : 'Screen Recordings Library',
          subtitle: isId
              ? 'Putar, kelola & bagikan hasil rekaman tilawah'
              : 'Preview, manage & share saved videos',
          onTap: () {
            DialogService.showScreenRecordings(context);
          },
        ),
        _QuickSheetAction(
          icon: Icons.live_tv_rounded,
          gradient: const [Color(0xFFEF4444), Color(0xFF991B1B)],
          title: isId ? 'Siaran Langsung (RTMP Live)' : 'RTMP Live Streaming',
          subtitle: isId
              ? 'Live ke YouTube Live atau Facebook Live'
              : 'Stream live directly to YouTube or Facebook',
          onTap: () {
            DialogService.showLiveStream(
              context,
              surah: surah,
              surahName: _getSurahName(surah, app.isArabic),
              ayah: ayah,
              isExternalMicActive: widget.isRecording,
            );
          },
        ),
      ],
    );
  }

  Future<void> _showAllFeaturesSheet(HomePalette p) async {
    final app = AppState.instance;
    final isId = app.isIndonesian;
    final bool isMiQroOnly = AppFlavorConfig.current.flavor == AppFlavor.miqro;

    await _showHomeActionSheet(
      p: p,
      title: isId ? 'Semua Fitur Mi-Qro' : 'All Mi-Qro Features',
      subtitle: isId
          ? 'Akses cepat seluruh alat bantu tilawah & pembelajaran'
          : 'Quick access to every recitation & learning tool',
      actions: [
        if (isMiQroOnly) ...[
          _QuickSheetAction(
            icon: Icons.tv_rounded,
            gradient: const [Color(0xFF8B5CF6), Color(0xFF4F46E5)],
            title: isId ? 'TV Mode & Cast Layar Lebar' : 'TV Mode & Big Screen Cast',
            subtitle: isId
                ? 'Tampilkan Mushaf & sorotan ayat live ke Smart TV atau proyektor'
                : 'Cast live Mushaf & word backlight to Smart TV or projector',
            onTap: () {
              unawaited(TvCastSheet.show(context));
            },
          ),
          _QuickSheetAction(
            icon: Icons.groups_rounded,
            gradient: const [Color(0xFF14B8A6), Color(0xFF0284C7)],
            title: isId ? 'Ngaji Bareng (Live Majelis)' : 'Live Majlis Recitation',
            subtitle: isId
                ? 'Ruang tadarus bersama dengan suara jernih & Mushaf tersinkron'
                : 'Group recitation room with live audio & synced Mushaf',
            onTap: () {
              unawaited(_openMaglis());
            },
          ),
        ] else ...[
          _QuickSheetAction(
            icon: Icons.menu_book_rounded,
            gradient: const [Color(0xFF10B981), Color(0xFF047857)],
            title: isId
                ? 'Akademi Tajwid Modern (Lab & Talaqqi)'
                : 'Modern Tajweed Academy (Labs & Quiz)',
            subtitle: isId
                ? 'Kurikulum Tajwid, Lab Makhraj 28 Huruf, Meter Harakat Live, Talaqqi A/B & Kuis'
                : 'Structured lessons, 28-letter Makhraj Lab, Live Mad Meter, Talaqqi A/B & Quiz',
            badge: 'BARU',
            onTap: () {
              unawaited(TajweedAcademyScreen.show(
                context,
                controller: widget.controller,
                onOpenAiTajweedMode: () => unawaited(_openTajweedMode()),
              ));
            },
          ),
          _QuickSheetAction(
            icon: Icons.movie_creation_rounded,
            gradient: const [Color(0xFFEC4899), Color(0xFFF59E0B)],
            title: isId
                ? 'Murottal Video Studio (9:16 TikTok & Shorts)'
                : 'Murottal Video Studio (9:16 TikTok & Shorts)',
            subtitle: isId
                ? 'Upload foto, pilih Qori / audio Practice Studio, backlight ayat & share ke TikTok/Shorts'
                : 'Upload photo, pick Qari or Practice Studio audio, live ayah backlight & share',
            onTap: () {
              unawaited(MurottalVideoStudioScreen.show(context));
            },
          ),
        ],
        _QuickSheetAction(
          icon: Icons.headset_mic_rounded,
          gradient: const [Color(0xFF10B981), Color(0xFF0EA5E9)],
          title: isId
              ? 'AI Voice Guide (Tuntunan Headset)'
              : 'AI Voice Guide (Headset Guidance)',
          subtitle: isId
              ? 'Dituntun perlahan per-kata / per-ayat via headset saat tilawah'
              : 'Guided slowly phrase-by-phrase or ayah-by-ayah via headset',
          onTap: () {
            unawaited(VoiceAyatGuideScreen.show(context));
          },
        ),
        if (!isMiQroOnly)
          _QuickSheetAction(
            icon: Icons.explore_rounded,
            gradient: const [Color(0xFF10B981), Color(0xFFD97706)],
            title: isId ? 'Sajadah Smart & Kompas Kiblat' : 'Smart Sajadah & Qibla',
            subtitle: isId
                ? 'Kompas kiblat presisi, sensor sujud, jadwal 5 waktu & tasbih'
                : 'Precision Qibla compass, sujud fusion, prayer schedule & tasbih',
            onTap: () {
              unawaited(
                SajadahSmartScreen.show(
                  context,
                  onOpenImamMode: () => unawaited(_openImamSetup()),
                ),
              );
            },
          ),
        _QuickSheetAction(
          icon: Icons.mic_rounded,
          gradient: const [Color(0xFF38BDF8), Color(0xFF0284C7)],
          title: isId ? 'Cari Ayat dengan Suara' : 'Voice Ayah Search',
          subtitle: isId
              ? 'Bacakan potongan ayat untuk menemukan surah & halamannya'
              : 'Recite any snippet to locate its surah & page',
          onTap: () {
            unawaited(_openVoiceSearch());
          },
        ),
        if (!isMiQroOnly) ...[
          _QuickSheetAction(
            icon: Icons.graphic_eq_rounded,
            gradient: const [Color(0xFFEC4899), Color(0xFFBE185D)],
            title: isId
                ? 'Practice Studio (PitchLab Pro)'
                : 'Practice Studio (PitchLab Pro)',
            subtitle: isId
                ? 'DAW Pitch Live, Skor /10, Metronome, Tuner ¼ Nada & 32 Klip Maqam-478'
                : 'Dark DAW Pitch Tracker, /10 Score, Metronome, Tuner & Maqam-478 Clips',
            onTap: () {
              PitchMaqamSheet.show(context);
            },
          ),
          _QuickSheetAction(
            icon: Icons.library_music_rounded,
            gradient: const [Color(0xFF6366F1), Color(0xFF4338CA)],
            title: isId
                ? 'Perpustakaan Maqam & Tuner'
                : 'Maqam Library & Tuner',
            subtitle: isId
                ? 'Notasi 8 Maqam interaktif, contoh Qari Loop A–B & Drill Bidik Nada'
                : 'Interactive 8 Maqamat cards, Qari A–B loops & ±cents drill',
            onTap: () {
              PitchMaqamSheet.show(context);
            },
          ),
        ],
        _QuickSheetAction(
          icon: Icons.download_for_offline_rounded,
          gradient: const [Color(0xFFF59E0B), Color(0xFFD97706)],
          title: isId ? 'Unduh Audio Murottal' : 'Download Murottal Audio',
          subtitle: isId
              ? 'Simpan murottal Al-Husary untuk mode offline'
              : 'Cache Al-Husary audio for offline use',
          onTap: () {
            DialogService.showAudioDownload(context);
          },
        ),
        if (!isMiQroOnly)
          _QuickSheetAction(
            icon: Icons.video_call_rounded,
            gradient: const [Color(0xFFF43F5E), Color(0xFFBE123C)],
            title: isId ? 'Rekam Layar & Live RTMP' : 'Screen Record & Live',
            subtitle: isId
                ? 'Galeri rekaman tilawah & siaran langsung'
                : 'Recordings gallery & live broadcasting',
            onTap: () {
              unawaited(_showRekamLiveQuickSheet(p));
            },
          ),
        _QuickSheetAction(
          icon: Icons.watch_rounded,
          gradient: const [Color(0xFF0EA5E9), Color(0xFF2563EB)],
          title: isId
              ? 'Remote Smartwatch & Bluetooth'
              : 'Smartwatch & BT Remote',
          subtitle: isId
              ? 'Kontrol Next/Prev surat di Player, Mushaf & TV Cast via Aolon GT6 Pro / Jam'
              : 'Control Next/Prev Surah across Player, Mushaf & TV Cast from your watch',
          onTap: () {
            DialogService.showWearableControl(context);
          },
        ),
        _QuickSheetAction(
          icon: Icons.help_outline_rounded,
          gradient: const [Color(0xFF64748B), Color(0xFF334155)],
          title: isId ? 'Panduan Penggunaan' : 'How to Use',
          subtitle: isId
              ? 'Tutorial lengkap semua fitur aplikasi'
              : 'Complete guide to all app features',
          onTap: () {
            DialogService.showAppGuide(context);
          },
        ),
      ],
    );
  }

  Future<void> _showHomeActionSheet({
    required HomePalette p,
    required String title,
    required String subtitle,
    required List<_QuickSheetAction> actions,
    Widget? headerContent,
    Widget Function(BuildContext sheetCtx, VoidCallback dismissSheet)?
        topCardBuilder,
  }) {
    return showAdaptiveModalSheet<void>(
      context: context,
      clipRadius: 26,
      builder: (ctx) {
        final safeBottom = MediaQuery.paddingOf(ctx).bottom;
        final asCentered = DialogTokens.isWideModal(ctx);
        bool dismissed = false;
        void dismissSheet() {
          if (dismissed) return;
          dismissed = true;
          if (Navigator.of(ctx).canPop()) {
            Navigator.of(ctx).pop();
          }
        }

        final bool hasTopCard = topCardBuilder != null;
        return Align(
          alignment: asCentered ? Alignment.center : Alignment.bottomCenter,
          heightFactor: 1.0,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: AppState.instance.layoutMetrics(ctx).sheetMaxWidth,
            ),
            child: Container(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(ctx).height *
                    (hasTopCard ? 0.86 : 0.78),
              ),
              decoration: BoxDecoration(
                color: p.isDark ? const Color(0xFF052419) : Colors.white,
                borderRadius: DialogTokens.modalBorderRadius(ctx, 26),
                border: asCentered
                    ? Border.all(color: p.cardBorderStrong, width: 1.2)
                    : Border(
                        top: BorderSide(color: p.cardBorderStrong, width: 1.2),
                      ),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (!asCentered) ...[
                    const SizedBox(height: 10),
                    Container(
                      width: 40,
                      height: 4,
                      decoration: BoxDecoration(
                        color: p.textMuted.withValues(alpha: 0.45),
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                  ] else
                    const SizedBox(height: 6),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 14, 20, 6),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: TextStyle(
                          color: p.textPrimary,
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        style: TextStyle(
                          color: p.textMuted,
                          fontSize: 12.5,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              if (headerContent != null) headerContent,
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  padding: EdgeInsets.fromLTRB(16, 10, 16, safeBottom + 18),
                  itemCount: actions.length + (hasTopCard ? 1 : 0),
                  separatorBuilder: (_, __) => const SizedBox(height: 9),
                  itemBuilder: (_, idx) {
                    if (hasTopCard && idx == 0) {
                      return topCardBuilder(ctx, dismissSheet);
                    }
                    final a = actions[hasTopCard ? idx - 1 : idx];
                    return HomeTapScale(
                      onTap: () {
                        if (dismissed) return;
                        dismissSheet();
                        a.onTap();
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 13,
                          vertical: 11,
                        ),
                        decoration: BoxDecoration(
                          color: p.tileBg,
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: p.cardBorder),
                        ),
                        child: Row(
                          children: [
                            Home3DIconBadge(
                              icon: a.icon,
                              gradientColors: a.gradient,
                              size: 40,
                              iconSize: 21,
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Flexible(
                                        child: Text(
                                          a.title,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            color: p.textPrimary,
                                            fontSize: 14,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ),
                                      if (a.badge != null) ...[
                                        const SizedBox(width: 6),
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 6,
                                            vertical: 1.5,
                                          ),
                                          decoration: BoxDecoration(
                                            color:
                                                p.gold.withValues(alpha: 0.2),
                                            borderRadius:
                                                BorderRadius.circular(6),
                                            border: Border.all(color: p.gold),
                                          ),
                                          child: Text(
                                            a.badge!,
                                            style: TextStyle(
                                              color: p.gold,
                                              fontSize: 9.5,
                                              fontWeight: FontWeight.w800,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    a.subtitle,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: p.textMuted,
                                      fontSize: 11.5,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 6),
                            Icon(
                              Icons.chevron_right_rounded,
                              color: p.textMuted,
                              size: 20,
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
            ),
          ),
        );
      },
    );
  }

  Future<void> _showEditProfileNameDialog(HomePalette p) async {
    final app = AppState.instance;
    final initialText = app.profileDisplayName.isNotEmpty
        ? app.profileDisplayName
        : app.maglisUserName;
    await showDialog<void>(
      context: context,
      builder: (_) => _EditProfileNameDialog(
        p: p,
        initialText: initialText,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final app = AppState.instance;

    return ListenableBuilder(
      listenable: Listenable.merge([
        app.themeNotifier,
        app.languageNotifier,
        app.homeModeNotifier,
        app.deviceLayoutNotifier,
        app,
        app.lastPositionNotifier,
        app.currentMushafPage,
        app.iqroPositionNotifier,
        QuranStudyService.instance,
        QuranStudyService.instance.bookmarksRevision,
        QuranStudyService.instance.khatamRevision,
        MaglisController.instance,
        MaglisController.instance.connectionHealthNotifier,
        MaglisController.instance.isRejoiningNotifier,
        app.maglisContinuityNotifier,
        QuranAudioService.instance.isPlayingNotifier,
        ScreenRecordingService.instance.isRecordingNotifier,
        SubscriptionService.instance.isPremiumNotifier,
        PrayerScheduleService.instance.cityNotifier,
      ]),
      builder: (context, _) {
        final p = HomePalette.of(app.isDarkMode);
        final bool isHomeVisible = app.isHomeMode;
        final layout = app.layoutMetrics(context);
        final bool isDedicatedFlavorShell =
            AppFlavorConfig.current.isStandalone &&
                AppFlavorConfig.current.flavor != AppFlavor.miqro;
        final bool useSideMenu =
            !isDedicatedFlavorShell && layout.useDesktopOrTvMenu;

        final Widget mainStack = Stack(
          children: [
            Positioned.fill(
              child: Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: layout.isTv ? 20 : 0,
                ),
                child: Center(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: layout.homeContentMaxWidth,
                    ),
                    child: isDedicatedFlavorShell
                        ? _buildStandaloneFlavorHome(p)
                        : IndexedStack(
                            index: _tabIndex,
                            children: [
                              _buildBerandaTab(p, app, layout),
                              HomeBelajarTab(
                                p: p,
                                controller: widget.controller,
                                onOpenIqroJilid: (j) =>
                                    unawaited(_openIqro(jilid: j)),
                                onOpenTajweedMode: () =>
                                    unawaited(_openTajweedMode()),
                                onOpenAutoTalqin: () =>
                                    unawaited(_openAutoTalqin()),
                                onOpenSambungAyat: () =>
                                    unawaited(_openSambungAyat()),
                                onOpenJuzAmma: () => unawaited(
                                  _jumpToSurahAyah(
                                    78,
                                    1,
                                    forceMushafMode: true,
                                  ),
                                ),
                              ),
                              HomeProgressTab(
                                p: p,
                                controller: widget.controller,
                                getSurahName: _getSurahName,
                                onResumeReading: () => unawaited(
                                  _openQuranReading(
                                    mushafMode: app.isMushafMode,
                                  ),
                                ),
                                onOpenIqroJilid: (j) =>
                                    unawaited(_openIqro(jilid: j)),
                                onJumpToVerse: (s, a, {page}) => unawaited(
                                  _jumpToSurahAyah(
                                    s,
                                    a,
                                    forceMushafMode: page != null ? true : null,
                                  ),
                                ),
                              ),
                              HomeProfilTab(
                                p: p,
                                controller: widget.controller,
                                onEditProfileName: () =>
                                    unawaited(_showEditProfileNameDialog(p)),
                              ),
                            ],
                          ),
                  ),
                ),
              ),
            ),

            // Floating Active Session Mini-Bar (Maglis / Murottal / Screen Rec)
            Positioned(
              left: 14,
              right: 14,
              bottom: MediaQuery.paddingOf(context).bottom +
                  (useSideMenu ||
                          (isDedicatedFlavorShell &&
                              AppFlavorConfig.current.flavor !=
                                  AppFlavor.mipray &&
                              AppFlavorConfig.current.flavor !=
                                  AppFlavor.mihafiz)
                      ? 18
                      : 98),
              child: Center(
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: layout.homeContentMaxWidth,
                  ),
                  child: _buildActiveSessionMiniBar(p, app),
                ),
              ),
            ),

            // Bottom Navigation Bar (Full Super-App & Mi-Qro Portrait/Tablet)
            if (!useSideMenu && !isDedicatedFlavorShell)
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: _buildBottomNav(p, app),
              ),

            // Floating Banner Overlay for banners emitted while on Home
            if (isHomeVisible)
              Positioned(
                top: MediaQuery.paddingOf(context).top + 10,
                left: 16,
                right: 16,
                child: ValueListenableBuilder<AppBannerInfo?>(
                  valueListenable: app.bannerNotifier,
                  builder: (context, activeBanner, _) {
                    if (activeBanner == null) return const SizedBox.shrink();
                    final bool isWarn = activeBanner.isWarning;
                    final Color accent = isWarn
                        ? const Color(0xFFF59E0B)
                        : const Color(0xFF10B981);
                    final String msg = app.isArabic
                        ? activeBanner.messageAr
                        : (app.isIndonesian
                            ? (activeBanner.messageId ?? activeBanner.messageEn)
                            : activeBanner.messageEn);
                    return Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 480),
                        child: Material(
                          color: Colors.transparent,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 10,
                            ),
                            decoration: BoxDecoration(
                              color: p.isDark
                                  ? const Color(0xF20D1A16)
                                  : const Color(0xFCFFFFFF),
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(
                                color: accent.withValues(alpha: 0.45),
                                width: 1.2,
                              ),
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withValues(
                                    alpha: p.isDark ? 0.38 : 0.12,
                                  ),
                                  blurRadius: 14,
                                  offset: const Offset(0, 4),
                                ),
                              ],
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  activeBanner.icon,
                                  size: 18,
                                  color: accent,
                                ),
                                const SizedBox(width: 9),
                                Flexible(
                                  child: Text(
                                    msg,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: p.textPrimary,
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
          ],
        );

        return PopScope(
          canPop: !isHomeVisible || _tabIndex == 0,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop && isHomeVisible && _tabIndex != 0) {
              setState(() => _tabIndex = 0);
            }
          },
          child: AnnotatedRegion<SystemUiOverlayStyle>(
            value: p.isDark
                ? SystemUiOverlayStyle.light
                : SystemUiOverlayStyle.dark,
            child: Directionality(
              textDirection:
                  app.isArabic ? TextDirection.rtl : TextDirection.ltr,
              child: Scaffold(
                backgroundColor: p.bgBottom,
                body: HomeAmbientBackground(
                  p: p,
                  child: SafeArea(
                    bottom: false,
                    child: useSideMenu
                        ? Row(
                            children: [
                              _buildDesktopOrTvSideNav(p, app, layout),
                              Expanded(child: mainStack),
                            ],
                          )
                        : mainStack,
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  /// Dedicated standalone home view when compiled as Mi-Qro / Mi-Hafiz /
  /// Mi-Pray / Mi-Studio product flavor.
  Widget _buildStandaloneFlavorHome(HomePalette p) {
    final onSettings = () => DialogService.showSettings(
          context,
          controller: widget.controller,
        );
    switch (AppFlavorConfig.current.flavor) {
      case AppFlavor.miqro:
        return MiQroFlavorHomeView(
          p: p,
          controller: widget.controller,
          getSurahName: _getSurahName,
          onOpenQuranReading: _openQuranReading,
          onJumpToSurahAyah: _jumpToSurahAyah,
          onOpenStudyNavigator: () => _openStudyNavigator(initialTab: 0),
          onOpenMurottal: () => unawaited(_showMurottalQuickSheet(p)),
          onOpenIqro: _openIqro,
          onOpenMaglis: () => unawaited(_openMaglis()),
          onOpenVoiceSearch: () => unawaited(_openVoiceSearch()),
          onOpenSettings: onSettings,
        );
      case AppFlavor.mihafiz:
        return MiHafizFlavorHomeView(
          p: p,
          controller: widget.controller,
          onOpenMushaf: () => unawaited(_openQuranReading(mushafMode: true)),
          onOpenProStudio: ({int initialTabIndex = 0}) => _openHafizStudio(
            initialTabIndex: initialTabIndex,
            palette: p,
          ),
          onOpenMoreHafalanTools: () => unawaited(_showHafalanQuickSheet(p)),
          onOpenSettings: onSettings,
        );
      case AppFlavor.mipray:
        return MiPrayFlavorHomeView(
          p: p,
          onOpenPrayerMode: () => unawaited(_openPrayerMode()),
          onOpenImamSetup: () => unawaited(_openImamSetup()),
          onOpenVoiceSearch: () => unawaited(_openVoiceSearch()),
          onOpenJuzAmma: () => unawaited(_openSurahInPrayerMode(78, 1)),
          onOpenSettings: onSettings,
        );
      case AppFlavor.mistudio:
        return MiStudioFlavorHomeView(
          p: p,
          controller: widget.controller,
          onOpenAiTajweed: () => unawaited(_openTajweedMode()),
          onOpenMushaf: () => unawaited(_openQuranReading(mushafMode: true)),
          onOpenMurottal: () => unawaited(_showMurottalQuickSheet(p)),
          onOpenSettings: onSettings,
        );
      case AppFlavor.full:
        return const SizedBox.shrink();
    }
  }

  /// Tab 0: Beranda — Mirrors the attached reference image with 100% real features.
  Widget _buildBerandaTab(
    HomePalette p,
    AppState app,
    DeviceLayoutMetrics layout,
  ) {
    final bool isId = app.isIndonesian;
    final bool isAr = app.isArabic;
    final bool wideLandscape = layout.useDesktopOrTvMenu;
    final maglis = MaglisController.instance;
    final String resolvedName = app.profileDisplayName.isNotEmpty
        ? app.profileDisplayName
        : app.maglisUserName;
    final String userName = resolvedName.isNotEmpty
        ? resolvedName
        : (isId ? 'Sahabat Al-Quran' : 'Quran Reader');
    final String lastSurahName = _getSurahName(app.lastSurah, isAr);
    final int lastPage = app.currentMushafPage.value.clamp(1, 604);

    return ListView(
      padding: EdgeInsets.fromLTRB(
        wideLandscape ? 24 : 16,
        wideLandscape ? 16 : 10,
        wideLandscape ? 24 : 16,
        wideLandscape ? 42 : 146,
      ),
      physics: const BouncingScrollPhysics(),
      children: [
        // 1. Top Header Bar
        Row(
          children: [
            // Avatar + Greeting + Name
            Expanded(
              child: HomeTapScale(
                onTap: () => setState(() => _tabIndex = 3),
                child: Row(
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [
                            p.emerald.withValues(alpha: 0.35),
                            const Color(0xFF064E3B),
                          ],
                        ),
                        border: Border.all(
                          color: p.emeraldSoft.withValues(alpha: 0.85),
                          width: 1.8,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: p.emerald.withValues(alpha: 0.32),
                            blurRadius: 10,
                          ),
                        ],
                      ),
                      child: Center(
                        child: resolvedName.isNotEmpty
                            ? Text(
                                resolvedName
                                    .substring(
                                      0,
                                      resolvedName.length >= 2
                                          ? 2
                                          : resolvedName.length,
                                    )
                                    .toUpperCase(),
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 15,
                                  fontWeight: FontWeight.w900,
                                ),
                              )
                            : const Icon(
                                Icons.person_rounded,
                                color: Colors.white,
                                size: 24,
                              ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            isAr ? 'السلام عليكم' : "Assalamu'alaikum",
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: p.textSecondary,
                              fontSize: 11.5,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                          Row(
                            children: [
                              Flexible(
                                child: Text(
                                  userName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: p.textPrimary,
                                    fontSize: 15.5,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 2),
                              Icon(
                                Icons.chevron_right_rounded,
                                color: p.textMuted,
                                size: 17,
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),

            const SizedBox(width: 8),

            // 1-Tap Kids Toybox / Pro Mode Switcher (Mushaf + Mi-Hafiz + Kitabah)
            ValueListenableBuilder<bool>(
              valueListenable: app.tahfizKidsModeNotifier,
              builder: (_, isKids, __) {
                return Kids3DButton(
                  key: const ValueKey('home_kids_mode_switch_btn'),
                  palette: isKids ? KidsToyboxTheme.gold : KidsToyboxTheme.sky,
                  borderRadius: 999,
                  depth: 2.5,
                  showSparkle: isKids,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 9,
                    vertical: 5,
                  ),
                  onTap: () {
                    HapticFeedback.selectionClick();
                    if (!isKids) {
                      app.mushafTranslationPinnedNotifier.value = true;
                    }
                    unawaited(KidsModeSwitchSheet.show(context));
                  },
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        isKids ? '🎈' : '🎓',
                        style: const TextStyle(fontSize: 12),
                      ),
                      const SizedBox(width: 3),
                      Text(
                        isKids ? 'Kids' : 'Pro',
                        style: TextStyle(
                          color: isKids
                              ? const Color(0xFF78350F)
                              : Colors.white,
                          fontSize: 11.0,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),

            const SizedBox(width: 6),

            // Mi-Qro TV Cast (Smart TV / Projector Mirror)
            ValueListenableBuilder<bool>(
              valueListenable: TvCastService.instance.isConnectedNotifier,
              builder: (_, castConnected, __) {
                return Tooltip(
                  message: castConnected
                      ? (app.isIndonesian
                          ? 'TV Cast Aktif'
                          : 'TV Cast Active')
                      : 'Mi-Qro TV Cast',
                  child: HomeTapScale(
                    onTap: () => TvCastSheet.show(context),
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                            color: castConnected
                                ? const Color(0xFF10B981)
                                    .withValues(alpha: p.isDark ? 0.22 : 0.14)
                                : p.cardBgElevated,
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: castConnected
                                  ? const Color(0xFF10B981)
                                  : p.cardBorder,
                              width: castConnected ? 1.4 : 1.0,
                            ),
                          ),
                          child: Icon(
                            castConnected
                                ? Icons.cast_connected_rounded
                                : Icons.cast_rounded,
                            color: castConnected
                                ? const Color(0xFF10B981)
                                : (p.isDark ? Colors.white : p.emerald),
                            size: 19,
                          ),
                        ),
                        if (castConnected)
                          Positioned(
                            right: -1,
                            top: -1,
                            child: Container(
                              width: 11,
                              height: 11,
                              decoration: BoxDecoration(
                                color: const Color(0xFF10B981),
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: p.cardBg,
                                  width: 1.8,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                );
              },
            ),

            if (AppFlavorConfig.current.flavor != AppFlavor.miqro) ...[
              const SizedBox(width: 8),

              // Help & Complete App Guide Button
              Tooltip(
                message: isId
                    ? 'Help & Panduan Semua Fitur'
                    : (isAr ? 'المساعدة والدليل الشامل' : 'Help & Complete Guide'),
                child: HomeTapScale(
                  onTap: () => DialogService.showAppGuide(context),
                  child: Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: p.cardBgElevated,
                      shape: BoxShape.circle,
                      border: Border.all(color: p.cardBorder, width: 1.0),
                    ),
                    child: Icon(
                      Icons.help_outline_rounded,
                      color: p.isDark ? Colors.white : p.emerald,
                      size: 21,
                    ),
                  ),
                ),
              ),
            ],

            const SizedBox(width: 8),

            // Glowing Top Right Pill ("TV Mode" on Mi-Qro flavor, "Sholat Mode" on Full)
            HomeTapScale(
              onTap: () {
                if (AppFlavorConfig.current.flavor == AppFlavor.miqro) {
                  unawaited(TvCastSheet.show(context));
                } else {
                  unawaited(_openPrayerMode());
                }
              },
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: p.isDark
                        ? [const Color(0xFF0A3F2B), const Color(0xFF062C1E)]
                        : [const Color(0xFFECFDF5), const Color(0xFFD1FAE5)],
                  ),
                  borderRadius: BorderRadius.circular(22),
                  border: Border.all(
                    color: p.emeraldSoft.withValues(alpha: 0.72),
                    width: 1.2,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: p.emerald.withValues(alpha: p.isDark ? 0.25 : 0.14),
                      blurRadius: 10,
                    ),
                  ],
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      AppFlavorConfig.current.flavor == AppFlavor.miqro
                          ? Icons.tv_rounded
                          : Icons.mosque_rounded,
                      size: 16,
                      color: p.glowLime,
                    ),
                    const SizedBox(width: 5),
                    Text(
                      AppFlavorConfig.current.flavor == AppFlavor.miqro
                          ? 'TV Mode'
                          : (isAr
                              ? 'وضع الصلاة'
                              : (isId ? 'Sholat Mode' : 'Prayer Mode')),
                      style: TextStyle(
                        color: p.textPrimary,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),

        const SizedBox(height: 14),

        // 2. Hero Banner ("Mi-Qro • Quran Digital • Audio • AI")
        HeroMosqueBanner(
          p: p,
          title: 'Mi-Qro',
          subtitle: 'Quran Digital • Audio • AI',
          liveBadgeText: maglis.inSession
              ? (isId
                  ? 'Majelis Aktif • ${maglis.participantCount} Peserta'
                  : 'Live Majlis • ${maglis.participantCount} Peers')
              : null,
          onTap: () => unawaited(_openMaglis()),
          onOpenMushaf: () => unawaited(_openQuranReading(mushafMode: true)),
          onOpenHafalan: AppFlavorConfig.current.flavor == AppFlavor.miqro
              ? () => unawaited(_showMurottalQuickSheet(p))
              : () => unawaited(_openHafizStudio(palette: p)),
          onOpenTerjemahan: () =>
              unawaited(_openQuranReading(mushafMode: false)),
          onOpenVoiceSearch: () => unawaited(_openVoiceSearch()),
          onOpenTajweed: AppFlavorConfig.current.flavor == AppFlavor.miqro
              ? () => unawaited(_openIqro())
              : () => unawaited(_openTajweedMode()),
          onOpenMaqamStudio: AppFlavorConfig.current.flavor == AppFlavor.miqro
              ? () => unawaited(TvCastSheet.show(context))
              : () => PitchMaqamSheet.show(context),
          onOpenSettings: () => DialogService.showSettings(
            context,
            controller: widget.controller,
          ),
        ),

        const SizedBox(height: 12),

        // 3. Quick Resume Strip (Manual Primary Pin "Batas Baca" + Last Opened + Study Shortcuts)
        Builder(
          builder: (context) {
            final study = QuranStudyService.instance;
            final pin = study.primaryPin;
            final bool hasPin = pin != null;
            final int resumeSurah = hasPin ? pin.surah : app.lastSurah;
            final int resumeAyah = hasPin ? pin.ayah : app.lastAyah;
            final int resumePage = hasPin ? pin.page : lastPage;
            final String resumeSurahName = _getSurahName(resumeSurah, isAr);
            final bool showsSeparateLast = hasPin &&
                (pin.surah != app.lastSurah ||
                    pin.ayah != app.lastAyah ||
                    pin.page != lastPage);
            final int currentJuz = QuranJuzCatalog.juzForPage(lastPage);

            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                HomeTapScale(
                  onTap: () {
                    if (hasPin) {
                      unawaited(
                        _jumpToSurahAyah(
                          resumeSurah,
                          resumeAyah,
                          forceMushafMode: app.isMushafMode,
                        ),
                      );
                    } else {
                      unawaited(
                        _openQuranReading(mushafMode: app.isMushafMode),
                      );
                    }
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 13,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: p.cardBg,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: hasPin
                            ? BookmarkCategory.khatam.color
                                .withValues(alpha: 0.55)
                            : p.cardBorder,
                      ),
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 34,
                          height: 34,
                          decoration: BoxDecoration(
                            color: (hasPin
                                    ? BookmarkCategory.khatam.color
                                    : p.emerald)
                                .withValues(alpha: p.isDark ? 0.24 : 0.14),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Icon(
                            hasPin
                                ? Icons.bookmark_rounded
                                : Icons.menu_book_rounded,
                            color: hasPin
                                ? BookmarkCategory.khatam.color
                                : p.glowLime,
                            size: 19,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                hasPin
                                    ? (isId
                                        ? 'Batas Baca Mushaf (Pin Utama)'
                                        : 'Pinned Reading Position')
                                    : (isId
                                        ? 'Terakhir dibuka • Belum ada Batas Baca'
                                        : 'Last opened • Tap pin inside Mushaf'),
                                style: TextStyle(
                                  color: hasPin
                                      ? BookmarkCategory.khatam.color
                                      : p.textMuted,
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              Text(
                                '$resumeSurahName • ${isId ? "Ayat" : "Ayah"} $resumeAyah (${isId ? "Hal." : "P."} $resumePage)',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: p.textPrimary,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              if (hasPin && pin.note.isNotEmpty)
                                Text(
                                  pin.note,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: p.textMuted,
                                    fontSize: 10.5,
                                  ),
                                ),
                              if (showsSeparateLast)
                                GestureDetector(
                                  onTap: () => unawaited(
                                    _openQuranReading(
                                      mushafMode: app.isMushafMode,
                                    ),
                                  ),
                                  child: Text(
                                    isId
                                        ? 'Terakhir diintip: $lastSurahName : ${app.lastAyah} (Hal. $lastPage) →'
                                        : 'Last peeked: $lastSurahName : ${app.lastAyah} (P. $lastPage) →',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: p.emeraldSoft,
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: hasPin
                                ? BookmarkCategory.khatam.color
                                : p.emerald,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            hasPin
                                ? (isId ? 'Lanjut Pin' : 'Resume Pin')
                                : (isId ? 'Lanjut' : 'Resume'),
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      _HomeStudyChip(
                        p: p,
                        icon: Icons.bookmarks_rounded,
                        accent: BookmarkCategory.khatam.color,
                        label: isId
                            ? 'Penanda (${study.bookmarks.length})'
                            : 'Pins (${study.bookmarks.length})',
                        onTap: () => _openStudyNavigator(initialTab: 3),
                      ),
                      const SizedBox(width: 7),
                      _HomeStudyChip(
                        p: p,
                        icon: Icons.grid_view_rounded,
                        accent: p.emeraldSoft,
                        label: 'Juz $currentJuz / 30',
                        onTap: () => _openStudyNavigator(initialTab: 1),
                      ),
                      const SizedBox(width: 7),
                      _HomeStudyChip(
                        p: p,
                        icon: Icons.auto_graph_rounded,
                        accent: const Color(0xFF38BDF8),
                        label: isId
                            ? 'Khatam ${(study.khatamRatio * 100).round()}%'
                            : 'Khatam ${(study.khatamRatio * 100).round()}%',
                        onTap: () => DialogService.showKhatamProgress(
                          context,
                          onOpenJuz: (s, a, page) => unawaited(
                            _jumpToSurahAyah(s, a, forceMushafMode: true),
                          ),
                        ),
                      ),
                      const SizedBox(width: 7),
                      _HomeStudyChip(
                        p: p,
                        icon: Icons.translate_rounded,
                        accent: const Color(0xFF818CF8),
                        label: isId ? 'Cari Arti' : 'Search Text',
                        onTap: () => DialogService.showTranslationSearch(
                          context,
                          onSelectVerse: (s, a) =>
                              unawaited(_jumpToSurahAyah(s, a)),
                        ),
                      ),
                      const SizedBox(width: 7),
                      _HomeStudyChip(
                        p: p,
                        icon: Icons.sync_rounded,
                        accent: const Color(0xFF34D399),
                        label: isId ? 'Sync QR' : 'Sync',
                        onTap: () => DialogService.showStudySync(context),
                      ),
                      if (AppFlavorConfig.current.flavor != AppFlavor.miqro) ...[
                        const SizedBox(width: 7),
                        _HomeStudyChip(
                          p: p,
                          icon: Icons.headset_mic_rounded,
                          accent: const Color(0xFF10B981),
                          label: 'AI Voice Guide',
                          onTap: () =>
                              unawaited(VoiceAyatGuideScreen.show(context)),
                        ),
                        const SizedBox(width: 7),
                        _HomeStudyChip(
                          p: p,
                          icon: Icons.movie_creation_rounded,
                          accent: const Color(0xFFF59E0B),
                          label: 'Video 9:16',
                          onTap: () =>
                              unawaited(MurottalVideoStudioScreen.show(context)),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            );
          },
        ),

        SizedBox(height: wideLandscape ? 14 : 7),

        // 4. Main "Al-Quran" Card with Feature Grid
        HomeGlowCard(
          p: p,
          padding: EdgeInsets.all(wideLandscape ? 15 : 10),
          radius: wideLandscape ? 24 : 18,
          child: Column(
            children: [
              // Card Header (tap to open Mushaf)
              HomeTapScale(
                onTap: () => unawaited(_openQuranReading(mushafMode: true)),
                child: Row(
                  children: [
                    QuranRehalEmblem(size: wideLandscape ? 62 : 38),
                    SizedBox(width: wideLandscape ? 14 : 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            isAr ? 'القرآن الكريم' : 'Al-Quran',
                            style: TextStyle(
                              color: p.textPrimary,
                              fontSize: wideLandscape ? 21 : 17,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.2,
                            ),
                          ),
                          if (wideLandscape) ...[
                            const SizedBox(height: 3),
                            Text(
                              isAr
                                  ? 'اقرأ واستمع وتدبّر كتاب الله الكريم'
                                  : (isId
                                      ? 'Baca, dengar dan pahami kitab suci Al-Quran'
                                      : 'Read, listen & master the Noble Quran'),
                              style: TextStyle(
                                color: p.textSecondary,
                                fontSize: 12.5,
                                height: 1.3,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    HomeArrowCircle(p: p, size: wideLandscape ? 34 : 28),
                  ],
                ),
              ),

              SizedBox(height: wideLandscape ? 14 : 8),

              // Feature Grid (8 cols in PC/TV Landscape, 4x2 compact on Portrait/Mobile)
              GridView.count(
                crossAxisCount: wideLandscape ? 8 : 4,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                crossAxisSpacing: wideLandscape ? 8 : 6,
                mainAxisSpacing: wideLandscape ? 8 : 6,
                childAspectRatio: wideLandscape ? 0.98 : 0.94,
                children: AppFlavorConfig.current.flavor == AppFlavor.miqro
                    ? [
                        _AlQuranGridTile(
                          p: p,
                          icon: Icons.headphones_rounded,
                          gradient: const [Color(0xFF60A5FA), Color(0xFF2563EB)],
                          label: 'Murottal',
                          onTap: () => unawaited(_showMurottalQuickSheet(p)),
                        ),
                        _AlQuranGridTile(
                          p: p,
                          icon: Icons.menu_book_rounded,
                          gradient: const [Color(0xFFFBBF24), Color(0xFFD97706)],
                          label: isId ? 'Terjemah' : 'Translate',
                          onTap: () =>
                              unawaited(_openQuranReading(mushafMode: false)),
                        ),
                        _AlQuranGridTile(
                          p: p,
                          icon: Icons.school_rounded,
                          gradient: const [Color(0xFF22C55E), Color(0xFF047857)],
                          label: 'Iqro 1–6',
                          onTap: () => unawaited(_openIqro()),
                        ),
                        _AlQuranGridTile(
                          p: p,
                          icon: Icons.groups_rounded,
                          gradient: const [Color(0xFF34D399), Color(0xFF0284C7)],
                          label: isId ? 'Ngaji\nBareng' : 'Live\nMajlis',
                          onTap: () => unawaited(_openMaglis()),
                        ),
                        _AlQuranGridTile(
                          p: p,
                          icon: Icons.tv_rounded,
                          gradient: const [Color(0xFF8B5CF6), Color(0xFF4F46E5)],
                          label: 'TV Mode',
                          onTap: () => unawaited(TvCastSheet.show(context)),
                        ),
                        _AlQuranGridTile(
                          p: p,
                          icon: Icons.draw_rounded,
                          gradient: const [Color(0xFFF472B6), Color(0xFFDB2777)],
                          label: 'Kitabah',
                          onTap: () => unawaited(
                            KitabahCanvasScreen.show(
                              context,
                              controller: widget.controller,
                            ),
                          ),
                        ),
                        _AlQuranGridTile(
                          p: p,
                          icon: Icons.auto_awesome_rounded,
                          gradient: const [Color(0xFF10B981), Color(0xFF0EA5E9)],
                          label: 'Chat AI',
                          onTap: () => unawaited(
                            QuranTafsirChatSheet.show(
                              context,
                              contextSurah: app.lastSurah,
                              contextAyah: app.lastAyah,
                              onJumpToAyah: (s, a) => unawaited(
                                _jumpToSurahAyah(s, a, forceMushafMode: true),
                              ),
                            ),
                          ),
                        ),
                        _AlQuranGridTile(
                          p: p,
                          icon: Icons.settings_rounded,
                          gradient: const [Color(0xFF94A3B8), Color(0xFF475569)],
                          label: isId ? 'Setting' : 'Settings',
                          onTap: () => DialogService.showSettings(
                            context,
                            controller: widget.controller,
                          ),
                        ),
                      ]
                    : [
                        _AlQuranGridTile(
                          p: p,
                          icon: Icons.headphones_rounded,
                          gradient: const [Color(0xFF60A5FA), Color(0xFF2563EB)],
                          label: 'Murottal',
                          onTap: () => unawaited(_showMurottalQuickSheet(p)),
                        ),
                        _AlQuranGridTile(
                          p: p,
                          icon: Icons.menu_book_rounded,
                          gradient: const [Color(0xFFFBBF24), Color(0xFFD97706)],
                          label: isId ? 'Terjemah' : 'Translate',
                          onTap: () =>
                              unawaited(_openQuranReading(mushafMode: false)),
                        ),
                        _AlQuranGridTile(
                          p: p,
                          icon: Icons.star_rounded,
                          gradient: const [Color(0xFFFDE047), Color(0xFFEAB308)],
                          label: 'Hafalan',
                          onTap: () => unawaited(_openHafizStudio(palette: p)),
                        ),
                        _AlQuranGridTile(
                          p: p,
                          icon: Icons.mosque_rounded,
                          gradient: const [Color(0xFF4ADE80), Color(0xFF15803D)],
                          label: 'Imam',
                          onTap: () => unawaited(_openImamSetup()),
                        ),
                        _AlQuranGridTile(
                          p: p,
                          icon: Icons.headset_mic_rounded,
                          gradient: const [Color(0xFF10B981), Color(0xFF0EA5E9)],
                          label: 'Voice\nGuide',
                          onTap: () =>
                              unawaited(VoiceAyatGuideScreen.show(context)),
                        ),
                        _AlQuranGridTile(
                          p: p,
                          icon: Icons.auto_stories_rounded,
                          gradient: const [Color(0xFF38BDF8), Color(0xFF0369A1)],
                          label: isId ? 'Tajwid &\nTafsir' : 'Tajweed &\nTafsir',
                          onTap: () => unawaited(_showTajwidTafsirQuickSheet(p)),
                        ),
                        _AlQuranGridTile(
                          p: p,
                          icon: Icons.groups_rounded,
                          gradient: const [Color(0xFF34D399), Color(0xFF0284C7)],
                          label: isId ? 'Ngaji\nBersama' : 'Live\nMajlis',
                          onTap: () => unawaited(_openMaglis()),
                        ),
                        _AlQuranGridTile(
                          p: p,
                          icon: Icons.movie_creation_rounded,
                          gradient: const [Color(0xFFEC4899), Color(0xFFF59E0B)],
                          label: 'Video\n9:16',
                          onTap: () =>
                              unawaited(MurottalVideoStudioScreen.show(context)),
                        ),
                      ],
              ),
            ],
          ),
        ),

        if (AppFlavorConfig.current.flavor != AppFlavor.miqro) ...[
          SizedBox(height: wideLandscape ? 12 : 7),

          // 5 & 6. Iqro & Juz 'Amma (Full Super-App)
          if (wideLandscape)
            Row(
              children: [
                Expanded(child: _buildIqroHeroCard(p, app, isId)),
                const SizedBox(width: 12),
                Expanded(child: _buildJuzAmmaHeroCard(p, isId)),
              ],
            )
          else
            Row(
              children: [
                Expanded(
                  child: _compactHomeCard(
                    p: p,
                    icon: Icons.menu_book_rounded,
                    gradient: const [Color(0xFF22C55E), Color(0xFF065F46)],
                    title: 'Iqro',
                    subtitle: isId
                        ? 'Jilid ${app.iqroJilid} • Hal ${app.iqroPage}'
                        : 'Vol. ${app.iqroJilid} • P.${app.iqroPage}',
                    onTap: () => unawaited(_openIqro()),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _compactHomeCard(
                    p: p,
                    icon: Icons.auto_stories_rounded,
                    gradient: const [Color(0xFF10B981), Color(0xFF047857)],
                    title: "Juz 'Amma",
                    subtitle: isId ? 'Juz 30 • Hafalan' : 'Juz 30 • Review',
                    onTap: () => unawaited(
                      _jumpToSurahAyah(78, 1, forceMushafMode: true),
                    ),
                  ),
                ),
              ],
            ),

          SizedBox(height: wideLandscape ? 11 : 7),
          if (wideLandscape)
            Row(
              children: [
                Expanded(child: _buildSajadahSmartHeroCard(p, isId)),
                const SizedBox(width: 12),
                Expanded(child: _buildSholatTutorHeroCard(p, isId)),
              ],
            )
          else
            Row(
              children: [
                Expanded(
                  child: _compactHomeCard(
                    p: p,
                    icon: Icons.explore_rounded,
                    gradient: const [Color(0xFF0EA5E9), Color(0xFF0369A1)],
                    title: 'Sajadah Smart',
                    subtitle: isId ? 'Kiblat + AI' : 'Qibla + AI',
                    onTap: () => unawaited(
                      SajadahSmartScreen.show(
                        context,
                        onOpenImamMode: () => unawaited(_openImamSetup()),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _compactHomeCard(
                    p: p,
                    icon: Icons.accessibility_new_rounded,
                    gradient: const [Color(0xFF16A34A), Color(0xFF15803D)],
                    title: isId ? 'Panduan Sholat' : 'Prayer Guide',
                    subtitle: isId ? 'Otonom 5 Waktu' : '5 Daily Prayers',
                    onTap: () => unawaited(SholatTutorScreen.show(context)),
                  ),
                ),
              ],
            ),

          SizedBox(height: wideLandscape ? 12 : 8),
          MiPrayAdhanClockPreviewBanner(
            compact: !wideLandscape,
            onOpenPrayerMode: () => unawaited(_openPrayerMode()),
            onOpenImamSetup: () => unawaited(_openImamSetup()),
          ),

          SizedBox(height: wideLandscape ? 16 : 8),

          // 7. "Fitur Lainnya" Section (Full Super-App only)
          Row(
            children: [
              Icon(Icons.star_rounded, color: p.gold, size: 19),
              const SizedBox(width: 6),
              Text(
                isAr
                    ? 'ميزات أخرى'
                    : (isId ? 'Fitur Lainnya' : 'More Features'),
                style: TextStyle(
                  color: p.textPrimary,
                  fontSize: 15.5,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const Spacer(),
              GestureDetector(
                onTap: () => unawaited(_showAllFeaturesSheet(p)),
                child: Row(
                  children: [
                    Text(
                      isId ? 'Lihat Semua' : 'See All',
                      style: TextStyle(
                        color: p.textSecondary,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(width: 2),
                    Icon(
                      Icons.chevron_right_rounded,
                      color: p.textSecondary,
                      size: 16,
                    ),
                  ],
                ),
              ),
            ],
          ),

          const SizedBox(height: 10),

          // Compact Quick Tools Row
          Row(
            children: [
              Expanded(
                child: _MiniToolTile(
                  p: p,
                  icon: Icons.graphic_eq_rounded,
                  gradient: const [Color(0xFFFBBF24), Color(0xFFD97706)],
                  label: 'Practice\nStudio',
                  onTap: () => PitchMaqamSheet.show(context),
                ),
              ),
              const SizedBox(width: 5),
              Expanded(
                child: _MiniToolTile(
                  p: p,
                  icon: Icons.mic_rounded,
                  gradient: const [Color(0xFF38BDF8), Color(0xFF0284C7)],
                  label: isId ? 'Cari\nSuara' : 'Voice\nSearch',
                  onTap: () => unawaited(_openVoiceSearch()),
                ),
              ),
              const SizedBox(width: 5),
              Expanded(
                child: _MiniToolTile(
                  p: p,
                  icon: Icons.videocam_rounded,
                  gradient: const [Color(0xFFF43F5E), Color(0xFFBE123C)],
                  label: isId ? 'Rekam /\nLive' : 'Record /\nLive',
                  onTap: () => unawaited(_showRekamLiveQuickSheet(p)),
                ),
              ),
              const SizedBox(width: 5),
              Expanded(
                child: _MiniToolTile(
                  p: p,
                  icon: Icons.settings_rounded,
                  gradient: const [Color(0xFF94A3B8), Color(0xFF475569)],
                  label: isId ? 'Setting' : 'Settings',
                  onTap: () => DialogService.showSettings(
                    context,
                    controller: widget.controller,
                  ),
                ),
              ),
              const SizedBox(width: 5),
              Expanded(
                child: _MiniToolTile(
                  p: p,
                  icon: Icons.help_outline_rounded,
                  gradient: const [Color(0xFF14B8A6), Color(0xFF0F766E)],
                  label: isId
                      ? 'Help &\nPanduan'
                      : (isAr ? 'مساعدة\nودليل' : 'Help &\nGuide'),
                  onTap: () => DialogService.showAppGuide(context),
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }

  /// Floating Mini-Bar when Maglis, Murottal, or Screen Recording is running.
  Widget _buildActiveSessionMiniBar(HomePalette p, AppState app) {
    final maglis = MaglisController.instance;
    final audio = QuranAudioService.instance;
    final sr = ScreenRecordingService.instance;
    final isId = app.isIndonesian;

    final bool inMaglis = maglis.inSession;
    final bool isPlayingAudio = audio.isPlayingNotifier.value;
    final bool isRecordingScreen = sr.isRecordingNotifier.value;
    final MaglisContinuityInfo? continuity =
        !inMaglis ? app.maglisContinuity : null;
    final bool hasContinuity = continuity != null && !continuity.isExpired;

    if (!inMaglis &&
        !hasContinuity &&
        !isPlayingAudio &&
        !isRecordingScreen) {
      return const SizedBox.shrink();
    }

    final bool showContinuityRejoin =
        !inMaglis && !isRecordingScreen && !isPlayingAudio && hasContinuity;
    final bool isRejoining = maglis.isRejoiningNotifier.value;

    final String title;
    final IconData icon;
    final Color accent;
    if (inMaglis) {
      final health = maglis.connectionHealth;
      final int rtt = maglis.bestRttMs;
      final bool isReconn = health == MaglisConnectionHealth.reconnecting ||
          health == MaglisConnectionHealth.connecting;
      if (isReconn) {
        title = isId
            ? 'Menyambung Ulang • ${maglis.roomCode}'
            : 'Reconnecting • ${maglis.roomCode}';
        icon = Icons.sync_rounded;
        accent = const Color(0xFFF59E0B);
      } else {
        final String countSuffix =
            maglis.participantCount > 1 ? ' (${maglis.participantCount})' : '';
        final String rttSuffix =
            (health == MaglisConnectionHealth.connected && rtt > 0)
                ? ' • ${rtt}ms'
                : '';
        title = isId
            ? 'Majelis Aktif$countSuffix • ${maglis.roomCode}$rttSuffix'
            : 'Majlis Active$countSuffix • ${maglis.roomCode}$rttSuffix';
        icon = Icons.groups_rounded;
        accent = const Color(0xFF4ADE80);
      }
    } else if (isRecordingScreen) {
      title = isId ? 'Rekam Layar Sedang Berjalan' : 'Screen Recording Active';
      icon = Icons.fiber_manual_record_rounded;
      accent = const Color(0xFFF43F5E);
    } else if (isPlayingAudio) {
      title = isId
          ? 'Murottal Diputar • ${_getSurahName(app.lastSurah, app.isArabic)}:${app.lastAyah}'
          : 'Playing • ${_getSurahName(app.lastSurah, app.isArabic)}:${app.lastAyah}';
      icon = Icons.graphic_eq_rounded;
      accent = const Color(0xFF38BDF8);
    } else {
      title = continuity!.isHost
          ? (isId
              ? 'Majlis ${continuity.roomCode} • Ketuk Buka Lagi'
              : 'Majlis ${continuity.roomCode} • Tap Reopen')
          : (isId
              ? 'Majlis ${continuity.roomCode} • Ketuk Gabung Lagi'
              : 'Majlis ${continuity.roomCode} • Tap Rejoin');
      icon = Icons.wifi_calling_3_rounded;
      accent = const Color(0xFF10B981);
    }

    return HomeTapScale(
      onTap: () {
        if (showContinuityRejoin) {
          if (!isRejoining) {
            unawaited(_handleContinuityRejoin(app));
          }
          return;
        }
        app.setHomeMode(false);
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 9),
        decoration: BoxDecoration(
          color: p.isDark ? const Color(0xF0073322) : const Color(0xF5FFFFFF),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: accent.withValues(alpha: 0.72),
            width: 1.2,
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: p.isDark ? 0.42 : 0.14),
              blurRadius: 14,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Row(
          children: [
            Icon(icon, color: accent, size: 18),
            const SizedBox(width: 9),
            Expanded(
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: p.textPrimary,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            if (isPlayingAudio && !inMaglis)
              GestureDetector(
                onTap: () => audio.pause(),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: Icon(
                    Icons.pause_circle_filled_rounded,
                    color: accent,
                    size: 24,
                  ),
                ),
              ),
            if (showContinuityRejoin && !isRejoining)
              GestureDetector(
                onTap: () => unawaited(app.clearMaglisContinuity()),
                child: Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: Icon(
                    Icons.close_rounded,
                    color: p.textSecondary,
                    size: 18,
                  ),
                ),
              ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
              decoration: BoxDecoration(
                color: accent.withValues(alpha: 0.20),
                borderRadius: BorderRadius.circular(10),
              ),
              child: showContinuityRejoin && isRejoining
                  ? SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        valueColor: AlwaysStoppedAnimation<Color>(accent),
                      ),
                    )
                  : Text(
                      showContinuityRejoin
                          ? (continuity.isHost
                              ? (isId ? 'Buka Lagi' : 'Reopen')
                              : (isId ? 'Gabung' : 'Rejoin'))
                          : (isId ? 'Buka' : 'Open'),
                      style: TextStyle(
                        color: accent,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _handleContinuityRejoin(AppState app) async {
    final result = await MaglisController.instance.rejoinSavedSessionWithBanner();
    if (!mounted) return;
    if (result == MaglisJoinResult.success) {
      app.setHomeMode(false);
    }
  }

  Widget _compactHomeCard({
    required HomePalette p,
    required IconData icon,
    required List<Color> gradient,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) {
    return HomeTapScale(
      onTap: onTap,
      child: HomeGlowCard(
        p: p,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        radius: 16,
        highlightBorder: true,
        child: Row(
          children: [
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: gradient,
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                borderRadius: BorderRadius.circular(10),
              ),
              alignment: Alignment.center,
              child: Icon(icon, color: Colors.white, size: 18),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: p.textPrimary,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: p.textSecondary,
                      fontSize: 10,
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

  Widget _buildIqroHeroCard(HomePalette p, AppState app, bool isId) {
    return HomeTapScale(
      onTap: () => unawaited(_openIqro()),
      child: HomeGlowCard(
        p: p,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        radius: 22,
        highlightBorder: true,
        child: Row(
          children: [
            const Home3DBookBadge(
              labelTop: 'IQRO',
              coverColors: [Color(0xFF22C55E), Color(0xFF065F46)],
              glowColor: Color(0xFF4ADE80),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Iqro',
                    style: TextStyle(
                      color: p.textPrimary,
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    isId
                        ? 'Belajar Iqro 1–6 • Lanjut Jilid ${app.iqroJilid} Hal. ${app.iqroPage}'
                        : "Learn Iqro 1–6 • Vol. ${app.iqroJilid} Page ${app.iqroPage}",
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: p.textSecondary,
                      fontSize: 12,
                      height: 1.25,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            HomeArrowCircle(p: p, size: 34),
          ],
        ),
      ),
    );
  }

  Widget _buildJuzAmmaHeroCard(HomePalette p, bool isId) {
    return HomeTapScale(
      onTap: () => unawaited(
        _jumpToSurahAyah(78, 1, forceMushafMode: true),
      ),
      child: HomeGlowCard(
        p: p,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        radius: 22,
        highlightBorder: true,
        child: Row(
          children: [
            const Home3DBookBadge(
              labelTop: 'Juz',
              labelBottom: "'Amma",
              coverColors: [Color(0xFF10B981), Color(0xFF064E3B)],
              glowColor: Color(0xFF84CC16),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    "Juz 'Amma",
                    style: TextStyle(
                      color: p.textPrimary,
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    isId
                        ? "Belajar & hafalan Juz 30 (An-Naba' – An-Nas)"
                        : "Read & memorize Juz 30 (An-Naba' – An-Nas)",
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: p.textSecondary,
                      fontSize: 12,
                      height: 1.25,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            HomeArrowCircle(p: p, size: 34),
          ],
        ),
      ),
    );
  }

  Widget _buildSajadahSmartHeroCard(HomePalette p, bool isId) {
    final scheduleSvc = PrayerScheduleService.instance;
    final city = scheduleSvc.cityNotifier.value;
    final snap = scheduleSvc.computeSchedule(city: city);
    final double qiblaDeg = QiblaMath.bearingDeg(city.latitude, city.longitude);
    final String cardinal = QiblaMath.cardinalShort(qiblaDeg, isId: isId);
    final String nextLabel = snap.nextSlot.label(isId: isId);
    final String nextHm = PrayerScheduleSnapshot.formatHm(snap.nextSlotTime);

    return HomeTapScale(
      key: const ValueKey('home_sajadah_smart_card'),
      onTap: () => unawaited(
        SajadahSmartScreen.show(
          context,
          onOpenImamMode: () => unawaited(_openImamSetup()),
        ),
      ),
      child: HomeGlowCard(
        p: p,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        radius: 22,
        child: Row(
          children: [
            Container(
              width: 54,
              height: 54,
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [Color(0xFF0F766E), Color(0xFF064E3B)],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: const Color(0xFFF59E0B).withValues(alpha: 0.55),
                  width: 1.2,
                ),
                boxShadow: [
                  BoxShadow(
                    color: const Color(0xFF10B981).withValues(alpha: 0.28),
                    blurRadius: 10,
                  ),
                ],
              ),
              alignment: Alignment.center,
              child: const Icon(
                Icons.explore_rounded,
                color: Color(0xFFFDE047),
                size: 30,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          isId ? 'Sajadah Smart' : 'Smart Sajadah',
                          style: TextStyle(
                            color: p.textPrimary,
                            fontSize: 16.5,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 7, vertical: 2),
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            colors: [
                              const Color(0xFF10B981).withValues(alpha: 0.22),
                              const Color(0xFFF59E0B).withValues(alpha: 0.22),
                            ],
                          ),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: const Text(
                          'KIBLAT + AI',
                          style: TextStyle(
                            color: Color(0xFF10B981),
                            fontSize: 9.5,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    isId
                        ? 'Kiblat ${qiblaDeg.round()}° $cardinal (${city.name}) • $nextLabel $nextHm • Kompas & Sujud'
                        : 'Qibla ${qiblaDeg.round()}° $cardinal (${city.name}) • $nextLabel $nextHm • Compass & Sujud',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: p.textSecondary,
                      fontSize: 12,
                      height: 1.25,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            HomeArrowCircle(p: p, size: 34),
          ],
        ),
      ),
    );
  }

  Widget _buildSholatTutorHeroCard(HomePalette p, bool isId) {
    return HomeTapScale(
      onTap: () => unawaited(SholatTutorScreen.show(context)),
      child: HomeGlowCard(
        p: p,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        radius: 22,
        child: Row(
          children: [
            Container(
              width: 54,
              height: 54,
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [Color(0xFF10B981), Color(0xFF065F46)],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                borderRadius: BorderRadius.circular(16),
                boxShadow: [
                  BoxShadow(
                    color: const Color(0xFF10B981).withValues(alpha: 0.30),
                    blurRadius: 10,
                  ),
                ],
              ),
              alignment: Alignment.center,
              child: const PrayerPostureAvatar(
                posture: SholatPosture.ruku,
                size: 42,
                accentColor: Color(0xFFFDE68A),
                figureColor: Colors.white,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          isId
                              ? 'Panduan Sholat Otonom'
                              : 'Autonomous Sholat Tutor',
                          style: TextStyle(
                            color: p.textPrimary,
                            fontSize: 16.5,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 7, vertical: 2),
                        decoration: BoxDecoration(
                          color: const Color(0xFFD4AF37).withValues(alpha: 0.2),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          '5 WAKTU',
                          style: const TextStyle(
                            color: Color(0xFFD4AF37),
                            fontSize: 9.5,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    isId
                        ? 'Putar otomatis animasi gerakan Niat – Salam, suara Qori, Latin & arti'
                        : 'Auto-play prayer postures, Qori recitation, Latin & translation',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: p.textSecondary,
                      fontSize: 12,
                      height: 1.25,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            HomeArrowCircle(p: p, size: 34),
          ],
        ),
      ),
    );
  }

  List<({IconData icon, String label})> _navTabItems(AppState app) {
    final isId = app.isIndonesian;
    final isAr = app.isArabic;
    return [
      (
        icon: Icons.home_rounded,
        label: isAr ? 'الرئيسية' : (isId ? 'Beranda' : 'Home'),
      ),
      (
        icon: Icons.menu_book_rounded,
        label: isAr ? 'تعلّم' : (isId ? 'Belajar' : 'Learn'),
      ),
      (
        icon: Icons.bar_chart_rounded,
        label: isAr ? 'التقدّم' : (isId ? 'Progress' : 'Progress'),
      ),
      (
        icon: Icons.person_rounded,
        label: isAr ? 'حسابي' : (isId ? 'Profil' : 'Profile'),
      ),
    ];
  }

  /// Adaptive PC (compact/wide sidebar) or Smart TV (10-foot D-Pad focusable rail) navigation.
  Widget _buildDesktopOrTvSideNav(
    HomePalette p,
    AppState app,
    DeviceLayoutMetrics layout,
  ) {
    final isId = app.isIndonesian;
    final isAr = app.isArabic;
    final bool isTv = layout.isTv;
    final bool expanded = isTv || layout.viewportSize.width >= 1100;
    final double width = isTv ? 248.0 : (expanded ? 222.0 : 84.0);
    final items = _navTabItems(app);

    Widget buildTile({
      required IconData icon,
      required String label,
      required bool selected,
      required VoidCallback onTap,
      Color? accentColor,
    }) {
      return AppFocusableAction(
        borderRadius: isTv ? 18.0 : 14.0,
        focusColor: const Color(0xFFFBBF24),
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: EdgeInsets.symmetric(
            horizontal: expanded ? (isTv ? 16 : 14) : 0,
            vertical: isTv ? 13 : 10,
          ),
          decoration: BoxDecoration(
            gradient: selected
                ? LinearGradient(
                    colors: p.isDark
                        ? const [Color(0xFF10B981), Color(0xFF047857)]
                        : const [Color(0xFF34D399), Color(0xFF059669)],
                  )
                : null,
            color: selected
                ? null
                : (accentColor != null
                    ? accentColor.withValues(alpha: p.isDark ? 0.14 : 0.08)
                    : Colors.transparent),
            borderRadius: BorderRadius.circular(isTv ? 18.0 : 14.0),
            border: Border.all(
              color: selected
                  ? const Color(0xFFD9F99D).withValues(alpha: 0.72)
                  : (accentColor != null
                      ? accentColor.withValues(alpha: 0.32)
                      : Colors.transparent),
            ),
          ),
          child: expanded
              ? Row(
                  children: [
                    Icon(
                      icon,
                      size: isTv ? 24 : 20,
                      color: selected
                          ? Colors.white
                          : (accentColor ?? p.textSecondary),
                    ),
                    SizedBox(width: isTv ? 14 : 12),
                    Expanded(
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: selected ? Colors.white : p.textPrimary,
                          fontSize: isTv ? 15 : 13.5,
                          fontWeight:
                              selected ? FontWeight.w800 : FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                )
              : Tooltip(
                  message: label,
                  child: Center(
                    child: Icon(
                      icon,
                      size: 22,
                      color: selected
                          ? Colors.white
                          : (accentColor ?? p.textMuted),
                    ),
                  ),
                ),
        ),
      );
    }

    return Container(
      width: width,
      padding: EdgeInsets.fromLTRB(
        isTv ? 20 : 12,
        isTv ? 24 : 16,
        isTv ? 16 : 12,
        isTv ? 24 : 16,
      ),
      decoration: BoxDecoration(
        color: p.navBg,
        border: BorderDirectional(
          end: BorderSide(color: p.cardBorder, width: 1.0),
        ),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          return SingleChildScrollView(
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: constraints.maxHeight),
              child: IntrinsicHeight(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      mainAxisAlignment: expanded
                          ? MainAxisAlignment.start
                          : MainAxisAlignment.center,
                      children: [
                        const QuranRehalEmblem(size: 38),
                        if (expanded) ...[
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Mi-Qro',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: p.textPrimary,
                                    fontSize: isTv ? 18 : 16,
                                    fontWeight: FontWeight.w900,
                                  ),
                                ),
                                Text(
                                  isTv ? 'Smart TV Edition' : 'Desktop & Web',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: p.emeraldSoft,
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
                    SizedBox(height: isTv ? 22 : 18),
                    for (int i = 0; i < items.length; i++) ...[
                      if (i > 0) SizedBox(height: isTv ? 8 : 5),
                      buildTile(
                        icon: items[i].icon,
                        label: items[i].label,
                        selected: _tabIndex == i,
                        onTap: () {
                          if (_tabIndex != i) {
                            HapticFeedback.selectionClick();
                            setState(() => _tabIndex = i);
                          }
                        },
                      ),
                    ],
                    const Spacer(),
                    Divider(color: p.navDivider, height: 22),
                    buildTile(
                      icon: Icons.auto_stories_rounded,
                      label: isAr
                          ? 'المصحف (صفحتين)'
                          : (isId ? 'Mushaf 2 Hal.' : '2-Page Mushaf'),
                      selected: false,
                      accentColor: p.emeraldSoft,
                      onTap: () => unawaited(_openQuranReading(mushafMode: true)),
                    ),
                    SizedBox(height: isTv ? 8 : 5),
                    buildTile(
                      icon: AppFlavorConfig.current.flavor == AppFlavor.miqro
                          ? Icons.tv_rounded
                          : Icons.mosque_rounded,
                      label: AppFlavorConfig.current.flavor == AppFlavor.miqro
                          ? 'TV Mode & Cast'
                          : (isAr
                              ? 'وضع الصلاة'
                              : (isId ? 'Mode Sholat' : 'Prayer Mode')),
                      selected: false,
                      accentColor: p.gold,
                      onTap: () {
                        if (AppFlavorConfig.current.flavor == AppFlavor.miqro) {
                          unawaited(TvCastSheet.show(context));
                        } else {
                          unawaited(_openPrayerMode());
                        }
                      },
                    ),
                    SizedBox(height: isTv ? 8 : 5),
                    if (isTv) ...[
                      buildTile(
                        icon: Icons.settings_voice_rounded,
                        label: isAr
                            ? 'صوت الريموت'
                            : (isId ? 'Suara Remote' : 'Remote Voice'),
                        selected: false,
                        accentColor: p.emeraldSoft,
                        onTap: () => DialogService.showTvRemoteVoice(context),
                      ),
                      const SizedBox(height: 8),
                    ],
                    buildTile(
                      icon: Icons.help_outline_rounded,
                      label: isAr
                          ? 'المساعدة والدليل'
                          : (isId ? 'Help & Panduan' : 'Help & Guide'),
                      selected: false,
                      accentColor: const Color(0xFF14B8A6),
                      onTap: () => DialogService.showAppGuide(context),
                    ),
                    SizedBox(height: isTv ? 8 : 5),
                    buildTile(
                      icon: Icons.settings_rounded,
                      label: isAr
                          ? 'الإعدادات'
                          : (isId ? 'Pengaturan' : 'Settings'),
                      selected: false,
                      onTap: () => DialogService.showSettings(
                        context,
                        controller: widget.controller,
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
  }

  /// Floating rounded-pill Bottom Navigation Bar with protruding shiny orange
  /// center Mic orb ("jingga berkilau"), flanked by Beranda/Belajar and Progress/Profil.
  Widget _buildBottomNav(HomePalette p, AppState app) {
    final safeBottom = MediaQuery.paddingOf(context).bottom;
    final items = _navTabItems(app);
    final layout = app.layoutMetrics(context);
    final bool isId = app.isIndonesian;

    Widget buildTabItem(int i) {
      final bool isSelected = _tabIndex == i;
      return Expanded(
        child: AppFocusableAction(
          borderRadius: 24,
          onTap: () {
            if (_tabIndex != i) {
              HapticFeedback.selectionClick();
              setState(() => _tabIndex = i);
            }
          },
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            curve: Curves.easeOutCubic,
            margin: const EdgeInsets.symmetric(horizontal: 2),
            padding: const EdgeInsets.symmetric(vertical: 6),
            decoration: isSelected
                ? BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: p.isDark
                          ? const [
                              Color(0xFF34D399),
                              Color(0xFF10B981),
                              Color(0xFF047857),
                            ]
                          : const [
                              Color(0xFF10B981),
                              Color(0xFF059669),
                            ],
                    ),
                    borderRadius: BorderRadius.circular(24),
                    boxShadow: [
                      BoxShadow(
                        color: const Color(0xFF10B981)
                            .withValues(alpha: p.isDark ? 0.36 : 0.24),
                        blurRadius: 10,
                        offset: const Offset(0, 2),
                      ),
                    ],
                  )
                : null,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  items[i].icon,
                  size: 20,
                  color: isSelected ? Colors.white : p.textMuted,
                ),
                const SizedBox(height: 2),
                Text(
                  items[i].label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: isSelected ? Colors.white : p.textMuted,
                    fontSize: 10,
                    fontWeight: isSelected ? FontWeight.w800 : FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final Color pillBg =
        p.isDark ? const Color(0xF205271B) : const Color(0xFAFFFFFF);
    final Color pillBorder = p.isDark
        ? const Color(0xFF34D399).withValues(alpha: 0.28)
        : const Color(0xFF059669).withValues(alpha: 0.14);

    return Padding(
      padding: EdgeInsets.fromLTRB(
        layout.isTv ? 32 : 14,
        0,
        layout.isTv ? 32 : 14,
        safeBottom > 0 ? safeBottom + 6 : 12,
      ),
      child: Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: layout.isTv
                ? 680.0
                : (layout.isTablet ? 580.0 : double.infinity),
          ),
          child: SizedBox(
            height: 82,
            child: Stack(
              clipBehavior: Clip.none,
              alignment: Alignment.bottomCenter,
              children: [
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: Container(
                    height: 62,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: pillBg,
                      borderRadius: BorderRadius.circular(31),
                      border: Border.all(color: pillBorder, width: 1.0),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black
                              .withValues(alpha: p.isDark ? 0.45 : 0.10),
                          blurRadius: 22,
                          offset: const Offset(0, 6),
                        ),
                      ],
                    ),
                    child: Row(
                      children: [
                        buildTabItem(0),
                        buildTabItem(1),
                        const SizedBox(width: 74),
                        buildTabItem(2),
                        buildTabItem(3),
                      ],
                    ),
                  ),
                ),
                Positioned(
                  top: 0,
                  child: HomeShinyOrangeMicButton(
                    key: const ValueKey('home_center_mic_button'),
                    isDark: p.isDark,
                    isRecording: widget.isRecording,
                    tooltip: isId
                        ? 'Buka Mushaf Al-Quran (Tahan: Cari Ayat)'
                        : 'Open Quran Mushaf (Hold: Voice Search)',
                    onTap: () => unawaited(_openQuranReading(mushafMode: true)),
                    onLongPress: () => unawaited(_openVoiceSearch()),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _AlQuranGridTile extends StatelessWidget {
  final HomePalette p;
  final IconData icon;
  final List<Color> gradient;
  final String label;
  final VoidCallback onTap;

  const _AlQuranGridTile({
    required this.p,
    required this.icon,
    required this.gradient,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return HomeTapScale(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
        decoration: BoxDecoration(
          color: p.tileBg,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: p.cardBorder, width: 0.9),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Home3DIconBadge(
              icon: icon,
              gradientColors: gradient,
              size: 32,
              iconSize: 18,
            ),
            const SizedBox(height: 5),
            Text(
              label,
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: p.textPrimary,
                fontSize: 10.2,
                fontWeight: FontWeight.w700,
                height: 1.15,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MiniToolTile extends StatelessWidget {
  final HomePalette p;
  final IconData icon;
  final List<Color> gradient;
  final String label;
  final VoidCallback onTap;

  const _MiniToolTile({
    required this.p,
    required this.icon,
    required this.gradient,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return HomeTapScale(
      onTap: onTap,
      child: Container(
        height: 82,
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
        decoration: BoxDecoration(
          color: p.cardBg,
          borderRadius: BorderRadius.circular(15),
          border: Border.all(color: p.cardBorder, width: 0.9),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Home3DIconBadge(
              icon: icon,
              gradientColors: gradient,
              size: 32,
              iconSize: 18,
            ),
            const SizedBox(height: 6),
            Text(
              label,
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: p.textPrimary,
                fontSize: 9.8,
                fontWeight: FontWeight.w700,
                height: 1.12,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _QuickSheetAction {
  final IconData icon;
  final List<Color> gradient;
  final String title;
  final String subtitle;
  final String? badge;
  final VoidCallback onTap;

  const _QuickSheetAction({
    required this.icon,
    required this.gradient,
    required this.title,
    required this.subtitle,
    this.badge,
    required this.onTap,
  });
}

class _EditProfileNameDialog extends StatefulWidget {
  final HomePalette p;
  final String initialText;

  const _EditProfileNameDialog({
    required this.p,
    required this.initialText,
  });

  @override
  State<_EditProfileNameDialog> createState() => _EditProfileNameDialogState();
}

class _EditProfileNameDialogState extends State<_EditProfileNameDialog> {
  late final TextEditingController _textCtrl;

  @override
  void initState() {
    super.initState();
    _textCtrl = TextEditingController(text: widget.initialText);
  }

  @override
  void dispose() {
    _textCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.p;
    final app = AppState.instance;
    final isId = app.isIndonesian;

    return AlertDialog(
      backgroundColor: p.isDark ? const Color(0xFF06281C) : Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: p.cardBorderStrong),
      ),
      title: Text(
        isId ? 'Nama Profil' : 'Profile Name',
        style: TextStyle(
          color: p.textPrimary,
          fontSize: 17,
          fontWeight: FontWeight.w800,
        ),
      ),
      content: TextField(
        controller: _textCtrl,
        maxLength: 24,
        autofocus: true,
        style: TextStyle(color: p.textPrimary),
        decoration: InputDecoration(
          hintText: isId ? 'Contoh: Zainal A.' : 'e.g. Zainal A.',
          hintStyle: TextStyle(color: p.textMuted),
          filled: true,
          fillColor: p.tileBg,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: BorderSide(color: p.cardBorder),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: BorderSide(color: p.cardBorder),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: BorderSide(color: p.emeraldSoft, width: 1.5),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () {
            if (Navigator.of(context).canPop()) {
              Navigator.of(context).pop();
            }
          },
          child: Text(
            isId ? 'Batal' : 'Cancel',
            style: TextStyle(color: p.textMuted),
          ),
        ),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: p.emerald),
          onPressed: () async {
            await app.setProfileDisplayName(_textCtrl.text.trim());
            if (mounted && Navigator.of(context).canPop()) {
              Navigator.of(context).pop();
            }
          },
          child: Text(
            isId ? 'Simpan' : 'Save',
            style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ],
    );
  }
}

class _HomeStudyChip extends StatelessWidget {
  final HomePalette p;
  final IconData icon;
  final Color accent;
  final String label;
  final VoidCallback onTap;

  const _HomeStudyChip({
    required this.p,
    required this.icon,
    required this.accent,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return HomeTapScale(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
        decoration: BoxDecoration(
          color: p.cardBg,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: accent.withValues(alpha: p.isDark ? 0.38 : 0.28),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 15, color: accent),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(
                color: p.textPrimary,
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
