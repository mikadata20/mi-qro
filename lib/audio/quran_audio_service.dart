import 'dart:async';
import 'dart:developer' show log;
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:audio_session/audio_session.dart';
import 'package:http/http.dart' as http;
import 'package:just_audio/just_audio.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../core/app_state.dart';
import '../core/highlighting_controller.dart';
import 'quran_audio_handler.dart';
import 'quran_timing_service.dart';

/// Metadata describing a Murottal reciter (Qari) supported via EveryAyah.
class QariReciter {
  final String id;
  final String name;
  final String shortName;
  final String everyAyahFolder;
  final bool supportsWordTiming;

  const QariReciter({
    required this.id,
    required this.name,
    required this.shortName,
    required this.everyAyahFolder,
    this.supportsWordTiming = false,
  });

  String get baseUrl => 'https://everyayah.com/data/$everyAyahFolder';
}

/// Canonical reciter presets for verse-by-verse and continuous Murottal.
class QariCatalog {
  QariCatalog._();

  static const QariReciter husary = QariReciter(
    id: 'husary_64',
    name: 'Mahmoud Khalil Al-Husary',
    shortName: 'Al-Husary',
    everyAyahFolder: 'Husary_64kbps',
    supportsWordTiming: true,
  );

  static const List<QariReciter> all = [
    husary,
    QariReciter(
      id: 'alafasy_128',
      name: 'Mishary Rashid Alafasy',
      shortName: 'Alafasy',
      everyAyahFolder: 'Alafasy_128kbps',
    ),
    QariReciter(
      id: 'abdul_basit_64',
      name: 'Abdul Basit Abdus Samad',
      shortName: 'Abdul Basit',
      everyAyahFolder: 'Abdul_Basit_Murattal_64kbps',
    ),
    QariReciter(
      id: 'minshawi_128',
      name: 'Muhammad Siddiq Al-Minshawi',
      shortName: 'Al-Minshawi',
      everyAyahFolder: 'Minshawy_Murattal_128kbps',
    ),
    QariReciter(
      id: 'sudais_192',
      name: 'Abdurrahman As-Sudais',
      shortName: 'As-Sudais',
      everyAyahFolder: 'Abdurrahmaan_As-Sudais_192kbps',
    ),
    QariReciter(
      id: 'ghamadi_40',
      name: "Sa'ad Al-Ghamdi",
      shortName: 'Al-Ghamdi',
      everyAyahFolder: 'Ghamadi_40kbps',
    ),
  ];

  static QariReciter byId(String? id) {
    if (id == null) return husary;
    for (final q in all) {
      if (q.id == id) return q;
    }
    return husary;
  }
}

/// Optional A–B verse range loop settings for Hifz & repetitive listening.
class AudioLoopConfig {
  final bool enabled;
  final int surah;
  final int startAyah;
  final int endAyah;
  final int repeatTotal; // 0 = infinite
  final int completedRepeats;

  const AudioLoopConfig({
    this.enabled = false,
    this.surah = 1,
    this.startAyah = 1,
    this.endAyah = 1,
    this.repeatTotal = 3,
    this.completedRepeats = 0,
  });

  static const AudioLoopConfig off = AudioLoopConfig();

  AudioLoopConfig copyWith({
    bool? enabled,
    int? surah,
    int? startAyah,
    int? endAyah,
    int? repeatTotal,
    int? completedRepeats,
  }) {
    final int s = QuranMetadata.clampSurah(surah ?? this.surah);
    final int maxA = QuranMetadata.getAyahCount(s);
    final int sA = (startAyah ?? this.startAyah).clamp(1, maxA);
    final int eA = (endAyah ?? this.endAyah).clamp(sA, maxA);
    return AudioLoopConfig(
      enabled: enabled ?? this.enabled,
      surah: s,
      startAyah: sA,
      endAyah: eA,
      repeatTotal: (repeatTotal ?? this.repeatTotal).clamp(0, 50),
      completedRepeats: (completedRepeats ?? this.completedRepeats).clamp(0, 999),
    );
  }
}

/// Central Quran Audio Service facade.
///
/// Unifies both word-level auditioning and full-Ayah recitation under the exact same
/// professional audio engine (matching `AudioCtrl` from `quran_library`):
/// - Reciter: Mahmoud Khalil Al-Husary exclusively across both words and ayahs.
/// - Data Source: MP3Quran v4 streaming API with sample-accurate timestamp seeking.
/// - Zero player conflict: uses a single [AudioPlayer] instance to eliminate native
///   audio focus contention, resource duplication, and "Loading interrupted" crashes.
class QuranAudioService {
  QuranAudioService._() {
    _player.onAudioProgress = ({
      int? surah,
      int? ayah,
      int? wordIndex,
      required bool isPlaying,
      required bool isBuffering,
      bool? isPaused,
    }) {
      onAudioProgress?.call(
        surah: surah,
        ayah: ayah,
        wordIndex: wordIndex,
        isPlaying: isPlaying,
        isBuffering: isBuffering,
        isPaused: isPaused,
      );
    };
    _player.onPlayingChanged = (playing) {
      isPlayingNotifier.value = playing;
      onPlayingChanged?.call(playing);
    };
  }
  static final QuranAudioService instance = QuranAudioService._();

  final VerseAudioPlayer _player = VerseAudioPlayer();

  static const String _prefQariKey = 'quran_audio_qari_v1';
  static const String _prefSpeedKey = 'quran_audio_speed_v1';
  static const List<double> speedOptions = [0.75, 0.9, 1.0, 1.15, 1.25, 1.5];

  final ValueNotifier<bool> isPlayingNotifier = ValueNotifier<bool>(false);
  final ValueNotifier<QariReciter> selectedQariNotifier =
      ValueNotifier<QariReciter>(QariCatalog.husary);
  final ValueNotifier<double> playbackSpeedNotifier =
      ValueNotifier<double>(1.0);
  final ValueNotifier<AudioLoopConfig> loopConfigNotifier =
      ValueNotifier<AudioLoopConfig>(AudioLoopConfig.off);
  final ValueNotifier<Duration?> sleepTimerRemainingNotifier =
      ValueNotifier<Duration?>(null);
  final ValueNotifier<bool> stopAfterSurahNotifier =
      ValueNotifier<bool>(false);

