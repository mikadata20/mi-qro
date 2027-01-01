import 'dart:async';
import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/adhan_clock_service.dart';
import '../core/app_state.dart';
import '../core/hijri_calendar_helper.dart';
import '../core/prayer_flow_models.dart';
import '../core/prayer_schedule_service.dart';
import '../core/qibla_math.dart';
import 'sajadah_smart_view.dart';
import 'sholat_tutor_view.dart';
import 'widgets/adhan_clock_painters.dart';

/// Original Mi-Pray Smart Adhan & Desk Clock ("Jam Adzan Pintar").
///
/// Features an uncluttered, museum-grade Smart Desk Clock layout in both
/// **Landscape Panorama** and **Portrait Stand** orientations:
/// - Clean top HUD: live time + status (left), Hijri & Gregorian date (center),
///   ambient temperature & city (right).
/// - Unobstructed procedural illuminated Islamic mosque panorama (4 original
///   Mi-Pray themes, zero copied photography).
/// - Statement **Astrolabe-Mihrab Analog** clock (tap clock to toggle cleanly
///   to **Khat-Digital** mode).
/// - Unified smoked-glass horizontal **5-Waktu Bar** with radiant active/next
///   prayer highlight & Mosque emblem Uji Adzan button.
/// - Clean circular bottom action launcher (**Mode Imam**, **Tasbih**,
///   **Kiblat**, **Panduan**, and **`•••` Menu/Pengaturan**).
class AdhanClockScreen extends StatefulWidget {
  final VoidCallback? onOpenPrayerMode;
  final VoidCallback? onOpenImamSetup;

  const AdhanClockScreen({
    super.key,
    this.onOpenPrayerMode,
    this.onOpenImamSetup,
  });

  static Future<void> show(
    BuildContext context, {
    VoidCallback? onOpenPrayerMode,
    VoidCallback? onOpenImamSetup,
  }) {
    return Navigator.of(context).push<void>(
      PageRouteBuilder<void>(
        opaque: true,
        transitionDuration: const Duration(milliseconds: 300),
        reverseTransitionDuration: const Duration(milliseconds: 220),
        pageBuilder: (_, __, ___) => AdhanClockScreen(
          onOpenPrayerMode: onOpenPrayerMode,
          onOpenImamSetup: onOpenImamSetup,
        ),
        transitionsBuilder: (_, anim, __, child) => FadeTransition(
          opacity: CurvedAnimation(parent: anim, curve: Curves.easeOutCubic),
          child: child,
        ),
      ),
    );
  }

  @override
  State<AdhanClockScreen> createState() => _AdhanClockScreenState();
}

