import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_design_tokens.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/utils/app_feedback.dart';
import '../../../core/utils/date_formatters.dart';
import '../../../core/utils/sharing_calculator.dart';
import '../../../core/utils/text_capitalizer.dart';
import '../../../core/utils/validators.dart';
import '../../../core/widgets/common_ui.dart';
import '../../../core/widgets/design_system_widgets.dart';
import '../../../core/widgets/person_picker_sheets.dart';
import '../../../core/widgets/responsive_layout.dart';
import '../../../core/widgets/unsaved_changes_guard.dart';
import '../../../features/data/expense_data_provider.dart';
import '../../../models/expense_category.dart';
import '../../../models/expense_transaction.dart';
import '../../../models/person_model.dart';
import '../../../models/settlement_model.dart';

class EditTransactionScreen extends ConsumerStatefulWidget {
  const EditTransactionScreen({required this.transactionId, super.key});
  final String transactionId;
  @override
  ConsumerState<EditTransactionScreen> createState() =>
      _EditTransactionScreenState();
}

class _EditTransactionScreenState extends ConsumerState<EditTransactionScreen> {
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  final TextEditingController _titleController = TextEditingController();
  final TextEditingController _amountController = TextEditingController();
  final TextEditingController _paymentController = TextEditingController();
  final TextEditingController _notesController = TextEditingController();
  String? _loadedId;
  String? _categoryId;
  String _incomeById = '';
  String _incomeByName = '';
  String _legacyIncomeFrom = '';
  String _receivedById = PersonModel.selfId;
  String _receivedByName = PersonModel.selfName;
  IncomeRelationshipType _incomeRelationshipType =
      IncomeRelationshipType.ordinary;
  SettlementDirection _incomeSettlementDirection =
      SettlementDirection.personPaidYou;
  String _relatedSettlementId = '';
  DateTime _occurredAt = DateTime.now();
  bool _isDirty = false;
  bool _populating = false;
  bool _isSaving = false;
  ExpenseTransaction? _initialTransaction;

  @override
  void initState() {
    super.initState();
    _titleController.addListener(_markDirtyIfReady);
    _amountController.addListener(_markDirtyIfReady);
    _paymentController.addListener(_markDirtyIfReady);
    _notesController.addListener(_markDirtyIfReady);
    Future<void>.microtask(_load);
  }

  void _markDirtyIfReady() {
    if (_populating || _loadedId == null || !mounted || _isDirty) return;
    setState(() => _isDirty = true);
  }

  void _restoreInitialValues() {
    final ExpenseTransaction? item = _initialTransaction;
    if (item == null || !mounted) return;
    final List<PersonModel> people = ref.read(expenseDataProvider).people;
    _populating = true;
    _titleController.text = item.title;
    _amountController.text = (item.amountMinor / 100).toStringAsFixed(
      item.amountMinor % 100 == 0 ? 0 : 2,
    );
    _paymentController.text = item.paymentMethod;
    _legacyIncomeFrom = item.incomeFrom.trim();
    _incomeById = item.incomeById.trim();
    _incomeByName = _incomeById.isNotEmpty
        ? SharingCalculator.displayNameForId(
            personId: _incomeById,
            people: people,
            fallbackName: _legacyIncomeFrom,
          )
        : '';
    _receivedById = item.receivedById.trim().isNotEmpty
        ? item.receivedById.trim()
        : PersonModel.selfId;
    _receivedByName = SharingCalculator.displayNameForId(
      personId: _receivedById,
      people: people,
    );
    _incomeRelationshipType = item.incomeRelationshipType;
    _relatedSettlementId = item.relatedSettlementId.trim();
    _incomeSettlementDirection =
        (_incomeById.isNotEmpty && _incomeById != PersonModel.selfId)
        ? SettlementDirection.personPaidYou
        : SettlementDirection.youPaidPerson;
    _notesController.text = item.notes;
    _categoryId = item.categoryId;
    _occurredAt = item.occurredAt;
    _populating = false;
    setState(() => _isDirty = false);
  }

  @override
  void dispose() {
    _titleController.dispose();
    _amountController.dispose();
    _paymentController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final ExpenseDataController controller = ref.read(
      expenseDataProvider.notifier,
    );
    await controller.initialize();
    if (ref.read(expenseDataProvider).transactions.isEmpty &&
        ref.read(expenseDataProvider).isConnected) {
      try {
        await controller.refresh();
      } catch (_) {}
    }
  }

