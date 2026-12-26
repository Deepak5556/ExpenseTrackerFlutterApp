import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_design_tokens.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/utils/date_formatters.dart';
import '../../../core/utils/finance_calculator.dart';
import '../../../core/utils/money_formatter.dart';
import '../../../core/utils/text_capitalizer.dart';
import '../../../core/widgets/common_ui.dart';
import '../../../core/widgets/design_system_widgets.dart';
import '../../../models/expense_transaction.dart';
import '../../data/expense_data_provider.dart';

enum PaidByForSort {
  highestAmount,
  lowestAmount,
  mostTransactions,
  nameAsc;

  String get label => switch (this) {
    PaidByForSort.highestAmount => 'Highest Amount',
    PaidByForSort.lowestAmount => 'Lowest Amount',
    PaidByForSort.mostTransactions => 'Most Transactions',
    PaidByForSort.nameAsc => 'Name A–Z',
  };
}

/// Complete searchable, sortable, date-filterable Paid By / Paid For screen
/// with lazy list rendering and on-demand per-person transaction drill-down.
class PaidByForDetailScreen extends ConsumerStatefulWidget {
  const PaidByForDetailScreen({
    required this.isPaidBy,
    this.initialFilter = PaidByForFilter.allTime,
    super.key,
  });

  final bool isPaidBy;
  final PaidByForFilter initialFilter;

  @override
  ConsumerState<PaidByForDetailScreen> createState() =>
      _PaidByForDetailScreenState();
}

class _PaidByForDetailScreenState extends ConsumerState<PaidByForDetailScreen> {
  final TextEditingController _searchController = TextEditingController();
  late PaidByForFilter _filter;
  DateTimeRange? _customRange;
  PaidByForSort _sort = PaidByForSort.highestAmount;
  String _query = '';

