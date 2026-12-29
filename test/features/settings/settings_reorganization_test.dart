import 'package:expense_journal_budget/core/storage/cache_manager.dart';
import 'package:expense_journal_budget/features/data/expense_data_provider.dart';
import 'package:expense_journal_budget/features/settings/notification_settings_controller.dart';
import 'package:expense_journal_budget/features/settings/presentation/navigation_settings_screen.dart';
import 'package:expense_journal_budget/features/settings/presentation/settings_screen.dart';
import 'package:expense_journal_budget/repositories/notification_settings_repository.dart';
import 'package:expense_journal_budget/repositories/reminder_message_repository.dart';
import 'package:expense_journal_budget/routing/app_router.dart';
import 'package:expense_journal_budget/services/notification_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

class _TrackingNotificationBackend implements NotificationBackend {
  bool granted = true;
  int scheduleCalls = 0;
  int cancelCalls = 0;
  final Map<int, ReminderSlot> active = <int, ReminderSlot>{};

  @override
  String get currentTimezoneName => 'Asia/Kolkata';

  @override
  Future<void> initialize() async {
    tzdata.initializeTimeZones();
    tz.setLocalLocation(tz.getLocation('Asia/Kolkata'));
  }

  @override
  Future<String> refreshLocalTimezone() async {
    tzdata.initializeTimeZones();
    tz.setLocalLocation(tz.getLocation('Asia/Kolkata'));
    return 'Asia/Kolkata';
  }

  @override
  Future<bool> isPermissionGranted() async => granted;

  @override
  Future<bool> requestPermission() async => granted;

  @override
  Future<bool> openAppNotificationSettings() async => true;

  @override
  Future<List<int>> getPendingNotificationIds() async => active.keys.toList();

  @override
  Future<void> cancelNotification(int id) async {
    cancelCalls++;
    active.remove(id);
  }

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
    scheduleCalls++;
    active[id] = slot;
  }
}

class _TrackedExpenseDataController extends ExpenseDataController {
  _TrackedExpenseDataController(this._initial);

  final ExpenseDataState _initial;
  int? updatedBudgetMinor;

  @override
  ExpenseDataState build() {
    super.build();
    return _initial;
  }

  @override
  Future<void> initialize() async {}

  @override
  Future<void> refresh({bool force = true}) async {}

  @override
  Future<void> setMonthlyBudgetGoal(int amountMinor) async {
    updatedBudgetMinor = amountMinor;
    state = state.copyWith(
      settings: <String, String>{
        ...state.settings,
        'monthlyBudgetMinor': '$amountMinor',
      },
    );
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

  const ExpenseDataState baseData = ExpenseDataState(
    initialized: true,
    hasLoadedOnce: true,
    spreadsheetId: 'sheet-reorg-1',
    spreadsheetName: 'Kanakupillai_2026',
    spreadsheetOwner: 'Deepak',
    isAppCreatedSpreadsheet: true,
    accountEmail: 'deepak@example.com',
    settings: <String, String>{
      'salaryMinor': '5000000',
      'monthlyBudgetMinor': '2000000',
      'currency': 'INR',
      'setupMonth': '2026-11',
    },
  );

  group('Settings Page UI Reorganization Verification', () {
    testWidgets(
      'Main Settings shows structured Phase 5 sections and hides Currency & Default Month while preserving underlying state',
      (WidgetTester tester) async {
        final SharedPreferences prefs = await SharedPreferences.getInstance();
        final dataController = _TrackedExpenseDataController(baseData);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              cacheManagerProvider.overrideWithValue(InMemoryCacheManager()),
              notificationSharedPreferencesProvider.overrideWithValue(prefs),
              notificationBackendProvider.overrideWithValue(
                _TrackingNotificationBackend(),
              ),
              expenseDataProvider.overrideWith(() => dataController),
            ],
            child: const MaterialApp(home: SettingsScreen()),
          ),
        );
        await tester.pumpAndSettle();

        // Currency and Default Month must NOT appear as standalone Settings fields.
        expect(find.text('Currency'), findsNothing);
        expect(find.text('Default month'), findsNothing);

        // Structured top-to-bottom section cards exist on main Settings.
        expect(find.text('Account'), findsOneWidget);
        expect(find.text('Appearance'), findsOneWidget);
        expect(find.text('Expense Management'), findsOneWidget);
        expect(find.text('Data & Synchronization'), findsOneWidget);
        expect(
          find.byKey(const Key('settings-notifications-tile')),
          findsOneWidget,
        );
        expect(find.text('Security & Privacy'), findsOneWidget);
        expect(find.text('Feedback'), findsOneWidget);
        expect(find.text('Send Feedback'), findsOneWidget);
        expect(find.textContaining('dkcreativesupport'), findsNothing);
        expect(find.text('Reports'), findsOneWidget);
        expect(find.text('About'), findsNothing);
        expect(find.text('Build Number'), findsNothing);
        expect(find.text('Testing'), findsNothing);
        expect(find.text('Weekly summary'), findsNothing);

        // Internal currency & default month remain intact in ExpenseDataState.
        expect(dataController.state.currency, 'INR');
        expect(dataController.state.setupMonth, '2026-11');

        // Exact top-to-bottom layout order of key controls:
        final double navY = tester
            .getTopLeft(find.byKey(const Key('settings-navigation-tile')))
            .dy;
        final double salaryY = tester
            .getTopLeft(find.byKey(const Key('settings-monthly-salary-tile')))
            .dy;
        final double budgetY = tester
            .getTopLeft(find.byKey(const Key('settings-monthly-budget-tile')))
            .dy;
        final double notifY = tester
            .getTopLeft(find.byKey(const Key('settings-notifications-tile')))
            .dy;

        expect(navY, lessThan(salaryY));
        expect(salaryY, lessThan(budgetY));
        expect(budgetY, lessThan(notifY));
      },
    );

