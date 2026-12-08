import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Centralized inactivity duration after which an unattended session
/// automatically logs the user out on app open or resume.
const Duration inactivityTimeout = Duration(days: 10);

/// Injectable clock provider so inactivity checks can be tested deterministically.
final Provider<DateTime Function()> clockProvider =
    Provider<DateTime Function()>((Ref ref) => DateTime.now);

/// Centralized cache expiration & background refresh policies.
abstract final class CachePolicyConfig {
  /// Centralized 10-day session inactivity timeout.
  static const Duration sessionInactivityTimeout = inactivityTimeout;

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
