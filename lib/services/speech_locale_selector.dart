/// Chooses a speech-recognition locale without silently changing languages.
///
/// Android and iOS commonly expose locale IDs with underscores (for example,
/// `ur_PK`), while browsers often use hyphens (`ur-PK`). Both are accepted.
class SpeechLocaleSelector {
  const SpeechLocaleSelector._();

  static String? select(
    String requestedLanguageCode,
    Iterable<String> available, {
    bool useBcp47Fallback = false,
  }) {
    final requested = _normalize(requestedLanguageCode).split('_').first;
    final matching = available
        .where((localeId) => _matchesLanguage(localeId, requested))
        .toList();

    if (matching.isNotEmpty) {
      matching.sort((a, b) => _rank(a, requested).compareTo(_rank(b, requested)));
      return matching.first;
    }

    // If the platform doesn't report Urdu in its locale list, still ask the
    // recognizer for Pakistani Urdu. Never fall back to English for Urdu input.
    return switch (requested) {
      'ur' => useBcp47Fallback ? 'ur-PK' : 'ur_PK',
      'en' => useBcp47Fallback ? 'en-US' : 'en_US',
      _ => null,
    };
  }

  static bool _matchesLanguage(String localeId, String languageCode) {
    final normalized = _normalize(localeId);
    return normalized == languageCode || normalized.startsWith('${languageCode}_');
  }

  static int _rank(String localeId, String languageCode) {
    final normalized = _normalize(localeId);
    if (languageCode == 'ur') {
      if (normalized == 'ur_pk') return 0;
      if (normalized.startsWith('ur_pk_')) return 1;
      if (normalized == 'ur') return 2;
      return 3;
    }
    if (languageCode == 'en') {
      if (normalized == 'en_us') return 0;
      if (normalized == 'en') return 1;
      return 2;
    }
    return normalized == languageCode ? 0 : 1;
  }

  static String _normalize(String value) =>
      value.trim().toLowerCase().replaceAll('-', '_');
}
