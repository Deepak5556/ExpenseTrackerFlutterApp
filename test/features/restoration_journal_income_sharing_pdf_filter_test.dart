import 'dart:io';
import 'dart:typed_data';

import 'package:expense_journal_budget/core/storage/cache_manager.dart';
import 'package:expense_journal_budget/core/theme/app_theme.dart';
import 'package:expense_journal_budget/core/utils/journal_paginator.dart';
import 'package:expense_journal_budget/core/utils/sharing_calculator.dart';
import 'package:expense_journal_budget/features/analytics/presentation/analytics_screen.dart';
import 'package:expense_journal_budget/features/data/expense_data_provider.dart';
import 'package:expense_journal_budget/features/expenses/presentation/add_transaction_screen.dart';
import 'package:expense_journal_budget/features/reports/presentation/monthly_report_screen.dart';
import 'package:expense_journal_budget/features/settings/presentation/settings_screen.dart';
import 'package:expense_journal_budget/features/transactions/presentation/journal_screen.dart';
import 'package:expense_journal_budget/features/transactions/presentation/transaction_detail_screen.dart';
import 'package:expense_journal_budget/models/expense_allocation_model.dart';
import 'package:expense_journal_budget/models/expense_category.dart';
import 'package:expense_journal_budget/models/expense_transaction.dart';
import 'package:expense_journal_budget/models/person_model.dart';
import 'package:expense_journal_budget/models/settlement_model.dart';
import 'package:expense_journal_budget/services/single_page_pdf_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _TestDataController extends ExpenseDataController {
  _TestDataController(this._initial);

  final ExpenseDataState _initial;

  @override
  ExpenseDataState build() => _initial;

  @override
  Future<void> initialize({bool forceRefresh = false}) async {}

  @override
  Future<void> refresh({bool force = false}) async {}
}

