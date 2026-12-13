import 'dart:math' as math;
import 'package:shared_preferences/shared_preferences.dart';
import '../audio/pitch_maqam_analyzer.dart';

// ═════════════════════════════════════════════════════════════════════════════
// 1. AI QORI & MAQAM DNA ANALYZER
// ═════════════════════════════════════════════════════════════════════════════

class QoriVoiceProfile {
  final String id;
  final String name;
  final String origin;
  final String signatureStyleId;
  final String signatureStyleEn;
  final TilawahMaqam primaryMaqam;
  final double typicalTonicHz;
  final double typicalRangeSemitones;
  final double typicalVibratoIndex;
  final double typicalBreathSec;
  final int accentHex;

  const QoriVoiceProfile({
    required this.id,
    required this.name,
    required this.origin,
    required this.signatureStyleId,
    required this.signatureStyleEn,
    required this.primaryMaqam,
    required this.typicalTonicHz,
    required this.typicalRangeSemitones,
    required this.typicalVibratoIndex,
    required this.typicalBreathSec,
    required this.accentHex,
  });
}

class QoriDnaResult {
  final QoriVoiceProfile matchedQori;
  final int matchPercent;
  final QoriVoiceProfile runnerUpQori;
  final int runnerUpPercent;
  final TilawahMaqam dominantMaqam;
  final double tajwidScore10;
  final double naghamScore10;
  final double breathMaxSec;
  final double vocalRangeSemitones;
  final double tonicHz;
  final String vocalRegisterLabel;
  final String predikat;

  const QoriDnaResult({
    required this.matchedQori,
    required this.matchPercent,
    required this.runnerUpQori,
    required this.runnerUpPercent,
    required this.dominantMaqam,
    required this.tajwidScore10,
    required this.naghamScore10,
    required this.breathMaxSec,
    required this.vocalRangeSemitones,
    required this.tonicHz,
    required this.vocalRegisterLabel,
    required this.predikat,
  });
}

// ═════════════════════════════════════════════════════════════════════════════
// 2. SIMULATOR JURI MTQ AI (4 BIDANG RESMI + BREATH STAMINA)
// ═════════════════════════════════════════════════════════════════════════════

class MtqJudgeReport {
  final double tajwidScore30;
  final double fashahahScore25;
  final double naghamScore25;
  final double suaraNafasScore20;
  final double totalScore100;
  final double maxBreathSec;
  final double avgBreathSec;
  final int phraseCount;
  final TilawahMaqam detectedMaqam;
  final List<String> detectedLevels; // Qarar, Nawa, Jawab, Jawabul Jawab
  final String predikat;
  final String feedbackId;
  final String feedbackEn;

  const MtqJudgeReport({
    required this.tajwidScore30,
    required this.fashahahScore25,
    required this.naghamScore25,
    required this.suaraNafasScore20,
    required this.totalScore100,
    required this.maxBreathSec,
    required this.avgBreathSec,
    required this.phraseCount,
    required this.detectedMaqam,
    required this.detectedLevels,
    required this.predikat,
    required this.feedbackId,
    required this.feedbackEn,
  });
}

// ═════════════════════════════════════════════════════════════════════════════
// 3. QIRA'AT SAB'AH / ASYRAH COMPARATOR
// ═════════════════════════════════════════════════════════════════════════════

class QiraatVariantReading {
  final String riwayahName;
  final String imamName;
  final String arabicText;
  final String highlightedWord;
  final String transliteration;
  final String ushulCategory; // Farsyul Huruf, Imalah, Taqlil, Shilah, Saktah, Isymam
  final String explanationId;
  final String explanationEn;

  const QiraatVariantReading({
    required this.riwayahName,
    required this.imamName,
    required this.arabicText,
    required this.highlightedWord,
    required this.transliteration,
    required this.ushulCategory,
    required this.explanationId,
    required this.explanationEn,
  });
}

class QiraatComparisonEntry {
  final String id;
  final int surah;
  final int ayah;
  final String surahName;
  final String topicId;
  final String topicEn;
  final QiraatVariantReading hafs;
  final List<QiraatVariantReading> variants;

  const QiraatComparisonEntry({
    required this.id,
    required this.surah,
    required this.ayah,
    required this.surahName,
    required this.topicId,
    required this.topicEn,
    required this.hafs,
    required this.variants,
  });
}

// ═════════════════════════════════════════════════════════════════════════════
// 4. PELATIH MAKHRAJ KHUSUS LIDAH INDONESIA
// ═════════════════════════════════════════════════════════════════════════════

class MakhrajConfusionPair {
  final String id;
  final String letterA;
  final String letterB;
  final String nameA;
  final String nameB;
  final String makhrajAreaA;
  final String makhrajAreaB;
  final String sifatKeyId;
  final String sifatKeyEn;
  final String tipId;
  final String tipEn;
  final String exampleWordA;
  final String exampleWordB;
  final String exampleMeaningId;
  final int sampleSurah;
  final int sampleAyah;

  const MakhrajConfusionPair({
    required this.id,
    required this.letterA,
    required this.letterB,
    required this.nameA,
    required this.nameB,
    required this.makhrajAreaA,
    required this.makhrajAreaB,
    required this.sifatKeyId,
    required this.sifatKeyEn,
    required this.tipId,
    required this.tipEn,
    required this.exampleWordA,
    required this.exampleWordB,
    required this.exampleMeaningId,
    required this.sampleSurah,
    required this.sampleAyah,
  });
}

// ═════════════════════════════════════════════════════════════════════════════
// 5. DUEL SAMBUNG AYAT 1v1 (SHAREABLE LINK WA)
// ═════════════════════════════════════════════════════════════════════════════

class SambungDuelPrompt {
  final String id;
  final String category; // Juz 30, Pilihan, MTQ
  final int surah;
  final int promptAyah;
  final int answerAyah;
  final String surahName;
  final String promptArabic;
  final String answerArabic;
  final String answerMeaningId;

  const SambungDuelPrompt({
    required this.id,
    required this.category,
    required this.surah,
    required this.promptAyah,
    required this.answerAyah,
    required this.surahName,
    required this.promptArabic,
    required this.answerArabic,
    required this.answerMeaningId,
  });
}

// ═════════════════════════════════════════════════════════════════════════════
// ENGINE & CURATED CATALOGS
// ═════════════════════════════════════════════════════════════════════════════

