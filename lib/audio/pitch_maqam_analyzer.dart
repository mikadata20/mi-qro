import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Seven canonical Maqamat of Tilawah Al-Quran.
enum TilawahMaqam {
  bayyati,
  hijaz,
  nahawand,
  rast,
  saba,
  sika,
  ajam,
  kurd,
}

/// Classical Thabaqah (vocal register / structural stage) of a Tilawah phrase.
enum MaqamLevel {
  qarar,
  nawa,
  jawab,
  qafalah,
}

/// A pinned Arabic syllable / word cue positioned along [0.0..1.0] of a guide curve.
class MaqamCueMarker {
  final double progress;
  final String arabicLabel;
  final String hint;

  const MaqamCueMarker({
    required this.progress,
    required this.arabicLabel,
    this.hint = '',
  });
}

/// A full high-resolution melodic reference phrase for Tilawah training.
class MaqamPhrasePreset {
  final String id;
  final TilawahMaqam maqam;
  final MaqamLevel level;
  final String titleId;
  final String titleEn;
  final String arabicText;
  final String referenceDesc;
  final int? linkedSurah;
  final int? linkedAyah;
  final double durationSeconds;
  final List<double> curveSemitones;
  final List<MaqamCueMarker> cues;
  final bool isCustomRemote;
  final String? remoteSenderName;
  final double? remoteTonicHz;

  const MaqamPhrasePreset({
    required this.id,
    required this.maqam,
    required this.level,
    required this.titleId,
    required this.titleEn,
    required this.arabicText,
    this.referenceDesc = '',
    this.linkedSurah,
    this.linkedAyah,
    required this.durationSeconds,
    required this.curveSemitones,
    this.cues = const [],
    this.isCustomRemote = false,
    this.remoteSenderName,
    this.remoteTonicHz,
  });

  String title(bool isIndonesian) => isIndonesian ? titleId : titleEn;

  /// Evaluates the smooth interpolated semitone target at normalized [t] in [0..1].
  double targetAtProgress(double t) {
    if (curveSemitones.isEmpty) return 0.0;
    if (curveSemitones.length == 1) return curveSemitones.first;
    final clamped = t.clamp(0.0, 1.0);
    final pos = clamped * (curveSemitones.length - 1);
    final int idx = pos.floor().clamp(0, curveSemitones.length - 2);
    final double frac = pos - idx;
    return curveSemitones[idx] * (1.0 - frac) + curveSemitones[idx + 1] * frac;
  }

  /// Compact wire encoding (< 140 bytes) for sharing inside Maglis sessions.
  String encodeCompactWire({double? overrideTonicHz}) {
    final tonic = (overrideTonicHz ?? remoteTonicHz ?? 146.8).round();
    // Quantize curve to integer tenths of a semitone in -120..+120
    final pts = curveSemitones
        .map((v) => (v * 10.0).round().clamp(-120, 120))
        .join(',');
    final safeTitle = titleId.replaceAll('|', '/').replaceAll('\n', ' ');
    final safeAr = arabicText.replaceAll('|', '/').replaceAll('\n', ' ');
    return 'NGM1|${maqam.index}|${level.index}|$tonic|${durationSeconds.toStringAsFixed(1)}|$safeTitle|$safeAr|$pts';
  }

  static MaqamPhrasePreset? decodeCompactWire(
    String raw, {
    String? senderName,
  }) {
    final parts = raw.split('|');
    if (parts.length < 8 || parts[0] != 'NGM1') return null;
    final mIdx = int.tryParse(parts[1]) ?? 0;
    final lIdx = int.tryParse(parts[2]) ?? 0;
    final tonic = (double.tryParse(parts[3]) ?? 146.8).clamp(80.0, 350.0);
    final dur = (double.tryParse(parts[4]) ?? 4.5).clamp(2.0, 12.0);
    final title = parts[5].trim();
    final arabic = parts[6].trim();
    final rawPts = parts[7].split(',');
    final curve = <double>[];
    for (final token in rawPts) {
      final val = int.tryParse(token.trim());
      if (val != null) {
        curve.add((val / 10.0).clamp(-12.0, 12.0));
      }
    }
    if (curve.length < 4) return null;
    final maqam =
        TilawahMaqam.values[mIdx.clamp(0, TilawahMaqam.values.length - 1)];
    final level = MaqamLevel.values[lIdx.clamp(0, MaqamLevel.values.length - 1)];
    return MaqamPhrasePreset(
      id: 'remote_${DateTime.now().millisecondsSinceEpoch}',
      maqam: maqam,
      level: level,
      titleId: title.isEmpty ? 'Contoh Ustadz (${PitchMaqamAnalyzer.maqamName(maqam)})' : title,
      titleEn: title.isEmpty ? 'Mentor Guide (${PitchMaqamAnalyzer.maqamName(maqam)})' : title,
      arabicText: arabic,
      referenceDesc: senderName != null && senderName.isNotEmpty
          ? 'Dikirim oleh $senderName di Majlis'
          : 'Kurva langsung dari Majlis',
      durationSeconds: dur,
      curveSemitones: curve,
      isCustomRemote: true,
      remoteSenderName: senderName,
      remoteTonicHz: tonic,
    );
  }
}

/// One live timestamped F0 sample extracted from the 16 kHz microphone stream.
/// When [hz] is 0.0, the frame represents an unvoiced/silent timeline tick so
/// real-time phrases stay time-aligned without collapsing pauses together.
class PitchSample {
  final int timestampMs;
  final double hz;
  final double semitoneRelTonic;
  final double confidence;
  final double rms;

  bool get isVoiced => hz > 0.0;

  const PitchSample({
    required this.timestampMs,
    required this.hz,
    required this.semitoneRelTonic,
    required this.confidence,
    required this.rms,
  });
}

/// Comprehensive 3-dimensional evaluation result for Nagham / Tilawah imitation.
class MaqamAnalysisResult {
  final TilawahMaqam maqam;
  final int similarityPct; // DTW shape similarity (kept for compat)
  final int intervalAccuracyPct; // Snap accuracy to true microtonal maqam scale
  final int stabilityVibratoPct; // Pitch steadiness & natural tarkib vibrato quality
  final int overallScorePct;
  final List<double> userCurve; // Voiced-only curve for DTW & resynthesis
  final List<double?> timelineSemitones; // Time-aligned curve preserving silent gaps
  final List<double> referenceCurve;
  final double avgHz;
  final double detectedTonicHz;
  final double liveDeltaSemitones; // + => sing higher, - => sing lower
  final int pitchDirectionHint; // -1 lower, 0 on-pitch, +1 higher
  final List<String> coachingHints;

  const MaqamAnalysisResult({
    required this.maqam,
    required this.similarityPct,
    this.intervalAccuracyPct = 0,
    this.stabilityVibratoPct = 0,
    this.overallScorePct = 0,
    required this.userCurve,
    this.timelineSemitones = const [],
    required this.referenceCurve,
    required this.avgHz,
    this.detectedTonicHz = 146.8,
    this.liveDeltaSemitones = 0.0,
    this.pitchDirectionHint = 0,
    this.coachingHints = const [],
  });
}

/// Curated EveryAyah Qari verse example illustrating an authentic Maqam rendition.
class MaqamQariClip {
  final String qariId;
  final int surah;
  final int startAyah;
  final int endAyah;
  final String noteId;
  final String noteEn;

  const MaqamQariClip({
    required this.qariId,
    required this.surah,
    required this.startAyah,
    required this.endAyah,
    required this.noteId,
    required this.noteEn,
  });
}

/// Curated didactic card data for the Perpustakaan Maqam (Maqam Library) view.
class MaqamLibraryEntry {
  final TilawahMaqam maqam;
  final int accentColorHex;
  final String moodId;
  final String moodEn;
  final String quranicUsageId;
  final String quranicUsageEn;
  final List<String> degreeLabels;
  final List<MaqamQariClip> qariClips;

  const MaqamLibraryEntry({
    required this.maqam,
    required this.accentColorHex,
    required this.moodId,
    required this.moodEn,
    required this.quranicUsageId,
    required this.quranicUsageEn,
    required this.degreeLabels,
    required this.qariClips,
  });
}

/// Instantaneous microtonal tuner measurement relative to the active Maqam scale.
class MicrotonalTunerReading {
  final double hz;
  final double semitonesFromTonic;
  final int nearestDegreeIndex;
  final double nearestDegreeSemitone;
  final String degreeLabel;
  final double centsDelta;
  final bool isQuarterTone;
  final bool isInTune;

  const MicrotonalTunerReading({
    required this.hz,
    required this.semitonesFromTonic,
    required this.nearestDegreeIndex,
    required this.nearestDegreeSemitone,
    required this.degreeLabel,
    required this.centsDelta,
    required this.isQuarterTone,
    required this.isInTune,
  });
}

/// High-density YIN / CMNDF F0 pitch tracker, quarter-tone Arab Maqam scale matcher,
/// vocal Qarar calibrator, and Dynamic Time Warping (DTW) contour analyzer.
/// Runs passively in pure Dart on 16kHz Float32 PCM chunks with zero native FFI overhead
/// and zero impact on Sherpa-ONNX AI verse tracking.
class PitchMaqamAnalyzer {
  PitchMaqamAnalyzer._();
  static final PitchMaqamAnalyzer instance = PitchMaqamAnalyzer._();

  static const int sampleRate = 16000;
  static const int maxCurvePoints = 220; // ~7 seconds at 31.25 Hz (32ms ticks)
  static const int _hopSamples = 512; // 32 ms per sub-frame = 31.25 Hz
  static const int _windowSamples = 1024;
  static const String _prefTonicKey = 'pitch_maqam_user_tonic_hz_v1';
  static const String _prefAutoTonicKey = 'pitch_maqam_auto_tonic_v1';
  static const String _prefVocalMinHzKey = 'pitch_maqam_vocal_min_hz_v1';
  static const String _prefVocalMaxHzKey = 'pitch_maqam_vocal_max_hz_v1';
  static const String _prefHeadphoneModeKey = 'pitch_maqam_headphone_mode_v1';
  static const String _prefUseOriginalKey = 'pitch_maqam_use_original_key_v1';

