import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

const MethodChannel _kitabahPrintChannel =
    MethodChannel('com.ngabar.app/kitabah_print');

Future<bool> printA4PngBytesImpl({
  required Uint8List pngBytes,
  required String jobTitle,
  required String fileName,
}) async {
  if (Platform.isAndroid) {
    try {
      final dir = await getTemporaryDirectory();
      final outFile = File('${dir.path}/$fileName');
      await outFile.writeAsBytes(pngBytes, flush: true);
      final ok = await _kitabahPrintChannel.invokeMethod<bool>(
        'printPngImage',
        {
          'filePath': outFile.absolute.path,
          'jobTitle': jobTitle,
        },
      );
      if (ok == true) return true;
    } catch (_) {
      // Fall back to Share sheet below
    }
  }

  try {
    await SharePlus.instance.share(
      ShareParams(
        files: [
          XFile.fromData(pngBytes, name: fileName, mimeType: 'image/png'),
        ],
        text: jobTitle,
      ),
    );
    return true;
  } catch (_) {
    return false;
  }
}
