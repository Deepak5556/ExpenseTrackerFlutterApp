import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/errors/app_failure.dart';
import '../../core/errors/auth_failure.dart';
import '../../core/storage/cache_config.dart';
import '../../core/storage/cache_manager.dart';
import '../../models/category_model.dart';
import '../../models/expense_category.dart';
import '../../models/expense_transaction.dart' as exp;
import '../../models/transaction_model.dart' as v4;
import '../../repositories/category_repository.dart';
import '../../repositories/expense_repository.dart';
import '../../repositories/expense_repository_v4.dart';
import '../../repositories/settings_repository.dart';
import '../../repositories/sheets_repositories.dart';
import '../../services/google_sheets_service.dart';
import '../authentication/auth_controller.dart'
    show authControllerProvider, googleAuthServiceProvider;

export '../authentication/auth_controller.dart' show googleAuthServiceProvider;

enum SyncStatus {
  idle,
  loadingCache,
  syncing,
  synced,
  offline,
  error,
}

final Provider<ExpenseRepository> expenseRepositoryProvider =
    Provider<ExpenseRepository>(
      (Ref ref) =>
          ExpenseRepository(auth: ref.watch(googleAuthServiceProvider)),
    );

String _requireSpreadsheetId(Ref ref) {
  final String? repoId = ref.read(expenseRepositoryProvider).spreadsheetId;
  if (repoId != null && repoId.isNotEmpty) return repoId;
  final String? cachedId = ref.read(cacheManagerProvider).spreadsheetId;
  if (cachedId != null && cachedId.isNotEmpty) {
    ref.read(expenseRepositoryProvider).setConnectionId(cachedId);
    return cachedId;
  }
  throw StateError('Connect a Google Sheet first.');
}

final Provider<ExpenseRepositoryV4> sheetsExpenseRepositoryProvider =
    Provider<ExpenseRepositoryV4>(
      (Ref ref) => SheetsExpenseRepository(
        ref.watch(googleAuthServiceProvider),
        const GoogleSheetsService(),
        () => _requireSpreadsheetId(ref),
      ),
    );
final Provider<CategoryRepository> categoryRepositoryProvider =
    Provider<CategoryRepository>(
      (Ref ref) => SheetsCategoryRepository(
        ref.watch(googleAuthServiceProvider),
        const GoogleSheetsService(),
        () => _requireSpreadsheetId(ref),
      ),
    );
final Provider<SettingsRepository> settingsRepositoryProvider =
    Provider<SettingsRepository>(
      (Ref ref) => SheetsSettingsRepository(
        ref.watch(googleAuthServiceProvider),
        const GoogleSheetsService(),
        () => _requireSpreadsheetId(ref),
      ),
    );

final NotifierProvider<ExpenseDataController, ExpenseDataState>
expenseDataProvider = NotifierProvider<ExpenseDataController, ExpenseDataState>(
  ExpenseDataController.new,
);

/// Exposes the current synchronization state for subtle UI status indicators.
final Provider<SyncStatus> syncStatusProvider = Provider<SyncStatus>(
  (Ref ref) => ref.watch(expenseDataProvider.select((s) => s.syncStatus)),
);

class ExpenseDataState {
  const ExpenseDataState({
    this.initialized = false,
    this.hasLoadedOnce = false,
    this.isFromCache = false,
    this.loading = false,
    this.saving = false,
    this.syncStatus = SyncStatus.idle,
    this.spreadsheetId,
    this.spreadsheetName,
    this.accountId,
    this.accountName,
    this.accountEmail,
    this.transactions = const <exp.ExpenseTransaction>[],
    this.categories = const <ExpenseCategory>[],
    this.settings = const <String, String>{},
    this.budgets = const <String, int>{},
    this.lastSyncTime,
    this.cachedCurrency,
    this.error,
  });

  final bool initialized;
  final bool hasLoadedOnce;
  final bool isFromCache;
  final bool loading;
  final bool saving;
  final SyncStatus syncStatus;
  final String? spreadsheetId;
  final String? spreadsheetName;
  final String? accountId;
  final String? accountName;
  final String? accountEmail;
  final List<exp.ExpenseTransaction> transactions;
  final List<ExpenseCategory> categories;
  final Map<String, String> settings;
  final Map<String, int> budgets;
  final DateTime? lastSyncTime;
  final String? cachedCurrency;
  final String? error;