  /// Live UI rebuild signal whenever pitch samples or calibration state change.
  final ValueNotifier<int> revision = ValueNotifier<int>(0);
  final ValueNotifier<double> userTonicHzNotifier = ValueNotifier<double>(146.8);
  final ValueNotifier<bool> autoTonicEnabledNotifier = ValueNotifier<bool>(true);
  final ValueNotifier<bool> isCalibratingNotifier = ValueNotifier<bool>(false);
  final ValueNotifier<double?> vocalMinHzNotifier = ValueNotifier<double?>(null);
  final ValueNotifier<double?> vocalMaxHzNotifier = ValueNotifier<double?>(null);
  final ValueNotifier<bool> headphoneModeNotifier = ValueNotifier<bool>(false);
  final ValueNotifier<bool> useOriginalKeyNotifier = ValueNotifier<bool>(false);
  final ValueNotifier<PitchSample?> latestSampleNotifier =
      ValueNotifier<PitchSample?>(null);
  final ValueNotifier<MaqamPhrasePreset?> incomingRemoteGuideNotifier =
      ValueNotifier<MaqamPhrasePreset?>(null);

  final List<PitchSample> _samples = [];
  final List<double> _calibrationHz = [];
  final List<double> _medianWindow = [];
  double? _emaHz;
  int _consecutiveSilenceTicks = 0;
  int _syntheticTimeMs = 0;

  double get userTonicHz => userTonicHzNotifier.value;
  bool get autoTonicEnabled => autoTonicEnabledNotifier.value;
  bool get isCalibrating => isCalibratingNotifier.value;
  bool get headphoneMode => headphoneModeNotifier.value;
  bool get useOriginalKey => useOriginalKeyNotifier.value;
  double? get vocalMinHz => vocalMinHzNotifier.value;
  double? get vocalMaxHz => vocalMaxHzNotifier.value;
  List<PitchSample> get samples =>
      _samples.where((s) => s.isVoiced).toList(growable: false);
  List<double> get rawHz =>
      _samples.where((s) => s.isVoiced).map((s) => s.hz).toList(growable: false);

  /// Canonical Arab Maqam scale intervals in semitones relative to Qarar (0.0 .. +12.0).
  /// Half-values (1.5, 3.5, 6.5, 10.5) represent true Arab quarter-tone degrees (Sikah / Half-flat).
  static const Map<TilawahMaqam, List<double>> maqamScaleDegrees = {
    TilawahMaqam.bayyati: [0.0, 1.5, 3.0, 5.0, 7.0, 8.0, 10.0, 12.0],
    TilawahMaqam.hijaz: [0.0, 1.0, 4.0, 5.0, 7.0, 8.0, 10.0, 12.0],
    TilawahMaqam.nahawand: [0.0, 2.0, 3.0, 5.0, 7.0, 8.0, 11.0, 12.0],
    TilawahMaqam.rast: [0.0, 2.0, 3.5, 5.0, 7.0, 9.0, 10.5, 12.0],
    TilawahMaqam.saba: [0.0, 1.5, 3.0, 4.0, 7.0, 8.0, 10.0, 12.0],
    TilawahMaqam.sika: [0.0, 1.5, 3.5, 5.0, 6.5, 8.5, 10.5, 12.0],
    TilawahMaqam.ajam: [0.0, 2.0, 4.0, 5.0, 7.0, 9.0, 11.0, 12.0],
    TilawahMaqam.kurd: [0.0, 1.0, 3.0, 5.0, 7.0, 8.0, 10.0, 12.0],
  };

  /// Classical acoustic Qarar / tonic pitch (Hz) per Maqam in traditional Maqam pedagogy.
  static double canonicalTonicHzFor(TilawahMaqam m) => switch (m) {
        TilawahMaqam.bayyati => 146.83, // D3 (Dukar)
        TilawahMaqam.hijaz => 146.83, // D3 (Dukar)
        TilawahMaqam.nahawand => 130.81, // C3 (Rast)
        TilawahMaqam.rast => 130.81, // C3 (Rast)
        TilawahMaqam.saba => 146.83, // D3 (Dukar)
        TilawahMaqam.sika => 151.14, // E half-flat 3 (Sikah)
        TilawahMaqam.ajam => 130.81, // C3 (Ajam transpose)
        TilawahMaqam.kurd => 146.83, // D3 (Dukar)
      };

  /// Active guide frequency (Hz): either canonical Maqam reference key or personal vocal Qarar.
  double effectiveGuideTonicHz(TilawahMaqam maqam) =>
      useOriginalKeyNotifier.value ? canonicalTonicHzFor(maqam) : userTonicHz;

  /// Rich Maqam Library cards with Arabic degree names, mood tags & authentic EveryAyah Qari examples.
  static const Map<TilawahMaqam, MaqamLibraryEntry> libraryCatalog = {
    TilawahMaqam.bayyati: MaqamLibraryEntry(
      maqam: TilawahMaqam.bayyati,
      accentColorHex: 0xFF10B981,
      moodId: 'Khusyuk • Hangat & Mengundang',
      moodEn: 'Humble • Warm & Inviting',
      quranicUsageId:
          'Pembukaan surah, ayat Al-Fatihah, ayat doa & narasi lembut.',
      quranicUsageEn:
          'Opening phrases, Al-Fatihah, supplications & gentle narration.',
      degreeLabels: [
        'Dukar',
        'Segah -¼',
        'Jaharkah',
        'Nawa',
        'Husayni',
        'Ajam',
        'Kardan',
        'Muhayyar',
      ],
      qariClips: [
        MaqamQariClip(
          qariId: 'husary_64',
          surah: 1,
          startAyah: 1,
          endAyah: 4,
          noteId: 'Pembukaan Bayyati tenang & terjaga tartilnya',
          noteEn: 'Measured Bayyati opening in Al-Fatihah',
        ),
        MaqamQariClip(
          qariId: 'alafasy_128',
          surah: 2,
          startAyah: 1,
          endAyah: 5,
          noteId: 'Alur Bayyati pembuka awal Al-Baqarah',
          noteEn: 'Classic Bayyati opening cadence in Al-Baqarah',
        ),
      ],
    ),
    TilawahMaqam.hijaz: MaqamLibraryEntry(
      maqam: TilawahMaqam.hijaz,
      accentColorHex: 0xFFF59E0B,
      moodId: 'Agung • Dramatis & Menggetarkan',
      moodEn: 'Majestic • Dramatic & Awe-Inspiring',
      quranicUsageId:
          'Ayat kebesaran Allah, hari akhir, keagungan wahyu & peringatan.',
      quranicUsageEn:
          'Verses of Divine majesty, Day of Judgment & solemn warnings.',
      degreeLabels: [
        'Dukar',
        'Kurdi',
        'Hijaz +',
        'Nawa',
        'Husayni',
        'Ajam',
        'Kardan',
        'Muhayyar',
      ],
      qariClips: [
        MaqamQariClip(
          qariId: 'abdul_basit_64',
          surah: 59,
          startAyah: 22,
          endAyah: 24,
          noteId: 'Lompatan +3 semitone Asmaul Husna penutup Al-Hasyr',
          noteEn: 'Signature Hijaz interval leap in late Al-Hashr',
        ),
        MaqamQariClip(
          qariId: 'minshawi_128',
          surah: 39,
          startAyah: 67,
          endAyah: 69,
          noteId: 'Penekanan tegas Hijaz ayat kebesaran Ilahi',
          noteEn: 'Powerful Hijaz phrasing in Az-Zumar',
        ),
      ],
    ),
    TilawahMaqam.nahawand: MaqamLibraryEntry(
      maqam: TilawahMaqam.nahawand,
      accentColorHex: 0xFF8B5CF6,
      moodId: 'Syahdu • Lembut & Menyentuh',
      moodEn: 'Emotional • Tender & Heartfelt',
      quranicUsageId:
          'Ayat Al-Fatihah penuh pengharapan, kisah para nabi & munajat malam.',
      quranicUsageEn:
          'Heartfelt prayers, prophetic stories & late-night contemplation.',
      degreeLabels: [
        'Rast',
        'Dukar',
        'Kurd',
        'Jaharkah',
        'Nawa',
        'Hisar',
        'Kardan ♮',
        'Jawab',
      ],
      qariClips: [
        MaqamQariClip(
          qariId: 'alafasy_128',
          surah: 1,
          startAyah: 5,
          endAyah: 7,
          noteId: 'Permohonan syahdu Iyyaaka na‘budu dalam Nahawand',
          noteEn: 'Flowing Nahawand petition in Al-Fatihah',
        ),
        MaqamQariClip(
          qariId: 'ghamadi_40',
          surah: 19,
          startAyah: 1,
          endAyah: 6,
          noteId: 'Nuansa lembut kisah Nabi Zakariya AS',
          noteEn: 'Warm Nahawand narration opening Surah Maryam',
        ),
      ],
    ),
    TilawahMaqam.rast: MaqamLibraryEntry(
      maqam: TilawahMaqam.rast,
      accentColorHex: 0xFF0EA5E9,
      moodId: 'Tegas • Berwibawa & Seimbang',
      moodEn: 'Assertive • Balanced & Dignified',
      quranicUsageId:
          'Ayat hukum, perintah langsung, dzikir agung & pernyataan prinsip.',
      quranicUsageEn:
          'Divine injunctions, authoritative decrees & foundational statements.',
      degreeLabels: [
        'Rast',
        'Dukar',
        'Sikah -¼',
        'Jaharkah',
        'Nawa',
        'Husayni',
        'Awj -¼',
        'Kardan',
      ],
      qariClips: [
        MaqamQariClip(
          qariId: 'husary_64',
          surah: 2,
          startAyah: 255,
          endAyah: 255,
          noteId: 'Ayat Kursi berwibawa dengan kestabilan nada Rast',
          noteEn: 'Measured Rast authority on Ayat al-Kursi',
        ),
        MaqamQariClip(
          qariId: 'sudais_192',
          surah: 3,
          startAyah: 18,
          endAyah: 20,
          noteId: 'Tegas dan jernih pada ayat kesaksian tauhid',
          noteEn: 'Strong Haramain Rast declaration in Ali Imran',
        ),
      ],
    ),
    TilawahMaqam.saba: MaqamLibraryEntry(
      maqam: TilawahMaqam.saba,
      accentColorHex: 0xFFEC4899,
      moodId: 'Haru • Sendu & Penuh Taubat',
      moodEn: 'Sorrowful • Pleading & Penitent',
      quranicUsageId:
          'Ayat ujian kesabaran, permohonan ampun & kesedihan mendalam.',
      quranicUsageEn:
          'Repentance, patience in hardship & poignant emotional scenes.',
      degreeLabels: [
        'Dukar',
        'Segah -¼',
        'Jaharkah',
        'Hijaz b',
        'Husayni',
        'Ajam',
        'Kardan',
        'Muhayyar',
      ],
      qariClips: [
        MaqamQariClip(
          qariId: 'minshawi_128',
          surah: 12,
          startAyah: 84,
          endAyah: 87,
          noteId: 'Duka Nabi Ya‘qub AS berbalut cengkok Saba klasik',
          noteEn: 'Poignant Saba delivery in Surah Yusuf',
        ),
        MaqamQariClip(
          qariId: 'abdul_basit_64',
          surah: 39,
          startAyah: 53,
          endAyah: 55,
          noteId: 'Seruan taubat penuh haru Laa taqnathuu',
          noteEn: 'Deeply moving Saba mercy call in Az-Zumar',
        ),
      ],
    ),
    TilawahMaqam.sika: MaqamLibraryEntry(
      maqam: TilawahMaqam.sika,
      accentColorHex: 0xFF14B8A6,
      moodId: 'Sejuk • Cerah & Penuh Harap',
      moodEn: 'Serene • Bright & Uplifting',
      quranicUsageId:
          'Ayat kabar gembira, nikmat surga & pengikat haru dengan harapan.',
      quranicUsageEn:
          'Glad tidings, gardens of mercy & gentle joyous transitions.',
      degreeLabels: [
        'Sikah -¼',
        'Jaharkah',
        'Nawa -¼',
        'Husayni',
        'Awj -¼',
        'Kardan -¼',
        'Muhayyar -¼',
        'Jawab',
      ],
      qariClips: [
        MaqamQariClip(
          qariId: 'alafasy_128',
          surah: 93,
          startAyah: 1,
          endAyah: 8,
          noteId: 'Kelembutan +1.5 & +3.5 nada khas Sika di Surah Ad-Dhuha',
          noteEn: 'Quarter-tone Sika brightness across Ad-Dhuha',
        ),
        MaqamQariClip(
          qariId: 'minshawi_128',
          surah: 9,
          startAyah: 111,
          endAyah: 112,
          noteId: 'Nuansa sejuk wa basysyiril mu‘minin',
          noteEn: 'Lifting Sika cadences in At-Tawbah',
        ),
      ],
    ),
    TilawahMaqam.ajam: MaqamLibraryEntry(
      maqam: TilawahMaqam.ajam,
      accentColorHex: 0xFF3B82F6,
      moodId: 'Ceria • Megah & Optimis',
      moodEn: 'Triumphant • Bright & Declarative',
      quranicUsageId:
          'Ayat kemenangan iman, keagungan ciptaan Allah & janji kemuliaan.',
      quranicUsageEn:
          'Verses of victory, cosmic majesty & confident praise.',
      degreeLabels: [
        'Ajam',
        'Iraq',
        'Buselik',
        'Jaharkah',
        'Nawa',
        'Husayni',
        'Mahur',
        'Jawab',
      ],
      qariClips: [
        MaqamQariClip(
          qariId: 'sudais_192',
          surah: 67,
          startAyah: 1,
          endAyah: 4,
          noteId: 'Skala mayor murni penuh wibawa membuka Tabarakalladzi',
          noteEn: 'Clear major Ajam opening of Surah Al-Mulk',
        ),
        MaqamQariClip(
          qariId: 'alafasy_128',
          surah: 110,
          startAyah: 1,
          endAyah: 3,
          noteId: 'Optimisme kemenangan An-Nashr dalam Maqam Ajam',
          noteEn: 'Joyful Ajam triumph in Surah An-Nasr',
        ),
      ],
    ),
    TilawahMaqam.kurd: MaqamLibraryEntry(
      maqam: TilawahMaqam.kurd,
      accentColorHex: 0xFF6366F1,
      moodId: 'Puitis • Mengalir & Menyentuh Hati',
      moodEn: 'Lyrical • Modern & Deeply Expressive',
      quranicUsageId:
          'Gaya tilawah Haramain/modern, ayat rahmat, Surah Ar-Rahman & tasbih.',
      quranicUsageEn:
          'Modern expressive style, mercy verses & Ar-Rahman refrains.',
      degreeLabels: [
        'Dukar',
        'Kurdi b',
        'Jaharkah',
        'Nawa',
        'Husayni',
        'Ajam b',
        'Kardan b',
        'Muhayyar',
      ],
      qariClips: [
        MaqamQariClip(
          qariId: 'alafasy_128',
          surah: 55,
          startAyah: 1,
          endAyah: 13,
          noteId: 'Cengkok Kurd mengalir halus & populer pada Ar-Rahman',
          noteEn: 'Expressive Kurd phrasing opening Surah Ar-Rahman',
        ),
        MaqamQariClip(
          qariId: 'ghamadi_40',
          surah: 36,
          startAyah: 55,
          endAyah: 58,
          noteId: 'Ketenangan lembut salamun qawlan min rabbin rahim',
          noteEn: 'Gentle lyrical Kurd passage in Surah Ya-Sin',
        ),
      ],
    ),
  };

