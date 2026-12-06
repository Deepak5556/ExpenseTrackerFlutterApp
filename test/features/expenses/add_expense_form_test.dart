import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:expense_journal_budget/core/storage/cache_manager.dart';
import 'package:expense_journal_budget/features/data/expense_data_provider.dart';
import 'package:expense_journal_budget/features/expenses/presentation/add_transaction_screen.dart';
import 'package:expense_journal_budget/features/transactions/application/transactions_controller.dart';
import 'package:expense_journal_budget/models/category_model.dart';
import 'package:expense_journal_budget/models/transaction_model.dart';
import 'package:expense_journal_budget/repositories/category_repository.dart';
import 'package:expense_journal_budget/repositories/expense_repository_v4.dart';
import 'package:expense_journal_budget/services/google_sheets_service.dart';

class FakeExpenseRepositoryV4 implements ExpenseRepositoryV4 {
  bool shouldFail = false;
  bool shouldDelay = false;
  final List<TransactionModel> saved = <TransactionModel>[];

  @override
  Future<void> append(TransactionModel item) async {
    if (shouldDelay) {
      await Future<void>.delayed(const Duration(milliseconds: 500));
    }
    if (shouldFail) {
      throw Exception('Simulated network error');
    }
    saved.add(item);
  }

  @override
  Future<void> update(TransactionModel item) async {
    if (shouldFail) throw Exception('Simulated update error');
  }

