import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_design_tokens.dart';
import '../../../core/utils/app_feedback.dart';
import '../../../core/utils/date_formatters.dart';
import '../../../core/utils/text_capitalizer.dart';
import '../../../core/utils/validators.dart';
import '../../../core/widgets/design_system_widgets.dart';
import '../../../core/widgets/responsive_layout.dart';
import '../../../core/widgets/unsaved_changes_guard.dart';
import '../../../features/data/expense_data_provider.dart';
import '../../../models/expense_category.dart';
import '../../../models/expense_transaction.dart';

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
  final TextEditingController _incomeFromController = TextEditingController();
  final TextEditingController _notesController = TextEditingController();
  String? _loadedId;
  String? _categoryId;
  DateTime _occurredAt = DateTime.now();
  bool _isDirty = false;
  bool _populating = false;
  ExpenseTransaction? _initialTransaction;

  @override
  void initState() {
    super.initState();
    _titleController.addListener(_markDirtyIfReady);
    _amountController.addListener(_markDirtyIfReady);
    _paymentController.addListener(_markDirtyIfReady);
    _incomeFromController.addListener(_markDirtyIfReady);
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
    _populating = true;
    _titleController.text = item.title;
    _amountController.text = (item.amountMinor / 100).toStringAsFixed(
      item.amountMinor % 100 == 0 ? 0 : 2,
    );
    _paymentController.text = item.paymentMethod;
    _incomeFromController.text = item.incomeFrom;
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
    _incomeFromController.dispose();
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
      _incomeFromController.text = item.incomeFrom;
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
                        TextFormField(
                          controller: _incomeFromController,
                          textCapitalization: TextCapitalization.words,
                          maxLength: 80,
                          decoration: const InputDecoration(
                            labelText: 'From (optional)',
                            hintText: 'e.g. Salary, Company, Client, Friend',
                            counterText: '',
                          ),
                        ),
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
                          onPressed: data.saving
                              ? null
                              : () => _save(transaction),
                          icon: data.saving
                              ? const SizedBox.square(
                                  dimension: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Icon(Icons.save_outlined),
                          label: Text(data.saving ? 'Saving…' : 'Save changes'),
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
    if (!_formKey.currentState!.validate()) return false;
    final int? amountMinor = FormValidators.parseAmountMinor(
      _amountController.text,
    );
    if (amountMinor == null || amountMinor < FormValidators.minAmountMinor) {
      return false;
    }
    final ExpenseDataState data = ref.read(expenseDataProvider);
    final ExpenseCategory category = data.categories.firstWhere(
      (ExpenseCategory item) => item.id == _categoryId,
    );
    try {
      await ref
          .read(expenseDataProvider.notifier)
          .updateTransaction(
            old.copyWith(
              title: _titleController.text.trim(),
              amountMinor: amountMinor,
              categoryId: category.id,
              categoryName: category.name,
              occurredAt: _occurredAt,
              paymentMethod: _paymentController.text.trim(),
              notes: _notesController.text.trim(),
              incomeFrom: old.type == TransactionType.income
                  ? _incomeFromController.text.trim()
                  : '',
            ),
          );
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
    } catch (_) {
      if (mounted) {
        AppFeedback.showError(
          context,
          'Could not update transaction. Check connection and retry.',
        );
      }
      return false;
    }
  }
}
