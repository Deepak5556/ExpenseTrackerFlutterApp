import '../../models/expense_allocation_model.dart';
import '../../models/expense_transaction.dart';
import '../../models/person_model.dart';
import '../../models/repayment_model.dart';
import '../../models/repayment_payment_model.dart';
import '../../models/settlement_model.dart';
import 'transaction_deduplicator.dart';

class SplitAllocationResult {
  const SplitAllocationResult({
    required this.sharesMinorByPersonId,
    this.errorMessage,
  });

  final Map<String, int> sharesMinorByPersonId;
  final String? errorMessage;

  bool get isValid => errorMessage == null;
}

class SharedExpenseShareDetail {
  const SharedExpenseShareDetail({
    required this.transaction,
    required this.payerId,
    required this.personId,
    required this.personName,
    required this.shareMinor,
    required this.paidMinor,
    required this.remainingMinor,
    required this.status,
  });

  final ExpenseTransaction transaction;
  final String payerId;
  final String personId;
  final String personName;
  final int shareMinor;
  final int paidMinor;
  final int remainingMinor;
  final AllocationPaymentStatus status;
}

class PersonLedgerEntry {
  const PersonLedgerEntry({
    required this.transaction,
    required this.personId,
    required this.youPaidForThemMinor,
    required this.theyPaidForYouMinor,
    required this.settledMinor,
    required this.remainingMinor,
    required this.status,
    this.isRepayableIncome = false,
    this.repaymentId = '',
  });

  final ExpenseTransaction transaction;
  final String personId;
  final int youPaidForThemMinor;
  final int theyPaidForYouMinor;
  final int settledMinor;
  final int remainingMinor;
  final AllocationPaymentStatus status;
  final bool isRepayableIncome;
  final String repaymentId;
}

class PersonIncomeEntry {
  const PersonIncomeEntry({
    required this.transaction,
    required this.incomeById,
    required this.incomeByName,
    required this.receivedById,
    required this.receivedByName,
    this.relationshipType = IncomeRelationshipType.ordinary,
    this.relatedSettlementId = '',
  });

  final ExpenseTransaction transaction;
  final String incomeById;
  final String incomeByName;
  final String receivedById;
  final String receivedByName;
  final IncomeRelationshipType relationshipType;
  final String relatedSettlementId;
}

class PersonIncomeSummary {
  const PersonIncomeSummary({
    required this.personId,
    required this.personName,
    required this.totalReceivedFromPersonMinor,
    required this.totalReceivedByPersonMinor,
    required this.linkedSettlementMinor,
    required this.entriesFromPerson,
    required this.entriesReceivedByPerson,
  });

  final String personId;
  final String personName;
  final int totalReceivedFromPersonMinor;
  final int totalReceivedByPersonMinor;
  final int linkedSettlementMinor;
  final List<PersonIncomeEntry> entriesFromPerson;
  final List<PersonIncomeEntry> entriesReceivedByPerson;

  bool get hasAnyActivity =>
      entriesFromPerson.isNotEmpty || entriesReceivedByPerson.isNotEmpty;
}

class PersonBalanceSummary {
  const PersonBalanceSummary({
    required this.personId,
    required this.personName,
    required this.isArchived,
    required this.theyOweYouMinor,
    required this.youOweThemMinor,
    required this.settledMinor,
    required this.youPaidForThemTotalMinor,
    required this.theyPaidForYouTotalMinor,
    required this.sharedExpenseCount,
    required this.entries,
  });

  final String personId;
  final String personName;
  final bool isArchived;
  final int theyOweYouMinor;
  final int youOweThemMinor;
  final int settledMinor;
  final int youPaidForThemTotalMinor;
  final int theyPaidForYouTotalMinor;
  final int sharedExpenseCount;
  final List<PersonLedgerEntry> entries;

  /// Positive = they owe you; Negative = you owe them; Zero = settled.
  int get netBalanceMinor => theyOweYouMinor - youOweThemMinor;
}

class SharingDashboardSummary {
  const SharingDashboardSummary({
    required this.totalYouOweMinor,
    required this.totalOthersOweYouMinor,
    required this.totalSettledMinor,
    required this.personSummaries,
    required this.sharesByTransactionId,
  });

  final int totalYouOweMinor;
  final int totalOthersOweYouMinor;
  final int totalSettledMinor;
  final List<PersonBalanceSummary> personSummaries;
  final Map<String, List<SharedExpenseShareDetail>> sharesByTransactionId;

  /// Positive = overall to receive; Negative = overall you owe.
  int get netBalanceMinor => totalOthersOweYouMinor - totalYouOweMinor;

  PersonBalanceSummary? summaryForPerson(String personId) {
    for (final PersonBalanceSummary item in personSummaries) {
      if (item.personId == personId) return item;
    }
    return null;
  }
}

