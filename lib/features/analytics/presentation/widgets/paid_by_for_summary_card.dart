import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_design_tokens.dart';
import '../../../../core/theme/app_icons.dart';
import '../../../../core/utils/date_formatters.dart';
import '../../../../core/utils/finance_calculator.dart';
import '../../../../core/utils/money_formatter.dart';
import '../../../../core/utils/text_capitalizer.dart';
import '../../../../core/widgets/design_system_widgets.dart';
import '../../../../models/expense_transaction.dart';
import '../paid_by_for_detail_screen.dart';

/// Displays centralized, non-settlement Paid By and Paid For expense totals
/// with period filters and per-person transaction drill-down.
class PaidByForSummaryCard extends StatefulWidget {
  const PaidByForSummaryCard({
    required this.transactions,
    required this.currency,
    this.initialFilter = PaidByForFilter.allTime,
    this.referenceNow,
    super.key,
  });

  final List<ExpenseTransaction> transactions;
  final String currency;
  final PaidByForFilter initialFilter;
  final DateTime? referenceNow;

  @override
  State<PaidByForSummaryCard> createState() => _PaidByForSummaryCardState();
}

class _PaidByForSummaryCardState extends State<PaidByForSummaryCard> {
  late PaidByForFilter _filter;
  DateTimeRange? _customRange;

  @override
  void initState() {
    super.initState();
    _filter = widget.initialFilter;
  }

  Future<void> _selectFilter(PaidByForFilter next) async {
    if (next == PaidByForFilter.customRange) {
      final DateTime now = widget.referenceNow ?? DateTime.now();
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

  void _openPersonDrillDown({
    required BuildContext context,
    required String personName,
    required bool isPaidBy,
    required List<ExpenseTransaction> allMatching,
  }) {
    final String targetKey = personName.trim().toLowerCase();
    final List<ExpenseTransaction> items = allMatching
        .where((ExpenseTransaction tx) {
          final String raw = isPaidBy ? tx.paidBy : tx.paidFor;
          final String normalized = raw.trim().isEmpty
              ? 'me'
              : raw.trim().toLowerCase();
          return normalized == targetKey;
        })
        .toList(growable: false);

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: context.appColors.pageBackground,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(AppRadius.sheet),
        ),
      ),
      builder: (BuildContext ctx) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.65,
        minChildSize: 0.4,
        maxChildSize: 0.9,
        builder: (BuildContext sheetContext, ScrollController scrollController) {
          final String heading = isPaidBy
              ? 'Paid by $personName'
              : 'Paid for $personName';
          return Padding(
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
                  heading,
                  style: Theme.of(sheetContext).textTheme.titleLarge
                      ?.copyWith(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: AppSpacing.x1),
                Text(
                  '${items.length} expense${items.length == 1 ? '' : 's'} in selected period',
                  style: Theme.of(sheetContext).textTheme.bodySmall
                      ?.copyWith(color: sheetContext.appColors.textSecondary),
                ),
                const SizedBox(height: AppSpacing.x3),
                Expanded(
                  child: ListView.separated(
                    controller: scrollController,
                    itemCount: items.length,
                    separatorBuilder: (BuildContext context, int index) =>
                        Divider(height: 1, color: context.appColors.divider),
                    itemBuilder: (BuildContext context, int index) {
                      final AppThemeColors colors = context.appColors;
                      final ExpenseTransaction tx = items[index];
                      final String txPaidBy = tx.paidBy.trim().isEmpty
                          ? 'Me'
                          : tx.paidBy.trim();
                      final String txPaidFor = tx.paidFor.trim().isEmpty
                          ? 'Me'
                          : tx.paidFor.trim();
                      return ListTile(
                        contentPadding: const EdgeInsets.symmetric(
                          vertical: AppSpacing.x1,
                        ),
                        onTap: () {
                          Navigator.pop(sheetContext);
                          GoRouter.maybeOf(this.context)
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
                        subtitle: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              '${formatDate(tx.occurredAt)} · ${TextCapitalizer.label(tx.categoryName)}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12,
                                color: colors.textSecondary,
                              ),
                            ),
                            Text(
                              'Paid by: $txPaidBy · Paid for: $txPaidFor',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12,
                                color: colors.labels,
                              ),
                            ),
                            if (tx.notes.trim().isNotEmpty)
                              Text(
                                tx.notes.trim(),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12,
                                  color: colors.textSecondary,
                                ),
                              ),
                          ],
                        ),
                        trailing: Text(
                          formatMoney(
                            tx.amountMinor,
                            currency: widget.currency,
                          ),
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            color: colors.textPrimary,
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  String _filterLabel(PaidByForFilter filter) {
    switch (filter) {
      case PaidByForFilter.allTime:
        return 'All time';
      case PaidByForFilter.currentMonth:
        return 'Current month';
      case PaidByForFilter.previousMonth:
        return 'Previous month';
      case PaidByForFilter.customRange:
        if (_customRange == null) return 'Custom';
        return '${formatDate(_customRange!.start)} – ${formatDate(_customRange!.end)}';
    }
  }

  @override
  Widget build(BuildContext context) {
    final PaidByForSummary summary = FinanceCalculator.paidByForSummary(
      transactions: widget.transactions,
      filter: _filter,
      now: widget.referenceNow,
      customStart: _customRange?.start,
      customEnd: _customRange?.end,
    );

    return SurfaceCard(
      key: const Key('paid-by-for-summary-card'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      'Paid By & Paid For',
                      style: Theme.of(context).textTheme.titleMedium
                          ?.copyWith(fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Expense totals recorded by payer and beneficiary',
                      style: Theme.of(context).textTheme.bodySmall
                          ?.copyWith(color: context.appColors.textSecondary),
                    ),
                  ],
                ),
              ),
              TextButton.icon(
                onPressed: () => GoRouter.maybeOf(context)?.push('/splits'),
                icon: const Icon(AppIcons.split, size: 16),
                label: const Text('Splits'),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.x3),
          Wrap(
            spacing: AppSpacing.x2,
            runSpacing: AppSpacing.x2,
            children: <Widget>[
              for (final PaidByForFilter option in PaidByForFilter.values)
                ChoiceChip(
                  key: Key('paid-by-for-filter-${option.name}'),
                  label: Text(_filterLabel(option)),
                  selected: _filter == option,
                  selectedColor: context.appColors.brandStart,
                  labelStyle: TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 12,
                    color: _filter == option
                        ? Colors.white
                        : context.appColors.textPrimary,
                  ),
                  onSelected: (_) => _selectFilter(option),
                ),
            ],
          ),
          const SizedBox(height: AppSpacing.x4),
          if (summary.transactions.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: AppSpacing.x3),
              child: Text(
                'No expenses found in this date range.',
                style: TextStyle(color: context.appColors.textSecondary),
              ),
            )
          else ...<Widget>[
            _SummaryGroup(
              title: 'PAID BY SUMMARY',
              rows: summary.paidByTotals,
              currency: widget.currency,
              isPaidBy: true,
              onTapPerson: (PersonSpendTotal person) => _openPersonDrillDown(
                context: context,
                personName: person.personName,
                isPaidBy: true,
                allMatching: summary.transactions,
              ),
              onViewMore: () {
                final GoRouter? router = GoRouter.maybeOf(context);
                if (router != null) {
                  router.push('/paid-by');
                } else {
                  Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) =>
                          const PaidByForDetailScreen(isPaidBy: true),
                    ),
                  );
                }
              },
            ),
            const SizedBox(height: AppSpacing.x4),
            _SummaryGroup(
              title: 'PAID FOR SUMMARY',
              rows: summary.paidForTotals,
              currency: widget.currency,
              isPaidBy: false,
              onTapPerson: (PersonSpendTotal person) => _openPersonDrillDown(
                context: context,
                personName: person.personName,
                isPaidBy: false,
                allMatching: summary.transactions,
              ),
              onViewMore: () {
                final GoRouter? router = GoRouter.maybeOf(context);
                if (router != null) {
                  router.push('/paid-for');
                } else {
                  Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) =>
                          const PaidByForDetailScreen(isPaidBy: false),
                    ),
                  );
                }
              },
            ),
          ],
        ],
      ),
    );
  }
}

