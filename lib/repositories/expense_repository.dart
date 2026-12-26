import 'package:google_sign_in/google_sign_in.dart';
import 'package:googleapis/drive/v3.dart' as drive;
import 'package:googleapis/sheets/v4.dart' as google_sheets;
import 'package:googleapis_auth/googleapis_auth.dart' as google_auth;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import '../models/expense_allocation_model.dart';
import '../models/expense_category.dart';
import '../models/expense_transaction.dart';
import '../models/person_model.dart';
import '../models/repayment_model.dart';
import '../models/repayment_payment_model.dart';
import '../models/settlement_model.dart';
import '../services/google_auth_service.dart';
import '../services/google_drive_service.dart';
import '../services/google_sheets_service.dart';
import '../core/errors/conflict_failure.dart';
import '../core/utils/google_retry.dart';
import '../models/transaction_model.dart' as phase4;

const String _spreadsheetPreferenceKey = 'connected_spreadsheet_id';

class ExpenseSnapshot {
  const ExpenseSnapshot({
    required this.transactions,
    required this.categories,
    required this.settings,
    required this.budgets,
    this.people = const <PersonModel>[],
    this.allocations = const <ExpenseAllocationModel>[],
    this.settlements = const <SettlementModel>[],
    this.repayments = const <RepaymentModel>[],
    this.repaymentPayments = const <RepaymentPaymentModel>[],
  });

  final List<ExpenseTransaction> transactions;
  final List<ExpenseCategory> categories;
  final Map<String, String> settings;
  final Map<String, int> budgets;
  final List<PersonModel> people;
  final List<ExpenseAllocationModel> allocations;
  final List<SettlementModel> settlements;
  final List<RepaymentModel> repayments;
  final List<RepaymentPaymentModel> repaymentPayments;
}

/// Google Sheets is the system of record. SharedPreferences holds only the
/// connected workbook ID; transaction values are never cached on-device.
class ExpenseRepository {
  ExpenseRepository({
    required this._auth,
    this._sheets = const GoogleSheetsService(),
    this._drive = const GoogleDriveService(),
  });

  final GoogleAuthService _auth;
  final GoogleSheetsService _sheets;
  final GoogleDriveService _drive;
  final Uuid _uuid = const Uuid();
  String? _spreadsheetId;

  String? get spreadsheetId => _spreadsheetId;
  void setConnectionId(String? id) => _spreadsheetId = id;
  GoogleSignInAccount? get account => _auth.account;

  Future<String?> loadConnectionId() async {
    final SharedPreferences preferences = await SharedPreferences.getInstance();
    _spreadsheetId = preferences.getString(_spreadsheetPreferenceKey);
    return _spreadsheetId;
  }

  Future<String> createWorkbook() async {
    await _auth.signIn();
    final google_auth.AuthClient client = await _auth.authorizedClient();
    try {
      final drive.File file = await _drive.createSpreadsheet(client);
      final String id = file.id!;
      await _sheets.initialiseWorkbook(
        id,
        client: client,
        displayName: _auth.account?.displayName ?? '',
      );
      await _saveId(id);
      return id;
    } finally {
      client.close();
    }
  }

  Future<List<drive.File>> listAccessibleWorkbooks() async {
    await _auth.signIn();
    final google_auth.AuthClient client = await _auth.authorizedClient();
    try {
      return await _sheets.listAccessibleWorkbooks(client);
    } finally {
      client.close();
    }
  }

  Future<void> connectExisting(String spreadsheetId) async {
    final String id = _extractSpreadsheetId(spreadsheetId.trim());
    if (id.isEmpty) {
      throw const FormatException('Enter a Google Sheets URL or ID.');
    }
    await _auth.signIn();
    final google_auth.AuthClient client = await _auth.authorizedClient();
    try {
      await _sheets.validateSpreadsheet(client, id);
      await _saveId(id);
    } finally {
      client.close();
    }
  }

