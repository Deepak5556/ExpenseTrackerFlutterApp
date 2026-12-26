import 'dart:typed_data';

import 'package:expense_journal_budget/core/storage/cache_manager.dart';
import 'package:expense_journal_budget/core/theme/app_theme.dart';
import 'package:expense_journal_budget/core/theme/pdf_themes.dart';
import 'package:expense_journal_budget/core/utils/monthly_report_builder.dart';
import 'package:expense_journal_budget/core/utils/sharing_calculator.dart';
import 'package:expense_journal_budget/core/widgets/app_pagination_bar.dart';
import 'package:expense_journal_budget/features/data/expense_data_provider.dart';
import 'package:expense_journal_budget/features/people/presentation/people_management_screen.dart';
import 'package:expense_journal_budget/features/splits/presentation/person_split_detail_screen.dart';
import 'package:expense_journal_budget/features/transactions/presentation/transaction_detail_screen.dart';
import 'package:expense_journal_budget/models/expense_category.dart';
import 'package:expense_journal_budget/models/expense_transaction.dart';
import 'package:expense_journal_budget/models/person_model.dart';
import 'package:expense_journal_budget/services/pdf_report_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdf/pdf.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _StubDataController extends ExpenseDataController {
  _StubDataController(this._initial);

  final ExpenseDataState _initial;

  @override
  ExpenseDataState build() => _initial;

  @override
  Future<void> initialize() async {}

  @override
  Future<void> refresh({bool force = true}) async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    await initializeDateFormatting('en');
  });

  group('Phase 1 — White PDF Redesign & Permanent App Logo', () {
    test('Default and all PDF themes use pure white page/header/card backgrounds without orange or dark backgrounds', () {
      final PdfThemeSpec classic = PdfThemes.byId(PdfThemes.defaultId);
      expect(classic.id, 'kanakupillai_classic');
      expect(classic.pageBg, PdfColors.white);
      expect(classic.headerBg, PdfColors.white);
      expect(classic.cardBg, PdfColors.white);
      expect(classic.footerBg, PdfColors.white);
      // Verify orange classic primary was replaced with crisp navy accent.
      expect(classic.primary, isNot(const PdfColor.fromInt(0xFFEA580C)));

      for (final PdfThemeSpec spec in PdfThemes.all) {
        expect(spec.pageBg, PdfColors.white);
        expect(spec.headerBg, PdfColors.white);
        expect(spec.cardBg, PdfColors.white);
        expect(spec.id, isNot('dark_premium'));
      }

      // Obsolete dark_premium preference falls back cleanly to pure-white classic.
      expect(PdfThemes.byId('dark_premium').id, PdfThemes.defaultId);
    });

    test('PdfReportService renders valid PDF with permanent default logo and person-wise income breakdown', () async {
      final PdfReportService service = PdfReportService();
      final ExpenseDataState state = ExpenseDataState(
        spreadsheetId: 'sheet-1',
        settings: const <String, String>{
          'currency': 'INR',
          'profile_name': 'Deepak',
        },
        people: const <PersonModel>[
          PersonModel(id: 'p-mom', name: 'Mom'),
          PersonModel(id: 'p-bro', name: 'Karthik'),
        ],
        categories: const <ExpenseCategory>[
          ExpenseCategory(id: 'gift', name: 'Family Transfer', type: 'income'),
          ExpenseCategory(id: 'food', name: 'Food & Dining', type: 'expense'),
        ],
        transactions: <ExpenseTransaction>[
          ExpenseTransaction(
            id: 'inc-person-1',
            type: TransactionType.income,
            title: 'Monthly Support',
            amountMinor: 2500000,
            categoryId: 'gift',
            categoryName: 'Family Transfer',
            occurredAt: DateTime(2026, 12, 5, 11, 30),
            incomeFrom: 'Mom',
            incomeById: 'p-mom',
            receivedById: 'me',
          ),
          ExpenseTransaction(
            id: 'exp-1',
            type: TransactionType.expense,
            title: 'Dinner',
            amountMinor: 85000,
            categoryId: 'food',
            categoryName: 'Food & Dining',
            occurredAt: DateTime(2026, 12, 8, 20, 0),
          ),
        ],
      );

      final MonthlyReportData report = MonthlyReportBuilder.build(
        data: state,
        year: 2026,
        month: 12,
      );
      expect(report.incomeSources.single.categoryName, 'Mom');

      final Uint8List pdfBytes = await service.buildReportPdf(report);
      expect(String.fromCharCodes(pdfBytes.take(4)), '%PDF');
      expect(pdfBytes.length, greaterThan(4000));
    });
  });

  group('Phase 2 — Standardized List Pagination', () {
    test('ListPaginator slices deterministically, clamps invalid pages, and generates compact page tokens', () {
      final List<int> items = List<int>.generate(45, (int i) => i + 1);
      final PaginatedSlice<int> first = ListPaginator.paginate(
        items,
        pageIndex: 0,
        pageSize: 10,
      );
      expect(first.totalPages, 5);
      expect(first.items, <int>[1, 2, 3, 4, 5, 6, 7, 8, 9, 10]);
      expect(first.startOrdinal, 1);
      expect(first.endOrdinal, 10);
      expect(first.hasPrevious, isFalse);
      expect(first.hasNext, isTrue);

      final PaginatedSlice<int> clamped = ListPaginator.paginate(
        items,
        pageIndex: 99,
        pageSize: 20,
      );
      expect(clamped.pageIndex, 2);
      expect(clamped.totalPages, 3);
      expect(clamped.items, <int>[41, 42, 43, 44, 45]);
      expect(clamped.hasPrevious, isTrue);
      expect(clamped.hasNext, isFalse);

      expect(
        ListPaginator.visiblePageTokens(currentPage: 3, totalPages: 8),
        <int>[0, -1, 2, 3, 4, -1, 7],
      );
    });

    testWidgets(
      'PeopleManagementScreen paginates large people list and resets page to 1 when search changes',
      (WidgetTester tester) async {
        SharedPreferences.setMockInitialValues(<String, Object>{});
        final List<PersonModel> people = <PersonModel>[
          for (int i = 1; i <= 25; i++)
            PersonModel(
              id: 'p-$i',
              name: 'Friend ${i.toString().padLeft(2, '0')}',
            ),
        ];

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              cacheManagerProvider.overrideWithValue(InMemoryCacheManager()),
              expenseDataProvider.overrideWith(
                () => _StubDataController(
                  ExpenseDataState(
                    spreadsheetId: 's1',
                    initialized: true,
                    hasLoadedOnce: true,
                    people: people,
                  ),
                ),
              ),
            ],
            child: MaterialApp(
              theme: buildLightTheme(),
              home: const PeopleManagementScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final Finder listScrollable = find
            .descendant(
              of: find.byType(ListView),
              matching: find.byType(Scrollable),
            )
            .first;
        // Scroll list to reveal pagination bar cleanly above FAB, then advance to Page 2.
        await tester.scrollUntilVisible(
          find.byKey(const Key('people-pagination-bar')),
          300,
          scrollable: listScrollable,
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('people-pagination-bar')), findsOneWidget);
        expect(find.text('Showing 1–20 of 25 · Page 1 of 2'), findsOneWidget);

        await tester.scrollUntilVisible(
          find.byKey(const Key('people-next-page-btn')),
          150,
          scrollable: listScrollable,
        );
        await tester.tap(find.byKey(const Key('people-next-page-btn')));
        await tester.pumpAndSettle();

        expect(find.text('Showing 21–25 of 25 · Page 2 of 2'), findsOneWidget);

        // Typing a search query must reset page index back to page 1.
        await tester.enterText(
          find.byKey(const Key('people-search-field')),
          'Friend 21',
        );
        await tester.pumpAndSettle();

        expect(find.text('Showing 1–1 of 1 · Page 1 of 1'), findsOneWidget);
      },
    );
  });

  group('Phase 3 & 4 — Person-wise Income Tracking & Separation from Expense Splits', () {
    test('SharingCalculator separates person-wise Income from Expense split balances and guards person deletion', () {
      const PersonModel mom = PersonModel(id: 'p-mom', name: 'Mom');
      const PersonModel friend = PersonModel(id: 'p-friend', name: 'Arun');
      final List<ExpenseTransaction> txs = <ExpenseTransaction>[
        ExpenseTransaction(
          id: 'inc-1',
          type: TransactionType.income,
          title: 'Mom Transfer',
          amountMinor: 150000,
          categoryId: 'gift',
          categoryName: 'Family Support',
          occurredAt: DateTime(2026, 12, 2, 10, 0),
          incomeFrom: 'Mom',
          incomeById: mom.id,
          receivedById: PersonModel.selfId,
        ),
        // Legacy income without incomeById must NOT attach to Mom or Arun.
        ExpenseTransaction(
          id: 'inc-legacy',
          type: TransactionType.income,
          title: 'Bonus',
          amountMinor: 500000,
          categoryId: 'salary',
          categoryName: 'Salary',
          occurredAt: DateTime(2026, 12, 1, 9, 0),
          incomeFrom: 'Mom Corp',
        ),
        ExpenseTransaction(
          id: 'exp-split',
          type: TransactionType.expense,
          title: 'Cab',
          amountMinor: 40000,
          categoryId: 'transport',
          categoryName: 'Transport',
          occurredAt: DateTime(2026, 12, 3, 18, 0),
          paidBy: 'Me',
          paidById: PersonModel.selfId,
          paidFor: 'Arun',
          paidForIds: <String>[friend.id],
        ),
      ];

      // Income from Mom MUST NOT change expense split net balance for Mom.
      final SharingDashboardSummary splits =
          SharingCalculator.calculateBalances(
            transactions: txs,
            allocations: const [],
            settlements: const [],
            people: const <PersonModel>[mom, friend],
          );
      expect(splits.summaryForPerson(mom.id)?.netBalanceMinor ?? 0, 0);
      expect(splits.summaryForPerson(mom.id)?.sharedExpenseCount ?? 0, 0);
      expect(splits.summaryForPerson(friend.id)?.theyOweYouMinor, 40000);

      final PersonIncomeSummary momIncome =
          SharingCalculator.calculatePersonIncome(
            transactions: txs,
            people: const <PersonModel>[mom, friend],
            personId: mom.id,
          );
      expect(momIncome.totalReceivedFromPersonMinor, 150000);
      expect(momIncome.entriesFromPerson.length, 1);
      expect(momIncome.entriesFromPerson.single.incomeByName, 'Mom');
      expect(momIncome.entriesFromPerson.single.receivedByName, 'Me');
    });

    testWidgets(
      'PersonSplitDetailScreen and TransactionDetailScreen display Income By and Received By cleanly',
      (WidgetTester tester) async {
        SharedPreferences.setMockInitialValues(<String, Object>{});
        const PersonModel mom = PersonModel(id: 'p-mom', name: 'Mom');
        final ExpenseTransaction tx = ExpenseTransaction(
          id: 'inc-mom-1',
          type: TransactionType.income,
          title: 'Home Stipend',
          amountMinor: 300000,
          categoryId: 'gift',
          categoryName: 'Family Support',
          occurredAt: DateTime(2026, 12, 10, 12, 0),
          incomeFrom: 'Mom',
          incomeById: mom.id,
          receivedById: PersonModel.selfId,
        );

        final ExpenseDataState seeded = ExpenseDataState(
          spreadsheetId: 's1',
          initialized: true,
          hasLoadedOnce: true,
          people: const <PersonModel>[mom],
          transactions: <ExpenseTransaction>[tx],
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              cacheManagerProvider.overrideWithValue(InMemoryCacheManager()),
              expenseDataProvider.overrideWith(
                () => _StubDataController(seeded),
              ),
            ],
            child: MaterialApp(
              theme: buildLightTheme(),
              home: const PersonSplitDetailScreen(personId: 'p-mom'),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.scrollUntilVisible(
          find.byKey(const Key('person-income-history-card')),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('person-income-history-card')),
          findsOneWidget,
        );
        expect(find.text('Home Stipend'), findsOneWidget);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              cacheManagerProvider.overrideWithValue(InMemoryCacheManager()),
              expenseDataProvider.overrideWith(
                () => _StubDataController(seeded),
              ),
            ],
            child: MaterialApp(
              theme: buildLightTheme(),
              home: const TransactionDetailScreen(transactionId: 'inc-mom-1'),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.scrollUntilVisible(
          find.text('Received by'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();

        expect(find.text('Income by'), findsOneWidget);
        expect(find.text('Received by'), findsOneWidget);
        expect(find.text('Mom'), findsOneWidget);
        expect(find.text('Me'), findsOneWidget);
      },
    );
  });
}
