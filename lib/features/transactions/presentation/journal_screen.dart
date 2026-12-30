import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/errors/app_error_handler.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_design_tokens.dart';
import '../../../core/utils/date_formatters.dart';
import '../../../core/utils/journal_paginator.dart';
import '../../../core/utils/money_formatter.dart';
import '../../../core/utils/text_capitalizer.dart';
import '../../../core/utils/transaction_deduplicator.dart';
import '../../../core/utils/window_size_class.dart';
import '../../../core/widgets/app_error_widgets.dart';
import '../../../core/widgets/app_pagination_bar.dart';
import '../../../core/widgets/design_system_widgets.dart';
import '../../../core/widgets/offline_banner.dart';
import '../../../core/widgets/skeleton_loader.dart';
import '../../../features/data/expense_data_provider.dart';
import '../../../models/expense_category.dart';
import '../../../models/expense_transaction.dart';

class JournalScreen extends ConsumerStatefulWidget {
  const JournalScreen({super.key});

  @override
  ConsumerState<JournalScreen> createState() => _JournalScreenState();
}

class _JournalScreenState extends ConsumerState<JournalScreen> {
  final TextEditingController _searchController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  String _query = '';
  String _type = 'all';
  String? _categoryId;
  String? _paymentMethod;
  DateTime? _month = DateTime(DateTime.now().year, DateTime.now().month);
  DateTime? _customStartDate;
  DateTime? _customEndDate;
  String? _dateRangeError;
  String _sort = 'newest';
  int _pageIndex = 0;
  int _pageSizeDays = JournalPaginator.defaultPageDays;

  List<ExpenseTransaction>? _cachedSourceTx;
  String? _cachedQuery;
  String? _cachedType;
  String? _cachedCategoryId;
  String? _cachedPaymentMethod;
  DateTime? _cachedMonth;
  DateTime? _cachedCustomStartDate;
  DateTime? _cachedCustomEndDate;
  String? _cachedSort;
  String? _cachedCurrency;
  int? _cachedPageIndex;
  int? _cachedPageSizeDays;
  _JournalViewData? _cachedViewData;

