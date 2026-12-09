import 'package:flutter_test/flutter_test.dart';
import 'package:service_frontend/services/speech_locale_selector.dart';

void main() {
  group('SpeechLocaleSelector', () {
    test('prefers Pakistani Urdu when multiple Urdu locales are available', () {
      expect(
        SpeechLocaleSelector.select('ur', ['ur-IN', 'en-US', 'ur-PK']),
        'ur-PK',
      );
    });

    test('accepts platform locale IDs with underscores', () {
      expect(SpeechLocaleSelector.select('ur', ['ur_IN', 'ur_PK']), 'ur_PK');
    });

    test('does not silently use English when Urdu is not listed', () {
      expect(
        SpeechLocaleSelector.select('ur', ['en-US', 'en-GB']),
        'ur_PK',
      );
    });

    test('uses English only when English is requested', () {
      expect(
        SpeechLocaleSelector.select('en', ['ur-PK', 'en-GB', 'en-US']),
        'en-US',
      );
    });

    test('uses BCP-47 spelling for browser fallback locales', () {
      expect(
        SpeechLocaleSelector.select('ur', const [], useBcp47Fallback: true),
        'ur-PK',
      );
    });
  });
}
