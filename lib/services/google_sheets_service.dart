// Google API operation implementations keep request bodies compact here.
// ignore_for_file: curly_braces_in_flow_control_structures

import 'dart:async';
import 'dart:isolate';

import 'package:googleapis/drive/v3.dart' as drive;
import 'package:googleapis/sheets/v4.dart' as sheets;
import 'package:googleapis_auth/googleapis_auth.dart' as google_auth;

import '../core/utils/google_retry.dart';
import '../core/utils/transaction_deduplicator.dart';
import '../core/errors/app_failure.dart';
import '../models/expense_allocation_model.dart';
import '../models/expense_category.dart';
import '../models/expense_transaction.dart';
import '../models/person_model.dart';
import '../models/repayment_model.dart';
import '../models/repayment_payment_model.dart';
import '../models/settlement_model.dart';
import '../models/transaction_model.dart' as model;
import '../models/category_model.dart';
import '../models/user_settings_model.dart';
import '../core/errors/conflict_failure.dart';

const List<String> transactionHeaders = <String>[
  'id',
  'type',
  'title',
  'amountMinor',
  'categoryId',
  'categoryName',
  'occurredAt',
  'paymentMethod',
  'notes',
  'deletedAt',
  'updatedAt',
  'paid_by',
  'paid_for',
  'paid_by_id',
  'paid_for_ids',
  'split_method',
  'allocation_ref',
  'income_from',
  'income_by_person_id',
  'received_by_person_id',
  'income_relationship_type',
  'related_settlement_id',
];
const List<String> phase4TransactionHeaders = <String>[
  'id',
  'type',
  'title',
  'amountMinor',
  'categoryId',
  'categoryName',
  'occurredAt',
  'paymentMethod',
  'notes',
  'deletedAt',
  'updatedAt',
];
const List<String> peopleHeaders = <String>[
  'person_id',
  'person_name',
  'notes',
  'status',
  'created_at',
  'updated_at',
];
const List<String> allocationHeaders = <String>[
  'allocation_id',
  'transaction_id',
  'person_id',
  'share_amount',
  'paid_amount',
  'payment_status',
  'created_at',
  'updated_at',
];
const List<String> settlementHeaders = <String>[
  'settlement_id',
  'person_id',
  'amount',
  'payment_direction',
  'settlement_date',
  'note',
  'related_transaction_id',
  'created_at',
];
const List<String> repaymentHeaders = <String>[
  'repayment_id',
  'source_income_transaction_id',
  'person_id',
  'original_amount',
  'returned_amount',
  'remaining_amount',
  'status',
  'created_at',
  'updated_at',
];
const List<String> repaymentPaymentHeaders = <String>[
  'repayment_payment_id',
  'repayment_id',
  'person_id',
  'payment_amount',
  'payment_date',
  'payment_method',
  'notes',
  'created_at',
];
const List<String> categoryHeaders = <String>[
  'id',
  'name',
  'type',
  'isActive',
  'monthlyBudgetMinor',
];
const List<String> settingsHeaders = <String>['key', 'value'];
const List<String> budgetHeaders = <String>[
  'month',
  'categoryId',
  'amountMinor',
];

/// All spreadsheet reads and writes pass through this service. Each operation
/// opens an authorized client and closes it afterwards; cell values use RAW.
class GoogleSheetsService {
  const GoogleSheetsService();

  /// Idempotently initializes all required worksheets, column headers, default
  /// settings, and default categories, then verifies the schema before returning.
  Future<void> initialiseWorkbook(
    String spreadsheetId, {
    required google_auth.AuthClient client,
    required String displayName,
    DateTime? now,
    bool closeClient = true,
  }) async {
    if (spreadsheetId.trim().isEmpty) {
      throw const AppFailure(
        AppFailureKind.invalid,
        'Invalid spreadsheet ID. Cannot initialize worksheets.',
      );
    }
    final DateTime date = now ?? DateTime.now();
    final String month =
        '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}';
    try {
      final sheets.SheetsApi api = sheets.SheetsApi(client);
      final sheets.Spreadsheet current = await retryGoogleRequest(
        () => api.spreadsheets.get(
          spreadsheetId,
          $fields: 'sheets(properties(sheetId,title))',
        ),
      );
      final List<sheets.Sheet> existingSheets =
          current.sheets ?? <sheets.Sheet>[];
      final Map<String, int> sheetIdsByTitle = <String, int>{};
      for (final sheets.Sheet s in existingSheets) {
        final String? title = s.properties?.title;
        final int? sheetId = s.properties?.sheetId;
        if (title != null && sheetId != null) {
          sheetIdsByTitle[title] = sheetId;
        }
      }

      const Set<String> requiredTabs = <String>{
        'Transactions',
        'Settings',
        'Categories',
        'Budgets',
      };
      final List<sheets.Request> structuralRequests = <sheets.Request>[];
      final Set<int> usedIds = sheetIdsByTitle.values.toSet();
      int nextUnusedId(int seed) {
        int candidate = seed;
        while (usedIds.contains(candidate)) {
          candidate++;
        }
        usedIds.add(candidate);
        return candidate;
      }

      // Ensure Transactions exists (rename initial default blank tab if present).
      int? transactionsId = sheetIdsByTitle['Transactions'];
      if (transactionsId == null) {
        final sheets.Sheet? renameCandidate = existingSheets.where((
          sheets.Sheet s,
        ) {
          final String t = s.properties?.title ?? '';
          return !requiredTabs.contains(t) && s.properties?.sheetId != null;
        }).firstOrNull;
        if (renameCandidate?.properties?.sheetId != null) {
          transactionsId = renameCandidate!.properties!.sheetId!;
          structuralRequests.add(
            sheets.Request(
              updateSheetProperties: sheets.UpdateSheetPropertiesRequest(
                properties: sheets.SheetProperties(
                  sheetId: transactionsId,
                  title: 'Transactions',
                  gridProperties: sheets.GridProperties(frozenRowCount: 1),
                ),
                fields: 'title,gridProperties.frozenRowCount',
              ),
            ),
          );
          structuralRequests.addAll(<sheets.Request>[
            _headerCells(transactionsId, transactionHeaders),
            _formatColumn(transactionsId, 3, 'NUMBER'),
            _formatColumn(transactionsId, 6, 'TEXT'),
            _formatColumn(transactionsId, 9, 'TEXT'),
          ]);
        } else {
          transactionsId = nextUnusedId(873420);
          structuralRequests.add(
            sheets.Request(
              addSheet: sheets.AddSheetRequest(
                properties: sheets.SheetProperties(
                  sheetId: transactionsId,
                  title: 'Transactions',
                  gridProperties: sheets.GridProperties(frozenRowCount: 1),
                ),
              ),
            ),
          );
          structuralRequests.addAll(<sheets.Request>[
            _headerCells(transactionsId, transactionHeaders),
            _formatColumn(transactionsId, 3, 'NUMBER'),
            _formatColumn(transactionsId, 6, 'TEXT'),
            _formatColumn(transactionsId, 9, 'TEXT'),
          ]);
        }
      }

      if (!sheetIdsByTitle.containsKey('Settings')) {
        final int settingsId = nextUnusedId(873421);
        structuralRequests.addAll(<sheets.Request>[
          sheets.Request(
            addSheet: sheets.AddSheetRequest(
              properties: sheets.SheetProperties(
                sheetId: settingsId,
                title: 'Settings',
                gridProperties: sheets.GridProperties(frozenRowCount: 1),
              ),
            ),
          ),
          _headerCells(settingsId, settingsHeaders),
        ]);
      }

      if (!sheetIdsByTitle.containsKey('Categories')) {
        final int categoriesId = nextUnusedId(873422);
        structuralRequests.addAll(<sheets.Request>[
          sheets.Request(
            addSheet: sheets.AddSheetRequest(
              properties: sheets.SheetProperties(
                sheetId: categoriesId,
                title: 'Categories',
                gridProperties: sheets.GridProperties(frozenRowCount: 1),
              ),
            ),
          ),
          _headerCells(categoriesId, categoryHeaders),
          _formatColumn(categoriesId, 4, 'NUMBER'),
        ]);
      }

      if (!sheetIdsByTitle.containsKey('Budgets')) {
        final int budgetsId = nextUnusedId(873423);
        structuralRequests.addAll(<sheets.Request>[
          sheets.Request(
            addSheet: sheets.AddSheetRequest(
              properties: sheets.SheetProperties(
                sheetId: budgetsId,
                title: 'Budgets',
                gridProperties: sheets.GridProperties(frozenRowCount: 1),
              ),
            ),
          ),
          _headerCells(budgetsId, budgetHeaders),
          _formatColumn(budgetsId, 2, 'NUMBER'),
        ]);
      }

      if (!sheetIdsByTitle.containsKey('People')) {
        final int peopleId = nextUnusedId(873424);
        structuralRequests.addAll(<sheets.Request>[
          sheets.Request(
            addSheet: sheets.AddSheetRequest(
              properties: sheets.SheetProperties(
                sheetId: peopleId,
                title: 'People',
                gridProperties: sheets.GridProperties(frozenRowCount: 1),
              ),
            ),
          ),
          _headerCells(peopleId, peopleHeaders),
        ]);
      }

      if (!sheetIdsByTitle.containsKey('Allocations')) {
        final int allocId = nextUnusedId(873425);
        structuralRequests.addAll(<sheets.Request>[
          sheets.Request(
            addSheet: sheets.AddSheetRequest(
              properties: sheets.SheetProperties(
                sheetId: allocId,
                title: 'Allocations',
                gridProperties: sheets.GridProperties(frozenRowCount: 1),
              ),
            ),
          ),
          _headerCells(allocId, allocationHeaders),
          _formatColumn(allocId, 3, 'NUMBER'),
          _formatColumn(allocId, 4, 'NUMBER'),
        ]);
      }

      if (!sheetIdsByTitle.containsKey('Settlements')) {
        final int settleId = nextUnusedId(873426);
        structuralRequests.addAll(<sheets.Request>[
          sheets.Request(
            addSheet: sheets.AddSheetRequest(
              properties: sheets.SheetProperties(
                sheetId: settleId,
                title: 'Settlements',
                gridProperties: sheets.GridProperties(frozenRowCount: 1),
              ),
            ),
          ),
          _headerCells(settleId, settlementHeaders),
          _formatColumn(settleId, 2, 'NUMBER'),
        ]);
      }

      if (structuralRequests.isNotEmpty) {
        await retryGoogleRequest(
          () => api.spreadsheets.batchUpdate(
            sheets.BatchUpdateSpreadsheetRequest(requests: structuralRequests),
            spreadsheetId,
          ),
        );
      }

      // Inspect current cell contents so retries never duplicate headers or categories.
      final List<List<List<Object?>>> existingData = await readMultipleRanges(
        client,
        spreadsheetId,
        const <String>[
          'Transactions!A1:K1',
          'Settings!A:B',
          'Categories!A:E',
          'Budgets!A1:C1',
        ],
      );
      final List<List<Object?>> txRows = existingData[0];
      final List<List<Object?>> settingsRows = existingData[1];
      final List<List<Object?>> categoryRows = existingData[2];
      final List<List<Object?>> budgetRows = existingData[3];

      final List<sheets.ValueRange> valueUpdates = <sheets.ValueRange>[];
      if (txRows.isEmpty || txRows.first.isEmpty) {
        valueUpdates.add(
          sheets.ValueRange(
            range: 'Transactions!A1:K1',
            values: <List<Object?>>[
              <Object?>[...transactionHeaders],
            ],
          ),
        );
      }
      if (budgetRows.isEmpty || budgetRows.first.isEmpty) {
        valueUpdates.add(
          sheets.ValueRange(
            range: 'Budgets!A1:C1',
            values: <List<Object?>>[
              <Object?>[...budgetHeaders],
            ],
          ),
        );
      }

      final Map<String, Object?> existingSettings = <String, Object?>{};
      for (final List<Object?> row in settingsRows.skip(1)) {
        if (row.isNotEmpty && row[0] != null) {
          existingSettings['${row[0]}'.trim()] = row.length > 1 ? row[1] : '';
        }
      }
      final String existingConfiguredName =
          '${existingSettings['profile_name'] ?? ''}'.trim().isNotEmpty
          ? '${existingSettings['profile_name']}'.trim()
          : '${existingSettings['displayName'] ?? ''}'.trim();
      final String initialProfileName = existingConfiguredName.isNotEmpty
          ? existingConfiguredName
          : displayName.trim();
      final Map<String, Object?> defaultSettingsMap = <String, Object?>{
        'schemaVersion': 1,
        'setupCompleted': false,
        'setupMonth': month,
        'monthlySalary': 0,
        'monthlyBudget': 0,
        'currency': 'INR',
        'displayName': initialProfileName,
        'profile_name': initialProfileName,
        'defaultMonth': month,
      };
      if (settingsRows.isEmpty || settingsRows.first.isEmpty) {
        final List<List<Object?>> settingsValues = <List<Object?>>[
          settingsHeaders,
          for (final MapEntry<String, Object?> entry
              in defaultSettingsMap.entries)
            <Object?>[entry.key, existingSettings[entry.key] ?? entry.value],
        ];
        valueUpdates.add(
          sheets.ValueRange(
            range: 'Settings!A1:B${settingsValues.length}',
            values: settingsValues,
          ),
        );
      } else {
        final int baseRow = settingsRows.length + 1;
        final List<List<Object?>> missingSettings = <List<Object?>>[
          for (final MapEntry<String, Object?> entry
              in defaultSettingsMap.entries)
            if (!existingSettings.containsKey(entry.key))
              <Object?>[entry.key, entry.value],
        ];
        if (missingSettings.isNotEmpty) {
          valueUpdates.add(
            sheets.ValueRange(
              range:
                  'Settings!A$baseRow:B${baseRow + missingSettings.length - 1}',
              values: missingSettings,
            ),
          );
        }
      }

      final bool hasCategoryDataRows = categoryRows
          .skip(1)
          .any(
            (List<Object?> row) => row.any(
              (Object? cell) => cell != null && '$cell'.trim().isNotEmpty,
            ),
          );
      if (categoryRows.isEmpty || categoryRows.first.isEmpty) {
        final List<List<Object?>> categories = <List<Object?>>[
          categoryHeaders,
          if (!hasCategoryDataRows)
            for (final ExpenseCategory category in defaultExpenseCategories)
              category.toSheetRow(),
        ];
        valueUpdates.add(
          sheets.ValueRange(
            range: 'Categories!A1:E${categories.length}',
            values: categories,
          ),
        );
      } else if (!hasCategoryDataRows) {
        final List<List<Object?>> defaults = <List<Object?>>[
          for (final ExpenseCategory category in defaultExpenseCategories)
            category.toSheetRow(),
        ];
        valueUpdates.add(
          sheets.ValueRange(
            range: 'Categories!A2:E${defaults.length + 1}',
            values: defaults,
          ),
        );
      }

      if (valueUpdates.isNotEmpty) {
        await retryGoogleRequest(
          () => api.spreadsheets.values.batchUpdate(
            sheets.BatchUpdateValuesRequest(
              valueInputOption: 'RAW',
              data: valueUpdates,
            ),
            spreadsheetId,
          ),
        );
      }

      // Verify required tabs & headers are readable before returning.
      final WorkbookInspectionResult verification = await inspectWorkbook(
        client,
        spreadsheetId,
      );
      if (verification.missingWorksheets.isNotEmpty ||
          verification.missingHeaders.isNotEmpty) {
        throw StateError(
          'Spreadsheet verification failed after initialization: missing ${verification.missingWorksheets.join(', ')} ${verification.missingHeaders.join(', ')}.'
              .trim(),
        );
      }
    } finally {
      if (closeClient) {
        client.close();
      }
    }
  }

