import 'package:flutter/foundation.dart';

import 'expense_transaction.dart' show restoreSheetText, sanitizeSheetText;

enum SettlementDirection { personPaidYou, youPaidPerson }

extension SettlementDirectionX on SettlementDirection {
  String get storageValue => switch (this) {
    SettlementDirection.personPaidYou => 'person_paid_you',
    SettlementDirection.youPaidPerson => 'you_paid_person',
  };

  String labelWithPerson(String personName) => switch (this) {
    SettlementDirection.personPaidYou => '$personName paid you',
    SettlementDirection.youPaidPerson => 'You paid $personName',
  };

  static SettlementDirection fromStorage(String? raw) {
    switch ((raw ?? '').trim().toLowerCase()) {
      case 'you_paid_person':
      case 'youpaidperson':
        return SettlementDirection.youPaidPerson;
      default:
        return SettlementDirection.personPaidYou;
    }
  }
}

@immutable
class SettlementModel {
  const SettlementModel({
    required this.settlementId,
    required this.personId,
    required this.amountMinor,
    required this.direction,
    required this.settlementDate,
    this.note = '',
    this.relatedTransactionId = '',
    this.createdAt = '',
  });

  final String settlementId;
  final String personId;
  final int amountMinor;
  final SettlementDirection direction;
  final DateTime settlementDate;
  final String note;
  final String relatedTransactionId;
  final String createdAt;

  SettlementModel copyWith({
    String? personId,
    int? amountMinor,
    SettlementDirection? direction,
    DateTime? settlementDate,
    String? note,
    String? relatedTransactionId,
  }) => SettlementModel(
    settlementId: settlementId,
    personId: personId ?? this.personId,
    amountMinor: amountMinor ?? this.amountMinor,
    direction: direction ?? this.direction,
    settlementDate: settlementDate ?? this.settlementDate,
    note: note ?? this.note,
    relatedTransactionId: relatedTransactionId ?? this.relatedTransactionId,
    createdAt: createdAt,
  );

  List<Object?> toSheetRow() => <Object?>[
    settlementId,
    personId,
    amountMinor,
    direction.storageValue,
    settlementDate.toIso8601String(),
    sanitizeSheetText(note),
    relatedTransactionId,
    createdAt,
  ];

  factory SettlementModel.fromSheetRow(List<Object?> row) {
    String cell(int i) => i < row.length ? '${row[i] ?? ''}'.trim() : '';
    final String id = cell(0);
    final String personId = cell(1);
    final int? amount = row.length > 2 && row[2] is num
        ? (row[2] as num).round()
        : int.tryParse(cell(2));
    if (id.isEmpty || personId.isEmpty || amount == null || amount <= 0) {
      throw const FormatException('Invalid settlement row');
    }
    final DateTime date =
        DateTime.tryParse(cell(4)) ?? DateTime.fromMillisecondsSinceEpoch(0);
    return SettlementModel(
      settlementId: id,
      personId: personId,
      amountMinor: amount,
      direction: SettlementDirectionX.fromStorage(cell(3)),
      settlementDate: date,
      note: restoreSheetText(cell(5)).trim(),
      relatedTransactionId: cell(6),
      createdAt: cell(7),
    );
  }

  Map<String, Object?> toJson() => <String, Object?>{
    'settlementId': settlementId,
    'personId': personId,
    'amountMinor': amountMinor,
    'direction': direction.storageValue,
    'settlementDate': settlementDate.toIso8601String(),
    'note': note,
    'relatedTransactionId': relatedTransactionId,
    'createdAt': createdAt,
  };

  factory SettlementModel.fromJson(Map<String, dynamic> json) =>
      SettlementModel(
        settlementId: '${json['settlementId'] ?? ''}',
        personId: '${json['personId'] ?? ''}',
        amountMinor: (json['amountMinor'] as num?)?.round() ?? 0,
        direction: SettlementDirectionX.fromStorage(
          '${json['direction'] ?? ''}',
        ),
        settlementDate:
            DateTime.tryParse('${json['settlementDate'] ?? ''}') ??
            DateTime.fromMillisecondsSinceEpoch(0),
        note: '${json['note'] ?? ''}',
        relatedTransactionId: '${json['relatedTransactionId'] ?? ''}',
        createdAt: '${json['createdAt'] ?? ''}',
      );

  @override
  bool operator ==(Object other) =>
      other is SettlementModel &&
      settlementId == other.settlementId &&
      personId == other.personId &&
      amountMinor == other.amountMinor &&
      direction == other.direction &&
      settlementDate == other.settlementDate &&
      note == other.note &&
      relatedTransactionId == other.relatedTransactionId &&
      createdAt == other.createdAt;

  @override
  int get hashCode => Object.hash(
    settlementId,
    personId,
    amountMinor,
    direction,
    settlementDate,
    note,
    relatedTransactionId,
    createdAt,
  );
}
