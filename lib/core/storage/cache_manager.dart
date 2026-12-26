import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../models/expense_allocation_model.dart';
import '../../models/expense_category.dart';
import '../../models/expense_transaction.dart';
import '../../models/person_model.dart';
import '../../models/repayment_model.dart';
import '../../models/repayment_payment_model.dart';
import '../../models/settlement_model.dart';
import '../utils/transaction_deduplicator.dart';
import 'cache_config.dart';

/// Non-sensitive account-scoped Google Spreadsheet connection metadata.
class AccountSpreadsheetConnection {
  const AccountSpreadsheetConnection({
    required this.accountId,
    required this.accountEmail,
    required this.spreadsheetId,
    required this.spreadsheetName,
    this.parentFolderId = '',
    this.ownerName = '',
    this.isAppCreated = false,
    required this.financialYear,
    this.connectionStatus = 'connected',
    this.schemaVersion = 1,
    this.lastValidatedAt,
    this.lastSyncedAt,
  });

  final String accountId;
  final String accountEmail;
  final String spreadsheetId;
  final String spreadsheetName;
  final String parentFolderId;
  final String ownerName;
  final bool isAppCreated;
  final int financialYear;
  final String connectionStatus;
  final int schemaVersion;
  final DateTime? lastValidatedAt;
  final DateTime? lastSyncedAt;

  AccountSpreadsheetConnection copyWith({
    String? spreadsheetName,
    String? parentFolderId,
    String? ownerName,
    bool? isAppCreated,
    int? financialYear,
    String? connectionStatus,
    int? schemaVersion,
    DateTime? lastValidatedAt,
    DateTime? lastSyncedAt,
  }) => AccountSpreadsheetConnection(
    accountId: accountId,
    accountEmail: accountEmail,
    spreadsheetId: spreadsheetId,
    spreadsheetName: spreadsheetName ?? this.spreadsheetName,
    parentFolderId: parentFolderId ?? this.parentFolderId,
    ownerName: ownerName ?? this.ownerName,
    isAppCreated: isAppCreated ?? this.isAppCreated,
    financialYear: financialYear ?? this.financialYear,
    connectionStatus: connectionStatus ?? this.connectionStatus,
    schemaVersion: schemaVersion ?? this.schemaVersion,
    lastValidatedAt: lastValidatedAt ?? this.lastValidatedAt,
    lastSyncedAt: lastSyncedAt ?? this.lastSyncedAt,
  );

  Map<String, Object?> toJson() => <String, Object?>{
    'accountId': accountId,
    'accountEmail': accountEmail,
    'spreadsheetId': spreadsheetId,
    'spreadsheetName': spreadsheetName,
    'parentFolderId': parentFolderId,
    'ownerName': ownerName,
    'isAppCreated': isAppCreated,
    'financialYear': financialYear,
    'connectionStatus': connectionStatus,
    'schemaVersion': schemaVersion,
    'lastValidatedAt': lastValidatedAt?.toUtc().toIso8601String(),
    'lastSyncedAt': lastSyncedAt?.toUtc().toIso8601String(),
  };

  factory AccountSpreadsheetConnection.fromJson(Map<String, dynamic> json) {
    DateTime? parseDt(Object? raw) =>
        raw is String && raw.isNotEmpty ? DateTime.tryParse(raw) : null;
    return AccountSpreadsheetConnection(
      accountId: '${json['accountId'] ?? ''}',
      accountEmail: '${json['accountEmail'] ?? ''}',
      spreadsheetId: '${json['spreadsheetId'] ?? ''}',
      spreadsheetName: '${json['spreadsheetName'] ?? ''}',
      parentFolderId: '${json['parentFolderId'] ?? ''}',
      ownerName: '${json['ownerName'] ?? ''}',
      isAppCreated: json['isAppCreated'] == true,
      financialYear:
          (json['financialYear'] as num?)?.toInt() ?? DateTime.now().year,
      connectionStatus: '${json['connectionStatus'] ?? 'connected'}',
      schemaVersion: (json['schemaVersion'] as num?)?.toInt() ?? 1,
      lastValidatedAt: parseDt(json['lastValidatedAt']),
      lastSyncedAt: parseDt(json['lastSyncedAt']),
    );
  }
}

/// Structured local cache of financial data synced from Google Sheets.
/// Serves as a fast cache-first read layer; Google Sheets remains authoritative.
class CachedFinancialSnapshot {
  const CachedFinancialSnapshot({
    required this.spreadsheetId,
    required this.accountId,
    required this.transactions,
    required this.categories,
    required this.settings,
    required this.budgets,
    required this.cachedAt,
    this.people = const <PersonModel>[],
    this.allocations = const <ExpenseAllocationModel>[],
    this.settlements = const <SettlementModel>[],
    this.repayments = const <RepaymentModel>[],
    this.repaymentPayments = const <RepaymentPaymentModel>[],
    this.transactionsSyncedAt,
    this.categoriesSyncedAt,
    this.summarySyncedAt,
    this.cacheVersion = CachePolicyConfig.cacheFormatVersion,
  });

  final String spreadsheetId;
  final String accountId;
  final List<ExpenseTransaction> transactions;
  final List<ExpenseCategory> categories;
  final Map<String, String> settings;
  final Map<String, int> budgets;
  final List<PersonModel> people;
  final List<ExpenseAllocationModel> allocations;
  final List<SettlementModel> settlements;
  final List<RepaymentModel> repayments;
  final List<RepaymentPaymentModel> repaymentPayments;
  final DateTime cachedAt;
  final DateTime? transactionsSyncedAt;
  final DateTime? categoriesSyncedAt;
  final DateTime? summarySyncedAt;
  final int cacheVersion;

  bool isDashboardStale([DateTime? now]) {
    final DateTime reference = summarySyncedAt ?? cachedAt;
    return (now ?? DateTime.now()).difference(reference) >
        CachePolicyConfig.dashboardRefreshInterval;
  }

