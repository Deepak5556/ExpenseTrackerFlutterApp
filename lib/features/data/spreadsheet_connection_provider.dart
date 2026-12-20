import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:googleapis/drive/v3.dart' as drive;

import '../../core/storage/cache_manager.dart';
import '../../repositories/spreadsheet_connection_repository.dart';
import '../../services/google_sheets_service.dart';
import '../authentication/auth_controller.dart';

final Provider<SpreadsheetConnectionRepository>
spreadsheetConnectionRepositoryProvider = Provider(
  (Ref ref) => SpreadsheetConnectionRepository(
    ref.read(googleAuthServiceProvider),
    cacheManager: ref.read(cacheManagerProvider),
  ),
);

final NotifierProvider<
  SpreadsheetConnectionController,
  SpreadsheetConnectionSnapshot
>
spreadsheetConnectionProvider = NotifierProvider(
  SpreadsheetConnectionController.new,
);

class SpreadsheetConnectionController
    extends Notifier<SpreadsheetConnectionSnapshot> {
  late final SpreadsheetConnectionRepository _repository;

  @override
  SpreadsheetConnectionSnapshot build() {
    _repository = ref.read(spreadsheetConnectionRepositoryProvider);
    return const SpreadsheetConnectionSnapshot(
      SpreadsheetConnectionStatus.noSpreadsheet,
    );
  }

  Future<SpreadsheetConnectionSnapshot> validateSavedConnection() async {
    final result = await _repository.validateSavedConnection();
    state = result;
    return result;
  }

  Future<List<drive.File>> listCurrentYearSpreadsheets({
    int? year,
    String? folderId,
  }) async {
    return await _repository.listCurrentYearSpreadsheets(
      year: year,
      folderId: folderId,
    );
  }

  Future<String?> loadPendingSetupSpreadsheetId() =>
      _repository.loadPendingSetupSpreadsheetId();

  Future<drive.File> getOrCreateYearFolder({int? year}) async {
    return await _repository.getOrCreateYearFolder(year: year);
  }

  Future<void> selectSpreadsheet(
    drive.File file, {
    String? parentFolderId,
    int? year,
  }) async {
    state = SpreadsheetConnectionSnapshot(
      SpreadsheetConnectionStatus.validating,
      id: file.id,
      name: file.name,
    );
    final result = await _repository.selectExistingSpreadsheet(
      file.id!,
      name: file.name,
      parentFolderId: parentFolderId ?? file.parents?.firstOrNull,
      year: year,
      onStatus: (status) {
        state = SpreadsheetConnectionSnapshot(
          status,
          id: file.id,
          name: file.name,
        );
      },
    );
    state = result;
  }

  Future<void> createSpreadsheetInFolder({
    required String folderId,
    required String name,
    int? year,
  }) async {
    state = SpreadsheetConnectionSnapshot(
      SpreadsheetConnectionStatus.creating,
      name: name,
    );
    final result = await _repository.createNewInYearFolder(
      folderId: folderId,
      name: name,
      year: year,
      onStatus: (status) {
        state = SpreadsheetConnectionSnapshot(status, name: name);
      },
    );
    state = result;
  }

  Future<void> connectOrCreate() async {
    state = const SpreadsheetConnectionSnapshot(
      SpreadsheetConnectionStatus.noSpreadsheet,
    );
    state = await _repository.connectOrCreate(
      onStatus: (status) {
        state = SpreadsheetConnectionSnapshot(status);
      },
    );
  }

  Future<void> createNew() async {
    state = const SpreadsheetConnectionSnapshot(
      SpreadsheetConnectionStatus.creating,
    );
    state = await _repository.createNew(
      onStatus: (status) {
        state = SpreadsheetConnectionSnapshot(status);
      },
    );
  }

  Future<void> completeSetup(int salaryMinor) async {
    await _repository.completeSetup(salaryMinor);
    state = SpreadsheetConnectionSnapshot(
      SpreadsheetConnectionStatus.ready,
      id: state.id,
      name: state.name,
      owner: state.owner,
      isAppCreated: state.isAppCreated,
      setupCompleted: true,
    );
  }

  Future<SpreadsheetConnectionSnapshot> inspectExistingSpreadsheet(
    String rawInput,
  ) async {
    state = const SpreadsheetConnectionSnapshot(
      SpreadsheetConnectionStatus.validating,
    );
    final SpreadsheetConnectionSnapshot result = await _repository
        .inspectExistingSpreadsheetInput(rawInput);
    state = result;
    return result;
  }

  Future<SpreadsheetConnectionSnapshot> repairAndCompleteExisting(
    SpreadsheetConnectionSnapshot inspectionSnapshot,
  ) async {
    final String? id = inspectionSnapshot.id;
    final WorkbookInspectionResult? inspection = inspectionSnapshot.inspection;
    if (id == null || inspection == null) {
      throw StateError('Missing spreadsheet inspection details.');
    }
    state = SpreadsheetConnectionSnapshot(
      SpreadsheetConnectionStatus.validating,
      id: id,
      name: inspectionSnapshot.name,
      owner: inspectionSnapshot.owner,
      isAppCreated: inspectionSnapshot.isAppCreated,
    );
    await _repository.repairWorkbookWithConsent(id, inspection);
    final SpreadsheetConnectionSnapshot ready = SpreadsheetConnectionSnapshot(
      SpreadsheetConnectionStatus.ready,
      id: id,
      name: inspectionSnapshot.name,
      owner: inspectionSnapshot.owner,
      isAppCreated: inspectionSnapshot.isAppCreated,
      setupCompleted: inspection.setupCompleted,
    );
    state = ready;
    return ready;
  }

  Future<void> deleteConnectedAppSpreadsheet({
    required String id,
    bool permanent = false,
  }) async {
    await _repository.deleteAppCreatedSpreadsheet(id: id, permanent: permanent);
    state = const SpreadsheetConnectionSnapshot(
      SpreadsheetConnectionStatus.noSpreadsheet,
    );
  }
}