  bool get isConnected => spreadsheetId != null && spreadsheetId!.isNotEmpty;

  /// True while connected to a sheet and waiting for the very first snapshot
  /// (when neither cached nor remote data has been loaded yet).
  bool get isInitialLoading => isConnected && !hasLoadedOnce && error == null;

  int get salaryMinor {
    final int? minor = int.tryParse(settings['salaryMinor'] ?? '');
    if (minor != null) return minor;
    final int? rupees = int.tryParse(settings['monthlySalary'] ?? '');
    return rupees != null ? rupees * 100 : 0;
  }

  String get currency => settings['currency'] ?? cachedCurrency ?? 'INR';

  ExpenseDataState copyWith({
    bool? initialized,
    bool? hasLoadedOnce,
    bool? isFromCache,
    bool? loading,
    bool? saving,
    SyncStatus? syncStatus,
    String? spreadsheetId,
    bool clearSpreadsheetId = false,
    String? spreadsheetName,
    String? accountId,
    String? accountName,
    String? accountEmail,
    List<exp.ExpenseTransaction>? transactions,
    List<ExpenseCategory>? categories,
    Map<String, String>? settings,
    Map<String, int>? budgets,
    DateTime? lastSyncTime,
    String? cachedCurrency,
    String? error,
    bool clearError = false,
    bool clearAccount = false,
    bool clearLastSync = false,
  }) => ExpenseDataState(
    initialized: initialized ?? this.initialized,
    hasLoadedOnce: hasLoadedOnce ?? this.hasLoadedOnce,
    isFromCache: isFromCache ?? this.isFromCache,
    loading: loading ?? this.loading,
    saving: saving ?? this.saving,
    syncStatus: syncStatus ?? this.syncStatus,
    spreadsheetId: clearSpreadsheetId
        ? null
        : spreadsheetId ?? this.spreadsheetId,
    spreadsheetName: clearSpreadsheetId
        ? null
        : spreadsheetName ?? this.spreadsheetName,
    accountId: clearAccount ? null : accountId ?? this.accountId,
    accountName: clearAccount ? null : accountName ?? this.accountName,
    accountEmail: clearAccount ? null : accountEmail ?? this.accountEmail,
    transactions: transactions ?? this.transactions,
    categories: categories ?? this.categories,
    settings: settings ?? this.settings,
    budgets: budgets ?? this.budgets,
    lastSyncTime: clearLastSync ? null : lastSyncTime ?? this.lastSyncTime,
    cachedCurrency: cachedCurrency ?? this.cachedCurrency,
    error: clearError ? null : error ?? this.error,
  );
}

class ExpenseDataController extends Notifier<ExpenseDataState> {
  late ExpenseRepository _repository;
  late CacheManager _cacheManager;
  bool _initializationStarted = false;
  bool _isRefreshing = false;

