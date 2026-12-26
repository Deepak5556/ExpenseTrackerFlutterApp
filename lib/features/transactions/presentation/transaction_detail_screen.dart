import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/errors/app_failure.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_design_tokens.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/utils/app_feedback.dart';
import '../../../core/utils/date_formatters.dart';
import '../../../core/utils/money_formatter.dart';
import '../../../core/utils/sharing_calculator.dart';
import '../../../core/utils/text_capitalizer.dart';
import '../../../core/widgets/common_ui.dart';
import '../../../core/widgets/design_system_widgets.dart';
import '../../../core/widgets/responsive_layout.dart';
import '../../../core/utils/window_size_class.dart';
import '../../data/expense_data_provider.dart';
import '../../settings/appearance_preferences_controller.dart';
import '../../splits/presentation/record_settlement_sheet.dart';
import '../../../models/expense_allocation_model.dart';
import '../../../models/expense_transaction.dart';
import '../../../models/person_model.dart';
import '../../../models/repayment_model.dart';
import '../../../models/settlement_model.dart';
import '../application/transactions_controller.dart';

class TransactionDetailScreen extends ConsumerStatefulWidget {
  const TransactionDetailScreen({required this.transactionId, super.key});
  final String transactionId;

  @override
  ConsumerState<TransactionDetailScreen> createState() =>
      _TransactionDetailScreenState();
}