  Future<ExpenseSnapshot> loadSnapshot() async {
    final String id = _requireSpreadsheet();
    final google_auth.AuthClient client = await _auth.authorizedClient();
    try {
      final List<List<List<Object?>>> ranges = await _sheets.readMultipleRanges(
        client,
        id,
        const <String>['Transactions!A:V', 'Categories!A:E', 'Settings!A:B'],
      );
      final List<List<Object?>> transactionRows = ranges[0];
      final List<List<Object?>> categoryRows = ranges[1];
      final List<List<Object?>> settingRows = ranges[2];

      List<List<Object?>> budgetRows = const <List<Object?>>[];
      try {
        budgetRows = await _sheets.readRows(client, id, 'Budgets', 'A:C');
      } catch (_) {
        // Older spreadsheets created without a Budgets tab remain compatible.
      }

      final List<PersonModel> people = await _sheets.readPeople(client, id);
      final List<ExpenseAllocationModel> allocations = await _sheets
          .readAllocations(client, id);
      final List<SettlementModel> settlements = await _sheets.readSettlements(
        client,
        id,
      );
      final List<RepaymentModel> repayments = await _sheets.readRepayments(
        client,
        id,
      );
      final List<RepaymentPaymentModel> repaymentPayments = await _sheets
          .readRepaymentPayments(client, id);

      final Map<String, String> settings = <String, String>{};
      for (final List<Object?> row in settingRows.skip(1)) {
        if (row.length >= 2 && row[0] != null) {
          settings['${row[0]}'] = '${row[1] ?? ''}';
        }
      }
      final Map<String, int> budgets = <String, int>{};
      for (final List<Object?> row in budgetRows.skip(1)) {
        if (row.length >= 3) {
          budgets['${row[0]}|${row[1]}'] = int.tryParse('${row[2]}') ?? 0;
        }
      }
      return ExpenseSnapshot(
        transactions: await _sheets.parseTransactionsIsolated(transactionRows),
        categories: parseCategories(categoryRows),
        settings: settings,
        budgets: budgets,
        people: people,
        allocations: allocations,
        settlements: settlements,
        repayments: repayments,
        repaymentPayments: repaymentPayments,
      );
    } finally {
      client.close();
    }
  }

  Future<ExpenseTransaction> addTransaction({
    required TransactionType type,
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
    IncomeRelationshipType incomeRelationshipType =
        IncomeRelationshipType.ordinary,
    String relatedSettlementId = '',
  }) async {
    final String id = _requireSpreadsheet();
    final ExpenseTransaction item = ExpenseTransaction(
      id: _uuid.v4(),
      type: type,
      title: title.trim(),
      amountMinor: amountMinor,
      categoryId: category.id,
      categoryName: category.name,
      occurredAt: occurredAt,
      paymentMethod: paymentMethod.trim(),
      notes: notes.trim(),
      updatedAt: DateTime.now().toUtc().toIso8601String(),
      paidBy: paidBy.trim().isEmpty ? 'Me' : paidBy.trim(),
      paidFor: paidFor.trim().isEmpty ? 'Me' : paidFor.trim(),
      paidById: paidById.trim(),
      paidForIds: paidForIds,
      splitMethod: splitMethod,
      allocationRef: allocationRef.trim(),
      incomeFrom: incomeFrom.trim(),
      incomeById: incomeById.trim(),
      receivedById: receivedById.trim(),
      incomeRelationshipType: incomeRelationshipType,
      relatedSettlementId: relatedSettlementId.trim(),
    );
    final google_auth.AuthClient client = await _auth.authorizedClient();
    try {
      final List<Object?> row = item.toFullSheetRow();
      await appendWithIdempotencyCheck(
        append: () => _sheets.appendRow(client, id, 'Transactions!A:V', row),
        alreadyExists: () async {
          final List<List<Object?>> existing = await _sheets.readRows(
            client,
            id,
            'Transactions',
            'A:V',
          );
          return existing
              .skip(1)
              .any(
                (List<Object?> r) =>
                    r.isNotEmpty && '${r[0]}'.trim() == item.id,
              );
        },
      );
      return ExpenseTransaction.fromSheetRow(row);
    } finally {
      client.close();
    }
  }

