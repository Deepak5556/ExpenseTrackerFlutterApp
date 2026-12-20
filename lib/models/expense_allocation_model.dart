import 'package:flutter/foundation.dart';

enum SplitMethod { equally, custom, percentage }

enum AllocationPaymentStatus { pending, partiallyPaid, paid }

extension SplitMethodX on SplitMethod {
  String get label => switch (this) {
    SplitMethod.equally => 'Equally',
    SplitMethod.custom => 'Custom amount',
    SplitMethod.percentage => 'Percentage',
  };

  static SplitMethod fromStorage(String? raw) {
    final String normalized = (raw ?? '').trim().toLowerCase();
    for (final SplitMethod value in SplitMethod.values) {
      if (value.name.toLowerCase() == normalized) return value;
    }
    return SplitMethod.equally;
  }
}

extension AllocationPaymentStatusX on AllocationPaymentStatus {
  String get label => switch (this) {
    AllocationPaymentStatus.pending => 'Pending',
    AllocationPaymentStatus.partiallyPaid => 'Partially Paid',
    AllocationPaymentStatus.paid => 'Paid',
  };

  String get storageValue => switch (this) {
    AllocationPaymentStatus.pending => 'pending',
    AllocationPaymentStatus.partiallyPaid => 'partially_paid',
    AllocationPaymentStatus.paid => 'paid',
  };

  static AllocationPaymentStatus fromStorage(String? raw) {
    switch ((raw ?? '').trim().toLowerCase()) {
      case 'paid':
      case 'settled':
        return AllocationPaymentStatus.paid;
      case 'partially_paid':
      case 'partiallypaid':
      case 'partial':
        return AllocationPaymentStatus.partiallyPaid;
      default:
        return AllocationPaymentStatus.pending;
    }
  }
}

@immutable
class ExpenseAllocationModel {
  const ExpenseAllocationModel({
    required this.allocationId,
    required this.transactionId,
    required this.personId,
    required this.shareMinor,
    this.paidMinor = 0,
    this.paymentStatus = AllocationPaymentStatus.pending,
    this.createdAt = '',
    this.updatedAt = '',
  });

  final String allocationId;
  final String transactionId;
  final String personId;
  final int shareMinor;
  final int paidMinor;
  final AllocationPaymentStatus paymentStatus;
  final String createdAt;
  final String updatedAt;

  int get remainingMinor => (shareMinor - paidMinor).clamp(0, shareMinor);

  ExpenseAllocationModel copyWith({
    int? shareMinor,
    int? paidMinor,
    AllocationPaymentStatus? paymentStatus,
    String? updatedAt,
  }) => ExpenseAllocationModel(
    allocationId: allocationId,
    transactionId: transactionId,
    personId: personId,
    shareMinor: shareMinor ?? this.shareMinor,
    paidMinor: paidMinor ?? this.paidMinor,
    paymentStatus: paymentStatus ?? this.paymentStatus,
    createdAt: createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
  );

  List<Object?> toSheetRow() => <Object?>[
    allocationId,
    transactionId,
    personId,
    shareMinor,
    paidMinor,
    paymentStatus.storageValue,
    createdAt,
    updatedAt,
  ];

  factory ExpenseAllocationModel.fromSheetRow(List<Object?> row) {
    String cell(int i) => i < row.length ? '${row[i] ?? ''}'.trim() : '';
    final String allocationId = cell(0);
    final String transactionId = cell(1);
    final String personId = cell(2);
    final int? share = row.length > 3 && row[3] is num
        ? (row[3] as num).round()
        : int.tryParse(cell(3));
    if (allocationId.isEmpty ||
        transactionId.isEmpty ||
        personId.isEmpty ||
        share == null ||
        share < 0) {
      throw const FormatException('Invalid allocation row');
    }
    final int paid = row.length > 4 && row[4] is num
        ? (row[4] as num).round()
        : (int.tryParse(cell(4)) ?? 0);
    final int safePaid = paid.clamp(0, share);
    final AllocationPaymentStatus status = AllocationPaymentStatusX.fromStorage(
      cell(5),
    );
    return ExpenseAllocationModel(
      allocationId: allocationId,
      transactionId: transactionId,
      personId: personId,
      shareMinor: share,
      paidMinor: safePaid,
      paymentStatus: status,
      createdAt: cell(6),
      updatedAt: cell(7),
    );
  }

  Map<String, Object?> toJson() => <String, Object?>{
    'allocationId': allocationId,
    'transactionId': transactionId,
    'personId': personId,
    'shareMinor': shareMinor,
    'paidMinor': paidMinor,
    'paymentStatus': paymentStatus.storageValue,
    'createdAt': createdAt,
    'updatedAt': updatedAt,
  };

  factory ExpenseAllocationModel.fromJson(Map<String, dynamic> json) {
    final int share = (json['shareMinor'] as num?)?.round() ?? 0;
    final int paid = ((json['paidMinor'] as num?)?.round() ?? 0).clamp(
      0,
      share,
    );
    return ExpenseAllocationModel(
      allocationId: '${json['allocationId'] ?? ''}',
      transactionId: '${json['transactionId'] ?? ''}',
      personId: '${json['personId'] ?? ''}',
      shareMinor: share,
      paidMinor: paid,
      paymentStatus: AllocationPaymentStatusX.fromStorage(
        '${json['paymentStatus'] ?? ''}',
      ),
      createdAt: '${json['createdAt'] ?? ''}',
      updatedAt: '${json['updatedAt'] ?? ''}',
    );
  }

  @override
  bool operator ==(Object other) =>
      other is ExpenseAllocationModel &&
      allocationId == other.allocationId &&
      transactionId == other.transactionId &&
      personId == other.personId &&
      shareMinor == other.shareMinor &&
      paidMinor == other.paidMinor &&
      paymentStatus == other.paymentStatus &&
      createdAt == other.createdAt &&
      updatedAt == other.updatedAt;

  @override
  int get hashCode => Object.hash(
    allocationId,
    transactionId,
    personId,
    shareMinor,
    paidMinor,
    paymentStatus,
    createdAt,
    updatedAt,
  );
}
