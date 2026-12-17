import 'dart:async';
import 'dart:io' as io;
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart' as rtc;
import 'package:image_picker/image_picker.dart';
import 'package:recite_quran/recite_quran.dart' as rq;
import 'package:share_plus/share_plus.dart';
import 'package:video_player/video_player.dart';

import '../audio/maqam_tone_synthesizer.dart';
import '../audio/nagham_audio_import.dart';
import '../audio/pitch_maqam_analyzer.dart';
import '../audio/quran_audio_service.dart';
import '../audio/quran_timing_service.dart';
import '../audio/screen_recording_service.dart';
import '../core/app_state.dart';
import '../core/highlighting_controller.dart';
import '../core/quran_translation_service.dart';
import 'ai_backdrop_generator.dart';
import 'murottal_video_export.dart';
import 'widgets/dialogs/dialog_service.dart';
import 'widgets/dialogs/translation_language_sheet.dart';

enum _ReelAudioSource { qori, practiceStudio }

enum _ReelDrawerTab { backdrop, effects, audio, text }

enum _AyahVerticalAlign { top, center, bottom }

enum _PhotoTransitionType { kenBurns, fade, slide, zoom }

enum _ReelFrameTemplate { clean, cinema, goldFrame, glassCard }

enum _CustomTextStyle { classic, glassPill, neonGlow, boldBox }

class _ReelCustomText {
  final String id;
  String text;
  double normX; // 0.05..0.95
  double normY; // 0.08..0.90
  double fontSize;
  double rotationDeg; // -30..30
  Color color;
  _CustomTextStyle style;

  _ReelCustomText({
    required this.id,
    required this.text,
    this.normX = 0.5,
    this.normY = 0.22,
    this.fontSize = 18.0,
    this.rotationDeg = 0.0,
    this.color = Colors.white,
    this.style = _CustomTextStyle.glassPill,
  });
}

class _BackdropPreset {
  final String id;
  final String labelId;
  final String labelEn;
  final List<Color> colors;
  final Color accent;

  const _BackdropPreset({
    required this.id,
    required this.labelId,
    required this.labelEn,
    required this.colors,
    required this.accent,
  });
}

class _IgColorFilter {
  final String id;
  final String label;
  final List<double>? matrix;

  const _IgColorFilter({required this.id, required this.label, this.matrix});
}

/// **Murottal Video Studio (9:16 — Instagram Reels Style)**
/// Full-screen vertical Quran Reels / TikTok / YouTube Shorts creator for Web & Android:
/// - Full-bleed 9:16 canvas with floating right-side frosted-glass Instagram action rail
/// - Upload Photo & Looping Video from Web OR Android Gallery (`image_picker` + `video_player`)
/// - Direct Live Camera (Front/Rear via `flutter_webrtc`) & Native Camera Photo Shot
/// - Instagram Color Filters, Blur, Dim, Text Size/Alignment, Backlight Color, Countdown 3s/5s
/// - Qori recitation (`QariCatalog`) OR audio processed in **Practice Studio**
/// - Auto-hides all UI overlays while recording for clean 9:16 export & social sharing.
class MurottalVideoStudioScreen extends StatefulWidget {
  final int initialSurah;
  final int initialAyah;
  final Uint8List? initialStudioWav;
  final String? initialStudioTitle;

  const MurottalVideoStudioScreen({
    super.key,
    this.initialSurah = 1,
    this.initialAyah = 1,
    this.initialStudioWav,
    this.initialStudioTitle,
  });

  static Future<void> show(
    BuildContext context, {
    int? initialSurah,
    int? initialAyah,
    Uint8List? initialStudioWav,
    String? initialStudioTitle,
  }) {
    final s = initialSurah ?? AppState.instance.lastSurah;
    final a = initialAyah ?? AppState.instance.lastAyah;
    return Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => MurottalVideoStudioScreen(
          initialSurah: QuranMetadata.isValidSurah(s) ? s : 1,
          initialAyah: a > 0 ? a : 1,
          initialStudioWav: initialStudioWav,
          initialStudioTitle: initialStudioTitle,
        ),
      ),
    );
  }

  @override
  State<MurottalVideoStudioScreen> createState() =>
      _MurottalVideoStudioScreenState();
}

