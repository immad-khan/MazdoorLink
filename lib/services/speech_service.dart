import 'dart:async';

import 'voice_assistant_service.dart';

/// Thin wrapper used by the voice settings page. Recognition is provided by
/// the platform speech service through speech_to_text; there is no placeholder
/// transcript and no cloud model to train.
class SpeechService {
  final VoiceAssistantService _voiceService = VoiceAssistantService();
  bool _enabled = false;

  bool get isEnabled => _enabled;

  String get noSpeechHelp => _voiceService.noSpeechHelp('ur');

  Future<void> enableUrduRecognition() async {
    final available = await _voiceService.initialize();
    if (!available) {
      _enabled = false;
      throw StateError('Speech recognition or microphone permission is unavailable.');
    }
    _enabled = true;
  }

  Future<String> captureUrduText() async {
    if (!_enabled) {
      throw StateError('Speech recognition is not enabled.');
    }

    final completer = Completer<String>();
    var transcript = '';
    final localeId = await _voiceService.preferredLocaleId('ur');
    await _voiceService.startListening(
      locale: localeId,
      onResult: (text) => transcript = text,
      onDone: () {
        if (!completer.isCompleted) completer.complete(transcript.trim());
      },
    );

    try {
      return await completer.future.timeout(const Duration(seconds: 35));
    } on TimeoutException {
      await _voiceService.stopListening();
      return transcript.trim();
    }
  }

  Future<void> disable() async {
    _enabled = false;
    await _voiceService.stopListening();
  }
}
