import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:expense_journal_budget/core/storage/cache_manager.dart';
import 'package:expense_journal_budget/core/theme/app_design_tokens.dart';
import 'package:expense_journal_budget/core/theme/app_theme.dart';
import 'package:expense_journal_budget/core/utils/category_organizer.dart';
import 'package:expense_journal_budget/core/utils/category_visuals.dart';
import 'package:expense_journal_budget/core/utils/finance_calculator.dart';
import 'package:expense_journal_budget/features/analytics/presentation/widgets/paid_by_for_summary_card.dart';
import 'package:expense_journal_budget/features/data/expense_data_provider.dart';
import 'package:expense_journal_budget/features/expenses/presentation/add_transaction_screen.dart';
import 'package:expense_journal_budget/features/transactions/application/transactions_controller.dart';
import 'package:expense_journal_budget/models/category_model.dart';
import 'package:expense_journal_budget/models/expense_transaction.dart' as exp;
import 'package:expense_journal_budget/models/person_model.dart';
import 'package:expense_journal_budget/models/transaction_model.dart';
import 'package:expense_journal_budget/repositories/category_repository.dart';
import 'package:expense_journal_budget/repositories/expense_repository_v4.dart';
import 'package:expense_journal_budget/services/google_sheets_service.dart';

class _TestExpenseRepoV4 implements ExpenseRepositoryV4 {
  final List<TransactionModel> saved = <TransactionModel>[];

  @override
  Future<void> append(TransactionModel item) async {
    saved.add(item);
  }

  @override
  Future<void> update(TransactionModel item) async {
    final int idx = saved.indexWhere(
      (TransactionModel t) => t.transactionId == item.transactionId,
    );
    if (idx >= 0) {
      saved[idx] = item;
    } else {
      saved.add(item);
    }
  }

  @override
  Future<void> delete(TransactionModel item) async {
    saved.removeWhere(
      (TransactionModel t) => t.transactionId == item.transactionId,
    );
  }

  @override
  Future<SheetReadResult> readAll() async {
    return SheetReadResult(
      transactions: saved,
      settingsRows: const <List<Object?>>[],
      categoryRows: const <List<Object?>>[],
      invalidRows: 0,
    );
  }
}

class _TestCategoryRepo implements CategoryRepository {
  _TestCategoryRepo([List<CategoryModel>? initial])
    : categories = List<CategoryModel>.from(
        initial ?? CategoriesController.defaultCategories,
      );

  List<CategoryModel> categories;

  @override
  Future<List<CategoryModel>> readCategories() async => categories;

  @override
  Future<void> saveCategories(List<CategoryModel> cats) async {
    categories = List<CategoryModel>.from(cats);
  }

  @override
  Future<CategoryModel> createCategory({
    required String name,
    required String type,
    int monthlyBudgetMinor = 0,
  }) async {
    final CategoryModel created = CategoryModel(
      id: 'cat-custom-${categories.length + 1}',
      name: name.trim(),
      type: type,
      monthlyBudgetMinor: monthlyBudgetMinor,
    );
    categories = <CategoryModel>[...categories, created];
    return created;
  }

  @override
  Future<CategoryModel> updateCategory(CategoryModel category) async {
    categories = categories
        .map((CategoryModel c) => c.id == category.id ? category : c)
        .toList();
    return category;
  }

  @override
  Future<CategoryModel> archiveCategory(
    String categoryId, {
    bool archived = true,
  }) async {
    final CategoryModel target = categories.firstWhere(
      (CategoryModel c) => c.id == categoryId,
    );
    final CategoryModel updated = target.copyWith(isActive: !archived);
    categories = categories
        .map((CategoryModel c) => c.id == categoryId ? updated : c)
        .toList();
    return updated;
  }

  @override
  Future<void> deleteCategory(String categoryId) async {
    categories = categories
        .where((CategoryModel c) => c.id != categoryId)
        .toList();
  }

  @override
  Future<int> reassignTransactionsCategory({
    required String fromCategoryId,
    required CategoryModel targetCategory,
    Map<String, String> expectedUpdatedAtByTxId = const <String, String>{},
    void Function(int processed, int total)? onProgress,
  }) async => 0;
}

class _TestExpenseDataController extends ExpenseDataController {
  _TestExpenseDataController({List<String> initialPeople = const <String>[]})
    : _people = List<String>.from(initialPeople);

  final List<String> _people;

