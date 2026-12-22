import '../../features/data/expense_data_provider.dart';
import '../../models/expense_category.dart';
import '../../models/expense_transaction.dart';
import 'finance_calculator.dart';
import 'financial_summary.dart';

enum MonthlyReportType {
  complete,
  expenseSummary,
  incomeSummary,
  categoryWiseExpense;

  String get label => switch (this) {
    MonthlyReportType.complete => 'Complete Monthly Report',
    MonthlyReportType.expenseSummary => 'Expense Summary',
    MonthlyReportType.incomeSummary => 'Income Summary',
    MonthlyReportType.categoryWiseExpense => 'Category-wise Expense Report',
  };

  String get fileSlug => switch (this) {
    MonthlyReportType.complete => 'Complete_Report',
    MonthlyReportType.expenseSummary => 'Expense_Summary',
    MonthlyReportType.incomeSummary => 'Income_Summary',
    MonthlyReportType.categoryWiseExpense => 'Category_Expense_Report',
  };
}

class MonthlyPdfTrendPoint {
  const MonthlyPdfTrendPoint({
    required this.month,
    required this.incomeMinor,
    required this.expensesMinor,
    required this.balanceMinor,
    required this.savingsRatePercent,
  });

  final int month;
  final int incomeMinor;
  final int expensesMinor;
  final int balanceMinor;
  final int savingsRatePercent;
}

class MonthlyReportData {
  const MonthlyReportData({
    required this.year,
    required this.month,
    required this.reportType,
    required this.profileName,
    required this.currency,
    required this.generatedAt,
    required this.financialSummary,
    required this.budgetProgress,
    required this.expenseCategories,
    required this.incomeCategories,
    this.incomeSources = const <CategorySpendSummary>[],
    this.yearlyTrend = const <MonthlyPdfTrendPoint>[],
    this.previousMonthExpensesMinor = 0,
    required this.transactions,
    required this.highestExpenseCategory,
    required this.mostUsedCategory,
    required this.totalTransactionCount,
  });

  final int year;
  final int month;
  final MonthlyReportType reportType;
  final String profileName;
  final String currency;
  final DateTime generatedAt;
  final MonthlyFinancialSummary financialSummary;
  final BudgetGoalProgress budgetProgress;
  final List<CategorySpendSummary> expenseCategories;
  final List<CategorySpendSummary> incomeCategories;
  final List<CategorySpendSummary> incomeSources;
  final List<MonthlyPdfTrendPoint> yearlyTrend;
  final int previousMonthExpensesMinor;
  final List<ExpenseTransaction> transactions;
  final CategorySpendSummary? highestExpenseCategory;
  final CategorySpendSummary? mostUsedCategory;
  final int totalTransactionCount;

  bool get includesExpenses =>
      reportType == MonthlyReportType.complete ||
      reportType == MonthlyReportType.expenseSummary ||
      reportType == MonthlyReportType.categoryWiseExpense;

  bool get includesIncome =>
      reportType == MonthlyReportType.complete ||
      reportType == MonthlyReportType.incomeSummary;
}

