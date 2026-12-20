import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:expense_journal_budget/core/storage/cache_config.dart';
import 'package:expense_journal_budget/core/storage/cache_manager.dart';
import 'package:expense_journal_budget/features/data/expense_data_provider.dart';
import 'package:expense_journal_budget/models/expense_category.dart';
import 'package:expense_journal_budget/models/expense_transaction.dart';
import 'package:expense_journal_budget/repositories/expense_repository.dart';
import 'package:expense_journal_budget/services/google_auth_service.dart';

class _FakeGoogleAuthService extends GoogleAuthService {
  _FakeGoogleAuthService();

  @override
  Future<void> initialize() async {}
}

class _FakeExpenseRepository extends ExpenseRepository {
  _FakeExpenseRepository({
    required super.auth,
    this.snapshotToReturn,
    this.shouldFail = false,
  });

  ExpenseSnapshot? snapshotToReturn;
  bool shouldFail;
  int loadCount = 0;

  @override
  Future<String?> loadConnectionId() async => spreadsheetId;

  @override
  Future<ExpenseSnapshot> loadSnapshot() async {
    loadCount++;
    if (shouldFail) {
      throw Exception('ClientException: Failed host lookup');
    }
    return snapshotToReturn ??
        const ExpenseSnapshot(
          transactions: <ExpenseTransaction>[],
          categories: <ExpenseCategory>[],
          settings: <String, String>{
            'currency': 'INR',
            'salaryMinor': '5000000',
          },
          budgets: <String, int>{},
        );
  }
}

