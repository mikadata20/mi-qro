import 'dart:async';
import 'dart:typed_data';
import 'package:flutter/foundation.dart';
import 'package:record/record.dart';
import 'package:recite_quran/recite_quran.dart' as rq;
import '../maglis/maglis_controller.dart';
import '../maglis/maglis_core.dart';
import 'app_state.dart';
import 'tv_voice_remote_service.dart';

/// AppAudioProcessor
///
/// Delivers 16kHz Float32 PCM chunks to the Sherpa ASR engine aligned to
/// Zipformer's exact 480ms (7,680-sample / 6-frame) ONNX decode stride.
/// - In Solo Recording Mode (non-TV): Directly delegates to [rq.AudioProcessor] from the
///   recite_quran package with zero modifications, raw unadulterated audio, and no telephony profiles.
/// - In Smart TV Remote Mode: Routes through BLE/BT SCO/USB TV Remote input devices using
///   [AndroidAudioSource.voiceRecognition] with live RMS signal monitoring & silence auto-failover.
/// - In Maglis Mode: Harmonizes with active WebRTC room using [AndroidAudioSource.mic] and
///   [AudioManagerMode.modeInCommunication] without hardware AEC to prevent buffer starvation.
class AppAudioProcessor {
  static const int recordSampleRate = 16000;
  static const int numChannels = 1;
  static const int bytesPerSample = 2; // 16-bit PCM
  static const int chunkMs = 480;
  static const int recordChunkBytes =
      (recordSampleRate * numChannels * bytesPerSample * chunkMs) ~/ 1000;

  static int _activeMicSessions = 0;

  /// True while ANY [AppAudioProcessor] instance (Mushaf, Mi-Hafiz, Sajadah, etc.)
  /// is actively capturing microphone audio. Used by [VerseAudioPlayer] to avoid
  /// reconfiguring Android AudioSession into playback-only mode mid-recording.
  static bool get isAnyMicActive => _activeMicSessions > 0;

  final rq.AudioProcessor _soloAudio = rq.AudioProcessor();

  // Direct recorder state (used in Maglis Mode & Smart TV Remote Mode)
  AudioRecorder? _directRecorder;
  StreamSubscription<Uint8List>? _directSubscription;
  Uint8List _pcmBuffer = Uint8List(0);
  bool _isDirectRecording = false;
  bool _hasClaimedMicSession = false;
  Future<void>? _activeOp;

  void _claimMicSession() {
    if (_hasClaimedMicSession) return;
    _hasClaimedMicSession = true;
    _activeMicSessions++;
  }

  void _releaseMicSession() {
    if (!_hasClaimedMicSession) return;
    _hasClaimedMicSession = false;
    if (_activeMicSessions > 0) {
      _activeMicSessions--;
    }
  }

  Future<bool> hasPermission() async {
    return _soloAudio.hasPermission();
  }