  bool isTransactionsStale([DateTime? now]) {
    final DateTime reference = transactionsSyncedAt ?? cachedAt;
    return (now ?? DateTime.now()).difference(reference) >
        CachePolicyConfig.transactionsRefreshInterval;
  }

  bool isCategoriesStale([DateTime? now]) {
    final DateTime reference = categoriesSyncedAt ?? cachedAt;
    return (now ?? DateTime.now()).difference(reference) >
        CachePolicyConfig.categoriesRefreshInterval;
  }

  Map<String, Object?> toJson() => <String, Object?>{
    'cacheVersion': cacheVersion,
    'spreadsheetId': spreadsheetId,
    'accountId': accountId,
    'cachedAt': cachedAt.toUtc().toIso8601String(),
    'transactionsSyncedAt': transactionsSyncedAt?.toUtc().toIso8601String(),
    'categoriesSyncedAt': categoriesSyncedAt?.toUtc().toIso8601String(),
    'summarySyncedAt': summarySyncedAt?.toUtc().toIso8601String(),
    'settings': settings,
    'budgets': budgets,
    'transactions': <Map<String, Object?>>[
      for (final ExpenseTransaction tx in deduplicateExpenseTransactions(
        transactions,
      ))
        <String, Object?>{
          'id': tx.id,
          'type': tx.type.name,
          'title': tx.title,
          'amountMinor': tx.amountMinor,
          'categoryId': tx.categoryId,
          'categoryName': tx.categoryName,
          'occurredAt': tx.occurredAt.toIso8601String(),
          'paymentMethod': tx.paymentMethod,
          'notes': tx.notes,
          'updatedAt': tx.updatedAt,
          'paidBy': tx.paidBy,
          'paidFor': tx.paidFor,
          'paidById': tx.paidById,
          'paidForIds': tx.paidForIds,
          'splitMethod': tx.splitMethod.name,
          'allocationRef': tx.allocationRef,
          'incomeFrom': tx.incomeFrom,
          'incomeById': tx.incomeById,
          'receivedById': tx.receivedById,
          'incomeRelationshipType': tx.incomeRelationshipType.name,
          'relatedSettlementId': tx.relatedSettlementId,
        },
    ],
    'categories': <Map<String, Object?>>[
      for (final ExpenseCategory cat in categories)
        <String, Object?>{
          'id': cat.id,
          'name': cat.name,
          'type': cat.type,
          'isActive': cat.isActive,
          'monthlyBudgetMinor': cat.monthlyBudgetMinor,
        },
    ],
    'people': <Map<String, Object?>>[
      for (final PersonModel p in people) p.toJson(),
    ],
    'allocations': <Map<String, Object?>>[
      for (final ExpenseAllocationModel a in allocations) a.toJson(),
    ],
    'settlements': <Map<String, Object?>>[
      for (final SettlementModel s in settlements) s.toJson(),
    ],
    'repayments': <Map<String, Object?>>[
      for (final RepaymentModel r in repayments) r.toJson(),
    ],
    'repaymentPayments': <Map<String, Object?>>[
      for (final RepaymentPaymentModel p in repaymentPayments) p.toJson(),
    ],
  };

  String toJsonString() => jsonEncode(toJson());

