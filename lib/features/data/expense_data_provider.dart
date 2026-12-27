import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../core/errors/app_failure.dart';
import '../../core/errors/auth_failure.dart';
import '../../core/storage/cache_config.dart';
import '../../core/storage/cache_manager.dart';
import '../../core/utils/category_visuals.dart';
import '../../core/utils/sharing_calculator.dart';
import '../../core/utils/transaction_deduplicator.dart';
import '../../models/category_model.dart';
import '../../models/expense_allocation_model.dart';
import '../../models/expense_category.dart';
import '../../models/expense_transaction.dart' as exp;
import '../../models/person_model.dart';
import '../../models/repayment_model.dart';
import '../../models/repayment_payment_model.dart';
import '../../models/settlement_model.dart';
import '../../models/transaction_model.dart' as v4;
import '../../repositories/category_repository.dart';
import '../../repositories/expense_repository.dart';
import '../../repositories/expense_repository_v4.dart';
import '../../repositories/settings_repository.dart';
import '../../repositories/sheets_repositories.dart';
import '../../services/connectivity_monitor.dart';
import '../../services/google_sheets_service.dart';
import '../../services/offline_sync_queue.dart';
import '../authentication/auth_controller.dart'
    show authControllerProvider, googleAuthServiceProvider;
import 'spreadsheet_connection_provider.dart';

export '../authentication/auth_controller.dart' show googleAuthServiceProvider;

enum SyncStatus { idle, loadingCache, syncing, synced, offline, error }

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

/// Memoized sharing & settlement balances computed from deduplicated expenses,
/// explicit expense allocations, settlement records, and people profiles.
final Provider<SharingDashboardSummary> sharingSummaryProvider =
    Provider<SharingDashboardSummary>((Ref ref) {
      final List<exp.ExpenseTransaction> transactions = ref.watch(
        expenseDataProvider.select((ExpenseDataState s) => s.transactions),
      );
      final List<ExpenseAllocationModel> allocations = ref.watch(
        expenseDataProvider.select((ExpenseDataState s) => s.allocations),
      );
      final List<SettlementModel> settlements = ref.watch(
        expenseDataProvider.select((ExpenseDataState s) => s.settlements),
      );
      final List<PersonModel> people = ref.watch(
        expenseDataProvider.select((ExpenseDataState s) => s.people),
      );
      final List<RepaymentModel> repayments = ref.watch(
        expenseDataProvider.select((ExpenseDataState s) => s.repayments),
      );
      final List<RepaymentPaymentModel> repaymentPayments = ref.watch(
        expenseDataProvider.select((ExpenseDataState s) => s.repaymentPayments),
      );
      return SharingCalculator.calculateBalances(
        transactions: transactions,
        allocations: allocations,
        settlements: settlements,
        people: people,
        repayments: repayments,
        repaymentPayments: repaymentPayments,
      );
    });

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
    this.spreadsheetOwner,
    this.isAppCreatedSpreadsheet = false,
    this.schemaVersion = 1,
    this.accountId,
    this.accountName,
    this.accountEmail,
    this.transactions = const <exp.ExpenseTransaction>[],
    this.categories = const <ExpenseCategory>[],
    this.settings = const <String, String>{},
    this.budgets = const <String, int>{},
    this.people = const <PersonModel>[],
    this.allocations = const <ExpenseAllocationModel>[],
    this.settlements = const <SettlementModel>[],
    this.repayments = const <RepaymentModel>[],
    this.repaymentPayments = const <RepaymentPaymentModel>[],
    this.recentCategoryIds = const <String>[],
    this.recentPersonIds = const <String>[],
    this.lastSyncTime,
    this.cachedCurrency,
    this.error,
    this.failure,
    this.pendingSyncTransactionIds = const <String>{},
  });

  final bool initialized;
  final bool hasLoadedOnce;
  final bool isFromCache;
  final bool loading;
  final bool saving;
  final SyncStatus syncStatus;
  final String? spreadsheetId;
  final String? spreadsheetName;
  final String? spreadsheetOwner;
  final bool isAppCreatedSpreadsheet;
  final int schemaVersion;
  final String? accountId;
  final String? accountName;
  final String? accountEmail;
  final List<exp.ExpenseTransaction> transactions;
  final List<ExpenseCategory> categories;
  final Map<String, String> settings;
  final Map<String, int> budgets;
  final List<PersonModel> people;
  final List<ExpenseAllocationModel> allocations;
  final List<SettlementModel> settlements;
  final List<RepaymentModel> repayments;
  final List<RepaymentPaymentModel> repaymentPayments;
  final List<String> recentCategoryIds;
  final List<String> recentPersonIds;
  final DateTime? lastSyncTime;
  final String? cachedCurrency;
  final String? error;
  final AppFailure? failure;
  final Set<String> pendingSyncTransactionIds;

  int get pendingSyncCount => pendingSyncTransactionIds.length;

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

  int get monthlyBudgetMinor {
    final int? minor = int.tryParse(settings['monthlyBudgetMinor'] ?? '');
    if (minor != null) return minor;
    final int? whole = int.tryParse(settings['monthlyBudget'] ?? '');
    return whole != null ? whole * 100 : 0;
  }

  String get setupMonth => settings['setupMonth'] ?? '';

  String get displayName {
    final String profileName = (settings['profile_name'] ?? '').trim();
    if (profileName.isNotEmpty) return profileName;
    final String legacyName = (settings['displayName'] ?? '').trim();
    if (legacyName.isNotEmpty) return legacyName;
    return (accountName ?? '').trim();
  }

  String get currency {
    final String code = (settings['currency'] ?? cachedCurrency ?? 'INR')
        .trim();
    return code.isEmpty ? 'INR' : code.toUpperCase();
  }

  /// Saved people isolated to the current workbook/account (excludes `'Me'`,
  /// which UI dropdowns always include first as the default).
  List<String> get savedPeople {
    final Map<String, String> byLower = <String, String>{};
    void addCandidate(String raw) {
      final String clean = raw.trim();
      if (clean.isEmpty) return;
      final String lower = clean.toLowerCase();
      if (lower == 'me') return;
      byLower.putIfAbsent(lower, () => clean);
    }

    final String rawJson = (settings['saved_people'] ?? '').trim();
    if (rawJson.isNotEmpty) {
      try {
        final Object? decoded = jsonDecode(rawJson);
        if (decoded is List<dynamic>) {
          for (final dynamic entry in decoded) {
            if (entry is String) addCandidate(entry);
          }
        }
      } catch (_) {}
    }

    for (final PersonModel p in people) {
      if (p.isActive && !p.isSelf) addCandidate(p.name);
    }

    for (final exp.ExpenseTransaction tx in transactions) {
      addCandidate(tx.paidBy);
      for (final String part in tx.paidFor.split(',')) {
        addCandidate(part);
      }
    }

    final List<String> sorted = byLower.values.toList(
      growable: false,
    )..sort((String a, String b) => a.toLowerCase().compareTo(b.toLowerCase()));
    return sorted;
  }

  /// Active external people excluding `'Me'`.
  List<PersonModel> get activePeople => people
      .where((PersonModel p) => p.isActive && !p.isSelf)
      .toList(growable: false);

  Map<String, String> get categoryIconKeys {
    final String raw = (settings['category_icons'] ?? '').trim();
    if (raw.isEmpty) return const <String, String>{};
    try {
      final Object? decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        return <String, String>{
          for (final MapEntry<String, dynamic> e in decoded.entries)
            if (e.value is String && '${e.value}'.trim().isNotEmpty)
              e.key: '${e.value}'.trim(),
        };
      }
    } catch (_) {}
    return const <String, String>{};
  }

  Map<String, int> get categoryColorIndices {
    final String raw = (settings['category_colors'] ?? '').trim();
    if (raw.isEmpty) return const <String, int>{};
    try {
      final Object? decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        return <String, int>{
          for (final MapEntry<String, dynamic> e in decoded.entries)
            if (e.value is num) e.key: (e.value as num).toInt(),
        };
      }
    } catch (_) {}
    return const <String, int>{};
  }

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
    String? spreadsheetOwner,
    bool? isAppCreatedSpreadsheet,
    int? schemaVersion,
    String? accountId,
    String? accountName,
    String? accountEmail,
    List<exp.ExpenseTransaction>? transactions,
    List<ExpenseCategory>? categories,
    Map<String, String>? settings,
    Map<String, int>? budgets,
    List<PersonModel>? people,
    List<ExpenseAllocationModel>? allocations,
    List<SettlementModel>? settlements,
    List<RepaymentModel>? repayments,
    List<RepaymentPaymentModel>? repaymentPayments,
    List<String>? recentCategoryIds,
    List<String>? recentPersonIds,
    DateTime? lastSyncTime,
    String? cachedCurrency,
    String? error,
    AppFailure? failure,
    Set<String>? pendingSyncTransactionIds,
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
    spreadsheetOwner: clearSpreadsheetId
        ? null
        : spreadsheetOwner ?? this.spreadsheetOwner,
    isAppCreatedSpreadsheet: clearSpreadsheetId
        ? false
        : isAppCreatedSpreadsheet ?? this.isAppCreatedSpreadsheet,
    schemaVersion: clearSpreadsheetId ? 1 : schemaVersion ?? this.schemaVersion,
    accountId: clearAccount ? null : accountId ?? this.accountId,
    accountName: clearAccount ? null : accountName ?? this.accountName,
    accountEmail: clearAccount ? null : accountEmail ?? this.accountEmail,
    transactions: transactions ?? this.transactions,
    categories: categories ?? this.categories,
    settings: settings ?? this.settings,
    budgets: budgets ?? this.budgets,
    people: people ?? this.people,
    allocations: allocations ?? this.allocations,
    settlements: settlements ?? this.settlements,
    repayments: repayments ?? this.repayments,
    repaymentPayments: repaymentPayments ?? this.repaymentPayments,
    recentCategoryIds: recentCategoryIds ?? this.recentCategoryIds,
    recentPersonIds: recentPersonIds ?? this.recentPersonIds,
    lastSyncTime: clearLastSync ? null : lastSyncTime ?? this.lastSyncTime,
    cachedCurrency: cachedCurrency ?? this.cachedCurrency,
    error: clearError ? null : error ?? this.error,
    failure: clearError ? null : failure ?? this.failure,
    pendingSyncTransactionIds:
        pendingSyncTransactionIds ?? this.pendingSyncTransactionIds,
  );
}

