import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/app_state.dart';
import '../../core/hafiz_program_service.dart';
import '../../core/highlighting_controller.dart';

/// Compact live **AI Blur Tasmi' Verification Pill** shown at the top of
/// [TrackingScreen] whenever the user is in Blur Hafalan mode on today's
/// Program Hafiz mission Surah.
///
/// Tracks real-time ASR word accuracy across `mission.startAyah..mission.endAyah`
/// and lets the user seal Step 3 (`Setor Tasmi' AI`) with 1 tap!
class HafizLiveTasmiBar extends StatefulWidget {
  final HighlightingController controller;

  const HafizLiveTasmiBar({
    super.key,
    required this.controller,
  });

  @override
  State<HafizLiveTasmiBar> createState() => _HafizLiveTasmiBarState();
}

class _HafizLiveTasmiBarState extends State<HafizLiveTasmiBar> {
  bool _dismissed = false;
  bool _submitting = false;

  ({
    int totalWords,
    int readWords,
    int greenWords,
    int yellowWords,
    int redWords,
    int scorePercent,
  }) _computeMissionStats(TodayHafizMission mission) {
    int total = 0;
    int read = 0;
    int green = 0;
    int yellow = 0;
    int red = 0;

    for (int a = mission.startAyah; a <= mission.endAyah; a++) {
      final verse = widget.controller.repository.getVerse(mission.surah, a);
      if (verse == null) continue;
      final wCount = verse.uthmaniWords.length;
      for (int w = 0; w < wCount; w++) {
        total++;
        if (widget.controller.isWordRead(a, w, surah: mission.surah)) {
          read++;
          if (widget.controller.isWordGreen(a, w, surah: mission.surah)) {
            green++;
          } else if (widget.controller
              .isWordYellow(a, w, surah: mission.surah)) {
            yellow++;
          } else if (widget.controller.isWordRed(a, w, surah: mission.surah)) {
            red++;
          }
        }
      }
    }

    int score = 0;
    if (read > 0) {
      final int neutralRead = (read - green - yellow - red).clamp(0, read);
      final double weighted = green * 1.0 + yellow * 0.80 + neutralRead * 0.90;
      score = ((weighted / read) * 100).round().clamp(0, 100);
    }

    return (
      totalWords: total,
      readWords: read,
      greenWords: green,
      yellowWords: yellow,
      redWords: red,
      scorePercent: score,
    );
  }

  String _surahLatin(int surah) {
    final meta = widget.controller.repository.surahMetadata;
    if (surah >= 1 && surah <= meta.length) {
      return meta[surah - 1].surahNameEn;
    }
    return QuranMetadata.getSurahNameEnglish(surah);
  }

  @override
  Widget build(BuildContext context) {
    if (_dismissed) return const SizedBox.shrink();
    final prog = HafizProgramService.instance;

    return ListenableBuilder(
      listenable: Listenable.merge([
        prog,
        widget.controller,
        widget.controller.activeAyah,
      ]),
      builder: (context, _) {
        if (!prog.isEnrolled) return const SizedBox.shrink();
        final mission = prog.todayMission;
        if (mission.tasmiDone) return const SizedBox.shrink();
        if (widget.controller.targetSurah != mission.surah) {
          return const SizedBox.shrink();
        }

        final isId = AppState.instance.isIndonesian;
        final stats = _computeMissionStats(mission);
        final double coverage = stats.totalWords > 0
            ? (stats.readWords / stats.totalWords).clamp(0.0, 1.0)
            : 0.0;
        final bool readyToSubmit =
            stats.totalWords > 0 && (coverage >= 0.72 || stats.readWords >= 8);
        final surahName = _surahLatin(mission.surah);

        return Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: Material(
                color: Colors.transparent,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 11,
                    vertical: 7,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xEB072319),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: (readyToSubmit
                              ? const Color(0xFF10B981)
                              : const Color(0xFF34D399))
                          .withValues(alpha: readyToSubmit ? 0.85 : 0.40),
                      width: 1.2,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.35),
                        blurRadius: 12,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: Row(
                    children: [
                      Icon(
                        readyToSubmit
                            ? Icons.verified_rounded
                            : Icons.mic_rounded,
                        color: readyToSubmit
                            ? const Color(0xFF34D399)
                            : const Color(0xFFFBBF24),
                        size: 18,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              isId
                                  ? 'Setor Misi: $surahName ${mission.startAyah}–${mission.endAyah}'
                                  : 'Mission: $surahName ${mission.startAyah}–${mission.endAyah}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 11.5,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                            Text(
                              stats.readWords > 0
                                  ? (isId
                                      ? '${stats.readWords}/${stats.totalWords} kata • Akurasi AI ${stats.scorePercent}%${stats.redWords > 0 ? " (${stats.redWords} salah)" : ""}'
                                      : '${stats.readWords}/${stats.totalWords} words • AI ${stats.scorePercent}%')
                                  : (isId
                                      ? 'Tekan Mic lalu baca hafalan tanpa melihat mushaf'
                                      : 'Tap Mic and recite from memory'),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: readyToSubmit
                                    ? const Color(0xFF34D399)
                                    : const Color(0xFF94A3B8),
                                fontSize: 10.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (readyToSubmit) ...[
                        const SizedBox(width: 6),
                        FilledButton(
                          style: FilledButton.styleFrom(
                            backgroundColor: const Color(0xFF10B981),
                            foregroundColor: const Color(0xFF022014),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 6,
                            ),
                            minimumSize: Size.zero,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(9),
                            ),
                          ),
                          onPressed: _submitting
                              ? null
                              : () async {
                                  HapticFeedback.mediumImpact();
                                  setState(() => _submitting = true);
                                  final msg = await prog.recordTodayTasmiResult(
                                    stats.scorePercent,
                                    isId: isId,
                                  );
                                  if (mounted) {
                                    setState(() => _submitting = false);
                                    AppState.instance.showBanner(
                                      AppBannerInfo(
                                        id: 'hafiz_live_tasmi_${DateTime.now().millisecondsSinceEpoch}',
                                        messageAr: msg,
                                        messageEn: msg,
                                        messageId: msg,
                                        icon: Icons.verified_rounded,
                                        customDuration:
                                            const Duration(seconds: 4),
                                      ),
                                    );
                                  }
                                },
                          child: Text(
                            isId
                                ? 'Sahkan ${stats.scorePercent}%'
                                : 'Seal ${stats.scorePercent}%',
                            style: const TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ),
                      ],
                      const SizedBox(width: 4),
                      InkWell(
                        borderRadius: BorderRadius.circular(99),
                        onTap: () => setState(() => _dismissed = true),
                        child: const Padding(
                          padding: EdgeInsets.all(3),
                          child: Icon(
                            Icons.close_rounded,
                            color: Colors.white54,
                            size: 16,
                          ),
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
}
