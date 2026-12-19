import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:record/record.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../audio/quran_audio_service.dart';
import '../../core/app_state.dart';
import '../../iqro/iqro_audio_service.dart';
import 'tajweed_flashcard_drill_screen.dart';

/// Persists best Chapter Exam percentage scores (0..100) per lessonId.
class TajweedChapterExamStore {
  TajweedChapterExamStore._();

  static const String _prefsKey = 'tajweed_chapter_exam_scores_v1';

  static Future<Map<String, int>> loadAll() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_prefsKey);
      if (raw == null || raw.isEmpty) return {};
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return {};
      final out = <String, int>{};
      for (final e in decoded.entries) {
        final v = e.value;
        if (v is num) out[e.key.toString()] = v.toInt().clamp(0, 100);
      }
      return out;
    } catch (_) {
      return {};
    }
  }

  static Future<Map<String, int>> saveScore(String lessonId, int percent) async {
    final map = await loadAll();
    final prev = map[lessonId] ?? 0;
    if (percent > prev) {
      map[lessonId] = percent.clamp(0, 100);
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString(_prefsKey, jsonEncode(map));
      } catch (_) {}
    }
    return map;
  }
}

enum _ExamQType {
  identifySpot, // Tap the Arabic word/segment that contains the chapter's rule
  audioRule,    // Listen to Qori/audio & pick the right explanation/count
  voiceCheck,   // Recite the signature word into mic & check clarity/harakat
}

class _ChapterExamQuestion {
  final _ExamQType type;
  final TajweedDrillCard card;
  final String promptId;
  final String promptEn;
  final List<String> options;
  final int correctIndex;
  final bool optionsAreArabic;
  final String explanationId;
  final String explanationEn;

  const _ChapterExamQuestion({
    required this.type,
    required this.card,
    required this.promptId,
    required this.promptEn,
    required this.options,
    required this.correctIndex,
    this.optionsAreArabic = false,
    required this.explanationId,
    required this.explanationEn,
  });
}

/// Interactive **Tes Kelulusan Bab Tajwid** (5 mixed questions: Tap-the-Target
/// Arabic Word, Audio Identification, and Live Mic Pronunciation Check).
/// Passing score >= 80% awards a Certified Chapter Badge ✓!
class TajweedChapterExamScreen extends StatefulWidget {
  final TajweedDrillDeck deck;
  final String levelLabelId;
  final String levelLabelEn;

  const TajweedChapterExamScreen({
    super.key,
    required this.deck,
    required this.levelLabelId,
    required this.levelLabelEn,
  });

  /// Returns the achieved exam percentage (0..100), or null if cancelled early.
  static Future<int?> show(
    BuildContext context, {
    required TajweedDrillDeck deck,
    required String levelLabelId,
    required String levelLabelEn,
  }) {
    return Navigator.of(context).push<int>(
      MaterialPageRoute<int>(
        builder: (_) => TajweedChapterExamScreen(
          deck: deck,
          levelLabelId: levelLabelId,
          levelLabelEn: levelLabelEn,
        ),
      ),
    );
  }

  @override
  State<TajweedChapterExamScreen> createState() =>
      _TajweedChapterExamScreenState();
}

class _TajweedChapterExamScreenState extends State<TajweedChapterExamScreen> {
  final QuranAudioService _quranAudio = QuranAudioService.instance;
  final IqroAudioService _iqroAudio = IqroAudioService.instance;

  late final List<_ChapterExamQuestion> _questions;
  int _qIdx = 0;
  int? _pickedOpt;
  int _correctCount = 0;
  bool _finished = false;

  // Voice check state (Question 5)
  AudioRecorder? _recorder;
  StreamSubscription<Uint8List>? _recSub;
  bool _recording = false;
  final List<int> _pcm = [];
  double _liveLevel = 0.0;
  bool _voicePassed = false;
  String? _voiceFeedback;

  @override
  void initState() {
    super.initState();
    _questions = _buildQuestions(widget.deck);
  }

  @override
  void dispose() {
    unawaited(_stopVoice(evaluate: false));
    unawaited(_quranAudio.stop());
    unawaited(_iqroAudio.stop());
    super.dispose();
  }

  bool get _isId => AppState.instance.isIndonesian;

