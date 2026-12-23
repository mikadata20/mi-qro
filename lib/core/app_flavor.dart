import 'package:flutter/material.dart';

/// Supported product flavors built from this shared codebase.
///
/// - [full]     : Full Super-App (default for `lib/main.dart` & Web PWA).
/// - [miqro]    : Al-Qur'an Mushaf & Terjemah, Murottal, Iqro 1–6, Ngaji Bareng, TV Mode.
/// - [mihafiz]  : Studio Hafalan 3 Langkah + Mode Pro (Ziyadah, Murojaah, Kitabah, Tasmi' AI, Sambung Ayat AI, Peta 30 Juz, 3-Track SRS).
/// - [mipray]   : Prayer Mode / Mode Imam, Sajadah Smart (Kiblat + Sujud + Tasbih), Panduan Sholat 5 Waktu, Jadwal Sholat.
/// - [mistudio] : Video Murottal Studio 9:16, Practice Studio (Pitch & Maqam DAW), Tajwid & Makhraj Academy, Audio/Screen Recorder.
enum AppFlavor {
  full,
  miqro,
  mihafiz,
  mipray,
  mistudio,
}

/// Immutable runtime configuration for the active [AppFlavor].
@immutable
class AppFlavorConfig {
  final AppFlavor flavor;
  final String id;
  final String appName;
  final String taglineId;
  final String taglineEn;
  final String applicationId;
  final Color primaryColor;
  final Color secondaryColor;
  final List<Color> heroGradient;

  const AppFlavorConfig({
    required this.flavor,
    required this.id,
    required this.appName,
    required this.taglineId,
    required this.taglineEn,
    required this.applicationId,
    required this.primaryColor,
    required this.secondaryColor,
    required this.heroGradient,
  });

  bool get isFull => flavor == AppFlavor.full;
  bool get isStandalone => flavor != AppFlavor.full;

  bool get hasQuranSuite =>
      flavor == AppFlavor.full || flavor == AppFlavor.miqro;
  bool get hasHafizSuite =>
      flavor == AppFlavor.full || flavor == AppFlavor.mihafiz;
  bool get hasPraySuite =>
      flavor == AppFlavor.full || flavor == AppFlavor.mipray;
  bool get hasStudioSuite =>
      flavor == AppFlavor.full || flavor == AppFlavor.mistudio;

  String tagline({required bool isId}) => isId ? taglineId : taglineEn;

  static const AppFlavorConfig fullConfig = AppFlavorConfig(
    flavor: AppFlavor.full,
    id: 'full',
    appName: 'Mi-Qro',
    taglineId: 'Quran Digital • Audio • AI',
    taglineEn: 'Digital Quran • Audio • AI',
    applicationId: 'com.ngabar.app',
    primaryColor: Color(0xFF10B981),
    secondaryColor: Color(0xFF059669),
    heroGradient: [Color(0xFF10B981), Color(0xFF047857)],
  );

  static const AppFlavorConfig miqroConfig = AppFlavorConfig(
    flavor: AppFlavor.miqro,
    id: 'miqro',
    appName: 'Mi-Qro',
    taglineId: "Al-Qur'an • Murottal • Iqro • Ngaji Bareng • TV",
    taglineEn: 'Quran • Murottal • Iqro • Live Majlis • TV',
    applicationId: 'com.ngabar.app',
    primaryColor: Color(0xFF10B981),
    secondaryColor: Color(0xFF0EA5E9),
    heroGradient: [Color(0xFF059669), Color(0xFF0D9488), Color(0xFF0284C7)],
  );

  static const AppFlavorConfig mihafizConfig = AppFlavorConfig(
    flavor: AppFlavor.mihafiz,
    id: 'mihafiz',
    appName: 'Mi-Hafiz',
    taglineId: 'Studio Hafalan AI • 3 Langkah • Mutqin 30 Juz',
    taglineEn: 'AI Memorization Studio • 3 Steps • 30 Juz',
    applicationId: 'com.ngabar.hafiz',
    primaryColor: Color(0xFF0EA5E9),
    secondaryColor: Color(0xFF8B5CF6),
    heroGradient: [Color(0xFF0284C7), Color(0xFF6366F1), Color(0xFF8B5CF6)],
  );

  static const AppFlavorConfig miprayConfig = AppFlavorConfig(
    flavor: AppFlavor.mipray,
    id: 'mipray',
    appName: 'Mi-Pray',
    taglineId: 'Mode Imam • Sajadah Smart • Panduan Sholat',
    taglineEn: 'Imam Mode • Smart Prayer Mat • Salah Guide',
    applicationId: 'com.ngabar.pray',
    primaryColor: Color(0xFF0F766E),
    secondaryColor: Color(0xFFF59E0B),
    heroGradient: [Color(0xFF0F766E), Color(0xFF0D9488), Color(0xFFD97706)],
  );

  static const AppFlavorConfig mistudioConfig = AppFlavorConfig(
    flavor: AppFlavor.mistudio,
    id: 'mistudio',
    appName: 'Mi-Studio',
    taglineId: 'Video Murottal 9:16 • Pitch Maqam DAW • Tajwid',
    taglineEn: '9:16 Murottal Video • Pitch Maqam DAW • Tajweed',
    applicationId: 'com.ngabar.studio',
    primaryColor: Color(0xFF6366F1),
    secondaryColor: Color(0xFFEC4899),
    heroGradient: [Color(0xFF4F46E5), Color(0xFF9333EA), Color(0xFFEC4899)],
  );

  static AppFlavorConfig forFlavor(AppFlavor flavor) {
    switch (flavor) {
      case AppFlavor.full:
        return fullConfig;
      case AppFlavor.miqro:
        return miqroConfig;
      case AppFlavor.mihafiz:
        return mihafizConfig;
      case AppFlavor.mipray:
        return miprayConfig;
      case AppFlavor.mistudio:
        return mistudioConfig;
    }
  }

  /// Parses `--dart-define=APP_FLAVOR=...` safely (defaults to [AppFlavor.full]).
  static AppFlavor parseFlavor(String raw) {
    final normalized = raw.trim().toLowerCase().replaceAll(RegExp(r'[^a-z]'), '');
    switch (normalized) {
      case 'miqro':
      case 'quran':
        return AppFlavor.miqro;
      case 'mihafiz':
      case 'hafiz':
      case 'hafalan':
        return AppFlavor.mihafiz;
      case 'mipray':
      case 'pray':
      case 'sholat':
        return AppFlavor.mipray;
      case 'mistudio':
      case 'studio':
        return AppFlavor.mistudio;
      case 'full':
      case '':
      default:
        return AppFlavor.full;
    }
  }

  static const String _envFlavor =
      String.fromEnvironment('APP_FLAVOR', defaultValue: 'full');

  static AppFlavorConfig _current = forFlavor(parseFlavor(_envFlavor));

  /// The active flavor configuration for the running app instance.
  static AppFlavorConfig get current => _current;

  /// Explicitly overrides the active flavor (invoked by `main_<flavor>.dart`).
  static void setFlavor(AppFlavor flavor) {
    _current = forFlavor(flavor);
  }
}