/// Pure, integer-minor-unit accounting engine for split expenses & settlements.
abstract final class SharingCalculator {
  /// Splits [totalMinor] across [beneficiaryIds] with deterministic integer-unit
  /// rounding so the returned allocations always sum exactly to [totalMinor].
  static SplitAllocationResult computeSplitAllocations({
    required int totalMinor,
    required List<String> beneficiaryIds,
    required SplitMethod method,
    Map<String, int> customAmountsMinor = const <String, int>{},
    Map<String, double> percentages = const <String, double>{},
  }) {
    final List<String> ids = beneficiaryIds
        .map((String id) => id.trim())
        .where((String id) => id.isNotEmpty)
        .toSet()
        .toList(growable: false);

    if (totalMinor <= 0) {
      return const SplitAllocationResult(
        sharesMinorByPersonId: <String, int>{},
        errorMessage: 'Total expense amount must be greater than zero.',
      );
    }
    if (ids.isEmpty) {
      return const SplitAllocationResult(
        sharesMinorByPersonId: <String, int>{},
        errorMessage: 'Select at least one person for Paid For.',
      );
    }

    switch (method) {
      case SplitMethod.equally:
        final int base = totalMinor ~/ ids.length;
        final int remainder = totalMinor % ids.length;
        final Map<String, int> result = <String, int>{};
        for (int i = 0; i < ids.length; i++) {
          result[ids[i]] = base + (i < remainder ? 1 : 0);
        }
        return SplitAllocationResult(sharesMinorByPersonId: result);

      case SplitMethod.custom:
        final Map<String, int> result = <String, int>{};
        int sum = 0;
        for (final String id in ids) {
          final int val = customAmountsMinor[id] ?? 0;
          if (val < 0) {
            return const SplitAllocationResult(
              sharesMinorByPersonId: <String, int>{},
              errorMessage: 'Split amounts cannot be negative.',
            );
          }
          result[id] = val;
          sum += val;
        }
        if (sum != totalMinor) {
          return SplitAllocationResult(
            sharesMinorByPersonId: result,
            errorMessage: 'Custom split amounts must equal total expense.',
          );
        }
        return SplitAllocationResult(sharesMinorByPersonId: result);

      case SplitMethod.percentage:
        // Scale percentages to integer 0.0001% units (100% == 1,000,000) so
        // binary floating-point inaccuracy cannot lose or duplicate minor units.
        const int scale = 10000;
        const int hundredPctScaled = 100 * scale;
        const int toleranceScaled = 100; // 0.01%
        final List<int> pctUnits = <int>[];
        int pctUnitsSum = 0;
        for (final String id in ids) {
          final double pct = percentages[id] ?? 0;
          if (!pct.isFinite || pct < 0 || pct > 100) {
            return const SplitAllocationResult(
              sharesMinorByPersonId: <String, int>{},
              errorMessage: 'Percentages must be between 0% and 100%.',
            );
          }
          final int scaled = (pct * scale).round();
          pctUnits.add(scaled);
          pctUnitsSum += scaled;
        }
        if ((pctUnitsSum - hundredPctScaled).abs() > toleranceScaled ||
            pctUnitsSum <= 0) {
          return const SplitAllocationResult(
            sharesMinorByPersonId: <String, int>{},
            errorMessage: 'Split percentages must sum to 100%.',
          );
        }

        // Largest-remainder (Hamilton) distribution in BigInt minor units so
        // every participant stays within <1 minor unit of exact proportional
        // share and the sum always equals totalMinor.
        final BigInt totalBig = BigInt.from(totalMinor);
        final BigInt denom = BigInt.from(pctUnitsSum);
        final Map<String, int> result = <String, int>{};
        final List<({int index, String id, BigInt remainder})> remainders =
            <({int index, String id, BigInt remainder})>[];
        int assigned = 0;

        for (int i = 0; i < ids.length; i++) {
          final BigInt numerator = totalBig * BigInt.from(pctUnits[i]);
          final int baseShare = (numerator ~/ denom).toInt();
          final BigInt rem = numerator % denom;
          result[ids[i]] = baseShare;
          assigned += baseShare;
          if (pctUnits[i] > 0) {
            remainders.add((index: i, id: ids[i], remainder: rem));
          }
        }

        int delta = totalMinor - assigned;
        if (delta > 0 && remainders.isNotEmpty) {
          remainders.sort((a, b) {
            final int remCmp = b.remainder.compareTo(a.remainder);
            if (remCmp != 0) return remCmp;
            return a.index.compareTo(b.index);
          });
          int cursor = 0;
          while (delta > 0) {
            final String targetId =
                remainders[cursor % remainders.length].id;
            result[targetId] = (result[targetId] ?? 0) + 1;
            delta--;
            cursor++;
          }
        }
        return SplitAllocationResult(sharesMinorByPersonId: result);
    }
  }