  @override
  ExpenseDataState build() {
    _repository = ref.watch(expenseRepositoryProvider);
    _cacheManager = ref.watch(cacheManagerProvider);
    final String? cachedAccountKey =
        _cacheManager.connectedAccountId ?? _cacheManager.connectedAccountEmail;
    final AccountSpreadsheetConnection? scopedConn = cachedAccountKey != null
        ? _cacheManager.getAccountConnection(cachedAccountKey)
        : null;
    final String? cachedId =
        scopedConn?.spreadsheetId ?? _cacheManager.spreadsheetId;

    if (cachedId != null && cachedId.isNotEmpty) {
      _repository.setConnectionId(cachedId);
    }

    // Load cached financial snapshot synchronously if available so the
    // dashboard never flickers ₹0 on cold restart.
    final CachedFinancialSnapshot? cachedSnapshot =
        (cachedAccountKey != null && cachedId != null && cachedId.isNotEmpty)
        ? _cacheManager.getFinancialCache(cachedAccountKey, cachedId)
        : null;

    if (cachedSnapshot != null) {
      return ExpenseDataState(
        spreadsheetId: cachedId,
        spreadsheetName:
            scopedConn?.spreadsheetName ?? _cacheManager.spreadsheetName,
        accountId: _cacheManager.connectedAccountId,
        accountEmail: _cacheManager.connectedAccountEmail,
        transactions: cachedSnapshot.transactions,
        categories: cachedSnapshot.categories,
        settings: cachedSnapshot.settings,
        budgets: cachedSnapshot.budgets,
        cachedCurrency:
            cachedSnapshot.settings['currency'] ?? _cacheManager.selectedCurrency,
        lastSyncTime: cachedSnapshot.cachedAt,
        hasLoadedOnce: true,
        isFromCache: true,
        syncStatus: SyncStatus.syncing,
      );
    }

    return ExpenseDataState(
      spreadsheetId: cachedId,
      spreadsheetName:
          scopedConn?.spreadsheetName ?? _cacheManager.spreadsheetName,
      accountId: _cacheManager.connectedAccountId,
      accountEmail: _cacheManager.connectedAccountEmail,
      cachedCurrency: _cacheManager.selectedCurrency,
      lastSyncTime: _cacheManager.lastSyncTime,
    );
  }

  String _resolveAccountKey() {
    final account =
        _repository.account ?? ref.read(authControllerProvider).account;
    return account?.id ??
        account?.email ??
        state.accountId ??
        state.accountEmail ??
        _cacheManager.connectedAccountId ??
        _cacheManager.connectedAccountEmail ??
        'default';
  }

  Future<void> initialize() async {
    final String accountKey = _resolveAccountKey();
    final AccountSpreadsheetConnection? scopedConn =
        _cacheManager.getAccountConnection(accountKey);
    final String? latestId =
        scopedConn?.spreadsheetId ??
        await _repository.loadConnectionId() ??
        _cacheManager.spreadsheetId;

    if (_initializationStarted &&
        state.spreadsheetId == latestId &&
        state.hasLoadedOnce) {
      // Even when already initialized, trigger smart background refresh if stale.
      if (latestId != null && latestId.isNotEmpty) {
        final CachedFinancialSnapshot? cached = _cacheManager.getFinancialCache(
          accountKey,
          latestId,
        );
        if (cached == null || cached.isDashboardStale()) {
          unawaited(refresh(force: false));
        }
      }
      return;
    }

    _initializationStarted = true;
    state = state.copyWith(loading: true, clearError: true);
    try {
      final String? id = latestId;
      if (id != null && id.isNotEmpty) {
        _repository.setConnectionId(id);
        if (_cacheManager.spreadsheetId != id) {
          await _cacheManager.setSpreadsheetId(id);
        }
      }

      // Restore cached snapshot immediately if not already populated in build().
      CachedFinancialSnapshot? cachedSnapshot;
      if (id != null && id.isNotEmpty && !state.hasLoadedOnce) {
        cachedSnapshot = _cacheManager.getFinancialCache(accountKey, id);
      }

      state = state.copyWith(
        spreadsheetId: id,
        spreadsheetName:
            scopedConn?.spreadsheetName ?? _cacheManager.spreadsheetName,
        accountId: state.accountId ?? _cacheManager.connectedAccountId,
        accountEmail:
            state.accountEmail ?? _cacheManager.connectedAccountEmail,
        transactions: cachedSnapshot?.transactions,
        categories: cachedSnapshot?.categories,
        settings: cachedSnapshot?.settings,
        budgets: cachedSnapshot?.budgets,
        cachedCurrency:
            cachedSnapshot?.settings['currency'] ??
            _cacheManager.selectedCurrency,
        lastSyncTime: cachedSnapshot?.cachedAt ?? _cacheManager.lastSyncTime,
        initialized: true,
        hasLoadedOnce: id == null || id.isEmpty
            ? true
            : (cachedSnapshot != null || state.hasLoadedOnce),
        isFromCache: cachedSnapshot != null ? true : state.isFromCache,
        syncStatus: (id != null && id.isNotEmpty)
            ? SyncStatus.syncing
            : SyncStatus.idle,
      );

      if (id != null && id.isNotEmpty) {
        final bool shouldSync =
            cachedSnapshot == null || cachedSnapshot.isDashboardStale();
        if (shouldSync) {
          await _repositoryAuthRefresh();
        } else {
          // Cache is fresh within the configured 2-minute policy; run
          // lightweight background sync without blocking UI.
          unawaited(_repositoryAuthRefresh());
        }
      }
    } catch (error) {
      state = state.copyWith(
        initialized: true,
        syncStatus: SyncStatus.error,
        error: _message(error),
      );
    } finally {
      state = state.copyWith(loading: false);
    }
  }

