import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/services.dart';
import 'nagham_audio_import.dart';

const MethodChannel _audioImportChannel =
    MethodChannel('com.ngabar.app/audio_import');

bool get supportsBrowserAudioImportImpl => Platform.isAndroid;

Future<ImportedAudioPcm?> pickAndDecodeAudioFile16kHzImpl({
  AudioImportProgressCallback? onProgress,
}) async {
  if (!Platform.isAndroid) return null;
  try {
    onProgress?.call(
      0.22,
      'Memilih & mendekode audio/video...',
      'Picking & decoding audio/video...',
    );
    final res = await _audioImportChannel
        .invokeMapMethod<String, dynamic>('pickAndDecodeAudio16kHz');
    if (res == null) return null;
    final pcmPath = res['pcmPath'] as String?;
    final fileName = (res['fileName'] as String?) ?? 'audio_import.mp3';
    final durationSec = (res['durationSec'] as num?)?.toDouble() ?? 0.0;
    if (pcmPath == null || pcmPath.isEmpty) return null;

    onProgress?.call(
      0.72,
      'Memuat sampel 16 kHz "$fileName"...',
      'Loading 16 kHz samples "$fileName"...',
    );
    final file = File(pcmPath);
    if (!await file.exists()) return null;
    final raw = await file.readAsBytes();
    try {
      await file.delete();
    } catch (_) {}
    if (raw.length < 3200) return null;

    final aligned = raw.offsetInBytes % 2 != 0 ? Uint8List.fromList(raw) : raw;
    final pcm16 = Int16List.view(
      aligned.buffer,
      aligned.offsetInBytes,
      aligned.lengthInBytes ~/ 2,
    );
    final floats = Float32List(pcm16.length);
    for (int i = 0; i < pcm16.length; i++) {
      floats[i] = pcm16[i] / 32768.0;
    }
    return ImportedAudioPcm(
      fileName: fileName,
      samples16kHz: floats,
      durationSec: durationSec > 0 ? durationSec : floats.length / 16000.0,
    );
  } catch (_) {
    return null;
  }
}

Future<ImportedAudioPcm?> decodeLocalAudioFile16kHzImpl(String filePath) async {
  if (!Platform.isAndroid || filePath.isEmpty) return null;
  try {
    final res = await _audioImportChannel.invokeMapMethod<String, dynamic>(
      'decodeLocalAudio16kHz',
      {'filePath': filePath},
    );
    if (res == null) return null;
    final pcmPath = res['pcmPath'] as String?;
    final fileName = (res['fileName'] as String?) ?? 'qari_ayah.mp3';
    final durationSec = (res['durationSec'] as num?)?.toDouble() ?? 0.0;
    if (pcmPath == null || pcmPath.isEmpty) return null;

    final file = File(pcmPath);
    if (!await file.exists()) return null;
    final raw = await file.readAsBytes();
    try {
      await file.delete();
    } catch (_) {}
    if (raw.length < 3200) return null;

    final aligned = raw.offsetInBytes % 2 != 0 ? Uint8List.fromList(raw) : raw;
    final pcm16 = Int16List.view(
      aligned.buffer,
      aligned.offsetInBytes,
      aligned.lengthInBytes ~/ 2,
    );
    final floats = Float32List(pcm16.length);
    for (int i = 0; i < pcm16.length; i++) {
      floats[i] = pcm16[i] / 32768.0;
    }
    return ImportedAudioPcm(
      fileName: fileName,
      samples16kHz: floats,
      durationSec: durationSec > 0 ? durationSec : floats.length / 16000.0,
    );
  } catch (_) {
    return null;
  }
}