  /// Resolves a person display string (`"Me"` or `"Adithyan"`) cleanly into an
  /// authoritative person ID without conflating distinct contacts.
  static String resolvePersonIdFromName({
    required String rawName,
    required List<PersonModel> people,
  }) {
    final String clean = rawName.trim();
    if (clean.isEmpty || clean.toLowerCase() == 'me') {
      return PersonModel.selfId;
    }
    final String lower = clean.toLowerCase();
    for (final PersonModel p in people) {
      if (p.name.trim().toLowerCase() == lower) {
        return p.id;
      }
    }
    final String slug = lower
        .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
        .replaceAll(RegExp(r'^-|-$'), '');
    return 'legacy-${slug.isEmpty ? clean.hashCode.abs() : slug}';
  }

  /// Resolves a display name from a person ID, falling back cleanly if the
  /// person was deleted/archived or came from legacy name-only storage.
  static String displayNameForId({
    required String personId,
    required List<PersonModel> people,
    String? fallbackName,
  }) {
    if (personId.isEmpty || personId == PersonModel.selfId) {
      return PersonModel.selfName;
    }
    for (final PersonModel p in people) {
      if (p.id == personId) return p.name;
    }
    final String fallback = (fallbackName ?? '').trim();
    if (fallback.isNotEmpty) return fallback;
    if (personId.startsWith('legacy-')) {
      final String tail = personId
          .substring('legacy-'.length)
          .replaceAll('-', ' ');
      if (tail.isNotEmpty) {
        return tail[0].toUpperCase() + tail.substring(1);
      }
    }
    return 'Unknown person';
  }