  Future<void> updateSetupSettings(
    String spreadsheetId, {
    required google_auth.AuthClient client,
    required int salaryRupees,
    required String displayName,
  }) async {
    try {
      final DateTime now = DateTime.now();
      final String month =
          '${now.year.toString().padLeft(4, '0')}-${now.month.toString().padLeft(2, '0')}';
      await updateSettings(spreadsheetId, <String, Object?>{
        'schemaVersion': 1,
        'setupCompleted': true,
        'setupMonth': month,
        'monthlySalary': salaryRupees,
        'monthlyBudget': 0,
        'currency': 'INR',
        'displayName': displayName,
        'profile_name': displayName,
        'defaultMonth': month,
      }, client: client);
    } finally {
      client.close();
    }
  }

  Future<bool> validatePhase3Workbook(
    String spreadsheetId, {
    required google_auth.AuthClient client,
  }) async {
    final spreadsheet = await sheets.SheetsApi(client).spreadsheets
        .get(spreadsheetId, $fields: 'sheets(properties(title))')
        .timeout(const Duration(seconds: 20));
    final titles = (spreadsheet.sheets ?? <sheets.Sheet>[])
        .map((e) => e.properties?.title)
        .whereType<String>()
        .toSet();
    if (!titles.containsAll(<String>{
      'Transactions',
      'Settings',
      'Categories',
    })) {
      throw const FormatException(
        'The spreadsheet is missing one or more required worksheets.',
      );
    }
    final rows = await readRows(
      client,
      spreadsheetId,
      'Settings',
      'A:B',
    ).timeout(const Duration(seconds: 20));
    final complete =
        rows
            .skip(1)
            .where((r) => r.length > 1 && '${r[0]}' == 'setupCompleted')
            .map((r) => '${r[1]}'.toLowerCase() == 'true')
            .firstOrNull ??
        false;
    return complete;
  }

  static sheets.Request _headerCells(int sheetId, List<String> headers) =>
      sheets.Request(
        updateCells: sheets.UpdateCellsRequest(
          range: sheets.GridRange(
            sheetId: sheetId,
            startRowIndex: 0,
            endRowIndex: 1,
            startColumnIndex: 0,
            endColumnIndex: headers.length,
          ),
          rows: <sheets.RowData>[
            sheets.RowData(
              values: <sheets.CellData>[
                for (final String header in headers)
                  sheets.CellData(
                    userEnteredValue: sheets.ExtendedValue(stringValue: header),
                    userEnteredFormat: sheets.CellFormat(
                      textFormat: sheets.TextFormat(bold: true),
                    ),
                  ),
              ],
            ),
          ],
          fields: 'userEnteredValue,userEnteredFormat.textFormat.bold',
        ),
      );

  static sheets.Request _formatColumn(int sheetId, int column, String type) =>
      sheets.Request(
        repeatCell: sheets.RepeatCellRequest(
          range: sheets.GridRange(
            sheetId: sheetId,
            startRowIndex: 1,
            startColumnIndex: column,
            endColumnIndex: column + 1,
          ),
          cell: sheets.CellData(
            userEnteredFormat: sheets.CellFormat(
              numberFormat: sheets.NumberFormat(type: type),
            ),
          ),
          fields: 'userEnteredFormat.numberFormat',
        ),
      );