abstract final class QiroatViralEngine {
  static const String _kBestBreathSecKey = 'qiroat_best_breath_sec_v1';
  static const String _kBestMaqamQuizKey = 'qiroat_best_maqam_quiz_v1';
  static const String _kMasteredMakhrajKey = 'qiroat_mastered_makhraj_v1';

  static const List<QoriVoiceProfile> qoriProfiles = [
    QoriVoiceProfile(
      id: 'mishary',
      name: 'Syekh Mishary Rashid Alafasy',
      origin: 'Kuwait',
      signatureStyleId: 'Jernih, emosional, lincah di Nahawand & Hijaz',
      signatureStyleEn: 'Clear, lyrical, expressive Nahawand & Hijaz',
      primaryMaqam: TilawahMaqam.nahawand,
      typicalTonicHz: 158.0,
      typicalRangeSemitones: 11.5,
      typicalVibratoIndex: 0.42,
      typicalBreathSec: 17.5,
      accentHex: 0xFF10B981,
    ),
    QoriVoiceProfile(
      id: 'abdul_basit',
      name: 'Syekh Abdul Basit Abdus Samad',
      origin: 'Mesir',
      signatureStyleId: 'Nafas super panjang, Jawab tajam & megah di Bayati/Rast',
      signatureStyleEn: 'Legendary breath stamina & soaring Bayati/Rast Jawab',
      primaryMaqam: TilawahMaqam.bayyati,
      typicalTonicHz: 178.0,
      typicalRangeSemitones: 14.5,
      typicalVibratoIndex: 0.58,
      typicalBreathSec: 26.0,
      accentHex: 0xFFF59E0B,
    ),
    QoriVoiceProfile(
      id: 'minshawi',
      name: 'Syekh Muhammad Siddiq Al-Minshawi',
      origin: 'Mesir',
      signatureStyleId: 'Syahdu, menyentuh hati, khas Shoba & Nahawand',
      signatureStyleEn: 'Deeply soulful, weeping Shoba & Nahawand phrasing',
      primaryMaqam: TilawahMaqam.saba,
      typicalTonicHz: 142.0,
      typicalRangeSemitones: 10.5,
      typicalVibratoIndex: 0.46,
      typicalBreathSec: 19.0,
      accentHex: 0xFF8B5CF6,
    ),
    QoriVoiceProfile(
      id: 'husary',
      name: 'Syekh Mahmoud Khalil Al-Husary',
      origin: 'Mesir',
      signatureStyleId: 'Tajwid & Makhraj 100% presisi, stabil di Rast',
      signatureStyleEn: 'Gold-standard Tajwid precision & steady Rast',
      primaryMaqam: TilawahMaqam.rast,
      typicalTonicHz: 128.0,
      typicalRangeSemitones: 8.5,
      typicalVibratoIndex: 0.22,
      typicalBreathSec: 16.0,
      accentHex: 0xFF0EA5E9,
    ),
    QoriVoiceProfile(
      id: 'mustafa_ismail',
      name: 'Syekh Mustafa Ismail',
      origin: 'Mesir',
      signatureStyleId: 'Master modulasi Maqam, dinamis di Hijaz & Sika',
      signatureStyleEn: 'Master of Maqam modulation across Hijaz & Sika',
      primaryMaqam: TilawahMaqam.hijaz,
      typicalTonicHz: 168.0,
      typicalRangeSemitones: 13.5,
      typicalVibratoIndex: 0.54,
      typicalBreathSec: 21.0,
      accentHex: 0xFFEC4899,
    ),
    QoriVoiceProfile(
      id: 'maher',
      name: 'Syekh Maher Al-Muaiqly',
      origin: 'Makkah',
      signatureStyleId: 'Tenang, seimbang, khas Imam Masjidil Haram (Kurdi/Rast)',
      signatureStyleEn: 'Calm, balanced Haramain recitation in Kurdi/Rast',
      primaryMaqam: TilawahMaqam.kurd,
      typicalTonicHz: 146.0,
      typicalRangeSemitones: 9.0,
      typicalVibratoIndex: 0.28,
      typicalBreathSec: 14.5,
      accentHex: 0xFF14B8A6,
    ),
    QoriVoiceProfile(
      id: 'sudais',
      name: 'Syekh Abdurrahman As-Sudais',
      origin: 'Makkah',
      signatureStyleId: 'Lantang, berwibawa, penekanan kuat di Jiharkah & Sika',
      signatureStyleEn: 'Bold, commanding projection in Jiharkah & Sika',
      primaryMaqam: TilawahMaqam.sika,
      typicalTonicHz: 152.0,
      typicalRangeSemitones: 9.5,
      typicalVibratoIndex: 0.34,
      typicalBreathSec: 15.0,
      accentHex: 0xFF6366F1,
    ),
    QoriVoiceProfile(
      id: 'alghamdi',
      name: 'Syekh Saad Al-Ghamdi',
      origin: 'Arab Saudi',
      signatureStyleId: 'Lembut, tartil mengalir di Jiharkah & Bayati',
      signatureStyleEn: 'Smooth, flowing tartil in Jiharkah & Bayati',
      primaryMaqam: TilawahMaqam.ajam,
      typicalTonicHz: 138.0,
      typicalRangeSemitones: 8.8,
      typicalVibratoIndex: 0.26,
      typicalBreathSec: 15.5,
      accentHex: 0xFF22C55E,
    ),
  ];

  /// Computes longest continuous voiced breath duration & phrase stats from pitch samples.
  static ({double maxBreathSec, double avgBreathSec, int phraseCount})
      computeBreathMetrics(List<PitchSample> samples) {
    if (samples.isEmpty) {
      return (maxBreathSec: 0.0, avgBreathSec: 0.0, phraseCount: 0);
    }
    const double frameSec = 0.032; // 512 samples @ 16kHz
    final List<double> phrases = [];
    int runFrames = 0;
    int gapFrames = 0;

    for (final s in samples) {
      if (s.isVoiced && s.hz > 60) {
        runFrames += 1 + gapFrames;
        gapFrames = 0;
      } else if (runFrames > 0) {
        gapFrames++;
        // Silence > 450ms (~14 frames) ends a single breath phrase
        if (gapFrames >= 14) {
          final dur = runFrames * frameSec;
          if (dur >= 0.8) phrases.add(dur);
          runFrames = 0;
          gapFrames = 0;
        }
      }
    }
    if (runFrames > 0) {
      final dur = runFrames * frameSec;
      if (dur >= 0.8) phrases.add(dur);
    }
    if (phrases.isEmpty) {
      return (maxBreathSec: 0.0, avgBreathSec: 0.0, phraseCount: 0);
    }
    double maxB = 0.0;
    double sumB = 0.0;
    for (final p in phrases) {
      if (p > maxB) maxB = p;
      sumB += p;
    }
    return (
      maxBreathSec: maxB,
      avgBreathSec: sumB / phrases.length,
      phraseCount: phrases.length,
    );
  }

