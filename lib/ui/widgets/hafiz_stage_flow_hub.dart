import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../audio/hafiz_celebration_sound.dart';
import '../../core/app_state.dart';
import '../../core/hafiz_program_service.dart';
import '../../core/hafiz_srs_service.dart';

/// Metadata describing one step in the 5-stage Vertical Hafiz Adventure Flow.
class HafizStageMeta {
  final int index;
  final String emoji;
  final IconData icon;
  final String titleId;
  final String titleEn;
  final String subtitleId;
  final String subtitleEn;
  final Color colorStart;
  final Color colorEnd;
  final Color softTintLight;

  const HafizStageMeta({
    required this.index,
    required this.emoji,
    required this.icon,
    required this.titleId,
    required this.titleEn,
    required this.subtitleId,
    required this.subtitleEn,
    required this.colorStart,
    required this.colorEnd,
    required this.softTintLight,
  });

  String title(bool isId) => isId ? titleId : titleEn;
  String subtitle(bool isId) => isId ? subtitleId : subtitleEn;
}

/// Canonical 5-stage progression replacing the crowded horizontal TabBar.
const List<HafizStageMeta> kHafizStages = [
  HafizStageMeta(
    index: 0,
    emoji: '🚀',
    icon: Icons.explore_rounded,
    titleId: 'Program & Target',
    titleEn: 'Program & Goal',
    subtitleId: 'Pilih ritme belajar & target khatam harianmu',
    subtitleEn: 'Pick your daily pace & memorization goal',
    colorStart: Color(0xFF0EA5E9),
    colorEnd: Color(0xFF2563EB),
    softTintLight: Color(0xFFE0F2FE),
  ),
  HafizStageMeta(
    index: 1,
    emoji: '🗺️',
    icon: Icons.map_rounded,
    titleId: 'Peta 30 Juz',
    titleEn: '30-Juz Map',
    subtitleId: 'Jelajahi pulau 30 Juz & pilih surat favoritmu',
    subtitleEn: 'Explore the 30-Juz islands & pick a surah',
    colorStart: Color(0xFF10B981),
    colorEnd: Color(0xFF059669),
    softTintLight: Color(0xFFD1FAE5),
  ),
  HafizStageMeta(
    index: 2,
    emoji: '📅',
    icon: Icons.calendar_month_rounded,
    titleId: 'Jadwal 3-Track SRS',
    titleEn: '3-Track SRS Schedule',
    subtitleId: 'Jaga hafalan kuat lewat Sabaq, Sabqi & Manzil',
    subtitleEn: 'Keep memory fresh with Sabaq, Sabqi & Manzil',
    colorStart: Color(0xFFF59E0B),
    colorEnd: Color(0xFFEA580C),
    softTintLight: Color(0xFFFEF3C7),
  ),
  HafizStageMeta(
    index: 3,
    emoji: '🎮',
    icon: Icons.auto_awesome_rounded,
    titleId: 'Arena Latihan',
    titleEn: 'Practice Arena',
    subtitleId: '8 game & teknik seru: Tikrar, Mutasyabihat, Mushaf',
    subtitleEn: '8 fun drills: Tikrar, Mutasyabihat & Visual Map',
    colorStart: Color(0xFF8B5CF6),
    colorEnd: Color(0xFF6D28D9),
    softTintLight: Color(0xFFEDE9FE),
  ),
  HafizStageMeta(
    index: 4,
    emoji: '🏆',
    icon: Icons.emoji_events_rounded,
    titleId: 'Ujian & Tasmi\' MHQ',
    titleEn: 'Exam & MHQ Tasmi\'',
    subtitleId: 'Uji hafalan acak & raih medali Juri MHQ!',
    subtitleEn: 'Pass random tests & earn your MHQ medal!',
    colorStart: Color(0xFFEC4899),
    colorEnd: Color(0xFFE11D48),
    softTintLight: Color(0xFFFCE7F3),
  ),
];

/// Playful, kid-friendly yet pro-grade Vertical Stage Flow Hub for MI-Hafiz Studio.
class HafizStageFlowHub extends StatefulWidget {
  final ValueChanged<int> onSelectStage;
  final VoidCallback? onOpenKitabah;
  final VoidCallback? onAddTarget;

  const HafizStageFlowHub({
    super.key,
    required this.onSelectStage,
    this.onOpenKitabah,
    this.onAddTarget,
  });

