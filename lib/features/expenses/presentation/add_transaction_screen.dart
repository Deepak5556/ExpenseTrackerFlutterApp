import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_design_tokens.dart';
import '../../../core/utils/app_feedback.dart';
import '../../../core/utils/category_visuals.dart';
import '../../../core/utils/date_formatters.dart';
import '../../../core/utils/money_formatter.dart';
import '../../../core/utils/sound_effects.dart';
import '../../../core/utils/text_capitalizer.dart';
import '../../../core/utils/validators.dart';
import '../../../core/widgets/amount_calculator_sheet.dart';
import '../../../core/widgets/skeleton_loader.dart';
import '../../../routing/app_shell.dart';
import '../../../routing/back_navigation_coordinator.dart';
import '../../../models/category_model.dart';
import '../../../models/expense_category.dart';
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

  final FocusNode _titleFocus = FocusNode();
  final FocusNode _amountFocus = FocusNode();
  final FocusNode _notesFocus = FocusNode();

  late TransactionType _type;
  late String _transactionId;
  DateTime _occurredAt = DateTime.now();
  String? _categoryId;
  String? _categoryName;
  String _paymentMethod = 'UPI';
  String? _existingUpdatedAt;

  bool _isSaving = false;
  bool _hasSubmitted = false;
  String? _errorMessage;
  bool _isDirty = false;
  bool _registeredInShell = false;
  BackNavigationCoordinator? _coordinator;
  String _lastTitleText = '';
  String _lastAmountText = '';
  String _lastNotesText = '';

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
  void didChangeDependencies() {
    super.didChangeDependencies();
    final bool inShell =
        widget.transactionId == null && AppShell.maybeOf(context) != null;
    if (inShell && !_registeredInShell) {
      _coordinator = ref.read(backNavigationCoordinatorProvider);
      _coordinator!.unsavedAddGuard = _guardShellBack;
      _coordinator!.resetUnsavedAddForm = _resetIfMounted;
      _registeredInShell = true;
    } else if (!inShell && _registeredInShell) {
      _unregisterShellCoordinator();
    }
  }

  void _unregisterShellCoordinator() {
    if (!_registeredInShell) return;
    if (identical(_coordinator?.unsavedAddGuard, _guardShellBack)) {
      _coordinator!.unsavedAddGuard = null;
    }
    if (identical(_coordinator?.resetUnsavedAddForm, _resetIfMounted)) {
      _coordinator!.resetUnsavedAddForm = null;
    }
    _registeredInShell = false;
  }

  Future<bool> _guardShellBack() => _onWillPop();

  void _resetIfMounted() {
    if (mounted) {
      _resetForm();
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
      raw.toLowerCase() == 'income'
      ? TransactionType.income
      : TransactionType.expense;

  void _onFieldChanged() {
    if (!mounted) return;
    final String title = _titleController.text;
    final String amount = _amountController.text;
    final String notes = _notesController.text;
    final bool textChanged =
        title != _lastTitleText ||
        amount != _lastAmountText ||
        notes != _lastNotesText;
    if (!textChanged) return;
    _lastTitleText = title;
    _lastAmountText = amount;
    _lastNotesText = notes;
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
            .where(
              (TransactionModel t) => t.transactionId == widget.transactionId,
            )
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
      _lastTitleText = _titleController.text;
      _lastAmountText = _amountController.text;
      _lastNotesText = _notesController.text;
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
    _lastTitleText = '';
    _lastAmountText = '';
    _lastNotesText = '';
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
      _hasSubmitted = false;
      _errorMessage = null;
      _isDirty = false;
    });
  }

  void _closeAndGoHome() {
    FocusScope.of(context).unfocus();
    final GoRouter? router = GoRouter.maybeOf(context);
    if (router == null) {
      if (widget.transactionId == null) {
        _resetForm();
      }
      Navigator.of(context).maybePop();
      return;
    }
    if (widget.transactionId == null) {
      _resetForm();
      if (router.canPop()) {
        router.pop();
      }
      router.go('/home');
    } else {
      if (router.canPop()) {
        router.pop();
      } else {
        router.go('/home');
      }
    }
  }

  @override
  void dispose() {
    _unregisterShellCoordinator();
    _titleController.dispose();
    _amountController.dispose();
    _notesController.dispose();
    _titleFocus.dispose();
    _amountFocus.dispose();
    _notesFocus.dispose();
    super.dispose();
  }

  Future<bool> _onWillPop() async {
    if (!_isDirty) return true;
    return await AppFeedback.showConfirmationDialog(
      context,
      title: 'Discard unsaved changes?',
      message:
          'You have unconfirmed edits. If you leave now, your changes will not be saved.',
      confirmLabel: 'Discard',
      cancelLabel: 'Stay',
      isDestructive: true,
    );
  }

  bool get _isFormCurrentlyValid =>
      FormValidators.validateTitle(_titleController.text) == null &&
      FormValidators.validateAmount(_amountController.text) == null &&
      FormValidators.validateCategory(_categoryId) == null &&
      FormValidators.validateDate(_occurredAt) == null &&
      FormValidators.validateNotes(_notesController.text) == null;

  @override
  Widget build(BuildContext context) {
    final bool isCompact = MediaQuery.sizeOf(context).width < 600;
    final bool isEditing = widget.transactionId != null;
    final bool insideShellAddTab =
        !isEditing && AppShell.maybeOf(context) != null;

    final Widget scaffoldContent = Scaffold(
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
                      AppSpacing.x4,
                      AppSpacing.x4,
                      AppSpacing.x8,
                    ),
                    children: <Widget>[
                      AnimatedSize(
                        duration: AppMotion.stateChange,
                        curve: AppMotion.curve,
                        child: _errorMessage != null
                            ? _buildErrorBanner()
                            : const SizedBox.shrink(),
                      ),
                      _buildTypeSegmentedControl(),
                      const SizedBox(height: AppSpacing.x4),
                      _FormCard(
                        children: <Widget>[
                          _buildTitleField(),
                          const SizedBox(height: AppSpacing.x3),
                          _buildAmountField(),
                          const SizedBox(height: AppSpacing.x3),
                          _buildCategorySection(),
                        ],
                      ),
                      const SizedBox(height: AppSpacing.x3),
                      _FormCard(
                        title: 'DATE & TIME',
                        children: <Widget>[
                          _buildDateTimeSection(),
                        ],
                      ),
                      const SizedBox(height: AppSpacing.x3),
                      _FormCard(
                        title: 'ADDITIONAL DETAILS',
                        children: <Widget>[
                          _buildNotesField(),
                          const SizedBox(height: AppSpacing.x4),
                          _buildPaymentMethodSection(),
                        ],
                      ),
                      const SizedBox(height: AppSpacing.x6),
                    ],
                  ),
                ),
              ),
            ),
            _buildStickyBottomBar(isEditing),
          ],
        ),
      );

    final Widget content = insideShellAddTab
        ? scaffoldContent
        : PopScope(
            canPop: false,
            onPopInvokedWithResult: (bool didPop, dynamic _) async {
              if (didPop) return;
              final bool shouldDiscard = await _onWillPop();
              if (shouldDiscard && mounted) {
                _closeAndGoHome();
              }
            },
            child: scaffoldContent,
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
                      _closeAndGoHome();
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
        boxShadow: AppShadows.card,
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

  Widget _buildTitleField() {
    return TextFormField(
      controller: _titleController,
      focusNode: _titleFocus,
      autofocus: widget.transactionId == null,
      textInputAction: TextInputAction.next,
      onFieldSubmitted: (_) => _amountFocus.requestFocus(),
      scrollPadding: const EdgeInsets.only(bottom: 120),
      maxLength: FormValidators.maxTitleLength,
      textCapitalization: TextCapitalization.sentences,
      decoration: const InputDecoration(
        fillColor: AppColors.mutedSurface,
        labelText: 'Title',
        hintText: 'e.g. Groceries, Dinner, Salary',
        prefixIcon: Icon(Icons.title_rounded),
        counterText: '',
      ),
      validator: FormValidators.validateTitle,
    );
  }

  Future<void> _openAmountCalculator(String currency, Color accentColor) async {
    FocusScope.of(context).unfocus();
    final String? result = await showAmountCalculatorModal(
      context,
      initialAmount: _amountController.text,
      currency: currency,
      accentColor: accentColor,
    );
    if (result == null || !mounted) return;
    setState(() {
      _amountController.value = TextEditingValue(
        text: result,
        selection: TextSelection.collapsed(offset: result.length),
      );
      _isDirty = true;
      _errorMessage = null;
    });
  }

  Widget _buildAmountField() {
    final Color accentColor = _type == TransactionType.income
        ? AppColors.income
        : AppColors.brandStart;
    final String activeCurrency = ref.watch(expenseDataProvider).currency;
    return TextFormField(
      controller: _amountController,
      focusNode: _amountFocus,
      textInputAction: TextInputAction.next,
      onFieldSubmitted: (_) => FocusScope.of(context).unfocus(),
      scrollPadding: const EdgeInsets.only(bottom: 120),
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      inputFormatters: FormValidators.amountInputFormatters(),
      style: TextStyle(
        fontSize: 22,
        fontWeight: FontWeight.w700,
        color: accentColor,
        fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
      ),
      decoration: InputDecoration(
        fillColor: AppColors.mutedSurface,
        labelText: 'Amount',
        hintText: '0.00',
        prefixIcon: Padding(
          padding: const EdgeInsets.only(left: 14, right: 6),
          child: Text(
            currencySymbol(activeCurrency),
            style: TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w700,
              color: accentColor,
            ),
          ),
        ),
        prefixIconConstraints: const BoxConstraints(minWidth: 0, minHeight: 0),
        suffixIcon: IconButton(
          key: const Key('amount-calculator-btn'),
          tooltip: 'Open calculator',
          onPressed: _isSaving
              ? null
              : () => _openAmountCalculator(activeCurrency, accentColor),
          icon: Icon(Icons.calculate_outlined, color: accentColor),
        ),
        errorMaxLines: 2,
      ),
      validator: FormValidators.validateAmount,
    );
  }

  Widget _buildCategorySection() {
    final AsyncValue<List<CategoryModel>> categoriesAsync =
        ref.watch(categoriesListProvider);
    final List<CategoryModel> allCategories =
        categoriesAsync.value ?? const <CategoryModel>[];
    final Set<String> seenCategoryIds = <String>{};
    final List<CategoryModel> activeCategories = <CategoryModel>[
      for (final CategoryModel c in allCategories)
        if (c.type.toLowerCase() == _type.name &&
            c.isActive &&
            seenCategoryIds.add(c.id))
          c,
    ];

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
            const Expanded(
              child: Text(
                'CATEGORY',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: AppColors.labels,
                  letterSpacing: 0.8,
                ),
              ),
            ),
            const SizedBox(width: AppSpacing.x2),
            Flexible(
              child: TextButton.icon(
                onPressed: _isSaving ? null : _showAddCategorySheet,
                style: TextButton.styleFrom(
                  minimumSize: const Size(48, 32),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.x2,
                    vertical: 2,
                  ),
                ),
                icon: const Icon(Icons.add_rounded, size: 17),
                label: const Text(
                  'New category',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.x1),
        if (_type == TransactionType.income &&
            activeCategories.isNotEmpty) ...<Widget>[
          Wrap(
            key: const Key('income-source-chips'),
            spacing: AppSpacing.x2,
            runSpacing: AppSpacing.x2,
            children: <Widget>[
              for (final CategoryModel cat in activeCategories)
                ChoiceChip(
                  avatar: Icon(
                    _categoryIcon(cat.name),
                    size: 16,
                    color: validSelectedId == cat.id
                        ? Colors.white
                        : AppColors.income,
                  ),
                  label: Text(TextCapitalizer.label(cat.name)),
                  selected: validSelectedId == cat.id,
                  selectedColor: AppColors.income,
                  labelStyle: TextStyle(
                    fontWeight: FontWeight.w600,
                    color: validSelectedId == cat.id
                        ? Colors.white
                        : AppColors.textPrimary,
                  ),
                  onSelected: _isSaving
                      ? null
                      : (_) {
                          setState(() {
                            _categoryId = cat.id;
                            _categoryName = cat.name;
                            _isDirty = true;
                          });
                        },
                ),
            ],
          ),
          const SizedBox(height: AppSpacing.x2),
        ],
        if (categoriesAsync.isLoading &&
            !categoriesAsync.hasValue &&
            ref.watch(expenseDataProvider).isConnected)
          const SkeletonBox(
            width: double.infinity,
            height: 54,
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
                      color: AppColors.mutedSurface,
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
              fillColor: AppColors.mutedSurface,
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
                          TextCapitalizer.label(cat.name),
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
                  child: Material(
                    color: AppColors.mutedSurface,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(AppRadius.tile),
                      side: BorderSide(
                        color: fieldState.hasError
                            ? AppColors.brandStart
                            : AppColors.border,
                      ),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: _isSaving ? null : _pickDate,
                      child: Container(
                        constraints: const BoxConstraints(minHeight: 50),
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.x3,
                          vertical: AppSpacing.x2,
                        ),
                        child: Row(
                          children: <Widget>[
                            const Icon(
                              Icons.calendar_today_rounded,
                              size: 18,
                              color: AppColors.brandStart,
                            ),
                            const SizedBox(width: AppSpacing.x2),
                            Expanded(
                              child: Text(
                                formatDate(_occurredAt),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: AppSpacing.x2),
                Expanded(
                  child: Material(
                    color: AppColors.mutedSurface,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(AppRadius.tile),
                      side: const BorderSide(color: AppColors.border),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: _isSaving ? null : _pickTime,
                      child: Container(
                        constraints: const BoxConstraints(minHeight: 50),
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.x3,
                          vertical: AppSpacing.x2,
                        ),
                        child: Row(
                          children: <Widget>[
                            const Icon(
                              Icons.schedule_rounded,
                              size: 18,
                              color: AppColors.brandStart,
                            ),
                            const SizedBox(width: AppSpacing.x2),
                            Expanded(
                              child: Text(
                                formatTime24h(_occurredAt),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
            if (fieldState.hasError)
              Padding(
                padding: const EdgeInsets.only(left: AppSpacing.x2, top: 6),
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
        fillColor: AppColors.mutedSurface,
        labelText: 'Notes (optional)',
        hintText: 'Add any extra details or tags',
        prefixIcon: Icon(Icons.notes_rounded),
        alignLabelWithHint: true,
      ),
      validator: FormValidators.validateNotes,
    );
  }

  Widget _buildPaymentMethodSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        const Text(
          'PAYMENT METHOD',
          style: TextStyle(
            fontSize: 11,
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
                label: Text(TextCapitalizer.label(method)),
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
    final Set<String> existingIds = <String>{
      for (final CategoryModel c
          in ref.read(categoriesListProvider).value ?? const <CategoryModel>[])
        c.id,
      for (final ExpenseCategory c
          in ref.read(expenseDataProvider).categories)
        c.id,
    };

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.pageBackground,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(AppRadius.sheet),
        ),
      ),
      builder: (BuildContext ctx) => _AddCategorySheet(
        typeName: _type.name,
        existingIds: existingIds,
        onSave: (CategoryModel newCat) async {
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
        },
      ),
    );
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

    final int? amountMinor = FormValidators.parseAmountMinor(
      _amountController.text,
    );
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
    final bool isEditing = widget.transactionId != null;
    final TransactionMutationResult result = isEditing
        ? await controller.edit(model)
        : await controller.add(model);

    if (!mounted) return;

    switch (result) {
      case MutationSuccess():
        await _onSaveConfirmed(isEditing: isEditing);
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

  Future<void> _onSaveConfirmed({required bool isEditing}) async {
    unawaited(HapticFeedback.lightImpact());
    unawaited(SoundEffects.playExpenseSuccess());
    final String label = _type == TransactionType.income ? 'Income' : 'Expense';
    final String toastMessage = isEditing
        ? '$label updated successfully'
        : '$label added successfully';

    if (mounted) {
      setState(() {
        _isDirty = false;
      });
      AppFeedback.showSuccess(context, toastMessage);
      _closeAndGoHome();
      if (isEditing && mounted) {
        setState(() => _isSaving = false);
      }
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
        await _onSaveConfirmed(isEditing: true);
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

  IconData _categoryIcon(String name) => CategoryVisuals.forCategory(
    name: name,
    type: _type.name,
    id: _categoryId ?? '',
  ).icon;
}

class _FormCard extends StatelessWidget {
  const _FormCard({required this.children, this.title});

  final List<Widget> children;
  final String? title;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(AppSpacing.x4),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(AppRadius.card),
        border: Border.all(color: AppColors.border),
        boxShadow: AppShadows.card,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          if (title != null) ...<Widget>[
            Text(
              title!,
              style: const TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: AppColors.labels,
                letterSpacing: 0.8,
              ),
            ),
            const SizedBox(height: AppSpacing.x2),
          ],
          ...children,
        ],
      ),
    );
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
        child: AnimatedContainer(
          duration: AppMotion.press,
          curve: AppMotion.curve,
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

class _AddCategorySheet extends StatefulWidget {
  const _AddCategorySheet({
    required this.typeName,
    required this.existingIds,
    required this.onSave,
  });

  final String typeName;
  final Set<String> existingIds;
  final Future<void> Function(CategoryModel category) onSave;

  @override
  State<_AddCategorySheet> createState() => _AddCategorySheetState();
}

class _AddCategorySheetState extends State<_AddCategorySheet> {
  final TextEditingController _nameController = TextEditingController();
  String? _sheetError;
  bool _savingCategory = false;

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final String name = _nameController.text.trim();
    if (name.isEmpty) {
      setState(() => _sheetError = 'Category name is required');
      return;
    }
    setState(() {
      _savingCategory = true;
      _sheetError = null;
    });
    final String slug = name
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
        .replaceAll(RegExp(r'^-|-$'), '');
    final String baseId =
        'cat-${slug.isEmpty ? DateTime.now().millisecondsSinceEpoch : slug}';
    final String newId = widget.existingIds.contains(baseId)
        ? '$baseId-${const Uuid().v4().substring(0, 6)}'
        : baseId;
    final CategoryModel newCat = CategoryModel(
      id: newId,
      name: name,
      type: widget.typeName,
    );
    try {
      await widget.onSave(newCat);
      if (mounted) {
        Navigator.pop(context);
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _savingCategory = false;
          _sheetError = error
              .toString()
              .replaceFirst('Bad state: ', '')
              .replaceFirst('Exception: ', '');
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(
        AppSpacing.x4,
        AppSpacing.x4,
        AppSpacing.x4,
        MediaQuery.viewInsetsOf(context).bottom + AppSpacing.x4,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            'Add ${widget.typeName} category',
            style: Theme.of(context).textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: AppSpacing.x3),
          TextField(
            key: const Key('inline-add-category-field'),
            controller: _nameController,
            autofocus: true,
            maxLength: 40,
            textCapitalization: TextCapitalization.words,
            onChanged: (_) {
              if (_sheetError != null) {
                setState(() => _sheetError = null);
              }
            },
            decoration: InputDecoration(
              fillColor: AppColors.card,
              labelText: 'Category name',
              hintText: 'e.g. Subscriptions, Gifts',
              errorText: _sheetError,
            ),
          ),
          const SizedBox(height: AppSpacing.x3),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              key: const Key('inline-add-category-save-btn'),
              onPressed: _savingCategory ? null : _submit,
              child: _savingCategory
                  ? const SizedBox.square(
                      dimension: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                      ),
                    )
                  : const Text('Add category'),
            ),
          ),
        ],
      ),
    );
  }
}
