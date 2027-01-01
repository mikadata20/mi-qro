/// بسم الله الرحمن الرحيم
///
/// ReciteQuran — Real-time Quran recitation tracking app.
///
/// Architecture:
///   main.dart → _Orchestrator (manages engine + audio + controller)
///            → TrackingScreen (UI)
///
/// The _Orchestrator initializes:
///   1. Microphone permissions
///   2. Sherpa-ONNX ASR engine (in a background Isolate)
///   3. Quran metadata (quran.json)
///   4. HighlightingController (bridges ASR → UI)
///
/// Recording flow:
///   AudioProcessor captures mic → feeds chunks to Controller →
///   Controller sends to SherpaEngine (Isolate) → gets transcription →
///   matches words against expected Quran text → updates highlighting
library;

import 'dart:async';
import 'dart:convert';
import 'package:audio_session/audio_session.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:in_app_update/in_app_update.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:flutter_displaymode/flutter_displaymode.dart';

import 'core/app_flavor.dart';
import 'core/app_state.dart';
import 'core/hafiz_reminder_service.dart';
import 'core/quran_study_service.dart';
import 'core/quran_widget_service.dart';
import 'core/app_voice_search_controller.dart';
import 'core/subscription_service.dart';
import 'core/highlighting_controller.dart';
import 'ui/home/home_screen.dart';
import 'ui/tracking_screen.dart';
import 'mushaf/mushaf_view.dart';
import 'maglis/maglis_controller.dart';
import 'iqro/iqro_audio_service.dart';
import 'iqro/iqro_controller.dart';
import 'maglis/maglis_core.dart';
import 'core/maglis_link_service.dart';
import 'core/app_audio_processor.dart';
import 'core/platform_utils.dart';
import 'core/mushaf_study_lens_service.dart';
import 'core/tv_cast_service.dart';
import 'core/tv_voice_remote_service.dart';
import 'core/voice_assistant_router.dart';
import 'core/wearable_control_service.dart';
import 'core/model_asset_manager.dart';
import 'mushaf/web/mushaf_web_storage.dart'
    if (dart.library.js_interop) 'mushaf/web/mushaf_web_storage_web.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:just_audio_media_kit/just_audio_media_kit.dart';
import 'audio/camcorder_sound_helper.dart';
import 'audio/mad_duration_meter.dart';
import 'audio/maqam_tone_synthesizer.dart';
import 'audio/pitch_maqam_analyzer.dart';
import 'audio/mistake_audio_service.dart';
import 'audio/quran_audio_handler.dart';
import 'audio/quran_audio_service.dart';
import 'audio/quran_download_service.dart';
import 'audio/screen_recording_service.dart';
import 'ui/widgets/dialogs/dialog_service.dart';
import 'ui/widgets/intro_bismillah_page.dart';

void main() => runMiQroApp();

Future<void> runMiQroApp({AppFlavor? flavor}) async {
  if (flavor != null) {
    AppFlavorConfig.setFlavor(flavor);
  }
  runZonedGuarded(
    () async {
      WidgetsFlutterBinding.ensureInitialized();
      if (kReleaseMode) {
        ErrorWidget.builder = (FlutterErrorDetails details) {
          DebugLogger.logSimple('RenderError', '${details.exception}');
          final c = AppState.instance.colors;
          final isId = AppState.instance.isIndonesian;
          return Material(
            color: c.bg,
            child: SafeArea(
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Container(
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: c.surface,
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: c.border),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.warning_amber_rounded,
                          color: c.warning,
                          size: 40,
                        ),
                        const SizedBox(height: 12),
                        Text(
                          isId
                              ? 'Tampilan mengalami kendala'
                              : 'Display encountered an error',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontFamily: 'cairo',
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                            color: c.text,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          '${details.exception}',
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontFamily: 'cairo',
                            fontSize: 11.5,
                            color: c.textSecondary,
                          ),
                        ),
                        const SizedBox(height: 16),
                        FilledButton.icon(
                          style: FilledButton.styleFrom(
                            backgroundColor: const Color(0xFF10B981),
                            foregroundColor: Colors.white,
                          ),
                          onPressed: () {
                            AppState.instance.setHomeMode(true);
                            QuranApp.navigatorKey.currentState
                                ?.popUntil((route) => route.isFirst);
                          },
                          icon: const Icon(Icons.home_rounded, size: 18),
                          label: Text(
                            isId ? 'Kembali ke Beranda' : 'Back to Home',
                            style: const TextStyle(
                              fontFamily: 'cairo',
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          );
        };
      }
      unawaited(CamcorderSoundHelper.instance.init());

      // Initialize Windows audio backend as in reference app (alquranalkareem / quran_library)
      if (PlatformCapabilities.usesMediaKitAudio) {
        try {
          JustAudioMediaKit.bufferSize = 2 * 1024 * 1024;
          JustAudioMediaKit.ensureInitialized(windows: true);
        } catch (_) {}
      }

      // Initialize audio session for standard media/recitation playback (STREAM_MUSIC)
      if (PlatformCapabilities.isMobile) {
        try {
          final session = await AudioSession.instance;
          await session.configure(
            const AudioSessionConfiguration(
              avAudioSessionCategory: AVAudioSessionCategory.playback,
              avAudioSessionCategoryOptions:
                  AVAudioSessionCategoryOptions.duckOthers,
              avAudioSessionMode: AVAudioSessionMode.spokenAudio,
              androidAudioAttributes: AndroidAudioAttributes(
                contentType: AndroidAudioContentType.music,
                usage: AndroidAudioUsage.media,
              ),
              androidAudioFocusGainType: AndroidAudioFocusGainType.gain,
            ),
          );
        } catch (e) {
          DebugLogger.logSimple(
            'AudioSession',
            'Failed to configure AudioSession: $e',
          );
        }
        unawaited(QuranAudioHandler.ensureInitialized());
      }

      unawaited(QuranDownloadService.instance.init());
      unawaited(ScreenRecordingService.instance.init());

      if (kReleaseMode) {
        debugPrint = (String? message, {int? wrapWidth}) {
          if (message != null) print(message);
        };
      }

      await PlatformCapabilities.detectNativeDeviceInfo();

      if (!PlatformCapabilities.isWeb) {
        // Lock portrait only on phones; Tablets & Smart TVs support free/landscape layout
        await PlatformCapabilities.restoreDefaultAppOrientations();
        // Transparent system bars for immersive experience
        SystemChrome.setSystemUIOverlayStyle(
          const SystemUiOverlayStyle(
            statusBarColor: Colors.transparent,
            systemNavigationBarColor: Colors.transparent,
          ),
        );
        SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
      }

      await AppState.instance.load();
      await QuranStudyService.instance.load();
      await QuranAudioService.instance.loadPreferences();
      await PitchMaqamAnalyzer.instance.loadPreferences();
      await MushafStudyLensService.instance.loadPreferences();
      unawaited(HafizReminderService.instance.init());
      unawaited(QuranWidgetService.instance.init());
      runApp(const QuranApp());
    },
    (error, stack) {
      DebugLogger.logSimple('Error', 'Uncaught Error: $error');
    },
    zoneSpecification: ZoneSpecification(
      print: (Zone self, ZoneDelegate parent, Zone zone, String line) {
        if (!kReleaseMode || kIsWeb) {
          parent.print(zone, line);
        }
      },
    ),
  );
}

/// Root widget — rebuilds MaterialApp when theme/language changes.
class QuranApp extends StatelessWidget {
  static final GlobalKey<NavigatorState> navigatorKey =
      GlobalKey<NavigatorState>();

  const QuranApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([
        AppState.instance.themeNotifier,
        AppState.instance.deviceLayoutNotifier,
      ]),
      builder: (context, child) {
        final ThemeColors c = AppState.instance.colors;
        final isDark = AppState.instance.isDarkMode;
        final layoutPref = AppState.instance.deviceLayoutPreference;
        return MaterialApp(
          navigatorKey: QuranApp.navigatorKey,
          debugShowCheckedModeBanner: false,
          navigatorObservers: [AppModalRouteObserver.instance],
          title: AppFlavorConfig.current.appName,
          theme: ThemeData(
            useMaterial3: true,
            brightness: isDark ? Brightness.dark : Brightness.light,
            scaffoldBackgroundColor: c.bg,
            colorScheme: ColorScheme(
              brightness: isDark ? Brightness.dark : Brightness.light,
              primary: c.primary,
              onPrimary: c.onPrimary,
              secondary: c.secondary,
              onSecondary: Colors.white,
              error: c.error,
              onError: Colors.white,
              surface: c.surface,
              onSurface: c.text,
              surfaceContainerHighest: c.surfaceHigh,
              outline: c.border,
            ),
            cardTheme: CardThemeData(
              color: c.surface,
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(20),
                side: BorderSide(color: c.border, width: 1),
              ),
            ),
            dialogTheme: DialogThemeData(
              backgroundColor: c.surface,
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(24),
                side: BorderSide(color: c.border, width: 1),
              ),
            ),
            fontFamily: 'cairo',
          ),
          builder: (context, child) {
            Widget appWidget = child ?? const SizedBox.shrink();
            if (kIsWeb) {
              final media = MediaQuery.of(context);
              final double? forcedMaxWidth = switch (layoutPref) {
                DeviceLayoutPreference.phone => 480.0,
                DeviceLayoutPreference.tablet =>
                  media.size.width > 960 ? 960.0 : media.size.width,
                DeviceLayoutPreference.auto ||
                DeviceLayoutPreference.pc ||
                DeviceLayoutPreference.tv =>
                  null,
              };

              if (forcedMaxWidth != null) {
                final bool isWide = media.size.width > forcedMaxWidth;
                final double constrainedWidth =
                    isWide ? forcedMaxWidth : media.size.width;
                appWidget = Scaffold(
                  backgroundColor:
                      isDark ? Colors.black : const Color(0xFFE5E7EB),
                  body: Center(
                    child: ConstrainedBox(
                      constraints: BoxConstraints(maxWidth: forcedMaxWidth),
                      child: Container(
                        clipBehavior: Clip.antiAlias,
                        decoration: BoxDecoration(
                          color: c.bg,
                          boxShadow: isWide
                              ? [
                                  BoxShadow(
                                    color: Colors.black.withValues(alpha: 0.18),
                                    blurRadius: 25,
                                    spreadRadius: 5,
                                  ),
                                ]
                              : null,
                        ),
                        child: MediaQuery(
                          data: media.copyWith(
                            size: Size(constrainedWidth, media.size.height),
                          ),
                          child: appWidget,
                        ),
                      ),
                    ),
                  ),
                );
              }
            }
            return appWidget;
          },
          home: const _Orchestrator(),
        );
      },
    );
  }
}

