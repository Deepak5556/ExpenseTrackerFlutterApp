import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';

import 'package:expense_journal_budget/core/errors/conflict_failure.dart';
import 'package:expense_journal_budget/core/storage/cache_manager.dart';
import 'package:expense_journal_budget/core/theme/app_colors.dart';
import 'package:expense_journal_budget/core/utils/category_visuals.dart';
import 'package:expense_journal_budget/core/utils/financial_summary.dart';
import 'package:expense_journal_budget/core/utils/money_formatter.dart';
import 'package:expense_journal_budget/features/analytics/presentation/analytics_screen.dart';
import 'package:expense_journal_budget/features/dashboard/presentation/home_screen.dart';
import 'package:expense_journal_budget/features/data/expense_data_provider.dart';
import 'package:expense_journal_budget/features/expenses/presentation/add_transaction_screen.dart';
import 'package:expense_journal_budget/features/settings/presentation/categories_screen.dart';
import 'package:expense_journal_budget/features/settings/presentation/salary_screen.dart';
import 'package:expense_journal_budget/features/transactions/application/transactions_controller.dart';
import 'package:expense_journal_budget/features/transactions/presentation/journal_screen.dart';
import 'package:expense_journal_budget/models/category_model.dart';
import 'package:expense_journal_budget/models/expense_category.dart';
import 'package:expense_journal_budget/models/expense_transaction.dart';
import 'package:expense_journal_budget/models/transaction_model.dart' as v4;
import 'package:expense_journal_budget/models/user_settings_model.dart';
import 'package:expense_journal_budget/repositories/category_repository.dart';
import 'package:expense_journal_budget/repositories/expense_repository.dart';
import 'package:expense_journal_budget/repositories/settings_repository.dart';
import 'package:expense_journal_budget/services/google_auth_service.dart';

class _FakeExpenseRepository extends ExpenseRepository {
  _FakeExpenseRepository({
    required super.auth,
    this.conflictOnReassign = false,
  });

  final bool conflictOnReassign;
  final List<String> deletedCategoryIds = <String>[];
  final List<ExpenseCategory> addedCategories = <ExpenseCategory>[];
  final List<ExpenseCategory> updatedCategories = <ExpenseCategory>[];
  int reassignCalls = 0;
  int? lastMonthlyBudget;

  @override
  Future<String?> loadConnectionId() async => 'sheet-phase8';

  @override
  Future<void> addCategory(ExpenseCategory category) async {
    addedCategories.add(category);
  }

  @override
  Future<void> updateCategory(ExpenseCategory category) async {
    updatedCategories.add(category);
  }

  @override
  Future<void> deleteCategory(String categoryId) async {
    deletedCategoryIds.add(categoryId);
  }

  @override
  Future<int> reassignTransactionsCategory({
    required String fromCategoryId,
    required ExpenseCategory targetCategory,
    Map<String, String> expectedUpdatedAtByTxId = const <String, String>{},
    void Function(int processed, int total)? onProgress,
  }) async {
    reassignCalls++;
    if (conflictOnReassign) {
      throw ConflictFailure(
        v4.TransactionModel(
          transactionId: 'tx-conflict',
          type: v4.TransactionType.expense,
          title: 'Changed externally',
          amountMinor: 1000,
          categoryId: fromCategoryId,
          categoryName: 'Food',
          date: '2026-12-08',
          time: '10:00',
          updatedAt: '2026-12-08T12:00:00Z',
        ),
      );
    }
    onProgress?.call(
      expectedUpdatedAtByTxId.length,
      expectedUpdatedAtByTxId.length,
    );
    return expectedUpdatedAtByTxId.length;
  }

  @override
  Future<void> setMonthlyBudget(int amountMinor) async {
    lastMonthlyBudget = amountMinor;
  }
}

class _FakeSettingsRepository implements SettingsRepository {
  UserSettingsModel stored = const UserSettingsModel();
  final Map<String, Object?> lastUpsert = <String, Object?>{};

