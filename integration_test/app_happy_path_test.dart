import 'package:expense_journal_budget/core/storage/cache_manager.dart';
import 'package:expense_journal_budget/features/authentication/auth_controller.dart';
import 'package:expense_journal_budget/features/authentication/auth_state.dart';
import 'package:expense_journal_budget/features/data/expense_data_provider.dart';
import 'package:expense_journal_budget/features/settings/presentation/notification_settings_section.dart';
import 'package:expense_journal_budget/models/category_model.dart';
import 'package:expense_journal_budget/models/expense_category.dart';
import 'package:expense_journal_budget/models/expense_transaction.dart' as exp;
import 'package:expense_journal_budget/models/transaction_model.dart' as v4;
import 'package:expense_journal_budget/repositories/category_repository.dart';
import 'package:expense_journal_budget/repositories/expense_repository.dart';
import 'package:expense_journal_budget/repositories/expense_repository_v4.dart';
import 'package:expense_journal_budget/routing/app_router.dart';
import 'package:expense_journal_budget/services/google_auth_service.dart';
import 'package:expense_journal_budget/services/google_sheets_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:integration_test/integration_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _HappyGoogleUser implements GoogleSignInAccount {
  @override
  String get id => 'integration-user-1';

  @override
  String get email => 'happy@kanakupillai.app';

  @override
  String? get displayName => 'Happy User';

  @override
  String? get photoUrl => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _HappyAuthService extends GoogleAuthService {
  final GoogleSignInAccount _user = _HappyGoogleUser();

  @override
  GoogleSignInAccount? get account => _user;

  @override
  Future<void> initialize() async {}
}

class _HappyAuthController extends AuthController {
  @override
  AuthState build() => AuthSignedIn(
    user: _HappyGoogleUser(),
    grantedScopes: const <String>['https://www.googleapis.com/auth/drive.file'],
    tokenTestResult: 'ok',
  );
}

class _FakeSheetsStoreRepository extends ExpenseRepository {
  _FakeSheetsStoreRepository({required super.auth});

  final List<v4.TransactionModel> v4Items = <v4.TransactionModel>[];
  final List<ExpenseCategory> cats = defaultExpenseCategories;
  final Map<String, String> sheetSettings = <String, String>{
    'salaryMinor': '6000000',
    'monthlyBudgetMinor': '2500000',
    'currency': 'INR',
  };

  @override
  Future<ExpenseSnapshot> loadSnapshot() async {
    return ExpenseSnapshot(
      transactions: <exp.ExpenseTransaction>[
        for (final v4.TransactionModel m in v4Items)
          exp.ExpenseTransaction(
            id: m.transactionId,
            type: m.type == v4.TransactionType.income
                ? exp.TransactionType.income
                : exp.TransactionType.expense,
            title: m.title,
            amountMinor: m.amountMinor,
            categoryId: m.categoryId,
            categoryName: m.categoryName,
            occurredAt: DateTime.tryParse(m.date) ?? DateTime.now(),
            paymentMethod: m.paymentMethod,
            notes: m.notes,
            updatedAt: m.updatedAt,
          ),
      ],
      categories: cats,
      settings: sheetSettings,
      budgets: const <String, int>{},
    );
  }
}

class _FakeV4Repo implements ExpenseRepositoryV4 {
  _FakeV4Repo(this._store);
  final _FakeSheetsStoreRepository _store;

  @override
  Future<void> append(v4.TransactionModel item) async {
    _store.v4Items.add(item);
  }

  @override
  Future<void> update(v4.TransactionModel item) async {}

  @override
  Future<void> delete(v4.TransactionModel item) async {}

  @override
  Future<SheetReadResult> readAll() async => SheetReadResult(
    transactions: List<v4.TransactionModel>.from(_store.v4Items),
    settingsRows: const <List<Object?>>[],
    categoryRows: const <List<Object?>>[],
    invalidRows: 0,
  );
}

class _FakeCatRepo implements CategoryRepository {
  final List<CategoryModel> _cats = const <CategoryModel>[
    CategoryModel(id: 'food', name: 'Food', type: 'expense'),
    CategoryModel(id: 'transport', name: 'Transport', type: 'expense'),
    CategoryModel(id: 'salary', name: 'Salary', type: 'income'),
  ];

  @override
  Future<List<CategoryModel>> readCategories() async => _cats;

  @override
  Future<void> saveCategories(List<CategoryModel> categories) async {}

  @override
  Future<CategoryModel> createCategory({
    required String name,
    required String type,
    int monthlyBudgetMinor = 0,
  }) async => CategoryModel(id: name.toLowerCase(), name: name, type: type);

  @override
  Future<CategoryModel> updateCategory(CategoryModel category) async =>
      category;

