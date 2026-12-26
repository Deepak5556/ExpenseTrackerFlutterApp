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
import '../../../core/utils/validators.dart';
import '../../../core/widgets/common_ui.dart';
import '../../../core/widgets/design_system_widgets.dart';
import '../../../models/expense_transaction.dart';
import '../../../models/repayment_model.dart';
import '../../../models/repayment_payment_model.dart';
import '../../data/expense_data_provider.dart';
import '../../settings/appearance_preferences_controller.dart';

/// Displays an income-based Money-to-Return obligation, partial/full return
/// payment action, and editable/deletable repayment payment history.
class RepaymentDetailScreen extends ConsumerStatefulWidget {
  const RepaymentDetailScreen({required this.repaymentId, super.key});

  final String repaymentId;

  @override
  ConsumerState<RepaymentDetailScreen> createState() =>
      _RepaymentDetailScreenState();
}

class _RepaymentDetailScreenState extends ConsumerState<RepaymentDetailScreen> {
  Future<void> _openReturnPaymentSheet({
    required RepaymentModel repayment,
    required String personName,
    required String currency,
    RepaymentPaymentModel? editing,
    required int maxAllowedMinor,
  }) async {
    final bool saved =
        await showModalBottomSheet<bool>(
          context: context,
          isScrollControlled: true,
          showDragHandle: true,
          backgroundColor: context.appColors.pageBackground,
          builder: (_) => _ReturnPaymentSheet(
            repayment: repayment,
            personName: personName,
            currency: currency,
            editing: editing,
            maxAllowedMinor: maxAllowedMinor,
          ),
        ) ??
        false;
    if (saved && mounted) {
      AppFeedback.showSuccess(
        context,
        editing == null ? 'Return payment recorded' : 'Return payment updated',
      );
    }
  }

  Future<void> _deletePayment(
    RepaymentPaymentModel pay,
    String currency,
  ) async {
    final bool confirm = await AppFeedback.showConfirmationDialog(
      context,
      title: 'Delete return payment?',
      message:
          'Remove payment of ${formatMoney(pay.paymentAmountMinor, currency: currency)}? '
          'The remaining amount and repayment status will recalculate automatically.',
      confirmLabel: 'Delete',
      isDestructive: true,
    );
    if (!confirm || !mounted) return;
    try {
      await ref
          .read(expenseDataProvider.notifier)
          .deleteRepaymentPayment(pay.repaymentPaymentId);
      if (mounted) {
        final AppearancePreferencesState prefs = ref.read(
          appearancePreferencesProvider,
        );
        AppFeedback.showDeleteSuccess(
          context,
          'Return payment deleted',
          soundEnabled: prefs.deleteSoundEnabled,
          vibrationEnabled: prefs.deleteVibrationEnabled,
        );
      }
    } catch (error) {
      if (mounted) {
        AppFeedback.showError(
          context,
          error.toString().replaceFirst('FormatException: ', ''),
        );
      }
    }
  }