  Future<ExpenseTransaction> updateTransaction(ExpenseTransaction item) async {
    final String id = _requireSpreadsheet();
    final google_auth.AuthClient client = await _auth.authorizedClient();
    try {
      final List<List<Object?>> rows = await _sheets.readRows(
        client,
        id,
        'Transactions',
        'A:V',
      );
      final String cleanId = item.id.trim();
      final int index = rows.indexWhere(
        (List<Object?> row) =>
            row.isNotEmpty &&
            '${row[0]}'.trim() == cleanId &&
            (row.length <= 9 || '${row[9] ?? ''}'.trim().isEmpty),
      );
      if (index < 1) {
        throw StateError(
          'This transaction no longer exists in the connected sheet.',
        );
      }
      final List<Object?> oldRow = rows[index];
      final String actualVersion = sheetRowVersion(oldRow);
      final String storedUpdatedCell = oldRow.length > 10
          ? '${oldRow[10] ?? ''}'
          : '';
      if (!isMatchingRowVersion(
        expectedUpdatedAt: item.updatedAt,
        actualVersion: actualVersion,
        storedUpdatedCell: storedUpdatedCell,
      )) {
        throw ConflictFailure(
          _toPhase4(ExpenseTransaction.fromSheetRow(oldRow)),
        );
      }
      final String deletedAt = oldRow.length > 9 ? '${oldRow[9] ?? ''}' : '';
      final String updatedAt = DateTime.now().toUtc().toIso8601String();
      final List<Object?> row = item.toFullSheetRow(
        deletedAt: deletedAt,
        overrideUpdatedAt: updatedAt,
      );
      await _sheets.updateRow(
        client,
        id,
        'Transactions!A${index + 1}:V${index + 1}',
        row,
      );
      return ExpenseTransaction.fromSheetRow(row);
    } finally {
      client.close();
    }
  }

  Future<void> deleteTransaction(
    String transactionId, {
    String? expectedUpdatedAt,
  }) async {
    final String cleanId = transactionId.trim();
    if (cleanId.isEmpty) return;
    final String id = _requireSpreadsheet();
    final google_auth.AuthClient client = await _auth.authorizedClient();
    try {
      final List<List<Object?>> rows = await _sheets.readRows(
        client,
        id,
        'Transactions',
        'A:V',
      );
      final List<int> matchingIndices = <int>[];
      for (int i = 1; i < rows.length; i++) {
        final List<Object?> row = rows[i];
        if (row.isNotEmpty && '${row[0]}'.trim() == cleanId) {
          matchingIndices.add(i);
        }
      }
      // If the row is already absent remotely (deleted on another device or a
      // previous interrupted request actually succeeded on Google's backend),
      // treat remote deletion as idempotently complete so retries succeed.
      if (matchingIndices.isEmpty) {
        return;
      }
      if (matchingIndices.length == 1 &&
          expectedUpdatedAt != null &&
          expectedUpdatedAt.trim().isNotEmpty) {
        final List<Object?> row = rows[matchingIndices.single];
        final String actualVersion = sheetRowVersion(row);
        if (actualVersion != expectedUpdatedAt) {
          throw ConflictFailure(
            _toPhase4(ExpenseTransaction.fromSheetRow(row)),
          );
        }
      }
      final google_sheets.Spreadsheet book = await retryGoogleRequest(
        () =>
            google_sheets.SheetsApi(client).spreadsheets
                .get(id, $fields: 'sheets(properties(sheetId,title))'),
      );
      final int? sheetId = (book.sheets ?? <google_sheets.Sheet>[])
          .where((s) => s.properties?.title == 'Transactions')
          .firstOrNull
          ?.properties
          ?.sheetId;
      if (sheetId == null) {
        throw StateError('Transactions worksheet is missing.');
      }
      // Delete from highest row index to lowest so earlier indices stay valid.
      final List<google_sheets.Request> requests = matchingIndices.reversed
          .map(
            (int index) => google_sheets.Request(
              deleteDimension: google_sheets.DeleteDimensionRequest(
                range: google_sheets.DimensionRange(
                  sheetId: sheetId,
                  dimension: 'ROWS',
                  startIndex: index,
                  endIndex: index + 1,
                ),
              ),
            ),
          )
          .toList(growable: false);
      // Sheets lacks atomic compare-and-set; another editor can modify a row
      // between reading this version and issuing the row deletion.
      await retryGoogleRequest(
        () => google_sheets.SheetsApi(client).spreadsheets.batchUpdate(
          google_sheets.BatchUpdateSpreadsheetRequest(requests: requests),
          id,
        ),
      );
    } finally {
      client.close();
    }
  }

