import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';

import 'package:expense_journal_budget/core/storage/cache_manager.dart';
import 'package:expense_journal_budget/features/data/expense_data_provider.dart';
import 'package:expense_journal_budget/features/expenses/presentation/add_transaction_screen.dart';
import 'package:expense_journal_budget/features/settings/presentation/categories_screen.dart';
import 'package:expense_journal_budget/features/transactions/application/transactions_controller.dart';
import 'package:expense_journal_budget/models/category_model.dart';
import 'package:expense_journal_budget/models/expense_category.dart';

class _TestExpenseDataController extends ExpenseDataController {
  _TestExpenseDataController(this._initial);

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

  @override
  Future<void> addCategory(ExpenseCategory category) async {
    state = state.copyWith(
      categories: <ExpenseCategory>[...state.categories, category],
    );
  }
}

class _TestCategoriesController extends CategoriesController {
  _TestCategoriesController(this._list);

  List<CategoryModel> _list;

  @override
  Future<List<CategoryModel>> build() async => _list;

  @override
  Future<void> addCategory(CategoryModel category) async {
    _list = <CategoryModel>[..._list, category];
    state = AsyncData<List<CategoryModel>>(_list);
  }
}

void main() {
  setUpAll(() async {
    await initializeDateFormatting('en_IN');
  });

  group(
    'Add Category modal close safety (no TextEditingController after dispose)',
    () {
      testWidgets(
        'CategoriesScreen Add Category sheet closes cleanly via Cancel, scrim tap, and Save without FlutterError',
        (WidgetTester tester) async {
          final ExpenseDataState seeded = ExpenseDataState(
            spreadsheetId: 'sheet-1',
            initialized: true,
            hasLoadedOnce: true,
            categories: const <ExpenseCategory>[
              ExpenseCategory(id: 'food', name: 'Food', type: 'expense'),
            ],
          );

          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                cacheManagerProvider.overrideWithValue(InMemoryCacheManager()),
                expenseDataProvider.overrideWith(
                  () => _TestExpenseDataController(seeded),
                ),
              ],
              child: const MaterialApp(home: CategoriesScreen()),
            ),
          );
          await tester.pumpAndSettle();

          // 1. Open via Add category button -> type text -> tap Cancel during animation.
          await tester.tap(find.byTooltip('Add category'));
          await tester.pumpAndSettle();
          await tester.enterText(
            find.byKey(const Key('category-sheet-name-field')),
            'Pets',
          );
          await tester.tap(find.text('Cancel'));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 100));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);

          // 2. Open again -> type text -> dismiss by tapping barrier scrim outside sheet.
          await tester.tap(find.byTooltip('Add category'));
          await tester.pumpAndSettle();
          await tester.enterText(
            find.byKey(const Key('category-sheet-name-field')),
            'Books',
          );
          await tester.tapAt(const Offset(20, 20));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 100));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);

          // 3. Open again -> Save new category -> no exception after close animation.
          await tester.tap(find.byTooltip('Add category'));
          await tester.pumpAndSettle();
          await tester.enterText(
            find.byKey(const Key('category-sheet-name-field')),
            'Gifts',
          );
          await tester.tap(find.byKey(const Key('category-sheet-save-btn')));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 100));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          expect(find.text('Gifts'), findsOneWidget);
        },
      );

      testWidgets(
        'AddTransactionScreen New category sheet closes cleanly via scrim dismiss and Save without FlutterError',
        (WidgetTester tester) async {
          final ExpenseDataState seeded = ExpenseDataState(
            spreadsheetId: 'sheet-1',
            initialized: true,
            hasLoadedOnce: true,
          );
          final List<CategoryModel> initialCats = <CategoryModel>[
            const CategoryModel(id: 'cat-food', name: 'Food', type: 'expense'),
          ];

          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                cacheManagerProvider.overrideWithValue(InMemoryCacheManager()),
                expenseDataProvider.overrideWith(
                  () => _TestExpenseDataController(seeded),
                ),
                categoriesListProvider.overrideWith(
                  () => _TestCategoriesController(initialCats),
                ),
              ],
              child: const MaterialApp(home: AddTransactionScreen()),
            ),
          );
          await tester.pumpAndSettle();

          // 1. Open CategoryPickerSheet -> Add new dialog -> type text -> dismiss by tapping outside.
          await tester.tap(find.text('New category'));
          await tester.pumpAndSettle();
          await tester.tap(
            find.byKey(const Key('category-picker-add-new-btn')),
          );
          await tester.pumpAndSettle();
          await tester.enterText(
            find.byKey(const Key('inline-add-category-field')),
            'Subscriptions',
          );
          await tester.tapAt(const Offset(20, 20));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 100));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);

          // 2. Re-open Add new dialog -> save -> cleanly closes and selects new category.
          await tester.tap(
            find.byKey(const Key('category-picker-add-new-btn')),
          );
          await tester.pumpAndSettle();
          await tester.enterText(
            find.byKey(const Key('inline-add-category-field')),
            'Subscriptions',
          );
          await tester.tap(
            find.byKey(const Key('inline-add-category-save-btn')),
          );
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 100));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        },
      );
    },
  );
}
