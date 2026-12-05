import 'package:flutter/foundation.dart';

import 'prayer_flow_models.dart';
import 'sholat_posture.dart';

/// Which signal caused a stage transition in Live Sholat.
enum LiveSholatSource {
  start,
  voice,
  keyword,
  proximity,
  lightSensor,
  timer,
  manual,
}

/// Prayer transition keywords recognized from offline Sherpa-ONNX Arabic transcripts.
enum LiveSholatKeyword { takbir, samiAllah, fatihahEnd, salam }

/// Pure phonetic/orthographic keyword matcher for prayer phrases recognized by Sherpa-ONNX.
class LiveSholatKeywordMatcher {
  LiveSholatKeywordMatcher._();

  static final RegExp _diacritics =
      RegExp(r'[\u064B-\u065F\u0670\u06D6-\u06ED\u0640]');
  static final RegExp _nonArabicOrSpace = RegExp(r'[^\u0621-\u064A\s]');
  static final RegExp _multiSpace = RegExp(r'\s+');
  static final RegExp _ameenWord = RegExp(r'(?:^|\s)امين(?:\s|$)');

  static String normalizeArabic(String input) {
    if (input.isEmpty) return '';
    var s = input.replaceAll(_diacritics, '');
    s = s
        .replaceAll('أ', 'ا')
        .replaceAll('إ', 'ا')
        .replaceAll('آ', 'ا')
        .replaceAll('ٱ', 'ا')
        .replaceAll('ة', 'ه')
        .replaceAll('ى', 'ي')
        .replaceAll('ؤ', 'و')
        .replaceAll('ئ', 'ي');
    s = s.replaceAll(_nonArabicOrSpace, ' ');
    return s.replaceAll(_multiSpace, ' ').trim();
  }

  /// Matches the highest-priority canonical prayer keyword in [rawArabic].
  /// Guards against Tashahhud phrases ("السلام عليك أيها النبي" / "السلام علينا")
  /// and plain Bismillah/Alhamdulillah ("الله" alone).
  static LiveSholatKeyword? match(String rawArabic) {
    final norm = normalizeArabic(rawArabic);
    if (norm.isEmpty) return null;

    // 1. Salam (guard against Tashahhud phrases "أيها" and "علينا")
    if (!norm.contains('ايها') &&
        !norm.contains('علينا') &&
        (norm.contains('السلام عليكم') ||
            norm.contains('سلام عليكم') ||
            norm.contains('السلام عليك') ||
            norm.contains('عليكم ورحمه'))) {
      return LiveSholatKeyword.salam;
    }

    // 2. Sami'allahu liman hamidah (Ruku' -> I'tidal lock)
    if (norm.contains('سمع الله') ||
        norm.contains('لمن حمده') ||
        norm.contains('سمع الله لمن')) {
      return LiveSholatKeyword.samiAllah;
    }

    // 3. End of Al-Fatihah ("Walad-dhallin" / standalone "Ameen")
    if (norm.contains('ولا الضالين') ||
        norm.contains('الضالين') ||
        _ameenWord.hasMatch(norm)) {
      return LiveSholatKeyword.fatihahEnd;
    }

    // 4. Takbir ("Allahu Akbar" — never match plain "Allah" / "Bismillah")
    if (norm.contains('الله اكبر') ||
        norm.contains('لله اكبر') ||
        norm.contains('الله كبر') ||
        norm.contains('الله اكب')) {
      return LiveSholatKeyword.takbir;
    }

    return null;
  }
}

/// Informational / warning events raised while praying live.
enum LiveSholatAlert {
  /// Reminder at the start of the final sitting: do NOT stand up again.
  finalSittingReminder,

  /// First sitting reminder (Tasyahud Awal) after rakaat 2 of a 3/4-rakaat prayer.
  firstSittingReminder,

  /// Sujud detected in a stage where it was not expected (possible extra/skipped movement).
  unexpectedSujud,

  /// User manually corrected the rakaat counter.
  rakaatCorrected,
}