  @override
  void initState() {
    super.initState();
    _filter = widget.initialFilter;
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _selectFilter(PaidByForFilter next) async {
    if (next == PaidByForFilter.customRange) {
      final DateTime now = DateTime.now();
      final DateTimeRange? picked = await showDateRangePicker(
        context: context,
        firstDate: DateTime(2000),
        lastDate: DateTime(now.year + 5, 12, 31),
        initialDateRange:
            _customRange ??
            DateTimeRange(
              start: DateTime(now.year, now.month, 1),
              end: DateTime(now.year, now.month, now.day),
            ),
      );
      if (picked != null && mounted) {
        setState(() {
          _customRange = picked;
          _filter = PaidByForFilter.customRange;
        });
      }
      return;
    }
    setState(() => _filter = next);
  }

  String _filterLabel(PaidByForFilter f) => switch (f) {
    PaidByForFilter.allTime => 'All time',
    PaidByForFilter.currentMonth => 'Current month',
    PaidByForFilter.previousMonth => 'Previous month',
    PaidByForFilter.customRange =>
      _customRange == null
          ? 'Custom'
          : '${formatDate(_customRange!.start)} – ${formatDate(_customRange!.end)}',
  };

  void _openPersonTransactions({
    required BuildContext context,
    required String personName,
    required List<ExpenseTransaction> matchingPeriodTxs,
    required String currency,
  }) {
    final String target = personName.trim().toLowerCase();
    final List<ExpenseTransaction> items =
        matchingPeriodTxs
            .where((ExpenseTransaction tx) {
              final String raw = widget.isPaidBy ? tx.paidBy : tx.paidFor;
              final String normalized = raw.trim().isEmpty
                  ? 'me'
                  : raw.trim().toLowerCase();
              return normalized == target;
            })
            .toList(growable: false)
          ..sort(
            (ExpenseTransaction a, ExpenseTransaction b) =>
                b.occurredAt.compareTo(a.occurredAt),
          );

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: context.appColors.pageBackground,
      builder: (_) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.65,
        minChildSize: 0.4,
        maxChildSize: 0.9,
        builder: (BuildContext sheetContext, ScrollController controller) => Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.x4,
            0,
            AppSpacing.x4,
            AppSpacing.x4,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                widget.isPaidBy
                    ? 'Paid by $personName'
                    : 'Paid for $personName',
                style: Theme.of(sheetContext).textTheme.titleLarge
                    ?.copyWith(fontWeight: FontWeight.w700),
              ),
              Text(
                '${items.length} transaction${items.length == 1 ? '' : 's'} in selected period',
                style: Theme.of(sheetContext).textTheme.bodySmall
                    ?.copyWith(color: sheetContext.appColors.textSecondary),
              ),
              const SizedBox(height: AppSpacing.x3),
              Expanded(
                child: ListView.separated(
                  controller: controller,
                  itemCount: items.length,
                  separatorBuilder: (_, _) =>
                      Divider(height: 1, color: sheetContext.appColors.divider),
                  itemBuilder: (BuildContext ctx, int idx) {
                    final ExpenseTransaction tx = items[idx];
                    return ListTile(
                      contentPadding: EdgeInsets.zero,
                      onTap: () {
                        Navigator.pop(sheetContext);
                        GoRouter.maybeOf(context)
                            ?.push('/transaction/${tx.id}');
                      },
                      title: Text(
                        tx.title.trim().isEmpty
                            ? TextCapitalizer.label(tx.categoryName)
                            : TextCapitalizer.sentenceCase(tx.title),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      subtitle: Text(
                        '${formatDate(tx.occurredAt)} · ${TextCapitalizer.label(tx.categoryName)}',
                      ),
                      trailing: Text(
                        formatMoney(tx.amountMinor, currency: currency),
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ExpenseDataState data = ref.watch(expenseDataProvider);
    final PaidByForSummary summary = FinanceCalculator.paidByForSummary(
      transactions: data.transactions,
      filter: _filter,
      customStart: _customRange?.start,
      customEnd: _customRange?.end,
    );

    final List<PersonSpendTotal> rawRows = widget.isPaidBy
        ? summary.paidByTotals
        : summary.paidForTotals;
    final String q = _query.trim().toLowerCase();
    final List<PersonSpendTotal> filtered =
        rawRows
            .where(
              (PersonSpendTotal r) =>
                  q.isEmpty || r.personName.toLowerCase().contains(q),
            )
            .toList(growable: false)
          ..sort((PersonSpendTotal a, PersonSpendTotal b) {
            return switch (_sort) {
              PaidByForSort.highestAmount => b.totalMinor.compareTo(
                a.totalMinor,
              ),
              PaidByForSort.lowestAmount => a.totalMinor.compareTo(
                b.totalMinor,
              ),
              PaidByForSort.mostTransactions => b.transactionCount.compareTo(
                a.transactionCount,
              ),
              PaidByForSort.nameAsc => a.personName.toLowerCase().compareTo(
                b.personName.toLowerCase(),
              ),
            };
          });

    final int grandTotalMinor = filtered.fold<int>(
      0,
      (int s, PersonSpendTotal r) => s + r.totalMinor,
    );
    final int grandCount = filtered.fold<int>(
      0,
      (int s, PersonSpendTotal r) => s + r.transactionCount,
    );

    return Scaffold(
      backgroundColor: context.appColors.pageBackground,
      appBar: AppBar(
        title: Text(widget.isPaidBy ? 'Paid By Details' : 'Paid For Details'),
      ),
      body: Column(
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.x4,
              AppSpacing.x2,
              AppSpacing.x4,
              AppSpacing.x2,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                SurfaceCard(
                  padding: const EdgeInsets.all(AppSpacing.x3),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: <Widget>[
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            widget.isPaidBy
                                ? 'TOTAL PAID BY PEOPLE'
                                : 'TOTAL PAID FOR PEOPLE',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: context.appColors.labels,
                              letterSpacing: 0.7,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            formatMoney(
                              grandTotalMinor,
                              currency: data.currency,
                            ),
                            style: Theme.of(context).textTheme.titleLarge
                                ?.copyWith(fontWeight: FontWeight.w700),
                          ),
                        ],
                      ),
                      Text(
                        '${filtered.length} ${filtered.length == 1 ? 'person' : 'people'} · $grandCount txns',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: context.appColors.textSecondary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: AppSpacing.x2),
                Row(
                  children: <Widget>[
                    Expanded(
                      flex: 3,
                      child: CommonSearchField(
                        key: const Key('paid-detail-search-field'),
                        controller: _searchController,
                        hintText: 'Search person',
                        onChanged: (String v) => setState(() => _query = v),
                      ),
                    ),
                    const SizedBox(width: AppSpacing.x2),
                    Expanded(
                      flex: 2,
                      child: DropdownButtonFormField<PaidByForSort>(
                        key: const Key('paid-detail-sort-selector'),
                        initialValue: _sort,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Sort',
                          isDense: true,
                        ),
                        items: <DropdownMenuItem<PaidByForSort>>[
                          for (final PaidByForSort s in PaidByForSort.values)
                            DropdownMenuItem<PaidByForSort>(
                              value: s,
                              child: Text(
                                s.label,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                        ],
                        onChanged: (PaidByForSort? val) {
                          if (val != null) setState(() => _sort = val);
                        },
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.x2),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: <Widget>[
                      for (final PaidByForFilter f in PaidByForFilter.values)
                        Padding(
                          padding: const EdgeInsets.only(right: AppSpacing.x2),
                          child: ChoiceChip(
                            key: Key('paid-detail-filter-${f.name}'),
                            label: Text(_filterLabel(f)),
                            selected: _filter == f,
                            onSelected: (_) => _selectFilter(f),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: filtered.isEmpty
                ? const Center(
                    child: EmptyState(
                      icon: AppIcons.people,
                      title: 'No matching people',
                      message: 'Adjust search or date filters to view records.',
                    ),
                  )
                : ListView.separated(
                    padding: const EdgeInsets.fromLTRB(
                      AppSpacing.x4,
                      AppSpacing.x1,
                      AppSpacing.x4,
                      AppSpacing.x6,
                    ),
                    itemCount: filtered.length,
                    separatorBuilder: (_, _) =>
                        const SizedBox(height: AppSpacing.x2),
                    itemBuilder: (BuildContext context, int index) {
                      final PersonSpendTotal row = filtered[index];
                      return SurfaceCard(
                        key: Key('paid-detail-row-${row.personName}'),
                        onTap: () => _openPersonTransactions(
                          context: context,
                          personName: row.personName,
                          matchingPeriodTxs: summary.transactions,
                          currency: data.currency,
                        ),
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.x3,
                          vertical: AppSpacing.x2,
                        ),
                        child: Row(
                          children: <Widget>[
                            CircleAvatar(
                              radius: 18,
                              backgroundColor:
                                  context.appColors.orangePillSurface,
                              child: Text(
                                row.personName.isEmpty
                                    ? 'M'
                                    : row.personName.characters.first
                                          .toUpperCase(),
                                style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  color: context.appColors.orangePillText,
                                ),
                              ),
                            ),
                            const SizedBox(width: AppSpacing.x3),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: <Widget>[
                                  Text(
                                    row.personName,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  Text(
                                    '${row.transactionCount} expense${row.transactionCount == 1 ? '' : 's'}',
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: context.appColors.textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Text(
                              formatMoney(
                                row.totalMinor,
                                currency: data.currency,
                              ),
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(width: 4),
                            Icon(
                              Icons.chevron_right_rounded,
                              size: 18,
                              color: context.appColors.labels,
                            ),
                          ],
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