  @override
  State<HafizStageFlowHub> createState() => _HafizStageFlowHubState();
}

class _HafizStageFlowHubState extends State<HafizStageFlowHub>
    with TickerProviderStateMixin {
  late final AnimationController _enterCtrl;
  late final AnimationController _ambientCtrl;

  @override
  void initState() {
    super.initState();
    _enterCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 950),
    )..forward();
    _ambientCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 3600),
    )..repeat();
  }

  @override
  void dispose() {
    _enterCtrl.dispose();
    _ambientCtrl.dispose();
    super.dispose();
  }

  void _triggerStageTap(int index) {
    HapticFeedback.lightImpact();
    unawaited(HafizCelebrationSound.instance.playWordPop(comboIndex: index));
    widget.onSelectStage(index);
  }

  @override
  Widget build(BuildContext context) {
    final isId = AppState.instance.isIndonesian;
    final isDark = AppState.instance.isDarkMode;
    final prog = HafizProgramService.instance;
    final srs = HafizSrsService.instance;

    return ListenableBuilder(
      listenable: Listenable.merge([prog, srs]),
      builder: (context, _) {
        final mission = prog.todayMission;
        final dueCount = srs.dueTodayCount;
        final totalAyahs = prog.totalMemorizedAyahs30Juz;
        final mutqin = srs.overallMutqinPercent;
        final streak = srs.streakDays;

        // Per-stage completion flags for the adventure journey
        final List<bool> completed = [
          prog.isEnrolled,
          totalAyahs > 0,
          srs.todayReviews > 0 || (dueCount == 0 && totalAyahs > 0),
          mission.tikrarDone,
          mission.tasmiDone,
        ];
        final completedCount = completed.where((c) => c).length;

        // Pick the recommended next active stage
        int activeIdx = completed.indexWhere((c) => !c);
        if (activeIdx < 0) activeIdx = 4;

        // Live badge text for each stage
        final List<String> badges = [
          isId
              ? '${prog.persona.labelId.split(' ').first} • ${prog.goalTrack.labelId.split(' ').take(2).join(' ')}'
              : prog.goalTrack.labelEn,
          isId
              ? '${prog.passedJuzCount}/30 Juz • $totalAyahs ayat'
              : '${prog.passedJuzCount}/30 Juz • $totalAyahs ayahs',
          dueCount > 0
              ? (isId ? '$dueCount antrean hari ini' : '$dueCount due today')
              : (isId ? 'Jadwal aman ✓' : 'All caught up ✓'),
          mission.tikrarDone
              ? (isId ? 'Latihan hari ini ✓' : 'Practiced today ✓')
              : (isId ? '8 Teknik Seru' : '8 Fun Drills'),
          prog.totalExamsTaken > 0
              ? (isId
                  ? 'Skor akhir ${prog.lastExamScore}%'
                  : 'Last score ${prog.lastExamScore}%')
              : (isId ? 'Raih Medali!' : 'Earn Medal!'),
        ];

        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 32),
          children: [
            // ── 1. Animated Adventure Hero Card ──
            _buildStaggered(
              index: 0,
              child: _buildHeroCard(
                isId: isId,
                isDark: isDark,
                completedCount: completedCount,
                streak: streak,
                mutqin: mutqin,
                recommendedStage: kHafizStages[activeIdx],
              ),
            ),
            const SizedBox(height: 18),

            // ── Section Title ──
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(6),
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: [Color(0xFF0EA5E9), Color(0xFF8B5CF6)],
                      ),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(Icons.route_rounded,
                        color: Colors.white, size: 16),
                  ),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          isId
                              ? 'Alur Petualangan Hafiz (5 Stage)'
                              : 'Hafiz Adventure Path (5 Stages)',
                          style: TextStyle(
                            color: isDark
                                ? Colors.white
                                : const Color(0xFF0F172A),
                            fontSize: 15,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                        Text(
                          isId
                              ? 'Ketuk tahap mana saja atau ikuti urutan 1 → 5'
                              : 'Tap any stage or follow steps 1 → 5',
                          style: TextStyle(
                            color: isDark
                                ? const Color(0xFF94A3B8)
                                : const Color(0xFF64748B),
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(
                      color: isDark
                          ? const Color(0xFF1E293B)
                          : const Color(0xFFFEF3C7),
                      borderRadius: BorderRadius.circular(99),
                      border: Border.all(
                        color: const Color(0xFFF59E0B).withValues(alpha: 0.45),
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Text('⭐', style: TextStyle(fontSize: 12)),
                        const SizedBox(width: 4),
                        Text(
                          '$completedCount/5',
                          style: TextStyle(
                            color: isDark
                                ? const Color(0xFFFDE68A)
                                : const Color(0xFFB45309),
                            fontSize: 12,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),

            // ── 2. Vertical Animated 5-Stage Path ──
            for (int i = 0; i < kHafizStages.length; i++)
              _buildStaggered(
                index: i + 1,
                child: _buildStageNodeRow(
                  stage: kHafizStages[i],
                  badgeText: badges[i],
                  isDone: completed[i],
                  isRecommended: i == activeIdx,
                  isLast: i == kHafizStages.length - 1,
                  isId: isId,
                  isDark: isDark,
                ),
              ),

            const SizedBox(height: 10),

            // ── 3. Quick Fun Shortcuts (Kitabah + Tambah Target) ──
            _buildStaggered(
              index: 6,
              child: _buildQuickActionFooter(isId: isId, isDark: isDark),
            ),
          ],
        );
      },
    );
  }

  Widget _buildStaggered({required int index, required Widget child}) {
    final start = (index * 0.08).clamp(0.0, 0.55);
    final end = (start + 0.45).clamp(0.0, 1.0);
    final curve = CurvedAnimation(
      parent: _enterCtrl,
      curve: Interval(start, end, curve: Curves.easeOutBack),
    );
    final fadeCurve = CurvedAnimation(
      parent: _enterCtrl,
      curve: Interval(start, (start + 0.30).clamp(0.0, 1.0),
          curve: Curves.easeOut),
    );
    return AnimatedBuilder(
      animation: _enterCtrl,
      builder: (context, c) {
        final t = curve.value;
        return Opacity(
          opacity: fadeCurve.value.clamp(0.0, 1.0),
          child: Transform.translate(
            offset: Offset(0, (1.0 - t) * 26),
            child: Transform.scale(
              scale: 0.94 + (0.06 * t.clamp(0.0, 1.08)),
              child: c,
            ),
          ),
        );
      },
      child: child,
    );
  }

  Widget _buildHeroCard({
    required bool isId,
    required bool isDark,
    required int completedCount,
    required int streak,
    required int mutqin,
    required HafizStageMeta recommendedStage,
  }) {
    final progress = (completedCount / 5).clamp(0.0, 1.0);
    return AnimatedBuilder(
      animation: _ambientCtrl,
      builder: (context, _) {
        final phase = _ambientCtrl.value * 2 * math.pi;
        final floatY = math.sin(phase) * 3.5;

        return Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(24),
            gradient: const LinearGradient(
              colors: [
                Color(0xFF0EA5E9),
                Color(0xFF4F46E5),
                Color(0xFF7C3AED),
              ],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            boxShadow: [
              BoxShadow(
                color: const Color(0xFF4F46E5).withValues(alpha: 0.30),
                blurRadius: 20,
                offset: const Offset(0, 10),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(24),
            child: Stack(
              children: [
                // Twinkling stars & playful bubbles painted in background
                Positioned.fill(
                  child: CustomPaint(
                    painter: _SparkleSkyPainter(phase: phase),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          // Floating animated trophy/rocket badge
                          Transform.translate(
                            offset: Offset(0, floatY),
                            child: Container(
                              width: 52,
                              height: 52,
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.22),
                                borderRadius: BorderRadius.circular(18),
                                border: Border.all(
                                  color: Colors.white.withValues(alpha: 0.45),
                                  width: 1.5,
                                ),
                              ),
                              child: Center(
                                child: Text(
                                  recommendedStage.emoji,
                                  style: const TextStyle(fontSize: 28),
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
                                  isId
                                      ? 'Petualangan Hafiz Hari Ini ✨'
                                      : 'Today\'s Hafiz Adventure ✨',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 16.5,
                                    fontWeight: FontWeight.w900,
                                    letterSpacing: -0.2,
                                  ),
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  isId
                                      ? 'Tahap berikutnya: Stage ${recommendedStage.index + 1} • ${recommendedStage.titleId}'
                                      : 'Up next: Stage ${recommendedStage.index + 1} • ${recommendedStage.titleEn}',
                                  style: TextStyle(
                                    color: Colors.white.withValues(alpha: 0.90),
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),

                      // Mini stat pills (Streak + Mutqin + Progress)
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          _heroStatPill(
                            '🔥',
                            isId ? '$streak Hari Streak' : '$streak-Day Streak',
                          ),
                          _heroStatPill(
                            '💎',
                            'Mutqin $mutqin%',
                          ),
                          _heroStatPill(
                            '🌟',
                            isId
                                ? '$completedCount/5 Tahap'
                                : '$completedCount/5 Stages',
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),

                      // Animated Glossy Progress Bar
                      Container(
                        height: 10,
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.22),
                          borderRadius: BorderRadius.circular(99),
                        ),
                        child: LayoutBuilder(
                          builder: (context, c) {
                            final fillW =
                                math.max(18.0, c.maxWidth * progress);
                            return Align(
                              alignment: Alignment.centerLeft,
                              child: AnimatedContainer(
                                duration: const Duration(milliseconds: 500),
                                curve: Curves.easeOutCubic,
                                width: fillW,
                                height: 10,
                                decoration: BoxDecoration(
                                  gradient: const LinearGradient(
                                    colors: [
                                      Color(0xFFFDE047),
                                      Color(0xFF34D399),
                                    ],
                                  ),
                                  borderRadius: BorderRadius.circular(99),
                                  boxShadow: [
                                    BoxShadow(
                                      color: const Color(0xFFFDE047)
                                          .withValues(alpha: 0.65),
                                      blurRadius: 8,
                                    ),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                      const SizedBox(height: 14),

                      // Bouncy Primary CTA to jump into recommended stage
                      _BouncyTapWrapper(
                        onTap: () => _triggerStageTap(recommendedStage.index),
                        child: Container(
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(
                              horizontal: 16, vertical: 12),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(16),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.14),
                                blurRadius: 10,
                                offset: const Offset(0, 4),
                              ),
                            ],
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(
                                Icons.play_circle_fill_rounded,
                                color: recommendedStage.colorEnd,
                                size: 22,
                              ),
                              const SizedBox(width: 8),
                              Flexible(
                                child: Text(
                                  isId
                                      ? 'Mulai Stage ${recommendedStage.index + 1}: ${recommendedStage.titleId}'
                                      : 'Start Stage ${recommendedStage.index + 1}: ${recommendedStage.titleEn}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: recommendedStage.colorEnd,
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w900,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              Icon(
                                Icons.arrow_forward_rounded,
                                color: recommendedStage.colorEnd,
                                size: 18,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _heroStatPill(String emoji, String label) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.18),
        borderRadius: BorderRadius.circular(99),
        border: Border.all(color: Colors.white.withValues(alpha: 0.28)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(emoji, style: const TextStyle(fontSize: 12)),
          const SizedBox(width: 5),
          Text(
            label,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 11.5,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStageNodeRow({
    required HafizStageMeta stage,
    required String badgeText,
    required bool isDone,
    required bool isRecommended,
    required bool isLast,
    required bool isId,
    required bool isDark,
  }) {
    final cardBg = isDark ? const Color(0xFF102029) : Colors.white;
    final ink = isDark ? Colors.white : const Color(0xFF0F172A);
    final subInk =
        isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B);

    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // ── Left Timeline Rail (Animated Numbered Node + Glowing Connector) ──
          SizedBox(
            width: 56,
            child: Column(
              children: [
                const SizedBox(height: 12),
                AnimatedBuilder(
                  animation: _ambientCtrl,
                  builder: (context, _) {
                    final pulse = isRecommended
                        ? 1.0 + 0.08 * math.sin(_ambientCtrl.value * 2 * math.pi)
                        : 1.0;
                    final haloAlpha = isRecommended
                        ? 0.22 +
                            0.18 *
                                (0.5 +
                                    0.5 *
                                        math.sin(
                                            _ambientCtrl.value * 2 * math.pi))
                        : 0.0;

                    return Transform.scale(
                      scale: pulse,
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          if (isRecommended)
                            Container(
                              width: 52,
                              height: 52,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: stage.colorStart
                                    .withValues(alpha: haloAlpha),
                              ),
                            ),
                          Container(
                            width: 42,
                            height: 42,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              gradient: LinearGradient(
                                colors: [stage.colorStart, stage.colorEnd],
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                              ),
                              border: Border.all(
                                color: Colors.white,
                                width: 2.5,
                              ),
                              boxShadow: [
                                BoxShadow(
                                  color: stage.colorStart
                                      .withValues(alpha: 0.42),
                                  blurRadius: isRecommended ? 14 : 8,
                                  offset: const Offset(0, 4),
                                ),
                              ],
                            ),
                            child: Center(
                              child: isDone
                                  ? const Icon(Icons.check_rounded,
                                      color: Colors.white, size: 22)
                                  : Text(
                                      '${stage.index + 1}',
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 17,
                                        fontWeight: FontWeight.w900,
                                      ),
                                    ),
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
                if (!isLast)
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: AnimatedBuilder(
                        animation: _ambientCtrl,
                        builder: (context, _) {
                          return CustomPaint(
                            size: const Size(14, double.infinity),
                            painter: _StageConnectorPainter(
                              topColor: stage.colorStart,
                              bottomColor:
                                  kHafizStages[stage.index + 1].colorStart,
                              progress: _ambientCtrl.value,
                              active: isDone || isRecommended,
                            ),
                          );
                        },
                      ),
                    ),
                  ),
              ],
            ),
          ),

          // ── Right Playful Stage Card ──
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(bottom: isLast ? 4 : 14),
              child: _BouncyTapWrapper(
                onTap: () => _triggerStageTap(stage.index),
                child: Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: cardBg,
                    borderRadius: BorderRadius.circular(22),
                    border: Border.all(
                      color: isRecommended
                          ? stage.colorStart
                          : (isDone
                              ? stage.colorStart.withValues(alpha: 0.45)
                              : (isDark
                                  ? Colors.white12
                                  : const Color(0xFFE2E8F0))),
                      width: isRecommended ? 2.0 : 1.2,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: (isRecommended
                                ? stage.colorStart
                                : const Color(0xFF0F172A))
                            .withValues(
                                alpha: isDark
                                    ? (isRecommended ? 0.22 : 0.14)
                                    : (isRecommended ? 0.16 : 0.06)),
                        blurRadius: isRecommended ? 18 : 12,
                        offset: const Offset(0, 6),
                      ),
                    ],
                  ),
                  child: Row(
                    children: [
                      // Glossy 3D-feel Emoji Tile
                      Container(
                        width: 54,
                        height: 54,
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            colors: isDark
                                ? [
                                    stage.colorStart.withValues(alpha: 0.28),
                                    stage.colorEnd.withValues(alpha: 0.18),
                                  ]
                                : [
                                    stage.softTintLight,
                                    stage.colorStart.withValues(alpha: 0.22),
                                  ],
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                          ),
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(
                            color: stage.colorStart.withValues(alpha: 0.35),
                          ),
                        ),
                        child: Stack(
                          alignment: Alignment.center,
                          children: [
                            Text(
                              stage.emoji,
                              style: const TextStyle(fontSize: 27),
                            ),
                            if (isDone)
                              Positioned(
                                right: 3,
                                bottom: 3,
                                child: Container(
                                  width: 17,
                                  height: 17,
                                  decoration: const BoxDecoration(
                                    color: Color(0xFF10B981),
                                    shape: BoxShape.circle,
                                  ),
                                  child: const Icon(
                                    Icons.check_rounded,
                                    color: Colors.white,
                                    size: 12,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 12),

                      // Stage Text & Live Status Chip
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 7, vertical: 2),
                                  decoration: BoxDecoration(
                                    gradient: LinearGradient(
                                      colors: [
                                        stage.colorStart,
                                        stage.colorEnd,
                                      ],
                                    ),
                                    borderRadius: BorderRadius.circular(99),
                                  ),
                                  child: Text(
                                    'STAGE ${stage.index + 1}',
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 9.5,
                                      fontWeight: FontWeight.w900,
                                      letterSpacing: 0.4,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 6),
                                if (isRecommended)
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 7, vertical: 2),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFFFEF3C7),
                                      borderRadius: BorderRadius.circular(99),
                                    ),
                                    child: Text(
                                      isId ? '✨ AKTIF' : '✨ NEXT',
                                      style: const TextStyle(
                                        color: Color(0xFFB45309),
                                        fontSize: 9.5,
                                        fontWeight: FontWeight.w900,
                                      ),
                                    ),
                                  )
                                else if (isDone)
                                  Text(
                                    '⭐⭐⭐',
                                    style: TextStyle(
                                      fontSize: 10,
                                      color: stage.colorStart,
                                    ),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 5),
                            Text(
                              stage.title(isId),
                              style: TextStyle(
                                color: ink,
                                fontSize: 15,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              stage.subtitle(isId),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: subInk,
                                fontSize: 11.5,
                                height: 1.3,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 9, vertical: 4),
                              decoration: BoxDecoration(
                                color: isDark
                                    ? stage.colorStart.withValues(alpha: 0.16)
                                    : stage.softTintLight,
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    stage.icon,
                                    size: 13,
                                    color: isDark
                                        ? stage.colorStart
                                        : stage.colorEnd,
                                  ),
                                  const SizedBox(width: 5),
                                  Flexible(
                                    child: Text(
                                      badgeText,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: isDark
                                            ? Colors.white
                                            : stage.colorEnd,
                                        fontSize: 11,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 6),

                      // Playful Go Arrow Circle
                      Container(
                        width: 34,
                        height: 34,
                        decoration: BoxDecoration(
                          color: isRecommended
                              ? stage.colorStart
                              : (isDark
                                  ? Colors.white.withValues(alpha: 0.08)
                                  : const Color(0xFFF1F5F9)),
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          Icons.chevron_right_rounded,
                          color: isRecommended
                              ? Colors.white
                              : (isDark
                                  ? Colors.white70
                                  : const Color(0xFF475569)),
                          size: 22,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildQuickActionFooter({required bool isId, required bool isDark}) {
    final cardBg = isDark ? const Color(0xFF102029) : Colors.white;
    final border = isDark ? Colors.white12 : const Color(0xFFE2E8F0);
    final ink = isDark ? Colors.white : const Color(0xFF0F172A);

    return Row(
      children: [
        if (widget.onOpenKitabah != null)
          Expanded(
            child: _BouncyTapWrapper(
              onTap: () {
                HapticFeedback.lightImpact();
                widget.onOpenKitabah!();
              },
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                decoration: BoxDecoration(
                  color: cardBg,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: border),
                  boxShadow: isDark
                      ? null
                      : [
                          BoxShadow(
                            color: const Color(0xFF0F172A)
                                .withValues(alpha: 0.04),
                            blurRadius: 10,
                            offset: const Offset(0, 4),
                          ),
                        ],
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Text('✍️', style: TextStyle(fontSize: 18)),
                    const SizedBox(width: 7),
                    Flexible(
                      child: Text(
                        isId ? 'Tulis Kitabah' : 'Writing Drill',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: ink,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        if (widget.onOpenKitabah != null && widget.onAddTarget != null)
          const SizedBox(width: 10),
        if (widget.onAddTarget != null)
          Expanded(
            child: _BouncyTapWrapper(
              onTap: () {
                HapticFeedback.lightImpact();
                widget.onAddTarget!();
              },
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                decoration: BoxDecoration(
                  color: cardBg,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: border),
                  boxShadow: isDark
                      ? null
                      : [
                          BoxShadow(
                            color: const Color(0xFF0F172A)
                                .withValues(alpha: 0.04),
                            blurRadius: 10,
                            offset: const Offset(0, 4),
                          ),
                        ],
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Text('➕', style: TextStyle(fontSize: 16)),
                    const SizedBox(width: 7),
                    Flexible(
                      child: Text(
                        isId ? 'Tambah Target' : 'Add Target',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: ink,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w800,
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

/// Springy press-and-release animation wrapper that gives stage cards a fun tactile bounce.
class _BouncyTapWrapper extends StatefulWidget {
  final Widget child;
  final VoidCallback onTap;

  const _BouncyTapWrapper({
    required this.child,
    required this.onTap,
  });

  @override
  State<_BouncyTapWrapper> createState() => _BouncyTapWrapperState();
}

class _BouncyTapWrapperState extends State<_BouncyTapWrapper> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => setState(() => _pressed = true),
      onTapUp: (_) {
        setState(() => _pressed = false);
        widget.onTap();
      },
      onTapCancel: () => setState(() => _pressed = false),
      child: AnimatedScale(
        scale: _pressed ? 0.96 : 1.0,
        duration: const Duration(milliseconds: 120),
        curve: Curves.easeOutBack,
        child: widget.child,
      ),
    );
  }
}

/// Paints gentle twinkling stars & floating bubbles inside the Hero banner.
class _SparkleSkyPainter extends CustomPainter {
  final double phase;

  const _SparkleSkyPainter({required this.phase});

  @override
  void paint(Canvas canvas, Size size) {
    final bubblePaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.08)
      ..style = PaintingStyle.fill;

    // Soft decorative circles
    canvas.drawCircle(
      Offset(size.width * 0.88, size.height * 0.22 + math.sin(phase) * 4),
      42,
      bubblePaint,
    );
    canvas.drawCircle(
      Offset(size.width * 0.14, size.height * 0.84 + math.cos(phase) * 3),
      28,
      bubblePaint,
    );

    // 4-point twinkling stars
    final stars = <(double x, double y, double r, double offset)>[
      (0.76, 0.18, 6.5, 0.0),
      (0.92, 0.48, 5.0, 1.4),
      (0.64, 0.26, 4.0, 2.7),
      (0.84, 0.72, 4.5, 4.1),
      (0.32, 0.14, 3.8, 0.9),
    ];

    for (final s in stars) {
      final twinkle = 0.45 + 0.55 * (0.5 + 0.5 * math.sin(phase + s.$4));
      final p = Paint()
        ..color = const Color(0xFFFEF08A).withValues(alpha: 0.85 * twinkle)
        ..style = PaintingStyle.fill;
      _drawFourPointStar(
        canvas,
        Offset(size.width * s.$1, size.height * s.$2),
        s.$3 * (0.75 + 0.25 * twinkle),
        p,
      );
    }
  }

  void _drawFourPointStar(
      Canvas canvas, Offset center, double radius, Paint paint) {
    final inner = radius * 0.32;
    final path = Path()
      ..moveTo(center.dx, center.dy - radius)
      ..lineTo(center.dx + inner, center.dy - inner)
      ..lineTo(center.dx + radius, center.dy)
      ..lineTo(center.dx + inner, center.dy + inner)
      ..lineTo(center.dx, center.dy + radius)
      ..lineTo(center.dx - inner, center.dy + inner)
      ..lineTo(center.dx - radius, center.dy)
      ..lineTo(center.dx - inner, center.dy - inner)
      ..close();
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant _SparkleSkyPainter oldDelegate) =>
      oldDelegate.phase != phase;
}

/// Paints a smooth gradient vertical rail connecting two Stage nodes,
/// with a traveling glowing orb when active.
class _StageConnectorPainter extends CustomPainter {
  final Color topColor;
  final Color bottomColor;
  final double progress;
  final bool active;

  const _StageConnectorPainter({
    required this.topColor,
    required this.bottomColor,
    required this.progress,
    required this.active,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width / 2;
    final rect = Rect.fromLTWH(cx - 2, 0, 4, size.height);
    final linePaint = Paint()
      ..shader = LinearGradient(
        colors: [
          topColor.withValues(alpha: active ? 0.70 : 0.28),
          bottomColor.withValues(alpha: active ? 0.70 : 0.28),
        ],
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
      ).createShader(rect)
      ..strokeWidth = 3.5
      ..strokeCap = StrokeCap.round;

    // Dashed playful trail
    const dashLen = 6.0;
    const gapLen = 5.0;
    double y = 2;
    while (y < size.height - 2) {
      final nextY = math.min(y + dashLen, size.height - 2);
      canvas.drawLine(Offset(cx, y), Offset(cx, nextY), linePaint);
      y += dashLen + gapLen;
    }

    // Traveling glowing sparkle dot on active connector
    if (active && size.height > 12) {
      final dotY = 4 + (size.height - 8) * progress;
      final dotColor = Color.lerp(topColor, bottomColor, progress) ?? topColor;
      canvas.drawCircle(
        Offset(cx, dotY),
        6,
        Paint()..color = dotColor.withValues(alpha: 0.28),
      );
      canvas.drawCircle(
        Offset(cx, dotY),
        3.2,
        Paint()..color = Colors.white,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _StageConnectorPainter oldDelegate) =>
      oldDelegate.progress != progress || oldDelegate.active != active;
}