/// One planned movement of a live prayer.
@immutable
class LiveSholatStage {
  final int index;
  final int rakaat;
  final SholatPosture posture;

  /// Minimum time (tuma'ninah) before auto-advance is allowed.
  final double minSeconds;

  /// Typical duration used for timer fallback when no sensor signal arrives.
  final double expectedSeconds;

  /// Whether recitation in this stage is normally audible (jahr).
  final bool isJahr;

  const LiveSholatStage({
    required this.index,
    required this.rakaat,
    required this.posture,
    required this.minSeconds,
    required this.expectedSeconds,
    this.isJahr = false,
  });

  bool get isSujud =>
      posture == SholatPosture.sujud1 || posture == SholatPosture.sujud2;
}

/// Ordered list of movements for one Fardhu prayer.
@immutable
class LiveSholatPlan {
  final PrayerSlotKind slot;
  final int totalRakaat;
  final List<LiveSholatStage> stages;

  const LiveSholatPlan._({
    required this.slot,
    required this.totalRakaat,
    required this.stages,
  });

  static int rakaatCountFor(PrayerSlotKind slot) {
    switch (slot) {
      case PrayerSlotKind.subuh:
        return 2;
      case PrayerSlotKind.maghrib:
        return 3;
      case PrayerSlotKind.dzuhur:
      case PrayerSlotKind.ashar:
      case PrayerSlotKind.isya:
        return 4;
      case PrayerSlotKind.sunnah:
      case PrayerSlotKind.custom:
        return 2;
    }
  }

  static bool isJahrRakaat(PrayerSlotKind slot, int rakaat) {
    switch (slot) {
      case PrayerSlotKind.subuh:
      case PrayerSlotKind.maghrib:
      case PrayerSlotKind.isya:
        return rakaat <= 2;
      case PrayerSlotKind.dzuhur:
      case PrayerSlotKind.ashar:
        return false;
      case PrayerSlotKind.sunnah:
      case PrayerSlotKind.custom:
        return false;
    }
  }

  factory LiveSholatPlan.build({
    required PrayerSlotKind slot,
    bool includeQunutSubuh = false,
  }) {
    final total = rakaatCountFor(slot);
    final stages = <LiveSholatStage>[];

    void add(
      int rakaat,
      SholatPosture posture,
      double minS,
      double expectedS, {
      bool jahr = false,
    }) {
      stages.add(LiveSholatStage(
        index: stages.length,
        rakaat: rakaat,
        posture: posture,
        minSeconds: minS,
        expectedSeconds: expectedS,
        isJahr: jahr,
      ));
    }

    for (int r = 1; r <= total; r++) {
      final jahr = isJahrRakaat(slot, r);
      if (r == 1) {
        add(r, SholatPosture.takbir, 1.0, 3.0, jahr: jahr);
      }
      // Rakaat 1 & 2 include Surah after Al-Fatihah; rakaat 1 also Iftitah.
      final double qiyamExpected = r == 1 ? 60 : (r == 2 ? 50 : 30);
      add(r, SholatPosture.qiyamRead, 12.0, qiyamExpected, jahr: jahr);
      add(r, SholatPosture.ruku, 3.0, 8.0);
      add(r, SholatPosture.itidal, 2.0, 5.0, jahr: jahr);
      if (includeQunutSubuh && slot == PrayerSlotKind.subuh && r == total) {
        add(r, SholatPosture.qunut, 10.0, 35.0, jahr: true);
      }
      add(r, SholatPosture.sujud1, 3.0, 8.0);
      add(r, SholatPosture.dudukAntaraDuaSujud, 2.0, 6.0);
      add(r, SholatPosture.sujud2, 3.0, 8.0);
      if (r == 2 && total > 2) {
        add(r, SholatPosture.tasyahudAwal, 10.0, 25.0);
      }
      if (r == total) {
        add(r, SholatPosture.tasyahudAkhir, 20.0, 50.0);
        add(r, SholatPosture.salam, 2.0, 6.0, jahr: true);
      }
    }

    return LiveSholatPlan._(slot: slot, totalRakaat: total, stages: stages);
  }

