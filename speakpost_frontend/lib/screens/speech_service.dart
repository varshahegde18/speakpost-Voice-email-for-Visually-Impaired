import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_tts/flutter_tts.dart';
import 'package:speech_to_text/speech_to_text.dart' as stt;

class SpeechService {
  static final SpeechService _instance = SpeechService._internal();
  factory SpeechService() => _instance;
  SpeechService._internal();

  final FlutterTts _tts = FlutterTts();
  final stt.SpeechToText _stt = stt.SpeechToText();
  bool _isTtsInitialized = false;
  bool _isSttInitialized = false;

  Future<void> initializeTts() async {
    if (_isTtsInitialized) {
      // Reinitialize to ensure correct settings
      await _tts.stop();
      _isTtsInitialized = false;
    }
    try {
      await _tts.setLanguage("en-US");
      await _tts.setPitch(1.0);
      await _tts.setVolume(0.5);
      await _tts.setSpeechRate(kIsWeb ? 0.8 : 0.5);
      await _tts.awaitSpeakCompletion(true);
      _isTtsInitialized = true;
      print("SpeechService: TTS initialized successfully");
    } catch (e) {
      print("SpeechService: TTS initialization error: $e");
      if (kIsWeb) {
        await _tts.setSpeechRate(0.8);
        _isTtsInitialized = true;
        print("SpeechService: TTS initialized with default web settings");
      }
    }
  }

  Future<void> speak(String text) async {
    await _tts.stop();
    await initializeTts();
    if (!kIsWeb) {
      await Future.delayed(const Duration(milliseconds: 1000)); // Increased for Android
    }
    try {
      await _tts.speak(text);
      await _tts.awaitSpeakCompletion(true);
    } catch (e) {
      print("SpeechService: TTS speak error: $e");
      if (kIsWeb) {
        await _tts.stop();
        await Future.delayed(const Duration(milliseconds: 200));
        await _tts.speak(text);
      }
    }
  }

  Future<bool> initializeStt() async {
    if (_isSttInitialized) return true;
    int attempts = 0;
    const maxAttempts = 3;
    while (attempts < maxAttempts) {
      try {
        bool available = await _stt.initialize(
          onStatus: (status) => print("SpeechService: Speech status: $status"),
          onError: (error) => print("SpeechService: Speech error: ${error.errorMsg}"),
        );
        if (available) {
          _isSttInitialized = true;
          print("SpeechService: STT initialized successfully");
          return true;
        }
        attempts++;
        print("SpeechService: STT initialization failed, attempt $attempts/$maxAttempts");
        await _stt.stop();
        await Future.delayed(const Duration(milliseconds: 500));
      } catch (e) {
        print("SpeechService: STT initialization error: $e");
        attempts++;
        await Future.delayed(const Duration(milliseconds: 500));
      }
    }
    print("SpeechService: Speech recognition not available after $maxAttempts attempts");
    return false;
  }

  Future<String> listen({
    Duration listenFor = const Duration(seconds: 10),
    Duration pauseFor = const Duration(seconds: 5),
    double minConfidence = 0.4,
  }) async {
    String response = '';
    String lastPartial = '';
    bool gotResponse = false;

    bool available = await initializeStt();
    if (!available) {
      await speak("Speech recognition not available. Switching to typing mode.");
      return '';
    }

    if (!kIsWeb) {
      await Future.delayed(const Duration(milliseconds: 1000)); // Increased for Android
    }

    print("SpeechService: Starting speech recognition");
    await _stt.listen(
      listenMode: stt.ListenMode.dictation,
      localeId: 'en_US',
      pauseFor: pauseFor,
      listenFor: kIsWeb ? const Duration(seconds: 7) : const Duration(seconds: 10),
      partialResults: true,
      onResult: (result) {
        print("SpeechService: Speech result: '${result.recognizedWords}', final=${result.finalResult}, confidence=${result.confidence}");
        if (result.recognizedWords.trim().isNotEmpty) {
          lastPartial = result.recognizedWords.trim();
        }
        if (result.finalResult && lastPartial.isNotEmpty && result.confidence > minConfidence) {
          response = lastPartial;
          gotResponse = true;
        }
      },
    );

    DateTime start = DateTime.now();
    final timeout = kIsWeb ? 7 : 10;
    while (DateTime.now().difference(start).inSeconds < timeout && !gotResponse) {
      await Future.delayed(const Duration(milliseconds: 200));
    }

    await _stt.stop();
    print("SpeechService: Stopped speech recognition, response: '$response'");
    if (!gotResponse && lastPartial.isNotEmpty && lastPartial.length > 3) {
      print("SpeechService: Using fallback partial response: '$lastPartial'");
      response = lastPartial;
    }
    return response;
  }

  Future<void> stop() async {
    if (kIsWeb) {
      await Future.delayed(const Duration(milliseconds: 200));
    }
    await _tts.stop();
    if (_isSttInitialized) {
      await _stt.stop();
    }
  }

  bool get isListening => _isSttInitialized && _stt.isListening;
}