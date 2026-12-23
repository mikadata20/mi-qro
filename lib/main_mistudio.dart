import 'core/app_flavor.dart';
import 'main.dart' as app_main;

/// Dedicated entry point for the **Mi-Studio** flavor (`com.ngabar.studio`):
/// Video Murottal Studio 9:16, Practice Studio (Pitch & Maqam DAW), Tajwid & Makhraj Academy, Audio/Screen Recorder.
Future<void> main() => app_main.runMiQroApp(flavor: AppFlavor.mistudio);