  Timer? _sleepTimer;
  int _wordLoopSession = 0;
  AudioProgressCallback? onAudioProgress;
  ValueChanged<bool>? onPlayingChanged;

  QariReciter get selectedQari => selectedQariNotifier.value;
  double get playbackSpeed => playbackSpeedNotifier.value;
  AudioLoopConfig get loopConfig => loopConfigNotifier.value;
  Duration? get sleepTimerRemaining => sleepTimerRemainingNotifier.value;
  bool get stopAfterSurah => stopAfterSurahNotifier.value;

  Future<void> loadPreferences() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final qari = QariCatalog.byId(prefs.getString(_prefQariKey));
      selectedQariNotifier.value = qari;
      final spd = (prefs.getDouble(_prefSpeedKey) ?? 1.0).clamp(0.5, 2.0);
      playbackSpeedNotifier.value = spd;
    } catch (_) {}
  }

  Future<void> setQari(QariReciter qari) async {
    if (selectedQariNotifier.value.id == qari.id) return;
    selectedQariNotifier.value = qari;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefQariKey, qari.id);
    } catch (_) {}

    final curS = activeSurah ?? _player.currentSurah;
    final curA = activeAyah ?? _player.currentAyah;
    if (isPlaying && curS != null && curA != null) {
      await _player.stop();
      await play(surah: curS, ayah: curA, continuous: _player._isContinuous);
    }
  }

  Future<void> setPlaybackSpeed(double speed) async {
    final clamped = speed.clamp(0.5, 2.0);
    playbackSpeedNotifier.value = clamped;
    await _player.setSpeed(clamped);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setDouble(_prefSpeedKey, clamped);
    } catch (_) {}
  }

  void setLoopConfig(AudioLoopConfig config) {
    loopConfigNotifier.value = config;
  }

  void clearLoop() {
    loopConfigNotifier.value = AudioLoopConfig.off;
  }

  /// Starts playback looped across `[startAyah..endAyah]` in [surah].
  Future<void> playLoopRange({
    required int surah,
    required int startAyah,
    required int endAyah,
    int repeatTotal = 3,
  }) async {
    final cfg = const AudioLoopConfig(enabled: true).copyWith(
      enabled: true,
      surah: surah,
      startAyah: startAyah,
      endAyah: endAyah,
      repeatTotal: repeatTotal,
      completedRepeats: 0,
    );
    loopConfigNotifier.value = cfg;
    await play(surah: cfg.surah, ayah: cfg.startAyah, continuous: true);
  }

  void setStopAfterCurrentSurah(bool value) {
    stopAfterSurahNotifier.value = value;
  }

  void setSleepTimer(Duration? duration) {
    _sleepTimer?.cancel();
    _sleepTimer = null;
    if (duration == null || duration.inSeconds <= 0) {
      sleepTimerRemainingNotifier.value = null;
      return;
    }
    sleepTimerRemainingNotifier.value = duration;
    _sleepTimer = Timer.periodic(const Duration(seconds: 1), (t) {
      final rem = sleepTimerRemainingNotifier.value;
      if (rem == null || rem.inSeconds <= 1) {
        t.cancel();
        _sleepTimer = null;
        sleepTimerRemainingNotifier.value = null;
        if (isPlaying || isBuffering) {
          unawaited(pause());
        }
      } else {
        sleepTimerRemainingNotifier.value = Duration(seconds: rem.inSeconds - 1);
      }
    });
  }

  bool get isSingleWordMode => _player.isSingleWordMode;
  bool get isPreparingNewTrack => _player.isPreparingNewTrack;
  bool get isPaused => _player.isPaused;
  bool get isPlaying => _player.isPlaying;
  bool get isBuffering => _player.isBuffering;
  int? get activeSurah => _player.activeSurah;
  int? get activeAyah => _player.activeAyah;
  int? get activeWordIndex => _player.activeWordIndex;

  /// Returns the streaming URL for a Surah audio file using active Qari.
  static String getSurahAudioUrl(int surah) =>
      VerseAudioPlayer.getSurahAudioUrl(surah);

  /// Pre-caches or resolves Ayah audio file in background for instant 0ms playback.
  static Future<String> ensureAyahDownloaded(int surah, int ayah) =>
      VerseAudioPlayer.ensureAyahDownloaded(
        surah,
        ayah,
        qari: QuranAudioService.instance.selectedQari,
      );

  /// Plays an individual word or word phrase using Al-Husary's recitation from MP3Quran.
  /// If [endWordIndex] is supplied, clips audio from [wordIndex] through [endWordIndex].
  Future<void> playWord({
    required int surah,
    required int ayah,
    required int wordIndex,
    int? endWordIndex,
  }) async {
    _wordLoopSession++;
    await _player.playWord(
      surah: surah,
      ayah: ayah,
      wordIndex: wordIndex,
      endWordIndex: endWordIndex,
    );
  }

  /// Repeats a word (or multi-word span) [repeatCount] times (Pen Belajar 3x mode).
  Future<void> playWordLoop({
    required int surah,
    required int ayah,
    required int wordIndex,
    int? endWordIndex,
    int repeatCount = 3,
  }) async {
    final int mySession = ++_wordLoopSession;
    for (int i = 0; i < repeatCount; i++) {
      if (mySession != _wordLoopSession) return;
      await _player.playWord(
        surah: surah,
        ayah: ayah,
        wordIndex: wordIndex,
        endWordIndex: endWordIndex,
      );
      if (mySession != _wordLoopSession) return;
      // Wait for single-word clip completion (up to 6s guard)
      final deadline = DateTime.now().add(const Duration(seconds: 6));
      while (mySession == _wordLoopSession &&
          (_player.isPlaying || _player.isBuffering) &&
          DateTime.now().isBefore(deadline)) {
        await Future<void>.delayed(const Duration(milliseconds: 90));
      }
      if (mySession != _wordLoopSession) return;
      if (i < repeatCount - 1) {
        await Future<void>.delayed(const Duration(milliseconds: 180));
      }
    }
  }

  /// Plays the specified [ayah] in [surah] recited by Mahmoud Khalil Al-Husary.
  Future<void> play({
    required int surah,
    required int ayah,
    required bool continuous,
  }) async {
    _wordLoopSession++;
    await _player.play(
      surah: surah,
      ayah: ayah,
      continuous: continuous,
    );
  }

  /// Pauses the active playback.
  Future<void> pause() async {
    _wordLoopSession++;
    await _player.pause();
  }

  /// Resumes the paused playback.
  Future<void> resume() async {
    await _player.resume();
  }

  /// Completely stops playback and resets state.
  Future<void> stop() async {
    _wordLoopSession++;
    await _player.stop();
  }

  /// Skips to the next Ayah in the Surah or subsequent Surah.
  Future<void> skipToNextAyah() async {
    await _player.skipToNextAyah();
  }

  /// Skips to the previous Ayah in the Surah or prior Surah.
  Future<void> skipToPreviousAyah() async {
    await _player.skipToPreviousAyah();
  }

  /// Exposes the underlying AudioPlayer.
  AudioPlayer get audioPlayer => _player.audioPlayer;

  /// Seeks to a position in active playback.
  Future<void> seek(Duration position) async {
    await _player.seek(position);
  }

  /// Releases all player resources.
  Future<void> dispose() async {
    await _player.dispose();
  }

  /// Toggles Ayah playback: if currently playing/buffering this ayah -> stop; otherwise -> stop any active playback and play.
  Future<void> toggleAyah({
    required int surah,
    required int ayah,
    required HighlightingController controller,
    bool continuous = true,
    VoidCallback? onTap,
  }) async {
    onTap?.call();

    final bool isThisAyahActive =
        ((controller.isAudioPlaying || controller.isAudioBuffering) &&
            controller.audioSurah == surah &&
            controller.audioAyah == ayah) ||
        ((isPlaying || isBuffering) &&
            activeSurah == surah &&
            activeAyah == ayah);

    if (isThisAyahActive) {
      // STOP button pressed: stop playback completely
      await stop();
      controller.clearAudio();
    } else {
      // PLAY button pressed: play the requested Ayah directly
      controller.clearAudio();
      await play(
        surah: surah,
        ayah: ayah,
        continuous: continuous,
      );
    }
  }
}

