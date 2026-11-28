import 'package:flutter_tts/flutter_tts.dart';
import 'package:speech_to_text/speech_to_text.dart';

/// On-device dictation + speech. Audio never leaves the phone, which keeps the
/// data budget flat (the agent only ever receives text).
class VoiceService {
  VoiceService._();

  static final VoiceService instance = VoiceService._();
  final SpeechToText _speech = SpeechToText();
  final FlutterTts _tts = FlutterTts();
  bool _ready = false;

  Future<bool> ensureReady() async {
    if (_ready) {
      return true;
    }
    try {
      _ready = await _speech.initialize();
    } catch (_) {
      _ready = false;
    }
    return _ready;
  }

  Future<void> start(void Function(String text, bool isFinal) onText) async {
    if (!await ensureReady()) {
      return;
    }
    try {
      await _speech.listen(
        onResult: (result) =>
            onText(result.recognizedWords, result.finalResult),
        listenOptions: SpeechListenOptions(
          listenFor: const Duration(seconds: 60),
          pauseFor: const Duration(seconds: 4),
          partialResults: true,
        ),
      );
    } catch (_) {}
  }

  Future<void> stop() async {
    try {
      await _speech.stop();
    } catch (_) {}
  }

  Future<void> speak(String text) async {
    if (text.trim().isEmpty) {
      return;
    }
    try {
      await _tts.stop();
      await _tts.speak(text);
    } catch (_) {}
  }

  Future<void> stopSpeaking() async {
    try {
      await _tts.stop();
    } catch (_) {}
  }
}
