import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../app_state.dart';
import '../services/auth_voice_form_registry.dart';
import '../services/voice_assistant_service.dart';
import '../services/voice_text_insertion.dart';
import 'voice_language_selector.dart';

/// Tracks the visible route so the global microphone can sit above the bottom
/// navigation on app pages and stay out of the way of auth page actions.
class VoiceRouteObserver extends NavigatorObserver {
  final ValueNotifier<String?> currentRouteName = ValueNotifier<String?>(null);

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    super.didPush(route, previousRoute);
    currentRouteName.value = route.settings.name;
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    super.didPop(route, previousRoute);
    currentRouteName.value = previousRoute?.settings.name;
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    super.didReplace(newRoute: newRoute, oldRoute: oldRoute);
    if (newRoute != null) currentRouteName.value = newRoute.settings.name;
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    super.didRemove(route, previousRoute);
    if (currentRouteName.value == route.settings.name) {
      currentRouteName.value = previousRoute?.settings.name;
    }
  }
}

/// One microphone entry point is layered over the Navigator, so it is present
/// on welcome, sign-in/sign-up, forms, dialogs, and the signed-in app.
///
/// On sign-in/sign-up pages it starts a guided form conversation. Elsewhere,
/// a focused text input receives dictation; without a focused field it opens the
/// app command assistant.
class VoiceAccessLayer extends StatefulWidget {
  const VoiceAccessLayer({
    super.key,
    required this.child,
    required this.currentRouteName,
    required this.commandSheetBuilder,
    required this.navigatorKey,
    required this.scaffoldMessengerKey,
  });

  final Widget child;
  final ValueListenable<String?> currentRouteName;
  final WidgetBuilder commandSheetBuilder;
  final GlobalKey<NavigatorState> navigatorKey;
  final GlobalKey<ScaffoldMessengerState> scaffoldMessengerKey;

  @override
  State<VoiceAccessLayer> createState() => _VoiceAccessLayerState();
}

class _VoiceAccessLayerState extends State<VoiceAccessLayer> {
  bool _isVoiceSheetOpen = false;
  EditableTextState? _pendingDictationTarget;

  @override
  void initState() {
    super.initState();
    FocusManager.instance.addListener(_handleFocusChange);
  }

  @override
  void dispose() {
    FocusManager.instance.removeListener(_handleFocusChange);
    super.dispose();
  }

  void _handleFocusChange() {
    if (mounted) setState(() {});
  }

  EditableTextState? _focusedEditableText() {
    final focusNode = FocusManager.instance.primaryFocus;
    if (focusNode == null || !focusNode.hasFocus) return null;
    final focusContext = focusNode.context;
    if (focusContext == null) return null;
    try {
      return focusContext.findAncestorStateOfType<EditableTextState>();
    } catch (_) {
      return null;
    }
  }

  bool _isPasswordField(EditableTextState? field) {
    if (field == null) return false;
    return field.widget.obscureText ||
        field.widget.keyboardType == TextInputType.visiblePassword;
  }

  Future<void> _openVoice() async {
    if (_isVoiceSheetOpen) return;

    final routeName = widget.currentRouteName.value;
    final isAuthFormRoute = routeName == '/login' || routeName == '/signup';
    final authFormBuilder = isAuthFormRoute
        ? AuthVoiceFormRegistry.activeSheetBuilder
        : null;
    if (authFormBuilder != null) {
      _pendingDictationTarget = null;
      FocusManager.instance.primaryFocus?.unfocus();
      await _showSheet(builder: authFormBuilder);
      return;
    }

    final target = _pendingDictationTarget ?? _focusedEditableText();
    _pendingDictationTarget = null;
    if (_isPasswordField(target)) {
      final isUrdu = AppScope.of(context).isUrdu;
      _showMessage(
        isUrdu
            ? 'سیکیورٹی کے لیے پاس ورڈ والے خانے میں آواز سے لکھنا بند ہے۔ وائس کمانڈز کے لیے خانے سے باہر ٹیپ کریں۔'
            : 'For your security, voice typing is disabled in password fields. Tap outside the field to use voice commands.',
      );
      return;
    }

    if (target != null && !target.widget.readOnly) {
      final restoreKeyboard = MediaQuery.viewInsetsOf(context).bottom > 0;
      final languageCode = AppScope.of(context).locale.languageCode;
      FocusManager.instance.primaryFocus?.unfocus();
      await _showSheet(
        builder: (_) => VoiceDictationSheet(
          target: target,
          languageCode: languageCode,
          restoreKeyboard: restoreKeyboard,
        ),
      );
      return;
    }

    await _showSheet(builder: widget.commandSheetBuilder);
  }

