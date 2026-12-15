import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:speech_to_text/speech_to_text.dart';
import 'package:flutter_tts/flutter_tts.dart';

import '../app_state.dart';
import '../data/mock_data.dart';
import '../screens/mazdoor_flow.dart';
import 'speech_locale_selector.dart';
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
  String? _preferredSpeechLanguageCode;
  bool _completionSent = true;
  VoidCallback? _activeOnDone;
  Timer? _notListeningTimer;
  String? _lastRecognitionError;

  String? get lastRecognitionError => _lastRecognitionError;

  // Kept for the existing conversational-flow API.
  String _currentFlow = '';
  Map<String, dynamic> _flowData = {};

  bool get isListening => _isListening;

  String preferredSpeechLanguageCode(String appLanguageCode) =>
      _preferredSpeechLanguageCode ??
      (appLanguageCode.toLowerCase().startsWith('ur') ? 'ur' : 'en');

  void setPreferredSpeechLanguage(String languageCode) {
    final normalized = languageCode.toLowerCase();
    if (normalized == 'ur' || normalized == 'en') {
      _preferredSpeechLanguageCode = normalized;
    }
  }

  String noSpeechHelp(String languageCode) {
    final isUrdu = languageCode.toLowerCase().startsWith('ur');
    final error = (_lastRecognitionError ?? '').toLowerCase();
    if (error.contains('permission') || error.contains('not_allowed')) {
      return isUrdu
          ? 'مائیکروفون کی اجازت بند ہے۔ ڈیوائس کی سیٹنگز میں مائیکروفون کی اجازت دیں، پھر دوبارہ کوشش کریں۔'
          : 'Microphone permission is blocked. Allow microphone access in device settings and try again.';
    }
    if (isUrdu) {
      return 'آواز سمجھ نہیں آئی۔ ڈیوائس کی اسپیچ سیٹنگز میں اردو فعال یا ڈاؤن لوڈ کریں، پھر دوبارہ کوشش کریں۔';
    }
    return 'No speech detected. Check microphone permission and try again.';
  }

  Future<bool> initialize() async {
    if (!_sttInitialized) {
      try {
        _sttInitialized = await _stt.initialize(
          onError: (error) {
            _lastRecognitionError = error.errorMsg;
            debugPrint('STT Error: ${error.errorMsg}');
            _finishListening();
          },
          onStatus: (status) {
            debugPrint('STT Status: $status');
            if (status == 'done') {
              _finishListening();
            } else if (status == 'notListening' && _isListening) {
              // Some recognizers emit notListening before their final Urdu
              // result. Give that final result a short chance to arrive first.
              _notListeningTimer?.cancel();
              _notListeningTimer = Timer(
                const Duration(milliseconds: 900),
                _finishListening,
              );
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

  /// Chooses a locale offered by the device recognizer when possible.
  /// Urdu requests never silently fall back to English; if the recognizer does
  /// not list Urdu, explicitly request Pakistani Urdu instead.
  Future<String?> preferredLocaleId(String languageCode) async {
    try {
      if (!_sttInitialized && !await initialize()) {
        return SpeechLocaleSelector.select(
          languageCode,
          const [],
          useBcp47Fallback: kIsWeb,
        );
      }
      final locales = await _stt.locales();
      final selected = SpeechLocaleSelector.select(
        languageCode,
        locales.map((locale) => locale.localeId),
      );
      debugPrint('Speech locale requested=$languageCode selected=$selected');
      return selected;
    } catch (error) {
      debugPrint('Could not read speech locales: $error');
      return SpeechLocaleSelector.select(
        languageCode,
        const [],
        useBcp47Fallback: kIsWeb,
      );
    }
  }

  /// Start listening and deliver partial/final text to [onResult]. [onDone] is
  /// invoked once when recognition completes or the user stops it.
  Future<void> startListening({
    required ValueChanged<String> onResult,
    required VoidCallback onDone,
    String? locale,
  }) async {
    if (_isListening) await stopListening();

    if (!_sttInitialized) {
      final ok = await initialize();
      if (!ok) {
        throw StateError('Speech recognition is unavailable or microphone permission was denied.');
      }
    }

    _notListeningTimer?.cancel();
    _notListeningTimer = null;
    _lastRecognitionError = null;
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
    } catch (_) {
      _finishListening();
      rethrow;
    }
  }

  void _finishListening() {
    _notListeningTimer?.cancel();
    _notListeningTimer = null;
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
  Future<void> speak(String text, {String? language}) =>
      speakAndWait(text, language: language);

  /// Speaks using the chosen speech language and waits for playback to finish.
  /// Guided prompts use this so recognition cannot capture the prompt itself.
  Future<void> speakAndWait(String text, {String? language}) async {
    final languages = language != null
        ? [language]
        : _preferredSpeechLanguageCode == 'ur'
            ? const ['ur-PK', 'ur', 'ur-IN']
            : const ['en-US', 'en-GB', 'en'];
    Object? lastError;
    for (final locale in languages) {
      try {
        final available = await _tts.isLanguageAvailable(locale);
        if (available == null || available == false || available == 0) continue;

        final languageResult = await _tts.setLanguage(locale);
        if (languageResult == false || languageResult == 0) continue;

        await _tts.awaitSpeakCompletion(true);
        try {
          final speakResult = await _tts.speak(text);
          if (speakResult == false || speakResult == 0) {
            throw StateError(
              'The device text-to-speech engine could not speak $locale.',
            );
          }
        } finally {
          try {
            await _tts.awaitSpeakCompletion(false);
          } catch (_) {
            // Some platform TTS engines do not expose this setting.
          }
        }
        return;
      } catch (error) {
        lastError = error;
      }
    }

    if (lastError != null) throw lastError;
    final requested = languages.first;
    throw StateError('No installed text-to-speech voice supports $requested.');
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
    String copy(String english, String urdu) =>
        AppScope.of(context).isUrdu ? urdu : english;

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
        return {
          'response': copy('Taking you to the home screen.', 'آپ کو مرکزی صفحے پر لے جا رہا ہوں۔'),
          'navigated': true,
        };

      case 'navigate_login':
        final controller = AppScope.of(context);
        if (controller.role == null) {
          return {
            'response': copy(
              'Are you signing in as a customer or a worker? Say “sign in as customer” or “sign in as worker”.',
              'آپ کسٹمر کے طور پر لاگ اِن کرنا چاہتے ہیں یا ورکر کے طور پر؟ کہیں: کسٹمر لاگ اِن یا ورکر لاگ اِن۔',
            ),
            'navigated': false,
          };
        }
        Navigator.pushReplacementNamed(context, AppRoutes.login);
        return {
          'response': copy('Opening sign in.', 'لاگ اِن کھول رہا ہوں۔'),
          'navigated': true,
        };

      case 'login_as_worker':
        AppScope.of(context).selectRole(UserRole.worker);
        Navigator.pushReplacementNamed(context, AppRoutes.login);
        return {
          'response': copy('Opening worker sign in.', 'ورکر لاگ اِن کھول رہا ہوں۔'),
          'navigated': true,
        };

      case 'login_as_customer':
        AppScope.of(context).selectRole(UserRole.customer);
        Navigator.pushReplacementNamed(context, AppRoutes.login);
        return {
          'response': copy('Opening customer sign in.', 'کسٹمر لاگ اِن کھول رہا ہوں۔'),
          'navigated': true,
        };

      case 'navigate_signup':
        final controller = AppScope.of(context);
        if (controller.role == null) {
          return {
            'response': copy(
              'Would you like to register as a customer or a worker? Say “sign up as customer” or “sign up as worker”.',
              'آپ کسٹمر کے طور پر رجسٹر ہونا چاہتے ہیں یا ورکر کے طور پر؟ کہیں: کسٹمر بننا یا ورکر بننا۔',
            ),
            'navigated': false,
          };
        }
        Navigator.pushReplacementNamed(context, AppRoutes.signup);
        return {
          'response': copy('Opening sign up.', 'رجسٹریشن کھول رہا ہوں۔'),
          'navigated': true,
        };

      case 'signup_as_worker':
        AppScope.of(context).selectRole(UserRole.worker);
        Navigator.pushReplacementNamed(context, AppRoutes.signup);
        return {
          'response': copy('Opening worker registration.', 'ورکر رجسٹریشن کھول رہا ہوں۔'),
          'navigated': true,
        };

      case 'signup_as_customer':
        AppScope.of(context).selectRole(UserRole.customer);
        Navigator.pushReplacementNamed(context, AppRoutes.signup);
        return {
          'response': copy('Opening customer sign up.', 'کسٹمر رجسٹریشن کھول رہا ہوں۔'),
          'navigated': true,
        };

      case 'navigate_back':
        return {
          'response': copy('Going back.', 'واپس جا رہا ہوں۔'),
          'navigated': false,
          'goBack': true,
        };

      case 'navigate_settings':
        Navigator.pushReplacementNamed(context, AppRoutes.sharedSettings);
        return {
          'response': copy('Opening settings.', 'سیٹنگز کھول رہا ہوں۔'),
          'navigated': true,
        };

      case 'navigate_bookings':
        if (role == UserRole.admin) {
          VoiceCommandRegistry.onAdminTabSelected?.call(2);
          return {
            'response': copy('Opening the admin jobs tab.', 'ایڈمن کے کاموں والا ٹیب کھول رہا ہوں۔'),
            'navigated': false,
          };
        }
        Navigator.pushReplacementNamed(context, AppRoutes.visits);
        return {
          'response': copy('Showing your visits.', 'آپ کی وزٹس دکھا رہا ہوں۔'),
          'navigated': true,
        };

      case 'navigate_chat':
        Navigator.pushReplacementNamed(context, AppRoutes.sharedChat);
        return {
          'response': copy('Opening your chats.', 'آپ کی چیٹس کھول رہا ہوں۔'),
          'navigated': true,
        };

      case 'navigate_earnings':
        if (role == UserRole.worker) {
          Navigator.pushReplacementNamed(context, AppRoutes.workerEarnings);
          return {
            'response': copy('Showing your earnings dashboard.', 'آپ کی آمدنی کا ڈیش بورڈ دکھا رہا ہوں۔'),
            'navigated': true,
          };
        }
        return {
          'response': copy('Earnings is available for workers only.', 'آمدنی صرف ورکر اکاؤنٹ میں دستیاب ہے۔'),
          'navigated': false,
        };

      case 'navigate_profile':
        Navigator.pushReplacementNamed(context, AppRoutes.profileManagement);
        return {
          'response': copy('Opening your profile.', 'آپ کا پروفائل کھول رہا ہوں۔'),
          'navigated': true,
        };

      case 'navigate_support':
        final route = role == UserRole.worker
            ? AppRoutes.workerSupport
            : AppRoutes.customerSupport;
        Navigator.pushReplacementNamed(context, route);
        return {
          'response': copy('Opening support.', 'مدد کا صفحہ کھول رہا ہوں۔'),
          'navigated': true,
        };

      case 'navigate_favorites':
        if (role == UserRole.worker || role == UserRole.admin) {
          return {
            'response': copy(
              'Saved workers are available in customer mode. Switch to your customer account first.',
              'پسندیدہ ورکرز دیکھنے کے لیے کسٹمر موڈ میں جائیں۔ پہلے اپنا کسٹمر اکاؤنٹ منتخب کریں۔',
            ),
            'navigated': false,
          };
        }
        if (FirebaseAuth.instance.currentUser == null) {
          AppScope.of(context).selectRole(UserRole.customer);
          Navigator.pushReplacementNamed(context, AppRoutes.login);
          return {
            'response': copy(
              'Please sign in as a customer to view your favorite workers.',
              'پسندیدہ ورکرز دیکھنے کے لیے پہلے کسٹمر کے طور پر لاگ اِن کریں۔',
            ),
            'navigated': true,
          };
        }
        Navigator.pushReplacement(
          context,
          MaterialPageRoute<void>(
            builder: (_) => const FavoriteWorkersScreen(),
          ),
        );
        return {
          'response': copy('Opening your favorite workers.', 'آپ کے پسندیدہ ورکرز کھول رہا ہوں۔'),
          'navigated': true,
        };

      // Older voice intents also lead to visit-only discovery.
      case 'post_job':
      case 'hire_worker':
      case 'find_workers':
        if (role == null) {
          AppScope.of(context).selectRole(UserRole.customer);
          Navigator.pushReplacementNamed(context, AppRoutes.login);
          return {
            'response': copy(
              'Please sign in as a customer before requesting a visit.',
              'معائنے کی درخواست سے پہلے کسٹمر کے طور پر لاگ اِن کریں۔',
            ),
            'navigated': true,
          };
        }
        if (role != UserRole.customer) {
          return {
            'response': copy('Switch to customer mode to request a visit.', 'معائنے کی درخواست کے لیے کسٹمر موڈ میں جائیں۔'),
            'navigated': false,
          };
        }
        final trade = serviceCategoryFor(category);
        if (trade == null) {
          Navigator.pushReplacementNamed(context, AppRoutes.customerHome);
          return {
            'response': copy(
              'Choose a plumber or electrician to request a visit.',
              'معائنہ مانگنے کے لیے پلمبر یا الیکٹریشن منتخب کریں۔',
            ),
            'navigated': true,
          };
        }
        Navigator.pushReplacementNamed(
          context,
          AppRoutes.workerDirectory,
          arguments: trade.key,
        );
        return {
          'response': copy(
            'Showing online ${trade.en.toLowerCase()} profiles within 10 km. Every visit costs Rs. 500.',
            '10 کلومیٹر کے اندر آن لائن ${trade.ur} دکھا رہا ہوں۔ ہر معائنے کی فیس 500 روپے ہے۔',
          ),
          'navigated': true,
        };

      case 'check_price':
        return {
          'response': copy(
            'Every inspection visit has a fixed fee of Rs. 500.',
            'ہر معائنے کی مقررہ فیس 500 روپے ہے۔',
          ),
          'navigated': false,
        };

      case 'track_worker':
        Navigator.pushReplacementNamed(context, AppRoutes.visits);
        return {
          'response': copy('Showing your visit status.', 'آپ کی وزٹ کی صورتحال دکھا رہا ہوں۔'),
          'navigated': true,
        };

      case 'view_notifications':
        Navigator.pushReplacementNamed(context, AppRoutes.notificationPreferences);
        return {
          'response': copy('Opening notification preferences.', 'نوٹیفکیشن کی ترجیحات کھول رہا ہوں۔'),
          'navigated': true,
        };

      case 'view_privacy':
        Navigator.pushReplacementNamed(context, AppRoutes.privacySettings);
        return {
          'response': copy('Opening privacy settings.', 'رازداری کی سیٹنگز کھول رہا ہوں۔'),
          'navigated': true,
        };

      // ── Language ──────────────────────────
      case 'change_language':
        final lang = intent['language'] as String? ?? '';
        final controller = AppScope.of(context);
        final languageCode = lang == 'urdu' ? 'ur' : 'en';
        controller.setLocale(Locale(languageCode));
        setPreferredSpeechLanguage(languageCode);
        return {
          'response': languageCode == 'ur'
              ? 'زبان اردو کر دی گئی ہے۔'
              : 'Language switched to English.',
          'navigated': false,
        };

      // ── Logout ────────────────────────────
      case 'logout':
        return {
          'response': copy(
            'For your security, open Settings and tap Log out to confirm.',
            'سیکیورٹی کے لیے سیٹنگز کھولیں اور لاگ آؤٹ کی تصدیق کریں۔',
          ),
          'navigated': false,
        };

      // ── Admin Intents ─────────────────────
      case 'show_workers':
        return {
          'response': copy('Switching to worker registrations tab.', 'ورکر رجسٹریشن والا ٹیب کھول رہا ہوں۔'),
          'navigated': false,
          'adminTab': 1,
        };

      case 'show_complaints':
        return {
          'response': copy('Switching to complaints tab.', 'شکایات والا ٹیب کھول رہا ہوں۔'),
          'navigated': false,
          'adminTab': 3,
        };

      case 'show_jobs':
        return {
          'response': copy('Switching to jobs tab.', 'کاموں والا ٹیب کھول رہا ہوں۔'),
          'navigated': false,
          'adminTab': 2,
        };

      case 'show_stats':
        return {
          'response': copy('Opening platform statistics.', 'پلیٹ فارم کے اعداد و شمار کھول رہا ہوں۔'),
          'navigated': false,
          'adminTab': 0,
          'openStats': true,
        };

      case 'show_help':
        return {
          'response': copy(
            'Try: “show favorite workers”, “show visits”, “find a plumber”, “login as worker”, “open settings”, or “change language to Urdu”.',
            'کہیں: پسندیدہ ورکرز دکھائیں، میری وزٹس دکھائیں، پلمبر تلاش کریں، ورکر لاگ اِن، سیٹنگز کھولیں، یا زبان اردو کریں۔',
          ),
          'navigated': false,
        };

      // ── Unknown ───────────────────────────
      case 'unknown':
      default:
        return {
          'response': copy(
            'I did not understand that command. Try “show favorite workers”, “show visits”, or “login as worker”.',
            'یہ کمانڈ سمجھ نہیں آئی۔ کہیں: پسندیدہ ورکرز دکھائیں، میری وزٹس دکھائیں، یا ورکر لاگ اِن۔',
          ),
          'navigated': false,
        };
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
