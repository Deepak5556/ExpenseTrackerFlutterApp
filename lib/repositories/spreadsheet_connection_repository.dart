import 'dart:async';

import 'package:googleapis/drive/v3.dart' as drive;
import 'package:shared_preferences/shared_preferences.dart';

import '../core/errors/app_failure.dart';
import '../core/storage/cache_manager.dart';
import '../core/utils/google_retry.dart';
import '../core/utils/spreadsheet_url_parser.dart';
import '../services/google_auth_service.dart';
import '../services/google_drive_service.dart';
import '../services/google_sheets_service.dart';

enum SpreadsheetConnectionStatus {
  noSpreadsheet,
  creating,
  validating,
  ready,
  needsRepair,
  xlsxNotSupported,
  readOnlyNoEdit,
  missing,
  noPermission,
  failed,
}

class SpreadsheetConnectionSnapshot {
  const SpreadsheetConnectionSnapshot(
    this.status, {
    this.id,
    this.name,
    this.owner,
    this.isAppCreated = false,
    this.isTrashed = false,
    this.inspection,
    this.warning,
    this.failure,
    this.setupCompleted = false,
  });
  final SpreadsheetConnectionStatus status;
  final String? id;
  final String? name;
  final String? owner;
  final bool isAppCreated;
  final bool isTrashed;
  final WorkbookInspectionResult? inspection;
  final String? warning;
  final AppFailure? failure;
  final bool setupCompleted;
}

class SpreadsheetConnectionRepository {
  SpreadsheetConnectionRepository(
    this.auth, {
    GoogleDriveService driveService = const GoogleDriveService(),
    GoogleSheetsService sheetsService = const GoogleSheetsService(),
    CacheManager? cacheManager,
  }) : _drive = driveService,
       _sheets = sheetsService,
       _cache = cacheManager;

  final GoogleAuthService auth;
  final GoogleDriveService _drive;
  final GoogleSheetsService _sheets;
  final CacheManager? _cache;
  Future<SpreadsheetConnectionSnapshot>? _inFlight;

  static const String _idKey = 'connected_spreadsheet_id';
  static const String _nameKey = 'connected_spreadsheet_name';
  static const String _emailKey = 'connected_account_email';
  static const String _schemaKey = 'spreadsheet_schema_version';
  static const String _validatedKey = 'spreadsheet_last_validated_at';
  static const String _pendingIdPrefix = 'pending_setup_spreadsheet_id_';

  String _pendingKey() {
    final user = auth.account;
    final String raw = (user?.id.isNotEmpty ?? false)
        ? user!.id
        : (user?.email ?? 'default');
    return '$_pendingIdPrefix${raw.trim().toLowerCase()}';
  }

