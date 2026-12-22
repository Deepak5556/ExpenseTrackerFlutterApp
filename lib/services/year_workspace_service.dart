import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:googleapis/drive/v3.dart' as drive;
import 'package:googleapis_auth/googleapis_auth.dart' as google_auth;

import '../core/errors/app_failure.dart';
import '../core/storage/cache_config.dart';
import '../core/storage/cache_manager.dart';
import '../features/authentication/auth_controller.dart'
    show authControllerProvider, googleAuthServiceProvider;
import '../features/authentication/auth_state.dart';
import 'google_auth_service.dart';
import 'google_drive_service.dart';
import 'pdf_storage_service.dart';

/// Tracks automatic calendar-year folder organization (`ExpenseTracker/<year>/{Expense,Income,Reports,Backup}`),
/// New Year popup state (once per year per account), and offline-safe retry queuing.
class YearWorkspaceFolders {
  const YearWorkspaceFolders({
    required this.year,
    required this.yearFolderId,
    required this.expenseFolderId,
    required this.incomeFolderId,
    required this.reportsFolderId,
    required this.backupFolderId,
  });

  final int year;
  final String yearFolderId;
  final String expenseFolderId;
  final String incomeFolderId;
  final String reportsFolderId;
  final String backupFolderId;

  Map<String, Object?> toJson() => <String, Object?>{
    'year': year,
    'yearFolderId': yearFolderId,
    'expenseFolderId': expenseFolderId,
    'incomeFolderId': incomeFolderId,
    'reportsFolderId': reportsFolderId,
    'backupFolderId': backupFolderId,
  };

  factory YearWorkspaceFolders.fromJson(Map<String, dynamic> json) =>
      YearWorkspaceFolders(
        year: (json['year'] as num?)?.toInt() ?? DateTime.now().year,
        yearFolderId: '${json['yearFolderId'] ?? ''}',
        expenseFolderId: '${json['expenseFolderId'] ?? ''}',
        incomeFolderId: '${json['incomeFolderId'] ?? ''}',
        reportsFolderId: '${json['reportsFolderId'] ?? ''}',
        backupFolderId: '${json['backupFolderId'] ?? ''}',
      );
}

class YearTransitionCheckResult {
  const YearTransitionCheckResult({
    required this.currentYear,
    this.previousYear,
    required this.isYearRollover,
    required this.shouldShowPopup,
    required this.cloudInitialized,
    required this.cloudQueuedOffline,
    this.folders,
  });

  final int currentYear;
  final int? previousYear;
  final bool isYearRollover;
  final bool shouldShowPopup;
  final bool cloudInitialized;
  final bool cloudQueuedOffline;
  final YearWorkspaceFolders? folders;
}

final Provider<YearWorkspaceService> yearWorkspaceServiceProvider =
    Provider<YearWorkspaceService>(
      (Ref ref) => YearWorkspaceService(
        cacheManager: ref.watch(cacheManagerProvider),
        authService: ref.watch(googleAuthServiceProvider),
        clock: ref.watch(clockProvider),
      ),
    );

class YearWorkspaceService {
  YearWorkspaceService({
    required this._cacheManager,
    required this._authService,
    GoogleDriveService? driveService,
    PdfStorageService? pdfStorageService,
    DateTime Function()? clock,
  }) : _driveService = driveService ?? const GoogleDriveService(),
       _pdfStorageService = pdfStorageService ?? PdfStorageService(),
       _clock = clock ?? DateTime.now;

  static const List<String> subfolderNames = <String>[
    'Expense',
    'Income',
    'Reports',
    'Backup',
  ];

  final CacheManager _cacheManager;
  final GoogleAuthService _authService;
  final GoogleDriveService _driveService;
  final PdfStorageService _pdfStorageService;
  final DateTime Function() _clock;
  bool _syncInFlight = false;

  String _acctPart(String accountKey) {
    final String clean = accountKey.trim().toLowerCase();
    return clean.isEmpty
        ? 'default'
        : clean.replaceAll(RegExp(r'[^a-z0-9._-]'), '_');
  }

  String _lastActiveYearKey(String accountKey) =>
      'kanakupillai_last_active_year_v1_${_acctPart(accountKey)}';

  String _popupShownKey(int year, String accountKey) =>
      'kanakupillai_new_year_popup_v1_${year}_${_acctPart(accountKey)}';

  String _pendingYearInitKey(String accountKey) =>
      'kanakupillai_pending_year_init_v1_${_acctPart(accountKey)}';

  String _foldersCacheKey(int year, String accountKey) =>
      'kanakupillai_year_folders_v1_${year}_${_acctPart(accountKey)}';

