import 'dart:convert';
import 'dart:io';

import 'package:expense_journal_budget/core/storage/cache_manager.dart';
import 'package:expense_journal_budget/core/theme/app_theme.dart';
import 'package:expense_journal_budget/features/authentication/auth_controller.dart';
import 'package:expense_journal_budget/features/authentication/auth_state.dart';
import 'package:expense_journal_budget/features/data/expense_data_provider.dart';
import 'package:expense_journal_budget/repositories/notification_settings_repository.dart';
import 'package:expense_journal_budget/repositories/reminder_message_repository.dart';
import 'package:expense_journal_budget/routing/app_router.dart';
import 'package:expense_journal_budget/routing/back_navigation_coordinator.dart';
import 'package:expense_journal_budget/services/notification_navigation_service.dart';
import 'package:expense_journal_budget/services/notification_service.dart';
import 'package:expense_journal_budget/services/reminder_scheduler.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

class _FakeGoogleUser implements GoogleSignInAccount {
  @override
  String get id => 'user-1';

  @override
  String get email => 'user@example.com';

  @override
  String? get displayName => 'Deepak';

  @override
  String? get photoUrl => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _TestAuthController extends AuthController {
  _TestAuthController(this._initial);

  final AuthState _initial;

  @override
  AuthState build() => _initial;

  void setAuthState(AuthState next) => state = next;
}

class _StaticDataController extends ExpenseDataController {
  @override
  ExpenseDataState build() => const ExpenseDataState(
    initialized: true,
    hasLoadedOnce: true,
    spreadsheetId: 'sheet-1',
    loading: false,
  );

  @override
  Future<void> initialize() async {}

  @override
  Future<void> refresh({bool force = true}) async {}
}

class _DummyPlugin extends Fake implements FlutterLocalNotificationsPlugin {
  int initCalls = 0;

  @override
  Future<bool?> initialize({
    required InitializationSettings settings,
    DidReceiveNotificationResponseCallback? onDidReceiveNotificationResponse,
    DidReceiveBackgroundNotificationResponseCallback?
    onDidReceiveBackgroundNotificationResponse,
  }) async {
    initCalls++;
    return true;
  }

  @override
  Future<NotificationAppLaunchDetails?>
  getNotificationAppLaunchDetails() async {
    return null;
  }
}

class _CaptureBackend implements NotificationBackend {
  final List<String?> payloads = <String?>[];

  @override
  String get currentTimezoneName => 'Asia/Kolkata';

  @override
  Future<void> initialize() async {
    tzdata.initializeTimeZones();
    tz.setLocalLocation(tz.getLocation('Asia/Kolkata'));
  }

  @override
  Future<String> refreshLocalTimezone() async => 'Asia/Kolkata';

  @override
  Future<bool> isPermissionGranted() async => true;

  @override
  Future<bool> requestPermission() async => true;

  @override
  Future<bool> openAppNotificationSettings() async => true;

  @override
  Future<List<int>> getPendingNotificationIds() async => const <int>[];

  @override
  Future<void> cancelNotification(int id) async {}

  @override
  Future<void> syncSoundChannels(AppNotificationSound activeSound) async {}

