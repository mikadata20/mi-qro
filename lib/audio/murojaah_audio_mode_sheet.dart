import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/app_state.dart';
import '../core/highlighting_controller.dart';
import '../core/platform_utils.dart';
import '../core/prayer_ring_remote_service.dart';
import '../ui/widgets/dialogs/dialog_base.dart';
import '../ui/widgets/dialogs/prayer_ring_remote_sheet.dart';
import 'camcorder_sound_helper.dart';
import 'quran_audio_service.dart';

/// Hands-free Audio-Only Muroja'ah sheet.
///
/// Plays an ayah via Al-Husary, pauses for a configurable recitation window
/// with a gentle chime, then auto-advances (or repeats) without touching
/// the Sherpa-ONNX AI detection pipeline. Also supports Bluetooth Ring Remote
/// controls when enabled.
class MurojaahAudioModeSheet extends StatefulWidget {
  const MurojaahAudioModeSheet({super.key});

  static Future<void> show(BuildContext context) {
    return showAdaptiveModalSheet<void>(
      context: context,
      clipRadius: 28,
      builder: (_) => const MurojaahAudioModeSheet(),
    ).then((_) {
      unawaited(QuranAudioService.instance.stop());
    });
  }

  @override
  State<MurojaahAudioModeSheet> createState() => _MurojaahAudioModeSheetState();
}

class _MurojaahAudioModeSheetState extends State<MurojaahAudioModeSheet> {
  static const List<int> _pauseOptions = [5, 8, 12, 18];
  static const List<double> _ladderRates = [0.8, 1.0, 1.25];

  late int _surah;
  late int _ayah;
  int _pauseSeconds = 8;
  bool _repeatAyah = false;
  double _speed = 1.0; // 0.8 (Tahqiq), 1.0 (Tadwir), 1.25 (Hadr)
  bool _speedLadder = false; // Auto 0.8x -> 1.0x -> 1.25x progression
  int _ladderStep = 0;
  bool _isRunning = false;
  bool _isReciteWindow = false;
  int _remainingPause = 0;
  int _runGeneration = 0;
  Timer? _countdownTimer;

  @override
  void initState() {
    super.initState();
    final app = AppState.instance;
    _surah = QuranMetadata.clampSurah(app.lastSurah);
    _ayah = app.lastAyah.clamp(1, QuranMetadata.getAyahCount(_surah));
    unawaited(_initRingRemote());
  }

  Future<void> _initRingRemote() async {
    final ring = PrayerRingRemoteService.instance;
    await ring.ensureLoaded();
    if (!mounted) return;
    await ring.registerConsumer(
      'murojaah_audio_sheet',
      onAction: _handleRingAction,
    );
  }

