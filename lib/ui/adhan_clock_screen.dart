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

/// Original Mi-Pray Smart Adhan Clock ("Jam Adzan Pintar").
///
/// Adaptive Portrait & Landscape bedside/tabletop Adhan clock featuring:
/// - 100% original procedural Mi-Pray architectural & celestial backdrops
///   shifting dynamically across all 6 prayer-time sky phases.
/// - Switchable **Astrolabe-Mihrab Analog** (with outer solar prayer progress
///   arc, Rub el Hizb compass rose & live Qibla diamond) and **Khat-Digital**
///   tabular clock displays.
/// - Accurate offline Hijri + Gregorian date with Kemenag Hilal offset (`-2..+2`).
/// - Live `HH:MM:SS` next-prayer countdown + 5-Waktu Mihrab Arch dock with
///   per-prayer Adhan alert cycling (Adzan Penuh / Takbir Offline / Senyap).
/// - Built-in Muadzin Adhan audio engine (cached streaming + 100% offline Qari
///   Takbir fallback), live Lafadz & Jawab Adzan teleprompter, Doa Setelah
///   Adzan, and configurable Iqomah countdown timer.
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

  // Live Iqomah countdown state (optional after Adhan finishes / manual start)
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

  /// Computes progress `0.0..1.0` between previous prayer start and next prayer.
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
          backgroundColor: const Color(0xFF040E16),
          body: Stack(
            fit: StackFit.expand,
            children: [
              // 1. Original Mi-Pray Procedural Celestial & Architectural Backdrop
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

              // 2. Adaptive Portrait / Landscape Clock Foreground
              SafeArea(
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final bool isLandscape =
                        constraints.maxWidth > constraints.maxHeight * 1.08 &&
                            constraints.maxWidth >= 560;
                    if (isLandscape) {
                      return _buildLandscapeLayout(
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
  // TOP STATUS & QUICK CONTROLS BAR
  // ═══════════════════════════════════════════════════════════════════════════

  Widget _buildTopBar(
    BuildContext context, {
    required bool isId,
    required AdhanClockSettings cfg,
    required PrayerCityPreset city,
    required double qiblaDeg,
    required AdhanWeatherInfo? weather,
    required bool compact,
  }) {
    final double gap = compact ? 4.5 : 6.0;
    return Padding(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 10 : 18,
        vertical: compact ? 6 : 8,
      ),
      child: Row(
        children: [
          // Back button
          _GlassIconButton(
            key: const ValueKey('adhan_clock_back_btn'),
            icon: Icons.arrow_back_ios_new_rounded,
            tooltip: isId ? 'Kembali' : 'Back',
            compact: compact,
            onTap: () => Navigator.of(context).pop(),
          ),
          SizedBox(width: compact ? 6 : 8),

          // Location & Qibla pill (tappable to change city)
          Expanded(
            child: Align(
              alignment: Alignment.centerLeft,
              child: InkWell(
                onTap: () => _showCityPickerSheet(context, isId: isId),
                borderRadius: BorderRadius.circular(999),
                child: Container(
                  padding: EdgeInsets.symmetric(
                    horizontal: compact ? 9 : 11,
                    vertical: compact ? 5 : 6,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.30),
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(
                      color: const Color(0xFF2DD4BF).withValues(alpha: 0.35),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.location_on_rounded,
                        size: 13.5,
                        color: Color(0xFF5EEAD4),
                      ),
                      const SizedBox(width: 4),
                      Flexible(
                        child: Text(
                          city.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: 'cairo',
                            fontSize: compact ? 11.5 : 12,
                            fontWeight: FontWeight.w800,
                            color: Colors.white,
                          ),
                        ),
                      ),
                      if (weather != null && weather.cityId == city.id) ...[
                        const SizedBox(width: 5),
                        const Icon(
                          Icons.wb_sunny_rounded,
                          size: 12.5,
                          color: Color(0xFFFDE68A),
                        ),
                        const SizedBox(width: 2),
                        Text(
                          '${weather.tempC.round()}°',
                          style: const TextStyle(
                            fontFamily: 'cairo',
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFFFEF3C7),
                          ),
                        ),
                      ] else if (!compact) ...[
                        const SizedBox(width: 5),
                        Text(
                          '• ${qiblaDeg.toStringAsFixed(0)}°',
                          style: TextStyle(
                            fontFamily: 'cairo',
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: Colors.white.withValues(alpha: 0.78),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
          SizedBox(width: gap),

          // Clock Style Switcher (Astrolabe Analog <-> Khat Digital)
          _GlassIconButton(
            key: const ValueKey('adhan_clock_style_btn'),
            icon: cfg.clockStyle == AdhanClockStyle.astrolabeAnalog
                ? Icons.looks_two_rounded
                : Icons.access_time_filled_rounded,
            accentColor: const Color(0xFF5EEAD4),
            compact: compact,
            tooltip: cfg.clockStyle == AdhanClockStyle.astrolabeAnalog
                ? (isId ? 'Ganti ke Jam Digital' : 'Switch to Digital Clock')
                : (isId ? 'Ganti ke Jam Astrolabe' : 'Switch to Analog Clock'),
            onTap: _toggleClockStyle,
          ),
          SizedBox(width: gap),

          // Scene Theme Cycle
          _GlassIconButton(
            key: const ValueKey('adhan_clock_theme_btn'),
            icon: Icons.palette_rounded,
            accentColor: const Color(0xFFFBBF24),
            compact: compact,
            tooltip: '${isId ? 'Tema' : 'Theme'}: ${cfg.sceneTheme.label(isId: isId)}',
            onTap: _cycleSceneTheme,
          ),
          if (!kIsWeb) ...[
            SizedBox(width: gap),
            _GlassIconButton(
              key: const ValueKey('adhan_clock_rotate_btn'),
              icon: _forcedLandscape
                  ? Icons.stay_current_portrait_rounded
                  : Icons.stay_current_landscape_rounded,
              compact: compact,
              tooltip: isId ? 'Putar Mode Meja' : 'Toggle Desk Orientation',
              onTap: _toggleOrientation,
            ),
          ],
          if (!compact) ...[
            SizedBox(width: gap),
            _GlassIconButton(
              key: const ValueKey('adhan_clock_fullscreen_btn'),
              icon: _immersiveMode
                  ? Icons.fullscreen_exit_rounded
                  : Icons.fullscreen_rounded,
              compact: compact,
              tooltip: isId ? 'Layar Penuh' : 'Fullscreen',
              onTap: _toggleImmersive,
            ),
          ],
          SizedBox(width: gap),
          _GlassIconButton(
            key: const ValueKey('adhan_clock_settings_btn'),
            icon: Icons.tune_rounded,
            compact: compact,
            tooltip: isId ? 'Pengaturan Jam Adzan' : 'Adhan Clock Settings',
            onTap: () => _showSettingsSheet(context, isId: isId),
          ),
        ],
      ),
    );
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // PORTRAIT LAYOUT (Phone / Vertical Stand)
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
      constraints.maxWidth * 0.56,
      constraints.maxHeight * (compactH ? 0.27 : 0.31),
    ).clamp(150.0, 260.0);

    return Column(
      children: [
        _buildTopBar(
          context,
          isId: isId,
          cfg: cfg,
          city: city,
          qiblaDeg: qiblaDeg,
          weather: weather,
          compact: true,
        ),

        // Date header (Hijri + Gregorian + Syuruq chip)
        Padding(
          padding: EdgeInsets.symmetric(
            horizontal: 16,
            vertical: compactH ? 2 : 6,
          ),
          child: Column(
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(
                    Icons.nights_stay_rounded,
                    size: 14,
                    color: Color(0xFFFDE68A),
                  ),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      hijri.format(isId: isId),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: 'cairo',
                        fontSize: compactH ? 15 : 17.5,
                        fontWeight: FontWeight.w800,
                        color: const Color(0xFFFEF3C7),
                        letterSpacing: 0.3,
                      ),
                    ),
                  ),
                ],
              ),
              Text(
                '${HijriDate.formatGregorian(_now, isId: isId)}  •  ${isId ? 'Syuruq' : 'Sunrise'} ${_formatPrayerTime(snap.sunrise, use24Hour: cfg.use24Hour)}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: 'cairo',
                  fontSize: compactH ? 11 : 12,
                  fontWeight: FontWeight.w600,
                  color: Colors.white.withValues(alpha: 0.80),
                ),
              ),
            ],
          ),
        ),

        // Flexible Center Clock Stage (tap to toggle Astrolabe Analog / Khat Digital)
        Expanded(
          child: Center(
            child: GestureDetector(
              onTap: _toggleClockStyle,
              behavior: HitTestBehavior.opaque,
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 350),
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

        // Optional live Iqomah banner OR Next Prayer Mihrab Countdown Banner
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

        // Original 5-Waktu Mihrab Arch Dock
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10),
          child: _buildFiveWaktuMihrabDock(
            context,
            isId: isId,
            cfg: cfg,
            snap: snap,
            doneSet: doneSet,
            compact: compactH,
          ),
        ),

        SizedBox(height: compactH ? 8 : 12),

        // Quick Mi-Pray Action Launcher Dock
        Padding(
          padding: EdgeInsets.fromLTRB(14, 0, 14, compactH ? 6 : 10),
          child: _buildQuickActionDock(context, isId: isId, compact: compactH),
        ),
      ],
    );
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // LANDSCAPE LAYOUT (Smart Desk / Bedside / Mosque Wall Mode)
  // ═══════════════════════════════════════════════════════════════════════════

  Widget _buildLandscapeLayout(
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
      constraints.maxHeight * (tightH ? 0.50 : 0.54),
      constraints.maxWidth * 0.34,
    ).clamp(138.0, 265.0);

    return Column(
      children: [
        _buildTopBar(
          context,
          isId: isId,
          cfg: cfg,
          city: city,
          qiblaDeg: qiblaDeg,
          weather: weather,
          compact: tightH,
        ),

        // Split Hero Row: Clock (left) + Date, Countdown & Quick Actions (right)
        Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                // Left Clock Showcase
                Expanded(
                  flex: 45,
                  child: Center(
                    child: GestureDetector(
                      onTap: _toggleClockStyle,
                      behavior: HitTestBehavior.opaque,
                      child: AnimatedSwitcher(
                        duration: const Duration(milliseconds: 350),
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
                                compact: tightH,
                                landscape: true,
                              ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 16),

                // Right Info, Countdown & Quick Actions
                Expanded(
                  flex: 55,
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // Hijri + Gregorian stack
                      Row(
                        children: [
                          const Icon(
                            Icons.nights_stay_rounded,
                            size: 15,
                            color: Color(0xFFFDE68A),
                          ),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              hijri.format(isId: isId),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontFamily: 'cairo',
                                fontSize: tightH ? 15 : 19,
                                fontWeight: FontWeight.w800,
                                color: const Color(0xFFFEF3C7),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 1),
                      Text(
                        '${HijriDate.formatGregorian(_now, isId: isId)}  •  ${isId ? 'Syuruq' : 'Sunrise'} ${_formatPrayerTime(snap.sunrise, use24Hour: cfg.use24Hour)}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: 'cairo',
                          fontSize: tightH ? 11 : 12.5,
                          fontWeight: FontWeight.w600,
                          color: Colors.white.withValues(alpha: 0.78),
                        ),
                      ),
                      SizedBox(height: tightH ? 8 : 12),

                      // Countdown / Iqomah Card
                      _iqomahEndsAt != null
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

                      SizedBox(height: tightH ? 8 : 12),

                      // Quick Actions Row
                      _buildQuickActionDock(
                        context,
                        isId: isId,
                        compact: true,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),

        // Bottom 5-Waktu Mihrab Arch Dock
        Padding(
          padding: EdgeInsets.fromLTRB(16, 4, 16, tightH ? 6 : 10),
          child: _buildFiveWaktuMihrabDock(
            context,
            isId: isId,
            cfg: cfg,
            snap: snap,
            doneSet: doneSet,
            compact: tightH,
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

    final String hhDisplay = cfg.arabicNumerals ? HijriDate.toArabicIndic(hh) : hh;
    final String mmDisplay = cfg.arabicNumerals ? HijriDate.toArabicIndic(mm) : mm;
    final String ssDisplay = cfg.arabicNumerals ? HijriDate.toArabicIndic(ss) : ss;

    final double mainSize = landscape
        ? (compact ? 58 : 74)
        : (compact ? 64 : 84);

    return FittedBox(
      key: key,
      fit: BoxFit.scaleDown,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 14),
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: 0.24),
          borderRadius: BorderRadius.circular(28),
          border: Border.all(
            color: const Color(0xFF2DD4BF).withValues(alpha: 0.28),
            width: 1.2,
          ),
          boxShadow: [
            BoxShadow(
              color: const Color(0xFF14B8A6).withValues(alpha: 0.14),
              blurRadius: 28,
              spreadRadius: 2,
            ),
          ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Text(
              '$hhDisplay:$mmDisplay',
              style: TextStyle(
                fontFamily: 'cairo',
                fontSize: mainSize,
                fontWeight: FontWeight.w900,
                height: 0.96,
                letterSpacing: 1.5,
                fontFeatures: const [FontFeature.tabularFigures()],
                color: Colors.white,
                shadows: [
                  Shadow(
                    color: const Color(0xFF14B8A6).withValues(alpha: 0.45),
                    blurRadius: 18,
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
                      fontSize: compact ? 14 : 16,
                      fontWeight: FontWeight.w800,
                      color: const Color(0xFFFDE68A),
                      height: 1.0,
                    ),
                  ),
                const SizedBox(height: 3),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFF14B8A6).withValues(alpha: 0.24),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: const Color(0xFF5EEAD4).withValues(alpha: 0.45),
                    ),
                  ),
                  child: Text(
                    ssDisplay,
                    style: TextStyle(
                      fontFamily: 'cairo',
                      fontSize: compact ? 19 : 24,
                      fontWeight: FontWeight.w900,
                      height: 1.0,
                      fontFeatures: const [FontFeature.tabularFigures()],
                      color: const Color(0xFF5EEAD4),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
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
    final nextTime = _formatPrayerTime(snap.nextSlotTime, use24Hour: cfg.use24Hour);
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
                const Color(0xFFB45309).withValues(alpha: 0.56),
              ],
            ),
            borderRadius: BorderRadius.circular(22),
            border: Border.all(
              color: const Color(0xFFFDE68A).withValues(alpha: 0.36),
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
                            color: const Color(0xFFA7F3D0).withValues(alpha: 0.92),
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

                  // Ticking HH:MM:SS + Quick Uji Adzan trigger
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
                              color: const Color(0xFF5EEAD4).withValues(alpha: 0.55),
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

              // Luminous Solar Progress Bar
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
                        child: DecoratedBox(
                          decoration: const BoxDecoration(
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
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            const Color(0xFF065F46).withValues(alpha: 0.88),
            const Color(0xFF0F766E).withValues(alpha: 0.88),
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
          const Icon(Icons.timer_rounded, color: Color(0xFFFDE68A), size: 24),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  isId ? 'HITUNG MUNDUR IQOMAH ($slotName)' : 'IQAMAH COUNTDOWN ($slotName)',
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
                padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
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
            icon: const Icon(Icons.close_rounded, color: Colors.white70, size: 18),
            visualDensity: VisualDensity.compact,
          ),
        ],
      ),
    );
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // ORIGINAL 5-WAKTU MIHRAB ARCH DOCK
  // ═══════════════════════════════════════════════════════════════════════════

  Widget _buildFiveWaktuMihrabDock(
    BuildContext context, {
    required bool isId,
    required AdhanClockSettings cfg,
    required PrayerScheduleSnapshot snap,
    required Set<PrayerSlotKind> doneSet,
    required bool compact,
  }) {
    const slots = [
      PrayerSlotKind.subuh,
      PrayerSlotKind.dzuhur,
      PrayerSlotKind.ashar,
      PrayerSlotKind.maghrib,
      PrayerSlotKind.isya,
    ];

    return Row(
      children: slots.map((slot) {
        final bool isNext = snap.nextSlot == slot;
        final bool isActive = snap.activeSlot == slot;
        final bool isDone = doneSet.contains(slot);
        final AdhanAlertMode alertMode = cfg.alertFor(slot);
        final String timeText = _formatPrayerTime(
          snap.timeForSlot(slot),
          use24Hour: cfg.use24Hour,
        );

        final IconData alertIcon;
        final Color alertColor;
        switch (alertMode) {
          case AdhanAlertMode.fullAdhan:
            alertIcon = Icons.volume_up_rounded;
            alertColor = const Color(0xFF5EEAD4);
          case AdhanAlertMode.shortTakbir:
            alertIcon = Icons.notifications_active_rounded;
            alertColor = const Color(0xFFFDE68A);
          case AdhanAlertMode.silent:
            alertIcon = Icons.volume_off_rounded;
            alertColor = Colors.white38;
        }

        return Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 3),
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
                padding: EdgeInsets.symmetric(
                  horizontal: 4,
                  vertical: compact ? 7 : 10,
                ),
                decoration: BoxDecoration(
                  gradient: isNext
                      ? LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            const Color(0xFF14B8A6).withValues(alpha: 0.72),
                            const Color(0xFF0F766E).withValues(alpha: 0.85),
                          ],
                        )
                      : null,
                  color: isNext
                      ? null
                      : Colors.black.withValues(alpha: isActive ? 0.44 : 0.34),
                  // Signature Mi-Pray Mihrab Arch top silhouette
                  borderRadius: const BorderRadius.only(
                    topLeft: Radius.circular(22),
                    topRight: Radius.circular(22),
                    bottomLeft: Radius.circular(12),
                    bottomRight: Radius.circular(12),
                  ),
                  border: Border.all(
                    color: isNext
                        ? const Color(0xFFFDE68A).withValues(alpha: 0.85)
                        : (isActive
                            ? const Color(0xFF2DD4BF).withValues(alpha: 0.48)
                            : Colors.white.withValues(alpha: 0.14)),
                    width: isNext ? 1.5 : 1.0,
                  ),
                  boxShadow: isNext
                      ? [
                          BoxShadow(
                            color: const Color(0xFF14B8A6).withValues(alpha: 0.35),
                            blurRadius: 14,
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
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          _slotSkyIcon(slot),
                          size: compact ? 12 : 14,
                          color: isNext
                              ? const Color(0xFFFEF3C7)
                              : const Color(0xFF99F6E4),
                        ),
                        if (isDone) ...[
                          const SizedBox(width: 2),
                          const Icon(
                            Icons.check_circle_rounded,
                            size: 11,
                            color: Color(0xFFA7F3D0),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      slot.label(isId: isId),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: 'cairo',
                        fontSize: compact ? 10.5 : 11.5,
                        fontWeight: FontWeight.w800,
                        color: isNext
                            ? Colors.white
                            : Colors.white.withValues(alpha: 0.86),
                      ),
                    ),
                    const SizedBox(height: 1),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        timeText,
                        style: TextStyle(
                          fontFamily: 'cairo',
                          fontSize: compact ? 11.5 : 13,
                          fontWeight: FontWeight.w900,
                          fontFeatures: const [FontFeature.tabularFigures()],
                          color: isNext
                              ? const Color(0xFFFEF3C7)
                              : Colors.white,
                        ),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Icon(
                      alertIcon,
                      size: compact ? 13 : 14.5,
                      color: alertColor,
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      }).toList(),
    );
  }

  IconData _slotSkyIcon(PrayerSlotKind slot) {
    switch (slot) {
      case PrayerSlotKind.subuh:
        return Icons.wb_twilight_rounded;
      case PrayerSlotKind.dzuhur:
        return Icons.wb_sunny_rounded;
      case PrayerSlotKind.ashar:
        return Icons.sunny_snowing;
      case PrayerSlotKind.maghrib:
        return Icons.nights_stay_outlined;
      case PrayerSlotKind.isya:
        return Icons.dark_mode_rounded;
      case PrayerSlotKind.sunnah:
      case PrayerSlotKind.custom:
        return Icons.mosque_rounded;
    }
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // QUICK MI-PRAY FEATURE LAUNCHER DOCK
  // ═══════════════════════════════════════════════════════════════════════════

  Widget _buildQuickActionDock(
    BuildContext context, {
    required bool isId,
    required bool compact,
  }) {
    return Row(
      children: [
        Expanded(
          child: _ClockDockAction(
            icon: Icons.mosque_rounded,
            label: isId ? 'Mode Imam' : 'Imam Mode',
            accent: const Color(0xFF34D399),
            compact: compact,
            onTap: () {
              Navigator.of(context).pop();
              (widget.onOpenImamSetup ?? widget.onOpenPrayerMode)?.call();
            },
          ),
        ),
        const SizedBox(width: 6),
        Expanded(
          child: _ClockDockAction(
            icon: Icons.explore_rounded,
            label: isId ? 'Kiblat' : 'Qibla',
            accent: const Color(0xFF38BDF8),
            compact: compact,
            onTap: () => unawaited(
              SajadahSmartScreen.show(
                context,
                initialTab: 0,
                onOpenImamMode: widget.onOpenImamSetup,
              ),
            ),
          ),
        ),
        const SizedBox(width: 6),
        Expanded(
          child: _ClockDockAction(
            icon: Icons.fingerprint_rounded,
            label: isId ? 'Tasbih' : 'Tasbih',
            accent: const Color(0xFFFBBF24),
            compact: compact,
            onTap: () => unawaited(
              SajadahSmartScreen.show(
                context,
                initialTab: 2,
                onOpenImamMode: widget.onOpenImamSetup,
              ),
            ),
          ),
        ),
        const SizedBox(width: 6),
        Expanded(
          child: _ClockDockAction(
            icon: Icons.menu_book_rounded,
            label: isId ? 'Panduan' : 'Tutor',
            accent: const Color(0xFFF97316),
            compact: compact,
            onTap: () => unawaited(SholatTutorScreen.show(context)),
          ),
        ),
      ],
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
                  // Header row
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
                            color: const Color(0xFF5EEAD4).withValues(alpha: 0.55),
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
                                  ? (isId ? 'Memuat Audio Adzan...' : 'Loading Adhan...')
                                  : (playback.isTestMode
                                      ? (isId ? 'Uji Suara Adzan' : 'Adhan Sound Test')
                                      : (isId ? 'Adzan Berkumandang' : 'Adhan Calling')),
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

                  // Title + Muadzin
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

                  // Audio progress bar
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

                  // Center content: Lafadz & Jawab Sunnah OR Doa Setelah Adzan
                  Expanded(
                    child: _showDoaSetelahAdzan
                        ? _buildAfterAdhanDuaCard(isId: isId)
                        : ListView.separated(
                            itemCount: phrases.length,
                            separatorBuilder: (_, __) => const SizedBox(height: 8),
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
                                        ? const Color(0xFFFBBF24).withValues(alpha: 0.55)
                                        : Colors.white.withValues(alpha: 0.12),
                                  ),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.stretch,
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
                                        color: Colors.white.withValues(alpha: 0.85),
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

                  // Bottom action buttons: Mulai Iqomah + Hentikan Adzan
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
                              color: const Color(0xFFFDE68A).withValues(alpha: 0.6),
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
                    const Icon(Icons.location_city_rounded, color: Color(0xFF5EEAD4)),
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
      ),
    );
  }
}

// =============================================================================
// REUSABLE SUB-WIDGETS & SETTINGS SHEET
// =============================================================================

class _GlassIconButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final Color? accentColor;
  final bool compact;

  const _GlassIconButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.accentColor,
    this.compact = false,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: Colors.black.withValues(alpha: 0.30),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(11),
          side: BorderSide(color: Colors.white.withValues(alpha: 0.18)),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(11),
          onTap: onTap,
          child: Padding(
            padding: EdgeInsets.all(compact ? 6.0 : 7.5),
            child: Icon(
              icon,
              size: compact ? 16 : 17,
              color: accentColor ?? Colors.white,
            ),
          ),
        ),
      ),
    );
  }
}

class _ClockDockAction extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color accent;
  final bool compact;
  final VoidCallback onTap;

  const _ClockDockAction({
    required this.icon,
    required this.label,
    required this.accent,
    required this.compact,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.black.withValues(alpha: 0.34),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: accent.withValues(alpha: 0.35)),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: 6,
            vertical: compact ? 7 : 9,
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: compact ? 15 : 17, color: accent),
              const SizedBox(width: 5),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: 'cairo',
                    fontSize: compact ? 10.5 : 11.5,
                    fontWeight: FontWeight.w800,
                    color: Colors.white,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AdhanClockSettingsSheet extends StatelessWidget {
  final bool isId;
  final AdhanClockService adhan;
  final PrayerScheduleService schedule;

  const _AdhanClockSettingsSheet({
    required this.isId,
    required this.adhan,
    required this.schedule,
  });

  @override
  Widget build(BuildContext context) {
    return DraggableScrollableSheet(
      initialChildSize: 0.78,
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
                      const Icon(Icons.mosque_rounded, color: Color(0xFF5EEAD4)),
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
                        icon: const Icon(Icons.close_rounded, color: Colors.white70),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: ListView(
                    controller: scrollCtrl,
                    padding: const EdgeInsets.fromLTRB(18, 4, 18, 28),
                    children: [
                      // 1. Style & Format
                      _sectionLabel(isId ? 'TAMPILAN JAM' : 'CLOCK APPEARANCE'),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(
                            child: _selectTile(
                              title: isId ? 'Astrolabe Analog' : 'Astrolabe Analog',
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
                              title: isId ? 'Khat Digital' : 'Khat Digital',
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

                      // Theme selector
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
                                color: sel ? const Color(0xFF042F2E) : Colors.white,
                              ),
                            ),
                            selected: sel,
                            selectedColor: const Color(0xFF5EEAD4),
                            backgroundColor: Colors.white.withValues(alpha: 0.08),
                            side: BorderSide(
                              color: sel
                                  ? const Color(0xFF5EEAD4)
                                  : Colors.white24,
                            ),
                            onSelected: (_) => unawaited(
                              adhan.updateSettings(cfg.copyWith(sceneTheme: t)),
                            ),
                          );
                        }).toList(),
                      ),
                      const SizedBox(height: 12),

                      // Toggles
                      SwitchListTile.adaptive(
                        contentPadding: EdgeInsets.zero,
                        activeThumbColor: const Color(0xFF2DD4BF),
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
                        activeThumbColor: const Color(0xFF2DD4BF),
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
                        activeThumbColor: const Color(0xFF2DD4BF),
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

                      // 2. Muadzin Voice Catalog
                      _sectionLabel(isId ? 'SUARA MUADZIN' : 'MUADZIN VOICE'),
                      const SizedBox(height: 8),
                      ...AdhanMuadzinPreset.catalog.map((m) {
                        final selected = cfg.muadzinId == m.id;
                        return Container(
                          margin: const EdgeInsets.only(bottom: 7),
                          decoration: BoxDecoration(
                            color: selected
                                ? const Color(0xFF14B8A6).withValues(alpha: 0.22)
                                : Colors.white.withValues(alpha: 0.05),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: selected
                                  ? const Color(0xFF5EEAD4)
                                  : Colors.white12,
                            ),
                          ),
                          child: ListTile(
                            dense: true,
                            onTap: () => unawaited(
                              adhan.updateSettings(cfg.copyWith(muadzinId: m.id)),
                            ),
                            leading: Icon(
                              selected
                                  ? Icons.radio_button_checked_rounded
                                  : Icons.radio_button_off_rounded,
                              color: selected
                                  ? const Color(0xFF5EEAD4)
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

                      // 3. Hijri Calibration & Iqomah Timer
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
                              isId ? 'Koreksi Tanggal Hijriyah' : 'Hijri Day Offset',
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
                              isId ? 'Durasi Hitung Mundur Iqomah' : 'Iqamah Timer',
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
        color: Color(0xFF5EEAD4),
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
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
        decoration: BoxDecoration(
          color: selected
              ? const Color(0xFF14B8A6).withValues(alpha: 0.24)
              : Colors.white.withValues(alpha: 0.06),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: selected ? const Color(0xFF5EEAD4) : Colors.white12,
          ),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              icon,
              size: 17,
              color: selected ? const Color(0xFF5EEAD4) : Colors.white70,
            ),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: 'cairo',
                  fontSize: 12,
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
