import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/errors/app_error_handler.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_design_tokens.dart';
import '../../../core/utils/finance_calculator.dart';
import '../../../core/utils/money_formatter.dart';
import '../../../core/utils/window_size_class.dart';
import '../../../core/widgets/app_error_widgets.dart';
import '../../../core/widgets/budget_goal_card.dart';
import '../../../core/widgets/design_system_widgets.dart';
import '../../../core/widgets/offline_banner.dart';
import '../../../core/widgets/responsive_builder.dart';
import '../../../core/widgets/skeleton_loader.dart';
import '../../../features/data/expense_data_provider.dart';
import '../../../models/expense_category.dart';
import '../../../models/expense_transaction.dart';
import 'widgets/analytics_charts.dart';
import 'widgets/paid_by_for_summary_card.dart';

class AnalyticsScreen extends ConsumerStatefulWidget {
  const AnalyticsScreen({super.key});

  @override
  ConsumerState<AnalyticsScreen> createState() => _AnalyticsScreenState();
}

class _AnalyticsScreenState extends ConsumerState<AnalyticsScreen> {
  AnalyticsPeriodMode _mode = AnalyticsPeriodMode.month;
  late int _selectedYear;
  late int _selectedMonth;

  List<ExpenseTransaction>? _cachedTx;
  List<ExpenseCategory>? _cachedCategories;
  int? _cachedSalaryMinor;
  String? _cachedSetupMonth;
  Map<String, int>? _cachedBudgets;
  AnalyticsPeriodMode? _cachedMode;
  int? _cachedYear;
  int? _cachedMonth;
  _AnalyticsComputed? _cachedComputed;

  @override
  void initState() {
    super.initState();
    final DateTime now = DateTime.now();
    _selectedYear = now.year;
    _selectedMonth = now.month;
  }

  static const List<String> _fullMonths = <String>[
    'January',
    'February',
    'March',
    'April',
    'May',
    'June',
    'July',
    'August',
    'September',
    'October',
    'November',
    'December',
  ];

  void _handleBack(BuildContext context) {
    final NavigatorState navigator = Navigator.of(context);
    if (navigator.canPop()) {
      navigator.pop();
      return;
    }
    final GoRouter? router = GoRouter.maybeOf(context);
    if (router != null) {
      router.go('/home');
    }
  }

  _AnalyticsComputed _computeSnapshot(ExpenseDataState data, DateTime now) {
    final List<int> years = FinanceCalculator.availableYears(
      data.transactions,
      now: now,
    );
    final int activeYear = years.contains(_selectedYear)
        ? _selectedYear
        : years.first;
    final int activeMonth = _selectedMonth.clamp(1, 12);

    final bool hit =
        _cachedComputed != null &&
        identical(_cachedTx, data.transactions) &&
        identical(_cachedCategories, data.categories) &&
        _cachedSalaryMinor == data.salaryMinor &&
        _cachedSetupMonth == data.setupMonth &&
        identical(_cachedBudgets, data.budgets) &&
        _cachedMode == _mode &&
        _cachedYear == activeYear &&
        _cachedMonth == activeMonth;
    if (hit) return _cachedComputed!;

    final List<MonthlySpendPoint> yearlyPoints = FinanceCalculator.yearlySeries(
      transactions: data.transactions,
      year: activeYear,
      salarySettingMinor: data.salaryMinor,
      setupMonth: data.setupMonth,
    );

    final int heroSpentMinor = FinanceCalculator.periodExpensesMinor(
      yearlyPoints: yearlyPoints,
      mode: _mode,
      selectedMonth: activeMonth,
    );

    final PeriodComparisonDelta delta = FinanceCalculator.periodComparison(
      transactions: data.transactions,
      mode: _mode,
      year: activeYear,
      month: activeMonth,
    );

    final List<ExpenseTransaction> periodTx =
        FinanceCalculator.periodTransactions(
          transactions: data.transactions,
          mode: _mode,
          year: activeYear,
          month: activeMonth,
        );

    final List<CategorySpendSummary> breakdown =
        FinanceCalculator.categoryBreakdown(
          transactions: periodTx,
          categories: data.categories,
        );
    final CategorySpendSummary? highestCategory =
        FinanceCalculator.highestExpenseCategory(breakdown);
    final CategorySpendSummary? frequentCategory =
        FinanceCalculator.mostFrequentCategory(breakdown);

    final DailyAverageStats dailyStats = FinanceCalculator.dailyAverage(
      transactions: data.transactions,
      mode: _mode,
      year: activeYear,
      month: activeMonth,
      now: now,
    );

    final List<CategoryMonthlyComparisonItem> comparisonItems =
        FinanceCalculator.monthlyCategoryComparison(
          transactions: data.transactions,
          categories: data.categories,
          mode: _mode,
          year: activeYear,
          month: activeMonth,
        );

    final int budgetMonthSpentMinor =
        yearlyPoints[activeMonth - 1].expensesMinor;
    final String monthKey =
        '${activeYear.toString().padLeft(4, '0')}-${activeMonth.toString().padLeft(2, '0')}';
    final Map<String, int> categoryBudgets = <String, int>{
      for (final ExpenseCategory cat in data.categories)
        cat.id: data.budgets['$monthKey|${cat.id}'] ?? cat.monthlyBudgetMinor,
    };

    final _AnalyticsComputed computed = _AnalyticsComputed(
      years: years,
      activeYear: activeYear,
      activeMonth: activeMonth,
      yearlyPoints: yearlyPoints,
      heroSpentMinor: heroSpentMinor,
      delta: delta,
      breakdown: breakdown,
      highestCategory: highestCategory,
      frequentCategory: frequentCategory,
      dailyStats: dailyStats,
      comparisonItems: comparisonItems,
      budgetMonthSpentMinor: budgetMonthSpentMinor,
      categoryBudgets: categoryBudgets,
    );
    _cachedTx = data.transactions;
    _cachedCategories = data.categories;
    _cachedSalaryMinor = data.salaryMinor;
    _cachedSetupMonth = data.setupMonth;
    _cachedBudgets = data.budgets;
    _cachedMode = _mode;
    _cachedYear = activeYear;
    _cachedMonth = activeMonth;
    _cachedComputed = computed;
    return computed;
  }