  String _knownYearsKey(String accountKey) =>
      'kanakupillai_known_years_v1_${_acctPart(accountKey)}';

  List<int> getKnownYears(String accountKey) {
    final int current = _clock().year;
    final String? raw = _cacheManager.getCustomString(
      _knownYearsKey(accountKey),
    );
    final Set<int> years = <int>{current};
    final int? selected = _cacheManager.selectedFinancialYear;
    if (selected != null && selected >= 2020 && selected <= current + 1) {
      years.add(selected);
    }
    if (raw != null && raw.trim().isNotEmpty) {
      try {
        final List<dynamic> decoded = jsonDecode(raw) as List<dynamic>;
        for (final dynamic item in decoded) {
          if (item is num) years.add(item.toInt());
        }
      } catch (_) {}
    }
    final List<int> sorted = years.toList()
      ..sort((int a, int b) => b.compareTo(a));
    return sorted;
  }

  Future<void> _recordKnownYear(int year, String accountKey) async {
    final Set<int> years = <int>{...getKnownYears(accountKey), year};
    final List<int> sorted = years.toList()
      ..sort((int a, int b) => b.compareTo(a));
    await _cacheManager.setCustomString(
      _knownYearsKey(accountKey),
      jsonEncode(sorted),
    );
  }

  YearWorkspaceFolders? getCachedYearFolders(int year, String accountKey) {
    final String? raw = _cacheManager.getCustomString(
      _foldersCacheKey(year, accountKey),
    );
    if (raw == null || raw.trim().isEmpty) return null;
    try {
      return YearWorkspaceFolders.fromJson(
        jsonDecode(raw) as Map<String, dynamic>,
      );
    } catch (_) {
      return null;
    }
  }

  Future<void> _cacheYearFolders(
    YearWorkspaceFolders folders,
    String accountKey,
  ) async {
    await _cacheManager.setCustomString(
      _foldersCacheKey(folders.year, accountKey),
      jsonEncode(folders.toJson()),
    );
  }

  Future<void> markPopupShown({
    required String accountKey,
    required int year,
  }) => _cacheManager.setCustomBool(_popupShownKey(year, accountKey), true);

  bool hasShownPopup({required String accountKey, required int year}) =>
      _cacheManager.getCustomBool(_popupShownKey(year, accountKey)) ?? false;

  int? getPendingCloudInitYear(String accountKey) =>
      _cacheManager.getCustomInt(_pendingYearInitKey(accountKey));

  /// Checks whether the calendar year changed since the last session for [accountKey],
  /// prepares local PDF year folders immediately, initializes `ExpenseTracker/<year>`
  /// plus `{Expense, Income, Reports, Backup}` on Google Drive idempotently, and queues
  /// cloud setup cleanly if currently offline.
  Future<YearTransitionCheckResult> checkAndPrepareYearTransition({
    required String accountKey,
    bool attemptCloudSync = true,
  }) async {
    final int currentYear = _clock().year;
    final int? recordedLastYear = _cacheManager.getCustomInt(
      _lastActiveYearKey(accountKey),
    );
    final int? previousYear =
        recordedLastYear ?? _cacheManager.selectedFinancialYear;
    final bool isRollover = previousYear != null && currentYear > previousYear;

    if (previousYear != null) {
      await _recordKnownYear(previousYear, accountKey);
    }
    await _recordKnownYear(currentYear, accountKey);
    await _cacheManager.setCustomInt(
      _lastActiveYearKey(accountKey),
      currentYear,
    );

    // Ensure local PDF storage year directory exists without failing offline.
    try {
      await _pdfStorageService.getYearDirectory(currentYear);
    } on FileSystemException catch (_) {
    } catch (_) {}

    final bool popupAlreadyShown = hasShownPopup(
      accountKey: accountKey,
      year: currentYear,
    );
    final bool shouldShowPopup = isRollover && !popupAlreadyShown;

    YearWorkspaceFolders? folders = getCachedYearFolders(
      currentYear,
      accountKey,
    );
    bool cloudInitialized = folders != null;
    bool cloudQueuedOffline =
        getPendingCloudInitYear(accountKey) == currentYear;

    final bool needsCloudInit =
        !cloudInitialized || isRollover || cloudQueuedOffline;
    if (needsCloudInit) {
      if (!attemptCloudSync) {
        await _cacheManager.setCustomInt(
          _pendingYearInitKey(accountKey),
          currentYear,
        );
        cloudQueuedOffline = true;
      } else {
        try {
          folders = await ensureCloudYearWorkspace(
            year: currentYear,
            accountKey: accountKey,
          );
          cloudInitialized = true;
          cloudQueuedOffline = false;
          await _cacheManager.setCustomInt(
            _pendingYearInitKey(accountKey),
            null,
          );
        } catch (error) {
          final AppFailure failure = mapGoogleFailure(
            error,
            stage: 'folder_lookup',
          );
          if (failure.kind == AppFailureKind.network ||
              failure.kind == AppFailureKind.timeout ||
              failure.kind == AppFailureKind.server ||
              failure.kind == AppFailureKind.rateLimit) {
            await _cacheManager.setCustomInt(
              _pendingYearInitKey(accountKey),
              currentYear,
            );
            cloudQueuedOffline = true;
          }
        }
      }
    }

    return YearTransitionCheckResult(
      currentYear: currentYear,
      previousYear: previousYear,
      isYearRollover: isRollover,
      shouldShowPopup: shouldShowPopup,
      cloudInitialized: cloudInitialized,
      cloudQueuedOffline: cloudQueuedOffline,
      folders: folders,
    );
  }

