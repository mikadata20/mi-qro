import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../audio/quran_audio_service.dart';
import '../core/app_state.dart';
import '../core/live_sholat_engine.dart';
import '../core/live_sholat_sensors.dart';
import '../core/prayer_flow_models.dart';
import '../core/prayer_ring_remote_service.dart';
import '../core/prayer_schedule_service.dart';
import '../core/sholat_posture.dart';
import 'sajadah_smart_view.dart';
import 'widgets/animated_sholat_rig.dart';
import 'widgets/dialogs/prayer_ring_remote_sheet.dart';
import 'widgets/mipray_kids_widgets.dart';

/// Full-screen "Sajadah Pintar" Live Sholat mode.
///
/// Designed to be placed at the front of the prayer mat (1–1.5m distance) on a
/// pure black OLED canvas so the user can pray hands-free while the figure and
/// rakaat counter follow automatically via voice, proximity sensor, and timer.
class LiveSholatScreen extends StatefulWidget {
  final PrayerSlotKind initialSlot;

  /// Optional test/initial override to start directly in active mode.
  final bool autoStart;

  const LiveSholatScreen({
    super.key,
    this.initialSlot = PrayerSlotKind.subuh,
    this.autoStart = false,
  });

  static Future<void> show(
    BuildContext context, {
    PrayerSlotKind initialSlot = PrayerSlotKind.subuh,
  }) {
    return Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => LiveSholatScreen(initialSlot: initialSlot),
      ),
    );
  }

  @override
  State<LiveSholatScreen> createState() => _LiveSholatScreenState();
}

class _LiveSholatScreenState extends State<LiveSholatScreen> {
  static const List<PrayerSlotKind> _fiveWaktu = [
    PrayerSlotKind.subuh,
    PrayerSlotKind.dzuhur,
    PrayerSlotKind.ashar,
    PrayerSlotKind.maghrib,
    PrayerSlotKind.isya,
  ];

  late PrayerSlotKind _slot;
  bool _includeQunutSubuh = false;
  bool _khusyukAdultMode = false; // false = Anak/Mualaf (figure + cue), true = Dewasa (giant rakaat)
  bool _useVoice = true;
  bool _useProximity = true;
  bool _useHaptics = true;
  bool _dimCanvas = false;
  double _tempo = 1.0;

  late LiveSholatEngine _engine;
  final LiveSholatMicMonitor _mic = LiveSholatMicMonitor();
  StreamSubscription<bool>? _proxSub;
  StreamSubscription<double>? _lightSub;
  Timer? _tickTimer;
  final Stopwatch _clock = Stopwatch();

  bool _micAvailable = false;
  bool _asrActive = false;
  bool _proximityAvailable = false;
  bool _lightAvailable = false;
  LiveSholatReport? _report;

  String? _matchedCueText;
  Timer? _matchedCueTimer;
  String? _alertBanner;
  Color _alertColor = const Color(0xFF10B981);
  Timer? _alertTimer;

