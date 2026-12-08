import 'package:googleapis/drive/v3.dart' as drive;
import 'package:googleapis_auth/googleapis_auth.dart' as auth;
import 'package:url_launcher/url_launcher.dart';

import '../core/utils/google_retry.dart';

const String expenseSpreadsheetName = 'Expense_Tracker_Data';
const String expenseSpreadsheetBaseName = 'Expense_Tracker_Data';
const String rootFolderName = 'ExpenseTracker';
const String expenseAppTagKey = 'app';
const String expenseAppTagValue = 'expense_journal_budget';
const String folderMimeType = 'application/vnd.google-apps.folder';
const String spreadsheetMimeType = 'application/vnd.google-apps.spreadsheet';

class GoogleDriveService {
  const GoogleDriveService();

  static String generateNextSpreadsheetName(Iterable<String> existingNames) {
    final Set<String> lowerNames = existingNames
        .map((e) => e.trim().toLowerCase())
        .toSet();
    if (!lowerNames.contains(expenseSpreadsheetBaseName.toLowerCase())) {
      return expenseSpreadsheetBaseName;
    }
    int index = 1;
    while (true) {
      final String candidate =
          '${expenseSpreadsheetBaseName}_${index.toString().padLeft(3, '0')}';
      if (!lowerNames.contains(candidate.toLowerCase())) {
        return candidate;
      }
      index++;
    }
  }

  Future<drive.File?> findFolder(
    auth.AuthClient client,
    String folderName, {
    String? parentId,
  }) => retryGoogleRequest(() async {
    final String parentFilter = parentId != null ? " and '$parentId' in parents" : '';
    final drive.FileList result = await drive.DriveApi(client).files.list(
      q: "mimeType = '$folderMimeType' and name = '$folderName' and trashed = false$parentFilter",
      spaces: 'drive',
      pageSize: 10,
      $fields: 'files(id,name,mimeType,parents,trashed)',
    );
    return result.files?.firstOrNull;
  });

  Future<drive.File> createFolder(
    auth.AuthClient client,
    String folderName, {
    String? parentId,
  }) => retryGoogleRequest(() async {
    return await drive.DriveApi(client).files.create(
      drive.File(
        name: folderName,
        mimeType: folderMimeType,
        parents: parentId != null ? <String>[parentId] : null,
      ),
      $fields: 'id,name,mimeType,parents,trashed',
    );
  });

  Future<drive.File> getOrCreateFolder(
    auth.AuthClient client,
    String folderName, {
    String? parentId,
  }) async {
    final drive.File? existing = await findFolder(
      client,
      folderName,
      parentId: parentId,
    );
    if (existing != null && existing.id != null) {
      return existing;
    }
    return await createFolder(client, folderName, parentId: parentId);
  }

  Future<drive.File> getOrCreateRootFolder(auth.AuthClient client) async {
    return await getOrCreateFolder(client, rootFolderName);
  }

  Future<drive.File> getOrCreateYearFolder(
    auth.AuthClient client, {
    int? year,
  }) async {
    final int targetYear = year ?? DateTime.now().year;
    final drive.File root = await getOrCreateRootFolder(client);
    return await getOrCreateFolder(
      client,
      targetYear.toString(),
      parentId: root.id,
    );
  }

  Future<List<drive.File>> listSpreadsheetsInFolder(
    auth.AuthClient client,
    String folderId,
  ) => retryGoogleRequest(() async {
    final List<drive.File> allFiles = <drive.File>[];
    String? pageToken;
    do {
      final drive.FileList result = await drive.DriveApi(client).files.list(
        q: "'$folderId' in parents and mimeType = '$spreadsheetMimeType' and trashed = false",
        spaces: 'drive',
        pageSize: 100,
        pageToken: pageToken,
        orderBy: 'modifiedTime desc',
        $fields:
            'nextPageToken,files(id,name,mimeType,appProperties,modifiedTime,webViewLink,parents)',
      );
      if (result.files != null) {
        allFiles.addAll(result.files!);
      }
      pageToken = result.nextPageToken;
    } while (pageToken != null && pageToken.isNotEmpty);
    return allFiles;
  });

  Future<drive.File> createSpreadsheetInFolder(
    auth.AuthClient client, {
    required String folderId,
    required String name,
  }) async {
    return await drive.DriveApi(client).files
        .create(
          drive.File(
            name: name,
            mimeType: spreadsheetMimeType,
            parents: <String>[folderId],
            appProperties: const <String, String>{
              expenseAppTagKey: expenseAppTagValue,
            },
          ),
          $fields:
              'id,name,mimeType,appProperties,modifiedTime,webViewLink,parents',
        )
        .timeout(const Duration(seconds: 20));
  }

  Future<List<drive.File>> findAppSpreadsheet(
    auth.AuthClient client,
  ) => retryGoogleRequest(() async {
    final result = await drive.DriveApi(client).files.list(
      q: "appProperties has { key='$expenseAppTagKey' and value='$expenseAppTagValue' } and mimeType='$spreadsheetMimeType' and trashed=false",
      spaces: 'drive',
      pageSize: 100,
      orderBy: 'modifiedTime desc',
      $fields: 'files(id,name,mimeType,appProperties,modifiedTime,webViewLink,parents)',
    );
    return result.files ?? <drive.File>[];
  });

  Future<drive.File> createSpreadsheet(auth.AuthClient client) async {
    return await drive.DriveApi(client).files
        .create(
          drive.File(
            name: expenseSpreadsheetName,
            mimeType: spreadsheetMimeType,
            appProperties: const <String, String>{
              expenseAppTagKey: expenseAppTagValue,
            },
          ),
          $fields: 'id,name,mimeType,appProperties,modifiedTime,webViewLink,parents',
        )
        .timeout(const Duration(seconds: 20));
  }

  static bool isAppCreatedSpreadsheet(drive.File file) {
    final Map<String, String?>? props = file.appProperties;
    if (props == null) return false;
    return props[expenseAppTagKey] == expenseAppTagValue ||
        props['ejbProduct'] == 'expense-journal-budget';
  }

  Future<drive.File> getFileMetadata(auth.AuthClient client, String id) =>
      retryGoogleRequest<drive.File>(() async {
        final Object result = await drive.DriveApi(client).files.get(
          id,
          $fields:
              'id,name,trashed,owners(displayName,emailAddress),modifiedTime,webViewLink,capabilities(canEdit),mimeType,appProperties,parents',
        );
        if (result is drive.File) return result;
        throw StateError('Drive returned unexpected file metadata.');
      });

  Future<void> trashFile(auth.AuthClient client, String id) =>
      retryGoogleRequest<void>(() async {
        await drive.DriveApi(client).files.update(
          drive.File(trashed: true),
          id,
          $fields: 'id,trashed',
        );
      });

  Future<void> deleteFilePermanently(auth.AuthClient client, String id) =>
      retryGoogleRequest<void>(() async {
        await drive.DriveApi(client).files.delete(id);
      });

  Future<void> openInSheetsUrl(String id) async {
    await launchUrl(
      Uri.parse('https://docs.google.com/spreadsheets/d/$id/edit'),
      mode: LaunchMode.externalApplication,
    );
  }
}
