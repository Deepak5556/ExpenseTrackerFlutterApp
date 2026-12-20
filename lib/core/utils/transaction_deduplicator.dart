import '../../models/expense_transaction.dart';
import '../../models/transaction_model.dart' as v4;

/// Normalizes a transaction ID for equality checks across local state, cache,
/// and Google Sheets rows.
String normalizedTransactionId(String rawId) => rawId.trim();

int _compareUpdatedAtDesc(String a, String b) {
  final String ta = a.trim();
  final String tb = b.trim();
  if (ta == tb) return 0;
  if (ta.isEmpty) return 1;
  if (tb.isEmpty) return -1;
  final String tsA = ta.split('#').first;
  final String tsB = tb.split('#').first;
  final DateTime? dtA = DateTime.tryParse(tsA);
  final DateTime? dtB = DateTime.tryParse(tsB);
  if (dtA != null && dtB != null) {
    final int cmp = dtB.toUtc().compareTo(dtA.toUtc());
    if (cmp != 0) return cmp;
    return 0;
  }
  return tb.compareTo(ta);
}

bool _shouldPreferCandidate(
  ExpenseTransaction existing,
  ExpenseTransaction candidate,
) {
  final String ea = existing.updatedAt.trim();
  final String ca = candidate.updatedAt.trim();
  if (ea.isEmpty && ca.isNotEmpty) return true;
  if (ea.isNotEmpty && ca.isEmpty) return false;
  if (ea != ca) {
    // Prefer candidate when newer or when both share the same timestamp (later row wins).
    return _compareUpdatedAtDesc(candidate.updatedAt, existing.updatedAt) <= 0;
  }
  return true;
}

bool _shouldPreferV4Candidate(
  v4.TransactionModel existing,
  v4.TransactionModel candidate,
) {
  final String ea = existing.updatedAt.trim();
  final String ca = candidate.updatedAt.trim();
  if (ea.isEmpty && ca.isNotEmpty) return true;
  if (ea.isNotEmpty && ca.isEmpty) return false;
  if (ea != ca) {
    return _compareUpdatedAtDesc(candidate.updatedAt, existing.updatedAt) <= 0;
  }
  return true;
}

/// Deterministic chronological comparator for transactions, breaking ties by
/// update timestamp and ID so identical-minute entries never reorder across syncs.
int compareTransactionsChronological(
  ExpenseTransaction a,
  ExpenseTransaction b, {
  bool newestFirst = true,
}) {
  final int primary = newestFirst
      ? b.occurredAt.compareTo(a.occurredAt)
      : a.occurredAt.compareTo(b.occurredAt);
  if (primary != 0) return primary;

  final int ver = _compareUpdatedAtDesc(a.updatedAt, b.updatedAt);
  if (ver != 0) return newestFirst ? ver : -ver;

  final int rawVer = b.updatedAt.trim().compareTo(a.updatedAt.trim());
  if (rawVer != 0) return newestFirst ? rawVer : -rawVer;

  return a.id.trim().compareTo(b.id.trim());
}

/// Deduplicates [items] by normalized non-empty transaction ID while preserving
/// input order.
///
/// Legacy records whose [ExpenseTransaction.id] is empty after trimming are
/// kept intact as distinct entries so legitimate transactions with identical
/// title, amount, category, and date are never accidentally merged.
List<ExpenseTransaction> deduplicateExpenseTransactions(
  List<ExpenseTransaction> items,
) {
  if (items.isEmpty) return const <ExpenseTransaction>[];

  final Map<String, int> indexById = <String, int>{};
  final List<ExpenseTransaction> result = <ExpenseTransaction>[];

  for (final ExpenseTransaction raw in items) {
    final String cleanId = raw.id.trim();
    if (cleanId.isEmpty) {
      // Blank-ID legacy records must stay distinct rather than collapsing '' == ''.
      result.add(raw);
      continue;
    }

    final ExpenseTransaction normalized = cleanId == raw.id
        ? raw
        : ExpenseTransaction(
            id: cleanId,
            type: raw.type,
            title: raw.title,
            amountMinor: raw.amountMinor,
            categoryId: raw.categoryId,
            categoryName: raw.categoryName,
            occurredAt: raw.occurredAt,
            paymentMethod: raw.paymentMethod,
            notes: raw.notes,
            updatedAt: raw.updatedAt,
          );

    final int? existingIdx = indexById[cleanId];
    if (existingIdx == null) {
      indexById[cleanId] = result.length;
      result.add(normalized);
    } else if (_shouldPreferCandidate(result[existingIdx], normalized)) {
      result[existingIdx] = normalized;
    }
  }

  return List<ExpenseTransaction>.unmodifiable(result);
}