  Future<void> start({
    required void Function(Float32List chunk, bool isFinal) onChunk,
    VoidCallback? onTvSilenceFailover,
    bool resetTvFailoverCursor = true,
  }) async {
    while (_activeOp != null) {
      await _activeOp;
    }
    final completer = Completer<void>();
    _activeOp = completer.future;

    try {
      await _stopInternal();

      final bool inMaglis = MaglisController.instance.inSession;
      final bool isTvVoiceEnabled = AppState.instance.isTvLayoutActive ||
          (AppState.instance.tvPreferredMicId != null &&
              AppState.instance.tvPreferredMicId!.isNotEmpty);

      if (!inMaglis && !isTvVoiceEnabled) {
        // Pure recite_quran package audio processor in Phone/Tablet/Desktop Solo Mode
        await _soloAudio.start(onChunk: onChunk);
        _claimMicSession();
        return;
      }

      if (!inMaglis && isTvVoiceEnabled) {
        await TvVoiceRemoteService.instance.stopMicSignalTest();
        final selectedDevice =
            await TvVoiceRemoteService.instance.prepareAudioCapture(
          onSilenceFailover: onTvSilenceFailover,
          resetFailoverCursor: resetTvFailoverCursor,
        );

        final AndroidAudioSource preferredSrc =
            AppState.instance.tvPreferVoiceRecognitionSource
                ? AndroidAudioSource.voiceRecognition
                : AndroidAudioSource.mic;
        final AndroidAudioSource altSrc =
            preferredSrc == AndroidAudioSource.voiceRecognition
                ? AndroidAudioSource.mic
                : AndroidAudioSource.voiceRecognition;

        final tvConfigs = <RecordConfig>[
          RecordConfig(
            encoder: AudioEncoder.pcm16bits,
            sampleRate: recordSampleRate,
            numChannels: numChannels,
            device: selectedDevice,
            autoGain: false,
            echoCancel: false,
            noiseSuppress: false,
            audioInterruption: AudioInterruptionMode.pause,
            audioRouteChange: AudioRouteChangeMode.follow,
            androidConfig: AndroidRecordConfig(
              audioSource: preferredSrc,
              audioManagerMode: AudioManagerMode.modeNormal,
              manageBluetooth: true,
            ),
            iosConfig: const IosRecordConfig(
              categoryOptions: [
                IosAudioCategoryOption.defaultToSpeaker,
                IosAudioCategoryOption.allowBluetooth,
                IosAudioCategoryOption.allowBluetoothA2DP,
              ],
            ),
          ),
          RecordConfig(
            encoder: AudioEncoder.pcm16bits,
            sampleRate: recordSampleRate,
            numChannels: numChannels,
            autoGain: false,
            echoCancel: false,
            noiseSuppress: false,
            audioRouteChange: AudioRouteChangeMode.follow,
            androidConfig: AndroidRecordConfig(
              audioSource: altSrc,
              audioManagerMode: AudioManagerMode.modeNormal,
              manageBluetooth: true,
            ),
          ),
        ];

        final bool started = await _startWithFallbackConfigs(
          configs: tvConfigs,
          onChunk: onChunk,
          monitorTvSignal: true,
        );
        if (!started) {
          await _soloAudio.start(
            onChunk: (chunk, isFinal) {
              TvVoiceRemoteService.instance.ingestPcmChunk(chunk);
              onChunk(chunk, isFinal);
            },
          );
        }
        _claimMicSession();
        return;
      }

      // Harmonized WebRTC config in Maglis mode:
      final maglisConfigs = <RecordConfig>[
        const RecordConfig(
          encoder: AudioEncoder.pcm16bits,
          sampleRate: recordSampleRate,
          numChannels: numChannels,
          autoGain: false,
          echoCancel: false,
          noiseSuppress: false,
          audioInterruption: AudioInterruptionMode.none,
          androidConfig: AndroidRecordConfig(
            audioSource: AndroidAudioSource.mic,
            audioManagerMode: AudioManagerMode.modeInCommunication,
            manageBluetooth: false,
          ),
          iosConfig: IosRecordConfig(
            categoryOptions: [
              IosAudioCategoryOption.defaultToSpeaker,
              IosAudioCategoryOption.allowBluetooth,
              IosAudioCategoryOption.allowBluetoothA2DP,
              IosAudioCategoryOption.allowAirPlay,
            ],
          ),
        ),
        // Fallback for strict Android OEM HALs & TV remotes when WebRTC owns communication mode
        const RecordConfig(
          encoder: AudioEncoder.pcm16bits,
          sampleRate: recordSampleRate,
          numChannels: numChannels,
          autoGain: false,
          echoCancel: false,
          noiseSuppress: false,
          audioInterruption: AudioInterruptionMode.none,
          androidConfig: AndroidRecordConfig(
            audioSource: AndroidAudioSource.voiceRecognition,
            audioManagerMode: AudioManagerMode.modeNormal,
            manageBluetooth: false,
          ),
        ),
      ];

      final bool started = await _startWithFallbackConfigs(
        configs: maglisConfigs,
        onChunk: onChunk,
        monitorTvSignal: isTvVoiceEnabled,
      );
      if (!started) {
        throw StateError('Unable to start Maglis audio capture stream');
      }
      _claimMicSession();
    } finally {
      completer.complete();
      _activeOp = null;
    }
  }

