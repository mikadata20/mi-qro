import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../audio/hafiz_celebration_sound.dart';
import '../../core/app_state.dart';

/// Metadata describing one colorful Pack inside Modern Tajweed Academy's 5-Pack Bento Studio.
class TajweedPackMeta {
  final int index;
  final String emoji;
  final IconData icon;
  final String shortLabelId;
  final String shortLabelEn;
  final String titleId;
  final String titleEn;
  final String subtitleId;
  final String subtitleEn;
  final String arabicWatermark;
  final Color colorStart;
  final Color colorEnd;

  const TajweedPackMeta({
    required this.index,
    required this.emoji,
    required this.icon,
    required this.shortLabelId,
    required this.shortLabelEn,
    required this.titleId,
    required this.titleEn,
    required this.subtitleId,
    required this.subtitleEn,
    required this.arabicWatermark,
    required this.colorStart,
    required this.colorEnd,
  });

  String title(bool isId) => isId ? titleId : titleEn;
  String shortLabel(bool isId) => isId ? shortLabelId : shortLabelEn;
  String subtitle(bool isId) => isId ? subtitleId : subtitleEn;
}

/// Canonical 5 colorful Packs replacing the clipped horizontal TabBar in Tajweed Academy.
const List<TajweedPackMeta> kTajweedPacks = [
  TajweedPackMeta(
    index: 0,
    emoji: '📖',
    icon: Icons.menu_book_rounded,
    shortLabelId: 'Kurikulum',
    shortLabelEn: 'Lessons',
    titleId: 'Kurikulum Tajwid',
    titleEn: 'Tajweed Lessons',
    subtitleId:
        'Pahami hukum Nun/Mim Sukun, Qalqalah, Ghunnah & Mad + audio Qori',
    subtitleEn:
        'Master Noon/Meem Sakinah, Qalqalah, Ghunnah & Mad + Qari audio',
    arabicWatermark: 'تَجْوِيد',
    colorStart: Color(0xFF10B981),
    colorEnd: Color(0xFF0D9488),
  ),
  TajweedPackMeta(
    index: 1,
    emoji: '🗣️',
    icon: Icons.record_voice_over_rounded,
    shortLabelId: 'Makhraj',
    shortLabelEn: 'Makhraj',
    titleId: 'Lab Makhraj',
    titleEn: 'Makhraj Lab',
    subtitleId: '28 Huruf Hijaiyah & Minimal Pairs',
    subtitleEn: '28 Arabic letters & minimal pairs',
    arabicWatermark: 'ض ق ع',
    colorStart: Color(0xFF0EA5E9),
    colorEnd: Color(0xFF2563EB),
  ),
  TajweedPackMeta(
    index: 2,
    emoji: '🎚️',
    icon: Icons.equalizer_rounded,
    shortLabelId: 'Mad',
    shortLabelEn: 'Mad',
    titleId: 'Meter Harakat',
    titleEn: 'Mad Meter',
    subtitleId: 'Ukur panjang Mad 2–6 live mic',
    subtitleEn: 'Live 2–6 harakat vocal gauge',
    arabicWatermark: 'مَدّ',
    colorStart: Color(0xFFF59E0B),
    colorEnd: Color(0xFFEA580C),
  ),
  TajweedPackMeta(
    index: 3,
    emoji: '🎧',
    icon: Icons.headphones_rounded,
    shortLabelId: 'Talaqqi',
    shortLabelEn: 'Talaqqi',
    titleId: 'Talaqqi A/B',
    titleEn: 'Talaqqi A/B',
    subtitleId: 'Bandingkan suaramu vs Qori',
    subtitleEn: 'Compare your voice vs Qari',
    arabicWatermark: 'تَلَقِّي',
    colorStart: Color(0xFF8B5CF6),
    colorEnd: Color(0xFF6D28D9),
  ),
  TajweedPackMeta(
    index: 4,
    emoji: '🏆',
    icon: Icons.emoji_events_rounded,
    shortLabelId: 'Kuis',
    shortLabelEn: 'Quiz',
    titleId: 'Kuis Telinga',
    titleEn: 'Ear Quiz',
    subtitleId: 'Tebak hukum tajwid dari audio',
    subtitleEn: 'Identify tajweed rules by ear',
    arabicWatermark: '★',
    colorStart: Color(0xFFEC4899),
    colorEnd: Color(0xFFE11D48),
  ),
];