  @override
  Future<void> scheduleNotification({
    required int id,
    required ReminderSlot slot,
    required tz.TZDateTime scheduledDate,
    required String title,
    required String body,
    String? payload,
    AppNotificationSound sound = AppNotificationSound.defaultSound,
  }) async {
    payloads.add(payload);
  }
}

void main() {
  setUpAll(() async {
    tzdata.initializeTimeZones();
    await initializeDateFormatting('en_IN');
  });

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  group('Phase 7: NotificationPayload Parsing & Validation', () {
    test('parses structured JSON, legacy reminder strings, invalid/unknown destinations, and expired notifications safely', () {
      final NotificationPayload expense = NotificationPayload.parse(
        jsonEncode(<String, Object?>{
          'notification_id': 'exp-1',
          'notification_type': 'expense_reminder',
          'destination': '/add?type=expense',
          'created_at': '2026-12-25T08:00:00Z',
        }),
      );
      expect(expense.notificationId, 'exp-1');
      expect(expense.destination, '/add?type=expense');
      expect(expense.isExpired, isFalse);

      final NotificationPayload income = NotificationPayload.parse(
        jsonEncode(<String, Object?>{
          'notification_id': 'inc-1',
          'notification_type': 'income_reminder',
        }),
      );
      expect(income.destination, '/add?type=income');

      final NotificationPayload report = NotificationPayload.parse(
        jsonEncode(<String, Object?>{
          'notification_id': 'rep-1',
          'notification_type': 'monthly_report',
        }),
      );
      expect(report.destination, '/reports');

      final NotificationPayload legacy = NotificationPayload.parse(
        'reminder:morning:4',
      );
      expect(legacy.notificationId, 'reminder-morning-4');
      expect(legacy.destination, '/add?type=expense');

      final NotificationPayload malicious = NotificationPayload.parse(
        jsonEncode(<String, Object?>{
          'notification_id': 'bad-1',
          'notification_type': 'unknown',
          'destination': '/unsupported-evil-screen',
        }),
      );
      expect(malicious.destination, '/home');

      final NotificationPayload expired = NotificationPayload.parse(
        jsonEncode(<String, Object?>{
          'notification_id': 'old-1',
          'notification_type': 'monthly_report',
          'destination': '/reports',
          'expires_at': '2026-12-01T00:00:00Z',
        }),
        now: DateTime.utc(2026, 12, 25),
      );
      expect(expired.isExpired, isTrue);
      expect(expired.destination, '/home');

      final NotificationPayload emptyPayload = NotificationPayload.parse(null);
      expect(emptyPayload.destination, '/home');

      final NotificationPayload brokenJson = NotificationPayload.parse(
        '{not-valid-json',
      );
      expect(brokenJson.destination, '/home');
    });
  });

  group(
    'Phase 5 & 8: Single Initialization & Structured Reminder Scheduling',
    () {
      test('concurrent NotificationService.initialize() calls initialize FlutterLocalNotificationsPlugin only once', () async {
        final _DummyPlugin dummy = _DummyPlugin();
        final NotificationService service = NotificationService(
          plugin: dummy,
          timezoneResolver: () async => 'Asia/Kolkata',
        );

        await Future.wait(<Future<void>>[
          service.initialize(),
          service.initialize(),
          service.initialize(),
        ]);

        expect(dummy.initCalls, 1);
      });

      test('ReminderScheduler emits valid structured JSON payloads containing notification_id, type, destination, and created_at', () async {
        final _CaptureBackend backend = _CaptureBackend();
        final ReminderScheduler scheduler = ReminderScheduler(backend: backend);
        final int scheduled = await scheduler.reschedule(
          prefs: const NotificationPreferences(
            masterEnabled: true,
            morningEnabled: true,
            afternoonEnabled: false,
            nightEnabled: false,
          ),
          nowLocal: DateTime(2026, 12, 25, 7, 0),
          permissionGrantedOverride: true,
          locationOverride: tz.getLocation('Asia/Kolkata'),
        );

        expect(scheduled, ReminderScheduler.scheduleHorizonDays);
        expect(
          backend.payloads,
          hasLength(ReminderScheduler.scheduleHorizonDays),
        );
        final NotificationPayload first = NotificationPayload.parse(
          backend.payloads.first,
        );
        expect(first.notificationId, startsWith('reminder-morning-2026-'));
        expect(first.notificationType, 'expense_reminder');
        expect(first.destination, '/add?type=expense');
        expect(first.createdAt, isNotNull);
      });
    },
  );

  group('Phase 3, 4 & 7: Notification Tap Routing, Dedup, Cold-Start & Unsaved Form Guard', () {
    testWidgets(
      'handles foreground/background routing, deduplicates repeated taps, and respects unsaved-changes guard',
      (WidgetTester tester) async {
        final ValueNotifier<AuthState> authListenable =
            ValueNotifier<AuthState>(AuthRestoring());
        final InMemoryCacheManager cache = InMemoryCacheManager();
        await cache.setOnboardingComplete(true);
        await cache.setSpreadsheetId('sheet-1');
        await cache.setConnectedAccountEmail('user@example.com');

        final _TestAuthController authCtrl = _TestAuthController(
          const AuthRestoring(),
        );
        final GoRouter router = createAppRouter(
          initialLocation: '/splash',
          refreshListenable: authListenable,
          authState: () => authListenable.value,
          cacheManager: () => cache,
        );
        addTearDown(() {
          router.dispose();
          authListenable.dispose();
        });

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              authControllerProvider.overrideWith(() => authCtrl),
              expenseDataProvider.overrideWith(() => _StaticDataController()),
              cacheManagerProvider.overrideWithValue(cache),
            ],
            child: MaterialApp.router(
              theme: buildLightTheme(),
              routerConfig: router,
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 50));

        final ProviderContainer container = ProviderScope.containerOf(
          tester.element(find.byType(MaterialApp)),
        );
        final NotificationNavigationService navService = container.read(
          notificationNavigationServiceProvider,
        );

        // Terminated/Restoring launch: queued cleanly, NOT bypassing auth/splash!
        final bool dispatchedWhileRestoring = await navService
            .handleNotificationTap(
              NotificationTapSignal(
                notificationId: 1001,
                fromLaunchDetails: true,
                payload: jsonEncode(<String, Object?>{
                  'notification_id': 'cold-report-1',
                  'notification_type': 'monthly_report',
                  'destination': '/reports',
                }),
              ),
              router: router,
            );
        expect(dispatchedWhileRestoring, isFalse);
        expect(navService.pendingPayload?.destination, '/reports');

        // Duplicate delivery of the exact same notification ID is ignored!
        final bool duplicateLaunch = await navService.handleNotificationTap(
          NotificationTapSignal(
            notificationId: 1001,
            fromLaunchDetails: false,
            payload: jsonEncode(<String, Object?>{
              'notification_id': 'cold-report-1',
              'notification_type': 'monthly_report',
              'destination': '/reports',
            }),
          ),
          router: router,
        );
        expect(duplicateLaunch, isFalse);

        // Auth finishes restoring -> router moves to /home and flushes queued route!
        final AuthSignedIn signedIn = AuthSignedIn(
          user: _FakeGoogleUser(),
          grantedScopes: const <String>[],
          tokenTestResult: 'ok',
        );
        authCtrl.setAuthState(signedIn);
        authListenable.value = signedIn;
        await tester.pumpAndSettle();

        final bool flushed = await navService.flushPendingNavigation(
          router: router,
        );
        await tester.pumpAndSettle();
        expect(flushed, isTrue);
        expect(
          router
              .routerDelegate
              .currentConfiguration
              .matches
              .last
              .matchedLocation,
          '/reports',
        );
        expect(
          find.descendant(
            of: find.byType(AppBar),
            matching: find.text('Export PDF'),
          ),
          findsOneWidget,
        );

        // Tapping another notification to /add?type=expense navigates cleanly.
        await navService.handleNotificationTap(
          NotificationTapSignal(
            notificationId: 1002,
            payload: jsonEncode(<String, Object?>{
              'notification_id': 'fg-expense-2',
              'notification_type': 'expense_reminder',
              'destination': '/add?type=expense',
            }),
          ),
          router: router,
        );
        await tester.pumpAndSettle();
        expect(
          router
              .routerDelegate
              .currentConfiguration
              .matches
              .last
              .matchedLocation,
          '/add',
        );

        // Simulate unsaved changes on /add blocking navigation until user agrees.
        final BackNavigationCoordinator coord = container.read(
          backNavigationCoordinatorProvider,
        );
        bool resetCalled = false;
        coord.unsavedAddGuard = () async => false; // User chooses "Stay Here"
        coord.resetUnsavedAddForm = () => resetCalled = true;

        final bool blockedByUnsaved = await navService.handleNotificationTap(
          NotificationTapSignal(
            notificationId: 1003,
            payload: jsonEncode(<String, Object?>{
              'notification_id': 'fg-sync-3',
              'notification_type': 'account_sync',
              'destination': '/notifications',
            }),
          ),
          router: router,
        );
        await tester.pumpAndSettle();
        expect(blockedByUnsaved, isFalse);
        expect(resetCalled, isFalse);
        expect(
          router
              .routerDelegate
              .currentConfiguration
              .matches
              .last
              .matchedLocation,
          '/add',
        );
      },
    );
  });

  group(
    'Phase 2 & 6: Android Manifest & MainActivity Single-Task Configuration',
    () {
      test('AndroidManifest.xml enforces singleTask and MainActivity overrides onNewIntent with setIntent', () {
        final String manifest = File('android/app/src/main/AndroidManifest.xml')
            .readAsStringSync();
        expect(manifest, contains('android:launchMode="singleTask"'));
        expect(manifest, contains('android:allowTaskReparenting="false"'));
        expect(manifest, contains('android:alwaysRetainTaskState="true"'));
        expect(manifest, contains('android:documentLaunchMode="none"'));
        expect(
          RegExp(r'<activity\b').allMatches(manifest).length,
          1,
          reason: 'Must maintain one primary launcher Activity.',
        );

        final String mainActivity = File(
          'android/app/src/main/kotlin/com/app/tracker/expense_journal_budget/MainActivity.kt',
        ).readAsStringSync();
        expect(
          mainActivity,
          contains('override fun onNewIntent(intent: Intent)'),
        );
        expect(mainActivity, contains('setIntent(intent)'));
        expect(mainActivity, contains('super.onNewIntent(intent)'));
      });
    },
  );
}
