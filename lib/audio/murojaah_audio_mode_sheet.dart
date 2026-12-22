import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../core/app_state.dart';
import '../core/highlighting_controller.dart';
import '../core/platform_utils.dart';
import 'camcorder_sound_helper.dart';
import '../ui/widgets/dialogs/dialog_base.dart';
import 'quran_audio_service.dart';

/// Hands-free Audio-Only Muroja'ah sheet.
/// Plays an ayah via Al-Husary, pauses for a configurable recitation window
/// with a gentle chime, then auto-advances (or repeats) without touching
/// the Sherpa-ONNX AI detection pipeline.
class MurojaahAudioModeSheet extends StatefulWidget {
  const MurojaahAudioModeSheet({super.key});

  static Future<void> show(BuildContext context) {
    return showAdaptiveModalSheet<void>(
      context: context,
      clipRadius: 26,
      builder: (_) => const MurojaahAudioModeSheet(),
    ).then((_) {
      unawaited(QuranAudioService.instance.stop());
    });
  }

  @override
  State<MurojaahAudioModeSheet> createState() =>
      _MurojaahAudioModeSheetState();
}

class _MurojaahAudioModeSheetState extends State<MurojaahAudioModeSheet> {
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
  }

  @override
  void dispose() {
    _runGeneration++;
    _countdownTimer?.cancel();
    unawaited(QuranAudioService.instance.stop());
    super.dispose();
  }

  Future<void> _startLoop() async {
    final int gen = ++_runGeneration;
    setState(() {
      _isRunning = true;
      _isReciteWindow = false;
    });

    while (mounted && _isRunning && gen == _runGeneration) {
      const ladderRates = [0.8, 1.0, 1.25];
      final activeSpeed = _speedLadder ? ladderRates[_ladderStep % 3] : _speed;
      await QuranAudioService.instance.setPlaybackSpeed(activeSpeed);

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
    final c = app.colors;
    final isDark = app.isDarkMode;
    final layout = app.layoutMetrics(context);
    final bool isWide = layout.isWide;
    final bool isTv = layout.isTv;
    final surahName = QuranMetadata.getSurahNameArabic(_surah);
    final maxAyah = QuranMetadata.getAyahCount(_surah);

    return Align(
      alignment: Alignment.bottomCenter,
      heightFactor: 1.0,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: layout.sheetMaxWidth),
        child: Container(
      padding: EdgeInsets.fromLTRB(
        isWide ? 26 : 20,
        isWide ? 16 : 12,
        isWide ? 26 : 20,
        isWide ? 28 : 24,
      ),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: DialogTokens.modalBorderRadius(context, 26),
        border: Border.all(color: c.border.withValues(alpha: 0.5)),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: c.textSecondary.withValues(alpha: 0.3),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: const Color(0xFF10B981)
                        .withValues(alpha: isDark ? 0.2 : 0.12),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(
                    Icons.headphones_rounded,
                    color: Color(0xFF10B981),
                    size: 22,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        "Audio-Only Muroja'ah (Hands-Free)",
                        style: TextStyle(
                          fontFamily: 'cairo',
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          color: c.text,
                        ),
                      ),
                      Text(
                        'Putar ayat → jeda giliran Anda → lanjut otomatis',
                        style: TextStyle(
                          fontFamily: 'cairo',
                          fontSize: 11.5,
                          color: c.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),

            // Current Surah & Ayah card
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              decoration: BoxDecoration(
                color: c.bg,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: _isReciteWindow
                      ? const Color(0xFFF59E0B)
                      : c.border.withValues(alpha: 0.5),
                  width: _isReciteWindow ? 1.6 : 1.0,
                ),
              ),
              child: Column(
                children: [
                  Text(
                    '$surahName • Ayat $_ayah / $maxAyah',
                    style: TextStyle(
                      fontFamily: 'cairo',
                      fontSize: 15.5,
                      fontWeight: FontWeight.w800,
                      color: c.text,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    !_isRunning
                        ? 'Siap diputar untuk muroja\'ah tanpa lihat layar'
                        : (_isReciteWindow
                            ? 'Giliran Anda mengulang... ($_remainingPause dtk)'
                            : 'Mendengarkan Qari Al-Husary...'),
                    style: TextStyle(
                      fontFamily: 'cairo',
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: _isReciteWindow
                          ? const Color(0xFFF59E0B)
                          : const Color(0xFF10B981),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),

            // Pause duration & repeat controls
            Row(
              children: [
                Text(
                  'Jeda Baca:',
                  style: TextStyle(
                    fontFamily: 'cairo',
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: c.textSecondary,
                  ),
                ),
                const SizedBox(width: 8),
                for (final sec in [5, 8, 12, 18])
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(
                      label: Text(
                        '${sec}s',
                        style: const TextStyle(
                          fontFamily: 'cairo',
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      selected: _pauseSeconds == sec,
                      onSelected: (_) => setState(() => _pauseSeconds = sec),
                      selectedColor: const Color(0xFF10B981).withValues(alpha: 0.2),
                    ),
                  ),
                const Spacer(),
                FilterChip(
                  label: const Text(
                    'Ulangi',
                    style: TextStyle(
                      fontFamily: 'cairo',
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  selected: _repeatAyah,
                  onSelected: (v) => setState(() => _repeatAyah = v),
                  selectedColor: const Color(0xFF10B981).withValues(alpha: 0.2),
                ),
              ],
            ),
            const SizedBox(height: 10),

            // Hadr Speed Ladder (Tahqiq 0.8x -> Tadwir 1.0x -> Hadr 1.25x)
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  Text(
                    'Tempo:',
                    style: TextStyle(
                      fontFamily: 'cairo',
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: c.textSecondary,
                    ),
                  ),
                  const SizedBox(width: 8),
                  for (final opt in const [
                    (0.8, '0.8× Tahqiq'),
                    (1.0, '1.0× Tadwir'),
                    (1.25, '1.25× Hadr'),
                  ])
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: ChoiceChip(
                        label: Text(
                          opt.$2,
                          style: const TextStyle(
                            fontFamily: 'cairo',
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        selected: !_speedLadder && (_speed - opt.$1).abs() < 0.05,
                        onSelected: (_) {
                          setState(() {
                            _speedLadder = false;
                            _speed = opt.$1;
                          });
                          unawaited(
                              QuranAudioService.instance.setPlaybackSpeed(opt.$1));
                        },
                        selectedColor:
                            const Color(0xFF38BDF8).withValues(alpha: 0.22),
                      ),
                    ),
                  FilterChip(
                    label: const Text(
                      'Tangga 0.8→1.25×',
                      style: TextStyle(
                        fontFamily: 'cairo',
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    selected: _speedLadder,
                    onSelected: (v) => setState(() {
                      _speedLadder = v;
                      _ladderStep = 0;
                    }),
                    selectedColor:
                        const Color(0xFFF59E0B).withValues(alpha: 0.24),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),

            // Big Hands-Free Transport Controls
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                IconButton.filledTonal(
                  iconSize: 28,
                  onPressed: _ayah > 1
                      ? () {
                          HapticFeedback.selectionClick();
                          setState(() => _ayah--);
                        }
                      : null,
                  icon: const Icon(Icons.skip_previous_rounded),
                ),
                const SizedBox(width: 18),
                AppFocusableAction(
                  autofocus: isTv,
                  borderRadius: 999,
                  onTap: () {
                    HapticFeedback.mediumImpact();
                    if (_isRunning) {
                      _stopLoop();
                    } else {
                      _startLoop();
                    }
                  },
                  child: Container(
                    width: isTv ? 80 : (isWide ? 74 : 68),
                    height: isTv ? 80 : (isWide ? 74 : 68),
                    decoration: BoxDecoration(
                      color: _isRunning
                          ? const Color(0xFFEF4444)
                          : const Color(0xFF10B981),
                      shape: BoxShape.circle,
                      boxShadow: [
                        BoxShadow(
                          color: (_isRunning
                                  ? const Color(0xFFEF4444)
                                  : const Color(0xFF10B981))
                              .withValues(alpha: 0.35),
                          blurRadius: 14,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: Icon(
                      _isRunning
                          ? Icons.stop_rounded
                          : Icons.play_arrow_rounded,
                      color: Colors.white,
                      size: isTv ? 42 : 36,
                    ),
                  ),
                ),
                const SizedBox(width: 18),
                IconButton.filledTonal(
                  iconSize: 28,
                  onPressed: _ayah < maxAyah
                      ? () {
                          HapticFeedback.selectionClick();
                          setState(() => _ayah++);
                        }
                      : null,
                  icon: const Icon(Icons.skip_next_rounded),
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
}