  @override
  void dispose() {
    _scrollController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  void _scrollToTop() {
    if (_scrollController.hasClients) {
      _scrollController.animateTo(
        0,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOut,
      );
    }
  }

  String _activePeriodLabel() {
    if (_customStartDate != null && _customEndDate != null) {
      return '${formatDate(_customStartDate!)} – ${formatDate(_customEndDate!)}';
    }
    if (_customStartDate != null) {
      return 'From ${formatDate(_customStartDate!)}';
    }
    if (_customEndDate != null) {
      return 'Until ${formatDate(_customEndDate!)}';
    }
    if (_month != null) {
      return formatMonthLabel(_month!);
    }
    return 'All dates';
  }

  _JournalViewData _getViewData(ExpenseDataState data) {
    final bool cacheValid =
        _cachedViewData != null &&
        identical(_cachedSourceTx, data.transactions) &&
        _cachedQuery == _query &&
        _cachedType == _type &&
        _cachedCategoryId == _categoryId &&
        _cachedPaymentMethod == _paymentMethod &&
        _cachedMonth == _month &&
        _cachedCustomStartDate == _customStartDate &&
        _cachedCustomEndDate == _customEndDate &&
        _cachedSort == _sort &&
        _cachedCurrency == data.currency &&
        _cachedPageIndex == _pageIndex &&
        _cachedPageSizeDays == _pageSizeDays;
    if (cacheValid) return _cachedViewData!;

    final List<ExpenseTransaction> sourceTransactions =
        deduplicateExpenseTransactions(data.transactions);

    final Set<String> methodSet = <String>{};
    for (final ExpenseTransaction t in sourceTransactions) {
      final String m = t.paymentMethod.trim();
      if (m.isNotEmpty) methodSet.add(m);
    }
    final List<String> paymentMethods = methodSet.toList()..sort();

    final String query = _query.toLowerCase().trim();
    final bool hasAmountToken =
        query.isNotEmpty && RegExp(r'[0-9₹$€£]').hasMatch(query);
    final String? methodLower = _paymentMethod?.toLowerCase();

    final List<ExpenseTransaction> items = <ExpenseTransaction>[];
    for (final ExpenseTransaction item in sourceTransactions) {
      if (_type != 'all' && item.type.name != _type) continue;
      if (_categoryId != null && item.categoryId != _categoryId) continue;
      if (methodLower != null &&
          item.paymentMethod.trim().toLowerCase() != methodLower) {
        continue;
      }
      if (_customStartDate != null || _customEndDate != null) {
        final DateTime localDay = JournalPaginator.dateOnly(item.occurredAt);
        if (_customStartDate != null &&
            localDay.isBefore(JournalPaginator.dateOnly(_customStartDate!))) {
          continue;
        }
        if (_customEndDate != null &&
            localDay.isAfter(JournalPaginator.dateOnly(_customEndDate!))) {
          continue;
        }
      } else if (_month != null &&
          (item.occurredAt.year != _month!.year ||
              item.occurredAt.month != _month!.month)) {
        continue;
      }
      if (query.isNotEmpty) {
        final bool textHit =
            item.title.toLowerCase().contains(query) ||
            item.categoryName.toLowerCase().contains(query) ||
            item.notes.toLowerCase().contains(query) ||
            item.paymentMethod.toLowerCase().contains(query) ||
            item.paidBy.toLowerCase().contains(query) ||
            item.paidFor.toLowerCase().contains(query);
        if (!textHit &&
            (!hasAmountToken ||
                !formatMoney(
                  item.amountMinor,
                  currency: data.currency,
                ).toLowerCase().contains(query))) {
          continue;
        }
      }
      items.add(item);
    }

    items.sort((ExpenseTransaction a, ExpenseTransaction b) {
      switch (_sort) {
        case 'oldest':
          return compareTransactionsChronological(a, b, newestFirst: false);
        case 'amount_high':
          final int cmp = b.amountMinor.compareTo(a.amountMinor);
          return cmp != 0 ? cmp : compareTransactionsChronological(a, b);
        case 'amount_low':
          final int cmp = a.amountMinor.compareTo(b.amountMinor);
          return cmp != 0 ? cmp : compareTransactionsChronological(a, b);
        default:
          return compareTransactionsChronological(a, b, newestFirst: true);
      }
    });

    final JournalPageSlice pageSlice = JournalPaginator.paginate(
      filteredTransactions: items,
      selectedMonth: (_customStartDate != null || _customEndDate != null)
          ? null
          : _month,
      customStartDate: _customStartDate,
      customEndDate: _customEndDate,
      pageIndex: _pageIndex,
      pageSizeDays: _pageSizeDays,
      newestFirst: _sort != 'oldest',
    );
    final List<ExpenseTransaction> pageItems = pageSlice.items;

    int expenseTotal = 0;
    int incomeTotal = 0;
    for (final ExpenseTransaction item in pageItems) {
      if (item.type == TransactionType.income) {
        incomeTotal += item.amountMinor;
      } else {
        expenseTotal += item.amountMinor;
      }
    }

    final bool groupByDay = _sort == 'newest' || _sort == 'oldest';
    final List<_DateGroup> groups = _groupTransactions(
      pageItems,
      groupByDay: groupByDay,
    );

    final List<_JournalRow> flatRows = <_JournalRow>[];
    for (int g = 0; g < groups.length; g++) {
      final _DateGroup group = groups[g];
      flatRows.add(
        _JournalRow.header(
          headerLabel: group.label.toUpperCase(),
          netLabel: group.netLabelForCurrency(data.currency),
          isFirstGroup: g == 0,
        ),
      );
      for (int i = 0; i < group.items.length; i++) {
        flatRows.add(
          _JournalRow.tx(
            item: group.items[i],
            isFirstInGroup: i == 0,
            isLastInGroup: i == group.items.length - 1,
          ),
        );
      }
    }

    final _JournalViewData computed = _JournalViewData(
      paymentMethods: paymentMethods,
      filteredCount: pageItems.length,
      totalFilteredCount: items.length,
      window: pageSlice.window,
      expenseTotalMinor: expenseTotal,
      incomeTotalMinor: incomeTotal,
      rows: flatRows,
    );

    _cachedSourceTx = data.transactions;
    _cachedQuery = _query;
    _cachedType = _type;
    _cachedCategoryId = _categoryId;
    _cachedPaymentMethod = _paymentMethod;
    _cachedMonth = _month;
    _cachedCustomStartDate = _customStartDate;
    _cachedCustomEndDate = _customEndDate;
    _cachedSort = _sort;
    _cachedCurrency = data.currency;
    _cachedPageIndex = _pageIndex;
    _cachedPageSizeDays = _pageSizeDays;
    _cachedViewData = computed;
    return computed;
  }

  @override
  Widget build(BuildContext context) {
    final ExpenseDataState data = ref.watch(expenseDataProvider);
    final _JournalViewData view = _getViewData(data);
    final List<String> paymentMethods = view.paymentMethods;
    final double hPad = context.windowSizeClass.pagePadding;

    return Scaffold(
      backgroundColor: context.appColors.pageBackground,
      appBar: AppBar(
        title: const Text('Expense Journal'),
        actions: <Widget>[
          IconButton(
            tooltip: 'Sync with Google Sheets',
            onPressed: data.loading
                ? null
                : () => ref.read(expenseDataProvider.notifier).refresh(),
            icon: data.loading
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.sync_rounded),
          ),
          IconButton(
            tooltip: 'Add transaction',
            onPressed: () => context.go('/add'),
            icon: const Icon(Icons.add_rounded),
          ),
        ],
      ),
      body: RefreshIndicator(
        color: context.appColors.brandStart,
        backgroundColor: context.appColors.card,
        onRefresh: () async {
          if (data.isConnected) {
            await ref.read(expenseDataProvider.notifier).refresh();
          }
        },
        child: CustomScrollView(
          key: const PageStorageKey<String>('journal-scroll'),
          controller: _scrollController,
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: <Widget>[
            SliverPadding(
              padding: EdgeInsets.fromLTRB(
                hPad,
                AppSpacing.x4,
                hPad,
                view.totalFilteredCount == 0 ? AppSpacing.x8 : AppSpacing.x2,
              ),
              sliver: SliverToBoxAdapter(
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(
                      maxWidth: AppSpacing.contentMaxWidth,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        // GPay-style crisp pill search bar
                        SearchBar(
                          key: const ValueKey<String>('journal-search'),
                          controller: _searchController,
                          onChanged: (String value) => setState(() {
                            _query = value;
                            _pageIndex = 0;
                          }),
                          hintText: 'Search transactions, categories, or notes',
                          elevation: const WidgetStatePropertyAll<double>(0),
                          backgroundColor: WidgetStatePropertyAll<Color>(
                            context.appColors.card,
                          ),
                          side: WidgetStatePropertyAll<BorderSide>(
                            BorderSide(color: context.appColors.border),
                          ),
                          shape: WidgetStatePropertyAll<OutlinedBorder>(
                            RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(28),
                            ),
                          ),
                          leading: Icon(
                            Icons.search_rounded,
                            color: context.appColors.textSecondary,
                          ),
                          trailing: <Widget>[
                            if (_query.isNotEmpty)
                              IconButton(
                                tooltip: 'Clear search',
                                onPressed: () {
                                  _searchController.clear();
                                  setState(() {
                                    _query = '';
                                    _pageIndex = 0;
                                  });
                                },
                                icon: const Icon(Icons.close_rounded),
                              ),
                            PopupMenuButton<String>(
                              tooltip: 'Sort transactions',
                              initialValue: _sort,
                              onSelected: (String value) => setState(() {
                                _sort = value;
                                _pageIndex = 0;
                              }),
                              itemBuilder: (BuildContext context) =>
                                  const <PopupMenuEntry<String>>[
                                    PopupMenuItem<String>(
                                      value: 'newest',
                                      child: Text('Newest first'),
                                    ),
                                    PopupMenuItem<String>(
                                      value: 'oldest',
                                      child: Text('Oldest first'),
                                    ),
                                    PopupMenuItem<String>(
                                      value: 'amount_high',
                                      child: Text('Amount: high to low'),
                                    ),
                                    PopupMenuItem<String>(
                                      value: 'amount_low',
                                      child: Text('Amount: low to high'),
                                    ),
                                  ],
                              icon: Icon(
                                Icons.tune_rounded,
                                color: context.appColors.textSecondary,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: AppSpacing.x3),
                        // Single-row horizontal GPay-style filter pills
                        SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            children: <Widget>[
                              _GPayFilterPill(
                                icon: Icons.calendar_month_outlined,
                                label: _activePeriodLabel(),
                                selected:
                                    _month != null ||
                                    _customStartDate != null ||
                                    _customEndDate != null,
                                hasDropdown: true,
                                onTap: _chooseMonth,
                                onLongPress:
                                    (_month != null ||
                                        _customStartDate != null ||
                                        _customEndDate != null)
                                    ? () => setState(() {
                                        _month = null;
                                        _customStartDate = null;
                                        _customEndDate = null;
                                        _dateRangeError = null;
                                        _pageIndex = 0;
                                      })
                                    : null,
                              ),
                              const SizedBox(width: AppSpacing.x2),
                              PopupMenuButton<String>(
                                key: const Key('journal-quick-date-menu'),
                                tooltip: 'Quick date range',
                                onSelected: _applyQuickDatePreset,
                                itemBuilder: (BuildContext context) =>
                                    const <PopupMenuEntry<String>>[
                                      PopupMenuItem<String>(
                                        value: 'today',
                                        child: Text('Today'),
                                      ),
                                      PopupMenuItem<String>(
                                        value: 'yesterday',
                                        child: Text('Yesterday'),
                                      ),
                                      PopupMenuItem<String>(
                                        value: 'this_week',
                                        child: Text('This Week'),
                                      ),
                                      PopupMenuItem<String>(
                                        value: 'this_month',
                                        child: Text('This Month'),
                                      ),
                                      PopupMenuItem<String>(
                                        value: 'last_month',
                                        child: Text('Last Month'),
                                      ),
                                      PopupMenuItem<String>(
                                        value: 'this_year',
                                        child: Text('This Year'),
                                      ),
                                      PopupMenuItem<String>(
                                        value: 'all_dates',
                                        child: Text('All Dates'),
                                      ),
                                    ],
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 8,
                                  ),
                                  decoration: BoxDecoration(
                                    color: context.appColors.card,
                                    borderRadius: BorderRadius.circular(20),
                                    border: Border.all(
                                      color: context.appColors.border,
                                    ),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: <Widget>[
                                      Icon(
                                        Icons.date_range_outlined,
                                        size: 15,
                                        color: context.appColors.textSecondary,
                                      ),
                                      const SizedBox(width: 5),
                                      Text(
                                        'Range',
                                        style: TextStyle(
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w600,
                                          color: context.appColors.textPrimary,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                              const SizedBox(width: AppSpacing.x2),
                              _GPayFilterPill(
                                label: 'All',
                                selected: _type == 'all',
                                onTap: () => setState(() {
                                  _type = 'all';
                                  _pageIndex = 0;
                                }),
                              ),
                              const SizedBox(width: AppSpacing.x2),
                              _GPayFilterPill(
                                label: 'Expenses',
                                selected: _type == 'expense',
                                onTap: () => setState(() {
                                  _type = _type == 'expense'
                                      ? 'all'
                                      : 'expense';
                                  _pageIndex = 0;
                                }),
                              ),
                              const SizedBox(width: AppSpacing.x2),
                              _GPayFilterPill(
                                label: 'Income',
                                selected: _type == 'income',
                                onTap: () => setState(() {
                                  _type = _type == 'income' ? 'all' : 'income';
                                  _pageIndex = 0;
                                }),
                              ),
                              if (data.categories.isNotEmpty) ...<Widget>[
                                const SizedBox(width: AppSpacing.x2),
                                _GPayDropdownPill<String?>(
                                  value: _categoryId,
                                  hint: 'Category',
                                  items: <DropdownMenuItem<String?>>[
                                    const DropdownMenuItem<String?>(
                                      value: null,
                                      child: Text('All categories'),
                                    ),
                                    for (final ExpenseCategory cat
                                        in data.categories)
                                      DropdownMenuItem<String?>(
                                        value: cat.id,
                                        child: Text(
                                          TextCapitalizer.label(cat.name),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                  ],
                                  onChanged: (String? value) => setState(() {
                                    _categoryId = value;
                                    _pageIndex = 0;
                                  }),
                                ),
                              ],
                              if (paymentMethods.isNotEmpty) ...<Widget>[
                                const SizedBox(width: AppSpacing.x2),
                                _GPayDropdownPill<String?>(
                                  value: _paymentMethod,
                                  hint: 'Method',
                                  items: <DropdownMenuItem<String?>>[
                                    const DropdownMenuItem<String?>(
                                      value: null,
                                      child: Text('All methods'),
                                    ),
                                    for (final String method in paymentMethods)
                                      DropdownMenuItem<String?>(
                                        value: method,
                                        child: Text(
                                          TextCapitalizer.label(method),
                                        ),
                                      ),
                                  ],
                                  onChanged: (String? value) => setState(() {
                                    _paymentMethod = value;
                                    _pageIndex = 0;
                                  }),
                                ),
                              ],
                            ],
                          ),
                        ),
                        const SizedBox(height: AppSpacing.x2),
                        // Compact Start Date & End Date calendar filter row
                        Row(
                          children: <Widget>[
                            Expanded(
                              child: OutlinedButton.icon(
                                key: const Key('journal-start-date-btn'),
                                onPressed: _pickCustomStartDate,
                                style: OutlinedButton.styleFrom(
                                  visualDensity: VisualDensity.compact,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 8,
                                  ),
                                ),
                                icon: const Icon(
                                  Icons.event_outlined,
                                  size: 16,
                                ),
                                label: Text(
                                  _customStartDate == null
                                      ? 'Start date'
                                      : formatDate(_customStartDate!),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ),
                            const SizedBox(width: AppSpacing.x2),
                            Expanded(
                              child: OutlinedButton.icon(
                                key: const Key('journal-end-date-btn'),
                                onPressed: _pickCustomEndDate,
                                style: OutlinedButton.styleFrom(
                                  visualDensity: VisualDensity.compact,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 8,
                                  ),
                                ),
                                icon: const Icon(
                                  Icons.event_available_outlined,
                                  size: 16,
                                ),
                                label: Text(
                                  _customEndDate == null
                                      ? 'End date'
                                      : formatDate(_customEndDate!),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ),
                            if (_customStartDate != null ||
                                _customEndDate != null ||
                                _month != null) ...<Widget>[
                              const SizedBox(width: AppSpacing.x1),
                              IconButton(
                                key: const Key('journal-clear-date-range-btn'),
                                tooltip: 'Show all dates',
                                visualDensity: VisualDensity.compact,
                                onPressed: () => setState(() {
                                  _customStartDate = null;
                                  _customEndDate = null;
                                  _month = null;
                                  _dateRangeError = null;
                                  _pageIndex = 0;
                                }),
                                icon: const Icon(Icons.close_rounded, size: 18),
                              ),
                            ],
                          ],
                        ),
                        if (_dateRangeError != null) ...<Widget>[
                          const SizedBox(height: AppSpacing.x1),
                          Text(
                            _dateRangeError!,
                            key: const Key('journal-date-range-error'),
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: context.appColors.danger,
                            ),
                          ),
                        ],
                        const SizedBox(height: AppSpacing.x2),
                        if (data.error != null)
                          Padding(
                            padding: const EdgeInsets.only(
                              bottom: AppSpacing.x2,
                            ),
                            child: OfflineBanner(
                              message: data.error!,
                              failure: data.failure,
                              onRetry: () => ref
                                  .read(expenseDataProvider.notifier)
                                  .refresh(),
                            ),
                          ),
                        if (data.isConnected)
                          _GPaySummaryHeader(
                            periodLabel: _activePeriodLabel(),
                            count: view.filteredCount,
                            totalFilteredCount: view.totalFilteredCount,
                            expenseTotalMinor: view.expenseTotalMinor,
                            incomeTotalMinor: view.incomeTotalMinor,
                            currency: data.currency,
                            loading: data.isInitialLoading,
                          ),
                        const SizedBox(height: AppSpacing.x2),
                        if (!data.isConnected)
                          SurfaceCard(
                            child: EmptyState(
                              icon: Icons.receipt_long_outlined,
                              title: 'Connect your Google Sheet',
                              message: 'Your transactions will load from the spreadsheet. Search, filters and sorting work on the live sheet data.',
                              actionLabel: 'Connect spreadsheet',
                              onAction: () =>
                                  context.push('/connect-spreadsheet'),
                            ),
                          )
                        else if (!data.hasLoadedOnce &&
                            !data.loading &&
                            data.transactions.isEmpty &&
                            data.error != null)
                          AppErrorScreen(
                            key: const Key('journal-error-screen'),
                            error: data.failure != null
                                ? AppErrorHandler.fromFailure(
                                    data.failure!,
                                    isSyncContext: true,
                                  )
                                : AppErrorHandler.from(
                                    data.error!,
                                    isSyncContext: true,
                                  ),
                            onRetry: () => ref
                                .read(expenseDataProvider.notifier)
                                .refresh(),
                          )
                        else if (data.isInitialLoading ||
                            (data.loading && data.transactions.isEmpty))
                          const TransactionListSkeleton()
                        else if (view.filteredCount == 0)
                          SurfaceCard(
                            child: EmptyState(
                              icon: Icons.search_off_rounded,
                              title: data.transactions.isEmpty
                                  ? 'Your journal is ready'
                                  : (view.totalFilteredCount > 0
                                        ? 'No entries in ${view.window.formattedRange()}'
                                        : 'No matching transactions'),
                              message: data.transactions.isEmpty
                                  ? 'Add your first expense or income.'
                                  : (view.totalFilteredCount > 0
                                        ? '${view.totalFilteredCount} transaction${view.totalFilteredCount == 1 ? '' : 's'} exist in other dates. Use Previous or Next below, or clear filters.'
                                        : 'Try changing the date, category or search filters.'),
                              actionLabel: data.transactions.isEmpty
                                  ? 'Add transaction'
                                  : 'Clear filters',
                              onAction: data.transactions.isEmpty
                                  ? () => context.go('/add')
                                  : () => setState(() {
                                      _searchController.clear();
                                      _query = '';
                                      _type = 'all';
                                      _categoryId = null;
                                      _paymentMethod = null;
                                      _month = null;
                                      _customStartDate = null;
                                      _customEndDate = null;
                                      _dateRangeError = null;
                                      _pageIndex = 0;
                                    }),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            if (data.isConnected &&
                !data.isInitialLoading &&
                !(data.loading && data.transactions.isEmpty) &&
                view.rows.isNotEmpty)
              SliverPadding(
                padding: EdgeInsets.fromLTRB(hPad, 0, hPad, AppSpacing.x3),
                sliver: SliverList.builder(
                  itemCount: view.rows.length,
                  itemBuilder: (BuildContext context, int index) {
                    final _JournalRow row = view.rows[index];
                    return Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(
                          maxWidth: AppSpacing.contentMaxWidth,
                        ),
                        child: row.isHeader
                            ? Padding(
                                key: ValueKey<String>(
                                  'journal-hdr-${row.headerLabel}-$index',
                                ),
                                padding: EdgeInsets.only(
                                  left: 4,
                                  right: 4,
                                  top: row.isFirstGroup ? 0 : AppSpacing.x3,
                                  bottom: AppSpacing.x2,
                                ),
                                child: Row(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                  children: <Widget>[
                                    Text(
                                      row.headerLabel!,
                                      style: Theme.of(context)
                                          .textTheme
                                          .labelSmall
                                          ?.copyWith(
                                            color:
                                                context.appColors.textSecondary,
                                            fontWeight: FontWeight.w700,
                                            letterSpacing: 0.7,
                                          ),
                                    ),
                                    Text(
                                      row.netLabel!,
                                      style: Theme.of(context)
                                          .textTheme
                                          .labelSmall
                                          ?.copyWith(
                                            color:
                                                context.appColors.textSecondary,
                                            fontWeight: FontWeight.w600,
                                          ),
                                    ),
                                  ],
                                ),
                              )
                            : RepaintBoundary(
                                key: ValueKey<String>(
                                  row.item!.id.isNotEmpty
                                      ? 'journal-tx-${row.item!.id}'
                                      : 'journal-row-$index',
                                ),
                                child: _GroupedTransactionCardRow(
                                  item: row.item!,
                                  currency: data.currency,
                                  isFirst: row.isFirstInGroup,
                                  isLast: row.isLastInGroup,
                                ),
                              ),
                      ),
                    );
                  },
                ),
              ),
            if (data.isConnected &&
                !data.isInitialLoading &&
                view.totalFilteredCount > 0)
              SliverPadding(
                padding: EdgeInsets.fromLTRB(
                  hPad,
                  AppSpacing.x2,
                  hPad,
                  AppSpacing.x8,
                ),
                sliver: SliverToBoxAdapter(
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(
                        maxWidth: AppSpacing.contentMaxWidth,
                      ),
                      child: _JournalPaginationBar(
                        window: view.window,
                        totalRecords: view.totalFilteredCount,
                        onPageSelected: (int page) {
                          setState(
                            () => _pageIndex = page.clamp(
                              0,
                              view.window.totalPages - 1,
                            ),
                          );
                          _scrollToTop();
                        },
                        onPrevious: view.window.hasPrevious
                            ? () {
                                setState(
                                  () => _pageIndex = (view.window.pageIndex - 1)
                                      .clamp(0, view.window.totalPages - 1),
                                );
                                _scrollToTop();
                              }
                            : null,
                        onNext: view.window.hasNext
                            ? () {
                                setState(
                                  () => _pageIndex = (view.window.pageIndex + 1)
                                      .clamp(0, view.window.totalPages - 1),
                                );
                                _scrollToTop();
                              }
                            : null,
                        onPageSizeChanged: (int days) {
                          setState(() {
                            _pageSizeDays = days;
                            _pageIndex = 0;
                          });
                          _scrollToTop();
                        },
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  List<_DateGroup> _groupTransactions(
    List<ExpenseTransaction> items, {
    required bool groupByDay,
  }) {
    if (items.isEmpty) return const <_DateGroup>[];
    if (!groupByDay) {
      return <_DateGroup>[_DateGroup(label: 'Sorted results', items: items)];
    }

    final DateTime now = DateTime.now();
    final DateTime today = DateTime(now.year, now.month, now.day);
    final DateTime yesterday = today.subtract(const Duration(days: 1));
    final DateFormat dayFormat = DateFormat('d MMM yyyy');
    final Map<DateTime, String> dayLabelCache = <DateTime, String>{};
    final Map<String, List<ExpenseTransaction>> map =
        <String, List<ExpenseTransaction>>{};

    for (final ExpenseTransaction item in items) {
      final DateTime day = DateTime(
        item.occurredAt.year,
        item.occurredAt.month,
        item.occurredAt.day,
      );
      final String label = dayLabelCache.putIfAbsent(day, () {
        if (day == today) return 'Today';
        if (day == yesterday) return 'Yesterday';
        return dayFormat.format(day);
      });
      map.putIfAbsent(label, () => <ExpenseTransaction>[]).add(item);
    }

    return map.entries
        .map((e) => _DateGroup(label: e.key, items: e.value))
        .toList(growable: false);
  }

  Future<void> _pickCustomStartDate() async {
    final DateTime now = DateTime.now();
    final DateTime initial = _customStartDate ?? _customEndDate ?? now;
    final DateTime? picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2000),
      lastDate: DateTime(now.year + 2),
      helpText: 'Select start date',
    );
    if (picked == null || !mounted) return;
    final DateTime cleanStart = DateTime(picked.year, picked.month, picked.day);
    if (_customEndDate != null && cleanStart.isAfter(_customEndDate!)) {
      setState(() {
        _dateRangeError = 'Start date cannot be after end date.';
      });
      return;
    }
    setState(() {
      _customStartDate = cleanStart;
      _customEndDate ??= DateTime(now.year, now.month, now.day);
      if (_customEndDate!.isBefore(cleanStart)) {
        _customEndDate = cleanStart;
      }
      _month = null;
      _dateRangeError = null;
      _pageIndex = 0;
    });
  }

  Future<void> _pickCustomEndDate() async {
    final DateTime now = DateTime.now();
    final DateTime initial = _customEndDate ?? _customStartDate ?? now;
    final DateTime? picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2000),
      lastDate: DateTime(now.year + 2),
      helpText: 'Select end date',
    );
    if (picked == null || !mounted) return;
    final DateTime cleanEnd = DateTime(picked.year, picked.month, picked.day);
    if (_customStartDate != null && cleanEnd.isBefore(_customStartDate!)) {
      setState(() {
        _dateRangeError = 'Start date cannot be after end date.';
      });
      return;
    }
    setState(() {
      _customEndDate = cleanEnd;
      _month = null;
      _dateRangeError = null;
      _pageIndex = 0;
    });
  }

  void _applyQuickDatePreset(String key) {
    final DateTime now = DateTime.now();
    final DateTime today = DateTime(now.year, now.month, now.day);
    setState(() {
      _dateRangeError = null;
      _pageIndex = 0;
      switch (key) {
        case 'today':
          _month = null;
          _customStartDate = today;
          _customEndDate = today;
        case 'yesterday':
          final DateTime yest = today.subtract(const Duration(days: 1));
          _month = null;
          _customStartDate = yest;
          _customEndDate = yest;
        case 'this_week':
          final DateTime mon = today.subtract(
            Duration(days: today.weekday - DateTime.monday),
          );
          _month = null;
          _customStartDate = mon;
          _customEndDate = today;
        case 'this_month':
          _customStartDate = null;
          _customEndDate = null;
          _month = DateTime(today.year, today.month);
        case 'last_month':
          _customStartDate = null;
          _customEndDate = null;
          _month = DateTime(today.year, today.month - 1);
        case 'this_year':
          _month = null;
          _customStartDate = DateTime(today.year, 1, 1);
          _customEndDate = DateTime(today.year, 12, 31);
        case 'all_dates':
          _month = null;
          _customStartDate = null;
          _customEndDate = null;
      }
    });
  }

  Future<void> _chooseMonth() async {
    final DateTime now = DateTime.now();
    final DateTime? selected = await showDatePicker(
      context: context,
      initialDate: _month ?? now,
      firstDate: DateTime(2000),
      lastDate: DateTime(now.year + 2),
      helpText: 'Choose a month (long-press pill for all dates)',
    );
    if (selected != null && mounted) {
      setState(() {
        _month = DateTime(selected.year, selected.month);
        _customStartDate = null;
        _customEndDate = null;
        _dateRangeError = null;
        _pageIndex = 0;
      });
    }
  }
}

class _DateGroup {
  const _DateGroup({required this.label, required this.items});

  final String label;
  final List<ExpenseTransaction> items;

  String netLabelForCurrency(String currency) {
    int net = 0;
    for (final ExpenseTransaction item in items) {
      net += item.type == TransactionType.income
          ? item.amountMinor
          : -item.amountMinor;
    }
    final String sign = net >= 0 ? '+' : '−';
    return '$sign${formatMoney(net.abs(), currency: currency)}';
  }
}

class _GPaySummaryHeader extends StatelessWidget {
  const _GPaySummaryHeader({
    required this.periodLabel,
    required this.count,
    required this.totalFilteredCount,
    required this.expenseTotalMinor,
    required this.incomeTotalMinor,
    required this.currency,
    required this.loading,
  });

  final String periodLabel;
  final int count;
  final int totalFilteredCount;
  final int expenseTotalMinor;
  final int incomeTotalMinor;
  final String currency;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final AppThemeExtension colors = context.appColors;
    if (loading) {
      return Container(
        padding: const EdgeInsets.all(AppSpacing.x4),
        decoration: BoxDecoration(
          color: colors.card,
          borderRadius: BorderRadius.circular(AppRadius.card),
          border: Border.all(color: colors.border),
        ),
        child: const Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: <Widget>[
            SkeletonBox(width: 130, height: 18, borderRadius: 6),
            SkeletonBox(width: 90, height: 18, borderRadius: 6),
          ],
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.x4,
        vertical: AppSpacing.x3,
      ),
      decoration: BoxDecoration(
        color: colors.card,
        borderRadius: BorderRadius.circular(AppRadius.card),
        border: Border.all(color: colors.border),
      ),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  periodLabel,
                  style: Theme.of(context).textTheme.titleMedium
                      ?.copyWith(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 2),
                Text(
                  '$count transaction${count == 1 ? '' : 's'}',
                  style: Theme.of(context).textTheme.bodySmall
                      ?.copyWith(color: colors.textSecondary),
                ),
                if (totalFilteredCount > count)
                  Text(
                    '$totalFilteredCount total in filter',
                    style: Theme.of(context).textTheme.labelSmall
                        ?.copyWith(color: colors.labels),
                  ),
              ],
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: <Widget>[
              Text(
                '−${formatMoney(expenseTotalMinor, currency: currency)}',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  color: colors.textPrimary,
                  fontWeight: FontWeight.w700,
                  fontFeatures: const <FontFeature>[
                    FontFeature.tabularFigures(),
                  ],
                ),
              ),
              if (incomeTotalMinor > 0) ...<Widget>[
                const SizedBox(height: 2),
                Text(
                  '+${formatMoney(incomeTotalMinor, currency: currency)} in',
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: colors.income,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

class _GPayFilterPill extends StatelessWidget {
  const _GPayFilterPill({
    required this.label,
    required this.selected,
    required this.onTap,
    this.icon,
    this.hasDropdown = false,
    this.onLongPress,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final IconData? icon;
  final bool hasDropdown;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final AppThemeExtension colors = context.appColors;
    final Color bg = selected ? colors.orangePillSurface : colors.card;
    final Color fg = selected ? colors.orangePillText : colors.textPrimary;
    final Color borderColor = selected
        ? colors.gradientEnd.withValues(alpha: 0.4)
        : colors.border;

    return Material(
      color: bg,
      borderRadius: BorderRadius.circular(AppRadius.pill),
      child: InkWell(
        borderRadius: BorderRadius.circular(AppRadius.pill),
        onTap: onTap,
        onLongPress: onLongPress,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppRadius.pill),
            border: Border.all(color: borderColor),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              if (icon != null) ...<Widget>[
                Icon(icon, size: 16, color: fg),
                const SizedBox(width: 6),
              ],
              Text(
                label,
                style: TextStyle(
                  color: fg,
                  fontSize: 13,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                ),
              ),
              if (hasDropdown) ...<Widget>[
                const SizedBox(width: 4),
                Icon(Icons.keyboard_arrow_down_rounded, size: 16, color: fg),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _GPayDropdownPill<T> extends StatelessWidget {
  const _GPayDropdownPill({
    required this.value,
    required this.hint,
    required this.items,
    required this.onChanged,
  });

  final T value;
  final String hint;
  final List<DropdownMenuItem<T>> items;
  final ValueChanged<T?> onChanged;

  @override
  Widget build(BuildContext context) {
    final AppThemeExtension colors = context.appColors;
    final bool selected = value != null;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
      decoration: BoxDecoration(
        color: selected ? colors.orangePillSurface : colors.card,
        borderRadius: BorderRadius.circular(AppRadius.pill),
        border: Border.all(
          color: selected
              ? colors.gradientEnd.withValues(alpha: 0.4)
              : colors.border,
        ),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<T>(
          value: value,
          hint: Text(
            hint,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w500,
              color: colors.textPrimary,
            ),
          ),
          isDense: true,
          style: TextStyle(
            fontSize: 13,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
            color: selected ? colors.orangePillText : colors.textPrimary,
          ),
          icon: Icon(
            Icons.keyboard_arrow_down_rounded,
            size: 16,
            color: selected ? colors.orangePillText : colors.textPrimary,
          ),
          items: items,
          onChanged: onChanged,
        ),
      ),
    );
  }
}

class _GPayTransactionTile extends StatelessWidget {
  const _GPayTransactionTile({required this.item, required this.currency});

  final ExpenseTransaction item;
  final String currency;

  @override
  Widget build(BuildContext context) {
    final bool income = item.type == TransactionType.income;
    final String initial = _merchantInitial(item.title, item.categoryName);
    final (Color avatarBg, Color avatarFg) = _avatarPalette(item);
    final String timeStr = formatTime24h(item.occurredAt);
    final String catLabel = TextCapitalizer.label(item.categoryName);
    final String methodLabel = TextCapitalizer.label(item.paymentMethod);
    final String paidBy = item.paidBy.trim().isEmpty
        ? 'Me'
        : item.paidBy.trim();
    final String paidFor = item.paidFor.trim().isEmpty
        ? 'Me'
        : item.paidFor.trim();
    final bool hasCustomPeople =
        !income &&
        (paidBy.toLowerCase() != 'me' || paidFor.toLowerCase() != 'me');
    final String fromTag = income && item.incomeFrom.trim().isNotEmpty
        ? ' · ${item.incomeById.trim().isNotEmpty ? 'Income by' : 'Source'}: ${item.incomeFrom.trim()}'
        : '';
    final String peopleTag = hasCustomPeople ? ' · $paidBy → $paidFor' : '';
    final String subtitle = methodLabel.trim().isNotEmpty
        ? '$timeStr · $catLabel · $methodLabel$fromTag$peopleTag'
        : '$timeStr · $catLabel$fromTag$peopleTag';

    return InkWell(
      onTap: () => context.push('/transaction/${item.id}'),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.x4,
          vertical: 14,
        ),
        child: Row(
          children: <Widget>[
            // GPay-style circular monogram avatar with subtle direction badge
            Stack(
              clipBehavior: Clip.none,
              children: <Widget>[
                CircleAvatar(
                  radius: 22,
                  backgroundColor: avatarBg,
                  child: Text(
                    initial,
                    style: TextStyle(
                      color: avatarFg,
                      fontWeight: FontWeight.w700,
                      fontSize: 16,
                    ),
                  ),
                ),
                Positioned(
                  right: -2,
                  bottom: -2,
                  child: Container(
                    width: 17,
                    height: 17,
                    decoration: BoxDecoration(
                      color: income
                          ? context.appColors.income
                          : context.appColors.brandStart,
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: context.appColors.card,
                        width: 1.5,
                      ),
                    ),
                    child: Icon(
                      income
                          ? Icons.south_west_rounded
                          : Icons.north_east_rounded,
                      size: 10,
                      color: Colors.white,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    item.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                      fontSize: 15,
                      color: context.appColors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: context.appColors.textSecondary,
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: AppSpacing.x2),
            ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: context.responsiveValue(compact: 112, medium: 150),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: <Widget>[
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerRight,
                    child: Text(
                      '${income ? '+' : '−'}${formatMoney(item.amountMinor, currency: currency)}',
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        color: income
                            ? context.appColors.income
                            : context.appColors.textPrimary,
                        fontWeight: FontWeight.w700,
                        fontSize: 15,
                        fontFeatures: const <FontFeature>[
                          FontFeature.tabularFigures(),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 3),
                  Consumer(
                    builder: (BuildContext context, WidgetRef ref, _) {
                      final bool pendingSync = ref.watch(
                        expenseDataProvider.select(
                          (ExpenseDataState s) => s.pendingSyncTransactionIds
                              .contains(item.id.trim()),
                        ),
                      );
                      if (pendingSync) {
                        return Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: context.appColors.amberPillSurface,
                            borderRadius: BorderRadius.circular(AppRadius.pill),
                          ),
                          child: Text(
                            'Pending sync',
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                              color: context.appColors.amberPillText,
                            ),
                          ),
                        );
                      }
                      return Text(
                        income ? 'Received' : 'Paid',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w500,
                          color: income
                              ? context.appColors.income
                              : context.appColors.textSecondary,
                        ),
                      );
                    },
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  static String _merchantInitial(String title, String categoryName) {
    final String source = title.trim().isNotEmpty
        ? title.trim()
        : categoryName.trim();
    if (source.isEmpty) return '₹';
    return source.characters.first.toUpperCase();
  }

  static (Color, Color) _avatarPalette(ExpenseTransaction item) {
    if (item.type == TransactionType.income) {
      return (AppColors.incomeSurface, AppColors.income);
    }
    const List<(Color, Color)> palettes = <(Color, Color)>[
      (AppColors.orangePillSurface, AppColors.orangePillText),
      (AppColors.timeChipSurface, AppColors.timeChipText),
      (AppColors.amberPillSurface, AppColors.amberPillText),
      (Color(0xFFF3E8FF), Color(0xFF7E22CE)),
      (Color(0xFFE0F2FE), Color(0xFF0369A1)),
    ];
    final int idx = item.categoryName.hashCode.abs() % palettes.length;
    return palettes[idx];
  }
}

class _JournalPaginationBar extends StatelessWidget {
  const _JournalPaginationBar({
    required this.window,
    required this.totalRecords,
    required this.onPageSelected,
    required this.onPrevious,
    required this.onNext,
    required this.onPageSizeChanged,
  });

  final JournalDateWindow window;
  final int totalRecords;
  final ValueChanged<int> onPageSelected;
  final VoidCallback? onPrevious;
  final VoidCallback? onNext;
  final ValueChanged<int> onPageSizeChanged;

  @override
  Widget build(BuildContext context) {
    final AppThemeExtension colors = context.appColors;
    final List<int> tokens = ListPaginator.visiblePageTokens(
      currentPage: window.pageIndex,
      totalPages: window.totalPages,
    );
    return Container(
      key: const Key('journal-pagination-bar'),
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.x3,
        vertical: AppSpacing.x2,
      ),
      decoration: BoxDecoration(
        color: colors.card,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: colors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(
                Icons.date_range_rounded,
                size: 16,
                color: colors.brandStart,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  window.formattedRange(),
                  key: const Key('journal-page-range-label'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.labelLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: colors.textPrimary,
                  ),
                ),
              ),
              PopupMenuButton<int>(
                key: const Key('journal-page-size-btn'),
                tooltip: 'Days per page',
                initialValue: window.pageSizeDays,
                onSelected: onPageSizeChanged,
                itemBuilder: (BuildContext context) => <PopupMenuEntry<int>>[
                  for (final int days in JournalPaginator.allowedPageSizes)
                    PopupMenuItem<int>(
                      value: days,
                      child: Text('$days days per page'),
                    ),
                ],
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: colors.orangePillSurface,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    '${window.pageSizeDays}d · Page ${window.pageIndex + 1} of ${window.totalPages} · $totalRecords ${totalRecords == 1 ? 'record' : 'records'}',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: colors.orangePillText,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            children: <Widget>[
              OutlinedButton.icon(
                key: const Key('journal-prev-page-btn'),
                onPressed: onPrevious,
                style: OutlinedButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.x2,
                    vertical: AppSpacing.x1,
                  ),
                ),
                icon: const Icon(Icons.chevron_left_rounded, size: 18),
                label: const Text('Previous'),
              ),
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: <Widget>[
                      for (final int token in tokens)
                        if (token == -1)
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 4),
                            child: Text(
                              '…',
                              style: TextStyle(
                                color: colors.textSecondary,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          )
                        else
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 2),
                            child: InkWell(
                              onTap: token == window.pageIndex
                                  ? null
                                  : () => onPageSelected(token),
                              borderRadius: BorderRadius.circular(8),
                              child: Container(
                                constraints: const BoxConstraints(
                                  minWidth: 30,
                                  minHeight: 30,
                                ),
                                alignment: Alignment.center,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                ),
                                decoration: BoxDecoration(
                                  color: token == window.pageIndex
                                      ? colors.brandStart
                                      : Colors.transparent,
                                  borderRadius: BorderRadius.circular(8),
                                  border: token == window.pageIndex
                                      ? null
                                      : Border.all(color: colors.border),
                                ),
                                child: Text(
                                  '${token + 1}',
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w700,
                                    color: token == window.pageIndex
                                        ? Colors.white
                                        : colors.textPrimary,
                                  ),
                                ),
                              ),
                            ),
                          ),
                    ],
                  ),
                ),
              ),
              OutlinedButton(
                key: const Key('journal-next-page-btn'),
                onPressed: onNext,
                style: OutlinedButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.x2,
                    vertical: AppSpacing.x1,
                  ),
                ),
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Text('Next'),
                    SizedBox(width: 2),
                    Icon(Icons.chevron_right_rounded, size: 18),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _JournalViewData {
  const _JournalViewData({
    required this.paymentMethods,
    required this.filteredCount,
    required this.totalFilteredCount,
    required this.window,
    required this.expenseTotalMinor,
    required this.incomeTotalMinor,
    required this.rows,
  });

  final List<String> paymentMethods;
  final int filteredCount;
  final int totalFilteredCount;
  final JournalDateWindow window;
  final int expenseTotalMinor;
  final int incomeTotalMinor;
  final List<_JournalRow> rows;
}

class _JournalRow {
  const _JournalRow.header({
    required this.headerLabel,
    required this.netLabel,
    required this.isFirstGroup,
  }) : isHeader = true,
       item = null,
       isFirstInGroup = false,
       isLastInGroup = false;

  const _JournalRow.tx({
    required this.item,
    required this.isFirstInGroup,
    required this.isLastInGroup,
  }) : isHeader = false,
       headerLabel = null,
       netLabel = null,
       isFirstGroup = false;

  final bool isHeader;
  final String? headerLabel;
  final String? netLabel;
  final bool isFirstGroup;
  final ExpenseTransaction? item;
  final bool isFirstInGroup;
  final bool isLastInGroup;
}

class _GroupedTransactionCardRow extends StatelessWidget {
  const _GroupedTransactionCardRow({
    required this.item,
    required this.currency,
    required this.isFirst,
    required this.isLast,
  });

  final ExpenseTransaction item;
  final String currency;
  final bool isFirst;
  final bool isLast;

  @override
  Widget build(BuildContext context) {
    final AppThemeColors colors = context.appColors;
    final BorderRadius radius = BorderRadius.vertical(
      top: isFirst ? const Radius.circular(20) : Radius.zero,
      bottom: isLast ? const Radius.circular(20) : Radius.zero,
    );
    final BorderSide side = BorderSide(color: colors.border);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.card,
        borderRadius: radius,
        border: Border(
          left: side,
          right: side,
          top: isFirst ? side : BorderSide.none,
          bottom: isLast ? side : BorderSide.none,
        ),
        boxShadow: isLast ? AppShadows.card : null,
      ),
      child: ClipRRect(
        borderRadius: radius,
        child: Material(
          color: Colors.transparent,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              if (!isFirst)
                Divider(
                  height: 1,
                  indent: 72,
                  endIndent: AppSpacing.x4,
                  color: colors.divider,
                ),
              _GPayTransactionTile(item: item, currency: currency),
            ],
          ),
        ),
      ),
    );
  }
}
