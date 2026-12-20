import 'dart:async';
import 'dart:convert';

import 'package:expense_journal_budget/core/storage/cache_config.dart';
import 'package:expense_journal_budget/core/storage/cache_manager.dart';
import 'package:expense_journal_budget/core/utils/transaction_deduplicator.dart';
import 'package:expense_journal_budget/features/dashboard/presentation/home_screen.dart';
import 'package:expense_journal_budget/features/data/expense_data_provider.dart';
import 'package:expense_journal_budget/features/transactions/application/transactions_controller.dart';
import 'package:expense_journal_budget/features/transactions/presentation/journal_screen.dart';
import 'package:expense_journal_budget/models/expense_category.dart';
import 'package:expense_journal_budget/models/expense_transaction.dart';
import 'package:expense_journal_budget/models/transaction_model.dart' as v4;
import 'package:expense_journal_budget/repositories/expense_repository.dart';
import 'package:expense_journal_budget/repositories/expense_repository_v4.dart';
import 'package:expense_journal_budget/services/google_auth_service.dart';
import 'package:expense_journal_budget/services/google_sheets_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeGoogleAuthService extends GoogleAuthService {
  _FakeGoogleAuthService();

  @override
  Future<void> initialize() async {}
}

class _ControlledExpenseRepository extends ExpenseRepository {
  _ControlledExpenseRepository({required super.auth});

  final List<Completer<ExpenseSnapshot>> _pendingLoads =
      <Completer<ExpenseSnapshot>>[];
  int loadCallCount = 0;
  ExpenseSnapshot? autoSnapshot;

  @override
  Future<String?> loadConnectionId() async => spreadsheetId ?? 'sheet-1';

  Completer<ExpenseSnapshot> enqueueLoadCompleter() {
    final Completer<ExpenseSnapshot> c = Completer<ExpenseSnapshot>();
    _pendingLoads.add(c);
    return c;
  }

  @override
  Future<ExpenseSnapshot> loadSnapshot() {
    loadCallCount++;
    if (_pendingLoads.isNotEmpty) {
      return _pendingLoads.removeAt(0).future;
    }
    return Future<ExpenseSnapshot>.value(
      autoSnapshot ??
          const ExpenseSnapshot(
            transactions: <ExpenseTransaction>[],
            categories: <ExpenseCategory>[],
            settings: <String, String>{'currency': 'INR'},
            budgets: <String, int>{},
          ),
    );
  }
}

class _CountingV4Repository implements ExpenseRepositoryV4 {
  int readAllCalls = 0;
  int appendCalls = 0;
  final List<v4.TransactionModel> remoteRows = <v4.TransactionModel>[];

  @override
  Future<SheetReadResult> readAll() async {
    readAllCalls++;
    return SheetReadResult(
      transactions: List<v4.TransactionModel>.of(remoteRows),
      settingsRows: const <List<Object?>>[],
      categoryRows: const <List<Object?>>[],
      invalidRows: 0,
    );
  }

  @override
  Future<void> append(v4.TransactionModel item) async {
    appendCalls++;
    remoteRows.add(item);
  }

  @override
  Future<void> delete(v4.TransactionModel item) async {
    remoteRows.removeWhere((t) => t.transactionId == item.transactionId);
  }

  @override
  Future<void> update(v4.TransactionModel item) async {
    final int idx = remoteRows.indexWhere(
      (t) => t.transactionId == item.transactionId,
    );
    if (idx >= 0) remoteRows[idx] = item;
  }
}

class _StaticExpenseDataController extends ExpenseDataController {
  _StaticExpenseDataController(this._initial);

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

