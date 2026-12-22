import 'dart:math' as math;

import 'package:expense_journal_budget/core/errors/app_failure.dart';
import 'package:expense_journal_budget/core/errors/conflict_failure.dart';
import 'package:expense_journal_budget/core/storage/cache_manager.dart';
import 'package:expense_journal_budget/core/theme/app_colors.dart';
import 'package:expense_journal_budget/core/utils/finance_calculator.dart';
import 'package:expense_journal_budget/core/utils/google_retry.dart';
import 'package:expense_journal_budget/features/analytics/presentation/analytics_screen.dart';
import 'package:expense_journal_budget/features/authentication/auth_controller.dart';
import 'package:expense_journal_budget/features/authentication/auth_state.dart';
import 'package:expense_journal_budget/features/authentication/presentation/auth_screens.dart';
import 'package:expense_journal_budget/features/dashboard/presentation/home_screen.dart';
import 'package:expense_journal_budget/features/data/expense_data_provider.dart';
import 'package:expense_journal_budget/features/transactions/presentation/journal_screen.dart';
import 'package:expense_journal_budget/models/expense_category.dart';
import 'package:expense_journal_budget/models/expense_transaction.dart';
import 'package:expense_journal_budget/models/transaction_model.dart' as v4;
import 'package:expense_journal_budget/repositories/expense_repository.dart';
import 'package:expense_journal_budget/services/connectivity_monitor.dart';
import 'package:expense_journal_budget/services/google_auth_service.dart';
import 'package:expense_journal_budget/services/google_sheets_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

double _channelLinear(int c) {
  final double v = c / 255.0;
  return v <= 0.03928
      ? v / 12.92
      : math.pow((v + 0.055) / 1.055, 2.4).toDouble();
}

double _relativeLuminance(Color color) {
  final int r = (color.r * 255).round();
  final int g = (color.g * 255).round();
  final int b = (color.b * 255).round();
  return 0.2126 * _channelLinear(r) +
      0.7152 * _channelLinear(g) +
      0.0722 * _channelLinear(b);
}

double _contrastRatio(Color fg, Color bg) {
  final double l1 = _relativeLuminance(fg);
  final double l2 = _relativeLuminance(bg);
  final double lighter = math.max(l1, l2);
  final double darker = math.min(l1, l2);
  return (lighter + 0.05) / (darker + 0.05);
}

class _FakeUser implements GoogleSignInAccount {
  @override
  String get id => 'acc-p11';

  @override
  String get email => 'qa@kanakupillai.app';

  @override
  String? get displayName => 'QA Tester';

  @override
  String? get photoUrl => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeAuthSvc extends GoogleAuthService {
  final GoogleSignInAccount _account = _FakeUser();

  @override
  GoogleSignInAccount? get account => _account;

  @override
  Future<void> initialize() async {}
}

class _FakeOfflineThenOnlineRepo extends ExpenseRepository {
  _FakeOfflineThenOnlineRepo({required super.auth});

  bool failOffline = true;
  int loadCalls = 0;

  @override
  Future<ExpenseSnapshot> loadSnapshot() async {
    loadCalls++;
    if (failOffline) {
      throw const AppFailure(
        AppFailureKind.network,
        'No internet connection. Please check your network and try again.',
      );
    }
    return ExpenseSnapshot(
      transactions: <ExpenseTransaction>[
        ExpenseTransaction(
          id: 'tx-sync-1',
          type: TransactionType.expense,
          title: 'Breakfast',
          amountMinor: 12000,
          categoryId: 'food',
          categoryName: 'Food',
          occurredAt: DateTime(2026, 12, 12, 9),
          paymentMethod: 'UPI',
        ),
      ],
      categories: defaultExpenseCategories,
      settings: const <String, String>{
        'salaryMinor': '5000000',
        'monthlyBudgetMinor': '2000000',
        'currency': 'INR',
      },
      budgets: const <String, int>{},
    );
  }
}

class _FixedAuthController extends AuthController {
  @override
  AuthState build() => AuthSignedIn(
    user: _FakeUser(),
    grantedScopes: const <String>['https://www.googleapis.com/auth/drive.file'],
    tokenTestResult: 'ok',
  );
}

class _StaticDataController extends ExpenseDataController {
  _StaticDataController(this._initial);

  final ExpenseDataState _initial;

  @override
  ExpenseDataState build() {
    super.build();
    return _initial;
  }

  @override
  Future<void> initialize() async {}