  Future<void> _repositoryAuthRefresh() async {
    try {
      final authService = ref.read(googleAuthServiceProvider);
      await authService.initialize();
      var account =
          _repository.account ?? ref.read(authControllerProvider).account;
      account ??= await authService.restore();
      if (account != null) {
        await _cacheManager.setConnectedAccountId(account.id);
        await _cacheManager.setConnectedAccountEmail(account.email);
        state = state.copyWith(
          accountId: account.id,
          accountName: account.displayName,
          accountEmail: account.email,
        );
        await refresh();
      } else if (state.isConnected) {
        state = state.copyWith(
          loading: false,
          syncStatus: SyncStatus.error,
          error: 'Sign in to Google to sync your spreadsheet.',
        );
      }
    } catch (error) {
      if (state.isConnected) {
        final AppFailure failure = mapGoogleFailure(error);
        state = state.copyWith(
          loading: false,
          syncStatus:
              (failure.kind == AppFailureKind.network ||
                  failure.kind == AppFailureKind.timeout)
              ? SyncStatus.offline
              : SyncStatus.error,
          error: _message(error),
        );
      }
    }
  }

  /// Updates active spreadsheet connection when selected or created
  /// from [SpreadsheetSelectionScreen] and loads data (cache-first + remote sync).
  Future<void> onSpreadsheetSelected(
    String spreadsheetId, {
    String? spreadsheetName,
    String? accountName,
    String? accountEmail,
  }) async {
    _repository.setConnectionId(spreadsheetId);
    await _cacheManager.setSpreadsheetId(spreadsheetId);
    _initializationStarted = true;

    final String accountKey = _resolveAccountKey();
    final CachedFinancialSnapshot? cachedSnapshot =
        _cacheManager.getFinancialCache(accountKey, spreadsheetId);

    state = state.copyWith(
      spreadsheetId: spreadsheetId,
      spreadsheetName: spreadsheetName ?? _cacheManager.spreadsheetName,
      accountName: accountName ?? _repository.account?.displayName,
      accountEmail: accountEmail ?? _repository.account?.email,
      transactions:
          cachedSnapshot?.transactions ?? const <exp.ExpenseTransaction>[],
      categories: cachedSnapshot?.categories ?? const <ExpenseCategory>[],
      settings: cachedSnapshot?.settings ?? const <String, String>{},
      budgets: cachedSnapshot?.budgets ?? const <String, int>{},
      initialized: true,
      hasLoadedOnce: cachedSnapshot != null,
      isFromCache: cachedSnapshot != null,
      syncStatus: SyncStatus.syncing,
      clearError: true,
    );
    await refresh();
  }

  Future<void> connectNewWorkbook() async {
    await _runSaving(() async {
      final String id = await _repository.createWorkbook();
      await _cacheManager.setSpreadsheetId(id);
      final account = _repository.account;
      state = state.copyWith(
        spreadsheetId: id,
        accountId: account?.id,
        accountName: account?.displayName,
        accountEmail: account?.email,
        hasLoadedOnce: false,
        isFromCache: false,
        clearError: true,
      );
      await refresh();
    });
  }

  Future<void> connectExistingWorkbook(String value) async {
    await _runSaving(() async {
      await _repository.connectExisting(value);
      final String? id = _repository.spreadsheetId;
      await _cacheManager.setSpreadsheetId(id);
      final account = _repository.account;
      state = state.copyWith(
        spreadsheetId: id,
        accountId: account?.id,
        accountName: account?.displayName,
        accountEmail: account?.email,
        hasLoadedOnce: false,
        isFromCache: false,
        clearError: true,
      );
      await refresh();
    });
  }