  @override
  Widget build(BuildContext context) {
    final ExpenseDataState data = ref.watch(expenseDataProvider);
    final DateTime now = DateTime.now();
    final _AnalyticsComputed computed = _computeSnapshot(data, now);
    final List<int> years = computed.years;
    final int activeYear = computed.activeYear;
    final int activeMonth = computed.activeMonth;
    final List<MonthlySpendPoint> yearlyPoints = computed.yearlyPoints;
    final int heroSpentMinor = computed.heroSpentMinor;
    final PeriodComparisonDelta delta = computed.delta;
    final List<CategorySpendSummary> breakdown = computed.breakdown;
    final CategorySpendSummary? highestCategory = computed.highestCategory;
    final CategorySpendSummary? frequentCategory = computed.frequentCategory;
    final DailyAverageStats dailyStats = computed.dailyStats;
    final List<CategoryMonthlyComparisonItem> comparisonItems =
        computed.comparisonItems;
    final int budgetMonthSpentMinor = computed.budgetMonthSpentMinor;
    final Map<String, int> categoryBudgets = computed.categoryBudgets;

    final String heroPeriodName = _mode == AnalyticsPeriodMode.year
        ? '$activeYear'
        : _fullMonths[activeMonth - 1];
    final String currentShortLabel = _mode == AnalyticsPeriodMode.year
        ? '$activeYear'
        : FinanceCalculator.monthAxisLabel(activeMonth);
    final String previousShortLabel = delta.previousLabel;

    final double safeTop = MediaQuery.paddingOf(context).top;

    return Scaffold(
      backgroundColor: context.appColors.pageBackground,
      body: ResponsiveBuilder(
        builder: (BuildContext context, BoxConstraints constraints, WindowSizeClass sizeClass) {
          final double width = constraints.maxWidth.isFinite
              ? constraints.maxWidth
              : MediaQuery.sizeOf(context).width;
          final bool compact320 = width <= 340;
          final double hPad = compact320 ? 14 : sizeClass.pagePadding;

          return RefreshIndicator(
            color: context.appColors.brandStart,
            backgroundColor: context.appColors.card,
            onRefresh: () async {
              if (data.isConnected) {
                await ref.read(expenseDataProvider.notifier).refresh();
              }
            },
            child: CustomScrollView(
              key: const PageStorageKey<String>('analytics-scroll'),
              physics: const AlwaysScrollableScrollPhysics(),
              slivers: <Widget>[
                SliverToBoxAdapter(
                  child: Container(
                    decoration: BoxDecoration(
                      gradient: context.appColors.brandGradient,
                      borderRadius: const BorderRadius.vertical(
                        bottom: Radius.circular(28),
                      ),
                    ),
                    padding: EdgeInsets.fromLTRB(
                      hPad,
                      safeTop + AppSpacing.x3,
                      hPad,
                      AppSpacing.x4,
                    ),
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(
                          maxWidth: AppSpacing.contentMaxWidth,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: <Widget>[
                            _AnalyticsHeaderBar(
                              mode: _mode,
                              selectedYear: activeYear,
                              availableYears: years,
                              compact: compact320,
                              onBack: () => _handleBack(context),
                              onModeChanged: (AnalyticsPeriodMode mode) {
                                setState(() => _mode = mode);
                              },
                              onYearChanged: (int year) {
                                setState(() => _selectedYear = year);
                              },
                            ),
                            const SizedBox(height: AppSpacing.x4),
                            Text(
                              'Spent in $heroPeriodName',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: AppColors.onGradientSecondary,
                                fontSize: compact320 ? 13 : 14,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                            const SizedBox(height: 4),
                            AnimatedSwitcher(
                              duration: MediaQuery.disableAnimationsOf(context)
                                  ? Duration.zero
                                  : kChartAnimDuration,
                              child: Semantics(
                                label:
                                    'Spent in $heroPeriodName ${formatMoney(heroSpentMinor, currency: data.currency)}',
                                excludeSemantics: true,
                                child: Text(
                                  formatMoney(
                                    heroSpentMinor,
                                    currency: data.currency,
                                  ),
                                  key: ValueKey<String>(
                                    '$heroPeriodName-$heroSpentMinor-${data.currency}',
                                  ),
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontSize: compact320 ? 28 : 34,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: -0.6,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(height: AppSpacing.x4),
                            GradientMonthlyBarChart(
                              points: yearlyPoints,
                              selectedMonth: activeMonth,
                              currency: data.currency,
                              shortMonthLabels: compact320,
                              onSelectMonth: (int month) {
                                setState(() {
                                  _selectedMonth = month;
                                  if (_mode == AnalyticsPeriodMode.year) {
                                    _mode = AnalyticsPeriodMode.month;
                                  }
                                });
                              },
                            ),
                            if (delta.hasPreviousData) ...<Widget>[
                              const SizedBox(height: AppSpacing.x3),
                              Center(child: SpendingDeltaPill(delta: delta)),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(
                    hPad,
                    AppSpacing.x4,
                    hPad,
                    AppSpacing.x8 + 24,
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
                            if (data.error != null &&
                                (data.hasLoadedOnce ||
                                    data.transactions.isNotEmpty)) ...<Widget>[
                              OfflineBanner(
                                message: data.error!,
                                failure: data.failure,
                                onRetry: () => ref
                                    .read(expenseDataProvider.notifier)
                                    .refresh(),
                              ),
                              const SizedBox(height: AppSpacing.x3),
                            ],
                            if (!data.isConnected)
                              SurfaceCard(
                                child: EmptyState(
                                  icon: Icons.insights_rounded,
                                  title: 'Connect your spreadsheet to see analytics',
                                  message: 'Income, expenses, savings, category insights and trend charts are calculated from your Google Sheet.',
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
                                key: const Key('analytics-error-screen'),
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
                              const AnalyticsSkeleton()
                            else ...<Widget>[
                              BudgetGoalCard(
                                spentMinor: budgetMonthSpentMinor,
                                monthlyBudgetMinor: data.monthlyBudgetMinor,
                                currency: data.currency,
                                isConnected: data.isConnected,
                              ),
                              const SizedBox(height: AppSpacing.x4),
                              Text(
                                'Categories spend',
                                style: Theme.of(context).textTheme.titleSmall
                                    ?.copyWith(fontWeight: FontWeight.w700),
                              ),
                              const SizedBox(height: AppSpacing.x2),
                              IntrinsicHeight(
                                child: Row(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: <Widget>[
                                    Expanded(
                                      child: CategoryHighlightCard(
                                        key: const Key(
                                          'analytics-highest-expense-card',
                                        ),
                                        title: 'Highest expense',
                                        summary: highestCategory,
                                        currency: data.currency,
                                        emptyText: 'No expenses yet',
                                      ),
                                    ),
                                    const SizedBox(width: AppSpacing.x2),
                                    Expanded(
                                      child: CategoryHighlightCard(
                                        key: const Key(
                                          'analytics-frequent-spend-card',
                                        ),
                                        title: 'Frequent spend',
                                        summary: frequentCategory,
                                        currency: data.currency,
                                        emptyText: 'No transactions',
                                        emphasizeCount: true,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: AppSpacing.x3),
                              _buildChartCards(
                                context: context,
                                sizeClass: sizeClass,
                                compact320: compact320,
                                transactions: data.transactions,
                                yearlyPoints: yearlyPoints,
                                breakdown: breakdown,
                                heroSpentMinor: heroSpentMinor,
                                heroPeriodName: heroPeriodName,
                                currency: data.currency,
                                categoryBudgets: categoryBudgets,
                                dailyStats: dailyStats,
                                currentShortLabel: currentShortLabel,
                                previousShortLabel: previousShortLabel,
                                comparisonItems: comparisonItems,
                              ),
                              const SizedBox(height: AppSpacing.x3),
                              SurfaceCard(
                                key: const Key('analytics-export-pdf-card'),
                                onTap: () => context.push(
                                  '/reports?year=$activeYear&month=$activeMonth',
                                ),
                                child: Row(
                                  children: <Widget>[
                                    Container(
                                      width: 44,
                                      height: 44,
                                      decoration: BoxDecoration(
                                        color:
                                            context.appColors.orangePillSurface,
                                        borderRadius: BorderRadius.circular(
                                          AppRadius.tile,
                                        ),
                                      ),
                                      alignment: Alignment.center,
                                      child: Icon(
                                        Icons.picture_as_pdf_outlined,
                                        color: context.appColors.brandStart,
                                      ),
                                    ),
                                    const SizedBox(width: AppSpacing.x3),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: <Widget>[
                                          Text(
                                            'Export Financial Summary PDF',
                                            style: Theme.of(context)
                                                .textTheme
                                                .titleMedium
                                                ?.copyWith(
                                                  fontWeight: FontWeight.w700,
                                                ),
                                          ),
                                          const SizedBox(height: 2),
                                          Text(
                                            'Preview, download or share 1-page ${_fullMonths[activeMonth - 1]} $activeYear summary PDF',
                                            style: Theme.of(context)
                                                .textTheme
                                                .bodySmall
                                                ?.copyWith(
                                                  color: context
                                                      .appColors
                                                      .textSecondary,
                                                ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    Icon(
                                      Icons.chevron_right_rounded,
                                      color: context.appColors.labels,
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildChartCards({
    required BuildContext context,
    required WindowSizeClass sizeClass,
    required bool compact320,
    required List<ExpenseTransaction> transactions,
    required List<MonthlySpendPoint> yearlyPoints,
    required List<CategorySpendSummary> breakdown,
    required int heroSpentMinor,
    required String heroPeriodName,
    required String currency,
    required Map<String, int> categoryBudgets,
    required DailyAverageStats dailyStats,
    required String currentShortLabel,
    required String previousShortLabel,
    required List<CategoryMonthlyComparisonItem> comparisonItems,
  }) {
    final Widget incomeVsExpenses = IncomeVsExpensesCard(
      points: yearlyPoints,
      currency: currency,
      shortMonthLabels: compact320,
    );
    final Widget savingsTrend = SavingsTrendCard(
      points: yearlyPoints,
      currency: currency,
      shortMonthLabels: compact320,
    );
    final Widget categorySpending = CategorySpendingCard(
      breakdown: breakdown,
      totalExpensesMinor: heroSpentMinor,
      periodLabel: heroPeriodName,
      currency: currency,
      categoryBudgets: categoryBudgets,
      onManageCategories: () => context.push('/categories'),
    );
    final Widget dailyAverage = DailyAverageCard(
      stats: dailyStats,
      currentLabel: currentShortLabel,
      previousLabel: previousShortLabel,
      currency: currency,
    );
    final Widget monthlyComparison = MonthlyComparisonCard(
      items: comparisonItems,
      currentLabel: currentShortLabel,
      previousLabel: previousShortLabel,
      currency: currency,
    );
    final Widget paidByForSummary = PaidByForSummaryCard(
      transactions: transactions,
      currency: currency,
    );

    if (sizeClass.isExpanded) {
      return Row(
        key: const Key('analytics-expanded-masonry'),
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                incomeVsExpenses,
                const SizedBox(height: AppSpacing.x3),
                categorySpending,
                const SizedBox(height: AppSpacing.x3),
                monthlyComparison,
              ],
            ),
          ),
          const SizedBox(width: AppSpacing.x3),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                savingsTrend,
                const SizedBox(height: AppSpacing.x3),
                dailyAverage,
                const SizedBox(height: AppSpacing.x3),
                paidByForSummary,
              ],
            ),
          ),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        incomeVsExpenses,
        const SizedBox(height: AppSpacing.x3),
        savingsTrend,
        const SizedBox(height: AppSpacing.x3),
        categorySpending,
        const SizedBox(height: AppSpacing.x3),
        dailyAverage,
        const SizedBox(height: AppSpacing.x3),
        monthlyComparison,
        const SizedBox(height: AppSpacing.x3),
        paidByForSummary,
      ],
    );
  }
}

class _AnalyticsHeaderBar extends StatelessWidget {
  const _AnalyticsHeaderBar({
    required this.mode,
    required this.selectedYear,
    required this.availableYears,
    required this.compact,
    required this.onBack,
    required this.onModeChanged,
    required this.onYearChanged,
  });

  final AnalyticsPeriodMode mode;
  final int selectedYear;
  final List<int> availableYears;
  final bool compact;
  final VoidCallback onBack;
  final ValueChanged<AnalyticsPeriodMode> onModeChanged;
  final ValueChanged<int> onYearChanged;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: <Widget>[
        Semantics(
          button: true,
          label: 'Back',
          child: Material(
            color: Colors.white.withValues(alpha: 0.16),
            shape: const CircleBorder(),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              key: const Key('analytics-back-btn'),
              onTap: onBack,
              child: const SizedBox(
                width: 48,
                height: 48,
                child: Icon(
                  Icons.arrow_back_rounded,
                  color: Colors.white,
                  size: 20,
                ),
              ),
            ),
          ),
        ),
        SizedBox(width: compact ? 8 : 12),
        Expanded(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              'Analytics',
              maxLines: 1,
              style: TextStyle(
                color: Colors.white,
                fontSize: compact ? 18 : 21,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ),
        _GradientDropdownPill<AnalyticsPeriodMode>(
          key: const Key('analytics-range-dropdown'),
          value: mode,
          compact: compact,
          labelFor: (AnalyticsPeriodMode m) =>
              m == AnalyticsPeriodMode.month ? 'Month' : 'Year',
          items: AnalyticsPeriodMode.values,
          onChanged: onModeChanged,
        ),
        SizedBox(width: compact ? 6 : 8),
        _GradientDropdownPill<int>(
          key: const Key('analytics-year-selector'),
          value: selectedYear,
          compact: compact,
          labelFor: (int y) => '$y',
          items: availableYears,
          onChanged: onYearChanged,
        ),
      ],
    );
  }
}

class _GradientDropdownPill<T> extends StatelessWidget {
  const _GradientDropdownPill({
    required this.value,
    required this.items,
    required this.labelFor,
    required this.onChanged,
    required this.compact,
    super.key,
  });

  final T value;
  final List<T> items;
  final String Function(T) labelFor;
  final ValueChanged<T> onChanged;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: const BoxConstraints(minHeight: 48),
      alignment: Alignment.center,
      padding: EdgeInsets.symmetric(horizontal: compact ? 9 : 12),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.18),
        borderRadius: BorderRadius.circular(AppRadius.pill),
        border: Border.all(color: Colors.white.withValues(alpha: 0.25)),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<T>(
          value: value,
          isDense: true,
          dropdownColor: const Color(0xFF8F1A07),
          icon: const Icon(
            Icons.keyboard_arrow_down_rounded,
            color: Colors.white,
            size: 16,
          ),
          style: TextStyle(
            color: Colors.white,
            fontSize: compact ? 11.5 : 12.5,
            fontWeight: FontWeight.w700,
          ),
          items: items
              .map(
                (T item) => DropdownMenuItem<T>(
                  value: item,
                  child: Text(
                    labelFor(item),
                    style: const TextStyle(color: Colors.white),
                  ),
                ),
              )
              .toList(growable: false),
          onChanged: (T? next) {
            if (next != null) onChanged(next);
          },
        ),
      ),
    );
  }
}

class _AnalyticsComputed {
  const _AnalyticsComputed({
    required this.years,
    required this.activeYear,
    required this.activeMonth,
    required this.yearlyPoints,
    required this.heroSpentMinor,
    required this.delta,
    required this.breakdown,
    required this.highestCategory,
    required this.frequentCategory,
    required this.dailyStats,
    required this.comparisonItems,
    required this.budgetMonthSpentMinor,
    required this.categoryBudgets,
  });

  final List<int> years;
  final int activeYear;
  final int activeMonth;
  final List<MonthlySpendPoint> yearlyPoints;
  final int heroSpentMinor;
  final PeriodComparisonDelta delta;
  final List<CategorySpendSummary> breakdown;
  final CategorySpendSummary? highestCategory;
  final CategorySpendSummary? frequentCategory;
  final DailyAverageStats dailyStats;
  final List<CategoryMonthlyComparisonItem> comparisonItems;
  final int budgetMonthSpentMinor;
  final Map<String, int> categoryBudgets;
}
