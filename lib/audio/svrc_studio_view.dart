import 'dart:async';
import 'dart:io' as io;
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';
import 'package:share_plus/share_plus.dart';
import 'maqam_tone_synthesizer.dart';
import 'nagham_audio_import.dart';
import 'practice_studio_painters.dart';
import 'svrc_voice_engine.dart';

class SvrcStudioView extends StatefulWidget {
  final bool isDesktop;

  const SvrcStudioView({super.key, this.isDesktop = false});

  @override
  State<SvrcStudioView> createState() => _SvrcStudioViewState();
}

class _SvrcStudioViewState extends State<SvrcStudioView> {
  final SvrcEngineManager _manager = SvrcEngineManager.instance;
  final MaqamToneSynthesizer _synth = MaqamToneSynthesizer.instance;

  // Source Voice state (local only)
  AudioRecorder? _recorder;
  StreamSubscription<Uint8List>? _micSub;
  final List<int> _recordedPcm = <int>[];
  bool _isRecording = false;
  int _recSec = 0;
  Timer? _recTimer;
  String _sourceLabel = 'Belum ada rekaman / audio sumber';
  Float32List? _sourceSamples16k;
  Uint8List? _sourceWavBytes;
  List<double> _sourceWaveform = const [];

  // Reference Voice state
  SvrcReferencePreset? _selectedPreset;
  Float32List? _importedRefSamples16k;
  Uint8List? _importedRefWavBytes;

  // Voice Conversion Settings
  SvrcConversionSettings _settings = const SvrcConversionSettings();

  // Conversion execution & result state
  bool _isConverting = false;
  bool _cancelRequested = false;
  double _convertProgress = 0.0;
  String _convertStage = '';
  SvrcConversionResult? _lastResult;
  bool _abListenAi = false; // false = Original Voice, true = AI Voice
  String? _activePlayingTag; // 'source', 'ref', 'result_orig', 'result_ai'

  @override
  void initState() {
    super.initState();
    _manager.addListener(_onManagerChanged);
    unawaited(_manager.init().then((_) {
      if (!mounted) return;
      if (_selectedPreset == null && _manager.presets.isNotEmpty) {
        setState(() => _selectedPreset = _manager.presets.first);
      }
    }));
  }

  @override
  void dispose() {
    _manager.removeListener(_onManagerChanged);
    _recTimer?.cancel();
    unawaited(_stopRecording(keepAudio: false));
    super.dispose();
  }