  int firstStageIndexOfRakaat(int rakaat) {
    final r = rakaat.clamp(1, totalRakaat);
    for (final s in stages) {
      if (s.rakaat == r && s.posture == SholatPosture.qiyamRead) {
        return s.index;
      }
    }
    return 0;
  }
}

/// Actual time spent in a stage.
@immutable
class LiveStageRecord {
  final LiveSholatStage stage;
  final double seconds;
  final LiveSholatSource exitedBy;

  const LiveStageRecord({
    required this.stage,
    required this.seconds,
    required this.exitedBy,
  });
}

/// Post-prayer "Rapor Khusyuk".
@immutable
class LiveSholatReport {
  final PrayerSlotKind slot;
  final int totalRakaat;
  final int completedRakaat;
  final double totalSeconds;
  final bool finishedWithSalam;
  final Map<SholatPosture, double> averageSeconds;
  final List<LiveStageRecord> shortTumaninah;
  final int unexpectedSujudCount;
  final int sujudBeforeSalamCount;
  final int rakaatCorrections;
  final int proximityTransitions;
  final int voiceTransitions;
  final int keywordTransitions;
  final int lightTransitions;

  const LiveSholatReport({
    required this.slot,
    required this.totalRakaat,
    required this.completedRakaat,
    required this.totalSeconds,
    required this.finishedWithSalam,
    required this.averageSeconds,
    required this.shortTumaninah,
    required this.unexpectedSujudCount,
    required this.sujudBeforeSalamCount,
    required this.rakaatCorrections,
    required this.proximityTransitions,
    required this.voiceTransitions,
    this.keywordTransitions = 0,
    this.lightTransitions = 0,
  });

  /// True when the prayer was ended before reaching the final rakaat.
  bool get possiblyMissingRakaat => completedRakaat < totalRakaat;

  /// Suggest Sujud Sahwi when doubts were recorded during the prayer.
  bool get suggestSujudSahwi =>
      possiblyMissingRakaat ||
      unexpectedSujudCount > 0 ||
      rakaatCorrections > 0;
}

/// Signal-driven state machine for Live Sholat ("Sajadah Pintar").
///
/// All inputs carry a monotonic timestamp in seconds so the engine is fully
/// deterministic and unit-testable. The UI feeds:
///  - [onVoice] from microphone voice-activity detection,
///  - [onProximity] from the phone proximity sensor (face near phone = sujud),
///  - [tick] periodically for timer fallback,
///  - [next] / [previous] / [adjustRakaat] for manual control.
class LiveSholatEngine extends ChangeNotifier {
  LiveSholatEngine({
    required this.plan,
    this.useVoice = true,
    this.useProximity = true,
    this.useLightSensor = true,
    this.tempo = 1.0,
  });

  static const Map<SholatPosture, double> tumaninahThresholds = {
    SholatPosture.ruku: 3.0,
    SholatPosture.itidal: 2.0,
    SholatPosture.sujud1: 3.0,
    SholatPosture.sujud2: 3.0,
    SholatPosture.dudukAntaraDuaSujud: 2.0,
  };

  final LiveSholatPlan plan;
  bool useVoice;
  bool useProximity;
  bool useLightSensor;

  /// >1.0 = slower (more time per stage), <1.0 = faster.
  double tempo;

  /// Called after every stage transition.
  void Function(LiveSholatStage? from, LiveSholatStage to, LiveSholatSource by)?
      onStageChanged;

  /// Called for reminders / warnings.
  void Function(LiveSholatAlert alert)? onAlert;

  /// Called when an offline ASR keyword is consumed so the audio host flushes
  /// Sherpa's buffer before the next stage.
  VoidCallback? onKeywordConsumed;

  /// Called once the final Salam completes.
  VoidCallback? onFinished;

  bool _started = false;
  bool _finished = false;
  bool _paused = false;
  int _stageIndex = 0;
  double _now = 0;
  double _stageStart = 0;
  double _pausedAt = 0;
  double _startTime = 0;

