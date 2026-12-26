import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/errors/app_failure.dart';
import '../core/errors/conflict_failure.dart';
import '../core/storage/cache_manager.dart';
import '../models/expense_allocation_model.dart' show SplitMethodX;
import '../models/expense_transaction.dart' show IncomeRelationshipType;
import '../models/transaction_model.dart';
import '../repositories/expense_repository_v4.dart';

enum OfflineSyncOpKind { addTransaction, updateTransaction }

class OfflineQueuedOperation {
  const OfflineQueuedOperation({
    required this.kind,
    required this.transaction,
    required this.queuedAtIso,
  });

  final OfflineSyncOpKind kind;
  final TransactionModel transaction;
  final String queuedAtIso;

  Map<String, Object?> toJson() => <String, Object?>{
    'kind': kind.name,
    'queuedAtIso': queuedAtIso,
    'tx': <String, Object?>{
      'transactionId': transaction.transactionId,
      'type': transaction.type.name,
      'title': transaction.title,
      'amountMinor': transaction.amountMinor,
      'categoryId': transaction.categoryId,
      'categoryName': transaction.categoryName,
      'date': transaction.date,
      'time': transaction.time,
      'paymentMethod': transaction.paymentMethod,
      'notes': transaction.notes,
      'updatedAt': transaction.updatedAt,
      'paidBy': transaction.paidBy,
      'paidFor': transaction.paidFor,
      'paidById': transaction.paidById,
      'paidForIds': transaction.paidForIds,
      'splitMethod': transaction.splitMethod.name,
      'allocationRef': transaction.allocationRef,
      'incomeFrom': transaction.incomeFrom,
      'incomeById': transaction.incomeById,
      'receivedById': transaction.receivedById,
      'incomeRelationshipType': transaction.incomeRelationshipType.name,
      'relatedSettlementId': transaction.relatedSettlementId,
    },
  };

  static OfflineQueuedOperation? fromJson(Map<String, dynamic> json) {
    final Object? txObj = json['tx'];
    if (txObj is! Map<String, dynamic>) return null;
    final String id = '${txObj['transactionId'] ?? ''}'.trim();
    if (id.isEmpty) return null;
    final OfflineSyncOpKind kind =
        '${json['kind'] ?? ''}' == OfflineSyncOpKind.updateTransaction.name
        ? OfflineSyncOpKind.updateTransaction
        : OfflineSyncOpKind.addTransaction;
    final TransactionType type = '${txObj['type'] ?? ''}' == 'income'
        ? TransactionType.income
        : TransactionType.expense;
    return OfflineQueuedOperation(
      kind: kind,
      queuedAtIso: '${json['queuedAtIso'] ?? ''}',
      transaction: TransactionModel(
        transactionId: id,
        type: type,
        title: '${txObj['title'] ?? ''}',
        amountMinor: (txObj['amountMinor'] as num?)?.toInt() ?? 0,
        categoryId: '${txObj['categoryId'] ?? ''}',
        categoryName: '${txObj['categoryName'] ?? ''}',
        date: '${txObj['date'] ?? ''}',
        time: '${txObj['time'] ?? ''}',
        paymentMethod: '${txObj['paymentMethod'] ?? ''}',
        notes: '${txObj['notes'] ?? ''}',
        updatedAt: '${txObj['updatedAt'] ?? ''}',
        paidBy: '${txObj['paidBy'] ?? 'Me'}',
        paidFor: '${txObj['paidFor'] ?? 'Me'}',
        paidById: '${txObj['paidById'] ?? ''}',
        paidForIds: (txObj['paidForIds'] as List<dynamic>? ?? const <dynamic>[])
            .map((dynamic e) => '$e'.trim())
            .where((String s) => s.isNotEmpty)
            .toList(growable: false),
        splitMethod: SplitMethodX.fromStorage('${txObj['splitMethod'] ?? ''}'),
        allocationRef: '${txObj['allocationRef'] ?? ''}',
        incomeFrom: '${txObj['incomeFrom'] ?? ''}',
        incomeById: '${txObj['incomeById'] ?? ''}',
        receivedById: '${txObj['receivedById'] ?? ''}',
        incomeRelationshipType: IncomeRelationshipType.fromStorage(
          '${txObj['incomeRelationshipType'] ?? ''}',
        ),
        relatedSettlementId: '${txObj['relatedSettlementId'] ?? ''}',
      ),
    );
  }
}

class OfflineFlushSummary {
  const OfflineFlushSummary({
    required this.syncedCount,
    required this.remainingCount,
    required this.syncedTransactions,
  });

  final int syncedCount;
  final int remainingCount;
  final List<TransactionModel> syncedTransactions;
}

final Provider<OfflineSyncQueueService> offlineSyncQueueProvider =
    Provider<OfflineSyncQueueService>(
      (Ref ref) => OfflineSyncQueueService(ref.watch(cacheManagerProvider)),
    );

/// Persistent deduplicated offline queue backed by [CacheManager] so
/// locally saved transactions replay cleanly FIFO once connectivity returns
/// without creating duplicates in Google Sheets.
class OfflineSyncQueueService {
  OfflineSyncQueueService(this._cacheManager);

  final CacheManager _cacheManager;
  bool _isFlushing = false;

  String _storageKey(String accountKey) {
    final String clean = accountKey.trim().toLowerCase();
    final String normalized = clean.isEmpty
        ? 'default'
        : clean.replaceAll(RegExp(r'[^a-z0-9._-]'), '_');
    return 'kanakupillai_offline_sync_queue_v1_$normalized';
  }

