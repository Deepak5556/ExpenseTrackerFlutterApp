import 'package:flutter/foundation.dart';

import 'expense_transaction.dart' show restoreSheetText, sanitizeSheetText;

/// Records a single return payment made against a [RepaymentModel], stored in
/// `Repayment_Payments!A:H`. Supports partial & edited return payments without
/// inflating income or expense totals.
@immutable
class RepaymentPaymentModel {
  const RepaymentPaymentModel({
    required this.repaymentPaymentId,
    required this.repaymentId,
    required this.personId,
    required this.paymentAmountMinor,
    required this.paymentDate,
    this.paymentMethod = '',
    this.notes = '',
    this.createdAt = '',
  });

  final String repaymentPaymentId;
  final String repaymentId;
  final String personId;
  final int paymentAmountMinor;
  final DateTime paymentDate;
  final String paymentMethod;
  final String notes;
  final String createdAt;

  RepaymentPaymentModel copyWith({
    int? paymentAmountMinor,
    DateTime? paymentDate,
    String? paymentMethod,
    String? notes,
  }) => RepaymentPaymentModel(
    repaymentPaymentId: repaymentPaymentId,
    repaymentId: repaymentId,
    personId: personId,
    paymentAmountMinor: paymentAmountMinor ?? this.paymentAmountMinor,
    paymentDate: paymentDate ?? this.paymentDate,
    paymentMethod: paymentMethod ?? this.paymentMethod,
    notes: notes ?? this.notes,
    createdAt: createdAt,
  );

  List<Object?> toSheetRow() => <Object?>[
    repaymentPaymentId,
    repaymentId,
    personId,
    paymentAmountMinor,
    paymentDate.toIso8601String(),
    sanitizeSheetText(paymentMethod),
    sanitizeSheetText(notes),
    createdAt,
  ];

  factory RepaymentPaymentModel.fromSheetRow(List<Object?> row) {
    String cell(int i) => i < row.length ? '${row[i] ?? ''}'.trim() : '';
    final String id = cell(0);
    final String repaymentId = cell(1);
    final String personId = cell(2);
    final int amount =
        int.tryParse(cell(3)) ?? (num.tryParse(cell(3))?.round() ?? 0);
    if (id.isEmpty || repaymentId.isEmpty || personId.isEmpty || amount <= 0) {
      throw const FormatException('Invalid repayment payment row');
    }
    return RepaymentPaymentModel(
      repaymentPaymentId: id,
      repaymentId: repaymentId,
      personId: personId,
      paymentAmountMinor: amount,
      paymentDate: DateTime.tryParse(cell(4)) ?? DateTime.now(),
      paymentMethod: restoreSheetText(cell(5)).trim(),
      notes: restoreSheetText(cell(6)).trim(),
      createdAt: cell(7),
    );
  }

  Map<String, Object?> toJson() => <String, Object?>{
    'repaymentPaymentId': repaymentPaymentId,
    'repaymentId': repaymentId,
    'personId': personId,
    'paymentAmountMinor': paymentAmountMinor,
    'paymentDate': paymentDate.toIso8601String(),
    'paymentMethod': paymentMethod,
    'notes': notes,
    'createdAt': createdAt,
  };

  factory RepaymentPaymentModel.fromJson(Map<String, dynamic> json) =>
      RepaymentPaymentModel(
        repaymentPaymentId: '${json['repaymentPaymentId'] ?? ''}'.trim(),
        repaymentId: '${json['repaymentId'] ?? ''}'.trim(),
        personId: '${json['personId'] ?? ''}'.trim(),
        paymentAmountMinor: (json['paymentAmountMinor'] as num?)?.toInt() ?? 0,
        paymentDate:
            DateTime.tryParse('${json['paymentDate'] ?? ''}') ?? DateTime.now(),
        paymentMethod: '${json['paymentMethod'] ?? ''}',
        notes: '${json['notes'] ?? ''}',
        createdAt: '${json['createdAt'] ?? ''}',
      );
}
