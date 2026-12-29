import 'package:expense_journal_budget/core/config/app_info.dart';
import 'package:expense_journal_budget/core/storage/cache_manager.dart';
import 'package:expense_journal_budget/core/theme/app_theme.dart';
import 'package:expense_journal_budget/core/utils/sharing_calculator.dart';
import 'package:expense_journal_budget/features/data/expense_data_provider.dart';
import 'package:expense_journal_budget/features/settings/notification_settings_controller.dart';
import 'package:expense_journal_budget/features/settings/presentation/appearance_settings_screen.dart';
import 'package:expense_journal_budget/features/settings/presentation/settings_screen.dart';
import 'package:expense_journal_budget/features/settings/presentation/testing_screen.dart';
import 'package:expense_journal_budget/features/splits/presentation/person_split_detail_screen.dart';
import 'package:expense_journal_budget/features/splits/presentation/repayment_detail_screen.dart';
import 'package:expense_journal_budget/features/splits/presentation/splits_settlements_screen.dart';
import 'package:expense_journal_budget/models/expense_allocation_model.dart';
import 'package:expense_journal_budget/models/expense_transaction.dart';
import 'package:expense_journal_budget/models/person_model.dart';
import 'package:expense_journal_budget/models/repayment_model.dart';
import 'package:expense_journal_budget/models/repayment_payment_model.dart';
import 'package:expense_journal_budget/models/settlement_model.dart';
import 'package:expense_journal_budget/repositories/expense_repository.dart';
import 'package:expense_journal_budget/services/connectivity_monitor.dart';
import 'package:expense_journal_budget/services/google_auth_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _TestExpenseDataController extends ExpenseDataController {
  _TestExpenseDataController(this._initial);

  final ExpenseDataState _initial;

  @override
  ExpenseDataState build() {
    super.build();
    return _initial;
  }

  @override
  Future<void> initialize({bool forceRefresh = false}) async {}

  @override
  Future<void> refresh({bool force = false}) async {}
}

class _StubExpenseRepo extends ExpenseRepository {
  _StubExpenseRepo() : super(auth: GoogleAuthService());
}