  Future<void> addCategory(ExpenseCategory category) async {
    final google_auth.AuthClient client = await _auth.authorizedClient();
    try {
      await _sheets.appendRow(
        client,
        _requireSpreadsheet(),
        'Categories!A:E',
        category.toSheetRow(),
      );
    } finally {
      client.close();
    }
  }

  Future<void> updateCategory(ExpenseCategory category) async {
    final String id = _requireSpreadsheet();
    final google_auth.AuthClient client = await _auth.authorizedClient();
    try {
      final List<List<Object?>> rows = await _sheets.readRows(
        client,
        id,
        'Categories',
        'A:E',
      );
      final int index = rows.indexWhere(
        (List<Object?> row) => row.isNotEmpty && '${row[0]}' == category.id,
      );
      if (index < 1) {
        throw StateError(
          'This category no longer exists in the connected sheet.',
        );
      }
      await _sheets.updateRow(
        client,
        id,
        'Categories!A${index + 1}:E${index + 1}',
        category.toSheetRow(),
      );
    } finally {
      client.close();
    }
  }

  Future<void> deleteCategory(String categoryId) async {
    final String id = _requireSpreadsheet();
    final google_auth.AuthClient client = await _auth.authorizedClient();
    try {
      await _sheets.deleteCategoryRow(id, categoryId, client: client);
    } finally {
      client.close();
    }
  }

  Future<int> reassignTransactionsCategory({
    required String fromCategoryId,
    required ExpenseCategory targetCategory,
    Map<String, String> expectedUpdatedAtByTxId = const <String, String>{},
    void Function(int processed, int total)? onProgress,
  }) async {
    final String id = _requireSpreadsheet();
    final google_auth.AuthClient client = await _auth.authorizedClient();
    try {
      return await _sheets.reassignTransactionsCategory(
        id,
        fromCategoryId: fromCategoryId,
        targetCategoryId: targetCategory.id,
        targetCategoryName: targetCategory.name,
        expectedUpdatedAtByTxId: expectedUpdatedAtByTxId,
        client: client,
        onProgress: onProgress,
      );
    } finally {
      client.close();
    }
  }

  Future<void> upsertSettings(Map<String, Object?> updates) async {
    if (updates.isEmpty) return;
    final String id = _requireSpreadsheet();
    final google_auth.AuthClient client = await _auth.authorizedClient();
    try {
      await _sheets.updateSettings(id, updates, client: client);
    } finally {
      client.close();
    }
  }

  Future<void> setSalary(int amountMinor) =>
      _setSetting('salaryMinor', amountMinor);

  Future<void> setMonthlyBudget(int amountMinor) =>
      upsertSettings(<String, Object?>{
        'monthlyBudgetMinor': amountMinor,
        'monthlyBudget': amountMinor ~/ 100,
      });