Map<String, dynamic> _decodePhonemeJsonBytes(Uint8List bytes) =>
    jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;

/// Offloads UTF-8 decoding and JSON parsing of the 12.8 MB phoneme dataset
/// to a background isolate on native platforms so the UI thread stays fluid.
class _IsolateQuranMetadataService extends QuranMetadataService {
  Map<String, dynamic>? _decodedJson;

  @override
  Map<String, dynamic>? get rawJson => _decodedJson ?? super.rawJson;

  @override
  String? get datasetRiwayah {
    final r = rawJson;
    final moshaf = r?['moshaf'];
    final v = (moshaf is Map ? moshaf['rewaya'] : null) ??
        r?['riwayah'] ??
        r?['rewaya'];
    return v?.toString().toLowerCase();
  }

  @override
  Future<void> loadData() async {
    if (rawJson != null) return;
    if (kIsWeb) {
      await super.loadData();
      return;
    }

    ByteData data;
    try {
      data = await rootBundle.load(
        'packages/recite_quran/assets/model/ordered_quran_phonemes.json',
      );
    } catch (_) {
      data = await rootBundle.load('assets/model/ordered_quran_phonemes.json');
    }
    final bytes = data.buffer.asUint8List(
      data.offsetInBytes,
      data.lengthInBytes,
    );
    _decodedJson = await compute(_decodePhonemeJsonBytes, bytes);
  }
}

/// The conductor — owns the ASR engine, audio processor, and controller.
/// Manages the full lifecycle of a recording session.
class _Orchestrator extends StatefulWidget {
  const _Orchestrator();
  @override
  State<_Orchestrator> createState() => _OrchestratorState();
}

