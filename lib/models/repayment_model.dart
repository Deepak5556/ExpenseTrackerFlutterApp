import 'package:flutter/foundation.dart';

enum RepaymentStatus {
  pending,
  partiallyPaid,
  paid;

  String get label => switch (this) {
    RepaymentStatus.pending => 'Pending',
    RepaymentStatus.partiallyPaid => 'Partially Paid',
    RepaymentStatus.paid => 'Paid',
  };

  String get storageValue => switch (this) {
    RepaymentStatus.pending => 'pending',
    RepaymentStatus.partiallyPaid => 'partially_paid',
    RepaymentStatus.paid => 'paid',
  };

  static RepaymentStatus fromStorage(String? raw) {
    switch ((raw ?? '').trim().toLowerCase()) {
      case 'paid':
        return RepaymentStatus.paid;
      case 'partially_paid':
      case 'partiallypaid':
      case 'partial':
        return RepaymentStatus.partiallyPaid;
      default:
        return RepaymentStatus.pending;
    }
  }

  static RepaymentStatus compute({
    required int originalAmountMinor,
    required int returnedAmountMinor,
  }) {
    if (originalAmountMinor > 0 && returnedAmountMinor >= originalAmountMinor) {
      return RepaymentStatus.paid;
    }
    if (returnedAmountMinor > 0) {
      return RepaymentStatus.partiallyPaid;
    }
    return RepaymentStatus.pending;
  }
}

/// Represents a money-to-return obligation linked to an Income transaction
/// involving another person, stored in `Repayments!A:I`.
@immutable
class RepaymentModel {
  const RepaymentModel({
    required this.repaymentId,
    required this.sourceIncomeTransactionId,
    required this.personId,
    required this.originalAmountMinor,
    this.returnedAmountMinor = 0,
    required this.remainingAmountMinor,
    required this.status,
    required this.createdAt,
    required this.updatedAt,
  });

  final String repaymentId;
  final String sourceIncomeTransactionId;
  final String personId;
  final int originalAmountMinor;
  final int returnedAmountMinor;
  final int remainingAmountMinor;
  final RepaymentStatus status;
  final String createdAt;
  final String updatedAt;

  RepaymentModel copyWith({
    String? personId,
    int? originalAmountMinor,
    int? returnedAmountMinor,
    int? remainingAmountMinor,
    RepaymentStatus? status,
    String? createdAt,
    String? updatedAt,
  }) {
    final int nextOriginal = originalAmountMinor ?? this.originalAmountMinor;
    final int nextReturned = returnedAmountMinor ?? this.returnedAmountMinor;
    final int nextRemaining =
        remainingAmountMinor ??
        (nextOriginal - nextReturned).clamp(0, nextOriginal);
    final RepaymentStatus nextStatus =
        status ??
        RepaymentStatus.compute(
          originalAmountMinor: nextOriginal,
          returnedAmountMinor: nextReturned,
        );
    return RepaymentModel(
      repaymentId: repaymentId,
      sourceIncomeTransactionId: sourceIncomeTransactionId,
      personId: personId ?? this.personId,
      originalAmountMinor: nextOriginal,
      returnedAmountMinor: nextReturned,
      remainingAmountMinor: nextRemaining,
      status: nextStatus,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  RepaymentModel recalculated({
    required int returnedTotalMinor,
    int? originalAmountOverrideMinor,
    String? personIdOverride,
    String? updatedAtIso,
  }) {
    final int nextOriginal = originalAmountOverrideMinor ?? originalAmountMinor;
    final int safeReturned = returnedTotalMinor.clamp(0, nextOriginal);
    final int nextRemaining = (nextOriginal - safeReturned).clamp(
      0,
      nextOriginal,
    );
    return RepaymentModel(
      repaymentId: repaymentId,
      sourceIncomeTransactionId: sourceIncomeTransactionId,
      personId: personIdOverride ?? personId,
      originalAmountMinor: nextOriginal,
      returnedAmountMinor: safeReturned,
      remainingAmountMinor: nextRemaining,
      status: RepaymentStatus.compute(
        originalAmountMinor: nextOriginal,
        returnedAmountMinor: safeReturned,
      ),
      createdAt: createdAt,
      updatedAt: updatedAtIso ?? DateTime.now().toUtc().toIso8601String(),
    );
  }

  List<Object?> toSheetRow() => <Object?>[
    repaymentId,
    sourceIncomeTransactionId,
    personId,
    originalAmountMinor,
    returnedAmountMinor,
    remainingAmountMinor,
    status.storageValue,
    createdAt,
    updatedAt,
  ];

  factory RepaymentModel.fromSheetRow(List<Object?> row) {
    String cell(int i) => i < row.length ? '${row[i] ?? ''}'.trim() : '';
    int parseInt(int i) {
      final String raw = cell(i);
      return int.tryParse(raw) ?? (num.tryParse(raw)?.round() ?? 0);
    }

    final String repId = cell(0);
    final String sourceId = cell(1);
    final String personId = cell(2);
    if (repId.isEmpty || sourceId.isEmpty || personId.isEmpty) {
      throw const FormatException('Invalid repayment row');
    }
    final int original = parseInt(3).clamp(0, 1 << 60);
    final int returned = parseInt(4).clamp(0, original);
    final int remaining = (original - returned).clamp(0, original);
    final RepaymentStatus status = row.length > 6 && cell(6).isNotEmpty
        ? RepaymentStatus.fromStorage(cell(6))
        : RepaymentStatus.compute(
            originalAmountMinor: original,
            returnedAmountMinor: returned,
          );
    return RepaymentModel(
      repaymentId: repId,
      sourceIncomeTransactionId: sourceId,
      personId: personId,
      originalAmountMinor: original,
      returnedAmountMinor: returned,
      remainingAmountMinor: remaining,
      status: status,
      createdAt: cell(7),
      updatedAt: cell(8),
    );
  }

  Map<String, Object?> toJson() => <String, Object?>{
    'repaymentId': repaymentId,
    'sourceIncomeTransactionId': sourceIncomeTransactionId,
    'personId': personId,
    'originalAmountMinor': originalAmountMinor,
    'returnedAmountMinor': returnedAmountMinor,
    'remainingAmountMinor': remainingAmountMinor,
    'status': status.storageValue,
    'createdAt': createdAt,
    'updatedAt': updatedAt,
  };

  factory RepaymentModel.fromJson(Map<String, dynamic> json) {
    final int original = (json['originalAmountMinor'] as num?)?.toInt() ?? 0;
    final int returned = ((json['returnedAmountMinor'] as num?)?.toInt() ?? 0)
        .clamp(0, original);
    final int remaining = (original - returned).clamp(0, original);
    return RepaymentModel(
      repaymentId: '${json['repaymentId'] ?? ''}'.trim(),
      sourceIncomeTransactionId: '${json['sourceIncomeTransactionId'] ?? ''}'
          .trim(),
      personId: '${json['personId'] ?? ''}'.trim(),
      originalAmountMinor: original,
      returnedAmountMinor: returned,
      remainingAmountMinor: remaining,
      status: RepaymentStatus.compute(
        originalAmountMinor: original,
        returnedAmountMinor: returned,
      ),
      createdAt: '${json['createdAt'] ?? ''}',
      updatedAt: '${json['updatedAt'] ?? ''}',
    );
  }
}