  Future<void> _showSheet({required WidgetBuilder builder}) async {
    if (!mounted || _isVoiceSheetOpen) return;
    final navigatorContext = widget.navigatorKey.currentState?.overlay?.context;
    if (navigatorContext == null) return;

    setState(() => _isVoiceSheetOpen = true);
    try {
      await showModalBottomSheet<void>(
        context: navigatorContext,
        useRootNavigator: true,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        builder: builder,
      );
    } finally {
      if (mounted) setState(() => _isVoiceSheetOpen = false);
    }
  }

  void _showMessage(String message) {
    widget.scaffoldMessengerKey.currentState?.showSnackBar(
      SnackBar(
        content: Text(message),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final focusedField = _focusedEditableText();
    final isFocusedPassword = _isPasswordField(focusedField);

    return Stack(
      fit: StackFit.expand,
      children: [
        widget.child,
        if (!_isVoiceSheetOpen)
          ValueListenableBuilder<String?>(
            valueListenable: widget.currentRouteName,
            builder: (context, routeName, _) {
              if (routeName == '/worker/voice-navigation') {
                return const SizedBox.shrink();
              }
              final keyboardInset = MediaQuery.viewInsetsOf(context).bottom;
              final isEntryRoute = routeName == null ||
                  routeName == '/' ||
                  routeName == '/login' ||
                  routeName == '/signup' ||
                  routeName == '/admin/login';
              final isAuthRoute = routeName == '/login' ||
                  routeName == '/signup' ||
                  routeName == '/admin/login';
              final hasGuidedAuthForm =
                  (routeName == '/login' || routeName == '/signup') &&
                  AuthVoiceFormRegistry.activeSheetBuilder != null;
              final top = keyboardInset == 0 && isAuthRoute
                  ? MediaQuery.paddingOf(context).top + 4
                  : null;
              final bottom = top != null
                  ? null
                  : keyboardInset > 0
                      ? keyboardInset + 12
                      : isEntryRoute
                          ? 18.0
                          : 108.0;
              final isUrdu = AppScope.of(context).isUrdu;
              final tooltip = isUrdu
                  ? hasGuidedAuthForm
                      ? 'انگریزی یا اردو میں سائن اِن یا رجسٹریشن شروع کریں'
                      : isFocusedPassword
                          ? 'پاس ورڈ کے لیے آواز سے لکھنا بند ہے'
                          : focusedField != null
                              ? 'منتخب خانے میں لکھوانے کے لیے بولیں'
                              : 'ایپ کی کمانڈ بولیں'
                  : hasGuidedAuthForm
                      ? 'Start guided sign-in or sign-up in English or Urdu'
                      : isFocusedPassword
                          ? 'Voice input is disabled for passwords'
                          : focusedField != null
                              ? 'Speak to fill the focused field'
                              : 'Speak a command in English or Urdu';

              return Positioned(
                right: 16,
                top: top,
                bottom: bottom,
                child: SafeArea(
                  top: false,
                  left: false,
                  bottom: false,
                  child: Tooltip(
                    message: tooltip,
                    child: Semantics(
                      button: true,
                      label: tooltip,
                      child: Material(
                        color: const Color(0xFF0D9488),
                        elevation: 8,
                        shape: const CircleBorder(),
                        child: InkWell(
                          customBorder: const CircleBorder(),
                          onTapDown: (_) {
                            _pendingDictationTarget = _focusedEditableText();
                          },
                          onTapCancel: () => _pendingDictationTarget = null,
                          onTap: _openVoice,
                          child: SizedBox(
                            width: 58,
                            height: 58,
                            child: Stack(
                              alignment: Alignment.center,
                              clipBehavior: Clip.none,
                              children: [
                                Icon(
                                  hasGuidedAuthForm
                                      ? Icons.record_voice_over_rounded
                                      : isFocusedPassword
                                          ? Icons.mic_off_rounded
                                          : focusedField != null
                                              ? Icons.keyboard_voice_rounded
                                              : Icons.mic_rounded,
                                  color: Colors.white,
                                  size: 28,
                                ),
                                if (focusedField != null &&
                                    !isFocusedPassword &&
                                    !hasGuidedAuthForm)
                                  Positioned(
                                    right: -1,
                                    bottom: -1,
                                    child: Container(
                                      width: 17,
                                      height: 17,
                                      decoration: BoxDecoration(
                                        color: const Color(0xFFF59E0B),
                                        shape: BoxShape.circle,
                                        border: Border.all(
                                          color: Colors.white,
                                          width: 2,
                                        ),
                                      ),
                                      child: const Icon(
                                        Icons.edit,
                                        color: Colors.white,
                                        size: 9,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
      ],
    );
  }
}

class VoiceDictationSheet extends StatefulWidget {
  const VoiceDictationSheet({
    super.key,
    required this.target,
    required this.languageCode,
    required this.restoreKeyboard,
  });

  final EditableTextState target;
  final String languageCode;
  final bool restoreKeyboard;

  @override
  State<VoiceDictationSheet> createState() => _VoiceDictationSheetState();
}

class _VoiceDictationSheetState extends State<VoiceDictationSheet> {
  final VoiceAssistantService _voiceService = VoiceAssistantService();
  String _transcript = '';
  String _error = '';
  bool _listening = false;
  bool _finishing = false;
  bool _restartingForLanguage = false;
  late String _speechLanguageCode;

  bool get _isUrdu => _speechLanguageCode == 'ur';
  String _copy(String english, String urdu) => _isUrdu ? urdu : english;

  @override
  void initState() {
    super.initState();
    _speechLanguageCode = _voiceService.preferredSpeechLanguageCode(
      widget.languageCode,
    );
    _voiceService.setPreferredSpeechLanguage(_speechLanguageCode);
    WidgetsBinding.instance.addPostFrameCallback((_) => _startListening());
  }

  @override
  void dispose() {
    unawaited(_voiceService.stopListening());
    super.dispose();
  }

  Future<void> _startListening() async {
    if (!mounted || _listening) return;
    setState(() {
      _listening = true;
      _transcript = '';
      _error = '';
      _finishing = false;
    });

    try {
      final localeId = await _voiceService.preferredLocaleId(_speechLanguageCode);
      await _voiceService.startListening(
        locale: localeId,
        onResult: (text) {
          if (mounted) setState(() => _transcript = text);
        },
        onDone: _finishTranscription,
      );
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _listening = false;
        _error = _speechLanguageCode == 'ur'
            ? 'اردو آواز کی شناخت شروع نہیں ہو سکی۔ مائیکروفون کی اجازت اور ڈیوائس میں اردو اسپیچ سپورٹ چیک کریں۔'
            : 'Could not start speech recognition. Allow microphone access and try again.';
      });
    }
  }

  Future<void> _changeSpeechLanguage(String languageCode) async {
    if (!mounted || _finishing || languageCode == _speechLanguageCode) return;
    final restartListening = _listening;
    _restartingForLanguage = true;
    if (restartListening) await _voiceService.stopListening();
    if (!mounted) return;

    _voiceService.setPreferredSpeechLanguage(languageCode);
    AppScope.of(context).setLocale(Locale(languageCode));
    setState(() {
      _speechLanguageCode = languageCode;
      _listening = false;
      _transcript = '';
      _error = '';
      _finishing = false;
    });
    _restartingForLanguage = false;
    await _startListening();
  }

  Future<void> _stopAndFinish() async {
    await _voiceService.stopListening();
    await _finishTranscription();
  }

  Future<void> _finishTranscription() async {
    if (!mounted || _finishing || _restartingForLanguage) return;
    _finishing = true;
    final transcript = _transcript.trim();
    if (transcript.isEmpty) {
      setState(() {
        _listening = false;
        _error = _voiceService.noSpeechHelp(_speechLanguageCode);
      });
      _finishing = false;
      return;
    }

    final target = widget.target;
    if (!target.mounted) {
      setState(() {
        _listening = false;
        _error = _copy(
          'The text field is no longer available. Tap a field and try again.',
          'منتخب خانہ دستیاب نہیں۔ کسی خانے کو منتخب کریں اور دوبارہ کوشش کریں۔',
        );
      });
      _finishing = false;
      return;
    }

    final keyboardType = target.widget.keyboardType;
    final normalized = VoiceTextInsertion.formatForInput(transcript, keyboardType);
    final isStructuredInput = keyboardType == TextInputType.emailAddress ||
        keyboardType == TextInputType.phone ||
        keyboardType == TextInputType.number;
    final updatedValue = VoiceTextInsertion.insert(
      target.textEditingValue,
      normalized,
      addWordSpacing: !isStructuredInput,
    );

    target.userUpdateTextEditingValue(
      updatedValue,
      SelectionChangedCause.keyboard,
    );

    final focusNode = target.widget.focusNode;
    setState(() {
      _listening = false;
      _error = '';
    });
    Navigator.of(context).pop();
    if (widget.restoreKeyboard) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (focusNode.canRequestFocus) focusNode.requestFocus();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final color = const Color(0xFF0D9488);
    return SafeArea(
      top: false,
      child: Container(
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        padding: const EdgeInsets.fromLTRB(24, 18, 24, 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 42,
              height: 5,
              decoration: BoxDecoration(
                color: Colors.grey.shade300,
                borderRadius: BorderRadius.circular(8),
              ),
            ),
            const SizedBox(height: 18),
            Text(
              _copy('Speak to fill this field', 'یہ خانہ پُر کرنے کے لیے بولیں'),
              style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 6),
            Text(
              _speechLanguageCode == 'ur'
                  ? 'اردو میں بولیں۔ آپ کا متن منتخب فیلڈ میں شامل ہو جائے گا۔'
                  : 'Speak in English. Your words will be inserted at the cursor.',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.grey.shade600, height: 1.4),
            ),
            const SizedBox(height: 16),
            VoiceLanguageSelector(
              selectedLanguageCode: _speechLanguageCode,
              onChanged: _changeSpeechLanguage,
            ),
            const SizedBox(height: 20),
            Material(
              color: _listening ? const Color(0xFFDC2626) : color,
              shape: const CircleBorder(),
              elevation: 5,
              child: InkWell(
                customBorder: const CircleBorder(),
                onTap: _listening ? _stopAndFinish : _startListening,
                child: SizedBox(
                  width: 76,
                  height: 76,
                  child: Icon(
                    _listening ? Icons.stop_rounded : Icons.mic_rounded,
                    color: Colors.white,
                    size: 34,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Text(
              _error.isNotEmpty
                  ? _error
                  : _listening
                      ? _copy('Listening… tap to finish', 'سن رہا ہوں… مکمل کرنے کے لیے مائیک دبائیں')
                      : _copy('Tap the microphone to speak again', 'دوبارہ بولنے کے لیے مائیک دبائیں'),
              textAlign: TextAlign.center,
              style: TextStyle(
                color: _error.isNotEmpty ? Colors.red.shade700 : Colors.grey.shade600,
                fontSize: 13,
              ),
            ),
            if (_transcript.isNotEmpty) ...[
              const SizedBox(height: 14),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: const Color(0xFFF0FDFA),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0xFFCCFBF1)),
                ),
                child: Text(
                  _transcript,
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 15, color: Color(0xFF115E59)),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