/// **Option A — Colorful 5-Pack Bento Studio Hub** matching MI-Hafiz Studio's
/// joyful, animated, pro-grade design language.
class TajweedFivePackHub extends StatefulWidget {
  final int masteredCount;
  final int totalLessons;
  final int passedExamsCount;
  final int quizScore;
  final int quizStreak;
  final ValueChanged<int> onSelectPack;
  final VoidCallback? onOpenAiTajweedMode;

  const TajweedFivePackHub({
    super.key,
    required this.masteredCount,
    required this.totalLessons,
    required this.passedExamsCount,
    required this.quizScore,
    required this.quizStreak,
    required this.onSelectPack,
    this.onOpenAiTajweedMode,
  });

  @override
  State<TajweedFivePackHub> createState() => _TajweedFivePackHubState();
}

class _TajweedFivePackHubState extends State<TajweedFivePackHub>
    with TickerProviderStateMixin {
  late final AnimationController _enterCtrl;
  late final AnimationController _ambientCtrl;

  @override
  void initState() {
    super.initState();
    _enterCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    )..forward();
    _ambientCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 3400),
    )..repeat();
  }

  @override
  void dispose() {
    _enterCtrl.dispose();
    _ambientCtrl.dispose();
    super.dispose();
  }

  void _tapPack(int index) {
    HapticFeedback.lightImpact();
    unawaited(HafizCelebrationSound.instance.playWordPop(comboIndex: index));
    widget.onSelectPack(index);
  }

  @override
  Widget build(BuildContext context) {
    final isId = AppState.instance.isIndonesian;
    final isDark = AppState.instance.isDarkMode;
    final double masteryFrac = widget.totalLessons > 0
        ? (widget.masteredCount / widget.totalLessons).clamp(0.0, 1.0)
        : 0.0;
    final int masteryPct = (masteryFrac * 100).round();

    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: isDark
              ? const [Color(0xFF07130F), Color(0xFF0A1D24), Color(0xFF07130F)]
              : const [Color(0xFFECFDF5), Color(0xFFF0F9FF), Color(0xFFFDF2F8)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 680),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
            children: [
              // ── 1. Sparkling Colorful Hero Banner ────────────────────────
              _staggered(
                order: 0,
                child: _buildHeroBanner(
                  isId: isId,
                  isDark: isDark,
                  masteryFrac: masteryFrac,
                  masteryPct: masteryPct,
                ),
              ),
              const SizedBox(height: 18),

              // ── 2. Section Heading ───────────────────────────────────────
              _staggered(
                order: 1,
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          colors: [Color(0xFF10B981), Color(0xFF0EA5E9)],
                        ),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: const Text(
                        '5 PACK PRO',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 10.5,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 0.8,
                        ),
                      ),
                    ),
                    const SizedBox(width: 9),
                    Expanded(
                      child: Text(
                        isId
                            ? 'Pilih Arena Belajar Tajwidmu'
                            : 'Choose Your Tajweed Studio Pack',
                        style: TextStyle(
                          color: isDark
                              ? Colors.white
                              : const Color(0xFF0F172A),
                          fontSize: 15,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),

              // ── 3. PACK 1 — Full-Width Featured Hero Pack (Kurikulum) ────
              _staggered(
                order: 2,
                child: _buildFeaturedPack1(
                  pack: kTajweedPacks[0],
                  isId: isId,
                  isDark: isDark,
                  masteryFrac: masteryFrac,
                ),
              ),
              const SizedBox(height: 12),

              // ── 4. PACKS 2 & 3 — Top Bento Row (Makhraj & Mad Meter) ─────
              _staggered(
                order: 3,
                child: IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(
                        child: _buildBentoPackCard(
                          pack: kTajweedPacks[1],
                          isId: isId,
                          isDark: isDark,
                          badgeText: isId
                              ? '28 Huruf • Lab'
                              : '28 Letters • Lab',
                          onTap: () => _tapPack(1),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: _buildBentoPackCard(
                          pack: kTajweedPacks[2],
                          isId: isId,
                          isDark: isDark,
                          badgeText: isId
                              ? '2–6 Harakat • Mic'
                              : '2–6 Counts • Live',
                          showLiveEqualizer: true,
                          onTap: () => _tapPack(2),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),

              // ── 5. PACKS 4 & 5 — Bottom Bento Row (Talaqqi & Ear Quiz) ───
              _staggered(
                order: 4,
                child: IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(
                        child: _buildBentoPackCard(
                          pack: kTajweedPacks[3],
                          isId: isId,
                          isDark: isDark,
                          badgeText: isId ? 'Kamu vs Qori' : 'You vs Qari',
                          onTap: () => _tapPack(3),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: _buildBentoPackCard(
                          pack: kTajweedPacks[4],
                          isId: isId,
                          isDark: isDark,
                          badgeText: widget.quizScore > 0
                              ? (isId
                                  ? 'Skor ${widget.quizScore} • ${widget.quizStreak}🔥'
                                  : 'Score ${widget.quizScore} • ${widget.quizStreak}🔥')
                              : (isId ? 'Ear Trainer' : 'Ear Trainer'),
                          onTap: () => _tapPack(4),
                        ),
                      ),
                    ],
                  ),
                ),
              ),

              // ── 6. Colorful Quick Mushaf AI Tajwid Launcher Strip ────────
              if (widget.onOpenAiTajweedMode != null) ...[
                const SizedBox(height: 16),
                _staggered(
                  order: 5,
                  child: _BouncyPackWrapper(
                    onTap: () {
                      HapticFeedback.mediumImpact();
                      widget.onOpenAiTajweedMode!();
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 14,
                      ),
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: isDark
                              ? const [Color(0xFF1E1B4B), Color(0xFF0F766E)]
                              : const [Color(0xFF0F766E), Color(0xFF2563EB)],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                        borderRadius: BorderRadius.circular(22),
                        boxShadow: [
                          BoxShadow(
                            color: const Color(0xFF0D9488)
                                .withValues(alpha: isDark ? 0.25 : 0.28),
                            blurRadius: 16,
                            offset: const Offset(0, 6),
                          ),
                        ],
                      ),
                      child: Row(
                        children: [
                          Container(
                            width: 44,
                            height: 44,
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.20),
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: const Icon(
                              Icons.auto_awesome_rounded,
                              color: Color(0xFFFDE047),
                              size: 24,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  isId
                                      ? 'Praktek Langsung di Mushaf AI'
                                      : 'Practice Live in AI Mushaf',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 14,
                                    fontWeight: FontWeight.w900,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  isId
                                      ? 'Baca Al-Qur\'an langsung dengan koreksi tajwid & harakat real-time'
                                      : 'Recite Quran live with real-time AI tajweed & harakat feedback',
                                  style: TextStyle(
                                    color: Colors.white.withValues(alpha: 0.88),
                                    fontSize: 11.3,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          Container(
                            width: 32,
                            height: 32,
                            decoration: const BoxDecoration(
                              color: Colors.white,
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(
                              Icons.arrow_forward_rounded,
                              color: Color(0xFF0F766E),
                              size: 18,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _staggered({required int order, required Widget child}) {
    final start = (order * 0.11).clamp(0.0, 0.55);
    final end = (start + 0.45).clamp(0.0, 1.0);
    final anim = CurvedAnimation(
      parent: _enterCtrl,
      curve: Interval(start, end, curve: Curves.easeOutBack),
    );
    return AnimatedBuilder(
      animation: anim,
      builder: (_, c) {
        final v = anim.value.clamp(0.0, 1.0);
        return Opacity(
          opacity: v,
          child: Transform.translate(
            offset: Offset(0, (1.0 - v) * 20),
            child: c,
          ),
        );
      },
      child: child,
    );
  }

  Widget _buildHeroBanner({
    required bool isId,
    required bool isDark,
    required double masteryFrac,
    required int masteryPct,
  }) {
    return AnimatedBuilder(
      animation: _ambientCtrl,
      builder: (_, __) {
        final bob = math.sin(_ambientCtrl.value * math.pi * 2) * 3.5;
        return Container(
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: isDark
                  ? const [
                      Color(0xFF065F46),
                      Color(0xFF0369A1),
                      Color(0xFF4338CA),
                    ]
                  : const [
                      Color(0xFF059669),
                      Color(0xFF0EA5E9),
                      Color(0xFF6366F1),
                    ],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(26),
            boxShadow: [
              BoxShadow(
                color: const Color(0xFF0EA5E9)
                    .withValues(alpha: isDark ? 0.25 : 0.30),
                blurRadius: 20,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: Stack(
            children: [
              Positioned.fill(
                child: CustomPaint(
                  painter: _TajweedSparklePainter(phase: _ambientCtrl.value),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Transform.translate(
                          offset: Offset(0, bob),
                          child: Container(
                            width: 52,
                            height: 52,
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.22),
                              borderRadius: BorderRadius.circular(18),
                              border: Border.all(
                                color: Colors.white.withValues(alpha: 0.42),
                                width: 1.4,
                              ),
                            ),
                            alignment: Alignment.center,
                            child: const Text(
                              '✨',
                              style: TextStyle(fontSize: 26),
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                isId
                                    ? 'Petualangan Tajwid Pro!'
                                    : 'Pro Tajweed Studio!',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 18,
                                  fontWeight: FontWeight.w900,
                                  letterSpacing: -0.2,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                isId
                                    ? '5 Pack interaktif untuk bacaan fasih & tartil'
                                    : '5 interactive packs for fluent, accurate recitation',
                                style: TextStyle(
                                  color: Colors.white.withValues(alpha: 0.90),
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),

                    // Progress Bar + Live Stat Pills
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      isId
                                          ? 'Progres Penguasaan Tajwid'
                                          : 'Tajweed Mastery Progress',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color:
                                            Colors.white.withValues(alpha: 0.92),
                                        fontSize: 11.2,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Text(
                                    '$masteryPct%',
                                    style: const TextStyle(
                                      color: Color(0xFFFDE047),
                                      fontSize: 12,
                                      fontWeight: FontWeight.w900,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              ClipRRect(
                                borderRadius: BorderRadius.circular(10),
                                child: LinearProgressIndicator(
                                  value: masteryFrac.clamp(0.05, 1.0),
                                  minHeight: 8,
                                  backgroundColor:
                                      Colors.white.withValues(alpha: 0.24),
                                  valueColor:
                                      const AlwaysStoppedAnimation<Color>(
                                    Color(0xFFFDE047),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 7,
                      runSpacing: 6,
                      children: [
                        _heroStatChip(
                          icon: Icons.menu_book_rounded,
                          label:
                              '${widget.masteredCount}/${widget.totalLessons} ${isId ? "Hukum" : "Rules"}',
                        ),
                        _heroStatChip(
                          icon: Icons.verified_rounded,
                          label:
                              '${widget.passedExamsCount} ${isId ? "Ujian Lulus" : "Exams"}',
                        ),
                        _heroStatChip(
                          icon: Icons.stars_rounded,
                          label:
                              '${isId ? "Kuis" : "Quiz"} ${widget.quizScore} ★',
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _heroStatChip({required IconData icon, required String label}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.20),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: Colors.white.withValues(alpha: 0.30),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13.5, color: const Color(0xFFFDE047)),
          const SizedBox(width: 5),
          Text(
            label,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 11.2,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFeaturedPack1({
    required TajweedPackMeta pack,
    required bool isId,
    required bool isDark,
    required double masteryFrac,
  }) {
    return _BouncyPackWrapper(
      onTap: () => _tapPack(0),
      child: AnimatedBuilder(
        animation: _ambientCtrl,
        builder: (_, __) {
          final floatY = math.sin(_ambientCtrl.value * math.pi * 2) * 3.0;
          return Container(
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [pack.colorStart, pack.colorEnd],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(24),
              boxShadow: [
                BoxShadow(
                  color: pack.colorEnd
                      .withValues(alpha: isDark ? 0.30 : 0.32),
                  blurRadius: 18,
                  offset: const Offset(0, 7),
                ),
              ],
            ),
            child: Stack(
              children: [
                // Decorative translucent glow circles
                Positioned(
                  right: -24,
                  top: -24,
                  child: Container(
                    width: 120,
                    height: 120,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: Colors.white.withValues(alpha: 0.12),
                    ),
                  ),
                ),
                Positioned(
                  right: 16,
                  bottom: -6,
                  child: IgnorePointer(
                    child: Directionality(
                      textDirection: TextDirection.rtl,
                      child: Text(
                        pack.arabicWatermark,
                        style: TextStyle(
                          fontFamily: 'AmiriQuran',
                          fontFamilyFallback: const ['HafsSmart', 'Amiri'],
                          fontSize: 54,
                          height: 1.2,
                          color: Colors.white.withValues(alpha: 0.14),
                        ),
                      ),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Flexible(
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 9,
                                vertical: 3.5,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.24),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Text(
                                isId ? 'PACK 1 • UTAMA' : 'PACK 1 • FEATURED',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 10,
                                  fontWeight: FontWeight.w900,
                                  letterSpacing: 0.7,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Flexible(
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 9,
                                vertical: 3.5,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Text(
                                '${widget.masteredCount}/${widget.totalLessons} ${isId ? "Selesai" : "Done"}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: pack.colorEnd,
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Transform.translate(
                            offset: Offset(0, floatY),
                            child: Container(
                              width: 56,
                              height: 56,
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(18),
                                boxShadow: [
                                  BoxShadow(
                                    color: Colors.black.withValues(alpha: 0.14),
                                    blurRadius: 10,
                                    offset: const Offset(0, 4),
                                  ),
                                ],
                              ),
                              alignment: Alignment.center,
                              child: Text(
                                pack.emoji,
                                style: const TextStyle(fontSize: 29),
                              ),
                            ),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  pack.title(isId),
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 18.5,
                                    fontWeight: FontWeight.w900,
                                  ),
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  pack.subtitle(isId),
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color:
                                        Colors.white.withValues(alpha: 0.92),
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    height: 1.32,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      Row(
                        children: [
                          Expanded(
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(8),
                              child: LinearProgressIndicator(
                                value: masteryFrac.clamp(0.06, 1.0),
                                minHeight: 7,
                                backgroundColor:
                                    Colors.white.withValues(alpha: 0.25),
                                valueColor: const AlwaysStoppedAnimation<Color>(
                                  Colors.white,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 13,
                              vertical: 7,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(14),
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withValues(alpha: 0.12),
                                  blurRadius: 6,
                                  offset: const Offset(0, 2),
                                ),
                              ],
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  isId ? 'Mulai Belajar' : 'Start Lessons',
                                  style: TextStyle(
                                    color: pack.colorEnd,
                                    fontSize: 11.8,
                                    fontWeight: FontWeight.w900,
                                  ),
                                ),
                                const SizedBox(width: 4),
                                Icon(
                                  Icons.arrow_forward_rounded,
                                  size: 15,
                                  color: pack.colorEnd,
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildBentoPackCard({
    required TajweedPackMeta pack,
    required bool isId,
    required bool isDark,
    required String badgeText,
    required VoidCallback onTap,
    bool showLiveEqualizer = false,
  }) {
    return _BouncyPackWrapper(
      onTap: onTap,
      child: Container(
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: [pack.colorStart, pack.colorEnd],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          borderRadius: BorderRadius.circular(22),
          boxShadow: [
            BoxShadow(
              color: pack.colorEnd.withValues(alpha: isDark ? 0.28 : 0.28),
              blurRadius: 15,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: Stack(
          children: [
            // Soft glossy highlight bubble
            Positioned(
              right: -20,
              top: -20,
              child: Container(
                width: 82,
                height: 82,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Colors.white.withValues(alpha: 0.14),
                ),
              ),
            ),
            // Subtle Arabic / star watermark
            Positioned(
              right: 10,
              bottom: 6,
              child: IgnorePointer(
                child: Directionality(
                  textDirection: TextDirection.rtl,
                  child: Text(
                    pack.arabicWatermark,
                    style: TextStyle(
                      fontFamily: 'AmiriQuran',
                      fontFamilyFallback: const ['HafsSmart', 'Amiri'],
                      fontSize: 34,
                      height: 1.2,
                      color: Colors.white.withValues(alpha: 0.16),
                    ),
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        children: [
                          Container(
                            width: 44,
                            height: 44,
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(14),
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withValues(alpha: 0.12),
                                  blurRadius: 8,
                                  offset: const Offset(0, 3),
                                ),
                              ],
                            ),
                            alignment: Alignment.center,
                            child: Text(
                              pack.emoji,
                              style: const TextStyle(fontSize: 22),
                            ),
                          ),
                          const Spacer(),
                          if (showLiveEqualizer)
                            AnimatedBuilder(
                              animation: _ambientCtrl,
                              builder: (_, __) => _MiniEqualizerBars(
                                phase: _ambientCtrl.value,
                              ),
                            )
                          else
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.22),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Text(
                                'PACK ${pack.index + 1}',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 9.2,
                                  fontWeight: FontWeight.w900,
                                  letterSpacing: 0.5,
                                ),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Text(
                        pack.title(isId),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 15.5,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        pack.subtitle(isId),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.90),
                          fontSize: 11.4,
                          fontWeight: FontWeight.w600,
                          height: 1.32,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 9,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.94),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Text(
                            badgeText,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: pack.colorEnd,
                              fontSize: 10.4,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Container(
                        width: 26,
                        height: 26,
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.24),
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(
                          Icons.chevron_right_rounded,
                          color: Colors.white,
                          size: 18,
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
    );
  }
}

/// Sticky bottom colorful 5-Pack Quick Switcher Dock shown when inside any Pack.
/// Fits all 5 packs cleanly without horizontal overflow or clipped tabs!
class TajweedFivePackDock extends StatelessWidget {
  final int activePackIndex;
  final VoidCallback onReturnToHub;
  final ValueChanged<int> onSelectPack;

  const TajweedFivePackDock({
    super.key,
    required this.activePackIndex,
    required this.onReturnToHub,
    required this.onSelectPack,
  });

  @override
  Widget build(BuildContext context) {
    final isId = AppState.instance.isIndonesian;
    final isDark = AppState.instance.isDarkMode;

    return Container(
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF0B1C16) : Colors.white,
        border: Border(
          top: BorderSide(
            color: isDark
                ? Colors.white.withValues(alpha: 0.08)
                : const Color(0xFFE2E8F0),
          ),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.28 : 0.06),
            blurRadius: 12,
            offset: const Offset(0, -3),
          ),
        ],
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 7, 8, 7),
          child: Row(
            children: [
              // Home / 5-Pack Hub Button
              InkWell(
                borderRadius: BorderRadius.circular(14),
                onTap: () {
                  HapticFeedback.selectionClick();
                  onReturnToHub();
                },
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 9,
                    vertical: 7,
                  ),
                  decoration: BoxDecoration(
                    color: isDark
                        ? Colors.white.withValues(alpha: 0.08)
                        : const Color(0xFFF1F5F9),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.grid_view_rounded,
                        size: 18,
                        color: isDark
                            ? Colors.white70
                            : const Color(0xFF334155),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '5 Pack',
                        style: TextStyle(
                          color: isDark
                              ? Colors.white70
                              : const Color(0xFF334155),
                          fontSize: 9.2,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 6),
              // 5 Compact Color-Coded Pack Pills
              for (final pack in kTajweedPacks)
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 2),
                    child: _dockPackTile(
                      pack: pack,
                      selected: pack.index == activePackIndex,
                      isId: isId,
                      isDark: isDark,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _dockPackTile({
    required TajweedPackMeta pack,
    required bool selected,
    required bool isId,
    required bool isDark,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: () {
        if (selected) return;
        HapticFeedback.selectionClick();
        unawaited(
          HafizCelebrationSound.instance.playWordPop(comboIndex: pack.index),
        );
        onSelectPack(pack.index);
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOutCubic,
        padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 6.5),
        decoration: BoxDecoration(
          gradient: selected
              ? LinearGradient(
                  colors: [pack.colorStart, pack.colorEnd],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                )
              : null,
          color: selected
              ? null
              : (isDark
                  ? Colors.white.withValues(alpha: 0.04)
                  : Colors.transparent),
          borderRadius: BorderRadius.circular(14),
          boxShadow: selected
              ? [
                  BoxShadow(
                    color: pack.colorEnd.withValues(alpha: 0.34),
                    blurRadius: 8,
                    offset: const Offset(0, 3),
                  ),
                ]
              : null,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              pack.icon,
              size: 18,
              color: selected
                  ? Colors.white
                  : pack.colorStart.withValues(alpha: isDark ? 0.85 : 0.90),
            ),
            const SizedBox(height: 2),
            Text(
              pack.shortLabel(isId),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: selected
                    ? Colors.white
                    : (isDark ? Colors.white70 : const Color(0xFF475569)),
                fontSize: 9.2,
                fontWeight: selected ? FontWeight.w900 : FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MiniEqualizerBars extends StatelessWidget {
  final double phase;

  const _MiniEqualizerBars({required this.phase});

  @override
  Widget build(BuildContext context) {
    final heights = [
      8.0 + 10.0 * (0.5 + 0.5 * math.sin(phase * math.pi * 2)),
      8.0 + 14.0 * (0.5 + 0.5 * math.sin(phase * math.pi * 2 + 1.3)),
      8.0 + 12.0 * (0.5 + 0.5 * math.sin(phase * math.pi * 2 + 2.6)),
      8.0 + 9.0 * (0.5 + 0.5 * math.sin(phase * math.pi * 2 + 3.9)),
    ];
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 5),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.22),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          for (final h in heights)
            Container(
              width: 3.5,
              height: h,
              margin: const EdgeInsets.symmetric(horizontal: 1.3),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(3),
              ),
            ),
        ],
      ),
    );
  }
}

class _BouncyPackWrapper extends StatefulWidget {
  final VoidCallback onTap;
  final Widget child;

  const _BouncyPackWrapper({
    required this.onTap,
    required this.child,
  });

  @override
  State<_BouncyPackWrapper> createState() => _BouncyPackWrapperState();
}

class _BouncyPackWrapperState extends State<_BouncyPackWrapper> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTapDown: (_) => setState(() => _pressed = true),
      onTapUp: (_) {
        setState(() => _pressed = false);
        widget.onTap();
      },
      onTapCancel: () => setState(() => _pressed = false),
      child: AnimatedScale(
        scale: _pressed ? 0.955 : 1.0,
        duration: const Duration(milliseconds: 120),
        curve: Curves.easeOutBack,
        child: widget.child,
      ),
    );
  }
}

class _TajweedSparklePainter extends CustomPainter {
  final double phase;

  const _TajweedSparklePainter({required this.phase});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..style = PaintingStyle.fill;
    const spots = [
      (0.12, 0.22, 3.2, 0.0),
      (0.35, 0.14, 2.2, 1.1),
      (0.72, 0.18, 3.6, 2.2),
      (0.88, 0.34, 2.8, 3.4),
      (0.82, 0.78, 2.4, 4.3),
      (0.24, 0.82, 2.6, 5.1),
      (0.55, 0.28, 2.0, 2.7),
    ];
    for (final s in spots) {
      final twinkle = 0.25 + 0.65 * (0.5 + 0.5 * math.sin(phase * math.pi * 2 + s.$4));
      paint.color = Colors.white.withValues(alpha: twinkle * 0.55);
      final cx = size.width * s.$1;
      final cy = size.height * s.$2;
      final r = s.$3;
      canvas.drawCircle(Offset(cx, cy), r, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _TajweedSparklePainter oldDelegate) =>
      oldDelegate.phase != phase;
}