  List<OfflineQueuedOperation> loadQueue(String accountKey) {
    final String? raw = _cacheManager.getCustomString(_storageKey(accountKey));
    if (raw == null || raw.trim().isEmpty) {
      return const <OfflineQueuedOperation>[];
    }
    try {
      final List<dynamic> decoded = jsonDecode(raw) as List<dynamic>;
      final List<OfflineQueuedOperation> ops = <OfflineQueuedOperation>[];
      for (final dynamic item in decoded) {
        if (item is Map<String, dynamic>) {
          final OfflineQueuedOperation? parsed =
              OfflineQueuedOperation.fromJson(item);
          if (parsed != null) ops.add(parsed);
        }
      }
      return ops;
    } catch (_) {
      return const <OfflineQueuedOperation>[];
    }
  }

  Set<String> pendingTransactionIds(String accountKey) => loadQueue(accountKey)
      .map((OfflineQueuedOperation op) => op.transaction.transactionId.trim())
      .where((String id) => id.isNotEmpty)
      .toSet();

  Future<void> _saveQueue(
    String accountKey,
    List<OfflineQueuedOperation> ops,
  ) async {
    if (ops.isEmpty) {
      await _cacheManager.setCustomString(_storageKey(accountKey), null);
      return;
    }
    await _cacheManager.setCustomString(
      _storageKey(accountKey),
      jsonEncode(<Map<String, Object?>>[
        for (final OfflineQueuedOperation op in ops) op.toJson(),
      ]),
    );
  }

  /// Enqueues [op], deduplicating by transactionId so retries or double taps
  /// never produce duplicate entries during reconnect.
  Future<void> enqueue(String accountKey, OfflineQueuedOperation op) async {
    final String cleanId = op.transaction.transactionId.trim();
    if (cleanId.isEmpty) return;
    final List<OfflineQueuedOperation> current = loadQueue(accountKey);
    final List<OfflineQueuedOperation> next = <OfflineQueuedOperation>[];
    bool replacedExistingAdd = false;
    for (final OfflineQueuedOperation existing in current) {
      if (existing.transaction.transactionId.trim() == cleanId) {
        // Preserve `addTransaction` kind if it was created offline and edited while still offline.
        if (existing.kind == OfflineSyncOpKind.addTransaction) {
          replacedExistingAdd = true;
        }
        continue;
      }
      next.add(existing);
    }
    next.add(
      OfflineQueuedOperation(
        kind: replacedExistingAdd ? OfflineSyncOpKind.addTransaction : op.kind,
        transaction: op.transaction,
        queuedAtIso: op.queuedAtIso,
      ),
    );
    await _saveQueue(accountKey, next);
  }

  Future<void> removeForTransaction(String accountKey, String txId) async {
    final String cleanId = txId.trim();
    if (cleanId.isEmpty) return;
    final List<OfflineQueuedOperation> current = loadQueue(accountKey);
    final List<OfflineQueuedOperation> filtered = current
        .where(
          (OfflineQueuedOperation e) =>
              e.transaction.transactionId.trim() != cleanId,
        )
        .toList(growable: false);
    if (filtered.length != current.length) {
      await _saveQueue(accountKey, filtered);
    }
  }

  Future<OfflineFlushSummary> flush(
    String accountKey,
    ExpenseRepositoryV4 repository,
  ) async {
    if (_isFlushing) {
      final int rem = loadQueue(accountKey).length;
      return OfflineFlushSummary(
        syncedCount: 0,
        remainingCount: rem,
        syncedTransactions: const <TransactionModel>[],
      );
    }
    final List<OfflineQueuedOperation> queue = loadQueue(accountKey);
    if (queue.isEmpty) {
      return const OfflineFlushSummary(
        syncedCount: 0,
        remainingCount: 0,
        syncedTransactions: <TransactionModel>[],
      );
    }
    _isFlushing = true;
    int syncedCount = 0;
    final List<TransactionModel> syncedTransactions = <TransactionModel>[];
    final List<OfflineQueuedOperation> remaining = <OfflineQueuedOperation>[
      ...queue,
    ];
    try {
      for (final OfflineQueuedOperation op in queue) {
        try {
          if (op.kind == OfflineSyncOpKind.addTransaction) {
            await repository.append(op.transaction);
          } else {
            try {
              await repository.update(op.transaction);
            } on StateError {
              // If row did not exist remotely yet, fall back cleanly to append.
              await repository.append(op.transaction);
            }
          }
          remaining.removeWhere(
            (OfflineQueuedOperation e) =>
                e.transaction.transactionId.trim() ==
                op.transaction.transactionId.trim(),
          );
          syncedCount++;
          syncedTransactions.add(op.transaction);
        } on ConflictFailure {
          // Drop conflicting update so remote version wins on refresh instead of looping forever.
          remaining.removeWhere(
            (OfflineQueuedOperation e) =>
                e.transaction.transactionId.trim() ==
                op.transaction.transactionId.trim(),
          );
        } catch (error) {
          final AppFailure failure = mapGoogleFailure(error);
          if (failure.kind == AppFailureKind.network ||
              failure.kind == AppFailureKind.timeout ||
              failure.kind == AppFailureKind.rateLimit ||
              failure.kind == AppFailureKind.server) {
            // Stop flushing cleanly on transient connectivity issues so FIFO order holds.
            break;
          }
          // Non-retryable validation/auth error: keep remaining items untouched or stop.
          break;
        }
      }
      await _saveQueue(accountKey, remaining);
      return OfflineFlushSummary(
        syncedCount: syncedCount,
        remainingCount: remaining.length,
        syncedTransactions: syncedTransactions,
      );
    } finally {
      _isFlushing = false;
    }
  }
}
