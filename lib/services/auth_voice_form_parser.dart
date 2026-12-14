/// Parses the short, structured answers used by the guided sign-in/sign-up
/// voice flow. The actual answers stay in the app and are never sent to an
/// intent or language-model service.
enum AuthVoiceFormField {
  fullName,
  email,
  mobile,
  cnic,
  loginId,
  workerCategory,
}

enum VoiceConfirmation { yes, no, unknown }

class AuthVoiceFormParser {
  AuthVoiceFormParser._();

  static final RegExp _emailPattern = RegExp(
    r"^[A-Za-z0-9.!#$%&'*+/=?^_`{|}~-]+@(?:[A-Za-z0-9](?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?\.)+[A-Za-z]{2,}$",
  );

  static String? parseLanguage(String transcript) {
    final text = transcript.toLowerCase();
    if (text.contains('اردو') || RegExp(r'\burdu\b|\burdo\b').hasMatch(text)) {
      return 'ur';
    }
    if (text.contains('انگریزی') ||
        text.contains('انگلش') ||
        RegExp(r'\benglish\b|\binglish\b').hasMatch(text)) {
      return 'en';
    }
    return null;
  }

  static VoiceConfirmation parseConfirmation(String transcript) {
    final text = transcript.toLowerCase().trim();
    const noPhrases = [
      'no',
      'wrong',
      'incorrect',
      'change',
      'again',
      "don't",
      'not correct',
      'نہیں',
      'غلط',
      'دوبارہ',
      'تبدیل',
    ];
    if (noPhrases.any((phrase) => _containsPhrase(text, phrase))) {
      return VoiceConfirmation.no;
    }

    const yesPhrases = [
      'yes',
      'correct',
      'right',
      'confirm',
      'okay',
      'ok',
      'ہاں',
      'جی',
      'صحیح',
      'درست',
      'ٹھیک',
      'بالکل',
    ];
    if (yesPhrases.any((phrase) => _containsPhrase(text, phrase))) {
      return VoiceConfirmation.yes;
    }
    return VoiceConfirmation.unknown;
  }

  static bool _containsPhrase(String text, String phrase) {
    final containsUrdu = RegExp(r'[\u0600-\u06FF]').hasMatch(phrase);
    if (containsUrdu) return text.contains(phrase);
    return RegExp(r'\b' + RegExp.escape(phrase) + r'\b').hasMatch(text);
  }

  static String normalize(AuthVoiceFormField field, String transcript) {
    final text = transcript.trim();
    return switch (field) {
      AuthVoiceFormField.fullName => text,
      AuthVoiceFormField.email => _normalizeEmail(text),
      AuthVoiceFormField.mobile => _normalizeMobile(text),
      AuthVoiceFormField.cnic => _spokenDigits(text),
      AuthVoiceFormField.loginId => _normalizeLoginId(text),
      AuthVoiceFormField.workerCategory => _normalizeCategory(text),
    };
  }

  static bool isValid(AuthVoiceFormField field, String value) {
    return switch (field) {
      AuthVoiceFormField.fullName => value.trim().isNotEmpty,
      AuthVoiceFormField.email => _emailPattern.hasMatch(value.trim()),
      AuthVoiceFormField.mobile => RegExp(r'^\d{10}$').hasMatch(value),
      AuthVoiceFormField.cnic => RegExp(r'^\d{13}$').hasMatch(value),
      AuthVoiceFormField.loginId => _emailPattern.hasMatch(value.trim()) ||
          RegExp(r'^\d{10,13}$').hasMatch(value),
      AuthVoiceFormField.workerCategory =>
        value == 'Plumber' || value == 'Electrician',
    };
  }

  static String _normalizeLoginId(String transcript) {
    final email = _normalizeEmail(transcript);
    if (email.contains('@')) return email;

    final mobile = _normalizeMobile(transcript);
    if (RegExp(r'^\d{10,13}$').hasMatch(mobile)) return mobile;
    return transcript.trim();
  }

  static String _normalizeEmail(String transcript) {
    var value = transcript.trim().toLowerCase();
    value = value.replaceAll(
      RegExp(r'\s+(?:ایٹ دی ریٹ|at|ایٹ)\s+', caseSensitive: false),
      '@',
    );
    value = value.replaceAll(
      RegExp(r'\s+(?:dot|ڈاٹ|نقطہ)\s+', caseSensitive: false),
      '.',
    );
    value = value.replaceAll(
      RegExp(
        r'\s+(?:under\s*score|underscore|انڈر\s*سکور)\s+',
        caseSensitive: false,
      ),
      '_',
    );
    value = value.replaceAll(
      RegExp(r'\s+(?:dash|hyphen|ڈیش|ہائفن)\s+', caseSensitive: false),
      '-',
    );
    return value.replaceAll(RegExp(r'\s+'), '');
  }

  static String _normalizeMobile(String transcript) {
    var digits = _spokenDigits(transcript);
    if (digits.startsWith('0092') && digits.length > 10) {
      digits = digits.substring(4);
    } else if (digits.startsWith('92') && digits.length > 10) {
      digits = digits.substring(2);
    }
    if (digits.startsWith('0') && digits.length == 11) {
      digits = digits.substring(1);
    }
    return digits;
  }

  static String _spokenDigits(String transcript) {
    const spokenDigits = <String, String>{
      'zero': '0',
      'oh': '0',
      'one': '1',
      'two': '2',
      'three': '3',
      'four': '4',
      'five': '5',
      'six': '6',
      'seven': '7',
      'eight': '8',
      'nine': '9',
      'صفر': '0',
      'زیرو': '0',
      'ایک': '1',
      'دو': '2',
      'تین': '3',
      'چار': '4',
      'پانچ': '5',
      'چھ': '6',
      'سات': '7',
      'آٹھ': '8',
      'آٹھ': '8',
      'نو': '9',
    };
    const localizedDigits = <String, String>{
      '۰': '0',
      '۱': '1',
      '۲': '2',
      '۳': '3',
      '۴': '4',
      '۵': '5',
      '۶': '6',
      '۷': '7',
      '۸': '8',
      '۹': '9',
      '٠': '0',
      '١': '1',
      '٢': '2',
      '٣': '3',
      '٤': '4',
      '٥': '5',
      '٦': '6',
      '٧': '7',
      '٨': '8',
      '٩': '9',
    };

    final output = StringBuffer();
    final words = transcript
        .toLowerCase()
        .replaceAll(RegExp(r'[-,،;؛]+'), ' ')
        .split(RegExp(r'\s+'));
    for (final word in words) {
      final spoken = spokenDigits[word];
      if (spoken != null) {
        output.write(spoken);
        continue;
      }

      var numericPart = word;
      for (final entry in localizedDigits.entries) {
        numericPart = numericPart.replaceAll(entry.key, entry.value);
      }
      final digits = numericPart.replaceAll(RegExp(r'\D'), '');
      if (digits.isNotEmpty) output.write(digits);
    }
    return output.toString();
  }

  static String _normalizeCategory(String transcript) {
    final text = transcript.toLowerCase();
    if (text.contains('plumber') ||
        text.contains('plumbing') ||
        text.contains('پلمبر') ||
        text.contains('پلمبنگ')) {
      return 'Plumber';
    }
    if (text.contains('electrician') ||
        text.contains('electric') ||
        text.contains('الیکٹریشن')) {
      return 'Electrician';
    }
    return transcript.trim();
  }
}