  Future<void> setCurrency(String currency) =>
      _setSetting('currency', currency);

  Future<void> setBudget(
    String month,
    String categoryId,
    int amountMinor,
  ) async {
    final String id = _requireSpreadsheet();
    final google_auth.AuthClient client = await _auth.authorizedClient();
    try {
      final List<List<Object?>> rows = await _sheets.readRows(
        client,
        id,
        'Budgets',
        'A:C',
      );
      final int index = rows.indexWhere(
        (List<Object?> row) =>
            row.length >= 2 &&
            '${row[0]}' == month &&
            '${row[1]}' == categoryId,
      );
      final List<Object?> updated = <Object?>[month, categoryId, amountMinor];
      if (index < 1) {
        await _sheets.appendRow(client, id, 'Budgets!A:C', updated);
      } else {
        await _sheets.updateRow(
          client,
          id,
          'Budgets!A${index + 1}:C${index + 1}',
          updated,
        );
      }
    } finally {
      client.close();
    }
  }

  Future<void> disconnect() async {
    final SharedPreferences preferences = await SharedPreferences.getInstance();
    await preferences.remove(_spreadsheetPreferenceKey);
    _spreadsheetId = null;
  }

  Future<void> _setSetting(String key, Object value) async {
    final String id = _requireSpreadsheet();
    final google_auth.AuthClient client = await _auth.authorizedClient();
    try {
      final List<List<Object?>> rows = await _sheets.readRows(
        client,
        id,
        'Settings',
        'A:B',
      );
      final int index = rows.indexWhere(
        (List<Object?> row) => row.isNotEmpty && '${row[0]}' == key,
      );
      if (index < 1) {
        await _sheets.appendRow(client, id, 'Settings!A:B', <Object?>[
          key,
          value,
        ]);
      } else {
        await _sheets.updateCell(client, id, 'Settings!B${index + 1}', value);
      }
    } finally {
      client.close();
    }
  }

  Future<void> addPersonRecord(PersonModel person) async {
    final String id = _requireSpreadsheet();
    final google_auth.AuthClient client = await _auth.authorizedClient();
    try {
      await _sheets.appendPerson(client, id, person);
    } finally {
      client.close();
    }
  }

  Future<void> updatePersonRecord(PersonModel person) async {
    final String id = _requireSpreadsheet();
    final google_auth.AuthClient client = await _auth.authorizedClient();
    try {
      await _sheets.updatePerson(client, id, person);
    } finally {
      client.close();
    }
  }

  Future<void> deletePersonRecord(String personId) async {
    final String id = _requireSpreadsheet();
    final google_auth.AuthClient client = await _auth.authorizedClient();
    try {
      await _sheets.deletePerson(client, id, personId);
    } finally {
      client.close();
    }
  }

  Future<void> replaceTransactionAllocations(
    String transactionId,
    List<ExpenseAllocationModel> allocations,
  ) async {
    final String id = _requireSpreadsheet();
    final google_auth.AuthClient client = await _auth.authorizedClient();
    try {
      await _sheets.replaceTransactionAllocations(
        client,
        id,
        transactionId,
        allocations,
      );
    } finally {
      client.close();
    }
  }

  Future<void> addSettlementRecord(SettlementModel settlement) async {
    final String id = _requireSpreadsheet();
    final google_auth.AuthClient client = await _auth.authorizedClient();
    try {
      await _sheets.appendSettlement(client, id, settlement);
    } finally {
      client.close();
    }
  }

  Future<void> updateSettlementRecord(SettlementModel settlement) async {
    final String id = _requireSpreadsheet();
    final google_auth.AuthClient client = await _auth.authorizedClient();
    try {
      await _sheets.updateSettlement(client, id, settlement);
    } finally {
      client.close();
    }
  }

  Future<void> deleteSettlementRecord(String settlementId) async {
    final String id = _requireSpreadsheet();
    final google_auth.AuthClient client = await _auth.authorizedClient();
    try {
      await _sheets.deleteSettlement(client, id, settlementId);
    } finally {
      client.close();
    }
  }