class _MurottalVideoStudioScreenState extends State<MurottalVideoStudioScreen>
    with SingleTickerProviderStateMixin {
  static const List<_BackdropPreset> _presets = [
    _BackdropPreset(
      id: 'emerald_mosque',
      labelId: 'Masjid Emerald',
      labelEn: 'Emerald Mosque',
      colors: [Color(0xFF041D17), Color(0xFF0B3B2E), Color(0xFF061310)],
      accent: Color(0xFF10B981),
    ),
    _BackdropPreset(
      id: 'makkah_night',
      labelId: 'Malam Mekkah',
      labelEn: 'Makkah Night',
      colors: [Color(0xFF0B0F1A), Color(0xFF1B1931), Color(0xFF2B2111)],
      accent: Color(0xFFF59E0B),
    ),
    _BackdropPreset(
      id: 'madinah_dusk',
      labelId: 'Senja Madinah',
      labelEn: 'Madinah Dusk',
      colors: [Color(0xFF1A1025), Color(0xFF2D1B3D), Color(0xFF0F1B24)],
      accent: Color(0xFF38BDF8),
    ),
    _BackdropPreset(
      id: 'dawn_calm',
      labelId: 'Fajar Tenang',
      labelEn: 'Calm Dawn',
      colors: [Color(0xFF082032), Color(0xFF163A5F), Color(0xFF07131B)],
      accent: Color(0xFF2DD4BF),
    ),
  ];

  static const List<_IgColorFilter> _filters = [
    _IgColorFilter(id: 'normal', label: 'Original'),
    _IgColorFilter(
      id: 'emerald',
      label: 'Emerald',
      matrix: [
        0.88, 0, 0, 0, 0,
        0, 1.08, 0.04, 0, 4,
        0, 0.05, 0.96, 0, 2,
        0, 0, 0, 1, 0,
      ],
    ),
    _IgColorFilter(
      id: 'golden',
      label: 'Golden',
      matrix: [
        1.14, 0.06, 0, 0, 8,
        0.04, 1.04, 0, 0, 4,
        0, 0, 0.82, 0, 0,
        0, 0, 0, 1, 0,
      ],
    ),
    _IgColorFilter(
      id: 'warm',
      label: 'Senja',
      matrix: [
        1.16, 0.04, 0, 0, 10,
        0, 0.96, 0.02, 0, 0,
        0, 0, 0.88, 0, 0,
        0, 0, 0, 1, 0,
      ],
    ),
    _IgColorFilter(
      id: 'noir',
      label: 'Noir',
      matrix: [
        0.33, 0.59, 0.11, 0, -10,
        0.33, 0.59, 0.11, 0, -10,
        0.33, 0.59, 0.11, 0, -10,
        0, 0, 0, 1, 0,
      ],
    ),
    _IgColorFilter(
      id: 'blue',
      label: 'Fajar',
      matrix: [
        0.85, 0, 0, 0, 0,
        0, 0.98, 0.06, 0, 4,
        0, 0.05, 1.18, 0, 10,
        0, 0, 0, 1, 0,
      ],
    ),
  ];

  static const List<({String label, Color color})> _backlightColors = [
    (label: 'Emas', color: Color(0xFFF59E0B)),
    (label: 'Emerald', color: Color(0xFF10B981)),
    (label: 'Cyan', color: Color(0xFF38BDF8)),
    (label: 'Putih', color: Color(0xFFF8FAFC)),
  ];

  final GlobalKey _canvasBoundaryKey = GlobalKey();
  final ImagePicker _imagePicker = ImagePicker();
  late final rq.QuranRepository _fallbackRepo =
      rq.QuranRepository(rq.QuranMetadataService());

  // Quran & Playback state
  int _surah = 1;
  int _startAyah = 1;
  int _endAyah = 3;
  int _activeAyah = 1;
  int _activeWordIdx = 0;
  _ReelAudioSource _audioSource = _ReelAudioSource.qori;
  QuranAudioPlaybackMode _qoriPlaybackMode = QuranAudioPlaybackMode.arabicOnly;
  double _qoriSpeed = 1.0;
  bool _isPlayingTranslationNow = false;
  QariReciter _selectedQari = QuranAudioService.instance.selectedQari;
  Uint8List? _studioWavBytes;
  String? _studioAudioLabel;

  // Visual Backdrop state (Preset | Multi-Photo Slideshow | Video Web/Android | Live Camera)
  final List<Uint8List> _bgPhotos = [];
  int _activePhotoIdx = 0;
  _PhotoTransitionType _photoTransition = _PhotoTransitionType.kenBurns;
  int _slideIntervalSec = 0; // 0 = Sync Ayah, 3, 5, or 8 seconds
  final Stopwatch _slideStopwatch = Stopwatch();
  String? _uploadedVideoUrl;
  VideoPlayerController? _nativeVideoCtrl;
  bool _liveCameraActive = false;
  bool _liveCameraStarting = false;
  bool _liveCameraFront = true;
  rtc.RTCVideoRenderer? _cameraRenderer;
  rtc.MediaStream? _cameraStream;

  // Instagram-style Creative Controls
  int _presetIdx = 0;
  int _filterIdx = 0;
  double _bgDim = 0.52;
  double _bgBlur = 0.0;
  bool _showSparkles = false;
  bool _showSafeZoneGuide = false;
  _ReelFrameTemplate _frameTemplate = _ReelFrameTemplate.clean;
  bool _showTranslationSubtitle = false;
  double _arabicFontSize = 25.0;
  _AyahVerticalAlign _textAlign = _AyahVerticalAlign.center;
  int _backlightColorIdx = 0;
  bool _showWatermark = true;
  bool _showVisualizer = true;
  int _countdownSec = 0; // 0, 3, or 5 seconds before record
  int _activeCountdown = 0;
  final List<_ReelCustomText> _customTexts = [];
  AiBackdropEngine _aiBgEngine = AiBackdropEngine.cloudInstant;
  AiBackdropStyle _aiBgStyle = AiBackdropStyle.cinematicNature;
  bool _autoStopInFlight = false;

  // Drawer & Recording state
  _ReelDrawerTab _drawerTab = _ReelDrawerTab.backdrop;
  bool _drawerOpen = true;
  bool _isPreviewPlaying = false;
  bool _isRecordingVideo = false;
  bool _isExportingImage = false;
  double _playbackFrac = 0.0;
  Ticker? _animTicker;
  double _wavePhase = 0.0;
  final Stopwatch _qoriAyahStopwatch = Stopwatch();
  final Stopwatch _qoriWaitStopwatch = Stopwatch();
  bool _qoriHasStartedPlaying = false;
  bool _studioHasStartedPlaying = false;
  bool _isImportingAudioFile = false;
  double _audioImportProgress = 0.0;
  String _audioImportStatus = '';
  WebVideoCaptureHandle? _webVideoCapture;

  rq.QuranRepository get _repo =>
      AppState.instance.highlightingController?.repository ?? _fallbackRepo;

  Color get _activeBacklightColor => _backlightColors[_backlightColorIdx].color;

  @override
  void initState() {
    super.initState();
    _surah = widget.initialSurah;
    _startAyah = widget.initialAyah;
    final maxA = QuranMetadata.getAyahCount(_surah);
    _endAyah = math.min(maxA, _startAyah + 2);
    _activeAyah = _startAyah;

    if (widget.initialStudioWav != null &&
        widget.initialStudioWav!.isNotEmpty) {
      _audioSource = _ReelAudioSource.practiceStudio;
      _studioWavBytes = widget.initialStudioWav;
      _studioAudioLabel = widget.initialStudioTitle ?? 'Practice Studio Audio';
    } else {
      _autoSelectLatestStudioAudio();
    }

    _animTicker = createTicker((elapsed) {
      if (!mounted) return;
      _wavePhase = elapsed.inMilliseconds / 220.0;
      _syncActiveWordFromPlayback();
      setState(() {});
    });

    unawaited(_loadSurahAndTiming(_surah));
    unawaited(AiBackdropGeneratorService.instance.loadPrefs());
  }

  void _autoSelectLatestStudioAudio() {
    final analyzer = PitchMaqamAnalyzer.instance;
    final cached = analyzer.cachedReferenceWavs;
    if (cached.isNotEmpty) {
      final last = cached.entries.last;
      _studioWavBytes = last.value;
      _studioAudioLabel = last.key;
      return;
    }
    final pcm = analyzer.recordedPcm16Snapshot;
    if (pcm != null && pcm.isNotEmpty) {
      final wav = MaqamToneSynthesizer.encodeWavMono16(
        pcm,
        sampleRate: PitchMaqamAnalyzer.sampleRate,
      );
      if (wav.isNotEmpty) {
        _studioWavBytes = wav;
        _studioAudioLabel = 'Practice Studio Take';
      }
    }
  }

  Future<void> _loadSurahAndTiming(int surah) async {
    try {
      await Future.wait([
        _repo.loadSurahAsync(surah),
        QuranTimingService.instance.ensureSurahLoaded(surah),
      ]);
      if (mounted) setState(() {});
    } catch (_) {}
  }

  @override
  void dispose() {
    _animTicker?.dispose();
    _webVideoCapture?.dispose();
    revokeMediaObjectUrlInBrowser(_uploadedVideoUrl);
    unawaited(_disposeNativeVideo());
    unawaited(_stopLiveCamera(fromDispose: true));
    unawaited(QuranAudioService.instance.stop());
    unawaited(MaqamToneSynthesizer.instance.stop());
    super.dispose();
  }

  Future<void> _disposeNativeVideo() async {
    final ctrl = _nativeVideoCtrl;
    _nativeVideoCtrl = null;
    if (ctrl != null) {
      try {
        await ctrl.pause();
        await ctrl.dispose();
      } catch (_) {}
    }
  }

  // ── Visual Media Pickers (Full Feature on BOTH Web & Android!) ──

  Future<void> _showAiBackdropSheet() async {
    final isId = AppState.instance.isIndonesian;
    final gen = AiBackdropGeneratorService.instance;
    final trans = QuranTranslationService.instance
            .getCachedTranslation(_surah, _activeAyah) ??
        await QuranTranslationService.instance
            .getTranslation(_surah, _activeAyah);
    if (!mounted) return;
    final surahName = QuranMetadata.getSurahNameArabic(_surah);

    AiBackdropEngine engine = _aiBgEngine;
    AiBackdropStyle style = _aiBgStyle;
    final promptCtrl = TextEditingController(
      text: gen.buildIslamicPromptFromAyah(
        surahName: surahName,
        surah: _surah,
        ayah: _activeAyah,
        translationText: trans,
        style: style,
      ),
    );
    final urlCtrl = TextEditingController(text: gen.localEndpointUrl);
    Set<String> downloadedModelIds = await gen.getDownloadedModelIds();
    List<SavedAiBackdrop> localHistory = await gen.getHistory();
    if (!mounted) {
      promptCtrl.dispose();
      urlCtrl.dispose();
      return;
    }
    String? downloadingModelId;
    double downloadProgress = 0.0;
    String downloadStatus = '';
    bool generating = false;
    String genStatusText = '';
    double? genProgress;
    String? errorMsg;

    Future<void> runGenerate(
      BuildContext sheetCtx,
      StateSetter setLocal, {
      required bool append,
    }) async {
      if (generating) return;
      final prompt = promptCtrl.text.trim();
      if (prompt.isEmpty) return;
      setLocal(() {
        generating = true;
        genStatusText = engine == AiBackdropEngine.cloudInstant
            ? (isId
                ? '⚡ AI sedang menyiapkan latar 9:16...'
                : '⚡ Preparing 9:16 backdrop...')
            : (isId
                ? '📱 Memulai AI Offline (SD 1.5)...'
                : '📱 Starting Offline AI (SD 1.5)...');
        genProgress = null;
        errorMsg = null;
      });
      if (engine == AiBackdropEngine.offlineLocalDiffusion) {
        await gen.setLocalEndpointUrl(urlCtrl.text);
      }
      try {
        final result = await gen.generate(
          prompt: prompt,
          engine: engine,
          style: style,
          onProgress: (status, prog) {
            if (sheetCtx.mounted) {
              setLocal(() {
                genStatusText = '📱 $status';
                genProgress = prog;
              });
            }
          },
        );
        if (!mounted) return;
        await _stopLiveCamera(updateUi: false);
        await _disposeNativeVideo();
        revokeMediaObjectUrlInBrowser(_uploadedVideoUrl);
        setState(() {
          _aiBgEngine = engine;
          _aiBgStyle = style;
          if (!append) _bgPhotos.clear();
          if (_bgPhotos.length < 12) _bgPhotos.add(result.bytes);
          _activePhotoIdx = _bgPhotos.length - 1;
          _uploadedVideoUrl = null;
          _liveCameraActive = false;
          // Ensure newly generated AI artwork isn't crushed under a heavy dark dim
          if (_bgDim > 0.34) _bgDim = 0.32;
        });
        if (sheetCtx.mounted) Navigator.pop(sheetCtx);
        _showSnack(isId
            ? '✨ Latar AI berhasil dibuat (${result.engineLabel})!'
            : '✨ AI backdrop generated (${result.engineLabel})!');
      } catch (e) {
        if (sheetCtx.mounted) {
          final cancelled = e.toString().contains('CANCELLED');
          setLocal(() {
            generating = false;
            genProgress = null;
            errorMsg = cancelled
                ? (isId ? 'Proses generate dibatalkan.' : 'Generation cancelled.')
                : (isId
                    ? 'Gagal generate ($e). Coba ulangi.'
                    : 'Generation failed ($e). Please retry.');
          });
        }
      }
    }

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF0E1B16),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => Padding(
          padding: EdgeInsets.fromLTRB(
            16,
            14,
            16,
            MediaQuery.of(ctx).viewInsets.bottom + 18,
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    const Icon(Icons.auto_awesome_rounded,
                        color: Color(0xFFF59E0B), size: 20),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        isId
                            ? 'AI Generate Latar 9:16 dari Ayat'
                            : 'AI Generate 9:16 Backdrop from Ayah',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 15,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                    Text(
                      '$surahName $_surah:$_activeAyah',
                      style: const TextStyle(
                        color: Color(0xFF10B981),
                        fontSize: 11.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                // Engine Switch: Cloud Instant vs Offline Local-Diffusion
                Row(
                  children: [
                    Expanded(
                      child: ChoiceChip(
                        label: Text(
                          isId ? '⚡ AI Pro (Online)' : '⚡ AI Pro (Online)',
                          style: const TextStyle(
                              fontSize: 11.5, fontWeight: FontWeight.w800),
                        ),
                        selected: engine == AiBackdropEngine.cloudInstant,
                        selectedColor: const Color(0xFF10B981),
                        onSelected: (_) => setLocal(
                            () => engine = AiBackdropEngine.cloudInstant),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: ChoiceChip(
                        label: Text(
                          isId
                              ? '📱 Offline / Local-Diff'
                              : '📱 Offline / Local-Diff',
                          style: const TextStyle(
                              fontSize: 11.5, fontWeight: FontWeight.w800),
                        ),
                        selected:
                            engine == AiBackdropEngine.offlineLocalDiffusion,
                        selectedColor: const Color(0xFFF59E0B),
                        onSelected: (_) => setLocal(() =>
                            engine = AiBackdropEngine.offlineLocalDiffusion),
                      ),
                    ),
                  ],
                ),
                if (engine == AiBackdropEngine.offlineLocalDiffusion) ...[
                  const SizedBox(height: 8),
                  // Offline .GGUF Model Download Manager (HuggingFace)
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: const Color(0xFF13261F),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: const Color(0xFFF59E0B).withValues(alpha: 0.35),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          isId
                              ? 'Model AI Offline (.GGUF — Local-Diffusion)'
                              : 'Offline AI Models (.GGUF — Local-Diffusion)',
                          style: const TextStyle(
                            color: Color(0xFFFDE68A),
                            fontSize: 11.5,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 6),
                        for (final m in AiBackdropGeneratorService.offlineModels)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 6),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Row(
                                  children: [
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            '${m.name} (${m.sizeLabel})',
                                            style: const TextStyle(
                                              color: Colors.white,
                                              fontSize: 11.5,
                                              fontWeight: FontWeight.w800,
                                            ),
                                          ),
                                          Text(
                                            isId ? m.subtitleId : m.subtitleEn,
                                            style: const TextStyle(
                                              color: Color(0xFF94A3B8),
                                              fontSize: 10,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    if (downloadingModelId == m.id)
                                      TextButton(
                                        style: TextButton.styleFrom(
                                          foregroundColor:
                                              const Color(0xFFEF4444),
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 8, vertical: 4),
                                          minimumSize: const Size(0, 28),
                                        ),
                                        onPressed: () {
                                          gen.cancelActiveDownload();
                                          setLocal(() {
                                            downloadingModelId = null;
                                            downloadProgress = 0.0;
                                            downloadStatus = '';
                                          });
                                        },
                                        child: Text(
                                          isId ? 'Batal' : 'Cancel',
                                          style: const TextStyle(
                                              fontSize: 11,
                                              fontWeight: FontWeight.w800),
                                        ),
                                      )
                                    else if (downloadedModelIds.contains(m.id))
                                      Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          const Icon(Icons.check_circle_rounded,
                                              color: Color(0xFF10B981),
                                              size: 16),
                                          const SizedBox(width: 4),
                                          IconButton(
                                            visualDensity: VisualDensity.compact,
                                            padding: EdgeInsets.zero,
                                            constraints: const BoxConstraints(
                                                minWidth: 26, minHeight: 26),
                                            tooltip: isId ? 'Hapus' : 'Delete',
                                            onPressed: () async {
                                              await gen.deleteModel(m);
                                              final updated = await gen
                                                  .getDownloadedModelIds();
                                              if (ctx.mounted) {
                                                setLocal(() =>
                                                    downloadedModelIds =
                                                        updated);
                                              }
                                            },
                                            icon: const Icon(
                                                Icons.delete_outline_rounded,
                                                color: Color(0xFFFCA5A5),
                                                size: 16),
                                          ),
                                        ],
                                      )
                                    else
                                      FilledButton.icon(
                                        style: FilledButton.styleFrom(
                                          backgroundColor:
                                              const Color(0xFFF59E0B),
                                          foregroundColor: Colors.black,
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 9, vertical: 5),
                                          minimumSize: const Size(0, 28),
                                        ),
                                        onPressed: downloadingModelId != null
                                            ? null
                                            : () async {
                                                setLocal(() {
                                                  downloadingModelId = m.id;
                                                  downloadProgress = 0.0;
                                                  downloadStatus = isId
                                                      ? 'Menghubungkan ke HuggingFace...'
                                                      : 'Connecting to HuggingFace...';
                                                  errorMsg = null;
                                                });
                                                try {
                                                  final ok =
                                                      await gen.downloadModel(
                                                    m,
                                                    onProgress:
                                                        (p, done, total) {
                                                      if (!ctx.mounted) return;
                                                      final doneMb = (done /
                                                              (1024 * 1024))
                                                          .toStringAsFixed(1);
                                                      final totalMb = total > 0
                                                          ? (total /
                                                                  (1024 * 1024))
                                                              .toStringAsFixed(
                                                                  0)
                                                          : '?';
                                                      setLocal(() {
                                                        downloadProgress = p;
                                                        downloadStatus =
                                                            '${(p * 100).round()}% ($doneMb / $totalMb MB)';
                                                      });
                                                    },
                                                  );
                                                  final updated = await gen
                                                      .getDownloadedModelIds();
                                                  if (ctx.mounted) {
                                                    setLocal(() {
                                                      downloadingModelId = null;
                                                      downloadedModelIds =
                                                          updated;
                                                      if (!ok && kIsWeb) {
                                                        downloadStatus = isId
                                                            ? 'File .gguf dibuka untuk diunduh di browser.'
                                                            : '.gguf download started in browser.';
                                                      }
                                                    });
                                                  }
                                                } catch (e) {
                                                  if (ctx.mounted) {
                                                    setLocal(() {
                                                      downloadingModelId = null;
                                                      if (!e
                                                          .toString()
                                                          .contains(
                                                              'cancelled')) {
                                                        errorMsg = isId
                                                            ? 'Gagal unduh model: $e'
                                                            : 'Model download failed: $e';
                                                      }
                                                    });
                                                  }
                                                }
                                              },
                                        icon: const Icon(
                                            Icons.download_rounded,
                                            size: 14),
                                        label: Text(
                                          isId ? 'Unduh' : 'Download',
                                          style: const TextStyle(
                                              fontSize: 10.5,
                                              fontWeight: FontWeight.w900),
                                        ),
                                      ),
                                  ],
                                ),
                                if (downloadingModelId == m.id) ...[
                                  const SizedBox(height: 4),
                                  ClipRRect(
                                    borderRadius: BorderRadius.circular(4),
                                    child: LinearProgressIndicator(
                                      value: downloadProgress > 0
                                          ? downloadProgress
                                          : null,
                                      minHeight: 5,
                                      color: const Color(0xFFF59E0B),
                                      backgroundColor:
                                          Colors.white.withValues(alpha: 0.12),
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    downloadStatus,
                                    style: const TextStyle(
                                        color: Color(0xFFFDE68A), fontSize: 10),
                                  ),
                                ],
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: urlCtrl,
                    style: const TextStyle(color: Colors.white, fontSize: 12),
                    decoration: InputDecoration(
                      labelText: isId
                          ? 'URL Local-Diffusion / stable-diffusion.cpp (opsional)'
                          : 'Local-Diffusion / stable-diffusion.cpp URL (optional)',
                      labelStyle: const TextStyle(
                          color: Color(0xFF94A3B8), fontSize: 11),
                      hintText: 'http://127.0.0.1:7860',
                      hintStyle: const TextStyle(color: Color(0xFF64748B)),
                      filled: true,
                      fillColor: const Color(0xFF13261F),
                      isDense: true,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide:
                            const BorderSide(color: Color(0xFF234136)),
                      ),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    isId
                        ? 'Tanpa server lokal pun, tombol Generate tetap menghasilkan 6 tema pemandangan Islami 100% offline sesuai arti ayat.'
                        : 'Even without a local server, Generate still creates 6 rich 100% offline Islamic scenes matching the ayah meaning.',
                    style:
                        const TextStyle(color: Color(0xFF94A3B8), fontSize: 10.5),
                  ),
                ],
                const SizedBox(height: 10),
                // 4 Styles
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: AiBackdropStyle.values.map((st) {
                      final sel = st == style;
                      final label = switch (st) {
                        AiBackdropStyle.cinematicNature =>
                          isId ? 'Sinematik Alam' : 'Cinematic Nature',
                        AiBackdropStyle.islamicArchitecture =>
                          isId ? 'Arsitektur Masjid' : 'Mosque Arch',
                        AiBackdropStyle.starryNight =>
                          isId ? 'Malam Berbintang' : 'Starry Night',
                        AiBackdropStyle.softWatercolor =>
                          isId ? 'Cat Air Lembut' : 'Watercolor',
                      };
                      return Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: ChoiceChip(
                          label: Text(label,
                              style: const TextStyle(fontSize: 11)),
                          selected: sel,
                          selectedColor: const Color(0xFF38BDF8),
                          onSelected: (_) {
                            setLocal(() {
                              style = st;
                              promptCtrl.text = gen.buildIslamicPromptFromAyah(
                                surahName: surahName,
                                surah: _surah,
                                ayah: _activeAyah,
                                translationText: trans,
                                style: style,
                              );
                            });
                          },
                        ),
                      );
                    }).toList(),
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        isId ? 'Prompt Visual AI:' : 'AI Visual Prompt:',
                        style: const TextStyle(
                          color: Color(0xFF94A3B8),
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    if (trans != null && trans.trim().isNotEmpty) ...[
                      TextButton.icon(
                        style: TextButton.styleFrom(
                          foregroundColor: const Color(0xFF10B981),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 2),
                          minimumSize: const Size(0, 28),
                        ),
                        onPressed: () {
                          setLocal(() {
                            promptCtrl.text = trans.trim();
                          });
                        },
                        icon: const Icon(Icons.menu_book_rounded, size: 13),
                        label: Text(
                          isId ? 'Isi Arti Ayat' : 'Use Meaning',
                          style: const TextStyle(
                              fontSize: 11, fontWeight: FontWeight.w800),
                        ),
                      ),
                      TextButton.icon(
                        style: TextButton.styleFrom(
                          foregroundColor: const Color(0xFF38BDF8),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 2),
                          minimumSize: const Size(0, 28),
                        ),
                        onPressed: () {
                          setLocal(() {
                            promptCtrl.text = gen.buildIslamicPromptFromAyah(
                              surahName: surahName,
                              surah: _surah,
                              ayah: _activeAyah,
                              translationText: trans,
                              style: style,
                            );
                          });
                        },
                        icon: const Icon(Icons.auto_awesome_rounded, size: 13),
                        label: Text(
                          isId ? 'Auto Pro' : 'Auto Pro',
                          style: const TextStyle(
                              fontSize: 11, fontWeight: FontWeight.w800),
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 4),
                TextField(
                  controller: promptCtrl,
                  maxLines: 3,
                  style: const TextStyle(color: Colors.white, fontSize: 12),
                  decoration: InputDecoration(
                    hintText: isId
                        ? 'Otomatis terisi dari arti ayat aktif...'
                        : 'Auto-filled from active ayah meaning...',
                    hintStyle: const TextStyle(color: Color(0xFF64748B)),
                    filled: true,
                    fillColor: const Color(0xFF13261F),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: const BorderSide(color: Color(0xFF234136)),
                    ),
                  ),
                ),
                if (localHistory.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      const Icon(Icons.history_rounded,
                          color: Color(0xFF38BDF8), size: 15),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          isId
                              ? 'Riwayat Latar Lokal (${localHistory.length}) • Ketuk pakai 100% offline'
                              : 'Local Backdrop History (${localHistory.length}) • Tap to reuse offline',
                          style: const TextStyle(
                            color: Color(0xFF94A3B8),
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  SizedBox(
                    height: 86,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: localHistory.length,
                      separatorBuilder: (_, __) => const SizedBox(width: 8),
                      itemBuilder: (_, idx) {
                        final item = localHistory[idx];
                        return GestureDetector(
                          onTap: () async {
                            await _stopLiveCamera(updateUi: false);
                            await _disposeNativeVideo();
                            revokeMediaObjectUrlInBrowser(_uploadedVideoUrl);
                            if (!mounted) return;
                            setState(() {
                              _bgPhotos
                                ..clear()
                                ..add(item.bytes);
                              _activePhotoIdx = 0;
                              _uploadedVideoUrl = null;
                              _liveCameraActive = false;
                              if (_bgDim > 0.34) _bgDim = 0.32;
                            });
                            if (ctx.mounted) Navigator.pop(ctx);
                            _showSnack(isId
                                ? '✨ Latar dari Riwayat Lokal dipasang (100% offline)!'
                                : '✨ Applied backdrop from Local History (offline)!');
                          },
                          child: Stack(
                            children: [
                              ClipRRect(
                                borderRadius: BorderRadius.circular(10),
                                child: Container(
                                  width: 50,
                                  height: 86,
                                  decoration: BoxDecoration(
                                    border: Border.all(
                                      color: const Color(0xFF10B981)
                                          .withValues(alpha: 0.45),
                                    ),
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: Image.memory(
                                    item.bytes,
                                    fit: BoxFit.cover,
                                    filterQuality: FilterQuality.medium,
                                  ),
                                ),
                              ),
                              Positioned(
                                top: 2,
                                right: 2,
                                child: GestureDetector(
                                  onTap: () async {
                                    await gen.deleteHistoryItem(item.id);
                                    final fresh = await gen.getHistory();
                                    if (ctx.mounted) {
                                      setLocal(() => localHistory = fresh);
                                    }
                                  },
                                  child: Container(
                                    padding: const EdgeInsets.all(2),
                                    decoration: BoxDecoration(
                                      color: Colors.black.withValues(alpha: 0.65),
                                      shape: BoxShape.circle,
                                    ),
                                    child: const Icon(Icons.close_rounded,
                                        color: Colors.white70, size: 11),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  ),
                ],
                if (errorMsg != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    errorMsg!,
                    style: const TextStyle(
                        color: Color(0xFFFCA5A5), fontSize: 11.5),
                  ),
                ],
                if (generating) ...[
                  const SizedBox(height: 12),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: LinearProgressIndicator(
                      value: genProgress,
                      minHeight: 7,
                      color: const Color(0xFFF59E0B),
                      backgroundColor: const Color(0xFF1E3A30),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          genStatusText.isNotEmpty
                              ? genStatusText
                              : (isId
                                  ? '📱 Memproses AI Offline...'
                                  : '📱 Processing Offline AI...'),
                          style: const TextStyle(
                              color: Color(0xFFFDE68A), fontSize: 11.5),
                        ),
                      ),
                      if (engine == AiBackdropEngine.offlineLocalDiffusion)
                        TextButton.icon(
                          style: TextButton.styleFrom(
                            foregroundColor: const Color(0xFFFCA5A5),
                            padding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 4),
                            minimumSize: Size.zero,
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                          onPressed: () {
                            gen.cancelNativeGeneration();
                            setLocal(() {
                              genStatusText = isId
                                  ? 'Membatalkan proses AI...'
                                  : 'Cancelling AI...';
                            });
                          },
                          icon: const Icon(Icons.close_rounded, size: 15),
                          label: Text(
                            isId ? 'Batal' : 'Cancel',
                            style: const TextStyle(
                                fontSize: 11.5, fontWeight: FontWeight.w700),
                          ),
                        ),
                    ],
                  ),
                ] else ...[
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        flex: 3,
                        child: FilledButton.icon(
                          style: FilledButton.styleFrom(
                            backgroundColor: const Color(0xFF10B981),
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          onPressed: () =>
                              runGenerate(ctx, setLocal, append: false),
                          icon:
                              const Icon(Icons.auto_awesome_rounded, size: 17),
                          label: Text(
                            isId ? 'Generate Latar' : 'Generate',
                            style: const TextStyle(
                                fontWeight: FontWeight.w800, fontSize: 12.5),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        flex: 2,
                        child: OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            foregroundColor: const Color(0xFFF59E0B),
                            side: BorderSide(
                                color: const Color(0xFFF59E0B)
                                    .withValues(alpha: 0.6)),
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          onPressed: () =>
                              runGenerate(ctx, setLocal, append: true),
                          icon: const Icon(Icons.add_photo_alternate_rounded,
                              size: 16),
                          label: Text(
                            isId ? '+ Slide' : '+ Slide',
                            style: const TextStyle(
                                fontWeight: FontWeight.w800, fontSize: 12),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
    promptCtrl.dispose();
    urlCtrl.dispose();
  }

  Future<void> _pickBackgroundPhoto({
    bool captureCamera = false,
    bool append = false,
  }) async {
    final isId = AppState.instance.isIndonesian;
    if (kIsWeb) {
      if (captureCamera) {
        final picked = await pickImageBytesInBrowser(captureCamera: true);
        if (picked != null && mounted) {
          await _stopLiveCamera(updateUi: false);
          await _disposeNativeVideo();
          revokeMediaObjectUrlInBrowser(_uploadedVideoUrl);
          setState(() {
            if (!append) _bgPhotos.clear();
            _bgPhotos.add(picked.bytes);
            _activePhotoIdx = _bgPhotos.length - 1;
            _uploadedVideoUrl = null;
            _liveCameraActive = false;
          });
        }
      } else {
        final pickedList = await pickMultipleImagesInBrowser();
        if (pickedList.isNotEmpty && mounted) {
          await _stopLiveCamera(updateUi: false);
          await _disposeNativeVideo();
          revokeMediaObjectUrlInBrowser(_uploadedVideoUrl);
          setState(() {
            if (!append) _bgPhotos.clear();
            for (final p in pickedList) {
              if (_bgPhotos.length < 12) _bgPhotos.add(p.bytes);
            }
            _activePhotoIdx = 0;
            _uploadedVideoUrl = null;
            _liveCameraActive = false;
          });
        }
      }
      return;
    }
    try {
      if (captureCamera) {
        final xfile = await _imagePicker.pickImage(
          source: ImageSource.camera,
          imageQuality: 92,
        );
        if (xfile == null || !mounted) return;
        final bytes = await xfile.readAsBytes();
        await _stopLiveCamera(updateUi: false);
        await _disposeNativeVideo();
        setState(() {
          if (!append) _bgPhotos.clear();
          _bgPhotos.add(bytes);
          _activePhotoIdx = _bgPhotos.length - 1;
          _uploadedVideoUrl = null;
          _liveCameraActive = false;
        });
      } else {
        final xfiles = await _imagePicker.pickMultiImage(imageQuality: 92);
        if (xfiles.isEmpty || !mounted) return;
        final loaded = <Uint8List>[];
        for (final xf in xfiles.take(12)) {
          loaded.add(await xf.readAsBytes());
        }
        if (!mounted || loaded.isEmpty) return;
        await _stopLiveCamera(updateUi: false);
        await _disposeNativeVideo();
        setState(() {
          if (!append) _bgPhotos.clear();
          for (final b in loaded) {
            if (_bgPhotos.length < 12) _bgPhotos.add(b);
          }
          _activePhotoIdx = 0;
          _uploadedVideoUrl = null;
          _liveCameraActive = false;
        });
      }
    } catch (e) {
      _showSnack(isId ? 'Gagal memilih foto: $e' : 'Failed to pick photo: $e');
    }
  }

  Future<void> _pickVideoBackground() async {
    final isId = AppState.instance.isIndonesian;
    if (kIsWeb) {
      final picked = await pickVideoBackgroundInBrowser();
      if (picked != null && mounted) {
        await _stopLiveCamera(updateUi: false);
        revokeMediaObjectUrlInBrowser(_uploadedVideoUrl);
        setState(() {
          _uploadedVideoUrl = picked.objectUrl;
          _bgPhotos.clear();
          _activePhotoIdx = 0;
          _liveCameraActive = false;
        });
      }
      return;
    }
    try {
      final xfile = await _imagePicker.pickVideo(source: ImageSource.gallery);
      if (xfile == null || !mounted) return;
      await _stopLiveCamera(updateUi: false);
      await _disposeNativeVideo();
      final vCtrl = VideoPlayerController.file(io.File(xfile.path));
      await vCtrl.initialize();
      await vCtrl.setLooping(true);
      await vCtrl.setVolume(0.0);
      await vCtrl.play();
      if (!mounted) {
        await vCtrl.dispose();
        return;
      }
      setState(() {
        _nativeVideoCtrl = vCtrl;
        _bgPhotos.clear();
        _activePhotoIdx = 0;
        _liveCameraActive = false;
      });
    } catch (e) {
      _showSnack(isId ? 'Gagal memuat video: $e' : 'Failed to load video: $e');
    }
  }

  Future<void> _startLiveCamera({bool? front}) async {
    if (_liveCameraStarting) return;
    final bool useFront = front ?? _liveCameraFront;
    setState(() => _liveCameraStarting = true);
    try {
      await _stopLiveCamera(fromDispose: false, updateUi: false);
      await _disposeNativeVideo();
      final renderer = rtc.RTCVideoRenderer();
      await renderer.initialize();
      final stream = await rtc.navigator.mediaDevices.getUserMedia({
        'audio': false,
        'video': {
          'facingMode': useFront ? 'user' : 'environment',
          'width': {'ideal': 720},
          'height': {'ideal': 1280},
        },
      });
      if (!mounted) {
        for (final t in stream.getTracks()) {
          await t.stop();
        }
        await stream.dispose();
        await renderer.dispose();
        return;
      }
      renderer.srcObject = stream;
      revokeMediaObjectUrlInBrowser(_uploadedVideoUrl);
      setState(() {
        _cameraRenderer = renderer;
        _cameraStream = stream;
        _liveCameraFront = useFront;
        _liveCameraActive = true;
        _liveCameraStarting = false;
        _bgPhotos.clear();
        _activePhotoIdx = 0;
        _uploadedVideoUrl = null;
      });
    } catch (e) {
      if (mounted) {
        setState(() => _liveCameraStarting = false);
        _showSnack(AppState.instance.isIndonesian
            ? 'Gagal membuka kamera: $e'
            : 'Failed to open camera: $e');
      }
    }
  }

  Future<void> _stopLiveCamera({
    bool fromDispose = false,
    bool updateUi = true,
  }) async {
    final stream = _cameraStream;
    _cameraStream = null;
    if (stream != null) {
      for (final t in stream.getTracks()) {
        try {
          await t.stop();
        } catch (_) {}
      }
      try {
        await stream.dispose();
      } catch (_) {}
    }
    final renderer = _cameraRenderer;
    _cameraRenderer = null;
    if (renderer != null) {
      try {
        renderer.srcObject = null;
        await renderer.dispose();
      } catch (_) {}
    }
    if (!fromDispose && updateUi && mounted) {
      setState(() {
        _liveCameraActive = false;
        _liveCameraStarting = false;
      });
    }
  }

  // ── Audio Playback & Word Backlight Sync ──

  void _advancePhotoSlideIfNeeded({bool ayahChanged = false}) {
    if (_bgPhotos.length <= 1) return;
    if (_slideIntervalSec == 0) {
      if (ayahChanged) {
        _activePhotoIdx = (_activePhotoIdx + 1) % _bgPhotos.length;
        _slideStopwatch
          ..reset()
          ..start();
      }
    } else if (_slideStopwatch.elapsedMilliseconds >=
        _slideIntervalSec * 1000) {
      _activePhotoIdx = (_activePhotoIdx + 1) % _bgPhotos.length;
      _slideStopwatch
        ..reset()
        ..start();
    }
  }

  void _syncActiveWordFromPlayback() {
    if (!_isPreviewPlaying) return;
    _advancePhotoSlideIfNeeded();
    if (_audioSource == _ReelAudioSource.qori) {
      final audio = QuranAudioService.instance;
      final bool isLoading = audio.isBuffering || audio.isPreparingNewTrack;
      final bool isActuallyPlaying =
          audio.isPlaying || audio.isPlayingNotifier.value;

      if (isActuallyPlaying) {
        if (!_qoriHasStartedPlaying) {
          _qoriHasStartedPlaying = true;
          _qoriWaitStopwatch.stop();
          _qoriAyahStopwatch
            ..reset()
            ..start();
        }
        // Gapless auto-next sync: follow VerseAudioPlayer's live Surah & Ayah!
        final int? pSurah = audio.activeSurah;
        final int? pAyah = audio.activeAyah;
        if (pSurah != null && pSurah != _surah) {
          // Player moved past the end of the selected Surah.
          _stopPreview();
          return;
        }
        if (pSurah == _surah && pAyah != null) {
          if (pAyah > _endAyah) {
            // Reached past the requested end ayah cleanly.
            _stopPreview();
            return;
          }
          if (pAyah != _activeAyah) {
            _activeAyah = pAyah;
            _activeWordIdx = audio.activeWordIndex ?? 0;
            _qoriAyahStopwatch
              ..reset()
              ..start();
            _advancePhotoSlideIfNeeded(ayahChanged: true);
          }
        }
      } else if (isLoading) {
        // Still downloading/buffering MP3 — never stop or skip early.
        return;
      } else {
        // Audio is neither playing nor buffering.
        // Only advance/stop if this ayah actually played and finished,
        // OR if loading timed out after 15 seconds.
        final bool finishedNormally =
            _qoriHasStartedPlaying && _qoriAyahStopwatch.elapsedMilliseconds > 250;
        final bool loadTimedOut =
            !_qoriHasStartedPlaying && _qoriWaitStopwatch.elapsedMilliseconds > 15000;
        if (finishedNormally || loadTimedOut) {
          if (_activeAyah < _endAyah && finishedNormally) {
            // Fallback manual advance in case platform player didn't auto-advance.
            _activeAyah++;
            _activeWordIdx = 0;
            _qoriHasStartedPlaying = false;
            _qoriAyahStopwatch
              ..stop()
              ..reset();
            _qoriWaitStopwatch
              ..reset()
              ..start();
            unawaited(audio.play(
              surah: _surah,
              ayah: _activeAyah,
              continuous: true,
              modeOverride: _qoriPlaybackMode,
            ));
          } else {
            _stopPreview();
          }
        }
        return;
      }

      _isPlayingTranslationNow =
          audio.isPlayingTranslationSegmentNotifier.value;
      if (_isPlayingTranslationNow) {
        // Spotlight stays on the translation subtitle while Indonesian audio plays
        return;
      }

      final verse = _repo.getVerse(_surah, _activeAyah);
      if (verse == null || verse.uthmaniWords.isEmpty) return;
      final int maxWordIdx = verse.uthmaniWords.length - 1;

      // Primary sync: use VerseAudioPlayer's real playback word cursor directly.
      final int? playerWord =
          (audio.activeSurah == _surah && audio.activeAyah == _activeAyah)
              ? audio.activeWordIndex
              : null;
      final int posMs = _qoriAyahStopwatch.elapsedMilliseconds;

      if (playerWord != null && (playerWord > 0 || posMs < 1400)) {
        _activeWordIdx = playerWord.clamp(0, maxWordIdx);
        return;
      }

      // Fallback sync if activeWordIndex is unavailable or stuck at 0 while playing:
      final timing =
          QuranTimingService.instance.getCachedAyahTiming(_surah, _activeAyah);
      if (timing != null && timing.words.isNotEmpty) {
        final int? timedIdx = timing.getWordIndexAtMs(posMs);
        if (timedIdx != null) {
          _activeWordIdx = timedIdx.clamp(0, maxWordIdx);
          return;
        }
      }
      final estDurMs = math.max(2500, verse.uthmaniWords.length * 750);
      final frac = (posMs / estDurMs).clamp(0.0, 0.999);
      _activeWordIdx =
          (frac * verse.uthmaniWords.length).floor().clamp(0, maxWordIdx);
    } else {
      final synth = MaqamToneSynthesizer.instance;
      if (synth.isPlaying) {
        _studioHasStartedPlaying = true;
      } else {
        if (_studioHasStartedPlaying ||
            _qoriWaitStopwatch.elapsedMilliseconds > 4000) {
          _stopPreview();
        }
        return;
      }
      _playbackFrac = synth.playbackProgressNotifier.value.clamp(0.0, 1.0);
      final allWords = <({int ayah, int wordIdx})>[];
      for (int a = _startAyah; a <= _endAyah; a++) {
        final v = _repo.getVerse(_surah, a);
        if (v == null) continue;
        for (int w = 0; w < v.uthmaniWords.length; w++) {
          allWords.add((ayah: a, wordIdx: w));
        }
      }
        if (allWords.isNotEmpty) {
        final idx = (_playbackFrac * allWords.length)
            .floor()
            .clamp(0, allWords.length - 1);
        final int prevA = _activeAyah;
        _activeAyah = allWords[idx].ayah;
        _activeWordIdx = allWords[idx].wordIdx;
        if (_activeAyah != prevA) {
          _advancePhotoSlideIfNeeded(ayahChanged: true);
        }
      }
    }
  }

  Future<void> _startPreview() async {
    await QuranAudioService.instance.stop();
    await MaqamToneSynthesizer.instance.stop();

    _qoriHasStartedPlaying = false;
    _studioHasStartedPlaying = false;
    _isPlayingTranslationNow = false;
    _qoriAyahStopwatch
      ..stop()
      ..reset();
    _qoriWaitStopwatch
      ..reset()
      ..start();
    _slideStopwatch
      ..reset()
      ..start();

    setState(() {
      _activeAyah = _startAyah;
      _activeWordIdx = 0;
      _activePhotoIdx = 0;
      _playbackFrac = 0.0;
      _isPreviewPlaying = true;
    });

    if (_animTicker != null && !_animTicker!.isActive) {
      _animTicker!.start();
    }

    if (_audioSource == _ReelAudioSource.qori) {
      final audio = QuranAudioService.instance;
      if (audio.loopConfig.enabled) {
        audio.clearLoop();
      }
      if (_qoriPlaybackMode != QuranAudioPlaybackMode.arabicOnly &&
          !_showTranslationSubtitle) {
        setState(() => _showTranslationSubtitle = true);
      }
      await audio.setQari(_selectedQari);
      await audio.setPlaybackSpeed(_qoriSpeed);
      await audio.play(
        surah: _surah,
        ayah: _activeAyah,
        continuous: true,
        modeOverride: _qoriPlaybackMode,
      );
    } else {
      if (_studioWavBytes == null || _studioWavBytes!.isEmpty) {
        _showSnack(AppState.instance.isIndonesian
            ? 'Belum ada audio Practice Studio. Rekam/upload dulu di Practice Studio.'
            : 'No Practice Studio audio yet. Record or upload in Practice Studio first.');
        _stopPreview();
        return;
      }
      await MaqamToneSynthesizer.instance
          .playWavBytes(_studioWavBytes!, volume: 0.95);
    }
  }

  void _stopPreview({bool allowAutoFinishRecord = true}) {
    _animTicker?.stop();
    _qoriAyahStopwatch.stop();
    _qoriWaitStopwatch.stop();
    _slideStopwatch.stop();
    _qoriHasStartedPlaying = false;
    _studioHasStartedPlaying = false;
    _isPlayingTranslationNow = false;
    unawaited(QuranAudioService.instance.stop());
    unawaited(MaqamToneSynthesizer.instance.stop());
    if (mounted) setState(() => _isPreviewPlaying = false);
    if (allowAutoFinishRecord && _isRecordingVideo && !_autoStopInFlight) {
      _autoStopInFlight = true;
      Future<void>.delayed(const Duration(milliseconds: 650), () {
        if (mounted && _isRecordingVideo) {
          unawaited(_toggleRecordVideo9x16());
        }
        _autoStopInFlight = false;
      });
    }
  }

  // ── Recording (with IG 3..2..1 Countdown, Auto-Stop & MP4 Export) ──

  String _buildAutoCaption() {
    final surahName = QuranMetadata.getSurahNameArabic(_surah);
    final trans = QuranTranslationService.instance
        .getCachedTranslation(_surah, _startAyah);
    final quote = (trans != null && trans.isNotEmpty)
        ? '\n"${trans.length > 140 ? '${trans.substring(0, 140)}...' : trans}"'
        : '';
    final qari = _audioSource == _ReelAudioSource.qori
        ? '\n🎙️ ${_selectedQari.name}'
        : '';
    return '📖 $surahName ($_surah:$_startAyah–$_endAyah)$quote$qari\n\n#MIQRO #AlQuran #Murottal #Tilawah #Tadabbur #Reels #Shorts';
  }

  Future<void> _showSavedMp4Dialog(SavedScreenRecording saved) async {
    if (!mounted) return;
    final isId = AppState.instance.isIndonesian;
    final caption = _buildAutoCaption();
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xFF0E1B16),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 16, 18, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: const Color(0xFF10B981).withValues(alpha: 0.18),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(Icons.check_circle_rounded,
                        color: Color(0xFF10B981), size: 26),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          isId
                              ? 'Video MP4 9:16 Selesai!'
                              : '9:16 MP4 Video Ready!',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 16,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                        Text(
                          saved.fileName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Color(0xFF94A3B8),
                            fontSize: 11.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFF10B981),
                  padding: const EdgeInsets.symmetric(vertical: 13),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                onPressed: () async {
                  Navigator.pop(ctx);
                  try {
                    await SharePlus.instance.share(
                      ShareParams(
                        files: [
                          XFile(saved.filePath, mimeType: 'video/mp4'),
                        ],
                        text: caption,
                      ),
                    );
                  } catch (e) {
                    _showSnack(isId
                        ? 'Gagal membagikan video: $e'
                        : 'Share failed: $e');
                  }
                },
                icon: const Icon(Icons.share_rounded, size: 18),
                label: Text(
                  isId
                      ? 'Bagikan Video .MP4 (TikTok / Reels / Shorts / WA)'
                      : 'Share .MP4 Video (TikTok / Reels / Shorts)',
                  style: const TextStyle(
                      fontWeight: FontWeight.w800, fontSize: 13),
                ),
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: const Color(0xFFF59E0B),
                  side: BorderSide(
                      color: const Color(0xFFF59E0B).withValues(alpha: 0.5)),
                  padding: const EdgeInsets.symmetric(vertical: 11),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                onPressed: () async {
                  await Clipboard.setData(ClipboardData(text: caption));
                  if (ctx.mounted) Navigator.pop(ctx);
                  _showSnack(isId
                      ? 'Caption & Hashtag disalin! Siap tempel di TikTok / IG Reels.'
                      : 'Caption & Hashtags copied! Ready to paste.');
                },
                icon: const Icon(Icons.copy_rounded, size: 16),
                label: Text(
                  isId
                      ? 'Salin Caption & Hashtag Otomatis'
                      : 'Copy Auto Caption & Hashtags',
                  style: const TextStyle(
                      fontWeight: FontWeight.w800, fontSize: 12.5),
                ),
              ),
              const SizedBox(height: 6),
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: Text(
                  isId ? 'Tutup' : 'Close',
                  style: const TextStyle(color: Colors.white60),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _toggleRecordVideo9x16() async {
    final isId = AppState.instance.isIndonesian;
    if (_isRecordingVideo) {
      setState(() {
        _isRecordingVideo = false;
        _drawerOpen = true;
      });
      _stopPreview(allowAutoFinishRecord: false);
      if (kIsWeb) {
        final handle = _webVideoCapture;
        final bytes = await handle?.stop();
        if (bytes != null && bytes.isNotEmpty) {
          final ext = handle?.fileExtension ?? 'mp4';
          final mime = handle?.mimeType ?? 'video/mp4';
          final fileName = 'MI-QRO_Reels_${_surah}_$_startAyah.$ext';
          downloadMediaBytesInBrowser(bytes, fileName, mimeType: mime);
          _showSnack(isId
              ? 'Video 9:16 tersimpan ($fileName) — siap upload ke Reels / TikTok / Shorts!'
              : '9:16 video saved ($fileName) — ready for Reels / TikTok / Shorts!');
        }
      } else {
        await ScreenRecordingService.instance.stopRecording();
        await Future<void>.delayed(const Duration(milliseconds: 350));
        final saved =
            ScreenRecordingService.instance.latestCompletedNotifier.value;
        if (saved != null && saved.filePath.isNotEmpty) {
          unawaited(_showSavedMp4Dialog(saved));
        } else {
          _showSnack(isId
              ? 'Video .MP4 9:16 tersimpan! Buka Rekam/Live untuk bagikan.'
              : '9:16 .MP4 video saved! Open Record/Live to share.');
        }
      }
      return;
    }

    // Optional Instagram-style countdown (3s / 5s)
    if (_countdownSec > 0) {
      setState(() => _drawerOpen = false);
      for (int c = _countdownSec; c >= 1; c--) {
        if (!mounted) return;
        setState(() => _activeCountdown = c);
        await Future<void>.delayed(const Duration(seconds: 1));
      }
      if (!mounted) return;
      setState(() => _activeCountdown = 0);
    }

    if (kIsWeb) {
      _webVideoCapture?.dispose();
      _webVideoCapture = createWebVideoCaptureHandle();
      final ok = await _webVideoCapture!.start();
      if (!ok) {
        _showSnack(_webVideoCapture?.lastError ??
            (isId
                ? 'Pilih tab ini & centang "Share tab audio" untuk merekam Reels 9:16.'
                : 'Select this tab & check "Share tab audio" to record 9:16 Reels.'));
        return;
      }
      setState(() {
        _isRecordingVideo = true;
        _drawerOpen = false;
      });
      await _startPreview();
    } else {
      final ok = await ScreenRecordingService.instance.startRecording(
        surah: _surah,
        ayah: _startAyah,
        surahName: QuranMetadata.getSurahNameArabic(_surah),
        isExternalMicActive: false,
        isMaglis: false,
      );
      if (!ok) {
        _showSnack(isId
            ? 'Izin rekam layar diperlukan untuk merekam video 9:16.'
            : 'Screen recording permission is required for 9:16 video.');
        return;
      }
      setState(() {
        _isRecordingVideo = true;
        _drawerOpen = false;
      });
      await _startPreview();
    }
  }

  Future<void> _exportAndSharePoster9x16() async {
    if (_isExportingImage) return;
    setState(() => _isExportingImage = true);
    final isId = AppState.instance.isIndonesian;
    try {
      final boundary = _canvasBoundaryKey.currentContext?.findRenderObject()
          as RenderRepaintBoundary?;
      if (boundary == null) return;
      final ui.Image img = await boundary.toImage(pixelRatio: 3.0);
      final byteData = await img.toByteData(format: ui.ImageByteFormat.png);
      if (byteData == null) return;
      final bytes = byteData.buffer.asUint8List();
      final String surahName = QuranMetadata.getSurahNameArabic(_surah);
      final String fileName = 'MI-QRO_Reels_${_surah}_$_startAyah.png';

      if (kIsWeb) {
        downloadMediaBytesInBrowser(bytes, fileName, mimeType: 'image/png');
        _showSnack(isId
            ? 'Poster 9:16 diunduh ($fileName) — siap upload ke IG / TikTok / Shorts!'
            : '9:16 Poster downloaded ($fileName)!');
      } else {
        await SharePlus.instance.share(
          ShareParams(
            files: [XFile.fromData(bytes, name: fileName, mimeType: 'image/png')],
            text:
                'MI-QRO Murottal • $surahName ($_surah:$_startAyah–$_endAyah) #MIQRO #AlQuran #Reels',
          ),
        );
      }
    } catch (e) {
      _showSnack(isId ? 'Gagal ekspor poster: $e' : 'Export failed: $e');
    } finally {
      if (mounted) setState(() => _isExportingImage = false);
    }
  }

  Future<void> _openThemeSearch() async {
    await DialogService.showTranslationSearch(
      context,
      onSelectVerse: (surah, ayah) {
        _stopPreview();
        final int maxA = QuranMetadata.getAyahCount(surah);
        final int autoEnd = math.min(maxA, ayah + 2);
        setState(() {
          _surah = surah;
          _startAyah = ayah;
          _endAyah = autoEnd;
          _activeAyah = ayah;
          _activeWordIdx = 0;
          _drawerOpen = true;
          _drawerTab = _ReelDrawerTab.backdrop;
        });
        unawaited(_loadSurahAndTiming(surah));
        final isId = AppState.instance.isIndonesian;
        final name = QuranMetadata.getSurahNameArabic(surah);
        _showSnack(isId
            ? 'Ayat tema dipilih: $name ($surah:$ayah) — silakan atur latar 9:16!'
            : 'Theme ayah selected: $name ($surah:$ayah) — customize your 9:16 backdrop!');
      },
    );
  }

  Future<void> _pickLocalAudioFile() async {
    if (_isImportingAudioFile) return;
    final isId = AppState.instance.isIndonesian;
    setState(() {
      _isImportingAudioFile = true;
      _audioImportProgress = 0.12;
      _audioImportStatus = isId
          ? 'Memilih file audio (MP3 / WAV / M4A)...'
          : 'Picking audio file (MP3 / WAV / M4A)...';
    });
    try {
      final imported = await pickAndDecodeAudioFile16kHz(
        onProgress: (p, statusId, statusEn) {
          if (!mounted) return;
          setState(() {
            _audioImportProgress = p.clamp(0.05, 0.95);
            _audioImportStatus = isId ? statusId : statusEn;
          });
        },
      );
      if (!mounted) return;
      if (imported == null || imported.samples16kHz.isEmpty) {
        setState(() => _isImportingAudioFile = false);
        return;
      }
      final pcm16 = Int16List(imported.samples16kHz.length);
      for (int i = 0; i < imported.samples16kHz.length; i++) {
        pcm16[i] =
            (imported.samples16kHz[i].clamp(-1.0, 1.0) * 32767.0).round();
      }
      final wav = MaqamToneSynthesizer.encodeWavMono16(
        pcm16,
        sampleRate: 16000,
      );
      if (wav.isEmpty) {
        setState(() => _isImportingAudioFile = false);
        return;
      }
      _stopPreview();
      setState(() {
        _studioWavBytes = wav;
        _studioAudioLabel = imported.fileName;
        _audioSource = _ReelAudioSource.practiceStudio;
        _isImportingAudioFile = false;
        _audioImportProgress = 1.0;
      });
      _showSnack(isId
          ? 'Audio dimuat: ${imported.fileName} (${imported.durationSec.toStringAsFixed(1)}d) — siap diputar & direkam!'
          : 'Audio loaded: ${imported.fileName} (${imported.durationSec.toStringAsFixed(1)}s) — ready!');
    } catch (e) {
      if (mounted) {
        setState(() => _isImportingAudioFile = false);
        _showSnack(
            isId ? 'Gagal memuat file audio: $e' : 'Failed to load audio: $e');
      }
    }
  }

  Future<void> _showCustomTextDialog({_ReelCustomText? existing}) async {
    final isId = AppState.instance.isIndonesian;
    final textCtrl = TextEditingController(text: existing?.text ?? '');
    _CustomTextStyle style = existing?.style ?? _CustomTextStyle.glassPill;
    Color color = existing?.color ?? Colors.white;
    double fontSize = existing?.fontSize ?? 18.0;
    double rotationDeg = existing?.rotationDeg ?? 0.0;
    const palette = <Color>[
      Colors.white,
      Color(0xFFF59E0B),
      Color(0xFF10B981),
      Color(0xFF38BDF8),
      Color(0xFFEC4899),
    ];

    final res = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          backgroundColor: const Color(0xFF0E1B16),
          title: Text(
            existing == null
                ? (isId ? 'Tambah Teks di Foto' : 'Add Text Overlay')
                : (isId ? 'Edit Teks & Gaya' : 'Edit Text & Style'),
            style: const TextStyle(
              color: Colors.white,
              fontSize: 15.5,
              fontWeight: FontWeight.w800,
            ),
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  controller: textCtrl,
                  autofocus: true,
                  maxLines: 2,
                  style: const TextStyle(color: Colors.white, fontSize: 14),
                  decoration: InputDecoration(
                    hintText: isId
                        ? 'Contoh: Obat Hati Gelisah • @akun_anda'
                        : 'e.g. Peace for the Heart • @your_handle',
                    hintStyle: const TextStyle(color: Color(0xFF64748B)),
                    filled: true,
                    fillColor: const Color(0xFF13261F),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: const BorderSide(color: Color(0xFF234136)),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  isId ? 'Gaya Teks:' : 'Text Style:',
                  style:
                      const TextStyle(color: Color(0xFF94A3B8), fontSize: 11.5),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final s in _CustomTextStyle.values)
                      ChoiceChip(
                        label: Text(
                          switch (s) {
                            _CustomTextStyle.classic =>
                              isId ? 'Klasik' : 'Classic',
                            _CustomTextStyle.glassPill => 'Glass Pill',
                            _CustomTextStyle.neonGlow => 'Neon Glow',
                            _CustomTextStyle.boldBox => 'Bold Box',
                          },
                          style: const TextStyle(fontSize: 11),
                        ),
                        selected: style == s,
                        selectedColor: const Color(0xFF10B981),
                        onSelected: (_) => setLocal(() => style = s),
                      ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Text(
                      isId ? 'Warna:' : 'Color:',
                      style: const TextStyle(
                          color: Color(0xFF94A3B8), fontSize: 11.5),
                    ),
                    const SizedBox(width: 8),
                    for (final c in palette)
                      GestureDetector(
                        onTap: () => setLocal(() => color = c),
                        child: Container(
                          width: 24,
                          height: 24,
                          margin: const EdgeInsets.only(right: 8),
                          decoration: BoxDecoration(
                            color: c,
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: color == c
                                  ? Colors.white
                                  : Colors.transparent,
                              width: 2.5,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Text(
                      isId ? 'Ukuran:' : 'Size:',
                      style: const TextStyle(
                          color: Color(0xFF94A3B8), fontSize: 11.5),
                    ),
                    Expanded(
                      child: Slider(
                        value: fontSize,
                        min: 12,
                        max: 32,
                        activeColor: const Color(0xFF10B981),
                        onChanged: (v) => setLocal(() => fontSize = v),
                      ),
                    ),
                    Text('${fontSize.round()}',
                        style: const TextStyle(
                            color: Colors.white70, fontSize: 11)),
                  ],
                ),
                Row(
                  children: [
                    Text(
                      isId ? 'Putar:' : 'Rotate:',
                      style: const TextStyle(
                          color: Color(0xFF94A3B8), fontSize: 11.5),
                    ),
                    Expanded(
                      child: Slider(
                        value: rotationDeg,
                        min: -30,
                        max: 30,
                        activeColor: const Color(0xFF38BDF8),
                        onChanged: (v) => setLocal(() => rotationDeg = v),
                      ),
                    ),
                    Text('${rotationDeg.round()}°',
                        style: const TextStyle(
                            color: Colors.white70, fontSize: 11)),
                  ],
                ),
                Text(
                  isId
                      ? 'Tip: Geser teks langsung di atas foto untuk atur posisinya.'
                      : 'Tip: Drag the text directly on the photo to position it.',
                  style:
                      const TextStyle(color: Color(0xFF64748B), fontSize: 11),
                ),
              ],
            ),
          ),
          actions: [
            if (existing != null)
              TextButton(
                onPressed: () => Navigator.pop(ctx, 'delete'),
                child: Text(
                  isId ? 'Hapus' : 'Delete',
                  style: const TextStyle(color: Color(0xFFEF4444)),
                ),
              ),
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(isId ? 'Batal' : 'Cancel'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFF10B981),
              ),
              onPressed: () => Navigator.pop(ctx, 'save'),
              child: Text(isId ? 'Simpan' : 'Save'),
            ),
          ],
        ),
      ),
    );

    if (!mounted) return;
    if (res == 'delete' && existing != null) {
      setState(() => _customTexts.removeWhere((t) => t.id == existing.id));
    } else if (res == 'save') {
      final clean = textCtrl.text.trim();
      if (clean.isEmpty) return;
      setState(() {
        if (existing != null) {
          existing.text = clean;
          existing.style = style;
          existing.color = color;
          existing.fontSize = fontSize;
          existing.rotationDeg = rotationDeg;
        } else {
          _customTexts.add(
            _ReelCustomText(
              id: 'txt_${DateTime.now().microsecondsSinceEpoch}',
              text: clean,
              normX: 0.5,
              normY: (0.18 + (_customTexts.length * 0.08)).clamp(0.14, 0.78),
              fontSize: fontSize,
              rotationDeg: rotationDeg,
              color: color,
              style: style,
            ),
          );
        }
      });
    }
    textCtrl.dispose();
  }

  Future<void> _showStickerPickerSheet() async {
    final isId = AppState.instance.isIndonesian;
    final now = DateTime.now();
    const monthsId = [
      'Jan', 'Feb', 'Mar', 'Apr', 'Mei', 'Jun',
      'Jul', 'Agu', 'Sep', 'Okt', 'Nov', 'Des',
    ];
    final dateBadge = '📅 ${now.day} ${monthsId[now.month - 1]} ${now.year}';
    final stickers = <({String text, Color color, _CustomTextStyle style, double size})>[
      (text: 'بِسْمِ اللَّهِ', color: const Color(0xFFF59E0B), style: _CustomTextStyle.neonGlow, size: 22),
      (text: 'مَا شَاءَ اللَّهُ', color: const Color(0xFF10B981), style: _CustomTextStyle.glassPill, size: 20),
      (text: 'سُبْحَانَ اللَّهِ', color: const Color(0xFF38BDF8), style: _CustomTextStyle.glassPill, size: 20),
      (text: 'الْحَمْدُ لِلَّهِ', color: const Color(0xFFF59E0B), style: _CustomTextStyle.glassPill, size: 20),
      (text: 'اللَّهُ أَكْبَرُ', color: Colors.white, style: _CustomTextStyle.neonGlow, size: 20),
      (text: '🌙 Jum\'at Berkah', color: const Color(0xFFF59E0B), style: _CustomTextStyle.glassPill, size: 15),
      (text: '🌅 Refleksi Subuh', color: const Color(0xFF38BDF8), style: _CustomTextStyle.glassPill, size: 15),
      (text: '📍 Makkah', color: Colors.white, style: _CustomTextStyle.glassPill, size: 14),
      (text: '📍 Masjid Nabawi', color: const Color(0xFF10B981), style: _CustomTextStyle.glassPill, size: 14),
      (text: '🤲 Doa Harian', color: const Color(0xFFEC4899), style: _CustomTextStyle.glassPill, size: 14),
      (text: '🕌 Malam Tenang', color: Colors.white, style: _CustomTextStyle.glassPill, size: 14),
      (text: dateBadge, color: Colors.white, style: _CustomTextStyle.boldBox, size: 13),
    ];

    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xFF0E1B16),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                isId
                    ? '✨ Stiker Islami & Tanggal (Geser di Foto)'
                    : '✨ Islamic Stickers & Date (Drag on Photo)',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 15,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: stickers.map((s) {
                  return GestureDetector(
                    onTap: () {
                      Navigator.pop(ctx);
                      setState(() {
                        _customTexts.add(
                          _ReelCustomText(
                            id: 'stk_${DateTime.now().microsecondsSinceEpoch}',
                            text: s.text,
                            normX: 0.5,
                            normY: (0.16 + (_customTexts.length * 0.08))
                                .clamp(0.14, 0.78),
                            fontSize: s.size,
                            color: s.color,
                            style: s.style,
                          ),
                        );
                      });
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 8),
                      decoration: BoxDecoration(
                        color: s.color.withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(12),
                        border:
                            Border.all(color: s.color.withValues(alpha: 0.5)),
                      ),
                      child: Text(
                        s.text,
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 13,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  );
                }).toList(),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildStyledCustomTextWidget(_ReelCustomText item) {
    final baseStyle = TextStyle(
      color: item.style == _CustomTextStyle.boldBox ? Colors.black : item.color,
      fontSize: item.fontSize,
      fontWeight: FontWeight.w800,
      height: 1.25,
      shadows: item.style == _CustomTextStyle.neonGlow
          ? [
              Shadow(color: item.color, blurRadius: 16),
              Shadow(color: item.color.withValues(alpha: 0.8), blurRadius: 6),
            ]
          : item.style == _CustomTextStyle.classic
              ? const [
                  Shadow(
                      color: Colors.black87,
                      blurRadius: 10,
                      offset: Offset(0, 2)),
                ]
              : null,
    );

    final BoxDecoration? deco = switch (item.style) {
      _CustomTextStyle.classic => null,
      _CustomTextStyle.glassPill => BoxDecoration(
          color: Colors.black.withValues(alpha: 0.45),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: item.color.withValues(alpha: 0.6)),
        ),
      _CustomTextStyle.neonGlow => BoxDecoration(
          color: Colors.black.withValues(alpha: 0.25),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: item.color.withValues(alpha: 0.85)),
          boxShadow: [
            BoxShadow(
                color: item.color.withValues(alpha: 0.45), blurRadius: 16),
          ],
        ),
      _CustomTextStyle.boldBox => BoxDecoration(
          color: item.color,
          borderRadius: BorderRadius.circular(10),
          boxShadow: [
            BoxShadow(
                color: Colors.black.withValues(alpha: 0.35), blurRadius: 10),
          ],
        ),
    };

    return Container(
      padding: deco != null
          ? const EdgeInsets.symmetric(horizontal: 12, vertical: 6)
          : const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
      decoration: deco,
      child: Text(
        item.text,
        textAlign: TextAlign.center,
        style: baseStyle,
      ),
    );
  }

  Future<void> _pickSurahRangeDialog() async {
    final isId = AppState.instance.isIndonesian;
    int tempSurah = _surah;
    int tempStart = _startAyah;
    int tempEnd = _endAyah;
    final picked = await showDialog<({int surah, int start, int end})>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) {
          final maxA = QuranMetadata.getAyahCount(tempSurah);
          if (tempStart > maxA) tempStart = 1;
          if (tempEnd > maxA) tempEnd = maxA;
          if (tempEnd < tempStart) tempEnd = tempStart;
          return AlertDialog(
            backgroundColor: const Color(0xFF0E1B16),
            title: Text(
              isId ? 'Pilih Surah & Ayat Reels' : 'Select Surah & Ayah Range',
              style: const TextStyle(
                  color: Colors.white,
                  fontSize: 15.5,
                  fontWeight: FontWeight.w800),
            ),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<int>(
                  initialValue: tempSurah,
                  dropdownColor: const Color(0xFF13261F),
                  style: const TextStyle(color: Colors.white, fontSize: 13),
                  decoration: InputDecoration(
                    labelText: 'Surah',
                    labelStyle: const TextStyle(color: Color(0xFF94A3B8)),
                    enabledBorder: OutlineInputBorder(
                      borderSide: const BorderSide(color: Color(0xFF234136)),
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  items: List.generate(114, (i) {
                    final s = i + 1;
                    return DropdownMenuItem(
                      value: s,
                      child: Text('$s. ${QuranMetadata.getSurahNameArabic(s)}'),
                    );
                  }),
                  onChanged: (v) {
                    if (v != null) {
                      setLocal(() {
                        tempSurah = v;
                        tempStart = 1;
                        tempEnd = math.min(QuranMetadata.getAyahCount(v), 3);
                      });
                    }
                  },
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: DropdownButtonFormField<int>(
                        initialValue: tempStart,
                        dropdownColor: const Color(0xFF13261F),
                        style:
                            const TextStyle(color: Colors.white, fontSize: 13),
                        decoration: InputDecoration(
                          labelText: isId ? 'Dari Ayat' : 'From',
                          labelStyle: const TextStyle(color: Color(0xFF94A3B8)),
                          enabledBorder: OutlineInputBorder(
                            borderSide:
                                const BorderSide(color: Color(0xFF234136)),
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                        items: List.generate(maxA, (i) {
                          final a = i + 1;
                          return DropdownMenuItem(
                              value: a, child: Text('Ayat $a'));
                        }),
                        onChanged: (v) {
                          if (v != null) {
                            setLocal(() {
                              tempStart = v;
                              if (tempEnd < tempStart) tempEnd = tempStart;
                            });
                          }
                        },
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: DropdownButtonFormField<int>(
                        initialValue: tempEnd,
                        dropdownColor: const Color(0xFF13261F),
                        style:
                            const TextStyle(color: Colors.white, fontSize: 13),
                        decoration: InputDecoration(
                          labelText: isId ? 'Sampai' : 'To',
                          labelStyle: const TextStyle(color: Color(0xFF94A3B8)),
                          enabledBorder: OutlineInputBorder(
                            borderSide:
                                const BorderSide(color: Color(0xFF234136)),
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                        items: List.generate(maxA - tempStart + 1, (i) {
                          final a = tempStart + i;
                          return DropdownMenuItem(
                              value: a, child: Text('Ayat $a'));
                        }),
                        onChanged: (v) {
                          if (v != null) setLocal(() => tempEnd = v);
                        },
                      ),
                    ),
                  ],
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: Text(isId ? 'Batal' : 'Cancel'),
              ),
              FilledButton(
                style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFF10B981)),
                onPressed: () => Navigator.pop(
                    ctx, (surah: tempSurah, start: tempStart, end: tempEnd)),
                child: Text(isId ? 'Terapkan' : 'Apply'),
              ),
            ],
          );
        },
      ),
    );
    if (picked != null && mounted) {
      _stopPreview();
      setState(() {
        _surah = picked.surah;
        _startAyah = picked.start;
        _endAyah = picked.end;
        _activeAyah = picked.start;
        _activeWordIdx = 0;
      });
      await _loadSurahAndTiming(_surah);
    }
  }

  void _showSnack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg), behavior: SnackBarBehavior.floating),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isId = AppState.instance.isIndonesian;
    final size = MediaQuery.sizeOf(context);
    final bool isDesktopWide = size.width >= 760;

    final Widget reelsStage = _buildInstagramReelsStage(isId: isId);

    return Scaffold(
      backgroundColor: Colors.black,
      body: isDesktopWide
          ? Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: AspectRatio(
                  aspectRatio: 9 / 16,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(26),
                    child: reelsStage,
                  ),
                ),
              ),
            )
          : reelsStage,
    );
  }

  Widget _buildInstagramReelsStage({required bool isId}) {
    const Color emerald = Color(0xFF10B981);
    const Color teal = Color(0xFF14B8A6);
    const Color cyan = Color(0xFF38BDF8);
    const Color gold = Color(0xFFF59E0B);

    final preset = _presets[_presetIdx];
    final filter = _filters[_filterIdx];
    final rq.QuranVerse? verse = _repo.getVerse(_surah, _activeAyah);
    final String surahName = QuranMetadata.getSurahNameArabic(_surah);

    Widget rawBackdrop;
    if (_liveCameraActive && _cameraRenderer != null) {
      rawBackdrop = rtc.RTCVideoView(
        _cameraRenderer!,
        objectFit: rtc.RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
        mirror: _liveCameraFront,
      );
    } else if (_nativeVideoCtrl != null &&
        _nativeVideoCtrl!.value.isInitialized) {
      rawBackdrop = FittedBox(
        fit: BoxFit.cover,
        clipBehavior: Clip.hardEdge,
        child: SizedBox(
          width: _nativeVideoCtrl!.value.size.width,
          height: _nativeVideoCtrl!.value.size.height,
          child: VideoPlayer(_nativeVideoCtrl!),
        ),
      );
    } else if (_uploadedVideoUrl != null) {
      rawBackdrop = buildWebLoopingVideoBg(_uploadedVideoUrl!);
    } else if (_bgPhotos.isNotEmpty) {
      final int safeIdx = _activePhotoIdx.clamp(0, _bgPhotos.length - 1);
      final double kbScale = _photoTransition == _PhotoTransitionType.kenBurns
          ? (1.0 +
              0.10 *
                  ((math.sin(_wavePhase * 0.12 + safeIdx) + 1.0) / 2.0))
          : 1.0;
      rawBackdrop = AnimatedSwitcher(
        duration: const Duration(milliseconds: 650),
        switchInCurve: Curves.easeOutCubic,
        switchOutCurve: Curves.easeInCubic,
        transitionBuilder: (child, anim) {
          return switch (_photoTransition) {
            _PhotoTransitionType.slide => SlideTransition(
                position: Tween<Offset>(
                  begin: const Offset(0.25, 0),
                  end: Offset.zero,
                ).animate(anim),
                child: FadeTransition(opacity: anim, child: child),
              ),
            _PhotoTransitionType.zoom => ScaleTransition(
                scale: Tween<double>(begin: 1.08, end: 1.0).animate(anim),
                child: FadeTransition(opacity: anim, child: child),
              ),
            _PhotoTransitionType.fade ||
            _PhotoTransitionType.kenBurns =>
              FadeTransition(opacity: anim, child: child),
          };
        },
        child: Transform.scale(
          key: ValueKey(
              'bg_photo_${safeIdx}_${identityHashCode(_bgPhotos[safeIdx])}'),
          scale: kbScale,
          child: SizedBox.expand(
            child: Image.memory(
              _bgPhotos[safeIdx],
              fit: BoxFit.cover,
              gaplessPlayback: true,
            ),
          ),
        ),
      );
    } else {
      rawBackdrop = Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: preset.colors,
          ),
        ),
      );
    }

    if (filter.matrix != null) {
      rawBackdrop = ColorFiltered(
        colorFilter: ColorFilter.matrix(filter.matrix!),
        child: rawBackdrop,
      );
    }
    if (_bgBlur > 0.2 && !_liveCameraActive && _uploadedVideoUrl == null) {
      rawBackdrop = ImageFiltered(
        imageFilter: ui.ImageFilter.blur(sigmaX: _bgBlur, sigmaY: _bgBlur),
        child: rawBackdrop,
      );
    }

    final MainAxisAlignment verticalAlign = switch (_textAlign) {
      _AyahVerticalAlign.top => MainAxisAlignment.start,
      _AyahVerticalAlign.center => MainAxisAlignment.center,
      _AyahVerticalAlign.bottom => MainAxisAlignment.end,
    };

    return Stack(
      fit: StackFit.expand,
      children: [
        // 1. Clean 9:16 Captureable Canvas (Backdrop + Vignette + Backlight Ayah + Visualizer)
        RepaintBoundary(
          key: _canvasBoundaryKey,
          child: Stack(
            fit: StackFit.expand,
            children: [
              rawBackdrop,
              // Cinematic dark gradient vignette
              Container(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Colors.black
                          .withValues(alpha: (_bgDim * 0.9).clamp(0.15, 0.9)),
                      Colors.black.withValues(alpha: _bgDim.clamp(0.15, 0.9)),
                      Colors.black
                          .withValues(alpha: (_bgDim * 1.15).clamp(0.25, 0.95)),
                    ],
                  ),
                ),
              ),
              // Optional Golden Sparkles / Bokeh Particles overlay
              if (_showSparkles)
                IgnorePointer(
                  child: CustomPaint(
                    painter: _GoldenSparklesPainter(phase: _wavePhase),
                  ),
                ),
              // 1-Click Reels Frame Templates (Cinema Letterbox / Gold Frame)
              if (_frameTemplate == _ReelFrameTemplate.cinema) ...[
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  height: 54,
                  child: Container(color: Colors.black),
                ),
                Positioned(
                  bottom: 0,
                  left: 0,
                  right: 0,
                  height: 54,
                  child: Container(color: Colors.black),
                ),
              ] else if (_frameTemplate == _ReelFrameTemplate.goldFrame)
                IgnorePointer(
                  child: Container(
                    margin: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(
                        color: gold.withValues(alpha: 0.65),
                        width: 1.5,
                      ),
                    ),
                  ),
                )
              else if (_frameTemplate == _ReelFrameTemplate.glassCard)
                IgnorePointer(
                  child: Center(
                    child: Container(
                      margin: const EdgeInsets.symmetric(
                          horizontal: 16, vertical: 120),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.42),
                        borderRadius: BorderRadius.circular(24),
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.22),
                          width: 1.2,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.35),
                            blurRadius: 24,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              // Center Quran Calligraphy & Backlight + Equalizer + Credit
              SafeArea(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(
                    22,
                    _isRecordingVideo ? 36 : 78,
                    _isRecordingVideo ? 22 : 66,
                    _drawerOpen && !_isRecordingVideo ? 245 : 38,
                  ),
                  child: Column(
                    mainAxisAlignment: verticalAlign,
                    children: [
                      if (_showWatermark)
                        Container(
                          margin: const EdgeInsets.only(bottom: 14),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 11, vertical: 4),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.36),
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(
                              color:
                                  _activeBacklightColor.withValues(alpha: 0.55),
                            ),
                          ),
                          child: Text(
                            '$surahName • $_surah:$_activeAyah  |  MI-QRO',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 10.5,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.3,
                            ),
                          ),
                        ),
                      if (verse != null)
                        AnimatedOpacity(
                          duration: const Duration(milliseconds: 240),
                          opacity: _isPlayingTranslationNow ? 0.58 : 1.0,
                          child: Directionality(
                          textDirection: TextDirection.rtl,
                          child: Wrap(
                            alignment: WrapAlignment.center,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            spacing: 6,
                            runSpacing: 9,
                            children: [
                              for (int w = 0;
                                  w < verse.uthmaniWords.length;
                                  w++)
                                AnimatedContainer(
                                  duration: const Duration(milliseconds: 140),
                                  padding: EdgeInsets.symmetric(
                                    horizontal: w == _activeWordIdx ? 11 : 3,
                                    vertical: 4,
                                  ),
                                  decoration: w == _activeWordIdx
                                      ? BoxDecoration(
                                          color: _activeBacklightColor
                                              .withValues(alpha: 0.28),
                                          borderRadius:
                                              BorderRadius.circular(11),
                                          border: Border.all(
                                            color: _activeBacklightColor
                                                .withValues(alpha: 0.92),
                                            width: 1.4,
                                          ),
                                          boxShadow: [
                                            BoxShadow(
                                              color: _activeBacklightColor
                                                  .withValues(alpha: 0.45),
                                              blurRadius: 14,
                                            ),
                                          ],
                                        )
                                      : const BoxDecoration(
                                          color: Colors.transparent),
                                  child: Text(
                                    verse.uthmaniWords[w],
                                    style: TextStyle(
                                      fontFamily: 'HafsSmart',
                                      fontSize: w == _activeWordIdx
                                          ? _arabicFontSize + 2
                                          : _arabicFontSize,
                                      height: 1.5,
                                      color: w == _activeWordIdx
                                          ? Colors.white
                                          : (w < _activeWordIdx
                                              ? const Color(0xFF6EE7B7)
                                              : Colors.white
                                                  .withValues(alpha: 0.94)),
                                      shadows: const [
                                        Shadow(
                                          color: Colors.black87,
                                          blurRadius: 8,
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              Text(
                                '﴿$_activeAyah﴾',
                                style: TextStyle(
                                  fontFamily: 'HafsSmart',
                                  fontSize: _arabicFontSize - 2,
                                  color: _activeBacklightColor,
                                ),
                              ),
                            ],
                          ),
                        ),
                        )
                      else
                        Text(
                          isId ? 'Memuat ayat...' : 'Loading ayah...',
                          style: const TextStyle(color: Colors.white70),
                        ),
                      if (_showTranslationSubtitle)
                        _buildCanvasTranslationSubtitle(),
                      if (_showVisualizer) ...[
                        const SizedBox(height: 18),
                        SizedBox(
                          height: 24,
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: List.generate(14, (i) {
                              final double amp = _isPreviewPlaying
                                  ? (0.25 +
                                      0.75 *
                                          ((math.sin(_wavePhase + i * 0.55) +
                                                  1) /
                                              2))
                                  : (0.24 + 0.22 * math.sin(i * 0.7).abs());
                              return Container(
                                width: 3.5,
                                height: 22 * amp,
                                margin:
                                    const EdgeInsets.symmetric(horizontal: 2),
                                decoration: BoxDecoration(
                                  color: (i.isEven ? gold : teal)
                                      .withValues(alpha: 0.9),
                                  borderRadius: BorderRadius.circular(4),
                                ),
                              );
                            }),
                          ),
                        ),
                      ],
                      const SizedBox(height: 8),
                      Text(
                        _audioSource == _ReelAudioSource.qori
                            ? (_isPlayingTranslationNow
                                ? (isId
                                    ? '🔊 Arti Indonesia (Kemenag)'
                                    : '🔊 Indonesian Translation Audio')
                                : '🎙️ ${_selectedQari.name}')
                            : '🎵 ${_studioAudioLabel ?? "Practice Studio"}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.88),
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          shadows: const [
                            Shadow(color: Colors.black87, blurRadius: 6),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              // Draggable Custom Text Overlays on Photo/Canvas
              if (_customTexts.isNotEmpty)
                LayoutBuilder(
                  builder: (context, box) {
                    final double w = box.maxWidth;
                    final double h = box.maxHeight;
                    return Stack(
                      children: [
                        for (final item in _customTexts)
                          Positioned(
                            left: (item.normX * w - 120).clamp(8.0, math.max(8.0, w - 248.0)),
                            top: (item.normY * h - 24).clamp(16.0, math.max(16.0, h - 64.0)),
                            width: math.min(240.0, w - 16.0),
                            child: GestureDetector(
                              onTap: _isRecordingVideo
                                  ? null
                                  : () => unawaited(
                                        _showCustomTextDialog(existing: item),
                                      ),
                              onPanUpdate: _isRecordingVideo
                                  ? null
                                  : (d) {
                                      setState(() {
                                        item.normX = (item.normX + d.delta.dx / w)
                                            .clamp(0.12, 0.88);
                                        item.normY = (item.normY + d.delta.dy / h)
                                            .clamp(0.08, 0.88);
                                      });
                                    },
                              child: Center(
                                child: Transform.rotate(
                                  angle: item.rotationDeg * math.pi / 180.0,
                                  child: _buildStyledCustomTextWidget(item),
                                ),
                              ),
                            ),
                          ),
                      ],
                    );
                  },
                ),
            ],
          ),
        ),

        // 1b. TikTok / Reels Safe-Zone Preview Guide (NEVER recorded or exported!)
        if (_showSafeZoneGuide && !_isRecordingVideo && !_isExportingImage)
          IgnorePointer(
            child: Stack(
              children: [
                Positioned(
                  right: 0,
                  top: 120,
                  bottom: 140,
                  width: 68,
                  child: Container(
                    decoration: BoxDecoration(
                      color: const Color(0xFFEF4444).withValues(alpha: 0.14),
                      border: Border(
                        left: BorderSide(
                          color: const Color(0xFFEF4444).withValues(alpha: 0.6),
                        ),
                      ),
                    ),
                    alignment: Alignment.center,
                    child: const RotatedBox(
                      quarterTurns: 3,
                      child: Text(
                        'REELS / TIKTOK UI',
                        style: TextStyle(
                          color: Color(0xFFFCA5A5),
                          fontSize: 9,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 1.0,
                        ),
                      ),
                    ),
                  ),
                ),
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  height: 140,
                  child: Container(
                    decoration: BoxDecoration(
                      color: const Color(0xFFEF4444).withValues(alpha: 0.14),
                      border: Border(
                        top: BorderSide(
                          color: const Color(0xFFEF4444).withValues(alpha: 0.6),
                        ),
                      ),
                    ),
                    alignment: Alignment.topCenter,
                    padding: const EdgeInsets.only(top: 6),
                    child: const Text(
                      'CAPTION SAFE-ZONE',
                      style: TextStyle(
                        color: Color(0xFFFCA5A5),
                        fontSize: 9.5,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 1.0,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),

        // 2. Big Instagram-style Countdown Overlay (3..2..1)
        if (_activeCountdown > 0)
          Container(
            color: Colors.black.withValues(alpha: 0.45),
            alignment: Alignment.center,
            child: Text(
              '$_activeCountdown',
              style: const TextStyle(
                color: Colors.white,
                fontSize: 88,
                fontWeight: FontWeight.w900,
                shadows: [Shadow(color: Color(0xFF10B981), blurRadius: 24)],
              ),
            ),
          ),

        // 3. Floating Top Bar (Auto-hidden to tiny Stop pill while recording!)
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: SafeArea(
            bottom: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(8, 6, 12, 6),
              child: _isRecordingVideo
                  ? Align(
                      alignment: Alignment.topRight,
                      child: GestureDetector(
                        key: const ValueKey('murottal_video_record_btn'),
                        onTap: () => unawaited(_toggleRecordVideo9x16()),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 12, vertical: 6),
                          decoration: BoxDecoration(
                            color: const Color(0xFFEF4444)
                                .withValues(alpha: 0.88),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.stop_rounded,
                                  color: Colors.white, size: 15),
                              const SizedBox(width: 4),
                              Text(
                                isId ? 'Stop Rekam' : 'Stop',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    )
                  : Row(
                      children: [
                        IconButton(
                          onPressed: () => Navigator.of(context).pop(),
                          icon: const Icon(Icons.arrow_back_rounded,
                              color: Colors.white, size: 24),
                        ),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Text(
                                'Murottal Video Studio',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 15,
                                  fontWeight: FontWeight.w900,
                                  shadows: [
                                    Shadow(color: Colors.black54, blurRadius: 6)
                                  ],
                                ),
                              ),
                              Text(
                                isId
                                    ? 'Buat Video 9:16 Reels, TikTok & Shorts'
                                    : 'Create 9:16 Reels, TikTok & Shorts',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: Colors.white.withValues(alpha: 0.72),
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        Tooltip(
                          message: isId ? 'Rekam Video 9:16' : 'Record 9:16 Video',
                          child: GestureDetector(
                            key: const ValueKey('murottal_video_record_btn'),
                            onTap: () => unawaited(_toggleRecordVideo9x16()),
                            child: Container(
                              width: 40,
                              height: 40,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                gradient: const LinearGradient(
                                  colors: [Color(0xFF10B981), Color(0xFF06B6D4)],
                                ),
                                border: Border.all(
                                  color: Colors.white.withValues(alpha: 0.45),
                                  width: 1.5,
                                ),
                                boxShadow: [
                                  BoxShadow(
                                    color: teal.withValues(alpha: 0.55),
                                    blurRadius: 14,
                                  ),
                                ],
                              ),
                              child: const Icon(
                                Icons.radio_button_checked_rounded,
                                color: Colors.white,
                                size: 22,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
            ),
          ),
        ),

        // 4. Floating Right-Side Instagram Action Rail (Hidden while recording!)
        if (!_isRecordingVideo)
          Positioned(
            right: 10,
            top: 68,
            bottom: _drawerOpen ? 225 : 40,
            child: Center(
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                  _igRailButton(
                    key: const ValueKey('murottal_video_preview_btn'),
                    icon: _isPreviewPlaying
                        ? Icons.stop_rounded
                        : Icons.play_arrow_rounded,
                    label: _isPreviewPlaying
                        ? 'Stop'
                        : (isId ? 'Putar' : 'Play'),
                    active: _isPreviewPlaying,
                    accent: emerald,
                    onTap: () {
                      if (_isPreviewPlaying) {
                        _stopPreview();
                      } else {
                        unawaited(_startPreview());
                      }
                    },
                  ),
                  const SizedBox(height: 12),
                  _igRailButton(
                    key: const ValueKey('murottal_video_poster_btn'),
                    icon: Icons.share_rounded,
                    label: isId ? 'Share' : 'Share',
                    active: _isExportingImage,
                    accent: gold,
                    onTap: () => unawaited(_exportAndSharePoster9x16()),
                  ),
                  const SizedBox(height: 12),
                  _igRailButton(
                    icon: Icons.auto_fix_high_rounded,
                    label: isId ? 'Efek' : 'Effects',
                    active: _drawerOpen && _drawerTab == _ReelDrawerTab.effects,
                    accent: cyan,
                    onTap: () => setState(() {
                      _drawerOpen = true;
                      _drawerTab = _ReelDrawerTab.effects;
                    }),
                  ),
                  const SizedBox(height: 12),
                  _igRailButton(
                    icon: Icons.music_note_rounded,
                    label: 'Audio',
                    active: _drawerOpen && _drawerTab == _ReelDrawerTab.audio,
                    accent: emerald,
                    onTap: () => setState(() {
                      _drawerOpen = true;
                      _drawerTab = _ReelDrawerTab.audio;
                    }),
                  ),
                  const SizedBox(height: 12),
                  _igRailButton(
                    icon: Icons.text_fields_rounded,
                    label: isId ? 'Teks' : 'Text',
                    active: _drawerOpen && _drawerTab == _ReelDrawerTab.text,
                    accent: gold,
                    onTap: () => setState(() {
                      _drawerOpen = true;
                      _drawerTab = _ReelDrawerTab.text;
                    }),
                  ),
                  const SizedBox(height: 12),
                  _igRailButton(
                    key: const ValueKey('murottal_video_theme_search_btn'),
                    icon: Icons.search_rounded,
                    label: isId ? 'Tema' : 'Theme',
                    active: false,
                    accent: emerald,
                    onTap: () => unawaited(_openThemeSearch()),
                  ),
                  const SizedBox(height: 12),
                  _igRailButton(
                    icon: Icons.timer_rounded,
                    label: _countdownSec == 0 ? 'Timer' : '${_countdownSec}s',
                    active: _countdownSec > 0,
                    accent: cyan,
                    onTap: () => setState(() {
                      _countdownSec = _countdownSec == 0
                          ? 3
                          : (_countdownSec == 3 ? 5 : 0);
                    }),
                  ),
                ],
                ),
              ),
            ),
          ),

        // 5. Collapsible Frosted-Glass Instagram Bottom Drawer (Hidden while recording!)
        if (!_isRecordingVideo)
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: _buildGlassBottomDrawer(
              isId: isId,
              emerald: emerald,
              cyan: cyan,
              gold: gold,
            ),
          ),
      ],
    );
  }

  Widget _igRailButton({
    Key? key,
    required IconData icon,
    required String label,
    required bool active,
    required Color accent,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      key: key,
      onTap: onTap,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: active
                  ? accent.withValues(alpha: 0.34)
                  : Colors.black.withValues(alpha: 0.42),
              border: Border.all(
                color: active
                    ? accent.withValues(alpha: 0.9)
                    : Colors.white.withValues(alpha: 0.25),
              ),
            ),
            child: Icon(icon, color: Colors.white, size: 20),
          ),
          const SizedBox(height: 3),
          Text(
            label,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 10,
              fontWeight: FontWeight.w700,
              shadows: [Shadow(color: Colors.black87, blurRadius: 5)],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildGlassBottomDrawer({
    required bool isId,
    required Color emerald,
    required Color cyan,
    required Color gold,
  }) {
    return ClipRRect(
      borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: 18, sigmaY: 18),
        child: Container(
          padding: EdgeInsets.fromLTRB(14, 8, 14, _drawerOpen ? 12 : 8),
          decoration: BoxDecoration(
            color: const Color(0xFF0A1411).withValues(alpha: 0.80),
            borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
            border: Border(
              top: BorderSide(color: Colors.white.withValues(alpha: 0.14)),
            ),
          ),
          child: SafeArea(
            top: false,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Handle bar (tap to collapse/expand for full-screen preview!)
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => setState(() => _drawerOpen = !_drawerOpen),
                  child: Column(
                    children: [
                      Container(
                        width: 38,
                        height: 4,
                        margin: const EdgeInsets.only(bottom: 8),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.32),
                          borderRadius: BorderRadius.circular(4),
                        ),
                      ),
                      // Compact Pro 4-Tab Bar (fits 100% width — zero horizontal clipping!)
                      Row(
                        children: [
                          Expanded(
                            child: _drawerTabChip(
                              tab: _ReelDrawerTab.backdrop,
                              icon: Icons.photo_library_rounded,
                              label: isId ? 'Latar' : 'Bg',
                              accent: emerald,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: _drawerTabChip(
                              tab: _ReelDrawerTab.effects,
                              icon: Icons.auto_fix_high_rounded,
                              label: isId ? 'Efek' : 'FX',
                              accent: cyan,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: _drawerTabChip(
                              tab: _ReelDrawerTab.audio,
                              icon: Icons.music_note_rounded,
                              label: 'Audio',
                              accent: gold,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: _drawerTabChip(
                              tab: _ReelDrawerTab.text,
                              icon: Icons.text_fields_rounded,
                              label: isId ? 'Teks' : 'Text',
                              accent: emerald,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                if (_drawerOpen) ...[
                  const SizedBox(height: 10),
                  if (_drawerTab == _ReelDrawerTab.backdrop)
                    _buildBackdropDrawerTab(isId, emerald, cyan, gold)
                  else if (_drawerTab == _ReelDrawerTab.effects)
                    _buildEffectsDrawerTab(isId, emerald, cyan)
                  else if (_drawerTab == _ReelDrawerTab.audio)
                    _buildAudioDrawerTab(isId, emerald, cyan, gold)
                  else
                    _buildTextDrawerTab(isId, emerald, cyan, gold),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _drawerTabChip({
    required _ReelDrawerTab tab,
    required IconData icon,
    required String label,
    required Color accent,
  }) {
    final bool sel = _drawerOpen && _drawerTab == tab;
    return GestureDetector(
      onTap: () => setState(() {
        _drawerOpen = true;
        _drawerTab = tab;
      }),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
        decoration: BoxDecoration(
          color: sel ? accent.withValues(alpha: 0.22) : Colors.white.withValues(alpha: 0.04),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: sel
                ? accent.withValues(alpha: 0.75)
                : Colors.white.withValues(alpha: 0.08),
          ),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 15, color: sel ? accent : const Color(0xFFCBD5E1)),
            const SizedBox(width: 4),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: sel ? Colors.white : const Color(0xFFCBD5E1),
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _proIconTile({
    Key? key,
    required IconData icon,
    required String label,
    required Color color,
    required bool active,
    required VoidCallback onTap,
  }) {
    return Expanded(
      child: GestureDetector(
        key: key,
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 2),
          decoration: BoxDecoration(
            color: active
                ? color.withValues(alpha: 0.22)
                : Colors.white.withValues(alpha: 0.06),
            borderRadius: BorderRadius.circular(11),
            border: Border.all(
              color: active
                  ? color.withValues(alpha: 0.8)
                  : Colors.white.withValues(alpha: 0.12),
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 18, color: active ? color : Colors.white70),
              const SizedBox(height: 2),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: active ? Colors.white : Colors.white70,
                  fontSize: 9.5,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildBackdropDrawerTab(
      bool isId, Color emerald, Color cyan, Color gold) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 5 Compact Pro Icon Tiles (all visible at once, zero cut-off!)
        Row(
          children: [
            _proIconTile(
              key: const ValueKey('murottal_video_ai_bg_btn'),
              icon: Icons.auto_awesome_rounded,
              label: 'AI',
              color: const Color(0xFFEC4899),
              active: true,
              onTap: () => unawaited(_showAiBackdropSheet()),
            ),
            const SizedBox(width: 6),
            _proIconTile(
              key: const ValueKey('murottal_video_upload_img_btn'),
              icon: Icons.photo_library_rounded,
              label: _bgPhotos.isEmpty ? 'Foto' : 'Foto(${_bgPhotos.length})',
              color: emerald,
              active: _bgPhotos.isNotEmpty,
              onTap: () => unawaited(_pickBackgroundPhoto()),
            ),
            const SizedBox(width: 6),
            _proIconTile(
              key: const ValueKey('murottal_video_upload_vid_btn'),
              icon: Icons.video_library_rounded,
              label: 'Video',
              color: cyan,
              active: _uploadedVideoUrl != null || _nativeVideoCtrl != null,
              onTap: () => unawaited(_pickVideoBackground()),
            ),
            const SizedBox(width: 6),
            _proIconTile(
              key: const ValueKey('murottal_video_live_cam_btn'),
              icon: _liveCameraActive
                  ? Icons.videocam_off_rounded
                  : Icons.videocam_rounded,
              label: _liveCameraActive ? 'Stop' : 'Live',
              color: _liveCameraActive ? const Color(0xFFEF4444) : gold,
              active: _liveCameraActive,
              onTap: () {
                if (_liveCameraActive) {
                  unawaited(_stopLiveCamera());
                } else {
                  unawaited(_startLiveCamera());
                }
              },
            ),
            const SizedBox(width: 6),
            if (_liveCameraActive)
              _proIconTile(
                icon: Icons.cameraswitch_rounded,
                label: _liveCameraFront ? 'Flip' : 'Flip',
                color: Colors.white,
                active: false,
                onTap: () =>
                    unawaited(_startLiveCamera(front: !_liveCameraFront)),
              )
            else
              _proIconTile(
                icon: Icons.camera_alt_rounded,
                label: isId ? 'Kam' : 'Cam',
                color: const Color(0xFFCBD5E1),
                active: false,
                onTap: () =>
                    unawaited(_pickBackgroundPhoto(captureCamera: true)),
              ),
          ],
        ),
        const SizedBox(height: 6),
        // Multi-Photo Slideshow Thumbnail Strip (when 1+ photos uploaded)
        if (_bgPhotos.isNotEmpty) ...[
          SizedBox(
            height: 40,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: _bgPhotos.length + 1,
              separatorBuilder: (_, __) => const SizedBox(width: 6),
              itemBuilder: (ctx, i) {
                if (i == _bgPhotos.length) {
                  return GestureDetector(
                    onTap: () => unawaited(_pickBackgroundPhoto(append: true)),
                    child: Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: emerald.withValues(alpha: 0.18),
                        borderRadius: BorderRadius.circular(10),
                        border:
                            Border.all(color: emerald.withValues(alpha: 0.6)),
                      ),
                      child: Icon(Icons.add_photo_alternate_rounded,
                          color: emerald, size: 18),
                    ),
                  );
                }
                final bool sel = i == _activePhotoIdx;
                return GestureDetector(
                  onTap: () => setState(() => _activePhotoIdx = i),
                  child: Stack(
                    children: [
                      Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: sel ? emerald : Colors.white24,
                            width: sel ? 2 : 1,
                          ),
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: Image.memory(
                            _bgPhotos[i],
                            fit: BoxFit.cover,
                          ),
                        ),
                      ),
                      Positioned(
                        top: 1,
                        right: 1,
                        child: GestureDetector(
                          onTap: () {
                            setState(() {
                              _bgPhotos.removeAt(i);
                              if (_bgPhotos.isEmpty) {
                                _activePhotoIdx = 0;
                              } else {
                                _activePhotoIdx = _activePhotoIdx.clamp(
                                    0, _bgPhotos.length - 1);
                              }
                            });
                          },
                          child: Container(
                            padding: const EdgeInsets.all(2),
                            decoration: const BoxDecoration(
                              color: Colors.black87,
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(Icons.close_rounded,
                                size: 9, color: Colors.white),
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: 4),
        ],
        // Compact 1-Line Preset Gradient Swatches + Dim Slider (saves ~55px!)
        Row(
          children: [
            for (int i = 0; i < _presets.length; i++) ...[
              Tooltip(
                message: isId ? _presets[i].labelId : _presets[i].labelEn,
                child: GestureDetector(
                  onTap: () {
                    unawaited(_stopLiveCamera(updateUi: false));
                    unawaited(_disposeNativeVideo());
                    revokeMediaObjectUrlInBrowser(_uploadedVideoUrl);
                    setState(() {
                      _bgPhotos.clear();
                      _activePhotoIdx = 0;
                      _uploadedVideoUrl = null;
                      _liveCameraActive = false;
                      _presetIdx = i;
                    });
                  },
                  child: Container(
                    width: 24,
                    height: 24,
                    margin: const EdgeInsets.only(right: 6),
                    decoration: BoxDecoration(
                      gradient: LinearGradient(colors: _presets[i].colors),
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: (_bgPhotos.isEmpty &&
                                _uploadedVideoUrl == null &&
                                _nativeVideoCtrl == null &&
                                !_liveCameraActive &&
                                _presetIdx == i)
                            ? emerald
                            : Colors.white38,
                        width: (_bgPhotos.isEmpty &&
                                _uploadedVideoUrl == null &&
                                _nativeVideoCtrl == null &&
                                !_liveCameraActive &&
                                _presetIdx == i)
                            ? 2.2
                            : 1.0,
                      ),
                    ),
                  ),
                ),
              ),
            ],
            const SizedBox(width: 4),
            const Icon(Icons.brightness_6_rounded,
                size: 15, color: Color(0xFF94A3B8)),
            Expanded(
              child: SliderTheme(
                data: SliderTheme.of(context).copyWith(
                  trackHeight: 2.5,
                  thumbShape:
                      const RoundSliderThumbShape(enabledThumbRadius: 6.5),
                  overlayShape:
                      const RoundSliderOverlayShape(overlayRadius: 12),
                ),
                child: Slider(
                  value: _bgDim,
                  min: 0.18,
                  max: 0.88,
                  activeColor: Colors.white,
                  inactiveColor: Colors.white.withValues(alpha: 0.2),
                  onChanged: (v) => setState(() => _bgDim = v),
                ),
              ),
            ),
            Text(
              '${(_bgDim * 100).round()}%',
              style: const TextStyle(
                  color: Colors.white70,
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildEffectsDrawerTab(bool isId, Color emerald, Color cyan) {
    const filterSwatchColors = <Color>[
      Color(0xFF94A3B8), // Original
      Color(0xFF10B981), // Emerald
      Color(0xFFF59E0B), // Golden
      Color(0xFFEC4899), // Senja
      Color(0xFF38BDF8), // Fajar
      Color(0xFF475569), // Mono
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 5 Pro Icon Tiles (all visible at once — zero horizontal cut-off!)
        Row(
          children: [
            _proIconTile(
              icon: Icons.auto_awesome_rounded,
              label: isId ? 'Partikel' : 'Sparkle',
              color: const Color(0xFFF59E0B),
              active: _showSparkles,
              onTap: () => setState(() => _showSparkles = !_showSparkles),
            ),
            const SizedBox(width: 6),
            _proIconTile(
              icon: Icons.crop_free_rounded,
              label: switch (_frameTemplate) {
                _ReelFrameTemplate.clean => 'Frame',
                _ReelFrameTemplate.cinema => 'Cinema',
                _ReelFrameTemplate.goldFrame => 'Gold',
                _ReelFrameTemplate.glassCard => 'Glass',
              },
              color: const Color(0xFFEC4899),
              active: _frameTemplate != _ReelFrameTemplate.clean,
              onTap: () => setState(() {
                const all = _ReelFrameTemplate.values;
                _frameTemplate =
                    all[(all.indexOf(_frameTemplate) + 1) % all.length];
              }),
            ),
            const SizedBox(width: 6),
            _proIconTile(
              icon: Icons.grid_on_rounded,
              label: 'Safe',
              color: const Color(0xFFEF4444),
              active: _showSafeZoneGuide,
              onTap: () =>
                  setState(() => _showSafeZoneGuide = !_showSafeZoneGuide),
            ),
            const SizedBox(width: 6),
            _proIconTile(
              icon: Icons.animation_rounded,
              label: switch (_photoTransition) {
                _PhotoTransitionType.kenBurns => 'KenB',
                _PhotoTransitionType.fade => 'Fade',
                _PhotoTransitionType.slide => 'Slide',
                _PhotoTransitionType.zoom => 'Zoom',
              },
              color: emerald,
              active: true,
              onTap: () => setState(() {
                const all = _PhotoTransitionType.values;
                _photoTransition =
                    all[(all.indexOf(_photoTransition) + 1) % all.length];
              }),
            ),
            const SizedBox(width: 6),
            _proIconTile(
              icon: Icons.av_timer_rounded,
              label: _slideIntervalSec == 0 ? 'Ayat' : '${_slideIntervalSec}s',
              color: cyan,
              active: _bgPhotos.length > 1,
              onTap: () => setState(() {
                _slideIntervalSec = switch (_slideIntervalSec) {
                  0 => 3,
                  3 => 5,
                  5 => 8,
                  _ => 0,
                };
              }),
            ),
          ],
        ),
        const SizedBox(height: 6),
        // Compact 1-Line Filter Color Dots + Blur Slider
        Row(
          children: [
            for (int i = 0; i < _filters.length; i++)
              Tooltip(
                message: _filters[i].label,
                child: GestureDetector(
                  onTap: () => setState(() => _filterIdx = i),
                  child: Container(
                    width: 22,
                    height: 22,
                    margin: const EdgeInsets.only(right: 5),
                    decoration: BoxDecoration(
                      color: filterSwatchColors[i % filterSwatchColors.length],
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: _filterIdx == i ? Colors.white : Colors.white24,
                        width: _filterIdx == i ? 2.2 : 1.0,
                      ),
                    ),
                  ),
                ),
              ),
            const SizedBox(width: 4),
            const Icon(Icons.blur_on_rounded,
                size: 16, color: Color(0xFF94A3B8)),
            Expanded(
              child: SliderTheme(
                data: SliderTheme.of(context).copyWith(
                  trackHeight: 2.5,
                  thumbShape:
                      const RoundSliderThumbShape(enabledThumbRadius: 6.5),
                  overlayShape:
                      const RoundSliderOverlayShape(overlayRadius: 12),
                ),
                child: Slider(
                  value: _bgBlur,
                  min: 0.0,
                  max: 10.0,
                  activeColor: cyan,
                  onChanged: (v) => setState(() => _bgBlur = v),
                ),
              ),
            ),
            Text('${_bgBlur.toStringAsFixed(0)}px',
                style: const TextStyle(color: Colors.white70, fontSize: 10.5)),
          ],
        ),
      ],
    );
  }

  Widget _buildAudioDrawerTab(
      bool isId, Color emerald, Color cyan, Color gold) {
    final analyzer = PitchMaqamAnalyzer.instance;
    final studioSources = <({String label, Uint8List wav})>[];
    final recordedPcm = analyzer.recordedPcm16Snapshot;
    if (recordedPcm != null && recordedPcm.isNotEmpty) {
      final wav = MaqamToneSynthesizer.encodeWavMono16(
        recordedPcm,
        sampleRate: PitchMaqamAnalyzer.sampleRate,
      );
      if (wav.isNotEmpty) {
        studioSources.add((
          label: isId ? 'Rekaman Terakhir Studio' : 'Latest Studio Take',
          wav: wav,
        ));
      }
    }
    for (final entry in analyzer.cachedReferenceWavs.entries) {
      if (entry.value.isNotEmpty) {
        studioSources.add((label: entry.key, wav: entry.value));
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 5 Compact Pro Icon Tiles (all visible at once!)
        Row(
          children: [
            _proIconTile(
              icon: Icons.menu_book_rounded,
              label: '$_surah:$_startAyah–$_endAyah',
              color: emerald,
              active: true,
              onTap: _pickSurahRangeDialog,
            ),
            const SizedBox(width: 6),
            _proIconTile(
              icon: Icons.search_rounded,
              label: isId ? 'Tema' : 'Theme',
              color: emerald,
              active: false,
              onTap: () => unawaited(_openThemeSearch()),
            ),
            const SizedBox(width: 6),
            _proIconTile(
              icon: Icons.record_voice_over_rounded,
              label: 'Qori',
              color: cyan,
              active: _audioSource == _ReelAudioSource.qori,
              onTap: () {
                _stopPreview();
                setState(() => _audioSource = _ReelAudioSource.qori);
              },
            ),
            const SizedBox(width: 6),
            _proIconTile(
              key: const ValueKey('murottal_video_upload_audio_btn'),
              icon: Icons.audio_file_rounded,
              label: 'MP3',
              color: const Color(0xFFEC4899),
              active: _audioSource == _ReelAudioSource.practiceStudio &&
                  _studioWavBytes != null,
              onTap: () => unawaited(_pickLocalAudioFile()),
            ),
            const SizedBox(width: 6),
            _proIconTile(
              icon: Icons.graphic_eq_rounded,
              label: 'Studio',
              color: gold,
              active: _audioSource == _ReelAudioSource.practiceStudio,
              onTap: () {
                _stopPreview();
                setState(() => _audioSource = _ReelAudioSource.practiceStudio);
              },
            ),
          ],
        ),
        const SizedBox(height: 6),
        if (_isImportingAudioFile)
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: LinearProgressIndicator(
                  value: _audioImportProgress,
                  minHeight: 5,
                  backgroundColor: Colors.white.withValues(alpha: 0.12),
                  valueColor:
                      const AlwaysStoppedAnimation<Color>(Color(0xFFEC4899)),
                ),
              ),
              const SizedBox(height: 4),
              Text(
                _audioImportStatus,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Color(0xFFCBD5E1), fontSize: 11),
              ),
            ],
          )
        else if (_audioSource == _ReelAudioSource.qori)
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _actionPill(
                  key: const ValueKey('murottal_video_trans_audio_btn'),
                  icon: Icons.record_voice_over_rounded,
                  label: switch (_qoriPlaybackMode) {
                    QuranAudioPlaybackMode.arabicOnly =>
                      isId ? 'Audio: Arab' : 'Audio: Arabic',
                    QuranAudioPlaybackMode.arabicThenIndonesianTranslation =>
                      isId ? 'Arab + Arti ID' : 'Arab + ID Voice',
                    QuranAudioPlaybackMode.indonesianTranslationOnly =>
                      isId ? 'Suara Arti ID' : 'ID Voice Only',
                  },
                  color: emerald,
                  active: _qoriPlaybackMode != QuranAudioPlaybackMode.arabicOnly,
                  onTap: () {
                    _stopPreview(allowAutoFinishRecord: false);
                    setState(() {
                      _qoriPlaybackMode = switch (_qoriPlaybackMode) {
                        QuranAudioPlaybackMode.arabicOnly =>
                          QuranAudioPlaybackMode.arabicThenIndonesianTranslation,
                        QuranAudioPlaybackMode
                              .arabicThenIndonesianTranslation =>
                          QuranAudioPlaybackMode.indonesianTranslationOnly,
                        QuranAudioPlaybackMode.indonesianTranslationOnly =>
                          QuranAudioPlaybackMode.arabicOnly,
                      };
                      if (_qoriPlaybackMode !=
                          QuranAudioPlaybackMode.arabicOnly) {
                        _showTranslationSubtitle = true;
                        unawaited(QuranTranslationService.instance
                            .getTranslation(_surah, _activeAyah));
                      }
                    });
                  },
                ),
                const SizedBox(width: 6),
                _actionPill(
                  icon: Icons.speed_rounded,
                  label: '${_qoriSpeed}×',
                  color: gold,
                  active: _qoriSpeed != 1.0,
                  onTap: () {
                    setState(() {
                      _qoriSpeed = _qoriSpeed == 1.0
                          ? 0.85
                          : (_qoriSpeed == 0.85 ? 1.15 : 1.0);
                    });
                    unawaited(
                        QuranAudioService.instance.setPlaybackSpeed(_qoriSpeed));
                  },
                ),
                const SizedBox(width: 6),
                ...QariCatalog.all.map((q) {
                  final sel = q.id == _selectedQari.id;
                  return Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: _actionPill(
                      icon: Icons.person_rounded,
                      label: q.shortName,
                      color: cyan,
                      active: sel,
                      onTap: () {
                        setState(() => _selectedQari = q);
                        unawaited(QuranAudioService.instance.setQari(q));
                      },
                    ),
                  );
                }),
              ],
            ),
          )
        else if (studioSources.isEmpty && _studioWavBytes == null)
          Row(
            children: [
              Expanded(
                child: Text(
                  isId
                      ? 'Upload file MP3/WAV/M4A atau gunakan rekaman Practice Studio.'
                      : 'Upload an MP3/WAV/M4A file or use a Practice Studio take.',
                  style:
                      const TextStyle(color: Color(0xFF94A3B8), fontSize: 11),
                ),
              ),
              const SizedBox(width: 8),
              _actionPill(
                icon: Icons.upload_file_rounded,
                label: isId ? 'Pilih Audio' : 'Pick Audio',
                color: const Color(0xFFEC4899),
                active: true,
                onTap: () => unawaited(_pickLocalAudioFile()),
              ),
            ],
          )
        else
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                if (_studioWavBytes != null &&
                    !studioSources.any((s) => identical(s.wav, _studioWavBytes)))
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: _actionPill(
                      icon: Icons.audio_file_rounded,
                      label: _studioAudioLabel ?? 'Audio Upload',
                      color: const Color(0xFFEC4899),
                      active: true,
                      onTap: () => unawaited(_pickLocalAudioFile()),
                    ),
                  ),
                ...studioSources.map((src) {
                  final sel = identical(_studioWavBytes, src.wav);
                  return Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: _actionPill(
                      icon: Icons.audiotrack_rounded,
                      label: src.label,
                      color: gold,
                      active: sel,
                      onTap: () => setState(() {
                        _studioWavBytes = src.wav;
                        _studioAudioLabel = src.label;
                      }),
                    ),
                  );
                }),
              ],
            ),
          ),
      ],
    );
  }

  Widget _buildTextDrawerTab(bool isId, Color emerald, Color cyan, Color gold) {
    final IconData alignIcon = switch (_textAlign) {
      _AyahVerticalAlign.top => Icons.vertical_align_top_rounded,
      _AyahVerticalAlign.center => Icons.vertical_align_center_rounded,
      _AyahVerticalAlign.bottom => Icons.vertical_align_bottom_rounded,
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 5 Compact Pro Icon Tiles (all visible at once!)
        Row(
          children: [
            _proIconTile(
              key: const ValueKey('murottal_video_add_text_btn'),
              icon: Icons.add_comment_rounded,
              label: _customTexts.isEmpty
                  ? (isId ? '+Teks' : '+Text')
                  : '+Teks(${_customTexts.length})',
              color: const Color(0xFFEC4899),
              active: _customTexts.isNotEmpty,
              onTap: () => unawaited(_showCustomTextDialog()),
            ),
            const SizedBox(width: 6),
            _proIconTile(
              key: const ValueKey('murottal_video_sticker_btn'),
              icon: Icons.emoji_emotions_rounded,
              label: isId ? 'Stiker' : 'Stick',
              color: gold,
              active: false,
              onTap: () => unawaited(_showStickerPickerSheet()),
            ),
            const SizedBox(width: 6),
            _proIconTile(
              icon: Icons.translate_rounded,
              label: isId ? 'Arti' : 'Trans',
              color: emerald,
              active: _showTranslationSubtitle,
              onTap: () {
                setState(() =>
                    _showTranslationSubtitle = !_showTranslationSubtitle);
                if (_showTranslationSubtitle) {
                  unawaited(QuranTranslationService.instance
                      .getTranslation(_surah, _activeAyah));
                }
              },
            ),
            const SizedBox(width: 6),
            _proIconTile(
              key: const ValueKey('murottal_video_trans_lang_btn'),
              icon: Icons.language_rounded,
              label: QuranTranslationService.instance.currentEdition.flag,
              color: gold,
              active: _showTranslationSubtitle,
              onTap: () async {
                await TranslationLanguageSheet.show(context);
                if (!mounted) return;
                setState(() => _showTranslationSubtitle = true);
                unawaited(QuranTranslationService.instance
                    .getTranslation(_surah, _activeAyah));
              },
            ),
            const SizedBox(width: 6),
            _proIconTile(
              icon: alignIcon,
              label: switch (_textAlign) {
                _AyahVerticalAlign.top => isId ? 'Atas' : 'Top',
                _AyahVerticalAlign.center => isId ? 'Tengah' : 'Mid',
                _AyahVerticalAlign.bottom => isId ? 'Bawah' : 'Bot',
              },
              color: cyan,
              active: true,
              onTap: () => setState(() {
                _textAlign = switch (_textAlign) {
                  _AyahVerticalAlign.top => _AyahVerticalAlign.center,
                  _AyahVerticalAlign.center => _AyahVerticalAlign.bottom,
                  _AyahVerticalAlign.bottom => _AyahVerticalAlign.top,
                };
              }),
            ),
          ],
        ),
        const SizedBox(height: 6),
        // Compact 1-Line Size Slider + Backlight Color Dots + Wave / Badge / Reset mini icons
        Row(
          children: [
            const Icon(Icons.format_size_rounded,
                size: 16, color: Color(0xFF94A3B8)),
            Expanded(
              child: SliderTheme(
                data: SliderTheme.of(context).copyWith(
                  trackHeight: 2.5,
                  thumbShape:
                      const RoundSliderThumbShape(enabledThumbRadius: 6.5),
                  overlayShape:
                      const RoundSliderOverlayShape(overlayRadius: 12),
                ),
                child: Slider(
                  value: _arabicFontSize,
                  min: 19.0,
                  max: 34.0,
                  activeColor: emerald,
                  onChanged: (v) => setState(() => _arabicFontSize = v),
                ),
              ),
            ),
            for (int i = 0; i < _backlightColors.length; i++)
              GestureDetector(
                onTap: () => setState(() => _backlightColorIdx = i),
                child: Container(
                  width: 20,
                  height: 20,
                  margin: const EdgeInsets.only(left: 5),
                  decoration: BoxDecoration(
                    color: _backlightColors[i].color,
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: _backlightColorIdx == i
                          ? Colors.white
                          : Colors.transparent,
                      width: 2.0,
                    ),
                  ),
                ),
              ),
            const SizedBox(width: 6),
            Tooltip(
              message: 'Wave Visualizer',
              child: GestureDetector(
                onTap: () => setState(() => _showVisualizer = !_showVisualizer),
                child: Icon(
                  Icons.equalizer_rounded,
                  size: 18,
                  color: _showVisualizer ? emerald : Colors.white38,
                ),
              ),
            ),
            const SizedBox(width: 6),
            Tooltip(
              message: 'MI-QRO Badge',
              child: GestureDetector(
                onTap: () => setState(() => _showWatermark = !_showWatermark),
                child: Icon(
                  Icons.verified_rounded,
                  size: 18,
                  color: _showWatermark ? gold : Colors.white38,
                ),
              ),
            ),
            if (_customTexts.isNotEmpty) ...[
              const SizedBox(width: 6),
              Tooltip(
                message: isId ? 'Hapus Semua Teks' : 'Clear Texts',
                child: GestureDetector(
                  onTap: () => setState(() => _customTexts.clear()),
                  child: const Icon(
                    Icons.delete_sweep_rounded,
                    size: 18,
                    color: Color(0xFFEF4444),
                  ),
                ),
              ),
            ],
          ],
        ),
      ],
    );
  }

  Widget _buildCanvasTranslationSubtitle() {
    final svc = QuranTranslationService.instance;
    return ListenableBuilder(
      listenable: Listenable.merge([
        svc.currentEditionNotifier,
        svc.translationCacheRevision,
      ]),
      builder: (context, _) {
        final text = svc.getCachedTranslation(_surah, _activeAyah);
        if (text == null) {
          unawaited(svc.getTranslation(_surah, _activeAyah));
        }
        final ed = svc.currentEdition;
        final isRtl = ed.languageCode == 'ar' ||
            ed.languageCode == 'ur' ||
            ed.languageCode == 'fa';
        final bool spotlight = _isPlayingTranslationNow;
        return Directionality(
          textDirection: isRtl ? TextDirection.rtl : TextDirection.ltr,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 240),
            margin: const EdgeInsets.only(top: 12),
            padding: EdgeInsets.symmetric(
              horizontal: spotlight ? 14 : 10,
              vertical: spotlight ? 9 : 5,
            ),
            decoration: spotlight
                ? BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.56),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: _activeBacklightColor.withValues(alpha: 0.9),
                      width: 1.4,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: _activeBacklightColor.withValues(alpha: 0.35),
                        blurRadius: 16,
                      ),
                    ],
                  )
                : BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.22),
                    borderRadius: BorderRadius.circular(10),
                  ),
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 220),
              child: Text(
                text ??
                    (AppState.instance.isIndonesian
                        ? 'Memuat terjemahan...'
                        : 'Loading translation...'),
                key: ValueKey('vid_sub_${ed.id}_${_surah}_$_activeAyah'),
                textAlign: TextAlign.center,
                maxLines: 4,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: spotlight
                      ? Colors.white
                      : Colors.white.withValues(alpha: 0.90),
                  fontSize: spotlight ? 13.5 : 12.2,
                  height: 1.42,
                  fontWeight: spotlight ? FontWeight.w700 : FontWeight.w500,
                  shadows: const [
                    Shadow(color: Colors.black87, blurRadius: 8),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _actionPill({
    Key? key,
    required IconData icon,
    required String label,
    required Color color,
    required bool active,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      key: key,
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        decoration: BoxDecoration(
          color: active
              ? color.withValues(alpha: 0.24)
              : Colors.white.withValues(alpha: 0.07),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: active
                ? color.withValues(alpha: 0.78)
                : Colors.white.withValues(alpha: 0.14),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 14, color: active ? color : Colors.white70),
            const SizedBox(width: 5),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: active ? Colors.white : Colors.white70,
                fontSize: 11,
                fontWeight: FontWeight.w800,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _GoldenSparklesPainter extends CustomPainter {
  final double phase;
  const _GoldenSparklesPainter({required this.phase});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..style = PaintingStyle.fill;
    for (int i = 0; i < 22; i++) {
      final double seed = (i * 37.13) % 100.0;
      final double x = ((seed * 1.73 + math.sin(phase * 0.25 + i) * 14) %
                  size.width)
              .abs();
      final double yNorm =
          (1.0 - (((seed / 100.0) + phase * (0.012 + (i % 5) * 0.003)) % 1.0));
      final double y = yNorm * size.height;
      final double radius = 1.6 + (i % 4) * 1.15;
      final double alpha =
          (0.18 + 0.45 * ((math.sin(phase * 0.9 + i * 1.4) + 1) / 2))
              .clamp(0.08, 0.72);
      paint.color = (i.isEven
              ? const Color(0xFFF59E0B)
              : const Color(0xFF6EE7B7))
          .withValues(alpha: alpha);
      canvas.drawCircle(Offset(x, y), radius, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _GoldenSparklesPainter old) =>
      old.phase != phase;
}
