import 'dart:async';
import 'dart:convert';
import 'dart:io' as io;
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:path_provider/path_provider.dart';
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
  final String? customWavKey;
  final List<double> waveformBars;
  /// Time-aligned nullable pitch contour sampled uniformly over [0..durationSeconds].
  /// `null` entries represent silence/pauses/unvoiced consonants so the canvas
  /// renders exact phrase breaks synchronized to real Qari recitation.
  final List<double?> timedSemitones;
  /// Time-aligned RMS loudness envelope in dB `[-60..0]` over [0..durationSeconds]
  /// for real-time VU meter animation during Qari / reference playback.
  final List<double> rmsEnvelopeDb;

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
    this.customWavKey,
    this.waveformBars = const [],
    this.timedSemitones = const [],
    this.rmsEnvelopeDb = const [],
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

  /// Evaluates the exact time-aligned voiced pitch at normalized [t] in [0..1],
  /// returning `null` if the audio is currently silent/unvoiced.
  double? timedTargetAtProgress(double t) {
    if (timedSemitones.isEmpty) return null;
    if (timedSemitones.length == 1) return timedSemitones.first;
    final clamped = t.clamp(0.0, 1.0);
    final pos = clamped * (timedSemitones.length - 1);
    final int idx = pos.floor().clamp(0, timedSemitones.length - 2);
    final double frac = pos - idx;
    final double? a = timedSemitones[idx];
    final double? b = timedSemitones[idx + 1];
    if (a != null && b != null) return a * (1.0 - frac) + b * frac;
    if (a != null && frac < 0.5) return a;
    if (b != null && frac >= 0.5) return b;
    return null;
  }

  /// Evaluates the time-aligned RMS level in dB `[-60..0]` at normalized [t].
  double rmsDbAtProgress(double t) {
    if (rmsEnvelopeDb.isEmpty) return -54.0;
    if (rmsEnvelopeDb.length == 1) return rmsEnvelopeDb.first;
    final clamped = t.clamp(0.0, 1.0);
    final pos = clamped * (rmsEnvelopeDb.length - 1);
    final int idx = pos.floor().clamp(0, rmsEnvelopeDb.length - 2);
    final double frac = pos - idx;
    return rmsEnvelopeDb[idx] * (1.0 - frac) + rmsEnvelopeDb[idx + 1] * frac;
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

/// Curated offline Quran recitation clip from the open Maqam-478 dataset.
class MaqamReferenceClip {
  final String id;
  final TilawahMaqam maqam;
  final String assetPath;
  final String labelId;
  final String labelEn;
  final String styleTagId;
  final String styleTagEn;

  const MaqamReferenceClip({
    required this.id,
    required this.maqam,
    required this.assetPath,
    required this.labelId,
    required this.labelEn,
    required this.styleTagId,
    required this.styleTagEn,
  });
}

/// Pre-extracted F0 pitch contour & waveform profile for a bundled Maqam-478 clip.
class MaqamClipPitchProfile {
  final String clipId;
  final double durationSec;
  final double tonicHz;
  final List<double> curveSemitones;
  final List<double> waveformBars;

  const MaqamClipPitchProfile({
    required this.clipId,
    required this.durationSec,
    required this.tonicHz,
    required this.curveSemitones,
    required this.waveformBars,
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
  final List<MaqamReferenceClip> offlineClips;

  const MaqamLibraryEntry({
    required this.maqam,
    required this.accentColorHex,
    required this.moodId,
    required this.moodEn,
    required this.quranicUsageId,
    required this.quranicUsageEn,
    required this.degreeLabels,
    required this.qariClips,
    this.offlineClips = const [],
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

/// Timestamped self-review note pinned along a Practice Studio curve or clip.
class NaghamClipNote {
  final String id;
  final String presetId;
  final double progress;
  final double timeSec;
  final String text;
  final int createdAtMs;

  const NaghamClipNote({
    required this.id,
    required this.presetId,
    required this.progress,
    required this.timeSec,
    required this.text,
    required this.createdAtMs,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'presetId': presetId,
        'progress': progress,
        'timeSec': timeSec,
        'text': text,
        'createdAtMs': createdAtMs,
      };

  static NaghamClipNote? fromJson(Map<String, dynamic> json) {
    final id = json['id']?.toString() ?? '';
    final presetId = json['presetId']?.toString() ?? '';
    final text = json['text']?.toString() ?? '';
    if (id.isEmpty || presetId.isEmpty || text.isEmpty) return null;
    return NaghamClipNote(
      id: id,
      presetId: presetId,
      progress: ((json['progress'] as num?)?.toDouble() ?? 0.0).clamp(0.0, 1.0),
      timeSec: ((json['timeSec'] as num?)?.toDouble() ?? 0.0).clamp(0.0, 300.0),
      text: text,
      createdAtMs: (json['createdAtMs'] as num?)?.toInt() ?? 0,
    );
  }
}

/// Saved vocal practice attempt with 3D Maqam scores & optional persisted WAV recording.
class NaghamTakeRecord {
  final String id;
  final TilawahMaqam maqam;
  final MaqamLevel level;
  final String presetId;
  final String presetTitle;
  final double tonicHz;
  final int overallScorePct;
  final int similarityPct;
  final int intervalAccuracyPct;
  final int stabilityVibratoPct;
  final double durationSec;
  final int createdAtMs;
  final String? wavFilePath;
  final List<double> curveSemitones;

  const NaghamTakeRecord({
    required this.id,
    required this.maqam,
    required this.level,
    required this.presetId,
    required this.presetTitle,
    required this.tonicHz,
    required this.overallScorePct,
    required this.similarityPct,
    required this.intervalAccuracyPct,
    required this.stabilityVibratoPct,
    required this.durationSec,
    required this.createdAtMs,
    this.wavFilePath,
    this.curveSemitones = const [],
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'maqam': maqam.index,
        'level': level.index,
        'presetId': presetId,
        'presetTitle': presetTitle,
        'tonicHz': tonicHz,
        'overallScorePct': overallScorePct,
        'similarityPct': similarityPct,
        'intervalAccuracyPct': intervalAccuracyPct,
        'stabilityVibratoPct': stabilityVibratoPct,
        'durationSec': durationSec,
        'createdAtMs': createdAtMs,
        if (wavFilePath != null) 'wavFilePath': wavFilePath,
        'curveSemitones':
            curveSemitones.map((v) => double.parse(v.toStringAsFixed(2))).toList(),
      };

  static NaghamTakeRecord? fromJson(Map<String, dynamic> json) {
    final id = json['id']?.toString() ?? '';
    if (id.isEmpty) return null;
    final mIdx = (json['maqam'] as num?)?.toInt() ?? 0;
    final lIdx = (json['level'] as num?)?.toInt() ?? 0;
    final rawCurve = (json['curveSemitones'] as List?) ?? const [];
    return NaghamTakeRecord(
      id: id,
      maqam: TilawahMaqam.values[mIdx.clamp(0, TilawahMaqam.values.length - 1)],
      level: MaqamLevel.values[lIdx.clamp(0, MaqamLevel.values.length - 1)],
      presetId: json['presetId']?.toString() ?? '',
      presetTitle: json['presetTitle']?.toString() ?? 'Latihan Maqam',
      tonicHz: ((json['tonicHz'] as num?)?.toDouble() ?? 146.8).clamp(70.0, 420.0),
      overallScorePct: (json['overallScorePct'] as num?)?.toInt() ?? 0,
      similarityPct: (json['similarityPct'] as num?)?.toInt() ?? 0,
      intervalAccuracyPct: (json['intervalAccuracyPct'] as num?)?.toInt() ?? 0,
      stabilityVibratoPct: (json['stabilityVibratoPct'] as num?)?.toInt() ?? 0,
      durationSec: ((json['durationSec'] as num?)?.toDouble() ?? 0.0).clamp(0.0, 60.0),
      createdAtMs: (json['createdAtMs'] as num?)?.toInt() ?? 0,
      wavFilePath: json['wavFilePath']?.toString(),
      curveSemitones: rawCurve
          .whereType<num>()
          .map((e) => e.toDouble())
          .toList(growable: false),
    );
  }
}

/// One target note step inside Drill mode (either Scale Degree or Phrase Note).
class MaqamDrillNote {
  final int stepIndex;
  final String label;
  final double semitone;
  final bool isQuarterTone;

  const MaqamDrillNote({
    required this.stepIndex,
    required this.label,
    required this.semitone,
    required this.isQuarterTone,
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
  static const int _maxRecordedPcmSamples = sampleRate * 15; // 15s continuous voice buffer
  static const int _hopSamples = 512; // 32 ms per sub-frame = 31.25 Hz
  static const int _windowSamples = 1024;
  static const String _prefTonicKey = 'pitch_maqam_user_tonic_hz_v1';
  static const String _prefAutoTonicKey = 'pitch_maqam_auto_tonic_v1';
  static const String _prefVocalMinHzKey = 'pitch_maqam_vocal_min_hz_v1';
  static const String _prefVocalMaxHzKey = 'pitch_maqam_vocal_max_hz_v1';
  static const String _prefHeadphoneModeKey = 'pitch_maqam_headphone_mode_v1';
  static const String _prefUseOriginalKey = 'pitch_maqam_use_original_key_v1';
  static const String _prefHistoryKey = 'nagham_practice_history_v1';
  static const String _prefNotesKey = 'nagham_clip_notes_v1';
  static const String _prefStreakDaysKey = 'nagham_streak_days_v1';
  static const String _prefLastPracticeDayKey = 'nagham_last_practice_day_v1';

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
  final ValueNotifier<double> liveLevelDbNotifier = ValueNotifier<double>(-60.0);
  final ValueNotifier<MaqamPhrasePreset?> incomingRemoteGuideNotifier =
      ValueNotifier<MaqamPhrasePreset?>(null);
  final ValueNotifier<List<NaghamTakeRecord>> historyNotifier =
      ValueNotifier<List<NaghamTakeRecord>>([]);
  final ValueNotifier<List<NaghamClipNote>> notesNotifier =
      ValueNotifier<List<NaghamClipNote>>([]);
  final ValueNotifier<int> streakDaysNotifier = ValueNotifier<int>(0);

  final List<PitchSample> _samples = [];
  final List<int> _recordedPcm16 = [];
  final Map<String, Uint8List> _takeWavMemoryCache = {};
  final Map<String, Uint8List> _referenceWavCache = {};
  final Map<String, MaqamClipPitchProfile> _offlineClipProfiles = {};
  bool _offlineProfilesLoaded = false;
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
  int get streakDays => streakDaysNotifier.value;
  bool get hasRecordedTakeAudio => _recordedPcm16.length >= 3200;
  Int16List? get recordedPcm16Snapshot =>
      hasRecordedTakeAudio ? Int16List.fromList(_recordedPcm16) : null;
  List<NaghamTakeRecord> get practiceHistory => historyNotifier.value;
  List<NaghamClipNote> notesForPreset(String presetId) => notesNotifier.value
      .where((n) => n.presetId == presetId)
      .toList(growable: false);
  Uint8List? referenceWavFor(String? key) =>
      key == null ? null : _referenceWavCache[key];
  Map<String, Uint8List> get cachedReferenceWavs =>
      Map<String, Uint8List>.unmodifiable(_referenceWavCache);
  void cacheReferenceWav(String key, Uint8List wavBytes) {
    if (_referenceWavCache.length >= 8) {
      _referenceWavCache.remove(_referenceWavCache.keys.first);
    }
    _referenceWavCache[key] = wavBytes;
  }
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

  /// Default Studio reference clip (extracted F0 & waveform in maqam_478_pitch_data.json).
  static const MaqamReferenceClip defaultStudioClip = MaqamReferenceClip(
    id: 'default_studio_maqam',
    maqam: TilawahMaqam.nahawand,
    assetPath: 'assets/audio/maqam/default_studio_maqam.mp3',
    labelId: 'Ad-Dukhan (Default Studio)',
    labelEn: 'Ad-Dukhan (Studio Default)',
    styleTagId: 'Default Studio • Nahawand',
    styleTagEn: 'Studio Default • Nahawand',
  );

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
      offlineClips: [
        MaqamReferenceClip(
          id: 'm478_bayati_00',
          maqam: TilawahMaqam.bayyati,
          assetPath: 'assets/audio/maqam/maqam-478-bayati-00.mp3',
          labelId: 'Bayyati • Klip Tilawah #1',
          labelEn: 'Bayyati • Recitation Clip #1',
          styleTagId: 'Alur Dasar • Maqam-478',
          styleTagEn: 'Foundational Cadence • Maqam-478',
        ),
        MaqamReferenceClip(
          id: 'm478_bayati_01',
          maqam: TilawahMaqam.bayyati,
          assetPath: 'assets/audio/maqam/maqam-478-bayati-01.mp3',
          labelId: 'Bayyati • Klip Tilawah #2',
          labelEn: 'Bayyati • Recitation Clip #2',
          styleTagId: 'Variasi Cengkok • Maqam-478',
          styleTagEn: 'Melodic Ornament • Maqam-478',
        ),
        MaqamReferenceClip(
          id: 'm478_bayati_02',
          maqam: TilawahMaqam.bayyati,
          assetPath: 'assets/audio/maqam/maqam-478-bayati-02.mp3',
          labelId: 'Bayyati • Klip Tilawah #3',
          labelEn: 'Bayyati • Recitation Clip #3',
          styleTagId: 'Frasa Menengah • Maqam-478',
          styleTagEn: 'Mid-Register Phrase • Maqam-478',
        ),
        MaqamReferenceClip(
          id: 'm478_bayati_05',
          maqam: TilawahMaqam.bayyati,
          assetPath: 'assets/audio/maqam/maqam-478-bayati-05.mp3',
          labelId: 'Bayyati • Klip Tilawah #4',
          labelEn: 'Bayyati • Recitation Clip #4',
          styleTagId: 'Gaya Qafalah • Maqam-478',
          styleTagEn: 'Closing Cadence • Maqam-478',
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
      offlineClips: [
        MaqamReferenceClip(
          id: 'm478_hijaz_00',
          maqam: TilawahMaqam.hijaz,
          assetPath: 'assets/audio/maqam/maqam-478-hijaz-00.mp3',
          labelId: 'Hijaz • Klip Tilawah #1',
          labelEn: 'Hijaz • Recitation Clip #1',
          styleTagId: 'Alur Dasar • Maqam-478',
          styleTagEn: 'Foundational Cadence • Maqam-478',
        ),
        MaqamReferenceClip(
          id: 'm478_hijaz_01',
          maqam: TilawahMaqam.hijaz,
          assetPath: 'assets/audio/maqam/maqam-478-hijaz-01.mp3',
          labelId: 'Hijaz • Klip Tilawah #2',
          labelEn: 'Hijaz • Recitation Clip #2',
          styleTagId: 'Variasi Cengkok • Maqam-478',
          styleTagEn: 'Melodic Ornament • Maqam-478',
        ),
        MaqamReferenceClip(
          id: 'm478_hijaz_02',
          maqam: TilawahMaqam.hijaz,
          assetPath: 'assets/audio/maqam/maqam-478-hijaz-02.mp3',
          labelId: 'Hijaz • Klip Tilawah #3',
          labelEn: 'Hijaz • Recitation Clip #3',
          styleTagId: 'Frasa Menengah • Maqam-478',
          styleTagEn: 'Mid-Register Phrase • Maqam-478',
        ),
        MaqamReferenceClip(
          id: 'm478_hijaz_05',
          maqam: TilawahMaqam.hijaz,
          assetPath: 'assets/audio/maqam/maqam-478-hijaz-05.mp3',
          labelId: 'Hijaz • Klip Tilawah #4',
          labelEn: 'Hijaz • Recitation Clip #4',
          styleTagId: 'Gaya Qafalah • Maqam-478',
          styleTagEn: 'Closing Cadence • Maqam-478',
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
      offlineClips: [
        MaqamReferenceClip(
          id: 'm478_nahawand_00',
          maqam: TilawahMaqam.nahawand,
          assetPath: 'assets/audio/maqam/maqam-478-nahawand-00.mp3',
          labelId: 'Nahawand • Klip Tilawah #1',
          labelEn: 'Nahawand • Recitation Clip #1',
          styleTagId: 'Alur Dasar • Maqam-478',
          styleTagEn: 'Foundational Cadence • Maqam-478',
        ),
        MaqamReferenceClip(
          id: 'm478_nahawand_01',
          maqam: TilawahMaqam.nahawand,
          assetPath: 'assets/audio/maqam/maqam-478-nahawand-01.mp3',
          labelId: 'Nahawand • Klip Tilawah #2',
          labelEn: 'Nahawand • Recitation Clip #2',
          styleTagId: 'Variasi Cengkok • Maqam-478',
          styleTagEn: 'Melodic Ornament • Maqam-478',
        ),
        MaqamReferenceClip(
          id: 'm478_nahawand_02',
          maqam: TilawahMaqam.nahawand,
          assetPath: 'assets/audio/maqam/maqam-478-nahawand-02.mp3',
          labelId: 'Nahawand • Klip Tilawah #3',
          labelEn: 'Nahawand • Recitation Clip #3',
          styleTagId: 'Frasa Menengah • Maqam-478',
          styleTagEn: 'Mid-Register Phrase • Maqam-478',
        ),
        MaqamReferenceClip(
          id: 'm478_nahawand_05',
          maqam: TilawahMaqam.nahawand,
          assetPath: 'assets/audio/maqam/maqam-478-nahawand-05.mp3',
          labelId: 'Nahawand • Klip Tilawah #4',
          labelEn: 'Nahawand • Recitation Clip #4',
          styleTagId: 'Gaya Qafalah • Maqam-478',
          styleTagEn: 'Closing Cadence • Maqam-478',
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
      offlineClips: [
        MaqamReferenceClip(
          id: 'm478_rast_00',
          maqam: TilawahMaqam.rast,
          assetPath: 'assets/audio/maqam/maqam-478-rast-00.mp3',
          labelId: 'Rast • Klip Tilawah #1',
          labelEn: 'Rast • Recitation Clip #1',
          styleTagId: 'Alur Dasar • Maqam-478',
          styleTagEn: 'Foundational Cadence • Maqam-478',
        ),
        MaqamReferenceClip(
          id: 'm478_rast_01',
          maqam: TilawahMaqam.rast,
          assetPath: 'assets/audio/maqam/maqam-478-rast-01.mp3',
          labelId: 'Rast • Klip Tilawah #2',
          labelEn: 'Rast • Recitation Clip #2',
          styleTagId: 'Variasi Cengkok • Maqam-478',
          styleTagEn: 'Melodic Ornament • Maqam-478',
        ),
        MaqamReferenceClip(
          id: 'm478_rast_02',
          maqam: TilawahMaqam.rast,
          assetPath: 'assets/audio/maqam/maqam-478-rast-02.mp3',
          labelId: 'Rast • Klip Tilawah #3',
          labelEn: 'Rast • Recitation Clip #3',
          styleTagId: 'Frasa Menengah • Maqam-478',
          styleTagEn: 'Mid-Register Phrase • Maqam-478',
        ),
        MaqamReferenceClip(
          id: 'm478_rast_05',
          maqam: TilawahMaqam.rast,
          assetPath: 'assets/audio/maqam/maqam-478-rast-05.mp3',
          labelId: 'Rast • Klip Tilawah #4',
          labelEn: 'Rast • Recitation Clip #4',
          styleTagId: 'Gaya Qafalah • Maqam-478',
          styleTagEn: 'Closing Cadence • Maqam-478',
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
      offlineClips: [
        MaqamReferenceClip(
          id: 'm478_saba_00',
          maqam: TilawahMaqam.saba,
          assetPath: 'assets/audio/maqam/maqam-478-saba-00.mp3',
          labelId: 'Saba • Klip Tilawah #1',
          labelEn: 'Saba • Recitation Clip #1',
          styleTagId: 'Alur Dasar • Maqam-478',
          styleTagEn: 'Foundational Cadence • Maqam-478',
        ),
        MaqamReferenceClip(
          id: 'm478_saba_01',
          maqam: TilawahMaqam.saba,
          assetPath: 'assets/audio/maqam/maqam-478-saba-01.mp3',
          labelId: 'Saba • Klip Tilawah #2',
          labelEn: 'Saba • Recitation Clip #2',
          styleTagId: 'Variasi Cengkok • Maqam-478',
          styleTagEn: 'Melodic Ornament • Maqam-478',
        ),
        MaqamReferenceClip(
          id: 'm478_saba_02',
          maqam: TilawahMaqam.saba,
          assetPath: 'assets/audio/maqam/maqam-478-saba-02.mp3',
          labelId: 'Saba • Klip Tilawah #3',
          labelEn: 'Saba • Recitation Clip #3',
          styleTagId: 'Frasa Menengah • Maqam-478',
          styleTagEn: 'Mid-Register Phrase • Maqam-478',
        ),
        MaqamReferenceClip(
          id: 'm478_saba_05',
          maqam: TilawahMaqam.saba,
          assetPath: 'assets/audio/maqam/maqam-478-saba-05.mp3',
          labelId: 'Saba • Klip Tilawah #4',
          labelEn: 'Saba • Recitation Clip #4',
          styleTagId: 'Gaya Qafalah • Maqam-478',
          styleTagEn: 'Closing Cadence • Maqam-478',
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
      offlineClips: [
        MaqamReferenceClip(
          id: 'm478_sikah_00',
          maqam: TilawahMaqam.sika,
          assetPath: 'assets/audio/maqam/maqam-478-sikah-00.mp3',
          labelId: 'Sika • Klip Tilawah #1',
          labelEn: 'Sikah • Recitation Clip #1',
          styleTagId: 'Alur Dasar • Maqam-478',
          styleTagEn: 'Foundational Cadence • Maqam-478',
        ),
        MaqamReferenceClip(
          id: 'm478_sikah_01',
          maqam: TilawahMaqam.sika,
          assetPath: 'assets/audio/maqam/maqam-478-sikah-01.mp3',
          labelId: 'Sika • Klip Tilawah #2',
          labelEn: 'Sikah • Recitation Clip #2',
          styleTagId: 'Variasi Cengkok • Maqam-478',
          styleTagEn: 'Melodic Ornament • Maqam-478',
        ),
        MaqamReferenceClip(
          id: 'm478_sikah_02',
          maqam: TilawahMaqam.sika,
          assetPath: 'assets/audio/maqam/maqam-478-sikah-02.mp3',
          labelId: 'Sika • Klip Tilawah #3',
          labelEn: 'Sikah • Recitation Clip #3',
          styleTagId: 'Frasa Menengah • Maqam-478',
          styleTagEn: 'Mid-Register Phrase • Maqam-478',
        ),
        MaqamReferenceClip(
          id: 'm478_sikah_05',
          maqam: TilawahMaqam.sika,
          assetPath: 'assets/audio/maqam/maqam-478-sikah-05.mp3',
          labelId: 'Sika • Klip Tilawah #4',
          labelEn: 'Sikah • Recitation Clip #4',
          styleTagId: 'Gaya Qafalah • Maqam-478',
          styleTagEn: 'Closing Cadence • Maqam-478',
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
      offlineClips: [
        MaqamReferenceClip(
          id: 'm478_ajam_00',
          maqam: TilawahMaqam.ajam,
          assetPath: 'assets/audio/maqam/maqam-478-ajam-00.mp3',
          labelId: 'Ajam • Klip Tilawah #1',
          labelEn: 'Ajam • Recitation Clip #1',
          styleTagId: 'Alur Dasar • Maqam-478',
          styleTagEn: 'Foundational Cadence • Maqam-478',
        ),
        MaqamReferenceClip(
          id: 'm478_ajam_01',
          maqam: TilawahMaqam.ajam,
          assetPath: 'assets/audio/maqam/maqam-478-ajam-01.mp3',
          labelId: 'Ajam • Klip Tilawah #2',
          labelEn: 'Ajam • Recitation Clip #2',
          styleTagId: 'Variasi Cengkok • Maqam-478',
          styleTagEn: 'Melodic Ornament • Maqam-478',
        ),
        MaqamReferenceClip(
          id: 'm478_ajam_02',
          maqam: TilawahMaqam.ajam,
          assetPath: 'assets/audio/maqam/maqam-478-ajam-02.mp3',
          labelId: 'Ajam • Klip Tilawah #3',
          labelEn: 'Ajam • Recitation Clip #3',
          styleTagId: 'Frasa Menengah • Maqam-478',
          styleTagEn: 'Mid-Register Phrase • Maqam-478',
        ),
        MaqamReferenceClip(
          id: 'm478_ajam_05',
          maqam: TilawahMaqam.ajam,
          assetPath: 'assets/audio/maqam/maqam-478-ajam-05.mp3',
          labelId: 'Ajam • Klip Tilawah #4',
          labelEn: 'Ajam • Recitation Clip #4',
          styleTagId: 'Gaya Qafalah • Maqam-478',
          styleTagEn: 'Closing Cadence • Maqam-478',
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
      offlineClips: [
        MaqamReferenceClip(
          id: 'm478_kurd_00',
          maqam: TilawahMaqam.kurd,
          assetPath: 'assets/audio/maqam/maqam-478-kurd-00.mp3',
          labelId: 'Kurd • Klip Tilawah #1',
          labelEn: 'Kurd • Recitation Clip #1',
          styleTagId: 'Alur Dasar • Maqam-478',
          styleTagEn: 'Foundational Cadence • Maqam-478',
        ),
        MaqamReferenceClip(
          id: 'm478_kurd_01',
          maqam: TilawahMaqam.kurd,
          assetPath: 'assets/audio/maqam/maqam-478-kurd-01.mp3',
          labelId: 'Kurd • Klip Tilawah #2',
          labelEn: 'Kurd • Recitation Clip #2',
          styleTagId: 'Variasi Cengkok • Maqam-478',
          styleTagEn: 'Melodic Ornament • Maqam-478',
        ),
        MaqamReferenceClip(
          id: 'm478_kurd_02',
          maqam: TilawahMaqam.kurd,
          assetPath: 'assets/audio/maqam/maqam-478-kurd-02.mp3',
          labelId: 'Kurd • Klip Tilawah #3',
          labelEn: 'Kurd • Recitation Clip #3',
          styleTagId: 'Frasa Menengah • Maqam-478',
          styleTagEn: 'Mid-Register Phrase • Maqam-478',
        ),
        MaqamReferenceClip(
          id: 'm478_kurd_05',
          maqam: TilawahMaqam.kurd,
          assetPath: 'assets/audio/maqam/maqam-478-kurd-05.mp3',
          labelId: 'Kurd • Klip Tilawah #4',
          labelEn: 'Kurd • Recitation Clip #4',
          styleTagId: 'Gaya Qafalah • Maqam-478',
          styleTagEn: 'Closing Cadence • Maqam-478',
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

  MaqamClipPitchProfile? pitchProfileForClip(String clipId) =>
      _offlineClipProfiles[clipId];

  /// Builds a [MaqamPhrasePreset] backed by the real pre-extracted F0 contour of [clip].
  MaqamPhrasePreset presetForOfflineClip(
    MaqamReferenceClip clip, {
    bool isIndonesian = true,
  }) {
    final profile = _offlineClipProfiles[clip.id];
    if (profile == null || profile.curveSemitones.length < 4) {
      return defaultPresetFor(clip.maqam, level: MaqamLevel.nawa);
    }
    return MaqamPhrasePreset(
      id: clip.id,
      maqam: clip.maqam,
      level: MaqamLevel.nawa,
      titleId: clip.labelId,
      titleEn: clip.labelEn,
      arabicText: '',
      referenceDesc: isIndonesian
          ? '${clip.styleTagId} • ${profile.durationSec.toStringAsFixed(1)}d • Qarar ${profile.tonicHz.round()} Hz'
          : '${clip.styleTagEn} • ${profile.durationSec.toStringAsFixed(1)}s • Tonic ${profile.tonicHz.round()} Hz',
      durationSeconds: profile.durationSec,
      curveSemitones: profile.curveSemitones,
      remoteTonicHz: profile.tonicHz,
    );
  }

  /// Loads pre-extracted pitch curves & waveforms for the 32 offline Maqam-478 clips.
  Future<void> loadOfflineClipPitchData() async {
    if (_offlineProfilesLoaded && _offlineClipProfiles.isNotEmpty) return;
    try {
      final raw = await rootBundle
          .loadString('assets/audio/maqam/maqam_478_pitch_data.json');
      final decoded = jsonDecode(raw);
      if (decoded is Map && decoded['clips'] is Map) {
        final clipsMap = Map<String, dynamic>.from(decoded['clips'] as Map);
        for (final entry in clipsMap.entries) {
          if (entry.value is! Map) continue;
          final m = Map<String, dynamic>.from(entry.value as Map);
          final curve = (m['curve'] as List?)
                  ?.whereType<num>()
                  .map((v) => v.toDouble())
                  .toList(growable: false) ??
              const <double>[];
          final bars = (m['waveform'] as List?)
                  ?.whereType<num>()
                  .map((v) => v.toDouble())
                  .toList(growable: false) ??
              const <double>[];
          if (curve.length >= 4) {
            _offlineClipProfiles[entry.key] = MaqamClipPitchProfile(
              clipId: entry.key,
              durationSec:
                  ((m['durationSec'] as num?)?.toDouble() ?? 30.0).clamp(1.0, 120.0),
              tonicHz:
                  ((m['tonicHz'] as num?)?.toDouble() ?? 146.83).clamp(70.0, 440.0),
              curveSemitones: curve,
              waveformBars: bars,
            );
          }
        }
        _offlineProfilesLoaded = true;
        revision.value++;
      }
    } catch (_) {}
  }

  /// Loads persisted vocal tonic calibration, vocal range & studio toggles from SharedPreferences.
  Future<void> loadPreferences() async {
    unawaited(loadOfflineClipPitchData());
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
      final savedStreak = prefs.getInt(_prefStreakDaysKey);
      if (savedStreak != null && savedStreak >= 0) {
        streakDaysNotifier.value = savedStreak;
      }
      final rawHistory = prefs.getString(_prefHistoryKey);
      if (rawHistory != null && rawHistory.isNotEmpty) {
        final decoded = jsonDecode(rawHistory);
        if (decoded is List) {
          final parsed = <NaghamTakeRecord>[];
          for (final item in decoded) {
            if (item is Map<String, dynamic>) {
              final rec = NaghamTakeRecord.fromJson(item);
              if (rec != null) parsed.add(rec);
            } else if (item is Map) {
              final rec = NaghamTakeRecord.fromJson(
                Map<String, dynamic>.from(item),
              );
              if (rec != null) parsed.add(rec);
            }
          }
          historyNotifier.value = parsed;
        }
      }
      final rawNotes = prefs.getString(_prefNotesKey);
      if (rawNotes != null && rawNotes.isNotEmpty) {
        final decoded = jsonDecode(rawNotes);
        if (decoded is List) {
          final parsed = <NaghamClipNote>[];
          for (final item in decoded) {
            if (item is Map) {
              final note = NaghamClipNote.fromJson(
                Map<String, dynamic>.from(item),
              );
              if (note != null) parsed.add(note);
            }
          }
          notesNotifier.value = parsed;
        }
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
    String? customWavKey,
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
      remoteTonicHz: userTonicHz,
      customWavKey: customWavKey,
    );
  }

  /// Segments either Maqam 8 scale steps or phrase melody anchors for step-by-step Drill.
  static List<MaqamDrillNote> buildDrillNotesForPreset(
    MaqamPhrasePreset preset, {
    bool scaleMode = false,
  }) {
    final maqam = preset.maqam;
    final degrees =
        maqamScaleDegrees[maqam] ?? const [0.0, 2.0, 3.0, 5.0, 7.0];
    final labels = libraryEntryFor(maqam).degreeLabels;

    if (scaleMode || preset.curveSemitones.length < 6) {
      return [
        for (int i = 0; i < degrees.length; i++)
          MaqamDrillNote(
            stepIndex: i,
            label: i < labels.length
                ? labels[i]
                : '+${degrees[i].toStringAsFixed(1)}',
            semitone: degrees[i],
            isQuarterTone: ((degrees[i] * 2).round() % 2 != 0),
          ),
      ];
    }

    double nearestScaleSnap(double st) {
      double best = degrees.first;
      double bestDist = double.infinity;
      for (int oct = -1; oct <= 1; oct++) {
        for (final d in degrees) {
          final cand = d + oct * 12.0;
          final dist = (st - cand).abs();
          if (dist < bestDist) {
            bestDist = dist;
            best = cand;
          }
        }
      }
      return best;
    }

    final out = <MaqamDrillNote>[];
    if (preset.cues.length >= 2) {
      for (final cue in preset.cues) {
        final rawSt = preset.targetAtProgress(cue.progress);
        final snapped = nearestScaleSnap(rawSt);
        out.add(
          MaqamDrillNote(
            stepIndex: out.length,
            label: cue.arabicLabel,
            semitone: snapped,
            isQuarterTone: ((snapped * 2).round() % 2 != 0),
          ),
        );
      }
      return out;
    }

    // Divide arbitrary/custom phrase contour cleanly into 6 melodic note steps
    const int segments = 6;
    for (int s = 0; s < segments; s++) {
      final t = (s + 0.5) / segments;
      final snapped = nearestScaleSnap(preset.targetAtProgress(t));
      if (out.isEmpty || (out.last.semitone - snapped).abs() >= 0.4) {
        out.add(
          MaqamDrillNote(
            stepIndex: out.length,
            label: 'Nada ${out.length + 1} (${snapped >= 0 ? "+" : ""}${snapped.toStringAsFixed(snapped == snapped.roundToDouble() ? 0 : 1)})',
            semitone: snapped,
            isQuarterTone: ((snapped * 2).round() % 2 != 0),
          ),
        );
      }
    }
    return out;
  }

  /// Pure-Dart RIFF/WAVE decoder converting 8/16/24/32-bit mono/stereo WAV into 16kHz Float32 PCM.
  static Float32List? decodeWavTo16kHzMono(
    Uint8List wavBytes, {
    int maxSeconds = 15,
  }) {
    if (wavBytes.length < 44) return null;
    if (String.fromCharCodes(wavBytes.sublist(0, 4)) != 'RIFF' ||
        String.fromCharCodes(wavBytes.sublist(8, 12)) != 'WAVE') {
      return null;
    }

    final bd = ByteData.sublistView(wavBytes);
    int pos = 12;
    int audioFormat = 1;
    int channels = 1;
    int srcSampleRate = 16000;
    int bitsPerSample = 16;
    int? dataOffset;
    int dataLength = 0;

    while (pos + 8 <= wavBytes.length) {
      final chunkId = String.fromCharCodes(wavBytes.sublist(pos, pos + 4));
      final chunkSize = bd.getUint32(pos + 4, Endian.little);
      final bodyStart = pos + 8;
      if (chunkId == 'fmt ' && bodyStart + 16 <= wavBytes.length) {
        audioFormat = bd.getUint16(bodyStart, Endian.little);
        channels = bd.getUint16(bodyStart + 2, Endian.little).clamp(1, 8);
        srcSampleRate = bd.getUint32(bodyStart + 4, Endian.little).clamp(4000, 192000);
        bitsPerSample = bd.getUint16(bodyStart + 14, Endian.little);
      } else if (chunkId == 'data') {
        dataOffset = bodyStart;
        dataLength = math.min(chunkSize, wavBytes.length - bodyStart);
        break;
      }
      pos = bodyStart + chunkSize + (chunkSize.isOdd ? 1 : 0);
    }

    if (dataOffset == null || dataLength <= 0) return null;
    if (audioFormat != 1 && audioFormat != 3) return null;
    final int bytesPerSample = bitsPerSample ~/ 8;
    if (bytesPerSample == 0) return null;
    final int frameStride = bytesPerSample * channels;
    final int totalFrames = dataLength ~/ frameStride;
    if (totalFrames < 512) return null;

    // Decode mono mix capped cleanly to [maxSeconds] source seconds
    final int maxSrcFrames =
        math.min(totalFrames, srcSampleRate * maxSeconds.clamp(1, 600));
    final monoSrc = Float32List(maxSrcFrames);

    for (int f = 0; f < maxSrcFrames; f++) {
      double sum = 0.0;
      final int frameBase = dataOffset + f * frameStride;
      for (int ch = 0; ch < channels; ch++) {
        final int p = frameBase + ch * bytesPerSample;
        double s = 0.0;
        if (audioFormat == 3 && bitsPerSample == 32) {
          s = bd.getFloat32(p, Endian.little);
        } else if (bitsPerSample == 16) {
          s = bd.getInt16(p, Endian.little) / 32768.0;
        } else if (bitsPerSample == 8) {
          s = (wavBytes[p] - 128) / 128.0;
        } else if (bitsPerSample == 24) {
          int v = wavBytes[p] | (wavBytes[p + 1] << 8) | (wavBytes[p + 2] << 16);
          if ((v & 0x800000) != 0) v -= 0x1000000;
          s = v / 8388608.0;
        } else if (bitsPerSample == 32) {
          s = bd.getInt32(p, Endian.little) / 2147483648.0;
        }
        sum += s;
      }
      monoSrc[f] = (sum / channels).clamp(-1.0, 1.0);
    }

    if (srcSampleRate == sampleRate) return monoSrc;

    // Linear resample down/up cleanly to 16000 Hz (never clamp to 15s mic buffer!)
    final int maxOutSamples = sampleRate * maxSeconds.clamp(1, 600);
    final int targetLen =
        ((maxSrcFrames * sampleRate) / srcSampleRate).round().clamp(512, maxOutSamples);
    final resampled = Float32List(targetLen);
    for (int i = 0; i < targetLen; i++) {
      final double srcPos = (i * (maxSrcFrames - 1)) / math.max(1, targetLen - 1);
      final int idx = srcPos.floor().clamp(0, maxSrcFrames - 2);
      final double frac = srcPos - idx;
      resampled[i] = monoSrc[idx] * (1.0 - frac) + monoSrc[idx + 1] * frac;
    }
    return resampled;
  }

  /// Extracts a true time-aligned pitch contour, waveform, and live RMS dB envelope
  /// from any 16 kHz Float32 mono audio buffer (Qari recitation or uploaded audio).
  /// Unlike silence-collapsed contours, every sample index in [timedSemitones]
  /// maps linearly to real audio timestamps `[0..durationSeconds]`, with `null`
  /// preserving exact breath pauses and unvoiced consonants.
  MaqamPhrasePreset? extractTimeAlignedPresetFrom16kHz({
    required Float32List samples16kHz,
    required TilawahMaqam maqam,
    required MaqamLevel level,
    required String title,
    String? idOverride,
    int? linkedSurah,
    int? linkedAyah,
    String arabicText = 'تِلَاوَةُ الْقَارِئ',
    Uint8List? backingWavBytes,
  }) {
    if (samples16kHz.length < _windowSamples) return null;
    final double dur = (samples16kHz.length / sampleRate).clamp(0.5, 600.0);
    final int hop = samples16kHz.length > sampleRate * 45 ? 1024 : _hopSamples;
    final int frameCount =
        ((samples16kHz.length - _windowSamples) ~/ hop) + 1;
    if (frameCount < 4) return null;

    final rawHz = List<double?>.filled(frameCount, null);
    final rawRmsDb = List<double>.filled(frameCount, -60.0);
    final voicedHz = <double>[];

    for (int f = 0; f < frameCount; f++) {
      final int off = f * hop;
      final est = estimatePitchDetailed(
        samples16kHz,
        sampleRate,
        offset: off,
        length: _windowSamples,
        rmsGate: 0.008,
      );
      final double db = est.rms > 1e-6
          ? (20.0 * math.log(est.rms) / math.ln10).clamp(-60.0, 0.0)
          : -60.0;
      rawRmsDb[f] = db;
      if (est.hz > 0.0 && est.confidence >= 0.48) {
        rawHz[f] = est.hz;
        voicedHz.add(est.hz);
      }
    }

    if (voicedHz.length < 4) return null;

    final sorted = List<double>.from(voicedHz)..sort();
    final double tonic =
        sorted[(sorted.length * 0.25).floor()].clamp(75.0, 420.0);

    // Convert to semitones relative to Qari's real tonic
    final rawSemi = List<double?>.filled(frameCount, null);
    for (int f = 0; f < frameCount; f++) {
      final hz = rawHz[f];
      if (hz != null) {
        rawSemi[f] = _hzToSemitones(hz, tonic).clamp(-12.0, 14.0);
      }
    }

    // Remove isolated 1-frame voiced glitches & bridge 1-frame tiny dropouts
    final cleaned = List<double?>.from(rawSemi);
    for (int f = 1; f < frameCount - 1; f++) {
      final prev = rawSemi[f - 1];
      final cur = rawSemi[f];
      final next = rawSemi[f + 1];
      if (cur != null && prev == null && next == null) {
        cleaned[f] = null;
      } else if (cur == null &&
          prev != null &&
          next != null &&
          (prev - next).abs() < 3.0) {
        cleaned[f] = (prev + next) * 0.5;
      }
    }

    // 3-point median filter within voiced neighborhoods to eliminate octave jumps
    final median = List<double?>.filled(frameCount, null);
    for (int f = 0; f < frameCount; f++) {
      final cur = cleaned[f];
      if (cur == null) continue;
      final win = <double>[cur];
      if (f > 0 && cleaned[f - 1] != null) win.add(cleaned[f - 1]!);
      if (f + 1 < frameCount && cleaned[f + 1] != null) {
        win.add(cleaned[f + 1]!);
      }
      win.sort();
      median[f] = win[win.length ~/ 2];
    }

    // Light 3-point smoothing inside contiguous voiced segments (preserves cengkok)
    final smoothedTimed = List<double?>.filled(frameCount, null);
    for (int f = 0; f < frameCount; f++) {
      final cur = median[f];
      if (cur == null) continue;
      final prev = f > 0 ? median[f - 1] : null;
      final next = f + 1 < frameCount ? median[f + 1] : null;
      if (prev != null && next != null) {
        smoothedTimed[f] = prev * 0.25 + cur * 0.50 + next * 0.25;
      } else if (prev != null) {
        smoothedTimed[f] = prev * 0.30 + cur * 0.70;
      } else if (next != null) {
        smoothedTimed[f] = cur * 0.70 + next * 0.30;
      } else {
        smoothedTimed[f] = cur;
      }
    }

    // Resample timedSemitones to a clean ~20 Hz display grid (120..560 points)
    final int timedLen = (dur * 20.0).round().clamp(120, 560);
    final timedOut = List<double?>.filled(timedLen, null);
    for (int i = 0; i < timedLen; i++) {
      final double pos =
          (i / math.max(1, timedLen - 1)) * (frameCount - 1);
      final int idx = pos.floor().clamp(0, frameCount - 2);
      final double frac = pos - idx;
      final double? a = smoothedTimed[idx];
      final double? b = smoothedTimed[idx + 1];
      if (a != null && b != null) {
        timedOut[i] = a * (1.0 - frac) + b * frac;
      } else if (a != null && frac < 0.5) {
        timedOut[i] = a;
      } else if (b != null && frac >= 0.5) {
        timedOut[i] = b;
      }
    }

    // Build continuous curveSemitones (interpolated across silences for scoring)
    final continuous = List<double>.filled(timedLen, 0.0);
    int? lastVoicedIdx;
    for (int i = 0; i < timedLen; i++) {
      final v = timedOut[i];
      if (v != null) {
        continuous[i] = v;
        if (lastVoicedIdx == null) {
          for (int k = 0; k < i; k++) {
            continuous[k] = v;
          }
        } else if (i - lastVoicedIdx > 1) {
          final double v0 = continuous[lastVoicedIdx];
          final int span = i - lastVoicedIdx;
          for (int k = lastVoicedIdx + 1; k < i; k++) {
            final double f = (k - lastVoicedIdx) / span;
            continuous[k] = v0 * (1.0 - f) + v * f;
          }
        }
        lastVoicedIdx = i;
      }
    }
    if (lastVoicedIdx != null && lastVoicedIdx < timedLen - 1) {
      final double tail = continuous[lastVoicedIdx];
      for (int k = lastVoicedIdx + 1; k < timedLen; k++) {
        continuous[k] = tail;
      }
    }

    // Real 96-bar normalized RMS waveform directly from Qari PCM
    const int barCount = 96;
    final int step = math.max(1, samples16kHz.length ~/ barCount);
    final rawBars = <double>[];
    double maxRms = 1e-4;
    for (int b = 0; b < barCount; b++) {
      final int start = b * step;
      final int end = b == barCount - 1
          ? samples16kHz.length
          : math.min(samples16kHz.length, start + step);
      double sumSq = 0.0;
      final int count = math.max(1, end - start);
      for (int i = start; i < end; i++) {
        final v = samples16kHz[i];
        sumSq += v * v;
      }
      final rms = math.sqrt(sumSq / count);
      if (rms > maxRms) maxRms = rms;
      rawBars.add(rms);
    }
    final waveformBars = rawBars
        .map((r) => (r / maxRms).clamp(0.06, 1.0))
        .toList(growable: false);

    // Resample RMS dB envelope for live VU meter during Qari LISTEN playback
    final int envLen = (dur * 15.0).round().clamp(96, 360);
    final rmsEnv = _resampleCurve(rawRmsDb, targetLen: envLen);

    final id = idOverride ?? 'audio_${DateTime.now().millisecondsSinceEpoch}';
    if (backingWavBytes != null) {
      cacheReferenceWav(id, backingWavBytes);
    }
    return MaqamPhrasePreset(
      id: id,
      maqam: maqam,
      level: level,
      titleId: title,
      titleEn: title,
      arabicText: arabicText,
      referenceDesc:
          'Kontur pitch real-time (${dur.toStringAsFixed(1)}d • Qarar ${tonic.round()} Hz)',
      linkedSurah: linkedSurah,
      linkedAyah: linkedAyah,
      durationSeconds: dur,
      curveSemitones: continuous,
      remoteTonicHz: tonic,
      customWavKey: backingWavBytes != null ? id : null,
      waveformBars: waveformBars,
      timedSemitones: timedOut,
      rmsEnvelopeDb: rmsEnv,
    );
  }

  /// Extracts a pitch trajectory from any 16 kHz Float32 mono audio buffer
  /// to create an instant custom reference guide (Practice Studio "Use Your Own Audio").
  MaqamPhrasePreset? extractCustomPresetFrom16kHz({
    required Float32List samples16kHz,
    required TilawahMaqam maqam,
    required MaqamLevel level,
    required String title,
    Uint8List? backingWavBytes,
  }) {
    return extractTimeAlignedPresetFrom16kHz(
      samples16kHz: samples16kHz,
      maqam: maqam,
      level: level,
      title: title,
      arabicText: 'مَقْطَع صَوْتِي مُخَصَّص',
      backingWavBytes: backingWavBytes,
    );
  }

  /// Computes normalized [barCount] amplitude peaks in `[0.06..1.0]` from the recorded PCM16 take.
  List<double> computeWaveformBars({int barCount = 72}) {
    if (barCount <= 0 || _recordedPcm16.length < barCount) {
      return const [];
    }
    final int step = _recordedPcm16.length ~/ barCount;
    final out = <double>[];
    for (int b = 0; b < barCount; b++) {
      final int start = b * step;
      final int end =
          b == barCount - 1 ? _recordedPcm16.length : math.min(_recordedPcm16.length, start + step);
      int peak = 0;
      for (int i = start; i < end; i++) {
        final v = _recordedPcm16[i].abs();
        if (v > peak) peak = v;
      }
      out.add((peak / 32768.0).clamp(0.06, 1.0));
    }
    return out;
  }

  /// Exports captured raw 16 kHz mono PCM16 audio for the active take (or null if < 0.2s).
  Int16List? exportRecordedPcm16() {
    if (_recordedPcm16.length < 3200) return null;
    return Int16List.fromList(_recordedPcm16);
  }

  /// Returns cached/disk WAV bytes for a saved practice take.
  Future<Uint8List?> loadTakeWavBytes(NaghamTakeRecord take) async {
    final mem = _takeWavMemoryCache[take.id];
    if (mem != null) return mem;
    if (!kIsWeb && take.wavFilePath != null) {
      try {
        final f = io.File(take.wavFilePath!);
        if (await f.exists()) {
          final bytes = await f.readAsBytes();
          _takeWavMemoryCache[take.id] = bytes;
          return bytes;
        }
      } catch (_) {}
    }
    return null;
  }

  /// Persists a completed vocal practice take, score metrics, WAV recording & daily streak.
  Future<NaghamTakeRecord?> saveCurrentTake({
    required TilawahMaqam maqam,
    required MaqamLevel level,
    required MaqamPhrasePreset preset,
    required MaqamAnalysisResult result,
    Uint8List? wavBytes,
  }) async {
    if (result.userCurve.length < 4 && wavBytes == null) return null;
    final now = DateTime.now();
    final id = 'take_${now.millisecondsSinceEpoch}';
    String? savedPath;

    if (wavBytes != null) {
      if (_takeWavMemoryCache.length >= 15) {
        _takeWavMemoryCache.remove(_takeWavMemoryCache.keys.first);
      }
      _takeWavMemoryCache[id] = wavBytes;

      if (!kIsWeb) {
        try {
          final dir = await getApplicationDocumentsDirectory();
          final takesDir = io.Directory('${dir.path}/nagham_takes');
          if (!await takesDir.exists()) {
            await takesDir.create(recursive: true);
          }
          final file = io.File('${takesDir.path}/$id.wav');
          await file.writeAsBytes(wavBytes, flush: true);
          savedPath = file.path;
        } catch (_) {}
      }
    }

    final double durSec = wavBytes != null && wavBytes.length > 44
        ? ((wavBytes.length - 44) / (sampleRate * 2)).clamp(0.4, 30.0)
        : (result.userCurve.length * 0.036).clamp(0.5, 15.0);

    final record = NaghamTakeRecord(
      id: id,
      maqam: maqam,
      level: level,
      presetId: preset.id,
      presetTitle: preset.titleId,
      tonicHz: userTonicHz,
      overallScorePct: result.overallScorePct,
      similarityPct: result.similarityPct,
      intervalAccuracyPct: result.intervalAccuracyPct,
      stabilityVibratoPct: result.stabilityVibratoPct,
      durationSec: durSec,
      createdAtMs: now.millisecondsSinceEpoch,
      wavFilePath: savedPath,
      curveSemitones: _resampleCurve(result.userCurve, targetLen: 40),
    );

    final nextList = <NaghamTakeRecord>[record, ...historyNotifier.value];
    if (nextList.length > 25) {
      final removed = nextList.sublist(25);
      nextList.removeRange(25, nextList.length);
      for (final old in removed) {
        _takeWavMemoryCache.remove(old.id);
        if (!kIsWeb && old.wavFilePath != null) {
          unawaited(
            io.File(old.wavFilePath!)
                .delete()
                .catchError((_) => io.File(old.wavFilePath!)),
          );
        }
      }
    }
    historyNotifier.value = nextList;
    await _updateStreakAndPersistHistory(now);
    revision.value++;
    return record;
  }

  Future<void> deleteTake(String takeId) async {
    final next = <NaghamTakeRecord>[];
    for (final rec in historyNotifier.value) {
      if (rec.id == takeId) {
        _takeWavMemoryCache.remove(rec.id);
        if (!kIsWeb && rec.wavFilePath != null) {
          try {
            await io.File(rec.wavFilePath!).delete();
          } catch (_) {}
        }
      } else {
        next.add(rec);
      }
    }
    historyNotifier.value = next;
    await _persistHistoryOnly();
    revision.value++;
  }

  Future<void> _updateStreakAndPersistHistory(DateTime now) async {
    final String todayKey =
        '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
    final yest = now.subtract(const Duration(days: 1));
    final String yestKey =
        '${yest.year}-${yest.month.toString().padLeft(2, '0')}-${yest.day.toString().padLeft(2, '0')}';
    try {
      final prefs = await SharedPreferences.getInstance();
      final lastDay = prefs.getString(_prefLastPracticeDayKey);
      int streak = prefs.getInt(_prefStreakDaysKey) ?? streakDaysNotifier.value;
      if (lastDay == todayKey) {
        streak = math.max(1, streak);
      } else if (lastDay == yestKey) {
        streak = math.max(1, streak + 1);
      } else {
        streak = 1;
      }
      streakDaysNotifier.value = streak;
      await prefs.setInt(_prefStreakDaysKey, streak);
      await prefs.setString(_prefLastPracticeDayKey, todayKey);
      await prefs.setString(
        _prefHistoryKey,
        jsonEncode(historyNotifier.value.map((e) => e.toJson()).toList()),
      );
    } catch (_) {}
  }

  Future<void> _persistHistoryOnly() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _prefHistoryKey,
        jsonEncode(historyNotifier.value.map((e) => e.toJson()).toList()),
      );
    } catch (_) {}
  }

  Future<void> addClipNote({
    required String presetId,
    required double progress,
    required double timeSec,
    required String text,
  }) async {
    final cleaned = text.trim();
    if (cleaned.isEmpty) return;
    final note = NaghamClipNote(
      id: 'note_${DateTime.now().millisecondsSinceEpoch}',
      presetId: presetId,
      progress: progress.clamp(0.0, 1.0),
      timeSec: timeSec.clamp(0.0, 300.0),
      text: cleaned,
      createdAtMs: DateTime.now().millisecondsSinceEpoch,
    );
    notesNotifier.value = [note, ...notesNotifier.value];
    revision.value++;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _prefNotesKey,
        jsonEncode(notesNotifier.value.map((e) => e.toJson()).toList()),
      );
    } catch (_) {}
  }

  Future<void> deleteClipNote(String noteId) async {
    notesNotifier.value =
        notesNotifier.value.where((n) => n.id != noteId).toList(growable: false);
    revision.value++;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _prefNotesKey,
        jsonEncode(notesNotifier.value.map((e) => e.toJson()).toList()),
      );
    } catch (_) {}
  }

  void reset() {
    _samples.clear();
    _recordedPcm16.clear();
    _medianWindow.clear();
    _calibrationHz.clear();
    _emaHz = null;
    _consecutiveSilenceTicks = 0;
    _syntheticTimeMs = 0;
    latestSampleNotifier.value = null;
    liveLevelDbNotifier.value = -60.0;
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

    double sumSq = 0.0;
    for (int i = 0; i < chunk.length; i++) {
      final v = chunk[i];
      sumSq += v * v;
    }
    final double chunkRms = math.sqrt(sumSq / chunk.length);
    liveLevelDbNotifier.value = chunkRms <= 1e-4
        ? -60.0
        : (20.0 * math.log(chunkRms) / math.ln10).clamp(-60.0, 0.0);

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

    if (!isCalibratingNotifier.value &&
        (_samples.isNotEmpty || updatedTimeline) &&
        _recordedPcm16.length < _maxRecordedPcmSamples) {
      final int avail = _maxRecordedPcmSamples - _recordedPcm16.length;
      final int toCopy = math.min(chunk.length, avail);
      for (int i = 0; i < toCopy; i++) {
        _recordedPcm16.add((chunk[i] * 32767.0).round().clamp(-32767, 32767));
      }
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