  Future<String> createWorkbook(
    google_auth.AuthClient client, {
    required String title,
  }) async {
    final sheets.SheetsApi sheetsApi = sheets.SheetsApi(client);
    final sheets.Spreadsheet created = await sheetsApi.spreadsheets.create(
      sheets.Spreadsheet(
        properties: sheets.SpreadsheetProperties(title: title),
        sheets: <sheets.Sheet>[
          for (final String title in <String>[
            'Transactions',
            'Categories',
            'Settings',
            'Budgets',
          ])
            sheets.Sheet(properties: sheets.SheetProperties(title: title)),
        ],
      ),
      $fields: 'spreadsheetId,spreadsheetUrl,sheets(properties(title,sheetId))',
    );
    final String? id = created.spreadsheetId;
    if (id == null || id.isEmpty) {
      throw StateError('Google Sheets created a workbook without an ID.');
    }

    final List<sheets.ValueRange> initialRanges = <sheets.ValueRange>[
      sheets.ValueRange(
        range: 'Transactions!A1:Q1',
        values: <List<Object?>>[
          <Object?>[...transactionHeaders],
        ],
      ),
      sheets.ValueRange(
        range: 'Categories!A1:E1',
        values: <List<Object?>>[
          <Object?>[...categoryHeaders],
        ],
      ),
      sheets.ValueRange(
        range: 'Categories!A2:E${defaultExpenseCategories.length + 1}',
        values: <List<Object?>>[
          for (final ExpenseCategory category in defaultExpenseCategories)
            category.toSheetRow(),
        ],
      ),
      sheets.ValueRange(
        range: 'Settings!A1:B1',
        values: <List<Object?>>[
          <Object?>[...settingsHeaders],
        ],
      ),
      sheets.ValueRange(
        range: 'Settings!A2:B3',
        values: <List<Object?>>[
          <Object?>['currency', 'INR'],
          <Object?>['salaryMinor', 0],
        ],
      ),
      sheets.ValueRange(
        range: 'Budgets!A1:C1',
        values: <List<Object?>>[
          <Object?>[...budgetHeaders],
        ],
      ),
    ];
    await sheetsApi.spreadsheets.values.batchUpdate(
      sheets.BatchUpdateValuesRequest(
        valueInputOption: 'RAW',
        data: initialRanges,
      ),
      id,
    );
    await drive.DriveApi(client).files.update(
      drive.File(
        appProperties: <String, String>{
          'app': 'expense_journal_budget',
          'ejbSchema': '1',
          'ejbProduct': 'expense-journal-budget',
        },
      ),
      id,
      $fields: 'id,name,appProperties',
    );
    return id;
  }

  Future<void> validateSpreadsheet(
    google_auth.AuthClient client,
    String spreadsheetId,
  ) async {
    final sheets.SheetsApi api = sheets.SheetsApi(client);
    final sheets.Spreadsheet spreadsheet = await api.spreadsheets.get(
      spreadsheetId,
      $fields: 'spreadsheetId,sheets(properties(title))',
    );
    final Set<String> titles = (spreadsheet.sheets ?? <sheets.Sheet>[])
        .map((sheets.Sheet sheet) => sheet.properties?.title ?? '')
        .toSet();
    if (!titles.contains('Transactions')) {
      throw const FormatException(
        'This workbook has no Transactions tab. Create a new app workbook or choose a compatible sheet.',
      );
    }

    final List<List<Object?>> transactionRows = await readRows(
      client,
      spreadsheetId,
      'Transactions',
      'A:K',
    );
    if (transactionRows.isEmpty) {
      await updateRow(
        client,
        spreadsheetId,
        'Transactions!A1:V1',
        transactionHeaders,
      );
    } else {
      final List<String> header = transactionRows.first
          .map((Object? cell) => '${cell ?? ''}')
          .toList(growable: false);
      // Validate against core 11 columns (`phase4TransactionHeaders`) so
      // older 11-column or 17-column sheets stay compatible when optional
      // columns (`L:R`) are appended cleanly over time.
      if (header.length < phase4TransactionHeaders.length ||
          !List<String>.generate(
            phase4TransactionHeaders.length,
            (int index) => header[index],
          ).asMap().entries.every(
            (MapEntry<int, String> entry) =>
                entry.value == phase4TransactionHeaders[entry.key],
          )) {
        throw const FormatException(
          'This workbook uses a different Transactions column layout. Use a workbook with the Expense Journal & Budget headers.',
        );
      }
    }

    final List<String> missingTabs = <String>[
      for (final String title in <String>['Categories', 'Settings', 'Budgets'])
        if (!titles.contains(title)) title,
    ];
    if (missingTabs.isNotEmpty) {
      await api.spreadsheets.batchUpdate(
        sheets.BatchUpdateSpreadsheetRequest(
          requests: <sheets.Request>[
            for (final String title in missingTabs)
              sheets.Request(
                addSheet: sheets.AddSheetRequest(
                  properties: sheets.SheetProperties(title: title),
                ),
              ),
          ],
        ),
        spreadsheetId,
      );
    }

    final List<sheets.ValueRange> initialRanges = <sheets.ValueRange>[];
    final List<List<Object?>> categoryRows = await readRows(
      client,
      spreadsheetId,
      'Categories',
      'A:E',
    );
    if (categoryRows.isEmpty) {
      initialRanges.addAll(<sheets.ValueRange>[
        sheets.ValueRange(
          range: 'Categories!A1:E1',
          values: <List<Object?>>[
            <Object?>[...categoryHeaders],
          ],
        ),
        sheets.ValueRange(
          range: 'Categories!A2:E${defaultExpenseCategories.length + 1}',
          values: <List<Object?>>[
            for (final ExpenseCategory category in defaultExpenseCategories)
              category.toSheetRow(),
          ],
        ),
      ]);
    }
    final List<List<Object?>> settingsRows = await readRows(
      client,
      spreadsheetId,
      'Settings',
      'A:B',
    );
    if (settingsRows.isEmpty) {
      initialRanges.addAll(<sheets.ValueRange>[
        sheets.ValueRange(
          range: 'Settings!A1:B1',
          values: <List<Object?>>[
            <Object?>[...settingsHeaders],
          ],
        ),
        sheets.ValueRange(
          range: 'Settings!A2:B3',
          values: <List<Object?>>[
            <Object?>['currency', 'INR'],
            <Object?>['salaryMinor', 0],
          ],
        ),
      ]);
    }
    final List<List<Object?>> budgetRows = await readRows(
      client,
      spreadsheetId,
      'Budgets',
      'A:C',
    );
    if (budgetRows.isEmpty) {
      initialRanges.add(
        sheets.ValueRange(
          range: 'Budgets!A1:C1',
          values: <List<Object?>>[
            <Object?>[...budgetHeaders],
          ],
        ),
      );
    }
    if (initialRanges.isNotEmpty) {
      await api.spreadsheets.values.batchUpdate(
        sheets.BatchUpdateValuesRequest(
          valueInputOption: 'RAW',
          data: initialRanges,
        ),
        spreadsheetId,
      );
    }
  }

  /// Non-destructive Phase 4 inspection of an existing spreadsheet.
  /// Never writes or alters any worksheet or header row.
  Future<WorkbookInspectionResult> inspectWorkbook(
    google_auth.AuthClient client,
    String spreadsheetId,
  ) async {
    final sheets.SheetsApi api = sheets.SheetsApi(client);
    final sheets.Spreadsheet spreadsheet = await retryGoogleRequest(
      () => api.spreadsheets.get(
        spreadsheetId,
        $fields: 'spreadsheetId,sheets(properties(title))',
      ),
    );
    final Set<String> titles = (spreadsheet.sheets ?? <sheets.Sheet>[])
        .map((sheets.Sheet s) => s.properties?.title ?? '')
        .where((String t) => t.isNotEmpty)
        .toSet();

    const Map<String, List<String>> expectedMap = <String, List<String>>{
      'Transactions': phase4TransactionHeaders,
      'Categories': categoryHeaders,
      'Settings': settingsHeaders,
      'Budgets': budgetHeaders,
    };

    final List<String> missingWorksheets = <String>[];
    final List<String> missingHeaders = <String>[];
    final List<String> headerConflicts = <String>[];
    final List<String> presentTabs = <String>[];

    for (final String tab in expectedMap.keys) {
      if (!titles.contains(tab)) {
        missingWorksheets.add(tab);
      } else {
        presentTabs.add(tab);
      }
    }

    final List<String> existingOtherTabs = titles
        .where((String t) => !expectedMap.containsKey(t))
        .toList(growable: false);

    bool setupCompleted = false;
    if (presentTabs.isNotEmpty) {
      final List<String> headerRanges = <String>[
        for (final String tab in presentTabs) '$tab!A1:K1',
      ];
      final List<List<List<Object?>>> results = await readMultipleRanges(
        client,
        spreadsheetId,
        headerRanges,
      );
      for (int i = 0; i < presentTabs.length; i++) {
        final String tab = presentTabs[i];
        final List<String> expected = expectedMap[tab]!;
        final List<List<Object?>> rows = results[i];
        if (rows.isEmpty || rows.first.isEmpty) {
          missingHeaders.add(tab);
          continue;
        }
        final List<String> actual = rows.first
            .map((Object? c) => '${c ?? ''}'.trim())
            .toList(growable: false);
        final bool matches =
            actual.length >= expected.length &&
            List<int>.generate(
              expected.length,
              (int idx) => idx,
            ).every((int idx) => actual[idx] == expected[idx]);
        if (!matches) {
          headerConflicts.add(tab);
        }
      }

      if (titles.contains('Settings') &&
          !headerConflicts.contains('Settings')) {
        try {
          final List<List<Object?>> settingsRows = await readRows(
            client,
            spreadsheetId,
            'Settings',
            'A:B',
          );
          setupCompleted =
              settingsRows
                  .skip(1)
                  .where(
                    (List<Object?> r) =>
                        r.length > 1 && '${r[0]}' == 'setupCompleted',
                  )
                  .map((List<Object?> r) => '${r[1]}'.toLowerCase() == 'true')
                  .firstOrNull ??
              false;
        } catch (_) {}
      }
    }

    return WorkbookInspectionResult(
      spreadsheetId: spreadsheetId,
      missingWorksheets: missingWorksheets,
      missingHeaders: missingHeaders,
      headerConflicts: headerConflicts,
      existingOtherTabs: existingOtherTabs,
      setupCompleted: setupCompleted,
    );
  }

