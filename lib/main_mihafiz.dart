import 'core/app_flavor.dart';
import 'main.dart' as app_main;

/// Dedicated entry point for the **Mi-Hafiz** flavor (`com.ngabar.hafiz`):
/// Studio Hafalan AI 3 Langkah + Mode Pro (Ziyadah, Murojaah, Kitabah, Tasmi', Sambung Ayat AI, Peta 30 Juz, SRS).
Future<void> main() => app_main.runMiQroApp(flavor: AppFlavor.mihafiz);