  Future<void> refresh({bool force = true}) async {
    if (_isRefreshing) return;
    if (_repository.spreadsheetId == null && state.spreadsheetId != null) {
      _repository.setConnectionId(state.spreadsheetId);
      await _repository.loadConnectionId();
    }
    final String? id = _repository.spreadsheetId;
    if (id == null || id.isEmpty) return;

    final String accountKey = _resolveAccountKey();
    if (!force) {
      final CachedFinancialSnapshot? cached = _cacheManager.getFinancialCache(
        accountKey,
        id,
      );
      if (cached != null && !cached.isDashboardStale()) {
        state = state.copyWith(
          syncStatus: SyncStatus.synced,
          loading: false,
        );
        return;
      }
    }

    _isRefreshing = true;
    state = state.copyWith(
      loading: true,
      syncStatus: SyncStatus.syncing,
      clearError: true,
    );
    try {
      final ExpenseSnapshot snapshot = await _repository.loadSnapshot();
      final String? currencyFromSheet = snapshot.settings['currency'];
      if (currencyFromSheet != null && currencyFromSheet.isNotEmpty) {
        await _cacheManager.setSelectedCurrency(currencyFromSheet);
      }
      final DateTime now = ref.read(clockProvider)();
      await _cacheManager.setLastSyncTime(now);

      state = state.copyWith(
        transactions: snapshot.transactions,
        categories: snapshot.categories,
        settings: snapshot.settings,
        budgets: snapshot.budgets,
        cachedCurrency: currencyFromSheet ?? _cacheManager.selectedCurrency,
        lastSyncTime: now,
        loading: false,
        hasLoadedOnce: true,
        isFromCache: false,
        syncStatus: SyncStatus.synced,
        clearError: true,
      );

      await _persistFinancialCache(now: now);
    } catch (error) {
      if (error is AuthPermissionRevoked || error is AuthTokenExpired) {
        try {
          await ref
              .read(authControllerProvider.notifier)
              .handleRevokedAuthorization(error as AuthFailure);
        } catch (_) {}
      }
      final AppFailure failure = mapGoogleFailure(error);
      if (failure.kind == AppFailureKind.missing) {
        final AccountSpreadsheetConnection? existing = _cacheManager
            .getAccountConnection(accountKey);
        if (existing != null) {
          await _cacheManager.saveAccountConnection(
            existing.copyWith(
              connectionStatus: 'missing',
              lastValidatedAt: ref.read(clockProvider)().toUtc(),
            ),
          );
        } else {
          await _cacheManager.clearSpreadsheetConnectionOnly();
        }
        _repository.setConnectionId(null);
        state = state.copyWith(
          loading: false,
          clearSpreadsheetId: true,
          syncStatus: SyncStatus.error,
          error: _message(error),
        );
        return;
      }
      // Preserve cached / previously loaded financial data on network failure!
      state = state.copyWith(
        loading: false,
        syncStatus:
            (failure.kind == AppFailureKind.network ||
                failure.kind == AppFailureKind.timeout)
            ? SyncStatus.offline
            : SyncStatus.error,
        error: _message(error),
      );
    } finally {
      _isRefreshing = false;
    }
  }

  Future<void> _persistFinancialCache({DateTime? now}) async {
    final String? id = state.spreadsheetId;
    if (id == null || id.isEmpty) return;
    final String accountKey = _resolveAccountKey();
    final DateTime stamp = now ?? ref.read(clockProvider)();

    if (_cacheManager.sessionStatus == 'active' ||
        (_cacheManager.authenticatedAccountId?.isNotEmpty ?? false)) {
      await _cacheManager.recordActivity(stamp);
    }

    await _cacheManager.saveFinancialCache(
      CachedFinancialSnapshot(
        spreadsheetId: id,
        accountId: accountKey,
        transactions: state.transactions,
        categories: state.categories,
        settings: state.settings,
        budgets: state.budgets,
        cachedAt: stamp,
        transactionsSyncedAt: stamp,
        categoriesSyncedAt: stamp,
        summarySyncedAt: stamp,
      ),
    );

    final AccountSpreadsheetConnection? existingConn =
        _cacheManager.getAccountConnection(accountKey);
    if (existingConn != null && existingConn.spreadsheetId == id) {
      await _cacheManager.saveAccountConnection(
        existingConn.copyWith(lastSyncedAt: stamp.toUtc()),
      );
    }
  }

