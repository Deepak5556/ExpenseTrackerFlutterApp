import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_design_tokens.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/utils/app_feedback.dart';
import '../../../core/utils/date_formatters.dart';
import '../../../core/utils/money_formatter.dart';
import '../../../core/utils/sharing_calculator.dart';
import '../../../core/widgets/common_ui.dart';
import '../../../core/widgets/person_picker_sheets.dart';
import '../../../models/person_model.dart';
import '../../../models/settlement_model.dart';
import '../../data/expense_data_provider.dart';

/// Opens the Record Payment / Edit Settlement modal sheet, allowing the user to
/// record a settlement with duplicate/over-settlement protection.
Future<SettlementModel?> showRecordSettlementSheet({
  required BuildContext context,
  required WidgetRef ref,
  String? initialPersonId,
  SettlementDirection? initialDirection,
  int? initialAmountMinor,
  String relatedTransactionId = '',
  SettlementModel? existing,
}) {
  return showCommonBottomSheet<SettlementModel>(
    context: context,
    builder: (BuildContext ctx) => _RecordSettlementSheet(
      initialPersonId: initialPersonId,
      initialDirection: initialDirection,
      initialAmountMinor: initialAmountMinor,
      relatedTransactionId: relatedTransactionId,
      existing: existing,
    ),
  );
}

class _RecordSettlementSheet extends ConsumerStatefulWidget {
  const _RecordSettlementSheet({
    required this.initialPersonId,
    required this.initialDirection,
    required this.initialAmountMinor,
    required this.relatedTransactionId,
    this.existing,
  });

  final String? initialPersonId;
  final SettlementDirection? initialDirection;
  final int? initialAmountMinor;
  final String relatedTransactionId;
  final SettlementModel? existing;

  @override
  ConsumerState<_RecordSettlementSheet> createState() =>
      _RecordSettlementSheetState();
}