  Future<void> _deleteRepayment(
    RepaymentModel repayment,
    String personName,
    String currency,
  ) async {
    final bool confirm = await AppFeedback.showConfirmationDialog(
      context,
      title: 'Delete repayment obligation?',
      message:
          'Delete Money-to-Return record for $personName '
          '(${formatMoney(repayment.originalAmountMinor, currency: currency)} · Status: ${repayment.status.label})? '
          'Original income transaction history is preserved.',
      confirmLabel: 'Delete',
      isDestructive: true,
    );
    if (!confirm || !mounted) return;
    try {
      await ref
          .read(expenseDataProvider.notifier)
          .deleteRepayment(repayment.repaymentId);
      if (mounted) {
        final AppearancePreferencesState prefs = ref.read(
          appearancePreferencesProvider,
        );
        AppFeedback.showDeleteSuccess(
          context,
          'Repayment record deleted',
          soundEnabled: prefs.deleteSoundEnabled,
          vibrationEnabled: prefs.deleteVibrationEnabled,
        );
        Navigator.of(context).maybePop();
      }
    } catch (error) {
      if (mounted) {
        AppFeedback.showError(context, '$error');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final ExpenseDataState data = ref.watch(expenseDataProvider);
    final RepaymentModel? repayment = data.repayments
        .where((RepaymentModel r) => r.repaymentId == widget.repaymentId)
        .firstOrNull;

    if (repayment == null) {
      return Scaffold(
        backgroundColor: context.appColors.pageBackground,
        appBar: AppBar(title: const Text('Repayment Detail')),
        body: const Center(
          child: EmptyState(
            icon: AppIcons.settleUp,
            title: 'Repayment not found',
            message: 'This repayment record may have been removed.',
          ),
        ),
      );
    }

    final String personName = SharingCalculator.displayNameForId(
      personId: repayment.personId,
      people: data.people,
    );
    final ExpenseTransaction? sourceTx = data.transactions
        .where(
          (ExpenseTransaction t) => t.id == repayment.sourceIncomeTransactionId,
        )
        .firstOrNull;
    final List<RepaymentPaymentModel> payments =
        data.repaymentPayments
            .where(
              (RepaymentPaymentModel p) =>
                  p.repaymentId == repayment.repaymentId,
            )
            .toList(growable: false)
          ..sort(
            (RepaymentPaymentModel a, RepaymentPaymentModel b) =>
                b.paymentDate.compareTo(a.paymentDate),
          );

    final (Color badgeBg, Color badgeFg) = switch (repayment.status) {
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

    return Scaffold(
      backgroundColor: context.appColors.pageBackground,
      appBar: AppBar(
        title: Text('Return to $personName'),
        actions: <Widget>[
          IconButton(
            key: const Key('repayment-delete-btn'),
            tooltip: 'Delete repayment',
            onPressed: () =>
                _deleteRepayment(repayment, personName, data.currency),
            icon: const Icon(AppIcons.delete),
          ),
        ],
      ),
      floatingActionButton: repayment.remainingAmountMinor > 0
          ? FloatingActionButton.extended(
              key: const Key('repayment-return-payment-btn'),
              onPressed: () => _openReturnPaymentSheet(
                repayment: repayment,
                personName: personName,
                currency: data.currency,
                maxAllowedMinor: repayment.remainingAmountMinor,
              ),
              backgroundColor: context.appColors.brandStart,
              foregroundColor: Colors.white,
              icon: const Icon(AppIcons.settleUp),
              label: const Text('Return Payment'),
            )
          : null,
      body: ListView(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.x4,
          AppSpacing.x2,
          AppSpacing.x4,
          AppSpacing.x10,
        ),
        children: <Widget>[
          SurfaceCard(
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
                            personName,
                            style: Theme.of(context).textTheme.titleLarge
                                ?.copyWith(fontWeight: FontWeight.w700),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            sourceTx != null
                                ? '${sourceTx.title} · ${formatDate(sourceTx.occurredAt)}'
                                : 'Source income: ${repayment.sourceIncomeTransactionId}',
                            style: Theme.of(context).textTheme.bodySmall
                                ?.copyWith(
                                  color: context.appColors.textSecondary,
                                ),
                          ),
                        ],
                      ),
                    ),
                    Container(
                      key: const Key('repayment-status-badge'),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: badgeBg,
                        borderRadius: BorderRadius.circular(AppRadius.pill),
                      ),
                      child: Text(
                        repayment.status.label,
                        style: TextStyle(
                          color: badgeFg,
                          fontWeight: FontWeight.w700,
                          fontSize: 12,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.x3),
                Wrap(
                  spacing: AppSpacing.x2,
                  runSpacing: AppSpacing.x2,
                  children: <Widget>[
                    _MetricBox(
                      label: 'Original Amount',
                      value: formatMoney(
                        repayment.originalAmountMinor,
                        currency: data.currency,
                      ),
                    ),
                    _MetricBox(
                      label: 'Returned Amount',
                      value: formatMoney(
                        repayment.returnedAmountMinor,
                        currency: data.currency,
                      ),
                      color: context.appColors.income,
                    ),
                    _MetricBox(
                      label: 'Remaining Amount',
                      value: formatMoney(
                        repayment.remainingAmountMinor,
                        currency: data.currency,
                      ),
                      color: repayment.remainingAmountMinor > 0
                          ? context.appColors.brandStart
                          : context.appColors.income,
                    ),
                  ],
                ),
                if (sourceTx != null) ...<Widget>[
                  const SizedBox(height: AppSpacing.x2),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      key: const Key('repayment-view-source-income-btn'),
                      onPressed: () =>
                          context.push('/transaction/${sourceTx.id}'),
                      icon: const Icon(AppIcons.income, size: 16),
                      label: const Text('View Original Income'),
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.x4),
          CommonSectionHeader(
            title: 'RETURN PAYMENT HISTORY (${payments.length})',
          ),
          const SizedBox(height: AppSpacing.x2),
          if (payments.isEmpty)
            const SurfaceCard(
              child: EmptyState(
                icon: AppIcons.history,
                title: 'No return payments yet',
                message:
                    'Tap Return Payment to record full or partial returns.',
              ),
            )
          else
            SurfaceCard(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.x3,
                vertical: AppSpacing.x1,
              ),
              child: Column(
                children: <Widget>[
                  for (int i = 0; i < payments.length; i++) ...<Widget>[
                    if (i > 0)
                      Divider(height: 1, color: context.appColors.divider),
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        formatMoney(
                          payments[i].paymentAmountMinor,
                          currency: data.currency,
                        ),
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      subtitle: Text(
                        <String>[
                          formatDate(payments[i].paymentDate),
                          if (payments[i].paymentMethod.isNotEmpty)
                            payments[i].paymentMethod,
                          if (payments[i].notes.isNotEmpty) payments[i].notes,
                        ].join(' · '),
                      ),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          IconButton(
                            key: Key(
                              'repayment-payment-edit-${payments[i].repaymentPaymentId}',
                            ),
                            tooltip: 'Edit payment',
                            onPressed: () => _openReturnPaymentSheet(
                              repayment: repayment,
                              personName: personName,
                              currency: data.currency,
                              editing: payments[i],
                              maxAllowedMinor:
                                  repayment.remainingAmountMinor +
                                  payments[i].paymentAmountMinor,
                            ),
                            icon: const Icon(AppIcons.edit, size: 18),
                          ),
                          IconButton(
                            key: Key(
                              'repayment-payment-delete-${payments[i].repaymentPaymentId}',
                            ),
                            tooltip: 'Delete payment',
                            onPressed: () =>
                                _deletePayment(payments[i], data.currency),
                            icon: const Icon(AppIcons.delete, size: 18),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _MetricBox extends StatelessWidget {
  const _MetricBox({required this.label, required this.value, this.color});

  final String label;
  final String value;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.x3,
        vertical: AppSpacing.x2,
      ),
      decoration: BoxDecoration(
        color: context.appColors.mutedSurface,
        borderRadius: BorderRadius.circular(AppRadius.tile),
        border: Border.all(color: context.appColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Text(
            label,
            style: TextStyle(fontSize: 11, color: context.appColors.labels),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            style: TextStyle(
              fontWeight: FontWeight.w700,
              color: color ?? context.appColors.textPrimary,
            ),
          ),
        ],
      ),
    );
  }
}

class _ReturnPaymentSheet extends ConsumerStatefulWidget {
  const _ReturnPaymentSheet({
    required this.repayment,
    required this.personName,
    required this.currency,
    required this.maxAllowedMinor,
    this.editing,
  });

  final RepaymentModel repayment;
  final String personName;
  final String currency;
  final int maxAllowedMinor;
  final RepaymentPaymentModel? editing;

  @override
  ConsumerState<_ReturnPaymentSheet> createState() =>
      _ReturnPaymentSheetState();
}

class _ReturnPaymentSheetState extends ConsumerState<_ReturnPaymentSheet> {
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  late final TextEditingController _amountCtrl;
  late final TextEditingController _methodCtrl;
  late final TextEditingController _notesCtrl;
  late DateTime _paymentDate;
  bool _submitting = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final int initialMinor =
        widget.editing?.paymentAmountMinor ??
        widget.repayment.remainingAmountMinor;
    _amountCtrl = TextEditingController(
      text: (initialMinor / 100).toStringAsFixed(
        initialMinor % 100 == 0 ? 0 : 2,
      ),
    );
    _methodCtrl = TextEditingController(
      text: widget.editing?.paymentMethod ?? 'UPI',
    );
    _notesCtrl = TextEditingController(text: widget.editing?.notes ?? '');
    _paymentDate = widget.editing?.paymentDate ?? DateTime.now();
  }

  @override
  void dispose() {
    _amountCtrl.dispose();
    _methodCtrl.dispose();
    _notesCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_submitting || !_formKey.currentState!.validate()) return;
    final int? amountMinor = FormValidators.parseAmountMinor(_amountCtrl.text);
    if (amountMinor == null || amountMinor <= 0) {
      setState(() => _error = 'Enter a valid payment amount above zero.');
      return;
    }
    if (amountMinor > widget.maxAllowedMinor) {
      setState(
        () => _error =
            'Amount cannot exceed ${formatMoney(widget.maxAllowedMinor, currency: widget.currency)}.',
      );
      return;
    }

    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      final ExpenseDataController notifier = ref.read(
        expenseDataProvider.notifier,
      );
      if (widget.editing == null) {
        await notifier.recordRepaymentPayment(
          repaymentId: widget.repayment.repaymentId,
          amountMinor: amountMinor,
          paymentDate: _paymentDate,
          paymentMethod: _methodCtrl.text.trim(),
          notes: _notesCtrl.text.trim(),
        );
      } else {
        await notifier.updateRepaymentPayment(
          widget.editing!.copyWith(
            paymentAmountMinor: amountMinor,
            paymentDate: _paymentDate,
            paymentMethod: _methodCtrl.text.trim(),
            notes: _notesCtrl.text.trim(),
          ),
        );
      }
      if (mounted) Navigator.of(context).pop(true);
    } catch (error) {
      if (mounted) {
        setState(() {
          _submitting = false;
          _error = error.toString().replaceFirst('FormatException: ', '');
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final EdgeInsets insets = MediaQuery.viewInsetsOf(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(
        AppSpacing.x4,
        0,
        AppSpacing.x4,
        insets.bottom + AppSpacing.x4,
      ),
      child: Form(
        key: _formKey,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text(
                widget.editing == null
                    ? 'Return Payment to ${widget.personName}'
                    : 'Edit Return Payment (${widget.personName})',
                style: Theme.of(context).textTheme.titleLarge
                    ?.copyWith(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: AppSpacing.x2),
              Text(
                'Original: ${formatMoney(widget.repayment.originalAmountMinor, currency: widget.currency)} · '
                'Returned: ${formatMoney(widget.repayment.returnedAmountMinor, currency: widget.currency)} · '
                'Remaining: ${formatMoney(widget.repayment.remainingAmountMinor, currency: widget.currency)}',
                style: Theme.of(context).textTheme.bodySmall
                    ?.copyWith(color: context.appColors.textSecondary),
              ),
              const SizedBox(height: AppSpacing.x3),
              TextFormField(
                key: const Key('return-payment-amount-field'),
                controller: _amountCtrl,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: const InputDecoration(
                  labelText: 'Return Payment Amount',
                ),
                validator: FormValidators.validateAmount,
              ),
              const SizedBox(height: AppSpacing.x3),
              Row(
                children: <Widget>[
                  Expanded(
                    child: OutlinedButton.icon(
                      key: const Key('return-payment-date-btn'),
                      onPressed: _submitting
                          ? null
                          : () async {
                              final DateTime? picked = await showDatePicker(
                                context: context,
                                initialDate: _paymentDate,
                                firstDate: DateTime(2015),
                                lastDate: DateTime(DateTime.now().year + 5),
                              );
                              if (picked != null && mounted) {
                                setState(() => _paymentDate = picked);
                              }
                            },
                      icon: const Icon(AppIcons.calendar, size: 16),
                      label: Text(formatDate(_paymentDate)),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.x3),
              TextFormField(
                key: const Key('return-payment-method-field'),
                controller: _methodCtrl,
                decoration: const InputDecoration(
                  labelText: 'Payment Method (optional)',
                ),
              ),
              const SizedBox(height: AppSpacing.x3),
              TextFormField(
                key: const Key('return-payment-notes-field'),
                controller: _notesCtrl,
                decoration: const InputDecoration(
                  labelText: 'Notes (optional)',
                ),
                maxLength: FormValidators.maxNotesLength,
              ),
              if (_error != null) ...<Widget>[
                const SizedBox(height: AppSpacing.x2),
                Text(
                  _error!,
                  style: TextStyle(
                    color: context.appColors.error,
                    fontWeight: FontWeight.w600,
                    fontSize: 12.5,
                  ),
                ),
              ],
              const SizedBox(height: AppSpacing.x3),
              FilledButton(
                key: const Key('return-payment-submit-btn'),
                onPressed: _submitting ? null : _submit,
                child: Text(
                  _submitting
                      ? 'Saving…'
                      : (widget.editing == null
                            ? 'Confirm Return Payment'
                            : 'Save Payment Changes'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
