/// Parses and formats Google Sheets URLs and raw spreadsheet IDs safely.
abstract final class SpreadsheetUrlParser {
  static final RegExp _idPattern = RegExp(r'^[A-Za-z0-9_-]{20,120}$');

  /// Extracts a Google Spreadsheet ID from a full Docs/Drive URL or raw ID.
  /// Returns `null` if the input is empty or not a valid Google Sheets reference.
  static String? extractId(String rawInput) {
    final String trimmed = rawInput.trim();
    if (trimmed.isEmpty) return null;

    if (_idPattern.hasMatch(trimmed)) {
      return trimmed;
    }

    final RegExpMatch? docsMatch = RegExp(
      r'docs\.google\.com/spreadsheets/(?:u/\d+/)?d/([A-Za-z0-9_-]{20,120})',
      caseSensitive: false,
    ).firstMatch(trimmed);
    if (docsMatch != null) {
      return docsMatch.group(1);
    }

    final RegExpMatch? genericPathMatch = RegExp(
      r'/spreadsheets/d/([A-Za-z0-9_-]{20,120})',
      caseSensitive: false,
    ).firstMatch(trimmed);
    if (genericPathMatch != null) {
      return genericPathMatch.group(1);
    }

    final Uri? uri = Uri.tryParse(trimmed);
    if (uri != null &&
        uri.hasAuthority &&
        (uri.host.toLowerCase().endsWith('google.com'))) {
      final String? queryId = uri.queryParameters['id'];
      if (queryId != null && _idPattern.hasMatch(queryId.trim())) {
        return queryId.trim();
      }
      final RegExpMatch? driveFileMatch = RegExp(
        r'/file/d/([A-Za-z0-9_-]{20,120})',
      ).firstMatch(uri.path);
      if (driveFileMatch != null) {
        return driveFileMatch.group(1);
      }
    }

    return null;
  }

  /// Masks a long spreadsheet ID for Settings display (`1AbC…xYz9`).
  static String maskId(String? rawId) {
    final String id = (rawId ?? '').trim();
    if (id.isEmpty) return 'Not connected';
    if (id.length <= 10) return id;
    return '${id.substring(0, 4)}…${id.substring(id.length - 4)}';
  }
}
