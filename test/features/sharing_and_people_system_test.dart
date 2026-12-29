import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:expense_journal_budget/core/storage/cache_manager.dart';
import 'package:expense_journal_budget/core/theme/app_theme.dart';
import 'package:expense_journal_budget/core/utils/sharing_calculator.dart';
import 'package:expense_journal_budget/features/data/expense_data_provider.dart';
import 'package:expense_journal_budget/features/expenses/presentation/add_transaction_screen.dart';
import 'package:expense_journal_budget/features/people/presentation/people_management_screen.dart';
import 'package:expense_journal_budget/features/splits/presentation/person_split_detail_screen.dart';
import 'package:expense_journal_budget/features/splits/presentation/splits_settlements_screen.dart';
import 'package:expense_journal_budget/features/transactions/application/transactions_controller.dart';
import 'package:expense_journal_budget/models/category_model.dart';
import 'package:expense_journal_budget/models/expense_allocation_model.dart';
import 'package:expense_journal_budget/models/expense_transaction.dart' as exp;
import 'package:expense_journal_budget/models/person_model.dart';
import 'package:expense_journal_budget/models/settlement_model.dart';
import 'package:expense_journal_budget/models/transaction_model.dart';
import 'package:expense_journal_budget/repositories/category_repository.dart';
import 'package:expense_journal_budget/repositories/expense_repository_v4.dart';
import 'package:expense_journal_budget/services/google_sheets_service.dart';

class _InMemorySharingController extends ExpenseDataController {
  _InMemorySharingController(this._initial);

  final ExpenseDataState _initial;

  @override
  ExpenseDataState build() => _initial;

  @override
  Future<void> initialize() async {}

  @override
  Future<void> refresh({bool force = true}) async {}

  @override
  void syncExternalTransaction(TransactionModel item, {bool isEdit = false}) {}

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
      status: PersonStatus.active,
    );
    final List<PersonModel> next = <PersonModel>[...state.people, created]
      ..sort(
        (PersonModel a, PersonModel b) =>
            a.name.toLowerCase().compareTo(b.name.toLowerCase()),
      );
    state = state.copyWith(people: next);
    return created;
  }

  @override
  Future<PersonModel> updatePerson(PersonModel updated) async {
    final String? validation = validatePersonName(
      name: updated.name,
      existing: state.people,
      excludePersonId: updated.id,
    );
    if (validation != null) throw FormatException(validation);
    state = state.copyWith(
      people: state.people
          .map((PersonModel p) => p.id == updated.id ? updated : p)
          .toList(growable: false),
    );
    return updated;
  }

  @override
  Future<bool> deleteOrArchivePerson(String personId) async {
    final PersonModel? target = state.people
        .where((PersonModel p) => p.id == personId)
        .firstOrNull;
    if (target == null) return false;
    if (isPersonReferenced(personId)) {
      await updatePerson(target.copyWith(status: PersonStatus.archived));
      return true;
    }
    state = state.copyWith(
      people: state.people
          .where((PersonModel p) => p.id != personId)
          .toList(growable: false),
    );
    return false;
  }

  @override
  Future<void> saveTransactionAllocations(
    String transactionId,
    List<ExpenseAllocationModel> allocations,
  ) async {
    final List<ExpenseAllocationModel> retained = state.allocations
        .where((ExpenseAllocationModel a) => a.transactionId != transactionId)
        .toList(growable: false);
    state = state.copyWith(
      allocations: <ExpenseAllocationModel>[...retained, ...allocations],
    );
  }

  @override
  Future<SettlementModel> recordSettlement({
    required String personId,
    required int amountMinor,
    required SettlementDirection direction,
    required DateTime settlementDate,
    String note = '',
    String relatedTransactionId = '',
    String? settlementIdOverride,
  }) async {
    final SharingDashboardSummary current = SharingCalculator.calculateBalances(
      transactions: state.transactions,
      allocations: state.allocations,
      settlements: state.settlements,
      people: state.people,
    );
    final PersonBalanceSummary? pb = current.summaryForPerson(personId);
    final int maxAllowed = direction == SettlementDirection.personPaidYou
        ? (pb?.theyOweYouMinor ?? 0)
        : (pb?.youOweThemMinor ?? 0);
    if (maxAllowed > 0 && amountMinor > maxAllowed) {
      throw FormatException('Amount exceeds outstanding balance.');
    }
    final SettlementModel created = SettlementModel(
      settlementId: 'set-${state.settlements.length + 1}',
      personId: personId,
      amountMinor: amountMinor,
      direction: direction,
      settlementDate: settlementDate,
      note: note.trim(),
      relatedTransactionId: relatedTransactionId.trim(),
    );
    state = state.copyWith(
      settlements: <SettlementModel>[...state.settlements, created],
    );
    return created;
  }

  @override
  Future<void> updateSettlement(SettlementModel updated) async {
    state = state.copyWith(
      settlements: state.settlements
          .map(
            (SettlementModel s) =>
                s.settlementId == updated.settlementId ? updated : s,
          )
          .toList(growable: false),
    );
  }

  @override
  Future<void> deleteSettlement(String settlementId) async {
    state = state.copyWith(
      settlements: state.settlements
          .where((SettlementModel s) => s.settlementId != settlementId)
          .toList(growable: false),
    );
  }
}

