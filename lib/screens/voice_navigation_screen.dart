import 'package:flutter/material.dart';

import '../app_state.dart';
import '../app_theme.dart';
import '../services/voice_assistant_service.dart';
import '../widgets/voice_language_selector.dart';

class VoiceNavigationScreen extends StatefulWidget {
  const VoiceNavigationScreen({super.key});

  @override
  State<VoiceNavigationScreen> createState() => _VoiceNavigationScreenState();
}

class _VoiceNavigationScreenState extends State<VoiceNavigationScreen> {
  final VoiceAssistantService _voiceService = VoiceAssistantService();
  bool _listening = false;
  bool _processing = false;
  String _recognizedCommand = '';
  String _response = '';
  String _error = '';
  String? _speechLanguageCode;
  bool _restartingForLanguage = false;

  bool get _isUrdu => _speechLanguageCode == 'ur';
  String _copy(String english, String urdu) => _isUrdu ? urdu : english;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _speechLanguageCode ??= _voiceService.preferredSpeechLanguageCode(
      AppScope.of(context).locale.languageCode,
    );
    _voiceService.setPreferredSpeechLanguage(_speechLanguageCode!);
  }

  @override
  void dispose() {
    _voiceService.stopListening();
    super.dispose();
  }

  Future<void> _toggleListening() async {
    if (_listening) {
      await _voiceService.stopListening();
      if (mounted && _listening) {
        final phrase = _recognizedCommand.trim();
        setState(() => _listening = false);
        if (phrase.isEmpty) {
          setState(() {
            _error = _voiceService.noSpeechHelp(_speechLanguageCode ?? 'en');
          });
        } else {
          await _processCommand(phrase);
        }
      }
      return;
    }

    setState(() {
      _listening = true;
      _processing = false;
      _recognizedCommand = '';
      _response = '';
      _error = '';
    });

    try {
      final localeId = await _voiceService.preferredLocaleId(
        _speechLanguageCode ?? 'en',
      );
      await _voiceService.startListening(
        locale: localeId,
        onResult: (text) {
          if (mounted) setState(() => _recognizedCommand = text);
        },
        onDone: () {
          if (!mounted || _restartingForLanguage) return;
          final phrase = _recognizedCommand.trim();
          setState(() => _listening = false);
          if (phrase.isEmpty) {
            setState(() {
              _error = _voiceService.noSpeechHelp(_speechLanguageCode ?? 'en');
            });
          } else {
            _processCommand(phrase);
          }
        },
      );
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _listening = false;
        _error = _speechLanguageCode == 'ur'
            ? 'اردو آواز کی شناخت شروع نہیں ہو سکی۔ مائیکروفون کی اجازت اور ڈیوائس میں اردو اسپیچ سپورٹ چیک کریں۔'
            : 'Microphone unavailable. Allow microphone access and try again.';
      });
    }
  }

  Future<void> _changeSpeechLanguage(String languageCode) async {
    if (!mounted || _processing || languageCode == _speechLanguageCode) return;
    final restartListening = _listening;
    _restartingForLanguage = true;
    if (restartListening) await _voiceService.stopListening();
    if (!mounted) return;

    _voiceService.setPreferredSpeechLanguage(languageCode);
    AppScope.of(context).setLocale(Locale(languageCode));
    setState(() {
      _speechLanguageCode = languageCode;
      _listening = false;
      _processing = false;
      _recognizedCommand = '';
      _response = '';
      _error = '';
    });
    _restartingForLanguage = false;
    await _toggleListening();
  }

  Future<void> _processCommand(String text) async {
    if (!mounted) return;
    setState(() {
      _processing = true;
      _recognizedCommand = text;
      _error = '';
    });

    final app = AppScope.of(context);
    final role = app.role;
    final intent = await _voiceService.parseIntent(text, role: role);
    if (!mounted) return;

    final result = _voiceService.executeIntent(
      context: context,
      intent: intent,
      role: role,
    );
    final adminTab = result['adminTab'];
    if (adminTab is int) {
      VoiceCommandRegistry.onAdminTabSelected?.call(adminTab);
    }

    final selectedLanguage = app.locale.languageCode;
    _voiceService.setPreferredSpeechLanguage(selectedLanguage);
    final response = result['response'] as String? ?? 'Done.';
    if (mounted) {
      setState(() {
        _speechLanguageCode = selectedLanguage;
        _processing = false;
        _response = response;
      });
    }

    try {
      await _voiceService.speak(response);
    } catch (_) {
      // Speech output is optional; the response remains visible on screen.
    }

    if (result['goBack'] == true && mounted) {
      await Navigator.of(context).maybePop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;

    return Scaffold(
      appBar: AppBar(
        title: Text(_copy('Voice navigation', 'آواز سے رہنمائی')),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => Navigator.of(context).maybePop(),
        ),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(18, 18, 18, 32),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: primary.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: primary.withValues(alpha: 0.16)),
                ),
                child: Row(
                  children: [
                    CircleAvatar(
                      radius: 24,
                      backgroundColor: primary.withValues(alpha: 0.14),
                      child: Icon(Icons.record_voice_over, color: primary),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _copy('Voice commands', 'آواز کی کمانڈز'),
                            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            _isUrdu ? 'اردو منتخب ہے' : 'English selected',
                            style: TextStyle(color: AppTheme.lightText),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              VoiceLanguageSelector(
                selectedLanguageCode: _speechLanguageCode ?? 'en',
                onChanged: _changeSpeechLanguage,
              ),
              const SizedBox(height: 20),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 28),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: const Color(0xFFE2E8F0)),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.04),
                      blurRadius: 16,
                      offset: const Offset(0, 5),
                    ),
                  ],
                ),
                child: Column(
                  children: [
                    Material(
                      color: _listening ? const Color(0xFFDC2626) : primary,
                      elevation: 6,
                      shape: const CircleBorder(),
                      child: InkWell(
                        customBorder: const CircleBorder(),
                        onTap: _processing ? null : _toggleListening,
                        child: SizedBox(
                          width: 104,
                          height: 104,
                          child: _processing
                              ? const Padding(
                                  padding: EdgeInsets.all(32),
                                  child: CircularProgressIndicator(
                                    color: Colors.white,
                                    strokeWidth: 3,
                                  ),
                                )
                              : Icon(
                                  _listening ? Icons.stop_rounded : Icons.mic_rounded,
                                  color: Colors.white,
                                  size: 42,
                                ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 18),
                    Text(
                      _processing
                          ? _copy('Understanding command…', 'کمانڈ سمجھ رہا ہوں…')
                          : _listening
                              ? _copy('Listening… tap to finish', 'سن رہا ہوں… مکمل کرنے کے لیے مائیک دبائیں')
                              : _copy('Tap to speak', 'بولنے کے لیے مائیک دبائیں'),
                      style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      _error.isNotEmpty
                          ? _error
                          : _copy(
                              'Commands navigate the app; dictated text goes into the focused field.',
                              'کمانڈز ایپ میں راستہ کھولتی ہیں؛ بولے گئے الفاظ منتخب خانے میں درج ہوتے ہیں۔',
                            ),
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: _error.isNotEmpty ? Colors.red.shade700 : Colors.grey.shade600,
                        height: 1.4,
                      ),
                    ),
                  ],
                ),
              ),
              if (_recognizedCommand.isNotEmpty) ...[
                const SizedBox(height: 18),
                _ResultCard(
                  icon: Icons.graphic_eq,
                  label: _copy('Heard', 'سنا گیا'),
                  text: _recognizedCommand,
                  color: const Color(0xFF0D9488),
                ),
              ],
              if (_response.isNotEmpty) ...[
                const SizedBox(height: 12),
                _ResultCard(
                  icon: Icons.check_circle_outline,
                  label: 'MazdoorLink',
                  text: _response,
                  color: const Color(0xFF2563EB),
                ),
              ],
              const SizedBox(height: 26),
              Text(
                _copy('Try saying', 'یہ کہہ کر دیکھیں'),
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 10),
              _example(
                _copy('Show visits', 'میری بکنگ دکھائیں'),
                _copy('Open customer visits or worker visit requests', 'کسٹمر کی بکنگ یا ورکر کی درخواستیں کھولیں'),
              ),
              _example(
                _copy('Show favorite workers', 'پسندیدہ ورکرز دکھائیں'),
                _copy('Open your saved workers', 'آپ کے محفوظ کیے ہوئے ورکرز کھولیں'),
              ),
              _example(
                _copy('Find a plumber', 'پلمبر تلاش کریں'),
                _copy('Browse online plumbers near you', 'اپنے قریب آن لائن پلمبرز دیکھیں'),
              ),
              _example(
                _copy('Login as worker', 'ورکر کے طور پر لاگ ان'),
                _copy('Open the worker sign-in form', 'ورکر سائن اِن فارم کھولیں'),
              ),
              _example(
                _copy('Open settings', 'سیٹنگز کھولیں'),
                _copy('Go to app settings', 'ایپ کی سیٹنگز پر جائیں'),
              ),
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(13),
                decoration: BoxDecoration(
                  color: const Color(0xFFF0F9FF),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  _copy(
                    'Speech recognition uses your device. If Groq is configured, command text is sent to Groq to select an app action; otherwise commands are interpreted locally.',
                    'آواز کی شناخت آپ کے ڈیوائس پر ہوتی ہے۔ اگر گروک ترتیب دیا گیا ہو تو کمانڈ کا متن ایپ کا عمل منتخب کرنے کے لیے گروک کو بھیجا جاتا ہے؛ ورنہ اسے مقامی طور پر سمجھا جاتا ہے۔',
                  ),
                  style: const TextStyle(fontSize: 12, color: Color(0xFF1E40AF), height: 1.4),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _example(String command, String description) {
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: Color(0xFFE2E8F0)),
      ),
      child: ListTile(
        leading: const Icon(Icons.mic_none, color: Color(0xFF0D9488)),
        title: Text(command, style: const TextStyle(fontWeight: FontWeight.w600)),
        subtitle: Text(description),
        onTap: _processing || _listening ? null : () => _processCommand(command),
      ),
    );
  }
}

class _ResultCard extends StatelessWidget {
  const _ResultCard({
    required this.icon,
    required this.label,
    required this.text,
    required this.color,
  });

  final IconData icon;
  final String label;
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.07),
        border: Border.all(color: color.withValues(alpha: 0.2)),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: color),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: TextStyle(fontSize: 11, color: color, fontWeight: FontWeight.w700)),
                const SizedBox(height: 4),
                Text(text, style: const TextStyle(height: 1.35)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
