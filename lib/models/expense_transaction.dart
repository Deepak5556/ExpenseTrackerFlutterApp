import 'dart:convert';

import 'package:intl/intl.dart';

import 'expense_allocation_model.dart';

enum TransactionType { expense, income }

enum IncomeRelationshipType {
  ordinary,
  repayable,
  settlementRepayment;

  String get label => switch (this) {
    IncomeRelationshipType.ordinary => 'Ordinary Income',
    IncomeRelationshipType.repayable => 'Repayable (You Owe in Settlements)',
    IncomeRelationshipType.settlementRepayment => 'Debt Repayment / Settlement',
  };

  static IncomeRelationshipType fromStorage(String? raw) {
    switch ((raw ?? '').trim().toLowerCase()) {
      case 'repayable':
      case 'repayable_loan':
      case 'loan':
        return IncomeRelationshipType.repayable;
      case 'settlementrepayment':
      case 'settlement_repayment':
      case 'repayment':
      case 'settlement':
        return IncomeRelationshipType.settlementRepayment;
      default:
        return IncomeRelationshipType.ordinary;
    }
  }
}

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
    this.incomeById = '',
    this.receivedById = '',
    this.incomeRelationshipType = IncomeRelationshipType.ordinary,
    this.relatedSettlementId = '',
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
  final String incomeById;
  final String receivedById;
  final IncomeRelationshipType incomeRelationshipType;
  final String relatedSettlementId;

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
    sanitizeSheetText(incomeById),
    sanitizeSheetText(receivedById),
    type == TransactionType.income ? incomeRelationshipType.name : '',
    sanitizeSheetText(relatedSettlementId),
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
    final String rawIncomeById = restoreSheetText(text(18)).trim();
    final String rawReceivedById = restoreSheetText(text(19)).trim();
    final IncomeRelationshipType rawRelType =
        IncomeRelationshipType.fromStorage(text(20));
    final String rawRelSetId = restoreSheetText(text(21)).trim();
    return ExpenseTransaction(
      id: text(0).trim(),
      type: text(1).trim().toLowerCase() == 'income'
          ? TransactionType.income
          : TransactionType.expense,
      title: restoreSheetText(text(2)),
      amountMinor: parseSheetAmountMinor(row.length > 3 ? row[3] : null),
      categoryId: restoreSheetText(text(4)),
      categoryName: restoreSheetText(text(5)),
      occurredAt: parseSheetDateTime(row.length > 6 ? row[6] : null),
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
      incomeById: rawIncomeById,
      receivedById: rawReceivedById,
      incomeRelationshipType: rawRelType,
      relatedSettlementId: rawRelSetId,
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
    String? incomeById,
    String? receivedById,
    IncomeRelationshipType? incomeRelationshipType,
    String? relatedSettlementId,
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
    incomeById: incomeById ?? this.incomeById,
    receivedById: receivedById ?? this.receivedById,
    incomeRelationshipType:
        incomeRelationshipType ?? this.incomeRelationshipType,
    relatedSettlementId: relatedSettlementId ?? this.relatedSettlementId,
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
  final List<Object?> tail = row.length > 11
      ? row.skip(11).take(11).toList()
      : <Object?>[];
  while (tail.length > 7 && '${tail.last ?? ''}'.trim().isEmpty) {
    tail.removeLast();
  }
  var hash = 0x811c9dc5;
  final bytes = <Object?>[
    ...row.take(10),
    ...tail,
  ].map((cell) => '${cell ?? ''}').join('\u0000').codeUnits;
  for (final byte in bytes) {
    hash = ((hash ^ byte) * 0x01000193) & 0xffffffff;
  }
  return '$stored#${hash.toRadixString(16).padLeft(8, '0')}';
}

/// Checks whether a client-supplied version matches the current remote row.
/// Rejects stale `#hash` mismatches while tolerating legacy unversioned rows
/// or unhashed timestamps generated immediately after local add/edit.
bool isMatchingRowVersion({
  required String expectedUpdatedAt,
  required String actualVersion,
  String storedUpdatedCell = '',
}) {
  final String expected = expectedUpdatedAt.trim();
  if (expected.isEmpty || expected == actualVersion) {
    return true;
  }
  if (!expected.contains('#') &&
      storedUpdatedCell.trim().isNotEmpty &&
      storedUpdatedCell.trim() == expected) {
    return true;
  }
  return false;
}

/// Parses sheet amount cells cleanly from `num` or formatted strings.
int parseSheetAmountMinor(Object? raw) {
  if (raw is int) return raw;
  if (raw is num) return raw.round();
  final String s = '${raw ?? ''}'.trim();
  if (s.isEmpty) return 0;
  return int.tryParse(s) ?? double.tryParse(s)?.round() ?? 0;
}

/// Parses Google Sheets date cells safely across ISO-8601 strings, short dates,
/// pipe-separated strings, and numeric Google Sheets serial day numbers.
DateTime parseSheetDateTime(Object? raw) {
  if (raw is num) {
    final DateTime epoch = DateTime(1899, 12, 30);
    final int wholeDays = raw.floor();
    final int millisOfDay = ((raw - wholeDays) * 86400000).round();
    return epoch.add(Duration(days: wholeDays, milliseconds: millisOfDay));
  }
  final String text = '${raw ?? ''}'.trim();
  if (text.isEmpty) return DateTime.fromMillisecondsSinceEpoch(0);
  if (text.contains('|')) {
    final List<String> parts = text.split('|');
    final DateTime? parsedDate = DateTime.tryParse(parts.first.trim());
    if (parsedDate != null) {
      final List<String> hm = parts.length > 1
          ? parts[1].trim().split(':')
          : const <String>[];
      final int h = hm.isNotEmpty ? (int.tryParse(hm[0]) ?? 0) : 0;
      final int m = hm.length > 1 ? (int.tryParse(hm[1]) ?? 0) : 0;
      return DateTime(parsedDate.year, parsedDate.month, parsedDate.day, h, m);
    }
  }
  final DateTime? direct = DateTime.tryParse(text);
  if (direct != null) return direct;
  final RegExpMatch? m = RegExp(
    r'^(\d{4})[-/](\d{1,2})[-/](\d{1,2})(?:[T\s](\d{1,2}):(\d{1,2})(?::(\d{1,2}))?)?',
  ).firstMatch(text);
  if (m != null) {
    return DateTime(
      int.parse(m.group(1)!),
      int.parse(m.group(2)!),
      int.parse(m.group(3)!),
      int.tryParse(m.group(4) ?? '') ?? 0,
      int.tryParse(m.group(5) ?? '') ?? 0,
      int.tryParse(m.group(6) ?? '') ?? 0,
    );
  }
  return DateTime.fromMillisecondsSinceEpoch(0);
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