  @override
  Future<UserSettingsModel> readSettings() async => stored;

  @override
  Future<void> saveSettings(UserSettingsModel settings) async {
    stored = settings;
  }

  @override
  Future<void> upsertSettings(Map<String, Object?> updates) async {
    lastUpsert
      ..clear()
      ..addAll(updates);
    stored = stored.copyWith(
      setupMonth: updates['setupMonth'] as String? ?? stored.setupMonth,
      monthlySalary: (updates['monthlySalary'] as int?) ?? stored.monthlySalary,
      currency: updates['currency'] as String? ?? stored.currency,
      displayName: updates['displayName'] as String? ?? stored.displayName,
    );
  }
}

class _SeededExpenseDataController extends ExpenseDataController {
  _SeededExpenseDataController(this._initial);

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

class _FakeCategoriesController extends CategoriesController {
  _FakeCategoriesController(this._list);

  final List<CategoryModel> _list;

  @override
  Future<List<CategoryModel>> build() async => _list;
}

void main() {
  setUpAll(() async {
    await initializeDateFormatting('en_IN');
  });

  group('Phase 8 Unit Rules: Categories, Salary-Override, Currency, Budget Thresholds', () {
    test('Category duplicate check is trimmed, case-insensitive, and scoped by type', () {
      const List<CategoryModel> existing = <CategoryModel>[
        CategoryModel(id: 'food', name: 'Food', type: 'expense'),
        CategoryModel(id: 'salary', name: 'Salary', type: 'income'),
      ];

      expect(
        validateCategoryName(
          name: '  food  ',
          type: 'expense',
          existing: existing,
        ),
        isNotNull,
      );
      expect(
        validateCategoryName(name: 'FOOD', type: 'expense', existing: existing),
        isNotNull,
      );
      // Same name in different type is allowed.
      expect(
        validateCategoryName(name: 'Food', type: 'income', existing: existing),
        isNull,
      );
      // Updating same category with its own name is allowed.
      expect(
        validateCategoryName(
          name: 'Food',
          type: 'expense',
          existing: existing,
          excludeCategoryId: 'food',
        ),
        isNull,
      );
      expect(
        validateCategoryName(name: '   ', type: 'expense', existing: existing),
        isNotNull,
      );
    });

    test(
      'CategoryVisuals are deterministic for default & custom categories',
      () {
        final a1 = CategoryVisuals.forCategory(
          name: 'Custom Pet Care',
          type: 'expense',
        );
        final a2 = CategoryVisuals.forCategory(
          name: '  custom pet care ',
          type: 'expense',
        );
        final food = CategoryVisuals.forCategory(name: 'Food', type: 'expense');
        final freelancing = CategoryVisuals.forCategory(
          name: 'Freelancing',
          type: 'income',
        );

        expect(a1.icon, a2.icon);
        expect(a1.background, a2.background);
        expect(a1.foreground, a2.foreground);
        expect(food.icon, Icons.restaurant_rounded);
        expect(freelancing.icon, Icons.laptop_mac_rounded);
      },
    );

    test('Salary-override and setupMonth rules + Extra income calculation', () {
      final DateTime dec = DateTime(2026, 12, 8);
      final DateTime oct = DateTime(2026, 10, 8);
      final List<ExpenseTransaction> tx = <ExpenseTransaction>[
        ExpenseTransaction(
          id: 'e1',
          type: TransactionType.expense,
          title: 'Rent',
          amountMinor: 1500000,
          categoryId: 'home',
          categoryName: 'Home',
          occurredAt: dec,
        ),
        ExpenseTransaction(
          id: 'i1',
          type: TransactionType.income,
          title: 'App project',
          amountMinor: 1000000,
          categoryId: 'freelancing',
          categoryName: 'Freelancing',
          occurredAt: dec,
        ),
        ExpenseTransaction(
          id: 'i2',
          type: TransactionType.income,
          title: 'Store profit',
          amountMinor: 500000,
          categoryId: 'business',
          categoryName: 'Business',
          occurredAt: dec,
        ),
      ];

      // Before Salary transaction: recurring salary (50,000) applies in 2026-12 (>= setupMonth 2026-11).
      final withSetting = computeMonthlySummary(
        transactions: tx,
        targetMonth: dec,
        salarySettingMinor: 5000000,
        setupMonth: '2026-11',
      );
      expect(withSetting.salaryOverriddenByTransaction, isFalse);
      expect(withSetting.effectiveSalaryMinor, 5000000);
      expect(withSetting.extraIncomeMinor, 1500000);
      expect(withSetting.totalIncomeMinor, 6500000);
      expect(withSetting.remainingBalanceMinor, 5000000);

      // Before setupMonth (2026-10): recurring salary setting does NOT apply.
      final beforeSetup = computeMonthlySummary(
        transactions: tx,
        targetMonth: oct,
        salarySettingMinor: 5000000,
        setupMonth: '2026-11',
      );
      expect(beforeSetup.effectiveSalaryMinor, 0);

      // Logged Salary category transaction overrides recurring salary setting.
      final overridden = computeMonthlySummary(
        transactions: <ExpenseTransaction>[
          ...tx,
          ExpenseTransaction(
            id: 'sal-dec',
            type: TransactionType.income,
            title: 'December Salary',
            amountMinor: 6000000,
            categoryId: 'salary',
            categoryName: 'Salary',
            occurredAt: dec,
          ),
        ],
        targetMonth: dec,
        salarySettingMinor: 5000000,
        setupMonth: '2026-11',
      );
      expect(overridden.salaryOverriddenByTransaction, isTrue);
      expect(overridden.effectiveSalaryMinor, 6000000);
      expect(overridden.extraIncomeMinor, 1500000);
      expect(overridden.totalIncomeMinor, 7500000);
    });

    test('Budget threshold rules: normal (<80%), warning (80-99%), exceeded (>=100%)', () {
      expect(
        evaluateBudgetGoal(spentMinor: 7999, monthlyBudgetMinor: 10000).level,
        BudgetThresholdLevel.normal,
      );
      expect(
        evaluateBudgetGoal(spentMinor: 8000, monthlyBudgetMinor: 10000).level,
        BudgetThresholdLevel.warning,
      );
      expect(
        evaluateBudgetGoal(spentMinor: 9999, monthlyBudgetMinor: 10000).level,
        BudgetThresholdLevel.warning,
      );
      expect(
        evaluateBudgetGoal(spentMinor: 10000, monthlyBudgetMinor: 10000).level,
        BudgetThresholdLevel.exceeded,
      );
      expect(
        evaluateBudgetGoal(spentMinor: 12500, monthlyBudgetMinor: 10000).level,
        BudgetThresholdLevel.exceeded,
      );
    });

    test('intl money formatting supports INR and USD/EUR without converting stored amounts', () {
      expect(formatMoney(1234500, currency: 'INR'), '₹12,345');
      expect(formatMoney(1234500, currency: 'USD'), '\$12,345');
      expect(formatMoney(1234550, currency: 'EUR'), '€12,345.50');
    });
  });

  group('Phase 8 Widget & Flow Tests: Income, Reassignment, Salary/Settings, Budget Card', () {
    testWidgets('Income mode shows source chips and selects category on tap', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            cacheManagerProvider.overrideWithValue(InMemoryCacheManager()),
            categoriesListProvider.overrideWith(
              () => _FakeCategoriesController(const <CategoryModel>[
                CategoryModel(id: 'salary', name: 'Salary', type: 'income'),
                CategoryModel(
                  id: 'freelancing',
                  name: 'Freelancing',
                  type: 'income',
                ),
                CategoryModel(id: 'business', name: 'Business', type: 'income'),
                CategoryModel(
                  id: 'other-income',
                  name: 'Other income',
                  type: 'income',
                ),
                CategoryModel(
                  id: 'dividends',
                  name: 'Dividends',
                  type: 'income',
                ),
              ]),
            ),
          ],
          child: const MaterialApp(
            home: AddTransactionScreen(initialType: 'income'),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('income-source-chips')), findsOneWidget);
      expect(find.text('Salary'), findsOneWidget);
      expect(find.text('Freelancing'), findsOneWidget);
      expect(find.text('Business'), findsOneWidget);
      expect(find.text('Other income'), findsOneWidget);
      expect(find.text('Dividends'), findsOneWidget);

      await tester.tap(find.widgetWithText(ChoiceChip, 'Freelancing'));
      await tester.pump();

      final chip = tester.widget<ChoiceChip>(
        find.widgetWithText(ChoiceChip, 'Freelancing'),
      );
      expect(chip.selected, isTrue);
    });

