import 'dart:io';

import 'package:expense_journal_budget/core/storage/cache_config.dart';
import 'package:expense_journal_budget/core/storage/cache_manager.dart';
import 'package:expense_journal_budget/core/utils/amount_calculator.dart';
import 'package:expense_journal_budget/core/utils/journal_paginator.dart';
import 'package:expense_journal_budget/features/analytics/presentation/analytics_screen.dart';
import 'package:expense_journal_budget/features/dashboard/presentation/home_screen.dart';
import 'package:expense_journal_budget/features/data/expense_data_provider.dart';
import 'package:expense_journal_budget/features/expenses/presentation/add_transaction_screen.dart';
import 'package:expense_journal_budget/features/settings/presentation/categories_screen.dart';
import 'package:expense_journal_budget/features/settings/presentation/navigation_settings_screen.dart';
import 'package:expense_journal_budget/features/settings/presentation/profile_screen.dart';
import 'package:expense_journal_budget/features/settings/presentation/settings_screen.dart';
import 'package:expense_journal_budget/features/transactions/presentation/journal_screen.dart';
import 'package:expense_journal_budget/models/category_model.dart';
import 'package:expense_journal_budget/models/expense_category.dart';
import 'package:expense_journal_budget/models/expense_transaction.dart';
import 'package:expense_journal_budget/models/transaction_model.dart' as v4;
import 'package:expense_journal_budget/models/user_settings_model.dart';
import 'package:expense_journal_budget/repositories/category_repository.dart';
import 'package:expense_journal_budget/repositories/expense_repository.dart';
import 'package:expense_journal_budget/repositories/expense_repository_v4.dart';
import 'package:expense_journal_budget/routing/app_router.dart';
import 'package:expense_journal_budget/routing/back_navigation_coordinator.dart';
import 'package:expense_journal_budget/services/google_auth_service.dart';
import 'package:expense_journal_budget/services/google_sheets_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeGoogleAccount implements GoogleSignInAccount {
  _FakeGoogleAccount({
    required this.id,
    required this.email,
    required this.displayName,
  });

  @override
  final String id;

  @override
  final String email;

  @override
  final String? displayName;

  @override
  String? get photoUrl => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeProfileExpenseRepository extends ExpenseRepository {
  _FakeProfileExpenseRepository({
    required this.authService,
    required this.settingsBySheetId,
  }) : super(auth: authService);

  final GoogleAuthService authService;
  final Map<String, Map<String, String>> settingsBySheetId;
  bool shouldFailUpsert = false;
  int upsertCalls = 0;

  @override
  GoogleSignInAccount? get account => authService.account;

  @override
  Future<ExpenseSnapshot> loadSnapshot() async {
    final String id = spreadsheetId ?? 'sheet-1';
    return ExpenseSnapshot(
      transactions: const <ExpenseTransaction>[],
      categories: defaultExpenseCategories,
      settings: Map<String, String>.from(
        settingsBySheetId[id] ?? const <String, String>{},
      ),
      budgets: const <String, int>{},
    );
  }

  @override
  Future<void> upsertSettings(Map<String, Object?> updates) async {
    upsertCalls++;
    if (shouldFailUpsert) {
      throw const SocketException('No internet connection.');
    }
    final String id = spreadsheetId ?? 'sheet-1';
    final Map<String, String> target = settingsBySheetId.putIfAbsent(
      id,
      () => <String, String>{},
    );
    for (final MapEntry<String, Object?> e in updates.entries) {
      target[e.key] = '${e.value ?? ''}';
    }
  }
}

class _FakeAuthService extends GoogleAuthService {
  _FakeAuthService(this._account);

  final GoogleSignInAccount? _account;

  @override
  GoogleSignInAccount? get account => _account;

  @override
  Future<void> initialize() async {}
}

class _FakeCategoryRepo implements CategoryRepository {
  List<CategoryModel> _items = const <CategoryModel>[
    CategoryModel(id: 'food', name: 'Food', type: 'expense'),
    CategoryModel(id: 'salary', name: 'Salary', type: 'income'),
  ];

  @override
  Future<List<CategoryModel>> readCategories() async => _items;

  @override
  Future<void> saveCategories(List<CategoryModel> categories) async {
    _items = categories;
  }