  bool proximityAvailable = false;
  bool lightSensorAvailable = false;
  bool _near = false;
  bool _proxNear = false;
  bool _luxNear = false;
  double _nearSince = 0;
  double? _baselineLux;
  double _luxDropSince = -1;

  bool _speaking = false;
  double _speechInStage = 0;
  double _speechStartedAt = 0;
  double _silenceSince = 0;
  bool _onsetAfterSilenceInStage = false;

  LiveSholatKeyword? lastKeyword;
  String lastHeardText = '';
  bool fatihahCompletedInRakaat = false;
  double _lastKeywordAt = -10.0;
  double _learnedPaceScale = 1.0;

  final List<LiveStageRecord> _records = [];
  int _unexpectedSujud = 0;
  int _sujudBeforeSalam = 0;
  int _rakaatCorrections = 0;
  int _proximityTransitions = 0;
  int _voiceTransitions = 0;
  int _keywordTransitions = 0;
  int _lightTransitions = 0;

  bool get started => _started;
  bool get finished => _finished;
  bool get paused => _paused;
  bool get isNear => _near;
  bool get isSpeaking => _speaking;
  int get stageIndex => _stageIndex;
  LiveSholatStage get currentStage => plan.stages[_stageIndex];
  LiveSholatStage? get nextStage => _stageIndex + 1 < plan.stages.length
      ? plan.stages[_stageIndex + 1]
      : null;
  int get currentRakaat => currentStage.rakaat;
  List<LiveStageRecord> get records => List.unmodifiable(_records);
  double get elapsedInStage => _paused ? _pausedAt - _stageStart : _now - _stageStart;
  double get totalElapsed => _now - _startTime;
  double get learnedPaceScale => _learnedPaceScale;

  /// Whether proximity sensor alone is anchoring sujud stages.
  bool get proximityActive => useProximity && proximityAvailable;

  /// True when either proximity OR ambient light drop fusion can detect sujud.
  bool get sujudSensorActive =>
      proximityActive || (useLightSensor && lightSensorAvailable);

  void start(double now) {
    _started = true;
    _finished = false;
    _paused = false;
    _now = now;
    _startTime = now;
    _stageIndex = 0;
    _stageStart = now;
    _resetVoiceStageState(now);
    _records.clear();
    _unexpectedSujud = 0;
    _sujudBeforeSalam = 0;
    _rakaatCorrections = 0;
    _proximityTransitions = 0;
    _voiceTransitions = 0;
    _keywordTransitions = 0;
    _lightTransitions = 0;
    _proxNear = false;
    _luxNear = false;
    _near = false;
    _baselineLux = null;
    _luxDropSince = -1;
    lastKeyword = null;
    lastHeardText = '';
    fatihahCompletedInRakaat = false;
    _lastKeywordAt = -10.0;
    _learnedPaceScale = 1.0;
    onStageChanged?.call(null, currentStage, LiveSholatSource.start);
    notifyListeners();
  }

  void pause(double now) {
    if (!_started || _finished || _paused) return;
    _now = now;
    _paused = true;
    _pausedAt = now;
    notifyListeners();
  }

  void resume(double now) {
    if (!_paused) return;
    final pausedFor = now - _pausedAt;
    _stageStart += pausedFor;
    _startTime += pausedFor;
    _silenceSince += pausedFor;
    _now = now;
    _paused = false;
    notifyListeners();
  }

  /// Periodic timer input (e.g. every 250ms).
  void tick(double now) {
    if (!_started || _finished || _paused) return;
    _now = now;
    _evaluate();
  }

  /// Voice activity input from the microphone.
  void onVoice(bool speaking, double now) {
    if (!_started || _finished) return;
    if (speaking == _speaking) {
      _now = now;
      return;
    }
    _now = now;
    if (speaking) {
      _speaking = true;
      _speechStartedAt = now;
      if (now - _silenceSince >= 1.5 && elapsedInStage >= currentStage.minSeconds) {
        _onsetAfterSilenceInStage = true;
      }
    } else {
      _speaking = false;
      _speechInStage += (now - _speechStartedAt).clamp(0.0, 600.0);
      _silenceSince = now;
    }
    if (!_paused) _evaluate();
    notifyListeners();
  }