/// Verse and word audio playback service directly matching the professional architecture
/// and stability patterns of `quran_library` and `alquranalkareem`.
///
/// Architecture & Highlights:
/// - **Reciter**:  Mahmoud Khalil Al-Husary at **64kbps** (per-Ayah files from EveryAyah).
/// - **Zero Full-Surah Downloads**: Only downloads isolated, tiny per-Ayah files (~20-40 KB each).
/// - **Fast First-Time Local Disk Cache**: Caches each Ayah file to `quran_audio/Husary_64kbps/$s$a.mp3`.
///   Once cached, playback from disk is 100% instant (0ms latency, zero network wait).
/// - **Frame-Accurate Word Highlighting**: Synced with Quran.com Reciter 6 (Mahmoud Khalil Al-Husary)
///   0ms-relative word segments from [QuranTimingService].
/// - **Single Word Playback**: Plays any tapped word in  Al-Husary's voice by seeking to
///   the exact millisecond boundaries of that word in the cached Ayah file.
/// - **Background Pre-Warming**: While Ayah $N$ is actively playing, automatically pre-downloads
///   Ayah $N+1$ so continuous transitions between verses are seamless.
/// Progress callback signature emitted by [VerseAudioPlayer].
typedef AudioProgressCallback = void Function({
  int? surah,
  int? ayah,
  int? wordIndex,
  required bool isPlaying,
  required bool isBuffering,
  bool? isPaused,
});

class VerseAudioPlayer {
  static const String everyAyahHusaryBaseUrl =
      'https://everyayah.com/data/Husary_64kbps';

  /// Canonical Ayah count for Surahs 1 to 114 from QuranMetadata.
  static List<int> get surahAyahCounts => QuranMetadata.surahAyahCounts;

  AudioPlayer? _player;
  StreamSubscription<Duration>? _positionSub;
  StreamSubscription<PlayerState>? _playerStateSub;
  StreamSubscription<SequenceState?>? _sequenceSub;

  int _sessionId = 0;
  int? _currentSurah;
  int? _currentAyah;
  bool _isContinuous = true;
  bool _isHandlingComplete = false;
  bool _isAdvancingSurah = false;
  double _lastCompleteTime = 0.0;

  // Gapless continuous playlist state
  List<int> _playlistAyahs = [];
  int? _playlistSurah;
  bool _isPreparingNewTrack = false;

  // Single word auditioning mode state
  bool _isSingleWordMode = false;
  int? _targetWordIndex;
  int? _targetWordEndMs;
  Timer? _singleWordSafetyTimer;

  // Pause retention state
  bool _isPaused = false;
  int? _pausedSurah;
  int? _pausedAyah;
  int? _pausedWordIndex;

  AudioProgressCallback? onAudioProgress;
  ValueChanged<bool>? onPlayingChanged;

  int? _activeSurah;
  int? _activeAyah;
  int? _activeWordIndex;
  bool _isPlaying = false;
  bool _isBuffering = false;

  bool get isPaused => _isPaused;
  bool get isPreparingNewTrack => _isPreparingNewTrack;
  int? get pausedSurah => _pausedSurah;
  int? get pausedAyah => _pausedAyah;
  int? get pausedWordIndex => _pausedWordIndex;
  bool get isPlaying => _isPlaying;
  bool get isBuffering => _isBuffering;
  bool get isSingleWordMode => _isSingleWordMode;
  int? get activeWordIndex => _activeWordIndex ?? _targetWordIndex;
  int? get currentSurah => _activeSurah ?? _currentSurah;
  int? get currentAyah => _activeAyah ?? _currentAyah;
  int? get activeSurah => _activeSurah;
  int? get activeAyah => _activeAyah;

  void _notifyProgress() {
    onAudioProgress?.call(
      surah: _activeSurah,
      ayah: _activeAyah,
      wordIndex: _activeWordIndex,
      isPlaying: _isPlaying,
      isBuffering: _isBuffering,
      isPaused: _isPaused,
    );
  }

