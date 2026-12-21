import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../../../core/highlighting_controller.dart';
import 'app_alert_dialogs.dart';
import 'app_picker_dialogs.dart';
import 'app_guide_dialogs.dart';
import 'error_detail_dialog.dart';
import 'voice_search_dialog.dart';
import 'maglis_entry_dialog.dart';
import 'settings_sheet.dart';
import 'surah_picker_sheet.dart';
import 'audio_download_dialog.dart';
import 'maglis_chat_dialog.dart';
import 'mistake_compare_dialog.dart';
import 'screen_recordings_sheet.dart';
import 'live_stream_sheet.dart';
import 'tv_remote_voice_sheet.dart';
import 'translation_search_dialog.dart';
import 'murottal_control_sheet.dart';
import 'khatam_progress_sheet.dart';
import 'evaluation_history_sheet.dart';
import 'study_sync_sheet.dart';
import 'wearable_control_sheet.dart';
import 'dialog_base.dart';
import '../../../audio/mistake_audio_service.dart';
import '../../../audio/screen_recording_service.dart';
import '../../../iqro/iqro_picker_sheet.dart';

export 'app_alert_dialogs.dart' show PermissionReason;
export 'package:recite_quran/recite_quran.dart' show VoiceSearchResult;
export 'audio_download_dialog.dart' show AudioDownloadDialog;
export 'maglis_chat_dialog.dart' show MaglisChatSheet;
export 'mistake_compare_dialog.dart' show MistakeCompareDialog;
export 'screen_recordings_sheet.dart'
    show ScreenRecordingsSheet, RecordingPreviewDialog;
export 'live_stream_sheet.dart' show LiveStreamSheet;
export 'tv_remote_voice_sheet.dart' show TvRemoteVoiceSheet;
export 'translation_search_dialog.dart' show TranslationSearchSheet;
export 'murottal_control_sheet.dart' show MurottalControlSheet;
export 'khatam_progress_sheet.dart' show KhatamProgressSheet;
export 'evaluation_history_sheet.dart' show EvaluationHistorySheet;
export 'study_sync_sheet.dart' show StudySyncSheet;
export 'wearable_control_sheet.dart' show WearableControlSheet;
export '../../../iqro/iqro_picker_sheet.dart' show IqroPickerSheet;
export 'dialog_base.dart';

/// Centralized Dialog Service facade.
///
/// Prevents dialog collision, standardizes barrier dim styling,
/// and unifies modal presentations across the application.
abstract final class DialogService {
  /// Standard modal barrier dimming color across all application dialogs & sheets.
  static final Color barrierColor = DialogTokens.barrierColor;

  /// Opens the Mistake Audio Comparison bottom sheet (User Recording vs Qari).
  static Future<void> showMistakeCompare(
    BuildContext context, {
    required MistakeAudioClip clip,
  }) {
    return MistakeCompareDialog.show(context, clip: clip);
  }

  /// Opens the Screen Recordings Storage & Share library sheet.
  static Future<void> showScreenRecordings(
    BuildContext context, {
    VoidCallback? onStartRecordTap,
  }) {
    return ScreenRecordingsSheet.show(
      context,
      onStartRecordTap: onStartRecordTap,
    );
  }

  /// Opens the In-App Screen Recording Video Preview & Share dialog.
  static Future<void> showRecordingPreview(
    BuildContext context, {
    required SavedScreenRecording recording,
  }) {
    return RecordingPreviewDialog.show(context, recording: recording);
  }

  /// Opens the RTMP Live Streaming sheet (YouTube Live / Facebook Live).
  static Future<void> showLiveStream(
    BuildContext context, {
    int? surah,
    String? surahName,
    int? ayah,
    bool isExternalMicActive = false,
  }) {
    return LiveStreamSheet.show(
      context,
      surah: surah,
      surahName: surahName,
      ayah: ayah,
      isExternalMicActive: isExternalMicActive,
    );
  }

  /// Opens the Tajweed Phonetic Error breakdown bottom sheet.
  static void showTajweedError(
    BuildContext context, {
    required String word,
    required List<ReciterError> errors,
    int? surah,
    int? ayah,
    int? wordIndex,
  }) {
    ErrorDetailDialog.show(
      context,
      word: word,
      errors: errors,
      surah: surah,
      ayah: ayah,
      wordIndex: wordIndex,
    );
  }

  /// Displays the Voice Search modal dialog.
  static void showVoiceSearch(
    BuildContext context, {
    required VoidCallback onStop,
    ValueListenable<bool>? isLoading,
    ValueListenable<String>? asrTextNotifier,
    ValueListenable<VoiceSearchResult?>? searchResultNotifier,
    void Function(int surah, int ayah)? onSelectCandidate,
    ValueChanged<bool>? onHoldChanged,
  }) {
    VoiceSearchDialog.show(
      context,
      onStop: onStop,
      isLoading: isLoading,
      asrTextNotifier: asrTextNotifier,
      searchResultNotifier: searchResultNotifier,
      onSelectCandidate: onSelectCandidate,
      onHoldChanged: onHoldChanged,
    );
  }

  /// Opens the App Theme selection dialog.
  static Future<void> showThemeSelection(
    BuildContext context, {
    required VoidCallback onThemeSelected,
    bool barrierDismissible = false,
  }) {
    return showDialog<void>(
      context: context,
      barrierColor: barrierColor,
      barrierDismissible: barrierDismissible,
      builder: (ctx) => ThemeSelectionDialog(onThemeSelected: onThemeSelected),
    );
  }

  /// Displays the Quran Audio Download & Offline Caching modal dialog.
  static Future<void> showAudioDownload(BuildContext context) {
    return AudioDownloadDialog.show(context);
  }

