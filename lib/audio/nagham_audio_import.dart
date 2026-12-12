import 'dart:typed_data';
import 'nagham_audio_import_stub.dart'
    if (dart.library.io) 'nagham_audio_import_io.dart'
    if (dart.library.js_interop) 'nagham_audio_import_web.dart' as impl;

class ImportedAudioPcm {
  final String fileName;
  final Float32List samples16kHz;
  final double durationSec;

  const ImportedAudioPcm({
    required this.fileName,
    required this.samples16kHz,
    required this.durationSec,
  });
}

Future<ImportedAudioPcm?> pickAndDecodeAudioFile16kHz() =>
    impl.pickAndDecodeAudioFile16kHzImpl();

bool get supportsBrowserAudioImport => impl.supportsBrowserAudioImportImpl;