  /// Adds ONLY missing app worksheets and empty row-1 headers after explicit
  /// user consent. Existing rows and unrelated user tabs are never modified.
  Future<void> repairWorkbookWithConsent(
    google_auth.AuthClient client,
    String spreadsheetId,
    WorkbookInspectionResult inspection,
  ) async {
    if (inspection.headerConflicts.isNotEmpty) {
      throw FormatException(
        'Incompatible headers in: ${inspection.headerConflicts.join(', ')}. Existing columns were not altered.',
      );
    }
    final sheets.SheetsApi api = sheets.SheetsApi(client);
    if (inspection.missingWorksheets.isNotEmpty) {
      await retryGoogleRequest(
        () => api.spreadsheets.batchUpdate(
          sheets.BatchUpdateSpreadsheetRequest(
            requests: <sheets.Request>[
              for (final String title in inspection.missingWorksheets)
                sheets.Request(
                  addSheet: sheets.AddSheetRequest(
                    properties: sheets.SheetProperties(title: title),
                  ),
                ),
            ],
          ),
          spreadsheetId,
        ),
      );
    }

    final Set<String> tabsToSeed = <String>{
      ...inspection.missingWorksheets,
      ...inspection.missingHeaders,
    };
    if (tabsToSeed.isEmpty) return;

    final List<sheets.ValueRange> ranges = <sheets.ValueRange>[];
    if (tabsToSeed.contains('Transactions')) {
      ranges.add(
        sheets.ValueRange(
          range: 'Transactions!A1:K1',
          values: <List<Object?>>[transactionHeaders],
        ),
      );
    }
    if (tabsToSeed.contains('Categories')) {
      ranges.addAll(<sheets.ValueRange>[
        sheets.ValueRange(
          range: 'Categories!A1:E1',
          values: <List<Object?>>[categoryHeaders],
        ),
        sheets.ValueRange(
          range: 'Categories!A2:E${defaultExpenseCategories.length + 1}',
          values: <List<Object?>>[
            for (final ExpenseCategory c in defaultExpenseCategories)
              c.toSheetRow(),
          ],
        ),
      ]);
    }
    if (tabsToSeed.contains('Settings')) {
      ranges.addAll(<sheets.ValueRange>[
        sheets.ValueRange(
          range: 'Settings!A1:B1',
          values: <List<Object?>>[settingsHeaders],
        ),
        sheets.ValueRange(
          range: 'Settings!A2:B3',
          values: <List<Object?>>[
            <Object?>['currency', 'INR'],
            <Object?>['salaryMinor', 0],
          ],
        ),
      ]);
    }
    if (tabsToSeed.contains('Budgets')) {
      ranges.add(
        sheets.ValueRange(
          range: 'Budgets!A1:C1',
          values: <List<Object?>>[budgetHeaders],
        ),
      );
    }

    if (ranges.isNotEmpty) {
      await retryGoogleRequest(
        () => api.spreadsheets.values.batchUpdate(
          sheets.BatchUpdateValuesRequest(
            valueInputOption: 'RAW',
            data: ranges,
          ),
          spreadsheetId,
        ),
      );
    }
  }

  Future<List<drive.File>> listAccessibleWorkbooks(
    google_auth.AuthClient client,
  ) async {
    final drive.FileList result = await drive.DriveApi(client).files.list(
      q: "mimeType = 'application/vnd.google-apps.spreadsheet' and trashed = false",
      spaces: 'drive',
      pageSize: 100,
      orderBy: 'modifiedTime desc',
      $fields: 'files(id,name,mimeType,webViewLink,modifiedTime)',
    );
    return result.files ?? <drive.File>[];
  }

  Future<List<List<Object?>>> readRows(
    google_auth.AuthClient client,
    String spreadsheetId,
    String tab,
    String columns,
  ) async {
    final sheets.ValueRange result = await retryGoogleRequest(
      () => sheets.SheetsApi(client).spreadsheets.values.get(
        spreadsheetId,
        '$tab!$columns',
        valueRenderOption: 'UNFORMATTED_VALUE',
      ),
    );
    return (result.values ?? <List<Object?>>[])
        .map((List<Object?> row) => List<Object?>.of(row))
        .toList(growable: false);
  }

  /// Reads multiple worksheet ranges in a single batchGet HTTP call.
  Future<List<List<List<Object?>>>> readMultipleRanges(
    google_auth.AuthClient client,
    String spreadsheetId,
    List<String> ranges,
  ) async {
    final sheets.BatchGetValuesResponse result = await retryGoogleRequest(
      () => sheets.SheetsApi(client).spreadsheets.values.batchGet(
        spreadsheetId,
        ranges: ranges,
        valueRenderOption: 'UNFORMATTED_VALUE',
      ),
    );
    final List<sheets.ValueRange> valueRanges =
        result.valueRanges ?? <sheets.ValueRange>[];
    return List<List<List<Object?>>>.generate(ranges.length, (int i) {
      if (i >= valueRanges.length) return const <List<Object?>>[];
      return (valueRanges[i].values ?? <List<Object?>>[])
          .map((List<Object?> row) => List<Object?>.of(row))
          .toList(growable: false);
    });
  }

  Future<void> appendRow(
    google_auth.AuthClient client,
    String spreadsheetId,
    String range,
    List<Object?> row,
  ) async {
    await sheets.SheetsApi(client).spreadsheets.values
        .append(
          sheets.ValueRange(values: <List<Object?>>[row]),
          spreadsheetId,
          range,
          valueInputOption: 'RAW',
          insertDataOption: 'INSERT_ROWS',
        )
        .timeout(const Duration(seconds: 20));
  }

  Future<void> updateRow(
    google_auth.AuthClient client,
    String spreadsheetId,
    String range,
    List<Object?> row,
  ) async {
    await retryGoogleRequest(
      () => sheets.SheetsApi(client).spreadsheets.values.update(
        sheets.ValueRange(values: <List<Object?>>[row]),
        spreadsheetId,
        range,
        valueInputOption: 'RAW',
      ),
    );
  }

  Future<void> updateCell(
    google_auth.AuthClient client,
    String spreadsheetId,
    String range,
    Object value,
  ) async {
    await retryGoogleRequest(
      () => sheets.SheetsApi(client).spreadsheets.values.update(
        sheets.ValueRange(
          values: <List<Object?>>[
            <Object?>[value],
          ],
        ),
        spreadsheetId,
        range,
        valueInputOption: 'RAW',
      ),
    );
  }

  /// Parses transaction rows on a background isolate when row count is large
  /// (250+ rows) so 2,000+ transaction spreadsheets never jank the UI isolate.
  Future<List<ExpenseTransaction>> parseTransactionsIsolated(
    List<List<Object?>> rows,
  ) async {
    if (rows.length < 250) {
      return parseTransactions(rows);
    }
    return Isolate.run(() => parseTransactions(rows));
  }
}

List<ExpenseTransaction> parseTransactions(List<List<Object?>> rows) {
  if (rows.length < 2) return const <ExpenseTransaction>[];
  final List<ExpenseTransaction> parsed = <ExpenseTransaction>[];
  for (int i = 1; i < rows.length; i++) {
    final List<Object?> row = rows[i];
    if (row.isEmpty) continue;
    // Skip soft-deleted rows.
    if (row.length >= 10 && row[9] != null && '${row[9]}'.trim().isNotEmpty) {
      continue;
    }

    final String rawId = row[0] == null ? '' : '${row[0]}'.trim();
    if (rawId.isNotEmpty) {
      parsed.add(ExpenseTransaction.fromSheetRow(row));
      continue;
    }

    // Legacy sheet row without an ID: preserve only valid financial rows and
    // give each row a deterministic synthetic ID so identical amounts/dates
    // on separate rows are never merged together.
    if (row.length >= 4) {
      final String rawType = '${row[1] ?? ''}'.trim().toLowerCase();
      final int? parsedAmount = row[3] is num
          ? (row[3] as num).round()
          : int.tryParse('${row[3] ?? ''}'.trim());
      if ((rawType == 'expense' || rawType == 'income') &&
          parsedAmount != null) {
        final List<Object?> normalizedRow = List<Object?>.of(row);
        normalizedRow[0] = 'legacy-row-${i + 1}';
        parsed.add(ExpenseTransaction.fromSheetRow(normalizedRow));
      }
    }
  }
  return deduplicateExpenseTransactions(parsed);
}

List<ExpenseCategory> parseCategories(List<List<Object?>> rows) {
  if (rows.length < 2) return const <ExpenseCategory>[];
  return rows
      .skip(1)
      .where((List<Object?> row) => row.isNotEmpty && row[0] != null)
      .map(ExpenseCategory.fromSheetRow)
      .toList(growable: false);
}

/// Typed Phase 4 API. The workbook is read in one batchGet to keep refreshes
/// quota friendly. Rows with malformed IDs, types, or amounts are skipped and
/// reported through [SheetReadResult.invalidRows].
class SheetReadResult {
  const SheetReadResult({
    required this.transactions,
    required this.settingsRows,
    required this.categoryRows,
    required this.invalidRows,
  });
  final List<model.TransactionModel> transactions;
  final List<List<Object?>> settingsRows, categoryRows;
  final int invalidRows;
}