  /// Displays the Sherpa-ONNX model download modal dialog.
  static Future<bool?> showModelDownload(BuildContext context) {
    return showDialog<bool>(
      context: context,
      barrierColor: barrierColor,
      barrierDismissible: true,
      builder: (ctx) => const ModelDownloadDialog(),
    );
  }

  /// Opens the Microphone permission prompt dialog.
  static Future<void> showPermission(
    BuildContext context, {
    required PermissionReason reason,
  }) {
    return showDialog<void>(
      context: context,
      barrierColor: barrierColor,
      barrierDismissible: true,
      builder: (ctx) => PermissionDialog(reason: reason),
    );
  }

  /// Displays the interactive "How to Use" / App Guide modal dialog.
  static Future<void> showAppGuide(
    BuildContext context, {
    int initialTab = 0,
  }) {
    return AppGuideDialog.show(context, initialTab: initialTab);
  }

  /// Displays the What's New / Guide dialog (alias for [showAppGuide]).
  static void showWhatsNew(BuildContext context) {
    showAppGuide(context);
  }

  /// Opens the audio playback speed selection dialog.
  static Future<void> showSpeedSelection(
    BuildContext context, {
    VoidCallback? onSpeedSelected,
  }) {
    return showDialog<void>(
      context: context,
      barrierColor: barrierColor,
      barrierDismissible: true,
      builder: (ctx) => SpeedSelectionDialog(
        onSpeedSelected: () {
          onSpeedSelected?.call();
          if (Navigator.of(ctx).canPop()) {
            Navigator.of(ctx).pop();
          }
        },
      ),
    );
  }

  /// Opens the app settings modal bottom sheet.
  static Future<void> showSettings(
    BuildContext context, {
    HighlightingController? controller,
  }) {
    return showAdaptiveModalSheet<void>(
      context: context,
      barrierColor: barrierColor,
      builder: (_) => SettingsSheet(controller: controller),
    );
  }

  /// Opens the Maglis Room entry/hosting bottom sheet.
  static void showMaglisEntry(
    BuildContext context, {
    int initialTab = 1,
    String? initialCode,
  }) {
    MaglisEntryDialog.show(
      context,
      initialTab: initialTab,
      initialCode: initialCode,
    );
  }

  /// Displays the Maglis informational explanation dialog.
  static Future<void> showMaglisExplanation(BuildContext context) {
    return MaglisExplanationDialog.show(context);
  }

  /// Opens the Surah / Juz / Page / Bookmark Navigator bottom sheet.
  static Future<void> showSurahPicker(
    BuildContext context, {
    required int current,
    required HighlightingController controller,
    required bool isRecording,
    required bool isVoiceSearching,
    required VoidCallback onToggleRecord,
    required VoidCallback onVoiceSearchToggle,
    required void Function(int surah, {int? ayah}) onPick,
    int initialTab = 0,
    void Function(int page)? onPickPage,
  }) {
    return showAdaptiveModalSheet<void>(
      context: context,
      barrierColor: barrierColor,
      enableDrag: true,
      builder: (_) => SurahPickerSheet(
        current: current,
        controller: controller,
        isRecording: isRecording,
        isVoiceSearching: isVoiceSearching,
        onToggleRecord: onToggleRecord,
        onVoiceSearchToggle: onVoiceSearchToggle,
        onPick: onPick,
        initialTab: initialTab,
        onPickPage: onPickPage,
      ),
    );
  }

  /// Opens the Murottal audio control sheet (Qari, speed, A-B loop, sleep timer).
  static Future<void> showMurottalControl(
    BuildContext context, {
    int? currentSurah,
    int? currentAyah,
  }) {
    return MurottalControlSheet.show(
      context,
      currentSurah: currentSurah,
      currentAyah: currentAyah,
    );
  }

  /// Opens the Quran translation keyword search modal.
  static Future<void> showTranslationSearch(
    BuildContext context, {
    void Function(int surah, int ayah)? onSelectVerse,
  }) {
    return TranslationSearchSheet.show(
      context,
      onSelectVerse: onSelectVerse,
    );
  }

  /// Opens the 30-Juz Khatam tracker & daily reading target modal.
  static Future<void> showKhatamProgress(
    BuildContext context, {
    void Function(int surah, int ayah, int page)? onOpenJuz,
  }) {
    return KhatamProgressSheet.show(context, onOpenJuz: onOpenJuz);
  }

  /// Opens the cross-session Evaluation History & Majlis Session Report modal.
  static Future<void> showEvaluationHistory(
    BuildContext context, {
    int initialTab = 0,
    void Function(int surah, int ayah)? onSelectVerse,
  }) {
    return EvaluationHistorySheet.show(
      context,
      initialTab: initialTab,
      onSelectVerse: onSelectVerse,
    );
  }

  /// Opens the cross-device QR / Token study sync modal.
  static Future<void> showStudySync(BuildContext context) {
    return StudySyncSheet.show(context);
  }

  /// Displays the Maglis Chat modal bottom sheet.
  static Future<void> showMaglisChat(BuildContext context) {
    return MaglisChatSheet.show(context);
  }

  /// Opens the Smart TV Remote Voice Capture & Diagnostics modal.
  static Future<void> showTvRemoteVoice(BuildContext context) {
    return TvRemoteVoiceSheet.show(context);
  }

  /// Opens the Iqro (Jilid 1–6) picker bottom sheet.
  static Future<void> showIqroPicker(BuildContext context) {
    return IqroPickerSheet.show(context);
  }

  /// Opens the Smartwatch & Bluetooth AVRCP Remote Control sheet.
  static Future<void> showWearableControl(BuildContext context) {
    return WearableControlSheet.show(context);
  }
}