  /// Feeds an offline Sherpa-ONNX Arabic transcript into the FSM keyword spotter.
  /// Returns true when a keyword triggers or locks a prayer stage event.
  bool onTranscript(String rawArabic, double now, {bool isFinal = false}) {
    if (!_started || _finished || _paused || !useVoice) return false;
    _now = now;
    if (rawArabic.trim().isNotEmpty) {
      lastHeardText = rawArabic.trim();
    }
    final kw = LiveSholatKeywordMatcher.match(rawArabic);
    if (kw == null) return false;

    final stage = currentStage;
    final el = elapsedInStage;

    // Fatihah end marks Al-Fatihah done without forcing immediate ruku (allows Surah in R1-R2)
    if (kw == LiveSholatKeyword.fatihahEnd) {
      if (stage.posture == SholatPosture.qiyamRead && !fatihahCompletedInRakaat) {
        fatihahCompletedInRakaat = true;
        lastKeyword = kw;
        _lastKeywordAt = now;
        onKeywordConsumed?.call();
        notifyListeners();
        return true;
      }
      return false;
    }

    if (now - _lastKeywordAt < 1.6) return false;

    bool triggered = false;
    switch (kw) {
      case LiveSholatKeyword.takbir:
        switch (stage.posture) {
          case SholatPosture.takbir:
            if (el >= 0.4) {
              _advance(LiveSholatSource.keyword);
              triggered = true;
            }
            break;
          case SholatPosture.qiyamRead:
            final double minQiyam = fatihahCompletedInRakaat ? 6.0 : stage.minSeconds;
            if (el >= minQiyam) {
              _advance(LiveSholatSource.keyword);
              triggered = true;
            }
            break;
          case SholatPosture.itidal:
          case SholatPosture.qunut:
            if (el >= 1.5) {
              _advance(LiveSholatSource.keyword);
              triggered = true;
            }
            break;
          case SholatPosture.sujud1:
          case SholatPosture.sujud2:
            if (el >= 1.8) {
              _advance(LiveSholatSource.keyword);
              triggered = true;
            }
            break;
          case SholatPosture.dudukAntaraDuaSujud:
            if (el >= 1.2) {
              _advance(LiveSholatSource.keyword);
              triggered = true;
            }
            break;
          case SholatPosture.tasyahudAwal:
            if (el >= 6.0) {
              _advance(LiveSholatSource.keyword);
              triggered = true;
            }
            break;
          case SholatPosture.ruku:
          case SholatPosture.tasyahudAkhir:
          case SholatPosture.salam:
          case SholatPosture.sujudTilawah:
          case SholatPosture.dzikir:
            break;
        }
        break;

      case LiveSholatKeyword.samiAllah:
        if (stage.posture == SholatPosture.ruku && el >= 1.5) {
          _advance(LiveSholatSource.keyword);
          triggered = true;
        }
        break;

      case LiveSholatKeyword.salam:
        if (stage.posture == SholatPosture.tasyahudAkhir && el >= 6.0) {
          _advance(LiveSholatSource.keyword);
          triggered = true;
        } else if (stage.posture == SholatPosture.salam && el >= 1.5) {
          _advance(LiveSholatSource.keyword);
          triggered = true;
        }
        break;

      case LiveSholatKeyword.fatihahEnd:
        break;
    }

    if (triggered) {
      lastKeyword = kw;
      _lastKeywordAt = now;
      onKeywordConsumed?.call();
      notifyListeners();
    }
    return triggered;
  }

  /// Proximity input: `near == true` when the face/forehead is close to phone.
  void onProximity(bool near, double now) {
    if (!_started || _finished) return;
    _now = now;
    if (near == _proxNear) return;
    _proxNear = near;
    if (!proximityActive) {
      _near = _proxNear || _luxNear;
      notifyListeners();
      return;
    }
    _handleSujudSensorEdge(
      _proxNear || _luxNear,
      now,
      LiveSholatSource.proximity,
    );
  }