/// Builds verified monthly financial reports using [FinanceCalculator] without
/// altering spreadsheet records or duplicating financial logic.
abstract final class MonthlyReportBuilder {
  static MonthlyReportData build({
    required ExpenseDataState data,
    required int year,
    required int month,
    MonthlyReportType reportType = MonthlyReportType.complete,
    DateTime? generatedAt,
  }) {
    final DateTime targetMonth = DateTime(year, month, 1);
    final MonthlyFinancialSummary summary = FinanceCalculator.monthlySummary(
      transactions: data.transactions,
      targetMonth: targetMonth,
      salarySettingMinor: data.salaryMinor,
      setupMonth: data.setupMonth,
    );
    final BudgetGoalProgress budget = FinanceCalculator.budgetGoalProgress(
      spentMinor: summary.expensesMinor,
      monthlyBudgetMinor: data.monthlyBudgetMinor,
    );

    final List<ExpenseTransaction> monthTransactions =
        FinanceCalculator.periodTransactions(
          transactions: data.transactions,
          mode: AnalyticsPeriodMode.month,
          year: year,
          month: month,
        )..sort(
          (ExpenseTransaction a, ExpenseTransaction b) =>
              b.occurredAt.compareTo(a.occurredAt),
        );

    final List<CategorySpendSummary> expenseBreakdown =
        FinanceCalculator.categoryBreakdown(
          transactions: monthTransactions,
          categories: data.categories,
        );

    final List<CategorySpendSummary> incomeBreakdown = _buildIncomeBreakdown(
      transactions: monthTransactions,
      categories: data.categories,
      summary: summary,
    );

    final List<CategorySpendSummary> incomeSourceBreakdown =
        _buildIncomeSourceBreakdown(
          transactions: monthTransactions,
          summary: summary,
        );

    final List<MonthlyPdfTrendPoint> yearlyTrend = <MonthlyPdfTrendPoint>[
      for (int m = 1; m <= 12; m++)
        () {
          final MonthlyFinancialSummary mSum = FinanceCalculator.monthlySummary(
            transactions: data.transactions,
            targetMonth: DateTime(year, m, 1),
            salarySettingMinor: data.salaryMinor,
            setupMonth: data.setupMonth,
          );
          return MonthlyPdfTrendPoint(
            month: m,
            incomeMinor: mSum.totalIncomeMinor,
            expensesMinor: mSum.expensesMinor,
            balanceMinor: mSum.remainingBalanceMinor,
            savingsRatePercent: mSum.savingsRatePercent,
          );
        }(),
    ];

    final DateTime prevMonthDate = DateTime(year, month - 1, 1);
    final MonthlyFinancialSummary prevSummary =
        FinanceCalculator.monthlySummary(
          transactions: data.transactions,
          targetMonth: prevMonthDate,
          salarySettingMinor: data.salaryMinor,
          setupMonth: data.setupMonth,
        );

    final List<ExpenseTransaction> filteredTransactions = switch (reportType) {
      MonthlyReportType.complete => monthTransactions,
      MonthlyReportType.expenseSummary ||
      MonthlyReportType.categoryWiseExpense =>
        monthTransactions
            .where(
              (ExpenseTransaction tx) => tx.type == TransactionType.expense,
            )
            .toList(growable: false),
      MonthlyReportType.incomeSummary =>
        monthTransactions
            .where((ExpenseTransaction tx) => tx.type == TransactionType.income)
            .toList(growable: false),
    };

    final String savedName = data.displayName.trim();
    final String fallbackAccountName = (data.accountName ?? '').trim();
    final String resolvedName = savedName.isNotEmpty
        ? savedName
        : (fallbackAccountName.isNotEmpty
              ? fallbackAccountName
              : 'Kanakupillai User');

    return MonthlyReportData(
      year: year,
      month: month,
      reportType: reportType,
      profileName: resolvedName,
      currency: data.currency,
      generatedAt: generatedAt ?? DateTime.now(),
      financialSummary: summary,
      budgetProgress: budget,
      expenseCategories: expenseBreakdown,
      incomeCategories: incomeBreakdown,
      incomeSources: incomeSourceBreakdown,
      yearlyTrend: yearlyTrend,
      previousMonthExpensesMinor: prevSummary.expensesMinor,
      transactions: filteredTransactions,
      highestExpenseCategory: FinanceCalculator.highestExpenseCategory(
        expenseBreakdown,
      ),
      mostUsedCategory: FinanceCalculator.mostFrequentCategory(
        expenseBreakdown,
      ),
      totalTransactionCount: monthTransactions.length,
    );
  }