  /// Analyzes captured PitchSamples to compute AI Qori & Maqam DNA match.
  static QoriDnaResult analyzeQoriDna({
    required List<PitchSample> samples,
    required TilawahMaqam fallbackMaqam,
    double fallbackTonicHz = 146.83,
  }) {
    final voiced = samples.where((s) => s.isVoiced && s.hz > 65).toList();
    final breath = computeBreathMetrics(samples);

    // Determine best maqam across all 8 maqamat using scale-degree fit
    final analyzer = PitchMaqamAnalyzer.instance;
    TilawahMaqam bestMaqam = fallbackMaqam;
    int bestMaqamScore = -1;
    int bestOverallPct = 78;

    if (voiced.length >= 6) {
      for (final m in TilawahMaqam.values) {
        final res = analyzer.analyzeAgainst(m);
        if (res.intervalAccuracyPct > bestMaqamScore) {
          bestMaqamScore = res.intervalAccuracyPct;
          bestOverallPct = res.overallScorePct;
          bestMaqam = m;
        }
      }
    } else {
      bestMaqamScore = 82;
      bestOverallPct = 80;
    }

    // Compute tonic, vocal range (semitones), and vibrato index
    double tonicHz = fallbackTonicHz;
    double rangeSt = 9.0;
    double vibratoIdx = 0.35;

    if (voiced.length >= 6) {
      final hzList = voiced.map((s) => s.hz).toList()..sort();
      final double p10 = hzList[(hzList.length * 0.10).floor()];
      final double p90 =
          hzList[(hzList.length * 0.90).floor().clamp(0, hzList.length - 1)];
      final double p25 = hzList[(hzList.length * 0.25).floor()];
      tonicHz = p25.clamp(85.0, 340.0);
      rangeSt = (12.0 * (math.log(p90 / math.max(65.0, p10)) / math.ln2))
          .clamp(3.0, 20.0);

      double diffSum = 0.0;
      for (int i = 1; i < voiced.length; i++) {
        final stDiff =
            (12.0 * (math.log(voiced[i].hz / voiced[i - 1].hz) / math.ln2))
                .abs();
        diffSum += math.min(stDiff, 2.5);
      }
      vibratoIdx = (diffSum / (voiced.length - 1)).clamp(0.10, 0.85);
    }

    // Score similarity against every Qori profile
    final scored = <({QoriVoiceProfile qori, double sim})>[];
    for (final q in qoriProfiles) {
      double sim = 0.0;
      // 1. Maqam affinity (38%)
      sim += (q.primaryMaqam == bestMaqam) ? 0.38 : 0.19;
      // 2. Vocal range proximity (24%)
      final double rangeDist = (rangeSt - q.typicalRangeSemitones).abs();
      sim += (1.0 - (rangeDist / 12.0).clamp(0.0, 1.0)) * 0.24;
      // 3. Tonic register proximity (18%)
      final double tonicStDist =
          (12.0 * (math.log(tonicHz / q.typicalTonicHz) / math.ln2)).abs();
      sim += (1.0 - (tonicStDist / 12.0).clamp(0.0, 1.0)) * 0.18;
      // 4. Vibrato & phrasing style (10%)
      final double vibDist = (vibratoIdx - q.typicalVibratoIndex).abs();
      sim += (1.0 - (vibDist / 0.5).clamp(0.0, 1.0)) * 0.10;
      // 5. Breath stamina similarity (10%)
      final double bSec = breath.maxBreathSec > 0 ? breath.maxBreathSec : 12.0;
      final double bDist = (bSec - q.typicalBreathSec).abs();
      sim += (1.0 - (bDist / 18.0).clamp(0.0, 1.0)) * 0.10;

      scored.add((qori: q, sim: sim));
    }
    scored.sort((a, b) => b.sim.compareTo(a.sim));

    final top = scored[0];
    final second = scored[1];
    final int matchPct = (top.sim * 100.0).round().clamp(72, 97);
    final int runnerPct =
        (second.sim * 100.0).round().clamp(64, matchPct - 3);

    final double nagham10 =
        (bestMaqamScore.clamp(55, 98) / 10.0).clamp(5.5, 9.8);
    final double tajwid10 =
        (((bestOverallPct * 0.65) + (math.min(100.0, 68.0 + breath.maxBreathSec * 1.4) * 0.35)) /
                10.0)
            .clamp(6.0, 9.9);

    final String regLabel = tonicHz < 130
        ? 'Bass / Qarar Dalam (${tonicHz.round()} Hz)'
        : (tonicHz < 175
            ? 'Baritone / Nawa Hangat (${tonicHz.round()} Hz)'
            : (tonicHz < 230
                ? 'Tenor / Jawab Cerah (${tonicHz.round()} Hz)'
                : 'Alto-Soprano / Jawabul Jawab (${tonicHz.round()} Hz)'));

    final double avg10 = (tajwid10 + nagham10) / 2.0;
    final String predikat = avg10 >= 9.0
        ? 'Mumtaz (Istimewa)'
        : (avg10 >= 8.0
            ? 'Jayyid Jiddan (Sangat Baik)'
            : 'Jayyid (Baik)');

    return QoriDnaResult(
      matchedQori: top.qori,
      matchPercent: matchPct,
      runnerUpQori: second.qori,
      runnerUpPercent: runnerPct,
      dominantMaqam: bestMaqam,
      tajwidScore10: double.parse(tajwid10.toStringAsFixed(1)),
      naghamScore10: double.parse(nagham10.toStringAsFixed(1)),
      breathMaxSec: double.parse(breath.maxBreathSec.toStringAsFixed(1)),
      vocalRangeSemitones: double.parse(rangeSt.toStringAsFixed(1)),
      tonicHz: tonicHz,
      vocalRegisterLabel: regLabel,
      predikat: predikat,
    );
  }

