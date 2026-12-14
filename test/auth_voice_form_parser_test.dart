import 'package:flutter_test/flutter_test.dart';
import 'package:service_frontend/services/auth_voice_form_parser.dart';

void main() {
  group('AuthVoiceFormParser', () {
    test('recognizes English and Urdu language choices', () {
      expect(AuthVoiceFormParser.parseLanguage('Please use Urdu'), 'ur');
      expect(AuthVoiceFormParser.parseLanguage('اردو میں بات کریں'), 'ur');
      expect(AuthVoiceFormParser.parseLanguage('English please'), 'en');
      expect(AuthVoiceFormParser.parseLanguage('انگریزی'), 'en');
    });

    test('normalizes spoken English and Urdu email punctuation', () {
      expect(
        AuthVoiceFormParser.normalize(
          AuthVoiceFormField.email,
          'Sara dot Khan at example dot com',
        ),
        'sara.khan@example.com',
      );
      expect(
        AuthVoiceFormParser.normalize(
          AuthVoiceFormField.email,
          'علی ایٹ example ڈاٹ com',
        ),
        'علی@example.com',
      );
      expect(
        AuthVoiceFormParser.normalize(
          AuthVoiceFormField.email,
          'علی ایٹ دی ریٹ example ڈاٹ com',
        ),
        'علی@example.com',
      );
    });

    test('normalizes Pakistan mobile numbers spoken digit by digit', () {
      expect(
        AuthVoiceFormParser.normalize(
          AuthVoiceFormField.mobile,
          'zero three zero zero one two three four five six seven',
        ),
        '3001234567',
      );
      expect(
        AuthVoiceFormParser.normalize(
          AuthVoiceFormField.mobile,
          '۰۳۰۰۱۲۳۴۵۶۷',
        ),
        '3001234567',
      );
    });

    test('normalizes and validates sign-in email or phone numbers', () {
      final email = AuthVoiceFormParser.normalize(
        AuthVoiceFormField.loginId,
        'user at example dot com',
      );
      expect(email, 'user@example.com');
      expect(AuthVoiceFormParser.isValid(AuthVoiceFormField.loginId, email), isTrue);

      final mobile = AuthVoiceFormParser.normalize(
        AuthVoiceFormField.loginId,
        'zero three zero zero one two three four five six seven',
      );
      expect(mobile, '3001234567');
      expect(AuthVoiceFormParser.isValid(AuthVoiceFormField.loginId, mobile), isTrue);
      expect(
        AuthVoiceFormParser.isValid(AuthVoiceFormField.loginId, 'not-an-id'),
        isFalse,
      );
    });

    test('recognizes worker categories and yes/no confirmations', () {
      expect(
        AuthVoiceFormParser.normalize(
          AuthVoiceFormField.workerCategory,
          'الیکٹریشن',
        ),
        'Electrician',
      );
      expect(
        AuthVoiceFormParser.parseConfirmation('جی ہاں، درست ہے'),
        VoiceConfirmation.yes,
      );
      expect(
        AuthVoiceFormParser.parseConfirmation('No, say it again'),
        VoiceConfirmation.no,
      );
      expect(
        AuthVoiceFormParser.parseConfirmation('نہیں، دوبارہ کہیں'),
        VoiceConfirmation.no,
      );
      expect(
        AuthVoiceFormParser.parseConfirmation('I am not sure'),
        VoiceConfirmation.unknown,
      );
    });
  });
}