class ValidationResult {
  const ValidationResult({
    required this.readable,
    required this.canEdit,
    required this.missingWorksheets,
    required this.headerMatches,
    required this.schemaVersion,
    this.headerRepairable = false,
    this.problems = const <String>[],
  });
  final bool readable, canEdit, headerMatches;
  final List<String> missingWorksheets, problems;
  final int? schemaVersion;
  final bool headerRepairable;
  bool get valid =>
      readable &&
      canEdit &&
      missingWorksheets.isEmpty &&
      headerMatches &&
      schemaVersion == 1;
  bool get canAutoRepair => missingWorksheets.isNotEmpty || headerRepairable;
}

extension Phase4GoogleSheetsService on GoogleSheetsService {
  /// Reads Transactions, Settings and Categories with a single values.batchGet.
  Future<SheetReadResult> readAll(
    String id, {
    required google_auth.AuthClient client,
  }) async {
    final result = await sheets.SheetsApi(client).spreadsheets.values
        .batchGet(
          id,
          ranges: <String>[
            'Transactions!A:V',
            'Settings!A:B',
            'Categories!A:E',
          ],
          valueRenderOption: 'UNFORMATTED_VALUE',
        )
        .timeout(const Duration(seconds: 20));
    final data = result.valueRanges ?? <sheets.ValueRange>[];
    final rows = data.isNotEmpty
        ? data[0].values ?? <List<Object?>>[]
        : <List<Object?>>[];
    final parsed = parsePhase4Transactions(rows);
    return SheetReadResult(
      transactions: parsed.transactions,
      settingsRows: data.length > 1
          ? data[1].values ?? <List<Object?>>[]
          : const <List<Object?>>[],
      categoryRows: data.length > 2
          ? data[2].values ?? <List<Object?>>[]
          : const <List<Object?>>[],
      invalidRows: parsed.invalidRows,
    );
  }

  /// Creates required tabs only when missing; existing data is never cleared.
  Future<void> createWorksheets(
    String id, {
    required google_auth.AuthClient client,
  }) async {
    final api = sheets.SheetsApi(client);
    final book = await api.spreadsheets
        .get(id, $fields: 'sheets(properties(sheetId,title))')
        .timeout(const Duration(seconds: 20));
    final titles = (book.sheets ?? <sheets.Sheet>[])
        .map((s) => s.properties?.title)
        .whereType<String>()
        .toSet();
    final missing = <String>[
      'Transactions',
      'Settings',
      'Categories',
    ].where((t) => !titles.contains(t)).toList();
    if (missing.isNotEmpty)
      await api.spreadsheets
          .batchUpdate(
            sheets.BatchUpdateSpreadsheetRequest(
              requests: [
                for (final title in missing)
                  sheets.Request(
                    addSheet: sheets.AddSheetRequest(
                      properties: sheets.SheetProperties(title: title),
                    ),
                  ),
              ],
            ),
            id,
          )
          .timeout(const Duration(seconds: 20));
  }