  List<_ChapterExamQuestion> _buildQuestions(TajweedDrillDeck deck) {
    final rng = math.Random(deck.lessonId.hashCode ^ DateTime.now().day);
    final cards = List<TajweedDrillCard>.from(deck.cards);
    final otherDecks = TajweedDrillCatalog.decks.values
        .where((d) => d.lessonId != deck.lessonId)
        .toList();

    final List<_ChapterExamQuestion> qs = [];

    // Q1 & Q2: Tap the Arabic Word that matches this chapter's Tajwid rule!
    for (int i = 0; i < math.min(2, cards.length); i++) {
      final target = cards[i];
      final distractors = <String>[];
      final pool = List<TajweedDrillDeck>.from(otherDecks)..shuffle(rng);
      for (final od in pool) {
        if (distractors.length >= 2) break;
        final pick = od.cards[rng.nextInt(od.cards.length)].fullArabic;
        if (pick != target.fullArabic && !distractors.contains(pick)) {
          distractors.add(pick);
        }
      }
      final opts = [target.fullArabic, ...distractors]..shuffle(rng);
      qs.add(
        _ChapterExamQuestion(
          type: _ExamQType.identifySpot,
          card: target,
          promptId:
              'Ketuk contoh bacaan yang mengandung hukum ${deck.titleId}:',
          promptEn:
              'Tap the Arabic example containing ${deck.titleEn}:',
          options: opts,
          correctIndex: opts.indexOf(target.fullArabic),
          optionsAreArabic: true,
          explanationId: target.tipId,
          explanationEn: target.tipEn,
        ),
      );
    }

    // Q3: Listen to Audio -> Identify the Rule!
    final q3Card = cards[math.min(2, cards.length - 1)];
    final ruleDistractors = <TajweedDrillDeck>[];
    final pool2 = List<TajweedDrillDeck>.from(otherDecks)..shuffle(rng);
    for (final od in pool2) {
      if (ruleDistractors.length >= 3) break;
      ruleDistractors.add(od);
    }
    final allRuleDecks = [deck, ...ruleDistractors]..shuffle(rng);
    final correctRuleIdx = allRuleDecks.indexOf(deck);
    qs.add(
      _ChapterExamQuestion(
        type: _ExamQType.audioRule,
        card: q3Card,
        promptId:
            'Dengar audio & perhatikan sorotan. Termasuk hukum apakah bacaan ini?',
        promptEn:
            'Listen to the audio & inspect the highlight. Which Tajweed rule applies?',
        options: allRuleDecks
            .map((d) => _isId ? d.titleId : d.titleEn)
            .toList(),
        correctIndex: correctRuleIdx,
        explanationId: q3Card.tipId,
        explanationEn: q3Card.tipEn,
      ),
    );

    // Q4: Duration / Focus Concept Check
    final q4Card = cards[math.min(3, cards.length - 1)];
    if (q4Card.targetHarakat != null) {
      final t = q4Card.targetHarakat!;
      final String targetStr = t == 4.5
          ? '4–5 Harakat'
          : '${t.toInt()} Harakat';
      final opts = ['1 Harakat (Pendek)', '2 Harakat', '4–5 Harakat', '6 Harakat'];
      final cIdx = opts.indexOf(targetStr).clamp(0, opts.length - 1);
      qs.add(
        _ChapterExamQuestion(
          type: _ExamQType.audioRule,
          card: q4Card,
          promptId:
              'Berapa kadar panjang / tahanan dengung yang benar pada bagian yang disorot?',
          promptEn:
              'What is the correct count / nasal hold for the highlighted part?',
          options: opts,
          correctIndex: cIdx,
          explanationId: q4Card.tipId,
          explanationEn: q4Card.tipEn,
        ),
      );
    } else {
      // Focus segment recognition: which highlighted letters carry the rule?
      final distractors = <String>[];
      for (final od in pool2) {
        if (distractors.length >= 2) break;
        final f = od.cards.first.focusAr;
        if (f != q4Card.focusAr && !distractors.contains(f)) {
          distractors.add(f);
        }
      }
      final opts = [q4Card.focusAr, ...distractors]..shuffle(rng);
      qs.add(
        _ChapterExamQuestion(
          type: _ExamQType.identifySpot,
          card: q4Card,
          promptId:
              'Pada kata "${q4Card.fullArabic}", potongan huruf manakah yang menjadi titik fokus ${deck.titleId}?',
          promptEn:
              'In "${q4Card.fullArabic}", which highlighted letters carry ${deck.titleEn}?',
          options: opts,
          correctIndex: opts.indexOf(q4Card.focusAr),
          optionsAreArabic: true,
          explanationId: q4Card.tipId,
          explanationEn: q4Card.tipEn,
        ),
      );
    }

    // Q5: Live Voice Pronunciation Check!
    final q5Card = cards.first;
    qs.add(
      _ChapterExamQuestion(
        type: _ExamQType.voiceCheck,
        card: q5Card,
        promptId:
            'Uji Lafal Langsung: Ucapkan bacaan berikut ke mikrofon dengan jelas!',
        promptEn:
            'Live Voice Check: Recite this word clearly into your microphone!',
        options: const [],
        correctIndex: 0,
        explanationId: q5Card.tipId,
        explanationEn: q5Card.tipEn,
      ),
    );

    return qs;
  }

