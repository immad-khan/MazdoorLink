import 'dart:async';

import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';
import '../services/speech_service.dart';

class VoiceSettings extends StatefulWidget {
  const VoiceSettings({super.key});

  @override
  State<VoiceSettings> createState() => _VoiceSettingsState();
}

class _VoiceSettingsState extends State<VoiceSettings> {
  bool _voiceEnabled = false;
  bool _busy = false;
  final SpeechService _speechService = SpeechService();

  Future<void> _setVoiceEnabled(bool enabled) async {
    setState(() => _busy = true);
    try {
      if (enabled) {
        await _speechService.enableUrduRecognition();
      } else {
        await _speechService.disable();
      }
      if (mounted) setState(() => _voiceEnabled = enabled);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Microphone unavailable: $error')),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    unawaited(_speechService.disable());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final localizations = AppLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(localizations.t('voice_settings'))),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SwitchListTile(
              value: _voiceEnabled,
              title: Text(localizations.t('enable_speech')),
              secondary: _busy
                  ? const SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.mic_none),
              onChanged: _busy ? null : _setVoiceEnabled,
            ),
            const SizedBox(height: 12),
            Text(localizations.t('record_sample')),
            const SizedBox(height: 12),
            ElevatedButton.icon(
              onPressed: !_voiceEnabled || _busy
                  ? null
                  : () async {
                      setState(() => _busy = true);
                      try {
                        final transcript = await _speechService.captureUrduText();
                        if (!mounted) return;
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              transcript.isEmpty ? _speechService.noSpeechHelp : transcript,
                            ),
                          ),
                        );
                      } catch (error) {
                        if (!mounted) return;
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text('Speech recognition failed: $error')),
                        );
                      } finally {
                        if (mounted) setState(() => _busy = false);
                      }
                    },
              icon: const Icon(Icons.mic),
              label: Text(localizations.t('record_sample')),
            ),
            const SizedBox(height: 12),
            Text(localizations.t('voice_settings_note')),
          ],
        ),
      ),
    );
  }
}
