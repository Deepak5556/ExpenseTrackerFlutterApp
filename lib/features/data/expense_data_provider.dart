import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/errors/app_failure.dart';
import '../../core/errors/auth_failure.dart';
import '../../core/storage/cache_config.dart';
import '../../core/storage/cache_manager.dart';
import '../../core/utils/category_visuals.dart';
import '../../core/utils/transaction_deduplicator.dart';
import '../../models/category_model.dart';
import '../../models/expense_category.dart';
import '../../models/expense_transaction.dart' as exp;
import '../../models/transaction_model.dart' as v4;
import '../../repositories/category_repository.dart';
import '../../repositories/expense_repository.dart';
import '../../repositories/expense_repository_v4.dart';
import '../../repositories/settings_repository.dart';
import '../../repositories/sheets_repositories.dart';
import '../../services/connectivity_monitor.dart';
import '../../services/google_sheets_service.dart';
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
    this.lastSyncTime,
    this.cachedCurrency,
    this.error,
    this.failure,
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
  final DateTime? lastSyncTime;
  final String? cachedCurrency;
  final String? error;
  final AppFailure? failure;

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

    for (final exp.ExpenseTransaction tx in transactions) {
      addCandidate(tx.paidBy);
      addCandidate(tx.paidFor);
    }

    final List<String> sorted = byLower.values.toList(growable: false)
      ..sort((String a, String b) => a.toLowerCase().compareTo(b.toLowerCase()));
    return sorted;
  }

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
    DateTime? lastSyncTime,
    String? cachedCurrency,
    String? error,
    AppFailure? failure,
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
    lastSyncTime: clearLastSync ? null : lastSyncTime ?? this.lastSyncTime,
    cachedCurrency: cachedCurrency ?? this.cachedCurrency,
    error: clearError ? null : error ?? this.error,
    failure: clearError ? null : failure ?? this.failure,
  );
}

class ExpenseDataController extends Notifier<ExpenseDataState> {
  late ExpenseRepository _repository;
  late CacheManager _cacheManager;
  late ConnectivityMonitor _connectivityMonitor;
  bool _initializationStarted = false;
  bool _isRefreshing = false;
  Future<void>? _inFlightInit;
  Future<void>? _inFlightRefresh;
  int _mutationSeq = 0;
  final Map<String, exp.ExpenseTransaction> _pendingUpsertsById =
      <String, exp.ExpenseTransaction>{};
  final Set<String> _pendingDeletedIds = <String>{};
  final Set<String> _seededProfileKeys = <String>{};
  bool _needsFollowUpRefresh = false;