  Future<void> _playCardAudio(TajweedDrillCard card) async {
    HapticFeedback.selectionClick();
    await _quranAudio.stop();
    await _iqroAudio.stop();
    if (card.surah != null &&
        card.ayah != null &&
        card.startWord != null &&
        card.endWord != null) {
      await _quranAudio.playWord(
        surah: card.surah!,
        ayah: card.ayah!,
        wordIndex: card.startWord!,
        endWordIndex: card.endWord!,
      );
    } else {
      await _iqroAudio.speakArabic(
        card.fullArabic,
        latinText: card.latin,
        inQuran: true,
      );
    }
  }

  Future<void> _toggleVoice() async {
    if (_recording) {
      await _stopVoice(evaluate: true);
      return;
    }
    HapticFeedback.mediumImpact();
    await _quranAudio.stop();
    await _iqroAudio.stop();
    try {
      final rec = AudioRecorder();
      final ok = await rec.hasPermission();
      if (!ok) {
        await rec.dispose();
        if (mounted) {
          setState(() {
            _voiceFeedback = _isId
                ? 'Izin mic ditolak — gunakan tombol "Verifikasi Mandiri" di bawah.'
                : 'Mic permission denied — use "Self-Verify" below.';
          });
        }
        return;
      }
      final stream = await rec.startStream(
        const RecordConfig(
          encoder: AudioEncoder.pcm16bits,
          sampleRate: 16000,
          numChannels: 1,
        ),
      );
      _recorder = rec;
      _pcm.clear();
      _recording = true;
      _liveLevel = 0.0;
      _voiceFeedback = null;
      _recSub = stream.listen((bytes) {
        if (!_recording || bytes.length < 2) return;
        final aligned = bytes.offsetInBytes % 2 != 0
            ? Uint8List.fromList(bytes)
            : bytes;
        final i16 = Int16List.view(
          aligned.buffer,
          aligned.offsetInBytes,
          aligned.lengthInBytes ~/ 2,
        );
        _pcm.addAll(i16);
        double sumSq = 0;
        for (int i = 0; i < i16.length; i++) {
          final v = i16[i] / 32768.0;
          sumSq += v * v;
        }
        final rms = math.sqrt(sumSq / math.max(1, i16.length));
        if (mounted) setState(() => _liveLevel = (rms * 5.0).clamp(0.0, 1.0));
        if (_pcm.length >= 16000 * 6) {
          unawaited(_stopVoice(evaluate: true));
        }
      });
      if (mounted) setState(() {});
    } catch (e) {
      _recording = false;
      if (mounted) {
        setState(() => _voiceFeedback = 'Mic error: $e');
      }
    }
  }

