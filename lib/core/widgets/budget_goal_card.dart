import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../features/data/expense_data_provider.dart';
import '../theme/app_colors.dart';
import '../theme/app_design_tokens.dart';
import '../utils/app_feedback.dart';
import '../utils/financial_summary.dart';
import '../utils/money_formatter.dart';
import '../utils/validators.dart';
import 'design_system_widgets.dart';

Future<void> showSetBudgetGoalSheet(
  BuildContext context,
  WidgetRef ref, {
  required int currentBudgetMinor,
  required String currency,
}) async {
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: AppColors.card,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (BuildContext sheetContext) => _BudgetGoalSheet(
      currentBudgetMinor: currentBudgetMinor,
      currency: currency,
      onSave: (int minor) =>
          ref.read(expenseDataProvider.notifier).setMonthlyBudgetGoal(minor),
      onSuccessMessage: (String message) =>
          AppFeedback.showSuccess(context, message),
    ),
  );
}

class _BudgetGoalSheet extends StatefulWidget {
  const _BudgetGoalSheet({
    required this.currentBudgetMinor,
    required this.currency,
    required this.onSave,
    required this.onSuccessMessage,
  });

  final int currentBudgetMinor;
  final String currency;
  final Future<void> Function(int minor) onSave;
  final void Function(String message) onSuccessMessage;

  @override
  State<_BudgetGoalSheet> createState() => _BudgetGoalSheetState();
}