  static MaqamLibraryEntry libraryEntryFor(TilawahMaqam m) =>
      libraryCatalog[m] ?? libraryCatalog[TilawahMaqam.bayyati]!;

  /// Quick base contours (kept aligned with legacy callers while enriched for 7 Maqamat).
  static final Map<TilawahMaqam, List<double>> maqamContours = {
    for (final m in TilawahMaqam.values)
      m: defaultPresetFor(m, level: MaqamLevel.nawa).curveSemitones,
  };

  /// Smoothly interpolates sparse keyframe waypoints [(timeFrac, semitone)] into [steps] samples.
  static List<double> _interpolateWaypoints(
    List<(double, double)> waypoints, {
    int steps = 56,
  }) {
    if (waypoints.isEmpty) return List<double>.filled(steps, 0.0);
    if (waypoints.length == 1) {
      return List<double>.filled(steps, waypoints.first.$2);
    }
    final out = <double>[];
    for (int i = 0; i < steps; i++) {
      final t = i / (steps - 1);
      int seg = 0;
      while (seg < waypoints.length - 2 && t > waypoints[seg + 1].$1) {
        seg++;
      }
      final t0 = waypoints[seg].$1;
      final v0 = waypoints[seg].$2;
      final t1 = waypoints[seg + 1].$1;
      final v1 = waypoints[seg + 1].$2;
      final span = (t1 - t0).abs();
      final local = span < 1e-5 ? 0.0 : ((t - t0) / span).clamp(0.0, 1.0);
      // Smooth cosine easing for organic vocal glissando
      final eased = (1.0 - math.cos(local * math.pi)) * 0.5;
      out.add(v0 * (1.0 - eased) + v1 * eased);
    }
    return out;
  }

  static final List<MaqamPhrasePreset> builtInPresets = _buildPresetCatalog();