    testWidgets(
      'Journal shows green + amount and Home shows Extra income KPI',
      (WidgetTester tester) async {
        final DateTime now = DateTime.now();
        final ExpenseDataState seeded = ExpenseDataState(
          spreadsheetId: 'sheet-1',
          initialized: true,
          hasLoadedOnce: true,
          transactions: <ExpenseTransaction>[
            ExpenseTransaction(
              id: 'tx-inc',
              type: TransactionType.income,
              title: 'Client Invoice',
              amountMinor: 500000,
              categoryId: 'freelancing',
              categoryName: 'Freelancing',
              occurredAt: now,
            ),
          ],
          categories: defaultExpenseCategories,
          settings: const <String, String>{'salaryMinor': '4000000'},
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              cacheManagerProvider.overrideWithValue(InMemoryCacheManager()),
              expenseDataProvider.overrideWith(
                () => _SeededExpenseDataController(seeded),
              ),
            ],
            child: const MaterialApp(
              home: MediaQuery(
                data: MediaQueryData(disableAnimations: true),
                child: Scaffold(body: JournalScreen()),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final List<Text> incomeTexts = tester
            .widgetList<Text>(find.text('+₹5,000'))
            .toList();
        expect(incomeTexts, isNotEmpty);
        expect(
          incomeTexts.any((Text t) => t.style?.color == AppColors.income),
          isTrue,
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              cacheManagerProvider.overrideWithValue(InMemoryCacheManager()),
              expenseDataProvider.overrideWith(
                () => _SeededExpenseDataController(seeded),
              ),
            ],
            child: const MaterialApp(
              home: MediaQuery(
                data: MediaQueryData(disableAnimations: true),
                child: Scaffold(body: HomeScreen()),
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 200));

        expect(find.text('EXTRA INCOME'), findsOneWidget);
        expect(find.text('+₹5,000'), findsOneWidget);
      },
    );

    testWidgets(
      'Swiping in-use category blocks direct delete, opens Reassign sheet, executes batchUpdate, and handles ConflictFailure',
      (WidgetTester tester) async {
        final fakeAuth = GoogleAuthService();
        final fakeRepo = _FakeExpenseRepository(auth: fakeAuth);
        final ExpenseDataState seeded = ExpenseDataState(
          spreadsheetId: 'sheet-1',
          initialized: true,
          hasLoadedOnce: true,
          transactions: <ExpenseTransaction>[
            ExpenseTransaction(
              id: 'tx-1',
              type: TransactionType.expense,
              title: 'Latte',
              amountMinor: 25000,
              categoryId: 'custom-coffee',
              categoryName: 'Tea / Coffee',
              occurredAt: DateTime(2026, 12, 8),
              updatedAt: 'v1',
            ),
            ExpenseTransaction(
              id: 'tx-2',
              type: TransactionType.expense,
              title: 'Espresso',
              amountMinor: 20000,
              categoryId: 'custom-coffee',
              categoryName: 'Tea / Coffee',
              occurredAt: DateTime(2026, 12, 8),
              updatedAt: 'v1',
            ),
          ],
          categories: const <ExpenseCategory>[
            ExpenseCategory(id: 'food', name: 'Food', type: 'expense'),
            ExpenseCategory(
              id: 'custom-coffee',
              name: 'Tea / Coffee',
              type: 'expense',
            ),
          ],
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              cacheManagerProvider.overrideWithValue(InMemoryCacheManager()),
              expenseRepositoryProvider.overrideWithValue(fakeRepo),
              expenseDataProvider.overrideWith(
                () => _SeededExpenseDataController(seeded),
              ),
            ],
            child: const MaterialApp(home: CategoriesScreen()),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Tea / Coffee'), findsOneWidget);
        expect(find.text('2 transactions'), findsOneWidget);

        // Swipe left to attempt deletion of in-use category -> shows 3-option Category Is In Use dialog.
        await tester.drag(find.text('Tea / Coffee'), const Offset(-450, 0));
        await tester.pumpAndSettle();

        expect(find.text('Category Is In Use'), findsOneWidget);
        expect(
          find.text(
            'This category is linked to existing expenses. What would you like to do?',
          ),
          findsOneWidget,
        );
        await tester.tap(find.byKey(const Key('cat-inuse-move-btn')));
        await tester.pumpAndSettle();

        expect(find.text('Reassign 2 transactions to…'), findsOneWidget);
        expect(fakeRepo.deletedCategoryIds, isEmpty);

        // Tap Move & Delete -> shows transaction move preview confirmation -> confirm.
        await tester.tap(find.byKey(const Key('reassign-delete-btn')));
        await tester.pumpAndSettle();
        expect(
          find.text(
            'You are about to move 2 transactions from Tea / Coffee to Food.',
          ),
          findsOneWidget,
        );
        await tester.tap(find.text('Confirm'));
        await tester.pumpAndSettle();

        expect(fakeRepo.reassignCalls, 1);
        expect(fakeRepo.deletedCategoryIds, <String>['custom-coffee']);
        expect(find.text('Tea / Coffee'), findsNothing);
      },
    );

    testWidgets(
      'Reassignment surfaces ConflictFailure clearly without deleting category',
      (WidgetTester tester) async {
        final fakeAuth = GoogleAuthService();
        final conflictRepo = _FakeExpenseRepository(
          auth: fakeAuth,
          conflictOnReassign: true,
        );
        final ExpenseDataState seeded = ExpenseDataState(
          spreadsheetId: 'sheet-1',
          initialized: true,
          hasLoadedOnce: true,
          transactions: <ExpenseTransaction>[
            ExpenseTransaction(
              id: 'tx-1',
              type: TransactionType.expense,
              title: 'Latte',
              amountMinor: 25000,
              categoryId: 'custom-coffee',
              categoryName: 'Tea / Coffee',
              occurredAt: DateTime(2026, 12, 8),
              updatedAt: 'v1',
            ),
          ],
          categories: const <ExpenseCategory>[
            ExpenseCategory(id: 'food', name: 'Food', type: 'expense'),
            ExpenseCategory(
              id: 'custom-coffee',
              name: 'Tea / Coffee',
              type: 'expense',
            ),
          ],
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              cacheManagerProvider.overrideWithValue(InMemoryCacheManager()),
              expenseRepositoryProvider.overrideWithValue(conflictRepo),
              expenseDataProvider.overrideWith(
                () => _SeededExpenseDataController(seeded),
              ),
            ],
            child: const MaterialApp(home: CategoriesScreen()),
          ),
        );
        await tester.pumpAndSettle();

        await tester.drag(find.text('Tea / Coffee'), const Offset(-450, 0));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('cat-inuse-move-btn')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('reassign-delete-btn')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Confirm'));
        await tester.pumpAndSettle();

        expect(conflictRepo.deletedCategoryIds, isEmpty);
        expect(
          find.textContaining('modified externally in Google Sheets'),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'Budget goal card opens bottom sheet via + button and shows warning/red progress on Dashboard & Analytics',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(430, 932);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);
        final fakeRepo = _FakeExpenseRepository(auth: GoogleAuthService());
        final DateTime now = DateTime.now();
        final ExpenseDataState unsetState = ExpenseDataState(
          spreadsheetId: 'sheet-1',
          initialized: true,
          hasLoadedOnce: true,
          transactions: <ExpenseTransaction>[
            ExpenseTransaction(
              id: 'tx-spend',
              type: TransactionType.expense,
              title: 'Groceries',
              amountMinor: 850000,
              categoryId: 'food',
              categoryName: 'Food',
              occurredAt: now,
            ),
          ],
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              cacheManagerProvider.overrideWithValue(InMemoryCacheManager()),
              expenseRepositoryProvider.overrideWithValue(fakeRepo),
              expenseDataProvider.overrideWith(
                () => _SeededExpenseDataController(unsetState),
              ),
            ],
            child: const MaterialApp(
              home: MediaQuery(
                data: MediaQueryData(disableAnimations: true),
                child: Scaffold(body: HomeScreen()),
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 200));

        expect(find.text('Set your monthly budget goal'), findsOneWidget);
        await tester.ensureVisible(
          find.byKey(const Key('budget-goal-add-btn')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('budget-goal-add-btn')));
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const Key('budget-goal-amount-field')),
          '10000',
        );
        await tester.tap(find.byKey(const Key('budget-goal-save-btn')));
        await tester.pumpAndSettle();