  Future<String?> loadPendingSetupSpreadsheetId() async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    final String? id = prefs.getString(_pendingKey());
    return (id != null && id.isNotEmpty) ? id : null;
  }

  Future<void> _savePendingSetupId(SharedPreferences prefs, String id) async {
    await prefs.setString(_pendingKey(), id);
  }

  Future<void> _clearPendingSetupId(SharedPreferences prefs) async {
    await prefs.remove(_pendingKey());
  }

  Future<drive.File> getOrCreateYearFolder({int? year}) async {
    try {
      final client = await auth.authorizedClient();
      try {
        return await _drive.getOrCreateYearFolder(client, year: year);
      } finally {
        client.close();
      }
    } catch (error) {
      throw mapGoogleFailure(error, stage: 'folder_lookup');
    }
  }

  Future<List<drive.File>> listCurrentYearSpreadsheets({
    int? year,
    String? folderId,
  }) async {
    try {
      final client = await auth.authorizedClient();
      try {
        final String? resolvedFolderId =
            (folderId != null && folderId.isNotEmpty)
            ? folderId
            : (await _drive.getOrCreateYearFolder(client, year: year)).id;
        if (resolvedFolderId == null || resolvedFolderId.isEmpty) {
          return <drive.File>[];
        }
        return await _drive.listSpreadsheetsInFolder(client, resolvedFolderId);
      } finally {
        client.close();
      }
    } catch (error) {
      throw mapGoogleFailure(error, stage: 'folder_lookup');
    }
  }

  Future<SpreadsheetConnectionSnapshot> selectExistingSpreadsheet(
    String id, {
    String? name,
    String? parentFolderId,
    int? year,
    void Function(SpreadsheetConnectionStatus)? onStatus,
  }) {
    final Future<SpreadsheetConnectionSnapshot>? active = _inFlight;
    if (active != null) return active;
    final Future<SpreadsheetConnectionSnapshot> run =
        _selectExistingSpreadsheet(
          id,
          name: name,
          parentFolderId: parentFolderId,
          year: year,
          onStatus: onStatus,
        );
    _inFlight = run;
    return run.whenComplete(() {
      if (identical(_inFlight, run)) _inFlight = null;
    });
  }

  Future<SpreadsheetConnectionSnapshot> _selectExistingSpreadsheet(
    String id, {
    String? name,
    String? parentFolderId,
    int? year,
    void Function(SpreadsheetConnectionStatus)? onStatus,
  }) async {
    if (id.trim().isEmpty) {
      return const SpreadsheetConnectionSnapshot(
        SpreadsheetConnectionStatus.failed,
        failure: AppFailure(
          AppFailureKind.invalid,
          'Invalid spreadsheet ID. Please select a valid Google Sheet.',
        ),
      );
    }
    final prefs = await SharedPreferences.getInstance();
    onStatus?.call(SpreadsheetConnectionStatus.validating);
    String stage = 'setup_verification';
    try {
      final client = await auth.authorizedClient();
      try {
        final drive.File metadata = await _drive.getFileMetadata(client, id);
        if (metadata.trashed == true) {
          await _markConnectionStatus('missing');
          return const SpreadsheetConnectionSnapshot(
            SpreadsheetConnectionStatus.missing,
            failure: AppFailure(
              AppFailureKind.missing,
              'This spreadsheet is in Google Drive Trash. Restore it or create a new one.',
            ),
          );
        }
        if (isXlsxFile(metadata)) {
          return const SpreadsheetConnectionSnapshot(
            SpreadsheetConnectionStatus.xlsxNotSupported,
            failure: AppFailure(
              AppFailureKind.invalid,
              'Excel (.xlsx/.xls) files are not supported by Google Sheets API. Convert to Google Sheets first.',
            ),
          );
        }
        final bool appCreated = GoogleDriveService.isAppCreatedSpreadsheet(
          metadata,
        );
        WorkbookInspectionResult inspection = await _sheets.inspectWorkbook(
          client,
          id,
        );
        if (inspection.headerConflicts.isNotEmpty) {
          return SpreadsheetConnectionSnapshot(
            SpreadsheetConnectionStatus.failed,
            id: id,
            name: name ?? metadata.name,
            inspection: inspection,
            failure: AppFailure(
              AppFailureKind.invalid,
              'Incompatible column headers in ${inspection.headerConflicts.join(', ')}. Choose another workbook or create a new one.',
            ),
          );
        }
        if (inspection.canRepair) {
          if (appCreated) {
            stage = 'worksheet_initialization';
            await _sheets.initialiseWorkbook(
              id,
              client: client,
              displayName: auth.account?.displayName ?? '',
              closeClient: false,
            );
            stage = 'setup_verification';
            inspection = await _sheets.inspectWorkbook(client, id);
          } else {
            return SpreadsheetConnectionSnapshot(
              SpreadsheetConnectionStatus.needsRepair,
              id: id,
              name: name ?? metadata.name,
              owner: resolveOwnerLabel(metadata),
              isAppCreated: appCreated,
              inspection: inspection,
              failure: const AppFailure(
                AppFailureKind.invalid,
                'This workbook is missing required tabs or headers.',
              ),
            );
          }
        }
        if (inspection.missingWorksheets.isNotEmpty ||
            inspection.missingHeaders.isNotEmpty) {
          throw StateError(
            'Could not verify required worksheets: ${inspection.missingWorksheets.join(', ')}.',
          );
        }

        final resolvedName = name ?? metadata.name ?? 'Expense_Tracker_Data';
        final resolvedParentId =
            parentFolderId ?? metadata.parents?.firstOrNull ?? '';
        final String owner = resolveOwnerLabel(metadata);
        await _save(
          id,
          prefs,
          name: resolvedName,
          parentFolderId: resolvedParentId,
          ownerName: owner,
          isAppCreated: appCreated,
          financialYear: year ?? DateTime.now().year,
        );
        await _clearPendingSetupId(prefs);
        return SpreadsheetConnectionSnapshot(
          SpreadsheetConnectionStatus.ready,
          id: id,
          name: resolvedName,
          owner: owner,
          isAppCreated: appCreated,
          inspection: inspection,
          setupCompleted: inspection.setupCompleted,
        );
      } finally {
        client.close();
      }
    } catch (error) {
      final failure = mapGoogleFailure(error, stage: stage);
      if (failure.kind == AppFailureKind.missing) {
        await _markConnectionStatus('missing');
      } else if (failure.kind == AppFailureKind.permission) {
        await _markConnectionStatus('revoked');
      }
      return SpreadsheetConnectionSnapshot(
        failure.kind == AppFailureKind.missing
            ? SpreadsheetConnectionStatus.missing
            : failure.kind == AppFailureKind.permission
            ? SpreadsheetConnectionStatus.noPermission
            : SpreadsheetConnectionStatus.failed,
        id: id,
        name: name,
        failure: failure,
      );
    }
  }

  Future<SpreadsheetConnectionSnapshot> createNewInYearFolder({
    required String folderId,
    required String name,
    int? year,
    void Function(SpreadsheetConnectionStatus)? onStatus,
  }) {
    final Future<SpreadsheetConnectionSnapshot>? active = _inFlight;
    if (active != null) return active;
    final Future<SpreadsheetConnectionSnapshot> run = _createNewInYearFolder(
      folderId: folderId,
      name: name,
      year: year,
      onStatus: onStatus,
    );
    _inFlight = run;
    return run.whenComplete(() {
      if (identical(_inFlight, run)) _inFlight = null;
    });
  }

  Future<SpreadsheetConnectionSnapshot> _createNewInYearFolder({
    required String folderId,
    required String name,
    int? year,
    void Function(SpreadsheetConnectionStatus)? onStatus,
  }) async {
    if (auth.account == null) {
      return const SpreadsheetConnectionSnapshot(
        SpreadsheetConnectionStatus.noPermission,
        failure: AppFailure(
          AppFailureKind.auth,
          'Google account session is not active. Reconnect and retry.',
        ),
      );
    }
    if (folderId.trim().isEmpty) {
      return const SpreadsheetConnectionSnapshot(
        SpreadsheetConnectionStatus.failed,
        failure: AppFailure(
          AppFailureKind.invalid,
          'Could not verify the ExpenseTracker year folder in Google Drive.',
        ),
      );
    }
    final prefs = await SharedPreferences.getInstance();
    String stage = 'spreadsheet_creation';
    String? spreadsheetId;
    String resolvedName = name;

    try {
      final client = await auth.authorizedClient();
      try {
        onStatus?.call(SpreadsheetConnectionStatus.creating);

        // Step 1: Recover an interrupted in-progress setup before creating a duplicate.
        final String? pendingId = await loadPendingSetupSpreadsheetId();
        if (pendingId != null) {
          try {
            final drive.File pendingMeta = await _drive.getFileMetadata(
              client,
              pendingId,
            );
            if (pendingMeta.trashed != true &&
                (pendingMeta.mimeType == null ||
                    pendingMeta.mimeType == spreadsheetMimeType)) {
              spreadsheetId = pendingMeta.id;
              resolvedName = pendingMeta.name ?? resolvedName;
            } else {
              await _clearPendingSetupId(prefs);
            }
          } catch (lookupError) {
            final AppFailure lookupFailure = mapGoogleFailure(lookupError);
            if (lookupFailure.kind == AppFailureKind.missing) {
              await _clearPendingSetupId(prefs);
            }
          }
        }

        // Also check Drive folder directly in case a prior timeout created the file
        // before the client received the response or saved pendingId.
        if (spreadsheetId == null) {
          final List<drive.File> existingInFolder = await _drive
              .listSpreadsheetsInFolder(client, folderId);
          for (final drive.File candidate in existingInFolder) {
            if (candidate.id != null &&
                candidate.id!.isNotEmpty &&
                GoogleDriveService.isAppCreatedSpreadsheet(candidate) &&
                (candidate.name ?? '').trim().toLowerCase() ==
                    name.trim().toLowerCase()) {
              spreadsheetId = candidate.id;
              resolvedName = candidate.name ?? resolvedName;
              await _savePendingSetupId(prefs, spreadsheetId!);
              break;
            }
          }
        }

        // Step 2: Create the Google Spreadsheet if no recoverable file exists.
        if (spreadsheetId == null) {
          try {
            final drive.File file = await _drive.createSpreadsheetInFolder(
              client,
              folderId: folderId,
              name: name,
            );
            final String? createdId = file.id;
            if (createdId == null || createdId.isEmpty) {
              throw const AppFailure(
                AppFailureKind.invalid,
                'Google Drive created the spreadsheet without a valid ID.',
              );
            }
            spreadsheetId = createdId;
            resolvedName = file.name ?? resolvedName;
            await _savePendingSetupId(prefs, spreadsheetId);
          } catch (createError) {
            final AppFailure createFailure = mapGoogleFailure(
              createError,
              stage: 'spreadsheet_creation',
            );
            if (createFailure.retryable) {
              final List<drive.File> folderFiles = await _drive
                  .listSpreadsheetsInFolder(client, folderId);
              final drive.File? recovered = folderFiles
                  .where(
                    (drive.File f) =>
                        f.id != null &&
                        f.id!.isNotEmpty &&
                        (f.name ?? '').trim().toLowerCase() ==
                            name.trim().toLowerCase(),
                  )
                  .firstOrNull;
              if (recovered != null) {
                spreadsheetId = recovered.id;
                resolvedName = recovered.name ?? resolvedName;
                await _savePendingSetupId(prefs, spreadsheetId!);
              } else {
                rethrow;
              }
            } else {
              rethrow;
            }
          }
        }

        // Step 3: Idempotently initialize Transactions, Settings, Categories, Budgets & verify.
        final user = auth.account;
        stage = 'worksheet_initialization';
        onStatus?.call(SpreadsheetConnectionStatus.validating);
        await _sheets.initialiseWorkbook(
          spreadsheetId,
          client: client,
          displayName: user?.displayName ?? '',
          closeClient: false,
        );

        stage = 'setup_verification';
        final WorkbookInspectionResult verification = await _sheets
            .inspectWorkbook(client, spreadsheetId);
        if (verification.missingWorksheets.isNotEmpty ||
            verification.missingHeaders.isNotEmpty) {
          throw StateError(
            'Could not verify spreadsheet structure (${verification.missingWorksheets.join(', ')}).',
          );
        }

        // Step 4: Persist verified connection metadata ONLY after initialization & verification succeed.
        await _save(
          spreadsheetId,
          prefs,
          name: resolvedName,
          parentFolderId: folderId,
          ownerName: user?.displayName ?? user?.email ?? '',
          isAppCreated: true,
          financialYear: year ?? DateTime.now().year,
        );
        await _clearPendingSetupId(prefs);

        return SpreadsheetConnectionSnapshot(
          SpreadsheetConnectionStatus.ready,
          id: spreadsheetId,
          name: resolvedName,
          owner: user?.displayName ?? user?.email ?? '',
          isAppCreated: true,
          inspection: verification,
          setupCompleted: verification.setupCompleted,
        );
      } finally {
        client.close();
      }
    } catch (error) {
      final AppFailure failure = mapGoogleFailure(error, stage: stage);
      return SpreadsheetConnectionSnapshot(
        failure.kind == AppFailureKind.permission
            ? SpreadsheetConnectionStatus.noPermission
            : SpreadsheetConnectionStatus.failed,
        id: spreadsheetId,
        name: resolvedName,
        failure: failure,
      );
    }
  }

  Future<SpreadsheetConnectionSnapshot> validateSavedConnection() async {
    final prefs = await SharedPreferences.getInstance();
    final user = auth.account;
    final AccountSpreadsheetConnection? scopedConn = user == null
        ? null
        : (_cache?.getAccountConnection(user.id) ??
              _cache?.getAccountConnection(user.email));

    final String? savedId =
        scopedConn?.spreadsheetId ?? prefs.getString(_idKey);
    final String? savedEmail =
        scopedConn?.accountEmail ?? prefs.getString(_emailKey);
    final String? currentEmail = user?.email;

    if (savedId == null || savedId.isEmpty) {
      return const SpreadsheetConnectionSnapshot(
        SpreadsheetConnectionStatus.noSpreadsheet,
      );
    }

    if (currentEmail != null &&
        savedEmail != null &&
        savedEmail.isNotEmpty &&
        currentEmail.toLowerCase() != savedEmail.toLowerCase()) {
      return const SpreadsheetConnectionSnapshot(
        SpreadsheetConnectionStatus.noSpreadsheet,
      );
    }

    try {
      final client = await auth.authorizedClient();
      try {
        final drive.File metadata = await _drive.getFileMetadata(
          client,
          savedId,
        );
        if (metadata.trashed == true) {
          await _markConnectionStatus('missing');
          return const SpreadsheetConnectionSnapshot(
            SpreadsheetConnectionStatus.missing,
          );
        }
        final bool complete = await retryGoogleRequest(
          () => _sheets.validatePhase3Workbook(savedId, client: client),
        );
        final String resolvedName =
            metadata.name ??
            scopedConn?.spreadsheetName ??
            prefs.getString(_nameKey) ??
            '';
        final String owner = resolveOwnerLabel(metadata);
        final bool appCreated = GoogleDriveService.isAppCreatedSpreadsheet(
          metadata,
        );
        await _save(
          savedId,
          prefs,
          name: resolvedName,
          parentFolderId:
              metadata.parents?.firstOrNull ?? scopedConn?.parentFolderId ?? '',
          ownerName: owner,
          isAppCreated: appCreated,
          financialYear: scopedConn?.financialYear ?? DateTime.now().year,
        );
        return SpreadsheetConnectionSnapshot(
          SpreadsheetConnectionStatus.ready,
          id: savedId,
          name: resolvedName,
          owner: owner,
          isAppCreated: appCreated,
          setupCompleted: complete,
        );
      } finally {
        client.close();
      }
    } catch (error) {
      final failure = mapGoogleFailure(error);
      if (failure.kind == AppFailureKind.missing) {
        await _markConnectionStatus('missing');
      } else if (failure.kind == AppFailureKind.permission) {
        await _markConnectionStatus('revoked');
      }
      return SpreadsheetConnectionSnapshot(
        failure.kind == AppFailureKind.missing
            ? SpreadsheetConnectionStatus.missing
            : failure.kind == AppFailureKind.permission
            ? SpreadsheetConnectionStatus.noPermission
            : SpreadsheetConnectionStatus.failed,
        failure: failure,
      );
    }
  }

  Future<void> _markConnectionStatus(String status) async {
    if (status == 'missing') {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      await prefs.remove(_idKey);
      await prefs.remove(_nameKey);
    }
    final user = auth.account;
    final cache = _cache;
    if (cache == null || user == null) return;
    final existing =
        cache.getAccountConnection(user.id) ??
        cache.getAccountConnection(user.email);
    if (existing != null) {
      await cache.saveAccountConnection(
        existing.copyWith(
          connectionStatus: status,
          lastValidatedAt: DateTime.now().toUtc(),
        ),
      );
    } else if (status == 'missing') {
      await cache.clearSpreadsheetConnectionOnly();
    }
  }

  Future<SpreadsheetConnectionSnapshot> connectOrCreate({
    void Function(SpreadsheetConnectionStatus)? onStatus,
  }) =>
      _inFlight ??= _run(onStatus: onStatus)
          .whenComplete(() => _inFlight = null);

  Future<SpreadsheetConnectionSnapshot> createNew({
    void Function(SpreadsheetConnectionStatus)? onStatus,
  }) => _inFlight ??= _run(
    forceCreate: true,
    onStatus: onStatus,
  ).whenComplete(() => _inFlight = null);

  Future<SpreadsheetConnectionSnapshot> _run({
    bool forceCreate = false,
    void Function(SpreadsheetConnectionStatus)? onStatus,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final String? saved = prefs.getString(_idKey);
    final String? pending = await loadPendingSetupSpreadsheetId();
    try {
      if (!forceCreate && saved != null && saved.isNotEmpty) {
        onStatus?.call(SpreadsheetConnectionStatus.validating);
        try {
          final client = await auth.authorizedClient();
          final metadata = await _drive.getFileMetadata(client, saved);
          client.close();
          if (metadata.trashed == true) {
            return const SpreadsheetConnectionSnapshot(
              SpreadsheetConnectionStatus.missing,
            );
          }
          final complete = await _validateAndRecord(saved, prefs);
          return SpreadsheetConnectionSnapshot(
            SpreadsheetConnectionStatus.ready,
            id: saved,
            name: metadata.name,
            setupCompleted: complete,
          );
        } catch (error) {
          final failure = mapGoogleFailure(error);
          if (failure.kind == AppFailureKind.missing) {
            return const SpreadsheetConnectionSnapshot(
              SpreadsheetConnectionStatus.missing,
            );
          }
          if (failure.kind == AppFailureKind.permission) {
            return const SpreadsheetConnectionSnapshot(
              SpreadsheetConnectionStatus.noPermission,
            );
          }
          rethrow;
        }
      }
      if (!forceCreate && pending != null) {
        final SpreadsheetConnectionSnapshot resumed =
            await _selectExistingSpreadsheet(pending, onStatus: onStatus);
        if (resumed.status == SpreadsheetConnectionStatus.ready) {
          return resumed;
        }
        if (resumed.status == SpreadsheetConnectionStatus.missing) {
          await _clearPendingSetupId(prefs);
        } else {
          return resumed;
        }
      }
      final client = await auth.authorizedClient();
      onStatus?.call(SpreadsheetConnectionStatus.validating);
      final found = await _drive.findAppSpreadsheet(client);
      final drive.File? chosen = forceCreate || found.isEmpty
          ? null
          : _choose(found, saved);
      if (chosen != null && chosen.id != null) {
        client.close();
        final SpreadsheetConnectionSnapshot selected =
            await _selectExistingSpreadsheet(
              chosen.id!,
              name: chosen.name,
              onStatus: onStatus,
            );
        if (selected.status == SpreadsheetConnectionStatus.ready) {
          return SpreadsheetConnectionSnapshot(
            SpreadsheetConnectionStatus.ready,
            id: selected.id,
            name: selected.name,
            owner: selected.owner,
            isAppCreated: selected.isAppCreated,
            setupCompleted: selected.setupCompleted,
            warning: found.length > 1
                ? 'Multiple app-tagged sheets found; using the most recently updated.'
                : null,
          );
        }
        return selected;
      }
      final created = forceCreate
          ? <drive.File>[]
          : await _drive.findAppSpreadsheet(client);
      if (created.isNotEmpty) {
        final file = _choose(created, saved)!;
        client.close();
        return await _selectExistingSpreadsheet(
          file.id!,
          name: file.name,
          onStatus: onStatus,
        );
      }
      String? createdId;
      String? createdName;
      try {
        onStatus?.call(SpreadsheetConnectionStatus.creating);
        final file = await _drive.createSpreadsheet(client);
        createdId = file.id;
        createdName = file.name;
        if (createdId == null || createdId.isEmpty) {
          throw const AppFailure(
            AppFailureKind.invalid,
            'Google Drive created the spreadsheet without returning an ID.',
          );
        }
        await _savePendingSetupId(prefs, createdId);
        final user = auth.account;
        onStatus?.call(SpreadsheetConnectionStatus.validating);
        await _sheets.initialiseWorkbook(
          createdId,
          client: client,
          displayName: user?.displayName ?? '',
          closeClient: false,
        );
        await _save(createdId, prefs, name: createdName, isAppCreated: true);
        await _clearPendingSetupId(prefs);
        return SpreadsheetConnectionSnapshot(
          SpreadsheetConnectionStatus.ready,
          id: createdId,
          name: createdName,
          isAppCreated: true,
          setupCompleted: false,
        );
      } catch (error) {
        final failure = mapGoogleFailure(
          error,
          stage: createdId == null
              ? 'spreadsheet_creation'
              : 'worksheet_initialization',
        );
        if (createdId != null) {
          return SpreadsheetConnectionSnapshot(
            SpreadsheetConnectionStatus.needsRepair,
            id: createdId,
            name: createdName,
            failure: failure,
          );
        }
        if (failure.kind != AppFailureKind.timeout &&
            failure.kind != AppFailureKind.network) {
          rethrow;
        }
        final lookupClient = await auth.authorizedClient();
        try {
          final file = _choose(
            await _drive.findAppSpreadsheet(lookupClient),
            saved,
          );
          if (file?.id == null) rethrow;
          await _savePendingSetupId(prefs, file!.id!);
          return SpreadsheetConnectionSnapshot(
            SpreadsheetConnectionStatus.needsRepair,
            id: file.id,
            name: file.name,
            failure: failure,
          );
        } finally {
          lookupClient.close();
        }
      } finally {
        client.close();
      }
    } catch (error) {
      final failure = mapGoogleFailure(error);
      return SpreadsheetConnectionSnapshot(
        failure.kind == AppFailureKind.missing
            ? SpreadsheetConnectionStatus.missing
            : failure.kind == AppFailureKind.permission
            ? SpreadsheetConnectionStatus.noPermission
            : SpreadsheetConnectionStatus.failed,
        failure: failure,
      );
    }
  }

  drive.File? _choose(List<drive.File> files, String? saved) {
    for (final file in files) {
      if (file.id == saved) return file;
    }
    files.sort(
      (a, b) => (b.modifiedTime ?? DateTime.fromMillisecondsSinceEpoch(0))
          .compareTo(a.modifiedTime ?? DateTime.fromMillisecondsSinceEpoch(0)),
    );
    return files.firstOrNull;
  }

  Future<bool> _validateAndRecord(String id, SharedPreferences prefs) async {
    final client = await auth.authorizedClient();
    try {
      final bool complete = await retryGoogleRequest(
        () => _sheets.validatePhase3Workbook(id, client: client),
      );
      await _save(id, prefs);
      return complete;
    } finally {
      client.close();
    }
  }

  Future<void> _save(
    String id,
    SharedPreferences prefs, {
    String? name,
    String parentFolderId = '',
    String ownerName = '',
    bool? isAppCreated,
    int? financialYear,
  }) async {
    final DateTime nowUtc = DateTime.now().toUtc();
    await prefs.setString(_idKey, id);
    if (name != null) {
      await prefs.setString(_nameKey, name);
    }
    final user = auth.account;
    final String email = user?.email ?? '';
    final String accountId = user?.id ?? email;
    if (email.isNotEmpty) {
      await prefs.setString(_emailKey, email);
    }
    await prefs.setInt(_schemaKey, 1);
    await prefs.setString(_validatedKey, nowUtc.toIso8601String());

    if (_cache != null && accountId.isNotEmpty) {
      final existing =
          _cache.getAccountConnection(accountId) ??
          _cache.getAccountConnection(email);
      await _cache.saveAccountConnection(
        AccountSpreadsheetConnection(
          accountId: accountId,
          accountEmail: email,
          spreadsheetId: id,
          spreadsheetName:
              name ?? existing?.spreadsheetName ?? 'Expense_Tracker_Data',
          parentFolderId: parentFolderId.isNotEmpty
              ? parentFolderId
              : (existing?.parentFolderId ?? ''),
          ownerName: ownerName.isNotEmpty
              ? ownerName
              : (existing?.ownerName ?? ''),
          isAppCreated: isAppCreated ?? existing?.isAppCreated ?? false,
          financialYear:
              financialYear ?? existing?.financialYear ?? DateTime.now().year,
          connectionStatus: 'connected',
          schemaVersion: 1,
          lastValidatedAt: nowUtc,
          lastSyncedAt: existing?.lastSyncedAt,
        ),
      );
    }
  }

  static bool isXlsxFile(drive.File metadata) {
    final String mime = (metadata.mimeType ?? '').toLowerCase();
    final String name = (metadata.name ?? '').toLowerCase();
    return mime ==
            'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet' ||
        mime == 'application/vnd.ms-excel' ||
        ((name.endsWith('.xlsx') || name.endsWith('.xls')) &&
            mime != spreadsheetMimeType);
  }

  static String resolveOwnerLabel(drive.File metadata) {
    final owner = metadata.owners?.firstOrNull;
    final String? display = owner?.displayName?.trim();
    final String? email = owner?.emailAddress?.trim();
    if (display != null && display.isNotEmpty) return display;
    if (email != null && email.isNotEmpty) return email;
    return '';
  }

  /// Phase 10 non-destructive inspection flow for connecting an existing workbook
  /// via pasted URL or ID under Google's `drive.file` scope.
  Future<SpreadsheetConnectionSnapshot> inspectExistingSpreadsheetInput(
    String rawInput,
  ) async {
    final String? id = SpreadsheetUrlParser.extractId(rawInput);
    if (id == null) {
      return const SpreadsheetConnectionSnapshot(
        SpreadsheetConnectionStatus.failed,
        warning: 'Enter a valid Google Sheets URL or spreadsheet ID.',
      );
    }

    final client = await auth.authorizedClient();
    try {
      final drive.File metadata = await _drive.getFileMetadata(client, id);
      final String name = metadata.name ?? 'Google Spreadsheet';
      final String owner = resolveOwnerLabel(metadata);
      final bool appCreated = GoogleDriveService.isAppCreatedSpreadsheet(
        metadata,
      );

      if (metadata.trashed == true) {
        return SpreadsheetConnectionSnapshot(
          SpreadsheetConnectionStatus.missing,
          id: id,
          name: name,
          owner: owner,
          isAppCreated: appCreated,
          isTrashed: true,
          warning: 'This spreadsheet is in your Google Drive Trash. Restore it in Drive or select another workbook.',
        );
      }

      if (isXlsxFile(metadata)) {
        return SpreadsheetConnectionSnapshot(
          SpreadsheetConnectionStatus.xlsxNotSupported,
          id: id,
          name: name,
          owner: owner,
          isAppCreated: appCreated,
          warning: 'Excel (.xlsx/.xls) files cannot be edited via the Google Sheets API. Open the file in Google Drive -> File -> Save as Google Sheets, then paste the new Google Sheet link.',
        );
      }

      if (metadata.mimeType != null &&
          metadata.mimeType!.isNotEmpty &&
          metadata.mimeType != spreadsheetMimeType) {
        return SpreadsheetConnectionSnapshot(
          SpreadsheetConnectionStatus.failed,
          id: id,
          name: name,
          warning:
              'The selected Drive file is not a Google Sheet (${metadata.mimeType}).',
        );
      }

      if (metadata.capabilities?.canEdit == false) {
        return SpreadsheetConnectionSnapshot(
          SpreadsheetConnectionStatus.readOnlyNoEdit,
          id: id,
          name: name,
          owner: owner,
          isAppCreated: appCreated,
          warning:
              'You only have view access to “$name”. Editor access is required to record expenses and sync settings.',
        );
      }

      final WorkbookInspectionResult inspection = await _sheets.inspectWorkbook(
        client,
        id,
      );
      if (inspection.headerConflicts.isNotEmpty) {
        return SpreadsheetConnectionSnapshot(
          SpreadsheetConnectionStatus.failed,
          id: id,
          name: name,
          owner: owner,
          isAppCreated: appCreated,
          inspection: inspection,
          warning:
              'Incompatible column headers in ${inspection.headerConflicts.join(', ')}. Existing worksheets were not modified.',
        );
      }

      if (inspection.canRepair) {
        return SpreadsheetConnectionSnapshot(
          SpreadsheetConnectionStatus.needsRepair,
          id: id,
          name: name,
          owner: owner,
          isAppCreated: appCreated,
          inspection: inspection,
          warning: 'This workbook is missing required tabs or headers. Confirm below to add only what is missing without touching other tabs.',
        );
      }

      return SpreadsheetConnectionSnapshot(
        SpreadsheetConnectionStatus.ready,
        id: id,
        name: name,
        owner: owner,
        isAppCreated: appCreated,
        inspection: inspection,
        setupCompleted: inspection.setupCompleted,
      );
    } catch (error) {
      final failure = mapGoogleFailure(error);
      if (failure.kind == AppFailureKind.missing) {
        return const SpreadsheetConnectionSnapshot(
          SpreadsheetConnectionStatus.missing,
          warning: 'Spreadsheet not found or inaccessible under drive.file. Under Google’s drive.file permission, pasted links only open workbooks created by or already shared with this app.',
        );
      }
      if (failure.kind == AppFailureKind.permission) {
        return SpreadsheetConnectionSnapshot(
          SpreadsheetConnectionStatus.noPermission,
          failure: failure,
          warning: failure.message,
        );
      }
      return SpreadsheetConnectionSnapshot(
        SpreadsheetConnectionStatus.failed,
        failure: failure,
        warning: failure.message,
      );
    } finally {
      client.close();
    }
  }

  Future<void> repairWorkbookWithConsent(
    String id,
    WorkbookInspectionResult inspection,
  ) async {
    final client = await auth.authorizedClient();
    try {
      await _sheets.repairWorkbookWithConsent(client, id, inspection);
    } finally {
      client.close();
    }
  }

  Future<void> persistActiveConnection({
    required String id,
    required String name,
    String parentFolderId = '',
    String ownerName = '',
    bool isAppCreated = false,
    int? year,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    await _save(
      id,
      prefs,
      name: name,
      parentFolderId: parentFolderId,
      ownerName: ownerName,
      isAppCreated: isAppCreated,
      financialYear: year,
    );
  }

  /// Deletes or moves to Drive Trash ONLY a spreadsheet created by this app
  /// (verified via `appProperties`). User-owned external files are blocked.
  Future<void> deleteAppCreatedSpreadsheet({
    required String id,
    bool permanent = false,
  }) async {
    final client = await auth.authorizedClient();
    try {
      final drive.File metadata = await _drive.getFileMetadata(client, id);
      if (!GoogleDriveService.isAppCreatedSpreadsheet(metadata)) {
        throw StateError(
          'Only spreadsheets created by this app can be deleted here. User-owned files are protected.',
        );
      }
      if (permanent) {
        await _drive.deleteFilePermanently(client, id);
      } else {
        await _drive.trashFile(client, id);
      }

      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_idKey);
      await prefs.remove(_nameKey);
      final user = auth.account;
      final String? accountKey = user?.id ?? user?.email;
      if (_cache != null) {
        if (accountKey != null && accountKey.isNotEmpty) {
          await _cache.clearFinancialCache(accountKey, id);
          await _cache.removeAccountConnection(accountKey);
        }
        await _cache.clearSpreadsheetConnectionOnly();
      }
    } finally {
      client.close();
    }
  }

  Future<void> completeSetup(int salaryRupees) async {
    final prefs = await SharedPreferences.getInstance();
    final String? id = prefs.getString(_idKey);
    if (id == null || id.isEmpty) {
      throw const AppFailure(
        AppFailureKind.invalid,
        'No verified spreadsheet is connected yet.',
      );
    }
    try {
      final client = await auth.authorizedClient();
      await _sheets.updateSetupSettings(
        id,
        client: client,
        salaryRupees: salaryRupees,
        displayName: auth.account?.displayName ?? '',
      );
      await prefs.setString(
        _validatedKey,
        DateTime.now().toUtc().toIso8601String(),
      );
    } catch (error) {
      throw mapGoogleFailure(error, stage: 'setup_completion');
    }
  }
}
