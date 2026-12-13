import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:record/record.dart';
import 'package:share_plus/share_plus.dart';
import '../audio/maqam_tone_synthesizer.dart';
import '../audio/pitch_maqam_analyzer.dart';
import '../audio/quran_audio_service.dart';
import '../core/app_state.dart';
import 'qiroat_viral_engine.dart';

/// Full-screen "Qiro'at Viral Studio" hub combining all 6 high-impact Qiro'at features:
/// 1. AI Qori & Maqam DNA Match
/// 2. Auto-Reel 9:16 Tilawah Card Generator & PNG/Audio Share
/// 3. Simulator Juri MTQ AI (4 Official Fields) + Breath Stamina Challenge
/// 4. Qira'at Sab'ah / Asyrah Comparator (Hafs vs Warsh/Qalun/Syu'bah)
/// 5. Pelatih Makhraj Khusus Lidah Indonesia (8 Confused Pairs)
/// 6. Game Tebak Maqam 60 Detik & Duel Sambung Ayat 1v1 via WA
class QiroatViralStudioScreen extends StatefulWidget {
  final int initialTabIndex;

  const QiroatViralStudioScreen({
    super.key,
    this.initialTabIndex = 0,
  });

  static Future<void> show(
    BuildContext context, {
    int initialTabIndex = 0,
  }) {
    return Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => QiroatViralStudioScreen(
          initialTabIndex: initialTabIndex,
        ),
      ),
    );
  }

  @override
  State<QiroatViralStudioScreen> createState() =>
      _QiroatViralStudioScreenState();
}

