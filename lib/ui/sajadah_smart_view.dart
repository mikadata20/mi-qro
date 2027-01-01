import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:recite_quran/recite_quran.dart' as rq;
import 'package:shared_preferences/shared_preferences.dart';

import '../audio/tasbih_sound_helper.dart';
import '../core/adhan_clock_service.dart';
import '../core/almatsurat_catalog.dart';
import '../core/app_audio_processor.dart';
import '../core/app_state.dart';
import '../core/custom_dzikir_service.dart';
import '../core/hijri_calendar_helper.dart';
import '../core/live_sholat_engine.dart';
import '../core/live_sholat_sensors.dart';
import '../core/prayer_flow_models.dart';
import '../core/prayer_ring_remote_service.dart';
import '../core/prayer_schedule_service.dart';
import '../core/qibla_compass_service.dart';
import '../core/qibla_math.dart';
import '../core/tasbih_voice_detector.dart';
import 'live_sholat_view.dart';
import 'sholat_tutor_view.dart';
import 'widgets/adhan_clock_painters.dart';
import 'widgets/dialogs/custom_dzikir_program_sheet.dart';
import 'widgets/dialogs/prayer_ring_remote_sheet.dart';
import 'widgets/hafiz_kids_ui.dart';
import 'widgets/mipray_kids_widgets.dart';
import 'widgets/mipray_qibla_tasbih_painters.dart';
import 'widgets/prayer_posture_widget.dart';
import 'widgets/qibla_compass_dial.dart';

class _TasbihPreset {
  final String id;
  final String arabic;
  final String latin;
  final String meaningId;
  final String meaningEn;
  final int target;
  final CustomDzikirItem? customItem;

  const _TasbihPreset({
    required this.id,
    required this.arabic,
    required this.latin,
    required this.meaningId,
    required this.meaningEn,
    required this.target,
    this.customItem,
  });

  bool get isCustom => customItem != null;
}

/// Flagship dedicated **Sajadah Smart** hub combining:
/// 1. Precision Qibla Compass (Native Android Sensor Fusion + Web DeviceOrientation + Solar Azimuth)
/// 2. Live Sholat OLED launcher + real-time sensor & 5-Waktu readiness check
/// 3. Haptic Post-Prayer Smart Tasbih & Khusyuk preparation checklist
class SajadahSmartScreen extends StatefulWidget {
  final int initialTab;
  final VoidCallback? onOpenImamMode;

  const SajadahSmartScreen({
    super.key,
    this.initialTab = 0,
    this.onOpenImamMode,
  });

  static Future<void> show(
    BuildContext context, {
    int initialTab = 0,
    VoidCallback? onOpenImamMode,
  }) {
    return Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => SajadahSmartScreen(
          initialTab: initialTab,
          onOpenImamMode: onOpenImamMode,
        ),
      ),
    );
  }

  @override
  State<SajadahSmartScreen> createState() => _SajadahSmartScreenState();
}

class _SajadahSmartScreenState extends State<SajadahSmartScreen> {
  static const List<PrayerSlotKind> _fiveWaktu = [
    PrayerSlotKind.subuh,
    PrayerSlotKind.dzuhur,
    PrayerSlotKind.ashar,
    PrayerSlotKind.maghrib,
    PrayerSlotKind.isya,
  ];

  static const List<_TasbihPreset> _tasbihPresets = [
    _TasbihPreset(
      id: 'istighfar',
      arabic: 'أَسْتَغْفِرُ اللَّهَ',
      latin: 'Astaghfirullah',
      meaningId: 'Aku memohon ampun kepada Allah',
      meaningEn: 'I seek forgiveness from Allah',
      target: 3,
    ),
    _TasbihPreset(
      id: 'subhanallah',
      arabic: 'سُبْحَانَ اللَّهِ',
      latin: 'Subhanallah',
      meaningId: 'Maha Suci Allah',
      meaningEn: 'Glory be to Allah',
      target: 33,
    ),
    _TasbihPreset(
      id: 'alhamdulillah',
      arabic: 'الْحَمْدُ لِلَّهِ',
      latin: 'Alhamdulillah',
      meaningId: 'Segala puji bagi Allah',
      meaningEn: 'Praise be to Allah',
      target: 33,
    ),
    _TasbihPreset(
      id: 'allahu_akbar',
      arabic: 'اللَّهُ أَكْبَرُ',
      latin: 'Allahu Akbar',
      meaningId: 'Allah Maha Besar',
      meaningEn: 'Allah is the Greatest',
      target: 33,
    ),
    _TasbihPreset(
      id: 'tahlil',
      arabic: 'لَا إِلَهَ إِلَّا اللَّهُ',
      latin: 'Laa ilaaha illallah',
      meaningId: 'Tiada sesembahan yang berhak disembah selain Allah',
      meaningEn: 'There is no deity worthy of worship except Allah',
      target: 100,
    ),
  ];

  List<_TasbihPreset> get _allTasbihPresets {
    final custom = CustomDzikirService.instance.itemsNotifier.value;
    if (custom.isEmpty) return _tasbihPresets;
    return <_TasbihPreset>[
      ..._tasbihPresets,
      ...custom.map(
        (c) => _TasbihPreset(
          id: c.id,
          arabic: c.displayArabic,
          latin: c.latin,
          meaningId: c.meaning,
          meaningEn: c.meaning,
          target: c.target,
          customItem: c,
        ),
      ),
    ];
  }

  _TasbihPreset get _activeTasbihPreset {
    final all = _allTasbihPresets;
    return all[_tasbihIndex.clamp(0, all.length - 1)];
  }

  void _onCustomDzikirChanged() {
    if (!mounted) return;
    final all = _allTasbihPresets;
    setState(() {
      if (_tasbihIndex >= all.length) {
        _tasbihIndex = all.length - 1;
        _tasbihCount = 0;
        _customTasbihTarget = null;
      }
    });
  }

  final ScrollController _tasbihStripCtrl = ScrollController();

  /// Visual order in the horizontal Dhikr strip:
  /// Custom user programs appear FIRST (newest first) so they are immediately
  /// visible on screen without having to scroll right past the 5 built-in cards.
  /// Built-in preset indices (`0..4`) stay intact when no custom items exist.
  List<int> _tasbihDisplayOrder(List<_TasbihPreset> all) {
    final int builtInCount = _tasbihPresets.length;
    if (all.length <= builtInCount) {
      return List<int>.generate(all.length, (i) => i);
    }
    return <int>[
      for (int i = all.length - 1; i >= builtInCount; i--) i,
      for (int i = 0; i < builtInCount; i++) i,
    ];
  }