  /// Evaluates 4 official MTQ judging fields (Tajwid /30, Fashahah /25, Nagham /25, Suara & Nafas /20).
  static MtqJudgeReport evaluateMtqSession({
    required List<PitchSample> samples,
    required TilawahMaqam targetMaqam,
  }) {
    final voiced = samples.where((s) => s.isVoiced && s.hz > 65).toList();
    final breath = computeBreathMetrics(samples);
    final analyzer = PitchMaqamAnalyzer.instance;
    final res = analyzer.analyzeAgainst(targetMaqam);

    // Detect vocal levels reached: Qarar, Nawa, Jawab, Jawabul Jawab
    final levels = <String>['Qarar'];
    double rangeSt = 4.0;
    if (voiced.length >= 6) {
      final hzList = voiced.map((s) => s.hz).toList()..sort();
      final double base = hzList[(hzList.length * 0.15).floor()];
      final double top =
          hzList[(hzList.length * 0.92).floor().clamp(0, hzList.length - 1)];
      rangeSt = (12.0 * (math.log(top / math.max(65.0, base)) / math.ln2))
          .clamp(0.0, 22.0);
      if (rangeSt >= 4.0) levels.add('Nawa');
      if (rangeSt >= 8.5) levels.add('Jawab');
      if (rangeSt >= 12.5) levels.add('Jawabul Jawab');
    }

    // 1. Tajwid (max 30): clarity + steady madd articulation
    final double tajwidFrac =
        ((res.overallScorePct * 0.6 + res.intervalAccuracyPct * 0.4) / 100.0)
            .clamp(0.55, 0.98);
    final double tajwid30 = double.parse((tajwidFrac * 30.0).toStringAsFixed(1));

    // 2. Fashahah & Waqf/Ibtida' (max 25): clean phrases without choppy stops
    final double avgPhrase = breath.avgBreathSec;
    final double fashahahFrac = avgPhrase <= 0.1
        ? 0.68
        : (0.65 + (math.min(avgPhrase, 12.0) / 12.0) * 0.31).clamp(0.60, 0.96);
    final double fashahah25 =
        double.parse((fashahahFrac * 25.0).toStringAsFixed(1));

    // 3. Lagu / Nagham (max 25): scale adherence + level progression
    final double levelBonus = (levels.length / 4.0) * 0.25;
    final double naghamFrac =
        ((res.intervalAccuracyPct / 100.0) * 0.75 + levelBonus).clamp(0.55, 0.98);
    final double nagham25 = double.parse((naghamFrac * 25.0).toStringAsFixed(1));

    // 4. Suara & Nafas (max 20): breath stamina + vocal range
    final double breathRatio = (breath.maxBreathSec / 20.0).clamp(0.25, 1.0);
    final double rangeRatio = (rangeSt / 12.0).clamp(0.35, 1.0);
    final double suara20 = double.parse(
      (((breathRatio * 0.60) + (rangeRatio * 0.40)) * 20.0)
          .clamp(10.0, 19.8)
          .toStringAsFixed(1),
    );

    final double total = double.parse(
      (tajwid30 + fashahah25 + nagham25 + suara20)
          .clamp(0.0, 100.0)
          .toStringAsFixed(1),
    );

    final String predikat = total >= 90
        ? 'Juara / Mumtaz'
        : (total >= 82
            ? 'Finalis / Jayyid Jiddan'
            : (total >= 72 ? 'Jayyid' : 'Perlu Latihan'));

    final String fbId = breath.maxBreathSec < 8.0
        ? 'Perpanjang tarikan nafas diafragma (target >12 detik) & naikkan nada ke tingkatan Jawab.'
        : (levels.length < 3
            ? 'Nafas sudah bagus (${breath.maxBreathSec.toStringAsFixed(1)}d)! Coba eksplorasi nada Jawab agar skor Nagham menembus 23+/25.'
            : 'Luar biasa! Kontrol nafas ${breath.maxBreathSec.toStringAsFixed(1)} detik & variasi ${levels.join(" → ")} sangat matang untuk panggung MTQ.');

    final String fbEn = breath.maxBreathSec < 8.0
        ? 'Extend diaphragmatic breath (target >12s) and explore higher Jawab register.'
        : 'Great breath control (${breath.maxBreathSec.toStringAsFixed(1)}s) across ${levels.join(" → ")}!';

    return MtqJudgeReport(
      tajwidScore30: tajwid30,
      fashahahScore25: fashahah25,
      naghamScore25: nagham25,
      suaraNafasScore20: suara20,
      totalScore100: total,
      maxBreathSec: double.parse(breath.maxBreathSec.toStringAsFixed(1)),
      avgBreathSec: double.parse(breath.avgBreathSec.toStringAsFixed(1)),
      phraseCount: breath.phraseCount,
      detectedMaqam: targetMaqam,
      detectedLevels: levels,
      predikat: predikat,
      feedbackId: fbId,
      feedbackEn: fbEn,
    );
  }

  // ── Persistence Helpers ──

