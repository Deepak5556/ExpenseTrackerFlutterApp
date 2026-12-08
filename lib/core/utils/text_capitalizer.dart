/// Presentation-only text capitalization utilities.
///
/// Formats UI labels, headings, category names, payment methods, dropdown
/// items, and empty states so the first alphabetical character is capitalized
/// without altering underlying stored Google Sheets data, acronyms, emails, or URLs.
abstract final class TextCapitalizer {
  static final RegExp _emailPattern = RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$');
  static final RegExp _urlPattern = RegExp(
    r'^(https?:\/\/|www\.|mailto:|file:\/\/)',
    caseSensitive: false,
  );
  static final RegExp _sheetOrDriveIdPattern = RegExp(
    r'^[A-Za-z0-9_-]{20,}$',
  );
  static final RegExp _leadingLetterPattern = RegExp(r'[A-Za-z]');

  static const Set<String> _preservedTokens = <String>{
    'UPI',
    'ATM',
    'NEFT',
    'IMPS',
    'RTGS',
    'EMI',
    'GST',
    'PAN',
    'OTP',
    'PDF',
    'CSV',
    'API',
    'URL',
    'ID',
    'PIN',
    'SMS',
    'INR',
    'USD',
    'EUR',
    'GBP',
    'AED',
    'SGD',
    'AUD',
    'CAD',
    'JPY',
    'CNY',
    'Google',
    'AdMob',
    'Android',
    'kanakupillai',
  };

  static final Map<String, String> _canonicalByLower = <String, String>{
    for (final token in _preservedTokens) token.toLowerCase(): token,
  };

  /// Formats a UI label using sentence-style first-letter capitalization.
  ///
  /// Preserves leading/trailing whitespace behavior cleanly by trimming only for
  /// format detection, leaves emails/URLs/IDs untouched, preserves known
  /// uppercase acronyms (such as `UPI`, `ATM`, `INR`) and brand names (`Google`,
  /// `AdMob`, `kanakupillai`), and uppercases the first alphabetical character of
  /// normal phrases when lowercase.
  static String sentenceCase(String input) {
    if (input.isEmpty) return input;
    final trimmed = input.trim();
    if (trimmed.isEmpty) return input;
    if (_shouldSkip(trimmed)) return input;

    final firstWordMatch = RegExp(r'^([A-Za-z0-9]+)').firstMatch(trimmed);
    if (firstWordMatch != null) {
      final firstWord = firstWordMatch.group(1)!;
      final canonical = _canonicalByLower[firstWord.toLowerCase()];
      if (canonical != null) {
        if (trimmed == canonical) return canonical;
        // Preserve canonical casing for leading known token like "UPI transfer"
        // or exact brand name "kanakupillai".
        if (firstWord == canonical) return trimmed;
        if (canonical != 'kanakupillai') {
          return canonical + trimmed.substring(firstWord.length);
        }
      }
    }

    final letterMatch = _leadingLetterPattern.firstMatch(trimmed);
    if (letterMatch == null) return input;
    final idx = letterMatch.start;
    final ch = trimmed[idx];
    final upper = ch.toUpperCase();
    if (ch == upper) return trimmed;
    return trimmed.substring(0, idx) + upper + trimmed.substring(idx + 1);
  }

  /// Convenience alias for short UI labels, chips, dropdown values, and category names.
  static String label(String input) => sentenceCase(input);

  static bool _shouldSkip(String trimmed) {
    if (_emailPattern.hasMatch(trimmed)) return true;
    if (_urlPattern.hasMatch(trimmed)) return true;
    if (!trimmed.contains(' ') && _sheetOrDriveIdPattern.hasMatch(trimmed)) {
      return true;
    }
    return false;
  }
}
