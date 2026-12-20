import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:expense_journal_budget/core/storage/cache_manager.dart';
import 'package:expense_journal_budget/core/utils/text_capitalizer.dart';
import 'package:expense_journal_budget/core/widgets/design_system_widgets.dart';
import 'package:expense_journal_budget/features/data/expense_data_provider.dart';
import 'package:expense_journal_budget/features/dashboard/presentation/home_screen.dart';
import 'package:expense_journal_budget/features/transactions/presentation/journal_screen.dart';
import 'package:expense_journal_budget/models/expense_category.dart';
import 'package:expense_journal_budget/models/expense_transaction.dart';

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

void main() {
  setUpAll(() async {
    await initializeDateFormatting('en_IN');
  });

  group('TextCapitalizer', () {
    test('capitalizes first letter of standard UI phrases', () {
      expect(TextCapitalizer.sentenceCase('expense'), 'Expense');
      expect(TextCapitalizer.sentenceCase('income'), 'Income');
      expect(TextCapitalizer.sentenceCase('food expense'), 'Food expense');
      expect(TextCapitalizer.sentenceCase('monthly report'), 'Monthly report');
      expect(
        TextCapitalizer.sentenceCase('add transaction'),
        'Add transaction',
      );
      expect(
        TextCapitalizer.sentenceCase('no transactions yet'),
        'No transactions yet',
      );
    });

    test(
      'preserves emails, URLs, spreadsheet IDs, acronyms, and brand names',
      () {
        expect(
          TextCapitalizer.sentenceCase('user@example.com'),
          'user@example.com',
        );
        expect(
          TextCapitalizer.sentenceCase(
            'https://docs.google.com/spreadsheets/d/123',
          ),
          'https://docs.google.com/spreadsheets/d/123',
        );
        expect(
          TextCapitalizer.sentenceCase(
            '1BxiMVs0XRA5nFMdKvBdBZjgmUUqptlbs74OgvE2upms',
          ),
          '1BxiMVs0XRA5nFMdKvBdBZjgmUUqptlbs74OgvE2upms',
        );
        expect(TextCapitalizer.label('upi'), 'UPI');
        expect(TextCapitalizer.label('atm withdrawal'), 'ATM withdrawal');
        expect(TextCapitalizer.label('kanakupillai'), 'Kanakupillai');
        expect(TextCapitalizer.label('Kanakupillai'), 'Kanakupillai');
        expect(TextCapitalizer.label('Google Sheets'), 'Google Sheets');
        expect(TextCapitalizer.label(''), '');
      },
    );
  });

  group('CacheManager write throttling', () {
    test('throttles rapid recordActivity writes within 30 seconds', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      final SharedPreferencesCacheManager cache = SharedPreferencesCacheManager(
        prefs,
      );

      final DateTime t0 = DateTime.utc(2026, 5, 1, 10, 0, 0);
      await cache.recordActivity(t0);
      expect(cache.lastActiveTimestamp, t0);

      // Within 30s -> skipped disk write to prevent frame jank on rapid navigation.
      await cache.recordActivity(t0.add(const Duration(seconds: 10)));
      expect(cache.lastActiveTimestamp, t0);

      // Beyond 30s -> persisted.
      final DateTime t1 = t0.add(const Duration(seconds: 35));
      await cache.recordActivity(t1);
      expect(cache.lastActiveTimestamp, t1);
    });
  });

  group('Widget capitalization & lazy rendering', () {
    testWidgets('EmptyState capitalizes lowercase title, message, and action', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: EmptyState(
              title: 'no expenses',
              message: 'add your first expense.',
              actionLabel: 'add transaction',
            ),
          ),
        ),
      );

      expect(find.text('No expenses'), findsOneWidget);
      expect(find.text('Add your first expense.'), findsOneWidget);
      expect(find.text('Add transaction'), findsOneWidget);
    });

    testWidgets(
      'JournalScreen lazily builds large list and capitalizes display labels without mutating stored data',
      (WidgetTester tester) async {
        final DateTime baseDate = DateTime.now();
        final List<ExpenseTransaction> txs = List<ExpenseTransaction>.generate(
          200,
          (int i) => ExpenseTransaction(
            id: 'tx-$i',
            title: 'Coffee #$i',
            amountMinor: 12000 + i,
            type: TransactionType.expense,
            categoryId: 'cat-food',
            categoryName: 'food expense',
            occurredAt: baseDate.subtract(Duration(minutes: i * 10)),
            notes: '',
            paymentMethod: 'upi',
          ),
        );
        const ExpenseCategory category = ExpenseCategory(
          id: 'cat-food',
          name: 'food expense',
          type: 'expense',
        );

        final ExpenseDataState seeded = ExpenseDataState(
          spreadsheetId: 'sheet-123',
          spreadsheetName: 'Expenses',
          transactions: txs,
          categories: const <ExpenseCategory>[category],
          settings: const <String, String>{'currency': 'INR'},
          hasLoadedOnce: true,
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              expenseDataProvider.overrideWith(
                () => _SeededExpenseDataController(seeded),
              ),
            ],
            child: const MaterialApp(home: JournalScreen()),
          ),
        );
        await tester.pumpAndSettle();

        // Viewport only builds the visible rows (not all 200 items eagerly).
        expect(find.textContaining('Coffee #'), findsWidgets);
        expect(find.text('Coffee #199'), findsNothing);

        // Display shows capitalized category & payment method while raw model stays untouched.
        expect(find.textContaining('Food expense · UPI'), findsWidgets);
        expect(txs.first.categoryName, 'food expense');
        expect(txs.first.paymentMethod, 'upi');
      },
    );

    testWidgets(
      'HomeScreen displays only top 5 recent items and capitalizes category text',
      (WidgetTester tester) async {
        final DateTime now = DateTime.now();
        final List<ExpenseTransaction> txs = List<ExpenseTransaction>.generate(
          15,
          (int i) => ExpenseTransaction(
            id: 'home-tx-$i',
            title: 'Item $i',
            amountMinor: 5000,
            type: TransactionType.expense,
            categoryId: 'cat-food',
            categoryName: 'food expense',
            occurredAt: now.subtract(Duration(hours: i)),
          ),
        );
        const ExpenseCategory category = ExpenseCategory(
          id: 'cat-food',
          name: 'food expense',
          type: 'expense',
        );

        final ExpenseDataState seeded = ExpenseDataState(
          spreadsheetId: 'sheet-123',
          spreadsheetName: 'Expenses',
          transactions: txs,
          categories: const <ExpenseCategory>[category],
          settings: const <String, String>{'currency': 'INR'},
          hasLoadedOnce: true,
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              expenseDataProvider.overrideWith(
                () => _SeededExpenseDataController(seeded),
              ),
            ],
            child: const MaterialApp(home: HomeScreen()),
          ),
        );
        await tester.pumpAndSettle();

        await tester.scrollUntilVisible(
          find.text('Recent transactions'),
          300,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();

        expect(find.text('Item 0'), findsOneWidget);
        expect(find.text('Item 4'), findsOneWidget);
        expect(find.text('Item 5', skipOffstage: false), findsNothing);
        expect(find.textContaining('Food expense'), findsWidgets);
        expect(category.name, 'food expense');
      },
    );
  });
}