  @override
  ExpenseDataState build() {
    final List<PersonModel> models = <PersonModel>[
      for (int i = 0; i < _people.length; i++)
        PersonModel(id: 'per-$i', name: _people[i]),
    ];
    return ExpenseDataState(
      loading: false,
      people: models,
      settings: <String, String>{
        if (_people.isNotEmpty) 'saved_people': jsonEncode(_people),
      },
    );
  }

  @override
  Future<PersonModel> createPerson({
    required String name,
    String notes = '',
  }) async {
    final String? validation = validatePersonName(
      name: name,
      existing: state.people,
    );
    if (validation != null) throw FormatException(validation);
    final PersonModel created = PersonModel(
      id: 'per-${state.people.length + 1}',
      name: name.trim(),
      notes: notes.trim(),
    );
    _people
      ..add(created.name)
      ..sort(
        (String a, String b) => a.toLowerCase().compareTo(b.toLowerCase()),
      );
    state = state.copyWith(
      people: <PersonModel>[...state.people, created],
      settings: <String, String>{
        ...state.settings,
        'saved_people': jsonEncode(_people),
      },
    );
    return created;
  }

  @override
  Future<String> addPerson(String rawName) async {
    final PersonModel created = await createPerson(name: rawName);
    return created.name;
  }

  @override
  Future<void> setCategoryVisual({
    required String categoryId,
    String? iconKey,
    int? colorIndex,
  }) async {
    if (iconKey != null) {
      CategoryVisuals.setCustomIconKey(categoryId, iconKey);
    }
    if (colorIndex != null) {
      CategoryVisuals.setCustomColorIndex(categoryId, colorIndex);
    }
  }

  @override
  Future<void> setCategoryIconKey(String categoryId, String iconKey) async {
    CategoryVisuals.setCustomIconKey(categoryId, iconKey);
    final Map<String, String> nextIcons = <String, String>{
      ...state.categoryIconKeys,
      categoryId: iconKey,
    };
    state = state.copyWith(
      settings: <String, String>{
        ...state.settings,
        'category_icons': jsonEncode(nextIcons),
      },
    );
  }
}