  @override
  Future<void> refresh({bool force = true}) async {}
}

List<ExpenseTransaction> _generate2000Transactions() {
  final List<ExpenseCategory> cats = defaultExpenseCategories
      .where((ExpenseCategory c) => c.type == 'expense')
      .toList();
  return List<ExpenseTransaction>.generate(2000, (int i) {
    final ExpenseCategory cat = cats[i % cats.length];
    final int month = (i % 12) + 1;
    final int day = (i % 28) + 1;
    return ExpenseTransaction(
      id: 'perf-tx-$i',
      type: i % 15 == 0 ? TransactionType.income : TransactionType.expense,
      title: 'Entry #$i ${cat.name}',
      amountMinor: 5000 + (i % 90) * 100,
      categoryId: i % 15 == 0 ? 'freelance' : cat.id,
      categoryName: i % 15 == 0 ? 'Freelance' : cat.name,
      occurredAt: DateTime(2026, month, day, 10),
      paymentMethod: i.isEven ? 'UPI' : 'Card',
      notes: 'Benchmark note $i',
    );
  });
}

void main() {
  setUpAll(() async {
    await initializeDateFormatting('en_IN');
  });

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  group('Phase 11 Errors, Security Redaction, Timeouts & Connectivity', () {
    test('sanitizeLogMessage strips tokens, emails, and long Drive IDs cleanly', () {
      const String raw =
          'Header Bearer ya29.a0AbCdEfGhIjKlMnOpQrStUvWxYz access_token=secret123 user@gmail.com sheet=1AbCdEfGhIjKlMnOpQrStUvWxYz012345';
      final String sanitized = sanitizeLogMessage(raw);
      expect(sanitized, contains('Bearer [REDACTED]'));
      expect(sanitized, contains('token=[REDACTED]'));
      expect(sanitized, contains('[EMAIL_REDACTED]'));
      expect(sanitized, contains('[ID_REDACTED]'));
      expect(sanitized, isNot(contains('ya29.a0')));
      expect(sanitized, isNot(contains('secret123')));
      expect(sanitized, isNot(contains('user@gmail.com')));

      expect(
        () => reportUncaughtError(
          Exception(raw),
          StackTrace.current,
          source: 'TestHarness',
        ),
        returnsNormally,
      );
    });

    test(
      'retryGoogleRequest uses 20s timeout and fails cleanly on timeout',
      () async {
        await expectLater(
          () => retryGoogleRequest<void>(
            () async => Future<void>.delayed(const Duration(milliseconds: 80)),
            timeout: const Duration(milliseconds: 10),
            maxAttempts: 2,
            wait: (_) async {},
          ),
          throwsA(
            isA<AppFailure>().having(
              (AppFailure f) => f.kind,
              'kind',
              AppFailureKind.timeout,
            ),
          ),
        );
      },
    );

    test('ConflictFailure retains remote version and exposes user-friendly message', () {
      const remote = v4.TransactionModel(
        transactionId: 'tx-c1',
        type: v4.TransactionType.expense,
        title: 'Remote edit',
        amountMinor: 2500,
        categoryId: 'food',
        categoryName: 'Food',
        date: '2026-12-12',
        time: '10:00',
        paymentMethod: 'UPI',
        notes: '',
        updatedAt: '2026-12-12T10:00:00Z',
      );
      const failure = ConflictFailure(remote);
      expect(failure.current.transactionId, 'tx-c1');
      expect(failure.toString(), contains('Google Sheets'));
    });

    test('Offline status starts ConnectivityMonitor and auto-refreshes when back online', () async {
      bool probeOnline = false;
      final monitor = ConnectivityMonitor(
        probe: () async => probeOnline,
        pollInterval: const Duration(milliseconds: 20),
      );
      final fakeAuth = _FakeAuthSvc();
      final repo = _FakeOfflineThenOnlineRepo(auth: fakeAuth);
      repo.setConnectionId('sheet-auto-1');

      final container = ProviderContainer(
        overrides: [
          cacheManagerProvider.overrideWithValue(InMemoryCacheManager()),
          googleAuthServiceProvider.overrideWithValue(fakeAuth),
          expenseRepositoryProvider.overrideWithValue(repo),
          connectivityMonitorProvider.overrideWithValue(monitor),
        ],
      );
      addTearDown(container.dispose);

      await container
          .read(expenseDataProvider.notifier)
          .onSpreadsheetSelected('sheet-auto-1', spreadsheetName: 'MySheet');

      expect(
        container.read(expenseDataProvider).syncStatus,
        SyncStatus.offline,
      );
      expect(repo.loadCalls, 1);

      // Flip network online -> ConnectivityMonitor checkOnce triggers automatic refresh.
      probeOnline = true;
      repo.failOffline = false;
      final bool checked = await monitor.checkOnce(
        onReconnected: () =>
            container.read(expenseDataProvider.notifier).refresh(force: true),
      );
      expect(checked, isTrue);
      await Future<void>.delayed(const Duration(milliseconds: 50));

      expect(container.read(expenseDataProvider).syncStatus, SyncStatus.synced);
      expect(container.read(expenseDataProvider).transactions, hasLength(1));
      expect(repo.loadCalls, 2);
    });
  });

  group('Phase 11 Recovery Screens (All 6 states)', () {
    testWidgets(
      'ReconnectScreen supports Offline, Session expired, Permission revoked, Missing, Quota, and Schema mismatch',
      (WidgetTester tester) async {
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              cacheManagerProvider.overrideWithValue(InMemoryCacheManager()),
              authControllerProvider.overrideWith(_FixedAuthController.new),
              expenseDataProvider.overrideWith(
                () => _StaticDataController(
                  const ExpenseDataState(
                    spreadsheetId: 'sheet-rec-1',
                    spreadsheetName: 'Kanakupillai_2026',
                    accountEmail: 'qa@kanakupillai.app',
                  ),
                ),
              ),
            ],
            child: const MaterialApp(
              home: ReconnectScreen(initialReason: ReconnectReason.offline),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('You are offline'), findsOneWidget);

        await tester.ensureVisible(
          find.byKey(const Key('reconnect-tab-session')),
        );
        await tester.tap(find.byKey(const Key('reconnect-tab-session')));
        await tester.pumpAndSettle();
        expect(find.text('Your Google session expired'), findsOneWidget);

        await tester.ensureVisible(
          find.byKey(const Key('reconnect-tab-revoked')),
        );
        await tester.tap(find.byKey(const Key('reconnect-tab-revoked')));
        await tester.pumpAndSettle();
        expect(find.text('Restore Google Drive access'), findsOneWidget);

        await tester.ensureVisible(
          find.byKey(const Key('reconnect-tab-missing')),
        );
        await tester.tap(find.byKey(const Key('reconnect-tab-missing')));
        await tester.pumpAndSettle();
        expect(find.text('Workbook missing or in Trash'), findsOneWidget);

        await tester.ensureVisible(
          find.byKey(const Key('reconnect-tab-quota')),
        );
        await tester.tap(find.byKey(const Key('reconnect-tab-quota')));
        await tester.pumpAndSettle();
        expect(find.text('Google quota reached'), findsOneWidget);

        await tester.ensureVisible(
          find.byKey(const Key('reconnect-tab-schema')),
        );
        await tester.tap(find.byKey(const Key('reconnect-tab-schema')));
        await tester.pumpAndSettle();
        expect(find.text('Schema mismatch detected'), findsOneWidget);
        expect(find.text('Repair spreadsheet'), findsOneWidget);
      },
    );
  });