  static List<MaqamPhrasePreset> _buildPresetCatalog() {
    return [
      // 1. NAHAWAND (Minor harmonis Arab: 0, 2, 3, 5, 7, 8, 11, 12)
      MaqamPhrasePreset(
        id: 'nahawand_qarar',
        maqam: TilawahMaqam.nahawand,
        level: MaqamLevel.qarar,
        titleId: 'Nahawand • Pembuka Syahdu (Basmalah)',
        titleEn: 'Nahawand • Qarar Opening (Basmalah)',
        arabicText: 'بِسْمِ ٱللَّهِ ٱلرَّحْمَـٰنِ ٱلرَّحِيمِ',
        referenceDesc: 'Al-Fatihah : 1 • Naik lembut ke derajat ke-3 (minor) lalu turun ke Qarar',
        linkedSurah: 1,
        linkedAyah: 1,
        durationSeconds: 4.5,
        curveSemitones: _interpolateWaypoints(const [
          (0.00, 0.0),
          (0.16, 2.0),
          (0.32, 3.0),
          (0.46, 5.0),
          (0.58, 3.0),
          (0.72, 2.0),
          (0.84, 3.0),
          (0.92, 1.5),
          (1.00, 0.0),
        ]),
        cues: const [
          MaqamCueMarker(progress: 0.05, arabicLabel: 'بِسْمِ'),
          MaqamCueMarker(progress: 0.30, arabicLabel: 'ٱللَّهِ'),
          MaqamCueMarker(progress: 0.55, arabicLabel: 'ٱلرَّحْمَـٰنِ'),
          MaqamCueMarker(progress: 0.84, arabicLabel: 'ٱلرَّحِيمِ'),
        ],
      ),
      MaqamPhrasePreset(
        id: 'nahawand_nawa',
        maqam: TilawahMaqam.nahawand,
        level: MaqamLevel.nawa,
        titleId: 'Nahawand • Nawa (Ar-Rahmanir-Rahim)',
        titleEn: 'Nahawand • Nawa Register',
        arabicText: 'ٱلرَّحْمَـٰنِ ٱلرَّحِيمِ',
        referenceDesc: 'Al-Fatihah : 3 • Naik bertumpu di derajat ke-4/5 lalu berayun di nada ke-3',
        linkedSurah: 1,
        linkedAyah: 3,
        durationSeconds: 4.2,
        curveSemitones: _interpolateWaypoints(const [
          (0.00, 2.0),
          (0.18, 3.0),
          (0.34, 5.0),
          (0.48, 7.0),
          (0.60, 5.0),
          (0.74, 3.0),
          (0.86, 5.0),
          (0.94, 3.0),
          (1.00, 2.0),
        ]),
        cues: const [
          MaqamCueMarker(progress: 0.12, arabicLabel: 'ٱلرَّحْمَـٰنِ'),
          MaqamCueMarker(progress: 0.65, arabicLabel: 'ٱلرَّحِيمِ'),
        ],
      ),
      MaqamPhrasePreset(
        id: 'nahawand_jawab',
        maqam: TilawahMaqam.nahawand,
        level: MaqamLevel.jawab,
        titleId: 'Nahawand • Jawab Tinggi (Cengkok Asli)',
        titleEn: 'Nahawand • Jawab High Phrase',
        arabicText: 'إِيَّاكَ نَعْبُدُ وَإِيَّاكَ نَسْتَعِينُ',
        referenceDesc: 'Al-Fatihah : 5 • Puncak ke-8 (G#/Ab) & ke-7 (G) lalu menyusut ke Nawa',
        linkedSurah: 1,
        linkedAyah: 5,
        durationSeconds: 5.0,
        curveSemitones: _interpolateWaypoints(const [
          (0.00, 3.0),
          (0.15, 5.0),
          (0.30, 7.0),
          (0.42, 8.0),
          (0.54, 7.0),
          (0.65, 8.0),
          (0.76, 5.0),
          (0.88, 3.0),
          (1.00, 2.0),
        ]),
        cues: const [
          MaqamCueMarker(progress: 0.08, arabicLabel: 'إِيَّاكَ'),
          MaqamCueMarker(progress: 0.35, arabicLabel: 'نَعْبُدُ'),
          MaqamCueMarker(progress: 0.62, arabicLabel: 'وَإِيَّاكَ'),
          MaqamCueMarker(progress: 0.85, arabicLabel: 'نَسْتَعِينُ'),
        ],
      ),
      MaqamPhrasePreset(
        id: 'nahawand_qafalah',
        maqam: TilawahMaqam.nahawand,
        level: MaqamLevel.qafalah,
        titleId: 'Nahawand • Penutup Qafalah (Waqaf Mad)',
        titleEn: 'Nahawand • Closing Qafalah Cadence',
        arabicText: 'وَلَا ٱلضَّآلِّينَ',
        referenceDesc: 'Al-Fatihah : 7 • Tahan Mad 6 harakat dengan nada sensitif (-1 st) menuju Qarar 0',
        linkedSurah: 1,
        linkedAyah: 7,
        durationSeconds: 5.4,
        curveSemitones: _interpolateWaypoints(const [
          (0.00, 5.0),
          (0.20, 7.0),
          (0.38, 5.0),
          (0.56, 3.0),
          (0.70, 2.0),
          (0.80, -1.0),
          (0.88, 2.0),
          (0.95, 0.0),
          (1.00, 0.0),
        ]),
        cues: const [
          MaqamCueMarker(progress: 0.12, arabicLabel: 'وَلَا'),
          MaqamCueMarker(progress: 0.45, arabicLabel: 'ٱلضَّآلِّيـ'),
          MaqamCueMarker(progress: 0.88, arabicLabel: 'ـنَ'),
        ],
      ),

      // 2. BAYYATI (0, 1.5 [3/4], 3.0, 5.0, 7.0, 8.0, 10.0)
      MaqamPhrasePreset(
        id: 'bayyati_qarar',
        maqam: TilawahMaqam.bayyati,
        level: MaqamLevel.qarar,
        titleId: 'Bayyati • Qarar Al-Hamd (Pembuka Khas)',
        titleEn: 'Bayyati • Qarar Opening',
        arabicText: 'ٱلْحَمْدُ لِلَّهِ رَبِّ ٱلْعَـٰلَمِينَ',
        referenceDesc: 'Al-Fatihah : 2 • Sentuhan seperempat nada (+1.5 st) khas Bayyati yang syahdu',
        linkedSurah: 1,
        linkedAyah: 2,
        durationSeconds: 4.5,
        curveSemitones: _interpolateWaypoints(const [
          (0.00, 0.0),
          (0.18, 1.5),
          (0.36, 3.0),
          (0.52, 1.5),
          (0.68, 3.0),
          (0.82, 1.5),
          (1.00, 0.0),
        ]),
        cues: const [
          MaqamCueMarker(progress: 0.08, arabicLabel: 'ٱلْحَمْدُ'),
          MaqamCueMarker(progress: 0.35, arabicLabel: 'لِلَّهِ'),
          MaqamCueMarker(progress: 0.62, arabicLabel: 'رَبِّ'),
          MaqamCueMarker(progress: 0.86, arabicLabel: 'ٱلْعَـٰلَمِينَ'),
        ],
      ),
      MaqamPhrasePreset(
        id: 'bayyati_nawa',
        maqam: TilawahMaqam.bayyati,
        level: MaqamLevel.nawa,
        titleId: 'Bayyati • Nawa / Syuri',
        titleEn: 'Bayyati • Nawa / Shuri',
        arabicText: 'مَـٰلِكِ يَوْمِ ٱلدِّينِ',
        referenceDesc: 'Al-Fatihah : 4 • Mengambang di kuart (+5 st) lalu turun melalui +1.5 st',
        linkedSurah: 1,
        linkedAyah: 4,
        durationSeconds: 4.2,
        curveSemitones: _interpolateWaypoints(const [
          (0.00, 1.5),
          (0.18, 3.0),
          (0.36, 5.0),
          (0.52, 7.0),
          (0.66, 5.0),
          (0.80, 3.0),
          (0.90, 1.5),
          (1.00, 0.0),
        ]),
        cues: const [
          MaqamCueMarker(progress: 0.12, arabicLabel: 'مَـٰلِكِ'),
          MaqamCueMarker(progress: 0.45, arabicLabel: 'يَوْمِ'),
          MaqamCueMarker(progress: 0.80, arabicLabel: 'ٱلدِّينِ'),
        ],
      ),
      MaqamPhrasePreset(
        id: 'bayyati_jawab',
        maqam: TilawahMaqam.bayyati,
        level: MaqamLevel.jawab,
        titleId: 'Bayyati • Jawab Muhayyar',
        titleEn: 'Bayyati • Jawab Muhayyar',
        arabicText: 'قُلْ هُوَ ٱللَّهُ أَحَدٌ',
        referenceDesc: 'Al-Ikhlas : 1 • Puncak oktaf atas (+10..+12 st) lalu menukik mulus ke Nawa',
        linkedSurah: 112,
        linkedAyah: 1,
        durationSeconds: 4.4,
        curveSemitones: _interpolateWaypoints(const [
          (0.00, 5.0),
          (0.20, 8.0),
          (0.40, 10.0),
          (0.55, 8.0),
          (0.72, 5.0),
          (0.86, 3.0),
          (1.00, 1.5),
        ]),
        cues: const [
          MaqamCueMarker(progress: 0.12, arabicLabel: 'قُلْ'),
          MaqamCueMarker(progress: 0.36, arabicLabel: 'هُوَ ٱللَّهُ'),
          MaqamCueMarker(progress: 0.78, arabicLabel: 'أَحَدٌ'),
        ],
      ),

      // 3. HIJAZ (0, 1.0, 4.0, 5.0, 7.0, 8.0, 10.0)
      MaqamPhrasePreset(
        id: 'hijaz_nawa',
        maqam: TilawahMaqam.hijaz,
        level: MaqamLevel.nawa,
        titleId: 'Hijaz • Asli (Lompatan Khas +3 Semitone)',
        titleEn: 'Hijaz • Signature Augmented Step',
        arabicText: 'إِنَّا أَعْطَيْنَـٰكَ ٱلْكَوْثَرَ',
        referenceDesc: 'Al-Kautsar : 1 • Dari +1.0 langsung melompat lebar ke +4.0 & +5.0 st',
        linkedSurah: 108,
        linkedAyah: 1,
        durationSeconds: 4.4,
        curveSemitones: _interpolateWaypoints(const [
          (0.00, 0.0),
          (0.16, 1.0),
          (0.32, 4.0),
          (0.48, 5.0),
          (0.64, 4.0),
          (0.78, 1.0),
          (0.90, 4.0),
          (1.00, 0.0),
        ]),
        cues: const [
          MaqamCueMarker(progress: 0.12, arabicLabel: 'إِنَّا'),
          MaqamCueMarker(progress: 0.44, arabicLabel: 'أَعْطَيْنَـٰكَ'),
          MaqamCueMarker(progress: 0.80, arabicLabel: 'ٱلْكَوْثَرَ'),
        ],
      ),
      MaqamPhrasePreset(
        id: 'hijaz_jawab',
        maqam: TilawahMaqam.hijaz,
        level: MaqamLevel.jawab,
        titleId: 'Hijaz • Kar Kurd / Jawab Puncak',
        titleEn: 'Hijaz • Jawab Peak Climax',
        arabicText: 'ٱهْدِنَا ٱلصِّرَٰطَ ٱلْمُسْتَقِيمَ',
        referenceDesc: 'Al-Fatihah : 6 • Membumbung ke +7..+8 st lalu menutup turun lewat +4 -> +1 -> 0',
        linkedSurah: 1,
        linkedAyah: 6,
        durationSeconds: 4.8,
        curveSemitones: _interpolateWaypoints(const [
          (0.00, 4.0),
          (0.20, 5.0),
          (0.38, 7.0),
          (0.52, 8.0),
          (0.66, 5.0),
          (0.80, 4.0),
          (0.90, 1.0),
          (1.00, 0.0),
        ]),
        cues: const [
          MaqamCueMarker(progress: 0.12, arabicLabel: 'ٱهْدِنَا'),
          MaqamCueMarker(progress: 0.45, arabicLabel: 'ٱلصِّرَٰطَ'),
          MaqamCueMarker(progress: 0.80, arabicLabel: 'ٱلْمُسْتَقِيمَ'),
        ],
      ),

      // 4. RAST (0, 2.0, 3.5 [3/4], 5.0, 7.0, 9.0, 10.5)
      MaqamPhrasePreset(
        id: 'rast_nawa',
        maqam: TilawahMaqam.rast,
        level: MaqamLevel.nawa,
        titleId: 'Rast • Tegas & Berwibawa',
        titleEn: 'Rast • Noble & Majestic Curve',
        arabicText: 'قُلْ أَعُوذُ بِرَبِّ ٱلنَّاسِ',
        referenceDesc: 'An-Nas : 1 • Tangga naik berwibawa lewat seperempat nada (+3.5 st) ke kuart (+5/+7)',
        linkedSurah: 114,
        linkedAyah: 1,
        durationSeconds: 4.5,
        curveSemitones: _interpolateWaypoints(const [
          (0.00, 0.0),
          (0.18, 2.0),
          (0.34, 3.5),
          (0.50, 5.0),
          (0.66, 7.0),
          (0.80, 5.0),
          (0.90, 3.5),
          (1.00, 0.0),
        ]),
        cues: const [
          MaqamCueMarker(progress: 0.10, arabicLabel: 'قُلْ'),
          MaqamCueMarker(progress: 0.36, arabicLabel: 'أَعُوذُ'),
          MaqamCueMarker(progress: 0.64, arabicLabel: 'بِرَبِّ'),
          MaqamCueMarker(progress: 0.86, arabicLabel: 'ٱلنَّاسِ'),
        ],
      ),

      // 5. SABA (0, 1.5, 3.0, 4.0, 7.0, 8.0, 10.0)
      MaqamPhrasePreset(
        id: 'saba_nawa',
        maqam: TilawahMaqam.saba,
        level: MaqamLevel.nawa,
        titleId: 'Saba • Haru & Puncak Spiritual',
        titleEn: 'Saba • Poignant Spiritual Curve',
        arabicText: 'إِنَّ ٱللَّهَ مَعَ ٱلصَّـٰبِرِينَ',
        referenceDesc: 'Al-Baqarah : 153 • Penekanan menyayat di +3.0 & +4.0 (diminished 4th) khas Saba',
        linkedSurah: 2,
        linkedAyah: 153,
        durationSeconds: 4.6,
        curveSemitones: _interpolateWaypoints(const [
          (0.00, 1.5),
          (0.18, 3.0),
          (0.34, 4.0),
          (0.50, 3.0),
          (0.66, 4.0),
          (0.80, 1.5),
          (0.90, 3.0),
          (1.00, 0.0),
        ]),
        cues: const [
          MaqamCueMarker(progress: 0.12, arabicLabel: 'إِنَّ ٱللَّهَ'),
          MaqamCueMarker(progress: 0.45, arabicLabel: 'مَعَ'),
          MaqamCueMarker(progress: 0.78, arabicLabel: 'ٱلصَّـٰبِرِينَ'),
        ],
      ),

      // 6. SIKA (0, 1.5, 3.5, 5.0, 6.5, 8.5, 10.5)
      MaqamPhrasePreset(
        id: 'sika_nawa',
        maqam: TilawahMaqam.sika,
        level: MaqamLevel.nawa,
        titleId: 'Sika • Sejuk Penuh Harap',
        titleEn: 'Sika • Uplifting & Radiant',
        arabicText: 'وَبَشِّرِ ٱلْمُؤْمِنِينَ',
        referenceDesc: 'At-Taubah : 112 • Melodi melompat ringan di +1.5 & +3.5 lalu bersandar lembut',
        durationSeconds: 4.2,
        curveSemitones: _interpolateWaypoints(const [
          (0.00, 0.0),
          (0.20, 3.5),
          (0.38, 5.0),
          (0.55, 6.5),
          (0.72, 3.5),
          (0.86, 1.5),
          (1.00, 0.0),
        ]),
        cues: const [
          MaqamCueMarker(progress: 0.18, arabicLabel: 'وَبَشِّرِ'),
          MaqamCueMarker(progress: 0.68, arabicLabel: 'ٱلْمُؤْمِنِينَ'),
        ],
      ),

      // 7. AJAM / JIHARKAH (0, 2.0, 4.0, 5.0, 7.0, 9.0, 11.0, 12.0)
      MaqamPhrasePreset(
        id: 'ajam_nawa',
        maqam: TilawahMaqam.ajam,
        level: MaqamLevel.nawa,
        titleId: 'Ajam / Jiharkah • Megah & Ceria',
        titleEn: 'Ajam / Jiharkah • Bright & Uplifting',
        arabicText: 'تَبَـٰرَكَ ٱلَّذِى بِيَدِهِ ٱلْمُلْكُ',
        referenceDesc: 'Al-Mulk : 1 • Skala mayor terang (+4, +5, +7 st) penuh keagungan',
        linkedSurah: 67,
        linkedAyah: 1,
        durationSeconds: 4.6,
        curveSemitones: _interpolateWaypoints(const [
          (0.00, 0.0),
          (0.18, 2.0),
          (0.36, 4.0),
          (0.54, 7.0),
          (0.70, 5.0),
          (0.84, 4.0),
          (0.92, 2.0),
          (1.00, 0.0),
        ]),
        cues: const [
          MaqamCueMarker(progress: 0.12, arabicLabel: 'تَبَـٰرَكَ'),
          MaqamCueMarker(progress: 0.42, arabicLabel: 'ٱلَّذِى'),
          MaqamCueMarker(progress: 0.66, arabicLabel: 'بِيَدِهِ'),
          MaqamCueMarker(progress: 0.86, arabicLabel: 'ٱلْمُلْكُ'),
        ],
      ),

      // 8. KURD (0, 1.0, 3.0, 5.0, 7.0, 8.0, 10.0, 12.0)
      MaqamPhrasePreset(
        id: 'kurd_nawa',
        maqam: TilawahMaqam.kurd,
        level: MaqamLevel.nawa,
        titleId: 'Kurd • Puitis & Mengalir',
        titleEn: 'Kurd • Lyrical & Expressive',
        arabicText: 'فَبِأَىِّ ءَالَآءِ رَبِّكُمَا تُكَذِّبَانِ',
        referenceDesc: 'Ar-Rahman : 13 • Sentuhan half-step +1 semitone yang syahdu & populer',
        linkedSurah: 55,
        linkedAyah: 13,
        durationSeconds: 4.5,
        curveSemitones: _interpolateWaypoints(const [
          (0.00, 0.0),
          (0.16, 1.0),
          (0.32, 3.0),
          (0.50, 5.0),
          (0.66, 7.0),
          (0.80, 3.0),
          (0.91, 1.0),
          (1.00, 0.0),
        ]),
        cues: const [
          MaqamCueMarker(progress: 0.14, arabicLabel: 'فَبِأَىِّ'),
          MaqamCueMarker(progress: 0.42, arabicLabel: 'ءَالَآءِ'),
          MaqamCueMarker(progress: 0.68, arabicLabel: 'رَبِّكُمَا'),
          MaqamCueMarker(progress: 0.88, arabicLabel: 'تُكَذِّبَانِ'),
        ],
      ),
    ];
  }