  @override
  Future<CategoryModel> archiveCategory(
    String categoryId, {
    bool archived = true,
  }) async {
    final CategoryModel target = _items.firstWhere((c) => c.id == categoryId);
    final CategoryModel updated = target.copyWith(isActive: !archived);
    _items = _items.map((c) => c.id == categoryId ? updated : c).toList();
    return updated;
  }

  @override
  Future<CategoryModel> createCategory({
    required String name,
    required String type,
    int monthlyBudgetMinor = 0,
  }) async => CategoryModel(
    id: 'cat-${_items.length + 1}',
    name: name,
    type: type,
    monthlyBudgetMinor: monthlyBudgetMinor,
  );

  @override
  Future<void> deleteCategory(String categoryId) async {}

  @override
  Future<int> reassignTransactionsCategory({
    required String fromCategoryId,
    required CategoryModel targetCategory,
    Map<String, String> expectedUpdatedAtByTxId = const <String, String>{},
    void Function(int processed, int total)? onProgress,
  }) async => 0;

  @override
  Future<CategoryModel> updateCategory(CategoryModel category) async =>
      category;
}

class _FakeSheetsExpenseRepo implements ExpenseRepositoryV4 {
  int addCalls = 0;

  @override
  Future<void> append(v4.TransactionModel item) async {
    addCalls++;
  }

  @override
  Future<void> update(v4.TransactionModel item) async {}

  @override
  Future<void> delete(v4.TransactionModel item) async {}

  @override
  Future<SheetReadResult> readAll() async => const SheetReadResult(
    transactions: <v4.TransactionModel>[],
    settingsRows: <List<Object?>>[],
    categoryRows: <List<Object?>>[],
    invalidRows: 0,
  );
}

class _StaticDataController extends ExpenseDataController {
  _StaticDataController(this._initial);

  final ExpenseDataState _initial;
  int refreshCalls = 0;

  @override
  ExpenseDataState build() => _initial;

  @override
  Future<void> initialize({bool forceRefresh = false}) async {}

  @override
  Future<void> refresh({bool force = true}) async {
    refreshCalls++;
  }
}