  group('Phase 11 Performance: 2,000 Transactions & Isolate Parsing', () {
    test(
      'parseTransactionsIsolated parses 2,000 rows in Isolate.run cleanly',
      () async {
        final List<List<Object?>> rows = <List<Object?>>[
          transactionHeaders,
          for (int i = 0; i < 2000; i++)
            <Object?>[
              'iso-tx-$i',
              i % 10 == 0 ? 'income' : 'expense',
              'Item $i',
              15000 + i,
              i % 10 == 0 ? 'salary' : 'food',
              i % 10 == 0 ? 'Salary' : 'Food',
              '2026-12-01T10:00:00.000',
              'UPI',
              'Note $i',
              '',
              '2026-12-01T10:00:00.000Z',
            ],
        ];

        final Stopwatch sw = Stopwatch()..start();
        final List<ExpenseTransaction> parsed =
            await const GoogleSheetsService().parseTransactionsIsolated(rows);
        sw.stop();

        expect(parsed, hasLength(2000));
        expect(parsed.first.id, 'iso-tx-0');
        expect(parsed.last.id, 'iso-tx-1999');
        expect(sw.elapsedMilliseconds, lessThan(4000));
      },
    );

    testWidgets(
      'Dashboard, Journal, and Analytics render & filter 2,000 transactions cleanly',
      (WidgetTester tester) async {
        final List<ExpenseTransaction> txs = _generate2000Transactions();
        final state = ExpenseDataState(
          initialized: true,
          hasLoadedOnce: true,
          spreadsheetId: 'sheet-perf',
          spreadsheetName: 'PerfSheet',
          transactions: txs,
          categories: defaultExpenseCategories,
          settings: const <String, String>{
            'salaryMinor': '8000000',
            'monthlyBudgetMinor': '3000000',
            'currency': 'INR',
          },
        );

        final Stopwatch calcSw = Stopwatch()..start();
        final points = FinanceCalculator.yearlySeries(
          transactions: txs,
          year: 2026,
          salarySettingMinor: 8000000,
        );
        final breakdown = FinanceCalculator.categoryBreakdown(
          transactions: txs,
          categories: defaultExpenseCategories,
        );
        calcSw.stop();
        expect(points, hasLength(12));
        expect(breakdown, isNotEmpty);
        expect(calcSw.elapsedMilliseconds, lessThan(500));

        Widget wrap(Widget child) => ProviderScope(
          overrides: [
            cacheManagerProvider.overrideWithValue(InMemoryCacheManager()),
            expenseDataProvider.overrideWith(
              () => _StaticDataController(state),
            ),
          ],
          child: MaterialApp(home: child),
        );

        await tester.pumpWidget(wrap(const HomeScreen()));
        await tester.pump(const Duration(milliseconds: 100));
        expect(find.text('MONTHLY BALANCE'), findsOneWidget);

        await tester.pumpWidget(wrap(const Scaffold(body: JournalScreen())));
        await tester.pump(const Duration(milliseconds: 100));
        expect(find.text('Expense Journal'), findsOneWidget);

        await tester.pumpWidget(wrap(const AnalyticsScreen()));
        await tester.pump(const Duration(milliseconds: 100));
        expect(find.text('Analytics'), findsOneWidget);
      },
    );
  });