  /// Returns all built-in presets matching [maqam].
  static List<MaqamPhrasePreset> presetsFor(TilawahMaqam maqam) =>
      builtInPresets.where((p) => p.maqam == maqam).toList(growable: false);

  /// Returns the primary preset for [maqam] and [level], synthesizing an
  /// authentic Thabaqah-adapted contour from the Maqam's microtonal scale degrees
  /// when a hand-authored preset for that register isn't explicitly listed.
  static MaqamPhrasePreset defaultPresetFor(
    TilawahMaqam maqam, {
    MaqamLevel level = MaqamLevel.nawa,
  }) {
    for (final p in builtInPresets) {
      if (p.maqam == maqam && p.level == level) return p;
    }
    final deg = maqamScaleDegrees[maqam] ?? const [0.0, 2.0, 3.0, 5.0, 7.0, 8.0, 10.0, 12.0];
    MaqamPhrasePreset? base;
    for (final p in builtInPresets) {
      if (p.maqam == maqam) {
        base = p;
        break;
      }
    }
    base ??= builtInPresets.first;

    final List<(double, double)> wp = switch (level) {
      MaqamLevel.qarar => [
          (0.00, deg[0]),
          (0.22, deg[1]),
          (0.45, deg[2]),
          (0.68, deg[1]),
          (0.85, deg[2] * 0.5),
          (1.00, deg[0]),
        ],
      MaqamLevel.nawa => [
          (0.00, deg[1]),
          (0.20, deg[3]),
          (0.42, deg[4]),
          (0.65, deg[3]),
          (0.85, deg[2]),
          (1.00, deg[0]),
        ],
      MaqamLevel.jawab => [
          (0.00, deg[3]),
          (0.20, deg[4]),
          (0.42, deg[6]),
          (0.58, deg[7]),
          (0.75, deg[5]),
          (0.90, deg[3]),
          (1.00, deg[1]),
        ],
      MaqamLevel.qafalah => [
          (0.00, deg[4]),
          (0.22, deg[5]),
          (0.46, deg[3]),
          (0.68, deg[2]),
          (0.82, deg[1]),
          (0.92, -1.0),
          (1.00, deg[0]),
        ],
    };

    return MaqamPhrasePreset(
      id: '${maqam.name}_${level.name}_dynamic',
      maqam: maqam,
      level: level,
      titleId: '${maqamName(maqam)} • Register ${levelName(level)}',
      titleEn: '${maqamName(maqam)} • ${levelName(level)} Register',
      arabicText: base.arabicText,
      referenceDesc:
          'Pola ${levelName(level)} berbasis tangga nada mikrotonal ${maqamName(maqam)}',
      linkedSurah: base.linkedSurah,
      linkedAyah: base.linkedAyah,
      durationSeconds: 4.5,
      curveSemitones: _interpolateWaypoints(wp),
      cues: base.cues,
    );
  }

  /// Generates a progressive 8-step Sullam (scale ladder) exercise for [maqam]
  /// ascending through authentic Arab quarter-tone degrees and descending cleanly.
  static MaqamPhrasePreset sullamExerciseFor(TilawahMaqam maqam) {
    final deg = maqamScaleDegrees[maqam]!;
    final waypoints = <(double, double)>[];
    final seq = <double>[
      deg[0],
      deg[1],
      deg[2],
      deg[3],
      deg[4],
      deg[5],
      deg[4],
      deg[3],
      deg[2],
      deg[1],
      deg[0],
    ];
    for (int i = 0; i < seq.length; i++) {
      waypoints.add((i / (seq.length - 1), seq[i]));
    }
    return MaqamPhrasePreset(
      id: 'sullam_${maqam.name}',
      maqam: maqam,
      level: MaqamLevel.qarar,
      titleId: 'Tangga Nada (Sullam) ${maqamName(maqam)}',
      titleEn: '${maqamName(maqam)} Scale Ladder (Sullam)',
      arabicText: 'لَا إِلَـٰهَ إِلَّا ٱللَّهُ — أَ أُ إِ',
      referenceDesc:
          'Latihan tangga nada mikrotonal ${maqamName(maqam)} naik-turun perlahan',
      durationSeconds: 5.5,
      curveSemitones: _interpolateWaypoints(waypoints, steps: 66),
    );
  }

  static String maqamName(TilawahMaqam m) => switch (m) {
        TilawahMaqam.bayyati => 'Bayyati',
        TilawahMaqam.hijaz => 'Hijaz',
        TilawahMaqam.nahawand => 'Nahawand',
        TilawahMaqam.rast => 'Rast',
        TilawahMaqam.saba => 'Saba',
        TilawahMaqam.sika => 'Sika',
        TilawahMaqam.ajam => 'Ajam',
        TilawahMaqam.kurd => 'Kurd',
      };