  @override
  Widget build(BuildContext context) {
    final ExpenseDataState data = ref.watch(expenseDataProvider);
    ExpenseTransaction? item;
    for (final ExpenseTransaction candidate in data.transactions) {
      if (candidate.id == widget.transactionId) item = candidate;
    }
    if (item != null && _loadedId != item.id) {
      _populating = true;
      _initialTransaction = item;
      _loadedId = item.id;
      _titleController.text = item.title;
      _amountController.text = (item.amountMinor / 100).toStringAsFixed(
        item.amountMinor % 100 == 0 ? 0 : 2,
      );
      _paymentController.text = item.paymentMethod;
      _legacyIncomeFrom = item.incomeFrom.trim();
      _incomeById = item.incomeById.trim();
      _incomeByName = _incomeById.isNotEmpty
          ? SharingCalculator.displayNameForId(
              personId: _incomeById,
              people: data.people,
              fallbackName: _legacyIncomeFrom,
            )
          : '';
      _receivedById = item.receivedById.trim().isNotEmpty
          ? item.receivedById.trim()
          : PersonModel.selfId;
      _receivedByName = SharingCalculator.displayNameForId(
        personId: _receivedById,
        people: data.people,
      );
      _incomeRelationshipType = item.incomeRelationshipType;
      _relatedSettlementId = item.relatedSettlementId.trim();
      final String txId = item.id.trim();
      final SettlementModel? existingSet = data.settlements
          .where(
            (SettlementModel s) =>
                (_relatedSettlementId.isNotEmpty &&
                    s.settlementId.trim() == _relatedSettlementId) ||
                s.relatedTransactionId.trim() == txId,
          )
          .firstOrNull;
      _incomeSettlementDirection =
          existingSet?.direction ??
          ((_incomeById.isNotEmpty && _incomeById != PersonModel.selfId)
              ? SettlementDirection.personPaidYou
              : SettlementDirection.youPaidPerson);
      _notesController.text = item.notes;
      _categoryId = item.categoryId;
      _occurredAt = item.occurredAt;
      _isDirty = false;
      _populating = false;
    }
    if (item == null) {
      return Scaffold(
        backgroundColor: context.appColors.pageBackground,
        appBar: AppBar(title: const Text('Edit transaction')),
        body: Center(
          child: data.loading
              ? const CircularProgressIndicator()
              : Text(
                  'Transaction ${widget.transactionId} could not be loaded. ${data.error ?? ''}',
                ),
        ),
      );
    }
    final ExpenseTransaction transaction = item;
    final Set<String> seenCategoryIds = <String>{};
    final List<ExpenseCategory> categories = <ExpenseCategory>[
      for (final ExpenseCategory category in data.categories)
        if (category.isActive &&
            (category.type == transaction.type.name ||
                category.id == transaction.categoryId) &&
            seenCategoryIds.add(category.id))
          category,
    ];
    return UnsavedChangesScope(
      isDirty: _isDirty,
      onSave: () => _save(transaction, popOnSuccess: false),
      onDiscard: _restoreInitialValues,
      child: Scaffold(
        backgroundColor: context.appColors.pageBackground,
        appBar: AppBar(title: const Text('Edit transaction')),
        body: GestureDetector(
          onTap: () => FocusScope.of(context).unfocus(),
          behavior: HitTestBehavior.opaque,
          child: Form(
            key: _formKey,
            child: ResponsiveListView(
              children: <Widget>[
                SurfaceCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      PillBadge(
                        label: transaction.type == TransactionType.income
                            ? 'Income'
                            : 'Expense',
                        icon: transaction.type == TransactionType.income
                            ? Icons.south_west_rounded
                            : Icons.north_east_rounded,
                      ),
                      const SizedBox(height: AppSpacing.x3),
                      TextFormField(
                        controller: _titleController,
                        textCapitalization: TextCapitalization.sentences,
                        textInputAction: TextInputAction.next,
                        maxLength: FormValidators.maxTitleLength,
                        decoration: const InputDecoration(
                          labelText: 'Title',
                          counterText: '',
                        ),
                        validator: FormValidators.validateTitle,
                      ),
                      const SizedBox(height: AppSpacing.x3),
                      TextFormField(
                        controller: _amountController,
                        textInputAction: TextInputAction.next,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        inputFormatters: FormValidators.amountInputFormatters(),
                        decoration: const InputDecoration(
                          labelText: 'Amount',
                          prefixText: '₹ ',
                        ),
                        validator: FormValidators.validateAmount,
                      ),
                      const SizedBox(height: AppSpacing.x3),
                      DropdownButtonFormField<String>(
                        initialValue:
                            categories.any(
                              (ExpenseCategory category) =>
                                  category.id == _categoryId,
                            )
                            ? _categoryId
                            : null,
                        decoration: const InputDecoration(
                          labelText: 'Category',
                        ),
                        items: <DropdownMenuItem<String>>[
                          for (final ExpenseCategory category in categories)
                            DropdownMenuItem<String>(
                              value: category.id,
                              child: Text(TextCapitalizer.label(category.name)),
                            ),
                        ],
                        onChanged: (String? value) => setState(() {
                          _categoryId = value;
                          _isDirty = true;
                        }),
                        validator: (String? value) =>
                            value == null ? 'Choose a category.' : null,
                      ),
                      const SizedBox(height: AppSpacing.x3),
                      SizedBox(
                        width: double.infinity,
                        child: OutlinedButton.icon(
                          onPressed: _pickDateTime,
                          icon: const Icon(Icons.calendar_month_outlined),
                          label: Text(
                            '${formatDate(_occurredAt)} · ${formatTime24h(_occurredAt)}',
                          ),
                        ),
                      ),
                      const SizedBox(height: AppSpacing.x3),
                      if (transaction.type ==
                          TransactionType.income) ...<Widget>[
                        CommonSelectorField(
                          key: const Key('edit-income-by-selector'),
                          label: 'INCOME BY',
                          leadingIcon: AppIcons.payer,
                          valueText: _incomeById.isNotEmpty
                              ? SharingCalculator.displayNameForId(
                                  personId: _incomeById,
                                  people: data.people,
                                  fallbackName: _incomeByName,
                                )
                              : '',
                          isPlaceholder: _incomeById.isEmpty,
                          placeholder: 'Select person (optional)',
                          enabled: !data.saving,
                          onTap: () async {
                            final PersonModel? picked =
                                await showSinglePersonPickerSheet(
                                  context: context,
                                  title: 'Income by',
                                  people: data.people,
                                  recentPersonIds: data.recentPersonIds,
                                  selectedPersonId: _incomeById,
                                  onAddPerson: (String name, String notes) =>
                                      ref
                                          .read(expenseDataProvider.notifier)
                                          .createPerson(
                                            name: name,
                                            notes: notes,
                                          ),
                                );
                            if (picked != null && mounted) {
                              setState(() {
                                _incomeById = picked.id;
                                _incomeByName = picked.name;
                                _legacyIncomeFrom = picked.name;
                                _isDirty = true;
                              });
                            }
                          },
                        ),
                        if (_incomeById.isNotEmpty)
                          Align(
                            alignment: Alignment.centerRight,
                            child: TextButton.icon(
                              onPressed: data.saving
                                  ? null
                                  : () => setState(() {
                                      _incomeById = '';
                                      _incomeByName = '';
                                      _isDirty = true;
                                    }),
                              icon: const Icon(Icons.clear_rounded, size: 16),
                              label: const Text('Clear Income By'),
                            ),
                          )
                        else if (_legacyIncomeFrom.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: AppSpacing.x1),
                            child: Text(
                              'Legacy source: $_legacyIncomeFrom',
                              style: Theme.of(context).textTheme.bodySmall
                                  ?.copyWith(
                                    color: context.appColors.textSecondary,
                                  ),
                            ),
                          ),
                        const SizedBox(height: AppSpacing.x3),
                        CommonSelectorField(
                          key: const Key('edit-received-by-selector'),
                          label: 'INCOME FOR',
                          leadingIcon: AppIcons.income,
                          valueText: SharingCalculator.displayNameForId(
                            personId: _receivedById,
                            people: data.people,
                            fallbackName: _receivedByName,
                          ),
                          enabled: !data.saving,
                          onTap: () async {
                            final PersonModel? picked =
                                await showSinglePersonPickerSheet(
                                  context: context,
                                  title: 'Income for',
                                  people: data.people,
                                  recentPersonIds: data.recentPersonIds,
                                  selectedPersonId: _receivedById,
                                  onAddPerson: (String name, String notes) =>
                                      ref
                                          .read(expenseDataProvider.notifier)
                                          .createPerson(
                                            name: name,
                                            notes: notes,
                                          ),
                                );
                            if (picked != null && mounted) {
                              setState(() {
                                _receivedById = picked.id;
                                _receivedByName = picked.name;
                                _isDirty = true;
                              });
                            }
                          },
                        ),
                        if ((_incomeById.isNotEmpty &&
                                _incomeById != PersonModel.selfId) ||
                            (_receivedById.isNotEmpty &&
                                _receivedById !=
                                    PersonModel.selfId)) ...<Widget>[
                          const SizedBox(height: AppSpacing.x3),
                          Text(
                            'IS THIS MONEY REPAYABLE?',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: context.appColors.labels,
                              letterSpacing: 0.7,
                            ),
                          ),
                          const SizedBox(height: AppSpacing.x1),
                          SegmentedButton<IncomeRelationshipType>(
                            key: const Key('edit-income-relationship-selector'),
                            segments:
                                const <ButtonSegment<IncomeRelationshipType>>[
                                  ButtonSegment<IncomeRelationshipType>(
                                    value: IncomeRelationshipType.ordinary,
                                    label: Text('No, Ordinary'),
                                  ),
                                  ButtonSegment<IncomeRelationshipType>(
                                    value: IncomeRelationshipType.repayable,
                                    label: Text('Yes, Return'),
                                  ),
                                  ButtonSegment<IncomeRelationshipType>(
                                    value: IncomeRelationshipType
                                        .settlementRepayment,
                                    label: Text('Split Settle'),
                                  ),
                                ],
                            selected: <IncomeRelationshipType>{
                              _incomeRelationshipType,
                            },
                            onSelectionChanged: data.saving
                                ? null
                                : (Set<IncomeRelationshipType> val) =>
                                      setState(() {
                                        _incomeRelationshipType = val.single;
                                        _isDirty = true;
                                      }),
                          ),
                        ],
                        const SizedBox(height: AppSpacing.x3),
                      ],
                      TextFormField(
                        controller: _paymentController,
                        decoration: const InputDecoration(
                          labelText: 'Payment method',
                        ),
                      ),
                      const SizedBox(height: AppSpacing.x3),
                      TextFormField(
                        controller: _notesController,
                        minLines: 2,
                        maxLines: 4,
                        maxLength: FormValidators.maxNotesLength,
                        validator: FormValidators.validateNotes,
                        decoration: const InputDecoration(labelText: 'Notes'),
                      ),
                      const SizedBox(height: AppSpacing.x4),
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton.icon(
                          onPressed: (data.saving || _isSaving)
                              ? null
                              : () => _save(transaction),
                          icon: (data.saving || _isSaving)
                              ? const SizedBox.square(
                                  dimension: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Icon(Icons.save_outlined),
                          label: Text(
                            (data.saving || _isSaving)
                                ? 'Saving…'
                                : 'Save changes',
                          ),
                        ),
                      ),
                      SizedBox(
                        width: double.infinity,
                        child: TextButton(
                          onPressed: () => Navigator.of(context).maybePop(),
                          child: const Text('Cancel'),
                        ),
                      ),
                      if (data.error != null)
                        Text(
                          data.error!,
                          style: const TextStyle(color: AppColors.brandStart),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _pickDateTime() async {
    final DateTime? date = await showDatePicker(
      context: context,
      initialDate: _occurredAt,
      firstDate: DateTime(2000),
      lastDate: DateTime.now().add(const Duration(days: 365)),
    );
    if (date == null || !mounted) return;
    final TimeOfDay? time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_occurredAt),
    );
    if (!mounted) return;
    setState(() {
      final TimeOfDay selected = time ?? TimeOfDay.fromDateTime(_occurredAt);
      _occurredAt = DateTime(
        date.year,
        date.month,
        date.day,
        selected.hour,
        selected.minute,
      );
      _isDirty = true;
    });
  }

  Future<bool> _save(ExpenseTransaction old, {bool popOnSuccess = true}) async {
    if (_isSaving || ref.read(expenseDataProvider).saving) return false;
    if (!_formKey.currentState!.validate()) return false;
    final int? amountMinor = FormValidators.parseAmountMinor(
      _amountController.text,
    );
    if (amountMinor == null || amountMinor < FormValidators.minAmountMinor) {
      return false;
    }
    setState(() => _isSaving = true);
    final ExpenseDataState data = ref.read(expenseDataProvider);
    final ExpenseCategory category = data.categories.firstWhere(
      (ExpenseCategory item) => item.id == _categoryId,
    );
    final String resolvedIncomeFrom = old.type == TransactionType.income
        ? (_incomeById.isNotEmpty
              ? SharingCalculator.displayNameForId(
                  personId: _incomeById,
                  people: data.people,
                  fallbackName: _incomeByName,
                )
              : _legacyIncomeFrom)
        : '';
    final String externalIncomePersonId =
        (_incomeById.isNotEmpty && _incomeById != PersonModel.selfId)
        ? _incomeById
        : ((_receivedById.isNotEmpty && _receivedById != PersonModel.selfId)
              ? _receivedById
              : '');
    final IncomeRelationshipType effectiveRelType =
        (old.type == TransactionType.income &&
            externalIncomePersonId.isNotEmpty)
        ? _incomeRelationshipType
        : IncomeRelationshipType.ordinary;
    if (old.type == TransactionType.income &&
        effectiveRelType != IncomeRelationshipType.repayable) {
      final bool hasExistingRepayments = data.repayments.any(
        (r) =>
            r.sourceIncomeTransactionId.trim() == old.id.trim() &&
            r.returnedAmountMinor > 0,
      );
      if (hasExistingRepayments) {
        final bool confirmed = await AppFeedback.showConfirmationDialog(
          context,
          title: 'Remove repayment history?',
          message: 'This income already has recorded return payments under Settlements -> You Owe. Changing it to non-repayable will also delete its repayment history.',
          confirmLabel: 'Confirm & Update',
          isDestructive: true,
        );
        if (!confirmed || !mounted) return false;
      }
    }
    final String plannedSettlementId =
        effectiveRelType == IncomeRelationshipType.settlementRepayment
        ? (_relatedSettlementId.isNotEmpty
              ? _relatedSettlementId
              : 'set-inc-${old.id}')
        : '';
    try {
      final ExpenseTransaction updatedTx = old.copyWith(
        title: _titleController.text.trim(),
        amountMinor: amountMinor,
        categoryId: category.id,
        categoryName: category.name,
        occurredAt: _occurredAt,
        paymentMethod: _paymentController.text.trim(),
        notes: _notesController.text.trim(),
        incomeFrom: resolvedIncomeFrom,
        incomeById: old.type == TransactionType.income ? _incomeById : '',
        receivedById: old.type == TransactionType.income ? _receivedById : '',
        incomeRelationshipType: effectiveRelType,
        relatedSettlementId: plannedSettlementId,
      );
      await ref.read(expenseDataProvider.notifier).updateTransaction(updatedTx);
      if (old.type == TransactionType.income) {
        await ref
            .read(expenseDataProvider.notifier)
            .syncLinkedIncomeSettlement(
              transactionId: old.id,
              relationshipType: effectiveRelType,
              existingSettlementId: plannedSettlementId.isNotEmpty
                  ? plannedSettlementId
                  : _relatedSettlementId,
              personId: externalIncomePersonId,
              amountMinor: amountMinor,
              direction: _incomeSettlementDirection,
              date: _occurredAt,
              title: _titleController.text.trim(),
            );
        await ref
            .read(expenseDataProvider.notifier)
            .syncLinkedRepaymentForIncome(
              incomeTransaction: updatedTx,
              isRepayable: effectiveRelType == IncomeRelationshipType.repayable,
            );
      }
      if (mounted) {
        setState(() => _isDirty = false);
        AppFeedback.showSuccess(
          context,
          'Transaction updated in Google Sheets',
        );
        if (popOnSuccess) {
          context.pop();
        }
      }
      return true;
    } catch (error) {
      if (mounted) {
        AppFeedback.showUserError(context, error, isSyncContext: true);
      }
      return false;
    } finally {
      if (mounted) {
        setState(() => _isSaving = false);
      }
    }
  }
}
