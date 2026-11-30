import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/app_state.dart';
import '../core/highlighting_controller.dart';
import '../core/platform_utils.dart';

/// Landscape Prayer / Sholat Mode for Imam Sholat.
///
/// Displays one ayah at a time with word-by-word backlight tracking,
/// dynamic font scaling + auto-scroll for long ayahs, OLED anti-glare dark mode,
/// and automatic transition to the next ayah driven by the existing AI pipeline.
class PrayerModeView extends StatefulWidget {
  final HighlightingController controller;
  final bool isRecording;
  final VoidCallback onToggleRecord;
  final VoidCallback onSelectSurahTap;
  final VoidCallback onExit;

  const PrayerModeView({
    super.key,
    required this.controller,
    required this.isRecording,
    required this.onToggleRecord,
    required this.onSelectSurahTap,
    required this.onExit,
  });

  @override
  State<PrayerModeView> createState() => _PrayerModeViewState();
}

class _PrayerModeViewState extends State<PrayerModeView>
    with SingleTickerProviderStateMixin {
  final ScrollController _scrollController = ScrollController();
  late final AnimationController _waveController;
  Timer? _recTimer;
  int _recSeconds = 0;

  // Local dark/light toggle (defaults to true = OLED black for anti-glare)
  bool _localDark = true;
  // Subtle / dimmed controls mode during recitation
  bool _subtleControls = false;

  // Locked surah/ayah when Auto Next is OFF
  int _lockedSurah = 1;
  int _lockedAyah = 1;
  int _lastWordScrollKey = -1;

  @override
  void initState() {
    super.initState();
    _lockedSurah = widget.controller.targetSurah > 0
        ? widget.controller.targetSurah
        : AppState.instance.lastSurah;
    _lockedAyah =
        widget.controller.activeAyah.value ?? AppState.instance.lastAyah;

    _waveController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    );
    if (widget.isRecording) {
      _waveController.repeat();
      _startRecTimer();
    }

    if (!PlatformCapabilities.isWeb && !PlatformCapabilities.isDesktop) {
      SystemChrome.setPreferredOrientations([
        DeviceOrientation.landscapeLeft,
        DeviceOrientation.landscapeRight,
      ]);
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    }

    widget.controller.addListener(_onControllerChanged);
    widget.controller.activeAyah.addListener(_onControllerChanged);
  }

  @override
  void didUpdateWidget(PrayerModeView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isRecording && !oldWidget.isRecording) {
      _recSeconds = 0;
      _waveController.repeat();
      _startRecTimer();
    } else if (!widget.isRecording && oldWidget.isRecording) {
      _waveController.stop();
      _recTimer?.cancel();
      _recTimer = null;
      if (_subtleControls) {
        setState(() => _subtleControls = false);
      }
    }
  }

  void _startRecTimer() {
    _recTimer?.cancel();
    _recTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted && widget.isRecording) {
        setState(() => _recSeconds++);
      }
    });
  }

  void _onControllerChanged() {
    if (!mounted) return;
    if (AppState.instance.prayerAutoNext) {
      final int s = widget.controller.targetSurah > 0
          ? widget.controller.targetSurah
          : AppState.instance.lastSurah;
      final int a =
          widget.controller.activeAyah.value ?? AppState.instance.lastAyah;
      _lockedSurah = s;
      _lockedAyah = a;
    }
    setState(() {});
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onControllerChanged);
    widget.controller.activeAyah.removeListener(_onControllerChanged);
    _recTimer?.cancel();
    _waveController.dispose();
    _scrollController.dispose();
    if (!PlatformCapabilities.isWeb && !PlatformCapabilities.isDesktop) {
      SystemChrome.setPreferredOrientations([]);
    }
    super.dispose();
  }

  (int surah, int ayah) _currentTarget() {
    final app = AppState.instance;
    if (app.prayerAutoNext) {
      final int s = widget.controller.targetSurah > 0
          ? widget.controller.targetSurah
          : app.lastSurah;
      final int a = widget.controller.activeAyah.value ?? app.lastAyah;
      return (s, a);
    }
    return (_lockedSurah, _lockedAyah);
  }

  void _stepAyah(int delta) {
    final (s, a) = _currentTarget();
    final int maxAyahs = QuranMetadata.getAyahCount(s);
    int nextS = s;
    int nextA = a + delta;
    if (nextA < 1) {
      if (s > 1) {
        nextS = s - 1;
        nextA = QuranMetadata.getAyahCount(nextS);
      } else {
        nextA = 1;
      }
    } else if (nextA > maxAyahs) {
      if (s < 114) {
        nextS = s + 1;
        nextA = 1;
      } else {
        nextA = maxAyahs;
      }
    }
    _lockedSurah = nextS;
    _lockedAyah = nextA;
    _lastWordScrollKey = -1;
    widget.controller.setManualAyah(nextS, nextA);
    if (_scrollController.hasClients) {
      _scrollController.jumpTo(0);
    }
    setState(() {});
  }

  int _findActiveWordIndex(int surah, int ayah, int wordCount) {
    if (widget.controller.isAudioActive) {
      return widget.controller.audioWordIndex ?? 0;
    }
    for (int i = 0; i < wordCount; i++) {
      if (!widget.controller.isWordRead(ayah, i, surah: surah)) {
        return i;
      }
    }
    return wordCount > 0 ? wordCount - 1 : 0;
  }

  String _formatTimer(int seconds) {
    final m = (seconds ~/ 60).toString().padLeft(2, '0');
    final s = (seconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  double _computeDynamicFontSize(int wordCount, int charCount, double height) {
    final double base = (height * 0.14).clamp(36.0, 58.0);
    if (wordCount <= 6 && charCount <= 45) return base;
    if (wordCount <= 14 && charCount <= 110) return (base * 0.80).clamp(30.0, 46.0);
    if (wordCount <= 28 && charCount <= 220) return (base * 0.65).clamp(26.0, 36.0);
    return (base * 0.54).clamp(22.0, 30.0);
  }

  @override
  Widget build(BuildContext context) {
    final app = AppState.instance;
    final (surah, ayah) = _currentTarget();
    final verse = widget.controller.repository.getVerse(surah, ayah);
    final words = verse?.uthmaniWords ?? const <String>[];
    final String surahAr = verse?.surahName ?? 'سورة';
    final String surahEn = verse?.surahNameEn ?? 'Surah $surah';
    final int activeWordIdx = _findActiveWordIndex(surah, ayah, words.length);

    final Color bg = _localDark ? const Color(0xFF000000) : const Color(0xFFFDFBF7);
    final Color primaryText =
        _localDark ? const Color(0xFFF3EFE6) : const Color(0xFF1A1F24);
    final Color readText =
        _localDark ? const Color(0xFF6EE7B7) : const Color(0xFF059669);
    final Color unreadText = _localDark
        ? const Color(0xFFF3EFE6).withValues(alpha: 0.72)
        : const Color(0xFF1A1F24).withValues(alpha: 0.72);
    final Color activeBacklight = _localDark
        ? const Color(0xFFF59E0B).withValues(alpha: 0.22)
        : const Color(0xFF10B981).withValues(alpha: 0.16);
    final Color activeWordColor =
        _localDark ? const Color(0xFFFDE68A) : const Color(0xFF047857);
    final Color mutedText =
        _localDark ? Colors.white54 : Colors.black54;
    final Color pillBg =
        _localDark ? const Color(0xFF111417) : const Color(0xFFEFECE6);
    final Color pillBorder =
        _localDark ? Colors.white12 : Colors.black12;

    // Gentle auto-scroll for long ayahs when active word advances
    final int scrollKey = surah * 100000 + ayah * 1000 + activeWordIdx;
    if (scrollKey != _lastWordScrollKey && words.length > 16) {
      _lastWordScrollKey = scrollKey;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scrollController.hasClients &&
            _scrollController.position.maxScrollExtent > 0) {
          final double progress =
              (activeWordIdx / (words.length - 1).clamp(1, 999))
                  .clamp(0.0, 1.0);
          final double targetOffset =
              progress * _scrollController.position.maxScrollExtent;
          _scrollController.animateTo(
            targetOffset,
            duration: const Duration(milliseconds: 350),
            curve: Curves.easeOutCubic,
          );
        }
      });
    }

    return Scaffold(
      backgroundColor: bg,
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final int charCount =
                words.fold<int>(0, (sum, w) => sum + w.length);
            final double fontSize = _computeDynamicFontSize(
                words.length, charCount, constraints.maxHeight);

            return Column(
              children: [
                // ── Top Bar ────────────────────────────────────────────────
                AnimatedOpacity(
                  duration: const Duration(milliseconds: 250),
                  opacity: _subtleControls ? 0.35 : 1.0,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 16, vertical: 8),
                    child: Row(
                      children: [
                        // Left: Sholat Mode Pill (Exit / Menu)
                        _TopPill(
                          onTap: () => _showModeMenu(context),
                          bg: const Color(0xFF064E3B).withValues(alpha: 0.45),
                          border: const Color(0xFF10B981).withValues(alpha: 0.45),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.mosque_rounded,
                                  size: 16, color: Color(0xFF10B981)),
                              const SizedBox(width: 6),
                              Text(
                                app.isIndonesian
                                    ? 'Sholat Mode'
                                    : 'Prayer Mode',
                                style: TextStyle(
                                  color: _localDark
                                      ? Colors.white
                                      : const Color(0xFF065F46),
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(width: 4),
                              Icon(Icons.keyboard_arrow_down_rounded,
                                  size: 16,
                                  color: _localDark
                                      ? Colors.white70
                                      : const Color(0xFF065F46)),
                            ],
                          ),
                        ),
                        const Spacer(),
                        // Center: Ornament + Surah Arabic Title
                        GestureDetector(
                          onTap: widget.onSelectSurahTap,
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Container(
                                    width: 44,
                                    height: 1,
                                    color: const Color(0xFFD4AF37)
                                        .withValues(alpha: 0.5),
                                  ),
                                  const Padding(
                                    padding:
                                        EdgeInsets.symmetric(horizontal: 8),
                                    child: Icon(Icons.auto_awesome,
                                        size: 14, color: Color(0xFFD4AF37)),
                                  ),
                                  Container(
                                    width: 44,
                                    height: 1,
                                    color: const Color(0xFFD4AF37)
                                        .withValues(alpha: 0.5),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 2),
                              Text(
                                'سورة $surahAr',
                                textDirection: TextDirection.rtl,
                                style: TextStyle(
                                  fontFamily: QuranTypography.quranWordsFont,
                                  fontSize: 18,
                                  color: primaryText,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const Spacer(),
                        // Right: Dark Mode & Auto Next pills
                        _TopPill(
                          onTap: () =>
                              setState(() => _localDark = !_localDark),
                          bg: pillBg,
                          border: pillBorder,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                _localDark
                                    ? Icons.dark_mode_rounded
                                    : Icons.light_mode_rounded,
                                size: 15,
                                color: _localDark
                                    ? Colors.white
                                    : Colors.amber.shade800,
                              ),
                              const SizedBox(width: 5),
                              Text(
                                _localDark ? 'Dark Mode' : 'Light Mode',
                                style: TextStyle(
                                  color: primaryText,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        ValueListenableBuilder<bool>(
                          valueListenable: app.prayerAutoNextNotifier,
                          builder: (context, autoNext, _) {
                            return _TopPill(
                              onTap: () => app.setPrayerAutoNext(!autoNext),
                              bg: autoNext
                                  ? const Color(0xFF064E3B)
                                      .withValues(alpha: 0.45)
                                  : pillBg,
                              border: autoNext
                                  ? const Color(0xFF10B981)
                                      .withValues(alpha: 0.5)
                                  : pillBorder,
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.play_arrow_rounded,
                                    size: 16,
                                    color: autoNext
                                        ? const Color(0xFF10B981)
                                        : mutedText,
                                  ),
                                  const SizedBox(width: 4),
                                  Text(
                                    'Auto Next',
                                    style: TextStyle(
                                      color: autoNext
                                          ? const Color(0xFF34D399)
                                          : mutedText,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
                      ],
                    ),
                  ),
                ),

                // ── Center Ayah Display with Word-by-Word Backlight ─────────
                Expanded(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () {
                      if (widget.isRecording) {
                        setState(() => _subtleControls = !_subtleControls);
                      }
                    },
                    child: Center(
                      child: AnimatedSwitcher(
                        duration: const Duration(milliseconds: 280),
                        switchInCurve: Curves.easeOutCubic,
                        switchOutCurve: Curves.easeInCubic,
                        child: SingleChildScrollView(
                          key: ValueKey('prayer_${surah}_$ayah'),
                          controller: _scrollController,
                          padding: const EdgeInsets.symmetric(
                              horizontal: 32, vertical: 8),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Directionality(
                                textDirection: TextDirection.rtl,
                                child: Text.rich(
                                  TextSpan(
                                    children: [
                                      for (int i = 0; i < words.length; i++) ...[
                                        if (i > 0)
                                          TextSpan(
                                            text: ' ',
                                            style: TextStyle(
                                              fontFamily: QuranTypography
                                                  .quranWordsFont,
                                              fontSize: fontSize,
                                            ),
                                          ),
                                        WidgetSpan(
                                          alignment:
                                              PlaceholderAlignment.baseline,
                                          baseline: TextBaseline.alphabetic,
                                          child: AnimatedContainer(
                                            duration: const Duration(
                                                milliseconds: 180),
                                            padding: const EdgeInsets.symmetric(
                                                horizontal: 5, vertical: 2),
                                            decoration: BoxDecoration(
                                              color: (widget.isRecording &&
                                                      i == activeWordIdx)
                                                  ? activeBacklight
                                                  : Colors.transparent,
                                              borderRadius:
                                                  BorderRadius.circular(10),
                                            ),
                                            child: Text(
                                              words[i],
                                              style: TextStyle(
                                                fontFamily: QuranTypography
                                                    .quranWordsFont,
                                                fontSize: fontSize,
                                                height: 1.75,
                                                color: widget.controller
                                                        .isWordYellow(
                                                            ayah, i,
                                                            surah: surah)
                                                    ? const Color(0xFFFBBF24)
                                                    : (widget.controller
                                                            .isWordRead(
                                                                ayah, i,
                                                                surah: surah)
                                                        ? readText
                                                        : (widget.isRecording &&
                                                                i ==
                                                                    activeWordIdx
                                                            ? activeWordColor
                                                            : unreadText)),
                                              ),
                                            ),
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                  textAlign: TextAlign.center,
                                ),
                              ),
                              const SizedBox(height: 10),
                              GestureDetector(
                                onTap: widget.onSelectSurahTap,
                                child: Text(
                                  '$surahEn  •  Ayat $ayah',
                                  style: TextStyle(
                                    color: mutedText,
                                    fontSize: 14,
                                    fontWeight: FontWeight.w500,
                                    letterSpacing: 0.3,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),

                // ── Bottom Control Bar (Prev • Timer • Mic • Wave • Next) ──
                AnimatedOpacity(
                  duration: const Duration(milliseconds: 280),
                  opacity: _subtleControls ? 0.28 : 1.0,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
                    child: Row(
                      children: [
                        _NavButton(
                          icon: Icons.fast_rewind_rounded,
                          label: 'Prev',
                          bg: pillBg,
                          border: pillBorder,
                          fg: primaryText,
                          onTap: () => _stepAyah(-1),
                        ),
                        const Spacer(),
                        // Subtle Timer
                        Text(
                          _formatTimer(_recSeconds),
                          style: TextStyle(
                            color: mutedText,
                            fontSize: 18,
                            fontWeight: FontWeight.w500,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                        const SizedBox(width: 20),
                        // Central Mic Button
                        GestureDetector(
                          onTap: widget.onToggleRecord,
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 220),
                            width: 62,
                            height: 62,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: widget.isRecording
                                  ? const Color(0xFFD4AF37)
                                      .withValues(alpha: 0.18)
                                  : pillBg,
                              border: Border.all(
                                color: widget.isRecording
                                    ? const Color(0xFFF59E0B)
                                    : const Color(0xFFD4AF37)
                                        .withValues(alpha: 0.75),
                                width: 2.2,
                              ),
                              boxShadow: widget.isRecording
                                  ? [
                                      BoxShadow(
                                        color: const Color(0xFFF59E0B)
                                            .withValues(alpha: 0.30),
                                        blurRadius: 16,
                                        spreadRadius: 1,
                                      ),
                                    ]
                                  : null,
                            ),
                            child: Icon(
                              widget.isRecording
                                  ? Icons.mic_rounded
                                  : Icons.mic_none_rounded,
                              size: 28,
                              color: widget.isRecording
                                  ? const Color(0xFFFBBF24)
                                  : primaryText,
                            ),
                          ),
                        ),
                        const SizedBox(width: 20),
                        // Subtle Waveform
                        AnimatedBuilder(
                          animation: _waveController,
                          builder: (context, _) {
                            return Row(
                              mainAxisSize: MainAxisSize.min,
                              children: List.generate(12, (idx) {
                                final double phase =
                                    (_waveController.value * 2 * math.pi) +
                                        (idx * 0.55);
                                final double h = widget.isRecording
                                    ? 8.0 + (math.sin(phase).abs() * 18.0)
                                    : (idx < 7 ? 10.0 - idx * 0.8 : 4.0);
                                return Container(
                                  width: 3.5,
                                  height: h,
                                  margin:
                                      const EdgeInsets.symmetric(horizontal: 2),
                                  decoration: BoxDecoration(
                                    color: widget.isRecording
                                        ? const Color(0xFFF59E0B)
                                            .withValues(alpha: 0.65)
                                        : (idx < 7
                                            ? const Color(0xFFD4AF37)
                                                .withValues(alpha: 0.5)
                                            : mutedText.withValues(alpha: 0.3)),
                                    borderRadius: BorderRadius.circular(3),
                                  ),
                                );
                              }),
                            );
                          },
                        ),
                        const Spacer(),
                        _NavButton(
                          icon: Icons.fast_forward_rounded,
                          label: 'Next',
                          bg: pillBg,
                          border: pillBorder,
                          fg: primaryText,
                          onTap: () => _stepAyah(1),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  void _showModeMenu(BuildContext context) {
    final app = AppState.instance;
    showModalBottomSheet<void>(
      context: context,
      backgroundColor:
          _localDark ? const Color(0xFF14181D) : Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 16),
          child: Wrap(
            children: [
              ListTile(
                leading: const Icon(Icons.menu_book_rounded,
                    color: Color(0xFF10B981)),
                title: Text(
                  app.isIndonesian ? 'Pilih Surah / Ayat' : 'Select Surah / Ayah',
                  style: TextStyle(
                      color: _localDark ? Colors.white : Colors.black87,
                      fontWeight: FontWeight.w600),
                ),
                onTap: () {
                  Navigator.pop(ctx);
                  widget.onSelectSurahTap();
                },
              ),
              ListTile(
                leading: const Icon(Icons.exit_to_app_rounded,
                    color: Color(0xFFEF4444)),
                title: Text(
                  app.isIndonesian
                      ? 'Keluar dari Sholat Mode'
                      : 'Exit Prayer Mode',
                  style: TextStyle(
                      color: _localDark ? Colors.white : Colors.black87,
                      fontWeight: FontWeight.w600),
                ),
                onTap: () {
                  Navigator.pop(ctx);
                  widget.onExit();
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TopPill extends StatelessWidget {
  final Widget child;
  final Color bg;
  final Color border;
  final VoidCallback onTap;

  const _TopPill({
    required this.child,
    required this.bg,
    required this.border,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: border),
        ),
        child: child,
      ),
    );
  }
}

class _NavButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color bg;
  final Color border;
  final Color fg;
  final VoidCallback onTap;

  const _NavButton({
    required this.icon,
    required this.label,
    required this.bg,
    required this.border,
    required this.fg,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 68,
        height: 58,
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: border),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, color: fg, size: 22),
            const SizedBox(height: 2),
            Text(
              label,
              style: TextStyle(
                color: fg.withValues(alpha: 0.85),
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