  /// Ambient light sensor input (lux) for Proximity + Lux-Drop sujud fusion.
  void onLightLux(double lux, double now) {
    if (!_started || _finished) return;
    _now = now;
    if (lux > 5.0 && !_luxNear && !_proxNear && !currentStage.isSujud) {
      _baselineLux =
          _baselineLux == null ? lux : (_baselineLux! * 0.90 + lux * 0.10);
    }
    if (_paused || !useLightSensor || !lightSensorAvailable) return;
    final baseline = _baselineLux;
    if (baseline == null || baseline < 15.0) return;

    if (!_luxNear && lux <= baseline * 0.28) {
      if (_luxDropSince < 0) {
        _luxDropSince = now;
      } else if (now - _luxDropSince >= 0.25) {
        _luxNear = true;
        _handleSujudSensorEdge(
          _proxNear || _luxNear,
          now,
          LiveSholatSource.lightSensor,
        );
      }
    } else if (!_luxNear) {
      _luxDropSince = -1;
    } else if (_luxNear && lux >= baseline * 0.55) {
      _luxNear = false;
      _luxDropSince = -1;
      _handleSujudSensorEdge(
        _proxNear || _luxNear,
        now,
        LiveSholatSource.lightSensor,
      );
    }
  }

  void _handleSujudSensorEdge(
    bool effectiveNear,
    double now,
    LiveSholatSource source,
  ) {
    if (effectiveNear == _near) return;
    _near = effectiveNear;
    if (effectiveNear) _nearSince = now;
    notifyListeners();
    if (_paused || !sujudSensorActive) return;

    final stage = currentStage;
    final el = elapsedInStage;

    if (effectiveNear) {
      switch (stage.posture) {
        case SholatPosture.sujud1:
        case SholatPosture.sujud2:
          return;
        case SholatPosture.dudukAntaraDuaSujud:
          _advance(source);
          return;
        case SholatPosture.takbir:
        case SholatPosture.qiyamRead:
        case SholatPosture.ruku:
        case SholatPosture.itidal:
        case SholatPosture.qunut:
          // Going down to sujud: jump to Sujud 1 of this rakaat.
          final target = _indexOfInRakaat(stage.rakaat, SholatPosture.sujud1);
          if (target != null) {
            _jumpTo(target, source);
          }
          return;
        case SholatPosture.tasyahudAkhir:
          // Most likely Sujud Sahwi before Salam (informational).
          _sujudBeforeSalam++;
          notifyListeners();
          return;
        case SholatPosture.tasyahudAwal:
          if (el > 1.5) {
            _unexpectedSujud++;
            onAlert?.call(LiveSholatAlert.unexpectedSujud);
            notifyListeners();
          }
          return;
        case SholatPosture.salam:
        case SholatPosture.sujudTilawah:
        case SholatPosture.dzikir:
          return;
      }
    } else {
      final nearDuration = now - _nearSince;
      if (stage.isSujud && nearDuration >= 0.8) {
        _advance(source);
      }
    }
  }

  void next() {
    if (!_started || _finished) return;
    _advance(LiveSholatSource.manual);
  }

  void previous() {
    if (!_started || _finished || _stageIndex == 0) return;
    final from = currentStage;
    _stageIndex--;
    _stageStart = _now;
    _resetVoiceStageState(_now);
    onStageChanged?.call(from, currentStage, LiveSholatSource.manual);
    notifyListeners();
  }

  /// Manually move the rakaat counter (+1 / -1). Counts as a doubt for Sahwi.
  void adjustRakaat(int delta) {
    if (!_started || _finished || delta == 0) return;
    final target = (currentRakaat + delta).clamp(1, plan.totalRakaat);
    if (target == currentRakaat) return;
    _rakaatCorrections++;
    _jumpTo(plan.firstStageIndexOfRakaat(target), LiveSholatSource.manual,
        record: false);
    onAlert?.call(LiveSholatAlert.rakaatCorrected);
  }

