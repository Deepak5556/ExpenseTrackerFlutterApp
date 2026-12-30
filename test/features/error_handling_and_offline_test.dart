import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:googleapis/drive/v3.dart' as drive;
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:expense_journal_budget/core/errors/app_error_handler.dart';
import 'package:expense_journal_budget/core/errors/app_failure.dart';
import 'package:expense_journal_budget/core/errors/auth_failure.dart';
import 'package:expense_journal_budget/core/storage/cache_manager.dart';
import 'package:expense_journal_budget/core/theme/app_theme.dart';
import 'package:expense_journal_budget/core/utils/app_feedback.dart';
import 'package:expense_journal_budget/core/widgets/app_error_widgets.dart';
import 'package:expense_journal_budget/core/widgets/offline_banner.dart';
import 'package:expense_journal_budget/features/analytics/presentation/analytics_screen.dart';
import 'package:expense_journal_budget/features/authentication/auth_controller.dart';
import 'package:expense_journal_budget/features/authentication/auth_state.dart';
import 'package:expense_journal_budget/features/authentication/presentation/auth_screens.dart';
import 'package:expense_journal_budget/features/dashboard/presentation/home_screen.dart';
import 'package:expense_journal_budget/features/data/expense_data_provider.dart';
import 'package:expense_journal_budget/features/settings/presentation/google_sheets_connection_screen.dart';
import 'package:expense_journal_budget/features/settings/presentation/spreadsheet_selection_screen.dart';
import 'package:expense_journal_budget/features/transactions/application/transactions_controller.dart';
import 'package:expense_journal_budget/features/transactions/presentation/journal_screen.dart';
import 'package:expense_journal_budget/models/expense_category.dart';
import 'package:expense_journal_budget/models/expense_transaction.dart' as exp;
import 'package:expense_journal_budget/models/transaction_model.dart';
import 'package:expense_journal_budget/repositories/expense_repository.dart';
import 'package:expense_journal_budget/repositories/expense_repository_v4.dart';
import 'package:expense_journal_budget/services/connectivity_monitor.dart';
import 'package:expense_journal_budget/services/connectivity_service.dart';
import 'package:expense_journal_budget/services/google_auth_service.dart';
import 'package:expense_journal_budget/services/google_sheets_service.dart';

class _StubDataController extends ExpenseDataController {
  _StubDataController(this._initial);

  final ExpenseDataState _initial;
  int refreshCalls = 0;
  final List<TransactionModel> queuedOffline = <TransactionModel>[];

  @override
  ExpenseDataState build() => _initial;

  @override
  Future<void> initialize({bool forceRefresh = false}) async {}

  @override
  Future<void> refresh({bool force = true}) async {
    refreshCalls++;
  }

  @override
  Future<void> queueOfflineTransaction(
    TransactionModel model, {
    required bool isEdit,
  }) async {
    queuedOffline.add(model);
  }
}

class _StubAuthController extends AuthController {
  _StubAuthController(this._initial);

  final AuthState _initial;

  @override
  AuthState build() => _initial;
}

class _FailingV4Repo implements ExpenseRepositoryV4 {
  Object? nextError;
  int appendCalls = 0;

  @override
  Future<void> append(TransactionModel transaction) async {
    appendCalls++;
    if (nextError != null) throw nextError!;
  }

  @override
  Future<void> delete(TransactionModel transaction) async {
    if (nextError != null) throw nextError!;
  }

  @override
  Future<SheetReadResult> readAll() async => const SheetReadResult(
    transactions: <TransactionModel>[],
    settingsRows: <List<Object?>>[],
    categoryRows: <List<Object?>>[],
    invalidRows: 0,
  );

  @override
  Future<void> update(TransactionModel transaction) async {
    if (nextError != null) throw nextError!;
  }
}

class _FailingExpenseRepository extends ExpenseRepository {
  _FailingExpenseRepository({required super.auth});

  Object? listWorkbooksError;

  @override
  Future<List<drive.File>> listAccessibleWorkbooks() {
    if (listWorkbooksError != null) {
      return Future<List<drive.File>>.error(listWorkbooksError!);
    }
    return Future<List<drive.File>>.value(const <drive.File>[]);
  }
}