  Future<void> initializeHeaders(
    String id, {
    required google_auth.AuthClient client,
  }) async {
    await createWorksheets(id, client: client);
    final api = sheets.SheetsApi(client);
    final headersByTab = <String, List<String>>{
      'Transactions': phase4TransactionHeaders,
      'Settings': settingsHeaders,
      'Categories': categoryHeaders,
    };
    for (final entry in headersByTab.entries) {
      final existing = await readRows(
        client,
        id,
        entry.key,
        'A:${entry.key == 'Transactions'
            ? 'K'
            : entry.key == 'Settings'
            ? 'B'
            : 'E'}',
      );
      if (existing.isEmpty)
        await updateRow(
          client,
          id,
          '${entry.key}!A1:${entry.key == 'Transactions'
              ? 'K'
              : entry.key == 'Settings'
              ? 'B'
              : 'E'}1',
          entry.value,
        );
      else if (existing.length == 1 &&
          (existing.first.every(
                (Object? c) => c == null || '$c'.trim().isEmpty,
              ) ||
              List.generate(
                entry.value.length,
                (int i) =>
                    i >= existing.first.length ||
                    '${existing.first[i]}' != entry.value[i],
              ).any((bool mismatch) => mismatch)))
        await updateRow(
          client,
          id,
          '${entry.key}!A1:${entry.key == 'Transactions'
              ? 'K'
              : entry.key == 'Settings'
              ? 'B'
              : 'E'}1',
          entry.value,
        );
    }
    final meta = await api.spreadsheets.get(
      id,
      $fields: 'sheets(properties(sheetId,title))',
    );
    final transactionSheet = (meta.sheets ?? [])
        .where((s) => s.properties?.title == 'Transactions')
        .firstOrNull;
    if (transactionSheet?.properties?.sheetId case final int sheetId) {
      await api.spreadsheets.batchUpdate(
        sheets.BatchUpdateSpreadsheetRequest(
          requests: [
            sheets.Request(
              updateSheetProperties: sheets.UpdateSheetPropertiesRequest(
                properties: sheets.SheetProperties(
                  sheetId: sheetId,
                  gridProperties: sheets.GridProperties(frozenRowCount: 1),
                ),
                fields: 'gridProperties.frozenRowCount',
              ),
            ),
          ],
        ),
        id,
      );
    }
  }

  Future<void> appendTransaction(
    String id,
    model.TransactionModel item, {
    required google_auth.AuthClient client,
  }) async {
    final rows = await readRows(client, id, 'Transactions', 'A:V');
    if (rows
        .skip(1)
        .any(
          (r) =>
              r.isNotEmpty &&
              '${r[0]}'.trim() == item.transactionId.trim() &&
              (r.length <= 9 || '${r[9] ?? ''}'.trim().isEmpty),
        ))
      throw StateError('Duplicate transaction ID.');
    await appendWithIdempotencyCheck(
      append: () =>
          appendRow(client, id, 'Transactions!A:V', item.toSheetRow()),
      alreadyExists: () async {
        final check = await readRows(client, id, 'Transactions', 'A:V');
        return check
            .skip(1)
            .any(
              (row) =>
                  row.isNotEmpty &&
                  '${row[0]}'.trim() == item.transactionId.trim(),
            );
      },
    );
  }

  Future<model.TransactionModel> updateTransaction(
    String id,
    model.TransactionModel item, {
    required google_auth.AuthClient client,
  }) async {
    final String cleanId = item.transactionId.trim();
    if (cleanId.isEmpty) {
      throw const FormatException('Missing transaction ID.');
    }
    final List<List<Object?>> rows = await readRows(
      client,
      id,
      'Transactions',
      'A:V',
    );
    final List<int> found = <int>[];
    for (int i = 1; i < rows.length; i++) {
      final List<Object?> r = rows[i];
      if (r.isNotEmpty &&
          '${r[0]}'.trim() == cleanId &&
          (r.length <= 9 || '${r[9] ?? ''}'.trim().isEmpty)) {
        found.add(i);
      }
    }
    if (found.isEmpty) {
      throw StateError('Transaction no longer exists.');
    }

    final int targetIndex = found.first;
    final List<Object?> targetRow = rows[targetIndex];
    final model.TransactionModel current = model.TransactionModel.fromSheetRow(
      targetRow,
    );
    final String storedUpdatedCell = targetRow.length > 10
        ? '${targetRow[10] ?? ''}'
        : '';
    if (!isMatchingRowVersion(
      expectedUpdatedAt: item.updatedAt,
      actualVersion: current.updatedAt,
      storedUpdatedCell: storedUpdatedCell,
    )) {
      throw ConflictFailure(current);
    }

    final model.TransactionModel updated = item.copyWith(
      updatedAt: DateTime.now().toUtc().toIso8601String(),
    );
    final List<Object?> updatedRow = updated.toSheetRow();
    await updateRow(
      client,
      id,
      'Transactions!A${targetIndex + 1}:V${targetIndex + 1}',
      updatedRow,
    );

    // Best-effort cleanup if duplicate rows share the exact same transaction ID.
    if (found.length > 1) {
      try {
        final book = await retryGoogleRequest(
          () =>
              sheets.SheetsApi(client).spreadsheets
                  .get(id, $fields: 'sheets(properties(sheetId,title))'),
        );
        final int? sheetId = (book.sheets ?? const <sheets.Sheet>[])
            .where((s) => s.properties?.title == 'Transactions')
            .firstOrNull
            ?.properties
            ?.sheetId;
        if (sheetId != null) {
          final List<sheets.Request> dedupRequests = found
              .skip(1)
              .toList()
              .reversed
              .map(
                (int dupIdx) => sheets.Request(
                  deleteDimension: sheets.DeleteDimensionRequest(
                    range: sheets.DimensionRange(
                      sheetId: sheetId,
                      dimension: 'ROWS',
                      startIndex: dupIdx,
                      endIndex: dupIdx + 1,
                    ),
                  ),
                ),
              )
              .toList(growable: false);
          await retryGoogleRequest(
            () => sheets.SheetsApi(client).spreadsheets.batchUpdate(
              sheets.BatchUpdateSpreadsheetRequest(requests: dedupRequests),
              id,
            ),
          );
        }
      } catch (_) {}
    }

    return model.TransactionModel.fromSheetRow(updatedRow);
  }

  Future<void> deleteTransaction(
    String id,
    model.TransactionModel item, {
    required google_auth.AuthClient client,
  }) async {
    final String cleanId = item.transactionId.trim();
    if (cleanId.isEmpty) return;
    final rows = await readRows(client, id, 'Transactions', 'A:V');
    final List<int> matchingIndices = <int>[];
    for (int i = 1; i < rows.length; i++) {
      if (rows[i].isNotEmpty && '${rows[i][0]}'.trim() == cleanId) {
        matchingIndices.add(i);
      }
    }
    if (matchingIndices.isEmpty) {
      // Idempotent delete: already removed remotely.
      return;
    }
    if (matchingIndices.length == 1 && item.updatedAt.trim().isNotEmpty) {
      final current = model.TransactionModel.fromSheetRow(
        rows[matchingIndices.single],
      );
      if (current.updatedAt != item.updatedAt) throw ConflictFailure(current);
    }
    final book = await retryGoogleRequest(
      () =>
          sheets.SheetsApi(client).spreadsheets
              .get(id, $fields: 'sheets(properties(sheetId,title))'),
    );
    final sheet = (book.sheets ?? [])
        .where((s) => s.properties?.title == 'Transactions')
        .firstOrNull
        ?.properties
        ?.sheetId;
    if (sheet == null) throw StateError('Transactions worksheet is missing.');
    final List<sheets.Request> requests = matchingIndices.reversed
        .map(
          (int idx) => sheets.Request(
            deleteDimension: sheets.DeleteDimensionRequest(
              range: sheets.DimensionRange(
                sheetId: sheet,
                dimension: 'ROWS',
                startIndex: idx,
                endIndex: idx + 1,
              ),
            ),
          ),
        )
        .toList(growable: false);
    // Sheets has no atomic compare-and-set. Another editor can change the row
    // after the version check and before this deleteDimension request.
    await retryGoogleRequest(
      () => sheets.SheetsApi(client).spreadsheets.batchUpdate(
        sheets.BatchUpdateSpreadsheetRequest(requests: requests),
        id,
      ),
    );
  }

  Future<List<List<Object?>>> readTransactions(
    String id, {
    required google_auth.AuthClient client,
  }) => readRows(client, id, 'Transactions', 'A:V');
  Future<List<List<Object?>>> readSettings(
    String id, {
    required google_auth.AuthClient client,
  }) => readRows(client, id, 'Settings', 'A:B');
  Future<List<List<Object?>>> readCategories(
    String id, {
    required google_auth.AuthClient client,
  }) => readRows(client, id, 'Categories', 'A:E');

  Future<void> updateSettings(
    String id,
    Map<String, Object?> values, {
    required google_auth.AuthClient client,
  }) async {
    final List<List<Object?>> rows = await readSettings(id, client: client);
    final List<sheets.ValueRange> batchUpdates = <sheets.ValueRange>[];
    final List<List<Object?>> toAppend = <List<Object?>>[];
    if (rows.isEmpty || rows.first.isEmpty) {
      batchUpdates.add(
        sheets.ValueRange(
          range: 'Settings!A1:B1',
          values: <List<Object?>>[
            <Object?>[...settingsHeaders],
          ],
        ),
      );
    }
    for (final entry in values.entries) {
      final int index = rows.indexWhere(
        (r) => r.isNotEmpty && '${r[0]}'.trim() == entry.key,
      );
      if (index < 1) {
        toAppend.add(<Object?>[entry.key, entry.value]);
      } else {
        batchUpdates.add(
          sheets.ValueRange(
            range: 'Settings!A${index + 1}:B${index + 1}',
            values: <List<Object?>>[
              <Object?>[entry.key, entry.value],
            ],
          ),
        );
      }
    }
    if (batchUpdates.isNotEmpty) {
      await retryGoogleRequest(
        () => sheets.SheetsApi(client).spreadsheets.values.batchUpdate(
          sheets.BatchUpdateValuesRequest(
            valueInputOption: 'RAW',
            data: batchUpdates,
          ),
          id,
        ),
      );
    }
    if (toAppend.isNotEmpty) {
      final int startRow = rows.isEmpty ? 2 : rows.length + 1;
      await retryGoogleRequest(
        () => sheets.SheetsApi(client).spreadsheets.values.batchUpdate(
          sheets.BatchUpdateValuesRequest(
            valueInputOption: 'RAW',
            data: <sheets.ValueRange>[
              sheets.ValueRange(
                range: 'Settings!A$startRow:B${startRow + toAppend.length - 1}',
                values: toAppend,
              ),
            ],
          ),
          id,
        ),
      );
    }
  }

  Future<void> updateCategories(
    String id,
    List<CategoryModel> categories, {
    required google_auth.AuthClient client,
  }) async {
    final existing = await readCategories(id, client: client);
    if (categories.isEmpty) return;
    await updateCategoriesBatch(
      id,
      categories,
      existing: existing,
      client: client,
    );
  }

  Future<void> updateCategoriesBatch(
    String id,
    List<CategoryModel> categories, {
    List<List<Object?>>? existing,
    required google_auth.AuthClient client,
  }) async {
    final rows = existing ?? await readCategories(id, client: client);
    final ids = <String>{};
    final List<sheets.ValueRange> batchUpdates = <sheets.ValueRange>[];
    final List<CategoryModel> appends = <CategoryModel>[];
    for (final category in categories) {
      if (!ids.add(category.id)) {
        throw StateError('Duplicate category ID: ${category.id}');
      }
      final index = rows.indexWhere(
        (r) => r.isNotEmpty && '${r[0]}' == category.id,
      );
      if (index < 1) {
        appends.add(category);
      } else {
        batchUpdates.add(
          sheets.ValueRange(
            range: 'Categories!A${index + 1}:E${index + 1}',
            values: <List<Object?>>[category.toSheetRow()],
          ),
        );
      }
    }
    if (batchUpdates.isNotEmpty) {
      await sheets.SheetsApi(client).spreadsheets.values
          .batchUpdate(
            sheets.BatchUpdateValuesRequest(
              valueInputOption: 'RAW',
              data: batchUpdates,
            ),
            id,
          )
          .timeout(const Duration(seconds: 20));
    }
    for (final CategoryModel cat in appends) {
      await appendRow(client, id, 'Categories!A:E', cat.toSheetRow());
    }
  }

  Future<void> deleteCategoryRow(
    String id,
    String categoryId, {
    required google_auth.AuthClient client,
  }) async {
    final List<List<Object?>> rows = await readCategories(id, client: client);
    final int index = rows.indexWhere(
      (List<Object?> r) => r.isNotEmpty && '${r[0]}'.trim() == categoryId,
    );
    if (index < 1) {
      throw StateError('Category no longer exists in Google Sheets.');
    }
    final api = sheets.SheetsApi(client);
    final book = await api.spreadsheets
        .get(id, $fields: 'sheets(properties(sheetId,title))')
        .timeout(const Duration(seconds: 20));
    final int? sheetId = (book.sheets ?? <sheets.Sheet>[])
        .where((s) => s.properties?.title == 'Categories')
        .firstOrNull
        ?.properties
        ?.sheetId;
    if (sheetId == null) {
      throw StateError('Categories worksheet is missing.');
    }
    await api.spreadsheets
        .batchUpdate(
          sheets.BatchUpdateSpreadsheetRequest(
            requests: <sheets.Request>[
              sheets.Request(
                deleteDimension: sheets.DeleteDimensionRequest(
                  range: sheets.DimensionRange(
                    sheetId: sheetId,
                    dimension: 'ROWS',
                    startIndex: index,
                    endIndex: index + 1,
                  ),
                ),
              ),
            ],
          ),
          id,
        )
        .timeout(const Duration(seconds: 20));
  }

  /// Reassigns all non-deleted transactions matching [fromCategoryId] to
  /// [targetCategoryId] / [targetCategoryName] in a single `values.batchUpdate`,
  /// validating `updatedAt` conflicts beforehand.
  Future<int> reassignTransactionsCategory(
    String id, {
    required String fromCategoryId,
    required String targetCategoryId,
    required String targetCategoryName,
    Map<String, String> expectedUpdatedAtByTxId = const <String, String>{},
    required google_auth.AuthClient client,
    void Function(int processed, int total)? onProgress,
  }) async {
    final List<List<Object?>> rows = await readTransactions(id, client: client);
    final List<({int rowIndex, model.TransactionModel updated})> changes =
        <({int rowIndex, model.TransactionModel updated})>[];
    final String stamp = DateTime.now().toUtc().toIso8601String();

    for (int i = 1; i < rows.length; i++) {
      final List<Object?> row = rows[i];
      if (row.isEmpty) continue;
      final model.TransactionModel parsed;
      try {
        parsed = model.TransactionModel.fromSheetRow(row);
      } on FormatException {
        continue;
      }
      if (parsed.categoryId != fromCategoryId) continue;
      final String? expectedUpdatedAt =
          expectedUpdatedAtByTxId[parsed.transactionId];
      if (expectedUpdatedAt != null &&
          expectedUpdatedAt.isNotEmpty &&
          parsed.updatedAt != expectedUpdatedAt) {
        throw ConflictFailure(parsed);
      }
      changes.add((
        rowIndex: i,
        updated: parsed.copyWith(
          categoryId: targetCategoryId,
          categoryName: targetCategoryName,
          updatedAt: stamp,
        ),
      ));
    }

    if (changes.isEmpty) return 0;
    onProgress?.call(0, changes.length);

    final List<sheets.ValueRange> batchData = <sheets.ValueRange>[
      for (final item in changes)
        sheets.ValueRange(
          range: 'Transactions!A${item.rowIndex + 1}:V${item.rowIndex + 1}',
          values: <List<Object?>>[item.updated.toSheetRow()],
        ),
    ];

    await sheets.SheetsApi(client).spreadsheets.values
        .batchUpdate(
          sheets.BatchUpdateValuesRequest(
            valueInputOption: 'RAW',
            data: batchData,
          ),
          id,
        )
        .timeout(const Duration(seconds: 20));

    onProgress?.call(changes.length, changes.length);
    return changes.length;
  }

  Future<ValidationResult> validateSpreadsheetV4(
    String id, {
    required google_auth.AuthClient client,
  }) async {
    final api = sheets.SheetsApi(client);
    final book = await api.spreadsheets
        .get(id, $fields: 'sheets(properties(title))')
        .timeout(const Duration(seconds: 20));
    final titles = (book.sheets ?? [])
        .map((s) => s.properties?.title)
        .whereType<String>()
        .toSet();
    final missing = <String>[
      'Transactions',
      'Settings',
      'Categories',
    ].where((t) => !titles.contains(t)).toList();
    final rows = titles.contains('Transactions')
        ? await readTransactions(id, client: client)
        : <List<Object?>>[];
    final headerOk =
        rows.isNotEmpty &&
        rows.first.length >= phase4TransactionHeaders.length &&
        List.generate(
          phase4TransactionHeaders.length,
          (i) => '${rows.first[i]}' == phase4TransactionHeaders[i],
        ).every((v) => v);
    final headerRepairable = rows.isEmpty || rows.length == 1;
    final settings = titles.contains('Settings')
        ? await readSettings(id, client: client)
        : <List<Object?>>[];
    final schema = UserSettingsModel.fromRows(settings).schemaVersion;
    final drive.File metadata =
        await drive.DriveApi(client).files
                .get(id, $fields: 'capabilities(canEdit)')
                .timeout(const Duration(seconds: 20))
            as drive.File;
    return ValidationResult(
      readable: true,
      canEdit: metadata.capabilities?.canEdit ?? false,
      missingWorksheets: missing,
      headerMatches: headerOk,
      schemaVersion: schema,
      headerRepairable: headerRepairable,
      problems: [
        if (missing.isNotEmpty) 'Missing worksheets: ${missing.join(', ')}',
        if (!headerOk) 'Transactions header does not match supported schema',
        if (schema != 1) 'Unsupported schema version: $schema',
      ],
    );
  }

  /// Revalidates access with the fresh authorized client supplied by the
  /// repository, then confirms the workbook remains readable and editable.
  Future<ValidationResult> reconnect(
    String spreadsheetId, {
    required google_auth.AuthClient client,
  }) => validateSpreadsheetV4(spreadsheetId, client: client);
}

