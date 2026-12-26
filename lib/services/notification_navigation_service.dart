import 'dart:async';
import 'dart:collection';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../features/authentication/auth_controller.dart';
import '../features/authentication/auth_state.dart';
import '../routing/back_navigation_coordinator.dart';

/// Event emitted when a user taps an OS notification (either at cold launch
/// or while the single MainActivity instance is foregrounded/resumed).
class NotificationTapSignal {
  const NotificationTapSignal({
    this.notificationId,
    this.payload,
    this.actionId,
    this.fromLaunchDetails = false,
  });

  final int? notificationId;
  final String? payload;
  final String? actionId;
  final bool fromLaunchDetails;
}

/// Validated notification payload schema supporting both structured JSON
/// (`notification_id`, `notification_type`, `destination`, `created_at`)
/// and legacy `reminder:<slot>:<dayIndex>` strings.
class NotificationPayload {
  const NotificationPayload({
    required this.notificationId,
    required this.notificationType,
    required this.destination,
    this.createdAt,
    this.expiresAt,
    this.isExpired = false,
  });

  final String notificationId;
  final String notificationType;
  final String destination;
  final DateTime? createdAt;
  final DateTime? expiresAt;
  final bool isExpired;

  static const Set<String> _supportedShellPaths = <String>{
    '/home',
    '/journal',
    '/add',
    '/analytics',
    '/settings',
  };

  static const Set<String> _supportedSecondaryPaths = <String>{
    '/reports',
    '/notifications',
    '/categories',
    '/budgets',
    '/people',
    '/splits',
    '/profile',
    '/appearance',
    '/pdf-reports',
    '/salary',
    '/account-settings',
    '/paid-by',
    '/paid-for',
  };

  static bool isSupportedRoute(String uriText) {
    final Uri? parsed = Uri.tryParse(uriText.trim());
    if (parsed == null) return false;
    final String path = parsed.path;
    return _supportedShellPaths.contains(path) ||
        _supportedSecondaryPaths.contains(path);
  }

  static bool isShellRoute(String uriText) {
    final Uri? parsed = Uri.tryParse(uriText.trim());
    return parsed != null && _supportedShellPaths.contains(parsed.path);
  }

  static String _destinationForType(String type) {
    final String clean = type.trim().toLowerCase();
    switch (clean) {
      case 'expense_reminder':
      case 'daily_expense_reminder':
      case 'reminder':
        return '/add?type=expense';
      case 'income_reminder':
        return '/add?type=income';
      case 'monthly_report':
      case 'report':
      case 'pdf_report':
        return '/reports';
      case 'repayment_reminder':
        return '/splits';
      case 'account_sync':
      case 'sync_update':
      case 'notification_center':
        return '/notifications';
      case 'settings':
        return '/settings';
      default:
        return '/home';
    }
  }

  static String _normalizeDestination(String? rawDest, String type) {
    final String trimmed = (rawDest ?? '').trim();
    if (trimmed.isNotEmpty) {
      if (isSupportedRoute(trimmed)) {
        final Uri parsed = Uri.parse(trimmed);
        if (parsed.path == '/add') {
          final String qType = (parsed.queryParameters['type'] ?? 'expense')
              .toLowerCase();
          return qType == 'income' ? '/add?type=income' : '/add?type=expense';
        }
        return parsed.toString();
      }
    }
    return _destinationForType(type);
  }

  static NotificationPayload parse(
    String? rawPayload, {
    int? osNotificationId,
    DateTime? now,
  }) {
    final DateTime currentNow = now ?? DateTime.now();
    final String trimmed = (rawPayload ?? '').trim();
    final String defaultId = osNotificationId != null
        ? 'os-$osNotificationId'
        : 'os-default';

    if (trimmed.isEmpty) {
      return NotificationPayload(
        notificationId: defaultId,
        notificationType: 'unknown',
        destination: '/home',
      );
    }

    // Legacy reminder format: `reminder:<slot>:<dayIndex>`
    if (trimmed.startsWith('reminder:')) {
      final List<String> parts = trimmed.split(':');
      final String slot = parts.length > 1 ? parts[1] : 'daily';
      final String day = parts.length > 2 ? parts[2] : '0';
      return NotificationPayload(
        notificationId: 'reminder-$slot-$day',
        notificationType: 'expense_reminder',
        destination: '/add?type=expense',
      );
    }

    if (trimmed.startsWith('{')) {
      try {
        final Object? decoded = jsonDecode(trimmed);
        if (decoded is Map) {
          final String id = '${decoded['notification_id'] ?? ''}'.trim();
          final String type = '${decoded['notification_type'] ?? 'unknown'}'
              .trim();
          final String rawDest = '${decoded['destination'] ?? ''}'.trim();
          final DateTime? createdAt = DateTime.tryParse(
            '${decoded['created_at'] ?? ''}',
          );
          final DateTime? expiresAt = DateTime.tryParse(
            '${decoded['expires_at'] ?? ''}',
          );
          final bool expired =
              expiresAt != null && expiresAt.isBefore(currentNow);
          final String resolvedDest = expired
              ? '/home'
              : _normalizeDestination(rawDest, type);
          return NotificationPayload(
            notificationId: id.isNotEmpty ? id : defaultId,
            notificationType: type.isNotEmpty ? type : 'unknown',
            destination: resolvedDest,
            createdAt: createdAt,
            expiresAt: expiresAt,
            isExpired: expired,
          );
        }
      } catch (_) {
        // Malformed JSON falls back safely to Home without crashing.
      }
    }

    // Direct route string fallback (if supported) or Home.
    return NotificationPayload(
      notificationId: defaultId,
      notificationType: 'direct',
      destination: isSupportedRoute(trimmed) ? trimmed : '/home',
    );
  }
}