  static CachedFinancialSnapshot? tryFromJsonString(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    try {
      final Object? decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return null;
      if ((decoded['cacheVersion'] as num?)?.toInt() !=
          CachePolicyConfig.cacheFormatVersion) {
        return null;
      }
      DateTime? parseDt(Object? v) =>
          v is String && v.isNotEmpty ? DateTime.tryParse(v) : null;
      final List<dynamic> txRaw =
          decoded['transactions'] as List<dynamic>? ?? const <dynamic>[];
      final List<dynamic> catRaw =
          decoded['categories'] as List<dynamic>? ?? const <dynamic>[];
      final List<dynamic> peopleRaw =
          decoded['people'] as List<dynamic>? ?? const <dynamic>[];
      final List<dynamic> allocRaw =
          decoded['allocations'] as List<dynamic>? ?? const <dynamic>[];
      final List<dynamic> settleRaw =
          decoded['settlements'] as List<dynamic>? ?? const <dynamic>[];
      final List<dynamic> repayRaw =
          decoded['repayments'] as List<dynamic>? ?? const <dynamic>[];
      final List<dynamic> repayPayRaw =
          decoded['repaymentPayments'] as List<dynamic>? ?? const <dynamic>[];
      final Map<String, dynamic> settingsRaw =
          decoded['settings'] as Map<String, dynamic>? ??
          const <String, dynamic>{};
      final Map<String, dynamic> budgetsRaw =
          decoded['budgets'] as Map<String, dynamic>? ??
          const <String, dynamic>{};

      return CachedFinancialSnapshot(
        spreadsheetId: '${decoded['spreadsheetId'] ?? ''}',
        accountId: '${decoded['accountId'] ?? ''}',
        cachedAt: parseDt(decoded['cachedAt']) ?? DateTime.now(),
        transactionsSyncedAt: parseDt(decoded['transactionsSyncedAt']),
        categoriesSyncedAt: parseDt(decoded['categoriesSyncedAt']),
        summarySyncedAt: parseDt(decoded['summarySyncedAt']),
        settings: <String, String>{
          for (final MapEntry<String, dynamic> e in settingsRaw.entries)
            e.key: '${e.value ?? ''}',
        },
        budgets: <String, int>{
          for (final MapEntry<String, dynamic> e in budgetsRaw.entries)
            e.key: (e.value as num?)?.toInt() ?? 0,
        },
        people: <PersonModel>[
          for (final dynamic item in peopleRaw)
            if (item is Map<String, dynamic>) PersonModel.fromJson(item),
        ],
        allocations: <ExpenseAllocationModel>[
          for (final dynamic item in allocRaw)
            if (item is Map<String, dynamic>)
              ExpenseAllocationModel.fromJson(item),
        ],
        settlements: <SettlementModel>[
          for (final dynamic item in settleRaw)
            if (item is Map<String, dynamic>) SettlementModel.fromJson(item),
        ],
        repayments: <RepaymentModel>[
          for (final dynamic item in repayRaw)
            if (item is Map<String, dynamic>) RepaymentModel.fromJson(item),
        ],
        repaymentPayments: <RepaymentPaymentModel>[
          for (final dynamic item in repayPayRaw)
            if (item is Map<String, dynamic>)
              RepaymentPaymentModel.fromJson(item),
        ],
        transactions: deduplicateExpenseTransactions(<ExpenseTransaction>[
          for (final dynamic item in txRaw)
            if (item is Map<String, dynamic>)
              ExpenseTransaction(
                id: '${item['id'] ?? ''}'.trim(),
                type: '${item['type']}' == 'income'
                    ? TransactionType.income
                    : TransactionType.expense,
                title: '${item['title'] ?? ''}',
                amountMinor: (item['amountMinor'] as num?)?.toInt() ?? 0,
                categoryId: '${item['categoryId'] ?? ''}',
                categoryName: '${item['categoryName'] ?? ''}',
                occurredAt:
                    DateTime.tryParse('${item['occurredAt'] ?? ''}') ??
                    DateTime.fromMillisecondsSinceEpoch(0),
                paymentMethod: '${item['paymentMethod'] ?? ''}',
                notes: '${item['notes'] ?? ''}',
                updatedAt: '${item['updatedAt'] ?? ''}',
                paidBy: '${item['paidBy'] ?? ''}'.trim().isEmpty
                    ? 'Me'
                    : '${item['paidBy']}'.trim(),
                paidFor: '${item['paidFor'] ?? ''}'.trim().isEmpty
                    ? 'Me'
                    : '${item['paidFor']}'.trim(),
                paidById: '${item['paidById'] ?? ''}'.trim(),
                paidForIds:
                    (item['paidForIds'] as List<dynamic>? ?? const <dynamic>[])
                        .map((dynamic e) => '$e'.trim())
                        .where((String s) => s.isNotEmpty)
                        .toList(growable: false),
                splitMethod: SplitMethodX.fromStorage(
                  '${item['splitMethod'] ?? ''}',
                ),
                allocationRef: '${item['allocationRef'] ?? ''}'.trim(),
                incomeFrom: '${item['incomeFrom'] ?? ''}'.trim(),
                incomeById: '${item['incomeById'] ?? ''}'.trim(),
                receivedById: '${item['receivedById'] ?? ''}'.trim(),
                incomeRelationshipType: IncomeRelationshipType.fromStorage(
                  '${item['incomeRelationshipType'] ?? ''}',
                ),
                relatedSettlementId: '${item['relatedSettlementId'] ?? ''}'
                    .trim(),
              ),
        ]),
        categories: <ExpenseCategory>[
          for (final dynamic item in catRaw)
            if (item is Map<String, dynamic>)
              ExpenseCategory(
                id: '${item['id'] ?? ''}',
                name: '${item['name'] ?? ''}',
                type: '${item['type'] ?? 'expense'}',
                isActive: item['isActive'] != false,
                monthlyBudgetMinor:
                    (item['monthlyBudgetMinor'] as num?)?.toInt() ?? 0,
              ),
        ],
      );
    } catch (_) {
      return null;
    }
  }
}

/// Manages lightweight settings, account-scoped connection metadata,
/// and structured financial cache in private application storage.
///
/// SECURITY: No Google password, access token, refresh token, or OAuth
/// client secret is ever persisted here. Google Sign-In SDK manages all tokens.
abstract interface class CacheManager {
  String? get spreadsheetId;
  String? get spreadsheetName;
  String? get connectedAccountEmail;
  String? get connectedAccountId;
  String? get authenticatedAccountId;
  String? get accountDisplayName;
  String? get accountPhotoUrl;
  int? get selectedFinancialYear;
  DateTime? get lastActiveTimestamp;
  DateTime? get loginTimestamp;
  bool get hasCorruptedLastActiveTimestamp;
  String get sessionStatus;
  String get selectedCurrency;
  DateTime? get lastSyncTime;
  int get schemaVersion;
  String? get lastDashboardFilterMonth;
  String? get lastRestorableTab;
  bool get onboardingComplete;
  bool get notificationsEnabled;

  Future<void> setSpreadsheetId(String? id);
  Future<void> setSpreadsheetName(String? name);
  Future<void> setConnectedAccountEmail(String? email);
  Future<void> setConnectedAccountId(String? id);
  Future<void> setAuthenticatedAccountId(String? id);
  Future<void> setAccountDisplayName(String? name);
  Future<void> setAccountPhotoUrl(String? url);
  Future<void> setSelectedFinancialYear(int? year);
  Future<void> setLastActiveTimestamp(DateTime? timestamp);
  Future<void> setLoginTimestamp(DateTime? timestamp);
  Future<void> recordActivity(DateTime now);
  Future<void> setSessionStatus(String status);
  bool isInactivityExpired(DateTime now);
  Future<void> clearSessionOnLogout({
    bool clearAccountCache = true,
    String status = 'signed_out',
  });
  Future<void> setSelectedCurrency(String currency);
  Future<void> setLastSyncTime(DateTime time);
  Future<void> setSchemaVersion(int version);
  Future<void> setLastDashboardFilterMonth(String? month);
  Future<void> setLastRestorableTab(String? route);
  Future<void> clearTemporaryScreenState();
  Future<void> setOnboardingComplete(bool complete);
  Future<void> setNotificationsEnabled(bool enabled);
  Future<void> clearConnection();
  Future<void> clearSpreadsheetConnectionOnly();

  AccountSpreadsheetConnection? getAccountConnection(String accountKey);
  Future<void> saveAccountConnection(AccountSpreadsheetConnection connection);
  Future<void> removeAccountConnection(String accountKey);

  CachedFinancialSnapshot? getFinancialCache(
    String accountKey,
    String spreadsheetId,
  );
  Future<void> saveFinancialCache(CachedFinancialSnapshot snapshot);
  Future<void> clearFinancialCache(String accountKey, String spreadsheetId);
  Future<void> clearAccountData(String accountKey);

