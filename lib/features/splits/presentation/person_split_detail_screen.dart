import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_design_tokens.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/utils/app_feedback.dart';
import '../../../core/utils/date_formatters.dart';
import '../../../core/utils/money_formatter.dart';
import '../../../core/utils/sharing_calculator.dart';
import '../../../core/widgets/common_ui.dart';
import '../../../core/widgets/design_system_widgets.dart';
import '../../../models/expense_allocation_model.dart';
import '../../../models/settlement_model.dart';
import '../../data/expense_data_provider.dart';
import 'record_settlement_sheet.dart';

enum _LedgerFilter { all, pending, partiallyPaid, paid }

/// Dedicated ledger & settlement view for a single contact.
class PersonSplitDetailScreen extends ConsumerStatefulWidget {
  const PersonSplitDetailScreen({required this.personId, super.key});

  final String personId;

  @override
  ConsumerState<PersonSplitDetailScreen> createState() =>
      _PersonSplitDetailScreenState();
}

class _PersonSplitDetailScreenState
    extends ConsumerState<PersonSplitDetailScreen> {
  _LedgerFilter _statusFilter = _LedgerFilter.all;
  DateTimeRange? _dateRange;

  Future<void> _pickDateRange() async {
    final DateTime now = DateTime.now();
    final DateTimeRange? picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2000),
      lastDate: DateTime(now.year + 5, 12, 31),
      initialDateRange: _dateRange,
    );
    if (picked != null && mounted) {
      setState(() => _dateRange = picked);
    }
  }

  Future<void> _deleteSettlement(SettlementModel s, String personName) async {
    final bool confirm = await showCommonConfirmDialog(
      context: context,
      title: 'Delete settlement?',
      message:
          'Remove payment record of ${formatMoney(s.amountMinor, currency: ref.read(expenseDataProvider).currency)} ($personName)?',
      confirmLabel: 'Delete',
      destructive: true,
    );
    if (!confirm || !mounted) return;
    try {
      await ref
          .read(expenseDataProvider.notifier)
          .deleteSettlement(s.settlementId);
      if (mounted) {
        AppFeedback.showSuccess(context, 'Settlement deleted');
      }
    } catch (error) {
      if (mounted) AppFeedback.showError(context, '$error');
    }
  }

  @override
  Widget build(BuildContext context) {
    final ExpenseDataState data = ref.watch(expenseDataProvider);
    final SharingDashboardSummary summary = ref.watch(sharingSummaryProvider);
    final PersonBalanceSummary? personSummary = summary.summaryForPerson(
      widget.personId,
    );
    final String personName =
        personSummary?.personName ??
        SharingCalculator.displayNameForId(
          personId: widget.personId,
          people: data.people,
        );

    final List<PersonLedgerEntry> allEntries =
        personSummary?.entries ?? const <PersonLedgerEntry>[];
    final List<PersonLedgerEntry> filteredEntries = allEntries
        .where((PersonLedgerEntry entry) {
          final bool statusMatch = switch (_statusFilter) {
            _LedgerFilter.all => true,
            _LedgerFilter.pending =>
              entry.status == AllocationPaymentStatus.pending,
            _LedgerFilter.partiallyPaid =>
              entry.status == AllocationPaymentStatus.partiallyPaid,
            _LedgerFilter.paid => entry.status == AllocationPaymentStatus.paid,
          };
          if (!statusMatch) return false;
          if (_dateRange != null) {
            final DateTime d = DateTime(
              entry.transaction.occurredAt.year,
              entry.transaction.occurredAt.month,
              entry.transaction.occurredAt.day,
            );
            final DateTime start = DateTime(
              _dateRange!.start.year,
              _dateRange!.start.month,
              _dateRange!.start.day,
            );
            final DateTime end = DateTime(
              _dateRange!.end.year,
              _dateRange!.end.month,
              _dateRange!.end.day,
            );
            if (d.isBefore(start) || d.isAfter(end)) return false;
          }
          return true;
        })
        .toList(growable: false);

    final List<SettlementModel> personSettlements =
        data.settlements
            .where((SettlementModel s) => s.personId == widget.personId)
            .toList(growable: false)
          ..sort(
            (SettlementModel a, SettlementModel b) =>
                b.settlementDate.compareTo(a.settlementDate),
          );

    final int net = personSummary?.netBalanceMinor ?? 0;
    final SettlementDirection defaultDirection = net < 0
        ? SettlementDirection.youPaidPerson
        : SettlementDirection.personPaidYou;
    final int suggestedAmount = net.abs();

    return Scaffold(
      backgroundColor: context.appColors.pageBackground,
      appBar: AppBar(title: Text(personName)),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.x4,
          AppSpacing.x3,
          AppSpacing.x4,
          AppSpacing.x8,
        ),
        children: <Widget>[
          SurfaceCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  net > 0
                      ? '$personName owes you ${formatMoney(net, currency: data.currency)}'
                      : net < 0
                      ? 'You owe $personName ${formatMoney(-net, currency: data.currency)}'
                      : 'All settled with $personName',
                  key: const Key('person-detail-net-label'),
                  style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: net > 0
                        ? AppColors.income
                        : net < 0
                        ? AppColors.brandStart
                        : AppColors.textPrimary,
                  ),
                ),
                const SizedBox(height: AppSpacing.x3),
                _StatPairRow(
                  leftLabel: 'Shared expenses',
                  leftValue: '${personSummary?.sharedExpenseCount ?? 0}',
                  rightLabel: 'Settled total',
                  rightValue: formatMoney(
                    personSummary?.settledMinor ?? 0,
                    currency: data.currency,
                  ),
                ),
                const SizedBox(height: AppSpacing.x2),
                _StatPairRow(
                  leftLabel: 'You paid for them',
                  leftValue: formatMoney(
                    personSummary?.youPaidForThemTotalMinor ?? 0,
                    currency: data.currency,
                  ),
                  rightLabel: 'They paid for you',
                  rightValue: formatMoney(
                    personSummary?.theyPaidForYouTotalMinor ?? 0,
                    currency: data.currency,
                  ),
                ),
                const SizedBox(height: AppSpacing.x2),
                _StatPairRow(
                  leftLabel: 'They owe you',
                  leftValue: formatMoney(
                    personSummary?.theyOweYouMinor ?? 0,
                    currency: data.currency,
                  ),
                  rightLabel: 'You owe them',
                  rightValue: formatMoney(
                    personSummary?.youOweThemMinor ?? 0,
                    currency: data.currency,
                  ),
                ),
                const SizedBox(height: AppSpacing.x4),
                CommonPrimaryButton(
                  key: const Key('person-detail-settle-btn'),
                  label: 'Record payment',
                  icon: AppIcons.settleUp,
                  onPressed: () => showRecordSettlementSheet(
                    context: context,
                    ref: ref,
                    initialPersonId: widget.personId,
                    initialDirection: defaultDirection,
                    initialAmountMinor: suggestedAmount > 0
                        ? suggestedAmount
                        : null,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.x4),
          const CommonSectionHeader(title: 'SHARED EXPENSE HISTORY'),
          const SizedBox(height: AppSpacing.x2),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: <Widget>[
                for (final _LedgerFilter f in _LedgerFilter.values)
                  Padding(
                    padding: const EdgeInsets.only(right: AppSpacing.x2),
                    child: ChoiceChip(
                      label: Text(switch (f) {
                        _LedgerFilter.all => 'All',
                        _LedgerFilter.pending => 'Pending',
                        _LedgerFilter.partiallyPaid => 'Partially Paid',
                        _LedgerFilter.paid => 'Paid',
                      }),
                      selected: _statusFilter == f,
                      onSelected: (_) => setState(() => _statusFilter = f),
                    ),
                  ),
                ActionChip(
                  avatar: const Icon(AppIcons.calendar, size: 16),
                  label: Text(
                    _dateRange == null
                        ? 'Date range'
                        : '${formatDate(_dateRange!.start)} – ${formatDate(_dateRange!.end)}',
                  ),
                  onPressed: _pickDateRange,
                ),
                if (_dateRange != null)
                  IconButton(
                    tooltip: 'Clear dates',
                    onPressed: () => setState(() => _dateRange = null),
                    icon: const Icon(AppIcons.clear, size: 18),
                  ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.x2),
          if (filteredEntries.isEmpty)
            const SurfaceCard(
              child: EmptyState(
                icon: AppIcons.journal,
                title: 'No matching shared expenses',
                message: 'Adjust your status or date range filters above.',
              ),
            )
          else
            SurfaceCard(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.x3,
                vertical: AppSpacing.x2,
              ),
              child: Column(
                children: <Widget>[
                  for (int i = 0; i < filteredEntries.length; i++) ...<Widget>[
                    if (i > 0)
                      const Divider(height: 1, color: AppColors.divider),
                    _PersonLedgerRow(
                      entry: filteredEntries[i],
                      currency: data.currency,
                      onTap: () => context.push(
                        '/transaction/${filteredEntries[i].transaction.id}',
                      ),
                    ),
                  ],
                ],
              ),
            ),
          if (personSettlements.isNotEmpty) ...<Widget>[
            const SizedBox(height: AppSpacing.x4),
            const CommonSectionHeader(title: 'SETTLEMENT PAYMENTS'),
            const SizedBox(height: AppSpacing.x2),
            SurfaceCard(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.x3,
                vertical: AppSpacing.x2,
              ),
              child: Column(
                children: <Widget>[
                  for (
                    int i = 0;
                    i < personSettlements.length;
                    i++
                  ) ...<Widget>[
                    if (i > 0)
                      const Divider(height: 1, color: AppColors.divider),
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        personSettlements[i].direction.labelWithPerson(
                          personName,
                        ),
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      subtitle: Text(
                        '${formatDate(personSettlements[i].settlementDate)}${personSettlements[i].note.isNotEmpty ? ' · ${personSettlements[i].note}' : ''}',
                      ),
                      trailing: Wrap(
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: <Widget>[
                          Text(
                            formatMoney(
                              personSettlements[i].amountMinor,
                              currency: data.currency,
                            ),
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                          IconButton(
                            tooltip: 'Edit settlement',
                            onPressed: () => showRecordSettlementSheet(
                              context: context,
                              ref: ref,
                              existing: personSettlements[i],
                            ),
                            icon: const Icon(AppIcons.edit, size: 18),
                          ),
                          IconButton(
                            tooltip: 'Delete settlement',
                            onPressed: () => _deleteSettlement(
                              personSettlements[i],
                              personName,
                            ),
                            icon: const Icon(
                              AppIcons.delete,
                              size: 18,
                              color: AppColors.brandStart,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _StatPairRow extends StatelessWidget {
  const _StatPairRow({
    required this.leftLabel,
    required this.leftValue,
    required this.rightLabel,
    required this.rightValue,
  });

  final String leftLabel;
  final String leftValue;
  final String rightLabel;
  final String rightValue;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: <Widget>[
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                leftLabel,
                style: Theme.of(context).textTheme.bodySmall
                    ?.copyWith(color: AppColors.textSecondary),
              ),
              Text(
                leftValue,
                style: Theme.of(context).textTheme.titleMedium
                    ?.copyWith(fontWeight: FontWeight.w700),
              ),
            ],
          ),
        ),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                rightLabel,
                style: Theme.of(context).textTheme.bodySmall
                    ?.copyWith(color: AppColors.textSecondary),
              ),
              Text(
                rightValue,
                style: Theme.of(context).textTheme.titleMedium
                    ?.copyWith(fontWeight: FontWeight.w700),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _PersonLedgerRow extends StatelessWidget {
  const _PersonLedgerRow({
    required this.entry,
    required this.currency,
    required this.onTap,
  });

  final PersonLedgerEntry entry;
  final String currency;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final (Color bg, Color fg, IconData icon) = switch (entry.status) {
      AllocationPaymentStatus.paid => (
        AppColors.incomeSurface,
        AppColors.income,
        Icons.check_circle_rounded,
      ),
      AllocationPaymentStatus.partiallyPaid => (
        AppColors.amberPillSurface,
        AppColors.amberPillText,
        Icons.timelapse_rounded,
      ),
      AllocationPaymentStatus.pending => (
        AppColors.orangePillSurface,
        AppColors.orangePillText,
        Icons.pending_outlined,
      ),
    };

    final bool youPaid = entry.youPaidForThemMinor > 0;
    final int share = youPaid
        ? entry.youPaidForThemMinor
        : entry.theyPaidForYouMinor;

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppRadius.tile),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.x2),
        child: Row(
          children: <Widget>[
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    entry.transaction.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodyMedium
                        ?.copyWith(fontWeight: FontWeight.w700),
                  ),
                  Text(
                    '${formatDate(entry.transaction.occurredAt)} · ${youPaid ? 'You paid' : 'They paid'} ${formatMoney(share, currency: currency)}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall
                        ?.copyWith(color: AppColors.textSecondary),
                  ),
                ],
              ),
            ),
            const SizedBox(width: AppSpacing.x2),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: <Widget>[
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: bg,
                    borderRadius: BorderRadius.circular(AppRadius.pill),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Icon(icon, size: 12, color: fg),
                      const SizedBox(width: 4),
                      Text(
                        entry.status.label,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: fg,
                        ),
                      ),
                    ],
                  ),
                ),
                if (entry.remainingMinor > 0) ...<Widget>[
                  const SizedBox(height: 2),
                  Text(
                    'Left: ${formatMoney(entry.remainingMinor, currency: currency)}',
                    style: const TextStyle(
                      fontSize: 11,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}
