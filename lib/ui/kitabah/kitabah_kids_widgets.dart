import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'kitabah_storage_service.dart';

/// Soft pastel mint gradient used as the playful Kitabah Kids Mode backdrop.
class KitabahKidsTheme {
  KitabahKidsTheme._();

  static const Color bgTop = Color(0xFFECF8F6);
  static const Color bgMid = Color(0xFFE3F4F0);
  static const Color bgBottom = Color(0xFFEDF8F5);
  static const Color emerald = Color(0xFF10B981);
  static const Color teal = Color(0xFF14B8A6);
  static const Color gold = Color(0xFFF59E0B);
  static const Color goldBright = Color(0xFFFBBF24);
  static const Color inkDark = Color(0xFF1E293B);
  static const Color inkMuted = Color(0xFF475569);
  static const Color parchmentTop = Color(0xFFFDF7E3);
  static const Color parchmentBottom = Color(0xFFF9EDD0);
  static const Color parchmentBorder = Color(0xFFD8BC8C);

  static const List<(String idName, String enName, Color color)> kidColors = [
    ('Zamrud', 'Emerald', Color(0xFF059669)),
    ('Emas Khat', 'Royal Gold', Color(0xFFD97706)),
    ('Mawar Ceria', 'Berry Rose', Color(0xFFEC4067)),
    ('Samudra', 'Ocean Blue', Color(0xFF0284C7)),
    ('Ungu Bintang', 'Star Purple', Color(0xFF7C3AED)),
    ('Tinta Arang', 'Classic Ink', Color(0xFF1E293B)),
  ];

  static String formatCommaInt(int value) {
    final s = value.toString();
    final buf = StringBuffer();
    for (int i = 0; i < s.length; i++) {
      final fromRight = s.length - i;
      buf.write(s[i]);
      if (fromRight > 1 && fromRight % 3 == 1) buf.write(',');
    }
    return buf.toString();
  }
}

/// Row 1: Kids Mode Top Header (`←`, `Al-Fātihah 1:1 ⌄`, Crown Medal, Audio, Print, Coins, Play/Pause).
class KitabahKidsTopBar extends StatelessWidget {
  final String surahLabel;
  final int coins;
  final bool isPlaying;
  final bool isExporting;
  final bool isId;
  final VoidCallback onBack;
  final VoidCallback onPickSurah;
  final VoidCallback onTapCrown;
  final VoidCallback onTapAudio;
  final VoidCallback onTapPrint;
  final VoidCallback onTapPlayPause;

