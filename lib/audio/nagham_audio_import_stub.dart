import 'nagham_audio_import.dart';

bool get supportsBrowserAudioImportImpl => false;

Future<ImportedAudioPcm?> pickAndDecodeAudioFile16kHzImpl({
  AudioImportProgressCallback? onProgress,
}) async =>
    null;

Future<ImportedAudioPcm?> decodeLocalAudioFile16kHzImpl(String filePath) async =>
    null;