    testWidgets(
      'Settings Notifications entry navigates to dedicated Notifications page without rescheduling and saves preference changes cleanly',
      (WidgetTester tester) async {
        final SharedPreferences prefs = await SharedPreferences.getInstance();
        final backend = _TrackingNotificationBackend();

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              cacheManagerProvider.overrideWithValue(InMemoryCacheManager()),
              notificationSharedPreferencesProvider.overrideWithValue(prefs),
              notificationBackendProvider.overrideWithValue(backend),
              expenseDataProvider.overrideWith(
                () => _TrackedExpenseDataController(baseData),
              ),
            ],
            child: const MaterialApp(home: SettingsScreen()),
          ),
        );
        await tester.pumpAndSettle();

        // Main Settings shows navigation row, NOT inline toggles.
        await tester.ensureVisible(
          find.byKey(const Key('settings-notifications-tile')),
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('notif-master-switch')), findsNothing);
        final int initialSchedules = backend.scheduleCalls;

        // Navigate to dedicated Notifications page -> does NOT trigger reschedule on open.
        await tester.tap(find.byKey(const Key('settings-notifications-tile')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('notif-master-switch')), findsOneWidget);
        expect(backend.scheduleCalls, initialSchedules);

        // Toggle master switch -> persists and schedules cleanly.
        await tester.ensureVisible(
          find.byKey(const Key('notif-master-switch')),
        );
        await tester.tap(find.byKey(const Key('notif-master-switch')));
        await tester.pumpAndSettle();
        final int schedulesAfterToggle = backend.scheduleCalls;
        expect(schedulesAfterToggle, greaterThan(initialSchedules));

        // Navigate back -> does NOT reschedule.
        await tester.pageBack();
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('notif-master-switch')), findsNothing);
        expect(backend.scheduleCalls, schedulesAfterToggle);
      },
    );

    testWidgets(
      'Account Settings card opens dedicated page with AppBar back button and returns cleanly; Monthly Budget Goal updates',
      (WidgetTester tester) async {
        final SharedPreferences prefs = await SharedPreferences.getInstance();
        final dataController = _TrackedExpenseDataController(baseData);
        final router = createAppRouter(initialLocation: '/settings');
        addTearDown(router.dispose);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              cacheManagerProvider.overrideWithValue(InMemoryCacheManager()),
              notificationSharedPreferencesProvider.overrideWithValue(prefs),
              notificationBackendProvider.overrideWithValue(
                _TrackingNotificationBackend(),
              ),
              expenseDataProvider.overrideWith(() => dataController),
            ],
            child: MaterialApp.router(routerConfig: router),
          ),
        );
        await tester.pumpAndSettle();

        // Update Monthly Budget Goal directly from main Settings page.
        await tester.ensureVisible(
          find.byKey(const Key('settings-monthly-budget-tile')),
        );
        await tester.tap(find.byKey(const Key('settings-monthly-budget-tile')));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('budget-goal-amount-field')),
          '25000',
        );
        await tester.tap(find.byKey(const Key('budget-goal-save-btn')));
        await tester.pumpAndSettle();
        expect(dataController.updatedBudgetMinor, 2500000);

        // Open Monthly Salary page from main Settings page and come back.
        await tester.ensureVisible(
          find.byKey(const Key('settings-monthly-salary-tile')),
        );
        await tester.tap(find.byKey(const Key('settings-monthly-salary-tile')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('salary-amount-field')), findsOneWidget);
        await tester.pageBack();
        await tester.pumpAndSettle();
        expect(find.byType(SettingsScreen), findsOneWidget);

        // Open Account Settings page and come back.
        await tester.ensureVisible(
          find.byKey(const Key('settings-navigation-tile')),
        );
        await tester.tap(find.byKey(const Key('settings-navigation-tile')));
        await tester.pumpAndSettle();
        expect(find.byType(NavigationSettingsScreen), findsOneWidget);
        expect(find.text('Account Settings'), findsOneWidget);
        expect(find.text('Profile'), findsOneWidget);
        expect(find.text('Google Sheets'), findsOneWidget);

        // Tap AppBar BackButton and verify main Settings page remains stable.
        await tester.tap(find.byType(BackButton));
        await tester.pumpAndSettle();
        expect(find.byType(SettingsScreen), findsOneWidget);
        expect(
          find.byKey(const Key('settings-navigation-tile')),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'SettingsScreen renders cleanly across 320dp, 390dp, and 840dp viewports at 1.3 text scale',
      (WidgetTester tester) async {
        final SharedPreferences prefs = await SharedPreferences.getInstance();

        for (final Size screenSize in const <Size>[
          Size(320, 640),
          Size(390, 844),
          Size(840, 1000),
        ]) {
          tester.view.physicalSize = screenSize;
          tester.view.devicePixelRatio = 1.0;

          await tester.pumpWidget(
            ProviderScope(
              key: ValueKey<Size>(screenSize),
              overrides: [
                cacheManagerProvider.overrideWithValue(InMemoryCacheManager()),
                notificationSharedPreferencesProvider.overrideWithValue(prefs),
                notificationBackendProvider.overrideWithValue(
                  _TrackingNotificationBackend(),
                ),
                expenseDataProvider.overrideWith(
                  () => _TrackedExpenseDataController(baseData),
                ),
              ],
              child: const MaterialApp(
                home: MediaQuery(
                  data: MediaQueryData(textScaler: TextScaler.linear(1.3)),
                  child: SettingsScreen(),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(
            find.byKey(const Key('settings-monthly-salary-tile')),
            findsOneWidget,
          );
          expect(
            find.byKey(const Key('settings-navigation-tile')),
            findsOneWidget,
          );
        }
        addTearDown(tester.view.reset);
      },
    );

    testWidgets(
      'Feedback section hides email ID in UI and launches mailto:dkcreativesupport@gmail.com on tap',
      (WidgetTester tester) async {
        final SharedPreferences prefs = await SharedPreferences.getInstance();
        final List<Uri> launchedUris = <Uri>[];
        bool shouldLaunchSucceed = true;

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              cacheManagerProvider.overrideWithValue(InMemoryCacheManager()),
              notificationSharedPreferencesProvider.overrideWithValue(prefs),
              notificationBackendProvider.overrideWithValue(
                _TrackingNotificationBackend(),
              ),
              expenseDataProvider.overrideWith(
                () => _TrackedExpenseDataController(baseData),
              ),
              feedbackUrlLauncherProvider.overrideWithValue((Uri uri) async {
                launchedUris.add(uri);
                return shouldLaunchSucceed;
              }),
            ],
            child: const MaterialApp(home: SettingsScreen()),
          ),
        );
        await tester.pumpAndSettle();

        // Search filters cleanly to Feedback without exposing the email address.
        await tester.enterText(
          find.byKey(const Key('settings-search-field')),
          'feedback',
        );
        await tester.pumpAndSettle();

        expect(find.text('Feedback'), findsOneWidget);
        expect(find.text('Send Feedback'), findsOneWidget);
        expect(find.textContaining('dkcreativesupport'), findsNothing);
        expect(find.text('Account'), findsNothing);

        // Tapping the Feedback tile launches the mailto URI.
        await tester.tap(find.byKey(const Key('settings-feedback-tile')));
        await tester.pumpAndSettle();
        expect(launchedUris.length, 1);
        expect(launchedUris.first.scheme, 'mailto');
        expect(launchedUris.first.path, 'dkcreativesupport@gmail.com');
        expect(
          launchedUris.first.queryParameters['subject'],
          'Kanakupillai App Feedback',
        );

        // When no mail client is available, shows an informative message without exposing email.
        shouldLaunchSucceed = false;
        await tester.tap(find.byKey(const Key('settings-feedback-tile')));
        await tester.pumpAndSettle();
        expect(
          find.text('No email app found on this device.'),
          findsOneWidget,
        );
        expect(find.textContaining('dkcreativesupport'), findsNothing);
      },
    );
  });
}