  @override
  void initState() {
    super.initState();
    _slot = widget.initialSlot.isFiveDailyFardhu
        ? widget.initialSlot
        : PrayerSlotKind.subuh;
    _engine = _createEngine();
    unawaited(QuranAudioService.instance.stop());
    unawaited(_probeSensors());
    unawaited(_initRingRemote());
    if (!kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.android ||
            defaultTargetPlatform == TargetPlatform.iOS)) {
      unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky));
    }
    if (widget.autoStart) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_startLivePrayer());
      });
    }
  }

  Future<void> _initRingRemote() async {
    final ring = PrayerRingRemoteService.instance;
    await ring.ensureLoaded();
    if (!mounted) return;
    await ring.registerConsumer(
      'live_sholat',
      onAction: _handleRingAction,
    );
  }

  void _handleRingAction(PrayerRingAction action, RingSignalEvent event) {
    if (!mounted || _report != null) return;
    if (!_engine.started) {
      if (action == PrayerRingAction.nextAyah ||
          action == PrayerRingAction.nextRakaat) {
        unawaited(_startLivePrayer());
      }
      return;
    }

    switch (action) {
      case PrayerRingAction.nextAyah:
        _engine.next();
        _showAlertBanner(
          _isId ? 'Ring • Gerakan Berikutnya' : 'Ring • Next Posture',
          const Color(0xFF10B981),
        );
        break;
      case PrayerRingAction.prevAyah:
        _engine.previous();
        _showAlertBanner(
          _isId ? 'Ring • Gerakan Sebelumnya' : 'Ring • Previous Posture',
          const Color(0xFF38BDF8),
        );
        break;
      case PrayerRingAction.nextRakaat:
        _engine.adjustRakaat(1);
        break;
      case PrayerRingAction.toggleMic:
        if (_engine.paused) {
          _engine.resume(_nowSec);
          _showAlertBanner(
            _isId ? 'Ring • Sholat Dilanjutkan' : 'Ring • Resumed',
            const Color(0xFF10B981),
          );
        } else {
          _engine.pause(_nowSec);
          _showAlertBanner(
            _isId ? 'Ring • Sholat Dijeda' : 'Ring • Paused',
            const Color(0xFFF59E0B),
          );
        }
        break;
      case PrayerRingAction.toggleTalqin:
      case PrayerRingAction.toggleSambungAyat:
      case PrayerRingAction.toggleTajwid:
      case PrayerRingAction.toggleHideAyat:
      case PrayerRingAction.toggleTranslation:
      case PrayerRingAction.togglePlayerMode:
      case PrayerRingAction.none:
        break;
    }
  }

  LiveSholatEngine _createEngine() {
    final plan = LiveSholatPlan.build(
      slot: _slot,
      includeQunutSubuh: _includeQunutSubuh,
    );
    final engine = LiveSholatEngine(
      plan: plan,
      useVoice: _useVoice,
      useProximity: _useProximity,
      useLightSensor: _useProximity,
      tempo: _tempo,
    );
    engine.proximityAvailable = _proximityAvailable;
    engine.lightSensorAvailable = _lightAvailable;
    engine.onKeywordConsumed = AppState.instance.requestLiveSholatAsrReset;
    engine.onStageChanged = _handleStageChanged;
    engine.onAlert = _handleAlert;
    engine.onFinished = _handleFinished;
    engine.addListener(_onEngineChanged);
    return engine;
  }

  Future<void> _probeSensors() async {
    final results = await Future.wait<bool>([
      ProximitySensorService.instance.isAvailable(),
      AmbientLightSensorService.instance.isAvailable(),
    ]);
    if (!mounted) return;
    setState(() {
      _proximityAvailable = results[0];
      _lightAvailable = results[1];
      _engine.proximityAvailable = _proximityAvailable;
      _engine.lightSensorAvailable = _lightAvailable;
    });
  }

  void _onEngineChanged() {
    if (mounted) setState(() {});
  }

  double get _nowSec => _clock.elapsedMilliseconds / 1000.0;

  bool get _isId => AppState.instance.isIndonesian;

  Future<void> _startLivePrayer() async {
    _report = null;
    _engine.removeListener(_onEngineChanged);
    _engine.dispose();
    _engine = _createEngine();

    _clock
      ..reset()
      ..start();

    _engine.start(_nowSec);
    _tickTimer?.cancel();
    _tickTimer = Timer.periodic(const Duration(milliseconds: 250), (_) {
      _engine.tick(_nowSec);
    });
    if (mounted) setState(() {});

    // Attach mic & proximity sensors asynchronously so the OLED canvas opens instantaneously.
    unawaited(_attachLiveSensors());
  }

  Future<void> _attachLiveSensors() async {
    if (_useVoice) {
      final asrOk = await AppState.instance.setLiveSholatAsrListening(
        true,
        onTranscript: _onAsrTranscript,
      );
      if (!mounted || !_engine.started || _report != null) {
        if (asrOk) {
          unawaited(AppState.instance.setLiveSholatAsrListening(false));
        }
        return;
      }
      _asrActive = asrOk;
      final micOk = await _mic.start(preferPassive: asrOk);
      if (!mounted || !_engine.started || _report != null) {
        await _mic.stop();
        if (asrOk) {
          unawaited(AppState.instance.setLiveSholatAsrListening(false));
        }
        return;
      }
      _micAvailable = micOk;
      _mic.speaking.removeListener(_onMicSpeakingChanged);
      _mic.speaking.addListener(_onMicSpeakingChanged);
      _mic.calibrating.removeListener(_onCalibratingChanged);
      _mic.calibrating.addListener(_onCalibratingChanged);
    } else {
      _asrActive = false;
      _micAvailable = false;
    }

    if (_useProximity && _proximityAvailable) {
      await _proxSub?.cancel();
      _proxSub = ProximitySensorService.instance.watch().listen((near) {
        _engine.onProximity(near, _nowSec);
      });
    }
    if (_useProximity && _lightAvailable) {
      await _lightSub?.cancel();
      _lightSub = AmbientLightSensorService.instance.watch().listen((lux) {
        _engine.onLightLux(lux, _nowSec);
      });
    }
    if (mounted) setState(() {});
  }

  void _onCalibratingChanged() {
    if (mounted) setState(() {});
  }

  void _onAsrTranscript(String text, bool isFinal) {
    final bool matched = _engine.onTranscript(text, _nowSec, isFinal: isFinal);
    if (!matched || !mounted) return;
    final kw = _engine.lastKeyword;
    if (kw == null) return;
    final String label = switch (kw) {
      LiveSholatKeyword.takbir => 'Allahu Akbar ✓',
      LiveSholatKeyword.samiAllah => "Sami'allahu ✓",
      LiveSholatKeyword.fatihahEnd => 'Al-Fatihah ✓',
      LiveSholatKeyword.salam => 'Salam ✓',
    };
    _matchedCueTimer?.cancel();
    setState(() => _matchedCueText = label);
    _matchedCueTimer = Timer(const Duration(seconds: 2), () {
      if (mounted) setState(() => _matchedCueText = null);
    });
  }

  void _onMicSpeakingChanged() {
    _engine.onVoice(_mic.speaking.value, _nowSec);
  }

  Future<void> _stopLiveHardware() async {
    _tickTimer?.cancel();
    _tickTimer = null;
    _matchedCueTimer?.cancel();
    _matchedCueTimer = null;
    _mic.speaking.removeListener(_onMicSpeakingChanged);
    _mic.calibrating.removeListener(_onCalibratingChanged);
    await _mic.stop();
    if (_asrActive || AppState.instance.isLiveSholatAsrListening) {
      _asrActive = false;
      unawaited(AppState.instance.setLiveSholatAsrListening(false));
    }
    await _proxSub?.cancel();
    _proxSub = null;
    await _lightSub?.cancel();
    _lightSub = null;
  }

  void _handleStageChanged(
    LiveSholatStage? from,
    LiveSholatStage to,
    LiveSholatSource by,
  ) {
    if (!_useHaptics) return;
    if (from == null) {
      unawaited(HapticFeedback.mediumImpact());
      return;
    }
    if (to.rakaat != from.rakaat) {
      // Double pulse for new rakaat
      unawaited(_vibratePattern(2));
    } else {
      unawaited(HapticFeedback.lightImpact());
    }
  }

  void _handleAlert(LiveSholatAlert alert) {
    final bool isId = _isId;
    switch (alert) {
      case LiveSholatAlert.firstSittingReminder:
        _showAlertBanner(
          isId
              ? 'Duduk Tasyahud Awal (Rakaat 2) — setelah selesai berdiri lagi'
              : 'First Tashahhud (Rakaat 2) — rise after completing',
          const Color(0xFF10B981),
        );
        if (_useHaptics) unawaited(_vibratePattern(2));
        break;
      case LiveSholatAlert.finalSittingReminder:
        _showAlertBanner(
          isId
              ? 'Tasyahud Akhir — JANGAN berdiri lagi, akhiri dengan Salam'
              : 'Final Tashahhud — do NOT stand up again, finish with Salam',
          const Color(0xFFF59E0B),
        );
        if (_useHaptics) unawaited(_vibratePattern(3));
        break;
      case LiveSholatAlert.unexpectedSujud:
        _showAlertBanner(
          isId
              ? 'Sujud tak terduga terdeteksi — periksa rakaat / pertimbangkan Sujud Sahwi'
              : 'Unexpected sujud detected — check rakaat or consider Sujud Sahwi',
          const Color(0xFFEF4444),
        );
        if (_useHaptics) unawaited(_vibratePattern(3));
        break;
      case LiveSholatAlert.rakaatCorrected:
        _showAlertBanner(
          isId
              ? 'Rakaat disesuaikan manual ke Rakaat ${_engine.currentRakaat}'
              : 'Rakaat manually adjusted to Rakaat ${_engine.currentRakaat}',
          const Color(0xFF38BDF8),
        );
        break;
    }
  }

  void _showAlertBanner(String text, Color color) {
    _alertTimer?.cancel();
    if (!mounted) return;
    setState(() {
      _alertBanner = text;
      _alertColor = color;
    });
    _alertTimer = Timer(const Duration(seconds: 5), () {
      if (mounted) setState(() => _alertBanner = null);
    });
  }

  Future<void> _vibratePattern(int pulses) async {
    for (int i = 0; i < pulses; i++) {
      try {
        await HapticFeedback.heavyImpact();
      } catch (_) {}
      if (i + 1 < pulses) {
        await Future<void>.delayed(const Duration(milliseconds: 160));
      }
    }
  }

  void _handleFinished() {
    unawaited(_finishWithReport());
  }

  Future<void> _finishWithReport() async {
    final report = _engine.buildReport();
    if (mounted) {
      setState(() => _report = report);
    }
    if (AppState.instance.isKidsMode) {
      unawaited(
        AppState.instance.awardKidsProgress(
          xp: 50,
          coins: 20,
          streakDelta: 1,
        ),
      );
      if (report.slot.isFiveDailyFardhu) {
        unawaited(PrayerScheduleService.instance.markSlotCompleted(report.slot));
      }
    }
    if (_useHaptics) unawaited(_vibratePattern(2));
    unawaited(_stopLiveHardware());
  }

  @override
  void dispose() {
    _alertTimer?.cancel();
    _matchedCueTimer?.cancel();
    _tickTimer?.cancel();
    unawaited(
      PrayerRingRemoteService.instance.unregisterConsumer('live_sholat'),
    );
    _mic.speaking.removeListener(_onMicSpeakingChanged);
    _mic.calibrating.removeListener(_onCalibratingChanged);
    _mic.dispose();
    if (_asrActive || AppState.instance.isLiveSholatAsrListening) {
      unawaited(AppState.instance.setLiveSholatAsrListening(false));
    }
    unawaited(_proxSub?.cancel());
    unawaited(_lightSub?.cancel());
    _engine.removeListener(_onEngineChanged);
    _engine.dispose();
    super.dispose();
  }

  String _formatDuration(double sec) {
    final total = sec.round().clamp(0, 35999);
    final m = total ~/ 60;
    final s = total % 60;
    return '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final bool isId = _isId;
    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: _report != null
            ? _buildReportView(context, _report!, isId)
            : (_engine.started
                ? _buildLivePrayerCanvas(context, isId)
                : _buildSetupView(context, isId)),
      ),
    );
  }

  // ===========================================================================
  // 1. PRE-START SETUP VIEW
  // ===========================================================================
  Widget _buildSetupView(BuildContext context, bool isId) {
    const Color emerald = Color(0xFF10B981);
    const Color gold = Color(0xFFD4AF37);
    final int totalRakaat = LiveSholatPlan.rakaatCountFor(_slot);

    return Column(
      children: [
        // Compact 48px Setup Header Row
        SizedBox(
          height: 48,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Row(
              children: [
                IconButton(
                  constraints:
                      const BoxConstraints.tightFor(width: 34, height: 34),
                  padding: EdgeInsets.zero,
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.arrow_back_rounded,
                      color: Colors.white, size: 20),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    isId ? 'Mode Live Sholat' : 'Live Sholat Mode',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                ValueListenableBuilder<PrayerRingInputMode>(
                  valueListenable:
                      PrayerRingRemoteService.instance.inputModeNotifier,
                  builder: (context, ringMode, _) {
                    final bool active = ringMode.ringActive;
                    final Color chipCol =
                        active ? emerald : const Color(0xFF38BDF8);
                    return InkWell(
                      key: const ValueKey('live_sholat_ring_setup_btn'),
                      borderRadius: BorderRadius.circular(12),
                      onTap: () => unawaited(
                        showPrayerRingRemoteSheet(
                          context,
                          forceDark: true,
                          initialTestContext: PrayerRingTestContext.sajadah,
                        ),
                      ),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 4),
                        decoration: BoxDecoration(
                          color: chipCol.withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: chipCol.withValues(alpha: 0.45),
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              active
                                  ? Icons.bluetooth_connected_rounded
                                  : Icons.bluetooth_rounded,
                              color: chipCol,
                              size: 13,
                            ),
                            const SizedBox(width: 3),
                            Text(
                              'Ring',
                              style: TextStyle(
                                color: chipCol,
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
                  borderRadius: BorderRadius.circular(12),
                  onTap: () => unawaited(
                    SajadahSmartScreen.show(context, initialTab: 0),
                  ),
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                    decoration: BoxDecoration(
                      color: gold.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: gold.withValues(alpha: 0.45)),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.explore_rounded, color: gold, size: 13),
                        const SizedBox(width: 4),
                        Text(
                          isId ? 'Kiblat' : 'Qibla',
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
                if (MediaQuery.of(context).size.width >= 440) ...[
                  const SizedBox(width: 6),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                    decoration: BoxDecoration(
                      color: emerald.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: emerald.withValues(alpha: 0.4)),
                    ),
                    child: Text(
                      isId ? 'Sajadah Pintar' : 'Smart Mat',
                      style: const TextStyle(
                        color: emerald,
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Compact Preview stage card
                Container(
                  padding:
                      const EdgeInsets.symmetric(vertical: 12, horizontal: 14),
                  decoration: BoxDecoration(
                    color: const Color(0xFF0A1411),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: emerald.withValues(alpha: 0.35),
                    ),
                  ),
                  child: Column(
                    children: [
                      AnimatedSholatRig(
                        posture: SholatPosture.qiyamRead,
                        size: 110,
                        accentColor: emerald,
                        figureColor: Colors.white,
                        isPlaying: true,
                      ),
                      const SizedBox(height: 6),
                      Text(
                        '${_slot.label(isId: isId)} • $totalRakaat ${isId ? "Rakaat" : "Rakaats"}',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 16.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        isId
                            ? 'Layar OLED gelap, deteksi kata Arab offline AI + sensor sujud'
                            : 'Pure OLED canvas, offline Arabic AI keyword + sujud fusion',
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: Colors.white60,
                          fontSize: 11.5,
                        ),
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 16),
                Text(
                  isId ? 'Pilih Sholat 5 Waktu' : 'Select 5-Daily Prayer',
                  style: const TextStyle(
                    color: Colors.white70,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: _fiveWaktu.map((s) {
                    final selected = s == _slot;
                    final r = LiveSholatPlan.rakaatCountFor(s);
                    return ChoiceChip(
                      label: Text('${s.label(isId: isId)} (${r}R)'),
                      selected: selected,
                      selectedColor: emerald,
                      backgroundColor: const Color(0xFF121A17),
                      labelStyle: TextStyle(
                        color: selected ? Colors.black : Colors.white,
                        fontWeight: FontWeight.w700,
                        fontSize: 12.5,
                      ),
                      side: BorderSide(
                        color: selected ? emerald : Colors.white12,
                      ),
                      onSelected: (_) => setState(() => _slot = s),
                    );
                  }).toList(),
                ),

                if (_slot == PrayerSlotKind.subuh) ...[
                  const SizedBox(height: 10),
                  _buildOptionTile(
                    icon: Icons.volunteer_activism_rounded,
                    color: gold,
                    title: isId ? 'Sertakan Doa Qunut Subuh' : 'Include Fajr Qunut',
                    subtitle: isId
                        ? 'Tambahkan langkah Qunut setelah I\'tidal Rakaat 2'
                        : 'Insert Qunut step after Rakaat 2 I\'tidal',
                    value: _includeQunutSubuh,
                    onChanged: (v) => setState(() => _includeQunutSubuh = v),
                  ),
                ],

                const SizedBox(height: 14),
                Text(
                  isId ? 'Tampilan Layar' : 'Display Mode',
                  style: const TextStyle(
                    color: Colors.white70,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: _buildModeCard(
                        selected: !_khusyukAdultMode,
                        icon: Icons.accessibility_new_rounded,
                        title: isId ? 'Anak / Mualaf' : 'Guided Figure',
                        subtitle: isId
                            ? 'Gambar besar + bacaan'
                            : 'Large figure + cue',
                        onTap: () => setState(() => _khusyukAdultMode = false),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _buildModeCard(
                        selected: _khusyukAdultMode,
                        icon: Icons.visibility_off_rounded,
                        title: isId ? 'Dewasa (Khusyuk)' : 'Minimal Khusyuk',
                        subtitle: isId
                            ? 'Angka rakaat besar saja'
                            : 'Giant rakaat number only',
                        onTap: () => setState(() => _khusyukAdultMode = true),
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 14),
                Text(
                  isId ? 'Sensor & Panduan Otomatis' : 'Sensors & Auto-Follow',
                  style: const TextStyle(
                    color: Colors.white70,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 8),
                _buildOptionTile(
                  icon: Icons.auto_awesome_rounded,
                  color: emerald,
                  title: isId
                      ? 'AI Kata Bacaan & Kalibrasi Mic'
                      : 'AI Arabic Keywords & Mic Calibration',
                  subtitle: isId
                      ? 'Kenali Allahu Akbar, Sami\'allahu, Aamiin, Salam + kalibrasi 1,5 dtk'
                      : 'Recognizes Allahu Akbar, Sami\'allahu, Aamiin, Salam + 1.5s auto-cal',
                  value: _useVoice,
                  onChanged: (v) => setState(() => _useVoice = v),
                ),
                const SizedBox(height: 8),
                _buildOptionTile(
                  icon: Icons.sensors_rounded,
                  color: (_proximityAvailable || _lightAvailable)
                      ? const Color(0xFF38BDF8)
                      : Colors.white38,
                  title: isId
                      ? 'Fusion Sensor Sujud (Proximity + Cahaya)'
                      : 'Sujud Sensor Fusion (Proximity + Light)',
                  subtitle: (_proximityAvailable || _lightAvailable)
                      ? (isId
                          ? 'Aktif — deteksi dahi & bayangan cahaya saat sujud otomatis hitung rakaat'
                          : 'Active — forehead proximity & light-drop shadow detection count sujud')
                      : (isId
                          ? 'Tidak tersedia di perangkat/web ini (otomatis pakai AI + Mic + Timer)'
                          : 'Not available on this device/web (uses AI + Mic + Timer)'),
                  value: _useProximity && (_proximityAvailable || _lightAvailable),
                  onChanged: (_proximityAvailable || _lightAvailable)
                      ? (v) => setState(() => _useProximity = v)
                      : null,
                ),
                const SizedBox(height: 8),
                _buildOptionTile(
                  icon: Icons.vibration_rounded,
                  color: gold,
                  title: isId
                      ? 'Panduan Getaran (Haptic)'
                      : 'Haptic Vibration Guide',
                  subtitle: isId
                      ? '1× pindah posisi • 2× rakaat baru • 3× Tasyahud Akhir'
                      : '1× posture • 2× new rakaat • 3× final sitting',
                  value: _useHaptics,
                  onChanged: (v) => setState(() => _useHaptics = v),
                ),

                const SizedBox(height: 14),
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    Text(
                      isId ? 'Tempo Cadangan:' : 'Fallback Pace:',
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final entry in [
                          (0.8, isId ? 'Cepat' : 'Fast'),
                          (1.0, 'Normal'),
                          (1.3, isId ? 'Tenang' : 'Calm'),
                        ])
                          ChoiceChip(
                            label: Text(entry.$2),
                            selected: (_tempo - entry.$1).abs() < 0.05,
                            selectedColor: emerald,
                            backgroundColor: const Color(0xFF121A17),
                            labelStyle: TextStyle(
                              color: (_tempo - entry.$1).abs() < 0.05
                                  ? Colors.black
                                  : Colors.white70,
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                            ),
                            onSelected: (_) => setState(() => _tempo = entry.$1),
                          ),
                      ],
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 14),
          child: SizedBox(
            width: double.infinity,
            height: 54,
            child: ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: emerald,
                foregroundColor: Colors.black,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(18),
                ),
              ),
              onPressed: () => unawaited(_startLivePrayer()),
              icon: const Icon(Icons.play_arrow_rounded, size: 26),
              label: Text(
                isId
                    ? 'Mulai Sholat Live (${_slot.label(isId: true)})'
                    : 'Start Live Prayer (${_slot.label(isId: false)})',
                style: const TextStyle(
                  fontSize: 15.5,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildModeCard({
    required bool selected,
    required IconData icon,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) {
    const Color emerald = Color(0xFF10B981);
    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: selected ? emerald.withValues(alpha: 0.16) : const Color(0xFF101614),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: selected ? emerald : Colors.white12,
            width: selected ? 1.5 : 1,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: selected ? emerald : Colors.white60, size: 22),
            const SizedBox(height: 6),
            Text(
              title,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 13,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              subtitle,
              style: const TextStyle(color: Colors.white60, fontSize: 11),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildOptionTile({
    required IconData icon,
    required Color color,
    required String title,
    required String subtitle,
    required bool value,
    required ValueChanged<bool>? onChanged,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: const Color(0xFF101614),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white10),
      ),
      child: Row(
        children: [
          Icon(icon, color: color, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  subtitle,
                  style: const TextStyle(
                    color: Colors.white60,
                    fontSize: 11,
                  ),
                ),
              ],
            ),
          ),
          Switch(
            value: value,
            activeTrackColor: const Color(0xFF10B981),
            onChanged: onChanged,
          ),
        ],
      ),
    );
  }

  // ===========================================================================
  // 2. ACTIVE LIVE SHOLAT FULL-SCREEN PICTURE CANVAS
  // ===========================================================================
  Widget _buildLivePrayerCanvas(BuildContext context, bool isId) {
    const Color emerald = Color(0xFF10B981);
    const Color gold = Color(0xFFD4AF37);
    final stage = _engine.currentStage;
    final totalRakaat = _engine.plan.totalRakaat;
    final double opacity = _dimCanvas ? 0.55 : 1.0;

    return Opacity(
      opacity: opacity,
      child: Column(
        children: [
          // Top compact status bar
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: const Color(0xFF0E1D17),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: emerald.withValues(alpha: 0.4)),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 7,
                        height: 7,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: _engine.paused ? gold : emerald,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        '${_slot.label(isId: isId)} • ${_formatDuration(_engine.totalElapsed)}',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                // Live sensor indicators
                if (_micAvailable)
                  ValueListenableBuilder<double>(
                    valueListenable: _mic.level,
                    builder: (_, lvl, __) => _sensorChip(
                      icon: _asrActive
                          ? Icons.auto_awesome_rounded
                          : Icons.mic_rounded,
                      active: _engine.isSpeaking || lvl > 0.12 || _asrActive,
                      color: emerald,
                    ),
                  ),
                if (_mic.calibrating.value && _micAvailable) ...[
                  const SizedBox(width: 6),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                    decoration: BoxDecoration(
                      color: gold.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: gold.withValues(alpha: 0.45)),
                    ),
                    child: Text(
                      isId ? 'Kalibrasi' : 'Calibrating',
                      style: const TextStyle(
                        color: gold,
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
                if (_engine.sujudSensorActive) ...[
                  const SizedBox(width: 6),
                  _sensorChip(
                    icon: Icons.sensors_rounded,
                    active: _engine.isNear,
                    color: const Color(0xFF38BDF8),
                  ),
                ],
                const SizedBox(width: 6),
                ValueListenableBuilder<PrayerRingInputMode>(
                  valueListenable:
                      PrayerRingRemoteService.instance.inputModeNotifier,
                  builder: (context, ringMode, _) {
                    final bool active = ringMode.ringActive;
                    return InkWell(
                      key: const ValueKey('live_sholat_ring_oled_btn'),
                      borderRadius: BorderRadius.circular(10),
                      onTap: () => unawaited(
                        showPrayerRingRemoteSheet(
                          context,
                          forceDark: true,
                          initialTestContext: PrayerRingTestContext.sajadah,
                        ),
                      ),
                      child: _sensorChip(
                        icon: active
                            ? Icons.bluetooth_connected_rounded
                            : Icons.bluetooth_rounded,
                        active: active,
                        color: active ? emerald : const Color(0xFF38BDF8),
                      ),
                    );
                  },
                ),
                if (_matchedCueText != null) ...[
                  const SizedBox(width: 6),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: emerald.withValues(alpha: 0.22),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: emerald.withValues(alpha: 0.7)),
                    ),
                    child: Text(
                      _matchedCueText!,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 10.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],
                const Spacer(),
                IconButton(
                  tooltip: isId ? 'Redupkan Layar' : 'Dim Screen',
                  onPressed: () => setState(() => _dimCanvas = !_dimCanvas),
                  icon: Icon(
                    _dimCanvas
                        ? Icons.brightness_low_rounded
                        : Icons.brightness_6_rounded,
                    color: Colors.white70,
                    size: 20,
                  ),
                ),
                IconButton(
                  tooltip: _khusyukAdultMode
                      ? (isId ? 'Tampilkan Gambar' : 'Show Figure')
                      : (isId ? 'Mode Khusyuk' : 'Khusyuk Mode'),
                  onPressed: () =>
                      setState(() => _khusyukAdultMode = !_khusyukAdultMode),
                  icon: Icon(
                    _khusyukAdultMode
                        ? Icons.accessibility_new_rounded
                        : Icons.visibility_off_rounded,
                    color: Colors.white70,
                    size: 20,
                  ),
                ),
              ],
            ),
          ),

          // Alert banner (Penjaga Rakaat / Tasyahud Akhir / Unexpected Sujud)
          if (_alertBanner != null)
            Container(
              width: double.infinity,
              margin: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: _alertColor.withValues(alpha: 0.2),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: _alertColor.withValues(alpha: 0.7)),
              ),
              child: Text(
                _alertBanner!,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),

          // Main Distance-Readable Center Stage (1–1.5m)
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final double rigSize = math
                    .min(constraints.maxWidth * 0.68, constraints.maxHeight * 0.52)
                    .clamp(150.0, 290.0);

                return Center(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.symmetric(horizontal: 18),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (_khusyukAdultMode) ...[
                          // Giant OLED Rakaat Number for Adults (Khusyuk Mode)
                          Text(
                            '${stage.rakaat}',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 132,
                              fontWeight: FontWeight.w900,
                              height: 0.95,
                            ),
                          ),
                          Text(
                            isId
                                ? 'RAKAAT DARI $totalRakaat'
                                : 'RAKAAT OF $totalRakaat',
                            style: const TextStyle(
                              color: emerald,
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 2.0,
                            ),
                          ),
                          const SizedBox(height: 16),
                          _buildRakaatDots(stage.rakaat, totalRakaat),
                          const SizedBox(height: 22),
                          Text(
                            stage.posture.label(isId: isId),
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              color: Colors.white70,
                              fontSize: 22,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ] else ...[
                          // Full-Screen Picture Mode (Anak / Mualaf / Guided)
                          AnimatedSholatRig(
                            posture: stage.posture,
                            size: rigSize,
                            accentColor: stage.posture == SholatPosture.tasyahudAkhir
                                ? gold
                                : emerald,
                            figureColor: Colors.white,
                            isPlaying: !_engine.paused,
                          ),
                          const SizedBox(height: 12),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Text(
                                isId
                                    ? 'Rakaat ${stage.rakaat} / $totalRakaat'
                                    : 'Rakaat ${stage.rakaat} / $totalRakaat',
                                style: const TextStyle(
                                  color: gold,
                                  fontSize: 28,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                              const SizedBox(width: 12),
                              _buildRakaatDots(stage.rakaat, totalRakaat),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Text(
                            stage.posture.label(isId: isId),
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 26,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(height: 10),
                          Text(
                            stage.posture.arabicDhikr,
                            textDirection: TextDirection.rtl,
                            textAlign: TextAlign.center,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontFamily: 'HafsSmart',
                              color: emerald,
                              fontSize: 25,
                              height: 1.5,
                            ),
                          ),
                          if (stage.posture.latinCue != null) ...[
                            const SizedBox(height: 4),
                            Text(
                              stage.posture.latinCue!,
                              textAlign: TextAlign.center,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white60,
                                fontSize: 13.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ],

                        if (_engine.nextStage != null) ...[
                          const SizedBox(height: 14),
                          Text(
                            isId
                                ? 'Berikutnya: ${_engine.nextStage!.posture.shortLabel(isId: true)}'
                                : 'Next: ${_engine.nextStage!.posture.shortLabel(isId: false)}',
                            style: const TextStyle(
                              color: Colors.white38,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                );
              },
            ),
          ),

          // Bottom Compact Controls
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 6, 12, 12),
            child: Row(
              children: [
                _ctrlBtn(
                  icon: Icons.skip_previous_rounded,
                  tooltip: isId ? 'Posisi Sebelumnya' : 'Previous',
                  onTap: _engine.previous,
                ),
                const SizedBox(width: 8),
                _ctrlBtn(
                  icon: _engine.paused
                      ? Icons.play_arrow_rounded
                      : Icons.pause_rounded,
                  tooltip: _engine.paused
                      ? (isId ? 'Lanjutkan' : 'Resume')
                      : (isId ? 'Jeda' : 'Pause'),
                  highlight: _engine.paused,
                  onTap: () {
                    if (_engine.paused) {
                      _engine.resume(_nowSec);
                    } else {
                      _engine.pause(_nowSec);
                    }
                  },
                ),
                const SizedBox(width: 8),
                _ctrlBtn(
                  icon: Icons.skip_next_rounded,
                  tooltip: isId ? 'Lanjut Posisi' : 'Next Posture',
                  onTap: _engine.next,
                ),
                const Spacer(),
                // Manual Rakaat Guard +/-
                Container(
                  decoration: BoxDecoration(
                    color: const Color(0xFF111815),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: Colors.white12),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        tooltip: isId ? 'Kurangi Rakaat' : 'Rakaat -1',
                        onPressed: () => _engine.adjustRakaat(-1),
                        icon: const Icon(Icons.remove_rounded,
                            color: Colors.white70, size: 18),
                      ),
                      Text(
                        'R${stage.rakaat}',
                        style: const TextStyle(
                          color: gold,
                          fontSize: 12,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        tooltip: isId ? 'Tambah Rakaat' : 'Rakaat +1',
                        onPressed: () => _engine.adjustRakaat(1),
                        icon: const Icon(Icons.add_rounded,
                            color: Colors.white70, size: 18),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                TextButton(
                  style: TextButton.styleFrom(
                    foregroundColor: const Color(0xFFFCA5A5),
                    backgroundColor: const Color(0x33EF4444),
                    padding:
                        const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  onPressed: () => unawaited(_finishWithReport()),
                  child: Text(
                    isId ? 'Selesai' : 'Finish',
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _sensorChip({
    required IconData icon,
    required bool active,
    required Color color,
  }) {
    return Container(
      padding: const EdgeInsets.all(6),
      decoration: BoxDecoration(
        color: active ? color.withValues(alpha: 0.25) : Colors.white10,
        shape: BoxShape.circle,
        border: Border.all(
          color: active ? color : Colors.white12,
        ),
      ),
      child: Icon(icon, size: 14, color: active ? color : Colors.white38),
    );
  }

  Widget _ctrlBtn({
    required IconData icon,
    required String tooltip,
    required VoidCallback onTap,
    bool highlight = false,
  }) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Container(
          width: 42,
          height: 42,
          decoration: BoxDecoration(
            color: highlight
                ? const Color(0xFF10B981)
                : const Color(0xFF111815),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: Colors.white12),
          ),
          child: Icon(
            icon,
            color: highlight ? Colors.black : Colors.white,
            size: 22,
          ),
        ),
      ),
    );
  }

  Widget _buildRakaatDots(int current, int total) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: List.generate(total, (i) {
        final r = i + 1;
        final isActive = r == current;
        final isDone = r < current;
        return Container(
          width: isActive ? 22 : 10,
          height: 10,
          margin: const EdgeInsets.symmetric(horizontal: 3),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(6),
            color: isActive
                ? const Color(0xFFD4AF37)
                : (isDone ? const Color(0xFF10B981) : Colors.white24),
          ),
        );
      }),
    );
  }

  // ===========================================================================
  // 3. POST-PRAYER "RAPOR KHUSYUK"
  // ===========================================================================
  Widget _buildReportView(
    BuildContext context,
    LiveSholatReport report,
    bool isId,
  ) {
    const Color emerald = Color(0xFF10B981);
    const Color amber = Color(0xFFF59E0B);

    final sujudAvg = _averageOf(
      report.averageSeconds,
      const [SholatPosture.sujud1, SholatPosture.sujud2],
    );
    final rukuAvg = report.averageSeconds[SholatPosture.ruku];
    final itidalAvg = report.averageSeconds[SholatPosture.itidal];
    final dudukAvg = report.averageSeconds[SholatPosture.dudukAntaraDuaSujud];

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
          child: Row(
            children: [
              const Icon(Icons.auto_awesome_rounded, color: emerald, size: 22),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  isId ? 'Rapor Khusyuk Sholat' : 'Prayer Khusyuk Report',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 18,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
              IconButton(
                onPressed: () => Navigator.of(context).pop(),
                icon: const Icon(Icons.close_rounded, color: Colors.white70),
              ),
            ],
          ),
        ),
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (AppState.instance.isKidsMode) ...[
                  MiPrayKidsCelebrationBanner(
                    title: isId
                        ? 'Alhamdulillah! Sholat Pintar Selesai! 🏆'
                        : 'Alhamdulillah! Smart Prayer Complete! 🏆',
                    subtitle: isId
                        ? 'Stiker sholat ${report.slot.label(isId: true)} hari ini otomatis tercentang!'
                        : "Today's ${report.slot.label(isId: false)} star sticker is now unlocked!",
                    xpBadge: '+50 XP',
                  ),
                  const SizedBox(height: 12),
                ],
                // Summary Hero Card
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: const Color(0xFF0A1914),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: emerald.withValues(alpha: 0.45)),
                  ),
                  child: Column(
                    children: [
                      Text(
                        '${report.slot.label(isId: isId)} • ${report.completedRakaat}/${report.totalRakaat} Rakaat',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 20,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        isId
                            ? 'Total durasi ${_formatDuration(report.totalSeconds)} • ${report.keywordTransitions} kata AI • ${report.proximityTransitions + report.lightTransitions} sensor sujud • ${report.voiceTransitions} jeda suara'
                            : 'Total ${_formatDuration(report.totalSeconds)} • ${report.keywordTransitions} AI keywords • ${report.proximityTransitions + report.lightTransitions} sujud sensors • ${report.voiceTransitions} voice',
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: Colors.white70,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),

                // Sujud Sahwi warning if any doubt / missing rakaat
                if (report.suggestSujudSahwi) ...[
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: amber.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: amber.withValues(alpha: 0.65)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Icon(Icons.warning_amber_rounded,
                                color: amber, size: 20),
                            const SizedBox(width: 8),
                            Text(
                              isId
                                  ? 'Pengingat Sujud Sahwi'
                                  : 'Sujud Sahwi Reminder',
                              style: const TextStyle(
                                color: amber,
                                fontSize: 14,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          isId
                              ? 'Terdeteksi rakaat belum lengkap atau koreksi/sujud tak terduga. Jika ragu jumlah rakaat, tambahkan rakaat yang kurang lalu lakukan Sujud Sahwi (2× sujud) sebelum atau sesudah salam.'
                              : 'Missing rakaat or unexpected movement was recorded. If unsure, complete the missing rakaat and perform Sujud Sahwi (2 prostrations).',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 12.5,
                            height: 1.4,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],

                const SizedBox(height: 14),
                Text(
                  isId ? 'Rata-rata Tuma\'ninah per Posisi' : 'Average Tuma\'ninah per Posture',
                  style: const TextStyle(
                    color: Colors.white70,
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 8),
                _metricRow(
                  isId ? 'Ruku\'' : 'Ruku\'',
                  rukuAvg,
                  minTarget: 3.0,
                  isId: isId,
                ),
                _metricRow(
                  isId ? 'I\'tidal' : 'I\'tidal',
                  itidalAvg,
                  minTarget: 2.0,
                  isId: isId,
                ),
                _metricRow(
                  isId ? 'Sujud (rata-rata)' : 'Sujud (average)',
                  sujudAvg,
                  minTarget: 3.0,
                  isId: isId,
                ),
                _metricRow(
                  isId ? 'Duduk Antara 2 Sujud' : 'Sitting Between Sujud',
                  dudukAvg,
                  minTarget: 2.0,
                  isId: isId,
                ),

                if (report.shortTumaninah.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: const Color(0xFF18140C),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: amber.withValues(alpha: 0.4)),
                    ),
                    child: Text(
                      isId
                          ? 'Catatan Tuma\'ninah: ${report.shortTumaninah.length} gerakan terdeteksi lebih cepat dari standar sunnah (minimal 3× tasbih / ~3 detik). Coba perlambat sedikit di sholat berikutnya.'
                          : 'Tuma\'ninah note: ${report.shortTumaninah.length} movement(s) were faster than recommended (~3s for 3× tasbih).',
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 12,
                        height: 1.4,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 14),
          child: Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.white,
                    side: const BorderSide(color: Colors.white24),
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                  ),
                  onPressed: () {
                    setState(() {
                      _report = null;
                      _engine.removeListener(_onEngineChanged);
                      _engine.dispose();
                      _engine = _createEngine();
                    });
                  },
                  child: Text(
                    isId ? 'Sholat Lagi' : 'Pray Again',
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: emerald,
                    foregroundColor: Colors.black,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                  ),
                  onPressed: () => Navigator.of(context).pop(),
                  child: Text(
                    isId ? 'Selesai' : 'Done',
                    style: const TextStyle(fontWeight: FontWeight.w900),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  double? _averageOf(
    Map<SholatPosture, double> map,
    List<SholatPosture> postures,
  ) {
    final vals = [for (final p in postures) if (map[p] != null) map[p]!];
    if (vals.isEmpty) return null;
    return vals.reduce((a, b) => a + b) / vals.length;
  }

  Widget _metricRow(
    String label,
    double? seconds, {
    required double minTarget,
    required bool isId,
  }) {
    final bool hasVal = seconds != null;
    final bool good = hasVal && seconds >= minTarget;
    final Color statusColor = !hasVal
        ? Colors.white38
        : (good ? const Color(0xFF10B981) : const Color(0xFFF59E0B));

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      decoration: BoxDecoration(
        color: const Color(0xFF101614),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.white10),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 13.5,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          Text(
            hasVal ? '${seconds.toStringAsFixed(1)} dtk' : '—',
            style: TextStyle(
              color: statusColor,
              fontSize: 14,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(width: 8),
          Icon(
            !hasVal
                ? Icons.remove_circle_outline_rounded
                : (good
                    ? Icons.check_circle_rounded
                    : Icons.schedule_rounded),
            color: statusColor,
            size: 18,
          ),
        ],
      ),
    );
  }
}
