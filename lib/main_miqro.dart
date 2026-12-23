import 'core/app_flavor.dart';
import 'main.dart' as app_main;

/// Dedicated entry point for the **Mi-Qro** flavor (`com.ngabar.app`):
/// Al-Qur'an Mushaf & Terjemah, Murottal, Iqro 1–6, Ngaji Bareng, TV Mode.
Future<void> main() => app_main.runMiQroApp(flavor: AppFlavor.miqro);