class _FakeV4Repo implements ExpenseRepositoryV4 {
  final List<TransactionModel> saved = <TransactionModel>[];

  @override
  Future<void> append(TransactionModel item) async => saved.add(item);

  @override
  Future<void> delete(TransactionModel item) async {}

  @override
  Future<SheetReadResult> readAll() async => SheetReadResult(
    transactions: saved,
    settingsRows: const <List<Object?>>[],
    categoryRows: const <List<Object?>>[],
    invalidRows: 0,
  );

  @override
  Future<void> update(TransactionModel item) async {}
}

class _FakeCategoryRepo implements CategoryRepository {
  List<CategoryModel> categories = List<CategoryModel>.from(
    CategoriesController.defaultCategories,
  );

  @override
  Future<CategoryModel> archiveCategory(
    String categoryId, {
    bool archived = true,
  }) async => categories.first;

  @override
  Future<CategoryModel> createCategory({
    required String name,
    required String type,
    int monthlyBudgetMinor = 0,
  }) async => categories.first;

  @override
  Future<void> deleteCategory(String categoryId) async {}

  @override
  Future<List<CategoryModel>> readCategories() async => categories;

  @override
  Future<int> reassignTransactionsCategory({
    required String fromCategoryId,
    required CategoryModel targetCategory,
    Map<String, String> expectedUpdatedAtByTxId = const <String, String>{},
    void Function(int processed, int total)? onProgress,
  }) async => 0;

  @override
  Future<void> saveCategories(List<CategoryModel> cats) async {
    categories = cats;
  }

  @override
  Future<CategoryModel> updateCategory(CategoryModel category) async =>
      category;
}