class _SummaryGroup extends StatelessWidget {
  const _SummaryGroup({
    required this.title,
    required this.rows,
    required this.currency,
    required this.isPaidBy,
    required this.onTapPerson,
    required this.onViewMore,
  });

  final String title;
  final List<PersonSpendTotal> rows;
  final String currency;
  final bool isPaidBy;
  final ValueChanged<PersonSpendTotal> onTapPerson;
  final VoidCallback onViewMore;

  @override
  Widget build(BuildContext context) {
    final AppThemeColors colors = context.appColors;
    final List<PersonSpendTotal> previewRows = rows.take(3).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: <Widget>[
            Expanded(
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: colors.labels,
                  letterSpacing: 0.8,
                ),
              ),
            ),
            if (rows.isNotEmpty)
              TextButton(
                key: Key(
                  isPaidBy ? 'paid-by-view-more-btn' : 'paid-for-view-more-btn',
                ),
                style: TextButton.styleFrom(
                  minimumSize: const Size(0, 32),
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.x2,
                    vertical: 2,
                  ),
                ),
                onPressed: onViewMore,
                child: Text(
                  rows.length > 3 ? 'View More (${rows.length})' : 'View More',
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: AppSpacing.x1),
        for (int i = 0; i < previewRows.length; i++) ...<Widget>[
          InkWell(
            key: Key(
              '${isPaidBy ? 'paid-by' : 'paid-for'}-row-${previewRows[i].personName}',
            ),
            borderRadius: BorderRadius.circular(AppRadius.tile),
            onTap: () => onTapPerson(previewRows[i]),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.x1,
                vertical: AppSpacing.x2,
              ),
              child: Row(
                children: <Widget>[
                  CircleAvatar(
                    radius: 16,
                    backgroundColor: colors.orangePillSurface,
                    child: Text(
                      previewRows[i].personName.isEmpty
                          ? 'M'
                          : previewRows[i].personName.characters.first
                                .toUpperCase(),
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: colors.orangePillText,
                      ),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.x2),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          previewRows[i].personName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontWeight: FontWeight.w600,
                            color: colors.textPrimary,
                          ),
                        ),
                        Text(
                          '${previewRows[i].transactionCount} expense${previewRows[i].transactionCount == 1 ? '' : 's'}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            color: colors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: AppSpacing.x2),
                  Text(
                    formatMoney(previewRows[i].totalMinor, currency: currency),
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: colors.textPrimary,
                    ),
                  ),
                  const SizedBox(width: 2),
                  Icon(
                    Icons.chevron_right_rounded,
                    size: 18,
                    color: colors.labels,
                  ),
                ],
              ),
            ),
          ),
          if (i < previewRows.length - 1)
            Divider(height: 1, color: colors.divider),
        ],
      ],
    );
  }
}