  void _setBuffering(bool buffering) {
    if (_isBuffering != buffering) {
      _isBuffering = buffering;
      _notifyProgress();
    }
  }

  void _setPlaying(bool playing) {
    if (_isPlaying != playing) {
      _isPlaying = playing;
      onPlayingChanged?.call(playing);
      _notifyProgress();
    }
  }

  void _setVerse(int? surah, int? ayah) {
    bool changed = false;
    if (_activeSurah != surah) {
      _activeSurah = surah;
      changed = true;
    }
    if (_activeAyah != ayah) {
      _activeAyah = ayah;
      changed = true;
    }
    if (changed) {
      if (surah != null && ayah != null) {
        AppState.instance.saveLastPosition(surah, ayah);
        if (!_isSingleWordMode) {
          QuranAudioHandler.instance.updateVerse(surah: surah, ayah: ayah);
        }
      }
      _notifyProgress();
    }
  }

  void _setWordIndex(int? wordIndex) {
    if (_activeWordIndex != wordIndex) {
      _activeWordIndex = wordIndex;
      _notifyProgress();
    }
  }

  /// Formats the standard canonical 6-digit audio filename (e.g. 001001.mp3).
  static String formatAyahAudioFileName(int surah, int ayah) {
    final s = surah.toString().padLeft(3, '0');
    final a = ayah.toString().padLeft(3, '0');
    return '$s$a.mp3';
  }

  /// Returns the per-Ayah audio URL for [qari] (defaults to active Qari).
  static String getAyahAudioUrl(
    int surah,
    int ayah, {
    QariReciter? qari,
  }) {
    final active = qari ?? QuranAudioService.instance.selectedQari;
    return '${active.baseUrl}/${formatAyahAudioFileName(surah, ayah)}';
  }

  /// Backward-compatible URL helper.
  static String getSurahAudioUrl(int surah) => getAyahAudioUrl(surah, 1);

  static final Map<String, String> _cachedAudioDirPaths = {};

  /// Resolves the local disk cache file for an Ayah & Qari.
  static Future<File> getLocalAyahFile(
    int surah,
    int ayah, {
    QariReciter? qari,
  }) async {
    final active = qari ?? QuranAudioService.instance.selectedQari;
    final folder = active.everyAyahFolder;
    var cachedPath = _cachedAudioDirPaths[folder];
    if (cachedPath == null) {
      final dir = await getApplicationSupportDirectory();
      final audioDir = Directory('${dir.path}/quran_audio/$folder');
      if (!audioDir.existsSync()) {
        audioDir.createSync(recursive: true);
      }
      cachedPath = audioDir.path;
      _cachedAudioDirPaths[folder] = cachedPath;
    }
    return File('$cachedPath/${formatAyahAudioFileName(surah, ayah)}');
  }

  /// Creates an AudioSource for an Ayah, utilizing local cached file if present,
  /// or progressive streaming URL.
  static Future<AudioSource> createAyahAudioSource(
    int surah,
    int ayah, {
    QariReciter? qari,
  }) async {
    final active = qari ?? QuranAudioService.instance.selectedQari;
    final url = getAyahAudioUrl(surah, ayah, qari: active);
    if (kIsWeb) {
      return AudioSource.uri(Uri.parse(url));
    }
    try {
      final file = await getLocalAyahFile(surah, ayah, qari: active);
      if (file.existsSync() && file.lengthSync() > 1024) {
        return AudioSource.file(file.path);
      }
      return AudioSource.uri(Uri.parse(url));
    } catch (_) {
      return AudioSource.uri(Uri.parse(url));
    }
  }

  static final Set<String> _inFlightDownloads = {};

  /// Fast first-time cache: checks local disk first (0ms), otherwise downloads
  /// the tiny ~20KB file to disk once for instant offline playback.
  static Future<String> ensureAyahDownloaded(
    int surah,
    int ayah, {
    QariReciter? qari,
  }) async {
    final active = qari ?? QuranAudioService.instance.selectedQari;
    final url = getAyahAudioUrl(surah, ayah, qari: active);
    if (kIsWeb) {
      return url;
    }
    try {
      final file = await getLocalAyahFile(surah, ayah, qari: active);
      if (file.existsSync() && file.lengthSync() > 1024) {
        return file.path;
      }

      await _downloadAndCacheAyah(surah, ayah, file, qari: active);
      if (file.existsSync() && file.lengthSync() > 1024) {
        return file.path;
      }
      return url;
    } catch (_) {
      return url;
    }
  }

  static Future<void> _downloadAndCacheAyah(
    int surah,
    int ayah,
    File file, {
    QariReciter? qari,
  }) async {
    if (kIsWeb) return;
    final active = qari ?? QuranAudioService.instance.selectedQari;
    final key = '${active.id}:$surah:$ayah';
    if (_inFlightDownloads.contains(key)) return;
    _inFlightDownloads.add(key);

    final client = http.Client();
    try {
      final url = getAyahAudioUrl(surah, ayah, qari: active);
      final res = await client.get(
        Uri.parse(url),
        headers: {
          if (!kIsWeb) 'User-Agent': 'Flutter/Natlu',
        },
      ).timeout(const Duration(seconds: 15));

      if (res.statusCode == 200 && res.bodyBytes.isNotEmpty) {
        final tmpFile = File('${file.path}.tmp');
        await tmpFile.writeAsBytes(res.bodyBytes, flush: true);
        if (tmpFile.existsSync() && tmpFile.lengthSync() > 1024) {
          if (file.existsSync()) {
            try {
              file.deleteSync();
            } catch (_) {}
          }
          await tmpFile.rename(file.path);
        }
      }
    } catch (_) {
      // Background cache failure is non-fatal; playback continues via HTTP stream
    } finally {
      _inFlightDownloads.remove(key);
      client.close();
    }
  }

  /// Cancels all active subscriptions.
  void cancelAllSubscriptions() {
    _positionSub?.cancel();
    _positionSub = null;
    _playerStateSub?.cancel();
    _playerStateSub = null;
    _sequenceSub?.cancel();
    _sequenceSub = null;
  }

