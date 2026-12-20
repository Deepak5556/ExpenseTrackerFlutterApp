import 'package:flutter/foundation.dart';

import 'expense_transaction.dart' show restoreSheetText, sanitizeSheetText;

enum PersonStatus { active, archived }

@immutable
class PersonModel {
  const PersonModel({
    required this.id,
    required this.name,
    this.notes = '',
    this.status = PersonStatus.active,
    this.createdAt = '',
    this.updatedAt = '',
  });

  static const String selfId = 'me';
  static const String selfName = 'Me';

  final String id;
  final String name;
  final String notes;
  final PersonStatus status;
  final String createdAt;
  final String updatedAt;

  bool get isSelf => id == selfId;
  bool get isActive => status == PersonStatus.active;

  PersonModel copyWith({
    String? name,
    String? notes,
    PersonStatus? status,
    String? createdAt,
    String? updatedAt,
  }) => PersonModel(
    id: id,
    name: name ?? this.name,
    notes: notes ?? this.notes,
    status: status ?? this.status,
    createdAt: createdAt ?? this.createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
  );

  List<Object?> toSheetRow() => <Object?>[
    id,
    sanitizeSheetText(name),
    sanitizeSheetText(notes),
    status.name,
    createdAt,
    updatedAt,
  ];

  factory PersonModel.fromSheetRow(List<Object?> row) {
    String cell(int i) => i < row.length ? '${row[i] ?? ''}'.trim() : '';
    final String id = cell(0);
    final String name = restoreSheetText(cell(1)).trim();
    if (id.isEmpty || name.isEmpty) {
      throw const FormatException('Invalid person row');
    }
    final String rawStatus = cell(3).toLowerCase();
    return PersonModel(
      id: id,
      name: name,
      notes: restoreSheetText(cell(2)).trim(),
      status: rawStatus == 'archived'
          ? PersonStatus.archived
          : PersonStatus.active,
      createdAt: cell(4),
      updatedAt: cell(5),
    );
  }

  Map<String, Object?> toJson() => <String, Object?>{
    'id': id,
    'name': name,
    'notes': notes,
    'status': status.name,
    'createdAt': createdAt,
    'updatedAt': updatedAt,
  };

  factory PersonModel.fromJson(Map<String, dynamic> json) => PersonModel(
    id: '${json['id'] ?? ''}',
    name: '${json['name'] ?? ''}',
    notes: '${json['notes'] ?? ''}',
    status: '${json['status'] ?? ''}' == 'archived'
        ? PersonStatus.archived
        : PersonStatus.active,
    createdAt: '${json['createdAt'] ?? ''}',
    updatedAt: '${json['updatedAt'] ?? ''}',
  );

  @override
  bool operator ==(Object other) =>
      other is PersonModel &&
      id == other.id &&
      name == other.name &&
      notes == other.notes &&
      status == other.status &&
      createdAt == other.createdAt &&
      updatedAt == other.updatedAt;

  @override
  int get hashCode =>
      Object.hash(id, name, notes, status, createdAt, updatedAt);
}

/// Synthetic self representation shown cleanly in UI selectors.
const PersonModel kSelfPerson = PersonModel(
  id: PersonModel.selfId,
  name: PersonModel.selfName,
  status: PersonStatus.active,
);

String? validatePersonName({
  required String name,
  required List<PersonModel> existing,
  String? excludePersonId,
}) {
  final String trimmed = name.trim();
  if (trimmed.isEmpty) return 'Person name is required';
  if (trimmed.length > 50) return 'Keep person name under 50 characters';
  final String normalized = trimmed.toLowerCase();
  if (normalized == 'me' && excludePersonId != PersonModel.selfId) {
    return '"Me" is reserved for yourself';
  }
  final bool duplicate = existing.any(
    (PersonModel p) =>
        p.id != excludePersonId && p.name.trim().toLowerCase() == normalized,
  );
  if (duplicate) return '"$trimmed" already exists';
  return null;
}
