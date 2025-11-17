import 'package:speech_to_text/speech_to_text.dart' as stt;
import 'package:flutter_tts/flutter_tts.dart';

class SpeechService {
  // Text-to-Speech (TTS) instance
  FlutterTts flutterTts = FlutterTts();

  // Speech-to-Text (STT) instance
  final stt.SpeechToText _speech = stt.SpeechToText();
  bool isListening = false;

  // Initialize TTS (Text-to-Speech)
  Future<void> initTTS() async {
    await flutterTts.setLanguage('en-US');  // Set language
    await flutterTts.setEngine("com.google.android.tts"); // Use Google TTS for consistency
    await flutterTts.setVoice({"name": "en-us-x-sfg#female", "locale": "en-US"}); // Set female voice
    await flutterTts.setSpeechRate(0.4);   // Adjust speech rate (slower)
    await flutterTts.setPitch(1.0);       // Normal pitch
    await flutterTts.setVolume(1.0);       // Set volume
  }

  // Speak a text (TTS)
  Future<void> speak(String text) async {
    await initTTS();  // Ensure settings are applied before speaking
    await flutterTts.speak(text);
  }

  // Get available voices (Debugging)
  Future<void> printAvailableVoices() async {
    List<dynamic> voices = await flutterTts.getVoices;
    print("Available Voices: $voices"); // Check which voices are available
  }

  // Initialize STT (Speech-to-Text)
  Future<void> initSpeech() async {
    bool available = await _speech.initialize();
    if (!available) {
      print("Speech recognition not available");
    }
  }

  // Start listening for speech (STT)
  Future<void> startListening() async {
    if (!isListening) {
      await _speech.listen(onResult: (result) {
        print("Recognized Speech: ${result.recognizedWords}");
      });
      isListening = true;
    }
  }

  // Stop listening
  Future<void> stopListening() async {
    if (isListening) {
      await _speech.stop();
      isListening = false;
    }
  }

  // Cancel listening
  Future<void> cancelListening() async {
    await _speech.cancel();
    isListening = false;
  }
}