  /// Explicitly configures and activates the native media audio session (STREAM_MUSIC)
  /// so recitation plays through high-fidelity media speakers at full volume.
  static Future<void> ensureMediaAudioSession() async {
    // NEVER hijack or reconfigure the AudioSession while the microphone is actively recording,
    // otherwise the hardware recording session gets interrupted and permanently silenced!
    if (AppState.instance.isRecording) return;
    if (!kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.android ||
            defaultTargetPlatform == TargetPlatform.iOS)) {
      try {
        final session = await AudioSession.instance;
        await session.configure(const AudioSessionConfiguration.music());
        await session.setActive(true);
      } catch (_) {}
    }
  }

  /// Exposes the underlying AudioPlayer.
  AudioPlayer get audioPlayer => _audioPlayer;

  /// Applies playback speed (`0.5x–2.0x`) to the underlying player.
  Future<void> setSpeed(double speed) async {
    try {
      await _player?.setSpeed(speed.clamp(0.5, 2.0));
    } catch (_) {}
  }

  /// Seeks to a position in active playback.
  Future<void> seek(Duration position) async {
    await _player?.seek(position);
  }

  AudioPlayer get _audioPlayer {
    if (_player == null) {
      final p = AudioPlayer(
        handleInterruptions: false,
        handleAudioSessionActivation: false,
      );
      _player = p;
      _ensureSubscriptions(p);
    } else {
      _ensureSubscriptions(_player!);
    }
    return _player!;
  }

  void _ensureSubscriptions(AudioPlayer p) {
    _positionSub ??= p
        .createPositionStream(
          minPeriod: const Duration(milliseconds: 20),
          maxPeriod: const Duration(milliseconds: 40),
        )
        .listen(_handlePosition);
    _sequenceSub ??= p.sequenceStateStream.listen((seqState) {
      if (_isSingleWordMode || _isPaused) return;
      _handleIndexChanged(seqState.currentIndex);
    });

    _playerStateSub ??= p.playerStateStream.listen((state) {
      final isBuffering = state.processingState == ProcessingState.buffering ||
          state.processingState == ProcessingState.loading;
      _setBuffering(isBuffering);

      if (!_isSingleWordMode) {
        QuranAudioHandler.instance.syncPlaybackState(
          player: p,
          isPlaying: state.playing,
          isBuffering: isBuffering,
        );
      }

      if (state.processingState == ProcessingState.completed) {
        _handleTrackComplete();
      } else if (state.processingState == ProcessingState.idle) {
        if (!_isAdvancingSurah && !_isPreparingNewTrack) {
          _resetStopped();
        }
      } else if (state.playing) {
        _setPlaying(true);
        // When audio officially begins playing, activate target word or word 0
        if (_isSingleWordMode) {
          if (_targetWordIndex != null) {
            _setWordIndex(_targetWordIndex);
          }
        } else if (_activeWordIndex == null) {
          _setWordIndex(0);
        }
      } else if (!state.playing && !isBuffering && !_isAdvancingSurah && !_isPreparingNewTrack) {
        if (_isSingleWordMode) {
          // If single-word playback paused or finished playing, reset cleanly so mic software-mute disengages!
          stop();
        } else {
          _setPlaying(false);
        }
      }
    });
  }

  /// Handles playlist index changes for seamless gapless transition between Ayahs.
  void _handleIndexChanged(int? index) {
    if (_isSingleWordMode || _isPaused) return;
    if (_playlistAyahs.isEmpty) return;
    if (index == null || index < 0 || index >= _playlistAyahs.length) return;

    final newAyah = _playlistAyahs[index];
    final surah = _playlistSurah ?? _currentSurah;
    if (surah == null) return;

    if (_currentAyah != newAyah || _currentSurah != surah) {
      _currentAyah = newAyah;
      _currentSurah = surah;
      _setVerse(surah, newAyah);
      _setWordIndex(0);
    }

    final maxAyahs = QuranMetadata.getAyahCount(surah);

    // Pre-cache next Ayah to disk in background
    if (newAyah < maxAyahs) {
      unawaited(ensureAyahDownloaded(surah, newAyah + 1));
    } else if (surah < 114) {
      // Near end of Surah: pre-load next Surah's first Ayah and timings!
      unawaited(ensureAyahDownloaded(surah + 1, 1));
      unawaited(QuranTimingService.instance.ensureSurahLoaded(surah + 1));
    }
  }

  /// Plays a single word or span of words in [ayah] of [surah] recited by Mahmoud Khalil Al-Husary.
  Future<void> playWord({
    required int surah,
    required int ayah,
    required int wordIndex,
    int? endWordIndex,
  }) async {
    final int session = ++_sessionId;

    try {
      _player?.stop();
    } catch (_) {}

    _isPreparingNewTrack = true;
    _isSingleWordMode = true;
    _isPaused = false;
    _currentSurah = surah;
    _currentAyah = ayah;
    _targetWordIndex = wordIndex;
    _isContinuous = false;
    _playlistSurah = surah;
    _playlistAyahs = [ayah];

    _setVerse(surah, ayah);
    _setWordIndex(wordIndex);
    _setBuffering(true);
    _setPlaying(false);

    try {
      // 1. Ensure timings are loaded from Quran.com / disk cache
      final surahTiming =
          await QuranTimingService.instance.ensureSurahLoaded(surah);
      if (session != _sessionId) {
        _isPreparingNewTrack = false;
        return;
      }

      final ayahTiming = surahTiming?.getAyah(ayah);
      WordTiming? targetWord;
      WordTiming? endWord;
      final int lastWordTarget = (endWordIndex != null && endWordIndex >= wordIndex)
          ? endWordIndex
          : wordIndex;

      if (ayahTiming != null && ayahTiming.words.isNotEmpty) {
        for (final w in ayahTiming.words) {
          if (w.wordIndex == wordIndex) {
            targetWord = w;
          }
          if (w.wordIndex == lastWordTarget) {
            endWord = w;
          }
        }
        if (targetWord == null &&
            wordIndex >= 0 &&
            wordIndex < ayahTiming.words.length) {
          targetWord = ayahTiming.words[wordIndex];
        }
        if (endWord == null &&
            lastWordTarget >= 0 &&
            lastWordTarget < ayahTiming.words.length) {
          endWord = ayahTiming.words[lastWordTarget];
        }
      }

      await ensureMediaAudioSession();
      final player = _audioPlayer;

      // Ensure local Husary file is on disk (word timings strictly match Al-Husary)
      await ensureAyahDownloaded(surah, ayah, qari: QariCatalog.husary);
      if (session != _sessionId) {
        _isPreparingNewTrack = false;
        return;
      }

      // 2. Fetch/resolve cached 64kbps Husary file AudioSource
      final source =
          await createAyahAudioSource(surah, ayah, qari: QariCatalog.husary);
      if (session != _sessionId) {
        _isPreparingNewTrack = false;
        return;
      }

      int startMs = 0;
      int endMs = 2000;
      if (targetWord != null) {
        startMs = targetWord.startMs;
        endMs = endWord?.endMs ?? targetWord.endMs;
      } else if (ayahTiming != null && ayahTiming.words.isNotEmpty) {
        final last = ayahTiming.words.last;
        startMs = last.startMs;
        endMs = last.endMs;
      } else {
        // Fallback: estimate bounded word slice
        startMs = (wordIndex * 600).clamp(0, 30000);
        final span = (lastWordTarget - wordIndex + 1).clamp(1, 10);
        endMs = startMs + (span * 750);
      }

      // In ClippingAudioSource, player position starts at 0ms and ends at clipDurationMs!
      final int clipDurationMs = (endMs - startMs).clamp(200, 180000);
      _targetWordEndMs = clipDurationMs;

      if (session != _sessionId) {
        _isPreparingNewTrack = false;
        return;
      }

      AudioSource wordSource = source;
      if (source is UriAudioSource) {
        wordSource = ClippingAudioSource(
          child: source,
          start: Duration(milliseconds: startMs),
          end: Duration(milliseconds: endMs),
        );
      }

      await player.setAudioSources([wordSource]);
      if (session != _sessionId) {
        _isPreparingNewTrack = false;
        return;
      }

      _isPreparingNewTrack = false;
      _setBuffering(false);
      _setPlaying(true);
      _setWordIndex(wordIndex);

      // Safety timeout: guarantees playback stops even if ExoPlayer drops EOF or completed event
      _singleWordSafetyTimer?.cancel();
      _singleWordSafetyTimer =
          Timer(Duration(milliseconds: clipDurationMs + 300), () {
        if (_isSingleWordMode) {
          unawaited(stop());
        }
      });

      // Single-word playback uses normal 1.0x speed so pronunciation stays clear
      await player.setSpeed(1.0);
      await player.play();
    } on PlatformException catch (e, stack) {
      _isPreparingNewTrack = false;
      if (session == _sessionId) {
        log('PlatformException in playWord: ${e.message}',
            name: 'VerseAudioPlayer', error: e, stackTrace: stack);
        _resetStopped(triggerError: true);
      }
    } catch (e, stack) {
      _isPreparingNewTrack = false;
      if (session == _sessionId) {
        log('Error playing word $surah:$ayah:$wordIndex: $e',
            name: 'VerseAudioPlayer', error: e, stackTrace: stack);
        _resetStopped(triggerError: true);
      }
    }
  }

  /// Plays [ayah] in [surah] recited by  Mahmoud Khalil Al-Husary (64kbps) with
  /// gapless 0ms playlist queuing matching `quran_library`.
  Future<void> play({
    required int surah,
    required int ayah,
    required bool continuous,
  }) async {
    final int session = ++_sessionId;

    _isPreparingNewTrack = true;
    _playlistAyahs = [];

    // Synchronously stop any active audio immediately so no old playback or
    // position callbacks leak through while loading the new verse.
    try {
      _player?.stop();
    } catch (_) {}

    // Fast-path resume if this exact Ayah was paused (and not single-word mode)
    if (!_isSingleWordMode &&
        _player != null &&
        _currentSurah == surah &&
        _currentAyah == ayah &&
        _player!.processingState == ProcessingState.ready &&
        !_player!.playing) {
      _isContinuous = continuous;
      _isPreparingNewTrack = false;
      await resume();
      return;
    }

    _isSingleWordMode = false;
    _targetWordIndex = null;
    _targetWordEndMs = null;
    _isPaused = false;
    _currentSurah = surah;
    _currentAyah = ayah;
    _isContinuous = continuous;
    _playlistSurah = surah;

    _setVerse(surah, ayah);
    _setWordIndex(0);
    _setBuffering(true);
    _setPlaying(false);

    // Pre-warm Surah timing in background
    unawaited(QuranTimingService.instance.ensureSurahLoaded(surah));
    unawaited(QuranAudioHandler.ensureInitialized());

    try {
      await ensureMediaAudioSession();
      final player = _audioPlayer;
      final int maxAyahs = QuranMetadata.getAyahCount(surah);

      // Ensure current Ayah audio is cached
      final activeQari = QuranAudioService.instance.selectedQari;
      final loopCfg = QuranAudioService.instance.loopConfig;
      final bool useLoopRange = loopCfg.enabled && loopCfg.surah == surah;
      await ensureAyahDownloaded(surah, ayah, qari: activeQari);
      if (session != _sessionId) {
        _isPreparingNewTrack = false;
        return;
      }

      // In A-B loop mode on this Surah, queue [startAyah..endAyah].
      // In continuous mode, build playlist starting directly at [ayah] through the rest of the Surah.
      if (useLoopRange) {
        final int clampedStart = loopCfg.startAyah.clamp(1, maxAyahs);
        final int clampedEnd = loopCfg.endAyah.clamp(clampedStart, maxAyahs);
        final int startAt =
            (ayah >= clampedStart && ayah <= clampedEnd) ? ayah : clampedStart;
        _playlistAyahs = [for (int a = startAt; a <= clampedEnd; a++) a];
      } else {
        _playlistAyahs = continuous
            ? [for (int a = ayah; a <= maxAyahs; a++) a]
            : [ayah];
      }
      _playlistSurah = surah;

      final sources = await Future.wait(
        _playlistAyahs
            .map((a) => createAyahAudioSource(surah, a, qari: activeQari)),
      );
      if (session != _sessionId) {
        _isPreparingNewTrack = false;
        return;
      }

      try {
        await player.stop();
      } catch (_) {}
      if (session != _sessionId) {
        _isPreparingNewTrack = false;
        return;
      }

      await player.setAudioSources(
        sources,
        initialIndex: 0,
        initialPosition: Duration.zero,
      );
      await player.setShuffleModeEnabled(false);
      await player.setLoopMode(LoopMode.off);
      await player.setSpeed(QuranAudioService.instance.playbackSpeed);

      if (session != _sessionId) {
        _isPreparingNewTrack = false;
        return;
      }

      _isPreparingNewTrack = false;
      _setBuffering(false);
      _setPlaying(true);
      _setWordIndex(0); // Highlight first word as sound starts

      // Pre-cache current and next Ayah in background
      unawaited(ensureAyahDownloaded(surah, ayah));
      if (ayah < maxAyahs) {
        unawaited(ensureAyahDownloaded(surah, ayah + 1));
      }

      // Single-word playback uses normal 1.0x speed so pronunciation stays clear
      await player.setSpeed(1.0);
      await player.play();
    } catch (e, stack) {
      _isPreparingNewTrack = false;
      if (session == _sessionId) {
        log('Error playing $surah:$ayah: $e',
            name: 'VerseAudioPlayer', error: e, stackTrace: stack);
        _resetStopped(triggerError: true);
      }
    }
  }

  /// Real-time position listener for word-by-word tracking.
  void _handlePosition(Duration pos) {
    if (_isPaused || !isPlaying || !(_player?.playing ?? false)) return;
    if (_player?.processingState != ProcessingState.ready) return;

    // Single-word mode: stop cleanly when target word end timestamp is reached
    if (_isSingleWordMode) {
      final int posMs = pos.inMilliseconds;
      if (_targetWordEndMs != null && posMs >= _targetWordEndMs!) {
        stop();
      }
      return;
    }

    if (_playlistAyahs.isEmpty) return;

    final int? playerIndex = _player?.currentIndex;
    if (playerIndex == null ||
        playerIndex < 0 ||
        playerIndex >= _playlistAyahs.length) {
      return;
    }

    final int playingAyah = _playlistAyahs[playerIndex];
    final int? playingSurah = _playlistSurah ?? _currentSurah;
    if (playingSurah == null) return;

    // Synchronize current Ayah state with the exact track playing in hardware
    if (_currentAyah != playingAyah || _currentSurah != playingSurah) {
      _currentAyah = playingAyah;
      _currentSurah = playingSurah;
      _setVerse(playingSurah, playingAyah);
    }

    final int posMs = pos.inMilliseconds;
    final bool hasExactWordTiming =
        QuranAudioService.instance.selectedQari.supportsWordTiming;

    // Single-ayah mode (e.g. record mode):
    // Stop cleanly when the last word ends (Husary) or track approaches EOF.
    if (!_isContinuous) {
      if (hasExactWordTiming) {
        final ayahTiming = QuranTimingService.instance
            .getCachedAyahTiming(playingSurah, playingAyah);
        if (ayahTiming != null && ayahTiming.words.isNotEmpty) {
          final lastWordEndMs = ayahTiming.words.last.endMs;
          if (posMs >= lastWordEndMs + 80) {
            stop();
            return;
          }
        }
      } else {
        final int? durationMs = _player?.duration?.inMilliseconds;
        if (durationMs != null && durationMs > 0 && posMs >= durationMs - 80) {
          stop();
          return;
        }
      }
    } else {
      // Continuous / A-B loop mode at final queued Ayah:
      final int terminalAyah = _playlistAyahs.last;
      if (playingAyah >= terminalAyah &&
          !_isAdvancingSurah &&
          !_isHandlingComplete) {
        final ayahTiming = hasExactWordTiming
            ? QuranTimingService.instance
                .getCachedAyahTiming(playingSurah, playingAyah)
            : null;
        final int? lastWordEndMs =
            (ayahTiming != null && ayahTiming.words.isNotEmpty)
                ? ayahTiming.words.last.endMs
                : null;
        final int? durationMs = _player?.duration?.inMilliseconds;
        final bool finishedByTiming =
            lastWordEndMs != null && posMs >= lastWordEndMs + 80;
        final bool finishedByDuration =
            durationMs != null && durationMs > 0 && posMs >= durationMs - 120;
        if (finishedByTiming || finishedByDuration) {
          _handleTrackComplete();
          return;
        }
      }
    }

    // Continuous recitation mode: lookup active word index (exact timing for Husary,
    // proportional track duration estimate for other Qaris).
    int? activeIdx = hasExactWordTiming
        ? QuranTimingService.instance.getActiveWordIndexAtMs(
            surah: playingSurah,
            ayah: playingAyah,
            positionMs: posMs,
          )
        : null;

    // Fallback if timing data is still downloading or offline:
    // Estimate word index proportionally from track duration or safe average
    if (activeIdx == null) {
      if (QuranTimingService.instance.getSurahTiming(playingSurah) == null) {
        unawaited(QuranTimingService.instance.ensureSurahLoaded(playingSurah));
      }
      final duration = _player?.duration;
      final ayahTiming = QuranTimingService.instance
          .getCachedAyahTiming(playingSurah, playingAyah);
      final int wordCount = (ayahTiming != null && ayahTiming.words.isNotEmpty)
          ? ayahTiming.words.length
          : 8;
      final int totalMs = (duration != null && duration.inMilliseconds > 0)
          ? duration.inMilliseconds
          : (wordCount * 600);
      if (totalMs > 0 && wordCount > 0) {
        activeIdx =
            ((posMs / totalMs) * wordCount).floor().clamp(0, wordCount - 1);
      }
    }

    if (activeIdx != null && _activeWordIndex != activeIdx) {
      _setWordIndex(activeIdx);
    }
  }

  void _handleTrackComplete() {
    final now = DateTime.now().millisecondsSinceEpoch / 1000.0;
    if (_isHandlingComplete ||
        (now - _lastCompleteTime) < 0.2 ||
        _isAdvancingSurah) return;
    _isHandlingComplete = true;
    _lastCompleteTime = now;

    try {
      if (_isSingleWordMode || !_isContinuous) {
        stop();
        return;
      }

      final surah = _currentSurah;
      final ayah = _currentAyah;
      if (surah == null || ayah == null) {
        stop();
        return;
      }

      // Check active A–B loop range before moving to next Surah
      final loopCfg = QuranAudioService.instance.loopConfig;
      if (loopCfg.enabled && loopCfg.surah == surah) {
        final nextDone = loopCfg.completedRepeats + 1;
        if (loopCfg.repeatTotal == 0 || nextDone < loopCfg.repeatTotal) {
          QuranAudioService.instance.setLoopConfig(
            loopCfg.copyWith(completedRepeats: nextDone),
          );
          _isAdvancingSurah = true;
          unawaited(() async {
            try {
              await play(
                surah: loopCfg.surah,
                ayah: loopCfg.startAyah,
                continuous: true,
              );
            } finally {
              _isAdvancingSurah = false;
              _isHandlingComplete = false;
            }
          }());
          return;
        } else {
          QuranAudioService.instance.clearLoop();
          stop();
          return;
        }
      }

      if (QuranAudioService.instance.stopAfterSurah) {
        QuranAudioService.instance.setStopAfterCurrentSurah(false);
        stop();
        return;
      }

      final maxAyahs = QuranMetadata.getAyahCount(surah);

      // Verify that the Surah has TRULY reached its final Ayah before advancing.
      // This strictly prevents premature jumping between Surahs.
      final next = QuranMetadata.getNextAyah(surah, ayah);
      if (ayah >= maxAyahs && next != null) {
        // Entire Surah finished in playlist; roll seamlessly to next Surah Ayah 1
        _isAdvancingSurah = true;
        unawaited(() async {
          try {
            await play(
              surah: next.$1,
              ayah: next.$2,
              continuous: true,
            );
          } finally {
            _isAdvancingSurah = false;
            _isHandlingComplete = false;
          }
        }());
        return;
      }

      stop();
    } finally {
      if (!_isAdvancingSurah) {
        _isHandlingComplete = false;
      }
    }
  }

  /// Pauses playback and clears active word highlight while retaining resume state.
  Future<void> pause() async {
    try {
      _isPaused = true;
      _pausedSurah = _currentSurah;
      _pausedAyah = _currentAyah;
      _pausedWordIndex = _activeWordIndex;
      await _player?.pause();
    } catch (e) {
      log('Error pausing: $e', name: 'VerseAudioPlayer');
    }
    _setPlaying(false);
    _setBuffering(false);
    if (_player != null && !_isSingleWordMode) {
      QuranAudioHandler.instance.syncPlaybackState(
        player: _player!,
        isPlaying: false,
        isBuffering: false,
      );
    }
  }

  /// Resumes playback from the exact paused position.
  Future<void> resume() async {
    try {
      await ensureMediaAudioSession();
      _isPaused = false;
      _setBuffering(false);
      _setPlaying(true);
      if (_pausedWordIndex != null) {
        _setWordIndex(_pausedWordIndex);
      }
      if (_player != null && !_isSingleWordMode) {
        QuranAudioHandler.instance.syncPlaybackState(
          player: _player!,
          isPlaying: true,
          isBuffering: false,
        );
      }
      await _audioPlayer.setSpeed(QuranAudioService.instance.playbackSpeed);
      await _audioPlayer.play();
    } catch (e, stack) {
      log('Error resuming: $e',
          name: 'VerseAudioPlayer', error: e, stackTrace: stack);
      _resetStopped(triggerError: true);
    }
  }

  /// Stops playback and clears all active audio states.
  Future<void> stop() async {
    _singleWordSafetyTimer?.cancel();
    _singleWordSafetyTimer = null;
    final bool wasPlaying = _isPlaying;
    _isPlaying = false;
    _isBuffering = false;
    if (wasPlaying) {
      onPlayingChanged?.call(false);
    }
    _isSingleWordMode = false;
    _notifyProgress();
    try {
      await _player?.stop();
    } catch (e) {
      log('Error stopping: $e', name: 'VerseAudioPlayer');
    }
    _resetStopped();
  }

  void _resetStopped({bool triggerError = false}) {
    _singleWordSafetyTimer?.cancel();
    _singleWordSafetyTimer = null;
    final bool wasPlaying = _isPlaying;
    _isPlaying = false;
    _isPaused = false;
    _targetWordIndex = null;
    _targetWordEndMs = null;
    _pausedSurah = null;
    _pausedAyah = null;
    _pausedWordIndex = null;
    _currentSurah = null;
    _currentAyah = null;
    _playlistAyahs = [];
    _playlistSurah = null;

    _activeWordIndex = null;
    _activeAyah = null;
    _activeSurah = null;
    _isBuffering = false;
    if (wasPlaying) {
      onPlayingChanged?.call(false);
    }
    _isSingleWordMode = false;
    _notifyProgress();
    QuranAudioHandler.instance.resetState();

    if (triggerError) {
      AppState.instance
          .triggerAudioError(QuranTimingService.instance.lastFailureReason);
    }
  }

  /// Skips to the next Ayah in the Surah or subsequent Surah.
  Future<void> skipToNextAyah() async {
    final player = _player;
    if (player == null) return;
    if (player.hasNext) {
      await player.seekToNext();
    } else {
      final s = _currentSurah;
      final a = _currentAyah;
      if (s != null && a != null) {
        final next = QuranMetadata.getNextAyah(s, a);
        if (next != null) {
          await play(surah: next.$1, ayah: next.$2, continuous: true);
        }
      }
    }
  }

  /// Skips to the previous Ayah in the Surah or prior Surah.
  Future<void> skipToPreviousAyah() async {
    final player = _player;
    if (player == null) return;
    if (player.hasPrevious) {
      await player.seekToPrevious();
    } else {
      final s = _currentSurah;
      final a = _currentAyah;
      if (s != null && a != null) {
        if (a > 1) {
          await play(surah: s, ayah: a - 1, continuous: true);
        } else if (s > 1) {
          final prevSurah = s - 1;
          final prevMax = QuranMetadata.getAyahCount(prevSurah);
          await play(surah: prevSurah, ayah: prevMax, continuous: true);
        }
      }
    }
  }

  Future<void> dispose() async {
    await stop();
    cancelAllSubscriptions();
    try {
      await _player?.dispose();
    } catch (_) {}
    _player = null;
  }
}
