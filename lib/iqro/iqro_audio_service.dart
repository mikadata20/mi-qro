import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:just_audio/just_audio.dart';
import '../audio/quran_audio_service.dart';
import '../audio/quran_timing_service.dart';
import 'iqro_repository.dart';
import 'iqro_tajweed_service.dart';
import 'iqro_tts_stub.dart'
    if (dart.library.js_interop) 'iqro_tts_web.dart';

/// Tap-to-speak authentic Arabic audio service for Iqro' cells & Lab Makhraj.
///
/// - Quranic verses (Iqro' 4–6): authentic Qari Sheikh Mahmoud Khalil Al-Husary.
/// - Hijaiyah letters & harakat/tanwin drills: bundled offline native Gulf Arabic
///   MP3 recordings (`assets/iqro/audio/*.mp3`) and Saudi Arabic letter-name
///   recordings (`assets/tajweed/makhraj/*.mp3`).
/// - Connected Sukun/Tasydid/Alif-Lam phrases (non-Quran): strict `ar-SA` Arabic
///   TTS when available, falling back to bundled offline Arabic MP3s (never `id-ID`).
class IqroAudioService {
  IqroAudioService._() {
    _ttsChannel.setMethodCallHandler(_handleTtsMethodCall);
  }

  static final IqroAudioService instance = IqroAudioService._();

  static const MethodChannel _ttsChannel =
      MethodChannel('com.ngabar.app/iqro_tts');
  static const double _ttsSpeechRate = 0.8;

  AudioPlayer? _player;
  int _playGeneration = 0;
  Completer<void>? _activeTtsCompleter;
  String? _activeUtteranceId;

  /// Notifies listeners (e.g., Android mic lifecycle & play button) while
  /// Iqro cell audio is actively playing.
  final ValueNotifier<bool> isPlayingNotifier = ValueNotifier<bool>(false);
  bool get isPlaying => isPlayingNotifier.value;

  /// Playback tempo multiplier: 1.0 (normal) or 0.75 (slow for beginners).
  final ValueNotifier<double> tempoNotifier = ValueNotifier<double>(1.0);
  double get tempo => tempoNotifier.value;

  /// Auto-play "Dengar & Ikuti" state for sequential page playback.
  final ValueNotifier<bool> isAutoPlayingNotifier = ValueNotifier<bool>(false);
  final ValueNotifier<int?> autoPlayOrderIdNotifier = ValueNotifier<int?>(null);
  int _autoPlaySeq = 0;

  void toggleTempo() {
    tempoNotifier.value = tempoNotifier.value == 1.0 ? 0.75 : 1.0;
  }

  Future<void> stopAutoPlay() async {
    _autoPlaySeq++;
    isAutoPlayingNotifier.value = false;
    autoPlayOrderIdNotifier.value = null;
    await stop();
  }

  Future<void> startAutoPlayPage(
    List<IqroCellData> cells, {
    int startIndex = 0,
    int? jilid,
    void Function(int flatIndex)? onCellActive,
  }) async {
    if (cells.isEmpty) return;
    final int seq = ++_autoPlaySeq;
    isAutoPlayingNotifier.value = true;

    final int begin = startIndex.clamp(0, cells.length - 1);
    for (int i = begin; i < cells.length; i++) {
      if (seq != _autoPlaySeq) break;
      final cell = cells[i];
      autoPlayOrderIdNotifier.value = cell.orderId;
      onCellActive?.call(i);
      // Di Iqro 1 - 3 tidak ada potongan ayat Al-Qur'an (murni latihan huruf/kata hijaiyah)
      final bool isActualQuran = (jilid ?? 1) >= 4 && cell.inQuran;
      await speakArabic(
        cell.arabic,
        latinText: cell.latin,
        inQuran: isActualQuran,
      );
      if (seq != _autoPlaySeq) break;
      if (i + 1 < cells.length) {
        await Future<void>.delayed(
          Duration(milliseconds: tempoNotifier.value < 1.0 ? 480 : 300),
        );
      }
    }

    if (seq == _autoPlaySeq) {
      isAutoPlayingNotifier.value = false;
      autoPlayOrderIdNotifier.value = null;
    }
  }

