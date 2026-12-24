import 'package:expense_journal_budget/core/errors/conflict_failure.dart';
import 'package:expense_journal_budget/core/storage/cache_manager.dart';
import 'package:expense_journal_budget/core/theme/app_theme.dart';
import 'package:expense_journal_budget/core/theme/pdf_themes.dart';
import 'package:expense_journal_budget/core/utils/monthly_report_builder.dart';
import 'package:expense_journal_budget/features/data/expense_data_provider.dart';
import 'package:expense_journal_budget/features/expenses/presentation/add_transaction_screen.dart';
import 'package:expense_journal_budget/features/reports/presentation/monthly_report_screen.dart';
import 'package:expense_journal_budget/features/transactions/application/transactions_controller.dart';
import 'package:expense_journal_budget/models/category_model.dart';
import 'package:expense_journal_budget/models/expense_allocation_model.dart';
import 'package:expense_journal_budget/models/expense_category.dart';
import 'package:expense_journal_budget/models/expense_transaction.dart' as exp;
import 'package:expense_journal_budget/models/person_model.dart';
import 'package:expense_journal_budget/models/transaction_model.dart' as v4;
import 'package:expense_journal_budget/repositories/category_repository.dart';
import 'package:expense_journal_budget/repositories/expense_repository.dart';
import 'package:expense_journal_budget/repositories/sheets_repositories.dart';
import 'package:expense_journal_budget/services/google_auth_service.dart';
import 'package:expense_journal_budget/services/google_sheets_service.dart';
import 'package:expense_journal_budget/services/pdf_report_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:googleapis_auth/googleapis_auth.dart' as google_auth;
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _MockAuthClient implements google_auth.AuthClient {
  @override
  void close() {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeAuthService extends GoogleAuthService {
  @override
  Future<void> initialize() async {}

  @override
  Future<google_auth.AuthClient> authorizedClient({
    bool allowPrompt = false,
  }) async => _MockAuthClient();
}

/// Simulates a Google Sheets worksheet storing raw rows in memory and enforcing
/// GoogleSheetsService-compatible version checking across add -> read -> edit.
class _InMemorySheetExpenseRepoV4 extends SheetsExpenseRepository {
  _InMemorySheetExpenseRepoV4({
    required GoogleAuthService auth,
    List<List<Object?>>? initialRows,
  }) : rows = <List<Object?>>[transactionHeaders, ...?initialRows],
       super(auth, const GoogleSheetsService(), () => 'sheet-1');

  final List<List<Object?>> rows;
  int appendCount = 0;
  int updateCount = 0;
  Object? errorOnUpdate;

  @override
  Future<SheetReadResult> readAll() async {
    final ParsedTransactions parsed = parsePhase4Transactions(rows);
    return SheetReadResult(
      transactions: parsed.transactions,
      settingsRows: const <List<Object?>>[],
      categoryRows: const <List<Object?>>[],
      invalidRows: parsed.invalidRows,
    );
  }

  @override
  Future<void> append(v4.TransactionModel item) async {
    appendCount++;
    rows.add(item.toSheetRow());
  }

  @override
  Future<void> update(v4.TransactionModel item) async {
    await updateAndReturn(item);
  }

  @override
  Future<v4.TransactionModel> updateAndReturn(v4.TransactionModel item) async {
    if (errorOnUpdate != null) {
      throw errorOnUpdate!;
    }
    updateCount++;
    final String cleanId = item.transactionId.trim();
    final int idx = rows.indexWhere(
      (List<Object?> r) =>
          r.isNotEmpty &&
          '${r[0]}'.trim() == cleanId &&
          (r.length <= 9 || '${r[9] ?? ''}'.trim().isEmpty),
    );
    if (idx < 1) {
      throw StateError('Transaction no longer exists.');
    }
    final List<Object?> oldRow = rows[idx];
    final v4.TransactionModel current = v4.TransactionModel.fromSheetRow(
      oldRow,
    );
    final String storedCell = oldRow.length > 10 ? '${oldRow[10] ?? ''}' : '';
    if (!exp.isMatchingRowVersion(
      expectedUpdatedAt: item.updatedAt,
      actualVersion: current.updatedAt,
      storedUpdatedCell: storedCell,
    )) {
      throw ConflictFailure(current);
    }
    final List<Object?> updatedRow = item
        .copyWith(updatedAt: DateTime.now().toUtc().toIso8601String())
        .toSheetRow();
    rows[idx] = updatedRow;
    return v4.TransactionModel.fromSheetRow(updatedRow);
  }

  @override
  Future<void> delete(v4.TransactionModel item) async {
    rows.removeWhere(
      (List<Object?> r) =>
          r.isNotEmpty && '${r[0]}'.trim() == item.transactionId.trim(),
    );
  }
}

class _StaticCategoryRepo implements CategoryRepository {
  _StaticCategoryRepo(this.items);
  final List<CategoryModel> items;

  @override
  Future<CategoryModel> archiveCategory(
    String categoryId, {
    bool archived = true,
  }) async => items.firstWhere((CategoryModel c) => c.id == categoryId);

  @override
  Future<CategoryModel> createCategory({
    required String name,
    required String type,
    int monthlyBudgetMinor = 0,
  }) async => CategoryModel(id: 'custom', name: name, type: type);

  @override
  Future<void> deleteCategory(String categoryId) async {}

  @override
  Future<List<CategoryModel>> readCategories() async => items;

  @override
  Future<int> reassignTransactionsCategory({
    required String fromCategoryId,
    required CategoryModel targetCategory,
    Map<String, String> expectedUpdatedAtByTxId = const <String, String>{},
    void Function(int processed, int total)? onProgress,
  }) async => 0;

  @override
  Future<void> saveCategories(List<CategoryModel> categories) async {}

  @override
  Future<CategoryModel> updateCategory(CategoryModel category) async =>
      category;
}

class _StubExpenseRepo extends ExpenseRepository {
  _StubExpenseRepo({required super.auth});

  @override
  Future<String?> loadConnectionId() async => 'sheet-1';

  @override
  Future<ExpenseSnapshot> loadSnapshot() async => const ExpenseSnapshot(
    transactions: <exp.ExpenseTransaction>[],
    categories: <ExpenseCategory>[],
    settings: <String, String>{'currency': 'INR'},
    budgets: <String, int>{},
  );
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await initializeDateFormatting('en_IN');
  });

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  group('Phase 1 & 2: Dashboard PDF Report & Official Default App Logo', () {
    test('Official AppLogo.png exists in rootBundle and is embedded automatically in generated dashboard PDFs', () async {
      final ByteData logoData = await rootBundle.load(
        'assets/logo/AppLogo.png',
      );
      expect(logoData.lengthInBytes, greaterThan(1000));

      final ExpenseDataState richState = ExpenseDataState(
        spreadsheetId: 'sheet-1',
        settings: const <String, String>{
          'currency': 'INR',
          'profile_name': 'Adithyan',
          'monthlyBudgetMinor': '2500000',
        },
        categories: const <ExpenseCategory>[
          ExpenseCategory(
            id: 'rent',
            name: 'Rent',
            type: 'expense',
            monthlyBudgetMinor: 1000000,
          ),
          ExpenseCategory(
            id: 'food',
            name: 'Food & Dining',
            type: 'expense',
            monthlyBudgetMinor: 600000,
          ),
          ExpenseCategory(
            id: 'travel',
            name: 'Travel',
            type: 'expense',
            monthlyBudgetMinor: 200000,
          ),
          ExpenseCategory(id: 'salary', name: 'Salary', type: 'income'),
        ],
        budgets: const <String, int>{
          '2026-12|rent': 1000000,
          '2026-12|food': 500000,
          '2026-12|travel': 200000,
        },
        people: const <PersonModel>[
          PersonModel(id: PersonModel.selfId, name: 'Me'),
          PersonModel(id: 'p-1', name: 'Karthik'),
        ],
        transactions: <exp.ExpenseTransaction>[
          exp.ExpenseTransaction(
            id: 'inc-1',
            type: exp.TransactionType.income,
            title: 'December Salary',
            amountMinor: 7500000,
            categoryId: 'salary',
            categoryName: 'Salary',
            occurredAt: DateTime(2026, 12, 1, 9, 30),
            incomeFrom: 'Company',
          ),
          exp.ExpenseTransaction(
            id: 'exp-rent',
            type: exp.TransactionType.expense,
            title: 'Apartment Rent',
            amountMinor: 1000000,
            categoryId: 'rent',
            categoryName: 'Rent',
            occurredAt: DateTime(2026, 12, 5, 10, 0),
            paymentMethod: 'Net banking',
          ),
          exp.ExpenseTransaction(
            id: 'exp-food',
            type: exp.TransactionType.expense,
            title: 'Team Dinner',
            amountMinor: 420000,
            categoryId: 'food',
            categoryName: 'Food & Dining',
            occurredAt: DateTime(2026, 12, 12, 20, 0),
            paidBy: 'Me',
            paidFor: 'Me, Karthik',
            paidById: PersonModel.selfId,
            paidForIds: const <String>[PersonModel.selfId, 'p-1'],
          ),
          exp.ExpenseTransaction(
            id: 'exp-travel',
            type: exp.TransactionType.expense,
            title: 'Weekend Trip',
            amountMinor: 350000,
            categoryId: 'travel',
            categoryName: 'Travel',
            occurredAt: DateTime(2026, 12, 18, 8, 15),
          ),
        ],
        allocations: <ExpenseAllocationModel>[
          ExpenseAllocationModel(
            allocationId: 'a-1',
            transactionId: 'exp-food',
            personId: 'p-1',
            shareMinor: 210000,
            paidMinor: 0,
            paymentStatus: AllocationPaymentStatus.pending,
          ),
        ],
      );

      final MonthlyReportData report = MonthlyReportBuilder.build(
        data: richState,
        year: 2026,
        month: 12,
      );

      expect(report.fixedExpensesMinor, 1000000);
      expect(report.variableExpensesMinor, 770000);
      expect(report.dailyActivity[12]?.expenseMinor, 420000);
      expect(report.dailyActivity[1]?.incomeMinor, 7500000);
      expect(report.highestSpendDay, 5);
      expect(report.upcomingBills.length, 1);
      expect(report.upcomingBills.single.amountMinor, 210000);

      final MonthlyPdfBudgetRow travelBudget = report.budgetRows.firstWhere(
        (MonthlyPdfBudgetRow r) => r.categoryName == 'Travel',
      );
      expect(travelBudget.status, 'Over Budget');
      expect(travelBudget.differenceMinor, -150000);

      final MonthlyPdfBudgetRow rentBudget = report.budgetRows.firstWhere(
        (MonthlyPdfBudgetRow r) => r.categoryName == 'Rent',
      );
      expect(rentBudget.isFixed, isTrue);
      expect(rentBudget.status, 'On Track');

      final PdfReportService pdfService = PdfReportService();
      for (final PdfThemeSpec theme in PdfThemes.all) {
        final Uint8List pdfBytes = await pdfService.buildReportPdf(
          report,
          theme: theme,
        );
        expect(pdfBytes.length, greaterThan(4000));
        expect(String.fromCharCodes(pdfBytes.take(4)), '%PDF');
      }
    });

    testWidgets(
      'MonthlyReportScreen PDF theme dialog shows official app logo by default & Restore Default App Logo works',
      (WidgetTester tester) async {
        final _FakeAuthService auth = _FakeAuthService();
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              googleAuthServiceProvider.overrideWithValue(auth),
              expenseRepositoryProvider.overrideWithValue(
                _StubExpenseRepo(auth: auth),
              ),
              cacheManagerProvider.overrideWithValue(InMemoryCacheManager()),
            ],
            child: MaterialApp(
              theme: buildLightTheme(),
              home: const MonthlyReportScreen(
                initialYear: 2026,
                initialMonth: 12,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.text('Official Kanakupillai App Logo active'),
          findsOneWidget,
        );

        await tester.tap(find.byKey(const Key('pdf-choose-theme-btn')));
        await tester.pumpAndSettle();

        expect(find.text('Official Kanakupillai App Logo'), findsOneWidget);
        await tester.enterText(
          find.byKey(const Key('pdf-custom-image-url-field')),
          'https://example.com/custom.png',
        );
        await tester.pumpAndSettle();

        final Finder restoreLogoBtn = find.byKey(
          const Key('pdf-restore-default-logo-btn'),
        );
        expect(restoreLogoBtn, findsOneWidget);
        await tester.ensureVisible(restoreLogoBtn);
        await tester.pump();
        await tester.tap(restoreLogoBtn);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));

        expect(
          tester
              .widget<TextField>(
                find.byKey(const Key('pdf-custom-image-url-field')),
              )
              .controller
              ?.text,
          isEmpty,
        );
      },
    );
  });

  group('Phase 3: Existing Expense Edit Fixes & Version Reliability', () {
    test('TransactionModel and ExpenseTransaction safely parse short dates, unpadded times, and numeric serial dates', () {
      final v4.TransactionModel shortDate = v4.TransactionModel.fromSheetRow(
        <Object?>[
          'tx-short',
          'expense',
          'Bus Ticket',
          5000,
          'transport',
          'Transport',
          '2026-12-5',
          'Cash',
          '',
          '',
          'v1',
        ],
      );
      expect(shortDate.date, '2026-12-05');
      expect(shortDate.time, '');

      final v4.TransactionModel singleDigitTime =
          v4.TransactionModel.fromSheetRow(<Object?>[
            'tx-single',
            'expense',
            'Tea',
            2000,
            'food',
            'Food',
            '2026-12-5T9:5:00',
            'Cash',
            '',
            '',
            'v1',
          ]);
      expect(singleDigitTime.date, '2026-12-05');
      expect(singleDigitTime.time, '09:05');

      final v4.TransactionModel serialDate = v4.TransactionModel.fromSheetRow(
        <Object?>[
          'tx-serial',
          'expense',
          'Metro',
          4500,
          'transport',
          'Transport',
          46380.5, // Google Sheets UNFORMATTED_VALUE date serial
          'UPI',
          '',
          '',
          'v1',
        ],
      );
      expect(serialDate.date, startsWith('2026-'));
      expect(serialDate.time, '12:00');
    });

    test('Adding a transaction then editing it consecutively does NOT trigger false ConflictFailure while preserving genuine conflict checks', () async {
      final _FakeAuthService auth = _FakeAuthService();
      final _InMemorySheetExpenseRepoV4 sheetRepo = _InMemorySheetExpenseRepoV4(
        auth: auth,
      );

      final ProviderContainer container = ProviderContainer(
        overrides: [
          googleAuthServiceProvider.overrideWithValue(auth),
          expenseRepositoryProvider.overrideWithValue(
            _StubExpenseRepo(auth: auth),
          ),
          cacheManagerProvider.overrideWithValue(InMemoryCacheManager()),
          sheetsExpenseRepositoryProvider.overrideWithValue(sheetRepo),
        ],
      );
      addTearDown(container.dispose);

      final TransactionsController ctrl = container.read(
        transactionsControllerProvider.notifier,
      );
      final v4.TransactionModel created = v4.TransactionModel(
        transactionId: 'edit-flow-1',
        type: v4.TransactionType.expense,
        title: 'Initial Coffee',
        amountMinor: 12000,
        categoryId: 'food',
        categoryName: 'Food & Dining',
        date: '2026-12-20',
        time: '10:15',
        paymentMethod: 'UPI',
        updatedAt: '2026-12-20T04:45:00Z',
      );

      final TransactionMutationResult addRes = await ctrl.add(created);
      expect(addRes, isA<MutationSuccess>());
      final v4.TransactionModel storedAfterAdd =
          (addRes as MutationSuccess).item;
      expect(storedAfterAdd.updatedAt, contains('#'));

      // Edit #1 right away (previously caused false ConflictFailure due to missing #hash).
      final TransactionMutationResult edit1 = await ctrl.edit(
        storedAfterAdd.copyWith(
          title: 'Coffee + Croissant',
          amountMinor: 25000,
        ),
      );
      expect(edit1, isA<MutationSuccess>());
      final v4.TransactionModel afterEdit1 = (edit1 as MutationSuccess).item;
      expect(afterEdit1.title, 'Coffee + Croissant');
      expect(afterEdit1.amountMinor, 25000);
      expect(sheetRepo.rows.length, 2); // No duplicate rows created!

      // Edit #2 back-to-back in the same session!
      final TransactionMutationResult edit2 = await ctrl.edit(
        afterEdit1.copyWith(notes: 'Morning cafe meeting'),
      );
      expect(edit2, isA<MutationSuccess>());
      expect(sheetRepo.rows.length, 2);

      // Genuine external edit in Sheets MUST still raise MutationConflict.
      sheetRepo.rows[1][2] = 'Modified by someone else in Sheets';
      final TransactionMutationResult conflict = await ctrl.edit(
        (edit2 as MutationSuccess).item.copyWith(amountMinor: 30000),
      );
      expect(conflict, isA<MutationConflict>());
    });

    testWidgets(
      'AddTransactionScreen loads existing expense (even with archived category), updates amount & description cleanly, and preserves edits if saving fails',
      (WidgetTester tester) async {
        final v4.TransactionModel existingModel = const v4.TransactionModel(
          transactionId: 'tx-old-archived',
          type: v4.TransactionType.expense,
          title: 'Old Electricity Bill',
          amountMinor: 145000,
          categoryId: 'cat-archived-util',
          categoryName: 'Old Utilities',
          date: '2026-11-10',
          time: '14:30',
          paymentMethod: 'Net banking',
          notes: 'November bill',
          updatedAt: 'v1',
        );
        final _FakeAuthService auth = _FakeAuthService();
        final _InMemorySheetExpenseRepoV4 sheetRepo =
            _InMemorySheetExpenseRepoV4(
              auth: auth,
              initialRows: <List<Object?>>[existingModel.toSheetRow()],
            );
        final _StaticCategoryRepo catRepo = _StaticCategoryRepo(
          const <CategoryModel>[
            CategoryModel(
              id: 'cat-food',
              name: 'Food & Dining',
              type: 'expense',
            ),
            CategoryModel(
              id: 'cat-archived-util',
              name: 'Old Utilities',
              type: 'expense',
              isActive: false,
            ),
          ],
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              googleAuthServiceProvider.overrideWithValue(auth),
              expenseRepositoryProvider.overrideWithValue(
                _StubExpenseRepo(auth: auth),
              ),
              cacheManagerProvider.overrideWithValue(InMemoryCacheManager()),
              sheetsExpenseRepositoryProvider.overrideWithValue(sheetRepo),
              categoryRepositoryProvider.overrideWithValue(catRepo),
            ],
            child: MaterialApp(
              theme: buildLightTheme(),
              home: const AddTransactionScreen(
                transactionId: 'tx-old-archived',
              ),
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));
        await tester.pump(const Duration(milliseconds: 200));

        expect(find.text('Old Electricity Bill'), findsOneWidget);
        expect(find.text('1450'), findsOneWidget);
        expect(find.text('Old Utilities'), findsOneWidget);

        // Edit Title & Amount.
        final Finder titleField = find.widgetWithText(
          TextFormField,
          'Old Electricity Bill',
        );
        await tester.enterText(titleField, 'Updated Power Bill');
        final Finder amountField = find.widgetWithText(TextFormField, '1450');
        await tester.enterText(amountField, '1625');
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));

        // Simulate permission failure (HTTP 403) first: must NOT pop, must preserve modified text.
        sheetRepo.errorOnUpdate = Exception('HTTP status 403');
        await tester.tap(find.text('Update transaction'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        expect(find.text('Updated Power Bill'), findsOneWidget);
        expect(find.text('1625'), findsOneWidget);
        expect(sheetRepo.updateCount, 0);

        // Clear failure & save again: must succeed cleanly with zero duplicate rows.
        sheetRepo.errorOnUpdate = null;
        await tester.tap(find.text('Update transaction'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));

        expect(sheetRepo.updateCount, 1);
        expect(sheetRepo.rows.length, 2);
        final v4.TransactionModel saved = v4.TransactionModel.fromSheetRow(
          sheetRepo.rows[1],
        );
        expect(saved.transactionId, 'tx-old-archived');
        expect(saved.title, 'Updated Power Bill');
        expect(saved.amountMinor, 162500);
        expect(saved.categoryId, 'cat-archived-util');
        expect(saved.notes, 'November bill');
      },
    );
  });
}