  Future<void> upsertRepaymentRecord(RepaymentModel repayment) async {
    final String id = _requireSpreadsheet();
    final google_auth.AuthClient client = await _auth.authorizedClient();
    try {
      await _sheets.upsertRepayment(client, id, repayment);
    } finally {
      client.close();
    }
  }

  Future<void> deleteRepaymentRecord(String repaymentId) async {
    final String id = _requireSpreadsheet();
    final google_auth.AuthClient client = await _auth.authorizedClient();
    try {
      await _sheets.deleteRepayment(client, id, repaymentId);
    } finally {
      client.close();
    }
  }

  Future<void> addRepaymentPaymentRecord(RepaymentPaymentModel payment) async {
    final String id = _requireSpreadsheet();
    final google_auth.AuthClient client = await _auth.authorizedClient();
    try {
      await _sheets.appendRepaymentPayment(client, id, payment);
    } finally {
      client.close();
    }
  }

  Future<void> updateRepaymentPaymentRecord(
    RepaymentPaymentModel payment,
  ) async {
    final String id = _requireSpreadsheet();
    final google_auth.AuthClient client = await _auth.authorizedClient();
    try {
      await _sheets.updateRepaymentPayment(client, id, payment);
    } finally {
      client.close();
    }
  }

  Future<void> deleteRepaymentPaymentRecord(String repaymentPaymentId) async {
    final String id = _requireSpreadsheet();
    final google_auth.AuthClient client = await _auth.authorizedClient();
    try {
      await _sheets.deleteRepaymentPayment(client, id, repaymentPaymentId);
    } finally {
      client.close();
    }
  }

  Future<void> _saveId(String id) async {
    final SharedPreferences preferences = await SharedPreferences.getInstance();
    await preferences.setString(_spreadsheetPreferenceKey, id);
    _spreadsheetId = id;
  }

  String _requireSpreadsheet() {
    final String? id = _spreadsheetId;
    if (id == null || id.isEmpty) {
      throw StateError('Connect a Google Sheet first.');
    }
    return id;
  }

  String _extractSpreadsheetId(String value) {
    final RegExpMatch? match =
        RegExp(r'/spreadsheets/d/([^/?#]+)').firstMatch(value) ??
        RegExp(r'^([A-Za-z0-9_-]{20,})$').firstMatch(value);
    return match?.group(1) ?? '';
  }
}

phase4.TransactionModel _toPhase4(ExpenseTransaction transaction) {
  final value = transaction.occurredAt;
  return phase4.TransactionModel(
    transactionId: transaction.id,
    type: transaction.type == TransactionType.income
        ? phase4.TransactionType.income
        : phase4.TransactionType.expense,
    title: transaction.title,
    amountMinor: transaction.amountMinor,
    categoryId: transaction.categoryId,
    categoryName: transaction.categoryName,
    date:
        '${value.year.toString().padLeft(4, '0')}-${value.month.toString().padLeft(2, '0')}-${value.day.toString().padLeft(2, '0')}',
    time:
        '${value.hour.toString().padLeft(2, '0')}:${value.minute.toString().padLeft(2, '0')}',
    paymentMethod: transaction.paymentMethod,
    notes: transaction.notes,
    updatedAt: transaction.updatedAt,
    paidBy: transaction.paidBy,
    paidFor: transaction.paidFor,
    paidById: transaction.paidById,
    paidForIds: transaction.paidForIds,
    splitMethod: transaction.splitMethod,
    allocationRef: transaction.allocationRef,
    incomeFrom: transaction.incomeFrom,
    incomeById: transaction.incomeById,
    receivedById: transaction.receivedById,
    incomeRelationshipType: transaction.incomeRelationshipType,
    relatedSettlementId: transaction.relatedSettlementId,
  );
}
