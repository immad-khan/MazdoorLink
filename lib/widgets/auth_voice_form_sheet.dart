import 'dart:async';

import 'package:flutter/material.dart';

import '../services/auth_voice_form_parser.dart';
import '../services/voice_assistant_service.dart';

class AuthVoiceFormSheet extends StatefulWidget {
  const AuthVoiceFormSheet({
    super.key,
    required this.isSignup,
    required this.isWorker,
    required this.initialLanguageCode,
    required this.onLanguageSelected,
    required this.onAnswerConfirmed,
  });

  final bool isSignup;
  final bool isWorker;
  final String initialLanguageCode;
  final ValueChanged<String> onLanguageSelected;
  final void Function(AuthVoiceFormField field, String value)
      onAnswerConfirmed;

  @override
  State<AuthVoiceFormSheet> createState() => _AuthVoiceFormSheetState();
}

enum _VoiceFormStage {
  chooseLanguage,
  question,
  confirmation,
  transitioning,
  manual,
}

class _AuthVoiceFormSheetState extends State<AuthVoiceFormSheet> {
  final VoiceAssistantService _voiceService = VoiceAssistantService();
  late final List<AuthVoiceFormField> _fields;
  final Map<AuthVoiceFormField, String> _confirmedAnswers = {};

  _VoiceFormStage _stage = _VoiceFormStage.chooseLanguage;
  String _languageCode = 'en';
  int _fieldIndex = 0;
  String _transcript = '';
  String _candidateAnswer = '';
  String _error = '';
  bool _listening = false;
  bool _speaking = false;
  bool _handlingResult = false;
  int _speechGeneration = 0;
  bool _pendingRecognitionDone = false;

  bool get _isUrdu => _languageCode == 'ur';
  AuthVoiceFormField get _currentField => _fields[_fieldIndex];

  String _copy(String english, String urdu) => _isUrdu ? urdu : english;