  group('Transaction deduplication & legacy ID handling', () {
    test('parseTransactions deduplicates matching IDs (even whitespace-padded) keeping latest version', () {
      final List<ExpenseTransaction> parsed = parseTransactions(<List<Object?>>[
        transactionHeaders,
        <Object?>[
          'tx-dup',
          'expense',
          'Coffee v1',
          10000,
          'food',
          'Food',
          '2026-12-10T09:00:00.000',
          'UPI',
          '',
          '',
          '2026-12-10T09:05:00Z',
        ],
        <Object?>[
          ' tx-dup ',
          'expense',
          'Coffee v2',
          15000,
          'food',
          'Food',
          '2026-12-10T09:00:00.000',
          'UPI',
          'updated',
          '',
          '2026-12-10T09:10:00Z',
        ],
      ]);

      expect(parsed, hasLength(1));
      expect(parsed.single.id, 'tx-dup');
      expect(parsed.single.title, 'Coffee v2');
      expect(parsed.single.amountMinor, 15000);
    });

    test('parseTransactions preserves multiple identical-amount/date legacy rows lacking IDs', () {
      final List<ExpenseTransaction> parsed = parseTransactions(<List<Object?>>[
        transactionHeaders,
        <Object?>[
          '',
          'expense',
          'Auto fare',
          5000,
          'transport',
          'Transport',
          '2026-12-12T08:30:00.000',
          'Cash',
          '',
        ],
        <Object?>[
          '',
          'expense',
          'Auto fare',
          5000,
          'transport',
          'Transport',
          '2026-12-12T08:30:00.000',
          'Cash',
          '',
        ],
      ]);

      expect(parsed, hasLength(2));
      expect(parsed[0].id, isNotEmpty);
      expect(parsed[1].id, isNotEmpty);
      expect(parsed[0].id, isNot(parsed[1].id));
    });

    test('deduplicateExpenseTransactions preserves legitimate transactions sharing title, amount, category, and date', () {
      final DateTime ts = DateTime(2026, 12, 12, 10, 0);
      final List<ExpenseTransaction> items = <ExpenseTransaction>[
        ExpenseTransaction(
          id: 'tx-a',
          type: TransactionType.expense,
          title: 'Metro ticket',
          amountMinor: 3000,
          categoryId: 'cat-transport',
          categoryName: 'Transport',
          occurredAt: ts,
        ),
        ExpenseTransaction(
          id: 'tx-b',
          type: TransactionType.expense,
          title: 'Metro ticket',
          amountMinor: 3000,
          categoryId: 'cat-transport',
          categoryName: 'Transport',
          occurredAt: ts,
        ),
        ExpenseTransaction(
          id: '',
          type: TransactionType.expense,
          title: 'Metro ticket',
          amountMinor: 3000,
          categoryId: 'cat-transport',
          categoryName: 'Transport',
          occurredAt: ts,
        ),
        ExpenseTransaction(
          id: '',
          type: TransactionType.expense,
          title: 'Metro ticket',
          amountMinor: 3000,
          categoryId: 'cat-transport',
          categoryName: 'Transport',
          occurredAt: ts,
        ),
      ];

      final List<ExpenseTransaction> deduped = deduplicateExpenseTransactions(
        items,
      );
      expect(deduped, hasLength(4));
    });

    test('CachedFinancialSnapshot self-heals duplicate IDs from older cache payloads', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      final SharedPreferencesCacheManager cache = SharedPreferencesCacheManager(
        prefs,
      );

      final String rawDuplicateJson = jsonEncode(<String, Object?>{
        'cacheVersion': CachePolicyConfig.cacheFormatVersion,
        'spreadsheetId': 'sheet-1',
        'accountId': 'acc-1',
        'cachedAt': DateTime.utc(2026, 12, 12).toIso8601String(),
        'settings': <String, String>{'currency': 'INR'},
        'budgets': <String, int>{},
        'categories': <Object?>[],
        'transactions': <Map<String, Object?>>[
          <String, Object?>{
            'id': 'tx-1',
            'type': 'expense',
            'title': 'Lunch',
            'amountMinor': 12000,
            'categoryId': 'food',
            'categoryName': 'Food',
            'occurredAt': DateTime(2026, 12, 12, 13).toIso8601String(),
            'paymentMethod': 'UPI',
            'notes': '',
            'updatedAt': '2026-12-12T13:00:00Z',
          },
          <String, Object?>{
            'id': 'tx-1',
            'type': 'expense',
            'title': 'Lunch',
            'amountMinor': 12000,
            'categoryId': 'food',
            'categoryName': 'Food',
            'occurredAt': DateTime(2026, 12, 12, 13).toIso8601String(),
            'paymentMethod': 'UPI',
            'notes': '',
            'updatedAt': '2026-12-12T13:00:00Z',
          },
        ],
      });

      final CachedFinancialSnapshot? restored =
          CachedFinancialSnapshot.tryFromJsonString(rawDuplicateJson);
      expect(restored, isNotNull);
      expect(restored!.transactions, hasLength(1));

      await cache.saveFinancialCache(restored);
      final CachedFinancialSnapshot? reloaded = cache.getFinancialCache(
        'acc-1',
        'sheet-1',
      );
      expect(reloaded?.transactions, hasLength(1));
    });
  });

  group('Sync race & provider rebuild prevention', () {
    test('syncExternalTransaction never duplicates entries and reconciles cleanly across concurrent refresh', () async {
      final InMemoryCacheManager cache = InMemoryCacheManager();
      await cache.setConnectedAccountId('acc-1');
      await cache.setConnectedAccountEmail('user@gmail.com');
      await cache.saveAccountConnection(
        const AccountSpreadsheetConnection(
          accountId: 'acc-1',
          accountEmail: 'user@gmail.com',
          spreadsheetId: 'sheet-1',
          spreadsheetName: 'Expenses',
          financialYear: 2026,
        ),
      );

      final _ControlledExpenseRepository repo = _ControlledExpenseRepository(
        auth: _FakeGoogleAuthService(),
      )..setConnectionId('sheet-1');

      final Completer<ExpenseSnapshot> firstLoad = repo.enqueueLoadCompleter();
      final ExpenseTransaction existingTx = ExpenseTransaction(
        id: 'tx-existing',
        type: TransactionType.expense,
        title: 'Breakfast',
        amountMinor: 8000,
        categoryId: 'food',
        categoryName: 'Food',
        occurredAt: DateTime(2026, 12, 12, 8, 0),
        updatedAt: '2026-12-12T08:00:00Z',
      );
      final v4.TransactionModel newIncome = const v4.TransactionModel(
        transactionId: 'tx-new-income',
        type: v4.TransactionType.income,
        title: 'Freelance payout',
        amountMinor: 500000,
        categoryId: 'cat-freelance',
        categoryName: 'Freelancing',
        date: '2026-12-12',
        time: '12:15',
        updatedAt: '2026-12-12T12:15:00Z',
      );
      final ExpenseTransaction syncedNewIncome = ExpenseTransaction(
        id: 'tx-new-income',
        type: TransactionType.income,
        title: 'Freelance payout',
        amountMinor: 500000,
        categoryId: 'cat-freelance',
        categoryName: 'Freelancing',
        occurredAt: DateTime(2026, 12, 12, 12, 15),
        updatedAt: '2026-12-12T12:15:00Z#deadbeef',
      );
      repo.autoSnapshot = ExpenseSnapshot(
        transactions: <ExpenseTransaction>[existingTx, syncedNewIncome],
        categories: const <ExpenseCategory>[],
        settings: const <String, String>{'currency': 'INR'},
        budgets: const <String, int>{},
      );

      final ProviderContainer container = ProviderContainer(
        overrides: [
          cacheManagerProvider.overrideWithValue(cache),
          expenseRepositoryProvider.overrideWithValue(repo),
        ],
      );
      addTearDown(container.dispose);

      // Start an in-flight refresh (coalesced even if called twice simultaneously).
      final Future<void> r1 = container
          .read(expenseDataProvider.notifier)
          .refresh(force: true);
      final Future<void> r2 = container
          .read(expenseDataProvider.notifier)
          .refresh(force: true);
      expect(repo.loadCallCount, 1);

      // User creates a new income while the stale refresh is in flight.
      container
          .read(expenseDataProvider.notifier)
          .syncExternalTransaction(newIncome);
      // Repeated external sync of the same transaction ID must upsert, not duplicate.
      container
          .read(expenseDataProvider.notifier)
          .syncExternalTransaction(newIncome);

      expect(
        container
            .read(expenseDataProvider)
            .transactions
            .where((t) => t.id == 'tx-new-income'),
        hasLength(1),
      );

      // Finish the stale first load (which didn't have tx-new-income yet).
      firstLoad.complete(
        ExpenseSnapshot(
          transactions: <ExpenseTransaction>[existingTx],
          categories: const <ExpenseCategory>[],
          settings: const <String, String>{'currency': 'INR'},
          budgets: const <String, int>{},
        ),
      );
      await Future.wait(<Future<void>>[r1, r2]);
      await Future<void>.delayed(const Duration(milliseconds: 50));

      final List<ExpenseTransaction> finalTx = container
          .read(expenseDataProvider)
          .transactions;
      expect(finalTx.where((t) => t.id == 'tx-new-income'), hasLength(1));
      expect(finalTx.where((t) => t.id == 'tx-existing'), hasLength(1));
      expect(finalTx, hasLength(2));
    });

    test('TransactionsController does not trigger duplicate readAll calls on unrelated ExpenseDataState updates', () async {
      final InMemoryCacheManager cache = InMemoryCacheManager();
      final _CountingV4Repository v4Repo = _CountingV4Repository();
      final _ControlledExpenseRepository legacyRepo =
          _ControlledExpenseRepository(auth: _FakeGoogleAuthService())
            ..setConnectionId('sheet-1');

      final ProviderContainer container = ProviderContainer(
        overrides: [
          cacheManagerProvider.overrideWithValue(cache),
          expenseRepositoryProvider.overrideWithValue(legacyRepo),
          sheetsExpenseRepositoryProvider.overrideWithValue(v4Repo),
        ],
      );
      addTearDown(container.dispose);

      // Connect sheet and load TransactionsController once.
      await container
          .read(expenseDataProvider.notifier)
          .onSpreadsheetSelected('sheet-1');
      await container.read(transactionsControllerProvider.future);
      final int initialReads = v4Repo.readAllCalls;

      // Adding a transaction updates expenseDataProvider state, which must NOT
      // cause TransactionsController.build() to re-run readAll() repeatedly.
      await container
          .read(transactionsControllerProvider.notifier)
          .add(
            const v4.TransactionModel(
              transactionId: 'tx-added-1',
              type: v4.TransactionType.expense,
              title: 'Dinner',
              amountMinor: 42000,
              categoryId: 'cat-food',
              categoryName: 'Food',
              date: '2026-12-12',
              time: '20:00',
              updatedAt: '2026-12-12T20:00:00Z',
            ),
          );
      await Future<void>.delayed(const Duration(milliseconds: 50));

      expect(v4Repo.readAllCalls, initialReads);
      final List<v4.TransactionModel> ctrlList =
          container.read(transactionsControllerProvider).value ??
          const <v4.TransactionModel>[];
      expect(
        ctrlList.where((t) => t.transactionId == 'tx-added-1'),
        hasLength(1),
      );
    });
  });

  group('Recent & Journal UI duplicate protection & sorting', () {
    testWidgets(
      'HomeScreen Recent transactions & JournalScreen display each unique ID once while preserving identical-amount distinct entries',
      (WidgetTester tester) async {
        final DateTime now = DateTime.now();
        final DateTime sameMinute = DateTime(
          now.year,
          now.month,
          now.day,
          14,
          30,
        );
        final ExpenseDataState dirtyState = ExpenseDataState(
          initialized: true,
          hasLoadedOnce: true,
          spreadsheetId: 'sheet-1',
          spreadsheetName: 'Sheet',
          categories: const <ExpenseCategory>[
            ExpenseCategory(id: 'food', name: 'Food', type: 'expense'),
          ],
          transactions: <ExpenseTransaction>[
            // Duplicate ID entry (must be collapsed to 1)
            ExpenseTransaction(
              id: 'dup-id',
              type: TransactionType.expense,
              title: 'Repeated Coffee',
              amountMinor: 12000,
              categoryId: 'food',
              categoryName: 'Food',
              occurredAt: sameMinute,
            ),
            ExpenseTransaction(
              id: 'dup-id',
              type: TransactionType.expense,
              title: 'Repeated Coffee',
              amountMinor: 12000,
              categoryId: 'food',
              categoryName: 'Food',
              occurredAt: sameMinute,
            ),
            // Legitimate distinct transactions with identical amount/title/time
            ExpenseTransaction(
              id: 'legit-1',
              type: TransactionType.expense,
              title: 'Bus Fare',
              amountMinor: 5000,
              categoryId: 'food',
              categoryName: 'Food',
              occurredAt: sameMinute.subtract(const Duration(minutes: 5)),
            ),
            ExpenseTransaction(
              id: 'legit-2',
              type: TransactionType.expense,
              title: 'Bus Fare',
              amountMinor: 5000,
              categoryId: 'food',
              categoryName: 'Food',
              occurredAt: sameMinute.subtract(const Duration(minutes: 5)),
            ),
          ],
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              expenseDataProvider.overrideWith(
                () => _StaticExpenseDataController(dirtyState),
              ),
            ],
            child: const MaterialApp(home: Scaffold(body: HomeScreen())),
          ),
        );
        await tester.pumpAndSettle();

        await tester.scrollUntilVisible(
          find.text('Recent transactions'),
          300,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();

        expect(find.text('Repeated Coffee'), findsOneWidget);
        expect(find.text('Bus Fare'), findsNWidgets(2));

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              expenseDataProvider.overrideWith(
                () => _StaticExpenseDataController(dirtyState),
              ),
            ],
            child: const MaterialApp(home: JournalScreen()),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Repeated Coffee'), findsOneWidget);
        expect(find.text('Bus Fare'), findsNWidgets(2));
        expect(find.text('3 transactions'), findsOneWidget);
      },
    );
  });
}