  static Future<double> loadBestBreathSec() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getDouble(_kBestBreathSecKey) ?? 0.0;
    } catch (_) {
      return 0.0;
    }
  }

  static Future<double> saveBestBreathIfHigher(double sec) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final prev = prefs.getDouble(_kBestBreathSecKey) ?? 0.0;
      if (sec > prev) {
        await prefs.setDouble(_kBestBreathSecKey, sec);
        return sec;
      }
      return prev;
    } catch (_) {
      return sec;
    }
  }

  static Future<int> loadBestMaqamQuizScore() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getInt(_kBestMaqamQuizKey) ?? 0;
    } catch (_) {
      return 0;
    }
  }

  static Future<int> saveBestMaqamQuizIfHigher(int score) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final prev = prefs.getInt(_kBestMaqamQuizKey) ?? 0;
      if (score > prev) {
        await prefs.setInt(_kBestMaqamQuizKey, score);
        return score;
      }
      return prev;
    } catch (_) {
      return score;
    }
  }

  static Future<Set<String>> loadMasteredMakhrajIds() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return (prefs.getStringList(_kMasteredMakhrajKey) ?? const []).toSet();
    } catch (_) {
      return <String>{};
    }
  }

  static Future<void> markMakhrajMastered(String id) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final cur = (prefs.getStringList(_kMasteredMakhrajKey) ?? const []).toSet();
      cur.add(id);
      await prefs.setStringList(_kMasteredMakhrajKey, cur.toList());
    } catch (_) {}
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // CURATED QIRA'AT SAB'AH / ASYRAH CATALOG
  // ═══════════════════════════════════════════════════════════════════════════

  static const List<QiraatComparisonEntry> qiraatCatalog = [
    QiraatComparisonEntry(
      id: 'fatihah_4',
      surah: 1,
      ayah: 4,
      surahName: 'Al-Fatihah',
      topicId: 'Farsyul Huruf: Māliki vs Maliki',
      topicEn: 'Farsyul Huruf: Māliki vs Maliki',
      hafs: QiraatVariantReading(
        riwayahName: "Hafs 'an 'Ashim",
        imamName: "Imam 'Ashim",
        arabicText: 'مَٰلِكِ يَوْمِ ٱلدِّينِ',
        highlightedWord: 'مَٰلِكِ',
        transliteration: 'Māliki yaumid-dīn',
        ushulCategory: 'Farsyul Huruf',
        explanationId: 'Dibaca panjang (alif setelah mim): "Pemilik Hari Pembalasan".',
        explanationEn: 'Read with long ā: "Owner/Master of the Day of Judgment".',
      ),
      variants: [
        QiraatVariantReading(
          riwayahName: "Warsh & Qalun 'an Nafi'",
          imamName: "Imam Nafi' (Madinah)",
          arabicText: 'مَلِكِ يَوْمِ ٱلدِّينِ',
          highlightedWord: 'مَلِكِ',
          transliteration: 'Maliki yaumid-dīn',
          ushulCategory: 'Farsyul Huruf',
          explanationId:
              'Dibaca pendek tanpa alif: "Raja Hari Pembalasan". Kedua makna saling melengkapi keagungan Allah.',
          explanationEn:
              'Read short without alif: "King/Sovereign of the Day of Judgment".',
        ),
      ],
    ),
    QiraatComparisonEntry(
      id: 'baqarah_10',
      surah: 2,
      ayah: 10,
      surahName: 'Al-Baqarah',
      topicId: 'Farsyul Huruf: Yakdzibūn vs Yukadzdzibūn',
      topicEn: 'Farsyul Huruf: Yakdzibūn vs Yukadzdzibūn',
      hafs: QiraatVariantReading(
        riwayahName: "Hafs 'an 'Ashim",
        imamName: "Imam 'Ashim",
        arabicText: 'وَلَهُمْ عَذَابٌ أَلِيمٌۢ بِمَا كَانُوا۟ يَكْذِبُونَ',
        highlightedWord: 'يَكْذِبُونَ',
        transliteration: 'bimā kānū yakdzibūn',
        ushulCategory: 'Farsyul Huruf',
        explanationId:
            'Fathah ya & sukun kaf: "disebabkan mereka selalu berdusta".',
        explanationEn: 'Read "yakdzibūn": because they used to lie.',
      ),
      variants: [
        QiraatVariantReading(
          riwayahName: "Warsh & Qalun 'an Nafi'",
          imamName: "Imam Nafi' & Ibn Katsir",
          arabicText: 'وَلَهُمْ عَذَابٌ أَلِيمٌ بِمَا كَانُوا۟ يُكَذِّبُونَ',
          highlightedWord: 'يُكَذِّبُونَ',
          transliteration: 'bimā kānū yukadzdzibūn',
          ushulCategory: 'Farsyul Huruf',
          explanationId:
              'Dhammah ya & tasydid dzal: "disebabkan mereka mendustakan (ayat Allah & Rasul)".',
          explanationEn:
              'Read "yukadzdzibūn": because they denied/rejected the truth.',
        ),
      ],
    ),
    QiraatComparisonEntry(
      id: 'hud_41',
      surah: 11,
      ayah: 41,
      surahName: 'Hud',
      topicId: 'Imalah Kubra: Majrēhā',
      topicEn: 'Imalah Kubra: Majrēhā',
      hafs: QiraatVariantReading(
        riwayahName: "Hafs 'an 'Ashim",
        imamName: "Imam 'Ashim",
        arabicText: 'بِسْمِ ٱللَّهِ مَجْر۪ىٰهَا وَمُرْسَىٰهَآ',
        highlightedWord: 'مَجْر۪ىٰهَا',
        transliteration: 'majrēhā wa mursāhā',
        ushulCategory: 'Imalah Kubra',
        explanationId:
            'Satu-satunya Imalah Kubra dalam riwayat Hafs: bunyi fathah ra condong ke kasrah ("ē").',
        explanationEn:
            'The sole major Imalah in Hafs: ra vowel tilts halfway toward ī ("majrēhā").',
      ),
      variants: [
        QiraatVariantReading(
          riwayahName: "Syu'bah 'an 'Ashim",
          imamName: "Imam 'Ashim (Syu'bah)",
          arabicText: 'بِسْمِ ٱللَّهِ مُجْرَىٰهَا وَمُرْسَىٰهَا',
          highlightedWord: 'مُجْرَىٰهَا',
          transliteration: 'mujrāhā wa mursāhā',
          ushulCategory: 'Fath / Dhammah Mim',
          explanationId:
              'Mim didhammahkan (mujrāhā) tanpa imalah, serasi dengan kata "mursāhā".',
          explanationEn: 'Mim takes dammah (mujrāhā) with pure fathah.',
        ),
        QiraatVariantReading(
          riwayahName: "Warsh 'an Nafi'",
          imamName: "Imam Nafi'",
          arabicText: 'بِسْمِ ٱللَّهِ مُجْرَىٰهَا وَمُرْسَىٰهَا',
          highlightedWord: 'مُجْرَىٰهَا',
          transliteration: 'mujrā(e)hā (Taqlil)',
          ushulCategory: 'Taqlil (Imalah Sughra)',
          explanationId:
              'Mim didhammahkan dengan bacaan Taqlil (condong tipis antara a dan e).',
          explanationEn: 'Read with Taqlil (subtle inclination between a and e).',
        ),
      ],
    ),
    QiraatComparisonEntry(
      id: 'yusuf_11',
      surah: 12,
      ayah: 11,
      surahName: 'Yusuf',
      topicId: "Isymam & Raum: Lā Ta'mannā",
      topicEn: "Isymam & Raum: Lā Ta'mannā",
      hafs: QiraatVariantReading(
        riwayahName: "Hafs 'an 'Ashim",
        imamName: "Imam 'Ashim",
        arabicText: 'مَا لَكَ لَا تَأْمَ۫نَّا عَلَىٰ يُوسُفَ',
        highlightedWord: 'تَأْمَ۫نَّا',
        transliteration: "lā ta'mannā (Isymam/Raum)",
        ushulCategory: 'Isymam / Ikhtilas',
        explanationId:
            'Asalnya "ta\'manunā". Dibaca dengan Isymam (memonyongkan bibir saat dengung nun tanpa suara dhammah) atau Raum/Ikhtilas.',
        explanationEn:
            'Originally "ta\'manunā": lips round silently during ghunnah (Isymam) or partial vowel (Raum).',
      ),
      variants: [
        QiraatVariantReading(
          riwayahName: "Abu Ja'far (Qira'at Asyrah)",
          imamName: "Imam Abu Ja'far",
          arabicText: 'مَا لَكَ لَا تَأْمَنَّا عَلَىٰ يُوسُفَ',
          highlightedWord: 'تَأْمَنَّا',
          transliteration: "lā ta'mannā (Idgham Mahdh)",
          ushulCategory: 'Idgham Mahdh',
          explanationId:
              'Dibaca idgham penuh murni tanpa isymam dan tanpa raum.',
          explanationEn: 'Pure full assimilation without Isymam or Raum.',
        ),
      ],
    ),
    QiraatComparisonEntry(
      id: 'kahfi_1',
      surah: 18,
      ayah: 1,
      surahName: 'Al-Kahfi',
      topicId: "Saktah Wajib Hafs: 'Iwajā ۜ Qayyimā",
      topicEn: "Hafs Saktah: 'Iwajā ۜ Qayyimā",
      hafs: QiraatVariantReading(
        riwayahName: "Hafs 'an 'Ashim",
        imamName: "Imam 'Ashim",
        arabicText: 'وَلَمْ يَجْعَل لَّهُۥ عِوَجَا ۜ قَيِّمًا',
        highlightedWord: 'عِوَجَا ۜ',
        transliteration: "'iwajā [saktah] qayyimā",
        ushulCategory: 'Saktah',
        explanationId:
            'Berhenti sejenak (~2 harakat) tanpa mengambil nafas saat washal agar kata "qayyiman" tidak disangka sifat dari "iwajan".',
        explanationEn:
            'Brief breathless pause (~2 counts) when connecting verses to preserve grammatical clarity.',
      ),
      variants: [
        QiraatVariantReading(
          riwayahName: "Warsh, Qalun & Syu'bah",
          imamName: 'Jumhur Qira\'at',
          arabicText: 'وَلَمْ يَجْعَل لَّهُۥ عِوَجًا قَيِّمًا',
          highlightedWord: 'عِوَجًا قَيِّمًا',
          transliteration: "'iwajan qayyimā (Ikhfa')",
          ushulCategory: 'Tanpa Saktah (Washal Ikhfa)',
          explanationId:
              'Jika diwashal langsung dibaca ikhfa\' haqiqi tanpa saktah (atau waqf normal di akhir ayat 1).',
          explanationEn: 'Connected directly with Ikhfa\' without Saktah.',
        ),
      ],
    ),
    QiraatComparisonEntry(
      id: 'baqarah_259',
      surah: 2,
      ayah: 259,
      surahName: 'Al-Baqarah',
      topicId: 'Farsyul Huruf: Nunsyizuhā vs Nunsyiruhā',
      topicEn: 'Farsyul Huruf: Nunsyizuhā vs Nunsyiruhā',
      hafs: QiraatVariantReading(
        riwayahName: "Hafs 'an 'Ashim",
        imamName: "Imam 'Ashim",
        arabicText: 'وَٱنظُرْ إِلَى ٱلْعِظَامِ كَيْفَ نُنشِزُهَا',
        highlightedWord: 'نُنشِزُهَا',
        transliteration: 'kaifa nunsyizuhā',
        ushulCategory: 'Farsyul Huruf',
        explanationId:
            'Dengan huruf Zai (ز): "bagaimana Kami menyusun tulang-belulang itu kembali".',
        explanationEn: 'With Zai: "how We assemble and raise the bones".',
      ),
      variants: [
        QiraatVariantReading(
          riwayahName: "Warsh & Qalun 'an Nafi'",
          imamName: "Imam Nafi' & Ibn Katsir",
          arabicText: 'وَٱنظُرْ إِلَى ٱلْعِظَامِ كَيْفَ نُنشِرُهَا',
          highlightedWord: 'نُنشِرُهَا',
          transliteration: 'kaifa nunsyiruhā',
          ushulCategory: 'Farsyul Huruf',
          explanationId:
              'Dengan huruf Ra (ر): "bagaimana Kami menghidupkan tulang-belulang itu kembali".',
          explanationEn: 'With Ra: "how We bring the bones back to life".',
        ),
      ],
    ),
  ];

  // ═══════════════════════════════════════════════════════════════════════════
  // CURATED INDONESIAN MAKHRAJ CONFUSION PAIRS
  // ═══════════════════════════════════════════════════════════════════════════

  static const List<MakhrajConfusionPair> makhrajPairs = [
    MakhrajConfusionPair(
      id: 'ain_hamzah',
      letterA: 'ع',
      letterB: 'أ',
      nameA: "'Ain",
      nameB: 'Hamzah',
      makhrajAreaA: 'Tengah Tenggorokan (Wasathul Halq)',
      makhrajAreaB: 'Pangkal Tenggorokan (Aqshal Halq)',
      sifatKeyId: 'Tawassuth (mengalir sedang) vs Syiddah (tertahan kuat)',
      sifatKeyEn: 'Middle throat flow vs glottal stop',
      tipId:
          'Tekan lembut bagian tengah tenggorokan untuk "ع" (jangan bunyi sengau hidung!). Bedakan "أَنعَمتَ" bukan "أَنأَمتَ".',
      tipEn: 'Gently constrict mid-throat for ع without nasalizing.',
      exampleWordA: 'عَلِيمٌ',
      exampleWordB: 'أَلِيمٌ',
      exampleMeaningId: 'عَلِيمٌ (Maha Mengetahui) ≠ أَلِيمٌ (Pedih)',
      sampleSurah: 1,
      sampleAyah: 7,
    ),
    MakhrajConfusionPair(
      id: 'ha_haa',
      letterA: 'ح',
      letterB: 'ه',
      nameA: 'Ha Kecil',
      nameB: 'Ha Besar',
      makhrajAreaA: 'Tengah Tenggorokan (Wasathul Halq)',
      makhrajAreaB: 'Pangkal Tenggorokan / Dada (Aqshal Halq)',
      sifatKeyId: 'Keduanya Hams (desis nafas), beda kedalaman & kejernihan',
      sifatKeyEn: 'Clean sharp mid-throat whisper vs deep chest breath',
      tipId:
          'Untuk "ح", hembuskan nafas bersih seperti meniup kaca dingin (tanpa serak "خ"). Untuk "ه", lepas rileks dari dada.',
      tipEn: 'Exhale cleanly from mid-throat for ح; relax from chest for ه.',
      exampleWordA: 'ٱلْحَمْدُ',
      exampleWordB: 'ٱهْدِنَا',
      exampleMeaningId: 'ٱلْحَمْدُ (Segala Puji) vs ٱهْدِنَا (Tunjukilah Kami)',
      sampleSurah: 1,
      sampleAyah: 2,
    ),
    MakhrajConfusionPair(
      id: 'dzal_zai',
      letterA: 'ذ',
      letterB: 'ز',
      nameA: 'Dzal',
      nameB: 'Zai',
      makhrajAreaA: 'Ujung Lidah + Ujung Gigi Seri Atas',
      makhrajAreaB: 'Ujung Lidah + Belakang Gigi Seri Bawah',
      sifatKeyId: 'ذ lembut tanpa desis tajam vs ز memiliki Shafir (desis lebah)',
      sifatKeyEn: 'Soft interdental ذ vs buzzing sibilant ز',
      tipId:
          'Keluarkan ujung lidah sedikit menyentuh gigi atas untuk "ذ" (ٱلَّذِينَ). Jangan dibaca "allazina"!',
      tipEn: 'Touch tip of tongue to upper teeth edge for ذ.',
      exampleWordA: 'ٱلَّذِينَ',
      exampleWordB: 'زَكَرِيَّا',
      exampleMeaningId: 'ٱلَّذِينَ (Orang-orang yang) vs زَكَرِيَّا',
      sampleSurah: 1,
      sampleAyah: 7,
    ),
    MakhrajConfusionPair(
      id: 'shad_sin',
      letterA: 'ص',
      letterB: 'س',
      nameA: 'Shad',
      nameB: 'Sin',
      makhrajAreaA: 'Ujung Lidah + Pangkal Lidah Naik (Isti\'la & Ithbaq)',
      makhrajAreaB: 'Ujung Lidah + Lidah Datar (Istifal)',
      sifatKeyId: 'Tafkhim tebal penuh rongga mulut (ص) vs Tarqiq tipis (س)',
      sifatKeyEn: 'Heavy emphatic ص vs light thin س',
      tipId:
          'Angkat pangkal lidah & lebarkan rongga mulut saat membaca "ص" (ٱلصِّرَٰطَ) tanpa memonyongkan bibir.',
      tipEn: 'Raise back of tongue for heavy ص without rounding lips.',
      exampleWordA: 'ٱلصِّرَٰطَ',
      exampleWordB: 'ٱلْمُسْتَقِيمَ',
      exampleMeaningId: 'ٱلصِّرَٰطَ (Jalan) vs ٱلْمُسْتَقِيمَ (Yang Lurus)',
      sampleSurah: 1,
      sampleAyah: 6,
    ),
    MakhrajConfusionPair(
      id: 'dhad_dal',
      letterA: 'ض',
      letterB: 'د',
      nameA: 'Dhad',
      nameB: 'Dal',
      makhrajAreaA: 'Tepi Lidah + Gigi Geraham Atas (Kiri/Kanan)',
      makhrajAreaB: 'Ujung Lidah + Pangkal Gigi Seri Atas',
      sifatKeyId: 'Istithalah (memanjang lembut, TANPA qalqalah!) vs Qalqalah (د)',
      sifatKeyEn: 'Lateral elongation ض (never bounced) vs plosive د',
      tipId:
          'Tempelkan tepi lidah ke geraham atas & biarkan suara sedikit memanjang (Istithalah) pada "ض" (ٱلضَّآلِّينَ).',
      tipEn: 'Press side of tongue against upper molars; avoid bouncing.',
      exampleWordA: 'وَلَا ٱلضَّآلِّينَ',
      exampleWordB: 'ٱلدِّينِ',
      exampleMeaningId: 'ٱلضَّآلِّينَ (Yang Sesat) vs ٱلدِّينِ (Hari Pembalasan)',
      sampleSurah: 1,
      sampleAyah: 7,
    ),
    MakhrajConfusionPair(
      id: 'qaf_kaf',
      letterA: 'ق',
      letterB: 'ك',
      nameA: 'Qaf',
      nameB: 'Kaf',
      makhrajAreaA: 'Pangkal Lidah Paling Dalam + Langit-langit Lunak',
      makhrajAreaB: 'Pangkal Lidah Sedikit Lebih Maju + Langit-langit Keras',
      sifatKeyId: 'Jahr + Qalqalah tebal (ق) vs Hams berdesis tipis (ك)',
      sifatKeyEn: 'Deep uvular emphatic ق vs light velar ك',
      tipId:
          'Tarik pangkal lidah ke belakang untuk "ق" (قُلْ = Katakanlah), jangan sampai berubah jadi "كُلْ" (Makanlah)!',
      tipEn: 'Articulate ق deep at the uvula so قُلْ never sounds like كُلْ.',
      exampleWordA: 'قُلْ',
      exampleWordB: 'كُلْ',
      exampleMeaningId: 'قُلْ (Katakanlah!) ≠ كُلْ (Makanlah!)',
      sampleSurah: 112,
      sampleAyah: 1,
    ),
    MakhrajConfusionPair(
      id: 'tsa_sin',
      letterA: 'ث',
      letterB: 'س',
      nameA: 'Tsa',
      nameB: 'Sin',
      makhrajAreaA: 'Ujung Lidah + Ujung Gigi Seri Atas',
      makhrajAreaB: 'Ujung Lidah + Belakang Gigi Seri Bawah',
      sifatKeyId: 'Hams lembut antar-gigi (ث) vs Shafir desis tajam (س)',
      sifatKeyEn: 'Soft interdental ث (like "th" in think) vs crisp س',
      tipId:
          'Keluarkan ujung lidah di antara gigi atas-bawah untuk "ث" (ٱلْكَوْثَرَ), mirip "th" pada kata "think".',
      tipEn: 'Place tongue tip gently between teeth like English "th".',
      exampleWordA: 'ٱلْكَوْثَرَ',
      exampleWordB: 'بِسْمِ',
      exampleMeaningId: 'ٱلْكَوْثَرَ (Nikmat yang Banyak) vs بِسْمِ',
      sampleSurah: 108,
      sampleAyah: 1,
    ),
    MakhrajConfusionPair(
      id: 'tha_ta',
      letterA: 'ط',
      letterB: 'ت',
      nameA: 'Tha',
      nameB: 'Ta',
      makhrajAreaA: 'Ujung Lidah + Pangkal Lidah Naik (Tebal & Qalqalah)',
      makhrajAreaB: 'Ujung Lidah + Lidah Datar (Tipis & Hams)',
      sifatKeyId: 'Huruf paling kuat & tebal (ط) vs ringan berdesis (ت)',
      sifatKeyEn: 'Strongest emphatic plosive ط vs light aspirated ت',
      tipId:
          'Tebalkan rongga mulut pada "ط" (ٱلطَّارِقِ) tanpa hembusan angin "h" seperti "ت".',
      tipEn: 'Keep ط heavy and unaspirated, contrasting with light ت.',
      exampleWordA: 'ٱلصِّرَٰطَ',
      exampleWordB: 'أَنْعَمْتَ',
      exampleMeaningId: 'ٱلصِّرَٰطَ (Jalan) vs أَنْعَمْتَ (Engkau Beri Nikmat)',
      sampleSurah: 1,
      sampleAyah: 6,
    ),
  ];

  // ═══════════════════════════════════════════════════════════════════════════
  // CURATED DUEL SAMBUNG AYAT 1v1 PROMPTS
  // ═══════════════════════════════════════════════════════════════════════════

  static const List<SambungDuelPrompt> sambungDuelPrompts = [
    SambungDuelPrompt(
      id: 'naba_1',
      category: 'Juz 30',
      surah: 78,
      promptAyah: 1,
      answerAyah: 2,
      surahName: 'An-Naba',
      promptArabic: 'عَمَّ يَتَسَآءَلُونَ',
      answerArabic: 'عَنِ ٱلنَّبَإِ ٱلْعَظِيمِ',
      answerMeaningId: 'Tentang berita yang besar (hari kebangkitan).',
    ),
    SambungDuelPrompt(
      id: 'mulk_1',
      category: 'Pilihan',
      surah: 67,
      promptAyah: 1,
      answerAyah: 2,
      surahName: 'Al-Mulk',
      promptArabic: 'تَبَٰرَكَ ٱلَّذِى بِيَدِهِ ٱلْمُلْكُ وَهُوَ عَلَىٰ كُلِّ شَىْءٍ قَدِيرٌ',
      answerArabic: 'ٱلَّذِى خَلَقَ ٱلْمَوْتَ وَٱلْحَيَوٰةَ لِيَبْلُوَكُمْ أَيُّكُمْ أَحْسَنُ عَمَلًا',
      answerMeaningId: 'Yang menciptakan mati dan hidup untuk menguji siapa yang terbaik amalnya.',
    ),
    SambungDuelPrompt(
      id: 'rahman_1',
      category: 'Pilihan',
      surah: 55,
      promptAyah: 1,
      answerAyah: 2,
      surahName: 'Ar-Rahman',
      promptArabic: 'ٱلرَّحْمَٰنُ',
      answerArabic: 'عَلَّمَ ٱلْقُرْءَانَ',
      answerMeaningId: 'Yang telah mengajarkan Al-Qur\'an.',
    ),
    SambungDuelPrompt(
      id: 'dukhan_16',
      category: 'MTQ',
      surah: 44,
      promptAyah: 16,
      answerAyah: 17,
      surahName: 'Ad-Dukhan',
      promptArabic: 'يَوْمَ نَبْطِشُ ٱلْبَطْشَةَ ٱلْكُبْرَىٰٓ إِنَّا مُنتَقِمُونَ',
      answerArabic: 'وَلَقَدْ فَتَنَّا قَبْلَهُمْ قَوْمَ فِرْعَوْنَ وَجَآءَهُمْ رَسُولٌ كَرِيمٌ',
      answerMeaningId: 'Dan sungguh sebelum mereka telah Kami uji kaum Fir\'aun dan datang kepada mereka seorang Rasul yang mulia.',
    ),
    SambungDuelPrompt(
      id: 'yasin_1',
      category: 'Pilihan',
      surah: 36,
      promptAyah: 1,
      answerAyah: 2,
      surahName: 'Yasin',
      promptArabic: 'يسٓ',
      answerArabic: 'وَٱلْقُرْءَانِ ٱلْحَكِيمِ',
      answerMeaningId: 'Demi Al-Qur\'an yang penuh hikmah.',
    ),
    SambungDuelPrompt(
      id: 'duha_1',
      category: 'Juz 30',
      surah: 93,
      promptAyah: 1,
      answerAyah: 2,
      surahName: 'Ad-Duha',
      promptArabic: 'وَٱلضُّحَىٰ',
      answerArabic: 'وَٱلَّيْلِ إِذَا سَجَىٰ',
      answerMeaningId: 'Dan demi malam apabila telah sunyi.',
    ),
    SambungDuelPrompt(
      id: 'waqiah_1',
      category: 'Pilihan',
      surah: 56,
      promptAyah: 1,
      answerAyah: 2,
      surahName: 'Al-Waqi\'ah',
      promptArabic: 'إِذَا وَقَعَتِ ٱلْوَاقِعَةُ',
      answerArabic: 'لَيْسَ لِوَقْعَتِهَا كَاذِبَةٌ',
      answerMeaningId: 'Terjadinya tidak dapat didustakan (disangkal).',
    ),
    SambungDuelPrompt(
      id: 'insyirah_5',
      category: 'Juz 30',
      surah: 94,
      promptAyah: 5,
      answerAyah: 6,
      surahName: 'Al-Insyirah',
      promptArabic: 'فَإِنَّ مَعَ ٱلْعُسْرِ يُسْرًا',
      answerArabic: 'إِنَّ مَعَ ٱلْعُسْرِ يُسْرًا',
      answerMeaningId: 'Sesungguhnya bersama kesulitan ada kemudahan.',
    ),
  ];
}
