import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart' as rtc;
import 'package:recite_quran/recite_quran.dart' as rq;
import 'package:share_plus/share_plus.dart';

import '../audio/maqam_tone_synthesizer.dart';
import '../audio/pitch_maqam_analyzer.dart';
import '../audio/quran_audio_service.dart';
import '../audio/quran_timing_service.dart';
import '../audio/screen_recording_service.dart';
import '../core/app_state.dart';
import '../core/highlighting_controller.dart';
import 'murottal_video_export.dart';

enum _ReelAudioSource { qori, practiceStudio }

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

/// **Murottal Video Studio (9:16)** — Create TikTok, YouTube Shorts, Instagram Reels,
/// and WhatsApp Status Quran videos with:
/// - Uploaded photo background (or curated Islamic gradients) + blur & dim controls
/// - Qori recitation (`QariCatalog`) OR audio processed in **Practice Studio**
/// - Real-time animated word-by-word Gold Backlight + Arabic `HafsSmart` calligraphy
/// - 1-click 9:16 video capture / HD poster export & direct social share.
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

  final GlobalKey _canvasBoundaryKey = GlobalKey();
  late final rq.QuranRepository _fallbackRepo =
      rq.QuranRepository(rq.QuranMetadataService());

  int _surah = 1;
  int _startAyah = 1;
  int _endAyah = 3;
  int _activeAyah = 1;
  int _activeWordIdx = 0;

  _ReelAudioSource _audioSource = _ReelAudioSource.qori;
  QariReciter _selectedQari = QuranAudioService.instance.selectedQari;

  // Practice Studio audio selection
  Uint8List? _studioWavBytes;
  String? _studioAudioLabel;

  // Background customization (Preset | Uploaded Photo | Uploaded Video | Direct Live Camera)
  Uint8List? _uploadedBgImage;
  String? _uploadedBgName;
  String? _uploadedVideoUrl;
  String? _uploadedVideoName;
  bool _liveCameraActive = false;
  bool _liveCameraStarting = false;
  bool _liveCameraFront = true;
  rtc.RTCVideoRenderer? _cameraRenderer;
  rtc.MediaStream? _cameraStream;
  int _presetIdx = 0;
  double _bgDim = 0.52;
  double _bgBlur = 2.0;
  bool _showWatermark = true;
  bool _showVisualizer = true;

  // Playback & Export state
  bool _isPreviewPlaying = false;
  bool _isRecordingVideo = false;
  bool _isExportingImage = false;
  double _playbackFrac = 0.0;
  Ticker? _animTicker;
  double _wavePhase = 0.0;
  final Stopwatch _qoriAyahStopwatch = Stopwatch();
  WebVideoCaptureHandle? _webVideoCapture;

  rq.QuranRepository get _repo =>
      AppState.instance.highlightingController?.repository ?? _fallbackRepo;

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
    unawaited(_stopLiveCamera(fromDispose: true));
    unawaited(QuranAudioService.instance.stop());
    unawaited(MaqamToneSynthesizer.instance.stop());
    super.dispose();
  }

  Future<void> _startLiveCamera({bool? front}) async {
    if (_liveCameraStarting) return;
    final bool useFront = front ?? _liveCameraFront;
    setState(() => _liveCameraStarting = true);
    try {
      await _stopLiveCamera(fromDispose: false, updateUi: false);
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
        _uploadedBgImage = null;
        _uploadedBgName = null;
        _uploadedVideoUrl = null;
        _uploadedVideoName = null;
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

  Future<void> _pickVideoBackground() async {
    final isId = AppState.instance.isIndonesian;
    if (supportsWebMurottalExport) {
      final picked = await pickVideoBackgroundInBrowser();
      if (picked != null && mounted) {
        await _stopLiveCamera(updateUi: false);
        revokeMediaObjectUrlInBrowser(_uploadedVideoUrl);
        setState(() {
          _uploadedVideoUrl = picked.objectUrl;
          _uploadedVideoName = picked.name;
          _uploadedBgImage = null;
          _uploadedBgName = null;
          _liveCameraActive = false;
        });
      }
      return;
    }
    _showSnack(isId
        ? 'Upload video latar langsung (.mp4/.webm) tersedia di versi Web. Di Android gunakan Kamera Live!'
        : 'Direct video upload (.mp4/.webm) is available on Web. On Android use Live Camera!');
  }

  void _syncActiveWordFromPlayback() {
    if (!_isPreviewPlaying) return;
    if (_audioSource == _ReelAudioSource.qori) {
      final audio = QuranAudioService.instance;
      if (!audio.isPlayingNotifier.value &&
          _qoriAyahStopwatch.elapsedMilliseconds > 900) {
        if (_activeAyah < _endAyah) {
          _activeAyah++;
          _activeWordIdx = 0;
          _qoriAyahStopwatch
            ..reset()
            ..start();
          unawaited(audio.play(
            surah: _surah,
            ayah: _activeAyah,
            continuous: false,
          ));
        } else {
          _stopPreview();
        }
        return;
      }
      final verse = _repo.getVerse(_surah, _activeAyah);
      if (verse == null || verse.uthmaniWords.isEmpty) return;
      final int posMs = _qoriAyahStopwatch.elapsedMilliseconds;
      final timing = QuranTimingService.instance
          .getCachedAyahTiming(_surah, _activeAyah);
      if (timing != null && timing.words.isNotEmpty) {
        int matched = 0;
        for (int i = 0; i < timing.words.length; i++) {
          if (posMs >= timing.words[i].startMs) matched = i;
        }
        _activeWordIdx = matched.clamp(0, verse.uthmaniWords.length - 1);
      } else {
        final estDurMs = math.max(2500, verse.uthmaniWords.length * 750);
        final frac = (posMs / estDurMs).clamp(0.0, 0.999);
        _activeWordIdx = (frac * verse.uthmaniWords.length)
            .floor()
            .clamp(0, verse.uthmaniWords.length - 1);
      }
    } else {
      final synth = MaqamToneSynthesizer.instance;
      if (!synth.isPlaying) {
        _stopPreview();
        return;
      }
      _playbackFrac = synth.playbackProgressNotifier.value.clamp(0.0, 1.0);
      final ayahs = [for (int a = _startAyah; a <= _endAyah; a++) a];
      final allWords = <({int ayah, int wordIdx})>[];
      for (final a in ayahs) {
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
        _activeAyah = allWords[idx].ayah;
        _activeWordIdx = allWords[idx].wordIdx;
      }
    }
  }

  Future<void> _startPreview() async {
    await QuranAudioService.instance.stop();
    await MaqamToneSynthesizer.instance.stop();

    setState(() {
      _activeAyah = _startAyah;
      _activeWordIdx = 0;
      _playbackFrac = 0.0;
      _isPreviewPlaying = true;
    });

    if (_audioSource == _ReelAudioSource.qori) {
      final audio = QuranAudioService.instance;
      await audio.setQari(_selectedQari);
      await audio.setPlaybackSpeed(1.0);
      _qoriAyahStopwatch
        ..reset()
        ..start();
      await audio.play(
        surah: _surah,
        ayah: _activeAyah,
        continuous: false,
      );
    } else {
      if (_studioWavBytes == null || _studioWavBytes!.isEmpty) {
        _showSnack(AppState.instance.isIndonesian
            ? 'Belum ada audio Practice Studio. Rekam atau import audio dulu di Practice Studio.'
            : 'No Practice Studio audio found yet. Record or import audio in Practice Studio first.');
        setState(() => _isPreviewPlaying = false);
        return;
      }
      await MaqamToneSynthesizer.instance.playWavBytes(
        _studioWavBytes!,
        volume: 0.95,
      );
    }

    if (_animTicker != null && !_animTicker!.isActive) {
      _animTicker!.start();
    }
  }

  void _stopPreview() {
    _animTicker?.stop();
    _qoriAyahStopwatch.stop();
    unawaited(QuranAudioService.instance.stop());
    unawaited(MaqamToneSynthesizer.instance.stop());
    if (mounted) {
      setState(() => _isPreviewPlaying = false);
    }
  }

  Future<void> _pickBackgroundPhoto({bool captureCamera = false}) async {
    final isId = AppState.instance.isIndonesian;
    if (supportsWebMurottalExport) {
      final picked =
          await pickImageBytesInBrowser(captureCamera: captureCamera);
      if (picked != null && mounted) {
        await _stopLiveCamera(updateUi: false);
        revokeMediaObjectUrlInBrowser(_uploadedVideoUrl);
        setState(() {
          _uploadedBgImage = picked.bytes;
          _uploadedBgName = picked.name;
          _uploadedVideoUrl = null;
          _uploadedVideoName = null;
          _liveCameraActive = false;
        });
      }
      return;
    }
    if (captureCamera) {
      await _startLiveCamera();
      return;
    }
    _showSnack(isId
        ? 'Pilih latar estetik atau gunakan Kamera Live di bawah.'
        : 'Pick a scenic background or use Live Camera below.');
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
      final String fileName = 'MI-QRO_Murottal_${_surah}_${_startAyah}.png';

      if (kIsWeb) {
        downloadMediaBytesInBrowser(bytes, fileName, mimeType: 'image/png');
        _showSnack(isId
            ? 'Poster 9:16 berhasil diunduh ($fileName) — siap upload ke TikTok / Shorts!'
            : '9:16 Poster downloaded ($fileName) — ready for TikTok / Shorts!');
      } else {
        await SharePlus.instance.share(
          ShareParams(
            files: [XFile.fromData(bytes, name: fileName, mimeType: 'image/png')],
            text:
                'MI-QRO Murottal • $surahName ($_surah:$_startAyah–$_endAyah) #MIQRO #AlQuran #Tilawah',
          ),
        );
      }
    } catch (e) {
      _showSnack(isId ? 'Gagal mengekspor poster: $e' : 'Export failed: $e');
    } finally {
      if (mounted) setState(() => _isExportingImage = false);
    }
  }

  Future<void> _toggleRecordVideo9x16() async {
    final isId = AppState.instance.isIndonesian;
    if (_isRecordingVideo) {
      setState(() => _isRecordingVideo = false);
      _stopPreview();
      if (kIsWeb) {
        final bytes = await _webVideoCapture?.stop();
        if (bytes != null && bytes.isNotEmpty) {
          final fileName = 'MI-QRO_Shorts_${_surah}_$_startAyah.webm';
          downloadMediaBytesInBrowser(bytes, fileName, mimeType: 'video/webm');
          _showSnack(isId
              ? 'Video 9:16 berhasil disimpan ($fileName) — siap upload ke TikTok & YouTube Shorts!'
              : '9:16 video saved ($fileName) — ready for TikTok & YouTube Shorts!');
        }
      } else {
        await ScreenRecordingService.instance.stopRecording();
        _showSnack(isId
            ? 'Rekaman video tersimpan! Buka menu Rekam/Live untuk bagikan ke TikTok / Shorts.'
            : 'Video saved! Open Record/Live to share directly to TikTok / Shorts.');
      }
      return;
    }

    // Start recording
    if (kIsWeb) {
      _webVideoCapture?.dispose();
      _webVideoCapture = createWebVideoCaptureHandle();
      final ok = await _webVideoCapture!.start();
      if (!ok) {
        _showSnack(_webVideoCapture?.lastError ??
            (isId
                ? 'Pilih tab ini & centang "Share tab audio" untuk merekam video 9:16.'
                : 'Select this tab & check "Share tab audio" to record 9:16 video.'));
        return;
      }
      setState(() => _isRecordingVideo = true);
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
            ? 'Izin rekam layar diperlukan untuk membuat video 9:16.'
            : 'Screen recording permission is required to create 9:16 video.');
        return;
      }
      setState(() => _isRecordingVideo = true);
      await _startPreview();
    }
  }

  Future<void> _pickSurahRangeDialog() async {
    final isId = AppState.instance.isIndonesian;
    int tempSurah = _surah;
    int tempStart = _startAyah;
    int tempEnd = _endAyah;
    final picked =
        await showDialog<({int surah, int start, int end})>(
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
              isId ? 'Pilih Surah & Ayat Video' : 'Select Surah & Ayah Range',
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
    const Color bg = Color(0xFF07110E);
    const Color surface = Color(0xFF0E1D18);
    const Color emerald = Color(0xFF10B981);
    const Color cyan = Color(0xFF38BDF8);
    const Color gold = Color(0xFFF59E0B);

    final bool wide = MediaQuery.sizeOf(context).width >= 820;

    return Scaffold(
      backgroundColor: bg,
      appBar: AppBar(
        backgroundColor: bg,
        foregroundColor: Colors.white,
        elevation: 0,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Murottal Video Studio',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900),
            ),
            Text(
              isId
                  ? 'Buat Video 9:16 TikTok & YouTube Shorts • Backlight Ayat'
                  : 'Create 9:16 TikTok & YouTube Shorts • Ayah Backlight',
              style: const TextStyle(
                fontSize: 10.5,
                color: Color(0xFF94A3B8),
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 10),
            child: FilledButton.icon(
              key: const ValueKey('murottal_video_record_btn'),
              style: FilledButton.styleFrom(
                backgroundColor:
                    _isRecordingVideo ? const Color(0xFFEF4444) : emerald,
                foregroundColor: Colors.white,
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              ),
              onPressed: () => unawaited(_toggleRecordVideo9x16()),
              icon: Icon(
                _isRecordingVideo
                    ? Icons.stop_rounded
                    : Icons.fiber_manual_record_rounded,
                size: 16,
              ),
              label: Text(
                _isRecordingVideo
                    ? (isId ? 'Stop & Simpan' : 'Stop & Save')
                    : (isId ? 'Rekam 9:16' : 'Record 9:16'),
                style:
                    const TextStyle(fontSize: 12, fontWeight: FontWeight.w800),
              ),
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: wide
            ? Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    flex: 5,
                    child: Center(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: _build9x16PreviewStage(
                          isId: isId,
                          emerald: emerald,
                          gold: gold,
                          cyan: cyan,
                        ),
                      ),
                    ),
                  ),
                  Expanded(
                    flex: 6,
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(8, 12, 18, 24),
                      child: _buildControlsPanel(
                        isId: isId,
                        surface: surface,
                        emerald: emerald,
                        cyan: cyan,
                        gold: gold,
                      ),
                    ),
                  ),
                ],
              )
            : SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Center(
                      child: SizedBox(
                        height: 410,
                        child: _build9x16PreviewStage(
                          isId: isId,
                          emerald: emerald,
                          gold: gold,
                          cyan: cyan,
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    _buildControlsPanel(
                      isId: isId,
                      surface: surface,
                      emerald: emerald,
                      cyan: cyan,
                      gold: gold,
                    ),
                  ],
                ),
              ),
      ),
    );
  }

  Widget _build9x16PreviewStage({
    required bool isId,
    required Color emerald,
    required Color gold,
    required Color cyan,
  }) {
    final preset = _presets[_presetIdx];
    final rq.QuranVerse? verse = _repo.getVerse(_surah, _activeAyah);
    final String surahName = QuranMetadata.getSurahNameArabic(_surah);

    return AspectRatio(
      aspectRatio: 9 / 16,
      child: RepaintBoundary(
        key: _canvasBoundaryKey,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(22),
          child: Stack(
            fit: StackFit.expand,
            children: [
              // 1. Live Camera OR Uploaded Video OR Uploaded Photo OR Curated Gradient
              if (_liveCameraActive && _cameraRenderer != null)
                rtc.RTCVideoView(
                  _cameraRenderer!,
                  objectFit:
                      rtc.RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
                  mirror: _liveCameraFront,
                )
              else if (_uploadedVideoUrl != null)
                buildWebLoopingVideoBg(_uploadedVideoUrl!)
              else if (_uploadedBgImage != null)
                ImageFiltered(
                  imageFilter: ui.ImageFilter.blur(
                    sigmaX: _bgBlur,
                    sigmaY: _bgBlur,
                  ),
                  child: Image.memory(
                    _uploadedBgImage!,
                    fit: BoxFit.cover,
                  ),
                )
              else
                Container(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: preset.colors,
                    ),
                  ),
                ),

              // 2. Cinematic dark vignette overlay for crisp Arabic legibility
              Container(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Colors.black.withValues(alpha: (_bgDim * 0.85).clamp(0.1, 0.9)),
                      Colors.black.withValues(alpha: _bgDim.clamp(0.15, 0.9)),
                      Colors.black.withValues(alpha: (_bgDim * 1.15).clamp(0.2, 0.95)),
                    ],
                  ),
                ),
              ),

              // 3. Foreground Content (Top Surah badge + Center Backlight Ayah + Bottom Visualizer)
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 22, 18, 20),
                child: Column(
                  children: [
                    // Top Surah & Watermark header
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Flexible(
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 4),
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: 0.42),
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(
                                color: gold.withValues(alpha: 0.55),
                              ),
                            ),
                            child: Text(
                              '$surahName • $_surah:$_activeAyah',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 11,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ),
                        if (_showWatermark) ...[
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 3),
                            decoration: BoxDecoration(
                              color: emerald.withValues(alpha: 0.24),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: const Text(
                              'MI-QRO',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 10,
                                fontWeight: FontWeight.w900,
                                letterSpacing: 0.8,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),

                    const Spacer(),

                    // Center Quran Ayah with Live Word-by-Word Gold Backlight
                    if (verse != null)
                      Directionality(
                        textDirection: TextDirection.rtl,
                        child: Wrap(
                          alignment: WrapAlignment.center,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: 5,
                          runSpacing: 7,
                          children: [
                            for (int w = 0; w < verse.uthmaniWords.length; w++)
                              AnimatedContainer(
                                duration: const Duration(milliseconds: 140),
                                padding: EdgeInsets.symmetric(
                                  horizontal: w == _activeWordIdx ? 9 : 3,
                                  vertical: 3,
                                ),
                                decoration: w == _activeWordIdx
                                    ? BoxDecoration(
                                        color: gold.withValues(alpha: 0.30),
                                        borderRadius: BorderRadius.circular(9),
                                        border: Border.all(
                                          color: gold.withValues(alpha: 0.92),
                                          width: 1.3,
                                        ),
                                        boxShadow: [
                                          BoxShadow(
                                            color: gold.withValues(alpha: 0.42),
                                            blurRadius: 12,
                                          ),
                                        ],
                                      )
                                    : const BoxDecoration(
                                        color: Colors.transparent),
                                child: Text(
                                  verse.uthmaniWords[w],
                                  style: TextStyle(
                                    fontFamily: 'HafsSmart',
                                    fontSize: w == _activeWordIdx ? 25 : 22,
                                    height: 1.5,
                                    color: w == _activeWordIdx
                                        ? Colors.white
                                        : (w < _activeWordIdx
                                            ? const Color(0xFF6EE7B7)
                                            : Colors.white
                                                .withValues(alpha: 0.92)),
                                    shadows: const [
                                      Shadow(
                                        color: Colors.black87,
                                        blurRadius: 6,
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            Text(
                              '﴿$_activeAyah﴾',
                              style: TextStyle(
                                fontFamily: 'HafsSmart',
                                fontSize: 19,
                                color: gold,
                              ),
                            ),
                          ],
                        ),
                      )
                    else
                      Text(
                        isId ? 'Memuat ayat...' : 'Loading ayah...',
                        style: const TextStyle(color: Colors.white70),
                      ),

                    const Spacer(),

                    // Animated Audio Equalizer Visualizer
                    if (_showVisualizer) ...[
                      SizedBox(
                        height: 26,
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: List.generate(14, (i) {
                            final double amp = _isPreviewPlaying
                                ? (0.25 +
                                    0.75 *
                                        ((math.sin(_wavePhase + i * 0.55) + 1) /
                                            2))
                                : (0.22 + 0.18 * math.sin(i * 0.7).abs());
                            return Container(
                              width: 3.5,
                              height: 24 * amp,
                              margin: const EdgeInsets.symmetric(horizontal: 2),
                              decoration: BoxDecoration(
                                color: (i.isEven ? gold : emerald)
                                    .withValues(alpha: 0.85),
                                borderRadius: BorderRadius.circular(4),
                              ),
                            );
                          }),
                        ),
                      ),
                      const SizedBox(height: 8),
                    ],

                    // Bottom Qori / Practice Studio Credit
                    Text(
                      _audioSource == _ReelAudioSource.qori
                          ? '🎙️ ${_selectedQari.name}'
                          : '🎵 ${_studioAudioLabel ?? "Practice Studio"}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.82),
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildControlsPanel({
    required bool isId,
    required Color surface,
    required Color emerald,
    required Color cyan,
    required Color gold,
  }) {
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
        // 1. Preview & Share Actions
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            FilledButton.icon(
              key: const ValueKey('murottal_video_preview_btn'),
              style: FilledButton.styleFrom(
                backgroundColor:
                    _isPreviewPlaying ? const Color(0xFFEF4444) : cyan,
                foregroundColor: Colors.white,
              ),
              onPressed: () {
                if (_isPreviewPlaying) {
                  _stopPreview();
                } else {
                  unawaited(_startPreview());
                }
              },
              icon: Icon(
                _isPreviewPlaying
                    ? Icons.stop_rounded
                    : Icons.play_arrow_rounded,
                size: 19,
              ),
              label: Text(
                _isPreviewPlaying
                    ? (isId ? 'Stop Preview' : 'Stop Preview')
                    : (isId ? 'Putar Preview' : 'Play Preview'),
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
            ),
            OutlinedButton.icon(
              key: const ValueKey('murottal_video_poster_btn'),
              style: OutlinedButton.styleFrom(
                foregroundColor: gold,
                side: BorderSide(color: gold.withValues(alpha: 0.55)),
              ),
              onPressed: _isExportingImage
                  ? null
                  : () => unawaited(_exportAndSharePoster9x16()),
              icon: const Icon(Icons.share_rounded, size: 17),
              label: Text(
                isId ? 'Share Poster 9:16' : 'Share 9:16 Poster',
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
            ),
          ],
        ),

        const SizedBox(height: 12),

        // 2. Background Image Upload & Presets Card
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Icon(Icons.image_rounded, size: 17, color: Color(0xFF10B981)),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      isId
                          ? '1. Latar 9:16 (Foto / Video / Kamera)'
                          : '1. 9:16 Backdrop (Photo / Video / Camera)',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              // 4 Visual Media Sources: Upload Photo | Camera Photo | Upload Video | Direct Live Camera
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  FilledButton.tonalIcon(
                    key: const ValueKey('murottal_video_upload_img_btn'),
                    style: FilledButton.styleFrom(
                      backgroundColor: _uploadedBgImage != null
                          ? emerald.withValues(alpha: 0.28)
                          : emerald.withValues(alpha: 0.14),
                      foregroundColor: emerald,
                      visualDensity: VisualDensity.compact,
                    ),
                    onPressed: () => unawaited(_pickBackgroundPhoto()),
                    icon: const Icon(Icons.photo_library_rounded, size: 15),
                    label: Text(
                      isId ? 'Upload Foto' : 'Photo',
                      style: const TextStyle(
                          fontSize: 11, fontWeight: FontWeight.w800),
                    ),
                  ),
                  FilledButton.tonalIcon(
                    key: const ValueKey('murottal_video_upload_vid_btn'),
                    style: FilledButton.styleFrom(
                      backgroundColor: _uploadedVideoUrl != null
                          ? cyan.withValues(alpha: 0.28)
                          : cyan.withValues(alpha: 0.14),
                      foregroundColor: cyan,
                      visualDensity: VisualDensity.compact,
                    ),
                    onPressed: () => unawaited(_pickVideoBackground()),
                    icon: const Icon(Icons.video_library_rounded, size: 15),
                    label: Text(
                      isId ? 'Upload Video' : 'Video',
                      style: const TextStyle(
                          fontSize: 11, fontWeight: FontWeight.w800),
                    ),
                  ),
                  FilledButton.tonalIcon(
                    key: const ValueKey('murottal_video_live_cam_btn'),
                    style: FilledButton.styleFrom(
                      backgroundColor: _liveCameraActive
                          ? const Color(0xFFEF4444).withValues(alpha: 0.24)
                          : gold.withValues(alpha: 0.16),
                      foregroundColor: _liveCameraActive
                          ? const Color(0xFFFCA5A5)
                          : gold,
                      visualDensity: VisualDensity.compact,
                    ),
                    onPressed: _liveCameraStarting
                        ? null
                        : () {
                            if (_liveCameraActive) {
                              unawaited(_stopLiveCamera());
                            } else {
                              unawaited(_startLiveCamera());
                            }
                          },
                    icon: Icon(
                      _liveCameraActive
                          ? Icons.videocam_off_rounded
                          : Icons.videocam_rounded,
                      size: 15,
                    ),
                    label: Text(
                      _liveCameraActive
                          ? (isId ? 'Matikan Cam' : 'Stop Cam')
                          : (isId ? 'Kamera Live' : 'Live Cam'),
                      style: const TextStyle(
                          fontSize: 11, fontWeight: FontWeight.w800),
                    ),
                  ),
                  if (_liveCameraActive)
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.white,
                        side: BorderSide(
                            color: Colors.white.withValues(alpha: 0.25)),
                        visualDensity: VisualDensity.compact,
                      ),
                      onPressed: _liveCameraStarting
                          ? null
                          : () => unawaited(
                              _startLiveCamera(front: !_liveCameraFront)),
                      icon: const Icon(Icons.cameraswitch_rounded, size: 15),
                      label: Text(
                        _liveCameraFront
                            ? (isId ? 'Belakang' : 'Rear')
                            : (isId ? 'Depan' : 'Front'),
                        style: const TextStyle(
                            fontSize: 11, fontWeight: FontWeight.w700),
                      ),
                    )
                  else
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: const Color(0xFFCBD5E1),
                        side: BorderSide(
                            color: Colors.white.withValues(alpha: 0.18)),
                        visualDensity: VisualDensity.compact,
                      ),
                      onPressed: () =>
                          unawaited(_pickBackgroundPhoto(captureCamera: true)),
                      icon: const Icon(Icons.camera_alt_rounded, size: 15),
                      label: Text(
                        isId ? 'Foto Kamera' : 'Camera Shot',
                        style: const TextStyle(
                            fontSize: 11, fontWeight: FontWeight.w700),
                      ),
                    ),
                ],
              ),
              if (_uploadedVideoName != null || _uploadedBgName != null) ...[
                const SizedBox(height: 6),
                Text(
                  _uploadedVideoName != null
                      ? '🎞️ $_uploadedVideoName'
                      : '🖼️ $_uploadedBgName',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: cyan.withValues(alpha: 0.85),
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
              const SizedBox(height: 10),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (int i = 0; i < _presets.length; i++)
                    GestureDetector(
                      onTap: () {
                        unawaited(_stopLiveCamera(updateUi: false));
                        revokeMediaObjectUrlInBrowser(_uploadedVideoUrl);
                        setState(() {
                          _uploadedBgImage = null;
                          _uploadedBgName = null;
                          _uploadedVideoUrl = null;
                          _uploadedVideoName = null;
                          _liveCameraActive = false;
                          _presetIdx = i;
                        });
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 6),
                        decoration: BoxDecoration(
                          gradient: LinearGradient(colors: _presets[i].colors),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: (_uploadedBgImage == null &&
                                    _uploadedVideoUrl == null &&
                                    !_liveCameraActive &&
                                    _presetIdx == i)
                                ? emerald
                                : Colors.white.withValues(alpha: 0.15),
                            width: (_uploadedBgImage == null &&
                                    _uploadedVideoUrl == null &&
                                    !_liveCameraActive &&
                                    _presetIdx == i)
                                ? 1.8
                                : 1.0,
                          ),
                        ),
                        child: Text(
                          isId ? _presets[i].labelId : _presets[i].labelEn,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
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
                    isId ? 'Gelap:' : 'Dim:',
                    style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 11.5),
                  ),
                  Expanded(
                    child: Slider(
                      value: _bgDim,
                      min: 0.20,
                      max: 0.85,
                      activeColor: emerald,
                      onChanged: (v) => setState(() => _bgDim = v),
                    ),
                  ),
                  if (_uploadedBgImage != null) ...[
                    Text(
                      'Blur:',
                      style:
                          const TextStyle(color: Color(0xFF94A3B8), fontSize: 11.5),
                    ),
                    SizedBox(
                      width: 90,
                      child: Slider(
                        value: _bgBlur,
                        min: 0.0,
                        max: 10.0,
                        activeColor: cyan,
                        onChanged: (v) => setState(() => _bgBlur = v),
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),

        const SizedBox(height: 12),

        // 3. Surah/Ayah & Audio Source (Qori OR Practice Studio Audio)
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Icon(Icons.audiotrack_rounded, size: 17, color: Color(0xFF38BDF8)),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      isId ? '2. Ayat & Sumber Audio' : '2. Ayah & Audio Source',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: _pickSurahRangeDialog,
                    child: Text(
                      '${QuranMetadata.getSurahNameArabic(_surah)} ($_startAyah–$_endAyah) ▾',
                      style: TextStyle(
                        color: emerald,
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              // Audio source switch: Qori vs Practice Studio
              Container(
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.04),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: GestureDetector(
                        onTap: () {
                          _stopPreview();
                          setState(() => _audioSource = _ReelAudioSource.qori);
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(vertical: 7),
                          decoration: BoxDecoration(
                            color: _audioSource == _ReelAudioSource.qori
                                ? cyan.withValues(alpha: 0.22)
                                : Colors.transparent,
                            borderRadius: BorderRadius.circular(7),
                          ),
                          child: Text(
                            isId ? '🎙️ Pilih Qori' : '🎙️ Select Qari',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: _audioSource == _ReelAudioSource.qori
                                  ? cyan
                                  : const Color(0xFF94A3B8),
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ),
                    ),
                    Expanded(
                      child: GestureDetector(
                        onTap: () {
                          _stopPreview();
                          setState(() =>
                              _audioSource = _ReelAudioSource.practiceStudio);
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(vertical: 7),
                          decoration: BoxDecoration(
                            color:
                                _audioSource == _ReelAudioSource.practiceStudio
                                    ? gold.withValues(alpha: 0.22)
                                    : Colors.transparent,
                            borderRadius: BorderRadius.circular(7),
                          ),
                          child: Text(
                            isId ? '🎵 Audio Studio' : '🎵 Practice Studio',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: _audioSource ==
                                      _ReelAudioSource.practiceStudio
                                  ? gold
                                  : const Color(0xFF94A3B8),
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              if (_audioSource == _ReelAudioSource.qori)
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: QariCatalog.all.map((q) {
                    final sel = q.id == _selectedQari.id;
                    return ChoiceChip(
                      label: Text(q.shortName),
                      selected: sel,
                      selectedColor: cyan.withValues(alpha: 0.22),
                      backgroundColor: Colors.white.withValues(alpha: 0.04),
                      labelStyle: TextStyle(
                        color: sel ? cyan : const Color(0xFFCBD5E1),
                        fontSize: 11.5,
                        fontWeight: FontWeight.w800,
                      ),
                      visualDensity: VisualDensity.compact,
                      onSelected: (_) {
                        setState(() => _selectedQari = q);
                        unawaited(QuranAudioService.instance.setQari(q));
                      },
                    );
                  }).toList(),
                )
              else if (studioSources.isEmpty && _studioWavBytes == null)
                Text(
                  isId
                      ? 'Belum ada rekaman / audio custom di Practice Studio. Rekam suara atau upload MP3/YouTube di Practice Studio terlebih dahulu.'
                      : 'No saved Practice Studio takes or custom audio yet. Record or upload in Practice Studio first.',
                  style:
                      const TextStyle(color: Color(0xFF94A3B8), fontSize: 11.5),
                )
              else
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: studioSources.map((src) {
                    final sel = identical(_studioWavBytes, src.wav);
                    return ChoiceChip(
                      label: Text(src.label),
                      selected: sel,
                      selectedColor: gold.withValues(alpha: 0.22),
                      backgroundColor: Colors.white.withValues(alpha: 0.04),
                      labelStyle: TextStyle(
                        color: sel ? gold : const Color(0xFFCBD5E1),
                        fontSize: 11.5,
                        fontWeight: FontWeight.w800,
                      ),
                      visualDensity: VisualDensity.compact,
                      onSelected: (_) => setState(() {
                        _studioWavBytes = src.wav;
                        _studioAudioLabel = src.label;
                      }),
                    );
                  }).toList(),
                ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 12,
                children: [
                  FilterChip(
                    label: Text(isId ? 'Visualizer Suara' : 'Audio Wave'),
                    selected: _showVisualizer,
                    selectedColor: emerald.withValues(alpha: 0.2),
                    checkmarkColor: emerald,
                    labelStyle: TextStyle(
                      color: _showVisualizer ? emerald : const Color(0xFF94A3B8),
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                    ),
                    visualDensity: VisualDensity.compact,
                    onSelected: (v) => setState(() => _showVisualizer = v),
                  ),
                  FilterChip(
                    label: const Text('Badge MI-QRO'),
                    selected: _showWatermark,
                    selectedColor: emerald.withValues(alpha: 0.2),
                    checkmarkColor: emerald,
                    labelStyle: TextStyle(
                      color: _showWatermark ? emerald : const Color(0xFF94A3B8),
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                    ),
                    visualDensity: VisualDensity.compact,
                    onSelected: (v) => setState(() => _showWatermark = v),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}
