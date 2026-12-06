import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/app_state.dart';
import '../core/live_sholat_engine.dart';
import '../core/live_sholat_sensors.dart';
import '../core/prayer_flow_models.dart';
import '../core/prayer_schedule_service.dart';
import '../core/qibla_compass_service.dart';
import '../core/qibla_math.dart';
import 'live_sholat_view.dart';
import 'sholat_tutor_view.dart';
import 'widgets/prayer_posture_widget.dart';
import 'widgets/qibla_compass_dial.dart';

class _TasbihPreset {
  final String id;
  final String arabic;
  final String latin;
  final String meaningId;
  final String meaningEn;
  final int target;

  const _TasbihPreset({
    required this.id,
    required this.arabic,
    required this.latin,
    required this.meaningId,
    required this.meaningEn,
    required this.target,
  });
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
      arabic: 'أَسْتَغْفِرُ اللَّهَ الْعَظِيمَ',
      latin: 'Astaghfirullahal \'Azhim',
      meaningId: 'Aku memohon ampun kepada Allah Yang Maha Agung',
      meaningEn: 'I seek forgiveness from Allah the Almighty',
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

  // Tasbih & checklist state (Tab 3)
  int _tasbihIndex = 1; // Default Subhanallah (33x)
  int _tasbihCount = 0;
  bool _checkWudhu = false;
  bool _checkQiblaLocked = false;
  bool _checkDnd = false;
  bool _checkPlacement = false;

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
    unawaited(_initSensors());
    _clockTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) setState(() => _now = DateTime.now());
    });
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
    _compassSub?.cancel();
    _proxTestSub?.cancel();
    _clockTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final app = AppState.instance;
    final bool isDark = app.isDarkMode;
    final bool isId = app.isIndonesian;

    final Color bg = isDark ? const Color(0xFF06120E) : const Color(0xFFF3FAF7);
    final Color surface = isDark ? const Color(0xFF0B1C16) : Colors.white;
    final Color textCol =
        isDark ? const Color(0xFFF1F5F9) : const Color(0xFF062C22);
    final Color subCol =
        isDark ? const Color(0xFF94A3B8) : const Color(0xFF475569);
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

        return Scaffold(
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
                      surface: surface,
                      textCol: textCol,
                      subCol: subCol,
                      emerald: emerald,
                    ),

                    // Segmented 3-Tab Pill
                    Padding(
                      padding: const EdgeInsets.fromLTRB(14, 4, 14, 8),
                      child: Container(
                        padding: const EdgeInsets.all(4),
                        decoration: BoxDecoration(
                          color: isDark
                              ? const Color(0xFF0B1C16)
                              : Colors.white.withValues(alpha: 0.92),
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                            color: isDark
                                ? Colors.white.withValues(alpha: 0.10)
                                : emerald.withValues(alpha: 0.18),
                          ),
                        ),
                        child: Row(
                          children: [
                            _segmentTab(
                              key: const ValueKey('sajadah_tab_kiblat'),
                              index: 0,
                              icon: Icons.explore_rounded,
                              label: isId ? 'Kompas Kiblat' : 'Qibla',
                              isDark: isDark,
                              emerald: emerald,
                              textCol: textCol,
                              subCol: subCol,
                            ),
                            _segmentTab(
                              key: const ValueKey('sajadah_tab_live'),
                              index: 1,
                              icon: Icons.sensors_rounded,
                              label: isId ? 'Sajadah Pintar' : 'Smart Mat',
                              isDark: isDark,
                              emerald: emerald,
                              textCol: textCol,
                              subCol: subCol,
                            ),
                            _segmentTab(
                              key: const ValueKey('sajadah_tab_dzikir'),
                              index: 2,
                              icon: Icons.fingerprint_rounded,
                              label: isId ? 'Dzikir & Siap' : 'Tasbih',
                              isDark: isDark,
                              emerald: emerald,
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
      },
    );
  }

  Widget _buildHeader(
    BuildContext context, {
    required PrayerCityPreset city,
    required double qiblaDeg,
    required bool isDark,
    required bool isId,
    required Color surface,
    required Color textCol,
    required Color subCol,
    required Color emerald,
  }) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 8, 14, 4),
      child: Row(
        children: [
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
                  isId ? 'Sajadah Smart' : 'Smart Sajadah',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: textCol,
                    fontSize: 17.5,
                    fontWeight: FontWeight.w900,
                    height: 1.15,
                  ),
                ),
                Text(
                  isId
                      ? 'Kompas Kiblat • Sensor Sujud • Tasbih'
                      : 'Qibla Compass • Sujud Sensor • Tasbih',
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
          const SizedBox(width: 8),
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
        onTap: () => setState(() => _tabIndex = index),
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
    final bool isTilted =
        _hasLiveCompassData && !_manualMode && (_pitchDeg.abs() > 12 || _rollDeg.abs() > 12);

    final String guideText = isAligned
        ? (isId
            ? '✓ TEPAT ARAH KIBLAT — Hamparkan Sajadah'
            : '✓ ALIGNED WITH QIBLA — Lay Down Mat')
        : (delta > 0
            ? (isId
                ? 'Putar ke Kanan ${delta.abs().round()}° ↻'
                : 'Turn Right ${delta.abs().round()}° ↻')
            : (isId
                ? 'Putar ke Kiri ${delta.abs().round()}° ↺'
                : 'Turn Left ${delta.abs().round()}° ↺'));

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Live Alignment Coaching Banner
          AnimatedContainer(
            key: const ValueKey('qibla_alignment_banner'),
            duration: const Duration(milliseconds: 220),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: isAligned
                    ? [
                        emerald.withValues(alpha: isDark ? 0.34 : 0.20),
                        gold.withValues(alpha: isDark ? 0.24 : 0.14),
                      ]
                    : [
                        surface,
                        surface,
                      ],
              ),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: isAligned
                    ? emerald
                    : (isDark
                        ? Colors.white.withValues(alpha: 0.10)
                        : gold.withValues(alpha: 0.35)),
                width: isAligned ? 1.6 : 1.0,
              ),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  isAligned
                      ? Icons.verified_rounded
                      : (delta > 0
                          ? Icons.rotate_right_rounded
                          : Icons.rotate_left_rounded),
                  size: 19,
                  color: isAligned ? emerald : gold,
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    guideText,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: isAligned ? (isDark ? Colors.white : const Color(0xFF065F46)) : textCol,
                      fontSize: 13.5,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 10),

          // Precision Dial + Interactive Drag Support in Manual Mode
          Center(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final double dialSize =
                    (MediaQuery.sizeOf(context).width - 64).clamp(220.0, 290.0);
                return GestureDetector(
                  onHorizontalDragUpdate: showManualSlider
                      ? (d) {
                          setState(() {
                            _manualHeadingDeg =
                                QiblaMath.normalizeDeg(_manualHeadingDeg - d.delta.dx * 0.8);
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
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                decoration: BoxDecoration(
                  color: gold.withValues(alpha: isDark ? 0.16 : 0.12),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: gold.withValues(alpha: 0.4)),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.screen_rotation_alt_rounded, size: 15, color: gold),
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
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: surface,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: isDark
                          ? Colors.white.withValues(alpha: 0.08)
                          : Colors.black.withValues(alpha: 0.06),
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        _hasLiveCompassData && !_manualMode
                            ? Icons.compass_calibration_rounded
                            : Icons.tune_rounded,
                        size: 16,
                        color: emerald,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          _hasLiveCompassData && !_manualMode
                              ? (isId ? 'Sensor Kompas Aktif' : 'Live Compass Active')
                              : (isId
                                  ? 'Mode Putar Manual (Tanpa Sensor)'
                                  : 'Manual Dial Mode'),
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
                              color: emerald,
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
                  borderRadius: BorderRadius.circular(12),
                  onTap: () => _showCalibrationDialog(context, isDark, isId),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                    decoration: BoxDecoration(
                      color: (_compassAccuracy <= 1 ? gold : surface)
                          .withValues(alpha: _compassAccuracy <= 1 ? 0.18 : 1.0),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: _compassAccuracy <= 1
                            ? gold
                            : (isDark
                                ? Colors.white.withValues(alpha: 0.08)
                                : Colors.black.withValues(alpha: 0.06)),
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.all_inclusive_rounded,
                          size: 16,
                          color: _compassAccuracy <= 1 ? gold : emerald,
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
              padding: const EdgeInsets.fromLTRB(12, 6, 12, 4),
              decoration: BoxDecoration(
                color: surface,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: isDark
                      ? Colors.white.withValues(alpha: 0.08)
                      : emerald.withValues(alpha: 0.18),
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
                            color: emerald,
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

          const SizedBox(height: 10),

          // 3 Compact Telemetry Cards
          Row(
            children: [
              Expanded(
                child: _telemetryCard(
                  icon: Icons.explore_rounded,
                  accent: emerald,
                  label: isId ? 'Arah Kiblat' : 'Qibla Angle',
                  value:
                      '${qiblaDeg.toStringAsFixed(1)}° ${QiblaMath.cardinalShort(qiblaDeg, isId: isId)}',
                  surface: surface,
                  textCol: textCol,
                  subCol: subCol,
                  isDark: isDark,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _telemetryCard(
                  icon: Icons.public_rounded,
                  accent: const Color(0xFF0EA5E9),
                  label: isId ? 'Jarak Ka\'bah' : 'Ka\'bah Dist.',
                  value: '${_formatThousand(distKm.round())} km',
                  surface: surface,
                  textCol: textCol,
                  subCol: subCol,
                  isDark: isDark,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _telemetryCard(
                  icon: Icons.wb_sunny_rounded,
                  accent: gold,
                  label: isId ? 'Matahari' : 'Sun Ref.',
                  value: solarAzimuth != null
                      ? '${solarAzimuth.round()}° ${QiblaMath.cardinalShort(solarAzimuth, isId: isId)}'
                      : (isId ? 'Malam' : 'Night'),
                  surface: surface,
                  textCol: textCol,
                  subCol: subCol,
                  isDark: isDark,
                ),
              ),
            ],
          ),

          const SizedBox(height: 14),

          // Primary CTA to Launch Sajadah Pintar
          SizedBox(
            height: 50,
            child: ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: emerald,
                foregroundColor: Colors.white,
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
              ),
              onPressed: () => setState(() => _tabIndex = 1),
              icon: const Icon(Icons.sensors_rounded, size: 20),
              label: Text(
                isId
                    ? 'Lanjut Mulai Sajadah Pintar →'
                    : 'Continue to Smart Prayer Mat →',
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ),
          ),
        ],
      ),
    );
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
                      LiveSholatScreen.show(context, initialSlot: _selectedSlot),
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
    required Color surface,
    required Color textCol,
    required Color subCol,
    required Color emerald,
    required Color gold,
  }) {
    final preset = _tasbihPresets[_tasbihIndex];
    final double progress =
        (_tasbihCount / preset.target).clamp(0.0, 1.0);
    final bool doneTarget = _tasbihCount >= preset.target;

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Tasbih Presets Selector
          SizedBox(
            height: 36,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: _tasbihPresets.length,
              separatorBuilder: (_, __) => const SizedBox(width: 8),
              itemBuilder: (context, i) {
                final item = _tasbihPresets[i];
                final bool sel = i == _tasbihIndex;
                return ChoiceChip(
                  label: Text('${item.latin} (${item.target}×)'),
                  selected: sel,
                  selectedColor: emerald,
                  backgroundColor: surface,
                  labelStyle: TextStyle(
                    color: sel ? Colors.white : textCol,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                  ),
                  side: BorderSide(
                    color: sel
                        ? emerald
                        : (isDark
                            ? Colors.white.withValues(alpha: 0.12)
                            : Colors.black.withValues(alpha: 0.08)),
                  ),
                  onSelected: (_) {
                    setState(() {
                      _tasbihIndex = i;
                      _tasbihCount = 0;
                    });
                  },
                );
              },
            ),
          ),

          const SizedBox(height: 12),

          // Tactile Haptic Tasbih Tap Ring
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: surface,
              borderRadius: BorderRadius.circular(22),
              border: Border.all(
                color: doneTarget
                    ? gold
                    : (isDark
                        ? Colors.white.withValues(alpha: 0.09)
                        : emerald.withValues(alpha: 0.20)),
              ),
            ),
            child: Column(
              children: [
                Text(
                  preset.arabic,
                  textDirection: TextDirection.rtl,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontFamily: 'HafsSmart',
                    color: doneTarget ? gold : textCol,
                    fontSize: 28,
                    height: 1.5,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  isId ? preset.meaningId : preset.meaningEn,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: subCol,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 14),
                GestureDetector(
                  key: const ValueKey('sajadah_tasbih_tap_btn'),
                  onTap: () {
                    final int next = _tasbihCount + 1;
                    setState(() => _tasbihCount = next);
                    if (next == preset.target) {
                      unawaited(HapticFeedback.heavyImpact());
                    } else {
                      unawaited(HapticFeedback.lightImpact());
                    }
                  },
                  child: SizedBox(
                    width: 158,
                    height: 158,
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        SizedBox(
                          width: 154,
                          height: 154,
                          child: CircularProgressIndicator(
                            value: progress,
                            strokeWidth: 9,
                            backgroundColor: isDark
                                ? Colors.white.withValues(alpha: 0.08)
                                : emerald.withValues(alpha: 0.12),
                            valueColor: AlwaysStoppedAnimation<Color>(
                              doneTarget ? gold : emerald,
                            ),
                          ),
                        ),
                        Container(
                          width: 130,
                          height: 130,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: (doneTarget ? gold : emerald)
                                .withValues(alpha: isDark ? 0.16 : 0.10),
                          ),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Text(
                                '$_tasbihCount',
                                key: const ValueKey('sajadah_tasbih_count'),
                                style: TextStyle(
                                  color: textCol,
                                  fontSize: 36,
                                  fontWeight: FontWeight.w900,
                                  height: 1.0,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                '/ ${preset.target}',
                                style: TextStyle(
                                  color: subCol,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                isId ? 'Ketuk Tasbih' : 'Tap Counter',
                                style: TextStyle(
                                  color: doneTarget ? gold : emerald,
                                  fontSize: 10.5,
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
                const SizedBox(height: 12),
                Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 10,
                  runSpacing: 8,
                  children: [
                    OutlinedButton.icon(
                      key: const ValueKey('sajadah_tasbih_reset_btn'),
                      onPressed: () => setState(() => _tasbihCount = 0),
                      icon: const Icon(Icons.refresh_rounded, size: 17),
                      label: Text(isId ? 'Reset' : 'Reset'),
                    ),
                    FilledButton.icon(
                      style: FilledButton.styleFrom(backgroundColor: emerald),
                      onPressed: () {
                        setState(() {
                          _tasbihIndex = (_tasbihIndex + 1) % _tasbihPresets.length;
                          _tasbihCount = 0;
                        });
                      },
                      icon: const Icon(Icons.skip_next_rounded, size: 18),
                      label: Text(isId ? 'Dzikir Berikut' : 'Next Dzikir'),
                    ),
                  ],
                ),
              ],
            ),
          ),

          const SizedBox(height: 14),

          Text(
            isId ? 'Checklist Persiapan Khusyuk' : 'Prayer Preparation Checklist',
            style: TextStyle(
              color: textCol,
              fontSize: 13.5,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 8),

          Container(
            padding: const EdgeInsets.all(8),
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
              children: [
                _checkItemTile(
                  icon: Icons.water_drop_rounded,
                  title: isId ? 'Sudah Berwudhu Sempurna' : 'Wudhu Completed',
                  checked: _checkWudhu,
                  emerald: emerald,
                  textCol: textCol,
                  subCol: subCol,
                  onTap: () => setState(() => _checkWudhu = !_checkWudhu),
                ),
                _checkItemTile(
                  icon: Icons.explore_rounded,
                  title: isId ? 'Arah Kiblat Sudah Tepat' : 'Qibla Direction Aligned',
                  checked: _checkQiblaLocked,
                  emerald: emerald,
                  textCol: textCol,
                  subCol: subCol,
                  onTap: () =>
                      setState(() => _checkQiblaLocked = !_checkQiblaLocked),
                ),
                _checkItemTile(
                  icon: Icons.do_not_disturb_on_rounded,
                  title: isId
                      ? 'Aktifkan Mode Hening / Jangan Ganggu'
                      : 'Enable Silent / Do Not Disturb Mode',
                  checked: _checkDnd,
                  emerald: emerald,
                  textCol: textCol,
                  subCol: subCol,
                  onTap: () => setState(() => _checkDnd = !_checkDnd),
                ),
                _checkItemTile(
                  icon: Icons.smartphone_rounded,
                  title: isId
                      ? 'Posisi HP di Ujung Depan Sajadah'
                      : 'Phone Placed at Front of Prayer Mat',
                  checked: _checkPlacement,
                  emerald: emerald,
                  textCol: textCol,
                  subCol: subCol,
                  onTap: () =>
                      setState(() => _checkPlacement = !_checkPlacement),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _checkItemTile({
    required IconData icon,
    required String title,
    required bool checked,
    required Color emerald,
    required Color textCol,
    required Color subCol,
    required VoidCallback onTap,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
        child: Row(
          children: [
            Icon(icon, size: 18, color: checked ? emerald : subCol),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                title,
                style: TextStyle(
                  color: textCol,
                  fontSize: 12.8,
                  fontWeight: FontWeight.w700,
                  decoration: checked ? TextDecoration.lineThrough : null,
                ),
              ),
            ),
            Icon(
              checked
                  ? Icons.check_box_rounded
                  : Icons.check_box_outline_blank_rounded,
              size: 21,
              color: checked ? emerald : subCol.withValues(alpha: 0.6),
            ),
          ],
        ),
      ),
    );
  }

  Widget _telemetryCard({
    required IconData icon,
    required Color accent,
    required String label,
    required String value,
    required Color surface,
    required Color textCol,
    required Color subCol,
    required bool isDark,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
      decoration: BoxDecoration(
        color: surface,
        borderRadius: BorderRadius.circular(15),
        border: Border.all(
          color: isDark
              ? Colors.white.withValues(alpha: 0.08)
              : Colors.black.withValues(alpha: 0.06),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 14.5, color: accent),
              const SizedBox(width: 4),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: subCol,
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 5),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              value,
              style: TextStyle(
                color: textCol,
                fontSize: 13.5,
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
        ],
      ),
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
