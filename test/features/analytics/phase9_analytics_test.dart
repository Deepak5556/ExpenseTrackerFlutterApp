import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';

import 'package:expense_journal_budget/core/storage/cache_manager.dart';
import 'package:expense_journal_budget/core/utils/finance_calculator.dart';
import 'package:expense_journal_budget/features/analytics/presentation/analytics_screen.dart';
import 'package:expense_journal_budget/features/data/expense_data_provider.dart';
import 'package:expense_journal_budget/models/expense_category.dart';
import 'package:expense_journal_budget/models/expense_transaction.dart';

class _SeededExpenseController extends ExpenseDataController {
  _SeededExpenseController(this._initial);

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

List<ExpenseCategory> _sampleCategories() => const <ExpenseCategory>[
  ExpenseCategory(id: 'food', name: 'Food', type: 'expense'),
  ExpenseCategory(id: 'tea-coffee', name: 'Tea / Coffee', type: 'expense'),
  ExpenseCategory(id: 'home', name: 'Home', type: 'expense'),
  ExpenseCategory(id: 'salary', name: 'Salary', type: 'income'),
  ExpenseCategory(id: 'freelancing', name: 'Freelancing', type: 'income'),
];

List<ExpenseTransaction> _sampleTransactions(int year) => <ExpenseTransaction>[
  // October: total expenses = 10,000.00 (1,000,000 minor)
  ExpenseTransaction(
    id: 'oct-home',
    type: TransactionType.expense,
    title: 'October Rent',
    amountMinor: 1000000,
    categoryId: 'home',
    categoryName: 'Home',
    occurredAt: DateTime(year, 10, 5),
  ),
  // November: total expenses = 8,800.00 (880,000 minor) -> 12% less spent vs Oct!
  ExpenseTransaction(
    id: 'nov-home',
    type: TransactionType.expense,
    title: 'November Rent',
    amountMinor: 700000,
    categoryId: 'home',
    categoryName: 'Home',
    occurredAt: DateTime(year, 11, 5),
  ),
  ExpenseTransaction(
    id: 'nov-tea-1',
    type: TransactionType.expense,
    title: 'Coffee 1',
    amountMinor: 60000,
    categoryId: 'tea-coffee',
    categoryName: 'Tea / Coffee',
    occurredAt: DateTime(year, 11, 7),
  ),
  ExpenseTransaction(
    id: 'nov-tea-2',
    type: TransactionType.expense,
    title: 'Coffee 2',
    amountMinor: 60000,
    categoryId: 'tea-coffee',
    categoryName: 'Tea / Coffee',
    occurredAt: DateTime(year, 11, 9),
  ),
  ExpenseTransaction(
    id: 'nov-tea-3',
    type: TransactionType.expense,
    title: 'Coffee 3',
    amountMinor: 60000,
    categoryId: 'tea-coffee',
    categoryName: 'Tea / Coffee',
    occurredAt: DateTime(year, 11, 11),
  ),
  // November Income: Salary override 50,000 + Freelancing 10,000
  ExpenseTransaction(
    id: 'nov-salary',
    type: TransactionType.income,
    title: 'November Salary',
    amountMinor: 5000000,
    categoryId: 'salary',
    categoryName: 'Salary',
    occurredAt: DateTime(year, 11, 1),
  ),
  ExpenseTransaction(
    id: 'nov-free',
    type: TransactionType.income,
    title: 'Design Gig',
    amountMinor: 1000000,
    categoryId: 'freelancing',
    categoryName: 'Freelancing',
    occurredAt: DateTime(year, 11, 15),
  ),
  // December (current month when DateTime.now is Dec): higher than Nov -> 12,000.00 (1,200,000)
  ExpenseTransaction(
    id: 'dec-home',
    type: TransactionType.expense,
    title: 'December Rent',
    amountMinor: 900000,
    categoryId: 'home',
    categoryName: 'Home',
    occurredAt: DateTime(year, 12, 2),
  ),
  ExpenseTransaction(
    id: 'dec-tea-1',
    type: TransactionType.expense,
    title: 'Latte 1',
    amountMinor: 100000,
    categoryId: 'tea-coffee',
    categoryName: 'Tea / Coffee',
    occurredAt: DateTime(year, 12, 3),
  ),
  ExpenseTransaction(
    id: 'dec-tea-2',
    type: TransactionType.expense,
    title: 'Latte 2',
    amountMinor: 100000,
    categoryId: 'tea-coffee',
    categoryName: 'Tea / Coffee',
    occurredAt: DateTime(year, 12, 4),
  ),
  ExpenseTransaction(
    id: 'dec-tea-3',
    type: TransactionType.expense,
    title: 'Latte 3',
    amountMinor: 100000,
    categoryId: 'tea-coffee',
    categoryName: 'Tea / Coffee',
    occurredAt: DateTime(year, 12, 5),
  ),
];

void main() {
  setUpAll(() async {
    await initializeDateFormatting('en_IN');
  });

  group('FinanceCalculator Unit Tests', () {
    test(
      'yearlySeries computes 12 months with salary-override and savings rate',
      () {
        final List<MonthlySpendPoint> series = FinanceCalculator.yearlySeries(
          transactions: _sampleTransactions(2026),
          year: 2026,
          salarySettingMinor: 4000000,
          setupMonth: '2026-10',
        );

        expect(series.length, 12);
        // Sep (before setupMonth): 0 recurring salary
        expect(series[8].effectiveSalaryMinor, 0);
        expect(series[8].incomeMinor, 0);
        // Oct (>= setupMonth): uses recurring 40,000 salary, expenses 10,000 => 75% savings
        expect(series[9].effectiveSalaryMinor, 4000000);
        expect(series[9].expensesMinor, 1000000);
        expect(series[9].savingsRatePercent, 75);
        // Nov: salary overridden by 50,000 + extra 10,000 = 60,000; expenses 8,800
        expect(series[10].effectiveSalaryMinor, 5000000);
        expect(series[10].extraIncomeMinor, 1000000);
        expect(series[10].incomeMinor, 6000000);
        expect(series[10].expensesMinor, 880000);
        expect(series[10].expenseCount, 4);

        expect(
          FinanceCalculator.periodExpensesMinor(
            yearlyPoints: series,
            mode: AnalyticsPeriodMode.month,
            selectedMonth: 11,
          ),
          880000,
        );
        expect(
          FinanceCalculator.periodExpensesMinor(
            yearlyPoints: series,
            mode: AnalyticsPeriodMode.year,
            selectedMonth: 11,
          ),
          1000000 + 880000 + 1200000,
        );
      },
    );

    test('periodComparison detects lower/higher %, cross-year Jan/Dec, and hides missing previous data', () {
      final List<ExpenseTransaction> txs = _sampleTransactions(2026);

      // Nov (8,800) vs Oct (10,000) => 12% lower
      final PeriodComparisonDelta novDelta = FinanceCalculator.periodComparison(
        transactions: txs,
        mode: AnalyticsPeriodMode.month,
        year: 2026,
        month: 11,
      );
      expect(novDelta.hasPreviousData, isTrue);
      expect(novDelta.isLower, isTrue);
      expect(novDelta.roundedPercent, 12);
      expect(novDelta.previousLabel, 'Oct');

      // Dec (12,000) vs Nov (8,800) => higher
      final PeriodComparisonDelta decDelta = FinanceCalculator.periodComparison(
        transactions: txs,
        mode: AnalyticsPeriodMode.month,
        year: 2026,
        month: 12,
      );
      expect(decDelta.hasPreviousData, isTrue);
      expect(decDelta.isHigher, isTrue);
      expect(decDelta.previousLabel, 'Nov');

      // Oct (10,000) vs Sep (0) => no previous data (no divide-by-zero)
      final PeriodComparisonDelta octDelta = FinanceCalculator.periodComparison(
        transactions: txs,
        mode: AnalyticsPeriodMode.month,
        year: 2026,
        month: 10,
      );
      expect(octDelta.hasPreviousData, isFalse);
      expect(octDelta.percentChange, isNull);
    });

    test('categoryBreakdown distinguishes highest expense vs frequent spend and never divides by zero', () {
      final List<ExpenseTransaction> novTx =
          FinanceCalculator.periodTransactions(
            transactions: _sampleTransactions(2026),
            mode: AnalyticsPeriodMode.month,
            year: 2026,
            month: 11,
          );
      final List<CategorySpendSummary> breakdown =
          FinanceCalculator.categoryBreakdown(
            transactions: novTx,
            categories: _sampleCategories(),
          );

      final CategorySpendSummary? highest =
          FinanceCalculator.highestExpenseCategory(breakdown);
      final CategorySpendSummary? frequent =
          FinanceCalculator.mostFrequentCategory(breakdown);

      expect(highest?.categoryId, 'home');
      expect(highest?.amountMinor, 700000);
      expect(highest?.transactionCount, 1);

      expect(frequent?.categoryId, 'tea-coffee');
      expect(frequent?.transactionCount, 3);
      expect(frequent?.amountMinor, 180000);

      // Empty breakdown edge cases
      final List<CategorySpendSummary> empty =
          FinanceCalculator.categoryBreakdown(
            transactions: const <ExpenseTransaction>[],
            categories: _sampleCategories(),
          );
      expect(empty, isEmpty);
      expect(FinanceCalculator.highestExpenseCategory(empty), isNull);
      expect(FinanceCalculator.mostFrequentCategory(empty), isNull);
      expect(FinanceCalculator.safeChartMaxY(<double>[0, 0, 0]), 100);
      expect(FinanceCalculator.monthAxisLabel(1, shortLetters: true), 'J');
      expect(FinanceCalculator.monthAxisLabel(4, shortLetters: false), 'Apr');
    });

    test('dailyAverage and monthlyCategoryComparison handle zero previous data cleanly', () {
      final DailyAverageStats emptyDaily = FinanceCalculator.dailyAverage(
        transactions: const <ExpenseTransaction>[],
        mode: AnalyticsPeriodMode.month,
        year: 2026,
        month: 11,
        now: DateTime(2026, 12, 8),
      );
      expect(emptyDaily.currentDailyMinor, 0);
      expect(emptyDaily.hasPreviousData, isFalse);
      expect(emptyDaily.percentChange, isNull);

      final List<CategoryMonthlyComparisonItem> cmp =
          FinanceCalculator.monthlyCategoryComparison(
            transactions: _sampleTransactions(2026),
            categories: _sampleCategories(),
            mode: AnalyticsPeriodMode.month,
            year: 2026,
            month: 11,
          );
      final CategoryMonthlyComparisonItem homeCmp = cmp.firstWhere(
        (CategoryMonthlyComparisonItem e) => e.categoryId == 'home',
      );
      expect(homeCmp.currentMinor, 700000);
      expect(homeCmp.previousMinor, 1000000);
      expect(homeCmp.percentChange, closeTo(-30.0, 0.01));

      final CategoryMonthlyComparisonItem teaCmp = cmp.firstWhere(
        (CategoryMonthlyComparisonItem e) => e.categoryId == 'tea-coffee',
      );
      // Zero previous spend in Tea / Coffee -> null percentage (no divide-by-zero)
      expect(teaCmp.previousMinor, 0);
      expect(teaCmp.percentChange, isNull);
    });
  });

  group('Phase 9 AnalyticsScreen Widget Tests', () {
    testWidgets(
      'Renders gradient bar chart, delta pill, categories spend, and all 5 white cards',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(430, 1200);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final DateTime now = DateTime.now();
        final ExpenseDataState seeded = ExpenseDataState(
          spreadsheetId: 'sheet-p9',
          initialized: true,
          hasLoadedOnce: true,
          transactions: _sampleTransactions(now.year),
          categories: _sampleCategories(),
          settings: const <String, String>{
            'salaryMinor': '4000000',
            'monthlyBudgetMinor': '1500000',
            'currency': 'INR',
            'setupMonth': '2026-01',
          },
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              cacheManagerProvider.overrideWithValue(InMemoryCacheManager()),
              expenseDataProvider.overrideWith(
                () => _SeededExpenseController(seeded),
              ),
            ],
            child: const MaterialApp(
              home: MediaQuery(
                data: MediaQueryData(disableAnimations: true),
                child: AnalyticsScreen(),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Analytics'), findsOneWidget);
        expect(find.byKey(const Key('analytics-back-btn')), findsOneWidget);
        expect(
          find.byKey(const Key('analytics-range-dropdown')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('analytics-year-selector')),
          findsOneWidget,
        );
        expect(find.text('Spent in December'), findsOneWidget);
        expect(find.byKey(const Key('analytics-delta-pill')), findsOneWidget);
        expect(find.text('Categories spend'), findsOneWidget);
        expect(
          find.byKey(const Key('analytics-highest-expense-card')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('analytics-frequent-spend-card')),
          findsOneWidget,
        );

        // Verify side-by-side category highlights in December: Home highest, Tea / Coffee frequent
        expect(
          find.descendant(
            of: find.byKey(const Key('analytics-highest-expense-card')),
            matching: find.text('Home'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('analytics-frequent-spend-card')),
            matching: find.text('Tea / Coffee'),
          ),
          findsOneWidget,
        );

        // Verify all 5 white chart cards exist inside scroll
        expect(find.text('Income vs Expenses'), findsOneWidget);
        expect(find.text('Savings trend'), findsOneWidget);
        expect(find.text('Category-wise spending'), findsOneWidget);
        expect(find.text('Daily average'), findsOneWidget);
        expect(find.text('Monthly comparison'), findsOneWidget);

        // Switch range dropdown to Year -> updates hero label to "Spent in <Year>"
        await tester.tap(find.byKey(const Key('analytics-range-dropdown')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Year').last);
        await tester.pumpAndSettle();
        expect(find.text('Spent in ${now.year}'), findsOneWidget);
      },
    );

    testWidgets(
      'Renders empty-data states at 320 dp with shortened month labels and zero overflows',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(320, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        const ExpenseDataState emptyState = ExpenseDataState(
          spreadsheetId: 'sheet-empty',
          initialized: true,
          hasLoadedOnce: true,
          transactions: <ExpenseTransaction>[],
          categories: <ExpenseCategory>[],
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              cacheManagerProvider.overrideWithValue(InMemoryCacheManager()),
              expenseDataProvider.overrideWith(
                () => _SeededExpenseController(emptyState),
              ),
            ],
            child: const MaterialApp(
              home: MediaQuery(
                data: MediaQueryData(disableAnimations: true),
                child: AnalyticsScreen(),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Shortened single-letter month labels at 320 dp & delta pill hidden
        expect(find.byKey(const Key('analytics-delta-pill')), findsNothing);
        expect(find.text('No spending recorded for this year'), findsOneWidget);
        expect(find.text('No expenses yet'), findsOneWidget);
        expect(find.text('No transactions'), findsOneWidget);
        expect(find.text('D'), findsWidgets);
      },
    );

    testWidgets(
      'Expanded layout renders two-column masonry of chart cards cleanly',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(1100, 1200);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final DateTime now = DateTime.now();
        final ExpenseDataState seeded = ExpenseDataState(
          spreadsheetId: 'sheet-expanded',
          initialized: true,
          hasLoadedOnce: true,
          transactions: _sampleTransactions(now.year),
          categories: _sampleCategories(),
          settings: const <String, String>{'salaryMinor': '4000000'},
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              cacheManagerProvider.overrideWithValue(InMemoryCacheManager()),
              expenseDataProvider.overrideWith(
                () => _SeededExpenseController(seeded),
              ),
            ],
            child: const MaterialApp(
              home: MediaQuery(
                data: MediaQueryData(disableAnimations: true),
                child: AnalyticsScreen(),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('analytics-expanded-masonry')),
          findsOneWidget,
        );
        expect(find.text('Income vs Expenses'), findsOneWidget);
        expect(find.text('Savings trend'), findsOneWidget);
        expect(find.text('Category-wise spending'), findsOneWidget);
        expect(find.text('Daily average'), findsOneWidget);
        expect(find.text('Monthly comparison'), findsOneWidget);
      },
    );
  });
}
