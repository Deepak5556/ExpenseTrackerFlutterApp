import 'dart:async';

import 'package:googleapis/drive/v3.dart' as drive;
import 'package:shared_preferences/shared_preferences.dart';

import '../core/errors/app_failure.dart';
import '../core/storage/cache_manager.dart';
import '../core/utils/google_retry.dart';
import '../services/google_auth_service.dart';
import '../services/google_drive_service.dart';
import '../services/google_sheets_service.dart';

enum SpreadsheetConnectionStatus {
  noSpreadsheet,
  creating,
  validating,
  ready,
  needsRepair,
  missing,
  noPermission,
  failed,
}

class SpreadsheetConnectionSnapshot {
  const SpreadsheetConnectionSnapshot(
    this.status, {
    this.id,
    this.name,
    this.warning,
    this.failure,
    this.setupCompleted = false,
  });
  final SpreadsheetConnectionStatus status;
  final String? id;
  final String? name;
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

  Future<drive.File> getOrCreateYearFolder({int? year}) async {
    final client = await auth.authorizedClient();
    try {
      return await _drive.getOrCreateYearFolder(client, year: year);
    } finally {
      client.close();
    }
  }

  Future<List<drive.File>> listCurrentYearSpreadsheets({int? year}) async {
    final client = await auth.authorizedClient();
    try {
      final drive.File yearFolder = await _drive.getOrCreateYearFolder(
        client,
        year: year,
      );
      if (yearFolder.id == null) return <drive.File>[];
      return await _drive.listSpreadsheetsInFolder(client, yearFolder.id!);
    } finally {
      client.close();
    }
  }

  Future<SpreadsheetConnectionSnapshot> selectExistingSpreadsheet(
    String id, {
    String? name,
    String? parentFolderId,
    int? year,
    void Function(SpreadsheetConnectionStatus)? onStatus,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    onStatus?.call(SpreadsheetConnectionStatus.validating);
    final client = await auth.authorizedClient();
    try {
      final drive.File metadata = await _drive.getFileMetadata(client, id);
      if (metadata.trashed == true) {
        await _markConnectionStatus('missing');
        return const SpreadsheetConnectionSnapshot(
          SpreadsheetConnectionStatus.missing,
        );
      }
      final bool complete = await retryGoogleRequest(
        () => _sheets.validatePhase3Workbook(id, client: client),
      );
      final resolvedName = name ?? metadata.name ?? 'Expense_Tracker_Data';
      final resolvedParentId =
          parentFolderId ?? metadata.parents?.firstOrNull ?? '';
      await _save(
        id,
        prefs,
        name: resolvedName,
        parentFolderId: resolvedParentId,
        financialYear: year ?? DateTime.now().year,
      );
      return SpreadsheetConnectionSnapshot(
        SpreadsheetConnectionStatus.ready,
        id: id,
        name: resolvedName,
        setupCompleted: complete,
      );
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
    } finally {
      client.close();
    }
  }

  Future<SpreadsheetConnectionSnapshot> createNewInYearFolder({
    required String folderId,
    required String name,
    int? year,
    void Function(SpreadsheetConnectionStatus)? onStatus,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final client = await auth.authorizedClient();
    try {
      onStatus?.call(SpreadsheetConnectionStatus.creating);
      final drive.File file = await _drive.createSpreadsheetInFolder(
        client,
        folderId: folderId,
        name: name,
      );
      final String id = file.id!;
      await _save(
        id,
        prefs,
        name: name,
        parentFolderId: folderId,
        financialYear: year ?? DateTime.now().year,
      );
      final user = auth.account;
      onStatus?.call(SpreadsheetConnectionStatus.validating);
      await _sheets.initialiseWorkbook(
        id,
        client: client,
        displayName: user?.displayName ?? '',
      );
      return SpreadsheetConnectionSnapshot(
        SpreadsheetConnectionStatus.ready,
        id: id,
        name: name,
        setupCompleted: false,
      );
    } catch (error) {
      final failure = mapGoogleFailure(error);
      return SpreadsheetConnectionSnapshot(
        SpreadsheetConnectionStatus.failed,
        failure: failure,
      );
    } finally {
      client.close();
    }
  }

  Future<SpreadsheetConnectionSnapshot> validateSavedConnection() async {
    final prefs = await SharedPreferences.getInstance();
    final user = auth.account;
    final AccountSpreadsheetConnection? scopedConn = user == null
        ? null
        : (_cache?.getAccountConnection(user.id) ??
              _cache?.getAccountConnection(user.email));

    final String? savedId = scopedConn?.spreadsheetId ?? prefs.getString(_idKey);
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
        final drive.File metadata = await _drive.getFileMetadata(client, savedId);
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
        await _save(
          savedId,
          prefs,
          name: resolvedName,
          parentFolderId:
              metadata.parents?.firstOrNull ?? scopedConn?.parentFolderId ?? '',
          financialYear: scopedConn?.financialYear ?? DateTime.now().year,
        );
        return SpreadsheetConnectionSnapshot(
          SpreadsheetConnectionStatus.ready,
          id: savedId,
          name: resolvedName,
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
      final client = await auth.authorizedClient();
      onStatus?.call(SpreadsheetConnectionStatus.validating);
      final found = await _drive.findAppSpreadsheet(client);
      final drive.File? chosen = forceCreate || found.isEmpty
          ? null
          : _choose(found, saved);
      if (chosen != null && chosen.id != null) {
        client.close();
        final complete = await _validateAndRecord(chosen.id!, prefs);
        return SpreadsheetConnectionSnapshot(
          SpreadsheetConnectionStatus.ready,
          id: chosen.id,
          name: chosen.name,
          setupCompleted: complete,
          warning: found.length > 1
              ? 'Multiple app-tagged sheets found; using the most recently updated.'
              : null,
        );
      }
      final created = forceCreate
          ? <drive.File>[]
          : await _drive.findAppSpreadsheet(client);
      if (created.isNotEmpty) {
        final file = _choose(created, saved)!;
        client.close();
        await _validateAndRecord(file.id!, prefs);
        return SpreadsheetConnectionSnapshot(
          SpreadsheetConnectionStatus.ready,
          id: file.id,
          name: file.name,
        );
      }
      try {
        onStatus?.call(SpreadsheetConnectionStatus.creating);
        final file = await _drive.createSpreadsheet(client);
        final id = file.id!;
        await _save(id, prefs, name: file.name);
        final user = auth.account;
        onStatus?.call(SpreadsheetConnectionStatus.validating);
        await _sheets.initialiseWorkbook(
          id,
          client: client,
          displayName: user?.displayName ?? '',
        );
        return SpreadsheetConnectionSnapshot(
          SpreadsheetConnectionStatus.ready,
          id: id,
          name: file.name,
          setupCompleted: false,
        );
      } catch (error) {
        final failure = mapGoogleFailure(error);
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
          await _save(file!.id!, prefs, name: file.name);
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

  Future<void> completeSetup(int salaryRupees) async {
    final prefs = await SharedPreferences.getInstance();
    final String? id = prefs.getString(_idKey);
    if (id == null) throw StateError('No spreadsheet is connected.');
    final client = await auth.authorizedClient();
    try {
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
    } finally {
      client.close();
    }
  }
}