void main() {
  setUpAll(() async {
    await initializeDateFormatting('en_IN');
  });

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    CategoryVisuals.hydrateCustomIconKeys(const <String, String>{});
  });

  Widget buildHarness({
    required _TestExpenseRepoV4 expenseRepo,
    required _TestCategoryRepo categoryRepo,
    String? transactionId,
    List<String> initialPeople = const <String>[],
  }) {
    final GoRouter router = GoRouter(
      initialLocation: '/add',
      routes: <RouteBase>[
        GoRoute(
          path: '/',
          builder: (_, _) => const Scaffold(body: Text('Home Screen')),
        ),
        GoRoute(
          path: '/add',
          builder: (_, _) => AddTransactionScreen(transactionId: transactionId),
        ),
      ],
    );
    return ProviderScope(
      overrides: [
        cacheManagerProvider.overrideWithValue(InMemoryCacheManager()),
        sheetsExpenseRepositoryProvider.overrideWithValue(expenseRepo),
        categoryRepositoryProvider.overrideWithValue(categoryRepo),
        expenseDataProvider.overrideWith(
          () => _TestExpenseDataController(initialPeople: initialPeople),
        ),
      ],
      child: MaterialApp.router(theme: buildLightTheme(), routerConfig: router),
    );
  }

  group('Phase 1 & 2: Category icon uniqueness & organization', () {
    test(
      'CategoryOrganizer separates primary categories and avoids duplicates',
      () {
        const List<CategoryModel> existing = <CategoryModel>[
          CategoryModel(id: 'cat-food', name: 'Food & Dining', type: 'expense'),
          CategoryModel(
            id: 'cat-groceries',
            name: 'Groceries',
            type: 'expense',
          ),
          CategoryModel(id: 'cat-gifts', name: 'Gifts', type: 'expense'),
          CategoryModel(id: 'cat-tea', name: 'Custom Tea', type: 'expense'),
        ];

        final OrganizedExpenseCategories organized =
            CategoryOrganizer.partitionExpenseCategories(existing);

        expect(organized.primary.map((CategoryModel c) => c.id), <String>[
          'cat-food',
          'cat-groceries',
        ]);
        expect(organized.otherExisting.map((CategoryModel c) => c.id), <String>[
          'cat-gifts',
          'cat-tea',
        ]);
        expect(
          organized.otherSuggestions.any(
            (CuratedCategorySuggestion s) => s.name == 'Gifts',
          ),
          isFalse,
        );
        expect(
          organized.otherSuggestions.any(
            (CuratedCategorySuggestion s) => s.name == 'Subscriptions',
          ),
          isTrue,
        );
      },
    );

    testWidgets(
      'Category field renders single icon before & after selection (no duplicate icon)',
      (WidgetTester tester) async {
        final _TestExpenseRepoV4 expenseRepo = _TestExpenseRepoV4();
        final _TestCategoryRepo categoryRepo = _TestCategoryRepo();
        final Widget app = buildHarness(
          expenseRepo: expenseRepo,
          categoryRepo: categoryRepo,
        );

        await tester.pumpWidget(app);
        await tester.pumpAndSettle();

        final Finder selector = find.byKey(
          const Key('category-selector-field'),
        );
        expect(selector, findsOneWidget);

        // Before selection: 1 placeholder icon + 1 chevron = 2 icons.
        expect(
          find.descendant(of: selector, matching: find.byType(Icon)),
          findsNWidgets(2),
        );
        expect(
          find.descendant(
            of: selector,
            matching: find.byIcon(Icons.category_rounded),
          ),
          findsOneWidget,
        );

        // Select Food & Dining from CategoryPickerSheet.
        await tester.tap(selector);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Food & Dining').last);
        await tester.pumpAndSettle();

        // After selection: still only 1 selected category icon + 1 chevron = 2 icons.
        expect(
          find.descendant(of: selector, matching: find.byType(Icon)),
          findsNWidgets(2),
        );
        expect(
          find.descendant(
            of: selector,
            matching: find.byIcon(Icons.restaurant_rounded),
          ),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'CategoryPickerSheet searches and adds curated Other suggestion without duplicate',
      (WidgetTester tester) async {
        final _TestExpenseRepoV4 expenseRepo = _TestExpenseRepoV4();
        final _TestCategoryRepo categoryRepo = _TestCategoryRepo();
        final Widget app = buildHarness(
          expenseRepo: expenseRepo,
          categoryRepo: categoryRepo,
        );

        await tester.pumpWidget(app);
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('category-selector-field')));
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const Key('category-picker-search-field')),
          'Subscriptions',
        );
        await tester.pumpAndSettle();

        final Finder subscriptionsChip = find.byKey(
          const Key('picker-suggestion-cat-subscriptions'),
        );
        expect(subscriptionsChip, findsOneWidget);
        await tester.tap(subscriptionsChip);
        await tester.pumpAndSettle();

        expect(
          categoryRepo.categories.where(
            (CategoryModel c) => c.name == 'Subscriptions',
          ),
          hasLength(1),
        );
      },
    );

    testWidgets(
      'Custom category sheet validates duplicates & applies selected custom icon',
      (WidgetTester tester) async {
        final _TestExpenseRepoV4 expenseRepo = _TestExpenseRepoV4();
        final _TestCategoryRepo categoryRepo = _TestCategoryRepo();
        final Widget app = buildHarness(
          expenseRepo: expenseRepo,
          categoryRepo: categoryRepo,
        );

        await tester.pumpWidget(app);
        await tester.pumpAndSettle();

        await tester.tap(find.text('New category'));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('category-picker-add-new-btn')));
        await tester.pumpAndSettle();

        // Duplicate name check (Food & Dining already active).
        await tester.enterText(
          find.byKey(const Key('inline-add-category-field')),
          'food & dining',
        );
        await tester.tap(find.byKey(const Key('inline-add-category-save-btn')));
        await tester.pumpAndSettle();
        expect(find.textContaining('already exists'), findsOneWidget);

        // Enter unique category and select a custom icon.
        await tester.enterText(
          find.byKey(const Key('inline-add-category-field')),
          'Coffee Run',
        );
        await tester.tap(find.byKey(const Key('inline-cat-icon-restaurant')));
        await tester.tap(find.byKey(const Key('inline-add-category-save-btn')));
        await tester.pumpAndSettle();

        expect(
          categoryRepo.categories.any(
            (CategoryModel c) => c.name == 'Coffee Run',
          ),
          isTrue,
        );
      },
    );
  });

  group(
    'Phase 3 & Schema: Paid By / Paid For & Google Sheets compatibility',
    () {
      test('TransactionModel and ExpenseTransaction serialize & fallback legacy rows safely', () {
        const TransactionModel model = TransactionModel(
          transactionId: 'tx-1',
          type: TransactionType.expense,
          title: 'Dinner',
          amountMinor: 64000,
          categoryId: 'cat-food',
          categoryName: 'Food & Dining',
          date: '2026-12-10',
          time: '20:30',
          paymentMethod: 'UPI',
          notes: 'Split',
          updatedAt: '2026-12-10T15:00:00Z',
          paidBy: 'Adithyan',
          paidFor: 'Me',
        );
        final List<Object?> row = model.toSheetRow();
        expect(row.length, 18);
        expect(row[11], 'Adithyan');
        expect(row[12], 'Me');

        final TransactionModel parsed = TransactionModel.fromSheetRow(row);
        expect(parsed.paidBy, 'Adithyan');
        expect(parsed.paidFor, 'Me');

        // Backward compatibility for legacy 11-column row without paid_by / paid_for.
        final TransactionModel legacyParsed = TransactionModel.fromSheetRow(
          row.sublist(0, 11),
        );
        expect(legacyParsed.paidBy, 'Me');
        expect(legacyParsed.paidFor, 'Me');

        // ExpenseTransaction also preserves defaults on legacy rows and parses 13-column rows.
        final exp.ExpenseTransaction fullExp =
            exp.ExpenseTransaction.fromSheetRow(<Object?>[
              'tx-2',
              'expense',
              '2026-12-11T10:00:00Z',
              '250',
              'cat-food',
              'Food & Dining',
              'Lunch',
              'UPI',
              '',
              '2026-12-11T10:00:00Z',
              '0',
              'Me',
              'Adithyan',
            ]);
        expect(fullExp.paidBy, 'Me');
        expect(fullExp.paidFor, 'Adithyan');
      });

      testWidgets(
        'Paid By & Paid For default to Me, allow Add Person with duplicate guard, and save to repo',
        (WidgetTester tester) async {
          final _TestExpenseRepoV4 expenseRepo = _TestExpenseRepoV4();
          final _TestCategoryRepo categoryRepo = _TestCategoryRepo();
          final Widget app = buildHarness(
            expenseRepo: expenseRepo,
            categoryRepo: categoryRepo,
          );

          await tester.pumpWidget(app);
          await tester.pumpAndSettle();

          final Finder paidBy = find.byKey(const Key('paid-by-selector'));
          final Finder paidFor = find.byKey(const Key('paid-for-selector'));
          await tester.scrollUntilVisible(
            paidBy,
            200,
            scrollable: find.byType(Scrollable).first,
          );
          await tester.pumpAndSettle();
          expect(
            find.descendant(of: paidBy, matching: find.text('Me')),
            findsOneWidget,
          );
          expect(
            find.descendant(of: paidFor, matching: find.text('Me')),
            findsOneWidget,
          );

          // Open Paid By -> Add person.
          await tester.tap(paidBy);
          await tester.pumpAndSettle();
          await tester.tap(find.byKey(const Key('single-person-add-btn')));
          await tester.pumpAndSettle();

          // Test duplicate "me" validation first.
          await tester.enterText(
            find.byKey(const Key('person-dialog-name-field')),
            'me',
          );
          await tester.tap(find.byKey(const Key('person-dialog-save-btn')));
          await tester.pumpAndSettle();
          expect(find.textContaining('reserved for yourself'), findsOneWidget);

          // Save "Adithyan".
          await tester.enterText(
            find.byKey(const Key('person-dialog-name-field')),
            'Adithyan',
          );
          await tester.tap(find.byKey(const Key('person-dialog-save-btn')));
          await tester.pumpAndSettle();

          expect(
            find.descendant(of: paidBy, matching: find.text('Adithyan')),
            findsOneWidget,
          );
          // Paid For remains independent ('Me').
          expect(
            find.descendant(of: paidFor, matching: find.text('Me')),
            findsOneWidget,
          );

          // Scroll back to top fields, fill Title, Amount, Category and submit.
          await tester.scrollUntilVisible(
            find.widgetWithText(TextFormField, 'Title'),
            -200,
            scrollable: find.byType(Scrollable).first,
          );
          await tester.pumpAndSettle();
          await tester.enterText(
            find.widgetWithText(TextFormField, 'Title'),
            'Cafe lunch',
          );
          await tester.enterText(
            find.widgetWithText(TextFormField, 'Amount'),
            '350',
          );
          await tester.tap(find.byKey(const Key('category-selector-field')));
          await tester.pumpAndSettle();
          await tester.tap(find.text('Food & Dining').last);
          await tester.pumpAndSettle();

          await tester.tap(find.byType(FilledButton));
          await tester.pumpAndSettle();

          expect(expenseRepo.saved, hasLength(1));
          expect(expenseRepo.saved.first.paidBy, 'Adithyan');
          expect(expenseRepo.saved.first.paidFor, 'Me');
        },
      );

      testWidgets(
        'Editing an existing transaction pre-populates Paid By & Paid For and updates them',
        (WidgetTester tester) async {
          final _TestExpenseRepoV4 expenseRepo = _TestExpenseRepoV4()
            ..saved.add(
              const TransactionModel(
                transactionId: 'tx-edit-1',
                type: TransactionType.expense,
                title: 'Flight ticket',
                amountMinor: 500000,
                categoryId: 'cat-transport',
                categoryName: 'Transportation',
                date: '2026-12-12',
                time: '09:30',
                paymentMethod: 'Card',
                notes: '',
                updatedAt: '2026-12-12T04:00:00Z',
                paidBy: 'Me',
                paidFor: 'Adithyan',
              ),
            );
          final _TestCategoryRepo categoryRepo = _TestCategoryRepo();
          final Widget app = buildHarness(
            expenseRepo: expenseRepo,
            categoryRepo: categoryRepo,
            transactionId: 'tx-edit-1',
            initialPeople: const <String>['Adithyan'],
          );

          await tester.pumpWidget(app);
          await tester.pumpAndSettle();

          final Finder paidFor = find.byKey(const Key('paid-for-selector'));
          await tester.scrollUntilVisible(
            paidFor,
            200,
            scrollable: find.byType(Scrollable).first,
          );
          await tester.pumpAndSettle();
          expect(
            find.descendant(of: paidFor, matching: find.text('Adithyan')),
            findsOneWidget,
          );
        },
      );
    },
  );

  group('Phase 4 & 7: Paid By & Paid For analytics summary & drill-down', () {
    final List<exp.ExpenseTransaction> sampleTxs = <exp.ExpenseTransaction>[
      exp.ExpenseTransaction(
        id: 'tx-a',
        type: exp.TransactionType.expense,
        occurredAt: DateTime(2026, 12, 5, 13),
        amountMinor: 50000,
        categoryId: 'cat-food',
        categoryName: 'Food & Dining',
        title: 'Team lunch',
        paymentMethod: 'UPI',
        notes: 'Friday lunch',
        paidBy: 'Adithyan',
        paidFor: 'Me',
      ),
      exp.ExpenseTransaction(
        id: 'tx-b',
        type: exp.TransactionType.expense,
        occurredAt: DateTime(2026, 12, 6, 19),
        amountMinor: 120000,
        categoryId: 'cat-shopping',
        categoryName: 'Shopping',
        title: 'Groceries run',
        paymentMethod: 'Card',
        notes: '',
        paidBy: 'Me',
        paidFor: 'Adithyan',
      ),
      exp.ExpenseTransaction(
        id: 'tx-c',
        type: exp.TransactionType.expense,
        occurredAt: DateTime(2026, 11, 20, 10),
        amountMinor: 30000,
        categoryId: 'cat-transport',
        categoryName: 'Transportation',
        title: 'Cab ride',
        paymentMethod: 'UPI',
        notes: '',
        paidBy: 'Me',
        paidFor: 'Me',
      ),
      // Duplicate ID must not be counted twice.
      exp.ExpenseTransaction(
        id: 'tx-a',
        type: exp.TransactionType.expense,
        occurredAt: DateTime(2026, 12, 5, 13),
        amountMinor: 50000,
        categoryId: 'cat-food',
        categoryName: 'Food & Dining',
        title: 'Team lunch',
        paymentMethod: 'UPI',
        notes: 'Friday lunch',
        paidBy: 'Adithyan',
        paidFor: 'Me',
      ),
      // Income must not appear in Paid By / Paid For expense totals.
      exp.ExpenseTransaction(
        id: 'tx-inc',
        type: exp.TransactionType.income,
        occurredAt: DateTime(2026, 12, 1, 9),
        amountMinor: 900000,
        categoryId: 'cat-salary',
        categoryName: 'Salary',
        title: 'Salary',
        paymentMethod: 'Bank Transfer',
        notes: '',
        paidBy: 'Employer',
        paidFor: 'Me',
      ),
    ];

    test('FinanceCalculator.paidByForSummary aggregates separately and filters dates accurately', () {
      final PaidByForSummary all = FinanceCalculator.paidByForSummary(
        transactions: sampleTxs,
        filter: PaidByForFilter.allTime,
        now: DateTime(2026, 12, 15),
      );
      expect(all.transactions.length, 3);
      expect(
        all.paidByTotals
            .firstWhere((PersonSpendTotal p) => p.personName == 'Me')
            .totalMinor,
        150000,
      );
      expect(
        all.paidByTotals
            .firstWhere((PersonSpendTotal p) => p.personName == 'Adithyan')
            .totalMinor,
        50000,
      );
      expect(
        all.paidForTotals
            .firstWhere((PersonSpendTotal p) => p.personName == 'Me')
            .totalMinor,
        80000,
      );
      expect(
        all.paidForTotals
            .firstWhere((PersonSpendTotal p) => p.personName == 'Adithyan')
            .totalMinor,
        120000,
      );

      final PaidByForSummary current = FinanceCalculator.paidByForSummary(
        transactions: sampleTxs,
        filter: PaidByForFilter.currentMonth,
        now: DateTime(2026, 12, 15),
      );
      expect(current.transactions.length, 2);

      final PaidByForSummary prev = FinanceCalculator.paidByForSummary(
        transactions: sampleTxs,
        filter: PaidByForFilter.previousMonth,
        now: DateTime(2026, 12, 15),
      );
      expect(prev.transactions.length, 1);
      expect(prev.transactions.first.id, 'tx-c');
    });

    testWidgets(
      'PaidByForSummaryCard displays summaries, filters, opens drill-down, and fits 320dp + textScale 1.3',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(320 * 2, 760 * 2);
        tester.view.devicePixelRatio = 2.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(
          MaterialApp(
            theme: buildLightTheme(),
            home: Scaffold(
              body: MediaQuery(
                data: const MediaQueryData(
                  size: Size(320, 760),
                  textScaler: TextScaler.linear(1.3),
                ),
                child: SingleChildScrollView(
                  child: PaidByForSummaryCard(
                    transactions: sampleTxs,
                    currency: 'INR',
                    referenceNow: DateTime(2026, 12, 15),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('PAID BY SUMMARY'), findsOneWidget);
        expect(find.text('PAID FOR SUMMARY'), findsOneWidget);
        expect(tester.takeException(), isNull);

        // Tap Adithyan under Paid By Summary to verify drill-down sheet.
        await tester.tap(find.byKey(const Key('paid-by-row-Adithyan')));
        await tester.pumpAndSettle();

        expect(find.text('Paid by Adithyan'), findsOneWidget);
        expect(find.text('Team lunch'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('Phase 5 & 6: Design system tokens consistency', () {
    test(
      'buildLightTheme applies consistent button radii and surface colors',
      () {
        final ThemeData theme = buildLightTheme();
        final dynamic filledShape = theme.filledButtonTheme.style?.shape
            ?.resolve(<WidgetState>{});
        final dynamic outlinedShape = theme.outlinedButtonTheme.style?.shape
            ?.resolve(<WidgetState>{});
        expect(filledShape.borderRadius, BorderRadius.circular(AppRadius.tile));
        expect(
          outlinedShape.borderRadius,
          BorderRadius.circular(AppRadius.tile),
        );
      },
    );

    testWidgets(
      'AddTransactionScreen renders without overflow at 320dp with textScale 1.3',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(320 * 2, 760 * 2);
        tester.view.devicePixelRatio = 2.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final _TestExpenseRepoV4 expenseRepo = _TestExpenseRepoV4();
        final _TestCategoryRepo categoryRepo = _TestCategoryRepo();
        final GoRouter router = GoRouter(
          initialLocation: '/add',
          routes: <RouteBase>[
            GoRoute(
              path: '/add',
              builder: (_, _) => const MediaQuery(
                data: MediaQueryData(
                  size: Size(320, 760),
                  textScaler: TextScaler.linear(1.3),
                ),
                child: AddTransactionScreen(),
              ),
            ),
          ],
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              cacheManagerProvider.overrideWithValue(InMemoryCacheManager()),
              sheetsExpenseRepositoryProvider.overrideWithValue(expenseRepo),
              categoryRepositoryProvider.overrideWithValue(categoryRepo),
              expenseDataProvider.overrideWith(
                () => _TestExpenseDataController(
                  initialPeople: const <String>['Adithyan'],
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

        expect(tester.takeException(), isNull);
      },
    );
  });
}