  String? getCustomString(String key);
  Future<void> setCustomString(String key, String? value);
  int? getCustomInt(String key);
  Future<void> setCustomInt(String key, int? value);
  bool? getCustomBool(String key);
  Future<void> setCustomBool(String key, bool? value);
}

String _normalizeKeyPart(String raw) =>
    raw.trim().toLowerCase().replaceAll(RegExp(r'[^a-z0-9._-]'), '_');

class SharedPreferencesCacheManager implements CacheManager {
  SharedPreferencesCacheManager(this._prefs);

  final SharedPreferences _prefs;
  DateTime? _lastRecordedActivityUtc;

  static const String _keySpreadsheetId = 'connected_spreadsheet_id';
  static const String _keySpreadsheetName = 'connected_spreadsheet_name';
  static const String _keySelectedSpreadsheetId = 'selected_spreadsheet_id';
  static const String _keySelectedSpreadsheetName = 'selected_spreadsheet_name';
  static const String _keySelectedFinancialYear = 'selected_financial_year';
  static const String _keyAccountEmail = 'connected_account_email';
  static const String _keyAccountId = 'connected_account_id';
  static const String _keyAuthenticatedAccountId = 'authenticated_account_id';
  static const String _keyAccountDisplayName = 'connected_account_display_name';
  static const String _keyAccountPhotoUrl = 'connected_account_photo_url';
  static const String _keyLastActiveTimestamp = 'last_active_timestamp';
  static const String _keyLoginTimestamp = 'login_timestamp';
  static const String _keySessionStatus = 'session_status';
  static const String _keyCurrency = 'cached_selected_currency';
  static const String _keyLastSyncMillis = 'last_successful_sync_time_millis';
  static const String _keySchemaVersion = 'cached_schema_version';
  static const String _keyDashboardFilterMonth = 'last_dashboard_filter_month';
  static const String _keyRestorableTab = 'nav_pref_last_restorable_tab';
  static const String _tempScreenStatePrefix = 'temp_screen_';
  static const Set<String> allowedRestorableTabs = <String>{
    '/home',
    '/journal',
    '/analytics',
    '/settings',
  };
  static const String _keyOnboardingComplete = 'onboarding_complete';
  static const String _keyNotificationsEnabled = 'notifications_enabled';

  static String _accountConnKey(String accountKey) =>
      'selected_spreadsheet_${_normalizeKeyPart(accountKey)}';

  static String _financialCacheKey(String accountKey, String spreadsheetId) =>
      'financial_cache_${_normalizeKeyPart(accountKey)}_${_normalizeKeyPart(spreadsheetId)}';

  @override
  String? get spreadsheetId =>
      _prefs.getString(_keySelectedSpreadsheetId) ??
      _prefs.getString(_keySpreadsheetId);

  @override
  String? get spreadsheetName =>
      _prefs.getString(_keySelectedSpreadsheetName) ??
      _prefs.getString(_keySpreadsheetName);

  @override
  String? get connectedAccountEmail => _prefs.getString(_keyAccountEmail);

  @override
  String? get connectedAccountId =>
      _prefs.getString(_keyAuthenticatedAccountId) ??
      _prefs.getString(_keyAccountId);

  @override
  String? get authenticatedAccountId =>
      _prefs.getString(_keyAuthenticatedAccountId) ??
      _prefs.getString(_keyAccountId);

  @override
  String? get accountDisplayName => _prefs.getString(_keyAccountDisplayName);

  @override
  String? get accountPhotoUrl => _prefs.getString(_keyAccountPhotoUrl);

  @override
  int? get selectedFinancialYear => _prefs.getInt(_keySelectedFinancialYear);

  @override
  bool get hasCorruptedLastActiveTimestamp {
    if (!_prefs.containsKey(_keyLastActiveTimestamp)) return false;
    final Object? raw = _prefs.get(_keyLastActiveTimestamp);
    if (raw is! String || raw.trim().isEmpty) return true;
    return DateTime.tryParse(raw.trim()) == null;
  }

  @override
  DateTime? get lastActiveTimestamp {
    if (!_prefs.containsKey(_keyLastActiveTimestamp)) return null;
    final Object? raw = _prefs.get(_keyLastActiveTimestamp);
    if (raw is! String || raw.trim().isEmpty) return null;
    return DateTime.tryParse(raw.trim())?.toUtc();
  }

  @override
  DateTime? get loginTimestamp {
    if (!_prefs.containsKey(_keyLoginTimestamp)) return null;
    final Object? raw = _prefs.get(_keyLoginTimestamp);
    if (raw is! String || raw.trim().isEmpty) return null;
    return DateTime.tryParse(raw.trim())?.toUtc();
  }

  @override
  String get sessionStatus =>
      _prefs.getString(_keySessionStatus) ?? 'signed_out';

  @override
  String get selectedCurrency => _prefs.getString(_keyCurrency) ?? 'INR';

  @override
  DateTime? get lastSyncTime {
    final millis = _prefs.getInt(_keyLastSyncMillis);
    return millis != null ? DateTime.fromMillisecondsSinceEpoch(millis) : null;
  }

  @override
  int get schemaVersion => _prefs.getInt(_keySchemaVersion) ?? 1;

  @override
  String? get lastDashboardFilterMonth =>
      _prefs.getString(_keyDashboardFilterMonth);

  @override
  String? get lastRestorableTab {
    final String? saved = _prefs.getString(_keyRestorableTab)?.trim();
    if (saved == null || !allowedRestorableTabs.contains(saved)) {
      return null;
    }
    return saved;
  }

  @override
  bool get onboardingComplete =>
      _prefs.getBool(_keyOnboardingComplete) ?? false;

  @override
  bool get notificationsEnabled =>
      _prefs.getBool(_keyNotificationsEnabled) ?? true;