  /// Computes authoritative per-person and overall balances from deduplicated
  /// expense transactions, explicit allocations, settlement records, and
  /// repayable income obligations (integrated directly into You Owe).
  static SharingDashboardSummary calculateBalances({
    required List<ExpenseTransaction> transactions,
    required List<ExpenseAllocationModel> allocations,
    required List<SettlementModel> settlements,
    required List<PersonModel> people,
    List<RepaymentModel> repayments = const <RepaymentModel>[],
    List<RepaymentPaymentModel> repaymentPayments =
        const <RepaymentPaymentModel>[],
  }) {
    final Map<String, PersonModel> peopleById = <String, PersonModel>{
      for (final PersonModel p in people)
        if (p.id.trim().isNotEmpty) p.id.trim(): p,
    };

    final List<ExpenseTransaction> dedupedAllTx =
        deduplicateExpenseTransactions(transactions);
    final Map<String, ExpenseTransaction> txById = <String, ExpenseTransaction>{
      for (final ExpenseTransaction t in dedupedAllTx)
        if (t.id.trim().isNotEmpty) t.id.trim(): t,
    };

    // Deduplicate expenses & index allocations/settlements.
    final List<ExpenseTransaction> expenses =
        dedupedAllTx
            .where((ExpenseTransaction t) => t.type == TransactionType.expense)
            .toList(growable: false)
          ..sort(
            (ExpenseTransaction a, ExpenseTransaction b) =>
                a.occurredAt.compareTo(b.occurredAt),
          );

    // Deduplicate repayments & repayment payments cleanly (avoid double-counting).
    final List<RepaymentPaymentModel> dedupedRepaymentPayments =
        <RepaymentPaymentModel>[];
    final Set<String> seenRepayPaymentIds = <String>{};
    for (final RepaymentPaymentModel p in repaymentPayments) {
      final String pid = p.repaymentPaymentId.trim();
      if (pid.isEmpty || !seenRepayPaymentIds.add(pid)) continue;
      dedupedRepaymentPayments.add(p);
    }

    final Map<String, List<RepaymentPaymentModel>> paymentsByRepaymentId =
        <String, List<RepaymentPaymentModel>>{};
    for (final RepaymentPaymentModel p in dedupedRepaymentPayments) {
      paymentsByRepaymentId
          .putIfAbsent(p.repaymentId.trim(), () => <RepaymentPaymentModel>[])
          .add(p);
    }

    final List<RepaymentModel> dedupedRepayments = <RepaymentModel>[];
    final Set<String> seenRepaymentIds = <String>{};
    final Set<String> coveredIncomeTxIds = <String>{};
    for (final RepaymentModel r in repayments) {
      final String rid = r.repaymentId.trim();
      final String personId = r.personId.trim();
      if (rid.isEmpty ||
          personId.isEmpty ||
          personId == PersonModel.selfId ||
          !seenRepaymentIds.add(rid)) {
        continue;
      }
      dedupedRepayments.add(r);
      final String srcId = r.sourceIncomeTransactionId.trim();
      if (srcId.isNotEmpty) {
        coveredIncomeTxIds.add(srcId);
      }
    }

    // Fallback: include any repayable income transaction lacking a RepaymentModel row.
    for (final ExpenseTransaction tx in dedupedAllTx) {
      if (tx.type != TransactionType.income ||
          tx.incomeRelationshipType != IncomeRelationshipType.repayable) {
        continue;
      }
      final String txId = tx.id.trim();
      if (txId.isEmpty || coveredIncomeTxIds.contains(txId)) continue;
      final String candidatePid =
          tx.incomeById.trim().isNotEmpty &&
              tx.incomeById.trim() != PersonModel.selfId
          ? tx.incomeById.trim()
          : (tx.receivedById.trim().isNotEmpty &&
                    tx.receivedById.trim() != PersonModel.selfId
                ? tx.receivedById.trim()
                : '');
      if (candidatePid.isEmpty) continue;
      final String fallbackRid = 'rep-$txId';
      if (!seenRepaymentIds.add(fallbackRid)) continue;
      coveredIncomeTxIds.add(txId);
      dedupedRepayments.add(
        RepaymentModel(
          repaymentId: fallbackRid,
          sourceIncomeTransactionId: txId,
          personId: candidatePid,
          originalAmountMinor: tx.amountMinor,
          returnedAmountMinor: 0,
          remainingAmountMinor: tx.amountMinor,
          status: RepaymentStatus.pending,
          createdAt: tx.occurredAt.toUtc().toIso8601String(),
          updatedAt: tx.updatedAt.isNotEmpty
              ? tx.updatedAt
              : tx.occurredAt.toUtc().toIso8601String(),
        ),
      );
    }

    final Map<String, List<RepaymentModel>> repaymentsByPerson =
        <String, List<RepaymentModel>>{};
    for (final RepaymentModel r in dedupedRepayments) {
      repaymentsByPerson
          .putIfAbsent(r.personId.trim(), () => <RepaymentModel>[])
          .add(r);
    }

    final Map<String, List<ExpenseAllocationModel>> allocationsByTx =
        <String, List<ExpenseAllocationModel>>{};
    final Set<String> seenAllocIds = <String>{};
    for (final ExpenseAllocationModel alloc in allocations) {
      if (alloc.allocationId.trim().isEmpty ||
          !seenAllocIds.add(alloc.allocationId.trim())) {
        continue;
      }
      allocationsByTx
          .putIfAbsent(alloc.transactionId, () => <ExpenseAllocationModel>[])
          .add(alloc);
    }

    final List<SettlementModel> dedupedSettlements = <SettlementModel>[];
    final Set<String> seenSettlementIds = <String>{};
    for (final SettlementModel s in settlements) {
      if (s.settlementId.trim().isEmpty ||
          !seenSettlementIds.add(s.settlementId.trim())) {
        continue;
      }
      dedupedSettlements.add(s);
    }
    dedupedSettlements.sort(
      (SettlementModel a, SettlementModel b) =>
          a.settlementDate.compareTo(b.settlementDate),
    );

    // Track fallback names seen on transactions for archived/legacy contacts.
    final Map<String, String> discoveredNamesById = <String, String>{};
    for (final PersonModel p in peopleById.values) {
      discoveredNamesById[p.id] = p.name;
    }

    // Track unapplied directional credit pool per person (after linked tx match).
    final Map<String, List<_RawShareItem>> rawReceivableItemsByPerson =
        <String, List<_RawShareItem>>{};
    final Map<String, List<_RawShareItem>> rawPayableItemsByPerson =
        <String, List<_RawShareItem>>{};
    final Map<String, List<_RawShareItem>> allRawSharesByTx =
        <String, List<_RawShareItem>>{};

    for (final ExpenseTransaction tx in expenses) {
      final String payerId = tx.paidById.trim().isNotEmpty
          ? tx.paidById.trim()
          : resolvePersonIdFromName(rawName: tx.paidBy, people: people);
      if (payerId != PersonModel.selfId && tx.paidBy.trim().isNotEmpty) {
        discoveredNamesById.putIfAbsent(payerId, () => tx.paidBy.trim());
      }

      final List<ExpenseAllocationModel>? explicit = allocationsByTx[tx.id];
      final List<_RawShareItem> txShares = <_RawShareItem>[];

      if (explicit != null && explicit.isNotEmpty) {
        for (final ExpenseAllocationModel alloc in explicit) {
          final String pid = alloc.personId.trim();
          if (pid.isEmpty) continue;
          final int safeShare = alloc.shareMinor < 0 ? 0 : alloc.shareMinor;
          final _RawShareItem item = _RawShareItem(
            transaction: tx,
            payerId: payerId,
            personId: pid,
            shareMinor: safeShare,
            explicitPaidMinor: alloc.paidMinor.clamp(0, safeShare),
          );
          txShares.add(item);
        }
      } else {
        // Derive allocations safely from tx.paidForIds / legacy tx.paidFor names.
        final List<String> beneficiaryIds = tx.paidForIds.isNotEmpty
            ? tx.paidForIds
            : _deriveLegacyBeneficiaryIds(
                paidFor: tx.paidFor,
                people: people,
                discoveredNames: discoveredNamesById,
              );
        final SplitAllocationResult split = computeSplitAllocations(
          totalMinor: tx.amountMinor,
          beneficiaryIds: beneficiaryIds,
          method: SplitMethod.equally,
        );
        for (final MapEntry<String, int> e
            in split.sharesMinorByPersonId.entries) {
          txShares.add(
            _RawShareItem(
              transaction: tx,
              payerId: payerId,
              personId: e.key,
              shareMinor: e.value,
              explicitPaidMinor: 0,
            ),
          );
        }
      }

      allRawSharesByTx[tx.id] = txShares;

      // Index interpersonal obligations:
      // 1) You paid (`payerId == 'me'`) -> each non-self beneficiary owes you.
      // 2) Someone else paid (`payerId != 'me'`) -> if `'me'` is a beneficiary, you owe `payerId`.
      if (payerId == PersonModel.selfId) {
        for (final _RawShareItem item in txShares) {
          if (item.personId == PersonModel.selfId || item.shareMinor <= 0) {
            continue;
          }
          rawReceivableItemsByPerson
              .putIfAbsent(item.personId, () => <_RawShareItem>[])
              .add(item);
        }
      } else {
        for (final _RawShareItem item in txShares) {
          if (item.personId == PersonModel.selfId && item.shareMinor > 0) {
            rawPayableItemsByPerson
                .putIfAbsent(payerId, () => <_RawShareItem>[])
                .add(item);
          }
        }
      }
    }

    // Track per-person total settled & apply linked + FIFO settlements cleanly.
    final Map<String, int> settledByPerson = <String, int>{};

    void applySettlements({
      required String personId,
      required SettlementDirection direction,
      required List<_RawShareItem> items,
    }) {
      if (items.isEmpty) return;

      // Start each item with its persisted allocation.paidMinor (capped to shareMinor).
      for (final _RawShareItem item in items) {
        item.appliedPaidMinor = item.explicitPaidMinor;
      }

      final List<SettlementModel> matching = dedupedSettlements
          .where(
            (SettlementModel s) =>
                s.personId == personId && s.direction == direction,
          )
          .toList(growable: false);

      int totalPersonDirectionSettled = 0;

      // 1) Apply transaction-linked settlements directly to their matching expense.
      final List<SettlementModel> unlinked = <SettlementModel>[];
      for (final SettlementModel s in matching) {
        totalPersonDirectionSettled += s.amountMinor;
        if (s.relatedTransactionId.trim().isNotEmpty) {
          final _RawShareItem? target = items
              .where(
                (_RawShareItem i) =>
                    i.transaction.id == s.relatedTransactionId.trim(),
              )
              .firstOrNull;
          if (target != null) {
            final int headRoom = target.shareMinor - target.appliedPaidMinor;
            if (headRoom > 0) {
              final int credit = s.amountMinor <= headRoom
                  ? s.amountMinor
                  : headRoom;
              target.appliedPaidMinor += credit;
            }
          } else {
            unlinked.add(s);
          }
        } else {
          unlinked.add(s);
        }
      }

      // 2) Apply unlinked general settlements FIFO across oldest remaining items.
      for (final SettlementModel s in unlinked) {
        int remainingToApply = s.amountMinor;
        for (final _RawShareItem item in items) {
          if (remainingToApply <= 0) break;
          final int owed = item.shareMinor - item.appliedPaidMinor;
          if (owed <= 0) continue;
          final int credit = remainingToApply <= owed ? remainingToApply : owed;
          item.appliedPaidMinor += credit;
          remainingToApply -= credit;
        }
      }

      // Also count any explicit allocation paidMinor not represented in SettlementModel.
      int itemPaidSum = 0;
      for (final _RawShareItem item in items) {
        itemPaidSum += item.appliedPaidMinor;
      }
      final int recordedSettled = totalPersonDirectionSettled > itemPaidSum
          ? totalPersonDirectionSettled
          : itemPaidSum;
      settledByPerson.update(
        personId,
        (int v) => v + recordedSettled,
        ifAbsent: () => recordedSettled,
      );
    }

    // Collect every person ID referenced across people, obligations, repayments, and settlements.
    final Set<String> involvedPersonIds = <String>{
      for (final PersonModel p in peopleById.values)
        if (!p.isSelf) p.id,
      ...rawReceivableItemsByPerson.keys,
      ...rawPayableItemsByPerson.keys,
      ...repaymentsByPerson.keys,
      for (final SettlementModel s in dedupedSettlements)
        if (s.personId != PersonModel.selfId) s.personId,
    };

    for (final String pid in involvedPersonIds) {
      applySettlements(
        personId: pid,
        direction: SettlementDirection.personPaidYou,
        items: rawReceivableItemsByPerson[pid] ?? const <_RawShareItem>[],
      );
      applySettlements(
        personId: pid,
        direction: SettlementDirection.youPaidPerson,
        items: rawPayableItemsByPerson[pid] ?? const <_RawShareItem>[],
      );
    }

    // Build summaries & transaction-detail shares.
    final List<PersonBalanceSummary> personSummaries = <PersonBalanceSummary>[];
    int totalYouOwe = 0;
    int totalOthersOweYou = 0;
    int totalSettled = 0;

    for (final String pid in involvedPersonIds) {
      final PersonModel? person = peopleById[pid];
      final String name = displayNameForId(
        personId: pid,
        people: people,
        fallbackName: discoveredNamesById[pid],
      );
      final bool isArchived = person != null && !person.isActive;

      final List<_RawShareItem> receivables =
          rawReceivableItemsByPerson[pid] ?? const <_RawShareItem>[];
      final List<_RawShareItem> payables =
          rawPayableItemsByPerson[pid] ?? const <_RawShareItem>[];

      int youPaidForThemTotal = 0;
      int theyOweYouRemaining = 0;
      for (final _RawShareItem r in receivables) {
        youPaidForThemTotal += r.shareMinor;
        theyOweYouRemaining += r.remainingMinor;
      }

      int theyPaidForYouTotal = 0;
      int youOweThemRemaining = 0;
      for (final _RawShareItem p in payables) {
        theyPaidForYouTotal += p.shareMinor;
        youOweThemRemaining += p.remainingMinor;
      }

      // Include any standalone settlements without shared tx (if user deleted/edited old tx) safely.
      int settled = settledByPerson[pid] ?? 0;
      if (settled == 0) {
        for (final SettlementModel s in dedupedSettlements) {
          if (s.personId == pid) settled += s.amountMinor;
        }
      }

      final List<RepaymentModel> personReps =
          repaymentsByPerson[pid] ?? const <RepaymentModel>[];
      final List<PersonLedgerEntry> repaymentEntries = <PersonLedgerEntry>[];
      for (final RepaymentModel r in personReps) {
        final List<RepaymentPaymentModel> rPays =
            paymentsByRepaymentId[r.repaymentId.trim()] ??
            const <RepaymentPaymentModel>[];
        final int returnedMinor =
            (rPays.isNotEmpty
                    ? rPays.fold<int>(
                        0,
                        (int s, RepaymentPaymentModel p) =>
                            s + p.paymentAmountMinor,
                      )
                    : r.returnedAmountMinor)
                .clamp(0, r.originalAmountMinor);
        final int remainingRepMinor = (r.originalAmountMinor - returnedMinor)
            .clamp(0, r.originalAmountMinor);
        theyPaidForYouTotal += r.originalAmountMinor;
        youOweThemRemaining += remainingRepMinor;
        settled += returnedMinor;

        final ExpenseTransaction sourceTx =
            txById[r.sourceIncomeTransactionId.trim()] ??
            ExpenseTransaction(
              id: r.sourceIncomeTransactionId,
              type: TransactionType.income,
              title: 'Repayable income from $name',
              amountMinor: r.originalAmountMinor,
              categoryId: 'other-income',
              categoryName: 'Income',
              occurredAt:
                  DateTime.tryParse(r.createdAt)?.toLocal() ?? DateTime.now(),
              incomeFrom: name,
              incomeById: pid,
              receivedById: PersonModel.selfId,
              incomeRelationshipType: IncomeRelationshipType.repayable,
            );

        final AllocationPaymentStatus repAllocStatus = remainingRepMinor <= 0
            ? AllocationPaymentStatus.paid
            : returnedMinor > 0
            ? AllocationPaymentStatus.partiallyPaid
            : AllocationPaymentStatus.pending;

        repaymentEntries.add(
          PersonLedgerEntry(
            transaction: sourceTx,
            personId: pid,
            youPaidForThemMinor: 0,
            theyPaidForYouMinor: r.originalAmountMinor,
            settledMinor: returnedMinor,
            remainingMinor: remainingRepMinor,
            status: repAllocStatus,
            isRepayableIncome: true,
            repaymentId: r.repaymentId,
          ),
        );
      }

      final List<PersonLedgerEntry> entries =
          <PersonLedgerEntry>[
            for (final _RawShareItem r in receivables)
              PersonLedgerEntry(
                transaction: r.transaction,
                personId: pid,
                youPaidForThemMinor: r.shareMinor,
                theyPaidForYouMinor: 0,
                settledMinor: r.appliedPaidMinor,
                remainingMinor: r.remainingMinor,
                status: r.status,
              ),
            for (final _RawShareItem p in payables)
              PersonLedgerEntry(
                transaction: p.transaction,
                personId: pid,
                youPaidForThemMinor: 0,
                theyPaidForYouMinor: p.shareMinor,
                settledMinor: p.appliedPaidMinor,
                remainingMinor: p.remainingMinor,
                status: p.status,
              ),
            ...repaymentEntries,
          ]..sort(
            (PersonLedgerEntry a, PersonLedgerEntry b) =>
                b.transaction.occurredAt.compareTo(a.transaction.occurredAt),
          );

      totalOthersOweYou += theyOweYouRemaining;
      totalYouOwe += youOweThemRemaining;
      totalSettled += settled;

      personSummaries.add(
        PersonBalanceSummary(
          personId: pid,
          personName: name,
          isArchived: isArchived,
          theyOweYouMinor: theyOweYouRemaining,
          youOweThemMinor: youOweThemRemaining,
          settledMinor: settled,
          youPaidForThemTotalMinor: youPaidForThemTotal,
          theyPaidForYouTotalMinor: theyPaidForYouTotal,
          sharedExpenseCount: entries
              .map((PersonLedgerEntry e) => e.transaction.id)
              .toSet()
              .length,
          entries: entries,
        ),
      );
    }

    personSummaries.sort((PersonBalanceSummary a, PersonBalanceSummary b) {
      final int absA = a.theyOweYouMinor + a.youOweThemMinor;
      final int absB = b.theyOweYouMinor + b.youOweThemMinor;
      final int byOutstanding = absB.compareTo(absA);
      if (byOutstanding != 0) return byOutstanding;
      return a.personName.toLowerCase().compareTo(b.personName.toLowerCase());
    });

    final Map<String, List<SharedExpenseShareDetail>> sharesByTxId =
        <String, List<SharedExpenseShareDetail>>{
          for (final MapEntry<String, List<_RawShareItem>> e
              in allRawSharesByTx.entries)
            e.key: e.value
                .map(
                  (_RawShareItem item) => SharedExpenseShareDetail(
                    transaction: item.transaction,
                    payerId: item.payerId,
                    personId: item.personId,
                    personName: displayNameForId(
                      personId: item.personId,
                      people: people,
                      fallbackName: discoveredNamesById[item.personId],
                    ),
                    shareMinor: item.shareMinor,
                    paidMinor: item.payerId == item.personId
                        ? item.shareMinor
                        : item.appliedPaidMinor,
                    remainingMinor: item.payerId == item.personId
                        ? 0
                        : item.remainingMinor,
                    status: item.payerId == item.personId
                        ? AllocationPaymentStatus.paid
                        : item.status,
                  ),
                )
                .toList(growable: false),
        };

    return SharingDashboardSummary(
      totalYouOweMinor: totalYouOwe,
      totalOthersOweYouMinor: totalOthersOweYou,
      totalSettledMinor: totalSettled,
      personSummaries: List<PersonBalanceSummary>.unmodifiable(personSummaries),
      sharesByTransactionId: sharesByTxId,
    );
  }