/// Inserts or replaces [item] by normalized ID without introducing duplicates.
List<ExpenseTransaction> upsertExpenseTransaction(
  List<ExpenseTransaction> items,
  ExpenseTransaction item, {
  bool prependIfNew = true,
}) {
  final String cleanId = item.id.trim();
  final ExpenseTransaction normalized = cleanId == item.id
      ? item
      : ExpenseTransaction(
          id: cleanId,
          type: item.type,
          title: item.title,
          amountMinor: item.amountMinor,
          categoryId: item.categoryId,
          categoryName: item.categoryName,
          occurredAt: item.occurredAt,
          paymentMethod: item.paymentMethod,
          notes: item.notes,
          updatedAt: item.updatedAt,
        );

  final List<ExpenseTransaction> deduped = deduplicateExpenseTransactions(
    items,
  );
  if (cleanId.isEmpty) {
    return List<ExpenseTransaction>.unmodifiable(
      prependIfNew
          ? <ExpenseTransaction>[normalized, ...deduped]
          : <ExpenseTransaction>[...deduped, normalized],
    );
  }

  final int existingIdx = deduped.indexWhere((t) => t.id == cleanId);
  if (existingIdx >= 0) {
    return List<ExpenseTransaction>.unmodifiable(<ExpenseTransaction>[
      for (int i = 0; i < deduped.length; i++)
        i == existingIdx ? normalized : deduped[i],
    ]);
  }
  return List<ExpenseTransaction>.unmodifiable(
    prependIfNew
        ? <ExpenseTransaction>[normalized, ...deduped]
        : <ExpenseTransaction>[...deduped, normalized],
  );
}

/// Deduplicates Phase-4 [v4.TransactionModel] lists by trimmed transactionId.
List<v4.TransactionModel> deduplicateTransactionModels(
  List<v4.TransactionModel> items,
) {
  if (items.isEmpty) return const <v4.TransactionModel>[];

  final Map<String, int> indexById = <String, int>{};
  final List<v4.TransactionModel> result = <v4.TransactionModel>[];

  for (final v4.TransactionModel item in items) {
    final String cleanId = item.transactionId.trim();
    if (cleanId.isEmpty) {
      result.add(item);
      continue;
    }
    final int? existingIdx = indexById[cleanId];
    if (existingIdx == null) {
      indexById[cleanId] = result.length;
      result.add(item);
    } else if (_shouldPreferV4Candidate(result[existingIdx], item)) {
      result[existingIdx] = item;
    }
  }

  return List<v4.TransactionModel>.unmodifiable(result);
}

/// Inserts or replaces a [v4.TransactionModel] by trimmed transactionId.
List<v4.TransactionModel> upsertTransactionModel(
  List<v4.TransactionModel> items,
  v4.TransactionModel item, {
  bool prependIfNew = true,
}) {
  final String cleanId = item.transactionId.trim();
  final List<v4.TransactionModel> deduped = deduplicateTransactionModels(items);
  if (cleanId.isEmpty) {
    return List<v4.TransactionModel>.unmodifiable(
      prependIfNew
          ? <v4.TransactionModel>[item, ...deduped]
          : <v4.TransactionModel>[...deduped, item],
    );
  }
  final int existingIdx = deduped.indexWhere(
    (t) => t.transactionId.trim() == cleanId,
  );
  if (existingIdx >= 0) {
    return List<v4.TransactionModel>.unmodifiable(<v4.TransactionModel>[
      for (int i = 0; i < deduped.length; i++)
        i == existingIdx ? item : deduped[i],
    ]);
  }
  return List<v4.TransactionModel>.unmodifiable(
    prependIfNew
        ? <v4.TransactionModel>[item, ...deduped]
        : <v4.TransactionModel>[...deduped, item],
  );
}