  static const Set<int> _supportedLetters = {
    0x0627, 0x0628, 0x062A, 0x062B, 0x062C, 0x062D, 0x062E, 0x062F,
    0x0630, 0x0631, 0x0632, 0x0633, 0x0634, 0x0635, 0x0636, 0x0637,
    0x0638, 0x0639, 0x063A, 0x0641, 0x0642, 0x0643, 0x0644, 0x0645,
    0x0646, 0x0647, 0x0648, 0x064A,
  };

  Future<void> _handleTtsMethodCall(MethodCall call) async {
    if (call.method == 'onTtsFinished') {
      final args = call.arguments as Map<dynamic, dynamic>?;
      final finishedId = args?['utteranceId'] as String?;
      if (finishedId == null ||
          finishedId.isEmpty ||
          finishedId == _activeUtteranceId) {
        _completeActiveTts();
      }
    }
  }

  void _completeActiveTts() {
    _activeUtteranceId = null;
    final c = _activeTtsCompleter;
    _activeTtsCompleter = null;
    if (c != null && !c.isCompleted) {
      c.complete();
    }
  }

  AudioPlayer _ensurePlayer() {
    return _player ??= AudioPlayer();
  }

  /// Stops any currently playing Iqro cell audio.
  Future<void> stop() async {
    _playGeneration++;
    _completeActiveTts();
    isPlayingNotifier.value = false;
    if (kIsWeb) {
      stopWebLatinTts();
    } else if (defaultTargetPlatform == TargetPlatform.android) {
      try {
        await _ttsChannel.invokeMethod('stop');
      } catch (_) {}
    }
    try {
      await _player?.stop();
    } catch (_) {}
  }

  /// Plays an authentic bundled Arabic Makhraj MP3 asset (e.g. `assets/tajweed/makhraj/mim.mp3`
  /// pronouncing "Mīm" / "Kāf" in native Saudi Arabic — never Indonesian syllables).
  /// Falls back to native `ar-SA` Arabic TTS only if the asset fails to load.
  Future<void> playMakhrajAsset(
    String assetPath, {
    String? fallbackArabic,
  }) async {
    final int gen = ++_playGeneration;
    _completeActiveTts();
    HapticFeedback.selectionClick();

    if (kIsWeb) {
      stopWebLatinTts();
    } else if (defaultTargetPlatform == TargetPlatform.android) {
      try {
        await _ttsChannel.invokeMethod('stop');
      } catch (_) {}
    }
    try {
      await QuranAudioService.instance.stop();
    } catch (_) {}
    try {
      await _player?.stop();
    } catch (_) {}

    if (gen != _playGeneration) return;

    isPlayingNotifier.value = true;
    final player = _ensurePlayer();
    try {
      await player.setAudioSource(AudioSource.asset(assetPath));
      await player.setSpeed(1.0);
      if (gen != _playGeneration) return;
      await player.play();
      return;
    } catch (e) {
      debugPrint('[IqroAudioService] Makhraj asset playback error ($assetPath): $e');
    } finally {
      if (gen == _playGeneration) {
        isPlayingNotifier.value = false;
      }
    }

    if (gen != _playGeneration) return;
    final cleanArabic = _normalizeArabicForTts(fallbackArabic ?? '');
    if (cleanArabic.isNotEmpty) {
      await _trySpeakArabicTts(cleanArabic, gen);
    }
  }