  void _scrollTasbihStripToPreset(int presetIndex) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_tasbihStripCtrl.hasClients) return;
      final order = _tasbihDisplayOrder(_allTasbihPresets);
      final int visualPos = order.indexOf(presetIndex);
      if (visualPos < 0) return;
      const double cardStep = 118.0; // 110px card + 8px separator
      final double maxScroll = _tasbihStripCtrl.position.maxScrollExtent;
      final double target = (visualPos * cardStep).clamp(0.0, maxScroll);
      unawaited(
        _tasbihStripCtrl.animateTo(
          target,
          duration: const Duration(milliseconds: 280),
          curve: Curves.easeOutCubic,
        ),
      );
    });
  }

  Future<void> _openCustomDzikirProgram({CustomDzikirItem? editItem}) async {
    final result = await showCustomDzikirProgramSheet(
      context,
      initialItem: editItem,
    );
    if (!mounted || result == null) return;
    final bool isId = AppState.instance.isIndonesian;
    final all = _allTasbihPresets;
    final CustomDzikirItem? chosen = result.savedItem ?? result.selectedItem;
    if (chosen != null) {
      final int idx = all.indexWhere((p) => p.id == chosen.id);
      if (idx >= 0) {
        _tasbihAutoNextTimer?.cancel();
        _tasbihTargetVoiceTimer?.cancel();
        final item = all[idx];
        unawaited(TasbihSoundHelper.instance.preloadDzikir(
          dzikirId: item.id,
          arabic: item.arabic,
          latin: item.latin,
        ));
        setState(() {
          _dzikirSubMode = 0;
          _tasbihIndex = idx;
          _tasbihCount = 0;
          _customTasbihTarget = null;
        });
        _syncDzikirMatcherForActive(resetAsr: true);
        _scrollTasbihStripToPreset(idx);
        if (result.savedItem != null) {
          ScaffoldMessenger.of(context)
            ..hideCurrentSnackBar()
            ..showSnackBar(
              SnackBar(
                content: Text(
                  isId
                      ? 'Program dzikir "${item.latin}" (${item.target}×) tersimpan & aktif!'
                      : 'Custom dhikr "${item.latin}" (${item.target}×) saved & active!',
                ),
                behavior: SnackBarBehavior.floating,
                duration: const Duration(seconds: 2),
              ),
            );
        }
      }
    } else if (result.deletedId != null) {
      setState(() {
        _tasbihIndex = _tasbihIndex.clamp(0, all.length - 1);
        _tasbihCount = 0;
        _customTasbihTarget = null;
      });
      _syncDzikirMatcherForActive(resetAsr: true);
      _scrollTasbihStripToPreset(_tasbihIndex);
    }
  }

  late int _tabIndex;
  late PrayerSlotKind _selectedSlot;

  // Compass state
  final QiblaHeadingSmoother _smoother = QiblaHeadingSmoother();
  StreamSubscription<QiblaCompassReading>? _compassSub;
  bool _compassHardwareAvailable = false;
  bool _hasLiveCompassData = false;
  bool _manualMode = false;
  bool _needsWebPermission = false;
  bool _requestingGps = false;
  double _headingDeg = 270.0;
  double _manualHeadingDeg = 270.0;
  double _pitchDeg = 0.0;
  double _rollDeg = 0.0;
  int _compassAccuracy = 3;
  bool _wasAligned = false;

  // Live hardware test state (Tab 2)
  bool _proxAvailable = false;
  bool _lightAvailable = false;
  bool _proxNearTest = false;
  StreamSubscription<bool>? _proxTestSub;
  Timer? _clockTimer;
  DateTime _now = DateTime.now();

  // Tasbih & Al-Ma'tsurat state (Tab 3)
  int _dzikirSubMode = 0; // 0 = Tasbih, 1 = Al-Ma'tsurat, 2 = Progres, 3 = Target
  int _tasbihIndex = 1; // Default Subhanallah (33x)
  int _tasbihCount = 0;
  int? _customTasbihTarget; // null = use preset.target (e.g. 3/33/100)
  bool _tasbihAutoNext = true;
  bool _tasbihBlink = false;
  int _tasbihGemPulseEpoch = 0;
  Timer? _tasbihBlinkTimer;
  Timer? _tasbihAutoNextTimer;
  Timer? _tasbihTargetVoiceTimer;

  // Persisted Tasbih stats (today / streak / all-time / daily goal)
  int _tasbihTodayCount = 0;
  int _tasbihStreakDays = 0;
  int _tasbihAllTimeCount = 0;
  int _tasbihDailyGoal = 99;
  final Map<String, int> _tasbihSessionById = {};

  // Al-Ma'tsurat state (Pagi/Petang, Sughro/Kubro + Mode Prayer Quran backlight)
  AlMatsuratTime _alMatsuratTime =
      AlMatsuratCatalog.defaultTimeFor(DateTime.now());
  AlMatsuratVariant _alMatsuratVariant = AlMatsuratVariant.sughro;
  int _alMatsuratIndex = 0;
  int _alMatsuratCount = 0;
  int _alMatsuratAyah = 1;
  bool _alMatsuratShowTranslation = true;
  int _alMatsuratPrayerBoundSurah = 0;
  bool _alMatsuratPassageCompletedGuard = false;
  bool _alMatsuratCtrlListenerAttached = false;

  List<AlMatsuratItem> get _alMatsuratItems =>
      AlMatsuratCatalog.itemsFor(_alMatsuratVariant);

  AlMatsuratItem get _currentAlMatsuratItem {
    final items = _alMatsuratItems;
    return items[_alMatsuratIndex.clamp(0, items.length - 1)];
  }

  int _currentAlMatsuratDisplayAyah(AlMatsuratItem item) {
    if (!item.isQuranPassage) return 1;
    return _alMatsuratAyah.clamp(item.quranStartAyah!, item.quranEndAyah!);
  }

  void _syncAlMatsuratManualAyahToPrayerEngine(AlMatsuratItem item, int ayah) {
    if (!_voiceDzikirActive || !item.isQuranPassage) return;
    final ctrl = AppState.instance.highlightingController;
    if (ctrl == null ||
        _alMatsuratPrayerBoundSurah != item.quranSurah ||
        ctrl.targetSurah != item.quranSurah) {
      return;
    }
    ctrl.setManualAyah(item.quranSurah!, ayah);
    ctrl.clearHighlightsForwardFrom(item.quranSurah!, ayah);
  }

  Future<void> _bindAlMatsuratQuranEngine(AlMatsuratItem item) async {
    final ctrl = AppState.instance.highlightingController;
    if (ctrl == null || !item.isQuranPassage) return;
    final int surah = item.quranSurah!;
    final int startAyah = item.quranStartAyah!;
    _alMatsuratPassageCompletedGuard = false;
    _alMatsuratAyah = startAyah;
    ctrl.clearAudio();
    ctrl.setRemoteReciting(false);
    await ctrl.setTargetSurah(
      surah,
      preserveOtherSurahStates: false,
      clearTargetSurah: true,
    );
    if (!mounted) return;
    ctrl.setManualAyah(surah, startAyah);
    ctrl.clearHighlightsForwardFrom(surah, startAyah);
    ctrl.startRecordingSession();
    _dzikirAudioProc.clearBuffer();
    _alMatsuratPrayerBoundSurah = surah;
    if (!_alMatsuratCtrlListenerAttached) {
      ctrl.addListener(_onAlMatsuratPrayerTick);
      ctrl.activeAyah.addListener(_onAlMatsuratPrayerTick);
      _alMatsuratCtrlListenerAttached = true;
    }
    if (mounted) setState(() {});
  }

  void _unbindAlMatsuratQuranEngine() {
    final ctrl = AppState.instance.highlightingController;
    if (ctrl != null && _alMatsuratCtrlListenerAttached) {
      ctrl.removeListener(_onAlMatsuratPrayerTick);
      ctrl.activeAyah.removeListener(_onAlMatsuratPrayerTick);
      _alMatsuratCtrlListenerAttached = false;
    }
    if (ctrl != null && _alMatsuratPrayerBoundSurah != 0) {
      try {
        ctrl.finalize();
      } catch (_) {}
      _alMatsuratPrayerBoundSurah = 0;
    }
    _alMatsuratPassageCompletedGuard = false;
  }

  void _onAlMatsuratPrayerTick() {
    if (!mounted || _dzikirSubMode != 1 || !_voiceDzikirActive) return;
    final item = _currentAlMatsuratItem;
    if (!item.isQuranPassage || _alMatsuratPassageCompletedGuard) return;
    final ctrl = AppState.instance.highlightingController;
    if (ctrl == null || ctrl.targetSurah != item.quranSurah) return;

    final int surah = item.quranSurah!;
    final int startAyah = item.quranStartAyah!;
    final int endAyah = item.quranEndAyah!;
    final int? activeAyah = ctrl.activeAyah.value;
    if (activeAyah != null) {
      final int clampedAyah = activeAyah.clamp(startAyah, endAyah);
      if (clampedAyah != _alMatsuratAyah) {
        setState(() => _alMatsuratAyah = clampedAyah);
      }
    }

    final endVerse = ctrl.repository.getVerse(surah, endAyah);
    if (endVerse == null || endVerse.uthmaniWords.isEmpty) return;

    final int lastWordIdx = endVerse.uthmaniWords.length - 1;
    final bool passedEndAyah = activeAyah != null && activeAyah > endAyah;
    final bool lastWordMatched =
        ctrl.isWordGreen(endAyah, lastWordIdx, surah: surah) ||
            ctrl.isWordYellow(endAyah, lastWordIdx, surah: surah);

    if (passedEndAyah || lastWordMatched) {
      _alMatsuratPassageCompletedGuard = true;
      _incrementAlMatsurat(fromVoice: true);
    }
  }

  void _selectAlMatsuratIndex(int index) {
    _tasbihAutoNextTimer?.cancel();
    final items = _alMatsuratItems;
    final clamped = index.clamp(0, items.length - 1);
    final nextItem = items[clamped];
    setState(() {
      _alMatsuratIndex = clamped;
      _alMatsuratCount = 0;
      _alMatsuratAyah = nextItem.quranStartAyah ?? 1;
      _alMatsuratPassageCompletedGuard = false;
    });
    if (_voiceDzikirActive && nextItem.isQuranPassage) {
      AppState.instance.isTasbihAsrListening = false;
      AppState.instance.onTasbihAsrTranscript = null;
      unawaited(_bindAlMatsuratQuranEngine(nextItem));
    } else {
      _unbindAlMatsuratQuranEngine();
      if (_voiceDzikirActive) {
        AppState.instance.isTasbihAsrListening = true;
        AppState.instance.onTasbihAsrTranscript = _onTasbihAsrTranscript;
      }
      _syncDzikirMatcherForActive(resetAsr: true);
    }
  }

  /// Advances multi-ayah Quran passages (e.g. Al-Ikhlas 1–4, Al-Falaq 1–5,
  /// An-Nas 1–6) verse-by-verse on each Tap or Remote Next press. Only after
  /// completing the final ayah does the repetition counter increment by 1×
  /// and loop back to the first ayah for the next repetition.
  void _stepAlMatsuratForward() {
    final item = _currentAlMatsuratItem;
    if (item.isQuranPassage && item.quranEndAyah! > item.quranStartAyah!) {
      final int startAyah = item.quranStartAyah!;
      final int endAyah = item.quranEndAyah!;
      final int curAyah = _alMatsuratAyah.clamp(startAyah, endAyah);
      if (curAyah < endAyah) {
        final int nextAyah = curAyah + 1;
        setState(() => _alMatsuratAyah = nextAyah);
        _triggerTasbihBlink();
        unawaited(HapticFeedback.lightImpact());
        _playTasbihAudio();
        _syncAlMatsuratManualAyahToPrayerEngine(item, nextAyah);
        return;
      }
    }
    _incrementAlMatsurat(fromVoice: false);
  }

  /// Steps back one ayah within a multi-ayah Quran passage, or decrements the
  /// repetition counter (returning to the passage's last ayah), or navigates
  /// to the previous Al-Ma'tsurat item when already at the beginning.
  void _stepAlMatsuratBackward() {
    _tasbihAutoNextTimer?.cancel();
    final item = _currentAlMatsuratItem;
    if (item.isQuranPassage && item.quranEndAyah! > item.quranStartAyah!) {
      final int startAyah = item.quranStartAyah!;
      final int endAyah = item.quranEndAyah!;
      final int curAyah = _alMatsuratAyah.clamp(startAyah, endAyah);
      if (curAyah > startAyah) {
        final int prevAyah = curAyah - 1;
        setState(() => _alMatsuratAyah = prevAyah);
        unawaited(HapticFeedback.selectionClick());
        _playTasbihAudio(isUndo: true);
        _syncAlMatsuratManualAyahToPrayerEngine(item, prevAyah);
        return;
      }
      if (_alMatsuratCount > 0) {
        setState(() {
          _alMatsuratCount--;
          _alMatsuratAyah = endAyah;
        });
        unawaited(HapticFeedback.selectionClick());
        _playTasbihAudio(isUndo: true);
        _syncAlMatsuratManualAyahToPrayerEngine(item, endAyah);
        return;
      }
      if (_alMatsuratIndex > 0) {
        unawaited(HapticFeedback.selectionClick());
        _playTasbihAudio(isUndo: true);
        _selectAlMatsuratIndex(_alMatsuratIndex - 1);
      }
      return;
    }
    _playTasbihAudio(isUndo: true);
    if (_alMatsuratCount > 0) {
      setState(() => _alMatsuratCount--);
    } else if (_alMatsuratIndex > 0) {
      _selectAlMatsuratIndex(_alMatsuratIndex - 1);
    }
  }

  void _incrementAlMatsurat({bool fromVoice = false}) {
    final item = _currentAlMatsuratItem;
    final int target = item.repeatCount;
    final int next = _alMatsuratCount + 1;
    final bool hasMoreRepeats = next < target;
    final bool isMultiAyah =
        item.isQuranPassage && item.quranEndAyah! > item.quranStartAyah!;
    setState(() {
      _alMatsuratCount = next;
      if (hasMoreRepeats && item.isQuranPassage) {
        _alMatsuratAyah = item.quranStartAyah!;
      }
    });
    _triggerTasbihBlink();

    if (next >= target) {
      unawaited(HapticFeedback.heavyImpact());
      _playTasbihAudio(
        isTarget: true,
        dzikirId: (!item.isQuranPassage && !item.isLongDua) ? item.id : null,
        speakArabic: (!item.isQuranPassage && !item.isLongDua)
            ? item.arabicFor(_alMatsuratTime)
            : null,
        speakLatin: (!item.isQuranPassage && !item.isLongDua)
            ? item.titleId
            : null,
        fromVoice: fromVoice,
      );
      if (_tasbihAutoNext && _alMatsuratIndex + 1 < _alMatsuratItems.length) {
        _tasbihAutoNextTimer?.cancel();
        _tasbihAutoNextTimer = Timer(const Duration(milliseconds: 1600), () {
          if (!mounted || _dzikirSubMode != 1) return;
          if (_alMatsuratIndex + 1 < _alMatsuratItems.length) {
            _playTasbihAudio(isNextSwitch: true);
            _selectAlMatsuratIndex(_alMatsuratIndex + 1);
          }
        });
      }
    } else {
      unawaited(HapticFeedback.lightImpact());
      _playTasbihAudio(
        isNextSwitch: isMultiAyah,
        dzikirId: (!item.isQuranPassage && !item.isLongDua) ? item.id : null,
        speakArabic: (!item.isQuranPassage && !item.isLongDua)
            ? item.arabicFor(_alMatsuratTime)
            : null,
        speakLatin: (!item.isQuranPassage && !item.isLongDua)
            ? item.titleId
            : null,
        fromVoice: fromVoice,
      );
      // For multi-repeat Quran passages (e.g. Al-Ikhlas / Al-Falaq / An-Nas 3x),
      // re-arm Mode Prayer HighlightingController cleanly for the next repetition!
      if (_voiceDzikirActive && item.isQuranPassage) {
        unawaited(Future<void>.delayed(const Duration(milliseconds: 500), () {
          if (!mounted || !_voiceDzikirActive || _dzikirSubMode != 1) return;
          if (_currentAlMatsuratItem.id == item.id) {
            unawaited(_bindAlMatsuratQuranEngine(item));
          }
        }));
      }
    }
  }

  // Hands-free Voice Dzikir powered by on-device Sherpa-ONNX Arabic ASR +
  // strict TasbihDzikirPhraseMatcher (verifies the actual spoken dhikr lafal
  // so background noise, chatter, or wrong phrases are never counted).
  bool _voiceDzikirActive = false;
  bool _voiceDzikirStarting = false;
  bool _voiceSpeakingNow = false;
  double _voiceLiveLevel = 0.0;
  String? _voiceDzikirError;
  String _tasbihAsrHeardText = '';
  bool _tasbihAsrLastMatched = false;
  DateTime _tasbihAsrMuteUntil = DateTime.fromMillisecondsSinceEpoch(0);
  bool _wasTasbihAsrMuted = false;
  int _tasbihSilenceChunks = 0;
  final AppAudioProcessor _dzikirAudioProc = AppAudioProcessor();
  final TasbihDzikirPhraseMatcher _dzikirMatcher = TasbihDzikirPhraseMatcher();

  bool _checkWudhu = false;
  bool _checkQiblaLocked = false;
  bool _checkDnd = false;
  bool _checkPlacement = false;
  bool _kidsQiblaXpAwarded = false;
  bool _kidsChecklistXpAwarded = false;

  void _checkAndAwardKidsChecklistXp() {
    if (!AppState.instance.isKidsMode || _kidsChecklistXpAwarded) return;
    if (_checkWudhu && _checkQiblaLocked && _checkDnd && _checkPlacement) {
      _kidsChecklistXpAwarded = true;
      unawaited(AppState.instance.awardKidsProgress(xp: 20, coins: 10));
    }
  }

  int _effectiveTasbihTarget(_TasbihPreset preset) =>
      _customTasbihTarget ?? preset.target;

  void _triggerTasbihBlink() {
    _tasbihBlinkTimer?.cancel();
    if (mounted) {
      setState(() => _tasbihBlink = true);
    }
    _tasbihBlinkTimer = Timer(const Duration(milliseconds: 240), () {
      if (mounted) setState(() => _tasbihBlink = false);
    });
  }

  /// Plays the Tasbih bead / next / undo / target sound and plays the authentic
  /// offline Qari dhikr voice (Subhanallah, Alhamdulillah, Allahu Akbar, etc.)
  /// when "Lafadz Qari" is enabled.
  ///
  /// When [fromVoice] is true (live AI microphone detected the user's own voice),
  /// Qari voice playback is skipped on regular counts so the speaker never
  /// triggers an echo loop, while the crisp wooden bead click/chime still plays.
  void _playTasbihAudio({
    bool isTarget = false,
    bool isNextSwitch = false,
    bool isUndo = false,
    String? dzikirId,
    String? speakArabic,
    String? speakLatin,
    bool fromVoice = false,
  }) {
    final sound = TasbihSoundHelper.instance;
    if (!sound.isEnabled) return;
    final bool allowQariForEvent = isTarget ? true : !fromVoice;
    final String? qariAsset = (allowQariForEvent && sound.isVoiceEnabled)
        ? TasbihSoundHelper.resolveAssetForDzikir(
            dzikirId: dzikirId,
            arabic: speakArabic ?? '',
            latin: speakLatin ?? '',
          )
        : null;
    final bool shouldSpeak = qariAsset != null;
    if (_voiceDzikirActive && (isTarget || shouldSpeak)) {
      // Mute Sherpa ASR while target chime or Qari voice plays from speaker,
      // plus 520ms echo tail, so speaker audio never triggers a false count.
      // Regular 35ms wooden bead clicks do NOT mute ASR so fast dhikr stays seamless.
      final int guardMs = isTarget
          ? (shouldSpeak ? 2900 : 850)
          : 2200;
      final DateTime muteTarget =
          DateTime.now().add(Duration(milliseconds: guardMs));
      if (muteTarget.isAfter(_tasbihAsrMuteUntil)) {
        _tasbihAsrMuteUntil = muteTarget;
      }
    }
    _tasbihTargetVoiceTimer?.cancel();
    if (isTarget) {
      unawaited(sound.playTargetChime());
      if (shouldSpeak) {
        // Brief 240ms beat after the chime starts so both target chime and
        // authentic Qari dzikir recitation ring out clearly while the center
        // ruby gemstone blazes.
        _tasbihTargetVoiceTimer = Timer(const Duration(milliseconds: 240), () {
          if (!mounted) return;
          unawaited(sound.speakDzikir(
            dzikirId: dzikirId,
            arabic: speakArabic ?? '',
            latin: speakLatin ?? '',
          ));
        });
      }
      return;
    } else if (isNextSwitch) {
      if (shouldSpeak) {
        unawaited(sound.speakDzikir(
          dzikirId: dzikirId,
          arabic: speakArabic ?? '',
          latin: speakLatin ?? '',
        ));
      } else {
        unawaited(sound.playNextDzikir());
      }
      return;
    } else if (isUndo) {
      unawaited(sound.playBeadUndo());
      return;
    }

    // Normal bead count: when authentic Qari voice is active for this dzikir,
    // play Qari voice solo (avoids simultaneous dual-AudioPlayer contention on
    // mobile Web / Safari / Android); otherwise play the crisp wooden bead click.
    if (shouldSpeak) {
      unawaited(sound.speakDzikir(
        dzikirId: dzikirId,
        arabic: speakArabic ?? '',
        latin: speakLatin ?? '',
      ));
    } else {
      unawaited(sound.playBeadClick());
    }
  }

  Future<void> _loadTasbihStats() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final todayKey = _todayDateKey(_now);
      final savedDay = prefs.getString('mipray_tasbih_day') ?? '';
      final savedToday = prefs.getInt('mipray_tasbih_today') ?? 0;
      final savedStreak = prefs.getInt('mipray_tasbih_streak') ?? 0;
      final savedAll = prefs.getInt('mipray_tasbih_all_time') ?? 0;
      final savedGoal = prefs.getInt('mipray_tasbih_goal') ?? 99;

      int todayVal = savedDay == todayKey ? savedToday : 0;
      int streakVal = savedStreak;
      if (savedDay.isNotEmpty && savedDay != todayKey) {
        final yesterdayKey =
            _todayDateKey(_now.subtract(const Duration(days: 1)));
        if (savedDay != yesterdayKey) {
          streakVal = 0;
        }
      }

      if (!mounted) return;
      setState(() {
        _tasbihTodayCount = todayVal;
        _tasbihStreakDays = streakVal;
        _tasbihAllTimeCount = savedAll;
        _tasbihDailyGoal = savedGoal;
      });
    } catch (_) {}
  }

  Future<void> _persistTasbihStats() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final todayKey = _todayDateKey(_now);
      await prefs.setString('mipray_tasbih_day', todayKey);
      await prefs.setInt('mipray_tasbih_today', _tasbihTodayCount);
      await prefs.setInt('mipray_tasbih_streak', _tasbihStreakDays);
      await prefs.setInt('mipray_tasbih_all_time', _tasbihAllTimeCount);
      await prefs.setInt('mipray_tasbih_goal', _tasbihDailyGoal);
    } catch (_) {}
  }

  String _todayDateKey(DateTime dt) {
    return '${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}';
  }

  void _incrementTasbih({bool fromVoice = false}) {
    final all = _allTasbihPresets;
    final preset = all[_tasbihIndex.clamp(0, all.length - 1)];
    final int target = _effectiveTasbihTarget(preset);
    final int next = _tasbihCount + 1;
    final bool reachedTarget = target > 0 && next == target;
    setState(() {
      _tasbihCount = next;
      if (reachedTarget) {
        _tasbihGemPulseEpoch++;
      }
      if (_tasbihTodayCount == 0 && _tasbihStreakDays == 0) {
        _tasbihStreakDays = 1;
      }
      _tasbihTodayCount++;
      _tasbihAllTimeCount++;
      _tasbihSessionById[preset.id] =
          (_tasbihSessionById[preset.id] ?? 0) + 1;
    });
    unawaited(_persistTasbihStats());
    _triggerTasbihBlink();

    if (reachedTarget) {
      unawaited(HapticFeedback.heavyImpact());
      _playTasbihAudio(
        isTarget: true,
        dzikirId: preset.id,
        speakArabic: preset.arabic,
        speakLatin: preset.latin,
        fromVoice: fromVoice,
      );
      final bool isKids = AppState.instance.isKidsMode;
      if (isKids) {
        unawaited(AppState.instance.awardKidsProgress(xp: 15, coins: 5));
      }
      if (_tasbihAutoNext) {
        _tasbihAutoNextTimer?.cancel();
        // Let the center ruby gemstone blaze for ~3.6 seconds in Pro mode
        // before auto-advancing to the next dzikir.
        final Duration delay = isKids
            ? const Duration(milliseconds: 1600)
            : const Duration(milliseconds: 3600);
        _tasbihAutoNextTimer = Timer(delay, () {
          if (!mounted) return;
          final currentAll = _allTasbihPresets;
          final currentPreset =
              currentAll[_tasbihIndex.clamp(0, currentAll.length - 1)];
          if (_tasbihCount >= _effectiveTasbihTarget(currentPreset)) {
            final int nextIdx = (_tasbihIndex + 1) % currentAll.length;
            final nextPreset = currentAll[nextIdx];
            _playTasbihAudio(
              isNextSwitch: true,
              dzikirId: nextPreset.id,
              speakArabic: nextPreset.arabic,
              speakLatin: nextPreset.latin,
              fromVoice: _voiceDzikirActive,
            );
            setState(() {
              _tasbihIndex = nextIdx;
              _tasbihCount = 0;
              _customTasbihTarget = null;
            });
            _syncDzikirMatcherForActive(resetAsr: true);
            _scrollTasbihStripToPreset(nextIdx);
          }
        });
      }
    } else {
      unawaited(HapticFeedback.lightImpact());
      _playTasbihAudio(
        dzikirId: preset.id,
        speakArabic: preset.arabic,
        speakLatin: preset.latin,
        fromVoice: fromVoice,
      );
    }
  }

  Future<void> _toggleVoiceDzikir() async {
    if (_voiceDzikirActive || _voiceDzikirStarting) {
      await _stopVoiceDzikir();
    } else {
      await _startVoiceDzikir();
    }
  }

  void _syncDzikirMatcherForActive({bool resetAsr = false}) {
    if (_dzikirSubMode == 1) {
      final item = _currentAlMatsuratItem;
      _dzikirMatcher.configure(
        dzikirId: 'almatsurat_${item.id}',
        targetArabic: item.arabicFor(_alMatsuratTime),
        targetLatin: item.titleId,
      );
    } else {
      final preset = _activeTasbihPreset;
      _dzikirMatcher.configure(
        dzikirId: preset.id,
        targetArabic: preset.arabic,
        targetLatin: preset.latin,
      );
    }
    _tasbihAsrHeardText = '';
    _tasbihAsrLastMatched = false;
    _tasbihSilenceChunks = 0;
    if (resetAsr && _voiceDzikirActive) {
      AppState.instance.onPracticeStudioAsrReset?.call();
    }
  }

  void _onTasbihAsrTranscript(String text, bool isFinal) {
    if (!mounted || !_voiceDzikirActive) return;
    if (_dzikirSubMode == 1 && _currentAlMatsuratItem.isQuranPassage) return;
    if (DateTime.now().isBefore(_tasbihAsrMuteUntil)) return;

    // Guarantee matcher is always synchronized to the currently selected dhikr.
    final String expectedId = _dzikirSubMode == 1
        ? 'almatsurat_${_currentAlMatsuratItem.id}'
        : _activeTasbihPreset.id;
    if (_dzikirMatcher.dzikirId != expectedId) {
      _syncDzikirMatcherForActive(resetAsr: false);
    }

    final int matched = _dzikirMatcher.ingestTranscript(text, isFinal: isFinal);
    final String heard = _dzikirMatcher.lastHeardArabic;

    if (matched > 0) {
      _tasbihAsrHeardText = heard;
      _tasbihAsrLastMatched = true;
      for (int i = 0; i < matched; i++) {
        if (!mounted || !_voiceDzikirActive) break;
        if (_dzikirSubMode == 1) {
          _incrementAlMatsurat(fromVoice: true);
        } else {
          final int beforeTarget = _effectiveTasbihTarget(_activeTasbihPreset);
          _incrementTasbih(fromVoice: true);
          // Stop counting overflow repeats from the same transcript once target is hit
          if (beforeTarget > 0 && _tasbihCount >= beforeTarget) {
            _dzikirMatcher.resetStreamingState();
            AppState.instance.onPracticeStudioAsrReset?.call();
            break;
          }
        }
      }
      if (mounted) setState(() {});
      return;
    }

    if (heard != _tasbihAsrHeardText || _tasbihAsrLastMatched) {
      if (mounted) {
        setState(() {
          _tasbihAsrHeardText = heard;
          _tasbihAsrLastMatched = false;
        });
      }
    }
  }

  Future<void> _startVoiceDzikir() async {
    if (_voiceDzikirActive || _voiceDzikirStarting) return;
    setState(() {
      _voiceDzikirStarting = true;
      _voiceDzikirError = null;
      _tasbihAsrHeardText = '';
      _tasbihAsrLastMatched = false;
    });
    final isId = AppState.instance.isIndonesian;
    try {
      final bool isQuranPassage =
          _dzikirSubMode == 1 && _currentAlMatsuratItem.isQuranPassage;

      // 1. Check microphone permission first via Mushaf's AppAudioProcessor
      //    (exact 16kHz 480ms Float32 PCM chunks + Android AudioSession protection).
      final bool allowed = await _dzikirAudioProc.hasPermission();
      if (!allowed) {
        if (mounted) {
          setState(() {
            _voiceDzikirStarting = false;
            _voiceDzikirError = isId
                ? 'Izin mikrofon ditolak. Aktifkan izin mic untuk Dzikir Suara AI.'
                : 'Microphone permission denied. Allow mic for Voice Dzikir AI.';
          });
        }
        return;
      }

      // 2. Ensure on-device Sherpa-ONNX Arabic ASR model is ready so AI strictly
      //    verifies the spoken dhikr lafal (never counting random noise/chatter).
      final ensureAi = AppState.instance.onPracticeStudioEnsureAiReady;
      if (ensureAi != null) {
        final bool aiReady = await ensureAi(context);
        if (!mounted) return;
        if (!aiReady) {
          setState(() {
            _voiceDzikirStarting = false;
            _voiceDzikirError = isId
                ? 'Model AI Lafal Arab belum siap. Ketuk lagi untuk mengaktifkan AI.'
                : 'Arabic Speech AI model is not ready. Tap again to initialize AI.';
          });
          return;
        }
      }

      // 3. Configure strict lafal matcher (for Tasbih & non-Quran Al-Ma'tsurat)
      _syncDzikirMatcherForActive(resetAsr: false);
      if (!isQuranPassage && !_dzikirMatcher.hasArabicTarget) {
        if (mounted) {
          setState(() {
            _voiceDzikirStarting = false;
            _voiceDzikirError = isId
                ? 'Tambahkan teks Arab pada dzikir custom agar AI bisa memverifikasi lafalnya.'
                : 'Add Arabic text to this custom dhikr so AI can verify the spoken phrase.';
          });
        }
        return;
      }

      _wasTasbihAsrMuted = false;
      _tasbihAsrMuteUntil = DateTime.fromMillisecondsSinceEpoch(0);
      _tasbihSilenceChunks = 0;

      if (isQuranPassage) {
        AppState.instance.isTasbihAsrListening = false;
        AppState.instance.onTasbihAsrTranscript = null;
        unawaited(_bindAlMatsuratQuranEngine(_currentAlMatsuratItem));
      } else {
        _unbindAlMatsuratQuranEngine();
        AppState.instance.onPracticeStudioAsrReset?.call();
        AppState.instance.onTasbihAsrTranscript = _onTasbihAsrTranscript;
        AppState.instance.isTasbihAsrListening = true;
      }

      _voiceDzikirActive = true;
      await _dzikirAudioProc.start(
        onChunk: (Float32List chunk, bool isFinal) {
          if (!mounted || !_voiceDzikirActive || chunk.isEmpty) return;

          // Compute live mic meter (visual animation ONLY — never increments count!)
          double sumSq = 0.0;
          for (int i = 0; i < chunk.length; i++) {
            final double s = chunk[i];
            sumSq += s * s;
          }
          final double rms = math.sqrt(sumSq / math.max(1, chunk.length));
          final double normLevel = (rms * 14.0).clamp(0.0, 1.0);
          final bool speaking = rms >= 0.012;
          if ((_voiceSpeakingNow != speaking) ||
              (normLevel - _voiceLiveLevel).abs() > 0.05) {
            setState(() {
              _voiceSpeakingNow = speaking;
              _voiceLiveLevel = normLevel;
            });
          }

          final bool activeQuranPassage =
              _dzikirSubMode == 1 && _currentAlMatsuratItem.isQuranPassage;
          if (activeQuranPassage) {
            final ctrl = AppState.instance.highlightingController;
            if (ctrl != null) {
              if (ctrl.isAudioActive) ctrl.clearAudio();
              ctrl.feed(chunk, isFinal: isFinal);
            }
            return;
          }

          // Speaker echo guard while target chime or Qari voice plays
          final DateTime now = DateTime.now();
          if (now.isBefore(_tasbihAsrMuteUntil)) {
            _wasTasbihAsrMuted = true;
            _dzikirAudioProc.clearBuffer();
            return;
          }
          if (_wasTasbihAsrMuted) {
            _wasTasbihAsrMuted = false;
            _dzikirAudioProc.clearBuffer();
            _dzikirMatcher.resetStreamingState();
            AppState.instance.onPracticeStudioAsrReset?.call();
            return;
          }

          // Keep Sherpa streaming decoder crisp on long 100x sessions during natural pauses
          if (!speaking) {
            _tasbihSilenceChunks++;
            if (_tasbihSilenceChunks >= 2 &&
                _dzikirMatcher.lastNormalizedLength >= 180) {
              _tasbihSilenceChunks = 0;
              _dzikirMatcher.resetStreamingState();
              AppState.instance.onPracticeStudioAsrReset?.call();
            }
          } else {
            _tasbihSilenceChunks = 0;
          }

          // Stream live 16kHz PCM directly into Sherpa-ONNX Arabic ASR!
          AppState.instance.onPracticeStudioAsrFeedChunk
              ?.call(chunk, isFinal: isFinal);
        },
      );

      if (mounted) {
        setState(() {
          _voiceDzikirActive = true;
          _voiceDzikirStarting = false;
          _voiceSpeakingNow = false;
          _voiceLiveLevel = 0.0;
        });
      }
    } catch (e) {
      await _stopVoiceDzikir();
      if (mounted) {
        setState(() {
          _voiceDzikirActive = false;
          _voiceDzikirStarting = false;
          _voiceDzikirError = isId
              ? 'Gagal mengaktifkan mikrofon AI: $e'
              : 'Failed to start AI microphone: $e';
        });
      }
    }
  }

  Future<void> _stopVoiceDzikir() async {
    _unbindAlMatsuratQuranEngine();
    AppState.instance.isTasbihAsrListening = false;
    AppState.instance.onTasbihAsrTranscript = null;
    AppState.instance.onPracticeStudioAsrReset?.call();
    _voiceDzikirActive = false;
    _voiceDzikirStarting = false;
    _voiceSpeakingNow = false;
    _voiceLiveLevel = 0.0;
    _tasbihAsrHeardText = '';
    _tasbihAsrLastMatched = false;
    _wasTasbihAsrMuted = false;
    _tasbihSilenceChunks = 0;
    _dzikirMatcher.resetStreamingState();
    try {
      await _dzikirAudioProc.stop();
    } catch (_) {}
    if (mounted) setState(() {});
  }

  @override
  void initState() {
    super.initState();
    _tabIndex = widget.initialTab.clamp(0, 2);
    final scheduleSvc = PrayerScheduleService.instance;
    final snap = scheduleSvc.computeSchedule();
    _selectedSlot = snap.suggestedPrayerSlot.isFiveDailyFardhu
        ? snap.suggestedPrayerSlot
        : PrayerSlotKind.subuh;

    final city = scheduleSvc.cityNotifier.value;
    final double initialQibla = QiblaMath.bearingDeg(city.latitude, city.longitude);
    _manualHeadingDeg = (initialQibla - 22.0) % 360.0;
    if (_manualHeadingDeg < 0) _manualHeadingDeg += 360.0;
    _headingDeg = _manualHeadingDeg;

    unawaited(scheduleSvc.ensureLoaded());
    CustomDzikirService.instance.itemsNotifier
        .addListener(_onCustomDzikirChanged);
    unawaited(CustomDzikirService.instance.ensureLoaded());
    unawaited(TasbihSoundHelper.instance.ensureLoaded().then((_) {
      final preset = _activeTasbihPreset;
      return TasbihSoundHelper.instance.preloadDzikir(
        dzikirId: preset.id,
        arabic: preset.arabic,
        latin: preset.latin,
      );
    }));
    unawaited(_loadTasbihStats());
    unawaited(_initSensors());
    unawaited(_initRingRemote());
    _clockTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) setState(() => _now = DateTime.now());
    });
  }

  Future<void> _initRingRemote() async {
    final ring = PrayerRingRemoteService.instance;
    await ring.ensureLoaded();
    if (!mounted) return;
    await ring.registerConsumer(
      'sajadah_smart',
      onAction: _handleRingAction,
      maxDebounceMs: 180,
    );
  }

  void _handleRingAction(PrayerRingAction action, RingSignalEvent event) {
    if (!mounted) return;
    if (_tabIndex == 2) {
      if (_dzikirSubMode == 0) {
        final all = _allTasbihPresets;
        switch (action) {
          case PrayerRingAction.nextAyah:
            _incrementTasbih(fromVoice: false);
            break;
          case PrayerRingAction.prevAyah:
            _tasbihAutoNextTimer?.cancel();
            _playTasbihAudio(isUndo: true);
            if (_tasbihCount > 0) {
              setState(() => _tasbihCount--);
            } else {
              setState(() {
                _tasbihIndex = (_tasbihIndex - 1 + all.length) % all.length;
                _tasbihCount = 0;
                _customTasbihTarget = null;
              });
              _syncDzikirMatcherForActive(resetAsr: true);
            }
            break;
          case PrayerRingAction.nextRakaat:
            _tasbihAutoNextTimer?.cancel();
            final int nextIdx = (_tasbihIndex + 1) % all.length;
            final nextPreset = all[nextIdx];
            _playTasbihAudio(
              isNextSwitch: true,
              dzikirId: nextPreset.id,
              speakArabic: nextPreset.arabic,
              speakLatin: nextPreset.latin,
            );
            setState(() {
              _tasbihIndex = nextIdx;
              _tasbihCount = 0;
              _customTasbihTarget = null;
            });
            _syncDzikirMatcherForActive(resetAsr: true);
            break;
          case PrayerRingAction.toggleMic:
            unawaited(_toggleVoiceDzikir());
            break;
          case PrayerRingAction.togglePlayerMode:
            unawaited(TasbihSoundHelper.instance.setVoiceEnabled(
              !TasbihSoundHelper.instance.isVoiceEnabled,
            ));
            if (mounted) setState(() {});
            break;
          case PrayerRingAction.toggleTalqin:
          case PrayerRingAction.toggleSambungAyat:
          case PrayerRingAction.toggleTajwid:
          case PrayerRingAction.toggleHideAyat:
          case PrayerRingAction.toggleTranslation:
          case PrayerRingAction.none:
            break;
        }
      } else {
        final items = _alMatsuratItems;
        switch (action) {
          case PrayerRingAction.nextAyah:
            _stepAlMatsuratForward();
            break;
          case PrayerRingAction.prevAyah:
            _stepAlMatsuratBackward();
            break;
          case PrayerRingAction.nextRakaat:
            if (items.isNotEmpty) {
              _playTasbihAudio(isNextSwitch: true);
              _selectAlMatsuratIndex((_alMatsuratIndex + 1) % items.length);
            }
            break;
          case PrayerRingAction.toggleMic:
            unawaited(_toggleVoiceDzikir());
            break;
          case PrayerRingAction.togglePlayerMode:
            unawaited(TasbihSoundHelper.instance.setVoiceEnabled(
              !TasbihSoundHelper.instance.isVoiceEnabled,
            ));
            if (mounted) setState(() {});
            break;
          case PrayerRingAction.toggleTalqin:
          case PrayerRingAction.toggleSambungAyat:
          case PrayerRingAction.toggleTajwid:
          case PrayerRingAction.toggleHideAyat:
          case PrayerRingAction.toggleTranslation:
          case PrayerRingAction.none:
            break;
        }
      }
      return;
    }

    if (_tabIndex == 1 &&
        (action == PrayerRingAction.nextAyah ||
            action == PrayerRingAction.nextRakaat)) {
      unawaited(LiveSholatScreen.show(context, initialSlot: _selectedSlot));
    }
  }

  Future<void> _initSensors() async {
    final compassSvc = QiblaCompassService.instance;
    final results = await Future.wait<bool>([
      compassSvc.isHardwareAvailable(),
      ProximitySensorService.instance.isAvailable(),
      AmbientLightSensorService.instance.isAvailable(),
    ]);
    if (!mounted) return;

    setState(() {
      _compassHardwareAvailable = results[0];
      _proxAvailable = results[1];
      _lightAvailable = results[2];
      _needsWebPermission = compassSvc.needsExplicitWebPermission;
    });

    if (_compassHardwareAvailable && !_needsWebPermission) {
      _startCompassStream();
    }
    if (_proxAvailable) {
      _startProximityTestStream();
    }
  }

  void _startCompassStream() {
    _compassSub?.cancel();
    _smoother.reset();
    _compassSub = QiblaCompassService.instance.watch().listen((reading) {
      if (!mounted) return;
      final smoothed = _smoother.push(reading.headingDeg);
      setState(() {
        _hasLiveCompassData = true;
        _headingDeg = smoothed;
        _pitchDeg = reading.pitchDeg;
        _rollDeg = reading.rollDeg;
        _compassAccuracy = reading.accuracy;
      });
      _checkAlignmentHaptic();
    });
  }

  void _startProximityTestStream() {
    _proxTestSub?.cancel();
    _proxTestSub = ProximitySensorService.instance.watch().listen((near) {
      if (!mounted) return;
      if (_proxNearTest != near) {
        setState(() => _proxNearTest = near);
        if (near && _tabIndex == 1) {
          unawaited(HapticFeedback.selectionClick());
        }
      }
    });
  }

  void _checkAlignmentHaptic() {
    final city = PrayerScheduleService.instance.cityNotifier.value;
    final qibla = QiblaMath.bearingDeg(city.latitude, city.longitude);
    final activeHeading = _effectiveHeading;
    final aligned = QiblaMath.isAlignedToQibla(activeHeading, qibla);
    if (aligned && !_wasAligned) {
      _wasAligned = true;
      _checkQiblaLocked = true;
      unawaited(HapticFeedback.heavyImpact());
      if (AppState.instance.isKidsMode && !_kidsQiblaXpAwarded) {
        _kidsQiblaXpAwarded = true;
        unawaited(AppState.instance.awardKidsProgress(xp: 10, coins: 5));
      }
    } else if (!aligned && _wasAligned) {
      _wasAligned = false;
    }
  }

  double get _effectiveHeading =>
      (_manualMode || !_hasLiveCompassData) ? _manualHeadingDeg : _headingDeg;

  Future<void> _activateWebCompassPermission() async {
    final granted = await QiblaCompassService.instance.requestWebPermission();
    if (!mounted) return;
    setState(() {
      _needsWebPermission = !granted;
    });
    if (granted) {
      _startCompassStream();
    } else {
      setState(() => _manualMode = true);
    }
  }

  Future<void> _detectGpsLocation() async {
    if (_requestingGps) return;
    setState(() => _requestingGps = true);
    final isId = AppState.instance.isIndonesian;
    final coords = await QiblaCompassService.instance.fetchWebGpsLocation();
    if (!mounted) return;
    setState(() => _requestingGps = false);

    if (coords != null) {
      await PrayerScheduleService.instance.setCustomGpsLocation(
        latitude: coords.lat,
        longitude: coords.lng,
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              isId
                  ? 'Lokasi GPS diperbarui: ${coords.lat.toStringAsFixed(3)}, ${coords.lng.toStringAsFixed(3)}'
                  : 'GPS updated: ${coords.lat.toStringAsFixed(3)}, ${coords.lng.toStringAsFixed(3)}',
            ),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            kIsWeb
                ? (isId
                    ? 'Izin GPS browser ditolak/tidak tersedia. Pilih kota Anda di daftar.'
                    : 'Browser GPS denied/unavailable. Pick your city below.')
                : (isId
                    ? 'Pilih kota Anda langsung dari daftar kota offline (bebas izin lokasi).'
                    : 'Pick your city directly from the offline city list.'),
          ),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  @override
  void dispose() {
    _tasbihStripCtrl.dispose();
    _compassSub?.cancel();
    _proxTestSub?.cancel();
    _clockTimer?.cancel();
    _tasbihBlinkTimer?.cancel();
    _tasbihAutoNextTimer?.cancel();
    _tasbihTargetVoiceTimer?.cancel();
    CustomDzikirService.instance.itemsNotifier
        .removeListener(_onCustomDzikirChanged);
    TasbihSoundHelper.instance.stopSpeaking();
    unawaited(
      PrayerRingRemoteService.instance.unregisterConsumer('sajadah_smart'),
    );
    unawaited(_stopVoiceDzikir());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: AppState.instance.tahfizKidsModeNotifier,
      builder: (context, isKids, _) => _buildScreen(context, isKids: isKids),
    );
  }

  Widget _buildScreen(BuildContext context, {required bool isKids}) {
    final app = AppState.instance;
    final bool midnightUi = !isKids && (_tabIndex == 0 || _tabIndex == 2);
    final bool isDark = midnightUi || (!isKids && app.isDarkMode);
    final bool isId = app.isIndonesian;

    final Color bg = isKids
        ? Colors.transparent
        : (midnightUi
            ? const Color(0xFF070D1F)
            : (isDark ? const Color(0xFF06120E) : const Color(0xFFF3FAF7)));
    final Color surface = isKids
        ? Colors.white.withValues(alpha: 0.96)
        : (midnightUi
            ? const Color(0xFF101B38)
            : (isDark ? const Color(0xFF0B1C16) : Colors.white));
    final Color textCol = isKids
        ? KidsToyboxTheme.inkDark
        : (isDark ? const Color(0xFFF8FAFC) : const Color(0xFF062C22));
    final Color subCol = isKids
        ? KidsToyboxTheme.inkMuted
        : (midnightUi
            ? const Color(0xFF94A3C8)
            : (isDark ? const Color(0xFF94A3B8) : const Color(0xFF475569)));
    const Color emerald = Color(0xFF10B981);
    const Color gold = Color(0xFFF59E0B);

    return ValueListenableBuilder<PrayerCityPreset>(
      valueListenable: PrayerScheduleService.instance.cityNotifier,
      builder: (context, city, _) {
        final double qiblaDeg =
            QiblaMath.bearingDeg(city.latitude, city.longitude);
        final double distKm = QiblaMath.distanceKm(city.latitude, city.longitude);
        final solar = QiblaMath.solarAzimuthAndElevation(
          city.latitude,
          city.longitude,
          _now.toUtc(),
        );
        final double? solarAzimuth =
            solar.elevationDeg > 2.0 ? solar.azimuthDeg : null;

        final Widget scaffold = Scaffold(
          backgroundColor: bg,
          body: SafeArea(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 680),
                child: Column(
                  children: [
                    // Header Bar
                    _buildHeader(
                      context,
                      city: city,
                      qiblaDeg: qiblaDeg,
                      isDark: isDark,
                      isId: isId,
                      isKids: isKids,
                      midnightUi: midnightUi,
                      surface: surface,
                      textCol: textCol,
                      subCol: subCol,
                      emerald: emerald,
                    ),

                    if (isKids)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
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

                    // Segmented 3-Tab Pill
                    Padding(
                      padding: const EdgeInsets.fromLTRB(14, 4, 14, 8),
                      child: Container(
                        padding: const EdgeInsets.all(4),
                        decoration: BoxDecoration(
                          color: midnightUi
                              ? const Color(0xFF0E1833)
                              : (isDark
                                  ? const Color(0xFF0B1C16)
                                  : Colors.white.withValues(alpha: 0.95)),
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(
                            color: isKids
                                ? const Color(0xFF7DD3FC)
                                : (midnightUi
                                    ? const Color(0xFF283A6B)
                                        .withValues(alpha: 0.72)
                                    : (isDark
                                        ? Colors.white.withValues(alpha: 0.10)
                                        : emerald.withValues(alpha: 0.18))),
                            width: isKids ? 1.5 : 1.0,
                          ),
                        ),
                        child: Row(
                          children: [
                            _segmentTab(
                              key: const ValueKey('sajadah_tab_kiblat'),
                              index: 0,
                              icon: Icons.explore_rounded,
                              label: isKids
                                  ? (isId ? 'Kiblat' : 'Qibla')
                                  : (isId ? 'Kiblat' : 'Qibla'),
                              isDark: isDark,
                              emerald: isKids
                                  ? const Color(0xFF0284C7)
                                  : (midnightUi
                                      ? const Color(0xFF1D2F5E)
                                      : emerald),
                              textCol: textCol,
                              subCol: subCol,
                            ),
                            _segmentTab(
                              key: const ValueKey('sajadah_tab_live'),
                              index: 1,
                              icon: Icons.sensors_rounded,
                              label: isKids
                                  ? (isId ? 'Misi Sholat' : 'Smart Mat')
                                  : (isId ? 'Sajadah Pintar' : 'Smart Mat'),
                              isDark: isDark,
                              emerald: emerald,
                              textCol: textCol,
                              subCol: subCol,
                            ),
                            _segmentTab(
                              key: const ValueKey('sajadah_tab_dzikir'),
                              index: 2,
                              icon: isKids
                                  ? Icons.bubble_chart_rounded
                                  : Icons.fingerprint_rounded,
                              label: isKids
                                  ? (isId ? 'Tasbih Pop' : 'Tasbih Pop')
                                  : 'Tasbih',
                              isDark: isDark,
                              emerald: isKids
                                  ? const Color(0xFFDB2777)
                                  : (midnightUi
                                      ? const Color(0xFF1D2F5E)
                                      : emerald),
                              textCol: textCol,
                              subCol: subCol,
                            ),
                          ],
                        ),
                      ),
                    ),

                    // Active Tab Content
                    Expanded(
                      child: IndexedStack(
                        index: _tabIndex,
                        children: [
                          _buildCompassTab(
                            context,
                            city: city,
                            qiblaDeg: qiblaDeg,
                            distKm: distKm,
                            solarAzimuth: solarAzimuth,
                            isDark: isDark,
                            isId: isId,
                            isKids: isKids,
                            surface: surface,
                            textCol: textCol,
                            subCol: subCol,
                            emerald: emerald,
                            gold: gold,
                          ),
                          _buildLiveMatTab(
                            context,
                            city: city,
                            qiblaDeg: qiblaDeg,
                            isDark: isDark,
                            isId: isId,
                            isKids: isKids,
                            surface: surface,
                            textCol: textCol,
                            subCol: subCol,
                            emerald: emerald,
                            gold: gold,
                          ),
                          _buildTasbihAndChecklistTab(
                            context,
                            isDark: isDark,
                            isId: isId,
                            isKids: isKids,
                            surface: surface,
                            textCol: textCol,
                            subCol: subCol,
                            emerald: emerald,
                            gold: gold,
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

        return isKids ? KidsToyboxBackdrop(child: scaffold) : scaffold;
      },
    );
  }

  Widget _buildHeader(
    BuildContext context, {
    required PrayerCityPreset city,
    required double qiblaDeg,
    required bool isDark,
    required bool isId,
    required bool isKids,
    required bool midnightUi,
    required Color surface,
    required Color textCol,
    required Color subCol,
    required Color emerald,
  }) {
    final String headerTitle = isKids
        ? (isId ? 'Petualangan Sajadah' : 'Smart Mat Quest')
        : (_tabIndex == 0
            ? (isId ? 'Kiblat' : 'Qibla')
            : (_tabIndex == 2
                ? 'Tasbih'
                : (isId ? 'Sajadah Smart' : 'Smart Sajadah')));
    final String headerSubtitle = isKids
        ? (isId
            ? 'Kompas Kiblat • Sensor Sujud • Tasbih'
            : 'Qibla Compass • Sujud Sensor • Tasbih')
        : (_tabIndex == 0
            ? (isId
                ? 'Temukan arah Ka\'bah'
                : 'Find the direction of the Kaaba')
            : (_tabIndex == 2
                ? (isId
                    ? 'Dzikir Digital • Suara Qari • Remote'
                    : 'Digital Dhikr • Qari Voice • Remote')
                : (isId
                    ? 'Kompas Kiblat • Sensor Sujud • Tasbih'
                    : 'Qibla Compass • Sujud Sensor • Tasbih')));

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 14, 4),
      child: Row(
        children: [
          if (isKids)
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: Kids3DCircleButton(
                icon: Icons.arrow_back_rounded,
                palette: KidsToyboxTheme.sky,
                size: 36,
                iconSize: 18,
                onTap: () {
                  if (Navigator.of(context).canPop()) {
                    Navigator.of(context).pop();
                  }
                },
              ),
            )
          else if (midnightUi)
            Padding(
              padding: const EdgeInsets.only(right: 10),
              child: InkWell(
                borderRadius: BorderRadius.circular(999),
                onTap: () {
                  if (Navigator.of(context).canPop()) {
                    Navigator.of(context).pop();
                  }
                },
                child: Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: const Color(0xFF142142),
                    border: Border.all(
                      color: const Color(0xFF2B3E70).withValues(alpha: 0.75),
                    ),
                  ),
                  child: const Icon(
                    Icons.arrow_back_rounded,
                    color: Colors.white,
                    size: 19,
                  ),
                ),
              ),
            )
          else
            IconButton(
              onPressed: () {
                if (Navigator.of(context).canPop()) {
                  Navigator.of(context).pop();
                }
              },
              icon: Icon(Icons.arrow_back_rounded, color: textCol),
            ),
          const SizedBox(width: 2),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  headerTitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: textCol,
                    fontSize: 18,
                    fontWeight: FontWeight.w900,
                    height: 1.15,
                  ),
                ),
                Text(
                  headerSubtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: subCol,
                    fontSize: 11.2,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 6),
          ValueListenableBuilder<PrayerRingInputMode>(
            valueListenable: PrayerRingRemoteService.instance.inputModeNotifier,
            builder: (context, ringMode, _) {
              final bool ringActive = ringMode.ringActive;
              final Color ringColor = midnightUi
                  ? (ringActive
                      ? const Color(0xFF34D399)
                      : const Color(0xFFFBBF24))
                  : (ringActive ? emerald : const Color(0xFF0EA5E9));
              return InkWell(
                key: const ValueKey('sajadah_header_ring_btn'),
                borderRadius: BorderRadius.circular(14),
                onTap: () => unawaited(
                  showPrayerRingRemoteSheet(
                    context,
                    forceDark: isDark,
                    initialTestContext: _tabIndex == 2
                        ? PrayerRingTestContext.dzikir
                        : PrayerRingTestContext.sajadah,
                  ),
                ),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                  decoration: BoxDecoration(
                    color: ringColor.withValues(
                      alpha: ringActive
                          ? (isDark ? 0.22 : 0.14)
                          : (isDark ? 0.12 : 0.08),
                    ),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: ringColor.withValues(
                        alpha: ringActive ? 0.55 : 0.28,
                      ),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        ringActive
                            ? Icons.bluetooth_connected_rounded
                            : Icons.bluetooth_rounded,
                        size: 14.5,
                        color: ringColor,
                      ),
                      const SizedBox(width: 3),
                      Text(
                        'Ring',
                        style: TextStyle(
                          color: textCol,
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
          const SizedBox(width: 6),
          InkWell(
            key: const ValueKey('sajadah_location_chip'),
            borderRadius: BorderRadius.circular(14),
            onTap: () => _showLocationPickerSheet(context, city, isDark, isId),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: emerald.withValues(alpha: isDark ? 0.16 : 0.11),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: emerald.withValues(alpha: isDark ? 0.42 : 0.30),
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    city.id == 'gps_custom'
                        ? Icons.gps_fixed_rounded
                        : Icons.location_on_rounded,
                    size: 14.5,
                    color: emerald,
                  ),
                  const SizedBox(width: 4),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 112),
                    child: Text(
                      '${city.name} • ${qiblaDeg.round()}°',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: textCol,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  const SizedBox(width: 2),
                  Icon(Icons.arrow_drop_down_rounded, size: 16, color: emerald),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _segmentTab({
    Key? key,
    required int index,
    required IconData icon,
    required String label,
    required bool isDark,
    required Color emerald,
    required Color textCol,
    required Color subCol,
  }) {
    final bool selected = _tabIndex == index;
    return Expanded(
      child: GestureDetector(
        key: key,
        behavior: HitTestBehavior.opaque,
        onTap: () {
          if (index != 2 && _voiceDzikirActive) {
            unawaited(_stopVoiceDzikir());
          }
          setState(() => _tabIndex = index);
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 9),
          decoration: BoxDecoration(
            gradient: selected
                ? const LinearGradient(
                    colors: [Color(0xFF10B981), Color(0xFF059669)],
                  )
                : null,
            borderRadius: BorderRadius.circular(12),
          ),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  icon,
                  size: 15.5,
                  color: selected ? Colors.white : subCol,
                ),
                const SizedBox(width: 5),
                Text(
                  label,
                  style: TextStyle(
                    color: selected ? Colors.white : textCol,
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ===========================================================================
  // TAB 1: KOMPAS KIBLAT
  // ===========================================================================
  Widget _buildCompassTab(
    BuildContext context, {
    required PrayerCityPreset city,
    required double qiblaDeg,
    required double distKm,
    required double? solarAzimuth,
    required bool isDark,
    required bool isId,
    required bool isKids,
    required Color surface,
    required Color textCol,
    required Color subCol,
    required Color emerald,
    required Color gold,
  }) {
    final double activeHeading = _effectiveHeading;
    final double delta = QiblaMath.shortestAngleDelta(activeHeading, qiblaDeg);
    final bool isAligned = QiblaMath.isAlignedToQibla(activeHeading, qiblaDeg);
    final bool showManualSlider = _manualMode || !_hasLiveCompassData;
    final bool isTilted = _hasLiveCompassData &&
        !_manualMode &&
        (_pitchDeg.abs() > 12 || _rollDeg.abs() > 12);

    final int signedHeading = activeHeading > 180
        ? (activeHeading - 360).round()
        : activeHeading.round();

    final String guideText = isAligned
        ? (isKids
            ? (isId
                ? '🎉 KETEMU KA\'BAH! +10 XP — Hamparkan Sajadah'
                : '🎉 FOUND KAABA! +10 XP — Lay Down Mat')
            : (isId
                ? 'TEPAT ARAH KIBLAT ✨'
                : 'ALIGNED WITH QIBLA ✨'))
        : (delta > 0
            ? (isId
                ? 'Mencari Kiblat • Kanan ${delta.abs().round()}°'
                : 'Finding Qibla • Turn Right ${delta.abs().round()}°')
            : (isId
                ? 'Mencari Kiblat • Kiri ${delta.abs().round()}°'
                : 'Finding Qibla • Turn Left ${delta.abs().round()}°'));

    final hijri = HijriDate.fromGregorian(
      _now,
      dayOffset: AdhanClockService.instance.settingsNotifier.value.hijriDayOffset,
    );
    final snap = PrayerScheduleService.instance.computeSchedule(now: _now);

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(14, 4, 14, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (isKids) ...[
            KidsDashedCard(
              key: const ValueKey('qibla_kids_quest_banner'),
              backgroundColor: isAligned
                  ? const Color(0xFFDCFCE7)
                  : const Color(0xFFFFFBF0),
              borderColor: isAligned
                  ? const Color(0xFF22C55E)
                  : const Color(0xFFF59E0B),
              outerBorderColor: isAligned
                  ? const Color(0xFF86EFAC)
                  : const Color(0xFFFDE68A),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              child: Row(
                children: [
                  KidsMascot(
                    type: KidsMascotType.hufiExplorer,
                    mood: isAligned
                        ? KidsMascotMood.happy
                        : KidsMascotMood.idle,
                    size: 46,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          isId
                              ? '🧭 Temukan Arah Ka\'bah!'
                              : '🧭 Find the Kaaba Direction!',
                          style: const TextStyle(
                            color: KidsToyboxTheme.inkDark,
                            fontSize: 13.5,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          guideText,
                          key: const ValueKey('qibla_alignment_banner'),
                          style: TextStyle(
                            color: isAligned
                                ? const Color(0xFF15803D)
                                : const Color(0xFFB45309),
                            fontSize: 12.2,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            Center(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final double dialSize =
                      (MediaQuery.sizeOf(context).width - 64).clamp(220.0, 290.0);
                  return GestureDetector(
                    onHorizontalDragUpdate: showManualSlider
                        ? (d) {
                            setState(() {
                              _manualHeadingDeg = QiblaMath.normalizeDeg(
                                  _manualHeadingDeg - d.delta.dx * 0.8);
                            });
                            _checkAlignmentHaptic();
                          }
                        : null,
                    child: QiblaCompassDial(
                      headingDeg: activeHeading,
                      qiblaBearingDeg: qiblaDeg,
                      pitchDeg: _pitchDeg,
                      rollDeg: _rollDeg,
                      solarAzimuthDeg: solarAzimuth,
                      isAligned: isAligned,
                      isDark: isDark,
                      isIndonesian: isId,
                      size: dialSize,
                    ),
                  );
                },
              ),
            ),
          ] else ...[
            // Midnight-Sapphire Panoramic Sanctuary Qibla Stage
            Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(26),
                border: Border.all(
                  color: isAligned
                      ? const Color(0xFF34D399).withValues(alpha: 0.70)
                      : const Color(0xFFFDE68A).withValues(alpha: 0.24),
                  width: 1.25,
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.45),
                    blurRadius: 24,
                    offset: const Offset(0, 10),
                  ),
                ],
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(25),
                child: Stack(
                  children: [
                    // 1. Original Procedural Sanctuary Night Panorama Backdrop
                    Positioned.fill(
                      child: RepaintBoundary(
                        child: CustomPaint(
                          painter: MiPraySkyHorizonPainter(
                            now: _now,
                            snapshot: snap,
                            theme: AdhanSceneTheme.cakrawalaHaram,
                            ambientPhase: 0.35,
                          ),
                        ),
                      ),
                    ),
                    // Deep indigo-slate vignette scrim for crisp compass contrast
                    Positioned.fill(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              const Color(0xD90A142E),
                              const Color(0x660B1530),
                              const Color(0xAA081126),
                              const Color(0xEE070E20),
                            ],
                            stops: const [0.0, 0.34, 0.72, 1.0],
                          ),
                        ),
                      ),
                    ),

                    // 2. Foreground Qibla Stage Content
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
                      child: Column(
                        children: [
                          // Hijri (left) & Gregorian (right) Date Row
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      hijri.format(isId: isId),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontFamily: 'cairo',
                                        color: Colors.white,
                                        fontSize: 13.5,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                    Text(
                                      _weekdayLabel(_now, isId: isId),
                                      style: TextStyle(
                                        fontFamily: 'cairo',
                                        color: Colors.white.withValues(alpha: 0.62),
                                        fontSize: 11,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 8),
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  Text(
                                    _gregorianShortDate(_now, isId: isId),
                                    style: const TextStyle(
                                      fontFamily: 'cairo',
                                      color: Colors.white,
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                  Text(
                                    isId ? 'Masehi' : 'Gregorian',
                                    style: TextStyle(
                                      fontFamily: 'cairo',
                                      color: Colors.white.withValues(alpha: 0.62),
                                      fontSize: 11,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),

                          const SizedBox(height: 12),

                          // Floating Status Pill (ValueKey preserved for tests!)
                          AnimatedContainer(
                            key: const ValueKey('qibla_alignment_banner'),
                            duration: const Duration(milliseconds: 220),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 7,
                            ),
                            decoration: BoxDecoration(
                              color: isAligned
                                  ? const Color(0xCC064E3B)
                                  : const Color(0xD90E1B3A),
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(
                                color: isAligned
                                    ? const Color(0xFF34D399)
                                    : const Color(0xFF3B508A)
                                        .withValues(alpha: 0.75),
                                width: isAligned ? 1.4 : 1.0,
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Container(
                                  width: 8,
                                  height: 8,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: isAligned
                                        ? const Color(0xFF34D399)
                                        : const Color(0xFFFBBF24),
                                    boxShadow: [
                                      BoxShadow(
                                        color: (isAligned
                                                ? const Color(0xFF34D399)
                                                : const Color(0xFFFBBF24))
                                            .withValues(alpha: 0.75),
                                        blurRadius: 6,
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Flexible(
                                  child: Text(
                                    guideText,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontFamily: 'cairo',
                                      color: Colors.white,
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),

                          const SizedBox(height: 18),

                          // Frosted Smoked-Glass Circular Compass Dial
                          Center(
                            child: LayoutBuilder(
                              builder: (context, constraints) {
                                final double dialSize =
                                    (MediaQuery.sizeOf(context).width - 84)
                                        .clamp(220.0, 272.0);
                                return GestureDetector(
                                  onHorizontalDragUpdate: showManualSlider
                                      ? (d) {
                                          setState(() {
                                            _manualHeadingDeg =
                                                QiblaMath.normalizeDeg(
                                              _manualHeadingDeg -
                                                  d.delta.dx * 0.8,
                                            );
                                          });
                                          _checkAlignmentHaptic();
                                        }
                                      : null,
                                  child: MiPrayFrostedQiblaCompass(
                                    headingDeg: activeHeading,
                                    qiblaBearingDeg: qiblaDeg,
                                    solarAzimuthDeg: solarAzimuth,
                                    isAligned: isAligned,
                                    size: dialSize,
                                  ),
                                );
                              },
                            ),
                          ),

                          const SizedBox(height: 18),

                          // Bottom 3 Midnight-Glass Metric Cards (Qibla | Heading | Distance)
                          Row(
                            children: [
                              Expanded(
                                child: _qiblaGlassStatCard(
                                  value: '${qiblaDeg.toStringAsFixed(1)}°',
                                  label: isId ? 'Kiblat' : 'Qibla',
                                  highlight: true,
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: _qiblaGlassStatCard(
                                  value: '$signedHeading°',
                                  label: isId ? 'Arah HP' : 'Heading',
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: _qiblaGlassStatCard(
                                  value:
                                      '${_formatThousand(distKm.round())} km',
                                  label: isId ? 'Jarak' : 'Distance',
                                ),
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
          ],

          // Sensor Status / iOS Web Permission / Calibration / Manual Controls
          if (_needsWebPermission)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: gold,
                  foregroundColor: Colors.black,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                onPressed: _activateWebCompassPermission,
                icon: const Icon(Icons.sensors_rounded, size: 18),
                label: Text(
                  isId
                      ? 'Aktifkan Sensor Kompas (Safari/iOS)'
                      : 'Enable Compass Sensor',
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
            ),

          if (isTilted)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                decoration: BoxDecoration(
                  color: gold.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: gold.withValues(alpha: 0.4)),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.screen_rotation_alt_rounded,
                        size: 15, color: gold),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        isId
                            ? 'Ratakan HP mendatar di atas sajadah untuk akurasi maksimal'
                            : 'Hold phone flat above prayer mat for highest accuracy',
                        style: TextStyle(
                          color: textCol,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),

          const SizedBox(height: 10),

          // Mode Switch Row (Sensor Live vs Manual / Kalibrasi)
          Row(
            children: [
              Expanded(
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: surface,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: isKids
                          ? Colors.black.withValues(alpha: 0.06)
                          : const Color(0xFF283A6B).withValues(alpha: 0.65),
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        _hasLiveCompassData && !_manualMode
                            ? Icons.compass_calibration_rounded
                            : Icons.tune_rounded,
                        size: 16,
                        color: isKids ? emerald : const Color(0xFFFBBF24),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          _hasLiveCompassData && !_manualMode
                              ? (isId
                                  ? 'Sensor Kompas Aktif'
                                  : 'Live Compass Active')
                              : (isId
                                  ? 'Mode Putar Manual (Geser Kompas)'
                                  : 'Manual Dial Mode (Drag Compass)'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: textCol,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      if (_hasLiveCompassData)
                        TextButton(
                          style: TextButton.styleFrom(
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                            minimumSize: Size.zero,
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                          onPressed: () =>
                              setState(() => _manualMode = !_manualMode),
                          child: Text(
                            _manualMode
                                ? (isId ? 'Pakai Sensor' : 'Use Sensor')
                                : (isId ? 'Uji Manual' : 'Manual'),
                            style: TextStyle(
                              color: isKids ? emerald : const Color(0xFFFBBF24),
                              fontSize: 11.5,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              if (_hasLiveCompassData && !_manualMode) ...[
                const SizedBox(width: 8),
                InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: () => _showCalibrationDialog(context, isDark, isId),
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
                    decoration: BoxDecoration(
                      color: (_compassAccuracy <= 1 ? gold : surface)
                          .withValues(alpha: _compassAccuracy <= 1 ? 0.18 : 1.0),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: _compassAccuracy <= 1
                            ? gold
                            : const Color(0xFF283A6B).withValues(alpha: 0.65),
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.all_inclusive_rounded,
                          size: 16,
                          color: _compassAccuracy <= 1
                              ? gold
                              : const Color(0xFFFBBF24),
                        ),
                        const SizedBox(width: 4),
                        Text(
                          isId ? 'Kalibrasi' : 'Calibrate',
                          style: TextStyle(
                            color: textCol,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ],
          ),

          if (showManualSlider) ...[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
              decoration: BoxDecoration(
                color: surface,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: isKids
                      ? emerald.withValues(alpha: 0.18)
                      : const Color(0xFF283A6B).withValues(alpha: 0.65),
                ),
              ),
              child: Column(
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          isId
                              ? 'Arah HP: ${activeHeading.round()}° (${QiblaMath.cardinalDirection(activeHeading, isId: isId)})'
                              : 'Heading: ${activeHeading.round()}° (${QiblaMath.cardinalDirection(activeHeading, isId: isId)})',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: textCol,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      GestureDetector(
                        key: const ValueKey('qibla_snap_align_btn'),
                        onTap: () {
                          setState(() {
                            _manualHeadingDeg = qiblaDeg;
                          });
                          _checkAlignmentHaptic();
                        },
                        child: Text(
                          isId ? 'Tepat Kiblat' : 'Align Now',
                          style: TextStyle(
                            color: isKids ? emerald : const Color(0xFFFBBF24),
                            fontSize: 11.5,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ),
                    ],
                  ),
                  Slider(
                    key: const ValueKey('qibla_manual_slider'),
                    value: _manualHeadingDeg.clamp(0.0, 359.9),
                    min: 0.0,
                    max: 359.9,
                    activeColor: isAligned ? emerald : gold,
                    onChanged: (v) {
                      setState(() => _manualHeadingDeg = v);
                      _checkAlignmentHaptic();
                    },
                  ),
                ],
              ),
            ),
          ],

          const SizedBox(height: 12),

          // Primary CTA to Launch Sajadah Pintar
          SizedBox(
            height: 48,
            child: ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor:
                    isKids ? emerald : const Color(0xFF1A2D5A),
                foregroundColor: Colors.white,
                elevation: 0,
                side: isKids
                    ? null
                    : BorderSide(
                        color: const Color(0xFFFDE68A).withValues(alpha: 0.40),
                      ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
              ),
              onPressed: () => setState(() => _tabIndex = 1),
              icon: Icon(
                Icons.sensors_rounded,
                size: 19,
                color: isKids ? Colors.white : const Color(0xFFFBBF24),
              ),
              label: Text(
                isId
                    ? 'Lanjut Mulai Sajadah Pintar →'
                    : 'Continue to Smart Prayer Mat →',
                style: const TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _qiblaGlassStatCard({
    required String value,
    required String label,
    bool highlight = false,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 11),
      decoration: BoxDecoration(
        color: const Color(0xCC111D3B),
        borderRadius: BorderRadius.circular(15),
        border: Border.all(
          color: highlight
              ? const Color(0xFFFDE68A).withValues(alpha: 0.35)
              : const Color(0xFF2B3E70).withValues(alpha: 0.65),
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontFamily: 'cairo',
              color: highlight ? const Color(0xFFFDE68A) : Colors.white,
              fontSize: 15.5,
              fontWeight: FontWeight.w900,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontFamily: 'cairo',
              color: Colors.white.withValues(alpha: 0.62),
              fontSize: 11,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }

  String _weekdayLabel(DateTime dt, {required bool isId}) {
    const idDays = [
      'Senin',
      'Selasa',
      'Rabu',
      'Kamis',
      'Jumat',
      'Sabtu',
      'Minggu',
    ];
    const enDays = [
      'Monday',
      'Tuesday',
      'Wednesday',
      'Thursday',
      'Friday',
      'Saturday',
      'Sunday',
    ];
    final idx = (dt.weekday - 1).clamp(0, 6);
    return isId ? idDays[idx] : enDays[idx];
  }

  String _gregorianShortDate(DateTime dt, {required bool isId}) {
    const idMonths = [
      'Januari',
      'Februari',
      'Maret',
      'April',
      'Mei',
      'Juni',
      'Juli',
      'Agustus',
      'September',
      'Oktober',
      'November',
      'Desember',
    ];
    const enMonths = [
      'January',
      'February',
      'March',
      'April',
      'May',
      'June',
      'July',
      'August',
      'September',
      'October',
      'November',
      'December',
    ];
    final m = (dt.month - 1).clamp(0, 11);
    return '${dt.day} ${isId ? idMonths[m] : enMonths[m]} ${dt.year}';
  }

  // ===========================================================================
  // TAB 2: SAJADAH PINTAR (LIVE SHOLAT OLED & SENSOR TEST)
  // ===========================================================================
  Widget _buildLiveMatTab(
    BuildContext context, {
    required PrayerCityPreset city,
    required double qiblaDeg,
    required bool isDark,
    required bool isId,
    required bool isKids,
    required Color surface,
    required Color textCol,
    required Color subCol,
    required Color emerald,
    required Color gold,
  }) {
    final snap = PrayerScheduleService.instance.computeSchedule(
      now: _now,
      city: city,
    );
    final int selectedRakaat = LiveSholatPlan.rakaatCountFor(_selectedSlot);

    return ValueListenableBuilder<Set<PrayerSlotKind>>(
      valueListenable: PrayerScheduleService.instance.completedTodayNotifier,
      builder: (context, completedSet, _) {
        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Interactive Placement & Live Sensor Readiness Card
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: surface,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: _proxNearTest
                        ? emerald
                        : (isDark
                            ? Colors.white.withValues(alpha: 0.10)
                            : emerald.withValues(alpha: 0.22)),
                    width: _proxNearTest ? 1.8 : 1.0,
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 48,
                          height: 48,
                          decoration: BoxDecoration(
                            gradient: const LinearGradient(
                              colors: [Color(0xFF10B981), Color(0xFF047857)],
                            ),
                            borderRadius: BorderRadius.circular(14),
                          ),
                          alignment: Alignment.center,
                          child: const PrayerPostureAvatar(
                            posture: SholatPosture.sujud1,
                            size: 38,
                            accentColor: Color(0xFFFDE047),
                            figureColor: Colors.white,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                isId
                                    ? 'Letakkan HP di Ujung Depan Sajadah'
                                    : 'Place Phone at Front of Prayer Mat',
                                style: TextStyle(
                                  color: textCol,
                                  fontSize: 13.8,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                isId
                                    ? 'Jarak 15–30 cm dari tempat sujud agar sensor dahi & mikrofon AI membaca otomatis.'
                                    : 'Keep 15–30 cm ahead of your sujud spot for automatic sensor & AI tracking.',
                                style: TextStyle(
                                  color: subCol,
                                  fontSize: 11.2,
                                  height: 1.3,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        _sensorStatusChip(
                          icon: Icons.mic_rounded,
                          label: isId ? 'AI Suara Offline' : 'Offline AI Voice',
                          active: true,
                          isDark: isDark,
                          emerald: emerald,
                          gold: gold,
                          textCol: textCol,
                        ),
                        _sensorStatusChip(
                          icon: Icons.sensors_rounded,
                          label: _proxAvailable
                              ? (_proxNearTest
                                  ? (isId ? 'SUJUD TERDETEKSI ✓' : 'SUJUD DETECTED ✓')
                                  : (isId ? 'Uji Proximity: Dekatkan Tangan' : 'Proximity Ready'))
                              : (isId ? 'Mode AI + Timer' : 'AI + Timer Fallback'),
                          active: _proxAvailable || _lightAvailable,
                          highlighted: _proxNearTest,
                          isDark: isDark,
                          emerald: emerald,
                          gold: gold,
                          textCol: textCol,
                        ),
                        _sensorStatusChip(
                          icon: Icons.explore_rounded,
                          label: _checkQiblaLocked
                              ? (isId ? 'Kiblat Terkunci ✓' : 'Qibla Locked ✓')
                              : 'Kiblat ${qiblaDeg.round()}°',
                          active: _checkQiblaLocked,
                          isDark: isDark,
                          emerald: emerald,
                          gold: gold,
                          textCol: textCol,
                        ),
                      ],
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 14),

              // 5-Waktu Schedule & Prayer Picker
              Row(
                children: [
                  Expanded(
                    child: Text(
                      isId ? 'Pilih Sholat (${city.name})' : 'Select Prayer (${city.name})',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: textCol,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: emerald.withValues(alpha: isDark ? 0.16 : 0.10),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      '${snap.nextSlot.label(isId: isId)} • ${snap.formatCountdown(isId: isId)}',
                      style: TextStyle(
                        color: emerald,
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),

              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: surface,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(
                    color: isDark
                        ? Colors.white.withValues(alpha: 0.08)
                        : Colors.black.withValues(alpha: 0.06),
                  ),
                ),
                child: Column(
                  children: _fiveWaktu.map((slot) {
                    final bool sel = slot == _selectedSlot;
                    final bool done = completedSet.contains(slot);
                    final int rakaat = LiveSholatPlan.rakaatCountFor(slot);
                    final String timeStr =
                        PrayerScheduleSnapshot.formatHm(snap.timeForSlot(slot));
                    return InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: () => setState(() => _selectedSlot = slot),
                      child: Container(
                        margin: const EdgeInsets.symmetric(vertical: 2.5),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 9),
                        decoration: BoxDecoration(
                          color: sel
                              ? emerald.withValues(alpha: isDark ? 0.20 : 0.12)
                              : Colors.transparent,
                          borderRadius: BorderRadius.circular(12),
                          border: sel
                              ? Border.all(color: emerald.withValues(alpha: 0.55))
                              : null,
                        ),
                        child: Row(
                          children: [
                            Icon(
                              sel
                                  ? Icons.radio_button_checked_rounded
                                  : Icons.radio_button_off_rounded,
                              size: 18,
                              color: sel ? emerald : subCol,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                '${slot.label(isId: isId)} ($rakaat Rakaat)',
                                style: TextStyle(
                                  color: textCol,
                                  fontSize: 13,
                                  fontWeight:
                                      sel ? FontWeight.w900 : FontWeight.w700,
                                ),
                              ),
                            ),
                            Text(
                              timeStr,
                              style: TextStyle(
                                color: sel ? emerald : subCol,
                                fontSize: 12.5,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(width: 10),
                            GestureDetector(
                              onTap: () => unawaited(
                                PrayerScheduleService.instance
                                    .toggleSlotCompleted(slot),
                              ),
                              child: Icon(
                                done
                                    ? Icons.check_circle_rounded
                                    : Icons.check_circle_outline_rounded,
                                size: 20,
                                color: done ? emerald : subCol.withValues(alpha: 0.5),
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  }).toList(),
                ),
              ),

              const SizedBox(height: 14),

              // Primary Launch Button for Live Sholat OLED
              if (isKids)
                Kids3DButton(
                  key: const ValueKey('sajadah_start_live_btn'),
                  palette: KidsToyboxTheme.green,
                  showSparkle: true,
                  borderRadius: 18,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 14,
                  ),
                  onTap: () {
                    unawaited(
                      LiveSholatScreen.show(context, initialSlot: _selectedSlot),
                    );
                  },
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Icon(
                        Icons.rocket_launch_rounded,
                        color: Colors.white,
                        size: 20,
                      ),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          isId
                              ? 'Mulai Sholat Pintar! • ${_selectedSlot.label(isId: true)} (${selectedRakaat}R)'
                              : 'Start Smart Prayer! • ${_selectedSlot.label(isId: false)} (${selectedRakaat}R)',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 14.5,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ),
                    ],
                  ),
                )
              else
                SizedBox(
                  height: 54,
                  child: ElevatedButton.icon(
                    key: const ValueKey('sajadah_start_live_btn'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: emerald,
                      foregroundColor: Colors.white,
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                    ),
                    onPressed: () {
                      unawaited(
                        LiveSholatScreen.show(
                            context, initialSlot: _selectedSlot),
                      );
                    },
                    icon: const Icon(Icons.play_arrow_rounded, size: 24),
                    label: Text(
                      isId
                          ? 'Mulai Sajadah Pintar • ${_selectedSlot.label(isId: true)} (${selectedRakaat}R)'
                          : 'Start Smart Mat • ${_selectedSlot.label(isId: false)} (${selectedRakaat}R)',
                      style: const TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                ),

              const SizedBox(height: 12),

              // Quick Complementary Sholat Modes
              Row(
                children: [
                  Expanded(
                    child: _secondaryActionCard(
                      icon: Icons.accessibility_new_rounded,
                      accent: gold,
                      title: isId ? 'Panduan Otonom' : 'Sholat Tutor',
                      subtitle: isId ? 'Animasi + Bacaan' : 'Postures + Audio',
                      surface: surface,
                      textCol: textCol,
                      subCol: subCol,
                      isDark: isDark,
                      onTap: () => unawaited(SholatTutorScreen.show(context)),
                    ),
                  ),
                  if (widget.onOpenImamMode != null) ...[
                    const SizedBox(width: 10),
                    Expanded(
                      child: _secondaryActionCard(
                        icon: Icons.mosque_rounded,
                        accent: const Color(0xFF0EA5E9),
                        title: isId ? 'Mode Imam' : 'Imam Mode',
                        subtitle: isId ? 'Teleprompter Ayat' : 'Ayah Teleprompter',
                        surface: surface,
                        textCol: textCol,
                        subCol: subCol,
                        isDark: isDark,
                        onTap: () {
                          if (Navigator.of(context).canPop()) {
                            Navigator.of(context).pop();
                          }
                          widget.onOpenImamMode!();
                        },
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),
        );
      },
    );
  }

  // ===========================================================================
  // TAB 3: DZIKIR TASBIH HAPTIC & CHECKLIST KHUSYUK
  // ===========================================================================
  Widget _buildTasbihAndChecklistTab(
    BuildContext context, {
    required bool isDark,
    required bool isId,
    required bool isKids,
    required Color surface,
    required Color textCol,
    required Color subCol,
    required Color emerald,
    required Color gold,
  }) {
    final allPresets = _allTasbihPresets;
    final int safeIndex = _tasbihIndex.clamp(0, allPresets.length - 1);
    final preset = allPresets[safeIndex];
    final int target = _effectiveTasbihTarget(preset);
    final bool doneTarget = _tasbihCount >= target;
    final int setNumber = ((safeIndex - 1).clamp(0, 2)) + 1;

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(14, 4, 14, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Top Segmented Bar: Tasbih | Progres | Target | Ma'tsurat
          Container(
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              color: isKids ? surface : const Color(0xFF0E1833),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: isKids
                    ? emerald.withValues(alpha: 0.16)
                    : const Color(0xFF283A6B).withValues(alpha: 0.72),
              ),
            ),
            child: Row(
              children: [
                _tasbihSubTab(
                  key: const ValueKey('sajadah_submode_tasbih'),
                  selected: _dzikirSubMode == 0,
                  icon: Icons.grain_rounded,
                  label: 'Tasbih',
                  isKids: isKids,
                  emerald: emerald,
                  textCol: textCol,
                  subCol: subCol,
                  onTap: () {
                    if (_dzikirSubMode == 0) return;
                    _unbindAlMatsuratQuranEngine();
                    setState(() => _dzikirSubMode = 0);
                    if (_voiceDzikirActive) {
                      AppState.instance.onTasbihAsrTranscript =
                          _onTasbihAsrTranscript;
                      AppState.instance.isTasbihAsrListening = true;
                    }
                    _syncDzikirMatcherForActive(resetAsr: true);
                  },
                ),
                if (!isKids) ...[
                  _tasbihSubTab(
                    selected: _dzikirSubMode == 2,
                    icon: Icons.show_chart_rounded,
                    label: isId ? 'Progres' : 'Progress',
                    isKids: false,
                    emerald: emerald,
                    textCol: textCol,
                    subCol: subCol,
                    onTap: () {
                      if (_dzikirSubMode == 2) return;
                      _unbindAlMatsuratQuranEngine();
                      setState(() => _dzikirSubMode = 2);
                    },
                  ),
                  _tasbihSubTab(
                    selected: _dzikirSubMode == 3,
                    icon: Icons.track_changes_rounded,
                    label: isId ? 'Target' : 'Goals',
                    isKids: false,
                    emerald: emerald,
                    textCol: textCol,
                    subCol: subCol,
                    onTap: () {
                      if (_dzikirSubMode == 3) return;
                      _unbindAlMatsuratQuranEngine();
                      setState(() => _dzikirSubMode = 3);
                    },
                  ),
                ],
                _tasbihSubTab(
                  key: const ValueKey('sajadah_submode_almatsurat'),
                  selected: _dzikirSubMode == 1,
                  icon: Icons.menu_book_rounded,
                  label: "Ma'tsurat",
                  isKids: isKids,
                  emerald: emerald,
                  textCol: textCol,
                  subCol: subCol,
                  onTap: () {
                    if (_dzikirSubMode == 1) return;
                    setState(() => _dzikirSubMode = 1);
                    if (_voiceDzikirActive &&
                        _currentAlMatsuratItem.isQuranPassage) {
                      AppState.instance.isTasbihAsrListening = false;
                      AppState.instance.onTasbihAsrTranscript = null;
                      unawaited(
                        _bindAlMatsuratQuranEngine(_currentAlMatsuratItem),
                      );
                    } else {
                      if (_voiceDzikirActive) {
                        AppState.instance.onTasbihAsrTranscript =
                            _onTasbihAsrTranscript;
                        AppState.instance.isTasbihAsrListening = true;
                      }
                      _syncDzikirMatcherForActive(resetAsr: true);
                    }
                  },
                ),
              ],
            ),
          ),

          const SizedBox(height: 8),

          if (_dzikirSubMode == 1) ...[
            _buildAlMatsuratSection(
              isDark: isDark,
              isId: isId,
              surface: surface,
              textCol: textCol,
              subCol: subCol,
              emerald: emerald,
              gold: gold,
            ),
            const SizedBox(height: 12),
          ] else if (_dzikirSubMode == 2 && !isKids) ...[
            _buildTasbihProgressSubTab(isId: isId),
          ] else if (_dzikirSubMode == 3 && !isKids) ...[
            _buildTasbihGoalsSubTab(isId: isId),
          ] else ...[
            // 3 Compact Stat Chips Row (Today | Streak | All Time)
            if (!isKids) ...[
              Row(
                children: [
                  Expanded(
                    child: _tasbihStatChip(
                      icon: Icons.calendar_today_rounded,
                      value: '$_tasbihTodayCount',
                      label: isId ? 'hari ini' : 'today',
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: _tasbihStatChip(
                      icon: Icons.local_fire_department_rounded,
                      value: '$_tasbihStreakDays',
                      label: isId ? 'beruntun' : 'streak',
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: _tasbihStatChip(
                      icon: Icons.all_inclusive_rounded,
                      value: '$_tasbihAllTimeCount',
                      label: isId ? 'total' : 'all time',
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
            ],

            // Horizontal Scrollable Gold-Arabic Dhikr Selector Cards
            // Custom programs are pinned FIRST (newest first) + "+ Program" button
            // always visible on the right (in both Pro & Kids mode) with live badge!
            Builder(
              builder: (context) {
                final displayOrder = _tasbihDisplayOrder(allPresets);
                final int customCount =
                    CustomDzikirService.instance.itemsNotifier.value.length;
                return SizedBox(
                  height: isKids ? 44 : 62,
                  child: Row(
                    children: [
                      Expanded(
                        child: ListView.separated(
                          controller: _tasbihStripCtrl,
                          scrollDirection: Axis.horizontal,
                          itemCount: displayOrder.length,
                          separatorBuilder: (_, __) => const SizedBox(width: 8),
                          itemBuilder: (context, pos) {
                            final int i = displayOrder[pos];
                            final item = allPresets[i];
                            final bool sel = i == safeIndex;
                            if (isKids) {
                              return ChoiceChip(
                                label: Text(
                                  '${item.isCustom ? "✨ " : ""}${item.latin} (${item.target}×)',
                                ),
                                selected: sel,
                                selectedColor: item.isCustom
                                    ? const Color(0xFFE11D48)
                                    : emerald,
                                backgroundColor: surface,
                                labelStyle: TextStyle(
                                  color: sel ? Colors.white : textCol,
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w800,
                                ),
                                onSelected: (_) => _selectTasbihPreset(i),
                              );
                            }
                            return GestureDetector(
                              key: item.isCustom
                                  ? ValueKey('sajadah_tasbih_custom_card_${item.id}')
                                  : null,
                              onTap: () => _selectTasbihPreset(i),
                              onLongPress: item.isCustom
                                  ? () => _openCustomDzikirProgram(
                                        editItem: item.customItem,
                                      )
                                  : null,
                              child: AnimatedContainer(
                                duration: const Duration(milliseconds: 180),
                                width: 110,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: sel
                                      ? (item.isCustom
                                          ? const Color(0xFF33112B)
                                          : const Color(0xFF1A2C58))
                                      : (item.isCustom
                                          ? const Color(0xFF1E1129)
                                          : const Color(0xFF0E1833)),
                                  borderRadius: BorderRadius.circular(14),
                                  border: Border.all(
                                    color: sel
                                        ? (item.isCustom
                                            ? const Color(0xFFF43F5E)
                                            : const Color(0xFFFDE68A)
                                                .withValues(alpha: 0.65))
                                        : (item.isCustom
                                            ? const Color(0xFFE11D48)
                                                .withValues(alpha: 0.62)
                                            : const Color(0xFF283A6B)
                                                .withValues(alpha: 0.55)),
                                    width: sel ? 1.45 : 1.0,
                                  ),
                                ),
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Text(
                                      item.arabic,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      textDirection: TextDirection.rtl,
                                      style: TextStyle(
                                        fontFamily: 'HafsSmart',
                                        color: sel
                                            ? const Color(0xFFFDE68A)
                                            : const Color(0xFFD4A34A),
                                        fontSize: 14.5,
                                        height: 1.2,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Row(
                                      mainAxisAlignment: MainAxisAlignment.center,
                                      children: [
                                        if (item.isCustom) ...[
                                          Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 4,
                                              vertical: 0.5,
                                            ),
                                            margin: const EdgeInsets.only(right: 3),
                                            decoration: BoxDecoration(
                                              color: const Color(0xFFE11D48)
                                                  .withValues(alpha: 0.85),
                                              borderRadius:
                                                  BorderRadius.circular(6),
                                            ),
                                            child: Text(
                                              '${item.target}×',
                                              style: const TextStyle(
                                                fontFamily: 'cairo',
                                                color: Colors.white,
                                                fontSize: 8.5,
                                                fontWeight: FontWeight.w900,
                                              ),
                                            ),
                                          ),
                                        ],
                                        Flexible(
                                          child: Text(
                                            item.latin,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontFamily: 'cairo',
                                              color: sel
                                                  ? Colors.white
                                                  : Colors.white
                                                      .withValues(alpha: 0.68),
                                              fontSize: 10.5,
                                              fontWeight: sel
                                                  ? FontWeight.w800
                                                  : FontWeight.w600,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                      const SizedBox(width: 6),
                      Tooltip(
                        message: isId
                            ? 'Program Dzikir Sendiri (Ayat, Sholawat, Custom)'
                            : 'Program Custom Dhikr (Quran, Salawat, Custom)',
                        child: InkWell(
                          key: const ValueKey('sajadah_tasbih_add_custom_btn'),
                          borderRadius: BorderRadius.circular(14),
                          onTap: () => unawaited(_openCustomDzikirProgram()),
                          child: Container(
                            width: isKids ? 46 : 64,
                            height: isKids ? 40 : 62,
                            decoration: BoxDecoration(
                              gradient: const LinearGradient(
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                                colors: [Color(0xFF4C1130), Color(0xFF1D1E42)],
                              ),
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                color: const Color(0xFFFBBF24)
                                    .withValues(alpha: 0.72),
                                width: 1.25,
                              ),
                            ),
                            child: Stack(
                              alignment: Alignment.center,
                              children: [
                                Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Icon(
                                      Icons.add_rounded,
                                      color: const Color(0xFFFEF08A),
                                      size: isKids ? 18 : 20,
                                    ),
                                    if (!isKids)
                                      Text(
                                        isId ? 'Program' : 'Custom',
                                        maxLines: 1,
                                        style: const TextStyle(
                                          fontFamily: 'cairo',
                                          color: Color(0xFFFDE68A),
                                          fontSize: 9.5,
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                  ],
                                ),
                                if (customCount > 0)
                                  Positioned(
                                    top: 3,
                                    right: 4,
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 4.5,
                                        vertical: 1,
                                      ),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFFE11D48),
                                        borderRadius: BorderRadius.circular(999),
                                        border: Border.all(
                                          color: const Color(0xFFFDE68A),
                                          width: 0.8,
                                        ),
                                      ),
                                      child: Text(
                                        '$customCount',
                                        style: const TextStyle(
                                          fontFamily: 'cairo',
                                          color: Colors.white,
                                          fontSize: 8.5,
                                          fontWeight: FontWeight.w900,
                                          height: 1.1,
                                        ),
                                      ),
                                    ),
                                  ),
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

            const SizedBox(height: 8),

            // Active Dhikr Display + 33-Bead Luxury Tasbih Ring (Fits 1 Screen!)
            Container(
              padding: EdgeInsets.fromLTRB(
                12,
                isKids ? 14 : 10,
                12,
                isKids ? 14 : 12,
              ),
              decoration: BoxDecoration(
                color: isKids ? surface : const Color(0xFF0A1228),
                borderRadius: BorderRadius.circular(22),
                border: Border.all(
                  color: isKids
                      ? (doneTarget ? gold : emerald.withValues(alpha: 0.20))
                      : (doneTarget
                          ? const Color(0xFFFBBF24).withValues(alpha: 0.65)
                          : const Color(0xFF1F305C).withValues(alpha: 0.72)),
                ),
              ),
              child: Column(
                children: [
                  ConstrainedBox(
                    constraints: BoxConstraints(
                      maxHeight: preset.arabic.length > 48 ? 72 : 96,
                    ),
                    child: SingleChildScrollView(
                      child: Text(
                        preset.arabic,
                        textDirection: TextDirection.rtl,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontFamily: 'HafsSmart',
                          color: isKids
                              ? (doneTarget ? gold : textCol)
                              : Colors.white,
                          fontSize: isKids
                              ? 28
                              : (preset.arabic.length > 75
                                  ? 17.5
                                  : (preset.arabic.length > 42 ? 21 : 26)),
                          height: 1.32,
                        ),
                      ),
                    ),
                  ),
                  if (!isKids)
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        if (preset.isCustom) ...[
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 1,
                            ),
                            margin: const EdgeInsets.only(right: 5),
                            decoration: BoxDecoration(
                              color: const Color(0xFF9F1239)
                                  .withValues(alpha: 0.65),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              preset.customItem!.category.label(isId),
                              style: const TextStyle(
                                fontFamily: 'cairo',
                                color: Color(0xFFFEF08A),
                                fontSize: 9.5,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ],
                        Flexible(
                          child: Text(
                            preset.latin,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontFamily: 'cairo',
                              color: Color(0xFFFBBF24),
                              fontSize: 13,
                              fontWeight: FontWeight.w800,
                              height: 1.15,
                            ),
                          ),
                        ),
                        if (preset.isCustom) ...[
                          const SizedBox(width: 4),
                          InkWell(
                            key: const ValueKey(
                              'sajadah_tasbih_edit_custom_btn',
                            ),
                            borderRadius: BorderRadius.circular(999),
                            onTap: () => unawaited(
                              _openCustomDzikirProgram(
                                editItem: preset.customItem,
                              ),
                            ),
                            child: const Padding(
                              padding: EdgeInsets.all(2),
                              child: Icon(
                                Icons.edit_rounded,
                                size: 14,
                                color: Color(0xFFFDE68A),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  const SizedBox(height: 1),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Flexible(
                        child: Text(
                          isId ? preset.meaningId : preset.meaningEn,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: subCol,
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      if (!isKids) ...[
                        const SizedBox(width: 4),
                        Icon(
                          Icons.info_outline_rounded,
                          size: 13,
                          color: const Color(0xFFFBBF24).withValues(alpha: 0.8),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 6),
                  if (isKids) ...[
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      alignment: WrapAlignment.center,
                      children: [
                        for (final t in const [10, 33])
                          ChoiceChip(
                            label: Text(
                              t == 10
                                  ? (isId ? '🎈 Target Anak 10×' : '🎈 Kids 10×')
                                  : (isId ? '⭐ Sunnah 33×' : '⭐ Sunnah 33×'),
                            ),
                            selected: target == t,
                            selectedColor: const Color(0xFF0284C7),
                            backgroundColor: const Color(0xFFE0F2FE),
                            labelStyle: TextStyle(
                              color: target == t
                                  ? Colors.white
                                  : KidsToyboxTheme.inkDark,
                              fontSize: 11.5,
                              fontWeight: FontWeight.w900,
                            ),
                            onSelected: (_) {
                              setState(() {
                                _customTasbihTarget = t;
                                if (_tasbihCount > t) _tasbihCount = 0;
                              });
                            },
                          ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    MiPrayKidsTasbihOrb(
                      count: _tasbihCount,
                      target: target,
                      doneTarget: doneTarget,
                      isBlinking: _tasbihBlink,
                      voiceActive: _voiceDzikirActive,
                      voiceSpeaking: _voiceSpeakingNow,
                      isId: isId,
                      onTap: () => _incrementTasbih(fromVoice: false),
                    ),
                  ] else ...[
                    LayoutBuilder(
                      builder: (context, constraints) {
                        final double ringSize =
                            (constraints.maxWidth - 16).clamp(202.0, 236.0);
                        return MiPrayTasbihBeadsRing(
                          count: _tasbihCount,
                          target: target,
                          doneTarget: doneTarget,
                          isBlinking: _tasbihBlink,
                          voiceActive: _voiceDzikirActive,
                          voiceSpeaking: _voiceSpeakingNow,
                          isId: isId,
                          size: ringSize,
                          targetPulseEpoch: _tasbihGemPulseEpoch,
                          onTap: () => _incrementTasbih(fromVoice: false),
                        );
                      },
                    ),
                    const SizedBox(height: 4),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          isId
                              ? 'Set $setNumber dari 3 • ${_tasbihTodayCount > 0 ? _tasbihTodayCount : 99} total'
                              : 'Set $setNumber of 3 • ${_tasbihTodayCount > 0 ? _tasbihTodayCount : 99} total',
                          style: TextStyle(
                            fontFamily: 'cairo',
                            color: Colors.white.withValues(alpha: 0.62),
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(width: 8),
                        for (int d = 1; d <= 3; d++)
                          AnimatedContainer(
                            duration: const Duration(milliseconds: 200),
                            margin: const EdgeInsets.symmetric(horizontal: 2),
                            width: d == setNumber ? 14 : 5,
                            height: 5,
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(999),
                              color: d == setNumber
                                  ? const Color(0xFFFBBF24)
                                  : Colors.white.withValues(alpha: 0.24),
                            ),
                          ),
                      ],
                    ),
                  ],

                  if (_voiceDzikirActive) ...[
                    const SizedBox(height: 6),
                    SizedBox(
                      width: 160,
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(4),
                        child: LinearProgressIndicator(
                          value: _voiceLiveLevel.clamp(0.04, 1.0),
                          minHeight: 4,
                          backgroundColor: emerald.withValues(alpha: 0.14),
                          valueColor: AlwaysStoppedAnimation<Color>(
                            _voiceSpeakingNow
                                ? const Color(0xFF34D399)
                                : emerald.withValues(alpha: 0.65),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      _tasbihAsrHeardText.isNotEmpty
                          ? (_tasbihAsrLastMatched
                              ? (isId
                                  ? '✅ Lafal cocok: $_tasbihAsrHeardText'
                                  : '✅ Matched: $_tasbihAsrHeardText')
                              : (isId
                                  ? '🎙️ Terdengar: $_tasbihAsrHeardText (baca ${preset.latin})'
                                  : '🎙️ Heard: $_tasbihAsrHeardText (say ${preset.latin})'))
                          : (isId
                              ? '🎙️ AI Lafal Aktif • Ucapkan "${preset.latin}"'
                              : '🎙️ Speech AI Active • Recite "${preset.latin}"'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: _tasbihAsrLastMatched
                            ? const Color(0xFF34D399)
                            : (isKids
                                ? KidsToyboxTheme.inkMuted
                                : const Color(0xFF94A3B8)),
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                  if (_voiceDzikirError != null) ...[
                    const SizedBox(height: 6),
                    Text(
                      _voiceDzikirError!,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: Color(0xFFEF4444),
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                  const SizedBox(height: 10),

                  // Single-Row Compact Icon-Only Action Dock (Fits 1 Row cleanly!)
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
                    decoration: BoxDecoration(
                      color: isKids
                          ? Colors.black.withValues(alpha: 0.04)
                          : const Color(0xFF0E1833),
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(
                        color: isKids
                            ? emerald.withValues(alpha: 0.20)
                            : const Color(0xFF283A6B).withValues(alpha: 0.65),
                      ),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      children: [
                        // 1. Voice Dzikir AI Mic
                        _tasbihIconButton(
                          key: const ValueKey('sajadah_tasbih_voice_btn'),
                          tooltip: _voiceDzikirActive
                              ? (isId ? 'Stop Dzikir Suara' : 'Stop Voice AI')
                              : (isId ? 'Dzikir Suara AI' : 'Voice Dzikir AI'),
                          icon: _voiceDzikirActive
                              ? Icons.mic_off_rounded
                              : Icons.mic_rounded,
                          active: _voiceDzikirActive,
                          activeColor: const Color(0xFFEF4444),
                          idleColor: const Color(0xFF38BDF8),
                          isKids: isKids,
                          onTap: _voiceDzikirStarting
                              ? null
                              : () => unawaited(_toggleVoiceDzikir()),
                        ),

                        // 2. Suara Klik Tasbih
                        ValueListenableBuilder<bool>(
                          valueListenable:
                              TasbihSoundHelper.instance.enabledNotifier,
                          builder: (context, soundOn, _) {
                            return _tasbihIconButton(
                              key: const ValueKey('sajadah_tasbih_sound_chip'),
                              tooltip:
                                  isId ? 'Suara Tasbih' : 'Tasbih Click Sound',
                              icon: soundOn
                                  ? Icons.volume_up_rounded
                                  : Icons.volume_off_rounded,
                              active: soundOn,
                              activeColor: const Color(0xFFFBBF24),
                              idleColor: subCol,
                              isKids: isKids,
                              onTap: () => unawaited(
                                TasbihSoundHelper.instance.setEnabled(!soundOn),
                              ),
                            );
                          },
                        ),

                        // 3. Lafadz Qari Voice
                        ListenableBuilder(
                          listenable: Listenable.merge([
                            TasbihSoundHelper.instance.enabledNotifier,
                            TasbihSoundHelper.instance.voiceEnabledNotifier,
                          ]),
                          builder: (context, _) {
                            final bool voiceOn =
                                TasbihSoundHelper.instance.isVoiceEnabled;
                            return _tasbihIconButton(
                              key: const ValueKey('sajadah_tasbih_voice_chip'),
                              tooltip: isId ? 'Lafadz Qari' : 'Qari Voice',
                              icon: voiceOn
                                  ? Icons.record_voice_over_rounded
                                  : Icons.voice_over_off_rounded,
                              active: voiceOn,
                              activeColor: const Color(0xFF38BDF8),
                              idleColor: subCol,
                              isKids: isKids,
                              onTap: () => unawaited(
                                TasbihSoundHelper.instance.setVoiceEnabled(
                                  !voiceOn,
                                  previewId: preset.id,
                                  previewArabic: preset.arabic,
                                  previewLatin: preset.latin,
                                ),
                              ),
                            );
                          },
                        ),

                        // 4. Bluetooth Ring Tasbih
                        ValueListenableBuilder<PrayerRingInputMode>(
                          valueListenable: PrayerRingRemoteService
                              .instance.inputModeNotifier,
                          builder: (context, ringMode, _) {
                            final bool active = ringMode.ringActive;
                            return _tasbihIconButton(
                              key: const ValueKey('sajadah_tasbih_ring_btn'),
                              tooltip: active
                                  ? (isId
                                      ? 'Ring Bluetooth Aktif'
                                      : 'Bluetooth Ring Active')
                                  : (isId ? 'Ring Tasbih' : 'BT Ring'),
                              icon: active
                                  ? Icons.bluetooth_connected_rounded
                                  : Icons.bluetooth_rounded,
                              active: active,
                              activeColor: const Color(0xFF34D399),
                              idleColor: const Color(0xFFFBBF24),
                              isKids: isKids,
                              onTap: () => unawaited(
                                showPrayerRingRemoteSheet(
                                  context,
                                  forceDark: isDark,
                                  initialTestContext:
                                      PrayerRingTestContext.dzikir,
                                ),
                              ),
                            );
                          },
                        ),

                        // 5. Target Cycle (33x -> 99x -> 100x)
                        Tooltip(
                          message: isId
                              ? 'Ubah Target ($target×)'
                              : 'Cycle Target ($target×)',
                          child: InkWell(
                            borderRadius: BorderRadius.circular(999),
                            onTap: () {
                              HapticFeedback.selectionClick();
                              const cycle = [33, 99, 100];
                              final idx = cycle.indexOf(target);
                              final nextT = cycle[(idx + 1) % cycle.length];
                              setState(() => _customTasbihTarget = nextT);
                            },
                            child: Container(
                              width: 38,
                              height: 38,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: isKids
                                    ? const Color(0xFFFEF3C7)
                                    : const Color(0xFF172549),
                                border: Border.all(
                                  color: const Color(0xFFFDE68A)
                                      .withValues(alpha: 0.45),
                                ),
                              ),
                              child: Text(
                                '$target×',
                                maxLines: 1,
                                softWrap: false,
                                style: TextStyle(
                                  fontFamily: 'cairo',
                                  fontSize: 10,
                                  fontWeight: FontWeight.w900,
                                  color: isKids
                                      ? const Color(0xFFB45309)
                                      : const Color(0xFFFDE68A),
                                ),
                              ),
                            ),
                          ),
                        ),

                        // 6. Reset Counter
                        _tasbihIconButton(
                          key: const ValueKey('sajadah_tasbih_reset_btn'),
                          tooltip: 'Reset',
                          icon: Icons.refresh_rounded,
                          active: false,
                          activeColor: Colors.white,
                          idleColor: isKids ? textCol : Colors.white70,
                          isKids: isKids,
                          onTap: () {
                            _tasbihAutoNextTimer?.cancel();
                            TasbihSoundHelper.instance.stopSpeaking();
                            setState(() => _tasbihCount = 0);
                          },
                        ),

                        // 7. Next Dzikir
                        _tasbihIconButton(
                          key: const ValueKey('sajadah_tasbih_next_btn'),
                          tooltip: isId ? 'Dzikir Berikut' : 'Next Dhikr',
                          icon: Icons.skip_next_rounded,
                          active: true,
                          filled: true,
                          activeColor: isKids
                              ? emerald
                              : const Color(0xFFD97706),
                          idleColor: Colors.white,
                          isKids: isKids,
                          onTap: () {
                            final int nextIdx =
                                (_tasbihIndex + 1) % allPresets.length;
                            _selectTasbihPreset(nextIdx);
                          },
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],

          // Keep Kids Mission Checklist only in Kids Mode (hidden in Pro Tasbih so zero scrolling!)
          if (isKids) ...[
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: Text(
                    isId
                        ? '🌟 Misi Siap Sholat (+20 XP)'
                        : '🌟 Ready-to-Pray Mission (+20 XP)',
                    style: TextStyle(
                      color: textCol,
                      fontSize: 13.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                if (_kidsChecklistXpAwarded)
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: const Color(0xFFDCFCE7),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: const Text(
                      '+20 XP ✓',
                      style: TextStyle(
                        color: Color(0xFF15803D),
                        fontSize: 11,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Column(
              children: [
                MiPrayKidsChecklistCard(
                  icon: Icons.water_drop_rounded,
                  title: isId ? 'Sudah Berwudhu Sempurna' : 'Wudhu Completed',
                  checked: _checkWudhu,
                  accent: const Color(0xFF0EA5E9),
                  onTap: () {
                    setState(() => _checkWudhu = !_checkWudhu);
                    _checkAndAwardKidsChecklistXp();
                  },
                ),
                MiPrayKidsChecklistCard(
                  icon: Icons.explore_rounded,
                  title: isId
                      ? 'Arah Kiblat Sudah Tepat'
                      : 'Qibla Direction Aligned',
                  checked: _checkQiblaLocked,
                  accent: const Color(0xFF10B981),
                  onTap: () {
                    setState(() => _checkQiblaLocked = !_checkQiblaLocked);
                    _checkAndAwardKidsChecklistXp();
                  },
                ),
                MiPrayKidsChecklistCard(
                  icon: Icons.do_not_disturb_on_rounded,
                  title: isId
                      ? 'Aktifkan Mode Tenang / Hening'
                      : 'Enable Quiet / DND Mode',
                  checked: _checkDnd,
                  accent: const Color(0xFF8B5CF6),
                  onTap: () {
                    setState(() => _checkDnd = !_checkDnd);
                    _checkAndAwardKidsChecklistXp();
                  },
                ),
                MiPrayKidsChecklistCard(
                  icon: Icons.smartphone_rounded,
                  title: isId
                      ? 'Letakkan HP di Ujung Depan Sajadah'
                      : 'Place Phone at Front of Prayer Mat',
                  checked: _checkPlacement,
                  accent: const Color(0xFFF59E0B),
                  onTap: () {
                    setState(() => _checkPlacement = !_checkPlacement);
                    _checkAndAwardKidsChecklistXp();
                  },
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _tasbihIconButton({
    Key? key,
    required String tooltip,
    required IconData icon,
    required bool active,
    required Color activeColor,
    required Color idleColor,
    required bool isKids,
    bool filled = false,
    required VoidCallback? onTap,
  }) {
    final Color bg = filled
        ? activeColor
        : (active
            ? activeColor.withValues(alpha: 0.22)
            : (isKids
                ? Colors.white.withValues(alpha: 0.90)
                : const Color(0xFF152245)));
    final Color borderCol = filled
        ? const Color(0xFFFDE68A).withValues(alpha: 0.60)
        : (active
            ? activeColor.withValues(alpha: 0.72)
            : (isKids
                ? Colors.black12
                : const Color(0xFF2B3E70).withValues(alpha: 0.70)));
    final Color fg = filled ? Colors.white : (active ? activeColor : idleColor);

    return Tooltip(
      message: tooltip,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          key: key,
          borderRadius: BorderRadius.circular(999),
          onTap: onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: bg,
              border: Border.all(color: borderCol, width: active ? 1.3 : 1.0),
            ),
            child: Icon(icon, size: 18.5, color: fg),
          ),
        ),
      ),
    );
  }

  void _selectTasbihPreset(int index) {
    _tasbihAutoNextTimer?.cancel();
    _tasbihTargetVoiceTimer?.cancel();
    final all = _allTasbihPresets;
    final int clamped = index.clamp(0, all.length - 1);
    final item = all[clamped];
    unawaited(TasbihSoundHelper.instance.preloadDzikir(
      dzikirId: item.id,
      arabic: item.arabic,
      latin: item.latin,
    ));
    if (clamped != _tasbihIndex) {
      unawaited(HapticFeedback.selectionClick());
      _playTasbihAudio(
        isNextSwitch: true,
        dzikirId: item.id,
        speakArabic: item.arabic,
        speakLatin: item.latin,
      );
    }
    setState(() {
      _tasbihIndex = clamped;
      _tasbihCount = 0;
      _customTasbihTarget = null;
    });
    _syncDzikirMatcherForActive(resetAsr: true);
    _scrollTasbihStripToPreset(clamped);
  }

  Widget _tasbihSubTab({
    Key? key,
    required bool selected,
    required IconData icon,
    required String label,
    required bool isKids,
    required Color emerald,
    required Color textCol,
    required Color subCol,
    required VoidCallback onTap,
  }) {
    return Expanded(
      child: GestureDetector(
        key: key,
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
          decoration: BoxDecoration(
            color: selected
                ? (isKids ? emerald : const Color(0xFF1D2F5E))
                : Colors.transparent,
            borderRadius: BorderRadius.circular(11),
            border: selected && !isKids
                ? Border.all(
                    color: const Color(0xFFFDE68A).withValues(alpha: 0.32),
                  )
                : null,
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                size: 14.5,
                color: selected
                    ? (isKids ? Colors.white : const Color(0xFFFBBF24))
                    : subCol,
              ),
              const SizedBox(width: 4),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: 'cairo',
                    color: selected
                        ? Colors.white
                        : (isKids ? textCol : subCol),
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _tasbihStatChip({
    required IconData icon,
    required String value,
    required String label,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
      decoration: BoxDecoration(
        color: const Color(0xFF0E1833),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: const Color(0xFF283A6B).withValues(alpha: 0.60),
        ),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(icon, size: 14, color: const Color(0xFFFBBF24)),
          const SizedBox(width: 5),
          Flexible(
            child: RichText(
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              text: TextSpan(
                style: const TextStyle(fontFamily: 'cairo', fontSize: 11.5),
                children: [
                  TextSpan(
                    text: '$value ',
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  TextSpan(
                    text: label,
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.58),
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTasbihProgressSubTab({required bool isId}) {
    final double goalRatio = _tasbihDailyGoal <= 0
        ? 0.0
        : (_tasbihTodayCount / _tasbihDailyGoal).clamp(0.0, 1.0);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFF0E1833),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(
          color: const Color(0xFF283A6B).withValues(alpha: 0.68),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(Icons.insights_rounded, color: Color(0xFFFBBF24)),
              const SizedBox(width: 8),
              Text(
                isId ? 'Ringkasan Dzikir Hari Ini' : 'Today\'s Dhikr Summary',
                style: const TextStyle(
                  fontFamily: 'cairo',
                  color: Colors.white,
                  fontSize: 15,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: _qiblaGlassStatCard(
                  value: '$_tasbihTodayCount',
                  label: isId ? 'Hari Ini' : 'Today',
                  highlight: true,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _qiblaGlassStatCard(
                  value: '${_tasbihStreakDays}h',
                  label: isId ? 'Beruntun' : 'Streak',
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _qiblaGlassStatCard(
                  value: '$_tasbihAllTimeCount',
                  label: isId ? 'Sepanjang Masa' : 'All Time',
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                isId ? 'Target Harian' : 'Daily Goal',
                style: TextStyle(
                  fontFamily: 'cairo',
                  color: Colors.white.withValues(alpha: 0.72),
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
              Text(
                '$_tasbihTodayCount / $_tasbihDailyGoal (${(goalRatio * 100).round()}%)',
                style: const TextStyle(
                  fontFamily: 'cairo',
                  color: Color(0xFFFDE68A),
                  fontSize: 12,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: LinearProgressIndicator(
              value: goalRatio,
              minHeight: 8,
              backgroundColor: const Color(0xFF1A2A52),
              valueColor: const AlwaysStoppedAnimation<Color>(
                Color(0xFFF59E0B),
              ),
            ),
          ),
          const SizedBox(height: 14),
          ..._allTasbihPresets.map((p) {
            final int c = _tasbihSessionById[p.id] ?? 0;
            return Padding(
              padding: const EdgeInsets.only(bottom: 7),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      p.latin,
                      style: const TextStyle(
                        fontFamily: 'cairo',
                        color: Colors.white,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  Text(
                    p.arabic,
                    textDirection: TextDirection.rtl,
                    style: const TextStyle(
                      fontFamily: 'HafsSmart',
                      color: Color(0xFFFDE68A),
                      fontSize: 14,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    decoration: BoxDecoration(
                      color: const Color(0xFF1A2C58),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      '${c}×',
                      style: const TextStyle(
                        fontFamily: 'cairo',
                        color: Color(0xFFFDE68A),
                        fontSize: 11.5,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                ],
              ),
            );
          }),
        ],
      ),
    );
  }

  Widget _buildTasbihGoalsSubTab({required bool isId}) {
    final double ratio = _tasbihDailyGoal <= 0
        ? 0.0
        : (_tasbihTodayCount / _tasbihDailyGoal).clamp(0.0, 1.0);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFF0E1833),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(
          color: const Color(0xFF283A6B).withValues(alpha: 0.68),
        ),
      ),
      child: Column(
        children: [
          Row(
            children: [
              const Icon(Icons.track_changes_rounded, color: Color(0xFFFBBF24)),
              const SizedBox(width: 8),
              Text(
                isId ? 'Target Dzikir Harian' : 'Daily Dhikr Goal',
                style: const TextStyle(
                  fontFamily: 'cairo',
                  color: Colors.white,
                  fontSize: 15,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          SizedBox(
            width: 120,
            height: 120,
            child: Stack(
              alignment: Alignment.center,
              children: [
                SizedBox(
                  width: 116,
                  height: 116,
                  child: CircularProgressIndicator(
                    value: ratio,
                    strokeWidth: 9,
                    backgroundColor: const Color(0xFF1A2A52),
                    valueColor: const AlwaysStoppedAnimation<Color>(
                      Color(0xFFF59E0B),
                    ),
                  ),
                ),
                Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      '${(ratio * 100).round()}%',
                      style: const TextStyle(
                        fontFamily: 'cairo',
                        color: Color(0xFFFDE68A),
                        fontSize: 22,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    Text(
                      '$_tasbihTodayCount / $_tasbihDailyGoal',
                      style: TextStyle(
                        fontFamily: 'cairo',
                        color: Colors.white.withValues(alpha: 0.65),
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            alignment: WrapAlignment.center,
            children: [
              for (final g in const [33, 99, 300, 500, 1000])
                ChoiceChip(
                  label: Text(
                    '$g / ${isId ? 'hari' : 'day'}',
                    style: TextStyle(
                      fontFamily: 'cairo',
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      color: _tasbihDailyGoal == g
                          ? const Color(0xFF0A1228)
                          : Colors.white,
                    ),
                  ),
                  selected: _tasbihDailyGoal == g,
                  selectedColor: const Color(0xFFFDE68A),
                  backgroundColor: const Color(0xFF162447),
                  onSelected: (_) {
                    setState(() => _tasbihDailyGoal = g);
                    unawaited(_persistTasbihStats());
                  },
                ),
            ],
          ),
          const SizedBox(height: 18),
          Divider(color: Colors.white.withValues(alpha: 0.12), height: 1),
          const SizedBox(height: 14),
          Row(
            children: [
              const Icon(Icons.auto_awesome_rounded,
                  color: Color(0xFFF43F5E), size: 18),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  isId ? 'Program Dzikir Saya' : 'My Custom Dhikr Programs',
                  style: const TextStyle(
                    fontFamily: 'cairo',
                    color: Colors.white,
                    fontSize: 14,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
              FilledButton.tonalIcon(
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFF9F1239),
                  foregroundColor: const Color(0xFFFEF08A),
                  visualDensity: VisualDensity.compact,
                ),
                onPressed: () => unawaited(_openCustomDzikirProgram()),
                icon: const Icon(Icons.add_rounded, size: 16),
                label: Text(
                  isId ? 'Buat Baru' : 'New',
                  style: const TextStyle(
                    fontFamily: 'cairo',
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (CustomDzikirService.instance.items.isEmpty)
            Text(
              isId
                  ? 'Belum ada program dzikir custom. Tambahkan ayat Al-Qur\'an, sholawat, atau wirid pilihan Anda dengan jumlah hitungan bebas.'
                  : 'No custom dhikr yet. Add any Quran verse, Salawat, or custom wirid with your own repetition count.',
              style: TextStyle(
                fontFamily: 'cairo',
                color: Colors.white.withValues(alpha: 0.62),
                fontSize: 11.5,
              ),
            )
          else
            ...CustomDzikirService.instance.items.map((item) {
              return Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                decoration: BoxDecoration(
                  color: const Color(0xFF142144),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: const Color(0xFF9F1239).withValues(alpha: 0.55),
                  ),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: InkWell(
                        onTap: () {
                          final idx = _allTasbihPresets
                              .indexWhere((p) => p.id == item.id);
                          if (idx >= 0) {
                            setState(() => _dzikirSubMode = 0);
                            _selectTasbihPreset(idx);
                          }
                        },
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              item.displayArabic,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              textDirection: TextDirection.rtl,
                              style: const TextStyle(
                                fontFamily: 'HafsSmart',
                                color: Color(0xFFFDE68A),
                                fontSize: 15,
                              ),
                            ),
                            Text(
                              '${item.latin} • ${item.target}×',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontFamily: 'cairo',
                                color: Colors.white,
                                fontSize: 12,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      tooltip: isId ? 'Edit' : 'Edit',
                      icon: const Icon(
                        Icons.edit_rounded,
                        size: 17,
                        color: Color(0xFFFDE68A),
                      ),
                      onPressed: () =>
                          unawaited(_openCustomDzikirProgram(editItem: item)),
                    ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      tooltip: isId ? 'Hapus' : 'Delete',
                      icon: const Icon(
                        Icons.delete_outline_rounded,
                        size: 18,
                        color: Color(0xFFFB7185),
                      ),
                      onPressed: () => unawaited(
                        CustomDzikirService.instance.deleteItem(item.id),
                      ),
                    ),
                  ],
                ),
              );
            }),
        ],
      ),
    );
  }

  Widget _buildAlMatsuratSection({
    required bool isDark,
    required bool isId,
    required Color surface,
    required Color textCol,
    required Color subCol,
    required Color emerald,
    required Color gold,
  }) {
    final items = _alMatsuratItems;
    final item = _currentAlMatsuratItem;
    final int target = item.repeatCount;
    final bool doneTarget = _alMatsuratCount >= target;
    final bool isMultiAyah =
        item.isQuranPassage && item.quranEndAyah! > item.quranStartAyah!;
    final int curAyah = _currentAlMatsuratDisplayAyah(item);
    final bool onLastAyah = !isMultiAyah || curAyah >= item.quranEndAyah!;
    final double ayahFraction = isMultiAyah && !doneTarget
        ? (curAyah - item.quranStartAyah!) /
            (item.quranEndAyah! - item.quranStartAyah! + 1)
        : 0.0;
    final double itemProgress = doneTarget
        ? 1.0
        : ((_alMatsuratCount + ayahFraction) / target).clamp(0.0, 1.0);
    final double overallProgress =
        ((_alMatsuratIndex + (doneTarget ? 1 : 0)) / items.length)
            .clamp(0.0, 1.0);
    final prayerCtrl = AppState.instance.highlightingController;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Time (Pagi/Petang) + Variant (Sughro/Kubro) + Translation toggle
        Wrap(
          spacing: 6,
          runSpacing: 6,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Wrap(
              spacing: 6,
              children: [
                ChoiceChip(
                  label: Text(isId ? '☀️ Pagi' : '☀️ Morning'),
                  selected: _alMatsuratTime == AlMatsuratTime.pagi,
                  selectedColor: gold.withValues(alpha: 0.22),
                  labelStyle: TextStyle(
                    color: _alMatsuratTime == AlMatsuratTime.pagi
                        ? gold
                        : subCol,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                  ),
                  visualDensity: VisualDensity.compact,
                  onSelected: (_) =>
                      setState(() => _alMatsuratTime = AlMatsuratTime.pagi),
                ),
                ChoiceChip(
                  label: Text(isId ? '🌙 Petang' : '🌙 Evening'),
                  selected: _alMatsuratTime == AlMatsuratTime.petang,
                  selectedColor: const Color(0xFF6366F1).withValues(alpha: 0.22),
                  labelStyle: TextStyle(
                    color: _alMatsuratTime == AlMatsuratTime.petang
                        ? const Color(0xFF6366F1)
                        : subCol,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                  ),
                  visualDensity: VisualDensity.compact,
                  onSelected: (_) =>
                      setState(() => _alMatsuratTime = AlMatsuratTime.petang),
                ),
              ],
            ),
            Wrap(
              spacing: 6,
              children: [
                ChoiceChip(
                  label: const Text('Sughro'),
                  selected: _alMatsuratVariant == AlMatsuratVariant.sughro,
                  selectedColor: emerald.withValues(alpha: 0.2),
                  labelStyle: TextStyle(
                    color: _alMatsuratVariant == AlMatsuratVariant.sughro
                        ? emerald
                        : subCol,
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                  ),
                  visualDensity: VisualDensity.compact,
                  onSelected: (_) {
                    setState(() {
                      _alMatsuratVariant = AlMatsuratVariant.sughro;
                      _alMatsuratIndex = 0;
                      _alMatsuratCount = 0;
                      _alMatsuratAyah =
                          _currentAlMatsuratItem.quranStartAyah ?? 1;
                      _alMatsuratPassageCompletedGuard = false;
                    });
                    if (_voiceDzikirActive &&
                        _currentAlMatsuratItem.isQuranPassage) {
                      unawaited(
                          _bindAlMatsuratQuranEngine(_currentAlMatsuratItem));
                    } else {
                      _unbindAlMatsuratQuranEngine();
                    }
                  },
                ),
                ChoiceChip(
                  label: const Text('Kubro'),
                  selected: _alMatsuratVariant == AlMatsuratVariant.kubro,
                  selectedColor: emerald.withValues(alpha: 0.2),
                  labelStyle: TextStyle(
                    color: _alMatsuratVariant == AlMatsuratVariant.kubro
                        ? emerald
                        : subCol,
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                  ),
                  visualDensity: VisualDensity.compact,
                  onSelected: (_) {
                    setState(() {
                      _alMatsuratVariant = AlMatsuratVariant.kubro;
                      _alMatsuratIndex = 0;
                      _alMatsuratCount = 0;
                      _alMatsuratAyah =
                          _currentAlMatsuratItem.quranStartAyah ?? 1;
                      _alMatsuratPassageCompletedGuard = false;
                    });
                    if (_voiceDzikirActive &&
                        _currentAlMatsuratItem.isQuranPassage) {
                      unawaited(
                          _bindAlMatsuratQuranEngine(_currentAlMatsuratItem));
                    } else {
                      _unbindAlMatsuratQuranEngine();
                    }
                  },
                ),
              ],
            ),
          ],
        ),

        const SizedBox(height: 8),

        // Overall Al-Ma'tsurat Progress Bar
        Row(
          children: [
            Text(
              isId
                  ? 'Bacaan ${_alMatsuratIndex + 1} / ${items.length}'
                  : 'Item ${_alMatsuratIndex + 1} / ${items.length}',
              style: TextStyle(
                color: subCol,
                fontSize: 11,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: overallProgress,
                  minHeight: 6,
                  backgroundColor: isDark
                      ? Colors.white.withValues(alpha: 0.08)
                      : emerald.withValues(alpha: 0.12),
                  valueColor: AlwaysStoppedAnimation<Color>(emerald),
                ),
              ),
            ),
            const SizedBox(width: 8),
            InkWell(
              onTap: () => setState(
                  () => _alMatsuratShowTranslation = !_alMatsuratShowTranslation),
              borderRadius: BorderRadius.circular(6),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                child: Text(
                  _alMatsuratShowTranslation
                      ? (isId ? 'Arti: ON' : 'Meaning: ON')
                      : (isId ? 'Arti: OFF' : 'Meaning: OFF'),
                  style: TextStyle(
                    color: emerald,
                    fontSize: 10.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ),
          ],
        ),

        const SizedBox(height: 10),

        // Main Al-Ma'tsurat Reading & Voice Tracking Card
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: surface,
            borderRadius: BorderRadius.circular(22),
            border: Border.all(
              color: doneTarget
                  ? gold
                  : (_tasbihBlink
                      ? emerald
                      : (isDark
                          ? Colors.white.withValues(alpha: 0.09)
                          : emerald.withValues(alpha: 0.22))),
              width: _tasbihBlink ? 2.0 : 1.2,
            ),
          ),
          child: Column(
            children: [
              // Title + Engine Badge
              Row(
                children: [
                  Expanded(
                    child: Text(
                      isId ? item.titleId : item.titleEn,
                      style: TextStyle(
                        color: doneTarget ? gold : textCol,
                        fontSize: 14,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: (item.isQuranPassage
                              ? const Color(0xFF0EA5E9)
                              : emerald)
                          .withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      item.isQuranPassage
                          ? (isId ? 'AI Prayer Backlight' : 'Prayer AI Backlight')
                          : (item.isLongDua
                              ? (isId ? 'Doa Panjang' : 'Long Dua')
                              : (isId ? 'Voice Dzikir' : 'Voice Dhikr')),
                      style: TextStyle(
                        color: item.isQuranPassage
                            ? const Color(0xFF0EA5E9)
                            : emerald,
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],
              ),

              const SizedBox(height: 12),

              // Quran Passage with Mode Prayer HighlightingController Backlight
              if (item.isQuranPassage)
                ListenableBuilder(
                  listenable: Listenable.merge([
                    AppState.instance.isPracticeStudioAiReadyNotifier,
                    if (prayerCtrl != null) prayerCtrl,
                    if (prayerCtrl != null) prayerCtrl.globalRevision,
                    if (prayerCtrl != null) prayerCtrl.activeAyah,
                  ]),
                  builder: (_, __) {
                    final int surah = item.quranSurah!;
                    final int startAyah = item.quranStartAyah!;
                    final int endAyah = item.quranEndAyah!;
                    final bool aiReady =
                        AppState.instance.isPracticeStudioAiReadyNotifier.value;
                    final bool bound = prayerCtrl != null &&
                        _alMatsuratPrayerBoundSurah == surah &&
                        prayerCtrl.targetSurah == surah;
                    final int displayAyah = _currentAlMatsuratDisplayAyah(item);
                    final rq.QuranVerse? verse =
                        prayerCtrl?.repository.getVerse(surah, displayAyah);

                    if (verse == null && prayerCtrl != null) {
                      unawaited(prayerCtrl.repository
                          .loadSurahAsync(surah)
                          .then((_) {
                        if (mounted) setState(() {});
                      }));
                    }

                    int lastMatchedWord = -1;
                    if (bound && verse != null) {
                      for (int w = 0; w < verse.uthmaniWords.length; w++) {
                        if (prayerCtrl.isWordGreen(displayAyah, w, surah: surah) ||
                            prayerCtrl.isWordYellow(displayAyah, w, surah: surah)) {
                          lastMatchedWord = w;
                        }
                      }
                    }

                    return Column(
                      children: [
                        if (endAyah > startAyah)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                InkWell(
                                  key: const ValueKey(
                                      'sajadah_almatsurat_prev_ayah_btn'),
                                  borderRadius: BorderRadius.circular(999),
                                  onTap: displayAyah > startAyah
                                      ? _stepAlMatsuratBackward
                                      : null,
                                  child: Padding(
                                    padding: const EdgeInsets.all(4),
                                    child: Icon(
                                      Icons.chevron_left_rounded,
                                      size: 20,
                                      color: displayAyah > startAyah
                                          ? emerald
                                          : subCol.withValues(alpha: 0.35),
                                    ),
                                  ),
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 10, vertical: 3),
                                  decoration: BoxDecoration(
                                    color: emerald.withValues(alpha: 0.12),
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                  child: Text(
                                    isId
                                        ? 'Ayat $displayAyah dari $startAyah–$endAyah'
                                        : 'Ayah $displayAyah of $startAyah–$endAyah',
                                    key: const ValueKey(
                                        'sajadah_almatsurat_ayah_label'),
                                    style: TextStyle(
                                      color: emerald,
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ),
                                InkWell(
                                  key: const ValueKey(
                                      'sajadah_almatsurat_next_ayah_btn'),
                                  borderRadius: BorderRadius.circular(999),
                                  onTap: _stepAlMatsuratForward,
                                  child: Padding(
                                    padding: const EdgeInsets.all(4),
                                    child: Icon(
                                      Icons.chevron_right_rounded,
                                      size: 20,
                                      color: emerald,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        if (verse != null)
                          Directionality(
                            textDirection: TextDirection.rtl,
                            child: Wrap(
                              alignment: WrapAlignment.center,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              spacing: 5,
                              runSpacing: 6,
                              children: [
                                for (int w = 0;
                                    w < verse.uthmaniWords.length;
                                    w++)
                                  Builder(builder: (_) {
                                    final bool isGreen = bound &&
                                        prayerCtrl.isWordGreen(displayAyah, w,
                                            surah: surah);
                                    final bool isYellow = bound &&
                                        prayerCtrl.isWordYellow(displayAyah, w,
                                            surah: surah);
                                    final bool isActive = _voiceDzikirActive &&
                                        bound &&
                                        aiReady &&
                                        w ==
                                            (lastMatchedWord >= 0
                                                ? lastMatchedWord
                                                : 0);
                                    final bool isPassed =
                                        (isGreen || isYellow) &&
                                            w <
                                                (lastMatchedWord >= 0
                                                    ? lastMatchedWord
                                                    : 0);
                                    return AnimatedContainer(
                                      duration:
                                          const Duration(milliseconds: 140),
                                      padding: EdgeInsets.symmetric(
                                        horizontal: isActive ? 8 : 3,
                                        vertical: 3,
                                      ),
                                      decoration: isActive
                                          ? BoxDecoration(
                                              color:
                                                  gold.withValues(alpha: 0.24),
                                              borderRadius:
                                                  BorderRadius.circular(8),
                                              border: Border.all(
                                                color: gold.withValues(
                                                    alpha: 0.85),
                                              ),
                                            )
                                          : const BoxDecoration(
                                              color: Colors.transparent),
                                      child: Text(
                                        verse.uthmaniWords[w],
                                        style: TextStyle(
                                          fontFamily: 'HafsSmart',
                                          fontSize: isActive ? 25 : 23,
                                          height: 1.55,
                                          color: isActive
                                              ? textCol
                                              : (isPassed || isGreen
                                                  ? emerald
                                                  : textCol),
                                        ),
                                      ),
                                    );
                                  }),
                                Text(
                                  '﴿$displayAyah﴾',
                                  style: TextStyle(
                                    fontFamily: 'HafsSmart',
                                    fontSize: 21,
                                    color: gold,
                                  ),
                                ),
                              ],
                            ),
                          )
                        else
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            child: Text(
                              isId
                                  ? 'Memuat ayat Al-Qur\'an...'
                                  : 'Loading Quranic verse...',
                              style: TextStyle(color: subCol, fontSize: 12),
                            ),
                          ),
                        if (_voiceDzikirActive && !aiReady)
                          Padding(
                            padding: const EdgeInsets.only(top: 8),
                            child: TextButton.icon(
                              onPressed: () => unawaited(AppState.instance
                                  .onPracticeStudioEnsureAiReady
                                  ?.call(context)),
                              icon: const Icon(Icons.download_rounded, size: 15),
                              label: Text(
                                isId
                                    ? 'Aktifkan Model AI Backlight (72MB)'
                                    : 'Enable AI Backlight Model (72MB)',
                                style: const TextStyle(fontSize: 11.5),
                              ),
                            ),
                          ),
                      ],
                    );
                  },
                )
              else
                // Prophetic Dhikr / Long Dua Arabic Display
                Text(
                  item.arabicFor(_alMatsuratTime),
                  textDirection: TextDirection.rtl,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontFamily: 'HafsSmart',
                    color: doneTarget ? gold : textCol,
                    fontSize: item.isLongDua ? 22 : 25,
                    height: 1.65,
                  ),
                ),

              if (_alMatsuratShowTranslation) ...[
                const SizedBox(height: 8),
                Text(
                  isId ? item.summaryId : item.summaryEn,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: subCol,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],

              const SizedBox(height: 14),

              // Compact Tactile Blink Counter Ring
              GestureDetector(
                key: const ValueKey('sajadah_almatsurat_tap_btn'),
                onTap: _stepAlMatsuratForward,
                child: AnimatedScale(
                  scale: _tasbihBlink
                      ? 1.07
                      : (_voiceSpeakingNow ? 1.025 : 1.0),
                  duration: const Duration(milliseconds: 160),
                  curve: Curves.easeOutBack,
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    width: 118,
                    height: 118,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      boxShadow: _tasbihBlink
                          ? [
                              BoxShadow(
                                color: (doneTarget ? gold : emerald)
                                    .withValues(alpha: 0.55),
                                blurRadius: 22,
                                spreadRadius: 5,
                              ),
                            ]
                          : const [],
                    ),
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        SizedBox(
                          width: 112,
                          height: 112,
                          child: CircularProgressIndicator(
                            value: itemProgress,
                            strokeWidth: _tasbihBlink ? 9 : 7,
                            backgroundColor: isDark
                                ? Colors.white.withValues(alpha: 0.08)
                                : emerald.withValues(alpha: 0.12),
                            valueColor: AlwaysStoppedAnimation<Color>(
                              doneTarget ? gold : emerald,
                            ),
                          ),
                        ),
                        Container(
                          width: 94,
                          height: 94,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: (doneTarget ? gold : emerald)
                                .withValues(alpha: isDark ? 0.16 : 0.10),
                          ),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Text(
                                '$_alMatsuratCount / $target',
                                key: const ValueKey('sajadah_almatsurat_count'),
                                style: TextStyle(
                                  color: doneTarget ? gold : textCol,
                                  fontSize: 20,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                doneTarget
                                    ? (isId ? 'Selesai ✨' : 'Done ✨')
                                    : (_voiceDzikirActive
                                        ? (isId ? 'Dengar...' : 'Listening...')
                                        : (isMultiAyah && !onLastAyah
                                            ? (isId
                                                ? 'Ayat $curAyah/${item.quranEndAyah} →'
                                                : 'Ayah $curAyah/${item.quranEndAyah} →')
                                            : (isMultiAyah
                                                ? (isId
                                                    ? 'Selesai +1×'
                                                    : 'Finish +1×')
                                                : (isId
                                                    ? 'Ketuk +1'
                                                    : 'Tap +1')))),
                                style: TextStyle(
                                  color: doneTarget ? gold : emerald,
                                  fontSize: 9.5,
                                  fontWeight: FontWeight.w800,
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

              if (_voiceDzikirActive) ...[
                const SizedBox(height: 8),
                SizedBox(
                  width: 160,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(
                      value: _voiceLiveLevel.clamp(0.04, 1.0),
                      minHeight: 4,
                      backgroundColor: emerald.withValues(alpha: 0.14),
                      valueColor: AlwaysStoppedAnimation<Color>(
                        _voiceSpeakingNow
                            ? const Color(0xFF34D399)
                            : emerald.withValues(alpha: 0.65),
                      ),
                    ),
                  ),
                ),
              ],

              const SizedBox(height: 12),

              // Controls: Voice AI + Prev + Next + Auto-Next
              Wrap(
                alignment: WrapAlignment.center,
                spacing: 8,
                runSpacing: 8,
                children: [
                  FilledButton.icon(
                    key: const ValueKey('sajadah_almatsurat_voice_btn'),
                    style: FilledButton.styleFrom(
                      backgroundColor: _voiceDzikirActive
                          ? const Color(0xFFEF4444)
                          : const Color(0xFF0EA5E9),
                      foregroundColor: Colors.white,
                    ),
                    onPressed: _voiceDzikirStarting
                        ? null
                        : () => unawaited(_toggleVoiceDzikir()),
                    icon: Icon(
                      _voiceDzikirActive
                          ? Icons.mic_off_rounded
                          : Icons.mic_rounded,
                      size: 16,
                    ),
                    label: Text(
                      _voiceDzikirActive
                          ? (isId ? 'Stop Suara' : 'Stop Voice')
                          : (isId ? 'AI Suara' : 'Voice AI'),
                    ),
                  ),
                  OutlinedButton.icon(
                    key: const ValueKey('sajadah_almatsurat_prev_item_btn'),
                    onPressed: _alMatsuratIndex > 0
                        ? () {
                            unawaited(HapticFeedback.selectionClick());
                            _playTasbihAudio(isUndo: true);
                            _selectAlMatsuratIndex(_alMatsuratIndex - 1);
                          }
                        : null,
                    icon: const Icon(Icons.skip_previous_rounded, size: 17),
                    label: Text(isId ? 'Sebelum' : 'Prev'),
                  ),
                  FilledButton.icon(
                    key: const ValueKey('sajadah_almatsurat_next_item_btn'),
                    style: FilledButton.styleFrom(backgroundColor: emerald),
                    onPressed: () {
                      unawaited(HapticFeedback.selectionClick());
                      _playTasbihAudio(isNextSwitch: true);
                      _selectAlMatsuratIndex(
                        _alMatsuratIndex + 1 < items.length
                            ? _alMatsuratIndex + 1
                            : 0,
                      );
                    },
                    icon: const Icon(Icons.skip_next_rounded, size: 17),
                    label: Text(
                      _alMatsuratIndex + 1 < items.length
                          ? (isId ? 'Berikut' : 'Next')
                          : (isId ? 'Ulangi' : 'Restart'),
                    ),
                  ),
                  ValueListenableBuilder<bool>(
                    valueListenable: TasbihSoundHelper.instance.enabledNotifier,
                    builder: (context, soundOn, _) {
                      return OutlinedButton.icon(
                        key: const ValueKey('sajadah_almatsurat_sound_chip'),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: soundOn ? emerald : subCol,
                          side: BorderSide(
                            color: (soundOn ? emerald : subCol)
                                .withValues(alpha: 0.45),
                          ),
                        ),
                        onPressed: () => unawaited(
                          TasbihSoundHelper.instance.setEnabled(!soundOn),
                        ),
                        icon: Icon(
                          soundOn
                              ? Icons.volume_up_rounded
                              : Icons.volume_off_rounded,
                          size: 16,
                        ),
                        label: Text(
                          isId
                              ? (soundOn ? 'Suara ON' : 'Suara OFF')
                              : (soundOn ? 'Sound ON' : 'Sound OFF'),
                        ),
                      );
                    },
                  ),
                  ValueListenableBuilder<PrayerRingInputMode>(
                    valueListenable:
                        PrayerRingRemoteService.instance.inputModeNotifier,
                    builder: (context, ringMode, _) {
                      final bool active = ringMode.ringActive;
                      return OutlinedButton.icon(
                        key: const ValueKey('sajadah_almatsurat_ring_btn'),
                        style: OutlinedButton.styleFrom(
                          foregroundColor:
                              active ? emerald : const Color(0xFF0EA5E9),
                          side: BorderSide(
                            color: (active ? emerald : const Color(0xFF0EA5E9))
                                .withValues(alpha: 0.55),
                          ),
                        ),
                        onPressed: () => unawaited(
                          showPrayerRingRemoteSheet(
                            context,
                            forceDark: isDark,
                            initialTestContext: PrayerRingTestContext.dzikir,
                          ),
                        ),
                        icon: Icon(
                          active
                              ? Icons.bluetooth_connected_rounded
                              : Icons.bluetooth_rounded,
                          size: 16,
                        ),
                        label: Text(
                          active
                              ? (isId ? 'Ring Aktif' : 'Ring Active')
                              : (isId ? 'Ring Dzikir' : 'BT Ring'),
                        ),
                      );
                    },
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _sensorStatusChip({
    required IconData icon,
    required String label,
    required bool active,
    bool highlighted = false,
    required bool isDark,
    required Color emerald,
    required Color gold,
    required Color textCol,
  }) {
    final Color c = highlighted ? emerald : (active ? emerald : gold);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: c.withValues(alpha: highlighted ? 0.25 : (isDark ? 0.14 : 0.09)),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: c.withValues(alpha: highlighted ? 0.9 : 0.35)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14.5, color: c),
          const SizedBox(width: 5),
          Text(
            label,
            style: TextStyle(
              color: textCol,
              fontSize: 11.2,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    );
  }

  Widget _secondaryActionCard({
    required IconData icon,
    required Color accent,
    required String title,
    required String subtitle,
    required Color surface,
    required Color textCol,
    required Color subCol,
    required bool isDark,
    required VoidCallback onTap,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: surface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: isDark
                ? Colors.white.withValues(alpha: 0.08)
                : Colors.black.withValues(alpha: 0.06),
          ),
        ),
        child: Row(
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: accent.withValues(alpha: isDark ? 0.20 : 0.12),
                borderRadius: BorderRadius.circular(10),
              ),
              alignment: Alignment.center,
              child: Icon(icon, size: 19, color: accent),
            ),
            const SizedBox(width: 9),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: textCol,
                      fontSize: 12.2,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: subCol,
                      fontSize: 10.5,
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

  void _showCalibrationDialog(BuildContext context, bool isDark, bool isId) {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: isDark ? const Color(0xFF0E211B) : Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Row(
          children: [
            const Icon(Icons.all_inclusive_rounded, color: Color(0xFF10B981)),
            const SizedBox(width: 8),
            Text(isId ? 'Kalibrasi Kompas' : 'Calibrate Compass'),
          ],
        ),
        content: Text(
          isId
              ? 'Gerakkan ponsel membentuk pola angka 8 (∞) sebanyak 3 kali di udara agar sensor magnetometer bebas dari gangguan logam atau casing magnetik.\n\nTips: Anda juga dapat memakai penanda Matahari ☀️ di tepi kompas sebagai verifikasi astronomis.'
              : 'Wave your phone in a figure-8 pattern (∞) 3 times away from metallic or magnetic cases for peak magnetometer accuracy.\n\nTip: You can also verify direction using the live Sun marker ☀️ on the compass rim.',
          style: const TextStyle(fontSize: 13, height: 1.45),
        ),
        actions: [
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFF10B981),
            ),
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(isId ? 'Mengerti' : 'Got It'),
          ),
        ],
      ),
    );
  }

  void _showLocationPickerSheet(
    BuildContext context,
    PrayerCityPreset activeCity,
    bool isDark,
    bool isId,
  ) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: isDark ? const Color(0xFF0B1C16) : Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetCtx) {
        String query = '';
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            final filtered = PrayerCityPreset.presets.where((c) {
              if (query.trim().isEmpty) return true;
              return c.name.toLowerCase().contains(query.toLowerCase()) ||
                  c.countryLabel.toLowerCase().contains(query.toLowerCase());
            }).toList();

            return DraggableScrollableSheet(
              expand: false,
              initialChildSize: 0.70,
              maxChildSize: 0.90,
              minChildSize: 0.45,
              builder: (_, scrollCtrl) {
                return Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Center(
                        child: Container(
                          width: 40,
                          height: 4,
                          margin: const EdgeInsets.only(bottom: 12),
                          decoration: BoxDecoration(
                            color: Colors.grey.withValues(alpha: 0.35),
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                      ),
                      Text(
                        isId
                            ? 'Pilih Lokasi & Arah Kiblat'
                            : 'Select Location & Qibla',
                        style: const TextStyle(
                          fontSize: 16.5,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                      const SizedBox(height: 10),
                      if (kIsWeb) ...[
                        FilledButton.icon(
                          style: FilledButton.styleFrom(
                            backgroundColor: const Color(0xFF10B981),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                          onPressed: () {
                            Navigator.of(sheetCtx).pop();
                            unawaited(_detectGpsLocation());
                          },
                          icon: const Icon(Icons.gps_fixed_rounded, size: 18),
                          label: Text(
                            isId
                                ? 'Deteksi Lokasi GPS Otomatis'
                                : 'Detect Current GPS Location',
                            style: const TextStyle(fontWeight: FontWeight.w800),
                          ),
                        ),
                        const SizedBox(height: 10),
                      ],
                      TextField(
                        decoration: InputDecoration(
                          prefixIcon: const Icon(Icons.search_rounded),
                          hintText: isId
                              ? 'Cari kota (mis. Surabaya, Bandung, Makassar)...'
                              : 'Search city...',
                          isDense: true,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        onChanged: (v) => setSheetState(() => query = v),
                      ),
                      const SizedBox(height: 10),
                      Expanded(
                        child: ListView.builder(
                          controller: scrollCtrl,
                          itemCount: filtered.length,
                          itemBuilder: (_, idx) {
                            final c = filtered[idx];
                            final bool selected = c.id == activeCity.id;
                            final double bearing =
                                QiblaMath.bearingDeg(c.latitude, c.longitude);
                            final double dist =
                                QiblaMath.distanceKm(c.latitude, c.longitude);
                            return ListTile(
                              selected: selected,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                              leading: Icon(
                                selected
                                    ? Icons.check_circle_rounded
                                    : Icons.location_city_rounded,
                                color: selected
                                    ? const Color(0xFF10B981)
                                    : Colors.grey,
                              ),
                              title: Text(
                                c.name,
                                style: const TextStyle(fontWeight: FontWeight.w800),
                              ),
                              subtitle: Text(
                                '${c.countryLabel} • Kiblat ${bearing.toStringAsFixed(1)}° • ${_formatThousand(dist.round())} km',
                                style: const TextStyle(fontSize: 12),
                              ),
                              onTap: () {
                                unawaited(PrayerScheduleService.instance.setCity(c));
                                Navigator.of(sheetCtx).pop();
                              },
                            );
                          },
                        ),
                      ),
                    ],
                  ),
                );
              },
            );
          },
        );
      },
    );
  }

  String _formatThousand(int n) {
    final s = n.toString();
    final buf = StringBuffer();
    for (int i = 0; i < s.length; i++) {
      if (i > 0 && (s.length - i) % 3 == 0) buf.write('.');
      buf.write(s[i]);
    }
    return buf.toString();
  }
}