  void _onManagerChanged() {
    if (mounted) setState(() {});
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg), duration: const Duration(seconds: 3)),
    );
  }

  List<double> _computeBars(Float32List samples, {int count = 64}) {
    if (samples.length < count) return const [];
    final int step = math.max(1, samples.length ~/ count);
    final raw = <double>[];
    double maxR = 1e-4;
    for (int b = 0; b < count; b++) {
      final int s = b * step;
      final int e = b == count - 1 ? samples.length : math.min(samples.length, s + step);
      double sumSq = 0.0;
      for (int i = s; i < e; i++) {
        sumSq += samples[i] * samples[i];
      }
      final rms = math.sqrt(sumSq / math.max(1, e - s));
      if (rms > maxR) maxR = rms;
      raw.add(rms);
    }
    return raw.map((r) => (r / maxR).clamp(0.06, 1.0)).toList(growable: false);
  }

  Future<void> _toggleRecordSource() async {
    if (_isRecording) {
      await _stopRecording(keepAudio: true);
      return;
    }
    await _synth.stop();
    try {
      final rec = AudioRecorder();
      final ok = await rec.hasPermission();
      if (!ok) {
        await rec.dispose();
        _toast('Izin mikrofon ditolak.');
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
      _recordedPcm.clear();
      _isRecording = true;
      _recSec = 0;
      _recTimer?.cancel();
      _recTimer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted && _isRecording) setState(() => _recSec++);
      });
      _micSub = stream.listen((bytes) {
        if (!_isRecording || bytes.length < 2) return;
        final aligned = bytes.offsetInBytes % 2 != 0
            ? Uint8List.fromList(bytes)
            : bytes;
        final i16 = Int16List.view(
          aligned.buffer,
          aligned.offsetInBytes,
          aligned.lengthInBytes ~/ 2,
        );
        _recordedPcm.addAll(i16);
      });
      if (mounted) setState(() {});
    } catch (e) {
      _isRecording = false;
      _toast('Gagal merekam: $e');
    }
  }

  Future<void> _stopRecording({bool keepAudio = true}) async {
    _isRecording = false;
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

    if (keepAudio && _recordedPcm.length >= 1600) {
      final pcm = Int16List.fromList(_recordedPcm);
      final floats = Float32List(pcm.length);
      for (int i = 0; i < pcm.length; i++) {
        floats[i] = pcm[i] / 32768.0;
      }
      final wav = MaqamToneSynthesizer.encodeWavMono16(pcm, sampleRate: 16000);
      final dur = pcm.length / 16000.0;
      if (mounted) {
        setState(() {
          _sourceSamples16k = floats;
          _sourceWavBytes = wav;
          _sourceWaveform = _computeBars(floats);
          _sourceLabel = 'Rekaman Mic (${dur.toStringAsFixed(1)} d)';
        });
      }
    } else if (mounted) {
      setState(() {});
    }
  }

  Future<void> _importSourceAudio() async {
    final imported = await pickAndDecodeAudioFile16kHz();
    if (imported == null || !mounted) {
      if (mounted && !supportsBrowserAudioImport) {
        _toast('Pemilih audio hanya tersedia di Android & Web.');
      }
      return;
    }
    final pcm = Int16List(imported.samples16kHz.length);
    for (int i = 0; i < imported.samples16kHz.length; i++) {
      pcm[i] = (imported.samples16kHz[i] * 32767.0).round().clamp(-32767, 32767);
    }
    final wav = MaqamToneSynthesizer.encodeWavMono16(pcm, sampleRate: 16000);
    setState(() {
      _sourceSamples16k = imported.samples16kHz;
      _sourceWavBytes = wav;
      _sourceWaveform = _computeBars(imported.samples16kHz);
      _sourceLabel =
          '${imported.fileName} (${imported.durationSec.toStringAsFixed(1)} d)';
    });
  }

  void _deleteSourceAudio() {
    unawaited(_synth.stop());
    setState(() {
      _sourceSamples16k = null;
      _sourceWavBytes = null;
      _sourceWaveform = const [];
      _sourceLabel = 'Belum ada rekaman / audio sumber';
      _lastResult = null;
      _activePlayingTag = null;
    });
  }

  Future<void> _playWavBytes(Uint8List wav, String tag) async {
    if (_synth.isPlaying && _activePlayingTag == tag) {
      await _synth.stop();
      setState(() => _activePlayingTag = null);
      return;
    }
    setState(() => _activePlayingTag = tag);
    await _synth.playWavBytes(
      wav,
      volume: _settings.volume,
      onCompleted: () {
        if (mounted) setState(() => _activePlayingTag = null);
      },
    );
  }

  Future<void> _previewReference() async {
    final p = _selectedPreset;
    if (p == null) return;
    if (_synth.isPlaying && _activePlayingTag == 'ref') {
      await _synth.stop();
      setState(() => _activePlayingTag = null);
      return;
    }
    if (p.id == 'imported_custom_ref' && _importedRefWavBytes != null) {
      await _playWavBytes(_importedRefWavBytes!, 'ref');
      return;
    }
    if (p.localWavPath != null && !kIsWeb) {
      setState(() => _activePlayingTag = 'ref');
      await _synth.playFileOrUrl(
        p.localWavPath!,
        isLocalFile: true,
        clipId: p.id,
        volume: _settings.volume,
        onCompleted: () {
          if (mounted) setState(() => _activePlayingTag = null);
        },
      );
      return;
    }
    if (p.assetPath != null) {
      setState(() => _activePlayingTag = 'ref');
      await _synth.playAsset(
        p.assetPath!,
        clipId: p.id,
        volume: _settings.volume,
        onCompleted: () {
          if (mounted) setState(() => _activePlayingTag = null);
        },
      );
    }
  }

  Future<void> _importReferenceAudio() async {
    final imported = await pickAndDecodeAudioFile16kHz();
    if (imported == null || !mounted) return;
    final pcm = Int16List(imported.samples16kHz.length);
    for (int i = 0; i < imported.samples16kHz.length; i++) {
      pcm[i] = (imported.samples16kHz[i] * 32767.0).round().clamp(-32767, 32767);
    }
    final wav = MaqamToneSynthesizer.encodeWavMono16(pcm, sampleRate: 16000);
    String? savedPath;
    if (!kIsWeb) {
      try {
        final docs = await getApplicationDocumentsDirectory();
        final dir = io.Directory('${docs.path}${io.Platform.pathSeparator}svrc_refs');
        if (!await dir.exists()) await dir.create(recursive: true);
        final file = io.File(
            '${dir.path}${io.Platform.pathSeparator}ref_${DateTime.now().millisecondsSinceEpoch}.wav');
        await file.writeAsBytes(wav);
        savedPath = file.path;
      } catch (_) {}
    }
    final preset = SvrcReferencePreset(
      id: savedPath != null
          ? 'custom_${DateTime.now().millisecondsSinceEpoch}'
          : 'imported_custom_ref',
      name: imported.fileName,
      category: SvrcPresetCategory.userCustomVoice,
      localWavPath: savedPath,
      durationSec: imported.durationSec,
    );
    if (savedPath != null) {
      await _manager.addCustomPreset(preset);
    }
    if (!mounted) return;
    setState(() {
      _importedRefSamples16k = imported.samples16kHz;
      _importedRefWavBytes = wav;
      _selectedPreset = preset;
    });
  }

  Future<void> _openPresetPickerSheet() async {
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: StudioPalette.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (dlgCtx) => SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Select Reference Voice Preset',
                style: TextStyle(
                  fontFamily: 'cairo',
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                  color: StudioPalette.textPrimary,
                ),
              ),
              const SizedBox(height: 8),
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: _manager.presets.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 6),
                  itemBuilder: (_, idx) {
                    final p = _manager.presets[idx];
                    final selected = _selectedPreset?.id == p.id;
                    return ListTile(
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                        side: BorderSide(
                          color: selected
                              ? StudioPalette.cyan
                              : StudioPalette.border,
                        ),
                      ),
                      tileColor: StudioPalette.bgCanvas,
                      title: Text(
                        p.name,
                        style: const TextStyle(
                          fontFamily: 'cairo',
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: StudioPalette.textPrimary,
                        ),
                      ),
                      subtitle: Text(
                        '${p.category.label} • ${p.durationSec.toStringAsFixed(1)}s',
                        style: const TextStyle(
                          fontFamily: 'cairo',
                          fontSize: 10.5,
                          color: StudioPalette.textSecondary,
                        ),
                      ),
                      trailing: selected
                          ? const Icon(Icons.check_circle_rounded,
                              color: StudioPalette.cyan)
                          : null,
                      onTap: () {
                        setState(() => _selectedPreset = p);
                        Navigator.of(dlgCtx).pop();
                      },
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _renameSelectedPreset() async {
    final p = _selectedPreset;
    if (p == null) return;
    final ctrl = TextEditingController(text: p.name);
    final res = await showDialog<String>(
      context: context,
      builder: (dlgCtx) => AlertDialog(
        backgroundColor: StudioPalette.surface,
        title: const Text(
          'Edit Nama Preset',
          style: TextStyle(
            fontFamily: 'cairo',
            fontSize: 14,
            fontWeight: FontWeight.w800,
            color: StudioPalette.textPrimary,
          ),
        ),
        content: TextField(
          controller: ctrl,
          style: const TextStyle(color: StudioPalette.textPrimary),
          decoration: const InputDecoration(border: OutlineInputBorder()),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dlgCtx).pop(),
            child: const Text('Batal'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(dlgCtx).pop(ctrl.text.trim()),
            child: const Text('Simpan'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (res != null && res.isNotEmpty) {
      await _manager.renamePreset(p.id, res);
      if (mounted) setState(() {});
    }
  }

  Future<void> _runConversion() async {
    if (_sourceSamples16k == null || _sourceSamples16k!.length < 1600) {
      _toast('Rekam atau impor Source Voice terlebih dahulu.');
      return;
    }
    if (_selectedPreset == null) {
      _toast('Pilih Reference Voice terlebih dahulu.');
      return;
    }

    setState(() {
      _isConverting = true;
      _cancelRequested = false;
      _convertProgress = 0.08;
      _convertStage = 'Memeriksa kesiapan model ONNX lokal...';
    });

    final refSamples = _importedRefSamples16k ?? Float32List(1600);
    final res = await _manager.activeEngine.convert(
      source16kHz: _sourceSamples16k!,
      reference16kHz: refSamples,
      settings: _settings,
      modelDir: _manager.modelDir,
      onProgress: (p, stage) {
        if (mounted) {
          setState(() {
            _convertProgress = p;
            _convertStage = stage;
          });
        }
      },
      isCancelled: () => _cancelRequested,
    );

    if (!mounted) return;
    setState(() {
      _isConverting = false;
      _lastResult = res;
      _convertProgress = res.success ? 1.0 : 0.0;
      _convertStage = res.success ? 'Konversi selesai' : (res.errorMessage ?? '');
    });
    if (!res.success && res.errorMessage != null) {
      _toast(res.errorMessage!);
    }
  }

  Future<void> _configureModelCdnUrl() async {
    final ctrl = TextEditingController(text: _manager.modelCdnBaseUrl);
    final saved = await showDialog<String>(
      context: context,
      builder: (dlgCtx) => AlertDialog(
        backgroundColor: StudioPalette.surface,
        title: const Text(
          'URL CDN Model ONNX',
          style: TextStyle(
            fontFamily: 'cairo',
            fontSize: 14,
            fontWeight: FontWeight.w800,
            color: StudioPalette.textPrimary,
          ),
        ),
        content: TextField(
          controller: ctrl,
          style: const TextStyle(color: StudioPalette.textPrimary, fontSize: 12),
          decoration: const InputDecoration(
            hintText: 'https://cdn.domain-anda.com/svrc-models',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dlgCtx).pop(),
            child: const Text('Batal'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(dlgCtx).pop(ctrl.text.trim()),
            child: const Text('Simpan'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (saved != null) {
      await _manager.setModelCdnBaseUrl(saved);
    }
  }

  Future<void> _showSvrcUserGuide() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: StudioPalette.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (dlgCtx) => SafeArea(
        top: false,
        child: DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.78,
          maxChildSize: 0.92,
          minChildSize: 0.45,
          builder: (_, scrollCtrl) => ListView(
            controller: scrollCtrl,
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
            children: [
              Row(
                children: [
                  const Icon(Icons.menu_book_rounded,
                      color: StudioPalette.goldGlow, size: 20),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Text(
                      'Panduan Pengguna — AI Maqom Voice Studio (SVRC)',
                      style: TextStyle(
                        fontFamily: 'cairo',
                        fontSize: 13.5,
                        fontWeight: FontWeight.w900,
                        color: StudioPalette.textPrimary,
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(dlgCtx).pop(),
                    icon: const Icon(Icons.close_rounded,
                        color: StudioPalette.textSecondary),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              _guideStep(
                'Langkah 1 — Siapkan Suara Sumber (Source Voice)',
                'Tekan "Record" untuk merekam bacaan tilawah Anda (16 kHz jernih), atau tekan "Import Audio" untuk memilih file MP3, WAV, atau M4A dari perangkat. Anda dapat memutar ulang (Play), melihat bentuk gelombang (waveform), atau menghapus (Delete) jika ingin mengulang.',
              ),
              _guideStep(
                'Langkah 2 — Pilih Suara Referensi (Reference Voice)',
                'Tekan "Select Reference Audio" untuk memilih karakter suara dari preset lokal (Arabic Vocal, Qori Style, Nasheed, Soft Vocal, Deep Male Vocal, atau User Custom Voice), atau tekan "Import" untuk memakai contoh audio referensi Anda sendiri. Anda bisa menekan ikon Play untuk pratinjau dan ikon Pensil untuk mengganti nama preset.',
              ),
              _guideStep(
                'Langkah 3 — Atur Parameter Suara (Voice Settings)',
                '• Pitch Control (-12 s/d +12 st): menaikkan atau menurunkan tinggi nada.\n'
                    '• Voice Similarity (0–100%): seberapa dekat karakter warna suara mengikuti referensi.\n'
                    '• Conversion Strength (0–100%): intensitas transformasi vokal (default 80% agar tetap natural).\n'
                    '• F0 Condition (Aktif): menjaga melodi asli, cengkok Maqam, dan panjang mad/tajwid agar tidak rusak.\n'
                    '• Vocal Enhancement: memperjelas kejernihan vokal.',
              ),
              _guideStep(
                'Langkah 4 — Unduh Model Offline (0 KB di APK) & Konversi',
                'Agar ukuran aplikasi di Play Store tetap ringan, model AI ONNX (RVC v2 / Seed-VC) tidak dibundel di APK. Pastikan toggle "Unduh otomatis model setelah install" aktif dan URL CDN Model sudah terisi, atau tekan "Unduh Model". Setelah status menunjukkan "Siap Offline", tekan "✨ CONVERT VOICE" untuk memproses di perangkat tanpa internet.',
              ),
              _guideStep(
                'Langkah 5 — Bandingkan & Simpan Hasil (A/B Result)',
                'Gunakan tombol "Original Voice" dan "AI Voice" untuk membandingkan hasil sebelum & sesudah konversi secara langsung. Tekan "Save Audio" atau "Export WAV" untuk menyimpan/membagikan audio hasil ke perangkat Anda.',
              ),
              _guideStep(
                'Privasi & Keamanan Data',
                'Your voice recordings stay on your device. Seluruh rekaman suara, file referensi, dan pemrosesan konversi disimpan serta dijalankan secara lokal di perangkat Anda.',
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _guideStep(String title, String body) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: StudioPalette.bgCanvas,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: StudioPalette.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(
              fontFamily: 'cairo',
              fontSize: 11.8,
              fontWeight: FontWeight.w800,
              color: StudioPalette.cyan,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            body,
            style: const TextStyle(
              fontFamily: 'cairo',
              fontSize: 10.8,
              height: 1.4,
              color: StudioPalette.textSecondary,
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _exportAudio({required bool asMp3}) async {
    final wav = (_abListenAi && _lastResult?.outputWavBytes != null)
        ? _lastResult!.outputWavBytes
        : _sourceWavBytes;
    if (wav == null) {
      _toast('Belum ada audio untuk diekspor.');
      return;
    }
    if (asMp3) {
      _toast(
        'Ekspor on-device menggunakan format WAV (lossless 16 kHz) karena encoder MP3 belum dibundel.',
      );
    }
    if (kIsWeb) {
      _toast('Audio WAV siap (${(wav.length / 1024).round()} KB).');
      return;
    }
    try {
      final docs = await getApplicationDocumentsDirectory();
      final file = io.File(
        '${docs.path}${io.Platform.pathSeparator}svrc_export_${DateTime.now().millisecondsSinceEpoch}.wav',
      );
      await file.writeAsBytes(wav);
      await Share.shareXFiles(
        [XFile(file.path, mimeType: 'audio/wav')],
        text: 'Mi-Qro AI Maqom Voice Studio',
      );
    } catch (e) {
      _toast('Gagal mengekspor: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final engine = _manager.activeEngine;
    final ready = _manager.status == SvrcEngineStatus.ready;
    final hasAiResult =
        _lastResult?.success == true && _lastResult?.outputWavBytes != null;

    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          colors: [Color(0xFFF0F9FF), Color(0xFFF5F3FF), Color(0xFFECFDF5)],
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
        ),
      ),
      child: ListView(
        padding: EdgeInsets.fromLTRB(
          widget.isDesktop ? 20 : 14,
          14,
          widget.isDesktop ? 20 : 14,
          28,
        ),
        children: [
          // HERO BANNER — Colorful MI-Hafiz Pro Style
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [
                  Color(0xFF6366F1),
                  Color(0xFF8B5CF6),
                  Color(0xFF0EA5E9),
                ],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(20),
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFF6366F1).withValues(alpha: 0.28),
                  blurRadius: 16,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
            child: Row(
              children: [
                Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(15),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.14),
                        blurRadius: 8,
                        offset: const Offset(0, 3),
                      ),
                    ],
                  ),
                  child: const Icon(
                    Icons.auto_awesome_rounded,
                    color: Color(0xFF7C3AED),
                    size: 26,
                  ),
                ),
                const SizedBox(width: 12),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'MAQOM VOICE STUDIO',
                        style: TextStyle(
                          fontFamily: 'cairo',
                          fontSize: 15,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 0.5,
                          color: Colors.white,
                        ),
                      ),
                      SizedBox(height: 2),
                      Text(
                        'AI Singing Voice Conversion • Your voice recordings stay on your device.',
                        style: TextStyle(
                          fontFamily: 'cairo',
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFFE0F2FE),
                          height: 1.3,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 6),
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.20),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: IconButton(
                    padding: EdgeInsets.zero,
                    tooltip: 'Panduan SVRC',
                    onPressed: () => unawaited(_showSvrcUserGuide()),
                    icon: const Icon(
                      Icons.help_outline_rounded,
                      color: Colors.white,
                      size: 20,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),

          // SECTION 1: SOURCE VOICE (Sky Blue Pack)
          _sectionCard(
            title: '1. SOURCE VOICE',
            subtitle: 'Rekam bacaan atau impor audio dari perangkat',
            icon: Icons.mic_rounded,
            colorStart: const Color(0xFF0EA5E9),
            colorEnd: const Color(0xFF2563EB),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: _isRecording
                              ? StudioPalette.recordRed
                              : const Color(0xFF0EA5E9),
                          foregroundColor: Colors.white,
                          elevation: 0,
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        onPressed: () => unawaited(_toggleRecordSource()),
                        icon: Icon(
                          _isRecording
                              ? Icons.stop_rounded
                              : Icons.mic_rounded,
                          size: 18,
                        ),
                        label: Text(
                          _isRecording ? 'Stop ($_recSec s)' : 'Record',
                          style: const TextStyle(
                            fontFamily: 'cairo',
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: const Color(0xFF1D4ED8),
                          backgroundColor: const Color(0xFFEFF6FF),
                          side: const BorderSide(color: Color(0xFFBFDBFE)),
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        onPressed: _isRecording
                            ? null
                            : () => unawaited(_importSourceAudio()),
                        icon: const Icon(Icons.upload_file_rounded, size: 18),
                        label: const Text(
                          'Import Audio',
                          style: TextStyle(
                            fontFamily: 'cairo',
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: StudioPalette.border),
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.graphic_eq_rounded,
                        size: 16,
                        color: Color(0xFF0EA5E9),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          _sourceLabel,
                          style: const TextStyle(
                            fontFamily: 'cairo',
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: StudioPalette.textSecondary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                if (_sourceWaveform.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: SizedBox(
                      height: 38,
                      child: CustomPaint(
                        painter: DawWaveformStripPainter(
                          bars: _sourceWaveform,
                          progress: 0.0,
                          referenceCurve: const [],
                          hasActiveReference: false,
                          seedKey: 'svrc_src',
                        ),
                      ),
                    ),
                  ),
                ],
                if (_sourceWavBytes != null) ...[
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      FilledButton.tonalIcon(
                        onPressed: () => unawaited(
                            _playWavBytes(_sourceWavBytes!, 'source')),
                        icon: Icon(
                          _synth.isPlaying && _activePlayingTag == 'source'
                              ? Icons.pause_rounded
                              : Icons.play_arrow_rounded,
                          size: 18,
                        ),
                        label: Text(
                          _synth.isPlaying && _activePlayingTag == 'source'
                              ? 'Pause'
                              : 'Play',
                        ),
                      ),
                      const Spacer(),
                      TextButton.icon(
                        style: TextButton.styleFrom(
                          foregroundColor: StudioPalette.recordRed,
                        ),
                        onPressed: _deleteSourceAudio,
                        icon:
                            const Icon(Icons.delete_outline_rounded, size: 17),
                        label: const Text('Delete'),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 12),

          // SECTION 2: REFERENCE VOICE (Emerald-Teal Pack)
          _sectionCard(
            title: '2. REFERENCE VOICE',
            subtitle: 'Pilih warna suara Qori / vokal target',
            icon: Icons.record_voice_over_rounded,
            colorStart: const Color(0xFF10B981),
            colorEnd: const Color(0xFF0D9488),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: const Color(0xFF0F766E),
                          backgroundColor: const Color(0xFFECFDF5),
                          side: const BorderSide(color: Color(0xFF6EE7B7)),
                          padding: const EdgeInsets.symmetric(vertical: 11),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        onPressed: () => unawaited(_openPresetPickerSheet()),
                        icon: const Icon(Icons.library_music_rounded, size: 17),
                        label: const Text(
                          'Select Reference Audio',
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: 'cairo',
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: StudioPalette.textPrimary,
                        backgroundColor: const Color(0xFFF8FAFC),
                        side: const BorderSide(color: StudioPalette.border),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 11),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      onPressed: () => unawaited(_importReferenceAudio()),
                      icon: const Icon(Icons.add_rounded, size: 17),
                      label: const Text(
                        'Import',
                        style: TextStyle(
                          fontFamily: 'cairo',
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ],
                ),
                if (_selectedPreset != null) ...[
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 12, vertical: 10),
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: [Color(0xFFF0FDF4), Color(0xFFECFEFF)],
                      ),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: const Color(0xFFA7F3D0)),
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 36,
                          height: 36,
                          decoration: BoxDecoration(
                            color: const Color(0xFF10B981)
                                .withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(11),
                          ),
                          child: const Icon(
                            Icons.music_note_rounded,
                            color: Color(0xFF059669),
                            size: 20,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                _selectedPreset!.name,
                                style: const TextStyle(
                                  fontFamily: 'cairo',
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w900,
                                  color: StudioPalette.textPrimary,
                                ),
                              ),
                              Text(
                                '${_selectedPreset!.category.label} • ${_selectedPreset!.durationSec.toStringAsFixed(1)}s',
                                style: const TextStyle(
                                  fontFamily: 'cairo',
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w600,
                                  color: StudioPalette.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: 'Edit Nama Preset',
                          onPressed: () => unawaited(_renameSelectedPreset()),
                          icon: const Icon(Icons.edit_rounded,
                              size: 17, color: StudioPalette.textSecondary),
                        ),
                        IconButton(
                          tooltip: 'Preview Reference',
                          onPressed: () => unawaited(_previewReference()),
                          icon: Icon(
                            _synth.isPlaying && _activePlayingTag == 'ref'
                                ? Icons.pause_circle_filled_rounded
                                : Icons.play_circle_filled_rounded,
                            size: 30,
                            color: const Color(0xFF10B981),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 12),

          // SECTION 3: VOICE SETTINGS (Amber-Orange Pack)
          _sectionCard(
            title: '3. VOICE SETTINGS',
            subtitle: 'Atur nada, kemiripan & kejernihan vokal',
            icon: Icons.tune_rounded,
            colorStart: const Color(0xFFF59E0B),
            colorEnd: const Color(0xFFEA580C),
            child: Column(
              children: [
                _sliderRow(
                  'Pitch Control',
                  '${_settings.pitchSemitones >= 0 ? "+" : ""}${_settings.pitchSemitones.round()} st',
                  _settings.pitchSemitones,
                  -12.0,
                  12.0,
                  const Color(0xFFF59E0B),
                  (v) => setState(
                      () => _settings = _settings.copyWith(pitchSemitones: v)),
                ),
                _sliderRow(
                  'Voice Similarity',
                  '${(_settings.voiceSimilarity * 100).round()}%',
                  _settings.voiceSimilarity,
                  0.0,
                  1.0,
                  const Color(0xFF0EA5E9),
                  (v) => setState(
                      () => _settings = _settings.copyWith(voiceSimilarity: v)),
                ),
                _sliderRow(
                  'Conversion Strength',
                  '${(_settings.conversionStrength * 100).round()}%',
                  _settings.conversionStrength,
                  0.0,
                  1.0,
                  const Color(0xFF8B5CF6),
                  (v) => setState(() =>
                      _settings = _settings.copyWith(conversionStrength: v)),
                ),
                _sliderRow(
                  'Volume',
                  '${(_settings.volume * 100).round()}%',
                  _settings.volume,
                  0.1,
                  1.0,
                  const Color(0xFF10B981),
                  (v) => setState(
                      () => _settings = _settings.copyWith(volume: v)),
                ),
                const Divider(height: 16, color: StudioPalette.border),
                SwitchListTile.adaptive(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  activeTrackColor: const Color(0xFF10B981),
                  title: const Text(
                    'F0 Condition (Pertahankan Melodi & Tajwid)',
                    style: TextStyle(
                      fontFamily: 'cairo',
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: StudioPalette.textPrimary,
                    ),
                  ),
                  value: _settings.f0Condition,
                  onChanged: (v) => setState(
                      () => _settings = _settings.copyWith(f0Condition: v)),
                ),
                SwitchListTile.adaptive(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  activeTrackColor: const Color(0xFF8B5CF6),
                  title: const Text(
                    'Vocal Enhancement',
                    style: TextStyle(
                      fontFamily: 'cairo',
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: StudioPalette.textPrimary,
                    ),
                  ),
                  value: _settings.vocalEnhancement,
                  onChanged: (v) => setState(() =>
                      _settings = _settings.copyWith(vocalEnhancement: v)),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),

          // SECTION 4: CONVERSION + ON-DEVICE ENGINE (Violet-Purple Pack)
          _sectionCard(
            title: '4. CONVERSION (ON-DEVICE AI ENGINE)',
            subtitle: 'Proses konversi vokal lokal tanpa internet',
            icon: Icons.memory_rounded,
            colorStart: const Color(0xFF8B5CF6),
            colorEnd: const Color(0xFF6D28D9),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    for (final e in _manager.engines)
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 3),
                          child: ChoiceChip(
                            selectedColor: const Color(0xFFEDE9FE),
                            checkmarkColor: const Color(0xFF6D28D9),
                            label: Text(
                              e.type == SvrcEngineType.seedVc
                                  ? 'Seed-VC'
                                  : 'RVC v2',
                              style: TextStyle(
                                fontFamily: 'cairo',
                                fontSize: 11.5,
                                fontWeight: FontWeight.w800,
                                color: _manager.selectedEngineType == e.type
                                    ? const Color(0xFF5B21B6)
                                    : StudioPalette.textSecondary,
                              ),
                            ),
                            selected: _manager.selectedEngineType == e.type,
                            onSelected: (_) =>
                                unawaited(_manager.selectEngine(e.type)),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: ready
                        ? const Color(0xFFECFDF5)
                        : const Color(0xFFFFFBEB),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: ready
                          ? const Color(0xFF6EE7B7)
                          : const Color(0xFFFCD34D),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        ready
                            ? '● ${engine.displayName} — Siap Offline'
                            : '● ${engine.displayName} — Model Belum Tersedia di Perangkat',
                        style: TextStyle(
                          fontFamily: 'cairo',
                          fontSize: 11.5,
                          fontWeight: FontWeight.w900,
                          color: ready
                              ? const Color(0xFF047857)
                              : const Color(0xFFB45309),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${engine.architectureNote}\nLisensi: ${engine.licenseInfo}',
                        style: const TextStyle(
                          fontFamily: 'cairo',
                          fontSize: 10.5,
                          color: StudioPalette.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Material(
                        type: MaterialType.transparency,
                        child: SwitchListTile.adaptive(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          activeTrackColor: const Color(0xFF7C3AED),
                          title: const Text(
                            'Unduh otomatis model setelah install (0 KB di APK)',
                            style: TextStyle(
                              fontFamily: 'cairo',
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: StudioPalette.textPrimary,
                            ),
                          ),
                          value: _manager.autoDownloadEnabled,
                          onChanged: (v) =>
                              unawaited(_manager.setAutoDownloadEnabled(v)),
                        ),
                      ),
                      if (_manager.isDownloading) ...[
                        LinearProgressIndicator(
                          value: _manager.downloadProgress,
                          color: const Color(0xFF7C3AED),
                        ),
                        const SizedBox(height: 4),
                      ],
                      if (_manager.downloadStatusText.isNotEmpty) ...[
                        Text(
                          _manager.downloadStatusText,
                          style: const TextStyle(
                            fontFamily: 'cairo',
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                            color: StudioPalette.cyan,
                          ),
                        ),
                        const SizedBox(height: 6),
                      ],
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(
                              foregroundColor: StudioPalette.textPrimary,
                              backgroundColor: Colors.white,
                              side: const BorderSide(
                                  color: StudioPalette.border),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                            ),
                            onPressed: _manager.isDownloading
                                ? null
                                : () => unawaited(_configureModelCdnUrl()),
                            icon: const Icon(Icons.link_rounded, size: 15),
                            label: const Text('URL CDN Model',
                                style: TextStyle(fontSize: 11)),
                          ),
                          ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFF4F46E5),
                              foregroundColor: Colors.white,
                              elevation: 0,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                            ),
                            onPressed: _manager.isDownloading
                                ? null
                                : () => unawaited(
                                    _manager.downloadRequiredModels()),
                            icon: const Icon(Icons.cloud_download_rounded,
                                size: 15),
                            label: const Text('Unduh Model',
                                style: TextStyle(fontSize: 11)),
                          ),
                          if (ready)
                            TextButton(
                              onPressed: () => unawaited(
                                  _manager.deleteDownloadedModels()),
                              child: const Text(
                                'Hapus Cache',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: StudioPalette.recordRed,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                if (_isConverting) ...[
                  LinearProgressIndicator(
                    value: _convertProgress,
                    color: const Color(0xFF7C3AED),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    _convertStage,
                    style: const TextStyle(
                      fontFamily: 'cairo',
                      fontSize: 11,
                      color: StudioPalette.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 6),
                  OutlinedButton(
                    onPressed: () => setState(() => _cancelRequested = true),
                    child: const Text('Cancel'),
                  ),
                ] else
                  DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: [Color(0xFF7C3AED), Color(0xFF2563EB)],
                      ),
                      borderRadius: BorderRadius.circular(16),
                      boxShadow: [
                        BoxShadow(
                          color:
                              const Color(0xFF7C3AED).withValues(alpha: 0.32),
                          blurRadius: 12,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.transparent,
                        shadowColor: Colors.transparent,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                        ),
                      ),
                      onPressed: () => unawaited(_runConversion()),
                      icon: const Icon(Icons.auto_awesome_rounded,
                          size: 19, color: Color(0xFFFDE047)),
                      label: const Text(
                        '✨ CONVERT VOICE',
                        style: TextStyle(
                          fontFamily: 'cairo',
                          fontSize: 13.5,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 0.5,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 12),

          // SECTION 5: RESULT (Pink-Rose Pack)
          _sectionCard(
            title: '5. RESULT (A/B COMPARISON)',
            subtitle: 'Bandingkan suara asli vs hasil AI & ekspor',
            icon: Icons.compare_arrows_rounded,
            colorStart: const Color(0xFFEC4899),
            colorEnd: const Color(0xFFE11D48),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: ChoiceChip(
                        selectedColor: const Color(0xFFFCE7F3),
                        checkmarkColor: const Color(0xFFBE185D),
                        label: const Center(
                          child: Text(
                            'Original Voice',
                            style: TextStyle(
                                fontFamily: 'cairo',
                                fontWeight: FontWeight.w800),
                          ),
                        ),
                        selected: !_abListenAi,
                        onSelected: (_) => setState(() => _abListenAi = false),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: ChoiceChip(
                        selectedColor: const Color(0xFFEDE9FE),
                        checkmarkColor: const Color(0xFF6D28D9),
                        label: const Center(
                          child: Text(
                            'AI Voice',
                            style: TextStyle(
                                fontFamily: 'cairo',
                                fontWeight: FontWeight.w800),
                          ),
                        ),
                        selected: _abListenAi,
                        onSelected: (_) => setState(() => _abListenAi = true),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                if (_abListenAi && !hasAiResult)
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFFFBEB),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: const Color(0xFFFDE68A)),
                    ),
                    child: Text(
                      _lastResult?.errorMessage ??
                          'Output AI belum tersedia karena model ONNX Seed-VC/RVC belum terpasang di perangkat.',
                      style: const TextStyle(
                        fontFamily: 'cairo',
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFFB45309),
                      ),
                    ),
                  )
                else if (_sourceWavBytes != null)
                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFFEC4899),
                      foregroundColor: Colors.white,
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    onPressed: () {
                      final bytes = (_abListenAi && hasAiResult)
                          ? _lastResult!.outputWavBytes!
                          : _sourceWavBytes!;
                      unawaited(_playWavBytes(
                        bytes,
                        _abListenAi ? 'result_ai' : 'result_orig',
                      ));
                    },
                    icon: const Icon(Icons.play_arrow_rounded, size: 19),
                    label: Text(
                      _abListenAi ? 'Play AI Voice' : 'Play Original Voice',
                      style: const TextStyle(
                          fontFamily: 'cairo', fontWeight: FontWeight.w800),
                    ),
                  ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: StudioPalette.textPrimary,
                          side: const BorderSide(color: StudioPalette.border),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        onPressed: () =>
                            unawaited(_exportAudio(asMp3: false)),
                        child: const Text('Save Audio',
                            style: TextStyle(
                                fontSize: 11, fontWeight: FontWeight.w700)),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: OutlinedButton(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: StudioPalette.textPrimary,
                          side: const BorderSide(color: StudioPalette.border),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        onPressed: () =>
                            unawaited(_exportAudio(asMp3: false)),
                        child: const Text('Export WAV',
                            style: TextStyle(
                                fontSize: 11, fontWeight: FontWeight.w700)),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: OutlinedButton(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: StudioPalette.textPrimary,
                          side: const BorderSide(color: StudioPalette.border),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        onPressed: () => unawaited(_exportAudio(asMp3: true)),
                        child: const Text('Export MP3',
                            style: TextStyle(
                                fontSize: 11, fontWeight: FontWeight.w700)),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _sectionCard({
    required String title,
    required String subtitle,
    required IconData icon,
    required Color colorStart,
    required Color colorEnd,
    required Widget child,
  }) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: colorStart.withValues(alpha: 0.24)),
        boxShadow: [
          BoxShadow(
            color: colorEnd.withValues(alpha: 0.08),
            blurRadius: 14,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [colorStart, colorEnd],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.circular(12),
                  boxShadow: [
                    BoxShadow(
                      color: colorEnd.withValues(alpha: 0.28),
                      blurRadius: 8,
                      offset: const Offset(0, 3),
                    ),
                  ],
                ),
                child: Icon(icon, color: Colors.white, size: 20),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontFamily: 'cairo',
                        fontSize: 12,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 0.5,
                        color: colorEnd,
                      ),
                    ),
                    Text(
                      subtitle,
                      style: const TextStyle(
                        fontFamily: 'cairo',
                        fontSize: 10.5,
                        fontWeight: FontWeight.w600,
                        color: StudioPalette.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Material(
            type: MaterialType.transparency,
            child: child,
          ),
        ],
      ),
    );
  }

  Widget _sliderRow(
    String label,
    String valueBadge,
    double value,
    double min,
    double max,
    Color accentColor,
    ValueChanged<double> onChanged,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                label,
                style: const TextStyle(
                  fontFamily: 'cairo',
                  fontSize: 11.8,
                  fontWeight: FontWeight.w700,
                  color: StudioPalette.textPrimary,
                ),
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 2),
              decoration: BoxDecoration(
                color: accentColor.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                valueBadge,
                style: TextStyle(
                  fontFamily: 'cairo',
                  fontSize: 11,
                  fontWeight: FontWeight.w900,
                  color: accentColor,
                ),
              ),
            ),
          ],
        ),
        SliderTheme(
          data: SliderTheme.of(context).copyWith(
            trackHeight: 5,
            thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 8),
            overlayShape: const RoundSliderOverlayShape(overlayRadius: 15),
          ),
          child: Slider(
            value: value.clamp(min, max),
            min: min,
            max: max,
            activeColor: accentColor,
            inactiveColor: accentColor.withValues(alpha: 0.18),
            onChanged: onChanged,
          ),
        ),
      ],
    );
  }
}
