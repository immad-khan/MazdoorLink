import 'package:flutter_test/flutter_test.dart';
import 'package:service_frontend/services/voice_intent_parser.dart';

void main() {
  group('VoiceIntentParser', () {
    test('understands common customer navigation and service requests', () {
      expect(
        VoiceIntentParser.parse('Can you find me a plumber?', role: 'customer'),
        {'intent': 'find_workers', 'category': 'plumber'},
      );
      expect(
        VoiceIntentParser.parse('Show my visits', role: 'customer')['intent'],
        'navigate_bookings',
      );
      expect(
        VoiceIntentParser.parse('Open settings', role: 'customer')['intent'],
        'navigate_settings',
      );
    });

    test('recognizes supported Urdu service requests', () {
      expect(
        VoiceIntentParser.parse('مجھے الیکٹریشن چاہیے', role: 'customer'),
        {'intent': 'find_workers', 'category': 'electrician'},
      );
    });

    test('understands common Urdu and Roman Urdu voice commands', () {
      expect(
        VoiceIntentParser.parse('مجھے پلمبر چاہیے', role: 'customer'),
        {'intent': 'find_workers', 'category': 'plumber'},
      );
      expect(
        VoiceIntentParser.parse('مجھے الیکٹریشن چاہیے', role: 'customer'),
        {'intent': 'find_workers', 'category': 'electrician'},
      );
      expect(
        VoiceIntentParser.parse('میری بکنگ دکھائیں', role: 'customer')['intent'],
        'navigate_bookings',
      );
      expect(
        VoiceIntentParser.parse('سیٹنگز کھولیں', role: 'customer')['intent'],
        'navigate_settings',
      );
      expect(
        VoiceIntentParser.parse('Mujhe plumber chahiye', role: 'customer'),
        {'intent': 'find_workers', 'category': 'plumber'},
      );
      expect(
        VoiceIntentParser.parse('لاگ ان کریں')['intent'],
        'navigate_login',
      );
    });

    test('routes sign-in and role-specific registration commands', () {
      expect(
        VoiceIntentParser.parse('Open sign in')['intent'],
        'navigate_login',
      );
      expect(
        VoiceIntentParser.parse('I want to work')['intent'],
        'signup_as_worker',
      );
      expect(
        VoiceIntentParser.parse('Register as a customer')['intent'],
        'signup_as_customer',
      );
    });

    test('maps admin voice commands to dashboard tabs', () {
      expect(
        VoiceIntentParser.parse('Show pending worker registrations', role: 'admin')['intent'],
        'show_workers',
      );
      expect(
        VoiceIntentParser.parse('Open complaints', role: 'admin')['intent'],
        'show_complaints',
      );
      expect(
        VoiceIntentParser.parse('Show jobs', role: 'admin')['intent'],
        'show_jobs',
      );
    });

    test('unknown phrases do not trigger an action', () {
      expect(
        VoiceIntentParser.parse('Please do something unusual')['intent'],
        'unknown',
      );
    });
  });
}