void main() {
  setUpAll(() async {
    await initializeDateFormatting('en_IN');
  });

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  group('Phase 1: Unified You Owe Settlement & Repayable Income Integration', () {
    const PersonModel personA = PersonModel(id: 'p-a', name: 'Person A');
    const PersonModel personB = PersonModel(id: 'p-b', name: 'Person B');

    test('₹415 repayable Income (From: Person A) flows into You Owe -> ₹200 partial -> ₹215 paid -> ₹0', () {
      final DateTime day = DateTime(2026, 12, 20, 14);
      final ExpenseTransaction repayableInc = ExpenseTransaction(
        id: 'inc-415',
        type: TransactionType.income,
        title: 'Cash received from Person A',
        amountMinor: 41500,
        categoryId: 'other-income',
        categoryName: 'Other income',
        occurredAt: day,
        incomeFrom: 'Person A',
        incomeById: 'p-a',
        receivedById: PersonModel.selfId,
        incomeRelationshipType: IncomeRelationshipType.repayable,
      );
      final ExpenseTransaction ordinaryInc = ExpenseTransaction(
        id: 'inc-ord-900',
        type: TransactionType.income,
        title: 'Freelance payout from Person B',
        amountMinor: 90000,
        categoryId: 'salary',
        categoryName: 'Salary',
        occurredAt: day,
        incomeFrom: 'Person B',
        incomeById: 'p-b',
        receivedById: PersonModel.selfId,
        incomeRelationshipType: IncomeRelationshipType.ordinary,
      );
      const RepaymentModel initialRep = RepaymentModel(
        repaymentId: 'rep-415',
        sourceIncomeTransactionId: 'inc-415',
        personId: 'p-a',
        originalAmountMinor: 41500,
        returnedAmountMinor: 0,
        remainingAmountMinor: 41500,
        status: RepaymentStatus.pending,
        createdAt: '2026-12-20T09:00:00Z',
        updatedAt: '2026-12-20T09:00:00Z',
      );

      // 1. Initial state: Person A -> You Owe ₹415; Person B ordinary income excluded.
      final SharingDashboardSummary s1 = SharingCalculator.calculateBalances(
        transactions: <ExpenseTransaction>[repayableInc, ordinaryInc],
        allocations: const <ExpenseAllocationModel>[],
        settlements: const <SettlementModel>[],
        people: const <PersonModel>[personA, personB],
        repayments: const <RepaymentModel>[initialRep],
      );
      expect(s1.totalYouOweMinor, 41500);
      expect(s1.summaryForPerson('p-a')?.youOweThemMinor, 41500);
      expect(s1.summaryForPerson('p-b')?.youOweThemMinor ?? 0, 0);

      // 2. Partial repayment ₹200 -> remaining ₹215, Partially Paid.
      final RepaymentPaymentModel pay1 = RepaymentPaymentModel(
        repaymentPaymentId: 'rpay-1',
        repaymentId: 'rep-415',
        personId: 'p-a',
        paymentAmountMinor: 20000,
        paymentDate: DateTime(2026, 12, 21),
      );
      final RepaymentModel repAfterPay1 = initialRep.recalculated(
        returnedTotalMinor: 20000,
      );
      expect(repAfterPay1.status, RepaymentStatus.partiallyPaid);
      expect(repAfterPay1.remainingAmountMinor, 21500);

      final SharingDashboardSummary s2 = SharingCalculator.calculateBalances(
        transactions: <ExpenseTransaction>[repayableInc, ordinaryInc],
        allocations: const <ExpenseAllocationModel>[],
        settlements: const <SettlementModel>[],
        people: const <PersonModel>[personA, personB],
        repayments: <RepaymentModel>[repAfterPay1],
        repaymentPayments: <RepaymentPaymentModel>[pay1],
      );
      expect(s2.totalYouOweMinor, 21500);
      expect(s2.totalSettledMinor, 20000);

      // 3. Final repayment ₹215 -> remaining ₹0, Paid, You Owe becomes ₹0.
      final RepaymentPaymentModel pay2 = RepaymentPaymentModel(
        repaymentPaymentId: 'rpay-2',
        repaymentId: 'rep-415',
        personId: 'p-a',
        paymentAmountMinor: 21500,
        paymentDate: DateTime(2026, 12, 22),
      );
      final RepaymentModel repPaid = repAfterPay1.recalculated(
        returnedTotalMinor: 41500,
      );
      expect(repPaid.status, RepaymentStatus.paid);
      expect(repPaid.remainingAmountMinor, 0);

      final SharingDashboardSummary s3 = SharingCalculator.calculateBalances(
        transactions: <ExpenseTransaction>[repayableInc, ordinaryInc],
        allocations: const <ExpenseAllocationModel>[],
        settlements: const <SettlementModel>[],
        people: const <PersonModel>[personA, personB],
        repayments: <RepaymentModel>[repPaid],
        repaymentPayments: <RepaymentPaymentModel>[pay1, pay2],
      );
      expect(s3.totalYouOweMinor, 0);
      expect(s3.totalSettledMinor, 41500);
      expect(s3.summaryForPerson('p-a')?.youOweThemMinor ?? 0, 0);
    });

    test('Combines expense-split You Owe (₹100) + repayable income (₹415) = ₹515 without double-counting', () async {
      final DateTime day = DateTime(2026, 12, 20);
      final ExpenseTransaction splitExp = ExpenseTransaction(
        id: 'exp-100',
        type: TransactionType.expense,
        title: 'Shared Lunch',
        amountMinor: 20000,
        categoryId: 'food',
        categoryName: 'Food & Dining',
        occurredAt: day,
        paidBy: 'Person A',
        paidById: 'p-a',
        paidFor: 'Me, Person A',
        paidForIds: const <String>[PersonModel.selfId, 'p-a'],
      );
      final List<ExpenseAllocationModel> allocs = <ExpenseAllocationModel>[
        const ExpenseAllocationModel(
          allocationId: 'al-me',
          transactionId: 'exp-100',
          personId: PersonModel.selfId,
          shareMinor: 10000,
        ),
        const ExpenseAllocationModel(
          allocationId: 'al-a',
          transactionId: 'exp-100',
          personId: 'p-a',
          shareMinor: 10000,
        ),
      ];
      final ExpenseTransaction repayableInc = ExpenseTransaction(
        id: 'inc-415',
        type: TransactionType.income,
        title: 'Borrowed ₹415',
        amountMinor: 41500,
        categoryId: 'other-income',
        categoryName: 'Other income',
        occurredAt: day,
        incomeFrom: 'Person A',
        incomeById: 'p-a',
        receivedById: PersonModel.selfId,
        incomeRelationshipType: IncomeRelationshipType.repayable,
      );
      const RepaymentModel rep = RepaymentModel(
        repaymentId: 'rep-415',
        sourceIncomeTransactionId: 'inc-415',
        personId: 'p-a',
        originalAmountMinor: 41500,
        returnedAmountMinor: 0,
        remainingAmountMinor: 41500,
        status: RepaymentStatus.pending,
        createdAt: '2026-12-20T09:00:00Z',
        updatedAt: '2026-12-20T09:00:00Z',
      );

      final SharingDashboardSummary combined =
          SharingCalculator.calculateBalances(
            transactions: <ExpenseTransaction>[splitExp, repayableInc],
            allocations: allocs,
            settlements: const <SettlementModel>[],
            people: const <PersonModel>[personA, personB],
            repayments: const <RepaymentModel>[rep],
          );
      expect(combined.totalYouOweMinor, 51500);
      expect(combined.summaryForPerson('p-a')?.youOweThemMinor, 51500);

      // Recording a unified settlement of ₹250 from controller covers ₹100 expense debt + ₹150 into RepaymentModel without double-counting!
      final ProviderContainer container = ProviderContainer(
        overrides: [
          cacheManagerProvider.overrideWithValue(InMemoryCacheManager()),
          expenseRepositoryProvider.overrideWithValue(_StubExpenseRepo()),
          expenseDataProvider.overrideWith(
            () => _TestExpenseDataController(
              ExpenseDataState(
                initialized: true,
                hasLoadedOnce: true,
                people: const <PersonModel>[personA, personB],
                transactions: <ExpenseTransaction>[splitExp, repayableInc],
                allocations: allocs,
                repayments: const <RepaymentModel>[rep],
              ),
            ),
          ),
        ],
      );
      addTearDown(container.dispose);

      final ExpenseDataController ctrl = container.read(
        expenseDataProvider.notifier,
      );
      await ctrl.recordSettlement(
        personId: 'p-a',
        amountMinor: 25000,
        direction: SettlementDirection.youPaidPerson,
        settlementDate: DateTime(2026, 12, 23),
        note: 'Combined partial settlement',
      );

      final ExpenseDataState nextState = container.read(expenseDataProvider);
      final SharingDashboardSummary afterCombinedPay =
          SharingCalculator.calculateBalances(
            transactions: nextState.transactions,
            allocations: nextState.allocations,
            settlements: nextState.settlements,
            people: nextState.people,
            repayments: nextState.repayments,
            repaymentPayments: nextState.repaymentPayments,
          );
      // ₹515 owed - ₹250 paid = ₹265 remaining (not double-subtracted!)
      expect(afterCombinedPay.totalYouOweMinor, 26500);
      expect(afterCombinedPay.totalSettledMinor, 25000);
      expect(nextState.repayments.single.returnedAmountMinor, 15000);
      expect(nextState.repayments.single.remainingAmountMinor, 26500);

      // Editing original income ₹415 -> ₹500 updates same repayment without duplication
      final ExpenseTransaction editedInc = repayableInc.copyWith(
        amountMinor: 50000,
      );
      await ctrl.syncLinkedRepaymentForIncome(
        incomeTransaction: editedInc,
        isRepayable: true,
      );
      final ExpenseDataState afterEdit = container.read(expenseDataProvider);
      expect(afterEdit.repayments.length, 1);
      expect(afterEdit.repayments.single.originalAmountMinor, 50000);
      expect(afterEdit.repayments.single.returnedAmountMinor, 15000);
      expect(afterEdit.repayments.single.remainingAmountMinor, 35000);
    });

    testWidgets(
      'Unified SplitsSettlementsScreen, PersonSplitDetailScreen & RepaymentDetailScreen handle ₹415 -> ₹200 -> ₹215 UI flow',
      (WidgetTester tester) async {
        final DateTime day = DateTime(2026, 12, 20);
        final ExpenseTransaction inc415 = ExpenseTransaction(
          id: 'inc-ui-415',
          type: TransactionType.income,
          title: 'Cash Loan 415',
          amountMinor: 41500,
          categoryId: 'other-income',
          categoryName: 'Other income',
          occurredAt: day,
          incomeFrom: 'Person A',
          incomeById: 'p-a',
          receivedById: PersonModel.selfId,
          incomeRelationshipType: IncomeRelationshipType.repayable,
        );
        const RepaymentModel rep = RepaymentModel(
          repaymentId: 'rep-ui-415',
          sourceIncomeTransactionId: 'inc-ui-415',
          personId: 'p-a',
          originalAmountMinor: 41500,
          returnedAmountMinor: 0,
          remainingAmountMinor: 41500,
          status: RepaymentStatus.pending,
          createdAt: '2026-12-20T09:00:00Z',
          updatedAt: '2026-12-20T09:00:00Z',
        );
        final ExpenseDataState seeded = ExpenseDataState(
          initialized: true,
          hasLoadedOnce: true,
          people: const <PersonModel>[personA],
          transactions: <ExpenseTransaction>[inc415],
          repayments: const <RepaymentModel>[rep],
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              cacheManagerProvider.overrideWithValue(InMemoryCacheManager()),
              expenseRepositoryProvider.overrideWithValue(_StubExpenseRepo()),
              expenseDataProvider.overrideWith(
                () => _TestExpenseDataController(seeded),
              ),
            ],
            child: MaterialApp(
              theme: buildLightTheme(),
              home: const SplitsSettlementsScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Separate "Money to Return" tab is gone; total You Owe & Person A show ₹415 directly.
        expect(find.text('Money to Return'), findsNothing);
        expect(
          find.descendant(
            of: find.byKey(const Key('splits-total-you-owe')),
            matching: find.text('₹415'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('splits-person-card-p-a')),
            matching: find.text('You owe ₹415'),
          ),
          findsOneWidget,
        );

        // PersonSplitDetailScreen shows unified ledger & no duplicate MONEY YOU NEED TO RETURN box
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              cacheManagerProvider.overrideWithValue(InMemoryCacheManager()),
              expenseRepositoryProvider.overrideWithValue(_StubExpenseRepo()),
              expenseDataProvider.overrideWith(
                () => _TestExpenseDataController(seeded),
              ),
            ],
            child: MaterialApp(
              theme: buildLightTheme(),
              home: const PersonSplitDetailScreen(personId: 'p-a'),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('You owe Person A ₹415'), findsOneWidget);
        expect(find.text('Cash Loan 415'), findsNWidgets(2));
        expect(find.byKey(const Key('person-repayments-card')), findsNothing);

        // RepaymentDetailScreen records ₹200 -> Remaining ₹215, Partially Paid
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              cacheManagerProvider.overrideWithValue(InMemoryCacheManager()),
              expenseRepositoryProvider.overrideWithValue(_StubExpenseRepo()),
              expenseDataProvider.overrideWith(
                () => _TestExpenseDataController(seeded),
              ),
            ],
            child: MaterialApp(
              theme: buildLightTheme(),
              home: const RepaymentDetailScreen(repaymentId: 'rep-ui-415'),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('repayment-return-payment-btn')));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('return-payment-amount-field')),
          '200',
        );
        await tester.tap(find.byKey(const Key('return-payment-submit-btn')));
        await tester.pumpAndSettle();
        expect(find.text('Partially Paid'), findsWidgets);
        expect(find.text('₹215'), findsWidgets);

        await tester.tap(find.byKey(const Key('repayment-return-payment-btn')));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('return-payment-amount-field')),
          '215',
        );
        await tester.tap(find.byKey(const Key('return-payment-submit-btn')));
        await tester.pumpAndSettle();
        expect(find.text('Paid'), findsWidgets);
        expect(find.text('₹0'), findsWidgets);
      },
    );
  });

  group(
    'Phase 2 & 3: Theme Preview Cleanup, About Version & Testing Diagnostics',
    () {
      testWidgets(
        'AppearanceSettingsScreen shows clean preview styling with zero sample currency amounts',
        (WidgetTester tester) async {
          final SharedPreferences prefs = await SharedPreferences.getInstance();
          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                cacheManagerProvider.overrideWithValue(InMemoryCacheManager()),
                notificationSharedPreferencesProvider.overrideWithValue(prefs),
                expenseDataProvider.overrideWith(
                  () => _TestExpenseDataController(
                    const ExpenseDataState(
                      initialized: true,
                      hasLoadedOnce: true,
                    ),
                  ),
                ),
              ],
              child: MaterialApp(
                theme: buildLightTheme(),
                home: const AppearanceSettingsScreen(),
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(find.text('₹450'), findsNothing);
          expect(find.text('₹ 24,500'), findsNothing);
          expect(find.text('+₹500'), findsNothing);
          expect(find.text('₹415'), findsNothing);
          expect(find.text('Surface & Typography Preview'), findsOneWidget);
        },
      );

      testWidgets(
        'Settings omits About, Build Number & Testing sections while Testing diagnostics route stays functional',
        (WidgetTester tester) async {
          final SharedPreferences prefs = await SharedPreferences.getInstance();
          final GoRouter router = GoRouter(
            routes: <RouteBase>[
              GoRoute(
                path: '/',
                builder: (BuildContext context, GoRouterState state) =>
                    const SettingsScreen(),
              ),
              GoRoute(
                path: '/testing',
                builder: (BuildContext context, GoRouterState state) =>
                    const TestingScreen(),
              ),
            ],
          );
          addTearDown(router.dispose);

          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                cacheManagerProvider.overrideWithValue(InMemoryCacheManager()),
                notificationSharedPreferencesProvider.overrideWithValue(prefs),
                connectivityMonitorProvider.overrideWithValue(
                  ConnectivityMonitor(probe: () async => true),
                ),
                expenseDataProvider.overrideWith(
                  () => _TestExpenseDataController(
                    const ExpenseDataState(
                      initialized: true,
                      hasLoadedOnce: true,
                    ),
                  ),
                ),
              ],
              child: MaterialApp.router(
                theme: buildLightTheme(),
                routerConfig: router,
              ),
            ),
          );
          await tester.pumpAndSettle();

          await tester.drag(
            find.byType(Scrollable).first,
            const Offset(0, -1200),
          );
          await tester.pumpAndSettle();

          expect(find.text('About'), findsNothing);
          expect(find.text('App Version'), findsNothing);
          expect(find.text('Build Number'), findsNothing);
          expect(find.text('Testing'), findsNothing);
          expect(
            find.byKey(const Key('settings-about-version')),
            findsNothing,
          );
          expect(find.byKey(const Key('settings-about-build')), findsNothing);
          expect(find.byKey(const Key('settings-testing-tile')), findsNothing);

          router.push('/testing');
          await tester.pumpAndSettle();

          expect(
            tester
                .widget<Text>(find.byKey(const Key('testing-app-version')))
                .data,
            AppInfo.defaultVersion,
          );
          expect(
            tester
                .widget<Text>(find.byKey(const Key('testing-build-number')))
                .data,
            AppInfo.defaultBuildNumber,
          );

          await tester.ensureVisible(
            find.byKey(const Key('testing-run-diagnostics-btn')),
          );
          await tester.tap(
            find.byKey(const Key('testing-run-diagnostics-btn')),
          );
          await tester.pumpAndSettle();

          expect(
            tester
                .widget<Text>(find.byKey(const Key('testing-diag-storage')))
                .data,
            'Passed',
          );
          expect(
            tester
                .widget<Text>(find.byKey(const Key('testing-diag-network')))
                .data,
            'Online',
          );
        },
      );
    },
  );
}