  void _handleRingAction(PrayerRingAction action, RingSignalEvent event) {
    if (!mounted) return;
    final maxAyah = QuranMetadata.getAyahCount(_surah);
    switch (action) {
      case PrayerRingAction.nextAyah:
        if (_ayah < maxAyah) _stepAyah(1);
        break;
      case PrayerRingAction.prevAyah:
        if (_ayah > 1) _stepAyah(-1);
        break;
      case PrayerRingAction.nextRakaat:
        if (_isRunning) {
          _stopLoop();
        } else {
          unawaited(_startLoop());
        }
        break;
      case PrayerRingAction.toggleMic:
        setState(() => _repeatAyah = !_repeatAyah);
        break;
      case PrayerRingAction.togglePlayerMode:
        if (_isRunning) {
          _stopLoop();
        } else {
          unawaited(_startLoop());
        }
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

  @override
  void dispose() {
    _runGeneration++;
    _countdownTimer?.cancel();
    unawaited(
      PrayerRingRemoteService.instance
          .unregisterConsumer('murojaah_audio_sheet'),
    );
    unawaited(QuranAudioService.instance.stop());
    super.dispose();
  }

  void _stepAyah(int delta) {
    final maxAyah = QuranMetadata.getAyahCount(_surah);
    final next = (_ayah + delta).clamp(1, maxAyah);
    if (next == _ayah) return;
    HapticFeedback.selectionClick();
    final bool wasRunning = _isRunning;
    setState(() {
      _ayah = next;
      _ladderStep = 0;
    });
    if (wasRunning) {
      unawaited(_startLoop());
    }
  }

  Future<void> _startLoop() async {
    final int gen = ++_runGeneration;
    setState(() {
      _isRunning = true;
      _isReciteWindow = false;
    });

    while (mounted && _isRunning && gen == _runGeneration) {
      final activeSpeed = _speedLadder ? _ladderRates[_ladderStep % 3] : _speed;
      await QuranAudioService.instance.setPlaybackSpeed(activeSpeed);

      if (!mounted || !_isRunning || gen != _runGeneration) break;
      setState(() {
        _isReciteWindow = false;
        _remainingPause = 0;
        if (_speedLadder) _speed = activeSpeed;
      });

      await QuranAudioService.instance.play(
        surah: _surah,
        ayah: _ayah,
        continuous: false,
      );

      // Wait until ayah playback starts & completes
      await Future<void>.delayed(const Duration(milliseconds: 350));
      while (mounted &&
          _isRunning &&
          gen == _runGeneration &&
          QuranAudioService.instance.isPlayingNotifier.value) {
        await Future<void>.delayed(const Duration(milliseconds: 250));
      }

      if (!mounted || !_isRunning || gen != _runGeneration) break;

      // Enter hands-free user recite window
      CamcorderSoundHelper.instance.playRecordChime(isStart: true);
      setState(() {
        _isReciteWindow = true;
        _remainingPause = _pauseSeconds;
      });

      for (int s = _pauseSeconds; s > 0; s--) {
        if (!mounted || !_isRunning || gen != _runGeneration) break;
        setState(() => _remainingPause = s);
        await Future<void>.delayed(const Duration(seconds: 1));
      }

      if (!mounted || !_isRunning || gen != _runGeneration) break;

      if (_speedLadder && _ladderStep < 2) {
        setState(() => _ladderStep++);
      } else if (!_repeatAyah) {
        _ladderStep = 0;
        final maxAyah = QuranMetadata.getAyahCount(_surah);
        if (_ayah < maxAyah) {
          setState(() => _ayah++);
        } else if (_surah < 114) {
          setState(() {
            _surah++;
            _ayah = 1;
          });
        } else {
          _stopLoop();
          break;
        }
      }
    }
  }

  void _stopLoop() {
    _runGeneration++;
    _countdownTimer?.cancel();
    unawaited(QuranAudioService.instance.stop());
    if (mounted) {
      setState(() {
        _isRunning = false;
        _isReciteWindow = false;
        _remainingPause = 0;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = AppState.instance;
    final bool isDark = app.isDarkMode;
    final bool isId = app.isIndonesian;
    final layout = app.layoutMetrics(context);
    final bool isWide = layout.isWide;
    final bool isTv = layout.isTv;
    final String surahName = QuranMetadata.getSurahNameArabic(_surah);
    final int maxAyah = QuranMetadata.getAyahCount(_surah);

    // Theme-aware color tokens matched to crisp Light & Deep Dark surfaces
    final Color sheetBg = isDark ? const Color(0xFF0E1B22) : Colors.white;
    final Color inkPrimary =
        isDark ? const Color(0xFFF8FAFC) : const Color(0xFF0F172A);
    final Color inkSecondary =
        isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B);
    final Color statusCardBg =
        isDark ? const Color(0xFF13242D) : const Color(0xFFFAF9F4);
    final Color statusCardBorder = _isReciteWindow
        ? const Color(0xFFF59E0B)
        : (_isRunning
            ? const Color(0xFF10B981)
            : (isDark
                ? Colors.white.withValues(alpha: 0.10)
                : const Color(0xFFE7E4DA)));
    const Color emerald = Color(0xFF0FA968);
    const Color deepTeal = Color(0xFF0F766E);
    const Color statusTeal = Color(0xFF0D7A66);

    return Align(
      alignment: Alignment.bottomCenter,
      heightFactor: 1.0,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: layout.sheetMaxWidth),
        child: Container(
          padding: EdgeInsets.fromLTRB(
            isWide ? 26 : 18,
            12,
            isWide ? 26 : 18,
            isWide ? 28 : 22,
          ),
          decoration: BoxDecoration(
            color: sheetBg,
            borderRadius: DialogTokens.modalBorderRadius(context, 28),
            border: Border.all(
              color: isDark
                  ? Colors.white.withValues(alpha: 0.08)
                  : const Color(0xFFE2E8F0).withValues(alpha: 0.7),
            ),
            boxShadow: isDark
                ? null
                : [
                    BoxShadow(
                      color: const Color(0xFF0F172A).withValues(alpha: 0.08),
                      blurRadius: 24,
                      offset: const Offset(0, -6),
                    ),
                  ],
          ),
          child: SafeArea(
            top: false,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Drag handle
                Center(
                  child: Container(
                    width: 44,
                    height: 4.5,
                    decoration: BoxDecoration(
                      color: isDark
                          ? Colors.white.withValues(alpha: 0.22)
                          : const Color(0xFFCBD5E1),
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                ),
                const SizedBox(height: 16),

                // Header: Mint Headphones-Wave Badge + Title + Subtitle
                Row(
                  children: [
                    Container(
                      width: 48,
                      height: 48,
                      decoration: BoxDecoration(
                        color: isDark
                            ? const Color(0xFF10B981).withValues(alpha: 0.18)
                            : const Color(0xFFD7F9EC),
                        borderRadius: BorderRadius.circular(15),
                      ),
                      child: Center(
                        child: CustomPaint(
                          size: const Size(26, 26),
                          painter: _HeadphonesWavePainter(
                            color: isDark
                                ? const Color(0xFF34D399)
                                : const Color(0xFF0D9468),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            "Audio-Only Muroja'ah (Hands-Free)",
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontFamily: 'cairo',
                              fontSize: 16.5,
                              fontWeight: FontWeight.w900,
                              letterSpacing: -0.2,
                              color: inkPrimary,
                              height: 1.2,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            isId
                                ? 'Putar ayat → jeda giliran Anda → lanjut otomatis'
                                : 'Play ayah → pause for your turn → auto-advance',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontFamily: 'cairo',
                              fontSize: 12.2,
                              fontWeight: FontWeight.w500,
                              color: inkSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    ValueListenableBuilder<PrayerRingInputMode>(
                      valueListenable:
                          PrayerRingRemoteService.instance.inputModeNotifier,
                      builder: (_, ringMode, __) {
                        final bool active = ringMode.ringActive;
                        return Padding(
                          padding: const EdgeInsets.only(left: 6),
                          child: Tooltip(
                            message: active
                                ? (isId
                                    ? 'Pengaturan Remote Bluetooth (Aktif)'
                                    : 'Bluetooth Remote Settings (Active)')
                                : (isId
                                    ? 'Atur Remote Bluetooth (Next/Prev Ayat)'
                                    : 'Setup Bluetooth Remote (Next/Prev Ayah)'),
                            child: InkWell(
                              key: const ValueKey('murojaah_ring_remote_btn'),
                              borderRadius: BorderRadius.circular(10),
                              onTap: () => showPrayerRingRemoteSheet(
                                context,
                                forceDark: isDark,
                              ),
                              child: Container(
                                padding: const EdgeInsets.all(6),
                                decoration: BoxDecoration(
                                  color: active
                                      ? emerald.withValues(
                                          alpha: isDark ? 0.22 : 0.12,
                                        )
                                      : (isDark
                                          ? Colors.white.withValues(alpha: 0.06)
                                          : const Color(0xFFF1F5F9)),
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(
                                    color: active
                                        ? emerald.withValues(alpha: 0.45)
                                        : inkSecondary.withValues(alpha: 0.25),
                                  ),
                                ),
                                child: Icon(
                                  active
                                      ? Icons.bluetooth_connected_rounded
                                      : Icons.bluetooth_rounded,
                                  size: 16,
                                  color: active ? emerald : inkSecondary,
                                ),
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 16),

                // Warm Ivory Surah & Status Display Card
                AnimatedContainer(
                  duration: const Duration(milliseconds: 220),
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 16,
                  ),
                  decoration: BoxDecoration(
                    color: statusCardBg,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(
                      color: statusCardBorder,
                      width: (_isReciteWindow || _isRunning) ? 1.5 : 1.0,
                    ),
                  ),
                  child: Column(
                    children: [
                      Text(
                        '$surahName  •  ${isId ? "Ayat" : "Ayah"} $_ayah / $maxAyah',
                        textAlign: TextAlign.center,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: 'cairo',
                          fontSize: 19,
                          fontWeight: FontWeight.w900,
                          color: inkPrimary,
                          height: 1.25,
                        ),
                      ),
                      const SizedBox(height: 7),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            !_isRunning
                                ? Icons.visibility_outlined
                                : (_isReciteWindow
                                    ? Icons.record_voice_over_rounded
                                    : Icons.graphic_eq_rounded),
                            size: 16,
                            color: _isReciteWindow
                                ? const Color(0xFFD97706)
                                : (isDark
                                    ? const Color(0xFF34D399)
                                    : statusTeal),
                          ),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              !_isRunning
                                  ? (isId
                                      ? "Siap diputar untuk muroja'ah tanpa lihat layar"
                                      : "Ready for eyes-free muroja'ah playback")
                                  : (_isReciteWindow
                                      ? (isId
                                          ? 'Giliran Anda mengulang... ($_remainingPause dtk)'
                                          : 'Your turn to recite... (${_remainingPause}s)')
                                      : (isId
                                          ? 'Mendengarkan Qari Al-Husary${_speedLadder ? " (${_speed}×)" : ""}...'
                                          : 'Listening to Qari Al-Husary${_speedLadder ? " (${_speed}×)" : ""}...')),
                              textAlign: TextAlign.center,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontFamily: 'cairo',
                                fontSize: 12.8,
                                fontWeight: FontWeight.w700,
                                color: _isReciteWindow
                                    ? const Color(0xFFD97706)
                                    : (isDark
                                        ? const Color(0xFF34D399)
                                        : statusTeal),
                              ),
                            ),
                          ),
                        ],
                      ),
                      if (_isReciteWindow && _pauseSeconds > 0) ...[
                        const SizedBox(height: 10),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(999),
                          child: LinearProgressIndicator(
                            value: (_remainingPause / _pauseSeconds)
                                .clamp(0.0, 1.0),
                            minHeight: 4,
                            backgroundColor:
                                const Color(0xFFF59E0B).withValues(alpha: 0.18),
                            valueColor: const AlwaysStoppedAnimation<Color>(
                              Color(0xFFF59E0B),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 16),

                // Row 1: Jeda Baca (5s / 8s / 12s / 18s) + Ulangi (responsive Wrap — all visible on-screen)
                Wrap(
                  spacing: 6,
                  runSpacing: 7,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(right: 2),
                      child: Text(
                        isId ? 'Jeda Baca:' : 'Pause:',
                        style: TextStyle(
                          fontFamily: 'cairo',
                          fontSize: 12.8,
                          fontWeight: FontWeight.w800,
                          color: inkPrimary,
                        ),
                      ),
                    ),
                    for (final sec in _pauseOptions)
                      _buildPausePill(
                        seconds: sec,
                        selected: _pauseSeconds == sec,
                        isDark: isDark,
                        inkPrimary: inkPrimary,
                        inkSecondary: inkSecondary,
                      ),
                    _buildRepeatPill(
                      isId: isId,
                      isDark: isDark,
                      inkPrimary: inkPrimary,
                    ),
                  ],
                ),
                const SizedBox(height: 11),

                // Row 2: Tempo (0.8x Tahqiq | 1.0x | 1.25x Hadr | Tangga)
                Wrap(
                  spacing: 6,
                  runSpacing: 7,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(right: 2),
                      child: Text(
                        isId ? 'Tempo:' : 'Speed:',
                        style: TextStyle(
                          fontFamily: 'cairo',
                          fontSize: 12.8,
                          fontWeight: FontWeight.w800,
                          color: inkPrimary,
                        ),
                      ),
                    ),
                    _buildTempoPill(
                      key: const ValueKey('murojaah_tempo_tahqiq'),
                      selected: !_speedLadder && (_speed - 0.8).abs() < 0.05,
                      isDark: isDark,
                      accent: const Color(0xFFD97706),
                      borderColor: const Color(0xFFEAB308),
                      tintLight: const Color(0xFFFEFCE8),
                      label: '0.8× Tahqiq',
                      leadingIcon: CustomPaint(
                        size: const Size(15, 13),
                        painter: _TurtleIconPainter(
                          color: (!_speedLadder && (_speed - 0.8).abs() < 0.05)
                              ? Colors.white
                              : const Color(0xFFB45309),
                        ),
                      ),
                      onTap: () {
                        HapticFeedback.selectionClick();
                        setState(() {
                          _speedLadder = false;
                          _speed = 0.8;
                        });
                        unawaited(
                          QuranAudioService.instance.setPlaybackSpeed(0.8),
                        );
                      },
                    ),
                    _buildTempoPill(
                      key: const ValueKey('murojaah_tempo_normal'),
                      selected: !_speedLadder && (_speed - 1.0).abs() < 0.05,
                      isDark: isDark,
                      accent: const Color(0xFF0284C7),
                      borderColor: const Color(0xFF38BDF8),
                      tintLight: const Color(0xFFF0F9FF),
                      label: '1×',
                      leadingIcon: Icon(
                        Icons.bolt_rounded,
                        size: 15.5,
                        color: (!_speedLadder && (_speed - 1.0).abs() < 0.05)
                            ? Colors.white
                            : const Color(0xFF0284C7),
                      ),
                      onTap: () {
                        HapticFeedback.selectionClick();
                        setState(() {
                          _speedLadder = false;
                          _speed = 1.0;
                        });
                        unawaited(
                          QuranAudioService.instance.setPlaybackSpeed(1.0),
                        );
                      },
                    ),
                    _buildTempoPill(
                      key: const ValueKey('murojaah_tempo_hadr'),
                      selected: !_speedLadder && (_speed - 1.25).abs() < 0.05,
                      isDark: isDark,
                      accent: const Color(0xFF7C3AED),
                      borderColor: const Color(0xFFA78BFA),
                      tintLight: const Color(0xFFF5F3FF),
                      label: '1.25× Hadr',
                      leadingIcon: Icon(
                        Icons.rocket_launch_outlined,
                        size: 14,
                        color: (!_speedLadder && (_speed - 1.25).abs() < 0.05)
                            ? Colors.white
                            : const Color(0xFF7C3AED),
                      ),
                      onTap: () {
                        HapticFeedback.selectionClick();
                        setState(() {
                          _speedLadder = false;
                          _speed = 1.25;
                        });
                        unawaited(
                          QuranAudioService.instance.setPlaybackSpeed(1.25),
                        );
                      },
                    ),
                    _buildTempoPill(
                      key: const ValueKey('murojaah_tempo_ladder'),
                      selected: _speedLadder,
                      isDark: isDark,
                      accent: const Color(0xFFE11D48),
                      borderColor: const Color(0xFFFDA4AF),
                      tintLight: const Color(0xFFFFF1F2),
                      label: isId ? 'Tangga' : 'Ladder',
                      leadingIcon: Icon(
                        Icons.stairs_rounded,
                        size: 14.5,
                        color: _speedLadder
                            ? Colors.white
                            : const Color(0xFFE11D48),
                      ),
                      onTap: () {
                        HapticFeedback.selectionClick();
                        setState(() {
                          _speedLadder = !_speedLadder;
                          _ladderStep = 0;
                        });
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 20),

                // Big Hands-Free Circular Transport Controls
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    _buildSkipCircleButton(
                      key: const ValueKey('murojaah_prev_btn'),
                      icon: Icons.skip_previous_rounded,
                      tooltip: isId ? 'Ayat Sebelumnya' : 'Previous Ayah',
                      enabled: _ayah > 1,
                      color: deepTeal,
                      onTap: () => _stepAyah(-1),
                    ),
                    const SizedBox(width: 22),
                    AppFocusableAction(
                      autofocus: isTv,
                      borderRadius: 999,
                      onTap: () {
                        HapticFeedback.mediumImpact();
                        if (_isRunning) {
                          _stopLoop();
                        } else {
                          unawaited(_startLoop());
                        }
                      },
                      child: AnimatedContainer(
                        key: const ValueKey('murojaah_play_btn'),
                        duration: const Duration(milliseconds: 200),
                        width: isTv ? 82 : (isWide ? 76 : 72),
                        height: isTv ? 82 : (isWide ? 76 : 72),
                        decoration: BoxDecoration(
                          color: _isRunning ? const Color(0xFFEF4444) : emerald,
                          shape: BoxShape.circle,
                          boxShadow: [
                            BoxShadow(
                              color: (_isRunning
                                      ? const Color(0xFFEF4444)
                                      : emerald)
                                  .withValues(alpha: 0.36),
                              blurRadius: 16,
                              offset: const Offset(0, 5),
                            ),
                          ],
                        ),
                        child: Icon(
                          _isRunning
                              ? Icons.stop_rounded
                              : Icons.play_arrow_rounded,
                          color: Colors.white,
                          size: isTv ? 44 : 38,
                        ),
                      ),
                    ),
                    const SizedBox(width: 22),
                    _buildSkipCircleButton(
                      key: const ValueKey('murojaah_next_btn'),
                      icon: Icons.skip_next_rounded,
                      tooltip: isId ? 'Ayat Berikutnya' : 'Next Ayah',
                      enabled: _ayah < maxAyah,
                      color: deepTeal,
                      onTap: () => _stepAyah(1),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildPausePill({
    required int seconds,
    required bool selected,
    required bool isDark,
    required Color inkPrimary,
    required Color inkSecondary,
  }) {
    const Color activeGreen = Color(0xFF10B981);
    final Color bg = selected
        ? activeGreen
        : (isDark ? const Color(0xFF15252E) : Colors.white);
    final Color border = selected
        ? activeGreen
        : (isDark
            ? Colors.white.withValues(alpha: 0.16)
            : const Color(0xFFCBD5E1));
    final Color fg = selected ? Colors.white : inkPrimary;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        key: ValueKey('murojaah_pause_${seconds}s'),
        borderRadius: BorderRadius.circular(11),
        onTap: () {
          HapticFeedback.selectionClick();
          setState(() => _pauseSeconds = seconds);
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          height: 34,
          padding: EdgeInsets.symmetric(horizontal: selected ? 9.5 : 8.5),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: border, width: selected ? 1.2 : 1.0),
            boxShadow: selected
                ? [
                    BoxShadow(
                      color: activeGreen.withValues(alpha: 0.28),
                      blurRadius: 8,
                      offset: const Offset(0, 2),
                    ),
                  ]
                : null,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (selected) ...[
                const Icon(Icons.check_rounded, size: 13.5, color: Colors.white),
                const SizedBox(width: 3),
              ],
              Icon(
                Icons.timer_outlined,
                size: 13.5,
                color: selected ? Colors.white : inkSecondary,
              ),
              const SizedBox(width: 3.5),
              Text(
                '${seconds}s',
                style: TextStyle(
                  fontFamily: 'cairo',
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                  color: fg,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildRepeatPill({
    required bool isId,
    required bool isDark,
    required Color inkPrimary,
  }) {
    const Color activeTeal = Color(0xFF0F766E);
    final Color bg = _repeatAyah
        ? activeTeal
        : (isDark ? const Color(0xFF15252E) : Colors.white);
    final Color border = _repeatAyah
        ? activeTeal
        : (isDark
            ? Colors.white.withValues(alpha: 0.16)
            : const Color(0xFFCBD5E1));
    final Color fg = _repeatAyah ? Colors.white : inkPrimary;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        key: const ValueKey('murojaah_repeat_btn'),
        borderRadius: BorderRadius.circular(10),
        onTap: () {
          HapticFeedback.selectionClick();
          setState(() => _repeatAyah = !_repeatAyah);
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          height: 34,
          padding: const EdgeInsets.symmetric(horizontal: 9.5),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: border, width: _repeatAyah ? 1.2 : 1.0),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                _repeatAyah ? Icons.repeat_one_rounded : Icons.repeat_rounded,
                size: 14.5,
                color: fg,
              ),
              const SizedBox(width: 4),
              Text(
                isId ? 'Ulangi' : 'Repeat',
                style: TextStyle(
                  fontFamily: 'cairo',
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                  color: fg,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTempoPill({
    required Key key,
    required bool selected,
    required bool isDark,
    required Color accent,
    required Color borderColor,
    required Color tintLight,
    required String label,
    required Widget leadingIcon,
    required VoidCallback onTap,
  }) {
    final Color bg = selected
        ? accent
        : (isDark ? accent.withValues(alpha: 0.14) : tintLight);
    final Color border =
        selected ? accent : (isDark ? accent.withValues(alpha: 0.50) : borderColor);
    final Color fg = selected ? Colors.white : (isDark ? borderColor : accent);

    return Material(
      color: Colors.transparent,
      child: InkWell(
        key: key,
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          height: 34,
          padding: const EdgeInsets.symmetric(horizontal: 9.5),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: border, width: 1.2),
            boxShadow: selected
                ? [
                    BoxShadow(
                      color: accent.withValues(alpha: 0.28),
                      blurRadius: 8,
                      offset: const Offset(0, 2),
                    ),
                  ]
                : null,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (selected) ...[
                const Icon(Icons.check_rounded, size: 13.5, color: Colors.white),
                const SizedBox(width: 3.5),
              ],
              leadingIcon,
              const SizedBox(width: 4),
              Text(
                label,
                style: TextStyle(
                  fontFamily: 'cairo',
                  fontSize: 11.8,
                  fontWeight: FontWeight.w800,
                  color: fg,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSkipCircleButton({
    required Key key,
    required IconData icon,
    required String tooltip,
    required bool enabled,
    required Color color,
    required VoidCallback onTap,
  }) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: enabled ? color : color.withValues(alpha: 0.28),
        shape: const CircleBorder(),
        elevation: enabled ? 2 : 0,
        shadowColor: color.withValues(alpha: 0.32),
        child: InkWell(
          key: key,
          customBorder: const CircleBorder(),
          onTap: enabled ? onTap : null,
          child: SizedBox(
            width: 52,
            height: 52,
            child: Icon(
              icon,
              size: 26,
              color: enabled ? Colors.white : Colors.white.withValues(alpha: 0.6),
            ),
          ),
        ),
      ),
    );
  }
}

/// Crisp custom headphones + audio waveform icon matching the Audio-Only header badge.
class _HeadphonesWavePainter extends CustomPainter {
  final Color color;
  const _HeadphonesWavePainter({required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final w = size.width;
    final h = size.height;

    // Headband arc
    final arcRect = Rect.fromLTWH(w * 0.14, h * 0.14, w * 0.72, h * 0.68);
    canvas.drawArc(arcRect, 3.14159, 3.14159, false, stroke);

    // Left & right earcups
    final leftCup = RRect.fromRectAndRadius(
      Rect.fromLTWH(w * 0.10, h * 0.48, w * 0.16, h * 0.34),
      const Radius.circular(3.5),
    );
    final rightCup = RRect.fromRectAndRadius(
      Rect.fromLTWH(w * 0.74, h * 0.48, w * 0.16, h * 0.34),
      const Radius.circular(3.5),
    );
    canvas.drawRRect(leftCup, stroke);
    canvas.drawRRect(rightCup, stroke);

    // 3 miniature soundwave bars centered between earcups
    final barPaint = Paint()
      ..color = color
      ..strokeWidth = 1.9
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(
      Offset(w * 0.40, h * 0.58),
      Offset(w * 0.40, h * 0.72),
      barPaint,
    );
    canvas.drawLine(
      Offset(w * 0.50, h * 0.50),
      Offset(w * 0.50, h * 0.78),
      barPaint,
    );
    canvas.drawLine(
      Offset(w * 0.60, h * 0.58),
      Offset(w * 0.60, h * 0.72),
      barPaint,
    );
  }

  @override
  bool shouldRepaint(covariant _HeadphonesWavePainter oldDelegate) =>
      oldDelegate.color != color;
}

/// Crisp miniature vector turtle icon for the `0.8× Tahqiq` tempo pill.
class _TurtleIconPainter extends CustomPainter {
  final Color color;
  const _TurtleIconPainter({required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.45
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final w = size.width;
    final h = size.height;

    // Domed shell
    final shell = Path()
      ..moveTo(w * 0.14, h * 0.70)
      ..quadraticBezierTo(w * 0.42, h * 0.10, w * 0.70, h * 0.70)
      ..close();
    canvas.drawPath(shell, stroke);

    // Head extending right
    canvas.drawCircle(Offset(w * 0.84, h * 0.56), w * 0.11, stroke);

    // Legs
    canvas.drawLine(
      Offset(w * 0.25, h * 0.72),
      Offset(w * 0.22, h * 0.90),
      stroke,
    );
    canvas.drawLine(
      Offset(w * 0.60, h * 0.72),
      Offset(w * 0.63, h * 0.90),
      stroke,
    );
  }

  @override
  bool shouldRepaint(covariant _TurtleIconPainter oldDelegate) =>
      oldDelegate.color != color;
}
