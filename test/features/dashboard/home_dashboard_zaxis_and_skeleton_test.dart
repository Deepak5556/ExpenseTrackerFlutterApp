import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';

import 'package:expense_journal_budget/core/storage/cache_manager.dart';
import 'package:expense_journal_budget/core/widgets/design_system_widgets.dart';
import 'package:expense_journal_budget/core/widgets/skeleton_loader.dart';
import 'package:expense_journal_budget/features/dashboard/presentation/home_screen.dart';
import 'package:expense_journal_budget/features/data/expense_data_provider.dart';

class _TestExpenseDataController extends ExpenseDataController {
  _TestExpenseDataController(this._initialState);

  final ExpenseDataState _initialState;

  @override
  ExpenseDataState build() => _initialState;
}

void main() {
  setUpAll(() async {
    await initializeDateFormatting('en_IN');
  });

  group('Home Dashboard Z-Axis & Skeleton Loading Tests', () {
    testWidgets(
      'Quick action card is elevated in a top Stack layer with Material elevation',
      (WidgetTester tester) async {
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              cacheManagerProvider.overrideWithValue(InMemoryCacheManager()),
            ],
            child: const MaterialApp(home: Scaffold(body: HomeScreen())),
          ),
        );
        await tester.pump(const Duration(milliseconds: 200));

        // FloatingActionCard is rendered inside a Stack and backed by elevated Material
        final stackFinder = find.ancestor(
          of: find.byType(FloatingActionCard),
          matching: find.byType(Stack),
        );
        expect(stackFinder, findsWidgets);

        final material = tester.widget<Material>(
          find
              .descendant(
                of: find.byType(FloatingActionCard),
                matching: find.byType(Material),
              )
              .first,
        );
        expect(material.elevation, greaterThan(0));

        expect(find.text('Expense'), findsOneWidget);
        expect(find.text('Income'), findsOneWidget);
        expect(find.text('Journal'), findsOneWidget);
        expect(find.text('More'), findsOneWidget);
      },
    );

    testWidgets(
      'Displays skeleton loaders and hides ₹0 balance during initial connected load',
      (WidgetTester tester) async {
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              cacheManagerProvider.overrideWithValue(InMemoryCacheManager()),
              expenseDataProvider.overrideWith(
                () => _TestExpenseDataController(
                  const ExpenseDataState(
                    spreadsheetId: 'sheet-123',
                    loading: true,
                    hasLoadedOnce: false,
                  ),
                ),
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
        await tester.pump(const Duration(milliseconds: 100));

        // Skeletons must appear while connected and waiting for first snapshot
        expect(find.byType(DashboardSkeleton), findsOneWidget);
        expect(find.byType(SkeletonBox), findsWidgets);

        // Should NOT display fake ₹0 KPIs or fake balance text before data arrives
        expect(find.text('₹0'), findsNothing);
        expect(find.text('Monthly salary'), findsNothing);
      },
    );

    testWidgets(
      'Transitions from skeleton to real dashboard cards once loaded',
      (WidgetTester tester) async {
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              cacheManagerProvider.overrideWithValue(InMemoryCacheManager()),
              expenseDataProvider.overrideWith(
                () => _TestExpenseDataController(
                  const ExpenseDataState(
                    spreadsheetId: 'sheet-123',
                    initialized: true,
                    hasLoadedOnce: true,
                    loading: false,
                    settings: <String, String>{'salaryMinor': '5000000'},
                  ),
                ),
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

        expect(find.byType(DashboardSkeleton), findsNothing);
        expect(find.text('MONTHLY SALARY'), findsOneWidget);
        expect(find.text('EXPENSES'), findsOneWidget);
      },
    );
  });
}