  static List<String> _deriveLegacyBeneficiaryIds({
    required String paidFor,
    required List<PersonModel> people,
    required Map<String, String> discoveredNames,
  }) {
    final List<String> parts = paidFor
        .split(',')
        .map((String s) => s.trim())
        .where((String s) => s.isNotEmpty)
        .toList(growable: false);
    if (parts.isEmpty) return const <String>[PersonModel.selfId];
    final List<String> ids = <String>[];
    for (final String name in parts) {
      final String pid = resolvePersonIdFromName(rawName: name, people: people);
      if (pid != PersonModel.selfId) {
        discoveredNames.putIfAbsent(pid, () => name);
      }
      if (!ids.contains(pid)) ids.add(pid);
    }
    return ids.isEmpty ? const <String>[PersonModel.selfId] : ids;
  }

  /// Computes person-wise Income entries strictly separate from expense split
  /// balances. Only links records that explicitly store an `income_by_person_id`
  /// or `received_by_person_id`, never inventing people for legacy rows.
  static PersonIncomeSummary calculatePersonIncome({
    required List<ExpenseTransaction> transactions,
    required List<PersonModel> people,
    required String personId,
  }) {
    final String cleanTarget = personId.trim();
    final String targetName = displayNameForId(
      personId: cleanTarget,
      people: people,
    );
    final List<ExpenseTransaction> incomeTxs =
        deduplicateExpenseTransactions(transactions)
            .where((ExpenseTransaction t) => t.type == TransactionType.income)
            .toList(growable: false)
          ..sort(
            (ExpenseTransaction a, ExpenseTransaction b) =>
                b.occurredAt.compareTo(a.occurredAt),
          );

    final List<PersonIncomeEntry> fromPerson = <PersonIncomeEntry>[];
    final List<PersonIncomeEntry> receivedByPerson = <PersonIncomeEntry>[];
    int totalFrom = 0;
    int totalReceivedBy = 0;
    int linkedSettlementTotal = 0;

    for (final ExpenseTransaction tx in incomeTxs) {
      final String incById = tx.incomeById.trim();
      final String recById = tx.receivedById.trim().isNotEmpty
          ? tx.receivedById.trim()
          : PersonModel.selfId;

      if (cleanTarget.isEmpty) continue;
      final bool isFromMatch = incById == cleanTarget;
      final bool isReceivedMatch = recById == cleanTarget;
      if (!isFromMatch && !isReceivedMatch) continue;

      final PersonIncomeEntry entry = PersonIncomeEntry(
        transaction: tx,
        incomeById: incById,
        incomeByName: incById.isEmpty
            ? (tx.incomeFrom.trim().isNotEmpty
                  ? tx.incomeFrom.trim()
                  : 'Unspecified')
            : displayNameForId(
                personId: incById,
                people: people,
                fallbackName: tx.incomeFrom,
              ),
        receivedById: recById,
        receivedByName: displayNameForId(personId: recById, people: people),
        relationshipType: tx.incomeRelationshipType,
        relatedSettlementId: tx.relatedSettlementId,
      );
      if (tx.incomeRelationshipType ==
          IncomeRelationshipType.settlementRepayment) {
        linkedSettlementTotal += tx.amountMinor;
      }
      if (isFromMatch) {
        totalFrom += tx.amountMinor;
        fromPerson.add(entry);
      }
      if (isReceivedMatch && recById != PersonModel.selfId) {
        totalReceivedBy += tx.amountMinor;
        receivedByPerson.add(entry);
      } else if (isReceivedMatch && cleanTarget == PersonModel.selfId) {
        totalReceivedBy += tx.amountMinor;
        receivedByPerson.add(entry);
      }
    }

    return PersonIncomeSummary(
      personId: cleanTarget,
      personName: targetName,
      totalReceivedFromPersonMinor: totalFrom,
      totalReceivedByPersonMinor: totalReceivedBy,
      linkedSettlementMinor: linkedSettlementTotal,
      entriesFromPerson: fromPerson,
      entriesReceivedByPerson: receivedByPerson,
    );
  }

