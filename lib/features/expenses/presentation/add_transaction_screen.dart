import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_design_tokens.dart';
import '../../../core/utils/app_feedback.dart';
import '../../../core/utils/date_formatters.dart';
import '../../../core/utils/validators.dart';
import '../../../core/widgets/skeleton_loader.dart';
import '../../../models/category_model.dart';
import '../../../models/expense_transaction.dart' as exp;
import '../../../models/transaction_model.dart';
import '../../data/expense_data_provider.dart';
import '../../transactions/application/transactions_controller.dart';

class AddTransactionScreen extends ConsumerStatefulWidget {
  const AddTransactionScreen({
    this.initialType = 'expense',
    this.transactionId,
    super.key,
  });

  final String initialType;
  final String? transactionId;

  @override
  ConsumerState<AddTransactionScreen> createState() =>
      _AddTransactionScreenState();
}

class _AddTransactionScreenState extends ConsumerState<AddTransactionScreen> {
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  final TextEditingController _titleController = TextEditingController();
  final TextEditingController _amountController = TextEditingController();
  final TextEditingController _notesController = TextEditingController();

  final FocusNode _amountFocus = FocusNode();
  final FocusNode _titleFocus = FocusNode();
  final FocusNode _notesFocus = FocusNode();

  late TransactionType _type;
  late String _transactionId;
  DateTime _occurredAt = DateTime.now();
  String? _categoryId;
  String? _categoryName;
  String _paymentMethod = 'UPI';
  String? _existingUpdatedAt;

  bool _isSaving = false;
  bool _isSuccess = false;
  bool _hasSubmitted = false;
  String? _errorMessage;
  bool _isDirty = false;

  static const List<String> _paymentMethods = <String>[
    'Cash',
    'UPI',
    'Card',
    'Net banking',
    'Other',
  ];

  @override
  void initState() {
    super.initState();
    _type = _parseType(widget.initialType);
    _transactionId = widget.transactionId ?? const Uuid().v4();

    _titleController.addListener(_onFieldChanged);
    _amountController.addListener(_onFieldChanged);
    _notesController.addListener(_onFieldChanged);

    if (widget.transactionId != null) {
      Future<void>.microtask(_loadExistingTransaction);
    }
  }

