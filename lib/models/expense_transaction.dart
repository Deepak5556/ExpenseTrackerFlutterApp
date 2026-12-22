import 'dart:convert';

import 'package:intl/intl.dart';

import 'expense_allocation_model.dart';

enum TransactionType { expense, income }

class ExpenseTransaction {
  const ExpenseTransaction({
    required this.id,
    required this.type,
    required this.title,
    required this.amountMinor,
    required this.categoryId,
    required this.categoryName,
    required this.occurredAt,
    this.paymentMethod = '',
    this.notes = '',
    this.updatedAt = '',
    this.paidBy = 'Me',
    this.paidFor = 'Me',
    this.paidById = '',
    this.paidForIds = const <String>[],
    this.splitMethod = SplitMethod.equally,
    this.allocationRef = '',
    this.incomeFrom = '',
  });

  final String id;
  final TransactionType type;
  final String title;
  final int amountMinor;
  final String categoryId;
  final String categoryName;
  final DateTime occurredAt;
  final String paymentMethod;
  final String notes;
  final String updatedAt;
  final String paidBy;
  final String paidFor;
  final String paidById;
  final List<String> paidForIds;
  final SplitMethod splitMethod;
  final String allocationRef;
  final String incomeFrom;

  List<Object?> toSheetRow() => <Object?>[
    id,
    type.name,
    sanitizeSheetText(title),
    amountMinor,
    sanitizeSheetText(categoryId),
    sanitizeSheetText(categoryName),
    occurredAt.toIso8601String(),
    sanitizeSheetText(paymentMethod),
    sanitizeSheetText(notes),
  ];

  List<Object?> toFullSheetRow({
    String deletedAt = '',
    String? overrideUpdatedAt,
  }) => <Object?>[
    ...toSheetRow(),
    deletedAt,
    overrideUpdatedAt ?? updatedAt,
    sanitizeSheetText(paidBy.trim().isEmpty ? 'Me' : paidBy),
    sanitizeSheetText(paidFor.trim().isEmpty ? 'Me' : paidFor),
    sanitizeSheetText(paidById),
    paidForIds.isEmpty ? '' : jsonEncode(paidForIds),
    splitMethod.name,
    sanitizeSheetText(allocationRef),
    sanitizeSheetText(incomeFrom),
  ];

  factory ExpenseTransaction.fromSheetRow(List<Object?> row) {
    String text(int index) => index < row.length ? '${row[index] ?? ''}' : '';
    final String rawPaidBy = restoreSheetText(text(11)).trim();
    final String rawPaidFor = restoreSheetText(text(12)).trim();
    final String rawPaidById = restoreSheetText(text(13)).trim();
    final List<String> parsedForIds = _decodeIdList(restoreSheetText(text(14)));
    final SplitMethod method = SplitMethodX.fromStorage(text(15));
    final String rawAllocRef = restoreSheetText(text(16)).trim();
    final String rawIncomeFrom = restoreSheetText(text(17)).trim();
    return ExpenseTransaction(
      id: text(0).trim(),
      type: text(1) == 'income'
          ? TransactionType.income
          : TransactionType.expense,
      title: restoreSheetText(text(2)),
      amountMinor: int.tryParse(text(3)) ?? 0,
      categoryId: restoreSheetText(text(4)),
      categoryName: restoreSheetText(text(5)),
      occurredAt:
          DateTime.tryParse(text(6)) ?? DateTime.fromMillisecondsSinceEpoch(0),
      paymentMethod: restoreSheetText(text(7)),
      notes: restoreSheetText(text(8)),
      updatedAt: sheetRowVersion(row),
      paidBy: rawPaidBy.isEmpty ? 'Me' : rawPaidBy,
      paidFor: rawPaidFor.isEmpty ? 'Me' : rawPaidFor,
      paidById: rawPaidById,
      paidForIds: parsedForIds,
      splitMethod: method,
      allocationRef: rawAllocRef,
      incomeFrom: rawIncomeFrom,
    );
  }

  ExpenseTransaction copyWith({
    TransactionType? type,
    String? title,
    int? amountMinor,
    String? categoryId,
    String? categoryName,
    DateTime? occurredAt,
    String? paymentMethod,
    String? notes,
    String? updatedAt,
    String? paidBy,
    String? paidFor,
    String? paidById,
    List<String>? paidForIds,
    SplitMethod? splitMethod,
    String? allocationRef,
    String? incomeFrom,
  }) => ExpenseTransaction(
    id: id,
    type: type ?? this.type,
    title: title ?? this.title,
    amountMinor: amountMinor ?? this.amountMinor,
    categoryId: categoryId ?? this.categoryId,
    categoryName: categoryName ?? this.categoryName,
    occurredAt: occurredAt ?? this.occurredAt,
    paymentMethod: paymentMethod ?? this.paymentMethod,
    notes: notes ?? this.notes,
    updatedAt: updatedAt ?? this.updatedAt,
    paidBy: paidBy ?? this.paidBy,
    paidFor: paidFor ?? this.paidFor,
    paidById: paidById ?? this.paidById,
    paidForIds: paidForIds ?? this.paidForIds,
    splitMethod: splitMethod ?? this.splitMethod,
    allocationRef: allocationRef ?? this.allocationRef,
    incomeFrom: incomeFrom ?? this.incomeFrom,
  );

  String get monthKey => DateFormat('yyyy-MM').format(occurredAt);
}

/// RAW prevents Sheets from evaluating formulas; this prefix also protects
/// spreadsheet exports (CSV/Excel). Only our added prefix is removed on read.
String sanitizeSheetText(String value) {
  final clean = value.trim();
  final limited = clean.substring(0, clean.length.clamp(0, 500).toInt());
  return RegExp(r'^[=+\-@]').hasMatch(limited) ? "'$limited" : limited;
}

String restoreSheetText(String value) =>
    value.startsWith("'") &&
        value.length > 1 &&
        RegExp(r'^[=+\-@]').hasMatch(value.substring(1))
    ? value.substring(1)
    : value;

/// A stable row fingerprint catches manual edits in Sheets even when its
/// updatedAt cell is unchanged.
String sheetRowVersion(List<Object?> row) {
  final stored = row.length > 10 ? '${row[10] ?? ''}' : '';
  var hash = 0x811c9dc5;
  final bytes = <Object?>[
    ...row.take(10),
    if (row.length > 11) ...row.skip(11).take(6),
  ].map((cell) => '${cell ?? ''}').join('\u0000').codeUnits;
  for (final byte in bytes) {
    hash = ((hash ^ byte) * 0x01000193) & 0xffffffff;
  }
  return '$stored#${hash.toRadixString(16).padLeft(8, '0')}';
}

List<String> _decodeIdList(String raw) {
  final String trimmed = raw.trim();
  if (trimmed.isEmpty) return const <String>[];
  if (trimmed.startsWith('[')) {
    try {
      final Object? decoded = jsonDecode(trimmed);
      if (decoded is List<dynamic>) {
        return decoded
            .map((dynamic e) => '$e'.trim())
            .where((String s) => s.isNotEmpty)
            .toList(growable: false);
      }
    } catch (_) {}
  }
  return trimmed
      .split(',')
      .map((String s) => s.trim())
      .where((String s) => s.isNotEmpty)
      .toList(growable: false);
}
