/// Centralized cache expiration & background refresh policies.
abstract final class CachePolicyConfig {
  /// Dashboard summary triggers background refresh after 2 minutes.
  static const Duration dashboardRefreshInterval = Duration(minutes: 2);

  /// Transaction list triggers background refresh after 5 minutes.
  static const Duration transactionsRefreshInterval = Duration(minutes: 5);

  /// Categories list triggers background refresh after 30 minutes.
  static const Duration categoriesRefreshInterval = Duration(minutes: 30);

  /// Analytics triggers background refresh after 5 minutes or on transaction edits.
  static const Duration analyticsRefreshInterval = Duration(minutes: 5);

  /// Current local cache format version.
  static const int cacheFormatVersion = 1;
}