  /// Synchronizes an externally saved transaction (e.g. from TransactionsController)
  /// immediately into state + local cache, then refreshes in background.
  void syncExternalTransaction(v4.TransactionModel item, {bool isEdit = false}) {
    final exp.ExpenseTransaction mapped = _toExpenseTransaction(item);
    final List<exp.ExpenseTransaction> updated = isEdit
        ? <exp.ExpenseTransaction>[
            for (final existing in state.transactions)
              existing.id == mapped.id ? mapped : existing,
          ]
        : <exp.ExpenseTransaction>[mapped, ...state.transactions];
    state = state.copyWith(
      transactions: updated,
      hasLoadedOnce: true,
      isFromCache: false,
      syncStatus: SyncStatus.synced,
      clearError: true,
    );
    unawaited(_persistFinancialCache());
    if (state.isConnected) {
      unawaited(refresh().catchError((_) {}));
    }
  }

  void syncExternalTransactionDeleted(String transactionId) {
    state = state.copyWith(
      transactions: state.transactions
          .where((t) => t.id != transactionId)
          .toList(growable: false),
      syncStatus: SyncStatus.synced,
    );
    unawaited(_persistFinancialCache());
    if (state.isConnected) {
      unawaited(refresh().catchError((_) {}));
    }
  }

  void syncExternalCategoryAdded(CategoryModel category) {
    final ExpenseCategory mapped = ExpenseCategory(
      id: category.id,
      name: category.name,
      type: category.type,
      isActive: category.isActive,
      monthlyBudgetMinor: category.monthlyBudgetMinor,
    );
    if (state.categories.any((c) => c.id == mapped.id)) return;
    state = state.copyWith(
      categories: <ExpenseCategory>[...state.categories, mapped],
    );
    unawaited(_persistFinancialCache());
  }

  static exp.ExpenseTransaction _toExpenseTransaction(v4.TransactionModel item) {
    final List<String> d = item.date.split('-');
    final List<String> t = item.time.split(':');
    final DateTime dt = DateTime(
      d.isNotEmpty
          ? (int.tryParse(d[0]) ?? DateTime.now().year)
          : DateTime.now().year,
      d.length > 1
          ? (int.tryParse(d[1]) ?? DateTime.now().month)
          : DateTime.now().month,
      d.length > 2
          ? (int.tryParse(d[2]) ?? DateTime.now().day)
          : DateTime.now().day,
      t.isNotEmpty ? (int.tryParse(t[0]) ?? 0) : 0,
      t.length > 1 ? (int.tryParse(t[1]) ?? 0) : 0,
    );
    return exp.ExpenseTransaction(
      id: item.transactionId,
      type: item.type == v4.TransactionType.income
          ? exp.TransactionType.income
          : exp.TransactionType.expense,
      title: item.title,
      amountMinor: item.amountMinor,
      categoryId: item.categoryId,
      categoryName: item.categoryName,
      occurredAt: dt,
      paymentMethod: item.paymentMethod,
      notes: item.notes,
      updatedAt: item.updatedAt,
    );
  }

  Future<void> addTransaction({
    required exp.TransactionType type,
    required String title,
    required int amountMinor,
    required ExpenseCategory category,
    required DateTime occurredAt,
    String paymentMethod = '',
    String notes = '',
  }) async {
    await _runSaving(() async {
      final item = await _repository.addTransaction(
        type: type,
        title: title,
        amountMinor: amountMinor,
        category: category,
        occurredAt: occurredAt,
        paymentMethod: paymentMethod,
        notes: notes,
      );
      state = state.copyWith(
        transactions: <exp.ExpenseTransaction>[item, ...state.transactions],
        hasLoadedOnce: true,
        isFromCache: false,
        syncStatus: SyncStatus.synced,
      );
      await _persistFinancialCache();
    });
  }