  Future<bool> _startWithFallbackConfigs({
    required List<RecordConfig> configs,
    required void Function(Float32List chunk, bool isFinal) onChunk,
    required bool monitorTvSignal,
  }) async {
    Stream<Uint8List>? stream;
    for (int i = 0; i < configs.length; i++) {
      _directRecorder = AudioRecorder();
      try {
        stream = await _directRecorder!.startStream(configs[i]);
        break;
      } catch (_) {
        try {
          await _directRecorder?.dispose();
        } catch (_) {}
        _directRecorder = null;
        if (i == configs.length - 1) return false;
      }
    }

    if (stream == null) return false;
    _isDirectRecording = true;

    _directSubscription = stream.listen(
      (Uint8List rawData) {
        if (!_isDirectRecording || rawData.isEmpty) return;

        if (rawData.offsetInBytes % 2 != 0) {
          rawData = Uint8List.fromList(rawData);
        }

        Uint8List allBytes;
        if (_pcmBuffer.isEmpty) {
          allBytes = rawData;
        } else {
          allBytes = Uint8List(_pcmBuffer.length + rawData.length);
          allBytes.setAll(0, _pcmBuffer);
          allBytes.setAll(_pcmBuffer.length, rawData);
        }

        int offset = 0;
        while (allBytes.length - offset >= recordChunkBytes) {
          final byteView = Uint8List.view(
            allBytes.buffer,
            allBytes.offsetInBytes + offset,
            recordChunkBytes,
          );
          offset += recordChunkBytes;

          final int16samples = Int16List.view(
            byteView.buffer,
            byteView.offsetInBytes,
            recordChunkBytes ~/ bytesPerSample,
          );

          final float32Samples = Float32List(int16samples.length);
          for (int i = 0; i < int16samples.length; i++) {
            float32Samples[i] = int16samples[i] / 32768.0;
          }

          if (monitorTvSignal) {
            TvVoiceRemoteService.instance.ingestPcmChunk(float32Samples);
          }
          onChunk(float32Samples, false);
        }

        if (offset < allBytes.length) {
          _pcmBuffer = Uint8List.fromList(
            Uint8List.view(allBytes.buffer, allBytes.offsetInBytes + offset),
          );
        } else {
          _pcmBuffer = Uint8List(0);
        }
      },
      onError: (_) {
        _isDirectRecording = false;
        _releaseMicSession();
      },
      onDone: () {
        _isDirectRecording = false;
        _releaseMicSession();
      },
      cancelOnError: true,
    );
    return true;
  }

  void clearBuffer() {
    _soloAudio.clearBuffer();
    _pcmBuffer = Uint8List(0);
  }

  Future<void> stop() async {
    while (_activeOp != null) {
      await _activeOp;
    }
    final completer = Completer<void>();
    _activeOp = completer.future;

    try {
      await _stopInternal();
    } finally {
      completer.complete();
      _activeOp = null;
    }
  }

  Future<void> _stopInternal() async {
    _releaseMicSession();
    // 1. Stop solo audio processor
    try {
      await _soloAudio.stop();
    } catch (_) {}

    // 2. Stop direct recorder if active (Maglis or Smart TV Remote)
    await _directSubscription?.cancel();
    _directSubscription = null;

    if (_isDirectRecording) {
      _isDirectRecording = false;
      try {
        await _directRecorder?.stop();
      } catch (_) {}
    } else {
      try {
        if (_directRecorder != null &&
            await _directRecorder!.isRecording()) {
          await _directRecorder!.stop();
        }
      } catch (_) {}
    }

    try {
      await _directRecorder?.dispose();
    } catch (_) {}
    _directRecorder = null;
    _pcmBuffer = Uint8List(0);

    unawaited(TvVoiceRemoteService.instance.releaseAudioCapture(
      inMaglis: MaglisController.instance.inSession,
    ));

    // If still in active Maglis session (and not tearing down), preserve WebRTC call speakerphone
    if (MaglisController.instance.inSession &&
        !MaglisController.instance.isLeaving) {
      MaglisPlatform.setSpeaker(true);
      unawaited(MaglisPlatform.startBackgroundCallService());
    }
  }

  Future<void> dispose() async {
    await stop();
  }
}