  @override
  Future<void> setSpreadsheetId(String? id) async {
    if (id == null || id.isEmpty) {
      await _prefs.remove(_keySpreadsheetId);
      await _prefs.remove(_keySelectedSpreadsheetId);
    } else {
      await _prefs.setString(_keySpreadsheetId, id);
      await _prefs.setString(_keySelectedSpreadsheetId, id);
    }
  }

  @override
  Future<void> setSpreadsheetName(String? name) async {
    if (name == null || name.isEmpty) {
      await _prefs.remove(_keySpreadsheetName);
      await _prefs.remove(_keySelectedSpreadsheetName);
    } else {
      await _prefs.setString(_keySpreadsheetName, name);
      await _prefs.setString(_keySelectedSpreadsheetName, name);
    }
  }

  @override
  Future<void> setConnectedAccountEmail(String? email) async {
    if (email == null) {
      await _prefs.remove(_keyAccountEmail);
    } else {
      await _prefs.setString(_keyAccountEmail, email);
    }
  }

  @override
  Future<void> setConnectedAccountId(String? id) async {
    if (id == null || id.isEmpty) {
      await _prefs.remove(_keyAccountId);
      await _prefs.remove(_keyAuthenticatedAccountId);
    } else {
      await _prefs.setString(_keyAccountId, id);
      await _prefs.setString(_keyAuthenticatedAccountId, id);
    }
  }

  @override
  Future<void> setAuthenticatedAccountId(String? id) =>
      setConnectedAccountId(id);

  @override
  Future<void> setAccountDisplayName(String? name) async {
    if (name == null || name.isEmpty) {
      if (_prefs.containsKey(_keyAccountDisplayName)) {
        await _prefs.remove(_keyAccountDisplayName);
      }
    } else if (_prefs.getString(_keyAccountDisplayName) != name) {
      await _prefs.setString(_keyAccountDisplayName, name);
    }
  }

  @override
  Future<void> setAccountPhotoUrl(String? url) async {
    if (url == null || url.isEmpty) {
      if (_prefs.containsKey(_keyAccountPhotoUrl)) {
        await _prefs.remove(_keyAccountPhotoUrl);
      }
    } else if (_prefs.getString(_keyAccountPhotoUrl) != url) {
      await _prefs.setString(_keyAccountPhotoUrl, url);
    }
  }

  @override
  Future<void> setSelectedFinancialYear(int? year) async {
    if (year == null) {
      await _prefs.remove(_keySelectedFinancialYear);
    } else {
      await _prefs.setInt(_keySelectedFinancialYear, year);
    }
  }

  @override
  Future<void> setLastActiveTimestamp(DateTime? timestamp) async {
    if (timestamp == null) {
      _lastRecordedActivityUtc = null;
      await _prefs.remove(_keyLastActiveTimestamp);
    } else {
      final DateTime utc = timestamp.toUtc();
      _lastRecordedActivityUtc = utc;
      await _prefs.setString(_keyLastActiveTimestamp, utc.toIso8601String());
    }
  }

  @override
  Future<void> setLoginTimestamp(DateTime? timestamp) async {
    if (timestamp == null) {
      await _prefs.remove(_keyLoginTimestamp);
    } else {
      await _prefs.setString(
        _keyLoginTimestamp,
        timestamp.toUtc().toIso8601String(),
      );
    }
  }

  @override
  Future<void> recordActivity(DateTime now) async {
    final DateTime utcNow = now.toUtc();
    final DateTime? last = _lastRecordedActivityUtc ?? lastActiveTimestamp;
    if (last != null &&
        _prefs.containsKey(_keyLastActiveTimestamp) &&
        utcNow.difference(last).abs() < const Duration(seconds: 30)) {
      _lastRecordedActivityUtc = last;
      return;
    }
    await setLastActiveTimestamp(utcNow);
  }

  @override
  Future<void> setSessionStatus(String status) async {
    if (_prefs.getString(_keySessionStatus) == status) return;
    await _prefs.setString(_keySessionStatus, status);
  }

  @override
  bool isInactivityExpired(DateTime now) {
    if (sessionStatus == 'expired') return true;
    if (hasCorruptedLastActiveTimestamp) return true;
    final DateTime? lastActive = lastActiveTimestamp;
    if (lastActive == null) {
      return sessionStatus == 'active';
    }
    final Duration elapsed = now.toUtc().difference(lastActive.toUtc());
    return elapsed >= inactivityTimeout;
  }

  @override
  Future<void> clearSessionOnLogout({
    bool clearAccountCache = true,
    String status = 'signed_out',
  }) async {
    final String? accountId = authenticatedAccountId;
    final String? email = connectedAccountEmail;
    if (clearAccountCache) {
      if (accountId != null && accountId.isNotEmpty) {
        await clearAccountData(accountId);
      }
      if (email != null && email.isNotEmpty) {
        await clearAccountData(email);
      }
    }
    await clearConnection();
    _lastRecordedActivityUtc = null;
    await _prefs.remove(_keyLastActiveTimestamp);
    await _prefs.remove(_keyLoginTimestamp);
    await _prefs.remove(_keySelectedFinancialYear);
    await _prefs.remove(_keyRestorableTab);
    await clearTemporaryScreenState();
    if (_prefs.getString(_keySessionStatus) != status) {
      await _prefs.setString(_keySessionStatus, status);
    }
  }

  @override
  Future<void> setSelectedCurrency(String currency) async {
    if (_prefs.getString(_keyCurrency) == currency) return;
    await _prefs.setString(_keyCurrency, currency);
  }

  @override
  Future<void> setLastSyncTime(DateTime time) async {
    await _prefs.setInt(_keyLastSyncMillis, time.millisecondsSinceEpoch);
  }

  @override
  Future<void> setSchemaVersion(int version) async {
    if (_prefs.getInt(_keySchemaVersion) == version) return;
    await _prefs.setInt(_keySchemaVersion, version);
  }

  @override
  Future<void> setLastDashboardFilterMonth(String? month) async {
    if (month == null) {
      if (_prefs.containsKey(_keyDashboardFilterMonth)) {
        await _prefs.remove(_keyDashboardFilterMonth);
      }
    } else if (_prefs.getString(_keyDashboardFilterMonth) != month) {
      await _prefs.setString(_keyDashboardFilterMonth, month);
    }
  }