  /// Creates or reuses `ExpenseTracker/<year>` and its 4 standard subfolders:
  /// `Expense`, `Income`, `Reports`, and `Backup` idempotently.
  Future<YearWorkspaceFolders> ensureCloudYearWorkspace({
    required int year,
    required String accountKey,
  }) async {
    final google_auth.AuthClient client = await _authService.authorizedClient();
    try {
      final drive.File yearFolder = await _driveService.getOrCreateYearFolder(
        client,
        year: year,
      );
      final String? yearFolderId = yearFolder.id;
      if (yearFolderId == null || yearFolderId.isEmpty) {
        throw StateError('Drive did not return a valid year folder ID.');
      }
      final drive.File expenseFolder = await _driveService.getOrCreateFolder(
        client,
        'Expense',
        parentId: yearFolderId,
      );
      final drive.File incomeFolder = await _driveService.getOrCreateFolder(
        client,
        'Income',
        parentId: yearFolderId,
      );
      final drive.File reportsFolder = await _driveService.getOrCreateFolder(
        client,
        'Reports',
        parentId: yearFolderId,
      );
      final drive.File backupFolder = await _driveService.getOrCreateFolder(
        client,
        'Backup',
        parentId: yearFolderId,
      );

      final YearWorkspaceFolders result = YearWorkspaceFolders(
        year: year,
        yearFolderId: yearFolderId,
        expenseFolderId: expenseFolder.id ?? '',
        incomeFolderId: incomeFolder.id ?? '',
        reportsFolderId: reportsFolder.id ?? '',
        backupFolderId: backupFolder.id ?? '',
      );
      await _cacheYearFolders(result, accountKey);
      await _recordKnownYear(year, accountKey);
      await _cacheManager.setCustomInt(_pendingYearInitKey(accountKey), null);
      return result;
    } finally {
      client.close();
    }
  }

  /// Replays any offline-queued year workspace initialization once connectivity resumes.
  Future<YearWorkspaceFolders?> retryPendingYearInit({
    required String accountKey,
  }) async {
    if (_syncInFlight) return null;
    final int? pendingYear = getPendingCloudInitYear(accountKey);
    if (pendingYear == null) return null;
    _syncInFlight = true;
    try {
      return await ensureCloudYearWorkspace(
        year: pendingYear,
        accountKey: accountKey,
      );
    } catch (_) {
      return null;
    } finally {
      _syncInFlight = false;
    }
  }
}

/// Resolves the active account identifier from Auth or Cache without sensitive tokens.
String resolveActiveAccountKeyFrom({
  required AuthState auth,
  required CacheManager cache,
}) {
  final String? fromAuth = auth.account?.id ?? auth.account?.email;
  if (fromAuth != null && fromAuth.trim().isNotEmpty) return fromAuth.trim();
  return cache.connectedAccountId ??
      cache.authenticatedAccountId ??
      cache.connectedAccountEmail ??
      'default';
}

/// Resolves the active account identifier from a Riverpod [Ref].
String resolveActiveAccountKey(Ref ref) => resolveActiveAccountKeyFrom(
  auth: ref.read(authControllerProvider),
  cache: ref.read(cacheManagerProvider),
);

/// Provider exposing the active non-sensitive account key for UI widgets (`WidgetRef`).
final Provider<String> activeAccountKeyProvider = Provider<String>((Ref ref) {
  return resolveActiveAccountKeyFrom(
    auth: ref.watch(authControllerProvider),
    cache: ref.watch(cacheManagerProvider),
  );
});