  /// End the prayer early (or after salam) and build the report.
  LiveSholatReport buildReport() {
    final totals = <SholatPosture, double>{};
    final counts = <SholatPosture, int>{};
    final shortOnes = <LiveStageRecord>[];
    for (final r in _records) {
      final p = r.stage.posture;
      totals[p] = (totals[p] ?? 0) + r.seconds;
      counts[p] = (counts[p] ?? 0) + 1;
      final threshold = tumaninahThresholds[p];
      if (threshold != null &&
          r.seconds < threshold &&
          r.exitedBy != LiveSholatSource.manual) {
        shortOnes.add(r);
      }
    }
    final averages = <SholatPosture, double>{
      for (final e in totals.entries) e.key: e.value / (counts[e.key] ?? 1),
    };

    int completed = 0;
    for (final r in _records) {
      if (r.stage.posture == SholatPosture.sujud2) {
        completed = r.stage.rakaat > completed ? r.stage.rakaat : completed;
      }
    }

    return LiveSholatReport(
      slot: plan.slot,
      totalRakaat: plan.totalRakaat,
      completedRakaat: completed,
      totalSeconds: totalElapsed,
      finishedWithSalam: _finished,
      averageSeconds: averages,
      shortTumaninah: shortOnes,
      unexpectedSujudCount: _unexpectedSujud,
      sujudBeforeSalamCount: _sujudBeforeSalam,
      rakaatCorrections: _rakaatCorrections,
      proximityTransitions: _proximityTransitions,
      voiceTransitions: _voiceTransitions,
      keywordTransitions: _keywordTransitions,
      lightTransitions: _lightTransitions,
    );
  }

  // ---------------------------------------------------------------------------

  void _evaluate() {
    final stage = currentStage;
    final el = elapsedInStage;
    if (el < stage.minSeconds) return;
    final expected =
        stage.expectedSeconds * tempo * (stage.rakaat >= 2 ? _learnedPaceScale : 1.0);
    final silence = _speaking ? 0.0 : _now - _silenceSince;
    final speech = _speechInStage + (_speaking ? _now - _speechStartedAt : 0.0);
    final voiceOn = useVoice;

    switch (stage.posture) {
      case SholatPosture.takbir:
        if (voiceOn && speech >= 0.3 && silence >= 0.6) {
          _advance(LiveSholatSource.voice);
        } else if (el >= expected) {
          _advance(LiveSholatSource.timer);
        }
        return;

      case SholatPosture.qiyamRead:
      case SholatPosture.qunut:
        if (voiceOn && speech >= 8.0 && silence >= 3.0) {
          _advance(LiveSholatSource.voice);
        } else if (voiceOn && speech >= 2.0) {
          // Audible reader: wait for the reading to finish, with a generous cap.
          if (el >= expected * 2.5) _advance(LiveSholatSource.timer);
        } else if (el >= expected) {
          _advance(LiveSholatSource.timer);
        }
        return;

      case SholatPosture.ruku:
        // "Sami'allahu liman hamidah" said aloud when rising.
        if (voiceOn && _onsetAfterSilenceInStage) {
          _advance(LiveSholatSource.voice);
        } else if (el >= expected) {
          _advance(LiveSholatSource.timer);
        }
        return;

      case SholatPosture.itidal:
      case SholatPosture.sujud1:
      case SholatPosture.dudukAntaraDuaSujud:
      case SholatPosture.sujud2:
        if (sujudSensorActive) {
          // Anchored by the sensor; timer only as safety net.
          if (el >= expected * 4.0) _advance(LiveSholatSource.timer);
        } else if (el >= expected) {
          _advance(LiveSholatSource.timer);
        }
        return;

      case SholatPosture.tasyahudAwal:
      case SholatPosture.tasyahudAkhir:
        if (voiceOn && speech >= 6.0 && silence >= 3.0) {
          _advance(LiveSholatSource.voice);
        } else if (voiceOn && speech >= 2.0) {
          if (el >= expected * 2.0) _advance(LiveSholatSource.timer);
        } else if (el >= expected) {
          _advance(LiveSholatSource.timer);
        }
        return;

      case SholatPosture.salam:
        if (voiceOn && speech >= 1.0 && silence >= 1.2) {
          _advance(LiveSholatSource.voice);
        } else if (el >= expected) {
          _advance(LiveSholatSource.timer);
        }
        return;

      case SholatPosture.sujudTilawah:
      case SholatPosture.dzikir:
        if (el >= expected) _advance(LiveSholatSource.timer);
        return;
    }
  }

