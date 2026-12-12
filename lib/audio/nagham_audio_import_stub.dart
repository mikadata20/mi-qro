import 'nagham_audio_import.dart';

bool get supportsBrowserAudioImportImpl => false;

Future<ImportedAudioPcm?> pickAndDecodeAudioFile16kHzImpl({
  AudioImportProgressCallback? onProgress,
}) async =>
    null;
