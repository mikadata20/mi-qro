import 'core/app_flavor.dart';
import 'main.dart' as app_main;

/// Dedicated entry point for the **Mi-Pray** flavor (`com.ngabar.pray`):
/// Prayer Mode / Mode Imam, Sajadah Smart (Kiblat + Sujud + Tasbih), Panduan Sholat 5 Waktu, Jadwal Sholat.
Future<void> main() => app_main.runMiQroApp(flavor: AppFlavor.mipray);