  static String maqamArabicName(TilawahMaqam m) => switch (m) {
        TilawahMaqam.bayyati => 'البياتي',
        TilawahMaqam.hijaz => 'الحجاز',
        TilawahMaqam.nahawand => 'النهاوند',
        TilawahMaqam.rast => 'الرست',
        TilawahMaqam.saba => 'الصبا',
        TilawahMaqam.sika => 'السيكاه',
        TilawahMaqam.ajam => 'العجم',
        TilawahMaqam.kurd => 'الكرد',
      };

  static String levelName(MaqamLevel l) => switch (l) {
        MaqamLevel.qarar => 'Qarar',
        MaqamLevel.nawa => 'Nawa',
        MaqamLevel.jawab => 'Jawab',
        MaqamLevel.qafalah => 'Qafalah',
      };

  static String maqamDescription(TilawahMaqam m) => switch (m) {
        TilawahMaqam.bayyati =>
          'Lembut, tenang & khusyuk (pakai ¼ nada) — pembuka paling populer dalam tilawah',
        TilawahMaqam.hijaz =>
          'Tajam, menyentuh & dramatis dengan lompatan 3 semitone — ayat peringatan & ketegasan',
        TilawahMaqam.nahawand =>
          'Syahdu, minor halus & menyentuh hati — khas ayat doa, munajat & kisah',
        TilawahMaqam.rast =>
          'Tegas, agung & berwibawa (ada ¼ nada di ke-3 & 7) — khas ayat hukum & pujian',
        TilawahMaqam.saba =>
          'Haru mendalam & penuh perenungan — interval sempit yang menyayat perasaan',
        TilawahMaqam.sika =>
          'Cerah, sejuk & melankolis penuh harap — sering menutup atau menyambung ayat kabar gembira',
        TilawahMaqam.ajam =>
          'Terang, ceria & megah (skala mayor murni) — cocok untuk ayat kabar gembira & surga',
        TilawahMaqam.kurd =>
          'Puitis, lembut & ekspresif modern (+1 semitone khas Kurd) — populer di bacaan Haramain',
      };

