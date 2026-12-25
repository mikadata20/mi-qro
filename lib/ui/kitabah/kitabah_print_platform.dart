import 'dart:typed_data';
import 'kitabah_print_platform_stub.dart'
    if (dart.library.io) 'kitabah_print_platform_io.dart'
    if (dart.library.js_interop) 'kitabah_print_platform_web.dart' as impl;

/// Dispatches an A4-formatted PNG image directly to the platform Print Dialog
/// (Browser `window.print()` on Web, Android native `PrintManager` on Android,
/// or Share sheet fallback on other platforms).
Future<bool> printA4PngBytes({
  required Uint8List pngBytes,
  required String jobTitle,
  required String fileName,
}) =>
    impl.printA4PngBytesImpl(
      pngBytes: pngBytes,
      jobTitle: jobTitle,
      fileName: fileName,
    );