void main() {
  setUpAll(() async {
    await initializeDateFormatting('en_IN');
  });

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  group('Phase 1 — App Restoration, Recents & Cache Separation', () {
    test('AndroidManifest and MainActivity prevent detached Recents tasks and stale OS bundle restoration', () {
      final String manifest = File('android/app/src/main/AndroidManifest.xml')
          .readAsStringSync();
      expect(manifest, contains('android:launchMode="singleTask"'));
      expect(manifest, contains('android:allowTaskReparenting="false"'));
      expect(manifest, contains('android:alwaysRetainTaskState="true"'));
      expect(manifest, contains('android:documentLaunchMode="none"'));
      expect(manifest, isNot(contains('android:taskAffinity=""')));

      final String mainActivity = File(
        'android/app/src/main/kotlin/com/app/tracker/expense_journal_budget/MainActivity.kt',
      ).readAsStringSync();
      expect(mainActivity, contains('super.onCreate(null)'));
    });

    test('CacheManager separates restorable tabs, temporary screen state, and financial snapshot', () async {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      final CacheManager cache = SharedPreferencesCacheManager(prefs);

      await cache.setSelectedCurrency('INR');
      await cache.setLastRestorableTab('/analytics');
      await cache.setLastRestorableTab('/transaction/tx-1');
      expect(cache.lastRestorableTab, '/analytics');

      await prefs.setString('temp_screen_draft', 'unsaved');
      await cache.clearTemporaryScreenState();
      expect(prefs.getString('temp_screen_draft'), isNull);
      expect(cache.lastRestorableTab, '/analytics');
      expect(cache.selectedCurrency, 'INR');
    });
  });

  group('Phase 2 & 3 — Journal Bottom Pagination & Custom Date Filter', () {
    test('JournalPaginator enforces inclusive custom calendar boundaries without timezone drift', () {
      final List<ExpenseTransaction> txs = <ExpenseTransaction>[
        ExpenseTransaction(
          id: 'tx-jan',
          type: TransactionType.expense,
          title: 'Jan Lunch',
          amountMinor: 30000,
          categoryId: 'food',
          categoryName: 'Food',
          occurredAt: DateTime(2027, 1, 2, 12, 0),
          paymentMethod: 'UPI',
          updatedAt: 'u3',
        ),
        ExpenseTransaction(
          id: 'tx-dec-end',
          type: TransactionType.expense,
          title: 'Dec 15 Dinner',
          amountMinor: 50000,
          categoryId: 'food',
          categoryName: 'Food',
          occurredAt: DateTime(2026, 12, 15, 22, 45),
          paymentMethod: 'UPI',
          updatedAt: 'u2',
        ),
        ExpenseTransaction(
          id: 'tx-dec-start',
          type: TransactionType.expense,
          title: 'Dec 1 Breakfast',
          amountMinor: 20000,
          categoryId: 'food',
          categoryName: 'Food',
          occurredAt: DateTime(2026, 12, 1, 0, 5),
          paymentMethod: 'UPI',
          updatedAt: 'u1',
        ),
        ExpenseTransaction(
          id: 'tx-nov',
          type: TransactionType.expense,
          title: 'Nov Coffee',
          amountMinor: 10000,
          categoryId: 'food',
          categoryName: 'Food',
          occurredAt: DateTime(2026, 11, 30, 23, 55),
          paymentMethod: 'UPI',
          updatedAt: 'u0',
        ),
      ];

      final DateTime customStart = DateTime(2026, 12, 1);
      final DateTime customEnd = DateTime(2026, 12, 15);
      final List<ExpenseTransaction> preFiltered = txs
          .where((ExpenseTransaction t) {
            final DateTime d = JournalPaginator.dateOnly(t.occurredAt);
            return !d.isBefore(customStart) && !d.isAfter(customEnd);
          })
          .toList(growable: false);

      final JournalPageSlice slice0 = JournalPaginator.paginate(
        filteredTransactions: preFiltered,
        selectedMonth: null,
        pageIndex: 0,
        customStartDate: customStart,
        customEndDate: customEnd,
        pageSizeDays: 10,
      );
      final JournalPageSlice slice1 = JournalPaginator.paginate(
        filteredTransactions: preFiltered,
        selectedMonth: null,
        pageIndex: 1,
        customStartDate: customStart,
        customEndDate: customEnd,
        pageSizeDays: 10,
      );
      final List<String> paginatedIds = <String>[
        ...slice0.items.map((ExpenseTransaction t) => t.id),
        ...slice1.items.map((ExpenseTransaction t) => t.id),
      ];
      expect(slice0.window.totalPages, 2);
      expect(paginatedIds, <String>['tx-dec-end', 'tx-dec-start']);
    });

    testWidgets(
      'JournalScreen places pagination bar below transaction list and hides it when empty',
      (WidgetTester tester) async {
        final DateTime now = DateTime.now();
        final List<ExpenseTransaction> txs = <ExpenseTransaction>[
          for (int i = 0; i < 6; i++)
            ExpenseTransaction(
              id: 'jtx-$i',
              type: TransactionType.expense,
              title: 'Journal Entry $i',
              amountMinor: 15000,
              categoryId: 'food',
              categoryName: 'Food',
              occurredAt: DateTime(now.year, now.month, now.day - (i % 2)),
              paymentMethod: 'UPI',
              updatedAt: 'u$i',
            ),
        ];

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              cacheManagerProvider.overrideWithValue(InMemoryCacheManager()),
              expenseDataProvider.overrideWith(
                () => _TestDataController(
                  ExpenseDataState(
                    spreadsheetId: 'sheet-j',
                    initialized: true,
                    hasLoadedOnce: true,
                    transactions: txs,
                    categories: defaultExpenseCategories,
                  ),
                ),
              ),
            ],
            child: MaterialApp(
              theme: buildLightTheme(),
              home: const JournalScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('journal-start-date-btn')), findsOneWidget);
        expect(find.byKey(const Key('journal-end-date-btn')), findsOneWidget);
        expect(
          find.byKey(const Key('journal-quick-date-menu')),
          findsOneWidget,
        );

        final double firstItemY = tester
            .getTopLeft(find.text('Journal Entry 0'))
            .dy;
        final Finder paginationFinder = find.byKey(
          const Key('journal-pagination-bar'),
        );
        await tester.scrollUntilVisible(
          paginationFinder,
          250,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        expect(paginationFinder, findsOneWidget);
        expect(firstItemY, greaterThanOrEqualTo(0));

        await tester.scrollUntilVisible(
          find.byKey(const ValueKey<String>('journal-search')),
          -300,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const ValueKey<String>('journal-search')),
          'zzz-not-found',
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('journal-pagination-bar')), findsNothing);
      },
    );
  });

  group('Phase 4 — Income By / Income For & Linked Settlement Sync', () {
    test('ExpenseTransaction 22-col serialization preserves incomeRelationshipType and relatedSettlementId with legacy compatibility', () {
      final ExpenseTransaction tx = ExpenseTransaction(
        id: 'inc-set-1',
        type: TransactionType.income,
        title: 'Adithyan settled Oct dinner',
        amountMinor: 50000,
        categoryId: 'other-income',
        categoryName: 'Other income',
        occurredAt: DateTime(2026, 12, 12, 18, 0),
        paymentMethod: 'UPI',
        updatedAt: 'u1',
        incomeFrom: 'Adithyan',
        incomeById: 'p-adi',
        receivedById: 'me',
        incomeRelationshipType: IncomeRelationshipType.settlementRepayment,
        relatedSettlementId: 'set-inc-inc-set-1',
      );

      final List<Object?> row = tx.toFullSheetRow();
      expect(row.length, 22);
      expect(row[20], 'settlementRepayment');
      expect(row[21], 'set-inc-inc-set-1');

      final ExpenseTransaction decoded = ExpenseTransaction.fromSheetRow(row);
      expect(
        decoded.incomeRelationshipType,
        IncomeRelationshipType.settlementRepayment,
      );
      expect(decoded.relatedSettlementId, 'set-inc-inc-set-1');

      final ExpenseTransaction legacy20 = ExpenseTransaction.fromSheetRow(
        row.sublist(0, 20),
      );
      expect(legacy20.incomeRelationshipType, IncomeRelationshipType.ordinary);
      expect(legacy20.relatedSettlementId, '');
    });

    test('Ordinary income leaves split balances unchanged while settlementRepayment income tracks linked settlement separately', () {
      const List<PersonModel> people = <PersonModel>[
        PersonModel(id: 'p-adi', name: 'Adithyan', createdAt: 'c1'),
      ];
      final List<ExpenseTransaction> txs = <ExpenseTransaction>[
        ExpenseTransaction(
          id: 'exp-1',
          type: TransactionType.expense,
          title: 'Lunch Paid For Adithyan',
          amountMinor: 50000,
          categoryId: 'food',
          categoryName: 'Food',
          occurredAt: DateTime(2026, 12, 10),
          paymentMethod: 'UPI',
          updatedAt: 'u1',
          paidById: 'me',
          paidBy: 'Me',
          paidForIds: const <String>['p-adi'],
          paidFor: 'Adithyan',
        ),
        ExpenseTransaction(
          id: 'inc-ord',
          type: TransactionType.income,
          title: 'Birthday Gift from Adithyan',
          amountMinor: 30000,
          categoryId: 'other-income',
          categoryName: 'Other income',
          occurredAt: DateTime(2026, 12, 11),
          paymentMethod: 'Cash',
          updatedAt: 'u2',
          incomeById: 'p-adi',
          incomeFrom: 'Adithyan',
          receivedById: 'me',
          incomeRelationshipType: IncomeRelationshipType.ordinary,
        ),
        ExpenseTransaction(
          id: 'inc-rep',
          type: TransactionType.income,
          title: 'Lunch payback',
          amountMinor: 20000,
          categoryId: 'other-income',
          categoryName: 'Other income',
          occurredAt: DateTime(2026, 12, 12),
          paymentMethod: 'UPI',
          updatedAt: 'u3',
          incomeById: 'p-adi',
          incomeFrom: 'Adithyan',
          receivedById: 'me',
          incomeRelationshipType: IncomeRelationshipType.settlementRepayment,
          relatedSettlementId: 'set-1',
        ),
      ];

      const List<ExpenseAllocationModel> allocs = <ExpenseAllocationModel>[
        ExpenseAllocationModel(
          allocationId: 'a1',
          transactionId: 'exp-1',
          personId: 'p-adi',
          shareMinor: 50000,
          createdAt: 'u1',
        ),
      ];

      final List<SettlementModel> settlements = <SettlementModel>[
        SettlementModel(
          settlementId: 'set-1',
          personId: 'p-adi',
          amountMinor: 20000,
          direction: SettlementDirection.personPaidYou,
          settlementDate: DateTime(2026, 12, 12),
          note: 'Lunch payback',
          createdAt: 'u3',
          relatedTransactionId: 'inc-rep',
        ),
      ];

      final SharingDashboardSummary balances =
          SharingCalculator.calculateBalances(
            people: people,
            transactions: txs,
            allocations: allocs,
            settlements: settlements,
          );
      expect(balances.summaryForPerson('p-adi')!.netBalanceMinor, 30000);

      final PersonIncomeSummary incomeSummary =
          SharingCalculator.calculatePersonIncome(
            personId: 'p-adi',
            people: people,
            transactions: txs,
          );
      expect(incomeSummary.totalReceivedFromPersonMinor, 50000);
      expect(incomeSummary.linkedSettlementMinor, 20000);
      expect(incomeSummary.hasAnyActivity, isTrue);
    });

    testWidgets(
      'AddTransactionScreen Income mode uses INCOME FOR; TransactionDetailScreen warns on linked settlement delete',
      (WidgetTester tester) async {
        const List<PersonModel> people = <PersonModel>[
          PersonModel(id: 'p-adi', name: 'Adithyan', createdAt: 'c1'),
        ];
        final ExpenseTransaction linkedIncome = ExpenseTransaction(
          id: 'inc-linked-1',
          type: TransactionType.income,
          title: 'Settled Bill',
          amountMinor: 40000,
          categoryId: 'salary',
          categoryName: 'Salary',
          occurredAt: DateTime(2026, 12, 12),
          paymentMethod: 'UPI',
          updatedAt: 'u1',
          incomeById: 'p-adi',
          incomeFrom: 'Adithyan',
          receivedById: 'me',
          incomeRelationshipType: IncomeRelationshipType.settlementRepayment,
          relatedSettlementId: 'set-inc-inc-linked-1',
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              cacheManagerProvider.overrideWithValue(InMemoryCacheManager()),
              expenseDataProvider.overrideWith(
                () => _TestDataController(
                  ExpenseDataState(
                    spreadsheetId: 'sheet-inc',
                    initialized: true,
                    hasLoadedOnce: true,
                    people: people,
                    transactions: <ExpenseTransaction>[linkedIncome],
                    categories: defaultExpenseCategories,
                  ),
                ),
              ),
            ],
            child: MaterialApp(
              theme: buildLightTheme(),
              home: const AddTransactionScreen(initialType: 'income'),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.scrollUntilVisible(
          find.text('INCOME BY'),
          250,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        expect(find.text('INCOME BY'), findsOneWidget);
        await tester.scrollUntilVisible(
          find.text('INCOME FOR'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        expect(find.text('INCOME FOR'), findsOneWidget);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              cacheManagerProvider.overrideWithValue(InMemoryCacheManager()),
              expenseDataProvider.overrideWith(
                () => _TestDataController(
                  ExpenseDataState(
                    spreadsheetId: 'sheet-inc',
                    initialized: true,
                    hasLoadedOnce: true,
                    people: people,
                    transactions: <ExpenseTransaction>[linkedIncome],
                    categories: defaultExpenseCategories,
                  ),
                ),
              ),
            ],
            child: MaterialApp(
              theme: buildLightTheme(),
              home: const TransactionDetailScreen(
                transactionId: 'inc-linked-1',
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.scrollUntilVisible(
          find.text('Income for'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();

        expect(find.text('Income for'), findsOneWidget);
        expect(
          find.text('Linked Settlement Repayment (updates split balance)'),
          findsOneWidget,
        );

        await tester.tap(find.byIcon(Icons.delete_outline_rounded).first);
        await tester.pumpAndSettle();
        expect(
          find.textContaining('linked to a recorded settlement payment'),
          findsOneWidget,
        );
      },
    );
  });

  group(
    'Phase 5 — Single-Page PDF Summary, 11 Export Periods & Module Cleanup',
    () {
      int readPdfPageCount(Uint8List bytes) {
        final String ascii = String.fromCharCodes(bytes);
        final RegExpMatch? match = RegExp(
          r'/Type\s*/Pages\b[^>]*?/Count\s+(\d+)',
        ).firstMatch(ascii);
        return int.tryParse(match?.group(1) ?? '') ?? 0;
      }

      test('SinglePagePdfService supports all 11 periods, computes all 10 metrics, groups categories, guarantees 1 A4 page, and exports CSV for large sets', () async {
        final DateTime now = DateTime(2026, 12, 26);
        final List<ExpenseCategory> categories = <ExpenseCategory>[
          const ExpenseCategory(id: 'c1', name: 'Food', type: 'expense'),
          const ExpenseCategory(id: 'c2', name: 'Rent', type: 'expense'),
          const ExpenseCategory(id: 'c3', name: 'Travel', type: 'expense'),
          const ExpenseCategory(id: 'c4', name: 'Utilities', type: 'expense'),
          const ExpenseCategory(id: 'c5', name: 'Health', type: 'expense'),
          const ExpenseCategory(id: 'c6', name: 'Shopping', type: 'expense'),
          const ExpenseCategory(id: 'c7', name: 'Education', type: 'expense'),
          const ExpenseCategory(id: 'salary', name: 'Salary', type: 'income'),
        ];

        final ExpenseDataState seeded = ExpenseDataState(
          spreadsheetId: 'sheet-pdf',
          initialized: true,
          hasLoadedOnce: true,
          settings: const <String, String>{'profile_name': 'Deepak'},
          categories: categories,
          transactions: <ExpenseTransaction>[
            // Today (26 Dec)
            ExpenseTransaction(
              id: 'tx-today',
              type: TransactionType.expense,
              title: 'Coffee',
              amountMinor: 10000,
              categoryId: 'c1',
              categoryName: 'Food',
              occurredAt: DateTime(2026, 12, 26, 10, 0),
            ),
            // Yesterday (25 Dec)
            ExpenseTransaction(
              id: 'tx-yest',
              type: TransactionType.expense,
              title: 'Rent',
              amountMinor: 1000000,
              categoryId: 'c2',
              categoryName: 'Rent',
              occurredAt: DateTime(2026, 12, 25, 9, 0),
            ),
            // Last Week (16 Dec)
            ExpenseTransaction(
              id: 'tx-lw',
              type: TransactionType.income,
              title: 'Salary',
              amountMinor: 5000000,
              categoryId: 'salary',
              categoryName: 'Salary',
              occurredAt: DateTime(2026, 12, 16, 10, 0),
            ),
            // 5 more categories in Dec 2026 so >6 categories rolls into "Other Categories"
            ExpenseTransaction(
              id: 'tx-c3',
              type: TransactionType.expense,
              title: 'Flight',
              amountMinor: 300000,
              categoryId: 'c3',
              categoryName: 'Travel',
              occurredAt: DateTime(2026, 12, 14),
            ),
            ExpenseTransaction(
              id: 'tx-c4',
              type: TransactionType.expense,
              title: 'Power',
              amountMinor: 150000,
              categoryId: 'c4',
              categoryName: 'Utilities',
              occurredAt: DateTime(2026, 12, 13),
            ),
            ExpenseTransaction(
              id: 'tx-c5',
              type: TransactionType.expense,
              title: 'Clinic',
              amountMinor: 120000,
              categoryId: 'c5',
              categoryName: 'Health',
              occurredAt: DateTime(2026, 12, 12),
            ),
            ExpenseTransaction(
              id: 'tx-c6',
              type: TransactionType.expense,
              title: 'Shirts',
              amountMinor: 80000,
              categoryId: 'c6',
              categoryName: 'Shopping',
              occurredAt: DateTime(2026, 12, 11),
            ),
            ExpenseTransaction(
              id: 'tx-c7',
              type: TransactionType.expense,
              title: 'Course',
              amountMinor: 40000,
              categoryId: 'c7',
              categoryName: 'Education',
              occurredAt: DateTime(2026, 12, 10),
            ),
            // Last Month (Nov 2026)
            ExpenseTransaction(
              id: 'tx-nov',
              type: TransactionType.expense,
              title: 'Nov Dinner',
              amountMinor: 50000,
              categoryId: 'c1',
              categoryName: 'Food',
              occurredAt: DateTime(2026, 11, 20),
            ),
            // Last Year (Aug 2025)
            ExpenseTransaction(
              id: 'tx-2025',
              type: TransactionType.expense,
              title: '2025 Trip',
              amountMinor: 250000,
              categoryId: 'c3',
              categoryName: 'Travel',
              occurredAt: DateTime(2025, 8, 5),
            ),
          ],
        );

        final SinglePagePdfService service = SinglePagePdfService();

        // Verify all 11 reporting period options & canonical filenames
        for (final PdfSummaryPeriod p in PdfSummaryPeriod.values) {
          final SinglePagePdfData prepared = SinglePagePdfService.prepare(
            data: seeded,
            period: p,
            selectedYear: 2026,
            selectedMonth: 12,
            customStartDate: DateTime(2026, 12, 12),
            customEndDate: DateTime(2026, 12, 26),
            now: now,
          );
          expect(prepared.profileName, 'Deepak');
          expect(
            SinglePagePdfService.canonicalFileName(prepared),
            endsWith('.pdf'),
          );
        }

        final SinglePagePdfData decSummary = SinglePagePdfService.prepare(
          data: seeded,
          period: PdfSummaryPeriod.thisMonth,
          now: now,
        );
        expect(decSummary.totalIncomeMinor, 5000000);
        expect(decSummary.totalExpensesMinor, 1700000);
        expect(decSummary.totalSavingsMinor, 3300000);
        expect(decSummary.totalTransactions, 8);
        expect(decSummary.incomeCount, 1);
        expect(decSummary.expenseCount, 7);
        expect(decSummary.averageTransactionMinor, 6700000 ~/ 8);
        expect(decSummary.averageDailyExpenseMinor, (1700000 / 31).round());
        expect(decSummary.highestExpense?.id, 'tx-yest');
        expect(decSummary.lowestExpense?.id, 'tx-today');
        expect(decSummary.categories.length, 6);
        expect(decSummary.categories.last.categoryName, 'Other Categories');
        expect(decSummary.categories.last.isOtherGroup, isTrue);
        expect(decSummary.isPartialTransactionList, isFalse);
        expect(
          SinglePagePdfService.canonicalFileName(decSummary),
          'Kanakupillai_Summary_December_2026.pdf',
        );

        final Uint8List decBytes = await service.buildSinglePageSummaryPdf(
          decSummary,
        );
        expect(readPdfPageCount(decBytes), 1);

        expect(
          SinglePagePdfService.canonicalFileName(
            SinglePagePdfService.prepare(
              data: seeded,
              period: PdfSummaryPeriod.thisYear,
              now: now,
            ),
          ),
          'Kanakupillai_Summary_2026.pdf',
        );
        expect(
          SinglePagePdfService.canonicalFileName(
            SinglePagePdfService.prepare(
              data: seeded,
              period: PdfSummaryPeriod.customRange,
              customStartDate: DateTime(2026, 12, 1),
              customEndDate: DateTime(2026, 12, 20),
              now: now,
            ),
          ),
          'Kanakupillai_Summary_Custom_Date.pdf',
        );

        // Large dataset: 50 transactions still generates strictly 1 A4 page,
        // discloses omitted rows honestly, and exports all 50 rows in CSV.
        final ExpenseDataState largeData = seeded.copyWith(
          transactions: <ExpenseTransaction>[
            for (int i = 0; i < 50; i++)
              ExpenseTransaction(
                id: 'large-$i',
                type: TransactionType.expense,
                title: 'Large Tx $i',
                amountMinor: 10000 + i * 100,
                categoryId: 'c1',
                categoryName: 'Food',
                occurredAt: DateTime(2026, 12, 26).subtract(Duration(hours: i)),
              ),
          ],
        );
        final SinglePagePdfData largeSummary = SinglePagePdfService.prepare(
          data: largeData,
          period: PdfSummaryPeriod.allTime,
          now: now,
        );
        expect(largeSummary.totalTransactions, 50);
        expect(largeSummary.isPartialTransactionList, isTrue);
        expect(
          largeSummary.displayedTransactionCount +
              largeSummary.omittedTransactionCount,
          50,
        );
        final Uint8List largeBytes = await service.buildSinglePageSummaryPdf(
          largeSummary,
        );
        expect(readPdfPageCount(largeBytes), 1);

        final String csv = service.buildTransactionsCsv(largeSummary);
        expect(csv, contains('Large Tx 0'));
        expect(csv, contains('Large Tx 49'));
      });

      testWidgets(
        'MonthlyReportScreen shows 11 periods & Export PDF preview; Analytics and Settings remove Financial Reports Hub',
        (WidgetTester tester) async {
          final ExpenseDataState seeded = ExpenseDataState(
            spreadsheetId: 'sheet-ui',
            initialized: true,
            hasLoadedOnce: true,
            settings: const <String, String>{'profile_name': 'Deepak'},
            categories: defaultExpenseCategories,
            transactions: <ExpenseTransaction>[
              ExpenseTransaction(
                id: 'm-1',
                type: TransactionType.expense,
                title: 'Dec Rent',
                amountMinor: 1000000,
                categoryId: 'home',
                categoryName: 'Home',
                occurredAt: DateTime(2026, 12, 5),
                paymentMethod: 'UPI',
                updatedAt: 'u1',
              ),
              ExpenseTransaction(
                id: 'm-2',
                type: TransactionType.income,
                title: 'Dec Pay',
                amountMinor: 3000000,
                categoryId: 'salary',
                categoryName: 'Salary',
                occurredAt: DateTime(2026, 12, 2),
                paymentMethod: 'Bank',
                updatedAt: 'u2',
              ),
            ],
          );

          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                cacheManagerProvider.overrideWithValue(InMemoryCacheManager()),
                expenseDataProvider.overrideWith(
                  () => _TestDataController(seeded),
                ),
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

          expect(find.text('Export Financial Summary PDF'), findsOneWidget);
          expect(
            find.byKey(const Key('report-period-selector')),
            findsOneWidget,
          );
          expect(find.byKey(const Key('report-type-selector')), findsNothing);
          expect(
            find.byKey(const Key('report-preview-summary-card')),
            findsOneWidget,
          );
          expect(find.textContaining('2 transactions'), findsOneWidget);
          expect(
            find.textContaining('Kanakupillai_Summary_December_2026.pdf'),
            findsOneWidget,
          );

          await tester.tap(find.byKey(const Key('report-period-selector')));
          await tester.pumpAndSettle();
          await tester.tap(find.text('All Time').last);
          await tester.pumpAndSettle();
          expect(find.byKey(const Key('report-month-selector')), findsNothing);
          expect(
            find.textContaining('Kanakupillai_Summary_All_Time.pdf'),
            findsOneWidget,
          );

          // Verify Financial Reports Hub links are removed from AnalyticsScreen & SettingsScreen
          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                cacheManagerProvider.overrideWithValue(InMemoryCacheManager()),
                expenseDataProvider.overrideWith(
                  () => _TestDataController(seeded),
                ),
              ],
              child: MaterialApp(
                theme: buildLightTheme(),
                home: const AnalyticsScreen(),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(
            find.byKey(const Key('analytics-open-reports-hub-card')),
            findsNothing,
          );
          expect(find.text('Financial Reports & Analytics Hub'), findsNothing);

          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                cacheManagerProvider.overrideWithValue(InMemoryCacheManager()),
                expenseDataProvider.overrideWith(
                  () => _TestDataController(seeded),
                ),
              ],
              child: MaterialApp(
                theme: buildLightTheme(),
                home: const SettingsScreen(),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(
            find.byKey(const Key('settings-financial-reports-hub-tile')),
            findsNothing,
          );
        },
      );
    },
  );
}