class _AdhanClockScreenState extends State<AdhanClockScreen>
    with SingleTickerProviderStateMixin {
  final AdhanClockService _adhan = AdhanClockService.instance;
  final PrayerScheduleService _schedule = PrayerScheduleService.instance;

  late final AnimationController _ambientCtrl;
  Timer? _clockTimer;
  DateTime _now = DateTime.now();

  bool _forcedLandscape = false;
  bool _immersiveMode = false;
  bool _showDoaSetelahAdzan = false;

  DateTime? _iqomahEndsAt;
  PrayerSlotKind? _iqomahSlot;

  @override
  void initState() {
    super.initState();
    _ambientCtrl = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 18),
    )..repeat();

    unawaited(_initServices());

    _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      final now = DateTime.now();
      setState(() {
        _now = now;
        if (_iqomahEndsAt != null && !now.isBefore(_iqomahEndsAt!)) {
          _iqomahEndsAt = null;
        }
      });

      final snap = _schedule.computeSchedule(now: now);
      final triggerSlot = _adhan.checkAutoTriggerSlot(snap, now);
      if (triggerSlot != null) {
        final isId = AppState.instance.isIndonesian;
        unawaited(_adhan.playAdhan(slot: triggerSlot, isId: isId));
      }
    });
  }

  Future<void> _initServices() async {
    await Future.wait([
      _schedule.ensureLoaded(),
      _adhan.ensureLoaded(),
    ]);
    unawaited(_adhan.refreshWeatherIfNeeded(_schedule.cityNotifier.value));
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _clockTimer?.cancel();
    _ambientCtrl.dispose();
    if (_forcedLandscape) {
      unawaited(SystemChrome.setPreferredOrientations(const []));
    }
    if (_immersiveMode) {
      unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge));
    }
    super.dispose();
  }

  void _toggleOrientation() {
    if (kIsWeb) return;
    HapticFeedback.lightImpact();
    setState(() => _forcedLandscape = !_forcedLandscape);
    if (_forcedLandscape) {
      unawaited(
        SystemChrome.setPreferredOrientations(const [
          DeviceOrientation.landscapeLeft,
          DeviceOrientation.landscapeRight,
        ]),
      );
    } else {
      unawaited(SystemChrome.setPreferredOrientations(const []));
    }
  }

  void _toggleImmersive() {
    HapticFeedback.selectionClick();
    setState(() => _immersiveMode = !_immersiveMode);
    if (!kIsWeb) {
      unawaited(
        SystemChrome.setEnabledSystemUIMode(
          _immersiveMode
              ? SystemUiMode.immersiveSticky
              : SystemUiMode.edgeToEdge,
        ),
      );
    }
  }

  void _toggleClockStyle() {
    HapticFeedback.selectionClick();
    final cur = _adhan.settingsNotifier.value;
    final nextStyle = cur.clockStyle == AdhanClockStyle.astrolabeAnalog
        ? AdhanClockStyle.khatDigital
        : AdhanClockStyle.astrolabeAnalog;
    unawaited(_adhan.updateSettings(cur.copyWith(clockStyle: nextStyle)));
  }

  void _cycleSceneTheme() {
    HapticFeedback.selectionClick();
    final cur = _adhan.settingsNotifier.value;
    const themes = AdhanSceneTheme.values;
    final nextIdx = (themes.indexOf(cur.sceneTheme) + 1) % themes.length;
    unawaited(_adhan.updateSettings(cur.copyWith(sceneTheme: themes[nextIdx])));
  }

  void _startIqomahTimer(PrayerSlotKind slot) {
    HapticFeedback.mediumImpact();
    final mins = _adhan.settingsNotifier.value.iqomahMinutes;
    setState(() {
      _iqomahSlot = slot;
      _iqomahEndsAt = DateTime.now().add(Duration(minutes: mins));
    });
  }

  void _cancelIqomahTimer() {
    setState(() {
      _iqomahEndsAt = null;
      _iqomahSlot = null;
    });
  }

  double _computePrayerProgress(PrayerScheduleSnapshot snap, DateTime now) {
    DateTime prevTime = snap.timeForSlot(snap.activeSlot);
    if (prevTime.isAfter(now)) {
      prevTime = prevTime.subtract(const Duration(days: 1));
    }
    final totalSec = snap.nextSlotTime.difference(prevTime).inSeconds;
    if (totalSec <= 0) return 0.0;
    final elapsedSec = now.difference(prevTime).inSeconds;
    return (elapsedSec / totalSec).clamp(0.0, 1.0);
  }

  String _formatPrayerTime(DateTime dt, {required bool use24Hour}) {
    if (use24Hour) {
      return '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
    }
    final h12 = dt.hour % 12 == 0 ? 12 : dt.hour % 12;
    final suffix = dt.hour >= 12 ? 'PM' : 'AM';
    return '$h12:${dt.minute.toString().padLeft(2, '0')} $suffix';
  }

  String _formatTopClock(DateTime dt, {required bool use24Hour}) {
    if (use24Hour) {
      return '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
    }
    final h12 = dt.hour % 12 == 0 ? 12 : dt.hour % 12;
    return '$h12:${dt.minute.toString().padLeft(2, '0')}';
  }

  String _formatCountdownHms(DateTime target, DateTime now) {
    final diff = target.difference(now);
    if (diff.isNegative) return '00:00:00';
    final h = diff.inHours.toString().padLeft(2, '0');
    final m = (diff.inMinutes % 60).toString().padLeft(2, '0');
    final s = (diff.inSeconds % 60).toString().padLeft(2, '0');
    return '$h:$m:$s';
  }

  String _formatIqomahMmSs(DateTime endsAt, DateTime now) {
    final diff = endsAt.difference(now);
    if (diff.isNegative) return '00:00';
    final m = diff.inMinutes.toString().padLeft(2, '0');
    final s = (diff.inSeconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    final bool isId = AppState.instance.isIndonesian;

    return ListenableBuilder(
      listenable: Listenable.merge([
        _adhan.settingsNotifier,
        _adhan.playbackNotifier,
        _adhan.weatherNotifier,
        _schedule.cityNotifier,
        _schedule.completedTodayNotifier,
      ]),
      builder: (context, _) {
        final cfg = _adhan.settingsNotifier.value;
        final playback = _adhan.playbackNotifier.value;
        final weather = _adhan.weatherNotifier.value;
        final city = _schedule.cityNotifier.value;
        final doneSet = _schedule.completedTodayNotifier.value;
        final snap = _schedule.computeSchedule(now: _now, city: city);
        final hijri = HijriDate.fromGregorian(
          _now,
          dayOffset: cfg.hijriDayOffset,
        );
        final qiblaDeg = QiblaMath.bearingDeg(city.latitude, city.longitude);
        final progress = _computePrayerProgress(snap, _now);

        return Scaffold(
          backgroundColor: const Color(0xFF040A12),
          body: Stack(
            fit: StackFit.expand,
            children: [
              // 1. Original Mi-Pray Luminous Mosque & Celestial Panorama Backdrop
              AnimatedBuilder(
                animation: _ambientCtrl,
                builder: (_, __) => CustomPaint(
                  painter: MiPraySkyHorizonPainter(
                    theme: cfg.sceneTheme,
                    snapshot: snap,
                    now: _now,
                    ambientPhase: _ambientCtrl.value,
                  ),
                  size: Size.infinite,
                ),
              ),

              // 2. Adaptive Landscape Panorama / Portrait Stand Foreground
              SafeArea(
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final bool isLandscape =
                        constraints.maxWidth > constraints.maxHeight * 1.08 &&
                            constraints.maxWidth >= 560;
                    if (isLandscape) {
                      return _buildLandscapePanoramaLayout(
                        context,
                        constraints: constraints,
                        isId: isId,
                        cfg: cfg,
                        city: city,
                        snap: snap,
                        hijri: hijri,
                        qiblaDeg: qiblaDeg,
                        progress: progress,
                        weather: weather,
                        doneSet: doneSet,
                        playback: playback,
                      );
                    }
                    return _buildPortraitLayout(
                      context,
                      constraints: constraints,
                      isId: isId,
                      cfg: cfg,
                      city: city,
                      snap: snap,
                      hijri: hijri,
                      qiblaDeg: qiblaDeg,
                      progress: progress,
                      weather: weather,
                      doneSet: doneSet,
                      playback: playback,
                    );
                  },
                ),
              ),

              // 3. Live Adhan Calling / Lafadz & Doa Overlay
              if (playback.isPlaying || playback.isLoading)
                _buildAdhanCallingOverlay(
                  context,
                  isId: isId,
                  playback: playback,
                  city: city,
                ),
            ],
          ),
        );
      },
    );
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // LANDSCAPE PANORAMA DESK CLOCK LAYOUT (Signature Uncluttered Smart Clock)
  // ═══════════════════════════════════════════════════════════════════════════

  Widget _buildLandscapePanoramaLayout(
    BuildContext context, {
    required BoxConstraints constraints,
    required bool isId,
    required AdhanClockSettings cfg,
    required PrayerCityPreset city,
    required PrayerScheduleSnapshot snap,
    required HijriDate hijri,
    required double qiblaDeg,
    required double progress,
    required AdhanWeatherInfo? weather,
    required Set<PrayerSlotKind> doneSet,
    required AdhanPlaybackState playback,
  }) {
    final bool tightH = constraints.maxHeight < 420;
    final double analogSize = math.min(
      constraints.maxHeight * (tightH ? 0.49 : 0.54),
      constraints.maxWidth * 0.30,
    ).clamp(132.0, 255.0);

    return Column(
      children: [
        // 1. Clean Top Smart-Clock HUD: Time+Signal (L) | Hijri+Date (C) | Weather+City (R)
        Padding(
          padding: EdgeInsets.fromLTRB(16, tightH ? 6 : 10, 16, 0),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Top-Left: Subtle Back + Live Time + Signal + Quick Style/Theme buttons
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  InkWell(
                    key: const ValueKey('adhan_clock_back_btn'),
                    onTap: () => Navigator.of(context).pop(),
                    borderRadius: BorderRadius.circular(999),
                    child: Padding(
                      padding: const EdgeInsets.all(4),
                      child: Icon(
                        Icons.arrow_back_ios_new_rounded,
                        size: 15,
                        color: Colors.white.withValues(alpha: 0.72),
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  Text(
                    _formatTopClock(_now, use24Hour: cfg.use24Hour),
                    style: TextStyle(
                      fontFamily: 'cairo',
                      fontSize: tightH ? 18 : 22,
                      fontWeight: FontWeight.w800,
                      color: Colors.white,
                      height: 1.0,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  const SizedBox(width: 7),
                  Icon(
                    Icons.wifi_rounded,
                    size: tightH ? 16 : 19,
                    color: const Color(0xFF99F6E4).withValues(alpha: 0.88),
                  ),
                  const SizedBox(width: 8),
                  _TinyHudChip(
                    key: const ValueKey('adhan_clock_style_btn'),
                    icon: cfg.clockStyle == AdhanClockStyle.astrolabeAnalog
                        ? Icons.looks_two_rounded
                        : Icons.access_time_filled_rounded,
                    tooltip: cfg.clockStyle == AdhanClockStyle.astrolabeAnalog
                        ? (isId ? 'Mode Digital' : 'Digital Mode')
                        : (isId ? 'Mode Analog' : 'Analog Mode'),
                    onTap: _toggleClockStyle,
                  ),
                  const SizedBox(width: 5),
                  _TinyHudChip(
                    key: const ValueKey('adhan_clock_theme_btn'),
                    icon: Icons.palette_rounded,
                    accent: const Color(0xFFFDE68A),
                    tooltip: cfg.sceneTheme.label(isId: isId),
                    onTap: _cycleSceneTheme,
                  ),
                ],
              ),

              // Top-Center: Prominent Hijri + Gregorian Date + subtle countdown pill
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      hijri.format(isId: isId),
                      textAlign: TextAlign.center,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: 'cairo',
                        fontSize: tightH ? 16 : 21,
                        fontWeight: FontWeight.w800,
                        color: Colors.white,
                        height: 1.1,
                        shadows: const [
                          Shadow(color: Colors.black54, blurRadius: 8),
                        ],
                      ),
                    ),
                    const SizedBox(height: 1),
                    Text(
                      HijriDate.formatGregorian(_now, isId: isId),
                      textAlign: TextAlign.center,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: 'cairo',
                        fontSize: tightH ? 11 : 13,
                        fontWeight: FontWeight.w600,
                        color: Colors.white.withValues(alpha: 0.84),
                      ),
                    ),
                  ],
                ),
              ),

              // Top-Right: Ambient Weather/Qibla + City (tappable to change city)
              InkWell(
                onTap: () => _showCityPickerSheet(context, isId: isId),
                borderRadius: BorderRadius.circular(12),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            weather != null
                                ? Icons.wb_sunny_rounded
                                : Icons.explore_rounded,
                            size: tightH ? 18 : 22,
                            color: const Color(0xFFFBBF24),
                          ),
                          const SizedBox(width: 6),
                          Text(
                            weather != null && weather.cityId == city.id
                                ? '${weather.tempC.round()}°C'
                                : '${qiblaDeg.toStringAsFixed(0)}°',
                            style: TextStyle(
                              fontFamily: 'cairo',
                              fontSize: tightH ? 17 : 21,
                              fontWeight: FontWeight.w800,
                              color: Colors.white,
                              height: 1.0,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 1),
                      Text(
                        city.name,
                        style: TextStyle(
                          fontFamily: 'cairo',
                          fontSize: tightH ? 11 : 12.5,
                          fontWeight: FontWeight.w700,
                          color: const Color(0xFFFEF3C7).withValues(alpha: 0.90),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),

        // 2. Scenic Panorama Hero Stage:
        //    - Analog Mode: Statement Analog Clock on Left-Center, unobstructed
        //      illuminated Mosque/Haram Panorama on Right + sleek countdown pill
        //    - Digital Mode: Oversized Khat Digital + Next Prayer Countdown Banner
        Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: cfg.clockStyle == AdhanClockStyle.astrolabeAnalog
                ? Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      SizedBox(width: constraints.maxWidth * 0.04),
                      GestureDetector(
                        onTap: _toggleClockStyle,
                        behavior: HitTestBehavior.opaque,
                        child: MiPrayAstrolabeClock(
                          key: const ValueKey('adhan_clock_analog_widget'),
                          now: _now,
                          prayerProgress: progress,
                          qiblaDegrees: qiblaDeg,
                          arabicNumerals: cfg.arabicNumerals,
                          size: analogSize,
                        ),
                      ),
                      const SizedBox(width: 18),
                      Expanded(
                        child: Align(
                          alignment: Alignment.topCenter,
                          child: Padding(
                            padding: EdgeInsets.only(top: tightH ? 6 : 14),
                            child: _iqomahEndsAt != null
                                ? _buildIqomahActiveBanner(context, isId: isId)
                                : _buildSubtleCountdownChip(
                                    isId: isId,
                                    snap: snap,
                                    playback: playback,
                                  ),
                          ),
                        ),
                      ),
                    ],
                  )
                : Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Expanded(
                        flex: 52,
                        child: Center(
                          child: GestureDetector(
                            onTap: _toggleClockStyle,
                            child: _buildKhatDigitalClock(
                              key: const ValueKey('adhan_clock_digital_widget'),
                              cfg: cfg,
                              compact: tightH,
                              landscape: true,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        flex: 48,
                        child: _iqomahEndsAt != null
                            ? _buildIqomahActiveBanner(context, isId: isId)
                            : _buildNextPrayerBanner(
                                context,
                                isId: isId,
                                cfg: cfg,
                                snap: snap,
                                progress: progress,
                                playback: playback,
                                compact: tightH,
                              ),
                      ),
                    ],
                  ),
          ),
        ),

        // 3. Signature Unified Smoked-Glass Horizontal 5-Waktu Bar
        Padding(
          padding: EdgeInsets.symmetric(horizontal: tightH ? 14 : 24),
          child: _buildUnifiedFiveWaktuBar(
            context,
            isId: isId,
            cfg: cfg,
            snap: snap,
            doneSet: doneSet,
            playback: playback,
            compact: tightH,
          ),
        ),

        SizedBox(height: tightH ? 6 : 10),

        // 4. Clean Circular Bottom Action Launcher Dock (Mode Imam, Tasbih, Kiblat, Panduan, •••)
        Padding(
          padding: EdgeInsets.fromLTRB(16, 0, 16, tightH ? 6 : 10),
          child: _buildCircularBottomDock(
            context,
            isId: isId,
            compact: tightH,
          ),
        ),
      ],
    );
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // PORTRAIT STAND LAYOUT (Phone Vertical Mode)
  // ═══════════════════════════════════════════════════════════════════════════

  Widget _buildPortraitLayout(
    BuildContext context, {
    required BoxConstraints constraints,
    required bool isId,
    required AdhanClockSettings cfg,
    required PrayerCityPreset city,
    required PrayerScheduleSnapshot snap,
    required HijriDate hijri,
    required double qiblaDeg,
    required double progress,
    required AdhanWeatherInfo? weather,
    required Set<PrayerSlotKind> doneSet,
    required AdhanPlaybackState playback,
  }) {
    final bool compactH = constraints.maxHeight < 680;
    final double analogSize = math.min(
      constraints.maxWidth * 0.60,
      constraints.maxHeight * (compactH ? 0.27 : 0.31),
    ).clamp(155.0, 265.0);

    return Column(
      children: [
        // Top clean HUD bar
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          child: Row(
            children: [
              InkWell(
                key: const ValueKey('adhan_clock_back_btn'),
                onTap: () => Navigator.of(context).pop(),
                borderRadius: BorderRadius.circular(999),
                child: Padding(
                  padding: const EdgeInsets.all(4),
                  child: Icon(
                    Icons.arrow_back_ios_new_rounded,
                    size: 16,
                    color: Colors.white.withValues(alpha: 0.78),
                  ),
                ),
              ),
              const SizedBox(width: 4),
              Text(
                _formatTopClock(_now, use24Hour: cfg.use24Hour),
                style: const TextStyle(
                  fontFamily: 'cairo',
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  color: Colors.white,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
              const SizedBox(width: 8),
              _TinyHudChip(
                key: const ValueKey('adhan_clock_style_btn'),
                icon: cfg.clockStyle == AdhanClockStyle.astrolabeAnalog
                    ? Icons.looks_two_rounded
                    : Icons.access_time_filled_rounded,
                tooltip: cfg.clockStyle == AdhanClockStyle.astrolabeAnalog
                    ? (isId ? 'Mode Digital' : 'Digital Mode')
                    : (isId ? 'Mode Analog' : 'Analog Mode'),
                onTap: _toggleClockStyle,
              ),
              const SizedBox(width: 5),
              _TinyHudChip(
                key: const ValueKey('adhan_clock_theme_btn'),
                icon: Icons.palette_rounded,
                accent: const Color(0xFFFDE68A),
                tooltip: cfg.sceneTheme.label(isId: isId),
                onTap: _cycleSceneTheme,
              ),
              if (!kIsWeb) ...[
                const SizedBox(width: 5),
                _TinyHudChip(
                  key: const ValueKey('adhan_clock_rotate_btn'),
                  icon: _forcedLandscape
                      ? Icons.stay_current_portrait_rounded
                      : Icons.stay_current_landscape_rounded,
                  tooltip: isId ? 'Putar Mode Meja' : 'Desk Landscape',
                  onTap: _toggleOrientation,
                ),
              ],
              const Spacer(),
              // Right: City + Temp/Qibla
              InkWell(
                onTap: () => _showCityPickerSheet(context, isId: isId),
                borderRadius: BorderRadius.circular(12),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      weather != null
                          ? Icons.wb_sunny_rounded
                          : Icons.location_on_rounded,
                      size: 15,
                      color: const Color(0xFFFBBF24),
                    ),
                    const SizedBox(width: 4),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 100),
                      child: Text(
                        weather != null && weather.cityId == city.id
                            ? '${weather.tempC.round()}°C • ${city.name}'
                            : city.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontFamily: 'cairo',
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFFFEF3C7),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),

        // Hijri & Gregorian Date Stack
        Padding(
          padding: EdgeInsets.symmetric(
            horizontal: 16,
            vertical: compactH ? 2 : 6,
          ),
          child: Column(
            children: [
              Text(
                hijri.format(isId: isId),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: 'cairo',
                  fontSize: compactH ? 16 : 19,
                  fontWeight: FontWeight.w800,
                  color: Colors.white,
                  shadows: const [Shadow(color: Colors.black54, blurRadius: 8)],
                ),
              ),
              Text(
                '${HijriDate.formatGregorian(_now, isId: isId)}  •  ${isId ? 'Syuruq' : 'Sunrise'} ${_formatPrayerTime(snap.sunrise, use24Hour: cfg.use24Hour)}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: 'cairo',
                  fontSize: compactH ? 11 : 12.5,
                  fontWeight: FontWeight.w600,
                  color: Colors.white.withValues(alpha: 0.82),
                ),
              ),
            ],
          ),
        ),

        // Center Statement Clock Stage (tap to switch Analog <-> Digital)
        Expanded(
          child: Center(
            child: GestureDetector(
              onTap: _toggleClockStyle,
              behavior: HitTestBehavior.opaque,
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 340),
                switchInCurve: Curves.easeOutCubic,
                switchOutCurve: Curves.easeInCubic,
                child: cfg.clockStyle == AdhanClockStyle.astrolabeAnalog
                    ? MiPrayAstrolabeClock(
                        key: const ValueKey('adhan_clock_analog_widget'),
                        now: _now,
                        prayerProgress: progress,
                        qiblaDegrees: qiblaDeg,
                        arabicNumerals: cfg.arabicNumerals,
                        size: analogSize,
                      )
                    : _buildKhatDigitalClock(
                        key: const ValueKey('adhan_clock_digital_widget'),
                        cfg: cfg,
                        compact: compactH,
                        landscape: false,
                      ),
              ),
            ),
          ),
        ),

        // Next Prayer Countdown Banner OR Active Iqomah Banner
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: _iqomahEndsAt != null
              ? _buildIqomahActiveBanner(context, isId: isId)
              : _buildNextPrayerBanner(
                  context,
                  isId: isId,
                  cfg: cfg,
                  snap: snap,
                  progress: progress,
                  playback: playback,
                  compact: compactH,
                ),
        ),

        SizedBox(height: compactH ? 8 : 12),

        // Unified Smoked-Glass Horizontal 5-Waktu Bar
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10),
          child: _buildUnifiedFiveWaktuBar(
            context,
            isId: isId,
            cfg: cfg,
            snap: snap,
            doneSet: doneSet,
            playback: playback,
            compact: true,
          ),
        ),

        SizedBox(height: compactH ? 8 : 12),

        // Clean Circular Bottom Action Launcher Dock
        Padding(
          padding: EdgeInsets.fromLTRB(12, 0, 12, compactH ? 6 : 10),
          child: _buildCircularBottomDock(
            context,
            isId: isId,
            compact: compactH,
          ),
        ),
      ],
    );
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // SUBTLE COUNTDOWN PILL (Landscape Panorama Analog Mode)
  // ═══════════════════════════════════════════════════════════════════════════

  Widget _buildSubtleCountdownChip({
    required bool isId,
    required PrayerScheduleSnapshot snap,
    required AdhanPlaybackState playback,
  }) {
    final nextName = snap.nextSlot.label(isId: isId);
    final cd = _formatCountdownHms(snap.nextSlotTime, _now);

    return ClipRRect(
      borderRadius: BorderRadius.circular(999),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: 0.34),
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: const Color(0xFFFDE68A).withValues(alpha: 0.32),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.hourglass_bottom_rounded,
                size: 13.5,
                color: Color(0xFFFBBF24),
              ),
              const SizedBox(width: 6),
              Text(
                '$nextName  •  $cd',
                style: const TextStyle(
                  fontFamily: 'cairo',
                  fontSize: 12.5,
                  fontWeight: FontWeight.w800,
                  color: Color(0xFFFEF3C7),
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
              const SizedBox(width: 8),
              InkWell(
                key: const ValueKey('adhan_clock_test_btn'),
                onTap: () {
                  HapticFeedback.mediumImpact();
                  if (playback.isPlaying || playback.isLoading) {
                    unawaited(_adhan.stopAdhan());
                  } else {
                    unawaited(
                      _adhan.playAdhan(
                        slot: snap.nextSlot,
                        isTest: true,
                        isId: isId,
                      ),
                    );
                  }
                },
                borderRadius: BorderRadius.circular(999),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF59E0B).withValues(alpha: 0.28),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        playback.isPlaying
                            ? Icons.stop_rounded
                            : Icons.volume_up_rounded,
                        size: 12,
                        color: const Color(0xFFFEF08A),
                      ),
                      const SizedBox(width: 3),
                      Text(
                        isId ? 'Uji Adzan' : 'Test',
                        style: const TextStyle(
                          fontFamily: 'cairo',
                          fontSize: 10.5,
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // UNIFIED SMOKED-GLASS HORIZONTAL 5-WAKTU BAR
  // ═══════════════════════════════════════════════════════════════════════════

  Widget _buildUnifiedFiveWaktuBar(
    BuildContext context, {
    required bool isId,
    required AdhanClockSettings cfg,
    required PrayerScheduleSnapshot snap,
    required Set<PrayerSlotKind> doneSet,
    required AdhanPlaybackState playback,
    required bool compact,
  }) {
    const slots = [
      PrayerSlotKind.subuh,
      PrayerSlotKind.dzuhur,
      PrayerSlotKind.ashar,
      PrayerSlotKind.maghrib,
      PrayerSlotKind.isya,
    ];

    return ClipRRect(
      borderRadius: BorderRadius.circular(20),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
        child: Container(
          padding: EdgeInsets.symmetric(
            horizontal: compact ? 6 : 10,
            vertical: compact ? 5 : 6,
          ),
          decoration: BoxDecoration(
            color: const Color(0xCC121417),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: const Color(0xFFFDE68A).withValues(alpha: 0.24),
              width: 1.1,
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.48),
                blurRadius: 18,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: Row(
            children: [
              // Left Mosque Emblem (Tap to Uji Adzan / Stop)
              Tooltip(
                message: isId ? 'Ketuk untuk Uji Suara Adzan' : 'Tap to Test Adhan',
                child: InkWell(
                  onTap: () {
                    HapticFeedback.mediumImpact();
                    if (playback.isPlaying || playback.isLoading) {
                      unawaited(_adhan.stopAdhan());
                    } else {
                      unawaited(
                        _adhan.playAdhan(
                          slot: snap.nextSlot,
                          isTest: true,
                          isId: isId,
                        ),
                      );
                    }
                  },
                  borderRadius: BorderRadius.circular(14),
                  child: Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: compact ? 6 : 12,
                      vertical: compact ? 6 : 8,
                    ),
                    child: Icon(
                      Icons.mosque_rounded,
                      size: compact ? 22 : 28,
                      color: const Color(0xFFFBBF24),
                    ),
                  ),
                ),
              ),

              // 5 Daily Prayer Columns
              ...slots.map((slot) {
                final bool isNext = snap.nextSlot == slot;
                final bool isDone = doneSet.contains(slot);
                final AdhanAlertMode alertMode = cfg.alertFor(slot);
                final String timeText = _formatPrayerTime(
                  snap.timeForSlot(slot),
                  use24Hour: cfg.use24Hour,
                );

                final IconData alertIcon;
                switch (alertMode) {
                  case AdhanAlertMode.fullAdhan:
                    alertIcon = Icons.volume_up_rounded;
                  case AdhanAlertMode.shortTakbir:
                    alertIcon = Icons.notifications_active_rounded;
                  case AdhanAlertMode.silent:
                    alertIcon = Icons.volume_off_rounded;
                }

                return Expanded(
                  child: GestureDetector(
                    key: ValueKey('adhan_slot_${slot.name}'),
                    onTap: () {
                      HapticFeedback.selectionClick();
                      unawaited(_adhan.cycleSlotAlert(slot));
                    },
                    onLongPress: () {
                      HapticFeedback.mediumImpact();
                      unawaited(_schedule.toggleSlotCompleted(slot));
                    },
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 260),
                      margin: const EdgeInsets.symmetric(horizontal: 2),
                      padding: EdgeInsets.symmetric(
                        horizontal: compact ? 3 : 8,
                        vertical: compact ? 6 : 9,
                      ),
                      decoration: BoxDecoration(
                        gradient: isNext
                            ? const LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: [
                                  Color(0xFFF59E0B),
                                  Color(0xFFD97706),
                                ],
                              )
                            : null,
                        borderRadius: BorderRadius.circular(14),
                        border: isNext
                            ? Border.all(
                                color: const Color(0xFFFEF08A),
                                width: 1.3,
                              )
                            : null,
                        boxShadow: isNext
                            ? [
                                BoxShadow(
                                  color: const Color(0xFFF59E0B)
                                      .withValues(alpha: 0.45),
                                  blurRadius: 16,
                                  spreadRadius: 1,
                                ),
                              ]
                            : null,
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Flexible(
                                child: Text(
                                  slot.label(isId: isId),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontFamily: 'cairo',
                                    fontSize: compact ? 11 : 13.5,
                                    fontWeight: isNext
                                        ? FontWeight.w900
                                        : FontWeight.w700,
                                    color: Colors.white,
                                    height: 1.1,
                                  ),
                                ),
                              ),
                              if (isDone) ...[
                                const SizedBox(width: 2),
                                Icon(
                                  Icons.check_circle_rounded,
                                  size: compact ? 10 : 12,
                                  color: isNext
                                      ? Colors.white
                                      : const Color(0xFF34D399),
                                ),
                              ],
                            ],
                          ),
                          const SizedBox(height: 2),
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              timeText,
                              style: TextStyle(
                                fontFamily: 'cairo',
                                fontSize: compact ? 11 : 13,
                                fontWeight: isNext
                                    ? FontWeight.w900
                                    : FontWeight.w700,
                                color: isNext
                                    ? Colors.white
                                    : Colors.white.withValues(alpha: 0.86),
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(height: 2),
                          Icon(
                            alertIcon,
                            size: compact ? 10.5 : 12,
                            color: isNext
                                ? const Color(0xFFFFFBEB)
                                : (alertMode == AdhanAlertMode.silent
                                    ? Colors.white30
                                    : const Color(0xFF5EEAD4)
                                        .withValues(alpha: 0.78)),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              }),
            ],
          ),
        ),
      ),
    );
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // CLEAN CIRCULAR BOTTOM ACTION DOCK
  // ═══════════════════════════════════════════════════════════════════════════

  Widget _buildCircularBottomDock(
    BuildContext context, {
    required bool isId,
    required bool compact,
  }) {
    final double circleSize = compact ? 38.0 : 46.0;
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
      children: [
        _CircularGoldAction(
          icon: Icons.mosque_rounded,
          label: isId ? 'Mode Imam' : 'Prayers',
          size: circleSize,
          onTap: () {
            Navigator.of(context).pop();
            (widget.onOpenImamSetup ?? widget.onOpenPrayerMode)?.call();
          },
        ),
        _CircularGoldAction(
          icon: Icons.grain_rounded,
          label: 'Tasbih',
          size: circleSize,
          onTap: () => unawaited(
            SajadahSmartScreen.show(
              context,
              initialTab: 2,
              onOpenImamMode: widget.onOpenImamSetup,
            ),
          ),
        ),
        _CircularGoldAction(
          icon: Icons.explore_rounded,
          label: isId ? 'Kiblat' : 'Qibla',
          size: circleSize,
          onTap: () => unawaited(
            SajadahSmartScreen.show(
              context,
              initialTab: 0,
              onOpenImamMode: widget.onOpenImamSetup,
            ),
          ),
        ),
        _CircularGoldAction(
          icon: Icons.menu_book_rounded,
          label: isId ? 'Panduan' : 'Guide',
          size: circleSize,
          onTap: () => unawaited(SholatTutorScreen.show(context)),
        ),
        // ••• More / Settings Circle Button
        Tooltip(
          message: isId ? 'Pengaturan & Mode Jam' : 'Clock Settings & Modes',
          child: InkWell(
            key: const ValueKey('adhan_clock_settings_btn'),
            onTap: () => _showSettingsSheet(context, isId: isId),
            borderRadius: BorderRadius.circular(999),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: circleSize,
                  height: circleSize,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: Colors.white.withValues(alpha: 0.14),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.24),
                      width: 1.2,
                    ),
                  ),
                  child: Icon(
                    Icons.more_horiz_rounded,
                    color: Colors.white,
                    size: circleSize * 0.56,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  isId ? 'Menu' : 'More',
                  style: TextStyle(
                    fontFamily: 'cairo',
                    fontSize: compact ? 10 : 11,
                    fontWeight: FontWeight.w700,
                    color: Colors.white.withValues(alpha: 0.78),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // ORIGINAL KHAT-DIGITAL CLOCK WIDGET
  // ═══════════════════════════════════════════════════════════════════════════

  Widget _buildKhatDigitalClock({
    Key? key,
    required AdhanClockSettings cfg,
    required bool compact,
    required bool landscape,
  }) {
    final int displayHour = cfg.use24Hour
        ? _now.hour
        : (_now.hour % 12 == 0 ? 12 : _now.hour % 12);
    final String hh = displayHour.toString().padLeft(2, '0');
    final String mm = _now.minute.toString().padLeft(2, '0');
    final String ss = _now.second.toString().padLeft(2, '0');
    final String period = _now.hour >= 12 ? 'PM' : 'AM';

    final String hhDisplay =
        cfg.arabicNumerals ? HijriDate.toArabicIndic(hh) : hh;
    final String mmDisplay =
        cfg.arabicNumerals ? HijriDate.toArabicIndic(mm) : mm;
    final String ssDisplay =
        cfg.arabicNumerals ? HijriDate.toArabicIndic(ss) : ss;

    final double mainSize =
        landscape ? (compact ? 60 : 78) : (compact ? 68 : 88);

    return FittedBox(
      key: key,
      fit: BoxFit.scaleDown,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Text(
            '$hhDisplay:$mmDisplay',
            style: TextStyle(
              fontFamily: 'Amiri',
              fontSize: mainSize,
              fontWeight: FontWeight.w700,
              height: 0.94,
              letterSpacing: 1.5,
              fontFeatures: const [FontFeature.tabularFigures()],
              color: Colors.white,
              shadows: [
                Shadow(
                  color: Colors.black.withValues(alpha: 0.55),
                  blurRadius: 16,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (!cfg.use24Hour)
                Text(
                  period,
                  style: TextStyle(
                    fontFamily: 'cairo',
                    fontSize: compact ? 15 : 18,
                    fontWeight: FontWeight.w800,
                    color: const Color(0xFFFDE68A),
                    height: 1.0,
                  ),
                ),
              const SizedBox(height: 2),
              Text(
                ssDisplay,
                style: TextStyle(
                  fontFamily: 'cairo',
                  fontSize: compact ? 24 : 30,
                  fontWeight: FontWeight.w900,
                  height: 1.0,
                  fontFeatures: const [FontFeature.tabularFigures()],
                  color: const Color(0xFF5EEAD4),
                  shadows: [
                    Shadow(
                      color: const Color(0xFF14B8A6).withValues(alpha: 0.55),
                      blurRadius: 12,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // NEXT PRAYER MIHRAB COUNTDOWN BANNER
  // ═══════════════════════════════════════════════════════════════════════════

  Widget _buildNextPrayerBanner(
    BuildContext context, {
    required bool isId,
    required AdhanClockSettings cfg,
    required PrayerScheduleSnapshot snap,
    required double progress,
    required AdhanPlaybackState playback,
    required bool compact,
  }) {
    final nextName = snap.nextSlot.label(isId: isId);
    final nextTime =
        _formatPrayerTime(snap.nextSlotTime, use24Hour: cfg.use24Hour);
    final countdown = _formatCountdownHms(snap.nextSlotTime, _now);

    return ClipRRect(
      borderRadius: BorderRadius.circular(22),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
        child: Container(
          padding: EdgeInsets.symmetric(
            horizontal: compact ? 13 : 16,
            vertical: compact ? 10 : 12,
          ),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                const Color(0xFF0F766E).withValues(alpha: 0.72),
                const Color(0xFF064E3B).withValues(alpha: 0.74),
                const Color(0xFFB45309).withValues(alpha: 0.62),
              ],
            ),
            borderRadius: BorderRadius.circular(22),
            border: Border.all(
              color: const Color(0xFFFDE68A).withValues(alpha: 0.40),
              width: 1.2,
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Container(
                    width: compact ? 36 : 42,
                    height: compact ? 36 : 42,
                    decoration: BoxDecoration(
                      color: const Color(0xFFFDE68A).withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: const Color(0xFFFDE68A).withValues(alpha: 0.40),
                      ),
                    ),
                    child: const Icon(
                      Icons.mosque_rounded,
                      color: Color(0xFFFDE68A),
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 11),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          isId ? 'MENUJU WAKTU SHOLAT' : 'NEXT PRAYER',
                          style: TextStyle(
                            fontFamily: 'cairo',
                            fontSize: 9.5,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 1.1,
                            color:
                                const Color(0xFFA7F3D0).withValues(alpha: 0.92),
                          ),
                        ),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.baseline,
                          textBaseline: TextBaseline.alphabetic,
                          children: [
                            Flexible(
                              child: Text(
                                nextName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontFamily: 'cairo',
                                  fontSize: compact ? 18 : 21,
                                  fontWeight: FontWeight.w900,
                                  color: Colors.white,
                                  height: 1.05,
                                ),
                              ),
                            ),
                            const SizedBox(width: 7),
                            Text(
                              nextTime,
                              style: TextStyle(
                                fontFamily: 'cairo',
                                fontSize: compact ? 12 : 13.5,
                                fontWeight: FontWeight.w700,
                                color: const Color(0xFFFEF3C7),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        countdown,
                        style: TextStyle(
                          fontFamily: 'cairo',
                          fontSize: compact ? 18 : 22,
                          fontWeight: FontWeight.w900,
                          height: 1.0,
                          fontFeatures: const [FontFeature.tabularFigures()],
                          color: const Color(0xFFFEF3C7),
                        ),
                      ),
                      const SizedBox(height: 4),
                      InkWell(
                        key: const ValueKey('adhan_clock_test_btn'),
                        onTap: () {
                          HapticFeedback.mediumImpact();
                          if (playback.isPlaying || playback.isLoading) {
                            unawaited(_adhan.stopAdhan());
                          } else {
                            unawaited(
                              _adhan.playAdhan(
                                slot: snap.nextSlot,
                                isTest: true,
                                isId: isId,
                              ),
                            );
                          }
                        },
                        borderRadius: BorderRadius.circular(999),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 9,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.30),
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(
                              color: const Color(0xFF5EEAD4)
                                  .withValues(alpha: 0.55),
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                playback.isPlaying
                                    ? Icons.stop_rounded
                                    : Icons.volume_up_rounded,
                                size: 12,
                                color: const Color(0xFF5EEAD4),
                              ),
                              const SizedBox(width: 4),
                              Text(
                                playback.isPlaying
                                    ? (isId ? 'Hentikan' : 'Stop')
                                    : (isId ? 'Uji Adzan' : 'Test Adhan'),
                                style: const TextStyle(
                                  fontFamily: 'cairo',
                                  fontSize: 10,
                                  fontWeight: FontWeight.w800,
                                  color: Colors.white,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 8),
              ClipRRect(
                borderRadius: BorderRadius.circular(999),
                child: SizedBox(
                  height: 4,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      ColoredBox(color: Colors.white.withValues(alpha: 0.16)),
                      FractionallySizedBox(
                        alignment: Alignment.centerLeft,
                        widthFactor: progress.clamp(0.02, 1.0),
                        child: const DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              colors: [Color(0xFF2DD4BF), Color(0xFFFBBF24)],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildIqomahActiveBanner(BuildContext context, {required bool isId}) {
    final endsAt = _iqomahEndsAt!;
    final slotName = (_iqomahSlot ?? PrayerSlotKind.maghrib).label(isId: isId);
    final rem = _formatIqomahMmSs(endsAt, _now);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            const Color(0xFF065F46).withValues(alpha: 0.90),
            const Color(0xFF0F766E).withValues(alpha: 0.90),
          ],
        ),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: const Color(0xFF5EEAD4).withValues(alpha: 0.65),
          width: 1.4,
        ),
      ),
      child: Row(
        children: [
          const Icon(Icons.timer_rounded, color: Color(0xFFFDE68A), size: 22),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  isId
                      ? 'HITUNG MUNDUR IQOMAH ($slotName)'
                      : 'IQAMAH COUNTDOWN ($slotName)',
                  style: const TextStyle(
                    fontFamily: 'cairo',
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                    color: Color(0xFFA7F3D0),
                  ),
                ),
                Text(
                  rem,
                  style: const TextStyle(
                    fontFamily: 'cairo',
                    fontSize: 22,
                    fontWeight: FontWeight.w900,
                    color: Colors.white,
                    height: 1.05,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ),
          if (widget.onOpenPrayerMode != null)
            ElevatedButton.icon(
              onPressed: () {
                _cancelIqomahTimer();
                Navigator.of(context).pop();
                widget.onOpenPrayerMode?.call();
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFFBBF24),
                foregroundColor: const Color(0xFF062822),
                padding:
                    const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              icon: const Icon(Icons.play_arrow_rounded, size: 16),
              label: Text(
                isId ? 'Sholat' : 'Pray',
                style: const TextStyle(
                  fontFamily: 'cairo',
                  fontSize: 11.5,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ),
          const SizedBox(width: 4),
          IconButton(
            onPressed: _cancelIqomahTimer,
            icon: const Icon(
              Icons.close_rounded,
              color: Colors.white70,
              size: 18,
            ),
            visualDensity: VisualDensity.compact,
          ),
        ],
      ),
    );
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // LIVE ADHAN CALLING & LAFADZ / DOA OVERLAY
  // ═══════════════════════════════════════════════════════════════════════════

  Widget _buildAdhanCallingOverlay(
    BuildContext context, {
    required bool isId,
    required AdhanPlaybackState playback,
    required PrayerCityPreset city,
  }) {
    final slot = playback.activeSlot ?? PrayerSlotKind.maghrib;
    final phrases = AdhanCallPhrase.phrasesFor(slot);

    return Positioned.fill(
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
        child: Container(
          color: const Color(0xE003151B),
          child: SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(18, 12, 18, 16),
              child: Column(
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFF14B8A6).withValues(alpha: 0.25),
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(
                            color:
                                const Color(0xFF5EEAD4).withValues(alpha: 0.55),
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.graphic_eq_rounded,
                              size: 14,
                              color: Color(0xFF5EEAD4),
                            ),
                            const SizedBox(width: 5),
                            Text(
                              playback.isLoading
                                  ? (isId
                                      ? 'Memuat Audio Adzan...'
                                      : 'Loading Adhan...')
                                  : (playback.isTestMode
                                      ? (isId
                                          ? 'Uji Suara Adzan'
                                          : 'Adhan Sound Test')
                                      : (isId
                                          ? 'Adzan Berkumandang'
                                          : 'Adhan Calling')),
                              style: const TextStyle(
                                fontFamily: 'cairo',
                                fontSize: 11,
                                fontWeight: FontWeight.w800,
                                color: Color(0xFFA7F3D0),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const Spacer(),
                      TextButton.icon(
                        onPressed: () => setState(
                          () => _showDoaSetelahAdzan = !_showDoaSetelahAdzan,
                        ),
                        icon: Icon(
                          _showDoaSetelahAdzan
                              ? Icons.record_voice_over_rounded
                              : Icons.auto_awesome_rounded,
                          size: 16,
                          color: const Color(0xFFFDE68A),
                        ),
                        label: Text(
                          _showDoaSetelahAdzan
                              ? (isId ? 'Lafadz Adzan' : 'Adhan Text')
                              : (isId ? 'Doa Setelah Adzan' : 'After-Adhan Dua'),
                          style: const TextStyle(
                            fontFamily: 'cairo',
                            fontSize: 11.5,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFFFDE68A),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    isId
                        ? 'Waktu Sholat ${slot.label(isId: true)} • ${city.name}'
                        : '${slot.label(isId: false)} Prayer Time • ${city.name}',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontFamily: 'cairo',
                      fontSize: 22,
                      fontWeight: FontWeight.w900,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    playback.muadzinLabel,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontFamily: 'cairo',
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF99F6E4),
                    ),
                  ),
                  const SizedBox(height: 10),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(999),
                    child: LinearProgressIndicator(
                      value: playback.isLoading ? null : playback.progress,
                      minHeight: 4,
                      backgroundColor: Colors.white.withValues(alpha: 0.14),
                      valueColor: const AlwaysStoppedAnimation<Color>(
                        Color(0xFFFBBF24),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Expanded(
                    child: _showDoaSetelahAdzan
                        ? _buildAfterAdhanDuaCard(isId: isId)
                        : ListView.separated(
                            itemCount: phrases.length,
                            separatorBuilder: (_, __) =>
                                const SizedBox(height: 8),
                            itemBuilder: (_, i) {
                              final p = phrases[i];
                              return Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 10,
                                ),
                                decoration: BoxDecoration(
                                  color: Colors.white.withValues(alpha: 0.06),
                                  borderRadius: BorderRadius.circular(16),
                                  border: Border.all(
                                    color: p.fajrOnly
                                        ? const Color(0xFFFBBF24)
                                            .withValues(alpha: 0.55)
                                        : Colors.white.withValues(alpha: 0.12),
                                  ),
                                ),
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    Text(
                                      p.arabic,
                                      textAlign: TextAlign.right,
                                      textDirection: TextDirection.rtl,
                                      style: const TextStyle(
                                        fontFamily: 'Amiri',
                                        fontSize: 22,
                                        color: Color(0xFFFEF3C7),
                                        height: 1.5,
                                      ),
                                    ),
                                    Text(
                                      p.latin,
                                      style: TextStyle(
                                        fontFamily: 'cairo',
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w700,
                                        color:
                                            Colors.white.withValues(alpha: 0.85),
                                      ),
                                    ),
                                    const SizedBox(height: 5),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 10,
                                        vertical: 5,
                                      ),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFF14B8A6)
                                            .withValues(alpha: 0.16),
                                        borderRadius: BorderRadius.circular(10),
                                      ),
                                      child: Row(
                                        children: [
                                          Text(
                                            isId ? 'Jawab: ' : 'Reply: ',
                                            style: const TextStyle(
                                              fontFamily: 'cairo',
                                              fontSize: 10.5,
                                              fontWeight: FontWeight.w800,
                                              color: Color(0xFF5EEAD4),
                                            ),
                                          ),
                                          Expanded(
                                            child: Text(
                                              p.replyLatin,
                                              style: const TextStyle(
                                                fontFamily: 'cairo',
                                                fontSize: 11,
                                                fontWeight: FontWeight.w700,
                                                color: Color(0xFFCCFBF1),
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              );
                            },
                          ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () {
                            unawaited(_adhan.stopAdhan());
                            _startIqomahTimer(slot);
                          },
                          style: OutlinedButton.styleFrom(
                            foregroundColor: const Color(0xFFFDE68A),
                            side: BorderSide(
                              color: const Color(0xFFFDE68A)
                                  .withValues(alpha: 0.6),
                            ),
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                          icon: const Icon(Icons.timer_rounded, size: 18),
                          label: Text(
                            isId
                                ? 'Iqomah (${_adhan.settingsNotifier.value.iqomahMinutes}m)'
                                : 'Iqamah (${_adhan.settingsNotifier.value.iqomahMinutes}m)',
                            style: const TextStyle(
                              fontFamily: 'cairo',
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: ElevatedButton.icon(
                          key: const ValueKey('adhan_overlay_stop_btn'),
                          onPressed: () => unawaited(_adhan.stopAdhan()),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFFDC2626),
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                          icon: const Icon(Icons.stop_circle_rounded, size: 18),
                          label: Text(
                            isId ? 'Hentikan Adzan' : 'Stop Adhan',
                            style: const TextStyle(
                              fontFamily: 'cairo',
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildAfterAdhanDuaCard({required bool isId}) {
    return SingleChildScrollView(
      child: Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.07),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: const Color(0xFFFDE68A).withValues(alpha: 0.42),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              isId ? 'DOA SETELAH ADZAN' : 'DUA AFTER ADHAN',
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontFamily: 'cairo',
                fontSize: 12,
                fontWeight: FontWeight.w900,
                letterSpacing: 1.1,
                color: Color(0xFFFDE68A),
              ),
            ),
            const SizedBox(height: 14),
            const Text(
              AdhanCallPhrase.afterAdhanDuaArabic,
              textAlign: TextAlign.center,
              textDirection: TextDirection.rtl,
              style: TextStyle(
                fontFamily: 'Amiri',
                fontSize: 24,
                color: Colors.white,
                height: 1.75,
              ),
            ),
            const SizedBox(height: 12),
            const Text(
              AdhanCallPhrase.afterAdhanDuaLatin,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontFamily: 'cairo',
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: Color(0xFF99F6E4),
              ),
            ),
            const SizedBox(height: 10),
            Text(
              isId
                  ? AdhanCallPhrase.afterAdhanDuaTranslationId
                  : AdhanCallPhrase.afterAdhanDuaTranslationEn,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontFamily: 'cairo',
                fontSize: 12,
                color: Colors.white.withValues(alpha: 0.85),
                height: 1.45,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // CITY PICKER & SETTINGS SHEETS
  // ═══════════════════════════════════════════════════════════════════════════

  void _showCityPickerSheet(BuildContext context, {required bool isId}) {
    final currentCity = _schedule.cityNotifier.value;
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xFF0A1D26),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => SafeArea(
        child: SizedBox(
          height: MediaQuery.sizeOf(ctx).height * 0.62,
          child: Column(
            children: [
              const SizedBox(height: 10),
              Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: Colors.white24,
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 12, 18, 8),
                child: Row(
                  children: [
                    const Icon(
                      Icons.location_city_rounded,
                      color: Color(0xFF5EEAD4),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      isId ? 'Pilih Kota Jadwal Adzan' : 'Select Prayer City',
                      style: const TextStyle(
                        fontFamily: 'cairo',
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        color: Colors.white,
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: ListView.builder(
                  itemCount: PrayerCityPreset.presets.length,
                  itemBuilder: (_, i) {
                    final c = PrayerCityPreset.presets[i];
                    final selected = c.id == currentCity.id;
                    return ListTile(
                      dense: true,
                      leading: Icon(
                        selected
                            ? Icons.check_circle_rounded
                            : Icons.location_on_outlined,
                        color: selected
                            ? const Color(0xFF2DD4BF)
                            : Colors.white54,
                      ),
                      title: Text(
                        c.name,
                        style: TextStyle(
                          fontFamily: 'cairo',
                          fontWeight:
                              selected ? FontWeight.w900 : FontWeight.w600,
                          color: Colors.white,
                        ),
                      ),
                      subtitle: Text(
                        c.countryLabel,
                        style: const TextStyle(
                          fontFamily: 'cairo',
                          fontSize: 11,
                          color: Colors.white60,
                        ),
                      ),
                      onTap: () {
                        unawaited(_schedule.setCity(c));
                        unawaited(_adhan.refreshWeatherIfNeeded(c));
                        Navigator.of(ctx).pop();
                      },
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showSettingsSheet(BuildContext context, {required bool isId}) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF0A1D26),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
      ),
      builder: (ctx) => _AdhanClockSettingsSheet(
        isId: isId,
        adhan: _adhan,
        schedule: _schedule,
        forcedLandscape: _forcedLandscape,
        immersiveMode: _immersiveMode,
        onToggleOrientation: _toggleOrientation,
        onToggleImmersive: _toggleImmersive,
      ),
    );
  }
}

// =============================================================================
// REUSABLE SUB-WIDGETS & SETTINGS SHEET
// =============================================================================

class _TinyHudChip extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final Color? accent;

  const _TinyHudChip({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.accent,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: Colors.black.withValues(alpha: 0.28),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
          side: BorderSide(color: Colors.white.withValues(alpha: 0.16)),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(5.5),
            child: Icon(
              icon,
              size: 14.5,
              color: accent ?? const Color(0xFF99F6E4),
            ),
          ),
        ),
      ),
    );
  }
}

class _CircularGoldAction extends StatelessWidget {
  final IconData icon;
  final String label;
  final double size;
  final VoidCallback onTap;

  const _CircularGoldAction({
    required this.icon,
    required this.label,
    required this.size,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: size,
              height: size,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.black.withValues(alpha: 0.44),
                border: Border.all(
                  color: const Color(0xFFFBBF24),
                  width: 1.8,
                ),
                boxShadow: [
                  BoxShadow(
                    color: const Color(0xFFF59E0B).withValues(alpha: 0.22),
                    blurRadius: 10,
                  ),
                ],
              ),
              child: Icon(
                icon,
                color: const Color(0xFFFDE68A),
                size: size * 0.50,
              ),
            ),
            const SizedBox(height: 3),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontFamily: 'cairo',
                fontSize: size < 42 ? 10 : 11,
                fontWeight: FontWeight.w700,
                color: Colors.white.withValues(alpha: 0.90),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AdhanClockSettingsSheet extends StatelessWidget {
  final bool isId;
  final AdhanClockService adhan;
  final PrayerScheduleService schedule;
  final bool forcedLandscape;
  final bool immersiveMode;
  final VoidCallback onToggleOrientation;
  final VoidCallback onToggleImmersive;

  const _AdhanClockSettingsSheet({
    required this.isId,
    required this.adhan,
    required this.schedule,
    required this.forcedLandscape,
    required this.immersiveMode,
    required this.onToggleOrientation,
    required this.onToggleImmersive,
  });

  @override
  Widget build(BuildContext context) {
    return DraggableScrollableSheet(
      initialChildSize: 0.80,
      minChildSize: 0.50,
      maxChildSize: 0.94,
      expand: false,
      builder: (ctx, scrollCtrl) {
        return ListenableBuilder(
          listenable: Listenable.merge([
            adhan.settingsNotifier,
            adhan.playbackNotifier,
          ]),
          builder: (_, __) {
            final cfg = adhan.settingsNotifier.value;
            final playback = adhan.playbackNotifier.value;

            return Column(
              children: [
                const SizedBox(height: 10),
                Container(
                  width: 42,
                  height: 4,
                  decoration: BoxDecoration(
                    color: Colors.white24,
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 12, 12, 8),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.mosque_rounded,
                        color: Color(0xFFFBBF24),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          isId
                              ? 'Pengaturan Jam Adzan Mi-Pray'
                              : 'Mi-Pray Adhan Clock Settings',
                          style: const TextStyle(
                            fontFamily: 'cairo',
                            fontSize: 16,
                            fontWeight: FontWeight.w900,
                            color: Colors.white,
                          ),
                        ),
                      ),
                      IconButton(
                        onPressed: () => Navigator.of(ctx).pop(),
                        icon: const Icon(
                          Icons.close_rounded,
                          color: Colors.white70,
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: ListView(
                    controller: scrollCtrl,
                    padding: const EdgeInsets.fromLTRB(18, 4, 18, 28),
                    children: [
                      // Quick Desk Controls
                      Row(
                        children: [
                          if (!kIsWeb) ...[
                            Expanded(
                              child: _selectTile(
                                title: forcedLandscape
                                    ? (isId ? 'Mode Portrait' : 'Portrait')
                                    : (isId ? 'Mode Meja Landscape' : 'Desk Landscape'),
                                icon: forcedLandscape
                                    ? Icons.stay_current_portrait_rounded
                                    : Icons.stay_current_landscape_rounded,
                                selected: forcedLandscape,
                                onTap: () {
                                  Navigator.of(ctx).pop();
                                  onToggleOrientation();
                                },
                              ),
                            ),
                            const SizedBox(width: 10),
                          ],
                          Expanded(
                            child: _selectTile(
                              title: immersiveMode
                                  ? (isId ? 'Keluar Layar Penuh' : 'Exit Fullscreen')
                                  : (isId ? 'Layar Penuh' : 'Fullscreen'),
                              icon: immersiveMode
                                  ? Icons.fullscreen_exit_rounded
                                  : Icons.fullscreen_rounded,
                              selected: immersiveMode,
                              onTap: () {
                                Navigator.of(ctx).pop();
                                onToggleImmersive();
                              },
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),

                      // 1. Style & Theme
                      _sectionLabel(isId ? 'GAYA & TEMA JAM' : 'CLOCK STYLE & THEME'),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(
                            child: _selectTile(
                              title: 'Astrolabe Analog',
                              icon: Icons.access_time_filled_rounded,
                              selected: cfg.clockStyle ==
                                  AdhanClockStyle.astrolabeAnalog,
                              onTap: () => unawaited(
                                adhan.updateSettings(
                                  cfg.copyWith(
                                    clockStyle: AdhanClockStyle.astrolabeAnalog,
                                  ),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: _selectTile(
                              title: 'Khat Digital',
                              icon: Icons.looks_two_rounded,
                              selected:
                                  cfg.clockStyle == AdhanClockStyle.khatDigital,
                              onTap: () => unawaited(
                                adhan.updateSettings(
                                  cfg.copyWith(
                                    clockStyle: AdhanClockStyle.khatDigital,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: AdhanSceneTheme.values.map((t) {
                          final sel = cfg.sceneTheme == t;
                          return ChoiceChip(
                            label: Text(
                              t.label(isId: isId),
                              style: TextStyle(
                                fontFamily: 'cairo',
                                fontSize: 11.5,
                                fontWeight: FontWeight.w800,
                                color: sel
                                    ? const Color(0xFF042F2E)
                                    : Colors.white,
                              ),
                            ),
                            selected: sel,
                            selectedColor: const Color(0xFFFDE68A),
                            backgroundColor:
                                Colors.white.withValues(alpha: 0.08),
                            side: BorderSide(
                              color: sel
                                  ? const Color(0xFFFBBF24)
                                  : Colors.white24,
                            ),
                            onSelected: (_) => unawaited(
                              adhan.updateSettings(cfg.copyWith(sceneTheme: t)),
                            ),
                          );
                        }).toList(),
                      ),
                      const SizedBox(height: 10),

                      SwitchListTile.adaptive(
                        contentPadding: EdgeInsets.zero,
                        activeThumbColor: const Color(0xFFFBBF24),
                        title: Text(
                          isId ? 'Format 24 Jam (WIB/WITA/WIT)' : '24-Hour Format',
                          style: const TextStyle(
                            fontFamily: 'cairo',
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: Colors.white,
                          ),
                        ),
                        value: cfg.use24Hour,
                        onChanged: (v) => unawaited(
                          adhan.updateSettings(cfg.copyWith(use24Hour: v)),
                        ),
                      ),
                      SwitchListTile.adaptive(
                        contentPadding: EdgeInsets.zero,
                        activeThumbColor: const Color(0xFFFBBF24),
                        title: Text(
                          isId
                              ? 'Angka Arab-Timur (١٢ ٣ ٦ ٩)'
                              : 'Eastern Arabic Numerals (١٢ ٣ ٦ ٩)',
                          style: const TextStyle(
                            fontFamily: 'cairo',
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: Colors.white,
                          ),
                        ),
                        value: cfg.arabicNumerals,
                        onChanged: (v) => unawaited(
                          adhan.updateSettings(cfg.copyWith(arabicNumerals: v)),
                        ),
                      ),
                      SwitchListTile.adaptive(
                        contentPadding: EdgeInsets.zero,
                        activeThumbColor: const Color(0xFFFBBF24),
                        title: Text(
                          isId
                              ? 'Putar Adzan Otomatis Saat Masuk Waktu'
                              : 'Auto-Play Adhan at Prayer Time',
                          style: const TextStyle(
                            fontFamily: 'cairo',
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: Colors.white,
                          ),
                        ),
                        value: cfg.autoPlayAdhan,
                        onChanged: (v) => unawaited(
                          adhan.updateSettings(cfg.copyWith(autoPlayAdhan: v)),
                        ),
                      ),

                      const Divider(color: Colors.white12, height: 24),

                      // 2. Muadzin Catalog
                      _sectionLabel(isId ? 'SUARA MUADZIN' : 'MUADZIN VOICE'),
                      const SizedBox(height: 8),
                      ...AdhanMuadzinPreset.catalog.map((m) {
                        final selected = cfg.muadzinId == m.id;
                        return Container(
                          margin: const EdgeInsets.only(bottom: 7),
                          decoration: BoxDecoration(
                            color: selected
                                ? const Color(0xFFF59E0B)
                                    .withValues(alpha: 0.22)
                                : Colors.white.withValues(alpha: 0.05),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: selected
                                  ? const Color(0xFFFDE68A)
                                  : Colors.white12,
                            ),
                          ),
                          child: ListTile(
                            dense: true,
                            onTap: () => unawaited(
                              adhan
                                  .updateSettings(cfg.copyWith(muadzinId: m.id)),
                            ),
                            leading: Icon(
                              selected
                                  ? Icons.radio_button_checked_rounded
                                  : Icons.radio_button_off_rounded,
                              color: selected
                                  ? const Color(0xFFFDE68A)
                                  : Colors.white54,
                            ),
                            title: Text(
                              m.name(isId: isId),
                              style: const TextStyle(
                                fontFamily: 'cairo',
                                fontSize: 13,
                                fontWeight: FontWeight.w800,
                                color: Colors.white,
                              ),
                            ),
                            subtitle: Text(
                              m.origin,
                              style: const TextStyle(
                                fontFamily: 'cairo',
                                fontSize: 11,
                                color: Colors.white60,
                              ),
                            ),
                            trailing: IconButton(
                              tooltip: isId ? 'Pratinjau' : 'Preview',
                              icon: Icon(
                                playback.isPlaying && selected
                                    ? Icons.stop_circle_rounded
                                    : Icons.play_circle_fill_rounded,
                                color: const Color(0xFFFDE68A),
                              ),
                              onPressed: () {
                                if (playback.isPlaying) {
                                  unawaited(adhan.stopAdhan());
                                } else {
                                  unawaited(
                                    adhan.updateSettings(
                                      cfg.copyWith(muadzinId: m.id),
                                    ),
                                  );
                                  unawaited(
                                    adhan.playAdhan(
                                      slot: PrayerSlotKind.maghrib,
                                      isTest: true,
                                      overrideMuadzinId: m.id,
                                      isId: isId,
                                    ),
                                  );
                                }
                              },
                            ),
                          ),
                        );
                      }),

                      const Divider(color: Colors.white12, height: 24),

                      // 3. Hijri Offset & Iqomah Timer
                      _sectionLabel(
                        isId
                            ? 'KALIBRASI HIJRIYAH & TIMER IQOMAH'
                            : 'HIJRI OFFSET & IQAMAH TIMER',
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              isId ? 'Koreksi Hijriyah' : 'Hijri Offset',
                              style: const TextStyle(
                                fontFamily: 'cairo',
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                                color: Colors.white,
                              ),
                            ),
                          ),
                          for (final d in const [-2, -1, 0, 1, 2])
                            Padding(
                              padding: const EdgeInsets.only(left: 4),
                              child: ChoiceChip(
                                label: Text(
                                  d > 0 ? '+$d' : '$d',
                                  style: TextStyle(
                                    fontFamily: 'cairo',
                                    fontSize: 11,
                                    fontWeight: FontWeight.w800,
                                    color: cfg.hijriDayOffset == d
                                        ? const Color(0xFF042F2E)
                                        : Colors.white,
                                  ),
                                ),
                                selected: cfg.hijriDayOffset == d,
                                selectedColor: const Color(0xFFFDE68A),
                                backgroundColor: Colors.white10,
                                visualDensity: VisualDensity.compact,
                                onSelected: (_) => unawaited(
                                  adhan.updateSettings(
                                    cfg.copyWith(hijriDayOffset: d),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              isId ? 'Durasi Iqomah' : 'Iqamah Timer',
                              style: const TextStyle(
                                fontFamily: 'cairo',
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                                color: Colors.white,
                              ),
                            ),
                          ),
                          for (final mins in const [5, 10, 15])
                            Padding(
                              padding: const EdgeInsets.only(left: 6),
                              child: ChoiceChip(
                                label: Text(
                                  '${mins}m',
                                  style: TextStyle(
                                    fontFamily: 'cairo',
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w800,
                                    color: cfg.iqomahMinutes == mins
                                        ? const Color(0xFF042F2E)
                                        : Colors.white,
                                  ),
                                ),
                                selected: cfg.iqomahMinutes == mins,
                                selectedColor: const Color(0xFF5EEAD4),
                                backgroundColor: Colors.white10,
                                visualDensity: VisualDensity.compact,
                                onSelected: (_) => unawaited(
                                  adhan.updateSettings(
                                    cfg.copyWith(iqomahMinutes: mins),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Widget _sectionLabel(String text) {
    return Text(
      text,
      style: const TextStyle(
        fontFamily: 'cairo',
        fontSize: 11,
        fontWeight: FontWeight.w900,
        letterSpacing: 1.0,
        color: Color(0xFFFDE68A),
      ),
    );
  }

  Widget _selectTile({
    required String title,
    required IconData icon,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 11),
        decoration: BoxDecoration(
          color: selected
              ? const Color(0xFFF59E0B).withValues(alpha: 0.24)
              : Colors.white.withValues(alpha: 0.06),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: selected ? const Color(0xFFFDE68A) : Colors.white12,
          ),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              icon,
              size: 16,
              color: selected ? const Color(0xFFFDE68A) : Colors.white70,
            ),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: 'cairo',
                  fontSize: 11.5,
                  fontWeight: FontWeight.w800,
                  color: selected ? Colors.white : Colors.white70,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// =============================================================================
// LIVE HOME PREVIEW BANNER (Shows the Panoramic Smart Adhan Clock UI directly
// on Mi-Pray Home & Mi-Qro Full Home)
// =============================================================================

/// Live interactive mini-preview of [AdhanClockScreen] featuring the real
/// ticking [MiPrayAstrolabeClock], illuminated sanctuary panorama sky, and
/// unified glowing 5-Waktu strip. Tapping opens the full Desk Clock experience.
class MiPrayAdhanClockPreviewBanner extends StatefulWidget {
  final VoidCallback? onOpenPrayerMode;
  final VoidCallback? onOpenImamSetup;
  final bool compact;

  const MiPrayAdhanClockPreviewBanner({
    super.key,
    this.onOpenPrayerMode,
    this.onOpenImamSetup,
    this.compact = false,
  });

  @override
  State<MiPrayAdhanClockPreviewBanner> createState() =>
      _MiPrayAdhanClockPreviewBannerState();
}

class _MiPrayAdhanClockPreviewBannerState
    extends State<MiPrayAdhanClockPreviewBanner> {
  final PrayerScheduleService _schedule = PrayerScheduleService.instance;
  final AdhanClockService _adhan = AdhanClockService.instance;
  Timer? _tickTimer;
  DateTime _now = DateTime.now();

  @override
  void initState() {
    super.initState();
    unawaited(_initBanner());
    _tickTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) {
        setState(() => _now = DateTime.now());
      }
    });
  }

  Future<void> _initBanner() async {
    await Future.wait([
      _schedule.ensureLoaded(),
      _adhan.ensureLoaded(),
    ]);
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _tickTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bool isId = AppState.instance.isIndonesian;

    return ListenableBuilder(
      listenable: Listenable.merge([
        _schedule.cityNotifier,
        _adhan.settingsNotifier,
      ]),
      builder: (context, _) {
        final cfg = _adhan.settingsNotifier.value;
        final snap = _schedule.computeSchedule(now: _now);
        final hijri = HijriDate.fromGregorian(
          _now,
          dayOffset: cfg.hijriDayOffset,
        );
        final double qiblaDeg = QiblaMath.bearingDeg(
          snap.city.latitude,
          snap.city.longitude,
        );
        final double progress = _estimateSlotProgress(_now, snap);

        const slots = [
          PrayerSlotKind.subuh,
          PrayerSlotKind.dzuhur,
          PrayerSlotKind.ashar,
          PrayerSlotKind.maghrib,
          PrayerSlotKind.isya,
        ];

        final double clockSize = widget.compact ? 68 : 82;

        return Material(
          color: Colors.transparent,
          child: InkWell(
            key: const ValueKey('mipray_adhan_clock_preview_banner'),
            borderRadius: BorderRadius.circular(22),
            onTap: () {
              HapticFeedback.mediumImpact();
              unawaited(
                AdhanClockScreen.show(
                  context,
                  onOpenPrayerMode: widget.onOpenPrayerMode,
                  onOpenImamSetup: widget.onOpenImamSetup,
                ),
              );
            },
            child: Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(22),
                border: Border.all(
                  color: const Color(0xFFFDE68A).withValues(alpha: 0.45),
                  width: 1.25,
                ),
                boxShadow: [
                  BoxShadow(
                    color: const Color(0xFF0A1633).withValues(alpha: 0.32),
                    blurRadius: 16,
                    offset: const Offset(0, 6),
                  ),
                ],
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(21),
                child: Stack(
                  children: [
                    // 1. Live Illuminated Panorama Sky Backdrop
                    Positioned.fill(
                      child: RepaintBoundary(
                        child: CustomPaint(
                          painter: MiPraySkyHorizonPainter(
                            now: _now,
                            snapshot: snap,
                            theme: cfg.sceneTheme,
                            ambientPhase: 0.25,
                          ),
                        ),
                      ),
                    ),
                    // Subtle scrim for crisp text legibility on the right
                    Positioned.fill(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              Colors.black.withValues(alpha: 0.34),
                              Colors.black.withValues(alpha: 0.14),
                              Colors.black.withValues(alpha: 0.56),
                            ],
                            stops: const [0.0, 0.48, 1.0],
                          ),
                        ),
                      ),
                    ),

                    // 2. Foreground Content (Analog Clock + Info + Mini 5-Waktu Bar)
                    Padding(
                      padding: EdgeInsets.fromLTRB(
                        widget.compact ? 12 : 14,
                        widget.compact ? 10 : 12,
                        widget.compact ? 12 : 14,
                        widget.compact ? 10 : 12,
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: [
                              // Live Ticking Astrolabe Analog Clock
                              RepaintBoundary(
                                child: MiPrayAstrolabeClock(
                                  now: _now,
                                  size: clockSize,
                                  prayerProgress: progress,
                                  qiblaDegrees: qiblaDeg,
                                  arabicNumerals: cfg.arabicNumerals,
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Row(
                                      children: [
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 7,
                                            vertical: 2,
                                          ),
                                          decoration: BoxDecoration(
                                            gradient: const LinearGradient(
                                              colors: [
                                                Color(0xFFF59E0B),
                                                Color(0xFFD97706),
                                              ],
                                            ),
                                            borderRadius:
                                                BorderRadius.circular(999),
                                          ),
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              const Icon(
                                                Icons.stay_current_landscape_rounded,
                                                size: 11,
                                                color: Colors.white,
                                              ),
                                              const SizedBox(width: 3),
                                              Text(
                                                isId
                                                    ? 'JAM ADZAN MEJA'
                                                    : 'DESK ADHAN CLOCK',
                                                style: const TextStyle(
                                                  fontFamily: 'cairo',
                                                  fontSize: 9,
                                                  fontWeight: FontWeight.w900,
                                                  letterSpacing: 0.4,
                                                  color: Colors.white,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                        const Spacer(),
                                        const Icon(
                                          Icons.open_in_full_rounded,
                                          size: 14,
                                          color: Color(0xFFFDE68A),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      hijri.format(isId: isId),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontFamily: 'cairo',
                                        fontSize: 13.5,
                                        fontWeight: FontWeight.w900,
                                        color: Colors.white,
                                        shadows: [
                                          Shadow(
                                            color: Colors.black87,
                                            blurRadius: 6,
                                          ),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      isId
                                          ? '${snap.nextSlot.label(isId: true)} ${PrayerScheduleSnapshot.formatHm(snap.nextSlotTime)} • ${snap.formatCountdown(isId: true)} • ${snap.city.name}'
                                          : '${snap.nextSlot.label(isId: false)} ${PrayerScheduleSnapshot.formatHm(snap.nextSlotTime)} • ${snap.formatCountdown(isId: false)} • ${snap.city.name}',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontFamily: 'cairo',
                                        fontSize: 11,
                                        fontWeight: FontWeight.w700,
                                        color: const Color(0xFFFDE68A)
                                            .withValues(alpha: 0.95),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),

                          // Mini Unified Smoked-Glass 5-Waktu Strip
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xCC111317),
                              borderRadius: BorderRadius.circular(13),
                              border: Border.all(
                                color: const Color(0xFFFDE68A)
                                    .withValues(alpha: 0.28),
                              ),
                            ),
                            child: Row(
                              children: [
                                const Padding(
                                  padding: EdgeInsets.symmetric(horizontal: 5),
                                  child: Icon(
                                    Icons.mosque_rounded,
                                    size: 16,
                                    color: Color(0xFFFBBF24),
                                  ),
                                ),
                                ...slots.map((slot) {
                                  final isNext = snap.nextSlot == slot;
                                  return Expanded(
                                    child: Container(
                                      margin: const EdgeInsets.symmetric(
                                        horizontal: 1.5,
                                      ),
                                      padding: const EdgeInsets.symmetric(
                                        vertical: 3.5,
                                        horizontal: 2,
                                      ),
                                      decoration: isNext
                                          ? BoxDecoration(
                                              gradient: const LinearGradient(
                                                begin: Alignment.topCenter,
                                                end: Alignment.bottomCenter,
                                                colors: [
                                                  Color(0xFFF59E0B),
                                                  Color(0xFFD97706),
                                                ],
                                              ),
                                              borderRadius:
                                                  BorderRadius.circular(9),
                                              border: Border.all(
                                                color: const Color(0xFFFEF3C7)
                                                    .withValues(alpha: 0.7),
                                                width: 0.8,
                                              ),
                                            )
                                          : null,
                                      child: Column(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Text(
                                            slot.label(isId: isId),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontFamily: 'cairo',
                                              fontSize: 9,
                                              fontWeight: isNext
                                                  ? FontWeight.w900
                                                  : FontWeight.w700,
                                              color: isNext
                                                  ? Colors.white
                                                  : Colors.white
                                                      .withValues(alpha: 0.78),
                                            ),
                                          ),
                                          Text(
                                            PrayerScheduleSnapshot.formatHm(
                                              snap.timeForSlot(slot),
                                            ),
                                            maxLines: 1,
                                            style: const TextStyle(
                                              fontFamily: 'cairo',
                                              fontSize: 10,
                                              fontWeight: FontWeight.w900,
                                              color: Colors.white,
                                              fontFeatures: [
                                                FontFeature.tabularFigures(),
                                              ],
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  );
                                }),
                              ],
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
      },
    );
  }

  double _estimateSlotProgress(DateTime now, PrayerScheduleSnapshot snap) {
    DateTime prev = snap.timeForSlot(snap.activeSlot);
    if (prev.isAfter(now)) {
      prev = prev.subtract(const Duration(days: 1));
    }
    final total = snap.nextSlotTime.difference(prev).inSeconds;
    if (total <= 0) return 0.5;
    final elapsed = now.difference(prev).inSeconds;
    return (elapsed / total).clamp(0.0, 1.0);
  }
}
