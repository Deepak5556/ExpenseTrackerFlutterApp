import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:expense_journal_budget/app.dart';
import 'package:expense_journal_budget/core/errors/auth_failure.dart';
import 'package:expense_journal_budget/core/storage/cache_config.dart';
import 'package:expense_journal_budget/core/storage/cache_manager.dart';
import 'package:expense_journal_budget/features/authentication/auth_controller.dart';
import 'package:expense_journal_budget/features/authentication/auth_state.dart';
import 'package:expense_journal_budget/features/data/expense_data_provider.dart';
import 'package:expense_journal_budget/models/expense_category.dart';
import 'package:expense_journal_budget/models/expense_transaction.dart';
import 'package:expense_journal_budget/repositories/expense_repository.dart';
import 'package:expense_journal_budget/routing/app_router.dart';
import 'package:expense_journal_budget/services/google_auth_service.dart';

class _TestGoogleAccount implements GoogleSignInAccount {
  _TestGoogleAccount({
    required this.id,
    required this.email,
  });

  @override
  final String id;

  @override
  final String email;

  @override
  String? get displayName => 'Test User';

  @override
  String? get photoUrl => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _TestAuthorization implements GoogleSignInClientAuthorization {
  @override
  String get accessToken => 'test-memory-token';

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeGoogleAuthService extends GoogleAuthService {
  _FakeGoogleAuthService({
    this.restoredUser,
    this.interactiveUser,
    this.authorization,
    this.restoreThrowsNetwork = false,
    this.networkAvailable = true,
  });

  GoogleSignInAccount? restoredUser;
  GoogleSignInAccount? interactiveUser;
  GoogleSignInClientAuthorization? authorization;
  bool restoreThrowsNetwork;
  bool networkAvailable;

  int initializeCalls = 0;
  int restoreCalls = 0;
  int signOutCalls = 0;
  int verifyDriveCalls = 0;
  bool remoteDataDeleted = false;

  @override
  GoogleSignInAccount? get account => restoredUser;

  @override
  Stream<GoogleSignInAuthenticationEvent> get authenticationEvents =>
      const Stream<GoogleSignInAuthenticationEvent>.empty();

  @override
  Future<void> initialize() async {
    initializeCalls++;
  }

  @override
  Future<GoogleSignInAccount?> restore() async {
    restoreCalls++;
    if (restoreThrowsNetwork) {
      throw const AuthNetworkFailure();
    }
    return restoredUser;
  }

  @override
  Future<GoogleSignInAccount> authenticate() async {
    final user = interactiveUser ?? restoredUser;
    if (user == null) {
      throw const AuthCancelled();
    }
    restoredUser = user;
    return user;
  }

  @override
  Future<GoogleSignInClientAuthorization?> authorizationForScopes() async {
    return authorization;
  }

  @override
  Future<GoogleSignInClientAuthorization> requestScopes() async {
    return authorization ?? _TestAuthorization();
  }

  @override
  Future<String> verifyDriveAccess({bool allowPrompt = false}) async {
    verifyDriveCalls++;
    return restoredUser?.email ?? 'Connected';
  }

  @override
  Future<bool> hasNetworkConnectivity() async => networkAvailable;

  @override
  Future<void> signOut() async {
    signOutCalls++;
    restoredUser = null;
  }

  @override
  Future<void> disconnect() async {
    signOutCalls++;
    restoredUser = null;
  }
}

class _FakeExpenseRepository extends ExpenseRepository {
  _FakeExpenseRepository({
    required super.auth,
    this.throwOffline = false,
    this.throwMissing = false,
  });

  final bool throwOffline;
  final bool throwMissing;
  int snapshotLoadCount = 0;

  @override
  Future<String?> loadConnectionId() async => spreadsheetId;

  @override
  Future<ExpenseSnapshot> loadSnapshot() async {
    snapshotLoadCount++;
    if (throwOffline) {
      throw const SocketException('Offline');
    }
    if (throwMissing) {
      throw Exception('Requested entity was not found. (404)');
    }
    return ExpenseSnapshot(
      transactions: <ExpenseTransaction>[
        ExpenseTransaction(
          id: 'tx-synced',
          title: 'Synced Coffee',
          amountMinor: 25000,
          type: TransactionType.expense,
          categoryId: 'food',
          categoryName: 'Food',
          occurredAt: DateTime(2026, 12, 1),
          notes: 'From Sheets',
        ),
      ],
      categories: const <ExpenseCategory>[
        ExpenseCategory(
          id: 'food',
          name: 'Food',
          type: 'expense',
        ),
      ],
      settings: const <String, String>{
        'currency': 'INR',
        'salaryMinor': '8000000',
      },
      budgets: const <String, int>{},
    );
  }
}

void main() {
  setUpAll(() async {
    await initializeDateFormatting('en_IN');
  });

  group('7-Day Inactivity Timeout & Google Session Persistence', () {
    late DateTime fakeNow;
    late SharedPreferences prefs;
    late SharedPreferencesCacheManager cacheManager;

    setUp(() async {
      GoogleAuthService.resetForTesting();
      fakeNow = DateTime.utc(2026, 12, 1, 10, 0, 0);
      SharedPreferences.setMockInitialValues(<String, Object>{
        'onboarding_complete': true,
      });
      prefs = await SharedPreferences.getInstance();
      cacheManager = SharedPreferencesCacheManager(prefs);
    });

    Future<ProviderContainer> createBootContainer({
      required _FakeGoogleAuthService authService,
      _FakeExpenseRepository? repository,
      WidgetTester? tester,
    }) async {
      final container = ProviderContainer(
        overrides: [
          clockProvider.overrideWithValue(() => fakeNow),
          cacheManagerProvider.overrideWithValue(cacheManager),
          googleAuthServiceProvider.overrideWithValue(authService),
          if (repository != null)
            expenseRepositoryProvider.overrideWithValue(repository),
        ],
      );
      addTearDown(container.dispose);
      container.read(authControllerProvider);
      if (tester != null) {
        await tester.pump();
        await tester.pump();
      } else {
        await Future<void>.delayed(Duration.zero);
        await Future<void>.delayed(Duration.zero);
      }
      return container;
    }

    Future<String> resolveInitialRoute(
      WidgetTester tester,
      ProviderContainer container,
    ) async {
      final GoRouter router = createAppRouter(
        initialLocation: '/splash',
        authState: () => container.read(authControllerProvider),
        cacheManager: () => cacheManager,
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      return router.routerDelegate.currentConfiguration.uri.path;
    }

    Future<void> seedActiveSession({
      required String accountId,
      required String email,
      required String spreadsheetId,
      required String spreadsheetName,
      required int financialYear,
      required DateTime lastActiveUtc,
      String connectionStatus = 'connected',
    }) async {
      await cacheManager.saveAccountConnection(
        AccountSpreadsheetConnection(
          accountId: accountId,
          accountEmail: email,
          spreadsheetId: spreadsheetId,
          spreadsheetName: spreadsheetName,
          financialYear: financialYear,
          connectionStatus: connectionStatus,
          lastValidatedAt: lastActiveUtc,
        ),
      );
      await cacheManager.saveFinancialCache(
        CachedFinancialSnapshot(
          spreadsheetId: spreadsheetId,
          accountId: accountId,
          transactions: <ExpenseTransaction>[
            ExpenseTransaction(
              id: 'tx-cached',
              title: 'Cached Metro',
              amountMinor: 12000,
              type: TransactionType.expense,
              categoryId: 'travel',
              categoryName: 'Travel',
              occurredAt: DateTime(2026, 11, 30),
            ),
          ],
          categories: const <ExpenseCategory>[],
          settings: const <String, String>{
            'currency': 'INR',
            'salaryMinor': '6000000',
          },
          budgets: const <String, int>{},
          cachedAt: lastActiveUtc,
        ),
      );
      await cacheManager.setAuthenticatedAccountId(accountId);
      await cacheManager.setConnectedAccountEmail(email);
      await cacheManager.setSessionStatus('active');
      await cacheManager.setLoginTimestamp(lastActiveUtc);
      await cacheManager.setLastActiveTimestamp(lastActiveUtc);
    }

    test('Centralized inactivityTimeout constant is exactly 10 days', () {
      expect(inactivityTimeout, const Duration(days: 10));
      expect(
        CachePolicyConfig.sessionInactivityTimeout,
        const Duration(days: 10),
      );
    });

    test(
      'Scenario 1: First-time login authenticates, saves session metadata, and redirects to /home once sheet selected',
      () async {
        final user = _TestGoogleAccount(id: 'uid-1', email: 'user@gmail.com');
        final authService = _FakeGoogleAuthService(
          restoredUser: null,
          interactiveUser: user,
          authorization: _TestAuthorization(),
        );
        final container = await createBootContainer(authService: authService);

        expect(container.read(authControllerProvider), isA<AuthSignedOut>());

        await container.read(authControllerProvider.notifier).signIn();
        final authState = container.read(authControllerProvider);
        expect(authState, isA<AuthSignedIn>());

        expect(prefs.getString('authenticated_account_id'), 'uid-1');
        expect(prefs.getString('session_status'), 'active');
        expect(
          prefs.getString('login_timestamp'),
          fakeNow.toUtc().toIso8601String(),
        );
        expect(
          prefs.getString('last_active_timestamp'),
          fakeNow.toUtc().toIso8601String(),
        );

        await cacheManager.saveAccountConnection(
          AccountSpreadsheetConnection(
            accountId: 'uid-1',
            accountEmail: 'user@gmail.com',
            spreadsheetId: 'sheet-abc',
            spreadsheetName: 'Expense_Tracker_Data',
            financialYear: 2026,
            lastValidatedAt: fakeNow,
          ),
        );
        expect(prefs.getString('selected_spreadsheet_id'), 'sheet-abc');
        expect(
          prefs.getString('selected_spreadsheet_name'),
          'Expense_Tracker_Data',
        );
        expect(prefs.getInt('selected_financial_year'), 2026);
      },
    );

    testWidgets(
      'Scenarios 2, 3, 4: Reopening after 1 minute, 1 day, or 9 days (9d 23h) restores session directly without login',
      (WidgetTester tester) async {
        final user = _TestGoogleAccount(id: 'uid-1', email: 'user@gmail.com');
        final initialTime = DateTime.utc(2026, 12, 1, 10, 0, 0);

        for (final Duration elapsed in const <Duration>[
          Duration(minutes: 1),
          Duration(days: 1),
          Duration(days: 9),
          Duration(days: 9, hours: 23),
        ]) {
          await seedActiveSession(
            accountId: user.id,
            email: user.email,
            spreadsheetId: 'sheet-abc',
            spreadsheetName: 'Expense_Tracker_Data',
            financialYear: 2026,
            lastActiveUtc: initialTime,
          );
          fakeNow = initialTime.add(elapsed);

          final authService = _FakeGoogleAuthService(
            restoredUser: user,
            authorization: _TestAuthorization(),
          );
          final repo = _FakeExpenseRepository(auth: authService);
          final container = await createBootContainer(
            authService: authService,
            repository: repo,
            tester: tester,
          );

          expect(container.read(authControllerProvider), isA<AuthSignedIn>());
          expect(authService.signOutCalls, 0);
          expect(cacheManager.loginTimestamp, initialTime.toUtc());
          expect(cacheManager.lastActiveTimestamp, fakeNow.toUtc());
          expect(cacheManager.sessionStatus, 'active');
          expect(await resolveInitialRoute(tester, container), '/home');
          await container.read(expenseDataProvider.notifier).refresh(force: false);
        }
      },
    );

    testWidgets(
      'Scenarios 5 & 6: Reopening at exact 10 days or > 10 days triggers auto-logout and clears session/cache safely',
      (WidgetTester tester) async {
        final user = _TestGoogleAccount(id: 'uid-1', email: 'user@gmail.com');
        final initialTime = DateTime.utc(2026, 12, 1, 10, 0, 0);

        for (final Duration elapsed in const <Duration>[
          Duration(days: 10),
          Duration(days: 14),
        ]) {
          await seedActiveSession(
            accountId: user.id,
            email: user.email,
            spreadsheetId: 'sheet-abc',
            spreadsheetName: 'Expense_Tracker_Data',
            financialYear: 2026,
            lastActiveUtc: initialTime,
          );
          fakeNow = initialTime.add(elapsed);

          final authService = _FakeGoogleAuthService(
            restoredUser: user,
            authorization: _TestAuthorization(),
          );
          final container = await createBootContainer(
            authService: authService,
            tester: tester,
          );

          expect(container.read(authControllerProvider), isA<AuthSignedOut>());
          expect(authService.signOutCalls, 1);
          expect(authService.remoteDataDeleted, isFalse);
          expect(cacheManager.authenticatedAccountId, isNull);
          expect(cacheManager.spreadsheetId, isNull);
          expect(cacheManager.lastActiveTimestamp, isNull);
          expect(cacheManager.loginTimestamp, isNull);
          expect(
            cacheManager.getFinancialCache(user.id, 'sheet-abc'),
            isNull,
          );
          expect(await resolveInitialRoute(tester, container), '/login');
        }
      },
    );

    testWidgets(
      'Scenario 7: Backgrounding updates last_active_timestamp; resuming within 10d resets timer and after 10d forces logout & /login',
      (WidgetTester tester) async {
        final user = _TestGoogleAccount(id: 'uid-1', email: 'user@gmail.com');
        await seedActiveSession(
          accountId: user.id,
          email: user.email,
          spreadsheetId: 'sheet-abc',
          spreadsheetName: 'Expense_Tracker_Data',
          financialYear: 2026,
          lastActiveUtc: fakeNow,
        );
        final authService = _FakeGoogleAuthService(
          restoredUser: user,
          authorization: _TestAuthorization(),
        );
        final repo = _FakeExpenseRepository(auth: authService);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              clockProvider.overrideWithValue(() => fakeNow),
              cacheManagerProvider.overrideWithValue(cacheManager),
              googleAuthServiceProvider.overrideWithValue(authService),
              expenseRepositoryProvider.overrideWithValue(repo),
            ],
            child: const ExpenseJournalApp(),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        final container = ProviderScope.containerOf(
          tester.element(find.byType(ExpenseJournalApp)),
        );
        expect(container.read(authControllerProvider), isA<AuthSignedIn>());

        // Simulate app entering background 30 minutes later.
        fakeNow = fakeNow.add(const Duration(minutes: 30));
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
        await tester.pump();
        expect(cacheManager.lastActiveTimestamp, fakeNow.toUtc());

        // Resume within 10 days (9 days later): stays signed in and resets 10-day timer.
        fakeNow = fakeNow.add(const Duration(days: 9));
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        expect(container.read(authControllerProvider), isA<AuthSignedIn>());
        expect(cacheManager.lastActiveTimestamp, fakeNow.toUtc());

        // Pause, then resume 10 days later: auto-logout -> /login.
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
        await tester.pump();
        fakeNow = fakeNow.add(const Duration(days: 10));
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        expect(container.read(authControllerProvider), isA<AuthSignedOut>());
        expect(authService.signOutCalls, 1);
        expect(
          container
              .read(appRouterProvider)
              .routerDelegate
              .currentConfiguration
              .uri
              .path,
          '/login',
        );
      },
    );

    test(
      'Scenarios 8 & 9: Process kill / device restart loads cached dashboard immediately and syncs cleanly',
      () async {
        final user = _TestGoogleAccount(id: 'uid-1', email: 'user@gmail.com');
        await seedActiveSession(
          accountId: user.id,
          email: user.email,
          spreadsheetId: 'sheet-abc',
          spreadsheetName: 'Expense_Tracker_Data',
          financialYear: 2026,
          lastActiveUtc: fakeNow,
        );

        // Simulate cold restart with fresh SharedPreferencesCacheManager & container
        // 3 days later (within 7 days).
        fakeNow = fakeNow.add(const Duration(days: 3));
        final freshPrefs = await SharedPreferences.getInstance();
        final freshCache = SharedPreferencesCacheManager(freshPrefs);
        final authService = _FakeGoogleAuthService(
          restoredUser: user,
          authorization: _TestAuthorization(),
        );
        final repo = _FakeExpenseRepository(auth: authService);

        final container = ProviderContainer(
          overrides: [
            clockProvider.overrideWithValue(() => fakeNow),
            cacheManagerProvider.overrideWithValue(freshCache),
            googleAuthServiceProvider.overrideWithValue(authService),
            expenseRepositoryProvider.overrideWithValue(repo),
          ],
        );
        addTearDown(container.dispose);

        container.read(authControllerProvider);
        // Immediately on build(), cached financial data is present before sync finishes.
        final initialData = container.read(expenseDataProvider);
        expect(initialData.hasLoadedOnce, isTrue);
        expect(initialData.isFromCache, isTrue);
        expect(initialData.transactions.single.title, 'Cached Metro');

        await Future<void>.delayed(Duration.zero);
        await Future<void>.delayed(Duration.zero);
        expect(container.read(authControllerProvider), isA<AuthSignedIn>());

        await container.read(expenseDataProvider.notifier).initialize();
        final syncedData = container.read(expenseDataProvider);
        expect(syncedData.transactions.single.title, 'Synced Coffee');
        expect(repo.snapshotLoadCount, 1);
      },
    );

    testWidgets(
      'Scenario 10: Revoked authorization forces re-authentication cleanly',
      (WidgetTester tester) async {
        final user = _TestGoogleAccount(id: 'uid-1', email: 'user@gmail.com');
        await seedActiveSession(
          accountId: user.id,
          email: user.email,
          spreadsheetId: 'sheet-abc',
          spreadsheetName: 'Expense_Tracker_Data',
          financialYear: 2026,
          lastActiveUtc: fakeNow,
        );
        fakeNow = fakeNow.add(const Duration(hours: 2));

        // Platform returns account, but OAuth Drive authorization was revoked (null).
        final authService = _FakeGoogleAuthService(
          restoredUser: user,
          authorization: null,
        );
        final container = await createBootContainer(
          authService: authService,
          tester: tester,
        );

        expect(
          container.read(authControllerProvider),
          isA<AuthNeedsAuthorization>(),
        );
        expect(await resolveInitialRoute(tester, container), '/login');
      },
    );

    testWidgets(
      'Scenario 11: Switching Google accounts isolates spreadsheet metadata',
      (WidgetTester tester) async {
        await seedActiveSession(
          accountId: 'uid-alice',
          email: 'alice@gmail.com',
          spreadsheetId: 'sheet-alice',
          spreadsheetName: 'Alice_Sheet',
          financialYear: 2026,
          lastActiveUtc: fakeNow,
        );

        final bob = _TestGoogleAccount(id: 'uid-bob', email: 'bob@gmail.com');
        final authService = _FakeGoogleAuthService(
          restoredUser: bob,
          authorization: _TestAuthorization(),
        );
        final container = await createBootContainer(
          authService: authService,
          tester: tester,
        );

        expect(container.read(authControllerProvider), isA<AuthSignedIn>());
        expect(cacheManager.authenticatedAccountId, 'uid-bob');
        // Alice's spreadsheet is not leaked as Bob's active spreadsheet.
        expect(cacheManager.spreadsheetId, isNull);
        expect(
          await resolveInitialRoute(tester, container),
          '/select-spreadsheet',
        );
      },
    );

    testWidgets(
      'Scenario 12: Missing spreadsheet routes cleanly to /select-spreadsheet while keeping session',
      (WidgetTester tester) async {
        final user = _TestGoogleAccount(id: 'uid-1', email: 'user@gmail.com');
        await seedActiveSession(
          accountId: user.id,
          email: user.email,
          spreadsheetId: 'missing-sheet',
          spreadsheetName: 'Missing_Sheet',
          financialYear: 2026,
          lastActiveUtc: fakeNow,
          connectionStatus: 'missing',
        );
        final authService = _FakeGoogleAuthService(
          restoredUser: user,
          authorization: _TestAuthorization(),
        );
        final container = await createBootContainer(
          authService: authService,
          tester: tester,
        );

        expect(container.read(authControllerProvider), isA<AuthSignedIn>());
        expect(authService.signOutCalls, 0);
        expect(cacheManager.spreadsheetId, isNull);
        expect(cacheManager.authenticatedAccountId, user.id);
        expect(cacheManager.sessionStatus, 'active');
        expect(
          await resolveInitialRoute(tester, container),
          '/select-spreadsheet',
        );
      },
    );

    testWidgets(
      'Scenario 13: Deleted spreadsheet detected during sync invalidates connection only, keeps Google account active, and routes to /select-spreadsheet',
      (WidgetTester tester) async {
        final user = _TestGoogleAccount(id: 'uid-1', email: 'user@gmail.com');
        await seedActiveSession(
          accountId: user.id,
          email: user.email,
          spreadsheetId: 'deleted-sheet',
          spreadsheetName: 'Deleted_Sheet',
          financialYear: 2026,
          lastActiveUtc: fakeNow,
        );
        final authService = _FakeGoogleAuthService(
          restoredUser: user,
          authorization: _TestAuthorization(),
        );
        final repo = _FakeExpenseRepository(
          auth: authService,
          throwMissing: true,
        );
        final container = await createBootContainer(
          authService: authService,
          repository: repo,
          tester: tester,
        );

        expect(container.read(authControllerProvider), isA<AuthSignedIn>());
        expect(await resolveInitialRoute(tester, container), '/home');

        await container.read(expenseDataProvider.notifier).refresh(force: true);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        expect(container.read(authControllerProvider), isA<AuthSignedIn>());
        expect(authService.signOutCalls, 0);
        expect(authService.remoteDataDeleted, isFalse);
        expect(cacheManager.spreadsheetId, isNull);
        expect(
          cacheManager.getAccountConnection(user.id)?.connectionStatus,
          'missing',
        );
        expect(cacheManager.authenticatedAccountId, user.id);
      },
    );

    test(
      'Scenario 14: Manual logout signs out SDK, clears metadata & cache, and preserves remote Drive files',
      () async {
        final user = _TestGoogleAccount(id: 'uid-1', email: 'user@gmail.com');
        await seedActiveSession(
          accountId: user.id,
          email: user.email,
          spreadsheetId: 'sheet-abc',
          spreadsheetName: 'Expense_Tracker_Data',
          financialYear: 2026,
          lastActiveUtc: fakeNow,
        );
        final authService = _FakeGoogleAuthService(
          restoredUser: user,
          authorization: _TestAuthorization(),
        );
        final container = await createBootContainer(authService: authService);

        expect(container.read(authControllerProvider), isA<AuthSignedIn>());

        await container.read(authControllerProvider.notifier).signOut();

        expect(container.read(authControllerProvider), isA<AuthSignedOut>());
        expect(authService.signOutCalls, 1);
        expect(authService.remoteDataDeleted, isFalse);
        expect(prefs.getString('authenticated_account_id'), isNull);
        expect(prefs.getString('selected_spreadsheet_id'), isNull);
        expect(prefs.getString('last_active_timestamp'), isNull);
        expect(prefs.getString('login_timestamp'), isNull);
        expect(prefs.getString('session_status'), 'signed_out');
        expect(cacheManager.getFinancialCache(user.id, 'sheet-abc'), isNull);
      },
    );

    testWidgets(
      'Scenario 15: Internet unavailable during startup within 10 days keeps cached session & dashboard without forcing logout',
      (WidgetTester tester) async {
        final user = _TestGoogleAccount(id: 'uid-1', email: 'user@gmail.com');
        await seedActiveSession(
          accountId: user.id,
          email: user.email,
          spreadsheetId: 'sheet-abc',
          spreadsheetName: 'Expense_Tracker_Data',
          financialYear: 2026,
          lastActiveUtc: fakeNow,
        );
        fakeNow = fakeNow.add(const Duration(days: 5));

        final authService = _FakeGoogleAuthService(
          restoredUser: null,
          restoreThrowsNetwork: false,
          networkAvailable: false,
          authorization: null,
        );
        final repo = _FakeExpenseRepository(
          auth: authService,
          throwOffline: true,
        );
        final container = await createBootContainer(
          authService: authService,
          repository: repo,
          tester: tester,
        );

        final authState = container.read(authControllerProvider);
        expect(authState, isA<AuthSignedIn>());
        expect(authState.account?.email, 'user@gmail.com');
        expect((authState as AuthSignedIn).user, isA<CachedGoogleAccount>());
        expect(await resolveInitialRoute(tester, container), '/home');
        expect(cacheManager.sessionStatus, 'active');

        final data = container.read(expenseDataProvider);
        expect(data.hasLoadedOnce, isTrue);
        expect(data.transactions.single.title, 'Cached Metro');
      },
    );

    test(
      'Stored account ID alone does NOT keep user authenticated when online SDK restore returns null',
      () async {
        await seedActiveSession(
          accountId: 'uid-1',
          email: 'user@gmail.com',
          spreadsheetId: 'sheet-abc',
          spreadsheetName: 'Expense_Tracker_Data',
          financialYear: 2026,
          lastActiveUtc: fakeNow,
        );
        final authService = _FakeGoogleAuthService(
          restoredUser: null,
          networkAvailable: true,
        );
        final container = await createBootContainer(authService: authService);

        expect(container.read(authControllerProvider), isA<AuthSignedOut>());
        expect(prefs.getString('authenticated_account_id'), isNull);
      },
    );

    test(
      'Corrupted or missing last_active_timestamp with active session expires safely to login',
      () async {
        final user = _TestGoogleAccount(id: 'uid-1', email: 'user@gmail.com');
        await seedActiveSession(
          accountId: user.id,
          email: user.email,
          spreadsheetId: 'sheet-abc',
          spreadsheetName: 'Expense_Tracker_Data',
          financialYear: 2026,
          lastActiveUtc: fakeNow,
        );
        await prefs.setString('last_active_timestamp', 'not-a-valid-date');

        final authService = _FakeGoogleAuthService(
          restoredUser: user,
          authorization: _TestAuthorization(),
        );
        final container = await createBootContainer(authService: authService);

        expect(container.read(authControllerProvider), isA<AuthSignedOut>());
        expect(authService.signOutCalls, 1);
        expect(prefs.getString('authenticated_account_id'), isNull);
      },
    );
  });
}