class ExpenseDataController extends Notifier<ExpenseDataState> {
  late ExpenseRepository _repository;
  late CacheManager _cacheManager;
  late ConnectivityMonitor _connectivityMonitor;
  late OfflineSyncQueueService _syncQueue;
  bool _initializationStarted = false;
  bool _isRefreshing = false;
  Future<void>? _inFlightInit;
  Future<void>? _inFlightRefresh;
  int _mutationSeq = 0;
  final Map<String, exp.ExpenseTransaction> _pendingUpsertsById =
      <String, exp.ExpenseTransaction>{};
  final Set<String> _pendingDeletedIds = <String>{};
  final Set<String> _deletingTransactionIds = <String>{};
  final Set<String> _inFlightRepaymentIds = <String>{};
  final Set<String> _seededProfileKeys = <String>{};
  bool _needsFollowUpRefresh = false;

  @override
  ExpenseDataState build() {
    _repository = ref.watch(expenseRepositoryProvider);
    _cacheManager = ref.watch(cacheManagerProvider);
    _connectivityMonitor = ref.watch(connectivityMonitorProvider);
    _syncQueue = ref.watch(offlineSyncQueueProvider);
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

    final Set<String> startupPendingIds = cachedAccountKey != null
        ? _syncQueue.pendingTransactionIds(cachedAccountKey)
        : const <String>{};

    if (cachedSnapshot != null) {
      return ExpenseDataState(
        spreadsheetId: cachedId,
        spreadsheetName:
            scopedConn?.spreadsheetName ?? _cacheManager.spreadsheetName,
        spreadsheetOwner: scopedConn?.ownerName,
        isAppCreatedSpreadsheet: scopedConn?.isAppCreated ?? false,
        schemaVersion: scopedConn?.schemaVersion ?? _cacheManager.schemaVersion,
        accountId: _cacheManager.connectedAccountId,
        accountName: _cacheManager.accountDisplayName,
        accountEmail: _cacheManager.connectedAccountEmail,
        transactions: deduplicateExpenseTransactions(
          cachedSnapshot.transactions,
        ),
        categories: cachedSnapshot.categories,
        settings: cachedSnapshot.settings,
        budgets: cachedSnapshot.budgets,
        people: _mergePeopleWithLegacy(
          cachedSnapshot.people,
          cachedSnapshot.settings,
          cachedSnapshot.transactions,
        ),
        allocations: cachedSnapshot.allocations,
        settlements: cachedSnapshot.settlements,
        repayments: cachedSnapshot.repayments,
        repaymentPayments: cachedSnapshot.repaymentPayments,
        recentCategoryIds: _deriveRecentCategoryIds(
          cachedSnapshot.transactions,
        ),
        cachedCurrency:
            cachedSnapshot.settings['currency'] ??
            _cacheManager.selectedCurrency,
        lastSyncTime: cachedSnapshot.cachedAt,
        hasLoadedOnce: true,
        isFromCache: true,
        syncStatus: SyncStatus.syncing,
        pendingSyncTransactionIds: startupPendingIds,
      );
    }

    return ExpenseDataState(
      spreadsheetId: cachedId,
      spreadsheetName:
          scopedConn?.spreadsheetName ?? _cacheManager.spreadsheetName,
      spreadsheetOwner: scopedConn?.ownerName,
      isAppCreatedSpreadsheet: scopedConn?.isAppCreated ?? false,
      schemaVersion: scopedConn?.schemaVersion ?? _cacheManager.schemaVersion,
      accountId: _cacheManager.connectedAccountId,
      accountName: _cacheManager.accountDisplayName,
      accountEmail: _cacheManager.connectedAccountEmail,
      cachedCurrency: _cacheManager.selectedCurrency,
      lastSyncTime: _cacheManager.lastSyncTime,
      pendingSyncTransactionIds: startupPendingIds,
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

  Future<void> initialize() {
    final Future<void>? activeInit = _inFlightInit;
    if (activeInit != null) return activeInit;
    final Future<void> run = _performInitialize();
    _inFlightInit = run;
    return run.whenComplete(() {
      if (identical(_inFlightInit, run)) {
        _inFlightInit = null;
      }
    });
  }

  Future<void> _performInitialize() async {
    final String accountKey = _resolveAccountKey();
    final AccountSpreadsheetConnection? scopedConn = _cacheManager
        .getAccountConnection(accountKey);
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
        accountEmail: state.accountEmail ?? _cacheManager.connectedAccountEmail,
        transactions: cachedSnapshot != null
            ? deduplicateExpenseTransactions(cachedSnapshot.transactions)
            : null,
        categories: cachedSnapshot?.categories,
        settings: cachedSnapshot?.settings,
        budgets: cachedSnapshot?.budgets,
        people: cachedSnapshot != null
            ? _mergePeopleWithLegacy(
                cachedSnapshot.people,
                cachedSnapshot.settings,
                cachedSnapshot.transactions,
              )
            : null,
        allocations: cachedSnapshot?.allocations,
        settlements: cachedSnapshot?.settlements,
        repayments: cachedSnapshot?.repayments,
        repaymentPayments: cachedSnapshot?.repaymentPayments,
        recentCategoryIds: cachedSnapshot != null
            ? _deriveRecentCategoryIds(cachedSnapshot.transactions)
            : null,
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
          await _repositoryAuthRefresh(forceRefresh: true);
        } else {
          // Cache is fresh within the configured 2-minute policy; resolve
          // account metadata without forcing a redundant network fetch.
          unawaited(_repositoryAuthRefresh(forceRefresh: false));
        }
      }
    } catch (error) {
      state = state.copyWith(
        initialized: true,
        syncStatus: SyncStatus.error,
        failure: mapGoogleFailure(error),
        error: _message(error),
      );
    } finally {
      state = state.copyWith(loading: false);
    }
  }

  Future<void> _repositoryAuthRefresh({bool forceRefresh = true}) async {
    try {
      final authService = ref.read(googleAuthServiceProvider);
      await authService.initialize();
      // AuthController owns the single startup restore attempt. This data
      // controller runs only after routing reaches an authenticated screen;
      // asking Google Sign-In to restore again can reopen Credential Manager.
      final account =
          _repository.account ?? ref.read(authControllerProvider).account;
      if (account != null) {
        await _cacheManager.setConnectedAccountId(account.id);
        await _cacheManager.setConnectedAccountEmail(account.email);
        state = state.copyWith(
          accountId: account.id,
          accountName: account.displayName,
          accountEmail: account.email,
        );
        await refresh(force: forceRefresh);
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
        final bool offline =
            failure.kind == AppFailureKind.network ||
            failure.kind == AppFailureKind.timeout;
        if (offline) {
          _watchConnectivityForRetry();
        }
        state = state.copyWith(
          loading: false,
          syncStatus: offline ? SyncStatus.offline : SyncStatus.error,
          failure: failure,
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
    _pendingUpsertsById.clear();
    _pendingDeletedIds.clear();
    _needsFollowUpRefresh = false;

    final String accountKey = _resolveAccountKey();
    final AccountSpreadsheetConnection? conn = _cacheManager
        .getAccountConnection(accountKey);
    final CachedFinancialSnapshot? cachedSnapshot = _cacheManager
        .getFinancialCache(accountKey, spreadsheetId);

    state = state.copyWith(
      spreadsheetId: spreadsheetId,
      spreadsheetName: spreadsheetName ?? _cacheManager.spreadsheetName,
      spreadsheetOwner: conn?.ownerName,
      isAppCreatedSpreadsheet: conn?.isAppCreated ?? false,
      schemaVersion: conn?.schemaVersion ?? _cacheManager.schemaVersion,
      accountName: accountName ?? _repository.account?.displayName,
      accountEmail: accountEmail ?? _repository.account?.email,
      transactions: cachedSnapshot != null
          ? deduplicateExpenseTransactions(cachedSnapshot.transactions)
          : const <exp.ExpenseTransaction>[],
      categories: cachedSnapshot?.categories ?? const <ExpenseCategory>[],
      settings: cachedSnapshot?.settings ?? const <String, String>{},
      budgets: cachedSnapshot?.budgets ?? const <String, int>{},
      people: cachedSnapshot != null
          ? _mergePeopleWithLegacy(
              cachedSnapshot.people,
              cachedSnapshot.settings,
              cachedSnapshot.transactions,
            )
          : const <PersonModel>[],
      allocations:
          cachedSnapshot?.allocations ?? const <ExpenseAllocationModel>[],
      settlements: cachedSnapshot?.settlements ?? const <SettlementModel>[],
      repayments: cachedSnapshot?.repayments ?? const <RepaymentModel>[],
      repaymentPayments:
          cachedSnapshot?.repaymentPayments ?? const <RepaymentPaymentModel>[],
      recentCategoryIds: cachedSnapshot != null
          ? _deriveRecentCategoryIds(cachedSnapshot.transactions)
          : const <String>[],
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

  Future<void> refresh({bool force = true}) {
    final Future<void>? active = _inFlightRefresh;
    if (active != null) return active;
    final Future<void> run = _performRefresh(force: force);
    _inFlightRefresh = run;
    return run.whenComplete(() {
      if (identical(_inFlightRefresh, run)) {
        _inFlightRefresh = null;
      }
    });
  }

  Future<void> _performRefresh({bool force = true}) async {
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
        state = state.copyWith(syncStatus: SyncStatus.synced, loading: false);
        return;
      }
    }

    _isRefreshing = true;
    final int seqAtStart = _mutationSeq;
    bool triggerFollowUpRefresh = false;
    state = state.copyWith(
      loading: true,
      syncStatus: SyncStatus.syncing,
      clearError: true,
    );
    try {
      if (_syncQueue.loadQueue(accountKey).isNotEmpty) {
        await _syncQueue.flush(
          accountKey,
          ref.read(sheetsExpenseRepositoryProvider),
        );
      }
      final ExpenseSnapshot snapshot = await _repository.loadSnapshot();
      final String? currencyFromSheet = snapshot.settings['currency'];
      if (currencyFromSheet != null && currencyFromSheet.isNotEmpty) {
        await _cacheManager.setSelectedCurrency(currencyFromSheet);
      }
      final DateTime now = ref.read(clockProvider)();
      await _cacheManager.setLastSyncTime(now);

      List<exp.ExpenseTransaction> syncedTransactions =
          deduplicateExpenseTransactions(snapshot.transactions);
      if (_mutationSeq != seqAtStart) {
        if (_pendingDeletedIds.isNotEmpty) {
          syncedTransactions = syncedTransactions
              .where(
                (exp.ExpenseTransaction t) =>
                    !_pendingDeletedIds.contains(t.id.trim()),
              )
              .toList(growable: false);
        }
        for (final exp.ExpenseTransaction pending
            in _pendingUpsertsById.values) {
          syncedTransactions = upsertExpenseTransaction(
            syncedTransactions,
            pending,
          );
        }
        triggerFollowUpRefresh = _needsFollowUpRefresh;
      } else {
        _pendingUpsertsById.clear();
        _pendingDeletedIds.clear();
      }
      _needsFollowUpRefresh = false;

      Map<String, String> resolvedSettings = <String, String>{
        ...snapshot.settings,
      };
      final String existingSheetName =
          (resolvedSettings['profile_name'] ?? '').trim().isNotEmpty
          ? resolvedSettings['profile_name']!.trim()
          : (resolvedSettings['displayName'] ?? '').trim();
      final String googleAccountName =
          (_repository.account?.displayName ??
                  ref.read(authControllerProvider).account?.displayName ??
                  state.accountName ??
                  '')
              .trim();
      if (existingSheetName.isEmpty &&
          googleAccountName.isNotEmpty &&
          _seededProfileKeys.add('$accountKey::$id')) {
        try {
          await _repository.upsertSettings(<String, Object?>{
            'profile_name': googleAccountName,
            'displayName': googleAccountName,
          });
          resolvedSettings['profile_name'] = googleAccountName;
          resolvedSettings['displayName'] = googleAccountName;
        } catch (_) {
          // Allow another retry later if offline or temporary failure occurred.
          _seededProfileKeys.remove('$accountKey::$id');
        }
      }

      _hydrateCategoryVisuals(resolvedSettings);
      final List<PersonModel> mergedPeople = _mergePeopleWithLegacy(
        snapshot.people,
        resolvedSettings,
        syncedTransactions,
      );
      final List<OfflineQueuedOperation> remainingOps = _syncQueue.loadQueue(
        accountKey,
      );
      final Set<String> remainingPendingIds = remainingOps
          .map(
            (OfflineQueuedOperation op) => op.transaction.transactionId.trim(),
          )
          .where((String s) => s.isNotEmpty)
          .toSet();
      for (final OfflineQueuedOperation pending in remainingOps) {
        syncedTransactions = upsertExpenseTransaction(
          syncedTransactions,
          _toExpenseTransaction(pending.transaction),
        );
      }
      state = state.copyWith(
        transactions: syncedTransactions,
        categories: snapshot.categories,
        settings: resolvedSettings,
        budgets: snapshot.budgets,
        people: mergedPeople,
        allocations: snapshot.allocations,
        settlements: snapshot.settlements,
        repayments: snapshot.repayments,
        repaymentPayments: snapshot.repaymentPayments,
        recentCategoryIds: _deriveRecentCategoryIds(syncedTransactions),
        cachedCurrency: currencyFromSheet ?? _cacheManager.selectedCurrency,
        lastSyncTime: now,
        loading: false,
        hasLoadedOnce: true,
        isFromCache: false,
        syncStatus: remainingPendingIds.isEmpty
            ? SyncStatus.synced
            : SyncStatus.offline,
        pendingSyncTransactionIds: remainingPendingIds,
        clearError: true,
      );
      _connectivityMonitor.stop();

      await _persistFinancialCache(now: now);
      ref.read(googleAuthServiceProvider).recordSheetsDiagnostics(ok: true);
    } catch (error) {
      _needsFollowUpRefresh = false;
      ref
          .read(googleAuthServiceProvider)
          .recordSheetsDiagnostics(ok: false, error: error);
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
          failure: failure,
          error: _message(error),
        );
        return;
      }
      // Preserve cached / previously loaded financial data on network failure!
      final bool offline =
          failure.kind == AppFailureKind.network ||
          failure.kind == AppFailureKind.timeout;
      if (offline) {
        _watchConnectivityForRetry();
      }
      state = state.copyWith(
        loading: false,
        syncStatus: offline ? SyncStatus.offline : SyncStatus.error,
        failure: failure,
        error: _message(error),
      );
    } finally {
      _isRefreshing = false;
      if (triggerFollowUpRefresh && state.isConnected) {
        unawaited(
          Future<void>.microtask(() => refresh(force: true).catchError((_) {})),
        );
      }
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
        people: state.people,
        allocations: state.allocations,
        settlements: state.settlements,
        repayments: state.repayments,
        repaymentPayments: state.repaymentPayments,
        cachedAt: stamp,
        transactionsSyncedAt: stamp,
        categoriesSyncedAt: stamp,
        summarySyncedAt: stamp,
      ),
    );

    final AccountSpreadsheetConnection? existingConn = _cacheManager
        .getAccountConnection(accountKey);
    if (existingConn != null && existingConn.spreadsheetId == id) {
      await _cacheManager.saveAccountConnection(
        existingConn.copyWith(lastSyncedAt: stamp.toUtc()),
      );
    }
  }

  /// Queues a locally created/edited transaction for cloud sync when offline,
  /// updating local state and cache without claiming remote confirmation yet.
  Future<void> queueOfflineTransaction(
    v4.TransactionModel item, {
    required bool isEdit,
  }) async {
    _mutationSeq++;
    final String accountKey = _resolveAccountKey();
    final exp.ExpenseTransaction mapped = _toExpenseTransaction(item);
    final String cleanId = mapped.id.trim();
    await _syncQueue.enqueue(
      accountKey,
      OfflineQueuedOperation(
        kind: isEdit
            ? OfflineSyncOpKind.updateTransaction
            : OfflineSyncOpKind.addTransaction,
        transaction: item,
        queuedAtIso: ref.read(clockProvider)().toUtc().toIso8601String(),
      ),
    );
    if (_isRefreshing && cleanId.isNotEmpty) {
      _pendingDeletedIds.remove(cleanId);
      _pendingUpsertsById[cleanId] = mapped;
    }
    final List<exp.ExpenseTransaction> updated = upsertExpenseTransaction(
      state.transactions,
      mapped,
      prependIfNew: !isEdit,
    );
    final Set<String> pendingIds = _syncQueue.pendingTransactionIds(accountKey);
    state = state.copyWith(
      transactions: updated,
      pendingSyncTransactionIds: pendingIds,
      hasLoadedOnce: true,
      isFromCache: true,
      syncStatus: SyncStatus.offline,
      clearError: true,
    );
    _watchConnectivityForRetry();
    await _persistFinancialCache();
  }

  /// Synchronizes an externally saved transaction (e.g. from TransactionsController)
  /// immediately into state + local cache, then refreshes in background.
  void syncExternalTransaction(
    v4.TransactionModel item, {
    bool isEdit = false,
  }) {
    _mutationSeq++;
    final exp.ExpenseTransaction mapped = _toExpenseTransaction(item);
    final String cleanId = mapped.id.trim();
    if (_isRefreshing && cleanId.isNotEmpty) {
      _pendingDeletedIds.remove(cleanId);
      _pendingUpsertsById[cleanId] = mapped;
    }
    final List<exp.ExpenseTransaction> updated = upsertExpenseTransaction(
      state.transactions,
      mapped,
      prependIfNew: !isEdit,
    );
    state = state.copyWith(
      transactions: updated,
      hasLoadedOnce: true,
      isFromCache: false,
      syncStatus: SyncStatus.synced,
      clearError: true,
    );
    unawaited(_persistFinancialCache());
    if (state.isConnected) {
      if (_isRefreshing) {
        // Avoid joining the stale pre-mutation refresh; schedule one after it settles.
        _needsFollowUpRefresh = true;
      } else {
        unawaited(refresh().catchError((_) {}));
      }
    }
  }

  void syncExternalTransactionDeleted(String transactionId) {
    _mutationSeq++;
    final String cleanId = transactionId.trim();
    final bool hadAllocations = state.allocations.any(
      (ExpenseAllocationModel a) => a.transactionId.trim() == cleanId,
    );
    if (_isRefreshing && cleanId.isNotEmpty) {
      _pendingUpsertsById.remove(cleanId);
      _pendingDeletedIds.add(cleanId);
    }
    state = state.copyWith(
      transactions: state.transactions
          .where((t) => t.id.trim() != cleanId)
          .toList(growable: false),
      allocations: state.allocations
          .where(
            (ExpenseAllocationModel a) => a.transactionId.trim() != cleanId,
          )
          .toList(growable: false),
      syncStatus: SyncStatus.synced,
    );
    if (state.isConnected && hadAllocations) {
      unawaited(
        _repository
            .replaceTransactionAllocations(
              cleanId,
              const <ExpenseAllocationModel>[],
            )
            .catchError((_) {}),
      );
    }
    unawaited(_persistFinancialCache());
    if (state.isConnected) {
      if (_isRefreshing) {
        _needsFollowUpRefresh = true;
      } else {
        unawaited(refresh().catchError((_) {}));
      }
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

  static exp.ExpenseTransaction _toExpenseTransaction(
    v4.TransactionModel item,
  ) {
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
      paidBy: item.paidBy,
      paidFor: item.paidFor,
      paidById: item.paidById,
      paidForIds: item.paidForIds,
      splitMethod: item.splitMethod,
      allocationRef: item.allocationRef,
      incomeFrom: item.incomeFrom,
      incomeById: item.incomeById,
      receivedById: item.receivedById,
      incomeRelationshipType: item.incomeRelationshipType,
      relatedSettlementId: item.relatedSettlementId,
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
    String paidBy = 'Me',
    String paidFor = 'Me',
    String paidById = '',
    List<String> paidForIds = const <String>[],
    SplitMethod splitMethod = SplitMethod.equally,
    String allocationRef = '',
    String incomeFrom = '',
    String incomeById = '',
    String receivedById = '',
    exp.IncomeRelationshipType incomeRelationshipType =
        exp.IncomeRelationshipType.ordinary,
    String relatedSettlementId = '',
  }) async {
    await _runSaving(() async {
      _mutationSeq++;
      final item = await _repository.addTransaction(
        type: type,
        title: title,
        amountMinor: amountMinor,
        category: category,
        occurredAt: occurredAt,
        paymentMethod: paymentMethod,
        notes: notes,
        paidBy: paidBy,
        paidFor: paidFor,
        paidById: paidById,
        paidForIds: paidForIds,
        splitMethod: splitMethod,
        allocationRef: allocationRef,
        incomeFrom: incomeFrom,
        incomeById: incomeById,
        receivedById: receivedById,
        incomeRelationshipType: incomeRelationshipType,
        relatedSettlementId: relatedSettlementId,
      );
      final List<exp.ExpenseTransaction> updatedTx = upsertExpenseTransaction(
        state.transactions,
        item,
      );
      state = state.copyWith(
        transactions: updatedTx,
        recentCategoryIds: _pushRecentId(state.recentCategoryIds, category.id),
        hasLoadedOnce: true,
        isFromCache: false,
        syncStatus: SyncStatus.synced,
      );
      await _persistFinancialCache();
    });
  }

  Future<void> updateTransaction(exp.ExpenseTransaction item) async {
    await _runSaving(() async {
      _mutationSeq++;
      final updated = await _repository.updateTransaction(item);
      state = state.copyWith(
        transactions: upsertExpenseTransaction(state.transactions, updated),
        syncStatus: SyncStatus.synced,
      );
      await _persistFinancialCache();
    });
  }

  Future<void> deleteTransaction(String id) async {
    final String cleanId = id.trim();
    if (cleanId.isEmpty) return;
    // Prevent duplicate concurrent delete calls for the same transaction.
    if (!_deletingTransactionIds.add(cleanId)) {
      return;
    }
    try {
      final exp.ExpenseTransaction? item = state.transactions
          .where((transaction) => transaction.id.trim() == cleanId)
          .firstOrNull;
      if (item == null && _pendingDeletedIds.contains(cleanId)) {
        return;
      }
      await _runSaving(() async {
        _mutationSeq++;
        final bool hadAllocations = state.allocations.any(
          (ExpenseAllocationModel a) => a.transactionId.trim() == cleanId,
        );
        await _repository.deleteTransaction(
          cleanId,
          expectedUpdatedAt: item?.updatedAt,
        );
        if (_isRefreshing) {
          _pendingUpsertsById.remove(cleanId);
          _pendingDeletedIds.add(cleanId);
          _needsFollowUpRefresh = true;
        }
        if (hadAllocations) {
          try {
            await _repository.replaceTransactionAllocations(
              cleanId,
              const <ExpenseAllocationModel>[],
            );
          } catch (_) {}
        }
        final List<SettlementModel> linkedSettlements = state.settlements
            .where(
              (SettlementModel s) =>
                  s.relatedTransactionId.trim() == cleanId ||
                  (item != null &&
                      item.relatedSettlementId.trim().isNotEmpty &&
                      s.settlementId.trim() == item.relatedSettlementId.trim()),
            )
            .toList(growable: false);
        for (final SettlementModel linked in linkedSettlements) {
          try {
            await _repository.deleteSettlementRecord(linked.settlementId);
          } catch (_) {}
        }
        final Set<String> removedSettlementIds = linkedSettlements
            .map((SettlementModel s) => s.settlementId)
            .toSet();
        final List<RepaymentModel> linkedRepayments = state.repayments
            .where(
              (RepaymentModel r) =>
                  r.sourceIncomeTransactionId.trim() == cleanId,
            )
            .toList(growable: false);
        final Set<String> removedRepaymentIds = linkedRepayments
            .map((RepaymentModel r) => r.repaymentId)
            .toSet();
        final List<RepaymentPaymentModel> linkedRepaymentPayments = state
            .repaymentPayments
            .where(
              (RepaymentPaymentModel p) =>
                  removedRepaymentIds.contains(p.repaymentId),
            )
            .toList(growable: false);
        final Set<String> removedRepaymentPaymentIds = linkedRepaymentPayments
            .map((RepaymentPaymentModel p) => p.repaymentPaymentId)
            .toSet();
        for (final RepaymentPaymentModel pay in linkedRepaymentPayments) {
          try {
            await _repository.deleteRepaymentPaymentRecord(
              pay.repaymentPaymentId,
            );
          } catch (_) {}
        }
        for (final RepaymentModel rep in linkedRepayments) {
          try {
            await _repository.deleteRepaymentRecord(rep.repaymentId);
          } catch (_) {}
        }
        state = state.copyWith(
          transactions: state.transactions
              .where((transaction) => transaction.id.trim() != cleanId)
              .toList(growable: false),
          allocations: state.allocations
              .where(
                (ExpenseAllocationModel a) => a.transactionId.trim() != cleanId,
              )
              .toList(growable: false),
          settlements: removedSettlementIds.isEmpty
              ? state.settlements
              : state.settlements
                    .where(
                      (SettlementModel s) =>
                          !removedSettlementIds.contains(s.settlementId),
                    )
                    .toList(growable: false),
          repayments: removedRepaymentIds.isEmpty
              ? state.repayments
              : state.repayments
                    .where(
                      (RepaymentModel r) =>
                          !removedRepaymentIds.contains(r.repaymentId),
                    )
                    .toList(growable: false),
          repaymentPayments: removedRepaymentPaymentIds.isEmpty
              ? state.repaymentPayments
              : state.repaymentPayments
                    .where(
                      (RepaymentPaymentModel p) => !removedRepaymentPaymentIds
                          .contains(p.repaymentPaymentId),
                    )
                    .toList(growable: false),
          syncStatus: SyncStatus.synced,
        );
        await _persistFinancialCache();
      });
    } finally {
      _deletingTransactionIds.remove(cleanId);
    }
  }

  Future<void> addCategory(ExpenseCategory category) async {
    final List<CategoryModel> existing = state.categories
        .map(
          (ExpenseCategory c) => CategoryModel(
            id: c.id,
            name: c.name,
            type: c.type,
            isActive: c.isActive,
            monthlyBudgetMinor: c.monthlyBudgetMinor,
          ),
        )
        .toList(growable: false);
    final String? dupError = validateCategoryName(
      name: category.name,
      type: category.type,
      existing: existing,
    );
    if (dupError != null) {
      throw StateError(dupError);
    }
    final ExpenseCategory normalized = ExpenseCategory(
      id: category.id,
      name: category.name.trim(),
      type: category.type.trim().toLowerCase(),
      isActive: category.isActive,
      monthlyBudgetMinor: category.monthlyBudgetMinor,
    );
    await _runSaving(() async {
      await _repository.addCategory(normalized);
      state = state.copyWith(
        categories: <ExpenseCategory>[...state.categories, normalized],
        syncStatus: SyncStatus.synced,
      );
      await _persistFinancialCache();
    });
  }

  Future<void> updateCategory(ExpenseCategory category) async {
    final List<CategoryModel> existing = state.categories
        .map(
          (ExpenseCategory c) => CategoryModel(
            id: c.id,
            name: c.name,
            type: c.type,
            isActive: c.isActive,
            monthlyBudgetMinor: c.monthlyBudgetMinor,
          ),
        )
        .toList(growable: false);
    final String? dupError = validateCategoryName(
      name: category.name,
      type: category.type,
      existing: existing,
      excludeCategoryId: category.id,
    );
    if (dupError != null) {
      throw StateError(dupError);
    }
    final ExpenseCategory normalized = ExpenseCategory(
      id: category.id,
      name: category.name.trim(),
      type: category.type.trim().toLowerCase(),
      isActive: category.isActive,
      monthlyBudgetMinor: category.monthlyBudgetMinor,
    );
    await _runSaving(() async {
      await _repository.updateCategory(normalized);
      state = state.copyWith(
        categories: <ExpenseCategory>[
          for (final current in state.categories)
            current.id == normalized.id ? normalized : current,
        ],
        syncStatus: SyncStatus.synced,
      );
      await _persistFinancialCache();
    });
  }

  Future<void> deleteCategory(String categoryId) async {
    final bool hasTransactions = state.transactions.any(
      (exp.ExpenseTransaction t) => t.categoryId == categoryId,
    );
    if (hasTransactions) {
      throw StateError(
        'Cannot delete a category with existing transactions. Reassign them first.',
      );
    }
    await _runSaving(() async {
      await _repository.deleteCategory(categoryId);
      state = state.copyWith(
        categories: state.categories
            .where((ExpenseCategory c) => c.id != categoryId)
            .toList(growable: false),
        syncStatus: SyncStatus.synced,
      );
      await _persistFinancialCache();
    });
  }

  Future<int> reassignAndResolveCategory({
    required String fromCategoryId,
    required ExpenseCategory targetCategory,
    required bool deleteOldCategory,
    void Function(int processed, int total)? onProgress,
  }) async {
    int reassigned = 0;
    await _runSaving(() async {
      final Map<String, String> expectedVersions = <String, String>{
        for (final exp.ExpenseTransaction t in state.transactions)
          if (t.categoryId == fromCategoryId && t.updatedAt.isNotEmpty)
            t.id: t.updatedAt,
      };
      reassigned = await _repository.reassignTransactionsCategory(
        fromCategoryId: fromCategoryId,
        targetCategory: targetCategory,
        expectedUpdatedAtByTxId: expectedVersions,
        onProgress: onProgress,
      );

      final ExpenseCategory? oldCat = state.categories
          .where((ExpenseCategory c) => c.id == fromCategoryId)
          .firstOrNull;
      if (deleteOldCategory) {
        await _repository.deleteCategory(fromCategoryId);
      } else if (oldCat != null) {
        await _repository.updateCategory(
          ExpenseCategory(
            id: oldCat.id,
            name: oldCat.name,
            type: oldCat.type,
            isActive: false,
            monthlyBudgetMinor: oldCat.monthlyBudgetMinor,
          ),
        );
      }

      final String stamp = DateTime.now().toUtc().toIso8601String();
      final List<exp.ExpenseTransaction> updatedTx = state.transactions
          .map(
            (exp.ExpenseTransaction t) => t.categoryId == fromCategoryId
                ? exp.ExpenseTransaction(
                    id: t.id,
                    type: t.type,
                    title: t.title,
                    amountMinor: t.amountMinor,
                    categoryId: targetCategory.id,
                    categoryName: targetCategory.name,
                    occurredAt: t.occurredAt,
                    paymentMethod: t.paymentMethod,
                    notes: t.notes,
                    updatedAt: stamp,
                    paidBy: t.paidBy,
                    paidFor: t.paidFor,
                  )
                : t,
          )
          .toList(growable: false);

      final List<ExpenseCategory> updatedCats = deleteOldCategory
          ? state.categories
                .where((ExpenseCategory c) => c.id != fromCategoryId)
                .toList(growable: false)
          : state.categories
                .map(
                  (ExpenseCategory c) => c.id == fromCategoryId
                      ? ExpenseCategory(
                          id: c.id,
                          name: c.name,
                          type: c.type,
                          isActive: false,
                          monthlyBudgetMinor: c.monthlyBudgetMinor,
                        )
                      : c,
                )
                .toList(growable: false);

      state = state.copyWith(
        transactions: updatedTx,
        categories: updatedCats,
        syncStatus: SyncStatus.synced,
      );
      await _persistFinancialCache();
    });
    return reassigned;
  }

  Future<void> setSalary(int amountMinor) async {
    final DateTime now = ref.read(clockProvider)();
    final String activeSetupMonth = state.setupMonth.isNotEmpty
        ? state.setupMonth
        : '${now.year.toString().padLeft(4, '0')}-${now.month.toString().padLeft(2, '0')}';
    await updateUserSettings(
      salaryMinor: amountMinor,
      setupMonth: activeSetupMonth,
    );
  }

  Future<void> setMonthlyBudgetGoal(int amountMinor) async {
    await _runSaving(() async {
      await _repository.setMonthlyBudget(amountMinor);
      state = state.copyWith(
        settings: <String, String>{
          ...state.settings,
          'monthlyBudgetMinor': '$amountMinor',
          'monthlyBudget': '${amountMinor ~/ 100}',
        },
        syncStatus: SyncStatus.synced,
      );
      await _persistFinancialCache();
    });
  }

  Future<void> updateUserSettings({
    int? salaryMinor,
    String? currency,
    String? displayName,
    String? setupMonth,
  }) async {
    final Map<String, Object?> updates = <String, Object?>{};
    final Map<String, String> nextSettings = <String, String>{
      ...state.settings,
    };
    if (salaryMinor != null) {
      updates['salaryMinor'] = salaryMinor;
      updates['monthlySalary'] = salaryMinor ~/ 100;
      nextSettings['salaryMinor'] = '$salaryMinor';
      nextSettings['monthlySalary'] = '${salaryMinor ~/ 100}';
    }
    if (setupMonth != null && setupMonth.trim().isNotEmpty) {
      updates['setupMonth'] = setupMonth.trim();
      nextSettings['setupMonth'] = setupMonth.trim();
    }
    if (currency != null && currency.trim().isNotEmpty) {
      final String code = currency.trim().toUpperCase();
      updates['currency'] = code;
      nextSettings['currency'] = code;
    }
    if (displayName != null) {
      final String trimmedName = displayName.trim();
      updates['displayName'] = trimmedName;
      updates['profile_name'] = trimmedName;
      nextSettings['displayName'] = trimmedName;
      nextSettings['profile_name'] = trimmedName;
    }
    if (updates.isEmpty) return;

    await _runSaving(() async {
      await ref.read(settingsRepositoryProvider).upsertSettings(updates);
      if (updates.containsKey('currency')) {
        await _cacheManager.setSelectedCurrency('${updates['currency']}');
      }
      state = state.copyWith(
        settings: nextSettings,
        cachedCurrency: updates['currency'] as String? ?? state.cachedCurrency,
        syncStatus: SyncStatus.synced,
      );
      await _persistFinancialCache();
    });
  }

  /// Validates and saves the app-specific profile name (`profile_name` + `displayName`)
  /// directly to the user's Google Sheet, updating local cache only after remote success.
  Future<void> updateProfileName(String rawName) async {
    final String trimmed = rawName.trim();
    if (trimmed.isEmpty) {
      throw const FormatException('Profile name cannot be empty.');
    }
    if (trimmed.length > 60) {
      throw const FormatException(
        'Profile name must be 60 characters or less.',
      );
    }
    if (!state.isConnected) {
      throw StateError(
        'Connect your Google Sheet before updating your profile name.',
      );
    }
    final Map<String, Object?> updates = <String, Object?>{
      'profile_name': trimmed,
      'displayName': trimmed,
    };
    final Map<String, String> nextSettings = <String, String>{
      ...state.settings,
      'profile_name': trimmed,
      'displayName': trimmed,
    };
    await _runSaving(() async {
      await _repository.upsertSettings(updates);
      state = state.copyWith(
        settings: nextSettings,
        syncStatus: SyncStatus.synced,
      );
      await _persistFinancialCache();
    });
  }

  /// Adds a person profile with a unique name (case-insensitive) and optional notes.
  Future<PersonModel> createPerson({
    required String name,
    String notes = '',
  }) async {
    final String? validation = validatePersonName(
      name: name,
      existing: state.people,
    );
    if (validation != null) {
      throw FormatException(validation);
    }
    final String trimmed = name.trim();
    final String cleanNotes = notes.trim();
    final String nowIso = DateTime.now().toUtc().toIso8601String();
    final String slug = trimmed
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
        .replaceAll(RegExp(r'^-|-$'), '');
    final PersonModel created = PersonModel(
      id: 'per-${slug.isEmpty ? 'p' : slug}-${const Uuid().v4().substring(0, 6)}',
      name: trimmed,
      notes: cleanNotes,
      status: PersonStatus.active,
      createdAt: nowIso,
      updatedAt: nowIso,
    );
    final List<PersonModel> nextPeople = <PersonModel>[...state.people, created]
      ..sort(
        (PersonModel a, PersonModel b) =>
            a.name.toLowerCase().compareTo(b.name.toLowerCase()),
      );

    if (state.isConnected) {
      await _runSaving(() async {
        await _repository.addPersonRecord(created);
        state = state.copyWith(
          people: nextPeople,
          syncStatus: SyncStatus.synced,
        );
        await _persistFinancialCache();
      });
    } else {
      state = state.copyWith(people: nextPeople);
    }
    return created;
  }

  Future<PersonModel> updatePerson(PersonModel updated) async {
    final String? validation = validatePersonName(
      name: updated.name,
      existing: state.people,
      excludePersonId: updated.id,
    );
    if (validation != null) {
      throw FormatException(validation);
    }
    final PersonModel stamped = updated.copyWith(
      name: updated.name.trim(),
      notes: updated.notes.trim(),
      updatedAt: DateTime.now().toUtc().toIso8601String(),
    );
    final bool existsInList = state.people.any(
      (PersonModel p) => p.id == stamped.id,
    );
    final List<PersonModel> nextPeople = existsInList
        ? state.people
              .map((PersonModel p) => p.id == stamped.id ? stamped : p)
              .toList(growable: false)
        : <PersonModel>[...state.people, stamped];
    final List<PersonModel> sorted = List<PersonModel>.of(nextPeople)
      ..sort(
        (PersonModel a, PersonModel b) =>
            a.name.toLowerCase().compareTo(b.name.toLowerCase()),
      );

    if (state.isConnected) {
      await _runSaving(() async {
        await _repository.updatePersonRecord(stamped);
        state = state.copyWith(people: sorted, syncStatus: SyncStatus.synced);
        await _persistFinancialCache();
      });
    } else {
      state = state.copyWith(people: sorted);
    }
    return stamped;
  }

  bool isPersonReferenced(String personId) {
    final PersonModel? person = state.people
        .where((PersonModel p) => p.id == personId)
        .firstOrNull;
    final String lowerName = (person?.name ?? '').trim().toLowerCase();
    for (final ExpenseAllocationModel a in state.allocations) {
      if (a.personId == personId) return true;
    }
    for (final SettlementModel s in state.settlements) {
      if (s.personId == personId) return true;
    }
    for (final exp.ExpenseTransaction tx in state.transactions) {
      if (tx.paidById == personId ||
          tx.paidForIds.contains(personId) ||
          tx.incomeById == personId ||
          tx.receivedById == personId) {
        return true;
      }
      if (lowerName.isNotEmpty) {
        if (tx.paidBy.trim().toLowerCase() == lowerName) return true;
        if (tx.paidFor
            .split(',')
            .any((String part) => part.trim().toLowerCase() == lowerName)) {
          return true;
        }
      }
    }
    return false;
  }

  /// Archives a person if referenced in financial records (preserving history),
  /// or permanently removes them when unreferenced. Returns `true` if archived.
  Future<bool> deleteOrArchivePerson(String personId) async {
    final PersonModel? target = state.people
        .where((PersonModel p) => p.id == personId)
        .firstOrNull;
    if (target == null || target.isSelf) return false;
    final bool referenced = isPersonReferenced(personId);
    if (referenced) {
      await updatePerson(target.copyWith(status: PersonStatus.archived));
      return true;
    }
    final List<PersonModel> remaining = state.people
        .where((PersonModel p) => p.id != personId)
        .toList(growable: false);
    if (state.isConnected) {
      await _runSaving(() async {
        await _repository.deletePersonRecord(personId);
        state = state.copyWith(
          people: remaining,
          syncStatus: SyncStatus.synced,
        );
        await _persistFinancialCache();
      });
    } else {
      state = state.copyWith(people: remaining);
    }
    return false;
  }

  Future<void> restorePerson(String personId) async {
    final PersonModel? target = state.people
        .where((PersonModel p) => p.id == personId)
        .firstOrNull;
    if (target == null) return;
    await updatePerson(target.copyWith(status: PersonStatus.active));
  }

  void recordPersonSelected(String personId) {
    if (personId.trim().isEmpty || personId == PersonModel.selfId) return;
    state = state.copyWith(
      recentPersonIds: _pushRecentId(state.recentPersonIds, personId),
    );
  }

  void recordCategorySelected(String categoryId) {
    if (categoryId.trim().isEmpty) return;
    state = state.copyWith(
      recentCategoryIds: _pushRecentId(state.recentCategoryIds, categoryId),
    );
  }

  Future<void> saveTransactionAllocations(
    String transactionId,
    List<ExpenseAllocationModel> allocations,
  ) async {
    final List<ExpenseAllocationModel> retained = state.allocations
        .where((ExpenseAllocationModel a) => a.transactionId != transactionId)
        .toList(growable: false);
    final List<ExpenseAllocationModel> next = <ExpenseAllocationModel>[
      ...retained,
      ...allocations,
    ];
    if (state.isConnected) {
      await _runSaving(() async {
        await _repository.replaceTransactionAllocations(
          transactionId,
          allocations,
        );
        state = state.copyWith(
          allocations: next,
          syncStatus: SyncStatus.synced,
        );
        await _persistFinancialCache();
      });
    } else {
      state = state.copyWith(allocations: next);
    }
  }

  Future<SettlementModel> recordSettlement({
    required String personId,
    required int amountMinor,
    required SettlementDirection direction,
    required DateTime settlementDate,
    String note = '',
    String relatedTransactionId = '',
    String? settlementIdOverride,
  }) async {
    if (personId.trim().isEmpty || personId == PersonModel.selfId) {
      throw const FormatException('Choose a valid person for settlement.');
    }
    if (amountMinor <= 0) {
      throw const FormatException(
        'Settlement amount must be greater than zero.',
      );
    }
    // Prevent duplicate settlements for the same linked transaction.
    if (relatedTransactionId.trim().isNotEmpty) {
      final SettlementModel? dup = state.settlements
          .where(
            (SettlementModel s) =>
                s.relatedTransactionId.trim() == relatedTransactionId.trim(),
          )
          .firstOrNull;
      if (dup != null) {
        return dup;
      }
    }
    final SharingDashboardSummary currentSummary =
        SharingCalculator.calculateBalances(
          transactions: state.transactions,
          allocations: state.allocations,
          settlements: state.settlements,
          people: state.people,
          repayments: state.repayments,
          repaymentPayments: state.repaymentPayments,
        );
    final PersonBalanceSummary? personSummary = currentSummary.summaryForPerson(
      personId,
    );
    final int maxAllowed = direction == SettlementDirection.personPaidYou
        ? (personSummary?.theyOweYouMinor ?? 0)
        : (personSummary?.youOweThemMinor ?? 0);
    if (maxAllowed > 0 && amountMinor > maxAllowed) {
      throw FormatException(
        'Amount exceeds the outstanding balance of ${(maxAllowed / 100).toStringAsFixed(2)}.',
      );
    }

    // Route `youPaidPerson` portions against repayable income obligations
    // cleanly into RepaymentPaymentModel without creating duplicate expenses/settlements.
    if (direction == SettlementDirection.youPaidPerson) {
      final String cleanRelatedTx = relatedTransactionId.trim();
      final List<RepaymentModel> openRepayments =
          state.repayments
              .where(
                (RepaymentModel r) =>
                    r.personId.trim() == personId.trim() &&
                    r.remainingAmountMinor > 0,
              )
              .toList(growable: false)
            ..sort(
              (RepaymentModel a, RepaymentModel b) =>
                  a.createdAt.compareTo(b.createdAt),
            );

      if (openRepayments.isNotEmpty) {
        final RepaymentModel? targetedRep = cleanRelatedTx.isEmpty
            ? null
            : openRepayments
                  .where(
                    (RepaymentModel r) =>
                        r.sourceIncomeTransactionId.trim() == cleanRelatedTx ||
                        r.repaymentId.trim() == cleanRelatedTx,
                  )
                  .firstOrNull;
        if (targetedRep != null) {
          await recordRepaymentPayment(
            repaymentId: targetedRep.repaymentId,
            amountMinor: amountMinor,
            paymentDate: settlementDate,
            notes: note.trim(),
          );
          return SettlementModel(
            settlementId: 'rpay-link-${targetedRep.repaymentId}',
            personId: personId,
            amountMinor: amountMinor,
            direction: direction,
            settlementDate: settlementDate,
            note: note.trim(),
            relatedTransactionId: targetedRep.sourceIncomeTransactionId,
            createdAt: DateTime.now().toUtc().toIso8601String(),
          );
        }

        final SharingDashboardSummary expenseOnlySummary =
            SharingCalculator.calculateBalances(
              transactions: state.transactions
                  .where(
                    (exp.ExpenseTransaction t) =>
                        t.incomeRelationshipType !=
                        exp.IncomeRelationshipType.repayable,
                  )
                  .toList(growable: false),
              allocations: state.allocations,
              settlements: state.settlements,
              people: state.people,
            );
        final int expensePayableRemaining =
            expenseOnlySummary.summaryForPerson(personId)?.youOweThemMinor ?? 0;

        if (amountMinor > expensePayableRemaining) {
          int remainingForRepayments = amountMinor - expensePayableRemaining;
          SettlementModel? createdExpenseSettlement;
          if (expensePayableRemaining > 0) {
            createdExpenseSettlement = SettlementModel(
              settlementId: (settlementIdOverride?.trim().isNotEmpty ?? false)
                  ? settlementIdOverride!.trim()
                  : 'set-${const Uuid().v4().substring(0, 12)}',
              personId: personId,
              amountMinor: expensePayableRemaining,
              direction: direction,
              settlementDate: settlementDate,
              note: note.trim(),
              relatedTransactionId: cleanRelatedTx,
              createdAt: DateTime.now().toUtc().toIso8601String(),
            );
            final List<SettlementModel> next = <SettlementModel>[
              ...state.settlements,
              createdExpenseSettlement,
            ];
            if (state.isConnected) {
              await _runSaving(() async {
                await _repository.addSettlementRecord(
                  createdExpenseSettlement!,
                );
                state = state.copyWith(
                  settlements: next,
                  syncStatus: SyncStatus.synced,
                );
                await _persistFinancialCache();
              });
            } else {
              state = state.copyWith(settlements: next);
            }
          }

          for (final RepaymentModel rep in openRepayments) {
            if (remainingForRepayments <= 0) break;
            final int apply = remainingForRepayments <= rep.remainingAmountMinor
                ? remainingForRepayments
                : rep.remainingAmountMinor;
            if (apply <= 0) continue;
            await recordRepaymentPayment(
              repaymentId: rep.repaymentId,
              amountMinor: apply,
              paymentDate: settlementDate,
              notes: note.trim(),
            );
            remainingForRepayments -= apply;
          }

          return createdExpenseSettlement ??
              SettlementModel(
                settlementId: 'rpay-link-${openRepayments.first.repaymentId}',
                personId: personId,
                amountMinor: amountMinor,
                direction: direction,
                settlementDate: settlementDate,
                note: note.trim(),
                relatedTransactionId:
                    openRepayments.first.sourceIncomeTransactionId,
                createdAt: DateTime.now().toUtc().toIso8601String(),
              );
        }
      }
    }

    final SettlementModel created = SettlementModel(
      settlementId: (settlementIdOverride?.trim().isNotEmpty ?? false)
          ? settlementIdOverride!.trim()
          : 'set-${const Uuid().v4().substring(0, 12)}',
      personId: personId,
      amountMinor: amountMinor,
      direction: direction,
      settlementDate: settlementDate,
      note: note.trim(),
      relatedTransactionId: relatedTransactionId.trim(),
      createdAt: DateTime.now().toUtc().toIso8601String(),
    );
    final List<SettlementModel> next = <SettlementModel>[
      ...state.settlements,
      created,
    ];
    if (state.isConnected) {
      await _runSaving(() async {
        await _repository.addSettlementRecord(created);
        state = state.copyWith(
          settlements: next,
          syncStatus: SyncStatus.synced,
        );
        await _persistFinancialCache();
      });
    } else {
      state = state.copyWith(settlements: next);
    }
    return created;
  }

  Future<void> updateSettlement(SettlementModel updated) async {
    if (updated.amountMinor <= 0) {
      throw const FormatException(
        'Settlement amount must be greater than zero.',
      );
    }
    final List<SettlementModel> withoutTarget = state.settlements
        .where((SettlementModel s) => s.settlementId != updated.settlementId)
        .toList(growable: false);
    final SharingDashboardSummary summaryWithout =
        SharingCalculator.calculateBalances(
          transactions: state.transactions,
          allocations: state.allocations,
          settlements: withoutTarget,
          people: state.people,
          repayments: state.repayments,
          repaymentPayments: state.repaymentPayments,
        );
    final PersonBalanceSummary? personSummary = summaryWithout.summaryForPerson(
      updated.personId,
    );
    final int maxAllowed =
        updated.direction == SettlementDirection.personPaidYou
        ? (personSummary?.theyOweYouMinor ?? 0)
        : (personSummary?.youOweThemMinor ?? 0);
    if (maxAllowed > 0 && updated.amountMinor > maxAllowed) {
      throw FormatException(
        'Amount exceeds the outstanding balance of ${(maxAllowed / 100).toStringAsFixed(2)}.',
      );
    }

    final List<SettlementModel> next = state.settlements
        .map(
          (SettlementModel s) =>
              s.settlementId == updated.settlementId ? updated : s,
        )
        .toList(growable: false);
    if (state.isConnected) {
      await _runSaving(() async {
        await _repository.updateSettlementRecord(updated);
        state = state.copyWith(
          settlements: next,
          syncStatus: SyncStatus.synced,
        );
        await _persistFinancialCache();
      });
    } else {
      state = state.copyWith(settlements: next);
    }
  }

  /// Synchronizes an explicit income repayment settlement without duplicating
  /// settlements or leaving orphaned records when edited back to ordinary income.
  Future<String> syncLinkedIncomeSettlement({
    required String transactionId,
    required exp.IncomeRelationshipType relationshipType,
    required String existingSettlementId,
    required String personId,
    required int amountMinor,
    required SettlementDirection direction,
    required DateTime date,
    required String title,
  }) async {
    final String cleanTxId = transactionId.trim();
    final SettlementModel? existing = state.settlements
        .where(
          (SettlementModel s) =>
              (existingSettlementId.trim().isNotEmpty &&
                  s.settlementId.trim() == existingSettlementId.trim()) ||
              s.relatedTransactionId.trim() == cleanTxId,
        )
        .firstOrNull;

    if (relationshipType != exp.IncomeRelationshipType.settlementRepayment ||
        personId.trim().isEmpty ||
        personId == PersonModel.selfId) {
      if (existing != null) {
        await deleteSettlement(existing.settlementId);
      }
      return '';
    }

    final String note = title.trim().isNotEmpty
        ? 'Linked to income: ${title.trim()}'
        : 'Linked income repayment';

    if (existing != null) {
      await updateSettlement(
        existing.copyWith(
          personId: personId,
          amountMinor: amountMinor,
          direction: direction,
          settlementDate: date,
          note: note,
          relatedTransactionId: cleanTxId,
        ),
      );
      return existing.settlementId;
    }

    final SettlementModel created = await recordSettlement(
      personId: personId,
      amountMinor: amountMinor,
      direction: direction,
      settlementDate: date,
      note: note,
      relatedTransactionId: cleanTxId,
      settlementIdOverride: existingSettlementId.trim().isNotEmpty
          ? existingSettlementId.trim()
          : null,
    );
    return created.settlementId;
  }

  Future<void> deleteSettlement(String settlementId) async {
    final List<SettlementModel> next = state.settlements
        .where((SettlementModel s) => s.settlementId != settlementId)
        .toList(growable: false);
    if (state.isConnected) {
      await _runSaving(() async {
        await _repository.deleteSettlementRecord(settlementId);
        state = state.copyWith(
          settlements: next,
          syncStatus: SyncStatus.synced,
        );
        await _persistFinancialCache();
      });
    } else {
      state = state.copyWith(settlements: next);
    }
  }

  /// Creates, updates, or cleanly removes a linked Money-to-Return obligation
  /// when an Income transaction involves another person and is marked repayable.
  Future<RepaymentModel?> syncLinkedRepaymentForIncome({
    required exp.ExpenseTransaction incomeTransaction,
    required bool isRepayable,
  }) async {
    final String cleanTxId = incomeTransaction.id.trim();
    if (cleanTxId.isEmpty) return null;

    final String candidatePersonId =
        incomeTransaction.incomeById.trim().isNotEmpty &&
            incomeTransaction.incomeById.trim() != PersonModel.selfId
        ? incomeTransaction.incomeById.trim()
        : (incomeTransaction.receivedById.trim().isNotEmpty &&
                  incomeTransaction.receivedById.trim() != PersonModel.selfId
              ? incomeTransaction.receivedById.trim()
              : '');

    final RepaymentModel? existing = state.repayments
        .where(
          (RepaymentModel r) => r.sourceIncomeTransactionId.trim() == cleanTxId,
        )
        .firstOrNull;

    if (!isRepayable || candidatePersonId.isEmpty) {
      if (existing != null) {
        await deleteRepayment(existing.repaymentId);
      }
      return null;
    }

    final int returnedSum = state.repaymentPayments
        .where(
          (RepaymentPaymentModel p) => p.repaymentId == existing?.repaymentId,
        )
        .fold<int>(
          0,
          (int s, RepaymentPaymentModel p) => s + p.paymentAmountMinor,
        );

    final String nowIso = DateTime.now().toUtc().toIso8601String();
    final RepaymentModel nextModel = existing != null
        ? existing.recalculated(
            returnedTotalMinor: returnedSum,
            originalAmountOverrideMinor: incomeTransaction.amountMinor,
            personIdOverride: candidatePersonId,
            updatedAtIso: nowIso,
          )
        : RepaymentModel(
            repaymentId: 'rep-$cleanTxId',
            sourceIncomeTransactionId: cleanTxId,
            personId: candidatePersonId,
            originalAmountMinor: incomeTransaction.amountMinor,
            returnedAmountMinor: 0,
            remainingAmountMinor: incomeTransaction.amountMinor,
            status: RepaymentStatus.pending,
            createdAt: incomeTransaction.occurredAt.toUtc().toIso8601String(),
            updatedAt: nowIso,
          );

    if (state.isConnected) {
      await _runSaving(() async {
        await _repository.upsertRepaymentRecord(nextModel);
        final List<RepaymentModel> nextList = existing == null
            ? <RepaymentModel>[...state.repayments, nextModel]
            : state.repayments
                  .map(
                    (RepaymentModel r) =>
                        r.repaymentId == nextModel.repaymentId ? nextModel : r,
                  )
                  .toList(growable: false);
        state = state.copyWith(
          repayments: nextList,
          syncStatus: SyncStatus.synced,
        );
        await _persistFinancialCache();
      });
    } else {
      final List<RepaymentModel> nextList = existing == null
          ? <RepaymentModel>[...state.repayments, nextModel]
          : state.repayments
                .map(
                  (RepaymentModel r) =>
                      r.repaymentId == nextModel.repaymentId ? nextModel : r,
                )
                .toList(growable: false);
      state = state.copyWith(repayments: nextList);
    }
    return nextModel;
  }

  /// Records a return payment against [repaymentId] after writing both the
  /// payment row and updated repayment balance to Google Sheets.
  Future<RepaymentPaymentModel> recordRepaymentPayment({
    required String repaymentId,
    required int amountMinor,
    required DateTime paymentDate,
    String paymentMethod = '',
    String notes = '',
  }) async {
    final String cleanId = repaymentId.trim();
    if (_inFlightRepaymentIds.contains(cleanId)) {
      throw const FormatException(
        'A return payment is already being recorded. Please wait.',
      );
    }
    final RepaymentModel? target = state.repayments
        .where((RepaymentModel r) => r.repaymentId == cleanId)
        .firstOrNull;
    if (target == null) {
      throw const FormatException('Repayment record not found.');
    }
    if (amountMinor <= 0) {
      throw const FormatException(
        'Return payment amount must be greater than zero.',
      );
    }
    if (amountMinor > target.remainingAmountMinor) {
      throw const FormatException(
        'Return payment cannot exceed the remaining amount to return.',
      );
    }

    _inFlightRepaymentIds.add(cleanId);
    try {
      final String nowIso = DateTime.now().toUtc().toIso8601String();
      final RepaymentPaymentModel payment = RepaymentPaymentModel(
        repaymentPaymentId: 'rpay-${const Uuid().v4().substring(0, 8)}',
        repaymentId: target.repaymentId,
        personId: target.personId,
        paymentAmountMinor: amountMinor,
        paymentDate: paymentDate,
        paymentMethod: paymentMethod.trim(),
        notes: notes.trim(),
        createdAt: nowIso,
      );
      final List<RepaymentPaymentModel> nextPayments = <RepaymentPaymentModel>[
        ...state.repaymentPayments,
        payment,
      ];
      final int returnedTotal = nextPayments
          .where((RepaymentPaymentModel p) => p.repaymentId == cleanId)
          .fold<int>(
            0,
            (int sum, RepaymentPaymentModel p) => sum + p.paymentAmountMinor,
          );
      final RepaymentModel updatedRepayment = target.recalculated(
        returnedTotalMinor: returnedTotal,
        updatedAtIso: nowIso,
      );

      if (state.isConnected) {
        await _runSaving(() async {
          await _repository.addRepaymentPaymentRecord(payment);
          await _repository.upsertRepaymentRecord(updatedRepayment);
          state = state.copyWith(
            repaymentPayments: nextPayments,
            repayments: state.repayments
                .map(
                  (RepaymentModel r) =>
                      r.repaymentId == cleanId ? updatedRepayment : r,
                )
                .toList(growable: false),
            syncStatus: SyncStatus.synced,
          );
          await _persistFinancialCache();
        });
      } else {
        state = state.copyWith(
          repaymentPayments: nextPayments,
          repayments: state.repayments
              .map(
                (RepaymentModel r) =>
                    r.repaymentId == cleanId ? updatedRepayment : r,
              )
              .toList(growable: false),
        );
      }
      return payment;
    } finally {
      _inFlightRepaymentIds.remove(cleanId);
    }
  }

  Future<void> updateRepaymentPayment(RepaymentPaymentModel updated) async {
    final RepaymentModel? target = state.repayments
        .where((RepaymentModel r) => r.repaymentId == updated.repaymentId)
        .firstOrNull;
    if (target == null) {
      throw const FormatException('Parent repayment record not found.');
    }
    if (updated.paymentAmountMinor <= 0) {
      throw const FormatException('Payment amount must be greater than zero.');
    }
    final int otherReturned = state.repaymentPayments
        .where(
          (RepaymentPaymentModel p) =>
              p.repaymentId == target.repaymentId &&
              p.repaymentPaymentId != updated.repaymentPaymentId,
        )
        .fold<int>(
          0,
          (int s, RepaymentPaymentModel p) => s + p.paymentAmountMinor,
        );
    final int maxForThis = (target.originalAmountMinor - otherReturned).clamp(
      0,
      target.originalAmountMinor,
    );
    if (updated.paymentAmountMinor > maxForThis) {
      throw const FormatException(
        'Updated payment exceeds the original repayable amount.',
      );
    }

    final RepaymentModel nextRepayment = target.recalculated(
      returnedTotalMinor: otherReturned + updated.paymentAmountMinor,
    );
    final List<RepaymentPaymentModel> nextPayments = state.repaymentPayments
        .map(
          (RepaymentPaymentModel p) =>
              p.repaymentPaymentId == updated.repaymentPaymentId ? updated : p,
        )
        .toList(growable: false);
    final List<RepaymentModel> nextRepayments = state.repayments
        .map(
          (RepaymentModel r) =>
              r.repaymentId == nextRepayment.repaymentId ? nextRepayment : r,
        )
        .toList(growable: false);

    if (state.isConnected) {
      await _runSaving(() async {
        await _repository.updateRepaymentPaymentRecord(updated);
        await _repository.upsertRepaymentRecord(nextRepayment);
        state = state.copyWith(
          repaymentPayments: nextPayments,
          repayments: nextRepayments,
          syncStatus: SyncStatus.synced,
        );
        await _persistFinancialCache();
      });
    } else {
      state = state.copyWith(
        repaymentPayments: nextPayments,
        repayments: nextRepayments,
      );
    }
  }

  Future<void> deleteRepaymentPayment(String repaymentPaymentId) async {
    final RepaymentPaymentModel? existing = state.repaymentPayments
        .where(
          (RepaymentPaymentModel p) =>
              p.repaymentPaymentId == repaymentPaymentId,
        )
        .firstOrNull;
    if (existing == null) return;
    final List<RepaymentPaymentModel> nextPayments = state.repaymentPayments
        .where(
          (RepaymentPaymentModel p) =>
              p.repaymentPaymentId != repaymentPaymentId,
        )
        .toList(growable: false);
    final RepaymentModel? parent = state.repayments
        .where((RepaymentModel r) => r.repaymentId == existing.repaymentId)
        .firstOrNull;
    final RepaymentModel? updatedParent = parent?.recalculated(
      returnedTotalMinor: nextPayments
          .where(
            (RepaymentPaymentModel p) => p.repaymentId == parent.repaymentId,
          )
          .fold<int>(
            0,
            (int s, RepaymentPaymentModel p) => s + p.paymentAmountMinor,
          ),
    );
    final List<RepaymentModel> nextRepayments = updatedParent == null
        ? state.repayments
        : state.repayments
              .map(
                (RepaymentModel r) => r.repaymentId == updatedParent.repaymentId
                    ? updatedParent
                    : r,
              )
              .toList(growable: false);

    if (state.isConnected) {
      await _runSaving(() async {
        await _repository.deleteRepaymentPaymentRecord(repaymentPaymentId);
        if (updatedParent != null) {
          await _repository.upsertRepaymentRecord(updatedParent);
        }
        state = state.copyWith(
          repaymentPayments: nextPayments,
          repayments: nextRepayments,
          syncStatus: SyncStatus.synced,
        );
        await _persistFinancialCache();
      });
    } else {
      state = state.copyWith(
        repaymentPayments: nextPayments,
        repayments: nextRepayments,
      );
    }
  }

  Future<void> deleteRepayment(String repaymentId) async {
    final List<RepaymentPaymentModel> childPayments = state.repaymentPayments
        .where((RepaymentPaymentModel p) => p.repaymentId == repaymentId)
        .toList(growable: false);
    final List<RepaymentModel> nextRepayments = state.repayments
        .where((RepaymentModel r) => r.repaymentId != repaymentId)
        .toList(growable: false);
    final List<RepaymentPaymentModel> nextPayments = state.repaymentPayments
        .where((RepaymentPaymentModel p) => p.repaymentId != repaymentId)
        .toList(growable: false);

    if (state.isConnected) {
      await _runSaving(() async {
        for (final RepaymentPaymentModel pay in childPayments) {
          await _repository.deleteRepaymentPaymentRecord(
            pay.repaymentPaymentId,
          );
        }
        await _repository.deleteRepaymentRecord(repaymentId);
        state = state.copyWith(
          repayments: nextRepayments,
          repaymentPayments: nextPayments,
          syncStatus: SyncStatus.synced,
        );
        await _persistFinancialCache();
      });
    } else {
      state = state.copyWith(
        repayments: nextRepayments,
        repaymentPayments: nextPayments,
      );
    }
  }

  /// Backward-compatible wrapper around [createPerson] for callers accepting a
  /// plain person name.
  Future<String> addPerson(String rawName) async {
    final PersonModel created = await createPerson(name: rawName);
    return created.name;
  }

  /// Persists category icon and color customization in `Settings!A:B`
  /// without changing the 5-column `Categories!A:E` schema.
  Future<void> setCategoryVisual({
    required String categoryId,
    String? iconKey,
    int? colorIndex,
  }) async {
    final String cleanId = categoryId.trim();
    if (cleanId.isEmpty) return;

    final Map<String, Object?> sheetUpdates = <String, Object?>{};
    Map<String, String> nextSettings = <String, String>{...state.settings};

    if (iconKey != null &&
        CategoryVisuals.selectableIcons.containsKey(iconKey)) {
      CategoryVisuals.setCustomIconKey(cleanId, iconKey);
      final Map<String, String> nextIcons = <String, String>{
        ...state.categoryIconKeys,
        cleanId: iconKey,
      };
      final String encodedIcons = jsonEncode(nextIcons);
      sheetUpdates['category_icons'] = encodedIcons;
      nextSettings = <String, String>{
        ...nextSettings,
        'category_icons': encodedIcons,
      };
    }

    if (colorIndex != null &&
        colorIndex >= 0 &&
        colorIndex < CategoryVisuals.paletteOptions.length) {
      CategoryVisuals.setCustomColorIndex(cleanId, colorIndex);
      final Map<String, int> nextColors = <String, int>{
        ...state.categoryColorIndices,
        cleanId: colorIndex,
      };
      final String encodedColors = jsonEncode(nextColors);
      sheetUpdates['category_colors'] = encodedColors;
      nextSettings = <String, String>{
        ...nextSettings,
        'category_colors': encodedColors,
      };
    }

    if (sheetUpdates.isEmpty) return;

    if (state.isConnected) {
      try {
        await _repository.upsertSettings(sheetUpdates);
        state = state.copyWith(settings: nextSettings);
        await _persistFinancialCache();
      } catch (_) {
        state = state.copyWith(settings: nextSettings);
      }
    } else {
      state = state.copyWith(settings: nextSettings);
    }
  }

  /// Persists an optional category icon selection in `Settings!A:B` (`category_icons`)
  /// without modifying the 5-column `Categories!A:E` spreadsheet schema.
  Future<void> setCategoryIconKey(String categoryId, String iconKey) =>
      setCategoryVisual(categoryId: categoryId, iconKey: iconKey);

  void _hydrateCategoryVisuals(Map<String, String> settingsMap) {
    final String rawIcons = (settingsMap['category_icons'] ?? '').trim();
    if (rawIcons.isEmpty) {
      CategoryVisuals.hydrateCustomIconKeys(const <String, String>{});
    } else {
      try {
        final Object? decoded = jsonDecode(rawIcons);
        if (decoded is Map<String, dynamic>) {
          CategoryVisuals.hydrateCustomIconKeys(<String, String>{
            for (final MapEntry<String, dynamic> e in decoded.entries)
              if (e.value is String && '${e.value}'.trim().isNotEmpty)
                e.key: '${e.value}'.trim(),
          });
        }
      } catch (_) {}
    }

    final String rawColors = (settingsMap['category_colors'] ?? '').trim();
    if (rawColors.isEmpty) {
      CategoryVisuals.hydrateCustomColorIndices(const <String, int>{});
    } else {
      try {
        final Object? decoded = jsonDecode(rawColors);
        if (decoded is Map<String, dynamic>) {
          CategoryVisuals.hydrateCustomColorIndices(<String, int>{
            for (final MapEntry<String, dynamic> e in decoded.entries)
              if (e.value is num) e.key: (e.value as num).toInt(),
          });
        }
      } catch (_) {}
    }
  }

  static List<PersonModel> _mergePeopleWithLegacy(
    List<PersonModel> explicitPeople,
    Map<String, String> settings,
    List<exp.ExpenseTransaction> transactions,
  ) {
    final Map<String, PersonModel> byLowerName = <String, PersonModel>{};
    final Set<String> seenIds = <String>{};

    for (final PersonModel p in explicitPeople) {
      if (p.isSelf || !seenIds.add(p.id)) continue;
      byLowerName[p.name.trim().toLowerCase()] = p;
    }

    void addLegacyCandidate(String rawName) {
      final String clean = rawName.trim();
      final String lower = clean.toLowerCase();
      if (clean.isEmpty || lower == 'me' || byLowerName.containsKey(lower)) {
        return;
      }
      final String id = SharingCalculator.resolvePersonIdFromName(
        rawName: clean,
        people: explicitPeople,
      );
      if (id == PersonModel.selfId || !seenIds.add(id)) return;
      byLowerName[lower] = PersonModel(
        id: id,
        name: clean,
        status: PersonStatus.active,
      );
    }

    final String rawJson = (settings['saved_people'] ?? '').trim();
    if (rawJson.isNotEmpty) {
      try {
        final Object? decoded = jsonDecode(rawJson);
        if (decoded is List<dynamic>) {
          for (final dynamic item in decoded) {
            if (item is String) addLegacyCandidate(item);
          }
        }
      } catch (_) {}
    }

    for (final exp.ExpenseTransaction tx in transactions) {
      addLegacyCandidate(tx.paidBy);
      for (final String part in tx.paidFor.split(',')) {
        addLegacyCandidate(part);
      }
    }

    final List<PersonModel> sorted = byLowerName.values.toList(growable: false)
      ..sort(
        (PersonModel a, PersonModel b) =>
            a.name.toLowerCase().compareTo(b.name.toLowerCase()),
      );
    return sorted;
  }

  static List<String> _deriveRecentCategoryIds(
    List<exp.ExpenseTransaction> transactions,
  ) {
    final List<exp.ExpenseTransaction> sorted =
        List<exp.ExpenseTransaction>.of(transactions)..sort(
          (exp.ExpenseTransaction a, exp.ExpenseTransaction b) =>
              b.occurredAt.compareTo(a.occurredAt),
        );
    final List<String> recent = <String>[];
    final Set<String> seen = <String>{};
    for (final exp.ExpenseTransaction tx in sorted) {
      final String cid = tx.categoryId.trim();
      if (cid.isNotEmpty && seen.add(cid)) {
        recent.add(cid);
        if (recent.length >= 8) break;
      }
    }
    return recent;
  }

  static List<String> _pushRecentId(List<String> current, String id) {
    final String clean = id.trim();
    if (clean.isEmpty) return current;
    return <String>[
      clean,
      for (final String existing in current)
        if (existing != clean) existing,
    ].take(8).toList(growable: false);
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

  Future<void> safeSwitchSpreadsheet({
    required String targetSpreadsheetId,
    required String targetName,
    String ownerName = '',
    bool isAppCreated = false,
    WorkbookInspectionResult? approvedRepair,
  }) async {
    final String? previousId = state.spreadsheetId;
    final ExpenseDataState previousState = state;
    final String accountKey = _resolveAccountKey();
    final AccountSpreadsheetConnection? previousConn = _cacheManager
        .getAccountConnection(accountKey);
    final connRepo = ref.read(spreadsheetConnectionRepositoryProvider);

    state = state.copyWith(saving: true, clearError: true);
    try {
      if (approvedRepair != null && approvedRepair.canRepair) {
        await connRepo.repairWorkbookWithConsent(
          targetSpreadsheetId,
          approvedRepair,
        );
      }

      _repository.setConnectionId(targetSpreadsheetId);
      await _cacheManager.setSpreadsheetId(targetSpreadsheetId);
      await _cacheManager.setSpreadsheetName(targetName);
      await connRepo.persistActiveConnection(
        id: targetSpreadsheetId,
        name: targetName,
        ownerName: ownerName,
        isAppCreated: isAppCreated,
      );

      final ExpenseSnapshot snapshot = await _repository.loadSnapshot();
      final DateTime now = ref.read(clockProvider)();
      final String? currencyFromSheet = snapshot.settings['currency'];
      if (currencyFromSheet != null && currencyFromSheet.isNotEmpty) {
        await _cacheManager.setSelectedCurrency(currencyFromSheet);
      }
      await _cacheManager.setLastSyncTime(now);

      final account = _repository.account;
      _pendingUpsertsById.clear();
      _pendingDeletedIds.clear();
      _needsFollowUpRefresh = false;
      state = state.copyWith(
        spreadsheetId: targetSpreadsheetId,
        spreadsheetName: targetName,
        spreadsheetOwner: ownerName,
        isAppCreatedSpreadsheet: isAppCreated,
        schemaVersion: 1,
        accountId: account?.id ?? state.accountId,
        accountName: account?.displayName ?? state.accountName,
        accountEmail: account?.email ?? state.accountEmail,
        transactions: deduplicateExpenseTransactions(snapshot.transactions),
        categories: snapshot.categories,
        settings: snapshot.settings,
        budgets: snapshot.budgets,
        people: _mergePeopleWithLegacy(
          snapshot.people,
          snapshot.settings,
          snapshot.transactions,
        ),
        allocations: snapshot.allocations,
        settlements: snapshot.settlements,
        recentCategoryIds: _deriveRecentCategoryIds(snapshot.transactions),
        cachedCurrency: currencyFromSheet ?? _cacheManager.selectedCurrency,
        lastSyncTime: now,
        loading: false,
        saving: false,
        hasLoadedOnce: true,
        isFromCache: false,
        syncStatus: SyncStatus.synced,
        clearError: true,
      );
      await _persistFinancialCache(now: now);
    } catch (error) {
      // Automatic rollback to the previous connection & snapshot if switching fails.
      _repository.setConnectionId(previousId);
      if (previousId != null && previousId.isNotEmpty) {
        await _cacheManager.setSpreadsheetId(previousId);
        await _cacheManager.setSpreadsheetName(previousState.spreadsheetName);
        if (previousConn != null) {
          await _cacheManager.saveAccountConnection(previousConn);
        }
      } else {
        await _cacheManager.clearSpreadsheetConnectionOnly();
      }
      state = previousState.copyWith(saving: false, error: _message(error));
      rethrow;
    }
  }

  Future<void> deleteAppCreatedSpreadsheet({required bool permanent}) async {
    final String? id = state.spreadsheetId;
    if (id == null || id.isEmpty) {
      throw StateError('No connected spreadsheet to delete.');
    }
    await _runSaving(() async {
      await ref
          .read(spreadsheetConnectionProvider.notifier)
          .deleteConnectedAppSpreadsheet(id: id, permanent: permanent);
      _repository.setConnectionId(null);
      state = state.copyWith(
        clearSpreadsheetId: true,
        transactions: const <exp.ExpenseTransaction>[],
        categories: const <ExpenseCategory>[],
        settings: const <String, String>{},
        budgets: const <String, int>{},
        people: const <PersonModel>[],
        allocations: const <ExpenseAllocationModel>[],
        settlements: const <SettlementModel>[],
        recentCategoryIds: const <String>[],
        recentPersonIds: const <String>[],
        hasLoadedOnce: false,
        isFromCache: false,
        syncStatus: SyncStatus.idle,
        clearLastSync: true,
        clearError: true,
      );
    });
  }

  Future<void> disconnect() async {
    state = state.copyWith(loading: true, clearError: true);
    try {
      final String accountKey = _resolveAccountKey();
      final String? email =
          state.accountEmail ?? _cacheManager.connectedAccountEmail;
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
      state = state.copyWith(
        saving: false,
        failure: mapGoogleFailure(error),
        error: _message(error),
      );
      rethrow;
    }
  }

  void _watchConnectivityForRetry() {
    _connectivityMonitor.watchUntilOnline(
      onReconnected: () {
        if (state.isConnected && state.syncStatus == SyncStatus.offline) {
          unawaited(refresh(force: true));
        }
      },
    );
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
    return mapGoogleFailure(error).message;
  }
}