class ParsedTransactions {
  const ParsedTransactions(this.transactions, this.invalidRows);
  final List<model.TransactionModel> transactions;
  final int invalidRows;
}

ParsedTransactions parsePhase4Transactions(List<List<Object?>> rows) {
  final valid = <model.TransactionModel>[];
  final ids = <String>{};
  var invalid = 0;
  for (final row in rows.skip(1)) {
    if (row.every((Object? cell) => cell == null || '$cell'.trim().isEmpty))
      continue;
    if (row.length > 9 && '${row[9] ?? ''}'.trim().isNotEmpty) {
      continue;
    }
    try {
      final item = model.TransactionModel.fromSheetRow(row);
      if (!ids.add(item.transactionId)) {
        invalid++;
        continue;
      }
      valid.add(item);
    } on FormatException {
      invalid++;
    }
  }
  return ParsedTransactions(List.unmodifiable(valid), invalid);
}

/// Checks for a committed row before retrying an append with an unknown result.
/// The callbacks make this safe to exercise with a fake store in unit tests.
Future<void> appendWithIdempotencyCheck({
  required Future<void> Function() append,
  required Future<bool> Function() alreadyExists,
  int maxAttempts = 2,
  Future<void> Function(Duration)? wait,
}) async {
  for (var attempt = 0; ; attempt++) {
    try {
      await append();
      return;
    } catch (error) {
      if (!mapGoogleFailure(error).retryable || attempt + 1 >= maxAttempts) {
        rethrow;
      }
      if (await alreadyExists()) return;
      await (wait ?? Future<void>.delayed)(
        Duration(milliseconds: 250 * (1 << attempt)),
      );
    }
  }
}

class WorkbookInspectionResult {
  const WorkbookInspectionResult({
    required this.spreadsheetId,
    this.missingWorksheets = const <String>[],
    this.missingHeaders = const <String>[],
    this.headerConflicts = const <String>[],
    this.existingOtherTabs = const <String>[],
    this.setupCompleted = false,
  });

  final String spreadsheetId;
  final List<String> missingWorksheets;
  final List<String> missingHeaders;
  final List<String> headerConflicts;
  final List<String> existingOtherTabs;
  final bool setupCompleted;

  bool get isValid =>
      missingWorksheets.isEmpty &&
      missingHeaders.isEmpty &&
      headerConflicts.isEmpty;

  bool get canRepair =>
      headerConflicts.isEmpty &&
      (missingWorksheets.isNotEmpty || missingHeaders.isNotEmpty);
}

