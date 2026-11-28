import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_tts/flutter_tts.dart';

/// Abstraction over platform TTS so [OfflineVoiceCoach] is unit-testable
/// without platform channels (`I3-1`).
abstract interface class TtsDriver {
  Future<bool> isLanguageAvailable(String language);
  Future<void> setLanguage(String language);
  Future<void> setSpeechRate(double rate);
  Future<void> setPitch(double pitch);
  Future<void> setVolume(double volume);
  Future<void> awaitSpeakCompletion(bool awaitCompletion);
  Future<void> setAudioAttributesForNavigation();
  Future<void> setIosAudioCategory(
    IosTextToSpeechAudioCategory category,
    List<IosTextToSpeechAudioCategoryOptions> options, [
    IosTextToSpeechAudioMode mode,
  ]);
  Future<void> speak(String text);
  Future<void> stop();
}

/// Real [FlutterTts] driver with audio focus / ducking support.
class FlutterTtsDriver implements TtsDriver {
  FlutterTtsDriver([FlutterTts? tts]) : _tts = tts ?? FlutterTts();

  final FlutterTts _tts;

  @override
  Future<bool> isLanguageAvailable(String language) async {
    final res = await _tts.isLanguageAvailable(language);
    return res == true || res == 1;
  }

  @override
  Future<void> setLanguage(String language) async {
    await _tts.setLanguage(language);
  }

  @override
  Future<void> setSpeechRate(double rate) async {
    await _tts.setSpeechRate(rate);
  }

  @override
  Future<void> setPitch(double pitch) async {
    await _tts.setPitch(pitch);
  }

  @override
  Future<void> setVolume(double volume) async {
    await _tts.setVolume(volume);
  }

  @override
  Future<void> awaitSpeakCompletion(bool awaitCompletion) async {
    await _tts.awaitSpeakCompletion(awaitCompletion);
  }

  @override
  Future<void> setAudioAttributesForNavigation() async {
    await _tts.setAudioAttributesForNavigation();
  }

  @override
  Future<void> setIosAudioCategory(
    IosTextToSpeechAudioCategory category,
    List<IosTextToSpeechAudioCategoryOptions> options, [
    IosTextToSpeechAudioMode mode = IosTextToSpeechAudioMode.defaultMode,
  ]) async {
    await _tts.setIosAudioCategory(category, options, mode);
  }

  @override
  Future<void> speak(String text) async {
    await _tts.speak(text);
  }

  @override
  Future<void> stop() async {
    await _tts.stop();
  }
}

/// Offline TTS wrapper with `ro-RO -> en-US` fallback and music ducking (`DI-5`).
class OfflineVoiceCoach {
  OfflineVoiceCoach({TtsDriver? driver, bool? isIosOverride, bool? isAndroidOverride})
    : _driver = driver ?? FlutterTtsDriver(),
      _isIos = isIosOverride ?? (!kIsWeb && Platform.isIOS),
      _isAndroid = isAndroidOverride ?? (!kIsWeb && Platform.isAndroid);

  final TtsDriver _driver;
  final bool _isIos;
  final bool _isAndroid;

  bool _initialized = false;
  bool _isAvailable = false;
  bool _missingPreferredVoice = false;

  bool get isInitialized => _initialized;
  bool get isAvailable => _isAvailable;
  bool get missingPreferredVoice => _missingPreferredVoice;

  Future<void> init({String localeCode = 'ro'}) async {
    final preferRo = localeCode.toLowerCase().startsWith('ro');
    final preferred = preferRo ? 'ro-RO' : 'en-US';
    _missingPreferredVoice = false;
    _isAvailable = false;

    try {
      if (_isAndroid) {
        await _driver.setAudioAttributesForNavigation();
      } else if (_isIos) {
        await _driver.setIosAudioCategory(
          IosTextToSpeechAudioCategory.playback,
          const <IosTextToSpeechAudioCategoryOptions>[
            IosTextToSpeechAudioCategoryOptions.duckOthers,
            IosTextToSpeechAudioCategoryOptions
                .interruptSpokenAudioAndMixWithOthers,
          ],
          IosTextToSpeechAudioMode.voicePrompt,
        );
      }
    } catch (_) {
      // Non-fatal on platforms/simulators without audio session support.
    }

    try {
      if (await _driver.isLanguageAvailable(preferred)) {
        await _driver.setLanguage(preferred);
        _isAvailable = true;
      } else {
        _missingPreferredVoice = true;
        if (preferred != 'en-US' && await _driver.isLanguageAvailable('en-US')) {
          await _driver.setLanguage('en-US');
          _isAvailable = true;
        }
      }

      if (_isAvailable) {
        await _driver.setSpeechRate(0.5);
        await _driver.setPitch(1.0);
        await _driver.setVolume(1.0);
        await _driver.awaitSpeakCompletion(false);
      }
    } catch (_) {
      _isAvailable = false;
    }

    _initialized = true;
  }

  Future<bool> speak(String text, {String localeCode = 'ro'}) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return false;
    if (!_initialized) {
      await init(localeCode: localeCode);
    }
    if (!_isAvailable) return false;
    try {
      await _driver.speak(trimmed);
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> stop() async {
    try {
      await _driver.stop();
    } catch (_) {}
  }

  Future<void> dispose() async {
    await stop();
  }
}
