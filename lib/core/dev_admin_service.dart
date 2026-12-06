import 'dart:convert';
import 'dart:io' as io;
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../audio/maqam_tone_synthesizer.dart';
import '../audio/pitch_maqam_analyzer.dart';
import '../audio/quran_audio_service.dart';
import 'app_state.dart';
import 'mushaf_study_lens_service.dart';
import 'prayer_schedule_service.dart';
import 'quran_study_service.dart';
import 'subscription_service.dart';

/// Build-time guard controlling whether Developer / Admin tools exist in the binary.
/// - Default (`false`): Google Play Store, Apple App Store, and public production builds
///   completely strip Developer Admin UI and IAP unlock bypasses during compilation.
/// - Internal dev builds pass:
///   `--dart-define=ENABLE_DEV_ADMIN=true --dart-define=DEV_PASS_HASH=<sha256_hex>`
const bool kEnableDevAdmin = bool.fromEnvironment(
  'ENABLE_DEV_ADMIN',
  defaultValue: false,
);

const String _kDevAdminPassHash = String.fromEnvironment(
  'DEV_PASS_HASH',
  defaultValue: '',
);

/// Summary returned after [AppHardResetService.performHardReset].
@immutable
class HardResetResult {
  final int deletedFilesCount;
  final bool clearedPreferences;
  final bool resetEntitlements;
  final bool clearedDownloadedMedia;

  const HardResetResult({
    required this.deletedFilesCount,
    required this.clearedPreferences,
    required this.resetEntitlements,
    required this.clearedDownloadedMedia,
  });
}

/// Play Store & App Store safe Factory Hard Reset controller.
/// Wipes local preferences, study logs, Nagham takes/notes, temp caches,
/// and optionally downloaded media while keeping the extracted Zipformer ASR model intact.
class AppHardResetService {
  AppHardResetService._();
  static final AppHardResetService instance = AppHardResetService._();

  Future<HardResetResult> performHardReset({
    bool clearDownloadedMedia = false,
    bool resetEntitlements = true,
  }) async {
    try {
      await QuranAudioService.instance.stop();
      QuranAudioService.instance.clearLoop();
    } catch (_) {}
    try {
      await MaqamToneSynthesizer.instance.stop();
    } catch (_) {}

    // Reset Nagham Studio volatile + history state cleanly
    final analyzer = PitchMaqamAnalyzer.instance;
    analyzer.reset();
    analyzer.historyNotifier.value = [];
    analyzer.notesNotifier.value = [];
    analyzer.streakDaysNotifier.value = 0;
    analyzer.vocalMinHzNotifier.value = null;
    analyzer.vocalMaxHzNotifier.value = null;
    analyzer.headphoneModeNotifier.value = false;
    analyzer.useOriginalKeyNotifier.value = false;
    analyzer.userTonicHzNotifier.value = 146.8;
    analyzer.autoTonicEnabledNotifier.value = true;
    analyzer.incomingRemoteGuideNotifier.value = null;

    if (resetEntitlements) {
      try {
        await SubscriptionService.instance.clearForTesting();
      } catch (_) {}
    }

    bool clearedPrefs = false;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.clear();
      clearedPrefs = true;
    } catch (_) {}

    await AppState.instance.resetToFactoryDefaults();
    await PrayerScheduleService.instance.resetForFactoryHardReset();
    await QuranStudyService.instance.load(force: true);
    await MushafStudyLensService.instance.resetAll();
    await analyzer.loadPreferences();