extension SharingGoogleSheetsService on GoogleSheetsService {
  /// Lazily creates `People`, `Allocations`, and `Settlements` worksheets with
  /// headers if they are absent in an existing user workbook.
  Future<void> ensureSharingTabs(
    google_auth.AuthClient client,
    String spreadsheetId,
  ) async {
    final sheets.SheetsApi api = sheets.SheetsApi(client);
    final sheets.Spreadsheet book = await retryGoogleRequest(
      () => api.spreadsheets
          .get(spreadsheetId, $fields: 'sheets(properties(sheetId,title))')
          .timeout(const Duration(seconds: 20)),
    );
    final Set<String> existing = (book.sheets ?? <sheets.Sheet>[])
        .map((sheets.Sheet s) => s.properties?.title ?? '')
        .where((String t) => t.isNotEmpty)
        .toSet();

    const Map<String, List<String>> tabHeaders = <String, List<String>>{
      'People': peopleHeaders,
      'Allocations': allocationHeaders,
      'Settlements': settlementHeaders,
      'Repayments': repaymentHeaders,
      'Repayment_Payments': repaymentPaymentHeaders,
    };

    final List<String> missing = <String>[
      for (final String tab in tabHeaders.keys)
        if (!existing.contains(tab)) tab,
    ];
    if (missing.isEmpty) return;

    await retryGoogleRequest(
      () => api.spreadsheets
          .batchUpdate(
            sheets.BatchUpdateSpreadsheetRequest(
              requests: <sheets.Request>[
                for (final String tab in missing)
                  sheets.Request(
                    addSheet: sheets.AddSheetRequest(
                      properties: sheets.SheetProperties(
                        title: tab,
                        gridProperties: sheets.GridProperties(
                          frozenRowCount: 1,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            spreadsheetId,
          )
          .timeout(const Duration(seconds: 20)),
    );

    final List<sheets.ValueRange> updates = <sheets.ValueRange>[
      for (final String tab in missing)
        sheets.ValueRange(
          range: '$tab!A1:${_endCol(tabHeaders[tab]!.length)}1',
          values: <List<Object?>>[
            <Object?>[...tabHeaders[tab]!],
          ],
        ),
    ];
    await retryGoogleRequest(
      () => api.spreadsheets.values
          .batchUpdate(
            sheets.BatchUpdateValuesRequest(
              valueInputOption: 'RAW',
              data: updates,
            ),
            spreadsheetId,
          )
          .timeout(const Duration(seconds: 20)),
    );
  }

  static String _endCol(int length) =>
      String.fromCharCode('A'.codeUnitAt(0) + length - 1);

  Future<List<PersonModel>> readPeople(
    google_auth.AuthClient client,
    String spreadsheetId,
  ) async {
    try {
      final List<List<Object?>> rows = await readRows(
        client,
        spreadsheetId,
        'People',
        'A:F',
      );
      final List<PersonModel> list = <PersonModel>[];
      for (final List<Object?> r in rows.skip(1)) {
        if (r.isEmpty || '${r[0] ?? ''}'.trim().isEmpty) continue;
        try {
          list.add(PersonModel.fromSheetRow(r));
        } on FormatException {
          continue;
        }
      }
      return list;
    } catch (_) {
      return const <PersonModel>[];
    }
  }

  Future<void> appendPerson(
    google_auth.AuthClient client,
    String spreadsheetId,
    PersonModel person,
  ) async {
    await ensureSharingTabs(client, spreadsheetId);
    await appendRow(client, spreadsheetId, 'People!A:F', person.toSheetRow());
  }

  Future<void> updatePerson(
    google_auth.AuthClient client,
    String spreadsheetId,
    PersonModel person,
  ) async {
    await ensureSharingTabs(client, spreadsheetId);
    final List<List<Object?>> rows = await readRows(
      client,
      spreadsheetId,
      'People',
      'A:F',
    );
    final int index = rows.indexWhere(
      (List<Object?> r) => r.isNotEmpty && '${r[0]}'.trim() == person.id,
    );
    if (index < 1) {
      await appendRow(client, spreadsheetId, 'People!A:F', person.toSheetRow());
      return;
    }
    await updateRow(
      client,
      spreadsheetId,
      'People!A${index + 1}:F${index + 1}',
      person.toSheetRow(),
    );
  }

  Future<void> deletePerson(
    google_auth.AuthClient client,
    String spreadsheetId,
    String personId,
  ) async {
    final List<List<Object?>> rows = await readRows(
      client,
      spreadsheetId,
      'People',
      'A:F',
    );
    final int index = rows.indexWhere(
      (List<Object?> r) => r.isNotEmpty && '${r[0]}'.trim() == personId,
    );
    if (index < 1) return;
    await _deleteRowByIndex(client, spreadsheetId, 'People', index);
  }

  Future<List<ExpenseAllocationModel>> readAllocations(
    google_auth.AuthClient client,
    String spreadsheetId,
  ) async {
    try {
      final List<List<Object?>> rows = await readRows(
        client,
        spreadsheetId,
        'Allocations',
        'A:H',
      );
      final List<ExpenseAllocationModel> list = <ExpenseAllocationModel>[];
      for (final List<Object?> r in rows.skip(1)) {
        if (r.isEmpty || '${r[0] ?? ''}'.trim().isEmpty) continue;
        try {
          list.add(ExpenseAllocationModel.fromSheetRow(r));
        } on FormatException {
          continue;
        }
      }
      return list;
    } catch (_) {
      return const <ExpenseAllocationModel>[];
    }
  }

  Future<void> replaceTransactionAllocations(
    google_auth.AuthClient client,
    String spreadsheetId,
    String transactionId,
    List<ExpenseAllocationModel> allocations,
  ) async {
    await ensureSharingTabs(client, spreadsheetId);
    final List<List<Object?>> existingRows = await readRows(
      client,
      spreadsheetId,
      'Allocations',
      'A:H',
    );
    final List<ExpenseAllocationModel> retained = <ExpenseAllocationModel>[];
    for (final List<Object?> r in existingRows.skip(1)) {
      if (r.isEmpty || '${r[0] ?? ''}'.trim().isEmpty) continue;
      try {
        final ExpenseAllocationModel item = ExpenseAllocationModel.fromSheetRow(
          r,
        );
        if (item.transactionId != transactionId) {
          retained.add(item);
        }
      } on FormatException {
        continue;
      }
    }
    final List<ExpenseAllocationModel> all = <ExpenseAllocationModel>[
      ...retained,
      ...allocations,
    ];
    final sheets.SheetsApi api = sheets.SheetsApi(client);
    await retryGoogleRequest(
      () => api.spreadsheets.values
          .clear(sheets.ClearValuesRequest(), spreadsheetId, 'Allocations!A2:H')
          .timeout(const Duration(seconds: 20)),
    );
    if (all.isEmpty) return;
    await retryGoogleRequest(
      () => api.spreadsheets.values
          .update(
            sheets.ValueRange(
              values: <List<Object?>>[
                for (final ExpenseAllocationModel a in all) a.toSheetRow(),
              ],
            ),
            spreadsheetId,
            'Allocations!A2:H${all.length + 1}',
            valueInputOption: 'RAW',
          )
          .timeout(const Duration(seconds: 20)),
    );
  }

  Future<List<SettlementModel>> readSettlements(
    google_auth.AuthClient client,
    String spreadsheetId,
  ) async {
    try {
      final List<List<Object?>> rows = await readRows(
        client,
        spreadsheetId,
        'Settlements',
        'A:H',
      );
      final List<SettlementModel> list = <SettlementModel>[];
      for (final List<Object?> r in rows.skip(1)) {
        if (r.isEmpty || '${r[0] ?? ''}'.trim().isEmpty) continue;
        try {
          list.add(SettlementModel.fromSheetRow(r));
        } on FormatException {
          continue;
        }
      }
      return list;
    } catch (_) {
      return const <SettlementModel>[];
    }
  }

  Future<void> appendSettlement(
    google_auth.AuthClient client,
    String spreadsheetId,
    SettlementModel settlement,
  ) async {
    await ensureSharingTabs(client, spreadsheetId);
    await appendRow(
      client,
      spreadsheetId,
      'Settlements!A:H',
      settlement.toSheetRow(),
    );
  }

  Future<void> updateSettlement(
    google_auth.AuthClient client,
    String spreadsheetId,
    SettlementModel settlement,
  ) async {
    await ensureSharingTabs(client, spreadsheetId);
    final List<List<Object?>> rows = await readRows(
      client,
      spreadsheetId,
      'Settlements',
      'A:H',
    );
    final int index = rows.indexWhere(
      (List<Object?> r) =>
          r.isNotEmpty && '${r[0]}'.trim() == settlement.settlementId,
    );
    if (index < 1) {
      throw StateError('Settlement record no longer exists.');
    }
    await updateRow(
      client,
      spreadsheetId,
      'Settlements!A${index + 1}:H${index + 1}',
      settlement.toSheetRow(),
    );
  }

  Future<void> deleteSettlement(
    google_auth.AuthClient client,
    String spreadsheetId,
    String settlementId,
  ) async {
    final List<List<Object?>> rows = await readRows(
      client,
      spreadsheetId,
      'Settlements',
      'A:H',
    );
    final int index = rows.indexWhere(
      (List<Object?> r) => r.isNotEmpty && '${r[0]}'.trim() == settlementId,
    );
    if (index < 1) return;
    await _deleteRowByIndex(client, spreadsheetId, 'Settlements', index);
  }

  Future<List<RepaymentModel>> readRepayments(
    google_auth.AuthClient client,
    String spreadsheetId,
  ) async {
    try {
      final List<List<Object?>> rows = await readRows(
        client,
        spreadsheetId,
        'Repayments',
        'A:I',
      );
      final List<RepaymentModel> list = <RepaymentModel>[];
      for (final List<Object?> r in rows.skip(1)) {
        if (r.isEmpty || '${r[0] ?? ''}'.trim().isEmpty) continue;
        try {
          list.add(RepaymentModel.fromSheetRow(r));
        } on FormatException {
          continue;
        }
      }
      return list;
    } catch (_) {
      return const <RepaymentModel>[];
    }
  }

  Future<void> upsertRepayment(
    google_auth.AuthClient client,
    String spreadsheetId,
    RepaymentModel repayment,
  ) async {
    await ensureSharingTabs(client, spreadsheetId);
    final List<List<Object?>> rows = await readRows(
      client,
      spreadsheetId,
      'Repayments',
      'A:I',
    );
    final int index = rows.indexWhere(
      (List<Object?> r) =>
          r.isNotEmpty && '${r[0]}'.trim() == repayment.repaymentId,
    );
    if (index < 1) {
      await appendRow(
        client,
        spreadsheetId,
        'Repayments!A:I',
        repayment.toSheetRow(),
      );
    } else {
      await updateRow(
        client,
        spreadsheetId,
        'Repayments!A${index + 1}:I${index + 1}',
        repayment.toSheetRow(),
      );
    }
  }

  Future<void> deleteRepayment(
    google_auth.AuthClient client,
    String spreadsheetId,
    String repaymentId,
  ) async {
    final List<List<Object?>> rows = await readRows(
      client,
      spreadsheetId,
      'Repayments',
      'A:I',
    );
    final int index = rows.indexWhere(
      (List<Object?> r) => r.isNotEmpty && '${r[0]}'.trim() == repaymentId,
    );
    if (index < 1) return;
    await _deleteRowByIndex(client, spreadsheetId, 'Repayments', index);
  }

  Future<List<RepaymentPaymentModel>> readRepaymentPayments(
    google_auth.AuthClient client,
    String spreadsheetId,
  ) async {
    try {
      final List<List<Object?>> rows = await readRows(
        client,
        spreadsheetId,
        'Repayment_Payments',
        'A:H',
      );
      final List<RepaymentPaymentModel> list = <RepaymentPaymentModel>[];
      for (final List<Object?> r in rows.skip(1)) {
        if (r.isEmpty || '${r[0] ?? ''}'.trim().isEmpty) continue;
        try {
          list.add(RepaymentPaymentModel.fromSheetRow(r));
        } on FormatException {
          continue;
        }
      }
      return list;
    } catch (_) {
      return const <RepaymentPaymentModel>[];
    }
  }

  Future<void> appendRepaymentPayment(
    google_auth.AuthClient client,
    String spreadsheetId,
    RepaymentPaymentModel payment,
  ) async {
    await ensureSharingTabs(client, spreadsheetId);
    await appendRow(
      client,
      spreadsheetId,
      'Repayment_Payments!A:H',
      payment.toSheetRow(),
    );
  }

  Future<void> updateRepaymentPayment(
    google_auth.AuthClient client,
    String spreadsheetId,
    RepaymentPaymentModel payment,
  ) async {
    await ensureSharingTabs(client, spreadsheetId);
    final List<List<Object?>> rows = await readRows(
      client,
      spreadsheetId,
      'Repayment_Payments',
      'A:H',
    );
    final int index = rows.indexWhere(
      (List<Object?> r) =>
          r.isNotEmpty && '${r[0]}'.trim() == payment.repaymentPaymentId,
    );
    if (index < 1) {
      throw StateError('Repayment payment record no longer exists.');
    }
    await updateRow(
      client,
      spreadsheetId,
      'Repayment_Payments!A${index + 1}:H${index + 1}',
      payment.toSheetRow(),
    );
  }

  Future<void> deleteRepaymentPayment(
    google_auth.AuthClient client,
    String spreadsheetId,
    String repaymentPaymentId,
  ) async {
    final List<List<Object?>> rows = await readRows(
      client,
      spreadsheetId,
      'Repayment_Payments',
      'A:H',
    );
    final int index = rows.indexWhere(
      (List<Object?> r) =>
          r.isNotEmpty && '${r[0]}'.trim() == repaymentPaymentId,
    );
    if (index < 1) return;
    await _deleteRowByIndex(client, spreadsheetId, 'Repayment_Payments', index);
  }

  Future<void> _deleteRowByIndex(
    google_auth.AuthClient client,
    String spreadsheetId,
    String tabName,
    int rowIndex,
  ) async {
    final sheets.SheetsApi api = sheets.SheetsApi(client);
    final sheets.Spreadsheet book = await retryGoogleRequest(
      () => api.spreadsheets
          .get(spreadsheetId, $fields: 'sheets(properties(sheetId,title))')
          .timeout(const Duration(seconds: 20)),
    );
    final int? sheetId = (book.sheets ?? <sheets.Sheet>[])
        .where((sheets.Sheet s) => s.properties?.title == tabName)
        .firstOrNull
        ?.properties
        ?.sheetId;
    if (sheetId == null) return;
    await retryGoogleRequest(
      () => api.spreadsheets
          .batchUpdate(
            sheets.BatchUpdateSpreadsheetRequest(
              requests: <sheets.Request>[
                sheets.Request(
                  deleteDimension: sheets.DeleteDimensionRequest(
                    range: sheets.DimensionRange(
                      sheetId: sheetId,
                      dimension: 'ROWS',
                      startIndex: rowIndex,
                      endIndex: rowIndex + 1,
                    ),
                  ),
                ),
              ],
            ),
            spreadsheetId,
          )
          .timeout(const Duration(seconds: 20)),
    );
  }
}