final Provider<NotificationNavigationService>
notificationNavigationServiceProvider = Provider<NotificationNavigationService>(
  (Ref ref) => NotificationNavigationService(ref),
);

/// Coordinates notification tap routing across foreground, background, and
/// terminated app launches while preventing duplicate navigation, preserving
/// unsaved forms, and avoiding redundant reloads.
class NotificationNavigationService {
  NotificationNavigationService(this._ref, {DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;

  final Ref _ref;
  final DateTime Function() _clock;

  static const int _maxDedupEntries = 100;
  final ListQueue<String> _handledKeysQueue = ListQueue<String>();
  final Set<String> _handledKeys = <String>{};

  NotificationPayload? _pendingPayload;
  bool _navigating = false;

  NotificationPayload? get pendingPayload => _pendingPayload;

  static const Set<String> _entryOrBlockingPaths = <String>{
    '/splash',
    '/onboarding',
    '/login',
    '/reconnect',
    '/setup-sheet',
    '/select-spreadsheet',
    '/auth/connected',
  };

  String _dedupKeyFor(
    NotificationTapSignal signal,
    NotificationPayload payload,
  ) {
    if (payload.notificationId.isNotEmpty &&
        !payload.notificationId.startsWith('os-default')) {
      return payload.notificationId;
    }
    return '${signal.notificationId ?? 'none'}|${signal.payload ?? ''}|${payload.destination}';
  }

  bool _markHandledIfNew(String dedupKey) {
    if (_handledKeys.contains(dedupKey)) return false;
    _handledKeys.add(dedupKey);
    _handledKeysQueue.addLast(dedupKey);
    while (_handledKeysQueue.length > _maxDedupEntries) {
      final String evicted = _handledKeysQueue.removeFirst();
      _handledKeys.remove(evicted);
    }
    return true;
  }

  /// Processes an incoming OS notification tap signal idempotently.
  /// If authentication / startup initialization has not finished yet, queues
  /// the validated destination until [flushPendingNavigation] runs on an active
  /// in-app route.
  Future<bool> handleNotificationTap(
    NotificationTapSignal signal, {
    required GoRouter router,
  }) async {
    final NotificationPayload payload = NotificationPayload.parse(
      signal.payload,
      osNotificationId: signal.notificationId,
      now: _clock(),
    );
    final String dedupKey = _dedupKeyFor(signal, payload);
    if (!_markHandledIfNew(dedupKey)) {
      return false;
    }
    return _dispatchOrQueue(payload, router: router);
  }

  /// Attempts to execute a previously queued cold-start notification route
  /// once auth and app shell routing are ready.
  Future<bool> flushPendingNavigation({required GoRouter router}) async {
    final NotificationPayload? queued = _pendingPayload;
    if (queued == null || _navigating) return false;
    return _dispatchOrQueue(queued, router: router);
  }

  Future<bool> _dispatchOrQueue(
    NotificationPayload payload, {
    required GoRouter router,
  }) async {
    final AuthState auth = _ref.read(authControllerProvider);
    final RouteMatchList config = router.routerDelegate.currentConfiguration;
    final Uri currentUri = config.uri;
    final String currentPath = config.matches.isNotEmpty
        ? (Uri.tryParse(config.matches.last.matchedLocation)?.path ??
              currentUri.path)
        : currentUri.path;

    if (auth is! AuthSignedIn || _entryOrBlockingPaths.contains(currentPath)) {
      _pendingPayload = payload;
      return false;
    }

    if (_navigating) {
      _pendingPayload = payload;
      return false;
    }

    _navigating = true;
    _pendingPayload = null;
    try {
      final String target = payload.destination;
      final Uri targetUri = Uri.parse(target);

      // Avoid pushing or navigating to the exact same destination twice.
      final bool samePath = currentUri.path == targetUri.path;
      final bool sameTypeQuery =
          targetUri.path != '/add' ||
          (currentUri.queryParameters['type'] ?? 'expense') ==
              (targetUri.queryParameters['type'] ?? 'expense');
      if (samePath && sameTypeQuery) {
        return true;
      }

      // Respect unsaved expense/income form guard before leaving `/add`.
      if (currentPath == '/add') {
        final BackNavigationCoordinator coordinator = _ref.read(
          backNavigationCoordinatorProvider,
        );
        final Future<bool> Function()? guard = coordinator.unsavedAddGuard;
        if (guard != null) {
          final bool allowLeave = await guard();
          if (!allowLeave) {
            return false;
          }
          coordinator.resetUnsavedAddForm?.call();
        }
      }

      if (NotificationPayload.isShellRoute(target)) {
        router.go(target);
      } else {
        // Ensure shell base route is at /home before pushing secondary page
        // so Back returns cleanly to Home rather than exiting or stacking loops.
        if (currentPath != '/home' &&
            !NotificationPayload.isShellRoute(currentPath)) {
          router.go('/home');
          await Future<void>.microtask(() {});
        }
        unawaited(router.push(target));
      }
      return true;
    } finally {
      _navigating = false;
    }
  }
}
