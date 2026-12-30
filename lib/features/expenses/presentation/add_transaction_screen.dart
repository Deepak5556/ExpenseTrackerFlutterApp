import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_design_tokens.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/utils/app_feedback.dart';
import '../../../core/utils/category_visuals.dart';
import '../../../core/utils/date_formatters.dart';
import '../../../core/utils/money_formatter.dart';
import '../../../core/utils/sharing_calculator.dart';
import '../../../core/utils/sound_effects.dart';
import '../../../core/utils/text_capitalizer.dart';
import '../../../core/utils/validators.dart';
import '../../../core/widgets/amount_calculator_sheet.dart';
import '../../../core/widgets/category_picker_sheet.dart';
import '../../../core/widgets/common_ui.dart';
import '../../../core/widgets/person_picker_sheets.dart';
import '../../../core/widgets/skeleton_loader.dart';
import '../../../core/widgets/unsaved_changes_guard.dart';
import '../../../routing/app_shell.dart';
import '../../../routing/back_navigation_coordinator.dart';
import '../../../models/category_model.dart';
import '../../../models/expense_allocation_model.dart';
import '../../../models/expense_category.dart';
import '../../../models/expense_transaction.dart' as exp;
import '../../../models/person_model.dart';
import '../../../models/repayment_model.dart';
import '../../../models/settlement_model.dart';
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
  String _paidById = PersonModel.selfId;
  String _paidByName = PersonModel.selfName;
  String _incomeById = '';
  String _incomeByName = '';
  String _legacyIncomeFrom = '';
  String _receivedById = PersonModel.selfId;
  String _receivedByName = PersonModel.selfName;
  exp.IncomeRelationshipType _incomeRelationshipType =
      exp.IncomeRelationshipType.ordinary;
  SettlementDirection _incomeSettlementDirection =
      SettlementDirection.personPaidYou;
  String _relatedSettlementId = '';
  List<String> _paidForIds = <String>[PersonModel.selfId];
  SplitMethod _splitMethod = SplitMethod.equally;
  final Map<String, TextEditingController> _customSplitControllers =
      <String, TextEditingController>{};
  final Map<String, TextEditingController> _percentSplitControllers =
      <String, TextEditingController>{};
  String? _splitErrorText;
  String? _existingUpdatedAt;
  String? _initialPaidById;
  bool _isLoadingExisting = false;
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
      _isLoadingExisting = true;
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

  TransactionType _parseType(String raw) => raw.toLowerCase() == 'income'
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
    TransactionModel? fromExpenseData() {
      final exp.ExpenseTransaction? fallback = ref
          .read(expenseDataProvider)
          .transactions
          .where(
            (exp.ExpenseTransaction t) =>
                t.id.trim() == (widget.transactionId ?? '').trim(),
          )
          .firstOrNull;
      if (fallback == null) return null;
      return TransactionModel(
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
        paidBy: fallback.paidBy,
        paidFor: fallback.paidFor,
        paidById: fallback.paidById,
        paidForIds: fallback.paidForIds,
        splitMethod: fallback.splitMethod,
        allocationRef: fallback.allocationRef,
        incomeFrom: fallback.incomeFrom,
        incomeById: fallback.incomeById,
        receivedById: fallback.receivedById,
        incomeRelationshipType: fallback.incomeRelationshipType,
        relatedSettlementId: fallback.relatedSettlementId,
      );
    }

    final String targetId = (widget.transactionId ?? '').trim();
    // Check already-loaded providers first so offline/cached edits populate
    // immediately without waiting on a redundant full-sheet network fetch.
    TransactionModel? item = fromExpenseData();
    if (item == null) {
      final List<TransactionModel> cachedV4 =
          ref.read(transactionsControllerProvider).value ??
          const <TransactionModel>[];
      item = cachedV4
          .where((TransactionModel t) => t.transactionId.trim() == targetId)
          .firstOrNull;
    }

    if (item == null) {
      try {
        final List<TransactionModel> remote = await ref.read(
          transactionsControllerProvider.future,
        );
        item = remote
            .where((TransactionModel t) => t.transactionId.trim() == targetId)
            .firstOrNull;
      } catch (_) {}
    }

    if (item == null) {
      try {
        await ref.read(expenseDataProvider.notifier).initialize();
        item = fromExpenseData();
      } catch (_) {}
    }

    if (!mounted) return;
    if (item != null) {
      _populateFromModel(item);
    }
    if (mounted) {
      setState(() => _isLoadingExisting = false);
    }
  }

  void _populateFromModel(TransactionModel item) {
    final List<PersonModel> people = ref.read(expenseDataProvider).people;
    final List<ExpenseAllocationModel> existingAllocations = ref
        .read(expenseDataProvider)
        .allocations
        .where(
          (ExpenseAllocationModel a) => a.transactionId == item.transactionId,
        )
        .toList(growable: false);

    final String resolvedPaidById = item.paidById.trim().isNotEmpty
        ? item.paidById.trim()
        : SharingCalculator.resolvePersonIdFromName(
            rawName: item.paidBy,
            people: people,
          );
    final String resolvedPaidByName = SharingCalculator.displayNameForId(
      personId: resolvedPaidById,
      people: people,
      fallbackName: item.paidBy,
    );

    final List<String> resolvedForIds;
    if (existingAllocations.isNotEmpty) {
      resolvedForIds = existingAllocations
          .map((ExpenseAllocationModel a) => a.personId)
          .toSet()
          .toList(growable: false);
    } else if (item.paidForIds.isNotEmpty) {
      resolvedForIds = List<String>.of(item.paidForIds);
    } else {
      final List<String> parts = item.paidFor
          .split(',')
          .map((String s) => s.trim())
          .where((String s) => s.isNotEmpty)
          .toList(growable: false);
      resolvedForIds = parts.isEmpty
          ? <String>[PersonModel.selfId]
          : parts
                .map(
                  (String name) => SharingCalculator.resolvePersonIdFromName(
                    rawName: name,
                    people: people,
                  ),
                )
                .toSet()
                .toList(growable: false);
    }

    _clearSplitControllers();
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
      _paidById = resolvedPaidById;
      _paidByName = resolvedPaidByName;
      _paidForIds = resolvedForIds;
      _splitMethod = item.splitMethod;
      _splitErrorText = null;
      if (existingAllocations.isNotEmpty &&
          item.splitMethod == SplitMethod.custom) {
        for (final ExpenseAllocationModel a in existingAllocations) {
          _customControllerFor(a.personId).text = _formatMinorPlain(
            a.shareMinor,
          );
        }
      } else if (existingAllocations.isNotEmpty &&
          item.splitMethod == SplitMethod.percentage &&
          item.amountMinor > 0) {
        final Map<String, int> byPerson = <String, int>{
          for (final ExpenseAllocationModel a in existingAllocations)
            a.personId: a.shareMinor,
        };
        final Map<String, int> pctHundredths = _sharesToPercentHundredths(
          totalMinor: item.amountMinor,
          ids: resolvedForIds,
          sharesById: byPerson,
        );
        for (final String pid in resolvedForIds) {
          _percentControllerFor(pid).text = _formatPercentHundredths(
            pctHundredths[pid] ?? 0,
          );
        }
      }
      _legacyIncomeFrom = item.incomeFrom.trim();
      _incomeById = item.incomeById.trim();
      _incomeByName = _incomeById.isNotEmpty
          ? SharingCalculator.displayNameForId(
              personId: _incomeById,
              people: people,
              fallbackName: _legacyIncomeFrom,
            )
          : '';
      final String rawRecId = item.receivedById.trim();
      _receivedById = rawRecId.isNotEmpty ? rawRecId : PersonModel.selfId;
      _receivedByName = SharingCalculator.displayNameForId(
        personId: _receivedById,
        people: people,
      );
      _incomeRelationshipType = item.incomeRelationshipType;
      _relatedSettlementId = item.relatedSettlementId.trim();
      final SettlementModel? existingSet = ref
          .read(expenseDataProvider)
          .settlements
          .where(
            (SettlementModel s) =>
                (_relatedSettlementId.isNotEmpty &&
                    s.settlementId.trim() == _relatedSettlementId) ||
                s.relatedTransactionId.trim() == item.transactionId.trim(),
          )
          .firstOrNull;
      if (existingSet != null) {
        _incomeSettlementDirection = existingSet.direction;
        if (_relatedSettlementId.isEmpty) {
          _relatedSettlementId = existingSet.settlementId;
        }
      } else {
        _incomeSettlementDirection =
            (_incomeById.isNotEmpty && _incomeById != PersonModel.selfId)
            ? SettlementDirection.personPaidYou
            : SettlementDirection.youPaidPerson;
      }
      _notesController.text = item.notes;
      _lastTitleText = _titleController.text;
      _lastAmountText = _amountController.text;
      _lastNotesText = _notesController.text;
      _existingUpdatedAt = item.updatedAt;
      _initialPaidById = resolvedPaidById;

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
    _clearSplitControllers();
    setState(() {
      _type = type ?? _parseType(widget.initialType);
      _transactionId = const Uuid().v4();
      _occurredAt = DateTime.now();
      _categoryId = null;
      _categoryName = null;
      _paymentMethod = 'UPI';
      _paidById = PersonModel.selfId;
      _paidByName = PersonModel.selfName;
      _incomeById = '';
      _incomeByName = '';
      _legacyIncomeFrom = '';
      _receivedById = PersonModel.selfId;
      _receivedByName = PersonModel.selfName;
      _incomeRelationshipType = exp.IncomeRelationshipType.ordinary;
      _incomeSettlementDirection = SettlementDirection.personPaidYou;
      _relatedSettlementId = '';
      _paidForIds = <String>[PersonModel.selfId];
      _splitMethod = SplitMethod.equally;
      _splitErrorText = null;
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
      final NavigatorState nav = Navigator.of(context);
      if (nav.canPop()) {
        nav.pop();
      }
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
    _clearSplitControllers();
    _titleController.dispose();
    _amountController.dispose();
    _notesController.dispose();
    _titleFocus.dispose();
    _amountFocus.dispose();
    _notesFocus.dispose();
    super.dispose();
  }

  TextEditingController _customControllerFor(String personId) =>
      _customSplitControllers.putIfAbsent(
        personId,
        () => TextEditingController(),
      );

  TextEditingController _percentControllerFor(String personId) =>
      _percentSplitControllers.putIfAbsent(
        personId,
        () => TextEditingController(),
      );

  void _clearSplitControllers() {
    for (final TextEditingController c in _customSplitControllers.values) {
      c.dispose();
    }
    for (final TextEditingController c in _percentSplitControllers.values) {
      c.dispose();
    }
    _customSplitControllers.clear();
    _percentSplitControllers.clear();
  }

  static String _formatMinorPlain(int minor) {
    final int whole = minor ~/ 100;
    final int cents = (minor % 100).abs();
    if (cents == 0) return '$whole';
    return '$whole.${cents.toString().padLeft(2, '0')}';
  }

  static String _formatPercentHundredths(int hundredths) {
    final int whole = hundredths ~/ 100;
    final int frac = hundredths % 100;
    if (frac == 0) return '$whole';
    if (frac % 10 == 0) return '$whole.${frac ~/ 10}';
    return '$whole.${frac.toString().padLeft(2, '0')}';
  }

  static Map<String, int> _sharesToPercentHundredths({
    required int totalMinor,
    required List<String> ids,
    required Map<String, int> sharesById,
  }) {
    final Map<String, int> out = <String, int>{};
    if (ids.isEmpty || totalMinor <= 0) return out;
    const int totalHundredths = 10000;
    final BigInt totalBig = BigInt.from(totalMinor);
    final List<({int index, String id, BigInt remainder})> remainders =
        <({int index, String id, BigInt remainder})>[];
    int assigned = 0;
    for (int i = 0; i < ids.length; i++) {
      final String pid = ids[i];
      final int share = sharesById[pid] ?? 0;
      final BigInt numerator =
          BigInt.from(share < 0 ? 0 : share) * BigInt.from(totalHundredths);
      final int base = (numerator ~/ totalBig).toInt();
      final BigInt rem = numerator % totalBig;
      out[pid] = base;
      assigned += base;
      if (share > 0) {
        remainders.add((index: i, id: pid, remainder: rem));
      }
    }
    int delta = totalHundredths - assigned;
    if (delta > 0 && remainders.isNotEmpty) {
      remainders.sort((a, b) {
        final int cmp = b.remainder.compareTo(a.remainder);
        if (cmp != 0) return cmp;
        return a.index.compareTo(b.index);
      });
      int cursor = 0;
      while (delta > 0) {
        final String pid = remainders[cursor % remainders.length].id;
        out[pid] = (out[pid] ?? 0) + 1;
        delta--;
        cursor++;
      }
    }
    return out;
  }

  static ({bool valid, int? minor, String? errorMessage}) _parseSplitAmountMinor(
    String raw,
  ) {
    final String normalized = raw.replaceAll(',', '').trim();
    if (normalized.isEmpty) {
      return (valid: true, minor: 0, errorMessage: null);
    }
    if (normalized.startsWith('-')) {
      final String unsigned = normalized.substring(1).trim();
      final String candidate = unsigned.startsWith('.')
          ? '0$unsigned'
          : unsigned;
      if (RegExp(r'^\d+(\.\d{1,2})?$').hasMatch(candidate)) {
        return (
          valid: false,
          minor: null,
          errorMessage: 'Split amounts cannot be negative.',
        );
      }
    }
    final String withLeadingZero = normalized.startsWith('.')
        ? '0$normalized'
        : normalized;
    final int? parsed = FormValidators.parseAmountMinor(withLeadingZero);
    if (parsed == null) {
      return (
        valid: false,
        minor: null,
        errorMessage: 'Enter valid split amounts (up to 2 decimal places).',
      );
    }
    return (valid: true, minor: parsed, errorMessage: null);
  }

  static ({bool valid, double? percentage, String? errorMessage})
  _parseSplitPercentage(String raw) {
    final String normalized = raw.replaceAll(',', '').trim();
    if (normalized.isEmpty) {
      return (valid: true, percentage: 0.0, errorMessage: null);
    }
    if (normalized.startsWith('-')) {
      final String unsigned = normalized.substring(1).trim();
      if (RegExp(r'^(\d+(\.\d+)?|\.\d+)$').hasMatch(unsigned)) {
        return (
          valid: false,
          percentage: null,
          errorMessage: 'Percentages must be between 0% and 100%.',
        );
      }
    }
    final String withLeadingZero = normalized.startsWith('.')
        ? '0$normalized'
        : normalized;
    if (!RegExp(r'^\d+(\.\d{1,4})?$').hasMatch(withLeadingZero)) {
      return (
        valid: false,
        percentage: null,
        errorMessage: 'Enter valid split percentages (0% to 100%).',
      );
    }
    final double? parsed = double.tryParse(withLeadingZero);
    if (parsed == null || !parsed.isFinite) {
      return (
        valid: false,
        percentage: null,
        errorMessage: 'Enter valid split percentages (0% to 100%).',
      );
    }
    return (valid: true, percentage: parsed, errorMessage: null);
  }

  bool get _hasSharedSplit =>
      _type == TransactionType.expense &&
      (_paidForIds.length > 1 ||
          (_paidForIds.length == 1 && _paidForIds.single != _paidById));

  Future<bool> _onWillPop() async {
    if (!_isDirty) return true;
    return UnsavedChangesGuard.confirmNavigation(
      context,
      isDirty: _isDirty,
      onSave: () => _submit(skipNavigationOnSuccess: true),
      onDiscard: widget.transactionId == null ? _resetIfMounted : null,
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
      backgroundColor: context.appColors.pageBackground,
      resizeToAvoidBottomInset: true,
      body: Column(
        children: <Widget>[
          _buildHeader(isEditing),
          Expanded(
            child: _isLoadingExisting
                ? const Center(child: CircularProgressIndicator())
                : GestureDetector(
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
                            children: <Widget>[_buildDateTimeSection()],
                          ),
                          if (_type == TransactionType.expense) ...<Widget>[
                            const SizedBox(height: AppSpacing.x3),
                            _FormCard(
                              children: <Widget>[_buildPaidByForSection()],
                            ),
                          ],
                          if (_type == TransactionType.income) ...<Widget>[
                            const SizedBox(height: AppSpacing.x3),
                            _FormCard(
                              title: 'PERSON TRACKING',
                              children: <Widget>[_buildIncomePersonSection()],
                            ),
                          ],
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
            canPop: !_isDirty && !_isSaving,
            onPopInvokedWithResult: (bool didPop, dynamic _) async {
              if (didPop) return;
              final bool shouldDiscard = await _onWillPop();
              if (shouldDiscard && mounted) {
                setState(() => _isDirty = false);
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
            color: context.appColors.pageBackground,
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
      decoration: BoxDecoration(gradient: context.appColors.brandGradient),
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
            icon: const Icon(
              Icons.close_rounded,
              color: Colors.white,
              size: 24,
            ),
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
    final AppThemeExtension colors = context.appColors;
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: colors.card,
        borderRadius: BorderRadius.circular(AppRadius.tile),
        border: Border.all(color: colors.border),
        boxShadow: AppShadows.card,
      ),
      child: Row(
        children: <Widget>[
          Expanded(
            child: _TypeOptionButton(
              label: 'Expense',
              icon: Icons.north_east_rounded,
              selected: _type == TransactionType.expense,
              activeColor: colors.brandStart,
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
              activeColor: colors.income,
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
    final AppThemeColors colors = context.appColors;
    return TextFormField(
      controller: _titleController,
      focusNode: _titleFocus,
      autofocus: widget.transactionId == null,
      textInputAction: TextInputAction.next,
      onFieldSubmitted: (_) => _amountFocus.requestFocus(),
      scrollPadding: const EdgeInsets.only(bottom: 120),
      maxLength: FormValidators.maxTitleLength,
      textCapitalization: TextCapitalization.sentences,
      decoration: InputDecoration(
        fillColor: colors.mutedSurface,
        labelText: 'Title',
        hintText: 'e.g. Groceries, Dinner, Salary',
        prefixIcon: const Icon(Icons.title_rounded),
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
    final AppThemeColors colors = context.appColors;
    final Color accentColor = _type == TransactionType.income
        ? colors.income
        : colors.brandStart;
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
        fillColor: colors.mutedSurface,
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
    final AsyncValue<List<CategoryModel>> categoriesAsync = ref.watch(
      categoriesListProvider,
    );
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

    // Preserve archived or legacy category on an existing transaction so editing
    // amount/date/notes never drops its category or fails validation.
    if (widget.transactionId != null &&
        _categoryId != null &&
        _categoryId!.isNotEmpty &&
        seenCategoryIds.add(_categoryId!)) {
      final CategoryModel? archivedMatch = allCategories
          .where((CategoryModel c) => c.id == _categoryId)
          .firstOrNull;
      if (archivedMatch != null &&
          archivedMatch.type.toLowerCase() == _type.name) {
        activeCategories.add(archivedMatch);
      } else {
        final ExpenseCategory? dataCat = ref
            .read(expenseDataProvider)
            .categories
            .where((ExpenseCategory c) => c.id == _categoryId)
            .firstOrNull;
        if (dataCat == null || dataCat.type.toLowerCase() == _type.name) {
          activeCategories.add(
            CategoryModel(
              id: _categoryId!,
              name: (dataCat?.name ?? _categoryName ?? _categoryId!).trim(),
              type: _type.name,
              isActive: dataCat?.isActive ?? true,
              monthlyBudgetMinor: dataCat?.monthlyBudgetMinor ?? 0,
            ),
          );
        }
      }
    }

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
            Expanded(
              child: Text(
                'CATEGORY',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: context.appColors.labels,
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
                        : context.appColors.income,
                  ),
                  label: Text(TextCapitalizer.label(cat.name)),
                  selected: validSelectedId == cat.id,
                  selectedColor: context.appColors.income,
                  labelStyle: TextStyle(
                    fontWeight: FontWeight.w600,
                    color: validSelectedId == cat.id
                        ? Colors.white
                        : context.appColors.textPrimary,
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
              color: context.appColors.orangePillSurface,
              borderRadius: BorderRadius.circular(AppRadius.tile),
              border: Border.all(
                color: context.appColors.brandStart.withValues(alpha: 0.3),
              ),
            ),
            child: Row(
              children: <Widget>[
                Icon(
                  Icons.cloud_off_rounded,
                  color: context.appColors.brandStart,
                  size: 20,
                ),
                const SizedBox(width: AppSpacing.x2),
                Expanded(
                  child: Text(
                    'Could not load categories from Google Sheets.',
                    style: TextStyle(
                      color: context.appColors.brandStart,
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
              final AppThemeColors colors = context.appColors;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(AppSpacing.x3),
                    decoration: BoxDecoration(
                      color: colors.mutedSurface,
                      borderRadius: BorderRadius.circular(AppRadius.tile),
                      border: Border.all(
                        color: state.hasError
                            ? colors.brandStart
                            : colors.border,
                      ),
                    ),
                    child: Row(
                      children: <Widget>[
                        Icon(
                          Icons.category_outlined,
                          color: colors.labels,
                          size: 20,
                        ),
                        const SizedBox(width: AppSpacing.x2),
                        Expanded(
                          child: Text(
                            'No ${_type.name} categories available yet. Tap "New category" above.',
                            style: TextStyle(
                              color: colors.textSecondary,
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
                        style: TextStyle(
                          color: colors.brandStart,
                          fontSize: 12,
                        ),
                      ),
                    ),
                ],
              );
            },
          )
        else ...<Widget>[
          Builder(
            builder: (BuildContext context) {
              final ExpenseDataState dataState = ref.watch(expenseDataProvider);
              final CategoryModel? selectedCategory = validSelectedId == null
                  ? null
                  : activeCategories
                        .where((CategoryModel c) => c.id == validSelectedId)
                        .firstOrNull;
              final CategoryVisual? selectedVisual = selectedCategory == null
                  ? null
                  : CategoryVisuals.forCategory(
                      name: selectedCategory.name,
                      type: selectedCategory.type,
                      id: selectedCategory.id,
                    );
              final Set<String> allExistingIds = <String>{
                for (final CategoryModel c in allCategories) c.id,
                for (final ExpenseCategory c in dataState.categories) c.id,
              };

              return FormField<String>(
                key: ValueKey<String>(
                  'cat-selector-${_type.name}-${validSelectedId ?? 'none'}',
                ),
                initialValue: validSelectedId,
                validator: (_) => FormValidators.validateCategory(_categoryId),
                builder: (FormFieldState<String> fieldState) {
                  return CommonSelectorField(
                    key: const Key('category-selector-field'),
                    valueText: selectedCategory == null
                        ? ''
                        : TextCapitalizer.label(selectedCategory.name),
                    placeholder: 'Select a ${_type.name} category',
                    isPlaceholder: selectedCategory == null,
                    leadingIcon: selectedVisual == null
                        ? AppIcons.category
                        : null,
                    leadingIconWidget: selectedVisual == null
                        ? null
                        : Container(
                            width: 30,
                            height: 30,
                            decoration: BoxDecoration(
                              color: selectedVisual.background,
                              borderRadius: BorderRadius.circular(8),
                            ),
                            alignment: Alignment.center,
                            child: Icon(
                              selectedVisual.icon,
                              size: 16,
                              color: selectedVisual.foreground,
                            ),
                          ),
                    errorText: fieldState.errorText,
                    enabled: !_isSaving,
                    onTap: () async {
                      FocusScope.of(context).unfocus();
                      final CategoryPickerResult? picked =
                          await showCategoryPickerSheet(
                            context: context,
                            transactionType: _type.name,
                            activeCategories: activeCategories,
                            transactions: dataState.transactions,
                            recentCategoryIds: dataState.recentCategoryIds,
                            allExistingIds: allExistingIds,
                            selectedCategoryId: validSelectedId,
                            onCreateCategory:
                                (
                                  CategoryModel newCat,
                                  String iconKey,
                                  int? colorIndex,
                                ) async {
                                  await ref
                                      .read(categoriesListProvider.notifier)
                                      .addCategory(newCat);
                                  await ref
                                      .read(expenseDataProvider.notifier)
                                      .setCategoryVisual(
                                        categoryId: newCat.id,
                                        iconKey: iconKey,
                                        colorIndex: colorIndex,
                                      );
                                },
                          );
                      if (picked != null && mounted) {
                        ref
                            .read(expenseDataProvider.notifier)
                            .recordCategorySelected(picked.category.id);
                        setState(() {
                          _categoryId = picked.category.id;
                          _categoryName = picked.category.name;
                          _isDirty = true;
                        });
                        fieldState.didChange(picked.category.id);
                      }
                    },
                  );
                },
              );
            },
          ),
        ],
      ],
    );
  }

  Widget _buildPaidByForSection() {
    final ExpenseDataState dataState = ref.watch(expenseDataProvider);
    final List<PersonModel> people = dataState.people;
    final String paidByLabel = SharingCalculator.displayNameForId(
      personId: _paidById,
      people: people,
      fallbackName: _paidByName,
    );
    final List<PersonModel> selectedBeneficiaries = _paidForIds
        .map(
          (String pid) => pid == PersonModel.selfId
              ? kSelfPerson
              : (people.where((PersonModel p) => p.id == pid).firstOrNull ??
                    PersonModel(
                      id: pid,
                      name: SharingCalculator.displayNameForId(
                        personId: pid,
                        people: people,
                      ),
                    )),
        )
        .toList(growable: false);
    final String paidForSummaryText = selectedBeneficiaries.isEmpty
        ? 'Select beneficiaries'
        : selectedBeneficiaries.map((PersonModel p) => p.name).join(', ');

    Future<PersonModel> createPersonCallback(String name, String notes) {
      return ref
          .read(expenseDataProvider.notifier)
          .createPerson(name: name, notes: notes);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        CommonSelectorField(
          key: const Key('paid-by-selector'),
          label: 'PAID BY',
          leadingIcon: AppIcons.payer,
          valueText: paidByLabel,
          enabled: !_isSaving,
          onTap: () async {
            FocusScope.of(context).unfocus();
            final PersonModel? picked = await showSinglePersonPickerSheet(
              context: context,
              title: 'Who paid?',
              people: people,
              recentPersonIds: dataState.recentPersonIds,
              selectedPersonId: _paidById,
              onAddPerson: createPersonCallback,
            );
            if (picked != null && mounted) {
              ref
                  .read(expenseDataProvider.notifier)
                  .recordPersonSelected(picked.id);
              setState(() {
                _paidById = picked.id;
                _paidByName = picked.name;
                _isDirty = true;
              });
            }
          },
        ),
        const SizedBox(height: AppSpacing.x3),
        CommonSelectorField(
          key: const Key('paid-for-selector'),
          label: 'PAID FOR',
          leadingIcon: AppIcons.people,
          valueText: paidForSummaryText,
          isPlaceholder: selectedBeneficiaries.isEmpty,
          placeholder: 'Select people',
          enabled: !_isSaving,
          onTap: () async {
            FocusScope.of(context).unfocus();
            final List<PersonModel>? picked = await showMultiPersonPickerSheet(
              context: context,
              title: 'Paid for (select one or more)',
              people: people,
              recentPersonIds: dataState.recentPersonIds,
              selectedPersonIds: _paidForIds,
              onAddPerson: createPersonCallback,
            );
            if (picked != null && picked.isNotEmpty && mounted) {
              for (final PersonModel p in picked) {
                ref
                    .read(expenseDataProvider.notifier)
                    .recordPersonSelected(p.id);
              }
              setState(() {
                _paidForIds = picked
                    .map((PersonModel p) => p.id)
                    .toList(growable: false);
                _seedControllersForMethod(_splitMethod);
                _splitErrorText = null;
                _isDirty = true;
              });
            }
          },
        ),
        if (selectedBeneficiaries.length > 1 ||
            (selectedBeneficiaries.length == 1 &&
                selectedBeneficiaries.single.id !=
                    PersonModel.selfId)) ...<Widget>[
          const SizedBox(height: AppSpacing.x2),
          Wrap(
            spacing: AppSpacing.x2,
            runSpacing: AppSpacing.x1,
            children: <Widget>[
              for (final PersonModel p in selectedBeneficiaries)
                InputChip(
                  key: Key('paid-for-chip-${p.id}'),
                  label: Text(p.name),
                  onDeleted: (!_isSaving && selectedBeneficiaries.length > 1)
                      ? () {
                          setState(() {
                            _paidForIds = _paidForIds
                                .where((String id) => id != p.id)
                                .toList(growable: false);
                            _seedControllersForMethod(_splitMethod);
                            _splitErrorText = null;
                            _isDirty = true;
                          });
                        }
                      : null,
                ),
            ],
          ),
        ],
        if (_hasSharedSplit) ...<Widget>[
          const SizedBox(height: AppSpacing.x4),
          _buildSplitBreakdownSection(
            beneficiaries: selectedBeneficiaries,
            currency: dataState.currency,
          ),
        ],
      ],
    );
  }

  void _seedControllersForMethod(SplitMethod method) {
    final int amountMinor =
        FormValidators.parseAmountMinor(_amountController.text) ?? 0;
    if (method == SplitMethod.custom && _paidForIds.isNotEmpty) {
      final SplitAllocationResult eq =
          SharingCalculator.computeSplitAllocations(
            totalMinor: amountMinor > 0
                ? amountMinor
                : _paidForIds.length * 100,
            beneficiaryIds: _paidForIds,
            method: SplitMethod.equally,
          );
      for (final String pid in _paidForIds) {
        final TextEditingController ctrl = _customControllerFor(pid);
        if (ctrl.text.trim().isEmpty && amountMinor > 0) {
          ctrl.text = _formatMinorPlain(eq.sharesMinorByPersonId[pid] ?? 0);
        }
      }
    } else if (method == SplitMethod.percentage && _paidForIds.isNotEmpty) {
      const int totalHundredths = 10000;
      final int count = _paidForIds.length;
      final int baseHundredths = totalHundredths ~/ count;
      final int remainder = totalHundredths % count;
      for (int i = 0; i < count; i++) {
        final String pid = _paidForIds[i];
        final TextEditingController ctrl = _percentControllerFor(pid);
        if (ctrl.text.trim().isEmpty) {
          final int valHundredths = baseHundredths + (i < remainder ? 1 : 0);
          ctrl.text = _formatPercentHundredths(valHundredths);
        }
      }
    }
  }

  SplitAllocationResult _evaluateCurrentSplit(int amountMinor) {
    final Map<String, int> customAmounts = <String, int>{};
    final Map<String, double> percentages = <String, double>{};
    if (_splitMethod == SplitMethod.custom) {
      for (final String pid in _paidForIds) {
        final String raw = _customControllerFor(pid).text;
        final ({String? errorMessage, int? minor, bool valid}) parsed =
            _parseSplitAmountMinor(raw);
        if (!parsed.valid) {
          return SplitAllocationResult(
            sharesMinorByPersonId: const <String, int>{},
            errorMessage: parsed.errorMessage,
          );
        }
        customAmounts[pid] = parsed.minor ?? 0;
      }
    } else if (_splitMethod == SplitMethod.percentage) {
      for (final String pid in _paidForIds) {
        final String raw = _percentControllerFor(pid).text;
        final ({String? errorMessage, double? percentage, bool valid}) parsed =
            _parseSplitPercentage(raw);
        if (!parsed.valid) {
          return SplitAllocationResult(
            sharesMinorByPersonId: const <String, int>{},
            errorMessage: parsed.errorMessage,
          );
        }
        percentages[pid] = parsed.percentage ?? 0.0;
      }
    }
    return SharingCalculator.computeSplitAllocations(
      totalMinor: amountMinor,
      beneficiaryIds: _paidForIds,
      method: _splitMethod,
      customAmountsMinor: customAmounts,
      percentages: percentages,
    );
  }

  Widget _buildSplitBreakdownSection({
    required List<PersonModel> beneficiaries,
    required String currency,
  }) {
    final int amountMinor =
        FormValidators.parseAmountMinor(_amountController.text) ?? 0;
    final SplitAllocationResult preview = amountMinor > 0
        ? _evaluateCurrentSplit(amountMinor)
        : const SplitAllocationResult(sharesMinorByPersonId: <String, int>{});
    final String symbol = currencySymbol(currency);

    return Container(
      padding: const EdgeInsets.all(AppSpacing.x3),
      decoration: BoxDecoration(
        color: AppColors.mutedSurface,
        borderRadius: BorderRadius.circular(AppRadius.tile),
        border: Border.all(
          color:
              (_splitErrorText != null || (amountMinor > 0 && !preview.isValid))
              ? AppColors.brandStart
              : AppColors.border,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          const CommonSectionHeader(title: 'SPLIT METHOD'),
          const SizedBox(height: AppSpacing.x2),
          SegmentedButton<SplitMethod>(
            key: const Key('split-method-segmented'),
            segments: const <ButtonSegment<SplitMethod>>[
              ButtonSegment<SplitMethod>(
                value: SplitMethod.equally,
                label: Text('Equally'),
              ),
              ButtonSegment<SplitMethod>(
                value: SplitMethod.custom,
                label: Text('Custom'),
              ),
              ButtonSegment<SplitMethod>(
                value: SplitMethod.percentage,
                label: Text('%'),
              ),
            ],
            selected: <SplitMethod>{_splitMethod},
            onSelectionChanged: _isSaving
                ? null
                : (Set<SplitMethod> value) {
                    setState(() {
                      _splitMethod = value.single;
                      _seedControllersForMethod(_splitMethod);
                      _splitErrorText = null;
                      _isDirty = true;
                    });
                  },
          ),
          const SizedBox(height: AppSpacing.x3),
          for (int i = 0; i < beneficiaries.length; i++) ...<Widget>[
            if (i > 0) const SizedBox(height: AppSpacing.x2),
            Row(
              children: <Widget>[
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        beneficiaries[i].name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      if (amountMinor > 0 &&
                          preview.sharesMinorByPersonId.containsKey(
                            beneficiaries[i].id,
                          ))
                        Text(
                          'Share: ${formatMoney(preview.sharesMinorByPersonId[beneficiaries[i].id]!, currency: currency)}',
                          style: TextStyle(
                            fontSize: 12,
                            color: context.appColors.textSecondary,
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: AppSpacing.x2),
                if (_splitMethod == SplitMethod.equally)
                  Text(
                    amountMinor > 0
                        ? formatMoney(
                            preview.sharesMinorByPersonId[beneficiaries[i]
                                    .id] ??
                                0,
                            currency: currency,
                          )
                        : '$symbol 0',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: context.appColors.textPrimary,
                    ),
                  )
                else if (_splitMethod == SplitMethod.custom)
                  SizedBox(
                    width: 112,
                    child: TextField(
                      key: Key('custom-split-input-${beneficiaries[i].id}'),
                      controller: _customControllerFor(beneficiaries[i].id),
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      textAlign: TextAlign.end,
                      decoration: InputDecoration(
                        isDense: true,
                        fillColor: context.appColors.card,
                        prefixText: '$symbol ',
                        hintText: '0',
                      ),
                      onChanged: (_) => setState(() {
                        _splitErrorText = null;
                        _isDirty = true;
                      }),
                    ),
                  )
                else
                  SizedBox(
                    width: 96,
                    child: TextField(
                      key: Key('percent-split-input-${beneficiaries[i].id}'),
                      controller: _percentControllerFor(beneficiaries[i].id),
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      textAlign: TextAlign.end,
                      decoration: InputDecoration(
                        isDense: true,
                        fillColor: context.appColors.card,
                        suffixText: '%',
                        hintText: '0',
                      ),
                      onChanged: (_) => setState(() {
                        _splitErrorText = null;
                        _isDirty = true;
                      }),
                    ),
                  ),
              ],
            ),
          ],
          if (_splitErrorText != null ||
              (amountMinor > 0 && !preview.isValid)) ...<Widget>[
            const SizedBox(height: AppSpacing.x2),
            Text(
              _splitErrorText ?? preview.errorMessage!,
              style: TextStyle(
                color: context.appColors.brandStart,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildDateTimeSection() {
    final AppThemeColors colors = context.appColors;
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
                    color: colors.mutedSurface,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(AppRadius.tile),
                      side: BorderSide(
                        color: fieldState.hasError
                            ? colors.brandStart
                            : colors.border,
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
                            Icon(
                              Icons.calendar_today_rounded,
                              size: 18,
                              color: colors.brandStart,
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
                    color: colors.mutedSurface,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(AppRadius.tile),
                      side: BorderSide(color: colors.border),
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
                            Icon(
                              Icons.schedule_rounded,
                              size: 18,
                              color: colors.brandStart,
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
      decoration: InputDecoration(
        fillColor: context.appColors.mutedSurface,
        labelText: 'Notes (optional)',
        hintText: 'Add any extra details or tags',
        prefixIcon: const Icon(Icons.notes_rounded),
        alignLabelWithHint: true,
      ),
      validator: FormValidators.validateNotes,
    );
  }

  Widget _buildIncomePersonSection() {
    final ExpenseDataState dataState = ref.watch(expenseDataProvider);
    final List<PersonModel> people = dataState.people;
    final AppThemeColors colors = context.appColors;

    final String resolvedIncomeByName = _incomeById.isNotEmpty
        ? SharingCalculator.displayNameForId(
            personId: _incomeById,
            people: people,
            fallbackName: _incomeByName,
          )
        : '';
    final String resolvedReceivedByName = SharingCalculator.displayNameForId(
      personId: _receivedById,
      people: people,
      fallbackName: _receivedByName,
    );

    Future<PersonModel> createPersonCallback(String name, String notes) {
      return ref
          .read(expenseDataProvider.notifier)
          .createPerson(name: name, notes: notes);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        CommonSelectorField(
          key: const Key('income-by-selector'),
          label: 'INCOME BY',
          leadingIcon: AppIcons.payer,
          valueText: resolvedIncomeByName,
          isPlaceholder: resolvedIncomeByName.isEmpty,
          placeholder: 'Select person (optional)',
          enabled: !_isSaving,
          onTap: () async {
            FocusScope.of(context).unfocus();
            final PersonModel? picked = await showSinglePersonPickerSheet(
              context: context,
              title: 'Income by',
              people: people,
              recentPersonIds: dataState.recentPersonIds,
              selectedPersonId: _incomeById,
              onAddPerson: createPersonCallback,
            );
            if (picked != null && mounted) {
              ref
                  .read(expenseDataProvider.notifier)
                  .recordPersonSelected(picked.id);
              setState(() {
                _incomeById = picked.id;
                _incomeByName = picked.name;
                _legacyIncomeFrom = picked.name;
                if (picked.id != PersonModel.selfId) {
                  _incomeSettlementDirection =
                      SettlementDirection.personPaidYou;
                }
                _isDirty = true;
              });
            }
          },
        ),
        if (_incomeById.isNotEmpty) ...<Widget>[
          const SizedBox(height: AppSpacing.x1),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              key: const Key('income-by-clear-btn'),
              onPressed: _isSaving
                  ? null
                  : () => setState(() {
                      _incomeById = '';
                      _incomeByName = '';
                      if (_receivedById == PersonModel.selfId ||
                          _receivedById.isEmpty) {
                        _incomeRelationshipType =
                            exp.IncomeRelationshipType.ordinary;
                      }
                      _isDirty = true;
                    }),
              icon: const Icon(Icons.clear_rounded, size: 16),
              label: const Text('Clear Income By'),
            ),
          ),
        ] else if (_legacyIncomeFrom.isNotEmpty) ...<Widget>[
          const SizedBox(height: AppSpacing.x1),
          Text(
            'Legacy source recorded: $_legacyIncomeFrom',
            style: Theme.of(context).textTheme.bodySmall
                ?.copyWith(color: colors.textSecondary),
          ),
        ],
        const SizedBox(height: AppSpacing.x3),
        CommonSelectorField(
          key: const Key('received-by-selector'),
          label: 'INCOME FOR',
          leadingIcon: AppIcons.income,
          valueText: resolvedReceivedByName,
          enabled: !_isSaving,
          onTap: () async {
            FocusScope.of(context).unfocus();
            final PersonModel? picked = await showSinglePersonPickerSheet(
              context: context,
              title: 'Income for',
              people: people,
              recentPersonIds: dataState.recentPersonIds,
              selectedPersonId: _receivedById,
              onAddPerson: createPersonCallback,
            );
            if (picked != null && mounted) {
              ref
                  .read(expenseDataProvider.notifier)
                  .recordPersonSelected(picked.id);
              setState(() {
                _receivedById = picked.id;
                _receivedByName = picked.name;
                if ((_incomeById.isEmpty ||
                        _incomeById == PersonModel.selfId) &&
                    picked.id != PersonModel.selfId) {
                  _incomeSettlementDirection =
                      SettlementDirection.youPaidPerson;
                }
                _isDirty = true;
              });
            }
          },
        ),
        if ((_incomeById.isNotEmpty && _incomeById != PersonModel.selfId) ||
            (_receivedById.isNotEmpty &&
                _receivedById != PersonModel.selfId)) ...<Widget>[
          const SizedBox(height: AppSpacing.x3),
          Container(
            padding: const EdgeInsets.all(AppSpacing.x3),
            decoration: BoxDecoration(
              color: colors.mutedSurface,
              borderRadius: BorderRadius.circular(AppRadius.tile),
              border: Border.all(color: colors.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  'IS THIS MONEY REPAYABLE?',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: colors.labels,
                    letterSpacing: 0.7,
                  ),
                ),
                const SizedBox(height: AppSpacing.x2),
                SegmentedButton<exp.IncomeRelationshipType>(
                  key: const Key('income-relationship-selector'),
                  segments: const <ButtonSegment<exp.IncomeRelationshipType>>[
                    ButtonSegment<exp.IncomeRelationshipType>(
                      value: exp.IncomeRelationshipType.ordinary,
                      label: Text('No, Ordinary'),
                    ),
                    ButtonSegment<exp.IncomeRelationshipType>(
                      value: exp.IncomeRelationshipType.repayable,
                      label: Text('Yes, Return'),
                    ),
                    ButtonSegment<exp.IncomeRelationshipType>(
                      value: exp.IncomeRelationshipType.settlementRepayment,
                      label: Text('Split Settle'),
                    ),
                  ],
                  selected: <exp.IncomeRelationshipType>{
                    _incomeRelationshipType,
                  },
                  onSelectionChanged: _isSaving
                      ? null
                      : (Set<exp.IncomeRelationshipType> val) => setState(() {
                          _incomeRelationshipType = val.single;
                          _isDirty = true;
                        }),
                ),
                const SizedBox(height: AppSpacing.x2),
                if (_incomeRelationshipType ==
                    exp.IncomeRelationshipType.ordinary)
                  Text(
                    'No, this is ordinary income. Recorded strictly as income without creating a repayment obligation.',
                    style: Theme.of(context).textTheme.bodySmall
                        ?.copyWith(color: colors.textSecondary),
                  )
                else if (_incomeRelationshipType ==
                    exp.IncomeRelationshipType.repayable)
                  Text(
                    'Yes, I need to return this money. Adds this amount to your Settlements -> You Owe balance without changing income totals.',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: colors.brandStart,
                      fontWeight: FontWeight.w600,
                    ),
                  )
                else ...<Widget>[
                  Text(
                    'Also records a linked settlement payment cleanly without double counting income totals.',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: colors.income,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.x2),
                  DropdownButtonFormField<SettlementDirection>(
                    key: const Key('income-settlement-direction-dropdown'),
                    initialValue: _incomeSettlementDirection,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Settlement direction',
                      isDense: true,
                    ),
                    items: <DropdownMenuItem<SettlementDirection>>[
                      DropdownMenuItem<SettlementDirection>(
                        value: SettlementDirection.personPaidYou,
                        child: Text(
                          '${(_incomeById.isNotEmpty && _incomeById != PersonModel.selfId) ? resolvedIncomeByName : resolvedReceivedByName} paid you (reduces what they owe you)',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      DropdownMenuItem<SettlementDirection>(
                        value: SettlementDirection.youPaidPerson,
                        child: Text(
                          'You paid ${(_receivedById.isNotEmpty && _receivedById != PersonModel.selfId) ? resolvedReceivedByName : resolvedIncomeByName} (reduces what you owe them)',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                    onChanged: _isSaving
                        ? null
                        : (SettlementDirection? d) {
                            if (d != null) {
                              setState(() {
                                _incomeSettlementDirection = d;
                                _isDirty = true;
                              });
                            }
                          },
                  ),
                ],
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildPaymentMethodSection() {
    final AppThemeColors colors = context.appColors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          'PAYMENT METHOD',
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w600,
            color: colors.labels,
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
                selectedColor: colors.brandStart,
                labelStyle: TextStyle(
                  color: _paymentMethod == method
                      ? Colors.white
                      : colors.textPrimary,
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
    final AppThemeColors colors = context.appColors;
    final bool disableForInvalid = _hasSubmitted && !_isFormCurrentlyValid;
    return Container(
      padding: EdgeInsets.fromLTRB(
        AppSpacing.x4,
        AppSpacing.x3,
        AppSpacing.x4,
        MediaQuery.paddingOf(context).bottom + AppSpacing.x3,
      ),
      decoration: BoxDecoration(
        color: colors.card,
        border: Border(top: BorderSide(color: colors.border)),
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
    final ExpenseDataState dataState = ref.read(expenseDataProvider);
    final List<CategoryModel> allCategories =
        ref.read(categoriesListProvider).value ?? const <CategoryModel>[];
    final List<CategoryModel> activeCategories = <CategoryModel>[
      for (final CategoryModel c in allCategories)
        if (c.type.toLowerCase() == _type.name && c.isActive) c,
    ];
    final Set<String> allExistingIds = <String>{
      for (final CategoryModel c in allCategories) c.id,
      for (final ExpenseCategory c in dataState.categories) c.id,
    };

    final CategoryPickerResult? picked = await showCategoryPickerSheet(
      context: context,
      transactionType: _type.name,
      activeCategories: activeCategories,
      transactions: dataState.transactions,
      recentCategoryIds: dataState.recentCategoryIds,
      allExistingIds: allExistingIds,
      selectedCategoryId: _categoryId,
      onCreateCategory:
          (CategoryModel newCat, String iconKey, int? colorIndex) async {
            await ref.read(categoriesListProvider.notifier).addCategory(newCat);
            await ref
                .read(expenseDataProvider.notifier)
                .setCategoryVisual(
                  categoryId: newCat.id,
                  iconKey: iconKey,
                  colorIndex: colorIndex,
                );
          },
    );
    if (picked != null && mounted) {
      ref
          .read(expenseDataProvider.notifier)
          .recordCategorySelected(picked.category.id);
      setState(() {
        _categoryId = picked.category.id;
        _categoryName = picked.category.name;
        _isDirty = true;
      });
    }
  }

  Future<bool> _submit({bool skipNavigationOnSuccess = false}) async {
    if (_isSaving) return false;
    FocusScope.of(context).unfocus();

    setState(() {
      _hasSubmitted = true;
      _errorMessage = null;
      _splitErrorText = null;
    });

    if (!_formKey.currentState!.validate() || _categoryId == null) {
      setState(() {
        _errorMessage = _categoryId == null
            ? 'Please choose a category before saving.'
            : 'Please fix the highlighted fields before saving.';
      });
      return false;
    }

    final int? amountMinor = FormValidators.parseAmountMinor(
      _amountController.text,
    );
    if (amountMinor == null || amountMinor < FormValidators.minAmountMinor) {
      setState(
        () => _errorMessage = 'Please enter a valid amount greater than 0.',
      );
      return false;
    }

    SplitAllocationResult? splitResult;
    if (_hasSharedSplit) {
      splitResult = _evaluateCurrentSplit(amountMinor);
      if (!splitResult.isValid) {
        setState(() {
          _splitErrorText = splitResult!.errorMessage;
          _errorMessage = splitResult.errorMessage;
        });
        return false;
      }
    }

    final bool isEditing = widget.transactionId != null;
    if (isEditing && _type == TransactionType.expense) {
      final List<ExpenseAllocationModel> paidAllocs = ref
          .read(expenseDataProvider)
          .allocations
          .where(
            (ExpenseAllocationModel a) =>
                a.transactionId == _transactionId && a.paidMinor > 0,
          )
          .toList(growable: false);
      if (paidAllocs.isNotEmpty) {
        final bool payerChanged =
            _initialPaidById != null && _paidById != _initialPaidById;
        final Map<String, int> nextShares =
            _hasSharedSplit && splitResult != null
            ? splitResult.sharesMinorByPersonId
            : const <String, int>{};
        final bool breaksPaidShare = paidAllocs.any((ExpenseAllocationModel a) {
          final int? newShare = nextShares[a.personId];
          return newShare == null || newShare < a.paidMinor;
        });
        if (payerChanged || breaksPaidShare) {
          final bool? proceed = await showDialog<bool>(
            context: context,
            builder: (BuildContext dialogContext) => AlertDialog(
              title: const Text('Recorded Settlements Affected'),
              content: const Text(
                'This expense already has recorded payments/settlements. Saving these changes will update the split balances without deleting your settlement history. Continue?',
              ),
              actions: <Widget>[
                TextButton(
                  onPressed: () => Navigator.of(dialogContext).pop(false),
                  child: const Text('Cancel'),
                ),
                FilledButton(
                  onPressed: () => Navigator.of(dialogContext).pop(true),
                  child: const Text('Save Changes'),
                ),
              ],
            ),
          );
          if (proceed != true || !mounted) {
            return false;
          }
        }
      }
    } else if (isEditing &&
        _type == TransactionType.income &&
        _incomeRelationshipType != exp.IncomeRelationshipType.repayable) {
      final bool hasExistingRepayments = ref
          .read(expenseDataProvider)
          .repayments
          .any(
            (RepaymentModel r) =>
                r.sourceIncomeTransactionId.trim() == _transactionId.trim() &&
                r.returnedAmountMinor > 0,
          );
      if (hasExistingRepayments) {
        final bool? proceed = await showDialog<bool>(
          context: context,
          builder: (BuildContext dialogContext) => AlertDialog(
            title: const Text('Remove repayment history?'),
            content: const Text(
              'This income already has recorded return payments under Settlements -> You Owe. Changing it to non-repayable will also delete its repayment history. Continue?',
            ),
            actions: <Widget>[
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () => Navigator.of(dialogContext).pop(true),
                child: const Text('Confirm & Save'),
              ),
            ],
          ),
        );
        if (proceed != true || !mounted) {
          return false;
        }
      }
    }

    setState(() => _isSaving = true);

    final String dateString =
        '${_occurredAt.year.toString().padLeft(4, '0')}-${_occurredAt.month.toString().padLeft(2, '0')}-${_occurredAt.day.toString().padLeft(2, '0')}';
    final String timeString =
        '${_occurredAt.hour.toString().padLeft(2, '0')}:${_occurredAt.minute.toString().padLeft(2, '0')}';

    final List<PersonModel> people = ref.read(expenseDataProvider).people;
    final String resolvedPaidBy = _type == TransactionType.expense
        ? SharingCalculator.displayNameForId(
            personId: _paidById,
            people: people,
            fallbackName: _paidByName,
          )
        : 'Me';
    final List<String> resolvedForIds = _type == TransactionType.expense
        ? _paidForIds
        : const <String>[PersonModel.selfId];
    final String resolvedPaidFor = _type == TransactionType.expense
        ? resolvedForIds
              .map(
                (String pid) => SharingCalculator.displayNameForId(
                  personId: pid,
                  people: people,
                ),
              )
              .join(', ')
        : 'Me';

    final String resolvedIncomeFrom = _type == TransactionType.income
        ? (_incomeById.isNotEmpty
              ? SharingCalculator.displayNameForId(
                  personId: _incomeById,
                  people: people,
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
    final exp.IncomeRelationshipType effectiveRelType =
        (_type == TransactionType.income && externalIncomePersonId.isNotEmpty)
        ? _incomeRelationshipType
        : exp.IncomeRelationshipType.ordinary;
    final String plannedSettlementId =
        effectiveRelType == exp.IncomeRelationshipType.settlementRepayment
        ? (_relatedSettlementId.isNotEmpty
              ? _relatedSettlementId
              : 'set-inc-$_transactionId')
        : '';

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
      paidBy: resolvedPaidBy,
      paidFor: resolvedPaidFor,
      paidById: _type == TransactionType.expense
          ? _paidById
          : PersonModel.selfId,
      paidForIds: resolvedForIds,
      splitMethod: _type == TransactionType.expense
          ? _splitMethod
          : SplitMethod.equally,
      allocationRef: _hasSharedSplit ? _transactionId : '',
      incomeFrom: resolvedIncomeFrom,
      incomeById: _type == TransactionType.income ? _incomeById : '',
      receivedById: _type == TransactionType.income
          ? (_receivedById.isNotEmpty ? _receivedById : PersonModel.selfId)
          : '',
      incomeRelationshipType: effectiveRelType,
      relatedSettlementId: plannedSettlementId,
    );

    final TransactionsController controller = ref.read(
      transactionsControllerProvider.notifier,
    );
    final TransactionMutationResult result = isEditing
        ? await controller.edit(model)
        : await controller.add(model);

    if (!mounted) return false;

    switch (result) {
      case MutationSuccess():
        final ExpenseDataController dataNotifier = ref.read(
          expenseDataProvider.notifier,
        );
        if (_type == TransactionType.income) {
          try {
            await dataNotifier.syncLinkedIncomeSettlement(
              transactionId: _transactionId,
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
            await dataNotifier.syncLinkedRepaymentForIncome(
              incomeTransaction: exp.ExpenseTransaction(
                id: _transactionId,
                type: exp.TransactionType.income,
                title: _titleController.text.trim(),
                amountMinor: amountMinor,
                categoryId: _categoryId!,
                categoryName: _categoryName ?? 'Other',
                occurredAt: _occurredAt,
                paymentMethod: _paymentMethod,
                notes: _notesController.text.trim(),
                incomeFrom: resolvedIncomeFrom,
                incomeById: _incomeById,
                receivedById: _receivedById.isNotEmpty
                    ? _receivedById
                    : PersonModel.selfId,
                incomeRelationshipType: effectiveRelType,
              ),
              isRepayable:
                  effectiveRelType == exp.IncomeRelationshipType.repayable,
            );
          } catch (error) {
            if (mounted) {
              AppFeedback.showUserError(
                context,
                error,
                isSyncContext: true,
                fallbackMessage:
                    'Income saved, but linked repayment could not update right now. Try syncing again.',
              );
            }
          }
        }
        if (_hasSharedSplit && splitResult != null) {
          final String nowIso = DateTime.now().toUtc().toIso8601String();
          final List<ExpenseAllocationModel> prevAllocations = ref
              .read(expenseDataProvider)
              .allocations
              .where(
                (ExpenseAllocationModel a) => a.transactionId == _transactionId,
              )
              .toList(growable: false);
          final List<ExpenseAllocationModel> nextAllocations =
              <ExpenseAllocationModel>[
                for (final MapEntry<String, int> e
                    in splitResult.sharesMinorByPersonId.entries)
                  _buildAllocationEntry(
                    transactionId: _transactionId,
                    personId: e.key,
                    shareMinor: e.value,
                    previous: prevAllocations
                        .where(
                          (ExpenseAllocationModel a) => a.personId == e.key,
                        )
                        .firstOrNull,
                    nowIso: nowIso,
                  ),
              ];
          try {
            await dataNotifier.saveTransactionAllocations(
              _transactionId,
              nextAllocations,
            );
          } catch (_) {}
        } else if (ref
            .read(expenseDataProvider)
            .allocations
            .any(
              (ExpenseAllocationModel a) => a.transactionId == _transactionId,
            )) {
          try {
            await dataNotifier.saveTransactionAllocations(
              _transactionId,
              const <ExpenseAllocationModel>[],
            );
          } catch (_) {}
        }
        await _onSaveConfirmed(
          isEditing: isEditing,
          skipNavigation: skipNavigationOnSuccess,
        );
        return true;
      case MutationQueuedOffline():
        if (mounted) {
          setState(() => _isDirty = false);
          AppFeedback.showQueuedOffline(
            context,
            'Saved locally. Will sync to Google Sheets automatically when connected.',
          );
          if (skipNavigationOnSuccess) {
            if (!isEditing) {
              _resetForm();
            } else {
              setState(() => _isSaving = false);
            }
          } else {
            _closeAndGoHome();
            if (isEditing && mounted) {
              setState(() => _isSaving = false);
            }
          }
        }
        return true;
      case MutationConflict(:final TransactionModel current):
        setState(() => _isSaving = false);
        await _handleConflict(model, current);
        return false;
      case MutationFailure(:final String? message):
        setState(() {
          _isSaving = false;
          _errorMessage =
              message ??
              'Could not save to Google Sheets. Check connection and retry.';
        });
        return false;
    }
  }

  ExpenseAllocationModel _buildAllocationEntry({
    required String transactionId,
    required String personId,
    required int shareMinor,
    required ExpenseAllocationModel? previous,
    required String nowIso,
  }) {
    final int paid = (previous?.paidMinor ?? 0).clamp(0, shareMinor);
    final AllocationPaymentStatus status = shareMinor <= 0 || paid >= shareMinor
        ? AllocationPaymentStatus.paid
        : paid > 0
        ? AllocationPaymentStatus.partiallyPaid
        : AllocationPaymentStatus.pending;
    return ExpenseAllocationModel(
      allocationId:
          previous?.allocationId ?? 'alc-${const Uuid().v4().substring(0, 12)}',
      transactionId: transactionId,
      personId: personId,
      shareMinor: shareMinor,
      paidMinor: paid,
      paymentStatus: status,
      createdAt: previous?.createdAt ?? nowIso,
      updatedAt: nowIso,
    );
  }

  Future<void> _onSaveConfirmed({
    required bool isEditing,
    bool skipNavigation = false,
  }) async {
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
      if (skipNavigation) {
        if (!isEditing) {
          _resetForm();
        } else {
          setState(() => _isSaving = false);
        }
      } else {
        _closeAndGoHome();
        if (isEditing && mounted) {
          setState(() => _isSaving = false);
        }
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
      final TransactionsController controller = ref.read(
        transactionsControllerProvider.notifier,
      );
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

  IconData _categoryIcon(String name, {String? id}) =>
      CategoryVisuals.forCategory(
        name: name,
        type: _type.name,
        id: id ?? _categoryId ?? '',
      ).icon;
}

class _FormCard extends StatelessWidget {
  const _FormCard({required this.children, this.title});

  final List<Widget> children;
  final String? title;

  @override
  Widget build(BuildContext context) {
    final AppThemeColors colors = context.appColors;
    return Container(
      padding: const EdgeInsets.all(AppSpacing.x4),
      decoration: BoxDecoration(
        color: colors.card,
        borderRadius: BorderRadius.circular(AppRadius.card),
        border: Border.all(color: colors.border),
        boxShadow: AppShadows.card,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          if (title != null) ...<Widget>[
            Text(
              title!,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: colors.labels,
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
    final AppThemeColors colors = context.appColors;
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
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.x2),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                Icon(
                  icon,
                  size: 18,
                  color: selected ? Colors.white : colors.textSecondary,
                ),
                const SizedBox(width: 6),
                Text(
                  label,
                  maxLines: 1,
                  style: TextStyle(
                    color: selected ? Colors.white : colors.textPrimary,
                    fontWeight: FontWeight.w600,
                    fontSize: 15,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
