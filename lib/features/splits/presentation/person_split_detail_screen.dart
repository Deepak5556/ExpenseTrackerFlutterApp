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
import '../../../core/widgets/app_pagination_bar.dart';
import '../../../core/widgets/common_ui.dart';
import '../../../core/widgets/design_system_widgets.dart';
import '../../../models/expense_allocation_model.dart';
import '../../../models/repayment_model.dart';
import '../../../models/settlement_model.dart';
import '../../data/expense_data_provider.dart';
import '../../settings/appearance_preferences_controller.dart';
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
  int _ledgerPage = 0;
  int _settlementPage = 0;
  int _incomePage = 0;
  int _pageSize = 10;

  Future<void> _pickDateRange() async {
    final DateTime now = DateTime.now();
    final DateTimeRange? picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2000),
      lastDate: DateTime(now.year + 5, 12, 31),
      initialDateRange: _dateRange,
    );
    if (picked != null && mounted) {
      setState(() {
        _dateRange = picked;
        _ledgerPage = 0;
      });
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
        final AppearancePreferencesState prefs = ref.read(
          appearancePreferencesProvider,
        );
        AppFeedback.showDeleteSuccess(
          context,
          'Settlement deleted',
          soundEnabled: prefs.deleteSoundEnabled,
          vibrationEnabled: prefs.deleteVibrationEnabled,
        );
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

    final PersonIncomeSummary personIncome =
        SharingCalculator.calculatePersonIncome(
          transactions: data.transactions,
          people: data.people,
          personId: widget.personId,
        );
    final PersonRepaymentSummary personRepayments =
        SharingCalculator.summarizePersonRepayments(
          personId: widget.personId,
          people: data.people,
          repayments: data.repayments,
          payments: data.repaymentPayments,
        );
    final List<PersonIncomeEntry> combinedIncomeEntries =
        <PersonIncomeEntry>[
          ...personIncome.entriesFromPerson,
          for (final PersonIncomeEntry e
              in personIncome.entriesReceivedByPerson)
            if (!personIncome.entriesFromPerson.any(
              (PersonIncomeEntry f) => f.transaction.id == e.transaction.id,
            ))
              e,
        ]..sort(
          (PersonIncomeEntry a, PersonIncomeEntry b) =>
              b.transaction.occurredAt.compareTo(a.transaction.occurredAt),
        );

    final PaginatedSlice<PersonLedgerEntry> ledgerSlice =
        ListPaginator.paginate(
          filteredEntries,
          pageIndex: _ledgerPage,
          pageSize: _pageSize,
        );
    final PaginatedSlice<SettlementModel> settlementSlice =
        ListPaginator.paginate(
          personSettlements,
          pageIndex: _settlementPage,
          pageSize: _pageSize,
        );
    final PaginatedSlice<PersonIncomeEntry> incomeSlice =
        ListPaginator.paginate(
          combinedIncomeEntries,
          pageIndex: _incomePage,
          pageSize: _pageSize,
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
                        ? context.appColors.income
                        : net < 0
                        ? context.appColors.brandStart
                        : context.appColors.textPrimary,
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
                  leftLabel: 'Money others owe you',
                  leftValue: formatMoney(
                    personSummary?.theyOweYouMinor ?? 0,
                    currency: data.currency,
                  ),
                  rightLabel: 'Expense split owed',
                  rightValue: formatMoney(
                    personSummary?.youOweThemMinor ?? 0,
                    currency: data.currency,
                  ),
                ),
                if (personRepayments.hasAnyActivity) ...<Widget>[
                  const SizedBox(height: AppSpacing.x2),
                  _StatPairRow(
                    leftLabel: 'Income to return (pending)',
                    leftValue: formatMoney(
                      personRepayments.totalRemainingMinor,
                      currency: data.currency,
                    ),
                    rightLabel: 'Already returned',
                    rightValue: formatMoney(
                      personRepayments.totalReturnedMinor,
                      currency: data.currency,
                    ),
                  ),
                ],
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
                      onSelected: (_) => setState(() {
                        _statusFilter = f;
                        _ledgerPage = 0;
                      }),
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
                    onPressed: () => setState(() {
                      _dateRange = null;
                      _ledgerPage = 0;
                    }),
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
          else ...<Widget>[
            SurfaceCard(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.x3,
                vertical: AppSpacing.x2,
              ),
              child: Column(
                children: <Widget>[
                  for (
                    int i = 0;
                    i < ledgerSlice.items.length;
                    i++
                  ) ...<Widget>[
                    if (i > 0)
                      const Divider(height: 1, color: AppColors.divider),
                    _PersonLedgerRow(
                      entry: ledgerSlice.items[i],
                      currency: data.currency,
                      onTap: () => context.push(
                        '/transaction/${ledgerSlice.items[i].transaction.id}',
                      ),
                    ),
                  ],
                ],
              ),
            ),
            if (filteredEntries.length > 5) ...<Widget>[
              const SizedBox(height: AppSpacing.x2),
              AppPaginationBar(
                key: const Key('person-ledger-pagination-bar'),
                currentPage: ledgerSlice.pageIndex,
                totalPages: ledgerSlice.totalPages,
                totalItems: ledgerSlice.totalItems,
                pageSize: ledgerSlice.pageSize,
                startOrdinal: ledgerSlice.startOrdinal,
                endOrdinal: ledgerSlice.endOrdinal,
                onPageSelected: (int page) =>
                    setState(() => _ledgerPage = page),
                onPageSizeChanged: (int size) => setState(() {
                  _pageSize = size;
                  _ledgerPage = 0;
                  _settlementPage = 0;
                  _incomePage = 0;
                }),
              ),
            ],
          ],
          if (personRepayments.repayments.isNotEmpty) ...<Widget>[
            const SizedBox(height: AppSpacing.x4),
            CommonSectionHeader(
              title:
                  'MONEY YOU NEED TO RETURN (${personRepayments.repayments.length})',
            ),
            const SizedBox(height: AppSpacing.x2),
            SurfaceCard(
              key: const Key('person-repayments-card'),
              padding: const EdgeInsets.all(AppSpacing.x3),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  for (
                    int i = 0;
                    i < personRepayments.repayments.length;
                    i++
                  ) ...<Widget>[
                    if (i > 0)
                      Divider(height: 1, color: context.appColors.divider),
                    Builder(
                      builder: (BuildContext context) {
                        final RepaymentModel rep =
                            personRepayments.repayments[i];
                        return ListTile(
                          contentPadding: EdgeInsets.zero,
                          onTap: () =>
                              context.push('/repayment/${rep.repaymentId}'),
                          leading: CircleAvatar(
                            radius: 16,
                            backgroundColor:
                                context.appColors.orangePillSurface,
                            child: Icon(
                              AppIcons.settleUp,
                              size: 16,
                              color: context.appColors.brandStart,
                            ),
                          ),
                          title: Text(
                            'Remaining ${formatMoney(rep.remainingAmountMinor, currency: data.currency)} of ${formatMoney(rep.originalAmountMinor, currency: data.currency)}',
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                          subtitle: Text(
                            'Returned: ${formatMoney(rep.returnedAmountMinor, currency: data.currency)} · Status: ${rep.status.label}',
                          ),
                          trailing: Icon(
                            Icons.chevron_right_rounded,
                            color: context.appColors.labels,
                          ),
                        );
                      },
                    ),
                  ],
                ],
              ),
            ),
          ],
          if (personRepayments.payments.isNotEmpty) ...<Widget>[
            const SizedBox(height: AppSpacing.x4),
            CommonSectionHeader(
              title: 'REPAYMENT HISTORY (${personRepayments.payments.length})',
            ),
            const SizedBox(height: AppSpacing.x2),
            SurfaceCard(
              key: const Key('person-repayment-history-card'),
              padding: const EdgeInsets.all(AppSpacing.x3),
              child: Column(
                children: <Widget>[
                  for (
                    int i = 0;
                    i < personRepayments.payments.length;
                    i++
                  ) ...<Widget>[
                    if (i > 0)
                      Divider(height: 1, color: context.appColors.divider),
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      onTap: () => context.push(
                        '/repayment/${personRepayments.payments[i].repaymentId}',
                      ),
                      title: Text(
                        formatMoney(
                          personRepayments.payments[i].paymentAmountMinor,
                          currency: data.currency,
                        ),
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          color: context.appColors.income,
                        ),
                      ),
                      subtitle: Text(
                        '${formatDate(personRepayments.payments[i].paymentDate)}'
                        '${personRepayments.payments[i].paymentMethod.isNotEmpty ? ' · ${personRepayments.payments[i].paymentMethod}' : ''}'
                        '${personRepayments.payments[i].notes.isNotEmpty ? ' · ${personRepayments.payments[i].notes}' : ''}',
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
          if (combinedIncomeEntries.isNotEmpty) ...<Widget>[
            const SizedBox(height: AppSpacing.x4),
            CommonSectionHeader(
              title: 'PERSON-WISE INCOME (${combinedIncomeEntries.length})',
            ),
            const SizedBox(height: AppSpacing.x2),
            SurfaceCard(
              key: const Key('person-income-history-card'),
              padding: const EdgeInsets.all(AppSpacing.x3),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    'Total income from $personName: ${formatMoney(personIncome.totalReceivedFromPersonMinor, currency: data.currency)}',
                    key: const Key('person-income-total-label'),
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: context.appColors.income,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Total income for $personName: ${formatMoney(personIncome.totalReceivedByPersonMinor, currency: data.currency)} · Linked settlements: ${formatMoney(personIncome.linkedSettlementMinor, currency: data.currency)}',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: context.appColors.textSecondary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.x2),
                  const Divider(height: 1),
                  for (
                    int i = 0;
                    i < incomeSlice.items.length;
                    i++
                  ) ...<Widget>[
                    if (i > 0)
                      const Divider(height: 1, color: AppColors.divider),
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      onTap: () => context.push(
                        '/transaction/${incomeSlice.items[i].transaction.id}',
                      ),
                      leading: CircleAvatar(
                        radius: 16,
                        backgroundColor: context.appColors.incomeSurface,
                        child: Icon(
                          AppIcons.income,
                          size: 16,
                          color: context.appColors.income,
                        ),
                      ),
                      title: Text(
                        incomeSlice.items[i].transaction.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      subtitle: Text(
                        '${formatDate(incomeSlice.items[i].transaction.occurredAt)} · Income by ${incomeSlice.items[i].incomeByName} · Income for ${incomeSlice.items[i].receivedByName} · ${incomeSlice.items[i].relationshipType.label}',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      trailing: Text(
                        '+${formatMoney(incomeSlice.items[i].transaction.amountMinor, currency: data.currency)}',
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          color: context.appColors.income,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            if (combinedIncomeEntries.length > 5) ...<Widget>[
              const SizedBox(height: AppSpacing.x2),
              AppPaginationBar(
                key: const Key('person-income-pagination-bar'),
                currentPage: incomeSlice.pageIndex,
                totalPages: incomeSlice.totalPages,
                totalItems: incomeSlice.totalItems,
                pageSize: incomeSlice.pageSize,
                startOrdinal: incomeSlice.startOrdinal,
                endOrdinal: incomeSlice.endOrdinal,
                onPageSelected: (int page) =>
                    setState(() => _incomePage = page),
                onPageSizeChanged: (int size) => setState(() {
                  _pageSize = size;
                  _ledgerPage = 0;
                  _settlementPage = 0;
                  _incomePage = 0;
                }),
              ),
            ],
          ],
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
                    i < settlementSlice.items.length;
                    i++
                  ) ...<Widget>[
                    if (i > 0)
                      const Divider(height: 1, color: AppColors.divider),
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        settlementSlice.items[i].direction.labelWithPerson(
                          personName,
                        ),
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      subtitle: Text(
                        '${formatDate(settlementSlice.items[i].settlementDate)}${settlementSlice.items[i].note.isNotEmpty ? ' · ${settlementSlice.items[i].note}' : ''}',
                      ),
                      trailing: Wrap(
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: <Widget>[
                          Text(
                            formatMoney(
                              settlementSlice.items[i].amountMinor,
                              currency: data.currency,
                            ),
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                          IconButton(
                            tooltip: 'Edit settlement',
                            onPressed: () => showRecordSettlementSheet(
                              context: context,
                              ref: ref,
                              existing: settlementSlice.items[i],
                            ),
                            icon: const Icon(AppIcons.edit, size: 18),
                          ),
                          IconButton(
                            tooltip: 'Delete settlement',
                            onPressed: () => _deleteSettlement(
                              settlementSlice.items[i],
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
            if (personSettlements.length > 5) ...<Widget>[
              const SizedBox(height: AppSpacing.x2),
              AppPaginationBar(
                key: const Key('person-settlement-pagination-bar'),
                currentPage: settlementSlice.pageIndex,
                totalPages: settlementSlice.totalPages,
                totalItems: settlementSlice.totalItems,
                pageSize: settlementSlice.pageSize,
                startOrdinal: settlementSlice.startOrdinal,
                endOrdinal: settlementSlice.endOrdinal,
                onPageSelected: (int page) =>
                    setState(() => _settlementPage = page),
                onPageSizeChanged: (int size) => setState(() {
                  _pageSize = size;
                  _ledgerPage = 0;
                  _settlementPage = 0;
                  _incomePage = 0;
                }),
              ),
            ],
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
    final AppThemeColors colors = context.appColors;
    final (Color bg, Color fg, IconData icon) = switch (entry.status) {
      AllocationPaymentStatus.paid => (
        colors.incomeSurface,
        colors.income,
        Icons.check_circle_rounded,
      ),
      AllocationPaymentStatus.partiallyPaid => (
        colors.amberPillSurface,
        colors.amberPillText,
        Icons.timelapse_rounded,
      ),
      AllocationPaymentStatus.pending => (
        colors.orangePillSurface,
        colors.orangePillText,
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
                        ?.copyWith(color: colors.textSecondary),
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
                    style: TextStyle(fontSize: 11, color: colors.textSecondary),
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