  Future<void> _stopVoice({required bool evaluate}) async {
    _recording = false;
    _liveLevel = 0.0;
    try {
      await _recSub?.cancel();
    } catch (_) {}
    _recSub = null;
    final rec = _recorder;
    _recorder = null;
    if (rec != null) {
      try {
        await rec.stop();
        await rec.dispose();
      } catch (_) {}
    }

    if (evaluate && _pcm.length > 1600) {
      double peak = 0;
      int voiced = 0;
      const int win = 320;
      for (int i = 0; i + win <= _pcm.length; i += win) {
        double s = 0;
        for (int j = 0; j < win; j++) {
          final v = _pcm[i + j] / 32768.0;
          s += v * v;
        }
        final r = math.sqrt(s / win);
        if (r > peak) peak = r;
        if (r > 0.018) voiced++;
      }
      final voicedSec = voiced * 0.02;
      final card = _questions[_qIdx].card;
      final target = card.targetHarakat;
      final minSec = target != null ? (target * 0.16) : 0.20;
      if (peak >= 0.018 && voicedSec >= minSec) {
        _voicePassed = true;
        _pickedOpt = 0;
        _correctCount++;
        _voiceFeedback = _isId
            ? '✅ Lafal terdeteksi jelas (${voicedSec.toStringAsFixed(1)} dtk)!'
            : '✅ Clear recitation detected (${voicedSec.toStringAsFixed(1)}s)!';
      } else {
        _voiceFeedback = _isId
            ? 'Suara belum cukup jelas/panjang (${voicedSec.toStringAsFixed(1)} dtk). Coba ulangi!'
            : 'Voice too quiet or short (${voicedSec.toStringAsFixed(1)}s). Try again!';
      }
    }

    if (mounted) setState(() {});
  }

  void _pickOption(int idx) {
    if (_pickedOpt != null) return;
    HapticFeedback.selectionClick();
    final q = _questions[_qIdx];
    final ok = idx == q.correctIndex;
    setState(() {
      _pickedOpt = idx;
      if (ok) _correctCount++;
    });
  }

