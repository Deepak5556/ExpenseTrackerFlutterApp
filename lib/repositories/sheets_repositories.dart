import 'package:googleapis_auth/googleapis_auth.dart' as auth;
import 'package:uuid/uuid.dart';

import '../models/category_model.dart';
import '../models/transaction_model.dart';
import '../models/user_settings_model.dart';
import '../services/google_auth_service.dart';
import '../services/google_sheets_service.dart';
import 'category_repository.dart';
import 'expense_repository_v4.dart';
import 'settings_repository.dart';

/// Shared implementation obtains a fresh short-lived client per operation.
abstract class _SheetsRepositoryBase {
  _SheetsRepositoryBase(this.authService, this.sheets, this.spreadsheetId);
  final GoogleAuthService authService;
  final GoogleSheetsService sheets;
  final String Function() spreadsheetId;
  Future<T> withClient<T>(
    Future<T> Function(auth.AuthClient client, String id) action,
  ) async {
    final String id = spreadsheetId();
    final client = await authService.authorizedClient();
    try {
      return await action(client, id);
    } finally {
      client.close();
    }
  }
}

class SheetsExpenseRepository extends _SheetsRepositoryBase
    implements ExpenseRepositoryV4 {
  SheetsExpenseRepository(super.authService, super.sheets, super.spreadsheetId);
  @override
  Future<SheetReadResult> readAll() =>
      withClient((c, id) => sheets.readAll(id, client: c));
  @override
  Future<void> append(TransactionModel item) =>
      withClient((c, id) => sheets.appendTransaction(id, item, client: c));
  @override
  Future<void> update(TransactionModel item) =>
      withClient((c, id) => sheets.updateTransaction(id, item, client: c));

  Future<TransactionModel> updateAndReturn(TransactionModel item) =>
      withClient((c, id) => sheets.updateTransaction(id, item, client: c));

  @override
  Future<void> delete(TransactionModel item) =>
      withClient((c, id) => sheets.deleteTransaction(id, item, client: c));
}

class SheetsCategoryRepository extends _SheetsRepositoryBase
    implements CategoryRepository {
  SheetsCategoryRepository(
    super.authService,
    super.sheets,
    super.spreadsheetId,
  );

  static const Uuid _uuid = Uuid();

  List<CategoryModel> _parseRows(List<List<Object?>> rows) => <CategoryModel>[
    for (final List<Object?> r in rows.skip(1))
      if (r.length >= 3 && '${r[0]}'.trim().isNotEmpty)
        CategoryModel.fromSheetRow(r),
  ];

  @override
  Future<List<CategoryModel>> readCategories() => withClient((c, id) async {
    final rows = await sheets.readCategories(id, client: c);
    return _parseRows(rows);
  });

  @override
  Future<void> saveCategories(List<CategoryModel> categories) =>
      withClient((c, id) => sheets.updateCategories(id, categories, client: c));

  @override
  Future<CategoryModel> createCategory({
    required String name,
    required String type,
    int monthlyBudgetMinor = 0,
  }) => withClient((c, id) async {
    final rows = await sheets.readCategories(id, client: c);
    final List<CategoryModel> existing = _parseRows(rows);
    final String? error = validateCategoryName(
      name: name,
      type: type,
      existing: existing,
    );
    if (error != null) {
      throw StateError(error);
    }
    final CategoryModel created = CategoryModel(
      id: _uuid.v4(),
      name: name.trim(),
      type: type.trim().toLowerCase(),
      isActive: true,
      monthlyBudgetMinor: monthlyBudgetMinor,
    );
    await sheets.appendRow(c, id, 'Categories!A:E', created.toSheetRow());
    return created;
  });

  @override
  Future<CategoryModel> updateCategory(CategoryModel category) =>
      withClient((c, id) async {
        final rows = await sheets.readCategories(id, client: c);
        final List<CategoryModel> existing = _parseRows(rows);
        final String? error = validateCategoryName(
          name: category.name,
          type: category.type,
          existing: existing,
          excludeCategoryId: category.id,
        );
        if (error != null) {
          throw StateError(error);
        }
        final CategoryModel normalized = category.copyWith(
          name: category.name.trim(),
          type: category.type.trim().toLowerCase(),
        );
        await sheets.updateCategoriesBatch(
          id,
          <CategoryModel>[normalized],
          existing: rows,
          client: c,
        );
        return normalized;
      });

  @override
  Future<CategoryModel> archiveCategory(
    String categoryId, {
    bool archived = true,
  }) => withClient((c, id) async {
    final rows = await sheets.readCategories(id, client: c);
    final List<CategoryModel> existing = _parseRows(rows);
    final CategoryModel? current = existing
        .where((CategoryModel item) => item.id == categoryId)
        .firstOrNull;
    if (current == null) {
      throw StateError('Category no longer exists in Google Sheets.');
    }
    final CategoryModel updated = current.copyWith(isActive: !archived);
    await sheets.updateCategoriesBatch(
      id,
      <CategoryModel>[updated],
      existing: rows,
      client: c,
    );
    return updated;
  });

  @override
  Future<void> deleteCategory(String categoryId) => withClient(
    (c, id) => sheets.deleteCategoryRow(id, categoryId, client: c),
  );

  @override
  Future<int> reassignTransactionsCategory({
    required String fromCategoryId,
    required CategoryModel targetCategory,
    Map<String, String> expectedUpdatedAtByTxId = const <String, String>{},
    void Function(int processed, int total)? onProgress,
  }) => withClient(
    (c, id) => sheets.reassignTransactionsCategory(
      id,
      fromCategoryId: fromCategoryId,
      targetCategoryId: targetCategory.id,
      targetCategoryName: targetCategory.name,
      expectedUpdatedAtByTxId: expectedUpdatedAtByTxId,
      client: c,
      onProgress: onProgress,
    ),
  );
}

class SheetsSettingsRepository extends _SheetsRepositoryBase
    implements SettingsRepository {
  SheetsSettingsRepository(
    super.authService,
    super.sheets,
    super.spreadsheetId,
  );
  @override
  Future<UserSettingsModel> readSettings() => withClient(
    (c, id) async =>
        UserSettingsModel.fromRows(await sheets.readSettings(id, client: c)),
  );
  @override
  Future<void> saveSettings(UserSettingsModel settings) => withClient(
    (c, id) => sheets.updateSettings(id, settings.toSheetRows(), client: c),
  );
  @override
  Future<void> upsertSettings(Map<String, Object?> updates) =>
      withClient((c, id) => sheets.updateSettings(id, updates, client: c));
}