  /// Speaks an Iqro' cell using authentic Arabic audio:
  /// 1. If [inQuran] is true and matches a Quranic snippet, plays real Qari
  ///    (Sheikh Mahmoud Khalil Al-Husary) via EveryAyah + timing clips.
  /// 2. For connected phrases containing Sukun, Tasydid, or Alif-Lam (`ال`),
  ///    tries strict native Arabic (`ar-SA`) TTS first so connected articulation
  ///    is preserved, falling back to bundled offline Gulf Arabic MP3s.
  /// 3. For standard Hijaiyah letters & harakat/tanwin drills (Iqro' 1–4),
  ///    plays bundled offline Gulf Arabic syllable MP3s (`assets/iqro/audio/*.mp3`).
  Future<void> speakArabic(
    String arabicText, {
    String? latinText,
    bool inQuran = false,
  }) async {
    final int gen = ++_playGeneration;
    _completeActiveTts();
    HapticFeedback.selectionClick();

    // Stop any previous playback cleanly before starting new utterance.
    if (kIsWeb) {
      stopWebLatinTts();
    } else if (defaultTargetPlatform == TargetPlatform.android) {
      try {
        await _ttsChannel.invokeMethod('stop');
      } catch (_) {}
    }
    try {
      await _player?.stop();
    } catch (_) {}

    if (gen != _playGeneration) return;

    final bool isQuranSnippet = inQuran &&
        (arabicText.contains('○') ||
            arabicText.contains('۝') ||
            arabicText.contains('...') ||
            arabicText.contains('…') ||
            IqroTajweedService.instance.hasQuranSnippet(arabicText));

    // 1. If marked as inQuran (genuine Quran verse), play authentic Qari (Sheikh Mahmoud Khalil Al-Husary)
    if (isQuranSnippet) {
      isPlayingNotifier.value = true;
      final player = _ensurePlayer();
      try {
        final snippet =
            await IqroTajweedService.instance.resolveSnippet(arabicText);
        if (gen != _playGeneration) return;

        if (snippet != null) {
          // Precise recitation segment via EveryAyah (Al-Husary) and QuranTimingService
          final surahTiming = await QuranTimingService.instance
              .ensureSurahLoaded(snippet.surah);
          if (gen != _playGeneration) return;

          final ayahTiming = surahTiming?.getAyah(snippet.ayah);
          final source = await VerseAudioPlayer.createAyahAudioSource(
            snippet.surah,
            snippet.ayah,
          );
          if (gen != _playGeneration) return;

          int startMs = 0;
          int endMs = 0;

          if (ayahTiming != null && ayahTiming.words.isNotEmpty) {
            final sIdx = (snippet.startWord ?? 0)
                .clamp(0, ayahTiming.words.length - 1);
            final eIdx = (snippet.endWord ?? (ayahTiming.words.length - 1))
                .clamp(0, ayahTiming.words.length - 1);
            startMs = ayahTiming.words[sIdx].startMs;
            endMs = ayahTiming.words[eIdx].endMs;
          }

          AudioSource snippetSource = source;
          if (endMs > startMs && source is UriAudioSource) {
            snippetSource = ClippingAudioSource(
              child: source,
              start: Duration(milliseconds: startMs),
              end: Duration(milliseconds: endMs),
            );
          }

          await player.setAudioSources([snippetSource]);
          await player.setSpeed(tempoNotifier.value);
          if (gen != _playGeneration) return;
          await player.play();
          return;
        }

        // Secondary fallback: word-by-word or known Ayah audio
        final quranAudio =
            await IqroTajweedService.instance.resolveQuranWordAudio(arabicText);
        if (gen != _playGeneration) return;

        if (quranAudio != null && quranAudio.isNotEmpty) {
          if (quranAudio.startsWith('http')) {
            await player.setUrl(quranAudio);
          } else {
            await player.setFilePath(quranAudio);
          }
          await player.setSpeed(tempoNotifier.value);
          if (gen != _playGeneration) return;
          await player.play();
          return;
        }
      } catch (e) {
        debugPrint('[IqroAudioService] Qari audio error: $e');
      } finally {
        if (gen == _playGeneration) {
          isPlayingNotifier.value = false;
        }
      }

      // CRITICAL: Quranic verses must NEVER fall through to robot TTS!
      return;
    }

    if (gen != _playGeneration) return;

    // Untuk kalimat sambung Iqro' 4–6 yang memiliki Sukun (ْ), Tasydid (ّ), atau Alif-Lam (ال):
    // Coba TTS Bahasa Arab murni ('ar-SA' / 'ar' — dijamin BUKAN logat Indonesia) agar bacaan
    // sambung & tasydid terdengar utuh; jika TTS Arab tidak terpasang di perangkat, otomatis
    // fallback ke rekaman MP3 huruf Arab asli offline (`assets/iqro/audio/*.mp3`).
    final bool hasConnectedMarkers = arabicText.contains('\u0652') ||
        arabicText.contains('\u06E1') ||
        arabicText.contains('\u0651') ||
        arabicText.contains('ال');

    if (hasConnectedMarkers) {
      final cleanArabic = _normalizeArabicForTts(arabicText);
      if (cleanArabic.isNotEmpty) {
        final spokeTts = await _trySpeakArabicTts(cleanArabic, gen);
        if (spokeTts) return;
        if (gen != _playGeneration) return;
      }
    }

    // Untuk latihan huruf/harakat/tanwin hijaiyah (Iqro' 1–6):
    // Prioritaskan selalu rekaman MP3 huruf Arab asli offline (`assets/iqro/audio/*.mp3`),
    // murni pelafalan makhraj Arab asli (Gulf Classical Arabic), BUKAN logat Indonesia!
    final assets = _resolveAssetSequence(arabicText);
    if (assets.isNotEmpty) {
      isPlayingNotifier.value = true;
      final player = _ensurePlayer();
      try {
        await player.setAudioSources([
          for (final asset in assets) AudioSource.asset(asset),
        ]);
        await player.setSpeed(tempoNotifier.value);
        if (gen != _playGeneration) return;
        await player.play();
        return;
      } catch (e) {
        debugPrint('[IqroAudioService] Hijaiyah MP3 asset playback error: $e');
      } finally {
        if (gen == _playGeneration) {
          isPlayingNotifier.value = false;
        }
      }
    }

    if (gen != _playGeneration) return;

    // Fallback terakhir jika teks tidak tercakup MP3 suku kata offline:
    // TTS Bahasa Arab murni ('ar-SA' / 'ar'), tidak pernah logat Indonesia.
    final cleanArabic = _normalizeArabicForTts(arabicText);
    if (cleanArabic.isNotEmpty) {
      final spokeTts = await _trySpeakArabicTts(cleanArabic, gen);
      if (spokeTts) return;
      if (gen != _playGeneration) return;
    }
  }