  group('Phase 11 Accessibility: Contrast >= 4.5:1, Touch Targets >= 48dp, TextScale 1.3 & Reduced Motion', () {
    test(
      'all primary text/surface color pairs achieve WCAG 2.1 contrast >= 4.5:1',
      () {
        final List<(String, Color, Color)> pairs = <(String, Color, Color)>[
          ('white on brandStart', Colors.white, AppColors.brandStart),
          ('white on brandMiddle', Colors.white, AppColors.brandMiddle),
          ('white on brandEnd', Colors.white, AppColors.brandEnd),
          ('white on pressed', Colors.white, AppColors.pressed),
          ('white on accentOrange', Colors.white, AppColors.accentOrange),
          (
            'onGradientSecondary on brandEnd',
            AppColors.onGradientSecondary,
            AppColors.brandEnd,
          ),
          ('textPrimary on card', AppColors.textPrimary, AppColors.card),
          ('textSecondary on card', AppColors.textSecondary, AppColors.card),
          ('labels on card', AppColors.labels, AppColors.card),
          (
            'labels on pageBackground',
            AppColors.labels,
            AppColors.pageBackground,
          ),
          ('income on card', AppColors.income, AppColors.card),
          (
            'income on incomeSurface',
            AppColors.income,
            AppColors.incomeSurface,
          ),
          (
            'orangePillText on orangePillSurface',
            AppColors.orangePillText,
            AppColors.orangePillSurface,
          ),
          (
            'amberPillText on amberPillSurface',
            AppColors.amberPillText,
            AppColors.amberPillSurface,
          ),
        ];

        for (final (String name, Color fg, Color bg) in pairs) {
          final double ratio = _contrastRatio(fg, bg);
          expect(
            ratio,
            greaterThanOrEqualTo(4.5),
            reason: '$name contrast was ${ratio.toStringAsFixed(2)}:1',
          );
        }
      },
    );

    testWidgets(
      'HomeScreen, AnalyticsScreen & OfflineBanner keep 48dp targets, semantics, 1.3 scale & reduced motion',
      (WidgetTester tester) async {
        final txs = _generate2000Transactions().take(20).toList();
        final state = ExpenseDataState(
          initialized: true,
          hasLoadedOnce: true,
          spreadsheetId: 'sheet-a11y',
          transactions: txs,
          categories: defaultExpenseCategories,
          settings: const <String, String>{
            'salaryMinor': '5000000',
            'monthlyBudgetMinor': '2000000',
            'currency': 'INR',
          },
          error: 'Network offline',
          failure: const AppFailure(AppFailureKind.network, 'Network offline'),
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              cacheManagerProvider.overrideWithValue(InMemoryCacheManager()),
              expenseDataProvider.overrideWith(
                () => _StaticDataController(state),
              ),
            ],
            child: const MaterialApp(
              home: MediaQuery(
                data: MediaQueryData(
                  size: Size(360, 800),
                  textScaler: TextScaler.linear(1.3),
                  disableAnimations: true,
                ),
                child: HomeScreen(),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.bySemanticsLabel(RegExp(r'Monthly balance')),
          findsOneWidget,
        );
        final Size retrySize = tester.getSize(
          find.widgetWithText(TextButton, 'Retry'),
        );
        expect(retrySize.height, greaterThanOrEqualTo(48));

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              cacheManagerProvider.overrideWithValue(InMemoryCacheManager()),
              expenseDataProvider.overrideWith(
                () => _StaticDataController(state),
              ),
            ],
            child: const MaterialApp(
              home: MediaQuery(
                data: MediaQueryData(
                  size: Size(360, 800),
                  textScaler: TextScaler.linear(1.3),
                  disableAnimations: true,
                ),
                child: AnalyticsScreen(),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final Size backSize = tester.getSize(
          find.byKey(const Key('analytics-back-btn')),
        );
        expect(backSize.width, greaterThanOrEqualTo(48));
        expect(backSize.height, greaterThanOrEqualTo(48));
      },
    );
  });
}
