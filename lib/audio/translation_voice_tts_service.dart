import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'translation_tts_bridge_stub.dart'
    if (dart.library.js_interop) 'translation_tts_bridge_web.dart';

/// Multi-language Text-to-Speech service for Quran verse translations.
///
/// Covers ALL 22+ international languages supported by `QuranTranslationService`
/// (Malay, Turkish, French, Spanish, German, Italian, Dutch, Swedish, Portuguese,
/// Russian, Bengali, Hindi, Chinese, Japanese, Korean, Thai, Swahili, Arabic,
/// as well as fallback for Indonesian/English/Urdu/Persian when offline).
///
/// - **Android**: Native `android.speech.tts.TextToSpeech` via dedicated
///   `com.ngabar.app/translation_tts` MethodChannel (zero interference with Iqro TTS).
/// - **Web (PWA)**: Browser `window.speechSynthesis` with automatic sentence chunking
///   and natural voice preference.
class TranslationVoiceTtsService {
  TranslationVoiceTtsService._() {
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      _channel.setMethodCallHandler(_handleMethodCall);
    }
  }

  static final TranslationVoiceTtsService instance =
      TranslationVoiceTtsService._();

  static const MethodChannel _channel =
      MethodChannel('com.ngabar.app/translation_tts');

  int _generation = 0;
  int _utteranceCounter = 0;
  String? _activeUtteranceId;
  Completer<void>? _activeCompleter;

  bool get isSpeaking =>
      _activeCompleter != null && !_activeCompleter!.isCompleted;

  /// Canonical BCP-47 locale tag for any `TranslationEdition.languageCode`.
  static String bcp47ForLanguageCode(String languageCode) {
    return switch (languageCode.toLowerCase().trim()) {
      'id' => 'id-ID',
      'ms' => 'ms-MY',
      'en' => 'en-US',
      'ar' => 'ar-SA',
      'ur' => 'ur-PK',
      'bn' => 'bn-BD',
      'hi' => 'hi-IN',
      'tr' => 'tr-TR',
      'fa' => 'fa-IR',
      'ru' => 'ru-RU',
      'fr' => 'fr-FR',
      'es' => 'es-ES',
      'de' => 'de-DE',
      'it' => 'it-IT',
      'nl' => 'nl-NL',
      'sv' => 'sv-SE',
      'pt' => 'pt-PT',
      'zh' => 'zh-CN',
      'ja' => 'ja-JP',
      'ko' => 'ko-KR',
      'th' => 'th-TH',
      'sw' => 'sw-KE',
      final other => other.isEmpty ? 'en-US' : other,
    };
  }

  Future<void> _handleMethodCall(MethodCall call) async {
    if (call.method == 'onTtsFinished') {
      final args = call.arguments as Map<dynamic, dynamic>?;
      final finishedId = args?['utteranceId'] as String?;
      if (finishedId == null ||
          finishedId.isEmpty ||
          finishedId == _activeUtteranceId) {
        _completeActive();
      }
    }
  }

  void _completeActive() {
    _activeUtteranceId = null;
    final c = _activeCompleter;
    _activeCompleter = null;
    if (c != null && !c.isCompleted) {
      c.complete();
    }
  }

  /// Speaks [text] in [languageCode] at [rate] (`0.5`–`2.0`) and awaits completion.
  /// Returns `true` if speech ran to completion (not cancelled early), `false` if
  /// TTS is unavailable or interrupted by [stop].
  Future<bool> speak({
    required String text,
    required String languageCode,
    double rate = 1.0,
    double volume = 1.0,
  }) async {
    final cleaned = _sanitizeForSpeech(text);
    if (cleaned.isEmpty) return false;

    final int myGen = ++_generation;
    _completeActive();

    if (volume <= 0.01) {
      // Muted (e.g. during TV Cast): wait silently for estimated duration instead of speaking locally.
      final estMs = ((cleaned.length * 65) / rate.clamp(0.5, 2.0))
          .round()
          .clamp(1200, 20000);
      await Future<void>.delayed(Duration(milliseconds: estMs));
      return myGen == _generation;
    }

    final bcp47 = bcp47ForLanguageCode(languageCode);
    final clampedRate = rate.clamp(0.5, 2.0);
    final completer = Completer<void>();
    _activeCompleter = completer;

    bool started = false;
    if (kIsWeb) {
      started = await speakWebTranslationTts(
        text: cleaned,
        bcp47Lang: bcp47,
        rate: clampedRate,
        onComplete: () {
          if (myGen == _generation) {
            _completeActive();
          }
        },
      );
    } else if (defaultTargetPlatform == TargetPlatform.android) {
      final utteranceId = 'trans_tts_${++_utteranceCounter}';
      _activeUtteranceId = utteranceId;
      try {
        final ok = await _channel.invokeMethod<bool>('speak', {
          'text': cleaned,
          'lang': bcp47,
          'rate': clampedRate,
          'utteranceId': utteranceId,
        });
        started = ok == true;
      } catch (e) {
        debugPrint('[TranslationVoiceTtsService] Android speak error: $e');
        started = false;
      }
    }

    if (!started || myGen != _generation) {
      _completeActive();
      return false;
    }

    // Generous timeout guard so a dropped platform callback can never deadlock continuous playback.
    final maxWaitMs = ((cleaned.length * 160) / clampedRate)
        .round()
        .clamp(8000, 120000);
    try {
      await completer.future.timeout(Duration(milliseconds: maxWaitMs));
    } catch (_) {
      _completeActive();
    }

    return myGen == _generation;
  }

  /// Stops any active translation speech immediately.
  Future<void> stop() async {
    _generation++;
    _completeActive();
    if (kIsWeb) {
      stopWebTranslationTts();
    } else if (defaultTargetPlatform == TargetPlatform.android) {
      try {
        await _channel.invokeMethod('stop');
      } catch (_) {}
    }
  }

  /// Strips footnote markers like `[1]`, `(12)` or stray markup so TTS reads naturally.
  static String _sanitizeForSpeech(String raw) {
    return raw
        .replaceAll(RegExp(r'<[^>]*>'), ' ')
        .replaceAll(RegExp(r'\[\d+\]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }
}