        expect(fakeRepo.lastMonthlyBudget, 1000000);
        expect(
          find.byKey(const Key('budget-goal-progress-card')),
          findsOneWidget,
        );
        expect(find.textContaining('Near limit · 85%'), findsOneWidget);

        // Exceeded state (100%+) renders red indicator on Analytics as well.
        await tester.pumpWidget(
          ProviderScope(
            key: const ValueKey<String>('analytics-budget-scope'),
            overrides: [
              cacheManagerProvider.overrideWithValue(InMemoryCacheManager()),
              expenseDataProvider.overrideWith(
                () => _SeededExpenseDataController(
                  unsetState.copyWith(
                    settings: const <String, String>{'monthlyBudget': '8000'},
                  ),
                ),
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
        await tester.pump(const Duration(milliseconds: 200));

        expect(find.textContaining('Over budget · 106%'), findsOneWidget);
        final LinearProgressIndicator bar = tester
            .widget<LinearProgressIndicator>(
              find.byKey(const Key('budget-goal-progress-bar')),
            );
        expect(bar.color, const Color(0xFFD32F2F));
      },
    );

    testWidgets(
      'SalaryScreen saves salary, setupMonth, currency and displayName through SettingsRepository',
      (WidgetTester tester) async {
        final _FakeSettingsRepository settingsRepo = _FakeSettingsRepository();
        final ExpenseDataState initial = const ExpenseDataState(
          spreadsheetId: 'sheet-1',
          initialized: true,
          hasLoadedOnce: true,
          settings: <String, String>{
            'salaryMinor': '4000000',
            'currency': 'INR',
            'displayName': 'Deepak',
            'setupMonth': '2026-11',
          },
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              cacheManagerProvider.overrideWithValue(InMemoryCacheManager()),
              settingsRepositoryProvider.overrideWithValue(settingsRepo),
              expenseDataProvider.overrideWith(
                () => _SeededExpenseDataController(initial),
              ),
            ],
            child: const MaterialApp(home: SalaryScreen()),
          ),
        );
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const Key('salary-amount-field')),
          '65000',
        );
        await tester.enterText(
          find.byKey(const Key('settings-display-name-field')),
          'Deepak Kumar',
        );
        await tester.tap(find.byKey(const Key('salary-save-btn')));
        await tester.pumpAndSettle();

        expect(settingsRepo.lastUpsert['salaryMinor'], 6500000);
        expect(settingsRepo.lastUpsert['monthlySalary'], 65000);
        expect(settingsRepo.lastUpsert['setupMonth'], '2026-11');
        expect(settingsRepo.lastUpsert['currency'], 'INR');
        expect(settingsRepo.lastUpsert['displayName'], 'Deepak Kumar');
      },
    );
  });
}