class _TransactionDetailScreenState
    extends ConsumerState<TransactionDetailScreen> {
  bool _isDeleting = false;

  @override
  void initState() {
    super.initState();
    Future<void>.microtask(_load);
  }

  Future<void> _load() async {
    final ExpenseDataController controller = ref.read(
      expenseDataProvider.notifier,
    );
    await controller.initialize();
    if (ref.read(expenseDataProvider).isConnected &&
        ref.read(expenseDataProvider).transactions.isEmpty) {
      try {
        await controller.refresh();
      } catch (_) {}
    }
  }

  @override
  Widget build(BuildContext context) {
    final ExpenseDataState data = ref.watch(expenseDataProvider);
    final ExpenseTransaction? item = _find(data);
    final bool income = item?.type == TransactionType.income;

    return Scaffold(
      backgroundColor: context.appColors.pageBackground,
      appBar: AppBar(
        title: const Text('Transaction details'),
        actions: <Widget>[
          if (item != null)
            IconButton(
              tooltip: 'Edit transaction',
              onPressed: _isDeleting
                  ? null
                  : () => context.push('/transaction/${item.id}/edit'),
              icon: const Icon(Icons.edit_outlined),
            ),
          if (item != null)
            IconButton(
              tooltip: 'Delete transaction',
              onPressed: _isDeleting ? null : () => _delete(context, item),
              icon: _isDeleting
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.delete_outline_rounded),
            ),
        ],
      ),
      body: item == null
          ? Center(
              child: data.loading
                  ? const CircularProgressIndicator()
                  : SurfaceCard(
                      child: EmptyState(
                        icon: Icons.receipt_long_outlined,
                        title: 'Transaction not available',
                        message: data.isConnected
                            ? data.error ??
                                  'Transaction ${widget.transactionId} was not found in the connected sheet.'
                            : 'Transaction ${widget.transactionId} is not loaded. Connect the spreadsheet that contains it.',
                        actionLabel: data.isConnected
                            ? null
                            : 'Connect spreadsheet',
                        onAction: data.isConnected
                            ? null
                            : () => context.push('/connect-spreadsheet'),
                      ),
                    ),
            )
          : ResponsiveListView(
              children: <Widget>[
                // GPay-style centered hero receipt header
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: AppSpacing.x3),
                  child: Column(
                    children: <Widget>[
                      Container(
                        width: 68,
                        height: 68,
                        decoration: BoxDecoration(
                          color: income
                              ? AppColors.incomeSurface
                              : AppColors.orangePillSurface,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: income
                                ? AppColors.income.withValues(alpha: 0.25)
                                : AppColors.brandStart.withValues(alpha: 0.2),
                            width: 2,
                          ),
                        ),
                        child: Center(
                          child: Text(
                            item.title.trim().isNotEmpty
                                ? item.title
                                      .trim()
                                      .characters
                                      .first
                                      .toUpperCase()
                                : '₹',
                            style: TextStyle(
                              fontSize: 26,
                              fontWeight: FontWeight.w700,
                              color: income
                                  ? AppColors.income
                                  : AppColors.brandStart,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: AppSpacing.x3),
                      Text(
                        income ? 'From ${item.title}' : 'Paid to ${item.title}',
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.w600,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      const SizedBox(height: AppSpacing.x2),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: AmountText(
                          minorUnits: income
                              ? item.amountMinor
                              : -item.amountMinor,
                          currency: data.currency,
                          style: Theme.of(context).textTheme.displayMedium
                              ?.copyWith(
                                color: income
                                    ? context.appColors.income
                                    : context.appColors.textPrimary,
                                fontWeight: FontWeight.w700,
                                fontFeatures: const <FontFeature>[
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                        ),
                      ),
                      const SizedBox(height: AppSpacing.x3),
                      Builder(
                        builder: (BuildContext context) {
                          final bool isPending = data.pendingSyncTransactionIds
                              .contains(item.id.trim());
                          final Color pillBg = isPending
                              ? context.appColors.amberPillSurface
                              : context.appColors.incomeSurface;
                          final Color pillFg = isPending
                              ? context.appColors.amberPillText
                              : context.appColors.income;
                          return Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 7,
                            ),
                            decoration: BoxDecoration(
                              color: pillBg,
                              borderRadius: BorderRadius.circular(
                                AppRadius.pill,
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: <Widget>[
                                Icon(
                                  isPending
                                      ? Icons.cloud_queue_rounded
                                      : Icons.check_circle_rounded,
                                  size: 16,
                                  color: pillFg,
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  '${isPending ? 'Saved locally (pending sync)' : 'Completed'} · ${formatDate(item.occurredAt)}, ${formatTime24h(item.occurredAt)}',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: pillFg,
                                  ),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: AppSpacing.x2),
                // GPay-style unified receipt card
                Container(
                  decoration: BoxDecoration(
                    color: context.appColors.card,
                    borderRadius: BorderRadius.circular(AppRadius.card),
                    border: Border.all(color: context.appColors.border),
                    boxShadow: AppShadows.card,
                  ),
                  child: Column(
                    children: <Widget>[
                      Padding(
                        padding: const EdgeInsets.fromLTRB(
                          AppSpacing.x4,
                          AppSpacing.x4,
                          AppSpacing.x4,
                          AppSpacing.x3,
                        ),
                        child: Row(
                          children: <Widget>[
                            Container(
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                color: context.appColors.mutedSurface,
                                borderRadius: BorderRadius.circular(
                                  AppRadius.tile,
                                ),
                                border: Border.all(
                                  color: context.appColors.border,
                                ),
                              ),
                              child: Icon(
                                item.paymentMethod.isNotEmpty
                                    ? Icons.account_balance_wallet_outlined
                                    : Icons.category_outlined,
                                size: 20,
                                color: context.appColors.brandStart,
                              ),
                            ),
                            const SizedBox(width: AppSpacing.x3),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: <Widget>[
                                  Text(
                                    item.paymentMethod.isNotEmpty
                                        ? TextCapitalizer.label(
                                            item.paymentMethod,
                                          )
                                        : 'Recorded in Sheet',
                                    style: Theme.of(context)
                                        .textTheme
                                        .titleSmall
                                        ?.copyWith(fontWeight: FontWeight.w700),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    '${income ? 'Income' : 'Expense'} · ${TextCapitalizer.label(item.categoryName)}',
                                    style: Theme.of(context).textTheme.bodySmall
                                        ?.copyWith(
                                          color:
                                              context.appColors.textSecondary,
                                        ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      Divider(height: 1, color: context.appColors.divider),
                      Padding(
                        padding: const EdgeInsets.all(AppSpacing.x4),
                        child: Column(
                          children: <Widget>[
                            _DetailRow(
                              label: 'Title',
                              value: item.title,
                              icon: Icons.label_outline_rounded,
                            ),
                            Divider(
                              height: 1,
                              color: context.appColors.divider,
                            ),
                            _DetailRow(
                              label: 'Category',
                              value: TextCapitalizer.label(item.categoryName),
                              icon: Icons.category_outlined,
                            ),
                            Divider(
                              height: 1,
                              color: context.appColors.divider,
                            ),
                            _DetailRow(
                              label: 'Date & time',
                              value:
                                  '${formatDate(item.occurredAt)} · ${formatTime24h(item.occurredAt)}',
                              icon: Icons.schedule_rounded,
                            ),
                            if (item.type ==
                                TransactionType.expense) ...<Widget>[
                              Divider(
                                height: 1,
                                color: context.appColors.divider,
                              ),
                              Builder(
                                builder: (BuildContext context) {
                                  final SharingDashboardSummary sharingSummary =
                                      ref.watch(sharingSummaryProvider);
                                  final List<SharedExpenseShareDetail> shares =
                                      sharingSummary.sharesByTransactionId[item
                                          .id] ??
                                      const <SharedExpenseShareDetail>[];
                                  final String resolvedPaidBy =
                                      item.paidById.isNotEmpty
                                      ? SharingCalculator.displayNameForId(
                                          personId: item.paidById,
                                          people: data.people,
                                          fallbackName: item.paidBy,
                                        )
                                      : (item.paidBy.trim().isEmpty
                                            ? 'Me'
                                            : item.paidBy.trim());
                                  final String resolvedPaidFor =
                                      shares.isNotEmpty
                                      ? shares
                                            .map(
                                              (SharedExpenseShareDetail s) =>
                                                  s.personName,
                                            )
                                            .join(', ')
                                      : (item.paidFor.trim().isEmpty
                                            ? 'Me'
                                            : item.paidFor.trim());
                                  return Column(
                                    children: <Widget>[
                                      _DetailRow(
                                        label: 'Paid by',
                                        value: resolvedPaidBy,
                                        icon: AppIcons.payer,
                                      ),
                                      Divider(
                                        height: 1,
                                        color: context.appColors.divider,
                                      ),
                                      _DetailRow(
                                        label: 'Paid for',
                                        value: resolvedPaidFor,
                                        icon: AppIcons.people,
                                      ),
                                    ],
                                  );
                                },
                              ),
                            ],
                            if (item.type ==
                                TransactionType.income) ...<Widget>[
                              if (item.incomeById.trim().isNotEmpty ||
                                  item.incomeFrom
                                      .trim()
                                      .isNotEmpty) ...<Widget>[
                                Divider(
                                  height: 1,
                                  color: context.appColors.divider,
                                ),
                                _DetailRow(
                                  label: item.incomeById.trim().isNotEmpty
                                      ? 'Income by'
                                      : 'Legacy source',
                                  value: item.incomeById.trim().isNotEmpty
                                      ? SharingCalculator.displayNameForId(
                                          personId: item.incomeById,
                                          people: data.people,
                                          fallbackName: item.incomeFrom,
                                        )
                                      : item.incomeFrom.trim(),
                                  icon: AppIcons.payer,
                                ),
                              ],
                              Divider(
                                height: 1,
                                color: context.appColors.divider,
                              ),
                              _DetailRow(
                                label: 'Income for',
                                value: SharingCalculator.displayNameForId(
                                  personId: item.receivedById.trim().isNotEmpty
                                      ? item.receivedById
                                      : PersonModel.selfId,
                                  people: data.people,
                                ),
                                icon: AppIcons.income,
                              ),
                              if (item.incomeRelationshipType ==
                                  IncomeRelationshipType
                                      .settlementRepayment) ...<Widget>[
                                Divider(
                                  height: 1,
                                  color: context.appColors.divider,
                                ),
                                const _DetailRow(
                                  label: 'Classification',
                                  value: 'Linked Settlement Repayment (updates split balance)',
                                  icon: AppIcons.settleUp,
                                ),
                              ] else if (item.incomeRelationshipType ==
                                  IncomeRelationshipType.repayable) ...<Widget>[
                                Divider(
                                  height: 1,
                                  color: context.appColors.divider,
                                ),
                                Builder(
                                  builder: (BuildContext context) {
                                    final RepaymentModel? rep = data.repayments
                                        .where(
                                          (RepaymentModel r) =>
                                              r.sourceIncomeTransactionId ==
                                              item.id,
                                        )
                                        .firstOrNull;
                                    final String repInfo = rep == null
                                        ? 'Repayable (Included in Settlements · You Owe)'
                                        : '${rep.status.label} · Remaining ${formatMoney(rep.remainingAmountMinor, currency: data.currency)} (You Owe)';
                                    return _DetailRow(
                                      label: 'Repayment Status',
                                      value: repInfo,
                                      icon: AppIcons.settleUp,
                                      trailing: rep == null
                                          ? null
                                          : TextButton(
                                              key: const Key(
                                                'tx-detail-view-repayment-btn',
                                              ),
                                              onPressed: () => context.push(
                                                '/repayment/${rep.repaymentId}',
                                              ),
                                              child: const Text('Return'),
                                            ),
                                    );
                                  },
                                ),
                              ],
                            ],
                            if (item.notes.isNotEmpty) ...<Widget>[
                              Divider(
                                height: 1,
                                color: context.appColors.divider,
                              ),
                              _DetailRow(
                                label: 'Notes',
                                value: item.notes,
                                icon: Icons.notes_rounded,
                              ),
                            ],
                            Divider(
                              height: 1,
                              color: context.appColors.divider,
                            ),
                            _DetailRow(
                              label: 'Transaction ID',
                              value: item.id,
                              icon: Icons.fingerprint_rounded,
                              trailing: IconButton(
                                tooltip: 'Copy transaction ID',
                                visualDensity: VisualDensity.compact,
                                onPressed: () async {
                                  await Clipboard.setData(
                                    ClipboardData(text: item.id),
                                  );
                                  if (context.mounted) {
                                    AppFeedback.showSuccess(
                                      context,
                                      'Transaction ID copied',
                                    );
                                  }
                                },
                                icon: Icon(
                                  Icons.copy_rounded,
                                  size: 16,
                                  color: context.appColors.textSecondary,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                if (item.type == TransactionType.expense)
                  Builder(
                    builder: (BuildContext context) {
                      final SharingDashboardSummary sharing = ref.watch(
                        sharingSummaryProvider,
                      );
                      final List<SharedExpenseShareDetail> shares =
                          sharing.sharesByTransactionId[item.id] ??
                          const <SharedExpenseShareDetail>[];
                      final bool showSplitCard =
                          shares.length > 1 ||
                          (shares.length == 1 &&
                              shares.single.personId != shares.single.payerId);
                      if (!showSplitCard) return const SizedBox.shrink();
                      return Padding(
                        padding: const EdgeInsets.only(top: AppSpacing.x4),
                        child: CommonCard(
                          key: const Key('tx-detail-split-breakdown'),
                          title: 'Split breakdown (${item.splitMethod.label})',
                          child: Column(
                            children: <Widget>[
                              for (
                                int i = 0;
                                i < shares.length;
                                i++
                              ) ...<Widget>[
                                if (i > 0)
                                  Divider(
                                    height: 1,
                                    color: context.appColors.divider,
                                  ),
                                _ShareDetailTile(
                                  share: shares[i],
                                  currency: data.currency,
                                  onRecordPayment:
                                      (shares[i].remainingMinor > 0 &&
                                          ((shares[i].payerId ==
                                                      PersonModel.selfId &&
                                                  shares[i].personId !=
                                                      PersonModel.selfId) ||
                                              (shares[i].payerId !=
                                                      PersonModel.selfId &&
                                                  shares[i].personId ==
                                                      PersonModel.selfId)))
                                      ? () {
                                          final bool youArePayer =
                                              shares[i].payerId ==
                                              PersonModel.selfId;
                                          showRecordSettlementSheet(
                                            context: context,
                                            ref: ref,
                                            initialPersonId: youArePayer
                                                ? shares[i].personId
                                                : shares[i].payerId,
                                            initialDirection: youArePayer
                                                ? SettlementDirection
                                                      .personPaidYou
                                                : SettlementDirection
                                                      .youPaidPerson,
                                            initialAmountMinor:
                                                shares[i].remainingMinor,
                                            relatedTransactionId: item.id,
                                          );
                                        }
                                      : null,
                                ),
                              ],
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                const SizedBox(height: AppSpacing.x4),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: _isDeleting
                            ? null
                            : () =>
                                  context.push('/transaction/${item.id}/edit'),
                        icon: const Icon(Icons.edit_outlined),
                        label: const Text('Edit transaction'),
                      ),
                    ),
                    const SizedBox(width: AppSpacing.x3),
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: context.appColors.danger,
                        side: BorderSide(
                          color: context.appColors.danger.withValues(
                            alpha: 0.45,
                          ),
                        ),
                      ),
                      onPressed: _isDeleting
                          ? null
                          : () => _delete(context, item),
                      icon: _isDeleting
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.delete_outline_rounded),
                      label: Text(_isDeleting ? 'Deleting...' : 'Delete'),
                    ),
                  ],
                ),
              ],
            ),
    );
  }

  ExpenseTransaction? _find(ExpenseDataState data) {
    for (final ExpenseTransaction item in data.transactions) {
      if (item.id == widget.transactionId) return item;
    }
    return null;
  }

  Future<void> _delete(BuildContext context, ExpenseTransaction item) async {
    if (_isDeleting) return;
    final ExpenseDataState currentData = ref.read(expenseDataProvider);
    final String currency = currentData.currency;
    final bool hasLinkedSettlement =
        item.relatedSettlementId.trim().isNotEmpty ||
        currentData.settlements.any(
          (SettlementModel s) =>
              s.relatedTransactionId.trim() == item.id.trim(),
        );
    final RepaymentModel? linkedRepayment = currentData.repayments
        .where(
          (RepaymentModel r) =>
              r.sourceIncomeTransactionId.trim() == item.id.trim(),
        )
        .firstOrNull;
    final String impactMessage = linkedRepayment != null
        ? '“${item.title}” (${formatMoney(item.amountMinor, currency: currency)}) is linked to a Money-to-Return repayment (${linkedRepayment.status.label}, ${formatMoney(linkedRepayment.returnedAmountMinor, currency: currency)} returned). Deleting this transaction will also remove the linked repayment and payment history.'
        : hasLinkedSettlement
        ? '“${item.title}” (${formatMoney(item.amountMinor, currency: currency)}) is linked to a recorded settlement payment. Deleting this transaction will also remove the linked settlement and recalculate balances.'
        : '“${item.title}” (${formatMoney(item.amountMinor, currency: currency)}) will be deleted from your Google Sheet.';
    final bool confirmed = await AppFeedback.showConfirmationDialog(
      context,
      title: 'Delete transaction?',
      message: impactMessage,
      confirmLabel: 'Delete',
      isDestructive: true,
    );
    if (!confirmed || !mounted) return;
    setState(() => _isDeleting = true);
    try {
      await ref.read(expenseDataProvider.notifier).deleteTransaction(item.id);
      ref.invalidate(transactionsControllerProvider);
      if (context.mounted) {
        final AppearancePreferencesState prefs = ref.read(
          appearancePreferencesProvider,
        );
        AppFeedback.showDeleteSuccess(
          context,
          'Transaction deleted',
          soundEnabled: prefs.deleteSoundEnabled,
          vibrationEnabled: prefs.deleteVibrationEnabled,
        );
        context.go('/journal');
      }
    } catch (error) {
      if (context.mounted) {
        setState(() => _isDeleting = false);
        final String reason = mapGoogleFailure(error).message;
        AppFeedback.showError(context, reason);
      }
    }
  }
}

class _DetailRow extends StatelessWidget {
  const _DetailRow({
    required this.label,
    required this.value,
    required this.icon,
    this.trailing,
  });

  final String label;
  final String value;
  final IconData icon;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 12),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: <Widget>[
        Icon(icon, color: AppColors.labels, size: 19),
        const SizedBox(width: AppSpacing.x3),
        ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: context.responsiveValue(compact: 96, medium: 140),
          ),
          child: Text(
            label,
            style: Theme.of(context).textTheme.bodyMedium
                ?.copyWith(color: AppColors.textSecondary),
          ),
        ),
        Expanded(
          child: SelectableText(
            value,
            textAlign: TextAlign.end,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              fontWeight: FontWeight.w500,
              color: AppColors.textPrimary,
            ),
          ),
        ),
        if (trailing != null) ...<Widget>[const SizedBox(width: 4), trailing!],
      ],
    ),
  );
}

class _ShareDetailTile extends StatelessWidget {
  const _ShareDetailTile({
    required this.share,
    required this.currency,
    this.onRecordPayment,
  });

  final SharedExpenseShareDetail share;
  final String currency;
  final VoidCallback? onRecordPayment;

  @override
  Widget build(BuildContext context) {
    final (Color bg, Color fg, IconData icon) = switch (share.status) {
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

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.x2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: <Widget>[
          CircleAvatar(
            radius: 18,
            backgroundColor: bg,
            child: Icon(icon, size: 18, color: fg),
          ),
          const SizedBox(width: AppSpacing.x3),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  share.personName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodyMedium
                      ?.copyWith(fontWeight: FontWeight.w700),
                ),
                Text(
                  share.status == AllocationPaymentStatus.partiallyPaid
                      ? 'Paid ${formatMoney(share.paidMinor, currency: currency)} · Remaining ${formatMoney(share.remainingMinor, currency: currency)}'
                      : '${share.status.label} · Share ${formatMoney(share.shareMinor, currency: currency)}',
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
              Text(
                formatMoney(share.shareMinor, currency: currency),
                style: Theme.of(context).textTheme.bodyMedium
                    ?.copyWith(fontWeight: FontWeight.w700),
              ),
              if (onRecordPayment != null)
                TextButton(
                  onPressed: onRecordPayment,
                  style: TextButton.styleFrom(
                    minimumSize: const Size(48, 32),
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  child: const Text('Record payment'),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