  @override
  void didUpdateWidget(covariant AddTransactionScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.transactionId != oldWidget.transactionId) {
      if (widget.transactionId != null) {
        _transactionId = widget.transactionId!;
        Future<void>.microtask(_loadExistingTransaction);
      } else {
        _resetForm(type: _parseType(widget.initialType));
      }
      return;
    }
    if (widget.transactionId == null &&
        widget.initialType != oldWidget.initialType) {
      final TransactionType nextType = _parseType(widget.initialType);
      if (nextType != _type && !_isDirty) {
        setState(() {
          _type = nextType;
          _categoryId = null;
          _categoryName = null;
        });
      }
    }
  }

  TransactionType _parseType(String raw) =>
      raw.toLowerCase() == 'income' ? TransactionType.income : TransactionType.expense;

  void _onFieldChanged() {
    if (!mounted) return;
    if (!_isDirty || _hasSubmitted) {
      setState(() {
        _isDirty = true;
      });
    }
  }

  Future<void> _loadExistingTransaction() async {
    List<TransactionModel> transactions =
        ref.read(transactionsControllerProvider).value ??
        const <TransactionModel>[];
    TransactionModel? item = transactions
        .where((TransactionModel t) => t.transactionId == widget.transactionId)
        .firstOrNull;

    if (item == null) {
      try {
        transactions = await ref.read(transactionsControllerProvider.future);
        item = transactions
            .where((TransactionModel t) => t.transactionId == widget.transactionId)
            .firstOrNull;
      } catch (_) {}
    }

    if (item == null) {
      final exp.ExpenseTransaction? fallback = ref
          .read(expenseDataProvider)
          .transactions
          .where((exp.ExpenseTransaction t) => t.id == widget.transactionId)
          .firstOrNull;
      if (fallback != null) {
        item = TransactionModel(
          transactionId: fallback.id,
          type: fallback.type == exp.TransactionType.income
              ? TransactionType.income
              : TransactionType.expense,
          title: fallback.title,
          amountMinor: fallback.amountMinor,
          categoryId: fallback.categoryId,
          categoryName: fallback.categoryName,
          date:
              '${fallback.occurredAt.year.toString().padLeft(4, '0')}-${fallback.occurredAt.month.toString().padLeft(2, '0')}-${fallback.occurredAt.day.toString().padLeft(2, '0')}',
          time:
              '${fallback.occurredAt.hour.toString().padLeft(2, '0')}:${fallback.occurredAt.minute.toString().padLeft(2, '0')}',
          paymentMethod: fallback.paymentMethod,
          notes: fallback.notes,
          updatedAt: fallback.updatedAt,
        );
      }
    }

    if (item != null && mounted) {
      _populateFromModel(item);
    }
  }

  void _populateFromModel(TransactionModel item) {
    setState(() {
      _type = item.type;
      _titleController.text = item.title;
      _amountController.text = (item.amountMinor / 100).toStringAsFixed(
        item.amountMinor % 100 == 0 ? 0 : 2,
      );
      _categoryId = item.categoryId;
      _categoryName = item.categoryName;
      _paymentMethod = item.paymentMethod.isNotEmpty
          ? item.paymentMethod
          : 'UPI';
      _notesController.text = item.notes;
      _existingUpdatedAt = item.updatedAt;

      final List<String> dateParts = item.date.split('-');
      final List<String> timeParts = item.time.split(':');
      if (dateParts.length == 3) {
        final int year = int.tryParse(dateParts[0]) ?? _occurredAt.year;
        final int month = int.tryParse(dateParts[1]) ?? _occurredAt.month;
        final int day = int.tryParse(dateParts[2]) ?? _occurredAt.day;
        final int hour = timeParts.isNotEmpty
            ? int.tryParse(timeParts[0]) ?? _occurredAt.hour
            : _occurredAt.hour;
        final int minute = timeParts.length > 1
            ? int.tryParse(timeParts[1]) ?? _occurredAt.minute
            : _occurredAt.minute;
        _occurredAt = DateTime(year, month, day, hour, minute);
      }
      _isDirty = false;
      _hasSubmitted = false;
      _errorMessage = null;
    });
  }

  void _resetForm({TransactionType? type}) {
    _titleController.clear();
    _amountController.clear();
    _notesController.clear();
    setState(() {
      _type = type ?? _parseType(widget.initialType);
      _transactionId = const Uuid().v4();
      _occurredAt = DateTime.now();
      _categoryId = null;
      _categoryName = null;
      _paymentMethod = 'UPI';
      _existingUpdatedAt = null;
      _isSaving = false;
      _isSuccess = false;
      _hasSubmitted = false;
      _errorMessage = null;
      _isDirty = false;
    });
  }

  void _closeScreen() {
    FocusScope.of(context).unfocus();
    if (context.canPop()) {
      context.pop();
    } else {
      _resetForm();
      context.go('/home');
    }
  }

  @override
  void dispose() {
    _titleController.dispose();
    _amountController.dispose();
    _notesController.dispose();
    _amountFocus.dispose();
    _titleFocus.dispose();
    _notesFocus.dispose();
    super.dispose();
  }

  Future<bool> _onWillPop() async {
    if (!_isDirty || _isSuccess) return true;
    return await AppFeedback.showConfirmationDialog(
      context,
      title: 'Discard unsaved changes?',
      message:
          'You have unconfirmed edits. If you leave now, your changes will not be saved.',
      confirmLabel: 'Discard',
      cancelLabel: 'Keep editing',
      isDestructive: true,
    );
  }

  bool get _isFormCurrentlyValid =>
      FormValidators.validateAmount(_amountController.text) == null &&
      FormValidators.validateCategory(_categoryId) == null &&
      FormValidators.validateTitle(_titleController.text) == null &&
      FormValidators.validateDate(_occurredAt) == null &&
      FormValidators.validateNotes(_notesController.text) == null;

  @override
  Widget build(BuildContext context) {
    final bool isCompact = MediaQuery.sizeOf(context).width < 600;
    final bool isEditing = widget.transactionId != null;

    final Widget content = PopScope(
      canPop: !_isDirty || _isSuccess,
      onPopInvokedWithResult: (bool didPop, dynamic _) async {
        if (didPop) return;
        final bool shouldPop = await _onWillPop();
        if (shouldPop && context.mounted) {
          _closeScreen();
        }
      },
      child: Stack(
        children: <Widget>[
          Scaffold(
            backgroundColor: AppColors.pageBackground,
            resizeToAvoidBottomInset: true,
            body: Column(
              children: <Widget>[
                _buildHeader(isEditing),
                Expanded(
                  child: GestureDetector(
                    onTap: () => FocusScope.of(context).unfocus(),
                    behavior: HitTestBehavior.opaque,
                    child: Form(
                      key: _formKey,
                      autovalidateMode: _hasSubmitted
                          ? AutovalidateMode.onUserInteraction
                          : AutovalidateMode.disabled,
                      child: ListView(
                        keyboardDismissBehavior:
                            ScrollViewKeyboardDismissBehavior.onDrag,
                        padding: const EdgeInsets.fromLTRB(
                          AppSpacing.x4,
                          AppSpacing.x3,
                          AppSpacing.x4,
                          AppSpacing.x8,
                        ),
                        children: <Widget>[
                          if (_errorMessage != null) _buildErrorBanner(),
                          _buildTypeSegmentedControl(),
                          const SizedBox(height: AppSpacing.x3),
                          _buildAmountHero(),
                          const SizedBox(height: AppSpacing.x3),
                          _buildCategorySection(),
                          const SizedBox(height: AppSpacing.x3),
                          _buildTitleField(),
                          const SizedBox(height: AppSpacing.x3),
                          _buildDateTimeSection(),
                          const SizedBox(height: AppSpacing.x3),
                          _buildPaymentMethodSection(),
                          const SizedBox(height: AppSpacing.x3),
                          _buildNotesField(),
                          const SizedBox(height: AppSpacing.x6),
                        ],
                      ),
                    ),
                  ),
                ),
                _buildStickyBottomBar(isEditing),
              ],
            ),
          ),
          if (_isSuccess) _buildSuccessOverlay(),
        ],
      ),
    );

    if (isCompact) {
      return content;
    }

    return Scaffold(
      backgroundColor: Colors.black45,
      body: Center(
        child: Container(
          width: 560,
          height: MediaQuery.sizeOf(context).height * 0.9,
          decoration: BoxDecoration(
            color: AppColors.pageBackground,
            borderRadius: BorderRadius.circular(AppRadius.sheet),
            boxShadow: AppShadows.card,
          ),
          clipBehavior: Clip.antiAlias,
          child: content,
        ),
      ),
    );
  }

  Widget _buildHeader(bool isEditing) {
    return Container(
      decoration: const BoxDecoration(gradient: AppColors.brandGradient),
      padding: EdgeInsets.fromLTRB(
        AppSpacing.x3,
        MediaQuery.paddingOf(context).top + AppSpacing.x2,
        AppSpacing.x4,
        AppSpacing.x3,
      ),
      child: Row(
        children: <Widget>[
          IconButton(
            tooltip: 'Close',
            onPressed: _isSaving
                ? null
                : () async {
                    if (await _onWillPop() && mounted) {
                      _closeScreen();
                    }
                  },
            icon: const Icon(Icons.close_rounded, color: Colors.white, size: 24),
          ),
          const SizedBox(width: AppSpacing.x2),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text(
                  isEditing
                      ? 'Edit transaction'
                      : (_type == TransactionType.expense
                          ? 'Add expense'
                          : 'Add income'),
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (isEditing)
                  Text(
                    _existingUpdatedAt != null && _existingUpdatedAt!.isNotEmpty
                        ? 'ID: ${widget.transactionId!} · Last updated ${_formatUpdatedAt(_existingUpdatedAt!)}'
                        : 'ID: ${widget.transactionId!}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: AppColors.onGradientSecondary,
                      fontSize: 12,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildErrorBanner() {
    return Container(
      margin: const EdgeInsets.only(bottom: AppSpacing.x3),
      padding: const EdgeInsets.all(AppSpacing.x3),
      decoration: BoxDecoration(
        color: AppColors.orangePillSurface,
        borderRadius: BorderRadius.circular(AppRadius.tile),
        border: Border.all(color: AppColors.brandStart.withValues(alpha: 0.3)),
      ),
      child: Row(
        children: <Widget>[
          const Icon(
            Icons.error_outline_rounded,
            color: AppColors.brandStart,
            size: 22,
          ),
          const SizedBox(width: AppSpacing.x2),
          Expanded(
            child: Text(
              _errorMessage!,
              style: const TextStyle(
                color: AppColors.brandStart,
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          TextButton(
            onPressed: _isSaving ? null : _submit,
            style: TextButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.x2),
              minimumSize: const Size(48, 36),
            ),
            child: const Text(
              'Retry',
              style: TextStyle(
                color: AppColors.brandStart,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTypeSegmentedControl() {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(AppRadius.tile),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        children: <Widget>[
          Expanded(
            child: _TypeOptionButton(
              label: 'Expense',
              icon: Icons.north_east_rounded,
              selected: _type == TransactionType.expense,
              activeColor: AppColors.brandStart,
              onTap: _isSaving
                  ? null
                  : () => _onTypeChanged(TransactionType.expense),
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: _TypeOptionButton(
              label: 'Income',
              icon: Icons.south_west_rounded,
              selected: _type == TransactionType.income,
              activeColor: AppColors.income,
              onTap: _isSaving
                  ? null
                  : () => _onTypeChanged(TransactionType.income),
            ),
          ),
        ],
      ),
    );
  }

  void _onTypeChanged(TransactionType nextType) {
    if (_type == nextType) return;
    setState(() {
      _type = nextType;
      _categoryId = null;
      _categoryName = null;
      _isDirty = true;
      _errorMessage = null;
    });
  }

  Widget _buildAmountHero() {
    return Container(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.x4,
        AppSpacing.x3,
        AppSpacing.x4,
        AppSpacing.x4,
      ),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(AppRadius.card),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          const Text(
            'AMOUNT',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: AppColors.labels,
              letterSpacing: 0.8,
            ),
          ),
          const SizedBox(height: AppSpacing.x2),
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: <Widget>[
              Text(
                '₹',
                style: TextStyle(
                  fontSize: 32,
                  fontWeight: FontWeight.w700,
                  color: _type == TransactionType.income
                      ? AppColors.income
                      : AppColors.brandStart,
                ),
              ),
              const SizedBox(width: AppSpacing.x2),
              Expanded(
                child: TextFormField(
                  controller: _amountController,
                  focusNode: _amountFocus,
                  autofocus: widget.transactionId == null,
                  textInputAction: TextInputAction.next,
                  onFieldSubmitted: (_) => _titleFocus.requestFocus(),
                  scrollPadding: const EdgeInsets.only(bottom: 120),
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  inputFormatters: FormValidators.amountInputFormatters(),
                  style: TextStyle(
                    fontSize: 34,
                    fontWeight: FontWeight.w700,
                    color: _type == TransactionType.income
                        ? AppColors.income
                        : AppColors.textPrimary,
                    fontFeatures: const <FontFeature>[
                      FontFeature.tabularFigures(),
                    ],
                  ),
                  decoration: const InputDecoration(
                    hintText: '0.00',
                    filled: false,
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    errorBorder: InputBorder.none,
                    focusedErrorBorder: InputBorder.none,
                    isDense: true,
                    contentPadding: EdgeInsets.symmetric(vertical: 4),
                    errorMaxLines: 2,
                  ),
                  validator: FormValidators.validateAmount,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildCategorySection() {
    final AsyncValue<List<CategoryModel>> categoriesAsync =
        ref.watch(categoriesListProvider);
    final List<CategoryModel> allCategories =
        categoriesAsync.value ?? const <CategoryModel>[];
    final List<CategoryModel> activeCategories = allCategories
        .where(
          (CategoryModel c) =>
              c.type.toLowerCase() == _type.name && c.isActive,
        )
        .toList(growable: false);

    final String? validSelectedId =
        activeCategories.any((CategoryModel c) => c.id == _categoryId)
        ? _categoryId
        : null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: <Widget>[
            const Text(
              'CATEGORY',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: AppColors.labels,
                letterSpacing: 0.8,
              ),
            ),
            TextButton.icon(
              onPressed: _isSaving ? null : _showAddCategorySheet,
              style: TextButton.styleFrom(
                minimumSize: const Size(48, 36),
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.x2,
                  vertical: 4,
                ),
              ),
              icon: const Icon(Icons.add_rounded, size: 18),
              label: const Text('New category'),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.x1),
        if (categoriesAsync.isLoading &&
            !categoriesAsync.hasValue &&
            ref.watch(expenseDataProvider).isConnected)
          const SkeletonBox(
            width: double.infinity,
            height: 56,
            borderRadius: AppRadius.tile,
          )
        else if (categoriesAsync.hasError && !categoriesAsync.hasValue)
          Container(
            padding: const EdgeInsets.all(AppSpacing.x3),
            decoration: BoxDecoration(
              color: AppColors.orangePillSurface,
              borderRadius: BorderRadius.circular(AppRadius.tile),
              border: Border.all(
                color: AppColors.brandStart.withValues(alpha: 0.3),
              ),
            ),
            child: Row(
              children: <Widget>[
                const Icon(
                  Icons.cloud_off_rounded,
                  color: AppColors.brandStart,
                  size: 20,
                ),
                const SizedBox(width: AppSpacing.x2),
                const Expanded(
                  child: Text(
                    'Could not load categories from Google Sheets.',
                    style: TextStyle(
                      color: AppColors.brandStart,
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
                TextButton(
                  onPressed: () => ref.invalidate(categoriesListProvider),
                  child: const Text('Retry'),
                ),
              ],
            ),
          )
        else if (activeCategories.isEmpty)
          FormField<String>(
            validator: (_) => FormValidators.validateCategory(_categoryId),
            builder: (FormFieldState<String> state) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(AppSpacing.x3),
                    decoration: BoxDecoration(
                      color: AppColors.card,
                      borderRadius: BorderRadius.circular(AppRadius.tile),
                      border: Border.all(
                        color: state.hasError
                            ? AppColors.brandStart
                            : AppColors.border,
                      ),
                    ),
                    child: Row(
                      children: <Widget>[
                        const Icon(
                          Icons.category_outlined,
                          color: AppColors.labels,
                          size: 20,
                        ),
                        const SizedBox(width: AppSpacing.x2),
                        Expanded(
                          child: Text(
                            'No ${_type.name} categories available yet. Tap "New category" above.',
                            style: const TextStyle(
                              color: AppColors.textSecondary,
                              fontSize: 13,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (state.hasError)
                    Padding(
                      padding: const EdgeInsets.only(
                        left: AppSpacing.x3,
                        top: 6,
                      ),
                      child: Text(
                        state.errorText!,
                        style: const TextStyle(
                          color: AppColors.brandStart,
                          fontSize: 12,
                        ),
                      ),
                    ),
                ],
              );
            },
          )
        else
          DropdownButtonFormField<String>(
            key: ValueKey<String>(
              'cat-dropdown-${_type.name}-${activeCategories.length}-${validSelectedId ?? 'none'}',
            ),
            initialValue: validSelectedId,
            isExpanded: true,
            icon: const Icon(Icons.keyboard_arrow_down_rounded),
            decoration: InputDecoration(
              fillColor: AppColors.card,
              hintText: 'Select a ${_type.name} category',
              prefixIcon: Icon(
                validSelectedId != null
                    ? _categoryIcon(_categoryName ?? '')
                    : Icons.category_outlined,
                color: validSelectedId != null
                    ? (_type == TransactionType.income
                        ? AppColors.income
                        : AppColors.brandStart)
                    : AppColors.labels,
              ),
            ),
            items: <DropdownMenuItem<String>>[
              for (final CategoryModel cat in activeCategories)
                DropdownMenuItem<String>(
                  value: cat.id,
                  child: Row(
                    children: <Widget>[
                      Icon(
                        _categoryIcon(cat.name),
                        size: 18,
                        color: _type == TransactionType.income
                            ? AppColors.income
                            : AppColors.brandStart,
                      ),
                      const SizedBox(width: AppSpacing.x2),
                      Expanded(
                        child: Text(
                          cat.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.w500),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
            onChanged: _isSaving
                ? null
                : (String? value) {
                    final CategoryModel? selected = activeCategories
                        .where((CategoryModel c) => c.id == value)
                        .firstOrNull;
                    setState(() {
                      _categoryId = selected?.id;
                      _categoryName = selected?.name;
                      _isDirty = true;
                    });
                  },
            validator: FormValidators.validateCategory,
          ),
      ],
    );
  }

  Widget _buildTitleField() {
    return TextFormField(
      controller: _titleController,
      focusNode: _titleFocus,
      textInputAction: TextInputAction.next,
      onFieldSubmitted: (_) => _notesFocus.requestFocus(),
      scrollPadding: const EdgeInsets.only(bottom: 120),
      maxLength: FormValidators.maxTitleLength,
      textCapitalization: TextCapitalization.sentences,
      decoration: const InputDecoration(
        fillColor: AppColors.card,
        labelText: 'Title',
        hintText: 'e.g. Groceries, Dinner, Salary',
        prefixIcon: Icon(Icons.title_rounded),
        counterText: '',
      ),
      validator: FormValidators.validateTitle,
    );
  }

  Widget _buildDateTimeSection() {
    return FormField<DateTime>(
      initialValue: _occurredAt,
      validator: (_) => FormValidators.validateDate(_occurredAt),
      builder: (FormFieldState<DateTime> fieldState) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Expanded(
                  child: InkWell(
                    onTap: _isSaving ? null : _pickDate,
                    borderRadius: BorderRadius.circular(AppRadius.tile),
                    child: Container(
                      constraints: const BoxConstraints(minHeight: 52),
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.x3,
                        vertical: AppSpacing.x2,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.card,
                        borderRadius: BorderRadius.circular(AppRadius.tile),
                        border: Border.all(
                          color: fieldState.hasError
                              ? AppColors.brandStart
                              : AppColors.border,
                        ),
                      ),
                      child: Row(
                        children: <Widget>[
                          const Icon(
                            Icons.calendar_today_rounded,
                            size: 18,
                            color: AppColors.labels,
                          ),
                          const SizedBox(width: AppSpacing.x2),
                          Expanded(
                            child: Text(
                              formatDate(_occurredAt),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontWeight: FontWeight.w600),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: AppSpacing.x2),
                Expanded(
                  child: InkWell(
                    onTap: _isSaving ? null : _pickTime,
                    borderRadius: BorderRadius.circular(AppRadius.tile),
                    child: Container(
                      constraints: const BoxConstraints(minHeight: 52),
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.x3,
                        vertical: AppSpacing.x2,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.card,
                        borderRadius: BorderRadius.circular(AppRadius.tile),
                        border: Border.all(color: AppColors.border),
                      ),
                      child: Row(
                        children: <Widget>[
                          const Icon(
                            Icons.schedule_rounded,
                            size: 18,
                            color: AppColors.labels,
                          ),
                          const SizedBox(width: AppSpacing.x2),
                          Expanded(
                            child: Text(
                              formatTime24h(_occurredAt),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontWeight: FontWeight.w600),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
            if (fieldState.hasError)
              Padding(
                padding: const EdgeInsets.only(left: AppSpacing.x3, top: 6),
                child: Text(
                  fieldState.errorText!,
                  style: const TextStyle(
                    color: AppColors.brandStart,
                    fontSize: 12,
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _buildPaymentMethodSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        const Text(
          'PAYMENT METHOD',
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: AppColors.labels,
            letterSpacing: 0.8,
          ),
        ),
        const SizedBox(height: AppSpacing.x2),
        Wrap(
          spacing: AppSpacing.x2,
          runSpacing: AppSpacing.x2,
          children: <Widget>[
            for (final String method in _paymentMethods)
              ChoiceChip(
                label: Text(method),
                selected: _paymentMethod == method,
                selectedColor: AppColors.brandStart,
                labelStyle: TextStyle(
                  color: _paymentMethod == method
                      ? Colors.white
                      : AppColors.textPrimary,
                  fontWeight: FontWeight.w600,
                ),
                onSelected: _isSaving
                    ? null
                    : (bool selected) {
                        if (selected) {
                          setState(() {
                            _paymentMethod = method;
                            _isDirty = true;
                          });
                        }
                      },
              ),
          ],
        ),
      ],
    );
  }

  Widget _buildNotesField() {
    return TextFormField(
      controller: _notesController,
      focusNode: _notesFocus,
      textInputAction: TextInputAction.done,
      scrollPadding: const EdgeInsets.only(bottom: 120),
      maxLength: FormValidators.maxNotesLength,
      maxLines: 3,
      minLines: 2,
      textCapitalization: TextCapitalization.sentences,
      decoration: const InputDecoration(
        fillColor: AppColors.card,
        labelText: 'Notes (optional)',
        hintText: 'Add any extra details or tags',
        alignLabelWithHint: true,
      ),
      validator: FormValidators.validateNotes,
    );
  }

  Widget _buildStickyBottomBar(bool isEditing) {
    final bool disableForInvalid = _hasSubmitted && !_isFormCurrentlyValid;
    return Container(
      padding: EdgeInsets.fromLTRB(
        AppSpacing.x4,
        AppSpacing.x3,
        AppSpacing.x4,
        MediaQuery.paddingOf(context).bottom + AppSpacing.x3,
      ),
      decoration: const BoxDecoration(
        color: AppColors.card,
        border: Border(top: BorderSide(color: AppColors.border)),
      ),
      child: SizedBox(
        width: double.infinity,
        height: 52,
        child: FilledButton.icon(
          onPressed: (_isSaving || disableForInvalid) ? null : _submit,
          icon: _isSaving
              ? const SizedBox.square(
                  dimension: 20,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                  ),
                )
              : const Icon(Icons.check_rounded),
          label: Text(
            _isSaving
                ? 'Saving to Google Sheets…'
                : (isEditing ? 'Update transaction' : 'Save ${_type.name}'),
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
          ),
        ),
      ),
    );
  }

  Widget _buildSuccessOverlay() {
    return Container(
      color: Colors.black54,
      child: Center(
        child: TweenAnimationBuilder<double>(
          tween: Tween<double>(begin: 0.0, end: 1.0),
          duration: const Duration(milliseconds: 280),
          curve: Curves.easeOutBack,
          builder: (BuildContext context, double value, Widget? child) {
            return Transform.scale(
              scale: value,
              child: Container(
                width: 132,
                height: 132,
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(AppRadius.card),
                  boxShadow: AppShadows.card,
                ),
                child: const Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: <Widget>[
                    Icon(
                      Icons.check_circle_rounded,
                      color: AppColors.income,
                      size: 56,
                    ),
                    SizedBox(height: 8),
                    Text(
                      'Saved!',
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 16,
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Future<void> _pickDate() async {
    FocusScope.of(context).unfocus();
    final DateTime? picked = await showDatePicker(
      context: context,
      initialDate: _occurredAt,
      firstDate: DateTime(2000),
      lastDate: DateTime.now().add(const Duration(days: 365 * 5)),
    );
    if (picked != null && mounted) {
      setState(() {
        _occurredAt = DateTime(
          picked.year,
          picked.month,
          picked.day,
          _occurredAt.hour,
          _occurredAt.minute,
        );
        _isDirty = true;
      });
    }
  }

  Future<void> _pickTime() async {
    FocusScope.of(context).unfocus();
    final TimeOfDay? picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_occurredAt),
    );
    if (picked != null && mounted) {
      setState(() {
        _occurredAt = DateTime(
          _occurredAt.year,
          _occurredAt.month,
          _occurredAt.day,
          picked.hour,
          picked.minute,
        );
        _isDirty = true;
      });
    }
  }

  Future<void> _showAddCategorySheet() async {
    final TextEditingController nameController = TextEditingController();
    String? sheetError;
    bool savingCategory = false;

    try {
      await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        backgroundColor: AppColors.pageBackground,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(AppRadius.sheet),
          ),
        ),
        builder: (BuildContext ctx) {
          return StatefulBuilder(
            builder: (BuildContext sheetCtx, StateSetter setSheetState) {
              return Padding(
                padding: EdgeInsets.fromLTRB(
                  AppSpacing.x4,
                  AppSpacing.x4,
                  AppSpacing.x4,
                  MediaQuery.viewInsetsOf(sheetCtx).bottom + AppSpacing.x4,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      'Add ${_type.name} category',
                      style: Theme.of(sheetCtx).textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.x3),
                    TextField(
                      controller: nameController,
                      autofocus: true,
                      maxLength: 40,
                      textCapitalization: TextCapitalization.words,
                      decoration: InputDecoration(
                        fillColor: AppColors.card,
                        labelText: 'Category name',
                        hintText: 'e.g. Subscriptions, Gifts',
                        errorText: sheetError,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.x3),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                        onPressed: savingCategory
                            ? null
                            : () async {
                                final String name = nameController.text.trim();
                                if (name.isEmpty) {
                                  setSheetState(
                                    () => sheetError = 'Category name is required',
                                  );
                                  return;
                                }
                                setSheetState(() {
                                  savingCategory = true;
                                  sheetError = null;
                                });
                                final String slug = name
                                    .toLowerCase()
                                    .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
                                    .replaceAll(RegExp(r'^-|-$'), '');
                                final String newId =
                                    'cat-${slug.isEmpty ? DateTime.now().millisecondsSinceEpoch : slug}';
                                final CategoryModel newCat = CategoryModel(
                                  id: newId,
                                  name: name,
                                  type: _type.name,
                                );
                                try {
                                  await ref
                                      .read(categoriesListProvider.notifier)
                                      .addCategory(newCat);
                                  if (mounted) {
                                    setState(() {
                                      _categoryId = newCat.id;
                                      _categoryName = newCat.name;
                                      _isDirty = true;
                                    });
                                  }
                                  if (sheetCtx.mounted) {
                                    Navigator.pop(sheetCtx);
                                  }
                                } catch (error) {
                                  if (sheetCtx.mounted) {
                                    setSheetState(() {
                                      savingCategory = false;
                                      sheetError = error
                                          .toString()
                                          .replaceFirst('Bad state: ', '')
                                          .replaceFirst('Exception: ', '');
                                    });
                                  }
                                }
                              },
                        child: savingCategory
                            ? const SizedBox.square(
                                dimension: 20,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  valueColor: AlwaysStoppedAnimation<Color>(
                                    Colors.white,
                                  ),
                                ),
                              )
                            : const Text('Add category'),
                      ),
                    ),
                  ],
                ),
              );
            },
          );
        },
      );
    } finally {
      nameController.dispose();
    }
  }

  Future<void> _submit() async {
    if (_isSaving) return;
    FocusScope.of(context).unfocus();

    setState(() {
      _hasSubmitted = true;
      _errorMessage = null;
    });

    if (!_formKey.currentState!.validate() || _categoryId == null) {
      return;
    }

    final int? amountMinor = FormValidators.parseAmountMinor(_amountController.text);
    if (amountMinor == null || amountMinor < FormValidators.minAmountMinor) {
      setState(
        () => _errorMessage = 'Please enter a valid amount greater than 0.',
      );
      return;
    }

    setState(() => _isSaving = true);

    final String dateString =
        '${_occurredAt.year.toString().padLeft(4, '0')}-${_occurredAt.month.toString().padLeft(2, '0')}-${_occurredAt.day.toString().padLeft(2, '0')}';
    final String timeString =
        '${_occurredAt.hour.toString().padLeft(2, '0')}:${_occurredAt.minute.toString().padLeft(2, '0')}';

    final TransactionModel model = TransactionModel(
      transactionId: _transactionId,
      type: _type,
      title: _titleController.text.trim(),
      amountMinor: amountMinor,
      categoryId: _categoryId!,
      categoryName: _categoryName ?? 'Other',
      date: dateString,
      time: timeString,
      paymentMethod: _paymentMethod,
      notes: _notesController.text.trim(),
      updatedAt: _existingUpdatedAt ?? DateTime.now().toUtc().toIso8601String(),
    );

    final TransactionsController controller =
        ref.read(transactionsControllerProvider.notifier);
    final TransactionMutationResult result = widget.transactionId != null
        ? await controller.edit(model)
        : await controller.add(model);

    if (!mounted) return;

    switch (result) {
      case MutationSuccess():
        await HapticFeedback.lightImpact();
        setState(() {
          _isSaving = false;
          _isSuccess = true;
          _isDirty = false;
        });
        await Future<void>.delayed(const Duration(milliseconds: 400));
        if (mounted) {
          _closeScreen();
        }
      case MutationConflict(:final TransactionModel current):
        setState(() => _isSaving = false);
        _handleConflict(model, current);
      case MutationFailure(:final String? message):
        setState(() {
          _isSaving = false;
          _errorMessage =
              message ??
              'Could not save to Google Sheets. Check connection and retry.';
        });
    }
  }

  Future<void> _handleConflict(
    TransactionModel attempted,
    TransactionModel remoteCurrent,
  ) async {
    final String? action = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (BuildContext ctx) {
        return AlertDialog(
          title: const Text('Changed elsewhere'),
          content: Text(
            'This transaction was modified in Google Sheets by another session.\n\n'
            'Remote title: ${remoteCurrent.title}\n'
            'Remote amount: ₹${(remoteCurrent.amountMinor / 100).toStringAsFixed(2)}\n\n'
            'Choose how you want to proceed:',
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.pop(ctx, 'cancel'),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx, 'review'),
              child: const Text('Review changes'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, 'keep_mine'),
              child: const Text('Keep mine'),
            ),
          ],
        );
      },
    );

    if (!mounted || action == null) return;

    if (action == 'review') {
      _populateFromModel(remoteCurrent);
      AppFeedback.showInfo(
        context,
        'Loaded the latest values from Google Sheets.',
      );
    } else if (action == 'keep_mine') {
      setState(() => _isSaving = true);
      final TransactionsController controller =
          ref.read(transactionsControllerProvider.notifier);
      final TransactionMutationResult result = await controller.edit(
        attempted,
        force: true,
      );
      if (!mounted) return;
      if (result is MutationSuccess) {
        await HapticFeedback.lightImpact();
        setState(() {
          _isSaving = false;
          _isSuccess = true;
          _isDirty = false;
        });
        await Future<void>.delayed(const Duration(milliseconds: 400));
        if (mounted) _closeScreen();
      } else {
        setState(() {
          _isSaving = false;
          _errorMessage = 'Failed to overwrite remote transaction.';
        });
      }
    }
  }

  String _formatUpdatedAt(String isoString) {
    try {
      final DateTime dt = DateTime.parse(isoString).toLocal();
      return '${formatDate(dt)} at ${formatTime24h(dt)}';
    } catch (_) {
      return isoString;
    }
  }

  IconData _categoryIcon(String name) {
    final String lower = name.toLowerCase();
    if (lower.contains('food') ||
        lower.contains('dining') ||
        lower.contains('restaurant') ||
        lower.contains('tea') ||
        lower.contains('coffee') ||
        lower.contains('fruit')) {
      return Icons.restaurant_rounded;
    }
    if (lower.contains('grocer')) return Icons.shopping_cart_rounded;
    if (lower.contains('transport') ||
        lower.contains('cab') ||
        lower.contains('fuel')) {
      return Icons.directions_car_rounded;
    }
    if (lower.contains('shop') || lower.contains('cloth')) {
      return Icons.shopping_bag_rounded;
    }
    if (lower.contains('bill') ||
        lower.contains('utilit') ||
        lower.contains('electric')) {
      return Icons.receipt_long_rounded;
    }
    if (lower.contains('entertain') || lower.contains('movie')) {
      return Icons.movie_rounded;
    }
    if (lower.contains('health') || lower.contains('medic')) {
      return Icons.local_hospital_rounded;
    }
    if (lower.contains('home') || lower.contains('rent')) {
      return Icons.home_rounded;
    }
    if (lower.contains('salary')) {
      return Icons.account_balance_wallet_rounded;
    }
    if (lower.contains('freelance')) return Icons.laptop_chromebook_rounded;
    if (lower.contains('invest')) return Icons.trending_up_rounded;
    return Icons.category_rounded;
  }
}

class _TypeOptionButton extends StatelessWidget {
  const _TypeOptionButton({
    required this.label,
    required this.icon,
    required this.selected,
    required this.activeColor,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final Color activeColor;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? activeColor : Colors.transparent,
      borderRadius: BorderRadius.circular(AppRadius.tile - 4),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Container(
          height: 44,
          alignment: Alignment.center,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              Icon(
                icon,
                size: 18,
                color: selected ? Colors.white : AppColors.textSecondary,
              ),
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(
                  color: selected ? Colors.white : AppColors.textPrimary,
                  fontWeight: FontWeight.w600,
                  fontSize: 15,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