  static PersonRepaymentSummary summarizePersonRepayments({
    required String personId,
    required List<PersonModel> people,
    required List<RepaymentModel> repayments,
    required List<RepaymentPaymentModel> payments,
  }) {
    final String cleanId = personId.trim();
    final String name = displayNameForId(personId: cleanId, people: people);
    final List<RepaymentModel> list =
        repayments
            .where((RepaymentModel r) => r.personId.trim() == cleanId)
            .toList(growable: false)
          ..sort(
            (RepaymentModel a, RepaymentModel b) =>
                b.createdAt.compareTo(a.createdAt),
          );
    final List<RepaymentPaymentModel> payList =
        payments
            .where((RepaymentPaymentModel p) => p.personId.trim() == cleanId)
            .toList(growable: false)
          ..sort(
            (RepaymentPaymentModel a, RepaymentPaymentModel b) =>
                b.paymentDate.compareTo(a.paymentDate),
          );

    int pendingRemaining = 0;
    int partialRemaining = 0;
    int totalReturned = 0;
    int totalOriginal = 0;

    for (final RepaymentModel r in list) {
      totalOriginal += r.originalAmountMinor;
      totalReturned += r.returnedAmountMinor;
      switch (r.status) {
        case RepaymentStatus.pending:
          pendingRemaining += r.remainingAmountMinor;
          break;
        case RepaymentStatus.partiallyPaid:
          partialRemaining += r.remainingAmountMinor;
          break;
        case RepaymentStatus.paid:
          break;
      }
    }

    return PersonRepaymentSummary(
      personId: cleanId,
      personName: name,
      totalOriginalMinor: totalOriginal,
      totalReturnedMinor: totalReturned,
      totalPendingRemainingMinor: pendingRemaining,
      totalPartiallyPaidRemainingMinor: partialRemaining,
      repayments: list,
      payments: payList,
    );
  }
}