  @override
  Future<void> delete(TransactionModel item) async {}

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

class FakeCategoryRepository implements CategoryRepository {
  List<CategoryModel> categories = CategoriesController.defaultCategories;
  @override
  Future<List<CategoryModel>> readCategories() async => categories;
  @override
  Future<void> saveCategories(List<CategoryModel> cats) async {
    categories = cats;
  }
}

void main() {
  setUpAll(() async {
    await initializeDateFormatting('en_IN');
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  Widget buildTestScreen({
    required FakeExpenseRepositoryV4 fakeRepo,
    FakeCategoryRepository? fakeCatRepo,
    String initialType = 'expense',
    String? transactionId,
  }) {
    return ProviderScope(
      overrides: [
        cacheManagerProvider.overrideWithValue(InMemoryCacheManager()),
        sheetsExpenseRepositoryProvider.overrideWithValue(fakeRepo),
        categoryRepositoryProvider.overrideWithValue(
          fakeCatRepo ?? FakeCategoryRepository(),
        ),
      ],
      child: MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: AddTransactionScreen(
            initialType: initialType,
            transactionId: transactionId,
          ),
        ),
      ),
    );
  }

  group('Add Transaction Form Widget Tests', () {
    testWidgets('Empty submit displays inline validation errors', (
      WidgetTester tester,
    ) async {
      final fakeRepo = FakeExpenseRepositoryV4();
      await tester.pumpWidget(buildTestScreen(fakeRepo: fakeRepo));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // Tap the save button without typing
      final saveButton = find.byType(FilledButton);
      expect(saveButton, findsOneWidget);
      await tester.tap(saveButton);
      await tester.pump();

      // Check inline validation error messages
      expect(find.text('Amount is required'), findsOneWidget);
      expect(find.text('Title is required'), findsOneWidget);
      expect(find.text('Please choose a category'), findsOneWidget);
      expect(fakeRepo.saved, isEmpty);
    });

    testWidgets('Category dropdown filters by transaction type and resets on switch', (
      WidgetTester tester,
    ) async {
      final fakeRepo = FakeExpenseRepositoryV4();
      await tester.pumpWidget(buildTestScreen(fakeRepo: fakeRepo));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // Open the category dropdown in Expense mode
      final dropdown = find.byType(DropdownButtonFormField<String>);
      expect(dropdown, findsOneWidget);
      await tester.tap(dropdown);
      await tester.pumpAndSettle();

      // Expense categories appear, Income categories do NOT
      expect(find.text('Food & Dining').last, findsOneWidget);
      expect(find.text('Salary'), findsNothing);

      // Select Food & Dining
      await tester.tap(find.text('Food & Dining').last);
      await tester.pumpAndSettle();
      expect(find.text('Food & Dining'), findsOneWidget);

      // Switch to Income
      await tester.tap(find.text('Income'));
      await tester.pumpAndSettle();

      // Selected expense category must be reset
      expect(find.text('Food & Dining'), findsNothing);

      // Open dropdown again -> Income categories appear, Expense categories do NOT
      await tester.tap(find.byType(DropdownButtonFormField<String>));
      await tester.pumpAndSettle();
      expect(find.text('Salary').last, findsOneWidget);
      expect(find.text('Food & Dining'), findsNothing);
    });

    testWidgets('Shows empty state message when no categories exist for selected type', (
      WidgetTester tester,
    ) async {
      final fakeRepo = FakeExpenseRepositoryV4();
      final fakeCats = FakeCategoryRepository()
        ..categories = const <CategoryModel>[
          CategoryModel(id: 'cat-salary', name: 'Salary', type: 'income'),
        ];
      await tester.pumpWidget(
        buildTestScreen(fakeRepo: fakeRepo, fakeCatRepo: fakeCats),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(
        find.textContaining('No expense categories available yet'),
        findsOneWidget,
      );
    });

    testWidgets('Disables save button, displays progress while saving, and updates dashboard state', (
      WidgetTester tester,
    ) async {
      final fakeRepo = FakeExpenseRepositoryV4()..shouldDelay = true;
      late ProviderContainer container;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            cacheManagerProvider.overrideWithValue(InMemoryCacheManager()),
            sheetsExpenseRepositoryProvider.overrideWithValue(fakeRepo),
            categoryRepositoryProvider.overrideWithValue(
              FakeCategoryRepository(),
            ),
          ],
          child: Consumer(
            builder: (BuildContext context, WidgetRef ref, Widget? child) {
              container = ProviderScope.containerOf(context);
              return const MaterialApp(
                home: MediaQuery(
                  data: MediaQueryData(disableAnimations: true),
                  child: AddTransactionScreen(initialType: 'expense'),
                ),
              );
            },
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // Fill in amount
      await tester.enterText(
        find.widgetWithText(TextFormField, '0.00'),
        '250.50',
      );

      // Select category from dropdown
      await tester.tap(find.byType(DropdownButtonFormField<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Food & Dining').last);
      await tester.pumpAndSettle();

      // Fill in title
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Title'),
        'Lunch with team',
      );
      await tester.pump();

      // Tap Save
      await tester.tap(find.byType(FilledButton));
      await tester.pump(); // Enter saving state

      // Save button text updates to progress state and disables duplicate taps
      expect(find.text('Saving to Google Sheets…'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      await tester.tap(find.byType(FilledButton)); // duplicate tap ignored

      // Let the delayed future finish
      await tester.pump(const Duration(milliseconds: 600));
      expect(fakeRepo.saved.length, 1);
      expect(fakeRepo.saved.first.title, 'Lunch with team');
      expect(fakeRepo.saved.first.amountMinor, 25050);

      // Verify dashboard expenseDataProvider also updated immediately
      final dashTransactions = container.read(expenseDataProvider).transactions;
      expect(dashTransactions.length, 1);
      expect(dashTransactions.first.title, 'Lunch with team');
      expect(dashTransactions.first.amountMinor, 25050);
    });

    testWidgets('Displays inline error banner on failure and preserves form values', (
      WidgetTester tester,
    ) async {
      final fakeRepo = FakeExpenseRepositoryV4()..shouldFail = true;
      await tester.pumpWidget(buildTestScreen(fakeRepo: fakeRepo));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // Enter form details
      await tester.enterText(
        find.widgetWithText(TextFormField, '0.00'),
        '500',
      );
      await tester.tap(find.byType(DropdownButtonFormField<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Food & Dining').last);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Title'),
        'Weekly milk',
      );
      await tester.pump();

      // Submit
      await tester.tap(find.byType(FilledButton));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // Inline error banner appears with Retry button
      expect(find.text('Retry'), findsOneWidget);
      expect(find.byIcon(Icons.error_outline_rounded), findsOneWidget);

      // Verify form values remain preserved
      expect(find.text('500'), findsOneWidget);
      expect(find.text('Weekly milk'), findsOneWidget);
    });
  });
}