void main() {
  group('Account-Scoped Connection & Financial Cache Persistence', () {
    late SharedPreferences prefs;
    late SharedPreferencesCacheManager cacheManager;

    setUp(() async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      prefs = await SharedPreferences.getInstance();
      cacheManager = SharedPreferencesCacheManager(prefs);
    });

    test(
      'Isolates selected spreadsheet metadata per Google account ID',
      () async {
        final connA = AccountSpreadsheetConnection(
          accountId: 'acc-111',
          accountEmail: 'alice@gmail.com',
          spreadsheetId: 'sheet-alice',
          spreadsheetName: 'Expense_Tracker_Data',
          parentFolderId: 'folder-2026-a',
          financialYear: 2026,
          lastValidatedAt: DateTime.utc(2026, 12, 6),
        );
        final connB = AccountSpreadsheetConnection(
          accountId: 'acc-222',
          accountEmail: 'bob@gmail.com',
          spreadsheetId: 'sheet-bob',
          spreadsheetName: 'Expense_Tracker_Data_001',
          parentFolderId: 'folder-2026-b',
          financialYear: 2026,
          lastValidatedAt: DateTime.utc(2026, 12, 6),
        );

        await cacheManager.saveAccountConnection(connA);
        await cacheManager.saveAccountConnection(connB);

        final loadedA = cacheManager.getAccountConnection('acc-111');
        final loadedB = cacheManager.getAccountConnection('acc-222');

        expect(loadedA?.spreadsheetId, 'sheet-alice');
        expect(loadedA?.accountEmail, 'alice@gmail.com');
        expect(loadedA?.parentFolderId, 'folder-2026-a');

        expect(loadedB?.spreadsheetId, 'sheet-bob');
        expect(loadedB?.accountEmail, 'bob@gmail.com');
        expect(loadedB?.spreadsheetName, 'Expense_Tracker_Data_001');
      },
    );

    test('Persists and restores structured financial cache cleanly', () async {
      final now = DateTime.utc(2026, 12, 6, 10, 30);
      final snapshot = CachedFinancialSnapshot(
        spreadsheetId: 'sheet-alice',
        accountId: 'acc-111',
        cachedAt: now,
        summarySyncedAt: now,
        transactionsSyncedAt: now,
        categoriesSyncedAt: now,
        settings: const <String, String>{
          'currency': 'INR',
          'salaryMinor': '8500000',
        },
        budgets: const <String, int>{'2026-12|food': 1500000},
        categories: const <ExpenseCategory>[
          ExpenseCategory(id: 'food', name: 'Food', type: 'expense'),
        ],
        transactions: <ExpenseTransaction>[
          ExpenseTransaction(
            id: 'tx-1',
            type: TransactionType.expense,
            title: 'Lunch',
            amountMinor: 45000,
            categoryId: 'food',
            categoryName: 'Food',
            occurredAt: DateTime(2026, 12, 6, 13, 0),
            paymentMethod: 'UPI',
            notes: 'Office canteen',
            updatedAt: 'v1',
          ),
        ],
      );

      await cacheManager.saveFinancialCache(snapshot);

      final restored = cacheManager.getFinancialCache('acc-111', 'sheet-alice');
      expect(restored, isNotNull);
      expect(restored!.transactions.length, 1);
      expect(restored.transactions.first.title, 'Lunch');
      expect(restored.transactions.first.amountMinor, 45000);
      expect(restored.categories.first.name, 'Food');
      expect(restored.settings['salaryMinor'], '8500000');
      expect(restored.budgets['2026-12|food'], 1500000);
    });

    test('CachePolicyConfig staleness checks distinguish fresh vs expired intervals', () {
      final now = DateTime(2026, 12, 6, 12, 0);
      final freshSnapshot = CachedFinancialSnapshot(
        spreadsheetId: 'sheet-1',
        accountId: 'acc-1',
        cachedAt: now.subtract(const Duration(minutes: 1)),
        summarySyncedAt: now.subtract(const Duration(minutes: 1)),
        transactionsSyncedAt: now.subtract(const Duration(minutes: 3)),
        categoriesSyncedAt: now.subtract(const Duration(minutes: 10)),
        settings: const <String, String>{},
        budgets: const <String, int>{},
        categories: const <ExpenseCategory>[],
        transactions: const <ExpenseTransaction>[],
      );

      expect(freshSnapshot.isDashboardStale(now), isFalse);
      expect(freshSnapshot.isTransactionsStale(now), isFalse);
      expect(freshSnapshot.isCategoriesStale(now), isFalse);

      final staleTime = now.add(
        CachePolicyConfig.categoriesRefreshInterval +
            const Duration(minutes: 1),
      );
      expect(freshSnapshot.isDashboardStale(staleTime), isTrue);
      expect(freshSnapshot.isTransactionsStale(staleTime), isTrue);
      expect(freshSnapshot.isCategoriesStale(staleTime), isTrue);
    });

    test('clearAccountData wipes only the target account cache and preserves other accounts', () async {
      await cacheManager.saveFinancialCache(
        CachedFinancialSnapshot(
          spreadsheetId: 'sheet-a',
          accountId: 'acc-a',
          cachedAt: DateTime.now(),
          settings: const <String, String>{},
          budgets: const <String, int>{},
          categories: const <ExpenseCategory>[],
          transactions: const <ExpenseTransaction>[],
        ),
      );
      await cacheManager.saveFinancialCache(
        CachedFinancialSnapshot(
          spreadsheetId: 'sheet-b',
          accountId: 'acc-b',
          cachedAt: DateTime.now(),
          settings: const <String, String>{},
          budgets: const <String, int>{},
          categories: const <ExpenseCategory>[],
          transactions: const <ExpenseTransaction>[],
        ),
      );

      await cacheManager.clearAccountData('acc-a');

      expect(cacheManager.getFinancialCache('acc-a', 'sheet-a'), isNull);
      expect(cacheManager.getFinancialCache('acc-b', 'sheet-b'), isNotNull);
    });
  });

  group('Cache-First Startup & Offline Refresh Resilience', () {
    test('Loads cached data immediately on provider build and retains cache if network refresh fails', () async {
      final cache = InMemoryCacheManager();
      await cache.setConnectedAccountId('acc-1');
      await cache.setConnectedAccountEmail('user@gmail.com');
      await cache.saveAccountConnection(
        const AccountSpreadsheetConnection(
          accountId: 'acc-1',
          accountEmail: 'user@gmail.com',
          spreadsheetId: 'sheet-1',
          spreadsheetName: 'Expense_Tracker_Data',
          financialYear: 2026,
        ),
      );
      await cache.saveFinancialCache(
        CachedFinancialSnapshot(
          spreadsheetId: 'sheet-1',
          accountId: 'acc-1',
          cachedAt: DateTime.now().subtract(const Duration(minutes: 10)),
          settings: const <String, String>{
            'currency': 'INR',
            'salaryMinor': '6000000',
          },
          budgets: const <String, int>{},
          categories: const <ExpenseCategory>[
            ExpenseCategory(id: 'food', name: 'Food', type: 'expense'),
          ],
          transactions: <ExpenseTransaction>[
            ExpenseTransaction(
              id: 'cached-tx-1',
              type: TransactionType.expense,
              title: 'Cached Coffee',
              amountMinor: 15000,
              categoryId: 'food',
              categoryName: 'Food',
              occurredAt: DateTime(2026, 12, 6, 9, 0),
            ),
          ],
        ),
      );

      final fakeRepo = _FakeExpenseRepository(
        auth: _FakeGoogleAuthService(),
        shouldFail: true,
      );

      final container = ProviderContainer(
        overrides: [
          cacheManagerProvider.overrideWithValue(cache),
          expenseRepositoryProvider.overrideWithValue(fakeRepo),
        ],
      );
      addTearDown(container.dispose);

      final initialState = container.read(expenseDataProvider);
      expect(initialState.hasLoadedOnce, isTrue);
      expect(initialState.isFromCache, isTrue);
      expect(initialState.transactions.length, 1);
      expect(initialState.transactions.first.title, 'Cached Coffee');
      expect(initialState.salaryMinor, 6000000);
      expect(initialState.isInitialLoading, isFalse);

      // Failed remote refresh must preserve cached financial data & set SyncStatus.offline
      await container.read(expenseDataProvider.notifier).refresh(force: true);
      final afterOfflineRefresh = container.read(expenseDataProvider);
      expect(afterOfflineRefresh.transactions.length, 1);
      expect(afterOfflineRefresh.transactions.first.title, 'Cached Coffee');
      expect(afterOfflineRefresh.syncStatus, SyncStatus.offline);
    });

    test('Fresh cache skips redundant network fetch when force=false, and updates when force=true', () async {
      final cache = InMemoryCacheManager();
      await cache.setConnectedAccountId('acc-1');
      await cache.setConnectedAccountEmail('user@gmail.com');
      await cache.saveAccountConnection(
        const AccountSpreadsheetConnection(
          accountId: 'acc-1',
          accountEmail: 'user@gmail.com',
          spreadsheetId: 'sheet-1',
          spreadsheetName: 'Expense_Tracker_Data',
          financialYear: 2026,
        ),
      );
      final recentTime = DateTime.now();
      await cache.saveFinancialCache(
        CachedFinancialSnapshot(
          spreadsheetId: 'sheet-1',
          accountId: 'acc-1',
          cachedAt: recentTime,
          summarySyncedAt: recentTime,
          settings: const <String, String>{'salaryMinor': '4000000'},
          budgets: const <String, int>{},
          categories: const <ExpenseCategory>[],
          transactions: const <ExpenseTransaction>[],
        ),
      );

      final fakeRepo = _FakeExpenseRepository(
        auth: _FakeGoogleAuthService(),
        snapshotToReturn: ExpenseSnapshot(
          transactions: <ExpenseTransaction>[
            ExpenseTransaction(
              id: 'fresh-tx',
              type: TransactionType.expense,
              title: 'Fresh Entry',
              amountMinor: 25000,
              categoryId: 'food',
              categoryName: 'Food',
              occurredAt: DateTime(2026, 12, 6),
            ),
          ],
          categories: const <ExpenseCategory>[],
          settings: const <String, String>{'salaryMinor': '7500000'},
          budgets: const <String, int>{},
        ),
      );

      final container = ProviderContainer(
        overrides: [
          cacheManagerProvider.overrideWithValue(cache),
          expenseRepositoryProvider.overrideWithValue(fakeRepo),
        ],
      );
      addTearDown(container.dispose);

      // force=false should use fresh cache without hitting network
      await container.read(expenseDataProvider.notifier).refresh(force: false);
      expect(fakeRepo.loadCount, 0);
      expect(container.read(expenseDataProvider).syncStatus, SyncStatus.synced);

      // force=true fetches from repository and updates cache & state
      await container.read(expenseDataProvider.notifier).refresh(force: true);
      expect(fakeRepo.loadCount, 1);
      final updated = container.read(expenseDataProvider);
      expect(updated.transactions.first.title, 'Fresh Entry');
      expect(updated.salaryMinor, 7500000);
      expect(updated.isFromCache, isFalse);

      // Cache is also updated on disk/memory
      final persisted = cache.getFinancialCache('acc-1', 'sheet-1');
      expect(persisted?.transactions.first.title, 'Fresh Entry');
    });
  });
}