class PersonRepaymentSummary {
  const PersonRepaymentSummary({
    required this.personId,
    required this.personName,
    required this.totalOriginalMinor,
    required this.totalReturnedMinor,
    required this.totalPendingRemainingMinor,
    required this.totalPartiallyPaidRemainingMinor,
    required this.repayments,
    required this.payments,
  });

  final String personId;
  final String personName;
  final int totalOriginalMinor;
  final int totalReturnedMinor;
  final int totalPendingRemainingMinor;
  final int totalPartiallyPaidRemainingMinor;
  final List<RepaymentModel> repayments;
  final List<RepaymentPaymentModel> payments;

  int get totalRemainingMinor =>
      totalPendingRemainingMinor + totalPartiallyPaidRemainingMinor;
  bool get hasAnyActivity => repayments.isNotEmpty || payments.isNotEmpty;
}

class _RawShareItem {
  _RawShareItem({
    required this.transaction,
    required this.payerId,
    required this.personId,
    required this.shareMinor,
    required this.explicitPaidMinor,
  });

  final ExpenseTransaction transaction;
  final String payerId;
  final String personId;
  final int shareMinor;
  final int explicitPaidMinor;
  int appliedPaidMinor = 0;

  int get remainingMinor =>
      (shareMinor - appliedPaidMinor).clamp(0, shareMinor);

  AllocationPaymentStatus get status {
    if (shareMinor <= 0 || appliedPaidMinor >= shareMinor) {
      return AllocationPaymentStatus.paid;
    }
    if (appliedPaidMinor > 0) {
      return AllocationPaymentStatus.partiallyPaid;
    }
    return AllocationPaymentStatus.pending;
  }
}