class _OrchestratorState extends State<_Orchestrator>
    with WidgetsBindingObserver {
  SherpaEngine _engine = SherpaEngine();
  final AppAudioProcessor _audio = AppAudioProcessor();
  late VoiceSearchController _voiceSearchCtrl;

  QuranRepository? _repo;
  HighlightingController? _ctrl;

  bool _showIntro = true;
  bool _isInit = true;
  bool _isRecording = false;
  bool _liveSholatOwnsRecording = false;
  String _initStatus = 'Starting…';
  bool _isToggling = false; // Prevents double-tap hardware crashes
  bool _isEngineLoading =
      false; // Tracks if ASR is compiling/extracting when user presses record
  bool _isVoiceSearching = false;
  bool _isVoiceSearchPaused = false;
  final ValueNotifier<String> _voiceSearchAsrNotifier = ValueNotifier('');
  String get _voiceSearchAsrText => _voiceSearchAsrNotifier.value;
  StreamSubscription? _transcriptionSub;
  bool _isBackgrounded = false;
  bool _maglisPausedAutoMuted = false;
  Timer? _maglisIdleTimer;
  Timer? _enginePrewarmTimer;
  Future<bool>? _engineInitFuture;
  int _prewarmEpoch = 0;
  DateTime? _maglisSoloSince;
  bool _hasAttachedMaglisBroadcast = false;
  bool _isWordAuditionPlaying = false;

  // ── Recitation Stuck Watchdog (zero-AI-overhead vocal + cursor monitor) ──
  // Silent auto-recovery in HighlightingController engages at ~2.2s, so 5.5s
  // gives two quiet self-heal opportunities before surfacing the helper banner.
  static const int _stuckVoicedThresholdMs = 5500;
  static const int _stuckCooldownMs = 22000;
  int _lastProgressSurah = 0;
  int _lastProgressAyah = 0;
  int _lastProgressReadCount = -1;
  int _voicedStallMs = 0;
  int _lastProgressEpochMs = 0;
  int _lastStuckBannerEpochMs = 0;

  void _resetStuckWatchdog({bool dismissBanner = true}) {
    _voicedStallMs = 0;
    _lastProgressEpochMs = DateTime.now().millisecondsSinceEpoch;
    _lastProgressReadCount = -1;
    if (dismissBanner) {
      AppState.instance.dismissRecitationStuckBanner();
    }
  }

  void _onControllerProgressTick() {
    if (!_isRecording || _ctrl == null) return;
    final int surah = _ctrl!.targetSurah;
    final int? ayah = _ctrl!.activeAyah.value;
    int readCount = 0;
    if (surah > 0 && ayah != null && ayah > 0) {
      final verse = _ctrl!.repository.getVerse(surah, ayah);
      final int wordCount = verse?.uthmaniWords.length ?? 0;
      for (int i = 0; i < wordCount; i++) {
        if (_ctrl!.isWordRead(ayah, i, surah: surah)) {
          readCount++;
        }
      }
    }
    final int ayahKey = ayah ?? 0;
    if (surah != _lastProgressSurah ||
        ayahKey != _lastProgressAyah ||
        readCount != _lastProgressReadCount) {
      _lastProgressSurah = surah;
      _lastProgressAyah = ayahKey;
      _lastProgressReadCount = readCount;
      _voicedStallMs = 0;
      _lastProgressEpochMs = DateTime.now().millisecondsSinceEpoch;
      AppState.instance.dismissRecitationStuckBanner();
    }
  }

  void _trackChunkForStuckDetector(Float32List chunk) {
    if (!_isRecording || chunk.isEmpty) return;
    double sumAbs = 0.0;
    double peak = 0.0;
    int samples = 0;
    for (int i = 0; i < chunk.length; i += 8) {
      final double v = chunk[i].abs();
      sumAbs += v;
      if (v > peak) peak = v;
      samples++;
    }
    if (samples == 0) return;
    final double meanAbs = sumAbs / samples;
    final double micLevel = (meanAbs * 14.0).clamp(0.0, 1.0);
    if ((AppState.instance.liveMicLevelNotifier.value - micLevel).abs() > 0.02 ||
        (micLevel == 0.0 && AppState.instance.liveMicLevelNotifier.value != 0.0)) {
      AppState.instance.liveMicLevelNotifier.value = micLevel;
    }
    if (meanAbs < 0.011 && peak < 0.035) return;

    final int chunkMs = ((chunk.length * 1000) / 16000).round().clamp(10, 400);
    _voicedStallMs += chunkMs;
    if (_voicedStallMs < _stuckVoicedThresholdMs) return;

    final int nowMs = DateTime.now().millisecondsSinceEpoch;
    if (nowMs - _lastProgressEpochMs < _stuckVoicedThresholdMs) return;
    if (nowMs - _lastStuckBannerEpochMs < _stuckCooldownMs) return;

    _voicedStallMs = 0;
    _lastStuckBannerEpochMs = nowMs;
    if (!mounted) return;
    AppState.instance.showRecitationStuckBanner(
      isTajweedMode: AppState.instance.currentMode == AppMode.tajweed,
      onOpenGuide: (ctx) => DialogService.showAppGuide(ctx, initialTab: 1),
    );
  }

  void _cancelEnginePrewarm() {
    _prewarmEpoch++;
    _enginePrewarmTimer?.cancel();
    _enginePrewarmTimer = null;
  }

  void _syncMaglisBroadcastListeners() {
    final inSession = MaglisController.instance.inSession;
    unawaited(ScreenRecordingService.instance.setExternalMicActive(
      _isRecording || _isVoiceSearching,
      inMaglis: inSession,
    ));
    if (inSession && !_hasAttachedMaglisBroadcast && _ctrl != null) {
      _hasAttachedMaglisBroadcast = true;
      _ctrl!.addListener(_throttledBroadcastMaglisProgress);
      _ctrl!.globalRevision.addListener(_throttledBroadcastMaglisProgress);
      _ctrl!.activeAyah.addListener(_throttledBroadcastMaglisProgress);
    } else if (!inSession && _hasAttachedMaglisBroadcast) {
      _hasAttachedMaglisBroadcast = false;
      _maglisBroadcastThrottle?.cancel();
      _ctrl?.removeListener(_throttledBroadcastMaglisProgress);
      _ctrl?.globalRevision.removeListener(_throttledBroadcastMaglisProgress);
      _ctrl?.activeAyah.removeListener(_throttledBroadcastMaglisProgress);
    }
  }

  void _setupEngineSubscriptions() {
    _voiceSearchCtrl = AppVoiceSearchController(
      engine: _engine,
      repository: _repo,
    );
    AppState.instance.onPracticeStudioAsrReset = () {
      _voiceSearchCtrl.clear();
      if (_engine.isInitialized) {
        _engine.resetBuffer();
      }
    };
    AppState.instance.onPracticeStudioEnsureAiReady =
        (BuildContext? dialogContext) async {
      final ok = await _ensureEngineReady(dialogContext: dialogContext);
      if (ok) {
        await _voiceSearchCtrl.preloadIndex();
      }
      return ok;
    };
    AppState.instance.onPracticeStudioDetectAyah =
        (String asrText, {bool isFinal = false}) async {
      final trimmed = asrText.trim();
      if (trimmed.isEmpty) return null;
      _voiceSearchCtrl.repository ??= _repo;
      await _voiceSearchCtrl.preloadIndex();
      // Always clear previous search state so Basmalah (1:1) never locks
      // subsequent tail queries from detecting the real Surah (e.g. Al-Kahfi 18:1).
      _voiceSearchCtrl.clear();
      var anchor = await _voiceSearchCtrl.processRealtime(
        trimmed,
        minLength: 4,
      );
      if (anchor == null && (isFinal || trimmed.length >= 6)) {
        anchor = await _voiceSearchCtrl.stopSearch(
          trimmed,
          requireUnique: false,
        );
      }
      final res = _voiceSearchCtrl.currentResult.value;
      if (anchor != null) {
        return (
          surah: anchor.surah,
          ayah: anchor.ayah,
          isUnique: res?.isUnique ?? true,
          candidateCount: res?.candidates.length ?? 1,
        );
      }
      final top = res?.topMatch;
      if (top != null) {
        return (
          surah: top.surah,
          ayah: top.ayah,
          isUnique: res?.isUnique ?? false,
          candidateCount: res?.candidates.length ?? 1,
        );
      }
      return null;
    };
    AppState.instance.onPracticeStudioAsrFeedChunk =
        (chunk, {bool isFinal = false}) {
      if (_engine.isInitialized) {
        AppState.instance.isPracticeStudioAiReadyNotifier.value = true;
        return _engine.transcribe(chunk, isFinal: isFinal);
      } else if (!_isEngineLoading && _engineInitFuture == null) {
        unawaited(_trySilentEnsureEngineForStudio());
      }
      return false;
    };
    _transcriptionSub?.cancel();
    _transcriptionSub = _engine.transcriptionStream.listen((res) {
      if (AppState.instance.isPracticeStudioAsrListening && mounted) {
        if (res.text.isNotEmpty || res.tokens.isNotEmpty || res.isFinal) {
          AppState.instance.onPracticeStudioAsrResult?.call(res);
          AppState.instance.onPracticeStudioAsrTranscript
              ?.call(res.text, res.isFinal);
        }
        return;
      }
      if (AppState.instance.isTasbihAsrListening && mounted) {
        if (res.text.isNotEmpty || res.isFinal) {
          AppState.instance.onTasbihAsrTranscript?.call(res.text, res.isFinal);
        }
        return;
      }
      if (AppState.instance.isLiveSholatAsrListening && _isRecording && mounted) {
        if (res.text.isNotEmpty || res.isFinal) {
          AppState.instance.onLiveSholatAsrTranscript?.call(res.text, res.isFinal);
        }
        return;
      }
      if (AppState.instance.isIqroMode && _isRecording && mounted) {
        final int prevCorrect = IqroController.instance.correctCount;
        IqroController.instance.onTranscription(
          res.text,
          isFinal: res.isFinal,
        );
        if (IqroController.instance.correctCount != prevCorrect) {
          _voicedStallMs = 0;
          _lastProgressEpochMs = DateTime.now().millisecondsSinceEpoch;
          AppState.instance.dismissRecitationStuckBanner();
        }
        return;
      }
      if (AppState.instance.isPrayerMode &&
          AppState.instance.isPrayerAutoWakeListening &&
          _isRecording &&
          mounted) {
        if (res.text.isNotEmpty) {
          AppState.instance.onPrayerAutoWakeTranscript?.call(res.text);
        }
        return;
      }
      if (_isVoiceSearching && !_isVoiceSearchPaused && mounted) {
        if (res.text.isNotEmpty) {
          _voiceSearchAsrNotifier.value = res.text;
        }
        // In "Surah & Ayah" command mode (on-device Sherpa fallback for Chrome iOS /
        // offline browsers), keep streaming transcripts to _voiceSearchAsrNotifier and
        // skip verse-text recitation matching so it never hijacks Surah command navigation.
        if (AppState.instance.voiceSearchSurahCommandActive) {
          return;
        }
        final String effectiveText =
            res.text.trim().isNotEmpty ? res.text : _voiceSearchAsrText;

        unawaited(() async {
          try {
            final rtResult =
                await _voiceSearchCtrl.processRealtime(effectiveText);
            if (!mounted ||
                !_isVoiceSearching ||
                AppState.instance.voiceSearchSurahCommandActive) {
              return;
            }
            if (rtResult != null) {
              await _stopVoiceSearch(precalculatedResult: rtResult);
            } else if (res.isFinal) {
              final current = _voiceSearchCtrl.currentResult.value;
              // Only finalize on VAD silence if the user actually recited something
              if (effectiveText.trim().isNotEmpty &&
                  (current == null || !current.hasCandidates)) {
                final finalResult =
                    await _voiceSearchCtrl.stopSearch(effectiveText);
                if (!mounted ||
                    !_isVoiceSearching ||
                    AppState.instance.voiceSearchSurahCommandActive) {
                  return;
                }
                if (finalResult != null) {
                  await _stopVoiceSearch(precalculatedResult: finalResult);
                }
              }
            }
          } catch (e) {
            DebugLogger.logSimple('VOICE_SEARCH', '⚠️ Search error: $e');
          }
        }());
      }
    });
  }

  // Timer logic removed, we now rely on Sherpa's VAD endpoint with 4s silence

  @override
  void initState() {
    super.initState();
    unawaited(WearableControlService.instance.init());
    VoiceAssistantRouter.instance.init();
    VoiceAssistantRouter.instance.configure(
      onStartRecite: () {
        if (_isToggling) return;
        if (_isVoiceSearching) {
          unawaited(_stopVoiceSearch().then((_) => _toggleRecord()));
          return;
        }
        if (!_isRecording) {
          unawaited(_toggleRecord());
        }
      },
      onStartVoiceSearch: () {
        if (_isToggling) return;
        if (_isRecording) {
          unawaited(_toggleRecord().then((_) => _startVoiceSearch()));
          return;
        }
        if (!_isVoiceSearching) {
          unawaited(_startVoiceSearch());
        }
      },
      onStopActiveVoice: () {
        if (_isToggling) return;
        if (_isVoiceSearching) {
          unawaited(_stopVoiceSearch());
        } else if (_isRecording) {
          unawaited(_toggleRecord());
        }
      },
    );
    MaglisLinkService.instance.init();
    unawaited(SubscriptionService.instance.init());
    SubscriptionService.instance.webRedirectEventNotifier
        .addListener(_onWebXenditRedirectResult);
    initModelDownloadTracker();
    WidgetsBinding.instance.addObserver(this);
    AppState.instance.prayerAsrResetNonce
        .addListener(_onPrayerAsrResetRequested);
    AppState.instance.liveSholatAsrResetNonce
        .addListener(_onLiveSholatAsrResetRequested);
    AppState.instance.onLiveSholatAsrToggleRequested = _setLiveSholatAsrActive;
    TvVoiceRemoteService.instance.init(
      onTriggerRecite: () {
        if (_isToggling) return;
        if (_isVoiceSearching) {
          unawaited(_stopVoiceSearch().then((_) => _toggleRecord()));
          return;
        }
        if (!_isRecording) {
          unawaited(_toggleRecord());
        }
      },
      onTriggerSearch: () {
        if (_isToggling) return;
        if (_isRecording) {
          unawaited(_toggleRecord().then((_) => _startVoiceSearch()));
          return;
        }
        if (!_isVoiceSearching) {
          unawaited(_startVoiceSearch());
        }
      },
      onStopActiveVoice: () {
        if (_isToggling) return;
        if (_isVoiceSearching) {
          unawaited(_stopVoiceSearch());
        } else if (_isRecording) {
          unawaited(_toggleRecord());
        }
      },
      isReciting: () => _isRecording,
      isSearching: () => _isVoiceSearching,
      isHomeScreen: () =>
          AppState.instance.isHomeMode && !AppState.instance.isPrayerMode,
    );
    HardwareKeyboard.instance.addHandler(_handleGlobalTvVoiceShortcut);
    _setupEngineSubscriptions();
    if (!PlatformCapabilities.isWeb) {
      unawaited(ModelAssetManager.instance.ensureModelExtracted().catchError((e) {
        DebugLogger.logSimple('ASR', 'Background model extraction error: $e');
      }));
    }
    QuranAudioService.instance.onAudioProgress = ({
      int? surah,
      int? ayah,
      int? wordIndex,
      required bool isPlaying,
      required bool isBuffering,
      bool? isPaused,
    }) {
      // During active recording (e.g. Auto-Talqin single-word prompt in Mushaf or
      // any Hafiz/Voice Guide/Sajadah AI screen), do NOT hijack the ASR controller
      // with audio playback state. The controller must remain exclusively in ASR
      // tracking mode so live word detection never freezes.
      if (!_isRecording && _ctrl?.state != TrackerState.tracking) {
        _ctrl?.applyAudioProgress(
          surah: surah,
          ayah: ayah,
          wordIndex: wordIndex,
          isPlaying: isPlaying,
          isBuffering: isBuffering,
          isPaused: isPaused,
        );
      } else {
        _ctrl?.clearAudio();
      }
      AppState.instance.updateAudioState(
        surah: surah,
        ayah: ayah,
        wordIndex: wordIndex,
        isPlaying: isPlaying,
        isBuffering: isBuffering,
      );
    };
    QuranAudioService.instance.onPlayingChanged = _onVerseAudioPlayingChanged;
    MistakeAudioService.instance.isPlayingNotifier
        .addListener(_onMistakePlaybackChanged);
    IqroAudioService.instance.isPlayingNotifier
        .addListener(_onIqroPlaybackChanged);
    MaglisController.instance.sessionListenable
        .addListener(_onMaglisSessionChangedForIdleTimer);
    MaglisController.instance.sessionListenable
        .addListener(_syncMaglisBroadcastListeners);

    MaglisController.instance.onGetSnapshotCumulativeMap = () {
      return _ctrl?.highlightStore.buildSnapshotMap() ?? {};
    };

    MaglisController.instance.onRemoteRecitationProgress = ({
      required int surah,
      required int ayah,
      int? activeWord,
      List<int> greenWords = const [],
      List<int> yellowWords = const [],
      List<int> redWords = const [],
      Map<int, List<ReciterError>>? errors,
      Map<String, int>? cumulative,
      bool isReciting = true,
    }) {
      if (mounted && _ctrl != null) {
        _ctrl!.applyRemoteRecitation(
          surah: surah,
          ayah: ayah,
          activeWord: activeWord,
          greenWords: greenWords,
          yellowWords: yellowWords,
          redWords: redWords,
          errors: errors,
          cumulative: cumulative,
          isReciting: isReciting,
        );
      }
    };

    MaglisController.instance.onRemoteFloorClaimed = (surah, ayah) {
      if (mounted && _ctrl != null) {
        _ctrl!.setManualAyah(surah, ayah);
        _ctrl!.clearHighlightsForwardFrom(surah, ayah);
        _ctrl!.globalRevision.value++;
        _stopRecordingForRemoteClaim();
      }
    };

    MaglisController.instance.onBeforeSessionDisposed = () async {
      if (!mounted) return;
      if (_isVoiceSearching) {
        await _stopVoiceSearch();
      }
      if (_isRecording) {
        _isRecording = false;
        _isToggling = false;
        AppState.instance.setIsRecording(false);
        _maglisBroadcastThrottle?.cancel();
        await _audio.stop();
        _engine.resetBuffer();
        MadDurationMeter.instance.reset();
        _ctrl?.finalize();
        if (mounted) {
          setState(() {});
        }
      }
    };
    MaglisController.instance.onSessionEnded = () {
      _maglisPausedAutoMuted = false;
      AppState.instance.exitMaglisSession();
      if (mounted && _isRecording) {
        _stopRecordingForRemoteClaim();
      }
    };

    _init();
    // Defer update check by 5s so Play Core native code doesn't compete
    // with XNNPACK/ONNX initialization for memory and IPC resources
    // during the critical startup window.
    Future.delayed(const Duration(seconds: 15), _checkForUpdates);

    if (PlatformCapabilities.supportsHighRefreshRate) {
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        try {
          await FlutterDisplayMode.setHighRefreshRate();
        } catch (e) {
          DebugLogger.logSimple(
            'DisplayMode',
            'Failed to set high refresh rate: $e',
          );
        }
      });
    }
  }

  Future<void> _checkForUpdates() async {
    if (!PlatformCapabilities.isAndroid) return;
    try {
      const platform = MethodChannel('com.ngabar.app/playstore');
      final bool hasPlayStore =
          await platform.invokeMethod('isPlayStoreInstalled');

      if (!hasPlayStore) {
        DebugLogger.logSimple('Update',
            'Play Store missing (LineageOS). Bypassing Play Core API.');
        return;
      }

      final info = await InAppUpdate.checkForUpdate();
      if (info.updateAvailability == UpdateAvailability.updateAvailable) {
        await InAppUpdate.performImmediateUpdate();
      }
    } catch (e) {
      DebugLogger.logSimple(
          'Update', "Play Core update check aborted safely: $e");
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.detached) {
      QuranAudioService.instance.stop();
      _cancelEnginePrewarm();
      _maglisIdleTimer?.cancel();
      _maglisIdleTimer = null;
      _maglisSoloSince = null;
      _maglisPausedAutoMuted = false;
      if (MaglisController.instance.inSession) {
        unawaited(MaglisController.instance.leaveSession(explicitUserExit: false));
      }
      return;
    }

    if (state == AppLifecycleState.resumed) {
      _isBackgrounded = false;
      _maglisIdleTimer?.cancel();
      _maglisIdleTimer = null;
      bool leftSoloTimeout = false;
      if (_maglisSoloSince != null) {
        final elapsed = DateTime.now().difference(_maglisSoloSince!);
        if (elapsed >= const Duration(minutes: 15) &&
            MaglisController.instance.inSession &&
            MaglisController.instance.participantCount <= 1) {
          leftSoloTimeout = true;
          _maglisPausedAutoMuted = false;
          unawaited(MaglisController.instance.leaveSession(explicitUserExit: false));
        }
        _maglisSoloSince = null;
      }
      if (!_engine.isInitialized) {
        _scheduleEnginePrewarm();
      }
      if (!leftSoloTimeout && MaglisController.instance.inSession) {
        if (defaultTargetPlatform == TargetPlatform.android) {
          // Restore communication audio, pre-background mic state, and peer links
          // without killing the Maglis session while foreground service is disabled.
          final shouldUnmute = _maglisPausedAutoMuted;
          _maglisPausedAutoMuted = false;
          unawaited(_restoreMaglisOnResume(unmuteMic: shouldUnmute));
        } else {
          MaglisPlatform.setSpeaker(true);
        }
      } else {
        _maglisPausedAutoMuted = false;
      }
    }

    // On Desktop (Windows, macOS, Linux) and Web, alt-tab, tab switching, and loss of focus
    // must NEVER leave the Maglis session so users can multitask while talking/listening!
    final bool isDesktopOrWeb =
        PlatformCapabilities.isWeb || PlatformCapabilities.isDesktop;

    if (state == AppLifecycleState.paused) {
      _cancelEnginePrewarm();
      if (!isDesktopOrWeb) {
        _isBackgrounded = true;
        if (MaglisController.instance.inSession) {
          if (defaultTargetPlatform == TargetPlatform.android &&
              !MaglisController.instance.isMicMuted) {
            // Mute local mic in background without killing the Maglis session
            // while FOREGROUND_SERVICE_MICROPHONE is temporarily disabled.
            _maglisPausedAutoMuted = true;
            unawaited(MaglisController.instance.setMicMuted(true));
          }
          _onMaglisSessionChangedForIdleTimer();
        }
      }
    }
  }

  Future<void> _restoreMaglisOnResume({required bool unmuteMic}) async {
    if (!MaglisController.instance.inSession) return;
    try {
      await MaglisPlatform.initAudio();
      if (unmuteMic && MaglisController.instance.inSession) {
        await MaglisController.instance.setMicMuted(false);
      }
      if (MaglisController.instance.inSession) {
        await MaglisController.instance.retryConnections();
      }
    } catch (_) {}
  }

  void _onMaglisSessionChangedForIdleTimer() {
    if (!_isBackgrounded) return;
    if (MaglisController.instance.participantCount > 1) {
      // Someone joined while we are in background: cancel idle countdown!
      _maglisIdleTimer?.cancel();
      _maglisIdleTimer = null;
      _maglisSoloSince = null;
    } else if (MaglisController.instance.inSession &&
        _maglisIdleTimer == null) {
      // Alone in room while backgrounded: start fresh 15-minute countdown
      _maglisSoloSince = DateTime.now();
      _maglisIdleTimer = Timer(const Duration(minutes: 15), () {
        if (_isBackgrounded &&
            MaglisController.instance.inSession &&
            MaglisController.instance.participantCount <= 1) {
          unawaited(MaglisController.instance.leaveSession(explicitUserExit: false));
        }
      });
    }
  }

  void _onPrayerAsrResetRequested() {
    _engine.resetBuffer();
    _audio.clearBuffer();
    _resetStuckWatchdog();
  }

  void _onLiveSholatAsrResetRequested() {
    if (_isRecording && AppState.instance.isLiveSholatAsrListening) {
      _engine.resetBuffer();
    }
  }

  Future<bool> _setLiveSholatAsrActive(bool active) async {
    if (active) {
      if (!await _ensureMicPermission(PermissionReason.tracking)) {
        AppState.instance.isLiveSholatAsrListening = false;
        return false;
      }
      if (!await _ensureEngineReady()) {
        AppState.instance.isLiveSholatAsrListening = false;
        return false;
      }
      _engine.resetBuffer();
      _audio.clearBuffer();
      if (!_isRecording) {
        _liveSholatOwnsRecording = true;
        if (mounted) {
          setState(() => _isRecording = true);
        } else {
          _isRecording = true;
        }
        AppState.instance.setIsRecording(true);
        await _startAudioRecordingStream();
      }
      return true;
    } else {
      AppState.instance.isLiveSholatAsrListening = false;
      AppState.instance.onLiveSholatAsrTranscript = null;
      if (_liveSholatOwnsRecording && _isRecording) {
        _liveSholatOwnsRecording = false;
        await _audio.stop();
        _engine.resetBuffer();
        if (mounted) {
          setState(() => _isRecording = false);
        } else {
          _isRecording = false;
        }
        AppState.instance.setIsRecording(false);
      }
      return false;
    }
  }

  void _onWebXenditRedirectResult() {
    if (!mounted) return;
    final res = SubscriptionService.instance.webRedirectEventNotifier.value;
    if (res == null) return;
    if (res.active) {
      AppState.instance.showBanner(AppBannerInfo(
        id: 'xendit_paid_active',
        messageAr: 'تم تفعيل اشتراك نجابار بريميوم بنجاح!',
        messageEn: 'Payment verified via Xendit. Ngabar Premium is active!',
        messageId:
            'Pembayaran Xendit berhasil diverifikasi. Ngabar Premium aktif!',
        icon: Icons.verified_rounded,
      ));
    } else if (!res.paid && !res.notConfigured) {
      AppState.instance.showBanner(AppBannerInfo(
        id: 'xendit_pending_verify',
        messageAr: 'جاري انتظار تأكيد الدفع عبر Xendit (${res.status}).',
        messageEn: 'Xendit payment status: ${res.status}.',
        messageId:
            'Status pembayaran Xendit: ${res.status}. Selesaikan transaksi lalu cek ulang.',
        icon: Icons.payments_outlined,
        isWarning: true,
      ));
    }
  }

  @override
  void dispose() {
    SubscriptionService.instance.webRedirectEventNotifier
        .removeListener(_onWebXenditRedirectResult);
    AppState.instance.prayerAsrResetNonce
        .removeListener(_onPrayerAsrResetRequested);
    AppState.instance.liveSholatAsrResetNonce
        .removeListener(_onLiveSholatAsrResetRequested);
    if (identical(
      AppState.instance.onLiveSholatAsrToggleRequested,
      _setLiveSholatAsrActive,
    )) {
      AppState.instance.onLiveSholatAsrToggleRequested = null;
    }
    HardwareKeyboard.instance.removeHandler(_handleGlobalTvVoiceShortcut);
    MaglisLinkService.instance.dispose();
    VoiceAssistantRouter.instance.dispose();
    WearableControlService.instance.dispose();
    MaglisController.instance.sessionListenable
        .removeListener(_onMaglisSessionChangedForIdleTimer);
    MaglisController.instance.sessionListenable
        .removeListener(_syncMaglisBroadcastListeners);
    _maglisIdleTimer?.cancel();
    _maglisIdleTimer = null;
    _maglisSoloSince = null;
    _cancelEnginePrewarm();
    if (MaglisController.instance.inSession) {
      unawaited(MaglisController.instance.leaveSession());
    }
    MaglisController.instance.onRemoteFloorClaimed = null;
    MaglisController.instance.onRemoteRecitationProgress = null;
    MaglisController.instance.onGetSnapshotCumulativeMap = null;
    MaglisController.instance.onBeforeSessionDisposed = null;
    MaglisController.instance.onSessionEnded = null;
    if (_hasAttachedMaglisBroadcast) {
      _hasAttachedMaglisBroadcast = false;
      _maglisBroadcastThrottle?.cancel();
      _ctrl?.removeListener(_throttledBroadcastMaglisProgress);
      _ctrl?.globalRevision.removeListener(_throttledBroadcastMaglisProgress);
      _ctrl?.activeAyah.removeListener(_throttledBroadcastMaglisProgress);
    }
    if (!PlatformCapabilities.isWeb) {
      WidgetsBinding.instance.removeObserver(this);
    }
    QuranAudioService.instance.onAudioProgress = null;
    QuranAudioService.instance.onPlayingChanged = null;
    QuranAudioService.instance.stop();
    MistakeAudioService.instance.isPlayingNotifier
        .removeListener(_onMistakePlaybackChanged);
    MistakeAudioService.instance.stopPlayback();
    IqroAudioService.instance.isPlayingNotifier
        .removeListener(_onIqroPlaybackChanged);
    IqroAudioService.instance.stop();
    _transcriptionSub?.cancel();
    AppState.instance.onPracticeStudioAsrFeedChunk = null;
    AppState.instance.onPracticeStudioAsrReset = null;
    AppState.instance.onPracticeStudioDetectAyah = null;
    AppState.instance.onPracticeStudioEnsureAiReady = null;
    AppState.instance.isTasbihAsrListening = false;
    AppState.instance.onTasbihAsrTranscript = null;
    AppState.instance.trackerConfigNotifier
        .removeListener(_onTrackerConfigChanged);
    _ctrl?.removeListener(_onControllerProgressTick);
    _ctrl?.activeAyah.removeListener(_onControllerProgressTick);
    _audio.dispose();
    _ctrl?.dispose();
    _voiceSearchAsrNotifier.dispose();
    super.dispose();
  }

  void _onTrackerConfigChanged() {
    _ctrl?.updateConfig(AppState.instance.trackerConfigNotifier.value);
  }

  /// Sequential initialization pipeline in the background.
  /// Does not block the splash screen for the heavy model extraction.
  Future<void> _init() async {
    try {
      // ASR engine initialization is lazily deferred until the user initiates recitation
      // or voice search via _ensureEngineReady(), keeping silent reading cool, lean, and jank-free.
      if (mounted) setState(() => _initStatus = 'Loading Quran database…');
      // Start Mushaf preload before phoneme JSON loading so native extraction/atlas
      // load does not wait behind the 12.8 MB phoneme dataset.
      MushafView.preloadData();
      final service = _IsolateQuranMetadataService();
      _repo = QuranRepository(service);
      final initialSurah = AppState.instance.lastSurah;
      final initialAyah = AppState.instance.lastAyah;
      await _repo!.loadSurahAsync(initialSurah);
      _voiceSearchCtrl.repository = _repo;

      // Voice search phonetic index is lazily loaded on first voice search tap,
      // saving ~20MB RAM and preventing background isolate CPU churn during startup and silent reading.

      _ctrl = HighlightingController(
        engine: _engine,
        repository: _repo!,
        isTajweed: AppState.instance.currentMode == AppMode.tajweed,
        config: AppState.instance.trackerConfig,
        // onAyahChanged is called on explicit user actions (manual tap, session start).
        // Automatic ayah-advance uses flushAndResetForNextAyah() inside
        // HighlightingController itself — that handles the flush-before-reset pattern.
        // We only clear the audio processor's frame buffer here (which is a no-op anyway).
        onAyahChanged: () {
          // DO NOT call _audio.clearBuffer() here: in continuous recitation,
          // clearing the frame buffer discards up to 480ms of audio, causing
          // the model to drop the first 2 letters of the incoming ayah.
          // DO NOT call _engine.resetBuffer() here.
          // The correct reset path at ayah boundaries is flushAndResetForNextAyah()
          // which is triggered from _onIsolateWordMatched in HighlightingController.
          // Calling resetBuffer() here would wipe the live cache before the flush,
          // silently discarding the final word's right-context tail every ayah.
        },
      );
      AppState.instance.highlightingController = _ctrl;
      TvCastService.instance.attachController(_ctrl!);
      WearableControlService.instance.attachController(_ctrl!);
      _syncMaglisBroadcastListeners();
      _ctrl!.addListener(_onControllerProgressTick);
      _ctrl!.activeAyah.addListener(_onControllerProgressTick);
      AppState.instance.trackerConfigNotifier
          .addListener(_onTrackerConfigChanged);
      await _ctrl!.setTargetSurah(initialSurah);
      _ctrl!.setManualAyah(initialSurah, initialAyah);

      if (mounted) {
        setState(() {
          _isInit = false;
          if (VoiceAssistantRouter.instance.hasPendingCommand) {
            _showIntro = false;
          }
        });
      }
      MaglisLinkService.instance.isAppReady = true;
      VoiceAssistantRouter.instance.markAppReady();

      // Platform-aware ASR pre-warming:
      if (PlatformCapabilities.isWeb) {
        // On Web, warm up silently ONLY if the ~72MB model is already cached in browser IndexedDB.
        // If not cached, we strictly wait until the user taps Record to request bandwidth consent.
        _engine.isModelCached().then((isCached) {
          if (isCached && mounted && !_engine.isInitialized) {
            unawaited(_engine.initialize().catchError((_) {}));
          }
        });
      } else {
        // On Native (Android, iOS, Windows, macOS), schedule deferred pre-warm after the UI settles.
        _scheduleEnginePrewarm();
      }

      WidgetsBinding.instance.addPostFrameCallback((_) async {
        if (!mounted) return;
        if (VoiceAssistantRouter.instance.hasPendingCommand) {
          VoiceAssistantRouter.instance.consumePendingIfAny();
          return;
        }
        if (MaglisLinkService.instance.hasPendingRoomCode) {
          MaglisLinkService.instance.consumePendingIfAny(context);
          return;
        }

        if (PlatformCapabilities.isWeb)
          return; // Zero intro / popup interruptions on Web
        final prefs = await SharedPreferences.getInstance();
        final hasChosenTheme = prefs.getBool('has_chosen_theme') ?? false;
        if (!hasChosenTheme && mounted) {
          await DialogService.showThemeSelection(
            context,
            onThemeSelected: () {
              prefs.setBool('has_chosen_theme', true);
              Navigator.of(context).pop();
            },
          );
          if (mounted) {
            await Future<void>.delayed(const Duration(milliseconds: 250));
            await _checkAndShowAppGuide();
          }
        } else {
          await _checkAndShowAppGuide();
        }
      });
    } catch (e) {
      DebugLogger.logSimple('INIT', '❌ Error: $e');
      if (mounted) setState(() => _initStatus = 'Error: $e');
    }
  }

  Future<void> _checkAndShowAppGuide() async {
    final prefs = await SharedPreferences.getInstance();
    final hasSeen = prefs.getBool('has_seen_app_guide_v1') ?? false;
    if (!hasSeen && mounted) {
      DialogService.showAppGuide(context);
    }
  }

  /// Silently pre-warms the ASR neural engine in the background on native platforms
  /// only after Mushaf data is ready, preventing the 72.7 MB ONNX copy/init from
  /// contending with first-run extraction.
  void _scheduleEnginePrewarm() {
    if (PlatformCapabilities.isWeb || _engine.isInitialized) return;
    final int epoch = ++_prewarmEpoch;
    _enginePrewarmTimer?.cancel();
    _enginePrewarmTimer = null;
    unawaited(_waitAndArmEnginePrewarm(epoch));
  }

  Future<void> _waitAndArmEnginePrewarm(int epoch) async {
    if (AppState.instance.isMushafMode && !MushafProvider.instance.isReady) {
      await MushafProvider.instance.loadData();
    }
    if (!mounted ||
        _isBackgrounded ||
        _engine.isInitialized ||
        epoch != _prewarmEpoch) {
      return;
    }

    _enginePrewarmTimer = Timer(const Duration(milliseconds: 1500), () {
      _enginePrewarmTimer = null;
      if (!mounted ||
          _isBackgrounded ||
          _engine.isInitialized ||
          epoch != _prewarmEpoch) {
        return;
      }
      DebugLogger.logSimple('ASR', '⚡ Background pre-warming ASR engine...');
      unawaited(() async {
        try {
          await ModelAssetManager.instance.ensureModelExtracted();
          await _engine.initialize();
          AppState.instance.isPracticeStudioAiReadyNotifier.value =
              _engine.isInitialized;
        } catch (e) {
          DebugLogger.logSimple(
            'ASR',
            '⚠️ Background engine pre-warm safely handled error: $e',
          );
        }
      }());
    });
  }

  /// Ensures the ASR engine is initialized.
  /// On Web, prompts for user bandwidth consent if the ~72MB model is not yet downloaded.
  void _resetFailedEngine(String detail) {
    AppState.instance.resetModelDownload();
    AppState.instance.isPracticeStudioAiReadyNotifier.value = false;
    _engine = SherpaEngine();
    _setupEngineSubscriptions();
    DebugLogger.logSimple('ASR', '❌ ENGINE INIT ERROR: $detail');
    if (mounted) {
      final suffix = detail.isEmpty ? '' : ' ($detail)';
      AppState.instance.showBanner(AppBannerInfo(
        id: 'engine_init_failed',
        messageAr: 'تعذر تحميل أو تشغيل نموذج الذكاء الاصطناعي$suffix',
        messageEn: 'Failed to download or initialize AI voice model$suffix',
        messageId:
            'Gagal mengunduh atau menjalankan model suara AI. Periksa koneksi lalu coba lagi$suffix',
        icon: Icons.error_outline_rounded,
        isWarning: true,
      ));
    }
  }

  Future<void> _trySilentEnsureEngineForStudio() async {
    if (_engine.isInitialized || _isEngineLoading || _engineInitFuture != null) {
      return;
    }
    if (PlatformCapabilities.isWeb) {
      final cached = await _engine.isModelCached();
      if (!cached) return;
    }
    _isEngineLoading = true;
    try {
      await ModelAssetManager.instance.ensureModelExtracted();
      await _engine.initialize();
      AppState.instance.isPracticeStudioAiReadyNotifier.value =
          _engine.isInitialized;
    } catch (_) {
    } finally {
      _isEngineLoading = false;
    }
  }

  Future<bool> _ensureEngineReady({BuildContext? dialogContext}) async {
    _cancelEnginePrewarm();

    if (_engine.isInitialized) {
      AppState.instance.isPracticeStudioAiReadyNotifier.value = true;
      return true;
    }
    if (_engineInitFuture != null) {
      return _engineInitFuture!;
    }

    final activeCtx = (dialogContext != null && dialogContext.mounted)
        ? dialogContext
        : context;

    final future = () async {
      if (PlatformCapabilities.isWeb) {
        final bool isCached = await _engine.isModelCached();
        if (!isCached && activeCtx.mounted) {
          final bool? proceed =
              await DialogService.showModelDownload(activeCtx);
          if (proceed != true) {
            return false;
          }
        }
      }

      if (!_engine.isInitialized) {
        if (mounted) setState(() => _isEngineLoading = true);
        AppState.instance.startModelDownload();
        try {
          await ModelAssetManager.instance.ensureModelExtracted();
          await _engine.initialize();
          if (_engine.isInitialized) {
            AppState.instance.completeModelDownload();
            AppState.instance.isPracticeStudioAiReadyNotifier.value = true;
          } else {
            final String webErr =
                PlatformCapabilities.isWeb ? getWebSherpaError() : '';
            _resetFailedEngine(
              webErr.isNotEmpty ? webErr : 'Engine initialization incomplete',
            );
          }
        } catch (e) {
          _resetFailedEngine('$e');
        } finally {
          if (mounted) setState(() => _isEngineLoading = false);
        }
      }
      AppState.instance.isPracticeStudioAiReadyNotifier.value =
          _engine.isInitialized;
      return _engine.isInitialized;
    }();

    _engineInitFuture = future;
    try {
      return await future;
    } finally {
      if (identical(_engineInitFuture, future)) {
        _engineInitFuture = null;
      }
    }
  }

  Future<bool> _ensureMicPermission(PermissionReason reason) async {
    if (!PlatformCapabilities.isMobile) {
      return true;
    }
    final status = await Permission.microphone.status;
    if (status.isGranted) return true;

    final request = await Permission.microphone.request();
    if (request.isGranted) return true;

    if (mounted) {
      DialogService.showPermission(context, reason: reason);
      AppState.instance.showBanner(AppBannerInfo(
        id: 'mic_permission_needed',
        messageAr: 'يرجى السماح بصلاحية الميكروفون',
        messageEn: 'Microphone permission is required',
        icon: Icons.mic_off_rounded,
        isWarning: true,
      ));
    }
    return false;
  }

  bool _handleGlobalTvVoiceShortcut(KeyEvent event) {
    if (!AppState.instance.isTvLayoutActive) return false;
    final key = event.logicalKey;
    final bool isSearchKey = key == LogicalKeyboardKey.find ||
        key == LogicalKeyboardKey.browserSearch ||
        key == LogicalKeyboardKey.f9;
    final bool isAssistKey = key == LogicalKeyboardKey.launchAssistant;
    final bool isRecordKey = key == LogicalKeyboardKey.mediaRecord ||
        key == LogicalKeyboardKey.f10;
    if (!isSearchKey && !isAssistKey && !isRecordKey) return false;

    final focusCtx = FocusManager.instance.primaryFocus?.context;
    if (focusCtx?.findAncestorWidgetOfExactType<EditableText>() != null) {
      return false;
    }

    if (event is KeyRepeatEvent) return true;
    final String action;
    if (event is KeyDownEvent) {
      action = 'down';
    } else if (event is KeyUpEvent) {
      action = 'up';
    } else {
      return false;
    }

    TvVoiceRemoteService.instance.handleRemoteVoiceTrigger(
      keyCode: key.keyId,
      action: action,
      isSearchKey: isSearchKey,
      isRecordKey: isRecordKey,
      deviceName: 'Remote Keyboard',
    );
    return true;
  }

  Future<void> _startAudioRecordingStream({
    bool resetTvFailoverCursor = true,
  }) async {
    try {
      await ScreenRecordingService.instance.setExternalMicActive(
        true,
        inMaglis: MaglisController.instance.inSession,
      );
      await _audio.start(
        resetTvFailoverCursor: resetTvFailoverCursor,
        onTvSilenceFailover: () {
          if (!mounted || !_isRecording) return;
          unawaited(_startAudioRecordingStream(resetTvFailoverCursor: false));
        },
        onChunk: (chunk, isFinal) {
          // Software mute: drop mic frames while verse/comparison audio is playing or recording is inactive
          // so the AI model never hears the phone speaker or accepts input!
          if (QuranAudioService.instance.isPlaying ||
              MistakeAudioService.instance.isPlaying ||
              IqroAudioService.instance.isPlaying ||
              MaqamToneSynthesizer.instance.isPlaying ||
              (AppState.instance.isPrayerMode &&
                  AppState.instance.isPrayerAsrPaused) ||
              !_isRecording) {
            return;
          }
          if (AppState.instance.isLiveSholatAsrListening) {
            if (chunk.isNotEmpty) {
              double sumAbs = 0.0;
              int samples = 0;
              for (int i = 0; i < chunk.length; i += 8) {
                sumAbs += chunk[i].abs();
                samples++;
              }
              if (samples > 0) {
                final double micLevel =
                    ((sumAbs / samples) * 14.0).clamp(0.0, 1.0);
                AppState.instance.liveMicLevelNotifier.value = micLevel;
              }
            }
            _engine.transcribe(chunk, isFinal: isFinal);
            return;
          }
          if (AppState.instance.isPrayerMode &&
              AppState.instance.isPrayerAutoWakeListening) {
            _engine.transcribe(chunk, isFinal: isFinal);
            return;
          }
          ScreenRecordingService.instance.appendFloat32MicChunk(chunk);
          MistakeAudioService.instance.appendFloat32Chunk(chunk);
          if (!AppState.instance.isIqroMode) {
            MadDurationMeter.instance.onAudioChunk(chunk);
            PitchMaqamAnalyzer.instance.onAudioChunk(chunk);
          }
          if (AppState.instance.isIqroMode) {
            _engine.transcribe(chunk, isFinal: isFinal);
          } else {
            _ctrl?.feed(chunk, isFinal: isFinal);
          }
          _trackChunkForStuckDetector(chunk);
        },
      );
    } catch (e) {
      unawaited(ScreenRecordingService.instance.setExternalMicActive(
        false,
        inMaglis: MaglisController.instance.inSession,
      ));
      DebugLogger.logSimple('AUDIO', '❌ ERROR: $e');
      if (mounted) {
        setState(() => _isRecording = false);
        AppState.instance.setIsRecording(false);
        AppState.instance.showBanner(AppBannerInfo(
          id: 'audio_stream_error',
          messageAr: 'خطأ في الميكروفون: $e',
          messageEn: 'Microphone error: $e',
          icon: Icons.mic_off_rounded,
          isWarning: true,
        ));
      }
    }
  }

  void _onVerseAudioPlayingChanged(bool isAudio) {
    if (_isRecording) {
      // During active recording, single-word audition / Auto-Talqin must NEVER
      // stop/restart the hardware microphone. The software mute in
      // _startAudioRecordingStream (line 1032) already safely drops mic chunks
      // while QuranAudioService.instance.isPlaying is true, preventing speaker echo.
      // Stopping and restarting the hardware mic on Android within 500ms breaks
      // AudioRecord and permanently freezes AI detection!
      if (isAudio) {
        _isWordAuditionPlaying = QuranAudioService.instance.isSingleWordMode;
        if (!_isWordAuditionPlaying) {
          if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
            _audio.stop().catchError((_) {});
          }
        }
      } else if (!MistakeAudioService.instance.isPlaying &&
          !IqroAudioService.instance.isPlaying) {
        _audio.clearBuffer();
        final bool wasWordAudition = _isWordAuditionPlaying ||
            QuranAudioService.instance.isSingleWordMode;
        _isWordAuditionPlaying = false;

        if (!wasWordAudition) {
          _engine.resetBuffer();
          MadDurationMeter.instance.reset();
          if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
            _startAudioRecordingStream();
          }
        } else {
          // In single-word / Auto-Talqin prompt mode:
          // Audio playback just ended! Hardware mic was kept continuously streaming.
          // Software mute is automatically lifted, so resume ASR matching immediately
          // without restarting AudioRecord!
          _resetStuckWatchdog();
        }
      }
    }
  }

  void _onMistakePlaybackChanged() {
    final bool isPlayingMistake = MistakeAudioService.instance.isPlaying;
    if (_isRecording) {
      if (isPlayingMistake) {
        if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
          _audio.stop().catchError((_) {});
        }
      } else if (!QuranAudioService.instance.isPlaying &&
          !IqroAudioService.instance.isPlaying) {
        _audio.clearBuffer();
        _engine.resetBuffer();
        MadDurationMeter.instance.reset();
        if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
          _startAudioRecordingStream();
        }
      }
    }
  }

  void _onIqroPlaybackChanged() {
    final bool isPlayingIqro = IqroAudioService.instance.isPlaying;
    if (_isRecording) {
      if (isPlayingIqro) {
        if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
          _audio.stop().catchError((_) {});
        }
      } else if (!QuranAudioService.instance.isPlaying &&
          !MistakeAudioService.instance.isPlaying) {
        _audio.clearBuffer();
        _engine.resetBuffer();
        MadDurationMeter.instance.reset();
        if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
          _startAudioRecordingStream();
        }
      }
    }
  }

  /// Toggles recording on/off with hardware-safe locking.
  Future<void> _toggleRecord() async {
    if (_isToggling) return;
    _isToggling = true;

    try {
      if (_isRecording) {
        _resetStuckWatchdog();
        _maglisBroadcastThrottle?.cancel();
        MistakeAudioService.instance.flushPendingAndResetRing();
        await _audio.stop();
        unawaited(ScreenRecordingService.instance.setExternalMicActive(
          false,
          inMaglis: MaglisController.instance.inSession,
        ));
        _engine.resetBuffer();
        MadDurationMeter.instance.reset();
        if (AppState.instance.isIqroMode) {
          IqroController.instance.resetSessionBuffer();
        } else {
          _ctrl?.finalize();
        }
        if (!AppState.instance.isIqroMode && MaglisController.instance.inSession) {
          _broadcastMaglisProgress();
          unawaited(MaglisController.instance.releaseFloor(
            page: AppState.instance.currentMushafPage.value,
            surah: _ctrl?.targetSurah ?? AppState.instance.lastSurah,
            ayah: _ctrl?.activeAyah.value ?? AppState.instance.lastAyah,
          ));
          MaglisPlatform.setSpeaker(true);
        }
        // Screen remains awake continuously
        if (mounted) {
          setState(() {
            _isRecording = false;
          });
          AppState.instance.setIsRecording(false);
        }
      } else {
        if (!await _ensureMicPermission(PermissionReason.tracking)) {
          _isToggling = false;
          return;
        }

        // Give sonification audio player a brief headstart before mic locks hardware buffer
        await Future<void>.delayed(const Duration(milliseconds: 30));

        // Ensure engine is ready
        if (!await _ensureEngineReady()) {
          _isToggling = false;
          return;
        }

        QuranAudioService.instance.stop();
        IqroAudioService.instance.stop();
        _ctrl?.clearAudio();
        _engine.resetBuffer();
        MadDurationMeter.instance.reset();

        if (AppState.instance.isIqroMode) {
          IqroController.instance.resetSessionBuffer();
          if (mounted) setState(() => _isRecording = true);
          AppState.instance.setIsRecording(true);
          _resetStuckWatchdog();
          MistakeAudioService.instance.resetRingBuffer();
          await _startAudioRecordingStream();
          return;
        }

        if (_ctrl != null) {
          final int currentPage = AppState.instance.currentMushafPage.value;
          final int? activeAyah = _ctrl!.activeAyah.value;
          final int activeSurah = _ctrl!.targetSurah != 0
              ? _ctrl!.targetSurah
              : AppState.instance.lastSurah;

          int selectedSurah =
              QuranMetadata.isValidSurah(activeSurah) ? activeSurah : 1;
          int selectedAyah = (activeAyah != null && activeAyah > 0)
              ? activeAyah
              : AppState.instance.lastAyah;

          if (AppState.instance.isPrayerMode) {
            // In Prayer Mode (including Rakaat Flow), preserve the exact active
            // surah/ayah set by PrayerModeView instead of snapping to Mushaf page.
            selectedSurah = QuranMetadata.isValidSurah(_ctrl!.targetSurah)
                ? _ctrl!.targetSurah
                : AppState.instance.lastSurah;
            selectedAyah = (activeAyah != null && activeAyah > 0)
                ? activeAyah
                : (AppState.instance.lastAyah > 0
                    ? AppState.instance.lastAyah
                    : 1);
          } else if (AppState.instance.isMushafMode) {
            // In a Maglis session, if another peer was reciting or an active verse was established,
            // maintain that exact verse instead of falling back to the first ayah on the page!
            final maglis = MaglisController.instance;
            if (maglis.inSession &&
                maglis.remoteAyah > 0 &&
                (maglis.isRemoteReciting || activeAyah == null) &&
                MushafProvider.instance.isAyahOnPage(
                  pageNumber: currentPage,
                  surah: maglis.remoteSurah,
                  ayah: maglis.remoteAyah,
                )) {
              selectedSurah = maglis.remoteSurah;
              selectedAyah = maglis.remoteAyah;
            } else if (activeAyah == null ||
                !MushafProvider.instance.isAyahOnPage(
                  pageNumber: currentPage,
                  surah: selectedSurah,
                  ayah: activeAyah,
                )) {
              final firstOnPage =
                  MushafProvider.instance.getFirstAyahOnPage(currentPage);
              if (firstOnPage != null) {
                selectedSurah = firstOnPage.$1;
                selectedAyah = firstOnPage.$2;
              } else {
                selectedAyah = 1;
              }
            } else {
              selectedAyah = activeAyah;
            }
          } else {
            // In Verse List mode:
            // Verses are chosen manually in the active surah. Do not reset to first ayah of Mushaf page!
            selectedSurah = QuranMetadata.isValidSurah(_ctrl!.targetSurah)
                ? _ctrl!.targetSurah
                : AppState.instance.lastSurah;
            selectedAyah = (activeAyah != null && activeAyah > 0)
                ? activeAyah
                : (AppState.instance.lastAyah > 0
                    ? AppState.instance.lastAyah
                    : 1);
          }

          if (_ctrl!.targetSurah != selectedSurah ||
              !_ctrl!.isEngineSyncedToSurah(selectedSurah)) {
            await _ctrl!.setTargetSurah(
              selectedSurah,
              preserveOtherSurahStates: true,
              clearTargetSurah: false,
            );
          }
          _ctrl!.setManualAyah(selectedSurah, selectedAyah);
          AppState.instance.saveLastPosition(selectedSurah, selectedAyah);
          final mappedPage = MushafProvider.instance
              .getPageForAyah(selectedSurah, selectedAyah);
          if (mappedPage != null) {
            AppState.instance.saveMushafPage(mappedPage);
          }

          // Only clear highlighting when the reciter presses the record button:
          // The current verse and any verse coming after it clears its coloring/highlighting
          // so it can be recolored by the new record. Verses before are strictly preserved.
          _ctrl!.clearHighlightsForwardFrom(selectedSurah, selectedAyah);
          MaglisController.instance
              .clearHighlightsFrom(selectedSurah, selectedAyah);

          _lastProcessedAyah = null;
          _lastProcessedSurah = null;

          _ctrl!.globalRevision.value++;

          _ctrl!.setRemoteReciting(false);
          _ctrl!.startRecordingSession();
          if (MaglisController.instance.inSession) {
            MaglisController.instance.resetCompletedAyahsCounter();
            unawaited(MaglisController.instance.claimFloor(
              page: mappedPage ?? currentPage,
              surah: selectedSurah,
              ayah: selectedAyah,
              activeWord: 0,
            ));
          }
          if (mounted) setState(() => _isRecording = true);
          AppState.instance.setIsRecording(true);
          _resetStuckWatchdog();
          _onControllerProgressTick();
          _broadcastMaglisProgress();
          MistakeAudioService.instance.resetRingBuffer();
          await _startAudioRecordingStream();
        }
      }
    } catch (e) {
      DebugLogger.logSimple('RECORD', '❌ ERROR: $e');
      if (mounted) {
        setState(() {
          _isRecording = false;
        });
        AppState.instance.setIsRecording(false);
        AppState.instance.showBanner(AppBannerInfo(
          id: 'record_error',
          messageAr: 'خطأ في بدء التسجيل: $e',
          messageEn: 'Recording error: $e',
          icon: Icons.error_outline_rounded,
          isWarning: true,
        ));
      }
    } finally {
      _isToggling = false;
    }
  }

  void _stopRecordingForRemoteClaim() {
    if (!_isRecording) return;
    _isRecording = false;
    _isToggling = false;
    AppState.instance.setIsRecording(false);
    _resetStuckWatchdog();
    _maglisBroadcastThrottle?.cancel();
    MistakeAudioService.instance.flushPendingAndResetRing();
    _audio.stop();
    unawaited(ScreenRecordingService.instance.setExternalMicActive(
      false,
      inMaglis: MaglisController.instance.inSession,
    ));
    _engine.resetBuffer();
    _ctrl?.finalize();
    // Screen remains awake continuously
    if (mounted) {
      setState(() {});
    }
    if (MaglisController.instance.inSession &&
        !MaglisController.instance.isLeaving) {
      MaglisPlatform.setSpeaker(true);
    }
    AppState.instance.showBanner(AppBannerInfo(
      id: 'maglis_reciter_changed',
      messageAr: 'انتقلت التلاوة للمشارك الآخر • استمع وتابع معه',
      messageEn: 'Recitation passed to peer • Listen and follow along',
      icon: Icons.record_voice_over_rounded,
      customDuration: const Duration(seconds: 3),
    ));
  }

  Timer? _maglisBroadcastThrottle;
  int? _lastProcessedAyah;
  int? _lastProcessedSurah;

  void _throttledBroadcastMaglisProgress() {
    if (!MaglisController.instance.isLocalReciting || !_isRecording) return;
    final int? currentAyah = _ctrl?.activeAyah.value;
    // When ayah transitions or finishes, broadcast immediately to flush completed words without throttle lag
    if (currentAyah != null && currentAyah != _lastProcessedAyah) {
      _maglisBroadcastThrottle?.cancel();
      _broadcastMaglisProgress();
      return;
    }
    if (_maglisBroadcastThrottle?.isActive ?? false) return;
    _maglisBroadcastThrottle = Timer(const Duration(milliseconds: 35), () {
      _broadcastMaglisProgress();
    });
  }

  void _broadcastMaglisProgress() {
    final maglis = MaglisController.instance;
    if (!maglis.isLocalReciting || !_isRecording || _ctrl == null) return;

    final int targetSurah = _ctrl!.targetSurah;
    final int? activeAyah = _ctrl!.activeAyah.value;
    if (activeAyah == null) return;

    final int currentPage = AppState.instance.currentMushafPage.value;
    final int page =
        MushafProvider.instance.getPageForAyah(targetSurah, activeAyah) ??
            currentPage;

    // If activeAyah just advanced, ensure the previous ayah's final word is flushed preserving exact errors
    if (_lastProcessedAyah != null &&
        (_lastProcessedAyah != activeAyah ||
            _lastProcessedSurah != targetSurah)) {
      final prevAyah = _lastProcessedAyah!;
      final prevSurah = _lastProcessedSurah!;
      // Notify completed ayah to track progress against session target (without touching ASR)
      maglis.notifyAyahCompleted(prevSurah, prevAyah);

      final prevVerse = _ctrl!.repository.getVerse(prevSurah, prevAyah);
      final prevWordCount = prevVerse?.uthmaniWords.length ?? 0;
      final prevClassification = _ctrl!.extractAyahWordClassification(
        prevSurah,
        prevAyah,
        prevWordCount,
      );

      if (prevClassification.greenWords.isNotEmpty ||
          prevClassification.yellowWords.isNotEmpty ||
          prevClassification.redWords.isNotEmpty) {
        final prevPage =
            MushafProvider.instance.getPageForAyah(prevSurah, prevAyah) ?? page;
        maglis.broadcastRecitation(
          page: prevPage,
          surah: prevSurah,
          ayah: prevAyah,
          activeWord: null,
          greenWords: prevClassification.greenWords,
          yellowWords: prevClassification.yellowWords,
          redWords: prevClassification.redWords,
          errors: prevClassification.wordErrors,
        );
      }
    }
    _lastProcessedAyah = activeAyah;
    _lastProcessedSurah = targetSurah;

    // Scan canonical verse words directly from loaded repository (never depends on GPU page cache)
    final currentVerse = _ctrl!.repository.getVerse(targetSurah, activeAyah);
    final wordCount = currentVerse?.uthmaniWords.length ?? 0;

    final classification = _ctrl!.extractAyahWordClassification(
      targetSurah,
      activeAyah,
      wordCount,
    );

    final activeWord = _ctrl!.getLeadWordIndex(
      surah: targetSurah,
      ayah: activeAyah,
      totalWords: wordCount,
      isRecording: true,
    );

    maglis.broadcastRecitation(
      page: page,
      surah: targetSurah,
      ayah: activeAyah,
      activeWord: activeWord,
      greenWords: classification.greenWords,
      yellowWords: classification.yellowWords,
      redWords: classification.redWords,
      errors: classification.wordErrors,
    );
  }

  /// Toggles global voice search across the Quran
  Future<void> _toggleVoiceSearch() async {
    QuranAudioService.instance.stop();
    if (_isToggling) return;

    if (_isVoiceSearching) {
      await _stopVoiceSearch();
    } else {
      if (_isRecording) {
        await _toggleRecord();
      }
      await _startVoiceSearch();
    }
  }

  Future<void> _startVoiceSearch() async {
    QuranAudioService.instance.stop();
    if (_isVoiceSearching || _isToggling) return;
    _isToggling = true;

    try {
      if (!await _ensureMicPermission(PermissionReason.voiceSearch)) {
        _isToggling = false;
        return;
      }

      if (!await _ensureEngineReady()) {
        _isToggling = false;
        return;
      }

      // Suspend highlighting controller so it doesn't consume/reset the engine buffer!
      _ctrl?.finalize();

      // Ensure voice search repository is wired
      if (_voiceSearchCtrl.repository == null && _repo != null) {
        _voiceSearchCtrl.repository = _repo;
      }

      // SHOW UI IMMEDIATELY!
      if (mounted) {
        setState(() {
          _isVoiceSearching = true;
        });
      }
      _voiceSearchAsrNotifier.value = '';
      AppState.instance.onResetVoiceSearchAsr = () {
        _engine.resetBuffer();
        _audio.clearBuffer();
        _voiceSearchAsrNotifier.value = '';
      };

      await _voiceSearchCtrl.startSearch();

      _isVoiceSearchPaused = false;
      await ScreenRecordingService.instance.setExternalMicActive(
        true,
        inMaglis: MaglisController.instance.inSession,
      );
      await _startVoiceSearchAudioStream(resetTvFailoverCursor: true);
    } catch (e) {
      unawaited(ScreenRecordingService.instance.setExternalMicActive(
        false,
        inMaglis: MaglisController.instance.inSession,
      ));
      DebugLogger.logSimple('VOICE_SEARCH', '❌ START ERROR: $e');
      if (mounted) setState(() => _isVoiceSearching = false);
    } finally {
      _isToggling = false;
    }
  }

  Future<void> _startVoiceSearchAudioStream({
    bool resetTvFailoverCursor = true,
  }) async {
    await _audio.start(
      resetTvFailoverCursor: resetTvFailoverCursor,
      onTvSilenceFailover: () {
        if (!mounted || !_isVoiceSearching || _isVoiceSearchPaused) return;
        unawaited(_startVoiceSearchAudioStream(resetTvFailoverCursor: false));
      },
      onChunk: (chunk, isFinal) {
        if (!_isVoiceSearchPaused) {
          ScreenRecordingService.instance.appendFloat32MicChunk(chunk);
          _engine.transcribe(chunk, isFinal: isFinal);
        }
      },
    );
  }

  Future<void> _stopVoiceSearch({AnchorResult? precalculatedResult}) async {
    if (!_isVoiceSearching || _isToggling) return;
    _isToggling = true;
    _isVoiceSearchPaused = false;
    AppState.instance.voiceSearchSurahCommandActive = false;
    AppState.instance.voiceSearchInitialTab = 0;
    AppState.instance.onResetVoiceSearchAsr = null;

    try {
      await _audio.stop();
      unawaited(ScreenRecordingService.instance.setExternalMicActive(
        false,
        inMaglis: MaglisController.instance.inSession,
      ));
      _engine.resetBuffer();
      // Screen remains awake continuously

      if (mounted) {
        setState(() {
          _isVoiceSearching = false;
        });
      }

      AnchorResult? result = precalculatedResult;
      if (result == null) {
        result = await _voiceSearchCtrl.stopSearch(_voiceSearchAsrText);
      }
      _voiceSearchCtrl.clear();
      if (result != null && _ctrl != null) {
        final app = AppState.instance;
        final bool keepPrayerMode =
            AppFlavorConfig.current.flavor == AppFlavor.mipray ||
                app.isPrayerMode;
        if (app.isHomeMode) app.setHomeMode(false);
        if (app.isIqroMode) app.setIqroMode(false);
        if (keepPrayerMode) {
          if (!app.isPrayerMode) {
            await app.setPrayerMode(true);
          }
          if (app.prayerFlowConfig.enabled) {
            await app.setPrayerFlowConfig(
              app.prayerFlowConfig.copyWith(enabled: false),
            );
          }
        } else {
          if (app.isPrayerMode) app.setPrayerMode(false);
          if (!app.isMushafMode) app.setMushafMode(true);
        }

        await _ctrl!.setTargetSurah(
          result.surah,
          preserveOtherSurahStates: true,
          clearTargetSurah: false,
        );
        _ctrl!.setManualAyah(result.surah, result.ayah);
        app.saveLastPosition(result.surah, result.ayah);
        final mappedPage =
            MushafProvider.instance.getPageForAyah(result.surah, result.ayah);
        if (mappedPage != null) {
          app.saveMushafPage(mappedPage);
        }
        if (!keepPrayerMode) {
          app.triggerMushafAyahSpotlight(result.surah, result.ayah);
        }
      } else {
        // Fallback: resume previous state if no Ayah was found
        _ctrl?.resumeTracking();

        AppState.instance.showAyahNotFoundBanner();
      }
    } catch (e) {
      DebugLogger.logSimple('VOICE_SEARCH', '❌ STOP ERROR: $e');
    } finally {
      _isToggling = false;
    }
  }

  void _onVoiceSearchHoldChanged(bool isPaused) {
    _isVoiceSearchPaused = isPaused;
    if (isPaused) {
      // Release hardware microphone cleanly so Android SpeechRecognizer (Surah & Ayah mode)
      // can capture audio without AudioRecord contention.
      unawaited(_audio.stop());
    } else if (_isVoiceSearching) {
      _engine.resetBuffer();
      _audio.clearBuffer();
      unawaited(_startVoiceSearchAudioStream(resetTvFailoverCursor: false));
    }
  }

  /// Warm, elegant splash screen with Quran ayah.
  Widget _loadingScreen() {
    final ThemeColors c = AppState.instance.colors;
    if (kIsWeb) {
      return Scaffold(
        backgroundColor: c.bg,
        body: const SizedBox.expand(),
      );
    }
    return Scaffold(
      backgroundColor: c.bg,
      body: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Spacer(flex: 3),

            // ── Decorative top line ──
            Container(
              width: 60,
              height: 1.5,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [
                    Colors.transparent,
                    c.gold.withValues(alpha: 0.4),
                    Colors.transparent,
                  ],
                ),
              ),
            ),
            const SizedBox(height: 24),

            // ── Quran Ayah ──
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  'وَلَقَدْ يَسَّرْنَا الْقُرْآنَ لِلذِّكْرِ فَهَلْ مِن مُّدَّكِرٍ',
                  style: TextStyle(
                    color: c.text.withValues(alpha: 0.7),
                    fontSize: 24,
                  ),
                  textAlign: TextAlign.center,
                  textDirection: TextDirection.rtl,
                ),
              ),
            ),

            const SizedBox(height: 24),

            // ── Decorative bottom line ──
            Container(
              width: 60,
              height: 1.5,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [
                    Colors.transparent,
                    c.gold.withValues(alpha: 0.4),
                    Colors.transparent,
                  ],
                ),
              ),
            ),

            const Spacer(flex: 2),

            // ── Loading indicator ──
            SizedBox(
              width: 22,
              height: 22,
              child: CircularProgressIndicator(
                strokeWidth: 1.5,
                valueColor: AlwaysStoppedAnimation(
                  c.gold.withValues(alpha: 0.5),
                ),
              ),
            ),
            const SizedBox(height: 12),
            Text(
              _initStatus,
              style: TextStyle(
                color: c.muted.withValues(alpha: 0.5),
                fontSize: 12,
              ),
            ),
            const Spacer(flex: 1),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_showIntro) {
      return IntroBismillahPage(
        onFinish: () {
          if (mounted) setState(() => _showIntro = false);
        },
      );
    }
    if (_isInit) return _loadingScreen();
    final trackingScreen = TrackingScreen(
      controller: _ctrl!,
      isRecording: _isRecording,
      isLoadingEngine: _isEngineLoading,
      isVoiceSearching: _isVoiceSearching,
      voiceSearchText: _voiceSearchAsrText,
      voiceSearchTextNotifier: _voiceSearchAsrNotifier,
      voiceSearchController: _voiceSearchCtrl,
      onToggleRecord: _toggleRecord,
      onVoiceSearchToggle: _toggleVoiceSearch,
      isVoiceSearchLoading: _voiceSearchCtrl.isIndexLoading,
      onVoiceSearchHoldChanged: _onVoiceSearchHoldChanged,
      onSelectVoiceCandidate: (surah, ayah) {
        _stopVoiceSearch(
          precalculatedResult: AnchorResult(surah: surah, ayah: ayah),
        );
      },
      onClearBuffer: () {
        _engine.resetBuffer();
        MadDurationMeter.instance.reset();
        _audio.clearBuffer();
      },
    );

    final homeScreen = HomeScreen(
      controller: _ctrl!,
      isRecording: _isRecording,
      onVoiceSearchToggle: _toggleVoiceSearch,
      onToggleRecord: _toggleRecord,
    );

    return ValueListenableBuilder<bool>(
      valueListenable: AppState.instance.homeModeNotifier,
      builder: (context, isHomeMode, _) {
        return IndexedStack(
          index: isHomeMode ? 0 : 1,
          children: [
            homeScreen,
            trackingScreen,
          ],
        );
      },
    );
  }
}