  @override
  void initState() {
    super.initState();
    _languageCode = widget.initialLanguageCode.toLowerCase().startsWith('ur')
        ? 'ur'
        : 'en';
    _fields = widget.isSignup
        ? [
            AuthVoiceFormField.fullName,
            AuthVoiceFormField.email,
            AuthVoiceFormField.mobile,
            AuthVoiceFormField.cnic,
            if (widget.isWorker) AuthVoiceFormField.workerCategory,
          ]
        : [AuthVoiceFormField.loginId];
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(_askLanguage());
    });
  }

  @override
  void dispose() {
    _speechGeneration++;
    unawaited(_voiceService.stopListening());
    unawaited(_voiceService.stopSpeaking());
    super.dispose();
  }

  String _question(AuthVoiceFormField field) {
    return switch (field) {
      AuthVoiceFormField.fullName => _copy(
          'What is your full name?',
          'آپ کا پورا نام کیا ہے؟',
        ),
      AuthVoiceFormField.email => _copy(
          'What is your email address? Say “at” and “dot” for the symbols.',
          'آپ کا ای میل ایڈریس کیا ہے؟ @ کے لیے ایٹ اور ڈاٹ کے لیے ڈاٹ کہیں۔',
        ),
      AuthVoiceFormField.mobile => _copy(
          'What is your mobile number? Say the ten digits one by one, without the country code.',
          'آپ کا موبائل نمبر کیا ہے؟ کنٹری کوڈ کے بغیر دس ہندسے ایک ایک کر کے بتائیں۔',
        ),
      AuthVoiceFormField.cnic => _copy(
          'What is your thirteen-digit CNIC number? Say each digit one by one.',
          'آپ کا تیرہ ہندسوں کا شناختی کارڈ نمبر کیا ہے؟ ہر ہندسہ ایک ایک کر کے بتائیں۔',
        ),
      AuthVoiceFormField.loginId => _copy(
          'What email address or mobile number do you use to sign in?',
          'سائن اِن کے لیے آپ کون سا ای میل یا موبائل نمبر استعمال کرتے ہیں؟',
        ),
      AuthVoiceFormField.workerCategory => _copy(
          'Which worker category should I select: plumber or electrician?',
          'آپ کون سی ورکر کیٹیگری منتخب کرنا چاہتے ہیں: پلمبر یا الیکٹریشن؟',
        ),
    };
  }

  String _fieldLabel(AuthVoiceFormField field) {
    return switch (field) {
      AuthVoiceFormField.fullName => _copy('Full name', 'پورا نام'),
      AuthVoiceFormField.email => _copy('Email', 'ای میل'),
      AuthVoiceFormField.mobile => _copy('Mobile number', 'موبائل نمبر'),
      AuthVoiceFormField.cnic => _copy('CNIC number', 'شناختی کارڈ نمبر'),
      AuthVoiceFormField.loginId => _copy('Sign-in email or number', 'سائن اِن ای میل یا نمبر'),
      AuthVoiceFormField.workerCategory => _copy('Worker category', 'ورکر کیٹیگری'),
    };
  }

  String _languagePrompt() => _copy(
        'Choose English or Urdu. Say your choice, or tap a button.',
        'انگریزی یا اردو منتخب کریں۔ اپنی پسند بولیں یا بٹن دبائیں۔',
      );

  Future<void> _askLanguage() async {
    if (!mounted) return;
    await _voiceService.initialize();
    if (!mounted) return;
    await _speak(_languagePrompt(), languageCode: _languageCode);
    if (mounted && _stage == _VoiceFormStage.chooseLanguage) {
      await _startListening();
    }
  }

  Future<void> _chooseLanguage(String languageCode) async {
    if (_stage != _VoiceFormStage.chooseLanguage ||
        (languageCode != 'ur' && languageCode != 'en')) {
      return;
    }
    setState(() {
      _stage = _VoiceFormStage.transitioning;
      _error = '';
    });
    _speechGeneration++;
    await _voiceService.stopListening();
    await _voiceService.stopSpeaking();
    if (!mounted) return;

    _languageCode = languageCode;
    _voiceService.setPreferredSpeechLanguage(languageCode);
    widget.onLanguageSelected(languageCode);
    setState(() {
      _stage = _VoiceFormStage.question;
      _transcript = '';
      _candidateAnswer = '';
      _error = '';
      _listening = false;
    });
    await _askCurrentQuestion();
  }

  Future<void> _askCurrentQuestion() async {
    if (!mounted) return;
    if (_fieldIndex >= _fields.length) {
      await _finishVoiceForm();
      return;
    }
    final requestedFieldIndex = _fieldIndex;
    setState(() {
      _stage = _VoiceFormStage.question;
      _transcript = '';
      _candidateAnswer = '';
      _error = '';
    });
    await _speak(_question(_currentField));
    if (mounted &&
        _stage == _VoiceFormStage.question &&
        _fieldIndex == requestedFieldIndex) {
      await _startListening();
    }
  }

  Future<void> _askConfirmation() async {
    if (!mounted) return;
    final candidateAnswer = _candidateAnswer;
    final valueToSpeak = _confirmationValue(_currentField, candidateAnswer);
    final prompt = _copy(
      'I heard $valueToSpeak. Is that correct? Say yes or no.',
      'میں نے $valueToSpeak سنا ہے۔ کیا یہ درست ہے؟ ہاں یا نہیں کہیں۔',
    );
    setState(() {
      _stage = _VoiceFormStage.confirmation;
      _transcript = '';
      _error = '';
    });
    await _speak(prompt);
    if (mounted &&
        _stage == _VoiceFormStage.confirmation &&
        _candidateAnswer == candidateAnswer) {
      await _startListening();
    }
  }

  String _confirmationValue(AuthVoiceFormField field, String value) {
    final isEmail = field == AuthVoiceFormField.email ||
        (field == AuthVoiceFormField.loginId && value.contains('@'));
    if (isEmail) {
      return value
          .replaceAll('@', ' at ')
          .replaceAll('.', ' dot ')
          .replaceAll('_', ' underscore ')
          .replaceAll('-', ' dash ');
    }
    if (field == AuthVoiceFormField.mobile ||
        field == AuthVoiceFormField.cnic ||
        (field == AuthVoiceFormField.loginId &&
            RegExp(r'^\d+$').hasMatch(value))) {
      return value.split('').join(' ');
    }
    return value;
  }

  Future<void> _speak(String text, {String? languageCode}) async {
    if (!mounted) return;
    final generation = ++_speechGeneration;
    setState(() => _speaking = true);
    try {
      final language = languageCode ?? _languageCode;
      final voiceTags = language == 'ur'
          ? const ['ur-PK', 'ur', 'ur-IN']
          : const ['en-US', 'en-GB', 'en'];
      for (final voiceTag in voiceTags) {
        try {
          await _voiceService.speakAndWait(text, language: voiceTag);
          return;
        } catch (_) {
          if (!mounted || generation != _speechGeneration) return;
          // Try another common platform locale; Urdu availability varies by OS.
        }
      }
    } finally {
      if (mounted && generation == _speechGeneration) {
        setState(() => _speaking = false);
      }
    }
  }

  Future<void> _startListening() async {
    if (!mounted || _listening || _stage == _VoiceFormStage.transitioning) {
      return;
    }
    setState(() {
      _listening = true;
      _transcript = '';
      _error = '';
    });

    final listeningStage = _stage;
    try {
      final requestedLanguage = listeningStage == _VoiceFormStage.chooseLanguage
          ? widget.initialLanguageCode
          : _languageCode;
      final localeId = await _voiceService.preferredLocaleId(requestedLanguage);
      if (!mounted || _stage != listeningStage) {
        if (mounted) setState(() => _listening = false);
        return;
      }
      await _voiceService.startListening(
        locale: localeId,
        onResult: (text) {
          if (mounted) setState(() => _transcript = text);
        },
        onDone: _onRecognitionDone,
      );
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _listening = false;
        _error = _copy(
          'Microphone could not start. Check permission, or tap a language and use the text fields manually.',
          'مائیکروفون شروع نہیں ہو سکا۔ اجازت چیک کریں یا زبان منتخب کر کے فارم خود پُر کریں۔',
        );
      });
    }
  }

  void _onRecognitionDone() {
    if (_handlingResult) {
      _pendingRecognitionDone = true;
      return;
    }
    unawaited(_handleRecognitionDone());
  }

  Future<void> _handleRecognitionDone() async {
    if (!mounted || _handlingResult) return;
    _handlingResult = true;
    final stage = _stage;
    final transcript = _transcript.trim();
    setState(() => _listening = false);

    try {
      if (stage == _VoiceFormStage.chooseLanguage) {
        final language = AuthVoiceFormParser.parseLanguage(transcript);
        if (language == null) {
          setState(() {
            _error = _copy(
              'I did not catch that. Say “English” or “Urdu”, or tap a choice.',
              'آواز واضح نہیں ہوئی۔ “English” یا “اردو” کہیں یا بٹن دبائیں۔',
            );
          });
        } else {
          await _chooseLanguage(language);
        }
        return;
      }

      if (stage == _VoiceFormStage.question) {
        if (transcript.isEmpty) {
          setState(() {
            _error = _voiceService.noSpeechHelp(_languageCode);
          });
          return;
        }
        final answer = AuthVoiceFormParser.normalize(_currentField, transcript);
        if (!AuthVoiceFormParser.isValid(_currentField, answer)) {
          setState(() {
            _error = _invalidAnswerMessage(_currentField);
          });
          return;
        }
        setState(() {
          _candidateAnswer = answer;
        });
        await _askConfirmation();
        return;
      }

      if (stage == _VoiceFormStage.confirmation) {
        switch (AuthVoiceFormParser.parseConfirmation(transcript)) {
          case VoiceConfirmation.yes:
            await _acceptAnswer();
            break;
          case VoiceConfirmation.no:
            await _retryCurrentQuestion();
            break;
          case VoiceConfirmation.unknown:
            setState(() {
              _error = _copy(
                'Please say yes to use this answer, or no to say it again.',
                'اس جواب کو استعمال کرنے کے لیے ہاں، یا دوبارہ بولنے کے لیے نہیں کہیں۔',
              );
            });
            break;
        }
      }
    } finally {
      _handlingResult = false;
      if (_pendingRecognitionDone && mounted) {
        _pendingRecognitionDone = false;
        scheduleMicrotask(_onRecognitionDone);
      }
    }
  }

  String _invalidAnswerMessage(AuthVoiceFormField field) {
    return switch (field) {
      AuthVoiceFormField.fullName => _copy(
          'I did not catch a name. Please say your full name again.',
          'نام واضح نہیں ہوا۔ براہ کرم اپنا پورا نام دوبارہ بتائیں۔',
        ),
      AuthVoiceFormField.email => _copy(
          'That does not sound like a valid email. Say it as name at domain dot com.',
          'یہ درست ای میل معلوم نہیں ہوتی۔ نام، ایٹ، ڈومین، ڈاٹ کام کی صورت میں کہیں۔',
        ),
      AuthVoiceFormField.mobile => _copy(
          'I need ten mobile digits. Say each digit one by one, without +92.',
          'موبائل کے دس ہندسے درکار ہیں۔ +92 کے بغیر ہر ہندسہ الگ بتائیں۔',
        ),
      AuthVoiceFormField.cnic => _copy(
          'I need thirteen CNIC digits. Please say each digit one by one.',
          'شناختی کارڈ کے تیرہ ہندسے درکار ہیں۔ ہر ہندسہ الگ بتائیں۔',
        ),
      AuthVoiceFormField.loginId => _copy(
          'I could not understand a valid email or mobile number. Please try again.',
          'درست ای میل یا موبائل نمبر سمجھ نہیں آیا۔ دوبارہ کوشش کریں۔',
        ),
      AuthVoiceFormField.workerCategory => _copy(
          'Please say plumber or electrician.',
          'براہ کرم پلمبر یا الیکٹریشن کہیں۔',
        ),
    };
  }

  Future<void> _acceptAnswer() async {
    if (_stage != _VoiceFormStage.confirmation || _candidateAnswer.isEmpty) {
      return;
    }
    setState(() => _stage = _VoiceFormStage.transitioning);
    _speechGeneration++;
    await _voiceService.stopListening();
    await _voiceService.stopSpeaking();
    if (!mounted) return;

    final field = _currentField;
    final value = _candidateAnswer;
    widget.onAnswerConfirmed(field, value);
    _confirmedAnswers[field] = value;
    _fieldIndex++;
    if (_fieldIndex >= _fields.length) {
      await _finishVoiceForm();
    } else {
      await _askCurrentQuestion();
    }
  }

  Future<void> _retryCurrentQuestion() async {
    if (_stage != _VoiceFormStage.confirmation) return;
    setState(() {
      _stage = _VoiceFormStage.transitioning;
      _candidateAnswer = '';
    });
    _speechGeneration++;
    await _voiceService.stopListening();
    await _voiceService.stopSpeaking();
    if (!mounted) return;
    await _askCurrentQuestion();
  }

  Future<void> _finishVoiceForm() async {
    if (!mounted) return;
    setState(() {
      _stage = _VoiceFormStage.manual;
      _listening = false;
      _error = '';
    });
    final prompt = widget.isSignup
        ? widget.isWorker
            ? _copy(
                'Your text details are filled in. Type and confirm your password, then upload your profile picture, CNIC images, and payment screenshot manually.',
                'آپ کی تحریری معلومات درج ہو گئی ہیں۔ پاس ورڈ خود لکھیں، پھر پروفائل تصویر، شناختی کارڈ کی تصاویر اور ادائیگی کا اسکرین شاٹ اپ لوڈ کریں۔',
              )
            : _copy(
                'Your details are filled in. Type and confirm your password manually, then review the form and continue.',
                'آپ کی معلومات درج ہو گئی ہیں۔ پاس ورڈ خود لکھیں، فارم دیکھیں اور آگے بڑھیں۔',
              )
        : _copy(
            'Your sign-in email or mobile number is filled in. Type your password manually, then continue.',
            'آپ کا سائن اِن ای میل یا موبائل نمبر درج ہو گیا ہے۔ پاس ورڈ خود لکھیں، پھر آگے بڑھیں۔',
          );
    await _speak(prompt);
  }

  Future<void> _toggleMic() async {
    if (_listening) {
      await _voiceService.stopListening();
      return;
    }

    if (_stage == _VoiceFormStage.chooseLanguage) {
      await _speak(_languagePrompt(), languageCode: _languageCode);
      if (mounted && _stage == _VoiceFormStage.chooseLanguage) {
        await _startListening();
      }
    } else if (_stage == _VoiceFormStage.question) {
      final requestedFieldIndex = _fieldIndex;
      await _speak(_question(_currentField));
      if (mounted &&
          _stage == _VoiceFormStage.question &&
          _fieldIndex == requestedFieldIndex) {
        await _startListening();
      }
    } else if (_stage == _VoiceFormStage.confirmation) {
      await _askConfirmation();
    }
  }

  Widget _micButton() {
    return Material(
      color: _listening ? const Color(0xFFDC2626) : const Color(0xFF0D9488),
      shape: const CircleBorder(),
      elevation: 4,
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: _speaking ? null : _toggleMic,
        child: SizedBox(
          width: 68,
          height: 68,
          child: Icon(
            _listening
                ? Icons.stop_rounded
                : _speaking
                    ? Icons.volume_up_rounded
                    : Icons.mic_rounded,
            color: Colors.white,
            size: 30,
          ),
        ),
      ),
    );
  }

  Widget _languageChoice() {
    return Column(
      children: [
        Text(
          _languagePrompt(),
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: () => _chooseLanguage('en'),
                icon: const Icon(Icons.language),
                label: const Text('English'),
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: () => _chooseLanguage('ur'),
                icon: const Icon(Icons.language),
                label: const Text('اردو'),
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 18),
        _micButton(),
        const SizedBox(height: 8),
        Text(
          _listening
              ? _copy('Listening for English or Urdu…', 'انگریزی یا اردو سن رہا ہے…')
              : _speaking
                  ? _copy('Speaking the language choice…', 'زبان کا انتخاب سنا رہا ہے…')
                  : _copy('Say “English” or “Urdu”', '“English” یا “اردو” کہیں'),
          textAlign: TextAlign.center,
          style: TextStyle(color: Colors.grey.shade600, fontSize: 12),
        ),
      ],
    );
  }

  Widget _activeQuestion() {
    final isConfirming = _stage == _VoiceFormStage.confirmation;
    final stepText = _copy(
      'Step ${_fieldIndex + 1} of ${_fields.length}',
      'مرحلہ ${_fieldIndex + 1} از ${_fields.length}',
    );

    return Column(
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              stepText,
              style: TextStyle(color: Colors.grey.shade600, fontSize: 12),
            ),
            Text(
              _fieldLabel(_currentField),
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Text(
          isConfirming
              ? _copy('Is this correct?', 'کیا یہ درست ہے؟')
              : _question(_currentField),
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
        ),
        if (isConfirming) ...[
          const SizedBox(height: 12),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: const Color(0xFFF0FDFA),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFF99F6E4)),
            ),
            child: SelectableText(
              _candidateAnswer,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.bold,
                color: Color(0xFF115E59),
              ),
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 10,
            children: [
              FilledButton.icon(
                onPressed: _acceptAnswer,
                icon: const Icon(Icons.check),
                label: Text(_copy('Yes, use it', 'ہاں، درست ہے')),
              ),
              OutlinedButton.icon(
                onPressed: _retryCurrentQuestion,
                icon: const Icon(Icons.refresh),
                label: Text(_copy('Say it again', 'دوبارہ بولیں')),
              ),
            ],
          ),
        ] else ...[
          const SizedBox(height: 18),
          _micButton(),
          const SizedBox(height: 8),
          Text(
            _listening
                ? _copy('Listening… tap the mic to finish', 'سن رہا ہے… مکمل کرنے کے لیے مائیک دبائیں')
                : _speaking
                    ? _copy('Speaking the question…', 'سوال سنا رہا ہے…')
                    : _copy('Tap the mic to answer', 'جواب دینے کے لیے مائیک دبائیں'),
            textAlign: TextAlign.center,
            style: TextStyle(color: Colors.grey.shade600, fontSize: 12),
          ),
        ],
        if (_transcript.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text(
            _copy('Heard: $_transcript', 'سنا گیا: $_transcript'),
            textAlign: TextAlign.center,
            style: TextStyle(color: Colors.grey.shade700, fontSize: 13),
          ),
        ],
      ],
    );
  }

  Widget _manualCompletion() {
    return Column(
      children: [
        const Icon(
          Icons.check_circle_outline,
          color: Color(0xFF059669),
          size: 54,
        ),
        const SizedBox(height: 8),
        Text(
          _copy('Voice details added', 'آواز سے معلومات درج ہو گئیں'),
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 12),
        ..._confirmedAnswers.entries.map(
          (entry) => Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${_fieldLabel(entry.key)}: ',
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                Expanded(child: SelectableText(entry.value)),
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),
        Text(
          widget.isSignup
              ? widget.isWorker
                  ? _copy(
                      'For your security, enter both passwords manually. You will also need to upload the worker documents and payment screenshot on the form.',
                      'سیکیورٹی کے لیے دونوں پاس ورڈ خود لکھیں۔ فارم میں ورکر دستاویزات اور ادائیگی کا اسکرین شاٹ بھی اپ لوڈ کریں۔',
                    )
                  : _copy(
                      'For your security, enter and confirm your password manually, then review and submit the form.',
                      'سیکیورٹی کے لیے پاس ورڈ خود لکھ کر تصدیق کریں، پھر فارم دیکھ کر جمع کروائیں۔',
                    )
              : _copy(
                  'For your security, type your password manually, then continue.',
                  'سیکیورٹی کے لیے پاس ورڈ خود لکھیں، پھر آگے بڑھیں۔',
                ),
          textAlign: TextAlign.center,
          style: TextStyle(color: Colors.grey.shade700, height: 1.45),
        ),
        const SizedBox(height: 20),
        SizedBox(
          width: double.infinity,
          child: FilledButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(_copy('Continue to form', 'فارم پر واپس جائیں')),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final title = widget.isSignup
        ? _copy('Guided sign-up', 'آواز سے رجسٹریشن')
        : _copy('Guided sign-in', 'آواز سے سائن اِن');

    return SafeArea(
      top: false,
      child: Container(
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  const Expanded(child: SizedBox()),
                  Container(
                    width: 42,
                    height: 5,
                    decoration: BoxDecoration(
                      color: Colors.grey.shade300,
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                  const Expanded(child: SizedBox()),
                  IconButton(
                    tooltip: _copy('Close voice form', 'آواز والا فارم بند کریں'),
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
              Text(
                title,
                style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFF0F766E),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                _copy(
                  'I will ask one question at a time and confirm each answer before adding it to the form.',
                  'میں ایک وقت میں ایک سوال پوچھوں گا اور جواب فارم میں شامل کرنے سے پہلے آپ سے تصدیق کروں گا۔',
                ),
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.grey.shade700, height: 1.4),
              ),
              const SizedBox(height: 18),
              if (_error.isNotEmpty) ...[
                Container(
                  width: double.infinity,
                  margin: const EdgeInsets.only(bottom: 14),
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFEF2F2),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    _error,
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Color(0xFFB91C1C), fontSize: 13),
                  ),
                ),
              ],
              if (_stage == _VoiceFormStage.chooseLanguage)
                _languageChoice()
              else if (_stage == _VoiceFormStage.question ||
                  _stage == _VoiceFormStage.confirmation)
                _activeQuestion()
              else if (_stage == _VoiceFormStage.manual)
                _manualCompletion(),
            ],
          ),
        ),
      ),
    );
  }
}