  static List<CategorySpendSummary> _buildIncomeSourceBreakdown({
    required List<ExpenseTransaction> transactions,
    required MonthlyFinancialSummary summary,
  }) {
    final Map<String, int> totals = <String, int>{};
    final Map<String, int> counts = <String, int>{};
    final Map<String, String> labels = <String, String>{};

    for (final ExpenseTransaction tx in transactions) {
      if (tx.type != TransactionType.income) continue;
      final String rawFrom = tx.incomeFrom.trim();
      final String label = rawFrom.isNotEmpty
          ? rawFrom
          : (tx.categoryName.trim().isNotEmpty
                ? tx.categoryName.trim()
                : 'Unspecified source');
      final String key = label.toLowerCase();
      totals.update(
        key,
        (int v) => v + tx.amountMinor,
        ifAbsent: () => tx.amountMinor,
      );
      counts.update(key, (int v) => v + 1, ifAbsent: () => 1);
      labels.putIfAbsent(key, () => label);
    }

    if (!summary.salaryOverriddenByTransaction &&
        summary.effectiveSalaryMinor > 0) {
      const String key = '__configured_salary__';
      totals[key] = summary.effectiveSalaryMinor;
      counts[key] = 0;
      labels[key] = 'Salary (Configured)';
    }

    final int total = totals.values.fold<int>(0, (int a, int b) => a + b);
    final List<CategorySpendSummary> result =
        totals.entries
            .where((MapEntry<String, int> e) => e.value > 0)
            .map(
              (MapEntry<String, int> e) => CategorySpendSummary(
                categoryId: e.key,
                categoryName: labels[e.key] ?? 'Other',
                amountMinor: e.value,
                transactionCount: counts[e.key] ?? 0,
                sharePercent: total <= 0 ? 0.0 : (e.value * 100.0) / total,
              ),
            )
            .toList(growable: false)
          ..sort(
            (CategorySpendSummary a, CategorySpendSummary b) =>
                b.amountMinor.compareTo(a.amountMinor),
          );
    return result;
  }

  static List<CategorySpendSummary> _buildIncomeBreakdown({
    required List<ExpenseTransaction> transactions,
    required List<ExpenseCategory> categories,
    required MonthlyFinancialSummary summary,
  }) {
    final Map<String, ExpenseCategory> categoryById = <String, ExpenseCategory>{
      for (final ExpenseCategory cat in categories) cat.id: cat,
    };
    final Map<String, int> totals = <String, int>{};
    final Map<String, int> counts = <String, int>{};
    final Map<String, String> names = <String, String>{};

    for (final ExpenseTransaction tx in transactions) {
      if (tx.type != TransactionType.income) continue;
      final String id = tx.categoryId.trim().isEmpty
          ? 'income-other'
          : tx.categoryId;
      final String fallbackName = tx.categoryName.trim().isEmpty
          ? 'Income'
          : tx.categoryName.trim();
      totals.update(
        id,
        (int v) => v + tx.amountMinor,
        ifAbsent: () => tx.amountMinor,
      );
      counts.update(id, (int v) => v + 1, ifAbsent: () => 1);
      names.putIfAbsent(id, () => categoryById[id]?.name ?? fallbackName);
    }

    if (!summary.salaryOverriddenByTransaction &&
        summary.effectiveSalaryMinor > 0) {
      const String salarySettingKey = '__configured_salary__';
      totals[salarySettingKey] = summary.effectiveSalaryMinor;
      counts[salarySettingKey] = 0;
      names[salarySettingKey] = 'Monthly Salary (Configured)';
    }

    final int totalIncome = totals.values.fold<int>(
      0,
      (int acc, int value) => acc + value,
    );

    final List<CategorySpendSummary> items =
        totals.entries
            .where((MapEntry<String, int> e) => e.value > 0)
            .map((MapEntry<String, int> e) {
              final double share = totalIncome <= 0
                  ? 0.0
                  : (e.value * 100.0) / totalIncome;
              return CategorySpendSummary(
                categoryId: e.key,
                categoryName: names[e.key] ?? 'Income',
                amountMinor: e.value,
                transactionCount: counts[e.key] ?? 0,
                sharePercent: share,
              );
            })
            .toList(growable: false)
          ..sort(
            (CategorySpendSummary a, CategorySpendSummary b) =>
                b.amountMinor.compareTo(a.amountMinor),
          );

    return items;
  }
}