  @override
  Future<void> setLastRestorableTab(String? route) async {
    if (route == null) {
      if (_prefs.containsKey(_keyRestorableTab)) {
        await _prefs.remove(_keyRestorableTab);
      }
      return;
    }
    final String clean = route.trim();
    if (!allowedRestorableTabs.contains(clean)) {
      return;
    }
    if (_prefs.getString(_keyRestorableTab) != clean) {
      await _prefs.setString(_keyRestorableTab, clean);
    }
  }

  @override
  Future<void> clearTemporaryScreenState() async {
    final List<String> keys = _prefs.getKeys().toList(growable: false);
    for (final String key in keys) {
      if (key.startsWith(_tempScreenStatePrefix)) {
        await _prefs.remove(key);
      }
    }
  }

  @override
  Future<void> setOnboardingComplete(bool complete) async {
    if (_prefs.getBool(_keyOnboardingComplete) == complete) return;
    await _prefs.setBool(_keyOnboardingComplete, complete);
  }

  @override
  Future<void> setNotificationsEnabled(bool enabled) async {
    if (_prefs.getBool(_keyNotificationsEnabled) == enabled) return;
    await _prefs.setBool(_keyNotificationsEnabled, enabled);
  }

  @override
  Future<void> clearConnection() async {
    await _prefs.remove(_keySpreadsheetId);
    await _prefs.remove(_keySpreadsheetName);
    await _prefs.remove(_keySelectedSpreadsheetId);
    await _prefs.remove(_keySelectedSpreadsheetName);
    await _prefs.remove(_keyAccountEmail);
    await _prefs.remove(_keyAccountId);
    await _prefs.remove(_keyAuthenticatedAccountId);
    await _prefs.remove(_keyAccountDisplayName);
    await _prefs.remove(_keyAccountPhotoUrl);
    await _prefs.remove(_keySelectedFinancialYear);
    await _prefs.remove(_keyLastSyncMillis);
  }

  @override
  Future<void> clearSpreadsheetConnectionOnly() async {
    final String? sheetId = spreadsheetId;
    final String? accountId = authenticatedAccountId;
    final String? email = connectedAccountEmail;
    if (sheetId != null && sheetId.isNotEmpty) {
      if (accountId != null && accountId.isNotEmpty) {
        await clearFinancialCache(accountId, sheetId);
      }
      if (email != null && email.isNotEmpty) {
        await clearFinancialCache(email, sheetId);
      }
    }
    await _prefs.remove(_keySpreadsheetId);
    await _prefs.remove(_keySpreadsheetName);
    await _prefs.remove(_keySelectedSpreadsheetId);
    await _prefs.remove(_keySelectedSpreadsheetName);
    await _prefs.remove(_keySelectedFinancialYear);
    await _prefs.remove(_keyLastSyncMillis);
  }

