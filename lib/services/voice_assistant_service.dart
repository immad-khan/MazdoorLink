import 'package:flutter/material.dart';
import 'package:speech_to_text/speech_to_text.dart';
import 'package:flutter_tts/flutter_tts.dart';

import '../app_state.dart';
import '../data/mock_data.dart';
import '../screens/mazdoor_flow.dart';
import 'voice_intent_parser.dart';

// ─────────────────────────────────────────────
// Local-first voice assistant — platform STT + deterministic intents + TTS
// ─────────────────────────────────────────────

/// Small bridge for UI actions that belong to a long-lived dashboard state.
class VoiceCommandRegistry {
  static ValueChanged<int>? onAdminTabSelected;
}

class VoiceAssistantService {
  static final VoiceAssistantService _instance = VoiceAssistantService._();
  factory VoiceAssistantService() => _instance;
  VoiceAssistantService._();

  final SpeechToText _stt = SpeechToText();
  final FlutterTts _tts = FlutterTts();
  bool _sttInitialized = false;
  bool _isListening = false;
  bool _completionSent = true;
  VoidCallback? _activeOnDone;

  // Kept for the existing conversational-flow API.
  String _currentFlow = '';
  Map<String, dynamic> _flowData = {};

  bool get isListening => _isListening;

  Future<bool> initialize() async {
    if (!_sttInitialized) {
      try {
        _sttInitialized = await _stt.initialize(
          onError: (error) {
            debugPrint('STT Error: ${error.errorMsg}');
            _finishListening();
          },
          onStatus: (status) {
            debugPrint('STT Status: $status');
            if (status == 'done' || status == 'notListening') {
              _finishListening();
            }
          },
        );
      } catch (error) {
        debugPrint('STT initialization failed: $error');
        _sttInitialized = false;
      }
    }

    try {
      await _tts.setLanguage('en-US');
      await _tts.setSpeechRate(0.5);
      await _tts.setVolume(1.0);
      await _tts.setPitch(1.0);
    } catch (error) {
      debugPrint('TTS initialization failed: $error');
    }

    return _sttInitialized;
  }

  /// Returns a locale actually offered by the device speech recognizer when
  /// possible. A null result asks the platform to use its default locale.
  Future<String?> preferredLocaleId(String languageCode) async {
    if (!_sttInitialized && !await initialize()) return null;
    try {
      final locales = await _stt.locales();
      final prefix = languageCode.toLowerCase();
      for (final locale in locales) {
        final normalized = locale.localeId.toLowerCase().replaceAll('-', '_');
        if (normalized == prefix || normalized.startsWith('${prefix}_')) {
          return locale.localeId;
        }
      }
      if (prefix != 'en') {
        for (final locale in locales) {
          final normalized = locale.localeId.toLowerCase().replaceAll('-', '_');
          if (normalized == 'en' || normalized.startsWith('en_')) {
            return locale.localeId;
          }
        }
      }
    } catch (error) {
      debugPrint('Could not read speech locales: $error');
    }
    return null;
  }

  /// Start listening and deliver partial/final text to [onResult]. [onDone] is
  /// invoked once when recognition completes or the user stops it.
  Future<void> startListening({
    required ValueChanged<String> onResult,
    required VoidCallback onDone,
    String? locale = 'en_US',
  }) async {
    if (_isListening) await stopListening();

    if (!_sttInitialized) {
      final ok = await initialize();
      if (!ok) {
        throw StateError('Speech recognition is unavailable or microphone permission was denied.');
      }
    }

    _activeOnDone = onDone;
    _completionSent = false;
    _isListening = true;
    try {
      await _stt.listen(
        onResult: (result) {
          onResult(result.recognizedWords);
          if (result.finalResult) _finishListening();
        },
        localeId: locale,
        listenFor: const Duration(seconds: 30),
        pauseFor: const Duration(seconds: 5),
        listenOptions: SpeechListenOptions(
          partialResults: true,
          cancelOnError: true,
        ),
      );
    } catch (error) {
      _finishListening();
      rethrow;
    }
  }

  void _finishListening() {
    _isListening = false;
    if (_completionSent) return;
    _completionSent = true;
    final callback = _activeOnDone;
    _activeOnDone = null;
    callback?.call();
  }

  Future<void> stopListening() async {
    if (!_sttInitialized) return;
    try {
      await _stt.stop();
    } catch (error) {
      debugPrint('Could not stop speech recognition: $error');
    } finally {
      _finishListening();
    }
  }