  /// Speaks an instructional phrase or dhikr in Arabic (`ar-SA`) or Indonesian (`id-ID`)
  /// using the shared platform TTS channel/Web Speech API without disturbing method channels.
  Future<bool> speakTtsPhrase({
    required String text,
    String lang = 'ar-SA',
    double rateMultiplier = 1.0,
    int maxWaitMs = 9500,
  }) async {
    final int gen = ++_playGeneration;
    _completeActiveTts();
    if (kIsWeb) {
      stopWebLatinTts();
    } else if (defaultTargetPlatform == TargetPlatform.android) {
      try {
        await _ttsChannel.invokeMethod('stop');
      } catch (_) {}
    }
    try {
      await _player?.stop();
    } catch (_) {}

    final clean = text
        .replaceAll(RegExp(r'[۝○●◯•\(\)×]+'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (clean.isEmpty || gen != _playGeneration) return false;
    return _trySpeakTtsWithLocale(
      cleanText: clean,
      gen: gen,
      lang: lang,
      rateMultiplier: rateMultiplier,
      maxWaitMs: maxWaitMs,
    );
  }

  Future<bool> _trySpeakArabicTts(String cleanArabic, int gen) {
    return _trySpeakTtsWithLocale(
      cleanText: cleanArabic,
      gen: gen,
      lang: 'ar-SA',
      rateMultiplier: 1.0,
      maxWaitMs: (cleanArabic.length * 200).clamp(2500, 12000),
    );
  }

  Future<bool> _trySpeakTtsWithLocale({
    required String cleanText,
    required int gen,
    required String lang,
    required double rateMultiplier,
    required int maxWaitMs,
  }) async {
    final double effectiveRate =
        (_ttsSpeechRate * tempoNotifier.value * rateMultiplier).clamp(0.45, 1.35);
    if (kIsWeb) {
      final completer = Completer<void>();
      _activeTtsCompleter = completer;
      isPlayingNotifier.value = true;

      final ok = await speakWebArabicTts(
        text: cleanText,
        rate: effectiveRate,
        lang: lang,
        onComplete: () {
          if (gen == _playGeneration) {
            _completeActiveTts();
          }
        },
      );
      if (!ok) {
        _completeActiveTts();
        if (gen == _playGeneration) {
          isPlayingNotifier.value = false;
        }
        return false;
      }

      try {
        await completer.future.timeout(Duration(milliseconds: maxWaitMs));
      } catch (_) {
        _completeActiveTts();
      } finally {
        if (gen == _playGeneration) {
          isPlayingNotifier.value = false;
        }
      }
      return true;
    }

    if (defaultTargetPlatform == TargetPlatform.android) {
      final utteranceId = 'iqro_$gen';
      final completer = Completer<void>();
      _activeUtteranceId = utteranceId;
      _activeTtsCompleter = completer;
      isPlayingNotifier.value = true;

      try {
        final bool started = await _ttsChannel.invokeMethod<bool>('speak', {
              'text': cleanText,
              'lang': lang.startsWith('id') ? 'id' : 'ar',
              'utteranceId': utteranceId,
              'rate': effectiveRate,
            }) ??
            false;

        if (!started || gen != _playGeneration) {
          if (_activeUtteranceId == utteranceId) {
            _completeActiveTts();
          }
          if (gen == _playGeneration) {
            isPlayingNotifier.value = false;
          }
          return false;
        }

        try {
          await completer.future.timeout(Duration(milliseconds: maxWaitMs));
        } catch (_) {
          if (_activeUtteranceId == utteranceId) {
            _completeActiveTts();
          }
        } finally {
          if (gen == _playGeneration) {
            isPlayingNotifier.value = false;
          }
        }
        return true;
      } catch (e) {
        debugPrint('[IqroAudioService] Android TTS error: $e');
        if (_activeUtteranceId == utteranceId) {
          _completeActiveTts();
        }
        if (gen == _playGeneration) {
          isPlayingNotifier.value = false;
        }
        return false;
      }
    }

    return false;
  }

  /// Normalizes Arabic text for native Arabic TTS:
  /// - Strips symbols like ○, ۝, •, ..., …, =, -
  /// - Preserves Arabic letters and tashkeel/diacritics for accurate pronunciation
  static String _normalizeArabicForTts(String raw) {
    if (raw.trim().isEmpty) return '';
    return raw
        .replaceAll(RegExp(r'[○●◯۝\.\,\-\–=\…]+'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  List<String> _resolveAssetSequence(String text) {
    final runes = text.runes.toList();
    final List<String> assets = [];
    int i = 0;

    while (i < runes.length && assets.length < 24) {
      int code = _mapLetterCode(runes[i]);
      if (!_supportedLetters.contains(code)) {
        i++;
        continue;
      }

      String vowel = 'a';
      int j = i + 1;
      bool hasExplicitVowel = false;
      bool isSukun = false;
      while (j < runes.length && _isDiacritic(runes[j])) {
        final d = runes[j];
        if (d == 0x064E) {
          vowel = 'a';
          hasExplicitVowel = true;
        } else if (d == 0x064B) {
          vowel = 'an';
          hasExplicitVowel = true;
        } else if (d == 0x0650) {
          vowel = 'i';
          hasExplicitVowel = true;
        } else if (d == 0x064D) {
          vowel = 'in';
          hasExplicitVowel = true;
        } else if (d == 0x064F) {
          vowel = 'u';
          hasExplicitVowel = true;
        } else if (d == 0x064C) {
          vowel = 'un';
          hasExplicitVowel = true;
        } else if (d == 0x0652 || d == 0x06E1) {
          isSukun = true;
        }
        j++;
      }

      // Sukun letters have no vowel; skip emitting a false '-a' syllable
      if (isSukun && !hasExplicitVowel) {
        i = j;
        continue;
      }

      // Skip bare elongation alif/waw/ya when preceded by a vowel without its own harakat
      if (!hasExplicitVowel &&
          assets.isNotEmpty &&
          (code == 0x0627 || code == 0x0648 || code == 0x064A)) {
        i = j;
        continue;
      }

      final hex = code.toRadixString(16).padLeft(4, '0');
      assets.add('assets/iqro/audio/${hex}_$vowel.mp3');
      i = j;
    }

    return assets;
  }

  static int _mapLetterCode(int rune) {
    switch (rune) {
      case 0x0621: // ء
      case 0x0622: // آ
      case 0x0623: // أ
      case 0x0625: // إ
      case 0x0671: // ٱ
        return 0x0627;
      case 0x0629: // ة
        return 0x062A;
      case 0x0649: // ى
      case 0x0626: // ئ
        return 0x064A;
      case 0x0624: // ؤ
        return 0x0648;
      default:
        return rune;
    }
  }

  static bool _isDiacritic(int rune) {
    return (rune >= 0x064B && rune <= 0x065F) ||
        rune == 0x0670 ||
        rune == 0x0640;
  }
}