  @override
  ExpenseDataState build() {
    _repository = ref.watch(expenseRepositoryProvider);
    _cacheManager = ref.watch(cacheManagerProvider);
    _connectivityMonitor = ref.watch(connectivityMonitorProvider);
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
        cachedCurrency:
            cachedSnapshot.settings['currency'] ??
            _cacheManager.selectedCurrency,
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
      spreadsheetOwner: scopedConn?.ownerName,
      isAppCreatedSpreadsheet: scopedConn?.isAppCreated ?? false,
      schemaVersion: scopedConn?.schemaVersion ?? _cacheManager.schemaVersion,
      accountId: _cacheManager.connectedAccountId,
      accountName: _cacheManager.accountDisplayName,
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
      state = state.copyWith(
        transactions: syncedTransactions,
        categories: snapshot.categories,
        settings: resolvedSettings,
        budgets: snapshot.budgets,
        cachedCurrency: currencyFromSheet ?? _cacheManager.selectedCurrency,
        lastSyncTime: now,
        loading: false,
        hasLoadedOnce: true,
        isFromCache: false,
        syncStatus: SyncStatus.synced,
        clearError: true,
      );
      _connectivityMonitor.stop();

      await _persistFinancialCache(now: now);
    } catch (error) {
      _needsFollowUpRefresh = false;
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
    if (_isRefreshing && cleanId.isNotEmpty) {
      _pendingUpsertsById.remove(cleanId);
      _pendingDeletedIds.add(cleanId);
    }
    state = state.copyWith(
      transactions: state.transactions
          .where((t) => t.id.trim() != cleanId)
          .toList(growable: false),
      syncStatus: SyncStatus.synced,
    );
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
      );
      state = state.copyWith(
        transactions: upsertExpenseTransaction(state.transactions, item),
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
    final item = state.transactions
        .where((transaction) => transaction.id.trim() == cleanId)
        .firstOrNull;
    if (item == null) {
      throw StateError('Transaction is not loaded. Refresh and try again.');
    }
    await _runSaving(() async {
      _mutationSeq++;
      await _repository.deleteTransaction(
        id,
        expectedUpdatedAt: item.updatedAt,
      );
      state = state.copyWith(
        transactions: state.transactions
            .where((transaction) => transaction.id.trim() != cleanId)
            .toList(growable: false),
        syncStatus: SyncStatus.synced,
      );
      await _persistFinancialCache();
    });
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
      throw const FormatException('Profile name must be 60 characters or less.');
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

  /// Adds a unique saved person (`saved_people` in Google Sheets `Settings!A:B`),
  /// rejecting empty or case-insensitive duplicate names and `'Me'`.
  Future<String> addPerson(String rawName) async {
    final String trimmed = rawName.trim();
    if (trimmed.isEmpty) {
      throw const FormatException('Person name is required.');
    }
    if (trimmed.length > 50) {
      throw const FormatException('Person name must be 50 characters or less.');
    }
    final String lower = trimmed.toLowerCase();
    if (lower == 'me') {
      throw const FormatException('"Me" is already the default option.');
    }
    final List<String> current = state.savedPeople;
    if (current.any((String p) => p.trim().toLowerCase() == lower)) {
      throw FormatException('A person named "$trimmed" already exists.');
    }

    final List<String> nextPeople = <String>[...current, trimmed]
      ..sort((String a, String b) => a.toLowerCase().compareTo(b.toLowerCase()));
    final String encoded = jsonEncode(nextPeople);
    final Map<String, String> nextSettings = <String, String>{
      ...state.settings,
      'saved_people': encoded,
    };

    if (state.isConnected) {
      await _runSaving(() async {
        await _repository.upsertSettings(<String, Object?>{
          'saved_people': encoded,
        });
        state = state.copyWith(
          settings: nextSettings,
          syncStatus: SyncStatus.synced,
        );
        await _persistFinancialCache();
      });
    } else {
      state = state.copyWith(settings: nextSettings);
    }
    return trimmed;
  }

  /// Persists an optional category icon selection in `Settings!A:B` (`category_icons`)
  /// without modifying the 5-column `Categories!A:E` spreadsheet schema.
  Future<void> setCategoryIconKey(String categoryId, String iconKey) async {
    final String cleanId = categoryId.trim();
    if (cleanId.isEmpty || !CategoryVisuals.selectableIcons.containsKey(iconKey)) {
      return;
    }
    CategoryVisuals.setCustomIconKey(cleanId, iconKey);
    final Map<String, String> nextMap = <String, String>{
      ...state.categoryIconKeys,
      cleanId: iconKey,
    };
    final String encoded = jsonEncode(nextMap);
    final Map<String, String> nextSettings = <String, String>{
      ...state.settings,
      'category_icons': encoded,
    };
    if (state.isConnected) {
      try {
        await _repository.upsertSettings(<String, Object?>{
          'category_icons': encoded,
        });
        state = state.copyWith(settings: nextSettings);
        await _persistFinancialCache();
      } catch (_) {
        state = state.copyWith(settings: nextSettings);
      }
    } else {
      state = state.copyWith(settings: nextSettings);
    }
  }

  void _hydrateCategoryVisuals(Map<String, String> settingsMap) {
    final String raw = (settingsMap['category_icons'] ?? '').trim();
    if (raw.isEmpty) {
      CategoryVisuals.hydrateCustomIconKeys(const <String, String>{});
      return;
    }
    try {
      final Object? decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        CategoryVisuals.hydrateCustomIconKeys(<String, String>{
          for (final MapEntry<String, dynamic> e in decoded.entries)
            if (e.value is String && '${e.value}'.trim().isNotEmpty)
              e.key: '${e.value}'.trim(),
        });
      }
    } catch (_) {}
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
