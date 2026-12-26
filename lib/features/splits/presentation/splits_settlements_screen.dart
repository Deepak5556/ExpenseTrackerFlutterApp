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
import '../../../models/expense_transaction.dart';
import '../../../models/repayment_model.dart';
import '../../../models/repayment_payment_model.dart';
import '../../../models/settlement_model.dart';
import '../../data/expense_data_provider.dart';
import '../../settings/appearance_preferences_controller.dart';
import 'record_settlement_sheet.dart';

enum _SplitsTab { balances, repayments, history }

enum _BalanceFilter { all, oweYou, youOwe, settled }

enum _RepaymentFilter { all, pending, partiallyPaid, paid }

/// Central dashboard for expense-sharing balances, person summaries, and
/// settlement recording/history.
class SplitsSettlementsScreen extends ConsumerStatefulWidget {
  const SplitsSettlementsScreen({super.key});

  @override
  ConsumerState<SplitsSettlementsScreen> createState() =>
      _SplitsSettlementsScreenState();
}

class _SplitsSettlementsScreenState
    extends ConsumerState<SplitsSettlementsScreen> {
  final TextEditingController _searchController = TextEditingController();
  _SplitsTab _tab = _SplitsTab.balances;
  _BalanceFilter _filter = _BalanceFilter.all;
  _RepaymentFilter _repaymentFilter = _RepaymentFilter.all;
  String _query = '';
  int _balancesPage = 0;
  int _repaymentsPage = 0;
  int _historyPage = 0;
  int _pageSize = 20;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _deleteSettlement(
    SettlementModel item,
    String personName,
  ) async {
    final bool confirm = await showCommonConfirmDialog(
      context: context,
      title: 'Delete settlement?',
      message:
          'Remove settlement of ${formatMoney(item.amountMinor, currency: ref.read(expenseDataProvider).currency)} ($personName)? Balances will recalculate automatically.',
      confirmLabel: 'Delete',
      destructive: true,
    );
    if (!confirm || !mounted) return;
    try {
      await ref
          .read(expenseDataProvider.notifier)
          .deleteSettlement(item.settlementId);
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
    final String q = _query.trim().toLowerCase();

    final List<PersonBalanceSummary> filteredPeople = summary.personSummaries
        .where((PersonBalanceSummary p) {
          if (q.isNotEmpty && !p.personName.toLowerCase().contains(q)) {
            return false;
          }
          return switch (_filter) {
            _BalanceFilter.all => true,
            _BalanceFilter.oweYou => p.theyOweYouMinor > p.youOweThemMinor,
            _BalanceFilter.youOwe => p.youOweThemMinor > p.theyOweYouMinor,
            _BalanceFilter.settled => p.netBalanceMinor == 0,
          };
        })
        .toList(growable: false);

    final List<SettlementModel> settlements =
        List<SettlementModel>.of(data.settlements)..sort(
          (SettlementModel a, SettlementModel b) =>
              b.settlementDate.compareTo(a.settlementDate),
        );
    final List<SettlementModel> filteredSettlements = settlements
        .where((SettlementModel s) {
          if (q.isEmpty) return true;
          final String name = SharingCalculator.displayNameForId(
            personId: s.personId,
            people: data.people,
          );
          return name.toLowerCase().contains(q) ||
              s.note.toLowerCase().contains(q);
        })
        .toList(growable: false);

    final int net = summary.netBalanceMinor;
    final String netHeadline = net > 0
        ? '${formatMoney(net, currency: data.currency)} to receive'
        : net < 0
        ? 'You owe ${formatMoney(-net, currency: data.currency)}'
        : 'All settled up';

    return Scaffold(
      backgroundColor: context.appColors.pageBackground,
      appBar: AppBar(
        title: const Text('Splits & Settlements'),
        actions: <Widget>[
          IconButton(
            key: const Key('splits-open-people-btn'),
            tooltip: 'Manage people',
            onPressed: () => context.push('/people'),
            icon: const Icon(AppIcons.people),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        key: const Key('splits-record-payment-fab'),
        onPressed: () => showRecordSettlementSheet(context: context, ref: ref),
        backgroundColor: context.appColors.brandStart,
        foregroundColor: Colors.white,
        icon: const Icon(AppIcons.settleUp),
        label: const Text('Record payment'),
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
                  padding: const EdgeInsets.all(AppSpacing.x4),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      const CommonSectionHeader(title: 'OVERALL NET BALANCE'),
                      const SizedBox(height: AppSpacing.x1),
                      Text(
                        netHeadline,
                        key: const Key('splits-net-balance-headline'),
                        style: Theme.of(context).textTheme.headlineMedium
                            ?.copyWith(
                              fontWeight: FontWeight.w700,
                              color: net > 0
                                  ? context.appColors.income
                                  : net < 0
                                  ? context.appColors.brandStart
                                  : context.appColors.textPrimary,
                            ),
                      ),
                      const SizedBox(height: AppSpacing.x3),
                      Row(
                        children: <Widget>[
                          Expanded(
                            child: _MetricTile(
                              label: 'You owe',
                              value: formatMoney(
                                summary.totalYouOweMinor,
                                currency: data.currency,
                              ),
                              color: context.appColors.brandStart,
                            ),
                          ),
                          const SizedBox(width: AppSpacing.x2),
                          Expanded(
                            child: _MetricTile(
                              label: 'Others owe you',
                              value: formatMoney(
                                summary.totalOthersOweYouMinor,
                                currency: data.currency,
                              ),
                              color: context.appColors.income,
                            ),
                          ),
                          const SizedBox(width: AppSpacing.x2),
                          Expanded(
                            child: _MetricTile(
                              label: 'Settled',
                              value: formatMoney(
                                summary.totalSettledMinor,
                                currency: data.currency,
                              ),
                              color: context.appColors.textPrimary,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: AppSpacing.x3),
                SegmentedButton<_SplitsTab>(
                  key: const Key('splits-tab-segmented'),
                  segments: const <ButtonSegment<_SplitsTab>>[
                    ButtonSegment<_SplitsTab>(
                      value: _SplitsTab.balances,
                      label: Text('Balances'),
                    ),
                    ButtonSegment<_SplitsTab>(
                      value: _SplitsTab.repayments,
                      label: Text('Money to Return'),
                    ),
                    ButtonSegment<_SplitsTab>(
                      value: _SplitsTab.history,
                      label: Text('Settlements'),
                    ),
                  ],
                  selected: <_SplitsTab>{_tab},
                  onSelectionChanged: (Set<_SplitsTab> s) => setState(() {
                    _tab = s.single;
                  }),
                ),
                const SizedBox(height: AppSpacing.x2),
                CommonSearchField(
                  key: const Key('splits-search-field'),
                  controller: _searchController,
                  hintText: switch (_tab) {
                    _SplitsTab.balances => 'Search person balance',
                    _SplitsTab.repayments => 'Search Money to Return by person',
                    _SplitsTab.history =>
                      'Search settlements by person or note',
                  },
                  onChanged: (String v) => setState(() {
                    _query = v;
                    _balancesPage = 0;
                    _repaymentsPage = 0;
                    _historyPage = 0;
                  }),
                ),
                if (_tab == _SplitsTab.balances) ...<Widget>[
                  const SizedBox(height: AppSpacing.x2),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: <Widget>[
                        for (final _BalanceFilter f in _BalanceFilter.values)
                          Padding(
                            padding: const EdgeInsets.only(
                              right: AppSpacing.x2,
                            ),
                            child: ChoiceChip(
                              label: Text(switch (f) {
                                _BalanceFilter.all => 'All',
                                _BalanceFilter.oweYou => 'Owe you',
                                _BalanceFilter.youOwe => 'You owe',
                                _BalanceFilter.settled => 'Settled',
                              }),
                              selected: _filter == f,
                              onSelected: (_) => setState(() {
                                _filter = f;
                                _balancesPage = 0;
                              }),
                            ),
                          ),
                      ],
                    ),
                  ),
                ] else if (_tab == _SplitsTab.repayments) ...<Widget>[
                  const SizedBox(height: AppSpacing.x2),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: <Widget>[
                        for (final _RepaymentFilter rf
                            in _RepaymentFilter.values)
                          Padding(
                            padding: const EdgeInsets.only(
                              right: AppSpacing.x2,
                            ),
                            child: ChoiceChip(
                              key: Key('repayment-filter-${rf.name}'),
                              label: Text(switch (rf) {
                                _RepaymentFilter.all => 'All',
                                _RepaymentFilter.pending => 'Pending',
                                _RepaymentFilter.partiallyPaid =>
                                  'Partially Paid',
                                _RepaymentFilter.paid => 'Paid',
                              }),
                              selected: _repaymentFilter == rf,
                              onSelected: (_) => setState(() {
                                _repaymentFilter = rf;
                                _repaymentsPage = 0;
                              }),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
          Expanded(
            child: switch (_tab) {
              _SplitsTab.balances => _buildBalancesList(
                filteredPeople,
                data.currency,
              ),
              _SplitsTab.repayments => _buildRepaymentsList(data, q),
              _SplitsTab.history => _buildSettlementHistoryList(
                filteredSettlements,
                data,
              ),
            },
          ),
        ],
      ),
    );
  }

  Widget _buildBalancesList(List<PersonBalanceSummary> items, String currency) {
    if (items.isEmpty) {
      return Padding(
        padding: const EdgeInsets.all(AppSpacing.x4),
        child: EmptyState(
          icon: AppIcons.split,
          title: 'No shared balances here',
          message: 'Split an expense across Paid By / Paid For in Add Expense to see balances here.',
          actionLabel: 'Add shared expense',
          onAction: () => context.go('/add?type=expense'),
        ),
      );
    }

    final PaginatedSlice<PersonBalanceSummary> slice = ListPaginator.paginate(
      items,
      pageIndex: _balancesPage,
      pageSize: _pageSize,
    );

    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.x4,
        AppSpacing.x1,
        AppSpacing.x4,
        96,
      ),
      itemCount: slice.items.length + 1,
      separatorBuilder: (BuildContext context, int index) =>
          const SizedBox(height: AppSpacing.x2),
      itemBuilder: (BuildContext context, int index) {
        if (index == slice.items.length) {
          return AppPaginationBar(
            key: const Key('splits-balances-pagination-bar'),
            previousKey: const Key('splits-balances-prev-btn'),
            nextKey: const Key('splits-balances-next-btn'),
            currentPage: slice.pageIndex,
            totalPages: slice.totalPages,
            totalItems: slice.totalItems,
            pageSize: slice.pageSize,
            startOrdinal: slice.startOrdinal,
            endOrdinal: slice.endOrdinal,
            onPageSelected: (int page) => setState(() => _balancesPage = page),
            onPageSizeChanged: (int size) => setState(() {
              _pageSize = size;
              _balancesPage = 0;
              _historyPage = 0;
            }),
          );
        }
        final PersonBalanceSummary item = slice.items[index];
        final int net = item.netBalanceMinor;
        final String netText = net > 0
            ? 'They owe you ${formatMoney(net, currency: currency)}'
            : net < 0
            ? 'You owe ${formatMoney(-net, currency: currency)}'
            : 'Settled';
        final AppThemeColors colors = context.appColors;
        final Color netColor = net > 0
            ? colors.income
            : net < 0
            ? colors.brandStart
            : colors.textSecondary;
        final IconData statusIcon = net > 0
            ? Icons.south_west_rounded
            : net < 0
            ? Icons.north_east_rounded
            : AppIcons.checkedBox;

        return SurfaceCard(
          key: Key('splits-person-card-${item.personId}'),
          onTap: () => context.push('/splits/person/${item.personId}'),
          padding: const EdgeInsets.all(AppSpacing.x3),
          child: Row(
            children: <Widget>[
              CircleAvatar(
                radius: 20,
                backgroundColor: colors.orangePillSurface,
                child: Text(
                  item.personName.isEmpty
                      ? '?'
                      : item.personName.characters.first.toUpperCase(),
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: colors.orangePillText,
                  ),
                ),
              ),
              const SizedBox(width: AppSpacing.x3),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      item.personName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleMedium
                          ?.copyWith(fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'You owe ${formatMoney(item.youOweThemMinor, currency: currency)} · They owe ${formatMoney(item.theyOweYouMinor, currency: currency)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall
                          ?.copyWith(color: colors.textSecondary),
                    ),
                    Builder(
                      builder: (BuildContext context) {
                        final ExpenseDataState fullData = ref.read(
                          expenseDataProvider,
                        );
                        final PersonIncomeSummary pInc =
                            SharingCalculator.calculatePersonIncome(
                              transactions: fullData.transactions,
                              people: fullData.people,
                              personId: item.personId,
                            );
                        if (!pInc.hasAnyActivity) {
                          return const SizedBox.shrink();
                        }
                        return Text(
                          'Income from: ${formatMoney(pInc.totalReceivedFromPersonMinor, currency: currency)} · Income for: ${formatMoney(pInc.totalReceivedByPersonMinor, currency: currency)}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(
                                color: colors.income,
                                fontWeight: FontWeight.w600,
                              ),
                        );
                      },
                    ),
                    const SizedBox(height: 4),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Icon(statusIcon, size: 14, color: netColor),
                        const SizedBox(width: 4),
                        Flexible(
                          child: Text(
                            netText,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.bodySmall
                                ?.copyWith(
                                  color: netColor,
                                  fontWeight: FontWeight.w700,
                                ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              Icon(AppIcons.chevronRight, color: colors.labels),
            ],
          ),
        );
      },
    );
  }

  Widget _buildSettlementHistoryList(
    List<SettlementModel> items,
    ExpenseDataState data,
  ) {
    if (items.isEmpty) {
      return Padding(
        padding: const EdgeInsets.all(AppSpacing.x4),
        child: EmptyState(
          icon: AppIcons.history,
          title: 'No settlements recorded',
          message:
              'Tap Record payment below to log a partial or full settlement.',
          actionLabel: 'Record payment',
          onAction: () => showRecordSettlementSheet(context: context, ref: ref),
        ),
      );
    }

    final PaginatedSlice<SettlementModel> slice = ListPaginator.paginate(
      items,
      pageIndex: _historyPage,
      pageSize: _pageSize,
    );

    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.x4,
        AppSpacing.x1,
        AppSpacing.x4,
        96,
      ),
      itemCount: slice.items.length + 1,
      separatorBuilder: (BuildContext context, int index) =>
          const SizedBox(height: AppSpacing.x2),
      itemBuilder: (BuildContext context, int index) {
        if (index == slice.items.length) {
          return AppPaginationBar(
            key: const Key('splits-history-pagination-bar'),
            previousKey: const Key('splits-history-prev-btn'),
            nextKey: const Key('splits-history-next-btn'),
            currentPage: slice.pageIndex,
            totalPages: slice.totalPages,
            totalItems: slice.totalItems,
            pageSize: slice.pageSize,
            startOrdinal: slice.startOrdinal,
            endOrdinal: slice.endOrdinal,
            onPageSelected: (int page) => setState(() => _historyPage = page),
            onPageSizeChanged: (int size) => setState(() {
              _pageSize = size;
              _balancesPage = 0;
              _historyPage = 0;
            }),
          );
        }
        final SettlementModel s = slice.items[index];
        final String personName = SharingCalculator.displayNameForId(
          personId: s.personId,
          people: data.people,
        );
        final bool inbound = s.direction == SettlementDirection.personPaidYou;
        final AppThemeColors colors = context.appColors;
        return SurfaceCard(
          key: Key('settlement-history-card-${s.settlementId}'),
          padding: const EdgeInsets.all(AppSpacing.x3),
          child: Row(
            children: <Widget>[
              CircleAvatar(
                radius: 18,
                backgroundColor: inbound
                    ? colors.incomeSurface
                    : colors.orangePillSurface,
                child: Icon(
                  inbound ? AppIcons.income : AppIcons.expense,
                  size: 18,
                  color: inbound ? colors.income : colors.brandStart,
                ),
              ),
              const SizedBox(width: AppSpacing.x3),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      s.direction.labelWithPerson(personName),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodyMedium
                          ?.copyWith(fontWeight: FontWeight.w700),
                    ),
                    Text(
                      '${formatDate(s.settlementDate)}${s.note.isNotEmpty ? ' · ${s.note}' : ''}',
                      maxLines: 2,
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
                  Text(
                    formatMoney(s.amountMinor, currency: data.currency),
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: inbound ? colors.income : colors.brandStart,
                    ),
                  ),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      IconButton(
                        key: Key('edit-settlement-${s.settlementId}'),
                        tooltip: 'Edit settlement',
                        visualDensity: VisualDensity.compact,
                        onPressed: () => showRecordSettlementSheet(
                          context: context,
                          ref: ref,
                          existing: s,
                        ),
                        icon: const Icon(AppIcons.edit, size: 18),
                      ),
                      IconButton(
                        key: Key('delete-settlement-${s.settlementId}'),
                        tooltip: 'Delete settlement',
                        visualDensity: VisualDensity.compact,
                        onPressed: () => _deleteSettlement(s, personName),
                        icon: Icon(
                          AppIcons.delete,
                          size: 18,
                          color: colors.brandStart,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildRepaymentsList(ExpenseDataState data, String q) {
    final List<RepaymentModel> allRepayments = data.repayments;
    int totalPending = 0;
    int totalPartiallyPaid = 0;
    int totalPaid = 0;
    for (final RepaymentModel r in allRepayments) {
      switch (r.status) {
        case RepaymentStatus.pending:
          totalPending += r.remainingAmountMinor;
          break;
        case RepaymentStatus.partiallyPaid:
          totalPartiallyPaid += r.remainingAmountMinor;
          break;
        case RepaymentStatus.paid:
          totalPaid += r.returnedAmountMinor;
          break;
      }
    }

    final List<RepaymentModel> filtered =
        allRepayments
            .where((RepaymentModel r) {
              final bool statusOk = switch (_repaymentFilter) {
                _RepaymentFilter.all => true,
                _RepaymentFilter.pending => r.status == RepaymentStatus.pending,
                _RepaymentFilter.partiallyPaid =>
                  r.status == RepaymentStatus.partiallyPaid,
                _RepaymentFilter.paid => r.status == RepaymentStatus.paid,
              };
              if (!statusOk) return false;
              if (q.isNotEmpty) {
                final String personName = SharingCalculator.displayNameForId(
                  personId: r.personId,
                  people: data.people,
                );
                if (!personName.toLowerCase().contains(q)) return false;
              }
              return true;
            })
            .toList(growable: false)
          ..sort(
            (RepaymentModel a, RepaymentModel b) =>
                b.updatedAt.compareTo(a.updatedAt),
          );

    if (filtered.isEmpty) {
      return ListView(
        padding: const EdgeInsets.all(AppSpacing.x4),
        children: <Widget>[
          _RepaymentSummaryRow(
            pendingMinor: totalPending,
            partialMinor: totalPartiallyPaid,
            paidMinor: totalPaid,
            currency: data.currency,
          ),
          const SizedBox(height: AppSpacing.x3),
          EmptyState(
            icon: AppIcons.settleUp,
            title: 'No repayments to track',
            message: 'When adding Income from someone, choose "Yes, Return" to track money you need to return.',
            actionLabel: 'Add Income',
            onAction: () => context.go('/add?type=income'),
          ),
        ],
      );
    }

    final PaginatedSlice<RepaymentModel> slice = ListPaginator.paginate(
      filtered,
      pageIndex: _repaymentsPage,
      pageSize: _pageSize,
    );

    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.x4,
        AppSpacing.x1,
        AppSpacing.x4,
        96,
      ),
      itemCount: slice.items.length + 2,
      separatorBuilder: (BuildContext context, int index) =>
          const SizedBox(height: AppSpacing.x2),
      itemBuilder: (BuildContext context, int index) {
        if (index == 0) {
          return _RepaymentSummaryRow(
            pendingMinor: totalPending,
            partialMinor: totalPartiallyPaid,
            paidMinor: totalPaid,
            currency: data.currency,
          );
        }
        if (index == slice.items.length + 1) {
          return AppPaginationBar(
            key: const Key('splits-repayments-pagination-bar'),
            currentPage: slice.pageIndex,
            totalPages: slice.totalPages,
            totalItems: slice.totalItems,
            pageSize: slice.pageSize,
            startOrdinal: slice.startOrdinal,
            endOrdinal: slice.endOrdinal,
            onPageSelected: (int page) =>
                setState(() => _repaymentsPage = page),
            onPageSizeChanged: (int size) => setState(() {
              _pageSize = size;
              _repaymentsPage = 0;
            }),
          );
        }
        final RepaymentModel rep = slice.items[index - 1];
        final String personName = SharingCalculator.displayNameForId(
          personId: rep.personId,
          people: data.people,
        );
        final ExpenseTransaction? sourceTx = data.transactions
            .where(
              (ExpenseTransaction t) => t.id == rep.sourceIncomeTransactionId,
            )
            .firstOrNull;
        final List<RepaymentPaymentModel> repPayments =
            data.repaymentPayments
                .where(
                  (RepaymentPaymentModel p) => p.repaymentId == rep.repaymentId,
                )
                .toList(growable: false)
              ..sort(
                (RepaymentPaymentModel a, RepaymentPaymentModel b) =>
                    b.paymentDate.compareTo(a.paymentDate),
              );
        final DateTime? lastPayDate = repPayments.isNotEmpty
            ? repPayments.first.paymentDate
            : null;
        final (Color bg, Color fg) = switch (rep.status) {
          RepaymentStatus.pending => (
            context.appColors.orangePillSurface,
            context.appColors.brandStart,
          ),
          RepaymentStatus.partiallyPaid => (
            context.appColors.amberPillSurface,
            context.appColors.amberPillText,
          ),
          RepaymentStatus.paid => (
            context.appColors.incomeSurface,
            context.appColors.income,
          ),
        };

        return SurfaceCard(
          key: Key('repayment-card-${rep.repaymentId}'),
          onTap: () => context.push('/repayment/${rep.repaymentId}'),
          padding: const EdgeInsets.all(AppSpacing.x3),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      personName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleMedium
                          ?.copyWith(fontWeight: FontWeight.w700),
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: bg,
                      borderRadius: BorderRadius.circular(AppRadius.pill),
                    ),
                    child: Text(
                      rep.status.label,
                      style: TextStyle(
                        color: fg,
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.x1),
              Text(
                'Remaining: ${formatMoney(rep.remainingAmountMinor, currency: data.currency)} · '
                'Returned: ${formatMoney(rep.returnedAmountMinor, currency: data.currency)} of '
                '${formatMoney(rep.originalAmountMinor, currency: data.currency)}',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: context.appColors.textPrimary,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                'Income date: ${sourceTx != null ? formatDate(sourceTx.occurredAt) : 'Recorded'}'
                '${lastPayDate != null ? ' · Last repayment: ${formatDate(lastPayDate)}' : ''}',
                style: Theme.of(context).textTheme.bodySmall
                    ?.copyWith(color: context.appColors.textSecondary),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _RepaymentSummaryRow extends StatelessWidget {
  const _RepaymentSummaryRow({
    required this.pendingMinor,
    required this.partialMinor,
    required this.paidMinor,
    required this.currency,
  });

  final int pendingMinor;
  final int partialMinor;
  final int paidMinor;
  final String currency;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: <Widget>[
        Expanded(
          child: _MetricTile(
            label: 'Pending',
            value: formatMoney(pendingMinor, currency: currency),
            color: context.appColors.brandStart,
          ),
        ),
        const SizedBox(width: AppSpacing.x2),
        Expanded(
          child: _MetricTile(
            label: 'Partially Paid',
            value: formatMoney(partialMinor, currency: currency),
            color: context.appColors.amberPillText,
          ),
        ),
        const SizedBox(width: AppSpacing.x2),
        Expanded(
          child: _MetricTile(
            label: 'Total Paid',
            value: formatMoney(paidMinor, currency: currency),
            color: context.appColors.income,
          ),
        ),
      ],
    );
  }
}

class _MetricTile extends StatelessWidget {
  const _MetricTile({
    required this.label,
    required this.value,
    required this.color,
  });

  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(AppSpacing.x2),
      decoration: BoxDecoration(
        color: AppColors.mutedSurface,
        borderRadius: BorderRadius.circular(AppRadius.tile - 4),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.labelSmall
                ?.copyWith(color: AppColors.textSecondary, letterSpacing: 0),
          ),
          const SizedBox(height: 2),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              value,
              style: Theme.of(context).textTheme.titleMedium
                  ?.copyWith(fontWeight: FontWeight.w700, color: color),
            ),
          ),
        ],
      ),
    );
  }
}