  int? _indexOfInRakaat(int rakaat, SholatPosture posture) {
    for (int i = _stageIndex; i < plan.stages.length; i++) {
      final s = plan.stages[i];
      if (s.rakaat == rakaat && s.posture == posture) return i;
      if (s.rakaat > rakaat) break;
    }
    return null;
  }

  void _recordCurrent(LiveSholatSource by) {
    _records.add(LiveStageRecord(
      stage: currentStage,
      seconds: (_now - _stageStart).clamp(0.0, 3600.0),
      exitedBy: by,
    ));
    if (by == LiveSholatSource.proximity) _proximityTransitions++;
    if (by == LiveSholatSource.voice) _voiceTransitions++;
    if (by == LiveSholatSource.keyword) _keywordTransitions++;
    if (by == LiveSholatSource.lightSensor) _lightTransitions++;
  }

  void _maybeLearnSirrPaceScale(LiveSholatStage completedStage) {
    if (completedStage.rakaat != 1 ||
        completedStage.posture != SholatPosture.sujud2 ||
        completedStage.isJahr) {
      return;
    }
    double actualR1 = 0.0;
    double plannedR1 = 0.0;
    for (final r in _records) {
      if (r.stage.rakaat == 1 && r.stage.posture != SholatPosture.takbir) {
        actualR1 += r.seconds;
        plannedR1 += r.stage.expectedSeconds * tempo;
      }
    }
    if (plannedR1 > 0 && actualR1 > 5.0) {
      _learnedPaceScale = (actualR1 / plannedR1).clamp(0.65, 1.5);
    }
  }

  void _advance(LiveSholatSource by) {
    final from = currentStage;
    _recordCurrent(by);
    _maybeLearnSirrPaceScale(from);
    if (_stageIndex + 1 >= plan.stages.length) {
      _finished = true;
      notifyListeners();
      onFinished?.call();
      return;
    }
    _stageIndex++;
    _stageStart = _now;
    if (currentStage.posture == SholatPosture.qiyamRead ||
        currentStage.rakaat != from.rakaat) {
      fatihahCompletedInRakaat = false;
    }
    _resetVoiceStageState(_now);
    _emitStage(from, by);
  }

  void _jumpTo(int target, LiveSholatSource by, {bool record = true}) {
    if (target == _stageIndex) return;
    final from = currentStage;
    if (record) _recordCurrent(by);
    _stageIndex = target.clamp(0, plan.stages.length - 1);
    _stageStart = _now;
    if (currentStage.posture == SholatPosture.qiyamRead ||
        currentStage.rakaat != from.rakaat) {
      fatihahCompletedInRakaat = false;
    }
    _resetVoiceStageState(_now);
    _emitStage(from, by);
  }

  void _emitStage(LiveSholatStage from, LiveSholatSource by) {
    final to = currentStage;
    onStageChanged?.call(from, to, by);
    if (to.posture == SholatPosture.tasyahudAkhir) {
      onAlert?.call(LiveSholatAlert.finalSittingReminder);
    } else if (to.posture == SholatPosture.tasyahudAwal) {
      onAlert?.call(LiveSholatAlert.firstSittingReminder);
    }
    notifyListeners();
  }

  void _resetVoiceStageState(double now) {
    _speechInStage = 0;
    _onsetAfterSilenceInStage = false;
    if (_speaking) {
      _speechStartedAt = now;
    } else {
      _silenceSince = now;
    }
  }
}