    int deletedFiles = 0;
    if (!kIsWeb) {
      deletedFiles += await _purgeDirectoryContents(
        safeGetDir: getTemporaryDirectory,
        preservePrefix: null,
      );

      // Clean Nagham WAV takes in Documents directory (always) + optionally downloaded media
      try {
        final docs = await getApplicationDocumentsDirectory();
        final naghamDir = io.Directory('${docs.path}/nagham_takes');
        deletedFiles += await _deleteDirectoryTree(naghamDir);

        if (clearDownloadedMedia) {
          final trAudioDir = io.Directory('${docs.path}/audio_translations');
          deletedFiles += await _deleteDirectoryTree(trAudioDir);
          final recIndex = io.File('${docs.path}/recordings_index.json');
          if (await recIndex.exists()) {
            await recIndex.delete();
            deletedFiles++;
          }
          await for (final entity in docs.list(followLinks: false)) {
            if (entity is io.File) {
              final lower = entity.path.toLowerCase();
              if (lower.endsWith('.mp4') ||
                  lower.endsWith('.wav') ||
                  lower.endsWith('.m4a') ||
                  lower.endsWith('.mp3')) {
                try {
                  await entity.delete();
                  deletedFiles++;
                } catch (_) {}
              }
            }
          }
        }
      } catch (_) {}

      if (clearDownloadedMedia) {
        try {
          final support = await getApplicationSupportDirectory();
          if (await support.exists()) {
            await for (final entity in support.list(followLinks: false)) {
              final baseName =
                  entity.path.split(RegExp(r'[/\\]')).last;
              // Explicitly preserve extracted Zipformer ASR model & Mushaf vector pages
              if (baseName.startsWith('v2_zipformer_') ||
                  baseName == 'mushaf_pages') {
                continue;
              }
              if (entity is io.Directory) {
                deletedFiles += await _deleteDirectoryTree(entity);
              } else if (entity is io.File) {
                try {
                  await entity.delete();
                  deletedFiles++;
                } catch (_) {}
              }
            }
          }
        } catch (_) {}
      }
    }

    return HardResetResult(
      deletedFilesCount: deletedFiles,
      clearedPreferences: clearedPrefs,
      resetEntitlements: resetEntitlements,
      clearedDownloadedMedia: clearDownloadedMedia,
    );
  }

  Future<int> _purgeDirectoryContents({
    required Future<io.Directory> Function() safeGetDir,
    required String? preservePrefix,
  }) async {
    int count = 0;
    try {
      final dir = await safeGetDir();
      if (!await dir.exists()) return 0;
      await for (final entity in dir.list(followLinks: false)) {
        final name = entity.path.split(RegExp(r'[/\\]')).last;
        if (preservePrefix != null && name.startsWith(preservePrefix)) {
          continue;
        }
        try {
          if (entity is io.Directory) {
            count += await _deleteDirectoryTree(entity);
          } else {
            await entity.delete();
            count++;
          }
        } catch (_) {}
      }
    } catch (_) {}
    return count;
  }

  Future<int> _deleteDirectoryTree(io.Directory dir) async {
    int count = 0;
    try {
      if (!await dir.exists()) return 0;
      await for (final entity in dir.list(recursive: true, followLinks: false)) {
        if (entity is io.File) count++;
      }
      await dir.delete(recursive: true);
    } catch (_) {}
    return count;
  }
}

/// Compile-time guarded Developer / Admin verification & Pro entitlement switcher.
/// When [kEnableDevAdmin] is false (Play Store / App Store / public Web builds),
/// callers do not compile these helpers into the release artifact.
class DevAdminService {
  DevAdminService._();

  static bool get isEnabled => kEnableDevAdmin;
  static bool get isPasswordConfigured =>
      _kDevAdminPassHash.trim().length == 64;

  static String sha256Hex(String input) =>
      sha256.convert(utf8.encode(input)).toString().toLowerCase();

  /// Verifies [input] via SHA-256 constant-time comparison against build-time
  /// [DEV_PASS_HASH] (or [expectedHashOverride] in isolated unit tests).
  static bool verifyMasterPassword(
    String input, {
    String? expectedHashOverride,
  }) {
    if (!kEnableDevAdmin && expectedHashOverride == null) return false;
    final expected =
        (expectedHashOverride ?? _kDevAdminPassHash).trim().toLowerCase();
    if (expected.length != 64) return false;
    final actual = sha256Hex(input.trim());
    if (actual.length != expected.length) return false;
    int diff = 0;
    for (int i = 0; i < expected.length; i++) {
      diff |= expected.codeUnitAt(i) ^ actual.codeUnitAt(i);
    }
    return diff == 0;
  }

  static Future<void> unlockAllProFeatures() async {
    if (!kEnableDevAdmin) return;
    await SubscriptionService.instance.activateWithCode(
      SubscriptionService.yearlyProductId,
    );
  }

  static Future<void> revokeProToFreeTier() async {
    if (!kEnableDevAdmin) return;
    await SubscriptionService.instance.clearForTesting();
  }
}
