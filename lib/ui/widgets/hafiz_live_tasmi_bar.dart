import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../audio/quran_audio_service.dart';
import '../../core/app_state.dart';
import '../../core/hafiz_program_service.dart';
import '../../core/highlighting_controller.dart';

/// Compact live **AI Blur Tasmi' Verification Pill** shown at the top of
/// [TrackingScreen] whenever the user is in Blur Hafalan mode on today's
/// Program Hafiz mission Surah.
///
/// Tracks real-time ASR word accuracy across `mission.startAyah..mission.endAyah`,
/// provides **Auto-Talqin "Bisikan 2 Kata"** (automatic or 1-tap 2-word whisper
/// via Al-Husary when stuck in silence), and lets the user seal Step 3
/// (`Setor Tasmi' AI`) with 1 tap!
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
  // Default OFF: Auto-Talqin only runs when user explicitly enables it
  bool _autoTalqinEnabled = false;
  String? _whisperedSnippet;

  int _lastObservedReadWords = -1;
  DateTime _lastProgressAt = DateTime.now();
  DateTime _lastAutoWhisperAt = DateTime.fromMillisecondsSinceEpoch(0);
  Timer? _silenceWatchdog;

  @override
  void initState() {
    super.initState();
    _silenceWatchdog = Timer.periodic(
      const Duration(seconds: 1),
      (_) => _checkAutoTalqinSilence(),
    );
  }

  @override
  void dispose() {
    _silenceWatchdog?.cancel();
    super.dispose();
  }

  ({int surah, int ayah, int wordIndex, int endWordIndex, String snippet})?
      _nextUnreadTwoWords(TodayHafizMission mission) {
    for (int a = mission.startAyah; a <= mission.endAyah; a++) {
      final verse = widget.controller.repository.getVerse(mission.surah, a);
      if (verse == null || verse.uthmaniWords.isEmpty) continue;
      final wCount = verse.uthmaniWords.length;
      for (int w = 0; w < wCount; w++) {
        if (!widget.controller.isWordRead(a, w, surah: mission.surah)) {
          final endW = math.min(wCount - 1, w + 1);
          final snippet = verse.uthmaniWords.sublist(w, endW + 1).join(' ');
          return (
            surah: mission.surah,
            ayah: a,
            wordIndex: w,
            endWordIndex: endW,
            snippet: snippet,
          );
        }
      }
    }
    return null;
  }

  void _checkAutoTalqinSilence() {
    if (!mounted || _dismissed || !_autoTalqinEnabled) return;
    if (QuranAudioService.instance.isPlaying ||
        QuranAudioService.instance.isBuffering) {
      return;
    }
    final prog = HafizProgramService.instance;
    if (!prog.isEnrolled) return;
    final mission = prog.todayMission;
    if (mission.tasmiDone || widget.controller.targetSurah != mission.surah) {
      return;
    }
    if (widget.controller.activeSource != RecitationSource.localAsr) return;

    final stats = _computeMissionStats(mission);
    if (stats.readWords <= 0 || stats.readWords >= stats.totalWords) return;

    final now = DateTime.now();
    if (stats.readWords != _lastObservedReadWords) {
      _lastObservedReadWords = stats.readWords;
      _lastProgressAt = now;
      return;
    }
    // If reciter stays silent > 4.5s mid-recitation and we haven't whispered in 7s:
    if (now.difference(_lastProgressAt).inMilliseconds >= 4500 &&
        now.difference(_lastAutoWhisperAt).inMilliseconds >= 7000) {
      _lastAutoWhisperAt = now;
      unawaited(_whisperNextTwoWords(mission));
    }
  }

  Future<void> _whisperNextTwoWords(TodayHafizMission mission) async {
    final next = _nextUnreadTwoWords(mission);
    if (next == null) return;
    HapticFeedback.selectionClick();
    if (mounted) {
      setState(() => _whisperedSnippet = next.snippet);
    }
    await QuranAudioService.instance.playWord(
      surah: next.surah,
      ayah: next.ayah,
      wordIndex: next.wordIndex,
      endWordIndex: next.endWordIndex,
    );
    Future<void>.delayed(const Duration(seconds: 3), () {
      if (mounted && _whisperedSnippet == next.snippet) {
        setState(() => _whisperedSnippet = null);
      }
    });
  }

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
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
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
                        // 1-Tap Bisik 2 Kata (Auto-Talqin)
                        Tooltip(
                          message: isId
                              ? 'Bisik 2 kata berikutnya (Talqin)'
                              : 'Whisper next 2 words (Talqin)',
                          child: InkWell(
                            borderRadius: BorderRadius.circular(8),
                            onTap: () =>
                                unawaited(_whisperNextTwoWords(mission)),
                            onLongPress: () {
                              final bool next = !_autoTalqinEnabled;
                              setState(() {
                                _autoTalqinEnabled = next;
                                if (!next) {
                                  _whisperedSnippet = null;
                                } else {
                                  _lastProgressAt = DateTime.now();
                                }
                              });
                              if (!next) {
                                unawaited(QuranAudioService.instance.stop());
                              }
                            },
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 7, vertical: 5),
                              decoration: BoxDecoration(
                                color: const Color(0xFFF59E0B)
                                    .withValues(alpha: 0.18),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                  color: const Color(0xFFF59E0B)
                                      .withValues(alpha: 0.55),
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    _autoTalqinEnabled
                                        ? Icons.record_voice_over_rounded
                                        : Icons.voice_over_off_rounded,
                                    color: const Color(0xFFFDE68A),
                                    size: 13.5,
                                  ),
                                  const SizedBox(width: 4),
                                  Text(
                                    isId ? 'Bisik 2' : 'Hint 2',
                                    style: const TextStyle(
                                      color: Color(0xFFFDE68A),
                                      fontSize: 10,
                                      fontWeight: FontWeight.w900,
                                    ),
                                  ),
                                ],
                              ),
                            ),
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
                                    final msg =
                                        await prog.recordTodayTasmiResult(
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
                    if (_whisperedSnippet != null &&
                        _whisperedSnippet!.isNotEmpty) ...[
                      const SizedBox(height: 5),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(
                          color:
                              const Color(0xFFF59E0B).withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Directionality(
                          textDirection: TextDirection.rtl,
                          child: Text(
                            '🔊 $_whisperedSnippet ...',
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontFamily: 'HafsSmart',
                              fontSize: 19,
                              color: Color(0xFFFDE68A),
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),
                    ],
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