  // ── Speak ──────────────────────────────────
  Future<void> speak(String text, {String language = 'en-US'}) async {
    await _tts.setLanguage(language);
    await _tts.speak(text);
  }

  Future<void> stopSpeaking() async {
    await _tts.stop();
  }

  // ── Parse intents locally ──────────────────
  /// Common commands are resolved on-device. No LLM, custom training, or API
  /// key is needed, and recognized speech is not sent to an intent service.
  Future<Map<String, dynamic>> parseIntent(String userText, {UserRole? role}) async {
    final roleName = switch (role) {
      UserRole.customer => 'customer',
      UserRole.worker => 'worker',
      UserRole.admin => 'admin',
      _ => 'unknown',
    };
    return VoiceIntentParser.parse(userText, role: roleName);
  }

  // ── Action Engine ──────────────────────────
  /// Execute the parsed intent and return a response string for TTS.
  /// Returns a map with 'response' (String for TTS) and 'navigated' (bool).
  Map<String, dynamic> executeIntent({
    required BuildContext context,
    required Map<String, dynamic> intent,
    required UserRole? role,
  }) {
    final intentType = intent['intent'] as String? ?? 'unknown';
    final category = intent['category'] as String?;

    switch (intentType) {
      // ── Navigation Intents ───────────────
      case 'navigate_home':
        final route = switch (role) {
          UserRole.worker => AppRoutes.workerDashboard,
          UserRole.admin => AppRoutes.adminDashboard,
          UserRole.customer => AppRoutes.customerHome,
          null => AppRoutes.welcome,
        };
        Navigator.pushReplacementNamed(context, route);
        return {'response': 'Taking you to the home screen.', 'navigated': true};

      case 'navigate_login':
        final controller = AppScope.of(context);
        if (controller.role == null) controller.selectRole(UserRole.customer);
        Navigator.pushReplacementNamed(context, AppRoutes.login);
        return {'response': 'Opening sign in.', 'navigated': true};

      case 'login_as_worker':
        AppScope.of(context).selectRole(UserRole.worker);
        Navigator.pushReplacementNamed(context, AppRoutes.login);
        return {'response': 'Opening worker sign in.', 'navigated': true};

      case 'login_as_customer':
        AppScope.of(context).selectRole(UserRole.customer);
        Navigator.pushReplacementNamed(context, AppRoutes.login);
        return {'response': 'Opening customer sign in.', 'navigated': true};

      case 'navigate_signup':
        final controller = AppScope.of(context);
        if (controller.role == null) controller.selectRole(UserRole.customer);
        Navigator.pushReplacementNamed(context, AppRoutes.signup);
        return {'response': 'Opening sign up.', 'navigated': true};

      case 'signup_as_worker':
        AppScope.of(context).selectRole(UserRole.worker);
        Navigator.pushReplacementNamed(context, AppRoutes.signup);
        return {'response': 'Opening worker registration.', 'navigated': true};

      case 'signup_as_customer':
        AppScope.of(context).selectRole(UserRole.customer);
        Navigator.pushReplacementNamed(context, AppRoutes.signup);
        return {'response': 'Opening customer sign up.', 'navigated': true};

      case 'navigate_back':
        if (Navigator.of(context).canPop()) {
          Navigator.of(context).pop();
          return {'response': 'Going back.', 'navigated': true};
        }
        return {'response': 'There is no previous page to return to.', 'navigated': false};

      case 'navigate_settings':
        Navigator.pushReplacementNamed(context, AppRoutes.sharedSettings);
        return {'response': 'Opening settings.', 'navigated': true};

      case 'navigate_bookings':
        if (role == UserRole.admin) {
          VoiceCommandRegistry.onAdminTabSelected?.call(2);
          return {'response': 'Opening the admin jobs tab.', 'navigated': false};
        }
        if (role == UserRole.worker) {
          Navigator.pushNamed(context, AppRoutes.visits);
        } else {
          Navigator.pushReplacementNamed(context, AppRoutes.visits);
        }
        return {'response': 'Showing your visits.', 'navigated': true};

      case 'navigate_chat':
        Navigator.pushReplacementNamed(context, AppRoutes.sharedChat);
        return {'response': 'Opening your chats.', 'navigated': true};

      case 'navigate_earnings':
        if (role == UserRole.worker) {
          Navigator.pushReplacementNamed(context, AppRoutes.workerEarnings);
          return {'response': 'Showing your earnings dashboard.', 'navigated': true};
        }
        return {
          'response': 'Earnings is available for workers only.',
          'navigated': false
        };

      case 'navigate_profile':
        Navigator.pushNamed(context, AppRoutes.profileManagement);
        return {'response': 'Opening your profile.', 'navigated': true};

      case 'navigate_support':
        final route = role == UserRole.worker
            ? AppRoutes.workerSupport
            : AppRoutes.customerSupport;
        Navigator.pushNamed(context, route);
        return {'response': 'Opening support.', 'navigated': true};

      // Older voice intents also lead to visit-only discovery.
      case 'post_job':
      case 'hire_worker':
      case 'find_workers':
        if (role == null) {
          AppScope.of(context).selectRole(UserRole.customer);
          Navigator.pushReplacementNamed(context, AppRoutes.login);
          return {
            'response': 'Please sign in as a customer before requesting a visit.',
            'navigated': true,
          };
        }
        if (role != UserRole.customer) {
          return {'response': 'Switch to customer mode to request a visit.', 'navigated': false};
        }
        final trade = serviceCategoryFor(category);
        if (trade == null) {
          Navigator.pushReplacementNamed(context, AppRoutes.customerHome);
          return {'response': 'Choose a plumber or electrician to request a visit.', 'navigated': true};
        }
        Navigator.pushNamed(context, AppRoutes.workerDirectory, arguments: trade.key);
        return {
          'response': 'Showing online ${trade.en.toLowerCase()} profiles within 10 km. Every visit costs Rs. 500.',
          'navigated': true,
        };

      case 'check_price':
        return {
          'response': 'Every inspection visit has a fixed fee of Rs. 500.',
          'navigated': false,
        };

      case 'track_worker':
        Navigator.pushNamed(context, AppRoutes.visits);
        return {'response': 'Showing your visit status.', 'navigated': true};

      case 'view_notifications':
        Navigator.pushNamed(context, AppRoutes.notificationPreferences);
        return {
          'response': 'Opening notification preferences.',
          'navigated': true
        };

      case 'view_privacy':
        Navigator.pushNamed(context, AppRoutes.privacySettings);
        return {
          'response': 'Opening privacy settings.',
          'navigated': true
        };

      // ── Language ──────────────────────────
      case 'change_language':
        final lang = intent['language'] as String? ?? '';
        final controller = AppScope.of(context);
        if (lang == 'urdu') {
          controller.setLocale(const Locale('ur'));
          return {
            'response': 'Language switched to Urdu.',
            'navigated': false
          };
        } else {
          controller.setLocale(const Locale('en'));
          return {
            'response': 'Language switched to English.',
            'navigated': false
          };
        }

      // ── Logout ────────────────────────────
      case 'logout':
        return {
          'response': 'Are you sure you want to logout? Use the settings page to confirm.',
          'navigated': false
        };

      // ── Admin Intents ─────────────────────
      case 'show_workers':
        return {
          'response': 'Switching to worker registrations tab.',
          'navigated': false,
          'adminTab': 1
        };

      case 'show_complaints':
        return {
          'response': 'Switching to complaints tab.',
          'navigated': false,
          'adminTab': 3
        };

      case 'show_jobs':
        return {
          'response': 'Switching to jobs tab.',
          'navigated': false,
          'adminTab': 2
        };

      case 'show_stats':
        return {
          'response': 'Opening platform statistics.',
          'navigated': false,
          'adminTab': 0,
          'openStats': true
        };

      case 'show_help':
        return {
          'response': 'Try: open home, open visits, find a plumber, show earnings, open chat, open settings, change language, or sign in.',
          'navigated': false,
        };

      // ── Unknown ───────────────────────────
      case 'unknown':
      default:
        final message = intent['message'] as String? ??
            'Sorry, I didn\'t understand that. Try saying "find a plumber" or "show visits".';
        return {'response': message, 'navigated': false};
    }
  }

  // ── Flow State ────────────────────────────
  void resetFlow() {
    _currentFlow = '';
    _flowData = {};
  }

  String get currentFlow => _currentFlow;
  Map<String, dynamic> get flowData => _flowData;

  // ── Dispose ───────────────────────────────
  void dispose() {
    _stt.stop();
    _tts.stop();
  }
}