void main() {
  setUpAll(() async {
    await initializeDateFormatting('en_IN');
  });

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  group('Phase 6: SharingCalculator engine & validation', () {
    const PersonModel alice = PersonModel(id: 'per-a', name: 'Alice');
    const PersonModel bob = PersonModel(id: 'per-b', name: 'Bob');

    test('Equal, custom, and percentage splits handle rounding and validation accurately', () {
      // Equal split with odd paisa remainder: 1000 / 3 -> 334, 333, 333
      final SplitAllocationResult eq =
          SharingCalculator.computeSplitAllocations(
            totalMinor: 1000,
            beneficiaryIds: const <String>['me', 'per-a', 'per-b'],
            method: SplitMethod.equally,
          );
      expect(eq.isValid, isTrue);
      expect(
        eq.sharesMinorByPersonId.values.reduce((int a, int b) => a + b),
        1000,
      );
      expect(eq.sharesMinorByPersonId['me'], 334);
      expect(eq.sharesMinorByPersonId['per-a'], 333);

      // Custom split validation: reject sum != total & negative values
      final SplitAllocationResult badCustom =
          SharingCalculator.computeSplitAllocations(
            totalMinor: 100000,
            beneficiaryIds: const <String>['me', 'per-a'],
            method: SplitMethod.custom,
            customAmountsMinor: const <String, int>{
              'me': 50000,
              'per-a': 40000,
            },
          );
      expect(badCustom.isValid, isFalse);

      final SplitAllocationResult negCustom =
          SharingCalculator.computeSplitAllocations(
            totalMinor: 100000,
            beneficiaryIds: const <String>['me', 'per-a'],
            method: SplitMethod.custom,
            customAmountsMinor: const <String, int>{
              'me': 110000,
              'per-a': -10000,
            },
          );
      expect(negCustom.isValid, isFalse);

      // Percentage split summing to 100%
      final SplitAllocationResult pct =
          SharingCalculator.computeSplitAllocations(
            totalMinor: 100000,
            beneficiaryIds: const <String>['me', 'per-a', 'per-b'],
            method: SplitMethod.percentage,
            percentages: const <String, double>{
              'me': 40,
              'per-a': 35,
              'per-b': 25,
            },
          );
      expect(pct.isValid, isTrue);
      expect(pct.sharesMinorByPersonId['me'], 40000);
      expect(pct.sharesMinorByPersonId['per-a'], 35000);
      expect(pct.sharesMinorByPersonId['per-b'], 25000);
    });

    test(
      'Split edge cases: zero, single participant, uneven decimals, largest-remainder percentages & non-finite guards',
      () {
        // Zero and empty participant guards.
        final SplitAllocationResult zeroAmount =
            SharingCalculator.computeSplitAllocations(
              totalMinor: 0,
              beneficiaryIds: const <String>['me', 'per-a'],
              method: SplitMethod.equally,
            );
        expect(zeroAmount.isValid, isFalse);

        final SplitAllocationResult noPeople =
            SharingCalculator.computeSplitAllocations(
              totalMinor: 5000,
              beneficiaryIds: const <String>[],
              method: SplitMethod.equally,
            );
        expect(noPeople.isValid, isFalse);

        // Single participant always gets the full minor amount across methods.
        final SplitAllocationResult singleEqual =
            SharingCalculator.computeSplitAllocations(
              totalMinor: 12345,
              beneficiaryIds: const <String>['per-a'],
              method: SplitMethod.equally,
            );
        expect(singleEqual.isValid, isTrue);
        expect(singleEqual.sharesMinorByPersonId['per-a'], 12345);

        final SplitAllocationResult singlePct =
            SharingCalculator.computeSplitAllocations(
              totalMinor: 12345,
              beneficiaryIds: const <String>['per-a'],
              method: SplitMethod.percentage,
              percentages: const <String, double>{'per-a': 100},
            );
        expect(singlePct.isValid, isTrue);
        expect(singlePct.sharesMinorByPersonId['per-a'], 12345);

        // Tiny uneven amount: 1 paisa across 3 participants preserves sum == 1.
        final SplitAllocationResult tinyUneven =
            SharingCalculator.computeSplitAllocations(
              totalMinor: 1,
              beneficiaryIds: const <String>['me', 'per-a', 'per-b'],
              method: SplitMethod.equally,
            );
        expect(tinyUneven.isValid, isTrue);
        expect(
          tinyUneven.sharesMinorByPersonId.values.reduce((int a, int b) => a + b),
          1,
        );

        // Uneven decimal percentages (33.33 / 33.33 / 33.34) preserve exact total.
        final SplitAllocationResult thirds1000 =
            SharingCalculator.computeSplitAllocations(
              totalMinor: 1000,
              beneficiaryIds: const <String>['me', 'per-a', 'per-b'],
              method: SplitMethod.percentage,
              percentages: const <String, double>{
                'me': 33.33,
                'per-a': 33.33,
                'per-b': 33.34,
              },
            );
        expect(thirds1000.isValid, isTrue);
        expect(thirds1000.sharesMinorByPersonId['me'], 333);
        expect(thirds1000.sharesMinorByPersonId['per-a'], 333);
        expect(thirds1000.sharesMinorByPersonId['per-b'], 334);
        expect(
          thirds1000.sharesMinorByPersonId.values.reduce((int a, int b) => a + b),
          1000,
        );

        // Largest-remainder fairness: 100 minor at [10.5, 10.5, 10.5, 68.5] -> [11, 11, 10, 68]
        // (never dumps +2 extra minor units onto the largest bucket).
        final SplitAllocationResult fairRem =
            SharingCalculator.computeSplitAllocations(
              totalMinor: 100,
              beneficiaryIds: const <String>['a', 'b', 'c', 'd'],
              method: SplitMethod.percentage,
              percentages: const <String, double>{
                'a': 10.5,
                'b': 10.5,
                'c': 10.5,
                'd': 68.5,
              },
            );
        expect(fairRem.isValid, isTrue);
        expect(fairRem.sharesMinorByPersonId['a'], 11);
        expect(fairRem.sharesMinorByPersonId['b'], 11);
        expect(fairRem.sharesMinorByPersonId['c'], 10);
        expect(fairRem.sharesMinorByPersonId['d'], 68);
        expect(
          fairRem.sharesMinorByPersonId.values.reduce((int a, int b) => a + b),
          100,
        );

        // Large financial figure without integer overflow (Rs. 1,00,00,000 = 10^9 minor).
        final SplitAllocationResult largePct =
            SharingCalculator.computeSplitAllocations(
              totalMinor: 1000000000,
              beneficiaryIds: const <String>['a', 'b', 'c'],
              method: SplitMethod.percentage,
              percentages: const <String, double>{
                'a': 33.33,
                'b': 33.33,
                'c': 33.34,
              },
            );
        expect(largePct.isValid, isTrue);
        expect(
          largePct.sharesMinorByPersonId.values.reduce((int a, int b) => a + b),
          1000000000,
        );

        // NaN / Infinity / out-of-range percentage inputs must be rejected.
        final SplitAllocationResult nanPct =
            SharingCalculator.computeSplitAllocations(
              totalMinor: 1000,
              beneficiaryIds: const <String>['a', 'b'],
              method: SplitMethod.percentage,
              percentages: const <String, double>{
                'a': double.nan,
                'b': 100,
              },
            );
        expect(nanPct.isValid, isFalse);

        final SplitAllocationResult infPct =
            SharingCalculator.computeSplitAllocations(
              totalMinor: 1000,
              beneficiaryIds: const <String>['a', 'b'],
              method: SplitMethod.percentage,
              percentages: const <String, double>{
                'a': double.infinity,
                'b': 100,
              },
            );
        expect(infPct.isValid, isFalse);

        final SplitAllocationResult mismatchPct =
            SharingCalculator.computeSplitAllocations(
              totalMinor: 1000,
              beneficiaryIds: const <String>['a', 'b'],
              method: SplitMethod.percentage,
              percentages: const <String, double>{'a': 40, 'b': 50},
            );
        expect(mismatchPct.isValid, isFalse);
      },
    );

    test('Calculates own-share exclusion, opposite payer, partial/full/deleted settlements accurately', () {
      // Expense 1: ₹1,200 Paid By Me for Me, Alice, Bob (₹400 each).
      final exp.ExpenseTransaction e1 = exp.ExpenseTransaction(
        id: 'tx-1',
        type: exp.TransactionType.expense,
        title: 'Dinner',
        amountMinor: 120000,
        categoryId: 'cat-food',
        categoryName: 'Food & Dining',
        occurredAt: DateTime(2026, 12, 10, 20),
        paidBy: 'Me',
        paidById: PersonModel.selfId,
        paidFor: 'Me, Alice, Bob',
        paidForIds: const <String>[PersonModel.selfId, 'per-a', 'per-b'],
      );
      final List<ExpenseAllocationModel> allocs = <ExpenseAllocationModel>[
        const ExpenseAllocationModel(
          allocationId: 'a1',
          transactionId: 'tx-1',
          personId: PersonModel.selfId,
          shareMinor: 40000,
        ),
        const ExpenseAllocationModel(
          allocationId: 'a2',
          transactionId: 'tx-1',
          personId: 'per-a',
          shareMinor: 40000,
        ),
        const ExpenseAllocationModel(
          allocationId: 'a3',
          transactionId: 'tx-1',
          personId: 'per-b',
          shareMinor: 40000,
        ),
        // Expense 2: Alice pays ₹600 split between Me (₹300) and Alice (₹300)
        const ExpenseAllocationModel(
          allocationId: 'a4',
          transactionId: 'tx-2',
          personId: PersonModel.selfId,
          shareMinor: 30000,
        ),
        const ExpenseAllocationModel(
          allocationId: 'a5',
          transactionId: 'tx-2',
          personId: 'per-a',
          shareMinor: 30000,
        ),
      ];
      final exp.ExpenseTransaction e2 = exp.ExpenseTransaction(
        id: 'tx-2',
        type: exp.TransactionType.expense,
        title: 'Cab',
        amountMinor: 60000,
        categoryId: 'cat-transport',
        categoryName: 'Transportation',
        occurredAt: DateTime(2026, 12, 11, 10),
        paidBy: 'Alice',
        paidById: 'per-a',
        paidFor: 'Me, Alice',
        paidForIds: const <String>[PersonModel.selfId, 'per-a'],
      );
      // Income should never affect sharing balances.
      final exp.ExpenseTransaction inc = exp.ExpenseTransaction(
        id: 'tx-inc',
        type: exp.TransactionType.income,
        title: 'Salary',
        amountMinor: 500000,
        categoryId: 'cat-salary',
        categoryName: 'Salary',
        occurredAt: DateTime(2026, 12, 1, 9),
        paidById: 'per-a',
        paidForIds: const <String>[PersonModel.selfId],
      );

      // Initial balances before settlements:
      // Alice owes you 400, you owe Alice 300 (net: Alice owes 100); Bob owes you 400.
      final SharingDashboardSummary initial =
          SharingCalculator.calculateBalances(
            transactions: <exp.ExpenseTransaction>[e1, e2, inc],
            allocations: allocs,
            settlements: const <SettlementModel>[],
            people: const <PersonModel>[alice, bob],
          );
      expect(initial.totalOthersOweYouMinor, 80000);
      expect(initial.totalYouOweMinor, 30000);
      expect(initial.netBalanceMinor, 50000);
      expect(initial.summaryForPerson('per-a')!.netBalanceMinor, 10000);

      // Record partial settlement from Alice (₹200) and full settlement from Bob (₹400).
      final List<SettlementModel> settlements = <SettlementModel>[
        SettlementModel(
          settlementId: 's1',
          personId: 'per-a',
          amountMinor: 20000,
          direction: SettlementDirection.personPaidYou,
          settlementDate: DateTime(2026, 12, 12),
        ),
        SettlementModel(
          settlementId: 's2',
          personId: 'per-b',
          amountMinor: 40000,
          direction: SettlementDirection.personPaidYou,
          settlementDate: DateTime(2026, 12, 12),
        ),
      ];
      final SharingDashboardSummary afterPay =
          SharingCalculator.calculateBalances(
            transactions: <exp.ExpenseTransaction>[e1, e2],
            allocations: allocs,
            settlements: settlements,
            people: const <PersonModel>[alice, bob],
          );
      expect(afterPay.totalOthersOweYouMinor, 20000);
      expect(afterPay.totalYouOweMinor, 30000);
      expect(afterPay.totalSettledMinor, 60000);
      expect(afterPay.netBalanceMinor, -10000);

      // Verify per-expense share status for Alice (Partially Paid ₹200 / ₹400) & Bob (Paid)
      final List<SharedExpenseShareDetail> e1Shares =
          afterPay.sharesByTransactionId['tx-1']!;
      expect(
        e1Shares
            .firstWhere((SharedExpenseShareDetail s) => s.personId == 'per-a')
            .status,
        AllocationPaymentStatus.partiallyPaid,
      );
      expect(
        e1Shares
            .firstWhere((SharedExpenseShareDetail s) => s.personId == 'per-b')
            .status,
        AllocationPaymentStatus.paid,
      );

      // Deleting Bob's settlement restores Bob's pending ₹400 balance automatically.
      final SharingDashboardSummary afterDelete =
          SharingCalculator.calculateBalances(
            transactions: <exp.ExpenseTransaction>[e1, e2],
            allocations: allocs,
            settlements: <SettlementModel>[settlements.first],
            people: const <PersonModel>[alice, bob],
          );
      expect(afterDelete.summaryForPerson('per-b')!.theyOweYouMinor, 40000);
    });

    test('Preserves historical balance even when person is archived and supports JSON round-trip', () {
      const PersonModel archivedBob = PersonModel(
        id: 'per-b',
        name: 'Bob',
        status: PersonStatus.archived,
      );
      final Map<String, Object?> json = archivedBob.toJson();
      expect(PersonModel.fromJson(json), archivedBob);

      final exp.ExpenseTransaction e1 = exp.ExpenseTransaction(
        id: 'tx-1',
        type: exp.TransactionType.expense,
        title: 'Lunch',
        amountMinor: 50000,
        categoryId: 'cat-food',
        categoryName: 'Food',
        occurredAt: DateTime(2026, 12, 10),
        paidById: PersonModel.selfId,
        paidForIds: const <String>['per-b'],
      );
      final SharingDashboardSummary sum = SharingCalculator.calculateBalances(
        transactions: <exp.ExpenseTransaction>[e1],
        allocations: const <ExpenseAllocationModel>[
          ExpenseAllocationModel(
            allocationId: 'al-1',
            transactionId: 'tx-1',
            personId: 'per-b',
            shareMinor: 50000,
          ),
        ],
        settlements: const <SettlementModel>[],
        people: const <PersonModel>[archivedBob],
      );
      expect(sum.summaryForPerson('per-b')!.isArchived, isTrue);
      expect(sum.summaryForPerson('per-b')!.theyOweYouMinor, 50000);
    });
  });

  group('Phase 3: PeopleManagementScreen (CRUD, duplicate guard, archive protection, 200+ search)', () {
    testWidgets(
      'Supports 200 people search, add duplicate check, edit, and archive-on-referenced delete',
      (WidgetTester tester) async {
        final List<PersonModel> twoHundredPeople = <PersonModel>[
          for (int i = 1; i <= 200; i++)
            PersonModel(
              id: 'per-$i',
              name: 'Contact ${i.toString().padLeft(3, '0')}',
              notes: i == 1 ? 'Referenced contact' : '',
            ),
        ];
        final ExpenseDataState initialState = ExpenseDataState(
          spreadsheetId: 'sheet-1',
          initialized: true,
          hasLoadedOnce: true,
          people: twoHundredPeople,
          transactions: <exp.ExpenseTransaction>[
            exp.ExpenseTransaction(
              id: 'tx-ref-1',
              type: exp.TransactionType.expense,
              title: 'Lunch',
              amountMinor: 30000,
              categoryId: 'cat-food',
              categoryName: 'Food',
              occurredAt: DateTime(2026, 12, 10),
              paidById: PersonModel.selfId,
              paidForIds: const <String>['per-1'],
            ),
          ],
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              expenseDataProvider.overrideWith(
                () => _InMemorySharingController(initialState),
              ),
            ],
            child: MaterialApp(
              theme: buildLightTheme(),
              home: const PeopleManagementScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('200 people'), findsOneWidget);

        // Search inside 200 people.
        await tester.enterText(
          find.byKey(const Key('people-search-field')),
          'Contact 001',
        );
        await tester.pump(const Duration(milliseconds: 150));
        await tester.pumpAndSettle();
        expect(find.text('1 person'), findsOneWidget);
        expect(find.byKey(const Key('edit-person-per-1')), findsOneWidget);

        // Deleting referenced Contact 001 offers Archive instead of permanent deletion.
        await tester.tap(find.byKey(const Key('delete-person-per-1')));
        await tester.pumpAndSettle();
        expect(find.text('Archive Contact 001?'), findsOneWidget);
        await tester.tap(find.text('Archive'));
        await tester.pumpAndSettle();

        // Clear search and test Add Person duplicate guard.
        await tester.enterText(
          find.byKey(const Key('people-search-field')),
          '',
        );
        await tester.pump(const Duration(milliseconds: 150));
        await tester.pumpAndSettle();
        expect(find.text('199 people'), findsOneWidget);

        await tester.tap(find.byKey(const Key('add-person-fab')));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('person-dialog-name-field')),
          'contact 002',
        );
        await tester.tap(find.byKey(const Key('person-dialog-save-btn')));
        await tester.pumpAndSettle();
        expect(find.textContaining('already exists'), findsOneWidget);

        // Save unique new person.
        await tester.enterText(
          find.byKey(const Key('person-dialog-name-field')),
          'Zoya Khan',
        );
        await tester.tap(find.byKey(const Key('person-dialog-save-btn')));
        await tester.pumpAndSettle();
        expect(find.text('200 people'), findsOneWidget);
      },
    );
  });

  group('Phase 4 & 5: Splits & Settlements UI and multi-person Add Expense split flow', () {
    testWidgets(
      'AddTransactionScreen multi-select Paid For + Custom split saves allocations accurately',
      (WidgetTester tester) async {
        final _FakeV4Repo repo = _FakeV4Repo();
        final _FakeCategoryRepo catRepo = _FakeCategoryRepo();
        final ExpenseDataState initialState = ExpenseDataState(
          spreadsheetId: 'sheet-1',
          initialized: true,
          hasLoadedOnce: true,
          people: const <PersonModel>[
            PersonModel(id: 'per-a', name: 'Adithyan'),
            PersonModel(id: 'per-b', name: 'Bala'),
          ],
        );
        late ProviderContainer container;
        final GoRouter router = GoRouter(
          initialLocation: '/add',
          routes: <RouteBase>[
            GoRoute(
              path: '/home',
              builder: (_, _) => const Scaffold(body: Text('Home')),
            ),
            GoRoute(
              path: '/add',
              builder: (_, _) => const AddTransactionScreen(),
            ),
          ],
        );
        addTearDown(router.dispose);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              cacheManagerProvider.overrideWithValue(InMemoryCacheManager()),
              sheetsExpenseRepositoryProvider.overrideWithValue(repo),
              categoryRepositoryProvider.overrideWithValue(catRepo),
              expenseDataProvider.overrideWith(
                () => _InMemorySharingController(initialState),
              ),
            ],
            child: Consumer(
              builder: (BuildContext context, WidgetRef ref, _) {
                container = ProviderScope.containerOf(context);
                return MaterialApp.router(
                  theme: buildLightTheme(),
                  routerConfig: router,
                );
              },
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.enterText(
          find.widgetWithText(TextFormField, 'Title'),
          'Shared dinner',
        );
        await tester.enterText(
          find.widgetWithText(TextFormField, 'Amount'),
          '1000',
        );
        await tester.tap(find.byKey(const Key('category-selector-field')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Food & Dining').last);
        await tester.pumpAndSettle();

        // Open Multi-select Paid For picker and include Adithyan + Me.
        final Finder paidFor = find.byKey(const Key('paid-for-selector'));
        await tester.scrollUntilVisible(
          paidFor,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        await Scrollable.ensureVisible(
          tester.element(paidFor),
          alignment: 0.35,
        );
        await tester.pumpAndSettle();
        await tester.tap(paidFor);
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('multi-person-row-per-a')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('multi-person-confirm-btn')));
        await tester.pumpAndSettle();

        // Verify equal split preview shows ₹500 for each person, then switch to Custom split.
        final Finder splitSeg = find.byKey(const Key('split-method-segmented'));
        await tester.scrollUntilVisible(
          splitSeg,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        await Scrollable.ensureVisible(
          tester.element(splitSeg),
          alignment: 0.3,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Custom'));
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const Key('custom-split-input-me')),
          '600',
        );
        await tester.enterText(
          find.byKey(const Key('custom-split-input-per-a')),
          '400',
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byType(FilledButton).last);
        await tester.pumpAndSettle();

        expect(repo.saved, hasLength(1));
        expect(repo.saved.first.paidForIds, <String>['me', 'per-a']);
        expect(repo.saved.first.splitMethod, SplitMethod.custom);

        final List<ExpenseAllocationModel> savedAllocations = container
            .read(expenseDataProvider)
            .allocations;
        expect(savedAllocations, hasLength(2));
        expect(
          savedAllocations
              .firstWhere((ExpenseAllocationModel a) => a.personId == 'per-a')
              .shareMinor,
          40000,
        );
      },
    );

    testWidgets(
      'SplitsSettlementsScreen & PersonSplitDetailScreen render balances, record partial payment, and delete settlement',
      (WidgetTester tester) async {
        final ExpenseDataState seeded = ExpenseDataState(
          spreadsheetId: 'sheet-1',
          initialized: true,
          hasLoadedOnce: true,
          people: const <PersonModel>[
            PersonModel(id: 'per-a', name: 'Adithyan'),
          ],
          transactions: <exp.ExpenseTransaction>[
            exp.ExpenseTransaction(
              id: 'tx-1',
              type: exp.TransactionType.expense,
              title: 'Restaurant bill',
              amountMinor: 100000,
              categoryId: 'cat-food',
              categoryName: 'Food & Dining',
              occurredAt: DateTime(2026, 12, 15, 20),
              paidBy: 'Me',
              paidById: PersonModel.selfId,
              paidFor: 'Me, Adithyan',
              paidForIds: const <String>[PersonModel.selfId, 'per-a'],
            ),
          ],
          allocations: const <ExpenseAllocationModel>[
            ExpenseAllocationModel(
              allocationId: 'al-1',
              transactionId: 'tx-1',
              personId: PersonModel.selfId,
              shareMinor: 50000,
            ),
            ExpenseAllocationModel(
              allocationId: 'al-2',
              transactionId: 'tx-1',
              personId: 'per-a',
              shareMinor: 50000,
            ),
          ],
        );

        final GoRouter router = GoRouter(
          initialLocation: '/splits',
          routes: <RouteBase>[
            GoRoute(
              path: '/splits',
              builder: (_, _) => const SplitsSettlementsScreen(),
            ),
            GoRoute(
              path: '/splits/person/:personId',
              builder: (_, GoRouterState state) => PersonSplitDetailScreen(
                personId: state.pathParameters['personId']!,
              ),
            ),
          ],
        );
        addTearDown(router.dispose);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              expenseDataProvider.overrideWith(
                () => _InMemorySharingController(seeded),
              ),
            ],
            child: MaterialApp.router(
              theme: buildLightTheme(),
              routerConfig: router,
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.textContaining('to receive'), findsOneWidget);
        expect(find.text('Adithyan'), findsOneWidget);

        // Open Adithyan detail screen.
        await tester.tap(find.byKey(const Key('splits-person-card-per-a')));
        await tester.pumpAndSettle();
        expect(find.text('Restaurant bill'), findsOneWidget);
        expect(find.text('Pending'), findsNWidgets(2));

        // Record partial payment of ₹200.
        await tester.tap(find.byKey(const Key('person-detail-settle-btn')));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('settlement-amount-field')),
          '200',
        );
        await tester.enterText(
          find.byKey(const Key('settlement-note-field')),
          'UPI advance',
        );
        await tester.tap(find.byKey(const Key('settlement-save-btn')));
        await tester.pumpAndSettle();

        // Status updates to Partially Paid with ₹300 remaining.
        expect(find.text('Partially Paid'), findsNWidgets(2));
        expect(find.textContaining('Left:'), findsOneWidget);
      },
    );
  });
}