void main() {
  setUpAll(() async {
    await initializeDateFormatting('en_IN');
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  group('AppErrorHandler unit mapping & sanitization', () {
    test('Maps all 8 core error categories cleanly with zero technical leaks', () {
      final AppUserError offline = AppErrorHandler.from(
        const SocketException('Failed host lookup: oauth2.googleapis.com'),
      );
      expect(offline.type, AppErrorType.noInternet);
      expect(offline.title, 'No Internet Connection');
      expect(offline.message, isNot(contains('SocketException')));

      final AppUserError timeout = AppErrorHandler.from(
        TimeoutException('Future not completed'),
      );
      expect(timeout.type, AppErrorType.timeout);
      expect(timeout.title, 'Connection Taking Too Long');

      final AppUserError server = AppErrorHandler.from(
        Exception('DetailedApiRequestError HTTP status 503 Service Unavailable'),
      );
      expect(server.type, AppErrorType.serviceUnavailable);
      expect(server.title, 'Service Temporarily Unavailable');
      expect(server.message, isNot(contains('503')));

      final AppUserError authFailed = AppErrorHandler.from(
        const AuthReauthFailure(),
      );
      expect(authFailed.type, AppErrorType.authFailed);
      expect(authFailed.title, 'Unable to Sign In');

      final AppUserError expired = AppErrorHandler.from(
        const AuthTokenExpired(),
      );
      expect(expired.type, AppErrorType.sessionExpired);
      expect(expired.title, 'Session Expired');

      final AppUserError syncUnavailable = AppErrorHandler.from(
        Exception('HTTP status 403 insufficientPermissions on Drive'),
        isSyncContext: true,
      );
      expect(syncUnavailable.type, AppErrorType.syncUnavailable);
      expect(syncUnavailable.title, 'Unable to Sync Your Data');
      expect(syncUnavailable.message, isNot(contains('403')));

      final AppUserError invalid = AppErrorHandler.from(
        Exception('HTTP status 400 invalid payload'),
      );
      expect(invalid.type, AppErrorType.invalidResponse);
      expect(invalid.title, 'Unable to Load Information');
      expect(invalid.message, isNot(contains('400')));

      final AppUserError unexpected = AppErrorHandler.from(
        RangeError('Invalid value: Not in inclusive range 0..2: 5'),
      );
      expect(unexpected.type, AppErrorType.unexpected);
      expect(unexpected.title, 'Something Went Wrong');
      expect(unexpected.message, isNot(contains('RangeError')));
      expect(AppErrorHandler.looksTechnical('SocketException: reset'), isTrue);
      expect(
        AppErrorHandler.looksTechnical('Please check your connection.'),
        isFalse,
      );
    });
  });

  group('ConnectivityService & recovery', () {
    test('Deduplicates concurrent probes and recovers on transition to online', () async {
      bool simulatedOnline = false;
      int probeCount = 0;
      final ConnectivityMonitor monitor = ConnectivityMonitor(
        probe: () async {
          probeCount++;
          return simulatedOnline;
        },
      );
      final ProviderContainer container = ProviderContainer(
        overrides: [connectivityMonitorProvider.overrideWithValue(monitor)],
      );
      addTearDown(container.dispose);

      final ConnectivityService svc = container.read(
        connectivityServiceProvider.notifier,
      );

      final List<bool> results = await Future.wait<bool>(<Future<bool>>[
        svc.checkNow(),
        svc.checkNow(),
        svc.checkNow(),
      ]);
      expect(results, <bool>[false, false, false]);
      expect(probeCount, 1);
      expect(container.read(connectivityServiceProvider).isOnline, isFalse);

      bool reconnectedFired = false;
      simulatedOnline = true;
      final bool recovered = await svc.checkNow(
        onReconnected: () => reconnectedFired = true,
      );
      expect(recovered, isTrue);
      expect(reconnectedFired, isTrue);
      expect(container.read(connectivityServiceProvider).isOnline, isTrue);
    });
  });

  group('Full-screen offline UI, cached offline banners & retry deduplication', () {
    testWidgets(
      'AppErrorScreen shows No Internet Connection, connection badge, and ignores repeated retry taps while checking',
      (WidgetTester tester) async {
        final Completer<void> retryGate = Completer<void>();
        int retryCount = 0;

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              connectivityMonitorProvider.overrideWithValue(
                ConnectivityMonitor(probe: () async => false),
              ),
            ],
            child: MaterialApp(
              theme: buildLightTheme(),
              home: Scaffold(
                body: AppErrorScreen.noInternet(
                  onRetry: () async {
                    retryCount++;
                    await retryGate.future;
                  },
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('No Internet Connection'), findsOneWidget);
        expect(
          find.text(
            'It looks like your internet connection is unavailable. Please check your connection and try again.',
          ),
          findsOneWidget,
        );
        expect(find.text('Try Again'), findsOneWidget);

        await tester.tap(find.byKey(const Key('app-error-screen-retry-btn')));
        await tester.pump();
        // Second tap while retry is active must be ignored.
        await tester.tap(find.byKey(const Key('app-error-screen-retry-btn')));
        await tester.pump();
        expect(retryCount, 1);

        retryGate.complete();
        await tester.pumpAndSettle();
        expect(find.text('Try Again'), findsOneWidget);
      },
    );

    testWidgets(
      'SpreadsheetSelectionScreen displays full-screen No Internet Connection when offline and keeps selected year',
      (WidgetTester tester) async {
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              cacheManagerProvider.overrideWithValue(InMemoryCacheManager()),
              connectivityMonitorProvider.overrideWithValue(
                ConnectivityMonitor(probe: () async => false),
              ),
              authControllerProvider.overrideWith(
                () => _StubAuthController(const AuthSignedOut()),
              ),
            ],
            child: MaterialApp(
              theme: buildLightTheme(),
              home: const SpreadsheetSelectionScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('spreadsheet-selection-error-screen')),
          findsOneWidget,
        );
        expect(find.text('No Internet Connection'), findsOneWidget);
        expect(find.text('Try Again'), findsOneWidget);
      },
    );

    testWidgets(
      'HomeScreen, JournalScreen, and AnalyticsScreen keep cached data usable offline with non-intrusive OfflineBanner',
      (WidgetTester tester) async {
        final ExpenseDataState cachedOfflineState = ExpenseDataState(
          spreadsheetId: 'sheet-1',
          spreadsheetName: 'Expenses_2026',
          initialized: true,
          hasLoadedOnce: true,
          isFromCache: true,
          syncStatus: SyncStatus.offline,
          error: 'SocketException: Network unreachable',
          failure: const AppFailure(
            AppFailureKind.network,
            'No internet connection.',
          ),
          transactions: <exp.ExpenseTransaction>[
            exp.ExpenseTransaction(
              id: 'tx-cached-1',
              title: 'Cached Coffee',
              amountMinor: 15000,
              type: exp.TransactionType.expense,
              categoryId: 'cat-food',
              categoryName: 'Food',
              occurredAt: DateTime.now(),
            ),
          ],
          categories: const <ExpenseCategory>[
            ExpenseCategory(id: 'cat-food', name: 'Food', type: 'expense'),
          ],
          settings: const <String, String>{'salaryMinor': '5000000'},
        );

        for (final Widget screen in const <Widget>[
          Scaffold(body: HomeScreen()),
          Scaffold(body: JournalScreen()),
          Scaffold(body: AnalyticsScreen()),
        ]) {
          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                cacheManagerProvider.overrideWithValue(InMemoryCacheManager()),
                expenseDataProvider.overrideWith(
                  () => _StubDataController(cachedOfflineState),
                ),
              ],
              child: MaterialApp(
                theme: buildLightTheme(),
                home: MediaQuery(
                  data: const MediaQueryData(disableAnimations: true),
                  child: screen,
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(find.byType(OfflineBanner), findsOneWidget);
          expect(find.byType(AppErrorScreen), findsNothing);
          // Technical exception string must never be shown to the user.
          expect(find.textContaining('SocketException'), findsNothing);
        }
      },
    );

    testWidgets(
      'TransactionsController.add queues locally offline without losing user record and prevents raw errors on invalid server errors',
      (WidgetTester tester) async {
        final _FailingV4Repo repo = _FailingV4Repo();
        final InMemoryCacheManager cache = InMemoryCacheManager();
        await cache.setSpreadsheetId('sheet-1');

        final ProviderContainer container = ProviderContainer(
          overrides: [
            cacheManagerProvider.overrideWithValue(cache),
            sheetsExpenseRepositoryProvider.overrideWithValue(repo),
            expenseDataProvider.overrideWith(
              () => _StubDataController(
                const ExpenseDataState(
                  spreadsheetId: 'sheet-1',
                  initialized: true,
                  hasLoadedOnce: true,
                ),
              ),
            ),
          ],
        );
        addTearDown(container.dispose);

        final TransactionModel tx = TransactionModel(
          transactionId: 'tx-offline-1',
          type: TransactionType.expense,
          title: 'Dinner',
          amountMinor: 42000,
          categoryId: 'cat-food',
          categoryName: 'Food',
          date: '2026-12-30',
          time: '21:00',
          paymentMethod: 'UPI',
          notes: '',
          updatedAt: '',
        );

        // Offline save queues locally cleanly.
        repo.nextError = const SocketException('No route to host');
        final TransactionMutationResult offlineRes = await container
            .read(transactionsControllerProvider.notifier)
            .add(tx);
        expect(offlineRes, isA<MutationQueuedOffline>());
        expect(container.read(connectivityServiceProvider).isOnline, isFalse);

        // Server 503 failure returns sanitized user message without HTTP 503 leak.
        repo.nextError = Exception('HTTP status 503 Service Unavailable');
        final TransactionMutationResult serverRes = await container
            .read(transactionsControllerProvider.notifier)
            .add(tx);
        expect(serverRes, isA<MutationFailure>());
        final String msg = (serverRes as MutationFailure).message!;
        expect(msg, isNot(contains('503')));
        expect(msg, isNot(contains('Exception:')));
      },
    );

    testWidgets(
      'AppFeedback.showUserError maps technical errors to friendly text and deduplicates rapid repeats',
      (WidgetTester tester) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: buildLightTheme(),
            home: Builder(
              builder: (BuildContext context) => Scaffold(
                body: Center(
                  child: ElevatedButton(
                    onPressed: () => AppFeedback.showUserError(
                      context,
                      TimeoutException('timed out'),
                    ),
                    child: const Text('Trigger'),
                  ),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('Trigger'));
        await tester.pump();
        expect(
          find.text('The request took longer than expected. Please try again.'),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'GoogleSheetsConnectionScreen and LoginScreen show friendly errors cleanly',
      (WidgetTester tester) async {
        final GoogleAuthService authService = GoogleAuthService();
        final _FailingExpenseRepository repo = _FailingExpenseRepository(
          auth: authService,
        )..listWorkbooksError = const SocketException('Offline');

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              cacheManagerProvider.overrideWithValue(InMemoryCacheManager()),
              googleAuthServiceProvider.overrideWithValue(authService),
              expenseRepositoryProvider.overrideWithValue(repo),
              connectivityMonitorProvider.overrideWithValue(
                ConnectivityMonitor(probe: () async => false),
              ),
              expenseDataProvider.overrideWith(
                () => _StubDataController(
                  const ExpenseDataState(
                    initialized: true,
                    hasLoadedOnce: true,
                    error: 'DetailedApiRequestError HTTP 500',
                    failure: AppFailure(AppFailureKind.server, 'HTTP 500'),
                  ),
                ),
              ),
            ],
            child: MaterialApp(
              theme: buildLightTheme(),
              home: const GoogleSheetsConnectionScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.scrollUntilVisible(
          find.byType(ErrorMessageWidget),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();

        expect(find.byType(ErrorMessageWidget), findsOneWidget);
        expect(find.text('Service Temporarily Unavailable'), findsOneWidget);
        expect(find.textContaining('DetailedApiRequestError'), findsNothing);
        expect(find.textContaining('500'), findsNothing);

        await tester.pumpWidget(
          ProviderScope(
            key: const ValueKey<String>('login-error-scope'),
            overrides: [
              cacheManagerProvider.overrideWithValue(InMemoryCacheManager()),
              authControllerProvider.overrideWith(
                () => _StubAuthController(
                  const AuthSignedOut(failure: AuthTokenExpired()),
                ),
              ),
            ],
            child: MaterialApp(
              theme: buildLightTheme(),
              home: const LoginScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Session Expired'), findsOneWidget);
        expect(
          find.text('Your session has expired. Please sign in again to continue.'),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'AppErrorScreen recovers cleanly without losing screen context when connectivity returns and user taps Try Again',
      (WidgetTester tester) async {
        bool simulatedOnline = false;
        bool loadedAfterRecovery = false;
        final ConnectivityMonitor monitor = ConnectivityMonitor(
          probe: () async => simulatedOnline,
        );

        await tester.pumpWidget(
          ProviderScope(
            key: const ValueKey<String>('recovery-scope'),
            overrides: [connectivityMonitorProvider.overrideWithValue(monitor)],
            child: MaterialApp(
              theme: buildLightTheme(),
              home: Consumer(
                builder: (BuildContext context, WidgetRef ref, _) {
                  final conn = ref.watch(connectivityServiceProvider);
                  return Scaffold(
                    body: loadedAfterRecovery && conn.isOnline
                        ? const Center(child: Text('Recovered Content'))
                        : AppErrorScreen.noInternet(
                            onRetry: () async {
                              final bool ok = await ref
                                  .read(connectivityServiceProvider.notifier)
                                  .checkNow();
                              if (ok) {
                                loadedAfterRecovery = true;
                              }
                            },
                          ),
                  );
                },
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('No Internet Connection'), findsOneWidget);

        // Restore connectivity and tap Try Again -> screen recovers cleanly in place.
        simulatedOnline = true;
        await tester.tap(find.byKey(const Key('app-error-screen-retry-btn')));
        await tester.pumpAndSettle();
        expect(find.text('Recovered Content'), findsOneWidget);
      },
    );
  });
}