  @override
  AccountSpreadsheetConnection? getAccountConnection(String accountKey) {
    if (accountKey.trim().isEmpty) return null;
    final String? raw = _prefs.getString(_accountConnKey(accountKey));
    if (raw == null || raw.isEmpty) return null;
    try {
      final Object? decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return null;
      return AccountSpreadsheetConnection.fromJson(decoded);
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> saveAccountConnection(
    AccountSpreadsheetConnection connection,
  ) async {
    final String encoded = jsonEncode(connection.toJson());
    if (connection.accountId.isNotEmpty) {
      await _prefs.setString(_accountConnKey(connection.accountId), encoded);
    }
    if (connection.accountEmail.isNotEmpty) {
      await _prefs.setString(_accountConnKey(connection.accountEmail), encoded);
    }
    if (connection.connectionStatus == 'connected') {
      await setSpreadsheetId(connection.spreadsheetId);
      await setSpreadsheetName(connection.spreadsheetName);
      await _prefs.setInt(_keySelectedFinancialYear, connection.financialYear);
    } else {
      await clearSpreadsheetConnectionOnly();
    }
    if (connection.accountEmail.isNotEmpty) {
      await _prefs.setString(_keyAccountEmail, connection.accountEmail);
    }
    if (connection.accountId.isNotEmpty) {
      await setAuthenticatedAccountId(connection.accountId);
    }
    await _prefs.setInt(_keySchemaVersion, connection.schemaVersion);
  }

  @override
  Future<void> removeAccountConnection(String accountKey) async {
    if (accountKey.trim().isEmpty) return;
    await _prefs.remove(_accountConnKey(accountKey));
  }

  @override
  CachedFinancialSnapshot? getFinancialCache(
    String accountKey,
    String spreadsheetId,
  ) {
    if (accountKey.trim().isEmpty || spreadsheetId.trim().isEmpty) return null;
    final String? raw = _prefs.getString(
      _financialCacheKey(accountKey, spreadsheetId),
    );
    return CachedFinancialSnapshot.tryFromJsonString(raw);
  }

  @override
  Future<void> saveFinancialCache(CachedFinancialSnapshot snapshot) async {
    if (snapshot.accountId.trim().isEmpty ||
        snapshot.spreadsheetId.trim().isEmpty) {
      return;
    }
    await _prefs.setString(
      _financialCacheKey(snapshot.accountId, snapshot.spreadsheetId),
      jsonEncode(snapshot.toJson()),
    );
  }

  @override
  Future<void> clearFinancialCache(
    String accountKey,
    String spreadsheetId,
  ) async {
    if (accountKey.trim().isEmpty || spreadsheetId.trim().isEmpty) return;
    await _prefs.remove(_financialCacheKey(accountKey, spreadsheetId));
  }

  @override
  Future<void> clearAccountData(String accountKey) async {
    final String prefix = 'financial_cache_${_normalizeKeyPart(accountKey)}_';
    final List<String> keys = _prefs.getKeys().toList(growable: false);
    for (final String key in keys) {
      if (key.startsWith(prefix)) {
        await _prefs.remove(key);
      }
    }
    await removeAccountConnection(accountKey);
  }

  @override
  String? getCustomString(String key) => _prefs.getString(key);

  @override
  Future<void> setCustomString(String key, String? value) async {
    if (value == null) {
      await _prefs.remove(key);
    } else {
      await _prefs.setString(key, value);
    }
  }

  @override
  int? getCustomInt(String key) => _prefs.getInt(key);

  @override
  Future<void> setCustomInt(String key, int? value) async {
    if (value == null) {
      await _prefs.remove(key);
    } else {
      await _prefs.setInt(key, value);
    }
  }

  @override
  bool? getCustomBool(String key) => _prefs.getBool(key);

  @override
  Future<void> setCustomBool(String key, bool? value) async {
    if (value == null) {
      await _prefs.remove(key);
    } else {
      await _prefs.setBool(key, value);
    }
  }
}

class InMemoryCacheManager implements CacheManager {
  String? _spreadsheetId;
  String? _spreadsheetName;
  String? _accountEmail;
  String? _accountId;
  String? _accountDisplayName;
  String? _accountPhotoUrl;
  int? _selectedFinancialYear;
  DateTime? _lastActiveTimestamp;
  DateTime? _loginTimestamp;
  bool _corruptedLastActive = false;
  String _sessionStatus = 'signed_out';
  String _currency = 'INR';
  DateTime? _lastSyncTime;
  int _schemaVersion = 1;
  String? _dashboardFilterMonth;
  String? _lastRestorableTab;
  bool _onboardingComplete = false;
  bool _notificationsEnabled = true;

  final Map<String, AccountSpreadsheetConnection> _accountConnections =
      <String, AccountSpreadsheetConnection>{};
  final Map<String, CachedFinancialSnapshot> _financialCaches =
      <String, CachedFinancialSnapshot>{};
  final Map<String, Object> _customValues = <String, Object>{};

  @override
  String? get spreadsheetId => _spreadsheetId;

  @override
  String? get spreadsheetName => _spreadsheetName;

  @override
  String? get connectedAccountEmail => _accountEmail;

  @override
  String? get connectedAccountId => _accountId;

  @override
  String? get authenticatedAccountId => _accountId;

  @override
  String? get accountDisplayName => _accountDisplayName;

  @override
  String? get accountPhotoUrl => _accountPhotoUrl;

  @override
  int? get selectedFinancialYear => _selectedFinancialYear;

  @override
  DateTime? get lastActiveTimestamp => _lastActiveTimestamp;

  @override
  DateTime? get loginTimestamp => _loginTimestamp;

  @override
  bool get hasCorruptedLastActiveTimestamp => _corruptedLastActive;

  @override
  String get sessionStatus => _sessionStatus;

  @override
  String get selectedCurrency => _currency;

  @override
  DateTime? get lastSyncTime => _lastSyncTime;

  @override
  int get schemaVersion => _schemaVersion;

  @override
  String? get lastDashboardFilterMonth => _dashboardFilterMonth;

  @override
  String? get lastRestorableTab =>
      SharedPreferencesCacheManager.allowedRestorableTabs.contains(
        _lastRestorableTab,
      )
      ? _lastRestorableTab
      : null;

  @override
  Future<void> setLastDashboardFilterMonth(String? month) async {
    _dashboardFilterMonth = month;
  }

  @override
  Future<void> setLastRestorableTab(String? route) async {
    if (route == null) {
      _lastRestorableTab = null;
      return;
    }
    final String clean = route.trim();
    if (SharedPreferencesCacheManager.allowedRestorableTabs.contains(clean)) {
      _lastRestorableTab = clean;
    }
  }

  @override
  Future<void> clearTemporaryScreenState() async {
    _customValues.removeWhere(
      (String k, _) =>
          k.startsWith(SharedPreferencesCacheManager._tempScreenStatePrefix),
    );
  }

  @override
  bool get onboardingComplete => _onboardingComplete;

  @override
  bool get notificationsEnabled => _notificationsEnabled;

  @override
  Future<void> setSpreadsheetId(String? id) async {
    _spreadsheetId = id;
  }

  @override
  Future<void> setSpreadsheetName(String? name) async {
    _spreadsheetName = name;
  }

  @override
  Future<void> setConnectedAccountEmail(String? email) async {
    _accountEmail = email;
  }

  @override
  Future<void> setConnectedAccountId(String? id) async {
    _accountId = (id == null || id.isEmpty) ? null : id;
  }

  @override
  Future<void> setAuthenticatedAccountId(String? id) =>
      setConnectedAccountId(id);

  @override
  Future<void> setAccountDisplayName(String? name) async {
    _accountDisplayName = (name == null || name.isEmpty) ? null : name;
  }

  @override
  Future<void> setAccountPhotoUrl(String? url) async {
    _accountPhotoUrl = (url == null || url.isEmpty) ? null : url;
  }

  @override
  Future<void> setSelectedFinancialYear(int? year) async {
    _selectedFinancialYear = year;
  }

  @override
  Future<void> setLastActiveTimestamp(DateTime? timestamp) async {
    _corruptedLastActive = false;
    _lastActiveTimestamp = timestamp?.toUtc();
  }

  @override
  Future<void> setLoginTimestamp(DateTime? timestamp) async {
    _loginTimestamp = timestamp?.toUtc();
  }

  /// Test helper to simulate a corrupted timestamp stored on disk.
  void simulateCorruptedLastActiveTimestamp() {
    _corruptedLastActive = true;
    _lastActiveTimestamp = null;
  }

  @override
  Future<void> recordActivity(DateTime now) async {
    await setLastActiveTimestamp(now);
  }

  @override
  Future<void> setSessionStatus(String status) async {
    _sessionStatus = status;
  }

  @override
  bool isInactivityExpired(DateTime now) {
    if (_sessionStatus == 'expired') return true;
    if (_corruptedLastActive) return true;
    final DateTime? lastActive = _lastActiveTimestamp;
    if (lastActive == null) {
      return _sessionStatus == 'active';
    }
    return now.toUtc().difference(lastActive.toUtc()) >= inactivityTimeout;
  }

  @override
  Future<void> clearSessionOnLogout({
    bool clearAccountCache = true,
    String status = 'signed_out',
  }) async {
    final String? id = _accountId;
    final String? email = _accountEmail;
    if (clearAccountCache) {
      if (id != null && id.isNotEmpty) {
        await clearAccountData(id);
      }
      if (email != null && email.isNotEmpty) {
        await clearAccountData(email);
      }
    }
    await clearConnection();
    _lastActiveTimestamp = null;
    _loginTimestamp = null;
    _corruptedLastActive = false;
    _selectedFinancialYear = null;
    _sessionStatus = status;
  }

  @override
  Future<void> setSelectedCurrency(String currency) async {
    _currency = currency;
  }

  @override
  Future<void> setLastSyncTime(DateTime time) async {
    _lastSyncTime = time;
  }

  @override
  Future<void> setSchemaVersion(int version) async {
    _schemaVersion = version;
  }

  @override
  Future<void> setOnboardingComplete(bool complete) async {
    _onboardingComplete = complete;
  }

  @override
  Future<void> setNotificationsEnabled(bool enabled) async {
    _notificationsEnabled = enabled;
  }

  @override
  Future<void> clearConnection() async {
    _spreadsheetId = null;
    _spreadsheetName = null;
    _accountEmail = null;
    _accountId = null;
    _accountDisplayName = null;
    _accountPhotoUrl = null;
    _selectedFinancialYear = null;
    _lastSyncTime = null;
  }

  @override
  Future<void> clearSpreadsheetConnectionOnly() async {
    final String? sheetId = _spreadsheetId;
    final String? accountId = _accountId;
    final String? email = _accountEmail;
    if (sheetId != null && sheetId.isNotEmpty) {
      if (accountId != null && accountId.isNotEmpty) {
        await clearFinancialCache(accountId, sheetId);
      }
      if (email != null && email.isNotEmpty) {
        await clearFinancialCache(email, sheetId);
      }
    }
    _spreadsheetId = null;
    _spreadsheetName = null;
    _selectedFinancialYear = null;
    _lastSyncTime = null;
  }

  @override
  AccountSpreadsheetConnection? getAccountConnection(String accountKey) =>
      _accountConnections[_normalizeKeyPart(accountKey)];

  @override
  Future<void> saveAccountConnection(
    AccountSpreadsheetConnection connection,
  ) async {
    if (connection.accountId.isNotEmpty) {
      _accountConnections[_normalizeKeyPart(connection.accountId)] = connection;
    }
    if (connection.accountEmail.isNotEmpty) {
      _accountConnections[_normalizeKeyPart(connection.accountEmail)] =
          connection;
    }
    if (connection.connectionStatus == 'connected') {
      _spreadsheetId = connection.spreadsheetId;
      _spreadsheetName = connection.spreadsheetName;
      _selectedFinancialYear = connection.financialYear;
    } else {
      _spreadsheetId = null;
      _spreadsheetName = null;
      _selectedFinancialYear = null;
    }
    if (connection.accountEmail.isNotEmpty) {
      _accountEmail = connection.accountEmail;
    }
    if (connection.accountId.isNotEmpty) {
      _accountId = connection.accountId;
    }
    _schemaVersion = connection.schemaVersion;
  }

  @override
  Future<void> removeAccountConnection(String accountKey) async {
    _accountConnections.remove(_normalizeKeyPart(accountKey));
  }

  @override
  CachedFinancialSnapshot? getFinancialCache(
    String accountKey,
    String spreadsheetId,
  ) =>
      _financialCaches['${_normalizeKeyPart(accountKey)}_${_normalizeKeyPart(spreadsheetId)}'];

  @override
  Future<void> saveFinancialCache(CachedFinancialSnapshot snapshot) async {
    if (snapshot.accountId.trim().isEmpty ||
        snapshot.spreadsheetId.trim().isEmpty) {
      return;
    }
    _financialCaches['${_normalizeKeyPart(snapshot.accountId)}_${_normalizeKeyPart(snapshot.spreadsheetId)}'] =
        snapshot;
  }

  @override
  Future<void> clearFinancialCache(
    String accountKey,
    String spreadsheetId,
  ) async {
    _financialCaches.remove(
      '${_normalizeKeyPart(accountKey)}_${_normalizeKeyPart(spreadsheetId)}',
    );
  }

  @override
  Future<void> clearAccountData(String accountKey) async {
    final String prefix = '${_normalizeKeyPart(accountKey)}_';
    _financialCaches.removeWhere((String key, _) => key.startsWith(prefix));
    _accountConnections.remove(_normalizeKeyPart(accountKey));
  }

  @override
  String? getCustomString(String key) {
    final Object? raw = _customValues[key];
    return raw is String ? raw : null;
  }

  @override
  Future<void> setCustomString(String key, String? value) async {
    if (value == null) {
      _customValues.remove(key);
    } else {
      _customValues[key] = value;
    }
  }

  @override
  int? getCustomInt(String key) {
    final Object? raw = _customValues[key];
    return raw is int ? raw : null;
  }

  @override
  Future<void> setCustomInt(String key, int? value) async {
    if (value == null) {
      _customValues.remove(key);
    } else {
      _customValues[key] = value;
    }
  }

  @override
  bool? getCustomBool(String key) {
    final Object? raw = _customValues[key];
    return raw is bool ? raw : null;
  }

  @override
  Future<void> setCustomBool(String key, bool? value) async {
    if (value == null) {
      _customValues.remove(key);
    } else {
      _customValues[key] = value;
    }
  }
}

/// Riverpod provider for [CacheManager]. Defaults to [InMemoryCacheManager] if
/// not overridden in [ProviderScope].
final Provider<CacheManager> cacheManagerProvider = Provider<CacheManager>((
  Ref ref,
) {
  return InMemoryCacheManager();
});