  /// Loads persisted vocal tonic calibration, vocal range & studio toggles from SharedPreferences.
  Future<void> loadPreferences() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final savedAuto = prefs.getBool(_prefAutoTonicKey);
      if (savedAuto != null) {
        autoTonicEnabledNotifier.value = savedAuto;
      }
      final savedTonic = prefs.getDouble(_prefTonicKey);
      if (savedTonic != null && savedTonic >= 80.0 && savedTonic <= 360.0) {
        userTonicHzNotifier.value = savedTonic;
      }
      final savedMin = prefs.getDouble(_prefVocalMinHzKey);
      if (savedMin != null && savedMin >= 65.0 && savedMin <= 360.0) {
        vocalMinHzNotifier.value = savedMin;
      }
      final savedMax = prefs.getDouble(_prefVocalMaxHzKey);
      if (savedMax != null && savedMax >= 90.0 && savedMax <= 600.0) {
        vocalMaxHzNotifier.value = savedMax;
      }
      final savedHp = prefs.getBool(_prefHeadphoneModeKey);
      if (savedHp != null) {
        headphoneModeNotifier.value = savedHp;
      }
      final savedOrig = prefs.getBool(_prefUseOriginalKey);
      if (savedOrig != null) {
        useOriginalKeyNotifier.value = savedOrig;
      }
    } catch (_) {}
  }

  /// Toggles headphone monitor mode (lowers quiet vocal RMS floor safely when speakers don't leak).
  Future<void> setHeadphoneMode(bool enabled) async {
    headphoneModeNotifier.value = enabled;
    revision.value++;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_prefHeadphoneModeKey, enabled);
    } catch (_) {}
  }

  /// Toggles between personal calibrated Qarar key and classical Maqam pedagogy key.
  Future<void> setUseOriginalKey(bool enabled) async {
    useOriginalKeyNotifier.value = enabled;
    revision.value++;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_prefUseOriginalKey, enabled);
    } catch (_) {}
  }

  /// Persists personal comfort vocal low/high limits (Hz) measured by the 3-step Vocal Range Finder.
  Future<void> setVocalRange({double? minHz, double? maxHz}) async {
    vocalMinHzNotifier.value =
        minHz == null ? null : minHz.clamp(65.0, 360.0);
    vocalMaxHzNotifier.value =
        maxHz == null ? null : maxHz.clamp(90.0, 600.0);
    revision.value++;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (vocalMinHzNotifier.value == null) {
        await prefs.remove(_prefVocalMinHzKey);
      } else {
        await prefs.setDouble(_prefVocalMinHzKey, vocalMinHzNotifier.value!);
      }
      if (vocalMaxHzNotifier.value == null) {
        await prefs.remove(_prefVocalMaxHzKey);
      } else {
        await prefs.setDouble(_prefVocalMaxHzKey, vocalMaxHzNotifier.value!);
      }
    } catch (_) {}
  }

  /// Toggles dynamic Auto-Qarar tracking that centers live plots onto the singer's voice.
  Future<void> setAutoTonicEnabled(bool enabled) async {
    autoTonicEnabledNotifier.value = enabled;
    revision.value++;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_prefAutoTonicKey, enabled);
    } catch (_) {}
  }

  /// Sets or persists a user vocal Qarar / tonic frequency (Hz),
  /// smoothly re-normalizing all live samples without losing them.
  Future<void> setUserTonicHz(
    double hz, {
    bool disableAutoLock = false,
    bool persist = true,
  }) async {
    if (disableAutoLock) {
      autoTonicEnabledNotifier.value = false;
    }
    final clamped = hz.clamp(80.0, 360.0);
    userTonicHzNotifier.value = clamped;
    for (int i = 0; i < _samples.length; i++) {
      final s = _samples[i];
      _samples[i] = PitchSample(
        timestampMs: s.timestampMs,
        hz: s.hz,
        semitoneRelTonic: s.isVoiced
            ? _hzToSemitones(s.hz, clamped).clamp(-16.0, 16.0)
            : 0.0,
        confidence: s.confidence,
        rms: s.rms,
      );
    }
    revision.value++;
    if (persist) {
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setDouble(_prefTonicKey, clamped);
        if (disableAutoLock) {
          await prefs.setBool(_prefAutoTonicKey, false);
        }
      } catch (_) {}
    }
  }

  /// Starts 1.5–2s vocal tonic calibration ("Ucapkan Aaa... nada nyaman").
  void startCalibration() {
    _calibrationHz.clear();
    isCalibratingNotifier.value = true;
    revision.value++;
  }

  /// Extracts a trimmed percentile pitch (Hz) from active calibration frames
  /// without mutating [userTonicHz] directly; shared by 1-step & 3-step wizards.
  double? finishCalibrationSample({double quantile = 0.5}) {
    isCalibratingNotifier.value = false;
    if (_calibrationHz.length < 4) {
      revision.value++;
      return null;
    }
    final sorted = List<double>.from(_calibrationHz)..sort();
    final start = (sorted.length * 0.15).floor();
    final end = math.max(start + 1, (sorted.length * 0.85).ceil());
    final trimmed = sorted.sublist(start, end);
    if (trimmed.length == 1) {
      revision.value++;
      return trimmed.first;
    }
    final q = quantile.clamp(0.0, 1.0);
    if ((q - 0.5).abs() < 0.08) {
      revision.value++;
      return trimmed.reduce((a, b) => a + b) / trimmed.length;
    }
    final idx = (q * (trimmed.length - 1)).round().clamp(0, trimmed.length - 1);
    revision.value++;
    return trimmed[idx];
  }

  /// Finishes vocal calibration, sets personal Qarar from median stable Hz, and returns it.
  Future<double?> finishCalibration() async {
    final avg = finishCalibrationSample(quantile: 0.5);
    if (avg == null) return null;
    await setUserTonicHz(avg, disableAutoLock: true);
    return avg;
  }

  /// Computes instantaneous microtonal tuner readout relative to [maqam] scale degrees.
  MicrotonalTunerReading? computeTunerReading({
    required double hz,
    required TilawahMaqam maqam,
    double? referenceTonicHz,
  }) {
    if (hz <= 0.0) return null;
    final double tonic = (referenceTonicHz ?? effectiveGuideTonicHz(maqam))
        .clamp(75.0, 420.0);
    final double st = _hzToSemitones(hz, tonic);
    final degrees = maqamScaleDegrees[maqam] ?? const [0.0, 2.0, 3.0, 5.0, 7.0];
    final labels = libraryEntryFor(maqam).degreeLabels;

    int bestIdx = 0;
    double bestOctaveDeg = degrees.first;
    double bestDiff = double.infinity;

    // Fold scale across -1..+1 octaves so low Qarar dips & high Jawab register stay accurate
    for (int oct = -1; oct <= 1; oct++) {
      for (int i = 0; i < degrees.length; i++) {
        final double cand = degrees[i] + (oct * 12.0);
        final double d = (st - cand).abs();
        if (d < bestDiff) {
          bestDiff = d;
          bestIdx = i;
          bestOctaveDeg = cand;
        }
      }
    }

    final double rawCents = ((st - bestOctaveDeg) * 100.0).clamp(-50.0, 50.0);
    final double baseDeg = degrees[bestIdx];
    final bool isQt = ((baseDeg * 2).round() % 2 != 0);
    final String label =
        bestIdx < labels.length ? labels[bestIdx] : '+${baseDeg.toStringAsFixed(1)}';

    return MicrotonalTunerReading(
      hz: hz,
      semitonesFromTonic: st,
      nearestDegreeIndex: bestIdx,
      nearestDegreeSemitone: baseDeg,
      degreeLabel: label,
      centsDelta: rawCents,
      isQuarterTone: isQt,
      isInTune: rawCents.abs() <= 25.0,
    );
  }

  /// Converts the user's current voiced pitch recording into a reusable Maqam guide preset.
  MaqamPhrasePreset? buildCustomPresetFromSession({
    required TilawahMaqam maqam,
    required MaqamLevel level,
    String? title,
  }) {
    final voiced = samples;
    if (voiced.length < 12) return null;
    final rawCurve = voiced
        .map((s) => s.semitoneRelTonic.clamp(-12.0, 14.0))
        .toList(growable: false);
    final resampled = _resampleCurve(rawCurve, targetLen: 44);
    final dur = (voiced.length * 0.036).clamp(2.2, 8.5);
    final label = (title != null && title.trim().isNotEmpty)
        ? title.trim()
        : 'Rekaman Ustadz (${maqamName(maqam)})';
    return MaqamPhrasePreset(
      id: 'custom_${DateTime.now().millisecondsSinceEpoch}',
      maqam: maqam,
      level: level,
      titleId: label,
      titleEn: label,
      arabicText: 'تِلَاوَة مُخَصَّصَة',
      referenceDesc:
          'Contoh suara pribadi • Siap dijadikan panduan Talqin atau dikirim via Majlis',
      durationSeconds: dur,
      curveSemitones: resampled,
    );
  }

  void reset() {
    _samples.clear();
    _medianWindow.clear();
    _calibrationHz.clear();
    _emaHz = null;
    _consecutiveSilenceTicks = 0;
    _syntheticTimeMs = 0;
    latestSampleNotifier.value = null;
    revision.value++;
  }

  void deliverRemoteGuide(MaqamPhrasePreset preset) {
    incomingRemoteGuideNotifier.value = preset;
    revision.value++;
  }

  /// Extracts multiple overlapping high-density YIN F0 samples (~31.25 Hz rate)
  /// from a 16 kHz Float32 PCM audio chunk, preserving brief unvoiced gaps for
  /// exact timeline synchronization with Arabic target phrases.
  void onAudioChunk(Float32List chunk) {
    if (chunk.length < 512) return;

    final int hop = chunk.length >= _windowSamples ? _hopSamples : chunk.length;
    final int winLen = math.min(_windowSamples, chunk.length);
    bool updatedTimeline = false;

    for (int offset = 0; offset + winLen <= chunk.length; offset += hop) {
      final est = estimatePitchDetailed(
        chunk,
        sampleRate,
        offset: offset,
        length: winLen,
        rmsGate: headphoneModeNotifier.value ? 0.008 : 0.017,
      );
      _syntheticTimeMs += ((hop / sampleRate) * 1000.0).round();

      if (est.hz > 0) {
        _consecutiveSilenceTicks = 0;
        final double medHz = _pushMedianSmooth(est.hz);
        final double smoothedHz = _applyEma(medHz);

        if (isCalibratingNotifier.value) {
          _calibrationHz.add(smoothedHz);
        }

        final sample = PitchSample(
          timestampMs: _syntheticTimeMs,
          hz: smoothedHz,
          semitoneRelTonic:
              _hzToSemitones(smoothedHz, userTonicHz).clamp(-16.0, 16.0),
          confidence: est.confidence,
          rms: est.rms,
        );
        _samples.add(sample);
        if (_samples.length > maxCurvePoints) {
          _samples.removeAt(0);
        }
        latestSampleNotifier.value = sample;
        updatedTimeline = true;

        // Auto-Qarar: once the reciter sings >= 5 stable voiced frames and their vocal
        // range sits > 3.2 semitones away from current tonic, align Qarar automatically
        // so live curves never clip flat against the bottom/top axis!
        if (autoTonicEnabledNotifier.value && !isCalibratingNotifier.value) {
          _maybeAutoAlignQarar();
        }
      } else {
        _consecutiveSilenceTicks++;
        if (_consecutiveSilenceTicks >= 3) {
          _medianWindow.clear();
          _emaHz = null;
          latestSampleNotifier.value = null;
        }
        // Only record silence breaks AFTER singing has begun (avoids dead pre-roll space)
        if (_samples.isNotEmpty && _consecutiveSilenceTicks <= 45) {
          _samples.add(
            PitchSample(
              timestampMs: _syntheticTimeMs,
              hz: 0.0,
              semitoneRelTonic: 0.0,
              confidence: 0.0,
              rms: est.rms,
            ),
          );
          if (_samples.length > maxCurvePoints) {
            _samples.removeAt(0);
          }
          updatedTimeline = true;
        }
      }
      if (hop == chunk.length) break;
    }

    if (updatedTimeline) {
      revision.value++;
    }
  }

  void _maybeAutoAlignQarar() {
    final voiced = _samples.where((s) => s.isVoiced).toList(growable: false);
    if (voiced.length < 5) return;
    // Sample from the earliest settled opening/recent phrase baseline
    final slice = voiced.length > 24 ? voiced.sublist(0, 24) : voiced;
    final sorted = slice.map((s) => s.hz).toList()..sort();
    // 25th percentile anchors cleanly to natural speaking/reciting Qarar floor
    final double naturalBaseline = sorted[(sorted.length * 0.25).floor()];
    final double diffSt = _hzToSemitones(naturalBaseline, userTonicHz).abs();
    if (diffSt >= 3.2) {
      userTonicHzNotifier.value = naturalBaseline.clamp(80.0, 360.0);
      final double newTonic = userTonicHzNotifier.value;
      for (int i = 0; i < _samples.length; i++) {
        final s = _samples[i];
        if (!s.isVoiced) continue;
        _samples[i] = PitchSample(
          timestampMs: s.timestampMs,
          hz: s.hz,
          semitoneRelTonic: _hzToSemitones(s.hz, newTonic).clamp(-16.0, 16.0),
          confidence: s.confidence,
          rms: s.rms,
        );
      }
    }
  }

  double _applyEma(double hz) {
    final prev = _emaHz;
    if (prev == null) {
      _emaHz = hz;
      return hz;
    }
    // Preserve intentional wide Maqam leaps (>= 2.2 st) instantly without lag,
    // while smoothing micro-jitter smoothly across steady vowels.
    final stJump = _hzToSemitones(hz, prev).abs();
    if (stJump >= 2.2) {
      _emaHz = hz;
      return hz;
    }
    final next = prev * 0.42 + hz * 0.58;
    _emaHz = next;
    return next;
  }

  double _pushMedianSmooth(double hz) {
    _medianWindow.add(hz);
    if (_medianWindow.length > 3) {
      _medianWindow.removeAt(0);
    }
    if (_medianWindow.length < 3) return hz;
    final tmp = List<double>.from(_medianWindow)..sort();
    // Guard against isolated 1-frame octave spikes relative to median
    final med = tmp[1];
    if ((hz > med * 1.85 || hz < med * 0.54) && (tmp[2] - tmp[0]).abs() > 40) {
      return med;
    }
    return hz;
  }

  /// Backward-compatible fast pitch estimator returning F0 in Hz (0.0 if unvoiced).
  static double estimatePitchHz(Float32List samples, int sampleRate) {
    return estimatePitchDetailed(samples, sampleRate).hz;
  }

  /// High-precision YIN / CMNDF F0 estimator (80 Hz .. 520 Hz) with parabolic
  /// sub-sample lag interpolation for quarter-tone (< 3 cents) Arab Maqam accuracy.
  static ({double hz, double confidence, double rms}) estimatePitchDetailed(
    Float32List samples,
    int sampleRate, {
    int offset = 0,
    int? length,
    double rmsGate = 0.017,
  }) {
    final int avail = samples.length - offset;
    if (avail < 256) return (hz: 0.0, confidence: 0.0, rms: 0.0);
    final int len = math.min(length ?? _windowSamples, avail);

    // Subtract DC offset so electrical mic bias never inflates RMS or YIN dips
    double mean = 0.0;
    for (int i = 0; i < len; i++) {
      mean += samples[offset + i];
    }
    mean /= len;

    final centered = Float64List(len);
    double sumSq = 0.0;
    for (int i = 0; i < len; i++) {
      final s = samples[offset + i] - mean;
      centered[i] = s;
      sumSq += s * s;
    }
    final double rms = math.sqrt(sumSq / len);
    if (rms < rmsGate) return (hz: 0.0, confidence: 0.0, rms: rms);

    final int halfLen = len ~/ 2;
    final int minLag = math.max(8, sampleRate ~/ 520); // ~31 at 16 kHz
    final int maxLag = math.min(halfLen - 2, sampleRate ~/ 80); // ~200 at 16 kHz
    if (maxLag <= minLag + 2) {
      return (hz: 0.0, confidence: 0.0, rms: rms);
    }

    // Step 1 & 2: Difference function d(tau) & Cumulative Mean Normalized Difference (CMNDF)
    final cmndf = Float64List(maxLag + 1);
    cmndf[0] = 1.0;
    double runningSum = 0.0;

    for (int tau = 1; tau <= maxLag; tau++) {
      double diffSum = 0.0;
      for (int i = 0; i < halfLen; i++) {
        final d = centered[i] - centered[i + tau];
        diffSum += d * d;
      }
      runningSum += diffSum;
      cmndf[tau] = runningSum > 1e-9 ? diffSum * tau / runningSum : 1.0;
    }

    // Step 3: Tight YIN threshold (0.17) prevents non-harmonic noise from triggering flat tones
    const double threshold = 0.17;
    int bestTau = -1;
    double bestVal = 1.0;

    for (int tau = minLag; tau <= maxLag; tau++) {
      if (cmndf[tau] < threshold) {
        while (tau + 1 <= maxLag && cmndf[tau + 1] < cmndf[tau]) {
          tau++;
        }
        bestTau = tau;
        bestVal = cmndf[tau];
        break;
      }
    }

    // Soft fallback only when voice signal is genuinely strong (rms >= 0.032)
    if (bestTau == -1) {
      double minCmndf = 1.0;
      int minIdx = -1;
      for (int tau = minLag; tau <= maxLag; tau++) {
        if (cmndf[tau] < minCmndf) {
          minCmndf = cmndf[tau];
          minIdx = tau;
        }
      }
      if (minIdx != -1 && minCmndf < 0.25 && rms >= 0.032) {
        bestTau = minIdx;
        bestVal = minCmndf;
      }
    }

    if (bestTau <= 0) {
      return (hz: 0.0, confidence: 0.0, rms: rms);
    }

    // Step 4: Parabolic interpolation around bestTau for sub-sample quarter-tone precision
    double refinedTau = bestTau.toDouble();
    if (bestTau > minLag && bestTau < maxLag) {
      final y0 = cmndf[bestTau - 1];
      final y1 = cmndf[bestTau];
      final y2 = cmndf[bestTau + 1];
      final denom = 2.0 * (2.0 * y1 - y2 - y0);
      if (denom.abs() > 1e-7) {
        final delta = ((y2 - y0) / denom).clamp(-0.5, 0.5);
        refinedTau += delta;
      }
    }

    final double hz = sampleRate / refinedTau;
    if (hz < 75.0 || hz > 540.0) {
      return (hz: 0.0, confidence: 0.0, rms: rms);
    }

    final double conf = (1.0 - bestVal).clamp(0.0, 1.0);
    return (hz: hz, confidence: conf, rms: rms);
  }

  static double _hzToSemitones(double hz, double refHz) {
    if (hz <= 0 || refHz <= 0) return 0.0;
    return 12.0 * (math.log(hz / refHz) / math.ln2);
  }

  /// Evaluates user samples against a [preset] (or default curve of [maqam])
  /// returning 3-dimensional interval, contour, and vibrato/stability scores.
  MaqamAnalysisResult analyzeAgainst(
    TilawahMaqam maqam, {
    MaqamPhrasePreset? preset,
    double? livePlaybackProgress,
  }) {
    final activePreset = preset ?? defaultPresetFor(maqam);
    final ref = activePreset.curveSemitones;

    final timelineSemitones = _samples
        .map<double?>(
          (s) => s.isVoiced
              ? _hzToSemitones(s.hz, userTonicHz).clamp(-16.0, 16.0)
              : null,
        )
        .toList(growable: false);

    final voicedSamples =
        _samples.where((s) => s.isVoiced).toList(growable: false);
    if (voicedSamples.length < 3) {
      return MaqamAnalysisResult(
        maqam: maqam,
        similarityPct: 0,
        intervalAccuracyPct: 0,
        stabilityVibratoPct: 0,
        overallScorePct: 0,
        userCurve: const [],
        timelineSemitones: timelineSemitones,
        referenceCurve: ref,
        avgHz: 0,
        detectedTonicHz: userTonicHz,
      );
    }

    final hzValues = voicedSamples.map((s) => s.hz).toList(growable: false);
    final avgHz = hzValues.reduce((a, b) => a + b) / hzValues.length;

    // 1. Align cleanly relative to active Qarar without clamping real voice undulations flat
    final sortedHz = List<double>.from(hzValues)..sort();
    final p15Hz = sortedHz[(sortedHz.length * 0.15).floor()];
    final effectiveTonic = userTonicHz;

    final userRelTonic = hzValues
        .map((hz) => _hzToSemitones(hz, effectiveTonic).clamp(-16.0, 16.0))
        .toList(growable: false);

    // Zero-centered copy for pure shape DTW (key-independent contour comparison)
    final userAvgRel =
        userRelTonic.reduce((a, b) => a + b) / userRelTonic.length;
    final refAvg = ref.reduce((a, b) => a + b) / ref.length;
    final userZeroCentered =
        userRelTonic.map((v) => v - userAvgRel).toList(growable: false);
    final refZeroCentered =
        ref.map((v) => v - refAvg).toList(growable: false);

    // Resample long user stream evenly to max ~72 pts before DTW for O(1) UI responsiveness
    final dtwUser = _resampleCurve(userZeroCentered, targetLen: 64);
    final dtwRef = _resampleCurve(refZeroCentered, targetLen: 64);
    final dist = _dtwDistance(dtwUser, dtwRef);
    final avgDist = dist / math.max(dtwUser.length, dtwRef.length);
    final int contourPct =
        ((1.0 - (avgDist / 3.8)) * 100.0).round().clamp(15, 99);

    // 2. Microtonal Scale Interval Accuracy (snapping plateau/settled frames within ±42 cents
    // to distinguish Arab quarter-tones without penalizing fast vocal glissando transitions)
    final degrees = maqamScaleDegrees[maqam]!;
    int settledCount = 0;
    int onScaleCount = 0;
    double errSum = 0.0;
    for (int i = 0; i < userRelTonic.length; i++) {
      final st = userRelTonic[i];
      final double stepDelta =
          i > 0 ? (st - userRelTonic[i - 1]).abs() : 0.0;
      // Only enforce strict scale snapping on relatively steady/ornamental frames (< 0.28 st/hop)
      if (stepDelta < 0.28 || i == 0 || i == userRelTonic.length - 1) {
        final minDegErr = _minDistanceToScaleDegrees(st, degrees);
        errSum += minDegErr;
        settledCount++;
        if (minDegErr <= 0.42) {
          onScaleCount++;
        }
      }
    }
    final int evalCount = math.max(1, settledCount);
    final double hitRatio = onScaleCount / evalCount;
    final double meanDegErr = errSum / evalCount;
    final int intervalPct =
        (((hitRatio * 0.62) + (1.0 - (meanDegErr / 1.25).clamp(0.0, 1.0)) * 0.38) *
                100.0)
            .round()
            .clamp(12, 99);

    // 3. Stability & Tarkib/Vibrato Quality
    int crackCount = 0;
    int gentleModulationCount = 0;
    for (int i = 1; i < userRelTonic.length; i++) {
      final jump = (userRelTonic[i] - userRelTonic[i - 1]).abs();
      if (jump > 2.8) {
        crackCount++;
      } else if (jump >= 0.08 && jump <= 0.65) {
        gentleModulationCount++;
      }
    }
    final double crackRate = crackCount / userRelTonic.length;
    final double vibratoFactor =
        (gentleModulationCount / userRelTonic.length).clamp(0.0, 0.45) / 0.45;
    final int stabilityPct =
        (((1.0 - crackRate * 3.5).clamp(0.2, 1.0) * 0.72 + vibratoFactor * 0.28) *
                100.0)
            .round()
            .clamp(20, 99);

    final int overall =
        ((contourPct * 0.42 + intervalPct * 0.38 + stabilityPct * 0.20))
            .round()
            .clamp(15, 99);

    // Live pitch delta against current target cue
    double liveDelta = 0.0;
    int dirHint = 0;
    if (userRelTonic.isNotEmpty) {
      final double currentSt = userRelTonic.last;
      final double targetSt = livePlaybackProgress != null
          ? activePreset.targetAtProgress(livePlaybackProgress)
          : activePreset.targetAtProgress(
              (userRelTonic.length / 72.0).clamp(0.0, 1.0),
            );
      liveDelta = targetSt - currentSt;
      if (liveDelta > 0.55) {
        dirHint = 1;
      } else if (liveDelta < -0.55) {
        dirHint = -1;
      }
    }

    final hints = _buildCoachingHints(
      maqam: maqam,
      contourPct: contourPct,
      intervalPct: intervalPct,
      stabilityPct: stabilityPct,
      userAvgRel: userAvgRel,
      refAvg: refAvg,
      p15Hz: p15Hz,
    );

    return MaqamAnalysisResult(
      maqam: maqam,
      similarityPct: contourPct,
      intervalAccuracyPct: intervalPct,
      stabilityVibratoPct: stabilityPct,
      overallScorePct: overall,
      userCurve: userRelTonic,
      timelineSemitones: timelineSemitones,
      referenceCurve: ref,
      avgHz: avgHz,
      detectedTonicHz: p15Hz,
      liveDeltaSemitones: liveDelta,
      pitchDirectionHint: dirHint,
      coachingHints: hints,
    );
  }

  static double _minDistanceToScaleDegrees(double st, List<double> degrees) {
    // Wrap smoothly modulo 12 while checking nearby octave boundaries
    final double mod = ((st % 12.0) + 12.0) % 12.0;
    double best = 12.0;
    for (final deg in degrees) {
      final d = (mod - deg).abs();
      final wrapped = math.min(d, 12.0 - d);
      if (wrapped < best) best = wrapped;
    }
    return best;
  }

  static List<double> _resampleCurve(List<double> src, {required int targetLen}) {
    if (src.length <= targetLen || src.length < 2) return src;
    final out = <double>[];
    for (int i = 0; i < targetLen; i++) {
      final pos = (i / (targetLen - 1)) * (src.length - 1);
      final idx = pos.floor().clamp(0, src.length - 2);
      final frac = pos - idx;
      out.add(src[idx] * (1.0 - frac) + src[idx + 1] * frac);
    }
    return out;
  }

  static List<String> _buildCoachingHints({
    required TilawahMaqam maqam,
    required int contourPct,
    required int intervalPct,
    required int stabilityPct,
    required double userAvgRel,
    required double refAvg,
    required double p15Hz,
  }) {
    final hints = <String>[];
    final double keyDiff = userAvgRel - refAvg;
    if (keyDiff.abs() > 2.2) {
      hints.add(
        keyDiff > 0
            ? 'Nada dasar terasa cukup tinggi dibanding Qarar (${p15Hz.round()} Hz) — ketuk Kalibrasi Suara atau turunkan sedikit.'
            : 'Nada terlalu rendah dari Qarar Anda — buka rongga dada / naikkan ~${keyDiff.abs().round()} semitone.',
      );
    }
    if (intervalPct < 65 &&
        (maqam == TilawahMaqam.bayyati ||
            maqam == TilawahMaqam.rast ||
            maqam == TilawahMaqam.saba ||
            maqam == TilawahMaqam.sika)) {
      hints.add(
        'Perhatikan derajat seperempat nada (½/¾) khas ${maqamName(maqam)} — putar Tangga Nada (Sullam) perlahan.',
      );
    } else if (contourPct >= 82 && intervalPct >= 78) {
      hints.add(
        'Alur naik-turun & cengkok ${maqamName(maqam)} Anda sudah sangat mengikuti pola!',
      );
    } else if (contourPct < 65) {
      hints.add(
        'Fokus tiru lekukan garis emas di layar terlebih dulu menggunakan mode Talqin (Dengar → Tiru).',
      );
    }
    if (stabilityPct < 70) {
      hints.add(
        'Jaga aliran napas tetap rata pada huruf Mad agar kurva suara tidak terputus atau lompat tajam.',
      );
    }
    if (hints.isEmpty) {
      hints.add(
        'Bagus! Coba variasi register Jawab lebih tinggi lalu akhiri lembut di Qafalah.',
      );
    }
    return hints;
  }

  static double _dtwDistance(List<double> a, List<double> b) {
    final n = a.length;
    final m = b.length;
    if (n == 0 || m == 0) return 0.0;
    const double inf = 1e9;
    var prev = List<double>.filled(m + 1, inf);
    var curr = List<double>.filled(m + 1, inf);
    prev[0] = 0.0;

    for (int i = 1; i <= n; i++) {
      curr[0] = inf;
      for (int j = 1; j <= m; j++) {
        final cost = (a[i - 1] - b[j - 1]).abs();
        final minPrev = math.min(prev[j], math.min(curr[j - 1], prev[j - 1]));
        curr[j] = cost + minPrev;
      }
      final tmp = prev;
      prev = curr;
      curr = tmp;
    }
    return prev[m];
  }
}