class _QiroatViralStudioScreenState extends State<QiroatViralStudioScreen>
    with SingleTickerProviderStateMixin {
  static const Color _bgDeep = Color(0xFF070D14);
  static const Color _surface = Color(0xFF0F1926);
  static const Color _surfaceHigh = Color(0xFF162436);
  static const Color _border = Color(0xFF23354C);
  static const Color _gold = Color(0xFFF5C451);
  static const Color _emerald = Color(0xFF10B981);
  static const Color _cyan = Color(0xFF38BDF8);
  static const Color _textPrimary = Color(0xFFF8FAFC);
  static const Color _textMuted = Color(0xFF94A3B8);

  late final TabController _tabCtrl;
  final GlobalKey _reelCardKey = GlobalKey();
  final GlobalKey _mtqCardKey = GlobalKey();

  // Shared live 16kHz mic capture for DNA Qori, MTQ Judge, Breath Meter & Makhraj
  AudioRecorder? _recorder;
  StreamSubscription<Uint8List>? _micSub;
  Uint8List _pcmCarry = Uint8List(0);
  bool _micActive = false;
  bool _micBusy = false;
  int _recSeconds = 0;
  Timer? _recTimer;
  double _liveDb = -60.0;
  double _liveBreathSec = 0.0;
  double _sessionMaxBreathSec = 0.0;
  double _bestBreathSec = 0.0;
  int _voicedFramesInBreath = 0;
  int _silentFramesInBreath = 0;

  // Tab 1: DNA Qori & Auto-Reel 9:16
  QoriDnaResult? _dnaResult;
  int _reelThemeIdx = 0;
  int _reelAyahIdx = 0;
  bool _exportingCard = false;

  // Tab 2: MTQ AI Judge
  TilawahMaqam _mtqTargetMaqam = TilawahMaqam.bayyati;
  MtqJudgeReport? _mtqReport;

  // Tab 3: Qira'at Sab'ah
  int _selectedQiraatIdx = 0;

  // Tab 4: Makhraj Trainer
  int _selectedMakhrajIdx = 0;
  Set<String> _masteredMakhraj = <String>{};
  int _makhrajClarityPct = 0;

  // Tab 5: Tebak Maqam 60s Game & Duel Sambung Ayat
  bool _quizActive = false;
  int _quizSecondsLeft = 60;
  int _quizScore = 0;
  int _quizStreak = 0;
  int _quizBestScore = 0;
  Timer? _quizTimer;
  MaqamReferenceClip? _quizCurrentClip;
  List<TilawahMaqam> _quizOptions = const [];
  String? _quizFeedback;
  bool? _quizLastCorrect;

  String _duelCategory = 'Semua';
  int _duelPromptIdx = 0;
  bool _duelRevealed = false;

  static const List<({String surah, String arabic, String translationId})>
      _reelVerses = [
    (
      surah: 'Ad-Dukhan : 16',
      arabic: 'يَوْمَ نَبْطِشُ ٱلْبَطْشَةَ ٱلْكُبْرَىٰٓ إِنَّا مُنتَقِمُونَ',
      translationId:
          'Pada hari Kami menghantam mereka dengan hantaman yang keras; sesungguhnya Kami pemberi balasan.',
    ),
    (
      surah: 'Al-Fatihah : 1–2',
      arabic: 'بِسْمِ ٱللَّهِ ٱلرَّحْمَٰنِ ٱلرَّحِيمِ ۝ ٱلْحَمْدُ لِلَّهِ رَبِّ ٱلْعَٰلَمِينَ',
      translationId:
          'Dengan menyebut nama Allah Yang Maha Pengasih lagi Maha Penyayang. Segala puji bagi Allah Tuhan semesta alam.',
    ),
    (
      surah: 'Ar-Rahman : 1–4',
      arabic: 'ٱلرَّحْمَٰنُ ۝ عَلَّمَ ٱلْقُرْءَانَ ۝ خَلَقَ ٱلْإِنسَٰنَ ۝ عَلَّمَهُ ٱلْبَيَانَ',
      translationId:
          'Allah Yang Maha Pengasih, yang telah mengajarkan Al-Qur\'an, menciptakan manusia, mengajarnya pandai berbicara.',
    ),
    (
      surah: 'Al-Insyirah : 5–6',
      arabic: 'فَإِنَّ مَعَ ٱلْعُسْرِ يُسْرًا ۝ إِنَّ مَعَ ٱلْعُسْرِ يُسْرًا',
      translationId:
          'Maka sesungguhnya bersama kesulitan ada kemudahan. Sesungguhnya bersama kesulitan ada kemudahan.',
    ),
  ];

  @override
  void initState() {
    super.initState();
    _tabCtrl = TabController(
      length: 5,
      vsync: this,
      initialIndex: widget.initialTabIndex.clamp(0, 4),
    );
    _dnaResult = QiroatViralEngine.analyzeQoriDna(
      samples: PitchMaqamAnalyzer.instance.samples,
      fallbackMaqam: TilawahMaqam.nahawand,
    );
    _mtqReport = QiroatViralEngine.evaluateMtqSession(
      samples: PitchMaqamAnalyzer.instance.samples,
      targetMaqam: _mtqTargetMaqam,
    );
    unawaited(_loadSavedRecords());
  }

  Future<void> _loadSavedRecords() async {
    final bestBreath = await QiroatViralEngine.loadBestBreathSec();
    final bestQuiz = await QiroatViralEngine.loadBestMaqamQuizScore();
    final mastered = await QiroatViralEngine.loadMasteredMakhrajIds();
    if (!mounted) return;
    setState(() {
      _bestBreathSec = bestBreath;
      _quizBestScore = bestQuiz;
      _masteredMakhraj = mastered;
    });
  }

  @override
  void dispose() {
    _quizTimer?.cancel();
    _recTimer?.cancel();
    unawaited(_stopMic(analyzeOnStop: false));
    unawaited(MaqamToneSynthesizer.instance.stop());
    _tabCtrl.dispose();
    super.dispose();
  }

  bool get _isId => AppState.instance.isIndonesian;

  // ═══════════════════════════════════════════════════════════════════════════
  // LIVE 16kHz MIC ENGINE (DNA QORI + MTQ JUDGE + BREATH + MAKHRAJ)
  // ═══════════════════════════════════════════════════════════════════════════

  Future<void> _toggleMic() async {
    if (_micBusy) return;
    if (_micActive) {
      await _stopMic(analyzeOnStop: true);
    } else {
      await _startMic();
    }
  }

  Future<void> _startMic() async {
    _micBusy = true;
    await QuranAudioService.instance.stop();
    await MaqamToneSynthesizer.instance.stop();
    PitchMaqamAnalyzer.instance.reset();
    try {
      final rec = AudioRecorder();
      if (!await rec.hasPermission()) {
        await rec.dispose();
        _showToast(_isId ? 'Izin mikrofon belum diberikan.' : 'Mic permission denied.');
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
      _pcmCarry = Uint8List(0);
      _micActive = true;
      _recSeconds = 0;
      _liveBreathSec = 0.0;
      _sessionMaxBreathSec = 0.0;
      _voicedFramesInBreath = 0;
      _silentFramesInBreath = 0;
      _makhrajClarityPct = 0;

      _recTimer?.cancel();
      _recTimer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (!mounted || !_micActive) return;
        setState(() => _recSeconds++);
      });

      _micSub = stream.listen(
        _ingestPcm,
        onError: (_) {
          if (mounted) setState(() => _micActive = false);
        },
        onDone: () {
          if (mounted) setState(() => _micActive = false);
        },
      );
      if (mounted) setState(() {});
    } catch (e) {
      _showToast('Mic error: $e');
    } finally {
      _micBusy = false;
    }
  }

  void _ingestPcm(Uint8List incoming) {
    if (!_micActive || incoming.isEmpty) return;
    final Uint8List raw = incoming.offsetInBytes % 2 != 0
        ? Uint8List.fromList(incoming)
        : incoming;
    final Uint8List combined = _pcmCarry.isEmpty
        ? raw
        : (Uint8List(_pcmCarry.length + raw.length)
          ..setAll(0, _pcmCarry)
          ..setAll(_pcmCarry.length, raw));

    const int sliceSamples = 512;
    const int sliceBytes = sliceSamples * 2;
    int offset = 0;
    while (combined.length - offset >= sliceBytes) {
      final slice = Uint8List.view(
        combined.buffer,
        combined.offsetInBytes + offset,
        sliceBytes,
      );
      offset += sliceBytes;
      final aligned =
          slice.offsetInBytes % 2 != 0 ? Uint8List.fromList(slice) : slice;
      final int16 = Int16List.view(
        aligned.buffer,
        aligned.offsetInBytes,
        sliceSamples,
      );
      final floats = Float32List(sliceSamples);
      double sumSq = 0.0;
      for (int i = 0; i < sliceSamples; i++) {
        final v = int16[i] / 32768.0;
        floats[i] = v;
        sumSq += v * v;
      }
      final double rms = math.sqrt(sumSq / sliceSamples);
      final double db = rms > 1e-6 ? 20.0 * math.log(rms) / math.ln10 : -60.0;
      PitchMaqamAnalyzer.instance.onAudioChunk(floats);

      final bool voiced = db > -38.0;
      if (voiced) {
        _voicedFramesInBreath += 1 + _silentFramesInBreath;
        _silentFramesInBreath = 0;
        final double sec = _voicedFramesInBreath * 0.032;
        _liveBreathSec = sec;
        if (sec > _sessionMaxBreathSec) {
          _sessionMaxBreathSec = sec;
        }
        // Compute vocal clarity metric for Makhraj Trainer
        final int clarity = ((db + 42.0) * 2.8).round().clamp(35, 98);
        if (clarity > _makhrajClarityPct) {
          _makhrajClarityPct = clarity;
        }
      } else if (_voicedFramesInBreath > 0) {
        _silentFramesInBreath++;
        if (_silentFramesInBreath >= 14) {
          _voicedFramesInBreath = 0;
          _silentFramesInBreath = 0;
          _liveBreathSec = 0.0;
        }
      }
      _liveDb = db.clamp(-60.0, 0.0);
    }
    _pcmCarry = offset < combined.length
        ? Uint8List.fromList(
            Uint8List.view(combined.buffer, combined.offsetInBytes + offset),
          )
        : Uint8List(0);

    if (mounted) {
      setState(() {});
    }
  }

  Future<void> _stopMic({required bool analyzeOnStop}) async {
    _micActive = false;
    _recTimer?.cancel();
    _recTimer = null;
    try {
      await _micSub?.cancel();
    } catch (_) {}
    _micSub = null;
    final rec = _recorder;
    _recorder = null;
    if (rec != null) {
      try {
        await rec.stop();
      } catch (_) {}
      try {
        await rec.dispose();
      } catch (_) {}
    }
    _pcmCarry = Uint8List(0);
    _liveDb = -60.0;

    if (analyzeOnStop) {
      final samples = PitchMaqamAnalyzer.instance.samples;
      final dna = QiroatViralEngine.analyzeQoriDna(
        samples: samples,
        fallbackMaqam: _mtqTargetMaqam,
      );
      final mtq = QiroatViralEngine.evaluateMtqSession(
        samples: samples,
        targetMaqam: _mtqTargetMaqam,
      );
      final double bestSec = math.max(
        _sessionMaxBreathSec,
        math.max(dna.breathMaxSec, mtq.maxBreathSec),
      );
      final savedBest = await QiroatViralEngine.saveBestBreathIfHigher(bestSec);

      // If user is on Makhraj tab and achieved high vocal clarity, mark pair mastered
      if (_tabCtrl.index == 3 && _makhrajClarityPct >= 75) {
        final pair = QiroatViralEngine.makhrajPairs[_selectedMakhrajIdx];
        await QiroatViralEngine.markMakhrajMastered(pair.id);
        _masteredMakhraj = {..._masteredMakhraj, pair.id};
      }

      if (mounted) {
        setState(() {
          _dnaResult = dna;
          _mtqReport = mtq;
          _bestBreathSec = savedBest;
        });
      }
    } else if (mounted) {
      setState(() {});
    }
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // SHARE / EXPORT 9:16 PNG CARD & AUDIO
  // ═══════════════════════════════════════════════════════════════════════════

  Future<void> _shareBoundaryCard({
    required GlobalKey key,
    required String fileName,
    required String caption,
  }) async {
    if (_exportingCard) return;
    setState(() => _exportingCard = true);
    try {
      final ctx = key.currentContext;
      if (ctx == null) {
        await SharePlus.instance.share(ShareParams(text: caption));
        return;
      }
      final boundary = ctx.findRenderObject() as RenderRepaintBoundary?;
      if (boundary == null) {
        await SharePlus.instance.share(ShareParams(text: caption));
        return;
      }
      final ui.Image img = await boundary.toImage(pixelRatio: 2.5);
      final ByteData? byteData =
          await img.toByteData(format: ui.ImageByteFormat.png);
      if (byteData == null) {
        await SharePlus.instance.share(ShareParams(text: caption));
        return;
      }
      final bytes = byteData.buffer.asUint8List();
      await SharePlus.instance.share(
        ShareParams(
          files: [
            XFile.fromData(bytes, mimeType: 'image/png', name: fileName),
          ],
          text: caption,
        ),
      );
    } catch (_) {
      await SharePlus.instance.share(ShareParams(text: caption));
    } finally {
      if (mounted) setState(() => _exportingCard = false);
    }
  }

  Future<void> _shareRecordedWav() async {
    final pcm16 = PitchMaqamAnalyzer.instance.exportRecordedPcm16();
    if (pcm16 == null || pcm16.isEmpty) {
      _showToast(_isId
          ? 'Rekam suara tilawah Anda dulu minimal 3 detik.'
          : 'Record at least 3 seconds of recitation first.');
      return;
    }
    final wav = MaqamToneSynthesizer.encodeWavMono16(pcm16, sampleRate: 16000);
    await SharePlus.instance.share(
      ShareParams(
        files: [
          XFile.fromData(
            wav,
            mimeType: 'audio/wav',
            name: 'miqro_tilawah_dna.wav',
          ),
        ],
        text: 'Rekaman Tilawah saya di Mi-Qro • https://mi-qro.vercel.app',
      ),
    );
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // TAB 5: TEBAK MAQAM 60-SECOND GAME
  // ═══════════════════════════════════════════════════════════════════════════

  void _startMaqamQuiz() {
    _quizTimer?.cancel();
    setState(() {
      _quizActive = true;
      _quizSecondsLeft = 60;
      _quizScore = 0;
      _quizStreak = 0;
      _quizFeedback = null;
      _quizLastCorrect = null;
    });
    _nextQuizQuestion();
    _quizTimer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) {
        t.cancel();
        return;
      }
      if (_quizSecondsLeft <= 1) {
        t.cancel();
        unawaited(_finishMaqamQuiz());
      } else {
        setState(() => _quizSecondsLeft--);
      }
    });
  }

  Future<void> _finishMaqamQuiz() async {
    await MaqamToneSynthesizer.instance.stop();
    final best = await QiroatViralEngine.saveBestMaqamQuizIfHigher(_quizScore);
    if (!mounted) return;
    setState(() {
      _quizActive = false;
      _quizSecondsLeft = 0;
      _quizBestScore = best;
    });
  }

  void _nextQuizQuestion() {
    final clips = PitchMaqamAnalyzer.libraryCatalog.values
        .expand((e) => e.offlineClips)
        .toList();
    if (clips.isEmpty) return;
    final rng = math.Random();
    final picked = clips[rng.nextInt(clips.length)];
    final allMaqams = List<TilawahMaqam>.from(TilawahMaqam.values)..shuffle(rng);
    final opts = <TilawahMaqam>[picked.maqam];
    for (final m in allMaqams) {
      if (opts.length >= 4) break;
      if (!opts.contains(m)) opts.add(m);
    }
    opts.shuffle(rng);
    setState(() {
      _quizCurrentClip = picked;
      _quizOptions = opts;
    });
    unawaited(
      MaqamToneSynthesizer.instance.playAsset(
        picked.assetPath,
        clipId: picked.id,
        volume: 0.95,
      ),
    );
  }

  void _answerQuiz(TilawahMaqam chosen) {
    if (!_quizActive || _quizCurrentClip == null) return;
    HapticFeedback.selectionClick();
    final correct = chosen == _quizCurrentClip!.maqam;
    setState(() {
      _quizLastCorrect = correct;
      if (correct) {
        _quizStreak++;
        _quizScore += 10 + (_quizStreak >= 3 ? 5 : 0);
        _quizFeedback =
            'Benar! ${PitchMaqamAnalyzer.maqamName(chosen)} (+${_quizStreak >= 3 ? 15 : 10})';
      } else {
        _quizStreak = 0;
        _quizFeedback =
            'Kurang tepat — tadi adalah Maqam ${PitchMaqamAnalyzer.maqamName(_quizCurrentClip!.maqam)}';
      }
    });
    Future.delayed(const Duration(milliseconds: 550), () {
      if (mounted && _quizActive) _nextQuizQuestion();
    });
  }

  void _showToast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        backgroundColor: _surfaceHigh,
        content: Text(
          msg,
          style: const TextStyle(fontFamily: 'cairo', color: _textPrimary),
        ),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // BUILD UI
  // ═══════════════════════════════════════════════════════════════════════════

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _bgDeep,
      appBar: AppBar(
        backgroundColor: _surface,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new_rounded,
              color: _textPrimary, size: 18),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(9),
              child: Image.asset(
                'assets/icon/app_icon.png',
                width: 28,
                height: 28,
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => Container(
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [Color(0xFF10B981), Color(0xFFF5C451)],
                    ),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(Icons.auto_awesome_rounded,
                      color: _bgDeep, size: 16),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _isId ? "Qiro'at Studio" : "Qira'at Studio",
                    style: const TextStyle(
                      fontFamily: 'cairo',
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                      color: _textPrimary,
                    ),
                  ),
                  Text(
                    _isId
                        ? "DNA Qori • Kartu 9:16 • Juri Tilawah • Qira'at Sab'ah"
                        : "Qari DNA • 9:16 Card • Recitation Judge • 7 Qira'at",
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontFamily: 'cairo',
                      fontSize: 10.5,
                      color: _textMuted,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        bottom: TabBar(
          controller: _tabCtrl,
          isScrollable: true,
          tabAlignment: TabAlignment.start,
          indicatorColor: _gold,
          labelColor: _gold,
          unselectedLabelColor: _textMuted,
          labelStyle: const TextStyle(
            fontFamily: 'cairo',
            fontSize: 12,
            fontWeight: FontWeight.w800,
          ),
          tabs: [
            Tab(text: _isId ? '✨ DNA Qori & Kartu' : '✨ Qari DNA & Card'),
            Tab(text: _isId ? '🏆 Juri Tilawah & Nafas' : '🏆 Judge & Breath'),
            Tab(text: _isId ? "📖 Qira'at Sab'ah" : "📖 7 Qira'at"),
            Tab(text: _isId ? '🗣️ Makhraj ID' : '🗣️ Makhraj'),
            Tab(text: _isId ? '🎮 Tebak Maqam & Duel' : '🎮 Maqam Quiz'),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabCtrl,
        children: [
          _buildDnaAndReelTab(),
          _buildMtqJudgeTab(),
          _buildQiraatSabahTab(),
          _buildMakhrajTrainerTab(),
          _buildMaqamQuizAndDuelTab(),
        ],
      ),
    );
  }

  // ───────────────────────────────────────────────────────────────────────────
  // TAB 1: AI QORI DNA MATCH + AUTO-REEL 9:16 GENERATOR
  // ───────────────────────────────────────────────────────────────────────────

  Widget _buildDnaAndReelTab() {
    final dna = _dnaResult!;
    final verse = _reelVerses[_reelAyahIdx % _reelVerses.length];
    final List<List<Color>> themes = [
      const [Color(0xFF062C2B), Color(0xFF0A1624), Color(0xFF0D2818)],
      const [Color(0xFF1F1606), Color(0xFF0D1117), Color(0xFF2B1D07)],
      const [Color(0xFF140D2B), Color(0xFF0A1326), Color(0xFF092236)],
    ];
    final grad = themes[_reelThemeIdx % themes.length];
    final qoriAccent = Color(dna.matchedQori.accentHex);

    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        // Live Mic Control Card
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: _surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: _micActive ? _emerald : _border,
              width: _micActive ? 1.5 : 1.0,
            ),
          ),
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _isId
                              ? 'Cek Suara & Irama Kamu Mirip Qori Siapa!'
                              : 'Discover Your Qari Voice & Maqam DNA!',
                          style: const TextStyle(
                            fontFamily: 'cairo',
                            fontSize: 13.5,
                            fontWeight: FontWeight.w800,
                            color: _textPrimary,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          _micActive
                              ? (_isId
                                  ? 'Merekam $_recSeconds dtk · Nafas aktif: ${_liveBreathSec.toStringAsFixed(1)}d'
                                  : 'Recording ${_recSeconds}s · Breath: ${_liveBreathSec.toStringAsFixed(1)}s')
                              : (_isId
                                  ? 'Rekam 10–20 detik bacaan Al-Qur\'an untuk analisis DNA Qori & Kartu 9:16.'
                                  : 'Recite 10–20s to compute Qari DNA & 9:16 Share Card.'),
                          style: const TextStyle(
                            fontFamily: 'cairo',
                            fontSize: 11.5,
                            color: _textMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  FilledButton.icon(
                    onPressed: _toggleMic,
                    style: FilledButton.styleFrom(
                      backgroundColor:
                          _micActive ? const Color(0xFFEF4444) : _emerald,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 10),
                    ),
                    icon: Icon(
                      _micActive ? Icons.stop_rounded : Icons.mic_rounded,
                      size: 18,
                    ),
                    label: Text(
                      _micActive
                          ? (_isId ? 'Analisis' : 'Analyze')
                          : (_isId ? 'Rekam' : 'Record'),
                      style: const TextStyle(
                        fontFamily: 'cairo',
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],
              ),
              if (_micActive) ...[
                const SizedBox(height: 10),
                ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: LinearProgressIndicator(
                    value: ((_liveDb + 60.0) / 60.0).clamp(0.05, 1.0),
                    minHeight: 7,
                    backgroundColor: _bgDeep,
                    valueColor: const AlwaysStoppedAnimation<Color>(_emerald),
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 14),

        // Theme & Verse Selectors for 9:16 Auto-Reel
        Row(
          children: [
            Expanded(
              child: Wrap(
                spacing: 6,
                children: List.generate(3, (i) {
                  final labels = ['Emerald', 'Royal Gold', 'Midnight'];
                  final sel = _reelThemeIdx == i;
                  return ChoiceChip(
                    label: Text(labels[i]),
                    selected: sel,
                    selectedColor: _gold.withValues(alpha: 0.25),
                    backgroundColor: _surface,
                    labelStyle: TextStyle(
                      fontFamily: 'cairo',
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: sel ? _gold : _textMuted,
                    ),
                    onSelected: (_) => setState(() => _reelThemeIdx = i),
                  );
                }),
              ),
            ),
            TextButton.icon(
              onPressed: () => setState(
                () => _reelAyahIdx = (_reelAyahIdx + 1) % _reelVerses.length,
              ),
              icon: const Icon(Icons.swap_horiz_rounded,
                  size: 16, color: _cyan),
              label: Text(
                _isId ? 'Ganti Ayat' : 'Next Verse',
                style: const TextStyle(
                  fontFamily: 'cairo',
                  fontSize: 11.5,
                  color: _cyan,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),

        // 9:16 Shareable Viral DNA + Auto-Reel Card
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 340),
            child: RepaintBoundary(
              key: _reelCardKey,
              child: Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: grad,
                  ),
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(
                    color: _gold.withValues(alpha: 0.55),
                    width: 1.4,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: qoriAccent.withValues(alpha: 0.22),
                      blurRadius: 24,
                      offset: const Offset(0, 10),
                    ),
                  ],
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Flexible(
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 4),
                            decoration: BoxDecoration(
                              color: _gold.withValues(alpha: 0.16),
                              borderRadius: BorderRadius.circular(20),
                              border: Border.all(
                                color: _gold.withValues(alpha: 0.55),
                              ),
                            ),
                            child: const Text(
                              'MI-QRO • AI QORI DNA',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontFamily: 'cairo',
                                fontSize: 10,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 0.5,
                                color: _gold,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            verse.surah,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontFamily: 'cairo',
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: _textMuted,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    // Big % Match Banner
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.34),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color: qoriAccent.withValues(alpha: 0.45),
                        ),
                      ),
                      child: Column(
                        children: [
                          Text(
                            '${dna.matchPercent}% MIRIP',
                            style: TextStyle(
                              fontFamily: 'cairo',
                              fontSize: 26,
                              fontWeight: FontWeight.w900,
                              color: qoriAccent,
                              height: 1.1,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            dna.matchedQori.name,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontFamily: 'cairo',
                              fontSize: 15,
                              fontWeight: FontWeight.w800,
                              color: _textPrimary,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${dna.matchedQori.origin} • ${dna.matchedQori.signatureStyleId}',
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontFamily: 'cairo',
                              fontSize: 11,
                              color: _textMuted,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                    // Calligraphy Ayah Showcase (Auto-Reel 9:16)
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 14),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.05),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Column(
                        children: [
                          Directionality(
                            textDirection: TextDirection.rtl,
                            child: Text(
                              verse.arabic,
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                fontFamily: 'HafsSmart',
                                fontFamilyFallback: ['cairo', 'sans-serif'],
                                fontSize: 22,
                                height: 1.65,
                                color: _textPrimary,
                              ),
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            verse.translationId,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontFamily: 'cairo',
                              fontSize: 11,
                              color: _textMuted,
                              height: 1.35,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                    // 4 DNA Micro-Metrics
                    Row(
                      children: [
                        _dnaStatChip(
                          'Maqam',
                          PitchMaqamAnalyzer.maqamName(dna.dominantMaqam),
                          _gold,
                        ),
                        const SizedBox(width: 6),
                        _dnaStatChip(
                          'Tajwid',
                          '${dna.tajwidScore10}/10',
                          _emerald,
                        ),
                        const SizedBox(width: 6),
                        _dnaStatChip(
                          'Nagham',
                          '${dna.naghamScore10}/10',
                          _cyan,
                        ),
                        const SizedBox(width: 6),
                        _dnaStatChip(
                          'Nafas',
                          '${dna.breathMaxSec}d',
                          const Color(0xFFF472B6),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Text(
                      'Runner-up: ${dna.runnerUpQori.name} (${dna.runnerUpPercent}%) • ${dna.predikat}',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontFamily: 'cairo',
                        fontSize: 10.5,
                        color: _textMuted,
                      ),
                    ),
                    const SizedBox(height: 6),
                    const Text(
                      'mi-qro.vercel.app • AI Quran & Maqam Studio',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontFamily: 'cairo',
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                        color: _gold,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 14),

        // Share Actions
        Row(
          children: [
            Expanded(
              child: FilledButton.icon(
                onPressed: _exportingCard
                    ? null
                    : () => _shareBoundaryCard(
                          key: _reelCardKey,
                          fileName: 'miqro_qori_dna_9x16.png',
                          caption:
                              '✨ Hasil Tes DNA Qori saya di Mi-Qro: ${dna.matchPercent}% mirip ${dna.matchedQori.name} (Maqam ${PitchMaqamAnalyzer.maqamName(dna.dominantMaqam)}, Tajwid ${dna.tajwidScore10}/10, Nafas ${dna.breathMaxSec} detik)! Cek suaramu di https://mi-qro.vercel.app',
                        ),
                style: FilledButton.styleFrom(
                  backgroundColor: _gold,
                  foregroundColor: _bgDeep,
                  padding: const EdgeInsets.symmetric(vertical: 12),
                ),
                icon: _exportingCard
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                            strokeWidth: 2, color: _bgDeep),
                      )
                    : const Icon(Icons.share_rounded, size: 18),
                label: Text(
                  _isId ? 'Share Kartu 9:16' : 'Share 9:16 Card',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontFamily: 'cairo',
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            OutlinedButton.icon(
              onPressed: _shareRecordedWav,
              style: OutlinedButton.styleFrom(
                foregroundColor: _cyan,
                side: const BorderSide(color: _cyan),
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
              ),
              icon: const Icon(Icons.audiotrack_rounded, size: 18),
              label: const Text(
                'WAV',
                style: TextStyle(
                  fontFamily: 'cairo',
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _dnaStatChip(String label, String value, Color accent) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 4),
        decoration: BoxDecoration(
          color: accent.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: accent.withValues(alpha: 0.35)),
        ),
        child: Column(
          children: [
            Text(
              label,
              style: const TextStyle(
                fontFamily: 'cairo',
                fontSize: 9.5,
                color: _textMuted,
              ),
            ),
            Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontFamily: 'cairo',
                fontSize: 11.5,
                fontWeight: FontWeight.w800,
                color: accent,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ───────────────────────────────────────────────────────────────────────────
  // TAB 2: SIMULATOR JURI MTQ AI (4 BIDANG) & NAFAS PANJANG CHALLENGE
  // ───────────────────────────────────────────────────────────────────────────

  Widget _buildMtqJudgeTab() {
    final report = _mtqReport!;
    final double liveBreathDisplay =
        _micActive ? _liveBreathSec : report.maxBreathSec;
    final double breathProgress = (liveBreathDisplay / 25.0).clamp(0.0, 1.0);

    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        // Target Maqam selector + Record Button
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: _surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: _border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<TilawahMaqam>(
                      initialValue: _mtqTargetMaqam,
                      isExpanded: true,
                      dropdownColor: _surfaceHigh,
                      style: const TextStyle(
                        fontFamily: 'cairo',
                        fontSize: 13,
                        color: _textPrimary,
                      ),
                      decoration: InputDecoration(
                        labelText:
                            _isId ? 'Maqam Tilawah' : 'Target Maqam',
                        labelStyle: const TextStyle(color: _textMuted),
                        contentPadding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 8),
                        enabledBorder: OutlineInputBorder(
                          borderSide: const BorderSide(color: _border),
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                      items: TilawahMaqam.values
                          .map((m) => DropdownMenuItem(
                                value: m,
                                child: Text(PitchMaqamAnalyzer.maqamName(m)),
                              ))
                          .toList(),
                      onChanged: (v) {
                        if (v != null) {
                          setState(() {
                            _mtqTargetMaqam = v;
                            _mtqReport = QiroatViralEngine.evaluateMtqSession(
                              samples: PitchMaqamAnalyzer.instance.samples,
                              targetMaqam: v,
                            );
                          });
                        }
                      },
                    ),
                  ),
                  const SizedBox(width: 10),
                  FilledButton.icon(
                    onPressed: _toggleMic,
                    style: FilledButton.styleFrom(
                      backgroundColor:
                          _micActive ? const Color(0xFFEF4444) : _gold,
                      foregroundColor: _micActive ? Colors.white : _bgDeep,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 14),
                    ),
                    icon: Icon(
                      _micActive ? Icons.stop_rounded : Icons.mic_rounded,
                      size: 18,
                    ),
                    label: Text(
                      _micActive ? 'Nilai!' : 'Mulai Uji',
                      style: const TextStyle(
                        fontFamily: 'cairo',
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              // Live Breath Stamina Challenge Gauge
              Row(
                children: [
                  SizedBox(
                    width: 82,
                    height: 82,
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        CircularProgressIndicator(
                          value: breathProgress,
                          strokeWidth: 7,
                          backgroundColor: _bgDeep,
                          valueColor: AlwaysStoppedAnimation<Color>(
                            liveBreathDisplay >= 15
                                ? _gold
                                : (_micActive ? _emerald : _cyan),
                          ),
                        ),
                        Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              '${liveBreathDisplay.toStringAsFixed(1)}d',
                              style: const TextStyle(
                                fontFamily: 'cairo',
                                fontSize: 16,
                                fontWeight: FontWeight.w900,
                                color: _textPrimary,
                              ),
                            ),
                            const Text(
                              'NAFAS',
                              style: TextStyle(
                                fontFamily: 'cairo',
                                fontSize: 9,
                                color: _textMuted,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _isId
                              ? '🔥 Tantangan Nafas Panjang Tilawah'
                              : '🔥 Breath Stamina Challenge',
                          style: const TextStyle(
                            fontFamily: 'cairo',
                            fontSize: 13,
                            fontWeight: FontWeight.w800,
                            color: _gold,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          _isId
                              ? 'Rekor Terbaik Kamu: ${_bestBreathSec.toStringAsFixed(1)} detik (Target Qori: 20+ detik)'
                              : 'Personal Best: ${_bestBreathSec.toStringAsFixed(1)}s (Qari Goal: 20s+)',
                          style: const TextStyle(
                            fontFamily: 'cairo',
                            fontSize: 11.5,
                            color: _textPrimary,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Wrap(
                          spacing: 5,
                          runSpacing: 4,
                          children: report.detectedLevels.map((lvl) {
                            return Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 8, vertical: 2),
                              decoration: BoxDecoration(
                                color: _emerald.withValues(alpha: 0.16),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                    color: _emerald.withValues(alpha: 0.45)),
                              ),
                              child: Text(
                                lvl,
                                style: const TextStyle(
                                  fontFamily: 'cairo',
                                  fontSize: 10,
                                  fontWeight: FontWeight.w700,
                                  color: _emerald,
                                ),
                              ),
                            );
                          }).toList(),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),

        // Shareable 4-Field MTQ Official Scoreboard Card
        RepaintBoundary(
          key: _mtqCardKey,
          child: Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xFF101C2C), Color(0xFF0A121D)],
              ),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: _gold.withValues(alpha: 0.5)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'DEWAN HAKIM AI • EVALUASI TILAWAH',
                            style: TextStyle(
                              fontFamily: 'cairo',
                              fontSize: 10.5,
                              fontWeight: FontWeight.w800,
                              color: _gold,
                              letterSpacing: 0.6,
                            ),
                          ),
                          Text(
                            report.predikat,
                            style: const TextStyle(
                              fontFamily: 'cairo',
                              fontSize: 17,
                              fontWeight: FontWeight.w900,
                              color: _textPrimary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 8),
                      decoration: BoxDecoration(
                        color: _gold.withValues(alpha: 0.18),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: _gold),
                      ),
                      child: Text(
                        '${report.totalScore100}',
                        style: const TextStyle(
                          fontFamily: 'cairo',
                          fontSize: 22,
                          fontWeight: FontWeight.w900,
                          color: _gold,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                _mtqBarRow('1. Bidang Tajwid', report.tajwidScore30, 30.0,
                    _emerald),
                _mtqBarRow('2. Fashahah & Waqf/Ibtida\'',
                    report.fashahahScore25, 25.0, _cyan),
                _mtqBarRow(
                    '3. Lagu / Nagham (${PitchMaqamAnalyzer.maqamName(report.detectedMaqam)})',
                    report.naghamScore25,
                    25.0,
                    _gold),
                _mtqBarRow('4. Suara & Nafas (${report.maxBreathSec}d)',
                    report.suaraNafasScore20, 20.0, const Color(0xFFF472B6)),
                const SizedBox(height: 10),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.04),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    _isId ? report.feedbackId : report.feedbackEn,
                    style: const TextStyle(
                      fontFamily: 'cairo',
                      fontSize: 11.5,
                      color: _textPrimary,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        FilledButton.icon(
          onPressed: () => _shareBoundaryCard(
            key: _mtqCardKey,
            fileName: 'miqro_tilawah_score.png',
            caption:
                '🏆 Skor Evaluasi Tilawah AI saya di Mi-Qro: ${report.totalScore100}/100 (${report.predikat}) • Rekor Nafas: ${report.maxBreathSec} detik! Cek bacaanmu di https://mi-qro.vercel.app',
          ),
          style: FilledButton.styleFrom(
            backgroundColor: _emerald,
            foregroundColor: Colors.white,
            padding: const EdgeInsets.symmetric(vertical: 12),
          ),
          icon: const Icon(Icons.emoji_events_rounded, size: 18),
          label: Text(
            _isId
                ? 'Bagikan Sertifikat Tilawah & Rekor Nafas'
                : 'Share Recitation Scorecard',
            style: const TextStyle(
              fontFamily: 'cairo',
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
      ],
    );
  }

  Widget _mtqBarRow(String title, double score, double max, Color color) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    fontFamily: 'cairo',
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: _textPrimary,
                  ),
                ),
              ),
              Text(
                '${score.toStringAsFixed(1)} / ${max.toStringAsFixed(0)}',
                style: TextStyle(
                  fontFamily: 'cairo',
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                  color: color,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          ClipRRect(
            borderRadius: BorderRadius.circular(5),
            child: LinearProgressIndicator(
              value: (score / max).clamp(0.0, 1.0),
              minHeight: 7,
              backgroundColor: _bgDeep,
              valueColor: AlwaysStoppedAnimation<Color>(color),
            ),
          ),
        ],
      ),
    );
  }

  // ───────────────────────────────────────────────────────────────────────────
  // TAB 3: QIRA'AT SAB'AH / ASYRAH COMPARATOR (HAFS vs WARSH / QALUN / SYU'BAH)
  // ───────────────────────────────────────────────────────────────────────────

  Widget _buildQiraatSabahTab() {
    final entries = QiroatViralEngine.qiraatCatalog;
    final entry = entries[_selectedQiraatIdx % entries.length];

    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        // Selector chips
        SizedBox(
          height: 40,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: entries.length,
            separatorBuilder: (_, __) => const SizedBox(width: 8),
            itemBuilder: (_, i) {
              final e = entries[i];
              final sel = i == _selectedQiraatIdx;
              return ChoiceChip(
                label: Text('${e.surahName} ${e.surah}:${e.ayah}'),
                selected: sel,
                selectedColor: _gold.withValues(alpha: 0.25),
                backgroundColor: _surface,
                labelStyle: TextStyle(
                  fontFamily: 'cairo',
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: sel ? _gold : _textMuted,
                ),
                onSelected: (_) => setState(() => _selectedQiraatIdx = i),
              );
            },
          ),
        ),
        const SizedBox(height: 12),

        // Topic Header + Play Audio
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: _surface,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: _gold.withValues(alpha: 0.4)),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'QS. ${entry.surahName} (${entry.surah}:${entry.ayah})',
                      style: const TextStyle(
                        fontFamily: 'cairo',
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: _gold,
                      ),
                    ),
                    Text(
                      _isId ? entry.topicId : entry.topicEn,
                      style: const TextStyle(
                        fontFamily: 'cairo',
                        fontSize: 14.5,
                        fontWeight: FontWeight.w800,
                        color: _textPrimary,
                      ),
                    ),
                  ],
                ),
              ),
              FilledButton.icon(
                onPressed: () {
                  unawaited(
                    QuranAudioService.instance.play(
                      surah: entry.surah,
                      ayah: entry.ayah,
                      continuous: false,
                    ),
                  );
                },
                style: FilledButton.styleFrom(
                  backgroundColor: _emerald,
                  foregroundColor: Colors.white,
                ),
                icon: const Icon(Icons.volume_up_rounded, size: 17),
                label: const Text(
                  'Dengar',
                  style: TextStyle(
                    fontFamily: 'cairo',
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),

        // Hafs Card
        _buildQiraatVariantCard(entry.hafs, accent: _emerald, isPrimary: true),
        const SizedBox(height: 10),

        // Other Riwayah Cards
        for (final v in entry.variants) ...[
          _buildQiraatVariantCard(v, accent: _cyan, isPrimary: false),
          const SizedBox(height: 10),
        ],
      ],
    );
  }

  Widget _buildQiraatVariantCard(
    QiraatVariantReading v, {
    required Color accent,
    required bool isPrimary,
  }) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: _surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: accent.withValues(alpha: 0.45)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Flexible(
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    v.riwayahName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: 'cairo',
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      color: accent,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: _gold.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  v.ushulCategory,
                  style: const TextStyle(
                    fontFamily: 'cairo',
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    color: _gold,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Directionality(
            textDirection: TextDirection.rtl,
            child: Text(
              v.arabicText,
              textAlign: TextAlign.right,
              style: const TextStyle(
                fontFamily: 'HafsSmart',
                fontFamilyFallback: ['cairo', 'sans-serif'],
                fontSize: 23,
                height: 1.65,
                color: _textPrimary,
              ),
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.2),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  v.highlightedWord,
                  style: TextStyle(
                    fontFamily: 'HafsSmart',
                    fontFamilyFallback: const ['cairo', 'sans-serif'],
                    fontSize: 18,
                    color: accent,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  v.transliteration,
                  style: const TextStyle(
                    fontFamily: 'cairo',
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: _gold,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            _isId ? v.explanationId : v.explanationEn,
            style: const TextStyle(
              fontFamily: 'cairo',
              fontSize: 11.5,
              color: _textMuted,
              height: 1.4,
            ),
          ),
        ],
      ),
    );
  }

  // ───────────────────────────────────────────────────────────────────────────
  // TAB 4: PELATIH MAKHRAJ KHUSUS LIDAH INDONESIA
  // ───────────────────────────────────────────────────────────────────────────

  Widget _buildMakhrajTrainerTab() {
    final pairs = QiroatViralEngine.makhrajPairs;
    final pair = pairs[_selectedMakhrajIdx % pairs.length];
    final bool isMastered = _masteredMakhraj.contains(pair.id);

    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        // Progress Header
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(
              child: Text(
                _isId
                    ? '8 Pasangan Huruf Sering Tertukar'
                    : '8 Commonly Confused Arabic Letters',
                style: const TextStyle(
                  fontFamily: 'cairo',
                  fontSize: 13.5,
                  fontWeight: FontWeight.w800,
                  color: _textPrimary,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
              decoration: BoxDecoration(
                color: _emerald.withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                '${_masteredMakhraj.length}/${pairs.length} Lulus',
                style: const TextStyle(
                  fontFamily: 'cairo',
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  color: _emerald,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),

        // Pair selector grid
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: List.generate(pairs.length, (i) {
            final p = pairs[i];
            final sel = i == _selectedMakhrajIdx;
            final done = _masteredMakhraj.contains(p.id);
            return InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: () => setState(() {
                _selectedMakhrajIdx = i;
                _makhrajClarityPct = 0;
              }),
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                decoration: BoxDecoration(
                  color: sel ? _gold.withValues(alpha: 0.2) : _surface,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: sel
                        ? _gold
                        : (done ? _emerald.withValues(alpha: 0.5) : _border),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      '${p.letterA} vs ${p.letterB}',
                      style: TextStyle(
                        fontFamily: 'HafsSmart',
                        fontFamilyFallback: const ['cairo', 'sans-serif'],
                        fontSize: 17,
                        color: sel ? _gold : _textPrimary,
                      ),
                    ),
                    if (done) ...[
                      const SizedBox(width: 5),
                      const Icon(Icons.check_circle_rounded,
                          size: 14, color: _emerald),
                    ],
                  ],
                ),
              ),
            );
          }),
        ),
        const SizedBox(height: 14),

        // Detailed Makhraj Card
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: _surface,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: _border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: _makhrajLetterBox(
                      letter: pair.letterA,
                      name: pair.nameA,
                      area: pair.makhrajAreaA,
                      word: pair.exampleWordA,
                      accent: _emerald,
                    ),
                  ),
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 8),
                    child: Text(
                      'VS',
                      style: TextStyle(
                        fontFamily: 'cairo',
                        fontSize: 12,
                        fontWeight: FontWeight.w900,
                        color: _gold,
                      ),
                    ),
                  ),
                  Expanded(
                    child: _makhrajLetterBox(
                      letter: pair.letterB,
                      name: pair.nameB,
                      area: pair.makhrajAreaB,
                      word: pair.exampleWordB,
                      accent: _cyan,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                pair.exampleMeaningId,
                style: const TextStyle(
                  fontFamily: 'cairo',
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: _gold,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'Sifat Kunci: ${_isId ? pair.sifatKeyId : pair.sifatKeyEn}',
                style: const TextStyle(
                  fontFamily: 'cairo',
                  fontSize: 11.5,
                  color: _textPrimary,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                '💡 ${_isId ? pair.tipId : pair.tipEn}',
                style: const TextStyle(
                  fontFamily: 'cairo',
                  fontSize: 11.5,
                  color: _textMuted,
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => unawaited(
                        QuranAudioService.instance.play(
                          surah: pair.sampleSurah,
                          ayah: pair.sampleAyah,
                          continuous: false,
                        ),
                      ),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: _cyan,
                        side: const BorderSide(color: _cyan),
                      ),
                      icon: const Icon(Icons.volume_up_rounded, size: 17),
                      label: const Text(
                        'Contoh Qori',
                        style: TextStyle(
                          fontFamily: 'cairo',
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: _toggleMic,
                      style: FilledButton.styleFrom(
                        backgroundColor:
                            _micActive ? const Color(0xFFEF4444) : _emerald,
                        foregroundColor: Colors.white,
                      ),
                      icon: Icon(
                        _micActive ? Icons.stop_rounded : Icons.mic_rounded,
                        size: 17,
                      ),
                      label: Text(
                        _micActive ? 'Selesai Uji' : 'Uji Lafal',
                        style: const TextStyle(
                          fontFamily: 'cairo',
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              if (_makhrajClarityPct > 0 || isMastered) ...[
                const SizedBox(height: 10),
                Row(
                  children: [
                    Icon(
                      isMastered
                          ? Icons.verified_rounded
                          : Icons.graphic_eq_rounded,
                      size: 18,
                      color: isMastered ? _emerald : _gold,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      isMastered
                          ? 'Lulus Makhraj ${pair.nameA} vs ${pair.nameB}! (Kejelasan $_makhrajClarityPct%)'
                          : 'Kejelasan Artikulasi: $_makhrajClarityPct% (target ≥75%)',
                      style: TextStyle(
                        fontFamily: 'cairo',
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: isMastered ? _emerald : _gold,
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _makhrajLetterBox({
    required String letter,
    required String name,
    required String area,
    required String word,
    required Color accent,
  }) {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: accent.withValues(alpha: 0.4)),
      ),
      child: Column(
        children: [
          Text(
            letter,
            style: TextStyle(
              fontFamily: 'HafsSmart',
              fontFamilyFallback: const ['cairo', 'sans-serif'],
              fontSize: 34,
              color: accent,
              height: 1.2,
            ),
          ),
          Text(
            name,
            style: const TextStyle(
              fontFamily: 'cairo',
              fontSize: 12,
              fontWeight: FontWeight.w800,
              color: _textPrimary,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            area,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontFamily: 'cairo',
              fontSize: 10,
              color: _textMuted,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            word,
            style: const TextStyle(
              fontFamily: 'HafsSmart',
              fontFamilyFallback: ['cairo', 'sans-serif'],
              fontSize: 18,
              color: _textPrimary,
            ),
          ),
        ],
      ),
    );
  }

  // ───────────────────────────────────────────────────────────────────────────
  // TAB 5: GAME TEBAK MAQAM 60 DETIK & DUEL SAMBUNG AYAT 1v1 VIA WA
  // ───────────────────────────────────────────────────────────────────────────

  Widget _buildMaqamQuizAndDuelTab() {
    final filteredDuels = _duelCategory == 'Semua'
        ? QiroatViralEngine.sambungDuelPrompts
        : QiroatViralEngine.sambungDuelPrompts
            .where((d) => d.category == _duelCategory)
            .toList();
    final duel = filteredDuels[_duelPromptIdx % filteredDuels.length];

    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        // 1. Game Tebak Maqam 60 Detik
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [Color(0xFF132238), Color(0xFF0E1726)],
            ),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: _gold.withValues(alpha: 0.45)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Expanded(
                    child: Text(
                      '🎮 Tebak Maqam 60 Detik',
                      style: TextStyle(
                        fontFamily: 'cairo',
                        fontSize: 15,
                        fontWeight: FontWeight.w900,
                        color: _gold,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                    decoration: BoxDecoration(
                      color: _surfaceHigh,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      'Rekor: $_quizBestScore',
                      style: const TextStyle(
                        fontFamily: 'cairo',
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        color: _emerald,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              if (!_quizActive) ...[
                Text(
                  _quizScore > 0
                      ? 'Skor Terakhir: $_quizScore poin! Siap pecahkan rekor lagi?'
                      : 'Dengarkan potongan tilawah Qori & tebak jenis Maqam-nya secepat mungkin dalam 60 detik!',
                  style: const TextStyle(
                    fontFamily: 'cairo',
                    fontSize: 12,
                    color: _textMuted,
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: _startMaqamQuiz,
                        style: FilledButton.styleFrom(
                          backgroundColor: _gold,
                          foregroundColor: _bgDeep,
                          padding: const EdgeInsets.symmetric(vertical: 11),
                        ),
                        icon: const Icon(Icons.play_arrow_rounded, size: 20),
                        label: const Text(
                          'Mulai Tantangan 60 Detik',
                          style: TextStyle(
                            fontFamily: 'cairo',
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ),
                    if (_quizScore > 0) ...[
                      const SizedBox(width: 8),
                      IconButton.filled(
                        onPressed: () => SharePlus.instance.share(
                          ShareParams(
                            text:
                                '🎮 Skor Tebak Maqam 60 Detik saya di Mi-Qro: $_quizScore poin! Coba kalahkan di https://mi-qro.vercel.app',
                          ),
                        ),
                        style: IconButton.styleFrom(
                          backgroundColor: _emerald,
                          foregroundColor: Colors.white,
                        ),
                        icon: const Icon(Icons.share_rounded, size: 18),
                      ),
                    ],
                  ],
                ),
              ] else ...[
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      '⏱ $_quizSecondsLeft dtk',
                      style: const TextStyle(
                        fontFamily: 'cairo',
                        fontSize: 16,
                        fontWeight: FontWeight.w900,
                        color: _cyan,
                      ),
                    ),
                    Text(
                      'Skor: $_quizScore  •  🔥 Streak $_quizStreak',
                      style: const TextStyle(
                        fontFamily: 'cairo',
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                        color: _emerald,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                if (_quizCurrentClip != null)
                  OutlinedButton.icon(
                    onPressed: () => unawaited(
                      MaqamToneSynthesizer.instance.playAsset(
                        _quizCurrentClip!.assetPath,
                        clipId: _quizCurrentClip!.id,
                        volume: 0.95,
                      ),
                    ),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: _cyan,
                      side: const BorderSide(color: _cyan),
                    ),
                    icon: const Icon(Icons.replay_rounded, size: 17),
                    label: const Text(
                      'Putar Ulang Potongan Audio',
                      style: TextStyle(
                        fontFamily: 'cairo',
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                const SizedBox(height: 10),
                GridView.count(
                  crossAxisCount: 2,
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  mainAxisSpacing: 8,
                  crossAxisSpacing: 8,
                  childAspectRatio: 2.8,
                  children: _quizOptions.map((m) {
                    return FilledButton(
                      onPressed: () => _answerQuiz(m),
                      style: FilledButton.styleFrom(
                        backgroundColor: _surfaceHigh,
                        foregroundColor: _textPrimary,
                        side: const BorderSide(color: _border),
                      ),
                      child: Text(
                        PitchMaqamAnalyzer.maqamName(m),
                        style: const TextStyle(
                          fontFamily: 'cairo',
                          fontSize: 13,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    );
                  }).toList(),
                ),
                if (_quizFeedback != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    _quizFeedback!,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontFamily: 'cairo',
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      color: _quizLastCorrect == true
                          ? _emerald
                          : const Color(0xFFF87171),
                    ),
                  ),
                ],
              ],
            ],
          ),
        ),
        const SizedBox(height: 16),

        // 2. Duel Sambung Ayat 1v1 via Link WA
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: _surface,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: _emerald.withValues(alpha: 0.45)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                '⚔️ Duel Sambung Ayat 1v1 (Tantang via WA)',
                style: TextStyle(
                  fontFamily: 'cairo',
                  fontSize: 14.5,
                  fontWeight: FontWeight.w900,
                  color: _emerald,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                children: ['Semua', 'Juz 30', 'Pilihan', 'Tilawah'].map((cat) {
                  final sel = _duelCategory == cat;
                  return ChoiceChip(
                    label: Text(cat),
                    selected: sel,
                    selectedColor: _emerald.withValues(alpha: 0.22),
                    backgroundColor: _bgDeep,
                    labelStyle: TextStyle(
                      fontFamily: 'cairo',
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: sel ? _emerald : _textMuted,
                    ),
                    onSelected: (_) => setState(() {
                      _duelCategory = cat;
                      _duelPromptIdx = 0;
                      _duelRevealed = false;
                    }),
                  );
                }).toList(),
              ),
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: _bgDeep,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: _border),
                ),
                child: Column(
                  children: [
                    Text(
                      'QS. ${duel.surahName} (${duel.surah}:${duel.promptAyah}) — Lanjutkan Ayat Berikutnya!',
                      style: const TextStyle(
                        fontFamily: 'cairo',
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: _gold,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Directionality(
                      textDirection: TextDirection.rtl,
                      child: Text(
                        duel.promptArabic,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontFamily: 'HafsSmart',
                          fontFamilyFallback: ['cairo', 'sans-serif'],
                          fontSize: 23,
                          height: 1.6,
                          color: _textPrimary,
                        ),
                      ),
                    ),
                    if (_duelRevealed) ...[
                      const Divider(color: _border, height: 20),
                      Directionality(
                        textDirection: TextDirection.rtl,
                        child: Text(
                          duel.answerArabic,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontFamily: 'HafsSmart',
                            fontFamilyFallback: ['cairo', 'sans-serif'],
                            fontSize: 22,
                            height: 1.6,
                            color: _emerald,
                          ),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        duel.answerMeaningId,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontFamily: 'cairo',
                          fontSize: 11,
                          color: _textMuted,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  OutlinedButton.icon(
                    onPressed: () => unawaited(
                      QuranAudioService.instance.play(
                        surah: duel.surah,
                        ayah: duel.promptAyah,
                        continuous: false,
                      ),
                    ),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: _cyan,
                      side: const BorderSide(color: _cyan),
                    ),
                    icon: const Icon(Icons.volume_up_rounded, size: 17),
                    label: const Text('Soal'),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () =>
                          setState(() => _duelRevealed = !_duelRevealed),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: _gold,
                        side: const BorderSide(color: _gold),
                      ),
                      child: Text(
                        _duelRevealed ? 'Tutup Jawaban' : 'Cek Jawaban',
                        style: const TextStyle(
                          fontFamily: 'cairo',
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  IconButton.outlined(
                    onPressed: () => setState(() {
                      _duelPromptIdx =
                          (_duelPromptIdx + 1) % filteredDuels.length;
                      _duelRevealed = false;
                    }),
                    style: IconButton.styleFrom(
                      foregroundColor: _textPrimary,
                      side: const BorderSide(color: _border),
                    ),
                    icon: const Icon(Icons.skip_next_rounded),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              FilledButton.icon(
                onPressed: () => SharePlus.instance.share(
                  ShareParams(
                    text:
                        '⚔️ TANTANGAN SAMBUNG AYAT MI-QRO!\n\nBisakah kamu melanjutkan ayat ini?\n\n"${duel.promptArabic}"\n(QS. ${duel.surahName} : ${duel.promptAyah})\n\nBalas dengan rekaman suaramu atau cek jawaban di Mi-Qro: https://mi-qro.vercel.app',
                  ),
                ),
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFF25D366),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 11),
                ),
                icon: const Icon(Icons.send_rounded, size: 17),
                label: const Text(
                  'Kirim Tantangan Sambung Ayat ke WA',
                  style: TextStyle(
                    fontFamily: 'cairo',
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