  @override
  Future<CategoryModel> archiveCategory(
    String categoryId, {
    bool archived = true,
  }) async => CategoryModel(id: categoryId, name: categoryId, type: 'expense');

  @override
  Future<int> reassignTransactionsCategory({
    required String fromCategoryId,
    required CategoryModel targetCategory,
    Map<String, String> expectedUpdatedAtByTxId = const <String, String>{},
    void Function(int processed, int total)? onProgress,
  }) async => 0;

  @override
  Future<void> deleteCategory(String categoryId) async {}
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'Integration happy path: Dashboard -> Add expense -> Journal -> Analytics -> Settings against fake sheets',
    (WidgetTester tester) async {
      await initializeDateFormatting('en_IN');
      SharedPreferences.setMockInitialValues(<String, Object>{
        'connected_spreadsheet_id': 'fake-sheet-happy-1',
        'connected_spreadsheet_name': 'Kanakupillai_2026',
        'connected_account_id': 'integration-user-1',
        'connected_account_email': 'happy@kanakupillai.app',
      });

      final cache = InMemoryCacheManager();
      await cache.setSpreadsheetId('fake-sheet-happy-1');
      await cache.setSpreadsheetName('Kanakupillai_2026');
      await cache.setConnectedAccountId('integration-user-1');
      await cache.setConnectedAccountEmail('happy@kanakupillai.app');

      final authSvc = _HappyAuthService();
      final repo = _FakeSheetsStoreRepository(auth: authSvc);
      repo.setConnectionId('fake-sheet-happy-1');
      final v4Repo = _FakeV4Repo(repo);
      final catRepo = _FakeCatRepo();

      final router = createAppRouter(
        initialLocation: '/home',
        authState: () => AuthSignedIn(
          user: _HappyGoogleUser(),
          grantedScopes: const <String>[
            'https://www.googleapis.com/auth/drive.file',
          ],
          tokenTestResult: 'ok',
        ),
        cacheManager: () => cache,
      );
      addTearDown(router.dispose);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            cacheManagerProvider.overrideWithValue(cache),
            googleAuthServiceProvider.overrideWithValue(authSvc),
            authControllerProvider.overrideWith(_HappyAuthController.new),
            expenseRepositoryProvider.overrideWithValue(repo),
            sheetsExpenseRepositoryProvider.overrideWithValue(v4Repo),
            categoryRepositoryProvider.overrideWithValue(catRepo),
            autoPromptFirstTimeNotificationsProvider.overrideWithValue(false),
          ],
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pumpAndSettle();

      // 1. Dashboard loads cleanly with fake sheet connected.
      expect(find.text('MONTHLY BALANCE'), findsOneWidget);

      // 2. Navigate to Add tab and record an expense.
      await tester.tap(find.byKey(const ValueKey<String>('bottom-nav-add')));
      await tester.pumpAndSettle();
      expect(find.text('Add expense'), findsOneWidget);

      await tester.enterText(
        find.byType(TextFormField).at(0),
        'Metro Card Topup',
      );
      await tester.enterText(find.byType(TextFormField).at(1), '450');
      await tester.tap(find.byType(DropdownButtonFormField<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Food').last);
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byType(FilledButton).first);
      await tester.tap(find.byType(FilledButton).first);
      await tester.pumpAndSettle();

      expect(repo.v4Items, hasLength(1));
      expect(repo.v4Items.single.title, 'Metro Card Topup');
      expect(repo.v4Items.single.amountMinor, 45000);

      // 3. Navigate to Journal and verify Journal tab renders cleanly.
      await tester.tap(find.byKey(const ValueKey<String>('bottom-nav-1')));
      await tester.pumpAndSettle();
      expect(find.text('Expense Journal'), findsOneWidget);

      // 4. Navigate to Analytics and verify calculations & charts.
      await tester.tap(find.byKey(const ValueKey<String>('bottom-nav-3')));
      await tester.pumpAndSettle();
      expect(find.text('Analytics'), findsOneWidget);

      // 5. Navigate to Settings and verify main items & Account Settings sub-page.
      await tester.tap(find.byKey(const ValueKey<String>('bottom-nav-4')));
      await tester.pumpAndSettle();
      expect(find.text('Account Settings'), findsOneWidget);
      expect(find.text('Monthly salary'), findsOneWidget);
      expect(find.text('Monthly budget goal'), findsOneWidget);
      expect(find.text('Notification Preferences'), findsOneWidget);

      await tester.tap(find.byKey(const Key('settings-navigation-tile')));
      await tester.pumpAndSettle();
      expect(find.text('Profile'), findsOneWidget);
      expect(find.text('Google Sheets'), findsOneWidget);
    },
  );
}