class _RecordSettlementSheetState
    extends ConsumerState<_RecordSettlementSheet> {
  final TextEditingController _amountController = TextEditingController();
  final TextEditingController _noteController = TextEditingController();
  String? _personId;
  late SettlementDirection _direction;
  late DateTime _date;
  bool _saving = false;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    final SettlementModel? existing = widget.existing;
    _personId = existing?.personId ?? widget.initialPersonId;
    _direction =
        existing?.direction ??
        widget.initialDirection ??
        SettlementDirection.personPaidYou;
    _date = existing?.settlementDate ?? DateTime.now();
    _noteController.text = existing?.note ?? '';
    final int? seedMinor = existing?.amountMinor ?? widget.initialAmountMinor;
    if (seedMinor != null && seedMinor > 0) {
      _amountController.text = (seedMinor / 100).toStringAsFixed(
        seedMinor % 100 == 0 ? 0 : 2,
      );
    }
  }

  @override
  void dispose() {
    _amountController.dispose();
    _noteController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final String? pid = _personId;
    if (pid == null || pid.isEmpty || pid == PersonModel.selfId) {
      setState(() => _errorText = 'Please select a person.');
      return;
    }
    final double? parsed = double.tryParse(
      _amountController.text.trim().replaceAll(',', ''),
    );
    final int amountMinor = parsed == null ? 0 : (parsed * 100).round();
    if (amountMinor <= 0) {
      setState(() => _errorText = 'Enter a valid amount greater than zero.');
      return;
    }

    if (widget.existing != null) {
      final bool confirmedEdit = await AppFeedback.showConfirmationDialog(
        context,
        title: 'Save settlement changes?',
        message: 'Update this settlement record? Balances will recalculate automatically.',
        confirmLabel: 'Save',
      );
      if (!confirmedEdit || !mounted) return;
    }

    setState(() {
      _saving = true;
      _errorText = null;
    });
    final ExpenseDataController controller = ref.read(
      expenseDataProvider.notifier,
    );
    try {
      final SettlementModel? result;
      if (widget.existing != null) {
        final SettlementModel updated = widget.existing!.copyWith(
          personId: pid,
          amountMinor: amountMinor,
          direction: _direction,
          settlementDate: _date,
          note: _noteController.text.trim(),
        );
        await controller.updateSettlement(updated);
        result = updated;
      } else {
        result = await controller.recordSettlement(
          personId: pid,
          amountMinor: amountMinor,
          direction: _direction,
          settlementDate: _date,
          note: _noteController.text.trim(),
          relatedTransactionId: widget.relatedTransactionId,
        );
      }
      if (mounted) {
        AppFeedback.showSuccess(
          context,
          widget.existing != null
              ? 'Settlement updated'
              : 'Payment recorded successfully',
        );
        Navigator.pop(context, result);
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _saving = false;
          _errorText = error
              .toString()
              .replaceFirst('FormatException: ', '')
              .replaceFirst('Bad state: ', '')
              .replaceFirst('Exception: ', '');
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final ExpenseDataState data = ref.watch(expenseDataProvider);
    final SharingDashboardSummary summary = ref.watch(sharingSummaryProvider);
    final List<PersonModel> externalPeople = data.people
        .where((PersonModel p) => !p.isSelf && p.isActive)
        .toList(growable: false);

    final String personName = _personId == null || _personId!.isEmpty
        ? 'Select person'
        : SharingCalculator.displayNameForId(
            personId: _personId!,
            people: data.people,
          );
    final PersonBalanceSummary? personBalance = _personId == null
        ? null
        : summary.summaryForPerson(_personId!);
    final int suggestedMaxMinor =
        _direction == SettlementDirection.personPaidYou
        ? (personBalance?.theyOweYouMinor ?? 0)
        : (personBalance?.youOweThemMinor ?? 0);

    return Padding(
      padding: EdgeInsets.fromLTRB(
        AppSpacing.x4,
        0,
        AppSpacing.x4,
        MediaQuery.viewInsetsOf(context).bottom + AppSpacing.x5,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text(
              widget.existing != null ? 'Edit settlement' : 'Record payment',
              style: Theme.of(context).textTheme.titleLarge
                  ?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: AppSpacing.x3),
            CommonSelectorField(
              key: const Key('settlement-person-selector'),
              label: 'PERSON',
              leadingIcon: AppIcons.person,
              valueText: personName,
              isPlaceholder: _personId == null || _personId!.isEmpty,
              placeholder: 'Select person',
              enabled: !_saving && widget.existing == null,
              onTap: () async {
                final PersonModel? picked = await showSinglePersonPickerSheet(
                  context: context,
                  title: 'Select person',
                  people: externalPeople,
                  recentPersonIds: data.recentPersonIds,
                  selectedPersonId: _personId ?? '',
                  onAddPerson: (String name, String notes) => ref
                      .read(expenseDataProvider.notifier)
                      .createPerson(name: name, notes: notes),
                );
                if (picked != null && !picked.isSelf && mounted) {
                  setState(() {
                    _personId = picked.id;
                    _errorText = null;
                  });
                }
              },
            ),
            const SizedBox(height: AppSpacing.x3),
            const CommonSectionHeader(title: 'PAYMENT DIRECTION'),
            const SizedBox(height: AppSpacing.x1),
            SegmentedButton<SettlementDirection>(
              key: const Key('settlement-direction-segmented'),
              segments: <ButtonSegment<SettlementDirection>>[
                ButtonSegment<SettlementDirection>(
                  value: SettlementDirection.personPaidYou,
                  label: Text(
                    _personId == null
                        ? 'They paid you'
                        : '$personName paid you',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                ButtonSegment<SettlementDirection>(
                  value: SettlementDirection.youPaidPerson,
                  label: Text(
                    _personId == null
                        ? 'You paid them'
                        : 'You paid $personName',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
              selected: <SettlementDirection>{_direction},
              onSelectionChanged: _saving
                  ? null
                  : (Set<SettlementDirection> s) => setState(() {
                      _direction = s.single;
                      _errorText = null;
                    }),
            ),
            if (personBalance != null) ...<Widget>[
              const SizedBox(height: AppSpacing.x2),
              Text(
                _direction == SettlementDirection.personPaidYou
                    ? 'Outstanding they owe you: ${formatMoney(suggestedMaxMinor, currency: data.currency)}'
                    : 'Outstanding you owe them: ${formatMoney(suggestedMaxMinor, currency: data.currency)}',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: AppColors.textSecondary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
            const SizedBox(height: AppSpacing.x3),
            TextField(
              key: const Key('settlement-amount-field'),
              controller: _amountController,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: InputDecoration(
                labelText: 'Amount (${data.currency})',
                prefixText: '${currencySymbol(data.currency)} ',
                errorText: _errorText,
              ),
              onChanged: (_) {
                if (_errorText != null) setState(() => _errorText = null);
              },
            ),
            const SizedBox(height: AppSpacing.x3),
            CommonSelectorField(
              label: 'SETTLEMENT DATE',
              leadingIcon: AppIcons.calendar,
              valueText: formatDate(_date),
              onTap: () async {
                final DateTime? picked = await showDatePicker(
                  context: context,
                  initialDate: _date,
                  firstDate: DateTime(2000),
                  lastDate: DateTime.now().add(const Duration(days: 365)),
                );
                if (picked != null && mounted) {
                  setState(() => _date = picked);
                }
              },
            ),
            const SizedBox(height: AppSpacing.x3),
            TextField(
              key: const Key('settlement-note-field'),
              controller: _noteController,
              maxLength: 120,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                labelText: 'Note (optional)',
                hintText: 'e.g. UPI transfer, cash settled',
                prefixIcon: Icon(AppIcons.notes),
              ),
            ),
            const SizedBox(height: AppSpacing.x4),
            CommonPrimaryButton(
              key: const Key('settlement-save-btn'),
              label: widget.existing != null
                  ? 'Update settlement'
                  : 'Confirm payment',
              icon: AppIcons.check,
              loading: _saving,
              onPressed: _submit,
            ),
          ],
        ),
      ),
    );
  }
}