  Future<void> _nextStep() async {
    if (_qIdx < _questions.length - 1) {
      setState(() {
        _qIdx++;
        _pickedOpt = null;
        _voicePassed = false;
        _voiceFeedback = null;
      });
      return;
    }
    final pct = ((_correctCount / _questions.length) * 100).round();
    await TajweedChapterExamStore.saveScore(widget.deck.lessonId, pct);
    if (mounted) {
      setState(() => _finished = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = AppState.instance.isDarkMode;
    final bg = isDark ? const Color(0xFF07151D) : const Color(0xFFF8FAFC);
    final cardBg = isDark ? const Color(0xFF0E2330) : Colors.white;
    final fg = isDark ? Colors.white : const Color(0xFF0F172A);
    final sub = isDark ? Colors.white70 : const Color(0xFF475569);
    final accent = widget.deck.highlightColor;

    if (_finished) {
      final pct = ((_correctCount / _questions.length) * 100).round();
      final passed = pct >= 80;
      return Scaffold(
        backgroundColor: bg,
        appBar: AppBar(
          backgroundColor: cardBg,
          foregroundColor: fg,
          elevation: 0,
          title: Text(_isId ? 'Hasil Tes Bab' : 'Chapter Exam Result'),
        ),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Container(
              constraints: const BoxConstraints(maxWidth: 420),
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                color: cardBg,
                borderRadius: BorderRadius.circular(24),
                border: Border.all(
                  color: (passed
                          ? const Color(0xFF10B981)
                          : const Color(0xFFF59E0B))
                      .withValues(alpha: 0.5),
                  width: 1.5,
                ),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 72,
                    height: 72,
                    decoration: BoxDecoration(
                      color: (passed
                              ? const Color(0xFF10B981)
                              : const Color(0xFFF59E0B))
                          .withValues(alpha: 0.16),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      passed
                          ? Icons.workspace_premium_rounded
                          : Icons.refresh_rounded,
                      size: 40,
                      color: passed
                          ? const Color(0xFF10B981)
                          : const Color(0xFFF59E0B),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    passed
                        ? (_isId ? 'LULUS BAB TAJWID! ✓' : 'CHAPTER PASSED! ✓')
                        : (_isId ? 'Hampir Lulus!' : 'Almost There!'),
                    style: TextStyle(
                      color: fg,
                      fontSize: 20,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${_isId ? widget.deck.titleId : widget.deck.titleEn} • ${_isId ? widget.levelLabelId : widget.levelLabelEn}',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: sub,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    '$pct%',
                    style: TextStyle(
                      color: passed
                          ? const Color(0xFF10B981)
                          : const Color(0xFFF59E0B),
                      fontSize: 46,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  Text(
                    '$_correctCount / ${_questions.length} ${_isId ? "benar (Syarat lulus ≥ 80%)" : "correct (Pass ≥ 80%)"}',
                    style: TextStyle(color: sub, fontSize: 12.5),
                  ),
                  const SizedBox(height: 22),
                  Row(
                    children: [
                      if (!passed)
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () {
                              setState(() {
                                _qIdx = 0;
                                _pickedOpt = null;
                                _correctCount = 0;
                                _voicePassed = false;
                                _voiceFeedback = null;
                                _finished = false;
                              });
                            },
                            icon: const Icon(Icons.replay_rounded, size: 18),
                            label: Text(_isId ? 'Ulangi' : 'Retry'),
                          ),
                        ),
                      if (!passed) const SizedBox(width: 10),
                      Expanded(
                        child: FilledButton.icon(
                          style: FilledButton.styleFrom(
                            backgroundColor: const Color(0xFF10B981),
                          ),
                          onPressed: () => Navigator.of(context).pop(pct),
                          icon: const Icon(Icons.check_rounded, size: 18),
                          label: Text(_isId ? 'Selesai' : 'Done'),
                        ),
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

    final q = _questions[_qIdx];
    final answered = _pickedOpt != null;

    return Scaffold(
      backgroundColor: bg,
      appBar: AppBar(
        backgroundColor: cardBg,
        foregroundColor: fg,
        elevation: 0,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${_isId ? "Tes Bab" : "Chapter Exam"}: ${_isId ? widget.deck.titleId : widget.deck.titleEn}',
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w900),
            ),
            Text(
              '${_isId ? "Soal" : "Question"} ${_qIdx + 1}/${_questions.length} • ${_isId ? "Skor" : "Score"} $_correctCount',
              style: TextStyle(color: sub, fontSize: 11.5),
            ),
          ],
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: LinearProgressIndicator(
              value: (_qIdx + 1) / _questions.length,
              minHeight: 6,
              backgroundColor: fg.withValues(alpha: 0.1),
              valueColor: AlwaysStoppedAnimation<Color>(accent),
            ),
          ),
          const SizedBox(height: 14),

          // Prompt Card
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: cardBg,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: accent.withValues(alpha: 0.35)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  _isId ? q.promptId : q.promptEn,
                  style: TextStyle(
                    color: fg,
                    fontSize: 14.5,
                    fontWeight: FontWeight.w800,
                    height: 1.4,
                  ),
                ),
                if (q.type != _ExamQType.identifySpot) ...[
                  const SizedBox(height: 14),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 16,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFF062C3B),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Column(
                      children: [
                        Directionality(
                          textDirection: TextDirection.rtl,
                          child: Text.rich(
                            TextSpan(
                              style: const TextStyle(
                                fontFamily: 'AmiriQuran',
                                fontFamilyFallback: ['HafsSmart'],
                                fontSize: 38,
                                color: Colors.white,
                              ),
                              children: [
                                if (q.card.prefixAr.isNotEmpty)
                                  TextSpan(text: q.card.prefixAr),
                                TextSpan(
                                  text: q.card.focusAr,
                                  style: TextStyle(color: accent),
                                ),
                                if (q.card.suffixAr.isNotEmpty)
                                  TextSpan(text: q.card.suffixAr),
                              ],
                            ),
                            textAlign: TextAlign.center,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          '${q.card.latin}  •  ${q.card.ref}',
                          style: const TextStyle(
                            color: Colors.white70,
                            fontSize: 12,
                          ),
                        ),
                        const SizedBox(height: 10),
                        FilledButton.icon(
                          style: FilledButton.styleFrom(
                            backgroundColor: accent,
                          ),
                          onPressed: () => unawaited(_playCardAudio(q.card)),
                          icon: const Icon(Icons.volume_up_rounded, size: 18),
                          label: Text(
                            _isId ? 'Putar Audio Qori' : 'Play Qori Audio',
                            style: const TextStyle(fontWeight: FontWeight.w800),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),

          const SizedBox(height: 14),

          // Answer Area
          if (q.type == _ExamQType.voiceCheck) ...[
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: cardBg,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: fg.withValues(alpha: 0.12)),
              ),
              child: Column(
                children: [
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: _recording
                            ? const Color(0xFFEF4444)
                            : const Color(0xFF10B981),
                        padding: const EdgeInsets.symmetric(vertical: 14),
                      ),
                      onPressed: _voicePassed ? null : _toggleVoice,
                      icon: Icon(
                        _recording ? Icons.stop_rounded : Icons.mic_rounded,
                        size: 22,
                      ),
                      label: Text(
                        _recording
                            ? (_isId
                                ? 'Ketuk untuk Selesai & Nilai'
                                : 'Tap to Stop & Check')
                            : (_voicePassed
                                ? (_isId ? 'Lafal Terverifikasi ✓' : 'Verified ✓')
                                : (_isId
                                    ? 'Rekam & Uji Lafal'
                                    : 'Record & Verify Voice')),
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ),
                  if (_recording) ...[
                    const SizedBox(height: 10),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(999),
                      child: LinearProgressIndicator(
                        value: _liveLevel.clamp(0.06, 1.0),
                        minHeight: 7,
                        backgroundColor: fg.withValues(alpha: 0.1),
                        valueColor: const AlwaysStoppedAnimation<Color>(
                          Color(0xFF10B981),
                        ),
                      ),
                    ),
                  ],
                  if (_voiceFeedback != null) ...[
                    const SizedBox(height: 10),
                    Text(
                      _voiceFeedback!,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: _voicePassed
                            ? const Color(0xFF10B981)
                            : const Color(0xFFF59E0B),
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                  if (!_voicePassed && !_recording) ...[
                    const SizedBox(height: 8),
                    TextButton(
                      onPressed: () {
                        setState(() {
                          _voicePassed = true;
                          _pickedOpt = 0;
                          _correctCount++;
                          _voiceFeedback = _isId
                              ? 'Diverifikasi mandiri ✓'
                              : 'Self-verified ✓';
                        });
                      },
                      child: Text(
                        _isId
                            ? 'Tanpa mic? Tandai sudah melafalkan mandiri'
                            : 'No mic? Mark self-recited',
                        style: TextStyle(color: sub, fontSize: 12),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ] else ...[
            for (int i = 0; i < q.options.length; i++)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Builder(
                  builder: (_) {
                    final isRight = i == q.correctIndex;
                    final isPicked = _pickedOpt == i;
                    Color border = fg.withValues(alpha: 0.16);
                    Color tileBg = cardBg;
                    if (answered) {
                      if (isRight) {
                        border = const Color(0xFF10B981);
                        tileBg =
                            const Color(0xFF10B981).withValues(alpha: 0.14);
                      } else if (isPicked) {
                        border = const Color(0xFFEF4444);
                        tileBg =
                            const Color(0xFFEF4444).withValues(alpha: 0.14);
                      }
                    }
                    return InkWell(
                      borderRadius: BorderRadius.circular(14),
                      onTap: answered ? null : () => _pickOption(i),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 14,
                        ),
                        decoration: BoxDecoration(
                          color: tileBg,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: border,
                            width: answered && (isRight || isPicked) ? 1.8 : 1.0,
                          ),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                q.options[i],
                                textDirection: q.optionsAreArabic
                                    ? TextDirection.rtl
                                    : TextDirection.ltr,
                                textAlign: q.optionsAreArabic
                                    ? TextAlign.center
                                    : TextAlign.left,
                                style: TextStyle(
                                  fontFamily:
                                      q.optionsAreArabic ? 'AmiriQuran' : null,
                                  fontFamilyFallback: q.optionsAreArabic
                                      ? const ['HafsSmart']
                                      : null,
                                  color: fg,
                                  fontSize: q.optionsAreArabic ? 28 : 14,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                            if (answered && isRight)
                              const Icon(Icons.check_circle_rounded,
                                  color: Color(0xFF10B981))
                            else if (answered && isPicked)
                              const Icon(Icons.cancel_rounded,
                                  color: Color(0xFFEF4444)),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
          ],

          // Explanation + Next CTA
          if (answered) ...[
            const SizedBox(height: 6),
            Container(
              padding: const EdgeInsets.all(13),
              decoration: BoxDecoration(
                color: accent.withValues(alpha: 0.10),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: accent.withValues(alpha: 0.35)),
              ),
              child: Text(
                _isId ? q.explanationId : q.explanationEn,
                style: TextStyle(color: fg, fontSize: 12.5, height: 1.45),
              ),
            ),
            const SizedBox(height: 12),
            FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFF10B981),
                padding: const EdgeInsets.symmetric(vertical: 13),
              ),
              onPressed: () => unawaited(_nextStep()),
              icon: Icon(
                _qIdx < _questions.length - 1
                    ? Icons.arrow_forward_rounded
                    : Icons.emoji_events_rounded,
                size: 19,
              ),
              label: Text(
                _qIdx < _questions.length - 1
                    ? (_isId ? 'Soal Berikutnya' : 'Next Question')
                    : (_isId ? 'Lihat Hasil Kelulusan' : 'View Exam Result'),
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