  const KitabahKidsTopBar({
    super.key,
    required this.surahLabel,
    required this.coins,
    required this.isPlaying,
    required this.isExporting,
    required this.isId,
    required this.onBack,
    required this.onPickSurah,
    required this.onTapCrown,
    required this.onTapAudio,
    required this.onTapPrint,
    required this.onTapPlayPause,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 6, 10, 4),
      child: Row(
        children: [
          IconButton(
            visualDensity: VisualDensity.compact,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
            onPressed: onBack,
            icon: const Icon(
              Icons.arrow_back_rounded,
              size: 21,
              color: KitabahKidsTheme.inkDark,
            ),
          ),
          const SizedBox(width: 2),
          Expanded(
            child: Align(
              alignment: Alignment.centerLeft,
              child: InkWell(
                borderRadius: BorderRadius.circular(999),
                onTap: onPickSurah,
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: const Color(0xFFDCE7E4)),
                    boxShadow: [
                      BoxShadow(
                        color: const Color(0xFF0F766E).withValues(alpha: 0.08),
                        blurRadius: 8,
                        offset: const Offset(0, 2),
                      ),
                    ],
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(
                        child: Text(
                          surahLabel,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: KitabahKidsTheme.inkDark,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      const SizedBox(width: 2),
                      const Icon(
                        Icons.keyboard_arrow_down_rounded,
                        size: 15,
                        color: KitabahKidsTheme.inkMuted,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 6),
          // Golden Crown Ribbon Medal (opens Kids Trophies & Mode Switcher)
          Tooltip(
            message: isId
                ? 'Piala & Ganti Mode Standar'
                : 'Trophies & Switch to Standard Mode',
            child: InkWell(
              borderRadius: BorderRadius.circular(999),
              onTap: onTapCrown,
              child: Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [Color(0xFFFDE047), Color(0xFFF59E0B)],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.white, width: 1.5),
                  boxShadow: [
                    BoxShadow(
                      color: const Color(0xFFF59E0B).withValues(alpha: 0.35),
                      blurRadius: 8,
                      offset: const Offset(0, 2),
                    ),
                  ],
                ),
                alignment: Alignment.center,
                child: const Icon(
                  Icons.workspace_premium_rounded,
                  size: 18,
                  color: Color(0xFF78350F),
                ),
              ),
            ),
          ),
          const SizedBox(width: 6),
          _circleHeaderBtn(
            tooltip: isId ? 'Putar Suara Qori' : 'Play Qori Audio',
            icon: Icons.volume_up_rounded,
            onTap: onTapAudio,
          ),
          const SizedBox(width: 5),
          _circleHeaderBtn(
            tooltip: isId ? 'Cetak A4 & Ekspor' : 'Print A4 & Export',
            icon: Icons.print_rounded,
            busy: isExporting,
            onTap: isExporting ? null : onTapPrint,
          ),
          const SizedBox(width: 5),
          // Gold Coins pill
          InkWell(
            borderRadius: BorderRadius.circular(999),
            onTap: onTapCrown,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
              decoration: BoxDecoration(
                color: const Color(0xFFFFFBEB),
                borderRadius: BorderRadius.circular(999),
                border: Border.all(color: const Color(0xFFFDE68A), width: 1.2),
                boxShadow: [
                  BoxShadow(
                    color: const Color(0xFFF59E0B).withValues(alpha: 0.14),
                    blurRadius: 6,
                    offset: const Offset(0, 2),
                  ),
                ],
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 17,
                    height: 17,
                    decoration: const BoxDecoration(
                      gradient: LinearGradient(
                        colors: [Color(0xFFFDE047), Color(0xFFD97706)],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                      shape: BoxShape.circle,
                    ),
                    alignment: Alignment.center,
                    child: const Icon(
                      Icons.star_rounded,
                      size: 11,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(width: 4),
                  Text(
                    '$coins',
                    style: const TextStyle(
                      color: Color(0xFF78350F),
                      fontSize: 12.5,
                      fontWeight: FontWeight.w900,
                      fontFeatures: [ui.FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 5),
          _circleHeaderBtn(
            tooltip: isPlaying
                ? (isId ? 'Jeda Animasi' : 'Pause Replay')
                : (isId ? 'Putar Animasi' : 'Play Replay'),
            icon: isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
            onTap: onTapPlayPause,
          ),
        ],
      ),
    );
  }

  Widget _circleHeaderBtn({
    required String tooltip,
    required IconData icon,
    bool busy = false,
    VoidCallback? onTap,
  }) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        borderRadius: BorderRadius.circular(999),
        onTap: onTap,
        child: Container(
          width: 32,
          height: 32,
          decoration: BoxDecoration(
            color: Colors.white,
            shape: BoxShape.circle,
            border: Border.all(color: const Color(0xFFDCE7E4)),
            boxShadow: [
              BoxShadow(
                color: const Color(0xFF0F766E).withValues(alpha: 0.08),
                blurRadius: 6,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          alignment: Alignment.center,
          child: busy
              ? const SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : Icon(icon, size: 17, color: KitabahKidsTheme.inkMuted),
        ),
      ),
    );
  }
}

/// Row 2: Gamified Kids Stats Bar (`1,250 ★ XP`, `5x Streak`, `3/3 ❤️`, `🎮 Mode: Tracing Game`).
class KitabahKidsStatsBar extends StatelessWidget {
  final KitabahKidsProfile profile;
  final String gameModeLabel;
  final bool isId;
  final VoidCallback onTapStats;
  final VoidCallback onTapSwitchMode;

  const KitabahKidsStatsBar({
    super.key,
    required this.profile,
    required this.gameModeLabel,
    required this.isId,
    required this.onTapStats,
    required this.onTapSwitchMode,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 2, 10, 5),
      child: Wrap(
        spacing: 6,
        runSpacing: 5,
        alignment: WrapAlignment.center,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
            // XP Pill
            InkWell(
              borderRadius: BorderRadius.circular(999),
              onTap: onTapStats,
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: const Color(0xFFFFFDF4),
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: const Color(0xFFFDE68A)),
                  boxShadow: [
                    BoxShadow(
                      color: const Color(0xFFF59E0B).withValues(alpha: 0.14),
                      blurRadius: 8,
                      offset: const Offset(0, 2),
                    ),
                  ],
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.star_rounded,
                      size: 18,
                      color: Color(0xFFF59E0B),
                    ),
                    const SizedBox(width: 4),
                    Text(
                      KitabahKidsTheme.formatCommaInt(profile.xp),
                      style: const TextStyle(
                        color: KitabahKidsTheme.inkDark,
                        fontSize: 13,
                        fontWeight: FontWeight.w900,
                        fontFeatures: [ui.FontFeature.tabularFigures()],
                      ),
                    ),
                    const SizedBox(width: 5),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFEF3C7),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: const Text(
                        '★ XP',
                        style: TextStyle(
                          color: Color(0xFFB45309),
                          fontSize: 10,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            // Streak Pill (warm glowing orange)
            InkWell(
              borderRadius: BorderRadius.circular(999),
              onTap: onTapStats,
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [Color(0xFFFFF7ED), Color(0xFFFFEDD5)],
                  ),
                  borderRadius: BorderRadius.circular(999),
                  border:
                      Border.all(color: const Color(0xFFFB923C), width: 1.2),
                  boxShadow: [
                    BoxShadow(
                      color: const Color(0xFFFB923C).withValues(alpha: 0.24),
                      blurRadius: 10,
                      offset: const Offset(0, 2),
                    ),
                  ],
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.local_fire_department_rounded,
                      size: 17,
                      color: Color(0xFFEA580C),
                    ),
                    const SizedBox(width: 3),
                    Text(
                      '${profile.streak}x Streak',
                      style: const TextStyle(
                        color: Color(0xFF9A3412),
                        fontSize: 12.5,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            // Hearts Pill
            InkWell(
              borderRadius: BorderRadius.circular(999),
              onTap: onTapStats,
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: const Color(0xFFFECDD3)),
                  boxShadow: [
                    BoxShadow(
                      color: const Color(0xFFE11D48).withValues(alpha: 0.10),
                      blurRadius: 8,
                      offset: const Offset(0, 2),
                    ),
                  ],
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.favorite_rounded,
                      size: 16,
                      color: Color(0xFFEF4444),
                    ),
                    const SizedBox(width: 4),
                    Text(
                      '${profile.hearts}/3',
                      style: const TextStyle(
                        color: KitabahKidsTheme.inkDark,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            // Game Mode Pill (tapping opens switcher between Kids & Pro)
            InkWell(
              borderRadius: BorderRadius.circular(999),
              onTap: onTapSwitchMode,
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: const Color(0xFFCBD5E1)),
                  boxShadow: [
                    BoxShadow(
                      color: const Color(0xFF0F766E).withValues(alpha: 0.08),
                      blurRadius: 8,
                      offset: const Offset(0, 2),
                    ),
                  ],
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.sports_esports_rounded,
                      size: 16,
                      color: Color(0xFF0F766E),
                    ),
                    const SizedBox(width: 5),
                    Text(
                      gameModeLabel,
                      style: const TextStyle(
                        color: KitabahKidsTheme.inkDark,
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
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
}

/// Row 3: Playful 4-Mode Tab Bar with glowing emerald-gold active pill & sparkles.
class KitabahKidsModeTabs extends StatelessWidget {
  final int activeIndex; // 0: Tracing, 1: Imla', 2: Lauh, 3: Hijaiyah
  final ValueChanged<int> onSelect;

  const KitabahKidsModeTabs({
    super.key,
    required this.activeIndex,
    required this.onSelect,
  });

  static const List<(String label, IconData icon)> _tabs = [
    ('1. Tracing', Icons.draw_rounded),
    ("2. Imla'", Icons.hearing_rounded),
    ('3. Lauh', Icons.dashboard_customize_rounded),
    ('4. Hijaiyah', Icons.abc_rounded),
  ];

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 0, 10, 6),
      child: Container(
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(
          color: const Color(0xFFD9EEE8),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: Colors.white.withValues(alpha: 0.8)),
        ),
        child: Row(
          children: [
            for (int i = 0; i < _tabs.length; i++)
              Expanded(
                child: GestureDetector(
                  onTap: () => onSelect(i),
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 180),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 4,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          gradient: activeIndex == i
                              ? const LinearGradient(
                                  colors: [
                                    Color(0xFF10B981),
                                    Color(0xFF14B8A6),
                                  ],
                                  begin: Alignment.topLeft,
                                  end: Alignment.bottomRight,
                                )
                              : null,
                          borderRadius: BorderRadius.circular(12),
                          border: activeIndex == i
                              ? Border.all(
                                  color: const Color(0xFFFDE047),
                                  width: 1.5,
                                )
                              : null,
                          boxShadow: activeIndex == i
                              ? [
                                  BoxShadow(
                                    color: const Color(0xFF10B981)
                                        .withValues(alpha: 0.36),
                                    blurRadius: 10,
                                    offset: const Offset(0, 3),
                                  ),
                                ]
                              : null,
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              _tabs[i].$2,
                              size: 13.5,
                              color: activeIndex == i
                                  ? Colors.white
                                  : KitabahKidsTheme.inkMuted,
                            ),
                            const SizedBox(width: 3),
                            Flexible(
                              child: Text(
                                _tabs[i].$1,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: activeIndex == i
                                      ? Colors.white
                                      : KitabahKidsTheme.inkDark,
                                  fontSize: 11,
                                  fontWeight: activeIndex == i
                                      ? FontWeight.w900
                                      : FontWeight.w700,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (activeIndex == i)
                        const Positioned(
                          top: -4,
                          right: -2,
                          child: Icon(
                            Icons.auto_awesome_rounded,
                            size: 13,
                            color: Color(0xFFF59E0B),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Row 4: Simplified Kid-Friendly Quick Action Strip (`Petunjuk`, `Zoom`, `Garis Bantu`, `Warna Goresan`).
class KitabahKidsQuickChips extends StatelessWidget {
  final bool hintActive;
  final bool zoomActive;
  final bool guidesActive;
  final Color activeInkColor;
  final bool isId;
  final VoidCallback onTapHint;
  final VoidCallback onTapZoom;
  final VoidCallback onTapGuides;
  final VoidCallback onTapColor;

  const KitabahKidsQuickChips({
    super.key,
    required this.hintActive,
    required this.zoomActive,
    required this.guidesActive,
    required this.activeInkColor,
    required this.isId,
    required this.onTapHint,
    required this.onTapZoom,
    required this.onTapGuides,
    required this.onTapColor,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 0, 10, 6),
      child: Wrap(
        spacing: 6,
        runSpacing: 6,
        alignment: WrapAlignment.center,
        children: [
          _pill(
            icon: Icons.lightbulb_rounded,
            iconColor: const Color(0xFFF59E0B),
            label: isId ? 'Petunjuk' : 'Hint',
            active: hintActive,
            onTap: onTapHint,
          ),
          _pill(
            icon: Icons.zoom_in_rounded,
            iconColor: const Color(0xFF0284C7),
            label: 'Zoom',
            active: zoomActive,
            onTap: onTapZoom,
          ),
          _pill(
            icon: Icons.straighten_rounded,
            iconColor: const Color(0xFFD97706),
            label: isId ? 'Garis Bantu' : 'Guides',
            active: guidesActive,
            onTap: onTapGuides,
          ),
          _pill(
            icon: Icons.palette_rounded,
            iconColor: activeInkColor,
            label: isId ? 'Warna Goresan' : 'Ink Color',
            active: false,
            onTap: onTapColor,
          ),
        ],
      ),
    );
  }

  Widget _pill({
    required IconData icon,
    required Color iconColor,
    required String label,
    required bool active,
    required VoidCallback onTap,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: active ? const Color(0xFFECFDF5) : Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: active
                ? KitabahKidsTheme.emerald
                : const Color(0xFFDCE7E4),
            width: active ? 1.3 : 1.0,
          ),
          boxShadow: [
            BoxShadow(
              color: const Color(0xFF0F766E).withValues(alpha: 0.06),
              blurRadius: 6,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 15, color: iconColor),
            const SizedBox(width: 5),
            Text(
              label,
              style: const TextStyle(
                color: KitabahKidsTheme.inkDark,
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

/// Centerpiece Ornate Antique Parchment Scroll Container for Kids Mode.
class KitabahKidsParchmentFrame extends StatelessWidget {
  final Widget child;
  final int? lastScore;
  final int? lastEarnedPoints;
  final bool isId;

  const KitabahKidsParchmentFrame({
    super.key,
    required this.child,
    required this.lastScore,
    required this.lastEarnedPoints,
    required this.isId,
  });

  @override
  Widget build(BuildContext context) {
    final bool isPerfect = (lastScore ?? 0) >= 82;
    final bool isGood = (lastScore ?? 0) >= 62;

    return Stack(
      clipBehavior: Clip.none,
      children: [
        // Subtle tilted back parchment sheet for layered scroll depth
        Positioned(
          left: 3,
          right: 3,
          top: 3,
          bottom: -2,
          child: Container(
            decoration: BoxDecoration(
              color: const Color(0xFFF3E2BD),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: KitabahKidsTheme.parchmentBorder.withValues(alpha: 0.7),
              ),
            ),
          ),
        ),
        // Main parchment scroll
        Positioned.fill(
          child: Container(
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [
                  KitabahKidsTheme.parchmentTop,
                  KitabahKidsTheme.parchmentBottom,
                ],
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
              ),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: KitabahKidsTheme.parchmentBorder,
                width: 1.8,
              ),
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFF92400E).withValues(alpha: 0.14),
                  blurRadius: 16,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(18),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  // Arabesque corner ornaments behind the ink
                  const IgnorePointer(
                    child: CustomPaint(
                      painter: _KidsParchmentFramePainter(),
                    ),
                  ),
                  // Interactive writing canvas child
                  child,
                  // Floating Score Celebration Badge (top-right, like "95% Perfect! ✨")
                  if (lastScore != null)
                    Positioned(
                      top: 14,
                      right: 18,
                      child: IgnorePointer(
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFFFFBEB),
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(
                              color: isPerfect
                                  ? const Color(0xFFF59E0B)
                                  : (isGood
                                      ? KitabahKidsTheme.emerald
                                      : const Color(0xFFFB923C)),
                              width: 1.3,
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.10),
                                blurRadius: 8,
                                offset: const Offset(0, 2),
                              ),
                            ],
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                isPerfect
                                    ? '$lastScore% ${isId ? "Perfect!" : "Perfect!"}'
                                    : (isGood
                                        ? '$lastScore% ${isId ? "Hebat!" : "Great!"}'
                                        : '$lastScore% ${isId ? "Ayo Lagi!" : "Keep Going!"}'),
                                style: TextStyle(
                                  color: isPerfect
                                      ? const Color(0xFF047857)
                                      : (isGood
                                          ? const Color(0xFF065F46)
                                          : const Color(0xFFB45309)),
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                              const SizedBox(width: 4),
                              Icon(
                                isGood
                                    ? Icons.auto_awesome_rounded
                                    : Icons.edit_rounded,
                                size: 15,
                                color: const Color(0xFFF59E0B),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  // Floating +PTS badge
                  if (lastEarnedPoints != null && lastEarnedPoints! > 0)
                    Positioned(
                      bottom: 16,
                      right: 18,
                      child: IgnorePointer(
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.94),
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(
                              color: const Color(0xFFFDE68A),
                              width: 1.2,
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: const Color(0xFFF59E0B)
                                    .withValues(alpha: 0.22),
                                blurRadius: 8,
                                offset: const Offset(0, 2),
                              ),
                            ],
                          ),
                          child: Text(
                            '+$lastEarnedPoints PTS!',
                            style: const TextStyle(
                              color: Color(0xFF047857),
                              fontSize: 12,
                              fontWeight: FontWeight.w900,
                            ),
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
    );
  }
}

class _KidsParchmentFramePainter extends CustomPainter {
  const _KidsParchmentFramePainter();

  @override
  void paint(Canvas canvas, Size size) {
    final borderPaint = Paint()
      ..color = const Color(0xFFCFA86E).withValues(alpha: 0.55)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.3;

    const double inset = 10.0;
    final rect = Rect.fromLTWH(
      inset,
      inset,
      math.max(0, size.width - inset * 2),
      math.max(0, size.height - inset * 2),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, const Radius.circular(12)),
      borderPaint,
    );

    // Draw symmetric Islamic arabesque flourishes in all 4 corners
    void drawCorner(double cx, double cy, double sx, double sy) {
      canvas.save();
      canvas.translate(cx, cy);
      canvas.scale(sx, sy);

      final ornamentPaint = Paint()
        ..color = const Color(0xFFB88A4C).withValues(alpha: 0.62)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4
        ..strokeCap = StrokeCap.round;

      final p = Path()
        ..moveTo(0, 26)
        ..quadraticBezierTo(4, 14, 14, 14)
        ..quadraticBezierTo(14, 4, 26, 0)
        ..moveTo(4, 22)
        ..quadraticBezierTo(10, 18, 12, 12)
        ..quadraticBezierTo(18, 10, 22, 4);
      canvas.drawPath(p, ornamentPaint);

      canvas.drawCircle(
        const Offset(8, 8),
        2.2,
        Paint()..color = const Color(0xFFCFA86E).withValues(alpha: 0.65),
      );
      canvas.restore();
    }

    drawCorner(rect.left + 4, rect.top + 4, 1, 1);
    drawCorner(rect.right - 4, rect.top + 4, -1, 1);
    drawCorner(rect.left + 4, rect.bottom - 4, 1, -1);
    drawCorner(rect.right - 4, rect.bottom - 4, -1, -1);
  }

  @override
  bool shouldRepaint(covariant _KidsParchmentFramePainter oldDelegate) => false;
}

/// Gamified 3-Star Milestone Replay Bar for Kids Mode.
class KitabahKidsStarPlayerBar extends StatelessWidget {
  final bool usingDemo;
  final int strokeIdx;
  final int totalStrokes;
  final double currentSec;
  final double totalSec;
  final bool isPlaying;
  final String speedLabel;
  final int earnedStars;
  final bool isId;
  final VoidCallback onTogglePlay;
  final VoidCallback onStepBack;
  final VoidCallback onStepForward;
  final ValueChanged<double> onSeek;
  final VoidCallback onCycleSpeed;

  const KitabahKidsStarPlayerBar({
    super.key,
    required this.usingDemo,
    required this.strokeIdx,
    required this.totalStrokes,
    required this.currentSec,
    required this.totalSec,
    required this.isPlaying,
    required this.speedLabel,
    required this.earnedStars,
    required this.isId,
    required this.onTogglePlay,
    required this.onStepBack,
    required this.onStepForward,
    required this.onSeek,
    required this.onCycleSpeed,
  });

  String _fmtSec(double s) {
    final safe = math.max(0.0, s);
    final mins = safe ~/ 60;
    final rem = safe - mins * 60;
    return '$mins:${rem < 10 ? "0" : ""}${rem.toStringAsFixed(1)}';
  }

  @override
  Widget build(BuildContext context) {
    final double safeTotal = math.max(totalSec, 0.1);
    final double progress = (currentSec / safeTotal).clamp(0.0, 1.0);
    final int visualStars = math.max(
      earnedStars,
      progress >= 0.92
          ? 3
          : (progress >= 0.62 ? 2 : (progress >= 0.30 ? 1 : 0)),
    );

    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 4, 10, 4),
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 7, 12, 8),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: const Color(0xFFDCE7E4)),
          boxShadow: [
            BoxShadow(
              color: const Color(0xFF0F766E).withValues(alpha: 0.08),
              blurRadius: 10,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Flexible(
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                    decoration: BoxDecoration(
                      color: const Color(0xFFD5F7EC),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      usingDemo
                          ? (isId ? 'Contoh' : 'Demo')
                          : (isId ? 'Goresan Anda' : 'Your Strokes'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Color(0xFF059669),
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    isId
                        ? '• Goresan $strokeIdx/$totalStrokes'
                        : '• Stroke $strokeIdx/$totalStrokes',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: KitabahKidsTheme.inkMuted,
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                const Icon(
                  Icons.timer_outlined,
                  size: 13,
                  color: KitabahKidsTheme.inkMuted,
                ),
                const SizedBox(width: 3),
                Text(
                  '${_fmtSec(currentSec)} / ${_fmtSec(totalSec)}',
                  style: const TextStyle(
                    color: KitabahKidsTheme.inkMuted,
                    fontSize: 10.5,
                    fontWeight: FontWeight.w800,
                    fontFeatures: [ui.FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                InkWell(
                  borderRadius: BorderRadius.circular(999),
                  onTap: onTogglePlay,
                  child: Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: [Color(0xFF10B981), Color(0xFF14B8A6)],
                      ),
                      shape: BoxShape.circle,
                      boxShadow: [
                        BoxShadow(
                          color:
                              const Color(0xFF10B981).withValues(alpha: 0.32),
                          blurRadius: 8,
                          offset: const Offset(0, 2),
                        ),
                      ],
                    ),
                    alignment: Alignment.center,
                    child: Icon(
                      isPlaying
                          ? Icons.pause_rounded
                          : Icons.play_arrow_rounded,
                      color: Colors.white,
                      size: 20,
                    ),
                  ),
                ),
                const SizedBox(width: 2),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints:
                      const BoxConstraints(minWidth: 26, minHeight: 26),
                  onPressed: onStepBack,
                  icon: const Icon(
                    Icons.skip_previous_rounded,
                    size: 19,
                    color: KitabahKidsTheme.inkMuted,
                  ),
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints:
                      const BoxConstraints(minWidth: 26, minHeight: 26),
                  onPressed: onStepForward,
                  icon: const Icon(
                    Icons.skip_next_rounded,
                    size: 19,
                    color: KitabahKidsTheme.inkMuted,
                  ),
                ),
                const SizedBox(width: 4),
                // Interactive 3-Star Milestone Progress Track
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final double w = math.max(60.0, constraints.maxWidth);
                      return GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTapDown: (d) {
                          final frac = (d.localPosition.dx / w).clamp(0.0, 1.0);
                          onSeek(frac * safeTotal);
                        },
                        onHorizontalDragUpdate: (d) {
                          final frac = (d.localPosition.dx / w).clamp(0.0, 1.0);
                          onSeek(frac * safeTotal);
                        },
                        child: SizedBox(
                          height: 30,
                          child: Stack(
                            alignment: Alignment.centerLeft,
                            children: [
                              // Track background
                              Container(
                                height: 8,
                                decoration: BoxDecoration(
                                  color: const Color(0xFFE2E8F0),
                                  borderRadius: BorderRadius.circular(999),
                                ),
                              ),
                              // Emerald -> Gold gradient fill
                              FractionallySizedBox(
                                widthFactor: progress.clamp(0.02, 1.0),
                                child: Container(
                                  height: 8,
                                  decoration: BoxDecoration(
                                    gradient: const LinearGradient(
                                      colors: [
                                        Color(0xFF10B981),
                                        Color(0xFF84CC16),
                                        Color(0xFFFBBF24),
                                      ],
                                    ),
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                ),
                              ),
                              // 3 Star Milestones at 33%, 66%, 96%
                              _starMilestone(
                                left: w * 0.32 - 12,
                                number: 1,
                                lit: visualStars >= 1,
                              ),
                              _starMilestone(
                                left: w * 0.64 - 12,
                                number: 2,
                                lit: visualStars >= 2,
                              ),
                              _starMilestone(
                                left: w - 24,
                                number: 3,
                                lit: visualStars >= 3,
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
                const SizedBox(width: 6),
                InkWell(
                  borderRadius: BorderRadius.circular(999),
                  onTap: onCycleSpeed,
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: const Color(0xFFE6F4F1),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      speedLabel,
                      style: const TextStyle(
                        color: KitabahKidsTheme.inkDark,
                        fontSize: 11,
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
    );
  }

  Widget _starMilestone({
    required double left,
    required int number,
    required bool lit,
  }) {
    return Positioned(
      left: math.max(0, left),
      child: SizedBox(
        width: 24,
        height: 24,
        child: Stack(
          alignment: Alignment.center,
          children: [
            Icon(
              Icons.star_rounded,
              size: 24,
              color: lit ? const Color(0xFFF59E0B) : const Color(0xFFCBD5E1),
            ),
            Text(
              '$number',
              style: TextStyle(
                color: lit ? Colors.white : const Color(0xFF64748B),
                fontSize: 9,
                fontWeight: FontWeight.w900,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Bottom Kids Action Dock (`<`, `● 11px`, Undo, Redo, Pen/Eraser, Clear, Ink Dot, `✓ Cek Goresan`, `>`).
class KitabahKidsBottomDock extends StatelessWidget {
  final double penWidth;
  final Color penColor;
  final bool eraserMode;
  final bool canRedo;
  final bool showCheckButton;
  final bool checking;
  final bool isId;
  final VoidCallback onPrev;
  final VoidCallback onNext;
  final VoidCallback onOpenPenSettings;
  final VoidCallback onUndo;
  final VoidCallback onRedo;
  final VoidCallback onToggleEraser;
  final VoidCallback onClear;
  final VoidCallback onPickColor;
  final VoidCallback onCheck;

  const KitabahKidsBottomDock({
    super.key,
    required this.penWidth,
    required this.penColor,
    required this.eraserMode,
    required this.canRedo,
    required this.showCheckButton,
    required this.checking,
    required this.isId,
    required this.onPrev,
    required this.onNext,
    required this.onOpenPenSettings,
    required this.onUndo,
    required this.onRedo,
    required this.onToggleEraser,
    required this.onClear,
    required this.onPickColor,
    required this.onCheck,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 2, 10, 10),
      child: Row(
        children: [
          _squareBtn(icon: Icons.chevron_left_rounded, onTap: onPrev),
          const SizedBox(width: 5),
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  // Pen width pill
                  InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: onOpenPenSettings,
                    child: Container(
                      height: 38,
                      padding: const EdgeInsets.symmetric(horizontal: 9),
                      decoration: BoxDecoration(
                        color: const Color(0xFFECFDF5),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: KitabahKidsTheme.emerald
                              .withValues(alpha: 0.45),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: (penWidth * 0.6).clamp(6.0, 12.0),
                            height: (penWidth * 0.6).clamp(6.0, 12.0),
                            decoration: BoxDecoration(
                              color: eraserMode
                                  ? const Color(0xFFEC4899)
                                  : penColor,
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 5),
                          Text(
                            '${penWidth.toStringAsFixed(0)}px',
                            style: const TextStyle(
                              color: KitabahKidsTheme.inkDark,
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 5),
                  _squareBtn(icon: Icons.undo_rounded, onTap: onUndo),
                  const SizedBox(width: 5),
                  _squareBtn(
                    icon: Icons.redo_rounded,
                    color: canRedo
                        ? KitabahKidsTheme.inkDark
                        : const Color(0xFFCBD5E1),
                    onTap: canRedo ? onRedo : null,
                  ),
                  const SizedBox(width: 5),
                  _squareBtn(
                    icon: eraserMode
                        ? Icons.auto_fix_normal_rounded
                        : Icons.edit_rounded,
                    active: eraserMode,
                    activeBg: const Color(0xFFFCE7F3),
                    color: eraserMode
                        ? const Color(0xFFBE185D)
                        : KitabahKidsTheme.inkDark,
                    onTap: onToggleEraser,
                  ),
                  const SizedBox(width: 5),
                  _squareBtn(
                    icon: Icons.delete_outline_rounded,
                    color: const Color(0xFFEF4444),
                    onTap: onClear,
                  ),
                  const SizedBox(width: 6),
                  // Active Color Circle Swatch
                  InkWell(
                    borderRadius: BorderRadius.circular(999),
                    onTap: onPickColor,
                    child: Container(
                      width: 30,
                      height: 30,
                      decoration: BoxDecoration(
                        color: penColor,
                        shape: BoxShape.circle,
                        border: Border.all(color: Colors.white, width: 2.5),
                        boxShadow: [
                          BoxShadow(
                            color: penColor.withValues(alpha: 0.35),
                            blurRadius: 6,
                            offset: const Offset(0, 2),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 6),
          if (showCheckButton) ...[
            Stack(
              clipBehavior: Clip.none,
              children: [
                InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: checking ? null : onCheck,
                  child: Container(
                    height: 38,
                    padding: const EdgeInsets.symmetric(horizontal: 13),
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: [Color(0xFF10B981), Color(0xFF14B8A6)],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: const Color(0xFFFDE047),
                        width: 1.4,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color:
                              const Color(0xFF10B981).withValues(alpha: 0.36),
                          blurRadius: 10,
                          offset: const Offset(0, 3),
                        ),
                      ],
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (checking)
                          const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        else
                          const Icon(
                            Icons.check_rounded,
                            size: 17,
                            color: Colors.white,
                          ),
                        const SizedBox(width: 5),
                        Text(
                          isId ? 'Cek Goresan' : 'Check Stroke',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const Positioned(
                  top: -5,
                  right: -4,
                  child: Icon(
                    Icons.auto_awesome_rounded,
                    size: 14,
                    color: Color(0xFFF59E0B),
                  ),
                ),
              ],
            ),
            const SizedBox(width: 5),
          ],
          _squareBtn(icon: Icons.chevron_right_rounded, onTap: onNext),
        ],
      ),
    );
  }

  Widget _squareBtn({
    required IconData icon,
    Color? color,
    bool active = false,
    Color? activeBg,
    VoidCallback? onTap,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: Container(
        width: 36,
        height: 38,
        decoration: BoxDecoration(
          color: active ? (activeBg ?? const Color(0xFFECFDF5)) : Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: active
                ? (color ?? KitabahKidsTheme.emerald)
                : const Color(0xFFDCE7E4),
          ),
          boxShadow: [
            BoxShadow(
              color: const Color(0xFF0F766E).withValues(alpha: 0.06),
              blurRadius: 6,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        alignment: Alignment.center,
        child: Icon(
          icon,
          size: 18,
          color: color ?? KitabahKidsTheme.inkDark,
        ),
      ),
    );
  }
}

/// Playful Kids Color Picker bottom sheet (`Warna Goresan`).
class KitabahKidsColorSheet extends StatelessWidget {
  final Color currentColor;
  final bool isId;
  final ValueChanged<Color> onPick;

  const KitabahKidsColorSheet({
    super.key,
    required this.currentColor,
    required this.isId,
    required this.onPick,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 42,
                  height: 4.5,
                  decoration: BoxDecoration(
                    color: const Color(0xFFCBD5E1),
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  const Icon(
                    Icons.palette_rounded,
                    color: Color(0xFF10B981),
                    size: 22,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      isId ? 'Pilih Warna Goresan Ceria' : 'Pick Fun Ink Color',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: KitabahKidsTheme.inkDark,
                        fontSize: 16.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  for (final entry in KitabahKidsTheme.kidColors)
                    InkWell(
                      borderRadius: BorderRadius.circular(14),
                      onTap: () {
                        onPick(entry.$3);
                        Navigator.of(context).pop();
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 9,
                        ),
                        decoration: BoxDecoration(
                          color: currentColor.toARGB32() == entry.$3.toARGB32()
                              ? entry.$3.withValues(alpha: 0.14)
                              : const Color(0xFFF8FAFC),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color:
                                currentColor.toARGB32() == entry.$3.toARGB32()
                                    ? entry.$3
                                    : const Color(0xFFE2E8F0),
                            width:
                                currentColor.toARGB32() == entry.$3.toARGB32()
                                    ? 1.8
                                    : 1.0,
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 20,
                              height: 20,
                              decoration: BoxDecoration(
                                color: entry.$3,
                                shape: BoxShape.circle,
                                border:
                                    Border.all(color: Colors.white, width: 2),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              isId ? entry.$1 : entry.$2,
                              style: const TextStyle(
                                color: KitabahKidsTheme.inkDark,
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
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
        ),
      ),
    );
  }
}

/// Kids Trophy, Hearts Refill & Switch-to-Standard-Mode Sheet.
class KitabahKidsTrophySheet extends StatelessWidget {
  final KitabahKidsProfile profile;
  final bool isId;
  final VoidCallback onRefillHearts;
  final VoidCallback onSwitchToStandard;

  const KitabahKidsTrophySheet({
    super.key,
    required this.profile,
    required this.isId,
    required this.onRefillHearts,
    required this.onSwitchToStandard,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 42,
                  height: 4.5,
                  decoration: BoxDecoration(
                    color: const Color(0xFFCBD5E1),
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: const BoxDecoration(
                      gradient: LinearGradient(
                        colors: [Color(0xFFFDE047), Color(0xFFF59E0B)],
                      ),
                      shape: BoxShape.circle,
                    ),
                    alignment: Alignment.center,
                    child: const Icon(
                      Icons.workspace_premium_rounded,
                      color: Color(0xFF78350F),
                      size: 26,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Level ${profile.level} • ${profile.levelTitle(isId: isId)}',
                          style: const TextStyle(
                            color: KitabahKidsTheme.inkDark,
                            fontSize: 16,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          isId
                              ? 'Terus berlatih kaligrafi untuk kumpulkan bintang & koin!'
                              : 'Keep practicing calligraphy to collect stars & coins!',
                          style: const TextStyle(
                            color: KitabahKidsTheme.inkMuted,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  _statCard(
                    icon: Icons.star_rounded,
                    color: const Color(0xFFF59E0B),
                    value: KitabahKidsTheme.formatCommaInt(profile.xp),
                    label: 'XP',
                  ),
                  const SizedBox(width: 8),
                  _statCard(
                    icon: Icons.monetization_on_rounded,
                    color: const Color(0xFFD97706),
                    value: '${profile.coins}',
                    label: isId ? 'Koin' : 'Coins',
                  ),
                  const SizedBox(width: 8),
                  _statCard(
                    icon: Icons.local_fire_department_rounded,
                    color: const Color(0xFFEA580C),
                    value: '${profile.streak}x',
                    label: 'Streak',
                  ),
                  const SizedBox(width: 8),
                  _statCard(
                    icon: Icons.favorite_rounded,
                    color: const Color(0xFFEF4444),
                    value: '${profile.hearts}/3',
                    label: isId ? 'Hati' : 'Hearts',
                  ),
                ],
              ),
              if (profile.hearts < 3) ...[
                const SizedBox(height: 12),
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFFEF4444),
                    padding: const EdgeInsets.symmetric(vertical: 11),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  onPressed: () {
                    onRefillHearts();
                    Navigator.of(context).pop();
                  },
                  icon: const Icon(Icons.favorite_rounded, size: 18),
                  label: Text(
                    isId ? 'Isi Ulang Hati Penuh (3/3)' : 'Refill Full Hearts (3/3)',
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                ),
              ],
              const SizedBox(height: 12),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: KitabahKidsTheme.inkDark,
                  side: const BorderSide(color: Color(0xFFCBD5E1)),
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                onPressed: () {
                  Navigator.of(context).pop();
                  onSwitchToStandard();
                },
                icon: const Icon(Icons.tune_rounded, size: 18),
                label: Text(
                  isId
                      ? 'Kembali ke Mode Standar (Pro)'
                      : 'Switch to Standard (Pro) Mode',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _statCard({
    required IconData icon,
    required Color color,
    required String value,
    required String label,
  }) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: color.withValues(alpha: 0.24)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 20, color: color),
            const SizedBox(height: 4),
            Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: KitabahKidsTheme.inkDark,
                fontSize: 13.5,
                fontWeight: FontWeight.w900,
              ),
            ),
            Text(
              label,
              style: const TextStyle(
                color: KitabahKidsTheme.inkMuted,
                fontSize: 10.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