  Future<void> updateTransaction(exp.ExpenseTransaction item) async {
    await _runSaving(() async {
      final updated = await _repository.updateTransaction(item);
      state = state.copyWith(
        transactions: <exp.ExpenseTransaction>[
          for (final current in state.transactions)
            current.id == updated.id ? updated : current,
        ],
        syncStatus: SyncStatus.synced,
      );
      await _persistFinancialCache();
    });
  }

  Future<void> deleteTransaction(String id) async {
    final item = state.transactions
        .where((transaction) => transaction.id == id)
        .firstOrNull;
    if (item == null) {
      throw StateError('Transaction is not loaded. Refresh and try again.');
    }
    await _runSaving(() async {
      await _repository.deleteTransaction(
        id,
        expectedUpdatedAt: item.updatedAt,
      );
      state = state.copyWith(
        transactions: state.transactions
            .where((transaction) => transaction.id != id)
            .toList(growable: false),
        syncStatus: SyncStatus.synced,
      );
      await _persistFinancialCache();
    });
  }

  Future<void> addCategory(ExpenseCategory category) async {
    await _runSaving(() async {
      await _repository.addCategory(category);
      state = state.copyWith(
        categories: <ExpenseCategory>[...state.categories, category],
        syncStatus: SyncStatus.synced,
      );
      await _persistFinancialCache();
    });
  }

  Future<void> updateCategory(ExpenseCategory category) async {
    await _runSaving(() async {
      await _repository.updateCategory(category);
      state = state.copyWith(
        categories: <ExpenseCategory>[
          for (final current in state.categories)
            current.id == category.id ? category : current,
        ],
        syncStatus: SyncStatus.synced,
      );
      await _persistFinancialCache();
    });
  }

  Future<void> setSalary(int amountMinor) async {
    await _runSaving(() async {
      await _repository.setSalary(amountMinor);
      state = state.copyWith(
        settings: <String, String>{
          ...state.settings,
          'salaryMinor': '$amountMinor',
        },
        syncStatus: SyncStatus.synced,
      );
      await _persistFinancialCache();
    });
  }

  Future<void> setBudget(
    String month,
    String categoryId,
    int amountMinor,
  ) async {
    await _runSaving(() async {
      await _repository.setBudget(month, categoryId, amountMinor);
      state = state.copyWith(
        budgets: <String, int>{
          ...state.budgets,
          '$month|$categoryId': amountMinor,
        },
        syncStatus: SyncStatus.synced,
      );
      await _persistFinancialCache();
    });
  }

  Future<void> disconnect() async {
    state = state.copyWith(loading: true, clearError: true);
    try {
      final String accountKey = _resolveAccountKey();
      final String? email = state.accountEmail ?? _cacheManager.connectedAccountEmail;
      await _repository.disconnect();
      await _cacheManager.clearAccountData(accountKey);
      if (email != null && email.isNotEmpty) {
        await _cacheManager.clearAccountData(email);
      }
      await _cacheManager.clearConnection();
      await ref.read(googleAuthServiceProvider).signOut();
      state = const ExpenseDataState(
        initialized: true,
        hasLoadedOnce: true,
        syncStatus: SyncStatus.idle,
      );
    } catch (error) {
      state = state.copyWith(loading: false, error: _message(error));
      rethrow;
    }
  }

  Future<void> _runSaving(Future<void> Function() action) async {
    state = state.copyWith(saving: true, clearError: true);
    try {
      await action();
      state = state.copyWith(saving: false, clearError: true);
    } catch (error) {
      state = state.copyWith(saving: false, error: _message(error));
      rethrow;
    }
  }

  String _message(Object error) {
    final String value = error.toString();
    if (value.contains('GOOGLE_SERVER_CLIENT_ID')) {
      return 'Google sign-in is not configured. Add your OAuth web client ID and Android signing SHA-1, then try again.';
    }
    if (value.contains('PlatformException') ||
        value.contains('MissingPluginException')) {
      return 'Google sign-in is unavailable. Check the Android OAuth setup and retry.';
    }
    return value
        .replaceFirst('Exception: ', '')
        .replaceFirst('Bad state: ', '');
  }
}