class _BudgetGoalSheetState extends State<_BudgetGoalSheet> {
  late final TextEditingController _controller;
  String? _validationError;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(
      text: widget.currentBudgetMinor > 0
          ? (widget.currentBudgetMinor / 100).toStringAsFixed(
              widget.currentBudgetMinor % 100 == 0 ? 0 : 2,
            )
          : '',
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _submitClear() async {
    setState(() => _saving = true);
    try {
      await widget.onSave(0);
      if (mounted) {
        Navigator.of(context).pop();
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _saving = false;
          _validationError = error.toString();
        });
      }
    }
  }

  Future<void> _submitSave() async {
    final String raw = _controller.text.trim();
    final int? minor = FormValidators.parseAmountMinor(raw);
    if (minor == null || minor <= 0) {
      setState(
        () => _validationError = 'Enter a valid positive budget amount.',
      );
      return;
    }
    setState(() => _saving = true);
    try {
      await widget.onSave(minor);
      if (mounted) {
        Navigator.of(context).pop();
        widget.onSuccessMessage('Monthly budget goal saved');
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _saving = false;
          _validationError = error
              .toString()
              .replaceFirst('Bad state: ', '')
              .replaceFirst('Exception: ', '');
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final EdgeInsets viewInsets = MediaQuery.viewInsetsOf(context);
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        AppSpacing.x4,
        AppSpacing.x1,
        AppSpacing.x4,
        viewInsets.bottom + AppSpacing.x5,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Text(
            'Monthly budget goal',
            style: Theme.of(context).textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Track monthly spending against this target on Dashboard and Analytics.',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: AppColors.textSecondary,
            ),
          ),
          const SizedBox(height: AppSpacing.x4),
          TextField(
            key: const Key('budget-goal-amount-field'),
            controller: _controller,
            keyboardType: const TextInputType.numberWithOptions(
              decimal: true,
            ),
            inputFormatters: FormValidators.amountInputFormatters(),
            decoration: InputDecoration(
              labelText: 'Monthly budget limit',
              prefixText: '${currencySymbol(widget.currency)} ',
              errorText: _validationError,
            ),
            onChanged: (_) {
              if (_validationError != null) {
                setState(() => _validationError = null);
              }
            },
          ),
          const SizedBox(height: AppSpacing.x4),
          Row(
            children: <Widget>[
              if (widget.currentBudgetMinor > 0) ...<Widget>[
                TextButton(
                  onPressed: _saving ? null : _submitClear,
                  child: const Text('Clear goal'),
                ),
                const SizedBox(width: AppSpacing.x2),
              ],
              const Spacer(),
              TextButton(
                onPressed: _saving ? null : () => Navigator.of(context).pop(),
                child: const Text('Cancel'),
              ),
              const SizedBox(width: AppSpacing.x2),
              FilledButton(
                key: const Key('budget-goal-save-btn'),
                onPressed: _saving ? null : _submitSave,
                child: _saving
                    ? const SizedBox.square(
                        dimension: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Text('Save goal'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Budget goal banner card shared across Home Dashboard and Analytics.
class BudgetGoalCard extends ConsumerWidget {
  const BudgetGoalCard({
    required this.spentMinor,
    required this.monthlyBudgetMinor,
    required this.currency,
    this.isConnected = true,
    super.key,
  });

  final int spentMinor;
  final int monthlyBudgetMinor;
  final String currency;
  final bool isConnected;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final BudgetGoalProgress progress = evaluateBudgetGoal(
      spentMinor: spentMinor,
      monthlyBudgetMinor: monthlyBudgetMinor,
    );

    if (progress.level == BudgetThresholdLevel.none) {
      return SurfaceCard(
        key: const Key('budget-goal-empty-card'),
        child: Row(
          children: <Widget>[
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: AppColors.orangePillSurface,
                borderRadius: BorderRadius.circular(14),
              ),
              child: const Icon(
                Icons.savings_outlined,
                color: AppColors.brandStart,
              ),
            ),
            const SizedBox(width: AppSpacing.x3),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    'Budget',
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Set your monthly budget goal',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: AppColors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
            IconButton.filledTonal(
              key: const Key('budget-goal-add-btn'),
              tooltip: 'Set monthly budget goal',
              onPressed: isConnected
                  ? () => showSetBudgetGoalSheet(
                      context,
                      ref,
                      currentBudgetMinor: monthlyBudgetMinor,
                      currency: currency,
                    )
                  : null,
              icon: const Icon(Icons.add_rounded),
            ),
          ],
        ),
      );
    }

    final (
      Color barColor,
      Color trackColor,
      Color badgeBg,
      Color badgeFg,
      String badgeText,
    ) = switch (progress.level) {
      BudgetThresholdLevel.exceeded => (
        const Color(0xFFD32F2F),
        const Color(0xFFFDECEC),
        const Color(0xFFFDECEC),
        const Color(0xFFC62828),
        'Over budget',
      ),
      BudgetThresholdLevel.warning => (
        AppColors.amber,
        AppColors.amberPillSurface,
        AppColors.amberPillSurface,
        AppColors.amberPillText,
        'Near limit',
      ),
      BudgetThresholdLevel.normal || BudgetThresholdLevel.none => (
        AppColors.income,
        AppColors.incomeSurface,
        AppColors.incomeSurface,
        AppColors.income,
        'On track',
      ),
    };

    return SurfaceCard(
      key: const Key('budget-goal-progress-card'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(Icons.track_changes_rounded, color: barColor, size: 20),
              const SizedBox(width: AppSpacing.x2),
              Expanded(
                child: Text(
                  'Monthly budget goal',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(width: AppSpacing.x2),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: badgeBg,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Text(
                  '$badgeText · ${progress.percent}%',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: badgeFg,
                  ),
                ),
              ),
              const SizedBox(width: 4),
              IconButton(
                key: const Key('budget-goal-edit-btn'),
                tooltip: 'Edit monthly budget goal',
                visualDensity: VisualDensity.compact,
                onPressed: isConnected
                    ? () => showSetBudgetGoalSheet(
                        context,
                        ref,
                        currentBudgetMinor: monthlyBudgetMinor,
                        currency: currency,
                      )
                    : null,
                icon: const Icon(Icons.edit_outlined, size: 18),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.x2),
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: LinearProgressIndicator(
              key: const Key('budget-goal-progress-bar'),
              minHeight: 10,
              value: progress.ratio.clamp(0.0, 1.0),
              color: barColor,
              backgroundColor: trackColor,
            ),
          ),
          const SizedBox(height: AppSpacing.x2),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: <Widget>[
              Text(
                '${formatMoney(progress.spentMinor, currency: currency)} spent',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: badgeFg,
                  fontWeight: FontWeight.w600,
                ),
              ),
              Text(
                'Goal ${formatMoney(progress.budgetMinor, currency: currency)}',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: AppColors.textSecondary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