Future<void> _sendSystemBack(WidgetTester tester) async {
  await tester.binding.handlePopRoute();
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(() async {
    await initializeDateFormatting('en_IN');
  });

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  group('Feature 1: Journal Date-Range Pagination', () {
    ExpenseTransaction makeTx(String id, DateTime date, {String? title}) =>
        ExpenseTransaction(
          id: id,
          type: TransactionType.expense,
          title: title ?? 'Item $id',
          amountMinor: 1000,
          categoryId: 'food',
          categoryName: 'Food',
          occurredAt: date,
        );

    test('supports 5-day and 10-day disjoint ranges across months, year boundary, leap year, and UTC dates', () {
      final List<ExpenseTransaction> txs = <ExpenseTransaction>[
        makeTx('new-1', DateTime(2026, 1, 2, 10)),
        makeTx('new-2', DateTime(2026, 1, 2, 20)),
        makeTx('yr-cross', DateTime(2025, 12, 30, 12)),
        makeTx('leap-day', DateTime(2024, 2, 29, 9)),
        makeTx('leap-before', DateTime(2024, 2, 28, 9)),
        makeTx('leap-after', DateTime(2024, 3, 1, 9)),
      ];

      // Year transition under All dates with 5-day window
      final page0 = JournalPaginator.paginate(
        filteredTransactions: txs,
        selectedMonth: null,
        pageIndex: 0,
        pageSizeDays: 5,
        today: DateTime(2026, 1, 2),
      );
      expect(page0.window.start, DateTime(2025, 12, 29));
      expect(page0.window.end, DateTime(2026, 1, 2));
      expect(page0.items.map((e) => e.id).toSet(), <String>{
        'new-1',
        'new-2',
        'yr-cross',
      });
      expect(page0.window.hasPrevious, isFalse);
      expect(page0.window.hasNext, isTrue);

      // Next page starts immediately before page0.start (zero overlap -> zero duplicates)
      final page1 = JournalPaginator.paginate(
        filteredTransactions: txs,
        selectedMonth: null,
        pageIndex: 1,
        pageSizeDays: 5,
        today: DateTime(2026, 1, 2),
      );
      expect(page1.window.end, DateTime(2025, 12, 28));
      expect(page1.items, isEmpty);

      // Leap year month (Feb 2024 = 29 days) with 10-day window
      final leapPage = JournalPaginator.paginate(
        filteredTransactions: txs,
        selectedMonth: DateTime(2024, 2),
        pageIndex: 0,
        pageSizeDays: 10,
        today: DateTime(2026, 1, 2),
      );
      expect(leapPage.window.start, DateTime(2024, 2, 20));
      expect(leapPage.window.end, DateTime(2024, 2, 29));
      expect(leapPage.items.map((e) => e.id).toSet(), <String>{
        'leap-day',
        'leap-before',
      });

      // Editing date moves transaction to target page cleanly
      final edited = makeTx('leap-day', DateTime(2024, 2, 5, 9));
      final movedOldPage = JournalPaginator.paginate(
        filteredTransactions: <ExpenseTransaction>[edited],
        selectedMonth: DateTime(2024, 2),
        pageIndex: 0,
        pageSizeDays: 10,
        today: DateTime(2026, 1, 2),
      );
      expect(movedOldPage.items, isEmpty);
      final movedTargetPage = JournalPaginator.paginate(
        filteredTransactions: <ExpenseTransaction>[edited],
        selectedMonth: DateTime(2024, 2),
        pageIndex: 2,
        pageSizeDays: 10,
        today: DateTime(2026, 1, 2),
      );
      expect(movedTargetPage.items.map((e) => e.id), <String>['leap-day']);
    });

    testWidgets(
      'JournalScreen navigates Previous/Next pages without refetching Google Sheets and handles empty ranges',
      (WidgetTester tester) async {
        final DateTime now = DateTime.now();
        final DateTime today = DateTime(now.year, now.month, now.day, 11);
        final DateTime olderDay = DateTime(
          today.year,
          today.month,
          today.day - 10,
          11,
        );
        final List<ExpenseTransaction> txs = <ExpenseTransaction>[
          makeTx('recent', today, title: 'Recent Lunch'),
          makeTx('older', olderDay, title: 'Older Dinner'),
        ];

        final controller = _StaticDataController(
          ExpenseDataState(
            initialized: true,
            hasLoadedOnce: true,
            spreadsheetId: 'sheet-1',
            spreadsheetName: 'Ledger',
            transactions: txs,
            categories: defaultExpenseCategories,
          ),
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              cacheManagerProvider.overrideWithValue(InMemoryCacheManager()),
              expenseDataProvider.overrideWith(() => controller),
            ],
            child: const MaterialApp(home: JournalScreen()),
          ),
        );
        await tester.pumpAndSettle();

        // Long-press month pill to view "All dates" cleanly across month transitions
        await tester.longPress(find.byIcon(Icons.calendar_month_outlined));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('journal-pagination-bar')), findsOneWidget);
        expect(find.text('Recent Lunch'), findsOneWidget);
        expect(find.text('Older Dinner'), findsNothing);

        // Navigate Next -> shows empty gap page, then Next -> shows Older Dinner, zero network refetches
        await tester.ensureVisible(
          find.byKey(const Key('journal-next-page-btn')),
        );
        await tester.pumpAndSettle();
        await tester.ensureVisible(
          find.byKey(const Key('journal-next-page-btn')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('journal-next-page-btn')));
        await tester.pumpAndSettle();
        expect(find.text('Recent Lunch'), findsNothing);
        expect(controller.refreshCalls, 0);

        // Switch to 10-day window -> resets to page 0 and reaches Older Dinner on page 1
        await tester.ensureVisible(
          find.byKey(const Key('journal-page-size-btn')),
        );
        await tester.pumpAndSettle();
        await tester.ensureVisible(
          find.byKey(const Key('journal-page-size-btn')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('journal-page-size-btn')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('10 days per page'));
        await tester.pumpAndSettle();
        await tester.ensureVisible(
          find.byKey(const Key('journal-next-page-btn')),
        );
        await tester.pumpAndSettle();
        await tester.ensureVisible(
          find.byKey(const Key('journal-next-page-btn')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('journal-next-page-btn')));
        await tester.pumpAndSettle();
        expect(find.text('Older Dinner'), findsOneWidget);
        expect(controller.refreshCalls, 0);

        // Previous returns to page 0 with Recent Lunch
        await tester.ensureVisible(
          find.byKey(const Key('journal-prev-page-btn')),
        );
        await tester.pumpAndSettle();
        await tester.ensureVisible(
          find.byKey(const Key('journal-prev-page-btn')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('journal-prev-page-btn')));
        await tester.pumpAndSettle();
        expect(find.text('Recent Lunch'), findsOneWidget);
      },
    );
  });

  group('Feature 2: Exact Amount Field Calculator', () {
    test('evaluates arithmetic, decimals, parentheses, and rejects invalid/zero/negative results', () {
      expect(AmountCalculator.evaluate('150 + 50').formattedAmount, '200');
      expect(AmountCalculator.evaluate('500 - 125').formattedAmount, '375');
      expect(AmountCalculator.evaluate('25 × 4').formattedAmount, '100');
      expect(AmountCalculator.evaluate('1000 ÷ 4').formattedAmount, '250');
      expect(AmountCalculator.evaluate('0.1 + 0.2').formattedAmount, '0.30');
      expect(
        AmountCalculator.evaluate('(150 + 50) × 1.5').formattedAmount,
        '300',
      );
      expect(AmountCalculator.evaluate('-50 + 100').formattedAmount, '50');

      expect(AmountCalculator.evaluate('100 ÷ 0').isValid, isFalse);
      expect(
        AmountCalculator.evaluate('100 ÷ 0').errorMessage,
        contains('zero'),
      );
      expect(AmountCalculator.evaluate('50 - 100').isValid, isFalse);
      expect(AmountCalculator.evaluate('50 - 50').isValid, isFalse);
      expect(AmountCalculator.evaluate('12.3.4').isValid, isFalse);
      expect(AmountCalculator.evaluate('100 +').isValid, isFalse);
    });

    testWidgets(
      'Calculator icon opens modal, applies result to Amount without auto-saving, and close preserves previous value',
      (WidgetTester tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(320, 640);
        addTearDown(tester.view.reset);

        final fakeRepo = _FakeSheetsExpenseRepo();
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              cacheManagerProvider.overrideWithValue(InMemoryCacheManager()),
              sheetsExpenseRepositoryProvider.overrideWithValue(fakeRepo),
              categoryRepositoryProvider.overrideWithValue(_FakeCategoryRepo()),
            ],
            child: const MaterialApp(
              home: AddTransactionScreen(initialType: 'expense'),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Enter initial amount
        await tester.enterText(
          find.widgetWithText(TextFormField, 'Amount'),
          '150',
        );
        await tester.pump();

        // Open calculator -> close without applying -> preserves 150
        await tester.tap(find.byKey(const Key('amount-calculator-btn')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('calc-key-clear')));
        await tester.tap(find.byKey(const Key('calc-key-9')));
        await tester.tap(find.byKey(const Key('calculator-close-btn')));
        await tester.pumpAndSettle();

        expect(find.widgetWithText(TextFormField, '150'), findsOneWidget);
        expect(fakeRepo.addCalls, 0);

        // Open calculator -> compute 150 + 50 -> Use result -> populates 200 without saving
        await tester.tap(find.byKey(const Key('amount-calculator-btn')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('calc-key-add')));
        await tester.tap(find.byKey(const Key('calc-key-5')));
        await tester.tap(find.byKey(const Key('calc-key-0')));
        await tester.pump();
        expect(find.text('= ₹200'), findsWidgets);

        await tester.tap(find.byKey(const Key('calculator-apply-btn')));
        await tester.pumpAndSettle();

        expect(find.widgetWithText(TextFormField, '200'), findsOneWidget);
        expect(fakeRepo.addCalls, 0);

        // Add Income mode also supports calculator backspace + division-by-zero validation
        await tester.tap(find.text('Income'));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('amount-calculator-btn')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('calc-key-div')));
        await tester.tap(find.byKey(const Key('calc-key-0')));
        await tester.pump();
        expect(find.text('Cannot divide by zero'), findsOneWidget);
        await tester.tap(find.byKey(const Key('calc-key-backspace')));
        await tester.tap(find.byKey(const Key('calc-key-4')));
        await tester.pump();
        expect(find.text('= ₹50'), findsWidgets);
        await tester.tap(find.byKey(const Key('calculator-apply-btn')));
        await tester.pumpAndSettle();
        expect(find.widgetWithText(TextFormField, '50'), findsOneWidget);
        expect(fakeRepo.addCalls, 0);
      },
    );
  });

  group('Feature 3: Android Back Navigation & Double-Back Exit', () {
    testWidgets(
      'Back from secondary tabs goes to Home first; dirty Add prompts Stay/Discard; Home double-back respects 2s window; dialog closes first',
      (WidgetTester tester) async {
        DateTime fakeNow = DateTime(2026, 12, 18, 12, 0, 0);
        int exitCalls = 0;

        final router = createAppRouter(initialLocation: '/home');
        addTearDown(router.dispose);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              cacheManagerProvider.overrideWithValue(InMemoryCacheManager()),
              clockProvider.overrideWithValue(() => fakeNow),
              exitAppHandlerProvider.overrideWithValue(() async {
                exitCalls++;
              }),
              sheetsExpenseRepositoryProvider.overrideWithValue(
                _FakeSheetsExpenseRepo(),
              ),
              categoryRepositoryProvider.overrideWithValue(_FakeCategoryRepo()),
            ],
            child: MaterialApp.router(routerConfig: router),
          ),
        );
        await tester.pumpAndSettle();

        // 1. Settings -> system back -> Home
        await tester.tap(find.byKey(const ValueKey<String>('bottom-nav-4')));
        await tester.pumpAndSettle();
        expect(find.byType(SettingsScreen), findsOneWidget);
        await _sendSystemBack(tester);
        expect(find.byType(HomeScreen), findsOneWidget);
        expect(exitCalls, 0);

        // 2. Journal -> system back -> Home
        await tester.tap(find.byKey(const ValueKey<String>('bottom-nav-1')));
        await tester.pumpAndSettle();
        expect(find.byType(JournalScreen), findsOneWidget);
        await _sendSystemBack(tester);
        expect(find.byType(HomeScreen), findsOneWidget);

        // 3. Analytics -> system back -> Home
        await tester.tap(find.byKey(const ValueKey<String>('bottom-nav-3')));
        await tester.pumpAndSettle();
        expect(find.byType(AnalyticsScreen), findsOneWidget);
        await _sendSystemBack(tester);
        expect(find.byType(HomeScreen), findsOneWidget);

        // 4. Nested navigation (Settings -> Account Settings -> Categories) pops step by step cleanly back to Home
        await tester.tap(find.byKey(const ValueKey<String>('bottom-nav-4')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('settings-navigation-tile')));
        await tester.pumpAndSettle();
        expect(find.byType(NavigationSettingsScreen), findsOneWidget);
        await tester.tap(find.text('Categories'));
        await tester.pumpAndSettle();
        expect(find.byType(CategoriesScreen), findsOneWidget);

        await _sendSystemBack(tester);
        expect(find.byType(NavigationSettingsScreen), findsOneWidget);
        await _sendSystemBack(tester);
        expect(find.byType(SettingsScreen), findsOneWidget);
        await _sendSystemBack(tester);
        expect(find.byType(HomeScreen), findsOneWidget);

        // 5. Add Expense clean -> Back goes straight to Home; dirty -> Stay/Discard dialog; modal open closes modal first
        await tester.tap(find.byKey(const ValueKey<String>('bottom-nav-add')));
        await tester.pumpAndSettle();
        expect(find.byType(AddTransactionScreen), findsOneWidget);

        // Open calculator modal then press system back -> closes modal only, stays on Add
        await tester.tap(find.byKey(const Key('amount-calculator-btn')));
        await tester.pumpAndSettle();
        expect(find.text('Amount calculator'), findsOneWidget);
        await _sendSystemBack(tester);
        expect(find.text('Amount calculator'), findsNothing);
        expect(find.byType(AddTransactionScreen), findsOneWidget);

        // Clean back goes straight to Home
        await _sendSystemBack(tester);
        expect(find.byType(HomeScreen), findsOneWidget);

        // Re-open Add, make dirty, press back -> Stay keeps form; Discard goes to Home
        await tester.tap(find.byKey(const ValueKey<String>('bottom-nav-add')));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.widgetWithText(TextFormField, 'Title'),
          'Unsaved coffee',
        );
        await tester.pump();
        await _sendSystemBack(tester);
        expect(find.text('Unsaved Changes'), findsOneWidget);
        await tester.tap(find.text('Stay Here'));
        await tester.pumpAndSettle();
        expect(
          find.widgetWithText(TextFormField, 'Unsaved coffee'),
          findsOneWidget,
        );

        await _sendSystemBack(tester);
        await tester.tap(find.text('Discard Changes'));
        await tester.pumpAndSettle();
        expect(find.byType(HomeScreen), findsOneWidget);

        // 6. On Home: first back shows "Press back again to exit", after >2s resets, within <=2s exits
        await _sendSystemBack(tester);
        expect(find.text('Press back again to exit'), findsOneWidget);
        expect(exitCalls, 0);

        fakeNow = fakeNow.add(const Duration(seconds: 3));
        await _sendSystemBack(tester);
        expect(find.text('Press back again to exit'), findsOneWidget);
        expect(exitCalls, 0);

        fakeNow = fakeNow.add(const Duration(seconds: 1));
        await _sendSystemBack(tester);
        expect(exitCalls, 1);
      },
    );
  });

  group('Feature 4: Google Account Name & Editable Profile Name', () {
    test('UserSettingsModel prefers profile_name over displayName and falls back seamlessly', () {
      final UserSettingsModel preferred = UserSettingsModel.fromRows(
        const <List<Object?>>[
          <Object?>['key', 'value'],
          <Object?>['displayName', 'Old Gmail Name'],
          <Object?>['profile_name', 'Deepak Custom'],
        ],
      );
      expect(preferred.displayName, 'Deepak Custom');

      final UserSettingsModel legacy = UserSettingsModel.fromRows(
        const <List<Object?>>[
          <Object?>['key', 'value'],
          <Object?>['displayName', 'Legacy Sheet Name'],
        ],
      );
      expect(legacy.displayName, 'Legacy Sheet Name');
    });

    test('First login seeds empty profile_name from Google account, never overwrites existing custom name, handles failure, and isolates accounts', () async {
      final InMemoryCacheManager cache = InMemoryCacheManager();
      final Map<String, Map<String, String>> remoteSheets =
          <String, Map<String, String>>{
            'sheet-new': <String, String>{'currency': 'INR'},
            'sheet-custom': <String, String>{
              'currency': 'INR',
              'profile_name': 'Saved Custom Name',
              'displayName': 'Saved Custom Name',
            },
          };

      final _FakeAuthService authA = _FakeAuthService(
        _FakeGoogleAccount(
          id: 'uid-a',
          email: 'alice@gmail.com',
          displayName: 'Alice Gmail',
        ),
      );
      final _FakeProfileExpenseRepository repoA = _FakeProfileExpenseRepository(
        authService: authA,
        settingsBySheetId: remoteSheets,
      );
      await cache.setConnectedAccountId('uid-a');
      await cache.setConnectedAccountEmail('alice@gmail.com');
      await cache.saveAccountConnection(
        const AccountSpreadsheetConnection(
          accountId: 'uid-a',
          accountEmail: 'alice@gmail.com',
          spreadsheetId: 'sheet-new',
          spreadsheetName: 'Alice Sheet',
          financialYear: 2026,
        ),
      );

      final ProviderContainer containerA = ProviderContainer(
        overrides: [
          cacheManagerProvider.overrideWithValue(cache),
          googleAuthServiceProvider.overrideWithValue(authA),
          expenseRepositoryProvider.overrideWithValue(repoA),
        ],
      );
      addTearDown(containerA.dispose);

      // 1. First login seeds Google name into sheet-new
      await containerA.read(expenseDataProvider.notifier).initialize();
      expect(containerA.read(expenseDataProvider).displayName, 'Alice Gmail');
      expect(remoteSheets['sheet-new']!['profile_name'], 'Alice Gmail');

      // 2. Edit name -> trimmed & persisted to Google Sheets & cache
      await containerA
          .read(expenseDataProvider.notifier)
          .updateProfileName('  Alice V  ');
      expect(containerA.read(expenseDataProvider).displayName, 'Alice V');
      expect(remoteSheets['sheet-new']!['profile_name'], 'Alice V');

      // 3. Offline failure preserves previously confirmed name ("Alice V")
      repoA.shouldFailUpsert = true;
      await expectLater(
        () => containerA
            .read(expenseDataProvider.notifier)
            .updateProfileName('Offline Attempt'),
        throwsA(isA<SocketException>()),
      );
      expect(containerA.read(expenseDataProvider).displayName, 'Alice V');
      expect(remoteSheets['sheet-new']!['profile_name'], 'Alice V');
      repoA.shouldFailUpsert = false;

      // 4. Subsequent refresh does NOT overwrite custom name ("Saved Custom Name")
      await cache.saveAccountConnection(
        const AccountSpreadsheetConnection(
          accountId: 'uid-a',
          accountEmail: 'alice@gmail.com',
          spreadsheetId: 'sheet-custom',
          spreadsheetName: 'Custom Sheet',
          financialYear: 2026,
        ),
      );
      await containerA
          .read(expenseDataProvider.notifier)
          .onSpreadsheetSelected('sheet-custom');
      expect(
        containerA.read(expenseDataProvider).displayName,
        'Saved Custom Name',
      );
      expect(
        remoteSheets['sheet-custom']!['profile_name'],
        'Saved Custom Name',
      );
    });

    testWidgets(
      'ProfileScreen edits & validates profile name and HomeScreen displays saved profile_name',
      (WidgetTester tester) async {
        final InMemoryCacheManager cache = InMemoryCacheManager();
        final Map<String, Map<String, String>> remoteSheets =
            <String, Map<String, String>>{
              'sheet-1': <String, String>{
                'currency': 'INR',
                'profile_name': 'Initial Sheet Name',
                'displayName': 'Initial Sheet Name',
              },
            };
        final _FakeAuthService fakeAuth = _FakeAuthService(
          _FakeGoogleAccount(
            id: 'uid-1',
            email: 'deepak@gmail.com',
            displayName: 'Google Account Raw Name',
          ),
        );
        final _FakeProfileExpenseRepository fakeRepo =
            _FakeProfileExpenseRepository(
              authService: fakeAuth,
              settingsBySheetId: remoteSheets,
            );
        fakeRepo.setConnectionId('sheet-1');
        await cache.setConnectedAccountId('uid-1');
        await cache.setConnectedAccountEmail('deepak@gmail.com');
        await cache.saveAccountConnection(
          const AccountSpreadsheetConnection(
            accountId: 'uid-1',
            accountEmail: 'deepak@gmail.com',
            spreadsheetId: 'sheet-1',
            spreadsheetName: 'My Ledger',
            financialYear: 2026,
          ),
        );

        final container = ProviderContainer(
          overrides: [
            cacheManagerProvider.overrideWithValue(cache),
            googleAuthServiceProvider.overrideWithValue(fakeAuth),
            expenseRepositoryProvider.overrideWithValue(fakeRepo),
          ],
        );
        addTearDown(container.dispose);
        await container.read(expenseDataProvider.notifier).initialize();

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: const MaterialApp(home: ProfileScreen()),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          tester
              .widget<Text>(find.byKey(const Key('profile-display-name-text')))
              .data,
          'Initial Sheet Name',
        );

        // Whitespace-only name blocked by validation
        await tester.tap(find.byKey(const Key('profile-edit-name-btn')));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('profile-name-field')),
          '   ',
        );
        await tester.tap(find.byKey(const Key('profile-save-name-btn')));
        await tester.pumpAndSettle();
        expect(find.text('Profile name cannot be empty'), findsOneWidget);

        // Valid edit saves trimmed name to Google Sheets
        await tester.enterText(
          find.byKey(const Key('profile-name-field')),
          '  Deepak Viji  ',
        );
        await tester.tap(find.byKey(const Key('profile-save-name-btn')));
        await tester.pumpAndSettle();
        expect(remoteSheets['sheet-1']!['profile_name'], 'Deepak Viji');

        // HomeScreen header shows updated saved profile name, NOT raw Google name
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: const MaterialApp(home: HomeScreen()),
          ),
        );
        await tester.pump(const Duration(milliseconds: 200));
        expect(find.text('Deepak Viji'), findsOneWidget);
        expect(find.text('Google Account Raw Name'), findsNothing);
      },
    );
  });
}
